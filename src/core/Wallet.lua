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
    if ok and type(value) == "number" then
        return value
    end
    return nil
end

function Wallet.canSpend(balance, cost, sessionSpend, reserve, cap)
    if type(balance) ~= "number" or type(cost) ~= "number" then
        return false
    end
    reserve = reserve or 0
    sessionSpend = sessionSpend or 0
    if balance < reserve + cost then
        return false
    end
    if cap and cap > 0 and sessionSpend + cost > cap then
        return false
    end
    return true
end

return Wallet