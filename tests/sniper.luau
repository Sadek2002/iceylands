local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local luau = require("@lune/luau")
local constants = require("../src/shared/Constants")
local catalog = require("../src/shared/Catalog")

local json = {
    JSONDecode = function(_, text) return require("@lune/serde").decode("json", text) end,
    JSONEncode = function(_, value) return require("@lune/serde").encode("json", value) end,
}

local mockGame = {
    GetService = function(_, service) assert(service == "HttpService") return json end,
}
local modules = {
    ["src/shared/Constants.lua"] = constants,
    ["src/shared/Catalog.lua"] = catalog,
}
local function loadModule(path)
    local environment = {
        _G = { IceylandsLoader = { LoadModule = function(key) return assert(modules[key], key) end } },
        game = mockGame,
        Enum = roblox.Enum,
        typeof = roblox.typeof,
        task = task,
    }
    return luau.load(fs.readFile(path), { environment = environment })()
end

-- Wallet budget math (references/modes.md): B covers P+C with B-P-C >= R,
-- and the session cap S+P+C <= L.
modules["src/core/Wallet.lua"] = loadModule("src/core/Wallet.lua")
local Wallet = modules["src/core/Wallet.lua"]
assert(Wallet.canSpend(100, 60, 0, 40, nil)) -- exactly at reserve
assert(not Wallet.canSpend(100, 60, 0, 41, nil)) -- reserve + cost too high
assert(Wallet.canSpend(100, 60, 0, 0, 0)) -- zero reserve and cap are off
assert(Wallet.canSpend(100, 60, 30, 0, 90)) -- cap boundary: S+P+C = 90 <= 90
assert(not Wallet.canSpend(100, 60, 31, 0, 90)) -- cap exceeded by one
assert(Wallet.canSpend(100, 60, 30, 10, 200)) -- reserve and cap both satisfied
assert(not Wallet.canSpend(nil, 5, 0, 0, 0))
assert(not Wallet.canSpend(10, "5", 0, 0, 0))
print("Wallet budget checks passed")

-- Booth normalization and matching (references/catalog.md).
modules["src/core/LiveCatalog.lua"] = loadModule("src/core/LiveCatalog.lua")
modules["src/core/Booths.lua"] = loadModule("src/core/Booths.lua")
local Booths = modules["src/core/Booths.lua"]

-- Live shape with a string class field (an Instance behaves the same way live).
local liveOffer = Booths.normalizeItem({
    _uid = "aaa", Class = "Pet", _data = { id = "123", _am = 3, tn = 4 },
})
assert(liveOffer.uid == "aaa" and liveOffer.id == "123" and liveOffer.amount == 3
    and liveOffer.tier == 4 and liveOffer.className == "Pet")
local broadcastOffer = Booths.normalizeItem({
    uid = "bbb", class = "Egg", data = { id = "9" },
})
assert(broadcastOffer.uid == "bbb" and broadcastOffer.className == "Egg"
    and broadcastOffer.amount == 1 and broadcastOffer.tier == 0)
assert(Booths.normalizeItem("nope") == nil and Booths.normalizeItem({}) == nil)

local function offer(uid, name, className, cost, id)
    return { uid = uid, name = name, className = className, diamondCost = cost, amount = 1, id = id }
end

-- UID rules match only their UID, even when the name differs.
assert(Booths.itemMatch({ uid = "aaa", name = "Inkwell Wisp" }, offer("aaa", "Other", "Pet", 1)))
assert(not Booths.itemMatch({ uid = "aaa" }, offer("bbb", "Inkwell Wisp", "Pet", 1)))
-- Exact name + class.
assert(Booths.itemMatch({ name = "inkwell wisp", class = "Pet" }, offer("x", "Inkwell Wisp", "Pet", 5)))
assert(not Booths.itemMatch({ name = "inkwell wisp", class = "Egg" }, offer("x", "Inkwell Wisp", "Pet", 5)))
assert(not Booths.itemMatch({ name = "inkwell" }, offer("x", "Inkwell Wisp", "Pet", 5))) -- exact only
-- Partial = case-insensitive substring.
assert(Booths.itemMatch({ name = "wisp", partial = true }, offer("x", "Inkwell Wisp", "Pet", 5)))
assert(not Booths.itemMatch({ name = "wisp x" }, offer("x", "Inkwell Wisp", "Pet", 5)))
-- Watchlist names hold the directory id, so offer.id is matched too.
assert(Booths.itemMatch({ name = "exclusive egg 75", class = "Egg" },
    offer("x", "Exclusive Egg 75", "Egg", 160000000, "Exclusive Egg 75")))
