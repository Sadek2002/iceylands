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

local function route(list, app, key)
    local hooks = app.Webhooks
    local input = Components.StackedField(list, key, "", "")
    local card = input.Parent
    card.Size = UDim2.new(1, 0, 0, 82)
    local title = card:FindFirstChildOfClass("TextLabel")
    title.Size, title.TextColor3 = UDim2.fromOffset(128, 34), colors.Text
    input.Name, input.TextEditable = "URL_" .. key, true
    input.Position = UDim2.fromOffset(0, 39)
    input.Size = UDim2.new(1, -70, 0, 38)
    local status = Layout.Text(card, "", 11, colors.Muted)
    status.Position, status.Size = UDim2.fromOffset(126, 0), UDim2.new(1, -276, 0, 34)
    status.TextWrapped = true
    local pending, shown, revision = false, false, 0
    local reveal, test, reuse, set

    local function hide()
        revision += 1
        shown = false
        if input.Parent then input.Text, reveal.Text = "", "Show" end
    end

    local function refresh()
        local active = hooks.Routes[key] ~= nil
        local url = hooks.URLs[key]
        local result = hooks.Status[key]
        test.Visible = active and typeof(hooks.Send) == "function"
        reveal.Visible = url ~= nil
        if reuse then reuse.Visible = not active and hooks.Routes.Purchases ~= nil end
        input.PlaceholderText = if pending then "Paste a URL to enable"
            elseif url then "Saved  •  Paste to replace"
            else "https://discord.com/api/webhooks/…"
        status.Visible = not app.Window.Compact and (not reuse or not reuse.Visible)
        status.Text = active and (result or "On") or (pending and "Needs URL" or "Off")
        status.TextColor3 = result == "Delivered" and colors.Success or colors.Muted
        if app.Window.Compact then
            local errorText = result and result ~= "Delivered" and result ~= "Queued" and result ~= "Sending..."
            status.Visible = active and errorText == true
            status.Position, status.Size = UDim2.fromOffset(0, 79), UDim2.new(1, 0, 0, 26)
            card.Size = UDim2.new(1, 0, 0, status.Visible and 108 or 82)
            test.Text = result == "Delivered" and "Sent" or "Send test"
        end
    end

    local function save(enabled, link)
        local routes, urls = table.clone(hooks.Routes), table.clone(hooks.URLs)
        urls[key], routes[key] = link, enabled and link or nil
        local ok, message = hooks:Save(routes, hooks.Remember, nil, urls)
        if not ok then app.Toasts:Push(message) end
        pending = false
        hide()
        set(hooks.Routes[key] ~= nil)
        refresh()
    end

    local toggle
    toggle, set = Components.Switch(card, hooks.Routes[key] ~= nil, function(value)
        local link = hooks.URLs[key]
        if value and not link then
            pending = true
            refresh()
            return true
        end
        save(value, link)
        return false
    end, app)
    toggle.Position = UDim2.new(1, 0, 0, 17)
    reveal = Layout.Action(card, "Show", 62, 0, function()
        if shown then hide() return end
        if not hooks.URLs[key] then return end
        shown, reveal.Text, input.Text = true, "Hide", hooks.URLs[key]
        local current = revision
        task.delay(15, function()
            if revision == current and input.Parent and input.Text == hooks.URLs[key] then hide() end
        end)
    end)
    reveal.Position, reveal.Name = UDim2.new(1, 0, 0, 58), "Reveal_" .. key
    input.FocusLost:Connect(function()
        local link = input.Text:match("^%s*(.-)%s*$")
        if link == hooks.URLs[key] or (link == "" and not shown) then hide() return end
        if link == "" then save(false, nil) else save(pending or hooks.Routes[key] ~= nil, link) end
    end)
    test = Layout.Action(card, "Send test", 90, 48, function()
        hide()
        hooks:Test(key, app.Catalog)
        refresh()
    end)
    test.Position, test.Name = UDim2.new(1, -48, 0, 17), "Test_" .. key
    if key == "Hourly summary" then
        reuse = Layout.Action(card, "Use Purchases URL", 152, 48, function()
            if not hooks.Routes[key] and hooks.Routes.Purchases then save(true, hooks.Routes.Purchases) end
        end)
        reuse.Position = test.Position
        if app.Window.Compact then reuse.Text, reuse.Size = "Reuse URL", test.Size end
    end
    refresh()
    return { refresh = refresh, hide = hide }
end

local function editor(page, app)
    local hooks = app.Webhooks
    page:ClearAllChildren()
    local list = Layout.List(page, 0)
    local heading = Layout.Row(list, 36)
    Layout.Text(heading, "Discord webhooks", 18, nil, true)
    Layout.Action(heading, "Back", 78, 0, function() app.Window:SelectTab("Settings") end)
    if hooks.Username then
        note(list, "Account  •  @" .. hooks.Username, 22)
        local mode = hooks.ShowUsername == "Hidden" and "Hidden" or hooks.ShowUsername and "Visible" or "Off"
        Components.Segments(list, { "Off", "Hidden", "Visible" }, mode, function(value)
            local policy = value == "Hidden" and "Hidden" or value == "Visible"
            local ok, message = hooks:Save(hooks.Routes, hooks.Remember, policy)
            if not ok then
                app.Toasts:Push(message)
                editor(page, app)
            end
        end)
        note(list, "Receipts and hourly reports only. Hidden sends a spoiler anyone can reveal.", app.Window.Compact and 44 or 26)
    end
    if hooks.Path then
        Components.Toggle(list, "Remember on device", "Save URLs in plaintext for this account.",
            hooks.Remember == true, function(value)
                local ok, message = hooks:Save(hooks.Routes, value)
                if not ok then app.Toasts:Push(message) end
                return ok
            end, app)
    else
        note(list, "Settings only last for this session.")
    end
    if hooks.Warning then note(list, hooks.Warning) end
    if typeof(hooks.Send) ~= "function" then note(list, "This client has no HTTP delivery support.") end
    local views = {}
    for _, key in ipairs(hooks.Types) do table.insert(views, route(list, app, key)) end
    app.Window.HideSecrets = function()
        for _, view in ipairs(views) do view.hide() end
    end
    app.Window:Poll(list, function()
        for _, view in ipairs(views) do view.refresh() end
    end)
end

function AlertSettings.mount(list, page, app)
    if app.Webhooks then
        local state = if typeof(app.Webhooks.Send) ~= "function" then "HTTP unavailable"
            elseif next(app.Webhooks.Routes) then "Enabled" else "Off"
        Components.Button(list, "Discord webhooks", state,
            "Configure", function() editor(page, app) end)
    end
end

return AlertSettings
