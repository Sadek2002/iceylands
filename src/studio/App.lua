local Runtime = _G.IceylandsLoader
local Config = Runtime.LoadModule("src/core/Config.lua")
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local Notifications = Runtime.LoadModule("src/core/Notifications.lua")
local Window = Runtime.LoadModule("src/ui/Window.lua")
local Loading = Runtime.LoadModule("src/ui/LoadingScreen.lua")
local PresetTab = Runtime.LoadModule("src/tabs/Presets.lua")
local Watchlist = Runtime.LoadModule("src/studio/Watchlist.lua")
local Preferences = Runtime.LoadModule("src/studio/Preferences.lua")
local App = {}

function App.Mount(root)
    local config = Config.preview()
    local state = config:Load(config.Active)
    local app = {
        Config = config,
        State = state,
        Toasts = Notifications.new(root),
        SettingsTab = true,
        LowDetail = false,
    }
    app.Toasts:Configure(app)
    local window = Window.new(root, app)
    app.Window = window
    app.Destroy = function()
        window:Destroy()
        root:Destroy()
    end
    root.Destroying:Once(function() window:Destroy() end)
    window:AddTab("Items", nil, Watchlist.Mount)
    window:AddTab("Budget", nil, Preferences.Budget)
    window:AddTab("Presets", nil, PresetTab.Mount)
    window:AddTab("Settings", nil, Preferences.Settings)
    window:SelectTab("Items")
    window:SetHotkey(app.State.ToggleKey)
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
