# Iceylands

Iceylands is a modular Roblox booth sniper for Iceylands (the PS99-style UGC
booth game). It scans Trading Plaza booths against your watchlist, buys matching
listings with diamonds and hops servers to find them. The UI is scoped to the Iceylands universe
and its Normal and Pro places; other games are ignored.

## Studio preview

Run `lune run tools/studio.luau` from the repository root with Lune 0.11.
Insert the generated `Iceylands/Iceylands.rbxm` under
`StarterPlayer > StarterPlayerScripts` in a private Studio place and press Play.
The model runs only in Studio. It starts with an empty watchlist, includes all
its UI modules and stores presets for the session. Use **Watchlist** to try edits
and price confirmations, **Budget** to edit limits, **Presets** to import or
export JSON and **Settings** for window controls. No live catalog, scanner
or purchase module is packaged.

The intro shows the active preset and item count over falling pixel snow.
The progress bar tracks the intro animation. Reduced motion skips the intro.
When Auto hop resumes on another server, the draggable snowflake appears
immediately. The intro is skipped and the full window stays hidden until you open it.
Turning on Auto hop while editing keeps your current window open.

While minimized, tap **Stop auto hop** at the top center of the screen to
cancel the countdown. Auto buy and your budget stay unchanged. A teleport
already submitted can still go through. The button hides when you reopen
the window.

Press Right Shift or the minimize button to collapse the window into a floating
snowflake. Drag the circle with a mouse or finger and tap it to restore the
window. The window and icon remember their separate positions during the session.
The icon is drawn locally. The small white snow trail only appears during a drag.
Reduced motion disables the trail and skips the window and tab transitions.
Use **Settings** for low detail mode, alerts, the toggle key and UI removal.

## Low detail

Use **Settings** to turn low detail on and off. Iceylands stays
visible over a black background. When minimized, the snowflake and **Restore
graphics** remain available. The backdrop covers the scene. The 3D renderer
can still run behind it.

The toggle requests graphics quality 1 and reports whether the saved quality
changed or was already at level 1. Some clients do not allow this preference to
be changed. It pauses global shadows, enabled post effects on Lighting and the
current camera, and extra UI motion. It leaves Atmosphere and world objects alone.
The balance and offers displays stop polling while minimized.

Turning the mode off, removing the UI or starting a server change restores
the previous settings, including Automatic. A quality change made separately
in Roblox takes precedence. **Retry restore** appears if a write fails.
A forced client shutdown can prevent cleanup. Check Roblox graphics settings
if that happens.

To measure the effect, run `tools/PerformanceCheck.client.luau` as a separate
LocalScript alongside the updated Studio preview. Follow the OFF, ON, OFF
prompts in Output and keep the view and frame cap fixed. The sampler checks
the active mode and backdrop before and during each interval. Render times
are per frame. They do not measure total CPU utilization or power consumption.

## Watchlist

The opaque window shows scan progress and gem balance above the watchlist.
On desktop, use the sidebar for quick controls and saving the active preset.
On phones, use the bottom navigation and open **Sniping** for the same switches.
Turn off **Motion** in Settings to skip transitions, window snowfall and the
snow trail. Both snow effects stay on in low detail mode and respect Roblox
reduced motion. Snowfall behind the controls pauses while the window is minimized.

The watchlist has shortcut cards for Huges, Titanics and Gargantuans. Switch to
**Exclusives** for the 85%, 90% and 95% groups. Each card uses its own 48-frame
sprite sheet where local images are supported. The Single Item picker and selected-item
cards show the native tier badges, including one, two or three stars for
Exclusives. Watchlist groups keep their animated artwork. Individual items
use catalog thumbnails. A symbol remains visible if tier artwork cannot load.

Choose **One price** for all six finishes or **Per variant** to give each
finish a different maximum. A disabled price stays saved. Clear its field to
remove it. The tier switch pauses the group and restores only the finishes
that were on. Each separately priced finish has its own watchlist rule.
Named items keep their own rules. Overlapping legacy rules must be resolved
in the list before editing their group. Use **Show tier rules** in the sort menu
beside search to see those rows. The default table only shows individual items.

