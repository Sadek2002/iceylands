local UserInputService = game:GetService("UserInputService")
local Runtime = _G.IceylandsLoader
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Theme.Colors
local Assets = Runtime.LoadModule("src/shared/Assets.lua")
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local SnowflakeSymbol = utf8.char(0x2744)

local Window = {}
Window.__index = Window

local function track(handle, signal, callback)
    local connection = signal:Connect(callback)
    handle.Destroying:Once(function()
        connection:Disconnect()
    end)
end

local function makeDraggable(handle, target)
    local dragging = false
    local dragStart
    local startPos

    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = target.Position
        end
    end)

    track(handle, UserInputService.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)

    track(handle, UserInputService.InputChanged, function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end)
end

local function makeDraggableClick(handle, target, onClick, options)
    options = options or {}
    local dragging = false
    local dragStart
    local startPos
    local moved = 0

    local function isInsideHitArea(position)
        if not options.CircleHitbox then
            return true
        end

        local absolutePosition = handle.AbsolutePosition
        local absoluteSize = handle.AbsoluteSize
        local center = absolutePosition + (absoluteSize / 2)
        local radius = math.min(absoluteSize.X, absoluteSize.Y) * (options.CircleRadiusScale or 0.48)

        return (Vector2.new(position.X, position.Y) - center).Magnitude <= radius
    end

    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if not isInsideHitArea(input.Position) then
                return
            end

            dragging = true
            dragStart = input.Position
            startPos = target.Position
            moved = 0
        end
    end)

    track(handle, UserInputService.InputChanged, function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            moved = math.max(moved, delta.Magnitude)
            target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end)

    track(handle, UserInputService.InputEnded, function(input)
        if not dragging then
            return
        end

        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false

            if moved <= 6 then
                onClick()
            end
        end
    end)
end

function Window.new(root, services)
    local self = setmetatable({}, Window)
    self.Services = services
    self.Tabs = {}

    local frame = Instance.new("Frame")
    frame.Name = "MainWindow"
    frame.AnchorPoint = Vector2.new(0.5, 0.5)
    frame.Position = UDim2.fromScale(0.5, 0.5)
    frame.BackgroundColor3 = colors.Background
    frame.Parent = root
    Layout.Round(frame, 15)
    local stroke = Instance.new("UIStroke", frame)
    stroke.Color = colors.Stroke
    stroke.Transparency = 0.3

    local scale = Instance.new("UIScale", frame)
    local function fit()
        local size = root.AbsoluteSize
        local width = math.clamp(size.X - 20, 560, 650)
        frame.Size = UDim2.fromOffset(width, 526)
        scale.Scale = math.clamp(math.min((size.X - 16) / width, (size.Y - 16) / 526), 0.1, 1)
    end
    root:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
    fit()

    local header = Layout.Row(frame, 58)
    makeDraggable(header, frame)
    local logo = Layout.Text(header, SnowflakeSymbol, 25, colors.Accent, true)
    logo.Position = UDim2.fromOffset(18, 0)
    logo.Size = UDim2.new(0, 30, 1, 0)
    local title = Layout.Text(header, Constants.Name, 18, colors.Text, true)
    title.Position = UDim2.fromOffset(50, 0)
    title.Size = UDim2.new(0, 101, 1, 0)
    local badge = Layout.Text(header, "PREVIEW", 10, colors.AccentSoft, true)
    badge.Position = UDim2.fromOffset(151, 18)
    badge.Size = UDim2.fromOffset(70, 22)
    badge.BackgroundTransparency = 0
    badge.BackgroundColor3 = colors.PanelLight
    badge.TextXAlignment = Enum.TextXAlignment.Center
    Layout.Round(badge, 6)

    self.Profile = Layout.Text(header, "", 12, colors.Muted)
    self.Profile.Position = UDim2.fromOffset(230, 0)
    self.Profile.Size = UDim2.new(1, -412, 1, 0)
    self.Profile.TextXAlignment = Enum.TextXAlignment.Right
    self.Save = Layout.Action(header, "Save preset", 102, 67, function()
        local ok, message = services.Config:Save(services.Config.Active, services.State)
        if ok then
            self:SetDirty(false)
        end
        services.Toasts:Push(message, ok and "success" or nil)
    end)
    self:SetDirty(false)

    local tabArea = Layout.Row(frame, 42)
    tabArea.Position = UDim2.fromOffset(20, 58)
    tabArea.Size = UDim2.new(1, -40, 0, 42)
    local tabs = Instance.new("UIListLayout", tabArea)
    tabs.FillDirection = Enum.FillDirection.Horizontal
    tabs.SortOrder = Enum.SortOrder.LayoutOrder
    tabs.Padding = UDim.new(0, 10)
    local divider = Layout.Row(frame, 1)
    divider.Position = UDim2.fromOffset(0, 100)
    divider.BackgroundTransparency = 0
    divider.BackgroundColor3 = colors.PanelLight

    local content = Layout.Row(frame, 0)
    content.Position = UDim2.fromOffset(20, 116)
    content.Size = UDim2.new(1, -40, 1, -132)

    local iconButton = Instance.new("ImageButton")
    iconButton.Name = "MinimizedIcon"
    iconButton.AnchorPoint = Vector2.new(0.5, 0.5)
    iconButton.Position = UDim2.fromScale(0.5, 0.5)
    iconButton.Size = UDim2.fromOffset(72, 72)
    iconButton.BackgroundColor3 = Theme.Colors.Black
    iconButton.BackgroundTransparency = 1
    iconButton.Visible = false
    iconButton.ScaleType = Enum.ScaleType.Crop
    iconButton.Parent = root

    local iconAsset = Assets.Get("MinimizedIcon")
    if iconAsset then
        iconButton.Image = iconAsset
    else
        iconButton.BackgroundTransparency = 0.08
        iconButton.ImageTransparency = 1
        Instance.new("UICorner", iconButton).CornerRadius = UDim.new(1, 0)

        local fallback = Instance.new("TextLabel")
        fallback.BackgroundTransparency = 1
        fallback.Size = UDim2.fromScale(1, 1)
        fallback.Font = Theme.FontBold
        fallback.Text = SnowflakeSymbol
        fallback.TextSize = 34
        fallback.TextColor3 = Theme.Colors.AccentSoft
        fallback.Parent = iconButton
    end

    local function minimize()
        frame.Visible = false
        iconButton.Visible = true
    end

    local function restore()
        frame.Visible = true
        iconButton.Visible = false
    end

    local minimizeButton = Layout.Action(header, "—", 34, 20, minimize)
    minimizeButton.TextSize = 17
    makeDraggableClick(iconButton, iconButton, restore, {
        CircleHitbox = true,
        CircleRadiusScale = 0.47,
    })

    self.Root = root
    self.Frame = frame
    self.TabArea = tabArea
    self.Content = content
    self.Minimize = minimize
    self.Restore = restore
    self.HotkeyConnection = nil
    self.HotkeyCapture = false
    return self
