# QuickFlips v2 phase 4: Price check (build spec)

Status: specced 2026-12-01 from written decisions, revised the same day after the spec review (section 23) (the user took every V2_DESIGN default on 2026-11-26; the maintainer's decisions of 2026-12-01 for phases 4 and 5), amended by the maintainer once the specs were accepted: the no-search rule is `QF.defaultRule()` (6.3), Scan.lua's deals judge and the shared fields stay for phase 5 to remove (16.3), and one `C.searchFinds` serves both phases (3.3). Section 24 records the build. Every "Decision (default):" line below can be overridden by the user later. This spec is self-contained: build from it, `docs/V2_PHASE2B_SPEC.md` (the shell, tokens and builders, cited "2b x.y"), `docs/V2_PHASE3_SPEC.md` ("P3 x.y"), `docs/V2_SELL_FOCUS_SPEC.md` ("SF x.y"; its sections 23 and 24 win over anything older) and the repo. "The board" is the approved Price check board of the v2 design; where this spec and the board differ, this spec wins and section 21 says why.

**Amended in 0.4.3 (docs/V043_SPEC.md):** with one named suffix of gear picked, the page is rebuilt (Resale headline, "The suffix on this item", Other suffixes, the Blocked line) and the suffix menu shows sold counts; Any suffix, No suffix, goods and pets stay as written here.

**Phase 4 = the Market tab replaced by Price check.** One question: "is this price a good deal, for this item with this suffix?" You type any item seen in a scan (suggestions come from saved names), pick its suffix, optionally type a price, and press Enter. Everything shown comes from saved data and sends nothing; one button, **Check listings now**, sends one item search and gets Buy ready in Snipe. The fair value is `QF.fair`, the same one Sell, Snipe, the tooltip and the Ledger show (SF 23). The heat map, the eight stat cards, the daily-lows chart and the Scan deals / Flooded lists go.

Target: World of Warcraft: Forever, client 1.60.1, retail 12.1.5 UI/API, TOC 16001, Lua 5.1. The game loads `QuickFlips/` live through a junction: keep the tree loadable at all times (build and test in a copy, then copy whole files over). Do not commit. Base: the sharing commits (repo f1f056e); line numbers below are at f1f056e.

User facts: UI scale 0.64 (the 760 x 620 panel docks at every Size); Next key F6; faction AH cut 5%; gear is mostly listed one per auction at 8 h; the Plate saved search (70% of fair, 1g, suffixes Champion, Defender, Physician, Knight).

---

## 1. Hard rules (GLUE_SPEC "Non-negotiable rules"; P3 1; unchanged)
1. **P13.** No restricted button is added. Buy (`UI.lua`), Post, Confirm post and Cancel (`SellUI.lua`) keep their `OnClick` lines byte for byte; the verifier diffs them.
2. **One press, one request.** A click or key press sends at most one server request or AH action, only with the AH open and `C_AuctionHouse.IsThrottledMessageSystemReady()` true ("Busy: press again" otherwise). Nothing is sent from events, timers, `OnUpdate`, `OnShow`, tab opens, typing, Enter, suggestion or suffix picks. In Price check only **Check listings now** sends (1 `SendSearchQuery`).
3. **No hooks, no globals, frames once.** No hook on `C_AuctionHouse` or `AuctionHouseFrame`; no Blizzard frame modified; no new global (the new names live on `QF` and `QF.ui`); no named frame. Every frame, font string and texture of the page is created once in `ui.buildPrice`; a refresh only sets text, colours, sizes, points and visibility.
4. **Pure maths in Core.lua** with tests, no WoW call there (`tests/run.lua`'s purity check).
5. **Time-sliced bulk work.** Nothing in this phase walks a whole table per frame. The name match (5.2) is one pass per keystroke that stops at 5 ms; the name list (5.1) is rebuilt in one pass only on the first keystroke after a scan added names (about 4,000 names, a few ms; a list over 20,000 names would need the 5 ms slicing of the login job).
6. **Forever names only** (section 20); on-screen text is ASCII plus `·` and `×` (2b 4.5): "Price check >", "-" in ranges, glyphs as the verified art of 2b 4.3.
7. **Repo hygiene.** No player names, no authoring-tool attributions, no temporary-folder paths, no ledger numbers in user-facing text. Do not commit.

---

## 2. Requirements (ledger "v2 phases 4 (Price check) and 5 (Explore)")
| # | Requirement | Where |
|---|---|---|
| 232 | Price check replaces Market: lookup by any scanned item name, suggestions from saved names, a suffix choice; optional price (g / s / c); Enter checks from saved data and sends nothing. | 4, 5 |
| 233 | Verdict: % of fair chip with its words, "Good buy up to X" (the matching saved search's max % of fair and min profit, else `QF.defaultRule()`, the default rule the tooltip and Explore use, 60% and 1g at install; section 6.3), the profit at fair; with no price, Good buy up to is the answer. Fair value, evidence and sources from `QF.fair` (the same value as Sell, Snipe, the tooltip), with the shared ruler. | 6, 7, 8 |
| 234 | Detail: how much it moves (similar listings' range and middle half at the last scan; this item's cheapest-to-median per scan day labelled by the local time of that day's last scan); how fast it sells ("Not seen yet" with how to get it); crowding (listed vs usual); listed at your last scan (other suffixes with % of this suffix's fair; similar items, money in its own columns); your history. Also the Ideas TREND signal moved here (ledger 238, design 4.3: "a Price check line once there are 7 days of data"). | 9, 10, 11 |
| 235 | Check listings now = 1 item search (all suffixes), AH open and throttle ready, blocks update live; "Buy it in Snipe >" sends nothing. Heat map and stat cards removed. Every way into Market opens Price check with the same value. | 12, 13, 3.2 |
| 239 (phase 4 part) | P13 lines byte-identical; one click = at most one request; no new globals, named frames or hooks; no Blizzard frame touched; lint only panel>tabBar at every Size; fresh-install empty states; `docs/V2_PHASE4_SPEC.md` (this file), `docs/V2_PHASE4_TEST.md`; README.txt updated; zip rebuilt after the merge with phase 5. | 1, 14, 18, 19, 3.3 |
| 240 | The user runs `docs/V2_PHASE4_TEST.md` (open check 6 is its step 14). | the checklist |
| V33 | Fresh-eyes verification (232-239, with phase 5). | 18.4 |

---

## 3. What changes, file by file

### 3.1 Files
| File | Change |
|---|---|
| `PriceUI.lua` (new) | The Price check page (sections 4-12): `ui.buildPrice(p)`, `QF.showPrice(x)`. Takes `MarketUI.lua`'s place in `QuickFlips.toc` (between `LedgerUI.lua` and `SellUI.lua`); hooks onto `QF.sell` only inside `ui.buildPrice` (built at the first AH show, when every file has loaded). |
| `MarketUI.lua` | **Deleted** (3.2). |
| `QuickFlips.toc` | The `MarketUI.lua` line (toc:19) becomes `PriceUI.lua`. |
| `UI.lua` | `TABS` (UI.lua:1467): `{ "market", "Market" }` becomes `{ "price", "Price check" }`. `REHOSTED` (UI.lua:2813) loses `market` (the new page is v2: `SetAllPoints`). UI.lua:2826 calls `QF.ui.buildPrice(pages.price)` (comment `-- PriceUI.lua`). The Snipe detail strip link (UI.lua:1749-1751): label "Price check >", click `QF.showPrice(QF.snipe.opened)`, tooltip "Opens this item in Price check, at this row's price. Sends nothing."; the field stays `detail.market` (no other line changes). The comment at UI.lua:2931 names PriceUI.lua. |
| `LedgerUI.lua` | The row link (LedgerUI.lua:326-327): label "Price check >", click `QF.showPrice(ui.ledgerItem(nameOf(r.item)))`, tooltip "Opens this item in Price check. Sends nothing."; the field stays `r.market`. Comments at :55, :139, :196 say Price check. |
| `Data.lua` | Defaults gain `names = {}` and `scanAt = { F = {}, G = {} }` (16). New `QF.itemKeys(id, c)` and `QF.goodBuy(f, rule, c, vendor)` (17.2); the tooltip's Good buy line (Data.lua:939-940) calls `QF.goodBuy` (same output). Deleted: `QF.itemKeyOf` (Data.lua:141-144) and `QF.observed` (Data.lua:834-837), whose only caller was Market. The comments at :41 and :662 drop scanDeals / Market. |
| `Scan.lua` | `readRow` saves the base name (16.1); `finish` writes `db.scanAt` (16.2); the scan-deals list is no longer built or saved (16.3). |
| `Sniper.lua` | `onItem` honours `o.onlySfx` (12.3); new `QF.searchesFor(r)` (6.3), a loop over `db.searches` calling `C.searchFinds` (phase 5's pure test, 17.1). The comment at Sniper.lua:466-467 names Price check. |
| `SellUI.lua` | `S.onLive = QF.hooks()` in `S` (SellUI.lua:57; `QF.hooks`/`QF.fire` are Data.lua:56-57) and `QF.fire(S.onLive, itemKey)` as the last line of `ev.ITEM_SEARCH_RESULTS_UPDATED` (after its `live()`, SellUI.lua:1834). That handler also serves `ITEM_SEARCH_RESULTS_ADDED` (SellUI.lua:1836), so `S.onLive` fires on both. Nothing else. |
| `Core.lua` | New pure functions (17.1). Deleted with its half of the test at core_test.lua:382-392: `C.volatilityLabel` (only Market used it). `C.trendText` (Core.lua:1005) is **reworded** to plain words for the trend line (9.3); its half of that test is rewritten. |
| `README.txt` | The bullet "Market and Ideas: price history and suggestions from your own data." becomes "Price check: type any item from your scans, pick its suffix and a price, and see whether it is a good buy; one click checks the live listings." plus, for phase 5 to replace, "Ideas: suggestions from your own data." First steps gain step "7. Price check: type an item name, pick its suffix, type a price, press Enter." |
| tests, preview | Section 18 and 19. `docs/V2_PHASE4_TEST.md` (new): the in-game checklist. |

`Bindings.xml`, `Ledger.lua`, `Mail.lua`, `Ideas.lua`, `IdeasUI.lua` are not edited.

### 3.2 Removed (Market, with its tests)
- The Market page: the Item box that searched only Snipe rows, the scan lists and the ledger; the eight stat cards (Sell-through, Sales / day, Days to sell, Trend, Listed now, Evidence, Volatility, Your flips; Trend lives on as MV.trend, 9.3; Listed now as Crowding, 10.2; Your flips as the history line, 11.4); the 14-day daily-lowest bar chart; the best-hours heat map (Post / Snipe rows of 24 hours); the "Scan deals" and "Flooded markets" lists and their Ctrl-click item search; "Based on N observed hours".
- `QF.showMarket`, `ui.buildMarket`, `QF.observed`, `QF.itemKeyOf`, `C.volatilityLabel`, the Scan.lua scan-deals judge (16.3).
- Kept, still read elsewhere: `db.hours` and `QF.hours` (Ideas' best hour), `db.flooded` (Ideas' Flooded card), `db.keymap` (read at login to seed `db.sfxId`, Data.lua:992-997), `C.daysToSell` and `C.stats` (Ideas, `QF.fair`), `C.isTrap` (tooltip, Snipe, Ideas, Price check).

### 3.3 Merge notes (phase 5 is built in a parallel clone; as merged: section 25)
Both phases edit: `UI.lua` TABS (1467), REHOSTED (2813), the build calls (2822-2827); `QuickFlips.toc`; `README.txt`'s tab bullet; `Scan.lua` `judge` (phase 4 removes its deals half; phase 5 may remove its flood half with Ideas); `glue_fresh_test.lua` and `layout_preview.lua`. After the merge TABS reads Snipe, Explore, Price check, Sell, Ledger.
- **One "would a saved search return this listing" test.** It is `C.searchFinds(s, q, it)` exactly as `docs/V2_PHASE5_SPEC.md` 6.4 defines it (pure, Core.lua, with phase 5's `searchFinds_plate` test). Both clones add it from that one definition; the merge keeps one copy. Phase 4's `QF.searchesFor(r)` (Sniper.lua, 17.3) is only a loop calling it; phase 5 may call `C.searchFinds` directly with its own cached `q`. No second rule exists anywhere.
- **Two live hooks, two jobs.** Phase 5's `QF.onLive(id)` (fired by `QF.recordLive`, Data.lua:493, when db.live changes) marks Explore's model dirty. Phase 4's `S.onLive(itemKey)` (fired by SellUI's handler for every item search answer, gear or goods, named or not, UPDATED or ADDED) repaints Price check. Price check needs the second: `recordLive` is not called for goods or for listings whose suffix has no name yet, and those still change what Price check shows (`QF.sell.liveItem`). Both stay; neither tab listens to the other's.
- **TREND.** Phase 5's table of retired signals (its 13.1) says TREND moved to Price check's "how much it moves": that is MV.trend (9.3).

---

## 4. Layout and frame tree (760 x 620 panel; panel coordinates, y down from the top, Size 100%)

### 4.1 Regions
| y | Region | Built as |
|---|---|---|
| 0-32 | Title bar | unchanged |
| 32-68 | Header strip | unchanged (2b 6.5; the Sell-only layout of SF 4.2 does not apply): "Faction AH · 5% cut", the last-scan line, Scan |
| 72-100 | Lookup row | section 5 |
| 112-176 | Item header (left) and verdict (right) | section 7 |
| 180-290 | Fair value inset 736 x 110 at (12, 180) | section 8 |
| 294-392 | How much it moves, inset 362 x 98 at (12, 294); How fast it sells, inset 362 x 98 at (386, 294) | sections 9, 10 |
| 396-556 | Listed inset 736 x 160 at (12, 396) | section 11 |
| 562-606 | Footer: Check listings now, the status, Buy it in Snipe > | section 12 |
| 112-556 | Empty inset 736 x 444 at (12, 112), shown in place of every block from 112 down (footer hidden) while no item is shown | section 14 |
| 620+ | Tabs | "Price check" in Market's place |

### 4.2 Frame tree (built once in `ui.buildPrice(p)`; fields on the page for the tests and the preview)
```
pages.price (SetAllPoints)                           p.P = P (the page state, 4.3)
  L lookup row                                        p.lookup
    L.itemLbl  "Item" 12 gold, LEFT (12, -86)
    L.box      EditBox InputBoxTemplate 300 x 28, TOPLEFT (48, -72), 14 px white
    L.sfx      ui.btn quiet 168 x 28, TOPLEFT (356, -72); label + ui.ARROW (down, 10 x 8) 8 px from its right
    L.priceLbl "Price" 12 gold, LEFT (534, -86)
    L.boxes[1..3]  EditBox 44 / 30 / 30 x 28 at x 572 / 634 / 682, numeric, 14 px, right-justified; coins (SellUI's COINS
               atlases) 10 x 10, 2 px after each box, then 6 px to the next box (SellUI.lua:2323-2327's spacing: the
               InputBoxTemplate left cap reaches about 5 px outside its box); the copper box and coin hidden when not
               SupportsCopperValues(); the copper coin ends at x 724
  SG suggestions  ui.makeTable popup, rows 8 x 24, 460 wide, strata DIALOG, TOPLEFT at L.box BOTTOMLEFT (-6, -2)   p.suggest
                  (name 14 px x 8-258 w 250; meta 12 sec right edge 452 w 190)
  SM suffix menu  ui.makeTable popup, rows 10 x 24, 260 wide, strata DIALOG, TOPLEFT at L.sfx BOTTOMLEFT (0, -2)    p.sfxMenu
  H header (12,112) 736 x 64                          p.head
    H.icon 40 + 2 px quality border (ui.setItem), H.name 16 px w 290 at (48, 0), up to 2 lines (y 0 to -38); H.meta 12 sec
    under H.name (4 px), w 290; H.risky ui.badge(H, "risky", 18) at (0, -44)
    right column x 350-736 (header coordinates; H.name ends at 338):
    H.good "Good buy up to 3g 92s" 14 px white, TOPRIGHT (0, -8); H.chip (bigChip, 4.4) RIGHT at H.good LEFT -10
    (y about +2 to -30)
    H.line verdict sentence 14 px white, TOPRIGHT (0, -34), w 386, one line (y -34 to -48); H.rule 12 sec, TOPRIGHT (0, -50),
    w 386 (y -50 to -62)
  F inset (12,180) 736 x 110                          p.fair
    F.lbl "Fair value" 14 gold (10, -10); F.value 20 white after it +8; F.pips (ui.pips) +8; F.ev 12 sec +6
    F.src 12 sec: LEFT at F.ev RIGHT +12 and RIGHT at the inset's right -10 (the width follows the value row: at least
    383 px with a 1234g value and "Solid evidence"), word wrap, SetMaxLines(2), y about -3 to -29;
    F.ruler = ui.ruler(F, 700) at (18, -34) (76 tall, UI.lua:338: y -34 to -110); F.none 12 sec (10, -40)
  MV inset (12,294) 362 x 98                          p.moves
    MV.title 14 gold (10,-6) (x 10-141); MV.note 12 sec TOPRIGHT (-10,-8), at most 26 characters (about 172 px, x 180-352)
    MV.text 12 body (10,-24) w 342, 2 lines (y -24 to -50)
    MV.bars[1..2]: rows 12 tall at y -54 and -68: label 12 sec x 10 w 84; track 136 x 6 at x 98; bar (body fill);
                   range 12 white, right edge 352, w 112 (x 240-352)
    MV.trend 12 body (10,-82) w 342, one line (y -82 to -94), hidden under 7 scan days (9.3)
  SP inset (386,294) 362 x 98                         p.sells
    SP.title 14 gold (10,-6), SP.pace 12 body (10,-24) w 342 2 lines (to -50), SP.crowd 12 body (10,-56) w 342 2 lines (to -82)
  LS inset (12,396) 736 x 160                         p.listed
    LS.title 14 gold (10,-6) (y -6 to -20), LS.note 12 sec after LS.title +10 (w to the inset's right edge -10)
    heads (y -26 to -38): LS.leftHead "This item" 12 gold at (10,-26); LS.rightHead 12 gold at (372,-26) w 354
    column labels 12 sec (y -40 to -52): left "listed" (right edge 214), "cheapest" (286), "% of fair" (centred on 322);
          right "listed" (right edge 594), "cheapest" (660), "typical" (726)
    left  (x 10-354): LS.sfxRows[1..4] Buttons 344 x 20 at y -54, -74, -94, -114 (to -134)
          (name 12 px x 0-170, "×n" right edge 204, cheapest right edge 276, ui.vchip at x 280)
    right (x 372-726): LS.simRows[1..4] Buttons 354 x 20 at the same y (name 12 px x 0-190, "×n" right edge 222,
          cheapest right 288, typical right 354)
    LS.history 12 sec (10, -140) w 716, one line (y -140 to -152; "...", the full line in its tooltip);
    LS.none 12 sec (10, -26) w 716 (11.1)
  P.check ui.btn primary 240 x 44, TOPLEFT (12, -562), "Check listings now"   p.check
  P.status 12 sec (264, -568) w 330, word wrap, 2 lines (at most about 100 characters)  p.status
  P.buyLink ui.btn link "Buy it in Snipe >", TOPRIGHT (-12, -576)                p.buyLink
  E inset (12,112) 736 x 444: E.title 16 gold (20,-20) w 696; E.body 14 body (20,-48) w 696 wrap; E.hint 12 sec (20,-104) w 696 wrap   p.empty
```

### 4.3 Page state `P` (session memory only; nothing new is saved for the page)
- `P.item` = `{ id, base, sfx, price, entry, key, pet }`: `sfx` "0" (no suffix), "?" (Any suffix) or a suffix name; `price` copper or nil; `entry` the Snipe entry it came from (6.1) or nil; `key` a Ledger link key or nil; `pet` true for a battle pet from the Ledger.
- `P.fx`, `P.c`, `P.f`, `P.rule` (+ `P.ruleName`, `P.ruleOthers`), `P.v` (nil without a price), `P.good`, `P.deal` (the entry Check listings now sent, 12.2), `P.sentAt`.
- `/reload` forgets the item: the empty state shows (14).

### 4.4 The big chip (a local builder in PriceUI.lua)
32 tall; fill and 1 px edge as `BANDS` (UI.lua:33, `ui.BANDS`), the glyph left (10 px `ui.ARROW` tinted to the band's text colour with `ARROW_UP`/`ARROW_DOWN` tex coords; Fair: an 8 px square), 6 px, then a 16 px label (`FONTS[16][2]`, the band's text colour); width = label + glyph + 26 (widest: "150% · Very high", about 177 px). `:set(pct, band)` shows "48% · Very low"; `:set(nil, nil, text)` shows text on the neutral look (`C.chip` fill, `line2` edge, white): "Good buy up to 3g 92s"; `:set(nil)` the No price look (no fill, `dim` edge, "No price" in `sec`). Tooltip: "Very low: 48% of fair value" / "The most you can pay and still meet the rule below." / the fairWhy words.

---

### 4.5 Width budget (Size 100%; the estimate of UI.lua:1306-1311)
`fits(s, w)` (UI.lua:1306) counts about 6.6 px a character at 12 px; scaled: about 7.7 px at 14 px, 8.8 px at 16 px, 11 px at 20 px. Every string below is chosen to fit its width by that estimate with the fixture's money and the longest suffix name ("of the Physician", 16 characters). Where a string can still grow in game (a long item, search or similar-item name, money of 1000g or more), PriceUI shortens the **name part** itself before `SetText` (cut + "...", the full text in the tooltip) so a font string never truncates; money and numbers are never cut.
| Element | Width | Font | Budget | Longest fixture string (characters) |
|---|---|---|---|---|
| H.line | 386 | 14 | 50 | "Thin evidence: +2g 37s at fair value." (37); worst case with 4-digit gold about 49 |
| H.rule | 386 | 12 | 58 | "Default rule: at most 60%, 1g profit, Some evidence" (51); a search name is cut so the line fits |
| H.good + 10 + H.chip | 386 | 14 / 16 | - | "Good buy up to 123g 45s" (177 px) + 10 + "150% · Very high" chip (177 px) = 364 |
| MV.note | 172 | 12 | 26 | "all suffixes · 2 scan days" (26) |
| MV bar label | 84 | 12 | 12 | "Nov 27 21:59" (12) |
| MV range | 112 | 12 | 17 | "12g 45s - 16g 21s" (17); wider money: "from 123g 45s" (the low end only, the full range in the bar's tooltip) |
| MV.text, 2 lines | 342 | 12 | about 95 | "Some: similar plate legs of the Defender list 1g 87s-10g 00s; typical 4g 10s-6g 05s." (84) |
| MV.trend | 342 | 12 | 51 | "Trend: down 13% this week (cheapest, vs 14 days)" (48) |
| SP.pace, 2 lines | 342 | 12 | about 95 | "Not seen yet: sales show after two scans a few hours apart, and your own from the mail." (87) |
| SP.crowd, 2 lines | 342 | 12 | about 95 | "Crowding: 9 listed by others (all suffixes, 2 of the Physician); usual needs 3 scan days." (89) |
| LS.rightHead | 354 | 12 | 53 | "Similar items of the Defender · req. 47-53" (42) |
| LS left name | 170 (a "none listed" row: name 170, then "none listed" right-aligned at 276) | 12 | 25 | "of the Physician" (16) |
| P.status, 2 lines | 330 | 12 | about 95 | "Checked: the cheapest of the Defender is 7g 10s, over 3g 92s, so Buy is not armed." (82) |
| SG meta | 190 | 12 | 28 | "Plate legs · Req. 50 · ×3" (25; "not listed" in place of "×3") |

---

## 5. The lookup row (ledger 232; y 72-100)

### 5.1 What can be looked up
- **Saved names**: `db.names[itemID]` (new, 16.1), every item a scan has read since this build, and the Ledger's items (`QF.ledger().links`: the link's itemID with `db.names[id]`, else the Ledger name less its suffix, `Core.suffixOf(name, nil, true)`). Battle pets are not in the list (Decision 16, section 21).
- The list `P.names = { { id, name, low } }` is built on the first keystroke and rebuilt on the first keystroke after `QF.onScanDone` (which marks it dirty): one pass over `db.names` and the Ledger links.

### 5.2 Typing and suggestions (sends nothing)
- `L.box` `OnTextChanged(self, user)`: only when `user`: `want` = the text trimmed and lowercased; under 2 characters hides SG. Else `C.nameMatches(want, P.names, 8, more)` (17.1); none and `want` contains " of ": again on the text before its last " of " (so "lofty legguards of the d" still offers Lofty Legguards). The time limit lives in the glue, not in Core: PriceUI passes `more = function() return debugprofilestop() - t0 < 5 end` (`t0` read just before the call); `C.nameMatches` calls `more()` after every 500 entries and stops when it returns false, returning `done = false`. Then SG shows the matches found so far and its last row reads "Keep typing to narrow it" (not clickable). The next keystroke starts a new pass from the top (no state is carried between keystrokes).
- SG rows (24 tall): the name in its quality colour (14 px; `QF.factsFor(id, nil, nil, true).q`, no client read), and right-aligned 12 sec meta "Plate legs · Req. 50 · ×3" (subclass and `ui.NOUNS[inv]`, `fx.req` else "ilvl N", the count `#QF.snapListed(house, tostring(id), today)` (Data.lua:592) as "×N"; "not listed" when 0; no fresh snapshot: no count). The name is cut to fit its 250 px (4.5). More than 8 matches: the 8th row reads "+N more: keep typing" (not clickable).
- Click a row or press Enter (first row): picks that item (5.4). Escape: hides SG, clears focus. Tab: moves to `L.boxes[1]` (Shift-Tab back), as SellUI's boxes (SellUI.lua:2309-2312). SG hides on focus lost, after a pick and while the box is empty.
- Decision (default): no arrow-key navigation in SG; Enter takes the first row, the mouse picks any.

### 5.3 Enter with a full name
Enter in `L.box`: if the whole text equals a saved name (case-insensitive), that item with "Any suffix" (or "0", 5.4); else `C.splitName(text, suffixNames)` (17.1; `suffixNames` = the keys of `db.sfxBonus`): a saved base name plus a known suffix picks both ("Lofty Legguards of the Defender" -> 14928, "of the Defender"); else the first suggestion; none: the "not found" empty state (14). Same name on two itemIDs: the lower itemID first, the other one row below it in SG.

### 5.4 The suffix choice
- An item **with suffixes** is decided from the item's own data, by the same test `gearFair` uses to resolve "?" (Data.lua:625-628): any name other than "0" among `QF.itemKeys(id)` (its snapshot listings, db.live answers, your outcomes and db.sales groups, all merged by `keysOf`, Data.lua:408-458; an unnamed part counts, as "?<part>"). After a pick without a typed suffix, `P.item.sfx = "?"`, L.sfx reads "Any suffix" and SM opens by itself (sends nothing).
- Any other gear item: `sfx = "0"`, L.sfx reads "No suffix" and stays **enabled** (SM can still be opened: its data may be old, or the item may roll suffixes your scans have not seen); SM opens only when clicked. Typing "X of Y" still forces a suffix (5.3, `C.splitName`). Goods (no similar-items group): L.sfx hidden.
- Decision (default): "has suffixes" comes from this item's own keys, never from its type's factors (`db.sfx[house][class.sub]` lists every plate suffix, so every fixed-stat plate item would open SM by itself).
- **SM rows**: "Any suffix" (meta "priced on its other suffixes"); "No suffix" (only for an item with no suffix keys); then each suffix of this item at the last scan or in `db.live` (`QF.itemKeys(id)`), most listed first, meta "×3 from 6g 21s"; then a divider row "Other suffixes of plate" (not clickable); then the type's other suffix names (`db.sfx[house][class.sub]`, A-Z) with no meta. The wheel scrolls it. A click sets `P.item.sfx`, writes "Lofty Legguards of the Defender" into L.box (quality colour), hides SM and checks (6). Tooltip on L.sfx: "Pick the suffix you want to judge: fair value is priced on that suffix first. Sends nothing."
- Decision (default): "Any suffix" is priced as Snipe prices a row whose suffix it can't tell (other suffixes of this and similar items at factor 1, Thin at best, SF 23.1), and the verdict line says so (7.2); Check listings now then arms Buy on any suffix (12.3).

### 5.5 The price boxes and Enter
- g (4 digits), s (2), c (2, only with copper support). Value `g*10000 + s*100 + c`; 0 or all empty = no price.
- Enter in any box, a suggestion pick, a suffix pick or an entry (13) runs the check (6) and repaints. The price used is always `P.item.price`, read from the boxes at that moment (an entry only prefills them, 13). Typing in a price box alone changes nothing on screen. Decision (default): the verdict follows Enter, never each keystroke (the board's "Enter checks it").
- Tooltips: L.box "Type any item seen in your scans. Enter checks it from saved data. Sends nothing."; the price boxes "Optional: the price you are looking at. Enter checks it. Sends nothing."

---

## 6. The model per item (pure reads, no request)

### 6.1 Inputs by where the item came from
| Entry | id, suffix | price | ctx (level window) | rule |
|---|---|---|---|---|
| Typed (5) | the pick; `sfx` from 5.4 | `P.item.price` (the boxes) | `QF.ctx()` (`opt.sim`) | 6.3 |
| Snipe entry (`x.row` set: a row entry of Sniper.lua, or Price check's own `P.deal`) | `x.id`; `x.onlySfx or x.sfx or "?"` (a `P.deal` carries `onlySfx`, "0" for no suffix, 12.2; a Sniper row entry has only `sfx`, as `judge` sets it, Sniper.lua:156) | `P.item.price`: the boxes, prefilled from `x.typed or x.row.min` by `QF.showPrice` (13) | `QF.ctx(x.search.sim)` | `QF.ruleOf(x.search)`, named `x.search.name` |
| Ledger (`ui.ledgerItem`: `{ name, link, key, quality }`) | `Core.itemIDFromKey(key)`; `QF.sfxOfKey(key) or "0"`, exactly as `QF.market` (Data.lua:699-705) | `P.item.price` (empty at entry, Decision 16, section 21) | `QF.ctx()` | 6.3 |

- Facts: a Snipe entry `fx = QF.factsFor(id, x.row.itemKey, x.quality)` (as `judge`, Sniper.lua:155; `d.quality` is set at Sniper.lua:171); a typed or Ledger item `fx = QF.factsFor(id)`, with no quality, exactly as `QF.market` (Data.lua:701), so a Ledger link's own quality never makes it differ from "Fair now". Then `fx.sfx = sfx` and `P.f = QF.fair(tostring(id), id, P.c, P.item.price, fx)` (Data.lua:664). A pet (Ledger key "p:<species>"): `QF.fair(key, nil, QF.ctx(), nil, nil)`, the goods model.
- **Edits.** Any change of the item or the suffix (a typed name, a suggestion, an SM pick, a Listed-row click) drops `P.item.entry`: from then on it is a typed lookup (`QF.ctx()`, 6.3's rule). A change of the price alone (Enter in a box) keeps the entry's rule and level window, and recomputes `P.f` and `P.v` at the new price.
- **The entry's own numbers.** While `P.item.entry` is set, the boxes still hold its own price (`x.typed or x.row.min`), `x.f` is set and no answer (`S.onLive` for this item) or scan (`QF.onScanDone`) has come since `QF.showPrice`, Price check shows the entry's own `x.f`, `x.v` and `x.st` instead of computing them again. `QF.fair` weighs every key by its age from `c.now` (`Core.fairSfx`, the 0.5^(dt/H) decay), so a second call minutes later can move the value by a few silver; reusing the row's numbers keeps "the same value as Snipe's row" exact. `P.good` is computed from `x.f` (it depends only on `f.v`, the rule and the cut). After an edit, an answer or a scan, everything is computed as above.

### 6.2 The same value as everywhere else
Every caller builds its fair value with this one call; the inputs above are the callers' own:
- from a Snipe row: `P.f` **is** the row's `d.f` (Sniper.lua:159, reused, 6.1), so `P.f.v`, `P.f.ev` and `QF.fairSources(P.f)` equal the row's even when the clock has moved on (tested, 18.2 G3 with the clock 10 minutes later and a db.live key present);
- from the Ledger with no price: `QF.market(key)` (LedgerUI.lua:73-77, "Fair now") and the item tooltip off a Snipe row (Data.lua's block: `QF.ctx()`, `QF.sfxOfKey`, no price) are the same call (tested, G4);
- typed, no price, the suffix of your bag item: Sell's fair (`QF.market(row.key, row.id, c)`, SellUI.lua:502).
- With a price typed, one listing at exactly that price leaves that suffix's view first (`C.liveView`'s judged listing, SF 23.1): the listing you are looking at never prices itself, as in Snipe.

### 6.3 Which rule ("your rule")
- A Snipe entry keeps its row's search (6.1).
- Otherwise `QF.searchesFor(it)` (new, Sniper.lua, 17.3) with `it = { class, sub, inv, q, req, ilvl, sfx, name }` (phase 5's listing shape, `docs/V2_PHASE5_SPEC.md` 6.4) from `fx`: `sfx` the suffix name (nil for "0" and "?"), `name` = base + " " + suffix (base alone for "0"; nil for "?", an unknown name, which passes a Name-has filter): the saved searches that would return this listing, in saved order. The first is the rule (`QF.ruleOf(s)`, `P.ruleName = s.name`); the others go in H.rule's tooltip. A suffix-listed search never matches "Any suffix" (`it.sfx` nil fails its suffix step, as Snipe's "no suffix").
- None: the **fallback rule** of ledger 233 as amended: `QF.defaultRule()` (Data.lua:709-712: `/qf opt defaultMaxPct` and `defaultMinProfit`, 60% and 1g at install, Some evidence, no vendor flips), built fresh at each check (PriceUI.lua `fallback()`), named "Default".
- Decision (maintainer, 2026-12-01): the fallback is the same default rule the item tooltip and Explore use, so with no matching search there is one Good buy up to number everywhere; it follows `/qf opt`. With a matching search Price check uses that search's rule, while the tooltip off a Snipe row keeps the default rule, so the two can differ then (the fair value never does).
- Decision (default): several searches match: the first in your saved order (the chip order), the rest named in the tooltip.

### 6.4 Verdict and Good buy up to
- `P.v = QF.verdict(price, P.f, P.rule, P.c, fx.vendor)` when a price is typed (Data.lua:686: pct, band, profit, star, why, flip).
- `P.good = QF.goodBuy(P.f, P.rule, P.c, fx.vendor)` (new, 17.2: `Core.goodBuy(f.v, rule, { cut, the 8 h deposit, f.st.str })`, Core.lua:740), nil without a fair value or when no price passes.

### 6.5 Worked example (the Plate replay of glue_integration_test.lua, fixtures/plate_scan.lua; Lofty Legguards of the Defender, itemID 14928)
- Typed "Lofty Legguards of the Defender", price 2g 69s 69c (26969). Plate matches (glue_integration_test.lua:1159-1162: Armor, Plate, Uncommon+, req. 45-60, ilvl 0-400, "of the Defender" among its suffixes; Mail legs does not): rule 70%, 1g, Some, vendor flips on (Lofty's vendor price is under the price: no flip).
- `P.f` = the row's: v 56100 (**5g 61s**), Thin, layer "other" ("other suffixes, scaled to the Defender"), nsim 0, factor 1 (glue_integration_test.lua:1368-1369).
- `P.v`: pct 48, "Very low", profit floor(56100 x 0.95) - 2534 - 26969 = 53295 - 2534 - 26969 = **23792 (+2g 37s)**, star "hollow" (Thin under Plate's Some).
- `P.good` = floorSilver(min(0.7 x 56100, 53295 - 2534 - 10000)) = floorSilver(min(39270, 40761)) = **39200 (3g 92s)**. With no matching search the fallback, `QF.defaultRule()` at 60%, gives floorSilver(min(33660, 40761)) = 33600 (3g 36s), the same as the tooltip's Good buy up to away from a Snipe row (glue_integration_test.lua:1363); the 18.4 mutation that fixes the fallback at 70% shows 3g 92s there, so G5 catches it.

### 6.6 Data read, per block (every read is saved data or this session's answers; nothing here sends)
| Block | db tables | Functions |
|---|---|---|
| Lookup (5) | `db.names` (new), `db.sfxBonus` (suffix names), `db.snap` (counts), `db.sfx` (SM's other suffixes) | `QF.ledger().links`, `Core.suffixOf`, `C.nameMatches` (new), `C.splitName` (new), `QF.snapListed`, `QF.factsFor`, `QF.itemKeys` (new) |
| Model (6) | `db.h`, `db.snap`, `db.live`, `db.sales`, `db.searches`, `db.items` (facts) | `QF.ctx`, `QF.factsFor`, `QF.fair`, `QF.verdict`, `QF.goodBuy` (new), `QF.searchesFor` (new), `C.searchFinds` (phase 5's), `QF.ruleOf` |
| Header, Fair (7, 8) | as the model; `QF.ledger().byName` (Risky) | `QF.fairSources`, `QF.fairWhy`, `Core.isTrap`, `ui.ruler` |
| How much it moves (9) | `db.snap` (similar listings), `db.h` (`P.f.hist`, `P.f.st`), `db.scanAt` (new) | `QF.similarListings`, `C.moveWord` (new), `C.dayBars` (new), `C.trendText` (reworded) |
| How fast it sells (10) | `db.sales`, `db.h`, `db.snap` | `QF.ledger().outs`, `Core.salesList`, `QF.sfxName`, `C.paceText` (new), `C.crowding` (new), `Core.snapFresh` |
| Listed (11) | `db.snap`, `db.live`, `db.names` | `QF.itemKeys` (new), `QF.sell.liveItem`, `C.band`, `C.sellNearby`, `QF.ledger().byName` |
| Footer (12) | - | `QF.snipe` (`status`, `opened`, `target`), `QF.openDeal` (the one send) |

---

## 7. Item header and verdict (ledger 233; y 112-176)

### 7.1 Left: the item
- H.icon: `C_Item.GetItemIconByID(id)` with the quality border (`ui.setItem`); H.name: base + suffix ("Lofty Legguards of the Defender"; "Any suffix": the base alone), 16 px, quality colour, up to 2 lines in 290 px, the full name in its tooltip.
- H.meta (12 sec): gear "Plate · Legs · Req. 50 · Item level 55" (`C_Item.GetItemSubClassInfo(class, sub)`, `C_Item.GetItemInventorySlotInfo(inv)`, `fx.req`, `fx.ilvl`; an unknown level is left out); weapons "Two-Handed Swords · Req. 36 · Item level 41"; goods the subclass name and "Req. N" when known; a pet "Battle pet".
- H.risky: shown when `Core.isTrap(it, P.f.st)` (Core.lua:989) is true, `it` = `QF.ledger().byName[name].item`; text "Risky", tooltip "Risky: " .. its reason ("you lost money on 2 of 2 flips").

### 7.2 Right: the verdict (each line right-aligned, at most 386 px; budgets in 4.5)
| Case | H.chip | H.good | H.line (14 px white) |
|---|---|---|---|
| price typed, ★ (`P.v.star == "full"`, not a vendor flip) | "48% · Very low" (band look) | "Good buy up to 3g 92s" | "Good buy: +2g 37s at fair value." |
| ☆ (Thin, the rule asks for Some) | band | as above | "Thin evidence: +2g 37s at fair value." |
| why "limit" | band | as above | "Over the 70% limit: +1g 20s at fair value." |
| why "profit" | band | as above | "Under the 1g minimum: +45s at fair value." |
| why "above" | band | as above | "Above fair value: -1g 05s if it sells at fair." |
| why "evidence" (Some, the rule asks for Solid) | band | as above | "Some evidence: this rule asks for Solid." |
| vendor flip (`P.v.flip` and `P.rule.vendor`) | band (or No price) | as above, when any | "Vendor flip: a vendor pays 1g 26s 73c (+16s)." (illustrative: Lofty's stored vendor price is 12673, fixtures/plate_scan.lua:3236, under the fixture's price, so the fixture shows no flip) |
| no price typed | "Good buy up to 3g 92s" (neutral) | hidden | "Fair value 5g 61s. Type a price to judge it." |
| no price passes (`P.good` nil) | price typed: band; else "Nothing passes the rule" (neutral) | hidden | "Fair value 9s: no price reaches the 1g profit." |
| no fair value | No price look | hidden | `QF.fairWhy(P.f)` ("No price: nothing of the Defender in 3 days", "No price · no scan yet"); for "Any suffix" PriceUI's own words "No price: nothing of any suffix in 3 days" (fairWhy's "its suffix is unknown" is Snipe's case, Data.lua:822, not a choice the user made) |
| "Any suffix" (an item with suffixes, none picked) | as the cases above | as above | as above; with no price typed: "Fair value 5g 61s for any suffix: pick one." |

The profit is `P.v.profit`, signed and coloured (`ui.signed`). H.line's tooltip: "The profit if it sells at fair value, after the 5% cut and the 8 h deposit." (the full line too when PriceUI had to cut a fairWhy sentence, 4.5). H.rule (12 sec): "Plate rule: at most 70%, 1g profit, Some evidence" ("Default rule: at most 70%, 1g profit, Some evidence"; PriceUI cuts a search name that would not let the line fit, 4.5); its tooltip: "The rule that judges it: the first of your saved searches whose filters would return this item (Plate). Also matching: <names or none>. No saved search matches: at most 70% of fair value, 1g profit." For a Snipe entry: "This row's search, Plate."

---

## 8. Fair value inset (ledger 233; y 180-290)
- F.lbl "Fair value", F.value `QF.money(P.f.v, "table")` ("5g 61s"), F.pips with `EVN[P.f.ev]` (a local `EVN = { Thin = 1, Some = 2, Solid = 3 }` in PriceUI.lua: UI.lua's own `EVN`, UI.lua:722, is local and not in `QF.ui`), F.ev "Thin evidence". Tooltip on F.lbl: the term text of 2b (design 4.7 "Fair value: What this item usually sells for ...").
- F.src (anchored after F.ev, 4.2): `QF.fairSources(P.f, true)` when it fits 2 lines of 383 px (the smallest width F.src gets, by the 6.6 px-a-character estimate of UI.lua:1306-1311: at most 116 characters), else `QF.fairSources(P.f)`; the long words always in its tooltip. Lofty: "Mostly other suffixes of this and similar items, scaled to the Defender".
- F.ruler: `F.ruler:set(price, P.f)` (UI.lua:336-420, `Core.ruler`, W = 700): zones, typical bracket (p25-p75 of your suffix's values), the gold fair tick, the marker "2g 69s 69c · 48%".
- Decision (default): with no price typed the ruler marks Good buy up to (`set(P.good, P.f)`, then its title reads "Good buy up to 3g 92s"); with neither, the fair value (title "Fair value 5g 61s").
- No fair value: F.value "No fair value", pips and word hidden, F.src the fairWhy words without "No price: " / "No price · " and capitalised, as Snipe's detail strip does (`whyWords`, UI.lua:948, and UI.lua:1367; `whyWords` is local, so PriceUI repeats its one `gsub` line): "Nothing of the Defender in 3 days"; for "Any suffix" "Nothing of any suffix in 3 days" (7.2). The ruler hidden, F.none: gear "Check listings now for live prices, or Scan." (no AH: "Open the Auction House and Check listings now, or Scan."); goods "Needs a few listings at a scan: Scan again later."

---

## 9. How much it moves (ledger 234; inset (12, 294))
- MV.title "How much it moves". MV.note (12 sec, at most 26 characters, 4.5): "all suffixes · N scan days" (N = bars drawn, 9.2; "all suffixes · 1 scan day"), or "all suffixes · 3 h apart" when 2 bars are drawn and both have a saved scan time within 12 h of each other (the hours rounded, at least 1). No bars: MV.note hidden. Decision (default): this replaces the board's "both tonight"; it says the same thing (one evening is not two days of movement) without guessing what "tonight" is. The note's tooltip: "The bars and the trend are every suffix of this item: its price history is kept per item. The sentence above them is your suffix only."
- MV.text, gear with a group: the similar listings of your suffix at your last scan: `QF.similarListings(id, fx, P.c.simX, P.c).list` (Data.lua:555), not yours (`e.mine`), whose `e.sfx == sfx` (no suffix: `e.part == "0"`), this item's own included; X / Y = their lowest and highest price. With 2 or more:
  - with an amount word (Word = `C.moveWord(P.f.p25, P.f.p75)`, 17.1): "Some: similar plate legs of the Defender list 1g 87s-10g 00s; typical 4g 10s-6g 05s.";
  - without one (`Core.fairSfx` sets p25 / p75 only with 3 or more values, Core.lua:684-689, so every Thin item with fewer has none): "Similar plate legs of the Defender list 1g 87s-10g 00s." (no word, no typical part).
  The noun is the subclass lowercased plus `ui.NOUNS[inv]` ("plate legs"), weapons the subclass name lowercased ("two-handed swords"). Fewer than 2: "Too few listings of the Defender at your last scan to say." "Any suffix": "Pick a suffix to see how its price moves."
- Goods: this item's listings at the last scan (`QF.snapListed`): "Some: listed 12s-20s at your last scan; typical 14s-16s." (p25/p75 from `C.fair`'s set; without them "Listed 12s-20s at your last scan.").
- No snapshot in 3 days: "No scan in the last 3 days: Scan to see today's spread."
- "typical" tooltip (on MV.text): "Typical: the middle half of your suffix's values: one usual price per similar item, and this item's own listings."

### 9.2 The scan-day bars
- `C.dayBars(P.f.hist, today, opt.keepDays, 2, 136)` (17.1): the newest 2 days of this item's history (all suffixes: history is kept per base item, design section 6), each from its cheapest to its middle listing at that day's last scan, on one scale, drawn on the 136 px track (x 98-234).
- Label (w 84, at most 12 characters): that day's last scan from `db.scanAt[house][d]` (new, 16.2) in local time: "21:59 scan" when it is today's local date, else "Nov 27 21:59"; a day with no time saved (scanned before this build): "Nov 27" (`date("%b %d", d * 86400 + 43200)`, the noon rule of SellUI.lua:692).
- Range text (w 112, right edge 352): "2g 45s - 6g 21s"; when "lo - hi" is over 17 characters (money of 100g or more), "from 123g 45s" (the low end; the full range in the bar's tooltip). Hover a bar: every day of the 14 in one tooltip, "Nov 26 18:40 scan: 2g 45s to 6g 21s, 3 listed".
- One day: one bar (the first row), MV.note "all suffixes · 1 scan day". None: no bars, the text line only; with no history at all MV.text reads "No scan days of this item yet."
- Decision (default): 2 bars drawn (the inset's room), every day in the tooltip.

### 9.3 The trend line (the Ideas TREND signal, moved here; ledger 238, design 4.3)
- MV.trend (12 body, (10, -82), one line): shown when `P.f.st.days >= 7` and `P.f.st.trend` (both from `C.stats(hist, today)`, Core.lua:163-187, which `QF.fair` already stores as `f.st`, Data.lua:680; `trend` = the 7-day median of the daily lows over the 14-day median, minus 1, set only with 3 or more points in each). Words: "Trend: " .. `C.trendText(P.f.st.trend)` .. " this week (cheapest, vs 14 days)": "Trend: up 13% this week (cheapest, vs 14 days)", "Trend: down 6% this week (cheapest, vs 14 days)", "Trend: flat this week (cheapest, vs 14 days)". Colour: `C.minus` for up (a buyer pays more), `C.plus` for down, `sec` for flat. Tooltip: "The cheapest listing per scan day: this week's middle value against the last 14 days'. All suffixes."
- Hidden otherwise (under 7 scan days of this item, or no trend): the row stays empty (no placeholder words).
- Decision (default): the trend is all suffixes (history is per base item, as the bars), shown from 7 scan days (design 4.3's "once there are 7 days of data"); Ideas' extra "3 or fewer listed" condition is dropped (Price check shows crowding beside it, 10.2).

---

## 10. How fast it sells and crowding (ledger 234; inset (386, 294))

### 10.1 Pace
- Sales of this item with your suffix in 14 days: your own (`QF.ledger().outs[id]` with `out == "sold"` and that key's suffix) and the ones your scans saw (`Core.salesList(db.sales[house][tostring(id)], today)`, group part to name with `QF.sfxName`, "0" none), snipes included (design 2.2: a snipe still counts toward how fast it sells). "Any suffix": every suffix. Goods: your sales `c.sales[id]` and `QF.scanSalePrices`.
- Window W = today - the oldest day of this item's history (14 days at most) + 1, at least 1.
- SP.pace: with sales: "About 2 a day (6 sales in 3 days: 1 yours, 5 seen at your scans)." from `C.paceText(n, W)` (17.1), whose lower-case "about ..." PriceUI capitalises (`:gsub("^%l", string.upper)`); 10 scan-seen sales (the cap of `db.sales` per item) read "10+ seen". None: "Not seen yet: sales show after two scans a few hours apart, and your own from the mail." (87 characters, 2 lines, 4.5).
- Tooltip: "QuickFlips sees a sale when a listing is gone between two of your scans a few hours apart, and books your own from the mail, so the real number is higher. 14 days, this suffix."

### 10.2 Crowding
- `C.crowding(P.f.hist, scanDay, now)` (17.1), `scanDay` = `Core.day(snap.t)` of the house's snapshot, nil without a fresh one (`Core.snapFresh`). `now` = the **other sellers'** listings at that snapshot, all suffixes: gear `P.f.all` (Data.lua:652, the count `keysOf` makes of the snapshot's listings that are not yours, Data.lua:420-428), goods `P.f.no` (`Core.ownLayer`'s count without your own, Core.lua:494-503). So Crowding's number is the same as the Listed block's and the tooltip's "(3 all suffixes)" (Data.lua:919-922). "Usual" is the history mean (history n, Scan.lua:163, counts every listing, yours too; a few of your own make "usual" a little higher, never the "now").
- Your suffix's own count is `P.f.key.n` (the newest view, SF 23.2), worded "2 of the Defender" or "none of the Defender"; "Any suffix" and goods have no per-suffix part.
| Case | SP.crowd |
|---|---|
| no fresh snapshot | "Crowding: no scan in the last 3 days." |
| fewer than 3 earlier days | "Crowding: 3 listed by others (all suffixes, none of the Defender); usual needs 3 scan days." |
| flooded (`C.floodRatio`'s rule, below) | "Crowding: 22 listed by others, about 5x the usual 4: prices may drop." (warn colour) |
| under half the usual (usual 4 or more) | "Crowding: 2 listed by others, under half the usual 9: little competition." |
| otherwise | "Crowding: 3 listed by others (usually about 4)." |
| none listed by others | "Crowding: none listed by others (usually about 4)." |
"Any suffix" and goods drop the bracket's suffix part: "(all suffixes)". Numbers: `floor(x + 0.5)`; the ratio "about 5x" is `floor(ratio + 0.5)`.
- Decision (default): crowding compares all suffixes against the mean of the earlier scan days in `C.floodRatio`'s window (Core.lua:976-985: `scanDay - 14 <= d < scanDay`; with the 14-day prune that is at most 13 days) and needs 3 of them; the flood test is `C.floodRatio`'s (`now >= 5`, 3 or more days, `now * days > 2 * sum`). No per-suffix "usual" is invented (SF 24.2).

---

## 11. Listed at your last scan (ledger 234; inset (12, 396))

### 11.1 Title and note
- LS.title "Listed at your last scan"; LS.note "21:59, 35 min ago" (`snap.t`, `ui.ago`). After an answer for this item newer than the snapshot (`QF.sell.liveItem[id].at > snap.t`): title "Listed now", note "checked just now: 7 listings, 3 suffixes" ("just now" under 60 s, else "checked " .. `ui.ago(age)`, "checked 2 min ago").
- No snapshot in 3 days and no answer: the two columns hide and LS.none (a 12 sec line at (10, -26), w 716) reads "No scan in the last 3 days: press Scan, or Check listings now for live prices."

### 11.2 Left: "This item" by suffix (from `QF.itemKeys(id, P.c)`, new, 17.2)
- One row per key with others' listings: `k.n` listed, cheapest = min of `k.prices` (other sellers only; SF 23.2), the chip `ui.vchip:set(C.band(cheapest, P.f.v))` (% of **this suffix's** fair; no fair value: the No price look). A key answered by a check comes from `db.live` (its `k.t`, no `k.scan`), the rest from the snapshot: one table, already merged by `keysOf` (Data.lua:408-458).
- Order: your suffix first (its name gold; none listed: the name "of the Defender" gold in its 170 px, and "none listed" 12 sec right-aligned at 276 in the money columns' room, no chip), then by cheapest. Names in full ("without a suffix" for "0"). "Any suffix": no gold row.
- Goods: one row, "this item", its listings (the snapshot's; after a check `QF.sell.liveItem[id].list` not yours).
- Over 4 rows: the 4th reads "+N more" and its tooltip lists every row ("of the Beast: 1 listed from 1g 50s, checked 2 min ago").
- Row tooltip: "<suffix>: N listed from X, at your last scan (21:59)" or "..., checked 2 min ago". Click: picks that suffix (5.4) and checks; sends nothing.

### 11.3 Right: similar items of your suffix
- LS.rightHead "Similar items of the Defender · req. 47-53" (`P.f.range`; "without a suffix" for "0"; 354 px, its column labels on the row below, 4.2); the window, the same as the fair value's (`opt.sim`, or a Snipe entry's search).
- Rows: `C.sellNearby(o).g3` (Core.lua:1438) with `o = { id, part = "-", sfx = sfx, lvl = fx.req or fx.ilvl, ilvl = fx.req == nil, price = price or P.f.v or 0, simX = P.c.simX, range = P.c.simX, own = {}, sim = <the `QF.similarListings` list of section 9, without `e.mine`>, money = QF.money }` (no suffix: `part = "0"`, `sfx = nil`): its lines of kind "similar", closest level first, then cheapest. Each: name (`db.names[r.id]` + " " + sfx, else "Item " .. r.id: no `C_Item.GetItemInfo` here, which would ask the server for an uncached item's data and design section 6 adds no item-data request; PriceUI cuts a name over 190 px with "...", the full name in the tooltip, 4.5), "×" .. r.n, cheapest `r.lo`, typical `r.med`. The % of this suffix's fair goes in the row tooltip ("of this item's fair value: 89%").
- None: one line "Nothing with "of the Defender" listed within 3 levels at your last scan." "Any suffix": "Pick a suffix to see similar items with it." Goods: "Similar items: armor and weapons only." Click a row: that item with your suffix in Price check (sends nothing).
- Over 4 rows: "+N more" as 11.2.

### 11.4 Your history (LS.history)
- From `QF.ledger().byName[name]` (Mail.lua:43-50), `name` = base + suffix; "Any suffix": every name equal to the base or starting with base .. " " (plain, case-sensitive, as the Ledger stores names), summed. Finished flips = the flips that are not `f.farmed` (a farmed sale has no buy, so no profit; the Ledger's best / worst leave them out the same way, LedgerUI.lua:250-253). Words: "Your history: 3 finished flips of it, +12g 40s in total; last sold for 9g 99s 99c (Nov 27)." (profit `ui.signed`, the last flip's `ask or net` exact, `date("%b %d", sellT)`); you also hold some: "... · you hold 1". None: "Your history: no finished flips of this item yet." (only farmed sales: the same line.)
- Decision (default): farmed sales are not "finished flips"; "Any suffix" sums every suffix of the base.

### 11.5 An answer that holds only one suffix (open check 6 not yet run)
`A` = the suffix names in the answer `QF.sell.liveItem[id].list` (`e.part`, `e.sfx`; yours included). When `#A == 1` and `QF.itemKeys(id)` has another suffix with listings:
- LS.note (warn): "the answer held only of the Beast: the other suffixes are from your last scan".
- The other rows keep their last-scan values (nothing absent from an answer is taken as sold, SF 23.2); fair value uses the answer only for the suffix it held.
- If your suffix is not in `A`, Buy is not armed (12.3) and P.status says so (12.4).
- An answer with no listing at all: LS.note "checked just now: none listed" (every suffix row keeps its scan values; Buy not armed).
- A big answer can arrive in parts: Blizzard's list loads more results as it scrolls (`ITEM_SEARCH_RESULTS_ADDED`, which SellUI.lua:1836 maps to the same handler, so `S.onLive` fires again and Price check repaints with the fuller list). Until then "N listings, K suffixes" and the `#A == 1` test can undercount (22).

---

## 12. Check listings now and Buy it in Snipe (ledger 235)

### 12.1 The button
- Enabled when `QF.ahOpen`, an item is shown, it has an itemID (not a pet) and no Price check search is on its way (`QF.snipe.itemKey` set and `QF.snipe.opened == P.deal`). Disabled tooltip: "Open the Auction House" (`ui.AH_ONLY`), pets "Pets can't be checked from here: search them in Blizzard's Buy tab." Enabled: "One item search for every listing of Lofty Legguards (all suffixes). Buy is then ready in Snipe for the cheapest of the Defender at or under 3g 92s. Sends 1 search.", where the price is the arming price `row.min` of 12.2 (the typed price when that is the lower, else Good buy up to); with `row.min` 0: "One item search for every listing of Lofty Legguards (all suffixes). No price passes your rule, so Buy will not be ready. Sends 1 search." The enabled state is set by the refresh and by `ui.onTick` (every second while shown).

### 12.2 The click: one request
```lua
-- PriceUI.lua, the button's OnClick (not a restricted button: SendSearchQuery is not protected)
local d = dealOf(P) -- the Snipe entry below
P.deal, P.refused = d, nil
QF.openDeal(d)      -- Sniper.lua:432: refuses while the AH is closed or the throttle is not ready; else 1 SendSearchQuery
if QF.snipe.status == "opening" then P.sentAt = GetTime() else P.refused = QF.snipe.status end -- "busy" / "closed"
```
`dealOf(P)` = `{ id = id, key = tostring(id), name = <base + suffix>, quality = fx.q, sfx = (sfx ~= "?" and sfx ~= "0") and sfx or nil, onlySfx = sfx ~= "?" and sfx or nil, pc = true, typed = P.item.price, f = P.f, st = P.f.st, vendor = fx.vendor, req = fx.req, ilvl = fx.ilvl, search = <the rule's search, or `FALLBACK` with name "Default" (6.3)>, row = { itemKey = C_AuctionHouse.MakeItemKey(id), key = Core.itemKeyString(<that key>), min = <the arming price below> }, v = <QF.verdict(row.min, P.f, rule, P.c, fx.vendor) when row.min > 0> }`. It is shaped as a Snipe row entry, so Snipe's detail strip (UI.lua `fillDetail`, `verdictText`) shows it and its own "Price check >" brings it back here (6.1). `onlySfx` is "0" for an item with no suffix, so the entry comes back as "No suffix" (6.1), never as "Any suffix".
- **The arming price `row.min`.** Sniper.lua:468 arms on `unit <= o.row.min` before any verdict, so `row.min` must never be a price that fails the rule:
  - `P.good` set: `math.min(P.item.price or P.good, P.good)` (a typed price under Good buy up to arms only at or under it; one over arms only at or under Good buy up to);
  - no `P.good`: `P.item.price` when `P.v` has a star (a vendor flip the rule takes), else 0.
  Example (G9b): fair 5g 61s, Good buy up to 3g 92s, typed 8g (the High band), the cheapest of the Defender at 7g: `row.min` = 3g 92s, 7g > 3g 92s and the verdict at 7g has no star, so Buy is not armed; P.status "Checked: the cheapest of the Defender is 7g 00s, over 3g 92s, so Buy is not armed."
  - Decision (default): Price check never arms Buy above Good buy up to, whatever price is typed.

### 12.3 Sniper.lua `onItem`: arm only your suffix
At Sniper.lua:455 the loop's condition gains `and sameSfx(o, x)`, with phase 5's field name and part reading (`docs/V2_PHASE5_SPEC.md` 9.3, so the merge keeps one filter):
```lua
local function partOf(link) return (Core.keyFromLink(link) or ""):match("^%d+:(.+)$") or "0" end
local function sameSfx(o, x) -- a part whose name is not learned yet never matches
  if not o.onlySfx then return true end
  local pt = partOf(x.itemLink)
  return (pt == "0" and "0" or QF.sfxName(pt)) == o.onlySfx
end
```
So the count (`o.seen`), the cheapest `r` and Buy all read your suffix only; a Snipe row's entry has no `onlySfx` and is unchanged. Arming is otherwise as today: at or under `o.row.min` (12.2's arming price), or while the verdict at that unit price still has a star. With `row.min` 0 nothing arms: `o.v` is nil, so the second branch runs, and a listing whose verdict has a star still arms, which is the rule passing; Price check's `row.min` 0 only happens when no price passes, so that branch finds none. The comment at Sniper.lua:466-467 reads "(a Price check entry: the lower of its typed price and its Good buy up to)".
- Decision (default): Check listings now goes through `QF.openDeal` (Snipe's own path), so Buy, its caps, its 120 s freshness and its P13 line are Snipe's; "Any suffix" arms on the cheapest listing of any suffix, as a grouped Snipe row would.

### 12.4 The answer, live (sends nothing)
- `SellUI.lua`'s handler records every generic answer (db.live per suffix, gear; `S.liveItem[id]` every listing) and then fires `S.onLive(itemKey)` (3.1), on `ITEM_SEARCH_RESULTS_UPDATED` and `_ADDED` alike. Price check listens (`QF.sell.onLive(fn)` in `ui.buildPrice`: `QF.hooks` tables are callable, Data.lua:56) and repaints when shown and `itemKey.itemID == P.item.id`: the fair value, the verdict and the Listed rows follow at once (and the entry's own numbers stop being reused, 6.1). It also listens to `QF.onTarget` for the arming: a plain list, not a `QF.hooks` table (Sniper.lua:21), so `QF.onTarget[#QF.onTarget + 1] = refresh` as UI.lua:1550 does; it fires after `onItem`. And `QF.onScanDone`, `QF.onLog` (asks and the history line) and `QF.onAH`. The two handlers may run in either order; both repaint.
- Blizzard's own item search of the shown item updates the rows the same way (it is an answer like any other) but arms nothing.

P.status words (12 sec, up to 2 lines, at most about 100 characters, 4.5). Every "Checked" / "Checking" row needs `QF.snipe.opened == P.deal` (once Snipe opens another row, P.status goes back to the first row); "Busy" and "AH closed" after a click come from `P.refused`, set by this click only (`QF.openDeal` does not set `opened` when it refuses, Sniper.lua:434-437), cleared by the next click or an item change.
| State | P.status |
|---|---|
| shown, nothing sent (or Snipe has since opened another row) | "One search for every listing of this item (all suffixes); then Buy is ready in Snipe." |
| AH closed | "Open the Auction House to check live listings." |
| sent (`QF.snipe.status == "opening"`) | "Checking..." |
| busy (`P.refused == "busy"`) | "Busy: press again" |
| armed (`QF.snipe.target`, fresh) | "Checked: 7 listings, 3 suffixes. Buy is ready in Snipe at 2g 69s 69c." (over the Good buy up to above: "...: fair 4g 87s without it.", 26) |
| armed, past Snipe's 120 s | "Checked 2 min ago: press again to get Buy ready." |
| dropped (`QF.snipe.status == "busy"`) | "Busy: press again" |
| a commodity (`P.refused == "commodity"`, nothing sent) | "A commodity: buy it in Blizzard's Buy tab." |
| no answer came (the AH closed while it waited) | the first row's words |
| gone | "Checked: the cheapest of the Defender is 7g 10s, over 3g 92s, so Buy is not armed." |
| nolisting | "Checked: no listing of the Defender right now." |
| nolisting, one-suffix answer | "Checked: only of the Beast came back. Search of the Defender in Blizzard's Buy tab." |
| row.min 0 (no price passes) | "Checked. Nothing at a price that passes your rule." |
"Any suffix" reads "of any suffix" where the rows say "of the Defender".

### 12.5 Buy it in Snipe >
Shown only while armed for `P.deal` (the row above). Click: `ui.showTab("snipe")`; sends nothing. Snipe's footer then reads "Buy · 2g 69s 69c" with the listing's name over it, and its detail strip shows `P.deal`. Tooltip: "Opens Snipe with Buy ready for this listing. Sends nothing; Buy is 1 purchase."

---

## 13. Every way into Market, and where it lands now (ledger 235)
Grep `MarketUI|QF.showMarket|openMarket|buildMarket|"market"` (at f1f056e; "openMarket" has no match):
| Today | After phase 4 | Same value because |
|---|---|---|
| The Market tab (UI.lua:1467) | The "Price check" tab: the last item of this session, else the start state (14) | - |
| Snipe detail strip "Market >" (UI.lua:1749, `QF.showMarket(QF.snipe.opened)`) | "Price check >" calls `QF.showPrice(QF.snipe.opened)`: that row's item, suffix (or "?"), price, level window and search | 6.1 row 2; test G3 |
| Ledger row "Market >" (LedgerUI.lua:326, Sold flips, Unsold and Totals by item; Totals opens the most profitable suffix, `nameOf`, LedgerUI.lua:197) | "Price check >" calls `QF.showPrice(ui.ledgerItem(...))`: that link's item and suffix, no price | 6.1 row 3 equals `QF.market(key)`, the Ledger's "Fair now"; test G4 |
| Market's own Ctrl-click on a Scan deal (MarketUI.lua:147-157, 1 item search) | Retired with the list (Explore's "Snipe it" replaces it in phase 5) | - |
| Slash commands, the item tooltip, Ideas | Never opened Market (Data.lua:1184-1213, the tooltip block, IdeasUI.lua): nothing to move | - |

`QF.showPrice(x)`: fills `P.item` from x (6.1), sets L.box to the full name and the price boxes (a Snipe entry: `x.typed or x.row.min`; Ledger: empty; from then on the boxes are the price, 6.1), shows the tab (`ui.showTab("price")`, its OnShow repaints; already shown: repaint). Sends nothing.

---

## 14. Empty states and edge cases (every one says what to do next)
| Situation | What shows |
|---|---|
| Fresh install: never scanned (no snapshot and no history in this house: a first scan running or cut short is still none, 26) | E: title "No scan yet"; body "Price check works from your last full scan. Open the Auction House and press Scan (about a minute); then type any item it saw."; hint "Nothing is sent until you press Scan." The lookup row stays usable (Ledger names, if any). |
| Scanned before, but no names yet and the snapshot is gone (`db.lastScan > 0`, no fresh snapshot: the first session after this build for a returning user; the login upkeep drops a snapshot over 3 days old, Data.lua:313-315) | E (no item shown): title "Your last scan is over 3 days old"; body "Press Scan (about a minute): item names are saved by each scan from now on, and every item it sees can be typed here."; hint as the next row's. |
| Scans, a fresh snapshot, but no names yet (the first session after this build) | E (no item shown): title "Type an item from your scans"; body "Item names are saved by each scan from now on: Scan once more (about a minute) and every item it sees can be typed here."; hint "Until then: Price check > in Snipe's detail strip or on a Ledger row opens an item here. Sends nothing." |
| Names, nothing chosen | E: title "Is this price a good deal?"; body "Type an item from your scans and, if you like, the price you are looking at. Enter checks it from saved data and sends nothing."; hint "Price check > in Snipe's detail strip or on a Ledger row opens an item here too." |
| Typed name not found | E: title "No item called "<text>" in your scans"; body "Names come from your full scans: an item seen in one can be checked here. Check the spelling, or Scan again." |
| Scan older than 3 days (the snapshot is gone, Data.lua upkeep) | The page renders: the header strip is already amber ("Prices are from 4 days ago: Scan"); gear fair value "No price: nothing of the Defender in 3 days" (goods keep `C.fair` over 7 days of history); MV and LS say "No scan in the last 3 days ..." (9, 11.1); bars and pace still show from history and sales. |
| Item never scanned (a Ledger entry not in `db.items`) | The page renders from what there is: no facts (meta "Item level unknown"), `QF.fairWhy`, LS "None of it at your last scan.", MV "No scan days of this item yet." |
| No saved searches | H.rule "Default rule: at most 60%, 1g profit, Some evidence" (6.3, at install). |
| AH closed (the panel floats, `/qf ledger`) | Everything from saved data shows; Check listings now disabled ("Open the Auction House"); Buy it in Snipe hidden. |
| A pet from the Ledger | Goods model; L.sfx hidden; Check listings now disabled (12.1). |
| A scan finishes while shown | `QF.onScanDone`: names reloaded, repaint (a new snapshot, new fair value). |

---

## 15. Every click and what it sends (phase 4)
| Where | Control (input) | Sends |
|---|---|---|
| Price check | Item box: typing, Enter, Tab, Escape | nothing |
| Price check | Suggestion row (click), "+N more" | nothing |
| Price check | Suffix button, a suffix row (click), the wheel | nothing |
| Price check | Price boxes: typing, Enter, Tab | nothing |
| Price check | This item / Similar rows (click), "+N more", hovers | nothing |
| Price check | **Check listings now** (click) | 1 `SendSearchQuery` (`C_AuctionHouse.MakeItemKey(itemID)`: every suffix), through `QF.openDeal`; nothing while the AH is closed or the throttle is not ready |
| Price check | Buy it in Snipe > (click) | nothing (opens Snipe; Buy there is 1 purchase, P13, unchanged) |
| Snipe | Price check > (click) | nothing |
| Ledger | Price check > (click) | nothing |
| Tabs | Price check (click) | nothing |
Events only read: `ITEM_SEARCH_RESULTS_UPDATED` / `ADDED` (via SellUI's handler and `S.onLive`, and Sniper's `onItem`), the scan's done hook, `QF.onLog`, `QF.onAH`. `ui.onTick` only sets text and enables.

---

## 16. Saved data (budget: the whole file under 3 MB, design section 6)

### 16.1 `db.names` (new): itemID -> base name
- Written in `Scan.lua` `readRow`, inside the once-per-item block after `GetItemInfo` (Scan.lua:70), for items that are not battle pets: `if base and QF.db.names[itemID] ~= base then QF.db.names[itemID] = base end` (the scan already makes that read; no new call, no request). An item whose base name is not cached in that scan gets its name at a later scan.
- Size: one line per item seen, never pruned (as `db.items`): about 4,000 items x 30 B = about 0.12 MB at steady state. `fill()` adds the table; `db.v` stays 2; no migration.
- Decision (default): names come from scans only (no pass that reads the item cache for older items); until the first scan after this build, the lookup knows the Ledger's names.

### 16.2 `db.scanAt` (new): house -> day -> the server time of that day's last full scan
- Written in `Scan.lua` `finish` (Scan.lua:210): `local at = db.scanAt[s.house]; at[s.today] = s.t; Core.pruneDays(at, s.today, s.keepDays)` (Core.lua:935). 14 numbers per house, under 1 KB. Read only by 9.2.
- Decision (default): days scanned before this build have no time and are labelled by date.

### 16.3 Fields only Market used
| Field | Writer | Readers before | After phase 4 |
|---|---|---|---|
| `db.scanDeals` | Scan.lua `judge` (deals half, :196-204) and `finish` (:212) | MarketUI only | **No longer read** (amended by the maintainer: phase 5 owns the judge phase's removal and every shared deletion, `scanDeals`, `flooded`, `QF.mineAt`, `Core.pushTop`, `Core.floodRatio`, `db.hours`, once nothing reads them). Phase 4 only stops reading it; Scan.lua's judge still writes it until the merge. |
| `db.hours` | Scan.lua `finish` | MarketUI heat map, Ideas (`QF.hours`) | kept (Ideas); phase 5 decides |
| `db.flooded` | Scan.lua `judge` / `finish` | MarketUI list, Ideas card | kept (Ideas); phase 5 decides |
| `db.keymap` | Data.lua item-search handler | `QF.itemKeyOf` (Market), the login's `db.sfxId` seeding | kept (still read at login); `QF.itemKeyOf` deleted |
- Decision (default): `db.scanDeals` stops being written and stays on disk untouched; nothing saved is deleted.

---

## 17. New and changed functions

### 17.1 Core.lua (pure; tests in core_test.lua)
- `C.nameMatches(want, list, limit, more) -> out, total, done` (**new**): `want` lowercased and trimmed (under 2 characters: `{}`, 0, true); `list` = `{ { id, name, low } }`. Tiers: 1 `low == want`; 2 `low` starts with `want`; 3 a word of `low` starts with `want` (`(" " .. low):find(" " .. want, 1, true)`); 4 `want` anywhere. Each entry lands in its **first** matching tier only (Lofty Helm matches tiers 2, 3 and 4: it is tier 2). Each tier A-Z by name, then by id. `out` holds the first `limit`; `total` all matches found. `more` (optional, a function from the glue; Core makes no WoW call): called after every 500 entries; when it returns false the pass stops there with `done = false` (`out` and `total` cover the entries looked at); otherwise `done = true`. Examples: list Lofty Legguards (14928), Lofty Helm (14930), Gauntlets of the Lofty (99001, illustrative), Plofty Ring (99002, illustrative); `want` "lofty" -> out Lofty Helm, Lofty Legguards (tier 2), Gauntlets of the Lofty (tier 3), Plofty Ring (tier 4); total 4, done true; limit 2 -> 2 entries, total 4; "lofty legguards" -> Lofty Legguards alone (tier 1, nothing else contains it); "lo" -> the same four in the same order; "l" -> `{}`, 0. A 600-entry list whose `more` returns false at its first call: only entries 1-500 are looked at, done false.
- `C.splitName(text, suffixes) -> base, sfx` (**new**): the longest suffix name in `suffixes` that ends `text` after a space, case-insensitive; base = what is before it, trimmed; sfx = the name as listed. None, or nothing before it: `text, nil`. Examples with `{ "of the Defender", "of Defense", "of the Bear" }`: "Lofty Legguards of the Defender" -> "Lofty Legguards", "of the Defender"; "lofty legguards OF THE BEAR" -> "lofty legguards", "of the Bear"; "Staff of Jordan" -> "Staff of Jordan", nil; "of the Bear" -> "of the Bear", nil. Longest: with `{ "Bear Cub", "of the Bear Cub" }` both end "Ring of the Bear Cub"; the longer wins -> "Ring", "of the Bear Cub" (the shorter would give "Ring of the").
- `C.crowding(hist, scanDay, now) -> t` (**new**): `now` = the other sellers' listings at the snapshot (10.2; the glue passes it); `t.now = now`, nil when `scanDay` is nil (then nothing else is set). `t.days`, `sum` = the points with `scanDay - 14 <= d < scanDay` (`C.floodRatio`'s window, Core.lua:981; at most 13 after the 14-day prune); `t.usual = sum / days` when `t.days >= 3`; `t.ratio = now / usual`; `t.flooded = now >= 5 and days >= 3 and now * days > 2 * sum` (`C.floodRatio`'s test, Core.lua:985); `t.few = usual >= 4 and ratio <= 0.5`. Examples: the Lofty base history "20782:24500:62100:3;20783:62100:93972:2" (fixtures/plate_scan.lua:1870), scanDay 20783, now 3 -> days 1, usual nil (the few-days words). "20779:100:200:4;20780:100:200:4;20781:100:200:5;20783:100:200:22", scanDay 20783, now 22 -> days 3, sum 13, usual 4.33, ratio 5.08, flooded true (66 > 26; words "about 5x the usual 4"). The same history, scanDay 20784, now 2 -> days 4, sum 35, usual 8.75, ratio 0.23, few true ("under half the usual 9"). The flood edge: "1:1:1:4;2:1:1:4;3:1:1:5", scanDay 4, now 9 -> flooded (27 > 26); "1:1:1:4;2:1:1:4;3:1:1:4", scanDay 4, now 8 -> **not** flooded (24 = 24). Now 4 against usual 4.33: neither.
- `C.paceText(n, days) -> text or nil` (**new**): per = n / days; per >= 1: "about " .. floor(per + 0.5) .. " a day"; per x 7 >= 1: "about " .. floor(per x 7 + 0.5) .. " a week"; else "about 1 every " .. floor(days / n + 0.5) .. " days"; n 0: nil. Lower case: PriceUI capitalises it at the start of SP.pace (10.1). Examples: (6, 3) "about 2 a day"; (3, 14) "about 2 a week" (1.5 rounds up); (2, 14) "about 1 a week"; (1, 14) "about 1 every 14 days"; (0, 5) nil.
- `C.moveWord(p25, p75) -> word or nil` (**new**): nil unless both and p25 > 0; r = p75 / p25: under 1.3 "A little", under 2 "Some", else "A lot". Examples: (62100, 79900) r 1.287 "A little"; (50000, 90000) "Some"; (50000, 120000) "A lot"; (nil, 5) nil.
- `C.dayBars(hist, today, keepDays, n, W) -> bars, lo, hi` (**new**): the newest `n` points with `d > today - keepDays` and min > 0, oldest first, each `{ d, lo = min, hi = max(min, med), n, x0, x1 }` on one scale `lo`..`hi` (the drawn bars only): `x(p) = floor((p - lo) / (hi - lo) x W + 0.5)`, `x1 >= x0 + 2`; no span (hi == lo): every bar `x0 = W/2 - 1, x1 = W/2 + 1`. Example: the Lofty history, today 20784, keepDays 14, n 2, W 136 -> lo 24500, hi 93972; day 20782 x0 0, x1 floor(37600 / 69472 x 136 + 0.5) = floor(74.1) = 74; day 20783 x0 74, x1 136. Today 20796 -> only day 20783 (20782 is outside 14 days): its own scale 62100..93972, x0 0, x1 136. n 1, today 20784 -> only day 20783, x0 0, x1 136 (its own scale, not the 14 days'). One day "20783:50000:50000:1" alone: no span, x0 67, x1 69.
- `C.trendText(t) -> text or nil` (**reworded**; Core.lua:1005, its only caller was Market): p = floor(|t| x 100 + 0.5); nil -> nil; p 0 -> "flat"; t > 0 -> "up " .. p .. "%"; else "down " .. p .. "%". No colour codes (PriceUI colours the line, 9.3). Examples: (nil) nil; (-0.06) "down 6%"; (0.125) "up 13%" (rounded); (0.004) "flat"; (-0.004) "flat"; the existing `C.stats` case (7-day median 94 over 14-day median 97) "down 3%".
- `C.searchFinds(s, q, it) -> true | false, step` (**new**, defined in `docs/V2_PHASE5_SPEC.md` 6.4, word for word; 3.3): phase 4 adds it only if its clone builds before phase 5's, from that definition and with phase 5's `searchFinds_plate` test; the merge keeps one copy.

### 17.2 Data.lua
- `QF.itemKeys(id, c) -> keys` (**new**): `c = c or QF.ctx(); QF.needFacts(); memoFor(c.today); return keysOf(c, id).keys` (Data.lua:408: name -> `{ prices, n, t, scan, view, outs }`, others' listings only, the newest view per suffix). Memoized with `keysOf`.
- `QF.goodBuy(f, rule, c, vendor) -> copper or nil` (**new**): `return f.v and Core.goodBuy(f.v, rule, terms(c or QF.ctx(), vendor, f))` (Data.lua:693 `terms`). The tooltip's line (Data.lua:939-940) becomes `local good = QF.goodBuy(f, rule or QF.defaultRule(), c, fx and fx.vendor or select(11, C_Item.GetItemInfo(link or data.id)))`; its output is unchanged (the tooltip tests stay as they are; the tooltip keeps `QF.defaultRule()`, 6.3).

### 17.3 Sniper.lua
- `QF.searchesFor(it) -> list` (**new**): `it` as 6.3 (`{ class, sub, inv, q, req, ilvl, sfx, name }`). For each `s` in `QF.db.searches`, in saved order, `s` is in the list when `Core.searchFinds(s, q, it)` is true, with `q = { classes = QF.searchQuery(s).itemClassFilters, qualities = <the set of s.qualities>, minLevel = s.minLevel, maxLevel = s.maxLevel }`, built as phase 5 6.4 says (`QF.searchQuery`, Sniper.lua:48, builds a table and sends nothing; the qualities as `send` records them, Sniper.lua:359-361). No other rule: the suffix, Name has, item level and "Uncollected only" are `C.searchFinds`'s steps and decisions.
- `onItem`'s `onlySfx` (12.3).

### 17.4 SellUI.lua
- `S.onLive` (3.1). PriceUI adds its listener in `ui.buildPrice`.

---

## 18. Tests and acceptance

### 18.1 core_test.lua (`tests/run.lua`)
| Test | Asserts |
|---|---|
| "nameMatches: tiers, first tier only, A-Z, limit, total, more" | the 17.1 examples exactly (order, `total`, `done`, under 2 characters empty); Lofty Helm appears once (tier 2); the 600-entry list with a `more` that returns false at its first call: `done == false` and only entries 1-500 matched |
| "splitName: the longest suffix at the end, any case" | the four 17.1 examples; `{ "Bear Cub", "of the Bear Cub" }` on "Ring of the Bear Cub" -> "Ring", "of the Bear Cub" |
| "crowding: few days, flooded, under half, the flood edge, no snapshot" | the three 17.1 examples; `scanDay` nil -> `t.now == nil`; `C.crowding("1:1:1:4;2:1:1:4;3:1:1:5", 4, 9).flooded == true` (27 > 26); `C.crowding("1:1:1:4;2:1:1:4;3:1:1:4", 4, 8).flooded == false` (24 = 24: the `>` edge); now 4 against usual 4.33 neither flooded nor few; a point 14 days before `scanDay` counts, one 15 days before does not |
| "paceText: a day, a week, every N days, none" | the five 17.1 examples |
| "moveWord: thresholds" | the four examples; r exactly 1.3 -> "Some"; exactly 2 -> "A lot" |
| "dayBars: the Lofty history, one day, the 14-day edge, n 1" | the 17.1 examples (W 136: x1 74, then 74-136); n 1 today 20784 -> only 20783 with `x0 == 0` and `x1 == 136` (its own scale; a scale over all 14 days would give x0 74); no span -> 67, 69 |
| "trendText: up, down, flat" (rewrites the trendText half of core_test.lua:382-392) | the six 17.1 examples |
| removed | the volatilityLabel half of "volatilityLabel and trendText" (core_test.lua:382-385); the test is renamed "trendText: up, down, flat" |
| "searchFinds_plate" | phase 5's (`docs/V2_PHASE5_SPEC.md` 6.4 and its tests); added by whichever clone builds `C.searchFinds` first, one copy after the merge |

### 18.2 glue_integration_test.lua (Market's tests at :716, :818, :905, :917, :1096 and Market's half of :1004 are replaced in place by these; its mock world loads every TOC file and holds the Plate replay)
| Id | Test | Asserts |
|---|---|---|
| G1 | "price check: the third tab; the start state; sends nothing" | tab 3 label "Price check", key "price"; with names and no item: E title "Is this price a good deal?"; no `C_AuctionHouse.*` call recorded by opening it |
| G2 | "price check: suggestions from saved names; Enter with a full name; Enter only; sends nothing" | `db.names[14928] = "Lofty Legguards"`; typing "loft" (user) shows SG row 1 "Lofty Legguards" with meta containing "Req. 50"; Enter on "Lofty Legguards of the Defender" -> `P.item.id` 14928, `sfx` "of the Defender"; typing "lofty legguards of the d" still offers Lofty Legguards; a non-user OnTextChanged shows nothing; typing 2 / 69 / 69 into the price boxes **without** Enter leaves H.chip's text and `P.v` as they were; Enter in the copper box then shows "48% · Very low"; 0 sends |
| G2b | "price check: the 5 ms limit" | 600 names matching "lo" and `debugprofilestop` mocked to advance 6 ms per call: SG shows the matches of the first 500 and its last row reads "Keep typing to narrow it"; 0 sends |
| G2c | "price check: has suffixes comes from the item's keys" | Lofty (snapshot keys of the Beast, Magic): L.sfx "Any suffix", SM open by itself; a plate item with only "0" keys: L.sfx "No suffix", enabled, SM not open; clicking L.sfx opens SM with "No suffix" and the plate suffixes under the divider |
| G3 | "price check: the same value as Snipe's row (the Lofty replay)" | after the replay, `QF.showPrice(QF.snipe.byKey[LOFTY_KEY])`: `P.f == d.f` (the same table), `P.f.v` 56100, ev Thin, `QF.fairSources(P.f) == QF.fairSources(d.f)`; H.chip "48% · Very low"; H.good "Good buy up to 3g 92s"; H.line "Thin evidence: |cff5fe08f+2g 37s|r at fair value." (the profit through `ui.signed`); H.rule starts "Plate rule:"; price boxes 2 / 69 / 69. Then the clock moved 6 h and `QF.recordLive(14928, "of the Defender", { 30000 }, 1)` written **without** `S.onLive`: `QF.showPrice` of the same row still shows `P.f.v == d.f.v`; after `QF.fire(QF.sell.onLive, key14928)`, `P.f ~= d.f` (recomputed with the live key) |
| G3b | "price check: edits from a Snipe entry" | from the Lofty row, typing 3g 00s 00c and Enter: `P.v.pct` is 3g's (53%), `P.ruleName` still "Plate" and `P.c.simX` the row search's; picking "of the Knight" in SM: `P.item.entry == nil`, `P.c.simX == opt.sim`, the rule from `QF.searchesFor` |
| G3c | "price check: a Snipe entry keeps its search's level window" | the Plate search with `sim = 5`, its Lofty row: `P.c.simX == 5` and `P.f.range` equals the row's `d.f.range` |
| G4 | "price check: the same value as the Ledger's Fair now and the tooltip" | `QF.showPrice(QF.ui.ledgerItem("Green Iron Leggings"))`: `P.f.v == select(1, QF.market(key))`, also with a ledger link whose quality differs from the stored one; the item tooltip's "Fair value" line is `QF.money(P.f.v, "table") .. " · " .. P.f.ev .. " evidence"`; price boxes empty; H.chip "Good buy up to ..." |
| G5 | "price check: the rule: the row's search, the first matching search, else the default rule" | typed "Lofty Legguards of the Defender" -> Plate (70%), Good buy 3g 92s at 2g 69s 69c; with Plate taken out of `db.searches`: H.rule "Default rule: at most 60%, 1g profit, Some evidence", Good buy 3g 36s, the tooltip's 3g 36s; with `opt.defaultMaxPct = 0.7` both 3g 92s; with `opt.defaultMinProfit = 30000` (the profit binds) both 2g 07s; "Lofty Legguards of Magic" -> "Default rule" (Plate lists no "of Magic"); two matching searches -> the first, the second named in H.rule's tooltip; no searches -> Default; `QF.searchesFor` with a text filter, an ilvl range and "Any suffix" (`it.sfx` nil: a suffix-listed search never matches; an unknown name passes a text filter) |
| G6 | "price check: Check listings now is one item search, only with the AH open and the throttle ready" | click -> `count("C_AuctionHouse.SendSearchQuery")` + 1 with `{ itemID = 14928, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }`; `W.ready = false` -> + 0, `P.refused == "busy"` and P.status "Busy: press again"; AH closed -> disabled, + 0; a pet -> disabled; a second click while it waits -> disabled |
| G7 | "price check: the answer repaints live and arms Snipe's Buy on your suffix only" | answer of 3 listings: Beast 1g 50s, Defender 3g 10s, Magic 6g 00s (others'): LS title "Listed now", note "checked just now: 3 listings, 3 suffixes", the Defender row first and gold with "3g 10s"; `QF.snipe.target.buyout == 31000` (not the cheaper Beast); P.buyLink shown; click it -> shown tab "snipe", 0 sends; P.f re-read (db.live has the Defender key); Buy's OnClick line unchanged. Then check of Magic (answer Magic 6g 00s: not armed) and Snipe opens its own Defender row (`QF.openDeal(LOFTY_D)`, in a click): while it waits P.status is the idle line "One search for every listing of this item (all suffixes); then Buy is ready in Snipe.", not "Checking..."; its answer (the Defender 3g 50s, on the row's key) arms Snipe at 35000 and Price check leaves it armed; P.status the idle line, P.buyLink hidden |
| G7b | "price check: a two-suffix answer is not a one-suffix answer" | snapshot with Beast, Magic, Defender; answer Beast and Defender: no warn note (LS.note "checked just now: 2 listings, 2 suffixes") |
| G8 | "price check: an answer that holds one suffix only" | snapshot with Beast, Magic, Defender; answer only Beast -> LS.note "the answer held only of the Beast: the other suffixes are from your last scan"; the Magic and Defender rows keep their scan prices; no target; P.status "Checked: only of the Beast came back. Search of the Defender in Blizzard's Buy tab." |
| G9 | "price check: Any suffix arms on any suffix; no price passes arms nothing; no suffix comes back as No suffix" | `sfx "?"` -> `P.deal.want` nil, target = the cheapest of any suffix at or under Good buy up to; `P.good` nil and no price -> `row.min` 0, no target, P.status "Checked. Nothing at a price that passes your rule."; a no-suffix item checked, then Snipe's "Price check >" on `P.deal`: `P.item.sfx == "0"`, L.sfx "No suffix" |
| G9b | "price check: a typed price over Good buy up to never arms above it" | fair 5g 61s, typed 8g 00s, an answer whose cheapest Defender is 7g 00s: `P.deal.row.min == 39200`, no target, P.status "Checked: the cheapest of the Defender is 7g 00s, over 3g 92s, so Buy is not armed."; typed 3g 00s and a Defender at 3g 50s: target armed (the verdict at 3g 50s has a star) |
| G10 | "price check: empty states" | fresh DB (`db.lastScan == 0`): E "No scan yet" + body with "press Scan"; `db.lastScan > 0`, no snapshot, no names: E title "Your last scan is over 3 days old"; a fresh snapshot but no names: "Item names are saved by each scan from now on"; unknown typed name: 'No item called "xyz" in your scans'; snapshot 4 days old: F.src "Nothing of the Defender in 3 days" and LS "No scan in the last 3 days: press Scan, or Check listings now for live prices."; no searches: H.rule starts "Default rule:" |
| G11 | "price check: how much it moves, how fast it sells, crowding" | Lofty, with `db.scanAt[house] = { [20782] = T, [20783] = T + 3 * 3600 }`: MV.note "all suffixes · 3 h apart"; with `db.scanAt[house] = {}`: MV.note "all suffixes · 2 scan days" and the labels "Nov 26" / "Nov 27" style dates; two bars with x ranges 0-74 and 74-136; MV.text without a word (Lofty is Thin, no p25): "Similar plate legs of the Defender list ..." or, with fewer than 2, "Too few listings of the Defender at your last scan to say."; SP.pace "Not seen yet: sales show after two scans a few hours apart, and your own from the mail."; with two seen sales of the Defender (db.sales) and one of yours (today 20783, history from 20782: W 2) -> "About 2 a day (3 sales in 2 days: 1 yours, 2 seen at your scans)."; SP.crowd "Crowding: 3 listed by others (all suffixes, none of the Defender); usual needs 3 scan days." (3 = `P.f.all`, the same number as the tooltip's "(3 all suffixes)") |
| G11b | "price check: the trend line from 7 scan days" | an item with history on today-12, -11, -10, -9 at 100 and today-5, -4, -3 at 94 (7 days): MV.trend "Trend: down 6% this week (cheapest, vs 14 days)"; without the today-9 point (6 days): MV.trend hidden |
| G12 | "price check: Listed rows, similar items, your history, Risky" | the left rows' order and chips (`C.band` of cheapest vs `P.f.v`); a "none listed" row of your suffix; the right column = `C.sellNearby` g3 of your suffix, others' listings only (a listing of yours never shows as cheapest); similar names from `db.names`, else "Item N" (no `C_Item.GetItemInfo` call recorded by the refresh); "+N more" past 4; a losing item shows Risky and "Your history: 2 finished flips of it, -1g 20s in total; ..."; a farmed sale is not counted; a row click changes the item, 0 sends |
| G13 | "price check: refreshes create no frames, font strings or textures" | counts before / after 20 refreshes, every entry kind, both popups opened |
| G14 | "price check floating (AH closed): it renders; nothing is sent" | as Market's old :1096, for the new page |
| - | "events, timers, tickers and OnUpdate never send a query (rule 2)" (:1042) | extended: `S.onLive`, `QF.onTarget`, `ui.onTick` with Price check shown send nothing |
| - | TOC order (:394), API list (:409-412), the file list (:2058) | `PriceUI.lua` in MarketUI.lua's place; `showPrice`, `itemKeys`, `goodBuy`, `searchesFor` in, `showMarket`, `observed`, `itemKeyOf` out |

### 18.3 Other suites
- **glue_sniper_ui_test**: the detail strip test (:1553) reads "Price check >", its click calls `QF.showPrice` with `QF.snipe.opened` and sends nothing (:1608-1614, :3267-3269); the shell and tab tests (:2646, :2666, :2685, :2975) use key "price" and label "Price check"; `onItem` with `want` (a Snipe row's entry has none: the existing saturation counts are unchanged, SF 24.5); section 16's every-control test includes Price check's controls.
- **glue_ledger_ui_test**: `QF.showPrice` stub in place of `QF.showMarket` (:225); "Price check > opens the most profitable suffix" (:620); the row link label and its one call (:784-786).
- **glue_data_scan_test**: `QF.observed()` assertions (:767, :798, :973-977, :988-1006) read `QF.hours()`'s `minutes` and `days`; the scan-deals assertions (:738, :749, :801-802, :845, :889-900, :923) become "a scan writes no db.scanDeals; an old one is left as it was"; the tests at :1427 (memo wipe) and :2546 (a post between two scans) keep their `QF.fair` assertions and drop their scan-deal legs (:1441, :2571); the test at :2578 (a Snipe batch between a scan's apply and its judge, about the scan's deals only) is deleted; new: a scan writes `db.names[id]` from its GetItemInfo read (not for pets; an uncached base writes nothing), `db.scanAt[house][today] = s.t`, pruned at 14 days.
- **glue_sell_test**: `S.onLive` fires once per answer event (`ITEM_SEARCH_RESULTS_UPDATED` and `_ADDED` each fire it once), after `recordLive` (its listener sees the new db.live).
- **glue_fresh_test**: the Market steps (:562-565, :646-647) become "tab Price check" and `has(s1, "press Scan")` on its E body; typing a bag item's name shows the not-found or no-names state without a Lua error.
- **layout_preview**: section 19.

### 18.4 Mutations (each must make a test fail; list the results in the verification)
| Mutation | Caught by |
|---|---|
| drop `and sameSfx(o, x)` | G7 (arms the Beast) |
| an unnamed part read as "0" | G9 (a no-suffix item's answer with an unnamed bonus) |
| `QF.searchesFor` passes `sfx = nil` (ignores the suffix) | G5 (the Defender would lose Plate) |
| the fallback fixed at 70% | G5 (the no-search leg shows 3g 92s, not 3g 36s) |
| `#A == 1` -> `#A <= 2` | G7b (a 2-suffix answer shows the warning) |
| the price boxes ignored for a Snipe entry (`x.row.min` used after an edit) | G3b (53% not shown) |
| `QF.ctx()` in place of `QF.ctx(x.search.sim)` for a Snipe entry | G3c (simX 5) |
| the entry's own numbers not reused (recomputed at `QF.showPrice`) | G3 (`P.f == d.f` fails; with the live key the value moves) |
| the entry's numbers reused after `S.onLive` | G3 (`P.f ~= d.f` fails) |
| `row.min = P.item.price or P.good` (the old rule) | G9b (arms at 7g) |
| `dealOf` drops `onlySfx` for "0" | G9 (comes back "Any suffix") |
| P.status ignores `QF.snipe.opened == P.deal` | G7 ("Checking..." while Snipe checks another row) |
| `armed()` ignores `QF.snipe.opened == P.deal` | G7 (S.onLive disarms Snipe's own Defender row) |
| crowding's now from history n instead of `P.f.all` | G11 ("2 listed") |
| MV.trend shown under 7 scan days | G11b |
| `C.crowding` `>` -> `>=` in the flood test | core crowding (24 = 24) |
| `C.dayBars` scale over all 14 days instead of the drawn bars | core dayBars (n 1: x0 0, x1 136) |
| `C.nameMatches` tier 3 before tier 2 | core nameMatches |
| `C.nameMatches` ignores `more` | core nameMatches (600 entries), G2b |
| Check listings now sends while `IsThrottledMessageSystemReady()` is false | G6 |
| typing in a box (OnTextChanged) runs the check | G2 (the chip unchanged until Enter) |
| has suffixes taken from the type's factors | G2c (a fixed-stat plate item opens SM) |

### 18.5 Acceptance
All suites green (`tests/run.lua` and each glue file), `luac -p` clean on every file, the layout preview's lint only panel>tabBar at Size 100, 115 and 130, the four P13 `OnClick` lines byte-identical to f1f056e, no new global (the integration test's global-write audit), no named frame, no `hooksecurefunc` / `HookScript` added, `grep -n "AuctionHouseFrame" PriceUI.lua` empty, hygiene grep clean (no player names, no tool mentions, no temporary-folder paths).

---

## 19. Layout preview (`tests/layout_preview.lua`)
Data: the Plate fixture's Lofty Legguards (as `market_*` used `ITEMS`), `db.names` for the fixture items, `db.scanAt` with two times 3 h apart, the Plate search. The four `market_*` states (:1411-1430) are replaced by:
| State | Shows |
|---|---|
| `price_lofty` | the board: Lofty Legguards of the Defender, 2g 69s 69c typed, Plate rule, ☆ verdict, ruler, 2 bars, Not seen yet, crowding, 3 suffix rows, similar rows, history line |
| `price_lofty_115`, `price_lofty_130` | the same at Size 115% and 130% |
| `price_noprice` | no price typed: the neutral chip "Good buy up to 3g 92s", the ruler at Good buy up to |
| `price_suggest` | "loft" typed: SG open with 3 rows and their meta |
| `price_suffixes` | SM open: Any suffix, 3 seen, the divider, other suffixes of plate |
| `price_checked` | after an answer of 3 suffixes: "Listed now", Buy armed, "Buy it in Snipe >" |
| `price_one_suffix` | an answer of one suffix only: the warn note and the status |
| `price_nofair` | a gear item with no fair value: No price chip, F.none |
| `price_goods` | a recipe (goods model): no suffix button, "Similar items: armor and weapons only." |
| `price_history` | a losing item: Risky, the longest history line |
| `price_long` | the longest fixture name with the longest suffix name ("of the Physician"), a 30-character search name in H.rule (PriceUI cuts it so the line fits, 4.5), a similar-item name over 190 px (cut by PriceUI), money of 123g 45s in H.good and the range column |
| `price_trend` | an item with 8 scan days: MV.trend "Trend: down 6% this week (cheapest, vs 14 days)" under the two bars |
| `price_wide` | Good buy up to 123g 45s beside a "150% · Very high" chip, with a 2-line item name (the 4.5 header budget) |
| `price_empty`, `price_first`, `price_nonames`, `price_stale_nonames`, `price_notfound`, `price_stale` | the empty states of 14 |
| `price_closed` | floating, AH closed |
The new-player block (:1862-1870) drops its `QF.observed` stub (:1865) and adds `price_first` there. Lint acceptance as SF 16.3: 0 issues except kind-3 lines under panel>tabBar; no kind-2 "truncated" issue in any state, `price_long` and `price_wide` included (PriceUI shortens names itself before `SetText`, 4.5, so no font string truncates); no "addon wrote global".

---

## 20. Forever names used (Gethe/wow-ui-source, `forever` branch)
Nothing new. Already used and checked in earlier phases: `C_AuctionHouse.SendSearchQuery`, `MakeItemKey`, `GetNumItemSearchResults`, `GetItemSearchResultInfo`, `IsThrottledMessageSystemReady`, `SupportsCopperValues`; `C_Item.GetItemInfo`, `GetItemIconByID`, `GetItemSubClassInfo`, `GetItemInventorySlotInfo`; `EditBox` with `InputBoxTemplate` (`SetNumeric`, `SetMaxLetters`, `OnTextChanged(self, userInput)`, `OnTabPressed`, `OnEnterPressed`, `OnEscapePressed`, `OnEditFocusLost`); `Frame:SetFrameStrata`; `debugprofilestop`; `date`; `GetTime`; the atlases `coin-gold` / `coin-silver` / `coin-copper`, `auctionhouse-ui-sortarrow`; `ITEM_QUALITY_COLORS`; `GameTooltip`; the 2b font objects.

---

## 21. Decisions and deviations (each "Decision (default):" line above, in one place)
1. Decision (default): PriceUI.lua replaces MarketUI.lua; the tab key is "price", labelled "Price check"; `QF.showPrice` replaces `QF.showMarket`.
2. Decision (maintainer, 2026-12-01): no matching saved search -> `QF.defaultRule()`, the tooltip's and Explore's default rule (60% and 1g at install, following `/qf opt`), so there is one Good buy up to number everywhere for such an item (6.3).
3. Decision (default): several matching searches -> the first in saved order; a Snipe entry keeps its row's search and level window until the item or suffix is edited, and shows the row's own fair value and verdict until a price edit, an answer or a scan; a typed lookup uses `opt.sim` (6.1, 6.3).
4. Decision (default): the suffix comes from the Suffix menu (this item's listed suffixes first) or is typed after the name; none = "Any suffix", priced as Snipe's unknown-suffix rows, and Buy then arms on any suffix (5.4, 12.3).
5. Decision (default): "has suffixes" is read from this item's own keys (listings, answers, outcomes, scan sales), never from its type; an item without stays "No suffix" with the menu still openable (5.4).
6. Decision (default): no arrow keys in the suggestions; Enter takes the first (5.2).
7. Decision (default): the verdict changes on Enter, a pick or an entry, never per keystroke; with no price the ruler marks Good buy up to (5.5, 8).
8. Decision (default): names are saved by scans from the read they already make (`db.names`); no cache backfill (16.1).
9. Decision (default): scan times are saved per day (`db.scanAt`); older days read by date; "both tonight" becomes "all suffixes · N h apart" (9, 16.2).
10. Decision (default): 2 scan-day bars drawn (all suffixes), every day in the tooltip; the amount word from your suffix's p75 / p25 (under 1.3, under 2, else A lot), left out when there is no p25 / p75 (9, 17.1).
11. Decision (default): the trend line (Ideas' TREND) shows from 7 scan days, all suffixes, without Ideas' "3 or fewer listed" condition (9.3).
12. Decision (default): pace = your sales and scan-seen sales of this item + suffix in 14 days, snipes counted, over the days the item has history (10.1).
13. Decision (default): crowding = the other sellers' listings at the snapshot (all suffixes, the same number as the Listed block) vs the mean of the earlier scan days in `C.floodRatio`'s window (at most 13), 3 needed, `C.floodRatio`'s flood rule (10.2).
14. Decision (default): Check listings now goes through `QF.openDeal`; Buy arms only on your suffix, at or under the lower of the typed price and Good buy up to, or while it still passes the rule; never above Good buy up to (12.2, 12.3).
15. Decision (default): an answer holding one suffix leaves the other suffixes at their last-scan values, warns, and arms Buy only if that suffix is yours (11.5).
16. Decision (default): a Ledger entry opens with the price empty; pets open from the Ledger only (goods model, no Check listings now) and are not in the typed lookup (5.1, 6.1, 12.1).
17. Decision (default): 4 rows per column with "+N more" in a tooltip; a row click re-checks that suffix or item (sends nothing) (11.2, 11.3).
18. Decision (default): your history counts finished flips only (farmed sales left out); "Any suffix" sums every suffix of the base (11.4).
19. Decision (default): `db.scanDeals` is no longer written (the scan's deals judge goes) and stays on disk untouched; `QF.observed`, `QF.itemKeyOf`, `C.volatilityLabel` are deleted; `C.trendText` is reworded; `db.hours`, `db.flooded`, `db.keymap` keep being written (16.3).

Deviations from the board: the item name wraps to 2 lines in 290 px and the verdict column is 386 px (the board's single header line cannot hold a 31-character name and the rule line at 12-16 px); the verdict sentence is shorter ("Thin evidence: +2g 37s at fair value."; the board's "about ... if it sells at fair value" does not fit 386 px at 14 px, 4.5; "if it sells at fair value" moves to its tooltip); the big chip's label is 16 px, not 20, and Good buy up to is 14 px, so both fit beside a 2-line name (4.5); the rule line is shortened to "Plate rule: at most 70%, 1g profit, Some evidence"; H.meta reads "Req. 50", the board's "Requires level 50" (the shared "Req." of Snipe and Sell); the board's lookup-row hint "Enter checks it · sends nothing" is in L.box's tooltip, not on the row (the row has no room beside the price boxes); the fair value sources sit beside the value so the 76 px ruler fits the 110 px inset; the board's numbers (6g 99s, Some, 4g 89s) predate the one-model fair value: the same item now reads 5g 61s, Thin, 3g 92s (6.5); "Similar items" counts only your suffix (the user's suffix-first rule, SF 7.8); the history bars and the trend are all suffixes because history is kept per base item; the Listed block's column labels sit on their own row, and its rows are 20 px tall, to fit a long "Similar items of ..." heading.

---

## 22. Open risks
- **Open check 6 is not run.** If a generic item search returns only one suffix, Buy for the other suffixes never arms from Price check (11.5 degrades; the checklist's step 14 settles it). Sell's Check this item now already relies on the same answer.
- **Partial answers.** A big answer arrives as Blizzard's list loads it (`ITEM_SEARCH_RESULTS_ADDED`); until it is complete, "N listings, K suffixes" and the one-suffix test can undercount. Each ADDED repaints with the fuller list (11.5). Step 14 of the checklist also shows whether this happens.
- **Two Good buy numbers.** Only for an item a saved search returns: Price check uses that search's rule, the item tooltip (away from a Snipe row) the default rule; the checklist notes it (6.3).
- **Merges with phase 5** (3.3): TABS, REHOSTED, the TOC, README, Scan.lua `judge`, the one `C.searchFinds` (keep one copy), the two live hooks (both stay).
- **Saved names** start empty for existing users until their next scan; items whose base name is never cached during a scan stay out of the suggestions.
- **Widths**: the 4.5 budgets are estimates (6.6 px a character at 12 px); the lint pass at 100%, 115% and 130% with `price_long` and `price_wide` is the check, and PriceUI cuts names, never money.
- **Event order**: Price check relies on `S.onLive` and `QF.onTarget` both repainting; Sniper's `sameSfx` relies on Data.lua's item-search handler having learned the suffix name first (registered earlier, as Sell already relies on).

The in-game checklist is `docs/V2_PHASE4_TEST.md`.

---

## 23. Change log
- 2026-12-01, first draft.
- 2026-12-01, after the spec review (3 blockers, 11 shoulds, 20 nits; all taken, none rejected):
  - B1: the no-search fallback is ledger 233's 70% and 1g (6.3, 6.5, 7.2, 14, 21.2, 22); the tooltip keeps `QF.defaultRule()`; G5 and the mutation row rewritten.
  - B2: widths re-derived with the UI.lua:1306 estimate (new 4.5 budget table): shorter H.line / H.rule / P.status / SP / MV words; Good buy up to 14 px and the chip label 16 px; F.src anchored after the value row; MV.note shortened, bar label 84 px, track 136 px, range 112 px; LS column labels on their own row, rows 20 px, rightHead 354 px, "none listed" in the money columns; SG 460 wide; names cut by PriceUI so no font string truncates; `price_long` / `price_wide` lint clean.
  - B3: the Ideas TREND signal is MV.trend (9.3) from 7 scan days, with `C.trendText` reworded (kept, not deleted); G11b, `price_trend`.
  - S1: the price is always the boxes; edits drop the entry (6.1); G3b. S2: the 5 ms limit is the glue's `more` callback (5.2, 17.1); G2b. S3: crowding's now is the other sellers' count `P.f.all` (10.2, 17.1); G11. S4: no-word MV sentence (9). S5: "has suffixes" from the item's keys, L.sfx always openable (5.4); G2c. S6: a stale-and-no-names state and `db.lastScan == 0` for a fresh install (14); G10. S7: arming price never above Good buy up to (12.2); G9b. S8: `x.want or x.sfx` (6.1, 12.2); G9. S9: a Snipe entry reuses its row's `x.f` / `x.v` until an edit, answer or scan (6.1, 6.2); G3. S10: one `C.searchFinds` (phase 5's) under `QF.searchesFor`; the two live hooks kept with their jobs (3.3, 17.3). S11: G7b, the crowding equality case, dayBars n 1 asserting 0-136, G2's Enter-only legs, G3c in 18.2, G11's MV.note pinned with `db.scanAt`.
  - Nits: local `EVN` (8); `QF.onTarget` as a plain list (12.4); "No price: " stripped from F.src (8); coin spacing 6 px (4.2); right column "listed" label (4.2); deviations listed (21); vendor example marked illustrative with 12673 (7.2); splitName's longest case (17.1); first-tier-only (17.1); paceText capitalised (10.1); checklist steps 0 and 7; enabled tooltip quotes the arming price (12.1); "Any suffix" words for crowding and fairWhy (7.2, 8, 10.2); no `C_Item.GetItemInfo` for similar names (11.3); partial answers and ADDED (11.5, 18.3, 22); P.status tied to `opened == P.deal` and `P.refused` (12.2, 12.4); a data-read table (6.6); "at most 13 days" with `C.floodRatio`'s window (10.2); the "Any suffix" history rule and farmed flips (11.4); typed / Ledger facts without quality as `QF.market` (6.1).

- 2026-12-01, the maintainer's amendments once the specs were accepted: the no-search rule is `QF.defaultRule()` (6.3, 6.5, 14, 18.2 G5, 18.4, 21.2, 22); Scan.lua's deals judge stays for phase 5 (16.3); the suffix filter is phase 5's `onlySfx` (12.3).

---

## 24. As built (phase 4, before the merge with phase 5)
- Rule: the no-search fallback is `QF.defaultRule()` (the maintainer's amendment of ledger 233, 6.3); a pet or an item with no class takes it too.
- The suffix filter on a Price check entry is `o.onlySfx` (phase 5's name, 12.3), not `o.want`: the same meaning ("0" no suffix, a name, nil any), one path after the merge. Phase 5's `othersfx` status reads like `nolisting` in P.status.
- Scan.lua's deals judge, `db.scanDeals`, `db.flooded`, `QF.mineAt`, `Core.pushTop`, `Core.floodRatio` and `db.hours` stay: phase 5 removes them once nothing reads them (16.3 as amended). Phase 4 removes `QF.itemKeyOf`, `QF.observed` and `C.volatilityLabel`, which only Market read.
- `C.searchFinds` is built from `docs/V2_PHASE5_SPEC.md` 6.4 with its steps; an unknown item level passes the ilvl step, as `C.fits` passes unknown facts. The merge keeps one copy.
- A new item or suffix (a pick, a suggestion, a menu or row click, `QF.showPrice` of anything but the entry Price check sent) drops `P.deal`, so P.status and Buy it in Snipe > never describe another item's check.
- Widths the lint measured: the suffix menu is 320 px wide (260 cut "Any suffix" beside its meta); a day bar's range is 116 px (x 236-352: coin icons are wider than letters); the similar items' empty line is its own 3-line text (`LS.simNone`, 354 px), since "Nothing with ... listed within 3 levels at your last scan." needs two lines.
- The layout preview renders Size 100% only (`GetEffectiveScale` is 1 in its mock), so `price_lofty_115` and `price_lofty_130` are not drawn; the preview's Price check boards use the Sell focus world's real scan (`tests/fixtures/sell_nearby.lua`), whose items differ from the Plate fixture's Lofty. The 115% and 130% look is the checklist's step 18.
- The integration tests run on the hand-built Plate fixture (`tests/fixtures/plate_items.lua`): Lofty's snapshot keys are of Magic, of the Champion and of the Beast, and its history is 20782 and 20783, so G11's bars are 0-128 and 128-136. A test-only plate item listed without a suffix (99100) stands in for "a plate item with only 0 keys".
- Every Price check control's sends are tested in `glue_integration_test.lua` (it loads PriceUI.lua); `glue_sniper_ui_test.lua` loads only Sniper.lua and UI.lua, so its section 16 test covers Snipe's "Price check >" link.

## 25. As merged with phase 5 (0.3.0)
- **One "would a saved search return this listing" test:** `C.searchFinds` as `docs/V2_PHASE5_SPEC.md` 6.4 defines it, in Core.lua beside `C.searchWants`, tested by phase 5's `searchFinds_plate` (phase 4's copy and its test are gone; their "an unknown item level passes" case is in phase 5's test). Price check's `QF.searchesFor(it)` (Sniper.lua) loops over the saved searches with it; Explore calls it with its own cached query.
- **Phase 5's deletions stand:** Scan.lua's judge phase and its deal, flood and hour lists, `QF.hours`, `QF.observed`, `QF.mineAt`, `QF.ideas`, `Core.pushTop`, `Core.floodRatio`, the hour helpers (`Core.pruneDays` among them), `S.onOwned` and `S.statusOf`. Phase 4's `finish` trims `db.scanAt` to `keepDays` with its own one-line loop, since `Core.pruneDays` is gone. The defaults gain `names` and `scanAt` and lose `hours` and `dismissed`.
- **Sniper.lua `onItem`:** phase 5's one `o.onlySfx` path (by suffix name, with the `othersfx` status); Price check's entries set `onlySfx` too.
- **UI.lua:** `TABS` is Snipe, Explore, Price check, Sell, Ledger; every page is v2, so `REHOSTED` and its 16 px offset are gone (each page `SetAllPoints`); both build calls stay. **SellUI.lua** keeps `S.onLive` (Price check's repaint) and loses `S.onOwned`; Data.lua's `QF.onLive` (Explore's dirty marks) stays beside it.
- **QuickFlips.toc:** `PriceUI.lua` in `MarketUI.lua`'s place, `ExploreUI.lua` in `IdeasUI.lua`'s, `Ideas.lua` gone; `## Version: 0.3.0`. README.txt lists the tabs in that order.
- **Tests:** `glue_fresh_test.lua` opens Explore and Price check from a blank DB; `glue_sniper_ui_test.lua` checks the five tabs in order and that no text names Market or Ideas; `glue_data_scan_test.lua` is phase 5's with phase 4's `db.names` / `db.scanAt` test; `glue_integration_test.lua` keeps phase 4's Price check tests (the third tab, after Explore); `glue_explore_test.lua` gains `explore_to_price_check` (Snipe it, then Snipe's "Price check >": the idea's item, suffix and price, the same fair value, nothing sent); the layout preview drops the Market states and their fixture lists.

## 26. After the merge review (0.3.0)
- **The answer judges the armed listing again (12.2, 12.4).** Snipe arms on the data before the answer; when the answer lands (`S.onLive`), Price check judges the armed listing at its own price (`QF.fair` at that price, which leaves the listing out of its key, as Snipe judges a row) with the answer's data, and disarms it when it is over that Good buy up to (`row.min` becomes it, so P.status reads "over ..."). Not against the page's own Good buy up to: the page's fair value counts the listing, so a lone cheap listing drags it down to itself (one Defender at 1g with a 5g 61s scan fair: the page's fair 2g 37s, Good buy up to 99s), and nothing cheap could ever be bought. When the armed price is over the page's Good buy up to, the ready line says what it was judged on ("fair 4g 87s without it"). Checklist step 13 says so.
- **P.status** has rows for a stale arm, a dropped search, a commodity and a check the AH closed on (12.4); "Checked: no listing ..." needs Snipe's `nolisting` or `othersfx`.
- **A commodity** is refused at the click (`C_AuctionHouse.GetItemKeyInfo`'s `isCommodity`, as Explore's Snipe it): its answer comes as `COMMODITY_SEARCH_RESULTS_UPDATED`, so it would wait on "Checking..." for good. The button stays disabled until the item changes.
- **An entry's verdict** is reused only at the price it was judged at: `x.vAt or x.row.min` (an Explore gap's `row.min` is its k-th listing, its `v` the cheapest's, `docs/V2_PHASE5_SPEC.md` 25).
- **The goods row** "this item" carries the snapshot's time (`scan`), so its hover reads "at your last scan (HH:MM)".
- **The history line** shows with or without a scan (11.4: it reads the Ledger).
- **No scan yet** (14) is no snapshot and no history in this house, not `db.lastScan == 0` (Scan.lua sets that when a scan starts).
- **Nits:** the ruler title with no price is table money ("Good buy up to 3g 92s"); the one-suffix warning (11.5) counts a suffix known only from an earlier answer; Enter on an empty Item box clears the not-found line. Kept: the "+" after this suffix's seen sales when the item's 10-sale list is full (`Core.salesPush` drops the item's oldest sale of any suffix, so this suffix's count is then a lower bound); the tooltip off a Snipe row keeps `QF.defaultRule()` (6.3).
