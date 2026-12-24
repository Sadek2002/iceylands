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
    MouseEnter = "GuiObject", MouseLeave = "GuiObject",
    Activated = "GuiButton", InputBegan = "GuiObject", MouseButton1Down = "GuiButton", Destroying = "Instance",
}) do
    roblox.implementProperty(class, event, function(object) return signal(object, event) end)
end
roblox.implementMethod("Instance", "GetPropertyChangedSignal", signal)

local input = roblox.Instance.new("Folder")
local pending
local pauseMotion = false
local clock, pixels = 0, 0
local function tween(_, object, info, goal)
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
    GuiService = { ReducedMotionEnabled = false },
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
                                ["Gourd Piggy"] = { name = "Gourd Piggy", thumbnail = "rbxassetid://100" },
                                ["Robot"] = { name = "Robot", thumbnail = "rbxassetid://50" },
                            },
                        },
                        Egg = {
                            Directory = {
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
local environment = {
    os = { clock = function() return clock end },
    task = { delay = function(seconds, callback)
        table.insert(delayed, { seconds = seconds, run = callback })
    end,
    spawn = function(callback, ...)
        local thread = coroutine.create(callback)
        local ok, err = coroutine.resume(thread, ...)
        if not ok then error(err, 0) end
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
    TweenInfo = { new = function(duration) return { duration = duration } end },
}
for _, key in ipairs({ "Vector2", "UDim", "UDim2", "Color3", "ColorSequence", "Enum", "typeof" }) do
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
    Destroy = function() end,
}
assert(not app.State.AutoBuy and not app.State.HopEnabled and #app.State.Items == 0)
app.State.Items = { { name = "Exclusive Egg 75", class = "Egg", maxGems = 160000000 } }
local window = loadModule("src/ui/Window.lua").new(gui, app)
app.Window = window
notifications:Configure(app)
window:AddTab("Items", 76, loadModule("src/tabs/Items.lua").Mount)
window:AddTab("Sniping settings", 154, loadModule("src/tabs/Sniping.lua").Mount)
window:AddTab("Presets", 90, loadModule("src/tabs/Presets.lua").Mount)
window:SelectTab("Items")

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
    typeText(find("TextBox", nil, label(title).Parent), value)
end

-- Live rows no longer compare against sample prices; the RAP column shows a
-- placeholder until the game pushes RAP_Update2 values.
label("RAP")
assert(find("TextLabel", "—"))
click("Catalog")
local search = find("TextBox")
typeText(search, "robot")
label("1 of 12 items")
assert(not label("Huge Jester Lion").Parent.Visible)
click("Add", label("Huge Robot").Parent)
fill("Max gems", "21M")
click("Sniping settings")
click("Items")
assert(not window.Save.Visible)
find("TextBox", "21M")
click("Add item")
-- Saving closes the editor directly; the list shows the cap and a RAP placeholder.
assert(#app.State.Items == 2 and app.State.Items[2].maxGems == 21000000)
assert(window.Save.Visible)
local robotRow = label("Huge Robot").Parent
assert(find("TextLabel", "21M", robotRow))
assert(find("TextLabel", "—", robotRow))
assert(#notifications.Visible == 0)
assert(notifications.Holder.AnchorPoint == roblox.Vector2.new(1, 1))

do
    local item = app.State.Items[2]
    item.variants = { "Golden" }
    window:SetDirty(false)
    click("Edit", label("Huge Robot").Parent)
    click("Rainbow")
    click("Golden")
    assert(table.concat(app.ItemDraft.variants) == "Rainbow")
    click("Cancel")
    assert(table.concat(item.variants) == "Golden" and not window.Dirty)

    click("Edit", label("Huge Robot").Parent)
    gui.AbsoluteSize = roblox.Vector2.new(390, 844)
    gui:GetPropertyChangedSignal("AbsoluteSize").fire()
    assert(window.Width == 560)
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
    click("Cancel")
    gui.AbsoluteSize = roblox.Vector2.new(1280, 720)
    gui:GetPropertyChangedSignal("AbsoluteSize").fire()

    item.variants, item.finish, item.rap, item.partial = nil, "Golden", 17000, true
    local original = assert(config.Export(app.State))
    app.State = assert(config.Import(original, app.State))
    window:SelectTab("Items")
    click("Edit", label("Huge Robot").Parent)
    fill("Max gems", "25M")
    click("Apply changes")
    local saved = assert(config.Import(assert(config.Export(app.State)), app.State)).Items[2]
    assert(saved.maxGems == 25e6 and saved.rap == 17000 and saved.partial and saved.finish == "Golden")
    assert(saved.class == item.class and saved.name == item.name and saved.enabled == item.enabled)
    app.State.Items[2] = { name = item.name, class = item.class, maxGems = 21e6, enabled = true }
    window:SelectTab("Items")
end
print("Cancel isolation, price-only edits and narrow finish controls passed")
click("Edit", label("Huge Robot").Parent)
fill("Max gems", "0")
click("Apply changes")
label("Enter a positive whole gem amount, like 20.3M.")
assert(app.State.Items[2].maxGems == 21000000)
-- Toasts follow the Alert duration preference, defaulting to 6 seconds.
assert(delayed[#delayed].seconds == 6)
click("×", notifications.Visible[1])
assert(#notifications.Visible == 0)
delayed[#delayed].run()
click("Cancel")
click("Edit", label("Exclusive Egg 75").Parent)
fill("Max gems", "175M")
click("Apply changes")
assert(app.State.Items[1].maxGems == 175000000)
-- The editor picks items only from the catalog search: type a term, click the
-- result, and its id/class become the fixed identity.
click("+ New item")
typeText(find("TextBox", nil, label("Catalog search").Parent), "gourd")
label("Gourd Piggy").Parent.Activated.fire()
fill("Max gems", "1.5K")
click("Add item")
assert(app.State.Items[3].maxGems == 1500 and app.State.Items[3].name == "Gourd Piggy")
click("Edit", label("Gourd Piggy").Parent)
click("Remove item")
assert(#app.State.Items == 3)
click("Confirm removal")
assert(#app.State.Items == 2)
typeText(find("TextBox"), "missing")
assert(label("No items match your filters.").Parent.Visible)
click("Sniping settings")
-- The harness has no Scanner, so both buttons report it via a toast.
assert(#notifications.Visible == 0)
click("Scan now")
assert(#notifications.Visible == 1)
find("TextLabel", "Scanner unavailable", notifications.Visible[1])
local first = delayed[#delayed]
click("Hop now")
assert(#notifications.Visible == 2)
find("TextLabel", "Scanner unavailable", notifications.Visible[2])
first.run()
assert(#notifications.Visible == 1)
delayed[#delayed].run()
assert(#notifications.Visible == 0)
click("Scan now")
click("×", notifications.Visible[1])
assert(#notifications.Visible == 0)
click("", label("Alert sound").Parent)
assert(app.State.ToastSounds)
app.State.ToastDuration = 12
click("Scan now")
assert(delayed[#delayed].seconds == 12)
delayed[#delayed].run()
app.State.ToastDuration = 6
-- Single Item target controls.
click("Single Item")
fill("Item name", "Robot")
fill("Max price", "20.3M")
click("Set target")
assert(app.State.Single and app.State.Single.name == "Robot")
find("TextLabel", "Target: Robot • max 20.3M")
click("Clear")
assert(not app.State.Single)
click("Item List")
-- The hop route follows the mode; there is no separate selector any more.
find("TextLabel", "Random plaza hop • joins any Trading Plaza server (Item List mode)")
click("Single Item")
find("TextLabel", "Item hop • terminal search for the target, random plaza as fallback (Single Item mode)")
click("Item List")
-- Buy mode toggle switches between automatic purchases and found-only toasts.
click("Manual")
assert(app.State.AutoBuy == false)
click("Auto buy")
assert(app.State.AutoBuy)
click("", label("Auto hop").Parent)
assert(app.State.HopEnabled and label("Idle time (s)").Parent.Parent.Visible)
label("Destination is chosen automatically.")
click("", label("Auto hop").Parent)
assert(not app.State.HopEnabled and not label("Idle time (s)").Parent.Parent.Visible)
window.Save.Activated.fire()
assert(config.Profiles.Default.AutoBuy and not config.Profiles.Default.HopEnabled)
click("Items")
click("Edit", label("Exclusive Egg 75").Parent)
click("", label("Enabled").Parent)
click("Apply changes")
assert(app.State.Items[1].enabled == false)
find("TextLabel", "Egg  •  Paused")
typeText(find("TextBox"), "egg")
label("1 of 2 items")
click("Disabled")
label("1 of 2 items")
click("Enabled")
label("0 of 2 items")
assert(label("No items match your filters.").Parent.Visible)
click("Disabled")
click("Price")
label("1 of 2 items")
click("All")
typeText(find("TextBox"), "")
label("2 items")
click("Name")
click("Edit", label("Exclusive Egg 75").Parent)
click("", label("Enabled").Parent)
click("Apply changes")
assert(app.State.Items[1].enabled)
click("Presets")
label("Window controls")
app.Scanner = loadModule("src/core/Scanner.lua").new()
app.Scanner:setState(app.State)
config.Profiles.Default.Reserve = 100000000
click("Load")
assert(app.Scanner.state == app.State and not app.State.AutoBuy and app.State.Reserve == 100000000)
fill("JSON", [[{"Items":[],"AutoBuy":true,"HopEnabled":true,"Reserve":50000000}]])
click("Import")
assert(app.Scanner.state == app.State and not app.State.AutoBuy and not app.State.HopEnabled)
assert(app.Scanner.state.Reserve == 50000000)
click("Sniping settings")
click("New session")
click("Confirm reset")
assert(app.Scanner.sessionSpend == 0)
click("", label("Auto hop").Parent)
assert(app.State.HopEnabled)
for _, timer in ipairs(delayed) do timer.run() end
assert(#notifications.Visible == 0)
app.State.Items = {}
click("Items")
assert(label("Add your first item or browse the catalog.").Parent.Visible)
click("+ New item")
-- The search is the only picker: type a term, click the result row.
typeText(find("TextBox", nil, label("Catalog search").Parent), "robot")
label("Robot").Parent.Activated.fire()
fill("Max gems", "20M")
click("Add item")
assert(#notifications.Visible == 0)
assert(app.State.Items[1].name == "Robot" and app.State.Items[1].class == "Pet")
click("Edit", label("Robot").Parent)
fill("Max gems", "20.3M")
click("Apply changes")
-- No toast on save; the row shows the cap and the RAP placeholder.
local robotRow = label("Robot").Parent
find("TextLabel", "20.3M", robotRow)
assert(find("TextLabel", "—", robotRow))
assert(#notifications.Visible == 0)
-- A tier rule needs no search pick: the tier alone is a valid identity.
click("+ New item")
click("Titanic")
fill("Max gems", "5M")
click("Add item")
assert(app.State.Items[2].tier == "Titanic" and app.State.Items[2].name == nil)
assert(label("All Titanic Pets"))
-- The editor's catalog picker searches the game's live directories.
click("+ New item")
assert(label("Search above and click a result to pick an item."))
local liveSearch = find("TextBox", nil, label("Catalog search").Parent)
typeText(liveSearch, "gourd")
label("Gourd Piggy")
typeText(liveSearch, "test")
local hitRow = label("Luminous Test Egg  •  Test Egg Alpha").Parent
hitRow.Activated.fire()
-- Selecting adopts the directory id and class; identity is read-only.
assert(label("Luminous Test Egg"))
assert(label("id Test Egg Alpha  •  Egg"))
fill("Max gems", "160M")
click("Add item")
local alphaRow = label("Luminous Test Egg").Parent
find("TextLabel", "160M", alphaRow)
assert(label("Egg", alphaRow))
-- The row's icon comes from the directory entry.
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
    icon.AbsoluteSize = roblox.Vector2.new(64, 64)
    icon.AbsolutePosition = roblox.Vector2.new(x - 32, y - 32)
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
assert(resting == roblox.UDim2.fromOffset(740, 380))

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
assert(icon.Position == moved)
gui.AbsoluteSize = roblox.Vector2.new(480, 320)
gui:GetPropertyChangedSignal("AbsoluteSize").fire()
assert(icon.Position == roblox.UDim2.fromOffset(438, 42))
release(press(mouse))
assert(window.Frame.Visible and not icon.Visible)
assert(window.Frame.Position.Y.Offset == 160)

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
print("Dragging, snow cleanup, bounds, tap, focus loss, reversal and reduced motion passed")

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
click("+ Add item")
named("Inspector")
editField("Item name", "Gargantuan")
editField("Max price", "100M")
editField("RAP", "90M")
click("Add item")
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
click("Add item")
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
click("Budget")
click("Set limit")
fill("Session limit", "500M")
fill("Stop at", "100M")
click("Apply")
assert(studio.State.SessionCap == 500e6 and studio.State.Reserve == 100e6)
click("Save preset")
assert(studio.Config.Profiles.Default.Items[1].rap == 105e6)
click("Settings")
click("", label("Low detail mode").Parent)
assert(studio.LowDetail)
click("Items")
click("+ Add item")
fill("Item name", "Second")
gui.AbsoluteSize = roblox.Vector2.new(390, 844)
gui:GetPropertyChangedSignal("AbsoluteSize").fire()
assert(not studio.Window.Wide and not studio.Window.Split)
assert(not gui:FindFirstChild("Inspector", true))
find("TextBox", "Second")
click("Close")
click("Presets")
click("Load")
click("Items")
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
editField("Max price", "120M")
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
editField("Max price", "150")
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
studio.Toasts:Push("Preview")
assert(#studio.Toasts.Visible > 0)
studio.Destroy()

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
