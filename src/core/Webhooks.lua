local Http = game:GetService("HttpService")
local Runtime = _G.IceylandsLoader
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local Images = Runtime.LoadModule("src/core/WebhookImages.lua")
local Prices = Runtime.LoadModule("src/shared/Prices.lua")
local Rap = Runtime.LoadModule("src/core/Rap.lua")
local Wallet = Runtime.LoadModule("src/core/Wallet.lua")

local Webhooks = {}
Webhooks.__index = Webhooks
Webhooks.Types = { "Item found", "Purchases", "Warnings" }

local function destination(value)
    if type(value) ~= "string" or #value > 300 then return nil end
    local url = value:match("^%s*(.-)%s*$")
    url = url:gsub("^https://discord%.com/api/v10/webhooks/", "https://discord.com/api/webhooks/")
    local path, query = url:match("^(https://discord%.com/api/webhooks/%d+/[%w_%-]+)/?(.*)$")
    if not path then return nil end
    if query == "" or query == "?wait=true" or query == "?wait=false" then return path end
    if query:match("^%?thread_id=%d+$") then return path .. query end
    return nil
end

local function validate(routes)
    if type(routes) ~= "table" then return nil end
    local result = {}
    for _, key in ipairs(Webhooks.Types) do
        local url = routes[key]
        if url ~= nil then
            url = destination(url)
            if not url then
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
        Routes = {}, Status = {}, Queue = {}, Recent = {}, Revision = {},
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
    if self.Stopped then return false, "Webhook delivery has stopped." end
    if typeof(self.Send) ~= "function" then
        for key, url in pairs(clean) do
            if self.Routes[key] ~= url then
                return false, "HTTP delivery is unavailable in this client."
            end
        end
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
    self.Remember = remember == true
    -- An edit only invalidates events for the route that changed.
    for _, key in ipairs(self.Types) do
        if clean[key] ~= self.Routes[key] then
            self.Revision[key] = (self.Revision[key] or 0) + 1
            self.Status[key], self.Recent[key] = nil, nil
            if key == "Item found" then self.FindHistory = nil end
            for i = #self.Queue, 1, -1 do
                if self.Queue[i].key == key then table.remove(self.Queue, i) end
            end
        end
    end
    self.Routes, self.Warning = clean, nil
    return true, next(clean) and "Webhook settings saved" or "Webhooks disabled"
end

-- Snapshot only the pricing inputs. Live reads run in the delivery worker,
-- without retaining the booth, listing or seller in the queue.
function Webhooks.item(text, icon, offer)
    local item = { text = text, icon = icon }
    if not offer or not Wallet.cost(offer.diamondCost, offer.amount) then return item end
    item.unit, item.quantity = offer.diamondCost, offer.amount
    item.override = offer.rapOverride
    if not item.override then
        item.readRap = Rap.reader({ class = offer.className, name = offer.id, finish = offer.finish })
    end
    return item
end

local function estimate(item)
    if not item.unit then return item.text end
    local rap = item.override or item.sampleRap
    if item.readRap then
        local ok, value = pcall(item.readRap)
        if ok then rap = value end
    end
    local value = Wallet.cost(rap, item.quantity)
    if not value then return item.text .. "\nRAP unavailable / P&L unavailable" end

    local paid = item.unit * item.quantity
    local delta = value - paid
    local reference = (item.override and "Custom RAP " or "RAP ") .. Prices.describe(rap, item.quantity, value)
    local line, color = "Break-even at RAP  /  0 gems (0.00%)", 0x96ADCA
    if delta ~= 0 then
        local profit = delta > 0
        local sign = profit and "+" or "-"
        local percent = math.abs(delta) / paid * 100
        local rate = if percent < 0.005 then "<0.01%" else ("%s%.2f%%"):format(sign, percent)
        line = ("Est. %s  /  %s%s gems (%s on cost)"):format(
            profit and "profit" or "loss", sign, Prices.amount(math.abs(delta)), rate)
        color = profit and 0x57E7B8 or 0xFF97A1
    end
    return item.text .. "\n" .. reference .. "\n" .. line, color
end

local function payload(send, event)
    local title = (event.test and "[TEST] " or "") .. "Iceylands | " .. event.key
    local body = { allowed_mentions = { parse = {} } }
    local items = event.items
    local urls
    if items then
        local ok, resolved = pcall(Images.resolve, send, items)
        if ok then urls = resolved end
    end
    local content = event.text
    if items and #items > 0 then
        local lines = {}
        if urls and next(urls) then body.embeds = {} end
        for i, item in ipairs(items) do
            local text, color = estimate(item)
            if item.extra then text ..= "\n" .. item.extra end
            if body.embeds then
                table.insert(body.embeds, {
                    title = i == 1 and title or nil,
                    description = text,
                    color = color or (event.key == "Purchases" and 0x57E7B8 or 0x74DFFF),
                    thumbnail = urls[i] and { url = urls[i] } or nil,
                })
            else
                table.insert(lines, text)
            end
        end
        if not body.embeds then content = table.concat(lines, "\n\n") end
    end
    if not body.embeds then body.content = "**" .. title .. "**\n" .. content end
    return Http:JSONEncode(body)
end

