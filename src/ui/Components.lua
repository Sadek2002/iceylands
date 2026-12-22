local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Runtime = _G.IceylandsLoader
local Theme = Runtime.LoadModule("src/shared/Theme.lua")

local Components = {}

local function corner(parent, radius)
    local item = Instance.new("UICorner")
    item.CornerRadius = radius or Theme.Corner
    item.Parent = parent
    return item
end

local function stroke(parent)
    local item = Instance.new("UIStroke")
    item.Color = Theme.Colors.Stroke
    item.Transparency = 0.65
    item.Parent = parent
    return item
end

function Components.Card(parent, height)
    local card = Instance.new("Frame")
    card.BackgroundColor3 = Theme.Colors.Panel
    card.BackgroundTransparency = 0.28
    card.Size = UDim2.new(1, 0, 0, height)
    card.Parent = parent
    corner(card)
    stroke(card)
    return card
end

function Components.Toggle(parent, title, description, initial, callback)
    local card = Components.Card(parent, 82)

    local titleLabel = Instance.new("TextLabel")
    titleLabel.BackgroundTransparency = 1
    titleLabel.Position = UDim2.fromOffset(14, 12)
    titleLabel.Size = UDim2.new(1, -126, 0, 20)
    titleLabel.Font = Theme.FontBold
    titleLabel.TextSize = 14
    titleLabel.TextColor3 = Theme.Colors.Text
    titleLabel.TextXAlignment = Enum.TextXAlignment.Left
    titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
    titleLabel.Text = title
    titleLabel.Parent = card

    local desc = Instance.new("TextLabel")
    desc.BackgroundTransparency = 1
    desc.Position = UDim2.fromOffset(14, 36)
    desc.Size = UDim2.new(1, -126, 0, 34)
    desc.Font = Theme.Font
    desc.TextSize = 12
    desc.TextColor3 = Theme.Colors.Muted
    desc.TextXAlignment = Enum.TextXAlignment.Left
    desc.TextYAlignment = Enum.TextYAlignment.Top
    desc.TextWrapped = true
    desc.TextTruncate = Enum.TextTruncate.AtEnd
    desc.Text = description
    desc.Parent = card

    local button = Instance.new("TextButton")
    button.AnchorPoint = Vector2.new(1, 0.5)
    button.Position = UDim2.new(1, -14, 0.5, 0)
    button.Size = UDim2.fromOffset(52, 26)
    button.Text = ""
    button.AutoButtonColor = false
    button.BackgroundColor3 = initial and Theme.Colors.Accent or Theme.Colors.PanelLight
    button.Parent = card
    corner(button, UDim.new(1, 0))

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(20, 20)
    knob.Position = initial and UDim2.new(1, -23, 0.5, -10) or UDim2.fromOffset(3, 3)
    knob.BackgroundColor3 = Theme.Colors.Text
    knob.Parent = button
    corner(knob, UDim.new(1, 0))

    local enabled = initial
    button.MouseButton1Click:Connect(function()
        enabled = not enabled
        TweenService:Create(button, TweenInfo.new(0.16), {
            BackgroundColor3 = enabled and Theme.Colors.Accent or Theme.Colors.PanelLight,
        }):Play()
        TweenService:Create(knob, TweenInfo.new(0.16), {
            Position = enabled and UDim2.new(1, -23, 0.5, -10) or UDim2.fromOffset(3, 3),
        }):Play()
        callback(enabled)
    end)

    return card
end

