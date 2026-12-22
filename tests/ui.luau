-- Build actual GUI instances with simulated input signals. No game session required.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local signals = {}
local function signal(object, event)
    local key = object:GetDebugId() .. event
    if not signals[key] then
        local connection = {}
        function connection:Connect(callback)
            self.fire = callback
            return self
        end
        connection.Once = connection.Connect
        function connection:Disconnect()
            self.fire = nil
        end
        signals[key] = connection
    end
    return signals[key]
end

for event, class in pairs({
    Activated = "GuiButton", InputBegan = "GuiObject", MouseButton1Down = "GuiButton", Destroying = "Instance",
}) do
    roblox.implementProperty(class, event, function(object) return signal(object, event) end)
end
roblox.implementMethod("Instance", "GetPropertyChangedSignal", signal)

local input = roblox.Instance.new("Folder")
local services = {
    UserInputService = {
        InputBegan = signal(input, "began"), InputChanged = signal(input, "changed"), InputEnded = signal(input, "ended"),
    },
    TweenService = { Create = function() return { Play = function() end } end },
    HttpService = {},
}
local gui = roblox.Instance.new("ScreenGui")
gui.AbsoluteSize = roblox.Vector2.new(1280, 720)
local cache = {}
local environment = {
    _G = {},
    game = { GetService = function(_, name) return assert(services[name], name) end },
    Instance = { new = function(class, parent)
        local object = roblox.Instance.new(class)
        if object:IsA("GuiObject") then
            object.AbsoluteSize = roblox.Vector2.new(gui.AbsoluteSize.X - 49, 60)
        end
        object.Parent = parent
        return object
    end },
    TweenInfo = { new = function() return {} end },
}
for _, key in ipairs({ "Vector2", "UDim", "UDim2", "Color3", "Enum" }) do
    environment[key] = roblox[key]
end
local function loadModule(path)
    if not cache[path] then
        cache[path] = luau.load(fs.readFile(path), { environment = environment, debugName = path })()
    end
    return cache[path]
end
environment._G.IceylandsLoader = { LoadModule = loadModule }

local config = loadModule("src/core/Config.lua").new()
local lastToast
local app = {
    Config = config, State = config:Load("Default"),
    Toasts = { Push = function(_, message) lastToast = message end },
    Destroy = function() end,
}
local window = loadModule("src/ui/Window.lua").new(gui, app)
app.Window = window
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

label("Above cap")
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
label("Within cap")
assert(window.Save.Visible)
assert(#app.State.Items == 2 and app.State.Items[2].maxGems == 21000000)
click("Edit", label("Huge Robot").Parent)
fill("Max gems", "0")
click("Apply changes")
assert(lastToast:find("positive") and app.State.Items[2].maxGems == 21000000)
click("Cancel")
click("Edit", label("Exclusive Egg 75").Parent)
fill("Max gems", "175M")
click("Apply changes")
assert(app.State.Items[1].maxGems == 175000000)
click("+ New item")
fill("Item name", "Example")
fill("Max gems", "1.5K")
click("Add item")
assert(app.State.Items[3].maxGems == 1500)
click("Edit", label("Example").Parent)
click("Remove item")
assert(#app.State.Items == 3)
click("Confirm removal")
assert(#app.State.Items == 2)
typeText(find("TextBox"), "missing")
assert(label("No items match your search.").Parent.Visible)
click("Sniping settings")
click("Pro")
assert(app.State.PlaceId == "15588442388")
click("", label("Auto hop").Parent)
assert(not app.State.HopEnabled and not find("TextButton", "Pro").Parent.Visible)
assert(not label("Idle time (s)").Parent.Parent.Visible)
window.Save.Activated.fire()
assert(config.Profiles.Default.PlaceId == "15588442388" and not config.Profiles.Default.HopEnabled)
click("Presets")
label("Window controls")
click("Load")
click("Sniping settings")
click("", label("Auto hop").Parent)
click("Normal")
assert(app.State.PlaceId == "15502339080")
app.State.Items = {}
click("Items")
assert(label("Add your first item or browse the catalog.").Parent.Visible)
window:Toggle()
assert(not window.Frame.Visible)
window:Toggle()
assert(window.Frame.Visible)
print("Item list, search, editor, navigation, plaza preferences and preset save passed")
