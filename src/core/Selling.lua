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
local REJECTION_DELAY = 30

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
        listedUids = {},
        relisting = {},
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

-- Validate the complete path again after moving. The immediate parent may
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
function Selling:planListings(rows, offers)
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
            if (self.listedUids[uid] and not self.relisting[uid]) or not Booths.itemMatch(row, offer) then continue end
            if held then blocked[uid] = true continue end
            if prices[uid] == nil then
                table.insert(order, uid)
                prices[uid] = price or false
            elseif prices[uid] ~= (price or false) then
                conflicts, prices[uid] = true, false
            end
        end
    end
    local plan = {}
    for _, uid in ipairs(order) do
        if not blocked[uid] and prices[uid] then table.insert(plan, { offer = offers[uid], price = prices[uid] }) end
    end
    return plan, conflicts, #order > 0
end

-- Don't interpret a missing panel as an empty booth. Include newly accepted
-- listings in the count while waiting for the visible rows to catch up.
function Selling:room(booth)
    local scroll = booth:FindFirstChild("PetScroll", true)
    if not scroll then return 0 end
    local cap = math.min(RUN_LISTING_CAP, tonumber(booth:GetAttribute("BoothSlots")) or RUN_LISTING_CAP)
    if self.booth ~= booth then
        self.booth, self.pendingCount, self.visibleRows = booth, 0, {}
    end
    -- A sale and a new listing can arrive together without changing the count.
    local used, added, visible, listed = 0, 0, {}, {}
    local snapshot = self.receipts and self.receipts.last
    for _, row in ipairs(scroll:GetChildren()) do
        if row:IsA("Frame") or row:FindFirstChild("Buy") then
            used += 1
            local key = row.Name or row
            visible[key] = (visible[key] or 0) + 1
            -- A visible listing can have a different ID from its inventory stack.
            local item = snapshot and snapshot.items[key]
            listed[(item and item.uid) or key] = true
            if visible[key] > (self.visibleRows[key] or 0) then added += 1 end
        end
    end
    self.visibleRows, self.visibleUids = visible, listed
    self.pendingCount = math.max(0, self.pendingCount - added)
    local occupied = used + self.pendingCount
    return math.max(0, math.floor(cap) - occupied), occupied
end

-- Prefer untried stacks. If everything has been refused, retry only the
-- oldest eligible one so a long list cannot starve the later rows.
function Selling:queueListings(plan, now)
    local ready, rejected, oldest = {}, {}, nil
    for _, entry in ipairs(plan) do
        local uid = entry.offer.uid
        if self.visibleUids[uid] and not self.relisting[uid] then continue end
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

