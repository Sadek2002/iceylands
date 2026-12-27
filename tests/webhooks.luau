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
local modules = {
    ["src/shared/Constants.lua"] = constants,
    ["src/shared/Prices.lua"] = require("../src/shared/Prices"),
    ["src/core/Wallet.lua"] = require("../src/core/Wallet"),
    ["src/core/Rap.lua"] = require("../src/core/Rap"),
    ["src/core/WebhookImages.lua"] = images,
    ["src/core/DiscordCards.lua"] = require("../src/core/DiscordCards"),
}
local delayed, now = {}, 1800000000
local env = {
    game = { GetService = function(_, name) assert(name == "HttpService") return http end },
    _G = { IceylandsLoader = { LoadModule = function(path) return assert(modules[path], path) end } },
    task = {
        spawn = function(fn) table.insert(threads, fn) end,
        wait = function() end,
        delay = function(seconds, fn)
            local timer = { due = now + seconds, run = fn }
            table.insert(delayed, timer)
            return timer
        end,
        cancel = function(timer) timer.cancelled = true end,
    },
    os = { time = function() return now end, date = os.date, clock = os.clock },
    listfiles = function()
        local names = {}
        for path in pairs(files) do table.insert(names, path) end
        return names
    end,
    isfile = function(path) return files[path] ~= nil end,
    isfolder = function() return true end,
    makefolder = function() error("Unexpected folder") end,
    readfile = function(path) return files[path] end,
    writefile = function(path, data) files[path] = data end,
}
modules["src/core/HourlyReports.lua"] = luau.load(fs.readFile("src/core/HourlyReports.lua"), { environment = env })()
local hooks = luau.load(fs.readFile("src/core/Webhooks.lua"), { environment = env })()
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
do
    local client = hooks.new(77, send, "Example_Buyer")
    assert(client.Remember)
    assert(client:Save({}, true, "Hidden", routes))
    client = hooks.new(77, send, "Example_Buyer")
    assert(client.ShowUsername == "Hidden" and client.URLs.Purchases == routes.Purchases)
    assert(not client.Routes.Purchases and not client:Save({}, true, nil, { Purchases = "bad" }))
    assert(client:Save({ Purchases = client.URLs.Purchases }, true))
    client:Emit("Purchases", "Bought")
    table.remove(threads, 1)()
    local receipt = http:JSONDecode(sent[1].Body).embeds[1]
    assert(not receipt.author.name:find("Example_Buyer") and receipt.description:find("||@Example_Buyer||", 1, true))
    table.clear(sent)
    assert(client:Save({}, false, false, {}))
    assert(not hooks.new(77, send).Remember and next(hooks.new(77, send).URLs) == nil)
