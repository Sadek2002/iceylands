local Runtime = _G.IceylandsLoader
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Assets = Runtime.LoadModule("src/shared/Assets.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local Frost = {}

-- Two rows of 64px icons followed by two rows of 512 x 144 landscapes.
local slots = {
    Snow = 0, Items = 1, Sniping = 2, Budget = 3, Presets = 4, Settings = 5, Bell = 6, Minus = 7,
    Selector = 8, Next = 9, Hop = 10, Cart = 11, Save = 12, Plus = 13, Stars = 14, Sort = 15,
    Search = 16, Warning = 17, Close = 18, Check = 19, Scan = 20, Folder = 21, Export = 22,
    Import = 23, Copy = 24, More = 25, Active = 26, Eye = 27, Hide = 28, Shield = 29,
    History = 30, Sliders = 31,
}
local url, pending = nil, {}
local function bind(image, fallback)
    local function apply()
        if not image.Parent or not url then return end
        if fallback then
            local function loaded()
                if image.IsLoaded and fallback.Parent then fallback.TextTransparency = 1 end
            end
            image:GetPropertyChangedSignal("IsLoaded"):Connect(loaded)
            image.Image = url
            loaded()
        else
            image.Image = url
        end
    end
    if not pending then apply() return end
    table.insert(pending, apply)
    if #pending ~= 1 then return end
    task.spawn(function()
        local ok, path = pcall(Assets.Get, "Frost")
        url = ok and path or nil
        local waiting = pending
        pending = nil
        for _, fn in ipairs(waiting) do fn() end
    end)
end

function Frost.icon(parent, name, size, x, color, fallback)
    local id = assert(slots[name], name)
    local image = Instance.new("ImageLabel")
    image.Name = name .. "Icon"
    image.BackgroundTransparency = 1
    image.Size = UDim2.fromOffset(size, size)
    image.Position = UDim2.new(0, x, 0.5, -math.floor(size / 2))
    image.ImageRectOffset = Vector2.new((id % 16) * 64, math.floor(id / 16) * 64)
    image.ImageRectSize = Vector2.new(64, 64)
    image.ImageColor3 = color or colors.Muted
    image.Parent = parent
    bind(image, fallback)
    return image
end

function Frost.border(parent, color)
    local edge = Instance.new("UIStroke", parent)
    edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    edge.Color = color or colors.Stroke
    return edge
end

local tones = { Color3.fromRGB(56, 137, 173), Color3.fromRGB(136, 88, 174),
    Color3.fromRGB(183, 124, 66), Color3.fromRGB(51, 97, 130) }
function Frost.landscape(parent, index, radius)
    local n = index - 1
    local image = Instance.new("ImageLabel")
    image.Name = "Peaks"
    image.BackgroundTransparency = 1
    image.Size = UDim2.fromScale(1, 1)
    image.ImageRectSize = Vector2.new(512, 144)
    image.ImageRectOffset = Vector2.new(n % 2 * 512, 128 + math.floor(n / 2) * 144)
    image.Parent = parent
    Layout.Round(image, radius)
    Frost.border(parent, tones[index])
    bind(image)
end

function Frost.line(parent, y)
    local rule = Layout.Row(parent, 1)
    rule.Position = UDim2.fromOffset(0, y)
    rule.BackgroundTransparency = 0
    rule.BackgroundColor3 = colors.Line
    return rule
end

function Frost.heading(parent, text, small)
    local title = Layout.Text(parent, text, small and 25 or 29, colors.Text, true)
    title.Font = Enum.Font.GothamBlack
    title.Size = UDim2.new(1, -130, 0, 42)
    return title
end

function Frost.action(button, name, x)
    button.TextSize = 14
    button.Size = UDim2.new(button.Size.X.Scale, button.Size.X.Offset, 0, 42)
    Instance.new("UIPadding", button).PaddingLeft = UDim.new(0, 22)
    Frost.icon(button, name, 17, x - 22, button.TextColor3)
    return button
end

local function applyShine(base)
    local sheen = Layout.Round(Layout.Row(base, 0), 6)
    sheen.Name = "ShinySheen"
    sheen.Size = UDim2.fromScale(1, 1)
    sheen.BackgroundColor3, sheen.BackgroundTransparency = Color3.new(1, 1, 1), 0
    local light = Instance.new("UIGradient", sheen)
    light.Rotation = 65
    light.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.94),
        NumberSequenceKeypoint.new(0.32, 0.99),
        NumberSequenceKeypoint.new(0.57, 0.76),
        NumberSequenceKeypoint.new(0.82, 0.98),
        NumberSequenceKeypoint.new(1, 0.86),
    })
