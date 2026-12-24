local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")

local SingleTarget = Runtime.LoadModule("src/ui/SingleTarget.lua")
local Sniping = {}

local colors = Theme.Colors

local gems = Layout.Amount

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
            services.Window:RulesChanged()
        end
    end
    local function slider(row, side, key, title, description)
        local range = Presets.Limits[key]
        local card = Components.Slider(row, title, description, range[1], range[2], state[key], function(value)
            change(key, value)
        end, range[3])
        if services.Window.Compact or key == "HopDelay" then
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
    local listing = Layout.Row(list, 76)
    slider(listing, 0, "ScanInterval", "Scan interval (s)", "Time between checks.")
    slider(listing, 1, "MaxTriesPerListing", "Attempt limit", "Attempts per listing.")

    -- Buy mode: buying offers automatically or just toasting found ones.
    Layout.Section(list, "Buy mode")
    Components.Segments(list, { "Auto buy", "Manual" },
        state.AutoBuy == true and "Auto buy" or "Manual", function(name)
            change("AutoBuy", name == "Auto buy")
        end)

    Layout.Text(Layout.Row(list, 22), "Partial rules are available in Manual mode only.", 12, colors.Muted)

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

    local showTarget = SingleTarget.mount(page, list, services, function(target)
        change("Single", target)
    end)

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
        listSummary.Visible = not single
        if not single then
            refreshListSummary()
        end
    end
    updateModeVisibility()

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
    routeLabel.TextWrapped = true
    routeLabel.Size = UDim2.new(1, 0, 0, services.Window.Compact and 44 or 20)
    refreshRouteLabel = function()
        routeLabel.Text = state.Mode == "Single"
            and "Item hop • terminal search for the target, random plaza as fallback (Single Item mode)"
            or "Random plaza hop • joins any Trading Plaza server (Item List mode)"
    end
    refreshRouteLabel()
    local delayRow = Layout.Row(list, 76)
    slider(delayRow, 0, "HopDelay", "Hop delay (s)", "Wait before a hop starts.")
    local destination = Layout.Row(list, 22)
    Layout.Text(destination, "Destination is chosen automatically.", 12, colors.Muted)
    local timing = Layout.Row(list, 76)
    slider(timing, 0, "HopScanInterval", "Idle time (s)", "Wait before a hop.")
    slider(timing, 1, "HopCooldown", "Cooldown (s)", "Time between hops.")
    hopControls = { delayRow, destination, timing }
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
            local Booths = Runtime.LoadModule("src/core/Booths.lua")
            return Booths.readyListings(8)
        end)
        if not current() then return end
        local count = 1
        if not ok then
            show(1, "Offer scan failed", colors.Danger)
        elseif #results == 0 then
            show(1, "No ready offers", colors.Muted)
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
