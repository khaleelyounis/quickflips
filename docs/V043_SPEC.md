# QuickFlips 0.4.3 spec (ledger 296-307, 309)

Price check for one item and suffix. Amends `docs/V2_PHASE4_SPEC.md` (the Price check page), `docs/V31_SPEC.md` 5.2 (the
`depth` fact), 6.1 (gate 9, `listed`) and 14.1 (gate words), and `docs/V042_SPEC.md` 1 (its first Limit). Everything
else stands. Line numbers are the 0.4.2 tree (689dc51).

Decisions (2026-12-04): build all nine changes of the Price check review; Fair value shows only in the hover on Resale,
and as the grey headline when the suffix has no data of its own; the `listed` gate counts only the judged key (G). The
plain price math when a check blocks (ledger 309, "add it") is 16, a follow-up on this build.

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
