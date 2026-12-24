-- Live catalog provider: maps item ids to display names using the game's own
-- type directories (RS.Library.Items.Types.Types.{Pet,Egg,Currency}.Directory).
-- The offline sample in src/shared/Catalog.lua stays available for testing.
-- Every require is guarded; a failed refresh keeps the previous cache.
local LiveCatalog = {}

local CLASS_NAMES = { "Pet", "Egg", "Currency" }
local cache, loading, retryAt
local RETRY_SECONDS = 3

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

local function build(retry)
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
    local byClass, unique, ids = {}, {}, {}
    local incomplete = false
    for _, className in ipairs(CLASS_NAMES) do
        local directory = directories[className]
        local entries = {}
        if directory then
            for id, record in pairs(directory) do
                if type(id) == "string" and type(record) == "table" then
                    local name = record.DisplayName or record.Name or record.name or record.Title or record.title
                    entries[id] = {
                        id = id, class = className,
                        name = type(name) == "string" and name or nil,
                        icon = record.Icon or record.icon or record.thumbnail,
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

    table.sort(ids)
    local ordered, keys, labels = table.create(#ids), table.create(#ids), table.create(#ids)
    local i = 0
    local function add(entry)
        i += 1
        ordered[i] = entry
        keys[i] = entry.id:lower()
        labels[i] = entry.name and entry.name:lower() or ""
    end
    for _, id in ipairs(ids) do
        if unique[id] then
            add(unique[id])
        else
            unique[id] = nil
            for _, className in ipairs(CLASS_NAMES) do
                local entries = byClass[className]
                if entries and entries[id] then add(entries[id]) end
            end
        end
    end
    return { byClass = byClass, unique = unique, ordered = ordered,
        keys = keys, labels = labels, incomplete = incomplete }
end

function LiveCatalog.refresh(retry)
    if loading then return false end
    loading = true
    local ok, snapshot = pcall(build, retry)
    loading = false
    if ok and snapshot then cache = snapshot end
    if not ok or not snapshot or snapshot.incomplete then
        retryAt = os.clock() + RETRY_SECONDS
    else
        retryAt = nil
    end
    return ok and snapshot ~= nil
end

local function current()
    if not loading and not cache and not retryAt then
        LiveCatalog.refresh()
    elseif not loading and retryAt and os.clock() >= retryAt then
        retryAt = os.clock() + RETRY_SECONDS
        if task and task.defer then
            task.defer(LiveCatalog.refresh, true)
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

function LiveCatalog.search(query, limit)
    query = (query or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    local hits = {}
    if query == "" or (limit and limit < 1) then return hits end
    local snapshot = current()
    if not snapshot then return hits end
    local keys, labels, ordered = snapshot.keys, snapshot.labels, snapshot.ordered
    for i = 1, #ordered do
        if keys[i]:find(query, 1, true) or labels[i]:find(query, 1, true) then
            table.insert(hits, table.clone(ordered[i]))
            if limit and #hits >= limit then break end
        end
    end
    return hits
end

return LiveCatalog
