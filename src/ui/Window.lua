local UserInputService = game:GetService("UserInputService")
local Runtime = _G.IceylandsLoader
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local AlertSettings = Runtime.LoadModule("src/ui/AlertSettings.lua")
local Chrome = Runtime.LoadModule("src/ui/Chrome.lua")
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local MatchFeedback = Runtime.LoadModule("src/ui/MatchFeedback.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Theme.Colors
local Snowflake = Runtime.LoadModule("src/ui/Snowflake.lua")
local FloatingWindow = Runtime.LoadModule("src/ui/FloatingWindow.lua")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local Constants = Runtime.LoadModule("src/shared/Constants.lua")

local LowDetail = Runtime.LoadModule("src/core/LowDetail.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local Targets = Runtime.LoadModule("src/core/Targets.lua")
local TradeCycle = Runtime.LoadModule("src/core/TradeCycle.lua")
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
        self:RulesChanged("HopEnabled")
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
    frame.BackgroundTransparency = 0
    Layout.Round(frame, 20)
    Frost.border(frame)
    self.Frame = frame
    local header = Chrome.mount(self, frame, Constants.Name, function()
        self:SelectTab("Settings")
        AlertSettings.history(self.Content, services)
    end)
    self.Snow = Snowflake.background(frame)
    self.MotionConnection = GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(function()
        self:_refreshSnow()
    end)
    self.Toggle = FloatingWindow.attach(root, frame, header, services)
    root.Destroying:Once(function() self:Destroy() end)
    frame.Destroying:Once(function() self:Destroy() end)
    self:SetLowDetail(services.State.LowDetail == true, true)
    if services.Selling then
        task.spawn(function()
            local lastError
            while not self.Destroyed do
                local ok, err = pcall(self.RefreshSelling, self)
                if not ok and err ~= lastError then warn("Could not refresh Auto Sell", err) end
                lastError = err
                task.wait(0.5)
            end
        end)
    end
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
    self.MotionConnection:Disconnect()
    self.Snow:destroy()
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
    self.Profile.Text = self.Services.Config.Active .. (dirty and " *" or "")
    self.Profile.TextColor3 = dirty and colors.Warning or colors.Text
    self.Save.BackgroundColor3 = dirty and colors.Accent or colors.PanelLight
    self.Save.TextColor3 = dirty and colors.Black or colors.Text
    self.Save:FindFirstChild("SaveIcon").ImageColor3 = self.Save.TextColor3
end

function Window:SetAutomation(key, enabled, quick)
    local app = self.Services
    local reason = TradeCycle.change(app, key, enabled, os.time())
    if reason then app.Toasts:Push(reason) return false end
    if app.Selling then app.Selling:setState(app.State) end
    self:RulesChanged(quick and key or nil)
    return true
end

function Window:RefreshSelling()
    local selling = self.Services.Selling
    if self.Destroyed or not selling then return end
    -- Publish history before drawing. A broken or unmounted view must not
    -- swallow the original error or prevent the next listing check.
    while #selling.notices > 0 do
        local text = table.remove(selling.notices, 1)
        self.Services.Toasts:Push(text, nil, nil, nil, "Auto sell")
    end
    if selling.refreshPending then
        selling.refreshPending = false
        self:Refresh()
    end
    if self.DrawSellStatus then self.DrawSellStatus() end
end

function Window:SellRulesChanged()
    local app = self.Services
    if app.Selling then app.Selling:setState(app.State) end
    self:SetDirty(true)
    self:Refresh()
end

function Window:AutoSave(key)
    local app = self.Services
    local ok, message = app.Config:SaveField(app.State, key)
    if not ok then
        self:SetDirty(true)
        app.Toasts:Push(message)
    end
end

function Window:RulesChanged(instantKey)
    local app = self.Services
    Presets.linkSingle(app.State)
    local reason = Targets.pauseIfInvalid(app.State)
    if app.Scanner then app.Scanner:setState(app.State) end
    if reason then app.Toasts:Push("Auto hop turned off. " .. reason) end
    if instantKey then self:AutoSave(instantKey) else self:SetDirty(true) end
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
    if not loading then self:AutoSave("LowDetail") end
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
    local scanner = self.Services.Scanner
    local warning = scanner and (scanner.lastWarning or (scanner.session and scanner.session.warning))
    if warning then
        text = "Paused  •  Check Budget"
    elseif coverage and coverage.unreadable then
        local count = coverage.total > 0 and ("%d/%d read  •  "):format(coverage.readable or coverage.ready, coverage.total) or ""
        text = count .. (coverage.reason or "No listing data")
    elseif coverage and coverage.complete then
        text = ("%d/%d booths  •  %d offers"):format(coverage.ready, coverage.total, coverage.offers)
    elseif coverage then
        text = coverage.missingFolder and "Loading" or "No booths"
        if coverage.total > 0 then
            text = ("%d/%d read  •  %d offers"):format(coverage.readable or coverage.ready, coverage.total, coverage.offers)
        end
        if coverage.hopIn == 0 then
            text = coverage.total > 0 and "Finding server" or text .. "  •  Finding server"
        elseif coverage.hopIn then
            text ..= ("  •  %ds"):format(coverage.hopIn)
        end
    end
    local color = (warning or (coverage and coverage.unreadable)) and colors.Warning
        or coverage and coverage.complete and colors.AccentSoft or colors.Text
    if self.DrawScan then self.DrawScan(coverage, text, warning) end
    self.ScanStatus.Text, self.ScanStatus.TextColor3 = text, color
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

function Window:_refreshSnow()
    if self.Destroyed then return end
    local app = self.Services
    self.Snow:setEnabled(not app.Minimized and Snowflake.motionEnabled(app.State))
end

function Window:Refresh()
    self:_refreshSnow()
    if self.Services.Minimized and self.HideSecrets then self.HideSecrets() end
    self.SyncQuick()
    if self.SyncAutomation then self.SyncAutomation() end
    self.Root:SetAttribute("MotionOff", self.Services.State.Motion == false)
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
end

function Window:Arrange()
    local count = 0
    for _ in pairs(self.Tabs) do count += 1 end
    local tabHeight = self.Short and 40 or 46
    local quick = self.QuickControls
    quick.Visible = false
    if self.Wide then
        local height = count * tabHeight + math.max(0, count - 1) * self.Navigation.Padding.Offset
        self.TabArea.Size = UDim2.new(1, -30, 0, height)
        local y = self.TabArea.Position.Y.Offset + height + 10
        quick.Position = UDim2.fromOffset(15, y)
        quick.Visible = self.Services.SnipingTab ~= nil and y + quick.Size.Y.Offset + 121 <= self.Height + self.Rail.Size.Y.Offset
    end
    for _, tab in pairs(self.Tabs) do
        local side = self.Wide
        tab.Button.Size = side and UDim2.new(1, 0, 0, tabHeight) or UDim2.new(1 / count, -2, 0, 53)
        tab.Button.TextSize = side and 14 or self.Compact and 11 or 13
        tab.Button.TextXAlignment = side and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
        tab.Padding.PaddingLeft = UDim.new(0, side and 49 or 0)
        tab.Padding.PaddingBottom = UDim.new(0, side and 0 or 6)
        tab.Button.TextYAlignment = side and Enum.TextYAlignment.Center or Enum.TextYAlignment.Bottom
        tab.Icon.Position = side and UDim2.new(0, -34, 0.5, -10) or UDim2.new(0.5, -10, 0, 6)
        tab.Line.Position = UDim2.fromOffset(-49, 12)
    end
end

function Window:AddTab(name, _, mount)
    local button = Instance.new("TextButton")
    button.BackgroundColor3 = colors.PanelLight
    button.BackgroundTransparency = 1
    button.Font = Theme.FontBold
    button.Text = name == "Items" and "Watchlist" or name
    button.TextColor3 = colors.Muted
    button.Parent = self.TabArea
    local padding = Instance.new("UIPadding", button)
    Layout.Round(button, 11)
    -- The icon atlas has no dedicated Sell glyph; Cart is the closest match.
    local icon = Frost.icon(button, name == "Sell" and "Cart" or name, 20, 0)
    local line = Layout.Row(button, 3)
    line.Size = UDim2.new(0, 3, 1, -24)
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
    self.OnHopStopped = nil
    local app = self.Services
    if (name == "Sell" or name == "Items") and app.ItemDraft and (app.ItemSell == true) ~= (name == "Sell") then
        app.ItemDraft, app.ItemSource, app.ItemIndex, app.ItemSell = nil, nil, nil, nil
        app.MultiFinish, app.Picking, app.PickerQuery = nil, nil, nil
    end
    if name == "Sell" then app.TierDraft = nil end
    self.Selected = name
    self.SyncAutomation, self.DrawSellStatus = nil, nil
    local editing = (name == "Items" or name == "Sell") and (self.Services.ItemDraft or self.Services.TierDraft)
    self.Save.Visible = not editing
    for tabName, item in pairs(self.Tabs) do
        local selected = tabName == name
        item.Line.Visible = selected and self.Wide
        item.Icon.ImageColor3 = selected and colors.Accent or colors.Muted
        item.Button.BackgroundColor3 = colors.Selected
        item.Button.BackgroundTransparency = selected and 0 or 1
        item.Button.TextColor3 = selected and colors.Accent or colors.Muted
    end
    self:Refresh()
    self.Content.ZIndex = editing and 3 or 1
    -- Opening or closing a drawer rebuilds the page, including its scrolling frame.
    local previous = not switching and self.RuleList
    local offset = previous and previous.CanvasPosition
    local group = previous and previous:GetAttribute("Group")
    self.RuleList = nil
    self.Content:ClearAllChildren()
    tab.Mount(self.Content, self.Services)
    local list = self.RuleList
    if list and offset and offset.Y > 0 and group == list:GetAttribute("Group") then
        list.CanvasPosition = offset
        -- AutomaticCanvasSize can still be zero until the first layout pass.
        if list.CanvasPosition.Y < offset.Y then
            task.spawn(function()
                task.wait()
                if list.Parent then list.CanvasPosition = offset end
            end)
        end
    end
    if switching and self.Services.State.Motion ~= false and not self.Services.LowDetail and not GuiService.ReducedMotionEnabled then
        self.Content.Position = self.Origin + UDim2.fromOffset(0, 7)
        TweenService:Create(self.Content, TweenInfo.new(0.18, Enum.EasingStyle.Quart), { Position = self.Origin }):Play()
    end
end

return Window
