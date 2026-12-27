-- Simulated server changes with fresh module instances and shared local storage.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local constants = require("../src/shared/Constants")

-- Merely starting the loader must never schedule a second run on arrival.
do
    local starts, queued = 0, 0
    local env = {
        _G = {},
        game = { HttpGet = function() return "mock main" end },
        loadstring = function()
            return function()
                return { Start = function() starts += 1 end }
            end
        end,
        queue_on_teleport = function() queued += 1 end,
    }
    luau.load(fs.readFile("loader.lua"), { environment = env })()
    assert(starts == 1 and queued == 0, "the loader should only start the current session")
end

local disk, transfer, now = {}, nil, 100000
local function signal()
    local event = {}
    function event:Connect(fn)
        self.fire = fn
        return { Disconnect = function() self.fire = nil end }
    end
    return event
end
local http = {
    JSONEncode = function(_, value) return serde.encode("json", value) end,
    JSONDecode = function(_, value) return serde.decode("json", value) end,
}
local function open(job, place, user, memoryOnly)
    local player = { UserId = user or 42, OnTeleport = signal() }
    local teleport = {
        TeleportInitFailed = signal(),
        SetTeleportSetting = function(_, _, value) transfer = value end,
        GetTeleportSetting = function() return transfer end,
    }
    function teleport:TeleportToPlaceInstance(placeId, target, who)
        assert(placeId == place and who == player and target ~= job)
        self.target = target
        player.OnTeleport.fire(roblox.Enum.TeleportState.RequestedFromServer, 0)
        player.OnTeleport.fire(roblox.Enum.TeleportState.Started, place)
    end
    local services = { Players = {}, HttpService = http, TeleportService = teleport }
    local game = { JobId = job, PlaceId = place, GameId = constants.GameId,
        GetService = function(_, name) return assert(services[name], name) end }
    function game:HttpGet(url)
        assert(url:find("/" .. tostring(place) .. "/servers/Public?", 1, true))
        if self.offline then error("Unavailable") end
        return http:JSONEncode({ data = self.servers })
    end
    local cache = {}
    local function load(path)
        if cache[path] then return cache[path] end
        local env = {
            _G = { IceylandsLoader = { LoadModule = load } },
            game = game, Enum = roblox.Enum, typeof = roblox.typeof, task = task,
            os = { time = function() return now end, clock = os.clock },
        }
        if not memoryOnly then
            env.isfile = function(path) return disk[path] ~= nil end
            env.isfolder = function() return true end
            env.makefolder = function() error("Unexpected folder") end
            env.readfile = function(path) return disk[path] end
            env.writefile = function(path, text) disk[path] = text end
        end
        cache[path] = luau.load(fs.readFile(path), { environment = env, debugName = path })()
        return cache[path]
    end
    local config = load("src/core/Config.lua").new(player.UserId)
    -- Modules can be loaded before Roblox supplies the player on arrival.
    local travel = load("src/core/TravelState.lua")
    services.Players.LocalPlayer = player
    local scanner = load("src/core/Scanner.lua").new()
    local notices = {}
    local app = { Config = config, State = config:Load(config.Active), Scanner = scanner,
        Toasts = { Push = function(_, reason) table.insert(notices, reason) end }, Window = {},
        notices = notices, launches = 0,
        Player = player, teleport = teleport, game = game }
    function app.QueueRelaunch() app.launches += 1 end
    function app.Window:SuspendGraphics(value) self.suspended = value end
    load("src/core/Booths.lua").readyListings = function()
        return {}, { ready = 1, total = 1, complete = true, owners = { stall = 1 } }
    end
    app.Window.Dirty, app.warning = travel.restore(app)
    scanner:setState(app.State)
    app.disconnect = travel.bind(app)
    return app
end

