-- Travel and purchase provider.
--
-- Purchase recipe verified live on PlaceId 15502339080:
--   RS.Network.Booths_RequestPurchase:InvokeServer(
--       sellerUserId,                                      -- seller UserId, not booth id
--       { [listingUID] = qty },
--       require(RS.Library.Modules.LuaScanner).Create(-1), -- executor token, server-validated
--       require(RS.Library.Util.BoothBuyFingerprint).Of(listing, qty))
-- Hop: RS.Network["Travel to Trading Plaza"]:InvokeServer(optionalNumber),
-- nil argument allowed; truthy result means the move was accepted.
local Purchase = {}

local function replicated()
    return game:GetService("ReplicatedStorage")
end

function Purchase.hop()
    local ok, result = pcall(function()
        return replicated().Network["Travel to Trading Plaza"]:InvokeServer(nil)
    end)
    if not ok then
        return false, tostring(result)
    end
    if result then
        return true
    end
    return false, "travel request returned nothing"
end

-- offer is a normalized booth offer from Booths.readyListings; offer.raw is the
-- original listing table BoothBuyFingerprint.Of expects.
function Purchase.purchase(offer, quantity)
    if type(offer) ~= "table" or not offer.uid or not offer.sellerUserId or not offer.raw then
        return false, "incomplete offer"
    end
    local qty = quantity or offer.amount or 1
    if qty < 1 then
        return false, "invalid quantity"
    end
    local ok, result = pcall(function()
        local RS = replicated()
        local token = require(RS.Library.Modules.LuaScanner).Create(-1)
        local fingerprint = require(RS.Library.Util.BoothBuyFingerprint).Of(offer.raw, qty)
        return RS.Network.Booths_RequestPurchase:InvokeServer(
            offer.sellerUserId,
            { [offer.uid] = qty },
            token,
            fingerprint)
    end)
    if not ok then
        return false, tostring(result)
    end
    return true
end

return Purchase