# QuickFlips checklist (phase 3: trade ledger)

Phase 3 reads your auction mail (sold, expired, canceled) and turns your logged buys and posts into profit per flip. It only **reads** mail: it never takes money or items, never opens or deletes mail, and never marks mail read.

## Before you start
1. **Fully restart WoW Forever** (exit to the desktop, then start it again). Phase 3 adds new addon files, which only load on a full restart, not on `/reload`.
2. Keep **QuickFlips** ticked in AddOns. QuickFlipsProbe stays off.
3. Log in. If `/console scriptErrors 1` is not still on, type it once.
4. **Don't take any auction mail before step 3.** QuickFlips can only count a sale whose mail is still in your inbox.
5. If you have auctions up, open the AH once and click Blizzard's **Auctions** tab. QuickFlips then records the name and deposit of listings you posted in Blizzard's Sell tab (many of yesterday's are still missing them).

## Checks (about 15 minutes, plus waiting for a sale)
| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | anywhere | `/qf help` | the list now includes "/qf ledger - your flips, profit and what you hold" |
| 2 | anywhere | `/qf ledger` | a **QuickFlips ledger** window opens in the middle of the screen. It shows "Last 7 days", "Last 30 days", "All time" and "Holding" lines, and the buttons **Flips**, **Holding**, **Items** and **Export**. You can drag it by the title, and the X closes it |
| 3 | **at a mailbox** | Open the mailbox, but **don't take anything yet**. Then `/qf ledger` and click **Flips** | each "Auction successful" mail shows up as a flip: the item name, its profit in green (or red for a loss), the ROI, how long you held it, and the date. Profit is the mail's money minus what you paid and any deposits. An item QuickFlips never saw you buy shows as **farmed** in grey |
| 4 | at the mailbox | Click **Holding** | the items you bought and haven't sold yet are listed with their cost, how long you've held them, and "listed" or "in bags". Items held over 7 days or posted 3 or more times show an orange **STALE** |
| 5 | at the mailbox | Now take your mail as usual. Close the mailbox, open it again, then `/reload` and open it once more | the number of flips in the ledger never goes up from reopening or reloading: each mail counts once |
| 6 | at the AH | Open the AH and click **Ledger** in the QuickFlips panel footer (between Next search and Buy) | the same ledger window opens |
| 7 | at the AH | Post one cheap item in **Blizzard's Sell tab**, then click Blizzard's **Auctions** tab once | nothing visible changes. QuickFlips quietly records the listing and its deposit |
| 8 | online, waiting | When one of your auctions sells while you're logged in | one chat line: "QuickFlips Sold [item], about +X profit" (or "for about X" for an item with no recorded buy), with a coin sound |
| 9 | anywhere | In the ledger, click **Export** | a box opens with the text already selected. Press **Ctrl+C**, then paste into Notepad: the first line is `name,bought,sold,cost,sunk,net,profit,roi,held_hours,posts`, then one line per flip. **Esc** closes the box |
| 10 | anywhere | Click **Items** | one line per item you've flipped, best total profit first |
| 11 | anywhere | In the ledger, find the **Glorious Shoulder Pads** you posted earlier (under **Holding**, or under **Flips** if they sold) | the name is in full, ending in "of the Defender", not blank or cut short |

## When you're done
1. **`/reload`**, which writes the saved data to disk.
2. Report back that it's done, and include:
   - any Lua error popup (the first few lines are enough);
   - whether the flips and their profit look right compared with what you remember paying and selling for;
   - whether any sale showed up twice;
   - whether you saw the "Sold" chat line;
   - anything that looks off in the ledger window.

The check afterwards reads `_forever_\WTF\Account\<account>\SavedVariables\QuickFlips.lua` read-only. That file includes a copy of the last 20 auction mails, so the mail details can be checked against the real game.

Notes:
- The sale money arrives by mail about an hour after the sale, so a flip appears only once that mail is in your inbox and you open the mailbox.
- Posts made before phase 3 have no deposit recorded, so their profit reads slightly high.
- A sale's date is when QuickFlips first read its mail, so held times include the time the mail waited for you.
