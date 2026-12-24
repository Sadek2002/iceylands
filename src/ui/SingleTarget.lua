local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Picker = Runtime.LoadModule("src/ui/ItemPicker.lua")
local PetFinish = Runtime.LoadModule("src/ui/PetFinish.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local SingleTarget = {}

local function detail(item)
    local finish = Picker.finishLabel(item)
    if item.class and finish then return item.class .. " / " .. finish end
    return item.class or finish or ""
end

function SingleTarget.mount(page, list, app, commit, scroll)
    local state = app.State
    local heading = Layout.Section(list, "Single item target").Parent
    local summary = Layout.Text(list, "", 12, colors.Muted)
    summary.Size = UDim2.new(1, 0, 0, app.Window.Compact and 42 or 24)
    summary.TextWrapped = true
    local actions = Layout.Row(list, 38)
    local preview = Layout.Row(list, 0)
    local price = Components.Field(list, "Max per item", "", "e.g. 20.3M")
    local buttons = Layout.Row(list, 42)
    local draft = app.SingleDraft or (state.Single and Presets.Draft(state.Single))
    local dialog
    local openCatalog, selectItem

    local function show(single)
        heading.Visible, summary.Visible, actions.Visible = single, single, single
        selectItem.Visible = not draft or draft.uid ~= nil
        preview.Visible = single and draft ~= nil
        price.Parent.Visible = preview.Visible
        buttons.Visible = preview.Visible
    end

    local function refreshSummary()
        local target = state.Single
        if not target then
            summary.Text = "No target selected • Single Item mode is idle"
            summary.TextColor3 = colors.Muted
            return
        end
        local title = Picker.describe(app, target)
        local meta = detail(target)
        summary.Text = ("Target: %s • max %s"):format(title .. (meta ~= "" and " / " .. meta or ""),
            Layout.Amount(target.maxGems))
        summary.TextColor3 = colors.Success
    end

    local function display(nextDraft)
        draft = nextDraft
        app.SingleDraft = draft
        preview:ClearAllChildren()
        price.Text = draft and draft.maxGems and tostring(draft.maxGems) or ""
        if draft then
            local stack = Instance.new("UIListLayout", preview)
            stack.Padding = UDim.new(0, 8)
            stack.SortOrder = Enum.SortOrder.LayoutOrder
            Picker.identity(preview, app, draft, openCatalog)
            local height = 58
            if not draft.uid and (draft.tier or (draft.class or ""):lower() == "pet") then
                local multi = draft.variants ~= nil or (not draft.tier and not draft.finish)
                local variant = PetFinish(preview, app, draft, multi)
                height += 8 + variant.Size.Y.Offset
            end
            preview.Size = UDim2.new(1, 0, 0, height)
        end
        show(state.Mode == "Single")
    end

    local function close()
        if dialog then dialog:Destroy() end
        dialog = nil
        scroll.Visible = true
    end

    local function open(title)
        scroll.Visible = false
        dialog = Layout.Row(page, 0)
        dialog.Name = "SingleItemPicker"
        dialog.Size = UDim2.fromScale(1, 1)
        local header = Layout.Row(dialog, 38)
        Layout.Text(header, title, 17, colors.Text, true).Size = UDim2.new(1, -92, 1, 0)
        Layout.Action(header, "Cancel", 86, 0, close)
        return Layout.List(dialog, 46)
    end

    openCatalog = function()
        local choices = open("Select item")
        Picker.mount(choices, app, function(item)
            close()
            -- A price and finish belong to one precise catalog identity.
            if draft and draft.name == item.name and draft.class == item.class
                and draft.tier == item.tier and not (draft.uid or draft.partial) then return end
            display(item)
        end, { independent = true })
    end

    selectItem = Layout.Action(actions, "Select item", 116, 144, openCatalog, "primary")
    Layout.Action(actions, "Copy from Items", 140, 0, function()
        local choices = open("Copy from Items")
        local count = 0
        for _, rule in ipairs(state.Items) do
            if (rule.name or rule.tier) and not rule.uid and not rule.partial then
                count += 1
                local title = rule.name or Picker.describe(app, rule)
                Components.Button(choices, title, Layout.Amount(rule.maxGems) .. "  " .. detail(rule),
                    "Choose", function()
                        local copy = Presets.Draft(rule)
                        copy.enabled, copy.rap = nil, nil
                        close()
                        display(copy)
                    end)
            end
        end
        if count == 0 then Layout.Section(choices, "No items or tiers available to copy.") end
    end)
    price:GetPropertyChangedSignal("Text"):Connect(function()
        if draft then draft.maxGems = price.Text end
    end)
    Layout.Action(buttons, "Clear", 90, 128, function()
        commit(nil)
        display(nil)
        refreshSummary()
    end)
    Layout.Action(buttons, "Set target", 120, 0, function()
        if not draft then return end
        local candidate = Presets.Draft(draft)
        candidate.maxGems = Presets.Gems(price.Text)
        if not candidate.maxGems then
            app.Toasts:Push("Enter a valid max price, e.g. 20.3M")
            return
        end
        local target, err = Presets.Target(candidate)
        if not target then
            app.Toasts:Push(err or "Invalid target")
            return
        end
        commit(target)
        refreshSummary()
    end, "primary")
    display(draft)
    refreshSummary()
    return show
end

return SingleTarget
