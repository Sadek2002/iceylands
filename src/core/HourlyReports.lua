-- Hour buckets use UTC boundaries. Discord renders the time in the reader's timezone.
local Http = game:GetService("HttpService")
local Constants = _G.IceylandsLoader.LoadModule("src/shared/Constants.lua")
local Reports = {}
Reports.__index = Reports
local HOUR = 3600
local WEEK = HOUR * 168

local function floorHour(at)
    return at - at % HOUR
end

local function empty()
    return { purchases = 0, units = 0, spent = 0, priced = 0, rap = 0, missing = 0 }
end

local function load(path)
    if not isfile(path) then return nil end
    local text = readfile(path)
    assert(#text < 256 * 1024)
    local data = Http:JSONDecode(text)
    assert(type(data) == "table" and type(data.hours) == "table" and type(data.nextHour) == "number")
    return data
end

local function store(self)
    if not self.path then return end
    local text = Http:JSONEncode(self.data)
    writefile(self.path, text)
    assert(readfile(self.path) == text)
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
    local self = setmetatable({ data = data, path = path }, Reports)
    self:prune(hour)
    if changed then store(self) end
    return self
end

function Reports:prune(hour)
    for key in pairs(self.data.hours) do
        if not tonumber(key) or tonumber(key) < hour - WEEK then self.data.hours[key] = nil end
    end
end

function Reports:record(at, item)
    local key = tostring(floorHour(at))
    local row = self.data.hours[key] or empty()
    local cost = item.unit * item.quantity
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

local function profit(row)
    if row and row.priced > 0 then return row.rap - row.priced end
end

-- Compare only accounts with priced purchases in this hour. Each message
-- reports its own position without sending another account's identity.
function Reports:rank(hour, delta)
    if not self.path or not delta or typeof(listfiles) ~= "function" then return end
    local rank, count = 1, 1
    for _, path in ipairs(listfiles(Constants.Folder)) do
        local file = path:match("[^/\\]+$")
        if file and file:match("^report%-%d+%.json$") then
            local peer = Constants.Folder .. "/" .. file
            if peer ~= self.path then
                local ok, other = pcall(load, peer)
                if ok and other and other.group == self.data.group then
                    local score = profit(other.hours[tostring(hour)])
                    if score then
                        count += 1
                        if score > delta then rank += 1 end
                    end
                end
            end
        end
    end
    if count > 1 then return rank, count end
end

function Reports:summary(hour)
    local row = table.clone(self.data.hours[tostring(hour)] or empty())
    row.hour = hour
    local slots = {}
    for key, entry in pairs(self.data.hours) do
        local at, delta = tonumber(key), profit(entry)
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
    local ok, rank, count = pcall(self.rank, self, hour, profit(row))
    if ok then row.rank, row.count = rank, count end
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
            self.data = saved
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
