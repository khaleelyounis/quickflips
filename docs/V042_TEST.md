# QuickFlips checklist (0.4.2: exact-key checks, buy in Explore, right-click and Shift-click)

Explore's Check now and Price check with a suffix picked ask for the item's own item level and suffix; Price check's Any suffix and Sell's Check this item now ask every listing of gear the way Blizzard's Sell tab does. Explore says how to buy a steal. A saved search idea stays covered. Right-click an item row for Price check; Shift-click fills Blizzard's search box. Nothing here sends anything except the clicks named and Sell's one automatic check when an item comes into view.

## Before you start
1. Type `/console scriptErrors 1` once, so any Lua error shows on screen.
2. `/reload` is enough (no new files). Have a full **Scan** from the last 3 hours and at least 1g to spare.

## Checks (about 15 minutes)
| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | Explore | Click **Explore** > Steals and select a cheap steal (under 1g if there is one) | the strip reads "Check now looks it up: 1 search." and "At Ready to buy, press Buy (1 purchase)."; the footnote ends "To buy: Check now (1 search), then Buy (1 purchase) at Ready to buy." |
| 2 | Explore | **Check now** (1 search), then **Buy** when it says Ready to buy (1 purchase) | Ready to buy (not "Sold out: someone bought it") for a steal Blizzard's Buy tab still lists; Buy buys it; the strip then says "Bought for ..." and the Ledger has the buy |
| 3 | Price check | Type a gear item with suffixes, pick a suffix that is listed, **Check listings now** (1 search) | the status reads "Checked: Buy is ready in Snipe at ..." (Buy it in Snipe > is offered) or "Checked: the cheapest ... is ..., over ...", never "Checked: no listing ... right now" while Blizzard's Buy tab lists that suffix. This answer does not refresh the Listed section below (only Any suffix does; that is expected) |
| 4 | Price check | Same item, pick **Any suffix**, **Check listings now** (1 search; the Sell tab's way) | the section title changes to "Listed now" and its note reads "checked just now: N listings, M suffixes" with M over 1; no Lua error. If the status stays at "Checking..." for over 5 s, screenshot it |
| 5 | Sell | Look at a gear item in your bags (opening it sends Sell's automatic check: 1 browse), then press **Check this item now** (1 search) | the prices refresh with the other sellers' listings of that item and the check line reads "Checked just now"; no Lua error. If nothing changes within 5 s, screenshot it |
| 6 | Snipe | Run a saved search (1 search), **right-click** a result row | Price check opens on that item with its suffix; the Snipe row did not open and nothing was sent (no "Checking...") |
| 7 | Explore | **Right-click** a steal, a left-out row (Show the ones left out) and, if shown, a near miss | each opens Price check on that item and suffix; the selected steal is unchanged |
| 8 | Ledger | **Right-click** a row in Sold flips, Unsold and Totals by item | Price check opens on that item; the row does not open or close |
| 9 | Sell | **Right-click** a queue tile, a nearby listing, a similar item line, and a row in Your auctions | Price check opens on that item; the focus, the selected auction and Cancel are untouched |
| 10 | Price check | **Right-click** a Listed row and a Similar row | the same as a left click: that suffix, that item |
| 11 | Any tab | Hover any of the rows above | the tooltip's last line: "Right-click: open in Price check. Shift-click: put its name in Blizzard's search box (Buy tab)." |
| 12 | Blizzard | With Blizzard's **Buy** tab open, **Shift + left-click** a steal or a Snipe row | Blizzard's search box shows the item's name with its suffix (none for an item without one); the row's tooltip says "Press Search in Blizzard's Buy tab"; nothing was searched yet. Press **Search**: only that suffix is listed |
| 13 | Blizzard | Press Blizzard's **Search**, open a cheap result (under 1g) and **Buy Now** it in Blizzard's own window | the purchase completes with no "Interface action failed because of an AddOn" message |
| 14 | Chat | `/dump issecurevariable(AuctionHouseFrame, "displayMode")` | prints `true` |
| 15 | Blizzard | Switch to Blizzard's **Sell** or **Auctions** tab, Shift-click a row | the row's tooltip says "Open Blizzard's Buy tab first"; nothing changes in Blizzard's window |
| 16 | Explore | Search ideas: **Add to Snipe** on the first card, then `/reload`, open Explore > Search ideas | that card reads **In your searches**, sits after the uncovered cards, its button reads Saved (disabled) and says In Snipe as "...". With 5 cards shown it can drop past the 5th: then check that no card offers Add to Snipe for it. Only one copy of the search in Snipe (delete it there if you don't want it) |
| 17 | Options | Size 100%, 115% and 130% (if offered): Explore steals with a steal selected, Search ideas | nothing overlaps or spills; the strip's two lines and the footnote fit |

## Send back
Screenshots of steps 2, 4, 5, 12, 13, 14 and 16, and anything that read wrong (with the item and suffix).
