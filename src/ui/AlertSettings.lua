local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors
local AlertSettings = {}

local function note(list, message, height)
    local text = Layout.Text(Layout.Row(list, height or 46), message, 13, colors.Muted)
    text.TextWrapped = true
    return text
end

function AlertSettings.history(page, app)
    if app.Window.AlertDot then app.Window.AlertDot.Visible = false end
    page:ClearAllChildren()
    local list = Layout.List(page, 0)
    Layout.Action(Layout.Row(list, 40), "Back to settings", 142, 0, function()
        app.Window:SelectTab("Settings")
    end)
    Layout.Section(list, "Recent alerts")
    if #app.Toasts.History == 0 then note(list, "No alerts yet in this plaza.") end
    for _, event in ipairs(app.Toasts.History) do
        local card = Components.Card(list, 78)
        local title = Layout.Text(card, event.title, 13, colors.Accent, true)
        title.Position, title.Size = UDim2.fromOffset(12, 4), UDim2.new(1, -24, 0, 20)
        local detail = Layout.Text(card, event.message, 13)
        detail.Position, detail.Size = UDim2.fromOffset(12, 24), UDim2.new(1, -24, 0, 48)
        detail.TextWrapped = true
    end
end

local descriptions = {
    ["Item found"] = "Matches and estimated profit or loss at RAP.",
    Purchases = "Receipts and estimated profit or loss at RAP.",
    ["Hourly summary"] = "One report per hour with estimated profit, rank and best time.",
    Warnings = "Hop notices and spending limits.",
}

