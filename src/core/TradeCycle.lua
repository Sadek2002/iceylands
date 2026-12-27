local Runtime = _G.IceylandsLoader
local Targets = Runtime.LoadModule("src/core/Targets.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local TradeCycle = {}

local function canCycle(state)
    local buy = table.clone(state)
    buy.AutoBuy = true
    local reason = Targets.blockReason(buy)
    if reason then return reason end
    if Presets.hasActiveSellRule(state.SellItems) then return nil end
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

local function balance(app)
    local observed = app.Wallet and app.Wallet.read()
    local session = app.Scanner and app.Scanner.session
    if session then return session:balance(observed) end
    return observed
end

local function phase(app, sell, now, early)
    local state = app.State
    setSelling(state, sell)
    state.AutoBuy = not sell
    app.CycleDeadline = state.CycleEnabled and now + (sell and state.SellMinutes or state.BuyMinutes) * 60 or nil
    app.LastSaleAt = state.BalanceCycle and sell and now or nil
    if app.Scanner then
        app.Scanner.floorReached = nil
        -- An unaffordable stack must not immediately reverse an early return.
        app.Scanner.waitForSpend = early == true
    end
end

function TradeCycle.change(app, key, value, now, resumeSelling)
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
    if value and (key == "CycleEnabled" or key == "BalanceCycle") then
        local reason = canCycle(state)
        if reason then return reason end
        local byBalance = key == "BalanceCycle"
        local sell = false
        if byBalance then
            local floor = Presets.balanceFloor(state)
            if state.BuyAt <= floor then return "Set Buy again at above the sell threshold and reserve." end
            local gems = balance(app)
            if not gems and resumeSelling == nil then return "Waiting for your gem balance. Try again shortly." end
            -- Saved runs can start before the wallet is ready. Both workers
            -- wait for a balance before submitting an action.
            sell = if gems then gems <= floor or (resumeSelling == true and gems < state.BuyAt)
                else resumeSelling == true
        end
        state.BalanceCycle, state.CycleEnabled = byBalance, not byBalance
        phase(app, sell, now)
        return nil
    end

    -- Manual overrides cancel both kinds of automatic phase changes.
    state.CycleEnabled, state.BalanceCycle = false, false
    app.CycleDeadline, app.LastSaleAt = nil, nil
    if key == "SellEnabled" then
        setSelling(state, value)
    elseif key == "AutoBuy" then
        -- Opting back into buying keeps the booth open in this plaza.
        if state.SellEnabled then state.HopEnabled = false end
        state.AutoBuy = value
        Targets.pauseIfInvalid(state)
    else
        state.SellEnabled, state.ResumeHop = false, false
        state.AutoBuy, state.HopEnabled = false, false
    end
end

function TradeCycle.canList(app)
    if not app.State.BalanceCycle then return true end
    local gems = balance(app)
    return gems ~= nil and gems < app.State.BuyAt
end

local function balanceTransition(app, now)
    local state, scanner = app.State, app.Scanner
    local session = scanner.session
    if session and session:blocked(state.SessionCap) then return false end
    local gems = balance(app)
    if not gems then return false end
    local floor = Presets.balanceFloor(state)
    if not state.SellEnabled then
        if gems >= state.BuyAt then scanner.floorReached = nil end
        return gems <= floor or scanner.floorReached
    end
    if gems <= floor or (state.SessionCap > 0 and scanner.sessionSpend >= state.SessionCap) then return false end
    if gems >= state.BuyAt then return true end
    local stalled = state.NoSaleMinutes > 0 and app.LastSaleAt and now - app.LastSaleAt >= state.NoSaleMinutes * 60
    return app.Selling.stockEmpty or stalled, true
end

function TradeCycle.advance(app, now)
    local state = app.State
    if not (state.CycleEnabled or state.BalanceCycle) or app.Scanner.inTransit or app.Scanner.stopped then return end
    local early
    if state.BalanceCycle then
        local change
        change, early = balanceTransition(app, now)
        if not change then return end
    elseif app.CycleDeadline and now < app.CycleDeadline then
        return
    end
    local reason = canCycle(state)
    if reason then
        TradeCycle.change(app, "CycleEnabled", false, now)
    else
        phase(app, not state.SellEnabled, now, early)
    end
    -- Invalidate any outstanding scan or listing plan. The shared lock
    -- prevents a new transaction until a previously submitted one settles.
    app.Scanner:setState(state)
    app.Selling:setState(state)
    if app.Window then app.Window:Refresh() end
    if reason then app.Toasts:Push("Cycle paused. " .. reason) end
end

return TradeCycle
