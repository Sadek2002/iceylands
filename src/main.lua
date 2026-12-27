local Runtime = _G.IceylandsLoader
if game:GetService("RunService"):IsStudio() then
    return Runtime.LoadModule("src/studio/App.lua")
end

local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local Guard = Runtime.LoadModule("src/core/Guard.lua")
local Config = Runtime.LoadModule("src/core/Config.lua")
local LoadingScreen = Runtime.LoadModule("src/ui/LoadingScreen.lua")
local Window = Runtime.LoadModule("src/ui/Window.lua")
local Notifications = Runtime.LoadModule("src/core/Notifications.lua")
local Scanner = Runtime.LoadModule("src/core/Scanner.lua")
local Selling = Runtime.LoadModule("src/core/Selling.lua")
local TradeCycle = Runtime.LoadModule("src/core/TradeCycle.lua")
local TravelState = Runtime.LoadModule("src/core/TravelState.lua")
local Workspace = Runtime.LoadModule("src/ui/Workspace.lua")
local Sniping = Runtime.LoadModule("src/tabs/Sniping.lua")

local Webhooks = Runtime.LoadModule("src/core/Webhooks.lua")
local Main = {}

local function getParent()
    if typeof(gethui) == "function" then
        local ok, hui = pcall(gethui)
        if ok and hui then
            return hui
        end
    end

    return game:GetService("CoreGui")
end

local function getExistingDestroy()
    if getgenv then
        local genv = getgenv()
        if type(genv.IceylandsDestroy) == "function" then
            return genv.IceylandsDestroy
        end
    end

    return nil
end

local function hasExistingGui(parent)
    for _, child in ipairs(parent:GetChildren()) do
        if child.Name == Constants.GuiName then
            return true
        end
    end

    return false
end

local function cleanupExisting(parent, destroyExisting)
    if destroyExisting then
        pcall(destroyExisting)
    end

    for _, child in ipairs(parent:GetChildren()) do
        if child.Name == Constants.GuiName then
            child:Destroy()
        end
    end
end

local function confirmReinject(parent)
    local promptGui = Instance.new("ScreenGui")
    promptGui.Name = Constants.GuiName .. "ReinjectPrompt"
    promptGui.IgnoreGuiInset = true
    promptGui.ResetOnSpawn = false
    promptGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    promptGui.Parent = parent

    local shade = Instance.new("Frame")
    shade.BackgroundColor3 = Color3.fromRGB(7, 13, 22)
    shade.BackgroundTransparency = 0.32
    shade.BorderSizePixel = 0
    shade.Size = UDim2.fromScale(1, 1)
    shade.Parent = promptGui

    local panel = Instance.new("Frame")
    panel.AnchorPoint = Vector2.new(0.5, 0.5)
    panel.Position = UDim2.fromScale(0.5, 0.5)
    panel.Size = UDim2.fromOffset(390, 190)
    panel.BackgroundColor3 = Color3.fromRGB(28, 49, 76)
    panel.BackgroundTransparency = 0.08
    panel.Parent = shade
    Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(127, 174, 218)
    stroke.Transparency = 0.42
    stroke.Parent = panel

    local title = Instance.new("TextLabel")
    title.BackgroundTransparency = 1
    title.Position = UDim2.fromOffset(22, 18)
    title.Size = UDim2.new(1, -44, 0, 28)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 18
    title.TextColor3 = Color3.fromRGB(242, 248, 255)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Text = "Iceylands is already injected"
    title.Parent = panel

    local body = Instance.new("TextLabel")
    body.BackgroundTransparency = 1
    body.Position = UDim2.fromOffset(22, 56)
    body.Size = UDim2.new(1, -44, 0, 54)
    body.Font = Enum.Font.Gotham
    body.TextSize = 14
    body.TextWrapped = true
    body.TextColor3 = Color3.fromRGB(190, 211, 232)
    body.TextXAlignment = Enum.TextXAlignment.Left
    body.TextYAlignment = Enum.TextYAlignment.Top
    body.Text = "A running Iceylands session was found. Reinjecting will close the current UI and start a fresh one."
    body.Parent = panel

    local result = Instance.new("BindableEvent")

    local function button(text, x, color, value)
        local item = Instance.new("TextButton")
        item.Position = UDim2.new(1, x, 1, -58)
        item.Size = UDim2.fromOffset(116, 38)
        item.BackgroundColor3 = color
        item.BackgroundTransparency = 0.08
        item.Font = Enum.Font.GothamBold
        item.TextSize = 14
        item.TextColor3 = Color3.fromRGB(242, 248, 255)
        item.Text = text
        item.Parent = panel
        Instance.new("UICorner", item).CornerRadius = UDim.new(0, 7)
        item.MouseButton1Click:Connect(function()
            result:Fire(value)
        end)
    end

    button("Cancel", -258, Color3.fromRGB(54, 76, 101), false)
    button("Confirm", -134, Color3.fromRGB(75, 157, 255), true)

    local confirmed = result.Event:Wait()
    result:Destroy()
    promptGui:Destroy()
    return confirmed