end

function Window:Toggle()
    if self.Frame.Visible then
        self.Minimize()
    else
        self.Restore()
    end
end

function Window:SetHotkey(keyName)
    local keyCode = Enum.KeyCode.RightShift

    if type(keyName) == "string" and keyName ~= "" then
        local directOk, directValue = pcall(function()
            return Enum.KeyCode[keyName]
        end)

        if directOk and directValue then
            keyCode = directValue
        else
            local listOk, items = pcall(function()
                return Enum.KeyCode:GetEnumItems()
            end)

            if listOk then
                for _, item in ipairs(items) do
                    if item.Name == keyName then
                        keyCode = item
                        break
                    end
                end
            end
        end
    end

    if not keyCode then
        return false
    end

    if self.HotkeyConnection then
        self.HotkeyConnection:Disconnect()
        self.HotkeyConnection = nil
    end

    self.HotkeyConnection = UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed or self.HotkeyCapture or UserInputService:GetFocusedTextBox() then
            return
        end

        if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == keyCode then
            self:Toggle()
        end
    end)

    return true
end

function Window:SetHotkeyCapture(enabled)
    self.HotkeyCapture = enabled
end

function Window:Destroy()
    if self.HotkeyConnection then
        self.HotkeyConnection:Disconnect()
        self.HotkeyConnection = nil
    end
end

function Window:SetDirty(dirty)
    self.Profile.Text = self.Services.Config.Active .. (dirty and "  •  Unsaved" or "")
    self.Profile.TextColor3 = dirty and colors.Warning or colors.Muted
    self.Save.BackgroundColor3 = dirty and colors.Accent or colors.PanelLight
    self.Save.TextColor3 = dirty and colors.Black or colors.Text
end

function Window:AddTab(name, width, mount)
    local button = Instance.new("TextButton")
    button.Size = UDim2.fromOffset(width, 42)
    button.BackgroundTransparency = 1
    button.Font = Theme.FontBold
    button.TextSize = 14
    button.Text = name
    button.Parent = self.TabArea
    local line = Layout.Row(button, 3)
    line.Position = UDim2.new(0, 0, 1, -3)
    line.BackgroundTransparency = 0
    line.BackgroundColor3 = colors.Accent
    Layout.Round(line, 2)
    button.Activated:Connect(function()
        if self.Selected ~= name then
            self:SelectTab(name)
        end
    end)
    self.Tabs[name] = { Button = button, Line = line, Mount = mount }
end

function Window:SelectTab(name)
    local tab = assert(self.Tabs[name], name)
    self.Selected = name
    self.Save.Visible = name ~= "Presets" and not (name == "Items" and self.Services.ItemDraft)
    self.Profile.Size = UDim2.new(1, self.Save.Visible and -412 or -304, 1, 0)
    for tabName, item in pairs(self.Tabs) do
        item.Line.Visible = tabName == name
        item.Button.TextColor3 = tabName == name and colors.Accent or colors.Muted
    end
    self.Content:ClearAllChildren()
    tab.Mount(self.Content, self.Services)
end

return Window
