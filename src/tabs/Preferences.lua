local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local AlertSettings = Runtime.LoadModule("src/ui/AlertSettings.lua")
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local Badges = Runtime.LoadModule("src/ui/Badges.lua")
local Preferences = {}

local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local gems = Layout.Amount

local function sessionSummary(list, services)
    local state = services.State
    local function amount(label, big)
        local row = Layout.Row(list, big and 46 or 42)
        local title = Layout.Text(row, label, 14, colors.Text, true)
        title.Size = UDim2.new(1, -130, 1, 0)
        local gem = Layout.Row(row, big and 30 or 20)
        gem.Size = UDim2.fromOffset(big and 32 or 20, big and 30 or 20)
        gem.Position = big and UDim2.fromOffset(0, 8) or UDim2.new(1, -122, 0, 11)
        Badges.mount(gem, "Gem")
        local value = Layout.Text(row, "—", big and 31 or 15, colors.Text, true)
        value.Position = big and UDim2.fromOffset(42, 0) or UDim2.new(1, -96, 0, 0)
        value.Size = big and UDim2.new(1, -42, 1, 0) or UDim2.new(0, 96, 1, 0)
        return value
    end
    local balance = amount("", true)
    Layout.Text(Layout.Row(list, 22), "Gem balance", 13, colors.Muted, true)
    local meter = Layout.Round(Layout.Row(list, 7), 4)
    meter.BackgroundColor3, meter.BackgroundTransparency = colors.Stroke, 0
    local fill = Layout.Round(Layout.Row(meter, 7), 4)
    fill.BackgroundColor3, fill.BackgroundTransparency = colors.Accent, 0
    local spent = amount("Spent")
    Frost.line(list, 0)
    local available = amount("Available to spend")
    local scanner = services.Scanner
    local status = Layout.Text(Layout.Row(list, 40), "", 12, colors.Warning)
    status.TextWrapped = true
    local function renderBalance(current)
        status.Text = scanner and (scanner.session:blocked(state.SessionCap) or scanner.lastWarning) or ""
        status.Parent.Visible = status.Text ~= ""
        local ok, value = pcall(function() return services.Wallet and services.Wallet.read() end)
        if not current() then return end
        local sessionSpend = scanner and scanner.sessionSpend or 0
        local remaining = state.SessionCap > 0 and state.SessionCap - sessionSpend or math.huge
        local floor = state.BalanceCycle and Presets.balanceFloor(state) or state.Reserve
        fill.Size = UDim2.new(state.SessionCap > 0 and math.clamp(sessionSpend / state.SessionCap, 0, 1) or 0, 0, 0, 7)
        spent.Text = gems(sessionSpend)
        balance.Text = ok and value and gems(value) or "—"
        available.Text = ok and value and gems(math.max(0, math.min(remaining, value - floor))) or "—"
    end
    local refreshBalance = services.Window:Poll(list, renderBalance)
    if not scanner then return refreshBalance end
    local reset = Layout.Row(list, 52)
    local hint = Layout.Text(reset, "Check your balance before clearing the session total.", 12, colors.Muted)
    hint.Size = UDim2.new(1, -148, 1, 0)
    hint.TextWrapped = true
    local confirmUntil, button = 0, nil
    button = Layout.Action(reset, "New session", 140, 0, function()
        if state.AutoBuy then
            services.Toasts:Push("Turn off Auto buy first.")
            return
        end
        if os.clock() >= confirmUntil then
            confirmUntil = os.clock() + 8
            button.Text = "Confirm reset"
            task.delay(8, function()
                if button.Parent and os.clock() >= confirmUntil then button.Text = "New session" end
            end)
            return
        end
        confirmUntil, button.Text = 0, "New session"
        local ok, message = scanner:resetSession()
        services.Toasts:Push(ok and "New spending session started" or message)
        services.Window:Refresh()
        refreshBalance()
    end)

    return refreshBalance
end

