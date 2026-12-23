-- Live coordinator: scans the Trading Plaza booths, buys offers matching the
-- active mode and budget, and hops to the Trading Plaza when the plaza holds
-- nothing eligible in Item List mode.
--
-- Purchase recipe (verified live against PlaceId 15502339080):
--   RS.Network.Booths_RequestPurchase:InvokeServer(
--       sellerUserId,                                  -- seller UserId, not booth id
--       { [listingUID] = qty },
--       require(RS.Library.Modules.LuaScanner).Create(-1),
--       require(RS.Library.Util.BoothBuyFingerprint).Of(listing, qty))
local Runtime = _G.IceylandsLoader
local Wallet = Runtime.LoadModule("src/core/Wallet.lua")
local Booths = Runtime.LoadModule("src/core/Booths.lua")
local Purchase = Runtime.LoadModule("src/core/Purchase.lua")

local Scanner = {}
Scanner.__index = Scanner

local ATTEMPT_COOLDOWN = 8 -- seconds between purchase attempts

function Scanner.new(notifier)
    return setmetatable({
        notifier = notifier,
        state = nil,
        running = false,
        sessionSpend = 0, -- carried across server hops by design
        attempts = {}, -- listingUID -> tries, cleared after a purchase or hop
        nextAttempt = 0,
        nextHop = 0,
        lastErrorLog = 0,
    }, Scanner)
end

local function targetFor(state, offer)
    if state.Mode == "Single" then
        local target = state.Single
        if not target then
            return nil, nil
        end
        if not Booths.itemMatch(target, offer) then
            return nil, nil
        end
        return target, target.maxGems
    end
    local rule = Booths.ruleMatch(state, offer)
    if not rule then
        return nil, nil
    end
    return rule, rule.maxGems
end

-- One scan pass. Purchases happen synchronously so each transaction is counted
-- exactly once and reservations never overlap.
function Scanner:cycle()
    local state = self.state
    if not state then
        return { scanned = 0, purchases = 0, sessionSpend = self.sessionSpend }
    end
    local wallet = Wallet.read()
    local listings = Booths.readyListings()
    local scanned, purchases, eligible = 0, 0, 0
    local cap = state.SessionCap and state.SessionCap > 0 and state.SessionCap or nil
    for _, offer in ipairs(listings) do
        scanned += 1
        local target, capPrice = targetFor(state, offer)
        local cost = offer.diamondCost * math.max(1, offer.amount)
        if target and capPrice and cost <= capPrice then
            eligible += 1
            local tries = self.attempts[offer.uid] or 0
            if tries >= (state.MaxTriesPerListing or 6) then
                -- attempt limit reached for this listing
            elseif os.clock() < self.nextAttempt then
                -- rate limit: leave the slot for the next cycle
            else
                self.attempts[offer.uid] = tries + 1
                if not Wallet.canSpend(wallet, cost, self.sessionSpend, state.Reserve, cap) then
                    -- budget blocks this offer; keep scanning cheaper ones
                else
                    local ok, err = Purchase.purchase(offer)
                    if not ok then
                        self.nextAttempt = os.clock() + ATTEMPT_COOLDOWN
                    end
                    if ok then
                        purchases += 1
                        self.sessionSpend += cost
                        if self.notifier then
                            local name = offer.name or offer.id or "item"
                            self.notifier:Push(
                                ("Bought %s x%d for %d"):format(name, offer.amount, cost),
                                "success")
                        end
                    elseif self.notifier and os.clock() - self.lastErrorLog > 5 then
                        self.lastErrorLog = os.clock()
                        self.notifier:Push(err or "purchase rejected")
                    end
                end
            end
        end
    end

    -- Item List mode with Auto hop: move to the Trading Plaza when it holds no
    -- claimed booths and nothing eligible remains there. Respects HopCooldown.
    if state.HopEnabled and state.Mode == "List" and eligible == 0 and purchases == 0 then
        if os.clock() >= self.nextHop and Booths.plazaCount() == 0 then
            local moved, err = Purchase.hop()
            self.nextHop = os.clock() + (state.HopCooldown or 10)
            self.attempts = {}
            if not moved and self.notifier then
                self.notifier:Push(err or "hop failed")
            end
        end
    end

    return { scanned = scanned, purchases = purchases, sessionSpend = self.sessionSpend }
end

function Scanner:start()
    if self.running then
        return
    end
    self.running = true
    task.spawn(function()
        while self.running do
            local state = self.state
            local ok, err = pcall(function()
                self:cycle()
            end)
            if not ok and self.notifier then
                self.notifier:Push(tostring(err))
            end
            task.wait(state and math.max(0.5, state.ScanInterval or 1.5) or 5)
        end
    end)
end

function Scanner:stop()
    self.running = false
end

function Scanner:setState(state)
    self.state = state
end

return Scanner