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

-- Preset management: rename, duplicate and delete.
files.readOnly = false
assert(store:Save("Manage", state))
local ok, renamed = store:Rename("Manage", "Renamed")
assert(ok and renamed == "Renamed" and store.Profiles.Renamed and not store.Profiles.Manage)
assert(store.Active == "Renamed")
assert(not store:Rename("Renamed", "Renamed"))
assert(not store:Rename("Renamed", "") and not store:Rename("Missing", "X"))
ok, renamed = store:Duplicate("Renamed", "Copy")
assert(ok and renamed == "Copy" and store.Profiles.Copy and store.Profiles.Renamed)
assert(store.Profiles.Copy.Items[1].maxGems == store.Profiles.Renamed.Items[1].maxGems)
assert(not store:Duplicate("Copy", "Copy"))
assert(not store:Delete("Renamed"))
assert(store:Load("Copy"))
assert(store:Load("Renamed"))
ok = store:Delete("Copy")
assert(ok and not store.Profiles.Copy and store.Profiles.Renamed)
local reopenedStore = loadModule("src/core/Config.lua", files).new()
assert(reopenedStore.Profiles.Renamed and not reopenedStore.Profiles.Manage and not reopenedStore.Profiles.Copy)
print("Preset rename, duplicate and delete passed")

-- Item enabled flags and toast preferences survive save, load and reopen.
local toggled = assert(Config.Import([[{"Items":[
    {"name":"Sloth","maxGems":"5M","enabled":false},
    {"name":"Dog","maxGems":"5M"}]}]], state))
assert(toggled.Items[1].enabled == false and toggled.Items[2].enabled == true)
assert(store:Save("Toggled", toggled))
assert(store:Load("Toggled").Items[1].enabled == false)
local reopenedToggled = loadModule("src/core/Config.lua", files).new()
assert(reopenedToggled:Load("Toggled").Items[1].enabled == false)
assert(not Config.Import([[{"Items":[{"name":"Sloth","maxGems":"5M","enabled":"yes"}]}]], state))
assert(Presets.Validate({ Items = {}, ToastDuration = 20 }).ToastDuration == 20)
assert(Presets.Validate({ Items = {}, ToastDuration = 2 }).ToastDuration == 2)
assert(not Presets.Validate({ Items = {}, ToastDuration = 21 }))
assert(not Presets.Validate({ Items = {}, ToastDuration = 2.5 }))
assert(Presets.Validate({ Items = {}, ToastSounds = true }).ToastSounds)
assert(not Presets.Validate({ Items = {}, ToastSounds = 1 }))
-- Hop route is retired (the mode derives it), but old presets still validate:
-- Terminal and Plaza pass through, anything else fails; no default is written.
assert(Presets.Validate({ Items = {}, HopRoute = "Terminal" }).HopRoute == "Terminal")
assert(Presets.Validate({ Items = {} }).HopRoute == nil)
assert(Presets.Validate({ Items = {}, HopRoute = "Plaza" }).HopRoute == "Plaza")
assert(not Presets.Validate({ Items = {}, HopRoute = "Random" }))
assert(not Presets.Validate({ Items = {}, HopRoute = 1 }))
assert(Presets.Validate({ Items = {}, HopDelay = 10 }).HopDelay == 10)
assert(Presets.Validate({ Items = {} }).HopDelay == 3) -- default
assert(not Presets.Validate({ Items = {}, HopDelay = 31 }))
print("Item enabled flags, toast and hop preference validation passed")

local migrated = assert(Config.Import([[{"Items":[],"ExampleToggle":true,"ExampleSlider":75,
    "ForagingPreview":false,"ForagingRadius":120,"ForagingDelay":1.3,"ForagingStopDistance":7}]], state))
assert(#migrated.Items == 0 and not migrated.ExampleToggle and not migrated.ForagingRadius)
assert(Presets.PlaceId("") == "15502339080")
print("Retired field migration passed")
