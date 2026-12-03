# QuickFlips checklist (0.4.1: resale from the item's own evidence, At most 70%)

Resale now comes from this item + suffix's own copies and sales: the lower of its sales (3 or more in 14 days) and its next copy minus 1s, never above fair value counted without the copy being judged. Cheaper copies with another suffix, or the same suffix on similar items, no longer pull it down. At most defaults to 70%. Sell and the Ledger still use fair value. Nothing here sends anything except the clicks named.

## Before you start
1. Type `/console scriptErrors 1` once, so any Lua error shows on screen.
2. `/reload` is enough (no new files). Have a full **Scan** from the last 3 hours.

## Checks (about 10 minutes)
| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | Explore | Click **Explore** (nothing sent) | **At most** reads 70 (unless you had set your own % other than 60). Each steal's second line reads "Resale: sells for ...", "next copy lists at ...", "fair value ..." or "newest sale ..."; never "... version lists at" or "... on similar items lists at" |
| 2 | Tooltip | Hover 3 gear items with a suffix, at least one with no other copy of its own suffix listed | The Resale line names sales ("sells for ..."), the next copy, fair value or "newest sale ...", never "... version lists at" or "... on similar items lists at". When it reads "fair value X" its amount is X, and X is the Fair value line unless the words add "without the cheapest copy" (the Fair value line counts that copy). The Resale amount can be above the Fair value line |
| 3 | Snipe | **Edit** a saved search, Cancel; then **+ New search**, Cancel (nothing sent) | the saved search keeps its own "Price at most" % (for example 50); the new one starts at 70 |
| 4 | Price check | Type an item no saved search finds (nothing sent) | the rule line reads "Default rule: at most 70%, 1g profit, Some evidence" |
| 5 | All | Take an Explore steal: Price check with its price; hover it; run a saved search that finds it (1 search) | the same verdict, profit and Resale in Explore, Price check, the tooltip (Good buy up to matches Price check with no price) and Snipe's star |
| 6 | Chat | `/qf opt defaultMaxPct 0.6`, `/reload`, open Explore; then `/qf opt defaultMaxPct 0.7`, `/reload` | At most reads 60 after the first reload (the move to 70 happens only once), 70 after the second |
| 7 | Sell, Ledger | Look at an item in your bags (1 search, as before); open the Ledger | the same prices and words as before: fair value, no resale |
| 8 | Options | Size 100%, 115% and 130% (if offered), every tab | nothing overlaps or spills |

## Send back
Screenshots of steps 1 and 5, and anything that read wrong.
