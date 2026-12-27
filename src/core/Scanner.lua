-- Live coordinator: scans the Trading Plaza booths, buys offers matching the
-- active mode and budget, and hops to a server holding the target when the
-- current one has nothing eligible. Hops first search the trading terminal for
-- a server selling the target (TradingTerminal_Search + TeleportToPlaceInstance,
-- verified live) and fall back to a different public server in the current plaza.
--
-- Purchase recipe (verified live against PlaceId 15502339080):
--   RS.Network.Booths_RequestPurchase:InvokeServer(
--       sellerUserId,                                  -- seller UserId, not booth id
--       { [listingUID] = qty },
--       require(RS.Library.Modules.LuaScanner).Create(-1),
--       require(RS.Library.Util.BoothBuyFingerprint).Of(listing, qty))
local Runtime = _G.IceylandsLoader
local Prices = Runtime.LoadModule("src/shared/Prices.lua")
local SpendSession = Runtime.LoadModule("src/core/SpendSession.lua")
local Wallet = Runtime.LoadModule("src/core/Wallet.lua")
local Booths = Runtime.LoadModule("src/core/Booths.lua")
local Purchase = Runtime.LoadModule("src/core/Purchase.lua")
local Plaza = Runtime.LoadModule("src/core/Plaza.lua")