- Use **+ Add item** to search the catalog by display name or ID. Pick a result
  to fill in its class and identity. In Studio, enter the name and class manually.
- Choose **All Huges**, **All Titanics** or **All Gargantuan** for an entire
  pet tier. These rules require the `Pet` category and look for the tier text
  in the display name (or ID if the name is missing). They skip other and
  unknown categories. Choose **Any** in Watchlist to include Normal,
  Gold, Rainbow, Shiny, Shiny Gold and Shiny Rainbow under one maximum price.
  **Any** clears individual finishes and hides Shiny. Choosing a specific finish
  turns **Any** off. New tier rules still start at Normal.
  **Multiple** groups finishes under one price. **Add another finish** starts a
  separate rule for the next unused finish with a blank cap and no RAP override.
- Choose **All 85% Exclusives**, **All 90% Exclusives** or **All 95% Exclusives**
  in either picker. One, two and three stars correspond to those percentages.
  Each rule has its own price and finish selection. Only pets qualify. A known
  pet ID takes priority over the display name. Unknown IDs can use a unique
  directory name. Missing or ambiguous levels do not match.
- Enter whole gems or shorthand like `20.3M`. The watchlist and item editor
  refresh RAP from the game for specific items and individual pet finishes.
  Type a RAP to override it, or clear the field to use live prices again.
  Presets keep manual overrides only. Groups and multi-finish rules have no
  single live RAP. **Review** shows rules with missing RAP or a cap above RAP.
  RAP is advisory and never changes your maximum price.
- Search up to 1,000 saved rules by name, class or UID. Sort by item, variant,
  maximum price or RAP. Select the **Active** heading to see disabled items,
  then **Disabled** to see enabled items. On any screen, select **Enabled**
  and tap it again to switch between the two views. **All items** clears the
  status filter. Only the switch on a row changes whether that rule is active.
- Watchlist names usually hold the directory id, so matching accepts the id or
  the resolved display name. Partial rules are for manual alerts only.
- Catalog searches use a sorted, case-insensitive index built across frames.
  Typed searches wait 120 ms for a pause in typing. Entries with the
  same ID in different classes remain separate. A missing directory can
  become available later without a restart.
- Select a row to edit it. Wide windows open a side panel. Phones open the editor full screen.
  Apply or cancel your changes, or confirm removal to delete an item.
- **Save preset** stores applied Watchlist, Sniping and Sell edits. Settings,
  Budget and Quick controls save immediately without including pending rule
  changes. Text fields commit on Enter or when you leave the field.

## Sniping

Notifications pop up in the bottom right for matches, purchases and hop events.
They close after the configured duration.

See [Auto Sell](docs/sell-feature-plan.md) for per-item pricing, stack limits and listing safeguards.

New installations start with an empty list. To keep Auto buy, Auto sell or Auto hop
after restarting Roblox, turn on the desired switches and save the active
preset. Quick controls save the switch and any linked automation changes.
Turn on **Auto sell** in **Sniping → Automation**, **Quick controls** or **Sell**
to pause Auto buy and Auto hop. Turn **Auto buy** back on to buy and list
in the same plaza. Auto hop stays off until you stop selling, then resumes
if it was on before and the buy target is still valid. Manually changing
Auto buy or Auto sell ends a timed or balance cycle.
Manually loading a preset pauses automation. Importing creates a paused copy.

In **Single Item**, click **Select item** or **Change** to choose an enabled
watchlist item or tier. Search by name, ID, category or finish. Selecting a
row applies it immediately. Only exact named items and tiers are available.
A tier uses regular hops because it has no single item ID.

Change the maximum price in **Watchlist**. Single Item follows that price
and the rule's RAP override. **Clear** removes the selection only. Removing
or disabling the selected rule, or changing its identity or finish, clears
the selection and pauses Auto hop in Single Item mode.

