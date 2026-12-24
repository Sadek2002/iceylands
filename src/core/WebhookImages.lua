local Http = game:GetService("HttpService")
local Images = {}
local cache, count = {}, 0

local function assetId(value)
    if type(value) == "number" and value > 0 and value % 1 == 0 then
        return string.format("%.0f", value)
    end
    if type(value) ~= "string" or #value > 512 then return nil end
    return value:match("^rbxassetid://(%d+)$") or value:match("^(%d+)$")
        or value:match("^https?://www%.roblox%.com/asset/?%?id=(%d+)")
        or value:match("^rbxthumb://type=Asset&id=(%d+)")
end

local function cdn(value)
    return type(value) == "string" and #value <= 512
        and value:match("^https://[%w%-]+%.rbxcdn%.com/[%w%-%._/]+$") or nil
end

-- Send only public numeric asset IDs to Roblox. Never fetch a URL supplied by an item.
local function fetch(send, ids)
    local response = send({
        Method = "GET",
        Url = "https://thumbnails.roblox.com/v1/assets?assetIds=" .. table.concat(ids, ",")
            .. "&size=420x420&format=Png&isCircular=false",
    })
    if tonumber(response.StatusCode) ~= 200 then return end
    local result = {}
    for _, row in ipairs(Http:JSONDecode(response.Body).data) do
        if row.state == "Completed" then
            local id = assetId(row.targetId)
            if id then result[id] = cdn(row.imageUrl) end
        end
    end
    return result
end

function Images.resolve(send, items)
    local ids, requested, urls = {}, {}, {}
    local now = os.clock()
    for i, item in ipairs(items) do
        local id = assetId(item.icon)
        if id and #id <= 20 then
            local entry = cache[id]
            if entry and entry.expires > now then
                urls[i] = entry.url
            elseif not requested[id] then
                requested[id] = true
                table.insert(ids, id)
            end
        else
            urls[i] = cdn(item.icon)
        end
    end
    if #ids > 0 then
        local ok, results = pcall(fetch, send, ids)
        if count + #ids > 256 then cache, count = {}, 0 end
        for _, id in ipairs(ids) do
            local url = ok and results and results[id] or nil
            if not cache[id] then count += 1 end
            cache[id] = { url = url, expires = now + (url and 3600 or 10) }
        end
        for i, item in ipairs(items) do
            local id = assetId(item.icon)
            if requested[id] then urls[i] = cache[id].url end
        end
    end
    return urls
end

return Images
