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
    stroke(card)
    return card
end

local function caption(card, title, description, right)
    local label = Layout.Text(card, title, 14, colors.Text, true)
    label.Position = UDim2.fromOffset(14, 8)
    label.Size = UDim2.new(1, -right, 0, 20)
    local hint = Layout.Text(card, description, 12, colors.Muted)
    hint.Position = UDim2.fromOffset(14, 30)
    hint.Size = UDim2.new(1, -right, 0, 18)
end

function Components.Switch(card, initial, callback, options)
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
    knob.BackgroundColor3 = initial and colors.Background or colors.Muted
    knob.Parent = button
    corner(knob, UDim.new(1, 0))

    local enabled = initial
    button.Activated:Connect(function()
        enabled = not enabled
        local duration = (game:GetService("GuiService").ReducedMotionEnabled or (options and options.LowDetail)) and 0 or 0.16
        TweenService:Create(button, TweenInfo.new(duration), {
            BackgroundColor3 = enabled and Theme.Colors.Accent or Theme.Colors.PanelLight,
        }):Play()
        TweenService:Create(knob, TweenInfo.new(duration), {
            BackgroundColor3 = enabled and colors.Background or colors.Muted,
            Position = enabled and UDim2.new(1, -23, 0.5, -10) or UDim2.fromOffset(3, 3),
        }):Play()
        callback(enabled)
    end)

    return button
end

-- Collapsing dropdown. options is a list of { title = string, detail = string,
-- value = any }. The callback receives the selected option's value.
function Components.Dropdown(card, title, options, initial, callback)
    local button = Instance.new("TextButton")
    button.AutoButtonColor = false
    button.BackgroundTransparency = 1
    button.Size = UDim2.new(1, 0, 0, 30)
    button.Font = Theme.FontBold
    button.TextSize = 13
    button.TextColor3 = colors.Text
    button.TextXAlignment = Enum.TextXAlignment.Left
    button.Text = title
    button.Parent = card

    local arrow = Instance.new("TextButton")
    arrow.AutoButtonColor = false
    arrow.AnchorPoint = Vector2.new(1, 0)
    arrow.BackgroundTransparency = 1
    arrow.Position = UDim2.new(1, 0, 0, 0)
    arrow.Size = UDim2.new(0, 30, 0, 30)
    arrow.Font = Theme.FontBold
    arrow.TextSize = 13
    arrow.TextColor3 = colors.Muted
    arrow.Text = "▸"
    arrow.Parent = button

    local panel = Instance.new("Frame")
    panel.BackgroundTransparency = 1
    panel.Position = UDim2.fromOffset(0, 30)
    panel.Size = UDim2.new(1, 0, 0, 28)
    panel.Visible = false
    panel.Parent = card

    local holder = Instance.new("UIListLayout")
    holder.SortOrder = Enum.SortOrder.LayoutOrder
    holder.Parent = panel

    local rows = {}
    local current = options or {}
    local selected = initial

    local function setOpen(visible)
        panel.Visible = visible
        arrow.Text = visible and "▾" or "▸"
        card.Size = UDim2.new(1, 0, 0, visible and 30 + math.max(#current, 1) * 28 or 40)
    end

    local function setSelected(value)
        selected = value
        for index, row in ipairs(rows) do
            row.Selected.ImageTransparency = rows[index].value == value and 0 or 1
            row.Title.TextColor3 = rows[index].value == value and colors.Success or colors.Text
        end
    end

    local function build()
        -- The owning tab can be cleared while this dropdown's refresh loop is
        -- suspended; reparenting rows into a destroyed panel panics the DOM
        -- registry, so bail out once the panel has been detached.
        if not panel.Parent then
            return
        end
        for _, row in ipairs(rows) do
            row.Title:Destroy()
        end
        rows = {}
        for index, option in ipairs(current) do
            local row = Instance.new("TextButton")
            row.AutoButtonColor = false
            row.BackgroundTransparency = 1
            row.LayoutOrder = index
            row.Size = UDim2.new(1, 0, 0, 28)
            row.Font = Theme.Font
            row.TextSize = 12
            row.TextColor3 = colors.Text
            row.TextXAlignment = Enum.TextXAlignment.Left
            row.Text = option.title
            row.Parent = panel

            local selectedMark = Instance.new("ImageLabel")
            selectedMark.AnchorPoint = Vector2.new(0, 0.5)
            selectedMark.BackgroundTransparency = 1
            selectedMark.Position = UDim2.new(1, -18, 0.5, 0)
            selectedMark.Size = UDim2.fromOffset(12, 12)
            selectedMark.ScaleType = Enum.ScaleType.Fit
            selectedMark.ImageTransparency = 1
            selectedMark.Image = "rbxassetid://13100013344"
            selectedMark.Parent = row

            rows[index] = { value = option.value, Title = row, Selected = selectedMark }

            row.Activated:Connect(function()
                setSelected(option.value)
                if callback then
                    callback(option.value, option)
                end
            end)
        end
        if panel.Visible then
            setOpen(true)
        end
    end

    build()
    setSelected(initial)

    arrow.Activated:Connect(function()
        setOpen(not panel.Visible)
    end)

    return {
        SetVisible = function(_, visible)
            card.Visible = visible and true or false
            if not visible then
                setOpen(false)
            end
        end,
        SetValue = function(_, value)
            setSelected(value)
        end,
        SetOptions = function(_, nextOptions)
            current = nextOptions or {}
            build()
            setSelected(selected)
        end,
    }
end

function Components.Toggle(parent, title, description, initial, callback, options)
    local card = Components.Card(parent, 56)
    caption(card, title, description, 96)
    Components.Switch(card, initial, callback, options)
    return card
end

function Components.Slider(parent, title, description, min, max, initial, callback, step, format)
    step = step or 1
    local display = format or tostring
    local card = Components.Card(parent, 76)
    local value = initial

    caption(card, title, description, 108)
    local valueBox = Instance.new("TextLabel")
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
    corner(bar, UDim.new(1, 0))

    local fill = Instance.new("Frame")
    fill.BackgroundColor3 = Theme.Colors.Accent
    fill.Size = UDim2.new((value - min) / (max - min), 0, 1, 0)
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
    local function setFromX(x)
        local alpha = math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
        local steps = math.round((max - min) * alpha / step)
        value = math.clamp(math.round((min + steps * step) * 100) / 100, min, max)
        fill.Size = UDim2.new((value - min) / (max - min), 0, 1, 0)
        valueBox.Text = display(value)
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
        button.TextColor3 = name == current and colors.Black or colors.Text
        button.Text = name
        button.Parent = row
        corner(button)
        button.Activated:Connect(function()
            if buttons[current] then
                buttons[current].BackgroundColor3 = Theme.Colors.PanelLight
                buttons[current].TextColor3 = colors.Text
            end
            current = name
            button.BackgroundColor3 = Theme.Colors.Accent
            button.TextColor3 = colors.Black
            callback(name)
        end)
    end
    return row
end

function Components.Button(parent, title, description, buttonText, callback, tone)
    local card = Components.Card(parent, 58)
    caption(card, title, description, 146)
    Layout.Action(card, buttonText, 104, 14, callback, tone)
    return card
end

function Components.Keybind(parent, title, description, initial, callback, captureChanged)
    local card = Components.Card(parent, 58)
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
