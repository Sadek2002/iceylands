-- Iceylands remote loader
-- Private repo development URL:
-- loadstring(game:HttpGet("https://raw.githubusercontent.com/Sadek2002/iceylands/refs/heads/main/loader.lua"))()

local OWNER = "Sadek2002"
local REPO = "iceylands"
local BRANCH = "main"

local baseUrl = ("https://raw.githubusercontent.com/%s/%s/refs/heads/%s/"):format(OWNER, REPO, BRANCH)
local cacheBust = tostring(os.time())
local cache = {}

local function fetch(path)
    local separator = string.find(path, "?", 1, true) and "&" or "?"

    local ok, result = pcall(function()
        return game:HttpGet(baseUrl .. path .. separator .. "v=" .. cacheBust)
    end)

    if not ok or type(result) ~= "string" or result == "" then
        error(("Iceylands failed to fetch %s"):format(path), 2)
    end

    return result
end

local Runtime = {
    BaseUrl = baseUrl,
    LoadModule = function(path)
        if cache[path] then
            return cache[path]
        end

        local source = fetch(path)
        local chunk = assert(loadstring(source, "Iceylands/" .. path))
        local module = chunk()
        cache[path] = module
        return module
    end,
}

_G.IceylandsLoader = Runtime

-- Executors wipe _G and the injected UI on teleport, so queue this loader to
-- run again in the fresh client. Terminal-targeted hops (TeleportToPlaceInstance)
-- stay inside the same place, which is exactly what queue_on_teleport covers;
-- the re-injected loader queues again, so chained hops keep the sniper alive.
if typeof(queue_on_teleport) == "function" then
    local ok, err = pcall(function()
        queue_on_teleport(('loadstring(game:HttpGet("%sloader.lua"))()'):format(baseUrl))
    end)
    if not ok then
        warn("Iceylands: could not queue teleport re-injection: " .. tostring(err))
    end
end

local Main = Runtime.LoadModule("src/main.lua")
Main.Start()
