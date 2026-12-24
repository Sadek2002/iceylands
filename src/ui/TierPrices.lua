local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Picker = Runtime.LoadModule("src/ui/ItemPicker.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local Badges = Runtime.LoadModule("src/ui/Badges.lua")
local TierPrices = {}

local groups = {
    ["Pet tiers"] = { "Huge", "Titanic", "Gargantuan" },
    Exclusives = { "Exclusive 85", "Exclusive 90", "Exclusive 95" },
}

-- Only edit broad pet rules. A named or UID-specific rule remains independent.
local function belongs(item, tier)
    return item.tier == tier and not item.name and not item.uid
end

local function begin(app, tier)
    local draft = { tier = tier, values = {}, mode = "One price", enabled = true }
    local count = 0
    for _, item in ipairs(app.State.Items) do
        if not belongs(item, tier) then continue end
        count += 1
        if item.groupPaused then draft.paused = true end
        if count == 1 then
            draft.shared = tostring(item.maxGems)
            draft.enabled = item.enabled ~= false or item.groupPaused == true
            draft.rap = item.rap
        else
            draft.mode = "Per variant"
        end
        for _, name in ipairs(Presets.Finishes) do
            if item.finish and name ~= item.finish then continue end
            if item.variants and not table.find(item.variants, name) then continue end
            if draft.values[name] then
                app.Toasts:Push("Overlapping prices for " .. name .. ". Edit those watchlist rows first.")
                return
            end
            draft.values[name] = { text = tostring(item.maxGems), enabled = item.enabled ~= false or item.groupPaused == true, rap = item.rap }
        end
    end
    if count == 1 then
        for _, name in ipairs(Presets.Finishes) do
            if not draft.values[name] then draft.mode = "Per variant" end
        end
    end
    draft.count = count
    draft.originalMode = draft.mode
    app.TierDraft = draft
    app.Window:SelectTab("Items")
end

function TierPrices.cards(parent, app)
    local group = app.TierGroup or "Pet tiers"
    local window = app.Window
    local small = window.Compact
    local tight = window.Short
    local tabs = Layout.Round(Layout.Row(parent, 42), 12)
    tabs.Position = UDim2.fromOffset(small and 0 or 145, small and 54 or 0)
    tabs.Size = small and UDim2.new(1, 0, 0, 44) or UDim2.fromOffset(228, 42)
    tabs.BackgroundColor3, tabs.BackgroundTransparency = colors.Background, 0
    Frost.border(tabs)
    for i, name in ipairs({ "Pet tiers", "Exclusives" }) do
        local selected = name == group
        local tab = Layout.Action(tabs, name, 1, 0, function()
            app.TierGroup = name
            app.Window:SelectTab("Items")
        end)
        tab.AnchorPoint = Vector2.zero
        tab.Position = UDim2.new((i - 1) / 2, 4, 0, 4)
        tab.Size = UDim2.new(0.5, -8, 1, -8)
        tab.TextSize = small and 13 or 12
        tab.TextColor3 = selected and colors.AccentSoft or colors.Muted
        tab.BackgroundColor3 = colors.Selected
        tab.BackgroundTransparency = selected and 0 or 1
        Instance.new("UIPadding", tab).PaddingLeft = UDim.new(0, 19)
        Frost.icon(tab, i == 1 and "Items" or "Stars", 15, small and 5 or -14, tab.TextColor3)
    end
    local stacked = small or window.InnerWidth < 780
    local gap = small and 8 or 14
    local h = stacked and (tight and 124 or 145) or tight and 96 or 116
    local top = small and 112 or tight and 52 or 62
    for i, tier in ipairs(groups[group]) do
        local count, enabled, amount, paused = 0, 0, nil, false
        for _, item in ipairs(app.State.Items) do
            if belongs(item, tier) then
                count += 1
                if item.enabled ~= false then enabled += 1 end
                amount = item.maxGems
                if item.groupPaused then paused = true end
            end
        end
        local short = tier:match("%d+")
        local button = Layout.Action(parent, "", 1, 0, function() begin(app, tier) end)
        button.Name = "Prices_" .. tier
        button.AnchorPoint = Vector2.zero
        button.Size = UDim2.new(1 / 3, -math.round(2 * gap / 3), 0, h)
        button.Position = UDim2.new((i - 1) / 3, math.round((i - 1) * gap / 3), 0, top)
        button:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0, small and 12 or 16)
        Frost.landscape(button, i, small and 12 or 16)
        local size = stacked and (h < 130 and 38 or 50) or math.clamp(math.floor(window.InnerWidth * 0.095), 68, 84)
        local tile = Picker.tile(button, tier, nil, tier, size)
        tile.BackgroundTransparency = 1
        tile.Position = stacked and UDim2.new(0.5, -math.floor(size / 2), 0, 7) or UDim2.new(0, 10, 0.5, -math.floor(size / 2))
        local name = short and short .. "% Exclusives" or Constants.TierLabels[tier]
        local x = stacked and 2 or size + 21
        local label = Layout.Text(button, name, stacked and 12 or window.InnerWidth < 869 and 15 or 17, colors.Text, true)
        label.Font = Enum.Font.GothamBlack
        label.Position = UDim2.new(0, x, stacked and 0 or 0.5, stacked and size + 11 or -28)
        label.Size = UDim2.new(1, -x - 3, 0, stacked and 18 or 25)
        label.TextScaled = true
        Instance.new("UITextSizeConstraint", label).MaxTextSize = stacked and 12 or 17
        if stacked then
            label.TextXAlignment = Enum.TextXAlignment.Center
        end
        local subtitle = if count == 0 then "Set price" elseif count == 1 then Layout.Amount(amount)
            else ("%d of %d"):format(enabled, count)
        local price = Layout.Row(button, 22)
        price.Name = "TierPrice"
        price.Position = stacked and UDim2.new(0.5, -36, 0, size + 30) or UDim2.new(0, x, 0.5, 3)
        price.Size = stacked and UDim2.fromOffset(75, 22) or UDim2.new(1, -x - 55, 0, 22)
        if count == 1 then
            local gem = Layout.Row(price, 18)
            gem.Size, gem.Position = UDim2.fromOffset(19, 18), UDim2.fromOffset(0, 2)
            Badges.mount(gem, "Gem")
        end
        local cap = Layout.Text(price, subtitle, stacked and 12 or 14, colors.Text, true)
        local indent = count == 1 and 23 or 0
        cap.Position, cap.Size = UDim2.fromOffset(indent, 0), UDim2.new(1, -indent, 1, 0)
        if stacked and count ~= 1 then cap.TextXAlignment = Enum.TextXAlignment.Center end
        if #subtitle > 6 then
            cap.TextScaled = true
            Instance.new("UITextSizeConstraint", cap).MaxTextSize = 13
        end
        local switch = Components.Switch(button, enabled > 0, function(value)
            if count == 0 or (value and not paused) then begin(app, tier) return false end
            for _, item in ipairs(app.State.Items) do
                if not belongs(item, tier) then continue end
                if value and item.groupPaused then
                    item.enabled, item.groupPaused = true, nil
                elseif not value and item.enabled ~= false then
                    item.enabled, item.groupPaused = false, true
                end
            end
            app.Window:RulesChanged()
            app.Window:SelectTab("Items")
            return false
        end, app)
        switch.Name = "TierSwitch"
        switch.Position = stacked and UDim2.new(0.5, 18, 1, -20) or UDim2.new(1, -12, 1, -36)
    end
    return top + h + (small and 15 or tight and 12 or 24)
