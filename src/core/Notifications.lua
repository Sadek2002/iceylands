local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local Runtime = _G.IceylandsLoader
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Prices = Runtime.LoadModule("src/shared/Prices.lua")
local Badges = Runtime.LoadModule("src/ui/Badges.lua")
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
    bounds.MaxSize = Vector2.new(360, 268)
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
    self.History = {}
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
    if self.Services and (self.Services.LowDetail or (self:_state() and self:_state().Motion == false)) then return true end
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
        -- A burst of purchase confirmations shares the second slot.
        table.remove(visible, visible[1].Name == "FoundOffers" and 2 or 1):Destroy()
    end
    toast.Name = key or "Notice"
    table.insert(visible, toast)
    toast.Parent = self.Holder
    self:_playSound()
    task.delay(duration, dismiss)
    return dismiss
end

function Notifications:_record(title, message)
    local newest = self.History[1]
    if newest and newest.title == title and newest.message == message and title ~= "Purchases" then return end
    local window = self.Services and self.Services.Window
    if window and window.AlertDot then window.AlertDot.Visible = true end
    table.insert(self.History, 1, { title = title, message = message })
    if #self.History > 40 then table.remove(self.History) end
end

local function offerIcon(app, offer)
    local catalog = app and app.Catalog
    local entry = catalog and catalog.entry and offer.id and catalog.entry(offer.id, offer.className)
    if entry and offer.finish and offer.finish:find("Golden", 1, true) and entry.goldenIcon then
        return entry.goldenIcon
    end
    return entry and entry.icon
end

local function thumbnail(app, parent, offer)
    local url = offerIcon(app, offer)
    local badge = Layout.Text(parent, ((offer.name or offer.id or "?"):match(utf8.charpattern) or "?"):upper(),
        14, colors.AccentSoft, true)
    badge.Name = "ListingIcon"
    badge.Size, badge.Position = UDim2.fromOffset(36, 36), UDim2.new(0, 0, 0.5, -18)
    badge.TextXAlignment = Enum.TextXAlignment.Center
    badge.BackgroundTransparency, badge.BackgroundColor3 = 0.3, colors.PanelLight
    Layout.Round(badge, 8)
    if type(url) == "string" and url ~= "" then
        Badges.catalog(badge, url)
    end
    return badge
end

function Notifications:Push(message, tone, event, offer)
    local app = self.Services
    self:_record(event or "Iceylands", message)
    if app and app.Webhooks and event then
        if event == "Purchases" then
            local items = offer and { { text = message, icon = offerIcon(app, offer) } }
            app.Webhooks:Emit("Purchases", message, items)
        else
            -- Only send known warning types. Internal error strings can contain private details.
            local public = event == "Hop pending" or event == "Over budget"
            app.Webhooks:Emit("Warnings", public and message or event .. ". Check Iceylands for details.")
        end
    end
    local toast = Instance.new("Frame")
    toast.BackgroundColor3 = colors.Panel
    toast.BackgroundTransparency = 0.12
    toast.Size = UDim2.new(1, 0, 0, offer and 68 or 56)

    Instance.new("UICorner", toast).CornerRadius = Theme.Corner

    local stroke = Instance.new("UIStroke")
    stroke.Color = tone == "success" and colors.Success or event and colors.Warning or colors.Stroke
    stroke.Transparency = 0.45
    stroke.Parent = toast

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    if offer then thumbnail(app, toast, offer).Position = UDim2.new(0, 12, 0.5, -18) end
    local inset = offer and 58 or 14
    label.Position = UDim2.fromOffset(inset, 0)
    label.Size = UDim2.new(1, -inset - 38, 1, 0)
    label.Font = Theme.Font
    label.TextSize = 14
    label.TextColor3 = colors.Text
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextWrapped = true
    label.Text = message
    label.Parent = toast

    toast.BackgroundTransparency = 1
    self:_animate(toast, TweenInfo.new(0.18), { BackgroundTransparency = 0.12 })

    self:_present(toast, event == "Hop pending" and "HopWarning" or nil)
end

function Notifications:_present(toast, key, header)
    -- Alerts follow the Alert duration preference; errors fall back to a short toast.
    local duration = 2.4
    local state = self:_state()
    if state and type(state.ToastDuration) == "number" then
        local range = Presets.Limits.ToastDuration
        duration = math.clamp(math.floor(state.ToastDuration), range[1], range[2])
    end
    local dismiss = self:_show(toast, duration, key)
    local close = Layout.Action(header or toast, "×", 32, 6, dismiss)
    close.BackgroundTransparency = 1
    close.TextColor3 = colors.Muted
    close.TextSize = 21
