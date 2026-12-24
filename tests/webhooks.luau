-- Fake transport and storage. No network calls.
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local luau = require("@lune/luau")
local constants = require("../src/shared/Constants")
local files, sent, threads = {}, {}, {}
local http = {
    JSONDecode = function(_, text) return serde.decode("json", text) end,
    JSONEncode = function(_, value) return serde.encode("json", value) end,
}
local images = luau.load(fs.readFile("src/core/WebhookImages.lua"), { environment = {
    game = { GetService = function() return http end },
} })()
local hooks = luau.load(fs.readFile("src/core/Webhooks.lua"), { environment = {
    game = { GetService = function(_, name) assert(name == "HttpService") return http end },
    _G = { IceylandsLoader = { LoadModule = function(path) return path == "src/core/WebhookImages.lua" and images or constants end } },
    task = {
        spawn = function(fn) table.insert(threads, fn) end,
        wait = function() end,
    },
    isfile = function(path) return files[path] ~= nil end,
    isfolder = function() return true end,
    makefolder = function() error("Unexpected folder") end,
    readfile = function(path) return files[path] end,
    writefile = function(path, data) files[path] = data end,
} })()
local function send(request)
    assert(request.Method == "POST")
    table.insert(sent, request)
    return { StatusCode = 200, Body = [[{"id":"1234"}]] }