end

local function build(app, draft)
    local items = {}
    for _, item in ipairs(app.State.Items) do
        if not belongs(item, draft.tier) then table.insert(items, item) end
    end
    local kept = #items
    local function add(value, finish)
        table.insert(items, { tier = draft.tier, class = "Pet", finish = finish, rap = value.rap,
            maxGems = Presets.Gems(value.text), enabled = value.enabled and not draft.paused,
            groupPaused = draft.paused and value.enabled or nil })
    end
    if draft.mode == "One price" then
        if not Presets.Gems(draft.shared) then return nil, "Enter a positive price." end
        add({ text = draft.shared, enabled = draft.enabled, rap = draft.count == 1 and draft.rap or nil })
    else
        for _, name in ipairs(Presets.Finishes) do
            local value = draft.values[name]
            if value.enabled or value.text ~= "" then
                if not Presets.Gems(value.text) then return nil, "Check the price for " .. name .. "." end
                add(value, name)
            end
        end
        if #items == kept then return nil, "Enter at least one price." end
    end
    if #items > 100 then return nil, "These prices would exceed 100 watchlist rules." end
    return Presets.Items(items)
end

function TierPrices.editor(page, app)
    local draft = app.TierDraft
    local function back()
        app.TierDraft = nil
        app.Window:SelectTab("Items")
    end
    local header = Layout.Row(page, 40)
    Frost.heading(header, "Tier prices", true)
    local close = Layout.Action(header, "×", 38, 0, back)
    close.BackgroundTransparency = 1
    Frost.icon(close, "Close", 18, 10, colors.Muted, close)
    local list = Layout.List(page, 72)
    list.Size = UDim2.new(1, 0, 1, -130)
    local identity = Components.Card(list, 80)
    Picker.tile(identity, draft.tier, nil, draft.tier, 54)
    local title = Layout.Text(identity, Constants.TierLabels[draft.tier], 14, colors.Text, true)
    title.Position, title.Size = UDim2.fromOffset(72, 17), UDim2.new(1, -130, 0, 25)
    local typeName = Layout.Text(identity, "Pet tier", 12, colors.Muted)
    typeName.Position, typeName.Size = UDim2.fromOffset(72, 42), title.Size
    local confirmed, apply
    local function resetConfirmation()
        confirmed = false
        if apply then apply.Text = "Apply prices" end
    end
    Components.Switch(identity, not draft.paused, function(value)
        draft.paused = not value
        resetConfirmation()
    end, app)
    Components.Segments(list, { "One price", "Per variant" }, draft.mode, function(value)
        draft.mode = value
        app.Window:SelectTab("Items")
    end)
    local shared = draft.mode == "One price"
    local columns = Layout.Row(list, 24)
    Layout.Text(columns, "Variant", 12, colors.Muted, true)
    local max = Layout.Text(columns, "Max per pet", 12, colors.Muted, true)
    max.Position, max.Size = UDim2.new(1, -182, 0, 0), UDim2.fromOffset(128, 24)
    local on = Layout.Text(columns, "On", 12, colors.Muted, true)
    on.Position, on.Size = UDim2.new(1, -28, 0, 0), UDim2.fromOffset(28, 24)
    local function field(name, value)
        local box = Components.Field(list, name, value.text, "Max gems")
        local row = box.Parent
        row.Size, row.BackgroundTransparency = UDim2.new(1, 0, 0, 44), 1
        row:FindFirstChildOfClass("UIStroke"):Destroy()
        Frost.line(row, 46)
        local tag = row:FindFirstChildOfClass("TextLabel")
        tag.Position, tag.Size = UDim2.fromOffset(0, 10), UDim2.fromOffset(#name * 7 + 16, 24)
        tag.TextSize, tag.TextXAlignment = 12, Enum.TextXAlignment.Center
        Frost.variant(tag)
        box.Position, box.Size = UDim2.new(1, -182, 0, 2), UDim2.fromOffset(132, 40)
        box:FindFirstChildOfClass("UIPadding").PaddingLeft = UDim.new(0, 29)
        local gem = Layout.Row(box, 16)
        gem.Position, gem.Size = UDim2.fromOffset(-21, 12), UDim2.fromOffset(16, 16)
        Badges.mount(gem, "Gem")
        local switch, set = Components.Switch(box.Parent, value.enabled, function(enabled)
            resetConfirmation()
            value.enabled = enabled
        end, app)
        switch.Position = UDim2.new(1, 0, 0.5, 0)
        box:GetPropertyChangedSignal("Text"):Connect(function()
            resetConfirmation()
            if value.text == "" or box.Text == "" then
                value.enabled = box.Text ~= ""
                set(value.enabled)
            end
            value.text = box.Text
            if shared then draft.shared, draft.rap = box.Text, nil end
        end)
    end
    if shared then
        draft.text = draft.shared or ""
        field("Any finish", draft)
    else
        for _, name in ipairs(Presets.Finishes) do
            draft.values[name] = draft.values[name] or { text = "", enabled = false }
            field(name, draft.values[name])
        end
    end
    local hint = Layout.Text(Layout.Row(list, 42), shared
        and "One maximum for all six finishes. This replaces separate prices for this tier."
        or "Only selected finishes match. Clear a price to remove it.", 13, colors.Muted)
    hint.TextWrapped = true
    local footer = Layout.Row(page, 44)
    Layout.Action(footer, "Cancel", 80, 153, back)
    footer.Position = UDim2.new(0, 0, 1, -44)
    apply = Layout.Action(footer, "Apply prices", 144, 0, function()
        local items, err = build(app, draft)
        if not items then app.Toasts:Push(err) return end
        if not confirmed and (app.State.AutoBuy or (shared and draft.originalMode == "Per variant")) then
            confirmed = true
            apply.Text = "Confirm prices"
            app.Toasts:Push(shared and draft.originalMode == "Per variant" and "This will replace separate prices with one cap for all six finishes."
                or "Auto buy is on. Check your maximum prices before confirming.")
            return
        end
        app.State.Items = items
        app.ItemQuery, app.ItemFilter = "", "All"
        app.Window:RulesChanged()
        back()
        app.Toasts:Push("Updated " .. Constants.TierLabels[draft.tier], "success")
    end, "primary")
end

return TierPrices