end

function Main.Start()
    if (game.GameId == 0 or game.PlaceId == 0) and not game:IsLoaded() then
        game.Loaded:Wait()
    end
    if not Guard.IsAllowed() then
        warn(Constants.Name .. " is not enabled for this experience.")
        return
    end

    -- Arrival can precede player creation. Wait before reading account data,
    -- consuming the transfer or mounting a partial window.
    local players = game:GetService("Players")
    local player = players.LocalPlayer
    while not player or not player.UserId or player.UserId <= 0 do
        task.wait(0.25)
        player = players.LocalPlayer
    end

    local parent = getParent()
    local destroyExisting = getExistingDestroy()

    if destroyExisting or hasExistingGui(parent) then
        warn(Constants.Name .. " has already been injected.")

        if not confirmReinject(parent) then
            return
        end

        cleanupExisting(parent, destroyExisting)
    end

    local root = Instance.new("ScreenGui")
    root.Name = Constants.GuiName
    root.IgnoreGuiInset = true
    root.ResetOnSpawn = false
    root.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    root.Parent = parent

    local config = Config.new(player.UserId)
    local toasts = Notifications.new(root)

    local services = {
        Player = player,
        QueueRelaunch = Runtime.QueueRelaunch,
        Config = config,
        Catalog = Runtime.LoadModule("src/core/LiveCatalog.lua"),
        Wallet = Runtime.LoadModule("src/core/Wallet.lua"),
        SnipingTab = Sniping.Mount,
        Toasts = toasts,
        Webhooks = Webhooks.new(player.UserId, nil, player.Name),
        State = config:Load(config.Active),
    }
    root.Destroying:Once(function() services.Webhooks:Stop() end)
    toasts:Configure(services)

    services.Catalog.start()
    root.Destroying:Once(services.Catalog.stop)
    local scanner = Scanner.new(toasts, player.UserId)
    services.Scanner = scanner
    local selling = Selling.new(services)
    services.Selling = selling
    local dirty, resumeWarning = TravelState.restore(services)
    scanner:setState(services.State)
    selling:setState(services.State)
    -- A saved launch or validated transfer can resume Auto hop. Start at the icon without
    -- playing a minimize animation or changing visibility on later edits.
    services.Minimized = services.State.HopEnabled == true
    local app = Window.new(root, services)
    services.Window = app
    local leaving = players.PlayerRemoving:Connect(function(leavingPlayer)
        if leavingPlayer == player then app:SuspendGraphics(true) end
    end)
    root.Destroying:Once(function()
        leaving:Disconnect()
        selling:stop()
    end)
    app:SetDirty(dirty)
    local disconnect = TravelState.bind(services)

    local function destroy()
        app:Destroy()
        disconnect()
        scanner:stop()
        if getgenv then
            getgenv().IceylandsDestroy = nil
        end
        root:Destroy()
    end
    services.Destroy = destroy

    Workspace.mount(services)
    if not services.Minimized and not services.LowDetail then
        LoadingScreen.play(root, config.Active, #services.State.Items)
    end
    if not root.Parent then return end
    app:SetHotkey(services.State.ToggleKey)
    if resumeWarning then toasts:Push(resumeWarning) end
    if config.Warning then toasts:Push(config.Warning) end
    if scanner.session.warning then toasts:Push(scanner.session.warning) end
    -- A phase can expire while the destination is loading.
    local changed, reason = TradeCycle.advance(services, os.time())
    if changed then app:Refresh() end
    if reason then toasts:Push("Cycle paused. " .. reason) end
    scanner:start()
    selling:start()

    if getgenv then
        getgenv().IceylandsDestroy = destroy
    end
end

return Main
