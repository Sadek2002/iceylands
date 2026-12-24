local Runtime = _G.IceylandsLoader
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local Badges = Runtime.LoadModule("src/ui/Badges.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Prices = Runtime.LoadModule("src/shared/Prices.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local ToastView = {}

local styles = {
    success = { accent = colors.Success, tile = Color3.fromRGB(22, 63, 70), icon = "Check", fallback = utf8.char(0x2713) },
    warning = { accent = colors.Warning, tile = Color3.fromRGB(65, 54, 55), icon = "Warning", fallback = "!" },
    hop = { accent = colors.Warning, tile = Color3.fromRGB(65, 54, 55), icon = "Hop", fallback = utf8.char(0x2192) },
    info = { accent = colors.Accent, tile = Color3.fromRGB(25, 62, 89), icon = "Bell", fallback = "i" },
}

local function surface(height)
    local panel = Layout.Round(Layout.Row(nil, height), 15)
    panel.Name = "ToastCard"
    panel.BackgroundColor3, panel.BackgroundTransparency = Color3.fromRGB(19, 38, 62), 0
    Frost.border(panel, Color3.fromRGB(56, 88, 119))
    return panel
end

function ToastView.offerIcon(app, offer)
    local catalog = app and app.Catalog
    local entry = catalog and catalog.entry and offer.id and catalog.entry(offer.id, offer.className)
    if entry and offer.finish and offer.finish:find("Golden", 1, true) and entry.goldenIcon then
        return entry.goldenIcon
    end
    return entry and entry.icon
end

local function thumbnail(parent, offer, url, size, style)
    local fallback = offer and ((offer.name or offer.id or "?"):match(utf8.charpattern) or "?"):upper() or style.fallback
    local badge = Layout.Text(parent, fallback, 18, style.accent, true)
    badge.Name = offer and "ListingIcon" or "StatusIcon"
    badge.Size, badge.Position = UDim2.fromOffset(size, size), UDim2.new(0, 0, 0.5, -size / 2)
    badge.TextXAlignment = Enum.TextXAlignment.Center
    badge.BackgroundTransparency, badge.BackgroundColor3 = 0, style.tile
    Layout.Round(badge, 12)
    Frost.border(badge, style.accent).Transparency = 0.78
    if not offer then
        if style.icon == "Check" then
            local ring = Layout.Round(Layout.Row(badge, 20), 10)
            ring.Size, ring.Position = UDim2.fromOffset(20, 20), UDim2.fromOffset(12, 12)
            Frost.border(ring, style.accent).Thickness = 2
            Frost.icon(badge, style.icon, 14, 15, style.accent, badge)
        else
            Frost.icon(badge, style.icon, 24, 10, style.accent, badge)
        end
    elseif type(url) == "string" and url ~= "" then
        Badges.catalog(badge, url)
    end
    return badge
end

function ToastView.card(title, detail, kind, offer, icon)
    local style = styles[kind]
    local panel = surface(80)
    thumbnail(panel, offer, icon, 44, style).Position = UDim2.fromOffset(16, 16)
    local label = Layout.Text(panel, title, detail and 16 or 14, colors.Text, true)
    label.Name = "Title"
    label.Position = UDim2.fromOffset(73, detail and 16 or 8)
    label.Size = UDim2.new(1, -87, 0, detail and 23 or 60)
    label.TextWrapped = not detail
    if detail then
        local caption = Layout.Text(panel, detail, 13, Color3.fromRGB(177, 199, 223))
        caption.Name = "Detail"
        caption.Position, caption.Size = UDim2.fromOffset(73, 40), UDim2.new(1, -87, 0, 34)
        caption.TextWrapped = true
        caption.TextYAlignment = Enum.TextYAlignment.Top
    end
    return panel, style.accent
end

-- Three visible rows plus one partially scrolled row, even on a busy server.
local ROW_HEIGHT = 47
local function offerList(toast, matches, app)
    local list = Instance.new("ScrollingFrame")
    list.Position = UDim2.fromOffset(14, 34)
    list.Size = UDim2.new(1, -21, 1, -42)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.ScrollingDirection = Enum.ScrollingDirection.Y
    list.ScrollBarThickness = 4
    list.ScrollBarImageColor3 = colors.Accent
    list.CanvasSize = UDim2.fromOffset(0, ROW_HEIGHT * #matches)
    list.Parent = toast
    local rows = {}
    for i = 1, math.min(4, #matches) do
        local row = Layout.Row(list, ROW_HEIGHT)
        local item = Layout.Text(row, "", 13, colors.Text, true)
        item.Position = UDim2.fromOffset(44, 0)
        item.Size = UDim2.new(1, -50, 0, 20)
        local detail = Layout.Text(row, "", 12, colors.AccentSoft)
        detail.Position = UDim2.fromOffset(44, 20)
        detail.Size = UDim2.new(1, -50, 0, 24)
        detail.TextSize = 11
        detail.TextWrapped = true
        rows[i] = { frame = row, item = item, detail = detail }
    end
    local previous
    local function render()
        local offset = math.clamp(math.floor(list.CanvasPosition.Y / ROW_HEIGHT), 0, #matches - #rows)
        if offset == previous then return end
        previous = offset
        for i, row in ipairs(rows) do
            local match = matches[offset + i]
            local offer = match.offer
            if row.icon then row.icon:Destroy() end
            row.icon = thumbnail(row.frame, offer, ToastView.offerIcon(app, offer), 36, styles.info)
            local category = offer.className or ""
            if category == "Pet" and offer.finish then category = offer.finish .. " Pet" end
            row.frame.Position = UDim2.fromOffset(0, (offset + i - 1) * ROW_HEIGHT)
            row.item.Text = ("%s x%d"):format(offer.name or offer.id, offer.amount)
            row.detail.Text = category .. "  •  " .. Prices.describe(offer.diamondCost, offer.amount, match.cost)
        end
    end
    render()
    if #matches > #rows then list:GetPropertyChangedSignal("CanvasPosition"):Connect(render) end
end

function ToastView.matches(matches, app)
    local count = #matches
    if count == 1 then
        local offer = matches[1].offer
        local name = offer.name or offer.id
        local detail = ("%d available  •  %s each"):format(offer.amount, Prices.amount(offer.diamondCost))
        if offer.finish then detail = offer.finish .. "  •  " .. detail end
        return ToastView.card(name, detail, "info", offer, ToastView.offerIcon(app, offer))
    end
    local panel = surface(42 + ROW_HEIGHT * math.min(count, 3))
    local title = Layout.Text(panel, ("%d offers found"):format(count), 14, colors.Accent, true)
    title.Position, title.Size = UDim2.fromOffset(14, 0), UDim2.new(1, -28, 0, 34)
    offerList(panel, matches, app)
    return panel, colors.Accent
end

return ToastView
