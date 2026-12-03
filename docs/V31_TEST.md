# QuickFlips checklist (0.4.0: Explore v3.1 and the one judge)

Snipe stars, Price check, the tooltip's Good buy up to and Explore's steals now use the same checks: a sale value backed by a real sale in 14 days, your rule, and no saturation. A row that fails says why instead of getting a star. Sell and the Ledger still use fair value. Nothing here sends anything except the clicks named.

## Before you start
1. Type `/console scriptErrors 1` once, so any Lua error shows on screen.
2. Do a full **Scan** first (or have one from the last 3 hours).

## Checks (about 20 minutes)
| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | Login | Log in, open the AH, look at Snipe, Price check and an item tooltip at once | for a moment they say "reading your last scan", then Snipe stars and Good buy up to return; the same just after a Scan; nothing in chat; no lag |
| 2 | Snipe | Run a saved search (1 search) | failing rows stay listed with no star and a plain reason ("Too many listed", "Too little data"); heads read **Resale** and **% resale** (hover: they speak of resale); the deals filter shows only starred rows |
| 3 | Snipe | Click a starred row, then a failing row (1 search each) | the strip reads "Resale X (fair Y)" and the ruler under it still shows fair value; the failing row's verdict line gives the full reason; Buy works as before |
| 4 | Snipe | **Edit** a search (nothing sent) | "Price at most N% of resale"; Evidence at least offers Some and Solid only; Cancel |
| 5 | Price check | Type the Explore steal, its suffix and its price, Enter (nothing sent) | the same verdict and profit as Explore; then type a price over your limit: "Not a deal: over your 60% limit." (hover: "N% of resale, over your 60% limit"); clear the price: "Resale X: good buy up to Y." or "Resale X: no good buy: <reason>." |
| 6 | Tooltip | Hover the same item in your bags, then over a Snipe row | a **Resale** line; Good buy up to matches Price check with no price typed (default rule); for the Explore steal both say Good buy up to 2g 93s (Explore's steal at 2g 91s is under it) and Resale 4g 89s, as Explore's Resale column does; over a Snipe row, that search's numbers |
| 7 | Explore | Click **Explore** (nothing sent) | Steals: on the 12-02 data 1 steal, Wanderer's Cloak of Holy Wrath; its second line says where the resale comes from. **Show the ones left out**: short reasons on the rows, the full reason on hover; an Uncommon item with no suffix reads "Left out: no good suffix" |
| 8 | Explore | Set **At most** to 30 (nothing sent) | no steals. Either the card counts the left-out by reason and lists up to 3 closest, each with every reason it fails, or (when only the boxes keep them out) "N listings under fair value, none at At most 30% ...". Set At most back |
| 9 | Explore | Click **Search ideas** (nothing sent) | on the 12-02 data "No search ideas yet" with 3 closest groups and why (bargains on too few days); later, cards may show, never a flooded one |
| 10 | Ledger | Open it (nothing sent) | its chips still say fair value |
| 11 | Sell | Look at an item in your bags (1 search, as before) | the same words and prices as before, no resale anywhere; on busy items the suggestion may move a little as more sales are kept |
| 12 | Any | With a saved file whose last scan is over 3 days old (or wait 3 days) | nothing stars in Snipe, Price check or the tooltip; rows say "No recent scan" (hover "no scan in the last 3 days"), or an earlier reason such as "Vendor price" or "No good suffix"; the tooltip says "none: no recent scan". Scan once: stars return |
| 13 | Options | Size 100%, 115% and 130% (if offered), every tab | nothing overlaps or spills |
| 14 | Chat | `/qf stats` after a day of scans | sales grow past 10 per item; the file size line is printed |

## Send back
Screenshots of steps 2, 5, 7 and 9, and anything that read wrong.
