local Input = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")
local Runtime = _G.IceylandsLoader
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors

local FloatingWindow = {}
local diameter = 64
local center = Vector2.new(0.5, 0.5)

local function makeIcon(root)
    local button = Instance.new("ImageButton")
    button.Name = "MinimizedIcon"
    button.AnchorPoint = center
    button.Size = UDim2.fromOffset(diameter, diameter)
    button.AutoButtonColor = false
    button.BackgroundColor3 = colors.Background
    button.BackgroundTransparency = 0.46
    button.ZIndex = 3
    button.Visible = false
    button.Parent = root
    Layout.Round(button, diameter)

    local ring = Instance.new("UIStroke", button)
    ring.Color = colors.Text
    ring.Transparency = 0.48
    ring.Thickness = 1.5

    -- Six rounded arms drawn in the UI so the icon also works offline.
    local snow = Layout.Row(button, diameter)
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
    return button, ring, snow
end

local function snowTrail(root, drag, position)
    if GuiService.ReducedMotionEnabled then return end
    local offset = position - drag.lastPoint
    local now = os.clock()
    if offset.Magnitude < 12 or now < drag.nextSnow then return end
    drag.lastPoint = position
    drag.nextSnow = now + 0.055

    local origin = position - offset.Unit * (diameter / 2)
    for _ = 1, 2 do
        local size = math.random(2, 4)
        local x = math.round(origin.X) + math.random(-10, 10)
        local y = math.round(origin.Y) + math.random(-10, 10)
        local pixel = Instance.new("Frame")
        pixel.Name = "SnowPixel"
        pixel.BackgroundColor3 = Color3.new(1, 1, 1)
        pixel.BackgroundTransparency = 0.1
        pixel.BorderSizePixel = 0
        pixel.Position = UDim2.fromOffset(x, y)
        pixel.Size = UDim2.fromOffset(size, size)
        pixel.ZIndex = 2
        pixel.Parent = root
        local fall = TweenService:Create(pixel, TweenInfo.new(math.random(32, 54) / 100, Enum.EasingStyle.Linear), {
            Position = UDim2.fromOffset(x + math.random(-14, 14), y + math.random(16, 38)),
            BackgroundTransparency = 1,
        })
        fall.Completed:Once(function() pixel:Destroy() end)
        fall:Play()
    end
end

-- Keep both resting positions independent of the current animation and drag.
local function constrain(position, viewport, extent)
    local function axis(value, size, length)
        local margin = math.min(size / 2, length / 2 + 10)
        return math.clamp(value, margin, size - margin)
    end
    return Vector2.new(axis(position.X, viewport.X, extent.X), axis(position.Y, viewport.Y, extent.Y))
end