local normal, pro = constants.PlaceIds.Normal, constants.PlaceIds.Pro
local phases = roblox.Enum.TeleportState
local function depart(app, place)
    app.Player.OnTeleport.fire(phases.Started, place)
    assert(app.Window.suspended)
    assert(app.Scanner:cycle().blocked)
    app.Player.OnTeleport.fire(phases.InProgress, place)
end
local function paused(app)
    assert(not app.State.AutoBuy and not app.State.HopEnabled)
end
local a = open("a", normal)
paused(a)
assert(not a.AutoExecute)
a.State.AutoBuy, a.State.HopEnabled = true, true
assert(a.Config:Save("Watch", a.State))
a.State.Mode = "Single"
a.State.Single = { name = "Cat", class = "Pet", maxGems = 25000 }
a.State.Items = { { name = "Egg", maxGems = 10000, enabled = false }, a.State.Single }
a.State.Reserve, a.State.SessionCap = 100000, 50000
a.State.HopCooldown, a.State.HopDelay = 17, 7
a.Window.Dirty, a.LowDetail = true, true
assert(a.Scanner.session:reserve(20000))
assert(a.Scanner.session:settle(true, 150000))
local saved = assert(disk[a.Config.Path])
depart(a, pro)
assert(a.launches == 0)
-- Exercise the previous UI transfer format on the first change.
local legacy = serde.decode("json", transfer)
legacy.autoExecute = nil
legacy.state.SellEnabled, legacy.state.SellItems = nil, nil
assert(not legacy.state.Single.maxGems)
legacy.state.Single.maxGems = 50000
legacy.state.LowDetail = nil
legacy.state.IncludeWatchlist = nil
legacy.state.HopScanInterval = 45
transfer = serde.encode("json", legacy)
local b = open("b", pro)
assert(not b.AutoExecute and not b.State.SellEnabled and #b.State.SellItems == 0)
assert(not b.warning and b.State.AutoBuy and b.State.HopEnabled)
assert(b.Config.Active == "Watch" and b.Window.Dirty and b.LowDetail and b.State.LowDetail)
assert(b.State.Mode == "Single" and b.State.Single.maxGems == 25000 and b.State.Single == b.State.Items[2])
assert(b.State.IncludeWatchlist == false, "legacy sessions retain their target-only scope")
assert(b.State.Items[1].name == "Egg" and not b.State.Items[1].enabled)
assert(b.State.Reserve == 100000 and b.State.SessionCap == 50000)
assert(b.State.HopCooldown == 10 and b.State.HopDelay == 7 and b.State.HopScanInterval == nil)
assert(b.Scanner.sessionSpend == 20000 and b.Scanner.session:balance(150000) == 130000)
assert(b.Scanner.state == b.State and disk[b.Config.Path] == saved)
assert(b.Scanner.session:reserve(10000) and b.Scanner.session:settle(true, 130000))
b.State.AutoBuy = false
b.State.IncludeWatchlist = true
b.AutoExecute = true
b.State.SellEnabled = true
b.State.SellItems = { { class = "Egg", name = "Egg", price = 123 } }
depart(b, pro)
b.Player.OnTeleport.fire(phases.InProgress, pro)
assert(b.launches == 1, "duplicate phase must not relaunch twice")
local c = open("c", pro)
assert(c.AutoExecute and c.State.SellEnabled and c.State.SellItems[1].price == 123)
assert(c.State.LowDetail and not c.State.AutoBuy and not c.State.HopEnabled and c.State.ResumeHop and c.Scanner.sessionSpend == 30000)
assert(c.State.IncludeWatchlist)
c.State.IncludeWatchlist = false
c.State.AutoBuy, c.State.HopEnabled = true, false
c.Player.OnTeleport.fire(phases.Started, normal)
assert(c.launches == 0)
c.AutoExecute = false
c.Player.OnTeleport.fire(phases.InProgress, normal)
assert(c.launches == 0)
local d = open("d", normal)
assert(not d.AutoExecute)
assert(d.State.AutoBuy and d.State.SellEnabled and d.State.ResumeHop and not d.State.HopEnabled)
assert(d.Scanner.sessionSpend == 30000)
assert(not d.State.IncludeWatchlist)
paused(open("reopened", normal))
print("Consecutive server changes, independent toggles, unsaved edits and spending passed")

d.State.SellEnabled, d.State.ResumeHop, d.State.HopEnabled = false, false, true
d.AutoExecute = true
d.Player.OnTeleport.fire(phases.Started, normal)
d.Player.OnTeleport.fire(phases.Failed, normal)
assert(d.launches == 0, "a failed start must not leave a launch queued")
d.AutoExecute = false
d.teleport.TeleportInitFailed.fire(d.Player)
assert(#d.notices == 1 and d.notices[1]:find("checking listings", 1, true))
assert(not d.Scanner:cycle().blocked and d.Scanner.idleSince, "failed transfer must resume empty checks")
assert(not d.Window.suspended and not d.Scanner.inTransit and transfer == "")
d.Player.OnTeleport.fire(phases.Started, normal)
d.teleport.TeleportInitFailed.fire(d.Player)
assert(not d.Window.suspended and not d.Scanner.inTransit and transfer == "")
assert(d.State.AutoBuy and d.State.HopEnabled)
assert(#d.notices == 2 and not d.Scanner:cycle().blocked and d.Scanner.idleSince)
depart(d, normal)
local valid = transfer
for _, fixture in ipairs({ { "d", normal }, { "e", pro }, { "e", normal, 999 } }) do
    transfer = valid
    paused(open(table.unpack(fixture)))
    assert(transfer == "")
end
transfer = valid
now += 301
paused(open("e", normal))
now -= 301
local incomplete = http:JSONDecode(valid)
incomplete.state.SessionCap = nil
transfer = http:JSONEncode(incomplete)
paused(open("e", normal))
transfer = "broken"
paused(open("e", normal))
transfer = valid
d.disconnect()
assert(transfer == "" and not d.Player.OnTeleport.fire and not d.teleport.TeleportInitFailed.fire)
print("Failed, stale, misdirected and reused transfers stayed paused")

local e = open("e", normal)
e.State.AutoBuy, e.State.HopEnabled = true, true
depart(e, pro)
local earlier = transfer
assert(e.Scanner.session:reserve(5000))
local pending = open("f", pro)
paused(pending)
assert(pending.Scanner.session.warning)
assert(e.Scanner.session:settle(true, 120000))
transfer = earlier
local changed = open("g", pro)
paused(changed)
assert(changed.Scanner.sessionSpend == 35000)
-- The server menu can bypass Scanner:hopNow and its spending checkpoint.
local menu = open("menu", normal, 77)
menu.State.Mode, menu.State.HopEnabled = "Single", true
menu.State.Single = { name = "Cat", class = "Pet", maxGems = 25000 }
menu.State.Items = { menu.State.Single }
menu.State.HopDelay = 7
assert(menu.Config:Save("Menu", menu.State))
assert(menu.Scanner.session:reserve(5000) and menu.Scanner.session:settle(true, 45000))
assert(menu.Scanner.session:balance(40000) == 40000 and menu.Scanner.session.ceiling == nil)
depart(menu, normal)
local arrived = open("arrived", normal, 77)
assert(arrived.State.HopEnabled and not arrived.State.AutoBuy and not arrived.warning, "menu lost Auto Hop after balance settled")
assert(arrived.Scanner.sessionSpend == 5000 and arrived.State.HopDelay == 7)
now += 1801
arrived.Player.OnTeleport.fire(phases.RequestedFromServer, pro)
arrived.Player.OnTeleport.fire(phases.WaitingForServer, pro)
arrived.Player.OnTeleport.fire(phases.Started, 0)
arrived.Player.OnTeleport.fire(phases.InProgress, nil)
local switched = open("switched", pro, 77)
assert(switched.State.HopEnabled and not switched.State.AutoBuy and switched.Scanner.sessionSpend == 5000)
switched.Player.OnTeleport.fire(phases.Started, normal)
switched.Player.OnTeleport.fire(phases.InProgress, 0)
assert(open("return", normal, 77).State.HopEnabled)
assert(transfer == "")
local cleared = open("cleared", normal, 77)
paused(cleared)
assert(not cleared.warning, "a consumed transfer should not cause a warning on reload")
transfer = "{broken"
local invalid = open("invalid", normal, 77)
paused(invalid)
assert(invalid.warning and transfer == "", "invalid transfer data should warn once and be cleared")
transfer = nil
do
    local combined = open("combined", normal, 96)
    combined.State.Mode = "List"
    combined.State.Items = { { class = "Egg", name = "Egg", maxGems = 50 } }
    combined.State.AutoBuy, combined.State.SellEnabled, combined.State.ResumeHop = true, true, true
    assert(combined.Config:Save("Combined", combined.State))
    local fresh = open("restart-combined", normal, 96)
    assert(fresh.State.AutoBuy and not fresh.State.HopEnabled and not fresh.State.SellEnabled)
    combined.State.SellItems = { { class = "Misc", name = "Hot Cocoa", price = 32500 } }
    assert(combined.Config:Save("Combined", combined.State))
    local both = open("restart-both", normal, 96)
    assert(both.State.AutoBuy and both.State.SellEnabled and both.State.ResumeHop and not both.State.HopEnabled)

    combined.State.Items = {}
    assert(combined.Config:Save("Combined", combined.State))
    local missingBuy = open("missing-buy-rule", normal, 96)
    assert(missingBuy.State.SellEnabled and not missingBuy.State.AutoBuy and not missingBuy.State.HopEnabled)
    assert(missingBuy.warning:find("Auto buy paused"))

    local seller = open("seller", normal, 99)
    seller.State.Items = {}
    seller.State.SellItems = combined.State.SellItems
    seller.State.SellEnabled = true
    assert(seller.Config:Save("Sell only", seller.State))
    local resumed = open("seller-restart", normal, 99)
    assert(resumed.State.SellEnabled and not resumed.State.AutoBuy and not resumed.State.HopEnabled)
    assert(not resumed.warning and resumed.State.SellItems[1].price == 32500)
    assert(not open("other-seller", normal, 100).State.SellEnabled)
    transfer = ""
    assert(not open("cleared-seller", normal, 99).State.SellEnabled)
    transfer = nil
    assert(resumed.Scanner.session:reserve(10))
    assert(not open("pending-seller", normal, 99).State.SellEnabled)
    assert(resumed.Scanner.session:settle(true, 100))
    resumed.State.SellItems[1].enabled = false
    assert(resumed.Config:Save("Sell only", resumed.State))
    assert(not open("disabled-rule", normal, 99).State.SellEnabled)

    local restart = open("before-restart", normal, 97)
    restart.State.Mode = "List"
    restart.State.Items = { { class = "Egg", name = "Egg", maxGems = 50 } }
    restart.State.AutoBuy, restart.State.HopEnabled = true, true
    assert(restart.Config:Save("Restart", restart.State))
    local nextLaunch = open("restart", normal, 97)
    assert(nextLaunch.State.AutoBuy and nextLaunch.State.HopEnabled and not nextLaunch.State.SellEnabled)
    assert(not nextLaunch.warning and not nextLaunch.AutoExecute)
    assert(nextLaunch.Config:SaveStartup(true))
    assert(open("remember-setting", normal, 97).AutoExecute)
    assert(not open("other-setting", normal, 98).AutoExecute)
    assert(nextLaunch.Scanner.session:reserve(10))
    paused(open("pending-restart", normal, 97))
    paused(open("other-account", normal, 98))
    assert(nextLaunch.Scanner.session:settle(true, 100))
    nextLaunch.State.SessionCap = 1000
    assert(nextLaunch.Config:Save("Restart", nextLaunch.State))
    assert(nextLaunch.Scanner.session:reserve(990) and nextLaunch.Scanner.session:settle(true, 2000))
    paused(open("at-cap", normal, 97))
    nextLaunch.State.SessionCap = 0
    nextLaunch.State.Items = {}
    assert(nextLaunch.Config:Save("Restart", nextLaunch.State))
    paused(open("empty-restart", normal, 97))
end
local fresh = open("fresh", normal, 77)
assert(fresh.State.HopEnabled and not fresh.State.AutoBuy and not fresh.State.SellEnabled)
assert(fresh.Config.Profiles.Menu.HopEnabled, "startup should preserve the saved preset")
assert(not fresh.warning and not fresh.Window.Dirty, "a fresh launch should be quiet")
fresh.State.HopEnabled = true
fresh.Player.OnTeleport.fire(phases.RequestedFromServer, normal)
assert(transfer ~= "" and fresh.Scanner.inTransit)
fresh.Player.OnTeleport.fire(phases.Failed, normal)
fresh.Player.OnTeleport.fire(phases.InProgress, 0)
assert(transfer == "" and not fresh.Scanner.inTransit)
fresh.Player.OnTeleport.fire(phases.WaitingForServer, normal)
assert(transfer ~= "" and fresh.Scanner.inTransit)
fresh.Player.OnTeleport.fire(phases.InProgress, 123)
assert(transfer == "" and not fresh.Scanner.inTransit and fresh.Window.suspended)
fresh.Player.OnTeleport.fire(phases.Failed, 123)
assert(not fresh.Window.suspended)
paused(open("unsupported", normal, 77))
print("Manual server changes, settled balances, missing IDs and fresh starts passed")

local empty = open("empty", normal, 84, true)
empty.State.AutoBuy, empty.State.HopEnabled = true, true
depart(empty, normal)
local guarded = open("empty2", normal, 84, true)
assert(not guarded.warning and guarded.State.AutoBuy and not guarded.State.HopEnabled)
local memory = open("h", normal, 84, true)
memory.State.Mode = "Single"
memory.State.Single = { tier = "Titanic", class = "Pet", finish = "Normal", maxGems = 100 }
memory.State.Items = { memory.State.Single }
memory.State.AutoBuy, memory.State.HopEnabled = true, true
assert(memory.Scanner.session:reserve(800) and memory.Scanner.session:settle(true, 1000))
depart(memory, normal)
local continued = open("i", normal, 84, true)
assert(continued.State.AutoBuy and continued.State.HopEnabled and continued.State.Single.tier == "Titanic")
assert(continued.Scanner.sessionSpend == 800 and continued.Scanner.session.ceiling == 200)
print("Pending outcomes, newer accounting and in-memory continuity passed")

-- An explicit public destination may still return us to the original instance.
local function server(id, playing)
    return { id = id, playing = playing, maxPlayers = 10 }
end
local same = open("here", pro, 91)
same.State.Mode, same.State.Single = "List", nil
same.State.HopEnabled, same.State.AutoBuy = true, true
same.State.HopDelay, same.State.HopCooldown = 7, 10
same.State.Items = { { name = "Cat", class = "Pet", maxGems = 2000 } }
same.State.SessionCap, same.State.Reserve = 9000, 1000
assert(same.Scanner.session:reserve(1000) and same.Scanner.session:settle(true, 18000))
same.game.servers = { server("here", 4), server("full", 10), {}, server("", 2) }
assert(not same.Scanner:hopNow() and not same.teleport.target and same.State.HopEnabled)
same.game.offline = true
assert(not same.Scanner:hopNow() and not same.teleport.target and same.State.HopEnabled)
same.game.offline = false
table.insert(same.game.servers, server("first", 7))
assert(same.Scanner:hopNow())
assert(same.teleport.target == "first")
now += 35
same.Player.OnTeleport.fire(phases.InProgress, pro)
local outbound = transfer
paused(open("here", pro, 92))
transfer = outbound
paused(open("here", normal, 91))
transfer = outbound
local retry = open("here", pro, 91)
assert(retry.State.HopEnabled and retry.State.AutoBuy and retry.warning:find("Same server", 1, true))
assert(retry.Scanner.sessionSpend == 1000 and retry.State.SessionCap == 9000 and retry.State.Reserve == 1000)
assert(transfer == "")
retry.game.servers = { server("first", 6), server("here", 3), server("second", 9) }
retry.Scanner:cycle()
retry.Scanner.idleSince -= 8
retry.Scanner:cycle()
assert(not retry.teleport.target, "respect cooldown after returning to the same server")
retry.Scanner.lastHop -= 11
retry.Scanner:cycle()
assert(retry.teleport.target == "second" and retry.Scanner.inTransit)
local different = open("second", pro, 91)
assert(different.State.HopEnabled and not different.warning and different.Scanner.sessionSpend == 1000)
paused(open("second", pro, 91))
different.game.servers = { server("third", 2) }
assert(different.Scanner:hopNow())
different.teleport.TeleportInitFailed.fire(different.Player)
assert(not different.Scanner.plazaRequest and not different.Scanner.inTransit)
depart(different, pro)
paused(open("second", pro, 91))
transfer = nil
local start = open("cycle-a", normal, 719)
start.State.Items = { { class = "Egg", name = "Egg", maxGems = 100 } }
start.State.SellItems = { { class = "Egg", name = "Egg", price = 120 } }
start.State.AutoBuy, start.State.CycleEnabled, start.State.HopEnabled = true, true, true
start.CycleDeadline = now + 3600
assert(start.Config:Save("Cycle", start.State))
depart(start, pro)
now += 35
local buy = open("cycle-b", pro, 719)
assert(buy.State.CycleEnabled and buy.State.AutoBuy and buy.State.HopEnabled and buy.CycleDeadline == start.CycleDeadline)
buy.State.AutoBuy, buy.State.HopEnabled, buy.State.SellEnabled, buy.State.ResumeHop = false, false, true, true
buy.CycleDeadline = now + 3600
depart(buy, normal)
now += 10
local selling = open("cycle-c", normal, 719)
assert(selling.State.SellEnabled and selling.State.ResumeHop and not selling.State.HopEnabled)
assert(selling.State.CycleEnabled and not selling.State.AutoBuy and selling.CycleDeadline == buy.CycleDeadline)
transfer = nil
local fresh = open("cycle-d", normal, 719)
assert(fresh.State.CycleEnabled and fresh.State.AutoBuy and fresh.State.HopEnabled and fresh.CycleDeadline == now + 3600)
fresh.State.CycleEnabled, fresh.State.BalanceCycle = false, true
fresh.State.AutoBuy, fresh.State.HopEnabled = false, false
fresh.State.SellEnabled, fresh.State.ResumeHop = true, true
fresh.LastSaleAt = now - 240
fresh.State.NoSaleMinutes = 11
depart(fresh, pro)
now += 40
local sale = open("cycle-e", pro, 719)
assert(sale.State.BalanceCycle and sale.State.SellEnabled and not sale.State.HopEnabled)
assert(sale.State.NoSaleMinutes == 11 and sale.State.ResumeHop and sale.LastSaleAt == now - 280)
assert(not sale.CycleDeadline)
sale.State.SellEnabled, sale.State.AutoBuy, sale.State.HopEnabled = false, true, true
sale.Scanner.waitForSpend = true
depart(sale, normal)
local early = open("cycle-f", normal, 719)
assert(early.State.BalanceCycle and early.State.AutoBuy and early.State.HopEnabled and early.Scanner.waitForSpend)
print("Explicit public destinations, same-server retries, cooldown and spending continuity passed")
