-- Build actual GUI instances with simulated input signals. No game session required.
local serde = require("@lune/serde")
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local signals = {}
local function signal(object, event)
    local key = object:GetDebugId() .. event
    if not signals[key] then
        local eventSignal = {}
        local listeners = {}
        function eventSignal:Connect(callback)
            local connection = {}
            listeners[connection] = callback
            function connection:Disconnect()
                listeners[self] = nil
            end
            return connection
        end
        function eventSignal:Once(callback)
            local connection
            connection = self:Connect(function(...)
                connection:Disconnect()
                callback(...)
            end)
            return connection
        end
        function eventSignal.fire(...)
            for _, callback in pairs(table.clone(listeners)) do
                callback(...)
            end
        end
        signals[key] = eventSignal
    end
    return signals[key]
end

for event, class in pairs({
    FocusLost = "TextBox", ChildAdded = "Instance", ChildRemoved = "Instance",
    MouseEnter = "GuiObject", MouseLeave = "GuiObject",
    Activated = "GuiButton", InputBegan = "GuiObject", MouseButton1Down = "GuiButton", Destroying = "Instance",
}) do
    roblox.implementProperty(class, event, function(object) return signal(object, event) end)
end
roblox.implementMethod("Instance", "GetPropertyChangedSignal", signal)

local input = roblox.Instance.new("Folder")
local plays = 0
roblox.implementMethod("Sound", "Play", function(sound)
    assert(sound.SoundId == "rbxasset://sounds/electronicpingshort.wav" or sound.SoundId == "rbxassetid://8844")
    assert(math.abs(sound.Volume - 0.35) < 0.001 and sound.TimePosition == 0)
    plays += 1
end)
local pending
local pauseMotion = false
local clock, pixels = 0, 0
local snowLoops = {}
local function tween(_, object, info, goal)
    if object.Name == "SnowSheet" then
        assert(info.repeats == -1 and info.duration >= 20 and goal.Position.Y.Scale == 1)
        return {
            Play = function() snowLoops[object] = "playing" end,
            Pause = function() snowLoops[object] = "paused" end,
            Cancel = function() snowLoops[object] = nil end,
        }
    end
    local completed = signal(roblox.Instance.new("Folder"), "completed")
    local function finish()
        for key, value in pairs(goal) do
            object[key] = value
            object:GetPropertyChangedSignal(key).fire()
        end
        completed.fire(roblox.Enum.PlaybackState.Completed)
    end
    return {
        Completed = completed,
        Cancel = function() completed.fire(roblox.Enum.PlaybackState.Cancelled) end,
        Play = function()
            if object.Name == "SnowPixel" then
                pixels += 1
                assert(goal.BackgroundTransparency == 1 and goal.Position.Y.Offset > object.Position.Y.Offset)
            end
            if pauseMotion and object:IsA("NumberValue") and info.duration > 0 then
                pending = { value = object, finish = finish }
            else
                finish()
            end
        end,
    }
end
local services = {
    Lighting = roblox.Instance.new("Lighting"),
    Workspace = roblox.Instance.new("Workspace"),
    GuiService = {
        ReducedMotionEnabled = false,
        GetPropertyChangedSignal = function(_, property) return signal(input, property) end,
    },
    RunService = { PreRender = {} },
    UserInputService = {
        WindowFocusReleased = signal(input, "blur"),
        InputBegan = signal(input, "began"), InputChanged = signal(input, "changed"), InputEnded = signal(input, "ended"),
    },
    TweenService = { Create = tween },
    HttpService = {
        JSONEncode = function(_, value) return serde.encode("json", value) end,
        JSONDecode = function(_, value) return serde.decode("json", value) end,
    },
    -- Live directory shapes for the Items editor's catalog picker: pets carry
    -- "thumbnail", eggs "icon"; currency (absent here) has neither.
    ReplicatedStorage = {
        Library = {
            Items = {
                Types = {
                    Types = {
                        Pet = {
                            Directory = {
                                ["Shared Identifier"] = { name = "Matching Name" },
                                ["Gourd Piggy"] = { name = "Gourd Piggy", thumbnail = "rbxassetid://100" },
                                ["Robot"] = { name = "Robot", thumbnail = "rbxassetid://50" },
                            },
                        },
                        Egg = {
                            Directory = {
                                ["Shared Identifier"] = { name = "Matching Name" },
                                ["Exclusive Egg 75"] = { name = "Exclusive Egg 75", icon = "rbxassetid://75" },
                                ["Test Egg Alpha"] = { name = "Luminous Test Egg", icon = "rbxassetid://900" },
                            },
                        },
                    },
                },
            },
        },
    },
}
local gui = roblox.Instance.new("ScreenGui")
gui.AbsoluteSize = roblox.Vector2.new(1280, 720)
local cache = {}
local delayed = {}
local latestThread
local graphicsSettings = { SavedQualityLevel = roblox.Enum.SavedQualitySetting.Automatic }
local environment = {
    UserSettings = function() return { GameSettings = graphicsSettings } end,
    os = { clock = function() return clock end, date = os.date, time = os.time },
    task = { delay = function(seconds, callback)
        table.insert(delayed, { seconds = seconds, run = callback })
    end,
    spawn = function(callback, ...)
        local thread = coroutine.create(callback)
        local ok, err = coroutine.resume(thread, ...)
        if not ok then error(err, 0) end
        latestThread = thread
        return thread
    end,
    wait = function() if coroutine.isyieldable() then return coroutine.yield() end end },
    _G = {},
    game = { GetService = function(_, name) return assert(services[name], name) end },
    Instance = { new = function(class, parent)
        local object = roblox.Instance.new(class)
        if class == "ScreenGui" then
            object.AbsoluteSize = gui.AbsoluteSize
        elseif object:IsA("GuiObject") then
            object.AbsoluteSize = roblox.Vector2.new(gui.AbsoluteSize.X - 49, 60)
        end
        object.Parent = parent
        return object
    end },
    TweenInfo = { new = function(duration, _, _, repeats) return { duration = duration, repeats = repeats } end },
}
for _, key in ipairs({ "Vector2", "UDim", "UDim2", "Color3", "ColorSequence", "NumberSequence", "NumberSequenceKeypoint", "Enum", "typeof" }) do
    environment[key] = roblox[key]
end
local success, failure = pcall(environment.task.spawn, function() error("spawn failure", 0) end)
assert(not success and tostring(failure):find("spawn failure", 1, true))

local function loadModule(path)
    if not cache[path] then
        cache[path] = luau.load(fs.readFile(path), { environment = environment, debugName = path })()
    end
    return cache[path]
end
environment._G.IceylandsLoader = { LoadModule = loadModule }

-- Model the game's cached price lookup without connecting to a live client.
local rapPrices = {}
do
    local lib = services.ReplicatedStorage.Library
    local function pet(id)
        return {
            id = id,
            SetType = function(self, value) self.kind = value end,
            SetShiny = function(self, value) self.shiny = value end,
        }
    end
    lib.Items.PetItem = pet
    lib.Items.EggItem = function(id) return { id = id, kind = "Egg" } end
    lib.Balancing = { Constants = { PetTypes = { Normal = 0, Golden = 1, Rainbow = 2 } } }
    lib.Client = { RAPCmds = { Get = function(item)
        local key = item.id .. "/" .. item.kind .. (item.shiny and "/shiny" or "")
        return rapPrices[key]
    end } }
    local env = table.clone(environment)
    env.require = function(module) return module end
    local path = "src/core/Rap.lua"
    local Rap = luau.load(fs.readFile(path), { environment = env, debugName = path })()
    cache[path] = Rap
    for i, finish in ipairs(loadModule("src/core/Presets.lua").Finishes) do
        local key = "Cat/" .. ((i - 1) % 3) .. (i > 3 and "/shiny" or "")
        rapPrices[key] = i * 100
        assert(Rap.reader({ class = "Pet", name = "Cat", finish = finish })() == i * 100)
    end
    assert(Rap.reader({ class = "Pet", name = "Cat", variants = { "Shiny Golden" } })() == 500)
    assert(not Rap.reader({ class = "Pet", name = "Cat", variants = { "Normal", "Shiny" } }))
    assert(not Rap.reader({ class = "Pet", name = "Cat" }))
    assert(not Rap.reader({ class = "Pet", tier = "Huge", finish = "Normal" }))
    assert(not Rap.reader({ class = "Pet", name = "Cat", finish = "Normal", partial = true }))
    local read = Rap.reader({ class = "Egg", name = "Cat" })
    for _, bad in ipairs({ 0, -1, 0/0, math.huge, "1000" }) do
        rapPrices["Cat/Egg"] = bad
        assert(read() == nil)
    end
    rapPrices["Cat/Egg"] = 999
    assert(read() == 999)
    table.clear(rapPrices)
end

local loading = loadModule("src/ui/LoadingScreen.lua")
local screen = roblox.Instance.new("Folder")
gui.Parent = screen
local frames, last, peak = 0, 0, 0
local firstPixel, firstY
function services.RunService.PreRender:Wait()
    local overlay = assert(gui:FindFirstChild("LoadingOverlay"))
    local panel = overlay:FindFirstChild("Intro")
    local progress = panel:FindFirstChild("Track"):FindFirstChild("Progress").Size.X.Scale
    local percent = tonumber(panel:FindFirstChild("Percent").Text:match("%d+"))
    assert(progress >= last and progress <= 1 and math.abs(progress * 100 - percent) <= 1)
    assert(panel:FindFirstChild("Emblem"):FindFirstChild("Snowflake"))
    if overlay.BackgroundTransparency > 0 then
        assert(panel.GroupTransparency > 0.98)
    end
    local particle = assert(overlay:FindFirstChild("SnowPixel"))
    if frames == 0 then
        firstPixel, firstY = particle, particle.Position.Y.Offset
        assert(progress == 0 and panel.GroupTransparency == 1)
    elseif frames == 10 then
        assert(firstPixel == particle and particle.Position.Y.Offset ~= firstY)
        gui.AbsoluteSize = roblox.Vector2.new(320, 480)
    elseif frames == 12 then
        assert(panel:FindFirstChildOfClass("UIScale").Scale < 1)
    end
    frames += 1
    last, peak = progress, math.max(peak, overlay.BackgroundTransparency)
    assert(frames < 60)
    return 1 / 30
end
loading.play(gui, "Default", 1)
assert(frames == 50 and last == 1 and peak > 0.95 and not gui:FindFirstChild("LoadingOverlay"))
services.GuiService.ReducedMotionEnabled = true
loading.play(gui, "Default", 0)
assert(frames == 50 and not gui:FindFirstChild("LoadingOverlay"))
services.GuiService.ReducedMotionEnabled = false
function services.RunService.PreRender:Wait()
    gui.Parent = nil
    return 1 / 30
end
loading.play(gui, "Default", 2)
assert(not gui:FindFirstChild("LoadingOverlay"))
gui.Parent = screen
gui.AbsoluteSize = roblox.Vector2.new(1280, 720)
print("Loading progress, snowfall, resize, reduced motion and early cleanup passed")