function FloatingWindow.attach(root, frame, header)
    local icon, ring, snow = makeIcon(root)
    local frameScale = Instance.new("UIScale", frame)
    local iconScale = Instance.new("UIScale", icon)
    local progress = Instance.new("NumberValue", frame)
    progress.Value = 1
    local compact = false
    local hovered = false
    local transition, drag
    local viewport, windowSize, windowPosition, iconPosition
    local iconSize = Vector2.new(diameter, diameter)
    local connections = {}

    local function feedback()
        local held = drag and drag.target == icon
        local info = TweenInfo.new(GuiService.ReducedMotionEnabled and 0 or 0.14, Enum.EasingStyle.Quad)
        TweenService:Create(ring, info, {
            Transparency = (held or hovered) and 0.15 or 0.48,
            Thickness = held and 2 or 1.5,
        }):Play()
        TweenService:Create(snow, info, {
            Rotation = held and not GuiService.ReducedMotionEnabled and -12 or 0,
        }):Play()
        if not transition then
            local lift = held and 1.09 or hovered and 1.05 or 1
            TweenService:Create(iconScale, info, { Scale = GuiService.ReducedMotionEnabled and 1 or lift }):Play()
        end
    end

    local function draw()
        if not viewport then return end
        local amount = progress.Value
        local position = iconPosition:Lerp(windowPosition, amount)
        frame.Visible = amount > 0.055
        frame.Position = UDim2.fromOffset(math.round(position.X), math.round(position.Y))
        frameScale.Scale = (0.075 + 0.925 * amount) * windowSize.Y / 526
        icon.Visible = amount < 0.23
        icon.Position = UDim2.fromOffset(math.round(iconPosition.X), math.round(iconPosition.Y))
        if transition then
            iconScale.Scale = math.max(0.01, 1 - amount / 0.23)
        end
    end
    progress:GetPropertyChangedSignal("Value"):Connect(draw)

    local function fit()
        local size = root.AbsoluteSize
        if size.X < 1 or size.Y < 1 then return end
        local width = math.clamp(size.X - 20, 560, 650)
        frame.Size = UDim2.fromOffset(width, 526)
        windowSize = Vector2.new(width, 526) * math.clamp(math.min((size.X - 20) / width, (size.Y - 20) / 526), 0.1, 1)
        if viewport then
            windowPosition = windowPosition / viewport * size
            iconPosition = iconPosition / viewport * size
        else
            windowPosition = size / 2
            iconPosition = Vector2.new(54, size.Y / 2)
        end
        viewport = size
        windowPosition = constrain(windowPosition, size, windowSize)
        iconPosition = constrain(iconPosition, size, iconSize)
        drag = nil
        draw()
        feedback()
    end
    root:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
    fit()

    local function toggle()
        compact = not compact
        drag, hovered = nil, false
        if transition then
            transition:Cancel()
        end
        local target = compact and 0 or 1
        local duration = compact and 0.24 or 0.28
        local info = TweenInfo.new(GuiService.ReducedMotionEnabled and 0 or duration, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
        local tween = TweenService:Create(progress, info, { Value = target })
        transition = tween
        tween.Completed:Once(function(state)
            if transition == tween and state == Enum.PlaybackState.Completed then
                transition = nil
                draw()
                feedback()
            end
        end)
        tween:Play()
    end

    local function begin(handle, target)
        handle.InputBegan:Connect(function(input)
            local kind = input.UserInputType
            if drag or transition or not viewport or not target.Visible then return end
            if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then return end
            local point = Vector2.new(input.Position.X, input.Position.Y)
            if target == icon then
                local middle = icon.AbsolutePosition + icon.AbsoluteSize / 2
                if (point - middle).Magnitude > icon.AbsoluteSize.X / 2 then return end
            end
            drag = {
                pointer = input, start = point, target = target,
                origin = target == icon and iconPosition or windowPosition,
                lastPoint = iconPosition, nextSnow = 0,
                threshold = kind == Enum.UserInputType.Touch and 9 or 5,
            }
            if target == icon then feedback() end
        end)
    end
    begin(header, frame)
    begin(icon, icon)
    icon.MouseEnter:Connect(function()
        hovered = true
        feedback()
    end)
    icon.MouseLeave:Connect(function()
        hovered = false
        feedback()
    end)

    local function move(input)
        local delta = Vector2.new(input.Position.X, input.Position.Y) - drag.start
        if not drag.moved and delta.Magnitude < drag.threshold then return end
        drag.moved = true
        if drag.target == icon then
            iconPosition = constrain(drag.origin + delta, viewport, iconSize)
            snowTrail(root, drag, iconPosition)
        else
            windowPosition = constrain(drag.origin + delta, viewport, windowSize)
        end
        draw()
    end

    connections.changed = Input.InputChanged:Connect(function(input)
        if not drag then return end
        local mouse = drag.pointer.UserInputType == Enum.UserInputType.MouseButton1
        if (mouse and input.UserInputType == Enum.UserInputType.MouseMovement) or drag.pointer == input then
            move(input)
        end
    end)
    connections.ended = Input.InputEnded:Connect(function(input)
        if not drag then return end
        local mouse = drag.pointer.UserInputType == Enum.UserInputType.MouseButton1
        if input ~= drag.pointer and not (mouse and input.UserInputType == Enum.UserInputType.MouseButton1) then return end
        local cancelled = input.UserInputState == Enum.UserInputState.Cancel
        if not cancelled and not drag.moved then move(input) end
        local activate = drag.target == icon and not drag.moved and not cancelled
        drag = nil
        feedback()
        if activate then toggle() end
    end)
    connections.blur = Input.WindowFocusReleased:Connect(function()
        drag, hovered = nil, false
        feedback()
    end)
    frame.Destroying:Once(function()
        for _, connection in pairs(connections) do
            connection:Disconnect()
        end
        if transition then transition:Cancel() end
    end)
    return toggle
end

return FloatingWindow
