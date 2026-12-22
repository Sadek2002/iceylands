local fs = require("@lune/fs")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")
local luau = require("@lune/luau")
local constants = require("../src/shared/Constants")
local catalog = require("../src/shared/Catalog")

local json = {
    JSONDecode = function(_, text) return serde.decode("json", text) end,
    JSONEncode = function(_, value) return serde.encode("json", value) end,
}

local mockGame = {
    GetService = function(_, service) assert(service == "HttpService") return json end,
}
local modules = {
    ["src/shared/Constants.lua"] = constants,
    ["src/shared/Catalog.lua"] = catalog,
}
local function loadModule(path, files)
    local environment = {
        _G = { IceylandsLoader = { LoadModule = function(key) return assert(modules[key], key) end } },
        game = mockGame,
        Enum = roblox.Enum,
    }
    if files then
        environment.isfile = function(path) return files[path] ~= nil end
        environment.isfolder = function() return true end
        environment.makefolder = function() error("Unexpected folder") end
        environment.writefile = function(path, value)
            assert(not files.readOnly)
            files[path] = value
        end
        environment.readfile = function(path) return files[path] end
    end
    return luau.load(fs.readFile(path), { environment = environment })()
end

local Guard = loadModule("src/core/Guard.lua")
for _, placeId in ipairs({ 15502339080, 15588442388 }) do
    mockGame.PlaceId = placeId
    mockGame.GameId = 3317771874
    assert(Guard.IsAllowed())
    mockGame.GameId = 1
    assert(not Guard.IsAllowed())
end
mockGame.GameId = 3317771874
mockGame.PlaceId = 1
assert(not Guard.IsAllowed())
print("Plaza and universe checks passed")

local Presets = loadModule("src/core/Presets.lua")
modules["src/core/Presets.lua"] = Presets
local files = {}
local Config = loadModule("src/core/Config.lua", files)
local store = Config.new()
local state = assert(store:Load("Default"))
assert(#catalog == 12 and #state.Items == 1)
local items = [[
[
    {"name":"Exclusive Egg 75","class":"Egg","maxGems":"160M"},
    {"name":"Huge Robot","maxGems":"20.3m"},
    {"uuid":"12345678-1234-1234-1234-123456789ABC","maxGems":12000}
]
]]
local imported = assert(Config.Import(items, state))
assert(imported.Items[2].maxGems == 20300000)
assert(imported.Items[3].uid == "12345678123412341234123456789abc")
assert(imported.Items[1].maxGems == 160000000 and #state.Items == 1)
imported.HopEnabled = false
imported.PlaceId = "9223372036854775807"
imported.ScanInterval = 2.4
imported.HopCooldown = 0
imported.ToggleKey = "Insert"
assert(store:Save("Second", imported))
imported.Items[1].maxGems = 1
local reopened = Config.new()
assert(reopened.Active == "Second")
local restored = assert(reopened:Load("Second"))
assert(restored.Items[1].maxGems == 160000000 and not restored.HopEnabled)
assert(restored.PlaceId == imported.PlaceId and restored.ToggleKey == "Insert")
assert(restored.HopCooldown == 0 and restored.ScanInterval == 2.4)
assert(#assert(reopened:Load("Default")).Items == 1)
assert(not reopened:Load("Missing") and reopened.Active == "Default")
local exported, copied = Config.Export(restored)
assert(not copied and #assert(Config.Import(exported, state)).Items == 3)
local legacy = assert(Config.Import([[{"Filters":[{"Match":"Egg","Class":"Egg","MaxPrice":180000000}],"HopInterval":67,"HopEnabled":false}]], state))
assert(legacy.Items[1].partial and legacy.Items[1].maxGems == 180000000)
assert(not legacy.HopEnabled and legacy.HopScanInterval == 67)
for _, bad in ipairs({
    "{", "{}", "false", '[{"name":"a","maxGems":0}]', '[{"uid":"not-valid","maxGems":1}]',
    '[{"name":"a","maxGems":1},{"name":" A ","maxGems":2}]',
    '{"Items":[],"ScanInterval":0.15}', '{"Items":[],"PlaceId":"9223372036854775808"}',
    '{"Items":[],"ToggleKey":"BadKey"}', '{"Items":[],"MovementDemo":true}',
    '{"Items":[],"HopEnabled":0}', '{"Filters":[{}]}',
}) do
    assert(not Config.Import(bad, state), bad)
end
assert(#state.Items == 1 and state.HopEnabled)
files.readOnly = true
assert(not reopened:Save("Failed", state) and not reopened.Profiles.Failed)
files[constants.ConfigFile] = "{broken"
local fallback = Config.new()
assert(fallback.Warning and not fallback.Files and fallback:Save("Safe", state))
assert(files[constants.ConfigFile] == "{broken")
local session = loadModule("src/core/Config.lua").new()
assert(not session.Files and session:Save("Test", restored))
assert(session:Load("Test").ScanInterval == 2.4)
print("Preset validation, JSON, snapshots, persistence and fallback passed")

local migrated = assert(Config.Import([[{"Items":[],"ExampleToggle":true,"ExampleSlider":75,
    "ForagingPreview":false,"ForagingRadius":120,"ForagingDelay":1.3,"ForagingStopDistance":7}]], state))
assert(#migrated.Items == 0 and not migrated.ExampleToggle and not migrated.ForagingRadius)
assert(Presets.PlaceId("") == "15502339080")
print("Retired field migration passed")
