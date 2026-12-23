-- Booth listings provider: scrapes claimed Trading Plaza booths in
-- Workspace.__THINGS.Booths and normalizes listing tables into one offer shape.
--
-- Live listing table shape (from getupvalues of the Buy button connection):
--   { DiamondCost = number, Item = {_data = {id, _am, tn}, _uid, Class = Instance},
--     ReadyTimestamp = number, Timestamp = number }
-- Broadcast item shape (remote captures): { uid, data = {id, _am, tn}, class }.
-- Both shapes are accepted by normalizeItem below.
local Runtime = _G.IceylandsLoader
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

-- Accepts the live item shape and the broadcast item shape.
function Booths.normalizeItem(item)
    if type(item) ~= "table" then
        return nil
    end
    local data = item._data or item.data
    if type(data) ~= "table" then
        return nil
    end
    local classField = item.Class or item.class
    local className
    if typeof(classField) == "Instance" then
        className = classField.Name
    elseif type(classField) == "string" then
        className = classField
    end
    return {
        uid = item._uid or item.uid,
        id = data.id,
        amount = type(data._am) == "number" and data._am or 1,
        tier = type(data.tn) == "number" and data.tn or 0,
        className = className,
    }
end

local function findPetScroll(booth)
    for _, descendant in ipairs(booth:GetDescendants()) do
        if descendant.Name == "PetScroll" then
            return descendant
        end
    end
end

-- The listing table lives in the upvalues of the Buy button's Activated
-- connection function.
local function listingFromBuy(buy)
    if not getconnections or not getupvalues then
        return nil
    end
    local ok, conns = pcall(getconnections, buy.Activated)
    if not ok or type(conns) ~= "table" then
        return nil
    end
    for _, conn in ipairs(conns) do
        local ok2, ups = pcall(getupvalues, conn.Function)
        if ok2 and type(ups) == "table" then
            for _, value in ipairs(ups) do
                if type(value) == "table" and type(value.DiamondCost) == "number"
                    and type(value.Item) == "table" then
                    return value
                end
            end
        end
    end
    return nil
end

-- Returns ready offers sorted by price, cheapest first. Listings go stale fast,
-- so capture and purchase should happen in the same pass.
function Booths.readyListings(limit)
    local results = {}
    local folder = boothsFolder()
    if not folder then
        return results
    end
    local now = workspace:GetServerTimeNow()
    for _, booth in ipairs(folder:GetChildren()) do
        local owner = booth:GetAttribute("Owner")
        if booth:IsA("Model") and owner then
            local scroll = findPetScroll(booth)
            if scroll then
                for _, frame in ipairs(scroll:GetChildren()) do
                    local buy = frame:FindFirstChild("Buy")
                    if buy then
                        local listing = listingFromBuy(buy)
                        if listing and type(listing.ReadyTimestamp) == "number"
                            and listing.ReadyTimestamp <= now then
                            local item = Booths.normalizeItem(listing.Item)
                            if item and item.id then
                                results[#results + 1] = {
                                    uid = item.uid or frame.Name,
                                    sellerUserId = owner,
                                    diamondCost = listing.DiamondCost,
                                    id = item.id,
                                    amount = item.amount,
                                    tier = item.tier,
                                    className = item.className,
                                    name = LiveCatalog.name(item.id),
                                    raw = listing,
                                }
                            end
                        end
                    end
                end
            end
        end
    end
    table.sort(results, function(a, b)
        return a.diamondCost < b.diamondCost
    end)
    if limit and #results > limit then
        local trimmed = {}
        for i = 1, limit do
            trimmed[i] = results[i]
        end
        return trimmed
    end
    return results
end

-- Matching rules (references/catalog.md): UID rules match only their UID;
-- otherwise the class must match and the name is compared exactly, or as a
-- substring when the rule is partial.
function Booths.itemMatch(target, offer)
    if type(target) ~= "table" or type(offer) ~= "table" then
        return false
    end
    if target.uid then
        return offer.uid == target.uid
    end
    if not target.name then
        return false
    end
    if target.class then
        if offer.className ~= target.class then
            return false
        end
    end
    -- Watchlist names usually hold the directory id (offer.id); offer.name is
    -- the display name resolved through LiveCatalog. Accept either.
    local candidates = {}
    if type(offer.name) == "string" then
        candidates[#candidates + 1] = offer.name:lower()
    end
    if type(offer.id) == "string" then
        candidates[#candidates + 1] = offer.id:lower()
    end
    if #candidates == 0 then
        return false
    end
    local term = target.name:lower()
    if target.partial then
        for _, name in ipairs(candidates) do
            if name:find(term, 1, true) then
                return true
            end
        end
        return false
    end
    for _, name in ipairs(candidates) do
        if name == term then
            return true
        end
    end
    return false
end

-- First enabled watchlist rule that matches, or nil.
function Booths.ruleMatch(state, offer)
    if type(state) ~= "table" then
        return nil
    end
    for _, rule in ipairs(state.Items or {}) do
        if rule.enabled ~= false and Booths.itemMatch(rule, offer) then
            return rule
        end
    end
    return nil
end

return Booths