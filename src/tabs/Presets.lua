local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")

local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local PresetTab = {}

function PresetTab.Mount(page, services)
    local parent = Layout.List(page, 0)
    local config = services.Config
    local window = services.Window
    local colors = Theme.Colors
    local function apply(state, message, dirty)
        state.AutoBuy, state.HopEnabled, state.SellEnabled = false, false, false
        state.CycleEnabled, state.BalanceCycle, state.ResumeHop, services.CycleDeadline = false, false, false, nil
        if services.Scanner then
            services.Scanner:setState(state)
            message ..= " Auto buy, sell and hop paused."
        end
        services.State = state
        if services.Selling then services.Selling:setState(state) end
        services.ItemSell = nil
        services.TierDraft = nil
        services.ItemDraft, services.ItemIndex, services.ItemSource = nil, nil, nil
        window:SetLowDetail(state.LowDetail, true)
        services.Picking, services.PickerQuery, services.MultiFinish = nil, nil, nil
        services.ItemQuery = ""
        services.ItemFilter = "All"
        services.SellQuery, services.SellFilter = "", "All"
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
                summary.Text = ("%s  /  %d buy  /  %d sell  /  Session limit: %s"):format(
                    result.name, #result.state.Items, #result.state.SellItems, cap == 0 and "None" or Layout.Amount(cap))
                button.Text = "Import"
                return
            end
            if config.Profiles[preview.name] then reset() return end
            local state = preview.state
            state.AutoBuy, state.HopEnabled, state.SellEnabled = false, false, false
            state.CycleEnabled, state.BalanceCycle, state.ResumeHop = false, false, false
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

    local pad = window.Compact and 15 or 21
    parent:FindFirstChildOfClass("UIListLayout").Padding = UDim.new(0, 16)
    local headingRow = Layout.Row(parent, 42)
    Frost.heading(headingRow, "Presets", window.Compact)
    Frost.action(Layout.Action(headingRow, "New preset", 143, 0, function() create("Empty") end, "primary"), "Plus", 13)
    local activeCard = Layout.Round(Layout.Row(parent, window.Compact and 198 or 208), 16)
    activeCard.BackgroundTransparency, activeCard.BackgroundColor3 = 0, colors.Panel
    Frost.landscape(activeCard, 4, 16)
    local badge = Layout.Round(Layout.Text(activeCard, window.Dirty and "Unsaved changes" or "Active", 12,
        window.Dirty and colors.Warning or colors.Success, true), 14)
    badge.BackgroundTransparency, badge.BackgroundColor3 = 0, colors.Chrome
    badge.TextXAlignment = Enum.TextXAlignment.Center
    badge.Position, badge.Size = UDim2.fromOffset(pad, pad), UDim2.fromOffset(window.Dirty and 154 or 84, 28)
    Frost.border(badge, badge.TextColor3).Transparency = 0.6
    if services.Player and services.Player.Name then
        local owner = Layout.Text(activeCard, "@" .. services.Player.Name, 13, colors.Muted, true)
        owner.TextXAlignment = Enum.TextXAlignment.Right
        owner.Position = UDim2.fromOffset(pad + badge.Size.X.Offset + 8, pad)
        owner.Size = UDim2.new(1, -2*pad - badge.Size.X.Offset - 8, 0, 28)
    end
    Instance.new("UIPadding", badge).PaddingLeft = UDim.new(0, 20)
    Frost.icon(badge, "Active", 16, -10, badge.TextColor3)
    local heading = Layout.Text(activeCard, config.Active, 27, colors.Text, true)
    heading.Position, heading.Size = UDim2.fromOffset(pad, pad+38), UDim2.new(1, -2*pad, 0, 38)
    local state = services.State
    local description = ("%d buy  ·  %d sell  ·  %s  ·  %ss hop delay"):format(#state.Items, #state.SellItems, state.Mode == "List" and "Item list" or "Single item", state.HopDelay)
    local details = Layout.Text(activeCard, description, 13, colors.Muted, true)
    details.Position, details.Size = UDim2.fromOffset(pad, pad+80), UDim2.new(1, -2*pad, 0, 22)
    local actions = Layout.Row(activeCard, 42)
    actions.Position, actions.Size = UDim2.new(0, pad, 1, -42-pad), window.Compact and UDim2.new(1, -2*pad, 0, 42) or UDim2.fromOffset(359, 42)
    local function option(i, text, icon, callback)
        local button = Layout.Action(actions, text, 1, 0, callback, i == 1 and "primary" or nil)
        button.Position = UDim2.new(i/3, -4, 0.5, 0)
        button.Size = UDim2.new(1/3, -8, 0, 42)
        if not window.Compact then Frost.action(button, icon, 12) end
    end
    option(1, "Save", "Save", function()
        local ok, message = config:Save(config.Active, state)
        if ok then window:SetDirty(false) refresh() end
        services.Toasts:PresetResult(ok, message, config.Active, #state.Items)
    end)
    option(2, "Save as", "Copy", function() create("Full setup") end)
    option(3, "Export", "Export", function() transfer(false) end)
    local menu = Layout.Round(Layout.Row(activeCard, 126), 10)
    menu.BackgroundColor3, menu.BackgroundTransparency = colors.Chrome, 0
    menu.Position, menu.Size = UDim2.new(1, -164, 0, 54), UDim2.fromOffset(150, 126)
    menu.Visible, menu.ZIndex = false, 3
    Frost.border(menu)
    local more = Layout.Action(activeCard, "...", 38, pad, function() menu.Visible = not menu.Visible end)
    more.Position = UDim2.new(1, -pad, 0, pad+18)
    Frost.icon(more, "More", 19, 9, colors.Text, more)
    local function duplicate(key)
        local ok, message = config:Duplicate(key)
        if not ok then services.Toasts:Push(message) return end
        services.Toasts:Push("Duplicated as " .. message, "success")
        refresh()
    end
    local function menuAction(i, text, callback)
        local button = Layout.Action(menu, text, 140, 5, callback)
        button.Position = UDim2.new(1, -5, 0, 23 + (i-1)*40)
        button.BackgroundTransparency = 1
    end
    menuAction(1, "Reload", function()
        local function reload()
            local saved, err = config:Select(config.Active)
            if saved then apply(saved, "Loaded " .. config.Active .. ".") else services.Toasts:Push(err) end
        end
        if window.Dirty then
            confirm("Discard unsaved edits?", "Reload " .. config.Active .. " from your saved settings?", "Discard edits", reload)
        else reload() end
    end)
    menuAction(2, "Rename", function() services.RenamingPreset = config.Active refresh() end)
    menuAction(3, "Duplicate", function() duplicate(config.Active) end)
    local other = Frost.panel(parent, nil, window.Compact)
    local bar = Layout.Row(other, 42)
    Layout.Text(bar, "Other presets", 18, colors.Text, true).Size = UDim2.new(1, -120, 1, 0)
    Frost.action(Layout.Action(bar, "Import", 104, 0, function() transfer(true) end), "Import", 12)
    local names = {}
    for key in pairs(config.Profiles) do
        table.insert(names, key)
    end
    table.sort(names)

    if #names == 1 and not services.RenamingPreset then
        local empty = Layout.Row(other, 166)
        Frost.icon(empty, "Folder", 32, 0, colors.Accent).Position = UDim2.new(0.5, -16, 0, 18)
        local title = Layout.Text(empty, "No other presets yet", 15, colors.Text, true)
        title.Size, title.Position = UDim2.new(1, 0, 0, 27), UDim2.fromOffset(0, 60)
        local tip = Layout.Text(empty, "Duplicate your saved preset or import one.", 12, colors.Muted)
        tip.Size, tip.Position = title.Size, UDim2.fromOffset(0, 85)
        title.TextXAlignment, tip.TextXAlignment = Enum.TextXAlignment.Center, Enum.TextXAlignment.Center
        local copy = Layout.Action(empty, "Duplicate " .. config.Active, 208, 0, function() duplicate(config.Active) end)
        copy.Position, copy.TextTruncate = UDim2.new(0.5, 104, 0, 140), Enum.TextTruncate.AtEnd
    end
    for _, key in ipairs(names) do
        if key == config.Active and services.RenamingPreset ~= key then continue end
        if services.RenamingPreset == key then
            local box = Components.StackedField(other, "Rename preset", key, "New preset name")
            local card = Layout.Row(other, 40)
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
            local card = Components.Card(other, height + 42)
            local actions = Layout.Row(card, 42)
            actions.Size = UDim2.new(window.Compact and 1 or 0, window.Compact and -12 or 344, 0, 42)
            actions.Position = UDim2.new(window.Compact and 0 or 1, window.Compact and 6 or -352, 0, window.Compact and 54 or 8)
            local slots, used = 4, 0
            local function action(text, callback, tone)
                used += 1
                local button = Layout.Action(actions, text, 1, 0, callback, tone)
                button.Size = UDim2.new(1 / slots, -5, 0, 34)
                button.Position = UDim2.new(used / slots, -3, 0.5, 0)
                button.TextSize = window.Compact and 12 or 13
            end
            local inset = window.Compact and 28 or 372
            local title = Layout.Text(card, key, 14, colors.Text, true)
            title.Position = UDim2.fromOffset(14, 8)
            title.Size = UDim2.new(1, -inset, 0, 20)
            local hint = Layout.Text(card, ("%d buy  ·  %d sell"):format(#config.Profiles[key].Items, #config.Profiles[key].SellItems), 12, colors.Muted)
            hint.Position = UDim2.fromOffset(14, 30)
            hint.Size = UDim2.new(1, -inset, 0, 18)
            local function load()
                local state, err = config:Select(key)
                if state then apply(state, "Loaded " .. key .. ".") else services.Toasts:Push(err) end
            end
            action("Load", function()
                if window.Dirty then
                    confirm("Discard unsaved edits?", "Load " .. key .. " and discard unsaved changes to "
                        .. config.Active .. "?", "Discard edits", load)
                else load() end
            end, "primary")
            action("Rename", function()
                services.RenamingPreset = key
                refresh()
            end)
            action("Duplicate", function() duplicate(key) end)
            do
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
    Layout.Text(Layout.Row(parent, 28), config.Files and "Saved locally on this device." or "Session only. Export a copy to keep your settings.", 12, colors.Muted)
end

return PresetTab
