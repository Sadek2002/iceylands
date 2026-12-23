-- Deterministic wallet, storage and suspension tests. No external actions.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")
local disk, modules, workers = {}, {}, {}
local user, now, clock = 101, 100000, 10
local failWrite, unavailable = false, false
local http = {
    JSONEncode = function(_, value) return serde.encode("json", value) end,
    JSONDecode = function(_, value) return serde.decode("json", value) end,
}
local function load(path)
    if modules[path] then return modules[path] end
    local env = {
        _G = { IceylandsLoader = { LoadModule = load } },
        game = { GetService = function(_, name)
            if name == "Players" then return { LocalPlayer = { UserId = user } } end
            assert(name == "HttpService", name)
            return http
        end },
        os = { clock = function() return clock end, time = function() return now end },
        task = {
            spawn = function(fn)
                local worker = coroutine.create(fn)
                table.insert(workers, worker)
                assert(coroutine.resume(worker))
            end,
            wait = coroutine.yield,
        },
        isfile = function(path) assert(not unavailable) return disk[path] ~= nil end,
        readfile = function(path) return disk[path] end,
        isfolder = function() return true end,
        makefolder = function() error("Unexpected folder") end,
        writefile = function(path, text)
            assert(not failWrite)
            disk[path] = text
        end,
    }
    modules[path] = luau.load(fs.readFile(path), { environment = env, debugName = path })()
    return modules[path]
end
local Wallet = load("src/core/Wallet.lua")
local Booths = load("src/core/Booths.lua")
local Purchase = load("src/core/Purchase.lua")
local Scanner = load("src/core/Scanner.lua")
local function offer(id, cost)
    return { uid = id, id = "Cat", amount = 1, diamondCost = cost }
end
local rows, balance, charges, hops, outcome, suspend
local function readRows() return rows end
Booths.readyListings = readRows
Wallet.read = function() return balance end
Purchase.purchase = function()
    charges += 1
    if suspend then coroutine.yield() end
    if outcome == "throw" then error("Interrupted") end
    return outcome
end
Purchase.hop = function() hops += 1 return true end
local function settings()
    return { Mode = "List", Items = { { name = "Cat", maxGems = 100 } },
        AutoBuy = true, HopEnabled = false, MaxTriesPerListing = 2,
        Reserve = 30, SessionCap = 0, HopScanInterval = 10, HopDelay = 2, HopCooldown = 5 }
end
local function fresh()
    table.clear(disk)
    user, now, clock = 101, 100000, 10
    failWrite, unavailable = false, false
    rows, balance, charges, hops = { offer("a", 40) }, 100, 0, 0
    outcome, suspend = true, false
    local scanner = Scanner.new()
    scanner:setState(settings())
    return scanner
end
local function pending(scanner)
    suspend = true
    local thread = coroutine.create(function() return scanner:cycle() end)
    assert(coroutine.resume(thread))
    assert(coroutine.status(thread) == "suspended")
    return thread
end
for _, bad in ipairs({ 0, -1, 0/0, math.huge, 1.5, 2^53, "3" }) do
    assert(not Wallet.canSpend(100, bad, 0, 0, 0))
    assert(not Wallet.cost(1, bad) and not Wallet.cost(bad, 1))
end
assert(not Wallet.canSpend(0/0, 1, 0, 0, 0))
assert(not Wallet.canSpend(100, 1, 0, 0, -1))
assert(not Wallet.cost(2^52, 2))
assert(Purchase.outcome(true, true) == true)
assert(Purchase.outcome(true, false) == false)
assert(Purchase.outcome(true, nil) == nil and Purchase.outcome(true, {}) == nil)
assert(Purchase.outcome(false, "timeout") == nil)

local scanner = fresh()
rows[2] = offer("b", 40)
local result = scanner:cycle()
assert(charges == 1 and result.sessionSpend == 40 and result.budgetDenied == 1)
assert(scanner:cycle().purchases == 0, "delayed wallet refresh")
local reopened = Scanner.new()
reopened:setState(settings())
assert(reopened.sessionSpend == 40 and reopened:cycle().purchases == 0)
balance = 60
assert(reopened:cycle().purchases == 0)
balance = 70
assert(reopened:cycle().purchases == 1, "exact reserve")
scanner = fresh()
rows[2] = offer("b", 30)
local reduced = pending(scanner)
balance = 35
assert(coroutine.resume(reduced) and coroutine.status(reduced) == "dead")
assert(charges == 1, "external balance decrease during a charge")
scanner = fresh()
balance = 5
for _ = 1, 3 do
    result = scanner:cycle()
    assert(result.budgetDenied == 1 and result.eligible == 0)
