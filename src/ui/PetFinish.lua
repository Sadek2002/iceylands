local Runtime = _G.IceylandsLoader
local Components = Runtime.LoadModule("src/ui/Components.lua")
local FinishPicker = Runtime.LoadModule("src/ui/FinishPicker.lua")
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local colors = Runtime.LoadModule("src/shared/Theme.lua").Colors

-- Both editors work on their own draft. Only the watchlist has a RAP to invalidate.
return function(list, app, draft, multi, changed)
    changed = changed or function() end
    local variant = Layout.Row(list, multi and 148 or 119)
    local hasFinish = draft.finish ~= nil or draft.variants ~= nil
    local function showVariant()
        variant.Visible = draft.tier ~= nil or (draft.class or ""):lower() == "pet"
            or (not draft.class and hasFinish)
    end
    showVariant()
    Layout.Text(Layout.Row(variant, 24), multi and "Finishes (empty accepts any)" or "Finish", 13, colors.Muted, true)
    local finish = draft.finish
    local shiny = finish and finish:find("Shiny", 1, true) ~= nil or false
    local base = finish and finish:find("Golden", 1, true) and "Gold"
        or finish and finish:find("Rainbow", 1, true) and "Rainbow" or "Normal"
    local function finishValue()
        local value = base == "Gold" and "Golden" or base
        if shiny then value = base == "Normal" and "Shiny" or "Shiny " .. value end
        return value
    end
    local refreshPicker
    if multi then
        local picker
        picker, refreshPicker = FinishPicker(variant, draft, 2, changed)
        picker.Position = UDim2.fromOffset(0, 30)
    else
        local function setFinish()
            local value = finishValue()
            if draft.finish == value then return end
            draft.finish, draft.variants = value, nil
            changed()
        end
        local choices = Components.Segments(variant, { "Normal", "Gold", "Rainbow" }, base, function(choice)
            base = choice
            setFinish()
        end)
        choices.Position = UDim2.fromOffset(0, 30)
        local toggle = Layout.Row(variant, 38)
        Layout.Text(toggle, "Shiny", 13, colors.Text, true)
        Components.Switch(toggle, shiny, function(value)
            shiny = value
            setFinish()
        end, app)
        toggle.Position = UDim2.fromOffset(0, 77)
    end

    local function refresh()
        showVariant()
        if not variant.Visible then
            draft.finish, draft.variants = nil, nil
        elseif not multi and not draft.finish then
            draft.finish = finishValue()
        end
        if refreshPicker then refreshPicker() end
    end
    return variant, refresh
end
