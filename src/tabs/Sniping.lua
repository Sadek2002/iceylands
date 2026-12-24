local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")

local Targets = Runtime.LoadModule("src/core/Targets.lua")
local SingleTarget = Runtime.LoadModule("src/ui/SingleTarget.lua")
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
    local list = Layout.List(page, 0)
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
    local function slider(row, side, key, title, description)
        local range = Presets.Limits[key]
        local card = Components.Slider(row, title, description, range[1], range[2], state[key], function(value)
            change(key, value)
        end, range[3], nil, key == "HopDelay")
        if side == nil then return end -- Full-width slider.
        if services.Window.Compact then
            if side == 1 then row.Size = UDim2.new(1, 0, 0, 160) end
            card.Position = UDim2.fromOffset(0, side * 84)
        else
            card.Size = UDim2.new(0.5, -5, 1, 0)
            card.Position = UDim2.new(side * 0.5, side * 5, 0, 0)
        end
    end

    local heading = Layout.Row(list, 36)
    local title = Layout.Text(heading, "Listing preferences", 20, colors.Text, true)
    title.Visible = not services.Window.Compact
    title.Size = UDim2.new(1, -280, 1, 0)
    Layout.Action(heading, "Scan now", 126, 0, function()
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
    end)
    Layout.Action(heading, "Hop now", 126, 136, function()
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
    end, "primary")
    local status = Layout.Text(list, "", 12, colors.AccentSoft, true)
    status.Size = UDim2.new(1, 0, 0, 20)
    services.Window.ScanLabel = status
    services.Window:ShowCoverage(services.Scanner and services.Scanner.coverage)
    local listing = Layout.Row(list, 76)
    slider(listing, 0, "ScanInterval", "Scan interval (s)", "When Auto hop is off.")
    slider(listing, 1, "MaxTriesPerListing", "Attempt limit", "Attempts per listing.")

    -- Buy mode: buying offers automatically or just toasting found ones.
    Layout.Section(list, "Buy mode")
    Components.Segments(list, { "Auto buy", "Manual" },
        state.AutoBuy == true and "Auto buy" or "Manual", function(name)
            change("AutoBuy", name == "Auto buy")
        end)

    Layout.Text(Layout.Row(list, 22), "Partial rules are available in Manual mode only.", 12, colors.Muted)

    Layout.Section(list, "Mode")
    local updateModeVisibility
    Components.Segments(list, { "Single Item", "Item List" },
        state.Mode == "Single" and "Single Item" or "Item List", function(name)
            change("Mode", name == "Single Item" and "Single" or "List")
            updateModeVisibility()
        end)

    local showTarget = SingleTarget.mount(page, list, services, function(target)
        change("Single", target)
    end)

    local includeList = Components.Toggle(list, "Include watchlist",
        "Also check enabled items. The lowest matching price cap wins.",
        state.IncludeWatchlist, function(enabled)
            change("IncludeWatchlist", enabled)
        end, services)

    -- Item List summary.
    local listSummary = Layout.Text(list, "", 12, colors.Muted)
    listSummary.Size = UDim2.new(1, 0, 0, 20)
    local function refreshListSummary()
        local enabled = 0
        for _, rule in ipairs(state.Items) do
            if rule.enabled ~= false then
                enabled += 1
            end
        end
        listSummary.Text = ("%d of %d watchlist rules enabled • manage them in the Items tab")
            :format(enabled, #state.Items)
    end
    refreshListSummary()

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

    Layout.Section(list, "Plaza preferences")
    local _, setHop, hopHint = Components.Toggle(list, "Auto hop", "", state.HopEnabled, function(enabled)
        local reason = enabled and Targets.blockReason(state)
        if reason then
            services.Toasts:Push(reason)
            return false
        end
        change("HopEnabled", enabled)
    end, services)
    Layout.Section(list, "Hop route")
    local routeLabel = Layout.Text(list, "", 12, colors.Muted)
    routeLabel.TextWrapped = true
    routeLabel.Size = UDim2.new(1, 0, 0, services.Window.Compact and 44 or 20)
    local delayRow = Layout.Row(list, 76)
    slider(delayRow, nil, "HopDelay", "Hop delay (s)", "Wait with no matching items.")
    local hintRow = Layout.Row(list, 22)
    local timingHint = Layout.Text(hintRow, "Includes the countdown. Server search may take longer.", 12, colors.Muted)
    timingHint.TextWrapped = true
    if services.Window.Compact then hintRow.Size = UDim2.new(1, 0, 0, 40) end
    local timing = Layout.Row(list, 76)
    slider(timing, nil, "HopCooldown", "Cooldown (s)", "Minimum wait after an attempt.")
    refreshHop = function()
        local reason = Targets.blockReason(state)
        setHop(state.HopEnabled)
        hopHint.Text = reason or "Checks every 0.5s and stays while any listing matches."
        hopHint.TextColor3 = reason and colors.Warning or colors.Muted
        delayRow.Visible, hintRow.Visible, timing.Visible = state.HopEnabled, state.HopEnabled, state.HopEnabled
        if state.Mode ~= "Single" then
            routeLabel.Text = "Plaza hop • checks a different server in this plaza (Item List mode)"
        elseif not state.Single then
            routeLabel.Text = "Set a target to choose the hop route."
        elseif not state.Single.name then
            routeLabel.Text = "Plaza hop • checks a different server for the selected tier"
        else
            routeLabel.Text = "Item hop • terminal search first, then a different server if no result"
        end
    end
    services.Window.OnHopStopped = refreshHop
    refreshHop()

    -- Live offers: cheapest ready listings, refreshed while this page exists.
    Layout.Section(list, "Live offers")
    local offersBox = Instance.new("Frame")
    offersBox.BackgroundTransparency = 1
    offersBox.Size = UDim2.new(1, 0, 0, 0)
    offersBox.Parent = list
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
