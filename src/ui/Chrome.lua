local Runtime = _G.IceylandsLoader
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Badges = Runtime.LoadModule("src/ui/Badges.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local Targets = Runtime.LoadModule("src/core/Targets.lua")
local Assets = Runtime.LoadModule("src/shared/Assets.lua")
local Chrome = {}

local function light(parent, color, transparency)
    local image = Instance.new("ImageLabel")
    image.BackgroundTransparency = 1
    image.Name = "Light"
    image.ImageColor3, image.ImageTransparency = color, transparency
    image.ZIndex = 0
    image.Parent = parent
    return image
end

local function surface(parent, name)
    local box = Layout.Round(Layout.Row(parent, 0), 20)
    box.Name = name
    box.BackgroundColor3 = colors.Chrome
    box.BackgroundTransparency = 0
    return box
end

local function quickControls(rail, window, app)
    local box = Layout.Row(rail, 136)
    box.Size = UDim2.new(1, -30, 0, 136)
    Frost.line(box, 0)
    local heading = Layout.Text(box, "QUICK CONTROLS", 11, colors.Muted, true)
    heading.Position, heading.Size = UDim2.fromOffset(10, 19), UDim2.new(1, -14, 0, 26)
    local function quick(y, key, title, icon)
        local row = Layout.Row(box, 42)
        row.Position = UDim2.fromOffset(0, y)
        Frost.icon(row, icon, 17, 9)
        local text = Layout.Text(row, title, 13, colors.Text, true)
        text.Position, text.Size = UDim2.fromOffset(36, 0), UDim2.new(1, -92, 1, 0)
        local button, set = Components.Switch(row, app.State[key], function(value)
            if value and key == "HopEnabled" then
                local reason = Targets.blockReason(app.State)
                if reason then app.Toasts:Push(reason) return false end
            end
            app.State[key] = value
            window:RulesChanged()
            if window.SyncAutomation then window.SyncAutomation() end
            return false
        end, app)
        button.Name = "Quick" .. key
        return set
    end
    local hop = quick(50, "HopEnabled", "Auto hop", "Hop")
    local buy = quick(94, "AutoBuy", "Auto buy", "Cart")
    window.SyncQuick = function()
        hop(app.State.HopEnabled)
        buy(app.State.AutoBuy)
    end
    return box
end

function Chrome.mount(window, frame, name, onAlerts)
    local app = window.Services
    local wash = light(frame, Color3.fromRGB(32, 59, 89), 0.14)
    wash.ImageRectOffset, wash.ImageRectSize = Vector2.new(0, 157), Vector2.new(256, 99)
    local rail = surface(frame, "Sidebar")
    local quick = quickControls(rail, window, app)
    local cap = Layout.Row(rail, 20)
    cap.Name = "RailCap"
    cap.BackgroundColor3, cap.BackgroundTransparency = colors.Chrome, 0
    cap.ZIndex = 0
    local edge = Frost.line(rail, 0)
    local bar = surface(frame, "WindowHeader")
    bar.ZIndex = 2
    local strap = Layout.Row(bar, 25)
    strap.AnchorPoint = Vector2.new(0, 1)
    strap.Position = UDim2.fromScale(0, 1)
    strap.BackgroundColor3, strap.BackgroundTransparency = colors.Chrome, 0
    local divider = Frost.line(bar, 0)
    divider.Position = UDim2.new(0, 0, 1, -1)
    local logo = Frost.icon(bar, "Snow", 34, 24, colors.Accent)
    local glow = light(bar, colors.Accent, 0.79)
    glow.Size = UDim2.fromOffset(62, 62)
    task.spawn(function()
        local ok, url = pcall(Assets.Get, "Radial")
        if ok and url and frame.Parent then
            wash.Image, glow.Image = url, url
        end
    end)
    local title = Layout.Text(bar, name, 23, colors.Text, true)
    title.Font = Enum.Font.GothamBlack
    local scan = Layout.Row(bar, 30)
    local dot = Layout.Round(Layout.Row(scan, 8), 4)
    dot.Size, dot.Position = UDim2.fromOffset(8, 8), UDim2.fromOffset(0, 11)
    dot.BackgroundTransparency = 0
    local status = Layout.Text(scan, "", 13, colors.Success, true)
    status.Position, status.Size = UDim2.fromOffset(16, 0), UDim2.fromOffset(78, 30)
    local progress = Layout.Text(scan, "", 13, colors.Muted, true)
    progress.Position, progress.Size = UDim2.fromOffset(108, 0), UDim2.new(1, -108, 1, 0)
    window.DrawScan = function(coverage, message, warning)
        local loading = not coverage or coverage.unreadable or coverage.missingFolder
        local matches = window.Matches and #window.Matches or 0
        local idle = not app.Scanner or Targets.blockReason(app.State) ~= nil
        status.Text = warning and "Paused" or idle and "Idle" or matches > 0 and ("%d found"):format(matches)
            or loading and "Waiting" or "Scanning"
        status.TextColor3 = warning and colors.Warning or idle and colors.Muted
            or loading and colors.Warning or colors.Success
        dot.BackgroundColor3 = status.TextColor3
        progress.Text = app.Scanner and message or "No active scan"
    end
    local wallet = Layout.Round(Layout.Row(bar, 36), 18)
    wallet.BackgroundColor3, wallet.BackgroundTransparency = colors.Panel, 0
    Frost.border(wallet)
    local gem = Layout.Row(wallet, 21)
    gem.Position, gem.Size = UDim2.new(0, 10, 0.5, -10), UDim2.fromOffset(21, 21)
    Badges.mount(gem, "Gem")
    local balance = Layout.Text(wallet, "—", 14, colors.Text, true)
    balance.Name = "GemBalance"
    balance.Size, balance.Position = UDim2.new(1, -38, 1, 0), UDim2.fromOffset(33, 0)
    balance.TextXAlignment = Enum.TextXAlignment.Center
    window:Poll(bar, function(current)
        if not app.Wallet then return end
        local ok, amount = pcall(app.Wallet.read)
        if not current() then return end
        if not ok or type(amount) ~= "number" then balance.Text = "—" return end
        local unit = amount >= 1e9 and 1e9 or amount >= 1e6 and 1e6 or amount >= 1e3 and 1e3 or 1
        local suffix = ({ [1e9] = "B", [1e6] = "M", [1e3] = "K" })[unit] or ""
        balance.Text = tostring(math.floor(amount / unit * 100) / 100) .. suffix
    end)
    local alerts = Layout.Action(bar, "!", 36, 88, onAlerts)
    alerts.Name, alerts.BackgroundTransparency = "Alerts", 1
    Frost.icon(alerts, "Bell", 21, 7, colors.Muted, alerts)
    local unread = Layout.Round(Layout.Row(alerts, 8), 4)
    unread.Position, unread.Size = UDim2.fromOffset(22, 3), UDim2.fromOffset(8, 8)
    unread.BackgroundColor3, unread.BackgroundTransparency, unread.Visible = colors.Accent, 0, false
    window.AlertDot = unread
    local sep = Frost.line(bar, 0)
    sep.Position, sep.Size = UDim2.new(1, -74, 0, 25), UDim2.fromOffset(1, 24)
    local minimize = Layout.Action(bar, "—", 36, 26, function() window:Toggle() end)
    minimize.BackgroundTransparency = 1
    Frost.icon(minimize, "Minus", 21, 7, colors.Muted, minimize)
    local presets = Layout.Row(rail, 94)
    presets.Position, presets.Size = UDim2.new(0, 15, 1, -113), UDim2.new(1, -30, 0, 94)
    local profile = Layout.Action(presets, "", 1, 0, function() window:SelectTab("Presets") end)
    profile.BackgroundTransparency = 1
    profile.Position, profile.Size = UDim2.new(1, 0, 0, 22), UDim2.new(1, 0, 0, 40)
    Frost.icon(profile, "Presets", 17, 10)
    Frost.icon(profile, "Selector", 14, 154)
    window.Profile = Layout.Text(profile, "", 14, colors.Text, true)
    window.Profile.Position, window.Profile.Size = UDim2.fromOffset(36, 0), UDim2.new(1, -64, 1, 0)
    local save = Layout.Action(presets, "Save preset", 180, 0, function()
        local ok, message = app.Config:Save(app.Config.Active, app.State)
        if ok then window:SetDirty(false) end
        app.Toasts:PresetResult(ok, message, app.Config.Active, #app.State.Items)
    end)
    Frost.action(save, "Save", 33)
    Frost.border(save)
    save.Position = UDim2.new(1, 0, 0, 73)
    window.Save = save
    window:SetDirty(false)
    local tabArea = Layout.Row(rail, 42)
    local tabs = Instance.new("UIListLayout", tabArea)
    tabs.SortOrder = Enum.SortOrder.LayoutOrder
    window.TabArea, window.Navigation, window.Rail = tabArea, tabs, rail
    local content = Layout.Row(frame, 0)
    window.Content = content
    app.Measure = function(size)
        local phone = size.X < 620
        local width = phone and math.max(360, size.X) or math.clamp(size.X - 48, 590, 1160)
        local height = phone and math.max(610, size.Y) or math.clamp(size.Y - 56, 508, 790)
        local wide = width >= 850
        local short = height < 655
        local changed = window.Width ~= width or window.Height ~= height
        window.Width, window.Height = width, height
        window.Wide, window.Compact, window.Short = wide, phone, short
        window.Split = width >= 1050
        local top = phone and 92 or short and 60 or 74
        local left, pad = wide and 210 or 0, phone and 14 or 30
        local y = top + (phone and 14 or short and 14 or 26)
        bar.Size = UDim2.new(1, 0, 0, top)
        wash.Position = UDim2.fromOffset(left, top)
        wash.Size = UDim2.new(1, -left, 0, math.floor(height * 0.45))
        glow.Position = UDim2.fromOffset(phone and -7 or 10, phone and 0 or top / 2 - 31)
        logo.Position, logo.Size = UDim2.fromOffset(phone and 11 or 24, phone and 17 or (top-34)/2),
            UDim2.fromOffset(phone and 26 or 34, phone and 26 or 34)
        title.Position = UDim2.fromOffset(phone and 45 or 70, 0)
        title.Size, title.TextSize = UDim2.fromOffset(128, phone and 60 or top), phone and 18 or 22
        scan.Position = phone and UDim2.new(0.5, -117, 0, 60) or UDim2.fromOffset(wide and 240 or 187, (top-30)/2)
        scan.Size = UDim2.fromOffset(phone and 260 or width - (wide and 490 or 412), 30)
        status.TextSize, progress.TextSize = phone and 11 or 13, phone and 11 or 13
        progress.Position = UDim2.fromOffset(phone and 78 or 108, 0)
        progress.Size = UDim2.new(1, phone and -78 or -108, 1, 0)
        local cy = phone and 30 or top/2
        progress.Visible = phone or width >= 718
        wallet.Size = UDim2.fromOffset(phone and 86 or 106, phone and 30 or 36)
        wallet.Position = UDim2.new(1, phone and -176 or -241, 0, cy - wallet.Size.Y.Offset/2)
        balance.TextSize = phone and 11 or 14
        alerts.Position, minimize.Position = UDim2.new(1, phone and -48 or -88, 0, cy), UDim2.new(1, phone and -9 or -26, 0, cy)
        sep.Visible = not phone
        rail.Position = wide and UDim2.fromOffset(0, top) or UDim2.new(0, 0, 1, -65)
        rail.Size = wide and UDim2.new(0, left, 1, -top) or UDim2.new(1, 0, 0, 65)
        edge.Size = wide and UDim2.new(0, 1, 1, 0) or UDim2.new(1, 0, 0, 1)
        edge.Position = wide and UDim2.new(1, -1, 0, 0) or UDim2.fromOffset(0, 0)
        presets.Visible = wide
        quick.Visible = wide and app.SnipingTab ~= nil and height >= 560
        quick.Position = UDim2.fromOffset(15, short and 226 or 308)
        tabArea.Position = wide and UDim2.fromOffset(15, short and 8 or 25) or UDim2.fromOffset(4, 6)
        tabArea.Size = wide and UDim2.new(1, -30, 0, short and 212 or 268) or UDim2.new(1, -8, 0, 53)
        tabs.Padding = UDim.new(0, wide and not short and 6 or 2)
        tabs.FillDirection = wide and Enum.FillDirection.Vertical or Enum.FillDirection.Horizontal
        window.Origin = UDim2.fromOffset(left + pad, y)
        window.InnerWidth = width - left - 2*pad
        content.Position = window.Origin
        content.Size = UDim2.new(1, -left - 2*pad, 1, -y - (wide and 0 or 65))
        window:Arrange()
        if changed and window.Selected then window:SelectTab(window.Selected) end
        return width, height
    end
    return bar
end

return Chrome
