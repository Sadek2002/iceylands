local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")

local Settings = {}

function Settings.Mount(parent, services)
    local config = services.Config
    local window = services.Window
    local function apply(state, message)
        services.State = state
        services.ItemDraft, services.ItemIndex = nil, nil
        services.BoothsPage = "Items"
        window:SetHotkey(state.ToggleKey)
        window:SelectTab("Settings")
        services.Toasts:Push(message, "success")
    end

    local name = Components.Field(parent, "Preset", config.Active, "Preset name")
    Components.Button(parent, "Save config", config.Files and "Local JSON file" or "Session storage only", "Save", function()
        local ok, message = config:Save(name.Text, services.State)
        if ok then
            window:SelectTab("Settings")
        end
        services.Toasts:Push(message, ok and "success" or nil)
    end)
    local names = {}
    for key in pairs(config.Profiles) do
        table.insert(names, key)
    end
    table.sort(names)
    for _, key in ipairs(names) do
        local count = #config.Profiles[key].Items
        Components.Button(parent, key, ("%d items"):format(count), "Load", function()
            local state, err = config:Load(key)
            if state then
                apply(state, "Preset loaded")
            else
                services.Toasts:Push(err)
            end
        end)
    end

    local json = Components.Field(parent, "JSON", "", "Preset or item array", true)
    Components.Button(parent, "Import JSON", "Replaces unsaved edits.", "Import", function()
        local state, err = config.Import(json.Text, services.State)
        if state then
            apply(state, "Imported. Save to keep.")
        else
            services.Toasts:Push(err)
        end
    end)
    local function export(value)
        local text, copied = config.Export(value)
        json.Text = text
        services.Toasts:Push(copied and "JSON copied" or "JSON ready in the text box", "success")
    end
    Components.Button(parent, "Export config", "Full preset", "Export", function()
        export(services.State)
    end)
    Components.Button(parent, "Export items", "Names, UIDs and gem caps", "Export", function()
        export(services.State.Items)
    end)

    Components.Keybind(parent, "Toggle UI key", "Open or minimize.", services.State.ToggleKey, function(value)
        services.State.ToggleKey = value
        window:SetHotkey(value)
    end, function(enabled)
        window:SetHotkeyCapture(enabled)
    end)
    Components.Button(parent, "Close Iceylands", "Remove UI and hotkey.", "Kill UI", services.Destroy)
end

return Settings
