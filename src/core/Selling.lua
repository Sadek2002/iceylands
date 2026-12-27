-- Sell coordinator: claims a booth in the Trading Plaza and lists every
-- item on the sell list. Runs as a state machine on a 1s tick while
-- SellEnabled.
--
-- Booth protocol (live-verified):
--   Claim: stand near a free booth, then
--     RS.Network.Booths_ClaimAnyBooth:InvokeServer() -> true when claimed.
--     Free booths are the models in workspace.__THINGS.Booths without an
--     Owner attribute; a claimed booth carries Owner = UserId.
--   Listing (confirmations are client-side prompts only; the RFs take the
--   final values, so call them directly):
--     Single stack:      Booths_CreateListing:InvokeServer(uid, pricePerUnit, amount)
--     Uniform-price set: Booths_CreateListings:InvokeServer({uid, ...}, pricePerUnit)
--   Inventory: require(RS.Library.Client.InventoryCmds).State().container._store
--     ._byType.<Class>._byStack.<stackKey>._byUID.<uid> -> item with _data/_uid.
--
-- Pricing: each sell row's own price; rows without a price fall back to live
-- RAP when the item identity supports it (Rap.reader). Rows with neither are
-- skipped, never listed at a guessed price.
--
-- Hopping: no free booth anywhere -> hop. Listings placed -> hop when
-- HopEnabled, so the next run starts on a fresh server.

local Runtime = _G.IceylandsLoader
local Booths = Runtime.LoadModule("src/core/Booths.lua")
local Rap = Runtime.LoadModule("src/core/Rap.lua")

local Selling = {}
Selling.__index = Selling

local RS = game:GetService("ReplicatedStorage")

-- The client caps a booth at min(BoothSlots, clamp(FFlags.BoothMaxSlots, 4, 100)
-- or 25). The flag is not readable from here, so cap a run at the documented
-- default; the server rejects anything past the real cap anyway.
local RUN_LISTING_CAP = 25

local function remote(name)
    local net = RS:FindFirstChild("Network")
    local rf = net and net:FindFirstChild(name)
    if rf and rf:IsA("RemoteFunction") then return rf end
    return nil
end

local function inventoryStore()
    local ok, cmds = pcall(require, RS.Library.Client.InventoryCmds)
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

-- Inventory item -> the offer shape Booths.itemMatch and normalizeItem use.
local function offerOf(item)
    if type(item) ~= "table" then return nil end
    local data = item._data
    if type(data) ~= "table" then return nil end
    local uid = item._uid
    if type(uid) ~= "string" or uid == "" then return nil end
    local offer = {
        uid = uid,
        id = data.id,
        amount = tonumber(data._am) or 1,
        tier = tonumber(data.tn),
        pt = data.pt,
        sh = data.sh == true,
        finish = Booths.finishOf(data),
        name = type(data.name) == "string" and data.name or nil,
    }
    return offer
end

-- Every inventory item, keyed by uid, with its class label attached.
local function collectOffers(store)
    local offers = {}
    local byType = store._byType
    if type(byType) ~= "table" then return offers end
    for className, bucket in pairs(byType) do
        local stacks = type(bucket) == "table" and bucket._byStack
        if type(stacks) == "table" then
            for _, group in pairs(stacks) do
                local byUid = type(group) == "table" and group._byUID
                if type(byUid) == "table" then
                    for uid, item in pairs(byUid) do
                        local offer = offerOf(item)
                        if offer then
                            offer.className = className
                            offers[uid] = offer
                        end
                    end
                end
            end
        end
    end
    return offers
end

local function boothFolder()
    local things = workspace:FindFirstChild("__THINGS")
    local booths = things and things:FindFirstChild("Booths")
    return booths and booths:IsA("Folder") and booths or nil
end

function Selling.new(services)
    return setmetatable({
        services = services,
        state = nil,
        running = false,
        worker = nil,
        phase = "idle",
        listedUids = {},
        rapReaders = {},
    }, Selling)
end

function Selling:setState(state)
    self.state = state
    self.listedUids = {}
    self.rapReaders = {}
    self.phase = "idle"
end

function Selling:notify(text)
    local toasts = self.services and self.services.Toasts
    if toasts then toasts:Push(text) end
end

-- The booth this player already owns, or nil.
function Selling:ownBooth(userId)
    local folder = boothFolder()
    if not folder then return nil end
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") then
            local owner = model:GetAttribute("Owner")
            if tonumber(owner) == userId then
                return model
            end
        end
    end
    return nil
end

-- Closest booth without an owner, with the spot to stand for ClaimAnyBooth.
function Selling:freeBoothSpot(userId)
    local folder = boothFolder()
    if not folder then return nil end
    local character = self.services.Player.Character
    local origin = character and character:FindFirstChild("HumanoidRootPart")
    local best, bestDistance
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") and tonumber(model:GetAttribute("Owner")) ~= userId then
            local interact = model:FindFirstChild("Interact")
            if interact and interact:IsA("BasePart") then
                local distance = origin and (origin.Position - interact.Position).Magnitude or math.huge
                if not bestDistance or distance < bestDistance then
                    best, bestDistance = interact, distance
                end
            end
        end
    end
    return best
end

