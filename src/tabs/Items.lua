local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Editor = Runtime.LoadModule("src/ui/ItemEditor.lua")
local Picker = Runtime.LoadModule("src/ui/ItemPicker.lua")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local colors = Theme.Colors
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local WatchTable = Runtime.LoadModule("src/ui/WatchTable.lua")
local TierPrices = Runtime.LoadModule("src/ui/TierPrices.lua")
local Rap = Runtime.LoadModule("src/core/Rap.lua")
local Watchlist = {}

local function drawer(page, app)
    local window = app.Window
    local width = math.min(window.Width, 458)
    local outsideWidth = window.Width - width
    -- Absorb clicks through gaps in the editor without dismissing the draft.
    local cover = Layout.Round(Instance.new("TextButton"), 11)
    cover.Name, cover.Text, cover.Selectable = "DrawerShield", "", false
    cover.Position = UDim2.fromOffset(-window.Origin.X.Offset, -window.Origin.Y.Offset)
    cover.Size = UDim2.fromOffset(window.Width, window.Height)
    cover.BackgroundColor3, cover.BackgroundTransparency = colors.Black, 0.26
    cover.ZIndex, cover.AutoButtonColor = 4, false
    cover.Parent = page
    if outsideWidth > 0 then
        local outside = Layout.Action(page, "", outsideWidth, 0, function()
            app.TierDraft, app.ItemDraft, app.ItemIndex, app.ItemSource, app.Picking = nil, nil, nil, nil, nil
            app.MultiFinish, app.PickerQuery, app.ItemSell = nil, nil, nil
            window:SelectTab(window.Selected == "Sell" and "Sell" or "Items")
        end)
        outside.Name = "DismissDrawer"
        outside.AnchorPoint, outside.Position = Vector2.zero, cover.Position
        outside.Size = UDim2.fromOffset(outsideWidth, window.Height)
        outside.BackgroundTransparency, outside.AutoButtonColor, outside.ZIndex = 1, false, 5
    end
    local panel = Layout.Round(Layout.Row(page, 0), 18)
    panel.Name = "EditorSheet"
    panel.Size = UDim2.fromOffset(width, window.Height)
    panel.Position = UDim2.fromOffset(outsideWidth - window.Origin.X.Offset, -window.Origin.Y.Offset)
    panel.BackgroundTransparency, panel.BackgroundColor3 = 0, Color3.fromRGB(20, 38, 60)
    panel.Active, panel.ZIndex = true, 5
    Frost.border(panel)
    Frost.line(panel, 72)
    local inner = Layout.Row(panel, 0)
    inner.Name = window.Split and "Inspector" or "Editor"
    local pad = window.Compact and 14 or 22
    inner.Size, inner.Position = UDim2.new(1, -pad*2, 1, -34), UDim2.fromOffset(pad, 16)
    if app.TierDraft then TierPrices.editor(inner, app) else Editor.Mount(inner, app) end
    if not window.Compact and app.State.Motion ~= false and not app.LowDetail and not GuiService.ReducedMotionEnabled then
        local goal = panel.Position
        panel.Position += UDim2.fromOffset(28, 0)
        TweenService:Create(panel, TweenInfo.new(0.18, Enum.EasingStyle.Quart), { Position = goal }):Play()
    end
end

