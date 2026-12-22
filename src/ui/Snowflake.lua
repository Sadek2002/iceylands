local Runtime = _G.IceylandsLoader
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors

local Snowflake = { Diameter = 64 }
local diameter = Snowflake.Diameter
local center = Vector2.new(0.5, 0.5)

function Snowflake.decorate(circle)
    circle.AnchorPoint = center
    circle.Size = UDim2.fromOffset(diameter, diameter)
    circle.BackgroundColor3 = colors.Background
    circle.BackgroundTransparency = 0.46
    circle.ZIndex = 3
    Layout.Round(circle, diameter)

    local ring = Instance.new("UIStroke", circle)
    ring.Color = colors.Text
    ring.Transparency = 0.48
    ring.Thickness = 1.5

    -- Six rounded arms drawn in the UI so the icon also works offline.
    local snow = Layout.Row(circle, diameter)
    snow.Name = "Snowflake"
    local function line(parent, x, y, length, angle)
        local bar = Instance.new("Frame")
        bar.AnchorPoint = center
        bar.Position = UDim2.new(0.5, x, 0.5, y)
        bar.Size = UDim2.fromOffset(4, length)
        bar.Rotation = angle
        bar.BackgroundColor3 = Color3.new(1, 1, 1)
        bar.BorderSizePixel = 0
        bar.Parent = parent
        Layout.Round(bar, 2)
    end
    for angle = 0, 120, 60 do
        local axis = Layout.Row(snow, diameter)
        axis.Rotation = angle
        line(axis, 0, 0, 42, 0)
        for _, side in ipairs({ -1, 1 }) do
            line(axis, 3, side * 14, 10, -side * 45)
            line(axis, -3, side * 14, 10, side * 45)
        end
    end
    return ring, snow
end

function Snowflake.pixel(parent, size)
    local pixel = Instance.new("Frame")
    pixel.Name = "SnowPixel"
    pixel.BackgroundColor3 = Color3.new(1, 1, 1)
    pixel.BackgroundTransparency = 0.1
    pixel.BorderSizePixel = 0
    pixel.Size = UDim2.fromOffset(size, size)
    pixel.ZIndex = 2
    pixel.Parent = parent
    return pixel
end

return Snowflake