**Include watchlist** is on by default in Single Item. The selected target
determines the hop destination. In each server, both the target and enabled
watchlist rules count for Manual alerts, Auto buy and the Auto hop countdown.
A listing that matches several rules uses the lowest matching maximum and
is processed once. Turn this switch off for target-only checks. An applied
target is still required. Item List mode also uses the lowest matching cap.
An older Single Item session already in transit keeps target-only checks
until you turn on **Include watchlist**.

Your own listings count toward booth coverage but never appear as matches.
Every active rule needs a positive whole-number maximum. A missing price
never authorizes unlimited spending.

Presets save the selected rule's identity. Older presets link to the matching
watchlist rule and ignore the old separate price. If there is no exact match,
choose a new target before resuming Single Item mode.

**Auto hop** requires an applied Single Item target or at least one enabled
rule in Item List, depending on the active mode. Partial rules count only in
Manual mode. Clearing the last usable target or switching to a mode without
one turns Auto hop off and cancels its countdown. Enable it again when ready.

**Timing** allows a 0.5–5 second scan interval, 0.5–60 second hop delay,
0.5–10 second retry cooldown and 1–10 attempts per listing. Older settings
outside these ranges move to the nearest endpoint.
**Hop delay** defaults to seven seconds when all visible booths are ready.
Auto hop checks every 0.5 seconds, even while
a server lookup or purchase is waiting for a response. These extra checks
are read-only. Only one purchase or hop can be in flight. A busy client can
still delay an individual check.

**Booth coverage** appears in the header and below the minimized stop button.
The count includes booths with at least one readable listing and completely
loaded empty booths. A partial read shows the number of offers checked.

When a listing lacks a category, the scanner waits for the Pet and Egg
directories and checks the exact item ID against the loaded catalog.
**Ambiguous ID** means multiple categories share the ID. **Unknown item ID**
means no loaded category contains it. Those listings stay unreadable until
the catalog or listing supplies enough information. A display name or
watchlist selection alone never supplies a missing category.

If a booth stalls, Auto hop allows **10 seconds** for loading when there
are readable offers. A loaded plaza with no claimed booths also uses that
timeout. The timeout overlaps the hop delay and cooldown. A longer configured
wait still applies. If the booth folder never appears, Auto hop allows
**30 seconds** for the game to load. When no booths are claimed or the
folder is still missing at the deadline, both modes look for a different
public plaza without waiting for the trading terminal. If claimed booths
appear during the lookup, the scanner stays and checks them first.
An incomplete scan of claimed booths with zero readable offers still
waits for a usable scan every half second.

Destination lookups time out after **8 seconds**. If the terminal times
out, Auto hop tries a public plaza. If the public list times out, the
usual wait and cooldown apply before retrying. This timeout never
repeats a submitted teleport or purchase.

Partial scans still check all readable offers. After the timeout, an
unreadable booth may contain a missed match. If all booths become ready
before departure, the normal empty wait starts fresh. The live preview
shows up to eight offers, while the scanner checks the whole list.

**Max per item** applies to each unit, including existing saved rules. Four
eggs at 156M each qualify under a 160M maximum. Auto buy checks the full
624M against the balance, reserve and session limit before requesting that
stack. If it cannot afford the entire stack, it skips the purchase. A confirmed
stack is counted once even when a refresh briefly shows the old listing.
The first busy reply for a listing gets a two-second wait without consuming an
attempt. Further busy replies follow the regular attempt limit and cooldown.

In both **Manual** and **Auto buy**, an ice-blue outline marks each booth
with a matching offer. It clears on the first scan without a match there.
The bottom-right alert groups matching offers by ascending unit price. Scroll
to see more than three. The alert closes automatically after **Alert duration**
without hiding the outlines. A find means the listing matched
your rules. A separate **Bought** notice confirms a purchase.

