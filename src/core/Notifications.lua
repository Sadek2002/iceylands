local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local Runtime = _G.IceylandsLoader
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local colors = Theme.Colors
local Notifications = {}
Notifications.__index = Notifications

function Notifications.new(root)
    local self = setmetatable({}, Notifications)

    local holder = Instance.new("Frame")
    holder.Name = "Toasts"
    holder.ZIndex = 10
    holder.AnchorPoint = Vector2.new(1, 1)
    holder.Position = UDim2.new(1, -18, 1, -18)
    holder.Size = UDim2.new(1, -36, 1, -36)
    local bounds = Instance.new("UISizeConstraint", holder)
    bounds.MaxSize = Vector2.new(332, 240)
    holder.BackgroundTransparency = 1
    holder.Parent = root

    local list = Instance.new("UIListLayout")
    list.FillDirection = Enum.FillDirection.Vertical
    list.HorizontalAlignment = Enum.HorizontalAlignment.Right
    list.VerticalAlignment = Enum.VerticalAlignment.Bottom
    list.SortOrder = Enum.SortOrder.LayoutOrder
    list.Padding = UDim.new(0, 8)
    list.Parent = holder

    self.Holder = holder
    self.Visible = {}
    holder.Destroying:Once(function()
        table.clear(self.Visible)
    end)
    return self
end

function Notifications:Configure(services)
    self.Services = services
end

function Notifications:_state()
    local services = self.Services
    return services and services.State or nil
end

function Notifications:_reducedMotion()
    local ok, value = pcall(function()
        return GuiService.ReducedMotionEnabled
    end)
    return ok and value or false
end

function Notifications:_animate(object, info, goal)
    if self:_reducedMotion() then
        for key, value in pairs(goal) do
            object[key] = value
        end
        return
    end
    TweenService:Create(object, info, goal):Play()
end

function Notifications:_playSound()
    local state = self:_state()
    if not (state and state.ToastSounds) then
        return
    end
    pcall(function()
        local sound = Instance.new("Sound")
        sound.SoundId = "rbxasset://sounds/click.mp3"
        sound.Volume = 0.35
        sound.Parent = self.Holder
        if sound.Ended then
            sound.Ended:Once(function()
                sound:Destroy()
            end)
        end
        sound:Play()
    end)
end

function Notifications:_show(toast, duration, key)
    local visible = self.Visible
    local function dismiss()
        local index = table.find(visible, toast)
        if index then
            table.remove(visible, index)
            toast:Destroy()
        end
    end

    for i = #visible, 1, -1 do
        if key and visible[i].Name == key then
            table.remove(visible, i):Destroy()
        end
    end
    if #visible >= 2 then
        table.remove(visible, 1):Destroy()
    end
    toast.Name = key or "Notice"
    table.insert(visible, toast)
    toast.Parent = self.Holder
    self:_playSound()
    task.delay(duration, dismiss)
    return dismiss
end

function Notifications:PreviewItem(name, price, cap)
    local toast = Layout.Round(Instance.new("Frame"), 12)
    toast.Size = UDim2.new(1, 0, 0, 110)
    toast.BackgroundColor3 = colors.Background
    local stroke = Instance.new("UIStroke", toast)
    stroke.Color = colors.Success
    stroke.Transparency = 0.45

    local function text(value, x, y, width, size, tint, bold)
        local label = Layout.Text(toast, value, size, tint, bold)
        label.Position = UDim2.fromOffset(x, y)
        label.Size = UDim2.new(width < 0 and 1 or 0, width, 0, 22)
        return label
    end
    text("◆  ITEM FOUND", 16, 10, 112, 12, colors.Success, true)
    local badge = text("PREVIEW", 132, 10, 66, 10, colors.AccentSoft, true)
    badge.BackgroundColor3 = colors.PanelLight
    badge.BackgroundTransparency = 0
    badge.TextXAlignment = Enum.TextXAlignment.Center
    Layout.Round(badge, 6)
    text(name, 16, 37, -32, 17, colors.Text, true)
    text(price .. " gems", 16, 65, 130, 14, colors.Success, true)
    local limit = text("Cap  " .. cap, 148, 65, -164, 13, colors.Muted)
    limit.TextXAlignment = Enum.TextXAlignment.Right

    local duration = Presets.Defaults().ToastDuration
    local state = self:_state()
    if state and type(state.ToastDuration) == "number" then
        local range = Presets.Limits.ToastDuration
        duration = math.clamp(math.floor(state.ToastDuration), range[1], range[2])
    end
    local dismiss = self:_show(toast, duration, "Sample • " .. name)
    local close = Layout.Action(toast, "×", 32, 6, dismiss)
    close.Position = UDim2.new(1, -6, 0, 21)
    close.BackgroundTransparency = 1
    close.TextColor3 = colors.Muted
    close.TextSize = 21

    local track = Layout.Round(Layout.Row(toast, 3), 2)
    track.Position = UDim2.fromOffset(16, 96)
    track.Size = UDim2.new(1, -32, 0, 3)
    track.BackgroundColor3 = colors.PanelLight
    track.BackgroundTransparency = 0
    local bar = Layout.Round(Layout.Row(track, 3), 2)
    bar.BackgroundColor3 = colors.Success
    bar.BackgroundTransparency = 0
    if not self:_reducedMotion() then
        TweenService:Create(bar, TweenInfo.new(duration, Enum.EasingStyle.Linear), {
            Size = UDim2.fromOffset(0, 3),
        }):Play()
    end
end

function Notifications:Push(message, tone)
    local toast = Instance.new("Frame")
    toast.BackgroundColor3 = colors.Panel
    toast.BackgroundTransparency = 0.12
    toast.Size = UDim2.new(1, 0, 0, 52)

    Instance.new("UICorner", toast).CornerRadius = Theme.Corner

    local stroke = Instance.new("UIStroke")
    stroke.Color = tone == "success" and colors.Success or colors.Stroke
    stroke.Transparency = 0.45
    stroke.Parent = toast

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Position = UDim2.fromOffset(14, 0)
    label.Size = UDim2.new(1, -28, 1, 0)
    label.Font = Theme.Font
    label.TextSize = 14
    label.TextColor3 = colors.Text
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextWrapped = true
    label.Text = message
    label.Parent = toast

    toast.BackgroundTransparency = 1
    self:_animate(toast, TweenInfo.new(0.18), { BackgroundTransparency = 0.12 })

    self:_show(toast, 2.4)
end

return Notifications
