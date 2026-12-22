local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local Catalog = Runtime.LoadModule("src/shared/Catalog.lua")
local colors = Theme.Colors
local Items = {}

-- Only abbreviate prices when the shortened amount is exact.
local function gems(amount)
    for _, unit in ipairs({ { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
        if amount >= unit[1] and amount % (unit[1] / 100) == 0 then
            return tostring(amount / unit[1]) .. unit[2]
        end
    end
    return string.format("%.0f", amount)
end

local function samplePrice(item)
    if item.uid then
        return nil
    end
    local lowest, match
    local term = item.name:lower()
    for _, sample in ipairs(Catalog) do
        local name = sample.name:lower()
        if (name == term or (item.partial and name:find(term, 1, true)))
            and (not item.class or sample.class:lower() == item.class:lower()) then
            if not lowest or sample.gems < lowest then
                lowest, match = sample.gems, sample.name
            end
        end
    end
    return lowest, match
end

local function header(page, title)
    local bar = Layout.Row(page, 38)
    local label = Layout.Text(bar, title, 21, colors.Text, true)
    label.Size = UDim2.new(1, -245, 1, 0)
    return bar
end

local function editor(page, services)
    local draft, index = services.ItemDraft, services.ItemIndex
    local items = services.State.Items
    local bar = header(page, index and "Edit item" or "New item")
    local function close(changed)
        services.ItemDraft, services.ItemIndex = nil, nil
        if changed then
            services.CatalogOpen = false
            if not index then
                services.ItemQuery = ""
            end
            services.Window:SetDirty(true)
        end
        services.Window:SelectTab("Items")
    end

    local list = Layout.List(page, 52)
    local function field(key, label, placeholder)
        local box = Components.Field(list, label, draft[key] or "", placeholder)
        box:GetPropertyChangedSignal("Text"):Connect(function()
            draft[key] = box.Text ~= "" and box.Text or nil
        end)
        return box
    end
    local name = field("name", "Item name", "Enter a name or use a UID below")
    local price = field("maxGems", "Max gems", "e.g. 20.3M or 20300000")
    local class = field("class", "Class", "Any class")
    local uid = field("uid", "Item UID", "Optional • overrides the name")
    Components.Toggle(list, "Partial name", "Match text anywhere in the item name.", draft.partial, function(on)
        draft.partial = on
    end)
    Components.Toggle(list, "Enabled", "Paused items are skipped while scanning.", draft.enabled ~= false, function(on)
        draft.enabled = on
    end)

    Layout.Action(bar, "Cancel", 86, 128, function() close(false) end)
    Layout.Action(bar, index and "Apply changes" or "Add item", 120, 0, function()
        local updated = table.clone(items)
        updated[index or #items + 1] = {
            name = name.Text ~= "" and name.Text or nil,
            uid = uid.Text ~= "" and uid.Text or nil,
            class = class.Text ~= "" and class.Text or nil,
            maxGems = price.Text,
            partial = draft.partial,
            enabled = draft.enabled ~= false,
        }
        local valid, err = Presets.Items(updated)
        if not valid then
            if not Presets.Gems(price.Text) then
                err = "Enter a positive whole gem amount, like 20.3M."
            elseif err:find("Duplicate") then
                err = "This item is already on your list."
            elseif err:find("Invalid item") then
                err = "Check the name, class and optional UID."
            end
            services.Toasts:Push(err)
            return
        end
        services.State.Items = valid
        local saved = valid[index or #valid]
        close(true)
        if saved.enabled ~= false then
            local sample, sampleName = samplePrice(saved)
            if sample and sample <= saved.maxGems then
                services.Toasts:PreviewItem(sampleName, gems(sample), gems(saved.maxGems))
            end
        end
    end, "primary")
    if index then
        local footer = Layout.Row(list, 34)
        local confirm = false
        local remove
        remove = Layout.Action(footer, "Remove item", 150, 0, function()
            if not confirm then
                confirm = true
                remove.Text = "Confirm removal"
                return
            end
            table.remove(items, index)
            close(true)
        end, "danger")
    end
end

local function cell(row, text, x, y, width, color, size, bold)
    local label = Layout.Text(row, text, size, color, bold)
    label.Position = UDim2.new(x < 0 and 1 or 0, x, 0, y)
    label.Size = UDim2.new(width < 0 and 1 or 0, width, 0, 20)
    return label
end

local function entry(list, item, price, catalog, index, open)
    local row = Components.Card(list, 60)
    local initial = item.uid and "#" or (item.class or item.name):match("^%a")
    local tint = item.class == "Egg" and colors.Warning or item.class == "Pet" and colors.AccentSoft or colors.Success
    local tile = cell(row, initial and initial:upper() or "•", 12, 12, 36, tint, 16, true)
    tile.Size = UDim2.fromOffset(36, 36)
    tile.BackgroundColor3 = colors.Panel:Lerp(tint, 0.13)
    tile.BackgroundTransparency = 0
    tile.TextXAlignment = Enum.TextXAlignment.Center
    Layout.Round(tile, 10)
    local meta = item.uid and ("UID • " .. item.uid:sub(1, 8)) or item.class or "Any class"
    if item.partial and not item.uid then
        meta ..= "  •  Partial"
    end
    if item.enabled == false then
        meta ..= "  •  Paused"
    end
    local name = cell(row, item.name or item.uid, 60, 10, -348, colors.Text, 14, true)
    local detail = cell(row, meta, 60, 30, -348, colors.Muted, 12)
    local function fit()
        local compact = not catalog and row.AbsoluteSize.X < 565
        tile.Visible = not compact
        local left = compact and 12 or 60
        name.Position = UDim2.fromOffset(left, 10)
        detail.Position = UDim2.fromOffset(left, 30)
        name.Size = UDim2.new(1, -left - (catalog and 194 or 288), 0, 20)
        detail.Size = name.Size
    end
    row:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
    fit()
    if not catalog then
        cell(row, gems(item.maxGems), -278, 20, 86, colors.AccentSoft, 14, true)
    end
    local compare = not catalog and price
    cell(row, price and gems(price) or "—", -184, compare and 10 or 20, 90, colors.Text, 14, true)
    if compare then
        local within = price <= item.maxGems
        cell(row, within and "Within cap" or "Above cap", -184, 30, 94, within and colors.Success or colors.Warning, 12)
    end
    Layout.Action(row, index and "Edit" or "Add", 68, 12, open)
    return row
end

function Items.Mount(page, services)
    if services.ItemDraft then
        editor(page, services)
        return
    end
    local items = services.State.Items
    local catalog = services.CatalogOpen
    local queryKey = catalog and "CatalogQuery" or "ItemQuery"
    local bar = header(page, catalog and "Sample catalog" or "Snipe list")
    local function edit(item, index)
        services.ItemDraft = table.clone(item)
        services.ItemIndex = index
        if item.maxGems then
            services.ItemDraft.maxGems = string.format("%.0f", item.maxGems)
        end
        services.Window:SelectTab("Items")
    end
    Layout.Action(bar, catalog and "Back to list" or "Catalog", 101, 122, function()
        services.CatalogOpen = not catalog
        services.Window:SelectTab("Items")
    end)
    Layout.Action(bar, "+ New item", 114, 0, function() edit({}) end, "primary")

    local search = Instance.new("TextBox")
    search.Position = UDim2.fromOffset(0, 50)
    search.Size = UDim2.new(1, -158, 0, 36)
    search.BackgroundColor3 = colors.Panel
    search.ClearTextOnFocus = false
    search.TextXAlignment = Enum.TextXAlignment.Left
    search.Font = Theme.Font
    search.TextSize = 13
    search.TextColor3 = colors.Text
    search.PlaceholderColor3 = colors.Muted
    search.PlaceholderText = catalog and "Search sample items" or "Search by name, class or UID"
    search.Text = services[queryKey] or ""
    search.Parent = page
    Layout.Round(search)
    Instance.new("UIPadding", search).PaddingLeft = UDim.new(0, 12)
    local count = cell(page, "", -154, 58, 146, colors.Muted, 13)
    count.TextXAlignment = Enum.TextXAlignment.Right

    local columns = Layout.Row(page, 20)
    columns.Position = UDim2.fromOffset(1, 130)
    columns.Size = UDim2.new(1, -9, 0, 20)
    cell(columns, "ITEM", 12, 0, 80, colors.Muted, 11, true)
    if not catalog then
        cell(columns, "MAX GEMS", -278, 0, 86, colors.Muted, 11, true)
    end
    cell(columns, "SAMPLE PRICE", -184, 0, 100, colors.Muted, 11, true)

    local list = Layout.List(page, 156)
    local rows = {}
    for i, item in ipairs(catalog and Catalog or items) do
        local index, price
        if catalog then
            price = item.gems
            for j, existing in ipairs(items) do
                if not existing.uid and existing.name:lower() == item.name:lower()
                    and (existing.class or ""):lower() == item.class:lower() then
                    index = j
                    break
                end
            end
        else
            index, price = i, samplePrice(item)
        end
        local row = entry(list, item, price, catalog, index, function()
            edit(index and items[index] or { name = item.name, class = item.class, maxGems = price }, index)
        end)
        rows[row] = {
            row = row,
            item = item,
            text = table.concat({ item.name or "", item.class or "", item.uid or "" }, " "):lower(),
        }
    end
    local status
    local filter
    local function reindex()
        for _, record in pairs(rows) do
            record.order = nil
        end
        local ordered = {}
        for _, record in pairs(rows) do
            ordered[#ordered + 1] = record
        end
        local sort = services.ItemSort or "Name"
        table.sort(ordered, function(a, b)
            if sort == "Price" then
                local left, right = a.item.maxGems or math.huge, b.item.maxGems or math.huge
                if left ~= right then return left < right end
            elseif sort == "Status" then
                if (a.item.enabled ~= false) ~= (b.item.enabled ~= false) then
                    return a.item.enabled ~= false
                end
            end
            return (a.item.name or a.item.uid or "") < (b.item.name or b.item.uid or "")
        end)
        for slot, record in ipairs(ordered) do
            record.row.LayoutOrder = slot
            record.order = slot
        end
    end
    status = Components.Segments(page, { "All", "Enabled", "Disabled" }, services.ItemStatus or "All", function(name)
        services.ItemStatus = name
        filter()
    end)
    status.Position = UDim2.fromOffset(0, 94)
    status.Size = UDim2.fromOffset(210, 26)

    local order = Components.Segments(page, { "Name", "Price", "Status" }, services.ItemSort or "Name", function(name)
        services.ItemSort = name
        reindex()
    end)
    order.Position = UDim2.fromOffset(222, 94)
    order.Size = UDim2.fromOffset(190, 26)

    local empty = Layout.Row(list, 90)
    local message = Layout.Text(empty, "", 14, colors.Muted)
    message.TextXAlignment = Enum.TextXAlignment.Center
    filter = function()
        services[queryKey] = search.Text
        local term = search.Text:lower()
        local statusFilter = services.ItemStatus or "All"
        local visible = 0
        for _, record in pairs(rows) do
            local item = record.item
            local matches = term == "" or record.text:find(term, 1, true) ~= nil
            local enabled = item.enabled ~= false
            local passes = matches
                and (statusFilter == "All" or (statusFilter == "Enabled") == enabled)
            record.row.Visible = passes
            if passes then
                visible += 1
            end
        end
        reindex()
        local total = catalog and #Catalog or #items
        count.Text = term == "" and statusFilter == "All"
            and ("%d item%s"):format(total, total == 1 and "" or "s")
            or ("%d of %d items"):format(visible, total)
        empty.Visible = visible == 0
        message.Text = not catalog and #items == 0 and "Add your first item or browse the catalog."
            or "No items match your filters."
        list.CanvasPosition = Vector2.zero
    end
    search:GetPropertyChangedSignal("Text"):Connect(filter)
    filter()
end

return Items
