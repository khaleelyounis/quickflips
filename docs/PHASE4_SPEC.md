# QuickFlips phase 4: supply and demand (Market tab)

The user asked to "continue developing everything" (2026-11-25). Phase 4 of the plan is the Market view. It shows supply and demand for one item, the best hours to post and to snipe, and two lists: deals found by the full scan, and flooded markets. It also adds the TRAP badge and a few more tooltip lines.

Read first:
- `docs/GLUE_SPEC.md` "Non-negotiable rules" 1-7;
- `docs/UI_SPEC.md` and `docs/UI2_SPEC.md`, the look and the builders;
- `docs/CORE_SPEC.md`;
- `QuickFlips/Core.lua`, which already has `C.stats` (str, salesPerDay, listings, trend, volatility), `C.daysToSell`, `C.marketValue`, `C.deal` and `C.maxBuy`;
- `Scan.lua` (`commitKey`, `finish`), `Data.lua` (`QF.market`, `quote`, the tooltip block) and `UI.lua`/`LedgerUI.lua` (tabs, `makeTable`).

The approved mockups (HTML with sample data) are in `<scratch>\design\project\`:
- `Market.dc.html`, the Market view;
- `Tooltip.dc.html`, the tooltip lines.

Copy their structure, not their CSS, exactly as UI pass 1 did.

## Facts that shape this phase
- **Sellers are hidden.** Forever's full scan returns no seller names (see the Core.lua scanDiff comment). Leave out the mockup's "Sellers" card. Its slot becomes **Samples**: how many points the market value is based on (`n` from `QF.market`).
- **History.** `db.h[house][key]` holds per-day points `{d, min, med, n, s, early, late, new}`, kept for `keepDays` days (14 by default). `db.sold[house][key]` holds recent early-disappearance prices.
- **Scan pairs.** Early, late and new counts exist only when two scans are at most 30 minutes apart (`DIFF_S`). This is the only signal of demand, so the view must say how much was observed.

## A. Data the scan adds (pure where possible)
- **Hour activity.**
  - Every time `commitKey` has a diff (`s.prev` is set), add that key's `new` and `early` to `db.hours[house][class][hour]`, where hour is the scan's server hour, 0-23. Store it as a compact string or a small table.
  - Once per scan pair, add the pair's interval (minutes from the previous scan) to that hour's observed minutes. This happens once per scan, not once per key.
  - `class` is the item class already read in `Scan.lua`. Pets go under their own class.
  - Prune with the same keepDays rule: keep one bucket per day-of-history, or simply store per-day hour rows and drop old days. Prefer whichever is simpler and stays small.
- **Observed time.** `QF.observed()` returns `{ minutes, days }`, the total minutes covered by scan pairs and the number of days that had at least one pair, both within keepDays.
- **Scan deals.**
  - At `finish`, collect every key whose cheapest listing this scan passes the deal rule. Use the default rule: `opt.defaultMaxPct`, `opt.defaultMinProfit` and the existing `Core.deal`/`Core.isHit` maths, with a market value from `QF.market`.
  - Keep the top 50 by profit as `db.scanDeals = { t = scanTime, house, list = { {key, link or itemID, name, quality, price, profit, market, source} } }`.
  - It is built from data already in the scan state, adds no API calls per row, and stays inside the per-frame budget. Do it in the commit loop, or in one extra time-sliced pass.
- **Flooded markets.**
  - A key is flooded when today's listing count `n` is more than 2 × its average `n` over the previous 14 days, with at least 3 earlier days and at least 5 listings now.
  - Keep the top 30 by ratio as `db.flooded = { t, house, list = { {key, name, quality, n, ratio} } }`.
- **Names.** Keep the name and quality of each listed entry. They come from the scan row's link or the item info that was already read. Never call an API just to get a name for the whole scan.
- **Budget.** The saved file must not grow by more than about 100 KB from this phase. Measure it on the layout and test data and report it.

## B. The Market tab (third tab: Snipe | Ledger | Market)
- **Availability.** The tab works docked and floating, like Ledger, because it only shows data. Anything that needs the AH (a click that searches) is disabled while the AH is closed, with the tooltip "Open the auction house".
- **Choosing the item:**
  - right-click a deal row in Snipe or a row in any Ledger view;
  - click a Scan deals or Flooded row;
  - with the Item box focused, shift-click an item from the bags or a chat link. Use `hooksecurefunc("ChatEdit_InsertLink", ...)` and act only while our box has focus. Check on forever that this function exists and that hooking it is taint-safe. If not, drop shift-click and say so;
  - type a name in the box and press Enter, which matches the names we know (deals, the ledger log, scan deal and flooded names). Several matches show the first, with the count.
- **Header.** The item name in its quality colour, then on the right "Market value (E/M/S)" with the money. The grey line under it reads "Based on N observed hours over M days" from `QF.observed()`.
- **Eight cards** (2 rows of 4) for the item's key in the current house:
  - **Sell-through:** `str` as a %. Show "-" with fewer than 3 early+late observations.
  - **Sales / day:** `salesPerDay`, one decimal.
  - **Days to sell:** `Core.daysToSell(0, salesPerDay)`, meaning as the cheapest listing. Show "-" without sales.
  - **Trend 7d / 14d:** an arrow and a %. Up is green, down is red, "-" without data.
  - **Listed now:** `listings`.
  - **Samples:** the market value's `n` and source.
  - **Volatility:** Low below 0.1, Medium below 0.25, otherwise High, and "-" without data.
  - **Your flips:** "n · signed profit" from `QF.ledger().items` for this name, or "-".
- **Daily lowest price, last 14 days.**
  - One bar per day from the history mins, scaled between the min and max of the window, in the inset style. Today's bar is gold and the others grey.
  - Days with no data leave a gap.
  - Hovering a bar shows that day's date and price.
  - Build the bars once, as 14 textures, and only resize and colour them on refresh.
- **Best hours (server time).** Two rows of 24 cells:
  - **Post** = early disappearances per observed hour;
  - **Snipe** = new listings per observed hour.

  Both use the item's class, and fall back to all classes when that class has fewer than 3 observed hours in total. Brightness has 5 steps, from the mockup's shades. Hours with no observation are dark with a grey border. Hovering a cell shows "HH:00 · N per hour · M min observed". The axis labels read 00 06 12 18 23.
- **Lists.** Buttons **Scan deals (N)** and **Flooded markets (N)**, then a table (the shared makeTable with rows):
  - Scan deals: Item | Price | Profit (signed);
  - Flooded: Item | Listed | × usual.

  Clicking a row sets the Market item. **Ctrl-click** a Scan deals row while the AH is open searches that item: one click is one `SendSearchQuery`, through the existing `QF.openDeal` path, and switches to the Snipe tab with the listing ready for Buy. A grey line shows the list's age: "From the scan at HH:MM".
- **Empty states.**
  - No item chosen: "Right-click an item in Snipe or Ledger, or type a name".
  - No history for the item: "No scan data for this item yet".
  - No lists, or lists from the other house: "Run a Scan here to fill this" (docs/FIX1_SPEC.md, item 127).

## C. TRAP badge
- `Core.isTrap(flipsForName, stats)` is pure. It returns true when:
  - the median ROI is below 0 over at least 2 flips; or
  - sell-through is below 0.2 with at least 5 early+late observations.
- Show **TRAP** in red (`|cffff4a3a`) in the Snipe deal badges, in the Market header next to the name, and as a tooltip line "TRAP: <reason>".

## D. Tooltip lines (mockup `Tooltip.dc.html`)
Add these to the existing QuickFlips block, only when data exists:
- a trend arrow and % after the market value (red down, green up);
- "Your flips: n · signed profit";
- "Last buy / sell", where sell is the newest sold flip's net for this name;
- "Open lots: n, bought <age> ago".

Existing lines keep their order. The block must stay cheap: use cached `QF.ledger()` results with no replay per tooltip. Add a ledger cache that the existing onLog hook invalidates.

## Rules
- GLUE_SPEC rules 1-7: one click is at most one server request, and the scan stays time-sliced.
- No new hooks on `C_AuctionHouse` or `AuctionHouseFrame`. Frames are built once, and refreshes only set values.
- Every template, texture and API name is verified on forever.

## Tests
- **Pure (run.lua):**
  - hour bucket add and prune;
  - observed minutes and days;
  - the flood rule, at its boundaries 2.0× and 2.01×, 2 vs 3 earlier days, and 4 vs 5 listings;
  - scan deal top-50 selection;
  - `isTrap`, at its boundaries;
  - the volatility labels;
  - Market value plus the trend string formatting.
- **Glue (mock):**
  - a scan pair fills hours, scanDeals and flooded, with no extra API calls per row (count them);
  - the Market tab renders the cards, bars and hours for an item;
  - every item-choice path (right-click deal, right-click ledger row, list row click, typed name);
  - Ctrl-click searches once only with the AH open, and is disabled otherwise;
  - TRAP shows in Snipe and the tooltip;
  - the tooltip lines and the ledger cache (no replay per tooltip);
  - no frames created on refresh;
  - floating works.
- **Layout preview:** Market tab states (an item with full data, an item with no data, the Flooded list). Lint clean except the accepted tab lines.
- **Suites and mutations:** all suites green and `luac -p` clean. Mutation-check the flood rule, isTrap, the hour attribution, the one-search-per-click rule and the AH gating.
