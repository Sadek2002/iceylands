local Runtime = _G.IceylandsLoader
local Constants = Runtime.LoadModule("src/shared/Constants.lua")

local Presets = {}

Presets.Plazas = {
    Normal = tostring(Constants.PlaceIds.Normal),
    Pro = tostring(Constants.PlaceIds.Pro),
}

Presets.Limits = {
    ScanInterval = { 0.1, 30, 0.1 },
    HopScanInterval = { 1, 600, 1 },
    HopCooldown = { 0, 120, 1 },
    HopDelay = { 0, 30, 0.5 },
    MaxTriesPerListing = { 1, 10, 1 },
    ToastDuration = { 2, 20, 1 },
    Reserve = { 0, 1e12, 1000 },
    SessionCap = { 0, 1e12, 1000 },
}

function Presets.Defaults()
    return {
        ToggleKey = "RightShift",
        HopEnabled = true,
        PlaceId = Presets.Plazas.Normal,
        HopScanInterval = 45,
        HopCooldown = 10,
        HopDelay = 3,
        HopRoute = "Terminal",
        ScanInterval = 1.5,
        MaxTriesPerListing = 6,
        ToastDuration = 6,
        ToastSounds = false,
        Mode = "List",
        Reserve = 0,
        SessionCap = 0,
        Items = { { name = "Exclusive Egg 75", class = "Egg", maxGems = 160000000 } },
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

function Presets.Name(value)
    return clean(value, 32)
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
        local number, suffix = value:lower():match("^%s*(%d+%.?%d*)([kmb]?)%s*$")
        if not number then
            return nil
        end
        local factor = ({ k = 1e3, m = 1e6, b = 1e9 })[suffix] or 1
        value = tonumber(number) * factor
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

-- Single Item target: an explicit selection with its own identity and price.
function Presets.Target(row)
    if type(row) ~= "table" then
        return nil, "Invalid target"
    end
    local name = clean(row.name, 80)
    local class = clean(row.class, 32)
    local uid = uuid(row.uid)
    local gems = Presets.Gems(row.maxGems)
    if not gems or not (uid or name)
        or (row.partial ~= nil and type(row.partial) ~= "boolean") then
        return nil, "Invalid target"
    end
    return { name = name, uid = uid, class = class, maxGems = gems, partial = row.partial or nil }
end

function Presets.Items(rows)
    if type(rows) ~= "table" or #rows > 100 then
        return nil, "Expected up to 100 items"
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
        local uid = uuid(row.uid or row.uuid)
        local gems = Presets.Gems(row.maxGems)
        if not gems or not (uid or name) or (row.partial ~= nil and type(row.partial) ~= "boolean")
            or (row.enabled ~= nil and type(row.enabled) ~= "boolean")
            or (row.name ~= nil and not name) or (row.class ~= nil and not class)
            or (row.uid ~= nil and not uid) or (row.uuid ~= nil and uuid(row.uuid) ~= uid)
        then
            return nil, "Invalid item " .. i
        end
        local key = uid and "uid:" .. uid or (class or ""):lower() .. "\0" .. name:lower()
        if seen[key] then
            return nil, "Duplicate item " .. i
        end
        seen[key] = true
        result[i] = { name = name, uid = uid, class = class, maxGems = gems, partial = row.partial or nil,
            enabled = row.enabled ~= false }
    end
    return result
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
        copy.HopScanInterval = data.HopInterval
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
    for key, value in pairs(data) do
        local range = Presets.Limits[key]
        if key == "Items" then
            local items, err = Presets.Items(value)
            if not items then
                return nil, err
            end
            state.Items = items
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
        elseif key == "ToggleKey" then
            if type(value) ~= "string" or not value:match("^%w+$") or #value > 40 then
                return nil, "Invalid key"
            end
            state.ToggleKey = value
        elseif range then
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
    return state
end

return Presets
