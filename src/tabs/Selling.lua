local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Editor = Runtime.LoadModule("src/ui/ItemEditor.lua")
local Picker = Runtime.LoadModule("src/ui/ItemPicker.lua")
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local ItemsTab = Runtime.LoadModule("src/tabs/Items.lua")
local colors = Theme.Colors

local Presets = Runtime.LoadModule("src/core/Presets.lua")
local SellTab = {}

local function needsPrice(item)
    return item.price == nil and item.rapPercent == nil
end

-- Sell list management: enable switch, searchable rows with per-row price and
-- toggle, and the shared item editor in sell mode. The Selling service reads
-- state.SellItems live, so edits here take effect on the next tick.
function SellTab.Mount(page, app)
    local window = app.Window
    local compact = window.InnerWidth < 730
    local state = app.State
    local heading = Layout.Row(page, 42)
    Frost.heading(heading, "Auto sell", window.Compact).Size = UDim2.new(1, -172, 0, 42)
    local enable, setSell = Components.Switch(heading, state.SellEnabled == true, function(value)
        return window:SetAutomation("SellEnabled", value)
    end, app)
    enable.Name = "SellEnabled"
    enable.Position = UDim2.new(1, 0, 0.5, 0)
    local add = Layout.Action(heading, "Add item", compact and 108 or 115, 52, function()
        Editor.Open(app, nil, true)
    end, "primary")
    add.Name = "NewSellItem"
    Frost.action(add, "Plus", compact and 12 or 14)

    local total, heldCount = #state.SellItems, 0
    for _, item in ipairs(state.SellItems) do
        if needsPrice(item) then heldCount += 1 end
    end
    -- Pricing and permission to list are independent. Changing tabs never enables a rule.
    local counts = { All = total, Active = total - heldCount, ["Needs price"] = heldCount }
    local selected = app.SellFilter or "All"
    if counts[selected] == 0 then
        selected = total > 0 and heldCount == 0 and "Active" or "All"
    end
    local narrow = window.InnerWidth < 440
    app.SellFilter = selected
    local labels, keys, current = {}, {}
    for _, key in ipairs({ "All", "Active", "Needs price" }) do
        local text = key .. (narrow and "\n" or " ") .. "(" .. counts[key] .. ")"
        table.insert(labels, text)
        keys[text] = key
        if key == selected then current = text end
    end
    local filter
    local tabs = Components.Segments(page, labels, current, function(text)
        selected = keys[text]
        app.SellFilter = selected
        filter()
    end)
    tabs.Name = "SellFilters"
    tabs.Position = UDim2.fromOffset(0, 46)

    local copyWidth = compact and 146 or 178
    local copy = Layout.Action(page, "Copy from Watchlist", copyWidth, 0, function()
        local count, skipped = Presets.copyToSell(state)
        if not count then app.Toasts:Push(skipped) return end
        if count == 0 then app.Toasts:Push("No new individual items to copy. Pet tiers stay on the watchlist.") return end
        app.SellFilter, app.SellQuery = "Needs price", ""
        window:SellRulesChanged()
        window:SelectTab("Sell")
        app.Toasts:Push(("%d copied on hold  •  %d skipped. Set prices before enabling."):format(count, skipped))
    end)
    copy.Position, copy.Size = UDim2.new(1, 0, 0, 117), UDim2.fromOffset(copyWidth, 38)
    if compact then copy.TextSize = 12 end

    local search = Instance.new("TextBox")
    search.Name = "SellSearch"
    search.BackgroundColor3 = colors.Chrome
    search.Size = UDim2.new(1, -copyWidth - 8, 0, 38)
    search.Position = UDim2.fromOffset(0, 98)
    search.Text, search.ClearTextOnFocus = app.SellQuery or "", false
    search.Font, search.TextSize = Theme.FontBold, 13
    search.TextXAlignment = Enum.TextXAlignment.Left
    search.PlaceholderText = "Search sell list"
    search.PlaceholderColor3, search.TextColor3 = colors.Muted, colors.Text
    search.ClipsDescendants = true
    search.Parent = page
    Layout.Round(search, 10)
    Frost.border(search)
    Instance.new("UIPadding", search).PaddingLeft = UDim.new(0, 39)
    Frost.icon(search, "Search", 17, -26)

    local main = Layout.Round(Layout.Row(page, 0), 16)
    main.Name = "SellTable"
    main.BackgroundColor3, main.BackgroundTransparency = Color3.fromRGB(19, 36, 57), 0
    Frost.border(main)
    local status = Layout.Text(page, "", 12, colors.Accent)
    status.Name = "SellStatus"
    status.Size, status.Position = UDim2.new(1, 0, 0, 26), UDim2.fromOffset(0, 136)
    local previous
    window.DrawSellStatus = function()
        local value = app.Selling and app.Selling.status or "Checking sell rules"
        if value == previous then return end
        status.Text = value
        previous = value
    end
    window.SyncAutomation = function()
        setSell(state.SellEnabled)
        status.Visible = state.SellEnabled == true
        local top = status.Visible and 164 or 142
        main.Size, main.Position = UDim2.new(1, 0, 1, -top), UDim2.fromOffset(0, top)
        window.DrawSellStatus()
    end
    window.SyncAutomation()
    local list = Layout.List(main, 0)
    list.Name = "SellRows"
    window.RuleList = list

    local empty = Layout.Row(main, 64)
    empty.Position = UDim2.new(0, 0, 0.5, -32)
    local symbol = Layout.Text(empty, utf8.char(0x2744), 28, colors.AccentSoft)
    symbol.TextXAlignment = Enum.TextXAlignment.Center
    symbol.Size = UDim2.new(1, 0, 0, 32)
    local message = Layout.Text(empty, "", 14, colors.Muted)
    message.TextXAlignment = Enum.TextXAlignment.Center
    message.Position = UDim2.fromOffset(0, 36)
    message.Size = UDim2.new(1, 0, 0, 26)

    local rows = {}
    for i, item in ipairs(state.SellItems) do
        local row = Layout.Row(list, compact and 64 or 69)
        local titleText, icon = Picker.describe(app, item)
        local finish = Picker.finishLabel(item)
        local held = needsPrice(item)
        local priceText = item.price and (Layout.Amount(item.price) .. " gems each") or (item.rapPercent and ("%d%% of live RAP"):format(100 + item.rapPercent) or "On hold  •  Needs price")
        local tile = Picker.tile(row, titleText, icon, item.tier, compact and 38 or 46)
        tile.Position = UDim2.new(0, compact and 10 or 22, 0.5, compact and -19 or -23)
        local label = Layout.Text(row, titleText, compact and 13 or 15, colors.Text, true)
        label.Name = "SellItemName"
        label.Position = UDim2.new(0, compact and 58 or 76, 0, compact and 12 or 14)
        label.Size = UDim2.new(1, compact and -120 or -170, 0, 20)
        local meta = Layout.Text(row, (item.class or item.tier or "Item") .. "  •  " .. (finish or "Standard") .. "  •  " .. priceText, 11, colors.Muted, true)
        meta.Position = UDim2.new(0, compact and 58 or 76, 0, compact and 34 or 38)
        meta.Size = UDim2.new(1, compact and -120 or -170, 0, 16)
        local edit = Layout.Action(row, "", 1, compact and 56 or 68, function() Editor.Open(app, i, true) end)
        edit.Name = "EditSellItem"
        edit.BackgroundTransparency = 1
        edit.Size = UDim2.new(1, compact and -56 or -68, 1, 0)
        local switch = Components.Switch(row, item.enabled ~= false, function(value)
            if value and held then
                app.Toasts:Push("Choose a price before enabling this rule.")
                Editor.Open(app, i, true)
                return false
            end
            item.enabled = value
            window:SellRulesChanged()
        end, app)
        switch.Position = UDim2.new(1, compact and -10 or -18, 0.5, 0)
        if held then meta.TextColor3 = colors.Warning end
        rows[#rows + 1] = { row = row, group = held and "Needs price" or "Active",
            text = (titleText .. " " .. (item.name or "") .. " " .. (item.uid or "") .. " " .. meta.Text):lower() }
    end

    filter = function()
        list:SetAttribute("Group", selected)
        app.SellQuery = search.Text
        local term = search.Text:lower()
        local visible = 0
        for _, record in ipairs(rows) do
            local show = (selected == "All" or record.group == selected) and record.text:find(term, 1, true) ~= nil
            record.row.Visible = show
            if show then visible += 1 end
        end
        empty.Visible = visible == 0
        message.Text = if total == 0 then "No sell items yet. Add one to list it automatically."
            elseif counts[selected] > 0 then "No matching items."
            elseif selected == "Active" then "Set a price to see items here."
            else "All items have a price."
        list.CanvasPosition = Vector2.zero
    end
    search:GetPropertyChangedSignal("Text"):Connect(filter)
    filter()
    if app.ItemDraft then ItemsTab.Drawer(page, app) end
end

return SellTab