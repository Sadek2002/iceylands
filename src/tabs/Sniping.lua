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
local Prices = Runtime.LoadModule("src/shared/Prices.lua")
local Wallet = Runtime.LoadModule("src/core/Wallet.lua")

local function offerLabel(offer)
    local name = offer.name or offer.id or "Unknown item"
    local amount = offer.amount > 1 and (" x" .. offer.amount) or ""
    local finish = offer.finish and offer.finish ~= "Normal" and ("  •  " .. offer.finish) or ""
    local total = Wallet.cost(offer.diamondCost, offer.amount)
    local price = total and Prices.describe(offer.diamondCost, offer.amount, total) or "Price unavailable"
    return ("%.28s%s%s  •  %s"):format(name, amount, finish, price)
end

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
    local function hopNow()
        local reason = state.Mode == "Single" and Targets.blockReason(state)
        if reason then services.Toasts:Push(reason) return end
        local scanner = services.Scanner
        if not scanner then
            services.Toasts:Push("Scanner unavailable")
            return
        end
        local moved, err = scanner:hopNow()
        if moved then
            services.Toasts:Push("Hopping...", "success")
        else
            services.Toasts:Push(err or "hop failed")
        end
    end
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
        local reason = enabled and Targets.blockReason(state)
        if reason then
            services.Toasts:Push(reason)
            return false
        end
        change("HopEnabled", enabled)
    end, services)
    Frost.line(controls, 0)
    local _, setBuy, buyHint = Components.Toggle(controls, "Auto buy", "", state.AutoBuy, function(value)
        change("AutoBuy", value)
    end, services)
    local timing = Frost.panel(right, "Timing", window.Compact)
    slider(timing, "ScanInterval", "Scan interval", true)
    slider(timing, "HopDelay", "Hop delay (s)", true)
    slider(timing, "HopCooldown", "Retry cooldown", true)
    slider(timing, "MaxTriesPerListing", "Attempts per listing", false)
    Layout.Text(Layout.Row(timing, 22), "Auto hop checks availability every 0.5 seconds.", 12, colors.Muted)
    local plaza = Frost.panel(right, "Current plaza", window.Compact)
    local summary = Layout.Row(plaza, 56)
    local status = Layout.Text(summary, "", 13, colors.Text, true)
    status.Size, status.TextWrapped = UDim2.new(1, -76, 1, 0), true
    window.ScanLabel = status
    window:ShowCoverage(services.Scanner and services.Scanner.coverage)
    local routeLabel = Layout.Text(Layout.Row(plaza, 38), "", 12, colors.Muted)
    routeLabel.TextWrapped = true
    local hop = Layout.Action(Layout.Row(plaza, 42), "Hop now", 1, 0, hopNow)
    hop.Size = UDim2.new(1, 0, 1, 0)
    local offers = Layout.Row(plaza, 0)
    offers.AutomaticSize = Enum.AutomaticSize.Y
    offers.Visible = false
    local view
    view = Layout.Action(summary, "View", 68, 0, function()
        offers.Visible = not offers.Visible
        view.Text = offers.Visible and "Hide" or "View"
    end)
    refreshHop = function()
        setBuy(state.AutoBuy)
        buyHint.Text = state.AutoBuy and "Buy matches within your budget." or "Manual mode  /  Show matching booths only."
        local reason = Targets.blockReason(state)
        setHop(state.HopEnabled)
        hopHint.Text = reason or "Checks every 0.5s and stays while any listing matches."
        hopHint.TextColor3 = reason and colors.Warning or colors.Muted
        if state.Mode ~= "Single" then
            routeLabel.Text = "Plaza hop • checks a different server in this plaza (Item List mode)"
        elseif not state.Single then
            routeLabel.Text = "Select a watchlist rule to choose the hop route."
        elseif not state.Single.name then
            routeLabel.Text = "Plaza hop • checks a different server for the selected tier"
        else
            routeLabel.Text = "Item hop • terminal search first, then a different server if no result"
        end
    end
    window.SyncAutomation = refreshHop
    services.Window.OnHopStopped = refreshHop
    refreshHop()

    -- Live offers: cheapest ready listings, refreshed while this page exists.
    local offersBox = Instance.new("Frame")
    offersBox.BackgroundTransparency = 1
    offersBox.Size = UDim2.new(1, 0, 0, 0)
    offersBox.Parent = offers
    local offersLayout = Instance.new("UIListLayout")
    offersLayout.FillDirection = Enum.FillDirection.Vertical
    offersLayout.Parent = offersBox
    local rows = {}
    local function show(index, text, color)
        local label = rows[index]
        if not label then
            label = Layout.Text(offersBox, "", 12, color)
            label.Size = UDim2.new(1, 0, 0, 22)
            label.LayoutOrder = index
            rows[index] = label
        end
        if label.Text ~= text then label.Text = text end
        if label.TextColor3 ~= color then label.TextColor3 = color end
        label.Visible = true
    end

    services.Window:Poll(offersBox, function(current)
        local ok, results = pcall(function()
            local scanner = services.Scanner
            if scanner and scanner.preview then return scanner.preview end
            local Booths = Runtime.LoadModule("src/core/Booths.lua")
            return Booths.readyListings(8)
        end)
        if not current() then return end
        local count = 1
        if not ok then
            show(1, "Offer scan failed", colors.Danger)
        elseif #results == 0 then
            local coverage = services.Scanner and services.Scanner.coverage
            if coverage and coverage.unreadable then
                show(1, "Waiting for readable listings", colors.Warning)
            else
                show(1, "No ready offers", colors.Muted)
            end
        else
            count = #results
            for i, offer in ipairs(results) do
                show(i, offerLabel(offer), i == 1 and colors.AccentSoft or colors.Text)
            end
        end
        for i = count + 1, #rows do rows[i].Visible = false end
        offersBox.Size = UDim2.new(1, 0, 0, count * 22)
    end)
end

return Sniping