end
assert(not scanner.attempts.a and charges == 0)
balance = 100
assert(scanner:cycle().purchases == 1)
scanner = fresh()
rows = { offer("a", -10), offer("b", 0/0), offer("c", 2) }
rows[3].amount = 0
assert(scanner:cycle().invalid == 3 and charges == 0)
scanner = fresh()
balance = nil
assert(scanner:cycle().blocked and charges == 0)
outcome, balance = false, 100
assert(scanner:cycle().purchases == 0 and scanner.sessionSpend == 0)
assert(scanner:cycle().purchases == 0 and charges == 1)
clock += 9
scanner:cycle()
assert(scanner:cycle().exhausted == 1 and charges == 2)
print("Whole amounts, projected reserve, retries and denial accounting passed")

scanner = fresh()
scanner.state.SessionCap = 50
local work = pending(scanner)
assert(scanner:cycle().blocked and not scanner:hopNow() and not scanner:resetSession())
assert(Scanner.new().session.warning, "pending record survives interruption")
assert(coroutine.resume(work))
assert(charges == 1 and scanner.sessionSpend == 40 and not scanner.busy)
balance = 1000
assert(scanner:cycle().purchases == 0)
for _, action in ipairs({ "stop", "replace" }) do
    scanner = fresh()
    rows[2] = offer("b", 20)
    work = pending(scanner)
    if action == "stop" then scanner:stop() else scanner:setState(settings()) end
    assert(coroutine.resume(work))
    assert(coroutine.status(work) == "dead" and scanner.sessionSpend == 40 and charges == 1)
    if action == "stop" then assert(scanner:cycle().blocked) end
end
scanner = fresh()
Booths.readyListings = function() error("Synthetic failure") end
assert(not pcall(scanner.cycle, scanner) and not scanner.busy)
Booths.readyListings = readRows
rows = {}
scanner:start()
local old = workers[#workers]
scanner:stop()
scanner:start()
assert(coroutine.resume(old) and coroutine.status(old) == "dead")
scanner:stop()
print("Overlap, accounting after cancellation, restart and error cleanup passed")

for _, unknown in ipairs({ "throw", "unexpected" }) do
    scanner = fresh()
    outcome = unknown
    assert(scanner:cycle().blocked and scanner.sessionSpend == 0)
    assert(scanner:cycle().blocked and charges == 1)
    now += 3600
    reopened = Scanner.new()
    reopened:setState(settings())
    assert(reopened:cycle().blocked and not reopened:resetSession())
    reopened.state.AutoBuy = false
    assert(reopened:resetSession() and not Scanner.new().session.warning)
end
scanner = fresh()
scanner.session.files = false
scanner.state.SessionCap = 50
assert(scanner:cycle().blocked and charges == 0)
scanner = fresh()
failWrite = true
assert(scanner:cycle().blocked and charges == 0)
scanner = fresh()
work = pending(scanner)
failWrite = true
assert(coroutine.resume(work))
assert(scanner.sessionSpend == 40 and scanner:cycle().blocked and charges == 1)
assert(Scanner.new().session.warning)
scanner = fresh()
scanner:cycle()
user = 102
assert(Scanner.new().sessionSpend == 0)
user = 101
assert(Scanner.new().sessionSpend == 40)
now += 1801
assert(Scanner.new().sessionSpend == 0)
disk[scanner.session.path] = "{broken"
assert(Scanner.new().session.warning)
unavailable = true
assert(Scanner.new().session.warning)
scanner = fresh()
disk[load("src/shared/Constants.lua").SessionFile] = "90"
assert(Scanner.new().session.warning)
print("Unconfirmed outcomes, interrupted writes, expiry and account isolation passed")

scanner = fresh()
scanner.state.Items = {}
scanner.state.HopEnabled = true
assert(scanner:cycle().scanned == 0 and not scanner.idleSince)
scanner = fresh()
rows = {}
scanner.state.HopEnabled = true
scanner:cycle()
clock += 9
scanner:cycle()
assert(hops == 0 and not scanner.pendingHop)
clock += 1
scanner:cycle()
assert(scanner.pendingHop == clock + 2)
scanner:setState(settings())
clock += 3
scanner:cycle()
assert(not scanner.pendingHop and hops == 0)
scanner.state.HopEnabled = true
scanner:cycle()
clock += 10
scanner:cycle()
clock += 2
scanner:cycle()
assert(hops == 1)
scanner = fresh()
scanner.state.Items = { { name = "at", partial = true, maxGems = 100 } }
assert(scanner:cycle().purchases == 0 and charges == 0)
scanner.state.AutoBuy = false
assert(scanner:cycle().eligible == 1)
print("Idle duration, invalidation and manual-only partial rules passed")
