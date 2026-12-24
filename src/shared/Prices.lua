local Prices = {}
local units = { { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }

-- Only abbreviate prices when the shortened amount is exact.
function Prices.amount(amount)
    if not amount then return "No RAP" end
    for _, unit in ipairs(units) do
        if amount >= unit[1] and amount % (unit[1] / 100) == 0 then
            return tostring(amount / unit[1]) .. unit[2]
        end
    end
    return string.format("%.0f", amount)
end

function Prices.describe(unit, quantity, total)
    if quantity == 1 then return Prices.amount(unit) end
    return ("%s each  /  %s total"):format(Prices.amount(unit), Prices.amount(total))
end

return Prices
