local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local PresetTab = Runtime.LoadModule("src/tabs/Presets.lua")
local Preferences = {}

function Preferences.Budget(page, app)
    local list = Layout.List(page, 0)
    local state = app.State
    Layout.Text(Layout.Row(list, 40), "Session budget", 22, nil, true)
    local limited = state.SessionCap > 0
    local cap
    Components.Segments(list, { "No limit", "Set limit" }, limited and "Set limit" or "No limit", function(choice)
        limited = choice == "Set limit"
        cap.Parent.Visible = limited
    end)
    cap = Components.Field(list, "Session limit", limited and tostring(state.SessionCap) or "", "Gems")
    cap.Parent.Visible = limited
    local reserve = Components.Field(list, "Stop at", state.Reserve, "Minimum balance")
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
        app.Window:SetDirty(true)
        app.Window:Refresh()
        app.Toasts:Push("Budget updated", "success")
    end, "primary")
end

function Preferences.Settings(page, app)
    local list = Layout.List(page, 0)
    Layout.Section(list, "Appearance")
    Components.Toggle(list, "Low detail mode", "Reduce UI motion and disable the snow trail.", app.LowDetail, function(value)
        app.LowDetail = value
        app.Window:Refresh()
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
    PresetTab.WindowControls(list, app)
end

return Preferences