local function route(list, app, key)
    local hooks = app.Webhooks
    local url = hooks.Routes[key]
    local input, status, test, reveal, sample, reuse
    local pending, shown, revision = false, false, 0

    local function hide()
        revision += 1
        if not input.Parent then return end
        if shown then
            input.Text = ""
            input.TextWrapped = false
            input.Size = UDim2.new(1, -74, 0, 38)
            input.Parent.Size = UDim2.new(1, 0, 0, 62)
            input.TextEditable = hooks.Routes[key] == nil
        end
        shown, reveal.Text = false, "Show"
    end

    local function refresh()
        local active = hooks.Routes[key] ~= nil
        local available = typeof(hooks.Send) == "function"
        test.Visible = active and available
        if reuse then reuse.Parent.Visible = not active and hooks.Routes.Purchases ~= nil end
        if test.Visible then sample.Text = "Sample  •  " .. hooks.sample(key, app.Catalog) end
        sample.Parent.Visible = test.Visible
        reveal.Visible = url ~= nil
        if not reveal.Visible and shown then hide() end
        input.TextEditable = not active and not shown
        input.PlaceholderText = if active then "Configured  •  switch off to replace"
            elseif url then "Entered  •  switch on to connect"
            else "https://discord.com/api/webhooks/…"
        local result = hooks.Status[key]
        status.Text = if not available then "HTTP unavailable"
            elseif active then result or "On  •  waiting for an event"
            elseif pending then "Paste a URL to finish enabling"
            elseif url then "Ready to enable" else "Off"
        status.TextColor3 = if active and result == "Delivered" then colors.Success
            elseif not available or pending then colors.Warning else colors.Muted
    end

    local function save(value)
        local routes = table.clone(hooks.Routes)
        routes[key] = value and url or nil
        local ok, message = hooks:Save(routes, hooks.Remember)
        pending = false
        if not ok then
            if value then url = nil end
            app.Toasts:Push(message)
        end
        refresh()
        return ok
    end

    local function readInput()
        hide()
        local text = input.Text:match("^%s*(.-)%s*$")
        input.Text = ""
        if text ~= "" then url = text end
    end

    local _, set = Components.Toggle(list, key, descriptions[key], url ~= nil, function(value)
        if value and typeof(hooks.Send) ~= "function" then
            app.Toasts:Push("HTTP delivery is unavailable in this client.")
            return false
        end
        readInput()
        if value and not url then
            pending = true
            refresh()
            return true
        end
        return save(value)
    end, app)
    input = Components.StackedField(list, key .. " URL", "", "")
    input.Size = UDim2.new(1, -74, 0, 38)
    reveal = Layout.Action(input.Parent, "Show", 66, 0, function()
        if shown then hide() return end
        if not url then return end
        shown, reveal.Text = true, "Hide"
        input.TextEditable = false
        input.TextWrapped = true
        local height = 22 + 18 * math.ceil(#url / (app.Window.Compact and 23 or 42))
        input.Size = UDim2.new(1, -74, 0, height)
        input.Parent.Size = UDim2.new(1, 0, 0, height + 24)
        input.Text = url
        local current = revision
        task.delay(15, function()
            if revision == current and input.Parent then hide() end
        end)
    end)
    reveal.Position = UDim2.new(1, 0, 0, 43)
    reveal.Name = "Reveal_" .. key
    input.FocusLost:Connect(function()
        if shown or hooks.Routes[key] then return end
        readInput()
        if pending and url then
            set(save(true))
        else
            refresh()
        end
    end)
    if key == "Hourly summary" then
        reuse = Layout.Action(Layout.Row(list, 38), "Use Purchases URL", 178, 0, function()
            if hooks.Routes[key] or not hooks.Routes.Purchases then return end
            hide()
            input.Text = ""
            url = hooks.Routes.Purchases
            set(save(true))
        end)
        note(list, "Enable Remember on device for reports across hops and rankings on this device. Use the same summary URL on each account to compare.", 74)
    end
    sample = note(list, "", key == "Warnings" and 46 or 96)
    local row = Layout.Row(list, 38)
    status = Layout.Text(row, "", 13, colors.Muted)
    status.Size, status.TextWrapped = UDim2.new(1, -115, 1, 0), true
    test = Layout.Action(row, "Send test", 102, 0, function()
        hide()
        hooks:Test(key, app.Catalog)
        refresh()
    end)
    test.Name = "Test_" .. key
    refresh()
    return { refresh = refresh, hide = readInput }
end

local function editor(page, app)
    local hooks = app.Webhooks
    page:ClearAllChildren()
    local list = Layout.List(page, 0)
    Layout.Section(list, "Discord webhooks")
    if hooks.Username then
        Layout.Section(list, "Account  •  @" .. hooks.Username)
        Components.Toggle(list, "Show Roblox username", "Include your full username on receipts and hourly reports.",
            hooks.ShowUsername, function(value)
                local ok, message = hooks:Save(hooks.Routes, hooks.Remember, value)
                if not ok then app.Toasts:Push(message) end
                return ok
            end, app)
    end
    if hooks.Path then
        Components.Toggle(list, "Remember on device", "Save URLs in plaintext for this account across hops.",
            hooks.Remember == true, function(value)
                local ok, message = hooks:Save(hooks.Routes, value)
                if not ok then app.Toasts:Push(message) end
                return ok
            end, app)
    else
        note(list, "Settings only last for this session.")
    end
    note(list, "Paste a Discord webhook URL and enable the event. Every alert and test message includes your gem balance.", 64)
    if hooks.Warning then note(list, hooks.Warning) end
    if typeof(hooks.Send) ~= "function" then note(list, "This client has no HTTP delivery support.") end
    local views = {}
    for _, key in ipairs(hooks.Types) do
        table.insert(views, route(list, app, key))
    end
    app.Window.HideSecrets = function()
        for _, view in ipairs(views) do view.hide() end
    end
    app.Window:Poll(list, function()
        for _, view in ipairs(views) do view.refresh() end
    end)
    Layout.Action(Layout.Row(list, 46), "Done", 105, 0, function()
        app.Window:SelectTab("Settings")
    end, "primary")
end

function AlertSettings.mount(list, page, app)
    Components.Button(list, "Alert history", "Recent events in this plaza.", "View alerts", function()
        AlertSettings.history(page, app)
    end)
    if app.Webhooks then
        local state = if typeof(app.Webhooks.Send) ~= "function" then "HTTP unavailable"
            elseif next(app.Webhooks.Routes) then "Enabled" else "Off"
        Components.Button(list, "Discord webhooks", state,
            "Configure", function() editor(page, app) end)
    end
end

return AlertSettings