assert(Booths.itemMatch({ name = "gourd piggy" }, offer("x", "Gourdy", "Pet", 5, "Gourd Piggy")))
assert(Booths.itemMatch({ name = "gourd", partial = true }, offer("x", "Piggy Bank", "Pet", 5, "Gourd Piggy")))
assert(not Booths.itemMatch({ name = "gourd piggy" }, offer("x", "Gourd Pig", "Pet", 5, "Gourdy")))
assert(not Booths.itemMatch({ name = "x", class = "Pet" }, offer("x", nil, "Pet", 5))) -- unnamed offers
assert(not Booths.itemMatch(nil, offer("x", "a", "Pet", 5)))

-- ruleMatch skips disabled rules and returns the first enabled match.
local ruleState = { Items = {
    { name = "Dog", maxGems = 5, enabled = false },
    { name = "Wisp", maxGems = 1000, partial = true, enabled = true },
} }
assert(Booths.ruleMatch(ruleState, offer("x", "Inkwell Wisp", "Pet", 5)).maxGems == 1000)
assert(Booths.ruleMatch(ruleState, offer("x", "Cat", "Pet", 5)) == nil)
assert(Booths.ruleMatch({ Items = { { name = "Dog", enabled = false } } }, offer("x", "Dog", "Pet", 5)) == nil)
print("Booth normalization and matching passed")

-- Presets schema: Mode, Single target, Reserve and SessionCap.
modules["src/core/Presets.lua"] = loadModule("src/core/Presets.lua")
local Presets = modules["src/core/Presets.lua"]
local defaults = Presets.Validate({ Items = {} })
assert(defaults.Mode == "List" and defaults.Reserve == 0 and defaults.SessionCap == 0 and defaults.Single == nil)
assert(Presets.Validate({ Items = {}, Mode = "Single" }).Mode == "Single")
assert(not Presets.Validate({ Items = {}, Mode = "Both" }))
assert(not Presets.Validate({ Items = {}, Mode = 1 }))

local target = assert(Presets.Target({ name = " Huge Robot ", maxGems = "20.3m" }))
assert(target.name == "Huge Robot" and target.maxGems == 20300000 and target.uid == nil)
local uidTarget = assert(Presets.Target({ uid = "12345678-1234-1234-1234-123456789ABC", maxGems = 1 }))
assert(uidTarget.uid == "12345678123412341234123456789abc")
assert(not Presets.Target({ maxGems = 5 })) -- neither name nor uid
assert(not Presets.Target({ name = "a", maxGems = 0 }))
assert(not Presets.Target({ name = "a", maxGems = 5, partial = "yes" }))
local state = assert(Presets.Validate({ Items = {}, Mode = "Single", Single = target,
    Reserve = 5000, SessionCap = 100000 }))
assert(state.Mode == "Single" and state.Single.name == "Huge Robot" and state.Single.maxGems == 20300000)
assert(state.Reserve == 5000 and state.SessionCap == 100000)
assert(not Presets.Validate({ Items = {}, Single = { name = "a" } })) -- missing price
assert(not Presets.Validate({ Items = {}, Reserve = 500 })) -- step 1000
assert(not Presets.Validate({ Items = {}, SessionCap = -1 }))
assert(not Presets.Validate({ Items = {}, Reserve = "a lot" }))
print("Mode, Single target and budget preset validation passed")

