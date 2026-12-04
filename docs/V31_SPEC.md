# QuickFlips Explore v3.1 and one judge (build spec)

Status: written 2026-12-02 for ledger items 258 and 260-267. Item 259 (Sell keeps fair value) is a constraint: Sell is not touched. The bars are the settled v3.1 calibration, with item 266 replacing its evidence rule (262): **1 real sale is enough**. Every number below was measured on a copy of the owner's saved file (house F: snapshot 12-02 06:21, 10,038 judged entries, 8 history days, 2 days of seen sales). Code citations are `file:line` at HEAD `3f46b6d`. "**new**" marks anything that does not exist yet. "Decision:" lines are choices this spec makes where the ledger is silent; the owner can override them.

**What changes, in one paragraph.** A steal must rest on at least one real sale in 14 days, and its price and profit are judged against the sale value V = min(resale, newest such sale). Seven saturation bars leave out anything listed too deep, flooded, growing, sliding or failing for you; flooded, supply growing and prices sliding are each checked on the last scan's day and the scanned day before. Search ideas come from market data alone and must pass a saturation cut; your flips only rank them. Snipe, Price check and the tooltip use the **same judge** as Explore (one pure function), so a star, a Good buy up to and an Explore steal always agree. Failing rows are never hidden: they say why in plain words. Sales are kept 14 days per item + suffix under a byte bound.

---

## 1. Hard rules (unchanged; every suite checks them)

- **P13:** a restricted call (`PlaceBid`, `PostItem`, `CancelAuction`, `StartCommoditiesPurchase`, `ConfirmPostItem`) sits alone in its button's OnClick with only pure reads; bookkeeping goes in PostClick; never pcall it. One click or key press = at most one server request or AH action. Nothing here adds a request.
- No hooks on `C_AuctionHouse` or `AuctionHouseFrame`; Blizzard frames untouched; no new globals; no named frames. No Auctionator code, API or data.
- Whole-scan work is time-sliced (5 ms per frame); no unit over 2 ms on the real file.
  Limit (for the owner to accept, or to ask for the split): on the real file a few units pass 2 ms: the login job's first keys unit (the one-time ledger build, 8-9 ms), 54-76 of 30,842 Explore item units (2-10 ms: the first name of a large similar-items group computes the pass's fair memo; the v3 base had 28-34 such units) and Explore's show unit (refilter, cards, repaint: 19-22 ms, v3 accepted 16 ms). Every job still stops at its 5 ms check, so a frame runs over only by its last unit. Splitting these needs re-entrant memo builds, not a minimal change.
