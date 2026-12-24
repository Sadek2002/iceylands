local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Runtime = _G.IceylandsLoader
local Theme = Runtime.LoadModule("src/shared/Theme.lua")

local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Theme.Colors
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
    card.BackgroundTransparency = 0
    card.Size = UDim2.new(1, 0, 0, height)
    card.Parent = parent
    corner(card)
    if parent.Name == "SectionPanel" then
        card.BackgroundTransparency = 1
    else
        stroke(card)
    end
    return card
end

local function caption(card, title, description, right)
    local label = Layout.Text(card, title, 14, colors.Text, true)
    label.Position = UDim2.fromOffset(14, 8)
    label.Size = UDim2.new(1, -right, 0, 20)
    local hint = Layout.Text(card, description, 12, colors.Muted)
    hint.Position = UDim2.fromOffset(14, 30)
    hint.TextWrapped = true
    hint.Size = UDim2.new(1, -right, 0, 32)
    return hint
end

-- Return false from the callback to reject a click. The setter syncs external changes silently.
function Components.Switch(card, initial, callback, options)
    local button = Instance.new("TextButton")
    button.AnchorPoint = Vector2.new(1, 0.5)
    button.Position = UDim2.new(1, -14, 0.5, 0)
    button.Size = UDim2.fromOffset(36, 21)
    button.Text = ""
    button.AutoButtonColor = false
    button.BackgroundColor3 = initial and Theme.Colors.Accent or Color3.fromRGB(63, 86, 116)
    button.Parent = card
    corner(button, UDim.new(1, 0))

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(15, 15)
    knob.Position = initial and UDim2.new(1, -18, 0, 3) or UDim2.fromOffset(3, 3)
    knob.BackgroundColor3 = initial and colors.Background or Color3.fromRGB(184, 201, 220)
    knob.Parent = button
    corner(knob, UDim.new(1, 0))

    local enabled = initial
    local function set(value)
        if enabled == value then return end
        enabled = value
        local duration = (game:GetService("GuiService").ReducedMotionEnabled or (options and (options.LowDetail or (options.State and options.State.Motion == false)))) and 0 or 0.16
        TweenService:Create(button, TweenInfo.new(duration), {
            BackgroundColor3 = enabled and Theme.Colors.Accent or Color3.fromRGB(63, 86, 116),
        }):Play()
        TweenService:Create(knob, TweenInfo.new(duration), {
            BackgroundColor3 = enabled and colors.Background or Color3.fromRGB(184, 201, 220),
            Position = enabled and UDim2.new(1, -18, 0, 3) or UDim2.fromOffset(3, 3),
        }):Play()
    end
    button.Activated:Connect(function()
        local value = not enabled
        if callback(value) ~= false then set(value) end
    end)

    return button, set
end

function Components.Toggle(parent, title, description, initial, callback, options)
    local card = Components.Card(parent, 68)
    local hint = caption(card, title, description, 96)
    local button, set = Components.Switch(card, initial, callback, options)
    if parent.Name == "SectionPanel" then
        local label = card:FindFirstChildOfClass("TextLabel")
        label.Position = UDim2.fromOffset(0, 8)
        hint.Position, hint.Size = UDim2.fromOffset(0, 28), UDim2.new(1, -48, 0, 34)
        button.Position = UDim2.new(1, 0, 0.5, 0)
    end
    return card, set, hint
end

