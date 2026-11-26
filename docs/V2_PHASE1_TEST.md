# QuickFlips checklist (v2 phase 1: Snipe works)

Snipe now lists every listing of your search, each with a fair value or the reason it has none, pages through the Auction House one press at a time, and matches suffixes before item names load. The panel looks the same size as before.

## Before you start
1. Type `/reload` (no new addon files this time, so a full restart is not needed).
2. If `/console scriptErrors 1` is not still on, type it once.
3. Your key below is written as **F**: use whatever key you bound to QuickFlips' Next.

Every step sends nothing to the server except the one click or key press it names.

## Checks (about 20 minutes)
| # | Where | Do this | Looks right if (write down what the step asks for) |
|---|---|---|---|
| 1 | anywhere | Type `/dump UIParent:GetScale()` | a number, such as 0.71. **Write it down** (it sizes the bigger panel of the next phase) |
| 2 | at the AH | Click **Scan** once (1 full scan). Wait for "Scan done", then type `/qf stats` | two new lines. **Write down** the `items:` line (how many items and about how many KB) and the `level check` line: one of its two percentages should be 95% or more. Note which one, "required level" or "item level" |
| 3 | Snipe tab | Look at the table before pressing anything | it reads `Press F or click Next to search Plate.` and the two lines above the table are empty |
| 4 | Snipe tab | Press **F** once (1 search). Then type `/dump #C_AuctionHouse.GetBrowseResults(), C_AuctionHouse.HasFullBrowseResults()` | the line over the table reads `500+ found (cheapest first, page 1) > … match your filters` (or `N found (all pages)` when there are fewer), with `> … have a fair value > … deals` under it. **Write down** the first number /dump prints: it must equal the found count |
| 5 | Snipe tab | Type `/run local r=C_AuctionHouse.GetBrowseResults() for i=1,math.min(#r,30) do local k=r[i].itemKey print(i,r[i].minPrice,k.itemID,k.itemLevel,k.itemSuffix) end` | 30 chat lines. Where two listings have the same price, **note** whether the lower item number comes first, and then the lower last number (the suffix id) |
| 6 | Snipe tab | Read the rows | full stars first (biggest profit first), then hollow stars, then the rest by % of fair, then rows with no price. Every row's third, grey line says its evidence ("Some evidence: 4 similar items, 3 listings") or why it is no deal |
| 7 | Snipe tab | Hover a full-star row | the tooltip's `Fair value` is the row's Fair value, and it shows `Good buy up to` |
| 8 | Snipe tab | While the amber line `More Plate listings on the server: press F for page 2` shows, press **F** | exactly one page is added: the found count grows (`1,000+ … page 2`), new rows carry a grey `page 2`, and `/dump #C_AuctionHouse.GetBrowseResults()` equals the found count. Keep pressing F until the button reads `Next search · …` and the line reads `N found (all K pages)`. **Write down** K and how many presses it took. **Load more** does the same as F |
| 9 | Blizzard's Buy tab | Run the same search there (Plate, level 45-60, Uncommon and up) and scroll to the end | every cheap listing you would pick by hand is in QuickFlips' list (with a star or a reason), or under **Show left-out** with its reason. **Note** any that is missing |
| 10 | Snipe tab | Click **Show left-out** | rows with reasons such as `Other suffix: of the Wolf` and `Your own listing`. Click **Show matches** to go back. Nothing is sent |
| 11 | Blizzard's Buy tab | While Plate still has more pages, search something else there (for example Cloth) | QuickFlips shows `Results were replaced by another search: F runs Plate again`, Load more is gone, and the button reads `Search again · Plate`. No message over the rows says `press F for page 2` any more. Press **F**: Plate starts again from page 1 (1 search) |
| 12 | editor | Make or edit test searches: one Plate search with only `of the Bear` ticked; one with required level 58-60 and Epic only | the first gives a message starting `None of the first … ends in "of the Bear": …`; the second probably `The Auction House has no listings for this search right now. It asked for: …`. When nothing is a deal you see `No ★ deals right now. Closest: …` |
| 13 | editor | Open your **Plate** search | Neck, Back, Finger, Trinket and Off-hand are grey and unticked. Tick **Cloth**: Back turns on. Untick Cloth, **Save**, and open it again: those five stay off. The next F still finds the same rows (it now sends one filter) |
| 14 | anywhere | Type `/run local n=0 for k in pairs(QuickFlipsDB.keymap) do if k:match(":0:0:0$") then n=n+1 end end print(n)` | it prints 0 |
| 15 | at the AH | Right after a `/reload`, open the AH and press **F** at once | rows with the four Plate suffixes are matched straight away (no `Loading name...` for them), and item names fill in as they load |
| 16 | Snipe tab | Click a full-star row (1 item search). When Buy reads `Buy <name> for …`, click it (1 purchase, your click) | the chat says what you bought and the row leaves the list |
| 17 | Snipe tab | While a search still has more pages, press **F** (1 page) and click a row straight away (1 item search) | the next page is added, and Buy still reads `Buy <name> for …` for the row you clicked. Don't buy unless you want it |

Notes:
- Fair value comes from three things: similar items (same slot and armor type, required level within 3), this item's own prices at your last scan (every suffix together), and your own sales. "Some" evidence is enough for a full star; "Thin" gets the hollow star only.
- A message about scanning (`QuickFlips prices items from a full scan…`) means there is no scan data yet: click Scan.

## When you're done
1. **`/reload`**.
2. Report back: the scale (step 1); the `items:` line and the level-check percentages (step 2); the page size (step 4); the tie order (step 5); K and the presses for Plate (step 8); anything missing in step 9; any Lua error.
