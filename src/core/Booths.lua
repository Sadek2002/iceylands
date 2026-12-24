-- Booth listings provider: scrapes claimed Trading Plaza booths in
-- Workspace.__THINGS.Booths and normalizes listing tables into one offer shape.
--
-- Live listing table shape (from getupvalues of the Buy button connection):
--   { DiamondCost = number, Item = {_data = {id, _am, tn}, _uid, Class = Instance},
--     ReadyTimestamp = number, Timestamp = number }
-- Broadcast item shape (remote captures): { uid, data = {id, _am, tn}, class }.
-- Both shapes are accepted by normalizeItem below.
local Runtime = _G.IceylandsLoader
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
Booths.Tiers = { "Titanic", "Huge", "Gargantuan" }

function Booths.finishOf(offer)
    local pt = tonumber(offer.pt) or 0
    local color = pt == 1 and "Golden" or (pt == 2 and "Rainbow" or nil)
    if offer.sh == true then
        return color and ("Shiny " .. color) or "Shiny"
    end
    return color or "Normal"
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
        amount = data._am == nil and 1 or data._am,
        tier = type(data.tn) == "number" and data.tn or 0,
        className = className,
        pt = data.pt,
        sh = data.sh == true,
        finish = Booths.finishOf(data),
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
                                    pt = item.pt,
                                    sh = item.sh,
                                    finish = item.finish,
                                    name = LiveCatalog.name(item.id, item.className),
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
-- name rules compare the directory id or display name exactly. Optional
-- finish/variant filters require the offer's finish (pt/sh derived) to be
-- among the selected ones. Tier rules ("All Titanic Pets") match only actual
-- Pet class listings whose name carries the tier word, never items like
-- "Titanic Present" from other classes.
function Booths.itemMatch(target, offer)
    if type(target) ~= "table" or type(offer) ~= "table" then
        return false
    end
    if target.tier then
        if offer.className ~= "Pet" then
            return false
        end
        local name = offer.name or offer.id
        if type(name) ~= "string" or not name:lower():find(string.lower(target.tier), 1, true) then
            return false
        end
    end
    if target.uid then
        if offer.uid ~= target.uid then
            return false
        end
    elseif target.name then
        if target.class and (type(offer.className) ~= "string" or offer.className:lower() ~= target.class:lower()) then
            return false
        end
        -- Watchlist names usually hold the directory id (offer.id); offer.name is
        -- the display name resolved through LiveCatalog. Accept either.
        local term = target.name:lower()
        local matched = false
        for _, key in ipairs({ "name", "id" }) do
            local value = offer[key]
            if type(value) == "string" and (value:lower() == term
                or (target.partial and value:lower():find(term, 1, true))) then
                matched = true
                break
            end
        end
        if not matched then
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

-- Resolve one rule per listing. Item List retains its existing first-match
-- order. In Single Item, combining sources must never raise a matching cap.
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
        if Targets.usable(rule, state.AutoBuy) and (not best or rule.maxGems < best.maxGems)
            and Booths.itemMatch(rule, offer) then
            if not single then return rule end
            best = rule
        end
    end
    return best
end

return Booths