When a match pauses Auto hop, the minimized view keeps a summary under the
booth count. It counts matching listings, so one stack of four eggs is one
match. The preview shows the cheapest listing, quantity and unit price.
Tap **View all** to reopen the latest matches after the alert expires.
The summary clears when the last match disappears.

Open **Settings → View alerts** in the same plaza to see purchase declines.
The history shows the item, stack size and reason. The final decline is
marked **Attempt limit reached**. Further scans of that listing do not
repeat the alert.

Manual leaves matching listings for you. Auto buy uses the existing purchase,
budget and retry checks. Both modes stay while a listing meets the active
filter and price cap, even if the remaining budget prevents a purchase.
When the last match disappears, the next empty scan starts a fresh wait.

Both automatic routes recheck coverage and matches after looking up a
destination. A new match or a change between complete and partial coverage
cancels departure and starts a fresh wait on the next empty scan. The countdown
warning fits inside the delay. Cooldown runs concurrently with the empty
wait.

Drag the slider or type seconds in half-second steps. When loading older
profiles with the original 45-second idle setting and an edited, positive
hop delay, the edited delay becomes the entire wait. Other older profiles
keep the combined idle and countdown duration. Turning off Auto hop cancels
the countdown and restores the regular scan interval.
Older presets keep their place ID for compatibility.

### Server changes

Regular hops pick a public server with a free slot in your current plaza
(Normal or Pro). They exclude your current server ID. If the list is
unavailable or has no alternative, Auto hop keeps checking and tries again
after the usual delay and cooldown. A named Single Item still searches the
terminal first and uses the regular route on a miss.

**Settings → Server changes → Auto-execute** is off by default. Leave it off
if another launcher already runs Iceylands. It only applies to server switches
and never starts Iceylands on launch. This account preference is saved
separately from shared presets and cannot be enabled by importing one.

A verified transfer between supported servers keeps Auto buy, Auto sell and Auto hop
as you set them, including when you use the in-game server menu. You can
switch without saving the preset first. The transfer carries the active
preset name, applied edits, watchlist, Single Item target, limits and session
total. Unapplied editor drafts and server-specific listing counters stay
behind. Saved presets are unchanged.

On arrival, startup waits for the local player and account ID before it
opens the window or reads the saved session. The destination consumes a
local transfer once for the same account within five minutes. If a regular
hop returns to the original server, Auto hop rechecks listings and retries
after the delay and cooldown. It prefers a different destination on retry.
A cleared transfer marker keeps automation paused on reload. Invalid transfer
data, conflicting spending history or an unresolved charge prevent resumption.
On a fresh launch, the active account's saved switches resume only with
usable rules and a valid spending session below its cap. Auto sell requires
an enabled, individually priced item. It can run without a buy watchlist.
Buying can resume alongside selling, but hopping stays paused until selling stops.

If a teleport fails and you stay in the current server, Auto hop resumes
checking listings. It waits for the normal empty interval and cooldown before
trying again.

## Budget

**Minimum gem reserve** sets the minimum remaining balance. **Maximum session spending** caps spending
across the session. Enter **0** to remove the cap. Each field saves when you leave it.
Budget denials do not count as attempts. Switching presets does not clear
confirmed spending. Only an explicit positive confirmation counts as success.

With file support, spending history is stored per account. A reload within
30 minutes of the last checkpoint keeps the total. After 30 minutes a reload
starts a fresh total unless a charge is unresolved. A cap requires writable
storage. Without file support, uncapped history lasts only in memory.

An unknown outcome, interrupted write or unreadable history pauses spending.
Check your balance and transaction history first. To start over, turn off
**Auto buy**, select **New session** and confirm the reset. A legacy shared
spending file requires the same confirmation because it has no account ID.
If another window changed the file, reload before continuing.

Each account has its own presets, spending history, webhook settings and
hourly reports, even in a shared workspace. **Paused • Check Budget** means
the current account needs attention. Open **Budget** to read the warning
before resetting anything. A pause can happen before the first booth scan.

