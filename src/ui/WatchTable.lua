local Runtime = _G.IceylandsLoader
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local colors = Theme.Colors
local Badges = Runtime.LoadModule("src/ui/Badges.lua")
local WatchTable = {}

local function tag(row, text, small, category)
    local label = Layout.Text(row, text, small and 10 or 12, colors.Muted, true)
    label.Name = "Variant"
    label.TextXAlignment = Enum.TextXAlignment.Center
    if small then
        local x = 56 + math.min(#category * 7 + 7, 57)
        label.Position = UDim2.fromOffset(x, 32)
        label.Size = UDim2.fromOffset(math.min(85, #text * 6 + 8), 18)
    else
        label.Position = UDim2.new(0.405, 0, 0.5, -11)
        label.Size = UDim2.fromOffset(math.min(116, #text * 7 + 16), 22)
    end
    Frost.variant(label)
    return label
end

function WatchTable.mount(main, app, small, apply, sort)
    local toolbar = Layout.Row(main, small and 104 or 69)
    local search = Instance.new("TextBox")
    search.Name = "Search"
    search.BackgroundColor3 = colors.Chrome
    search.Size = small and UDim2.new(1, -68, 0, 38) or UDim2.fromOffset(205, 38)
    search.Position = small and UDim2.fromOffset(10, 10) or UDim2.new(1, -270, 0, 15)
    search.Font, search.TextSize = Theme.FontBold, 13
    search.TextXAlignment = Enum.TextXAlignment.Left
    search.PlaceholderText = "Search items"
    search.PlaceholderColor3, search.TextColor3 = colors.Muted, colors.Text
    search.Text, search.ClearTextOnFocus = app.ItemQuery or "", false
    search.ClipsDescendants = true
    search.Parent = toolbar
    Layout.Round(search, 10)
    Frost.border(search)
    Instance.new("UIPadding", search).PaddingLeft = UDim.new(0, 39)
    Frost.icon(search, "Search", 17, -26)
    local menu
    local toggle = Layout.Action(toolbar, "↕", 38, small and 10 or 18, function() menu.Visible = not menu.Visible end)
    toggle.Name = "SortItems"
    toggle.Size = UDim2.fromOffset(38, 38)
    toggle.Position = UDim2.new(1, small and -10 or -18, 0, small and 29 or 34)
    Frost.icon(toggle, "Sort", 17, 10, colors.Text, toggle)
    Frost.border(toggle)
    menu = Layout.Round(Layout.Row(main, 212), 12)
    menu.BackgroundColor3, menu.BackgroundTransparency = colors.Chrome, 0
    local space = app.Window.Height - app.Window.Origin.Y.Offset - (app.Window.Wide and 0 or 65) - main.Position.Y.Offset
    menu.Position, menu.Size = UDim2.new(1, -186, 0, math.min(space-216, small and 50 or 58)), UDim2.fromOffset(175, 212)
    menu.Visible, menu.ZIndex = false, 5
    menu.Name = "SortMenu"
    Frost.border(menu)
    local filters = Layout.Row(toolbar, 38)
    filters.Position = UDim2.fromOffset(small and 7 or 18, small and 55 or 15)
    filters.Size = small and UDim2.new(1, -14, 0, 38) or UDim2.fromOffset(330, 38)
    local choices = {}
    local function selectFilter(name)
        menu.Visible = false
        app.ItemFilter = name
        apply(true)
    end
    local function toggleStatus()
        selectFilter(app.ItemFilter == "Disabled" and "Enabled" or "Disabled")
    end
    for i, key in ipairs({ "All", "Enabled", "Review" }) do
        local b = Layout.Action(filters, key == "All" and "All items" or key, 1, 0, function()
            -- The first tap selects Enabled. A second tap shows the disabled rules.
            selectFilter(key == "Enabled" and app.ItemFilter == "Enabled" and "Disabled" or key)
        end)
        if key == "Enabled" then b.Name = "StatusFilter" end
        b.Position = UDim2.new(i / 3, -1, 0.5, 0)
        b.Size = UDim2.new(1 / 3, -2, 1, 0)
        b.TextSize = small and 11 or 13
        b.BackgroundColor3 = colors.Selected
        local padding = Instance.new("UIPadding", b)
        if small then
            b.TextScaled = true
            Instance.new("UITextSizeConstraint", b).MaxTextSize = 11
        end
        local value = Layout.Round(Layout.Text(b, "", 11, colors.Muted, true), 6)
        value.BackgroundColor3, value.BackgroundTransparency = colors.Stroke, 0.35
        value.Position = UDim2.new(1, 0, 0.5, -9)
        value.TextXAlignment = Enum.TextXAlignment.Center
        choices[key] = { button = b, count = value, padding = padding }
    end
    local tierToggle
    for i, option in ipairs({ "Default", "Name", "Lowest price", "Highest price", "Disabled", "Show tier rules" }) do
        local b = Layout.Action(menu, option, 1, 5, function()
            menu.Visible = false
            if i == 5 then selectFilter("Disabled")
            elseif i == 6 then
                app.ShowTierRules = not app.ShowTierRules
                tierToggle.Text = app.ShowTierRules and "Hide tier rules" or "Show tier rules"
                selectFilter("All")
            else
                sort(({ "Default", "Name", "Price", "Highest" })[i])
            end
        end)
        b.Position, b.Size = UDim2.new(1, -5, 0, 21 + (i-1)*34), UDim2.new(1, -10, 0, 32)
        b.BackgroundTransparency = 1
        if i == 6 then
            tierToggle = b
            if app.ShowTierRules then b.Text = "Hide tier rules" end
        end
    end
    Frost.line(main, small and 103 or 68)
    local list, status = WatchTable.columns(main, small, sort, toggleStatus)
    return list, search, function(all, enabled, review)
        local filter = app.ItemFilter or "All"
        local disabled = filter == "Disabled"
        local nums = { All = all, Enabled = disabled and (all - enabled) or enabled, Review = review }
        choices.Enabled.button.Text = disabled and "Disabled" or "Enabled"
        if status then
            status.Text = disabled and "Disabled" or "Active"
            status.TextColor3 = (disabled or filter == "Enabled") and colors.Accent or colors.Muted
        end
        for key, entry in pairs(choices) do
            local selected = filter == key or (key == "Enabled" and disabled)
            entry.button.BackgroundTransparency = selected and 0 or 1
            entry.button.TextColor3 = selected and colors.Accent or colors.Muted
            local text = tostring(nums[key])
            local width = 24 + math.max(0, #text - 2) * 7
            entry.padding.PaddingRight = UDim.new(0, width + 5)
            entry.count.Size = UDim2.fromOffset(width, 18)
            entry.count.Text, entry.count.TextColor3 = text, entry.button.TextColor3
        end
    end
end

function WatchTable.columns(main, small, sort, toggleStatus)
    local top = small and 104 or 108
    local status
    if not small then
        local header = Layout.Row(main, 39)
        header.Position = UDim2.fromOffset(0, 69)
        header.BackgroundColor3, header.BackgroundTransparency = colors.Background, 0
        local function col(label, scale, x, onClick)
            local button = Layout.Action(header, label, 87, 0, onClick)
            button.Position = UDim2.new(scale, x+87, 0.5, 0)
            button.TextXAlignment = Enum.TextXAlignment.Left
            button.TextSize, button.TextColor3, button.BackgroundTransparency = 12, colors.Muted, 1
            return button
        end
        col("Item", 0, 22, function() sort("Name") end)
        col("Variant", 0.405, 0, function() sort("Variant") end)
        col("Max / item", 0.565, 0, function() sort("Price") end)
        col("RAP", 0.725, 0, function() sort("RAP") end)
        status = col("Active", 1, -97, toggleStatus)
        status.Name = "StatusColumn"
        Frost.line(header, 38)
    end
    local list = Layout.List(main, top)
    local padding = list:FindFirstChildOfClass("UIPadding")
    padding.PaddingLeft, padding.PaddingTop, padding.PaddingRight = UDim.new(), UDim.new(), UDim.new()
    list:FindFirstChildOfClass("UIListLayout").Padding = UDim.new()
    return list, status
end

function WatchTable.row(row, item, title, finish, small)
    local x = small and 56 or 80
    local label = Layout.Text(row, title, small and 13 or 15, colors.Text, true)
    label.Position, label.Size = UDim2.fromOffset(x, 10), small and UDim2.new(1, -x-124, 0, 21) or UDim2.new(0.405, -x-9, 0, 24)
    local category = item.class or item.tier or "Item"
    local details = Layout.Text(row, category .. (item.partial and "  /  Partial" or ""), small and 11 or 12, colors.Muted, true)
    details.Position = UDim2.fromOffset(x, small and 31 or 34)
    details.Size = small and UDim2.fromOffset(math.min(55, #category * 7 + 4), 20) or label.Size
    local variant = (finish or "Standard"):gsub("Golden", "Gold"):gsub(", ", " + ")
    tag(row, variant, small, category)
    local price = Layout.Text(row, Layout.Amount(item.maxGems), small and 12 or 14, colors.Text, true)
    local gem = Layout.Row(row, small and 16 or 19)
    gem.Position = small and UDim2.new(1, -122, 0, 23) or UDim2.new(0.565, 0, 0, 24)
    gem.Size = UDim2.fromOffset(small and 16 or 20, small and 16 or 19)
    Badges.mount(gem, "Gem")
    price.Position = small and UDim2.new(1, -103, 0, 0) or UDim2.new(0.565, 28, 0, 0)
    price.Size = small and UDim2.new(0, 55, 1, 0) or UDim2.new(0.16, -32, 1, 0)
    if #price.Text > 7 then
        price.TextScaled = true
        Instance.new("UITextSizeConstraint", price).MaxTextSize = 13
    end
    local rap = Layout.Text(row, "", 14, colors.Muted, true)
    rap.TextScaled = true
    Instance.new("UITextSizeConstraint", rap).MaxTextSize = 14
    rap.Name = "ReferencePrice"
    rap.Visible = not small
    local warning = Frost.icon(row, "Warning", 15, 0, colors.Warning)
    warning.Position = UDim2.new(0.725, 0, 0.5, -8)
    local function showRap(value)
        local warn = not value or item.maxGems > value
        warning.Visible = not small and warn
        local inset = warn and 19 or 0
        rap.Position = UDim2.new(0.725, inset, 0, 0)
        rap.Size = UDim2.new(0.275, -102-inset, 1, 0)
        rap.Text, rap.TextColor3 = Layout.Amount(value), warn and colors.Warning or colors.Muted
        return warn
    end
    if not small then
        Frost.icon(row, "Next", 16, 0).Position = UDim2.new(1, -34, 0.5, -8)
    end
    Frost.line(row, small and 63 or 68)
    return label, showRap
end
return WatchTable