function Preferences.Budget(page, app)
    local _, left, right = Frost.page(page, app.Window, "Budget")
    local state = app.State
    local refresh = sessionSummary(Frost.panel(left, "Current session", app.Window.Compact), app)
    local list = Frost.panel(right, "Spending limits", app.Window.Compact)
    local reserve = Components.StackedField(list, "Minimum gem reserve", gems(state.Reserve), "100M")
    Layout.Text(Layout.Row(list, 26), "Always keep this much in your balance.", 12, colors.Muted)
    local cap = Components.StackedField(list, "Maximum session spending", gems(state.SessionCap), "800M")
    Layout.Text(Layout.Row(list, 26), "Use 0 for no session limit.", 12, colors.Muted)
    local cycle = Frost.panel(left, "Balance cycle", app.Window.Compact)
    local _, setCycle, hint = Components.Toggle(cycle, "Switch by balance", "", state.BalanceCycle, function(value)
        return app.Window:SetAutomation("BalanceCycle", value, true)
    end, app)
    local low = Components.StackedField(cycle, "Sell at or below", gems(state.SellAt), "100M")
    local high = Components.StackedField(cycle, "Buy again at", gems(state.BuyAt), "10B")
    Components.Slider(cycle, "No sales timeout (min)", "", 0, Presets.Limits.NoSaleMinutes[2],
        state.NoSaleMinutes, function(value)
            state.NoSaleMinutes = value
            app.Window:AutoSave("NoSaleMinutes")
        end, 1, tostring, true)
    local help = Layout.Text(Layout.Row(cycle, 64),
        "Above the floor, buying resumes when priced stock runs out or sales stall. Each sale resets the timeout. Set 0 to disable it.",
        12, colors.Muted)
    help.TextWrapped = true
    local function sync()
        setCycle(state.BalanceCycle)
        local floor = Presets.balanceFloor(state)
        if not state.BalanceCycle then
            hint.Text = "Uses your gem balance instead of the timed cycle."
        elseif not state.SellEnabled then
            hint.Text = "Buying  •  Keeping at least " .. gems(floor) .. " gems."
        else
            local current = app.Wallet.read()
            if not current then
                hint.Text = "Selling  •  Waiting for gem balance."
            elseif current <= floor then
                hint.Text = "Selling  •  Buying paused at the " .. gems(floor) .. " floor."
            elseif state.SessionCap > 0 and app.Scanner and app.Scanner.sessionSpend >= state.SessionCap then
                hint.Text = "Selling  •  Session spending limit reached."
            else
                hint.Text = "Selling  •  Buy again at " .. gems(state.BuyAt) .. "."
            end
        end
    end
    app.Window.SyncAutomation = sync
    app.Window:Poll(cycle, sync)
    local function amount(text, key)
        local range = Presets.Limits[key]
        local value = text == "0" and 0 or Presets.Gems(text)
        if value and value <= range[2] and value % range[3] == 0 then return value end
    end
    local function bind(input, key)
        input.FocusLost:Connect(function()
            if state ~= app.State then return end
            local value = amount(input.Text, key)
            input.Text = gems(value or state[key])
            if not value then
                app.Toasts:Push("Use steps of 1,000 gems.")
            elseif value ~= state[key] then
                local previous = state[key]
                state[key] = value
                if state.BalanceCycle and state.BuyAt <= Presets.balanceFloor(state) then
                    state[key], input.Text = previous, gems(previous)
                    app.Toasts:Push("Buy again at must be above the sell threshold and reserve.")
                    return
                end
                app.Window:RulesChanged(key)
                if refresh then refresh() end
            end
        end)
    end
    bind(cap, "SessionCap")
    bind(reserve, "Reserve")
    bind(low, "SellAt")
    bind(high, "BuyAt")
end

local function windowControls(parent, services)
    local window = services.Window
    Components.Keybind(parent, "Toggle UI key", "Open or minimize.", services.State.ToggleKey, function(value)
        services.State.ToggleKey = value
        window:SetHotkey(value)
        window:AutoSave("ToggleKey")
    end, function(enabled)
        window:SetHotkeyCapture(enabled)
    end)
    Components.Button(parent, "Close Iceylands", "Remove UI and hotkey.", "Remove UI", services.Destroy, "danger")
end