end

function Frost.variant(label)
    local text = label.Text
    local shiny = text:find("Shiny", 1, true)
    -- A watchlist badge can also list separate finishes, e.g. "Gold + Shiny".
    local rainbow = text:find(shiny and "Shiny Rainbow" or "Rainbow", 1, true)
    local gold = text:find(shiny and "Shiny Gold" or "Gold", 1, true)
    label.BackgroundTransparency = 0
    label.BackgroundColor3, label.TextColor3 = colors.PanelLight, colors.Muted
    Layout.Round(label, 6)

    -- Keep both gradients behind the text so the lettering stays crisp.
    local base = label
    if shiny or rainbow then
        base = Layout.Round(Layout.Row(label.Parent, 0), 6)
        base.Name = "VariantBase"
        base.Size, base.Position = label.Size, label.Position
        base.BackgroundColor3, base.BackgroundTransparency = Color3.new(1, 1, 1), 0
        label.BackgroundTransparency, label.ZIndex, label.TextColor3 = 1, 2, colors.Text
    end
    if rainbow then
        local gradient = Instance.new("UIGradient", base)
        gradient.Color = ColorSequence.new(Color3.fromRGB(26, 125, 137), Color3.fromRGB(144, 71, 139))
        gradient.Rotation = 25
    elseif gold then
        base.BackgroundColor3 = Color3.fromRGB(82, 61, 43)
        label.TextColor3 = Color3.fromRGB(255, 211, 121)
    elseif shiny then
        local gradient = Instance.new("UIGradient", base)
        gradient.Color = ColorSequence.new(Color3.fromRGB(54, 72, 94), Color3.fromRGB(141, 160, 181))
        gradient.Rotation = 65
    end
    if shiny then
        if gold or rainbow then applyShine(base) end
        Frost.border(base, Color3.fromRGB(192, 210, 230)).Transparency = 0.45
    end
end

-- A shared scrolling surface stacks the same panels on narrow windows.
function Frost.stack(parent, gap)
    local box = Layout.Row(parent, 0)
    box.AutomaticSize = Enum.AutomaticSize.Y
    local flow = Instance.new("UIListLayout", box)
    flow.Padding, flow.SortOrder = UDim.new(0, gap), Enum.SortOrder.LayoutOrder
    return box
end

function Frost.page(page, window, title)
    local scroll = Layout.List(page, 0)
    local padding = scroll:FindFirstChildOfClass("UIPadding")
    padding.PaddingRight, padding.PaddingBottom = UDim.new(0, 3), UDim.new(0, 24)
    scroll:FindFirstChildOfClass("UIListLayout").Padding = UDim.new(0, window.Compact and 12 or 20)
    local heading = Layout.Row(scroll, 42)
    Frost.heading(heading, title, window.Compact)
    local grid = Layout.Row(scroll, 0)
    grid.AutomaticSize = Enum.AutomaticSize.Y
    local left = Frost.stack(grid, 16)
    if window.InnerWidth < 760 then return heading, left, left, scroll end
    local right = Frost.stack(grid, 16)
    left.Size, right.Size = UDim2.new(0.5, -8, 0, 0), UDim2.new(0.5, -8, 0, 0)
    right.Position = UDim2.new(0.5, 8, 0, 0)
    return heading, left, right, scroll
end

function Frost.panel(parent, title, compact)
    local panel = Layout.Round(Frost.stack(parent, 8), 16)
    panel.Name = "SectionPanel"
    panel.BackgroundColor3, panel.BackgroundTransparency = colors.Panel, 0
    Frost.border(panel)
    local pad = Instance.new("UIPadding", panel)
    local inset = UDim.new(0, compact and 15 or 21)
    pad.PaddingLeft, pad.PaddingRight = inset, inset
    pad.PaddingTop, pad.PaddingBottom = inset, inset
    if title then
        local text = Layout.Text(Layout.Row(panel, 30), title, 19, colors.Text, true)
        text.Font = Enum.Font.GothamBlack
    end
    return panel
end

return Frost
