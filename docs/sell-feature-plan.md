# Sell Feature — State & Plan

Saved end of session, Dec 26 2026. Branch `codex/glacier-studio` (PR #50 open against main, head 07cd06d). Live client during RE: serk2 (UserId 53856956), PID 8256, place 15502339080. serk2 currently **owns a claimed booth** (claimed live via `Booths_ClaimAnyBooth` while standing near a free booth's Interact part).

## Owner's requirements (verbatim intent)

- New **Sell tab**: filter + list of items to sell, plus an enable toggle.
- When enabled: **auto-claim a free booth**, **auto-list** the items, **auto server-hop** when needed, handle confirmations. Owner said "as you need to confirm i think first" — unsure whether booth/listing actions pop game confirmations; RE below answers this.
- Sell list persists in config **alongside the buy list** ("there should be a buy list and a sell list or something").
- Respect booth slot cap.

## Sell protocol — fully mapped (decompile of `RS.Library.Client.BoothCmds`, 1705 lines)

### Claiming a booth

- `RS.Network.Booths_ClaimAnyBooth:InvokeServer()` — no args. Returns `true` only when the character stands near a **free** booth's `Interact` part; `false` otherwise. Live-verified: teleported next to a free booth → `true`, serk2 owns a booth.
- Alternative: `Booths_ClaimBooth:InvokeServer(boothIDAttributeString)` — from the booth model's interact (`u25:GetAttribute("ID")`), used when a specific booth is targeted.
- `Booths_GetInitialState:InvokeServer()` returns nil both before and after claiming — useless as-is.
- Booth models live at `workspace.__THINGS.Booths` (~16–20 Models named "Model", no attributes). Parts: `Table`, `Info`, `Pets`, `Backface`, `Interact`, `Booth`. Free-vs-claimed detection still needs a method (check `Booth` part attributes, `Booths_Broadcast` states, or just try ClaimAnyBooth).

### Listing items (the sell flow itself)

From the booth "List" button flow (BoothCmds lines ~885–980):

- Inventory selection is a map `uidString → amount` (`v155`).
- Slot math: `BoothSlots = min(ctrl.BoothSlots, clamp(FFlags.BoothMaxSlots floor, 4, 100) or default 25) - #existingListings`. So the cap is **default 25, clamp range 4–100**.
- Two RF calls (confirmations are **client-side prompts only** — `promptDiamonds` price input + `Message.New` yes/no; the RFs themselves take the final values, so we can call them directly with no UI):
  - **Single stack**: `Booths_CreateListing:InvokeServer(uidString, pricePerUnit, amount)` → `(success, errOrMsg)`.
  - **Many stacks at one price**: `Booths_CreateListings:InvokeServer(arrayOfUidStrings, pricePerUnit)` → `(listedCount, errOrMsg)`. If `0 < listedCount < requested`, rest failed (server message shown). Partial success is normal when slots run out.
- `v156` (first arg) is the **inventory UID string** (the map key), not the item instance.
- Price prompt: game warns (client-side) if price < 75% of RAP for Huge/Titanic/Gargantuan pets; no server-side floor visible in the client code.
- Errors come back as strings (`Message.New(v169, {err=true})`), e.g. "voucher"-flavored messages handled specially.

### Related remotes seen (unprobed)

`Booths_RemoveListing`, `Booths_DiscardBooth`, `Booths_DismountBooth`, `Booths_RequestSit`, `Booths_Restore`, `Booths_WipeSavedListings`, `Booths_GetIdWithStackKey`, `Booths_HasListingStackKey`, `Inventory` / `InventoryCmds` (InventoryCmds has no CreateListing code; it's the inventory store side).

### Inventory access (for building the sell list UI)

`require(RS.Library.Client.InventoryCmds).State().container._store._byType.<Class>._byStack` — per docs; stacks keyed by stackKey JSON. Item instances are `AbstractItem`-derived (`GetId`, `GetUID`, `GetAmount`, `StackKey`, `Clone`, `SetAmount`).

## Pricing decision (to confirm with owner or default sensibly)

RAP is already available client-side via `src/core/Rap.lua` (`Rap.For(entry)` using `RAPCmds.Get`). Options:
1. Sell at RAP (game's "Recent Average Price") — natural default.
2. Owner-set price per sell row (like buy rows' maxGems).
3. Multiplier over RAP.
Recommended: per-row optional price, falling back to RAP when unset. Note CreateListings prices **all selected stacks at the same per-unit price**, so a batch call needs uniform pricing; mixed prices = one CreateListing per price group.

## Implementation plan (next session)

1. **Presets schema** (`src/core/Presets.lua`): add `SellEnabled` (bool) and `SellItems` (list of sell rows, same shape as `Items` rows: name/class/finish/amount + optional price) to `Presets.Defaults()` and `Presets.Validate` (remember the `retired` unknown-field rejection — new fields must be added there). Sell rows persist inside the active preset like buy rows.
2. **`src/core/Selling.lua`**: controller module.
   - `Claim()`: find free booth near `workspace.__THINGS.Booths` → teleport character next to its Interact part → `Booths_ClaimAnyBooth:InvokeServer()`; retry other booths.
   - `List(rows)`: read inventory store, match rows via `Booths.itemMatch`-style matching (reuse `src/core/Booths.lua` matcher), respect slot cap (default 25, clamp 4–100), batch by uniform price via `Booths_CreateListings`, singles via `Booths_CreateListing`.
   - Price resolution: row price or `Rap.For(entry)`.
   - Auto-hop when no free booth / listing fails: reuse Scanner hop machinery pattern.
3. **`src/tabs/Selling.lua`** + register in `src/ui/Workspace.lua` (`window:AddTab("Sell", nil, SellingTab.Mount)`), modeled on `src/tabs/Items.lua` (filter + row list + enable toggle).
4. **Notifications**: reuse `src/core/Notifications.lua` for claim/list results ("Listed N of M").
5. **Tests**: lune tests per `tests/presets.luau` / `tests/sniper.luau` patterns — schema validate round-trip, slot-cap math, price grouping. Remember the scanner-test `disk` reset gotcha (`scanner.session:reset()`).
6. Run all suites (`tests/sniper.luau`, `tests/catalog.luau`, `tests/presets.luau`, `tests/ui.luau`, `tools/studio.luau`), `git diff --check`, commit on branch, PR.

## Open questions for the owner

- Pricing default: RAP vs per-row price vs multiplier (see above).
- Which classes to allow in the sell list (Pets/Eggs/Chests/Misc all listable? Enchants?).
- Whether to auto-discard/re-claim the booth each session or keep the existing one if already owned.

## Session state

- Working tree clean at 07cd06d. PR #50 (capless Single fix) open. No sell code written yet — everything above is design + protocol.