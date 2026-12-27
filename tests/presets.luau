local fs = require("@lune/fs")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")
local luau = require("@lune/luau")
local constants = require("../src/shared/Constants")
local catalog = require("../src/shared/Catalog")
local presetPath = "Iceylands/ui-presets-111.json"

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
        environment.isfolder = function() return not files.missingFolder end
        environment.makefolder = function(folder)
            assert(folder == constants.Folder and files.missingFolder)
            files.missingFolder = false
        end
        environment.writefile = function(path, value)
            assert(not files.readOnly and not files.missingFolder)
            if path == presetPath and files.shortWrite then
                files[path] = value:sub(1, 10)
                if files.shortWrite == "once" then files.shortWrite = nil end
                return
            end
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
local store = Config.new(111)
local state = assert(store:Load("Default"))
assert(#catalog == 12 and #state.Items == 0)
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
assert(imported.Items[1].maxGems == 160000000 and #state.Items == 0)
imported.HopEnabled = false
imported.PlaceId = "9223372036854775807"
imported.ScanInterval = 2.4
imported.HopCooldown = 0
imported.ToggleKey = "Insert"
assert(store:Save("Second", imported))
imported.Items[1].maxGems = 1
do
    assert(table.concat(Presets.AlertTones, ",") == "Ping 17,Ping 19,Ping 3")
    assert(Presets.Defaults().AlertTone == "Ping 17")
    for index, old in ipairs({ "Frost", "Ripple", "Glimmer" }) do
        assert(Presets.Validate({ AlertTone = old }).AlertTone == Presets.AlertTones[index])
    end
    assert(not Presets.Validate({ AlertTone = "Ping 4" }))
    local account = Config.new(777)
    local live = assert(account:Load("Default"))
    live.Items, live.SellItems, live.SellEnabled, live.HopDelay = imported.Items, {{class="Egg", name="Egg", price=5}}, true, 12
    live.AutoBuy, live.Motion, live.AlertTone = true, false, "Ping 3"
    assert(account:SaveField(live, "Motion"))
    assert(account:SaveField(live, "AlertTone"))
    assert(account:SaveField(live, "AutoBuy"))
    assert(account:SaveStartup(true))
    assert(not account:SaveField(live, "Items"))
    local fresh = Config.new(777)
    local saved = fresh:Load("Default")
    assert(fresh.AutoExecute and not saved.Motion and saved.AlertTone == "Ping 3" and saved.AutoBuy)
    assert(#saved.Items == 0 and #saved.SellItems == 0 and not saved.SellEnabled and saved.HopDelay == 7)
    assert(not Config.Export(saved):find("AutoExecute", 1, true))
    live.AutoBuy, live.ResumeHop = false, true
    assert(account:SaveField(live, "SellEnabled"))
    local selling = Config.new(777):Load("Default")
    assert(selling.SellEnabled and not selling.AutoBuy and not selling.HopEnabled and selling.ResumeHop)
    assert(#selling.SellItems == 0 and #selling.Items == 0)
    live.AutoBuy = true
    assert(account:SaveField(live, "AutoBuy"))
    local both = Config.new(777):Load("Default")
    assert(both.AutoBuy and both.SellEnabled and both.ResumeHop and not both.HopEnabled)
    assert(#both.SellItems == 0 and #both.Items == 0)
    both.HopEnabled = true
    local normalized = assert(Presets.Validate(both))
    assert(normalized.AutoBuy and normalized.SellEnabled and not normalized.HopEnabled)
end
local reopened = Config.new(111)
assert(reopened.Active == "Second")
local restored = assert(reopened:Load("Second"))
assert(restored.Items[1].maxGems == 160000000 and not restored.HopEnabled)
assert(restored.PlaceId == imported.PlaceId and restored.ToggleKey == "Insert")
assert(restored.HopCooldown == 0.5 and restored.ScanInterval == 2.4)
assert(#assert(reopened:Load("Default")).Items == 0)
assert(not reopened:Load("Missing") and reopened.Active == "Default")
local exported, copied = Config.Export(restored)
assert(not copied and #assert(Config.Import(exported, state)).Items == 3)
local legacy = assert(Config.Import([[{"Filters":[{"Match":"Egg","Class":"Egg","MaxPrice":180000000}],"HopInterval":67,"HopEnabled":false}]], state))
assert(legacy.Items[1].partial and legacy.Items[1].maxGems == 180000000)
assert(not legacy.HopEnabled and legacy.HopDelay == 60)
for _, bad in ipairs({
    "{", "{}", "false", '[{"name":"a","maxGems":0}]', '[{"uid":"not-valid","maxGems":1}]',
    '[{"name":"a","maxGems":1},{"name":" A ","maxGems":2}]',
    '{"Items":[],"ScanInterval":0.15}', '{"Items":[],"PlaceId":"9223372036854775808"}',
    '{"Items":[],"ToggleKey":"BadKey"}', '{"Items":[],"MovementDemo":true}',
    '{"Items":[],"HopEnabled":0}', '{"Filters":[{}]}',
}) do
    assert(not Config.Import(bad, state), bad)
end
assert(#state.Items == 0 and not state.HopEnabled and not state.AutoBuy)
files.readOnly = true
assert(not reopened:Save("Failed", state) and not reopened.Profiles.Failed)
local original = files[presetPath]
files[presetPath] = "{broken"
local fallback = Config.new(111)
assert(fallback.Warning and not fallback.Files and fallback:Save("Safe", state))
assert(files[presetPath] == "{broken")
local session = loadModule("src/core/Config.lua").new(111)
assert(not session.Files and session:Save("Test", restored))
assert(session:Load("Test").ScanInterval == 2.4)
print("Preset validation, JSON, snapshots, persistence and fallback passed")

-- Preset management: rename, duplicate and delete.
files.readOnly = false
assert(not store:Save("Unsafe", state) and files[presetPath] == "{broken")
files[presetPath] = original
assert(store:Save("Manage", restored))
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
local reopenedStore = loadModule("src/core/Config.lua", files).new(111)
assert(reopenedStore.Profiles.Renamed and not reopenedStore.Profiles.Manage and not reopenedStore.Profiles.Copy)
print("Preset rename, duplicate and delete passed")

-- Item enabled flags and toast preferences survive save, load and reopen.
local toggled = assert(Config.Import([[{"Items":[
    {"name":"Sloth","maxGems":"5M","enabled":false},
    {"name":"Dog","maxGems":"5M"}]}]], state))
assert(toggled.Items[1].enabled == false and toggled.Items[2].enabled == true)
assert(store:Save("Toggled", toggled))
assert(store:Load("Toggled").Items[1].enabled == false)
local reopenedToggled = loadModule("src/core/Config.lua", files).new(111)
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
assert(Presets.Validate({ Items = {} }).HopDelay == 7 and Presets.Defaults().ScanInterval == 0.5)
local previous = { HopScanInterval = 45, HopDelay = 7, ScanInterval = 0.5, HopCooldown = 10 }
local converted = assert(Presets.Validate(previous))
assert(converted.HopDelay == 7 and converted.HopScanInterval == nil and previous.HopScanInterval == 45)
assert(Presets.Validate(converted).HopDelay == 7)
assert(Presets.Validate({ HopScanInterval = 45, HopDelay = 3 }).HopDelay == 48)
assert(Presets.Validate({ HopScanInterval = 45, HopDelay = 0 }).HopDelay == 45)
assert(Presets.Validate({ HopScanInterval = 600, HopDelay = 30 }).HopDelay == 60)
assert(Presets.Validate({ HopScanInterval = 20, HopDelay = 4 }).HopDelay == 24)
assert(not Presets.Validate({ HopScanInterval = -1, HopDelay = 7 }))
assert(not Presets.Validate({ HopScanInterval = 45, HopDelay = 31 }))
assert(not Presets.Validate({ HopDelay = 631 }))
assert(not Presets.Validate({ HopDelay = 7.1 }))
print("Item enabled flags, toast and hop preference validation passed")

-- Sell list: independent items with per-row price, explicit RAP rows without
-- price, SellEnabled toggle, and round-trip through save/load and import/export.
do
    local sell = assert(Presets.SellItems({
        { name = "Huge Robot", class = "Pet", price = "20.3M" },
        { name = "Dog", class = "Pet", price = 500, enabled = false },
        { name = "Cat", class = "Pet", rapPercent = -5 },
    }))
    assert(sell[1].price == 20300000 and sell[2].price == 500 and sell[2].enabled == false)
    assert(sell[3].price == nil and sell[3].enabled == true and sell[3].rapPercent == -5)
    assert(not Presets.SellItems({{name="Cat", class="Pet"}})[1].enabled)
    assert(not Presets.SellItems({{name="Cat", class="Pet", price=10, rapPercent=0}}))
    assert(not Presets.SellItems({{name="Cat", class="Pet", rapPercent=-100}}))
    assert(not Presets.SellItems({{name="Cat", class="Pet", rapPercent=1.5}}))
    assert(Presets.RapPrice(100, "+5%") == 105 and Presets.RapPrice(100, "-5") == 95)
    assert(Presets.RapPrice(100, 0) == 100 and not Presets.RapPrice(nil, 0))
    -- Sell rows drop maxGems; watchlist rows drop price.
    assert(Presets.SellItems({{name="Cat", class="Pet", price=10, maxGems=90}})[1].maxGems == nil)
    assert(not Presets.SellItems({{name="Cat", price=10}}))
    assert(not Presets.SellItems({{name="Cat", class="Pet", partial=true, price=10}}))
    assert(sell[1].maxGems == nil and not Presets.Items({ { name = "Cat", maxGems = 10, price = 10 } })[1].price)
    assert(not Presets.SellItems({ { name = "Cat", price = "abc" } }))
    assert(not Presets.SellItems({ { name = "Cat", price = 0 } }))

    local legacy = Presets.Defaults()
    legacy.SellEnabled = true
    for _, tier in ipairs(constants.TierOrder) do
        local group = { tier = tier, class = "Pet", price = 20e6 }
        assert(not Presets.SellItems({ group }))
        table.insert(legacy.SellItems, group)
        table.insert(legacy.Items, { tier = tier, class = "Pet", maxGems = 20e6 })
    end
    local onlyTiers = assert(Presets.Validate(legacy))
    assert(#onlyTiers.Items == 6 and #onlyTiers.SellItems == 0 and not onlyTiers.SellEnabled)
    table.insert(legacy.SellItems, 2, sell[1])
    table.insert(legacy.SellItems, sell[3])
    local cleaned = assert(Config.Import(serde.encode("json", legacy), legacy))
    assert(#cleaned.Items == 6 and #cleaned.SellItems == 2 and cleaned.SellEnabled)
    assert(cleaned.SellItems[1].name == "Huge Robot" and cleaned.SellItems[2].rapPercent == -5)

    local state2 = Presets.Defaults()
    state2.SellEnabled = true
    state2.SellItems = sell
    local exported = assert(Config.Export(state2))
    local imported = assert(Config.Import(exported, state2))
    assert(imported.SellEnabled and #imported.SellItems == 3 and imported.SellItems[1].price == 20300000)
    assert(imported.SellItems[2].enabled == false and imported.SellItems[3].price == nil)
    assert(store:Save("Selling", state2))
    local reopenedSelling = loadModule("src/core/Config.lua", files).new(111)
    local loaded = assert(reopenedSelling:Load("Selling"))
    assert(loaded.SellEnabled and loaded.SellItems[1].price == 20300000)
    assert(loaded.Items[1] == nil and loaded.SellItems[3].rapPercent == -5)
    -- Sell list defaults stay off and empty.
    assert(Presets.Defaults().SellEnabled == false and #Presets.Defaults().SellItems == 0)
    local settings = assert(store:Create("Sell settings", state2, "Settings"))
    assert(not settings.SellEnabled and #settings.SellItems == 0)
    local setup = assert(store:Create("Sell setup", state2, "Full setup"))
    assert(not setup.SellEnabled and #setup.SellItems == 3)
    assert(store:Select("Selling"))
    -- Each list has a separate rule limit.
    local many = Presets.Defaults()
    for i = 1, 1000 do
        many.SellItems[i] = { name = "Sell egg " .. i, class = "Egg", price = i }
    end
    assert(Presets.SellItems(many.SellItems))
    local full, err = Config.Import(serde.encode("json", { Items = {}, SellItems = table.create(1001, { name = "x", price = 1 }) }), state2)
    assert(not full and type(err) == "string" and err:find("Sell list limit", 1, true))
    print("Sell list validation, RAP fallback and persistence passed")
end

local migrated = assert(Config.Import([[{"Items":[],"ExampleToggle":true,"ExampleSlider":75,
    "ForagingPreview":false,"ForagingRadius":120,"ForagingDelay":1.3,"ForagingStopDistance":7}]], state))
assert(#migrated.Items == 0 and not migrated.ExampleToggle and not migrated.ForagingRadius)
assert(Presets.PlaceId("") == "15502339080")
print("Retired field migration passed")

-- Boundaries and legacy spellings.
assert(Presets.Gems("1.001K") == 1001 and Presets.Gems("1.003k") == 1003)
assert(Presets.Gems(" 20.3M ") == 20300000 and Presets.Gems("0.000000001B") == 1)
assert(Presets.Gems("1.01000K") == 1010 and Presets.Gems("9007199254740991") == 9007199254740991)
for _, value in ipairs({ "1.0001K", "0", "0.01", "1.2.3", "9007199254740992", "999999999B" }) do
    assert(not Presets.Gems(value), value)
end
local function cat(variants)
    return { name = "Cat", maxGems = 1, variants = variants }
end
local canonical = assert(Presets.Items({ cat({ "Rainbow", "Golden", "Rainbow" }) }))
assert(table.concat(canonical[1].variants, ",") == "Golden,Rainbow")
assert(Presets.Items({ cat({ "Golden" }), cat({ "Rainbow" }) }))
assert(not Presets.Items({ cat({ "Golden" }), { name = "Cat", maxGems = 1, finish = "Golden" } }))
assert(not Presets.Items({ { tier = "Huge", maxGems = 1, variants = { "Golden", "Rainbow" } },
    { tier = "Huge", maxGems = 2, variants = { "Rainbow", "Golden" } } }))
-- Exclusive percentage tiers validate and round-trip like name-based tiers.
assert(Presets.Items({ { tier = "Exclusive 85", maxGems = 50 },
    { tier = "Exclusive 90", maxGems = 60 }, { tier = "Exclusive 95", maxGems = 70 } }))
assert(not Presets.Items({ { tier = "Exclusive 80", maxGems = 50 } }))
assert(not Presets.Items({ { tier = "Exclusive 85", class = "Egg", maxGems = 50 } }))
local exclusive = Presets.Target({ tier = "Exclusive 95", class = "Pet", maxGems = 100 })
assert(exclusive and exclusive.tier == "Exclusive 95" and not exclusive.finish)
for _, invalid in ipairs({ {}, { [2] = "Golden" }, { "Golden", extra = "Normal" }, { "Gold" } }) do
    assert(not Presets.Items({ cat(invalid) }))
end
assert(not Presets.Items({ { name = "Cat", maxGems = 1, rap = -1 } }))
do
    local many = Presets.Defaults()
    for i = 1, 1000 do
        many.Items[i] = { name = "Exclusive Egg " .. i, class = "Egg", maxGems = i, enabled = i % 2 == 0 }
    end
    many.Items[101] = { name = "Cat", class = "Pet", variants = table.create(60, "Golden"), maxGems = 10 }
    local function verify(profile)
        assert(#profile.Items == 1000)
        assert(profile.Items[101].variants[1] == "Golden" and #profile.Items[101].variants == 1)
        assert(not profile.Items[999].enabled)
        assert(profile.Items[1000].name == "Exclusive Egg 1000" and profile.Items[1000].maxGems == 1000)
    end
    local disk = {}
    local config = loadModule("src/core/Config.lua", disk)
    local store = config.new(111)
    local named = assert(config.ExportPreset("Large", many))
    assert(#named > 65536)
    local preview = assert(store:PreviewPreset(named, state))
    verify(preview.state)
    assert(store:Save(preview.name, preview.state))
    verify(assert(config.new(111):Load(preview.name)))
    for _, source in ipairs({ many.Items, many }) do
        local text = assert(config.Export(source))
        assert(#text > 65536)
        verify(assert(config.Import(text, state)))
    end
    local boundary = named .. string.rep(" ", 1024 * 1024 - #named)
    assert(store:PreviewPreset(boundary, state))
    local oversized, sizeError = store:PreviewPreset(boundary .. " ", state)
    assert(not oversized and sizeError == "Preset JSON exceeds 1 MiB")
    many.Items[1001] = { name = "Another egg", class = "Egg", maxGems = 1 }
    local invalid, problem = config.Import(serde.encode("json", many), state)
    assert(not invalid and problem == "Watchlist limit is 1000 rules. Remove 1 to continue.")
    assert(not config.ExportPreset("Large", many))
    assert(not store:Save("Large", many))
    many.Items[1001] = nil
    many.Items[1000] = many.Items[999]
    local duplicate, err = Presets.Items(many.Items)
    assert(not duplicate and err == "Duplicate item 1000")
    assert(not store:Save("Large", many))
    verify(assert(config.new(111):Load("Large")))
end
assert(#assert(Config.Import(Config.Export({}), state)).Items == 0)
local normalEncode = json.JSONEncode
json.JSONEncode = function() return string.rep("x", 1024 * 1024 + 1) end
local tooBig, copiedTooBig, sizeError = Config.Export(state)
assert(not tooBig and not copiedTooBig and sizeError == "Preset JSON exceeds 1 MiB")
assert(not session:Save("Oversize", state) and not session.Profiles.Oversize)
json.JSONEncode = function() error("Encoding failed") end
local failed, clipboard, reason = Config.Export(state)
assert(not failed and not clipboard and reason == "Could not encode JSON")
assert(not session:Save("Failed", state) and not session.Profiles.Failed)
json.JSONEncode = normalEncode
print("Large watchlist transfers, validation and persistence passed")

do
    local snapshot = {
        Mode = "Single", HopEnabled = true, IncludeWatchlist = false,
        Single = { class = "Pet", name = "Same", finish = "Golden", maxGems = 99999 },
        Items = {
            { class = "Egg", name = "Same", maxGems = 300 },
            { class = "Pet", name = "Same", finish = "Normal", maxGems = 900 },
            { class = "Pet", name = "Same", variants = { "Golden" }, maxGems = 700, rap = 1500 },
        },
    }
    local current = assert(Presets.Validate(snapshot))
    assert(current.Single == current.Items[3] and current.Single.maxGems == 700 and current.Single.rap == 1500)
    local text = assert(Config.Export(current))
    assert(not serde.decode("json", text).Single.maxGems)
    local loaded = assert(Config.Import(text, state))
    assert(loaded.Single == loaded.Items[3] and loaded.Single ~= current.Single)
    loaded.Items[3].maxGems = 400
    assert(loaded.Single.maxGems == 400 and current.Single.maxGems == 700)
    snapshot.Single.maxGems = 1
    assert(assert(Presets.Validate(snapshot)).Single.maxGems == 700)
    snapshot.Items[3].enabled = false
    local disabled = assert(Presets.Validate(snapshot))
    assert(not disabled.Single and not disabled.HopEnabled)
    table.remove(snapshot.Items)
    local missing = assert(Presets.Validate(snapshot))
    assert(not missing.Single and not missing.HopEnabled)
    assert(not Presets.Items({ { name = "Egg", class = "Egg" } }))
end

local base = string.rep("a", 32)
assert(session:Save(base, state))
for i = 1, 12 do
    local suffix = i == 1 and " copy" or " copy " .. i
    local made, name = session:Duplicate(base)
    assert(made and name == base:sub(1, 32 - #suffix) .. suffix)
end
local unicode = string.rep(utf8.char(0x1f431), 8)
assert(session:Save(unicode, state))
local made, name = session:Duplicate(unicode)
assert(made and utf8.len(name) and name == unicode:sub(1, 24) .. " copy")
print("Copy names respect the byte limit and UTF-8 boundaries")

do
    local config = Config.preview()
    local profile = config:Load("Default")
    profile.LowDetail, profile.Reserve, profile.SessionCap = true, 25000, 300000
    profile.Single = { name = "Egg", maxGems = 3500 }
    profile.Items = { { tier = "Huge", finish = "Shiny Golden", maxGems = 15000, enabled = false },
        { name = "Egg", maxGems = 2400 } }
    assert(config:Save(unicode, profile))
    local exported = assert(Config.ExportPreset(unicode, profile))
    local named = serde.decode("json", exported)
    assert(named.Name == unicode and not named.Settings.Items and #named.Items == 2)
    assert(named.Settings.Single.name == "Egg" and not named.Settings.Single.maxGems)
    local preview = assert(config:PreviewPreset(exported, profile))
    assert(preview.name == unicode:sub(1, 28) .. " (2)" and utf8.len(preview.name))
    assert(preview.state.LowDetail and preview.state.Single == preview.state.Items[2] and preview.state.Single.maxGems == 2400)
    assert(preview.state.Reserve == 25000 and preview.state.SessionCap == 300000)
    assert(preview.state.Items[1].finish == "Shiny Golden" and not preview.state.Items[1].enabled)
    assert(config.Active == unicode and not config.Profiles[preview.name])
    assert(config:Save(preview.name, preview.state))
    assert(config:PreviewPreset(exported, profile).name == unicode:sub(1, 28) .. " (3)")
    assert(config:PreviewPreset([[{"Items":[]}]], profile))
    assert(config:PreviewPreset("[]", profile))
    assert(not config:PreviewPreset([[{"Name":"New","Settings":{"Items":[]},"Items":[]}]], profile))
    assert(not config:PreviewPreset([[{"Name":"New","Settings":{"Reserve":-1},"Items":[]}]], profile))
    assert(not config:PreviewPreset(string.rep("x", 65537), profile))
    print("Named preset validation, preview isolation and collision handling passed")
end

local disk = {}
local DiskConfig = loadModule("src/core/Config.lua", disk)
local writer = DiskConfig.new(111)
local file = presetPath
for _, mutate in ipairs({
    function() return writer:Save("One", restored) end,
    function() return writer:Rename("One", "Two") end,
    function() return writer:Duplicate("Two", "Three") end,
    function() return writer:Delete("Three") end,
}) do
    local before, active, profiles = disk[file], writer.Active, writer.Profiles
    disk.readOnly = true
    assert(not mutate() and disk[file] == before)
    assert(writer.Profiles == profiles and writer.Active == active)
    disk.readOnly, disk.missingFolder = false, true
    assert(mutate() and not disk.missingFolder)
    assert(DiskConfig.new(111).Active == writer.Active)
end
local before, profiles = disk[file], writer.Profiles
disk.shortWrite = "once"
assert(not writer:Save("Partial", state))
assert(writer.Profiles == profiles and disk[file] == before and disk[file .. ".bak"] == before)
disk.shortWrite = "always"
assert(not writer:Rename("Two", "Lost"))
local recovered = DiskConfig.new(111)
assert(recovered.Warning and not recovered.Files and recovered.Active == "Two" and not recovered.Profiles.Lost)
assert(recovered.Profiles.Two.Items[2].maxGems == 20300000)
print("Folder creation, failed writes, rollback and backup recovery passed")

local recoveryFiles = {}
local recoveryConfig = loadModule("src/core/Config.lua", recoveryFiles)
local recoveryStore = recoveryConfig.new(111)
local optedIn = Presets.Defaults()
optedIn.AutoBuy, optedIn.HopEnabled = true, true
assert(recoveryStore:Save("Enabled", optedIn))
assert(recoveryStore:Save("Updated", optedIn))
recoveryFiles[presetPath] = "{broken"
local recoveredState = assert(recoveryConfig.new(111):Load("Enabled"))
assert(not recoveredState.AutoBuy and not recoveredState.HopEnabled)
local a, b = Config.new(111), Config.new(111)
assert(a:Save("From A", restored))
local savedBytes = files[presetPath]
local wrote, reason = b:Save("From B", restored)
assert(not wrote and reason:find("changed") and files[presetPath] == savedBytes)
assert(not b.Profiles["From B"] and Config.new(111).Profiles["From A"])
do
    files["Iceylands/ui-presets.json"] = savedBytes
    local one, two = Config.new(111), Config.new(222)
    assert(one.Path ~= two.Path and one.Active == "From A" and two.Active == "Default")
    assert(not two.Profiles["From A"] and #two.Profiles.Default.Items == 0)
    assert(two:Save("Other", restored))
    local saved = files[two.Path]
    assert(saved and one:Rename("From A", "Personal"))
    assert(Config.new(111).Active == "Personal" and Config.new(222).Active == "Other")
    assert(files[two.Path] == saved and files["Iceylands/ui-presets.json"] == savedBytes)
    files[one.Path] = "{bad"
    local recoveredAccount = Config.new(111)
    assert(recoveredAccount.Warning and not recoveredAccount.Files and recoveredAccount.Active == "From A")
    files[two.Path] = "{bad"
    local broken = Config.new(222)
    assert(not broken.Files and broken.Warning and not broken.Profiles["From A"])
    files[one.Path] = savedBytes
end
local oldDecode = json.JSONDecode
json.JSONDecode = function() error("Reparsed unchanged data") end
assert(a:Save("From A", restored))
json.JSONDecode = oldDecode
files[presetPath] = nil
assert(not a:Save("Recreate", restored))
assert(not Config.new(111).Files)
assert(Presets.Validate({ ScanInterval = 0.1 }).ScanInterval == 0.5)
for _, target in ipairs({
    { name = "Cat", uid = "broken", maxGems = 10 },
    { name = "Cat", class = 42, maxGems = 10 },
    { name = "Cat", uuid = "bad", maxGems = 10 },
    { name = "Cat", finish = "Normal", variants = { "Golden" }, maxGems = 10 },
}) do
    assert(not Presets.Target(target) and not Presets.Items({ target }))
end
assert(Presets.Items({ { name = "Huge Cat", tier = "Huge", maxGems = 50 },
    { name = "Huge Dog", tier = "Huge", maxGems = 50 } }))
print("Stale writes, cached verification, safe defaults and identity validation passed")
