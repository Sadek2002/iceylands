-- Synthetic directories only. Compare against exhaustive sorted search.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local types = {}
local clock, calls = 0, 0
local catalog = luau.load(fs.readFile("src/core/LiveCatalog.lua"), { environment = {
    game = { GetService = function()
        calls += 1
        return { Library = { Items = { Types = { Types = types } } } }
    end },
    os = { clock = function() return clock end },
    task = { defer = function(fn, ...) fn(...) end },
} })()
assert(not catalog.names() and not catalog.name("Late") and calls == 1)
types.Pet = { Directory = { Late = { name = "Cat" } } }
clock += 4
local pending, issue = catalog.resolveListing("Late")
assert(not pending and issue == "Catalog loading" and catalog.name("Late") == "Cat")
local first = catalog.names()
clock += 4
assert(catalog.names() == first, "No full rebuild for missing optional classes")
types.Egg = { Directory = { Late = { DisplayName = "Blue egg", Icon = "demo" } } }
clock += 4
local shared, reason = catalog.resolveListing("Late")
assert(not shared and reason == "Ambiguous ID")
assert(catalog.resolveListing("Late", "egg").name == "Blue egg")
assert(not catalog.name("Late") and catalog.name("Late", "Pet") == "Cat")
assert(catalog.icon("Late", "Egg") == "demo" and catalog.name("Late", "egg") == "Blue egg")
local matches = catalog.search(" late ", 6)
assert(#matches == 2 and matches[1].class == "Pet" and matches[2].class == "Egg")
assert(catalog.search("late", 1, nil, "Egg")[1].class == "Egg", "Filter before limiting hits")
assert(catalog.search("", 1, nil, "Pet")[1].class == "Pet")
assert(#catalog.search("late", 6, nil, "Gift") == 0)
matches[1].name = "Modified"
assert(catalog.name("Late", "Pet") == "Cat")
local snapshot = catalog.names()
local egg = types.Egg
types.Egg = nil
assert(not catalog.refresh() and catalog.names() == snapshot and catalog.name("Late", "Egg") == "Blue egg")
types.Egg = egg
types.Currency = { Directory = { Diamonds = { name = "Diamonds" } } }
local data = types.Pet.Directory
for i = 1, 10000 do
    data[("Item %05d"):format(i)] = { name = (i % 10 == 0 and "Rare Egg " or "Pet ") .. i }
end
assert(catalog.refresh())
local function reference(query)
    local result = {}
    for _, class in ipairs({ "Pet", "Egg", "Currency" }) do
        for id, row in pairs(types[class].Directory) do
            local name = row.name or row.DisplayName
            if id:lower():find(query, 1, true) or name:lower():find(query, 1, true) then
                table.insert(result, { id = id, class = class, name = name })
            end
        end
    end
    table.sort(result, function(a, b)
        if a.id == b.id then return a.class == "Pet" and b.class == "Egg" end
        return a.id < b.id
    end)
    return result
end
local before = calls
assert(catalog.resolveListing("Diamonds").class == "Currency")
assert(not catalog.resolveListing("diamonds"), "the fallback needs an exact ID")
assert(not catalog.resolveListing("Diamonds", "Pet"), "a conflicting label blocks fallback")
for _, q in ipairs({ "item", "a", "pet 9999", "egg", "unmatched", "000", "late" }) do
    local expected = reference(q)
    for _, limit in ipairs({ 0, 1, 6, 25000 }) do
        local got = catalog.search(" " .. q:upper() .. " ", limit)
        assert(#got == math.min(limit, #expected))
        for i, row in ipairs(got) do
            local ref = expected[i]
            assert(row.id == ref.id and row.name == ref.name and row.class == ref.class,
                ("%s %d expected %s %s got %s %s"):format(q, i, ref.id, ref.class, row.id, row.class))
        end
    end
end
local suggestions = catalog.suggestions(6)
assert(#suggestions == 6)
local original = suggestions[1].id
suggestions[1].id = "Changed"
assert(catalog.suggestions(1)[1].id == original)
assert(#catalog.search("   ") == 0 and before == calls)
print("Delayed directories, collisions, refresh rollback and sorted search parity passed")

-- Exercise the interactive build with a deterministic clock and scheduler.
local queue, slices, now = {}, 0, 0
local function drain()
    while #queue > 0 do
        local thread = table.remove(queue, 1)
        local ok, err = coroutine.resume(thread)
        assert(ok, tostring(err))
        if coroutine.status(thread) ~= "dead" then
            table.insert(queue, thread)
            slices += 1
        end
    end
end
local async = luau.load(fs.readFile("src/core/LiveCatalog.lua"), { environment = {
    game = { GetService = function() return { Library = { Items = { Types = types } } } end },
    os = { clock = function() now += 0.0004 return now end },
    task = {
        defer = function(fn) table.insert(queue, coroutine.create(fn)) end,
        wait = coroutine.yield,
    },
} })()
local notifications = 0
local view = { Destroying = { Once = function(self, fn) self.remove = fn end } }
async.observe(view, function() notifications += 1 end)
async.start()
assert(not async.names())
drain()
assert(slices > 10 and notifications == 1)
local all = async.search("item", 20000)
assert(#all == 10000)
for i, row in ipairs(all) do assert(row.id == ("Item %05d"):format(i)) end
local old = async.names()
assert(async.resolveListing("Item 00001").class == "Pet")
types.ToolEnchant = { Directory = {
    Late = { Name = "Tool", goldenThumbnail = "gold" },
    ["Item 00001"] = { Name = "Shared" },
} }
local worker = coroutine.create(async.refresh)
assert(coroutine.resume(worker) and coroutine.status(worker) == "suspended")
assert(async.names() == old and async.name("Late", "ToolEnchant") == nil)
assert(not async.resolveListing("Item 00001"), "do not infer a class while a directory is being indexed")
table.insert(queue, worker)
drain()
assert(notifications == 2 and async.names() ~= old and async.icon("Late", "ToolEnchant") == "gold")
assert(#async.search("late", 5) == 3)
local collision, problem = async.resolveListing("Item 00001")
assert(not collision and problem == "Ambiguous ID")
view.Destroying.remove()
local stopped = coroutine.create(async.refresh)
assert(coroutine.resume(stopped) and coroutine.status(stopped) == "suspended")
async.stop()
local ok, published = coroutine.resume(stopped)
assert(ok and not published and coroutine.status(stopped) == "dead" and notifications == 2)
print("Sliced sort, snapshot isolation, additional classes and cancellation passed")
