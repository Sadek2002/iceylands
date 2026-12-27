-- Local preferences travel once with a server change. Saved profiles stay untouched.
local Runtime = _G.IceylandsLoader
local Config = Runtime.LoadModule("src/core/Config.lua")
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local Wallet = Runtime.LoadModule("src/core/Wallet.lua")
local Http = game:GetService("HttpService")
local Teleport = game:GetService("TeleportService")
local Targets = Runtime.LoadModule("src/core/Targets.lua")
local TradeCycle = Runtime.LoadModule("src/core/TradeCycle.lua")
local TravelState = {}

local KEY = "Iceylands.Session.v1"
local MAX_AGE = 300
local REQUEST_WINDOW = 30
local PAUSED = "Could not verify the previous session. Automatic actions are paused."

local function clear()
    Teleport:SetTeleportSetting(KEY, "")
end

local function save(services, destination, plazaTarget)
    local scanner = services.Scanner
    local session = scanner.session
    if scanner.stopped or services.Config.Warning or session:blocked(services.State.SessionCap) then
        clear()
        return
    end
    assert(session:prepareTransfer(MAX_AGE))
    local state = assert(Config.snapshot(services.State))
    state.LowDetail = services.LowDetail == true
    local data = {
        source = game.JobId, destination = destination, user = services.Player.UserId, time = os.time(),
        plazaTarget = plazaTarget,
        active = services.Config.Active, state = Presets.forStorage(state), dirty = services.Window.Dirty == true,
        cycleDeadline = state.CycleEnabled and services.CycleDeadline or nil,
        lastSaleAt = state.BalanceCycle and state.SellEnabled and services.LastSaleAt or nil,
        waitForSpend = state.BalanceCycle and services.Scanner.waitForSpend or nil,
        autoExecute = services.AutoExecute == true,
        lowDetail = services.LowDetail == true, spent = session.spent, ceiling = session.ceiling,
        files = session.files, revision = session.revision,
    }
    Teleport:SetTeleportSetting(KEY, Http:JSONEncode(data))
    return data.autoExecute
end

local function take(services)
    local text = Teleport:GetTeleportSetting(KEY)
    if text == nil then
        -- A new client has no transfer marker. Only resume the active
        -- account's saved switches after checking its rules and ledger.
        local config, state = services.Config, services.State
        local saved = config.Profiles[config.Active]
        if config.Warning or not saved then return false end
        local sell = saved.SellEnabled == true and Presets.hasActiveSellRule(state.SellItems)
        if not (sell or saved.AutoBuy or saved.HopEnabled or saved.CycleEnabled or saved.BalanceCycle) then return false end
        local session = services.Scanner.session
        if session:blocked(state.SessionCap) or (state.SessionCap > 0 and session.spent >= state.SessionCap) then
            return false, "Automatic actions paused. Check session spending."
        end
        if saved.CycleEnabled or saved.BalanceCycle then
            state.HopEnabled = saved.HopEnabled or saved.ResumeHop
            local key = saved.BalanceCycle and "BalanceCycle" or "CycleEnabled"
            local reason = TradeCycle.change(services, key, true, os.time(), saved.SellEnabled)
            if reason then
                state.HopEnabled = false
                return false, "Cycle paused. " .. reason
            end
            return false
        end
        -- A standalone seller does not need a buy watchlist. Keep hopping
        -- suspended until selling is explicitly stopped.
        if sell then
            state.SellEnabled, state.ResumeHop = true, saved.ResumeHop == true
            if not saved.AutoBuy then return false end
        end
        state.AutoBuy = saved.AutoBuy == true
        local reason = Targets.blockReason(state)
        if reason then
            state.AutoBuy = false
            return false, (sell and "Auto buy paused. " or "Automatic actions paused. ") .. reason
        end
        state.HopEnabled = not sell and saved.HopEnabled == true
        return false
    end
    -- A consumed or deliberately cleared transfer is a same-client reload.
    if text == "" then return false end
    clear()
    local data = Http:JSONDecode(text)
    assert(type(data.source) == "string" and data.source ~= "")
    local returned = data.source == game.JobId
    if returned then
        assert(type(data.plazaTarget) == "string" and data.plazaTarget ~= "" and data.plazaTarget ~= data.source)
    end
    assert(data.user == services.Player.UserId and data.destination == game.PlaceId and game.GameId == Constants.GameId)
    local age = os.time() - data.time
    assert(age >= 0 and age <= MAX_AGE)
    local config, session = services.Config, services.Scanner.session
    local active = Presets.Name(data.active)
    assert(not config.Warning and active and active == data.active)
    assert(type(data.state) == "table" and data.state.Items ~= nil)
    -- Older sessions carried this appearance preference outside the preset.
    if data.state.LowDetail == nil then data.state.LowDetail = data.lowDetail == true end
    -- An in-progress Single Item session from before the toggle was target-only.
    if data.state.IncludeWatchlist == nil then
        data.state.IncludeWatchlist = data.state.Mode ~= "Single"
    end
    -- Pre-Sell transfers have neither field. Reject incomplete new transfers.
    if data.state.SellEnabled == nil and data.state.SellItems == nil then
        data.state.SellEnabled, data.state.SellItems = false, {}
    end
    if data.state.AlertTone == nil then data.state.AlertTone = Presets.AlertTones[1] end
    if data.state.CycleEnabled == nil then data.state.CycleEnabled = false end
    if data.state.ResumeHop == nil then data.state.ResumeHop = false end
    if data.state.BuyMinutes == nil then data.state.BuyMinutes = 60 end
    if data.state.SellMinutes == nil then data.state.SellMinutes = 60 end
    if data.state.BalanceCycle == nil then
        data.state.BalanceCycle = false
        local defaults = Presets.Defaults()
        data.state.SellAt, data.state.BuyAt = defaults.SellAt, defaults.BuyAt
        data.state.NoSaleMinutes = defaults.NoSaleMinutes
    end
    -- A partial copy must never silently inherit zero spending limits.
    for key in pairs(Presets.Defaults()) do
        assert(data.state[key] ~= nil)
    end
    local state = assert(Config.snapshot(data.state))
    Targets.pauseIfInvalid(state)
    if returned then assert(state.HopEnabled) end
    assert(not session:blocked(state.SessionCap) and session.files == data.files)
    if state.CycleEnabled then
        local deadline = data.cycleDeadline
        assert(type(deadline) == "number" and deadline % 1 == 0 and deadline > 0 and deadline <= os.time() + 240 * 60)
        services.CycleDeadline = deadline
    end
    if state.BalanceCycle and state.SellEnabled then
        assert(Wallet.valid(data.lastSaleAt) and data.lastSaleAt <= os.time())
        services.LastSaleAt = data.lastSaleAt
    end
    services.Scanner.waitForSpend = state.BalanceCycle and data.waitForSpend == true
    if session.files then
        -- Never replace a newer charge, an unresolved outcome or a changed ledger.
        assert(session.revision == data.revision and session.spent == data.spent and session.ceiling == data.ceiling)
    else
        assert(Wallet.valid(data.spent) and (data.ceiling == nil or Wallet.valid(data.ceiling)))
        session.spent, session.ceiling = data.spent, data.ceiling
    end
    services.Scanner.sessionSpend = session.spent
    services.State, services.LowDetail = state, state.LowDetail
    if not config.Profiles[active] then
        config.Profiles[active] = Presets.Validate(state)
    end
    config.Active = active
    services.AutoExecute = data.autoExecute == true and services.QueueRelaunch ~= nil
    if returned then
        -- Let the normal scanner recheck matches, honor the cooldown and allow cancellation.
        services.Scanner.lastHop = os.clock()
        services.Scanner.lastPlaza = data.plazaTarget
        return data.dirty == true, "Same server. Auto hop will retry if no matches remain."
    end
    return data.dirty == true