local config = loadModule("src/core/Config.lua").new()
local notifications = loadModule("src/core/Notifications.lua").new(gui)
local app = {
    Config = config, State = config:Load("Default"),
    Toasts = notifications,
    Catalog = loadModule("src/core/LiveCatalog.lua"),
    Wallet = { read = function() return 200e6 end },
    SnipingTab = loadModule("src/tabs/Sniping.lua").Mount,
    Destroy = function() end,
}
assert(not app.State.AutoBuy and not app.State.HopEnabled and #app.State.Items == 0)
app.State.Items = { { name = "Exclusive Egg 75", class = "Egg", maxGems = 160000000 } }
local window = loadModule("src/ui/Window.lua").new(gui, app)
app.Window = window
notifications:Configure(app)
loadModule("src/ui/Workspace.lua").mount(app)

local function find(class, text, root)
    for _, object in ipairs((root or gui):GetDescendants()) do
        if object.ClassName == class and (text == nil or object.Text == text) then
            return object
        end
    end
    error("Missing " .. class .. " " .. tostring(text))
end
local function label(text)
    return find("TextLabel", text)
end
local function click(text, row)
    find("TextButton", text, row).Activated.fire()
end
local function typeText(box, text)
    box.Text = text
    local changed = box:GetPropertyChangedSignal("Text")
    if changed.fire then changed.fire() end
end
local function fill(title, value)
    local inspector = gui:FindFirstChild("Inspector", true)
    typeText(find("TextBox", nil, find("TextLabel", title, inspector).Parent), value)
end

local function pick(query, title)
    gui:FindFirstChild("NewWatchItem", true).Activated.fire()
    typeText(assert(gui:FindFirstChild("CatalogSearch", true)), query)
    assert(delayed[#delayed].seconds == 0.12)
    delayed[#delayed].run()
    find("TextLabel", title, gui:FindFirstChild("Inspector", true)).Parent.Activated.fire()
end
local function edit(title)
    label(title).Parent:FindFirstChild("EditItem").Activated.fire()
end

local function checkSnow(view, playing)
    local layer = assert(view.Frame:FindFirstChild("WindowSnow"))
    assert(layer.Visible == playing and layer.ClipsDescendants and not layer.Active)
    assert(layer.ZIndex < view.Content.ZIndex and layer.ZIndex < view.Rail.ZIndex)
    assert(#layer:GetChildren() == 2)
    for _, strip in ipairs(layer:GetChildren()) do
        assert(snowLoops[strip] == (playing and "playing" or "paused"))
        for _, pixel in ipairs(strip:GetChildren()) do
            assert(pixel.Name == "SnowPixel" and pixel.BackgroundTransparency > 0.5 and not pixel.Active)
        end
    end
end
checkSnow(window, true)
services.GuiService.ReducedMotionEnabled = true
signal(input, "ReducedMotionEnabled").fire()
checkSnow(window, false)
services.GuiService.ReducedMotionEnabled = false
signal(input, "ReducedMotionEnabled").fire()
checkSnow(window, true)

-- Verify the same controls at desktop, tablet, landscape and phone sizes.
do
    local oldSize = gui.AbsoluteSize
    for _, size in ipairs({ {1440,900}, {900,650}, {868,580}, {844,390}, {390,844}, {320,568} }) do
        gui.AbsoluteSize = roblox.Vector2.new(size[1],size[2])
        gui:GetPropertyChangedSignal("AbsoluteSize").fire()
        local panel = window.Frame
        assert(panel.BackgroundTransparency == 0 and window.Rail.BackgroundTransparency == 0)
        local header = panel:FindFirstChild("WindowHeader")
        assert(header.BackgroundTransparency == 0)
        -- In the short layout the top of the header fill crosses the scan text.
        for _, child in ipairs(header:GetChildren()) do
            if child:IsA("Frame") and child.Size.X.Scale == 1 and child.BackgroundTransparency == 0 then
                assert(child.BorderSizePixel == 0, "header fills must not draw borders through the status row")
            end
        end
        local cap = window.Rail:FindFirstChild("RailCap")
        assert(cap.BorderSizePixel == 0, "the rail cap must not draw a line through the tab icons")
        assert(window.Tabs.Items.Button.Text == "Watchlist")
        assert(window.Tabs.Items.Icon:IsA("ImageLabel"))
        if window.Wide and window.QuickControls.Visible then
            local quick = window.QuickControls
            assert(quick.Position.Y.Offset >= window.TabArea.Position.Y.Offset + window.TabArea.Size.Y.Offset)
            assert(quick.Position.Y.Offset + quick.Size.Y.Offset <= window.Height + window.Rail.Size.Y.Offset - 113)
        end
        if size[1] == 1440 then
            assert(window.Width == 1160 and window.Height == 790)
            assert(window.Origin == roblox.UDim2.fromOffset(240,100))
        end
        checkSnow(window, true)
        local tableView = panel:FindFirstChild("WatchTable", true)
        assert(tableView.Size.Y.Offset + tableView.Position.Y.Offset == 0)
        local tile = panel:FindFirstChild("Prices_Huge", true)
        assert(tile:FindFirstChild("Peaks").ImageRectSize == roblox.Vector2.new(512, 144))
        if window.InnerWidth < 780 then
            local cost, switch = tile:FindFirstChild("TierPrice"), tile:FindFirstChild("TierSwitch")
            assert(cost.Position.Y.Offset + cost.Size.Y.Offset <= tile.Size.Y.Offset + switch.Position.Y.Offset - 11)
        end
        local status = tableView:FindFirstChild("StatusFilter", true)
        assert(status.Text == "Enabled")
        status.Activated.fire()
        assert(app.ItemFilter == "Enabled" and status.Text == "Enabled")
        status.Activated.fire()
        assert(app.ItemFilter == "Disabled" and status.Text == "Disabled")
        status.Activated.fire()
        assert(app.ItemFilter == "Enabled")
        click("All items", tableView)
        assert(app.ItemFilter == "All")
        local group = panel:FindFirstChild("SortMenu", true)
        panel:FindFirstChild("SortItems", true).Activated.fire()
        assert(group.Visible)
        click("Default", group)
        assert(not group.Visible)

        tile.Activated.fire()
        local sheet = assert(panel:FindFirstChild("EditorSheet", true))
        local outside = panel:FindFirstChild("DismissDrawer", true)
        if window.Width > sheet.Size.X.Offset then
            assert(outside.Position.X.Offset + outside.Size.X.Offset == sheet.Position.X.Offset,
                "dismiss area must end at the left edge of the editor")
            outside.Activated.fire()
        else
            assert(not outside, "a full-width editor has no outside click area")
            click("Cancel", sheet)
        end
        assert(not app.TierDraft and not sheet.Parent)
    end
    gui.AbsoluteSize = oldSize
    gui:GetPropertyChangedSignal("AbsoluteSize").fire()
    click("Sniping")
    local quickHop = window.Frame:FindFirstChild("QuickHopEnabled", true)
    local quickBuy = window.Frame:FindFirstChild("QuickAutoBuy", true)
    quickHop.Activated.fire()
    quickBuy.Activated.fire()
    assert(config.Profiles.Default.AutoBuy and config.Profiles.Default.HopEnabled)
    assert(#config.Profiles.Default.Items == 0, "Quick controls cannot store pending rules")
    local quickSell = window.Frame:FindFirstChild("QuickSellEnabled", true)
    local sellToggle = find("TextButton", "", find("TextLabel", "Auto sell", window.Content).Parent)
    quickSell.Activated.fire()
    assert(app.State.SellEnabled and not app.State.HopEnabled and not app.State.AutoBuy)
    assert(sellToggle:FindFirstChildOfClass("Frame").Position.X.Scale == 1)
    assert(config.Profiles.Default.SellEnabled and not config.Profiles.Default.AutoBuy)
    sellToggle.Activated.fire()
    assert(not app.State.SellEnabled and app.State.HopEnabled and not app.State.AutoBuy)
    quickBuy.Activated.fire()
    quickSell.Activated.fire()
    assert(app.State.SellEnabled and not app.State.HopEnabled and not app.State.AutoBuy)
    assert(quickSell:FindFirstChildOfClass("Frame").Position.X.Scale == 1)
    quickBuy.Activated.fire()
    assert(app.State.AutoBuy and app.State.SellEnabled and not app.State.HopEnabled)
    local combined = config.Profiles.Default
    assert(combined.AutoBuy and combined.SellEnabled and not combined.HopEnabled and combined.ResumeHop)
    local buyToggle = find("TextButton", "", find("TextLabel", "Auto buy", window.Content).Parent)
    buyToggle.Activated.fire()
    assert(not app.State.AutoBuy and app.State.SellEnabled and not app.State.HopEnabled)
    buyToggle.Activated.fire()
    assert(app.State.AutoBuy and app.State.SellEnabled and not app.State.HopEnabled)
    quickSell.Activated.fire()
    assert(app.State.AutoBuy and app.State.HopEnabled and not app.State.SellEnabled)
    for _, title in ipairs({ "Auto hop", "Auto buy" }) do
        local row = find("TextLabel", title, window.Content).Parent
        local button = find("TextButton", "", row)
        assert(button:FindFirstChildOfClass("Frame").Position.X.Scale == 1)
        button.Activated.fire()
    end
    assert(not app.State.AutoBuy and not app.State.HopEnabled)
    assert(config.Profiles.Default.AutoBuy and config.Profiles.Default.HopEnabled, "Sniping changes need Save preset")
    assert(quickBuy:FindFirstChildOfClass("Frame").Position.X.Scale == 0)
    assert(quickHop:FindFirstChildOfClass("Frame").Position.X.Scale == 0)
    click("Settings")
    local function autoExecute()
        click("", label("Auto-execute").Parent)
    end
    label("Unavailable in this client.")
    autoExecute()
    assert(not app.AutoExecute, "an unsupported client must stay off")
    app.QueueRelaunch = function() error("toggling must never schedule a launch") end
    window:SelectTab("Settings")
    label("Only runs when you switch servers. Won't run when you reopen Roblox.")
    autoExecute()
    assert(app.AutoExecute and app.State.AutoExecute == nil)
    window:SelectTab("Settings")
    autoExecute()
    assert(not app.AutoExecute)
    app.QueueRelaunch = nil
    click("", label("Motion").Parent)
    checkSnow(window, false)
    assert(not app.State.Motion and gui:GetAttribute("MotionOff") and notifications:_reducedMotion())
    click("", label("Motion").Parent)
    assert(app.State.Motion and not gui:GetAttribute("MotionOff"))
    checkSnow(window, true)
    window:SetDirty(false)
    click("Watchlist")
end

click("Sniping")
assert(not pcall(label, "Current plaza"))
click("Watchlist")
find("TextButton", "RAP")
label("No RAP")
do
    local thread = latestThread
    local row = label("No RAP").Parent
    click("Review")
    assert(row.Visible)
    rapPrices["Exclusive Egg 75/Egg"] = 165e6
    assert(coroutine.resume(thread))
    assert(not row.Visible and find("TextLabel", "165M", row))
    rapPrices["Exclusive Egg 75/Egg"] = 155e6
    assert(coroutine.resume(thread))
    assert(row.Visible and find("TextLabel", "155M", row))
    click("All items")
    rapPrices["Robot/0"] = 20000001
    rapPrices["Robot/1"] = 18e6
    pick("robot", "Robot")
    local box = find("TextBox", nil, find("TextLabel", "RAP", gui:FindFirstChild("Inspector", true)).Parent)
    assert(box.Text == "" and box.PlaceholderText:find("20000001"))
    fill("Max per item", "20M")
    local shield = assert(gui:FindFirstChild("DrawerShield", true))
    shield.Activated.fire()
    assert(app.ItemDraft and find("TextBox", "20M", gui:FindFirstChild("EditorSheet", true)))
    click("Gold")
    assert(box.PlaceholderText:find("18M") and not app.ItemDraft.rap)
    click("Add item", gui:FindFirstChild("EditorSheet", true))
    label("Price above RAP")
    click("Cancel")
    fill("RAP", "24M")
    click("Add item", gui:FindFirstChild("EditorSheet", true))
    assert(app.State.Items[2].rap == 24e6)
    edit("Robot")
    find("TextBox", "24000000")
    fill("RAP", "")
    click("Normal")
    click("Save changes")
    assert(not app.ItemDraft and not app.State.Items[2].rap)
    local imported = assert(config.Import(assert(config.Export(app.State)), app.State))
    assert(imported.Items[2].maxGems == 20e6 and imported.Items[2].rap == nil)
    gui.AbsoluteSize = roblox.Vector2.new(390, 844)
    gui:GetPropertyChangedSignal("AbsoluteSize").fire()
    assert(window.Compact)
    assert(not label("20000001").Visible)
    rapPrices["Robot/0"] = 22e6
    assert(coroutine.resume(latestThread))
    assert(not label("22M").Visible)
    gui.AbsoluteSize = roblox.Vector2.new(1280, 720)
    gui:GetPropertyChangedSignal("AbsoluteSize").fire()
    table.remove(app.State.Items, 2)
    table.clear(rapPrices)
    window:SelectTab("Items")
end
-- Sell tab: enable switch, a priced row through the shared editor, a RAP
-- adjustment row, per-row toggles, search filtering and removal.
do
    window:SelectTab("Sell")
    assert(not app.State.SellEnabled and #app.State.SellItems == 0)
    assert(label("No sell items yet. Add one to list it automatically."))
    local search = assert(gui:FindFirstChild("SellSearch", true))
    local add = assert(gui:FindFirstChild("NewSellItem", true))
    assert(search.Position.Y.Offset >= add.Parent.Size.Y.Offset)
    assert(search.Position.Y.Offset + search.Size.Y.Offset <= gui:FindFirstChild("SellTable", true).Position.Y.Offset)
    local status = assert(gui:FindFirstChild("SellStatus", true))
    assert(not status.Visible)
    gui:FindFirstChild("SellEnabled", true).Activated.fire()
    assert(app.State.SellEnabled and status.Visible)
    local previous = app.Selling
    app.Selling = loadModule("src/core/Selling.lua").new(app)
    local draw = window.DrawSellStatus
    window.DrawSellStatus = function() error("Status label unavailable") end
    app.Selling:setStatus("Waiting for a free booth")
    assert(status.Text == "Checking sell rules")
    app.Selling:notify("Sell interrupted: test failure")
    assert(not pcall(window.RefreshSelling, window))
    assert(notifications.History[1].title == "Auto sell")
    assert(notifications.History[1].message == "Sell interrupted: test failure")
    delayed[#delayed].run()
    window.DrawSellStatus = draw
    window:RefreshSelling()
    assert(#app.Selling.notices == 0 and status.Text == "Waiting for a free booth")
    assert(status.Position.Y.Offset + status.Size.Y.Offset <= gui:FindFirstChild("SellTable", true).Position.Y.Offset)
    app.Selling = previous
    gui:FindFirstChild("NewSellItem", true).Activated.fire()
    assert(not gui:FindFirstChild("TierGrid", true))
    typeText(assert(gui:FindFirstChild("CatalogSearch", true)), "robot")
    assert(delayed[#delayed].seconds == 0.12)
    delayed[#delayed].run()
    find("TextLabel", "Robot", gui:FindFirstChild("Inspector", true)).Parent.Activated.fire()
    label("Add sell item")
    assert(label("Price per unit").Parent.Visible and not label("RAP adjustment (%)   •   −5 below, +5 above").Parent.Visible)
    click("Live RAP")
    assert(not label("Price per unit").Parent.Visible and label("RAP adjustment (%)   •   −5 below, +5 above").Parent.Visible)
    click("Fixed price")
    window:SelectTab("Sell")
    assert(label("Price per unit").Parent.Visible)
    fill("Price per unit", "22M")
    fill("RAP", "24M")
    click("Add sell item", gui:FindFirstChild("EditorSheet", true))
    label("Price below RAP")
    assert(#app.State.SellItems == 0)
    click("Save anyway")
    assert(#app.State.SellItems == 1 and app.State.SellItems[1].price == 22e6)
    assert(app.State.SellItems[1].name == "Robot" and label("Robot"))
    click("Active (1)")
    assert(label("Robot").Parent.Visible)
    click("Needs price (0)")
    assert(not label("Robot").Parent.Visible and label("All items have a price.").Parent.Visible)
    click("Active (1)")
    label("Robot").Parent:FindFirstChild("EditSellItem").Activated.fire()
    fill("Price per unit", "")
    click("Live RAP")
    fill("RAP adjustment (%)   •   −5 below, +5 above", "-5")
    click("Save changes")
    label("Use live RAP?")
    click("Use live RAP")
    assert(app.State.SellItems[1].price == nil and app.State.SellItems[1].rapPercent == -5)
    gui:FindFirstChild("NewSellItem", true).Activated.fire()
    assert(app.ItemDraft and app.ItemSell)
    window:SelectTab("Items")
    assert(not app.ItemDraft and not app.ItemSell)
    window:SelectTab("Sell")
    -- A row with zero adjustment lists at live RAP and stays toggleable per row.
    app.State.SellItems[2] = { rapPercent = 0, name = "Dog", class = "Pet", finish = "Normal", enabled = false }
    window:SelectTab("Sell")
    assert(label("Pet  •  Normal  •  100% of live RAP"))
    click("Active (2)")
    assert(label("Dog").Parent.Visible and label("Robot").Parent.Visible)
    assert(not app.State.SellItems[2].enabled, "Pricing tabs must never enable paused items")
    for _, button in ipairs(label("Dog").Parent:GetChildren()) do
        if button:IsA("TextButton") and button.Name ~= "EditSellItem" then
            button.Activated.fire()
            break
        end
    end
    assert(app.State.SellItems[2].enabled)
    typeText(assert(gui:FindFirstChild("SellSearch", true)), "dog")
    assert(label("Dog").Parent.Visible and not label("Robot").Parent.Visible)
    typeText(assert(gui:FindFirstChild("SellSearch", true)), "")
    assert(label("Dog").Parent.Visible and label("Robot").Parent.Visible)
    label("Robot").Parent:FindFirstChild("EditSellItem").Activated.fire()
    click("Remove")
    click("Remove item")
    assert(#app.State.SellItems == 1 and app.State.SellItems[1].name == "Dog")
    local imported = assert(config.Import(assert(config.Export(app.State)), app.State))
    assert(imported.SellEnabled and #imported.SellItems == 1 and imported.SellItems[1].name == "Dog")
    click("Copy from Watchlist")
    delayed[#delayed].run()
    assert(#app.State.SellItems == 2 and app.State.SellItems[2].enabled == false)
    local held = label("Exclusive Egg 75").Parent
    assert(app.SellFilter == "Needs price" and held.Visible and not label("Dog").Parent.Visible)
    click("Active (1)")
    assert(label("Dog").Parent.Visible and not held.Visible)
    local query = gui:FindFirstChild("SellSearch", true)
    typeText(query, "dog")
    click("Needs price (1)")
    assert(not label("Dog").Parent.Visible and not held.Visible)
    typeText(query, "")
    assert(held.Visible and not label("Dog").Parent.Visible)
    click("All (2)")
    assert(held.Visible and label("Dog").Parent.Visible)
    click("Needs price (1)")
    held:FindFirstChild("EditSellItem").Activated.fire()
    fill("Price per unit", "180M")
    click("Save changes")
    click("Save anyway")
    assert(app.State.SellItems[2].price == 180e6 and not app.State.SellItems[2].enabled)
    assert(app.SellFilter == "Active" and label("Exclusive Egg 75").Parent.Visible)
    local oldSize = gui.AbsoluteSize
    gui.AbsoluteSize = roblox.Vector2.new(360, 720)
    gui:GetPropertyChangedSignal("AbsoluteSize").fire()
    click("Active\n(2)")
    assert(label("Dog").Parent.Visible and label("Exclusive Egg 75").Parent.Visible)
    gui.AbsoluteSize = oldSize
    gui:GetPropertyChangedSignal("AbsoluteSize").fire()
    window:SelectTab("Sniping")
    click("", label("Repeat cycle").Parent)
    assert(app.State.AutoBuy and app.State.CycleEnabled and not app.State.SellEnabled)
    click("", label("Repeat cycle").Parent)
    assert(not app.State.AutoBuy and not app.State.CycleEnabled)
    window:SelectTab("Budget")
    local balanceToggle = find("TextLabel", "Switch by balance", window.Content).Parent
    local threshold = find("TextBox", nil, label("Sell at or below").Parent)
    typeText(threshold, "250M")
    threshold.FocusLost.fire()
    assert(app.State.SellAt == 250e6 and config.Profiles.Default.SellAt == 250e6)
    click("", balanceToggle)
    assert(app.State.BalanceCycle and app.State.SellEnabled and not app.State.AutoBuy)
    assert(config.Profiles.Default.BalanceCycle and #config.Profiles.Default.SellItems == 0)
    local upper = find("TextBox", nil, label("Buy again at").Parent)
    typeText(upper, "100M")
    upper.FocusLost.fire()
    assert(app.State.BuyAt == 10e9 and upper.Text == "10B")
    delayed[#delayed].run()
    click("", balanceToggle)
    assert(not app.State.BalanceCycle and not app.State.SellEnabled and not config.Profiles.Default.BalanceCycle)
    window:SelectTab("Sell")
    app.State.SellItems, app.State.SellEnabled = {}, false
    window:SelectTab("Items")
    print("Sell tab switch, priced rows, explicit RAP pricing, toggles, search and removal passed")
end
do
    gui:FindFirstChild("NewWatchItem", true).Activated.fire()
    local box = gui:FindFirstChild("CatalogSearch", true)
    local sheet = gui:FindFirstChild("EditorSheet", true)
    assert(sheet.BackgroundTransparency == 0 and sheet.Size.X.Offset == 458)
    click("Egg", sheet)
    assert(not sheet:FindFirstChild("TierGrid", true).Visible)
    assert(find("TextLabel", "Luminous Test Egg", sheet).Parent.Visible)
    click("All", sheet)
    assert(sheet:FindFirstChild("TierGrid", true).Visible)
    typeText(box, "robot")
    local old = delayed[#delayed]
    typeText(box, "test")
    delayed[#delayed].run()
    old.run()
    local current = label("Luminous Test Egg").Parent
    assert(current.Visible)
    typeText(box, "robot")
    delayed[#delayed].run()
    assert(label("Robot").Parent == current)
    typeText(box, "gourd")
    click("Close")
    delayed[#delayed].run()
    assert(not app.ItemDraft)
end
assert(window.Frame.BackgroundTransparency == 0 and window.Frame:FindFirstChild("GemBalance", true).Text == "200M")
pick("robot", "Robot")
fill("Max per item", "21M")
click("Sniping")
click("Watchlist")
assert(not window.Save.Visible)
find("TextBox", "21M")
click("Add item", gui:FindFirstChild("EditorSheet", true))
assert(#app.State.Items == 1)
click("Save anyway")
assert(#app.State.Items == 2 and app.State.Items[2].maxGems == 21000000)
assert(window.Save.Visible)
local robotRow = label("Robot").Parent
assert(find("TextLabel", "21M", robotRow))
assert(find("TextLabel", "No RAP", robotRow))
assert(#notifications.Visible == 0)
assert(notifications.Holder.AnchorPoint == roblox.Vector2.new(1, 1))

do
    local item = app.State.Items[2]
    item.finish, item.variants = nil, { "Golden" }
    window:SetDirty(false)
    edit("Robot")
    click("Rainbow")
    click("Golden")
    assert(table.concat(app.ItemDraft.variants) == "Rainbow")
    click("Close")
    assert(table.concat(item.variants) == "Golden" and not window.Dirty)

    edit("Robot")
    gui.AbsoluteSize = roblox.Vector2.new(390, 844)
    gui:GetPropertyChangedSignal("AbsoluteSize").fire()
    assert(window.Compact and window.Width <= 390)
    local available = window.Width - 36 - 9
    for _, name in ipairs(loadModule("src/core/Presets.lua").Finishes) do
        local chip = find("TextButton", name)
        local left = chip.Position.X.Scale * available + chip.Position.X.Offset
        local width = chip.Size.X.Scale * available + chip.Size.X.Offset
        assert(left >= 0 and left + width <= available and width >= 100)
        assert(chip.Position.Y.Offset + chip.Size.Y.Offset <= chip.Parent.Size.Y.Offset)
    end
    click("Shiny Rainbow")
    assert(#app.ItemDraft.variants == 2)
    click("Close")
    gui.AbsoluteSize = roblox.Vector2.new(1280, 720)
    gui:GetPropertyChangedSignal("AbsoluteSize").fire()

    item.variants, item.finish, item.rap, item.partial = nil, "Golden", 17000, true
    local original = assert(config.Export(app.State))
    app.State = assert(config.Import(original, app.State))
    window:SelectTab("Items")
    edit("Robot")
    fill("Max per item", "25M")
    click("Save changes")
    click("Save anyway")
    local saved = assert(config.Import(assert(config.Export(app.State)), app.State)).Items[2]
    assert(saved.maxGems == 25e6 and saved.rap == 17000 and saved.partial and saved.finish == "Golden")
    assert(saved.class == item.class and saved.name == item.name and saved.enabled == item.enabled)
    app.State.Items[2] = { name = item.name, class = item.class, maxGems = 21e6, enabled = true }
    window:SelectTab("Items")
end
print("Cancel isolation, price-only edits and narrow finish controls passed")

-- Opening and closing the drawer rebuilds the list. Preserve the user's place
-- through both rebuilds, including a scroll made while the editor is open.
do
    local items, sales = app.State.Items, app.State.SellItems
    app.State.Items, app.State.SellItems = {}, {}
    for i = 1, 21 do
        local name = "Scroll test " .. i
        app.State.Items[i] = { class = "Egg", name = name, maxGems = 100, rap = 200, enabled = true }
        app.State.SellItems[i] = { class = "Egg", name = name, price = 300, rap = 200, enabled = false }
    end
    for _, sell in ipairs({ true, false }) do
        window:SelectTab(sell and "Sell" or "Items")
        local searchName = sell and "SellSearch" or "Search"
        local listName = sell and "SellRows" or "WatchRows"
        local function list() return gui:FindFirstChild(listName, true) end
        local function query() return gui:FindFirstChild(searchName, true) end
        local function open()
            local button = sell and "EditSellItem" or "EditItem"
            label("Scroll test 14").Parent:FindFirstChild(button).Activated.fire()
        end
        assert(list().CanvasPosition.Y == 0)
        if sell then click("Active (21)") else click("Enabled", gui:FindFirstChild("WatchTable", true)) end
        typeText(query(), "scroll test")
        list().CanvasPosition = roblox.Vector2.new(0, 770)
        open()
        assert(list().CanvasPosition.Y == 770)
        list().CanvasPosition = roblox.Vector2.new(0, 825)
        fill(sell and "Price per unit" or "Max per item", sell and "350" or "150")
        click("Save changes")
        assert(not app.ItemDraft and list().CanvasPosition.Y == 825 and query().Text == "scroll test")
        if sell then
            assert(app.SellFilter == "Active" and app.State.SellItems[14].price == 350)
        else
            assert(app.ItemFilter == "Enabled" and app.State.Items[14].maxGems == 150)
        end
        open()
        click("Close")
        assert(list().CanvasPosition.Y == 825)
        typeText(query(), "test 14")
        assert(list().CanvasPosition.Y == 0)
        typeText(query(), "")
        list().CanvasPosition = roblox.Vector2.new(0, 350)
        if sell then click("All (21)") else click("All items", gui:FindFirstChild("WatchTable", true)) end
        assert(list().CanvasPosition.Y == 0)
    end
    app.State.Items, app.State.SellItems = items, sales
    window:SelectTab("Items")
end
edit("Robot")
fill("Max per item", "0")
click("Save changes")
assert(app.State.Items[2].maxGems == 21000000)
assert(delayed[#delayed].seconds == 6)
delayed[#delayed].run()
click("Close")
pick("gourd", "Gourd Piggy")
fill("Max per item", "10k")
fill("RAP", "15k")
click("Add item", gui:FindFirstChild("EditorSheet", true))
edit("Gourd Piggy")
click("Remove")
assert(#app.State.Items == 3)
click("Remove item")
assert(#app.State.Items == 2)
typeText(find("TextBox"), "missing")
assert(label("No matching items.").Parent.Visible)
click("Sniping")
-- Scan now still reports a missing scanner.
assert(#notifications.Visible == 0)
click("Scan now")
assert(#notifications.Visible == 1)
find("TextLabel", "Scanner unavailable", notifications.Visible[1])
local first = delayed[#delayed]
assert(not pcall(find, "TextButton", "Hop now"))
click("Scan now")
assert(#notifications.Visible == 2)
find("TextLabel", "Scanner unavailable", notifications.Visible[2])
first.run()
assert(#notifications.Visible == 1)
delayed[#delayed].run()
assert(#notifications.Visible == 0)
click("Scan now")
do
    local notice = notifications.Visible[1]
    local panel = notice:FindFirstChild("ToastCard")
    assert(panel.BackgroundTransparency == 0 and not panel:FindFirstChildWhichIsA("GuiButton", true))
    assert(panel:FindFirstChild("Countdown", true) and panel:FindFirstChild("BellIcon", true))
    delayed[#delayed].run()
end
assert(#notifications.Visible == 0)
click("Settings")
do
    local assets = loadModule("src/shared/Assets.lua")
    local original, reads = assets.Get, 0
    assets.Get = function(key)
        if key ~= "AlertPing 19" then return original(key) end
        reads += 1
        return "rbxassetid://8844"
    end
    local picker = assert(gui:FindFirstChild("ToneDropdown", true))
    local arrow = assert(picker:FindFirstChild("Chevron"))
    assert(picker.Text == "Ping 17" and arrow.Rotation == 0)
    picker.Activated.fire()
    assert(arrow.Rotation == 180)
    click("Ping 19")
    assert(picker.Text == "Ping 19" and arrow.Rotation == 0)
    assert(app.State.AlertTone == "Ping 19" and app.Config.Profiles[app.Config.Active].AlertTone == "Ping 19")
    assert(not pcall(label, "Alert history"))
    local alerts = #notifications.History
    assert(not app.State.ToastSounds and plays == 0)
    click("Play sound")
    assert(not app.State.ToastSounds and plays == 1 and #notifications.History == alerts)
    local tone = assert(notifications.Holder:FindFirstChild("AlertTone"))
    click("Play sound")
    assert(plays == 2 and notifications.Sound == tone and #notifications.Visible == 0)
    assert(reads == 1 and tone.SoundId == "rbxassetid://8844")
    assets.Get = original
end
click("", label("Alert sounds").Parent)
click("Sniping")
assert(app.State.ToastSounds)
app.State.ToastDuration = 12
click("Scan now")
assert(plays == 3 and notifications.Sound == notifications.Holder:FindFirstChild("AlertTone"))
assert(delayed[#delayed].seconds == 12)
delayed[#delayed].run()
app.State.ToastDuration = 6
-- Select an existing rule by finish without creating a second price.
table.insert(app.State.Items, { name = "Robot", finish = "Rainbow", class = "Pet", maxGems = 7e6 })
assert(not label("Include watchlist").Parent.Visible)
click("Single Item")
assert(app.State.IncludeWatchlist and label("Include watchlist").Parent.Visible)
click("", label("Include watchlist").Parent)
assert(app.State.IncludeWatchlist == false)
local savedSelection = assert(config.Import(assert(config.Export(app.State)), app.State))
assert(savedSelection.IncludeWatchlist == false)
click("", label("Include watchlist").Parent)
assert(app.State.IncludeWatchlist and not app.State.Single)
do
    click("Select item")
    label("Pet  /  Rainbow").Parent.Activated.fire()
    assert(app.State.Single == app.State.Items[3])
    assert(app.State.Single.finish == "Rainbow" and app.State.Single.maxGems == 7e6)
    label("Max 7M gems")
    assert(not pcall(label, "Max per item") and not pcall(find, "TextButton", "Set target"))
    local updated = table.clone(app.State.Items[3])
    updated.maxGems = 8e6
    app.State.Items[3] = updated
    window:RulesChanged()
    assert(app.State.Single == updated)
    window:SelectTab("Sniping")
    label("Max 8M gems")
    table.remove(app.State.Items)
    window:RulesChanged()
    assert(not app.State.Single)
    window:SelectTab("Sniping")
end
-- Names can collide. Only exact, enabled watchlist rules may be chosen.
do
    app.PickerQuery = "Robot"
    local saved = app.State.Items
    app.State.Items = {
        { name = "Shared Identifier", class = "Pet", finish = "Shiny Golden", maxGems = 20300000 },
        { name = "Shared Identifier", class = "Egg", maxGems = 50e6 },
        { name = "Disabled egg", class = "Egg", enabled = false, maxGems = 10 },
        { name = "Partial egg", class = "Egg", partial = true, maxGems = 10 },
    }
    for i = 1, 15 do
        table.insert(app.State.Items, { name = "Extra egg " .. i, class = "Egg", maxGems = 5 })
    end
    click("Select item")
    local dialog = assert(gui:FindFirstChild("SingleItemPicker", true))
    assert(not pcall(label, "Disabled egg") and not pcall(label, "Partial egg"))
    click("Next", dialog)
    find("TextLabel", "Extra egg 15", dialog)
    click("Previous", dialog)
    local box = dialog:FindFirstChild("WatchlistSearch", true)
    typeText(box, "Matching Name")
    local pet = find("TextLabel", "Pet  /  Shiny Golden  /  Shared Identifier", dialog).Parent
    find("TextLabel", "Matching Name", pet)
    pet.Activated.fire()
    local target = app.State.Single
    assert(target == app.State.Items[1] and target.maxGems == 20.3e6)
    click("Change")
    click("Cancel")
    assert(app.State.Single == target)
    click("Change")
    dialog = gui:FindFirstChild("SingleItemPicker", true)
    typeText(dialog:FindFirstChild("WatchlistSearch", true), "Shared Identifier")
    local egg = find("TextLabel", "Egg  /  Shared Identifier", dialog).Parent
    find("TextLabel", "Matching Name", egg)
    egg.Activated.fire()
    assert(app.State.Single == app.State.Items[2] and app.State.Single.maxGems == 50e6)
    assert(app.PickerQuery == "Robot")
    app.PickerQuery = nil
    click("", find("TextLabel", "Auto hop", window.Content).Parent)
    assert(app.State.HopEnabled)
    app.State.Items[2].enabled = false
    window:RulesChanged()
    assert(not app.State.Single and not app.State.HopEnabled)
    app.State.Items = {}
    window:SelectTab("Sniping")
    assert(find("TextButton", "Open watchlist").Visible and not find("TextButton", "Select item").Visible)
    app.State.Items = saved
    window:SelectTab("Sniping")
end
-- A saved tier rule is a complete target, including its specific finish.
do
    local function toggle()
        local button = find("TextButton", "", find("TextLabel", "Auto hop", window.Content).Parent)
        button.Activated.fire()
        local knob = button:FindFirstChildOfClass("Frame")
        assert(knob.Position.X.Scale == (app.State.HopEnabled and 1 or 0))
    end
    local expectedIcons = {
        ["All Huges"] = "17846631169",
        ["All Titanics"] = "15200206892",
        ["All Gargantuan"] = "107212846292795",
        ["All 85% Exclusives"] = "17846631605",
        ["All 90% Exclusives"] = "17846631442",
        ["All 95% Exclusives"] = "17846631307",
    }
    local function checkIcon(parent, name)
        local tile = find("TextLabel", name, parent).Parent
        local image = assert(tile:FindFirstChild("CatalogImage", true), name)
        assert(image.Image == "rbxassetid://" .. expectedIcons[name], name)
    end
    toggle()
    assert(not app.State.HopEnabled)
    find("TextLabel", "Choose an enabled watchlist rule first.", find("TextLabel", "Auto hop", window.Content).Parent)
    local saved = app.State.Items
    app.State.Items = {}
    for _, tier in ipairs({ "Huge", "Titanic", "Gargantuan", "Exclusive 85", "Exclusive 90", "Exclusive 95" }) do
        table.insert(app.State.Items, { tier = tier, class = "Pet", finish = tier == "Huge" and "Shiny Rainbow" or nil, maxGems = 5e6 })
    end
    click("Select item")
    local dialog = assert(gui:FindFirstChild("SingleItemPicker", true))
    for name in pairs(expectedIcons) do checkIcon(dialog, name) end
    typeText(dialog:FindFirstChild("WatchlistSearch", true), "Shiny Rainbow")
    assert(not pcall(label, "All Titanics"))
    label("All Huges").Parent.Activated.fire()
    checkIcon(window.Content, "All Huges")
    assert(app.State.Single == app.State.Items[1] and app.State.Single.finish == "Shiny Rainbow")
    toggle()
    assert(app.State.HopEnabled)
    click("Change")
    label("All 95% Exclusives").Parent.Activated.fire()
    assert(app.State.Single == app.State.Items[6] and not app.State.Single.finish and app.State.HopEnabled)
    click("Item List")
    assert(app.State.HopEnabled)
    click("Single Item")
    click("Clear")
    assert(not app.State.HopEnabled and not app.State.Single)
    app.State.Items = saved
    click("Item List")
    toggle()
    assert(app.State.HopEnabled)
    click("Single Item")
    assert(not app.State.HopEnabled)
    click("Item List")
    assert(not app.State.HopEnabled)
end
-- Buy mode toggle switches between automatic purchases and found-only toasts.
assert(app.State.AutoBuy == false)
click("", find("TextLabel", "Auto buy", window.Content).Parent)
assert(app.State.AutoBuy)
click("", find("TextLabel", "Auto hop", window.Content).Parent)
assert(app.State.HopEnabled and label("Hop delay (s)").Parent.Parent.Visible)
assert(window.Frame.Visible and not app.Minimized, "Enabling Auto hop must leave the editor open")
assert(not pcall(label, "Idle time (s)"))
local delayBox = find("TextBox", nil, label("Hop delay (s)").Parent)
for _, value in ipairs({ "7,5", "7", "0", "7.1", "60.5", "invalid" }) do
    typeText(delayBox, value)
    delayBox.FocusLost.fire()
    local expected = if value == "7,5" then 7.5 else 7
    assert(app.State.HopDelay == expected and delayBox.Text == tostring(expected))
end
click("", find("TextLabel", "Auto hop", window.Content).Parent)
assert(not app.State.HopEnabled and label("Hop delay (s)").Parent.Parent.Visible)
window.Save.Activated.fire()
assert(config.Profiles.Default.AutoBuy and not config.Profiles.Default.HopEnabled)
click("Watchlist")
local egg = label("Exclusive Egg 75").Parent
local function switch(row)
    for _, button in ipairs(row:GetChildren()) do
        if button:IsA("TextButton") and button.Name ~= "EditItem" then
            button.Activated.fire()
            return
        end
    end
    error("Missing switch")
end
switch(egg)
assert(app.State.Items[1].enabled == false)
do
    local robot = find("TextLabel", "Robot", gui:FindFirstChild("WatchRows", true)).Parent
    local header = gui:FindFirstChild("StatusColumn", true)
    local status = gui:FindFirstChild("StatusFilter", true)
    local menu = gui:FindFirstChild("SortMenu", true)
    local search = find("TextBox")
    typeText(search, "")
    click("Max / item")
    assert(egg.LayoutOrder == 2 and header.Text == "Active")
    header.Activated.fire()
    assert(header.Text == "Disabled" and status.Text == "Disabled")
    assert(egg.Visible and not robot.Visible and find("TextLabel", "1", status))
    typeText(search, "egg")
    header.Activated.fire()
    assert(header.Text == "Active" and status.Text == "Enabled")
    assert(not egg.Visible and label("No matching items.").Parent.Visible)
    assert(search.Text == "egg" and app.ItemSort == "Price" and egg.LayoutOrder == 2)
    assert(not app.State.Items[1].enabled and app.State.Items[2].enabled)
    gui:FindFirstChild("SortItems", true).Activated.fire()
    click("Disabled", menu)
    assert(egg.Visible and status.Text == "Disabled" and not menu.Visible)
    status.Activated.fire()
    assert(not egg.Visible and header.Text == "Active")
    status.Activated.fire()
    assert(egg.Visible and header.Text == "Disabled")
    switch(egg)
    assert(app.State.Items[1].enabled and not egg.Visible and find("TextLabel", "0", status))
    click("All items")
    assert(egg.Visible and not robot.Visible and header.Text == "Active" and status.Text == "Enabled")
    assert(find("TextLabel", "2", status))
    typeText(search, "")
    assert(robot.Visible)
    click("Item")
    assert(egg.LayoutOrder == 1)
end
click("Presets")
app.Scanner = loadModule("src/core/Scanner.lua").new()
app.Scanner:setState(app.State)
app.Selling = loadModule("src/core/Selling.lua").new(app)
app.Selling:setState(app.State)
config.Profiles.Default.SellEnabled = true
config.Profiles.Default.Reserve = 100000000
click("...")
click("Reload")
click("Discard edits")
assert(app.Scanner.state == app.State and not app.State.AutoBuy and app.State.Reserve == 100000000)
assert(app.Selling.state == app.State and not app.State.SellEnabled)
click("Import")
fill("JSON", [[{"Name":"Default","Items":[],"Settings":{"AutoBuy":true,"HopEnabled":true,"Reserve":50000000}}]])
click("Review")
label("Default (2)  /  0 buy  /  0 sell  /  Session limit: None")
assert(config.Active == "Default")
click("Import")
assert(config.Active == "Default" and config.Profiles.Default.Reserve == 100000000)
assert(app.State.Reserve == 100000000 and config.Profiles["Default (2)"].Reserve == 50000000)
click("Load")
assert(config.Active == "Default (2)")
assert(app.Scanner.state == app.State and not app.State.AutoBuy and not app.State.HopEnabled)
assert(app.Scanner.state.Reserve == 50000000)
click("Export")
local exported = find("TextBox").Text
local preview = assert(config:PreviewPreset(exported, app.State))
assert(preview.name == "Default (2) (2)" and preview.state.Reserve == 50e6)
click("Cancel")
app.Scanner.lastWarning = "Balance unavailable. Spending paused."
click("Budget")
label("Balance unavailable. Spending paused.")
click("New session")
click("Confirm reset")
assert(app.Scanner.sessionSpend == 0 and not app.Scanner.lastWarning)
click("Sniping")
click("", find("TextLabel", "Auto hop", window.Content).Parent)
assert(not app.State.HopEnabled and label("Hop delay (s)").Parent.Parent.Visible)
assert(not window.Dirty, "Rejected toggle must not dirty the loaded preset")
-- A partial-only list becomes unusable when switching to Auto buy.
app.State.Items = { { name = "Egg", partial = true, maxGems = 10 } }
window:SelectTab("Sniping")
click("", find("TextLabel", "Auto hop", window.Content).Parent)
assert(app.State.HopEnabled)
click("", find("TextLabel", "Auto buy", window.Content).Parent)
assert(not app.State.HopEnabled)
click("", find("TextLabel", "Auto hop", window.Content).Parent)
assert(not app.State.HopEnabled)
click("", find("TextLabel", "Auto buy", window.Content).Parent)
assert(not app.State.HopEnabled)
click("", find("TextLabel", "Auto hop", window.Content).Parent)
assert(app.State.HopEnabled)
click("Watchlist")
edit("Egg")
click("Remove")
click("Remove item")
assert(#app.State.Items == 0 and not app.State.HopEnabled)
for _, timer in ipairs(delayed) do timer.run() end

click("Watchlist")
local generation = app.Scanner.generation
pick("titan", "All Titanics")
fill("RAP", "6M")
click("Multiple")
click("Golden")
click("Shiny Rainbow")
assert(#app.ItemDraft.variants == 3)
click("Any")
assert(not app.ItemDraft.finish and not app.ItemDraft.variants and not app.ItemDraft.rap)
local function finishSelected(name)
    return find("TextButton", name).BackgroundColor3 == loadModule("src/shared/Theme.lua").Colors.AccentSoft
end
assert(finishSelected("Any"))
for _, name in ipairs(loadModule("src/core/Presets.lua").Finishes) do
    assert(not finishSelected(name))
end
click("Shiny Golden")
assert(not finishSelected("Any") and finishSelected("Shiny Golden"))
assert(table.concat(app.ItemDraft.variants) == "Shiny Golden")
click("Any")
fill("Max per item", "5M")
click("Add item", gui:FindFirstChild("EditorSheet", true))
click("Save anyway")
assert(app.Scanner.generation > generation)
assert(app.State.Items[1].tier == "Titanic" and app.State.Items[1].name == nil)
gui:FindFirstChild("SortItems", true).Activated.fire()
click("Show tier rules")
label("Any")
local savedTier = assert(config.Import(assert(config.Export(app.State)), app.State)).Items[1]
assert(savedTier.tier == "Titanic" and not savedTier.finish and not savedTier.variants)
find("TextLabel", "All Titanics", gui:FindFirstChild("WatchRows", true)).Parent:FindFirstChild("EditItem").Activated.fire()
assert(not label("Shiny").Parent.Visible)
click("Gold")
assert(app.ItemDraft.finish == "Golden")
click("Close")
assert(not app.State.Items[1].finish)
-- Selecting a tier links the actual row.
click("Sniping")
click("Single Item")
click("Select item")
label("Max 5M gems")
label("All Titanics").Parent.Activated.fire()
assert(app.State.Single == app.State.Items[1])
assert(app.State.Single.tier == "Titanic" and app.State.Single.maxGems == 5e6)
assert(not app.State.Single.finish and not app.State.Single.variants)
click("Item List")
click("", find("TextLabel", "Auto hop", window.Content).Parent)
assert(app.State.HopEnabled)
do
    local stop = find("TextButton", "Stop auto hop")
    assert(not stop.Visible and stop.Parent == gui)
    local icon = assert(gui:FindFirstChild("MinimizedIcon"))
    local ring = assert(stop:FindFirstChildOfClass("UIStroke"))
    assert(stop.BackgroundColor3 == icon.BackgroundColor3 and stop.BackgroundTransparency > 0)
    assert(stop.BackgroundTransparency < icon.BackgroundTransparency, "Keep the label legible on bright scenes")
    assert(stop:FindFirstChildOfClass("UICorner").CornerRadius.Scale == 0.5)
    assert(ring.ApplyStrokeMode == roblox.Enum.ApplyStrokeMode.Border)
    assert(ring.Color == icon:FindFirstChildOfClass("UIStroke").Color)
    assert(stop.Size.X.Offset == 150 and stop.Size.Y.Offset == 44)
    local before = app.Scanner.generation
    local autoBuy, spent, reserve = app.State.AutoBuy, app.Scanner.sessionSpend, app.State.Reserve
    app.Scanner.pendingHop, app.Scanner.idleSince = 123, 116
    window:SetDirty(false)
    window:Toggle()
    assert(app.Minimized and stop.Parent == gui and stop.Visible and stop.Position.X.Scale == 0.5)
    window:SetLowDetail(true, true)
    assert(window.Restore.Visible and stop.Visible and window.Backdrop.Visible)
    local status = window.ScanStatus
    assert(status.Visible and status.Position.Y.Offset >= stop.Position.Y.Offset + stop.Size.Y.Offset)
    app.Scanner.session.warning = "Legacy spending history. Check your balance and start a new session."
    window:ShowCoverage(nil)
    assert(status.Text == "Paused  •  Check Budget")
    find("TextLabel", "Paused", window.Frame:FindFirstChild("WindowHeader"))
    app.Scanner.session.warning = nil
    window:ShowCoverage(nil)
    assert(status.Text == "Waiting for booths...")
    assert(window.Restore.Position.Y.Offset >= status.Position.Y.Offset + status.Size.Y.Offset)
    window:ShowCoverage({ ready = 0, readable = 3, total = 3, complete = false, offers = 19, hopIn = 10, reason = "Row loading" })
    assert(status.Text == "3/3 read  •  19 offers  •  10s")
    window:ShowCoverage({ ready = 0, total = 3, unreadable = true, reason = "Panel missing", offers = 0 })
    assert(status.Text == "0/3 read  •  Panel missing")
    window:ShowCoverage({ ready = 0, total = 0, complete = false, offers = 0, hopIn = 0 })
    assert(status.Text == "No booths  •  Finding server")
    window:ShowCoverage({ ready = 0, total = 0, missingFolder = true, hopIn = 22 })
    assert(status.Text == "Loading  •  22s")
    window:ShowCoverage({ ready = 14, total = 15, offers = 230, hopIn = 0 })
    assert(status.Text == "Finding server")
    window:ShowCoverage({ ready = 4, total = 4, complete = true, offers = 21 })
    assert(status.Text == "4/4 booths  •  21 offers")
    stop.Activated.fire()
    assert(app.Minimized and not stop.Visible and not status.Visible and not app.State.HopEnabled and not window.Dirty)
    assert(not app.Scanner.pendingHop and not app.Scanner.idleSince and app.Scanner.generation > before)
    assert(app.State.AutoBuy == autoBuy and app.Scanner.sessionSpend == spent and app.State.Reserve == reserve)
    local after = app.Scanner.generation
    stop.Activated.fire()
    assert(app.Scanner.generation == after, "Repeated taps must leave the scanner alone")
    assert(window.Restore.Visible and app.LowDetail)
    window:SetLowDetail(false, true)
    window:Toggle()
    assert(label("Hop delay (s)").Parent.Parent.Visible and not app.State.HopEnabled)
    click("", find("TextLabel", "Auto hop", window.Content).Parent)
    assert(app.State.HopEnabled and not stop.Visible and not app.Minimized)
end
app.Scanner.pendingHop = 123
click("Watchlist")
switch(find("TextLabel", "All Titanics", gui:FindFirstChild("WatchRows", true)).Parent)
assert(not app.State.HopEnabled and not app.Scanner.pendingHop)
assert(not find("TextButton", "Stop auto hop").Visible)
click("Sniping")
click("", find("TextLabel", "Auto hop", window.Content).Parent)
assert(not app.State.HopEnabled)
click("Watchlist")
switch(find("TextLabel", "All Titanics", gui:FindFirstChild("WatchRows", true)).Parent)
assert(not app.State.HopEnabled)
for _, timer in ipairs(delayed) do timer.run() end
find("TextLabel", "All Titanics", gui:FindFirstChild("WatchRows", true)).Parent:FindFirstChild("EditItem").Activated.fire()
click("Normal")
click("Save changes")
click("Save anyway")
assert(app.State.Items[1].finish == "Normal" and not app.State.Single)
find("TextLabel", "All Titanics", gui:FindFirstChild("WatchRows", true)).Parent:FindFirstChild("EditItem").Activated.fire()
click("Add another finish")
assert(not app.ItemIndex and app.ItemDraft.finish == "Golden" and not app.ItemDraft.maxGems)
click("Normal")
label("This item and finish are already listed.")
click("Gold")
click("", label("Shiny").Parent)
fill("Max per item", "20M")
fill("RAP", "30M")
click("Add item", gui:FindFirstChild("EditorSheet", true))
assert(app.State.Items[2].finish == "Shiny Golden" and app.State.Items[1].finish == "Normal")
pick("test", "Luminous Test Egg")
assert(app.ItemDraft.name == "Test Egg Alpha" and app.ItemDraft.class == "Egg" and not app.ItemDraft.finish)
fill("Max per item", "160M")
click("Add item", gui:FindFirstChild("EditorSheet", true))
click("Save anyway")
local alphaRow = label("Luminous Test Egg").Parent
find("TextLabel", "160M", alphaRow)
assert(find("ImageLabel", nil, alphaRow))
assert(#notifications.Visible == 0)
window:Toggle()
assert(not window.Frame.Visible and notifications.Holder.Visible)
window:Toggle()
assert(window.Frame.Visible)
print("Item list, search, editor, navigation, alerts, plaza preferences and preset save passed")

-- Drag tests supply screen geometry explicitly because Lune has no UI renderer.
local mouse = roblox.Enum.UserInputType.MouseButton1
local movement = roblox.Enum.UserInputType.MouseMovement
local touch = roblox.Enum.UserInputType.Touch
local controls = services.UserInputService
local icon = gui:FindFirstChild("MinimizedIcon")
local function pointer(kind, x, y)
    return { UserInputType = kind, Position = roblox.Vector2.new(x, y) }
end
local function press(kind)
    local x, y = icon.Position.X.Offset, icon.Position.Y.Offset
    local diameter = icon.Size.X.Offset * icon:FindFirstChildOfClass("UIScale").Scale
    icon.AbsoluteSize = roblox.Vector2.new(diameter, diameter)
    icon.AbsolutePosition = roblox.Vector2.new(x, y) - icon.AbsoluteSize / 2
    local contact = pointer(kind, x, y)
    icon.InputBegan.fire(contact)
    return contact
end
local function release(contact)
    controls.InputEnded.fire(contact)
end

local header = window.Frame:FindFirstChild("WindowHeader")
header.InputBegan.fire(pointer(mouse, 500, 140))
controls.InputChanged.fire(pointer(movement, 600, 160))
release(pointer(mouse, 600, 160))
local resting = window.Frame.Position
assert(resting == roblox.UDim2.fromOffset(690, 378))

click("—")
assert(icon.Visible and not window.Frame.Visible)
local oldPosition = icon.Position
local finger = press(touch)
local other = pointer(touch, 950, 300)
controls.InputChanged.fire(other)
release(other)
assert(icon.Position == oldPosition and icon.Visible and pixels == 0)
finger.Position = roblox.Vector2.new(1500, -50)
controls.InputChanged.fire(finger)
release(finger)
assert(pixels == 2 and not gui:FindFirstChild("SnowPixel"))
assert(icon.Visible and icon.Position == roblox.UDim2.fromOffset(1238, 42))
local moved = icon.Position
press(mouse)
controls.InputChanged.fire(pointer(movement, 700, 200))
controls.InputChanged.fire(pointer(movement, 1238, 42))
release(pointer(mouse, 1238, 42))
assert(icon.Visible and icon.Position == moved and pixels == 4)
clock = 1
press(mouse)
controls.WindowFocusReleased.fire()
release(pointer(mouse, 1238, 42))
assert(icon.Visible)

local tap = press(touch)
tap.Position += roblox.Vector2.new(3, 1)
release(tap)
assert(window.Frame.Visible and not icon.Visible and window.Frame.Position == resting)
window:Toggle()
checkSnow(window, false)
assert(icon.Position == moved)
gui.AbsoluteSize = roblox.Vector2.new(480, 320)
gui:GetPropertyChangedSignal("AbsoluteSize").fire()
assert(icon.Position == roblox.UDim2.fromOffset(438, 42))
release(press(mouse))
assert(window.Frame.Visible and not icon.Visible)
assert(window.Frame.Position.Y.Offset == 160)
checkSnow(window, true)

pauseMotion = true
window:Toggle()
pending.value.Value = 0.5
pending.value:GetPropertyChangedSignal("Value").fire()
assert(window.Frame.Visible and window.Frame.Position.X.Offset > 300)
window:Toggle()
pending.finish()
assert(window.Frame.Visible and not icon.Visible)
services.GuiService.ReducedMotionEnabled = true
window:Toggle()
assert(icon.Visible and not window.Frame.Visible)
press(mouse)
controls.InputChanged.fire(pointer(movement, 250, 160))
release(pointer(mouse, 250, 160))
assert(icon.Visible and pixels == 4)
do
    local scale = icon:FindFirstChildOfClass("UIScale")
    local function resize(width, height, expected)
        gui.AbsoluteSize = roblox.Vector2.new(width, height)
        gui:GetPropertyChangedSignal("AbsoluteSize").fire()
        assert(math.abs(icon.Size.X.Offset * scale.Scale - expected) < 0.01)
    end
    resize(1920, 1080, 64)
    resize(3440, 1080, 64)
    resize(2560, 1440, 96)
    resize(3840, 2160, 144)
    assert(icon.Visible and window.Frame.Size == roblox.UDim2.fromOffset(1160, 790))
    local contact = press(touch)
    contact.Position = roblox.Vector2.new(5000, -100)
    controls.InputChanged.fire(contact)
    release(contact)
    assert(icon.Position == roblox.UDim2.fromOffset(3758, 82))
    assert(pixels == 4, "large launchers still respect reduced motion")
    -- The outer part of the enlarged circle must accept taps too.
    icon.AbsolutePosition = roblox.Vector2.new(3758, 82) - icon.AbsoluteSize / 2
    local edge = pointer(mouse, 3818, 82)
    icon.InputBegan.fire(edge)
    release(edge)
    assert(window.Frame.Visible and not icon.Visible)
    services.GuiService.ReducedMotionEnabled = false
    pauseMotion = false
    window:Toggle()
    assert(icon.Visible and scale.Scale == 2.25)
    icon.MouseEnter.fire()
    assert(math.abs(scale.Scale - 2.25 * 1.05) < 0.001)
    icon.MouseLeave.fire()
    resize(7680, 4320, 144)
    resize(390, 844, 64)
end
do
    window:SetLowDetail(true, true)
    assert(window.Backdrop.Visible and icon.Visible)
    checkSnow(window, false)
    local function dragTo(x)
        local contact = press(touch)
        contact.Position = roblox.Vector2.new(x, 400)
        controls.InputChanged.fire(contact)
        release(contact)
    end
    local before = pixels
    dragTo(90)
    assert(pixels == before + 2, "low detail must keep the launcher trail")
    app.State.Motion = false
    window:Refresh()
    dragTo(250)
    assert(pixels == before + 2, "Motion off must stop the launcher trail")
    window:Toggle()
    checkSnow(window, false)
    app.State.Motion = true
    window:Refresh()
    checkSnow(window, true)
    window:SetLowDetail(false, true)
    checkSnow(window, true)
    window:Toggle()
end
print("Dragging, snow cleanup, bounds, tap, focus loss, reversal and reduced motion passed")

-- Exercise startup with a simulated transfer, without any live services.
do
    pauseMotion = false
    services.GuiService.ReducedMotionEnabled = false
    local container = roblox.Instance.new("Folder")
    local env = table.clone(environment)
    local startup = {
        CoreGui = container,
        RunService = { IsStudio = function() return false end },
        Players = { PlayerRemoving = signal(container, "leaving") },
    }
    env.game = { GetService = function(_, name) return startup[name] or assert(services[name]) end }
    local resumed, active, showedIntro
    local starts = 0
    local function noop() end
    local mocks = {
        ["src/core/Guard.lua"] = { IsAllowed = function() return true end },
        ["src/core/LiveCatalog.lua"] = { start = noop, stop = noop, observe = noop, entry = noop },
        ["src/core/Scanner.lua"] = { new = function(_, userId)
            assert(userId == startup.Players.LocalPlayer.UserId)
            return { session = {}, setState = noop, start = function() starts += 1 end, stop = noop }
        end },
        ["src/core/TravelState.lua"] = {
            restore = function(session)
                active = session
                assert(active.Player == startup.Players.LocalPlayer and active.Player.UserId > 0)
                session.State.HopEnabled = resumed
                session.State.Mode = "Single"
                session.State.Single = { name = "Test", class = "Pet", maxGems = 1 }
                session.State.Items = { session.State.Single }
                return false
            end,
            bind = function() return noop end,
        },
        ["src/ui/LoadingScreen.lua"] = { play = function() showedIntro = true end },
    }
    env._G = { IceylandsLoader = { LoadModule = function(path) return mocks[path] or loadModule(path) end } }
    local main = luau.load(fs.readFile("src/main.lua"), { environment = env })()
    for index, enabled in ipairs({ false, true, true }) do
        resumed, showedIntro, active = enabled, false, nil
        local player = { UserId = 42, Name = "Example_Buyer" }
        startup.Players.LocalPlayer = player
        if index == 2 then
            startup.Players.LocalPlayer = nil
            local thread = coroutine.create(main.Start)
            local function stillWaiting()
                assert(coroutine.resume(thread))
                assert(coroutine.status(thread) == "suspended" and not active and starts == index - 1)
                assert(#container:GetChildren() == 0, "No half-built UI while the player is missing")
            end
            stillWaiting()
            stillWaiting()
            startup.Players.LocalPlayer = player
            player.UserId = 0
            stillWaiting()
            player.UserId = 42
            assert(coroutine.resume(thread))
            assert(coroutine.status(thread) == "dead")
        else
            main.Start()
        end
        assert(starts == index and active.Window.Tabs.Items and active.Window.Tabs.Sniping)
        local panel = active.Window.Frame
        local snowflake = assert(active.Window.Root:FindFirstChild("MinimizedIcon"))
        assert(active.Minimized == enabled and snowflake.Visible == enabled)
        assert(panel.Visible == not enabled and showedIntro == not enabled)
        local stop = find("TextButton", "Stop auto hop", active.Window.Root)
        assert(stop.Visible == enabled and active.Window.ScanStatus.Visible == enabled)
        active.Scanner.coverage = { ready = 1, total = 3, complete = false, offers = 10 }
        active.Scanner.onCoverage(active.Scanner.coverage)
        assert(active.Window.ScanStatus.Text == "1/3 read  •  10 offers")
        if index == 3 then
            stop.Activated.fire()
            assert(not active.State.HopEnabled and not stop.Visible and snowflake.Visible and not panel.Visible)
        elseif enabled then
            local x, y = snowflake.Position.X.Offset, snowflake.Position.Y.Offset
            snowflake.AbsoluteSize = roblox.Vector2.new(64, 64)
            snowflake.AbsolutePosition = roblox.Vector2.new(x - 32, y - 32)
            local tapIcon = pointer(touch, x, y)
            snowflake.InputBegan.fire(tapIcon)
            release(tapIcon)
            assert(panel.Visible and not active.Minimized and not snowflake.Visible)
            assert(active.State.HopEnabled and not active.Window.Dirty and not stop.Visible)
        end
        -- Both open and minimized windows keep the booth markers in the scene.
        local stall = roblox.Instance.new("Model")
        local other = roblox.Instance.new("Model")
        stall.Parent, other.Parent = services.Workspace, services.Workspace
        local sent = {}
        active.Webhooks.Send = function(data)
            if data.Method == "GET" then
                return { StatusCode = 200, Body = [[{"data":[{"targetId":75,"state":"Completed","imageUrl":"https://tr.rbxcdn.com/egg/Png"}]}]] }
            end
            table.insert(sent, data)
            return { StatusCode = 200, Body = [[{"id":"456"}]] }
        end
        local hook = "https://discord.com/api/webhooks/123/fake-token"
        if index == 1 then
            local root = active.Window.Root
            click("Settings", root)
            click("Webhooks", root)
            assert(root:FindFirstChild("URL_Auto sell", true) and not root:FindFirstChild("ToneDropdown", true))
            find("TextLabel", "Account  •  @Example_Buyer", root)
            click("Visible", root)
            click("", find("TextLabel", "Item found", root).Parent)
            local input = root:FindFirstChild("URL_Item found", true)
            typeText(input, hook)
            input.FocusLost.fire()
            assert(input.Text == "")
            assert(active.Webhooks.Routes["Item found"] == hook)
            assert(#sent == 0, "enabling a route should not send a test")
            local show = root:FindFirstChild("Reveal_Item found", true)
            show.Activated.fire()
            assert(delayed[#delayed].seconds == 15)
            delayed[#delayed].run()
            assert(input.Text == "" and show.Text == "Show")
            show.Activated.fire()
            assert(input.Text == hook and show.Text == "Hide")
            show.Activated.fire()
            assert(input.Text == "" and show.Text == "Show")
            show.Activated.fire()
            active.Window:Toggle()
            assert(input.Text == "" and show.Text == "Show")
            active.Window:Toggle()
            local purchases = root:FindFirstChild("URL_Purchases", true)
            typeText(purchases, hook)
            purchases.FocusLost.fire()
            assert(not active.Webhooks.Routes.Purchases)
            click("", find("TextLabel", "Purchases", root).Parent)
            assert(active.Webhooks.Routes.Purchases == hook and purchases.TextEditable)
            typeText(purchases, "invalid")
            purchases.FocusLost.fire()
            assert(active.Webhooks.Routes.Purchases == hook and purchases.Text == "")
            typeText(purchases, hook .. "2")
            purchases.FocusLost.fire()
            assert(active.Webhooks.Routes.Purchases == hook .. "2" and purchases.Text == "")
            typeText(purchases, hook)
            purchases.FocusLost.fire()
            local reuse = active.Window.Compact and "Reuse URL" or "Use Purchases URL"
            local sales = root:FindFirstChild("URL_Auto sell", true)
            assert(find("TextLabel", "Booth sales", sales.Parent))
            click(reuse, sales.Parent)
            assert(active.Webhooks.Routes["Auto sell"] == hook and sales.TextEditable)
            typeText(sales, hook .. "3")
            sales.FocusLost.fire()
            assert(active.Webhooks.Routes["Auto sell"] == hook .. "3" and active.Webhooks.Routes.Purchases == hook)
            click(reuse, root:FindFirstChild("URL_Hourly summary", true).Parent)
            assert(active.Webhooks.Routes["Hourly summary"] == hook)
            click("", find("TextLabel", "Hourly summary", root).Parent)
            active.Catalog.entry = function()
                return { icon = "rbxassetid://77", goldenIcon = "https://tr.rbxcdn.com/gold/Png" }
            end
            rapPrices["Cat/1"] = 80
            local read, ceiling = active.Wallet.read, active.Scanner.session.ceiling
            active.Wallet.read = function() return 900 end
            active.Scanner.session.ceiling = 800
            active.Toasts:Push("Bought Golden Cat", "success", "Purchases", {
                id = "Cat", className = "Pet", finish = "Golden", amount = 1, diamondCost = 100,
            })
            assert(active.Toasts.Visible[#active.Toasts.Visible]:FindFirstChild("CatalogImage", true).Image
                == "https://tr.rbxcdn.com/gold/Png")
            local receipt = serde.decode("json", sent[1].Body).embeds[1]
            assert(receipt.author.name:find("@Example_Buyer", 1, true))
            assert(receipt.thumbnail.url == "https://tr.rbxcdn.com/gold/Png")
            assert(receipt.title == "Golden Cat  × 1" and receipt.fields[2].value == "**80**")
            assert(receipt.description:find("-20 gems", 1, true) and receipt.description:find("-20.00%", 1, true))
            assert(receipt.footer.text == "Current gems   800  ·  estimated")
            active.Wallet.read, active.Scanner.session.ceiling = read, ceiling
            rapPrices["Cat/1"] = nil
            assert(coroutine.resume(latestThread))
            table.clear(sent)
            click("", find("TextLabel", "Purchases", root).Parent)
            assert(not active.Webhooks.Routes.Purchases and purchases.TextEditable)
            root:FindFirstChild("Test_Item found", true).Activated.fire()
            assert(#sent == 1 and sent[1].Body:find("[TEST]", 1, true))
            assert(active.Webhooks.Status["Item found"] == "Delivered")
            assert(coroutine.resume(latestThread))
            table.clear(sent)
            click("Alerts", root)
            assert(root:FindFirstChild("ToneDropdown", true) and not root:FindFirstChild("URL_Auto sell", true))
            assert(not active.Config.ExportPreset("Test", active.State):find("fake-token", 1, true))
            click("Watchlist", root)
        end
        active.Catalog.entry = function(id, class)
            if id == "Exclusive Egg 75" and class == "Egg" then return { icon = "rbxassetid://75" } end
        end
        local update = active.Scanner.onMatches
        local matches = {}
        for i = 1, 10 do
            matches[i] = { cost = 624e6, offer = { id = "Exclusive Egg 75",
                booth = i == 10 and other or stall, uid = tostring(i), sellerUserId = 21,
                className = "Egg", name = "Glitter Egg", amount = 4, diamondCost = 156e6,
            } }
        end
        matches[10].offer.name = "Last Egg"
        rapPrices["Exclusive Egg 75/Egg"] = 170e6
        update(matches)
        rapPrices["Exclusive Egg 75/Egg"] = nil
        local banner = assert(active.Window.Root:FindFirstChild("HopMatches"))
        assert(not banner.Visible, "hide the banner while expanded or Auto hop is off")
        if active.State.HopEnabled then
            active.Window:SelectTab("Sniping")
            active.Window:Toggle()
            assert(banner.Visible and stop.Visible and active.Minimized)
            find("TextLabel", "Hop paused  •  10 matches", banner)
            find("TextLabel", "Glitter Egg x4", banner)
            find("TextLabel", "156M each", banner)
            assert(not banner:FindFirstChild("MatchStatus") and banner.Size.Y.Offset == 54)
            local status = active.Window.ScanStatus
            assert(status.Text == "1/3 read  •  10 offers")
            assert(banner.Position.Y.Offset >= status.Position.Y.Offset + status.Size.Y.Offset)
            assert(active.Window.Restore.Position.Y.Offset >= banner.Position.Y.Offset + banner.Size.Y.Offset)
        end
        local mark = assert(stall:FindFirstChild("IceylandsMatch"))
        assert(#stall:GetChildren() == 1 and mark.Adornee == stall and mark.FillTransparency == 1)
        assert(other:FindFirstChild("IceylandsMatch").Adornee == other)
        local holder = active.Toasts.Holder
        local card = assert(holder:FindFirstChild("FoundOffers"))
        find("TextLabel", "10 offers found", card)
        assert(card:FindFirstChild("ListingIcon", true))
        assert(card:FindFirstChild("CatalogImage", true).Image == "rbxassetid://75")
        if index == 1 then
            assert(#sent == 1 and sent[1].Url == hook .. "?wait=true")
            assert(not sent[1].Body:find("fake-token", 1, true))
            local embeds = serde.decode("json", sent[1].Body).embeds
            assert(#embeds == 5 and embeds[1].thumbnail.url == "https://tr.rbxcdn.com/egg/Png")
            assert(embeds[5].description:find("5 more listings"))
            assert(embeds[1].fields[1].value == "**624M**\n156M each")
            assert(embeds[1].description:find("+56M gems", 1, true) and embeds[1].description:find("+8.97%", 1, true))
        else
            assert(#sent == 0)
        end
        find("TextLabel", "Glitter Egg x4", card)
        find("TextLabel", "Egg  •  156M each  /  624M total", card)
        local list = find("ScrollingFrame", nil, card)
        assert(#list:GetChildren() == 4, "large batches only mount visible rows and a buffer")
        list.CanvasPosition = roblox.Vector2.new(0, 7 * 47)
        list:GetPropertyChangedSignal("CanvasPosition").fire()
        find("TextLabel", "Last Egg x4", card)
        local expiry = delayed[#delayed]
        update(matches)
        assert(delayed[#delayed] == expiry and stall:FindFirstChild("IceylandsMatch") == mark)
        active.Toasts:Push("Bought first")
        active.Toasts:Push("Bought second")
        assert(card.Parent == holder and #active.Toasts.Visible == 2)
        update({ matches[1] })
        assert(not other:FindFirstChild("IceylandsMatch") and mark.Parent == stall)
        expiry.run()
        assert(not holder:FindFirstChild("FoundOffers") and mark.Parent == stall)
        if active.State.HopEnabled then
            assert(banner.Visible, "top summary outlives the timed alert")
            find("TextLabel", "Hop paused  •  1 match", banner)
            update({ matches[10] })
            find("TextLabel", "Last Egg x4", banner)
            delayed[#delayed].run()
            assert(not holder:FindFirstChild("FoundOffers"))
            local recorded = #active.Toasts.History
            local prior = active.Webhooks.Emit
            active.Webhooks.Emit = function() error("Reopening a toast must not send a webhook") end
            banner.Activated.fire()
            active.Webhooks.Emit = prior
            assert(#active.Toasts.History == recorded)
            local reopened = assert(holder:FindFirstChild("FoundOffers"))
            find("TextLabel", "Last Egg", reopened)
            find("TextLabel", "4 available  •  156M each", reopened)
        end
        update({})
        assert(not banner.Visible and not active.Window.Matches)
        assert(not stall:FindFirstChild("IceylandsMatch"))
        update({ matches[1] })
        local single = assert(holder:FindFirstChild("FoundOffers"))
        if index == 1 then
            assert(#sent == 1 and #active.Webhooks.Queue == 0, "repeated offers must not requeue Discord alerts")
        end
        find("TextLabel", "Glitter Egg", single)
        assert(single:FindFirstChild("CatalogImage", true).Image == "rbxassetid://75")
        assert(not single:FindFirstChildWhichIsA("GuiButton", true))
        delayed[#delayed].run()
        update({ matches[1] })
        assert(not holder:FindFirstChild("FoundOffers"), "dismissal lasts for this listing")
        if active.State.HopEnabled then
            assert(banner.Visible)
            stop.Activated.fire()
            assert(not banner.Visible and not stop.Visible)
        end
        active.Destroy()
        assert(not active.Scanner.onCoverage and not active.Scanner.onMatches)
        assert(#stall:GetChildren() == 0)
        stall:Destroy()
        other:Destroy()
    end
    print("Normal startup, delayed player, repeated minimized arrivals and tap to reopen passed")
end

-- Exercise the UI-only model in a separate ScreenGui with no directory or wallet.
gui = roblox.Instance.new("ScreenGui")
gui.Parent = screen
gui.AbsoluteSize = roblox.Vector2.new(1440, 900)
services.ReplicatedStorage = nil
services.GuiService.ReducedMotionEnabled = false
pauseMotion = false
-- Exercise the serialized sources with only the packaged module resolver.
local model = require("../tools/StudioModel")
local entry = roblox.deserializeModel(model.bytes)[1]
local packaged = {}
local function requireChild(module)
    assert(module and module.Parent == entry and module:IsA("ModuleScript"))
    if not packaged[module] then
        local env = table.clone(environment)
        env.script, env.require, env._G = module, requireChild, {}
        packaged[module] = luau.load(module.Source, { environment = env, debugName = module.Name })()
    end
    return packaged[module]
end
local App = requireChild(entry:FindFirstChild("src/studio/App.lua"))
do
    local root = roblox.Instance.new("ScreenGui")
    root.Parent = screen
    root.AbsoluteSize = roblox.Vector2.new(390, 844)
    local testApp = App.Mount(root)
    assert(testApp.Window.Compact)
    checkSnow(testApp.Window, true)
    local sheets = testApp.Window.Frame:FindFirstChild("WindowSnow"):GetChildren()
    testApp.Window:SetLowDetail(true)
    checkSnow(testApp.Window, true)
    assert(graphicsSettings.SavedQualityLevel == roblox.Enum.SavedQualitySetting.QualityLevel1)
    root.Destroying.fire()
    for _, strip in ipairs(sheets) do assert(not snowLoops[strip]) end
    assert(graphicsSettings.SavedQualityLevel == roblox.Enum.SavedQualitySetting.Automatic)
    assert(not testApp.Window.Backdrop.Visible)
    root:Destroy()
end
local studio = App.Mount(gui)
local function editField(title, text)
    local inspector = gui:FindFirstChild("Inspector", true) or studio.Window.Content
    typeText(find("TextBox", nil, find("TextLabel", title, inspector).Parent), text)
end
local function named(name)
    return assert(gui:FindFirstChild(name, true), name)
end
assert(studio.Window.Split and #studio.State.Items == 0)
label("Your watchlist is empty.")
gui:FindFirstChild("NewWatchItem", true).Activated.fire()
named("Inspector")
editField("Item name", "Gargantuan")
editField("Max per item", "100M")
editField("RAP", "90M")
click("Add item", gui:FindFirstChild("EditorSheet", true))
label("Price above RAP")
click("Cancel")
assert(#studio.State.Items == 0)
click("Rainbow")
click("", label("Shiny").Parent)
assert(studio.ItemDraft.finish == "Shiny Rainbow" and studio.ItemDraft.rap == nil)
editField("Class", "Egg")
assert(not studio.ItemDraft.finish)
editField("Class", "Pet")
assert(studio.ItemDraft.finish == "Shiny Rainbow")
click("Add item", gui:FindFirstChild("EditorSheet", true))
label("No RAP available")
click("Save anyway")
assert(studio.State.Items[1].maxGems == 100e6)
local row = label("Gargantuan").Parent
assert(row.Visible)
typeText(named("Search"), "missing")
assert(not row.Visible)
typeText(named("Search"), "garg")
assert(row.Visible)
click("Review")
row:FindFirstChild("EditItem").Activated.fire()
click("Gold")
editField("RAP", "105M")
click("Save changes")
assert(studio.State.Items[1].rap == 105e6 and studio.State.Items[1].finish == "Shiny Golden")
do
    local badge = find("TextLabel", "Shiny Gold", named("WatchRows"))
    assert(badge.Parent:FindFirstChild("VariantBase"):FindFirstChild("ShinySheen"))
end
click("Budget")
editField("Maximum session spending", "500M")
editField("Minimum gem reserve", "100M")
for _, key in ipairs({ "Maximum session spending", "Minimum gem reserve" }) do
    find("TextBox", nil, label(key).Parent).FocusLost.fire()
end
assert(studio.State.SessionCap == 500e6 and studio.State.Reserve == 100e6)
click("Save preset")
assert(studio.Config.Profiles.Default.Items[1].rap == 105e6)
do
    local notices = studio.Toasts.Visible
    local save = notices[#notices]
    find("TextLabel", "Default  •  1 watchlist rule", save)
    assert(save:FindFirstChild("CheckIcon", true))
    local first = delayed[#delayed]
    studio.Toasts:Push("Pending", nil, "Hop pending")
    local stale = delayed[#delayed]
    studio.Toasts:Push("Replacement", nil, "Hop pending")
    stale.run()
    first.run()
    assert(#notices == 1 and notices[1].Name == "HopWarning")
    find("TextLabel", "Replacement", notices[1])
    assert(notices[1]:FindFirstChild("HopIcon", true))
    studio.Toasts:ClearHop()
    studio.Toasts:Push("Receipt", "success", "Purchases", {
        id = "Glitter Egg", className = "Egg", amount = 4, diamondCost = 156e6,
    })
    find("TextLabel", "Bought 4 × Glitter Egg", notices[1])
    find("TextLabel", "156M each  /  624M total", notices[1])
    assert(notices[1]:FindFirstChild("ListingIcon", true).Text == "G")
    delayed[#delayed].run()
    studio.Toasts:Push("Listing expired", nil, "Purchase declined", {
        id = "Candycane", className = "Fruit", amount = 6, diamondCost = 11000,
    }, "Attempt limit reached  •  Candycane x6")
    local recorded = studio.Toasts.History[1]
    assert(recorded.title == "Attempt limit reached  •  Candycane x6" and recorded.message == "Listing expired")
    assert(#notices == 1)
    find("TextLabel", "Purchase declined", notices[1])
    delayed[#delayed].run()
end
click("Settings")
click("", label("Low detail mode").Parent)
assert(studio.LowDetail and studio.Window.Backdrop.Visible and gui:GetAttribute("LowDetailActive"))
assert(studio.Toasts:_reducedMotion() and graphicsSettings.SavedQualityLevel == roblox.Enum.SavedQualitySetting.QualityLevel1)
studio.Toasts:Push("Low detail")
do
    local low = studio.Toasts.Visible[#studio.Toasts.Visible]
    assert(not low:FindFirstChild("Countdown", true))
    delayed[#delayed].run()
    assert(not low.Parent)
end
studio.Window:Toggle()
assert(studio.Window.Restore.Visible and studio.Window.Backdrop.Visible)
click("Restore graphics")
assert(not studio.LowDetail and not studio.Window.Backdrop.Visible and not gui:GetAttribute("LowDetailActive"))
assert(graphicsSettings.SavedQualityLevel == roblox.Enum.SavedQualitySetting.Automatic)
studio.Window:Toggle()
click("", label("Low detail mode").Parent)
studio.Window:SuspendGraphics(true)
assert(not studio.Window.Backdrop.Visible and studio.State.LowDetail and gui:GetAttribute("LowDetailActive") == nil)
assert(graphicsSettings.SavedQualityLevel == roblox.Enum.SavedQualitySetting.Automatic)
studio.Window:SuspendGraphics(false)
assert(studio.Window.Backdrop.Visible)

click("Watchlist")
gui:FindFirstChild("NewWatchItem", true).Activated.fire()
fill("Item name", "Second")
gui.AbsoluteSize = roblox.Vector2.new(390, 844)
gui:GetPropertyChangedSignal("AbsoluteSize").fire()
assert(not studio.Window.Wide and not studio.Window.Split)
assert(not gui:FindFirstChild("Inspector", true))
find("TextBox", "Second")
click("Close")
click("Presets")
click("...")
click("Reload")
assert(studio.LowDetail and studio.Window.Backdrop.Visible and not studio.Window.Dirty)
studio.Window:SetLowDetail(false)
click("Watchlist")
assert(#studio.State.Items == 1 and studio.State.Items[1].rap == 105e6)
print("Glacier empty state, editor, confirmations, search, budget, motion, resizing and reload passed")

-- A confirmation must not undo changes made in either row of the split list.
gui.AbsoluteSize = roblox.Vector2.new(1440, 900)
gui:GetPropertyChangedSignal("AbsoluteSize").fire()
studio.State.Items[2] = { name = "Other", maxGems = 100, class = "Pet", enabled = true,
    variants = { "Golden", "Rainbow" }, rap = 200 }
studio.Window:SelectTab("Items")
local function editRow(name)
    label(name).Parent:FindFirstChild("EditItem").Activated.fire()
end
local function toggleRow(name)
    for _, button in ipairs(label(name).Parent:GetChildren()) do
        if button:IsA("TextButton") and button.Name ~= "EditItem" then
            button.Activated.fire()
            return
        end
    end
    error("Missing switch for " .. name)
end
editRow("Gargantuan")
editField("Max per item", "120M")
click("Save changes")
label("Price above RAP")
toggleRow("Other")
toggleRow("Gargantuan")
click("Save anyway")
assert(studio.State.Items[1].maxGems == 120e6)
assert(not studio.State.Items[1].enabled and not studio.State.Items[2].enabled)
editRow("Other")
local function chipColor(name)
    return find("TextButton", name, named("Inspector")).BackgroundColor3
end
assert(chipColor("Golden") == chipColor("Rainbow") and chipColor("Golden") ~= chipColor("Normal"))
click("Rainbow", named("Inspector"))
assert(not studio.ItemDraft.rap and #studio.ItemDraft.variants == 1)
click("Close")
assert(#studio.State.Items[2].variants == 2 and studio.State.Items[2].rap == 200)
editRow("Other")
editField("Max per item", "150")
click("Save changes")
assert(table.concat(studio.State.Items[2].variants, ",") == "Golden,Rainbow")
assert(studio.State.Items[2].maxGems == 150 and studio.State.Items[2].rap == 200)
editRow("Other")
editField("RAP", "")
click("Save changes")
label("No RAP available")
toggleRow("Other")
click("Save anyway")
assert(studio.State.Items[2].enabled and not studio.State.Items[2].rap)
do
    click("Presets")
    click("Save as")
    fill("Preset name", "Original")
    click("Create and switch")
    assert(studio.Config.Active == "Original" and #studio.State.Items == 2)
    click("New preset")
    fill("Preset name", "Blank")
    click("Create and switch")
    assert(studio.Config.Active == "Blank" and #studio.State.Items == 0 and not studio.State.Single)
    assert(studio.State.Reserve == 0 and studio.State.SessionCap == 0)
    click("Watchlist")
    assert(not named("Prices_Huge"):FindFirstChild("CatalogImage", true), "Keep group artwork independent")
    named("Prices_Huge").Activated.fire()
    click("Per variant")
    local finishes = loadModule("src/core/Presets.lua").Finishes
    local function badge(name)
        return find("TextLabel", name, named("Inspector"))
    end
    local function base(name)
        return assert(badge(name).Parent:FindFirstChild("VariantBase"))
    end
    assert(base("Shiny Golden").BackgroundColor3 == badge("Golden").BackgroundColor3)
    assert(badge("Shiny Golden").TextColor3 == badge("Golden").TextColor3)
    local rainbow = base("Rainbow"):FindFirstChildOfClass("UIGradient")
    local layered = base("Shiny Rainbow"):FindFirstChildOfClass("UIGradient")
    assert(layered.Rotation == rainbow.Rotation and layered.Color == rainbow.Color)
    assert(not base("Rainbow"):FindFirstChild("ShinySheen"))
    assert(base("Shiny"):FindFirstChildOfClass("UIGradient").Rotation == 65)
    for _, name in ipairs({ "Shiny Golden", "Shiny Rainbow" }) do
        local sheen = base(name):FindFirstChild("ShinySheen")
        local points = sheen:FindFirstChildOfClass("UIGradient").Transparency.Keypoints
        assert(points[3].Value > 0 and points[3].Value < points[1].Value)
        assert(base(name):FindFirstChildOfClass("UIStroke") and badge(name).ZIndex > base(name).ZIndex)
    end
    for i, name in ipairs(finishes) do editField(name, i .. "M") end
    click("Apply prices")
    assert(#studio.State.Items == 6)
    for i, rule in ipairs(studio.State.Items) do
        assert(rule.finish == finishes[i] and rule.maxGems == i * 1e6 and rule.enabled)
    end
    named("Prices_Huge").Activated.fire()
    click("", find("TextLabel", "Shiny Rainbow", named("Inspector")).Parent)
    click("Apply prices")
    assert(not studio.State.Items[6].enabled and studio.State.Items[6].maxGems == 6e6)
    named("TierSwitch").Activated.fire()
    assert(studio.State.Items[1].groupPaused and not studio.State.Items[1].enabled)
    assert(not studio.State.Items[6].groupPaused)
    local roundTrip = studio.Config:PreviewPreset(studio.Config.ExportPreset("Paused", studio.State), studio.State)
    assert(roundTrip.state.Items[1].groupPaused)
    named("TierSwitch").Activated.fire()
    assert(studio.State.Items[1].enabled and not studio.State.Items[6].enabled)
    click("Exclusives")
    named("Prices_Exclusive 95").Activated.fire()
    editField("Any finish", "99M")
    click("Apply prices")
    assert(#studio.State.Items == 7 and studio.State.Items[7].tier == "Exclusive 95")
    assert(not studio.State.Items[7].finish and not studio.State.Items[7].variants)
    click("Presets")
    click("Overwrite with current setup", label("Original").Parent)
    click("Cancel")
    assert(#studio.Config.Profiles.Original.Items == 2)
    click("Overwrite with current setup", label("Original").Parent)
    click("Overwrite")
    assert(studio.Config.Active == "Blank" and studio.Window.Dirty)
    assert(#studio.Config.Profiles.Original.Items == 7 and #studio.Config.Profiles.Blank.Items == 0)
    click("Save")
    click("Duplicate", label("Original").Parent)
    assert(studio.Config.Profiles["Original copy"].Items[6].maxGems == 6e6)
    studio.State.Reserve = 300000
    studio.State.Single = { name = "Egg", class = "Egg", maxGems = 1 }
    click("New preset")
    fill("Preset name", "Preferences")
    click("Settings", studio.Window.Content)
    click("Create and switch")
    assert(studio.State.Reserve == 300000 and not studio.State.Single and #studio.State.Items == 0)
    for i = 1, 100 do
        studio.State.Items[i] = { name = "Egg " .. i, class = "Egg", maxGems = i, enabled = true }
    end
    click("Watchlist")
    click("Pet tiers")
    named("Prices_Huge").Activated.fire()
    click("Per variant")
    for i, name in ipairs(finishes) do editField(name, i .. "M") end
    click("Apply prices")
    assert(#studio.State.Items == 106 and studio.State.Items[100].name == "Egg 100")
    local status = named("StatusFilter")
    assert(find("TextLabel", "100", status).Size.X.Offset >= 30)
    status.Activated.fire()
    status.Activated.fire()
    assert(status.Text == "Disabled" and find("TextLabel", "0", status))
    assert(studio.State.Items[106].finish == "Shiny Rainbow")
    print("Tier prices, settings-only copies, blank presets, saved duplicates and overwrite passed")
end
studio.Toasts:Push("New alert")
assert(studio.Window.AlertDot.Visible)
named("Alerts").Activated.fire()
assert(not studio.Window.AlertDot.Visible)
find("TextLabel", "New alert", studio.Window.Content)
click("Back to settings")
assert(#studio.Toasts.Visible > 0)
studio.Window:SetLowDetail(true)
studio.Destroy()
assert(graphicsSettings.SavedQualityLevel == roblox.Enum.SavedQualitySetting.Automatic)

-- Run the actual packaged entry point, including its Studio and duplicate guards.
local isStudio = false
services.RunService.IsStudio = function() return isStudio end
services.GuiService.ReducedMotionEnabled = true
local playerGui = roblox.Instance.new("Folder")
services.Players = { LocalPlayer = { WaitForChild = function(_, name)
    assert(name == "PlayerGui")
    return playerGui
end } }
local entryEnv = table.clone(environment)
entryEnv.script, entryEnv.require, entryEnv._G = entry, requireChild, {}
local start = luau.load(entry.Source, { environment = entryEnv, debugName = entry.Name })
gui = roblox.Instance.new("ScreenGui")
gui.AbsoluteSize = roblox.Vector2.new(1280, 720)
start()
assert(#playerGui:GetChildren() == 0)
isStudio = true
start()
start()
assert(#playerGui:GetChildren() == 1 and playerGui:FindFirstChild("Toasts", true))
print("Split view, multi-finish edits, notifications and packaged startup passed")
