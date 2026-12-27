-- Offline Auto Sell regression tests. No network, player or real inventory.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local inventory, panels, calls, onList = {}, {}, {}, nil
local fakeList = {
    IsA = function(_, name) return name == "RemoteFunction" end,
    InvokeServer = function(_, uid, price, amount)
        table.insert(calls, { uid, price, amount })
        if onList then return onList(uid) end
        return true
    end,
}
local network = { FindFirstChild = function(_, name)
    assert(name == "Booths_CreateListing")
    return fakeList
end }
local storage = {
    FindFirstChild = function(_, name) assert(name == "Network") return network end,
    Library = { Client = { InventoryCmds = {} } },
}
local game = { GetService = function(_, name)
    if name == "ReplicatedStorage" then return storage end
    return {}
end }
local folder = {
    GetChildren = function() return panels end,
    IsA = function(_, name) return name == "Folder" end,
}
local world = { FindFirstChild = function()
    return { FindFirstChild = function() return folder end }
end }
local function mockRequire(key)
    assert(key == storage.Library.Client.InventoryCmds)
    return { State = function()
        local store = { _byType = { Pet = { _byStack = { cat = { _byUID = inventory } } } } }
        return { container = { _store = store } }
    end }
end
local modules = {
    ["src/core/LiveCatalog.lua"] = {},
    ["src/core/Rap.lua"] = { reader = function(row)
        if row.variants and row.variants[1] == "Golden" then return function() return 450 end end
        return nil
    end },
    ["src/shared/Constants.lua"] = require("../src/shared/Constants"),
    ["src/core/SpendSession.lua"] = {},
    ["src/core/Plaza.lua"] = {},
    ["src/core/Purchase.lua"] = {},
}
local function load(path)
    if not modules[path] then
        local env = {
            _G = { IceylandsLoader = { LoadModule = load } },
            game = game, workspace = world, require = mockRequire, Enum = roblox.Enum,
        }
        modules[path] = luau.load(fs.readFile(path), { environment = env, debugName = path })()
    end
    return modules[path]
end
local Selling = load("src/core/Selling.lua")
local Scanner = load("src/core/Scanner.lua")
local function booth(owner, cap, items)
    local scroll = { GetChildren = function() return items end }
    local spot = { IsA = function() return true end }
    return {
        IsA = function(_, class) return class == "Model" end,
        GetAttribute = function(_, key)
            if key == "Owner" then return owner end
            if key == "BoothSlots" then return cap end
        end,
        FindFirstChild = function(_, key)
            if key == "PetScroll" and items then return scroll end
            if key == "Interact" then return spot end
        end,
    }
end
local row = { class = "Pet", name = "Huge Cat", price = 100 }
local function setup()
    calls, inventory, onList = {}, {}, nil
    for _, uid in ipairs({ "a", "b", "c" }) do
        inventory[uid] = { _uid = uid, _data = { id = "Huge Cat", _am = 2 } }
    end
    panels = { booth(7, 5, {}) }
    local state = { SellItems = { row }, SellEnabled = true, HopEnabled = true }
    local app = { Player = { UserId = 7 }, State = state, Scanner = setmetatable({}, Scanner) }
    local selling = Selling.new(app)
    selling:setState(state)
    selling.running = true
    return selling, app
end

do
    local sell = setup()
    local offers = { abc = { uid = "abc", id = "Huge Cat", finish = "Normal", className = "Pet" } }
    local broad = { tier = "Huge", price = 100 }
    assert(#sell:planListings({ broad, row }, offers) == 1)
    broad.price = 99
    local plan, conflict = sell:planListings({ row, broad }, offers)
    assert(conflict and #plan == 0 and #sell:planListings({ broad, row }, offers) == 0)
    broad.enabled = false
    assert(#sell:planListings({ broad, row }, offers) == 1)
    assert(not sell:priceFor({ price = math.huge }))
    assert(not sell:priceFor({ price = 0.5 }))
    assert(not sell:priceFor({ name = "Cat", class = "Pet", variants = { "Normal" } }))
    assert(sell:priceFor({ name = "Cat", class = "Pet", variants = { "Golden" }, rapPercent = 0 }) == 450)
    local testRow = { name = "Cat", class = "Pet", variants = { "Golden" } }
    assert(not sell:priceFor(testRow))
    testRow.rapPercent = -5
    assert(sell:priceFor(testRow) == 428)
    testRow.rapPercent = 5
    assert(sell:priceFor(testRow) == 473)
    assert(not sell:priceFor({ name = "Cat", class = "Pet", variants = { "Golden" }, price = 0 }))
    panels = { booth(9), booth(nil) }
    assert(sell:freeBoothSpot() == panels[2]:FindFirstChild("Interact"))
end

do
    local sell, app = setup()
    local existing = { IsA = function() return true end }
    local slots = { existing }
    panels = { booth(7, 2, slots) }
    app.Scanner.inTransit = true
    sell:runOnce()
    assert(#calls == 0)
    app.Scanner.inTransit = false
    sell:runOnce()
    sell:runOnce()
    assert(#calls == 1 and calls[1][2] == 100 and calls[1][3] == 2)
    assert(not app.Scanner.busy and sell:room(panels[1]) == 0)
    -- One sale and one confirmation in the same refresh.
    slots[1] = { Name = calls[1][1], IsA = existing.IsA }
    sell:runOnce()
    sell:runOnce()
    assert(#calls == 2 and calls[1][1] ~= calls[2][1])
    slots[2] = { Name = calls[2][1], IsA = existing.IsA }
    sell:runOnce()
    assert(#calls == 2)
    table.remove(slots, 1)
    sell:runOnce()
    sell:runOnce()
    assert(#calls == 3 and calls[3][1] ~= calls[2][1] and calls[3][1] ~= calls[1][1])
    panels = { booth(7, 5, nil) }
    sell:runOnce()
    assert(#calls == 3)
end

for _, reason in ipairs({ "stop", "preset", "disabled", "transit", "refused", "uncertain" }) do
    local sell, app = setup()
    onList = function()
        assert(app.Scanner.busy)
        if reason == "stop" then sell:stop()
        elseif reason == "preset" then
            app.State = { SellEnabled = false, SellItems = {} }
            sell:setState(app.State)
        elseif reason == "disabled" then app.State.SellEnabled = false
        elseif reason == "transit" then app.Scanner.inTransit = true
        elseif reason == "refused" then return false, "full"
        elseif reason == "uncertain" then error("connection lost") end
        return true
    end
    local ok = pcall(sell.runOnce, sell)
    assert(ok == (reason ~= "uncertain") and #calls == 1 and not app.Scanner.busy, reason)
    assert((sell.listedUids[calls[1][1]] == true) == (reason ~= "refused"), reason)
end

do
    local sell, app = setup()
    inventory.b._data._am = 0
    inventory.c._uid = "wrong"
    sell:runOnce()
    sell:setState(app.State)
    sell:runOnce()
    assert(#calls == 1 and calls[1][1] == "a")
end
print("Auto Sell pricing, overlap, capacity, cancellation and uncertain outcomes passed")
