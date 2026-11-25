# QuickFlips checklist (phase 5: Sell tab)

## Before you start
1. **Fully restart WoW** (exit to the desktop). Phase 5 adds a new addon file, SellUI.lua, which only loads on a full restart.
2. If `/console scriptErrors 1` is not still on, type it once.
3. Have one cheap item in your bags that QuickFlips logged as a buy and that is not listed (the Ledger's Holding view shows it "in bags"). This test posts it once and cancels one auction, so pick something you don't mind relisting.

## Checks (about 10 minutes)
| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | at the AH | Open the AH and click the **Sell** tab | it is the fourth tab. "In your bags" lists your unposted buys that are in your bags, one row per lot, and nothing else |
| 2 | Sell tab | Click an item in the list | one price check runs. The line under its name reads "Bought X · lowest listed Y (N listed) · market Z (src)", and the buyout box holds the lowest other price (never below the vendor price + 1c) |
| 3 | Sell tab | Look at the duration buttons and the three cards | one button is lit, as "Duration (suggested: ...)" says. The cards show the deposit, what a sale pays (with the deposit back) and the lot's profit. A price under break-even shows a red "Below break-even" line |
| 4 | Sell tab | Click **Post <item> (24 h)** once | the auction is created (Blizzard prints "Auction created") and the item leaves the list. If the game asks you to confirm, a **Confirm post** button appears: click it. Blizzard's own Accept box does not post a QuickFlips post; close it |
| 5 | Ledger tab | Holding view | the item now reads "listed", and its cost includes the deposit |
| 6 | Sell tab | Click **Refresh** | Your auctions lists your auctions, each tagged SOLD, LOWEST, UNDERCUT or grey "unchecked" |
| 7 | Sell tab | Click **Check next (k of N)** a few times | each click checks one of your items (one price check per click) and its tag updates |
| 8 | Sell tab | On an UNDERCUT row, click **Cancel** once | the auction is cancelled and leaves the list. The item comes back by mail |
| 9 | mailbox | Open the mailbox after the cancel | the "Auction canceled" mail is read as before; the Holding row reads "in bags" again |
| 10 | Ledger tab | **Right-click** a Holding row | the Sell tab opens with that item at the top of "In your bags" (or says it isn't in your bags) |
| 11 | away from the AH | `/qf ledger`, then click **Sell** | the tab shows, but Post, Refresh, Check next and Cancel are greyed out ("Open the auction house") |

Notes:
- There is no "Cancels left" line: the game has no way to read that limit.
- Stackable trade goods (commodities) are not listed: Blizzard's Sell tab posts those.
- Shift-clicking an item into the list was dropped, as in phase 4: right-click its Holding row instead.

## When you're done
1. **`/reload`**.
2. Report back with any Lua error, whether a Confirm post button ever appeared (step 4), a screenshot of the Sell tab with Your auctions filled, and anything that looks off.
