local Runtime = _G.IceylandsLoader
local Targets = Runtime.LoadModule("src/core/Targets.lua")
local TradeCycle = {}

local function canCycle(state)
    local buy = table.clone(state)
    buy.AutoBuy = true
    local reason = Targets.blockReason(buy)
    if reason then return reason end
    for _, row in ipairs(state.SellItems) do
        if row.enabled ~= false and (row.price or row.rapPercent) then return nil end
    end
    return "Set a price and enable at least one sell rule first."
end

local function setSelling(state, enabled)
    if enabled then
        if not state.SellEnabled then state.ResumeHop = state.HopEnabled end
        state.AutoBuy, state.HopEnabled = false, false
    elseif state.SellEnabled then
        state.HopEnabled = state.ResumeHop == true and not Targets.blockReason(state)
        state.ResumeHop = false
    end
    state.SellEnabled = enabled
end

function TradeCycle.change(app, key, value, now)
    local state = app.State
    if key == "HopEnabled" then
        if value and state.SellEnabled then return "Auto hop pauses while selling." end
        if value then
            local reason = Targets.blockReason(state)
            if reason then return reason end
        end
        state.HopEnabled = value
        return nil
    end
    if key == "CycleEnabled" then
        if value then
            local reason = canCycle(state)
            if reason then return reason end
            setSelling(state, false)
            state.AutoBuy = true
            app.CycleDeadline = now + state.BuyMinutes * 60
        else
            state.SellEnabled, state.ResumeHop = false, false
            state.AutoBuy, state.HopEnabled = false, false
            app.CycleDeadline = nil
        end
        state.CycleEnabled = value
        return nil
    end

    -- An explicit manual override ends the cycle so a timer cannot undo it.
    state.CycleEnabled, app.CycleDeadline = false, nil
    if key == "SellEnabled" then
        setSelling(state, value)
    elseif key == "AutoBuy" then
        if value then setSelling(state, false) end
        state.AutoBuy = value
        Targets.pauseIfInvalid(state)
    end
end

-- Keep the phase deadline across transfers. Switch only between transactions.
function TradeCycle.advance(app, now)
    local state = app.State
    if not state.CycleEnabled or app.Scanner.inTransit or app.Scanner.stopped then return end
    if app.CycleDeadline and now < app.CycleDeadline then return end
    local reason = canCycle(state)
    if reason then
        TradeCycle.change(app, "CycleEnabled", false, now)
    else
        local sell = not state.SellEnabled
        setSelling(state, sell)
        state.AutoBuy = not sell
        app.CycleDeadline = now + (sell and state.SellMinutes or state.BuyMinutes) * 60
    end
    -- Invalidate any outstanding scan or listing plan. The shared lock
    -- prevents a new transaction until a previously submitted one settles.
    app.Scanner:setState(state)
    app.Selling:setState(state)
    if app.Window then app.Window:Refresh() end
    if reason then app.Toasts:Push("Cycle paused. " .. reason) end
end

return TradeCycle
