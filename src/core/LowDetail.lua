-- Track only writes made by this window, including the previous quality enum.
local LowDetail = {}
LowDetail.__index = LowDetail

function LowDetail.new(lighting, world, onFailure, settings)
    return setmetatable({
        lighting = lighting,
        settings = settings,
        world = world,
        onFailure = onFailure,
        changes = {},
        connections = {},
        cameraConnections = {},
    }, LowDetail)
end

local function disconnect(list)
    for _, connection in ipairs(list) do connection:Disconnect() end
    table.clear(list)
end

function LowDetail:_apply(object, key, value, owner)
    local original = object[key]
    assert(original ~= nil, "Could not read " .. key)
    if original == value then return end
    -- Record before writing so even a failed application can unwind.
    table.insert(self.changes, {
        object = object, key = key, owner = owner, original = original, applied = value,
    })
    object[key] = value
    assert(object[key] == value, "Could not apply " .. key)
end

function LowDetail:Status()
    local effects, shadows = 0, false
    for _, change in ipairs(self.changes) do
        if change.key == "Enabled" then effects += 1 end
        if change.key == "GlobalShadows" then shadows = true end
    end
    local ok, lowest = pcall(function()
        return self.settings.SavedQualityLevel == Enum.SavedQualitySetting.QualityLevel1
    end)
    return effects, shadows, ok and lowest
end

function LowDetail:_restore(owner, object)
    local failure
    for i = #self.changes, 1, -1 do
        local change = self.changes[i]
        if (not owner or change.owner == owner) and (not object or change.object == object) then
            local ok, err = pcall(function()
                -- Detached effects can be reused. Restore those too.
                local target, key = change.object, change.key
                -- Respect newer choices made through Roblox's own settings.
                if target[key] == change.applied then
                    target[key] = change.original
                    assert(target[key] == change.original, "Could not restore " .. key)
                end
            end)
            if ok then
                table.remove(self.changes, i)
            else
                failure = err -- retain failed writes for retry
            end
        end
    end
    return failure == nil, failure
end

function LowDetail:Stop()
    self.token = nil
    disconnect(self.connections)
    disconnect(self.cameraConnections)
    self.camera = nil
    return self:_restore()
end

function LowDetail:_listen(list, signal, callback)
    local token = self.token
    table.insert(list, signal:Connect(function(...)
        if self.token ~= token then return end
        local ok, err = pcall(callback, ...)
        if not ok then
            self:Stop()
            self.onFailure(err)
        end
    end))
end

function LowDetail:_watch(parent, connections)
    local function add(effect)
        if effect.Parent == parent and effect:IsA("PostEffect") then
            self:_apply(effect, "Enabled", false, parent)
        end
    end
    self:_listen(connections, parent.ChildAdded, add)
    self:_listen(connections, parent.ChildRemoved, function(effect)
        assert(self:_restore(parent, effect))
        -- Deferred events can arrive after a move to the other watched parent.
        if effect.Parent == self.lighting or (self.camera and effect.Parent == self.camera) then
            if effect:IsA("PostEffect") then self:_apply(effect, "Enabled", false, effect.Parent) end
        end
    end)
    for _, child in ipairs(parent:GetChildren()) do add(child) end
end

function LowDetail:_cameraChanged()
    local camera = self.world.CurrentCamera
    if self.camera == camera then return end
    disconnect(self.cameraConnections)
    if self.camera then assert(self:_restore(self.camera)) end
    self.camera = camera
    if camera then self:_watch(camera, self.cameraConnections) end
end

function LowDetail:Set(enabled)
    if not enabled then return self:Stop() end
    if self.token then return true end
    local restored, reason = self:_restore()
    if not restored then return false, reason end
    self.token = {}
    local ok, err = pcall(function()
        self:_apply(self.lighting, "GlobalShadows", false, self.lighting)
        if self.settings then
            local applied = pcall(function()
                self:_apply(self.settings, "SavedQualityLevel", Enum.SavedQualitySetting.QualityLevel1, self.settings)
            end)
            -- Some clients expose the preference as read-only.
            if not applied then assert(self:_restore(self.settings)) end
        end
        self:_watch(self.lighting, self.connections)
        self:_listen(self.connections, self.world:GetPropertyChangedSignal("CurrentCamera"), function()
            self:_cameraChanged()
        end)
        self:_cameraChanged()
    end)
    if not ok then self:Stop() end
    return ok, err
end

function LowDetail:Pending()
    return self.token == nil and #self.changes > 0
end

return LowDetail
