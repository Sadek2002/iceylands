# Iceylands Booth Purchase — Reverse Engineering State

Saved end of session, Dec 22 2026. Live client was serk2 (userId 53856956), PID 5324, PlaceId 15502339080 (Normal), balance 5,157,691 💎. `_G.__icey` store dies on every reload/rejoin — reinstall hooks after each join.

## Goal

Pin the exact `Booths_RequestPurchase` payload so the sniper tool can buy listings via RF, then wire real providers (catalog / listings / wallet / stackKey) into `src/`.

## Live environment facts

- Currency: **💎 Diamonds** (leaderstats, exact stat name `"💎 Diamonds"`), not gems.
- Network remotes: `ReplicatedStorage.Network` (~859 children). Key ones:
  - `Booths_Broadcast` (RemoteEvent): `(playerUserdata, boothStateOrNil)`. boothState = `{BoothID=<STRING e.g. '13'>, BoothDirID=<STRING, can be 'Hacker'>, LifetimeSales, PlayerID, Sitting, Listings={[uidGUID]={DiamondCost, Timestamp, ReadyTimestamp, ItemData}}}`. Sometimes `a2 = nil`.
  - `Booths_RequestPurchase` (RemoteFunction): server handler in `ServerScriptService.Library.Booths`, asserts at lines 637–639.
  - `TradingTerminal_Search(class, stackKeyJSONString, minAmount, voiceEnabled)` at `ReplicatedStorage.Network.TradingTerminal_Search` — works; hit = `{user_id, place_id, job_id, booth}`, miss = nil + optional reason. No price (price comes from broadcast).
  - Others unprobed: `Auction:*`, `LD_Read`, `SM_Query`, `Map_GetReplicatedState`, `CustomEggs_Get`, `TradingScreens_Get`.
- Catalog sources (all client-readable):
  - `require(RS.Library.Util.TradingTerminalUtil).ByClasses({"Pet"})` — 20,906 stack-identity→item-instance entries (canonical terminal catalog; identities like `{"id":"Angel Lamb","pt":1}`, `item:StackKey()` on the instances returns the FastJSON string).
  - `require(RS.Library.Items.Types).Types.Pet.Directory` — 3,958 pets keyed by item name; `Types.Egg.Directory` — 619; `Types.Currency.Directory` — 64. (Path is `.Types.<Class>.Directory`; `.Types.Types` errors.)
- `require(RS.Library.Client.Network)` errors; `require(RS.Library.Client.BoothCmds)` returns empty table (side-effect registration only).
- `getscriptbytecode(RS.Library.Client.BoothCmds)` = 54,014 bytes, works.
- `require(RS.Library.Library.Util.BoothBuyFingerprint).Of({Item=ItemData, DiamondCost=cost}, cost)` works → `{c=nil, id, pt, sh, tn, am, p}` where `am`/`p` = DiamondCost (NOT item `_am`). Verified `Matches`/`SeenFor` true.
- serk2 inventory: `require(RS.Library.Client.InventoryCmds).State().container._store._byType.Pet._byStack` — 602 pet stacks.
- Booth models: `workspace.__THINGS.Booths`, ~16–20 anonymous `Model`s (all named "Model", no attributes). Parts: `Table` (Attachment child), `Info` (BoothBottom SurfaceGui), `Pets` (BoothTop SurfaceGui), `Backface`, `Interact`, `Booth`. **Interact part has NO ProximityPrompt/ClickDetector children** — interaction mechanism still unknown (check `Booth` part, server-side proximity, or a "Select a Booth!" UI).
- Broadcast volume: plaza is busy; ~7 broadcasts in 15s on fresh join, 452 over a longer session. ~11–15 live booths, ~48 listings max/booth. Listings go stale fast — capture + purchase must be atomic in one script.

## Executor call rules (PID 5324, fresh join = healthy)

- Colon calls work: `game:GetService`, `inst:FindFirstChild`, `rf:InvokeServer`, `net:GetChildren`, `PS:GetPlayers()`, `Instance.new`, `tostring(inst)`.
- On a FRESH join properties work fine (`.Name`, `.ClassName`, `.Value`, `.Position` all OK). The "error in error handling" corruption only hits stale/reloaded clients (PID 10924 was corrupted; PID 33684 crashed from recursive `__index` hook, ~1,700 deep).
- Keep `__index` hooks NON-recursive (busy re-entry flag + pcall around realIdx).
- Executor globals available: `getrawmetatable`, `hookmetamethod`, `hookfunction`, `getconnections`, `getscriptbytecode`, `require`, `getrenv`, `getgenv`, `loadstring`, `fireclickdetector`, `queue_on_teleport`, `getpropertyvalue`.
- `task.wait(3)` bare at statement level is a syntax error — wrap: `if task then task.wait(3) end` or use inside function/loop body where it parsed fine in scripts.
- TeleportService dead (TS:Teleport no-op, TeleportAsync server-only); rejoin via `LP:Kick()` or direct `HumanoidRootPart.CFrame` writes.