## Notifications and Discord webhooks

Bottom-right notifications stay visible when the window is minimized. Tap
the header bell for up to 40 recent updates in this plaza.
In **Settings → Notifications → Alerts**, choose **Ping 17** (default), **Ping 19** or **Ping 3**.
Select **Play sound** to listen even when **Alert sounds** is off. Clients
without custom audio support use a built-in tone. The preview leaves the toggle and
alert history unchanged and sends no webhook.

**Settings → Notifications → Webhooks** offers five independent routes.
All start off. Paste a Discord webhook URL and enable the event. You can also
turn it on first and then paste the URL. Paste over a saved destination even
while the event is on. Invalid edits keep the previous URL. Disabling an
event keeps the URL for reuse. To remove it, select **Show**, clear the text
and leave the field. **Show** reveals a saved URL for 15 seconds. **Hide**
or minimizing the window conceals it immediately.

The account selector controls the username on receipts and hourly reports.
**Off** omits it, **Hidden** sends it under a Discord spoiler anyone can reveal,
and **Visible** shows it in the heading. Warnings and item finds omit it.

**Booth sales** uses the existing Auto sell webhook URL. It reports sales
from your booth even with Auto Sell off or an empty sell list. Receipts
for tracked automatic listings say **Auto sell**. Other listings, including
manual ones, say **Booth sale**. Each receipt shows the quantity sold,
per-item price and gross total. Choose **Visible** to show the seller.

A receipt requires a drop in listed quantity and a matching increase in
the booth sales counter. The two updates can arrive in either order within
five seconds. A removal alone sends nothing. Missing, ambiguous or late
updates can still leave a sale unreported.

**Hourly summary** sends a separate report for each enabled account shortly
after each clock hour while Iceylands is running. Paste a separate URL or
select **Use Purchases URL** to enable it using the current receipts URL.
The first report covers only the time since enabling it. Enable **Remember
on device** on each account to retain settings and hourly totals across hops.

The report counts confirmed Iceylands purchases and observed booth sales,
including manual listings. It works even with both individual receipt
routes off. Test messages never count. **Net gem flow** subtracts purchases
from gross sales in this hour. Buying unsold stock reduces this number.

**Realized P&L** compares the sale proceeds of matched units with their
recorded purchase costs before fees. The oldest tracked purchase of the same
class, catalog ID, tier and finish is used first, even across hours. Partial
sales use only the cost of the units sold. Units without a matching cost
count toward revenue but stay out of profit and its percentage. History
from before this feature contains no item costs. Unobserved activity such
as gifts, transfers and trades outside Iceylands can affect the match.
The ledger keeps up to 8,192 open purchase lots per account. Consecutive
purchases of the same item at the same price share one lot.

To compare accounts, use the same hourly webhook and thread on each account
with **Remember on device** enabled. When local file listing is available,
each report ranks realized profit among accounts with matched sales that
hour. The separate RAP ranking compares estimated returns on priced buys.
The best time of day combines those RAP estimates for each UTC hour over
seven days. Discord displays times in your local timezone. Ties share a
rank. Each report omits other accounts' names. Changing the summary
destination starts a new history. Reports are best effort and do not replay a
backlog after downtime.

**Send test** posts a sample to the configured channel with a
`[TEST]` label. It never triggers a purchase or changes a setting. **Delivered**
means Discord returned a message ID. The status shows rejected URLs and
connection errors. Delivery requires a client with HTTP request support.
The Studio model stays offline.

Every message, including **Send test**, shares your current gem balance once
in the footer. The balance is captured when the event is queued. A purchase
receipt marks the expected remaining balance as **estimated** if the wallet
has yet to reflect the charge. Missing balances appear as **Unavailable**.

**Item found** groups new listings in one message, with details for up to five
and a count of the rest. The current run remembers up to 4,096 seller/listing
pairs and their last queued unit prices. A refresh or a smaller stack at the
same price does not repeat the alert. A price change or a new listing can.
Changing the destination or restarting the script clears that history.

