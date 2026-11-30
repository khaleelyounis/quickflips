# QuickFlips checklist (Sell, one item at a time)

The Sell tab now shows one item at a time. A row of tiles at the top holds every item in your bags with its price; the item in view fills the panel: the listings near it with your suffix only (the same item with your suffix first, then similar items within 10 levels that have a listing with your suffix), one price with four choices, one sentence saying why, and one big Post. After each post the next item comes up, and Post waits a second so a double-click can never post it.

## Before you start
1. Type `/console scriptErrors 1` once, so any Lua error shows on screen.
2. Your Next key is written below as **F6**. If you bound another key, use that one.
3. Keep the screenshot key handy (Print Screen). Screenshots land in your `Screenshots` folder.
4. Have 4 or 5 gear items in your bags that you are happy to list at the suggested price, plus one stack (ore or cloth).

Every step sends nothing to the server except the click it names.

## Checks (about 30 minutes)
| # | Where | Do this | Looks right if (write down what the step asks for) |
|---|---|---|---|
| 1 | at the AH | Open the AH, click **Sell** (nothing sent) | the header shows "In your bags N \| Your auctions" at the left and "Faction AH · 5% cut" over "Last scan ..." at the right, nothing overlapping; the tiles row shows your items with prices, the stack last as a grey "Stack"; "1 of N"; the first item fills the panel; Post reads "Ready in 1 s" for a second, then "Post · <price>". **Screenshot 1** |
| 2 | Sell | Look at the listings (nothing sent) | a gold "This item · <your suffix>" group (Yours on your own listing, "only yours" when nobody else has that suffix, "none listed" when nobody has it); **no** "other suffixes" line; then "Similar items · <your suffix>" with its columns (Req., Listed, Cheapest, Median) and only items that have a listing with your suffix, each row counting only those listings; a line "Above the line: req. ..." among them (it may sit below the first rows: scroll with the wheel to see it). Hover a row: its tooltip lists those listings' prices. Nowhere in the list is a listing of another suffix |
| 3 | Sell | Click a few tiles, then **<** and **>** (nothing sent) | the item changes each time; Post shows "Ready in 1 s" for a second after each change; no tile moves |
| 4 | Sell | Click **-** and **+** next to "Levels" (nothing sent); `/reload`, open the tab again | the similar rows and the "Req. ..." range change; the price, the four choices and the sentence do not; after the reload the setting is kept |
| 5 | Sell | Click **-** next to "Levels" until no similar item with your suffix is left (or pick an item with a rare suffix) (nothing sent) | the list says so plainly: 'Nothing with "<your suffix>" is listed within +-N levels. Widen the levels or Check nearby now.'; the price and the sentence do not change. Click **+** back to 10 |
| 6 | Sell | Click Quick, Fair, Your usual, then Suggested; type a price in the boxes and press Enter (nothing sent) | the price, You make and the sentence change; Enter only leaves the box: nothing posts and the item stays |
| 7 | Sell | Pick "24 h" under "Post for", then "8 h" again (nothing sent) | the deposit line follows; open Blizzard's own Sell tab: its duration is what you had before |
| 8 | Sell | **Post** one item (1 AH action) | its tile shows "Posting" then a tick "8 h" in the same place; the next item comes up with Post "Ready in 1 s"; the line under Post says "Posted <item> for 8 h at <price>." Click the posted tile: Check nearby now is greyed, its tooltip says "Already posted". **Screenshot 2** |
| 9 | Sell | **Double-click** Post on the item now in view (1 AH action) | only that item posts; the item after it comes up and Post waits a second |
| 10 | Sell | Post 2 more down the row, one click each once Post is ready (1 AH action each) | each posts once and the next comes up |
| 11 | Sell | On an item you posted earlier that came back unsold, look at the gold group (nothing sent) | its own old listing (if it was still up at your last scan) carries **Yours** and the group says "only yours"; the sentence never treats it as a rival. **Screenshot 3** |
| 12 | Sell | Click **Check nearby now** (1 search); then press **F6** in the Snipe tab | the caption turns green "Live, just now"; Snipe starts its own search from page 1. A similar item you have never scanned shows its own name and "ilvl N" (never "Item, item N"); hover a row with your own listings: "N of them yours" counts them |
| 13 | Sell | Click **Check this item now** (1 search) | the button reads "Checked just now"; the gold group lists every live listing with your suffix and its time left (other suffixes are not shown) |
| 14 | Sell | Click **History**, then click another tile (nothing sent) | History shows listing prices per scan day (every suffix: the scans keep one history per item), then your sales, its log lines and the sales seen **with your suffix only** (the headers name it); "No sales of this suffix yet." when there are none, even if that item sold with another suffix; the new tile opens on Nearby listings again |
| 15 | Blizzard's Sell tab | Put one gear item into Blizzard's own Sell slot, come back to QuickFlips' Sell tab and click that item's tile (nothing sent) | its tile has a warning mark; Post reads "In Blizzard's Sell tab"; take the item out of Blizzard's slot: Post works again. **Screenshot 4** |
| 16 | Sell | Click the grey Stack tile (nothing sent) | "Stackable: sell it in Blizzard's Sell tab"; Post reads "Stack: use Blizzard's tab"; < and > skip it |
| 17 | Sell | If Blizzard ever asks to confirm a post, an amber bar shows over the tiles; click **Confirm post** (1 AH action) | the item posts once and the next comes up. If no confirm ever appears, write "no confirm seen" |
| 18 | Sell | Click **Your auctions** (nothing sent), **Refresh** (1 request), **Check next** once (1 search) | your auctions, one row more than before, the posts of steps 8-10 among them at their prices |
| 19 | floating | Close the AH with the panel floating (nothing sent) | everything still shows; Post, Check nearby now and Check this item now say "Open the Auction House" |
| 20 | chat | Type `/qf stats` (nothing sent) | the "last Sell post: ..." line. **Write it down** |
| 21 | Ledger | Open Ledger > Unsold (nothing sent) | the items you posted show as Listed at their prices |

Notes:
- Suggested starts from your usual price (your last sale of that item and suffix, else 1.25x its fair value until 10 sales record their fair value), is kept under 3 in 4 similar listings within 3 levels, never below fair value, and 1s under another listing with your suffix (on any similar item).
- The Levels setting only changes what you see; the price always counts 3 levels either side, and the line in the list marks which rows those are.
- The list shows your suffix only, but the price model is unchanged: fair value and Suggested's "under 3 in 4 similar listings" still count every suffix within 3 levels (that is why the sentence can say "of 41 similar listings" while the list shows fewer). Only the rival rule (1s under another listing with your suffix) looks at your suffix, and at Levels 3 or wider that listing is in the list.
- A listing marked Yours is one of your own posts that was up when you last scanned; it is never counted.
- Check nearby now's answer sometimes has a row for a whole item with no suffix (Blizzard groups several suffixes into one row). Such a row says nothing about your suffix, so it never hides a similar item that your last scan saw with your suffix.
- History's sales are your suffix only, but every suffix's sales still count in the price, as before.
- Nothing in the Sell tab is sent except Check nearby now, Check this item now, Post, Confirm post, Scan, Refresh, Check next and Cancel.

## When you're done
1. **`/reload`**.
2. Report back: the 4 screenshots, step 20's line, whether step 17's confirm appeared, anything that moved under the mouse or posted twice, and any Lua error.
