# Iceylands

Iceylands is a modular Roblox booth sniper for Iceylands (the PS99-style UGC
booth game). It scans Trading Plaza booths against your watchlist, buys matching
listings with diamonds and hops servers to find them. The UI is scoped to the Iceylands universe
and its Normal and Pro places; other games are ignored.

## Glacier for Studio

Run `lune run tools/studio.luau` from the repository root with Lune 0.11.
Insert the generated `Iceylands/Iceylands.rbxm` under
`StarterPlayer > StarterPlayerScripts` in a private Studio place and press Play.
The model is Studio-only and includes its UI modules locally. It starts with an
empty watchlist. Use **Add item** or import JSON under **Presets**. The editor
accepts an optional RAP for the exact selection. Changing the item or finish
clears that price. Saving above RAP or without a price requires confirmation.
The Budget tab records limits as preferences. There is no live balance, external
messaging, scanning, purchasing or server hopping in this model.

The intro shows the active preset and item count over falling pixel snow.
The progress bar tracks the intro animation. Reduced motion skips the intro.

Press Right Shift or the minimize button to collapse the window into a floating
snowflake. Drag the circle with a mouse or finger and tap it to restore the
window. The window and icon remember their separate positions during the session.
The icon is drawn locally. The small white snow trail only appears during a drag.
Reduced motion disables the trail and skips the window and tab transitions.
Use Settings to rebind the key or remove the UI.

## Existing client

- Search by name, class or UID. Use **New item** to create a rule.
  The list supports 100 rules.
- The new-item editor has a **Catalog search** box that queries the game's live
  item directories (pets, eggs, currency). Click a result to adopt its id, class
  and icon; the editor previews the display name and image. List rows show the
  directory icon when the game provides one.
- Each rule has its own gem cap. Enter whole gems or a shorthand like `20.3M`.
  The **RAP** column shows the game's pushed RAP value for the listing; it stays
  `—` when unavailable.
- Watchlist names usually hold the directory id, so matching accepts the id or
  the resolved display name, exactly or as a substring for partial rules.
- **Edit** opens a draft. You can switch tabs without losing the draft.
  Apply or cancel your changes, or confirm removal to delete an item.
- **Save preset** in the header saves the current list and settings to the active
  preset. Unapplied drafts are excluded.

## Sniping settings

Notifications pop up in the bottom right for matches, purchases and hop events.
They close after the configured duration or when you select **×**.

**Scan now** runs one scan pass and **Hop now** hops immediately. Auto hop waits
the hop delay (cancelable with a toast) before hopping when a target is found.
Choose the hop route:

- **Item hop (terminal)** searches the Trading Terminal for a server holding the
  target item and teleports straight to that booth's server, falling back to a
  random plaza hop. Other watchlist items are still checked at the price there.
- **Regular hop (plaza)** joins any random Trading Plaza server.

Auto hop reveals a single Normal or Pro plaza choice, idle time and cooldown.
Turning it off keeps the selection. Single Item mode targets one item with its
own max price, independent of the watchlist; Item List mode uses the enabled
rules. The gem reserve and the session spending cap are separate limits and
carry across hops and preset loads.

## Presets

Enter a name to save a separate preset. Saving an existing name
replaces that preset. Load restores a snapshot. Export shows JSON in the text
field and copies it when clipboard support is available.

Studio uses session storage. Export JSON to keep settings across sessions.
With local file support, the last saved preset loads from
`Iceylands/ui-presets.json`. An unreadable store is left alone. Legacy
`config.json` is never loaded automatically.

Import accepts an exported preset, a filter export with `Filters` containing
`Match`, optional `Class` and `MaxPrice`, or an array like this:

```json
[
  { "name": "Exclusive Egg 75", "class": "Egg", "maxGems": 160000000 },
  { "name": "Huge Robot", "maxGems": "20.3M" },
  { "uid": "12345678-1234-1234-1234-123456789abc", "maxGems": 12000 }
]
```

An array replaces only the item list. Names are case-insensitive, exact by
default, or substring matches with `"partial": true`. A UID takes priority over
a name and is stored without hyphens.
Import edits the working copy. Save to update a named preset.

## Tests

Run `lune run tests/presets.luau` for JSON, persistence and validation tests.
Run `lune run tests/ui.luau` to exercise the UI with simulated input and local
Roblox instances. Run `lune run tests/sniper.luau` for wallet budget math,
booth matching, scanner modes, hop routes and session spend. None of the
suites require a running game.
