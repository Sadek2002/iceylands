local UserInputService = game:GetService("UserInputService")
local Runtime = _G.IceylandsLoader
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Theme.Colors
local FloatingWindow = Runtime.LoadModule("src/ui/FloatingWindow.lua")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local SnowflakeSymbol = utf8.char(0x2744)

local Window = {}
Window.__index = Window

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

    local header = Layout.Row(frame, 58)
    header.Name = "WindowHeader"
    local logo = Layout.Text(header, SnowflakeSymbol, 25, colors.Accent, true)
    logo.Position = UDim2.fromOffset(18, 0)
    logo.Size = UDim2.new(0, 30, 1, 0)
    local title = Layout.Text(header, Constants.Name, 18, colors.Text, true)
    title.Position = UDim2.fromOffset(50, 0)
    title.Size = UDim2.new(0, 101, 1, 0)
    local badge = Layout.Text(header, Constants.Version, 11, colors.AccentSoft, true)
    badge.Name = "VersionBadge"
    badge.Position = UDim2.fromOffset(146, 18)
    badge.Size = UDim2.fromOffset(48, 22)
    badge.BackgroundTransparency = 0
    badge.BackgroundColor3 = colors.PanelLight
    badge.TextXAlignment = Enum.TextXAlignment.Center
    Layout.Round(badge, 6)
    local badgeStroke = Instance.new("UIStroke", badge)
    badgeStroke.Color = colors.Stroke
    badgeStroke.Transparency = 0.55

    self.Profile = Layout.Text(header, "", 12, colors.Muted)
    self.Profile.Position = UDim2.fromOffset(204, 0)
    self.Profile.Size = UDim2.new(1, -386, 1, 0)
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

    self.Toggle = FloatingWindow.attach(root, frame, header)
    local minimizeButton = Layout.Action(header, "—", 34, 20, self.Toggle)
    minimizeButton.TextSize = 17

    self.Root = root
    self.Frame = frame
    self.TabArea = tabArea
    self.Content = content
    self.HotkeyConnection = nil
    self.HotkeyCapture = false
    return self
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
    self.Dirty = dirty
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
    local switching = self.Selected and self.Selected ~= name
    self.Selected = name
    self.Save.Visible = name ~= "Presets" and not (name == "Items" and self.Services.ItemDraft)
    self.Profile.Size = UDim2.new(1, self.Save.Visible and -386 or -278, 1, 0)
    for tabName, item in pairs(self.Tabs) do
        item.Line.Visible = tabName == name
        item.Button.TextColor3 = tabName == name and colors.Accent or colors.Muted
    end
    self.Content:ClearAllChildren()
    tab.Mount(self.Content, self.Services)
    if switching and not GuiService.ReducedMotionEnabled then
        local info = TweenInfo.new(0.18, Enum.EasingStyle.Quart)
        self.Content.Position = UDim2.fromOffset(20, 125)
        TweenService:Create(self.Content, info, { Position = UDim2.fromOffset(20, 116) }):Play()
        tab.Line.Size = UDim2.new(0.25, 0, 0, 3)
        TweenService:Create(tab.Line, info, { Size = UDim2.new(1, 0, 0, 3) }):Play()
    end
end

return Window
