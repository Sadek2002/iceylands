local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")

local Sniping = {}

function Sniping.Mount(page, services)
    local list = Layout.List(page, 0)
    local state = services.State
    local function change(key, value)
        if state[key] ~= value then
            state[key] = value
            services.Window:SetDirty(true)
        end
    end
    local function slider(row, side, key, title, description)
        local range = Presets.Limits[key]
        local card = Components.Slider(row, title, description, range[1], range[2], state[key], function(value)
            change(key, value)
        end, range[3])
        card.Size = UDim2.new(0.5, -5, 1, 0)
        card.Position = UDim2.new(side * 0.5, side * 5, 0, 0)
    end

    local heading = Layout.Row(list, 36)
    local title = Layout.Text(heading, "Listing preferences", 13, Theme.Colors.AccentSoft, true)
    title.Size = UDim2.new(1, -140, 1, 0)
    Layout.Action(heading, "Preview alert", 126, 0, function()
        services.Toasts:PreviewItem("Huge Robot", "20.3M", "21M")
    end)
    local listing = Layout.Row(list, 76)
    slider(listing, 0, "ScanInterval", "Scan interval (s)", "Time between checks.")
    slider(listing, 1, "MaxTriesPerListing", "Attempt limit", "Attempts per listing.")

    Layout.Section(list, "Alert preferences")
    local alerts = Layout.Row(list, 76)
    slider(alerts, 0, "ToastDuration", "Alert duration (s)", "How long item alerts stay.")
    local sound = Components.Toggle(alerts, "Alert sound", "Play a short sound with alerts.", state.ToastSounds, function(on)
        change("ToastSounds", on)
    end)
    sound.Size = UDim2.new(0.5, -5, 0, 56)
    sound.Position = UDim2.new(0.5, 5, 0, 10)

    Layout.Section(list, "Plaza preferences")
    local hopControls = {}
    local function updateVisibility()
        for _, control in ipairs(hopControls) do
            control.Visible = state.HopEnabled
        end
    end
    Components.Toggle(list, "Auto hop", "Preview only. No servers will change.", state.HopEnabled, function(enabled)
        change("HopEnabled", enabled)
        updateVisibility()
    end)
    local selected
    for name, id in pairs(Presets.Plazas) do
        if id == state.PlaceId then
            selected = name
        end
    end
    local label = Layout.Section(list, selected and "Destination • Pro requires access" or "Custom place • " .. state.PlaceId)
    local selector = Components.Segments(list, { "Normal", "Pro" }, selected, function(name)
        change("PlaceId", Presets.Plazas[name])
        label.Text = "Destination • Pro requires access"
    end)
    local timing = Layout.Row(list, 76)
    slider(timing, 0, "HopScanInterval", "Idle time (s)", "Wait before a hop.")
    slider(timing, 1, "HopCooldown", "Cooldown (s)", "Time between hops.")
    hopControls = { label.Parent, selector, timing }
    updateVisibility()
end

return Sniping