end

function TravelState.restore(services)
    services.State.CycleEnabled, services.State.ResumeHop, services.CycleDeadline = false, false, nil
    services.State.BalanceCycle, services.LastSaleAt = false, nil
    services.AutoExecute = services.Config.AutoExecute == true and services.QueueRelaunch ~= nil
    services.State.AutoBuy, services.State.HopEnabled, services.State.SellEnabled = false, false, false
    local ok, dirty, warning = pcall(take, services)
    if not ok then
        services.State.CycleEnabled, services.State.ResumeHop, services.CycleDeadline = false, false, nil
        services.State.BalanceCycle, services.LastSaleAt = false, nil
        services.State.AutoBuy, services.State.HopEnabled, services.State.SellEnabled = false, false, false
        return false, PAUSED
    end
    return dirty, warning
end

function TravelState.bind(services)
    local player = services.Player
    local scanner = services.Scanner
    local pendingDestination, plazaTarget
    local queued = false
    local function suspend(value)
        if services.Window.SuspendGraphics then services.Window:SuspendGraphics(value) end
    end
    local function clearTransfer()
        pendingDestination, plazaTarget = nil, nil
        scanner:setInTransit(false)
        pcall(clear)
    end
    local function cancel()
        clearTransfer()
        suspend(false)
    end
    local function onFailure()
        local resume = scanner.inTransit and not scanner.stopped and services.State.HopEnabled
        cancel()
        if resume then
            services.Toasts:Push("Teleport failed. Auto hop is checking listings again.")
        end
    end
    local changed = player.OnTeleport:Connect(function(phase, destination)
        if phase == Enum.TeleportState.Failed then
            onFailure()
        elseif phase == Enum.TeleportState.RequestedFromServer or phase == Enum.TeleportState.Started
            or phase == Enum.TeleportState.WaitingForServer or phase == Enum.TeleportState.InProgress then
            -- Only reuse a verified destination within this transfer.
            if phase == Enum.TeleportState.RequestedFromServer then pendingDestination, plazaTarget = nil, nil end
            if destination == nil or destination == 0 then destination = pendingDestination end
            if not destination then return end
            suspend(true)
            if destination ~= Constants.PlaceIds.Normal and destination ~= Constants.PlaceIds.Pro then
                clearTransfer()
                return
            end
            -- Link only a recent regular request, once, even if loading takes a long time.
            if destination ~= pendingDestination then
                local request = scanner.plazaRequest
                local age = request and os.time() - request.time
                plazaTarget = nil
                if destination == game.PlaceId and age and age >= 0 and age <= REQUEST_WINDOW then
                    plazaTarget = request.job
                end
                pendingDestination = destination
            end
            scanner:setInTransit(true)
            local saved, optedIn = pcall(save, services, destination, plazaTarget)
            if not saved then
                pcall(clear)
                services.Toasts:Push(PAUSED)
            elseif optedIn and phase == Enum.TeleportState.InProgress and not queued and services.QueueRelaunch then
                -- Repeated phase notifications must not schedule duplicate launches.
                queued = true
                local ok, result = pcall(services.QueueRelaunch)
                if not ok or result == false then
                    services.Toasts:Push("Auto-execute failed. Open Iceylands manually after switching.")
                end
            end
        end
    end)
    local failed = Teleport.TeleportInitFailed:Connect(function(who)
        if who == player then onFailure() end
    end)
    return function()
        changed:Disconnect()
        failed:Disconnect()
        cancel()
    end
end

return TravelState
