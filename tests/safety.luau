-- Deterministic wallet, storage and suspension tests. No external actions.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")
local disk, modules, workers = {}, {}, {}
local waits = {}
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
                local ok, delay = coroutine.resume(worker)
                assert(ok, delay)
                waits[worker] = delay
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
local Plaza = load("src/core/Plaza.lua")
Plaza.find = function() return "other" end
Plaza.join = function() hops += 1 return true end
Purchase.terminalSearch = function() return true, nil end
local function settings()
    return { Mode = "List", Items = { { name = "Cat", maxGems = 100 } },
        AutoBuy = true, HopEnabled = false, MaxTriesPerListing = 2,
        Reserve = 30, SessionCap = 0, HopDelay = 12, HopCooldown = 5 }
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
clock += 8
scanner:cycle()
assert(hops == 0 and not scanner.pendingHop)
clock += 2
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

-- Step the real worker with a simulated clock. No server calls or wall-clock sleeps.
for _, interval in ipairs({ 0.5, 1.5, 30 }) do
    scanner = fresh()
    rows = {}
    local state = scanner.state
    state.ScanInterval, state.HopDelay, state.HopCooldown = interval, 7, 10
    state.AutoBuy, state.HopEnabled = false, true
    local start = clock
    scanner:start()
    local worker = workers[#workers]
    local function advanceTo(seconds, expected)
        while clock - start < seconds do
            local waitTime = assert(waits[worker])
            assert(waitTime == 0.5 and clock + waitTime <= start + seconds, "deadline skipped")
            assert(hops == expected - 1, "early attempt")
            clock += waitTime
            local ok, nextWait = coroutine.resume(worker)
            assert(ok, nextWait)
            waits[worker] = nextWait
        end
        assert(hops == expected and charges == 0)
    end
    advanceTo(7, 1)
    advanceTo(17, 2)
    scanner:stop()
end
print("Seven-second wait with 0.5s, 1.5s and 30s scan intervals passed")

-- A target arriving at the deadline cancels the hop in either mode.
for _, mode in ipairs({ "Single", "List" }) do
    for _, autoBuy in ipairs({ true, false }) do
        scanner = fresh()
        local state = scanner.state
        state.AutoBuy, state.HopEnabled, state.HopDelay = autoBuy, true, 7
        state.Mode = mode
        state.Single = { name = "Cat", class = "Pet", maxGems = 100 }
        state.Items = { { name = "Other", maxGems = 10 }, state.Single }
        local wrong = offer("wrong", 1)
        wrong.className = "Egg"
        local expensive = offer("above cap", 101)
        expensive.className = "Pet"
        rows = { wrong, expensive }
        scanner:cycle()
        clock += 4
        scanner:cycle()
        assert(scanner.pendingHop == clock + 3)
        local match = offer("match", 90)
        match.className = "Pet"
        rows[2] = match
        clock += 3
        local found = scanner:cycle()
        assert(found.present and not scanner.pendingHop and not scanner.idleSince)
        clock += 30
        scanner:cycle()
        assert(not scanner.idleSince and hops == 0 and charges == 0)
        rows[2] = nil
        scanner:cycle()
        clock += 6.5
        scanner:cycle()
        assert(hops == 0)
        clock += 0.5
        scanner:cycle()
        assert(hops == 1 and charges == 0)
    end
end
print("Presence, category, budget, last-second cancellation and full restart passed")

-- Listing removal by another shopper is observed on the existing worker.
scanner = fresh()
scanner.state.ScanInterval, scanner.state.HopDelay = 30, 7
scanner.state.AutoBuy, scanner.state.HopEnabled = false, true
rows = { offer("first", 10), offer("second", 20) }
scanner:start()
local observer = workers[#workers]
local function tick()
    assert(waits[observer] == 0.5)
    clock += 0.5
    local ok, delay = coroutine.resume(observer)
    assert(ok, delay)
    waits[observer] = delay
end
table.remove(rows)
for _ = 1, 20 do tick() end
assert(hops == 0 and not scanner.idleSince)
rows = {}
tick()
assert(scanner.idleSince == clock)
for _ = 1, 13 do tick() end
assert(hops == 0)
rows = { offer("new", 25) }
tick()
assert(hops == 0 and not scanner.pendingHop and not scanner.idleSince)
rows = {}
tick()
for _ = 1, 14 do tick() end
assert(hops == 1 and charges == 0)
scanner:stop()
print("Half-second availability checks and last listing removal passed")

-- Same list, two qualifying listings and one above the cap. A purchase
-- response cannot start the timer until the next scan confirms removal.
for _, autoBuy in ipairs({ false, true }) do
    scanner = fresh()
    scanner.state.AutoBuy, scanner.state.HopEnabled, scanner.state.HopDelay = autoBuy, true, 7
    rows = { offer("first", 10), offer("second", 20), offer("too high", 101) }
    local found = scanner:cycle()
    assert(found.present and found.eligible == 2 and not scanner.idleSince)
    assert(charges == (if autoBuy then 2 else 0))
    assert(scanner.sessionSpend == (if autoBuy then 30 else 0))
    if not autoBuy then
        clock += 8
        table.remove(rows, 1)
        scanner:cycle()
        assert(not scanner.idleSince and hops == 0 and charges == 0)
    end
    rows = { offer("too high", 101) }
    clock += 0.5
    assert(not scanner:cycle().present and scanner.idleSince == clock)
    clock += 6.5
    scanner:cycle()
    assert(hops == 0)
    clock += 0.5
    scanner:cycle()
    assert(hops == 1 and charges == (if autoBuy then 2 else 0))
end
print("Manual and automatic batches with an overpriced listing left behind passed")

-- An enabled watchlist match arriving at the deadline holds a Single Item
-- search here. Turning inclusion off must leave the selected target alone.
scanner = fresh()
local combined = scanner.state
combined.Mode, combined.Single = "Single", { name = "Dog", maxGems = 50 }
combined.AutoBuy, combined.HopEnabled, combined.IncludeWatchlist = false, true, true
combined.HopDelay = 7
rows = {}
scanner:cycle()
clock += 4
scanner:cycle()
assert(scanner.pendingHop)
rows = { offer("list-only", 30) }
clock += 3
assert(scanner:cycle().present and not scanner.pendingHop and hops == 0 and charges == 0)
clock += 10
assert(scanner:cycle().present and hops == 0)
combined.IncludeWatchlist = false
scanner:setState(combined)
assert(not scanner:cycle().present)
clock += 7
scanner:cycle()
assert(hops == 1 and combined.Single.name == "Dog")

-- Resolve overlaps once, with the tightest cap and the same session ledger.
scanner = fresh()
local s = scanner.state
s.Mode, s.IncludeWatchlist = "Single", true
s.Single = { name = "Cat", maxGems = 30 }
s.Items = { { name = "Cat", maxGems = 60 }, { name = "Other", maxGems = 10 } }
assert(not scanner:cycle().present and charges == 0)
s.Single.maxGems, s.Items[1].maxGems = 60, 30
assert(not scanner:cycle().present and charges == 0)
rows[1].diamondCost = 30
rows[2] = { uid = "other", id = "Other", amount = 1, diamondCost = 10 }
result = scanner:cycle()
assert(charges == 2 and result.purchases == 2 and result.sessionSpend == 40)
s.Items[2].enabled = false
assert(not Booths.ruleMatch(s, rows[2]))
s.Items[2] = { name = "Oth", maxGems = 10, partial = true }
assert(not Booths.ruleMatch(s, rows[2]))
s.AutoBuy = false
assert(Booths.ruleMatch(s, rows[2]) == s.Items[2])
s.Single = nil
assert(not scanner:cycle().present, "a watchlist cannot replace the required Single target")
print("Combined target and watchlist, cancellation, overlap and partial restrictions passed")

-- An aborted transfer returns to ordinary checks and respects the retry cooldown.
scanner = fresh()
rows = {}
scanner.state.HopEnabled, scanner.state.HopDelay, scanner.state.HopCooldown = true, 7, 10
scanner:cycle()
clock += 7
scanner:cycle()
assert(hops == 1)
scanner:setInTransit(true)
assert(scanner:cycle().blocked)
scanner:setInTransit(false)
scanner:cycle()
clock += 7
scanner:cycle()
assert(hops == 1)
clock += 3
scanner:cycle()
assert(hops == 2)
print("Failed transfer retry after cooldown passed")

-- Stop and late matches take precedence over a delayed public server lookup.
for _, stop in ipairs({ true, false }) do
    scanner = fresh()
    rows = {}
    scanner.state.HopEnabled = true
    scanner:cycle()
    clock += scanner.state.HopDelay
    Plaza.find = function()
        coroutine.yield()
        return "another"
    end
    local thread = coroutine.create(function() scanner:cycle() end)
    assert(coroutine.resume(thread) and coroutine.status(thread) == "suspended")
    if stop then
        scanner.state.HopEnabled = false
        scanner:setState(scanner.state)
    else
        rows = { offer("late", 40) }
    end
    assert(coroutine.resume(thread) and coroutine.status(thread) == "dead")
    assert(hops == 0 and not scanner.plazaRequest and not scanner.busy)
    if not stop then assert(scanner:cycle().purchases == 1) end
end
print("Stop and late matches during destination lookup passed")
