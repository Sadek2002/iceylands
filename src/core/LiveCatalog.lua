-- Live catalog provider: maps item ids to display names using the game's own
-- type directories (RS.Library.Items.Types.Types.{Pet,Egg,Currency}.Directory).
-- The offline sample in src/shared/Catalog.lua stays available for testing.
-- Every require is guarded; a failed refresh keeps the previous cache.
local LiveCatalog = {}

local CLASS_NAMES = { "Pet", "Egg", "Currency" }
local cache

local function build()
    local ok, types = pcall(function()
        local RS = game:GetService("ReplicatedStorage")
        return require(RS.Library.Items.Types.Types)
    end)
    if not ok or type(types) ~= "table" then
        return nil
    end
    local map = {}
    for _, className in ipairs(CLASS_NAMES) do
        local ok2, directory = pcall(function()
            local entry = types[className]
            if entry == nil then
                return nil
            end
            if typeof(entry) == "Instance" then
                entry = require(entry)
            end
            if type(entry) == "table" then
                return entry.Directory or entry
            end
            return nil
        end)
        if ok2 and type(directory) == "table" then
            for id, record in pairs(directory) do
                if type(id) == "string" and type(record) == "table" then
                    map[id] = {
                        name = record.Name or record.name or record.Title or record.title,
                        class = className,
                    }
                end
            end
        end
    end
    return map
end

function LiveCatalog.names()
    if not cache then
        cache = build()
    end
    return cache
end

function LiveCatalog.name(id)
    local map = LiveCatalog.names()
    local entry = map and map[id]
    return entry and entry.name or nil
end

return LiveCatalog