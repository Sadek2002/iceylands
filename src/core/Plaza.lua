-- Regular hops stay in the current plaza and require an explicit destination.
local Plaza = {}
local endpoint = "https://games.roblox.com/v1/games/%.0f/servers/Public?sortOrder=Desc&excludeFullGames=true&limit=100"

local function list()
    local body = game:HttpGet(endpoint:format(game.PlaceId))
    return game:GetService("HttpService"):JSONDecode(body).data
end

function Plaza.find(previous)
    if type(game.JobId) ~= "string" or game.JobId == "" then
        return nil, "Current server ID unavailable."
    end
    local ok, servers = pcall(list)
    if not ok or type(servers) ~= "table" then
        return nil, "Could not load the public plaza list."
    end

    local choices, fallback = {}, nil
    for _, server in ipairs(servers) do
        if type(server) == "table" and type(server.id) == "string" and server.id ~= ""
            and server.id ~= game.JobId and type(server.playing) == "number"
            and type(server.maxPlayers) == "number" and server.playing >= 0 and server.playing < server.maxPlayers then
            if server.id == previous then
                fallback = previous
            else
                table.insert(choices, server.id)
            end
        end
    end
    if #choices > 0 then return choices[math.random(#choices)] end
    if fallback then return fallback end
    return nil, "No other plaza has a free slot right now."
end

function Plaza.join(job)
    if not job or job == game.JobId then return false, "Choose a different plaza." end
    local ok, err = pcall(function()
        local player = game:GetService("Players").LocalPlayer
        game:GetService("TeleportService"):TeleportToPlaceInstance(game.PlaceId, job, player)
    end)
    if not ok then return false, tostring(err) end
    return true
end

return Plaza
