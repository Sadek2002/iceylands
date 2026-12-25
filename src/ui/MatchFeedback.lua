local Runtime = _G.IceylandsLoader
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local MatchFeedback = {}

-- A match is reported before the spending checks. Only the completed scan
-- can explain why an offer is still on screen.
local function statusText(result, cooldown, reason)
    if result.blocked then
        return "Auto buy paused  •  Check Budget", colors.Warning
    elseif result.eligible > result.purchases and cooldown > 0 then
        local text = ("Auto buy  •  Cooldown %ds"):format(cooldown)
        if reason then text ..= "\n" .. reason:gsub("%s+", " ") end
        return text, colors.Warning
    elseif result.budgetDenied > 0 and result.exhausted > 0 then
        return "Auto buy  •  Budget and attempt limits", colors.Warning
    elseif result.budgetDenied > 0 then
        return "Auto buy  •  " .. result.budgetReason, colors.Warning
    elseif result.exhausted > 0 then
        return "Auto buy  •  Attempt limit reached", colors.Warning
    elseif result.purchases > 0 then
        return ("Auto buy  •  %d confirmed"):format(result.purchases), colors.Success
    elseif result.eligible == 0 then
        return "Auto buy  •  Waiting for booth update", colors.Muted
    end
    return "Auto buy  •  Checking offers", colors.Muted
end

-- Keep the reason for a paused hop visible after the timed alert expires.
function MatchFeedback.banner(root, open)
    local button = Layout.Action(root, "", 310, 0, open, "floating")
    button.Name = "HopMatches"
    button.AnchorPoint = Vector2.new(0.5, 0)
    button.Size = UDim2.new(1, -24, 0, 88)
    Instance.new("UISizeConstraint", button).MaxSize = Vector2.new(310, 88)
    button.BackgroundTransparency = 0.14
    button.Visible = false
    button.ZIndex = 5

    local function line(y, right, width, color)
        local text = Layout.Text(button, "", 12, color, true)
        text.Position = UDim2.new(right and 1 or 0, right and -width - 18 or 18, 0, y)
        text.Size = right and UDim2.fromOffset(width, 20) or UDim2.new(1, -width - 40, 0, 20)
        if right then text.TextXAlignment = Enum.TextXAlignment.Right end
        return text
    end
    local heading = line(6, false, 64, colors.Accent)
    local item = line(27, false, 98, colors.Text)
    local price = line(27, true, 98, colors.AccentSoft)
    local status = line(48, false, 0, colors.Muted)
    status.Name = "MatchStatus"
    status.Size = UDim2.new(1, -36, 0, 33)
    status.TextWrapped = true
    line(6, true, 64, colors.Text).Text = "View all  ›"
    local function update(summary, offer, autoBuy)
        heading.Text = summary
        item.Text = ("%s x%d"):format(offer.name or offer.id, offer.amount)
        price.Text = Layout.Amount(offer.diamondCost) .. (offer.amount > 1 and " each" or "")
        status.Text = autoBuy and "Auto buy  •  Checking offers" or "Manual  •  Auto buy off"
        status.TextColor3 = colors.Muted
    end
    local function showResult(result, cooldown, reason)
        status.Text, status.TextColor3 = statusText(result, cooldown, reason)
    end
    return button, update, showResult
end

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
    local marks, seen, wanted, current = {}, {}, {}, {}
    return function(matches)
        -- Reuse the two snapshot maps on each half-second refresh.
        table.clear(current)
        local fresh
        if matches then
            for _, match in ipairs(matches) do
                local offer = match.offer
                if offer.booth and offer.booth.Parent then wanted[offer.booth] = true end
                local key = match.key or (tostring(offer.sellerUserId) .. "/" .. tostring(offer.uid))
                if not current[key] and seen[key] ~= offer.diamondCost then
                    fresh = fresh or {}
                    table.insert(fresh, match)
                end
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
        table.clear(wanted)
        seen, current = current, seen
        if fresh then toasts:Found(matches, fresh) end
        if not matches or #matches == 0 then toasts:ClearFinds() end
    end
end

return MatchFeedback
