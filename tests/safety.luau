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
                local ok, delay = coroutine.resume(worker)
                if coroutine.status(worker) == "suspended" then table.insert(workers, worker) end
                assert(ok, delay)
                waits[worker] = delay
                return worker
            end,
            cancel = coroutine.close,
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
local function readRows()
    return rows, { ready = 1, total = 1, complete = true, owners = { stall = 1 } }
end
Booths.readyListings = readRows
Wallet.read = function() return balance end
Purchase.purchase = function()
    charges += 1
    if suspend then coroutine.yield() end
    if outcome == "throw" then error("Interrupted") end
    if outcome == "busy" then return false, "Transaction already in progress!" end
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
    local scanner = Scanner.new(nil, user)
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
assert(select(2, Purchase.outcome(true, false)) == "Purchase declined")
assert(select(2, Purchase.outcome(true, false, "Unable to purchase. That listing has expired!"))
    == "Unable to purchase. That listing has expired!", "server decline reasons pass through")
assert(select(2, Purchase.outcome(true, false, 42)) == "Purchase declined")
assert(select(2, Purchase.outcome(true, false, "   ")) == "Purchase declined")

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
local declines = {}
scanner.notifier = { Push = function(_, _, _, event, _, historyTitle)
    if event == "Purchase declined" then table.insert(declines, historyTitle) end
end }
assert(scanner:cycle().purchases == 0 and scanner.sessionSpend == 0)
assert(scanner:cycle().purchases == 0 and charges == 1)
clock += 9
scanner:cycle()
assert(scanner:cycle().exhausted == 1 and charges == 2)
assert(#declines == 2 and declines[1] == "Purchase declined  •  Cat x1")
assert(declines[2] == "Attempt limit reached  •  Cat x1")
assert(scanner:cycle().exhausted == 1 and #declines == 2, "repeat scans must not spam history")
-- A busy transaction (the buyer's own manual purchase) must not consume a
-- listing attempt; the scanner waits briefly and retries the same offer.
scanner = fresh()
outcome = "busy"
local busyResult = scanner:cycle()
assert(busyResult.purchases == 0 and busyResult.blocked == nil and charges == 1)
assert(not scanner.attempts.a and scanner.sessionSpend == 0, "busy leaves the attempt count alone")
clock += 3
outcome = true
assert(scanner:cycle().purchases == 1 and charges == 2 and scanner.attempts.a == 1)
-- A transient busy response can be free once, never an unlimited retry loop.
scanner = fresh()
outcome = "busy"
assert(scanner:cycle().purchases == 0)
clock += 1
scanner:cycle()
assert(charges == 1, "the two-second wait must be respected")
for _ = 1, 10 do
    clock += 9
    scanner:cycle()
end
assert(charges == 1 + scanner.state.MaxTriesPerListing and scanner:cycle().exhausted == 1)
assert(scanner.session.pending == 0 and scanner.sessionSpend == 0)
scanner = fresh()
outcome = "busy"
local interrupted = pending(scanner)
failWrite = true
local resumed, blocked = coroutine.resume(interrupted)
assert(resumed and blocked.blocked == scanner.session.warning and blocked.blocked)
assert(scanner:cycle().blocked and charges == 1 and Scanner.new().session.warning)

-- A confirmed full stack can remain visible during a booth refresh.
for _, stacked in ipairs({true, false}) do
    scanner = fresh()
    rows = {}
    local receipts = 0
    scanner.notifier = { Push = function(_, _, _, event)
        if event == "Purchases" then receipts += 1 end
    end }
    for i = 1, (stacked and 1 or 8) do
        local row = offer(tostring(i), 5)
        row.sellerUserId, row.amount = 123, stacked and 8 or 1
        table.insert(rows, row)
    end
    local expected = #rows
    table.insert(rows, table.clone(rows[1]))
    local initial = scanner:cycle()
    assert(initial.purchases == expected and initial.sessionSpend == 40)
    clock += 12
    scanner:setState(scanner.state)
    assert(scanner:cycle().purchases == 0 and receipts == expected and charges == expected)
end
scanner = fresh()
rows[1].sellerUserId = 123
rows[2] = offer("a", 10)
rows[2].sellerUserId = 456
assert(scanner:cycle().purchases == 2 and scanner.sessionSpend == 50, "seller-local listing keys are independent")
print("Whole amounts, projected reserve, retries, busy transactions and denial accounting passed")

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
do
    local legacy = load("src/shared/Constants.lua").SessionFile
    local first = Scanner.new()
    first:setState(settings())
    first.state.AutoBuy = false
    assert(first:resetSession())
    first.state.AutoBuy = true
    assert(first:cycle().purchases == 1)
    user = 102
    local second = Scanner.new()
    second:setState(settings())
    second.state.HopEnabled = true
    local updates = 0
    second.onCoverage = function() updates += 1 end
    assert(second:cycle().blocked and second:cycle().blocked)
    assert(updates == 1 and not second.coverage and not second.idleSince,
        "a storage pause must reach the status even before the first booth read")
    second.state.AutoBuy = false
    rows = {}
    second:cycle()
    assert(not second.idleSince and not second.pendingHop, "do not count down to a blocked checkpoint")
    disk[legacy] = nil
    assert(not Scanner.new().session.warning and Scanner.new().sessionSpend == 0)
    user = 101
    assert(Scanner.new().sessionSpend == 40)
end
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
    local shown, beforeCharge
    scanner.onMatches = function(matches)
        shown, beforeCharge = matches, charges
    end
    local found = scanner:cycle()
    assert(beforeCharge == 0 and #shown == 2, "both modes show price matches before any purchase")
    assert(shown[1].offer.uid == "first" and shown[2].offer.uid == "second")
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
    assert(#shown == 0, "an over-cap listing cannot keep an outline")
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
table.insert(combined.Items, combined.Single)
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
rows[1].className = "Pet"
s.Single = { name = "Cat", maxGems = 30 }
s.Items = { { name = "Cat", class = "Pet", maxGems = 60 }, { name = "Other", maxGems = 10 }, s.Single }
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
s.Single = table.clone(s.Single)
assert(not scanner:cycle().present, "a detached Single target cannot supply its own price")
s.Single = nil
assert(not scanner:cycle().present, "a watchlist cannot replace the required Single target")
print("Combined target and watchlist, cancellation, overlap and partial restrictions passed")

-- A saved selection only identifies a watchlist row. Never spend from
-- that identity alone or turn a broken price into an unlimited one.
do
    local probe = fresh()
    local selected, valid = { name = "Cat" }, { name = "Cat", maxGems = 30 }
    local state = probe.state
    state.Mode, state.Single, state.Items = "Single", selected, { selected, valid }
    local function rejectsCap(cap)
        selected.maxGems = cap
        assert(not Booths.ruleMatch(state, rows[1]))
        assert(not probe:cycle().present and charges == 0)
    end
    for _, cap in ipairs({ "100", 0, -1, 40.5, math.huge, 0/0, 2^53, false }) do
        rejectsCap(cap)
    end
    rejectsCap(nil)
    state.Mode, state.Single = "List", nil
    for _, items in ipairs({ { selected, valid }, { valid, selected } }) do
        state.Items = items
        assert(Booths.ruleMatch(state, rows[1]) == valid)
        assert(not probe:cycle().present and charges == 0)
    end
end

-- Personal listings remain in coverage, but never in actionable matches.
for _, autoBuy in ipairs({ false, true }) do
    local probe = fresh()
    probe.state.AutoBuy = autoBuy
    rows = { offer("own", 5), offer("other", 10), offer("other", 10) }
    rows[1].sellerUserId, rows[2].sellerUserId, rows[3].sellerUserId = user, tostring(user), user + 1
    local shown
    probe.onMatches = function(matches) shown = matches end
    local scan = probe:cycle()
    assert(scan.scanned == 3 and #shown == 1 and shown[1].offer == rows[3])
    assert(charges == (if autoBuy then 1 else 0))
    assert(probe.sessionSpend == (if autoBuy then 10 else 0))
    rows[3] = nil
    assert(not probe:cycle().present and #shown == 0)
end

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
    assert(coroutine.resume(workers[#workers]))
    assert(coroutine.resume(thread) and coroutine.status(thread) == "dead")
    assert(hops == 0 and not scanner.plazaRequest and not scanner.busy)
    if not stop then assert(scanner:cycle().purchases == 1) end
end
print("Stop and late matches during destination lookup passed")

-- Switching between partial and complete coverage starts a fresh observation window.
do
    scanner = fresh()
    scanner.state.AutoBuy, scanner.state.HopEnabled, scanner.state.HopDelay = false, true, 7
    rows = {}
    local ready, owner = false, 1
    Booths.readyListings = function()
        return rows, { ready = ready and 1 or 0, total = 1, complete = ready, owners = { stall = owner } }
    end
    Plaza.find = function() return "other" end
    assert(scanner:cycle().incomplete and not scanner.idleSince and scanner.coverage.unreadable)
    clock += 30
    ready = true
    scanner:cycle()
    assert(scanner.idleSince == clock and hops == 0)
    clock += 6.5
    scanner:cycle()
    assert(scanner.pendingHop)
    ready = false
    clock += 0.5
    scanner:cycle()
    assert(hops == 0 and not scanner.idleSince and not scanner.pendingHop)
    rows = { offer("visible", 10) }
    assert(scanner:cycle().present, "a partial pass still reports visible matches")
    ready, rows = true, {}
    scanner:cycle()
    clock += 7
    owner = 2
    scanner:cycle()
    assert(scanner.idleSince == clock and hops == 0)
    clock += 7
    scanner:cycle()
    assert(hops == 1)
end

-- A lower matching maximum applies in either order. The preview limit never limits scans.
for _, reverse in ipairs({ false, true }) do
    scanner = fresh()
    local strict, loose = { name = "Cat", maxGems = 30 }, { name = "Cat", maxGems = 70 }
    strict.rap, loose.rap = 20, 90
    scanner.state.Items = reverse and { strict, loose } or { loose, strict }
    Booths.readyListings = readRows
    assert(not scanner:cycle().present and charges == 0)
    for i = 1, 20 do rows[i] = { id = "Other", amount = 1, diamondCost = 1, uid = tostring(i) } end
    rows[21] = offer("last", 30)
    local result = scanner:cycle()
    assert(#scanner.preview == 8 and result.scanned == 21 and result.purchases == 1 and charges == 1)
    assert(rows[21].rapOverride == 20, "only the matching price rule supplies the RAP override")
    strict.rap = nil
    scanner:cycle()
    assert(rows[21].rapOverride == nil, "clearing an override restores live RAP")
end
print("Coverage resets, replacement owners, cap order and full watchlist scans passed")

-- Both successful lookups require a fresh pass, even after the timer expired.
for _, single in ipairs({ false, true }) do
    for _, arrival in ipairs({ "late", "partial", "clear" }) do
        scanner = fresh()
        scanner.state.HopEnabled, scanner.state.HopDelay = true, 7
        scanner.state.Mode = single and "Single" or "List"
        scanner.state.Single = { name = "Dog", class = "Pet", maxGems = 90 }
        if single then table.insert(scanner.state.Items, scanner.state.Single) end
        scanner.state.IncludeWatchlist = true
        rows = {}
        local ready, lookups = true, 0
        Booths.readyListings = function()
            return rows, { ready = ready and 1 or 0, total = 1, complete = ready, owners = { stall = 1 } }
        end
        local function lookup()
            lookups += 1
            if arrival == "late" then rows = { offer("late", 30) } end
            if arrival == "partial" then ready = false end
        end
        Plaza.find = function() lookup() return "other" end
        Purchase.terminalSearch = function() lookup() return true, { place_id = 1, job_id = "other" } end
        Purchase.joinInstance = function() hops += 1 return true end
        scanner:cycle()
        clock += 7
        scanner:cycle()
        assert(lookups == 1 and hops == (arrival == "clear" and 1 or 0))
        assert(not scanner.idleSince and not scanner.pendingHop)
        if arrival == "late" then assert(scanner:cycle().purchases == 1) end
    end
end
print("Late matches and incomplete final scans cancel both hop routes")

-- Exercise the periodic reader while the exclusive action is suspended.
for _, buying in ipairs({ false, true }) do
    scanner = fresh()
    local reads = 0
    Booths.readyListings = function() reads += 1 return readRows() end
    scanner.state.HopEnabled, scanner.state.HopDelay = true, 7
    scanner.state.AutoBuy, suspend = buying, buying
    if not buying then rows = {} end
    Plaza.find = function() coroutine.yield() return "other" end
    scanner:start()
    local timer = workers[#workers]
    local function step()
        clock += 0.5
        local ok, wait = coroutine.resume(timer)
        assert(ok and wait == 0.5)
    end
    if not buying then
        for _ = 1, 14 do step() end
        rows = { offer("transient", 30) }
    end
    assert(scanner.busy)
    local action = buying and workers[#workers - 1] or workers[#workers]
    local before = reads
    for _ = 1, 4 do step() end
    assert(reads == before + 4 and charges == (buying and 1 or 0))
    rows = {}
    if not buying then assert(coroutine.resume(workers[#workers - 1])) end
    assert(coroutine.resume(action) and coroutine.status(action) == "dead")
    assert(not scanner.busy and not scanner.idleSince and hops == 0)
    scanner:stop()
end
print("Half-second observation during slow actions without duplicate side effects passed")

-- Partial scans can time out on either route. Readable offers still veto the final move.
do
    local ready, total, lookups, late, lost, missingFolder
    Booths.readyListings = function()
        return rows, { ready = ready, total = total, complete = total > 0 and ready == total, owners = {}, missingFolder = missingFolder }
    end
    local function lookup()
        lookups += 1
        if late then
            local stack = offer("last-second", 30)
            stack.amount = 4 -- 30 each matches the 100 cap, even though the total is 120.
            rows = { stack }
        end
        if lost then ready, rows = 0, {} end
    end
    Plaza.find = function() lookup() return "other" end
    Purchase.terminalSearch = function() lookup() return true, { place_id = 1, job_id = "other" } end
    Purchase.joinInstance = function() hops += 1 return true end
    local function startPartial(single, count, claimed)
        scanner = fresh()
        scanner.state.HopEnabled, scanner.state.HopDelay, scanner.state.AutoBuy = true, 7, false
        scanner.state.Mode = single and "Single" or "List"
        scanner.state.Single = { name = "Dog", class = "Pet", maxGems = 90 }
        if single then table.insert(scanner.state.Items, scanner.state.Single) end
        scanner.state.IncludeWatchlist = true
        ready, total, lookups, late, rows = count, claimed, 0, false, {}
        missingFolder, lost = false, false
        if claimed > 0 then rows = { offer("above-cap", 101) } end
    end
    for _, single in ipairs({ false, true }) do
        startPartial(single, 0, 3)
        rows = {}
        scanner:cycle()
        clock += 35
        assert(scanner:cycle().coverage.unreadable and not scanner.idleSince and not scanner.coverage.hopIn)
        assert(hops == 0 and lookups == 0)
        ready, total = 1, 15
        scanner:cycle()
        clock += 35
        assert(scanner:cycle().coverage.unreadable and not scanner.idleSince and lookups == 0)
        ready = 0
        missingFolder, total = true, 0
        scanner:cycle()
        clock += 29.5
        assert(scanner:cycle().coverage.hopIn == 1 and hops == 0)
        clock += 0.5
        scanner:cycle()
        assert(hops == 1 and lookups == 1 and charges == 0)
        startPartial(single, 0, 3)
        missingFolder, total, rows = false, 3, { offer("above-cap", 101) }
        scanner:cycle()
        assert(scanner.idleSince == clock and scanner.coverage.hopIn == 10)
        lost = true
        clock += 10
        scanner:cycle()
        assert(lookups == 1 and hops == 0 and not scanner.idleSince)
        for _, counts in ipairs({ { 0, 3 }, { 2, 3 }, { 0, 0 } }) do
            startPartial(single, counts[1], counts[2])
            for half = 0, 19 do
                local pass = scanner:cycle()
                assert(pass.incomplete and pass.coverage.hopIn == math.ceil(10 - half / 2))
                assert(hops == 0 and lookups == 0)
                clock += 0.5
            end
            scanner:cycle()
            assert(hops == 1 and lookups == 1 and scanner.state.HopEnabled and charges == 0)
        end
        startPartial(single, 1, 15)
        scanner:cycle()
        clock += 10
        late = true
        scanner:cycle()
        assert(lookups == 1 and hops == 0 and not scanner.idleSince)
        clock += 20
        assert(scanner:cycle().present and not scanner.coverage.hopIn and hops == 0)
        late, rows = false, { offer("above-cap", 101) }
        scanner:cycle()
        clock += 9.5
        scanner:cycle()
        assert(hops == 0)
        clock += 0.5
        scanner:cycle()
        assert(hops == 1)
    end
    startPartial(false, 0, 3)
    scanner:cycle()
    clock += 9.5
    ready = 3
    scanner:cycle()
    assert(not scanner.coverage.hopIn and scanner.idleSince == clock)
    clock += 6.5
    scanner:cycle()
    assert(hops == 0)
    clock += 0.5
    scanner:cycle()
    assert(hops == 1)

    startPartial(false, 0, 3)
    scanner.state.HopDelay, scanner.state.HopCooldown, scanner.lastHop = 12, 15, clock
    scanner:cycle()
    clock += 10
    ready = 2
    scanner:cycle()
    assert(hops == 0 and scanner.coverage.hopIn == 5)
    clock += 5
    scanner:cycle()
    assert(hops == 1)
    startPartial(false, 0, 3)
    scanner:cycle()
    clock += 9.5
    scanner.state.HopEnabled = false
    scanner:setState(scanner.state)
    clock += 2
    scanner:cycle()
    assert(hops == 0 and not scanner.idleSince and not scanner.coverage.hopIn)
end
print("Stalled booths time out on both routes with match, stop and cooldown guards intact")

-- A loading screen can show a missing folder or an empty booth container.
-- Neither requires a working trading terminal to leave the plaza.
do
    local missing, stalled, terminals, requests, arriving
    Booths.readyListings = function()
        return rows, { ready = 0, total = 0, complete = false, owners = {}, missingFolder = missing }
    end
    Purchase.terminalSearch = function()
        terminals += 1
        coroutine.yield()
        return true, { place_id = 1, job_id = "late" }
    end
    Plaza.find = function()
        requests += 1
        if stalled then coroutine.yield() end
        if arriving then Booths.readyListings = readRows end
        return "other"
    end
    scanner = fresh()
    scanner.state.HopEnabled, scanner.state.HopDelay = true, 7
    scanner.state.Mode, scanner.state.Single = "Single", scanner.state.Items[1]
    missing, stalled, terminals, requests, rows = true, true, 0, 0, {}
    scanner:cycle()
    clock += 30
    local action = coroutine.create(function() scanner:cycle() end)
    assert(coroutine.resume(action) and scanner.busy and scanner.coverage.hopIn == 0)
    local request = workers[#workers]
    clock += 8
    assert(coroutine.resume(action) and not scanner.busy and scanner.state.HopEnabled)
    assert(coroutine.status(request) == "dead" and hops == 0 and requests == 1 and terminals == 0)

    -- Retry after the normal wait, but cancel if the plaza loads during lookup.
    missing, stalled, arriving = false, false, true
    scanner:cycle()
    clock += 10
    scanner:cycle()
    assert(requests == 2 and terminals == 0 and hops == 0 and not scanner.idleSince)
    scanner:cycle()
    clock += 7
    action = coroutine.create(function() scanner:cycle() end)
    assert(coroutine.resume(action) and scanner.busy and terminals == 1)
    clock += 8
    assert(coroutine.resume(action) and not scanner.busy)
    assert(hops == 1 and requests == 3 and charges == 0)
    Purchase.terminalSearch = function() return true, nil end
    Plaza.find = function() return "other" end
end
print("Loading recovery, timed-out lookups, fresh coverage and retry passed")

-- The offer shows a unit price. Accounting and limits apply to all units together.
do
    Booths.readyListings = readRows
    local quantities = {}
    local function egg(id, count, price)
        return { uid = id, id = "Exclusive Egg 75", className = "Egg", amount = count, diamondCost = price }
    end
    Purchase.purchase = function(listing, quantity)
        table.insert(quantities, quantity or listing.amount)
        return true
    end
    for _, mode in ipairs({ "Single", "List" }) do
        for _, split in ipairs({ false, true }) do
            scanner = fresh()
            quantities = {}
            local state = scanner.state
            local rule = { name = "Exclusive Egg 75", class = "Egg", maxGems = 160e6 }
            state.Mode, state.Single, state.Items, state.IncludeWatchlist = mode, rule, {rule}, true
            state.AutoBuy, state.HopEnabled = false, true
            state.Reserve, state.SessionCap = 100e6, 624e6
            rows = { egg("high", 4, 160e6 + 1) }
            assert(not scanner:cycle().present)
            clock += state.HopDelay
            rows = split and { egg("a", 2, 156e6), egg("b", 2, 156e6) } or { egg("a", 4, 156e6) }
            local found = scanner:cycle()
            assert(found.present and found.eligible == #rows and not scanner.idleSince and hops == 0 and #quantities == 0)
            state.AutoBuy = true
            scanner:setState(state)
            balance = 724e6
            local purchase = scanner:cycle()
            assert(purchase.purchases == #rows and purchase.sessionSpend == 624e6)
            assert(#quantities == #rows and quantities[1] == (split and 2 or 4))
            if split then assert(quantities[2] == 2) end
        end
    end
    for _, limit in ipairs({ "balance", "reserve", "session" }) do
        scanner = fresh()
        quantities = {}
        scanner.state.Items = { { name = "Exclusive Egg 75", class = "Egg", maxGems = 160e6 } }
        scanner.state.Reserve = limit == "reserve" and 100e6 or 0
        scanner.state.SessionCap = limit == "session" and 624e6 - 1 or 0
        balance = limit == "balance" and 624e6 - 1 or 724e6 - 1
        rows = { egg("a", 4, 156e6) }
        local denied = scanner:cycle()
        assert(denied.present and denied.budgetDenied == 1 and #quantities == 0 and denied.sessionSpend == 0)
    end
end
print("Four eggs at 156M each match 160M per item, reserve and record 624M across one or two stacks")
