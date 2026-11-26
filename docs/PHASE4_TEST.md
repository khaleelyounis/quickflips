# QuickFlips checklist (phase 4: Market tab)

## Before you start
1. **Fully restart WoW** (exit to the desktop). Phase 4 adds a new addon file, MarketUI.lua, which only loads on a full restart.
2. If `/console scriptErrors 1` is not still on, type it once.
3. The Market tab's numbers come from scans. The demand figures (sell-through, sales per day, best hours) need **two scans 15-30 minutes apart**. Scan once at the start of this test and again 15-30 minutes later.

## Checks (about 15 minutes plus the wait between scans)
| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | at the AH | Open the AH | the QuickFlips button above the AH and the panel title both show your logo. The tabs read **Snipe**, **Ledger**, **Market** |
| 2 | at the AH | Click **Scan** and let it finish, then wait 15-30 min and **Scan** again | both scans finish as before with no frame drops. The second may take a few seconds longer |
| 3 | Snipe tab | Press **Next**, then **right-click** a deal | the Market tab opens on that item, with its name in the box and "Market value (E/M/S)" on the right |
| 4 | Market tab | Look under the name | the grey line reads "Based on N observed hours over M days" |
| 5 | Market tab | Look at the 8 cards | Sell-through, Sales / day, Days to sell, Trend 7d / 14d, Listed now, Samples, Volatility, Your flips. A card with too little data shows "-" |
| 6 | Market tab | Hover the bars and the hour cells | a bar shows its date and lowest price. An hour cell shows "HH:00 · N per hour · M min observed" |
| 7 | Market tab | Type part of an item name you've traded and press **Enter** | the item loads. With several matches it says "1 of N matches" |
| 8 | Ledger tab | **Right-click** a flip or an Items row | the Market tab opens on that item (a Holding row opens the Sell tab instead, from phase 5) |
| 9 | Market tab | Click **Scan deals**, then **Flooded markets** | each lists items from your last scan, with "From the scan at HH:MM". Clicking a row shows that item |
| 10 | Market tab, at the AH | **Ctrl-click** a Scan deals row | it switches to Snipe with that listing loaded and the Buy button ready. Only buy if you want it |
| 11 | away from the AH | `/qf ledger`, then click **Market** | the tab works floating. Ctrl-clicking a scan deal there does nothing (the tooltip says to open the AH) |
| 12 | anywhere | Hover an item you have flipped | the QuickFlips tooltip block shows the trend next to the market value, "Your flips", "Last buy / sell" and "Open lots" where they apply |
| 13 | Snipe tab | Look for a red **TRAP** tag on a deal | it appears only on items you've lost money on twice or more, or that rarely sell. The tooltip says why |

Notes:
- Shift-clicking an item into the Market box was dropped: the game doesn't let addons catch that click. Right-click a row, or type the name, instead.
- Forever hides sellers in scans, so there is no "Sellers" card. "Samples" shows what the market value is based on.

## When you're done
1. **`/reload`**.
2. Report back with any Lua error, a screenshot of the Market tab with an item loaded, and anything that looks off.