-- A listed stack can grow when Auto Buy adds more of the same item. Cancel
-- the old row and relist the whole stack instead of leaving the booth stale.
-- Listings keep their own amount, so only a changed stack needs a relist.
-- Returns the listing key used by Booths_RemoveListing, or nil.
function Selling:activeRelist(offer)
    local snapshot = self.receipts and self.receipts.last
    if not snapshot or type(snapshot.items) ~= "table" then return nil end
    for key, item in pairs(snapshot.items) do
        if type(item) == "table" and item.uid == offer.uid
            and item.id == offer.id and item.finish == offer.finish
            and item.tier == offer.tier
            and (not item.className or not offer.className or item.className == offer.className)
            and item.amount ~= offer.amount then
            return key
        end
    end
    return nil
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
    -- Throttle repeated claims, not confirmation of a successful claim.
    if not booth and os.clock() < self.claimRetryAt then return end
    self.stockEmpty = false
    local occupied = 0
    if booth then
        if next(self.attemptedSpots) then table.clear(self.attemptedSpots) end
        local room
        room, occupied = self:room(booth)
        if room == 0 then
            self.emptyChecks = 0
            return self:setStatus(occupied and "Booth full • Waiting for a sale" or "Waiting for the booth panel")
        end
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
    -- Track stacks that are already listed but no longer match the booth row.
    table.clear(self.relisting)
    for uid, offer in pairs(offers) do
        if self.listedUids[uid] then
            local active = self:activeRelist(offer)
            if active then self.relisting[uid] = active end
        end
    end
    local plan, conflicts, hasStock = self:planListings(self.state.SellItems, offers)
    if not self:current(revision) then return end
    -- Require two readable, empty observations. Pending listings count as occupied.
    if self.state.BalanceCycle and not hasStock and occupied == 0 and boothFolder()
        and (booth or not self.booth) and next(store._byType) then
        self.emptyChecks = (self.emptyChecks or 0) + 1
        self.stockEmpty = self.emptyChecks >= 2
    else
        self.emptyChecks = 0
    end
    if conflicts then self:notify("Sell skipped items with conflicting prices. Review overlapping rules.") end
    if #plan == 0 then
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
        hrp.CFrame = interact.CFrame + interact.CFrame.LookVector * -2 + Vector3.new(0, 3, 0)
        task.wait(0.3)
        if not self:current(revision) then return end
        local stillFree = if recheck then recheck() else available(interact, boothFolder())
        if player.Character ~= character or not stillFree or self:ownBooth(player.UserId) then
            return self:setStatus("Checking booth ownership")
        end
        local claim = remote("Booths_ClaimAnyBooth")
        if not claim then return self:setStatus("Booth claiming unavailable") end
        local claimed = scanner:withListingLock(function()
            self.claimRetryAt = os.clock() + 5
            self.attemptedSpots[interact] = true
            return claim:InvokeServer()
        end)
        if self:current(revision) then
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
    local placed, failed = 0, false
    for _, entry in ipairs(plan) do
        if not self:current(revision) or self:ownBooth(player.UserId) ~= booth then break end
        local room = self:room(booth)
        if room == 0 or scanner.busy then break end
        local offer = entry.offer
        if self.visibleUids[offer.uid] and not self.relisting[offer.uid] then continue end
        -- Relist: the stack changed since it was listed. Remove the stale row
        -- first so the booth shows one listing with the new total.
        local relist = self.relisting[offer.uid]
        if relist then
            local remove = remote("Booths_RemoveListing")
            if not remove then return self:setStatus("Delisting unavailable") end
            local removed = scanner:withListingLock(function()
                return remove:InvokeServer(relist)
            end)
            if not self:current(revision) then return end
            if removed ~= true then
                self.relisting[offer.uid] = nil
                self.retryAt = os.clock() + REJECTION_DELAY
                self:setStatus("Relist not confirmed • Check alerts")
                self:notify(("Sell: %s — old listing still there, retrying."):format(offer.id))
                break
            end
            self.relisting[offer.uid] = nil
        end
        -- A partial batch count cannot identify which UIDs actually succeeded.
        -- Never replay an ambiguous request automatically after a transport error.
        local success, reason = scanner:withListingLock(function()
            self.listedUids[offer.uid] = true
            self.pendingCount += 1
            return rf:InvokeServer(offer.uid, entry.price, offer.amount)
        end)
        if success == true and self.receipts then self.receipts:listed(offer, entry.price) end
        if success == false then
            self.listedUids[offer.uid] = nil
            self.pendingCount -= 1
        end
        if not self:current(revision) then return end
        if success ~= true then
            -- Only a definite refusal releases this stack. Uncertain submissions
            -- stay reserved and must never be resubmitted automatically.
            failed = true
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
        placed += 1
    end
    if placed > 0 and self:current(revision) then
        if not failed then self:setStatus("Listed " .. placed .. " • Checking stock") end
        self:notify(("Sell: listed %d stack%s."):format(placed, placed == 1 and "" or "s"))
    end
end

local function tick(self)
    local changed, reason = TradeCycle.advance(self.services, os.time())
    if changed then self.refreshPending = true end
    if reason then self:notify("Cycle paused. " .. reason) end
    local state = self.state
    if not state or state.SellEnabled ~= true then
        self.phase = "idle"
        return
    end
    local rows = state.SellItems
    if type(rows) ~= "table" or not Presets.hasActiveSellRule(rows) then
        self.phase = "idle"
        return self:setStatus("Enable an item with a sell price")
    end
    if self.receipts and not self.receipts.connection and RS.FindFirstChild then
        pcall(self.receipts.connect, self.receipts, RS)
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
            task.wait(1)
        end
    end)
end

function Selling:stop()
    if self.receipts then self.receipts:stop() end
    self.running, self.worker = false, nil
    table.clear(self.signCache)
    table.clear(self.attemptedSpots)
    self.phase = "idle"
    self.revision += 1
end

return Selling