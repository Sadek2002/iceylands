local Http = game:GetService("HttpService")
local Runtime = _G.IceylandsLoader
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local Cards = Runtime.LoadModule("src/core/DiscordCards.lua")
local Reports = Runtime.LoadModule("src/core/HourlyReports.lua")
local Images = Runtime.LoadModule("src/core/WebhookImages.lua")
local Prices = Runtime.LoadModule("src/shared/Prices.lua")
local Rap = Runtime.LoadModule("src/core/Rap.lua")
local Wallet = Runtime.LoadModule("src/core/Wallet.lua")

local Webhooks = {}
Webhooks.__index = Webhooks
local SUMMARY = "Hourly summary"
local SALE = "Auto sell"
Webhooks.Types = { "Item found", "Purchases", SALE, SUMMARY, "Warnings" }

local function includeAccount(key)
    return key == "Purchases" or key == SALE or key == SUMMARY
end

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

local function schedule(self, retry)
    local reports = self.Reports
    if not reports or self.Stopped then return end
    local delay = math.max(retry and 30 or 1, reports:due() - os.time())
    self.Timer = task.delay(delay, function()
        if self.Stopped or reports ~= self.Reports then return end
        self.Timer = nil
        local hour = reports.data.nextHour
        if os.time() >= reports:due() and not self.PendingReport and not reports.queue then
            local ok, report = pcall(reports.summary, reports, hour)
            if ok and reports == self.Reports and not self.Stopped then
                self.PendingReport = hour
                if not self:Emit(SUMMARY, tostring(hour), nil, { report = report }) then self.PendingReport = nil end
            else
                self.Status[SUMMARY] = "Could not read report history."
            end
        end
        if reports == self.Reports then schedule(self, true) end
    end)
end

local function configureReports(self)
    if self.Timer then task.cancel(self.Timer) end
    self.Timer, self.Reports, self.PendingReport = nil, nil, nil
    local url = self.Routes[SUMMARY]
    if not url then return end
    local ok, reports = pcall(Reports.new, self.Remember and self.ReportPath or nil, url, os.time())
    if not ok then
        self.Status[SUMMARY] = "Report history unavailable. Check storage."
        return
    end
    self.Reports = reports
    schedule(self)
end

-- Keep private destinations out of presets, exports and travel state.
function Webhooks.new(userId, transport, username)
    local self = setmetatable({
        URLs = {}, Routes = {}, Status = {}, Queue = {}, Recent = {}, Revision = {},
        Send = transport or request,
        Username = username, ShowUsername = false,
    }, Webhooks)
    if userId and typeof(isfile) == "function" and typeof(readfile) == "function"
        and typeof(writefile) == "function" and typeof(isfolder) == "function" and typeof(makefolder) == "function" then
        self.Path = Constants.Folder .. "/webhooks-" .. tostring(userId) .. ".json"
        self.ReportPath = Constants.Folder .. "/report-" .. tostring(userId) .. ".json"
        local ok, routes = pcall(function()
            if not isfile(self.Path) then self.Remember = true return {} end
            local text = readfile(self.Path)
            if #text > 2048 then return nil end
            local data = Http:JSONDecode(text)
            self.ShowUsername = data.ShowUsername == "Hidden" and "Hidden" or data.ShowUsername == true
            self.Remember = data.Remember == true
            self.URLs = assert(validate(data.Disabled or {}))
            return validate(data)
        end)
        if ok and routes then
            self.Routes = routes
            for key, url in pairs(routes) do self.URLs[key] = url end
            self.Remember = self.Remember or next(self.URLs) ~= nil or self.ShowUsername ~= false
        else
            self.URLs, self.Remember, self.ShowUsername = {}, false, false
            self.Warning = "Webhook settings could not be read. Delivery is off."
        end
    end
    configureReports(self)
    return self
end

