local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local Runtime = _G.IceylandsLoader
local Layout = Runtime.LoadModule("src/ui/Layout.lua")

local Snowflake = { Diameter = 64 }
local diameter = Snowflake.Diameter
local center = Vector2.new(0.5, 0.5)

function Snowflake.motionEnabled(state)
    return not GuiService.ReducedMotionEnabled and (not state or state.Motion ~= false)
end

function Snowflake.decorate(circle)
    circle.AnchorPoint = center
    circle.Size = UDim2.fromOffset(diameter, diameter)
    circle.ZIndex = 3
    local ring = Layout.FloatingSurface(circle, 0.46)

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

-- Each sheet repeats one window above itself. The offset cancels its drift
-- at the loop boundary, so two native tweens can move all the flakes.
local function sheet(layer, count, size, seconds, drift)
    local strip = Layout.Row(layer, 0)
    strip.Name = "SnowSheet"
    strip.Size = UDim2.fromScale(1, 1)
    for i = 1, count do
        local x, y = (i - math.random()) / count, math.random()
        local transparency = math.random(58, 79) / 100
        for copy = 0, 1 do
            local flake = Snowflake.pixel(strip, size)
            flake.BackgroundTransparency = transparency
            flake.Position = UDim2.new(x, -copy * drift, y - copy, 0)
        end
    end
    local loop = TweenInfo.new(seconds, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1)
    return TweenService:Create(strip, loop, { Position = UDim2.new(0, drift, 1, 0) })
end

function Snowflake.background(frame)
    local layer = Layout.Row(frame, 0)
    layer.Name = "WindowSnow"
    layer.ZIndex = 0
    layer.Position = UDim2.fromOffset(7, 7)
    layer.Size = UDim2.new(1, -14, 1, -14)
    layer.ClipsDescendants = true
    layer.Visible = false
    local tweens = {}
    local snow = {}
    function snow:setEnabled(enabled)
        if layer.Visible == enabled then return end
        layer.Visible = enabled
        if enabled and #tweens == 0 then
            tweens[1] = sheet(layer, 28, 2, 34, 24)
            tweens[2] = sheet(layer, 16, 3, 21, -16)
        end
        for _, tween in ipairs(tweens) do
            if enabled then tween:Play() else tween:Pause() end
        end
    end
    function snow:destroy()
        for _, tween in ipairs(tweens) do tween:Cancel() end
        layer:Destroy()
    end
    return snow
end

return Snowflake
