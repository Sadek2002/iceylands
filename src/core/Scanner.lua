-- Live coordinator: scans the Trading Plaza booths, buys offers matching the
-- active mode and budget, and hops to a server holding the target when the
-- current one has nothing eligible. Hops first search the trading terminal for
-- a server selling the target (TradingTerminal_Search + TeleportToPlaceInstance,
-- verified live) and fall back to the generic Travel to Trading Plaza move.
--
-- Purchase recipe (verified live against PlaceId 15502339080):
--   RS.Network.Booths_RequestPurchase:InvokeServer(
--       sellerUserId,                                  -- seller UserId, not booth id
--       { [listingUID] = qty },
--       require(RS.Library.Modules.LuaScanner).Create(-1),
--       require(RS.Library.Util.BoothBuyFingerprint).Of(listing, qty))
local Runtime = _G.IceylandsLoader
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local Wallet = Runtime.LoadModule("src/core/Wallet.lua")
local Booths = Runtime.LoadModule("src/core/Booths.lua")
local Purchase = Runtime.LoadModule("src/core/Purchase.lua")

local Scanner = {}
Scanner.__index = Scanner

local ATTEMPT_COOLDOWN = 8 -- seconds between purchase attempts
local TERMINAL_CLASSES = { "Pet", "Egg" } -- classes the trading terminal indexes

local function fileStoreAvailable()
    return typeof(isfile) == "function" and typeof(readfile) == "function"
        and typeof(writefile) == "function" and typeof(isfolder) == "function"
        and typeof(makefolder) == "function"
end

-- Session spend survives teleports: the loader re-injects into the fresh
-- client via queue_on_teleport, and this restores the running total so the
-- session cap accounting carries across hops.
local function loadSessionSpend()
    if not fileStoreAvailable() or not isfile(Constants.SessionFile) then
        return 0
    end
    local ok, value = pcall(function()
        return tonumber(readfile(Constants.SessionFile))
    end)
    if ok and type(value) == "number" and value >= 0 then
        return value
    end
    return 0
end

function Scanner.new(notifier)
    return setmetatable({
        notifier = notifier,
        state = nil,
        running = false,
        sessionSpend = loadSessionSpend(), -- carried across server hops by design
        attempts = {}, -- listingUID -> tries, cleared after a purchase or hop
        nextAttempt = 0,
        nextHop = 0,
        pendingHop = 0, -- os.clock deadline of the delayed auto hop; 0 when idle
        lastErrorLog = 0,
        stackCache = {}, -- target name|class -> candidate stack keys
    }, Scanner)
end

function Scanner:persistSessionSpend()
    if not fileStoreAvailable() then
        return
    end
    pcall(function()
        if not isfolder(Constants.Folder) then
            makefolder(Constants.Folder)
        end
        writefile(Constants.SessionFile, tostring(math.floor(self.sessionSpend)))
    end)
end

-- Candidate {className, stackKey} pairs for a target name. The trading terminal
-- util (RS.Library.Util.TradingTerminalUtil) maps stack identities to item
-- instances, so matching identities by name yields the exact stack keys the
-- search indexes (e.g. {"id":"Angel Lamb","pt":1}). A bare {id = name} stack is
-- included as well because eggs are indexed that way. Cached per target.
function Scanner:stackCandidates(target)
    local cacheKey = ("%s|%s"):format(tostring(target.name), tostring(target.class or ""))
    local cached = self.stackCache[cacheKey]
    if cached then
        return cached
    end
    local candidates, seen = {}, {}
    local function add(className, data, item)
        local stackKey
        if item then
            local ok, key = pcall(function()
                return item:StackKey()
            end)
            if ok and type(key) == "string" then
                stackKey = key
            end
        end
        stackKey = stackKey or Purchase.stackKey(data)
        if stackKey and not seen[className .. stackKey] then
            seen[className .. stackKey] = true
            table.insert(candidates, { className = className, stackKey = stackKey })
        end
    end
    local classes = {}
    if type(target.class) == "string" and target.class ~= "" then
        table.insert(classes, target.class)
    end
    for _, className in ipairs(TERMINAL_CLASSES) do
        table.insert(classes, className)
    end
    for _, className in ipairs(classes) do
        -- Direct stack from the name alone (how eggs are indexed).
        add(className, { id = target.name })
        -- Exact stacks from the terminal util, capped to keep hops fast.
        local ok, util = pcall(function()
            return require(game:GetService("ReplicatedStorage").Library.Util.TradingTerminalUtil)
        end)
        if ok and util and util.ByClasses then
            local okClass, byClass = pcall(function()
                return util.ByClasses({ className })
            end)
            if okClass and type(byClass) == "table" then
                local found = 0
                for identity, item in pairs(byClass) do
                    if type(identity) == "table" and identity.id == target.name then
                        add(className, identity, item)
                        found += 1
                        if found >= 8 then
                            break
                        end
                    end
                end
            end
        end
    end
    self.stackCache[cacheKey] = candidates
    return candidates
