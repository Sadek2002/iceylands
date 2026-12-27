# Auto Sell

Use **Sell → Add item** to choose an individual catalog item and, for pets,
the finish. Tier-wide rules for Huges, Titanics, Gargantuans and all three
Exclusive levels are available only on the buy watchlist. Loading an older
preset drops those sell rules and preserves individual item prices. A price is per item. Enabling Auto Sell applies the enabled rules
to **every matching stack**. Turning off a rule stops future submissions and
leaves existing listings in place.

## Quantities and replacements

Auto Sell uses the exact quantity, up to a local ceiling of 50,000 per stack.
For example, 1,726 Candycanes use one slot at the configured per-item price.
Excess units stay in inventory. The ceiling is a precaution and the booth
may reject a smaller quantity.

When a stack grows, Auto Sell can replace a listing it confirmed in this
booth. The original amount and unit price must still match a single visible
row. Manual listings, ambiguous reservations, partial sales and changes in
price are left alone. While the booth is full, replacements wait for space.

Removal and replacement are separate operations. After a successful removal,
Auto Sell waits for both the panel and the booth data to clear the old row.
It then checks ownership, rules, inventory, price and capacity again.
A declined removal puts only that stack on cooldown. An unknown outcome
holds that stack for manual review. Stopping after removal can leave it unlisted.

## Sell tabs

**All** shows every sell rule. **Active** groups items with a fixed price or a
Live RAP adjustment, including 0%. Each switch still controls whether the
item can be listed. **Needs price** shows unpriced items. Search filters the
selected tab.

## Copy from Watchlist

Select **Sell → Copy from Watchlist** to copy enabled rules with an exact
item identity. The action skips pet tiers, existing sell rules, partial
names and ambiguous matches. It preserves finishes and leaves buy rules intact.
New rows appear under **Needs price** with no price and the switch off.
An unpriced rule holds matching inventory even when another rule has a
price. Set a price and enable the row when ready. Save the preset to keep it.

## Balance cycle

Under **Budget → Balance cycle**, choose **Sell at or below** and **Buy again at**,
then enable **Switch by balance**. This replaces the timer. The defaults are
100M and 10B gems. Buying respects the higher of the lower threshold and your
minimum reserve. A stack that would cross the floor is skipped. When no
matching stack fits, selling can start a little above the floor.

Selling pauses buying and hopping. Buying resumes at the upper target or
early when priced stock and booth listings run out. Unpriced items stay
on hold. The **No sales timeout** also allows an early return after 15 minutes
without a sale. Set it to 0 to wait indefinitely for sales. Observed increases
in the booth sales counter restart the timeout. The cycle never lowers
prices or removes existing listings.

An early return requires a balance above the floor and remaining session
budget. If the balance is at the floor and nothing sells, add gems or adjust
the budget. The cycle cannot create funds. Switching modes does not reset
the spending limit. Save your watchlist and individual sell rules for reuse
after a restart.

## Timed buy and sell cycle

Enable **Sniping → Buy & sell cycle → Repeat cycle** with a valid buy target
and at least one enabled, priced sell rule. It starts with 60 minutes of
buying and alternates with 60 minutes of selling. Each duration accepts
1–240 minutes. The countdown shows when the next phase begins. Changing
the active duration adjusts the current deadline.

The sell phase suspends Auto Buy and Auto Hop. Returning to buying restores
Auto Hop only if it was previously on and the target remains valid.
Changing Auto Buy or Auto Sell manually ends the cycle. Switching off
Repeat cycle stops both phases and hopping. Leaving the sell phase stops
new listings and leaves existing listings in place. Spending carries over.

## Buying while selling

Turn on Auto Sell, then turn Auto Buy back on. Both use the current plaza,
and Auto Hop stays paused until Auto Sell is off. Purchases and listings
take turns so only one request can be in flight. Turning Auto Buy off
leaves Auto Sell running.

On a fresh launch, a saved Auto Sell switch can resume with at least one enabled
fixed or RAP price and a valid spending session below its cap. Sell-only presets
need no buy watchlist. A cleared or invalid transfer keeps automation paused.

