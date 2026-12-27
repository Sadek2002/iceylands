local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local Badges = Runtime.LoadModule("src/ui/Badges.lua")
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local Picker = {}
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local tiers, tierOrder = Constants.TierLabels, table.clone(Constants.TierOrder)
tierOrder[1], tierOrder[2] = "Huge", "Titanic"
local itemsStart = #tierOrder + 1

-- Native Pet UI badges for the compact picker and selected-item cards.
local tierIcons = {
    Huge = "rbxassetid://17846631169",
    Titanic = "rbxassetid://15200206892",
    Gargantuan = "rbxassetid://107212846292795",
    ["Exclusive 85"] = "rbxassetid://17846631605",
    ["Exclusive 90"] = "rbxassetid://17846631442",
    ["Exclusive 95"] = "rbxassetid://17846631307",
}

function Picker.describe(app, item)
    local entry = app.Catalog and item.name and app.Catalog.entry(item.name, item.class)
    local icon = (entry and entry.icon) or tierIcons[item.tier]
    if entry and entry.goldenIcon and item.finish and item.finish:find("Golden", 1, true) then
        icon = entry.goldenIcon
    end
    return (entry and entry.name) or item.name or item.uid or tiers[item.tier], icon
end

function Picker.finishLabel(item)
    if item.finish then return item.finish end
    if item.variants then return table.concat(item.variants, ", ") end
    if item.tier then return "Any" end
    return nil
end

function Picker.tile(row, title, icon, tier, size, style)
    local symbol = tier and utf8.char(0x2655) or (title:match(utf8.charpattern) or "?"):upper()
    local stars = Constants.ExclusiveLevels[tier]
    if stars then symbol = string.rep(utf8.char(0x2605), stars) end
    local fontSize = stars and math.min(16, math.floor(size / stars)) or (tier and 19 or 14)
    local tile = Layout.Text(row, symbol, fontSize, tier and colors.Warning or colors.AccentSoft, true)
    tile.TextXAlignment = Enum.TextXAlignment.Center
    tile.BackgroundColor3 = colors.PanelLight
    tile.BackgroundTransparency = 0.3
    tile.Size = UDim2.fromOffset(size, size)
    tile.Position = UDim2.new(0, 8, 0.5, -size / 2)
    Layout.Round(tile, 7)
    if tier and style ~= "native" then
        Badges.mount(tile, tier)
    elseif type(icon) == "string" and icon ~= "" then
        Badges.catalog(tile, icon)
    end
    return tile
end

function Picker.identity(parent, app, draft, change)
    local card = Components.Card(parent, 58)
    local title, icon = Picker.describe(app, draft)
    Picker.tile(card, title, icon, draft.tier, 34, "native")
    local label = Layout.Text(card, title, 13, colors.Text, true)
    label.Position = UDim2.fromOffset(50, 8)
    label.Size = UDim2.new(1, -130, 0, 21)
    local detail = draft.class or "Item"
    if draft.tier then detail ..= "  /  Entire tier"
    elseif draft.name and title ~= draft.name then detail ..= "  /  " .. draft.name end
    local info = Layout.Text(card, detail, 12, colors.Muted)
    info.Position = UDim2.fromOffset(50, 29)
    info.Size = label.Size
    if not draft.uid then Layout.Action(card, "Change", 66, 6, change) end
end