-- Scanner cycle: purchases counted once, attempt limits, budget gating,
-- Single mode ignoring the watchlist, and Auto hop with cooldown.
modules["src/core/Purchase.lua"] = loadModule("src/core/Purchase.lua")
local Purchase = modules["src/core/Purchase.lua"]
modules["src/core/Scanner.lua"] = loadModule("src/core/Scanner.lua")
local Scanner = modules["src/core/Scanner.lua"]

local bought, hops, toasts = {}, {}, {}
local notifier = { Push = function(_, message) toasts[#toasts + 1] = message end }
Purchase.purchase = function(offer) bought[#bought + 1] = offer.uid return true end
Purchase.hop = function() hops[#hops + 1] = true return true end

local listings = {
    offer("cheap", "Cheap Egg", "Egg", 10),
    offer("wisp", "Inkwell Wisp", "Pet", 1000),
    offer("robot", "Huge Robot", "Pet", 20000000),
}
Booths.readyListings = function() return table.clone(listings) end
Booths.plazaCount = function() return 1 end
Wallet.read = function() return 50000000 end

-- Item List: partial watchlist rule buys matching offers within maxGems.
local scanner = Scanner.new(notifier)
scanner:setState(Presets.Validate({ Items = {
    { name = "wisp", maxGems = 5000, partial = true },
    { name = "Huge Robot", maxGems = 25000000 },
} }))
local result = scanner:cycle()
assert(result.scanned == 3 and result.purchases == 2 and result.sessionSpend == 20001000)
assert(bought[1] == "wisp" and bought[2] == "robot") -- cheapest-first order
assert(#toasts == 2)
-- Attempt limit: buys repeat on each cycle until tries reach the limit
-- (default 6; the first cycle used one, five more exhaust it).
bought = {}
for _ = 1, 5 do
    scanner:cycle()
end
assert(#bought == 10) -- 2 offers x 5 cycles, still under the limit
assert(scanner:cycle().purchases == 0) -- tries reached MaxTriesPerListing
scanner.attempts = {} -- reset to exercise the limit directly
local limited = Scanner.new(notifier)
limited:setState(Presets.Validate({ Items = { { name = "wisp", maxGems = 5000, partial = true } },
    MaxTriesPerListing = 1 }))
assert(limited:cycle().purchases == 1)
assert(limited:cycle().purchases == 0) -- second attempt blocked by the limit
print("Scanner list mode, attempt limits and session spend passed")

-- Reserve blocks an offer that the balance could otherwise cover.
bought = {}
local reserved = Scanner.new(notifier)
reserved:setState(Presets.Validate({ Items = { { name = "wisp", maxGems = 5000, partial = true } },
    Reserve = 50000000 }))
assert(reserved:cycle().purchases == 0) -- reserve + 1,000 cost exceeds the 50,000,000 balance
-- Session cap blocks once cumulative spend would exceed the cap.
bought = {}
local capped = Scanner.new(notifier)
capped:setState(Presets.Validate({ Items = { { name = "wisp", maxGems = 5000, partial = true } },
    SessionCap = 2000 }))
assert(capped:cycle().purchases == 1) -- 1,000 spent
capped.attempts = {}
assert(capped:cycle().purchases == 1) -- 2,000 sits exactly at the cap
capped.attempts = {}
assert(capped:cycle().purchases == 0) -- the next 1,000 would exceed it
print("Scanner reserve and session cap gating passed")

-- Single Item mode: only the explicit target qualifies; the watchlist is ignored.
bought = {}
local single = Scanner.new(notifier)
single:setState(Presets.Validate({ Items = { { name = "Cheap Egg", maxGems = 1000 } },
    Mode = "Single", Single = { name = "inkwell", maxGems = 2000, partial = true } }))
assert(single:cycle().purchases == 1 and bought[1] == "wisp")
-- A Single mode with no target stays idle.
bought = {}
single:setState(Presets.Validate({ Items = { { name = "Cheap Egg", maxGems = 1000 } }, Mode = "Single" }))
assert(single:cycle().purchases == 0)
print("Scanner single item mode passed")

-- Auto hop: terminal search first, random Trading Plaza move as the fallback.
bought = {}
hops = {}
local searches, joins = {}, {}
Purchase.terminalSearch = function(className, stackKey, minAmount)
    searches[#searches + 1] = { className = className, stackKey = stackKey, minAmount = minAmount }
    return true, nil -- a miss: no seller for this stack
end
Purchase.joinInstance = function(placeId, jobId, boothId, stackKey, className)
    joins[#joins + 1] = { placeId = placeId, jobId = jobId, boothId = boothId, stackKey = stackKey, className = className }
    return true
end
Booths.readyListings = function() return { offer("cheap", "Cheap Egg", "Egg", 10) } end
Booths.plazaCount = function() return 0 end
local hopper = Scanner.new(notifier)
hopper:setState(Presets.Validate({ Items = { { name = "wisp", maxGems = 5000, partial = true } },
    HopEnabled = true, HopCooldown = 60, HopDelay = 0 }))
assert(hopper:cycle().purchases == 0 and #hops == 0) -- first cycle only schedules the pending hop
assert(hopper.pendingHop ~= 0)
assert(hopper:cycle().purchases == 0 and #hops == 1) -- terminal miss falls back to the random move
assert(#searches == 2) -- Pet then Egg candidates, minAmount clamped to 1
assert(searches[1].className == "Pet" and searches[1].stackKey == '{"id":"wisp"}' and searches[1].minAmount == 1)
assert(searches[2].className == "Egg" and searches[2].stackKey == '{"id":"wisp"}')
assert(hopper:cycle().purchases == 0 and #hops == 1) -- cooldown blocks the next hop
-- No hop while the plaza still holds claimed booths (List mode).
hops, searches = {}, {}
local occupied = Scanner.new(notifier)
occupied:setState(Presets.Validate({ Items = {
    { name = "wisp", maxGems = 5000, partial = true },
    { name = "Huge Robot", maxGems = 25000000 },
}, HopEnabled = true, HopDelay = 0 }))
Booths.readyListings = function() return listings end
Booths.plazaCount = function() return 3 end
assert(occupied:cycle().purchases == 2 and #hops == 0 and #searches == 0)
-- Single mode hops via the terminal without waiting for an empty plaza.
hops, searches, joins = {}, {}, {}
Booths.plazaCount = function() return 3 end -- booths here, but none match the target
local solo = Scanner.new(notifier)
solo:setState(Presets.Validate({ Items = {}, Mode = "Single", Single = { name = "nope", maxGems = 5 },
    HopEnabled = true, HopDelay = 0 }))
Booths.readyListings = function() return {} end
solo:cycle() -- schedules the pending hop
assert(solo:cycle().purchases == 0 and #hops == 1) -- terminal miss, random fallback
assert(#searches == 2)
-- A terminal hit joins the found instance directly, carrying the stack key.
hops, searches, joins = {}, {}, {}
Purchase.terminalSearch = function(className, stackKey, minAmount)
    searches[#searches + 1] = { className = className, stackKey = stackKey, minAmount = minAmount }
    if className == "Egg" then
        return true, { booth = 13, job_id = "job-1", place_id = 15502339080, user_id = 440875422 }
    end
    return true, nil
end
local targeted = Scanner.new(notifier)
targeted:setState(Presets.Validate({ Items = {}, Mode = "Single", Single = { name = "Exclusive Egg 75", maxGems = 5 },
    HopEnabled = true, HopDelay = 0 }))
targeted:cycle()
assert(targeted:cycle().purchases == 0 and #hops == 0 and #joins == 1)
assert(joins[1].placeId == 15502339080 and joins[1].jobId == "job-1" and joins[1].boothId == 13)
assert(joins[1].className == "Egg" and joins[1].stackKey == '{"id":"Exclusive Egg 75"}')
-- An explicit target class is searched before the default Pet/Egg candidates.
hops, searches, joins = {}, {}, {}
local classed = Scanner.new(notifier)
classed:setState(Presets.Validate({ Items = {}, Mode = "Single",
    Single = { name = "Inkwell Wisp", class = "Currency", maxGems = 5 }, HopEnabled = true, HopDelay = 0 }))
classed:cycle()
assert(classed:cycle().purchases == 0 and #joins == 1)
assert(searches[1].className == "Currency") -- declared class first, then Pet, then Egg (hit)
assert(searches[2].className == "Pet" and searches[3].className == "Egg")
print("Scanner auto hop, terminal targeting and cooldown passed")

-- Hop route "Plaza": the random move only, never a terminal search.
hops, searches = {}, {}
Booths.readyListings = function() return { offer("cheap", "Cheap Egg", "Egg", 10) } end
Booths.plazaCount = function() return 0 end
local plazaRoute = Scanner.new(notifier)
plazaRoute:setState(Presets.Validate({ Items = {}, Mode = "Single", Single = { name = "wisp", maxGems = 5 },
    HopEnabled = true, HopDelay = 0, HopRoute = "Plaza" }))
plazaRoute:cycle()
assert(plazaRoute:cycle().purchases == 0 and #hops == 1 and #searches == 0)
print("Scanner plaza hop route passed")

-- Hop delay: schedules a pending hop with a cancel toast; an eligible offer,
-- a purchase, or turning Auto hop off cancels it before the teleport.
toasts = {}
hops, searches = {}, {}
local delayed = Scanner.new(notifier)
delayed:setState(Presets.Validate({ Items = { { name = "wisp", maxGems = 5000, partial = true } },
    HopEnabled = true, HopDelay = 3, HopCooldown = 60 }))
Booths.plazaCount = function() return 0 end
delayed:cycle()
assert(delayed.pendingHop ~= 0 and #hops == 0 and #searches == 0)
assert(toasts[#toasts] == "Hopping in 3s - turn off Auto hop to cancel")
-- An eligible offer shows up: the pending hop is canceled without moving.
Booths.readyListings = function() return { offer("wisp", "Inkwell Wisp", "Pet", 1000) } end
bought = {}
assert(delayed:cycle().purchases == 1 and bought[1] == "wisp")
assert(delayed.pendingHop == 0 and #hops == 0)
-- Turning Auto hop off through setState cancels the pending hop too.
Booths.readyListings = function() return { offer("cheap", "Cheap Egg", "Egg", 10) } end
delayed:cycle()
assert(delayed.pendingHop ~= 0)
delayed:setState(Presets.Validate({ Items = { { name = "wisp", maxGems = 5000, partial = true } },
    HopEnabled = false, HopDelay = 3 }))
assert(delayed.pendingHop == 0)
-- The pending hop fires once the delay elapses (HopDelay = 0 lands immediately).
Purchase.terminalSearch = function() return true, nil end
local fired = Scanner.new(notifier)
fired:setState(Presets.Validate({ Items = { { name = "wisp", maxGems = 5000, partial = true } },
    HopEnabled = true, HopDelay = 0 }))
fired:cycle()
assert(fired:cycle().purchases == 0 and #hops == 1) -- scheduled then fired
print("Scanner hop delay scheduling and cancellation passed")

-- hopNow: manual button hops immediately, skipping the delay and the plaza gate.
hops, searches = {}, {}
Purchase.terminalSearch = function(className, stackKey)
    searches[#searches + 1] = { className = className, stackKey = stackKey }
    return true, nil
end
local manual = Scanner.new(notifier)
manual:setState(Presets.Validate({ Items = {}, Mode = "Single", Single = { name = "wisp", maxGems = 5 },
    HopEnabled = true, HopDelay = 30 }))
Booths.plazaCount = function() return 3 end
Booths.readyListings = function() return {} end
local moved, err = manual:hopNow()
assert(moved and err == nil and #hops == 1 and #searches == 2 and manual.pendingHop == 0)
assert(manual.nextHop > 0) -- cooldown applies to manual hops as well
print("Scanner manual hop passed")

print("All sniper tests passed")