local Runtime = _G.IceylandsLoader
local Constants = Runtime.LoadModule("src/shared/Constants.lua")

local Presets = {}
local MAX_RULES = 1000

Presets.Plazas = {
    Normal = tostring(Constants.PlaceIds.Normal),
    Pro = tostring(Constants.PlaceIds.Pro),
}

Presets.AlertTones = { "Ping 17", "Ping 19", "Ping 3" }
local previousTones = { Frost = "Ping 17", Ripple = "Ping 19", Glimmer = "Ping 3" }

local legacyLimits = {
    ScanInterval = { 0.1, 30, 0.1 },
    HopCooldown = { 0, 120, 1 },
    HopDelay = { 0.5, 630, 0.5 },
}
Presets.Limits = {
    SellAt = { 0, 1e12, 1000 },
    BuyAt = { 0, 1e12, 1000 },
    NoSaleMinutes = { 0, 240, 1 },
    BuyMinutes = { 1, 240, 1 },
    SellMinutes = { 1, 240, 1 },
    ScanInterval = { 0.5, 5, 0.1 },
    HopCooldown = { 0.5, 10, 0.5 },
    HopDelay = { 0.5, 60, 0.5 },
    MaxTriesPerListing = { 1, 10, 1 },
    ToastDuration = { 2, 20, 1 },
    Reserve = { 0, 1e12, 1000 },
    SessionCap = { 0, 1e12, 1000 },
}

function Presets.Defaults()
    return {
        ToggleKey = "RightShift",
        HopEnabled = false,
        PlaceId = Presets.Plazas.Normal,
        HopCooldown = 10,
        HopDelay = 7,
        ScanInterval = 0.5,
        MaxTriesPerListing = 6,
        ToastDuration = 6,
        ToastSounds = false,
        AlertTone = Presets.AlertTones[1],
        LowDetail = false,
        Motion = true,
        Mode = "List",
        IncludeWatchlist = true,
        AutoBuy = false,
        Reserve = 0,
        SessionCap = 0,
        Items = {},
        CycleEnabled = false,
        BalanceCycle = false,
        SellAt = 100e6,
        BuyAt = 10e9,
        NoSaleMinutes = 15,
        BuyMinutes = 60,
        SellMinutes = 60,
        ResumeHop = false,
        SellEnabled = false,
        SellItems = {},
    }
end

local function clean(value, length)
    if type(value) ~= "string" or value:find("%c") then
        return nil
    end
    local text = value:match("^%s*(.-)%s*$")
    if #text > 0 and #text <= length then
        return text
    end
end

local NAME_BYTES = 32

function Presets.Name(value)
    return clean(value, NAME_BYTES)
end

local function availableName(base, profiles, importing)
    local count = 1
    while true do
        local suffix = importing and (" (%d)"):format(count + 1) or count == 1 and " copy" or " copy " .. count
        local room = NAME_BYTES - #suffix
        local prefix = base
        if #base > room then
            prefix = base:sub(1, utf8.offset(base, 0, room + 1) - 1)
        end
        local name = prefix .. suffix
        if not profiles[name] then return name end
        count += 1
    end
end

function Presets.CopyName(base, profiles)
    return availableName(base, profiles, false)
end

function Presets.ImportName(base, profiles)
    return profiles[base] and availableName(base, profiles, true) or base
end