## Hooks (reinstall script pattern)

`_G.__icey = {raw = {}, calls = {}, bc = 0}`:
1. Broadcast: `Booths_Broadcast.OnClientEvent:Connect(function(p1, p2) ... end)` — stores `{args={p1,p2}, t}` in `raw` (cap ~3000).
2. RF capture: `getrawmetatable(Booths_RequestPurchase)` → replace `__index` with busy-flag wrapper; when key == "InvokeServer", snapshot args (shallow-copy tables one level) into `store.calls`, then call real.

Rebuild live index from raw after waiting: last broadcast per `BoothID` wins; listings under `b.Listings` keyed by uid GUID.

## Purchase matrix results (fresh client, booth "13", live listings)

Live picks (booth 13): Spinny Wheel Ticket 1000💎 (_am=13), Mini Lucky Block 1500 (_am=16), Charm Hammer 2000 (_am=3), TNT Crate 2200 (_am=30), Large Gift Bag 5500 (_am=30), Crystal Key 9800 (_am=29)…

Fired 10 shapes, ALL returned clean `false` (no assert error, no stack overflow):
1. `rf:InvokeServer("13", {ItemData = ID})` → false
2. `{ItemData = ID, fingerprint = fp}` → false
3. `{ItemData = ID, fp = fp}` → false
4. `{Item = ID, DiamondCost = cost}` → false
5. `{listing = L}` (full listing table) → false
6. `{uid = pick.uid}` → false
7. `{stackKey = tostring(uid)}` → false
8. `rf:InvokeServer("13", uidString)` (bare uid as payload) → false
9. `rf:InvokeServer(13, {ItemData = ID})` (NUMERIC boothID) → false
10. `rf:InvokeServer(13, {ItemData = ID, fingerprint = fp})` → false

**Key finding: numeric boothID passes the line-637 assert; string boothID asserts.** So first arg is a number. All payload shapes still rejected → the payload content/key is wrong, or more args expected, or server checks listing state (ReadyTimestamp/seller online/ownership).

Old-client result (corrupted, less reliable): `uid+fingerprint(strBid, uidStr)` → stack overflow; balance unchanged.

`store.calls` capture = 0 — game UI never fired the RF because we never drove the real booth UI flow.

## BoothCmds bytecode strings (54,014 bytes, 415 strings ≥5 chars)

Purchase-flow relevant:
- `Booths_RequestPurchase`, `BoothPurchase`, `PromptPurchase`, `PromptPurchase2`, `PurchasePrices`, `PurchaseMode`, `BoothSell`
- `You can only buy one listing at once!` ← payload is ONE listing
- `You cannot afford that!` / `Purchase %* of these for %* diamonds?` / `Purchase these items for %* diamonds?` ← quantity prompt
- `Listings!That item is no longer available!` / `Seller has left the game!&Seller's booth is no longer available.`
- `DiamondCost`, `stackListings`, `Listing`, `ListingUID`, `sortListingFrames`, `warmupBuyButton`, `warmupListingButton`
- `MaxQuantity`, `List %* of these for %* Diamonds each?`, `Booths_CreateListings`, `Booths_CreateListing`, `Booths_RemoveListing`
- `Booths_ClaimBooth`, `Booths_ChangeAppearance`, `Booths_Restore`, `Booths_WipeSavedListings`, `Select a Booth!`, `BoothOtherPlayer`, `promptOtherPlayerBooth2`, `BoothPrompt`, `updateBoothPrompt`
- `DiamondSink_BoothTax_Mult`, `boothTaxTerms`, `BoothMaxSlots`, `boothAutoResolution`, `IsRAPVisible`, `ProductId`
- Buy flow strings: `Purchase this item for %* diamonds?`, `This listing costs much more than usual. Are you sure you'd like to buy it?`

## CONFIRMED purchase payload (2026-12-23, PID 28488, live purchase ✅)

