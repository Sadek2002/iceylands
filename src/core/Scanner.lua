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
local SpendSession = Runtime.LoadModule("src/core/SpendSession.lua")
local Wallet = Runtime.LoadModule("src/core/Wallet.lua")
local Booths = Runtime.LoadModule("src/core/Booths.lua")
local Purchase = Runtime.LoadModule("src/core/Purchase.lua")

local Scanner = {}
Scanner.__index = Scanner

local ATTEMPT_COOLDOWN = 8 -- seconds between purchase attempts
local TERMINAL_CLASSES = { "Pet", "Egg" } -- classes the trading terminal indexes

function Scanner.new(notifier)
    local session = SpendSession.new()
    return setmetatable({
        notifier = notifier,
        session = session,
        sessionSpend = session.spent,
        generation = 0,
        running = false,
        stopped = false,
        attempts = {},
        found = {},
        nextAttempt = 0,
        nextHop = 0,
        stackCache = {},
    }, Scanner)
end

function Scanner:current(version)
    return not self.stopped and not self.inTransit and self.generation == version
end

-- Include manual actions and yielded calls in the same critical section.
local function exclusive(self, fn)
    if self.stopped then return nil, "Stopped" end
    if self.inTransit then return nil, "Changing servers" end
    if self.busy then return nil, "Already in progress" end
    self.busy = true
    local ok, value, reason = pcall(fn, self, self.generation)
    self.busy = false
    if not ok then error(value, 0) end
    return value, reason
end

