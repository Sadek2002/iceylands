local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Editor = Runtime.LoadModule("src/ui/ItemEditor.lua")
local Picker = Runtime.LoadModule("src/ui/ItemPicker.lua")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local colors = Theme.Colors
local Badges = Runtime.LoadModule("src/ui/Badges.lua")
local TierPrices = Runtime.LoadModule("src/ui/TierPrices.lua")
local Rap = Runtime.LoadModule("src/core/Rap.lua")
local Watchlist = {}

local function cell(parent, text, x, width, tint, bold)
    local label = Layout.Text(parent, text, 13, tint, bold)
    label.Position = UDim2.new(x < 0 and 1 or 0, x, 0, 0)
    label.Size = UDim2.new(width < 0 and 1 or 0, width, 1, 0)
    return label
end

function Watchlist.Mount(page, app)
    if app.TierDraft then return TierPrices.editor(page, app) end
    local window = app.Window
    local compact = window.Compact
    local items = app.State.Items
    local split = window.Split and app.ItemDraft ~= nil
    if app.ItemDraft then
        if not split then
            Editor.Mount(page, app)
            return
        end
        local panel = Layout.Row(page, 0)
        panel.Name = "Inspector"
        panel.Size = UDim2.new(0, 303, 1, 0)
        panel.Position = UDim2.new(1, -303, 0, 0)
        local divider = Layout.Row(page, 0)
        divider.Size = UDim2.new(0, 1, 1, 0)
        divider.Position = UDim2.new(1, -320, 0, 0)
        divider.BackgroundColor3 = colors.PanelLight
        divider.BackgroundTransparency = 0
        Editor.Mount(panel, app)
    end
    local main = Layout.Row(page, 0)
    local inset = split and 0 or 113
    main.Size = UDim2.new(1, split and -337 or 0, 1, -inset)
    main.Position = UDim2.fromOffset(0, inset)
    if not split then TierPrices.cards(page, app) end
    local heading = Layout.Row(main, 38)
    local title = Layout.Text(heading, "Watchlist", 21, colors.Text, true)
    title.Size = UDim2.new(0, 115, 1, 0)
    local count = Layout.Text(heading, "", 13, colors.AccentSoft, true)
    count.Position = UDim2.fromOffset(116, 6)
    count.Size = UDim2.fromOffset(34, 26)
    count.BackgroundColor3 = colors.PanelLight
    count.BackgroundTransparency = 0.3
    count.TextXAlignment = Enum.TextXAlignment.Center
    Layout.Round(count, 7)
    Layout.Action(heading, "+ Add item", 112, 6, function() Editor.Open(app) end, "primary")
    local search = Instance.new("TextBox")
    search.Name = "Search"
    search.BackgroundColor3 = colors.Panel
    search.Size = UDim2.new(1, compact and 0 or -300, 0, 38)
    search.Position = UDim2.fromOffset(0, 52)
    search.Font = Theme.Font
    search.TextSize = 13
    search.TextXAlignment = Enum.TextXAlignment.Left
    search.PlaceholderText = "Search items..."
    search.PlaceholderColor3 = colors.Muted
    search.TextColor3 = colors.Text
    search.Text = app.ItemQuery or ""
    search.ClearTextOnFocus = false
    search.ClipsDescendants = true
    search.Parent = main
    Layout.Round(search)
    Instance.new("UIPadding", search).PaddingLeft = UDim.new(0, 10)
    local columns = Layout.Row(main, 26)
    local top = compact and 143 or 104
    columns.Position = UDim2.fromOffset(0, top)
    columns.Size = UDim2.new(1, -9, 0, 26)
    local priceX = compact and -154 or -265
    local list = Layout.List(main, top + 32)
    local rows = {}
    local headers = {}
    local function sortRows()
        local key = app.ItemSort or "Name"
        for name, button in pairs(headers) do
            button.TextColor3 = key == name and colors.AccentSoft or colors.Muted
        end
        table.sort(rows, function(a, b)
            if key == "Price" and a.item.maxGems ~= b.item.maxGems then
                return a.item.maxGems < b.item.maxGems
            end
            if key == "Status" and (a.item.enabled == false) ~= (b.item.enabled == false) then
                return a.item.enabled ~= false
            end
            if a.text ~= b.text then return a.text < b.text end
            return a.index < b.index
        end)
        for i, record in ipairs(rows) do record.row.LayoutOrder = i end
    end
    local function headingButton(text, key, x, width)
        local button = Layout.Action(columns, text, width, 0, function()
            app.ItemSort = key
            sortRows()
            list.CanvasPosition = Vector2.zero
        end)
        button.AnchorPoint = Vector2.zero
        button.Position = UDim2.new(x < 0 and 1 or 0, x, 0, 0)
        button.Size = UDim2.fromOffset(width, 26)
        button.BackgroundTransparency = 1
        button.TextSize = 12
        button.TextXAlignment = Enum.TextXAlignment.Left
        headers[key] = button
    end
    headingButton("Item", "Name", 10, 78)
    headingButton("Max price", "Price", priceX, 85)
    if not compact then cell(columns, "RAP", -157, 70, colors.Muted) end
    headingButton("Enabled", "Status", -63, 63)
    local empty = Layout.Row(main, 64)
    empty.Position = UDim2.new(0, 0, 0.5, math.floor(top / 2) - 16)
    local symbol = Layout.Text(empty, utf8.char(0x2744), 28, colors.AccentSoft)
    symbol.TextXAlignment = Enum.TextXAlignment.Center
    symbol.Size = UDim2.new(1, 0, 0, 32)
    local message = Layout.Text(empty, "", 14, colors.Muted)
    message.TextXAlignment = Enum.TextXAlignment.Center
    message.Position = UDim2.fromOffset(0, 36)
    message.Size = UDim2.new(1, 0, 0, 26)
    local function filter(animate, keepScroll)
        local visible = 0
        local term = search.Text:lower()
        app.ItemQuery = search.Text
        for _, record in ipairs(rows) do
            local show = record.text:find(term, 1, true) ~= nil
                and (app.ItemFilter ~= "Enabled" or record.item.enabled ~= false)
                and (app.ItemFilter ~= "Disabled" or record.item.enabled == false)
                and (app.ItemFilter ~= "Review" or record.warn)
            record.row.Visible = show
            if show then
                visible += 1
                if animate and visible <= 10 and not app.LowDetail and not GuiService.ReducedMotionEnabled then
                    record.name.TextTransparency = 0.65
                    TweenService:Create(record.name, TweenInfo.new(0.18), { TextTransparency = 0 }):Play()
                end
            end
        end
        count.Text = tostring(visible)
        empty.Visible = visible == 0
        message.Text = #items == 0 and "Your watchlist is empty." or "No matching items."
        if not keepScroll then list.CanvasPosition = Vector2.zero end
    end
    local filters = Components.Segments(main, { "All", "Enabled", "Disabled", "Review" }, app.ItemFilter or "All", function(value)
        app.ItemFilter = value
        filter(true)
    end)
    filters.Position = compact and UDim2.fromOffset(0, 98) or UDim2.new(1, -290, 0, 52)
    filters.Size = compact and UDim2.new(1, 0, 0, 38) or UDim2.fromOffset(290, 38)
    local liveRows = {}
    for i, item in ipairs(items) do
        local row = Layout.Row(list, 64)
        local selected = i == app.ItemIndex
        row.BackgroundTransparency = selected and 0.14 or 0.63
        row.BackgroundColor3 = selected and colors.PanelLight or colors.Panel
        Layout.Round(row, 6)
        local titleText, icon = Picker.describe(app, item)
        local finish = Picker.finishLabel(item)
        local meta = item.class or item.tier or "Item"
        if finish then meta ..= "  /  " .. finish:gsub("Golden", "Gold") end
        if item.partial then meta ..= "  /  Partial (manual only)" end
        local tile = Picker.tile(row, titleText, icon, item.tier, 36)
        local label = cell(row, titleText, 52, priceX - 60, colors.Text, true)
        label.Position = UDim2.fromOffset(52, 9)
        label.Size = UDim2.new(1, priceX - 60, 0, 23)
        local details = cell(row, meta, 52, priceX - 60, colors.Muted)
        details.Position = UDim2.fromOffset(52, 32)
        details.Size = label.Size
        local warn = not item.rap or item.maxGems > item.rap
        local price = cell(row, Layout.Amount(item.maxGems), priceX, compact and 88 or 104, colors.AccentSoft, true)
        local rap = cell(row, Layout.Amount(item.rap), compact and priceX or -157, 90, warn and colors.Warning or colors.Muted)
        if compact then
            price.Position = UDim2.new(1, priceX, 0, 9)
            price.Size = UDim2.fromOffset(88, 23)
            rap.Position = UDim2.new(1, priceX, 0, 32)
            rap.Size = price.Size
            rap.TextSize = 11
            if item.rap then rap.Text = "RAP " .. rap.Text end
        end
        if #price.Text <= 8 then
            local gem = Layout.Row(row, 16)
            gem.Size = UDim2.fromOffset(16, 16)
            gem.Position = UDim2.new(1, priceX, 0, compact and 12 or 24)
            Badges.mount(gem, "Gem")
            price.Position += UDim2.fromOffset(19, 0)
            price.Size -= UDim2.fromOffset(19, 0)
        end
        local edit = Layout.Action(row, "", 1, 80, function() Editor.Open(app, i) end)
        edit.Name = "EditItem"
        edit.BackgroundTransparency = 1
        edit.Size = UDim2.new(1, -80, 1, 0)
        Components.Switch(row, item.enabled ~= false, function(value)
            item.enabled, item.groupPaused = value, nil
            if item.tier then
                for _, other in ipairs(app.State.Items) do
                    if other.tier == item.tier then other.groupPaused = nil end
                end
            end
            if app.ItemIndex == i and app.ItemDraft then app.ItemDraft.enabled = value end
            window:RulesChanged()
            if item.tier and not split then window:SelectTab("Items") return false end
            if app.ItemSort == "Status" then sortRows() end
            if app.ItemFilter == "Enabled" or app.ItemFilter == "Disabled" then filter(false) end
        end, app)
        table.insert(rows, { index = i, row = row, item = item, name = label, warn = warn, tile = tile, icon = icon, meta = meta,
            text = (titleText .. " " .. meta .. " " .. (item.name or "") .. " " .. (item.uid or "")):lower() })
        local read = not item.rap and Rap.reader(item)
        if read then
            table.insert(liveRows, { read = read, label = rap, record = rows[#rows] })
        end
    end
    sortRows()
    if #liveRows > 0 then
        window:Poll(list, function(current)
            local refilter = false
            for _, entry in ipairs(liveRows) do
                local value = entry.read()
                if not current() then return end
                if value ~= entry.value then
                    entry.value = value
                    local record = entry.record
                    local warn = not value or record.item.maxGems > value
                    if warn ~= record.warn then refilter = true end
                    record.warn = warn
                    entry.label.Text = (compact and value and "RAP " or "") .. Layout.Amount(value)
                    entry.label.TextColor3 = warn and colors.Warning or colors.Muted
                end
            end
            if refilter and app.ItemFilter == "Review" then filter(false, true) end
        end)
    end
    if app.Catalog then
        app.Catalog.observe(list, function()
            if not list.Parent then return end
            for _, record in ipairs(rows) do
                local item = record.item
                local name, icon = Picker.describe(app, item)
                if name ~= record.name.Text or icon ~= record.icon then
                    record.tile:Destroy()
                    record.tile = Picker.tile(record.row, name, icon, item.tier, 36)
                    record.icon, record.name.Text = icon, name
                    record.text = (name .. " " .. record.meta .. " " .. (item.name or "") .. " " .. (item.uid or "")):lower()
                end
            end
            sortRows()
            filter(false)
        end)
    end
    search:GetPropertyChangedSignal("Text"):Connect(function() filter(true) end)
    filter(false)
end

return Watchlist
