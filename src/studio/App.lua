local Runtime = _G.IceylandsLoader
local fs = require("@lune/fs")
local LOG = "C:/Users/shark/AppData/Local/Temp/opencode/studio-mount.log"
fs.writeFile(LOG, "")
local function mark(s)
    fs.writeFile(LOG, fs.readFile(LOG) .. s .. "\n")
end
mark("A loading Config")
local Config = Runtime.LoadModule("src/core/Config.lua")
mark("A loading Constants")
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
mark("A loading Notifications")
local Notifications = Runtime.LoadModule("src/core/Notifications.lua")
mark("A loading Window")
local Window = Runtime.LoadModule("src/ui/Window.lua")
mark("A loading Loading")
local Loading = Runtime.LoadModule("src/ui/LoadingScreen.lua")
mark("A loaded Loading")
mark("A loading Presets core")
local PresetsCore = Runtime.LoadModule("src/core/Presets.lua")
mark("A loaded Presets core")
mark("A loading PresetTab")
local PresetTab = Runtime.LoadModule("src/tabs/Presets.lua")
mark("A loaded PresetTab")
mark("A loading Watchlist")
local Watchlist = Runtime.LoadModule("src/studio/Watchlist.lua")
mark("A loading Preferences")
local Preferences = Runtime.LoadModule("src/studio/Preferences.lua")
mark("A loaded")
local App = {}

function App.Mount(root)
    mark("M config")
    local config = Config.new()
    mark("M load")
    local state = config:Load(config.Active)
    mark("M state loaded")
    local app = {
        Config = config,
        State = state,
        Toasts = Notifications.new(root),
        SettingsTab = true,
        LowDetail = false,
    }
    mark("M notifications")
    mark("M configure")
    app.Toasts:Configure(app)
    mark("M window")
    local window = Window.new(root, app)
    mark("M window created")
    app.Window = window
    app.Destroy = function()
        window:Destroy()
        root:Destroy()
    end
    root.Destroying:Once(function() window:Destroy() end)
    mark("M tabs")
    window:AddTab("Items", nil, Watchlist.Mount)
    window:AddTab("Budget", nil, Preferences.Budget)
    window:AddTab("Presets", nil, PresetTab.Mount)
    window:AddTab("Settings", nil, Preferences.Settings)
    mark("M select")
    window:SelectTab("Items")
    mark("M hotkey")
    window:SetHotkey(app.State.ToggleKey)
    mark("M done")
    return app
end

function App.Start()
    if not game:GetService("RunService"):IsStudio() then return end
    local parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
    if parent:FindFirstChild(Constants.GuiName) then return end
    local root = Instance.new("ScreenGui")
    root.Name = Constants.GuiName
    root.ResetOnSpawn = false
    root.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    root.Parent = parent
    Loading.play(root, "Default", 0)
    if root.Parent then App.Mount(root) end
end

return App
