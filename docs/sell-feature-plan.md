# Auto Sell

Use **Sell → Add item** to create a rule. Select the catalog item and, for pets,
the finish. A price is per item. Enabling Auto Sell applies the enabled rules
to **every matching stack**. The quantity is the full stack. Turning off a
rule prevents future submissions and leaves existing listings in place.

## Sell tabs

**All** shows every sell rule. **Active** groups items with a fixed price or a
Live RAP adjustment, including 0%. Each switch still controls whether the
item can be listed. **Needs price** shows unpriced items. Search filters the
selected tab.

## Copy from Watchlist

Select **Sell → Copy from Watchlist** to copy enabled rules with an exact
item identity or pet tier. The action skips existing sell rules and partial
or ambiguous matches. It preserves finishes and leaves buy rules intact.
New rows appear under **Needs price** with no price and the switch off.
An unpriced rule holds matching inventory even when another rule has a
price. Set a price and enable the row when ready. Save the preset to keep it.

## Buy and sell cycle

Enable **Sniping → Buy & sell cycle → Repeat cycle** with a valid buy target
and at least one enabled, priced sell rule. It starts with 60 minutes of
buying and alternates with 60 minutes of selling. Each duration accepts
1–240 minutes. The countdown shows when the next phase begins. Changing
the active duration adjusts the current deadline.

Auto Sell suspends Auto Buy and Auto Hop. Returning to buying restores
Auto Hop only if it was previously on and the target remains valid.
Changing Auto Buy or Auto Sell manually ends the cycle. Switching off
Repeat cycle stops both phases and hopping. Leaving the sell phase stops
new listings and leaves existing listings in place. Spending carries over.

## Prices and matching

- Set a positive whole-gem amount. A price below the reference value asks for confirmation.
- **Fixed price** is the default. Blank legacy rules stay disabled until priced.
- Select **Live RAP** for one exact item and finish. Enter a whole percentage
  from −99 to +100. For example, −5 lists at 95% of RAP, 0 at RAP and +5 at
  105%. Confirm the adjustment. The price is rounded to the nearest whole gem
  when preparing listings. Missing RAP or a zero price skips the stack.
  Existing listings keep their price. Use fixed prices for tiers or several finishes.
- Multiple matches at one price produce a single listing. Conflicting
  prices skip the item until the rules agree. Partial name filters are rejected.
- Buy and sell lists are independent. Changing a sale price leaves the
  watchlist, buy limits and pending scan alone.

## Presets and travel

Save the active preset to store sell rules for this account. A settings-only
copy excludes both lists. A manual preset load pauses automation. A fresh
launch can restore saved Auto Buy and Auto Hop preferences or start a saved
cycle in its buy phase. Standalone Auto Sell requires a deliberate start.
Verified transfers preserve the current phase and its original deadline.

The scanner controls travel. A full booth or a completed sale cannot trigger
a manual hop. Auto Sell checks ownership again after a claim and waits for
the booth panel before listing. Existing rows and outstanding submissions
count toward occupancy. The local ceiling is 25 slots or a smaller reported
capacity. The server can have a lower limit. Auto Sell checks every second
while enabled. A full booth pauses submissions. When a sale frees a slot, the
next eligible inventory stack can fill it.

Listings are confirmed individually. An interrupted or uncertain submission
is held out of further attempts in this session. Check the booth before
relisting. Stopping cannot recall a request already sent.

## Verification

Run `lune run tests/selling.luau` for offline controller coverage.
The UI, presets and travel suites cover the editor and account lifecycle.
The tests use simulated responses and do not verify a live transaction.
