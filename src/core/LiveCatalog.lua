-- Live catalog provider: maps item ids to display names using the game's own
-- type directories (RS.Library.Items.Types.Types.{Pet,Egg,Currency}.Directory).
-- The offline sample in src/shared/Catalog.lua stays available for testing.
-- Every require is guarded; a failed refresh keeps the previous cache.
local LiveCatalog = {}

local CLASS_NAMES = {
    "Pet", "Egg", "Currency", "Card", "Charm", "Potion", "XPPotion", "Enchant",
    "Consumable", "Fruit", "Seed", "Tool", "Pickaxe", "Hoverboard", "Ultimate",
    "Lootbox", "Box", "Misc", "ToolEnchant", "PickaxeEnchant", "CropSeed", "GardenCrop",
}
local background, revision = false, 0
local listeners = {}
local SLICE = 0.0015
local cache, loading, retryAt
local RETRY_SECONDS = 3
local retryDelay = RETRY_SECONDS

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

-- Yield between batches. Readers continue using the last complete snapshot.
local function slicer(current)
    local deadline = os.clock() + SLICE
    return function()
        if os.clock() >= deadline then
            task.wait()
            if not current() then return false end
            deadline = os.clock() + SLICE
        end
        return true
    end
end

-- table.sort cannot yield. Sort small runs, then merge with checkpoints.
local function sortIds(ids, step)
    local width, count = 512, #ids
    if not step or count <= width then
        table.sort(ids)
        return ids
    end
    for first = 1, count, width do
        local run = table.move(ids, first, math.min(count, first + width - 1), 1, {})
        table.sort(run)
        table.move(run, 1, #run, first, ids)
        if not step() then return nil end
    end
    local output = table.create(count)
    while width < count do
        for first = 1, count, width * 2 do
            local middle = math.min(count, first + width - 1)
            local last = math.min(count, middle + width)
            local left, right = first, middle + 1
            for i = first, last do
                if right > last or (left <= middle and ids[left] < ids[right]) then
                    output[i] = ids[left]
                    left += 1
                else
                    output[i] = ids[right]
                    right += 1
                end
                if i % 256 == 0 and not step() then return nil end
            end
        end
        ids, output = output, ids
        width *= 2
    end
    return ids
end

local function build(retry, step)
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
    local directories = {}
    local gained = false
    for _, className in ipairs(CLASS_NAMES) do
        local success, directory = pcall(function()
            local entry = types[className]
            if typeof(entry) == "Instance" then entry = require(entry) end
            if type(entry) == "table" then return entry.Directory or entry end
        end)
        if success and type(directory) == "table" and next(directory) then
            directories[className] = directory
            if not cache or not cache.byClass[className] then gained = true end
        elseif cache and cache.byClass[className] then
            return nil
        end
    end
    -- A missing optional directory should not rebuild a large index on each retry.
    if retry and cache and not gained then return cache end
    local byClass, unique, ambiguous, ids = {}, {}, {}, {}
    local incomplete, visited = false, 0
    for _, className in ipairs(CLASS_NAMES) do
        local directory = directories[className]
        local entries = {}
        if directory then
            for id, record in pairs(directory) do
                visited += 1
                if step and visited % 128 == 0 and not step() then return nil end
                if type(id) == "string" and type(record) == "table" then
                    local name = record.DisplayName or record.Name or record.name or record.Title or record.title
                    entries[id] = {
                        id = id, class = className,
                        name = type(name) == "string" and name or nil,
                        icon = record.Icon or record.icon or record.thumbnail or record.goldenThumbnail,
                        goldenIcon = record.goldenThumbnail,
                    }
                end
            end
        end
        if not next(entries) then
            if cache and cache.byClass[className] then return nil end
            incomplete = true
        else
            byClass[className] = entries
            for id, entry in pairs(entries) do
                visited += 1
                if step and visited % 128 == 0 and not step() then return nil end
                if unique[id] == nil then
                    unique[id] = entry
                    table.insert(ids, id)
                else
                    unique[id] = false -- ambiguous without a class
                end
            end
        end
    end
    if #ids == 0 then return nil end

    ids = sortIds(ids, step)
    if not ids then return nil end
    local ordered, keys, labels = table.create(#ids), table.create(#ids), table.create(#ids)
    local i = 0
    local function add(entry)
        i += 1
        ordered[i] = entry
        keys[i] = entry.id:lower()
        labels[i] = entry.name and entry.name:lower() or ""
    end
    for index, id in ipairs(ids) do
        if step and index % 128 == 0 and not step() then return nil end
        if unique[id] then
            add(unique[id])
        else
            ambiguous[id] = true
            unique[id] = nil
            for _, className in ipairs(CLASS_NAMES) do
                local entries = byClass[className]
                if entries and entries[id] then add(entries[id]) end
            end
        end
    end
    return { byClass = byClass, unique = unique, ambiguous = ambiguous, ordered = ordered,
        keys = keys, labels = labels, incomplete = incomplete }
end

function LiveCatalog.refresh(retry)
    if loading then return false end
    loading = true
    local job = revision
    local step = background and slicer(function() return job == revision end) or nil
    local ok, snapshot = pcall(build, retry, step)
    if job ~= revision then return false end
    loading = false
    local previous = cache
    if ok and snapshot then cache = snapshot end
    if not ok or not snapshot or snapshot.incomplete then
        if background and retry and previous and previous == cache then
            retryDelay = math.min(retryDelay * 2, 60)
        else
            retryDelay = RETRY_SECONDS
        end
        retryAt = os.clock() + retryDelay
    else
        retryAt = nil
    end
    if previous ~= cache or (not retry and not cache) then
        for callback in pairs(listeners) do task.defer(callback) end
    end
    return ok and snapshot ~= nil
end

function LiveCatalog.isLoading()
    return background and not cache and (loading or not retryAt)
end

function LiveCatalog.observe(view, callback)
    listeners[callback] = true
    view.Destroying:Once(function() listeners[callback] = nil end)
end

function LiveCatalog.start()
    background = true
    retryDelay = RETRY_SECONDS
    local job = revision
    task.defer(function()
        if job == revision then LiveCatalog.refresh() end
    end)
end

function LiveCatalog.stop()
    revision += 1
    table.clear(listeners)
    background, loading, cache, retryAt = false, false, nil, nil
end

local function current()
    if not background and not loading and not cache and not retryAt then
        LiveCatalog.refresh()
    elseif not loading and retryAt and os.clock() >= retryAt then
        retryAt = os.clock() + RETRY_SECONDS
        if task and task.defer then
            local job = revision
            task.defer(function()
                if job == revision then LiveCatalog.refresh(true) end
            end)
        else
            LiveCatalog.refresh(true)
        end
    end
    return cache
end

function LiveCatalog.names()
    local snapshot = current()
    return snapshot and snapshot.unique
end

function LiveCatalog.entry(id, class)
    local snapshot = current()
    if not snapshot then return nil end
    if not class then return snapshot.unique[id] end
    local entries = snapshot.byClass[class]
    if not entries and type(class) == "string" then
        for key, group in pairs(snapshot.byClass) do
            if key:lower() == class:lower() then return group[id] end
        end
    end
    return entries and entries[id]
end

-- Only use exact directory keys for listings without a category. Pet and Egg
-- can load separately, and a key that looks unique at startup may be shared.
function LiveCatalog.resolveListing(id, label)
    if label then
        local entry = LiveCatalog.entry(id, label)
        if not entry then return nil, "Unverified class" end
        return entry
    end
    local snapshot = current()
    if loading or not snapshot or not snapshot.byClass.Pet or not snapshot.byClass.Egg then
        return nil, "Catalog loading"
    end
    if snapshot.ambiguous[id] then return nil, "Ambiguous ID" end
    local entry = snapshot.unique[id]
    if not entry then return nil, "Unknown item ID" end
    return entry
end

function LiveCatalog.name(id, class)
    local entry = LiveCatalog.entry(id, class)
    return entry and entry.name
end

function LiveCatalog.icon(id, class)
    local entry = LiveCatalog.entry(id, class)
    return entry and entry.icon
end

function LiveCatalog.suggestions(limit)
    local hits = {}
    local snapshot = current()
    if snapshot then
        for i = 1, math.min(limit, #snapshot.ordered) do
            hits[i] = table.clone(snapshot.ordered[i])
        end
    end
    return hits
end

function LiveCatalog.search(query, limit, currentQuery, category)
    query = (query or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    local hits = {}
    if (query == "" and not category) or (limit and limit < 1) then return hits end
    local snapshot = current()
    if not snapshot then return hits end
    local keys, labels, ordered = snapshot.keys, snapshot.labels, snapshot.ordered
    local step = currentQuery and slicer(currentQuery)
    for i = 1, #ordered do
        if step and i % 256 == 0 and not step() then return {} end
        local class = ordered[i].class
        local matches = not category or class == category or (category == "Gift" and (class == "Lootbox" or class == "Box"))
        if matches and (keys[i]:find(query, 1, true) or labels[i]:find(query, 1, true)) then
            table.insert(hits, table.clone(ordered[i]))
            if limit and #hits >= limit then break end
        end
    end
    return hits
end

return LiveCatalog