end

local function clear(self, key)
    for i, toast in ipairs(self.Visible) do
        if toast.Name == key then
            table.remove(self.Visible, i):Destroy()
            return
        end
    end
end

function Notifications:ClearHop()
    clear(self, "HopWarning")
end

function Notifications:ClearFinds()
    clear(self, "FoundOffers")
end

-- Three visible rows plus one partially scrolled row, even on a busy server.
local ROW_HEIGHT = 47
local function offerList(toast, matches, app)
    local list = Instance.new("ScrollingFrame")
    list.Position = UDim2.fromOffset(14, 34)
    list.Size = UDim2.new(1, -21, 1, -42)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.ScrollingDirection = Enum.ScrollingDirection.Y
    list.ScrollBarThickness = 4
    list.ScrollBarImageColor3 = colors.Accent
    list.CanvasSize = UDim2.fromOffset(0, ROW_HEIGHT * #matches)
    list.Parent = toast
    local rows = {}
    for i = 1, math.min(4, #matches) do
        local row = Layout.Row(list, ROW_HEIGHT)
        local item = Layout.Text(row, "", 13, colors.Text, true)
        item.Position = UDim2.fromOffset(44, 0)
        item.Size = UDim2.new(1, -50, 0, 20)
        local detail = Layout.Text(row, "", 12, colors.AccentSoft)
        detail.Position = UDim2.fromOffset(44, 20)
        detail.Size = UDim2.new(1, -50, 0, 24)
        detail.TextSize = 11
        detail.TextWrapped = true
        rows[i] = { frame = row, item = item, detail = detail }
    end
    local previous
    local function render()
        local offset = math.clamp(math.floor(list.CanvasPosition.Y / ROW_HEIGHT), 0, #matches - #rows)
        if offset == previous then return end
        previous = offset
        for i, row in ipairs(rows) do
            local match = matches[offset + i]
            local offer = match.offer
            if row.icon then row.icon:Destroy() end
            row.icon = thumbnail(app, row.frame, offer)
            local category = offer.className or ""
            if category == "Pet" and offer.finish then category = offer.finish .. " Pet" end
            row.frame.Position = UDim2.fromOffset(0, (offset + i - 1) * ROW_HEIGHT)
            row.item.Text = ("%s x%d"):format(offer.name or offer.id, offer.amount)
            row.detail.Text = category .. "  •  " .. Prices.describe(offer.diamondCost, offer.amount, match.cost)
        end
    end
    render()
    if #matches > #rows then list:GetPropertyChangedSignal("CanvasPosition"):Connect(render) end
end

function Notifications:Found(matches, fresh)
    local count = #matches
    if count == 0 then return end
    if fresh then
        local lines, items = {}, {}
        for i = 1, math.min(40, #fresh) do
            local match = fresh[i]
            local offer = match.offer
            local text = ("%s x%d  /  %s"):format(offer.name or offer.id, offer.amount,
                Prices.describe(offer.diamondCost, offer.amount, match.cost))
            self:_record("Item found", text)
            if i <= 5 then
                table.insert(lines, text)
                table.insert(items, { text = text, icon = offerIcon(self.Services, offer) })
            end
        end
        if #fresh > 5 then
            local extra = ("+%d more listings"):format(#fresh - 5)
            table.insert(lines, extra)
            items[5].text ..= "\n" .. extra
        end
        local hooks = self.Services and self.Services.Webhooks
        if hooks then hooks:Emit("Item found", table.concat(lines, "\n"), items) end
    end
    local toast = Layout.Round(Layout.Row(nil, 42 + ROW_HEIGHT * math.min(count, 3)), 12)
    toast.BackgroundColor3 = colors.Background
    toast.BorderSizePixel = 0
    toast.LayoutOrder = -1
    local stroke = Instance.new("UIStroke", toast)
    stroke.Color, stroke.Transparency = colors.Accent, 0.35
    local header = Layout.Row(toast, 34)
    local title = Layout.Text(header, count == 1 and "1 offer found" or ("%d offers found"):format(count),
        14, colors.Accent, true)
    title.Position = UDim2.fromOffset(14, 0)
    title.Size = UDim2.new(1, -56, 1, 0)
    offerList(toast, matches, self.Services)
    self:_animate(toast, TweenInfo.new(0.18), { BackgroundTransparency = 0.08 })
    self:_present(toast, "FoundOffers", header)
end

return Notifications