Full BoothCmds decompile (`decompile(RS.Library.Client.BoothCmds)`) revealed the flow: Buy button → `promptOtherPlayerBooth2(seller)` (gated by `VerifyPlayerMagnitude(LocalPlayer, boothPos, 100)`) → opens BOP GUI → `PromptPurchase2` fires the RF directly:

```lua
-- EXACT working call (verified: res=true, balance 5,157,691 → 5,157,681, −10💎):
local LuaScanner = require(RS.Library.Modules.LuaScanner)   -- client module, works via require
local BF = require(RS.Library.Util.BoothBuyFingerprint)

local scanner = LuaScanner.Create(-1)
local fp = BF.Of(listing, qty)   -- listing = full listing table from booth state

RS.Network.Booths_RequestPurchase:InvokeServer(
    sellerUserId,                      -- arg1: seller's Player.UserId (NUMBER), NOT boothID
    { [listingUID] = qty },            -- arg2: map listing-uid-GUID → quantity
    scanner,                           -- arg3: LuaScanner token (executor fingerprint)
    { [listingUID] = fp }              -- arg4: map listing-uid-GUID → fingerprint
)
```

Why the old matrix failed: arg1 must be the seller's **UserId** (10098427156), and arg3 (LuaScanner token) + arg2/arg4 uid-keyed maps were missing.

### LuaScanner token schema (`RS.Library.Modules.LuaScanner`, decompiled)

```lua
LuaScanner.Create(level?) -> {
    Caller = {                       -- from debug.info(level+3, "slnaf") + debug.traceback
        SourceIdentifier, LineNumber, FunctionName, ParameterCount,
        Variadic, Handle, Traceback,
        ScriptType?, ScriptClass?, ScriptPath?,   -- if `script` found in caller env
    },
    getgenv = true?,                -- set if getgenv exists in env (executor)
    settings = true?,               -- set if settings() pcall succeeds (executor)
}
```

Server presumably validates `getgenv`/`settings` flags (executor detection) + Caller shape. Any client-side `LuaScanner.Create(-1)` works.

### BoothBuyFingerprint schema (verified on Enchant listing)

`BF.Of(listing, qty)` → `{p = DiamondCost, c = item.class, pt = <number, 0 for Enchant>, id = item.data.id, am = <qty-related amount>, tn = item.data.tn?, sh = <bool>}`.
For the purchased Enchant "Treasure Hunter" (tn=4, _am=39150), qty=1: `{p=10, c="Enchant", pt=0, id="Treasure Hunter", am=1, tn=4, sh=false}`.

### Listing discovery (client-side, no GUI needed)

`Workspace.__THINGS.Booths[model].Pets` (SurfaceGui) → `PetScroll` → frames named by listing uid GUID → `Buy` TextButton + `Cost` TextLabel ("10", "196k", "400m"). Live booth state (incl. full `Item` table for fingerprint) is in the Buy button's Activated connection upvalues: `getconnections(buy.Activated)[1]` → `getupvalues(conn.Function)` → find table with `.Listings` and `.PlayerID` → `state.Listings[uid]` gives the listing.

### Verification method

- Re-invoke same listing after purchase → `false`, balance unchanged (listing consumed server-side).
- Client PetScroll frames go stale after purchase (frame persists until scroll rebuild) — don't trust frame presence as listing state.
- Inventory store (`InventoryCmds.State().container._store`) updates via broadcasts; `_byType.<Class>._byStack.<stackKeyJSON>` / `_byUID.<uid>`.

## CONFIRMED terminal search + targeted server hop (2026-12-23, live ✅)

From the cached `Trading Terminal` client script + `MigrationCmds.TerminalTeleport` source, live-probed on PID 28488:

```lua
-- Search (hit verified: booth=13, job_id=0f30a555-4129-4f3a-aebb-816eec83d481,
-- place_id=15502339080, user_id=440875422 for Egg / {"id":"Exclusive Egg 75"} / min=1):
local result, reason = RS.Network.TradingTerminal_Search:InvokeServer(className, stackKeyJSON, minAmount, voiceEnabled)
-- hit: {booth, job_id, place_id, user_id}; miss: nil + optional reason string.

-- Join the found server (field names from TerminalTeleport source):
game:GetService("TeleportService"):TeleportToPlaceInstance(
    result.place_id, result.job_id, game.Players.LocalPlayer, nil, {
        IsTerminalTeleport = true,
        TargetBoothId = result.booth,        -- number
        TerminalStackKey = stackKeyJSON,
        TerminalClassName = className,
    })
```

