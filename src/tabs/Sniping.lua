local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")

local Targets = Runtime.LoadModule("src/core/Targets.lua")
local SingleTarget = Runtime.LoadModule("src/ui/SingleTarget.lua")
local Frost = Runtime.LoadModule("src/ui/Frost.lua")
local Sniping = {}

local colors = Theme.Colors

local gems = Layout.Amount
function Sniping.Mount(page, services)
    local window = services.Window
    local heading, left, right, scroll = Frost.page(page, window, "Sniping")
    local list = Frost.panel(left, "Search mode", window.Compact)
    local state = services.State
    local refreshHop
    local function change(key, value)
        if state[key] ~= value then
            state[key] = value
            services.Window:RulesChanged()
            if key == "Mode" or key == "Single" or key == "AutoBuy" or key == "HopEnabled" then
                refreshHop()
            end
        end
    end
    local function slider(panel, key, title, seconds)
        local range = Presets.Limits[key]
        local function display(value)
            return tostring(value) .. (seconds and key ~= "HopDelay" and "s" or "")
        end
        Components.Slider(panel, title, "", range[1], range[2], state[key], function(value)
            change(key, value)
        end, range[3], display, key == "HopDelay")
    end
    local scan = Layout.Action(heading, "Scan now", 133, 0, function()
        if state.SellEnabled and not state.AutoBuy then
            services.Toasts:Push("Turn on Auto buy to scan while selling.")
            return
        end
        local scanner = services.Scanner
        if not scanner then
            services.Toasts:Push("Scanner unavailable")
            return
        end
        local ok, result = pcall(function()
            return scanner:cycle()
        end)
        if not ok then
            services.Toasts:Push(tostring(result))
        elseif result.blocked then
            services.Toasts:Push(result.blocked)
        elseif result.incomplete and result.purchases == 0 then
            local coverage = result.coverage
            if coverage.unreadable then
                services.Toasts:Push((coverage.reason or "No listing data") .. ". Retrying before auto hop.")
            else
                services.Toasts:Push(("%d/%d booths read. %d offers checked."):format(
                    coverage.readable, coverage.total, result.scanned))
            end
        elseif result.purchases > 0 then
            services.Toasts:Push(("Bought %d offer(s), session spend %s"):format(
                result.purchases, gems(result.sessionSpend)), "success")
        else
            services.Toasts:Push(("%d checked / %d eligible / %d over budget / %d exhausted / %d invalid")
                :format(result.scanned, result.eligible, result.budgetDenied, result.exhausted, result.invalid))
        end
    end, "primary")
    Frost.action(scan, "Scan", 14)
    local updateModeVisibility
    Components.Segments(list, { "Item List", "Single Item" },
        state.Mode == "Single" and "Single Item" or "Item List", function(name)
            change("Mode", name == "Single Item" and "Single" or "List")
            updateModeVisibility()
        end)

    local showTarget = SingleTarget.mount(page, list, services, function(target)
        change("Single", target)
    end, scroll)

    local includeList = Components.Toggle(list, "Include watchlist",
        "Also check enabled items. The lowest matching price cap wins.",
        state.IncludeWatchlist, function(enabled)
            change("IncludeWatchlist", enabled)
        end, services)

    -- Item List summary.
    local listSummary = Layout.Row(list, 60)
    local label = Layout.Text(listSummary, "Watchlist", 15, colors.Text, true)
    label.Size = UDim2.new(1, -75, 0, 26)
    local count = Layout.Text(listSummary, "", 13, colors.Muted, true)
    count.Position, count.Size = UDim2.fromOffset(0, 26), label.Size
    Layout.Action(listSummary, "Edit", 60, 0, function() window:SelectTab("Items") end)
    local function refreshListSummary()
        local enabled = 0
        for _, rule in ipairs(state.Items) do
            if rule.enabled ~= false then enabled += 1 end
        end
        count.Text = ("%d enabled rules"):format(enabled)
    end

    updateModeVisibility = function()
        local single = state.Mode == "Single"
        showTarget(single)
        includeList.Visible = single
        listSummary.Visible = not single
        if not single then
            refreshListSummary()
        end
    end
    updateModeVisibility()

    local controls = Frost.panel(left, "Automation", window.Compact)
    local _, setHop, hopHint = Components.Toggle(controls, "Auto hop", "", state.HopEnabled, function(enabled)
        return window:SetAutomation("HopEnabled", enabled)
    end, services)
    Frost.line(controls, 0)
    local _, setBuy, buyHint = Components.Toggle(controls, "Auto buy", "", state.AutoBuy, function(value)
        return window:SetAutomation("AutoBuy", value)
    end, services)
    Frost.line(controls, 0)
    local _, setSell = Components.Toggle(controls, "Auto sell", "Pauses both. Turn Auto buy back on to buy here.", state.SellEnabled, function(value)
        return window:SetAutomation("SellEnabled", value)
    end, services)
    local schedule = Frost.panel(right, "Buy & sell cycle", window.Compact)
    local _, setCycle, phase = Components.Toggle(schedule, "Repeat cycle", "", state.CycleEnabled, function(enabled)
        return window:SetAutomation("CycleEnabled", enabled)
    end, services)
    local function phaseLabel()
        if state.BalanceCycle then
            phase.Text = "Balance cycle is on in Budget. Enabling this replaces it."
        elseif not state.CycleEnabled then
            phase.Text = "Starts with Auto buy. Auto hop pauses during sales."
        else
            local remaining = math.max(0, (services.CycleDeadline or os.time()) - os.time())
            phase.Text = ("%s  •  %d:%02d until %s"):format(state.SellEnabled and "Selling" or "Buying",
                math.floor(remaining / 60), remaining % 60, state.SellEnabled and "buying" or "selling")
        end
    end
    window:Poll(schedule, phaseLabel)
    for _, key in ipairs({ "BuyMinutes", "SellMinutes" }) do
        local range = Presets.Limits[key]
        local title = key == "BuyMinutes" and "Buy (minutes)" or "Sell (minutes)"
        Components.Slider(schedule, title, "", range[1], range[2], state[key], function(value)
            local active = state.SellEnabled == (key == "SellMinutes")
            if state.CycleEnabled and active and services.CycleDeadline then
                services.CycleDeadline += (value - state[key]) * 60
            end
            change(key, value)
        end, range[3], tostring, true)
    end
    local timing = Frost.panel(right, "Timing", window.Compact)
    slider(timing, "ScanInterval", "Scan interval", true)
    slider(timing, "HopDelay", "Hop delay (s)", true)
    slider(timing, "HopCooldown", "Retry cooldown", true)
    slider(timing, "MaxTriesPerListing", "Attempts per listing", false)
    Layout.Text(Layout.Row(timing, 22), "Auto hop checks availability every 0.5 seconds.", 12, colors.Muted)
    refreshHop = function()
        setCycle(state.CycleEnabled)
        phaseLabel()
        setSell(state.SellEnabled)
        setBuy(state.AutoBuy)
        buyHint.Text = state.AutoBuy and "Buy matches within your budget."
            or state.SellEnabled and "Turn on to buy in this plaza while selling."
            or "Manual mode  /  Show matching booths only."
        local reason = Targets.blockReason(state)
        setHop(state.HopEnabled)
        hopHint.Text = state.SellEnabled and "Paused while selling." or reason or "Checks every 0.5s and stays while any listing matches."
        hopHint.TextColor3 = reason and colors.Warning or colors.Muted
    end
    window.SyncAutomation = refreshHop
    services.Window.OnHopStopped = refreshHop
    refreshHop()
end

return Sniping