function Watchlist.Mount(page, app)
    local window = app.Window
    local compact = window.InnerWidth < 730
    local items = app.State.Items
    local heading = Layout.Row(page, 42)
    Frost.heading(heading, "Watchlist", window.Compact)
    local add = Layout.Action(heading, "Add item", window.Compact and 116 or 131, 0, function() Editor.Open(app) end, "primary")
    add.Name = "NewWatchItem"
    Frost.action(add, "Plus", window.Compact and 12 or 16)
    local inset = TierPrices.cards(page, app)
    local main = Layout.Round(Layout.Row(page, 0), 16)
    main.Name = "WatchTable"
    main.BackgroundColor3, main.BackgroundTransparency = Color3.fromRGB(19, 36, 57), 0
    Frost.border(main)
    main.Size, main.Position = UDim2.new(1, 0, 1, -inset), UDim2.fromOffset(0, inset)
    local rows = {}
    local function sortRows()
        local key = app.ItemSort or "Default"
        table.sort(rows, function(a, b)
            if key == "Default" then return a.index < b.index end
            if key == "Variant" and a.meta ~= b.meta then return a.meta < b.meta end
            if key == "RAP" and a.value ~= b.value then return (a.value or 0) < (b.value or 0) end
            if key == "Highest" and a.item.maxGems ~= b.item.maxGems then return a.item.maxGems > b.item.maxGems end
            if key == "Price" and a.item.maxGems ~= b.item.maxGems then return a.item.maxGems < b.item.maxGems end
            if a.text ~= b.text then return a.text < b.text end
            return a.index < b.index
        end)
        for i, record in ipairs(rows) do record.row.LayoutOrder = i end
    end
    local list, search, counters, filter
    local function sort(key)
        app.ItemSort = key
        sortRows()
        list.CanvasPosition = Vector2.zero
    end
    list, search, counters = WatchTable.mount(main, app, compact, function() filter(true) end, sort)
    list.Name = "WatchRows"
    window.RuleList = list
    local empty = Layout.Row(main, 64)
    empty.Position = UDim2.new(0, 0, 0.5, 16)
    local symbol = Layout.Text(empty, utf8.char(0x2744), 28, colors.AccentSoft)
    symbol.TextXAlignment = Enum.TextXAlignment.Center
    symbol.Size = UDim2.new(1, 0, 0, 32)
    local message = Layout.Text(empty, "", 14, colors.Muted)
    message.TextXAlignment = Enum.TextXAlignment.Center
    message.Position = UDim2.fromOffset(0, 36)
    message.Size = UDim2.new(1, 0, 0, 26)
    filter = function(animate, keepScroll)
        local all, enabled, review = 0, 0, 0
        local visible = 0
        local term = search.Text:lower()
        app.ItemQuery = search.Text
        for _, record in ipairs(rows) do
            local broad = record.item.tier and not record.item.name and not record.item.uid
            local included = not broad or app.ShowTierRules == true
            if included then
                all += 1
                if record.item.enabled ~= false then enabled += 1 end
                if record.warn then review += 1 end
            end
            local show = included and record.text:find(term, 1, true) ~= nil
                and (app.ItemFilter ~= "Enabled" or record.item.enabled ~= false)
                and (app.ItemFilter ~= "Disabled" or record.item.enabled == false)
                and (app.ItemFilter ~= "Review" or record.warn)
            record.row.Visible = show
            if show then
                visible += 1
                if animate and app.State.Motion ~= false and visible <= 10 and not app.LowDetail and not GuiService.ReducedMotionEnabled then
                    record.name.TextTransparency = 0.65
                    TweenService:Create(record.name, TweenInfo.new(0.18), { TextTransparency = 0 }):Play()
                end
            end
        end
        counters(all, enabled, review)
        empty.Visible = visible == 0
        message.Text = all == 0 and "Your watchlist is empty." or "No matching items."
        if not keepScroll then list.CanvasPosition = Vector2.zero end
    end
    local liveRows = {}
    for i, item in ipairs(items) do
        local row = Layout.Row(list, compact and 64 or 69)
        local titleText, icon = Picker.describe(app, item)
        local finish = Picker.finishLabel(item)
        local meta = (item.class or item.tier or "Item") .. " " .. (finish or "Standard")
        local tile = Picker.tile(row, titleText, icon, item.tier, compact and 38 or 46)
        tile.Position = UDim2.new(0, compact and 10 or 22, 0.5, compact and -19 or -23)
        local label, showRap = WatchTable.row(row, item, titleText, finish, compact)
        local warn = showRap(item.rap)
        local edit = Layout.Action(row, "", 1, 80, function() Editor.Open(app, i) end)
        edit.Name = "EditItem"
        edit.BackgroundTransparency = 1
        edit.Size = UDim2.new(1, compact and -50 or -95, 1, 0)
        local switch = Components.Switch(row, item.enabled ~= false, function(value)
            item.enabled, item.groupPaused = value, nil
            if item.tier then
                for _, other in ipairs(app.State.Items) do
                    if other.tier == item.tier then other.groupPaused = nil end
                end
            end
            if app.ItemIndex == i and app.ItemDraft then app.ItemDraft.enabled = value end
            window:RulesChanged()
            if item.tier and not app.ItemDraft then window:SelectTab("Items") return false end
            filter(false, true)
        end, app)
        switch.Position = UDim2.new(1, compact and -10 or -59, 0.5, 0)
        table.insert(rows, { value = item.rap, index = i, row = row, item = item, name = label, warn = warn, tile = tile, icon = icon, meta = meta,
            text = (titleText .. " " .. meta .. " " .. (item.name or "") .. " " .. (item.uid or "")):lower() })
        local read = not item.rap and Rap.reader(item)
        if read then
            table.insert(liveRows, { read = read, show = showRap, record = rows[#rows] })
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
                    local warn = entry.show(value)
                    if warn ~= record.warn then refilter = true end
                    record.warn, record.value = warn, value
                    if app.ItemSort == "RAP" then refilter = true end
                end
            end
            if refilter then
                if app.ItemSort == "RAP" then sortRows() end
                filter(false, true)
            end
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
                    record.tile = Picker.tile(record.row, name, icon, item.tier, compact and 38 or 46)
                    record.tile.Position = UDim2.new(0, compact and 10 or 22, 0.5, compact and -19 or -23)
                    record.icon, record.name.Text = icon, name
                    record.text = (name .. " " .. record.meta .. " " .. (item.name or "") .. " " .. (item.uid or "")):lower()
                end
            end
            sortRows()
            filter(false, true)
        end)
    end
    search:GetPropertyChangedSignal("Text"):Connect(function() filter(true) end)
    filter(false)
    if app.ItemDraft or app.TierDraft then drawer(page, app) end
end

-- Reused by the Sell tab so both lists share the same editor sheet.
Watchlist.Drawer = drawer

return Watchlist
