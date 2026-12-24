local Runtime = _G.IceylandsLoader
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local colors = Theme.Colors
local Layout = {}

function Layout.Round(object, radius)
    Instance.new("UICorner", object).CornerRadius = radius and UDim.new(0, radius) or Theme.Corner
    return object
end

-- Match the snowflake and its companion controls over the game scene.
function Layout.FloatingSurface(object, transparency)
    object.BackgroundColor3 = colors.Background
    object.BackgroundTransparency = transparency
    object.BorderSizePixel = 0
    Instance.new("UICorner", object).CornerRadius = UDim.new(0.5, 0)
    local ring = Instance.new("UIStroke", object)
    ring.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    ring.Color = colors.Text
    ring.Transparency = 0.48
    ring.Thickness = 1.5
    return ring
end

function Layout.Row(parent, height)
    local row = Instance.new("Frame")
    row.BorderSizePixel = 0
    row.BackgroundTransparency = 1
    row.Size = UDim2.new(1, 0, 0, height)
    row.Parent = parent
    return row
end

function Layout.Text(parent, text, size, color, bold)
    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1, 1)
    label.Font = bold and Theme.FontBold or Theme.Font
    label.TextSize = size
    label.TextColor3 = color or colors.Text
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextTruncate = Enum.TextTruncate.AtEnd
    label.Text = text
    label.Parent = parent
    return label
end

function Layout.Action(parent, text, width, right, callback, tone)
    local button = Instance.new("TextButton")
    button.AnchorPoint = Vector2.new(1, 0.5)
    button.Position = UDim2.new(1, -right, 0.5, 0)
    button.Size = UDim2.fromOffset(width, 34)
    button.BackgroundColor3 = tone == "primary" and colors.Accent or colors.PanelLight
    button.TextColor3 = tone == "primary" and colors.Black or (tone == "danger" and colors.Danger or colors.Text)
    if tone == "primary" then
        local gradient = Instance.new("UIGradient", button)
        gradient.Color = ColorSequence.new(Color3.fromRGB(143, 233, 255), Color3.fromRGB(87, 205, 247))
        gradient.Rotation = 30
        button.BackgroundColor3 = Color3.new(1, 1, 1)
    end
    button.Text = text
    button.Font = Theme.FontBold
    button.TextSize = 13
    button.Parent = parent
    button.Activated:Connect(callback)
    if tone == "floating" then
        Layout.FloatingSurface(button, 0.30)
        return button
    end
    return Layout.Round(button, 11)
end

function Layout.List(parent, top)
    local list = Instance.new("ScrollingFrame")
    list.Position = UDim2.fromOffset(0, top)
    list.Size = UDim2.new(1, 0, 1, -top)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.CanvasSize = UDim2.fromOffset(0, 0)
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.ScrollingDirection = Enum.ScrollingDirection.Y
    list.ScrollBarThickness = 4
    list.ScrollBarImageColor3 = colors.Stroke
    list.Parent = parent
    local padding = Instance.new("UIPadding", list)
    padding.PaddingRight = UDim.new(0, 8)
    padding.PaddingLeft = UDim.new(0, 1)
    padding.PaddingTop = UDim.new(0, 1)
    padding.PaddingBottom = UDim.new(0, 4)
    local layout = Instance.new("UIListLayout", list)
    layout.Padding = UDim.new(0, 8)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    return list
end

function Layout.Section(parent, title)
    local row = Layout.Row(parent, 24)
    return Layout.Text(row, title, 13, colors.AccentSoft, true)
end

Layout.Amount = Runtime.LoadModule("src/shared/Prices.lua").amount

return Layout
