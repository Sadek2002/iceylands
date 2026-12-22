local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")

local Foraging = {}

function Foraging.Mount(parent, services)
    local state = services.State
    Components.Toggle(parent, "Auto Foraging", "UI preview only.", state.ForagingPreview, function(value)
        state.ForagingPreview = value
    end)

    local function slider(key, title, description)
        local range = Presets.Limits[key]
        Components.Slider(parent, title, description, range[1], range[2], state[key], function(value)
            state[key] = value
        end, range[3])
    end
    slider("ForagingRadius", "Foraging Radius", "Range in studs.")
    slider("ForagingStopDistance", "Stop Distance", "Distance in studs.")
    slider("ForagingDelay", "Move Delay", "Delay in seconds.")
end

return Foraging
