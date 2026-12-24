-- Low detail: client-side render cuts that keep the sniper fully functional.
--
-- Apply (first call only; Revert restores everything):
--   UserSettings():GetService("UserGameSettings")
--     GraphicsMode = Manual, SavedQualityLevel = 1 -> lightest render pipeline,
--     fewer streamed parts and effects (CPU + GPU + RAM).
--   Lighting: GlobalShadows off and every post-effect instance disabled
--     (Atmosphere, Bloom, ColorCorrection, DepthOfField, SunRays, Sparkles,
--     Smoke, Fire, Blur). Instances are disabled, never destroyed, so Revert
--     restores the exact original state.
local LowDetail = {}

-- Post-effect classes LowDetail disables while active.
local POST_EFFECTS = {
    Atmosphere = true,
    BloomEffect = true,
    ColorCorrectionEffect = true,
    DepthOfFieldEffect = true,
    SunRaysEffect = true,
    Sparkles = true,
    Smoke = true,
    Fire = true,
    BlurEffect = true,
}

local saved -- snapshot of the originals; nil while low detail is off

local function userGameSettings()
    return game:GetService("UserSettings"):GetService("UserGameSettings")
end

function LowDetail.Apply()
    if saved then
        return
    end
    local snapshot = { effects = {} }
    local ok, settings = pcall(userGameSettings)
    if ok and settings then
        snapshot.GraphicsMode = settings.GraphicsMode
        snapshot.SavedQualityLevel = settings.SavedQualityLevel
        -- Manual mode first: some clients ignore SavedQualityLevel otherwise.
        pcall(function()
            settings.GraphicsMode = Enum.GraphicsMode.Manual
        end)
        pcall(function()
            settings.SavedQualityLevel = 1
        end)
    end
    local lighting = game:GetService("Lighting")
    snapshot.GlobalShadows = lighting.GlobalShadows
    pcall(function()
        lighting.GlobalShadows = false
    end)
    for _, child in ipairs(lighting:GetChildren()) do
        if POST_EFFECTS[child.ClassName] and child.Enabled then
            snapshot.effects[child] = true
            pcall(function()
                child.Enabled = false
            end)
        end
    end
    saved = snapshot
end

function LowDetail.Revert()
    local snapshot = saved
    if not snapshot then
        return
    end
    saved = nil
    local ok, settings = pcall(userGameSettings)
    if ok and settings then
        if snapshot.GraphicsMode then
            pcall(function()
                settings.GraphicsMode = snapshot.GraphicsMode
            end)
        end
        if snapshot.SavedQualityLevel then
            pcall(function()
                settings.SavedQualityLevel = snapshot.SavedQualityLevel
            end)
        end
    end
    local lightingOk, lighting = pcall(function()
        return game:GetService("Lighting")
    end)
    if lightingOk and lighting then
        pcall(function()
            lighting.GlobalShadows = snapshot.GlobalShadows
        end)
    end
    for instance in pairs(snapshot.effects) do
        if instance.Parent then
            pcall(function()
                instance.Enabled = true
            end)
        end
    end
end

-- Single entry point for the toggle: idempotent in both directions.
function LowDetail.Set(enabled)
    if enabled then
        LowDetail.Apply()
    else
        LowDetail.Revert()
    end
end

return LowDetail