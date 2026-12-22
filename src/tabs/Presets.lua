local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")

local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local PresetTab = {}

function PresetTab.Mount(page, services)
    local parent = Layout.List(page, 0)
    local config = services.Config
    local window = services.Window
    local function apply(state, message, dirty)
        services.State = state
        services.ItemDraft, services.ItemIndex = nil, nil
        services.CatalogOpen = false
        services.ItemQuery = ""
        window:SetDirty(dirty)
        window:SetHotkey(state.ToggleKey)
        window:SelectTab("Presets")
        services.Toasts:Push(message, "success")
    end

    Layout.Section(parent, "Saved presets")
    local name = Components.Field(parent, "Preset", config.Active, "Preset name")
    Components.Button(parent, "Save preset", config.Files and "Saved locally on this device." or "Available for this session only.", "Save", function()
        local ok, message = config:Save(name.Text, services.State)
        if ok then
            window:SetDirty(false)
            window:SelectTab("Presets")
        end
        services.Toasts:Push(message, ok and "success" or nil)
    end, "primary")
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

    Layout.Section(parent, "Import and export")
    local json = Components.Field(parent, "JSON", "", "Preset or item array", true)
    Components.Button(parent, "Import JSON", "Replaces unsaved edits.", "Import", function()
        local state, err = config.Import(json.Text, services.State)
        if state then
            apply(state, "Imported. Save to keep.", true)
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

return PresetTab
