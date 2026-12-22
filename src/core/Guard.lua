local Runtime = _G.IceylandsLoader
local Constants = Runtime.LoadModule("src/shared/Constants.lua")

local Guard = {}

function Guard.IsAllowed()
    return game.GameId == Constants.GameId
        and (game.PlaceId == Constants.PlaceIds.Normal or game.PlaceId == Constants.PlaceIds.Pro)
end

return Guard