function Scanner:resetSession()
    return exclusive(self, function()
        if self.state and self.state.AutoBuy then return false, "Switch to Manual first." end
        local ok, err = self.session:reset()
        if not ok then return false, err end
        self.sessionSpend = 0
        self:setState(self.state)
        return true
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

-- Hop route comes from the mode: Single Item searches the trading terminal for
-- a server selling the target's stack and joins that instance, falling back to
-- the generic random Trading Plaza move; Item List always takes the random move.
-- Returns moved, err.
function Scanner:hop(state)
    local version = self.generation
    if self.stopped then return false, "Stopped" end
    if state.Mode ~= "Single" then
        return Purchase.hop()
    end
    local target = state.Single
    if target and target.name then
        for _, candidate in ipairs(self:stackCandidates(target)) do
            if not self:current(version) then return false, "Cancelled" end
            local searched, result = Purchase.terminalSearch(candidate.className, candidate.stackKey, 1)
            if not self:current(version) then return false, "Cancelled" end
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
    if not self:current(version) then return false, "Cancelled" end
    return Purchase.hop()
end

local function targetFor(state, offer)
    if state.Mode == "Single" then
        local target = state.Single
        if not target or (state.AutoBuy and target.partial) then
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

local function notify(self, message, tone)
    if self.notifier and not self.stopped then self.notifier:Push(message, tone) end
end

local function hopNow(self, version)
    local state = self.state
    if not state then return false, "Scanner idle" end
    self.pendingHop, self.idleSince = nil, nil
    if not self.session:checkpoint() then return false, self.session.warning end
    if not self:current(version) then return false, "Cancelled" end
    local moved, err = self:hop(state)
    self.nextHop = os.clock() + (state.HopCooldown or 10)
    if moved then self.attempts, self.found = {}, {} end
    return moved, err
end

function Scanner:hopNow()
    return exclusive(self, hopNow)
end

local function checkIdle(self, version, result)
    local state = self.state
    local now = os.clock()
    if not state.HopEnabled or result.eligible > 0 or result.purchases > 0
        or result.blocked or result.invalid > 0 or now < self.nextHop then
        self.idleSince, self.pendingHop = nil, nil
        return
    end
    self.idleSince = self.idleSince or now
    if now - self.idleSince < (state.HopScanInterval or 0) then return end
    if not self.pendingHop then
        local delay = state.HopDelay or 0
        self.pendingHop = now + delay
        if delay > 0 then
            notify(self, ("Hopping in %ds - turn off Auto hop to cancel"):format(math.ceil(delay)))
        end
    elseif now >= self.pendingHop then
        local moved, err = hopNow(self, version)
        if not moved and self:current(version) then notify(self, err or "Hop failed") end
    end
end

local function charge(self, version, offer, cost, balance, result)
    local session = self.session
    if not session:reserve(cost) then
        result.blocked = session.warning
        return
    end
    if not self:current(version) then
        session:settle(false, balance)
        return
    end
    self.attempts[offer.uid] = (self.attempts[offer.uid] or 0) + 1
    local ok, confirmed, reason = pcall(Purchase.purchase, offer)
    if not ok or type(confirmed) ~= "boolean" then confirmed = nil end
    -- A switch or stop cannot undo a charge already sent.
    local saved = session:settle(confirmed, balance)
    self.sessionSpend = session.spent
    result.sessionSpend = session.spent
    if confirmed then
        result.purchases += 1
        result.available = balance - cost
        result.recheck = true
    else
        self.nextAttempt = os.clock() + ATTEMPT_COOLDOWN
    end
    if not saved then
        result.blocked = session.warning
    elseif self:current(version) then
        if confirmed then
            notify(self, ("Bought %s x%d for %d"):format(offer.name or offer.id or "item", offer.amount, cost), "success")
        else
            notify(self, reason or "Purchase declined")
        end
    end
end

local function process(self, version, offer, result)
    local state = self.state
    result.scanned += 1
    local target, maximum = targetFor(state, offer)
    if not target then return end
    local cost = Wallet.cost(offer.diamondCost, offer.amount)
    if not cost or not offer.uid then
        result.invalid += 1
        return
    end
    if cost > maximum then return end
    if not state.AutoBuy then
        result.eligible += 1
        if not self.found[offer.uid] then
            self.found[offer.uid] = true
            notify(self, ("Found %s x%d for %d"):format(offer.name or offer.id or "item", offer.amount, cost))
        end
        return
    end
    if (self.attempts[offer.uid] or 0) >= (state.MaxTriesPerListing or 6) then
        result.exhausted += 1
        return
    end
    if result.available == nil or result.recheck then
        local observed = self.session:balance(Wallet.read())
        result.available = observed and math.min(observed, result.available or observed)
        result.recheck = false
        if result.available == nil then
            result.blocked = "Balance unavailable. Spending paused."
            return
        end
    end
    local balance = result.available
    if not self:current(version) then return end
    if not Wallet.canSpend(balance, cost, self.session.spent, state.Reserve, state.SessionCap) then
        result.budgetDenied += 1
        return
    end
    result.eligible += 1
    if os.clock() >= self.nextAttempt then charge(self, version, offer, cost, balance, result) end
end

local function run(self, version)
    local state = self.state
    local result = { scanned = 0, purchases = 0, sessionSpend = self.session.spent,
        exhausted = 0, budgetDenied = 0, eligible = 0, invalid = 0 }
    if not state then return result end
    if state.Mode == "Single" then
        if not state.Single or (state.Single.partial and state.AutoBuy) then return result end
    else
        local enabled = false
        for _, rule in ipairs(state.Items or {}) do
            if rule.enabled ~= false and not (state.AutoBuy and rule.partial) then
                enabled = true
                break
            end
        end
        if not enabled then return result end
    end
    if state.AutoBuy then result.blocked = self.session:blocked(state.SessionCap) end
    if not result.blocked then
        for _, offer in ipairs(Booths.readyListings()) do
            if not self:current(version) then return result end
            process(self, version, offer, result)
            if result.blocked then break end
        end
    end
    if self:current(version) then
        if not result.blocked then self.lastWarning = nil end
        if result.blocked and result.blocked ~= self.lastWarning then
            self.lastWarning = result.blocked
            notify(self, result.blocked)
        end
        checkIdle(self, version, result)
    end
    return result
end

function Scanner:cycle()
    local result, reason = exclusive(self, run)
    return result or { scanned = 0, purchases = 0, sessionSpend = self.session.spent, blocked = reason }
end

function Scanner:start()
    if self.running then return end
    local worker = {}
    self.running, self.stopped, self.worker = true, false, worker
    task.spawn(function()
        while self.worker == worker do
            local ok, err = pcall(self.cycle, self)
            if not ok then notify(self, tostring(err)) end
            if self.worker ~= worker then return end
            task.wait(self.state and math.max(0.5, self.state.ScanInterval or 1.5) or 5)
        end
    end)
end

function Scanner:setInTransit(value)
    if self.inTransit == value then return end
    self.inTransit = value
    self.generation += 1
    self.pendingHop, self.idleSince = nil, nil
end

function Scanner:stop()
    self.running, self.stopped, self.worker = false, true, nil
    self.generation += 1
    self.pendingHop, self.idleSince = nil, nil
end

function Scanner:setState(state)
    self.generation += 1
    self.state = state
    self.found = {}
    self.pendingHop, self.idleSince, self.lastWarning = nil, nil, nil
end

return Scanner
