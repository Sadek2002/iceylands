local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local LiveCatalog = Runtime.LoadModule("src/core/LiveCatalog.lua")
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

    -- The catalog search is the only way to pick an item: type a term, click a
    -- result, and the id/class become the item's fixed identity (read-only).
    local picker = Components.Card(list, 44)
    local hint = Layout.Text(picker, "Catalog search", 13, colors.Text, true)
    hint.Position = UDim2.fromOffset(14, 0)
    hint.Size = UDim2.new(0, 110, 1, 0)
    local liveSearch = Instance.new("TextBox")
    liveSearch.BackgroundTransparency = 1
    liveSearch.Position = UDim2.fromOffset(126, 0)
    liveSearch.Size = UDim2.new(1, -140, 1, 0)
    liveSearch.ClearTextOnFocus = false
    liveSearch.Font = Theme.Font
    liveSearch.TextSize = 13
    liveSearch.TextColor3 = colors.Text
    liveSearch.PlaceholderColor3 = colors.Muted
    liveSearch.PlaceholderText = "Search items, e.g. egg or angel"
    liveSearch.TextXAlignment = Enum.TextXAlignment.Left
    liveSearch.Parent = picker

    local results = Instance.new("ScrollingFrame")
    results.BackgroundTransparency = 1
    results.BorderSizePixel = 0
    results.Size = UDim2.new(1, 0, 0, 0)
    results.Visible = false
    results.ScrollBarThickness = 4
    results.ScrollBarImageColor3 = colors.Stroke
    results.Parent = list
    Instance.new("UIListLayout", results).Padding = UDim.new(0, 6)

    -- Selected item: image plus read-only id/class lines. Identity can only
    -- change by picking another search result.
    local selectedRow = Layout.Row(list, 64)
    local preview = Instance.new("ImageLabel")
    preview.Size = UDim2.fromOffset(48, 48)
    preview.Position = UDim2.fromOffset(8, 8)
    preview.BackgroundColor3 = colors.PanelLight
    preview.BackgroundTransparency = 0
    preview.Visible = false
    preview.Parent = selectedRow
    Layout.Round(preview, 8)
    local displayName = Layout.Text(selectedRow, "", 14, colors.Text, true)
    displayName.Position = UDim2.fromOffset(64, 10)
    displayName.Size = UDim2.new(1, -72, 0, 20)
    local identity = Layout.Text(selectedRow, "", 12, colors.Muted)
    identity.Position = UDim2.fromOffset(64, 32)
    identity.Size = UDim2.new(1, -72, 0, 18)

    local function refreshSelected()
        local id = draft.name
        local icon = id and LiveCatalog.icon(id) or nil
        preview.Image = icon or ""
        preview.Visible = icon ~= nil
        if not id then
            displayName.Text = "No item selected"
            identity.Text = "Search above and click a result to pick an item."
            return
        end
        local entry = LiveCatalog.names() and LiveCatalog.names()[id]
        displayName.Text = entry and entry.name or id
        local parts = {}
        if entry and entry.name and entry.name ~= id then
            parts[#parts + 1] = "id " .. id
        end
        parts[#parts + 1] = draft.class or "Any class"
        if draft.uid then
            parts[#parts + 1] = "UID " .. draft.uid
        end
        identity.Text = table.concat(parts, "  •  ")
    end

    local function select(hit)
        draft.name = hit.id
        draft.class = hit.class
        draft.uid = nil
        refreshSelected()
    end

    local function refreshResults()
        for _, child in ipairs(results:GetChildren()) do
            if child:IsA("GuiObject") then
                child:Destroy()
            end
        end
        local hits = LiveCatalog.search(liveSearch.Text, 6)
        for _, hit in ipairs(hits) do
            local row = Instance.new("TextButton")
            row.BackgroundColor3 = colors.Panel
            row.Size = UDim2.new(1, -8, 0, 40)
            row.Text = ""
            row.Parent = results
            Layout.Round(row, 8)
            local icon
            if hit.icon then
                icon = Instance.new("ImageLabel")
                icon.Size = UDim2.fromOffset(30, 30)
                icon.Position = UDim2.fromOffset(6, 5)
                icon.Image = hit.icon
                icon.BackgroundTransparency = 1
                icon.Parent = row
            end
            local label = Layout.Text(row, hit.name and hit.name ~= hit.id and (hit.name .. "  •  " .. hit.id) or hit.id, 13, colors.Text, true)
            label.Position = UDim2.fromOffset(icon and 44 or 12, 0)
            label.Size = UDim2.new(1, -140, 1, 0)
            local klass = Layout.Text(row, hit.class or "", 12, colors.Muted)
            klass.Position = UDim2.new(1, -90, 0, 0)
            klass.Size = UDim2.new(0, 78, 1, 0)
            klass.TextXAlignment = Enum.TextXAlignment.Right
            row.Activated:Connect(function()
                select(hit)
            end)
        end
        results.Size = UDim2.new(1, 0, 0, #hits > 0 and (#hits * 46 + 6) or 0)
        results.Visible = #hits > 0
    end

    liveSearch:GetPropertyChangedSignal("Text"):Connect(refreshResults)

    -- Editing an existing rule prefills the search and re-adopts the catalog
    -- entry when the id is known; UID rules keep their override.
    if draft.name then
        liveSearch.Text = draft.name
        refreshResults()
        local entry = LiveCatalog.names() and LiveCatalog.names()[draft.name]
        if entry or draft.uid then
            draft.class = draft.class or (entry and entry.class) or nil
        end
    end
    refreshSelected()

    local price = Components.Field(list, "Max gems", draft.maxGems or "", "e.g. 20.3M or 20300000")
    price:GetPropertyChangedSignal("Text"):Connect(function()
        draft.maxGems = price.Text ~= "" and price.Text or nil
    end)

    -- Pet tier category rule: "All Titanic Pets" buys any Pet whose name
    -- carries the tier word, at this rule's cap. None keeps the picked item.
    Layout.Section(list, "Pet tier (category rules)")
    Components.Segments(list, { "None", "Titanic", "Huge", "Gargantuan" },
        draft.tier or "None", function(name)
            draft.tier = name == "None" and nil or name
        end)

    -- Finish variants: exact finishes the rule accepts (Golden Titanic cap
    -- buys only golden titanics). Empty means any finish.
    Layout.Section(list, "Finish variants")
    local FINISH_ORDER = { "Normal", "Golden", "Rainbow", "Shiny", "Shiny Golden", "Shiny Rainbow" }
    local chipRow = Instance.new("Frame")
    chipRow.BackgroundTransparency = 1
    chipRow.Size = UDim2.new(1, 0, 0, 40)
    chipRow.Parent = list
    local chips = {}
    local refreshChips
    for i, finish in ipairs(FINISH_ORDER) do
        local chip = Instance.new("TextButton")
        chip.Size = UDim2.fromOffset(92, 32)
        chip.Position = UDim2.fromOffset((i - 1) * 98, 4)
        chip.Font = Theme.FontBold
        chip.TextSize = 12
        chip.Text = finish
        chip.Parent = chipRow
        Layout.Round(chip, 7)
        chips[finish] = chip
        chip.Activated:Connect(function()
            draft.variants = draft.variants or {}
            local at
            for j, name in ipairs(draft.variants) do
                if name == finish then
                    at = j
                end
            end
            if at then
                table.remove(draft.variants, at)
                if #draft.variants == 0 then
                    draft.variants = nil
                end
            else
                draft.variants[#draft.variants + 1] = finish
            end
            refreshChips()
        end)
    end
    refreshChips = function()
        local selected = draft.variants
        for finish, chip in pairs(chips) do
            local on = false
            if selected then
                for _, name in ipairs(selected) do
                    if name == finish then
                        on = true
                    end
                end
            end
            chip.BackgroundColor3 = on and colors.AccentSoft or colors.Panel
            chip.TextColor3 = on and colors.Black or colors.Text
        end
    end
    refreshChips()
    Layout.Text(list, "Leave empty to accept any finish. Pets only.", 12, colors.Muted)

    Components.Toggle(list, "Enabled", "Paused items are skipped while scanning.", draft.enabled ~= false, function(on)
        draft.enabled = on
    end)

    Layout.Action(bar, "Cancel", 86, 128, function() close(false) end)
    Layout.Action(bar, index and "Apply changes" or "Add item", 120, 0, function()
        if not draft.name and not draft.tier then
            services.Toasts:Push("Pick an item from the search or choose a pet tier.")
            return
        end
        local updated = table.clone(items)
        updated[index or #items + 1] = {
            name = draft.name,
            uid = draft.uid,
            class = draft.class,
            tier = draft.tier,
            variants = draft.variants,
            maxGems = price.Text,
            enabled = draft.enabled ~= false,
        }
        local valid, err = Presets.Items(updated)
        if not valid then
            if not Presets.Gems(price.Text) then
                err = "Enter a positive whole gem amount, like 20.3M."
            elseif err:find("Duplicate") then
                err = "This item is already on your list."
            elseif err:find("Invalid item") then
                err = "Pick an item from the catalog search or choose a valid tier."
            end
            services.Toasts:Push(err)
            return
        end
        services.State.Items = valid
        close(true)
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
    local initial = item.uid and "#" or (item.name or item.class or ""):match("^%a")
    local tint = item.class == "Egg" and colors.Warning or item.class == "Pet" and colors.AccentSoft or colors.Success
    -- Show the live icon when the game's directory has one; fall back to a letter tile.
    local icon = not catalog and item.name and LiveCatalog.icon(item.name) or nil
    local tile
    if icon then
        tile = Instance.new("ImageLabel")
        tile.Image = icon
        tile.ScaleType = Enum.ScaleType.Fit
        tile.Parent = row
    else
        tile = cell(row, initial and initial:upper() or "•", 12, 12, 36, tint, 16, true)
        tile.TextXAlignment = Enum.TextXAlignment.Center
    end
    tile.Size = UDim2.fromOffset(36, 36)
    tile.Position = UDim2.fromOffset(12, 12)
    tile.BackgroundColor3 = colors.Panel:Lerp(tint, 0.13)
    tile.BackgroundTransparency = 0
    Layout.Round(tile, 10)
    local meta
    if item.uid then
        meta = "UID • " .. item.uid:sub(1, 8)
    elseif item.tier then
        meta = "All " .. item.tier .. " Pets"
    else
        meta = item.class or "Any class"
    end
    if item.variants then
        meta ..= "  •  " .. table.concat(item.variants, ", ")
    end
    if item.enabled == false then
        meta ..= "  •  Paused"
    end
    -- Prefer the live display name; watchlist names may hold directory ids.
    local display = not catalog and item.name and LiveCatalog.name(item.name) or nil
    local title = display or item.name or (item.tier and ("All " .. item.tier .. " Pets") or item.uid or "Item")
    local name = cell(row, title, 60, 10, -348, colors.Text, 14, true)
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
    -- RAP is pushed by the game (RAP_Update2); until one arrives there is no
    -- value to show, so live rows keep the "—" placeholder.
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
    local Catalog = services.Catalog or {}
    local catalog = services.CatalogOpen and #Catalog > 0
    local queryKey = catalog and "CatalogQuery" or "ItemQuery"
    local bar = header(page, catalog and "Catalog" or "Watchlist")
    local function edit(item, index)
        services.ItemDraft = table.clone(item)
        services.ItemIndex = index
        if item.maxGems then
            services.ItemDraft.maxGems = string.format("%.0f", item.maxGems)
        end
        services.Window:SelectTab("Items")
    end
    if #Catalog > 0 then
        Layout.Action(bar, catalog and "Back to list" or "Catalog", 101, 122, function()
            services.CatalogOpen = not catalog
            services.Window:SelectTab("Items")
        end)
    end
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
    search.PlaceholderText = catalog and "Search items" or "Search by name, class or UID"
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
    cell(columns, "RAP", -184, 0, 100, colors.Muted, 11, true)

    local list = Layout.List(page, 156)
    local rows = {}
    for i, item in ipairs(catalog and Catalog or items) do
        local index, price
        if catalog then
            price = item.gems
            for j, existing in ipairs(items) do
                if not existing.uid and existing.name and existing.name:lower() == item.name:lower()
                    and (existing.class or ""):lower() == item.class:lower() then
                    index = j
                    break
                end
            end
        else
            -- RAP values arrive via the game's RAP_Update2 push; there is no
            -- offline source, so live rows show the "—" placeholder.
            index = i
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
        message.Text = not catalog and #items == 0 and "Your watchlist is empty."
            or "No items match your filters."
        list.CanvasPosition = Vector2.zero
    end
    search:GetPropertyChangedSignal("Text"):Connect(filter)
    filter()
end

return Items
