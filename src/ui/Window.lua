local UserInputService = game:GetService("UserInputService")
local Runtime = _G.IceylandsLoader
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local AlertSettings = Runtime.LoadModule("src/ui/AlertSettings.lua")
local Badges = Runtime.LoadModule("src/ui/Badges.lua")
local MatchFeedback = Runtime.LoadModule("src/ui/MatchFeedback.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Theme.Colors
local FloatingWindow = Runtime.LoadModule("src/ui/FloatingWindow.lua")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local SnowflakeSymbol = utf8.char(0x2744)

local LowDetail = Runtime.LoadModule("src/core/LowDetail.lua")
local Targets = Runtime.LoadModule("src/core/Targets.lua")
local Window = {}
Window.__index = Window

function Window.new(root, services)
    local self = setmetatable({}, Window)
    services.LowDetail = false
    local ok, settings = pcall(function() return UserSettings().GameSettings end)
    self.Graphics = LowDetail.new(game:GetService("Lighting"), game:GetService("Workspace"), function(err)
        self:_graphicsFailure(err)
    end, ok and settings or nil)
    self.Root = root
    self.Services = services
    self.Tabs = {}

    local backdrop = Layout.Row(root, 0)
    backdrop.Name = "LowDetailBackdrop"
    backdrop.BackgroundColor3 = Color3.new(0, 0, 0)
    backdrop.BackgroundTransparency = 0
    backdrop.BorderSizePixel = 0
    backdrop.ZIndex = 0
    backdrop.Active = true
    backdrop.Size = UDim2.new(1, 200, 1, 200)
    backdrop.Position = UDim2.fromOffset(-100, -100)
    backdrop.Visible = false
    self.Backdrop = backdrop
    local restore = Layout.Action(root, "Restore graphics", 162, 0, function()
        self:SetLowDetail(false)
        if self.Selected == "Settings" then self:SelectTab("Settings") end
    end)
    restore.Name = "RestoreGraphics"
    restore.AnchorPoint = Vector2.new(0.5, 0)
    restore.Visible = false
    self.Restore = restore

    local stop = Layout.Action(root, "Stop auto hop", 150, 0, function()
        if self.Destroyed or not services.Minimized or not services.State.HopEnabled then return end
        services.State.HopEnabled = false
        self:RulesChanged()
        if self.OnHopStopped then self.OnHopStopped() end
        services.Toasts:Push("Auto hop stopped.")
    end, "floating")
    stop.Name = "StopAutoHop"
    stop.Visible = false
    stop.AnchorPoint = Vector2.new(0.5, 0)
    stop.Size = UDim2.fromOffset(150, 44)
    stop.ZIndex = 5
    Instance.new("UIPadding", stop).PaddingLeft = UDim.new(0, 18)
    local square = Layout.Row(stop, 10)
    square.Size = UDim2.fromOffset(10, 10)
    square.BackgroundColor3 = colors.Accent
    square.BackgroundTransparency = 0
    square.BorderSizePixel = 0
    square.Position = UDim2.new(0, 4, 0.5, -5)
    Layout.Round(square, 2)
    self.StopHop = stop

    local status = Layout.Text(root, "", 12, colors.Text, true)
    status.Name = "BoothCoverage"
    status.AnchorPoint = Vector2.new(0.5, 0)
    status.Size = UDim2.fromOffset(204, 28)
    status.TextXAlignment = Enum.TextXAlignment.Center
    status.ZIndex = 5
    status.Visible = false
    Layout.FloatingSurface(status, 0.24)
    self.ScanStatus = status
    if services.Scanner then
        self.MatchBanner, self.UpdateBanner = MatchFeedback.banner(root, function()
            if self.MatchBanner.Visible and self.Matches then services.Toasts:Found(self.Matches) end
        end)
        local feedback = MatchFeedback.new(services.Toasts)
        services.Scanner.onMatches = function(matches)
            self:ShowMatches(matches)
            feedback(matches)
        end
        services.Scanner.onCoverage = function(coverage) self:ShowCoverage(coverage) end
    end

    local frame = Instance.new("Frame")
    frame.Name = "MainWindow"
    frame.Visible = not services.Minimized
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
    local alerts = Layout.Action(header, utf8.char(0x1F514), 34, 177, function()
        self:SelectTab("Settings")
        AlertSettings.history(self.Content, services)
    end)
    alerts.Name = "Alerts"
    alerts.TextSize = 16
    self.AlertDot = Layout.Round(Layout.Row(alerts, 8), 4)
    self.AlertDot.Position = UDim2.new(1, -8, 0, 0)
    self.AlertDot.Size = UDim2.fromOffset(8, 8)
    self.AlertDot.BackgroundColor3 = colors.Accent
    self.AlertDot.BackgroundTransparency = 0
    self.AlertDot.BorderSizePixel = 0
    self.AlertDot.Visible = false

    local rail = Layout.Row(frame, 0)
    rail.Name = "Sidebar"
    rail.BackgroundColor3 = colors.Black
    rail.BackgroundTransparency = 0.53
    Layout.Round(rail, 12)
    self.Budget = Layout.Row(rail, 152)
    self.Budget.Position = UDim2.new(0, 20, 1, -178)
    self.Budget.Size = UDim2.new(1, -40, 0, 152)
    local function amount(label, y)
        local caption = Layout.Text(self.Budget, label, 12, colors.Muted)
        caption.Position = UDim2.fromOffset(0, y)
        caption.Size = UDim2.new(1, 0, 0, 20)
        local value = Layout.Text(self.Budget, "", 16, colors.Text, true)
        local gem = Layout.Row(self.Budget, 21)
        gem.Position = UDim2.fromOffset(0, y + 22)
        gem.Size = UDim2.fromOffset(21, 21)
        Badges.mount(gem, "Gem")
        value.Position = UDim2.fromOffset(26, y + 21)
        value.Size = UDim2.new(1, -26, 0, 24)
        return value
    end
    self.Limit = amount("Session limit", 0)
    self.Reserve = amount("Stop at", 52)
    local budgetButton = Layout.Action(self.Budget, "Edit budget", 150, 0, function()
        self:SelectTab("Budget")
    end)
    budgetButton.Position = UDim2.new(1, 0, 1, -22)
    header.ZIndex = 2
    local tabArea = Layout.Row(rail, 42)
    local tabs = Instance.new("UIListLayout", tabArea)
    tabs.SortOrder = Enum.SortOrder.LayoutOrder
    tabs.Padding = UDim.new(0, 6)
    local divider = Layout.Row(frame, 1)
    divider.BackgroundTransparency = 0
    divider.BackgroundColor3 = colors.PanelLight
    local baseline = Layout.Row(frame, 1)
    baseline.BackgroundTransparency = 0
    baseline.BackgroundColor3 = colors.PanelLight
    local footer = Layout.Row(frame, 42)
    self.Summary = Layout.Text(footer, "", 12, colors.Muted)
    self.Summary.Size = UDim2.new(1, -170, 1, 0)
    self.Detail = Layout.Action(footer, "Low detail: Off", 135, 0, function()
        self:SetLowDetail(not self.Graphics:Pending() and not services.LowDetail)
        if self.Selected == "Settings" then self:SelectTab("Settings") end
    end)
    self.Detail.BackgroundTransparency = 1
    local content = Layout.Row(frame, 0)
    self.Content = content
    self.Frame = frame
    self.Navigation = tabs
    self.Rail = rail
    local function measure(size)
        local width = math.clamp(math.max(math.round(size.X * 0.825), math.min(size.X - 24, 800)), 360, 1210)
        local height = width < 590 and math.clamp(size.Y - 20, 490, 850)
            or math.clamp(math.round(size.Y * 0.88), 490, 704)
        local sidebar = width >= 850
        local compact = width < 590
        local widthChanged = self.Wide ~= sidebar or self.Compact ~= compact
        self.Compact = compact
        self.Profile.Visible = not compact
        title.Size = UDim2.fromOffset(compact and 94 or 101, 58)
        title.TextSize = compact and 16 or 18
        local split = width >= 1050
        local changed = self.Split ~= nil and self.Split ~= split
        self.Split, self.Wide, self.Width = split, sidebar, width
        self.PageName.Visible = sidebar
        local budgetVisible = sidebar and height >= 540
        local budgetChanged = self.Budget.Visible ~= budgetVisible
        self.Budget.Visible = budgetVisible
        rail.Position = sidebar and UDim2.fromOffset(0, 0) or UDim2.new(0, 0, 1, -50)
        rail.Size = sidebar and UDim2.new(0, 190, 1, 0) or UDim2.new(1, 0, 0, 48)
        tabArea.Position = UDim2.fromOffset(14, sidebar and 80 or 3)
        tabArea.Size = UDim2.new(1, -28, 1, sidebar and -95 or -6)
        tabs.FillDirection = sidebar and Enum.FillDirection.Vertical or Enum.FillDirection.Horizontal
        local left, top = sidebar and 212 or 18, sidebar and 80 or 62
        self.Origin = UDim2.fromOffset(left, top)
        content.Position = self.Origin
        content.Size = UDim2.new(1, -left - 18, 1, -top - (sidebar and 51 or 100))
        baseline.Position = UDim2.new(0, sidebar and 190 or 0, 1, sidebar and -48 or -96)
        baseline.Size = UDim2.new(1, sidebar and -190 or 0, 0, 1)
        footer.Position = UDim2.new(0, left, 1, sidebar and -45 or -94)
        footer.Size = UDim2.new(1, -left - 18, 0, 42)
        divider.Position = UDim2.fromOffset(sidebar and 190 or 0, sidebar and 60 or 58)
        divider.Size = UDim2.new(1, sidebar and -190 or 0, 0, 1)
        self:Arrange()
        if self.Selected and (widthChanged or (changed and self.Selected == "Items")) then
            self:SelectTab(self.Selected)
        elseif budgetChanged then
            self:Refresh()
        end
        return width, height
    end
    services.Measure = measure
    self.Toggle = FloatingWindow.attach(root, frame, header, services)
    local minimizeButton = Layout.Action(header, "—", 34, 20, self.Toggle)
    minimizeButton.TextSize = 17

    self.TabArea = tabArea
    root.Destroying:Once(function() self:Destroy() end)
    frame.Destroying:Once(function() self:Destroy() end)
    self:SetLowDetail(services.State.LowDetail == true, true)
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
    self.HideSecrets = nil
    if self.Destroyed then return end
    self.Destroyed = true
    local scanner = self.Services.Scanner
    if scanner then
        if scanner.onMatches then scanner.onMatches(nil) end
        scanner.onCoverage, scanner.onMatches = nil, nil
    end
    local ok, reason = self.Graphics:Stop()
    if not ok then
        local graphics = self.Graphics
        warn("Low detail cleanup will retry", reason)
        task.defer(function()
            local restored, err = graphics:Stop()
            if not restored then warn("Low detail cleanup incomplete", err) end
        end)
    end
    if self.Root.Parent then
        self.Backdrop.Visible, self.Restore.Visible = false, false
        self.StopHop.Visible, self.ScanStatus.Visible = false, false
        if self.MatchBanner then self.MatchBanner.Visible = false end
        if self.Root.DisplayOrder == self.Raised then self.Root.DisplayOrder = self.NormalOrder end
        self.Root:SetAttribute("LowDetailActive", nil)
    end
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

function Window:RulesChanged()
    local app = self.Services
    local reason = Targets.pauseIfInvalid(app.State)
    if app.Scanner then app.Scanner:setState(app.State) end
    if reason then app.Toasts:Push("Auto hop turned off. " .. reason) end
    self:SetDirty(true)
    self:Refresh()
end

function Window:_graphicsFailure(err)
    self.Services.LowDetail, self.Services.State.LowDetail = false, false
    warn("Low detail change failed", err)
    self:Refresh()
    if self.Selected == "Settings" then self:SelectTab("Settings") end
    self.Services.Toasts:Push(self.Graphics:Pending()
        and "Some effects could not be restored. Select Retry restore."
        or "Low detail unavailable. Changes rolled back.")
end

function Window:SuspendGraphics(suspended)
    if self.Destroyed or self.Suspended == suspended then return end
    self.Suspended = suspended
    self:SetLowDetail(self.Services.State.LowDetail, true)
end

function Window:SetLowDetail(value, loading)
    if self.Destroyed then return end
    local ok, reason = self.Graphics:Set(value and not self.Suspended)
    if not ok then
        self:_graphicsFailure(reason)
        return
    end
    self.Services.LowDetail = value
    self.Services.State.LowDetail = value
    if not loading then self:SetDirty(true) end
    self:Refresh()
    if not loading and not self.Suspended then
        if value then
            local effects, shadows, lowest = self.Graphics:Status()
            self.Services.Toasts:Push(("%s / %d effects paused / %s"):format(
                lowest and "Quality 1" or "Quality unavailable", effects,
                shadows and "Shadows paused" or "Shadows already off"))
        else
            self.Services.Toasts:Push("Low detail off. Graphics restored.")
        end
    end
end

function Window:ShowMatches(matches)
    -- The scan is sorted by unit price. Keep the latest full list for View all.
    if not self.Services.State.HopEnabled or (matches and #matches == 0) then matches = nil end
    self.Matches = matches
    local count = self.Matches and #self.Matches or 0
    local summary = count > 0 and ("Hop paused  •  %d %s"):format(count, count == 1 and "match" or "matches") or nil
    if summary then self.UpdateBanner(summary, self.Matches[1].offer) end
    if self.MatchSummary ~= summary and not self.Destroyed then
        self.MatchSummary = summary
        self:_refreshHopStatus()
    end
end

function Window:ShowCoverage(coverage)
    local text = "Waiting for booths..."
    local detail
    if coverage and coverage.unreadable then
        local count = coverage.total > 0 and ("%d/%d read  •  "):format(coverage.readable or coverage.ready, coverage.total) or ""
        text = count .. (coverage.reason or "No listing data")
        detail = "0 offers, retrying"
    elseif coverage and coverage.complete then
        text = ("%d/%d booths  •  %d offers"):format(coverage.ready, coverage.total, coverage.offers)
    elseif coverage then
        text = "No booths"
        if coverage.total > 0 then
            text = ("%d/%d read  •  %d offers"):format(coverage.readable or coverage.ready, coverage.total, coverage.offers)
            detail = coverage.reason or "Partial scan"
        end
        if coverage.hopIn then
            local countdown = coverage.hopIn == 0 and "Checking" or ("%ds"):format(coverage.hopIn)
            text ..= "  •  " .. countdown
        end
    end
    local color = coverage and coverage.unreadable and colors.Warning
        or coverage and coverage.complete and colors.AccentSoft or colors.Text
    self.ScanStatus.Text, self.ScanStatus.TextColor3 = text, color
    if self.ScanLabel then
        local line = detail and text .. "  /  " .. detail or text
        if self.MatchSummary then line = self.MatchSummary .. "  /  " .. line end
        self.ScanLabel.Text = Targets.blockReason(self.Services.State) or line
        self.ScanLabel.TextColor3 = color
    end
end

function Window:_refreshHopStatus()
    local top = self.Compact and 60 or 12
    local visible = self.Services.State.HopEnabled and self.Services.Minimized == true
    self.StopHop.Visible = visible
    self.StopHop.Position = UDim2.new(0.5, 0, 0, top)
    self.ScanStatus.Visible = visible
    self.ScanStatus.Position = UDim2.new(0.5, 0, 0, top + 50)
    self:ShowCoverage(self.Services.Scanner and self.Services.Scanner.coverage)
    local nextY = top + (visible and 86 or 0)
    if self.MatchBanner then
        self.MatchBanner.Visible = visible and self.Matches ~= nil
        self.MatchBanner.Position = UDim2.new(0.5, 0, 0, nextY)
        if self.MatchBanner.Visible then nextY += self.MatchBanner.Size.Y.Offset + 8 end
    end
    self.Restore.Position = UDim2.new(0.5, 0, 0, nextY)
end

function Window:Refresh()
    if self.Services.Minimized and self.HideSecrets then self.HideSecrets() end
    local items = self.Services.State.Items
    local enabled = 0
    for _, item in ipairs(items) do
        if item.enabled ~= false then enabled += 1 end
    end
    local state = self.Services.State
    self.Summary.Text = ("%d of %d enabled"):format(enabled, #items)
    local cap = state.SessionCap == 0 and "None" or Layout.Amount(state.SessionCap)
    self.Limit.Text = cap
    self.Reserve.Text = Layout.Amount(state.Reserve)
    if self.Compact then
        self.Summary.Text = ("%d/%d enabled  /  Limit: %s"):format(enabled, #items, cap)
    elseif not self.Budget.Visible then
        self.Summary.Text ..= "    /    Session limit: " .. cap
    end
    local active = self.Services.LowDetail and not self.Suspended
    self.Backdrop.Visible = active
    self.Restore.Visible = active and self.Services.Minimized == true
    self:_refreshHopStatus()
    if active and not self.Raised then
        self.NormalOrder = self.Root.DisplayOrder
        self.Raised = math.max(100, self.NormalOrder)
        self.Root.DisplayOrder = self.Raised
    elseif not active and self.Raised then
        if self.Root.DisplayOrder == self.Raised then self.Root.DisplayOrder = self.NormalOrder end
        self.Raised = nil
    end
    if self.Graphics:Pending() or self.Suspended then
        self.Root:SetAttribute("LowDetailActive", nil)
    else
        self.Root:SetAttribute("LowDetailActive", active)
    end
    self.Frame.BackgroundTransparency = self.Services.LowDetail and 0 or 0.045
    self.Summary.TextSize = self.Compact and 11 or 12
    self.Summary.Size = UDim2.new(1, self.Compact and -112 or -148, 1, 0)
    self.Detail.Size = UDim2.fromOffset(self.Compact and 108 or 135, 34)
    self.Detail.TextSize = self.Compact and 11 or 13
    self.Detail.Text = self.Graphics:Pending() and "Retry restore" or self.Services.LowDetail and "Low detail: On" or "Low detail: Off"
    self.Detail.TextColor3 = self.Services.LowDetail and colors.Success or colors.Muted
end

function Window:Arrange()
    local count = 0
    for _ in pairs(self.Tabs) do count += 1 end
    for _, tab in pairs(self.Tabs) do
        tab.Button.Size = self.Wide and UDim2.new(1, 0, 0, 42) or UDim2.new(1 / count, -6, 0, 42)
        tab.Button.TextSize = self.Wide and 14 or self.Compact and 11 or 13
        tab.Button.TextXAlignment = self.Wide and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
        tab.Padding.PaddingLeft = UDim.new(0, self.Wide and 39 or 0)
        tab.Padding.PaddingBottom = UDim.new(0, self.Wide and 0 or 3)
        tab.Button.TextYAlignment = self.Wide and Enum.TextYAlignment.Center or Enum.TextYAlignment.Bottom
        tab.Icon.Position = self.Wide and UDim2.fromOffset(-29, 0) or UDim2.new(0.5, -11, 0, 0)
        tab.Icon.Size = self.Wide and UDim2.new(0, 22, 1, 0) or UDim2.fromOffset(22, 22)
        tab.Icon.TextSize = self.Wide and 18 or 16
    end
end

local icons = { Items = 0x25C7, Sniping = 0x25CE, Budget = 0x25A4, Presets = 0x2606, Settings = 0x2699 }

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
    local icon = Layout.Text(button, utf8.char(icons[name] or 0x2022), 18, colors.Muted)
    icon.Position = UDim2.fromOffset(-29, 0)
    icon.Size = UDim2.new(0, 22, 1, 0)
    icon.TextXAlignment = Enum.TextXAlignment.Center
    local line = Layout.Row(button, 3)
    line.Size = UDim2.new(0, 3, 1, -16)
    line.Position = UDim2.fromOffset(0, 8)
    line.BackgroundTransparency = 0
    line.BackgroundColor3 = colors.Accent
    Layout.Round(line, 2)
    button.Activated:Connect(function()
        if self.Selected ~= name then self:SelectTab(name) end
    end)
    self.Tabs[name] = { Button = button, Icon = icon, Line = line, Padding = padding, Mount = mount }
    self:Arrange()
end

-- UI polling is scoped to the current view. A read may yield across a tab
-- change, so the callback must check current() again before touching widgets.
function Window:Poll(view, refresh)
    local function current()
        return not self.Destroyed and view.Parent ~= nil and not self.Services.Minimized
    end
    local busy = false
    local function tick()
        if busy or not current() then return end
        busy = true
        local ok, err = pcall(refresh, current)
        busy = false
        if not ok then warn("Could not refresh view", err) end
    end
    task.spawn(function()
        while view.Parent and not self.Destroyed do
            tick()
            task.wait(3)
        end
    end)
    return tick
end

function Window:SelectTab(name)
    self.HideSecrets = nil
    local tab = assert(self.Tabs[name], name)
    local switching = self.Selected and self.Selected ~= name
    self.OnHopStopped, self.ScanLabel = nil, nil
    self.Selected = name
    self.PageName.Text = name
    self.Save.Visible = name ~= "Presets" and not (name == "Items" and (self.Services.ItemDraft or self.Services.TierDraft))
    self.Profile.Size = UDim2.new(1, -428, 1, 0)
    self.Profile.Position = UDim2.fromOffset(204, 0)
    if self.Wide then
        self.Profile.Position = UDim2.new(1, -364, 0, 0)
        self.Profile.Size = UDim2.fromOffset(140, 58)
    end
    for tabName, item in pairs(self.Tabs) do
        local selected = tabName == name
        item.Line.Visible = selected and not self.Wide
        item.Icon.TextColor3 = selected and colors.Accent or colors.Muted
        item.Button.BackgroundTransparency = selected and 0.14 or 1
        item.Button.TextColor3 = selected and colors.Accent or colors.Muted
    end
    self:Refresh()
    self.Content:ClearAllChildren()
    tab.Mount(self.Content, self.Services)
    if switching and not self.Services.LowDetail and not GuiService.ReducedMotionEnabled then
        self.Content.Position = self.Origin + UDim2.fromOffset(0, 7)
        TweenService:Create(self.Content, TweenInfo.new(0.18, Enum.EasingStyle.Quart), { Position = self.Origin }):Play()
    end
end

return Window
