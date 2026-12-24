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
local hooks = luau.load(fs.readFile("src/core/Webhooks.lua"), { environment = {
    game = { GetService = function(_, name) assert(name == "HttpService") return http end },
    _G = { IceylandsLoader = { LoadModule = function() return constants end } },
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
    return { StatusCode = 204 }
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
assert(#sent == 4 and sent[1].Url == routes["Item found"] and sent[2].Url == routes.Warnings)
assert(sent[3].Url == routes.Purchases and sent[4].Url == routes.Purchases)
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
