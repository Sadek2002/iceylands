-- Wallet provider: reads the live diamond balance and applies the mode budget
-- rules from references/modes.md.
-- B covers the purchase and stays at or above the reserve:
--   balance >= reserve + cost
-- Session spending cap (0 disables the cap):
--   sessionSpend + cost <= cap
local Wallet = {}

local STAT_NAME = "\u{1F48E} Diamonds"

function Wallet.read()
    local ok, value = pcall(function()
        local player = game:GetService("Players").LocalPlayer
        local stats = player:FindFirstChild("leaderstats")
        local diamonds = stats and stats:FindFirstChild(STAT_NAME)
        return diamonds and diamonds.Value
    end)
    if ok and Wallet.valid(value) then
        return value
    end
    return nil
end

local MAX_SAFE = 9007199254740991

function Wallet.valid(value)
    return type(value) == "number" and value >= 0 and value <= MAX_SAFE and value % 1 == 0
end

function Wallet.cost(unit, quantity)
    if Wallet.valid(unit) and unit > 0 and Wallet.valid(quantity) and quantity > 0 then
        local total = unit * quantity
        if Wallet.valid(total) then return total end
    end
    return nil
end

function Wallet.canSpend(balance, cost, sessionSpend, reserve, cap)
    if reserve == nil then reserve = 0 end
    if sessionSpend == nil then sessionSpend = 0 end
    if cap == nil then cap = 0 end
    if not Wallet.valid(balance) or not Wallet.valid(cost) or cost == 0
        or not Wallet.valid(sessionSpend) or not Wallet.valid(reserve) or not Wallet.valid(cap) then
        return false
    end
    return cost <= balance - reserve and cost <= (cap > 0 and cap or MAX_SAFE) - sessionSpend
end

return Wallet
