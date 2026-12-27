local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local Runtime = _G.IceylandsLoader
local Assets = Runtime.LoadModule("src/shared/Assets.lua")
local ToastView = Runtime.LoadModule("src/ui/ToastView.lua")
local Prices = Runtime.LoadModule("src/shared/Prices.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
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
    bounds.MaxSize = Vector2.new(338, 280)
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

-- The preview and real alerts share one sound owned by the toast holder.
function Notifications:PlayAlertSound()
    local state = self:_state()
    local tone = state and state.AlertTone or Presets.AlertTones[1]
    self.Sounds = self.Sounds or {}
    if self.Sounds[tone] == nil then
        if self.LoadingTone == tone then return end
        self.LoadingTone = tone
        task.spawn(function()
            local ok, id = pcall(Assets.Get, "Alert" .. tone)
            self.Sounds[tone] = ok and id or false
            if self.LoadingTone ~= tone then return end
            self.LoadingTone = nil
            if self.Holder.Parent and self:_state() and self:_state().AlertTone == tone then
                self:_play(self.Sounds[tone])
            end
        end)
    else
        self.LoadingTone = nil
        self:_play(self.Sounds[tone])
    end
end

function Notifications:_play(id)
    pcall(function()
        if not self.Sound then
            local sound = Instance.new("Sound")
            sound.Name = "AlertTone"
            sound.Volume = 0.35
            sound.Parent = self.Holder
            self.Sound = sound
        end
        local source = id or "rbxasset://sounds/electronicpingshort.wav"
        if self.Sound.SoundId ~= source then self.Sound.SoundId = source end
        self.Sound.TimePosition = 0
        self.Sound:Play()
    end)
end

function Notifications:_show(key, panel, accent)
    local state = self:_state()
    local range = Presets.Limits.ToastDuration
    local duration = state and type(state.ToastDuration) == "number"
        and math.clamp(math.floor(state.ToastDuration), range[1], range[2]) or 2.4

    local visible = self.Visible
    for i = #visible, 1, -1 do
        if key and visible[i].Name == key then
            table.remove(visible, i):Destroy()
        end
    end
    if #visible >= 2 then
        -- A burst of purchase confirmations shares the second slot.
        table.remove(visible, visible[1].Name == "FoundOffers" and 2 or 1):Destroy()
    end
    -- The list owns the slot position. Only move the opaque card inside it.
    local slot = Layout.Row(self.Holder, panel.Size.Y.Offset)
    slot.Name, slot.LayoutOrder = key or "Notice", key == "FoundOffers" and -1 or 0
    table.insert(visible, slot)
    panel.Parent = slot
    if state and state.ToastSounds then self:PlayAlertSound() end
    if not self:_reducedMotion() then
        panel.Position = UDim2.fromOffset(0, 12)
        TweenService:Create(panel, TweenInfo.new(0.2), { Position = UDim2.fromOffset(0, 0) }):Play()
        local track = Layout.Round(Layout.Row(panel, 3), 2)
        track.BackgroundColor3, track.BackgroundTransparency = Color3.fromRGB(37, 62, 86), 0
        track.Size, track.Position = UDim2.new(1, -24, 0, 3), UDim2.new(0, 12, 1, -4)
        local bar = Layout.Round(Layout.Row(track, 3), 2)
        bar.Name = "Countdown"
        bar.BackgroundColor3, bar.BackgroundTransparency = accent, 0
        TweenService:Create(bar, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = UDim2.fromOffset(0, 3) }):Play()
    end
    local function dismiss()
        local index = table.find(visible, slot)
        if index then table.remove(visible, index):Destroy() end
    end
    task.delay(duration, function()
        if not table.find(visible, slot) then return end
        if self:_reducedMotion() then dismiss() return end
        local exit = TweenService:Create(panel, TweenInfo.new(0.14), { Position = UDim2.fromOffset(0, 9) })
        exit.Completed:Once(dismiss)
        exit:Play()
    end)
end

function Notifications:_record(title, message)
    local newest = self.History[1]
    if newest and newest.title == title and newest.message == message and title ~= "Purchases" then return end
    local window = self.Services and self.Services.Window
    if window and window.AlertDot then window.AlertDot.Visible = true end
    table.insert(self.History, 1, { title = title, message = message })
    if #self.History > 40 then table.remove(self.History) end
end

function Notifications:PresetResult(ok, message, name, count)
    if not ok then return self:Push(message) end
    local detail = ("%s  •  %d watchlist %s"):format(name, count, count == 1 and "rule" or "rules")
    self:_record("Presets", message .. "  •  " .. detail)
    self:_show(nil, ToastView.card(message, detail, "success"))
end

function Notifications:Push(message, tone, event, offer, historyTitle)
    local app = self.Services
    self:_record(historyTitle or event or "Iceylands", message)
    local icon = offer and ToastView.offerIcon(app, offer)
    if app and app.Webhooks and event then
        if event == "Purchases" then
            local items = offer and { app.Webhooks.item(message, icon, offer) }
            local session = app.Scanner and app.Scanner.session
            app.Webhooks:Emit("Purchases", message, items, { ceiling = session and session.ceiling })
        else
            -- Only send known warning types. Internal error strings can contain private details.
            local public = event == "Hop pending" or event == "Over budget"
            app.Webhooks:Emit("Warnings", public and message or event .. ". Check Iceylands for details.")
        end
    end
    local title, detail = message, nil
    local kind = if tone == "success" then "success"
        elseif event == "Hop pending" then "hop"
        elseif event then "warning" else "info"
    if event == "Purchases" and offer and offer.amount and offer.diamondCost then
        title = ("Bought %d × %s"):format(offer.amount, offer.name or offer.id)
        detail = Prices.describe(offer.diamondCost, offer.amount, offer.diamondCost * offer.amount)
    elseif event and event ~= "Purchases" then
        title, detail = event, message
    end
    self:_show(event == "Hop pending" and "HopWarning" or nil, ToastView.card(title, detail, kind, offer, icon))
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

local function findSummary(match)
    local offer = match.offer
    return ("%s x%d  /  %s"):format(offer.name or offer.id, offer.amount,
        Prices.describe(offer.diamondCost, offer.amount, match.cost))
end

function Notifications:Found(matches, fresh)
    if #matches == 0 then return end
    if fresh then
        for i = 1, math.min(40, #fresh) do
            self:_record("Item found", findSummary(fresh[i]))
        end
        local hooks = self.Services and self.Services.Webhooks
        if hooks then
            hooks:EmitFinds(fresh, function(match)
                return findSummary(match), ToastView.offerIcon(self.Services, match.offer)
            end)
        end
    end
    self:_show("FoundOffers", ToastView.matches(matches, self.Services))
end

return Notifications
