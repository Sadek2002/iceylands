local Runtime = _G.IceylandsLoader
local Assets = Runtime.LoadModule("src/shared/Assets.lua")
local GuiService = game:GetService("GuiService")
local Badges = {}

-- Original tier artwork packed as eight columns of 64px frames at 20 fps.
local cache, loading, animated = {}, {}, {}
local function visible(image)
    local node = image
    while node do
        if node:IsA("GuiObject") and not node.Visible then return false end
        if node:IsA("ScreenGui") then return not node:GetAttribute("LowDetailActive") and not node:GetAttribute("MotionOff") end
        node = node.Parent
    end
    return false
end

local function animate(image)
    if GuiService.ReducedMotionEnabled then return end
    local start = not next(animated)
    animated[image] = true
    if not start then return end
    task.spawn(function()
        while next(animated) do
            local frame = math.floor(os.clock() * 20) % 48
            local offset = Vector2.new(frame % 8 * 64, math.floor(frame / 8) * 64)
            local active = false
            for sprite in pairs(animated) do
                if not sprite.Parent then
                    animated[sprite] = nil
                elseif not GuiService.ReducedMotionEnabled and visible(sprite) then
                    sprite.ImageRectOffset = offset
                    active = true
                end
            end
            task.wait(active and 0.05 or 0.4)
        end
    end)
end

function Badges.catalog(parent, url)
    local image = Instance.new("ImageLabel")
    image.Name = "CatalogImage"
    image.Size = UDim2.fromScale(1, 1)
    image.BackgroundTransparency = 1
    image.Parent = parent
    local function loaded()
        parent.TextTransparency = image.IsLoaded and 1 or 0
    end
    image:GetPropertyChangedSignal("IsLoaded"):Connect(loaded)
    image.Image = url
    -- Cached images can complete synchronously.
    pcall(loaded)
end

local function attach(parent, key, url)
    if not parent.Parent then return end
    local image = Instance.new("ImageLabel")
    image.BackgroundTransparency = 1
    image.Size = UDim2.fromScale(1, 1)
    image.Name = key
    image.Parent = parent
    if key ~= "Gem" then
        image.ImageRectSize = Vector2.new(64, 64)
        local function loaded()
            if image.IsLoaded then
                parent.TextTransparency = 1
                if not animated[image] then animate(image) end
            end
        end
        image:GetPropertyChangedSignal("IsLoaded"):Connect(loaded)
        image.Image = url
        loaded()
    else
        image.Image = url
    end
end

function Badges.mount(parent, key)
    if not Assets.Files[key] or cache[key] == false then return end
    if cache[key] then attach(parent, key, cache[key]) return end
    if loading[key] then table.insert(loading[key], parent) return end
    loading[key] = { parent }
    task.spawn(function()
        local ok, url = pcall(Assets.Get, key)
        cache[key] = ok and url or false
        local pending = loading[key]
        loading[key] = nil
        if cache[key] then
            for _, tile in ipairs(pending) do attach(tile, key, url) end
        end
    end)
end

return Badges
