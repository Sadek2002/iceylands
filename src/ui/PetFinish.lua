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
    local header = Layout.Row(variant, 24)
    Layout.Text(header, multi and (draft.tier and "Finishes" or "Finishes (empty accepts any)") or "Finish",
        13, colors.Muted, true)
    local refreshPicker, finishValue
    if multi then
        local picker
        picker, refreshPicker = FinishPicker(variant, draft, 2, changed, draft.tier and header)
        picker.Position = UDim2.fromOffset(0, 30)
    else
        local finish = draft.finish
        local shiny = finish and finish:find("Shiny", 1, true) ~= nil or false
        local base = draft.tier and not finish and "Any"
            or finish and finish:find("Golden", 1, true) and "Gold"
            or finish and finish:find("Rainbow", 1, true) and "Rainbow" or "Normal"
        finishValue = function()
            -- An unrestricted tier already matches all six finishes in saved presets.
            if base == "Any" then return nil end
            local value = base == "Gold" and "Golden" or base
            if shiny then value = base == "Normal" and "Shiny" or "Shiny " .. value end
            return value
        end
        local function setFinish()
            local value = finishValue()
            if draft.finish == value then return end
            draft.finish, draft.variants = value, nil
            changed()
        end
        local toggle = Layout.Row(variant, 38)
        toggle.Position = UDim2.fromOffset(0, 77)
        Layout.Text(toggle, "Shiny", 13, colors.Text, true)
        local _, setShiny = Components.Switch(toggle, shiny, function(value)
            shiny = value
            setFinish()
        end, app)
        local options = { "Normal", "Gold", "Rainbow" }
        local hint
        if draft.tier then
            table.insert(options, "Any")
            hint = Layout.Text(variant, "All six finishes, including Shiny", 12, colors.Muted)
            hint.Position, hint.Size = toggle.Position, toggle.Size
        end
        local function showShiny()
            toggle.Visible = base ~= "Any"
            if hint then hint.Visible = not toggle.Visible end
            if not toggle.Visible and shiny then
                shiny = false
                setShiny(false)
            end
        end
        local choices = Components.Segments(variant, options, base, function(choice)
            base = choice
            showShiny()
            setFinish()
        end)
        choices.Position = UDim2.fromOffset(0, 30)
        showShiny()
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