## Prices and matching

- Set a positive whole-gem amount. A price below the reference value asks for confirmation.
- **Fixed price** is the default. Blank legacy rules stay disabled until priced.
- Select **Live RAP** for one exact item and finish. Enter a whole percentage
  from −99 to +100. For example, −5 lists at 95% of RAP, 0 at RAP and +5 at
  105%. Confirm the adjustment. The price is rounded to the nearest whole gem
  when preparing listings. Missing RAP or a zero price skips the stack.
  Existing listings keep their price. Use a fixed price for several finishes of the same item.
- Multiple matches at one price produce a single listing. Conflicting
  prices skip the item until the rules agree. Partial name filters are rejected.
- Buy and sell lists are independent. Changing a sale price leaves the
  watchlist, buy limits and pending scan alone.

## Presets and travel

Save the active preset to store sell rules for this account. A settings-only
copy excludes both lists. A manual preset load pauses automation. A fresh
launch can restore saved Auto Buy, Auto Sell and Auto Hop preferences,
start a timed cycle with buying or resume a balance cycle based on the
saved phase and wallet. Auto Hop stays paused during Auto Sell.
Verified transfers preserve the current phase and its original deadline.

When Auto Sell is on, the Sell tab shows its current status under the search
box. It looks for a free booth only after it finds inventory matching an
enabled rule with a usable price. A claim must be confirmed by ownership
and a loaded booth panel before any listing can start.

Booth selection checks the nearest available interaction point inside the
plaza's booth models and folders. The Sell status distinguishes a missing
booth collection, a collection still loading, occupied booths and models
with no interaction point. If a booth disappears or gains an owner during
the availability check, Auto Sell checks again before making another attempt.

If the booth collection has no free position, Auto Sell also checks world
signs reading “Unclaimed Booth”. It caches the matching labels for up to
12 seconds, then checks the chosen sign and its ownership again before
claiming. The counts reflect detected stands, so a low occupied count
alone cannot establish the plaza's total capacity. A sign never authorizes
a listing. The player's booth and panel must still be confirmed.

Auto Sell checks availability from your current position. It never moves
you to a tentative booth. For up to five seconds after a successful claim,
it looks for the interaction point on the booth assigned to your account.
It moves you there once if you are more than three studs away. If the
claim fails, you stay in place. Walking away afterward does not pull you back.

The scanner controls travel. A full booth or a completed sale cannot trigger
a manual hop. Auto Sell checks ownership again after a claim and waits for
the booth panel before listing. Existing rows and outstanding submissions
count toward occupancy. The local ceiling is 25 slots or a smaller reported
capacity. The server can have a lower limit. Auto Sell checks every second
while enabled. A full booth pauses submissions. When a sale frees a slot, the
next eligible inventory stack can fill it.

**To keep an item off the booth, disable its sell rule before removing it.**
With Auto Sell on, manually removing a confirmed listing makes its stock
eligible again after two checks agree that the row is gone from both the
booth data and the panel. Auto Sell uses the current inventory quantity and
price rule. If sales increased, the old quantity must first change or leave
inventory. Removing a listing alone never sends a sale receipt.

If ownership does not arrive, retries give other free positions a turn before
returning to the nearest one. The five-second cooldown only limits repeat
claims. Once the booth is owned and its panel is ready, the next check can
start listing. Existing rows are matched by ID, including any stack IDs
available in the booth snapshot.

After a successful listing, Auto Sell waits at least 1.5 seconds before
submitting another stack. It still checks booth capacity during the wait
and rechecks inventory and prices before the next submission.

A declined stack waits 30 seconds while other stacks get a turn. After trying
new stock, Auto Sell retries the oldest eligible decline first. Check **Recent
alerts** for the item, quantity and any reason returned by the booth.

Listings are confirmed individually. An interrupted or uncertain submission
is held out of further attempts in this session. Check the booth before
relisting. Stopping cannot recall a request already sent.

## Verification

Run `lune run tests/selling.luau` for offline controller coverage.
The UI, presets and travel suites cover the editor and account lifecycle.
The tests use simulated responses and do not verify a live transaction.
