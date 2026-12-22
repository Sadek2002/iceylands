# Iceylands

Iceylands is a modular Roblox UI preview. Booths uses a static sample catalog.
The UI does not scan a game, send purchases, teleport, move a character or change performance settings.

## Studio preview

Run `lune run tools/studio.luau` from the repository root with Lune 0.11.
Insert the generated `Iceylands/IceylandsPreview.rbxm` under
`StarterPlayer > StarterPlayerScripts` in a private Studio place and press Play.
The model is Studio-only and includes the modules locally. It uses a snowflake
fallback without a network request. Right Shift minimizes or restores the window.
Use Settings to rebind the key or remove the UI.

## Booths

- **Items**: add, edit or remove up to 100 entries. Apply edits before changing tabs.
  Each entry has a separate whole-gem cap. Values such as `20.3M` are accepted.
- **Catalog**: choose from 12 sample names. Prices are illustrative, using the
  lowest observed price per name in the sample. The count shows how many saved
  rules have at least one sample within their cap. No individual UIDs are included.
- **Timing**: Auto Hop reveals a single Normal or Pro plaza selection. Normal
  is the default. Turning Auto Hop off preserves the selection. Existing custom
  place IDs are retained until a plaza is chosen. These are preview preferences
  only. They do not check access, change the experience restriction or teleport.

## Presets

Settings saves the current UI under the entered name. Saving an existing name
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

Run `lune run tests/presets.luau` for JSON, persistence, invalid input and
Booths callback tests. The test uses in-memory files and no running game.