function Components.Slider(parent, title, description, min, max, initial, callback, step)
    step = step or 1
    local card = Components.Card(parent, 102)
    local value = initial

    local titleLabel = Instance.new("TextLabel")
    titleLabel.BackgroundTransparency = 1
    titleLabel.Position = UDim2.fromOffset(14, 12)
    titleLabel.Size = UDim2.new(1, -100, 0, 20)
    titleLabel.Font = Theme.FontBold
    titleLabel.TextSize = 14
    titleLabel.TextColor3 = Theme.Colors.Text
    titleLabel.TextXAlignment = Enum.TextXAlignment.Left
    titleLabel.Text = title
    titleLabel.Parent = card

    local desc = Instance.new("TextLabel")
    desc.BackgroundTransparency = 1
    desc.Position = UDim2.fromOffset(14, 36)
    desc.Size = UDim2.new(1, -100, 0, 18)
    desc.TextTruncate = Enum.TextTruncate.AtEnd
    desc.Font = Theme.Font
    desc.TextSize = 12
    desc.TextColor3 = Theme.Colors.Muted
    desc.TextXAlignment = Enum.TextXAlignment.Left
    desc.Text = description
    desc.Parent = card

    local valueBox = Instance.new("TextLabel")
    valueBox.AnchorPoint = Vector2.new(1, 0)
    valueBox.Position = UDim2.new(1, -14, 0, 42)
    valueBox.Size = UDim2.fromOffset(66, 36)
    valueBox.BackgroundColor3 = Theme.Colors.Black
    valueBox.BackgroundTransparency = 0.35
    valueBox.Font = Theme.FontBold
    valueBox.TextSize = 14
    valueBox.TextColor3 = Theme.Colors.Text
    valueBox.Text = tostring(value)
    valueBox.Parent = card
    corner(valueBox, UDim.new(0, 6))
    stroke(valueBox)

    local bar = Instance.new("Frame")
    bar.Position = UDim2.fromOffset(14, 72)
    bar.Size = UDim2.new(1, -106, 0, 5)
    bar.BackgroundColor3 = Theme.Colors.Black
    bar.BackgroundTransparency = 0.35
    bar.Parent = card
    corner(bar, UDim.new(1, 0))

    local fill = Instance.new("Frame")
    fill.BackgroundColor3 = Theme.Colors.Accent
    fill.Size = UDim2.new((value - min) / (max - min), 0, 1, 0)
    fill.Parent = bar
    corner(fill, UDim.new(1, 0))

    local hit = Instance.new("TextButton")
    hit.BackgroundTransparency = 1
    hit.Text = ""
    hit.Size = UDim2.new(1, 0, 0, 28)
    hit.Position = UDim2.fromOffset(0, -11)
    hit.Parent = bar

    local dragging = false
    local function setFromX(x)
        local alpha = math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
        local steps = math.round((max - min) * alpha / step)
        value = math.clamp(math.round((min + steps * step) * 100) / 100, min, max)
        fill.Size = UDim2.new((value - min) / (max - min), 0, 1, 0)
        valueBox.Text = tostring(value)
        callback(value)
    end

    hit.MouseButton1Down:Connect(function(x)
        dragging = true
        setFromX(x)
    end)

    local ended = UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)

    local changed = UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            setFromX(input.Position.X)
        end
    end)

    card.Destroying:Once(function()
        ended:Disconnect()
        changed:Disconnect()
    end)
    return card
end

function Components.Field(parent, title, initial, placeholder, multiline)
    local card = Components.Card(parent, multiline and 162 or 58)
    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Position = UDim2.fromOffset(14, 0)
    label.Size = UDim2.new(1, -28, 0, multiline and 36 or 58)
    label.Font = Theme.FontBold
    label.TextSize = 13
    label.TextColor3 = Theme.Colors.Text
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Text = title
    label.Parent = card

    local box = Instance.new("TextBox")
    box.BackgroundColor3 = Theme.Colors.Black
    box.BackgroundTransparency = 0.22
    box.Position = UDim2.fromOffset(multiline and 14 or 126, multiline and 36 or 10)
    box.Size = UDim2.new(1, multiline and -28 or -140, 0, multiline and 114 or 38)
    box.ClearTextOnFocus = false
    box.Font = multiline and Enum.Font.Code or Theme.Font
    box.TextSize = 13
    box.TextColor3 = Theme.Colors.Text
    box.PlaceholderColor3 = Theme.Colors.Muted
    box.PlaceholderText = placeholder or ""
    box.MultiLine = multiline == true
    box.TextWrapped = multiline == true
    box.TextXAlignment = Enum.TextXAlignment.Left
    box.TextYAlignment = multiline and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center
    box.ClipsDescendants = true
    box.Text = tostring(initial)
    box.Parent = card
    corner(box, UDim.new(0, 6))

    local padding = Instance.new("UIPadding")
    padding.PaddingLeft = UDim.new(0, 8)
    padding.PaddingRight = UDim.new(0, 8)
    padding.PaddingTop = UDim.new(0, multiline and 8 or 0)
    padding.Parent = box
    return box
