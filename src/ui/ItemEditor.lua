local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local FinishPicker = Runtime.LoadModule("src/ui/FinishPicker.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local Picker = Runtime.LoadModule("src/ui/ItemPicker.lua")
local Editor = {}

function Editor.Open(app, index)
    local item = app.State.Items[index]
    app.Picking, app.PickerQuery, app.MultiFinish = nil, nil, nil
    app.ItemIndex, app.ItemSource = index, item
    app.ItemDraft = item and Presets.Draft(item) or { class = "Pet", finish = "Normal" }
    app.Window:SelectTab("Items")
end

local function close(app)
    app.Picking, app.PickerQuery, app.MultiFinish = nil, nil, nil
    app.ItemIndex, app.ItemDraft, app.ItemSource = nil, nil, nil
    app.Window:SelectTab("Items")
end

function Editor.Mount(parent, app)
    local draft, index, source = app.ItemDraft, app.ItemIndex, app.ItemSource
    local header = Layout.Row(parent, 36)
    Layout.Text(header, index and "Edit item" or "Add item", 18, nil, true)
    Layout.Action(header, "Close", 66, 0, function() close(app) end)
    local list = Layout.List(parent, 46)
    list.Size = UDim2.new(1, 0, 1, -104)
    local function pick()
        app.Picking, app.PickerQuery = true, ""
        app.Window:SelectTab("Items")
    end
    if app.Picking or (app.Catalog and not (draft.name or draft.uid or draft.tier)) then
        list.Size = UDim2.new(1, 0, 1, -46)
        Picker.mount(list, app, function(nextDraft)
            nextDraft.enabled = draft.enabled
            app.Picking, app.PickerQuery, app.MultiFinish = nil, nil, nil
            app.ItemDraft = nextDraft
            app.Window:SelectTab("Items")
        end)
        return
    end
    local actions = Layout.Row(parent, 42)
    actions.Position = UDim2.new(0, 0, 1, -42)
    local invalidate

    local function field(key, label, hint, identity)
        local box = Components.StackedField(list, label, draft[key] or "", hint)
        box:GetPropertyChangedSignal("Text"):Connect(function()
            draft[key] = box.Text ~= "" and box.Text or nil
            if identity then invalidate() end
        end)
        return box
    end
    if draft.uid or draft.tier or app.Catalog then
        Picker.identity(list, app, draft, pick)
    else
        field("name", "Item name", "Name", true)
        field("class", "Class", "Optional", true)
        Layout.Action(Layout.Row(list, 36), "Choose pet tier", 140, 0, pick)
    end

    local multi = app.MultiFinish or draft.variants ~= nil or (index ~= nil and not draft.finish)
    local variant = Layout.Row(list, multi and 148 or 119)
    local hasFinish = draft.finish ~= nil or draft.variants ~= nil
    local function showVariant()
        variant.Visible = draft.tier ~= nil or (draft.class or ""):lower() == "pet"
            or (not draft.class and hasFinish)
    end
    showVariant()
    Layout.Text(Layout.Row(variant, 24), multi and "Finishes (empty accepts any)" or "Finish", 13, colors.Muted, true)
    local finish = draft.finish
    local shiny = finish and finish:find("Shiny", 1, true) ~= nil or false
    local base = finish and finish:find("Golden", 1, true) and "Gold"
        or finish and finish:find("Rainbow", 1, true) and "Rainbow" or "Normal"
    local function finishValue()
        local value = base == "Gold" and "Golden" or base
        if shiny then value = base == "Normal" and "Shiny" or "Shiny " .. value end
        return value
    end
    local refreshPicker
    if multi then
        local picker
        picker, refreshPicker = FinishPicker(variant, draft, 2, function() invalidate() end)
        picker.Position = UDim2.fromOffset(0, 30)
    else
        local function setFinish()
            local value = finishValue()
            if draft.finish == value then return end
            draft.finish, draft.variants = value, nil
            invalidate()
        end
        local choices = Components.Segments(variant, { "Normal", "Gold", "Rainbow" }, base, function(choice)
            base = choice
            setFinish()
        end)
        choices.Position = UDim2.fromOffset(0, 30)
        local toggle = Layout.Row(variant, 38)
        Layout.Text(toggle, "Shiny", 13, colors.Text, true)
        Components.Switch(toggle, shiny, function(value)
            shiny = value
            setFinish()
        end, app)
        toggle.Position = UDim2.fromOffset(0, 77)
    end

    local function duplicate(candidate, except)
        local key = Presets.RuleKey(candidate)
        for i, item in ipairs(app.State.Items) do
            if except ~= i and Presets.RuleKey(item) == key then return true end
        end
        return false
    end

    if (app.Catalog or draft.tier) and variant.Visible and not draft.uid and (not multi or source) then
        local shortcuts = Layout.Row(list, 36)
        if not multi then
            Layout.Action(shortcuts, "Multiple", 84, 0, function()
                app.MultiFinish = true
                app.Window:SelectTab("Items")
            end)
        end
        if source and source.name == draft.name and source.tier == draft.tier and source.class == draft.class then
            Layout.Action(shortcuts, "Add another finish", 162, multi and 0 or 94, function()
                local nextDraft = Presets.Draft(source)
                nextDraft.maxGems, nextDraft.rap, nextDraft.variants = nil, nil, nil
                for _, value in ipairs(Presets.Finishes) do
                    nextDraft.finish = value
                    if not duplicate(nextDraft) then
                        app.ItemIndex, app.ItemSource, app.MultiFinish = nil, nil, nil
                        app.ItemDraft = nextDraft
                        app.Window:SelectTab("Items")
                        return
                    end
                end
                app.Toasts:Push("Every finish is already listed.")
            end)
        end
    end
    local cap = field("maxGems", "Max price", "Gems")
    local rap = field("rap", "RAP", "Optional")
    local alert = Layout.Row(list, 36)
    Layout.Round(alert, 6)
    alert.BackgroundTransparency = 0.92
    local comparison = Layout.Text(alert, "", 13)
    comparison.Position = UDim2.fromOffset(10, 0)
    comparison.Size = UDim2.new(1, -20, 1, 0)
    local function compare()
        local maximum, average = Presets.Gems(draft.maxGems), Presets.Gems(draft.rap)
        comparison.TextColor3 = colors.Warning
        if duplicate(draft, index) then
            comparison.Text = "This item and finish are already listed."
        elseif draft.maxGems and not maximum then
            comparison.Text = "Enter a positive price in whole gems."
        elseif not average then
            comparison.Text = draft.rap and "Invalid RAP" or "No RAP for this variant"
        elseif not maximum then
            comparison.Text = "Enter a maximum price"
        else
            local diff = (maximum / average - 1) * 100
            comparison.TextColor3 = diff > 0 and colors.Warning or colors.Success
            comparison.Text = diff == 0 and "Matches RAP" or ("%.1f%% %s RAP"):format(math.abs(diff), diff > 0 and "above" or "below")
        end
        alert.BackgroundColor3 = comparison.TextColor3
    end
    invalidate = function()
        draft.rap = nil
        rap.Text = ""
        showVariant()
        if not variant.Visible then
            draft.finish, draft.variants = nil, nil
        elseif not multi and not draft.finish then
            draft.finish = finishValue()
        end
        if refreshPicker then refreshPicker() end
        compare()
    end
    cap:GetPropertyChangedSignal("Text"):Connect(compare)
    rap:GetPropertyChangedSignal("Text"):Connect(compare)
    compare()

    local function confirm(title, message, action, callback)
        list.Visible, actions.Visible, header.Visible = false, false, false
        local overlay = Layout.Row(parent, 0)
        overlay.Size = UDim2.fromScale(1, 1)
        overlay.ZIndex = 5
        overlay.BackgroundTransparency = 0
        overlay.BackgroundColor3 = colors.Background
        overlay.Active = true
        local prompt = Layout.Text(overlay, title, 17, colors.Warning, true)
        prompt.Size = UDim2.new(1, 0, 0, 40)
        local body = Layout.Text(overlay, message, 14)
        body.Position = UDim2.fromOffset(0, 44)
        body.Size = UDim2.new(1, 0, 1, -110)
        body.TextWrapped = true
        body.TextYAlignment = Enum.TextYAlignment.Top
        local row = Layout.Row(overlay, 42)
        row.Position = actions.Position
        Layout.Action(row, "Cancel", 86, 145, function()
            overlay:Destroy()
            list.Visible, actions.Visible, header.Visible = true, true, true
        end)
        Layout.Action(row, action, 134, 0, callback, "primary")
    end
    local function current()
        if app.ItemDraft ~= draft or (index and app.State.Items[index] ~= source) then
            app.Toasts:Push("The watchlist changed. Reopen this item.")
            return false
        end
        return true
    end
    if index then
        Layout.Action(actions, "Remove", 82, 155, function()
            confirm("Remove item?", "Remove this entry from the watchlist?", "Remove item", function()
                if not current() then return end
                table.remove(app.State.Items, index)
                app.Window:RulesChanged()
                close(app)
            end)
        end, "danger")
    end
    local function validateEdit()
        if not current() then return end
        if not Presets.Gems(draft.maxGems) then
            app.Toasts:Push("Enter a positive whole gem amount, like 20.3M.")
            return
        end
        local rows = table.clone(app.State.Items)
        local slot = index or #rows + 1
        local edited = Presets.Draft(draft)
        if source then edited.enabled = source.enabled end
        rows[slot] = edited
        local checked, err = Presets.Items(rows)
        if not checked then
            app.Toasts:Push(err .. ". Check the name and prices.")
            return
        end
        return checked[slot], slot
    end
    local function commit(item, slot)
        if not item then return end
        app.State.Items[slot] = item
        app.ItemQuery, app.ItemFilter = "", "All"
        app.Window:RulesChanged()
        close(app)
    end
    Layout.Action(actions, index and "Save changes" or "Add item", 145, 0, function()
        local item, slot = validateEdit()
        if not item then return end
        local function save()
            -- Split view keeps switches active while the confirmation is open.
            commit(validateEdit())
        end
        local question = "Is " .. Layout.Amount(item.maxGems) .. " gems correct?"
        if not item.rap then
            confirm("No RAP available", "No RAP for this variant. " .. question, "Save anyway", save)
        elseif item.maxGems > item.rap then
            confirm("Price above RAP", "Your maximum is " .. Layout.Amount(item.maxGems - item.rap)
                .. " above RAP. " .. question, "Save anyway", save)
        else
            commit(item, slot)
        end
    end, "primary")
end

return Editor
