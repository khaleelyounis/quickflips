# QuickFlips checklist (UI pass 2: suffix checkboxes and expandable ledger rows)

## Before you start
1. No addon files were added, so **`/reload`** is enough.
2. If `/console scriptErrors 1` is not still on, type it once.

## Checks (about 10 minutes)
| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | at the AH | Click **Scan** (or wait until it's ready), and let it finish | QuickFlips learns the suffixes that are on the AH right now |
| 2 | Snipe tab | Click a search with suffixes, then **Edit** | Under "QuickFlips filters" there is a **Suffixes** row ("none checked = any suffix", "N checked", **Clear**) and a grid of checkboxes. The ones this search already had are ticked and listed first |
| 3 | editor | Scroll the mouse wheel over the grid | more suffixes scroll into view, one row at a time. The order doesn't jump while you tick boxes |
| 4 | editor | Tick one more suffix, untick one, click **Save**, then **Edit** again | your choice was kept, and the ticked ones now come first |
| 5 | editor | Click **Clear**, then **Cancel** | nothing changed: reopen **Edit** and the suffixes are still ticked |
| 6 | Snipe tab | Press **Next** on that search | deals only show items with the ticked suffixes, as before |
| 7 | Ledger tab | Look at **Flips** | each row is one line: Item, Bought, Sold, Profit, with a "+" on the left. Farmed rows say "farmed" under Bought. Long names end in "..." |
| 8 | Ledger tab | Click a flip | it opens with its full name, when you bought it and for how much, when it sold and what the mail paid, deposits, ROI, hold time and posts. Click it again, or another row, and it closes |
| 9 | Ledger tab | Open a **Holding** row | it shows the buy date and price, deposits so far, the **break-even sale price**, and the market value with the profit at market (or "No market value yet") |
| 10 | Ledger tab | Open an **Items** row | it shows won and lost counts, the average per flip, the median ROI, the median hold and when it last sold |
| 11 | Ledger tab | With a row open, switch to 30 days, or to another view | the open row closes |
| 12 | editor | Look at the **Armor type** and **Slot** rows, then untick **Armor** | no label touches the next box or the right edge. Without Armor the boxes and both row labels are grey |
| 13 | Snipe tab | Edit a search: tick **Armor**, **Plate** and **Legs**, **Save**, press **Next** | only plate legs show |
| 14 | Snipe tab | Untick **Plate** so only **Legs** is ticked, **Save**, press **Next** | only legs show, of any armor type |

Note for 13-14: Blizzard files cloaks under Cloth, and rings, necks, trinkets and off-hands under the last armor type box (the game calls it "Miscellaneous"). Shields have no slot box. So Plate + Back, Mail + Finger or Shield + any slot finds nothing; tick the slot alone instead.

## When you're done
1. **`/reload`**.
2. Report back with any Lua error, a screenshot of the editor and of a ledger view with one row open, and anything that looks off.
