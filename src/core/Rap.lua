local Rap = {}
local ready, RAPCmds = false, nil

-- Game services are touched lazily; the lune test stub has no Instance methods.
local function library()
    local ok, lib = pcall(function()
        return game:GetService("ReplicatedStorage").Library
    end)
    return ok and lib or nil
end

-- Ask the game for its cached RAP once; RAPCmds fetches the full table on require.
local function ensure()
    if RAPCmds then return end
    local lib = library()
    if not lib then return end
    local ok, cmds = pcall(function() return require(lib.Client.RAPCmds) end)
    if ok and type(cmds) == "table" and type(cmds.Get) == "function" then
        RAPCmds = cmds
        task.delay(5, function() ready = true end)
    end
end

-- Game item for an entry: class module by name (Pet, Egg, Chest, ...) with the
-- variant set through Pet's SetType/Shiny so the cache key matches the game's.
local function buildItem(entry)
    local lib = library()
    if not lib then return nil end
    local ok, item = pcall(function()
        local Class = require(lib.Items[entry.class .. "Item"])
        local instance = Class(entry.name)
        if entry.class == "Pet" then
            -- Finishes are combinations: "Shiny", "Shiny Golden", "Rainbow", ...
            local finish = entry.finish or "Normal"
            local shiny = finish:find("Shiny", 1, true) ~= nil
            local types = require(lib.Balancing.Constants).PetTypes
            instance:SetType(types[finish:gsub("^Shiny ", "")] or types.Normal)
            if shiny then instance:SetShiny(true) end
        end
        return instance
    end)
    return ok and item or nil
end

-- Live RAP for an entry, or nil when the game has no value for it yet.
function Rap.For(entry)
    ensure()
    if not RAPCmds or not entry or not entry.name then return nil end
    local ok, item = pcall(buildItem, entry)
    if not ok or not item then return nil end
    local okGet, rap = pcall(RAPCmds.Get, item)
    if not okGet or type(rap) ~= "number" then return nil end
    return rap
end

-- True once the game's RAP cache has answered; drives refreshes.
function Rap.Ready()
    ensure()
    return ready
end

return Rap