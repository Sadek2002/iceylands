-- Live catalog provider: maps item ids to display names using the game's own
-- type directories (RS.Library.Items.Types.Types.{Pet,Egg,Currency}.Directory).
-- Every require is guarded; a failed refresh keeps the previous cache.
local LiveCatalog = {}

-- Every tradable item class the game's Types module exposes a Directory for.
-- World-object classes (ArcadeUnit, Tower, Worker, ...) are excluded: they
-- never appear in booth listings.
local CLASS_NAMES = {
    "Pet", "Egg", "Currency", "Card", "Charm", "Potion", "XPPotion", "Enchant",
    "Consumable", "Fruit", "Seed", "Tool", "Pickaxe", "Hoverboard", "Ultimate",
    "Lootbox", "Box", "Misc", "ToolEnchant", "PickaxeEnchant", "CropSeed",
    "GardenCrop",
}
local cache

local function fetch(root, ...)
    local node = root
    for _, key in ipairs({ ... }) do
        if node == nil then
            return nil
        end
        if typeof(node) == "Instance" then
            -- Children come first: RS.Library.Items is an Instance child, but
            -- its required table carries .Types as a plain field, so fall back
            -- to requiring the instance and indexing the returned table.
            local child = node:FindFirstChild(key)
            if child then
                node = child
            else
                node = require(node)[key]
            end
        else
            node = node[key]
        end
        if node == nil then
            return nil
        end
    end
    if typeof(node) == "Instance" then
        node = require(node)
    end
    return node
end

local function build()
    local ok, types = pcall(function()
        local RS = game:GetService("ReplicatedStorage")
        local module = fetch(RS, "Library", "Items", "Types")
        if type(module) ~= "table" then
            return nil
        end
        return module.Types or module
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
                    -- Field naming varies by class: Pets use name/thumbnail,
                    -- most others use DisplayName/Icon, a few (Consumable,
                    -- ToolEnchant, GardenCrop) use Name.
                    map[id] = {
                        name = record.DisplayName or record.Name or record.name
                            or record.Title or record.title,
                        class = className,
                        -- Pets carry "thumbnail"/"goldenThumbnail", most others
                        -- "icon"; currency has none.
                        icon = record.Icon or record.icon or record.thumbnail
                            or record.goldenThumbnail,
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

function LiveCatalog.icon(id)
    local map = LiveCatalog.names()
    local entry = map and map[id]
    return entry and entry.icon or nil
end

-- Case-insensitive substring search over directory ids and display names.
-- Returns {id, name, class, icon} records sorted by id, at most `limit`.
function LiveCatalog.search(query, limit)
    query = (query or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if query == "" then
        return {}
    end
    local map = LiveCatalog.names()
    if not map then
        return {}
    end
    local hits = {}
    for id, entry in pairs(map) do
        if id:lower():find(query, 1, true)
            or (type(entry.name) == "string" and entry.name:lower():find(query, 1, true)) then
            hits[#hits + 1] = { id = id, name = entry.name, class = entry.class, icon = entry.icon }
        end
    end
    table.sort(hits, function(a, b) return a.id < b.id end)
    if limit and #hits > limit then
        local trimmed = {}
        for i = 1, limit do
            trimmed[i] = hits[i]
        end
        return trimmed
    end
    return hits
end

return LiveCatalog