function Picker.mount(list, app, choose)
    local search = Components.StackedField(list, "Item name", app.PickerQuery or "", "Search name or ID")
    search.Name = "CatalogSearch"
    search.Parent:FindFirstChildOfClass("TextLabel").Visible = false
    search.Parent.Size = UDim2.new(1, 0, 0, 50)
    search.Position, search.Size = UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, 44)
    search:FindFirstChildOfClass("UIPadding").PaddingLeft = UDim.new(0, 38)
    Frost.icon(search, "Search", 17, -26)
    local pool, generation = {}, 0
    local grid
    if not app.ItemSell then
        grid = Layout.Row(list, 230)
        grid.Name, grid.LayoutOrder = "TierGrid", 1
    end
    local update, category
    local categories = Components.Segments(list, { "All", "Pet", "Egg", "Gift" }, "All", function(choice)
        category = choice ~= "All" and choice or nil
        update(true)
    end)
    categories.LayoutOrder = itemsStart
    local empty = Layout.Section(list, "No matching items.")
    empty.Parent.LayoutOrder = itemsStart + 13

    local function option(slot, title, class, icon, draft)
        local entry = pool[slot]
        if not entry then
            entry = {}
            pool[slot] = entry
            local tier = draft.tier ~= nil
            local row = Layout.Action(tier and grid or list, "", 1, 0, function()
                if entry.draft and entry.generation == generation and list.Parent and search.Text == entry.query then
                    choose(entry.draft)
                end
            end)
            entry.row = row
            row.AnchorPoint = Vector2.zero
            row.Size = UDim2.new(1, 0, 0, 56)
            row.BackgroundTransparency = 1
            row.LayoutOrder = slot
            if tier then
                row.BackgroundTransparency = 0
                row.Size = UDim2.new(1/3, -6, 0, 110)
                row.Position = UDim2.new(((slot-1)%3)/3, 3, 0, slot <= 3 and 0 or 118)
                Frost.landscape(row, (slot-1)%3+1, 10)
            else
                Frost.line(row, 55)
                Frost.icon(row, "Next", 16, 0).Position = UDim2.new(1, -22, 0, 19)
            end
            local label = Layout.Text(row, "", 13, colors.Text, true)
            label.Position = tier and UDim2.fromOffset(4, 73) or UDim2.fromOffset(58, 5)
            if tier then
                label.TextXAlignment = Enum.TextXAlignment.Center
                label.TextScaled = true
                Instance.new("UITextSizeConstraint", label).MaxTextSize = 13
            end
            local id = Layout.Text(row, "", 11, colors.Muted)
            id.Position, id.Size = UDim2.fromOffset(132, 28), UDim2.new(1, -156, 0, 20)
            entry.id = id
            local kind = Layout.Text(row, "", 12, colors.Muted)
            kind.Position = UDim2.fromOffset(58, 28)
            entry.label, entry.kind = label, kind
        end
        if entry.label.Text ~= title or entry.icon ~= icon or entry.tier ~= draft.tier then
            if entry.tile then entry.tile:Destroy() end
            local tier = draft.tier
            local style = tier and "animated" or "native"
            entry.tile = Picker.tile(entry.row, title, icon, tier, tier and 58 or 42, style)
            if tier then
                entry.tile.Position = UDim2.new(0.5, -29, 0, 10)
                entry.tile.BackgroundTransparency = 1
            end
            entry.icon, entry.tier = icon, draft.tier
        end
        local showId = draft.name ~= nil and draft.name ~= title
        entry.id.Text = showId and draft.name or ""
        entry.id.Visible = showId
        entry.label.Size = draft.tier and UDim2.new(1, -8, 0, 23) or UDim2.new(1, -85, 0, 24)
        entry.kind.Size = UDim2.new(0, showId and 72 or 120, 0, 20)
        entry.kind.Visible = not draft.tier
        entry.label.Text, entry.kind.Text = title, class
        entry.query = search.Text
        entry.draft, entry.generation = draft, generation
        entry.row.Visible = true
    end

    update = function(immediate)
        if not list.Parent then return end
        generation += 1
        local job = generation
        app.PickerQuery = search.Text
        local query = search.Text:lower():match("^%s*(.-)%s*$")
        local function current()
            return job == generation and list.Parent ~= nil
        end
        local function render()
            if not current() then return end
            local hits = {}
            if app.Catalog then
                hits = query == "" and not category and app.Catalog.suggestions(6) or app.Catalog.search(query, 12, current, category)
            end
            if not current() then return end
            list.CanvasPosition = Vector2.zero
            local count = 0
            if grid then
                for slot, tier in ipairs(tierOrder) do
                    if (not category or category == "Pet") and (tiers[tier]:lower():find(query, 1, true) or tier:lower():find(query, 1, true)) then
                        count += 1
                        option(slot, tiers[tier], "Pet", tierIcons[tier], {
                            tier = tier, class = "Pet", finish = "Normal",
                        })
                        pool[slot].row.Position = UDim2.new(((count-1)%3)/3, 3, 0, count <= 3 and 0 or 118)
                    end
                end
                grid.Visible = count > 0
                grid.Size = UDim2.new(1, 0, 0, count > 3 and 228 or 110)
            end
            empty.Text = app.Catalog and app.Catalog.isLoading() and "Loading catalog..." or "No matching items."
            empty.Parent.Visible = count == 0 and #hits == 0
            for i, hit in ipairs(hits) do
                option(i + itemsStart, hit.name or hit.id, hit.class, hit.icon, {
                    class = hit.class, name = hit.id, finish = hit.class == "Pet" and "Normal" or nil,
                })
            end
            for _, entry in pairs(pool) do
                if entry.generation ~= job then
                    entry.draft = nil
                    entry.label.Text, entry.kind.Text, entry.id.Text = "", "", ""
                    entry.row.Visible = false
                end
            end
        end
        if immediate or query == "" then render() else task.delay(0.12, render) end
    end
    search:GetPropertyChangedSignal("Text"):Connect(function() update(false) end)
    if app.Catalog then app.Catalog.observe(list, function() update(true) end) end
    update(true)
end

return Picker
