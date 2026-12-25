-- Snipe pipeline checks (Lune): wallet budget math, hop route derivation,
-- offer matching incl. variants and pet tiers, manual-buy toasts, and the
-- preset validators the UI feeds them through.
-- Run: lune run tests/sniper.luau

local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local luau = require("@lune/luau")
local constants = require("../src/shared/Constants")
local catalog = require("../src/shared/Catalog")

local json = {
    JSONDecode = function(_, text) return require("@lune/serde").decode("json", text) end,
    JSONEncode = function(_, value) return require("@lune/serde").encode("json", value) end,
}

local types, directory, now = {}, {}, 0
local mockGame = {
    GetService = function(_, service)
        if service == "Players" then return { LocalPlayer = { UserId = 1 } } end
        if service == "ReplicatedStorage" then return { Library = { Items = { Types = types }, Directory = directory } } end
        assert(service == "HttpService")
        return json
    end,
}
local disk = {}
local modules = {
    ["src/shared/Constants.lua"] = constants,
    ["src/shared/Catalog.lua"] = catalog,
}
local function loadModule(path)
    local environment = {
        _G = { IceylandsLoader = { LoadModule = function(key)
            return modules[key] or loadModule(key)
        end } },
        game = mockGame,
        os = if path == "src/core/Booths.lua" then { clock = function() return now end } else os,
        isfile = function(path) return disk[path] ~= nil end,
        readfile = function(path) return disk[path] end,
        isfolder = function() return true end,
        makefolder = function() error("unexpected") end,
        writefile = function(path, text) disk[path] = text end,
        Enum = roblox.Enum,
        typeof = roblox.typeof,
        task = task,
    }
    return luau.load(fs.readFile(path), { environment = environment })()
end

-- Load the provider modules once and register them, so Scanner's internal
-- LoadModule shares the very tables the tests stub.
local liveCatalog = loadModule("src/core/LiveCatalog.lua")
modules["src/core/LiveCatalog.lua"] = liveCatalog
modules["src/core/Wallet.lua"] = loadModule("src/core/Wallet.lua")
modules["src/core/Booths.lua"] = loadModule("src/core/Booths.lua")
modules["src/core/Purchase.lua"] = loadModule("src/core/Purchase.lua")
local Plaza = { find = function() return "other" end }
modules["src/core/Plaza.lua"] = Plaza
local ScannerModule = loadModule("src/core/Scanner.lua")
local Scanner = ScannerModule.Scanner or ScannerModule

-- Wallet budget math (references/modes.md): balance >= reserve + cost, and
-- the session spend cap counts every purchase once (cap 0 disables it).
do
    local Wallet = modules["src/core/Wallet.lua"]
    -- canSpend(balance, cost, sessionSpend, reserve, cap)
    assert(Wallet.canSpend(5_000_000, 1_500_000, 0, 0, 0) == true, "wallet: covers price with zero reserve")
    assert(Wallet.canSpend(5_000_000, 5_000_000, 0, 0, 0) == true, "wallet: exact balance covers price")
    assert(Wallet.canSpend(5_000_000, 5_000_001, 0, 0, 0) == false, "wallet: one diamond short is not enough")
    assert(Wallet.canSpend(5_000_000, 3_000_000, 0, 500_000, 0) == true, "wallet: reserve still covered")
    assert(Wallet.canSpend(5_000_000, 4_500_001, 0, 500_000, 0) == false, "wallet: reserve not covered")
    assert(Wallet.canSpend(5_000_000, 2_500_000, 0, 2_500_000, 0) == true, "wallet: price exactly equals reserve budget")
    assert(Wallet.canSpend(5_000_000, 2_500_001, 0, 2_500_000, 0) == false, "wallet: one over reserve budget fails")

    assert(Wallet.canSpend(5_000_000, 2_000_000, 0, 0, 4_000_000) == true, "session: first purchase fits")
    assert(Wallet.canSpend(5_000_000, 2_000_000, 2_000_000, 0, 4_000_000) == true, "session: purchase reaches cap exactly")
    assert(Wallet.canSpend(5_000_000, 2_000_000, 2_000_001, 0, 4_000_000) == false, "session: purchase overshoots cap")
    assert(Wallet.canSpend(5_000_000, 2_000_000, 0, 0, 0) == true, "session: cap zero disables the cap")
    assert(Wallet.canSpend(nil, 2_000_000, 0, 0, 0) == false, "wallet: missing balance blocks the purchase")