- `Core.lua` stays pure (no WoW API; `tests/run.lua`'s purity test).
- No other player's name in any file, test, fixture or output.
- No authoring-tool markers anywhere; deliberate limits are commented `-- Limit: ...`; no temporary-folder paths in repo files. Plain short commit messages.
- Sell (`SellUI.lua`, its price model and its words) is unchanged (259).

## 2. Requirements map

| Ledger | What | Sections |
|---|---|---|
| 258 | One judge everywhere: Snipe stars, Price check (verdict, Good buy up to, profit), tooltip; failing rows say why; Sell unchanged | 7, 8, 9, 10 |
| 260 | The whole market: every armor type and weapon role for steals and ideas | 4, 11, 12.1 |
| 261 | Ideas from market data alone; your flips only rank | 12 |
| 262 / 266 | Evidence: 1 real sale (seen or yours) in 14 days, of this item + suffix or this suffix on a similar item; V = min(R, newest sale) | 4 |
| 263 | Never saturated: seven bars with hysteresis, no exceptions (v3's flooded-idea exception removed) | 6, 12.3 |
| 264 | The calibrated numbers | 4-6, 12 (constants in 5.1) |
| 265 | Sales kept 14 days per item + suffix, within a stated byte bound | 13 |
| V36 | Tests, mutation gate, previews, lint at every Size, real-data check, docs | 15-18 |

## 3. File by file

| File | Change |
|---|---|
| `Core.lua` | **new** `C.BAR`, `C.IDEA`, `C.GATES`, `C.GATE_AT`, `C.saleEvidence`, `C.judgeX`, `C.goodBuyAt`, `C.growth`, `C.floorRatio`, `C.supplyDay`, `C.groupTrend`, `C.crowdedKey`, `C.ideaBars`, `C.salesBytes`, `C.salesCut`, `C.SALES_BYTES`. **Changed** `C.stealGate` (gates, order, `all`), `C.verdict` (judges by V through `C.judgeX` and `C.stealGate`; no hollow star), `C.ideaScore` (no `shown`), `C.salesPush` (14 days per item + suffix, optional `from`), `C.upkeep` (byte bound). `C.goodBuy`, `C.profit`, `C.resale`, `C.supply`, `C.sfxClass`, `C.ruler` unchanged. |
| `Data.lua` | `keysOf` adds `depth`, `lo1`, `lo2`, `mineN`; `gearFair` and the non-gear branch of `QF.fair` add `f.j` (5.2); `QF.verdict` gains the market facts and an optional live resale; `QF.goodBuy` returns `g, gate, x` (a thin wrapper on `Core.goodBuyAt`); **new** `QF.fairAtLow` (7.3); **new** `QF.gateWords(gate, x, rule, form)`; `QF.ruleOf` reads a saved `minEv = "Thin"` as Some; the login job gains the market phases moved from Explore (5.3) and the sales byte trim (13); the tooltip block (10); the `/qf opt` help words (8). |
| `ExploreUI.lua` | Job phases `classes`, `classify`, `supply` move out (5.3); `flood`, `X.sup`, `X.tot` go (it reads `QF.sup`); `judgeName`, `gateOf`, `refilter`, `judgeLive` judge through `QF.verdict` / `Core.stealGate(e.x)`; the ideas pick is rewritten (12); new left-out words and near misses on the empty cards (11.4, 14). |
| `Sniper.lua` | `judge` keeps its `QF.verdict` call; its loading override and `recount` key off the base, not `f.v` (8); rejudges on `QF.onMarket`; the chat line says "% of resale". |
| `UI.lua` | Snipe's reason, meta, verdict and closest words come from `QF.gateWords`; heads "Resale" / "% resale" and their tooltips; the star cell is empty on failing rows; the vchip takes a noun (8); the thin-evidence link and the editor's Thin choice go (7.1). The ruler and `ZONE_TIPS` stay on fair value. |
| `PriceUI.lua` | Verdict line, chip, Good buy up to and the live words judge by resale (9); the ruler, the Fair value block and the Listed block stay on fair value. |
| `Scan.lua` | `commitKey`'s `Core.salesPush` call unchanged (the new rule is inside it). |
| `SellUI.lua`, `Mail.lua`, `Ledger.lua`, `LedgerUI.lua` | Unchanged (LedgerUI keeps "fair value" through the vchip's noun). |
| `tests/` | `core_test.lua`, `glue_explore_test.lua`, `glue_sniper_ui_test.lua`, `glue_integration_test.lua`, `glue_budget_test.lua`, `glue_fresh_test.lua`, `layout_preview.lua`; **new** `tests/tools/sales_size.lua` (13.4). |
| Docs | this spec; **new** `docs/V31_TEST.md` (18.4); `README.md`, `QuickFlips/README.txt`, `CHANGELOG.md` 0.4.0 (18.1-18.3); `docs/GLUE_SPEC.md` Explore bullets (18.5). |

---

## 4. Evidence and the sale value V (266)

### 4.1 The rule
A listing has evidence when **at least 1 real sale** happened in the last **14 days** (days `today - 13 .. today`) of:
- this item + suffix (its own key), seen at your scans or sold by you; or
- **the same suffix on a similar item** (gearFair's similar items: same armor type or weapon type, slot and quality, within the Similar-items level window of the rule in use), seen or yours. This holds at every quality (266 sets no quality limit; similar items share the quality, so a Rare's similar items are Rares). **Not** for a suffix-less key (`"0"`, which is all of the item, so "this suffix on a similar item" would be any sale of another item): it uses its own key only.

A sale is one distinct (day, price) pair per key: a sweep of identical sales on one day counts once. Seen sales exclude rule 157's snipes (under half the view), as `keysOf` does today. Pets and other non-gear use their own sales only: `db.sales[house][hk]` (seen) plus your sold outcomes.

**Sale value** `V = floorSilver(min(R, newest))`, where R is the resale value (`C.resale`; rule R as changed in 0.4.1, 4.5) and `newest` is the lowest price on the newest day among all qualifying sales (own key and similar items together). No R, R's evidence under Some (`f.rEv`: Thin when fair value rests on very few prices), or no qualifying sale: no V, gate `evidence`, word "too little data" (its long words name the cause, 14.1). **Decision:** R's evidence must be Some or better, as v3 Explore already required; a Thin R is "too little data" everywhere, so there is no hollow star any more (7.1). 266 sets the sales bar; this keeps v3's floor on the resale itself and changes no count in 4.4.

Price and profit are judged against V: price <= At most x V (At most 0 = at most V itself), profit at V (`Core.profit(price, V, o)`, the 5% / 15% cut and the lost deposit) >= Min profit.

### 4.2 `C.saleEvidence(lists, from, from7)` (**new**, pure) -> `n, newest, n7`
`lists` = array of `outs` arrays (`keysOf`'s `k.outs`: `{ out, t, ask }`). Counts outs with `out == "seen"` or `"sold"` and `floor(t / 86400) >= from`, distinct by (day, ask) **within each list** (a similar item's sale at the same day and price as yours is another sale). `n` = the count over all lists; `newest` = the lowest ask on the newest day over all lists (nil when n = 0); `n7` = the distinct count **of `lists[1]` only** (the own key) with day >= `from7`.

### 4.3 Where it is called
In `gearFair` (Data.lua:659), after `f.rIn` / `f.r` / `f.rEv` (Data.lua:723-726): `lists = { own.keys[s].outs }`, plus `items[i][s].outs` for every similar item `i >= 2` when `s ~= "0"`. In the non-gear branch (Data.lua:752): one list built from `Core.salesList(db.sales[house][hk], today)` (each as `{ out = "seen", t = d * 86400, ask = p }`) and `c.outs` sold entries of the item. `from = today - 13`, `from7 = today - 6`.

### 4.4 Measured (house F, default rule 60% / 1g)
- Of 521 underpriced listings: vendor 154, suffix 117, unknown 19, **too little data 188**, price 40, profit 2, **shown 1**. (Before 267 these read suffix 116 and too little data 189: Petrified Band, an Uncommon ring with no suffix, now fails `suffix` first.)
- The one steal: **Wanderer's Cloak of Holy Wrath** (cloth, Uncommon, level 48) at 2g 91s; R 4g 89s (term `sim`); no sale of its own key, 1 sale of "of Holy Wrath" on 1 similar item; V 4g 89s; 9 listed, 1 copy; supply too thin to judge (calm); growth 0.46 / 0.22; floor 1.05 / 1.09.
- 12 eligible keys have 3+ distinct own-key sales; none is at <= 60% of its V. That is why the calibration's E-item rule (3 sales) gave 0 and 266 gives 1.
- Similar-item sales for suffixed Rare and Epic keys: 8 such entries on the real file (7 Green Lens variants and Phasing Boots of Nature Resistance), with 0 same-suffix sales on similar items, so allowing that path changes nothing today.

### 4.5 Rule R (changed in 0.4.1, ledger 272-275)
`C.resale(t)` with `t = { fair, sale, ns, salesFrom, next }` (copper; fair in whole silver):

```lua
R = min(fair, sale if salesFrom == "item" and ns >= 3, next - 100)  -- floored to silver; nil under 1s
```

- **sales**: the median of this item + suffix's own sales, only when solid (3 or more in 14 days). Fewer, or sales only on similar items, set no cap; they still feed fair value and the words ("fair value 7g 17s (1 sale, similar items)").
- **next**: the next copy of this item + suffix (the listing judged left out; your own lowest copy counts), minus 1s.
- **fair**: the top. Fair value already draws on similar items when the item has little of its own, so no separate similar-items term is needed.
- **Gone**: the cheapest same-or-better suffix of the item (`better`) and the same suffix on similar items (`sim`), with `C.sameOrBetter`, `C.SFX_RANK`, `keysOf`'s `k.lo` and their words ("Knight version lists at ...", "Holy Wrath on similar items lists at ..."). `f.rTerm` is now `"sales" | "next" | "fair"`; the reason line names the term that set R.
- **Unchanged**: V (4.1, variant A of ledger 273: the newest of all qualifying sales, this suffix on similar items included), `f.rEv` (Solid only with a sale behind it), every gate and bar, Sell and the Ledger (fair value).
- **At most**: the default rule is 70% (`opt.defaultMaxPct = 0.7`): Explore's box, the tooltip and Price check with no matching search, the editor's new search. On load, a saved `defaultMaxPct` of exactly 0.6 moves to 0.7 once (flag `max70` in the saved data); any other value and saved searches keep their own %. The 60% numbers elsewhere in this spec describe 0.4.0.

**Evidence** (forward test of ledger 271 and calibration of 273: the 12-02 06:21 snapshot against 6,464 later sales in 19 h; one house): under 0.4.0, later sales were a median 1.46x R (plate lane 1.26x, your own sales 1.26x) and 1.69x V; where the better or similar term set R (82% of sold keys) 1.65x, where the item's own next copy, sales or fair set it 1.05x. Under rule A: sales 0.98x R and 1.08x V (p25 0.88); no loss on 83% of resold keys at 70% of V (90% at 60%, 76% at 80%); no bad-suffix steal. Variant B (V capped by this key's own sales only) failed the 80% no-loss bar (72%), so A stands. Limit: where fair sets R (62% of sold rows under A), sales came in at 0.85x R (p25 0.57); the newest-sale cap on V brings the median back to 1.09x, not the tail.

**Real data with the built code** (both saved-file copies, 70% / 1g): steals 2 on the 06:21 copy (Wanderer's Cloak of Holy Wrath, Praetorian Cloak of Magic; 0.4.0 at 70%: 1) and 4 on the 22:08 copy (0.4.0: 0), each resting on 1 qualifying sale with R = fair; Snipe, Price check and the tooltip agree on every steal and near miss (5 of 5, 7 of 7). Your 28 buys after 06:21: 1 starred (as 0.4.0); 24 pass price and 1g profit at 70% (0.4.0: 12), 15 of them sold, all at a profit; the saturation gates (flooded, growing, yours, listed, sliding) hold the rest back.

---

## 5. Shared facts: constants, the judge's inputs, the market memo

### 5.1 Constants (`Core.lua`, **new**)
```lua
C.BAR = { evDays = 14, ev7 = 7, vendor = 1.25, depth = 20, copies = 2, flood = 1.25, growth = 1.5, slide = 0.90,
  ownDays = 7, knownDays = 4, knownN = 10, lows = 3 }
C.IDEA = { S = 10, keys = 8, dayFrac = 4 / 7, minDays = 2, st = 1.0, deals = 2, dealDays = 2, dealProfit = 10000,
  snipePct = 0.60, snipeCopies = 2, flood = 0.25, supply = 1.25, growth = 0.25, floor = 0.90, crowd = 0.50,
  crowdN = 5, crowdX = 2, max = 5 }
C.GATES = { "reading", "vendor", "suffix", "unknown", "evidence", "price", "profit", "known", "listed", "flooded",
  "growing", "sliding", "yours" }
C.GATE_AT = {} -- name -> index in C.GATES
```

### 5.2 `f.j`: the judge's per-item facts (built in `QF.fair`, price-free except where noted)
| Field | Gear (`gearFair`) | Non-gear |
|---|---|---|
| `r`, `rEv` | `f.r`, `f.rEv` (as v3) | `f.r`, `f.rEv` |
| `cls`, `q` | `QF.sfxClassOf(house, class, sub, s)`, `fx.q` | nil, `fx.q` |
| `newest`, `n14`, `n7` | `C.saleEvidence` (4.3) | the same over its one list |
| `depth` | **new** `keysOf` `all.depth`: every snapshot listing of the item, all suffixes, yours included | snapshot listings of `hk`, yours included |
| `copies` | this key's snapshot listings, yours included: `k.n + (mineN[s] or 0)` (**new** `keysOf` `mineN[name]`) | `depth` |
| `copyCap` | `s == "0"` and `max(2, n7)`, else 2 | `max(2, n7)` |
| `lo1`, `lo2` | **new** `keysOf` `all.lo1`, `all.lo2`: the two lowest snapshot unit prices of the item, all suffixes, yours included (one copy each) | the same over `hk` |
| `yoursBad` | an `expired` or `cancel` out of yours on this key with `t >= now - 7 * 86400` | the same on the item |
| `hk` | `tostring(id)` | `hk` (pets `"p:<species>"`) |

`keysOf` gets these from the snapshot decode it already does (`Data.lua:411`); its memo is unchanged. Nothing new is saved.

### 5.3 The market memo (moved from Explore into Data.lua's login job)
Today `ExploreUI.lua` builds the suffix classes (`UNIT.classes`, `UNIT.classify`, writing `QF.sfc`) and the supply series (`UNIT.supply`, writing `X.sup`, `X.tot`) only when Explore runs. The one judge needs both everywhere, so the three units move unchanged in body to `Data.lua`'s job as phases **`classes`, `classify`, `supply`**, run after `keys`: at login (`startJob`, Data.lua:1053: `{ "facts", ["upkeep",] "keys", "classes", "classify", "supply" }`) and after every scan (`onScanDone`: `{ "keys", "classes", "classify", "supply" }`). Explore's job keeps `start`, `items`, `show` and waits while `QF.jobRunning()`.

- **New** session table `QF.sup[house] = { t = snap.t, d0 = C.day(snap.t), tot = { [d] = n }, s = { [hk] = { [d] = { n, med, min } } } }`: `UNIT.supply`'s walk over `db.h[house]`, keyed by `hk` (pets included), keeping `min` too. No fresh snapshot (`Core.snapFresh` false): `QF.sup[house] = { none = true }`.
- **New** `QF.marketReady(house)`: true when `QF.sup[house]` exists for the current snapshot (`t == snap.t`, or `none` with no fresh snapshot) and `QF.sfc[house]` likewise.
- **New** `QF.supplyOf(house, hk)` -> `s0, s1`: `C.supplyDay(series, tot, d0)` and `(…, d1)`, memoized per memo; nil, nil with `none`. **`d1` = the newest day before `d0` with `tot[d] > 0`** (a scanned day), kept in the memo as `QF.sup[house].d1`; nil when there is none, and then `s1 = {}` (every d1 measure nil). Everywhere below, "the day before" and `d0 - 1` mean `d1`: a player who skips a calendar day is still judged on two scanned days.
- **New** hook list `QF.onMarket` (as `QF.onScanDone`): fired when the `supply` phase ends. Sniper rejudges (`rejudge(QF.snipe.all, true)`), Price check repaints (`live()`), Explore starts its pass.
- **New** `QF.needMarket()`: true while the phases have not run for this snapshot (the tooltip and Price check use it to say "reading your last scan").

### 5.4 `C.supplyDay(series, tot, d)` (**new**, pure) -> `{ n, min, ratio, flooded, usual, growth, floorR, lows, known }`
- `tot[d]` nil (no scan that day): return `{}` (every measure nil; callers pick a scanned day, 5.3).
- `p = series[d]`; none on a scanned day: return `{ n = 0, known = true }` (nothing listed: nothing to saturate). `min = p.min`.
- `prior` = days `d-7 .. d-1` with a point and `tot[k] > 0`, as `{ n, tot }`; `lows` = their `min` where > 0.
- `ratio, flooded, usual = C.supply(p.n, tot[d], prior)` (unchanged: share now over the median prior share; 4+ prior days; nil when thin now and then).
- `known = ratio ~= nil or #prior >= C.BAR.knownDays or p.n < C.BAR.knownN`.
- `growth = C.growth(p.n, tot[d], q.n, tot[d-2])` with `q = series[d-2]`.
- `floorR = C.floorRatio(p.min, lows)`.

`C.growth(n, tot, n2, tot2)` (**new**): `(n / tot) / (n2 / tot2)`; nil when `n2`, `tot2` or `tot` is nil or 0.
`C.floorRatio(low, lows)` (**new**): `low / C.medianRaw(lows)`; nil when `low` is nil or <= 0 or `#lows < C.BAR.lows`.

---

## 6. The gates (263, 264, 266)

### 6.1 `C.stealGate(x, all)` (**changed**, pure) -> the first failing gate (nil: passes); with `all`, an array of every failing gate in `C.GATES` order (empty: passes)
`x = { ready, p, r, rEv, V, profit, cls, q, vendor, maxPct, minProfit, fresh, s0, s1, slide0, slide1, depth, copies, copyCap, yoursBad }` (built by `C.judgeX`, 7.1). `p` may be nil (Good buy up to, the tooltip): then `vendor`, `price` and `profit` are skipped. `maxPct` nil skips `price`; `minProfit` nil skips `profit` (Explore's box-free `gate0`). **`V` nil skips `price` and `profit`** (`evidence` has already failed; with `all` the walk goes on to the saturation gates without comparing against nil).

| # | Gate | Fails when | Bar |
|---|---|---|---|
| 1 | `reading` | `ready == false` | the memo is building (5.3) |
| 2 | `vendor` | `vendor and p <= 1.25 * vendor` | v3 |
| 3 | `suffix` | `cls == "horrible"`, or `q < 3 and cls` is `"mid"` or `"none"` (no suffix) | v3, 267 |
| 4 | `unknown` | `q < 3 and cls == "unknown"` | v3 |
| 5 | `evidence` | `not r or rEv` under Some `or not V` | 4.1 |
| 6 | `price` | `p > (maxPct > 0 and maxPct or 1) * V` | the rule |
| 7 | `profit` | `profit < minProfit` (profit at V) | the rule |
| 8 | `known` | `not fresh` (no snapshot of the last 3 days) or `not s0.known` | S-known |
| 9 | `listed` | `copies >= 20` or `copies > copyCap` (0.4.3: this key's copies only; `depth` is gone, see the note below the table) | S-copies |
| 10 | `flooded` | `s0.ratio >= 1.25` or `s1.ratio >= 1.25` | S-flood |
| 11 | `growing` | `s0.growth >= 1.5` or `s1.growth >= 1.5` | S-growth |
| 12 | `sliding` | `slide0 < 0.90` or `slide1 < 0.90` | S-slide |
| 13 | `yours` | `yoursBad` | S-own |

**0.4.3 note (docs/V043_SPEC.md G):** `listed` counts only the judged key (`copies`): the `depth` fact and S-depth are void, so listings of other suffixes no longer fail it. The words are "too many copies" (word form) and "too many copies listed: 3 (at most 2)" (long form), and the long flooded, growing, sliding and known forms end " (all suffixes)" for a named suffix. The table rows 5.2, 14.1 and 14.3 above read as 0.4.2 where they differ. Boundaries: copies 19 pass and 20 fail at any cap, copies 2 pass and 3 fail at cap 2.

A nil measure passes its bar (too few days to compute it; `known` is what refuses unjudgeable supply). Boundaries are exact: 1.25 fails, 1.2499 passes; 1.5 fails; 0.90 passes, 0.8999 fails; depth 20 fails, 19 passes; copies 2 pass, 3 fail (copyCap 2).

**Hysteresis**: `flooded`, `growing` and `sliding` must hold on today's snapshot day `d0` **and** `d1`, the newest scanned day before it (5.3). `known` is d0 only. `d0` is the day of the house's fresh snapshot, not the calendar day. No scanned day before `d0`: the d1 measures are nil and pass (a first scan is judged on `d0` alone; `known` still refuses thin supply history).

**S-slide leaves the listing out**: `slide0 = C.floorRatio(floorNow, s0.lows)` with `floorNow = lo1`, or `lo2` when `p == lo1` (the item's low now without this one copy; a live price under the snapshot's low is not in it, so `lo1` stays). A lone copy has no `lo2`: floorNow is nil and `slide0` passes (an `(p == lo1) and lo2 or lo1` expression would give `lo1` back, the copy judging itself). `p` nil: `lo1`. On `d1` the day's own `min` is used: `slide1 = s1.floorR`, **except when `p and s1.min and p <= s1.min`**: then `slide1 = nil` (passes). Auctions run 12-48 h, so the judged copy may be d1's low, and `db.h` keeps only `min` and `med` per day, so d1's low without that copy cannot be known. On the real file 1,097 of 10,038 entries have a d1 low equal to their price; 29 of them failed `sliding` on d1 alone, none of which is otherwise a steal. Limit: a slide shown only by that copy on d1 is missed; d0 still checks it without the copy.

**No exceptions**: v3's "a flooded idea shows with 10 own flips" is removed (12.3); no gate has an override.

### 6.2 Gate counts on the real file (each bar alone, among the 232 listings past vendor, suffix, unknown and no-resale)
too little data 189 · price 40 · profit 41 · too many listed 186 · flooded 144 · supply growing 79 · prices sliding 45. 217 of the 232 fail at least one saturation bar.

---

## 7. One judge (258)

### 7.1 `C.judgeX` and `C.verdict(price, f, rule, o)` (**changed**, pure)
`o = { cut, deposit, str, vendor, r, m, nosfx }`: `r` an optional live resale (Explore's Check now), `m = { ready, fresh, s0, s1 }` the market facts, `nosfx` a grouped Snipe row (8).

**`C.judgeX(j, p, rule, o)`** (**new**, pure) -> `x`: the one place that builds the judge's facts. `j = j or {}`; `m = o.m or {}`; `r = o.r or j.r`; `V = r and j.newest and C.floorSilver(math.min(r, j.newest))`; `x` = `j`'s fields + `{ p = p, r = r, V = V, base = V or r, profit = p and V and C.profit(p, V, o), vendor = o.vendor, maxPct = rule.maxPct, minProfit = rule.minProfit, ready = m.ready, fresh = m.fresh, s0 = m.s0 or {}, s1 = m.s1 or {}, slide0, slide1 (6.1) }`. Callers that skip `price` / `profit` (Good buy up to, Explore's `gate0`) pass a rule without `maxPct` / `minProfit`.

`C.verdict` steps:
1. `v.flip = vendor and vendor > price`; `v.flipProfit`; `v.lost = lostDeposit(o)` (as today).
2. `x = C.judgeX(f.j, price, { maxPct = rule.maxPct or 0, minProfit = rule.minProfit or 0 }, o)`; `v.x = x`; `v.r, v.V = x.r, x.V`.
3. With `x.base`: `v.pct, v.band = C.band(price, x.base)`; `v.profit = C.profit(price, x.base, o)`.
4. `v.gate = C.stealGate(x)`.
5. Verdict: `v.flip and rule.vendor` -> full star, rank 1 (a vendor flip needs no resale, as today); else no `f.v` -> rank 4, `why = "noprice"`; else `o.nosfx` (a grouped Snipe row, 8) -> rank 4, `why = "nosfx"`; else `v.gate` -> rank 3 when `x.base` else 4, `why = v.gate`; else `rule.minEv == "Solid"` and `x.rEv ~= "Solid"` -> rank 3, `why = "minev"`; else full star, rank 1.
6. `v.sort` as today (stars by profit; rank 3 by `pct`; rank 4 by price).

**No hollow star.** Gate `evidence` already fails every R under Some (4.1), so a Thin row is "too little data". The hollow star, `why = "thin"`, Snipe's thin link ("N more pass your rule on thin evidence", UI.lua:912, 1751) and the editor's Thin choice (UI.lua:2071, 2383) go; Evidence at least offers Some and Solid; a saved `minEv = "Thin"` reads as Some (`QF.ruleOf`, no save change). `C.rowOrder` keeps rank 2 unused.

The old `why` values `limit`, `above`, `profit`, `evidence`, `thin` go: they are gates `price`, `profit`, `evidence` now. "Above resale" is `price` with At most 0.

### 7.2 `QF.verdict(price, f, rule, c, vendor, r)` (**changed**, Data.lua:765)
Builds `o` as today plus `r`, `nosfx = f.name == "?"` (gearFair's grouped case, Data.lua:666-669) and `m = { ready = QF.marketReady(c.house), fresh = Core.snapFresh(snap, c.today), s0, s1 = QF.supplyOf(c.house, f.j and f.j.hk) }`, then `Core.verdict`. Every caller keeps its call; Explore's live re-judge passes the 6th argument.

### 7.3 `C.goodBuyAt(x, rule, o)` (**new**, pure) and `QF.goodBuy(f, rule, c, vendor)` (**changed**, Data.lua:786) -> `g, gate, x`
`C.goodBuyAt(x, rule, o)` -> `g, gate`:
1. `gate = C.stealGate(x)` (x from `C.judgeX(j, nil, {}, o)`: no `p`, `maxPct`, `minProfit`); a gate: `nil, gate`.
2. `g = C.goodBuy(x.V, rule, o)` (unchanged function, now on V); nil: `nil, "profit"`.
3. `o.vendor and g <= C.BAR.vendor * o.vendor`: `nil, "vendor"`. Else `g`.

`QF.goodBuy` is a thin wrapper: no `f.v` -> nil (no line, as today); else it builds `o` as `QF.verdict` does (terms, `vendor`, `m`), `x = Core.judgeX(f.j, nil, {}, o)`, and returns `Core.goodBuyAt(x, rule, o)` plus `x`. The tooltip's Resale line and Price check's "Resale X" words read `x.base` / `x.V` / `x.r` from it and never recompute V.

With no price (the tooltip, Price check with no price typed) the `f` it gets is **`QF.fairAtLow(hk, id, c, fx)`**: `QF.fair` at the cheapest listed copy (`f.rIn.next` of the price-free `f`), so that copy is left out of its own next copy, as Explore and Snipe judge a listing. Without it the next-copy term is the cheapest copy itself: on the real file the steal's tooltip read Resale 2g 90s and Good buy up to 1g 42s while Explore had 4g 89s and 2g 93s. The tooltip's Fair value line stays price-free (the Ledger's Fair now), so it can differ from the fair value R is capped at; when the fair term sets R on this path and that fair value differs from the line, its words say so: "fair value 2g 92s without the cheapest copy" (`f.rIn.lowOut`, 0.4.1).

So Good buy up to = the lower of At most x V and (V after the cut - lost deposit - Min profit), rounded down to silver, and none, with its reason, when any price-free gate fails. The vendor test needs `g`, so it is reported after the price-free gates (the only place the order differs from `C.GATES`).

### 7.4 Callers (no rule code outside `Core.judgeX` / `Core.stealGate` / `Core.verdict` / `Core.goodBuyAt`)
| Caller | Today | After |
|---|---|---|
| `Sniper.judge` (Sniper.lua:173) | `QF.verdict` | unchanged call; the loading override keys off the base (8); rejudge on `QF.onMarket` |
| `Sniper` `recount` (Sniper.lua:117) | `n.priced` counts `f.v` | counts rows with `d.v.V or d.v.r` |
| `Sniper.onItem` arming (Sniper.lua:501) | `QF.verdict(...).star` | unchanged call |
| `PriceUI` `model` (156-157), `dealOf` (174), `targetGood` (212) | `QF.verdict`, `QF.goodBuy` | unchanged calls; `P.good, P.goodGate, P.goodX = QF.goodBuy(...)` |
| Tooltip (Data.lua:979) | `QF.goodBuy` | `good, gate, x = QF.goodBuy(...)` |
| Explore `judgeName` (ExploreUI.lua:180) | `Core.stealGate({...})` | `e.vd = QF.verdict(e.p, f, boxRule, c, vendor)`; `e.x = e.vd.x`; `e.gate0 = Core.stealGate(e.x without maxPct, minProfit)`. **`e.v` stays the numeric fair value** (read by `underFair` 382, `refilter` 525, the strip 1018, `rowTip` 1179). |
| Explore `gateOf` (379) / `refilter` | `Core.stealGate({...})` | `e.gate0 and C.GATE_AT[e.gate0] < C.GATE_AT.price and e.gate0`, else `e.x.maxPct, e.x.minProfit = F.maxPct, F.minProfit; Core.stealGate(e.x)` (e.gate0 nil, the steal case, rejudges with the boxes) |
| Explore `judgeLive` (692) | `Core.resale` + `Core.stealGate({...})` | `r = Core.resale(rIn with next = units[2])`; `jd.vd = QF.verdict(unit, f, boxRule, c, vendor, r)`; `jd.gate = jd.vd.gate` |
| Explore `checkNow` (715) | `QF.verdict` | unchanged |
| Sell | none | none (259) |

### 7.5 Which rule applies (258's "where a search applies")
- **Snipe**: the row's saved search (`QF.ruleOf(s)`), as today.
- **Price check**: the first saved search that would find the item, else the default rule (`model()`, today's behaviour; the header names it).
- **Tooltip**: the default rule (`QF.defaultRule()`); over a Snipe row, that row's search rule (today's behaviour).
- **Explore**: its At most and Min profit boxes (session only; start at the default rule).
**Decision:** "where a search applies" is read as today's mapping above; Price check's matching saved search counts as applying.

---

## 8. Snipe (UI.lua, Sniper.lua)

- **Never hides a row** on its own. A row with `v.gate` stays in the list (rank 3 or 4) with no star; its meta line's reason is the gate's **word** form (14); the detail strip's verdict line its **long** form. "Show left-out (N)" keeps today's meaning only (other suffix, no suffix, yours, outside item levels, stackable, no buyout). The one exception is the user's own choice: the deals filter (`st.filter == "deals"`, UI.lua:1143-1149) still shows starred rows only.
- `reason(d)` (UI.lua:952): stars as today; `v.why` a gate: `QF.gateWords(v.gate, v.x, d.search, "word")` capitalised; `minev`: "Some evidence: you ask Solid" (today's `evidence` words); `noprice`: `QF.fairWhy(f)`; `nosfx`: "Suffix not known yet".
- `metaText` (976): the `Core.crowd` "may be saturated" replacement goes (the `listed` gate says it); the `N listed` badge stays as a warning on any row with 2+ other copies.
- `closest(d)` (1198) and `verdictText(d)` (1327): gate cases from `QF.gateWords(v.gate, v.x, d.search, "long")`: "Not a deal: too many listed: 27 of this item, 3 of this suffix." Star line: "Deal: 41% of resale, about +1g 73s profit after the 5% cut."
- `stateNote` (1262-1267), the "No deals" card: "Closest" still picks from rank-3 rows with `pct` ("Closest: 63% of resale"); with none, it falls back to gate counts in 14.3's words, e.g. "12 with too little data, 3 with too many listed".
- Table heads (UI.lua:1703): "Fair value" -> **"Resale"** (104), "% of fair" -> **"% resale"** (70); their tooltips (HT[1], HT[3], HT[4], HT[5], UI.lua:1699-1702) describe the resale and the sale value. Cell 3 shows `v.V or v.r` (none: "-"); the vchip shows `v.pct` against that base. `vchip` gains a noun argument: Snipe and Explore pass "resale", LedgerUI "fair value"; its tooltip "41% of resale" / "41% of fair value". The star tooltip (1065, "at most N% of fair value") and the editor words (2011, 2368) say "resale" ("Price at most N% of resale (0 = anything under resale)").
- Detail strip: "Resale 4g 89s (fair 6g 10s) · newest sale of this suffix on a similar item". **The ruler stays on fair value**: `Core.ruler(price, f, W)`, its zones, tick, "Fair X" label, typical bracket and `ZONE_TIPS` (334) are unchanged (shared with Price check); the base appears only in the verdict text, the strip line and cell 3.
- Chat line (`tell`): "New deal: <item> at 41% of resale ...".
- Loading rows: never starred, "Loading name...", as today. The loading override in `Sniper.judge` (Sniper.lua:176-177) becomes `rank = (d.v.V or d.v.r) and 3 or 4`, `sort = (d.v.V or d.v.r) and d.v.pct or row.min`, so a rank-3 row always sorts by %.
- Grouped rows (`fx.sfx == "?"` on an item with suffixes): today they are priced at the base value and can star; without a suffix there is no resale (Data.lua:704), so they never star now. `C.verdict` gets `why = "nosfx"`, rank 4, before the gates (`o.nosfx`, set by `QF.verdict`, 7.2), word "suffix not known yet", never "too little data".
- Rows judged before `QF.marketReady`: gate `reading`, word "reading your last scan"; `QF.onMarket` rejudges them.
- Non-gear searches (Recipes, Other, pets) use the same 13 gates with the non-gear facts of 5.2 (`copyCap = max(2, n7)`; no suffix gates apply, `cls` nil). **Decision:** 263 asks for no saturated deal anywhere, and the bars are measured on gear only; 17 item 7 reports how non-gear fares on the real file, and a bar that leaves no non-gear star is reported to the owner, not tuned silently.
- `/qf opt` help (Data.lua:1220): "60% of fair" -> "60% of resale".

## 9. Price check (PriceUI.lua)

- Chip `NN%` = `v.pct` (of resale); band words unchanged; the big chip's tooltip (953) "% of fair value" -> "% of resale".
- `verdictLine()` (276), on `H.line` (386 px at 14 px, about 50 characters at the preview's size): it uses the gate's **word** form, so it fits; the long form goes in `H.lineTip` (below).
  - vendor flip: unchanged.
  - no `f.v`: unchanged.
  - no price typed: `P.good` -> "Resale 4g 89s: good buy up to 2g 93s."; none -> "Resale 4g 89s: no good buy: too many listed." (`P.goodGate` word form, the base from `P.goodX`); no base -> "No good buy: too little data."
  - full star: "Good buy: +1g 73s at resale 4g 89s."
  - a gate: "Not a deal: " .. word .. "." (e.g. "Not a deal: over your 50% limit."); `minev`: today's evidence words; `nosfx` (no suffix picked yet): today's "Fair value X for any suffix: pick one." (286).
- `H.good`: "Good buy up to 2g 93s", or "No good buy: <word>" in `sec` colour; chip tooltip "No price passes: <long words>." (`QF.gateWords(P.goodGate, P.goodX, rule, "long")`).
- `H.lineTip` (330): "The profit if it sells at its resale value, after the 5% cut and the 8 h deposit.", then, for a gate, the long form ("Not a deal: too many listed: 27 of this item, 3 of this suffix."); a cut line still adds its full text, as today.
- Default-rule line (338): "No saved search matches: at most 60% of resale, 1g profit."
- `statusWords` (691): "fair X without it" -> "resale X without it" (X = `P.goodX.base` from `targetGood`'s `QF.goodBuy`).
- **Stays on fair value**: the Fair value block (`fairBlock`), its ruler (`ZONE_TIPS` unchanged; the title, PriceUI.lua:363, always reads "Fair value X", since the ruler is drawn on fair value and Good buy up to has its own line `H.good`), and the Listed block (its chips, the "% of fair" head and the similar-row tips, 623/1202/1244): they describe the market's prices, not the deal.

## 10. The tooltip (Data.lua:940-1001)

- **New** line after Fair value, when `x.r` (`good, gate, x = QF.goodBuy(...)`): `{ "Resale", m(x.base) .. " · " .. termWords }`; termWords as Explore's (`resale: next copy lists at ...`, `newest sale (similar items)` when V < R). Nothing recomputes V here.
- Good buy up to: `good` -> as today; `gate` -> `{ "Good buy up to", "none: " .. QF.gateWords(gate, x, rule, "word") }`; `reading` -> "none yet: reading your last scan". No `f.v`: no line (as today).

---

## 11. Explore steals (ExploreUI.lua)

### 11.1 Which listings (260)
Unchanged: one entry per item + suffix, its cheapest listing by another seller; gear and non-gear except pets; every armor type and weapon role.

### 11.2 Judging
`judgeName` keeps its walk but asks `QF.verdict` (7.4) with the boxes' rule; the entry keeps `e.vd` (the verdict), `e.x`, `e.gate0`, `e.V`, `e.base = e.x.base`, `e.profit = e.vd.profit`, and `e.v` stays the fair value. The vchip passes the noun "resale" (ExploreUI.lua:1402). Price and profit columns are against `e.base`; the column head stays "Resale" and the % column "% of resale". The reason line (termWords, 545) adds the V term: "Resale: newest sale 4g 89s (similar items)" when `V < r`, "Resale: newest sale 4g 89s" when V comes from the own key.

### 11.3 Left out and counts
- `GATE_ORDER` / `GATE_COUNT` (570-575) replaced by `C.GATES` with count words (14.3); `evidence` and `known` add up under "with too little data"; `price` and `profit` under "not cheap against resale".
- Left-out row line 2 (cut at 292 px, ExploreUI.lua:1391): `"Left out: " .. QF.gateWords(e.gate, e.x, rule, "word")`. The long form goes in the row's tooltip (`rowTip`) and the detail strip.
- The `Supply up` badge is **removed**: a steal now passes S-flood (under 1.25x), so none can carry it. `N listed` (1-2 copies), `Good suffix` and `Rare` / `Epic` stay.

### 11.4 Near misses on the "No steals" card
Candidates: left-out entries that pass `reading`, `vendor`, `suffix` and `unknown`, have `V` or `p <= (maxPct > 0 and maxPct or 1) * r`, `profit at base > 0`, **and, when `V` is nil, profit at R >= Min profit** (a listing with no sale must at least be a deal on its resale to be "close"). Order: fewest failing gates (`Core.stealGate(e.x, true)`), then profit at base, highest first, then key. Up to 3, each 2 lines:
```
Arachnidian Bracelets of Holy Wrath · 1g 00s · +3g 49s at resale
   too little data, flooded
```
Line 1 cut with "..." keeping the price and profit; line 2 every failing gate's word form (`QF.gateWords(g, e.x, rule, "word")` once per gate), joined by ", ", duplicates once, cut with "..." at the card's width; the full list is in the line's hover tooltip. On the real file this rule gives 17 item 4's three.

### 11.5 Live re-judge (Check now)
`judgeLive` (7.4): only price, profit and the live next copy are live; every stored fact (evidence, supply, copies, classes) is the pass's. A live price under the snapshot's low keeps `lo1` as floorNow.

---

## 12. Search ideas (261, 263)

### 12.1 Groups (`bucketOf`, 260)
| Quality | Key | Suffix |
|---|---|---|
| Uncommon | `"U." .. pool .. "." .. lo` (armor `4.<sub>` for `TYPE_NAMES` subs; weapons `W.<role>`) | good class only |
| Rare | `"R." .. pool .. "." .. lo`; armor subs outside `TYPE_NAMES` use pool `4.0` | any |
| Epic | `"E.armor"`, `"E.weapons"` | any |
`lo` from `C.reqBand10` (1-9, 10-19 .. 40-49, 50-60). The real file has 98 groups. Cards and Add to Snipe follow (Rare armor of one type: `classes = { { class = 4, sub = sub } }`; Epic armor `{ 4 }`, Epic weapons `{ 2 }`; names "Rare plate 50-60", "Epic armor").

### 12.2 What each group counts (whole pass, in `decode`)
- `L`: the group's snapshot listings (others' and yours) on its keys.
- Seen sales: distinct (key, day, price) `seen` outs in 14 days: `S` (count), `skeys` (keys with one), `sdays` (set of days). `held` = distinct days with any seen sale across all groups.
- `flL`: listings on items with `s0.flooded` (1.5x and 10+).
- `crowdL`: listings on crowded keys: `C.crowdedKey(q, copies, s7)` = `copies >= 5` (q < 3), or `copies >= 5 and copies > 2 * s7` (q >= 3); copies include yours; `s7` the key's distinct 7-day sales.
- Deals `{ d, profit }`: (a) every steal now in the group (`d = d0`, profit at V, under Explore's boxes); (b) per key with 2+ others' listings now, each distinct (day, price) seen sale `p` **read raw** from `Core.salesList(db.sales[house][hk], today)` for the key's group (rule 157's sales under half the key's view **included**: those cheap sales are what a bargain is; `keysOf`'s filtered `outs` would drop them, and the calibration read the raw list), with `p <= 0.60 * floor` and `floor(floor * (1 - cut)) - p >= 1g`, floor = the key's cheapest other listing now (`{ d = sale day, profit = that }`). A lone ask never makes a deal.
- Group supply: shares `sh[d] = (sum of n of the group's items on d) / tot[d]` from `QF.sup`; `ratio0, growth0 = C.groupTrend(sh, d0)`; `ratio1, growth1 = C.groupTrend(sh, d1)` (5.3; nil without `d1`).
- `floorMed`: the median of the group's items' `s0.floorR` (d0 only).
- Your flips and steals now (`U`, `profits`) as v3 (ranking only).

`C.groupTrend(sh, d)` (**new**, pure) -> `ratio, growth`: `prior` = `sh[k]` for `k = d-7..d-1` present; fewer than 4 or `sh[d]` nil: nil. `u = median(prior)`; `ratio = sh[d] / u`; `growth` = mean of `sh[k] / u` for `k = d-2..d` present minus the mean for `k = d-7..d-4` present (nil if either set is empty).

### 12.3 `C.ideaBars(b, mST, needDays)` (**new**, pure) -> `ok, fails`
`needDays = max(2, floor(4/7 * held + 0.5))` (2 today). `mST = sum S / sum L` over all groups (the eligible market: 3.12 per 100 today). `fails` in this order (`L == 0`: sell-through is 0, and the flooded and crowded shares are 0):
| Bar | Fails when |
|---|---|
| `sales` | `S < 10` or `skeys < 8` or `#sdays < needDays` |
| `sellthrough` | `L == 0` or `mST <= 0` or `(S / L) / mST < 1.0` |
| `deals` | `#deals < 2` or distinct deal days `< 2` or `median(deal profits) < 1g` |
| `flooded` | `L > 0` and `flL / L >= 0.25` |
| `supply` | `ratio0 >= 1.25` or `ratio1 >= 1.25` |
| `growing` | `growth0 >= 0.25` or `growth1 >= 0.25` |
| `sliding` | `floorMed < 0.90` |
| `listed` | `L > 0` and `crowdL / L >= 0.50` |
Your flips never make or save a group (the v3 `flips >= 10` paths and the steals-only bar go).

### 12.4 Pick and rank
Passing groups only; `C.ideaScore(b, mST, days)` (score and parts, **no** `shown`) ranks them: uncovered before `In your searches`, then score, then `S`, then key. At most 5; none is allowed (no padding). The `Flooded` card badge goes (no shown card is 25%+ flooded); the card tooltip line "Snipe judges by fair value for now..." goes.

### 12.5 Card lines (v3's 10.4 layout kept)
- Saturation: "supply 1.0x usual · prices at usual" (flooded share only when 10% or more).
- Reason: parts joined by " · ": "65 sales seen on 64 items", "bargains on 3 days, typical 1g 70s", "sells 3.0x as fast as the market", then "12 flips in 7 days" and "2 steals now" when > 0.
- Suffixes: as v3.

### 12.6 Near misses on the "No search ideas" card
All groups with `L >= 20`, ordered by fewest failing bars, then `S`, then key; up to 3, each 2 lines: the card name, then every failing bar's words (14.4) joined by ", ", cut with "..." at 688 px (it never wraps); the full list is in the line's hover tooltip.

### 12.7 Measured
0 of 98 groups pass. First failing bar: seen sales 75, sell-through 5, repeated deals 18. Closest (each fails only `deals`): Leather 20-29 (65 sales on 64 items, 3.0x, 1 bargain on 1 day), Cloth 20-29 (56 on 51, 1.6x, 1 on 1 day), Leather 30-39 (51 on 51, 2.1x, 4 bargains on 1 day). 20 groups with 20+ listings pass every saturation cut.

---

## 13. Sales retention (265)

### 13.1 Rule
`db.sales[house][hk]` keeps every sale of the last **14 days** for each item + suffix (the `g` group). The 10-newest-per-base-item cap (`Core.lua:356`) goes. Format unchanged ("day:price[:group]" joined by ",", oldest first).

### 13.2 The bound
**`C.SALES_BYTES = 560000`** per house, counted as each entry's text plus its comma. With the per-item overhead measured on the real file (about 17 B per item string: 55,203 B saved for 37,336 string bytes over 1,077 items), one house's `db.sales` stays at or under **0.65 MB**, phase 2A's allowance for sales (`V2_PHASE2A_SPEC.md` 9), **while up to about 5,000 items hold sales** (560,000 + 5,000 x 17 = 645,000 B; 4,371 items have history today, so about 634 KB at most). Past about 5,300 items the overhead alone takes it over 0.65 MB (Limit: the bound counts entries, not the per-item overhead). The bound is **per house**: a player who scans both factions' houses can hold about 1.3 MB of sales in all. When a house's tally passes the bound, the oldest days go first, whole days at a time, for every key (never newest data).

### 13.3 Functions
- `C.salesPush(str, today, adds, from)` (**changed**): keeps entries with `d > today - 14` and `d >= (from or 0)`, appends `adds` dated today; no count cap.
- `C.salesBytes(str, byDay)` (**new**): adds each entry's `#text + 1` to `byDay[d]`.
- `C.salesCut(byDay, cap, today)` (**new**) -> `from`: the oldest day `d` such that the sum over `d..today` is `<= cap`; nil when the total is within `cap`. Today's bytes alone over `cap`: `from = today` (Limit: one day of sales can still pass the bound).
- `C.upkeep` (**changed**): after pruning a house's sales, tallies them; with a `from`, prunes again with it.
- `Data.lua` upkeep (`WALKS`, Data.lua:245): each sales step's unit also tallies; when a house's step ends with a `from`, one more step walks that house with it (`{ "sales", house, from }`). Daily, as today.
- `Scan.lua` `commitKey`: unchanged (a day's growth is trimmed at the next daily upkeep).

### 13.4 Migration
None: no format change, `db.v` stays 2. On the owner's file the next daily upkeep keeps every string as it is (all within 14 days and the bound); sales then accumulate past 10 per item. On a fresh install there is nothing to migrate. `C.soldToSales` (old `db.sold`) uses the new push and so keeps all its prices.

### 13.5 Measured on the real copy (`tests/tools/sales_size.lua <saved file>`, **new**: reads only, prints sizes, no names)
| Case | `db.sales` | Saved file |
|---|---|---|
| Today, old rule | 55,203 B (2,328 entries, 1,077 items, 17 at the cap) | 2,790,732 B |
| Today, new rule (same data) | 55,203 B (strings unchanged) | 2,790,732 B |
| 14 days at 12-01's rate (1,556 sales), same keys selling again, old rule | 141,210 B (7,900 entries, 790 items) | 2,876,739 B |
| The same, new rule | 361,091 B (21,784 entries) | 3,096,620 B |
| 14 days, every day's sales on new keys, new rule | 587,234 B (21,784 entries on 11,060 keys) | 3,322,763 B |
| 14 days at twice 12-01's rate, new rule before the bound | 709,887 B (43,568 entries) | 3,445,416 B |
| The same after the bound (11 days kept) | 560,403 B (34,232 entries) | 3,295,932 B |
The tool prints these rows from any saved file (today taken from its newest sale day). `db.sales` is the house's table as saved; the file column swaps it into the whole file. The new-keys row names each key the item key plus `#` and the day, about 6 B longer than a real key (about 66 KB of its 587,234 B), so it overstates that case a little. Today's other parts: snapshot 978,423 B, history 716,886 B (8 days), log 640,225 B. **See 19.1: the whole file passes 3 MB with or without this change.**

### 13.6 Known effect
Gear fair value and the suffix sale ratios see more retained sales (the model is unchanged): more Solid evidence on liquid keys over time. No change on the real file today: every string is already within 14 days, and the 17 base items at the old cap keep what they hold. **Sell drifts too**: its code, words and fair-value model are unchanged (259), but `QF.scanSalePrices` and gear's sale layers read every kept sale, so on liquid items its suggested price can move as more than 10 sales per item are kept. This is the fair-value model seeing more data, not a switch to resale.

---

## 14. Words (`QF.gateWords(gate, x, rule, form)`, **new**, Data.lua)

One gate per call: `gate` a name from `C.GATES`, `x` the judge's facts (`v.x`, `goodBuy`'s third result, `e.x`), `rule` the rule in use (`rule.src = "explore"` for Explore's boxes), `form` "word" or "long". Callers with several gates (the near misses) call it once per gate.

### 14.1 Gate words (`form` = "word" for meta lines, Price check's verdict line, Explore's row line 2, near misses, the tooltip; "long" for Snipe's verdict line, tooltips and the detail strips)
| Gate | word | long |
|---|---|---|
| reading | reading your last scan | reading your last scan: judged when it ends |
| vendor | vendor price | a vendor pays 1g 20s, about this price |
| suffix | bad suffix / average suffix / no good suffix | a bad suffix for plate / an average suffix for plate (Uncommon items need a good one) / no suffix: Uncommon items need a good one |
| unknown | too little suffix data | too little data on this suffix for plate |
| evidence | too little data | by cause, from `x`: no `x.r` -> "no resale value"; `x.rEv` under Some -> "the resale rests on thin data"; else "no sale of this item + suffix, or of this suffix on similar items, in 14 days" (no suffix: "no sale of this item in 14 days") |
| price | Explore: over your At most; a saved search or the default: over your 50% limit | 53% of resale, over your At most 50% / over your 50% limit (At most 0: "above resale") |
| profit | Explore: under your Min profit; a saved search or the default: under your 1g minimum | only +40s profit, under your Min profit 1g / under your 1g minimum |
| known | too little data | too few days of supply history |
| listed | too many listed | too many listed: 27 of this item, 3 of this suffix |
| flooded | flooded | flooded, 1.4x usual supply |
| growing | supply growing | supply growing, 1.8x in 2 days |
| sliding | prices sliding | prices sliding, 12% under usual |
| yours | yours did not sell | yours did not sell this week |
**No scan in the last 3 days** (`x.fresh == false`): `unknown`, `evidence` and `known` all read "no recent scan" / "no scan in the last 3 days". Without a fresh snapshot the suffix classes, the supply memo and gear's fair values are gone, so the missing scan is the one cause; naming "too little suffix data" or "too little data" would send the player looking for data instead of a Scan. `vendor` and `suffix` keep their words (a vendor price and a missing suffix are still true).

267 sits in the shared judge, so Uncommon gear with no suffix never stars in Snipe or Price check either: "No good suffix" there too.

Numbers in long forms come from `x` (the worse of d0 and d1 for flooded, growing, sliding). Pool words as v3 12.3. Explore's box names (At most, Min profit) appear only with `rule.src == "explore"`; Snipe's editor fields are "Price at most" / "Profit at least" and Price check has no boxes, so they get the limit itself.

### 14.2 Snipe and Price check reason words
`minev`: "Some evidence: you ask Solid"; `noprice`: `QF.fairWhy(f)`; `nosfx`: "Suffix not known yet" (Snipe) / today's "for any suffix: pick one" (Price check); `loading`: "Loading name...".

### 14.3 Explore count words (left-out link tooltip, "No steals" card)
vendor "at the vendor price" · suffix "with a bad, average or no suffix" · unknown "with too little suffix data" · evidence + known "with too little data" · price + profit "not cheap against resale" · listed "with too many listed" · flooded "flooded" · growing "with supply growing" · sliding "with prices sliding" · yours "where yours did not sell". Expected today: "520 of 521: 154 at the vendor price, 117 with a bad, average or no suffix, 19 with too little suffix data, 188 with too little data, 42 not cheap against resale". Snipe's "No deals" card uses the same words (UI.lua).

### 14.4 Idea bar words
sales "N sales seen on K items (10 on 8 needed)" or "sales on 1 day (2 needed)" · sellthrough "sells 0.6x as fast as the market" · deals "1 bargain, on 1 day (2 on 2 days needed)" or "bargains worth under 1g" · flooded "21% of its listings flooded" · supply "supply 1.3x usual" · growing "supply growing" · sliding "prices sliding" · listed "68% of listings on crowded items".

### 14.5 Empty cards (ExploreUI.lua:1121-1143)
- **No search ideas yet** (y 128-560): "An idea needs sales on many items of one group, bargains on 2 different days and a calm market. None qualifies in your last scans. Your flips only rank ideas that qualify." then "Closest:" and up to 3 near misses (12.6); none: no "Closest:".
- **No steals, some left out** (y 128-382): today's first sentence with 14.3's counts, " Show the ones left out to see why.", then "Closest:" and up to 3 near misses (11.4). The Rare and Epic line stays when it fits; it goes before a near miss.
- **No steals, only your boxes** and **nothing underpriced**: today's words, kept as they are ("under fair value"): `underFair`, `L.under` and `ruleOnly` (ExploreUI.lua:382, 525) still test the fair value `e.v`, so the words match what the code counts. These cards get no near misses.

---

## 15. Page states and layout

New or changed states (each a preview state, 16.4):
| State | What |
|---|---|
| `snipe_gate_rows` | a search with a star, a grouped row ("Suffix not known yet") and rows failing `evidence`, `listed`, `flooded`, `price`; each meta line ends with its word; heads "Resale" / "% resale" |
| `snipe_gate_long` | the longest long form ("too many listed: 999 of this item, 99 of this suffix", and the evidence long form) in Snipe's verdict line |
| `snipe_reading` | rows before the memo: "reading your last scan" |
| `price_good_resale` | "Good buy: +1g 73s at resale 4g 89s.", Good buy up to |
| `price_gate` | "Not a deal: too many listed.", "No good buy: too many listed"; the line's tooltip holds the long form |
| `price_noprice_gate` | no price typed, a gate: "Resale 4g 89s: no good buy: prices sliding." |
| `price_gate_longest` | the longest word-form line ("Resale 999g 99s: no good buy: too little suffix data."): it fits 386 px at 14 px, or is cut with its whole text in `H.lineTip` (today's rule, PriceUI.lua:327); the preview prints which |
| `explore_steals_none_near` | 3 near misses with the counts sentence |
| `explore_ideas_none_near` | 3 near-miss groups, one failing every bar (line 2 cut with "...") |
| `explore_ideas_v31` | 5 cards with the new reason line, no Flooded badge |
| `explore_left_v31` | left-out rows with each new word form; the longest ("Left out: too little suffix data") fits 292 px |
The tooltip's Resale and Good buy up to lines are not a preview state (the preview draws no GameTooltip); `one_judge_tooltip` (16.2) checks their text.
Room: the near-miss lines fit 688 px at 12 px (line 2 is cut, never wrapped); the steals card holds the sentence (3 lines) + "Closest:" + 6 lines inside y 128-382; the ideas card the same inside 128-560.

---

## 16. Tests

### 16.1 `tests/core_test.lua` (pure; both sides of every boundary)
- `saleEvidence_distinct`: a sweep of 3 identical (day, price) counts 1; two lists each with the same (day, price) count 2; day `from - 1` excluded, `from` included; `newest` the lowest on the newest day; `n7` from `lists[1]` only.
- `verdict_V`: V = min(R, newest), floored to silver; no newest -> gate `evidence`; R thin (rEv Thin) -> `evidence`, never a star whatever `minEv` (Thin, Some); `minEv` Solid with rEv Some -> `minev`; no `why = "thin"` and no rank 2 anywhere; `o.nosfx` -> rank 4 `nosfx` before the gates.
- `judgeX`: `base = V or r`; `profit` only with `p` and V; `slide1` nil when `p <= s1.min`; `C.goodBuyAt` returns `nil, gate` on a gate, `nil, "vendor"` when g <= 1.25 x vendor, and the same g as `C.goodBuy(V, ...)` otherwise.
- `stealGate_order`: one x failing every gate returns each in `C.GATES` order as gates are cleared one by one; `all` returns all 13; **V nil with `all`**: no error, `price` and `profit` absent, every later failing gate present.
- `stealGate_bounds`: vendor 1.25x (fail) / 1.2501x (pass); price `p = 0.60 V` pass / `+1` fail; maxPct 0 -> `p = V` pass / `V + 1` fail; profit `= minProfit` pass / `-1` fail; depth 19 / 20; copies 2 / 3 at cap 2; flood 1.2499 / 1.25 on d0, then on d1 only; growth 1.4999 / 1.5 on each day; slide 0.90 pass / 0.8999 fail on each day; known (`#prior` 3 with n 10 fails; 4 passes; n 9 passes); `fresh` false fails `known`; `yoursBad`; `p` nil skips vendor, price, profit; `maxPct` nil skips price; `ready` false first.
- `hysteresis`: each of flooded, growing, sliding failing on d0 only, on d1 only, on both, on neither; `s1 = {}` (no scanned day before) passes.
- `copies_suffixless`: a `"0"` key with 9 copies and n7 5 -> `listed` (cap 5); 5 copies passes; n7 1 -> cap 2.
- `slide_leaves_out`: `lo1 = p` uses `lo2` (0.82x by lo1 passes at 1.05x by lo2); `p < lo1` uses `lo1`; `p > lo1` uses `lo1`; **a copy listed on both days at the same price is not `sliding` by itself**: `p == s1.min` with `s1.floorR` 0.80 passes, `p > s1.min` with 0.80 fails.
- `supplyDay`: no point on a scanned day -> `{ n = 0, known = true }`; `tot[d]` nil -> `{}`; ratio as `C.supply`; growth nil without d-2; floorR nil with 2 lows, set with 3; `min` returned.
- `growth`, `floorRatio`, `groupTrend` (3 prior -> nil, 4 -> set; growth means; empty halves -> nil).
- `crowdedKey`: q 2 copies 4 / 5; q 3 copies 5 with s7 2 (crowded) / s7 3 (not: 5 > 6 false).
- `ideaBars_bounds`: S 9 / 10; keys 7 / 8; days `needDays - 1` / `needDays` (needDays for held 2, 7, 14 = 2, 4, 8); st 0.999 / 1.0; deals 1 / 2, one day / two days, median 9,999 / 10,000; flooded 0.2499 / 0.25; supply 1.2499 / 1.25 on either day; growth 0.2499 / 0.25 on either day; floor 0.8999 / 0.90; crowd 0.4999 / 0.50; 50 own flips and a 30% flooded share stays failing; `L = 0` with S 20 fails `sellthrough` and passes `flooded` and `listed` (no inf or NaN).
- `ideaScore`: returns no `shown`; score and parts unchanged otherwise.
- `goodBuy_V` through `C.verdict`'s pieces: At most x V vs V after cut - lost - Min profit, lower wins.
- `salesPush_14d`: 25 sales of one group over 14 days all kept; day `today - 14` dropped; `from` drops older days; group text kept; `adds` appended.
- `salesCut`: totals under cap -> nil; over -> the oldest day whose suffix sum fits; today alone over -> today.
- `upkeep_sales_bound`: a house over `SALES_BYTES` loses its oldest days only; under it, strings identical; a second run changes nothing; `db.v` 2.
- Retired: `stealGate` v3 flood-order test, `ideaScore` `shown` cases, the 10-per-item `salesPush` case.

### 16.2 Glue suites
- `glue_explore_test.lua` (its mock world): `explore_v31_steal` (a similar-item sale makes a steal, at q 2 and at q 3 with a suffix; a suffix-less key only by its own sale); `explore_v31_gates` (one entry per gate, each with its left-out word and long words and count words; `e.v` stays the fair number after judging); `explore_v31_gateof` (an entry with `gate0` nil is rejudged with the boxes, no error); `explore_v31_live` (Check now re-judges price and next only; supply and copies stay); `explore_v31_near` (near-miss order: fewest gates, profit, key; 3 at most; candidates rule, including a no-V entry under Min profit at R left out; line 2 cut with its hover text); `explore_v31_ideas` (a group passing every bar shows with 0 flips; a flooded group with 50 flips stays hidden; ranking; at most 5; empty card with 3 near misses; **a seen sale under half the key's view still counts as a bargain**); `explore_waits_market` (no pass until `QF.onMarket`; classes come from `QF.sfc` built by Data's job with Explore never opened). The violations world stays: 0 violations.
- `glue_sniper_ui_test.lua`: `one_judge_snipe` (a row failing `listed` shows no star, stays listed, meta "Too many listed"; a grouped row says "Suffix not known yet", never "too little data"; head words and head tooltips; vchip noun in Snipe and Explore, "fair value" in the Ledger; star tooltip and editor say "resale"; chat "% of resale"; the deals filter hides the failing rows and the "No deals" card falls back to gate counts when no row has a base); `snipe_sort_loading` (a loading row with a base sorts by % among gated rank-3 rows; one without a base is rank 4; `n.priced` counts rows with a base); `snipe_rejudge_market` (rows judged before ready say "reading your last scan", then star after `QF.onMarket`); the Buy arming test re-judges by V.
- `glue_integration_test.lua` (Price check): `one_judge_price` (the same listing gives the same gate, star and profit in Snipe, Price check and Explore; Good buy up to = At most % of V; none with its reason; the matching saved search's rule applies, else the default; the verdict line takes the word form and `H.lineTip` the long one; the ruler title says "Fair value"; words say "over your 50% limit", not "At most"); `one_judge_tooltip` (Resale line from `goodBuy`'s x; Good buy up to none with the word; over a Snipe row its rule).
- `glue_data_scan_test.lua`: `market_memo` (phases after keys at login and after a scan; `QF.sup` keyed by hk with pets; `d1` is the newest scanned day, skipping a day with no scan; 5 ms slices; no unit over 2 ms on the fixture); `keysOf_depth` (depth, lo1, lo2, mineN with yours included).
- `glue_sell_test.lua` (existing): the guard for 259: Sell's suggestion and words are those of fair value with the v3.1 code in place.
- `glue_budget_test.lua` (rewritten): 14 days of two scans a day, every listed item selling every day on new groups (the worst case for the new rule): after every scan the snapshot <= 0.8 MB, after every upkeep `sv_size(db.sales) <= 0.65 MB` and the oldest days are the ones dropped; the whole file (+ PAD) <= 3 MB in this synthetic world; prints the per-day table.
- `glue_fresh_test.lua`: fresh install: no stars anywhere, Snipe rows "too little data" with long "no scan in the last 3 days", tooltip "Good buy up to · none: too little data"; upkeep on a v2 file changes no sales string; a saved search with `minEv = "Thin"` loads and reads as Some.

### 16.3 Mutation gate (each must make the named test fail)
| Where | Mutation | Killed by |
|---|---|---|
| `C.saleEvidence` | dedupe across lists; no dedupe; `>=` -> `>` on `from`; newest = the highest on the newest day; newest = median; `n7` over all lists | `saleEvidence_distinct`, `copies_suffixless` |
| V | `max` in place of `min`; no floor to silver; newest ignored; similar sales used on `"0"`; similar sales refused at q 3 | `verdict_V`, `explore_v31_steal` |
| `C.verdict` | a Thin R starred (hollow or full); `minev` dropped; `nosfx` judged by the gates | `verdict_V`, `one_judge_snipe` |
| `C.judgeX` / `C.goodBuyAt` | `base = r` when V exists; `slide1` kept when `p <= s1.min`; the vendor test dropped or on V | `judgeX`, `slide_leaves_out`, `one_judge_price` |
| `C.stealGate` order | `evidence` after `price`; `known` before `evidence`; `reading` not first; `all` stops at the first; V nil not skipping `price` / `profit` | `stealGate_order` |
| Bars | each constant moved one step (1.25 -> 1.24 / 1.26, 1.5, 0.90, 20 -> 21, 2 -> 3, 4 days, 10 listed, 7 days); `>=` / `<` swapped at each bar; maxPct 0 not treated as 1 | `stealGate_bounds` |
| Hysteresis | d1 ignored for flooded, growing or sliding; `known` on d1; `d1 = d0 - 1` even when that day has no scan | `hysteresis`, `market_memo` |
| S-copies | cap 2 for `"0"` keys; `max` -> `min`; n7 over 14 days; yours not counted | `copies_suffixless`, `keysOf_depth` |
| S-slide | the listing not left out; `lo2` used when `p < lo1`; 2 lows enough | `slide_leaves_out`, `supplyDay` |
| `C.supplyDay` | no point -> unknown; `growth` against d-1; floor against the mean | `supplyDay`, `growth` |
| `C.groupTrend` | 3 prior days enough; growth halves swapped | `groupTrend` |
| `C.ideaBars` | each bar's constant one step either way; deals counted by count not days; flips >= 10 saves a group; `mST` over all gear; the `L == 0` guard dropped; deals (b) read from `keysOf`'s filtered outs | `ideaBars_bounds`, `explore_v31_ideas` |
| `C.crowdedKey` | `>` -> `>=` on `2 * s7`; q 3 treated as Uncommon | `crowdedKey` |
| Pick | more than 5; padding; covered not last; Flooded badge back | `explore_v31_ideas` |
| Near misses | order by profit first; vendor/suffix candidates; more than 3; the no-V Min profit condition dropped | `explore_v31_near` |
| One judge | Snipe or Price check judging by `f.v`; the tooltip's Good buy up to without gates; Price check using the default rule with a matching search; a failing Snipe row moved to `st.left`; the Snipe loading override keyed off `f.v` | `one_judge_snipe`, `snipe_sort_loading`, `one_judge_price`, `one_judge_tooltip` |
| `QF.goodBuy` | the vendor test dropped; gate or x not returned | `one_judge_price`, `one_judge_tooltip` |
| `QF.gateWords` | a gate mapped to another gate's words; d0 used where the worse of d0 and d1 is wanted; Explore's box names in a saved search's words; the evidence long form not by cause | `explore_v31_gates`, `one_judge_price` |
| Price check `verdictLine` | the long form on `H.line`; the `minev` branch, the no-price gate line or the `nosfx` line dropped | `one_judge_price` |
| vchip nouns | Explore or the Ledger with the wrong noun | `one_judge_snipe` |
| Sell (259) | Sell's suggestion reads `f.r` or V | `glue_sell_test.lua` |
| Market memo | built only by Explore; no rejudge on `QF.onMarket`; pets dropped | `explore_waits_market`, `snipe_rejudge_market`, `market_memo` |
| Sales | a count cap left; 15 days kept; trim drops newest days; trim per key not per day; upkeep second step missing | `salesPush_14d`, `salesCut`, `upkeep_sales_bound`, `glue_budget_test` |

### 16.4 Layout preview (`tests/layout_preview.lua`) and lint at every Size
- `M.GetEffectiveScale` returns the product of `__scale` up the parent chain; geometry resolution multiplies every offset and size by the frame's scale relative to UIParent; text widths scale with it.
- `state(name, drive)` renders each state at every Size in `Core.SIZES` (1, 1.15, 1.3) by `SetScale` on the panel, writing `name`, `name@115`, `name@130`; the lint runs on each and also flags any panel part outside **the addon's own room**: the screen height the addon fits Sizes against (`SCREEN_H` = 1200, layout_preview.lua:16, and `Core.sizes(room)`, Core.lua:1080; a Size that `Core.sizes` says does not fit is not rendered docked), not the 1600 x 800 viewport (docked at y 104, Size 1.3 runs to about y 954, inside 1200).
- Size is one uniform `SetScale` on the panel, so text fit is the same at every Size: **fit is checked at 100%**; the @115 and @130 renders check placement and room only.
- New states: 15's list. Changed: every Snipe, Price check and Explore state whose words change (they are re-rendered, not renamed). `explore_idea_flooded_reason` is removed. Lint: only today's accepted `panel>tabBar` lines, at every Size.

---

## 17. Real-data check (outside the repository)

A script kept with the owner's working notes, not in the repository, loads the built addon in the glue test world over a copy of the saved file (house F) and prints, with item names only:
1. world violations (must be 0);
2. Steals: count and each: name, suffix, price, V, R and its term, % of V, profit, the evidence path (own key / similar items), copies, depth, d0 and d1 supply numbers. **Expected: 1, Wanderer's Cloak of Holy Wrath** (4.4);
3. left-out counts by first gate, and the count words (14.3, expected line there);
4. the steals near misses (expected: Arachnidian Bracelets of Holy Wrath: too little data, flooded; Marsh Chain of Agility: under your Min profit, too many listed; Heavy Lamellar Pauldrons of the Knight: over your At most, under your Min profit, too many listed);
5. ideas: count (**expected 0**), first-failing-bar counts (12.7), the 3 near-miss groups with their words (expected Leather 20-29, Cloth 20-29, Leather 30-39, each "bargains" only);
6. per-type yields: armor type or weapon role x quality: listings underpriced / past the static gates / shown, with the first gate counts (expected: cloth Uncommon 115 / 71 / 1, every other type 0 shown);
7. Snipe on the Plate search's last results and Price check on the steal: the same gate and V as Explore; then Snipe on one non-gear search (Recipes or Other) and the tooltip on one pet and one recipe: rows, stars and the count of each first gate. Non-gear bars are not calibrated (8): a gate that leaves no non-gear star is reported to the owner;
8. timing with `debugprofilestop` replaced by `os.clock() * 1000`: the market phases (frames, total ms, longest frame, largest unit), a fresh Explore pass (the same), one refilter (ms), Snipe `judge` per row (mean ms over 50 rows). Every frame within the 5 ms budget except single machine stalls, as v3 15.5; no unit over 2 ms.
A different result is explained in the report (which fact moved it), never forced. Known source of drift: the script's day is the snapshot's day; the addon's evidence window is the calendar day (they match on the copy).

---

## 18. Docs

### 18.1 `README.md`
- Snipe (40-48): "Columns: Item, Price, Resale, % resale, Profit." The star sentence: "a **full star** passes your rule and every check below; a row that fails says why in place of the star (too little data, too many listed, flooded, ...)"; the hollow-star sentence goes. The saturation sentence about `N listed` stays as a badge. Editor bullet (48): "Price at most N% of resale (0 = anything under resale)", "Evidence at least (Some or Solid)". First search (29): "60% of resale, 1g profit, Some evidence".
- Explore (50-58): Steals "judged against its **sale value**: the lower of its resale value and its newest real sale (yours or seen) of this item + suffix, or of this suffix on similar items (items with no suffix: this item only), in 14 days. No sale: left out, too little data." Left out: add "too many listed (20 or more of the item, or more than 2 of this item + suffix), flooded (1.25x usual supply), supply growing (1.5x in 2 days), prices sliding (10% under usual), yours did not sell this week; flooded, supply growing and prices sliding are each checked on the last scan's day and the scanned day before". Search ideas: "groups with sales seen on 8+ items, selling at least as fast as the market, bargains on 2+ days and no sign of saturation; your flips only rank them. None is shown when none qualifies, with the closest groups and why."
- Price check (61): verdict line examples by resale; Good buy up to "or why there is none".
- Fair value (92): "One model is used everywhere ... Snipe, Price check, Explore and the tooltip judge deals against the sale value (below); Sell and the Ledger show fair value, and the price ruler stays on fair value." Evidence (100): Thin is no longer enough for a star. Everything else (102): "sales seen at scans (14 days)" (the "10 newest" goes).
- Deal maths (104-116): rows "% of resale = price / sale value"; "Profit: sale value after the AH cut - lost deposit - price"; "Good buy up to: the lower of (your % limit x sale value) and (sale value after the cut - lost deposit - your minimum profit), rounded down to silver; none, with the reason, when any check fails". The full-star paragraph (114) lists the checks in gate order and says the default rule is "60% of resale, 1g profit, Some evidence". The Saturation paragraph is replaced by the bars in plain words, including "with no scan in the last 3 days nothing gets a star".
- Tooltip (118-131): new row "Resale | the sale value and where it comes from"; Good buy up to "or `none: <reason>`".
- Saved data (193-199): "Sales seen are kept 14 days per item + suffix, trimmed to about 0.65 MB per auction house at each daily upkeep (a day's new sales add to it until the next); the oldest days go first."
- No other "of fair" wording on a deal stays: the star tooltip, Snipe's "No deals" card, the head tooltips, Price check's big chip, Explore's vchip and `/qf opt` help say "resale" (8, 9, 11.2). The ruler, the Fair value and Listed blocks, Sell and the Ledger keep "fair value".

### 18.2 `QuickFlips/README.txt`
Line 10: "- adds Fair value, Resale and Good buy up to lines to item tooltips,"; Snipe bullet: "stars the listings priced well under what they resell for, and says why the others are not deals,"; Explore bullet (13-14): "Explore: steals in your whole last scan, backed by a real sale and checked for saturation, to buy right there, and search ideas to add to Snipe,".

### 18.3 `CHANGELOG.md` 0.4.0 (rewrite the section's bullets; same version and date)
- Steals: "judged against what they resell for and the newest real sale of that item + suffix (or that suffix on similar items), in 14 days; with no sale, a steal is left out as too little data." and the saturation sentence: "too many listed, flooded, supply growing, prices sliding, or your own copy did not sell this week; flooded, supply growing and prices sliding are each checked on the last scan's day and the scanned day before."
- Search ideas: "groups that sell across many items, at least as fast as the market, with bargains on 2+ days and no saturation; your flips only rank them. When none qualifies, the closest groups show with why."
- New bullet: "One judge: Snipe stars, Price check and the tooltip's Good buy up to now use the same checks as Explore. A listing that fails says why instead of getting a star; Sell still prices by fair value."
- New bullet: "Sales seen are kept for 14 days per item + suffix (was the 10 newest per item). Sell's model is unchanged, but it now sees those extra sales, so its suggestion on busy items can move a little."
- New bullet: "No more hollow stars: a deal on thin evidence is not a deal (Evidence at least offers Some and Solid; a search set to Thin reads as Some)."
- The Flooded-warning wording in the ideas bullet goes.

### 18.4 `docs/V31_TEST.md` (new; "Where | Do this | Looks right if")
1. Login, AH open: Snipe rows say "reading your last scan" for a moment, then star; Price check and the tooltip say "reading your last scan" for that moment too, and again just after a scan; nothing in chat; no lag.
2. Snipe, a saved search: failing rows stay listed with no star and a plain reason; heads Resale / % resale (hover: they speak of resale); a starred row's detail strip shows "Resale X (fair Y)"; the ruler under it still shows fair value. Deals filter on: only starred rows (the one filter that hides rows).
3. Click a failing row: the verdict line's long reason; Buy behaves as before.
4. Snipe editor: "Price at most N% of resale", Evidence at least offers Some and Solid only.
5. Price check: the steal from Explore gives the same verdict and profit; type a price over your limit: "Not a deal: over your 60% limit." (hover the line for "N% of resale, over your 60% limit"); no price: "Resale X: good buy up to Y" or "no good buy: <reason>".
6. Tooltip over the same item in bags: Resale line; Good buy up to matches Price check with no price typed under the default rule (both judge the cheapest listed copy, 7.3); for the Explore steal both say Good buy up to 2g 93s (Explore's steal at 2g 91s is under it) and Resale 4g 89s, as Explore's Resale column does; over a Snipe row, its search's numbers.
7. Explore Steals: expected 1 (Wanderer's Cloak of Holy Wrath on today's data); its reason line names the newest sale; Show the ones left out: each new reason appears somewhere (short on the row, long on hover).
8. Set At most to 30: no steals. If any underpriced listing is still left out by a check, the card gives the counts and up to 3 closest with reasons; if only the boxes keep listings out, it says "N listings under fair value, none at At most 30% ...: lower them to see more." (no closest).
9. Search ideas: "No search ideas yet" with 3 closest groups and why (expected on today's data); after more scan days, cards may appear: none flooded.
10. Ledger: still "fair value" on its chips.
11. Sell: same words and fair-value model, no resale anywhere; on busy items the suggestion may move a little as more sales are kept (13.6).
12. Do not scan for 3 days (or use a copy of the saved file with an old scan): nothing stars in Snipe, Price check or the tooltip; rows say "No recent scan" (hover "no scan in the last 3 days"), or an earlier reason such as "Vendor price" or "No good suffix"; the tooltip says "none: no recent scan". Scan once: stars return.
13. Sizes 100, 115, 130%: nothing overlaps or spills in any tab.
14. `/qf stats` after a day: sales grow past 10 per item; the file size line is printed.

### 18.5 `docs/GLUE_SPEC.md`
The Explore bullets: the job reads `QF.sup` / `QF.sfc` from Data's market phases; judge through `QF.verdict`. The Data bullet: the market phases and `QF.onMarket`.

---

## 19. Decisions and open questions

### 19.1 Open question (the ledger and calibration cannot settle it)
**The saved file passes 3 MB.** Measured today: 2,790,732 B with 8 history days; the snapshot alone is 978,423 B (phase 2A assumed 0.55-0.80 MB) and the log 640,225 B. History at 14 days adds about 0.6 MB; sales at 14 days add about 0.3-0.6 MB (13.5; the bound caps it). The file will be about 3.4-3.8 MB at steady state with or without 265. The game has no hard limit at 3 MB (it is ledger 163's target), but load and save time grow with it. Levers: `keepDays` (history days), a log trim, a smaller sales bound (`C.SALES_BYTES`), or raise the target. `keepDays` has a floor: S-known and the d1 supply ratio need 4 prior days (up to d0-8 .. d0-2) and the floor ratio 3 lows, so `keepDays` under 9 turns liquid items into "too little data" everywhere. This spec keeps sales within phase 2A's 0.65 MB share and changes nothing else.

**Second open question: no stars without a recent scan.** Gate `known` fails when the house has no full scan of the last 3 days, so **Snipe gives no stars at all until you scan, and none again 3 days after your last scan**; Price check and the tooltip likewise show no Good buy up to. Snipe's own live searches do not count, because they do not cover the whole market. This follows from 263 (saturation must be judgeable) and from 266 (seen sales come only from scans), but the ledger did not decide it, and it is a large change to today's Snipe. The spec builds it (19.2); the other choice is to judge Snipe and the tooltip without the saturation bars when there is no recent scan, showing "no recent scan: saturation not checked" as a warning beside the star.

### 19.2 Decisions
- Rule source per tab: 7.5.
- A vendor flip with the search's "also flag vendor flips" still stars before the gates (it does not rest on resale).
- R's evidence must be Some or better (4.1): there is no hollow star; Evidence at least offers Some and Solid, a saved Thin reads as Some; Solid asked, Some held -> no star, "Some evidence: you ask Solid".
- Without a scan in the last 3 days nothing stars anywhere (`known`): S-known says saturation must be judgeable. Put to the owner in 19.1.
- Grouped Snipe rows (suffix not known) never star and say "Suffix not known yet" (8): without a suffix there is no resale.
- Non-gear (recipes, pets, other) gets the same 13 gates, uncalibrated; 17 item 7 reports it (8).
- The rulers, the Fair value and Listed blocks stay on fair value; only deal words say resale (8, 9).
- Ideas' deals (a) use Explore's boxes, so ideas follow the boxes as steals do.
- `Supply up` and the ideas `Flooded` badge are removed: no shown row or card can carry them.
- Near misses: 3 per card, by fewest failing checks (11.4, 12.6).

---

## 20. Review resolutions

Two reviews of this spec: A (the data and rules re-derived on the real file) and B (the spec against the code it names). Every finding is fixed; none is rejected.

| # | Finding | Resolution | Where |
|---|---|---|---|
| A1 | Deals (b) read the filtered outs, so rule-157 sales (the cheap ones) were dropped and ideas could almost never qualify | Fixed: deals (b) read `Core.salesList` raw for the key's group, rule-157 sales included; test that a sale under half the view counts as a bargain | 12.2, 16.2, 16.3 |
| A2 | The hollow star was unreachable (gate `evidence` fails every Thin R first) | Fixed by choice (a): no hollow star; Thin R is "too little data" everywhere (as v3 Explore); Evidence at least offers Some / Solid, a saved Thin reads as Some; thin link, words, preview and tests removed | 4.1, 7.1, 8, 9, 14.2, 15, 16, 18, 19.2 |
| A3 | S-slide left the copy out on d0 only; on d1 the copy can be that day's low | Fixed: `slide1 = nil` when `p <= s1.min`; test for a copy listed on both days at one price | 5.4, 6.1, 16.1, 16.3 |
| A4 | The expected near misses did not follow 11.4's candidate rule | Fixed: no-V candidates need profit at R >= Min profit, which gives 17 item 4's three | 11.4, 16.2, 16.3 |
| A5 | `all` mode compared price / profit with a nil V | Fixed: V nil skips `price` and `profit`; `stealGate_order` case with V nil and `all` | 6.1, 16.1, 16.3 |
| A6 | Rare / Epic were limited to their own key, which 266 does not say | Fixed: the similar-item path holds at every quality for suffixed keys; `"0"` stays own-key (no yield change today: 0 such sales) | 4.1, 4.3, 4.4, 16, 18.1 |
| A7 | A day with no scan silently dropped the hysteresis | Fixed: `d1` = the newest scanned day before `d0`; `supplyDay` tells "no scan" (`{}`) from "nothing listed" | 5.3, 5.4, 6.1, 12.2, 16 |
| A8 | Idea bars had no `L > 0` guard (inf / NaN passed) | Fixed: `L == 0` fails sell-through, flooded and crowded shares are 0; boundary test | 12.3, 16.1, 16.3 |
| A9 | The 0.65 MB claim held only per house and up to about 5,300 items; `keepDays` floor unstated | Fixed: stated per house, up to about 5,000 items with sales, both houses about 1.3 MB; `keepDays` floor of 9 in 19.1 | 13.2, 19.1 |
| A10 | "No scan in 3 days: no stars anywhere" understated a large Snipe change | Fixed: the effect is spelled out and put to the owner as an open question with the alternative; checklist step added | 19.1, 19.2, 18.4 |
| B1 | V, x and the vendor bar were rebuilt in Data.lua | Fixed: pure `C.judgeX` builds x (V, base, slide0/1) and `C.goodBuyAt` judges Good buy up to; `QF.goodBuy` is a wrapper returning `g, gate, x`; the tooltip and Price check read `x` | 3, 7.1, 7.3, 7.4, 9, 10 |
| B2 | `QF.gateWords(v, rule, form)` could not serve goodBuy callers or several gates | Fixed: `QF.gateWords(gate, x, rule, form)`, called once per gate by the near misses | 14, 8, 9, 10, 11 |
| B3 | `e.v` already holds Explore's fair value | Fixed: the verdict is `e.vd`; `e.v` stays fair; its readers listed | 7.4, 11.2, 16.2 |
| B4 | Long forms did not fit Price check's line (386 px) or Explore's line 2 (292 px) | Fixed: word form on those lines, long form in `H.lineTip` / the row tooltip and strip; longest-line preview states | 9, 11.3, 14.1, 15 |
| B5 | The shared ruler was specified two ways | Fixed: both rulers stay on fair value (zones, tick, bracket, `ZONE_TIPS`); Price check's title always "Fair value X"; the base is in the deal words only | 3, 8, 9, 19.2 |
| B6 | Lint against the 800 px viewport would flag every Size 1.3 state; the tooltip cannot render | Fixed: lint against `SCREEN_H` / `Core.sizes`; fit checked at 100%, other Sizes for placement; `tooltip_resale` dropped, covered by `one_judge_tooltip` | 15, 16.4 |
| B7 | Snipe's loading override and `recount` still keyed off `f.v` | Fixed: both key off the base; `snipe_sort_loading` test and mutation | 7.4, 8, 16 |
| B8 | Grouped rows would get a false "too little data" | Fixed: `why = "nosfx"` before the gates, "Suffix not known yet"; today's behaviour described correctly | 7.1, 7.2, 8, 9, 14.2, 15, 16 |
| B9 | Non-gear searches get gear-calibrated bars unmeasured | Fixed: stated as a Decision; real-data check item 7 reports non-gear by gate | 8, 17, 19.2 |
| B10 | Leftover "of fair" wording | Fixed: each listed with its new words, or stated as staying on fair (ruler, Listed block, Ledger) | 8, 9, 11.2, 18.1 |
| B11 | Gate words used Explore's box names in Snipe and Price check | Fixed: words depend on the rule (`rule.src`); "Uncommon items need a good one" | 14.1 |
| B12 | The evidence long form was true for one cause in three | Fixed: worded by cause (no resale / thin resale / no sale) | 14.1, 16.3 |
| B13 | Checklist step 7 contradicted the boxes-only card | Fixed: step 8 now expects either card as the code counts them; the boxes-only card keeps "under fair value", matching `underFair` | 14.5, 18.4 |
| B14 | `gateOf` pseudo-code compared nil | Fixed: `e.gate0 and ...`; `explore_v31_gateof` test | 7.4, 16.2 |
| B15 | Idea near-miss line 2 could run past 688 px | Fixed: cut with "..." (never wraps), full text on hover; worst case in `explore_ideas_none_near` | 11.4, 12.6, 15 |
| B16 | The deals filter hides rows; "No deals" named no reason when no row had a base | Fixed: the filter is the stated exception; `stateNote` falls back to gate counts | 8, 16.2 |
| B17 | Mutation rows missing (gateWords, Price check branches, st.left, vchip nouns, Sell) | Fixed: rows added; `glue_sell_test.lua` named as the 259 guard | 16.2, 16.3 |
| B18 | Checklist missed stale scan, reading states, editor, Ledger; Sell drift unmentioned | Fixed: steps added; step 11 reworded; drift in 13.6 and the CHANGELOG | 13.6, 18.3, 18.4 |
