# QuickFlips checklist (v2 phase 2a: data and model)

QuickFlips now keeps your last scan with every listing's suffix, so the next scan can see which listings sold, even hours later. It keeps price history per item only (not per item and suffix), which shrinks the saved file a lot, and it learns how much each suffix usually lists for compared with the item's other suffixes. The panel looks the same as before.

## Before you start
1. With the game at the character screen or closed, look at the size of `WTF\Account\<your account>\SavedVariables\QuickFlips.lua` in File Explorer and write it down (about 2.7 MB). A copy of this file from before this update already exists. To undo the one-time update below, put back that copy and the previous QuickFlips files together: the previous version run on the updated file would delete all its price history at the next login.
2. If `/console scriptErrors 1` is not still on, type it once. Your key below is written as **F**: use whatever key you bound to QuickFlips' Next.

Every step sends nothing to the server except the one click or key press it names.

## Checks (about 40 minutes, most of it waiting between the two scans)
| # | Where | Do this | Looks right if (write down what the step asks for) |
|---|---|---|---|
| 1 | anywhere | Type `/reload` | no freeze; the game is playable at once. Within a few seconds the one-time update has run |
| 2 | anywhere | Type `/run local n=0 for k in pairs(QuickFlipsDB.h.F) do if k:find(":") then n=n+1 end end print(n, QuickFlipsDB.v, QuickFlipsDB.sold)` | it prints `0 2 nil`. Then `/qf stats` shows `faction AH 4184 items` (or close: one per item, no longer one per item and suffix). **Write down** the `saved data:` line |
| 3 | Snipe tab | Press **F** on Plate (1 search) | the same kind of list as before the update: values come from the same data until your next scan |
| 4 | at the AH | Click **Scan** once (1 full scan). Wait for "Scan done", then type `/qf stats` | `snapshot: … listings in … groups over … items, about 0.5-0.7 MB, … ago`; `last scan: first scan here, no pair`; `time left (last scan): 1: …, 2: …, 3: …, 4: …, other: 0`. **Write down** the snapshot line and the time-left line (the `other` count must be 0) |
| 5 | anywhere | Type `/run for n,v in pairs(QuickFlipsDB.sfx.F["4.4"] or {}) do if n:find("Champion") or n:find("Defender") or n:find("Knight") or n:find("Physician") then print(n,v) end end` | up to four lines such as `of the Knight 1.31:87` (factor : samples). **Write them down** |
| 6 | Snipe tab | Press **F** on Plate (1 search); hover a row whose suffix printed a factor that isn't 1.00 | the tooltip shows a `Suffix` line, for example `of the Knight plate usually lists at 131% of the price of other suffixes`, and its `Fair value` equals the row's. **Write down** the deal count on the line over the table |
| 7 | anywhere | Type `/reload`, then `/qf stats` | the `snapshot:` line is the same as in step 4 except its `… ago` part, which counts the minutes since that scan (read back from the saved file) |
| 8 | at the AH | Wait at least 15 minutes, and less than 2 hours if you can (stay or come back). Click **Scan** (1 full scan), then `/qf stats` | `last pair: N sales seen, gap M min` and `sales seen: … over … items in the last 14 days`. **Write down** N and M. With M under 30 the gap also feeds sell-through; over 12 h it reads 0 sales, which is expected |
| 9 | Snipe tab | Press **F** on Plate (1 search) | some rows' third line names sales (`Some evidence: 4 similar items, 1 sale`), and there may be more stars than in step 6. **Write down** the deal count again |
| 10 | Sell tab | Post one item you meant to sell anyway (your click), then type `/run local l=QuickFlipsDB.log local r=l[#l] print(r.e, r.fair, r.fairEv)` | `post` followed by a number and `Some`, `Solid` or `Thin` (or `post nil nil` for an item with no fair value yet) |
| 11 | anywhere | During steps 1, 4 and 8, watch for freezes | no freeze longer than a blink while the scan finishes or after a /reload |
| 12 | anywhere | Type `/dump C_AuctionHouse.GetTimeLeftBandInfo(1)`, then the same with `(2)` and `(3)` (nothing is sent) | `1800 7200`, `7200 43200`, `43200 172800` (or similar). **Write down** anything else: the sale windows rely on the first number of each |
| 13 | character screen | Log out to the character screen; look at the file size again | about 1.1-1.4 MB (it was about 2.7 MB). **Write it down** |

Notes:
- A sale is a listing that disappeared between your two scans while it still had time left. Scans don't show sellers, so a cancelled auction can look like a sale; medians keep one odd price from moving the fair value much.
- Suffix factors compare each suffix with the same items' other suffixes; a factor over 1 raises the fair value for that suffix, under 1 lowers it.
- Your own listings and sales are never counted as other people's sales: your mail is their record.

## When you're done
1. **`/reload`**.
2. Report back: the file sizes (before-start step 1 and step 13); the `saved data:` line (step 2); the snapshot and time-left lines (step 4); the four factors (step 5); N and M (step 8); the two deal counts (steps 6 and 9); step 12 if it differs; any Lua error.