end
local instance = hooks.new(1, send)
instance:Emit("Warnings", "test")
assert(#threads == 0)
local prefix = "https://discord.com/api/webhooks/123/"
local routes = { ["Item found"] = prefix .. "a", Purchases = prefix .. "b", Warnings = prefix .. "c" }
assert(not instance:Save({ Warnings = "https://example.com/abc" }))
assert(not instance:Save({ Purchases = prefix .. "token?other=1" }))
assert(instance:Save(routes, true))
local store = files[instance.Path]
assert(store and not files[constants.ConfigFile])
assert(hooks.new(1, send).Routes.Purchases == routes.Purchases)
assert(next(hooks.new(2, send).Routes) == nil)
instance:Emit("Item found", "Egg x4")
instance:Emit("Item found", "Egg x4")
instance:Emit("Warnings", "Hop")
instance:Emit("Purchases", "Bought")
instance:Emit("Purchases", "Bought")
assert(#threads == 1 and #sent == 0)
table.remove(threads, 1)()
assert(#sent == 4 and sent[1].Url == routes["Item found"] .. "?wait=true" and sent[2].Url == routes.Warnings .. "?wait=true")
assert(sent[3].Url == routes.Purchases .. "?wait=true" and sent[4].Url == sent[3].Url)
local data = http:JSONDecode(sent[1].Body)
assert(data.content:find("Egg x4") and not data.content:find("https") and data.allowed_mentions)
assert(instance.Status.Purchases == "Delivered")
instance.Send = function() error("Network failure " .. routes.Purchases) end
instance:Emit("Purchases", "Bought")
table.remove(threads, 1)()
assert(instance.Status.Purchases == "Delivery failed")
instance:Emit("Purchases", "Bought")
assert(instance:Save({}, false))
table.remove(threads, 1)()
assert(next(hooks.new(1, send).Routes) == nil)
assert(instance:Save(routes, false))
instance:Emit("Purchases", "Bought")
instance:Stop()
table.remove(threads, 1)()
assert(not next(instance.Status))
print("Webhook opt-in, independent routes, redaction, storage, throttling and cleanup passed")
-- Delivery identity comes from the seller and listing, not the visible message.
do
    local deliveries, rendered = {}, 0
    local finds = hooks.new(nil, function(req)
        assert(req.Method == "POST")
        table.insert(deliveries, http:JSONDecode(req.Body).content)
        return { StatusCode = 200, Body = [[{"id":"1234"}]] }
    end)
    local function row(seller, uid, price)
        return { offer = { sellerUserId = seller, uid = uid, amount = 8, diamondCost = price or 10 } }
    end
    local function describe(match)
        rendered += 1
        return ("Egg x%d / %d each"):format(match.offer.amount, match.offer.diamondCost)
    end
    local a, b = row(777, "first"), row(777, "second")
    assert(not finds:EmitFinds({a}, describe) and rendered == 0)
    assert(finds:Save(routes))
    assert(finds:EmitFinds({a, a}, describe) and rendered == 1)
    assert(finds:EmitFinds({a, b}, describe) and rendered == 2)
    assert(finds:EmitFinds({row(778, "first")}, describe), "different seller, identical message")
    table.remove(threads, 1)()
    assert(#deliveries == 3 and deliveries[1] == deliveries[2] and deliveries[2] == deliveries[3])
    assert(not deliveries[1]:find("777") and not deliveries[1]:find("first"))
    a.offer.amount = 7
    assert(not finds:EmitFinds({b, a}, describe) and rendered == 3 and #threads == 0)
    a.offer.diamondCost = 9
    assert(finds:EmitFinds({a, b}, describe) and rendered == 4)
    table.remove(threads, 1)()
    assert(deliveries[4]:find("Egg x7 / 9 each") and not deliveries[4]:find("10 each"))
    assert(finds:Save({ ["Item found"] = routes["Item found"] }))
    assert(not finds:EmitFinds({a}, describe), "unrelated route edits preserve history")
    assert(finds:Save({ ["Item found"] = prefix .. "new" }))
    assert(finds:EmitFinds({a}, describe))
    table.remove(threads, 1)()
    local batch = {}
    for i = 1, 8 do table.insert(batch, row(777, "batch" .. i)) end
    assert(finds:EmitFinds(batch, describe))
    table.remove(threads, 1)()
    assert(deliveries[6]:find("+3 more listings", 1, true))
    assert(not finds:EmitFinds({batch[8]}, describe), "remember listings included in the extra count")
    for i = 1, 24 do assert(finds:EmitFinds({row(777, "full" .. i)}, describe)) end
    assert(not finds:EmitFinds({b}, describe))
    table.remove(threads, 1)()
    assert(finds:EmitFinds({b}, describe), "a full queue must not record a listing as sent")
    table.remove(threads, 1)()
    finds:Stop()
    assert(not finds.FindHistory)
end
print("Stack alerts, identical offers, refreshed listings, route changes and queue limits passed")

-- Tests post to the same configured route and resolve the same public artwork as live events.
local lookups, posts = 0, {}
local imageUrl = "https://tr.rbxcdn.com/180DAY-test/420/420/Image/Png/noFilter"
local catalog = { entry = function(id, category)
    assert(id == "Exclusive Egg 75" and category == "Egg")
    return { name = "Glitter Egg", icon = "rbxassetid://478" }
end }
local demo = hooks.new(nil, function(req)
    if req.Method == "GET" then
        lookups += 1
        assert(req.Url:find("https://thumbnails.roblox.com/v1/assets?assetIds=478&", 1, true) == 1)
        assert(not req.Body and not req.Headers)
        return { StatusCode = 200, Body = http:JSONEncode({ data = {
            { state = "Completed", targetId = 478, imageUrl = imageUrl },
        } }) }
    end
    table.insert(posts, req)
    if #posts == 1 then return { StatusCode = 429, Body = [[{"retry_after":0.2}]] } end
    return { StatusCode = 200, Body = [[{"id":"1234"}]] }
end)
assert(not demo:Test("Item found", catalog))
assert(demo:Save(routes, false))
for _, key in ipairs(hooks.Types) do
    assert(demo:Test(key, catalog))
    assert(not demo:Test(key, catalog))
end
table.remove(threads, 1)()
assert(lookups == 1 and #posts == 4 and posts[1].Body == posts[2].Body)
for i, key in ipairs(hooks.Types) do
    local req = posts[i + 1]
    assert(req.Url == routes[key] .. "?wait=true")
    local body = http:JSONDecode(req.Body)
    assert(req.Body:find("[TEST]", 1, true) and demo.Status[key] == "Delivered")
    if key == "Warnings" then
        assert(body.content:find("Hopping") and not body.embeds)
    else
        local embed = body.embeds[1]
        assert(embed.thumbnail.url == imageUrl and embed.description:find("624M total"))
        if key == "Purchases" then assert(embed.description:find("Bought")) end
    end
end

local changed = hooks.new(nil, function(req)
    assert(req.Method == "POST")
    assert(req.Url == routes.Purchases .. "?thread_id=55&wait=true")
    local data = http:JSONDecode(req.Body)
    assert(data.content == "**Iceylands | Purchases**\nNo icon" and not data.embeds)
    return { StatusCode = 404 }
end)
assert(changed:Save(routes, false))
changed:Emit("Warnings", "Old")
local updated = { Purchases = routes.Purchases .. "?thread_id=55", Warnings = routes.Warnings }
assert(changed:Save(updated, false))
changed:Emit("Purchases", "No icon", { { text = "No icon", icon = "https://other.invalid/example" } })
assert(changed:Save({ Purchases = updated.Purchases }, false))
table.remove(threads, 1)()
assert(changed.Status.Purchases == "Invalid or deleted webhook" and not changed.Status.Warnings)

local failure = hooks.new(nil, function(req)
    if req.Method == "GET" then error("No thumbnail service") end
    assert(req.Body:find("Still useful") and not req.Body:find("thumbnail"))
    return { StatusCode = 204 }
end)
assert(failure:Save(routes, false))
failure:Emit("Item found", "Still useful", { { icon = "rbxassetid://12345", text = "Still useful" } })
table.remove(threads, 1)()
assert(failure.Status["Item found"] == "Accepted without confirmation")

local canceled
canceled = hooks.new(nil, function(req)
    assert(req.Method == "GET")
    assert(canceled:Save({}, false))
    return { StatusCode = 404 }
end)
assert(canceled:Save(routes, false))
canceled:Emit("Item found", "Canceled", { { icon = "rbxassetid://98765", text = "Canceled" } })
table.remove(threads, 1)()
assert(not next(canceled.Status))
print("Sample payloads, Discord confirmations, rate limits, image cache, fallback and cancellation passed")
