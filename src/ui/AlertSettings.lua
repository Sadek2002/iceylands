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

local function editor(page, app)
    local hooks = app.Webhooks
    page:ClearAllChildren()
    local list = Layout.List(page, 0)
    Layout.Section(list, "Discord webhooks")
    note(list, "Enable only the events you want to send. Destinations stay separate from shared presets.", 58)
    if hooks.Warning then note(list, hooks.Warning) end
    if typeof(hooks.Send) ~= "function" then note(list, "This client has no HTTP delivery support.") end
    local descriptions = {
        ["Item found"] = "New matches and prices.",
        Purchases = "Confirmed purchases and totals.",
        Warnings = "Hop notices and spending limits.",
    }
    local enabled, urls, fields = {}, table.clone(hooks.Routes), {}
    for _, key in ipairs(hooks.Types) do
        enabled[key] = urls[key] ~= nil
        local input
        Components.Toggle(list, key, hooks.Status[key] or descriptions[key], enabled[key], function(value)
            enabled[key], input.Parent.Visible = value, value
        end, app)
        input = Components.StackedField(list, key .. " URL", "", urls[key] and "Saved • paste to replace" or "https://discord.com/api/webhooks/…")
        fields[key] = input
        input.Parent.Visible = enabled[key]
        input.FocusLost:Connect(function()
            if input.Text ~= "" then
                urls[key] = input.Text:match("^%s*(.-)%s*$")
                input.Text = ""
                input.PlaceholderText = "Entered • paste to replace"
            end
        end)
    end
    local remember = hooks.Remember == true
    if hooks.Path then
        Components.Toggle(list, "Remember on device", "Stores URLs in a local plaintext file across hops.", remember,
            function(value) remember = value end, app)
    else
        note(list, "Settings only last for this session.")
    end
    local row = Layout.Row(list, 46)
    local function back() app.Window:SelectTab("Settings") end
    Layout.Action(row, "Cancel", 86, 145, back)
    Layout.Action(row, "Save webhooks", 136, 0, function()
        local routes = {}
        for _, key in ipairs(hooks.Types) do
            if enabled[key] then
                local text = fields[key].Text:match("^%s*(.-)%s*$")
                routes[key] = text ~= "" and text or urls[key] or ""
            end
        end
        local ok, message = hooks:Save(routes, remember)
        app.Toasts:Push(message, ok and "success" or nil)
        if ok then back() end
    end, "primary")
end

function AlertSettings.mount(list, page, app)
    Components.Button(list, "Alert history", "Recent events in this plaza.", "View alerts", function()
        AlertSettings.history(page, app)
    end)
    if app.Webhooks then
        Components.Button(list, "Discord webhooks", next(app.Webhooks.Routes) and "Enabled" or "Off",
            "Configure", function() editor(page, app) end)
    end
end

return AlertSettings