end
do
    local client = hooks.new(78, send, "Local_Seller")
    local sales = { ["Auto sell"] = prefix .. "sell" }
    local offer = { id = "Egg", className = "Egg", amount = 4, diamondCost = 156e6 }
    assert(not client:Sale(offer))
    assert(client:Save(sales, true, true))
    assert(client:Sale(offer) and client:Sale(offer))
    table.remove(threads, 1)()
    assert(#sent == 2 and sent[1].Url == sales["Auto sell"] .. "?wait=true")
    local card = http:JSONDecode(sent[1].Body).embeds[1]
    assert(card.title == "Egg  × 4" and card.author.name:find("@Local_Seller", 1, true))
    assert(card.fields[1].value == "**624,000,000 gems**" and card.fields[2].value == "156M gems")
    assert(client:Save(sales, true, "Hidden"))
    assert(client:Test("Auto sell"))
    table.remove(threads, 1)()
    local sample = http:JSONDecode(sent[3].Body).embeds[1]
    assert(sample.author.name:find("[TEST]",1,true) and not sample.author.name:find("Local_Seller"))
    assert(sample.description:find("||@Local_Seller||", 1, true) and not sample.description:find("profit"))
    assert(client:Sale(offer))
    assert(client:Save(sales, true, false))
    table.remove(threads, 1)()
    assert(#sent == 3, "Changing privacy cancels queued receipts")
    assert(client:Sale(offer))
    table.remove(threads, 1)()
    assert(not sent[4].Body:find("Local_Seller"))
    assert(card.author.name:find("Auto sell", 1, true))
    assert(client:Save(sales, true, "Hidden"))
    -- Feed a partial manual sale through the real observer, formatter and queue.
    modules["src/core/Targets.lua"], modules["src/core/LiveCatalog.lua"] = {}, {}
    modules["src/core/Booths.lua"] = luau.load(fs.readFile("src/core/Booths.lua"), { environment = env })()
    local receipts = luau.load(fs.readFile("src/core/SaleReceipts.lua"), { environment = env })()
    local observer = receipts.new({ Player = { UserId = 78 }, Webhooks = client })
    local row = { DiamondCost = 35000, ItemData = {
        uid = "cookie", class = "Misc", data = { id = "Christmas Cookie", _am = 10 },
    } }
    observer:observe({ PlayerID = 78, BoothID = "7", LifetimeSales = 0, Listings = { x = row } })
    row.ItemData.data._am = 7
    observer:observe({ PlayerID = 78, BoothID = "7", Listings = { x = row } })
    assert(#threads == 0)
    observer:observe({ PlayerID = 78, BoothID = "7", LifetimeSales = 105000 })
    observer:observe({ PlayerID = 78, BoothID = "7", LifetimeSales = 105000 })
    assert(#threads == 1 and #client.Queue == 1)
    table.remove(threads, 1)()
    local manual = http:JSONDecode(sent[5].Body).embeds[1]
    assert(sent[5].Url == sales["Auto sell"] .. "?wait=true")
    assert(manual.author.name:find("Booth sale", 1, true) and not manual.author.name:find("Local_Seller"))
    assert(manual.description:find("||@Local_Seller||", 1, true))
    assert(manual.title == "Christmas Cookie  × 3" and manual.fields[1].value == "**105,000 gems**")
    assert(manual.fields[2].value == "35K gems")
    table.clear(sent)
end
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
assert(data.embeds[1].description == "Egg x4" and not sent[1].Body:find("/api/webhooks/") and data.allowed_mentions)
assert(data.embeds[1].footer.text == "Current gems   Unavailable")
assert(data.embeds[1].timestamp:match("Z$"))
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
        table.insert(deliveries, req.Body)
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
    assert(#deliveries == 3)
    for _, body in ipairs(deliveries) do
        assert(http:JSONDecode(body).embeds[1].title:find("Egg x8 / 10 each", 1, true))
    end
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
local wallet = modules["src/core/Wallet.lua"]
local readBalance = wallet.read
local gems = 4470000000
wallet.read = function() return gems end
assert(not demo:Test("Item found", catalog))
assert(demo:Save(routes, false))
local originalRoutes = { "Item found", "Purchases", "Warnings" }
for _, key in ipairs(originalRoutes) do
    assert(demo:Test(key, catalog))
    assert(not demo:Test(key, catalog))
end
gems = 0
table.remove(threads, 1)()
assert(lookups == 1 and #posts == 4 and posts[1].Body == posts[2].Body)
for i, key in ipairs(originalRoutes) do
    local req = posts[i + 1]
    assert(req.Url == routes[key] .. "?wait=true")
    local body = http:JSONDecode(req.Body)
    assert(req.Body:find("[TEST]", 1, true) and demo.Status[key] == "Delivered")
    local embed = body.embeds[1]
    assert(embed.author.name:find("[TEST]", 1, true) and embed.author.icon_url:find("frost-snowflake-v1.png", 1, true))
    assert(embed.footer.text == "Current gems   4,470,000,000" and embed.footer.icon_url:find("gem-v1.png", 1, true))
    if key == "Warnings" then
        assert(embed.description:find("Hopping") and embed.color == 0xFFBD63)
    else
        assert(embed.thumbnail.url == imageUrl and embed.title == "Glitter Egg  × 4")
        assert(embed.fields[1].name == (key == "Purchases" and "Total paid" or "Asking price"))
        assert(embed.fields[1].value == "**624M**\n156M each" and embed.fields[1].inline)
        assert(embed.fields[2].value == "**680M**\n170M each" and embed.fields[2].inline)
        assert(embed.description:find("+56M gems", 1, true) and embed.description:find("+8.97%", 1, true))
    end
end
wallet.read = readBalance

do
    local receipts = {}
    local client = hooks.new(nil, function(req)
        table.insert(receipts, http:JSONDecode(req.Body).embeds[1])
        return { StatusCode = 200, Body = [[{"id":"1234"}]] }
    end)
    assert(client:Save(routes))
    wallet.read = function() return gems end
    for _, snapshot in ipairs({ {4470000000, 4454810000}, {100, 100}, {0, 100}, {nil, 0} }) do
        gems = snapshot[1]
        local item = hooks.item("Bought Candycane", nil, {
            name = "Candycane", amount = 2170, diamondCost = 7000, rapOverride = 10700,
        })
        assert(client:Emit("Purchases", item.text, { item }, { ceiling = snapshot[2] }))
    end
    wallet.read = readBalance
    table.remove(threads, 1)()
    local first = receipts[1]
    assert(first.author.name:find("Purchase confirmed", 1, true))
    assert(first.description:find("Est. profit", 1, true))
    assert(first.title == "Candycane  × 2,170")
    assert(first.fields[1].value == "**15.19M**\n7K each" and first.fields[2].value == "**23.219M**\n10.7K each")
    assert(first.description:find("+8.029M gems", 1, true) and first.description:find("+52.86%", 1, true))
    assert(first.footer.text == "Current gems   4,454,810,000  ·  estimated")
    assert(receipts[2].footer.text == "Current gems   100" and receipts[3].footer.text == "Current gems   0")
    assert(receipts[4].footer.text == "Current gems   0  ·  estimated")
end

local changed = hooks.new(nil, function(req)
    assert(req.Method == "POST")
    assert(req.Url == routes.Purchases .. "?thread_id=55&wait=true")
    local data = http:JSONDecode(req.Body)
    assert(data.embeds[1].description == "No icon" and not data.embeds[1].thumbnail)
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

-- Check real queued events with simulated live RAP and no network.
do
    local reads, messages = 0, {}
    local rap = modules["src/core/Rap.lua"]
    local original = rap.reader
    rap.reader = function(entry)
        assert(entry.name == "Cat" and entry.class == "Pet" and entry.finish == "Shiny Golden")
        return function()
            reads += 1
            if reads == 2 then error("no reference price") end
            return 170e6
        end
    end
    local client = hooks.new(nil, function(req)
        assert(req.Method == "POST")
        table.insert(messages, http:JSONDecode(req.Body))
        return { StatusCode = 200, Body = [[{"id":"1234"}]] }
    end)
    assert(client:Save(routes))
    local offer = { id = "Cat", className = "Pet", finish = "Shiny Golden", amount = 8, diamondCost = 156e6 }
    local function receipt()
        local item = hooks.item("Bought Cat", nil, offer)
        assert(client:Emit("Purchases", item.text, { item }))
    end
    receipt()
    receipt()
    assert(reads == 0, "RAP reads belong to the delivery worker")
    offer.amount, offer.diamondCost = 1, 200
    table.remove(threads, 1)()
    local first, second = messages[1].embeds[1], messages[2].embeds[1]
    assert(reads == 2 and first.fields[2].value == "**1.36B**\n170M each")
    assert(first.title == "Shiny Golden Cat  × 8" and not first.thumbnail)
    assert(first.description:find("+112M gems", 1, true) and first.description:find("+8.97%", 1, true))
    assert(second.description:find("P&L unavailable", 1, true) and not second.description:find("profit"))

    local function match(key, unit, reference)
        return { key = key, offer = { diamondCost = unit, amount = 2, rapOverride = reference } }
    end
    local batch = { match("loss", 100, 75), match("even", 300, 300),
        match("small", 100000, 100001), match("unsafe", 1, 2^52) }
    assert(client:EmitFinds(batch, function(m) return m.key, imageUrl end))
    table.remove(threads, 1)()
    local embeds = messages[3].embeds
    assert(#embeds == 4 and reads == 2)
    assert(embeds[1].fields[2].name == "Custom RAP" and embeds[1].fields[2].value == "**150**\n75 each")
    assert(embeds[1].description:find("-50 gems", 1, true) and embeds[1].description:find("-25.00%", 1, true))
    assert(embeds[1].author and not embeds[4].author)
    for i, card in ipairs(embeds) do assert((card.footer ~= nil) == (i == 4)) end
    assert(embeds[1].color == 0xFF97A1 and embeds[1].thumbnail.url == imageUrl)
    assert(embeds[2].description:find("Break-even", 1, true) and embeds[2].color == 0x96ADCA)
    assert(embeds[2].description:find("0.00%", 1, true))
    assert(embeds[3].color == 0x57E7B8 and embeds[3].description:find("<0.01%", 1, true))
    assert(embeds[4].description:find("RAP unavailable", 1, true))
    assert(hooks.sample("Purchases"):find("-2M gems (-8.00% on cost)", 1, true))
    rap.reader = original
end
print("RAP estimates, signed stack totals, missing prices and mixed listing batches passed")

local function field(card, name)
    for _, entry in ipairs(card.fields) do
        if entry.name == name then return entry.value end
    end
    error("Missing report field " .. name)
end

-- Per-account reports use real queue and storage code with a simulated clock.
do
    local summary = "Hourly summary"
    local url = prefix .. "summary"
    local receipts, reports = {}, {}
    local function transport(req)
        local target = req.Url == url .. "?wait=true" and reports or receipts
        table.insert(target, http:JSONDecode(req.Body).embeds[1])
        return { StatusCode = 200, Body = [[{"id":"1234"}]] }
    end
    local function drain()
        while #threads > 0 do table.remove(threads, 1)() end
    end
    local function buy(client, unit, quantity, rap)
        local item = { name = "Glitter Egg", unit = unit, quantity = quantity, override = rap }
        client:Emit("Purchases", "Bought", { item })
        drain()
    end
    local start = now
    local first = hooks.new(401, transport, "First_User")
    local second = hooks.new(402, transport, "Second_User")
    assert(first:Save({ Purchases = routes.Purchases, [summary] = url }, true, true))
    assert(second:Save({ [summary] = url }, true, true))
    local foreign = hooks.new(403, transport, "Private_User")
    assert(foreign:Save({ [summary] = url .. "?thread_id=123" }, true, true))
    buy(foreign, 1, 1, 99999999)
    buy(first, 100, 4, 150)
    buy(first, 50, 1, nil)
    buy(second, 100, 2, 80)
    assert(#receipts == 2 and receipts[1].author.name:find("@First_User", 1, true))
    local original = first.Timer
    first:Stop()
    assert(original.cancelled)
    now += 3590
    first = hooks.new(401, transport, "First_User")
    assert(first.ShowUsername and first.Timer.due == start + 3605)
    assert(not files[first.ReportPath]:find("First_User") and not files[first.ReportPath]:find("/webhooks/"))
    assert(first:Test(summary))
    drain()
    assert(#reports == 1 and reports[1].author.name:find("[TEST]", 1, true))
    assert(first.Reports:summary(start).purchases == 2, "sample never counts as a purchase")
    now += 15
    buy(first, 10, 1, 40)
    first.Timer.run()
    second.Timer.run()
    drain()
    assert(#reports == 3 and reports[2].author.name:find("@First_User", 1, true))
    local card = reports[2]
    assert(field(card, "Purchases at RAP"):find("+200 gems", 1, true) and field(card, "Purchases at RAP"):find("+50.00%", 1, true))
    assert(field(card, "Bought"):find("5 items") and field(card, "Bought"):find("450 gems"))
    assert(field(card, "RAP estimate rank"):find("#1** of 2", 1, true) and field(card, "Missing RAP"))
    assert(reports[3].author.name:find("@Second_User", 1, true))
    assert(field(reports[3], "Purchases at RAP"):find("-40 gems", 1, true) and field(reports[3], "RAP estimate rank"):find("#2", 1, true))
    first:Stop()
    first = hooks.new(401, transport, "First_User")
    assert(first.Timer.due == start + 7205, "a reload should not resend the previous report")
    assert(first:Save(first.Routes, true, false))
    now += 3600
    first.Timer.run()
    drain()
    assert(#reports == 4 and not reports[4].author.name:find("First_User"))
    assert(field(reports[4], "Purchases at RAP"):find("+30 gems", 1, true))
    assert(field(reports[4], "Best time by RAP estimate  ·  7 days"):find("+200 gems", 1, true))
    now += 3600
    first.Timer.run()
    drain()
    assert(#reports == 5 and reports[5].description:find("No purchases"))
    local timer = first.Timer
    assert(first:Save({ Purchases = routes.Purchases }, true))
    assert(timer.cancelled and not first.Timer)
    buy(first, 10, 1, 15)
    assert(not receipts[#receipts].author.name:find("First_User"))
    assert(second.Routes[summary] == url and not second.Routes.Purchases)
    first:Stop()
    second:Stop()
    foreign:Stop()
end
print("Hourly reports, account privacy, time buckets, hop continuity and account ranking passed")

-- Receipts can both be off. Match FIFO across price changes, a reload,
-- identity collisions, partial stacks and the hour boundary.
do
    local summary = "Hourly summary"
    local routesOnly = { [summary] = prefix .. "totals?thread_id=321" }
    local function drain()
        while #threads > 0 do table.remove(threads, 1)() end
    end
    local function startClient(id)
        local client = hooks.new(id, send, "Seller" .. id)
        assert(client:Save(routesOnly, true, true))
        return client
    end
    local function egg(amount, price)
        return { className = "Egg", id = "Egg 75", amount = amount, diamondCost = price, finish = "Normal" }
    end
    local function buy(client, offer)
        local item = hooks.item("Bought", nil, offer)
        client:Emit("Purchases", "Bought", { item })
    end
    table.clear(sent)
    local first, peer = startClient(501), startClient(502)
    local hour = now - now % 3600
    buy(first, egg(3, 100))
    buy(first, egg(4, 150))
    buy(peer, egg(2, 200))
    drain()
    assert(#sent == 0)
    assert(first.Reports:summary(hour).spent == 900)
    first:Stop()
    now = hour + 3605
    first = startClient(501)
    first.Timer.run()
    drain()
    table.clear(sent)
    local observer = luau.load(fs.readFile("src/core/SaleReceipts.lua"), { environment = env })()
    local sales = observer.new({ Player = { UserId = 501 }, Webhooks = first })
    local entry = { DiamondCost = 180, ItemData = { class = "Egg", uid = "new-stack",
        data = { id = "Egg 75", _am = 5 } } }
    sales:observe({ PlayerID = 501, BoothID = "7", LifetimeSales = 0, Listings = { x = entry } })
    sales:observe({ PlayerID = 501, BoothID = "7", Listings = {} })
    sales:observe({ PlayerID = 501, BoothID = "7", LifetimeSales = 900 })
    sales:observe({ PlayerID = 501, BoothID = "7", LifetimeSales = 900 })
    peer:Sale(egg(2, 180))
    local other = egg(1, 200)
    other.className = "Misc"
    first:Sale(other)
    drain()
    local current = hour + 3600
    local row = first.Reports:summary(current)
    assert(#sent == 0 and row.sales == 2 and row.sold == 6 and row.revenue == 1100)
    assert(row.matched == 5 and row.cost == 600 and row.matchedRevenue == 900)
    assert(row.realized == 300 and row.saleRank == 1 and row.saleCount == 2)
    assert(row.purchases == 0 and row.spent == 0)
    local loss = peer.Reports:summary(current)
    assert(loss.realized == -40 and loss.saleRank == 2 and loss.matched == 2)
    now = current + 3605
    first.Timer.run()
    drain()
    assert(#sent == 1 and sent[1].Url == routesOnly[summary] .. "&wait=true")
    local card = http:JSONDecode(sent[1].Body).embeds[1]
    assert(card.description:find("+300 gems", 1, true) and card.description:find("+50.00%", 1, true))
    assert(field(card, "Net gem flow"):find("+1.1K", 1, true))
    assert(field(card, "Unknown cost"):find("200 gems", 1, true))
    assert(field(card, "Sold"):find("6 items") and field(card, "Realized profit rank"):find("#1", 1, true))
    assert(not sent[1].Body:find("Seller502"))
    first:Sale(egg(3, 150))
    drain()
    local rest = first.Reports:summary(current + 3600)
    assert(rest.matched == 2 and rest.sold == 3 and rest.realized == 0)
    assert(first.Reports.lotCount == 0)
    first:Stop()
    peer:Stop()
end

do
    local client = hooks.new(503, send, "Seller503")
    assert(client:Save({ ["Hourly summary"] = prefix .. "totals" }, true))
    local hour = now - now % 3600
    local function pet(finish, tier, price)
        return { className = "Pet", id = "Cat", finish = finish, tier = tier, amount = 1, diamondCost = price }
    end
    local item = hooks.item("Bought", nil, pet("Golden", 1, 100))
    client:Emit("Purchases", "Bought", { item })
    client:Sale(pet("Shiny Golden", 1, 600))
    client:Sale(pet("Golden", 2, 500))
    client:Sale({ id = "Cat", amount = 1, diamondCost = 200 })
    while #threads > 0 do table.remove(threads, 1)() end
    local report = client.Reports:summary(hour)
    assert(report.realized == nil and report.revenue == 1300 and report.matched == 0)
    local card = modules["src/core/DiscordCards.lua"].render({ report = report, key = "Hourly summary" }).embeds[1]
    assert(card.description:find("unavailable"))
    client:Sale(pet("Golden", 1, 80))
    while #threads > 0 do table.remove(threads, 1)() end
    assert(client.Reports:summary(hour).realized == -20)
    client:Stop()
end
-- Legacy hours keep their purchase totals without inventing costs.
-- Enabling both individual routes must not double count or include test posts.
do
    local client = hooks.new(504, send, "Seller504")
    local hour = now - now % 3600
    local key = tostring(hour)
    local legacy = { purchases = 1, units = 2, spent = 250, priced = 250, rap = 260, missing = 0 }
    files[client.ReportPath] = http:JSONEncode({ group = "123-0", nextHour = hour, hours = { [key] = legacy } })
    assert(client:Save({ ["Hourly summary"] = prefix .. "totals", Purchases = prefix .. "buy",
        ["Auto sell"] = prefix .. "sell" }, true))
    assert(client:Test("Auto sell") and client:Test("Purchases"))
    while #threads > 0 do table.remove(threads, 1)() end
    local report = client.Reports:summary(hour)
    assert(report.purchases == 1 and report.spent == 250 and report.sold == 0 and not report.realized)
    local offer = { className = "Misc", id = "Hot Cocoa", amount = 2, diamondCost = 25 }
    assert(client:Emit("Purchases", "Bought", { hooks.item("Bought", nil, offer) }))
    offer.amount, offer.diamondCost = 3, 40
    assert(client:Sale(offer))
    while #threads > 0 do table.remove(threads, 1)() end
    report = client.Reports:summary(hour)
    assert(report.purchases == 2 and report.spent == 300 and report.revenue == 120)
    assert(report.sales == 1 and report.sold == 3 and report.matched == 2 and report.realized == 30)
    client:Stop()
end
print("Hourly booth sales, FIFO, realized P&L, unmatched units and per-account persistence passed")

do
    local history = modules["src/core/HourlyReports.lua"].new(nil, prefix .. "a", now)
    local hour = now - now % 3600
    local function entry(offset, rap)
        history:record(hour - offset * 3600, { unit = 100, quantity = 1, rap = rap })
    end
    entry(168, 99999)
    entry(1, 150)
    entry(25, 140)
    entry(0, 180)
    local report = history:summary(hour)
    assert(report.peakHour == hour - 3600 and report.peak == 90)
    assert(history:claim(hour) and not history:claim(hour))
    assert(history.data.hours[tostring(hour - 168 * 3600)] == nil)
end