end

-- Hop: first try the targeted terminal route (search the trading terminal for a
-- server selling the target's stack, then join that instance), then fall back to
-- the generic random Trading Plaza move. The Plaza route skips the terminal and
-- always takes the random move. Returns moved, err.
function Scanner:hop(state)
    if state.HopRoute == "Plaza" then
        return Purchase.hop()
    end
    local target
    if state.Mode == "Single" then
        target = state.Single
    else
        for _, rule in ipairs(state.Items or {}) do
            if rule.enabled ~= false then
                target = rule
                break
            end
        end
    end
    if target and target.name then
        for _, candidate in ipairs(self:stackCandidates(target)) do
            local searched, result = Purchase.terminalSearch(candidate.className, candidate.stackKey, 1)
            if not searched then
                return false, result
            end
            if result then
                if type(result.place_id) == "number" and type(result.job_id) == "string" then
                    local joined, err = Purchase.joinInstance(
                        result.place_id, result.job_id, result.booth, candidate.stackKey, candidate.className)
                    if joined then
                        return true
                    end
                    return false, err
                end
                return false, "terminal search returned an unexpected result"
            end
            -- Miss: try the next candidate stack key.
        end
    end
    return Purchase.hop()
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
                        self:persistSessionSpend()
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

    -- Auto hop with nothing eligible and nothing bought: Single mode hops via
    -- the trading terminal whenever the current server lacks the target (no
    -- plaza gate); List mode additionally waits until the plaza holds no
    -- claimed booths. Both respect HopCooldown and fall back to a random move.
    -- The hop waits out HopDelay seconds first so Auto hop can be switched off
    -- before the teleport fires; any eligible offer, purchase or disabling the
    -- toggle cancels the pending hop.
    if state.HopEnabled and eligible == 0 and purchases == 0 then
        local plazaFree = state.Mode ~= "List" or Booths.plazaCount() == 0
        if plazaFree and os.clock() >= self.nextHop then
            local delay = tonumber(state.HopDelay) or 0
            if self.pendingHop == 0 then
                self.pendingHop = os.clock() + delay
                if self.notifier and delay > 0 then
                    self.notifier:Push(
                        ("Hopping in %ds - turn off Auto hop to cancel"):format(math.ceil(delay)))
                end
            elseif os.clock() >= self.pendingHop then
                self.pendingHop = 0
                self:persistSessionSpend()
                local moved, err = self:hop(state)
                self.nextHop = os.clock() + (state.HopCooldown or 10)
                self.attempts = {}
                if not moved and self.notifier then
                    self.notifier:Push(err or "hop failed")
                end
            end
        else
            self.pendingHop = 0
        end
    else
        self.pendingHop = 0
    end

    return { scanned = scanned, purchases = purchases, sessionSpend = self.sessionSpend }
end

-- Immediate hop for the manual buttons: skips the delay and the plaza gate.
-- Returns moved, err.
function Scanner:hopNow()
    local state = self.state
    if not state then
        return false, "scanner idle"
    end
    self.pendingHop = 0
    self:persistSessionSpend()
    local moved, err = self:hop(state)
    self.nextHop = os.clock() + (state.HopCooldown or 10)
    self.attempts = {}
    return moved, err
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
    if not state or state.HopEnabled == false then
        self.pendingHop = 0
    end
end

return Scanner