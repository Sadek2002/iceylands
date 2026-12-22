local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local Catalog = Runtime.LoadModule("src/shared/Catalog.lua")

local Booths = {}

local function show(services, section, draft, index)
    services.BoothsPage = section
    services.ItemDraft = draft
    services.ItemIndex = index
    services.Window:SelectTab("Booths")
end

local function editItem(parent, services)
    local draft, index = services.ItemDraft, services.ItemIndex
    local items = services.State.Items
    local name = Components.Field(parent, "Item name", draft.name or "", "Name or UID required")
    local uid = Components.Field(parent, "Item UID", draft.uid or "", "Optional UUID")
    local class = Components.Field(parent, "Class", draft.class or "", "Any")
    local price = Components.Field(parent, "Max gems", draft.maxGems or "", "160M")
    local partial = draft.partial == true
    Components.Toggle(parent, "Partial name", "Match words within a name.", partial, function(enabled)
        partial = enabled
    end)
    Components.Button(parent, index and "Update item" or "Add item", "A UID selects one copy.", "Apply", function()
        local updated = table.clone(items)
        updated[index or #items + 1] = {
            name = name.Text ~= "" and name.Text or nil,
            uid = uid.Text ~= "" and uid.Text or nil,
            class = class.Text ~= "" and class.Text or nil,
            maxGems = price.Text,
            partial = partial,
        }
        local valid, err = Presets.Items(updated)
        if not valid then
            services.Toasts:Push(err .. ". Check name, UID and gems.")
            return
        end
        services.State.Items = valid
        show(services, "Items")
    end)
    if index then
        Components.Button(parent, "Remove item", draft.name or draft.uid, "Remove", function()
            table.remove(items, index)
            show(services, "Items")
        end)
    end
end

local function itemList(parent, services)
    local items = services.State.Items
    local count = 0
    local rows = {}
    for i, item in ipairs(items) do
        local detail = item.uid and "UID " .. item.uid:sub(1, 8) or item.class or "Any class"
        if not item.uid then
            for _, sample in ipairs(Catalog) do
                local name, term = sample.name:lower(), item.name:lower()
                if (name == term or (item.partial and name:find(term, 1, true)))
                    and (not item.class or sample.class:lower() == item.class:lower()) then
                    if sample.gems <= item.maxGems then
                        detail = "Within cap"
                        count += 1
                        break
                    else
                        detail = "Above cap"
                    end
                end
            end
        end
        rows[i] = string.format("Max %.0f gems\n%s", item.maxGems, detail)
    end
    Components.Button(parent, "Offline preview", ("%d items  /  %d within cap"):format(#items, count), "New item", function()
        show(services, "Items", {})
    end)
    for i, item in ipairs(items) do
        Components.Button(parent, item.name or item.uid, rows[i], "Edit", function()
            show(services, "Items", item, i)
        end)
    end
end

local function catalog(parent, services)
    for _, sample in ipairs(Catalog) do
        local index
        for i, item in ipairs(services.State.Items) do
            if not item.uid and item.name:lower() == sample.name:lower()
                and (item.class or ""):lower() == sample.class:lower() then
                index = i
                break
            end
        end
        local price = ("%s  /  %.0f gems"):format(sample.class, sample.gems)
        Components.Button(parent, sample.name, price, index and "Edit" or "Choose", function()
            local draft = index and services.State.Items[index]
                or { name = sample.name, class = sample.class, maxGems = sample.gems }
            show(services, "Items", draft, index)
        end)
    end
end

local function timing(parent, services)
    local state = services.State
    local selector
    Components.Toggle(parent, "Auto Hop", "Preview only. No teleports.", state.HopEnabled, function(enabled)
        state.HopEnabled = enabled
        selector.Visible = enabled
    end)
    local selected = state.PlaceId == Presets.Plazas.Pro and "Pro" or "Normal"
    if state.PlaceId ~= Presets.Plazas[selected] then
        selected = nil
    end
    local details
    local function description()
        local label = selected or ("Custom " .. state.PlaceId)
        return "Universe " .. Presets.PreviewUniverse .. "  /  " .. label .. "\nPro requires access."
    end
    selector = Components.Segments(parent, { "Normal", "Pro" }, selected, function(name)
        selected = name
        state.PlaceId = Presets.Plazas[name]
        details.Text = description()
    end)
    selector.Visible = state.HopEnabled

    local function slider(key, title, description)
        local range = Presets.Limits[key]
        Components.Slider(parent, title, description, range[1], range[2], state[key], function(value)
            state[key] = value
        end, range[3])
    end
    slider("HopScanInterval", "Idle time (s)", "Time before a simulated hop.")
    slider("HopCooldown", "Cooldown (s)", "Delay between simulated hops.")
    slider("ScanInterval", "Scan interval (s)", "Time between sample checks.")
    slider("MaxTriesPerListing", "Attempts per item", "Maximum attempts in the preset.")
    local _, body = Components.TextBlock(parent, "Plaza preview", description(), 104)
    details = body
end

function Booths.Mount(parent, services)
    local section = services.BoothsPage or "Items"
    Components.Segments(parent, { "Items", "Catalog", "Timing" }, section, function(name)
        show(services, name)
    end)
    if section == "Catalog" then
        catalog(parent, services)
    elseif section == "Timing" then
        timing(parent, services)
    elseif services.ItemDraft then
        editItem(parent, services)
    else
        itemList(parent, services)
    end
end

return Booths