function Components.Slider(parent, title, description, min, max, initial, callback, step, format, editable)
    step = step or 1
    local display = format or tostring
    local card = Components.Card(parent, 76)
    local value = initial

    local hint = caption(card, title, description, 108)
    hint.Size = UDim2.new(1, -108, 0, 18)
    local valueBox = Instance.new(editable and "TextBox" or "TextLabel")
    valueBox.AnchorPoint = Vector2.new(1, 0)
    valueBox.Position = UDim2.new(1, -14, 0, 20)
    valueBox.Size = UDim2.fromOffset(74, 36)
    valueBox.BackgroundColor3 = Theme.Colors.Black
    valueBox.BackgroundTransparency = 0.35
    valueBox.Font = Theme.FontBold
    valueBox.TextSize = 13
    valueBox.TextColor3 = Theme.Colors.Text
    valueBox.Text = display(value)
    valueBox.Parent = card
    corner(valueBox, UDim.new(0, 6))
    stroke(valueBox)

    local bar = Instance.new("Frame")
    bar.Position = UDim2.fromOffset(14, 58)
    bar.Size = UDim2.new(1, -114, 0, 5)
    bar.BackgroundColor3 = Theme.Colors.Black
    bar.BackgroundTransparency = 0.35
    bar.Parent = card
    if parent.Name == "SectionPanel" then
        card.Size = UDim2.new(1, 0, 0, 60)
        hint.Visible = false
        card:FindFirstChildOfClass("TextLabel").Position = UDim2.fromOffset(0, 4)
        valueBox.Size, valueBox.Position = UDim2.fromOffset(64, 26), UDim2.new(1, 0, 0, 1)
        valueBox.TextColor3 = colors.Accent
        if not editable then
            valueBox.TextXAlignment = Enum.TextXAlignment.Right
            valueBox.BackgroundTransparency = 1
            valueBox:FindFirstChildOfClass("UIStroke"):Destroy()
        end
        bar.Size, bar.Position = UDim2.new(1, -10, 0, 6), UDim2.fromOffset(5, 41)
        bar.BackgroundColor3 = colors.Stroke
    end
    corner(bar, UDim.new(1, 0))

    local fill = Instance.new("Frame")
    fill.BackgroundColor3 = Theme.Colors.Accent
    -- Give short waits more room on long ranges. Typed values remain exact.
    local exponent = editable and 3 or 1
    local function fraction()
        return ((value - min) / (max - min)) ^ (1 / exponent)
    end
    fill.Size = UDim2.new(fraction(), 0, 1, 0)
    fill.Parent = bar
    corner(fill, UDim.new(1, 0))

    local thumb = Instance.new("Frame", fill)
    thumb.Size = UDim2.fromOffset(12, 12)
    thumb.Position = UDim2.new(1, -6, 0.5, -6)
    thumb.BackgroundColor3 = colors.AccentSoft
    corner(thumb, UDim.new(1, 0))

    local hit = Instance.new("TextButton")
    hit.BackgroundTransparency = 1
    hit.Text = ""
    hit.Size = UDim2.new(1, 0, 0, 28)
    hit.Position = UDim2.fromOffset(0, -11)
    hit.Parent = bar

    local dragging = false
    local function setValue(nextValue)
        local changed = nextValue ~= value
        value = nextValue
        fill.Size = UDim2.new(fraction(), 0, 1, 0)
        valueBox.Text = display(value)
        if changed then callback(value) end
    end
    if editable then
        valueBox.ClearTextOnFocus = false
        valueBox.FocusLost:Connect(function()
            local number = tonumber((valueBox.Text:gsub(",", ".")))
            if number and number >= min and number <= max and (number - min) % step == 0 then
                setValue(number)
            else
                valueBox.Text = display(value)
            end
        end)
    end
    local function setFromX(x)
        local alpha = math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
        local steps = math.round((max - min) * alpha ^ exponent / step)
        setValue(math.clamp(math.round((min + steps * step) * 100) / 100, min, max))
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
    local card = Components.Card(parent, multiline and 162 or 50)
    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Position = UDim2.fromOffset(14, 0)
    label.Size = UDim2.new(1, -28, 0, multiline and 36 or 50)
    label.Font = Theme.FontBold
    label.TextSize = 13
    label.TextColor3 = Theme.Colors.Text
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Text = title
    label.Parent = card

    local box = Instance.new("TextBox")
    box.BackgroundColor3 = Theme.Colors.Black
    box.BackgroundTransparency = 0.22
    box.Position = UDim2.fromOffset(multiline and 14 or 126, multiline and 36 or 6)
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

function Components.StackedField(parent, title, initial, placeholder)
    local box = Components.Field(parent, title, initial, placeholder)
    local card = box.Parent
    card.Size = UDim2.new(1, 0, 0, 62)
    card.BackgroundTransparency = 1
    local edge = card:FindFirstChildOfClass("UIStroke")
    if edge then edge.Parent = box end
    local label = card:FindFirstChildOfClass("TextLabel")
    label.Position = UDim2.fromOffset(0, 0)
    label.Size = UDim2.new(1, 0, 0, 20)
    label.TextColor3 = colors.Muted
    box.Position = UDim2.fromOffset(0, 24)
    box.Size = UDim2.new(1, 0, 0, 38)
    return box
end

function Components.Segments(parent, names, current, callback)
    local row = Instance.new("Frame")
    row.BackgroundColor3, row.BackgroundTransparency = colors.Chrome, 0
    corner(row, UDim.new(0, 12))
    row.Size = UDim2.new(1, 0, 0, 46)
    row.Parent = parent
    local buttons = {}
    for i, name in ipairs(names) do
        local button = Instance.new("TextButton")
        buttons[name] = button
        button.Size = UDim2.new(1 / #names, -8, 1, -8)
        button.Position = UDim2.new((i - 1) / #names, 4, 0, 4)
        button.BackgroundColor3 = name == current and colors.Selected or colors.Chrome
        button.Font = Theme.FontBold
        button.TextSize = 13
        button.TextColor3 = name == current and colors.Accent or colors.Muted
        button.Text = name
        button.Parent = row
        corner(button)
        button.Activated:Connect(function()
            if buttons[current] then
                buttons[current].BackgroundColor3 = colors.Chrome
                buttons[current].TextColor3 = colors.Muted
            end
            current = name
            button.BackgroundColor3 = colors.Selected
            button.TextColor3 = colors.Accent
            callback(name)
        end)
    end
    return row
end

function Components.Button(parent, title, description, buttonText, callback, tone)
    local card = Components.Card(parent, 68)
    caption(card, title, description, 146)
    Layout.Action(card, buttonText, 104, 14, callback, tone)
    return card
end

function Components.Keybind(parent, title, description, initial, callback, captureChanged)
    local card = Components.Card(parent, 68)
    local current = initial or "RightShift"
    local waiting = false
    local captureConnection

    caption(card, title, description, 162)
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

    button.Activated:Connect(function()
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