function Webhooks:Save(routes, remember, showUsername, urls)
    if showUsername == nil then showUsername = self.ShowUsername end
    showUsername = showUsername == "Hidden" and "Hidden" or showUsername == true
    local clean, err = validate(routes)
    if not clean then return false, err or "Invalid routes" end
    local links, reason = validate(urls or self.URLs)
    if not links then return false, reason or "Invalid URLs" end
    for key, url in pairs(clean) do links[key] = url end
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
            local stored = remember and table.clone(clean) or {}
            if remember then
                stored.Remember, stored.ShowUsername = true, showUsername
                local disabled = table.clone(links)
                for key in pairs(clean) do disabled[key] = nil end
                if next(disabled) then stored.Disabled = disabled end
            end
            local text = Http:JSONEncode(stored)
            writefile(self.Path, text)
            assert(readfile(self.Path) == text)
        end)
        if not ok then return false, "Could not save webhook settings. Check local storage." end
    end
    local reset = self.Routes[SUMMARY] ~= clean[SUMMARY] or self.Remember ~= (remember == true)
    self.URLs, self.Remember = links, remember == true
    -- An edit only invalidates events for the route that changed.
    for _, key in ipairs(self.Types) do
        local private = includeAccount(key)
        if clean[key] ~= self.Routes[key] or (private and showUsername ~= self.ShowUsername)
            or (key == SUMMARY and reset) then
            self.Revision[key] = (self.Revision[key] or 0) + 1
            self.Status[key], self.Recent[key] = nil, nil
            if key == "Item found" then self.FindHistory = nil end
            for i = #self.Queue, 1, -1 do
                if self.Queue[i].key == key then table.remove(self.Queue, i) end
            end
        end
    end
    self.Routes, self.Warning, self.ShowUsername = clean, nil, showUsername
    if self.Status[SUMMARY] == nil then self.PendingReport = nil end
    if reset then configureReports(self) end
    return true, next(clean) and "Webhook settings saved" or "Webhooks disabled"
end

-- Snapshot only the display and pricing inputs. Live reads run in the delivery worker,
-- without retaining the booth, listing or seller in the queue.
function Webhooks.item(text, icon, offer)
    local item = { text = text, icon = icon }
    if not offer or not Wallet.cost(offer.diamondCost, offer.amount) then return item end
    item.unit, item.quantity = offer.diamondCost, offer.amount
    item.stockKey = Reports.stockKey(offer)
    item.name = offer.name or offer.id
    if offer.className == "Pet" and offer.finish ~= "Normal" then item.finish = offer.finish end
    item.override = offer.rapOverride
    if not item.override then
        item.readRap = Rap.reader({ class = offer.className, name = offer.id, finish = offer.finish })
    end
    return item
end

local function resolveRap(item)
    local rap = item.override or item.rap
    if item.readRap then
        local success, value = pcall(item.readRap)
        if success then rap = value end
        item.readRap = nil
    end
    item.rap = Wallet.cost(rap, item.quantity) and rap or nil
end

local function payload(send, event)
    local urls
    if event.items then
        local ok, resolved = pcall(Images.resolve, send, event.items)
        if ok then urls = resolved end
        for _, item in ipairs(event.items) do
            resolveRap(item)
        end
    end
    return Http:JSONEncode(Cards.render(event, urls))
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
    if event.report and not event.test then
        local ok, claimed = pcall(self.Reports.claim, self.Reports, event.report.hour)
        if not ok or not claimed then
            self.Status[key] = "Report skipped. Check local history."
            return
        end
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

-- Preserve purchase/sale order even if resolving a purchase's RAP yields.
-- This runs independently of the receipt routes and Discord delivery queue.
local function account(self, key, items)
    local reports = self.Reports
    if not reports or self.Stopped or (key ~= "Purchases" and key ~= SALE) then return end
    local at, queue = os.time(), reports.queue or {}
    for _, item in ipairs(items) do
        if Wallet.cost(item.unit, item.quantity) then
            table.insert(queue, { at = at, item = item, sale = key == SALE })
        end
    end
    if reports.queue or #queue == 0 then return end
    reports.queue = queue
    task.spawn(function()
        while #queue > 0 and not self.Stopped and self.Reports == reports do
            local trade = table.remove(queue, 1)
            if not trade.sale then resolveRap(trade.item) end
            if self.Stopped or self.Reports ~= reports then break end
            local record = trade.sale and reports.recordSale or reports.record
            if not pcall(record, reports, trade.at, trade.item) then
                self.Status[SUMMARY] = "Could not save report history."
            end
        end
        reports.queue = nil
    end)
