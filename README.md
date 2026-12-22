# Iceylands

Iceylands is a modular Roblox UI preview. The snipe list uses a static sample catalog.
The UI does not scan a game, send purchases, teleport, move a character or change performance settings.

## Studio preview

Run `lune run tools/studio.luau` from the repository root with Lune 0.11.
Insert the generated `Iceylands/IceylandsPreview.rbxm` under
`StarterPlayer > StarterPlayerScripts` in a private Studio place and press Play.
The model is Studio-only and includes the modules locally.

The intro shows the active preset and item count over falling pixel snow.
The progress bar tracks the intro animation. Reduced motion skips the intro.

Press Right Shift or the minimize button to collapse the window into a floating
snowflake. Drag the circle with a mouse or finger and tap it to restore the
window. The window and icon remember their separate positions during the session.
The icon is drawn locally. The small white snow trail only appears during a drag.
Reduced motion disables the trail and skips the window and tab transitions.
Use Presets to rebind the key or remove the UI.

## Items

- Search by name, class or UID. Use **New item** to create a rule or open
  **Catalog** to start with one of 12 sample items. The list supports 100 rules.
- Each rule has its own gem cap. Enter whole gems or a shorthand like `20.3M`.
  Sample prices show the lowest matching example. UID rules have no sample price.
- **Edit** opens a draft. You can switch tabs without losing the draft.
  Apply or cancel your changes, or confirm removal to delete an item.
- **Save preset** in the header saves the current list and settings to the active
  preset. Unapplied drafts are excluded.

## Sniping settings

Use **Preview alert** to see a sample item notification in the bottom right.
Adding or applying an item with a matching sample at or below your cap also
shows the alert. It closes after six seconds or when you select **×**.
Alerts use the offline catalog and never indicate a purchase.

Set the scan interval and attempt limit. Auto hop reveals a single Normal or
Pro plaza choice, idle time and cooldown. Turning it off keeps the selection.
Imported custom place IDs remain until you choose a plaza. These are preview
preferences only and do not change which places are allowed.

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
a name and is stored without hyphens. UID rows have no sample price comparison.
Import edits the working copy. Save to update a named preset.

## Tests

Run `lune run tests/presets.luau` for JSON, persistence and validation tests.
Run `lune run tests/ui.luau` to exercise the UI with simulated input and local
Roblox instances. Neither suite requires a running game.
