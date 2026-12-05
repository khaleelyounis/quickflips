# QuickFlips 0.4.3 spec (ledger 296-307, 309, 316-317)

Price check for one item and suffix. Amends `docs/V2_PHASE4_SPEC.md` (the Price check page), `docs/V31_SPEC.md` 5.2 (the
`depth` fact), 6.1 (gate 9, `listed`) and 14.1 (gate words), and `docs/V042_SPEC.md` 1 (its first Limit). Everything
else stands. Line numbers are the 0.4.2 tree (689dc51).

Decisions (2026-12-04): build all nine changes of the Price check review; Fair value shows only in the hover on Resale,
and as the grey headline when the suffix has no data of its own; the `listed` gate counts only the judged key (G). The
plain price math when a check blocks (ledger 309, "add it") is 16, a follow-up on this build. Readable hovers on Price
check (ledger 316-317) are 17.

## 0. Scope and rules (306)
- **One suffix:** `P.one = P.gear and named(it.sfx)`, set in `model()` (PriceUI.lua:128-159). Changes 1-5, 7 and 9 apply
  only when `P.one`. Change 6 is the suffix menu (every state opens it), change 8 is Sell's answer handler, G is the one
  judge (Snipe, Explore, Price check, the tooltip).
- `model()` also keeps `P.gf = gf` (PriceUI.lua:157): the price-free judge's f (`QF.fairAtLow`), or `P.f` with a price.
- **Nothing is sent when the page opens or repaints.** Every new string is read at repaint from saved data or values
  already computed (`P.f`, `P.gf`, `P.goodX`, `QF.itemKeys`, `db.sales`, `c.outs`, the Ledger, `QF.sell.lows`). The one
  new control, "Pick another suffix", opens the local suffix menu and sends nothing.
- One click = at most one request: Check listings now is unchanged. No restricted `OnClick` changes (P13). No hooks, no
  new globals, no named frames: the new inset and font strings are unnamed children built once in `ui.buildPrice`; a
  refresh only sets text, colours, sizes, points and visibility ("refreshes create no frames" still passes).
- Core.lua stays pure (G and 9 add returns and change one condition only).
- Widths: 0.55 x px a character (6.6 at 12 px, 7.7 at 14, 11 at 20); names and long lines are cut with "..." via `cut()`,
  their whole text in the hover. A cut never ends inside a price: one that would ("(30g 00s..." or half a coin icon)
  backs up to the price's start ("(..."). Fit is checked at 100% (layout lint); 115% and 130% check placement inside
  760 x 620.
- `S` below is the suffix without "of " and "the " (`"of the Tiger"` -> `"Tiger"`, `"of Fire Protection"` -> `"Fire
  Protection"`): `local function bare(sfx) return (sfx:gsub("^of ", ""):gsub("^the ", "")) end`. Money: `m()` table form
  ("4g 43s"), `ex()` exact ("3g 35s 99c"). Dates: `date("%b %d", d * 86400 + 43200)`.

