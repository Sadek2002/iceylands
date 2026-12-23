local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")

local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local PresetTab = {}

function PresetTab.Mount(page, services)
    local parent = Layout.List(page, 0)
    local config = services.Config
    local window = services.Window
    local colors = Theme.Colors
    local function apply(state, message, dirty)
        state.AutoBuy, state.HopEnabled = false, false
        if services.Scanner then
            services.Scanner:setState(state)
            message ..= " Auto buy and auto hop paused."
        end
        services.State = state
        services.ItemDraft, services.ItemIndex, services.ItemSource = nil, nil, nil
        services.CatalogOpen = false
        services.ItemQuery = ""
        services.ItemFilter = "All"
        window:SetDirty(dirty)
        window:SetHotkey(state.ToggleKey)
        window:SelectTab("Presets")
        services.Toasts:Push(message, "success")
    end
    local function refresh()
        window:SelectTab("Presets")
    end

    Layout.Section(parent, "Saved presets")
    local name = Components.Field(parent, "Preset", config.Active, "Preset name")
    Components.Button(parent, "Save preset", config.Files and "Saved locally on this device." or "Available for this session only.", "Save", function()
        local ok, message = config:Save(name.Text, services.State)
        if ok then
            window:SetDirty(false)
        end
        services.Toasts:Push(message, ok and "success" or nil)
        refresh()
    end, "primary")

    local names = {}
    for key in pairs(config.Profiles) do
        table.insert(names, key)
    end
    table.sort(names)
    if #names == 0 then
        local empty = Layout.Row(parent, 34)
        local hint = Layout.Text(empty, "No presets yet. Save your first one above.", 13, colors.Muted)
        hint.TextXAlignment = Enum.TextXAlignment.Center
    end

    for _, key in ipairs(names) do
        local active = key == config.Active
        if services.RenamingPreset == key then
            local card = Components.Card(parent, 50)
            local label = Layout.Text(card, "Rename preset", 13, colors.Text, true)
            label.Position = UDim2.fromOffset(14, 0)
            label.Size = UDim2.new(0, 120, 1, 0)
            local box = Instance.new("TextBox")
            box.BackgroundColor3 = colors.Black
            box.BackgroundTransparency = 0.22
            box.Position = UDim2.fromOffset(126, 6)
            box.Size = UDim2.new(1, -360, 0, 38)
            box.ClearTextOnFocus = false
            box.Font = Theme.Font
            box.TextSize = 13
            box.TextColor3 = colors.Text
            box.PlaceholderColor3 = colors.Muted
            box.PlaceholderText = "New preset name"
            box.Text = key
            box.Parent = card
            Layout.Round(box, 6)
            Instance.new("UIPadding", box).PaddingLeft = UDim.new(0, 8)
            Instance.new("UIPadding", box).PaddingRight = UDim.new(0, 8)
            Layout.Action(card, "Cancel", 84, 116, function()
                services.RenamingPreset = nil
                refresh()
            end)
            Layout.Action(card, "Rename", 94, 12, function()
                local ok, message = config:Rename(key, box.Text)
                if not ok then
                    services.Toasts:Push(message)
                    return
                end
                services.RenamingPreset = nil
                window:SetDirty(window.Dirty == true)
                services.Toasts:Push("Preset renamed to " .. message, "success")
                refresh()
            end, "primary")
        else
            local card = Components.Card(parent, 58)
            local title = Layout.Text(card, key, 14, active and colors.AccentSoft or colors.Text, true)
            title.Position = UDim2.fromOffset(14, 8)
            title.Size = UDim2.new(1, -420, 0, 20)
            local hint = Layout.Text(card, active and ("Active  •  %d items"):format(#config.Profiles[key].Items)
                or ("%d items"):format(#config.Profiles[key].Items), 12, colors.Muted)
            hint.Position = UDim2.fromOffset(14, 30)
            hint.Size = UDim2.new(1, -420, 0, 18)
            Layout.Action(card, "Load", 74, 332, function()
                local state, err = config:Load(key)
                if state then
                    apply(state, "Preset loaded")
                else
                    services.Toasts:Push(err)
                end
            end, active and nil or "primary")
            Layout.Action(card, "Rename", 84, 240, function()
                services.RenamingPreset = key
                refresh()
            end)
            Layout.Action(card, "Duplicate", 94, 138, function()
                local ok, message = config:Duplicate(key)
                if not ok then
                    services.Toasts:Push(message)
                    return
                end
                services.Toasts:Push("Duplicated as " .. message, "success")
                refresh()
            end)
            local confirm = false
            local remove
            remove = Layout.Action(card, "Delete", 74, 56, function()
                if not confirm then
                    confirm = true
                    remove.Text = "Confirm"
                    return
                end
                local ok, message = config:Delete(key)
                if not ok then
                    services.Toasts:Push(message)
                    return
                end
                services.Toasts:Push(message, "success")
                refresh()
            end, "danger")
        end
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
        local text, copied, err = config.Export(value)
        if not text then
            services.Toasts:Push(err)
            return
        end
        json.Text = text
        services.Toasts:Push(copied and "JSON copied" or "JSON ready in the text box", "success")
    end
    Components.Button(parent, "Export config", "Full preset", "Export", function()
        export(services.State)
    end)
    Components.Button(parent, "Export items", "Names, UIDs and gem caps", "Export", function()
        export(services.State.Items)
    end)

    if services.SettingsTab then return end
    PresetTab.WindowControls(parent, services)
end

function PresetTab.WindowControls(parent, services)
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

return PresetTab