Semantics verified live:

- **Class matters**: an item indexed under `Egg` misses under `Pet` ("That item isn't available to search." when the class/stack combo isn't indexed at all; nil reason = searchable but no seller found).
- **minAmount must be ≥ 1** — `minAmount = 0` triggers a server assertion (`ServerScriptService.Library.TradingTerminal:132`).
- **StackKey** (`AbstractItem.StackKey` source + live check): copy the item's `_data`, keep only string keys, strip `_am`, `_lk`, `_to`, `_uq`, then `FastJSON.Encode` (`RS.Library.Universal.FastJSON`); result cached in `_stackKey`. Examples: `{"id":"Exclusive Egg 75"}` (Egg), `{"id":"Angel Lamb","pt":1}` (Pet). `ExactStackKey` strips only `_am`, `_lk`.
- Item resolution for a name-only target: `Types.<Class>.Directory[name]` for definitions; `TTU.ByClasses({class})` identities matched by `.id` give exact per-variant stack keys.

`Travel to Trading Plaza` RF remains the generic random-plaza hop fallback; the terminal + `TeleportToPlaceInstance` path is the primary targeted route in `Scanner:hop`.

## Next steps

1. Repo work: providers in `src/` (catalog from Types Directories + ByClasses, listings from RF search + broadcast capture, wallet from leaderstats, stackKey builders), wire into `src/tabs/Sniping.lua`, lune tests per `tests/presets.luau` pattern, branch + draft PR per `.opencode/skills/iceylands/references/checks.md`.
2. Sniper purchase module: replicate the confirmed 4-arg call (LuaScanner.Create client-side, BoothBuyFingerprint.Of on captured listing).
3. Trace the unexplained −2,000,000💎 drop (7,157,691 → 5,157,691) via transaction/history remotes.
4. Sample larger listing set (multiple classes, `_uq`/`pt`/`sh` variants) to finalize ItemData/fingerprint schema for Pet/Fruit/Misc. Current known: Pet `{uid, data={id, _uq={_oc, ch, _cu, _ct, xp, _ol}}, class='Pet'}`; Fruit `{uid, data={id='Apple', _am=50000}, class='Fruit'}`; Misc `{uid, data={id='Spinny Wheel Ticket', _am=13}, class='Misc'}`; Enchant `{uid, data={id='Treasure Hunter', _am=39150, tn=4}, class='Enchant'}`.

## CONFIRMED sell flow (2026-12-26, PID 8256)

- Claim: `RS.Network.Booths_ClaimAnyBooth:InvokeServer()` (no args) returns `true` only when standing near a free booth's `Interact` part; verified live — serk2 (53856956) owns a booth after teleporting to one. `Booths_ClaimBooth:InvokeServer(boothIdAttrString)` targets a specific booth (id from the interact part's `ID` attribute). `Booths_GetInitialState:InvokeServer()` returns nil regardless — useless.
- List (booth "List" button, BoothCmds ~885–980):
  - Slots: `min(ctrl.BoothSlots, clamp(math.floor(FFlags.BoothMaxSlots), 4, 100), default 25) - #existingListings`.
  - Confirmations (`promptDiamonds`, `Message.New`) are client-side only; RFs take final values directly.
  - Single stack: `Booths_CreateListing:InvokeServer(uidString, pricePerUnit, amount)` → `(success, errOrMsg)`.
  - Batch (same per-unit price): `Booths_CreateListings:InvokeServer(arrayOfUidStrings, pricePerUnit)` → `(listedCount, errOrMsg)`; partial listing when slots run out is normal.
  - Inventory selection is a `uidString → amount` map; first RF arg is the UID string.
- Client warns (not enforces) when price < 75% RAP for Huge/Titanic/Gargantuan pets.
- Full plan for the Sell tab/feature: `docs/sell-feature-plan.md`.

## Repo state

- main clean at merge of PR #8 (3bcc667). Stale local/remote `ui/*` branches exist.
- `src/` = UI skeleton only; `src/shared/Constants.lua` guard = universe 3317771874, places 15502339080 (Normal) / 15588442388 (Pro).
- ✅ Purchase verified live: 1× Enchant "Treasure Hunter" (tn=4) for 10💎 from seller Tumemzu12 (UserId 10098427156), booth 17. Balance 5,157,691 → 5,157,681.