-- Price for a row: its own price first, then live RAP when the identity
-- supports a reference price. Cached per row identity.
function Selling:priceFor(row)
    local price = tonumber(row.price)
    if price and price >= 1 then return price end
    local key = row.uid or table.concat({ row.name or "", row.class or "", row.finish or "", row.tier or "" }, "|")
    local reader = self.rapReaders[key]
    if reader == nil then
        reader = Rap.reader(row) or false
        self.rapReaders[key] = reader
    end
    if reader == false then return nil end
    local ok, value = pcall(reader)
    if ok and type(value) == "number" and value >= 1 then
        return math.floor(value)
    end
    return nil
end

-- Match the enabled sell rows against the inventory and group the matches by
-- price. Returns { { price, offers = {...} }, ... } in row order.
function Selling:planListings(rows, offers)
    local groups, order = {}, {}
    for _, row in ipairs(rows) do
        if row.enabled ~= false then
            local price = self:priceFor(row)
            if price then
                for uid, offer in pairs(offers) do
                    if not self.listedUids[uid] and Booths.itemMatch(row, offer) then
                        local group = groups[price]
                        if not group then
                            group = { price = price, offers = {} }
                            groups[price] = group
                            order[#order + 1] = group
                        end
                        group.offers[#group + 1] = offer
                    end
                end
            end
        end
    end
    return order
end

function Selling:placeListing(group)
    local rf = remote("Booths_CreateListing")
    local rfs = remote("Booths_CreateListings")
    if not rf then return 0, "no listing remote" end
    if #group.offers == 1 then
        local offer = group.offers[1]
        local ok, success, err = pcall(rf.InvokeServer, rf, offer.uid, group.price, offer.amount)
        if not ok then return 0, tostring(success) end
        if success == true then
            self.listedUids[offer.uid] = true
            return 1
        end
        return 0, type(err) == "string" and err or "server refused the listing"
    end
    if not rfs then
        -- Fallback: one call per stack.
        local placed = 0
        for _, offer in ipairs(group.offers) do
            local ok, success = pcall(rf.InvokeServer, rf, offer.uid, group.price, offer.amount)
            if ok and success == true then
                self.listedUids[offer.uid] = true
                placed += 1
            end
        end
        return placed
    end
    local uids = {}
    for _, offer in ipairs(group.offers) do uids[#uids + 1] = offer.uid end
    local ok, count = pcall(rfs.InvokeServer, rfs, uids, group.price)
    if not ok then return 0, tostring(count) end
    local placed = tonumber(count) or 0
    for _, offer in ipairs(group.offers) do
        -- The server lists stacks in call order; mark the first `placed` uids.
        if placed <= 0 then break end
        self.listedUids[offer.uid] = true
        placed -= 1
    end
    return tonumber(count) or 0
end

function Selling:hop()
    local scanner = self.services and self.services.Scanner
    if not scanner or not scanner.hopNow then
        self:notify("Sell: Auto hop is off, staying on this server.")
        return
    end
    local ok, err = pcall(scanner.hopNow, scanner)
    if not ok then
        self:notify("Sell hop failed: " .. tostring(err))
    end
end

function Selling:runOnce()
    local state = self.state
    local player = self.services.Player
    local character = player.Character
    local hrp = character and character:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    -- Reuse a booth this player already owns, otherwise claim the nearest
    -- free one by standing at its Interact part.
    if not self:ownBooth(player.UserId) then
        local interact = self:freeBoothSpot(player.UserId)
        if not interact then
            self:notify("Sell: no free booths. Hopping to find one.")
            self:hop()
            return
        end
        hrp.CFrame = interact.CFrame + interact.CFrame.LookVector * -2 + Vector3.new(0, 3, 0)
        task.wait(0.3)
        local claim = remote("Booths_ClaimAnyBooth")
        if not claim then
            self:notify("Sell: claim remote missing.")
            return
        end
        local ok, claimed = pcall(claim.InvokeServer, claim)
        if not ok or claimed ~= true then
            -- Another player may have taken it between the scan and the call;
            -- the next tick retries the next nearest free booth.
            return
        end
        self:notify("Sell: booth claimed.")
    end

    local store = inventoryStore()
    if not store then return end
    local offers = collectOffers(store)
    local groups = self:planListings(state.SellItems or {}, offers)
    if #groups == 0 then return end

    local placed, failures = 0, nil
    for _, group in ipairs(groups) do
        if placed >= RUN_LISTING_CAP then
            self:notify(("Sell: listed %d items; booth slot cap reached."):format(placed))
            return
        end
        local room = RUN_LISTING_CAP - placed
        if #group.offers > room then
            group.offers = { table.unpack(group.offers, 1, room) }
        end
        local count, err = self:placeListing(group)
        placed += count
        if err then failures = err end
    end
    if placed > 0 then
        self:notify(("Sell: listed %d item%s."):format(placed, placed == 1 and "" or "s"))
    end
    if failures then
        self:notify("Sell: " .. tostring(failures))
    end
    if placed > 0 and state.HopEnabled then
        self:hop()
    end
end

local function tick(self)
    local state = self.state
    if not state or state.SellEnabled ~= true then
        self.phase = "idle"
        return
    end
    local rows = state.SellItems
    if type(rows) ~= "table" or #rows == 0 then
        self.phase = "idle"
        return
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
                self:notify("Sell interrupted: " .. tostring(err))
            end
            task.wait(1)
        end
    end)
end

function Selling:stop()
    self.running, self.worker = false, nil
    self.phase = "idle"
    self.listedUids = {}
end

return Selling