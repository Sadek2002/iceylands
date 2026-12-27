-- Booth listings provider: scrapes claimed Trading Plaza booths in
-- Workspace.__THINGS.Booths and normalizes listing tables into one offer shape.
--
-- Live listing table shape (from getupvalues of the Buy button connection):
--   { DiamondCost = number, Item = {_data = {id, _am, tn}, _uid, Class = Instance},
--     ReadyTimestamp = number, Timestamp = number }
-- Broadcast item shape (remote captures): { uid, data = {id, _am, tn}, class }.
-- Both shapes are accepted by normalizeItem below.
local Runtime = _G.IceylandsLoader
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local Targets = Runtime.LoadModule("src/core/Targets.lua")
local LiveCatalog = Runtime.LoadModule("src/core/LiveCatalog.lua")

local Booths = {}

local function boothsFolder()
    local things = workspace:FindFirstChild("__THINGS")
    return things and things:FindFirstChild("Booths")
end

function Booths.plazaCount()
    local folder = boothsFolder()
    if not folder then
        return 0
    end
    local count = 0
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") and model:GetAttribute("Owner") then
            count += 1
        end
    end
    return count
end

-- Finish labels come from the live stack fields, verified on listings:
-- _data.pt 1 = Golden, 2 = Rainbow, nil/0 = Normal; _data.sh = Shiny.
-- Observed combos: Golden Shiny (pt 1 + sh), Rainbow Shiny (pt 2 + sh), Shiny (sh only).
Booths.Finishes = { "Normal", "Golden", "Rainbow", "Shiny", "Shiny Golden", "Shiny Rainbow" }
Booths.Tiers = Constants.TierOrder

-- Keep IDs and display names separate. A known non-exclusive ID must never
-- inherit a level from another pet with the same name.
local petIndex, retryAt
local function indexPets()
    local pets = game:GetService("ReplicatedStorage").Library.Directory.Pets
    if typeof(pets) == "Instance" then pets = require(pets) end
    if type(pets) ~= "table" then return nil end
    local byId, byName, hasLevels = {}, {}, false
    for id, pet in pairs(pets) do
        if type(pet) == "table" then
            local level = tonumber(pet.exclusiveLevel)
            if level ~= 1 and level ~= 2 and level ~= 3 then level = false end
            if level then hasLevels = true end
            byId[id] = level
            local name = pet.name or pet.DisplayName or pet.Name
            if type(name) == "string" and name ~= "" then
                if byName[name] ~= nil then byName[name] = false else byName[name] = level end
            end
        end
    end
    if hasLevels then return { byId = byId, byName = byName } end
end

local function exclusiveLevelOf(offer)
    if not petIndex then
        local now = os.clock()
        if retryAt and now < retryAt then return nil end
        retryAt = now + 3
        local ok, index = pcall(indexPets)
        if not ok or not index then return nil end
        petIndex = index
    end
    local level = petIndex.byId[offer.id]
    if level ~= nil then return level end
    return petIndex.byName[offer.name or offer.id]
end

function Booths.finishOf(offer)
    local pt = tonumber(offer.pt) or 0
    local color = pt == 1 and "Golden" or (pt == 2 and "Rainbow" or nil)
    if offer.sh == true then
        return color and ("Shiny " .. color) or "Shiny"
    end
    return color or "Normal"
end

local function classLabel(value)
    if typeof(value) == "Instance" then value = value.Name end
    if type(value) == "string" and value:find("%S") then return value end
end

local function descriptorLabel(value)
    if type(value) == "table" then
        return classLabel(value.Name) or classLabel(value.ClassName)
    end
end

-- Accepts the live item shape and the broadcast item shape.
function Booths.normalizeItem(item)
    if type(item) ~= "table" then
        return nil
    end
    local data = item._data or item.data
    if type(data) ~= "table" then
        return nil
    end
    return {
        uid = item._uid or item.uid,
        id = data.id,
        amount = data._am == nil and 1 or data._am,
        tier = type(data.tn) == "number" and data.tn or 0,
        className = classLabel(item.Class) or classLabel(item.class),
        pt = data.pt,
        sh = data.sh == true,
        finish = Booths.finishOf(data),
    }
