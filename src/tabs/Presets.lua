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
        services.SingleDraft = nil
        services.ItemDraft, services.ItemIndex, services.ItemSource = nil, nil, nil
        window:SetLowDetail(state.LowDetail, true)
        services.Picking, services.PickerQuery, services.MultiFinish = nil, nil, nil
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

    local function transfer(importing)
        local text, err
        if not importing then
            text, err = config.ExportPreset(config.Active, services.State)
            if not text then services.Toasts:Push(err) return end
        end
        page:ClearAllChildren()
        local panel = Layout.List(page, 0)
        Layout.Text(Layout.Row(panel, 34), importing and "Import preset" or "Export preset", 20, colors.Text, true)
        local json = Components.Field(panel, "JSON", text or "", "Paste a preset here", true)
        local summary = Layout.Text(Layout.Row(panel, 50), "", 13, colors.AccentSoft)
        summary.TextWrapped = true
        local actions = Layout.Row(panel, 42)
        Layout.Action(actions, "Cancel", 86, 154, refresh)
        if not importing then
            summary.Text = "Copy the JSON to share this watchlist and its settings."
            json.TextEditable = false
            Layout.Action(actions, "Copy JSON", 144, 0, function()
                local copied = typeof(setclipboard) == "function" and pcall(setclipboard, text)
                services.Toasts:Push(copied and "Preset copied" or "Select the text and copy it manually.")
            end, "primary")
            return
        end

        local preview, button
        local function reset()
            preview = nil
            summary.Text = "Import saves a new preset and replaces unsaved changes."
            button.Text = "Preview"
        end
        button = Layout.Action(actions, "Preview", 144, 0, function()
            if not preview or preview.text ~= json.Text then
                local result, reason = config:PreviewPreset(json.Text, services.State)
                if not result then summary.Text = reason return end
                preview = result
                preview.text = json.Text
                local cap = result.state.SessionCap
                summary.Text = ("%s  /  %d items  /  Session limit: %s"):format(
                    result.name, #result.state.Items, cap == 0 and "None" or Layout.Amount(cap))
                button.Text = "Import"
                return
            end
            if config.Profiles[preview.name] then reset() return end
            local state = preview.state
            state.AutoBuy, state.HopEnabled = false, false
            local ok, message = config:Save(preview.name, state)
            if not ok then services.Toasts:Push(message) return end
            apply(state, "Imported " .. preview.name)
        end, "primary")
        json:GetPropertyChangedSignal("Text"):Connect(reset)
        reset()
    end

    Layout.Text(Layout.Row(parent, 30), "Saved presets", 21, colors.Text, true)
    local info = ("%s  /  %d items  /  %s"):format(config.Active, #services.State.Items,
        window.Dirty and "Unsaved" or config.Files and "Saved locally" or "Session only")
    Layout.Text(Layout.Row(parent, 22), info, 13, colors.Muted)
    local transfers = Layout.Row(parent, 40)
    local import = Layout.Action(transfers, "Import preset", 144, 154, function() transfer(true) end)
    local export = Layout.Action(transfers, "Export preset", 144, 0, function() transfer(false) end, "primary")
    if window.Compact then
        import.Size = UDim2.new(0.5, -5, 0, 36)
        import.Position = UDim2.new(0.5, -5, 0.5, 0)
        export.Size = import.Size
    end
    local save = Layout.Row(parent, 64)
    local name = Components.StackedField(save, "Preset", config.Active, "Preset name")
    name.Parent.Size = UDim2.new(1, -96, 0, 62)
    local saveButton = Layout.Action(save, "Save", 86, 0, function()
        local ok, message = config:Save(name.Text, services.State)
        if ok then window:SetDirty(false) end
        services.Toasts:Push(message, ok and "success" or nil)
        if ok then refresh() end
    end, "primary")
    saveButton.Position = UDim2.new(1, 0, 0, 43)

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
            local box = Components.StackedField(parent, "Rename preset", key, "New preset name")
            local card = Layout.Row(parent, 40)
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
            local card = Components.Card(parent, window.Compact and 104 or 58)
            local actions = Layout.Row(card, 42)
            actions.Position = UDim2.fromOffset(0, window.Compact and 55 or 8)
            local inset = window.Compact and 28 or 372
            local title = Layout.Text(card, key, 14, active and colors.AccentSoft or colors.Text, true)
            title.Position = UDim2.fromOffset(14, 8)
            title.Size = UDim2.new(1, -inset, 0, 20)
            local hint = Layout.Text(card, active and ("Active  •  %d items"):format(#config.Profiles[key].Items)
                or ("%d items"):format(#config.Profiles[key].Items), 12, colors.Muted)
            hint.Position = UDim2.fromOffset(14, 30)
            hint.Size = UDim2.new(1, -inset, 0, 18)
            Layout.Action(actions, "Load", 54, 242, function()
                local state, err = config:Load(key)
                if state then
                    apply(state, "Preset loaded")
                else
                    services.Toasts:Push(err)
                end
            end, active and nil or "primary")
            Layout.Action(actions, "Rename", 68, 168, function()
                services.RenamingPreset = key
                refresh()
            end)
            Layout.Action(actions, "Duplicate", 80, 82, function()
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
            remove = Layout.Action(actions, "Delete", 66, 10, function()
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
end

return PresetTab
