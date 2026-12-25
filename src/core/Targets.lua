-- Inspect only committed, validated rules for the active mode.
local Targets = {}

function Targets.usable(rule, autoBuy)
    return rule and rule.enabled ~= false and (rule.name or rule.uid or rule.tier)
        and not (autoBuy and rule.partial)
end

function Targets.blockReason(state)
    if state.Mode == "Single" then
        if state.Single and state.Single.partial and state.AutoBuy then
            return "Choose an exact target or switch to Manual."
        end
        if not Targets.usable(state.Single, state.AutoBuy) or not state.Items or not table.find(state.Items, state.Single) then
            return "Choose an enabled watchlist rule first."
        end
        return nil
    end
    if not state.Items or #state.Items == 0 then return "Add an item or tier to the watchlist first." end
    for _, rule in ipairs(state.Items) do
        if Targets.usable(rule, state.AutoBuy) then return nil end
    end
    if state.AutoBuy then return "Enable an item or tier eligible for Auto buy." end
    return "Add and enable an item or tier in the watchlist."
end

function Targets.pauseIfInvalid(state)
    if not state.HopEnabled then return end
    local reason = Targets.blockReason(state)
    if reason then
        state.HopEnabled = false
        return reason
    end
end

return Targets