end

-- The listing table lives in the upvalues of the Buy button's Activated
-- connection function. Live builds moved it inside the booth controller's
-- upvalue: ctrl.Listings[uid], where uid is the listing frame's name.
local function isListing(value)
    return type(value) == "table" and type(value.DiamondCost) == "number"
        and type(value.Item) == "table"
end

local function listingFromBuy(buy)
    if not getconnections or not getupvalues then
        return nil
    end
    local ok, conns = pcall(getconnections, buy.Activated)
    if not ok or type(conns) ~= "table" then
        return nil
    end
    local uid = buy.Parent and buy.Parent.Name
    for _, conn in ipairs(conns) do
        local ok2, ups = pcall(getupvalues, conn.Function)
        if ok2 and type(ups) == "table" then
            for _, value in ipairs(ups) do
                if isListing(value) then
                    return value
                elseif type(value) == "table" and type(value.Listings) == "table" then
                    -- All frames of a booth share the controller, so only the
                    -- UID-keyed entry belongs to this button.
                    local byUid = uid and value.Listings[uid]
                    if isListing(byUid) then
                        return byUid
                    end
                end
            end
        end
    end
    return nil
end

local function readBooth(scroll, booth, owner, now, results, readListing)
    local reason
    for _, frame in ipairs(scroll:GetChildren()) do
        local buy = frame:FindFirstChild("Buy")
        if not buy then
            -- Layout and padding objects are not offers. A row can arrive before its button.
            if frame:IsA("Frame") then reason = reason or "Row loading" end
            continue
        end
        local listingId = frame.Name
        if listingId == "" then
            reason = reason or "Row loading"
            continue
        end
        -- A single row can disappear during a refresh. Keep the others readable.
        local ok, listing = pcall(readListing, buy)
        if not ok or not isListing(listing) then
            reason = reason or "No listing data"
            continue
        end
        if type(listing.ReadyTimestamp) ~= "number" then
            reason = reason or "No ready time"
            continue
        end
        if not (listing.ReadyTimestamp <= now) then
            reason = reason or "Not ready yet"
            continue
        end
        local item = Booths.normalizeItem(listing.Item)
        if not item or type(item.id) ~= "string" or item.id == "" then
            reason = reason or "Item missing"
            continue
        end
        if item.className then
            item.name = LiveCatalog.name(item.id, item.className)
        else
            local label = descriptorLabel(listing.Item.Class) or descriptorLabel(listing.Item.class)
            local entry, issue = LiveCatalog.resolveListing(item.id, label)
            if not entry then
                reason = reason or issue
                continue
            end
            item.className, item.name = entry.class, entry.name
        end
        if frame.Name ~= listingId or frame.Parent ~= scroll or buy.Parent ~= frame then
            reason = reason or "Row changed"
            continue
        end
        -- Keep the item identity for saved rules and the listing identity for this offer.
        item.itemUid, item.uid = item.uid, listingId
        item.booth = booth
        item.sellerUserId = owner
        item.diamondCost = listing.DiamondCost
        item.raw = listing
        table.insert(results, item)
    end
    return reason
end

