# QuickFlips checklist (UI pass 1: the new look)

This pass changes how the panel, the ledger and the search editor **look**. What they do is unchanged: searching, buying, scanning and reading mail work as before.

## Before you start
1. No addon files were added, so **`/reload`** is enough (a full restart also works).
2. Keep **QuickFlips** ticked in AddOns. QuickFlipsProbe stays off.
3. If `/console scriptErrors 1` is not still on, type it once.

## Checks (about 10 minutes)
| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | at the AH | Open the AH | the **QuickFlips** panel sits to the right of the AH. Its header reads "Faction AH · 5% cut" on the left, with the scan countdown and **Scan** on the right. Two tabs, **Snipe** and **Ledger**, hang under the panel's bottom edge |
| 2 | Snipe tab | Look at the left column | "Saved searches" lists your searches; one you took out of rotation reads "off" under its name. **New** and **Edit** sit under the list, and Edit is greyed out until you click a search |
| 3 | Snipe tab | Press your **Next** key (or click **Next search**) a few times | the right side reads "Deals in "<search>"", with columns **Item, Price, Market, Profit, ROI**. Each deal has an item icon with a coloured border, the name in its quality colour, "ilvl N" under it, and NEW / VENDOR / UNCOLLECTED tags. Profit is green (or red with a minus). The button names your key, e.g. "Next search (F5)" |
| 4 | Snipe tab | Hover a deal, then click it | hovering shows the item's tooltip. Clicking loads the listing, and the wide **Buy** button at the bottom reads "Buy <item> for <price>" |
| 5 | Snipe tab | Buy one cheap deal as usual | one click buys it once, with no "Interface action failed" |
| 6 | Snipe tab | Click a search, then **Edit** | an **Edit saved search** box opens over the panel, with sections for Name, "Auction House filters" and "QuickFlips filters", then the sound and rotation boxes. **Tab** / **Shift-Tab** still move between the inputs |
| 7 | editor | Click **Delete** (bottom left), then **Cancel** in the small box | it asks "Delete "<name>"?" first. Cancel keeps the search. Close the editor with **Cancel** |
| 8 | Snipe tab | Click **New** | the box is titled **New saved search** and has no Delete button. Click Cancel |
| 9 | Ledger tab | Click the **Ledger** tab | **7 days**, **30 days** and **All time** sit across the top, with "Last mail read N min ago" on the right. Below are four cards (Realized profit, Win rate, Median ROI, Median hold), the "Gold tied up" line, the **Flips / Holding / Items** buttons and a table, then Best / Worst and **Export CSV** |
| 10 | Ledger tab | Switch between 7 days and All time | the cards and the Flips list change together. A flip sold over 7 days ago only shows under 30 days or All time |
| 11 | Ledger tab | Click **Holding**, then **Items** | Holding lists what you hold with cost, held time, posts and "listed" / "in bags", plus an orange STALE tag on old lots. Items lists one line per item, best profit first. Hovering a row shows its tooltip (for items QuickFlips saw a link for) |
| 12 | anywhere | Close the AH | the panel hides |
| 13 | away from the AH | `/qf ledger` | the panel opens in the middle of the screen on the Ledger tab. The Snipe tab is greyed out, and hovering it says "Open the auction house". You can drag the panel, and its X closes it |
| 14 | at the AH | With that floating ledger open, open the AH | the panel jumps beside the AH and the Snipe tab works again |

## When you're done
1. **`/reload`**, which writes the saved data to disk.
2. Report back that it's done, and include:
   - any Lua error popup (the first few lines are enough);
   - a screenshot of the Snipe tab, the Ledger tab and the search editor;
   - any text that is cut off with "..." or overlaps something;
   - anything that looks off next to the design you approved.

Notes:
- Amounts of 100g or more show whole gold only in the tables and cards, so they fit. The Buy button and chat lines still show the exact price.
- Farmed rows (items QuickFlips never saw you buy) show "-" for ROI, because they had no buy price.
