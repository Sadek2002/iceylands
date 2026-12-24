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
    self.PageName = Layout.Text(header, "", 16, colors.Text, true)
    self.PageName.Position = UDim2.fromOffset(216, 0)
    self.PageName.Size = UDim2.new(1, -520, 1, 0)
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

    local rail = Layout.Row(frame, 0)
    rail.Name = "Sidebar"
    rail.BackgroundColor3 = colors.Black
    rail.BackgroundTransparency = 0.53
    Layout.Round(rail, 12)
    if services.SettingsTab then
        self.Budget = Layout.Row(rail, 120)
        self.Budget.Position = UDim2.new(0, 15, 1, -136)
        self.Budget.Size = UDim2.new(1, -30, 0, 120)
        self.Limit = Layout.Text(self.Budget, "", 13, colors.AccentSoft, true)
        self.Limit.Size = UDim2.new(1, 0, 0, 24)
        self.Reserve = Layout.Text(self.Budget, "", 12, colors.Muted)
        self.Reserve.Position = UDim2.fromOffset(0, 26)
        self.Reserve.Size = self.Limit.Size
        local budgetButton = Layout.Action(self.Budget, "Edit budget", 160, 0, function()
            self:SelectTab("Budget")
        end)
        budgetButton.Position = UDim2.new(1, 0, 1, -22)
    end
    header.ZIndex = 2
    local tabArea = Layout.Row(rail, 42)
    local tabs = Instance.new("UIListLayout", tabArea)
    tabs.SortOrder = Enum.SortOrder.LayoutOrder
    tabs.Padding = UDim.new(0, 6)
    local divider = Layout.Row(frame, 1)
    divider.BackgroundTransparency = 0
    divider.BackgroundColor3 = colors.PanelLight
    local footer = Layout.Row(frame, 42)
    self.Summary = Layout.Text(footer, "", 12, colors.Muted)
    self.Summary.Size = UDim2.new(1, -170, 1, 0)
    self.Detail = Layout.Action(footer, "Low detail: Off", 135, 0, function()
        local enabled = not services.LowDetailEnabled
        services.LowDetailEnabled = enabled
        if services.LowDetail then services.LowDetail.Set(enabled) end
        self:Refresh()
        if self.Selected == "Settings" then self:SelectTab("Settings") end
    end)
    local content = Layout.Row(frame, 0)
    self.Content = content
    self.Frame = frame
    self.Navigation = tabs
    self.Rail = rail
    local function measure(size)
        local width = math.clamp(math.max(math.round(size.X * 0.825), math.min(size.X - 24, 800)), 560, 1210)
        local height = math.clamp(math.round(size.Y * 0.88), 490, 704)
        local sidebar = width >= 850
        local widthChanged = self.Wide ~= sidebar
        local split = width >= 1050
        local changed = self.Split ~= nil and self.Split ~= split
        self.Split, self.Wide, self.Width = split, sidebar, width
        self.PageName.Visible = sidebar
        if self.Budget then self.Budget.Visible = sidebar and height >= 540 end
        rail.Position = UDim2.fromOffset(0, sidebar and 0 or 58)
        rail.Size = sidebar and UDim2.new(0, 190, 1, 0) or UDim2.new(1, 0, 0, 48)
        tabArea.Position = UDim2.fromOffset(14, sidebar and 80 or 3)
        tabArea.Size = UDim2.new(1, -28, 1, sidebar and -95 or -6)
        tabs.FillDirection = sidebar and Enum.FillDirection.Vertical or Enum.FillDirection.Horizontal
        local left, top = sidebar and 212 or 18, sidebar and 80 or 120
        self.Origin = UDim2.fromOffset(left, top)
        content.Position = self.Origin
        content.Size = UDim2.new(1, -left - 18, 1, -top - 51)
        footer.Position = UDim2.new(0, left, 1, -45)
        footer.Size = UDim2.new(1, -left - 18, 0, 42)
        divider.Position = UDim2.fromOffset(sidebar and 190 or 0, sidebar and 60 or 106)
        divider.Size = UDim2.new(1, sidebar and -190 or 0, 0, 1)
        self:Arrange()
        if self.Selected and (widthChanged or (changed and self.Selected == "Items" and services.SettingsTab)) then
            self:SelectTab(self.Selected)
        end
        return width, height
    end
    services.Measure = measure
    self.Toggle = FloatingWindow.attach(root, frame, header, services)
    local minimizeButton = Layout.Action(header, "—", 34, 20, self.Toggle)
    minimizeButton.TextSize = 17

    self.Root = root
    self.TabArea = tabArea
    self:Refresh()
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

