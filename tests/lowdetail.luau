-- Ordinary client objects plus deterministic signals. Never write desktop graphics settings.
local luau = require("@lune/luau")
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local Enum = roblox.Enum
local mode = luau.load(fs.readFile("src/core/LowDetail.lua"), { environment = { Enum = Enum } })()
local count = 0
local function signal()
    local listeners = {}
    return {
        Connect = function(_, fn)
            count += 1
            listeners[fn] = true
            return { Disconnect = function()
                assert(listeners[fn])
                listeners[fn] = nil
                count -= 1
            end }
        end,
        fire = function(...)
            for fn in pairs(table.clone(listeners)) do fn(...) end
        end,
    }
end
local function container()
    local children = {}
    return {
        GlobalShadows = true, ChildAdded = signal(), ChildRemoved = signal(),
        GetChildren = function() return children end,
        add = function(self, obj)
            obj.Parent = self
            table.insert(children, obj)
            self.ChildAdded.fire(obj)
        end,
        remove = function(self, obj)
            table.remove(children, table.find(children, obj))
            obj.Parent = nil
            self.ChildRemoved.fire(obj)
        end,
    }
end
local function effect(on)
    return { Enabled = on, IsA = function(_, class) return class == "PostEffect" end }
end
local lighting, camera = container(), container()
local changed = signal()
local world = { CurrentCamera = camera, GetPropertyChangedSignal = function() return changed end }
local settings = { SavedQualityLevel = Enum.SavedQualitySetting.Automatic }
local errorCount = 0
local function failure() errorCount += 1 end
local control = mode.new(lighting, world, failure, settings)
local bloom, blur, rays = effect(true), effect(false), effect(true)
lighting:add(bloom)
lighting:add({ IsA = function() return false end }) -- Atmosphere has no Enabled member
lighting:add(blur)
camera:add(rays)
for i = 1, 25 do
    assert(control:Set(true))
    assert(control:Set(true) and count == 5)
    assert(not lighting.GlobalShadows and not bloom.Enabled and not blur.Enabled and not rays.Enabled)
    assert(settings.SavedQualityLevel == Enum.SavedQualitySetting.QualityLevel1)
    local n, shadows, quality = control:Status()
    assert(n == 2 and shadows and quality)
    local extra = effect(true)
    camera:add(extra)
    assert(not extra.Enabled)
    camera:remove(extra)
    assert(extra.Enabled)
    lighting:add(extra)
    assert(not extra.Enabled)
    local nextCamera = container()
    local lens = effect(true)
    nextCamera:add(lens)
    world.CurrentCamera = nextCamera
    changed.fire()
    assert(count == 5 and rays.Enabled and not lens.Enabled)
    world.CurrentCamera = nil
    changed.fire()
    assert(count == 3 and lens.Enabled)
    world.CurrentCamera = camera
    changed.fire()
    assert(not rays.Enabled)
    assert(control:Set(false) and control:Set(false))
    assert(bloom.Enabled and extra.Enabled and not blur.Enabled and rays.Enabled)
    assert(settings.SavedQualityLevel == Enum.SavedQualitySetting.Automatic and lighting.GlobalShadows)
    assert(count == 0 and not control:Pending() and #control.changes == 0)
    lighting:remove(extra)
end
lighting.GlobalShadows = false
settings.SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel5
assert(control:Set(true))
settings.SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel7
assert(control:Set(false))
assert(settings.SavedQualityLevel == Enum.SavedQualitySetting.QualityLevel7 and not lighting.GlobalShadows)
assert(control:Set(true) and control:Stop())
assert(settings.SavedQualityLevel == Enum.SavedQualitySetting.QualityLevel7)
local locked = setmetatable({}, {
    __index = function() return Enum.SavedQualitySetting.Automatic end,
    __newindex = function() error("read only") end,
})
local limited = mode.new(lighting, world, failure, locked)
assert(limited:Set(true))
local _, _, lowest = limited:Status()
assert(not lowest and limited:Stop() and count == 0)
print("25 reversible cycles, late effects, camera swaps, unavailable quality and user overrides passed")

lighting.GlobalShadows = true
local blocked, enabled = true, true
local bad = setmetatable({ IsA = function() return true end }, {
    __index = function(_, key) if key == "Enabled" then return enabled end end,
    __newindex = function(obj, key, value)
        if key ~= "Enabled" then rawset(obj, key, value) return end
        if blocked then error("denied") end
        enabled = value
    end,
})
lighting:add(bad)
assert(not control:Set(true))
assert(lighting.GlobalShadows and bloom.Enabled and not blur.Enabled and rays.Enabled)
assert(settings.SavedQualityLevel == Enum.SavedQualitySetting.QualityLevel7 and count == 0)
blocked = false
assert(control:Set(true) and not enabled)
blocked = true
assert(not control:Stop() and control:Pending() and count == 0)
assert(lighting.GlobalShadows and bloom.Enabled and rays.Enabled)
blocked = false
assert(control:Stop() and enabled and not control:Pending())
lighting:remove(bad)
assert(control:Set(true))
blocked = true
lighting:add(bad)
assert(errorCount == 1 and count == 0 and lighting.GlobalShadows and bloom.Enabled and rays.Enabled)
print("Apply rollback, failed restore retry and late write failure passed")