local function alerts(list, app)
    Components.Toggle(list, "Alert sounds", "Play a tone when an alert appears.", app.State.ToastSounds, function(value)
        app.State.ToastSounds = value
        app.Window:AutoSave("ToastSounds")
    end, app)
    local sample = Layout.Row(list, 42)
    local menu = Layout.Row(list, #Presets.AlertTones * 40)
    menu.Visible = false
    local arrow
    local tone = Layout.Action(sample, "", 1, 138, function()
        menu.Visible = not menu.Visible
        arrow.Rotation = menu.Visible and 180 or 0
    end)
    tone.Name = "ToneDropdown"
    tone.Size = UDim2.new(1, -138, 0, 34)
    -- Draw the indicator without relying on glyph coverage in the UI font.
    arrow = Instance.new("Frame", tone)
    arrow.Name, arrow.BackgroundTransparency = "Chevron", 1
    arrow.Size, arrow.Position = UDim2.fromOffset(14, 10), UDim2.new(1, -25, 0.5, -5)
    for _, direction in ipairs({ -1, 1 }) do
        local line = Instance.new("Frame", arrow)
        line.BorderSizePixel, line.BackgroundColor3 = 0, colors.Accent
        line.Size, line.Position = UDim2.fromOffset(9, 2), UDim2.fromOffset(2.5 + direction * 3, 4)
        line.Rotation = -direction * 42
        Layout.Round(line, 1)
    end
    local function selectTone(name)
        tone.Text = name
        arrow.Rotation = 0
        menu.Visible = false
        if app.State.AlertTone ~= name then
            app.State.AlertTone = name
            app.Window:AutoSave("AlertTone")
        end
    end
    selectTone(app.State.AlertTone or Presets.AlertTones[1])
    for i, name in ipairs(Presets.AlertTones) do
        local option = Layout.Action(menu, name, 1, 138, function() selectTone(name) end)
        option.Size = tone.Size
        option.Position = UDim2.new(1, -138, 0, i * 40 - 20)
    end
    local play = Layout.Action(sample, "Play sound", 130, 0, function()
        app.Toasts:PlayAlertSound()
    end)
    Frost.action(play, "Bell", 12)
    Frost.line(list, 0)
    local range = Presets.Limits.ToastDuration
    Components.Slider(list, "Alert duration", "Seconds on screen", range[1], range[2], app.State.ToastDuration, function(value)
        app.State.ToastDuration = value
        app.Window:AutoSave("ToastDuration")
    end)
end

function Preferences.Settings(page, app)
    local _, left, right = Frost.page(page, app.Window, "Settings")
    local display = Frost.panel(left, "Display", app.Window.Compact)
    Components.Toggle(display, "Low detail mode", "Hide scenery and lower graphics.", app.LowDetail, function(value)
        app.Window:SetLowDetail(value)
        app.Window:SelectTab("Settings")
        return false
    end, app)
    Frost.line(display, 0)
    Components.Toggle(display, "Motion", "Transitions, snowfall and snow trail.", app.State.Motion ~= false, function(value)
        app.State.Motion = value
        app.Window:AutoSave("Motion")
        app.Window:Refresh()
    end, app)
    Frost.line(display, 0)
    windowControls(display, app)
    if app.SnipingTab then
        local startup = Frost.panel(left, "Server changes", app.Window.Compact)
        local hint = app.QueueRelaunch and "Only runs when you switch servers. Won't run when you reopen Roblox."
            or "Unavailable in this client."
        Components.Toggle(startup, "Auto-execute", hint, app.AutoExecute == true, function(value)
            if value and not app.QueueRelaunch then return false end
            local ok, err = app.Config:SaveStartup(value)
            if not ok then app.Toasts:Push(err) return false end
            app.AutoExecute = value
        end, app)
    end
    local list = Frost.panel(right, "Notifications", app.Window.Compact)
    if not app.Webhooks then return alerts(list, app) end
    local body
    local function switch(tab)
        if app.Window.HideSecrets then
            app.Window.HideSecrets()
            app.Window.HideSecrets = nil
        end
        if body then body:Destroy() end
        body = Frost.stack(list, 8)
        body.Name = "SectionPanel"
        app.NotificationTab = tab
        if tab == "Webhooks" then
            AlertSettings.webhooks(body, app, function() switch(tab) end)
        else
            alerts(body, app)
        end
    end
    local current = app.NotificationTab or "Alerts"
    Components.Segments(list, { "Alerts", "Webhooks" }, current, switch)
    switch(current)
end

return Preferences
