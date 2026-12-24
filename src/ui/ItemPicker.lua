local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local Picker = {}
local tiers = { Titanic = "All Titanics", Huge = "All Huges", Gargantuan = "All Gargantuan" }

function Picker.describe(app, item)
    local entry = app.Catalog and item.name and app.Catalog.entry(item.name, item.class)
    return (entry and entry.name) or item.name or item.uid or tiers[item.tier], entry and entry.icon
end

function Picker.tile(row, title, icon, tier, size)
    local tile
    if type(icon) == "string" and icon ~= "" then
        tile = Instance.new("ImageLabel")
        tile.Image = icon
        tile.Parent = row
    else
        local symbol = tier and utf8.char(0x2655) or (title:match(utf8.charpattern) or "?"):upper()
        tile = Layout.Text(row, symbol, tier and 19 or 14, tier and colors.Warning or colors.AccentSoft, true)
        tile.TextXAlignment = Enum.TextXAlignment.Center
    end
    tile.BackgroundColor3 = colors.PanelLight
    tile.BackgroundTransparency = 0.3
    tile.Size = UDim2.fromOffset(size, size)
    tile.Position = UDim2.new(0, 8, 0.5, -size / 2)
    Layout.Round(tile, 7)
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

function Picker.mount(list, app, choose)
    local search = Components.StackedField(list, "Item name", app.PickerQuery or "", "Search items or pet tiers")
    search.Name = "CatalogSearch"
    local results = {}
    local function add(row)
        table.insert(results, row)
        return row
    end
    local function option(title, class, icon, draft)
        local row = add(Layout.Action(list, "", 1, 0, function() choose(draft) end))
        row.AnchorPoint = Vector2.zero
        row.Size = UDim2.new(1, 0, 0, 40)
        row.BackgroundTransparency = 0.78
        Picker.tile(row, title, icon, draft.tier, 28)
        local label = Layout.Text(row, title, 13, colors.Text, true)
        label.Position = UDim2.fromOffset(44, 0)
        label.Size = UDim2.new(1, -125, 1, 0)
        local kind = Layout.Text(row, class, 12, colors.Muted)
        kind.Position = UDim2.new(1, -78, 0, 0)
        kind.Size = UDim2.new(0, 70, 1, 0)
        kind.TextXAlignment = Enum.TextXAlignment.Right
    end
    local function update()
        app.PickerQuery = search.Text
        local request = search.Text
        local query = request:lower():match("^%s*(.-)%s*$")
        local hits = {}
        if app.Catalog then
            hits = query == "" and app.Catalog.suggestions(6) or app.Catalog.search(query, 12)
        end
        if not list.Parent or app.PickerQuery ~= request then return end
        for _, row in ipairs(results) do row:Destroy() end
        table.clear(results)
        list.CanvasPosition = Vector2.zero
        for _, tier in ipairs({ "Titanic", "Huge", "Gargantuan" }) do
            if tiers[tier]:lower():find(query, 1, true) then
                if #results == 0 then add(Layout.Section(list, "Pet tiers").Parent) end
                option(tiers[tier], "Pet", nil, { tier = tier, class = "Pet", finish = "Normal" })
            end
        end
        if #hits > 0 then add(Layout.Section(list, "Items").Parent) end
        for _, hit in ipairs(hits) do
            option(hit.name or hit.id, hit.class, hit.icon, {
                class = hit.class, name = hit.id, finish = hit.class == "Pet" and "Normal" or nil,
            })
        end
        if #results == 0 then add(Layout.Section(list, "No matching items.").Parent) end
    end
    search:GetPropertyChangedSignal("Text"):Connect(update)
    update()
end

return Picker