end

-- Hop routes come from the mode, not a separate selector (modes.md).
do
    local Purchase = modules["src/core/Purchase.lua"]

    local calls = {}
    Purchase.stackKey = function(data) return data.id end
    -- terminalSearch returns (searched, result); a hit is true + the result table.
    Purchase.terminalSearch = function(className, stackKey, amount)
        calls[#calls + 1] = "terminal:" .. className .. ":" .. tostring(stackKey) .. ":" .. amount
        return true, { place_id = 15588442388, job_id = "job-1", booth = "booth-9" }
    end
    Purchase.joinInstance = function(placeId, jobId)
        calls[#calls + 1] = "join:" .. placeId .. ":" .. jobId
        return true
    end
    Plaza.join = function()
        calls[#calls + 1] = "hop"
        return true
    end

    local scanner = Scanner.new({ Push = function() end })
    for _, class in ipairs({ "Pet", "Egg" }) do
        local choices = scanner:stackCandidates({ name = "Shared Identifier", class = class })
        assert(#choices == 1 and choices[1].className == class, "Single keeps the chosen category")
    end
    assert(#scanner:stackCandidates({ name = "Shared Identifier" }) == 2, "legacy targets keep both categories")
    local state = { Mode = "Single", Single = { name = "Titanic Dragon", class = "Pet" } }
    state.IncludeWatchlist = true
    state.Items = { { name = "Other", class = "Egg", maxGems = 10 } }
    scanner:hop(state)
    assert(calls[1] == "terminal:Pet:Titanic Dragon:1", "hop: Single targets the terminal search with the raw id")
    assert(calls[2] == "join:15588442388:job-1", "hop: Single joins the terminal server")

    -- Terminal miss (searched, no result) falls back to a plain hop.
    Purchase.terminalSearch = function()
        calls[#calls + 1] = "terminal"
        return true, nil
    end
    calls = {}
    scanner:hop(state)
    assert(calls[1] == "terminal", "hop: Single still searches first")
    assert(calls[#calls] == "hop", "hop: Single fallback hops when the search misses")

    -- Item List mode: regular plaza hop, even when a single target exists.
    calls = {}
    scanner:hop({ Mode = "List", Single = state.Single })
    assert(#calls == 1 and calls[1] == "hop", "hop: List mode always uses the plaza hop")

    -- Single mode without a picked item: plain hop.
    calls = {}
    scanner:hop({ Mode = "Single" })
    assert(#calls == 1 and calls[1] == "hop", "hop: Single without target falls back to a plain hop")
end

-- Simulated booth trees exercise the real traversal without any game services.
do
    local Booths = modules["src/core/Booths.lua"]
    local function child(class, parent)
        local object = roblox.Instance.new(class)
        object.Parent = parent
        return object
    end
    local folder = child("Folder")
    local listings = {}
    local function scan(limit)
        return Booths.scan(folder, 100, function(button) return listings[button:GetDebugId()] end, limit)
    end
    local _, missing = Booths.scan(nil, 100)
    assert(not missing.complete and missing.total == 0 and missing.missingFolder)
    local unclaimed = child("Model", folder)
    local _, empty = scan()
    assert(not empty.complete and empty.total == 0 and unclaimed)
    local booth = child("Model", folder)
    booth:SetAttribute("Owner", 42)
    local _, loading = scan()
    assert(not loading.complete and loading.total == 1 and loading.readable == 0 and loading.reason == "Panel missing")
    local scroll = child("ScrollingFrame", child("SurfaceGui", booth))
    scroll.Name = "PetScroll"
    child("UIListLayout", scroll)
    local _, ready = scan()
    assert(ready.complete and ready.ready == 1)
    local row = child("Frame", scroll)
    local _, partial = scan()
    assert(not partial.complete and partial.reason == "Row loading")
    local button = child("TextButton", row)
    button.Name = "Buy"
    local _, unreadable = scan()
    assert(not unreadable.complete and unreadable.reason == "No listing data")
    listings[button:GetDebugId()] = { ReadyTimestamp = 101, DiamondCost = 25, Item = { data = { id = "Cat" }, class = "Pet" } }
    local waiting, pending = scan()
    assert(#waiting == 0 and not pending.complete and pending.reason == "Not ready yet")
    listings[button:GetDebugId()].ReadyTimestamp = 100
    local other = child("Model", folder)
    other:SetAttribute("Owner", 84)
    local readable, mixed = scan()
    assert(readable[1].booth == booth, "retain the exact booth model for the outline")
    assert(#readable == 1 and readable[1].id == "Cat" and not mixed.complete and mixed.ready == 1 and mixed.total == 2)
    other:Destroy()
    for i = 1, 20 do
        local frame = child("Frame", scroll)
        frame.Name = tostring(i)
        local buy = child("TextButton", frame)
        buy.Name = "Buy"
        listings[buy:GetDebugId()] = { ReadyTimestamp = 90, DiamondCost = i, Item = { data = { id = "Other" }, class = "Pet" } }
    end
    local full, covered = scan()
    assert(covered.complete and #full == 21 and full[21].id == "Cat" and #scan(8) == 8)
    -- Each booth has a readable offer and one unfinished row. None is fully ready.
    child("Frame", scroll)
    for i = 1, 2 do
        local stall = child("Model", folder)
        stall:SetAttribute("Owner", 42 + i)
        local panel = child("ScrollingFrame", stall)
        panel.Name = "PetScroll"
        child("Frame", panel)
        local buy = child("TextButton", child("Frame", panel))
        buy.Name = "Buy"
        listings[buy:GetDebugId()] = { ReadyTimestamp = 90, DiamondCost = 9, Item = { data = { id = "Cat" }, class = "Pet" } }
    end
    local all, partials = scan()
    assert(#all == 23 and partials.ready == 0 and partials.readable == 3 and partials.total == 3)
    assert(not partials.complete and partials.reason == "Row loading")
    folder:Destroy()
    -- Two empty panels plus twelve listings with no direct class field.
    folder = child("Folder")
    local egg = { _data = { id = "Exclusive Egg 75", _am = 4 } }
    for i = 1, 14 do
        local stall = child("Model", folder)
        stall:SetAttribute("Owner", i + 10)
        local panel = child("ScrollingFrame", stall)
        panel.Name = "PetScroll"
        if i <= 2 then continue end
        local buy = child("TextButton", child("Frame", panel))
        buy.Name = "Buy"
        listings[buy:GetDebugId()] = { ReadyTimestamp = 90, DiamondCost = 156_000_000, Item = egg }
    end
    local none, stalled = scan()
    assert(#none == 0 and stalled.readable == 2 and stalled.total == 14 and stalled.reason == "Catalog loading")
    types.Pet = { Directory = { Shared = { name = "Cat" } } }
    types.Egg = { Directory = {
        ["Exclusive Egg 75"] = { name = "Exclusive Glitter Egg" },
        Shared = { name = "Blue egg" },
    } }
    assert(liveCatalog.refresh())
    local resolved, complete = scan()
    assert(#resolved == 12 and complete.complete and complete.readable == 14)
    local offer = resolved[1]
    assert(offer.name == "Exclusive Glitter Egg" and offer.amount == 4 and offer.diamondCost == 156_000_000)
    assert(Booths.itemMatch({ name = "Exclusive Egg 75", class = "Egg" }, offer))
    assert(not Booths.itemMatch({ name = "Exclusive Egg 75", class = "Pet" }, offer))
    egg._data.id = "Exclusive Glitter Egg"
    local unknown, issue = scan()
    assert(#unknown == 0 and issue.reason == "Unknown item ID", "display names cannot supply a category")
    egg._data.id = "Shared"
    local ambiguous, blocked = scan()
    assert(#ambiguous == 0 and blocked.reason == "Ambiguous ID" and not blocked.complete)
    egg.Class = { Name = "Egg" }
    assert(scan()[1].name == "Blue egg")
    egg.Class = { ClassName = "Tool" }
    assert(#scan() == 0, "conflicting metadata must not select a different class")
    egg.Class, egg.class = {}, "Pet"
    assert(scan()[1].name == "Cat")
    egg.Class = ""
    assert(scan()[1].name == "Cat")
    folder:Destroy()
    print("Missing categories, late catalog recovery and ambiguous listing checks passed")
    print("Missing, incomplete, unclaimed and delayed booths and full listing coverage passed")
end

-- Offer matching: exact identity, finish variants, pet tier categories.
do
    local Booths = modules["src/core/Booths.lua"]
    -- Offer shape as Booths.readyListings produces it: uid, id/name, amount,
    -- diamondCost, className, pt/sh for the finish.
    local offer = function(uid, name, class, cost, data)
        local d = data or {}
        return {
            uid = uid,
            id = d.id or name,
            amount = d._am or 1,
            diamondCost = cost,
            className = class,
            pt = d.pt,
            sh = d.sh,
        }
    end

    assert(Booths.itemMatch({ uid = "abc123" }, offer("abc123", "Titanic Dragon", "Pet", 50)) == true, "match: uid hit")
    assert(Booths.itemMatch({ uid = "xyz999" }, offer("abc123", "Titanic Dragon", "Pet", 50)) == false, "match: uid miss")
    assert(Booths.itemMatch({ name = "Titanic Dragon", class = "Pet" }, offer("u1", "Titanic Dragon", "Pet", 50)) == true, "match: name+class hit")
    assert(Booths.itemMatch({ name = "Titanic Dragon", class = "Egg" }, offer("u1", "Titanic Dragon", "Pet", 50)) == false, "match: class miss")
    assert(Booths.itemMatch({ name = "Titanic Dragon" }, offer("u1", "Titanic Dragon Egg", "Pet", 50)) == false, "match: name is exact, not partial")

    -- Tier categories: any Pet carrying the tier word, non-pets excluded.
    local titanicPet = offer("u1", "Titanic Dragon", "Pet", 50)
    assert(Booths.itemMatch({ tier = "Titanic" }, titanicPet) == true, "match: tier rule hits a titanic pet")
    assert(Booths.itemMatch({ tier = "Titanic" }, offer("u2", "Huge Dragon", "Pet", 50)) == false, "match: tier rule rejects other tiers")
    assert(Booths.itemMatch({ tier = "Titanic" }, offer("u3", "Titanic Present", "Egg", 50)) == false, "match: tier rule rejects non-pets")
    local allTitanics = { Items = { { tier = "Titanic", class = "Pet" } }, AutoBuy = true }
    assert(Booths.ruleMatch(allTitanics, titanicPet) == allTitanics.Items[1])
    for _, class in ipairs({ "Lootbox", "Gift", "Misc", "Egg" }) do
        local gift = Booths.normalizeItem({ class = class, data = { id = "Titanic Gift" } })
        gift.name = "Titanic Gift"
        assert(not Booths.ruleMatch(allTitanics, gift), "All Titanics rejects " .. class)
    end
    assert(not Booths.ruleMatch(allTitanics, offer("missing", "Titanic Gift", nil, 50)),
        "All Titanics requires a known Pet category")
    assert(Booths.itemMatch({ tier = "Huge" }, offer("u4", "Huge Sloth", "Pet", 50)) == true, "match: huge tier rule")
    assert(Booths.itemMatch({ tier = "Gargantuan" }, offer("u5", "Gargantuan Whale", "Pet", 50)) == true, "match: gargantuan tier rule")
    -- Any uses the existing unrestricted preset shape and retains the Pet category.
    for _, tier in ipairs({ "Huge", "Titanic", "Gargantuan" }) do
        local any = { tier = tier, class = "Pet" }
        for _, pt in ipairs({ 0, 1, 2 }) do
            for _, sh in ipairs({ false, true }) do
                local data = { pt = pt, sh = sh }
                assert(Booths.itemMatch(any, offer("u", tier .. " Cat", "Pet", 50, data)))
                assert(not Booths.itemMatch(any, offer("u", tier .. " Egg", "Egg", 50, data)))
                assert(not Booths.itemMatch(any, offer("u", "Cat", "Pet", 50, data)))
            end
        end
    end
    -- Combined tier + finish rules still apply the finish.
    assert(Booths.itemMatch({ tier = "Titanic", finish = "Golden" },
        offer("u6", "Titanic Dragon", "Pet", 50, { id = "Titanic Dragon", pt = 1 })) == true, "match: tier+finish golden hit")
    assert(Booths.itemMatch({ tier = "Titanic", finish = "Golden" },
        offer("u7", "Titanic Dragon", "Pet", 50, { id = "Titanic Dragon" })) == false, "match: tier+finish golden rejects normal")

    -- Finish and variant rules ride on an identity (name or tier), same shape
    -- Presets.Items enforces; exact per the live pt/sh model: nil/0 = Normal,
    -- 1 = Golden, 2 = Rainbow, sh = Shiny.
    local goldenTitanic = offer("u8", "Titanic Dragon", "Pet", 50, { id = "Titanic Dragon", pt = 1 })
    local normalTitanic = offer("u9", "Titanic Dragon", "Pet", 50, { id = "Titanic Dragon" })
    local shinyTitanic = offer("u10", "Titanic Dragon", "Pet", 50, { id = "Titanic Dragon", sh = true })
    local rainbowShiny = offer("u11", "Titanic Dragon", "Pet", 50, { id = "Titanic Dragon", pt = 2, sh = true })

    assert(Booths.finishOf(goldenTitanic) == "Golden", "finish: pt 1 is Golden")
    assert(Booths.finishOf(rainbowShiny) == "Shiny Rainbow", "finish: pt 2 + sh is Shiny Rainbow")
    assert(Booths.finishOf(shinyTitanic) == "Shiny", "finish: sh alone is Shiny")
    assert(Booths.finishOf(normalTitanic) == "Normal", "finish: no pt/sh is Normal")

    assert(Booths.itemMatch({ tier = "Titanic", finish = "Golden" }, goldenTitanic) == true,
        "match: golden titanic rule hits the golden listing")
    assert(Booths.itemMatch({ tier = "Titanic", finish = "Golden" }, normalTitanic) == false,
        "match: golden titanic rule rejects the normal one")
    assert(Booths.itemMatch({ tier = "Titanic", variants = { "Golden", "Rainbow" } }, goldenTitanic) == true,
        "match: variants list hit")
    assert(Booths.itemMatch({ tier = "Titanic", variants = { "Golden", "Rainbow" } }, rainbowShiny) == false,
        "match: Shiny Rainbow not in plain list")
    assert(Booths.itemMatch({ tier = "Titanic", variants = { "Shiny Rainbow" } }, rainbowShiny) == true,
        "match: Shiny Rainbow variant hit")
    assert(Booths.itemMatch({ tier = "Titanic", variants = { "Normal", "Golden", "Shiny", "Shiny Golden", "Shiny Rainbow" } }, shinyTitanic) == true,
        "match: broad variant list")

    local exclusive85 = { tier = "Exclusive 85", class = "Pet" }
    local pet = offer("x1", "Tokusatsu Sabertooth", "Pet", 50)
    assert(not Booths.itemMatch(exclusive85, pet), "no directory at startup")
    now += 4
    directory.Pets = {}
    assert(not Booths.itemMatch(exclusive85, pet), "empty directory stays retryable")
    now += 4
    directory.Pets = {
        ["Tokusatsu Sabertooth"] = { exclusiveLevel = 1, name = "Shared" },
        ["Sock Corgi"] = { exclusiveLevel = "2", name = "Shared" },
        ["Anime Agony"] = { exclusiveLevel = 3, name = "Anime Agony" },
        ["Regular"] = { name = "Cat" },
        ["Wrong"] = { exclusiveLevel = 4 },
    }
    assert(Booths.itemMatch(exclusive85, offer("x1", "Tokusatsu Sabertooth", "Pet", 50)) == true,
        "match: exclusive 85 rule hits a level 1 pet")
    assert(Booths.itemMatch({ tier = "Exclusive 90", class = "Pet" }, offer("x2", "Sock Corgi", "Pet", 50)) == true,
        "match: exclusive 90 rule hits a level 2 pet")
    assert(Booths.itemMatch({ tier = "Exclusive 95", class = "Pet" }, offer("x3", "Anime Agony", "Pet", 50)) == true,
        "match: exclusive 95 rule hits a level 3 pet")
    assert(not Booths.itemMatch(exclusive85, offer("x4", "Sock Corgi", "Pet", 50)),
        "match: exclusive 85 rule rejects a level 2 pet")
    assert(not Booths.itemMatch(exclusive85, offer("x5", "Titanic Dragon", "Pet", 50)),
        "match: exclusive rule rejects a non-exclusive pet even in Pet class")
    assert(not Booths.itemMatch(exclusive85, offer("x6", "Tokusatsu Sabertooth", "Egg", 50)),
        "match: exclusive rule rejects non-pet classes")
    -- Display-name fallback: a rule hits when only the resolved name is known.
    assert(Booths.itemMatch({ tier = "Exclusive 95", class = "Pet" },
        { uid = "x7", id = "unknown-id", name = "Anime Agony", className = "Pet", diamondCost = 50 }),
        "match: exclusive rule accepts the display name when the id is unknown")
    local exclusive95 = { tier = "Exclusive 95" }
    for _, wrong in ipairs({ "Regular", "Sock Corgi", "Wrong" }) do
        assert(not Booths.itemMatch(exclusive95, { className = "Pet", id = wrong, name = "Anime Agony" }))
    end
    assert(not Booths.itemMatch(exclusive85, { className = "Pet", id = "Missing", name = "Shared" }))
    assert(not Booths.itemMatch({ tier = "Exclusive 85", finish = "Golden" }, pet))
    assert(Booths.itemMatch({ tier = "Exclusive 85", variants = { "Normal", "Rainbow" } }, pet))

    -- Preset-shaped targets (name+uid identity) keep working with variants.
    assert(Booths.itemMatch({ name = "Titanic Dragon", uid = "u8", variants = { "Golden" } }, goldenTitanic) == true,
        "match: identity target with finish hit")
    assert(Booths.itemMatch({ name = "Titanic Dragon", uid = "u8", variants = { "Golden" } }, normalTitanic) == false,
        "match: identity target with finish rejects normal")
end

-- Both modes publish all matching offers before any purchase response.
do
    local Wallet = modules["src/core/Wallet.lua"]
    local Booths = modules["src/core/Booths.lua"]
    local Purchase = modules["src/core/Purchase.lua"]

    local toasts = {}
    local purchases = {}
    local hops = 0
    local scanner = Scanner.new({ Push = function(_, message) toasts[#toasts + 1] = message end })

    local displayed
    scanner.onMatches = function(matches) displayed = matches end
    Wallet.read = function() return 5_500_000 end
    Booths.readyListings = function()
        return {
            { uid = "aaa111", id = "Titanic Dragon", amount = 1, diamondCost = 2_000_000, className = "Pet" },
            { uid = "bbb222", id = "Titanic Dragon", amount = 2, diamondCost = 1_500_000, className = "Pet" },
        }, { ready = 1, total = 1, complete = true, owners = { stall = 1 } }
    end
    Purchase.purchase = function(offer)
        purchases[#purchases + 1] = offer.uid
        return true
    end
    Plaza.join = function() hops = hops + 1 return true end
    Purchase.terminalSearch = function() return nil end
    Purchase.joinInstance = function() return true end

    local target = { name = "Titanic Dragon", class = "Pet" }

    -- Each unit fits the price cap. The two purchases together cost exactly 5M.
    scanner:setState({
        Mode = "Single", Single = { name = target.name, class = "Pet", maxGems = 2_500_000 },
        MaxTriesPerListing = 6, Reserve = 500_000, SessionCap = 5_000_000,
        AutoBuy = true, HopEnabled = false,
    })
    scanner:cycle()
    assert(displayed and #displayed == 2, "Auto buy shows both matching offers")
    assert(#purchases == 2 and purchases[1] == "aaa111" and purchases[2] == "bbb222", "cycle: both unit prices qualify")
    assert(scanner.sessionSpend == 5_000_000, "cycle: session spend includes every unit")

    -- Manual feedback uses the same prices and quantities without buying.
    toasts, purchases = {}, {}
    scanner:setState({
        Mode = "Single", Single = { name = target.name, class = "Pet", maxGems = 3_500_000 },
        MaxTriesPerListing = 6, Reserve = 0, SessionCap = 0,
        AutoBuy = false, HopEnabled = false,
    })
    scanner:cycle()
    assert(#purchases == 0, "cycle: manual mode buys nothing")
    assert(#displayed == 2 and #toasts == 0, "one snapshot instead of separate alerts")
    assert(displayed[1].offer.uid == "aaa111" and displayed[1].cost == 2_000_000)
    assert(displayed[2].offer.amount == 2 and displayed[2].cost == 3_000_000)
    scanner:setInTransit(true)
    assert(displayed == nil)
    scanner:setInTransit(false)
    scanner:cycle()
    assert(#displayed == 2)

    -- A single empty scan must start a wait, regardless of plaza population.
    local before = hops
    scanner:setState({
        Mode = "List", Items = { { name = "Nonexistent Pet", class = "Pet", maxGems = 9_999_999 } },
        HopEnabled = true, HopDelay = 7, HopCooldown = 0, AutoBuy = true,
    })
    scanner:cycle()
    assert(hops == before and scanner.idleSince)
    scanner.idleSince -= 7
    scanner:cycle()
    assert(hops == before + 1, "cycle: List mode hops regardless of plaza size")

    -- Hop clears per-server manual finds.
    toasts = {}
    scanner:setState({
        Mode = "Single", Single = { name = target.name, class = "Pet", maxGems = 3_500_000 },
        MaxTriesPerListing = 6, Reserve = 0, SessionCap = 0,
        AutoBuy = false, HopEnabled = false,
    })
    scanner:cycle()
    assert(#displayed == 2, "fresh server displays its own matches")
    scanner:stop()
    assert(displayed == nil)
end

-- A Single target saved without maxGems (serk2's state) matches any price,
-- and the scanner never re-buys the local player's own listings.
do
    local Wallet = modules["src/core/Wallet.lua"]
    local Booths = modules["src/core/Booths.lua"]
    local Purchase = modules["src/core/Purchase.lua"]

    -- ruleMatch must not crash on a nil cap and must still pick the Single target.
    local state = { Mode = "Single", Single = { name = "Exclusive Egg 75", class = "Egg" }, AutoBuy = true }
    local egg = { uid = "e1", id = "Exclusive Egg 75", className = "Egg", diamondCost = 123456, amount = 1 }
    assert(Booths.ruleMatch(state, egg) == state.Single, "ruleMatch: Single target without maxGems matches any price")
    -- In a list, a nil cap loses to a lower explicit cap instead of erroring.
    local list = {
        Mode = "List", AutoBuy = true,
        Items = {
            { name = "Titanic Dragon", class = "Pet" },
            { name = "Titanic Dragon", class = "Pet", maxGems = 100 },
        },
    }
    local pet = { uid = "p1", id = "Titanic Dragon", className = "Pet", diamondCost = 50, amount = 1 }
    assert(Booths.ruleMatch(list, pet) == list.Items[2], "ruleMatch: nil cap loses to the lower explicit cap")

    local scanner = Scanner.new({ Push = function() end })
    local purchases = {}
    Wallet.read = function() return 10_000_000 end
    Booths.readyListings = function()
        return {
            { uid = "own1", id = "Titanic Dragon", amount = 1, diamondCost = 2_000_000, className = "Pet", sellerUserId = 1 },
            { uid = "ext1", id = "Titanic Dragon", amount = 1, diamondCost = 9_000_000, className = "Pet", sellerUserId = 2 },
        }, { ready = 1, total = 1, complete = true, owners = { stall = 1 } }
    end
    Purchase.purchase = function(offer) purchases[#purchases + 1] = offer.uid return true end
    Plaza.join = function() return true end
    Purchase.terminalSearch = function() return nil end
    Purchase.joinInstance = function() return true end

    -- The previous block's session record persists on the shared test disk;
    -- start this scanner with a clean spending history.
    assert(scanner.session:reset())
    scanner:setState({
        Mode = "Single", Single = { name = "Titanic Dragon", class = "Pet" },
        MaxTriesPerListing = 6, Reserve = 0, SessionCap = 0,
        AutoBuy = true, HopEnabled = false,
    })
    scanner:cycle()
    assert(#purchases == 1 and purchases[1] == "ext1",
        "cycle: a capless target buys any price and skips the local player's own listing")
    scanner:stop()
end

-- Preset validation for the new fields: tiers, finishes, variant lists.
do
    local Presets = loadModule("src/core/Presets.lua")

    local target, err = Presets.Target({ name = "Titanic Dragon", class = "Pet", tier = "Titanic", finish = "Golden", variants = { "Golden", "Rainbow" }, maxGems = "20M" })
    assert(target and not err, "preset target: tier+finish+variants accepted")
    assert(target.tier == "Titanic" and target.finish == "Golden", "preset target: tier and finish stored")
    assert(not target.variants, "preset target: legacy intersection reduced to its single finish")

    target, err = Presets.Target({ tier = "Huge", maxGems = "5M" })
    assert(target and not err, "preset target: tier-only rule accepted")
    assert(target.name == nil and target.tier == "Huge", "preset target: tier-only keeps no name")

    target, err = Presets.Target({ name = "Titanic Dragon", class = "Pet", finish = "Shiny Rainbow", maxGems = "5M" })
    assert(target and not err, "preset target: Shiny Rainbow finish accepted")

    _, err = Presets.Target({ name = "Titanic Dragon", class = "Pet", finish = "Platinum" })
    assert(err, "preset target: unknown finish rejected")
    _, err = Presets.Target({ tier = "Mythic" })
    assert(err, "preset target: unknown tier rejected")
    _, err = Presets.Target({ name = "Titanic Dragon", class = "Pet", variants = { "Shiny", "Matte" } })
    assert(err, "preset target: unknown variant rejected")
    _, err = Presets.Target({ maxGems = "5M" })
    assert(err, "preset target: empty identity rejected")

    local items, itemErr = Presets.Items({
        { name = "Titanic Dragon", class = "Pet", tier = "Titanic", variants = { "Golden" }, maxGems = "20M" },
        { tier = "Huge", maxGems = "5M" },
    })
    assert(items and not itemErr, "preset items: item + tier-only list accepted")
    assert(items[2].name == nil and items[2].tier == "Huge", "preset items: tier-only item stored")

    _, itemErr = Presets.Items({ { name = "Titanic Dragon", class = "Pet", maxGems = "20M" }, { name = "Titanic Dragon", class = "Pet", maxGems = "30M" } })
    assert(itemErr and itemErr:find("Duplicate"), "preset items: duplicate name still rejected")
    _, itemErr = Presets.Items({ { tier = "Titanic", variants = { "Golden" }, maxGems = "20M" }, { tier = "Titanic", variants = { "Golden" }, maxGems = "30M" } })
    assert(itemErr and itemErr:find("Duplicate"), "preset items: duplicate tier+variant rule rejected")
    _, itemErr = Presets.Items({ { tier = "Titanic", maxGems = "20M" }, { tier = "Titanic", variants = { "Golden" }, maxGems = "20M" } })
    assert(not itemErr, "preset items: same tier with different variants is not a duplicate")

    -- Full preset round-trip keeps the new fields.
    local preset, presetErr = Presets.Validate({
        Single = { name = "Titanic Dragon", class = "Pet", tier = "Titanic", finish = "Golden", maxGems = "20M" },
        Items = { { tier = "Huge", maxGems = "5M" } },
        AutoBuy = false,
    })
    assert(preset and not presetErr, "preset: full preset with variants accepted")
    assert(preset.Single.finish == "Golden" and preset.AutoBuy == false, "preset: single fields and AutoBuy preserved")

    -- Defaults stay valid and carry the new AutoBuy switch.
    local defaults, defaultsErr = Presets.Validate(Presets.Defaults())
    assert(defaults and not defaultsErr, "preset: defaults still validate")
    assert(not defaults.AutoBuy and not defaults.HopEnabled and #defaults.Items == 0)

    -- State validation accepts AutoBuy and the retired HopRoute field.
    local state = Presets.Validate({
        Mode = "List",
        Single = { name = "Titanic Dragon", class = "Pet", tier = "Titanic", finish = "Golden", maxGems = "20M" },
        Items = { { tier = "Huge", maxGems = "5M" } },
        AutoBuy = false,
        HopEnabled = true,
        HopRoute = "Plaza",
    })
    assert(state.Single.tier == "Titanic" and state.Single.finish == "Golden", "state: tier and finish survive validation")
    assert(state.Items[1].tier == "Huge", "state: tier-only item survives validation")
    assert(state.AutoBuy == false, "state: AutoBuy preserved")
    assert(state.HopEnabled == true, "state: HopEnabled preserved")
end

print("sniper tests passed")