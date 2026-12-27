-- Offline Auto Sell regression tests. No network, player or real inventory.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local inventory, panels, calls, removes, onList = {}, {}, {}, {}, nil
local now = 100
local classIndex, claimResult, claimCount, onWait, workerThread, onRemove
local fakeList = {
    IsA = function(_, name) return name == "RemoteFunction" end,
    InvokeServer = function(_, uid, price, amount)
        table.insert(calls, { uid, price, amount })
        if onList then return onList(uid) end
        return true
    end,
}
local network = { FindFirstChild = function(_, name)
    if name == "Booths_ClaimAnyBooth" then
        return {
            IsA = fakeList.IsA,
            InvokeServer = function()
                claimCount += 1
                return claimResult
            end,
        }
    end
    if name == "Booths_RemoveListing" then
        return {
            IsA = fakeList.IsA,
            InvokeServer = function(_, listingKey)
                table.insert(removes, listingKey)
                if onRemove then return onRemove(listingKey) end
                return true
            end,
        }
    end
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
local world = { GetDescendants = function() return {} end, FindFirstChild = function()
    return { FindFirstChild = function() return folder end }
end }
local function mockRequire(key)
    assert(key == storage.Library.Client.InventoryCmds)
    return { State = function()
        local store = { _byType = classIndex or { Pet = { _byStack = { cat = { _byUID = inventory } } } } }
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
local function load(path, scene)
    if scene or not modules[path] then
        local env = {
            _G = { IceylandsLoader = { LoadModule = load } },
            os = setmetatable({ clock = function() return now end }, { __index = os }),
            game = game, workspace = scene or world, require = mockRequire, Enum = roblox.Enum,
            Vector3 = roblox.Vector3,
            task = {
                spawn = function(fn)
                    workerThread = coroutine.create(fn)
                    assert(coroutine.resume(workerThread))
                end,
                wait = function(seconds)
                    if seconds then return coroutine.yield(seconds) end
                    if onWait then onWait() end
                end,
            },
        }
        local value = luau.load(fs.readFile(path), { environment = env, debugName = path })()
        if scene then return value end
        modules[path] = value
    end
    return modules[path]
end
local Selling = load("src/core/Selling.lua")
local Scanner = load("src/core/Scanner.lua")
local function booth(owner, cap, items)
    local scroll = { GetChildren = function() return items end }
    local spot = {
        Name = "Interact",
        IsA = function(_, class) return class == "BasePart" end,
        GetAttribute = function() return nil end,
    }
    local model = {
        Parent = folder,
        IsA = function(_, class) return class == "Model" end,
        GetChildren = function() return { spot } end,
        GetAttribute = function(_, key)
            if key == "Owner" then return owner end
            if key == "BoothSlots" then return cap end
        end,
        FindFirstChild = function(_, key)
            if key == "PetScroll" and items then return scroll end
            if key == "Interact" then return spot end
        end,
    }
    spot.Parent = model
    return model
end
local row = { class = "Pet", name = "Huge Cat", price = 100 }
local function setup()
    now = 100
    calls, inventory, onList = {}, {}, nil
    removes, onRemove = {}, nil
    classIndex, claimResult, claimCount, onWait = nil, false, 0, nil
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

local function nextListings(sell, count)
    for _ = 1, count or 1 do
        now += 1.5
        sell:runOnce()
    end
end

do
    local sell = setup()
    local offers = { abc = { uid = "abc", id = "Huge Cat", finish = "Normal", className = "Pet" } }
    local broad = { class = "Pet", name = "Huge Cat", finish = "Normal", price = 100 }
    local inventoryOffers = {
        basic = { uid = "basic", id = "Huge Cat", finish = "Normal", className = "Pet" },
        rare = { uid = "rare", id = "Huge Dragon", finish = "Normal", className = "Pet" },
    }
    for _, tier in ipairs(modules["src/shared/Constants.lua"].TierOrder) do
        local group = { class = "Pet", tier = tier, price = 20e6 }
        assert(#sell:planListings({ group }, inventoryOffers) == 0)
        group.name = "Huge Dragon"
        assert(#sell:planListings({ group }, inventoryOffers) == 0)
    end
    local exact = { class = "Pet", name = "Huge Cat", price = 20e6 }
    local exactPlan = sell:planListings({ { tier = "Huge", price = 20e6 }, exact }, inventoryOffers)
    assert(#exactPlan == 1 and exactPlan[1].offer.uid == "basic" and exactPlan[1].price == 20e6)
    assert(#sell:planListings({ broad, row }, offers) == 1)
    local hold = { name = "Huge Cat", class = "Pet", enabled = false }
    assert(#sell:planListings({ broad, hold }, offers) == 0)
    assert(#sell:planListings({ hold, broad }, offers) == 0)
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
    app.State.AutoBuy, app.State.HopEnabled = true, false
    app.Scanner.session = { spent = 0 }
    local blocked
    onList = function()
        blocked = app.Scanner:cycle().blocked
        return true
    end
    app.Scanner.inTransit = true
    sell:runOnce()
    assert(#calls == 0)
    app.Scanner.inTransit = false
    sell:runOnce()
    sell:runOnce()
    assert(#calls == 1 and calls[1][2] == 100 and calls[1][3] == 2)
    assert(blocked == "Already in progress", "A listing must finish before the next purchase")
    assert(not app.Scanner.busy and sell:room(panels[1]) == 0)
    -- One sale and one confirmation in the same refresh.
    slots[1] = { Name = calls[1][1], IsA = existing.IsA }
    nextListings(sell)
    sell:runOnce()
    assert(#calls == 2 and calls[1][1] ~= calls[2][1])
    slots[2] = { Name = calls[2][1], IsA = existing.IsA }
    sell:runOnce()
    assert(#calls == 2)
    table.remove(slots, 1)
    nextListings(sell)
    sell:runOnce()
    assert(#calls == 3 and calls[3][1] ~= calls[2][1] and calls[3][1] ~= calls[1][1])
    panels = { booth(7, 5, nil) }
    sell:runOnce()
    assert(#calls == 3)
end

-- Use real instance ancestry for grouped booths, replacement and ownership
-- changes during the availability check. A nested parts folder is not the owner.
do
    local sell, app = setup()
    local original = folder
    folder = roblox.Instance.new("Folder")
    local function child(class, parent)
        local instance = roblox.Instance.new(class)
        instance.Parent = parent
        return instance
    end
    local function add(parent, owner, x)
        local model = child("Model", parent)
        model:SetAttribute("Owner", owner)
        local parts = child("Folder", model)
        local spot = child("Part", parts)
        spot.Name = "Interact"
        spot.Position = roblox.Vector3.new(x, 0, 0)
        spot.CFrame = roblox.CFrame.new(x, 0, 0)
        return model, spot
    end
    local root = { Position = roblox.Vector3.zero }
    app.Player.Character = { FindFirstChild = function() return root end }
    sell:runOnce()
    assert(sell.status == "Waiting for booth models to load")
    local group = child("Folder", folder)
    local taken = add(group, 123, 1)
    sell:runOnce()
    assert(sell.status == "1 occupied • No free signs detected")
    local missing = child("Model", group)
    sell:runOnce()
    assert(sell.status:find("missing interaction") and claimCount == 0)
    missing:Destroy()
    local far, farSpot = add(group, "0", 10)
    local near, nearSpot = add(group, "", 3)
    assert(sell:freeBoothSpot() == nearSpot)
    sell:runOnce()
    assert(claimCount == 1 and sell:freeBoothSpot() == farSpot)
    sell:runOnce()
    assert(claimCount == 1, "Changing candidates must not bypass the claim delay")
    sell.claimRetryAt = 0
    sell:runOnce()
    assert(claimCount == 2 and sell:freeBoothSpot() == nearSpot)
    claimCount, sell.claimRetryAt = 0, 0
    nearSpot:SetAttribute("Owner", 55)
    assert(sell:freeBoothSpot() == farSpot)
    nearSpot:SetAttribute("Owner", 0)
    onWait = function() near:SetAttribute("Owner", 42) end
    sell:runOnce()
    assert(claimCount == 0 and #calls == 0)
    assert(sell:freeBoothSpot() == farSpot)
    onWait = function() far.Parent = nil end
    sell:runOnce()
    assert(claimCount == 0, "Detached booth must not be claimed")
    far.Parent = group
    far:SetAttribute("Owner", -1)
    onWait, claimResult = nil, true
    sell:runOnce()
    assert(claimCount == 1 and #calls == 0)
    far:SetAttribute("Owner", "7")
    assert(sell:ownBooth(7) == far and not sell:freeBoothSpot())
    folder:Destroy()
    folder = original
end

-- Two owned models in the booth list, with the remaining stands rendered
-- separately. A sign is only a location hint and never proves ownership.
do
    local _, app = setup()
    local function child(class, name, parent)
        local instance = roblox.Instance.new(class)
        instance.Name, instance.Parent = name, parent
        return instance
    end
    local scene = roblox.Instance.new("Workspace")
    local owned = child("Folder", "Booths", child("Folder", "__THINGS", scene))
    for i = 1, 2 do child("Model", "Model", owned):SetAttribute("Owner", i) end
    local stands = child("Folder", "Stands", scene)
    local function stand(x)
        local model = child("Model", "Model", stands)
        local info = child("Part", "Info", model)
        info.Position, info.CFrame = roblox.Vector3.new(x, 0, 0), roblox.CFrame.new(x, 0, 0)
        local gui = child("SurfaceGui", "BoothBottom", info)
        local sign = child("TextLabel", "Title", gui)
        sign.Text = "Unclaimed Booth"
        return model, info, sign
    end
    local _, _, hidden = stand(1)
    hidden.Visible = false
    local _, _, disabled = stand(1)
    disabled.Parent.Enabled = false
    local occupied = stand(1)
    occupied:SetAttribute("Owner", 55)
    local player = stand(1)
    child("Humanoid", "Humanoid", player)
    local _, _, similar = stand(1)
    similar.Text = "Not an Unclaimed Booth"
    local nearest, info, label = stand(3)
    label.RichText, label.Text = true, "<b>Unclaimed Booth</b>"
    local spot = child("Part", "Interact", nearest)
    spot.Position, spot.CFrame = info.Position, info.CFrame
    local _, second = stand(4)
    for i = 1, 26 do stand(i + 4) end
    local root = { Position = roblox.Vector3.zero }
    app.Player.Character = { FindFirstChild = function() return root end }
    local sell = load("src/core/Selling.lua", scene).new(app)
    sell:setState(app.State)
    sell.running = true
    local candidate, status = sell:freeBoothSpot()
    assert(candidate == spot and status == "28 free • 2 occupied • Claiming")
    local cached = sell.signCache.labels
    onWait = function() label.Text = "Taken" end
    sell:runOnce()
    assert(claimCount == 0 and sell:freeBoothSpot() == second)
    assert(sell.signCache.labels == cached)
    onWait, claimResult = nil, true
    sell:runOnce()
    assert(claimCount == 1 and #calls == 0)
    assert(sell:freeBoothSpot() ~= second, "Try another free sign if ownership never arrives")
    local mine = child("Model", "Model", owned)
    mine:SetAttribute("Owner", app.Player.UserId)
    child("ScrollingFrame", "PetScroll", mine)
    sell:runOnce()
    nextListings(sell, 2)
    assert(#calls == 3 and claimCount == 1)
    mine:Destroy()
    stands:Destroy()
    local orphan = child("SurfaceGui", "BoothBottom", scene)
    child("TextLabel", "Title", orphan).Text = "Unclaimed Booth"
    sell.signCache.expires = 0
    local absent, message = sell:freeBoothSpot()
    assert(not absent and message:find("2 occupied") and message:find("without a location"))
    sell:stop()
    assert(sell.signCache.labels == nil)
    scene:Destroy()
end

-- Count every move. A free position is not a destination, even when the
-- game ends up assigning that same booth.
for _, scenario in ipairs({
    "different", "same", "late", "respawn", "cancel", "refused", "otherOwner", "expired", "alreadyThere",
}) do
    local sell, app = setup()
    local frame = if scenario == "alreadyThere" then roblox.CFrame.new(65, 3, 1) else roblox.CFrame.new()
    local moves = 0
    local root = setmetatable({}, {
        __index = function(_, key)
            if key == "Position" then return frame.Position end
            if key == "CFrame" then return frame end
        end,
        __newindex = function(_, key, value)
            assert(key == "CFrame")
            moves += 1
            frame = value
        end,
    })
    app.Player.Character = { FindFirstChild = function() return root end }
    local empty = booth(nil)
    local spot = empty:FindFirstChild("Interact")
    spot.Position, spot.CFrame = roblox.Vector3.new(4, 0, 0), roblox.CFrame.new(4, 0, 0)
    panels, claimResult = { empty }, scenario ~= "refused"
    sell:runOnce()
    assert(claimCount == 1 and #calls == 0)
    assert(moves == 0, "Never move to an unconfirmed booth")
    local mine = roblox.Instance.new("Model")
    mine:SetAttribute("Owner", "7")
    local parts = roblox.Instance.new("Folder")
    parts.Parent = mine
    local assigned = roblox.Instance.new("Part")
    assigned.Name = "Interact"
    assigned.CFrame = if scenario == "same" then spot.CFrame else roblox.CFrame.new(65, 0, 0)
    panels = { booth(9), mine }
    if scenario == "late" then
        sell:runOnce()
        assert(moves == 0 and #calls == 0)
    elseif scenario == "respawn" then
        app.Player.Character = { FindFirstChild = function() return root end }
    elseif scenario == "cancel" then
        app.State.SellEnabled = false
        sell:setState(app.State)
    elseif scenario == "expired" then
        sell.claimArrival.expires = 0
    elseif scenario == "otherOwner" then
        parts:SetAttribute("Owner", 9)
    end
    assigned.Parent = parts
    sell:runOnce()
    local shouldMove = scenario == "different" or scenario == "late" or scenario == "same"
    assert(moves == (shouldMove and 1 or 0), "Unexpected movement count in " .. scenario)
    if shouldMove then assert(frame.Position.X == assigned.CFrame.Position.X) end
    assert(#calls == 0 and claimCount == 1)
    -- Moving away after arrival must never pull the player back.
    local panel = roblox.Instance.new("ScrollingFrame")
    panel.Name, panel.Parent = "PetScroll", mine
    frame = roblox.CFrame.new(100, 0, 0)
    sell:runOnce()
    assert(frame.Position.X == 100 and moves == (shouldMove and 1 or 0))
    if shouldMove then
        nextListings(sell, 2)
        assert(#calls == 3 and claimCount == 1, "The assigned booth should still accept listings")
    end
    mine:Destroy()
end

-- Start without a booth and use a class-level item index. A claim alone
-- must never allow listing before the booth and its panel are visible.
do
    local sell, app = setup()
    app.State.SellItems = { { class = "Egg", name = "Exclusive Egg 75", price = 158e6 } }
    local root = { Position = roblox.Vector3.zero }
    app.Player.Character = { FindFirstChild = function() return root end }
    local empty = booth(0)
    local spot = empty:FindFirstChild("Interact")
    spot.Position, spot.CFrame, spot.Parent = roblox.Vector3.new(3, 0, 0), roblox.CFrame.new(3, 0, 0), empty
    panels = { booth(9), empty }
    sell:runOnce()
    assert(claimCount == 0 and sell.status == "No unlisted items match enabled prices")
    classIndex = { Egg = { _byUID = { egg = { _data = { id = "Exclusive Egg 75", _am = 3 }, _uid = "egg" } } } }
    onWait = function() spot.Parent = booth(9) end
    sell:runOnce()
    assert(claimCount == 0 and #calls == 0, "A booth can be taken during the availability check")
    spot.Parent, onWait = empty, nil
    sell:runOnce()
    assert(claimCount == 1 and #calls == 0 and sell.status:find("Retrying"))
    sell:runOnce()
    assert(claimCount == 1, "Respect the claim retry delay")
    sell.claimRetryAt, claimResult = 0, true
    sell:runOnce()
    assert(claimCount == 2 and #calls == 0 and sell.status == "Checking booth ownership")
    -- An owned booth should be inspected immediately, without resetting the claim timer.
    panels = { booth(7, 5, nil) }
    sell:runOnce()
    assert(#calls == 0 and sell.status == "Waiting for the booth panel")
    panels = { booth(7, 5, {}) }
    sell:runOnce()
    assert(#calls == 1 and calls[1][1] == "egg" and calls[1][2] == 158e6 and calls[1][3] == 3)
end

local function seasonalStock(app)
    app.State.SellItems = {
        { class = "Misc", name = "Hot Cocoa", price = 32500 },
        { class = "Fruit", name = "Candycane", price = 27500 },
        { class = "Misc", name = "Christmas Cookie", price = 35000 },
    }
    classIndex = {
        Misc = { _byUID = {
            cocoa = { _uid = "cocoa", _data = { id = "Hot Cocoa", _am = 770 } },
            cookie = { _uid = "cookie", _data = { id = "Christmas Cookie", _am = 362 } },
        } },
        Fruit = { _byUID = { candy = { _uid = "candy", _data = { id = "Candycane", _am = 2694 } } } },
    }
end

-- Pace from acknowledgement, across preset changes. Keep checking capacity
-- while waiting and discard the previous plan before the next submission.
do
    local sell, app = setup()
    seasonalStock(app)
    local slots = {}
    panels = { booth(7, 2, slots) }
    onList = function()
        now += 0.25
        return true
    end
    sell:runOnce()
    assert(#calls == 1 and calls[1][1] == "cocoa")
    onList = nil
    sell:setState(app.State)
    slots[1] = { Name = "manual", IsA = function() return true end }
    now += 1
    sell:runOnce()
    assert(#calls == 1 and sell.status:find("Booth full"))
    slots[1] = nil
    now += 0.375
    sell:runOnce()
    assert(#calls == 1 and not app.Scanner.busy, "Still less than 1.5s since acknowledgement")
    app.State.SellItems[2].enabled = false
    app.State.SellItems[3].price = 36000
    now += 0.125
    sell:runOnce()
    assert(#calls == 2 and calls[2][1] == "cookie" and calls[2][2] == 36000)
end

-- Existing rows and a rejection on the first stack must not starve other stock.
do
    local sell, app = setup()
    seasonalStock(app)
    panels = { booth(7, 3, { { Name = "cookie", IsA = function() return true end } }) }
    onList = function(uid) return uid ~= "cocoa" end
    sell:runOnce()
    sell:runOnce()
    assert(#calls == 2 and calls[1][1] == "cocoa" and calls[2][1] == "candy")
    assert(calls[2][2] == 27500 and calls[2][3] == 2694)
    nextListings(sell)
    assert(#calls == 2 and sell:room(panels[1]) == 1 and not sell.listedUids.cocoa)
    assert(sell.notices[1]:find("Hot Cocoa") and sell.status:find("retry"))
    onList = nil
    now += 28.375
    sell:runOnce()
    assert(#calls == 2, "A declined item must wait the full 30 seconds")
    now += 0.125
    sell:runOnce()
    assert(#calls == 3 and calls[3][1] == "cocoa" and sell:room(panels[1]) == 0)
end

-- A manually listed stack may be displayed under a different listing ID.
do
    local sell, app = setup()
    seasonalStock(app)
    sell.receipts = load("src/core/SaleReceipts.lua").new(app)
    sell.receipts:observe({ PlayerID = 7, BoothID = "7", LifetimeSales = 0, Listings = {
        row1 = { DiamondCost = 35000, ItemData = { uid = "cocoa", class = "Misc", data = { id = "Hot Cocoa", _am = 770 } } },
    } })
    panels = { booth(7, 5, { { Name = "row1", IsA = function() return true end } }) }
    sell:runOnce()
    nextListings(sell)
    assert(#calls == 2 and calls[1][1] == "candy" and calls[2][1] == "cookie")
    assert(not sell.receipts.tracked.cocoa)
end

-- Six removed rows should become eligible again even with unchanged inventory IDs.
for _, count in ipairs({ 6, 3 }) do
    local sell, app = setup()
    seasonalStock(app)
    local stock = classIndex.Misc._byUID
    local slots, rows = {}, {}
    panels = { booth(7, 6, slots) }
    app.State.SellItems = { app.State.SellItems[1] }
    app.Webhooks = { Sale = function() error("A delisting is not a sale") end }
    sell.receipts = load("src/core/SaleReceipts.lua").new(app)
    for i = 1, 6 do
        local uid = "cocoa" .. i
        stock[uid] = { _uid = uid, _data = { id = "Hot Cocoa", _am = i } }
    end
    stock.cocoa = nil
    sell:runOnce()
    nextListings(sell, 5)
    assert(#calls == 6)
    for i, call in ipairs(calls) do
        local key = "row" .. i
        slots[i] = { Name = key, IsA = function() return true end }
        rows[key] = { DiamondCost = 32500, ItemData = stock[call[1]] }
    end
    local function update()
        sell.receipts:observe({ PlayerID = 7, BoothID = "7", LifetimeSales = 0, Listings = rows })
    end
    update()
    nextListings(sell)
    local expected = {}
    for i = 6, 7 - count, -1 do
        expected[calls[i][1]] = true
        slots[i], rows["row" .. i] = nil, nil
    end
    sell:runOnce()
    sell:runOnce()
    assert(#calls == 6, "The panel alone cannot release a listing")
    update()
    sell:runOnce()
    assert(#calls == 6, "Wait for a second clear check")
    sell:runOnce()
    nextListings(sell, count)
    assert(#calls == 6 + count, ("Expected %d refills, got %d"):format(count, #calls - 6))
    for i = 7, #calls do
        local uid, price, quantity = table.unpack(calls[i])
        assert(expected[uid] and price == 32500 and quantity == stock[uid]._data._am)
        expected[uid] = nil
    end
    assert(not next(expected) and #removes == 0)
end

-- Inventory includes reserved units. Exercise both sources of confirmation
-- separately because panel and booth updates can arrive in either order.
local function listedStock(amount, accepted)
    local sell, app = setup()
    seasonalStock(app)
    local slots = {}
    panels = { booth(7, 5, slots) }
    app.State.SellItems = { app.State.SellItems[2] }
    local data = classIndex.Fruit._byUID.candy._data
    data._am = amount
    sell.receipts = load("src/core/SaleReceipts.lua").new(app)
    if accepted == false then onList = function() return nil end end
    sell:runOnce()
    onList, sell.retryAt = nil, 0
    assert(#calls == 1 and calls[1][1] == "candy" and calls[1][2] == 27500)
    local function update(quantity, extra, price)
        local entry = quantity and { DiamondCost = price or 27500,
            ItemData = { uid = "candy", class = "Fruit", data = { id = "Candycane", _am = quantity } } } or nil
        sell.receipts:observe({ PlayerID = 7, BoothID = "7", LifetimeSales = 0,
            Listings = { row1 = entry, other = extra and entry or nil } })
    end
    update(calls[1][3])
    slots[1] = { Name = "row1", IsA = function() return true end }
    now += 1.5
    return sell, app, data, slots, update
end

for _, panelFirst in ipairs({ true, false }) do
    local sell, app, data, slots, update = listedStock(1726)
    assert(calls[1][3] == 1726)
    data._am = 1736
    sell:runOnce()
    sell:runOnce()
    assert(#removes == 1 and removes[1] == "row1" and #calls == 1, "Wait for removal confirmation")
    if panelFirst then slots[1] = nil else update(nil) end
    sell:runOnce()
    assert(#calls == 1 and #removes == 1)
    if panelFirst then update(nil) else slots[1] = nil end
    data._am = 1741
    sell:runOnce()
    assert(#calls == 2 and calls[2][3] == 1741 and calls[2][2] == 27500)
    assert(sell:room(panels[1]) == 4 and sell.receipts.tracked.candy.offer.amount == 1741)
end

for _, reason in ipairs({ "shrink", "partial", "duplicate", "stale", "price", "rule", "booth", "uncertain", "cap" }) do
    local sell, app, data, slots, update = listedStock(reason == "cap" and 50001 or 770, reason ~= "uncertain")
    data._am = 780
    if reason == "shrink" then data._am = 769
    elseif reason == "partial" then update(760)
    elseif reason == "duplicate" then update(770, true)
    elseif reason == "stale" then slots[1] = nil
    elseif reason == "price" then update(770, false, 1)
    elseif reason == "rule" then app.State.SellItems[1].price = 1
    elseif reason == "booth" then panels = { booth(7, 5, slots) }
    elseif reason == "cap" then
        assert(calls[1][3] == 50000 and sell.receipts.tracked.candy.offer.amount == 50000)
        data._am = 50100
    end
    sell:runOnce()
    assert(#removes == 0 and #calls == 1, reason)
end

do
    local sell, app, data = listedStock(770)
    data._am = 780
    onRemove = function() return false end
    sell:runOnce()
    assert(#removes == 1 and #calls == 1)
    table.insert(app.State.SellItems, { class = "Misc", name = "Hot Cocoa", price = 32500 })
    sell:runOnce()
    assert(#removes == 1 and #calls == 2 and calls[2][1] == "cocoa")
    sell.rejected.candy, onRemove = 0, nil
    nextListings(sell)
    assert(#removes == 2 and #calls == 2)
end

for _, reason in ipairs({ "lost", "missing", "stopped", "changed" }) do
    local sell, app, data, slots, update = listedStock(770)
    data._am = 780
    onRemove = function()
        if reason == "lost" then error("lost response") end
        if reason == "missing" then return nil end
        if reason == "stopped" then sell:stop() else app.State.SellItems[1].enabled = false end
        return true
    end
    local ok = pcall(sell.runOnce, sell)
    assert(ok == (reason ~= "lost"))
    sell.retryAt = 0
    sell:runOnce()
    slots[1] = nil
    update(nil)
    sell:runOnce()
    assert(#removes == 1 and #calls == 1, reason)
end

-- A sale can arrive between two panel draws. Do not lose that slot.
do
    local sell, app, _, slots, update = listedStock(770)
    slots[1] = nil
    update(nil)
    assert(sell:room(panels[1]) == 5)
end

-- A completed sale frees the slot, but the old inventory can lag behind.
for _, restocked in ipairs({ 10, 770 }) do
    local sell, app, data, slots = listedStock(770)
    local sent = 0
    app.Webhooks = { Sale = function() sent += 1 end }
    sell.receipts:observe({ PlayerID = 7, BoothID = "7", LifetimeSales = 770 * 27500, Listings = {} })
    slots[1] = nil
    for _ = 1, 4 do sell:runOnce() end
    assert(#calls == 1 and sent == 1, "Do not replay sold inventory")
    if restocked == 770 then
        data._am = 0
        sell:runOnce()
    end
    data._am = restocked
    sell:runOnce()
    sell:runOnce()
    assert(#calls == 2 and calls[2][3] == restocked and sent == 1)
end

-- A booth may use the inventory ID as the listing key with no separate UID.
do
    local sell, app = setup()
    seasonalStock(app)
    app.State.SellItems = { app.State.SellItems[1] }
    sell.receipts = load("src/core/SaleReceipts.lua").new(app)
    sell:runOnce()
    local item = { class = "Misc", data = { id = "Hot Cocoa", _am = 770 } }
    sell.receipts:observe({ PlayerID = 7, BoothID = "7", LifetimeSales = 0, Listings = {
        cocoa = { DiamondCost = 32500, ItemData = item },
    } })
    sell.receipts:observe({ PlayerID = 7, BoothID = "7", LifetimeSales = 0, Listings = {} })
    nextListings(sell, 2)
    assert(#calls == 2 and calls[2][1] == "cocoa")
end

-- A late panel, another reservation, or a disabled rule must block a refill.
for _, reason in ipairs({ "panel", "manual", "disabled", "uncertain", "duplicate", "booth", "reprice" }) do
    local sell, app, data, slots, update = listedStock(770, reason ~= "uncertain")
    if reason == "duplicate" then update(770, true) end
    update(nil)
    sell:runOnce()
    sell:runOnce()
    assert(#calls == 1)
    if reason == "panel" then
        slots[1] = nil
        sell:runOnce()
        slots[1] = { Name = "row1", IsA = function() return true end }
    else
        slots[1] = nil
    end
    if reason == "manual" then update(770, false, 30000)
    elseif reason == "disabled" then app.State.SellItems[1].enabled = false
    elseif reason == "booth" then panels = { booth(7, 5, {}) }
    elseif reason == "reprice" then
        app.State.SellItems[1].price = 31000
        data._am = 450
    end
    for _ = 1, 3 do sell:runOnce() end
    if reason == "reprice" then
        assert(#calls == 2 and calls[2][2] == 31000 and calls[2][3] == 450)
    else
        assert(#calls == 1 and #removes == 0, reason)
    end
end

-- Losing the original booth snapshot invalidates replacement rights.
do
    local sell, app, data, _, update = listedStock(770)
    sell.receipts:observe({ PlayerID = 7, BoothID = "another", LifetimeSales = 0, Listings = {} })
    update(770)
    data._am = 780
    sell:runOnce()
    assert(#calls == 1 and #removes == 0)
end

-- A manual row is not confirmation of a pending automatic listing.
do
    local sell, app = setup()
    seasonalStock(app)
    local slots = {}
    panels = { booth(7, 2, slots) }
    onList = function() return nil end
    sell:runOnce()
    slots[1] = { Name = "manual", IsA = function() return true end }
    onList, sell.retryAt = nil, 0
    sell:runOnce()
    assert(#calls == 1 and sell:room(panels[1]) == 0)
    slots[1] = { Name = "cocoa", IsA = function() return true end }
    sell:runOnce()
    assert(#calls == 2 and calls[2][1] == "candy")
end

-- A pending replacement cannot send a balance cycle back to buying early.
do
    local sell, app, data, slots, update = listedStock(770)
    app.State.BalanceCycle, app.State.BuyAt = true, 10e9
    app.Wallet = { read = function() return 300e6 end }
    data._am = 780
    sell:runOnce()
    slots[1] = nil
    sell:runOnce()
    sell:runOnce()
    assert(not sell.stockEmpty and #calls == 1 and #removes == 1)
    update(nil)
    sell:runOnce()
    assert(#calls == 2 and calls[2][3] == 780)
end

-- Even when every stack is refused, check fresh stock before retrying.
do
    local sell, app = setup()
    seasonalStock(app)
    onList = function() return false end
    sell:runOnce()
    sell.rejected.cocoa = -2
    sell:runOnce()
    sell.rejected.candy = -1
    sell:runOnce()
    assert(#calls == 3 and calls[3][1] == "cookie")
    sell:runOnce()
    assert(#calls == 4 and calls[4][1] == "cocoa")
    sell:runOnce()
    assert(#calls == 5 and calls[5][1] == "candy")
    sell:runOnce()
    assert(#calls == 5 and sell:room(panels[1]) == 5)
end

-- The worker must not touch the status label or draw a toast, including
-- when reporting a failure. A later tick can still claim and list stock.
do
    local sell, app = setup()
    local function forbidden() error("UI access from selling worker") end
    app.Window = { DrawSellStatus = forbidden }
    app.Toasts = { Push = forbidden }
    seasonalStock(app)
    local root = { Position = roblox.Vector3.zero }
    app.Player.Character = { FindFirstChild = function() return root end }
    local empty = booth(nil)
    local spot = empty:FindFirstChild("Interact")
    spot.Position, spot.CFrame, spot.Parent = roblox.Vector3.zero, roblox.CFrame.new(), empty
    panels = { empty }
    onWait = function() error("test interruption", 0) end
    sell.running = false
    sell:start()
    assert(sell.status == "Sell interrupted • Check alerts")
    assert(sell.notices[1] == "Sell interrupted: test interruption")
    assert(claimCount == 0 and coroutine.status(workerThread) == "suspended")
    onWait, claimResult, sell.retryAt = nil, true, 0
    assert(coroutine.resume(workerThread))
    assert(claimCount == 1 and #calls == 0 and sell.status == "Checking booth ownership")
    panels = { booth(7, 5, {}) }
    for i, waitTime in ipairs({ 1, 0.5, 1, 0.5, 1 }) do
        local ok, delay = coroutine.resume(workerThread)
        assert(ok and delay == waitTime, "Worker must check the booth after 1s and wake at 1.5s")
        assert(#calls == math.ceil(i / 2) and not app.Scanner.busy)
        now += delay
    end
    assert(calls[1][1] == "cocoa" and calls[1][2] == 32500 and calls[1][3] == 770)
    assert(calls[2][1] == "candy" and calls[2][2] == 27500 and calls[2][3] == 2694)
    assert(calls[3][1] == "cookie" and calls[3][2] == 35000 and calls[3][3] == 362)
    sell:stop()
    assert(coroutine.resume(workerThread) and coroutine.status(workerThread) == "dead")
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
    assert((sell.listedUids[calls[1][1]] ~= nil) == (reason ~= "refused"), reason)
end

-- Missing acknowledgements are different from a refusal. Hold the uncertain
-- stack and its slot even after the transport cooldown ends.
do
    local sell, app = setup()
    seasonalStock(app)
    panels = { booth(7, 2, {}) }
    onList = function() return nil end
    sell:runOnce()
    assert(#calls == 1 and sell.listedUids.cocoa and not sell.rejected.cocoa)
    sell.retryAt, onList = 0, nil
    sell:runOnce()
    assert(#calls == 2 and calls[2][1] == "candy" and sell:room(panels[1]) == 0)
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
-- A request that completes after the sell deadline must not start another listing.
do
    local sell, app = setup()
    app.State.CycleEnabled, app.CycleDeadline = true, os.time() + 60
    onList = function()
        app.CycleDeadline = os.time()
        return true
    end
    sell:runOnce()
    nextListings(sell)
    assert(#calls == 1)
end

-- Either webhook alone should start the observer, without starting automation.
for _, summaryOnly in ipairs({ true, false }) do
    local _, app = setup()
    local sent = {}
    app.State.SellEnabled, app.State.SellItems = false, {}
    app.Webhooks = { Routes = { ["Auto sell"] = true }, Sale = function(_, offer) table.insert(sent, offer) end }
    if summaryOnly then
        app.Webhooks.Routes = { ["Hourly summary"] = true }
        app.Webhooks.Reports = {}
    end
    local sell = Selling.new(app)
    sell:setState(app.State)
    local listener
    local original = network.FindFirstChild
    network.FindFirstChild = function(_, name)
        assert(name == "Booths_Broadcast")
        return {
            IsA = function(_, kind) return kind == "RemoteEvent" end,
            OnClientEvent = { Connect = function(_, callback)
                listener = callback
                return { Disconnect = function() listener = nil end }
            end },
        }
    end
    sell:start()
    network.FindFirstChild = original
    assert(listener and sell.phase == "idle" and #calls == 0)
    local row = { DiamondCost = 100, ItemData = { class = "Egg", data = { id = "Egg", _am = 2 } } }
    listener(app.Player, { PlayerID = 7, BoothID = "7", LifetimeSales = 0, Listings = { x = row } })
    listener(app.Player, { PlayerID = 7, BoothID = "7", LifetimeSales = 200 })
    listener(app.Player, { PlayerID = 7, BoothID = "7", Listings = {} })
    assert(#sent == 1 and sent[1].manual and sent[1].amount == 2 and #calls == 0)
    sell:stop()
    assert(not listener and coroutine.resume(workerThread))
end

-- Pair changes in either order. The webhook also covers items outside sell rules.
local function saleFixture()
    local _, app = setup()
    local sent = {}
    app.Webhooks = { Revision = {}, Sale = function(_, offer) table.insert(sent, offer) end }
    local receipts = load("src/core/SaleReceipts.lua").new(app)
    local function update(gems, quantity, id, owner)
        local rows = {}
        if quantity and quantity > 0 then
            rows.cookie = { DiamondCost = 35000, ItemData = {
                uid = "cookie-uid", class = "Misc", data = { id = "Christmas Cookie", _am = quantity },
            } }
        end
        receipts:observe({ PlayerID = owner or 7, BoothID = id or "1", LifetimeSales = gems,
            Listings = quantity ~= nil and rows or nil })
    end
    update(1000, 10)
    return receipts, sent, update, app
end

for _, first in ipairs({ "counter", "row" }) do
    for _, sparse in ipairs({ true, false }) do
        local receipts, sent, update = saleFixture()
        if first == "row" then
            if sparse then update(nil, 7) else update(1000, 7) end
        else
            if sparse then update(106000, nil) else update(106000, 10) end
        end
        assert(#sent == 0)
        update(106000, 7, "1", 99)
        assert(#sent == 0)
        now += 1
        if not sparse then update(106000, 7)
        elseif first == "row" then update(106000, nil)
        else update(nil, 7) end
        update(106000, 7)
        assert(#sent == 1 and sent[1].amount == 3 and sent[1].manual, first)
        assert(sent[1].id == "Christmas Cookie" and sent[1].diamondCost == 35000)
        if first == "row" then update(106000, 0) else update(351000, 7) end
        now += 1
        update(351000, 0)
        update(351000, 0)
        assert(#sent == 2 and sent[2].amount == 7)
    end
end

for _, reason in ipairs({ "expired", "reappeared", "booth", "invalid", "route", "stop", "replacement" }) do
    local receipts, sent, update, app = saleFixture()
    if reason == "replacement" then
        app.Selling = { removals = { ["cookie-uid"] = { key = "cookie" } } }
    end
    update(1000, 0)
    if reason == "expired" then
        now += 4
        update(1000, 0)
        now += 2
    elseif reason == "reappeared" then update(1000, 10)
    elseif reason == "booth" then update(1000, 0, "2")
    elseif reason == "invalid" then update(-1, 0)
    elseif reason == "route" then app.Webhooks.Revision["Auto sell"] = 1
    elseif reason == "stop" then receipts:stop() end
    update(351000, reason == "reappeared" and 10 or 0)
    assert(#sent == 0, reason)
end

-- A stale increase must never confirm an unrelated later removal.
do
    local receipts, sent, update = saleFixture()
    update(351000, 10)
    now += 6
    update(351000, 0)
    assert(#sent == 0)
end

-- Two quantity updates can share one proceeds update, and vice versa.
do
    local receipts, sent, update = saleFixture()
    update(1000, 8)
    update(1000, 5)
    update(176000, 5)
    assert(#sent == 2 and sent[1].amount == 2 and sent[2].amount == 3)
    update(211000, 5)
    update(351000, 5)
    update(351000, 0)
    assert(#sent == 3 and sent[3].amount == 5)
end

-- Auto Sell and manual sales share the counter but keep their own receipts.
do
    local sell, app = setup()
    local sent = {}
    app.Webhooks = { Sale = function(_, offer) table.insert(sent, offer) end }
    local receipts = load("src/core/SaleReceipts.lua").new(app)
    local broadcast
    local event = {
        IsA = function(_, kind) return kind == "RemoteEvent" end,
        OnClientEvent = { Connect = function(_, listener)
            assert(not broadcast)
            broadcast = listener
            return { Disconnect = function() broadcast = nil end }
        end },
    }
    local mockStorage = { FindFirstChild = function(_, key)
        assert(key == "Network")
        return { FindFirstChild = function(_, name)
            assert(name == "Booths_Broadcast")
            return event
        end }
    end }
    receipts:connect(mockStorage)
    receipts:connect(mockStorage)
    sell.receipts = receipts
    sell:runOnce()
    nextListings(sell, 2)
    assert(#calls == 3 and #sent == 0)
    local function entry(uid, quantity)
        return { DiamondCost = 100, ItemData = { uid = uid, class = "Pet", data = { id = "Huge Cat", _am = quantity } } }
    end
    local rows = { a1 = entry("a", 2), b1 = entry("b", 2), c1 = entry("c", 2), manual = entry("d", 3) }
    local function update(gems, owner, boothId)
        broadcast(app.Player, { PlayerID = owner or 7, LifetimeSales = gems, BoothID = boothId or "1", Listings = rows })
    end
    app.LastSaleAt = 1
    update(1000)
    rows.a1.ItemData.data._am = 1
    update(1100, 8)
    assert(#sent == 0)
    update(1100)
    update(1100)
    assert(#sent == 1 and sent[1].amount == 1 and sent[1].diamondCost == 100)
    assert(app.LastSaleAt > 1, "A sale resets the balance cycle inactivity timeout")
    rows.a1, rows.b1, rows.manual = nil, nil, nil
    update(1700)
    local manual, automatic = 0, 0
    for _, sale in ipairs(sent) do
        if sale.manual then manual += sale.amount else automatic += sale.amount end
    end
    assert(#sent == 4 and manual == 3 and automatic == 4)
    rows.c1 = nil
    update(1700)
    assert(#sent == 4, "A removed row alone must not generate a receipt")
    update(1900)
    assert(#sent == 5 and not sent[5].manual and sent[5].amount == 2)
    rows.e1 = entry("e", 2)
    receipts:listed({uid = "e", id = "Huge Cat", tier = 0, finish = "Normal", amount = 2}, 100)
    update(2000)
    rows.e1 = nil
    update(2100)
    assert(#sent == 5, "An unexplained change must not generate a receipt")
    update(2400, 7, "2")
    receipts:stop()
    assert(not broadcast and not receipts.last and not next(receipts.tracked))
end

do
    local Presets = load("src/core/Presets.lua")
    local state = Presets.Defaults()
    state.SellItems = { row }
    state.Items = {
        { name = "Huge Cat", class = "Pet", maxGems = 50 },
        { name = "Egg", class = "Egg", enabled = false, maxGems = 50 },
        { name = "Cat", class = "Pet", partial = true, maxGems = 50 },
        { name = "Titanic Cat", class = "Pet", variants = { "Shiny", "Golden" }, maxGems = 100 },
    }
    for _, tier in ipairs(modules["src/shared/Constants.lua"].TierOrder) do
        table.insert(state.Items, { tier = tier, class = "Pet", maxGems = 20e6 })
    end
    local added, skipped = Presets.copyToSell(state)
    assert(added == 1 and skipped == 8 and state.SellItems[1].price == 100)
    local held = state.SellItems[2]
    assert(held.name == "Titanic Cat" and not held.tier and held.variants[1] == "Shiny" and held.variants ~= state.Items[4].variants)
    assert(held.enabled == false and not held.price and not held.rapPercent and not held.maxGems)
    assert(Presets.copyToSell(state) == 0 and #state.SellItems == 2 and #state.Items == 10)
end

for _, hop in ipairs({ true, false }) do
    local cycle = load("src/core/TradeCycle.lua")
    local state = load("src/core/Presets.lua").Defaults()
    local app = { State = state, Scanner = { setState = function() end, sessionSpend = 42 },
        Selling = { setState = function() end }, Toasts = { Push = function() end } }
    state.Items = { { name = "Egg", class = "Egg", maxGems = 500 } }
    state.HopEnabled = hop
    assert(cycle.change(app, "CycleEnabled", true, 0) and not state.CycleEnabled)
    state.SellItems = { { name = "Egg", class = "Egg", rapPercent = 0 } }
    assert(not cycle.change(app, "CycleEnabled", true, 0))
    cycle.advance(app, 3599)
    assert(state.AutoBuy and not state.SellEnabled and state.HopEnabled == hop)
    app.Scanner.inTransit = true
    cycle.advance(app, 3600)
    assert(state.AutoBuy)
    app.Scanner.inTransit = false
    cycle.advance(app, 3600)
    assert(state.SellEnabled and not state.AutoBuy and not state.HopEnabled and state.ResumeHop == hop)
    assert(cycle.change(app, "HopEnabled", true, 3601) and not state.HopEnabled)
    cycle.advance(app, 7200)
    assert(state.AutoBuy and not state.SellEnabled and state.HopEnabled == hop and app.Scanner.sessionSpend == 42)
    cycle.advance(app, 10800)
    assert(state.SellEnabled and not state.AutoBuy)
    cycle.change(app, "AutoBuy", true, 10801)
    assert(not state.CycleEnabled and not app.CycleDeadline and state.AutoBuy and state.SellEnabled)
    assert(not state.HopEnabled and state.ResumeHop == hop)
    assert(cycle.change(app, "HopEnabled", true, 10802) and not state.HopEnabled)
    cycle.change(app, "AutoBuy", false, 10802)
    assert(not state.AutoBuy and state.SellEnabled and not state.HopEnabled)
    cycle.change(app, "SellEnabled", false, 10803)
    assert(state.HopEnabled == hop)
    state.BuyMinutes = 2
    cycle.change(app, "CycleEnabled", true, 11000)
    state.SellItems = {}
    cycle.advance(app, 11120)
    assert(not state.CycleEnabled and not state.AutoBuy and not state.SellEnabled and not state.HopEnabled)
end

do
    local cycle = load("src/core/TradeCycle.lua")
    local state = load("src/core/Presets.lua").Defaults()
    state.Items = { { name = "Egg", class = "Egg", maxGems = 500 } }
    state.SellItems = { row }
    state.HopEnabled = true
    local gems = 500e6
    local app = { State = state, Scanner = { setState = function() end, sessionSpend = 42 },
        Selling = { setState = function(self) self.stockEmpty = false end }, Wallet = { read = function() return gems end } }
    assert(not cycle.change(app, "CycleEnabled", true, 0))
    assert(not cycle.change(app, "BalanceCycle", true, 1))
    assert(state.AutoBuy and state.BalanceCycle and not state.CycleEnabled and not app.CycleDeadline)
    cycle.advance(app, 8000)
    assert(state.AutoBuy, "A timer must not interrupt balance mode")
    gems = 100e6
    cycle.advance(app, 8001)
    assert(state.SellEnabled and not state.AutoBuy and not state.HopEnabled and state.ResumeHop)
    app.Selling.stockEmpty = true
    cycle.advance(app, 9001)
    assert(state.SellEnabled, "Neither timeout nor sell-out may bypass the reserve")
    gems = 105e6
    cycle.advance(app, 9002)
    assert(state.AutoBuy and state.HopEnabled and app.Scanner.waitForSpend)
    app.Scanner.floorReached = true
    cycle.advance(app, 9003)
    assert(state.SellEnabled and not state.AutoBuy and not app.Scanner.floorReached)
    app.Selling.stockEmpty = true
    cycle.advance(app, 9004)
    assert(state.AutoBuy and not state.SellEnabled, "Resume when stock runs out above the floor")
    gems = 95e6
    cycle.advance(app, 9010)
    gems = 350e6
    app.LastSaleAt = 9800
    cycle.advance(app, 10699)
    assert(state.SellEnabled)
    cycle.advance(app, 10700)
    assert(state.AutoBuy and state.HopEnabled, "No sales timeout starts at the latest sale")
    state.NoSaleMinutes = 0
    state.Reserve = 400e6
    cycle.advance(app, 10701)
    assert(state.SellEnabled)
    gems = 10e9 - 1
    cycle.advance(app, 20000)
    assert(state.SellEnabled)
    gems = 10e9
    state.SessionCap = 42
    cycle.advance(app, 20001)
    assert(not cycle.canList(app))
    assert(state.SellEnabled, "Reaching the high threshold cannot reset session spending")
    state.SessionCap = 0
    cycle.advance(app, 20002)
    assert(state.AutoBuy and state.HopEnabled and not state.SellEnabled and not app.Scanner.waitForSpend)
    gems = nil
    cycle.advance(app, 30000)
    assert(state.AutoBuy)
    cycle.change(app, "BalanceCycle", false, 30001)
    assert(not state.BalanceCycle and not state.AutoBuy and not state.HopEnabled)
    assert(cycle.change(app, "BalanceCycle", true, 30002))
    gems, state.BuyAt = 600e6, 300e6
    assert(cycle.change(app, "BalanceCycle", true, 30003) and not state.BalanceCycle)
end

do
    local sell, app = setup()
    app.State.BalanceCycle, app.State.BuyAt = true, 10e9
    app.Wallet = { read = function() return 300e6 end }
    inventory = { a = { _uid = "a", _data = { id = "Unpriced Cat" } } }
    local slots = { { Name = "old", IsA = function() return true end } }
    panels = { booth(7, 5, slots) }
    sell:runOnce()
    sell:runOnce()
    assert(not sell.stockEmpty)
    slots[1] = nil
    sell:runOnce()
    assert(not sell.stockEmpty)
    sell:runOnce()
    assert(sell.stockEmpty and #calls == 0)
    panels = { booth(7, 5, nil) }
    sell:runOnce()
    assert(not sell.stockEmpty, "A missing panel cannot confirm a sell-out")
end

print("Auto Sell pricing, overlap, capacity, cancellation and uncertain outcomes passed")
