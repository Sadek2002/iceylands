local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local AlertSettings = Runtime.LoadModule("src/ui/AlertSettings.lua")
local Preferences = {}

local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local gems = Layout.Amount

local function sessionSummary(list, services)
    local state = services.State
    local balance = Layout.Text(Layout.Row(list, 32), "", 13, colors.AccentSoft, true)
    balance.TextWrapped = true
    local scanner = services.Scanner
    local status = Layout.Text(Layout.Row(list, 40), "", 12, colors.Warning)
    status.TextWrapped = true
    local function renderBalance(current)
        status.Text = scanner.session:blocked(state.SessionCap) or ""
        status.Parent.Visible = status.Text ~= ""
        local ok, value = pcall(services.Wallet.read)
        if not current() then return end
        local sessionSpend = scanner.sessionSpend or 0
        if ok and value then
            balance.Text = ("Balance: %s • session spend: %s"):format(gems(value), gems(sessionSpend))
        else
            balance.Text = "Balance unavailable  /  Spent " .. gems(sessionSpend)
        end
    end
    local refreshBalance = services.Window:Poll(list, renderBalance)
    local reset = Layout.Row(list, 52)
    local hint = Layout.Text(reset, "Check your balance before clearing the session total.", 12, colors.Muted)
    hint.Size = UDim2.new(1, -148, 1, 0)
    hint.TextWrapped = true
    local confirmUntil, button = 0, nil
    button = Layout.Action(reset, "New session", 140, 0, function()
        if state.AutoBuy then
            services.Toasts:Push("Switch to Manual first.")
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
        refreshBalance()
    end)

    return refreshBalance
end

function Preferences.Budget(page, app)
    local list = Layout.List(page, 0)
    local state = app.State
    Layout.Text(Layout.Row(list, 40), "Session budget", 22, nil, true)
    local refresh = app.Scanner and sessionSummary(list, app)
    local limited = state.SessionCap > 0
    local cap
    local row = Layout.Row(list, 38)
    Layout.Text(row, "Session limit", 14, nil, true).Size = UDim2.new(1, -175, 1, 0)
    local mode = Components.Segments(row, { "No limit", "Set limit" }, limited and "Set limit" or "No limit", function(choice)
        limited = choice == "Set limit"
        cap.Parent.Visible = limited
    end)
    mode.Position = UDim2.new(1, -170, 0, 0)
    mode.Size = UDim2.fromOffset(170, 38)
    cap = Components.StackedField(list, "Session limit", limited and gems(state.SessionCap) or "", "Gems")
    cap.Parent.Visible = limited
    local reserve = Components.StackedField(list, "Stop at", gems(state.Reserve), "Minimum balance")
    local function amount(text, key)
        local range = Presets.Limits[key]
        local value = text == "0" and 0 or Presets.Gems(text)
        if value and value <= range[2] and value % range[3] == 0 then return value end
    end
    Components.Button(list, "Budget limits", "Amounts in multiples of 1,000 gems.", "Apply", function()
        local limit = 0
        if limited then limit = amount(cap.Text, "SessionCap") end
        local floor = amount(reserve.Text, "Reserve")
        if not limit or (limited and limit == 0) or not floor then
            app.Toasts:Push("Check the limit and reserve. Use steps of 1,000 gems.")
            return
        end
        state.SessionCap, state.Reserve = limit, floor
        app.Window:RulesChanged()
        if refresh then refresh() end
        app.Toasts:Push("Budget updated", "success")
    end, "primary")
end

local function windowControls(parent, services)
    local window = services.Window
    Layout.Section(parent, "Window controls")
    Components.Keybind(parent, "Toggle UI key", "Open or minimize.", services.State.ToggleKey, function(value)
        services.State.ToggleKey = value
        window:SetHotkey(value)
        window:SetDirty(true)
    end, function(enabled)
        window:SetHotkeyCapture(enabled)
    end)
    Components.Button(parent, "Close Iceylands", "Remove UI and hotkey.", "Remove UI", services.Destroy, "danger")
end

function Preferences.Settings(page, app)
    local list = Layout.List(page, 0)
    Layout.Text(Layout.Row(list, 36), "Appearance", 21, nil, true)
    Components.Toggle(list, "Low detail mode", "Black screen, quality 1, reduced effects.", app.LowDetail, function(value)
        app.Window:SetLowDetail(value)
    end, app)
    Layout.Section(list, "Notifications")
    Components.Toggle(list, "Alert sounds", "Play a tone for notifications.", app.State.ToastSounds, function(value)
        app.State.ToastSounds = value
        app.Window:SetDirty(true)
    end, app)
    local range = Presets.Limits.ToastDuration
    Components.Slider(list, "Alert duration", "Seconds on screen", range[1], range[2], app.State.ToastDuration, function(value)
        app.State.ToastDuration = value
        app.Window:SetDirty(true)
    end)
    AlertSettings.mount(list, page, app)
    windowControls(list, app)
end

return Preferences
