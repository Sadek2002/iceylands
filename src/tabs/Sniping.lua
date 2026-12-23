local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")

local Sniping = {}

local colors = Theme.Colors

-- Only abbreviate prices when the shortened amount is exact.
local function gems(amount)
    for _, unit in ipairs({ { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
        if amount >= unit[1] and amount % (unit[1] / 100) == 0 then
            return tostring(amount / unit[1]) .. unit[2]
        end
    end
    return string.format("%.0f", amount)
end

local function offerLabel(offer)
    local name = offer.name or offer.id or "Unknown item"
    local amount = offer.amount > 1 and (" x" .. offer.amount) or ""
    local finish = offer.finish and offer.finish ~= "Normal" and ("  •  " .. offer.finish) or ""
    return ("%.28s%s%s  •  %s"):format(name, amount, finish, gems(offer.diamondCost))
end

function Sniping.Mount(page, services)
    local list = Layout.List(page, 0)
    local state = services.State
    local function change(key, value)
        if state[key] ~= value then
            state[key] = value
            services.Window:SetDirty(true)
        end
    end
    local function slider(row, side, key, title, description, format)
        local range = Presets.Limits[key]
        local card = Components.Slider(row, title, description, range[1], range[2], state[key], function(value)
            change(key, value)
        end, range[3], format)
        card.Size = UDim2.new(0.5, -5, 1, 0)
        card.Position = UDim2.new(side * 0.5, side * 5, 0, 0)
    end
    local function formatLimit(value)
        return value <= 0 and "Off" or gems(value)
    end

    local heading = Layout.Row(list, 36)
    local title = Layout.Text(heading, "Listing preferences", 13, colors.AccentSoft, true)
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
        elseif result.purchases > 0 then
            services.Toasts:Push(("Bought %d offer(s), session spend %s"):format(
                result.purchases, gems(result.sessionSpend)), "success")
        else
            services.Toasts:Push(("Scan done • %d ready offer(s), 0 bought"):format(result.scanned))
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
    local listing = Layout.Row(list, 76)
    slider(listing, 0, "ScanInterval", "Scan interval (s)", "Time between checks.")
    slider(listing, 1, "MaxTriesPerListing", "Attempt limit", "Attempts per listing.")

    -- Buy mode: buying offers automatically or just toasting found ones.
    Layout.Section(list, "Buy mode")
    Components.Segments(list, { "Auto buy", "Manual" },
        state.AutoBuy ~= false and "Auto buy" or "Manual", function(name)
            change("AutoBuy", name == "Auto buy")
        end)

    -- Mode selector: exactly one mode is active. The hop route follows it:
    -- Single Item searches the trading terminal, Item List hops randomly.
    Layout.Section(list, "Mode")
    local refreshRouteLabel
    local updateModeVisibility
    Components.Segments(list, { "Single Item", "Item List" },
        state.Mode == "Single" and "Single Item" or "Item List", function(name)
            change("Mode", name == "Single Item" and "Single" or "List")
            updateModeVisibility()
            if refreshRouteLabel then
                refreshRouteLabel()
            end
        end)

    -- Single Item target: explicit selection, independent of the watchlist.
    local singleControls = {}
    local refreshTargetSummary
    local singleHeading = Layout.Section(list, "Single item target")
    table.insert(singleControls, singleHeading.Parent)
    local targetSummary = Layout.Text(list, "", 12, colors.Muted)
    targetSummary.Size = UDim2.new(1, 0, 0, 20)
    table.insert(singleControls, targetSummary)
    local nameBox = Components.Field(list, "Item name", state.Single and state.Single.name or "",
        "Exact or partial watchlist name", false)
    table.insert(singleControls, nameBox.Parent)
    local priceBox = Components.Field(list, "Max price", state.Single and tostring(state.Single.maxGems) or "",
        "Diamonds, e.g. 20.3M", false)
    table.insert(singleControls, priceBox.Parent)
    local targetRow = Layout.Row(list, 44)
    Layout.Action(targetRow, "Clear", 90, 128, function()
        change("Single", nil)
        refreshTargetSummary()
    end)
    Layout.Action(targetRow, "Set target", 120, 0, function()
        local name = nameBox.Text:match("^%s*(.-)%s*$")
        if name == "" then
            services.Toasts:Push("Enter an item name first")
            return
        end
        local maxGems = Presets.Gems(priceBox.Text)
        if not maxGems then
            services.Toasts:Push("Enter a valid max price, e.g. 20.3M")
            return
        end
        local target, err = Presets.Target({ name = name, maxGems = maxGems })
        if not target then
            services.Toasts:Push(err or "Invalid target")
            return
        end
        change("Single", target)
        refreshTargetSummary()
    end, "primary")
    table.insert(singleControls, targetRow)
    refreshTargetSummary = function()
        local target = state.Single
        if target then
            targetSummary.Text = ("Target: %s • max %s"):format(target.name, gems(target.maxGems))
            targetSummary.TextColor3 = colors.Success
        else
            targetSummary.Text = "No target selected • Single Item mode is idle"
            targetSummary.TextColor3 = colors.Muted
        end
    end
    refreshTargetSummary()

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
        for _, control in ipairs(singleControls) do
            control.Visible = single
        end
        listSummary.Visible = not single
        if not single then
            refreshListSummary()
        end
    end
    updateModeVisibility()

    -- Budget: reserve and session cap are separate limits.
    Layout.Section(list, "Budget")
    local budget = Layout.Row(list, 76)
    slider(budget, 0, "Reserve", "Minimum reserve", "Diamonds never spent (0 = off).", formatLimit)
    slider(budget, 1, "SessionCap", "Session cap", "Max session spend (0 = off).", formatLimit)
    local balance = Layout.Text(list, "", 12, colors.Muted)
    balance.Size = UDim2.new(1, 0, 0, 20)
    local function refreshBalance()
        local Wallet = Runtime.LoadModule("src/core/Wallet.lua")
        local value = Wallet.read()
        local sessionSpend = services.Scanner and services.Scanner.sessionSpend or 0
        if value then
            balance.Text = ("Balance: %s • session spend: %s"):format(gems(value), gems(sessionSpend))
        else
            balance.Text = "Balance: unavailable"
        end
    end
    refreshBalance()

    Layout.Section(list, "Alert preferences")
    local alerts = Layout.Row(list, 76)
    slider(alerts, 0, "ToastDuration", "Alert duration (s)", "How long item alerts stay.")
    local sound = Components.Toggle(alerts, "Alert sound", "Play a short sound with alerts.", state.ToastSounds, function(on)
        change("ToastSounds", on)
    end)
    sound.Size = UDim2.new(0.5, -5, 0, 56)
    sound.Position = UDim2.new(0.5, 5, 0, 10)

    Layout.Section(list, "Plaza preferences")
    local hopControls = {}
    local function updateVisibility()
        for _, control in ipairs(hopControls) do
            control.Visible = state.HopEnabled
        end
    end
    Components.Toggle(list, "Auto hop", "Hops to the Trading Plaza when no eligible offers remain.", state.HopEnabled, function(enabled)
        change("HopEnabled", enabled)
        updateVisibility()
    end)
    -- The hop route follows the mode: Single Item searches the trading terminal
    -- for a server selling the target (random plaza move as fallback); Item List
    -- always takes the random Trading Plaza move.
    Layout.Section(list, "Hop route")
    local routeLabel = Layout.Text(list, "", 12, colors.Muted)
    routeLabel.Size = UDim2.new(1, 0, 0, 20)
    refreshRouteLabel = function()
        routeLabel.Text = state.Mode == "Single"
            and "Item hop • terminal search for the target, random plaza as fallback (Single Item mode)"
            or "Random plaza hop • joins any Trading Plaza server (Item List mode)"
    end
    refreshRouteLabel()
    local delayRow = Layout.Row(list, 76)
    slider(delayRow, 0, "HopDelay", "Hop delay (s)", "Wait before an auto hop fires; disabling Auto hop cancels it.")
    local selected
    for name, id in pairs(Presets.Plazas) do
        if id == state.PlaceId then
            selected = name
        end
    end
    local label = Layout.Section(list, selected and "Destination • Pro requires access" or "Custom place • " .. state.PlaceId)
    local selector = Components.Segments(list, { "Normal", "Pro" }, selected, function(name)
        change("PlaceId", Presets.Plazas[name])
        label.Text = "Destination • Pro requires access"
    end)
    local timing = Layout.Row(list, 76)
    slider(timing, 0, "HopScanInterval", "Idle time (s)", "Wait before a hop.")
    slider(timing, 1, "HopCooldown", "Cooldown (s)", "Time between hops.")
    hopControls = { delayRow, label.Parent, selector, timing }
    updateVisibility()

    -- Live offers: cheapest ready listings, refreshed while this page exists.
    Layout.Section(list, "Live offers")
    local offersBox = Instance.new("Frame")
    offersBox.BackgroundTransparency = 1
    offersBox.Size = UDim2.new(1, 0, 0, 0)
    offersBox.Parent = list
    local offersLayout = Instance.new("UIListLayout")
    offersLayout.FillDirection = Enum.FillDirection.Vertical
    offersLayout.Parent = offersBox
    local function offerRow(parent, text, color)
        local label = Layout.Text(parent, text, 12, color)
        label.Size = UDim2.new(1, 0, 0, 22)
        return label
    end

    local function refreshOffers()
        local ok, results = pcall(function()
            local Booths = Runtime.LoadModule("src/core/Booths.lua")
            return Booths.readyListings(8)
        end)
        for _, child in ipairs(offersBox:GetChildren()) do
            if child:IsA("TextLabel") then
                child:Destroy()
            end
        end
        if not ok then
            offerRow(offersBox, "Offer scan failed", colors.Danger)
            offersBox.Size = UDim2.new(1, 0, 0, 22)
            return
        end
        if #results == 0 then
            offerRow(offersBox, "No ready offers", colors.Muted)
            offersBox.Size = UDim2.new(1, 0, 0, 22)
            return
        end
        for i, offer in ipairs(results) do
            offerRow(offersBox, offerLabel(offer), i == 1 and colors.AccentSoft or colors.Text)
        end
        offersBox.Size = UDim2.new(1, 0, 0, #results * 22)
    end

    task.spawn(function()
        while offersBox.Parent do
            pcall(refreshOffers)
            pcall(refreshBalance)
            task.wait(3)
        end
    end)
end

return Sniping