local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Editor = Runtime.LoadModule("src/studio/Editor.lua")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local colors = Theme.Colors
local Watchlist = {}

local function cell(parent, text, x, width, tint, bold)
    local label = Layout.Text(parent, text, 13, tint, bold)
    label.Position = UDim2.new(x < 0 and 1 or 0, x, 0, 0)
    label.Size = UDim2.new(width < 0 and 1 or 0, width, 1, 0)
    return label
end

function Watchlist.Mount(page, app)
    local window = app.Window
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
    main.Size = UDim2.new(1, split and -337 or 0, 1, 0)
    local heading = Layout.Row(main, 38)
    local title = Layout.Text(heading, "Watchlist", 21, colors.Text, true)
    title.Size = UDim2.new(1, -140, 1, 0)
    Layout.Action(heading, "+ Add item", 112, 6, function() Editor.Open(app) end, "primary")
    local search = Instance.new("TextBox")
    search.Name = "Search"
    search.BackgroundColor3 = colors.Panel
    search.Size = UDim2.new(1, -280, 0, 38)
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
    columns.Position = UDim2.fromOffset(0, 104)
    columns.Size = UDim2.new(1, -9, 0, 26)
    cell(columns, "Item", 10, 90, colors.Muted)
    cell(columns, "Max price", -249, 86, colors.Muted)
    cell(columns, "RAP", -157, 70, colors.Muted)
    cell(columns, "Enabled", -69, 68, colors.Muted)
    local list = Layout.List(main, 136)
    local empty = Layout.Row(list, 80)
    local message = Layout.Text(empty, "", 14, colors.Muted)
    message.TextXAlignment = Enum.TextXAlignment.Center
    local rows = {}
    local function filter(animate)
        local visible = 0
        local term = search.Text:lower()
        app.ItemQuery = search.Text
        for _, record in ipairs(rows) do
            local show = record.text:find(term, 1, true) ~= nil
                and (app.ItemFilter ~= "Enabled" or record.item.enabled ~= false)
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
        title.Text = ("Watchlist  %d"):format(visible)
        empty.Visible = visible == 0
        message.Text = #items == 0 and "Your watchlist is empty." or "No matching items."
        list.CanvasPosition = Vector2.zero
    end
    local filters = Components.Segments(main, { "All", "Enabled", "Review" }, app.ItemFilter or "All", function(value)
        app.ItemFilter = value
        filter(true)
    end)
    filters.Position = UDim2.new(1, -270, 0, 52)
    filters.Size = UDim2.fromOffset(268, 38)
    for i, item in ipairs(items) do
        local row = Layout.Row(list, 64)
        local selected = i == app.ItemIndex
        row.BackgroundTransparency = selected and 0.14 or 0.63
        row.BackgroundColor3 = selected and colors.PanelLight or colors.Panel
        Layout.Round(row, 6)
        local titleText = item.name or item.uid or ("All " .. item.tier .. " pets")
        local finish = item.variants and table.concat(item.variants, ", ") or item.finish
        local meta = item.class or item.tier or "Item"
        if finish then meta ..= "  /  " .. finish:gsub("Golden", "Gold") end
        local initial = titleText:match(utf8.charpattern) or "?"
        local tile = cell(row, initial:upper(), 9, 36, colors.AccentSoft, true)
        tile.TextXAlignment = Enum.TextXAlignment.Center
        tile.Position = UDim2.fromOffset(9, 14)
        tile.Size = UDim2.fromOffset(36, 36)
        tile.BackgroundColor3 = colors.PanelLight
        tile.BackgroundTransparency = 0
        Layout.Round(tile, 7)
        local label = cell(row, titleText, 54, -316, colors.Text, true)
        label.Position = UDim2.fromOffset(54, 9)
        label.Size = UDim2.new(1, -316, 0, 23)
        local details = cell(row, meta, 54, -316, colors.Muted)
        details.Position = UDim2.fromOffset(54, 32)
        details.Size = label.Size
        local warn = not item.rap or item.maxGems > item.rap
        cell(row, Editor.Amount(item.maxGems), -249, 86, colors.AccentSoft, true)
        cell(row, Editor.Amount(item.rap), -157, 80, warn and colors.Warning or colors.Muted)
        local edit = Layout.Action(row, "", 1, 80, function() Editor.Open(app, i) end)
        edit.Name = "EditItem"
        edit.BackgroundTransparency = 1
        edit.Size = UDim2.new(1, -80, 1, 0)
        Components.Switch(row, item.enabled ~= false, function(value)
            item.enabled = value
            if app.ItemIndex == i and app.ItemDraft then app.ItemDraft.enabled = value end
            window:SetDirty(true)
            window:Refresh()
            if app.ItemFilter == "Enabled" then filter(false) end
        end, app)
        table.insert(rows, { row = row, item = item, name = label, warn = warn,
            text = (titleText .. " " .. meta .. " " .. (item.uid or "")):lower() })
    end
    search:GetPropertyChangedSignal("Text"):Connect(function() filter(true) end)
    filter(false)
end

return Watchlist