function Presets.PlaceId(value)
    if value == "" then
        return Presets.Plazas.Normal
    end
    if type(value) == "number" and value > 0 and value <= 9007199254740991 and value % 1 == 0 then
        value = string.format("%.0f", value)
    end
    local id = clean(value, 19)
    if id and id:match("^[1-9]%d*$") and (#id < 19 or id <= "9223372036854775807") then
        return id
    end
    return nil
end

function Presets.Gems(value)
    if type(value) == "string" then
        -- Shift decimal digits before converting so 1.001K is exactly 1001.
        local number, suffix = value:lower():match("^%s*([%d%.]+)([kmb]?)%s*$")
        if not number then return nil end
        local whole, fraction = number:match("^(%d+)%.(%d*)$")
        if not whole then
            if not number:match("^%d+$") then return nil end
            whole, fraction = number, ""
        end
        local places = ({ k = 3, m = 6, b = 9 })[suffix] or 0
        if fraction:sub(places + 1):find("[1-9]") then return nil end
        fraction = fraction:sub(1, places)
        value = tonumber(whole .. fraction .. string.rep("0", places - #fraction))
    end
    if type(value) == "number" and value >= 1 and value <= 9007199254740991 and value % 1 == 0 then
        return value
    end
    return nil
end

local function uuid(value)
    local id = clean(value, 36)
    if not id then
        return nil
    end
    if #id == 36 then
        if id:sub(9, 9) ~= "-" or id:sub(14, 14) ~= "-" or id:sub(19, 19) ~= "-" or id:sub(24, 24) ~= "-" then
            return nil
        end
        id = id:gsub("-", "")
    end
    if #id == 32 and id:match("^%x+$") then
        return id:lower()
    end
    return nil
end

-- Finish and tier vocabularies shared with Booths.Finishes / Booths.Tiers.
Presets.Finishes = table.freeze({ "Normal", "Golden", "Rainbow", "Shiny", "Shiny Golden", "Shiny Rainbow" })
local FINISHES = {}
for _, name in ipairs(Presets.Finishes) do
    FINISHES[name] = true
end
local TIERS = Constants.TierLabels

-- Validates optional variant fields; each returns value, ok.
local function variantsOf(row)
    if row.variants == nil then
        return nil, true
    end
    if type(row.variants) ~= "table" or #row.variants == 0 then
        return nil, false
    end
    local seen, count = {}, 0
    for i, value in pairs(row.variants) do
        if type(i) ~= "number" or i < 1 or i % 1 ~= 0 or i > #row.variants or not FINISHES[value] then
            return nil, false
        end
        seen[value] = true
        count += 1
    end
    if count ~= #row.variants then return nil, false end
    local list = {}
    for _, name in ipairs(Presets.Finishes) do
        if seen[name] then table.insert(list, name) end
    end
    return list, true
end

local function finishOf(row)
    if row.finish == nil then
        return nil, true
    end
    if type(row.finish) ~= "string" or not FINISHES[row.finish] then
        return nil, false
    end
    return row.finish, true
end

local function tierOf(row)
    if row.tier == nil then
        return nil, true
    end
    if type(row.tier) ~= "string" or not TIERS[row.tier] then
        return nil, false
    end
    return row.tier, true
end

function Presets.RapOffset(value)
    if type(value) == "string" then value = tonumber(value:match("^%s*([+-]?%d+)%%?%s*$") or "") end
    if type(value) == "number" and value % 1 == 0 and value >= -99 and value <= 100 then return value end
end

function Presets.RapPrice(average, adjustment)
    local rap, percent = Presets.Gems(average), Presets.RapOffset(adjustment)
    if not rap or not percent then return nil end
    return Presets.Gems(math.round(rap * (100 + percent) / 100))
end

function Presets.Draft(item)
    local draft = table.clone(item)
    if item.variants then draft.variants = table.clone(item.variants) end
    return draft
end

local function itemKey(uid, tier, class, name, partial, finish, variants)
    if uid then return "uid:" .. uid end
    return table.concat({
        tier or "", tier and "pet" or (class or ""):lower(), (name or ""):lower(),
        partial and "partial" or "exact", finish or table.concat(variants or {}, ","),
    }, "\0")
end

function Presets.RuleKey(row)
    return itemKey(row.uid, row.tier, row.class, row.name, row.partial, row.finish, row.variants)
end

local function normalizeRows(rows, identityOnly, sell, skipLegacyTiers)
    if type(rows) ~= "table" then
        return nil, "Expected an item array"
    end
    if #rows > MAX_RULES then
        return nil, ("%s limit is %d rules. Remove %d to continue."):format(sell and "Sell list" or "Watchlist", MAX_RULES, #rows - MAX_RULES)
    end
    local result, seen = {}, {}
    for key in pairs(rows) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #rows then
            return nil, "Expected an item array"
        end
    end
    for i = 1, #rows do
        local row = rows[i]
        if type(row) ~= "table" then
            return nil, "Invalid item " .. i
        end
        local name = clean(row.name, 80)
        local class = clean(row.class, 32)
        local uid = uuid(row.uid) or uuid(row.uuid)
        local gems = if sell then nil else Presets.Gems(row.maxGems)
        local price = Presets.Gems(row.price)
        local offset = sell and Presets.RapOffset(row.rapPercent) or nil
        local tier, okTier = tierOf(row)
        if sell and tier then
            -- Drop the entire legacy rule. Removing only its tier could change what it matches.
            if skipLegacyTiers then continue end
            return nil, "Choose an individual item to sell"
        end
        local finish, okFinish = finishOf(row)
        local variants, okVariants = variantsOf(row)
        if (not identityOnly and not sell and not gems) or not (uid or name or tier) or (row.partial ~= nil and type(row.partial) ~= "boolean")
            or (row.enabled ~= nil and type(row.enabled) ~= "boolean")
            or (row.name ~= nil and not name) or (row.class ~= nil and not class)
            or (row.uid ~= nil and (not uid or uuid(row.uid) ~= uid))
            or (row.uuid ~= nil and (not uid or uuid(row.uuid) ~= uid))
            or (sell and row.price ~= nil and not price)
            or (sell and row.rapPercent ~= nil and (not offset or price or row.rap ~= nil))
            or (sell and (row.partial == true or (not class and not uid)))
            or (tier and class and class:lower() ~= "pet")
            or (row.partial == true and (not name or uid ~= nil))
            or not okTier or not okFinish or not okVariants
        then
            return nil, "Invalid item " .. i
        end
        -- Both legacy constraints apply together, so only their intersection is valid.
        if finish and variants then
            if not table.find(variants, finish) then return nil, "Conflicting finishes for item " .. i end
            variants = nil
        end
        local key = itemKey(uid, tier, class, name, row.partial, finish, variants)
        if seen[key] then
            return nil, "Duplicate item " .. i
        end
        seen[key] = true
        local rap = Presets.Gems(row.rap)
        if row.rap ~= nil and not rap then
            return nil, "Invalid RAP for item " .. i
        end
        result[#result + 1] = { name = name, uid = uid, class = class, tier = tier, finish = finish, rap = rap,
            variants = variants, maxGems = gems, price = sell and price or nil, rapPercent = offset, partial = row.partial or nil,
            enabled = row.enabled ~= false and (not sell or price ~= nil or offset ~= nil),
            groupPaused = (tier and row.enabled == false and row.groupPaused == true) or nil }
    end
    return result
end

function Presets.Items(rows)
    return normalizeRows(rows, false, false)
end

function Presets.SellItems(rows)
    return normalizeRows(rows, false, true)
end

function Presets.balanceFloor(state)
    return math.max(state.Reserve or 0, state.SellAt or 0)
end

function Presets.isSellIdentity(row)
    return row.tier == nil and not row.partial and (row.uid ~= nil or (row.name ~= nil and row.class ~= nil))
end

function Presets.hasActiveSellRule(rows)
    for _, row in ipairs(rows) do
        if row.enabled ~= false and Presets.isSellIdentity(row) and (row.price or row.rapPercent) then
            return true
        end
    end
    return false
end

-- Copy only exact identities. Buy caps, manual RAP and activation never carry over.
function Presets.copyToSell(state)
    local seen, additions, skipped = {}, {}, 0
    for _, row in ipairs(state.SellItems) do seen[Presets.RuleKey(row)] = true end
    for _, row in ipairs(state.Items) do
        if row.enabled == false then continue end
        local key = Presets.RuleKey(row)
        if seen[key] or not Presets.isSellIdentity(row) then
            skipped += 1
            continue
        end
        local copy = { name = row.name, uid = row.uid, class = row.class,
            finish = row.finish, variants = row.variants and table.clone(row.variants), enabled = false }
        seen[key] = true
        table.insert(additions, copy)
    end
    if #state.SellItems + #additions > MAX_RULES then return nil, "Not enough space in the sell list." end
    for _, row in ipairs(additions) do table.insert(state.SellItems, row) end
    return #additions, skipped
end

function Presets.selectable(rule)
    return rule.enabled ~= false and not rule.partial and not rule.uid and (rule.name or rule.tier) ~= nil
end

-- Keep only identity in JSON. Legacy targets can include a separate price,
-- but the matching watchlist row is the only source of prices and RAP.
local function identity(row)
    return { name = row.name, class = row.class, tier = row.tier, finish = row.finish, variants = row.variants }
end

function Presets.Target(row)
    if type(row) ~= "table" then return nil, "Invalid target" end
    local items, err = normalizeRows({ row }, true)
    if not items then return nil, err end
    local target = items[1]
    target.maxGems, target.rap = nil, nil
    return target
end

function Presets.forStorage(state)
    if not state.Single then return state end
    local copy = table.clone(state)
    copy.Single = identity(state.Single)
    return copy
end

-- Rebind after validation or a watchlist edit, never by position or by display name.
function Presets.linkSingle(state)
    local target = state.Single
    if not target then return end
    if Presets.selectable(target) then
        if table.find(state.Items, target) then return end
        local key = Presets.RuleKey(target)
        for _, rule in ipairs(state.Items) do
            if Presets.selectable(rule) and Presets.RuleKey(rule) == key then
                state.Single = rule
                return
            end
        end
    end
    state.Single = nil
end

-- Import only visible preferences from older filter exports.
function Presets.ImportFilters(data, current)
    if type(data.Filters) ~= "table" or data.Items ~= nil then
        return nil, "Invalid filter list"
    end
    local copy = table.clone(current)
    copy.Items = {}
    for i, filter in pairs(data.Filters) do
        if type(filter) ~= "table" or type(filter.Match) ~= "string" then
            return nil, "Invalid filter"
        end
        copy.Items[i] = {
            name = filter.Match,
            class = filter.Class,
            maxGems = filter.MaxPrice,
            partial = true,
        }
    end
    for _, key in ipairs({ "HopEnabled", "ScanInterval", "HopCooldown", "MaxTriesPerListing", "PlaceId" }) do
        if data[key] ~= nil then
            copy[key] = data[key]
        end
    end
    if data.HopInterval ~= nil then
        copy.HopDelay = data.HopInterval
    end
    return Presets.Validate(copy)
end

-- Ignore retired demo fields when opening older presets.
local retired = {
    ExampleToggle = true, ExampleSlider = true, ForagingPreview = true,
    ForagingRadius = true, ForagingDelay = true, ForagingStopDistance = true,
}

-- Rebuild from known fields so saved snapshots never share mutable item rows.
function Presets.Validate(data)
    local state = Presets.Defaults()
    if type(data) ~= "table" then
        return nil, "Expected a preset"
    end
    -- Old profiles had a separate 45s idle gate and a 3s countdown.
    -- Keep an explicitly adjusted delay when the gate was left at its default.
    -- Otherwise migrate the combined wait within the current slider range.
    if data.HopScanInterval ~= nil then
        local idle, delay = data.HopScanInterval, data.HopDelay
        if type(idle) ~= "number" or idle < 1 or idle > 600 or idle % 1 ~= 0 then
            return nil, "Invalid HopScanInterval"
        end
        if delay == nil then delay = 3 end
        if type(delay) ~= "number" or delay < 0 or delay > 30 or delay % 0.5 ~= 0 then
            return nil, "Invalid HopDelay"
        end
        data = table.clone(data)
        data.HopScanInterval = nil
        data.HopDelay = if idle == 45 and delay > 0 and delay ~= 3 then delay else idle + delay
    end
    for key, value in pairs(data) do
        local range = Presets.Limits[key]
        if key == "Items" then
            local items, err = Presets.Items(value)
            if not items then
                return nil, err
            end
            state.Items = items
        elseif key == "SellItems" then
            local items, err = normalizeRows(value, false, true, true)
            if not items then
                return nil, err
            end
            state.SellItems = items
        elseif key == "Mode" then
            if value ~= "Single" and value ~= "List" then
                return nil, "Invalid mode"
            end
            state.Mode = value
        elseif key == "HopRoute" then
            if value ~= "Terminal" and value ~= "Plaza" then
                return nil, "Invalid hop route"
            end
            state.HopRoute = value
        elseif key == "Single" then
            local target, err = Presets.Target(value)
            if not target then
                return nil, err
            end
            state.Single = target
        elseif key == "PlaceId" then
            state.PlaceId = Presets.PlaceId(value)
            if not state.PlaceId then
                return nil, "Invalid place ID"
            end
        elseif key == "AlertTone" then
            value = previousTones[value] or value
            if not table.find(Presets.AlertTones, value) then return nil, "Invalid alert tone" end
            state.AlertTone = value
        elseif key == "ToggleKey" then
            if type(value) ~= "string" or not value:match("^%w+$") or #value > 40 then
                return nil, "Invalid key"
            end
            state.ToggleKey = value
        elseif range then
            -- Preserve existing presets while migrating old slider endpoints.
            local old = legacyLimits[key]
            if old and type(value) == "number" and value >= old[1] and value <= old[2]
                and math.abs(value / old[3] - math.round(value / old[3])) < 1e-6 then
                value = math.clamp(value, range[1], range[2])
            end
            if type(value) ~= "number" or not (value >= range[1] and value <= range[2])
                or math.abs(value / range[3] - math.round(value / range[3])) > 1e-6 then
                return nil, "Invalid " .. key
            end
            state[key] = value
        elseif type(state[key]) == "boolean" and type(value) == "boolean" then
            state[key] = value
        elseif not retired[key] then
            return nil, "Unexpected preset field"
        end
    end
    -- Never resume a cycle that depended entirely on removed tier prices.
    if data.SellItems and #state.SellItems < #data.SellItems and not Presets.hasActiveSellRule(state.SellItems) then
        if state.CycleEnabled or state.BalanceCycle then state.AutoBuy, state.HopEnabled = false, false end
        state.CycleEnabled, state.BalanceCycle, state.SellEnabled = false, false, false
    end
    -- Old profiles could enable all three switches together. Buying takes
    -- precedence on load, and a standalone seller stays in its current plaza.
    if state.AutoBuy then state.SellEnabled = false end
    if state.SellEnabled then
        state.ResumeHop = state.ResumeHop or state.HopEnabled
        state.HopEnabled = false
    else
        state.ResumeHop = false
    end
    if not state.AutoBuy and not state.SellEnabled then state.CycleEnabled, state.BalanceCycle = false, false end
    if state.BalanceCycle then
        if state.CycleEnabled or state.BuyAt <= Presets.balanceFloor(state) then
            return nil, "Invalid balance cycle settings"
        end
    end
    Presets.linkSingle(state)
    if state.Mode == "Single" and not state.Single then state.HopEnabled = false end
    return state
end

return Presets
