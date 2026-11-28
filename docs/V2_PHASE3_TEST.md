# QuickFlips checklist (v2 phase 3: Sell supercharged)

The Sell tab is rebuilt. It lists every sellable item in your bags with a price already filled in, shows where that price ranks among similar listings, explains it, and posts each item with one click on its own row. Your auctions moved to a second view in the same tab, with clearer statuses and Cancel buttons that show their cost.

## Before you start
1. Type `/console scriptErrors 1` once, so any Lua error shows on screen.
2. Your Next key is written below as **F6**. If you bound another key, use that one.
3. Keep the screenshot key handy (Print Screen). Screenshots land in your `Screenshots` folder.
4. Have 3 or 4 gear items in your bags that you are happy to list at the suggested price, plus one stack (ore or cloth).

Every step sends nothing to the server except the click it names.

## Checks (about 20 minutes)
| # | Where | Do this | Looks right if (write down what the step asks for) |
|---|---|---|---|
| 1 | at the AH | Open the Auction House, then click the **Sell** tab (nothing sent) | "In your bags N" lists every sellable item in bag order; soulbound items are missing; a stack is greyed with "Stackable: sell it in Blizzard's Sell tab"; each gear row shows a List at price, "Nth of M · from ..." and You make; the first gear row is selected, with the ruler, the reasoning and Similar listed now below. **Screenshot 1** (compare it with the Sell mockup) |
| 2 | Sell | Click a few rows (nothing sent). On one, click the Quick, Fair and Your usual points on the ruler, then Suggested; click **-** and **+** next to "within 3"; tick "Same suffix only" | the price, the rank and the reasoning change with each click; nothing is sent (no "Busy" and no search activity) |
| 3 | Sell | Click **Hide details**, then **Show details** (nothing sent) | about 11 rows show while hidden; the choice is kept after a `/reload`. **Screenshot 2** (hidden) |
| 4 | Sell | On a gear row, click **Check now** (1 search), then **Check this item now** (1 search). Then go to the Snipe tab and press **F6** | the caption under Similar listed now says "Live, just now ..."; in Snipe, F6 starts your search from page 1 (it never loads a "page 2" of the Sell check) |
| 5 | Sell | Look at "New posts last" at the top right (8 h is chosen). On one row, pick "24 h" next to its price (nothing sent) | that row's Post tooltip and its deposit line say 24 h; the other rows say 8 h. Open Blizzard's own Sell tab: its duration is whatever you had before (QuickFlips never changes it) |
| 6 | Sell | **Post** 3 items down the list, one click each, as fast as feels natural (1 AH action per click) | each row shows "Posting..." and then a green tick "Posted 8 h" in the same place; while one is posting, every other Post is grey; the rows below never move. **Screenshot 3** |
| 7 | Sell | Double-click the Post button of the next row (1 AH action) | only that row posts; the row under it is untouched |
| 8 | Sell | If Blizzard ever asks you to confirm a post, an amber bar shows "Blizzard asks you to confirm: ..."; click **Confirm post** (1 AH action) | the item posts once. If no confirm ever appears, write "no confirm seen" |
| 9 | chat | Type `/qf stats` (nothing sent) | a line reads "last Sell post: in its slot after the click: ... · gone from the bags at CREATED: ... · CREATED after ... s". **Write it down** (it tells whether the item is still in your bag when the server answers) |
| 10 | Sell | Click **Your auctions** (nothing sent), then **Refresh** (1 request), then **Check next** 3 times (1 search each) | your auctions in a table, cheapest first; the checked ones say Lowest, Undercut (with "by ..." under it) or Sold; "Checked 3 of N"; an undercut row's grey line says whether relisting pays; clicking a row shows a sentence at the bottom. **Screenshot 4** (compare it with the Your auctions mockup) |
| 11 | Your auctions | Only if you want to: **Cancel** one auction (1 AH action) | its button showed "Cancel" and the cost, with no zero copper (for example "Cancel 5s", not "Cancel 5s 00c"); the row greys in place ("Cancelled: it comes back by mail"); every Cancel is grey for about a second. **Screenshot 5** |
| 12 | Blizzard's Auctions tab | Look at the auctions you posted in step 6 (nothing sent) | each shows the price QuickFlips posted (copper included where it had copper) and a time left that fits 8 h |
| 13 | Ledger | Open Ledger > Unsold (nothing sent) | the items from step 6 show as "Listed" at their prices |
| 14 | Sell | Only if a Lofty Legguards of the Defender is in your bags (you sold one at 9g 99s 99c): click its row, then the **Your usual** point (nothing sent) | if that sale was in the last 14 days, the reasoning reads "Your usual: your last sale, 9g 99s 99c ..." and the history line ends "you sold 1 at 9g 99s" (or 2, 3 ... if you sold more); back on **Suggested**, the price is still kept under the top quarter of similar plate legs |
| 15 | Blizzard's Sell tab, then Sell | Put one gear item into Blizzard's own Sell tab slot but do not post it there; then click QuickFlips' **Sell** tab (nothing sent). Hover that item's row and its Post. Go back and click the item in Blizzard's slot to take it out, then look at the row again | while it sits in Blizzard's slot: its Post is grey, its amber line reads "In Blizzard's Sell tab: post or take it out" and the Post tooltip says "In Blizzard's Sell tab: post it there, or take it out"; every other row still posts. Once it is out of Blizzard's slot, its Post works again within a second. Hovering Blizzard's slot never shows a Lua error |

Notes:
- **Suggested** starts from your usual price (your last sale of that item and suffix, else 1.25x its fair value until 10 sales have recorded their fair value). It is kept under 3 in 4 similar listings, never goes below fair value, and goes 1s under another listing with the same suffix.
- "N cheap skipped" listings are under half of fair value (likely sniped soon): they count in the rank but not in the suggestion.
- Rows with no fair value still get a price; the amber line says how ("No price: ...").
- A price never goes below what you paid plus the 5% cut (break-even); "You make" is what you keep after the cut and what you paid, deposits already lost included.
- Nothing in the Sell tab is sent except Check now, Check this item now, Post, Confirm post, Refresh, Check next and Cancel. One click is one request or one AH action.
- QuickFlips never posts the item that sits in Blizzard's own Sell tab slot (step 15). Blizzard's slot keeps pointing at that bag slot and doesn't notice the item leaving it, so posting it from QuickFlips (or moving it) used to make hovering Blizzard's slot raise Lua errors. Post it in Blizzard's tab, or take it out of Blizzard's slot and post it here.

## When you're done
1. **`/reload`**.
2. Report back: the 5 screenshots; the line from step 9; whether step 8's confirm appeared; what step 15 showed; anything that moved under the mouse; any Lua error.
