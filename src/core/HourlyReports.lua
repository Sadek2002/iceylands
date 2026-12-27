-- Hour buckets use UTC boundaries. Discord renders the time in the reader's timezone.
local Http = game:GetService("HttpService")
local Constants = _G.IceylandsLoader.LoadModule("src/shared/Constants.lua")
local Reports = {}
Reports.__index = Reports
local HOUR = 3600
local WEEK = HOUR * 168
local MAX_LOTS = 8192
local MAX_BYTES = 3 * 1024 * 1024

local function floorHour(at)
    return at - at % HOUR
end

local function empty()
    return { purchases = 0, units = 0, spent = 0, priced = 0, rap = 0, missing = 0 }
end

local function load(path)
    if not isfile(path) then return nil end
    local text = readfile(path)
    assert(#text < MAX_BYTES)
    local data = Http:JSONDecode(text)
    assert(type(data) == "table" and type(data.hours) == "table" and type(data.nextHour) == "number")
    return data
end

local function store(self)
    if not self.path then return end
    local text = Http:JSONEncode(self.data)
    assert(#text < MAX_BYTES)
    writefile(self.path, text)
    assert(readfile(self.path) == text)
end

local function countLots(data)
    data.stock = data.stock or {}
    local count = 0
    for _, lots in pairs(data.stock) do count += #lots end
    return count
end

function Reports.new(path, url, now)
    -- Only the public endpoint number and thread are needed to group peers.
    local group = url:match("/webhooks/(%d+)/") .. "-" .. (url:match("thread_id=(%d+)") or "0")
    local hour = floorHour(now)
    local data = path and load(path)
    local changed = not data or data.group ~= group
    if changed then
        data = { group = group, hours = {}, nextHour = hour }
    end
    -- Do not replay a backlog of inactive hours after a long absence.
    if data.nextHour < hour - HOUR then
        data.nextHour = data.hours[tostring(hour - HOUR)] and hour - HOUR or hour
        changed = true
    end
    -- Old report files contain only hourly totals. Never infer costs from RAP.
    local self = setmetatable({ data = data, path = path, lotCount = countLots(data) }, Reports)
    self:prune(hour)
    if changed then store(self) end
    return self
end

function Reports:prune(hour)
    for key in pairs(self.data.hours) do
        if not tonumber(key) or tonumber(key) < hour - WEEK then self.data.hours[key] = nil end
    end
end

-- Stable catalog identity, independent of booth IDs, stack IDs and display names.
function Reports.stockKey(offer)
    local class, id = offer.className, offer.id
    if type(class) ~= "string" or class == "" or type(id) ~= "string" or id == "" then return end
    if class == "Pet" and not offer.finish then return end
    local key = Http:JSONEncode({ class, id, offer.tier or 0, offer.finish or "Normal" })
    if #key <= 128 then return key end
end

-- Each lot stores {unit cost, remaining units}. Identical adjacent prices
-- share one lot. Never discard an older lot to make room for a newer price.
local function addStock(self, item)
    local key = item.stockKey
    if not key then return end
    local lots = self.data.stock[key] or {}
    local last = lots[#lots]
    if last and last[1] == item.unit then
        last[2] += item.quantity
    elseif self.lotCount < MAX_LOTS then
        table.insert(lots, { item.unit, item.quantity })
        self.data.stock[key] = lots
        self.lotCount += 1
    end
end

local function takeStock(self, item)
    local lots = self.data.stock[item.stockKey]
    local remaining, cost = item.quantity, 0
    if lots then
        local used = 0
        for _, lot in ipairs(lots) do
            local units = math.min(lot[2], remaining)
            remaining -= units
            cost += units * lot[1]
            lot[2] -= units
            if lot[2] == 0 then used += 1 end
            if remaining == 0 then break end
        end
        if used == #lots then
            self.data.stock[item.stockKey] = nil
        elseif used > 0 then
            local size = #lots
            table.move(lots, used + 1, size, 1)
            for i = size - used + 1, size do lots[i] = nil end
        end
        self.lotCount -= used
    end
    return item.quantity - remaining, cost
end

function Reports:recordSale(at, item)
    local key = tostring(floorHour(at))
    local row = self.data.hours[key] or empty()
    local matched, cost = takeStock(self, item)
    row.sales = (row.sales or 0) + 1
    row.sold = (row.sold or 0) + item.quantity
    row.revenue = (row.revenue or 0) + item.unit * item.quantity
    row.matched = (row.matched or 0) + matched
    row.cost = (row.cost or 0) + cost
    row.matchedRevenue = (row.matchedRevenue or 0) + item.unit * matched
    self.data.hours[key] = row
    store(self)
end

function Reports:record(at, item)
    local key = tostring(floorHour(at))
    local row = self.data.hours[key] or empty()
    local cost = item.unit * item.quantity
    addStock(self, item)
    row.purchases += 1
    row.units += item.quantity
    row.spent += cost
    if item.rap then
        local value = item.rap * item.quantity
        row.priced += cost
        row.rap += value
        if not row.best or value - cost > row.best then
            row.best = value - cost
            row.item = (item.finish and item.finish .. " " or "") .. (item.name or "Item")
        end
    else
        row.missing += 1
    end
    self.data.hours[key] = row
    store(self)
end

local function estimate(row)
    if row and row.priced > 0 then return row.rap - row.priced end
end

local function realized(row)
    if row and (row.matched or 0) > 0 then return row.matchedRevenue - row.cost end
end

-- Read each peer once. The two rankings never mix RAP estimates with sales.
function Reports:rank(hour, row)
    local delta, gross = estimate(row), realized(row)
    if not self.path or not (delta or gross) or typeof(listfiles) ~= "function" then return end
    local rank, count, saleRank, saleCount = 1, 1, 1, 1
    for _, path in ipairs(listfiles(Constants.Folder)) do
        local file = path:match("[^/\\]+$")
        if file and file:match("^report%-%d+%.json$") then
            local peer = Constants.Folder .. "/" .. file
            if peer ~= self.path then
                local ok, other = pcall(load, peer)
                if ok and other and other.group == self.data.group then
                    local peerRow = other.hours[tostring(hour)]
                    local score, actual = estimate(peerRow), realized(peerRow)
                    if actual and gross then
                        saleCount += 1
                        if actual > gross then saleRank += 1 end
                    end
                    if score and delta then
                        count += 1
                        if score > delta then rank += 1 end
                    end
                end
            end
        end
    end
    if count > 1 then row.rank, row.count = rank, count end
    if saleCount > 1 then row.saleRank, row.saleCount = saleRank, saleCount end
end

function Reports:summary(hour)
    local row = table.clone(self.data.hours[tostring(hour)] or empty())
    row.hour = hour
    local slots = {}
    for key, entry in pairs(self.data.hours) do
        local at, delta = tonumber(key), estimate(entry)
        if delta and at <= hour and at > hour - WEEK then
            local slot = at % 86400
            slots[slot] = (slots[slot] or 0) + delta
        end
    end
    for slot, total in pairs(slots) do
        local at = hour - (hour - slot) % 86400
        if not row.peak or total > row.peak or (total == row.peak and at > row.peakHour) then
            row.peak, row.peakHour = total, at
        end
    end
    row.sales, row.sold, row.revenue = row.sales or 0, row.sold or 0, row.revenue or 0
    row.matched, row.cost = row.matched or 0, row.cost or 0
    row.matchedRevenue = row.matchedRevenue or 0
    row.realized = realized(row)
    pcall(self.rank, self, hour, row)
    return row
end

function Reports:due()
    return self.data.nextHour + HOUR + 5
end

-- Mark the hour immediately before sending. A lost Discord response or
-- server change must not cause another copy of the same report.
function Reports:claim(hour)
    if self.path then
        local saved = load(self.path)
        if not saved or saved.group ~= self.data.group then return false end
        if saved.nextHour > hour then
            self.data, self.lotCount = saved, countLots(saved)
            return false
        end
    end
    if hour < self.data.nextHour then return false end
    self.data.nextHour = hour + HOUR
    self:prune(self.data.nextHour)
    store(self)
    return true
end

return Reports
