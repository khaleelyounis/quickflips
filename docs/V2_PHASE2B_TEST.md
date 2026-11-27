# QuickFlips checklist (v2 phase 2b: the new look)

QuickFlips has a new look. The panel is bigger (760 x 620) and sits next to the Auction House, or anywhere you drag it. Snipe now shows your saved searches as chips, a funnel, rows with coloured % of fair chips, and a detail strip with a price ruler. The search editor and the Ledger are rebuilt, and Options sits behind the gear. The Ideas, Market and Sell tabs look as before, just placed lower. Tooltips and chat lines use plain words (Fair value, Some evidence, Risky).

## Before you start
1. Type `/console scriptErrors 1` once, so any Lua error shows on screen.
2. Your Next key is written below as **F6**. If you bound another key, use that one.
3. Keep the screenshot key handy (Print Screen). Screenshots land in your `Screenshots` folder.

Every step sends nothing to the server except the one click or key press it names.

## Checks (about 30 minutes)
| # | Where | Do this | Looks right if (write down what the step asks for) |
|---|---|---|---|
| 1 | at the AH | Open the Auction House (nothing sent) | the panel sits just right of the Auction House with a small gap, its top level with the AH's top; it is taller than the AH (620 px plus the 34 px tab bar under it, against the AH's 538). Title bar: the logo, "QuickFlips", then the gear, the dock button and the close button at the right. Under it: "Faction AH · 5% cut", "Last scan ... · ... min ago · ... listings" (or "No scan yet..."), and a grey **Scan** button. The table shows "Press F6 or click Plate to search." **Screenshot 1** |
| 2 | Snipe tab | Press **F6** (1 search), then click a row with a gold star (1 item search) | the chips row (Plate in gold with its deal count), a grey summary line, the funnel "500+ found (cheapest first, page 1) > ... match your filters > ... have a fair value > ... deals", an amber "More Plate listings on the server: press F6 for page 2 · Load more" line, rows with stars, % of fair chips and badges, and the detail strip with the price ruler. Buy reads "Buy · <price in gold, silver and copper>" with the item's name above it. **Screenshot 2**: compare it with the Snipe mockup. Don't click Buy unless you want the item; if you do, one click buys one auction |
| 3 | Snipe tab | Press **F6** again (1 page); click "deals" in the funnel, then "match your filters" (nothing sent); click "Show left-out" at the right of the amber line, then "Show matches" (nothing sent) | "deals" lists only the starred rows and is underlined; "match your filters" lists them all again; left-out rows are dimmer and say why ("Left out: other suffix") |
| 4 | Snipe tab | Hover a row, a % of fair chip, the small squares after a fair value, a column header and a funnel number | each shows a short plain-words tooltip. The row's tooltip ends in a QuickFlips block: Fair value, Typical, At last scan, Sells, Good buy up to, You. **Screenshot 3** (a row tooltip) |
| 5 | Snipe tab | Click **Edit "Plate"** (nothing sent) | the editor: "1 · What to ask the Auction House for" on the left with nothing cut off (Plate's 8 slots in two rows; an amber "Save removes 5 slots that never match" line if your search had Neck, Back and so on), "2 · What counts as a deal" on the right, each of your suffixes as a token under "3 · Only these suffixes", the sentence at the bottom. **Screenshot 4**. Click **+ Add suffix** at that line's right end: the suffix list opens and section 2 folds. **Screenshot 5**. Click "+ 2 · What counts as a deal" to open it again, then **Cancel** |
| 6 | Ledger tab | Click the Ledger tab, then Sold flips, Unsold and Totals by item; open one row in each | four cards (Profit, Typical flip, Sold at a profit, In unsold stock); Unsold shows "Right now" instead of the date range; rows open with "Market >" (and "Sell >" on an unsold item in your bags). **Screenshots 6, 7 and 8** (one per view) |
| 7 | other tabs | Click Ideas, Market and Sell | the old content, under the header strip, nothing overlapping. **Screenshots 9, 10 and 11** |
| 8 | panel | Click the gear (nothing sent) | Options: Size, Dock, New posts last, Similar items, Sounds, Chat and alerts, Spending caps. **Screenshot 12**. Click **115%**, then **130%** (both must be clickable at your UI scale): the panel grows each time and still fits. **Screenshots 13 and 14** (Snipe at each size). Click **100%** again, then "< Back" |
| 9 | panel | Click the dock button left of the close button (nothing sent) | the panel floats. Drag it somewhere, type `/reload`, open the Auction House again: it is where you left it. Click the dock button again: it docks. **Screenshot 15** (floating) |
| 10 | anywhere | Look at the small art (nothing sent) | gold and hollow stars, the arrows on the % chips (a Very low chip's arrow must point **down**), the tick on "on" chips, the amber warning icon and the gold/silver/copper coins are all readable at 100%. Then type `/dump GameFontNormalMed3:GetFont()` and `/dump GameFontHighlightMedium:GetFont()`: both show 14. Then `/dump C_Texture.GetAtlasInfo("auctionhouse-ui-sortarrow")`: not nil. **Write down** anything that differs |
| 11 | at the AH | Only if you mean to trade: Buy one deal; in the Sell tab, Post one item (and Confirm post if Blizzard asks), and Cancel one of your auctions | each acts once per click |
| 12 | chat | Wait for a later **F6** press that finds a new starred deal | the chat line reads "New deal: [name] <price> (N% of fair value, about +X). Press F6 at the auction house." |

Notes:
- A gold star is a deal by your search's rule; a hollow star is a deal on thin evidence (few prices back it): it is listed but gets no sound or chat line. "Give thin deals a full star in this search" in the no-deals message changes that for one search (only after you click Save).
- The % of fair chip: green tones are cheap against fair value, grey is about fair, orange and dark red are dear.
- Clicking a chip searches it at once (1 search), the same as F6 would when it is that search's turn; F6 then carries on with the search after it.
- Everything in the editor, Options, the tabs and the Ledger sends nothing.

## When you're done
1. **`/reload`**.
2. Report back: the 15 screenshots; what step 10 showed; whether 115% and 130% were offered; where the floating panel came back after the `/reload` (step 9); any Lua error.
