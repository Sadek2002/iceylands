local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Picker = Runtime.LoadModule("src/ui/ItemPicker.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local SingleTarget = {}

local PAGE_SIZE = 12

local function describe(app, rule)
    local title, icon = Picker.describe(app, rule)
    local meta = rule.class or (rule.tier and "Pet" or "Item")
    local finish = Picker.finishLabel(rule)
    if finish then meta ..= "  /  " .. finish end
    if rule.name and rule.name ~= title then meta ..= "  /  " .. rule.name end
    return { rule = rule, title = title, icon = icon, meta = meta }
end

local function display(parent, entry)
    local rule = entry.rule
    Picker.tile(parent, entry.title, entry.icon, rule.tier, 40, "native")
    local title = Layout.Text(parent, entry.title, 14, colors.Text, true)
    title.Position, title.Size = UDim2.fromOffset(58, 6), UDim2.new(1, -66, 0, 20)
    local detail = Layout.Text(parent, entry.meta, 12, colors.Muted)
    detail.Position, detail.Size = UDim2.fromOffset(58, 26), UDim2.new(1, -66, 0, 18)
    local price = Layout.Text(parent, "Max " .. Layout.Amount(rule.maxGems) .. " gems", 12, colors.Accent, true)
    price.Position, price.Size = UDim2.fromOffset(58, 44), UDim2.new(1, -66, 0, 18)
end

local function chooseRule(page, scroll, app, choose)
    scroll.Visible = false
    local dialog = Layout.Row(page, 0)
    dialog.Name = "SingleItemPicker"
    dialog.Size = UDim2.fromScale(1, 1)
    local function close()
        dialog:Destroy()
        scroll.Visible = true
    end
    local header = Layout.Row(dialog, 38)
    Layout.Text(header, "Choose from watchlist", 16, colors.Text, true).Size = UDim2.new(1, -86, 1, 0)
    Layout.Action(header, "Cancel", 80, 0, close)
    local search = Components.StackedField(dialog, "Enabled items and tiers", "", "Search name, ID, category or finish")
    search.Parent.Position = UDim2.fromOffset(0, 44)
    search.Name = "WatchlistSearch"
    local results = Layout.Row(dialog, 0)
    results.Position, results.Size = UDim2.fromOffset(0, 114), UDim2.new(1, 0, 1, -160)
    local footer = Layout.Row(dialog, 40)
    footer.Position = UDim2.new(0, 0, 1, -42)
    local count = Layout.Text(footer, "", 13, colors.Muted, true)
    count.TextXAlignment = Enum.TextXAlignment.Center
    local entries, hits = {}, {}
    local first = 1
    local render
    local previous = Layout.Action(footer, "Previous", 82, 0, function()
        first -= PAGE_SIZE
        render()
    end)
    previous.Position = UDim2.new(0, 82, 0.5, 0)
    local nextPage = Layout.Action(footer, "Next", 82, 0, function()
        first += PAGE_SIZE
        render()
    end)

    -- Only mount one page of thumbnails, including for large watchlists.
    render = function()
        results:ClearAllChildren()
        local list = Layout.List(results, 0)
        local last = math.min(first + PAGE_SIZE - 1, #hits)
        previous.Visible, nextPage.Visible = first > 1, last < #hits
        count.Text = #hits > 0 and ("%d–%d of %d"):format(first, last, #hits) or ""
        if #hits == 0 then Layout.Section(list, "No matching watchlist rules.") end
        for i = first, last do
            local entry = hits[i]
            local row = Layout.Action(list, "", 1, 0, function()
                if not list.Parent or not dialog.Parent then return end
                close()
                choose(entry.rule)
            end)
            row.Size, row.LayoutOrder = UDim2.new(1, 0, 0, 70), i
            if app.State.Single == entry.rule then row.BackgroundColor3 = colors.Selected end
            display(row, entry)
        end
    end
    local function filter()
        first = 1
        table.clear(hits)
        local term = search.Text:lower()
        for _, entry in ipairs(entries) do
            if entry.text:find(term, 1, true) then table.insert(hits, entry) end
        end
        render()
    end
    local function index()
        if not dialog.Parent then return end
        table.clear(entries)
        for _, rule in ipairs(app.State.Items) do
            if Presets.selectable(rule) then
                local entry = describe(app, rule)
                entry.text = (entry.title .. " " .. entry.meta):lower()
                table.insert(entries, entry)
            end
        end
        filter()
    end
    search:GetPropertyChangedSignal("Text"):Connect(filter)
    if app.Catalog then app.Catalog.observe(dialog, index) end
    index()
end

function SingleTarget.mount(page, list, app, commit, scroll)
    local state = app.State
    local heading = Layout.Section(list, "Single item target").Parent
    local preview = Layout.Row(list, 70)
    local hint = Layout.Text(Layout.Row(list, 34), "", 12, colors.Muted)
    hint.TextWrapped = true
    local actions = Layout.Row(list, 38)
    local show
    local function select(rule)
        commit(rule)
        show(true)
    end
    local pick = Layout.Action(actions, "Select item", 124, 0, function()
        chooseRule(page, scroll, app, select)
    end, "primary")
    local clear = Layout.Action(actions, "Clear", 78, 132, function() select(nil) end)
    local manage = Layout.Action(actions, "Open watchlist", 140, 0, function()
        app.Window:SelectTab("Items")
    end, "primary")
    show = function(single)
        local rule = state.Single
        local available = false
        for _, item in ipairs(state.Items) do
            if Presets.selectable(item) then available = true break end
        end
        heading.Visible, hint.Parent.Visible, actions.Visible = single, single, single
        preview.Visible = single and rule ~= nil
        preview:ClearAllChildren()
        if preview.Visible then display(preview, describe(app, rule)) end
        hint.Text = available and "Edit prices and finishes in Watchlist."
            or "Add or enable an exact item or tier in Watchlist first."
        clear.Visible, pick.Visible, manage.Visible = rule ~= nil, available, not available
        pick.Text = rule and "Change" or "Select item"
    end
    if app.Catalog then
        app.Catalog.observe(preview, function()
            if preview.Parent then show(state.Mode == "Single") end
        end)
    end
    return show
end

return SingleTarget