local Targets = Runtime.LoadModule("src/core/Targets.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local Scanner = {}
Scanner.__index = Scanner

local BOOTH_TIMEOUT = 10
local LOAD_TIMEOUT = 30
local LOOKUP_TIMEOUT = 8
local ATTEMPT_COOLDOWN = 8 -- seconds between purchase attempts
local BUSY_RETRY = 2 -- seconds to wait when the server says a transaction is in progress
local TERMINAL_CLASSES = { "Pet", "Egg" } -- classes the trading terminal indexes

function Scanner.new(notifier, userId)
    local session = SpendSession.new()
    return setmetatable({
        notifier = notifier,
        userId = userId,
        session = session,
        sessionSpend = session.spent,
        generation = 0,
        running = false,
        stopped = false,
        attempts = {},
        outcomes = {},
        seen = {},
        nextAttempt = 0,
        stackCache = {},
    }, Scanner)
end

function Scanner:current(version)
    return not self.stopped and not self.inTransit and self.generation == version
end

local function showTimeout(self, seconds)
    local coverage = self.coverage
    if not coverage or coverage.complete or coverage.hopIn == seconds then return end
    coverage.hopIn = seconds
    if self.onCoverage then self.onCoverage(coverage) end
end

local function clearHopNotice(self)
    if self.pendingHop and self.notifier and self.notifier.ClearHop then self.notifier:ClearHop() end
    self.pendingHop = nil
end

local function clearWait(self)
    clearHopNotice(self)
    self.idleSince = nil
    showTimeout(self, nil)
end

-- Include manual actions and yielded calls in the same critical section.
local function exclusive(self, fn)
    if self.stopped then return nil, "Stopped" end
    if self.inTransit then return nil, "Changing servers" end
    if self.busy then return nil, "Already in progress" end
    self.busy = true
    local ok, value, reason = pcall(fn, self, self.generation)
    self.busy = false
    if not ok then
        clearWait(self)
        error(value, 0)
    end
    return value, reason
end

-- Keep a listing request and a purchase or departure mutually exclusive.
function Scanner:withListingLock(callback)
    return exclusive(self, callback)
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
    -- Only legacy name-only targets need the fallback categories.
    local classes = TERMINAL_CLASSES
    if type(target.class) == "string" and target.class ~= "" then
        classes = { target.class }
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

-- Both the normal scan and the final check after a server lookup must agree.
local function matchingCost(state, offer)
    local target = Booths.ruleMatch(state, offer)
    if not target then return nil end
    local cost = Wallet.cost(offer.diamondCost, offer.amount)
    if not cost or not offer.uid or offer.uid == "" then return nil, true end
    -- The cap is per item. Reserve and settle the full stack cost.
    if offer.diamondCost <= target.maxGems then
        -- Carry the winning rule's optional reference price for alerts only.
        offer.rapOverride = target.rap
        return cost
    end
    return nil
end

-- Optional feedback must never interrupt a scan or an in-flight action.
local function showMatches(self, matches)
    if not self.onMatches then return end
    local ok, err = pcall(self.onMatches, matches)
    if not ok then warn("Could not display booth matches", err) end
end

-- Publish the same snapshot used for decisions. Only the preview is trimmed.
local function capture(self, version)
    if self.reading then
        clearWait(self)
        return nil
    end
    self.reading = true
    local ok, offers, coverage = pcall(Booths.readyListings)
    self.reading = false
    if not self:current(version) then return nil end
    if not ok or not coverage then
        clearWait(self)
        self.coverage, self.preview = nil, nil
        showMatches(self, nil)
        if self.onCoverage then self.onCoverage(nil) end
        error(ok and "Missing booth coverage" or offers, 0)
    end
    local previous = self.coverage
    -- One loaded but empty panel cannot vouch for the other claimed booths.
    -- Fully loaded empty booths and an empty plaza still follow normal timing.
    coverage.unreadable = coverage.total > 0 and not coverage.complete and #offers == 0
    if coverage.unreadable then
        clearWait(self)
    elseif previous and (previous.complete ~= coverage.complete
        or (previous.total == 0) ~= (coverage.total == 0)) then
        -- Newly visible booths need their own observation window.
        clearWait(self)
    elseif previous and not coverage.complete then
        -- Keep a single deadline even when the number of stalled booths changes.
        coverage.hopIn = previous.hopIn
    elseif previous and self.idleSince then
        -- A newly claimed or replaced booth deserves a full observation window.
        for booth, owner in pairs(coverage.owners) do
            if previous.owners[booth] ~= owner then
                clearWait(self)
                break
            end
        end
    end
    coverage.offers = #offers
    self.coverage = coverage
    self.preview = table.move(offers, 1, math.min(8, #offers), 1, {})
    if self.onCoverage and (not previous or previous.ready ~= coverage.ready
        or previous.total ~= coverage.total or previous.offers ~= coverage.offers
        or previous.readable ~= coverage.readable or previous.reason ~= coverage.reason
        or previous.unreadable ~= coverage.unreadable or previous.missingFolder ~= coverage.missingFolder) then
        self.onCoverage(coverage)
    end
    -- Keep both scan and departure checks consistent after an early return.
    -- Ignore stacks that still cannot fit until another purchase is made.
    local spendable
    if self.state.BalanceCycle then
        local balance = self.session:balance(Wallet.read())
        local floor = Presets.balanceFloor(self.state)
        if not balance or balance <= floor or self.floorReached then
            showMatches(self, nil)
            clearWait(self)
            return nil
        end
        -- A stack that cannot fit even at the return target is not a reason to sell.
        spendable = (self.waitForSpend and balance or math.max(balance, self.state.BuyAt)) - floor
    end
    local matches, invalid, seen = {}, 0, self.seen
    table.clear(seen)
    for _, offer in ipairs(offers) do
        -- Keep booth coverage intact, but exclude our own listings from all matches.
        if self.userId and tonumber(offer.sellerUserId) == self.userId then continue end
        local cost, malformed = matchingCost(self.state, offer)
        if cost and (not spendable or cost <= spendable) then
            -- Rows can overlap during a refresh. Match each seller/listing pair once.
            local key = offer.sellerUserId and (tostring(offer.sellerUserId) .. "/" .. offer.uid) or offer.uid
            if not seen[key] then
                seen[key] = true
                table.insert(matches, { offer = offer, cost = cost, key = key })
            end
        elseif malformed then
            invalid += 1
        end
    end
    if not self:current(version) then return nil end
    showMatches(self, matches)
    return matches, coverage, invalid
end

-- The loading timeout overlaps the configured wait and cooldown.
local function hopDeadline(self)
    local delay = self.state.HopDelay
    if not self.coverage.complete then
        delay = math.max(delay, self.coverage.missingFolder and LOAD_TIMEOUT or BOOTH_TIMEOUT)
    end
    local due = self.idleSince + delay
    if self.lastHop then
        due = math.max(due, self.lastHop + (self.state.HopCooldown or 10))
    end
    return due
end

-- Recheck after either kind of lookup. Only explicit Hop now bypasses the idle policy.
local function allowDeparture(self, version, automatic)
    if not self:current(version) then return false, "Cancelled" end
    if not automatic then return true end
    local matches, coverage, invalid = capture(self, version)
    if not matches or coverage.unreadable then return false, "Waiting for readable booths." end
    if #matches > 0 or invalid > 0 then
        clearWait(self)
        return false, "Listing changed. Checking again."
    end
    if not self:current(version) or not self.idleSince or os.clock() < hopDeadline(self) then
        return false, "Scan changed. Checking again."
    end
    return true
end

-- Only read-only discovery may time out. A late reply cannot initiate a
-- teleport or release the lock on a purchase or a submitted transfer.
local function lookup(self, version, read)
    local deadline = os.clock() + LOOKUP_TIMEOUT
    local done, ok, value, detail
    local worker = task.spawn(function()
        ok, value, detail = pcall(read)
        done = true
    end)
    while not done and self:current(version) and os.clock() < deadline do
        task.wait(0.1)
    end
    if not done then
        pcall(task.cancel, worker)
        if not self:current(version) then return nil, "Cancelled" end
        return nil, "Server lookup timed out.", true
    end
    if not ok then return nil, tostring(value) end
    return value, detail
end

local function regularHop(self, version, automatic)
    local job, reason = lookup(self, version, function() return Plaza.find(self.lastPlaza) end)
    if not self:current(version) then return false, "Cancelled" end
    if not job then return false, reason end
    local allowed, err = allowDeparture(self, version, automatic)
    if not allowed then return false, err end

    -- OnTeleport can fire before the call returns.
    self.lastPlaza = job
    self.plazaRequest = { job = job, time = os.time() }
    local moved, err = Plaza.join(job)
    if not moved then self.plazaRequest = nil end
    return moved, err
end

local function findTarget(self, version, target)
    for _, candidate in ipairs(self:stackCandidates(target)) do
        if not self:current(version) then return nil, "Cancelled" end
        local searched, result = Purchase.terminalSearch(candidate.className, candidate.stackKey, 1)
        if not searched then return nil, result or "Search failed." end
        if result then
            if type(result) ~= "table" or type(result.place_id) ~= "number" or type(result.job_id) ~= "string" then
                return nil, "terminal search returned an unexpected result"
            end
            return result, candidate
        end
    end
end

local function useTerminal(self, state, automatic)
    -- A stalled loading screen may never initialize the trading terminal.
    return state.Mode == "Single" and state.Single and state.Single.name
        and not (automatic and self.coverage and self.coverage.total == 0)
end

function Scanner:hop(state, automatic)
    local version = self.generation
    if not self:current(version) then return false, "Stopped" end
    self.plazaRequest = nil
    if useTerminal(self, state, automatic) then
        local result, candidate, timedOut = lookup(self, version, function()
            return findTarget(self, version, state.Single)
        end)
        if not self:current(version) then return false, "Cancelled" end
        if result then
            local allowed, reason = allowDeparture(self, version, automatic)
            if not allowed then return false, reason end
            return Purchase.joinInstance(result.place_id, result.job_id, result.booth, candidate.stackKey, candidate.className)
        elseif candidate and not (automatic and timedOut) then
            return false, candidate
        end
    end
    if not self:current(version) then return false, "Cancelled" end
    return regularHop(self, version, automatic)
end

local function notify(self, message, tone, event, offer, historyTitle)
    if self.notifier and not self.stopped then self.notifier:Push(message, tone, event, offer, historyTitle) end
end

local function hopNow(self, version, automatic)
    local state = self.state
    if not state then return false, "Scanner idle" end
    clearHopNotice(self)
    if not automatic then clearWait(self) end
    if not self.session:checkpoint() then
        clearWait(self)
        return false, self.session.warning
    end
    if not self:current(version) then return false, "Cancelled" end
    if useTerminal(self, state, automatic) then
        notify(self, "Looking for a plaza with your target.")
    end
    local moved, err = self:hop(state, automatic)
    if not automatic or self.idleSince then self.lastHop = os.clock() end
    clearWait(self)
    if moved then
        -- A requested transfer can still fail. Keep the current server ledger until teardown.
        showMatches(self, nil)
    end
    return moved, err
end

function Scanner:hopNow()
    return exclusive(self, hopNow)
end

local WARNING_SECONDS = 3

local function checkIdle(self, version, result)
    if self.state.SellEnabled or not self.state.HopEnabled or self.session.warning or result.present or result.blocked or result.invalid > 0
        or result.coverage.unreadable then
        if self.pendingHop and result.present and self.state.HopEnabled then
            notify(self, "Staying here while a matching listing is available.")
        end
        clearWait(self)
        return
    end
    local now = os.clock()
    self.idleSince = self.idleSince or now
    local due = hopDeadline(self)
    showTimeout(self, math.max(0, math.ceil(due - now)))
    if now >= due then
        local moved, err = hopNow(self, version, true)
        if not moved and self:current(version) then notify(self, err or "Could not switch plazas.", nil, "Hop failed") end
    elseif not self.pendingHop and due - now <= WARNING_SECONDS then
        self.pendingHop = due
        notify(self, ("Hopping in %ds if no matches appear. Stop auto hop to stay."):format(math.ceil(due - now)), nil, "Hop pending")
    end
end

-- The scan interval is measured from the start of the previous pass.
local function waitForScan(self, worker, started)
    local state, version = self.state, self.generation
    local interval = state and (state.ScanInterval or 1.5) or 5
    if state and state.HopEnabled then interval = 0.5 end
    local wakeAt = started + math.max(0.5, interval)
    repeat
        task.wait(math.clamp(wakeAt - os.clock(), 0, 0.5))
    until self.worker ~= worker or self.generation ~= version or os.clock() >= wakeAt
end

local function offerSummary(offer, total)
    return ("%s x%d  •  %s"):format(offer.name or offer.id or "item", offer.amount,
        Prices.describe(offer.diamondCost, offer.amount, total))
end

local function charge(self, version, match, balance, result)
    local offer, cost, key = match.offer, match.cost, match.key
    local session = self.session
    if not session:reserve(cost) then
        result.blocked = session.warning
        return
    end
    if not self:current(version) then
        session:settle(false, balance)
        return
    end
    local ok, confirmed, reason = pcall(Purchase.purchase, offer)
    if not ok or type(confirmed) ~= "boolean" then confirmed = nil end
    -- Only the first busy reply gets a short grace period. Persistent
    -- contention must still respect the configured attempt limit.
    local retry = confirmed == false and not self.outcomes[key] and type(reason) == "string"
        and reason:find("Transaction already in progress", 1, true) ~= nil
    if retry then
        self.outcomes[key] = "busy"
    else
        self.attempts[key] = (self.attempts[key] or 0) + 1
    end
    -- A switch or stop cannot undo a charge already sent.
    local saved = session:settle(confirmed, balance)
    self.sessionSpend = session.spent
    result.sessionSpend = session.spent
    if confirmed then
        self.outcomes[key] = "bought"
        result.purchases += 1
        result.available = balance - cost
        self.waitForSpend = false
        result.recheck = true
    else
        self.nextAttempt = os.clock() + (retry and BUSY_RETRY or ATTEMPT_COOLDOWN)
    end
    if not saved then
        result.blocked = session.warning
    elseif not retry and self:current(version) then
        if confirmed then
            notify(self, "Bought " .. offerSummary(offer, cost), "success", "Purchases", offer)
        else
            local limit = self.attempts[key] >= (self.state.MaxTriesPerListing or 6)
            local title = limit and "Attempt limit reached" or "Purchase declined"
            local historyTitle = ("%s  •  %s x%d"):format(title, offer.name or offer.id or "item", offer.amount)
            notify(self, reason or "Purchase declined", nil, "Purchase declined", offer, historyTitle)
        end
    end
end

local function process(self, version, match, result)
    local state = self.state
    local offer, cost = match.offer, match.cost
    if not state.AutoBuy then
        result.eligible += 1
        return
    end
    -- A confirmed full-stack purchase is final, even with a stale wallet or booth.
    if self.outcomes[match.key] == "bought" then return end
    if (self.attempts[match.key] or 0) >= (state.MaxTriesPerListing or 6) then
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
    if state.BalanceCycle and cost > balance - Presets.balanceFloor(state) then
        result.floorDenied = (result.floorDenied or 0) + 1
        result.budgetDenied += 1
        return
    end
    if not Wallet.canSpend(balance, cost, self.session.spent, state.Reserve, state.SessionCap) then
        if not result.budgetOffer then
            result.budgetOffer = offer
            result.budgetReason = if cost > balance then "Not enough gems."
                elseif cost > balance - (state.Reserve or 0) then "This would dip into your gem reserve."
                else "This would exceed your session limit."
        end
        result.budgetDenied += 1
        return
    end
    result.eligible += 1
    if os.clock() >= self.nextAttempt then charge(self, version, match, balance, result) end
end

local function run(self, version)
    local state = self.state
    local result = { scanned = 0, purchases = 0, sessionSpend = self.session.spent,
        exhausted = 0, budgetDenied = 0, eligible = 0, invalid = 0 }
    if not state or (state.SellEnabled and not state.AutoBuy) or Targets.blockReason(state) then
        showMatches(self, nil)
        clearWait(self)
        return result
    end
    if state.AutoBuy then result.blocked = self.session:blocked(state.SessionCap) end
    if result.blocked then
        showMatches(self, nil)
    else
        local matches, coverage, invalid = capture(self, version)
        if not matches then return result end
        result.coverage, result.incomplete = coverage, not coverage.complete
        result.scanned, result.invalid = coverage.offers, invalid
        if #matches > 0 then result.present = true end
        for _, match in ipairs(matches) do
            if not self:current(version) then return result end
            process(self, version, match, result)
            if result.blocked then break end
        end
    end
    if self:current(version) then
        -- A spending pause can happen before the first coverage snapshot.
        if result.blocked ~= self.lastWarning then
            self.lastWarning = result.blocked
            if self.onCoverage then self.onCoverage(self.coverage) end
            if result.blocked then notify(self, result.blocked, nil, "Spending paused") end
        end
        if result.budgetOffer and not result.blocked then
            if self.budgetWarning ~= result.budgetReason then
                notify(self, "Purchase skipped. " .. result.budgetReason, nil,
                    "Over budget", result.budgetOffer)
            end
            self.budgetWarning = result.budgetReason
        else
            self.budgetWarning = nil
        end
        result.budgetOffer, result.budgetReason = nil, nil
        if state.BalanceCycle and not result.blocked then
            local atFloor = result.available and result.available <= Presets.balanceFloor(state)
            local noRoom = result.floorDenied and result.eligible == 0 and result.available < state.BuyAt
            if atFloor or (noRoom and not self.waitForSpend) then
                self.floorReached = true
                clearWait(self)
                return result
            end
        end
        checkIdle(self, version, result)
    end
    return result
end

function Scanner:cycle()
    local result, reason = exclusive(self, run)
    return result or { scanned = 0, purchases = 0, sessionSpend = self.session.spent, blocked = reason }
end

-- While a lookup or charge yields, keep watching without issuing another action.
local function tick(self)
    if self.inTransit or self.stopped or self.reading then return end
    if not self.busy then
        self:cycle()
    elseif self.state and self.state.HopEnabled then
        allowDeparture(self, self.generation, true)
    end
end

function Scanner:start()
    if self.running then return end
    local worker = {}
    self.running, self.stopped, self.worker = true, false, worker
    local function step()
        if self.worker ~= worker then return end
        local ok, err = pcall(tick, self)
        if not ok and self.worker == worker then
            clearWait(self)
            notify(self, tostring(err), nil, "Scan interrupted")
        end
    end
    task.spawn(function()
        while self.worker == worker do
            local started = os.clock()
            task.spawn(step)
            if self.worker ~= worker then return end
            waitForScan(self, worker, started)
        end
    end)
end

function Scanner:setInTransit(value)
    if not value then self.plazaRequest = nil end
    if self.inTransit == value then return end
    self.inTransit = value
    self.generation += 1
    showMatches(self, nil)
    clearWait(self)
end

function Scanner:stop()
    self.running, self.stopped, self.worker = false, true, nil
    self.generation += 1
    showMatches(self, nil)
    clearWait(self)
end

function Scanner:setState(state)
    self.generation += 1
    self.state = state
    self.floorReached = nil
    if not state.BalanceCycle then self.waitForSpend = false end
    self.coverage, self.preview = nil, nil
    showMatches(self, nil)
    clearWait(self)
    self.lastWarning = nil
end

return Scanner
