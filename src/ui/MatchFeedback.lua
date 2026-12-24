local Runtime = _G.IceylandsLoader
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local MatchFeedback = {}

local function outline(booth)
    local mark = Instance.new("Highlight")
    mark.Name = "IceylandsMatch"
    mark.Adornee = booth
    mark.OutlineColor = colors.Accent
    mark.OutlineTransparency = 0
    mark.FillTransparency = 1
    mark.DepthMode = Enum.HighlightDepthMode.Occluded
    mark.Parent = booth
    return mark
end

-- Keep one outline per actual model, even when several rows or rules match.
-- A nil snapshot means the old scan is no longer valid.
function MatchFeedback.new(toasts)
    local marks, seen = {}, {}
    return function(matches)
        local wanted, current = {}, {}
        local fresh = false
        if matches then
            for _, match in ipairs(matches) do
                local offer = match.offer
                if offer.booth and offer.booth.Parent then wanted[offer.booth] = true end
                local key = tostring(offer.sellerUserId) .. "/" .. tostring(offer.uid)
                if seen[key] ~= offer.diamondCost then fresh = true end
                current[key] = offer.diamondCost
            end
        end
        for booth, mark in pairs(marks) do
            if not wanted[booth] or mark.Parent ~= booth then
                marks[booth] = nil
                mark:Destroy()
            end
        end
        for booth in pairs(wanted) do
            if not marks[booth] then marks[booth] = outline(booth) end
        end
        seen = current
        if fresh then toasts:Found(matches) end
        if not matches then toasts:ClearFinds() end
    end
end

return MatchFeedback
