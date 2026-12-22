# Iceylands Booth Purchase — Reverse Engineering State

Saved end of session, Dec 22 2026. Live client was serk2 (userId 53856956), PID 5324, PlaceId 15502339080 (Normal), balance 5,157,691 💎. `_G.__icey` store dies on every reload/rejoin — reinstall hooks after each join.

## Goal

Pin the exact `Booths_RequestPurchase` payload so the sniper tool can buy listings via RF, then wire real providers (catalog / listings / wallet / stackKey) into `src/`.

## Live environment facts

- Currency: **💎 Diamonds** (leaderstats, exact stat name `"💎 Diamonds"`), not gems.
- Network remotes: `ReplicatedStorage.Network` (~859 children). Key ones:
  - `Booths_Broadcast` (RemoteEvent): `(playerUserdata, boothStateOrNil)`. boothState = `{BoothID=<STRING e.g. '13'>, BoothDirID=<STRING, can be 'Hacker'>, LifetimeSales, PlayerID, Sitting, Listings={[uidGUID]={DiamondCost, Timestamp, ReadyTimestamp, ItemData}}}`. Sometimes `a2 = nil`.
  - `Booths_RequestPurchase` (RemoteFunction): server handler in `ServerScriptService.Library.Booths`, asserts at lines 637–639.
  - `TradingTerminal_Search(class, stackKeyJSONString, minAmount, voiceEnabled)` at `ReplicatedStorage.Network.TradingTerminal_Search` — works; hit = `{user_id, place_id, job_id, booth}`, miss = nil. No price (price comes from broadcast).
  - Others unprobed: `Auction:*`, `LD_Read`, `SM_Query`, `Map_GetReplicatedState`, `CustomEggs_Get`, `TradingScreens_Get`.
- Catalog sources (all client-readable):
  - `require(RS.Library.Util.TradingTerminalUtil).ByClasses({"Pet"})` — 20 classes for Pet query (canonical terminal catalog).
  - `RS.Library.Items.Types.Types.Pet.Directory` — 3,958 pets; `Types.Egg.Directory` — 619; `Types.Currency.Directory` — 64.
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

## Next steps (tomorrow)

1. **Find the real UI interaction path**: `Booth` part children, server-side proximity trigger, or "Select a Booth!" screen. Teleport char to a booth (CFrame write works), then find what opens `BoothOtherPlayer` in PlayerGui. Drive it with `fireclickdetector`/`fireproximityprompt` if detectors exist deeper, or find the client function (BoothCmds registers via side effect — inspect `getconnections` on booth part events, or hook `Booths_Broadcast` handler to see what UI state changes).
2. **Let the real UI fire `Booths_RequestPurchase`** once → rf hook captures the exact payload in `store.calls`. That's the ground truth shape.
3. If UI path is painful: disassemble BoothCmds bytecode around the `Booths_RequestPurchase` call site (constants table → find call instruction; Luau bytecode manual scan).
4. Test payload variations informed by strings: maybe `{ListingUID = uid, ...}`, `{[1] = listing}`, quantity field (`MaxQuantity`), or third arg.
5. Verify purchase by: listing uid gone from next broadcast of that booth + balance drop (properties work on fresh join).
6. Trace the unexplained −2,000,000💎 drop (7,157,691 → 5,157,691) via transaction/history remotes.
7. Dump `RS.Library.Shared.Functions.PromptPurchase` bytecode.
8. Sample larger listing set (multiple classes, `_uq`/`pt`/`sh` variants) to finalize ItemData schema. Current known: Pet `{uid, data={id, _uq={_oc, ch, _cu, _ct, xp, _ol}}, class='Pet'}`; Fruit `{uid, data={id='Apple', _am=50000}, class='Fruit'}`; Misc `{uid, data={id='Spinny Wheel Ticket', _am=13}, class='Misc'}`.
9. Then repo work: providers in `src/` (catalog from Types Directories + ByClasses, listings from RF search + broadcast capture, wallet from leaderstats, stackKey builders), wire into `src/tabs/Sniping.lua`, lune tests per `tests/presets.luau` pattern, branch + draft PR per `.opencode/skills/iceylands/references/checks.md`.

## Repo state

- main clean at merge of PR #8 (3bcc667). Stale local/remote `ui/*` branches exist.
- `src/` = UI skeleton only; `src/shared/Constants.lua` guard = universe 3317771874, places 15502339080 (Normal) / 15588442388 (Pro).
- No purchase has succeeded yet. Nothing spent.
