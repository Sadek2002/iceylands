local Runtime = _G.IceylandsLoader
local Items = Runtime.LoadModule("src/tabs/Items.lua")
local SellTab = Runtime.LoadModule("src/tabs/Selling.lua")
local PresetTab = Runtime.LoadModule("src/tabs/Presets.lua")
local Preferences = Runtime.LoadModule("src/tabs/Preferences.lua")
local Workspace = {}

function Workspace.mount(app)
    local window = app.Window
    window:AddTab("Items", nil, Items.Mount)
    window:AddTab("Sell", nil, SellTab.Mount)
    if app.SnipingTab then window:AddTab("Sniping", nil, app.SnipingTab) end
    window:AddTab("Budget", nil, Preferences.Budget)
    window:AddTab("Presets", nil, PresetTab.Mount)
    window:AddTab("Settings", nil, Preferences.Settings)
    window:SelectTab("Items")
end

return Workspace
