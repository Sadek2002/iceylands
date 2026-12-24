-- Travel and purchase provider.
--
-- Purchase recipe verified live on PlaceId 15502339080:
--   RS.Network.Booths_RequestPurchase:InvokeServer(
--       sellerUserId,                                      -- seller UserId, not booth id
--       { [listingUID] = qty },
--       require(RS.Library.Modules.LuaScanner).Create(-1), -- executor token, server-validated
--       require(RS.Library.Util.BoothBuyFingerprint).Of(listing, qty))
-- Generic hop: RS.Network["Travel to Trading Plaza"]:InvokeServer(optionalNumber),
-- nil argument allowed; truthy result means the move was accepted.
--
-- Targeted hop (verified live against PlaceId 15502339080):
--   RS.Network.TradingTerminal_Search:InvokeServer(className, stackKey, minAmount, voiceEnabled)
--     -> (result, reason); a hit is {booth, job_id, place_id, user_id},
--     a miss is nil plus an optional reason string. minAmount must be >= 1.
--   Join with TeleportService:TeleportToPlaceInstance(place_id, job_id, player, nil,
--     {IsTerminalTeleport = true, TargetBoothId = booth, TerminalStackKey = stackKey,
--      TerminalClassName = className}).
-- StackKey (AbstractItem.StackKey): string keys of the item data with _am, _lk,
-- _to and _uq stripped, FastJSON-encoded (e.g. {"id":"Exclusive Egg 75"}).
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

-- StackKey, built the way AbstractItem.StackKey does: keep the string keys of
-- the item data, strip _am/_lk/_to/_uq, JSON-encode. FastJSON live, HttpService
-- as the fallback (tests and degraded environments).
function Purchase.stackKey(data)
    if type(data) ~= "table" then
        return nil
    end
    local clean = {}
    for key, value in pairs(data) do
        if type(key) == "string" and key ~= "_am" and key ~= "_lk" and key ~= "_to" and key ~= "_uq" then
            clean[key] = value
        end
    end
    -- FastJSON lives under RS.Library.Functions (verified live); the Universal
    -- path the game's own modules sometimes use is a dead require here.
    local ok, encoded = pcall(function()
        return require(replicated().Library.Functions.FastJSON).Encode(clean)
    end)
    if not ok then
        ok, encoded = pcall(function()
            return game:GetService("HttpService"):JSONEncode(clean)
        end)
    end
    if ok and type(encoded) == "string" then
        return encoded
    end
    return nil
end

-- Search the trading terminal for a server selling the given stack.
-- Returns true, result on a hit ({booth, job_id, place_id, user_id});
-- true, nil, reason on a miss; false, err when the call itself failed.
function Purchase.terminalSearch(className, stackKey, minAmount)
    if type(className) ~= "string" or type(stackKey) ~= "string" then
        return false, "invalid search arguments"
    end
    local amount = math.floor(tonumber(minAmount) or 1)
    if amount < 1 then
        amount = 1 -- the server asserts on minAmount = 0
    end
    local ok, result, reason = pcall(function()
        return replicated().Network.TradingTerminal_Search:InvokeServer(className, stackKey, amount, false)
    end)
    if not ok then
        return false, tostring(result)
    end
    return true, result, reason
end

-- Join the server the terminal found, carrying the teleport payload the game's
-- own TerminalTeleport handler expects.
function Purchase.joinInstance(placeId, jobId, boothId, stackKey, className)
    if type(placeId) ~= "number" or type(jobId) ~= "string" then
        return false, "invalid teleport target"
    end
    local ok, err = pcall(function()
        game:GetService("TeleportService"):TeleportToPlaceInstance(placeId, jobId, game.Players.LocalPlayer, nil, {
            IsTerminalTeleport = true,
            TargetBoothId = boothId,
            TerminalStackKey = stackKey,
            TerminalClassName = className,
        })
    end)
    if not ok then
        return false, tostring(err)
    end
    return true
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
    -- Verified live: the server returns true on success and a clean false on
    -- rejection (no error thrown), so only a true result counts as Bought.
    if result == true then
        return true
    end
    return false, "server rejected purchase"
end

return Purchase