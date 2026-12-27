local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local PetFinish = Runtime.LoadModule("src/ui/PetFinish.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local Picker = Runtime.LoadModule("src/ui/ItemPicker.lua")
local Rap = Runtime.LoadModule("src/core/Rap.lua")
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local Editor = {}

local function listKey(app)
    return app.ItemSell and "SellItems" or "Items"
end

local function editorTab(app)
    return app.ItemSell and "Sell" or "Items"
end

function Editor.Open(app, index, sell)
    app.ItemSell = sell and true or nil
    local item = app.State[listKey(app)][index]
    app.Picking, app.PickerQuery, app.MultiFinish = nil, nil, nil
    app.ItemIndex, app.ItemSource = index, item
    app.ItemDraft = item and Presets.Draft(item) or { class = "Pet", finish = "Normal" }
    app.Window:SelectTab(editorTab(app))
end

local function close(app)
    app.Picking, app.PickerQuery, app.MultiFinish = nil, nil, nil
    app.ItemIndex, app.ItemDraft, app.ItemSource = nil, nil, nil
    app.ItemSell = nil
    app.Window:SelectTab(app.Window.Selected == "Sell" and "Sell" or "Items")
end

function Editor.Mount(parent, app)
    local draft, index, source = app.ItemDraft, app.ItemIndex, app.ItemSource
    local sell, tab = app.ItemSell, editorTab(app)
    local function rulesChanged()
        if sell then app.Window:SellRulesChanged() else app.Window:RulesChanged() end
    end
    local header = Layout.Row(parent, 36)
    Layout.Text(header, index and (sell and "Edit sell item" or "Edit item") or (sell and "Add sell item" or "Add item"), 23, nil, true)
    local dismiss = Layout.Action(header, "Close", 44, 0, function() close(app) end)
    dismiss.BackgroundTransparency = 1
    Frost.icon(dismiss, "Close", 19, 12, colors.Muted, dismiss)
    local list = Layout.List(parent, 72)
    list.Size = UDim2.new(1, 0, 1, -130)
    local function pick()
        app.Picking, app.PickerQuery = true, ""
        app.Window:SelectTab(tab)
    end
    if app.Picking or (app.Catalog and not (draft.name or draft.uid or draft.tier)) then
        list.Size = UDim2.new(1, 0, 1, -72)
        Picker.mount(list, app, function(nextDraft)
            nextDraft.enabled = draft.enabled
            app.Picking, app.PickerQuery, app.MultiFinish = nil, nil, nil
            app.ItemDraft = nextDraft
            app.Window:SelectTab(tab)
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

    local multi = app.MultiFinish or draft.variants ~= nil or (index ~= nil and not draft.finish and not draft.tier)
    local variant, refreshFinish = PetFinish(list, app, draft, multi, function() invalidate() end)

    local function duplicate(candidate, except)
        local key = Presets.RuleKey(candidate)
        for i, item in ipairs(app.State[listKey(app)]) do
            if except ~= i and Presets.RuleKey(item) == key then return true end
        end
        return false
    end

    if (app.Catalog or draft.tier) and variant.Visible and not draft.uid and (not multi or source) then
        local shortcuts = Layout.Row(list, 36)
        if not multi then
            Layout.Action(shortcuts, "Multiple", 84, 0, function()
                app.MultiFinish = true
                app.Window:SelectTab(tab)
            end)
        end
        if source and source.name == draft.name and source.tier == draft.tier and source.class == draft.class then
            Layout.Action(shortcuts, "Add another finish", 162, multi and 0 or 94, function()
                local nextDraft = Presets.Draft(source)
                nextDraft.maxGems, nextDraft.rap, nextDraft.variants, nextDraft.price, nextDraft.rapPercent = nil, nil, nil, nil, nil
                for _, value in ipairs(Presets.Finishes) do
                    nextDraft.finish = value
                    if not duplicate(nextDraft) then
                        app.ItemIndex, app.ItemSource, app.MultiFinish = nil, nil, nil
                        app.ItemDraft = nextDraft
                        app.Window:SelectTab(tab)
                        return
                    end
                end
                app.Toasts:Push("Every finish is already listed.")
            end)
        end
    end
    local dynamic = sell and (draft.useRap == true or (draft.useRap == nil and draft.rapPercent ~= nil))
    local cap, adjustment, refreshPrice
    if sell then
        Components.Segments(list, { "Fixed price", "Live RAP" }, dynamic and "Live RAP" or "Fixed price", function(choice)
            dynamic = choice == "Live RAP"
            draft.useRap = dynamic
            refreshPrice()
        end)
        cap = field("price", "Price per unit", "Gems")
        adjustment = field("rapPercent", "RAP adjustment (%)   •   −5 below, +5 above", "0 for current RAP")
        if not dynamic and not draft.rapPercent then adjustment.Text = "0" end
    else
        cap = field("maxGems", "Max per item", "Gems")
    end
    local rap = field("rap", "RAP", "Optional")
    local alert = Layout.Row(list, 36)
    Layout.Round(alert, 6)
    alert.BackgroundTransparency = 0.92
    local comparison = Layout.Text(alert, "", 13)
    comparison.Position = UDim2.fromOffset(10, 0)
    comparison.Size = UDim2.new(1, -20, 1, 0)
    -- Live values are display-only. Only a typed override belongs in a preset.
    local readRap, liveRap = Rap.reader(draft), nil
    local function compare()
        local maximum = Presets.Gems(sell and draft.price or draft.maxGems)
        local average = Presets.Gems(draft.rap)
        if not draft.rap then average = liveRap end
        comparison.TextColor3 = colors.Warning
        if duplicate(draft, index) then
            comparison.Text = "This item and finish are already listed."
        elseif dynamic then
            local offset = Presets.RapOffset(draft.rapPercent)
            local quote = Presets.RapPrice(liveRap, offset)
            if not offset then
                comparison.Text = "Use a whole percent from -99 to +100."
            elseif not quote then
                comparison.Text = readRap and "No live price. Listing skipped." or "Choose one item and finish for live RAP."
            else
                comparison.Text = ("%d%% of RAP  •  %.0f gems each"):format(100 + offset, quote)
                comparison.TextColor3 = offset < 0 and colors.Warning or colors.Accent
            end
        elseif (sell and draft.price or draft.maxGems) and not maximum then
            comparison.Text = "Enter a positive price in whole gems."
        elseif not average then
            comparison.Text = draft.rap and "Invalid RAP" or "No RAP for this variant"
        elseif not maximum then
            comparison.Text = sell and "Enter a price per unit" or "Enter a maximum price"
        else
            local diff = (maximum / average - 1) * 100
            local adverse = if sell then diff < 0 else diff > 0
            comparison.TextColor3 = adverse and colors.Warning or colors.Success
            comparison.Text = diff == 0 and "Matches RAP" or ("%.1f%% %s RAP"):format(math.abs(diff), diff > 0 and "above" or "below")
        end
        alert.BackgroundColor3 = comparison.TextColor3
    end
    local refreshRap = app.Window:Poll(list, function(current)
        local read = readRap
        if not read then return end
        local value = read()
        if not current() or read ~= readRap or value == liveRap then return end
        liveRap = value
        rap.PlaceholderText = value and ("Live RAP  •  " .. Layout.Amount(value)) or "Optional"
        compare()
    end)
    invalidate = function()
        liveRap, readRap = nil, nil
        rap.PlaceholderText = "Optional"
        draft.rap = nil
        rap.Text = ""
        refreshFinish()
        readRap = Rap.reader(draft)
        compare()
        refreshRap()
    end
    if sell then
        refreshPrice = function()
            cap.Parent.Visible, rap.Parent.Visible = not dynamic, not dynamic
            adjustment.Parent.Visible = dynamic
            if dynamic then draft.rapPercent = adjustment.Text end
            compare()
        end
        adjustment:GetPropertyChangedSignal("Text"):Connect(compare)
        refreshPrice()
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
        if app.ItemDraft ~= draft or (index and app.State[listKey(app)][index] ~= source) then
            app.Toasts:Push("The " .. (sell and "sell list" or "watchlist") .. " changed. Reopen this item.")
            return false
        end
        return true
    end
    if index then
        Layout.Action(actions, "Remove", 82, 155, function()
            confirm("Remove item?", "Remove this entry from the " .. (sell and "sell list" or "watchlist") .. "?", "Remove item", function()
                if not current() then return end
                table.remove(app.State[listKey(app)], index)
                rulesChanged()
                close(app)
            end)
        end, "danger")
    end
    local function validateEdit()
        if not current() then return end
        if dynamic then
            if not Presets.RapOffset(draft.rapPercent) then
                app.Toasts:Push("Use a whole percent from -99 to +100.")
                return
            end
            if not readRap then
                app.Toasts:Push("Set a unit price for this item or group.")
                return
            end
        elseif not Presets.Gems(if sell then draft.price else draft.maxGems) then
            app.Toasts:Push("Enter a positive whole gem amount, like 20.3M.")
            return
        end
        local rows = table.clone(app.State[listKey(app)])
        local slot = index or #rows + 1
        local edited = Presets.Draft(draft)
        edited.useRap = nil
        if dynamic then
            edited.price, edited.rap = nil, nil
        else
            edited.rapPercent = nil
        end
        if source then edited.enabled = source.enabled end
        rows[slot] = edited
        local validate = if sell then Presets.SellItems else Presets.Items
        local checked, err = validate(rows)
        if not checked then
            app.Toasts:Push(err .. ". Check the name and prices.")
            return
        end
        return checked[slot], slot
    end
    local function commit(item, slot)
        if not item then return end
        app.State[listKey(app)][slot] = item
        if not sell then app.ItemQuery, app.ItemFilter = "", "All" end
        rulesChanged()
        close(app)
    end
    Layout.Action(actions, index and "Save changes" or (sell and "Add sell item" or "Add item"), 145, 0, function()
        local item, slot = validateEdit()
        if not item then return end
        local function save()
            -- Split view keeps switches active while the confirmation is open.
            commit(validateEdit())
        end
        if sell and not item.price then
            confirm("Use live RAP?", ("List at %d%% of live RAP per unit. Skip if RAP is unavailable."):format(100 + item.rapPercent), "Use live RAP", save)
            return
        end
        local amount = if sell then item.price else item.maxGems
        local question = "Is " .. Layout.Amount(amount) .. " gems correct?"
        local reference = item.rap or liveRap
        if not reference then
            confirm("No RAP available", "No RAP for this variant. " .. question, "Save anyway", save)
        elseif sell and amount < reference then
            confirm("Price below RAP", "Your selling price is " .. Layout.Amount(reference - amount)
                .. " below RAP per item. " .. question, "Save anyway", save)
        elseif not sell and amount > reference then
            confirm("Price above RAP", "Your price is " .. Layout.Amount(amount - reference)
                .. " above RAP. " .. question, "Save anyway", save)
        else
            commit(item, slot)
        end
    end, "primary")
end

return Editor
