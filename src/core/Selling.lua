-- Auto Sell works on the current preset. The scanner owns travel decisions.
-- Each listing needs an individual acknowledgement before it is counted.

local Runtime = _G.IceylandsLoader
local Booths = Runtime.LoadModule("src/core/Booths.lua")
local BoothSigns = Runtime.LoadModule("src/core/BoothSigns.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local Rap = Runtime.LoadModule("src/core/Rap.lua")

local TradeCycle = Runtime.LoadModule("src/core/TradeCycle.lua")
local SaleReceipts = Runtime.LoadModule("src/core/SaleReceipts.lua")
local Selling = {}
Selling.__index = Selling

local RS = game:GetService("ReplicatedStorage")

-- Conservative local ceiling when the booth does not expose a lower limit.
local RUN_LISTING_CAP = 25
local LISTING_DELAY = 1.5
local REJECTION_DELAY = 30
local CLAIM_DELAY = 5
-- Local per-row ceiling. Keep excess inventory out of additional slots.
local MAX_LISTING_AMOUNT = 50000

local function remote(name)
    local net = RS:FindFirstChild("Network")
    local rf = net and net:FindFirstChild(name)
    if rf and rf:IsA("RemoteFunction") then return rf end
    return nil
end

local function inventoryStore()
    local ok, cmds = pcall(function() return require(RS.Library.Client.InventoryCmds) end)
    if not ok or type(cmds) ~= "table" or type(cmds.State) ~= "function" then
        return nil
    end
    local okState, st = pcall(cmds.State)
    if not okState or type(st) ~= "table" then return nil end
    local container = st.container
    if type(container) ~= "table" then return nil end
    local store = container._store
    return type(store) == "table" and store or nil
end

-- Accept an item index on the class or on its individual stacks.
-- Only list when the index and item agree on the identity.
local function collectOffers(store)
    local offers, readable, hasEntries = {}, false, false
    local function collect(className, index)
        if type(index) ~= "table" then return end
        readable = true
        for uid, item in pairs(index) do
            hasEntries = true
            if offers[uid] then continue end
            local offer = Booths.normalizeItem(item)
            if offer and type(uid) == "string" and uid ~= "" and offer.uid == uid
                and type(offer.id) == "string" and offer.id ~= ""
                and (not offer.className or offer.className == className)
                and type(offer.amount) == "number" and Presets.Gems(offer.amount) then
                offer.className = className
                offer.amount = math.min(offer.amount, MAX_LISTING_AMOUNT)
                offers[uid] = offer
            end
        end
    end
    for className, bucket in pairs(store._byType) do
        if typeof(className) == "Instance" then className = className.Name end
        if type(className) ~= "string" or type(bucket) ~= "table" then continue end
        if type(bucket._byStack) == "table" then
            if not next(bucket._byStack) then readable = true end
            for _, group in pairs(bucket._byStack) do
                if type(group) == "table" then collect(className, group._byUID) end
            end
        end
        collect(className, bucket._byUID)
    end
    if not readable or (hasEntries and not next(offers)) then return nil end
    return offers
end

local function boothFolder()
    local things = workspace:FindFirstChild("__THINGS")
    return things and things:FindFirstChild("Booths")
end

function Selling.new(services)
    return setmetatable({
        services = services,
        receipts = services.Webhooks and SaleReceipts.new(services),
        state = nil,
        running = false,
        worker = nil,
        phase = "idle",
        revision = 0,
        notices = {},
        nextListingAt = 0,
        listedUids = {},
        removals = {},
        signCache = {},
        attemptedSpots = {},
        rapReaders = {},
    }, Selling)
end

-- The worker can run without access to UI instances. The window reads
-- these values independently, including while a request is in flight.
function Selling:setStatus(text)
    self.status = text
end

function Selling:setState(state)
    self.state = state
    if not state.SellEnabled then table.clear(self.signCache) end
    self.revision += 1
    self.lastNotice = nil
    self.retryAt, self.claimRetryAt = 0, 0
    self.claimArrival = nil
    self.rejected = {}
    table.clear(self.attemptedSpots)
    self.rapReaders = {}
    self.stockEmpty, self.emptyChecks = false, 0
    self.phase = "idle"
    self:setStatus(nil)
end

function Selling:notify(text)
    local now = os.clock()
    if self.lastNotice == text and now - self.noticeAt < 30 then return end
    self.lastNotice, self.noticeAt = text, now
    if #self.notices >= 40 then table.remove(self.notices, 1) end
    table.insert(self.notices, text)
end

local function vacant(owner)
    if owner == nil or owner == false or owner == 0 or owner == -1 then return true end
    if type(owner) ~= "string" then return false end
    local label = owner:match("^%s*(.-)%s*$"):lower()
    return label == "" or label == "0" or label == "-1" or label == "unclaimed" or label == "unclaimed booth"
end

-- Some booth layouts group models under folders. Stop at an owned model
-- so its decorations can never be mistaken for unclaimed booths.
local function ownedIn(container, userId)
    for _, child in ipairs(container:GetChildren()) do
        if not (child:IsA("Model") or child:IsA("Folder")) then continue end
        local owner = child:GetAttribute("Owner")
        if tonumber(owner) == userId then return child end
        if vacant(owner) and not child:FindFirstChild("Interact") then
            local nested = ownedIn(child, userId)
            if nested then return nested end
        end
    end
end

function Selling:ownBooth(userId)
    local folder = boothFolder()
    if folder then return ownedIn(folder, userId) end
end

-- A free sign only tells us that a claim may be possible. Only the
-- confirmed owner's booth supplies a destination for this character.
function Selling:finishArrival(player, booth)
    local arrival = self.claimArrival
    if not arrival then return end
    local character = player.Character
    if os.clock() >= arrival.expires or character ~= arrival.character
        or character:FindFirstChild("HumanoidRootPart") ~= arrival.root then
        self.claimArrival = nil
        return
    end
    if not booth then return end
    local spot = booth:FindFirstChild("Interact", true)
    if not spot or not spot:IsA("BasePart") or not spot.CFrame then return end
    self.claimArrival = nil
    local node = spot
    while node and node ~= booth do
        local owner = node:GetAttribute("Owner")
        if not vacant(owner) and tonumber(owner) ~= player.UserId then return end
        node = node.Parent
    end
    if node ~= booth then return end
    local target = spot.CFrame + spot.CFrame.LookVector * -2 + Vector3.new(0, 3, 0)
    if (arrival.root.Position - target.Position).Magnitude > 3 then
        arrival.root.CFrame = target
    end
end

-- Recheck the complete path before claiming. The immediate parent may
-- just be a parts folder, and the original booth may have been replaced.
local function available(spot, folder)
    if not folder or not spot.Parent or spot.Name ~= "Interact" then return false end
    local node = spot
    while node and node ~= folder do
        if not vacant(node:GetAttribute("Owner")) then return false end
        node = node.Parent
    end
    return node == folder
end

function Selling:freeBoothSpot()
    local folder = boothFolder()
    if not folder then return nil, "Waiting for plaza booths" end
    local character = self.services.Player.Character
    local origin = character and character:FindFirstChild("HumanoidRootPart")
    local best, bestDistance
    local occupied, missing = 0, 0
    -- Stay inside the booth collection and skip the panels of occupied booths.
    local function inspect(container)
        local found = false
        for _, child in ipairs(container:GetChildren()) do
            if child:IsA("Model") or child:IsA("Folder") then
                if not vacant(child:GetAttribute("Owner")) then
                    occupied += 1
                    found = true
                elseif inspect(child) then
                    found = true
                elseif child:IsA("Model") then
                    missing += 1
                    found = true
                end
            elseif child.Name == "Interact" and child:IsA("BasePart") then
                found = true
                if not vacant(child:GetAttribute("Owner")) then
                    occupied += 1
                    continue
                end
                if self.attemptedSpots[child] then continue end
                local distance = origin and (origin.Position - child.Position).Magnitude or math.huge
                if not bestDistance or distance < bestDistance then
                    best, bestDistance = child, distance
                end
            end
        end
        return found
    end
    inspect(folder)
    if best then return best end
    local unresolved = 0
    if origin then
        local spot, count, recheck = BoothSigns.nearest(self.signCache, workspace, origin, vacant, os.clock(), self.attemptedSpots)
        if spot then
            return spot, ("%d free • %d occupied • Claiming"):format(count, occupied), recheck
        end
        unresolved = count
    end
    -- All remaining candidates have had a turn. Retry the nearest one,
    -- including when only one free booth is visible.
    if next(self.attemptedSpots) then
        table.clear(self.attemptedSpots)
        return self:freeBoothSpot()
    end
    if unresolved > 0 then
        local noun = unresolved == 1 and "sign" or "signs"
        return nil, ("%d occupied • %d free %s without a location"):format(occupied, unresolved, noun)
    end
    if missing > 0 then return nil, ("%d occupied • %d missing interaction points"):format(occupied, missing) end
    if occupied > 0 then return nil, ("%d occupied • No free signs detected"):format(occupied) end
    return nil, "Waiting for booth models to load"
end

-- Price for a row: its own price first, then live RAP when the identity
-- supports a reference price. Cached per row identity.
function Selling:priceFor(row)
    if row.price ~= nil then
        if row.rapPercent ~= nil then return nil end
        return Presets.Gems(row.price)
    end
    if not Presets.RapOffset(row.rapPercent) then return nil end
    local key = Presets.RuleKey(row)
    local reader = self.rapReaders[key]
    if reader == nil then
        reader = Rap.reader(row) or false
        self.rapReaders[key] = reader
    end
    if reader == false then return nil end
    local ok, value = pcall(reader)
    if ok then return Presets.RapPrice(value, row.rapPercent) end
    return nil
end

-- Match only a UID or a specific class and item ID, even for stale in-memory rules.
function Selling:planListings(rows, offers, booth)
    local byName = {}
    for _, offer in pairs(offers) do
        local class = offer.className:lower()
        local key = class .. "\0" .. offer.id:lower()
        byName[key] = byName[key] or {}
        table.insert(byName[key], offer)
    end
    local prices, order, blocked, conflicts = {}, {}, {}, false
    for _, row in ipairs(rows) do
        if not Presets.isSellIdentity(row) then continue end
        -- An unpriced finish still blocks overlapping prices for the same item.
        local held = row.price == nil and row.rapPercent == nil
        if row.enabled == false and not held then continue end
        local candidates
        if row.uid then
            candidates = { offers[row.uid] }
        else
            candidates = byName[row.class:lower() .. "\0" .. row.name:lower()]
        end
        if not candidates or #candidates == 0 then continue end
        local price = self:priceFor(row)
        for _, offer in ipairs(candidates) do
            local uid = offer.uid
            if not Booths.itemMatch(row, offer) then continue end
            if held then blocked[uid] = true continue end
            if prices[uid] == nil then
                table.insert(order, uid)
                prices[uid] = price or false
            elseif prices[uid] ~= (price or false) then
                conflicts, prices[uid] = true, false
            end
        end
    end
    local plan, hasStock = {}, false
    for _, uid in ipairs(order) do
        local offer, price = offers[uid], prices[uid]
        local replace
        if self.listedUids[uid] then
            replace = booth and self:activeRelist(offer, price, booth)
            if not replace then continue end
        end
        hasStock = true
        if not blocked[uid] and price then
            table.insert(plan, { offer = offer, price = price, replace = replace })
        end
    end
    return plan, conflicts, hasStock
end

-- Don't interpret a missing panel as an empty booth. Include newly accepted
-- listings in the count while waiting for the visible rows to catch up.
function Selling:room(booth)
    local scroll = booth:FindFirstChild("PetScroll", true)
    if not scroll then return 0 end
    local cap = math.min(RUN_LISTING_CAP, tonumber(booth:GetAttribute("BoothSlots")) or RUN_LISTING_CAP)
    if self.booth ~= booth then
        self.booth, self.pendingListings = booth, {}
    end
    -- A sale and a new listing can arrive together without changing the count.
    local used, visible, listed = 0, {}, {}
    local snapshot = self.receipts and self.receipts.last
    for _, row in ipairs(scroll:GetChildren()) do
        if row:IsA("Frame") or row:FindFirstChild("Buy") then
            used += 1
            local key = row.Name or row
            visible[key] = (visible[key] or 0) + 1
            -- A visible listing can have a different ID from its inventory stack.
            local item = snapshot and snapshot.items[key]
            local uid = (item and item.uid) or key
            listed[uid] = true
            self.pendingListings[uid] = nil
        end
    end
    self.visibleRows, self.visibleUids = visible, listed
    -- An unrelated manual row cannot confirm an outstanding submission.
    local occupied = used
    for uid, record in pairs(self.pendingListings) do
        -- A confirmed stack can sell before the panel ever draws its row.
        if record.removed then self.pendingListings[uid] = nil else occupied += 1 end
    end
    return math.max(0, math.floor(cap) - occupied), occupied
end

-- Prefer untried stacks. If everything has been refused, retry only the
-- oldest eligible one so a long list cannot starve the later rows.
function Selling:queueListings(plan, now)
    local ready, rejected, oldest = {}, {}, nil
    for _, entry in ipairs(plan) do
        local uid = entry.offer.uid
        if not entry.replace and self:reserved(uid) then continue end
        local retry = self.rejected[uid]
        if not retry then
            table.insert(ready, entry)
        else
            rejected[uid] = retry
            if retry <= now and (not oldest or retry < rejected[oldest.offer.uid]) then
                oldest = entry
            end
        end
    end
    self.rejected = rejected
    if #ready == 0 and oldest then table.insert(ready, oldest) end
    return ready
end

function Selling:reserved(uid)
    local snapshot = self.receipts and self.receipts.last
    return self.visibleUids[uid] or (snapshot and snapshot.byUid[uid] ~= nil)
end

function Selling:activeRelist(offer, price, booth)
    if not self.receipts or self.removals[offer.uid] then return nil end
    local key = self.receipts:replacementKey(offer, price, booth)
    if key and self.visibleRows[key] == 1 then return key end
    return nil
end

-- Never create a replacement from the pre-removal inventory. A later pass
-- must see both the row and its reservation gone from the same booth.
function Selling:confirmRemovals(booth)
    local snapshot = self.receipts and self.receipts.last
    if not snapshot then return end
    for uid, pending in pairs(self.removals) do
        if pending.confirmed and pending.booth == booth and pending.id == snapshot.booth
            and not self.visibleRows[pending.key] and not snapshot.items[pending.key]
            and not self:reserved(uid) then
            self.listedUids[uid], self.removals[uid] = nil, nil
        end
    end
end

-- Inventory includes reserved units. Wait for two clear passes in the same
-- booth before allowing the ordinary price and capacity checks to run again.
function Selling:confirmReturns(booth, offers)
    local checking = false
    local snapshot = self.receipts and self.receipts.last
    for uid, record in pairs(self.listedUids) do
        local departure = record.departure
        if not departure or self.removals[uid] then continue end
        local offer = offers[uid]
        if record.booth ~= booth or not snapshot or snapshot.booth ~= departure.booth
            or self.visibleRows[departure.key] or snapshot.items[departure.key] or self:reserved(uid) then
            departure.clear = nil
        elseif departure.waitForStockChange and offer and offer.amount == departure.amount then
            -- Do not submit a sold stack while inventory still shows its old quantity.
            departure.clear = nil
        elseif departure.clear then
            self.listedUids[uid] = nil
        else
            if not offer then departure.waitForStockChange = false end
            departure.clear = true
            checking = true
        end
    end
    return checking
end

function Selling:current(revision)
    local scanner = self.services.Scanner
    return self.running and self.revision == revision and self.state == self.services.State
        and self.state.SellEnabled == true and not scanner.inTransit and not scanner.stopped
        and (not self.state.CycleEnabled or os.time() < (self.services.CycleDeadline or 0))
        and TradeCycle.canList(self.services)
end

function Selling:runOnce()
    local revision, player = self.revision, self.services.Player
    local scanner = self.services.Scanner
    if not self:current(revision) then
        if self.running and self.revision == revision and self.state and self.state.SellEnabled then
            self:setStatus(scanner.inTransit and "Changing servers" or "Waiting for the sell phase")
        end
        return
    end
    if os.clock() < self.retryAt then return end
    if scanner.busy then return self:setStatus("Waiting for the scanner") end
    local booth = self:ownBooth(player.UserId)
    self:finishArrival(player, booth)
    -- Throttle repeated claims, not confirmation of a successful claim.
    if not booth and os.clock() < self.claimRetryAt then return end
    self.stockEmpty = false
    local occupied = 0
    if booth then
        if next(self.attemptedSpots) then table.clear(self.attemptedSpots) end
        local room
        room, occupied = self:room(booth)
        if occupied then self:confirmRemovals(booth) end
        if room == 0 then
            self.emptyChecks = 0
            return self:setStatus(occupied and "Booth full • Waiting for a sale" or "Waiting for the booth panel")
        end
        -- Check capacity on the usual tick, but build a fresh plan only when due.
        if os.clock() < self.nextListingAt then return self:setStatus("Waiting for next listing") end
    end
    local store = inventoryStore()
    if not self:current(revision) then return end
    if not store or type(store._byType) ~= "table" then
        self.emptyChecks = 0
        return self:setStatus("Waiting for inventory")
    end
    local offers = collectOffers(store)
    if not offers then
        self.emptyChecks = 0
        return self:setStatus("No readable inventory items")
    end
    local checkingReturns = booth and self:confirmReturns(booth, offers)
    local plan, conflicts, hasStock = self:planListings(self.state.SellItems, offers, booth)
    if not self:current(revision) then return end
    -- Require two readable, empty observations. Pending listings count as occupied.
    if self.state.BalanceCycle and not hasStock and not checkingReturns and not next(self.removals)
        and occupied == 0 and boothFolder() and (booth or not self.booth) and next(store._byType) then
        self.emptyChecks = (self.emptyChecks or 0) + 1
        self.stockEmpty = self.emptyChecks >= 2
    else
        self.emptyChecks = 0
    end
    if conflicts then self:notify("Sell skipped items with conflicting prices. Review overlapping rules.") end
    if #plan == 0 then
        for _, pending in pairs(self.removals) do
            if not pending.confirmed then return self:setStatus("Relist on hold • Check alerts") end
        end
        if next(self.removals) then return self:setStatus("Waiting for booth update") end
        if checkingReturns then return self:setStatus("Checking returned stock") end
        return self:setStatus(conflicts and "Check overlapping sell prices"
            or hasStock and "Check held items and RAP prices"
            or "No unlisted items match enabled prices")
    end

    if not booth then
        local character = player.Character
        local hrp = character and character:FindFirstChild("HumanoidRootPart")
        if not hrp then return self:setStatus("Waiting for your character") end
        local interact, status, recheck = self:freeBoothSpot()
        if not interact then return self:setStatus(status) end
        self:setStatus(status or "Claiming a booth")
        -- Recheck availability next frame without moving to a tentative spot.
        task.wait()
        if not self:current(revision) then return end
        local stillFree = if recheck then recheck() else available(interact, boothFolder())
        if player.Character ~= character or character:FindFirstChild("HumanoidRootPart") ~= hrp
            or not stillFree or self:ownBooth(player.UserId) then
            return self:setStatus("Checking booth ownership")
        end
        local claim = remote("Booths_ClaimAnyBooth")
        if not claim then return self:setStatus("Booth claiming unavailable") end
        local claimed = scanner:withListingLock(function()
            self.claimRetryAt = os.clock() + CLAIM_DELAY
            self.attemptedSpots[interact] = true
            return claim:InvokeServer()
        end)
        if self:current(revision) then
            if claimed == true then
                self.claimRetryAt = os.clock() + CLAIM_DELAY
                self.claimArrival = {
                    character = character, root = hrp, expires = self.claimRetryAt,
                }
            end
            self:setStatus(claimed == true and "Checking booth ownership" or "Claim not confirmed • Retrying")
        end
        -- Verify ownership, inventory and prices again on the next pass.
        return
    end

    plan = self:queueListings(plan, os.clock())
    if #plan == 0 then
        return self:setStatus(next(self.rejected) and "Waiting to retry declined items" or "Matching stacks already listed")
    end
    local rf = remote("Booths_CreateListing")
    if not rf then return self:setStatus("Listing unavailable") end
    self:setStatus("Listing items")
    for _, entry in ipairs(plan) do
        if not self:current(revision) or self:ownBooth(player.UserId) ~= booth then break end
        local room = self:room(booth)
        if room == 0 or scanner.busy then break end
        local offer = entry.offer
        if entry.replace then
            local key = self:activeRelist(offer, entry.price, booth)
            if key ~= entry.replace then continue end
            local remove = remote("Booths_RemoveListing")
            if not remove then return self:setStatus("Delisting unavailable") end
            local pending = { key = key, booth = booth, id = self.receipts.last.booth }
            local removed = scanner:withListingLock(function()
                -- Keep uncertain outcomes on hold even if the request throws.
                self.removals[offer.uid] = pending
                return remove:InvokeServer(key)
            end)
            if removed == true then
                pending.confirmed = true
                self.rejected[offer.uid] = nil
            elseif removed == false then
                self.removals[offer.uid] = nil
                self.rejected[offer.uid] = os.clock() + REJECTION_DELAY
            end
            if not self:current(revision) then return end
            if removed ~= true then
                self:setStatus("Relist not confirmed • Check alerts")
                self:notify(("Sell: %s — %s"):format(offer.id, removed == false
                    and "Removal declined. Retrying later." or "Removal unconfirmed. Check your booth."))
                break
            end
            -- Do not use any more of this plan after a successful removal.
            self:setStatus("Waiting for booth update")
            break
        end
        if self:reserved(offer.uid) then continue end
        -- Never replay an ambiguous request automatically after a transport error.
        local success, reason = scanner:withListingLock(function()
            local pending = {}
            self.listedUids[offer.uid], self.pendingListings[offer.uid] = pending, pending
            return rf:InvokeServer(offer.uid, entry.price, offer.amount)
        end)
        if success == true then
            -- Count from acknowledgement, even if a preset changed during the request.
            self.nextListingAt = os.clock() + LISTING_DELAY
            if self.receipts then
                local record = self.receipts:listed(offer, entry.price, booth)
                self.listedUids[offer.uid], self.pendingListings[offer.uid] = record, record
            end
        elseif success == false then
            self.listedUids[offer.uid] = nil
            self.pendingListings[offer.uid] = nil
        end
        if not self:current(revision) then return end
        if success ~= true then
            -- Only a definite refusal releases this stack. Uncertain submissions
            -- stay reserved and must never be resubmitted automatically.
            local detail = "Listing not confirmed. Check your booth."
            if success == false then
                self.rejected[offer.uid] = os.clock() + REJECTION_DELAY
                detail = "Listing declined. Check your booth."
            else
                self.retryAt = os.clock() + 10
            end
            if type(reason) == "string" and reason ~= "" then detail = reason end
            self:setStatus("Listing not confirmed • Check alerts")
            self:notify(("Sell: %s ×%d — %s"):format(offer.id, offer.amount, detail))
            break
        end
        self.rejected[offer.uid] = nil
        if not next(self.removals) then self:setStatus("Listed 1 • Checking stock") end
        self:notify("Sell: listed 1 stack.")
        return
    end
end

local function tick(self)
    local changed, reason = TradeCycle.advance(self.services, os.time())
    if changed then self.refreshPending = true end
    if reason then self:notify("Cycle paused. " .. reason) end
    local state = self.state
    local hooks = self.services.Webhooks
    local reporting = hooks and (hooks.Reports or (hooks.Routes and hooks.Routes["Auto sell"]))
    -- Manual listings can sell with no active sell rules or automation.
    if self.receipts and not self.receipts.connection and RS.FindFirstChild
        and ((state and state.SellEnabled) or reporting) then
        pcall(self.receipts.connect, self.receipts, RS)
    end
    if not state or state.SellEnabled ~= true then
        self.phase = "idle"
        return
    end
    local rows = state.SellItems
    if type(rows) ~= "table" or not Presets.hasActiveSellRule(rows) then
        self.phase = "idle"
        return self:setStatus("Enable an item with a sell price")
    end
    self.phase = "selling"
    self:runOnce()
end

function Selling:start()
    if self.running then return end
    local worker = {}
    self.running, self.worker = true, worker
    task.spawn(function()
        while self.worker == worker do
            local ok, err = pcall(tick, self)
            if not ok and self.worker == worker then
                self.phase = "idle"
                self.retryAt = os.clock() + 10
                self:setStatus("Sell interrupted • Check alerts")
                self:notify("Sell interrupted: " .. tostring(err))
            end
            -- Wake at the deadline instead of rounding 1.5 seconds up to two ticks.
            local remaining = self.nextListingAt - os.clock()
            task.wait(remaining > 0 and math.min(1, remaining) or 1)
        end
    end)
end

function Selling:stop()
    if self.receipts then self.receipts:stop() end
    self.running, self.worker = false, nil
    self.claimArrival = nil
    table.clear(self.signCache)
    table.clear(self.attemptedSpots)
    self.phase = "idle"
    self.revision += 1
end

return Selling