end

-- A bounded queue keeps HTTP off the UI thread.
function Webhooks:Emit(key, message, items, options)
    if items and not (options and options.test) then account(self, key, items) end
    if not self.Routes[key] or self.Stopped then return false end
    if typeof(self.Send) ~= "function" then
        self.Status[key] = "HTTP unavailable"
        return false
    end
    local test = options and options.test
    local now = os.clock()
    local last = self.Recent[key]
    local throttle = not test and not includeAccount(key) and not (key == "Item found" and items)
    if throttle and last and last.message == message and now - last.time < 20 then
        return false
    end
    if #self.Queue >= 24 then
        self.Status[key] = "Queue full. Update skipped."
        return false
    end
    if throttle then self.Recent[key] = { message = message, time = now } end
    self.Status[key] = "Queued"
    -- Freeze the wallet at event time, even if image resolution or a retry delays delivery.
    local balance = Wallet.read()
    local ceiling = options and options.ceiling
    local projected = Wallet.valid(ceiling) and (not balance or balance > ceiling)
    table.insert(self.Queue, {
        key = key, text = message, items = items, test = test,
        hiddenAccount = self.ShowUsername == "Hidden",
        account = self.ShowUsername and includeAccount(key) and self.Username or nil,
        report = options and options.report,
        balance = projected and ceiling or balance, projected = projected,
        timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
    })
    if not self.Busy then
        self.Busy = true
        task.spawn(function()
            while not self.Stopped and #self.Queue > 0 do
                local event = table.remove(self.Queue, 1)
                deliver(self, event)
                if event.report and not event.test and self.PendingReport == event.report.hour then
                    self.PendingReport = nil
                end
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

function Webhooks:Sale(offer, catalog)
    if self.Stopped or not (self.Routes[SALE] or self.Reports) then return end
    local entry = catalog and catalog.entry and catalog.entry(offer.id, offer.className)
    local icon = entry and entry.icon
    if entry and entry.goldenIcon and offer.finish and offer.finish:find("Golden", 1, true) then
        icon = entry.goldenIcon
    end
    local item = Webhooks.item("Sold", icon, offer)
    if not item.unit then return end
    item.name = entry and entry.name or item.name
    item.manual = offer.manual
    return self:Emit(SALE, "Sold", { item })
end

function Webhooks.sample(key, catalog)
    if key == SUMMARY then
        local hour = math.floor(os.time() / 3600) * 3600 - 3600
        return "3 purchases  •  2 sales  •  +16M realized", nil, {
            hour = hour, purchases = 3, units = 3, spent = 269900000, priced = 269900000,
            rap = 288190000, missing = 0, best = 16000000, item = "Exclusive Glitter Egg",
            sales = 2, sold = 2, revenue = 156000000, matched = 2, cost = 140000000,
            matchedRevenue = 156000000, realized = 16000000, saleRank = 1, saleCount = 3,
            peakHour = hour, peak = 18290000, rank = 1, count = 3,
        }
    end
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
    if key == SALE then text = "Sold " .. text end
    if key == "Purchases" then text = "Bought " .. text end
    local item = { text = text, name = name, icon = icon, unit = unit, quantity = quantity, rap = sampleRap }
    if key == SALE then return text, { item } end
    return Cards.sample(item), { item }
end

function Webhooks:Test(key, catalog)
    local status = self.Status[key] or ""
    if status == "Queued" or status == "Sending..." or status:match("^Retrying") then return false end
    local message, items, report = Webhooks.sample(key, catalog)
    return self:Emit(key, message, items, { test = true, report = report })
end

function Webhooks:Stop()
    self.Stopped = true
    if self.Timer then task.cancel(self.Timer) end
    self.Timer, self.Reports = nil, nil
    self.FindHistory = nil
    self.Queue, self.Routes, self.URLs, self.Status = {}, {}, {}, {}
end

return Webhooks
