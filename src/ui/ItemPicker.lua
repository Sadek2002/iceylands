local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local Picker = {}
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local tiers, tierOrder = Constants.TierLabels, Constants.TierOrder
local itemsStart = #tierOrder + 1
-- The game's own pet-tier icons (RS.Library.Client.UI.ItemUI.Pet): star markers for
-- the Exclusive percentages, a Huge badge, the gold Titanic crown and the
-- Gargantuan paw print.
local tierIcons = {
    Titanic = "rbxassetid://15200206892", Huge = "rbxassetid://17846631169",
    Gargantuan = "rbxassetid://107212846292795", ["Exclusive 85"] = "rbxassetid://17846631605",
    ["Exclusive 90"] = "rbxassetid://17846631442", ["Exclusive 95"] = "rbxassetid://17846631307",
}

function Picker.describe(app, item)
    local entry = app.Catalog and item.name and app.Catalog.entry(item.name, item.class)
    local icon = (entry and entry.icon) or (item.tier and tierIcons[item.tier])
    return (entry and entry.name) or item.name or item.uid or tiers[item.tier], icon
end

function Picker.finishLabel(item)
    if item.finish then return item.finish end
    if item.variants then return table.concat(item.variants, ", ") end
    if item.tier then return "Any" end
    return nil
end

function Picker.tile(row, title, icon, tier, size)
    local tile
    if type(icon) == "string" and icon ~= "" then
        tile = Instance.new("ImageLabel")
        tile.Image = icon
        tile.Parent = row
    else
        local symbol = tier and utf8.char(0x2655) or (title:match(utf8.charpattern) or "?"):upper()
        local stars = Constants.ExclusiveLevels[tier]
        if stars then symbol = string.rep(utf8.char(0x2605), stars) end
        local fontSize = stars and math.min(16, math.floor(size / stars)) or (tier and 19 or 14)
        tile = Layout.Text(row, symbol, fontSize, tier and colors.Warning or colors.AccentSoft, true)
        tile.TextXAlignment = Enum.TextXAlignment.Center
    end
    tile.BackgroundColor3 = colors.PanelLight
    tile.BackgroundTransparency = 0.3
    tile.Size = UDim2.fromOffset(size, size)
    tile.Position = UDim2.new(0, 8, 0.5, -size / 2)
    Layout.Round(tile, 7)
    return tile
end

function Picker.identity(parent, app, draft, change)
    local card = Components.Card(parent, 58)
    local title, icon = Picker.describe(app, draft)
    Picker.tile(card, title, icon, draft.tier, 34)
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

function Picker.mount(list, app, choose, options)
    local independent = options and options.independent
    local search = Components.StackedField(list, "Item name", independent and "" or app.PickerQuery or "",
        "Search by item name, ID or pet tier")
    search.Name = "CatalogSearch"
    local pool, generation = {}, 0
    local tiersHeading = Layout.Section(list, "Pet tiers").Parent
    local itemsHeading = Layout.Section(list, "Items").Parent
    itemsHeading.LayoutOrder = itemsStart
    local empty = Layout.Section(list, "No matching items.")
    empty.Parent.LayoutOrder = itemsStart + 13

    local function option(slot, title, class, icon, draft)
        local entry = pool[slot]
        if not entry then
            entry = {}
            pool[slot] = entry
            local row = Layout.Action(list, "", 1, 0, function()
                if entry.draft and entry.generation == generation and list.Parent and search.Text == entry.query then
                    choose(entry.draft)
                end
            end)
            entry.row = row
            row.AnchorPoint = Vector2.zero
            row.Size = UDim2.new(1, 0, 0, 40)
            row.BackgroundTransparency = 0.78
            row.LayoutOrder = slot
            local label = Layout.Text(row, "", 13, colors.Text, true)
            label.Position = UDim2.fromOffset(44, 0)
            local id = Layout.Text(row, "", 11, colors.Muted)
            id.Position = UDim2.fromOffset(44, 23)
            id.Size = UDim2.new(1, -52, 0, 17)
            entry.id = id
            local kind = Layout.Text(row, "", 12, colors.Muted)
            kind.Position = UDim2.new(1, -111, 0, 0)
            kind.Size = UDim2.new(0, 103, 1, 0)
            kind.TextXAlignment = Enum.TextXAlignment.Right
            entry.label, entry.kind = label, kind
        end
        if entry.label.Text ~= title or entry.icon ~= icon or entry.tier ~= draft.tier then
            if entry.tile then entry.tile:Destroy() end
            entry.tile = Picker.tile(entry.row, title, icon, draft.tier, 28)
            entry.icon, entry.tier = icon, draft.tier
        end
        local showId = draft.name ~= nil and draft.name ~= title
        entry.id.Text = showId and draft.name or ""
        entry.id.Visible = showId
        entry.label.Size = UDim2.new(1, -158, 0, showId and 24 or 40)
        entry.kind.Size = UDim2.new(0, 103, 0, showId and 24 or 40)
        entry.label.Text, entry.kind.Text = title, class
        entry.query = search.Text
        entry.draft, entry.generation = draft, generation
        entry.row.Visible = true
    end

    local function update(immediate)
        if not list.Parent then return end
        generation += 1
        local job = generation
        if not independent then app.PickerQuery = search.Text end
        local query = search.Text:lower():match("^%s*(.-)%s*$")
        local function current()
            return job == generation and list.Parent ~= nil
        end
        local function render()
            if not current() then return end
            local hits = {}
            if app.Catalog then
                hits = query == "" and app.Catalog.suggestions(6) or app.Catalog.search(query, 12, current)
            end
            if not current() then return end
            list.CanvasPosition = Vector2.zero
            local count = 0
            for _, tier in ipairs(tierOrder) do
                if tiers[tier]:lower():find(query, 1, true) or tier:lower():find(query, 1, true) then
                    count += 1
                    option(count, tiers[tier], "Pet", tierIcons[tier], { tier = tier, class = "Pet", finish = "Normal" })
                end
            end
            tiersHeading.Visible = count > 0
            itemsHeading.Visible = #hits > 0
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
