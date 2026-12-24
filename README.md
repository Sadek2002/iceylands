# Iceylands

Iceylands is a modular Roblox booth sniper for Iceylands (the PS99-style UGC
booth game). It scans Trading Plaza booths against your watchlist, buys matching
listings with diamonds and hops servers to find them. A 12-item sample catalog
stays available offline for testing. The UI is scoped to the Iceylands universe
and its Normal and Pro places; other games are ignored.

## Studio preview

Run `lune run tools/studio.luau` from the repository root with Lune 0.11.
Insert the generated `Iceylands/Iceylands.rbxm` under
`StarterPlayer > StarterPlayerScripts` in a private Studio place and press Play.
The model runs only in Studio. It starts with an empty watchlist, includes all
its UI modules and stores presets for the session. Use **Items** to try edits
and price confirmations, **Budget** to edit limits, **Presets** to import or
export JSON and **Settings** for window controls. No live catalog, scanner
or purchase module is packaged.

The intro shows the active preset and item count over falling pixel snow.
The progress bar tracks the intro animation. Reduced motion skips the intro.

Press Right Shift or the minimize button to collapse the window into a floating
snowflake. Drag the circle with a mouse or finger and tap it to restore the
window. The window and icon remember their separate positions during the session.
The icon is drawn locally. The small white snow trail only appears during a drag.
Reduced motion disables the trail and skips the window and tab transitions.
Use **Settings** in Studio or **Presets** in the regular UI to rebind the key or remove the UI.

## Items

- Search by name, class or UID. Use **New item** to create a rule or open
  **Catalog** to start with one of 12 sample items. The list supports 100 rules.
- The new-item editor has a **Catalog search** box that queries the game's live
  item directories (pets, eggs, currency). Click a result to adopt its id, class
  and icon; the editor previews the display name and image. List rows show the
  directory icon when the game provides one.
- Each rule has its own gem cap. Enter whole gems or a shorthand like `20.3M`.
  The **RAP** column shows the game's pushed RAP value for the listing; it stays
  `—` until the game sends one. Catalog rows show the sample gems price instead.
- Watchlist names usually hold the directory id, so matching accepts the id or
  the resolved display name. Partial rules are for manual alerts only.
- Catalog searches use a sorted, case-insensitive index. Entries with the
  same ID in different classes remain separate. A missing directory can
  become available later without a restart.
- **Edit** opens a draft. You can switch tabs without losing the draft.
  Apply or cancel your changes, or confirm removal to delete an item.
- **Save preset** in the header saves the current list and settings to the active
  preset. Unapplied drafts are excluded.

## Sniping settings

Notifications pop up in the bottom right for matches, purchases and hop events.
They close after the configured duration or when you select **×**.

New installations start with an empty list. Cold starts, loading a preset and
importing JSON all pause Auto buy and Auto hop. Review the current rules and
budget before enabling either setting. Single Item mode uses its own target.
Item List mode uses enabled rules. Partial rules never authorize a purchase.

Only one scan or manual action can run at a time. The scan interval has a
0.5-second minimum. Idle time must pass before the hop countdown starts.
Turning off Auto hop cancels the countdown. Destination selection is automatic.
Older presets keep their place ID for compatibility.

### Server changes

A hop between supported servers keeps Auto buy and Auto hop exactly as
you set them. It carries the active preset name, applied edits, watchlist,
Single Item target, limits and session total. Unapplied editor drafts and
server-specific listing counters stay behind. Saved presets are unchanged.

The destination consumes a local transfer once, for the same account and
a different server, within five minutes. A failed transfer, conflicting
spending history or unresolved charge prevents automatic resumption.
A fresh launch still starts paused.

### Spending history

The reserve limits the remaining balance. The session cap limits total spending.
Budget denials do not count as attempts. Switching presets does not clear
confirmed spending. Only an explicit positive confirmation counts as success.

With file support, spending history is stored per account. A reload within
30 minutes of the last checkpoint keeps the total. After 30 minutes a reload
starts a fresh total unless a charge is unresolved. A cap requires writable
storage. Without file support, uncapped history lasts only in memory.

An unknown outcome, interrupted write or unreadable history pauses spending.
Check your balance and transaction history first. To start over, switch to
**Manual**, select **New session** and confirm the reset. A legacy shared
spending file requires the same confirmation because it has no account ID.
If another window changed the file, reload before continuing.

## Presets

Enter a name to save a separate preset. Saving an existing name
replaces that preset. Load restores a snapshot. Export shows JSON in the text
field and copies it when clipboard support is available.

Studio uses session storage. Export JSON to keep settings across sessions.
With local file support, the last saved preset loads from
`Iceylands/ui-presets.json`. The last verified file contents are cached.
If another window changes the file, saving stops. Export your edits and reload
before saving again. Writes are verified against the file on disk.
The previous valid store is kept in `Iceylands/ui-presets.json.bak`. If the
main file is missing or unreadable, a valid backup opens in session-only
mode. Export a copy before repairing the store. Legacy `config.json` is
never loaded automatically.

Import accepts an exported preset, a filter export with `Filters` containing
`Match`, optional `Class` and `MaxPrice`, or an array like this:

```json
[
  { "name": "Exclusive Egg 75", "class": "Egg", "maxGems": 160000000 },
  { "name": "Huge Robot", "maxGems": "20.3M" },
  { "uid": "12345678-1234-1234-1234-123456789abc", "maxGems": 12000 }
]
```

An array replaces the item list and pauses automatic actions. Names are case-insensitive, exact by
default, or substring matches with `"partial": true`. A UID takes priority over
a name and is stored without hyphens. UID rows have no sample price comparison.
Import edits the working copy. Save to update a named preset.

Each exported preset or item array must fit within 65,536 bytes. Each named
item or pet tier can have separate rows for different finish sets. Order and
repeated finishes do not matter. A legacy `"finish": "Golden"` matches the
same selection as `"variants": ["Golden"]`. Omit both fields for any finish.
A UID is unique across rows regardless of finish.

## Tests

Run `lune run tests/presets.luau` for JSON, persistence and validation tests.
Run `lune run tests/ui.luau` to exercise the UI with simulated input and local
Roblox instances, including the serialized Studio model and its startup guards.
Run `lune run tests/sniper.luau` for wallet budget math,
booth matching, scanner modes, hop routes and session spend. None of the
suites require a running game.

Run `lune run tests/safety.luau` for budget, cancellation and recovery checks.
Run `lune run tests/catalog.luau` for catalog availability and result parity.

Run `lune run tests/travel.luau` for simulated server changes and interrupted transfers.