## 1. Resale headline (296)
Inset F (PriceUI.lua:1139-1157, `fairBlock` 366-396). With `P.one`:
- `F.lbl` reads "Resale" (else "Fair value"). `F.value` = `m(base)`, `base = P.goodX and P.goodX.base` (Core.judgeX,
  Core.lua:852-870: V when the newest sale is under the resale, else r). With a price typed `gf` is `P.f`, so `base` equals
  `P.v.x.base` (the header's "at resale X").
- `F.pips:set(EVN[P.goodX.rEv])`, `F.ev` = `P.goodX.rEv .. " evidence"` (gf.rEv, Data.lua:845: Solid only with a sale).
- `F.value` colour: `C.sec` (grey) when borrowed (case 5 below), else `C.white` (reset on every refresh, every state).
- `F.src` (12 sec, at the computed x as today, width `726 - x`, 2 lines) = the "from" words, the first case that holds:
  1. `x.V and x.r and x.V < x.r`: `"last " .. S .. " sale (" .. day .. ")"`, or with `x.newestSim`
     `"last " .. S .. " sale on a similar item (" .. day .. ")"`. `day` = `x.newestDay`: new 5th return `nd` of
     `Core.saleEvidence` (Core.lua:801-815), stored as `f.j.newestDay` in gearFair's f.j (Data.lua:852-856).
  2. `gf.rTerm == "sales"`: `"from " .. gf.rIn.ns .. " " .. S .. " sales"`.
  3. `gf.rTerm == "next"`: `"next " .. S .. " listed at " .. m(gf.rIn.next)`, plus `" (yours)"` when
     `gf.rIn.mine == gf.rIn.next`.
  4. `"fair"` with `gf.s2 >= 0.995`: `"estimate from this item " .. it.sfx`; with `0.005 <= gf.s2 < 0.995`:
     `"estimate: " .. pct(gf.s2) .. " this item " .. it.sfx .. ", the rest borrowed"`.
  5. `"fair"` with `(gf.s2 or 0) < 0.005`: `"estimate: borrowed, no " .. S .. " data on this item"`, value grey; when the
     key lists more copies than prices are known (`gf.key.n > #gf.key.prices`, a browse row's answer keeps the cheapest
     only), `"estimate: borrowed, the other copies' prices are not known"` (58 characters, as the longest above), grey.
- Real examples (a copy of the Dec 03 scan): Wild Leather Helmet of the Tiger "Resale 3g 35s ●●● Solid evidence from 3
  Tiger sales"; Glowstar Rod of Healing "Resale 18g 00s ... last Healing sale (Dec 03)" (r 29g 54s); Umbral Wand of Shadow
  Wrath "Resale 10g 17s ... next Shadow Wrath listed at 10g 18s"; Monk's Staff of Fire Protection "Resale 1g 92s" grey,
  "● Thin evidence", "estimate: borrowed, no Fire Protection data on this item".
- Longest: "last Shadow Resistance sale on a similar item (Dec 03)" (54 characters, 356 px) and "estimate: borrowed, no
  Shadow Resistance data on this item" (58, 383 px) fit the narrowest `F.src` (about 428 px with "999g 99s" and "Solid
  evidence"), on one line.
- No resale (`base` nil): `F.value` "No resale value", `F.src` = `cap(whyWords(P.gf))`, `F.none` as today (10,-40).
- Hidden with `P.one`: `F.ruler`; `F.none` unless there is no resale; the old "Mostly this item..." source text.
- Hover (`ui.tip` form `title, lines`, on `F.lbl` and `F.src`; replaces "Fair value: what this item usually sells
  for..." and `F.srcTip` with `P.one`): title `"Resale " .. m(base)`, then
  - `"The lowest of:"`, then one line per candidate, `" (used)"` after the one equal to `gf.rTerm`:
    - sales, when `gf.rIn.salesFrom == "item"` and `ns >= 3`: `ns .. " " .. S .. " sales, middle " .. ex(floor(sale))`;
      when `ns` is under 3 or the sales are similar items': `count(ns, "sale", "sales") .. (similar and " on similar
      items" or "") .. ", middle " .. ex(floor(sale)) .. ": too few to set Resale on its own (it takes 3 of this item +
      suffix)"` (the last sale below can still set it);
    - `"next " .. S .. " listed" .. (yours and " (yours)" or "") .. ", " .. ex(next) .. ", less 1s"`;
    - `"estimate " .. m(gf.rIn.fair)`.
  - With `x.V < x.r`: `"Then the last " .. S .. " sale" .. (sim and ", on a similar item," or "") .. " on " .. day ..
    ", " .. ex(x.newest) .. ", is lower: Resale is " .. m(x.V) .. "."`
  - No price: `"Fair value " .. m(P.f.v) .. " (" .. P.f.ev .. " evidence) counts every copy; this estimate leaves out the
    cheapest, the one you'd buy."` With a price: `"Fair value " .. m(P.f.v) .. " (" .. P.f.ev .. " evidence)."`
  - `"Estimate: " .. QF.fairSources(P.gf, true)` (Data.lua:1102-1144). Shares are gf's (Tiger 80/17/3), not P.f's.
- F's height: 44 with a resale, 86 with the borrowed line (5; 72 in 2 lines under the price math alone, 16), 58 with
  no resale (`F.none`). Any suffix, No suffix, goods and pets keep 110 and today's block.

## 2. The suffix on this item (297)
New inset FX (`ui.inset(p)`, built once), shown only with `P.one`; MV and SP (PriceUI.lua:1161-1211) are hidden with
`P.one` and their fill functions are skipped. FX sits `TOPLEFT (12, -(184 + hF))`, size `736 x (208 - hF)` (hF = F's
height): 228-392 (164 tall), 270-392 (122) borrowed, 242-392 (150) with no resale.
- `FX.title` (14 gold, 10,-6): `cap(it.sfx:gsub("^of ", "")) .. " on this item"` ("The Tiger on this item", "Healing on
  this item").
- 7 row slots at y `-26 - (i - 1) * 15`: a label (12 gold, x 10, width 80) and a value (`ui.line` 12 body, x 96, width
  630, cut with "..." via `cut(text, 630)`, the whole text in the slot's hover). Rows fill in order; the label shows on a
  row's first slot only; a slot whose bottom (`26 + i * 15`) passes the inset's height - 6 is hidden (the borrowed
  state shows 6 rows, 5 with the price math alone under it: 16 and 15's Limit).
- **Listed** (1 slot). `k = QF.itemKeys(it.id, P.c)[it.sfx]` (Data.lua:917-922; db.live's newer look wins, keysOf 456-459).
  - Others listed: `k.n .. " by others: " .. prices .. when`; prices = `k.prices` ascending, `m()` each, ", " joined, as
    many as fit with `" +" .. (k.n - shown) .. " more"` (k.n may exceed the 10 prices db.live keeps).
  - `when` = `" (" .. date("%H:%M", k.t) .. " scan)"` (`"%b %d %H:%M"` when not today) for `k.scan`, else
    `" (checked " .. (age < 60 and "just now" or ui.ago(age)) .. ")"`.
  - None by others: `"none by others" .. when` (the snapshot's time, or `": no scan in the last 3 days"` without one).
    A newer check that found none (8) also reads `"none by others (checked ...)"`.
  - Yours: `" · " .. n .. " of yours from " .. m(P.gf.rIn.mine)` with `n = P.gf.j.copies - (k and k.n or 0)` (the
    snapshot's own listings, keysOf mineN), when `P.gf.j` and n > 0.
  - Hover: every price `ex()`, then "Others' listings of this item + suffix only. Your own count toward too many
    copies."
  - Tiger: "2 by others: 4g 43s, 6g 25s (00:42 scan)".
- **Sold** (1 to 3 slots). Seen sales: `Core.salesList(db.sales[house][id], today)` with the suffix test of PriceUI.lua:496;
  yours: `c.outs[id]` with `out == "sold"` and this suffix (PriceUI.lua:490-492).
  - Slot 1: `n .. " seen in " .. count(D, "scan day", "scan days") .. ", " .. Core.paceText(n, D)`; n = 0:
    `"none seen in " .. count(D, ...)`; D = 0: `"none seen yet: sales show after two scans a few hours apart"`. Then, with
    yours y > 0: `" · " .. y .. " yours in 14 days, " .. Core.paceText(y, 14)`.
  - D = the house's sales days: distinct days `d > today - 14` over every item in `db.sales[house]` (`Core.salesBytes`
    fills a by-day table). Memoised per house and day; cleared in the page's `QF.onScanDone` handler. Never db.h's span.
  - Slot 2, when any: the counted sales, `k.outs` with `out` "seen" or "sold" on days `> today - 14`, grouped by day
    newest first, prices `ex()` high to low, equal prices on one day as `" ×" .. n`, yours tagged `" (yours)"`, each day
    `"(" .. day .. ")"` after its prices, days joined `" · "`. Tiger: "3g 36s 00c, 3g 35s 99c ×2 (Dec 03)".
  - Slot 3, when any: seen sales with `k.view and e.p < k.view.m / 2` (rule 157, Data.lua:474-482):
    `"Left out: " .. groups .. ", under half the middle listing (" .. ex(k.view.m) .. ")"`. Tiger: "Left out: 2g 48s 99c
    (Dec 03), under half the middle listing (5g 34s 21c)".
  - Hover: every sale with its day, then "QuickFlips sees a sale when a listing is gone between two of your scans a few
    hours apart, and books your own from the mail, so the real number is higher. Seen sales are paced over the days your
    scans saw sales (14 at most), yours over 14 days."
  - Tiger slot 1: "4 seen in 3 scan days, about 1 a day". Glowstar: "2 seen in 3 scan days, about 5 a week".
- **Competing** (2 slots).
  - Slot 1: `(k and k.n or 0) .. " " .. it.sfx .. " by others" .. (lo and (", cheapest " .. m(lo)) or "")`; none: `"none
    " .. it.sfx .. " by others"`; `lo = lowest(k.prices)`. Tiger: "2 of the Tiger by others, cheapest 4g 43s".
  - Slot 2: `P.f.all` and `Core.crowding(f.hist, snap day, P.f.all)` as SP.crowd today (PriceUI.lua:516-537):
    - `"<all> by others across all suffixes (usually about <usual>)"`;
    - no usual: `"<all> by others across all suffixes; usual needs 3 scan days"`;
    - crowding's flooded: `"<all> by others across all suffixes, about <ratio>x the usual <usual>: prices may drop"`
      (warn colour);
    - few: `"<all> by others across all suffixes, under half the usual <usual>"`;
    - no snapshot: `"No scan in the last 3 days."`
    - `<all>` 0 reads "none".
  - Tiger: "227 by others across all suffixes (usually about 120)".
  - Hover: SP.crowd's text (PriceUI.lua:1207), then "Flooded and supply growing in the header also count all suffixes,
    as a share of all listings, so they can disagree with this count." (15)
- **You** (1 slot): the history text of PriceUI.lua:669-690 without "Your history: " (one local `history()` feeds both
  LS.history and this row): "no finished flips of this item yet." or "3 finished flips of it, +12g 40s in total; last
  sold for 9g 99s 00c (Nov 27) · you hold 1." `LS.history` is hidden with `P.one`.
- Max rows: Listed 1 + Sold 3 + Competing 2 + You 1 = 7 (164 px holds 7). Borrowed: Sold has no counted sale (`gf.own`
  is nil), so at most 6 (122 px holds 6).
- `capped` and its "+" go (PriceUI.lua:488, 494, 501, 511) in every state: the 10-sale limit went in 0.4.0.

## 3. Other suffixes (298)
Inset LS (PriceUI.lua:1211-1281, `listedBlock` 599-694), left column, with `P.one`:
- `LS.leftHead` reads "Other suffixes". Hidden: the left column labels "listed" (214), "cheapest" (286), "% of fair" (322)
  (keep handles `LS.leftCols`) and `LS.sfxRows` (with their `Core.band` chips).
- New `LS.others` (12 body, 10,-40, width 334, 3 lines max): over `QF.itemKeys(it.id, P.c)` keys other than `it.sfx` with
  prices (No suffix and unnamed suffixes count as one each): N = sum of `k.n`, M = keys, lo = lowest price:
  `N .. " listed across " .. count(M, "other suffix", "other suffixes") .. ", from " .. m(lo) .. ". " .. share`; none:
  `"No other suffix listed at your last scan. " .. share`. `share` from `P.gf.s0`: nil or 0 "They are not in the
  estimate."; under 0.005 "They are under 1% of the estimate."; else `"They are " .. pct(s0) .. " of the estimate."`
  Tiger: "225 listed across 32 other suffixes, from 89s 99c. They are 3% of the estimate." Shown with columns (snapshot
  or answer), as the rows were.
- New `LS.pick` (`ui.btn(LS, "link", nil, 16, "Pick another suffix", ...)`, 10,-92): as `L.sfx`'s click
  (`SM:IsShown()` hides, else `openMenu()`). Tip: "Opens the suffix menu. Sends nothing." Shown with `P.one`.

## 4. Header (299)
`verdictLine` (PriceUI.lua:288-307) and `header` (309-353). With `P.one` and no price (a typed price stays as today):
- Chip: `"Good buy up to " .. m(P.good)` (as today) or `"No good buy"` (replaces "Nothing passes the rule"); its tip as
  today ("No price passes: <long>." with G's long words).
- `H.line` (14 px, 386 px = 50 characters):
  - passing: `"Passes every check at resale " .. m(base) .. "."`
  - `listed`: `"Blocked: " .. QF.gateWords("listed", x, rule, "long") .. "."`, e.g. "Blocked: too many copies listed: 5
    (at most 2)." (Glowstar). Longest "Blocked: too many copies listed: 999 (at most 19)." is 50 characters.
  - `flooded`, `growing`, `sliding`, `known` (fresh): `"Blocked: " .. word .. " (all suffixes)."` ("Blocked:
    flooded (all suffixes)." for the Tiger; "Blocked: supply growing (all suffixes).").
  - any other gate, and `known` with `x.fresh == false`: `"Blocked: " .. word .. "."` ("Blocked: too little suffix
    data." for Monk's Staff; "Blocked: no recent scan.").
  - no base: "No good buy: too little data." as today.
- `H.lineTip` with `P.one` and no price (no profit sentence):
  - passing: `"Good buy up to " .. m(P.good) .. ": the most you can pay and still meet the rule below."`
  - blocked: `cap(long(P.goodGate)) .. "."`, then `"\nAlso failing: " .. table.concat(longs, "; ") .. "."` over
    `Core.stealGate(P.goodX, true)` minus the first (none when the gate is `profit` or `vendor` from `Core.goodBuyAt`).
  - then the whole line when it was cut, as today.
- Any suffix, No suffix, goods and pets keep today's chip, line and tip.

## 5. Borrowed line (300)
New `F.borrow` (12 body, 10,-38, width 716, 3 lines; 2 lines, 2 x 700 px, under the price math alone, 16), shown when
`P.one and not it.price and P.gf.v and P.gf.own == nil and P.f.own ~= nil and P.f.key.n == 1` (the copy you'd buy is the
only one others list; with more listed than prices known it is not, and the headline says so, 1 case 5):
`"Judged as if you buy the only one listed" .. (P.gf.j.copies > 1 and " by others" or "") .. " (" .. m(P.f.rIn.next) ..
"). Nothing " .. it.sfx .. " is left to price it by, so the estimate is borrowed: " .. src .. "."` (" by others" when a
copy of yours is listed too; "the estimate", as Resale may be set by a similar item's sale or your copy), `src` =
`QF.fairSources(P.gf, true)` with its first letter lowered, or the short form when the whole text passes 3 x 700 px;
still over: `cut()`, whole text in its hover. Monk's Staff: "Judged as if you buy the only one listed (1g 66s). Nothing
of Fire Protection is left to price it by, so the estimate is borrowed: mostly similar items of Fire Protection (100%): 1
item, req. 39, middle 1g 92s 40c." (3 lines). With a price `P.gf` is `P.f`, so the condition cannot hold.

## 6. Suffix menu (301)
`openMenu` (PriceUI.lua:787-816) and SM (1101-1110), in every state:
- SM: `two = true`, `cols = { {} }`, rows 10, `h = 32`, width 360, `metaFont = { FONTS[12][2], "sec" }`, same anchor
  (below `L.sfx`): 326 tall, x 356-716, y 100-426. `fill`: `r.name` as today, `r.meta:SetText(e.meta or "")`,
  `r.tags:SetText("")`.
- Rows: "Any suffix" (meta "priced on its other suffixes"), "No suffix" when the item has no suffix as today, then every
  key of `QF.itemKeys(it.id)` (not "?..." names) with listings or counted sales: drop the `#k.prices > 0` filter
  (PriceUI.lua:792). Sold = `k.outs` with `out` "seen" or "sold" (the sales the value counts); middle =
  `Core.medianRaw` of their asks.
- Meta: `n .. " listed from " .. m(lo)` or `"none listed"`, then with sold s > 0: `" · " .. s .. " sold, middle " ..
  m(floor(mid))`. Tiger: "2 listed from 4g 43s · 3 sold, middle 3g 35s". Longest "24 listed from 999g 99s · 12 sold,
  middle 999g 99s" (50 characters, 330 px) fits 346 px.
- Sorted: most sold, then most listed, then name. Then "Other suffixes of <type>" and the never-seen names as today
  (`seen` now includes sold-only keys).

## 7. Similar items column (302)
With `P.one`: `LS.rightHead` keeps "Similar items of the Tiger · req. 37-43" and gains a hover: `"Similar items: other items
of this type within " .. P.c.simX .. " levels with this suffix, at your last scan; up to 4 show. They are " .. share ..
" of the estimate; the newest sale of this suffix on one of them sets Resale when it is lower."` (`share` from `P.gf.s1`,
as 3: "17%", "under 1%", "not in"). New `LS.share` (12 sec, 372,-40): `pct(P.gf.s1) .. " of the estimate"` ("17% of
the estimate"; under 0.005 "under 1% of the estimate"; nil or 0 "not in the estimate"). The "typical" label (PriceUI.lua:1236, handle `LS.typical`) reads "middle". The similar rows' tooltip says
`" · " .. Core.band(lo, base) .. "% of Resale"` (`base` as 1) in place of "of this item's fair value".

## 8. A one-suffix check stays (303)
SellUI.lua:1817-1846 (`ITEM_SEARCH_RESULTS_UPDATED`): move the `by` loop and its `QF.recordLive` calls (1834-1839) out of
`if QF.everyListing(itemKey)`, so every answer records its suffixes' others' prices in db.live (same shape, same caps
3000 keys / 145 KB, Data.lua:665-677). `S.liveItem` and the `S.auto` loop stay inside the block.
- Price check's Listed row then reads "(checked N min ago)" with the answer's prices until the next scan (Data.lua
  pruneLive). Listed none: a check that found none is not recorded (recordLive refuses empty lists), so the row reads
  `"none by others (checked ...)"` when `P.deal and not P.deal.sell` and `QF.sell.lows[P.deal.row.key]` has `n == 0`
  newer than the snapshot and than `k.t`, or when `answer()` (every listing) is newer and has none of `it.sfx`.
  Every pick clears `P.deal`: pick() (PriceUI.lua:1143: Enter in the Item box, a suggestion, a similar item's row),
  pickSfx() (1325: any row of the suffix menu) and showPrice() (1210: any entry but the one Check listings now sent). So
  an exact check's none lasts until the next pick, Enter on the same item and suffix and the same suffix's menu row
  included (a typed price keeps it); then the older db.live answer or the scan shows again.
  `answer()` is Sell's every-listing answer (`QF.sell.liveItem`, kept for the session) and does not read `P.deal`: a
  check that asked every listing (Any suffix, or one suffix whose id is not learned yet, `QF.searchKey`) and found none
  of `it.sfx` reads none on every pick until the next scan (`answer()` drops it), a reload or a newer answer.
- Also changes: an exact answer from Explore's Check now or a Snipe row check writes db.live too (`QF.fairChanged`;
  Explore marks that group dirty and judges it again), as a cleared-key (every-listing) answer of gear already does; so
  does No suffix's "0" key after an exact check. Sends nothing new.

## 9. Risky scope (304)
`Core.isTrap` (Core.lua:1082-1090) returns a third value `true` for the sell-through reason (db.h's `st`, all suffixes).
Price check's badge only (PriceUI.lua:316): with `P.one` and that third value, the tip ends `" (all suffixes)"`: "Risky:
only 14% of its listings sold, over 5 scans (all suffixes)". The flips reason is per name already: no scope.

## G. The listed gate counts this key only (305)
- Condition (Core.lua:893): `fail("listed", (x.copies or 0) >= B.depth or (x.copies or 0) > (x.copyCap or B.copies))`.
  `copies` = this key's snapshot listings, yours included (Data.lua:855); 20 copies of one key still fail; the cap is 2,
  or a "0" key's 7-day sales (`Core.copyCap`). `C.BAR.depth` keeps its name, commented "the most copies of one key".
- Removed: `depth` in keysOf (Data.lua:425, 435, 443, 483) and in both f.j (Data.lua:854, 891); V31_SPEC 5.2's `depth`
  row and S-depth are void.
- Same result as before for goods and pets (their copies were their depth) and for gear with no listed suffix; gear No
  suffix keys of a suffixed item now count the "0" key's copies only.
- Words (`QF.gateWords`, Data.lua:998-1051):
  | Place | 0.4.2 | 0.4.3 |
  |---|---|---|
  | word form (Explore row line 2 and near misses, Price check lines, the tooltip) | "too many listed" | "too many copies" |
  | long form (Snipe verdict line and closest, strips, tips, H.lineTip) | "too many listed: 27 of this item, 3 of this suffix" | "too many copies listed: 3 (at most 2)" |
  | long flooded / growing / sliding / known, `cls` set and not "none" | "flooded, 1.8x usual supply" | "flooded, 1.8x usual supply (all suffixes)" (each the same) |
  | Explore counts (ExploreUI.lua:535), Snipe counts (UI.lua:1249) | "with too many listed" | "with too many copies listed" |
  | Price check, typed price | "Not a deal: too many listed." | "Not a deal: too many copies." |
  | Price check, no price, not one suffix | "Resale 4g 00s: no good buy: too many listed." | "...: too many copies." |
  | Price check, no price, one suffix | "Resale 18g 00s: no good buy: too many listed." | "Blocked: too many copies listed: 5 (at most 2)." (4) |
  | tooltip Good buy up to | "none: too many listed" | "none: too many copies" |
  "at most" = `math.min(C.BAR.depth - 1, x.copyCap or C.BAR.copies)`. The word is as long as before (15) and the longest
  long form ("too many copies listed: 999 (at most 19)", 40) is under 0.4.2's (52). Word forms of flooded, growing and
  sliding are unchanged.
- Effect, measured on a read-only copy of the Dec 03 scan's saved file. Explore-style entries: one per item + suffix,
  its cheapest other-seller listing at the key's newest look (`QF.itemKeys`: a saved check's prices replace the scan's),
  kept with a value, not Thin and at or under it, judged at the default rule. Explore itself builds its entries from the
  scan's listings only; counted that way (8391 named entries) the steals of named suffixes go 5 -> 8, the same three new
  and none lost.
  | | 0.4.2 | 0.4.3 |
  |---|---|---|
  | stars, named suffixes (8447 entries) | 3 | 6 |
  | stars, gear without a suffix (1114) / goods (257) | 0 / 0 | 0 / 0 |
  | first gate of non-stars: listed / flooded / growing / sliding | 38 / 8 / 2 / 2 | 13 / 29 / 3 / 2 |
  | gear keys with a Good buy up to, no price (20303) | 67 | 216 |
  New stars, each blocked before by `listed` only (depth 39, 42, 36): Marble Circle of the Monkey (2g 00s, V 4g 89s,
  1 copy), Smashing Star of the Channeler (3g 84s, V 7g 50s, 2), Embossed Plate Bracers of the Physician (1g 40s, V 2g 71s,
  2). No star lost. `copies > copyCap` alone gives the same counts on this file. The other first gates are unchanged
  (vendor 3084, suffix 3271, unknown 72, evidence 778, price 2419, profit 141). The Tiger still fails flooded and growing.
- After the build, the same measure must print the 0.4.3 column.

## 10. Unchanged states (306)
Any suffix, No suffix, goods and pets (`P.one` false): F with Fair value, its sources and the ruler (110 tall), MV and
SP, LS with its rows, chips, "% of fair" and "typical", LS.history, the chip "Nothing passes the rule", verdictLine and
H.lineTip, all as 0.4.2. They differ only by G's words, the dropped "+" (2), the menu (6), and change 8 for an exact No
suffix check. Pets: no suffix button, no menu.

## 11. Tests
Run `tests/run.lua` and every `tests/glue_*_test.lua` from the clone root (588 pass at 0.4.2).
- `core_test.lua`
  - `stealGate_order`: `bad()` sets `copies = 30` (no depth); the listed fix is `x.copies = 1`.
  - `stealGate_bounds`: the depth lines become `g({ copies = 19, copyCap = 19 })` nil, `g({ copies = 20, copyCap = 25 })`
    "listed", `g({ depth = 999 })` nil ("every suffix's listings no longer count").
  - `copies_suffixless`: `copies = 20` with `copyCap("0", 30)` "listed"; 19 nil.
  - `saleEvidence_distinct`: the 3-list case's 5th return is 99; no sale: nil.
  - `isTrap boundaries`: 3rd return `true` for the sell-through reason, nil for the flips reason.
  - The fixtures at 429 and 2228 (GX) drop `depth`.
- `glue_explore_test.lua`
  - 2337: `long("listed", { copies = 3, copyCap = 2, cls = "good" })` "too many copies listed: 3 (at most 2)";
    `{ copies = 27, copyCap = 30, cls = "none" }` "too many copies listed: 27 (at most 19)"; `{ copies = 3 }` "(at most 2)".
  - 2327-2330: each of flooded, growing, sliding, known with `cls = "good"` ends " (all suffixes)"; with "none" and nil
    the 0.4.2 strings.
  - word: `gateWords("listed", {}, {}, "word")` "too many copies"; 1577, 1579, 2244 near misses with it; the left-out
    counts "with too many copies listed".
- `glue_sniper_ui_test.lua`: 280's W `listed = "too many copies"`; 1686 "Not a deal: too many copies (long)."; 2503, 2508
  "with too many copies listed"; new: an entry with `depth = 40, copies = 1` is a full star.
- `glue_data_scan_test.lua`: `keysOf_depth` renamed "keysOf: lo1, lo2 and copies", 2469 / 2517 / 2537 assert
  `j.depth == nil`; new `listed_this_key`: 25 listings over other suffixes and 2 of the judged suffix: no "listed" in
  `stealGate(v.x, true)`; 3 of it: "listed"; a "0" key of a suffixed item counts its own copies; new `newestDay`:
  `f.j.newestDay` is the newest seen sale's day.
- `glue_sell_test.lua`: new `exact_answer_recorded`: an exact named key's answer writes db.live for that suffix only
  (QF.onLive fires once); an every-listing answer as before; a none-found answer writes nothing and sets `lows[ks].n = 0`.
- `glue_integration_test.lua`
  - 776-797 Green Iron Leggings (goods): "Resale 4g 00s: no good buy: too many copies."; chip still "Nothing passes the
    rule".
  - 1859 moves/pace: the bars, note and trend run on Any suffix (unchanged page); the Defender's pace becomes FX Sold
    `"2 seen in " .. count(D, "scan day", "scan days") .. ", " .. paceText(2, D) .. " · 1 yours in 14 days, about 1
    every 14 days"` (D from the fixture's sales days), its crowding FX Competing slot 2,
    its history the You row; MV and SP hidden.
  - 1923 Listed rows: the left-column rows, chips and row click run on Any suffix; with the Defender: `LS.leftHead`
    "Other suffixes", rows hidden, `LS.others` text, `LS.pick` opens SM and sends nothing, "middle" label, `LS.share`.
  - 2116-2182: the ruler title on Any suffix; the history line on Any suffix; the Defender's You row.
  - 2200 `one_judge_price`: one suffix no price "Blocked: too many copies listed: 3 (at most 2)."; chip "No good buy";
    H.lineTip with no profit sentence; typed price "Not a deal: too many copies.". 2233/2253 tooltip "none: too many
    copies".
  - new `one_suffix_headline`: each "from" case (V < r with and without a similar item, sales, next, next yours, fair
    mixed, fair at 100%, borrowed grey), pips from rEv, the hover's "(used)" on the term only, "Fair value" only in the
    hover, F heights 44 / 86 / 58 and FX's matching point and height.
  - new `one_suffix_facts`: Listed (scan time, checked after an exact answer, none checked from `lows`, yours, +N more),
    Sold (D from db.sales days not db.h, yours over 14, a sale at exactly half the view kept, under it left out, ×2
    grouping), Competing both slots, You.
  - new `one_suffix_borrowed`: the line shows on a lone listing with no data; hidden with a price typed, with
    `P.f.own` nil, with `P.gf.v` nil.
  - new `menu_sold_rows`: two-line rows, a sold-only key listed, order most sold first, "none listed · ..." meta.
  - new `risky_scope`: the badge tip ends " (all suffixes)" with one suffix and the sell-through reason only.
  - `refreshes create no frames` and the audits pass unchanged; `sent()` unchanged across every new test.
  - After review: one_suffix_borrowed (3 listed with one price known: no line, case 5's other words; yours too: "by
    others"; "the estimate is borrowed"), one_suffix_facts (a Left out row cut before its price; LS.history's hover hidden
    with it; Competing after a none check; an older every-suffix answer; "+1 more"; yours of another suffix, an expiry,
    a seen sale at your price; a share of 0.005), one_suffix_headline (0.99), one_judge_price (known, and known with no
    recent scan), Listed rows (LS.others leaves out its own suffix; a similar row's "% of Resale"), menu_sold_rows (an
    expiry is not a sale).
  - new `price_math_alone` (16), on the Defender with V 5g 40s (a sale under the resale) and X = the passing page's Good
    buy up to: the line with X, the rule's min profit and the Blocked line's words for listed, flooded, growing, sliding,
    known, known with no recent scan, yours and 999 copies; `P.alone == X`; F 60 and FX "-244 148"; 999 copies in coin
    icons (111 characters): F 70, FX "-254 138"; y -38, and -66 under the borrowed line in 2 lines (F 88, FX "-272 120",
    5 rows with You; a whole text over 2 x 700 px cut, its hover the whole); `C.sec`, not `C.plus`; the hover; a typed
    price; the min profit is the rule's with the default rule's at 3 times it. Shown: a typed price over the limit on a
    `listed` page (`P.v.gate` price, `P.goodGate` listed). Hidden: a good buy (no hover either), Any suffix and No suffix
    each after a page that showed it, a bad suffix (`suffix` with X > 0), too little suffix data (`unknown`) and thin
    evidence (`evidence`), each with X > 0, `listed` with V too low (`P.alone` nil), `profit`, a typed price over the
    limit (Good buy up to stands).
    `sent()` unchanged over every repaint; Check listings now on a flooded page: one search, `row.min` 0, a Defender at X
    - 10s comes back and Buy is not armed, "Checked. Nothing at a price that passes your rule.".
  - "the same value as the Ledger's Fair now" (goods, `listed`): `P.alone` 27900 and no line.
  - After review: one_suffix_facts (a suffix whose id is not learned: Check listings now asks every listing, finds none
    of it, and none stays after picking another suffix and back).

## 12. Mutation gate
In a throwaway copy; each mutant must fail at least one test (named):
1. Restore `(x.depth or 0) >= B.depth or` in stealGate (stealGate_bounds `depth = 999`).
2. `copies >= B.depth` -> `copies > B.depth` (stealGate_bounds 20 / cap 25).
3. Drop the `copies >= B.depth` clause (copies_suffixless 20 / cap 30).
4. "at most" `math.min(...)` -> `x.copyCap` (explore 2337 "(at most 19)").
5. " (all suffixes)" on every long form (explore 2327-2330 with cls "none").
6. saleEvidence returns `nd - 1` (saleEvidence_distinct, newestDay).
7. `gearFair` drops `newestDay` (one_suffix_headline V < r date).
8. "from" words: term checked before V < r (one_suffix_headline Glowstar case).
9. Borrowed threshold `< 0.005` -> `<= 0.005` (one_suffix_headline with `s2 = 0.005`: "estimate: 1% this item ...").
10. Value grey in every state (one_suffix_headline colour).
11. Borrowed line without `P.f.own ~= nil` (one_suffix_borrowed).
12. Sold D from db.h's span (one_suffix_facts D).
13. Yours paced over D (one_suffix_facts).
14. Left out `<` -> `<=` (one_suffix_facts half exactly).
15. Menu sorted by listed first (menu_sold_rows).
16. Menu keeps `#k.prices > 0` (menu_sold_rows sold-only key).
17. SellUI loop back inside `everyListing` (exact_answer_recorded, one_suffix_facts checked).
18. isTrap third return nil (risky_scope).
19. isTrap third return on the flips reason (isTrap boundaries).
20. H.line listed uses `k.n` in place of `x.copies` (one_judge_price with yours).
21. `LS.share` from `P.f.s1` (one_suffix_facts with differing shares).
22. "(used)" on the sales line always (one_suffix_headline next case).
23. `QF.goodBuy`'s 4th return on `x.r` in place of `x.V` (price_math_alone: X on V 5g 40s, not the resale).
24. The market test dropped: any `P.goodGate` shows the line (price_math_alone: a bad suffix).
25. `> GATE_AT.profit` -> `> GATE_AT.known` (price_math_alone: known, known with no recent scan).
26. The line's reason in the long form for every gate (price_math_alone: "flooded, 2.0x usual supply (all suffixes)").
27. `blockedWords` without the `x.fresh == false` exception (price_math_alone and one_judge_price: "no recent scan").
28. Min profit from `QF.defaultRule()` in place of `P.rule` (price_math_alone with the default at 3 times the rule's).
29. F.math built in `"plus"` (price_math_alone colour).
30. `armPrice()` on `P.good or P.alone` (price_math_alone: Check listings now arms the Defender under X).
31. F not grown with the line (price_math_alone F 60).
32. Two lines grow F by 16 (price_math_alone coin icons: F 70).
33. The line's y fixed at -38 (price_math_alone under the borrowed line: -80).
34. `fairBlock` keeps F.math shown (no `F.math:Hide()`) (price_math_alone: Any suffix after a page that showed it).
35. `F.mathHover` shown in every one-suffix state (price_math_alone: a good buy has no hover).
36. `P.alone or 0` (no X needed) (price_math_alone: listed with V too low).
37. `> GATE_AT.profit` -> `> GATE_AT.unknown` (price_math_alone: thin evidence).
38. `> GATE_AT.profit` -> `> GATE_AT.suffix` (price_math_alone: too little suffix data).
39. The line hidden when `P.v.gate == "price"` (price_math_alone: a typed price over the limit on a `listed` page).
40. The borrowed line's 2100 px kept under the line (price_math_alone: a long text cut to 2 x 700 px).
41. `F.borrow` kept at 3 lines under the line (price_math_alone: 2 lines).
42. F 86 for the borrowed line under the line (price_math_alone: -66, F 88).
43. The hover's "rule below" (price_math_alone hover).
44. `answer()`'s none only with `P.deal` (one_suffix_facts: an every-listing none outlasts a pick).
A mutant no test can see (for example dropping `not it.price` from the borrowed condition: with a price `P.gf` is `P.f`)
is listed as equivalent, not counted. Equivalent for 16: `> GATE_AT.profit` -> `>=` (`profit` as P.goodGate means
Core.goodBuy found no price, so `P.alone` is nil too); `GATE_AT.price` in place of `GATE_AT.profit` (judgeX has no price,
so `price` is never P.goodGate); adding `not P.good` (a gate means no Good buy up to).

## 13. Layout lint
`tests/layout_preview.lua <outDir>`: every font string fits its width at 100% or is cut with its text in a hover; at 115%
and 130% everything stays inside 760 x 620 and nothing overlaps.
- Re-rendered with the new layout (the Revenant Chestplate of the Defender is one suffix): price_lofty, price_noprice,
  price_good_resale, price_gate, price_noprice_gate, price_gate_longest, price_checked, price_one_suffix, price_nofair
  (58-tall F, "No resale value"), price_long, price_wide, price_history (Risky " (all suffixes)" when its reason is
  sell-through; the You row cut with its hover), price_stale, price_closed. Their GOOD and `with()` facts drop `depth`.
- Unchanged pages: price_suffixes (Any suffix), price_goods; price_trend moves to Any suffix (the trend line).
- New: price_one_borrowed (86-tall F, 3-line limit of F.borrow, FX 122 with 6 rows), price_one_sold (7 FX rows, a cut
  Sold slot 2), price_one_checked (exact answer: "checked just now"), price_one_checked_none, price_one_long (the longest
  suffix name in the fixture in F.src, FX.title and LS.others; "Blocked: too many copies listed: 999 (at most 19)."),
  price_menu (two-line rows, the longest meta).
- Price math alone (16): price_gate (a typed price), price_noprice_gate (sliding) and price_one_long (999 copies) now
  show the line. New: price_one_math (999 copies and a resale of 142g: "Price math alone: up to about 99g 39s for 1g 00s
  profit (blocked: too many copies listed: 999 (at most 19))." on 2 lines, F 70), price_one_math_borrowed (the borrowed
  page with 3 copies: the borrowed line in 2 lines, the line at -66, F 88, FX 120 with 5 of its 6 rows). Each at 100%,
  115% and 130%.
- Snipe and Explore: snipe_gate_long with `copies = 999` ("too many copies listed: 999 (at most 2)"); explore_left_v31
  and explore_steals_none_left with "too many copies" and "with too many copies listed".

## 14. Docs (307)
- README.md 55 and 125: "too many copies listed (20 or more of this item + suffix, or more than 2; an item with no
  suffix may have as many as its sales in 7 days, up to 19)"; flooded, supply growing and prices sliding "measured over
  all suffixes". README.md 63: the one-suffix page (Resale and what set it, the suffix's facts, other suffixes in one
  line, Blocked with its scope, the borrowed line) and the menu's sold counts.
- QuickFlips/README.txt: the Price check line.
- CHANGELOG.md "0.4.3": Price check for one suffix; the menu; a one-suffix check stays; too many copies counts this item
  + suffix only (more good buys: 3 to 6 stars on the measured scan); Risky's scope.
- docs/V043_TEST.md: the in-game checklist (a sold suffix, a borrowed suffix, Check listings now on one suffix, the menu,
  Explore's left-out words, a goods item unchanged). The TOC version moves at release (308), not in the build.
- Price math alone (16): README.md's Price check section (one sentence on the one-suffix page), CHANGELOG.md 0.4.3 (one
  bullet), docs/V043_TEST.md (one numbered check); QuickFlips/README.txt only if its Price check line needs it.

## 15. Limits
- Limit: flooded, supply growing, prices sliding and supply history are measured over all suffixes: no per-suffix
  history is saved (a per-suffix daily low would cost about 197 KB a day).
- Limit: Competing's "usually about" (Core.crowding, listing counts) and the flooded gate (Core.supply, share of all
  listings) are two measures and can disagree (the Tiger: 227 against 120 is under crowding's 2x; the gate's 1.8x fails).
- Limit: seen sales are paced over the house's sales days, not the item's own days on sale.
- Limit: a check that found none is not saved. An exact check's "none by others (checked ...)" lasts until the next pick
  of any item or suffix, Enter on the same item and suffix included (8); then, and after a reload, the older check's or
  the scan's prices show until the next scan. A check that asked every listing (Any suffix, or a suffix id not learned
  yet) and found none of it keeps none on every pick until the next scan or a reload (8). A check with prices is kept in db.live until the next scan.
- Limit: an answer is read as its rows load (ITEM_SEARCH_RESULTS_ADDED re-runs it): until the last batch it undercounts.
- Limit: a suffix whose only sales were left out (rule 157) and that is not listed shows in the menu's "Other suffixes"
  list, or not at all.
- Limit: `C.BAR.depth` keeps its name; it now bars 20 copies of one key.
- Limit: under the price math alone (16) the borrowed line keeps to 2 lines (its short form, else cut, the whole text in
  its hover), F 88 or 98 and FX 120 or 110: 5 rows. A 6th row (Sold's sales or Left out) hides the You row until the
  block clears: 19 of the 379 borrowed pages with the line on the Dec 03 copy (all 379 lost it before).
- Limit: the price math alone has no vendor bar (Good buy up to's own last check, not a market gate): an X at or under
  1.25 x the vendor price still shows.

## 16. Price math alone (309)
User 2026-12-04, "add it": when a market check blocks a named suffix, the page still shows what the rule's price math
alone would pay. Amends 1 (F's heights; FX follows) and 4 (the Blocked words, now one local shared by both).
- **X.** `QF.goodBuy` (Data.lua:925) gains a 4th return, `x.V and Core.goodBuy(x.V, rule, o)` (Core.lua:780-784): Good
  buy up to on V with no gate and no vendor bar. `model()` (PriceUI.lua:158) keeps it as `P.alone` beside `P.good`,
  `P.goodGate` and `P.goodX`, from the same `gf` (`QF.fairAtLow` with no price, `P.f` with one). Nothing new is sent.
- **Shows** when all hold:
  - `P.one` (the line is part of `resaleBlock`, which only `P.one` reaches);
  - `P.goodGate` is a market gate, one after `profit` in `Core.GATES`: `known` (both forms), `listed`, `flooded`,
    `growing`, `sliding`, `yours` (so `P.good` is nil);
  - `P.alone` (Core.goodBuy returns a price only when it is over 0).
  - With or without a typed price: both read the page's own `P.goodGate` and `P.alone`. With a price the header keeps
    "Not a deal: ..." and the chip its % of resale; the line still says what the math alone allows.
- **Never shows:** Any suffix, No suffix, goods and pets (`P.one` false); a good buy; `reading`, `vendor`, `suffix`,
  `unknown`, `evidence` (before the market's, or Good buy up to's vendor bar); `profit` (Core.goodBuy found no price, so
  `P.alone` is nil too); a market gate with `P.alone` nil (V too low for the rule's profit). `price` is never
  `P.goodGate` (the judge runs with no price), so a typed price over the limit keeps its Good buy up to and no line.
- **Text** (`F.math`): `"Price math alone: up to about " .. m(P.alone) .. " for " .. m(P.rule.minProfit or 0) .. "
  profit (blocked: " .. blockedWords(P.goodGate, P.goodX, P.rule) .. ")."` `P.rule` is the rule H.rule names (the row's
  search, the first matching search, else the default rule). `blockedWords` is the Blocked line's reason (4): `listed`
  the long form ("too many copies listed: 5 (at most 2)"); `flooded`, `growing`, `sliding`, and `known` unless
  `x.fresh == false`: the word form and `" (all suffixes)"`; any other the word form ("no recent scan", "yours did not
  sell"). The Blocked line is `"Blocked: " .. blockedWords(...) .. "."`, as before.
  - Real examples (the Dec 03 copy, Default rule: at most 70%, 1g profit): Wild Leather Helmet of the Tiger "Price math
    alone: up to about 2g 12s for 1g 00s profit (blocked: flooded (all suffixes))." (Resale 3g 35s); Glowstar Rod of
    Healing "Price math alone: up to about 12g 59s for 1g 00s profit (blocked: too many copies listed: 5 (at most 2))."
    (2 lines); Umbral Wand of Shadow Wrath "... up to about 7g 11s for 1g 00s profit (blocked: too many copies listed: 4
    (at most 2))."; Monk's Staff of Fire Protection: none (gate `unknown`, "Blocked: too little suffix data."; V is nil, so
    there is no price math either).
- **Place.** `F.math` = `wrap(fs(F, 12, "sec", 10, -38, 716), 2)` and its hover frame `F.mathHover`, built once in
  ui.buildPrice; the hover frame is shown and hidden with it (as F.borrowHover). `fairBlock` hides both on every
  refresh; `resaleBlock` shows them. `F.math` sits at `(10, 6 - hF)`, hF being F's height before it: -38 under the
  headline, -66 under the borrowed line (5), which then keeps to 2 lines (2 x 700 px, `SetMaxLines(2)`, F 72 before
  it). F then grows by 16 (one line) or 26 (two: `fits(text, 716)` false): 44 -> 60 or 70, 72 -> 88 or 98. FX follows
  (`208 - hF` tall at `184 + hF`): 148 or 138, both still 7 rows (the 7th ends at 131, room 142 or 132); under the
  borrowed line 120 or 110, 5 rows (the 5th ends at 101, room 114 or 104). No resale: never (the `evidence` gate fails
  first).
- **Width.** 716 px, 2 lines at most (1432 px, 217 characters), never cut. Longest: X "99g 99s", min profit "99g 99s" and
  "too many copies listed: 999 (at most 19)": 113 characters with coin icons, 746 px, 2 lines. Fit is the layout lint's
  at 100%; 115% and 130% placement inside 760 x 620 (13).
- **Colour.** `C.sec` (grey, as F.src and H.rule), set once at build; never the good buy green `C.plus`.
- **Hover.** `"Good buy up to with the market checks left out: the most you can pay at resale " .. m(x.base) .. " and
  still meet the rule above. Check listings now does not get Buy ready at it."` (H.rule is in the header, above F.)
- **Buy.** It never arms Buy: `armPrice()` (PriceUI.lua:162) reads `P.good` only, so Check listings now on a blocked page
  sends `row.min = 0` and no verdict, and Sniper's onItem (Sniper.lua:527) arms only a copy whose own verdict is a star,
  which the market gate stops. The status reads "Checked. Nothing at a price that passes your rule."; Check listings
  now's tip stays "No price passes your rule, so Buy will not be ready.". One click is still one search.
- Tests (11), mutants 23-36 (12), lint states (13), docs (14), Limits (15).

## 17. Readable hovers (316, 317)
User 2026-12-04 (the Resale hover on a one-suffix page): "this form of compacted text is so hard to decipher, can't we
clean these tooltips up and make it more readble?" Every Price check hover in every state gets a label-and-value layout.
Tooltips outside Price check (Explore, Snipe, Sell, Ledger, the item tooltip) look exactly as today. Inventory of today's
hovers with real text: `.workflow/scratch/qf-043tips/inventory.md` (33 hovers; E 2, O 22, A 23, N 24, G 22, Pt 21; no
hover is added or removed). Hovers read saved data only: nothing is sent when one shows.

### 17.1 The rules (316)
- The title is the thing, its value on the right (`T Resale | 3g 35s`). A thing with no value (an action, a reason) is
  the title alone.
- One fact per line, label left, value right (`AddDoubleLine`). No facts joined with " · ", no sentence carrying two
  numbers. Short gold headers over a list. The row that sets a value is green with "  used" after its value.
- Lists say their order: Resale's candidates low to high, listings cheapest first, sales newest first, bars oldest first.
- Money is `m()` = `QF.money(c, "table")`, the page's own: no copper from 1g ("4g 49s"), silver and copper under 1g
  ("44s 12c"), whole gold from 100g ("389g"). Dates `dayOf()` / `date("%b %d")` ("Dec 04"); `ex()` leaves every hover.
- Explanations last, grey, wrapped, at most 2 short sentences, after one blank line when the hover has a gold header.
  The item rows' click hint (`itemRow.hint`) stays the very last line.
- Nothing a hover says today is lost unless another line of the same hover, or the page right under the mouse, says it;
  each hover below lists what goes and why.

### 17.2 The tip helper (UI.lua:139-154)
`tip(f, fn)` keeps its signature; fn still returns `nil`, `title` or `title, lines`. New: a title may be a table and a
line may be a table.
- Title: a string as today (`SetText(title, 1, 1, 1, 1, true)` alone, `SetText(title, 1, 0.82, 0, 1, true)` with
  lines). A table `{ l =, r =, rc = }`: `GameTooltip:AddDoubleLine(l, r, 1, 0.82, 0, rgb(C[rc] or rc or C.white))`
  as the first line (SetOwner has just cleared the tooltip, so it is line 1 in the header font, as SetText's).
- Lines, in order: anything not a table: `AddLine(l, 1, 1, 1, true)` as today. `{ l =, r =, lc =, rc = }`:
  `AddDoubleLine(l, r, rgb(lc), rgb(rc))`, each `C[x] or x`, default `C.white` (the item tooltip's own white pairs,
  Data.lua:1272). `{ h = }`: `AddLine(h, 1, 0.82, 0)` (gold, not wrapped). `{ note = }`: `AddLine(note, rgb(C.sec),
  true)` (c2bcb2, the hint's grey). `{ gap = true }`: `AddLine(" ")`. Then `itemRow.hint(self)`, `Show()`, as today.
- Backward compatible: every caller today (UI.lua 52 lines with `tip(`, SellUI 16 and its `tipped()`, PriceUI 11 and its
  16 `hover()`, ExploreUI 10, LedgerUI 6) returns nil, a string, or a string and a list of strings (ExploreUI:1317's card,
  UI.lua:1059's crowd badge, barsTip); none returns a table title or a table line, so their calls are byte for byte as
  0.4.2. Shared widgets keep their tips: `ui.badge` (UI.lua:306) and `ui.vchip` (UI.lua:349-351) are also Explore's,
  Snipe's and the Ledger's, so Price check sets its own `ui.tip` on its badge and chips after building them (a second
  `SetScript("OnEnter")` replaces the first); `ui.ruler` is Price check's only and changes in place.
- No new globals, no named frames, no hooks; GameTooltip as today.

### 17.3 Width
GameTooltip is UIParent's: the panel's Size (`panel:SetScale`, UI.lua:2621) does not scale it, so one budget holds at
100%, 115% and 130%: no line over about 330 px. Estimate: PriceUI's `chars()` (a coin icon counts 2) at 6.6 px a
character (12 px lines) and 7.7 (the 14 px title). A double line: `chars(l) + chars(r) <= 46` (304 px plus the gap of
about 20); a title pair `<= 40` (308 px). Strings (W) and notes wrap. Measured over all 24,943 one-suffix pages of the
Dec 03 copy with the labels below: widest double line 46 ("Last sale, similar item, Dec 03" | "12s 00c  used"), widest
title 20, most Resale lines 15 (`.workflow/scratch/qf-043tips/out3/proto.txt`). Cut rule: only names are cut, with
PriceUI's `cut()` and "...": a saved search's name, a suffix or item name inside a label. Money, counts, percents and
dates never are. The lint checks it (17.7).

### 17.4 State
The fields keep their names and hold a `{ title, lines }` pair (or nil), built fresh on every refresh, never appended:
`P.resaleTip`, `H.lineTip`, `H.chipTip` (was `H.chip.tipText`), `H.riskyTip`, `H.nameTip` (a string, as today),
`F.srcTip`, `F.borrowTip`, `F.mathTip`, FX slots' `s.title, s.lines`, `LS.historyTip`. Each block that sets one sets it
in every branch (nil when the hover has nothing), as today.

### 17.5 Every hover
Notation: `T l | r` title pair; `T text` title string; `D l | r` double line (white both sides unless given); `H` gold
header; `W` white wrapped string; `N` grey note; `G` gap. "used" = `C.plus` both sides, right `m(v) .. "  used"`; "grey"
= `C.sec` both sides; "warn" = `C.warn` on the right. Line numbers are this tree's (065fb73).

**Resale (one suffix: F.lbl and F.src, PriceUI.lua:1493-1504; `resaleTip`, 442-462).** x = `P.goodX`, t = `P.gf.rIn`.
```
T  Resale | m(x.base)                  right grey when fromWords() says borrowed (the page value's grey), else white
H  Lowest of these
D  <candidate> | m(value)              each eligible candidate, low to high; the one that sets Resale: used, at the
                                       value Resale took (floorSilver: the title's value, also under 1g)
D  <sales not used> | m(floor(t.sale)) grey, after the candidates, when t.ns and not eligible (not when it is the one
                                       sale here and the used row is that sale: "Last sale here" at its price)
D  Fair value | m(P.f.v)               when P.f.v
D  Evidence | P.f.ev
H  Estimate built from
   fairRows(P.gf)
G
N  Resale is the lowest of these, rounded down to the silver.[ Fair value counts every copy; the estimate leaves out the
   cheapest, the one you'd buy.]       second sentence when no price is typed and P.f.rIn.next (as today)
```
- Candidates: `Estimate | m(t.fair)` always. `Sales here, middle (n) | m(floor(t.sale))` when `t.salesFrom == "item"`
  and `t.ns >= 3`. `Next listing, less 1s` (`Next listing (yours), less 1s` when `t.mine == t.next`) `| m(t.next - 100)`
  when t.next. When `x.V < x.r`: `Last sale here, Dec 03` (`Last sale, similar item, Dec 03` when x.newestSim)
  `| m(x.newest)`, day `dayOf(x.newestDay)`.
- Used: the Last sale when `x.V < x.r`, else `gf.rTerm`'s. Order: value low to high; on a tie the used one first, then
  Last sale, Estimate, Sales, Next. The used row is always first (Core.resale takes the lowest, ties to the earlier).
- Not used: `t.salesFrom == "similar"`: `Similar sale (1, not here)` / `Similar sales, middle (n, not here)`
  (the reason, in the hover's own word: "here" is this item + suffix, and only its own sales can be a candidate; "not
  this item" would pass 46 with coin icons, 49 on 10,286 Dec 03 hovers); this item under 3: `Sale here (1, needs 3)` / `Sales
  here, middle (2, needs 3)`. Review (2026-12-04): `Sale here (1, needs 3)` is left out when the used row is `Last sale
  here` at the same price (the same sale twice).
- No resale (`x.base` nil): no hover (P.resaleTip nil), as today.
- "here" is this item + suffix, as fairSources' "You sold 1 here".
- Examples (Dec 03 copy). Wild Leather Helmet of the Tiger: `T Resale | 3g 35s`; `Sales here, middle (3) | 3g 35s  used`;
  `Estimate | 3g 90s`; `Next listing, less 1s | 6g 24s`; `Fair value | 4g 00s`; `Evidence | Solid`; built from `This item
  | 80%`, `Similar items (5, req. 37-43) | 17%`, `Other suffixes | 3%`, `Others sold 3 here, lowest | 3g 35s`; the note
  with both sentences. Stout Battlehammer of Shadow Protection: `T Resale | 12s 00c`; `Last sale, similar item, Dec 03 |
  12s 00c  used`; `Estimate | 28s 00c`; `Next listing, less 1s | 38s 38c`; grey `Sale here (1, needs 3) | 19s 68c`.
  Templar Pauldrons of the Defender: `Next listing (yours), less 1s | 3g 33s  used` ... `Kept under your unsold post |
  3g 35s`. Sage's Sash of Magic: grey `Similar sales, middle (2, not here) | 1g 31s`. Monk's Staff of Fire Protection
  (borrowed): right `1g 92s` grey; `Estimate | 1g 92s  used`; built from `Similar items (1, req. 39) | 100%`, `Similar
  items' middle | 1g 92s`.
- The user's page (Dec 04, live data): `T Resale | 3g 04s`; `H Lowest of these`; `Last sale, similar item, Dec 04 |
  3g 04s  used`; `Estimate | 3g 59s`; grey `Sale here (1, needs 3) | 4g 49s`; `Fair value | 3g 59s`; `Evidence | Some`;
  `H Estimate built from`; `Similar items (9, req. 45-57) | 81%`; `Other suffixes | 10%`; `This item | 9%`; `Similar
  items' middle | 3g 50s`; `You sold 1 here | 4g 49s`; G; `N Resale is the lowest of these, rounded down to the silver.`
- Dropped: "The lowest of:" (the header); the next listing's own price and "less 1s" as words (its value less 1s is the
  row; the listing's price is Listed's hover); "too few to set Resale on its own (it takes 3 of this item + suffix)"
  ("needs 3", "not used"); "Then the last ... is lower: Resale is X" (the green row and the title); "(Solid evidence)" in a
  sentence (Evidence row); "Mostly" (the main layer is the top row); the main layer's listed fact (FX Listed says it);
  the expiry's verb, "expired" or "were cancelled" ("unsold post" covers both); copper.

**fairRows(f)** (new, PriceUI; also the Fair value and borrowed hovers). Gear with `f.layer`:
- Layers, largest share first (a tie: `f.layer` first, then item, similar, other); `f.layer` always, the others when
  their share rounds to 1% or more: `This item | pct(f.s2)`; `Similar items (nsim[, simRange]) | pct(f.s1)`;
  `Other suffixes | pct(f.s0)`.
- Then: `f.layer == "similar"` and f.mid: `Similar items' middle | m(f.mid)`. `f.layer == "other"`: `Scaled to |
  <bare name>` ("unknown suffix" for "?", "no suffix" for "0"), and when `pctText(f.factor) ~= "100%"`: `<Bare name>
  lists at | 85% of others` (No suffix: `No suffix lists at`). The type word (`f.ty`, "sword") is dropped for width.
- Then the key's outcomes from `QF.keyFacts(f)` (new in Data.lua: the counts and lows `keyParts` words today; keyParts
  builds its words from it, so fairSources' text is unchanged): `You sold 1 here | m(lo)` / `You sold n here, lowest |
  m(lo)`; `Others sold 1 here` / `Others sold n here, lowest | m(lv)`; `Kept under your unsold post` / `Kept under your
  n unsold posts | m(lowest expiry)`.
- Gear with no `f.layer`: `W cap(whyWords(f))`. Not gear: `Similar items[ (range)] | nm` (f.wm > 0); `Listed at your
  last scan | no` (f.wo > 0); `Sales seen | ns` (f.ws > 0); `Prices | vary a lot` (f.vary).

**Fair value (A, N, G, Pt: F.lbl 1495 and F.src 1504, the same hover).** With f.v: `T Fair value | m(f.v)`;
`D Evidence | f.ev`; `H Built from`; fairRows(P.f); G; `N What this item usually sells for, from your scans, your own
sales and what is listed now; your suffix first.` No f.v: F.lbl `T Fair value | none` (grey right) and the note; F.src
no hover (as today). Examples: Destiny `T Fair value | 389g`, `Evidence | Some`, `This item | 100%`, `Others sold 1
here | 380g`; Wild Leather Helmet, Any suffix `Other suffixes | 100%`, `Scaled to | unknown suffix`; Pattern: Fine
Leather Boots `Listed at your last scan | 24`, `Sales seen | 3`. Dropped: the F.src text's sentence form (rows), "1
listed from 399g at your last scan, 10 min ago" (the Listed column's row for this key says it).

**Header chip (bigChip 1318; set in header() 364-377).** Typed price with a band: `T <band> | <pct>% of resale` ("High |
132% of resale"). Good buy: `T Good buy up to | m(P.good)`; `N The most you can pay and still meet the rule below.` A
gate: `T <chip text>` ("No good buy" / "Nothing passes the rule"); `W cap(QF.gateWords(g, x, rule, "long"))` ("Flooded,
1.8x usual supply (all suffixes)"). No gate: `T <chip text>`; `N No price meets the rule below at this resale.` No f.v:
`T No price`; `W cap(whyWords(f))`. Dropped: "No price passes:" (the chip's text is the title).

**Verdict / Blocked line (H.line 1479; H.lineTip 387-404).** One suffix, no price: good: as the chip's good buy. A gate:
`T Blocked | <n> check(s)` (1 + the other failing gates); `W cap(long of the gate the line names)`; when others fail: `H
Also failing`, then `W cap(long)` each in `Core.stealGate(x, true)` order. Every other state: `T Profit | ui.signed(v.profit)`
(no price: right `needs a price`, grey; a price but no profit, as on Any suffix: `no resale value`, grey); `D Cut |
pct(cut)`; `D Deposit | 8 h listing`; a gate (`v.gate == v.why`):
`H Not a deal`, `W cap(long)`, G; `N If it sells at its resale value, after the cut and the deposit.` In every state a
cut line's whole text is a W after the other lines and before any note (as today, last of the text). One suffix with no
price and neither a good buy nor a gate: no hover (as today). Dropped: "Also failing:" and "; " joins (header and rows); the
profit sentence's two numbers (Cut and Deposit rows).

**Rule (H.rule 1483; ruleTip 408-415).** `T Rule | <name>` (the search's name, `cut()` to fit 40; "Default"). A row's
own search: `N This row's search.` Default: `D At most | 70% of resale`; `D Min profit | 1g`; `N None of your saved
searches would return this item.` A saved search: `D Also matching | none` or `H Also matching` and `W` the names
joined ", "; `D Default at most | 70% of resale`; `D Default min profit | 1g`; G when the header shows; `N The first of
your saved searches whose filters would return this item judges it.` Dropped: "No saved search matches:" (the Default
rows say it).

**Risky badge (UI.lua:306; set at PriceUI.lua:354).** Price check's own `ui.tip` reads `H.riskyTip`: `T Risky`; flips
reason: `D Flips that lost money | <n - wins> of <n>`; sell-through: `D Listings sold | pct(st.str)`, `D Scans | st.obs`,
and with one suffix `D Measured over | all suffixes`. Numbers from `mine.item` and `f.st`, as isTrap reads them.

**Item name (cut only, 1470).** Unchanged: the whole name, a white string.

**Item box (1375).** `T Item`; `D Sends | nothing`; `N Type any item seen in your scans. Enter checks it from saved data.`
**Price boxes (1420).** `T Price`; `D Sends | nothing`; `N Optional: the price you are looking at. Enter checks it.`
**Suffix button (1385-1389).** `T Suffix | <it.sfx>` ("Any suffix" for "?", "No suffix" for "0"; no item: `T Suffix`);
`D Sends | nothing`; `N Pick the suffix to judge: fair value is priced on that suffix first.` The whole name now always
shows (today only when cut).

**Ruler zones (UI.lua:376-378, 397).** `T Very low | under 50% of fair value`, `T Low | 50-80% of fair value`, `T Fair |
80-110% of fair value`, `T High | 110-150% of fair value`, `T Very high | over 150% of fair value`.
**Ruler bracket (UI.lua:410-412).** `T Typical | m(f.p25) .. "-" .. m(f.p75)` (r:set keeps f.p25, f.p75); `N The middle
half of your suffix's values: similar items' and this item's own listings.`

**Borrowed line (cut only, F.borrowHover 1509).** `T The only one listed[ by others] | m(P.f.rIn.next)`; `H Estimate built
from`; fairRows(P.gf); G; `N Nothing <sfx> is left to price it by, so the estimate is borrowed.` Dropped: "Judged as if
you buy" (the title).
**Price math alone (F.mathHover 1511).** `T Price math alone | m(P.alone)`; `D At resale | m(x.base)`; `N Good buy up
to with the market checks left out, still meeting the rule above. Check listings now does not get Buy ready at it.`

**FX Listed (1522; rows 783-800).** `T Listed | <n> by others` / `none by others`. With prices: `H Prices, cheapest
first`; `W` every known price, `m()`, joined ", " (", +N more" when k.n is over the known prices). Then `D At your scan
| 00:42` (`Dec 02 21:00` on an older day) or `D Checked | 5 min ago` (`just now`), or `D Scan | none in 3 days`. Yours:
`D Yours listed | n`; `D Your cheapest | m(gf.rIn.mine)`. G when the header shows; `N Others' listings of this item +
suffix only. Your own count toward too many copies.` Dropped: the line's prices "4g 43s, 6g 25s" repeated over the
exact list (one list, `m()`).
**FX Sold (slots 1-3, one hover; 801-828).** `T Sold | <seen> seen` / `none seen` / `none seen yet` (D = 0), then
`, <mine> yours` when mine > 0 ("none seen, 1 yours": the rows below list yours); `D Days your
scans saw sales | D` (D > 0); `D Pace | paceText(seen, D)` (seen > 0); `D Yours in 14 days | mine`; `D Your pace |
paceText(mine, 14)` (mine > 0); `H Each sale, newest first` (by day; one day dearest first and yours first at one
price, as the row's saleGroups); `D Dec 03[, yours][, left out] |
m(ask)`, left out grey; `D Middle listing | m(floor(k.view.m))` when k.left; G; `N` "A sale is a listing gone between
two of your scans a few hours apart; yours come from the mail, so the real number is higher." (D = 0: "Sales show after
two of your scans a few hours apart.") and, when k.left, " Sales under half the middle listing are left out." Dropped:
slot 2's "×2" grouping and slot 3's sentence (each sale is a row); "Seen sales are paced over the days your scans saw
sales (14 at most), yours over 14 days" (the Days and Yours in 14 days rows).
**FX Competing, this suffix (831-832).** `T Competing, this suffix | <n> by others` / `none by others`; `D Cheapest |
m(lo)` when n > 0. **All suffixes (833-843).** `T Competing, all suffixes | <tot> by others` / `none by others` / `no scan
in 3 days`; `D Usually about | round(t.usual)` or `needs 3 scan days`; flooded `D Now | about <r>x, prices may drop`
(warn), few `D Now | under half`; `N Other sellers' listings at your last scan, against the average of your
earlier scan days. Flooded and supply growing in the header count a share of all listings, so they can disagree.`
**FX You (844) and Your history (LS.history 1663, A N G Pt), one builder.** `T Your history | no finished flips yet` /
`<n> finished flip(s)`; `D Profit in total | ui.signed(sum)`; `D Last sold, <Mon dd> | m(last.ask or last.net)`; `D You
hold | hold` (hold > 0). Dropped: "of this item" (the page's item).

**How much it moves.** Note (1536): `T Bars and trend | all suffixes`; `D Sentence above them | your suffix only`; `N
Price history is kept per item, not per suffix.` Sentence (1540): `T Typical | m(f.p25)-m(f.p75)` (no p25: `T Typical`);
`N The middle half of your suffix's values: one usual price per similar item, and this item's own listings.` Bars
(1555, barsTip 646-656): `T Cheapest to middle listing | all suffixes`; `H Each scan day's last scan, oldest first`; `D
<dayLabel>, <n> listed | m(min) to m(max(min, med))` ("Dec 01 18:44, 85 listed | 70s 00c to 1g 29s"; the " scan" after
an older day's time goes: the header says it; a line over 46, a 4-digit count, drops its time: "Dec 01, 2400 listed").
Trend (1559): `T Trend | trendText(st.trend)`; `D Measured over | all suffixes`;
`N The cheapest listing per scan day: this week's middle against the last 14 days'.`
**How fast it sells.** Pace (1569): `T Sales counted | this suffix, 14 days`; `N` the Sold note's first sentence. Crowding
(1574): `T Crowding | all suffixes`; `N Other sellers' listings at your last scan, against the average of your earlier
scan days (it needs 3).`

**Listed column.** Similar items heading (P.one, 1596): `T Similar items | ofEstimate(P.gf.s1)` ("17% of the estimate");
`D Same type, within | <simX> levels`; `D Rows shown | up to 4`; `N Same suffix, at your last scan. The newest sale of
this suffix on one of them sets Resale when it is lower.` Pick another suffix (1614): `T Pick another suffix`; `D Sends
| nothing`; `N Opens the suffix menu.`
Listed rows (1628-1635): `T <label> | from m(lo)` (none: `T <label> | none listed`); `D Listed | n`; `D At your scan |
HH:MM` or `D Checked | 5 min ago`; then the hint. Row 4 with more: `T More rows | <#rows - 3>`; `H Each suffix's
cheapest, low to high`; `D <label>,
<n> listed[, checked] | m(lo)`, the label cut to fit; `D At your scan | HH:MM` and/or `D Checked | <newest check's ago>`.
Dropped: each checked row's own age in that list (the newest shows). Row chips (vchip, 1626): Price check's own tip
`T <band> | <pct>% of fair value`.
Similar rows (1645-1657): `T <name with suffix>` (a string: gold, wraps); `D Listed | n`; `D Cheapest | m(lo)`; one
suffix `D Cheapest against Resale | <band>%` (with a resale), else `D Cheapest against fair value | <band>%` (with
P.f.v); the hint. Row 4 with more: `T More similar items | <#sims - 3>` (no hint, as today).

**Footer.** Check listings now (1681, checkTip 1068-1078): `T Check listings now`; pets: `N Pets can't be checked from
here: search them in Blizzard's Buy tab.`; AH closed: `N` `ui.AH_ONLY`. Else `D Sends | 1 search`; `D Searches | all
suffixes` / `<it.sfx> only` / `without a suffix`; `D Buy ready in Snipe up to | m(min)` (min > 0) or `D Buy | not ready:
no price passes your rule` (grey); when every listing is asked (`Searches | all suffixes`) but Buy is made ready on
one suffix (gear, not Any suffix; dealOf's onlySfx) and min > 0: `D Buy ready for copies | of(it.sfx)` ("of the
Defender", "without a suffix"); `N One item search; Buy is made ready for the cheapest copy at or under the price.`
(min 0: `N One item search.`) Dropped: the item's name (the page's title). Buy it in Snipe (1687): `T Buy it in Snipe`;
`D Sends | nothing`; `D Buy | 1 purchase`; `N Opens Snipe with Buy ready for this listing.`

No hover today and none added: F.pips, F.ev, F.value, F.none, LS.others, LS.share, LS.note, the titles, H.meta, H.good,
the status line, the suggestion and suffix menu rows, the empty state.

### 17.6 Rules of 316 not followed, and why
- Gate reasons stay one wrapped phrase (`QF.gateWords` long: "too many copies listed: 24 (at most 2)", "flooded, 1.8x
  usual supply (all suffixes)"): the words are shared with Explore and Snipe; splitting the measure from its bar would
  fork them. Their money is the page's: Price check passes `QF.gateWords(g, x, rule, "long", "table")` ("a vendor
  pays 3g 91s, about this price"); Explore and Snipe keep `"price"` ("3g 91s 39c").
- Counts sit in a label's brackets ("Sales here, middle (3)", "Similar items (9, req. 45-57)"): the count qualifies the
  row's value, it is not a second value; the user's own target reads that way.
- The suffix name is out of Resale's labels ("Sales here", not "Champion sales"): width (46).
- Under 1g keeps copper and 100g or more whole gold: the page's own money (`"table"`).
- A cut verdict line's whole text (17.5, Verdict / Blocked line) is echoed as it is, a W: the line's own words, so it
  may carry copper from 1g and two amounts in one line ("Vendor flip: a vendor pays 1g 27s 94c (+17s 94c)."). Rewording
  it would make the hover disagree with the line it completes.

### 17.7 Tests (from 598)
- `glue_sniper_ui_test.lua` new `tip_lines` (the helper on a bare frame): a string: one `SetText(s, 1, 1, 1, 1, true)`;
  a string and strings: `SetText(t, 1, 0.82, 0, 1, true)` and `AddLine(l, 1, 1, 1, true)` each, as 0.4.2; a table title
  and table lines: `AddDoubleLine("Resale", "3g", 1, 0.82, 0, 1, 1, 1)` first and no SetText; a pair with `lc = rc =
  "plus"`; `{ h }` gold unwrapped; `{ note }` C.sec wrapped; `{ gap }` " "; a string line among them white wrapped; an
  item row's hint after all of them; nil: no Show. The widget vchip test (3183) unchanged.
- `glue_data_scan_test.lua` new `keyFacts`: n and low of sold, seen and the expiries the value used; fairSources(f, true)
  for the existing fixtures unchanged.
- `glue_integration_test.lua`: `hoverText` and `tipsOf` record `AddDoubleLine` as `l .. " | " .. r` (plain); new helper
  `tipRows(f)` returns `{ kind, l, r, lc, rc }` per line. Rewritten to the rows above: 789 (chip gate: title "Nothing
  passes the rule" and a W), 844 (pets), 906/937/939/3015/3025 (Risky rows; 3015 `Measured over | all suffixes`, 3025
  none), 1029 (AH closed), 1680/2470 (Check listings now rows), 1999 (`Cheapest against Resale`), 2012, 2025, 2129-2131
  (+N more: no hint), 2207 (row: `T this item | ...`, `D Listed | 2`), 2300 (good), 2316 (Blocked, Also failing, order),
  2344-2345 (Profit, Not a deal), 2403, 2557-2649 one_suffix_headline (each case's rows, used row, grey right), 2660-2665
  (suffix button), 2731 (the Resale hover on F.lbl and F.src: "Lowest of these" twice), 2858-2930 one_suffix_facts
  (Listed, Sold, Competing, You rows), 3079 (Price math alone), 3107-3108 (a cut line's whole text last), 3145-3149
  (borrowed hover). Pinned mutants R3, R5, V14, V15, V27, Z21 and the 12 list must still fail them.
- New in it: `hover_resale_order` (the Tiger: Sales used first, Estimate, Next; a similar Last sale used over the
  Estimate; Next yours; ties; borrowed grey right; not-used rows last and grey; Cabalist-like layers by share; Fair value
  from P.f, not gf; the second note sentence gone with a typed price); `hover_money` (≥1g no copper, under 1g copper,
  ≥100g whole gold, in Resale, Listed and Sold); `hover_notes_last` (every visible hover of each state E O A N G Pt: at
  most one N, after every T D H W line, a G before it when an H shows, the hint last); `hover_stale` (a no-resale page
  after a resale page: no Resale hover; Any suffix after a blocked one suffix: no "Also failing"; a second item's Sold
  hover lists only its sales; the You row after LS.history); `hover_width` (every hover of the fixture's states: each D
  `chars(l .. r) <= 46`, each title pair `<= 40`; a 60-character saved search name cut in the Rule title).
- Explore (1249, 1432, 1555, 1701, 2040), sniper_ui (3183), ledger_ui, fresh (509-513), data_scan's tooltipLines: pass
  unchanged (the regression for 17.2).
- `tests/layout_preview.lua` adds a tooltip pass: in every price_* state, every shown OnEnter under the page, the same
  width rule; it prints the widest line.
- Real data (ledger 319): every hover of every case in inventory.md rendered on the Dec 03 copy, no line over budget.

### 17.8 Mutants (in a throwaway copy; each must fail a named test)
45. Candidates unsorted (insertion order) (hover_resale_order Tiger). 46. Sorted high to low (same). 47. Used on
`gf.rTerm` when `x.V < x.r` (Stout-like: Last sale green, Estimate white). 48. Used colour on the right only (colour
assertion). 49. The not-used sales row sorted among the candidates (Glowstar-like tie: it stays last). 50. The not-used
row white. 51. `ex()` for `m()` in a hover (hover_money: copper at 1g). 52. Copper dropped under 1g (hover_money 44s
12c). 53. "Lowest of these" after the candidates (hover_resale_order exact sequence). 54. The note before "Estimate
built from" (hover_notes_last). 55. tip(): string lines through AddDoubleLine or another colour (tip_lines, explore
1432). 56. A table title through `SetText(title.l)` (tip_lines: right value lost). 57. Note white or unwrapped
(tip_lines). 58. The hint before the note (tip_lines, 2025). 59. `P.resaleTip` not reset on a no-resale page
(hover_stale). 60. H.lineTip's Also failing kept after Any suffix (hover_stale). 61. Sold rows appended to the last
item's (hover_stale). 62. Listed prices in k.prices order (one_suffix_facts: cheapest first). 63. Sales oldest first
(one_suffix_facts). 64. Layers in fixed order item, similar, other (hover_resale_order Cabalist-like). 65. Fair value row
from `gf.v` (hover_resale_order). 66. The "counts every copy" sentence with a typed price (hover_resale_order). 67. Rule
name not cut (hover_width). 68. Zone tables shifted by one (zone hover rows). 69. "Also failing" before the first gate
(2316). 70. `Buy ready in Snipe up to` with min 0 (1680). 71. `You hold | 0` shown (one_suffix_facts You). 72. The
shared vchip's tip turned to pairs (sniper_ui 3183). 73. Risky `Measured over` on the flips reason (3025).
The tie order among candidates not used is 17.5's (after the used one: Last sale, Estimate, Sales, Next) and counts: the
Dec 03 copy has 24 such ties (Priest's Mace of the Whale, Short Bastard Sword of the Tiger). hover_resale_order pins it
(a Last sale used, then Estimate, Sales and Next at one value).

### 17.9 Limits
- Limit: the tooltip's width is the game's; the 46-character budget is the estimate's, checked by the lint, not drawn.
- Limit: a checked Listed row past the 3rd loses its own age in "More rows": the newest check's shows.

### 17.10 Review fixes (2026-12-04, before release)
Two reviews of the build (spec and tests; real data, `.workflow/scratch/qf-043tips/real_hovers.md`). Each fix above in
place; in short: Check listings now names the suffix Buy is made ready on when it asks every listing; the vendor's
price in Price check's gate hovers has no copper from 1g; a Listed row's title says `from` its cheapest and More rows'
header says what its prices are; Profit with a price typed but no resale says `no resale value`; Resale's used row is
the value Resale took (no copper against a whole-silver title under 1g); similar items' sales say why they are not used
(`not here`); the one sale here is not shown twice; `Deposit | 8 h listing`; Sold's title counts yours.
- Tests: `hover_rows` (new: Any suffix's profit with a price; the vendor's money, the shared words unchanged; More
  rows' newest check; a No suffix similar row against P.f.v, not gf.v; a bar row over 46 drops its time; Fair value's
  `none`; the moves sentence's range); `one_suffix_facts` (a scan's `At your scan`, yours listed, Competing's
  Cheapest, the left-out row grey both sides, `Last sold` at the ask, others' sales in the estimate's rows, no Pace with
  none seen, the flooded `Now` in warn); `hover_resale_order` (a 0.4% layer left out, a tie with the main layer first,
  the cheaper of two unsold posts); `hover_money` (the used row equals the title under 1g; a row not used keeps its
  copper); the similar heading's hover pinned to its value; the 282 test's every-listing Buy row.
- Mutants: N52 (copper dropped under 1g) moves to the rows not used: the used row is whole silver by design.

### 17.11 Second review fixes (2026-12-04, ledger 321-323)
A fresh verify of 17.10 (`.workflow/scratch/qf-043tips/verify.md`) found the Sold hover against 17.5 and 18 mutants that
no test failed.
- Sold's hover listed same-day sales by exact time (seen sales are dated at noon, yours at the mail's time), so 38 Dec 03
  hovers did not read as their row. Now by day newest first, each day dearest first and yours first at one price, as
  saleGroups. (A seen sale counted and one left out never share a price on one key: left out is under half its middle.)
- Tests: `one_suffix_facts` (the Sold hover in the row's order, yours white; Listed's and Competing's `none by others`
  titles; Competing's few `Now` white; `Last sold` whole silver); `hover_resale_order` (an unused tie: Estimate, Sales,
  Next; Similar items' middle without copper); `hover_rows` (More rows low to high; a similar row's `Cheapest`; the bars'
  title and gold header; Fair value's `Built from` and its gap; a typed price's `Not a deal` vendor money; `needs a price`
  and `no resale value` grey; a No suffix line cut: its whole text after Cut and Deposit, before the note);
  `hover_check_ready` (`Buy | not ready` grey); `one_judge_price` (`Also failing` a gold header); `price_math_alone` (a cut
  Blocked line with Also failing: the whole text still last).
- Mutants: the 18 (a_cp_W58b, VN01, VN02, VN05, VN11-VN15, VN21, VN22, VN24, VN26, VN28, VN30, VN33, VN50, VN51),
  VN34 and the Sold order before the fix each fail a named test (`.workflow/scratch/qf-043tips/c2_fix.md`).
- Self-sweep: 518 new mutants over the hover code in 25 batches, each in a throwaway copy against every suite and the
  layout lint; a batch with a survivor that was not equivalent got its pin and one more batch, until batch 25 had none.
  497 fail a named test or the lint; 21 are equivalent, each with its reason in c2_fix.md and a real-data diff of 0 of
  732,370 Dec 03 hovers (K15, a width estimate landing exactly on its edge, is equivalent on that data only).
- Its pins: new `hover_facts` (the goods' rows and their answer row, the other layer's `Scaled to` and `lists at`, the
  moves, pace and crowding hovers exact, `Cut` at the house's cut, the item box's hover and Hide, Your history over
  every suffix (not a longer name; a tie's first sale), Listed rows `none listed` / an unnamed suffix / a 4th row, a
  similar row's name); the rule hover (`Also matching | none` on a saved search, Default at most read when shown, a
  row's search note grey); Check listings now (no item: no hover; `Searches | all suffixes`; `Buy ready for copies |
  without a suffix`); the chip (`NN% of resale`, Good buy up to's note); `one_suffix_facts` (`Competing, this suffix |
  none by others`, `Checked | just now` under a minute, a new pick's Listed); `hover_stale` (one sale's Pace; no
  left-out sentence with none left out); `price_math_alone` (the borrowed copy at its next listing, priced layers);
  `hover_resale_order` (a similar layer's count and range, a 1% layer kept, priced and unpriced layers, others' and your
  sales, Next at the Estimate's price: both rows, Fair value with a price typed); `hover_rows` (More rows' labels, a
  vendor flip without Not a deal, a cut line's whole text, Fair value's colours, the bars' keepDays edge and today's
  scan time, a no-scan chip).