end

function Components.Segments(parent, names, current, callback)
    local row = Instance.new("Frame")
    row.BackgroundTransparency = 1
    row.Size = UDim2.new(1, 0, 0, 38)
    row.Parent = parent
    local buttons = {}
    for i, name in ipairs(names) do
        local button = Instance.new("TextButton")
        buttons[name] = button
        button.Size = UDim2.new(1 / #names, -4, 1, 0)
        button.Position = UDim2.fromScale((i - 1) / #names, 0)
        button.BackgroundColor3 = name == current and Theme.Colors.Accent or Theme.Colors.PanelLight
        button.Font = Theme.FontBold
        button.TextSize = 13
        button.TextColor3 = Theme.Colors.Text
        button.Text = name
        button.Parent = row
        corner(button)
        button.Activated:Connect(function()
            if buttons[current] then
                buttons[current].BackgroundColor3 = Theme.Colors.PanelLight
            end
            current = name
            button.BackgroundColor3 = Theme.Colors.Accent
            callback(name)
        end)
    end
    return row
end

function Components.Button(parent, title, description, buttonText, callback)
    local card = Components.Card(parent, 84)

    local titleLabel = Instance.new("TextLabel")
    titleLabel.BackgroundTransparency = 1
    titleLabel.Position = UDim2.fromOffset(14, 13)
    titleLabel.Size = UDim2.new(1, -166, 0, 20)
    titleLabel.Font = Theme.FontBold
    titleLabel.TextSize = 14
    titleLabel.TextColor3 = Theme.Colors.Text
    titleLabel.TextXAlignment = Enum.TextXAlignment.Left
    titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
    titleLabel.Text = title
    titleLabel.Parent = card

    local desc = Instance.new("TextLabel")
    desc.BackgroundTransparency = 1
    desc.Position = UDim2.fromOffset(14, 38)
    desc.Size = UDim2.new(1, -166, 0, 34)
    desc.Font = Theme.Font
    desc.TextSize = 12
    desc.TextColor3 = Theme.Colors.Muted
    desc.TextXAlignment = Enum.TextXAlignment.Left
    desc.TextYAlignment = Enum.TextYAlignment.Top
    desc.TextWrapped = true
    desc.TextTruncate = Enum.TextTruncate.AtEnd
    desc.Text = description
    desc.Parent = card

    local button = Instance.new("TextButton")
    button.AnchorPoint = Vector2.new(1, 0.5)
    button.Position = UDim2.new(1, -14, 0.5, 0)
    button.Size = UDim2.fromOffset(104, 36)
    button.BackgroundColor3 = Theme.Colors.Accent
    button.BackgroundTransparency = 0.05
    button.Font = Theme.FontBold
    button.TextSize = 13
    button.TextColor3 = Theme.Colors.Text
    button.Text = buttonText
    button.Parent = card
    corner(button, UDim.new(0, 6))

    button.MouseButton1Click:Connect(callback)
    return card
end

function Components.TextBlock(parent, title, body, height)
    local card = Components.Card(parent, height or 118)

    local titleLabel = Instance.new("TextLabel")
    titleLabel.BackgroundTransparency = 1
    titleLabel.Position = UDim2.fromOffset(14, 12)
    titleLabel.Size = UDim2.new(1, -28, 0, 20)
    titleLabel.Font = Theme.FontBold
    titleLabel.TextSize = 14
    titleLabel.TextColor3 = Theme.Colors.Text
    titleLabel.TextXAlignment = Enum.TextXAlignment.Left
    titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
    titleLabel.Text = title
    titleLabel.Parent = card

    local bodyLabel = Instance.new("TextLabel")
    bodyLabel.BackgroundTransparency = 1
    bodyLabel.Position = UDim2.fromOffset(14, 40)
    bodyLabel.Size = UDim2.new(1, -28, 1, -52)
    bodyLabel.Font = Theme.Font
    bodyLabel.TextSize = 12
    bodyLabel.TextColor3 = Theme.Colors.Muted
    bodyLabel.TextXAlignment = Enum.TextXAlignment.Left
    bodyLabel.TextYAlignment = Enum.TextYAlignment.Top
    bodyLabel.TextWrapped = true
    bodyLabel.TextTruncate = Enum.TextTruncate.AtEnd
    bodyLabel.Text = body
    bodyLabel.Parent = card

    return card, bodyLabel
end

function Components.Keybind(parent, title, description, initial, callback, captureChanged)
    local card = Components.Card(parent, 84)
    local current = initial or "RightShift"
    local waiting = false
    local captureConnection

    local titleLabel = Instance.new("TextLabel")
    titleLabel.BackgroundTransparency = 1
    titleLabel.Position = UDim2.fromOffset(14, 13)
    titleLabel.Size = UDim2.new(1, -180, 0, 20)
    titleLabel.Font = Theme.FontBold
    titleLabel.TextSize = 14
    titleLabel.TextColor3 = Theme.Colors.Text
    titleLabel.TextXAlignment = Enum.TextXAlignment.Left
    titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
    titleLabel.Text = title
    titleLabel.Parent = card

    local desc = Instance.new("TextLabel")
    desc.BackgroundTransparency = 1
    desc.Position = UDim2.fromOffset(14, 38)
    desc.Size = UDim2.new(1, -180, 0, 34)
    desc.Font = Theme.Font
    desc.TextSize = 12
    desc.TextColor3 = Theme.Colors.Muted
    desc.TextXAlignment = Enum.TextXAlignment.Left
    desc.TextYAlignment = Enum.TextYAlignment.Top
    desc.TextWrapped = true
    desc.TextTruncate = Enum.TextTruncate.AtEnd
    desc.Text = description
    desc.Parent = card

    local button = Instance.new("TextButton")
    button.AnchorPoint = Vector2.new(1, 0.5)
    button.Position = UDim2.new(1, -14, 0.5, 0)
    button.Size = UDim2.fromOffset(118, 36)
    button.BackgroundColor3 = Theme.Colors.PanelLight
    button.BackgroundTransparency = 0.28
    button.Font = Theme.FontBold
    button.TextSize = 13
    button.TextColor3 = Theme.Colors.Text
    button.Text = current
    button.Parent = card
    corner(button, UDim.new(0, 6))
    stroke(button)

    local control = {}

    function control.SetValue(value)
        current = value or current
        button.Text = current
    end

    local function stopCapture()
        waiting = false
        if captureChanged then
            captureChanged(false)
        end

        if captureConnection then
            captureConnection:Disconnect()
            captureConnection = nil
        end
    end

    button.MouseButton1Click:Connect(function()
        if waiting then
            stopCapture()
            button.Text = current
            return
        end

        waiting = true
        button.Text = "Press key..."
        if captureChanged then
            captureChanged(true)
        end

        captureConnection = UserInputService.InputBegan:Connect(function(input, gameProcessed)
            if gameProcessed or input.UserInputType ~= Enum.UserInputType.Keyboard or input.KeyCode == Enum.KeyCode.Unknown then
                return
            end

            stopCapture()
            control.SetValue(input.KeyCode.Name)
            callback(input.KeyCode.Name)
        end)
    end)

    card.Destroying:Once(stopCapture)
    return control
end

return Components