function Window:Refresh()
    local items = self.Services.State.Items
    local enabled = 0
    for _, item in ipairs(items) do
        if item.enabled ~= false then enabled += 1 end
    end
    local state = self.Services.State
    self.Summary.Text = ("%d of %d enabled"):format(enabled, #items)
    if self.Services.SettingsTab then
        local cap = state.SessionCap == 0 and utf8.char(0x221E) or tostring(state.SessionCap)
        self.Limit.Text = "Session limit: " .. cap
        self.Reserve.Text = "Stop at: " .. tostring(state.Reserve)
        if not self.Budget.Visible then
            self.Summary.Text ..= "    /    Session limit: " .. cap
        end
    end
    self.Frame.BackgroundTransparency = self.Services.LowDetailEnabled and 0 or 0.045
    self.Detail.Text = self.Services.LowDetailEnabled and "Low detail: On" or "Low detail: Off"
    self.Detail.TextColor3 = self.Services.LowDetailEnabled and colors.Success or colors.Muted
end

function Window:Arrange()
    local count = 0
    for _ in pairs(self.Tabs) do count += 1 end
    for _, tab in pairs(self.Tabs) do
        tab.Button.Size = self.Wide and UDim2.new(1, 0, 0, 42) or UDim2.new(1 / count, -6, 0, 42)
        tab.Button.TextSize = self.Wide and 14 or 13
        tab.Button.TextXAlignment = self.Wide and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
        tab.Padding.PaddingLeft = UDim.new(0, self.Wide and 17 or 0)
    end
end

function Window:AddTab(name, _, mount)
    local button = Instance.new("TextButton")
    button.BackgroundColor3 = colors.PanelLight
    button.BackgroundTransparency = 1
    button.Font = Theme.FontBold
    button.Text = name
    button.TextColor3 = colors.Muted
    button.Parent = self.TabArea
    local padding = Instance.new("UIPadding", button)
    Layout.Round(button, 7)
    local line = Layout.Row(button, 3)
    line.Size = UDim2.new(0, 3, 1, -16)
    line.Position = UDim2.fromOffset(0, 8)
    line.BackgroundTransparency = 0
    line.BackgroundColor3 = colors.Accent
    Layout.Round(line, 2)
    button.Activated:Connect(function()
        if self.Selected ~= name then self:SelectTab(name) end
    end)
    self.Tabs[name] = { Button = button, Line = line, Padding = padding, Mount = mount }
    self:Arrange()
end

function Window:SelectTab(name)
    local tab = assert(self.Tabs[name], name)
    local switching = self.Selected and self.Selected ~= name
    self.Selected = name
    self.PageName.Text = name
    self.Save.Visible = name ~= "Presets" and not (name == "Items" and self.Services.ItemDraft)
    self.Profile.Size = UDim2.new(1, self.Save.Visible and -386 or -278, 1, 0)
    self.Profile.Position = UDim2.fromOffset(204, 0)
    if self.Wide then
        self.Profile.Position = UDim2.new(1, -323, 0, 0)
        self.Profile.Size = UDim2.fromOffset(140, 58)
    end
    for tabName, item in pairs(self.Tabs) do
        local selected = tabName == name
        item.Line.Visible = selected
        item.Button.BackgroundTransparency = selected and 0.14 or 1
        item.Button.TextColor3 = selected and colors.Accent or colors.Muted
    end
    self:Refresh()
    if Runtime.Mark then Runtime.Mark("selecttab-clear-" .. name) end
    self.Content:ClearAllChildren()
    if Runtime.Mark then Runtime.Mark("selecttab-mount-" .. name) end
    tab.Mount(self.Content, self.Services)
    if Runtime.Mark then Runtime.Mark("selecttab-done-" .. name) end
    if switching and not self.Services.LowDetailEnabled and not GuiService.ReducedMotionEnabled then
        self.Content.Position = self.Origin + UDim2.fromOffset(0, 7)
        TweenService:Create(self.Content, TweenInfo.new(0.18, Enum.EasingStyle.Quart), { Position = self.Origin }):Play()
    end
end

return Window
