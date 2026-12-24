local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Picker = Runtime.LoadModule("src/ui/ItemPicker.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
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
    local title = Layout.Text(parent, group, 14, colors.AccentSoft, true)
    title.Size = UDim2.fromOffset(120, 32)
    local other = group == "Pet tiers" and "Exclusives" or "Pet tiers"
    local toggle = Layout.Action(parent, other .. "  ›", 114, 0, function()
        app.TierGroup = other
        app.Window:SelectTab("Items")
    end)
    toggle.Position = UDim2.new(1, 0, 0, 16)
    toggle.Size = UDim2.fromOffset(114, 32)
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
        button.Size = UDim2.new(1 / 3, -5, 0, 64)
        button.Position = UDim2.new((i - 1) / 3, 2, 0, 39)
        local compact = app.Window.Compact
        local tile = Picker.tile(button, tier, nil, tier, compact and 28 or 44)
        local x = compact and 35 or 60
        if compact then tile.Position = UDim2.fromOffset(4, 5) end
        local label = Layout.Text(button, short and short .. "%" or tier .. "s", compact and 11 or 13, colors.Text, true)
        label.Position, label.Size = UDim2.fromOffset(x, 6), UDim2.new(1, -x - 2, 0, 24)
        if compact and tier == "Gargantuan" then
            label.Size = UDim2.new(1, -x - 2, 0, 16)
            label.Position = UDim2.fromOffset(x, 10)
            label.TextScaled = true
        end
        local subtitle = if count == 0 then "+ Set price" elseif enabled == 0 then "Paused"
            elseif count == 1 then Layout.Amount(amount) else ("%d of %d on"):format(enabled, count)
        local cap = Layout.Text(button, subtitle, 12, colors.Accent, true)
        cap.Position = UDim2.fromOffset(compact and 7 or x, 33)
        cap.Size = UDim2.new(1, -(compact and 12 or x + 4), 0, 24)
        if not compact and app.Window.Width >= 850 and (enabled > 0 or paused) then
            label.Size = UDim2.new(1, -x - 54, 0, 24)
            local switch = Components.Switch(button, enabled > 0, function(value)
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
        end
    end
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
    Picker.tile(header, draft.tier, nil, draft.tier, 36)
    local title = Layout.Text(header, Constants.TierLabels[draft.tier], 16, colors.Text, true)
    title.Position, title.Size = UDim2.fromOffset(54, 0), UDim2.new(1, -136, 1, 0)
    Layout.Action(header, "Cancel", 74, 0, back)
    local list = Layout.List(page, 48)
    list.Size = UDim2.new(1, 0, 1, -101)
    Components.Segments(list, { "One price", "Per variant" }, draft.mode, function(value)
        draft.mode = value
        app.Window:SelectTab("Items")
    end)
    local confirmed, apply
    local function resetConfirmation()
        confirmed = false
        if apply then apply.Text = "Apply prices" end
    end
    Components.Toggle(list, "Enable tier", "Pause all prices without losing your choices.", not draft.paused,
        function(value)
            draft.paused = not value
            resetConfirmation()
        end, app)
    local shared = draft.mode == "One price"
    local hint = Layout.Text(Layout.Row(list, 46), shared
        and "One maximum for all six finishes. This replaces any separate prices for this tier."
        or "Set a maximum per finish. Turn a price off to keep it, or clear it to remove it.", 13, colors.Muted)
    hint.TextWrapped = true
    local function field(name, value)
        local box = Components.Field(list, name, value.text, "Max gems")
        box.Size = UDim2.new(1, -194, 0, 38)
        local _, set = Components.Switch(box.Parent, value.enabled, function(enabled)
            resetConfirmation()
            value.enabled = enabled
        end, app)
        if name:find("Shiny") then
            box.Parent:FindFirstChildOfClass("TextLabel").TextColor3 = Color3.fromRGB(232, 247, 255)
        end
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
    local footer = Layout.Row(page, 44)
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
