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
        found = {}, -- listingUID -> toasted in manual buy mode, cleared on hop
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

-- Candidate {className, stackKey} pairs for a target. The trading terminal util
-- (RS.Library.Util.TradingTerminalUtil.ByClasses) returns a map keyed by stackKey
-- STRINGS (e.g. {"id":"Angel Lamb","pt":1}) with item tables as values, so the
-- keys are the exact stacks the search indexes. When the target carries a finish
-- (Golden/Rainbow/Shiny), variant-matching keys come first; a bare {id = name}
-- stack is always appended because eggs are indexed that way. Cached per target.
local function stackKeyData(stackKey)
    if type(stackKey) ~= "string" then
        return nil
    end
    local ok, decoded = pcall(function()
        return game:GetService("HttpService"):JSONDecode(stackKey)
    end)
    if ok and type(decoded) == "table" then
        return decoded
    end
    return nil
end

-- Live ByClasses lookup; tests replace this on the instance.
function Scanner:resolveByClasses(classes)
    local ok, util = pcall(function()
        return require(game:GetService("ReplicatedStorage").Library.Util.TradingTerminalUtil)
    end)
    if not ok or not util or not util.ByClasses then
        return nil
    end
    local okClass, byClass = pcall(function()
        return util.ByClasses(classes)
    end)
    if okClass and type(byClass) == "table" then
        return byClass
    end
    return nil
end

function Scanner:stackCandidates(target)
    local cacheKey = ("%s|%s|%s"):format(
        tostring(target.name), tostring(target.class or ""), tostring(target.finish or ""))
    local cached = self.stackCache[cacheKey]
    if cached then
        return cached
    end
    local candidates, seen = {}, {}
    local function add(className, stackKey)
        if type(stackKey) == "string" and stackKey ~= "" and not seen[className .. stackKey] then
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
    local finish = target.finish
    local byClassData = self:resolveByClasses(classes)
    for _, className in ipairs(classes) do
        local map = byClassData
        if type(map) == "table" then
            -- ByClasses may return { [className] = { [stackKey] = item } } or a
            -- flat stackKey map; handle both.
            local inner = map[className]
            map = type(inner) == "table" and inner or map
            local matched, other = {}, {}
            for key, item in pairs(map) do
                if type(key) == "string" then
                    local data = stackKeyData(key)
                    if data and data.id == target.name then
                        local stackKey = (type(item) == "table" and type(item._stackKey) == "string")
                            and item._stackKey or key
                        local wantFinish = finish ~= nil and finish ~= "" and finish ~= "Normal"
                        if not wantFinish or Booths.finishOf({ pt = data.pt, sh = data.sh }) == finish then
                            table.insert(matched, stackKey)
                        else
                            table.insert(other, stackKey)
                        end
                    end
                end
            end
            for _, stackKey in ipairs(matched) do
                add(className, stackKey)
            end
            -- Other variants of the same name stay as fallbacks: a miss on the
            -- wanted variant just means no listing sells it right now.
            for index = 1, math.min(#other, 8) do
                add(className, other[index])
            end
        end
    end
    -- Bare name stack last: eggs are indexed that way, pets are not.
    add(classes[1] or "Pet", Purchase.stackKey({ id = target.name }))
    self.stackCache[cacheKey] = candidates
    return candidates
end

-- Hop route comes from the mode: Single Item searches the trading terminal for
-- a server selling the target's stack and joins that instance, falling back to
-- the generic random Trading Plaza move; Item List always takes the random move.
-- Returns moved, err.
function Scanner:hop(state)
    if state.Mode ~= "Single" then
        return Purchase.hop()
    end
    local target = state.Single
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
            elseif not state.AutoBuy then
                -- Manual buy mode: toast each matching offer once per listing.
                if not self.found[offer.uid] then
                    self.found[offer.uid] = true
                    if self.notifier then
                        self.notifier:Push(("Found %s x%d for %d"):format(
                            offer.name or offer.id or "item", offer.amount, cost))
                    end
                end
            else
                self.attempts[offer.uid] = tries + 1
                if not Wallet.canSpend(wallet, cost, self.sessionSpend, state.Reserve, cap) then
                    -- budget blocks this offer; keep scanning cheaper ones
                else
                    local ok, err = Purchase.purchase(offer)
                    -- Purchase log: one line per attempt, uid/name/amount/result.
                    print(("[Iceylands] purchase uid=%s name=%s amount=%d result=%s%s"):format(
                        tostring(offer.uid),
                        tostring(offer.name or offer.id),
                        tonumber(offer.amount) or 1,
                        ok and "success" or "failed",
                        ok and "" or (" (" .. tostring(err) .. ")")))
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

    -- Auto hop with nothing eligible and nothing bought: hops whenever the
    -- current server holds no matching offer, regardless of how many booths
    -- are claimed. Respects HopCooldown; the hop waits out HopDelay seconds
    -- first so Auto hop can be switched off before the teleport fires. Any
    -- eligible offer, purchase or disabling the toggle cancels the pending hop.
    if state.HopEnabled and eligible == 0 and purchases == 0 and os.clock() >= self.nextHop then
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
            self.found = {}
            if not moved and self.notifier then
                self.notifier:Push(err or "hop failed")
            end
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
    self.found = {}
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
    self.found = {}
    if not state or state.HopEnabled == false then
        self.pendingHop = 0
    end
end

return Scanner