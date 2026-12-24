local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")

local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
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
        services.SingleDraft, services.TierDraft = nil, nil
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
            summary.Text = "Review the JSON to save a separate copy. Your current setup stays open."
            button.Text = "Review"
        end
        button = Layout.Action(actions, "Review", 144, 0, function()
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
            local ok, message = config:Save(preview.name, state, true)
            if not ok then services.Toasts:Push(message) return end
            refresh()
            services.Toasts:Push("Saved " .. preview.name .. ". Load it when ready.", "success")
        end, "primary")
        json:GetPropertyChangedSignal("Text"):Connect(reset)
        reset()
    end

    local function confirm(title, detail, action, callback)
        page:ClearAllChildren()
        local panel = Layout.List(page, 0)
        Layout.Text(Layout.Row(panel, 38), title, 19, colors.Text, true)
        Layout.Text(Layout.Row(panel, 82), detail, 14, colors.Muted).TextWrapped = true
        local actions = Layout.Row(panel, 44)
        Layout.Action(actions, "Cancel", 86, 148, refresh)
        Layout.Action(actions, action, 138, 0, callback, "primary")
    end

    local function create(start)
        page:ClearAllChildren()
        local panel = Layout.List(page, 0)
        Layout.Text(Layout.Row(panel, 34), start == "Empty" and "New preset" or "Save as", 20, colors.Text, true)
        local suggested = start == "Empty" and "" or Presets.CopyName(config.Active, config.Profiles)
        local name = Components.StackedField(panel, "Preset name", suggested, "Enter a new name")
        local descriptions = {
            Empty = "Default settings, an empty watchlist and no single target.",
            Settings = "Keep your preferences and spending limits. Start with no items or target.",
            ["Full setup"] = "Keep your items, target and current settings, including unsaved edits.",
        }
        local hint
        Components.Segments(panel, { "Empty", "Settings", "Full setup" }, start, function(value)
            start, hint.Text = value, descriptions[value]
        end)
        hint = Layout.Text(Layout.Row(panel, 54), descriptions[start], 13, colors.Muted)
        hint.TextWrapped = true
        local actions = Layout.Row(panel, 44)
        Layout.Action(actions, "Cancel", 78, 162, refresh)
        Layout.Action(actions, "Create and switch", 154, 0, function()
            local key = Presets.Name(name.Text)
            if not key then services.Toasts:Push("Use a name of 1 to 32 bytes.") return end
            if config.Profiles[key] then services.Toasts:Push("Name taken. Choose Overwrite on the saved preset.") return end
            local function save()
                local state, reason = config:Create(key, services.State, start)
                if state then apply(state, "Created " .. key .. ".") else services.Toasts:Push(reason) end
            end
            if window.Dirty and start ~= "Full setup" then
                confirm("Discard unsaved edits?", "Switching to " .. key .. " discards edits to " .. config.Active
                    .. ". Choose Full setup to keep them in the new preset.", "Discard edits", save)
            else
                save()
            end
        end, "primary")
    end

    local activeCard = Components.Card(parent, 112)
    local badge = Layout.Text(activeCard, window.Dirty and "Active   /   Unsaved changes" or "Active", 13,
        window.Dirty and colors.Warning or colors.Success, true)
    badge.Position, badge.Size = UDim2.fromOffset(14, 8), UDim2.new(1, -24, 0, 20)
    local heading = Layout.Text(activeCard, config.Active, 19, colors.Text, true)
    heading.Position, heading.Size = UDim2.fromOffset(14, 30), UDim2.new(1, -24, 0, 28)
    local actions = Layout.Row(activeCard, 40)
    actions.Position = UDim2.fromOffset(0, 62)
    local function pair(row, left, fn, right, other)
        local a = Layout.Action(row, left, 1, 0, fn)
        local b = Layout.Action(row, right, 1, 0, other, "primary")
        a.Position = UDim2.new(0.5, -4, 0.5, 0)
        a.Size = UDim2.new(0.5, -5, 0, 36)
        b.Size = a.Size
    end
    pair(actions, "Save as", function() create("Full setup") end, "Save changes", function()
        local ok, message = config:Save(config.Active, services.State)
        if ok then window:SetDirty(false) refresh() end
        services.Toasts:Push(message, ok and "success" or nil)
    end)
    local headingRow = Layout.Row(parent, 42)
    Layout.Text(headingRow, config.Files and "Saved locally" or "Session only", 14, colors.Muted).Size = UDim2.new(1, -120, 1, 0)
    Layout.Action(headingRow, "New preset", 116, 0, function() create("Empty") end, "primary")
    local transfers = Layout.Row(parent, 40)
    pair(transfers, "Import preset", function() transfer(true) end, "Export preset", function() transfer(false) end)
    local names = {}
    for key in pairs(config.Profiles) do
        table.insert(names, key)
    end
    table.sort(names)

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
            local height = window.Compact and 104 or 58
            local card = Components.Card(parent, active and height or height + 42)
            local actions = Layout.Row(card, 42)
            actions.Size = UDim2.new(window.Compact and 1 or 0, window.Compact and -12 or 344, 0, 42)
            actions.Position = UDim2.new(window.Compact and 0 or 1, window.Compact and 6 or -352, 0, window.Compact and 54 or 8)
            local slots, used = active and 3 or 4, 0
            local function action(text, callback, tone)
                used += 1
                local button = Layout.Action(actions, text, 1, 0, callback, tone)
                button.Size = UDim2.new(1 / slots, -5, 0, 34)
                button.Position = UDim2.new(used / slots, -3, 0.5, 0)
                button.TextSize = window.Compact and 12 or 13
            end
            local inset = window.Compact and 28 or 372
            local title = Layout.Text(card, key, 14, active and colors.AccentSoft or colors.Text, true)
            title.Position = UDim2.fromOffset(14, 8)
            title.Size = UDim2.new(1, -inset, 0, 20)
            local hint = Layout.Text(card, active and ("Active  •  %d items"):format(#config.Profiles[key].Items)
                or ("%d items"):format(#config.Profiles[key].Items), 12, colors.Muted)
            hint.Position = UDim2.fromOffset(14, 30)
            hint.Size = UDim2.new(1, -inset, 0, 18)
            local function load()
                local state, err = config:Select(key)
                if state then apply(state, "Loaded " .. key .. ".") else services.Toasts:Push(err) end
            end
            action(active and "Reload" or "Load", function()
                if window.Dirty then
                    confirm("Discard unsaved edits?", "Load " .. key .. " and discard unsaved changes to "
                        .. config.Active .. "?", "Discard edits", load)
                else load() end
            end, not active and "primary" or nil)
            action("Rename", function()
                services.RenamingPreset = key
                refresh()
            end)
            action("Duplicate", function()
                local ok, message = config:Duplicate(key)
                if not ok then
                    services.Toasts:Push(message)
                    return
                end
                services.Toasts:Push("Duplicated as " .. message, "success")
                refresh()
            end)
            if not active then
                local replace = Layout.Action(card, "Overwrite with current setup", 224, 10, function()
                    confirm("Overwrite saved preset?", "Replace all rules and settings in " .. key
                        .. " with the current setup, including unsaved edits? " .. config.Active
                        .. " stays active. This cannot be undone.", "Overwrite", function()
                        local ok, message = config:Save(key, services.State, true)
                        if ok then refresh() end
                        services.Toasts:Push(ok and "Updated " .. key or message, ok and "success" or nil)
                    end)
                end)
                replace.Position = UDim2.new(1, -10, 1, -23)
                action("Delete", function()
                    confirm("Delete preset?", "Remove " .. key .. " and its saved settings?", "Delete", function()
                        local ok, message = config:Delete(key)
                        if ok then refresh() end
                        services.Toasts:Push(message, ok and "success" or nil)
                    end)
                end, "danger")
            end
        end
    end
end

return PresetTab