**Purchases** sends one receipt per confirmed purchase. One stack of eight
gets one receipt. Eight separate purchases can each get a receipt even at the
same price. Both routes include catalog thumbnails when available.

Both routes show estimated profit or loss at RAP for each displayed listing.
The matching rule's manual override appears as **Custom RAP**. Otherwise the
webhook uses live RAP for the exact item and finish when preparing the message.
Missing RAP leaves the estimate unavailable. The percentage uses the stack cost
as its denominator. For example, eight items at 156M each cost 1.248B. At 170M
RAP each, the estimated profit is 112M gems (+8.97%). This assumes resale at
RAP before fees. It has no effect on purchase limits or spending history.

Only public asset IDs go to Roblox's thumbnail service. If the lookup fails,
the card still goes to Discord without its thumbnail. Warnings cover hop notices,
budget issues and failures. No seller, server or numeric account IDs are sent.

URLs are secrets. On a new setup with file support, **Remember on device**
defaults on and stores enabled and disabled URLs in plaintext in an
account-specific file under `Iceylands/`. Turn it off to clear the file's
contents and keep URLs only in the current session.
URLs are excluded from presets, JSON exports and travel state.

## Presets

**New preset** defaults to **Empty**. Choose **Settings** to retain preferences
and spending limits without buy rules, sell rules or a target. **Save as** starts with
**Full setup**, including your current edits. **Duplicate** copies the last
saved version and leaves the active preset open. To replace another preset,
use **Overwrite with current setup** on its row and confirm.

The active card indicates unsaved changes. Load or reload a saved preset to
switch setups with automation paused. Session spending carries over.
**Export** produces JSON with `Name`, `Items` and `Settings`.
Use **Copy JSON** when clipboard access is available. To import, paste JSON,
select **Review** and check the name, item count and session limit before
confirming. Import adds a saved copy without switching. Duplicate names get
a suffix such as `(2)`.

Studio uses session storage. Export JSON to keep settings across sessions.
With local file support, each account loads its active preset from
`Iceylands/ui-presets-<userId>.json`. New accounts start empty.
Use **Export** on one account and **Import** on another to copy a setup.
The older shared `Iceylands/ui-presets.json` is never loaded automatically.
The last verified file contents are cached.
If another window changes the file, saving stops. Export your edits and reload
before saving again. Writes are verified against the file on disk.
The previous valid store is kept in the account's `.json.bak` file. If the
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
a name and is stored without hyphens.

Each preset supports up to 1,000 watchlist rules, including disabled rules
and separately priced finishes. Each preset or item array can use up to
1 MiB of JSON for import and export.

Each named item or pet tier can have separate rows for different finish sets. Order and
repeated finishes do not matter. A legacy `"finish": "Golden"` matches the
same selection as `"variants": ["Golden"]`. Omit both fields for any finish.
A UID is unique across rows regardless of finish.

## Tests

Run `lune run tests/webhooks.luau` for isolated webhook and storage tests.

Run `lune run tests/lowdetail.luau` for restoration, failure handling and camera swaps.
Run `lune run tests/performance.luau` to check the sampler with synthetic frame data.

Run `lune run tests/selling.luau` for offline pricing, capacity and cancellation tests.

Run `lune run tests/presets.luau` for JSON, persistence and validation tests.
Run `lune run tests/ui.luau` to exercise the UI with simulated input and local
Roblox instances, including the serialized Studio model and its startup guards.
Run `lune run tests/sniper.luau` for wallet budget math,
booth matching, scanner modes, hop routes and session spend. None of the
suites require a running game.

Run `lune run tests/safety.luau` for budget, cancellation and recovery checks.
Run `lune run tests/catalog.luau` for catalog availability and result parity.

Run `lune run tests/travel.luau` for simulated server changes and interrupted transfers.