local function post(send, url, body)
    local join = url:find("?", 1, true) and "&" or "?"
    local response = send({
        Url = url .. join .. "wait=true",
        Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = body,
    })
    if type(response) ~= "table" then return "No HTTP response" end
    local code = tonumber(response.StatusCode)
    if code == 200 then
        local ok, data = pcall(Http.JSONDecode, Http, response.Body)
        if ok and type(data) == "table" and type(data.id) == "string" and data.id:match("^%d+$") then
            return "Delivered"
        end
        return "Message not confirmed"
    end
    if code == 204 then return "Accepted without confirmation" end
    if code == 429 then
        local headers = response.Headers or {}
        local ok, data = pcall(Http.JSONDecode, Http, response.Body)
        local seconds = tonumber(headers["Retry-After"] or headers["retry-after"])
        if not seconds and ok and type(data) == "table" then seconds = tonumber(data.retry_after) end
        if seconds and seconds > 0 and seconds <= 60 then return "Rate limited", seconds end
        return "Rate limited"
    end
    if code == 401 or code == 404 then return "Invalid or deleted webhook" end
    if code == 403 then return "Discord denied access" end
    return code and ("Delivery failed (HTTP %d)"):format(code) or "Delivery failed"
end

local function deliver(self, event)
    local key = event.key
    local revision, url = self.Revision[key], self.Routes[key]
    local function current()
        return not self.Stopped and self.Revision[key] == revision and self.Routes[key] == url
    end
    self.Status[key] = "Sending..."
    local encoded, body = pcall(payload, self.Send, event)
    if not current() then return end
    if not encoded then
        self.Status[key] = "Could not format message"
        return
    end
    for attempt = 1, 2 do
        if not current() then return end
        self.Status[key] = "Sending..."
        local ok, status, delay = pcall(post, self.Send, url, body)
        if not current() then return end
        -- Only retry explicit rate limits. A lost response might already have posted.
        if ok and delay and attempt == 1 then
            self.Status[key] = ("Retrying in %ds"):format(math.ceil(delay))
            task.wait(delay)
        else
            self.Status[key] = ok and status or "Delivery failed"
            return
        end
    end
end

-- A bounded queue keeps HTTP off the UI thread.
function Webhooks:Emit(key, message, items, test)
    if not self.Routes[key] or self.Stopped then return false end
    if typeof(self.Send) ~= "function" then
        self.Status[key] = "HTTP unavailable"
        return false
    end
    local now = os.clock()
    local last = self.Recent[key]
    local throttle = not test and key ~= "Purchases" and not (key == "Item found" and items)
    if throttle and last and last.message == message and now - last.time < 20 then
        return false
    end
    if #self.Queue >= 24 then
        self.Status[key] = "Queue full. Update skipped."
        return false
    end
    if throttle then self.Recent[key] = { message = message, time = now } end
    self.Status[key] = "Queued"
    table.insert(self.Queue, { key = key, text = message, items = items, test = test })
    if not self.Busy then
        self.Busy = true
        task.spawn(function()
            while not self.Stopped and #self.Queue > 0 do
                deliver(self, table.remove(self.Queue, 1))
                task.wait(0.6)
            end
            self.Busy = false
        end)
    end
    return true
end

-- Only keep local keys and prices. A temporary gap in booth data or a
-- settings refresh must not cause another Discord post for the same listing.
local FIND_LIMIT = 4096
function Webhooks:EmitFinds(matches, describe)
    if self.Stopped or not self.Routes["Item found"] then return false end
    local history = self.FindHistory or { prices = {}, keys = {}, cursor = 1 }
    local pending, items = {}, {}
    local count = 0
    for _, match in ipairs(matches) do
        local offer = match.offer
        local key = match.key or (tostring(offer.sellerUserId) .. "/" .. tostring(offer.uid))
        if not pending[key] and history.prices[key] ~= offer.diamondCost then
            pending[key] = offer.diamondCost
            count += 1
            if count <= 5 then
                local text, icon = describe(match)
                table.insert(items, Webhooks.item(text, icon, offer))
            end
        end
    end
    if count == 0 then return false end
    if count > 5 then items[5].extra = ("+%d more listings"):format(count - 5) end
    if not self:Emit("Item found", nil, items) then return false end
    self.FindHistory = history
    for key, price in pairs(pending) do
        if not history.prices[key] then
            local old = history.keys[history.cursor]
            if old then history.prices[old] = nil end
            history.keys[history.cursor] = key
            history.cursor = history.cursor % FIND_LIMIT + 1
        end
        history.prices[key] = price
    end
    return true
end

function Webhooks.sample(key, catalog)
    if key == "Warnings" then return "Hopping in 3s if no matches appear. Stop auto hop to stay." end
    local entry = catalog and catalog.entry and catalog.entry("Exclusive Egg 75", "Egg")
    local name, icon, unit, quantity, sampleRap
    if entry and entry.icon then
        name = entry.name or "Exclusive Glitter Egg"
        icon, unit, quantity, sampleRap = entry.icon, 156e6, 4, 170e6
    else
        -- A native tier icon is available even before the catalog finishes loading.
        name, icon = "Huge pet", "rbxassetid://17846631169"
        unit, quantity, sampleRap = 25e6, 1, 23e6
    end
    local text = ("%s x%d  /  %s"):format(name, quantity, Prices.describe(unit, quantity, unit * quantity))
    if key == "Purchases" then text = "Bought " .. text end
    local item = { text = text, icon = icon, unit = unit, quantity = quantity, sampleRap = sampleRap }
    return estimate(item), { item }
end

function Webhooks:Test(key, catalog)
    local status = self.Status[key] or ""
    if status == "Queued" or status == "Sending..." or status:match("^Retrying") then return false end
    local message, items = Webhooks.sample(key, catalog)
    return self:Emit(key, message, items, true)
end

function Webhooks:Stop()
    self.Stopped = true
    self.FindHistory = nil
    self.Queue, self.Routes, self.Status = {}, {}, {}
end

return Webhooks
