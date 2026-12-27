# Auto Sell

Use **Sell → Add item** to create a rule. Select the catalog item and, for pets,
the finish. A price is per item. Enabling Auto Sell applies the enabled rules
to **every matching stack**. The quantity is the full stack. Turning off a
rule prevents future submissions and leaves existing listings in place.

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
launch can restore saved Auto Buy and Auto Hop preferences, but Auto Sell
requires a deliberate start. Verified transfers preserve the active choices.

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
