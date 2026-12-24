local Runtime = _G.IceylandsLoader
local Layout = Runtime.LoadModule("src/ui/Layout.lua")
local Theme = Runtime.LoadModule("src/shared/Theme.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")
local colors = Theme.Colors

-- An empty selection accepts any finish. Keep legacy rows intact until a click.
return function(parent, draft, columns, changed, anyHeader)
    local grid = Layout.Row(parent, math.ceil(#Presets.Finishes / columns) * 38)
    local chips = {}
    local any
    local function refresh()
        if any then
            local selected = not draft.finish and not draft.variants
            any.BackgroundColor3 = selected and colors.AccentSoft or colors.Panel
            any.TextColor3 = selected and colors.Black or colors.Text
        end
        for name, chip in pairs(chips) do
            local selected = draft.finish == name or (draft.variants and table.find(draft.variants, name))
            chip.BackgroundColor3 = selected and colors.AccentSoft or colors.Panel
            chip.TextColor3 = selected and colors.Black or colors.Text
        end
    end
    if anyHeader then
        any = Layout.Action(anyHeader, "Any", 72, 0, function()
            if not draft.finish and not draft.variants then return end
            draft.finish, draft.variants = nil, nil
            changed()
            refresh()
        end)
        any.Size = UDim2.fromOffset(72, 24)
    end
    for i, name in ipairs(Presets.Finishes) do
        local chip = Instance.new("TextButton")
        chip.Size = UDim2.new(1 / columns, -6, 0, 32)
        chip.Position = UDim2.new(((i - 1) % columns) / columns, 3, 0, math.floor((i - 1) / columns) * 38 + 3)
        chip.Font = Theme.FontBold
        chip.TextSize = 12
        chip.Text = name
        chip.Parent = grid
        Layout.Round(chip, 7)
        chips[name] = chip
        chip.Activated:Connect(function()
            local choices = draft.variants or { draft.finish }
            local at = table.find(choices, name)
            if at then
                table.remove(choices, at)
            else
                table.insert(choices, name)
            end
            draft.finish = nil
            draft.variants = #choices > 0 and choices or nil
            changed()
            refresh()
        end)
    end
    refresh()
    return grid, refresh
end
