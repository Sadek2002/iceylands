local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local Runtime = _G.IceylandsLoader
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Snowflake = Runtime.LoadModule("src/ui/Snowflake.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors

local LoadingScreen = {}
local duration = 1.65

local function smooth(t)
    t = math.clamp(t, 0, 1)
    return t * t * (3 - 2 * t)
end

local function snowfall(overlay)
    -- Reuse a fixed set of white pixels throughout the intro.
    local flakes = {}
    local count = math.clamp(math.floor(overlay.Parent.AbsoluteSize.X / 16), 32, 96)
    for i = 1, count do
        local size = math.random(2, 4)
        flakes[i] = {
            pixel = Snowflake.pixel(overlay, size),
            x = (i - math.random()) / count,
            y = math.random(),
            speed = 16 * size + math.random(0, 24),
            opacity = math.random(25, 75) / 100,
        }
    end
    return function(time, visibility, viewport, scale)
        local width, height = viewport.X, math.max(1, viewport.Y)
        for _, flake in ipairs(flakes) do
            local x = flake.x * width + 10 * math.sin(time * 2 + flake.y * 12)
            local y = (flake.y * height + time * flake.speed) % height
            -- Leave a quiet area around the title, preset and progress bar.
            local edge = math.max(math.abs(x - width / 2) - 155 * scale, math.abs(y - height / 2) - 113 * scale)
            flake.pixel.Position = UDim2.fromOffset(math.round(x), math.round(y))
            flake.pixel.BackgroundTransparency = 1 - visibility * flake.opacity * smooth(edge / 36)
        end
    end
end

function LoadingScreen.play(root, preset, count)
    if GuiService.ReducedMotionEnabled then return end

    local overlay = Instance.new("Frame")
    overlay.Name = "LoadingOverlay"
    overlay.Active = true
    overlay.ZIndex = 20
    overlay.Size = UDim2.fromScale(1, 1)
    overlay.BackgroundColor3 = Color3.new(1, 1, 1)
    overlay.BorderSizePixel = 0
    overlay.Parent = root
    local sky = Instance.new("UIGradient", overlay)
    sky.Color = ColorSequence.new(colors.Background, colors.PanelLight)
    sky.Rotation = 90
    local drift = snowfall(overlay)

    local panel = Instance.new("CanvasGroup")
    panel.Name = "Intro"
    panel.ZIndex = 3
    panel.AnchorPoint = Vector2.new(0.5, 0.5)
    panel.BackgroundTransparency = 1
    panel.Size = UDim2.fromOffset(360, 240)
    panel.Parent = overlay
    local scale = Instance.new("UIScale", panel)

    local circle = Instance.new("Frame", panel)
    circle.Name = "Emblem"
    local ring, snow = Snowflake.decorate(circle)
    circle.Position = UDim2.new(0.5, 0, 0, 59)
    local zoom = Instance.new("UIScale", circle)

    local title = Layout.Text(panel, Constants.Name, 32, colors.Text, true)
    title.Position = UDim2.fromOffset(0, 121)
    title.Size = UDim2.fromOffset(360, 42)
    title.TextXAlignment = Enum.TextXAlignment.Center

    local summary = ("%s  •  %d item%s"):format(preset, count, count == 1 and "" or "s")
    local caption = Layout.Text(panel, summary, 14, colors.Muted)
    caption.Position = UDim2.fromOffset(20, 183)
    caption.Size = UDim2.fromOffset(250, 22)
    local percent = Layout.Text(panel, "0%", 14, colors.AccentSoft, true)
    percent.Name = "Percent"
    percent.Position = UDim2.fromOffset(280, 183)
    percent.Size = UDim2.fromOffset(60, 22)
    percent.TextXAlignment = Enum.TextXAlignment.Right

    local track = Layout.Round(Instance.new("Frame", panel), 4)
    track.Name = "Track"
    track.Position = UDim2.fromOffset(20, 214)
    track.Size = UDim2.fromOffset(320, 6)
    track.BackgroundColor3 = colors.Stroke
    track.BackgroundTransparency = 0.45
    local fill = Layout.Round(Instance.new("Frame", track), 4)
    fill.Name = "Progress"
    fill.BackgroundColor3 = Color3.new(1, 1, 1)
    Instance.new("UIGradient", fill).Color = ColorSequence.new(colors.Accent, colors.AccentSoft)

    -- One clock drives the entire intro. Items is mounted underneath before the reveal.
    local time = 0
    while time < duration and root.Parent and overlay.Parent and not GuiService.ReducedMotionEnabled do
        local viewport = root.AbsoluteSize
        local fit = math.clamp(math.min((viewport.X - 20) / 360, (viewport.Y - 20) / 240), 0.1, 1)
        local enter = 1 - (1 - math.min(1, time / 0.36)) ^ 3
        -- Fade the lettering before revealing the list to keep both sets of text legible.
        local exit = smooth((time - 1.30) / 0.16)
        local reveal = smooth((time - 1.45) / (duration - 1.45))
        local progress = smooth(time / 1.22)
        local visibility = enter * (1 - exit)

        overlay.BackgroundTransparency = reveal
        panel.GroupTransparency = 1 - visibility
        panel.Position = UDim2.new(0.5, 0, 0.5, math.round(16 * (1 - enter) - 12 * exit))
        scale.Scale = fit
        zoom.Scale = 1.4 * (0.8 + 0.2 * enter + 0.055 * math.sin(progress * math.pi))
        snow.Rotation = -22 + 60 * progress
        ring.Transparency = 0.48 - 0.25 * math.sin(progress * math.pi)
        fill.Size = UDim2.fromScale(progress, 1)
        percent.Text = ("%d%%"):format(math.floor(progress * 100))
        drift(time, enter * (1 - reveal), viewport, fit)
        time += RunService.PreRender:Wait()
    end
    overlay:Destroy()
end

return LoadingScreen