-- Keep readable offers from partial passes, but never treat missing data as empty.
function Booths.scan(folder, now, readListing, limit)
    local results = {}
    local coverage = { ready = 0, readable = 0, total = 0, complete = false, owners = {} }
    if not folder then
        coverage.missingFolder, coverage.reason = true, "Booths missing"
        return results, coverage
    end
    for _, booth in ipairs(folder:GetChildren()) do
        local owner = booth:GetAttribute("Owner")
        if booth:IsA("Model") and owner then
            coverage.total += 1
            coverage.owners[booth] = owner
            local scroll = booth:FindFirstChild("PetScroll", true)
            local before = #results
            local reason = "Panel missing"
            if scroll then reason = readBooth(scroll, booth, owner, now, results, readListing) end
            if not reason then coverage.ready += 1 end
            -- A fully read empty panel also counts. A partial panel needs a real offer.
            if not reason or #results > before then coverage.readable += 1 end
            coverage.reason = coverage.reason or reason
        end
    end
    coverage.complete = coverage.total > 0 and coverage.ready == coverage.total
    table.sort(results, function(a, b)
        return a.diamondCost < b.diamondCost
    end)
    if limit and #results > limit then
        local trimmed = {}
        for i = 1, limit do
            trimmed[i] = results[i]
        end
        return trimmed, coverage
    end
    return results, coverage
end

function Booths.readyListings(limit)
    local folder = boothsFolder()
    return Booths.scan(folder, folder and workspace:GetServerTimeNow(), listingFromBuy, limit)
end

local function matchesName(value, term, partial)
    if type(value) ~= "string" then return false end
    local name = value:lower()
    return name == term or (partial and name:find(term, 1, true) ~= nil)
end

-- Matching rules (references/catalog.md): UID rules match only their UID;
-- name rules compare the directory id or display name exactly. Optional
-- finish/variant filters require the offer's finish (pt/sh derived) to be
-- among the selected ones. Name-based tier rules ("All Titanic Pets") match
-- only actual Pet class listings whose name carries the tier word, never
-- items like "Titanic Present" from other classes. Exclusive tiers instead
-- require the pet's directory exclusiveLevel to match.
function Booths.itemMatch(target, offer)
    if type(target) ~= "table" or type(offer) ~= "table" then
        return false
    end
    if target.tier then
        if offer.className ~= "Pet" then
            return false
        end
        local level = Constants.ExclusiveLevels[target.tier]
        if level then
            if exclusiveLevelOf(offer) ~= level then
                return false
            end
        else
            local name = offer.name or offer.id
            if type(name) ~= "string" or not name:lower():find(string.lower(target.tier), 1, true) then
                return false
            end
        end
    end
    if target.uid then
        -- Older rules refer to the item itself, even when it is relisted.
        if (offer.itemUid or offer.uid) ~= target.uid then
            return false
        end
    elseif target.name then
        if target.class and (type(offer.className) ~= "string" or offer.className:lower() ~= target.class:lower()) then
            return false
        end
        -- Watchlist names usually hold the directory id (offer.id); offer.name is
        -- the display name resolved through LiveCatalog. Accept either.
        local term = target.name:lower()
        if not matchesName(offer.name, term, target.partial) and not matchesName(offer.id, term, target.partial) then
            return false
        end
    elseif not target.tier then
        return false
    end
    if target.finish or target.variants then
        local finish = offer.finish or Booths.finishOf(offer)
        if target.finish then
            if finish ~= target.finish then
                return false
            end
        end
        if target.variants then
            local selected = false
            for _, name in ipairs(target.variants) do
                if name == finish then
                    selected = true
                    break
                end
            end
            if not selected then
                return false
            end
        end
    end
    return true
end

-- A missing cap means no limit. Compare caps, not raw fields, so a Single
-- target saved without maxGems never crashes the scan.
local function capOf(rule)
    return rule and rule.maxGems or math.huge
end

-- Never raise an overlapping price cap just because a list was reordered.
function Booths.ruleMatch(state, offer)
    if type(state) ~= "table" then return nil end
    local single = state.Mode == "Single"
    local best
    if single then
        local target = state.Single
        if not Targets.usable(target, state.AutoBuy) then return nil end
        if Booths.itemMatch(target, offer) then best = target end
        if state.IncludeWatchlist == false then return best end
    end
    for _, rule in ipairs(state.Items or {}) do
        if Targets.usable(rule, state.AutoBuy) and (not best or capOf(rule) < capOf(best))
            and Booths.itemMatch(rule, offer) then
            best = rule
        end
    end
    return best
end

return Booths