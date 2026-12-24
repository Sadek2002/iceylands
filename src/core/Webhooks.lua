local Http = game:GetService("HttpService")
local Runtime = _G.IceylandsLoader
local Constants = Runtime.LoadModule("src/shared/Constants.lua")

local Webhooks = {}
Webhooks.__index = Webhooks
Webhooks.Types = { "Item found", "Purchases", "Warnings" }

local function validate(routes)
    if type(routes) ~= "table" then return nil end
    local result = {}
    for _, key in ipairs(Webhooks.Types) do
        local url = routes[key]
        if url ~= nil then
            if type(url) ~= "string" or #url > 300
                or not url:match("^https://discord%.com/api/webhooks/%d+/[%w_%-]+$") then
                return nil, "Check the Discord webhook URL for " .. key .. "."
            end
            result[key] = url
        end
    end
    return result
end

-- Keep private destinations out of presets, exports and travel state.
function Webhooks.new(userId, transport)
    local self = setmetatable({
        Routes = {}, Status = {}, Queue = {}, Recent = {},
        Send = transport or request,
    }, Webhooks)
    if userId and typeof(isfile) == "function" and typeof(readfile) == "function"
        and typeof(writefile) == "function" and typeof(isfolder) == "function" and typeof(makefolder) == "function" then
        self.Path = Constants.Folder .. "/webhooks-" .. tostring(userId) .. ".json"
        local ok, routes = pcall(function()
            if not isfile(self.Path) then return {} end
            local text = readfile(self.Path)
            if #text > 2048 then return nil end
            return validate(Http:JSONDecode(text))
        end)
        if ok and routes then
            self.Routes = routes
            self.Remember = next(routes) ~= nil
        else
            self.Warning = "Webhook settings could not be read. Delivery is off."
        end
    end
    return self
end

function Webhooks:Save(routes, remember)
    local clean, err = validate(routes)
    if not clean then return false, err or "Invalid routes" end
    if next(clean) and typeof(self.Send) ~= "function" then
        return false, "HTTP delivery is unavailable in this client."
    end
    if remember and not self.Path then return false, "Local storage unavailable." end
    if self.Path and (remember or self.Remember or self.Warning) then
        local ok = pcall(function()
            if not isfolder(Constants.Folder) then makefolder(Constants.Folder) end
            local text = Http:JSONEncode(remember and clean or {})
            writefile(self.Path, text)
            assert(readfile(self.Path) == text)
        end)
        if not ok then return false, "Could not save webhook settings. Check local storage." end
    end
    self.Remember = remember and next(clean) ~= nil
    self.Routes, self.Warning = clean, nil
    self.Queue, self.Status, self.Recent = {}, {}, {}
    return true, next(clean) and "Webhook settings saved" or "Webhooks disabled"
end

-- A single bounded worker keeps slow requests off the UI thread.
function Webhooks:Emit(key, message)
    local url = self.Routes[key]
    if not url or self.Stopped then return end
    local now = os.clock()
    local last = self.Recent[key]
    if key ~= "Purchases" and last and last.message == message and now - last.time < 20 then return end
    self.Recent[key] = { message = message, time = now }
    if #self.Queue >= 24 then
        self.Status[key] = "Queue full. Update skipped."
        return
    end
    table.insert(self.Queue, { key = key, text = message })
    if self.Busy then return end
    self.Busy = true
    task.spawn(function()
        while not self.Stopped and #self.Queue > 0 do
            local event = table.remove(self.Queue, 1)
            local routes = self.Routes
            local ok, response = pcall(function()
                return self.Send({
                    Url = routes[event.key], Method = "POST",
                    Headers = { ["Content-Type"] = "application/json" },
                    Body = Http:JSONEncode({
                        content = "**Iceylands | " .. event.key .. "**\n" .. event.text,
                        allowed_mentions = { parse = {} },
                    }),
                })
            end)
            if self.Routes == routes then
                local code = ok and type(response) == "table" and tonumber(response.StatusCode)
                self.Status[event.key] = if code and code >= 200 and code < 300 then "Delivered"
                    elseif code == 429 then "Rate limited" else "Delivery failed"
            end
            task.wait(0.6)
        end
        self.Busy = false
    end)
end

function Webhooks:Stop()
    self.Stopped = true
    self.Queue, self.Routes = {}, {}
end

return Webhooks
