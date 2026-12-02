# QuickFlips Explore v3.1 and one judge (build spec)

Status: written 2026-12-02 for ledger items 258 and 260-266. Item 259 (Sell keeps fair value) is a constraint: Sell is not touched. The bars are the settled v3.1 calibration, with item 266 replacing its evidence rule (262): **1 real sale is enough**. Every number below was measured on a copy of the owner's saved file (house F: snapshot 12-02 06:21, 10,038 judged entries, 8 history days, 2 days of seen sales). Code citations are `file:line` at HEAD `3f46b6d`. "**new**" marks anything that does not exist yet. "Decision:" lines are choices this spec makes where the ledger is silent; the owner can override them.

**What changes, in one paragraph.** A steal must rest on at least one real sale in 14 days, and its price and profit are judged against the sale value V = min(resale, newest such sale). Seven saturation bars leave out anything listed too deep, flooded, growing, sliding or failing for you, each held on today and yesterday. Search ideas come from market data alone and must pass a saturation cut; your flips only rank them. Snipe, Price check and the tooltip use the **same judge** as Explore (one pure function), so a star, a Good buy up to and an Explore steal always agree. Failing rows are never hidden: they say why in plain words. Sales are kept 14 days per item + suffix under a byte bound.

---

## 1. Hard rules (unchanged; every suite checks them)

- **P13:** a restricted call (`PlaceBid`, `PostItem`, `CancelAuction`, `StartCommoditiesPurchase`, `ConfirmPostItem`) sits alone in its button's OnClick with only pure reads; bookkeeping goes in PostClick; never pcall it. One click or key press = at most one server request or AH action. Nothing here adds a request.
- No hooks on `C_AuctionHouse` or `AuctionHouseFrame`; Blizzard frames untouched; no new globals; no named frames. No Auctionator code, API or data.
- Whole-scan work is time-sliced (5 ms per frame); no unit over 2 ms on the real file.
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
| `Core.lua` | **new** `C.BAR`, `C.IDEA`, `C.GATES`, `C.GATE_AT`, `C.saleEvidence`, `C.growth`, `C.floorRatio`, `C.supplyDay`, `C.groupTrend`, `C.crowdedKey`, `C.ideaBars`, `C.salesBytes`, `C.salesCut`, `C.SALES_BYTES`. **Changed** `C.stealGate` (gates, order, `all`), `C.verdict` (judges by V through `C.stealGate`), `C.ideaScore` (no `shown`), `C.salesPush` (14 days per item + suffix, optional `from`), `C.upkeep` (byte bound). `C.goodBuy`, `C.profit`, `C.resale`, `C.supply`, `C.sfxClass` unchanged. |
| `Data.lua` | `keysOf` adds `depth`, `lo1`, `lo2`, `mineN`; `gearFair` and the non-gear branch of `QF.fair` add `f.j` (5.2); `QF.verdict` gains the market facts and an optional live resale; `QF.goodBuy` returns `g, gate`; **new** `QF.gateWords`; the login job gains the market phases moved from Explore (5.3) and the sales byte trim (13); the tooltip block (10). |
| `ExploreUI.lua` | Job phases `classes`, `classify`, `supply` move out (5.3); `flood`, `X.sup`, `X.tot` go (it reads `QF.sup`); `judgeName`, `gateOf`, `refilter`, `judgeLive` judge through `QF.verdict` / `Core.stealGate(e.x)`; the ideas pick is rewritten (12); new left-out words and near misses on the empty cards (11.4, 14). |
| `Sniper.lua` | `judge` unchanged in shape (it already calls `QF.verdict`); rejudges on `QF.onMarket`; the chat line says "% of resale". |
| `UI.lua` | Snipe's reason, meta, verdict and closest words come from `QF.gateWords`; heads "Resale" / "% resale"; the star cell is empty on failing rows; the vchip takes a noun (8). |
| `PriceUI.lua` | Verdict line, chip, Good buy up to and the live words judge by resale (9). |
| `Scan.lua` | `commitKey`'s `Core.salesPush` call unchanged (the new rule is inside it). |
| `SellUI.lua`, `Mail.lua`, `Ledger.lua`, `LedgerUI.lua` | Unchanged (LedgerUI keeps "fair value" through the vchip's noun). |
| `tests/` | `core_test.lua`, `glue_explore_test.lua`, `glue_sniper_ui_test.lua`, `glue_integration_test.lua`, `glue_budget_test.lua`, `glue_fresh_test.lua`, `layout_preview.lua`; **new** `tests/tools/sales_size.lua` (13.4). |
| Docs | this spec; **new** `docs/V31_TEST.md` (18.4); `README.md`, `QuickFlips/README.txt`, `CHANGELOG.md` 0.4.0 (18.1-18.3); `docs/GLUE_SPEC.md` Explore bullets (18.5). |

---

## 4. Evidence and the sale value V (266)

### 4.1 The rule
A listing has evidence when **at least 1 real sale** happened in the last **14 days** (days `today - 13 .. today`) of:
- this item + suffix (its own key), seen at your scans or sold by you; or
- **the same suffix on a similar item** (gearFair's similar items: same armor type or weapon type, slot and quality, within the Similar-items level window of the rule in use), seen or yours. **Not** for Rare or Epic (q >= 3) and **not** for a suffix-less key (`"0"`, which is all of the item): those use their own key only.

A sale is one distinct (day, price) pair per key: a sweep of identical sales on one day counts once. Seen sales exclude rule 157's snipes (under half the view), as `keysOf` does today. Pets and other non-gear use their own sales only: `db.sales[house][hk]` (seen) plus your sold outcomes.

**Sale value** `V = floorSilver(min(R, newest))`, where R is the resale value (`C.resale`, unchanged) and `newest` is the lowest price on the newest day among all qualifying sales (own key and similar items together). No R, R's evidence under Some (`f.rEv`), or no qualifying sale: no V, gate `evidence`, words "too little data".

Price and profit are judged against V: price <= At most x V (At most 0 = at most V itself), profit at V (`Core.profit(price, V, o)`, the 5% / 15% cut and the lost deposit) >= Min profit.

### 4.2 `C.saleEvidence(lists, from, from7)` (**new**, pure) -> `n, newest, n7`
`lists` = array of `outs` arrays (`keysOf`'s `k.outs`: `{ out, t, ask }`). Counts outs with `out == "seen"` or `"sold"` and `floor(t / 86400) >= from`, distinct by (day, ask) **within each list** (a similar item's sale at the same day and price as yours is another sale). `n` = the count over all lists; `newest` = the lowest ask on the newest day over all lists (nil when n = 0); `n7` = the distinct count **of `lists[1]` only** (the own key) with day >= `from7`.

### 4.3 Where it is called
In `gearFair` (Data.lua:659), after `f.rIn` / `f.r` / `f.rEv` (Data.lua:723-726): `lists = { own.keys[s].outs }`, plus `items[i][s].outs` for every similar item `i >= 2` when `s ~= "0"` and `fx.q < 3`. In the non-gear branch (Data.lua:752): one list built from `Core.salesList(db.sales[house][hk], today)` (each as `{ out = "seen", t = d * 86400, ask = p }`) and `c.outs` sold entries of the item. `from = today - 13`, `from7 = today - 6`.

### 4.4 Measured (house F, default rule 60% / 1g)
- Of 521 underpriced listings: vendor 154, suffix 116, unknown 19, **too little data 189**, price 40, profit 2, **shown 1**.
- The one steal: **Wanderer's Cloak of Holy Wrath** (cloth, Uncommon, level 48) at 2g 91s; R 4g 89s (term `sim`); no sale of its own key, 1 sale of "of Holy Wrath" on 1 similar item; V 4g 89s; 9 listed, 1 copy; supply too thin to judge (calm); growth 0.46 / 0.22; floor 1.05 / 1.09.
- 12 eligible keys have 3+ distinct own-key sales; none is at <= 60% of its V. That is why the calibration's E-item rule (3 sales) gave 0 and 266 gives 1.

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
- **New** `QF.supplyOf(house, hk)` -> `s0, s1`: `C.supplyDay(series, tot, d0)` and `(…, d0 - 1)`, memoized per memo; nil, nil with `none`.
- **New** hook list `QF.onMarket` (as `QF.onScanDone`): fired when the `supply` phase ends. Sniper rejudges (`rejudge(QF.snipe.all, true)`), Price check repaints (`live()`), Explore starts its pass.
- **New** `QF.needMarket()`: true while the phases have not run for this snapshot (the tooltip and Price check use it to say "reading your last scan").

### 5.4 `C.supplyDay(series, tot, d)` (**new**, pure) -> `{ n, ratio, flooded, usual, growth, floorR, lows, known }`
- `p = series[d]`; none: return `{ n = 0, known = true }` (nothing listed: nothing to saturate).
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
`x = { ready, p, r, rEv, V, profit, cls, q, vendor, maxPct, minProfit, fresh, s0, s1, slide0, depth, copies, copyCap, yoursBad }`. `p` may be nil (Good buy up to, the tooltip): then `vendor`, `price` and `profit` are skipped. `maxPct` nil skips `price`; `minProfit` nil skips `profit` (Explore's box-free `gate0`).

| # | Gate | Fails when | Bar |
|---|---|---|---|
| 1 | `reading` | `ready == false` | the memo is building (5.3) |
| 2 | `vendor` | `vendor and p <= 1.25 * vendor` | v3 |
| 3 | `suffix` | `cls == "horrible"`, or `q < 3 and cls == "mid"` | v3 |
| 4 | `unknown` | `q < 3 and cls == "unknown"` | v3 |
| 5 | `evidence` | `not r or rEv` under Some `or not V` | 4.1 |
| 6 | `price` | `p > (maxPct > 0 and maxPct or 1) * V` | the rule |
| 7 | `profit` | `profit < minProfit` (profit at V) | the rule |
| 8 | `known` | `not fresh` (no snapshot of the last 3 days) or `not s0.known` | S-known |
| 9 | `listed` | `depth >= 20` or `copies > copyCap` | S-depth, S-copies |
| 10 | `flooded` | `s0.ratio >= 1.25` or `s1.ratio >= 1.25` | S-flood |
| 11 | `growing` | `s0.growth >= 1.5` or `s1.growth >= 1.5` | S-growth |
| 12 | `sliding` | `slide0 < 0.90` or `s1.floorR < 0.90` | S-slide |
| 13 | `yours` | `yoursBad` | S-own |

A nil measure passes its bar (too few days to compute it; `known` is what refuses unjudgeable supply). Boundaries are exact: 1.25 fails, 1.2499 passes; 1.5 fails; 0.90 passes, 0.8999 fails; depth 20 fails, 19 passes; copies 2 pass, 3 fail (copyCap 2).

**Hysteresis**: `flooded`, `growing` and `sliding` must hold on today's snapshot day `d0` **and** `d0 - 1`. `known` is d0 only. `d0` is the day of the house's fresh snapshot, not the calendar day.

**S-slide leaves the listing out**: `slide0 = C.floorRatio(floorNow, s0.lows)` with `floorNow = (p and p == lo1) and lo2 or lo1` (the item's low now without this one copy; a live price under the snapshot's low is not in it, so `lo1` stays). `p` nil: `lo1`. On `d0 - 1` the day's own `min` is used (`s1.floorR`).

**No exceptions**: v3's "a flooded idea shows with 10 own flips" is removed (12.3); no gate has an override.

### 6.2 Gate counts on the real file (each bar alone, among the 232 listings past vendor, suffix, unknown and no-resale)
too little data 189 · price 40 · profit 41 · too many listed 186 · flooded 144 · supply growing 79 · prices sliding 45. 217 of the 232 fail at least one saturation bar.

---

## 7. One judge (258)

### 7.1 `C.verdict(price, f, rule, o)` (**changed**, pure)
`o = { cut, deposit, str, vendor, r, m }`: `r` an optional live resale (Explore's Check now), `m = { ready, fresh, s0, s1 }` the market facts. Steps:
1. `v.flip = vendor and vendor > price`; `v.flipProfit`; `v.lost = lostDeposit(o)` (as today).
2. `j = f.j or {}`; `r = o.r or j.r`; `V = r and j.newest and C.floorSilver(math.min(r, j.newest))`; `v.r, v.V = r, V`; `base = V or r`.
3. With `base`: `v.pct, v.band = C.band(price, base)`; `v.profit = C.profit(price, base, o)`.
4. `x` = `j`'s fields + `{ p = price, r = r, V = V, profit = v.profit (when V), vendor = o.vendor, maxPct = rule.maxPct or 0, minProfit = rule.minProfit or 0, ready = m.ready, fresh = m.fresh, s0 = m.s0 or {}, s1 = m.s1 or {}, slide0 = (6.1) }`; `v.x = x`; `v.gate = C.stealGate(x)`.
5. Verdict: `v.flip and rule.vendor` -> full star, rank 1 (a vendor flip needs no resale, as today); else no `f.v` -> rank 4, `why = "noprice"`; else `v.gate` -> rank 3 when `base` else 4, `why = v.gate`; else evidence under `rule.minEv` (Some by default) -> Thin: hollow star rank 2 `why = "thin"`, else rank 3 `why = "minev"`; else full star, rank 1.
6. `v.sort` as today (stars by profit; rank 3 by `pct`; rank 4 by price).

The old `why` values `limit`, `above`, `profit`, `evidence` go: they are gates `price`, `profit`, `evidence` now. "Above resale" is `price` with At most 0.

### 7.2 `QF.verdict(price, f, rule, c, vendor, r)` (**changed**, Data.lua:765)
Builds `o` as today plus `r` and `m = { ready = QF.marketReady(c.house), fresh = Core.snapFresh(snap, c.today), s0, s1 = QF.supplyOf(c.house, f.j and f.j.hk) }`, then `Core.verdict`. Every caller keeps its call; Explore's live re-judge passes the 6th argument.

### 7.3 `QF.goodBuy(f, rule, c, vendor)` (**changed**, Data.lua:786) -> `g, gate`
1. No `f.v`: nil (no line, as today).
2. `x` as 7.1 step 4 with `p = nil`, `maxPct = nil`, `minProfit = nil`; `gate = Core.stealGate(x)`; a gate: `nil, gate`.
3. `g = Core.goodBuy(V, rule, terms)` (unchanged function, now on V); nil: `nil, "profit"`.
4. `vendor and g <= 1.25 * vendor`: `nil, "vendor"`. Else `g`.

So Good buy up to = the lower of At most x V and (V after the cut - lost deposit - Min profit), rounded down to silver, and none, with its reason, when any price-free gate fails.

### 7.4 Callers (no rule code outside `Core.stealGate` / `Core.verdict` / `Core.goodBuy`)
| Caller | Today | After |
|---|---|---|
| `Sniper.judge` (Sniper.lua:173) | `QF.verdict` | unchanged call; rejudge on `QF.onMarket` |
| `Sniper.onItem` arming (Sniper.lua:501) | `QF.verdict(...).star` | unchanged call |
| `PriceUI` `model` (156-157), `dealOf` (174), `targetGood` (212) | `QF.verdict`, `QF.goodBuy` | unchanged calls; `P.good, P.goodGate = QF.goodBuy(...)` |
| Tooltip (Data.lua:979) | `QF.goodBuy` | `good, gate = QF.goodBuy(...)` |
| Explore `judgeName` (ExploreUI.lua:180) | `Core.stealGate({...})` | `e.v = QF.verdict(e.p, f, boxRule, c, vendor)`; `e.x = e.v.x`; `e.gate0 = Core.stealGate(e.x without maxPct, minProfit)` |
| Explore `gateOf` (379) / `refilter` | `Core.stealGate({...})` | `C.GATE_AT[e.gate0] < C.GATE_AT.price` and `e.gate0`, else `e.x.maxPct, e.x.minProfit = F.maxPct, F.minProfit; Core.stealGate(e.x)` |
| Explore `judgeLive` (692) | `Core.resale` + `Core.stealGate({...})` | `r = Core.resale(rIn with next = units[2])`; `jd.v = QF.verdict(unit, f, boxRule, c, vendor, r)`; `jd.gate = jd.v.gate` |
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

- **Never hides a row.** A row with `v.gate` stays in the list (rank 3 or 4) with no star; its meta line's reason is the gate's **word** form (14); the detail strip's verdict line its **long** form. "Show left-out (N)" keeps today's meaning only (other suffix, no suffix, yours, outside item levels, stackable, no buyout).
- `reason(d)` (UI.lua:952): stars as today; `v.why` a gate: `QF.gateWords(v, d.search, "word")` capitalised; `thin`: as today; `minev`: "Some evidence: you ask Solid" (today's `evidence` words); `noprice`: `QF.fairWhy(f)`.
- `metaText` (976): the `Core.crowd` "may be saturated" replacement goes (the `listed` gate says it); the `N listed` badge stays as a warning on any row with 2+ other copies.
- `closest(d)` (1198) and `verdictText(d)` (1327): gate cases from `QF.gateWords(..., "long")`: "Not a deal: too many listed: 27 of this item, 3 of this suffix." Star line: "Deal: 41% of resale, about +1g 73s profit after the 5% cut." Hollow: "Thin deal at 41% of resale: ...".
- Table heads (UI.lua:1703): "Fair value" -> **"Resale"** (104), "% of fair" -> **"% resale"** (70). Cell 3 shows `v.V or v.r` (none: "-"); the vchip shows `v.pct` against that base. `vchip` gains a noun argument: Snipe passes "resale", LedgerUI "fair value"; its tooltip "41% of resale" / "41% of fair value"; ZONE_TIPS (334) and the editor words (2011, 2368) "of fair" -> "of resale" in Snipe's editor ("Price at most N% of resale (0 = anything under resale)").
- Detail strip: "Resale 4g 89s (fair 6g 10s) · newest sale of this suffix on a similar item"; the ruler is drawn against the base.
- Chat line (`tell`): "New deal: <item> at 41% of resale ...".
- Grouped and loading rows (`fx.sfx == "?"`) keep today's handling: never starred, "Loading name...".
- Rows judged before `QF.marketReady`: gate `reading`, word "reading your last scan"; `QF.onMarket` rejudges them.

## 9. Price check (PriceUI.lua)

- Chip `NN%` = `v.pct` (of resale); band words unchanged.
- `verdictLine()` (276):
  - vendor flip: unchanged.
  - no `f.v`: unchanged.
  - no price typed: `P.good` -> "Resale 4g 89s: good buy up to 2g 93s."; none -> "Resale 4g 89s: no good buy: too many listed." (`P.goodGate` word form); no base -> "No good buy: too little data."
  - full star: "Good buy: +1g 73s at resale 4g 89s."; hollow: "Thin evidence: +1g 73s at resale 4g 89s."
  - a gate: "Not a deal: " .. long words .. "." (e.g. "Not a deal: 53% of resale, over your At most 50%."); `minev`: today's evidence words.
- `H.good`: "Good buy up to 2g 93s", or "No good buy: <word>" in `sec` colour; chip tooltip "No price passes: <long words>.".
- `H.lineTip` (330): "The profit if it sells at its resale value, after the 5% cut and the 8 h deposit."
- Default-rule line (338): "No saved search matches: at most 60% of resale, 1g profit."
- `statusWords` (691): "fair X without it" -> "resale X without it" (from `targetGood`'s verdict base).
- The Fair value block (`fairBlock`) stays: it explains the fair value and its sources; the ruler title reads "Good buy up to X" or "Resale X".

## 10. The tooltip (Data.lua:940-1001)

- **New** line after Fair value, when `f.j.r`: `{ "Resale", m(base) .. " · " .. termWords }`, base = V or R; termWords as Explore's (`resale: next copy lists at ...`, `newest sale (similar items)` when V < R).
- Good buy up to: `good` -> as today; `gate` -> `{ "Good buy up to", "none: " .. QF.gateWords(v, rule, "word") }`; `reading` -> "none yet: reading your last scan". No `f.v`: no line (as today).

---

## 11. Explore steals (ExploreUI.lua)

### 11.1 Which listings (260)
Unchanged: one entry per item + suffix, its cheapest listing by another seller; gear and non-gear except pets; every armor type and weapon role.

### 11.2 Judging
`judgeName` keeps its walk but asks `QF.verdict` (7.4) with the boxes' rule; the entry keeps `e.v`, `e.x`, `e.gate0`, `e.V`, `e.base = e.v.V or e.v.r`, `e.profit = e.v.profit`. Price and profit columns are against `e.base`; the column head stays "Resale" and the % column "% of resale". The reason line (termWords, 545) adds the V term: "Resale: newest sale 4g 89s (similar items)" when `V < r`, "Resale: newest sale 4g 89s" when V comes from the own key.

### 11.3 Left out and counts
- `GATE_ORDER` / `GATE_COUNT` (570-575) replaced by `C.GATES` with count words (14.3); `evidence` and `known` add up under "with too little data"; `price` and `profit` under "not cheap against resale".
- Left-out row line 2: `"Left out: " .. QF.gateWords(e.v, rule, "long")`.
- The `Supply up` badge is **removed**: a steal now passes S-flood (under 1.25x), so none can carry it. `N listed` (1-2 copies), `Good suffix` and `Rare` / `Epic` stay.

### 11.4 Near misses on the "No steals" card
Candidates: left-out entries that pass `reading`, `vendor`, `suffix` and `unknown`, have `V` or `p <= (maxPct > 0 and maxPct or 1) * r`, and `profit at base > 0`. Order: fewest failing gates (`Core.stealGate(e.x, true)`), then profit at base, highest first, then key. Up to 3, each 2 lines:
```
Arachnidian Bracelets of Holy Wrath · 1g 00s · +3g 49s at resale
   too little data, flooded
```
Line 1 cut with "..." keeping the price and profit; line 2 every failing gate's word form, joined by ", ", duplicates once.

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
- Deals `{ d, profit }`: (a) every steal now in the group (`d = d0`, profit at V, under Explore's boxes); (b) per key with 2+ others' listings now, each distinct (day, price) seen sale `p` with `p <= 0.60 * floor` and `floor(floor * (1 - cut)) - p >= 1g`, floor = the key's cheapest other listing now (`{ d = sale day, profit = that }`). A lone ask never makes a deal.
- Group supply: shares `sh[d] = (sum of n of the group's items on d) / tot[d]` from `QF.sup`; `ratio0, growth0 = C.groupTrend(sh, d0)`; `ratio1, growth1 = C.groupTrend(sh, d0 - 1)`.
- `floorMed`: the median of the group's items' `s0.floorR` (d0 only).
- Your flips and steals now (`U`, `profits`) as v3 (ranking only).

`C.groupTrend(sh, d)` (**new**, pure) -> `ratio, growth`: `prior` = `sh[k]` for `k = d-7..d-1` present; fewer than 4 or `sh[d]` nil: nil. `u = median(prior)`; `ratio = sh[d] / u`; `growth` = mean of `sh[k] / u` for `k = d-2..d` present minus the mean for `k = d-7..d-4` present (nil if either set is empty).

### 12.3 `C.ideaBars(b, mST, needDays)` (**new**, pure) -> `ok, fails`
`needDays = max(2, floor(4/7 * held + 0.5))` (2 today). `mST = sum S / sum L` over all groups (the eligible market: 3.12 per 100 today). `fails` in this order:
| Bar | Fails when |
|---|---|
| `sales` | `S < 10` or `skeys < 8` or `#sdays < needDays` |
| `sellthrough` | `mST <= 0` or `(S / L) / mST < 1.0` |
| `deals` | `#deals < 2` or distinct deal days `< 2` or `median(deal profits) < 1g` |
| `flooded` | `flL / L >= 0.25` |
| `supply` | `ratio0 >= 1.25` or `ratio1 >= 1.25` |
| `growing` | `growth0 >= 0.25` or `growth1 >= 0.25` |
| `sliding` | `floorMed < 0.90` |
| `listed` | `crowdL / L >= 0.50` |
Your flips never make or save a group (the v3 `flips >= 10` paths and the steals-only bar go).

### 12.4 Pick and rank
Passing groups only; `C.ideaScore(b, mST, days)` (score and parts, **no** `shown`) ranks them: uncovered before `In your searches`, then score, then `S`, then key. At most 5; none is allowed (no padding). The `Flooded` card badge goes (no shown card is 25%+ flooded); the card tooltip line "Snipe judges by fair value for now..." goes.

### 12.5 Card lines (v3's 10.4 layout kept)
- Saturation: "supply 1.0x usual · prices at usual" (flooded share only when 10% or more).
- Reason: parts joined by " · ": "65 sales seen on 64 items", "bargains on 3 days, typical 1g 70s", "sells 3.0x as fast as the market", then "12 flips in 7 days" and "2 steals now" when > 0.
- Suffixes: as v3.

### 12.6 Near misses on the "No search ideas" card
All groups with `L >= 20`, ordered by fewest failing bars, then `S`, then key; up to 3, each 2 lines: the card name, then every failing bar's words (14.4) joined by ", ".

### 12.7 Measured
0 of 98 groups pass. First failing bar: seen sales 75, sell-through 5, repeated deals 18. Closest (each fails only `deals`): Leather 20-29 (65 sales on 64 items, 3.0x, 1 bargain on 1 day), Cloth 20-29 (56 on 51, 1.6x, 1 on 1 day), Leather 30-39 (51 on 51, 2.1x, 4 bargains on 1 day). 20 groups with 20+ listings pass every saturation cut.

---

## 13. Sales retention (265)

### 13.1 Rule
`db.sales[house][hk]` keeps every sale of the last **14 days** for each item + suffix (the `g` group). The 10-newest-per-base-item cap (`Core.lua:356`) goes. Format unchanged ("day:price[:group]" joined by ",", oldest first).

### 13.2 The bound
**`C.SALES_BYTES = 560000`** per house, counted as each entry's text plus its comma. With the per-item overhead measured on the real file (about 17 B per item string: 55,248 B saved for 37,336 string bytes over 1,077 items), `db.sales` stays at or under **0.65 MB**, phase 2A's allowance for sales (`V2_PHASE2A_SPEC.md` 9). When a house's tally passes the bound, the oldest days go first, whole days at a time, for every key (never newest data).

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
| Today, old rule | 55,248 B (2,328 entries, 1,077 items, 17 at the cap) | 2,790,732 B |
| Today, new rule (same data) | 55,248 B (strings unchanged) | 2,790,732 B |
| 14 days at 12-01's rate (1,556 sales), same keys selling again, old rule | 141,255 B | 2,876,739 B |
| The same, new rule | 361,136 B (21,784 entries) | 3,096,620 B |
| 14 days, every day's sales on new keys, new rule | 424,200 B (21,784 entries, 18.9 B an entry) | 3,159,684 B |
| 14 days at twice 12-01's rate, new rule before the bound | 709,932 B | 3,445,416 B |
| The same after the bound (about 11 days kept) | about 0.65 MB | about 3.39 MB |
The tool prints these rows from any saved file (today taken from its newest sale day). Today's other parts: snapshot 978,423 B, history 716,886 B (8 days), log 640,225 B. **See 19.1: the whole file passes 3 MB with or without this change.**

### 13.6 Known effect
Gear fair value and the suffix sale ratios see more retained sales (the model is unchanged): more Solid evidence on liquid keys over time. No change on the real file today: every string is already within 14 days, and the 17 base items at the old cap keep what they hold.

---

## 14. Words (`QF.gateWords(v, rule, form)`, **new**, Data.lua)

### 14.1 Gate words (`form` = "word" for meta lines, near misses, the tooltip; "long" for verdict lines and left-out rows)
| Gate | word | long |
|---|---|---|
| reading | reading your last scan | reading your last scan: judged when it ends |
| vendor | vendor price | a vendor pays 1g 20s, about this price |
| suffix | bad suffix / average suffix | a bad suffix for plate / an average suffix for plate (Uncommon steals need a good one) |
| unknown | too little suffix data | too little data on this suffix for plate |
| evidence | too little data | no sale of this item + suffix, or of this suffix on similar items, in 14 days (Rare, Epic, no suffix: "no sale of this item in 14 days") |
| price | over your At most | 53% of resale, over your At most 50% (At most 0: "above resale") |
| profit | under your Min profit | only +40s profit, under your Min profit 1g |
| known | too little data | too few days of supply history (no fresh snapshot: "no scan in the last 3 days") |
| listed | too many listed | too many listed: 27 of this item, 3 of this suffix |
| flooded | flooded | flooded, 1.4x usual supply |
| growing | supply growing | supply growing, 1.8x in 2 days |
| sliding | prices sliding | prices sliding, 12% under usual |
| yours | yours did not sell | yours did not sell this week |
Numbers in long forms come from `v.x` (the worse of d0 and d0 - 1 for flooded, growing, sliding). Pool words as v3 12.3.

### 14.2 Snipe and Price check reason words
`thin`: "Thin evidence: <hollow> only"; `minev`: "Some evidence: you ask Solid"; `noprice`: `QF.fairWhy(f)`; `loading`: "Loading name...".

### 14.3 Explore count words (left-out link tooltip, "No steals" card)
vendor "at the vendor price" · suffix "with a bad or average suffix" · unknown "with too little suffix data" · evidence + known "with too little data" · price + profit "not cheap against resale" · listed "with too many listed" · flooded "flooded" · growing "with supply growing" · sliding "with prices sliding" · yours "where yours did not sell". Expected today: "520 of 521: 154 at the vendor price, 116 with a bad or average suffix, 19 with too little suffix data, 189 with too little data, 42 not cheap against resale".

### 14.4 Idea bar words
sales "N sales seen on K items (10 on 8 needed)" or "sales on 1 day (2 needed)" · sellthrough "sells 0.6x as fast as the market" · deals "1 bargain, on 1 day (2 on 2 days needed)" or "bargains worth under 1g" · flooded "21% of its listings flooded" · supply "supply 1.3x usual" · growing "supply growing" · sliding "prices sliding" · listed "68% of listings on crowded items".

### 14.5 Empty cards (ExploreUI.lua:1121-1143)
- **No search ideas yet** (y 128-560): "An idea needs sales on many items of one group, bargains on 2 different days and a calm market. None qualifies in your last scans. Your flips only rank ideas that qualify." then "Closest:" and up to 3 near misses (12.6); none: no "Closest:".
- **No steals, some left out** (y 128-382): today's first sentence with 14.3's counts, " Show the ones left out to see why.", then "Closest:" and up to 3 near misses (11.4). The Rare and Epic line stays when it fits; it goes before a near miss.
- **No steals, only your boxes** and **nothing underpriced**: today's words; "under fair value" -> "under resale".

---

## 15. Page states and layout

New or changed states (each a preview state, 16.4):
| State | What |
|---|---|
| `snipe_gate_rows` | a search with a star, a hollow star and rows failing `evidence`, `listed`, `flooded`, `price`; each meta line ends with its word; heads "Resale" / "% resale" |
| `snipe_gate_long` | the longest long form ("too many listed: 999 of this item, 99 of this suffix") in the verdict line |
| `snipe_reading` | rows before the memo: "reading your last scan" |
| `price_good_resale` | "Good buy: +1g 73s at resale 4g 89s.", Good buy up to |
| `price_gate` | "Not a deal: too many listed: 27 of this item, 3 of this suffix.", "No good buy: too many listed" |
| `price_noprice_gate` | no price typed, a gate: "Resale 4g 89s: no good buy: prices sliding." |
| `tooltip_resale` | Resale line and "Good buy up to · none: too many listed" |
| `explore_steals_none_near` | 3 near misses with the counts sentence |
| `explore_ideas_none_near` | 3 near-miss groups |
| `explore_ideas_v31` | 5 cards with the new reason line, no Flooded badge |
| `explore_left_v31` | left-out rows with each new long form |
Room: the near-miss lines fit 688 px at 12 px; the steals card holds the sentence (3 lines) + "Closest:" + 6 lines inside y 128-382; the ideas card the same inside 128-560.

---

## 16. Tests

### 16.1 `tests/core_test.lua` (pure; both sides of every boundary)
- `saleEvidence_distinct`: a sweep of 3 identical (day, price) counts 1; two lists each with the same (day, price) count 2; day `from - 1` excluded, `from` included; `newest` the lowest on the newest day; `n7` from `lists[1]` only.
- `verdict_V`: V = min(R, newest), floored to silver; no newest -> gate `evidence`; R thin (rEv Thin) -> `evidence`; Rare with a similar-item sale only -> `evidence` (the list is not passed: tested in glue, 16.2).
- `stealGate_order`: one x failing every gate returns each in `C.GATES` order as gates are cleared one by one; `all` returns all 13.
- `stealGate_bounds`: vendor 1.25x (fail) / 1.2501x (pass); price `p = 0.60 V` pass / `+1` fail; maxPct 0 -> `p = V` pass / `V + 1` fail; profit `= minProfit` pass / `-1` fail; depth 19 / 20; copies 2 / 3 at cap 2; flood 1.2499 / 1.25 on d0, then on d0 - 1 only; growth 1.4999 / 1.5 on each day; slide 0.90 pass / 0.8999 fail on each day; known (`#prior` 3 with n 10 fails; 4 passes; n 9 passes); `fresh` false fails `known`; `yoursBad`; `p` nil skips vendor, price, profit; `maxPct` nil skips price; `ready` false first.
- `hysteresis`: each of flooded, growing, sliding failing on d0 only, on d0 - 1 only, on both, on neither.
- `copies_suffixless`: a `"0"` key with 9 copies and n7 5 -> `listed` (cap 5); 5 copies passes; n7 1 -> cap 2.
- `slide_leaves_out`: `lo1 = p` uses `lo2` (0.82x by lo1 passes at 1.05x by lo2); `p < lo1` uses `lo1`; `p > lo1` uses `lo1`.
- `supplyDay`: no point -> `{ n = 0, known = true }`; ratio as `C.supply`; growth nil without d-2; floorR nil with 2 lows, set with 3.
- `growth`, `floorRatio`, `groupTrend` (3 prior -> nil, 4 -> set; growth means; empty halves -> nil).
- `crowdedKey`: q 2 copies 4 / 5; q 3 copies 5 with s7 2 (crowded) / s7 3 (not: 5 > 6 false).
- `ideaBars_bounds`: S 9 / 10; keys 7 / 8; days `needDays - 1` / `needDays` (needDays for held 2, 7, 14 = 2, 4, 8); st 0.999 / 1.0; deals 1 / 2, one day / two days, median 9,999 / 10,000; flooded 0.2499 / 0.25; supply 1.2499 / 1.25 on either day; growth 0.2499 / 0.25 on either day; floor 0.8999 / 0.90; crowd 0.4999 / 0.50; 50 own flips and a 30% flooded share stays failing.
- `ideaScore`: returns no `shown`; score and parts unchanged otherwise.
- `goodBuy_V` through `C.verdict`'s pieces: At most x V vs V after cut - lost - Min profit, lower wins.
- `salesPush_14d`: 25 sales of one group over 14 days all kept; day `today - 14` dropped; `from` drops older days; group text kept; `adds` appended.
- `salesCut`: totals under cap -> nil; over -> the oldest day whose suffix sum fits; today alone over -> today.
- `upkeep_sales_bound`: a house over `SALES_BYTES` loses its oldest days only; under it, strings identical; a second run changes nothing; `db.v` 2.
- Retired: `stealGate` v3 flood-order test, `ideaScore` `shown` cases, the 10-per-item `salesPush` case.

### 16.2 Glue suites
- `glue_explore_test.lua` (its mock world): `explore_v31_steal` (a similar-item sale makes a steal; the same at q 3 does not; a suffix-less Rare by own sale only); `explore_v31_gates` (one entry per gate, each with its left-out long words and count words); `explore_v31_live` (Check now re-judges price and next only; supply and copies stay); `explore_v31_near` (near-miss order: fewest gates, profit, key; 3 at most; candidates rule); `explore_v31_ideas` (a group passing every bar shows with 0 flips; a flooded group with 50 flips stays hidden; ranking; at most 5; empty card with 3 near misses); `explore_waits_market` (no pass until `QF.onMarket`; classes come from `QF.sfc` built by Data's job with Explore never opened). The violations world stays: 0 violations.
- `glue_sniper_ui_test.lua`: `one_judge_snipe` (a row failing `listed` shows no star, stays listed, meta "Too many listed"; head words; vchip noun; chat "% of resale"); `snipe_rejudge_market` (rows judged before ready say "reading your last scan", then star after `QF.onMarket`); the Buy arming test re-judges by V.
- `glue_integration_test.lua` (Price check): `one_judge_price` (the same listing gives the same gate, star and profit in Snipe, Price check and Explore; Good buy up to = At most % of V; none with its reason; the matching saved search's rule applies, else the default); `one_judge_tooltip` (Resale line; Good buy up to none with the word; over a Snipe row its rule).
- `glue_data_scan_test.lua`: `market_memo` (phases after keys at login and after a scan; `QF.sup` keyed by hk with pets; 5 ms slices; no unit over 2 ms on the fixture); `keysOf_depth` (depth, lo1, lo2, mineN with yours included).
- `glue_budget_test.lua` (rewritten): 14 days of two scans a day, every listed item selling every day on new groups (the worst case for the new rule): after every scan the snapshot <= 0.8 MB, after every upkeep `sv_size(db.sales) <= 0.65 MB` and the oldest days are the ones dropped; the whole file (+ PAD) <= 3 MB in this synthetic world; prints the per-day table.
- `glue_fresh_test.lua`: fresh install: no stars anywhere, Snipe rows "too little data" with long "no scan in the last 3 days", tooltip "Good buy up to · none: too little data"; upkeep on a v2 file changes no sales string.

### 16.3 Mutation gate (each must make the named test fail)
| Where | Mutation | Killed by |
|---|---|---|
| `C.saleEvidence` | dedupe across lists; no dedupe; `>=` -> `>` on `from`; newest = the highest on the newest day; newest = median; `n7` over all lists | `saleEvidence_distinct`, `copies_suffixless` |
| V | `max` in place of `min`; no floor to silver; newest ignored; similar sales used at q 3 or on `"0"` | `verdict_V`, `explore_v31_steal` |
| `C.stealGate` order | `evidence` after `price`; `known` before `evidence`; `reading` not first; `all` stops at the first | `stealGate_order` |
| Bars | each constant moved one step (1.25 -> 1.24 / 1.26, 1.5, 0.90, 20 -> 21, 2 -> 3, 4 days, 10 listed, 7 days); `>=` / `<` swapped at each bar; maxPct 0 not treated as 1 | `stealGate_bounds` |
| Hysteresis | d0 - 1 ignored for flooded, growing or sliding; `known` on d0 - 1 | `hysteresis` |
| S-copies | cap 2 for `"0"` keys; `max` -> `min`; n7 over 14 days; yours not counted | `copies_suffixless`, `keysOf_depth` |
| S-slide | the listing not left out; `lo2` used when `p < lo1`; 2 lows enough | `slide_leaves_out`, `supplyDay` |
| `C.supplyDay` | no point -> unknown; `growth` against d-1; floor against the mean | `supplyDay`, `growth` |
| `C.groupTrend` | 3 prior days enough; growth halves swapped | `groupTrend` |
| `C.ideaBars` | each bar's constant one step either way; deals counted by count not days; flips >= 10 saves a group; `mST` over all gear | `ideaBars_bounds`, `explore_v31_ideas` |
| `C.crowdedKey` | `>` -> `>=` on `2 * s7`; q 3 treated as Uncommon | `crowdedKey` |
| Pick | more than 5; padding; covered not last; Flooded badge back | `explore_v31_ideas` |
| Near misses | order by profit first; vendor/suffix candidates; more than 3 | `explore_v31_near` |
| One judge | Snipe or Price check judging by `f.v`; the tooltip's Good buy up to without gates; a gate hidden behind a hollow star; Price check using the default rule with a matching search | `one_judge_snipe`, `one_judge_price`, `one_judge_tooltip` |
| `QF.goodBuy` | the vendor test dropped; gate not returned | `one_judge_price` |
| Market memo | built only by Explore; no rejudge on `QF.onMarket`; pets dropped | `explore_waits_market`, `snipe_rejudge_market`, `market_memo` |
| Sales | a count cap left; 15 days kept; trim drops newest days; trim per key not per day; upkeep second step missing | `salesPush_14d`, `salesCut`, `upkeep_sales_bound`, `glue_budget_test` |

### 16.4 Layout preview (`tests/layout_preview.lua`) and lint at every Size
- `M.GetEffectiveScale` returns the product of `__scale` up the parent chain; geometry resolution multiplies every offset and size by the frame's scale relative to UIParent; text widths scale with it.
- `state(name, drive)` renders each state at every Size in `Core.SIZES` (1, 1.15, 1.3) by `SetScale` on the panel, writing `name`, `name@115`, `name@130`; the lint runs on each and also flags any panel part outside UIParent (1600 x 800).
- New states: 15's list. Changed: every Snipe, Price check and Explore state whose words change (they are re-rendered, not renamed). `explore_idea_flooded_reason` is removed. Lint: only today's accepted `panel>tabBar` lines, at every Size.

---

## 17. Real-data check (outside the repository)

A script kept with the owner's working notes, not in the repository, loads the built addon in the glue test world over a copy of the saved file (house F) and prints, with item names only:
1. world violations (must be 0);
2. Steals: count and each: name, suffix, price, V, R and its term, % of V, profit, the evidence path (own key / similar items), copies, depth, d0 and d0 - 1 supply numbers. **Expected: 1, Wanderer's Cloak of Holy Wrath** (4.4);
3. left-out counts by first gate, and the count words (14.3, expected line there);
4. the steals near misses (expected: Arachnidian Bracelets of Holy Wrath: too little data, flooded; Marsh Chain of Agility: under your Min profit, too many listed; Heavy Lamellar Pauldrons of the Knight: over your At most, under your Min profit, too many listed);
5. ideas: count (**expected 0**), first-failing-bar counts (12.7), the 3 near-miss groups with their words (expected Leather 20-29, Cloth 20-29, Leather 30-39, each "bargains" only);
6. per-type yields: armor type or weapon role x quality: listings underpriced / past the static gates / shown, with the first gate counts (expected: cloth Uncommon 115 / 71 / 1, every other type 0 shown);
7. Snipe on the Plate search's last results and Price check on the steal: the same gate and V as Explore;
8. timing with `debugprofilestop` replaced by `os.clock() * 1000`: the market phases (frames, total ms, longest frame, largest unit), a fresh Explore pass (the same), one refilter (ms), Snipe `judge` per row (mean ms over 50 rows). Every frame within the 5 ms budget except single machine stalls, as v3 15.5; no unit over 2 ms.
A different result is explained in the report (which fact moved it), never forced. Known source of drift: the script's day is the snapshot's day; the addon's evidence window is the calendar day (they match on the copy).

---

## 18. Docs

### 18.1 `README.md`
- Snipe (40-48): "Columns: Item, Price, Resale, % resale, Profit." The star sentence: "a **full star** passes your rule and every check below; a row that fails says why in place of the star (too little data, too many listed, flooded, ...)". The saturation sentence about `N listed` stays as a badge.
- Explore (50-58): Steals "judged against its **sale value**: the lower of its resale value and its newest real sale (yours or seen) of this item + suffix, or of this suffix on similar items (Rare, Epic and suffix-less items: this item only), in 14 days. No sale: left out, too little data." Left out: add "too many listed (20 or more of the item, or more than 2 of this item + suffix), flooded (1.25x usual supply), supply growing (1.5x in 2 days), prices sliding (10% under usual), yours did not sell this week; each checked on the last scan's day and the day before". Search ideas: "groups with sales seen on 8+ items, selling at least as fast as the market, bargains on 2+ days and no sign of saturation; your flips only rank them. None is shown when none qualifies, with the closest groups and why."
- Price check (61): verdict line examples by resale; Good buy up to "or why there is none".
- Fair value (92): "One model is used everywhere ... Snipe, Price check, Explore and the tooltip judge deals against the sale value (below); Sell and the Ledger show fair value."
- Deal maths (104-116): rows "% of resale = price / sale value"; "Profit: sale value after the AH cut - lost deposit - price"; "Good buy up to: the lower of (your % limit x sale value) and (sale value after the cut - lost deposit - your minimum profit), rounded down to silver; none, with the reason, when any check fails". The full-star paragraph lists the checks in gate order. The Saturation paragraph is replaced by the bars in plain words.
- Tooltip (118-131): new row "Resale | the sale value and where it comes from"; Good buy up to "or `none: <reason>`".
- Saved data (193-199): "Sales seen are kept 14 days per item + suffix (at most about 0.65 MB per auction house; the oldest days go first)."

### 18.2 `QuickFlips/README.txt`
Line 10: "- adds Fair value, Resale and Good buy up to lines to item tooltips,"; Snipe bullet: "stars the listings priced well under what they resell for, and says why the others are not deals,"; Explore bullet (13-14): "Explore: steals in your whole last scan, backed by a real sale and checked for saturation, to buy right there, and search ideas to add to Snipe,".

### 18.3 `CHANGELOG.md` 0.4.0 (rewrite the section's bullets; same version and date)
- Steals: "judged against what they resell for and the newest real sale of that item + suffix (or that suffix on similar items), in 14 days; with no sale, a steal is left out as too little data." and the saturation sentence: "too many listed, flooded, supply growing, prices sliding, or your own copy did not sell this week: each checked on the last scan's day and the day before."
- Search ideas: "groups that sell across many items, at least as fast as the market, with bargains on 2+ days and no saturation; your flips only rank them. When none qualifies, the closest groups show with why."
- New bullet: "One judge: Snipe stars, Price check and the tooltip's Good buy up to now use the same checks as Explore. A listing that fails says why instead of getting a star; Sell still prices by fair value."
- New bullet: "Sales seen are kept for 14 days per item + suffix (was the 10 newest per item)."
- The Flooded-warning wording in the ideas bullet goes.

### 18.4 `docs/V31_TEST.md` (new; "Where | Do this | Looks right if")
1. Login, AH open: Snipe rows say "reading your last scan" for a moment, then star; nothing in chat; no lag.
2. Snipe, a saved search: failing rows stay listed with no star and a plain reason; heads Resale / % resale; a starred row's detail strip shows "Resale X (fair Y)".
3. Click a failing row: the verdict line's long reason; Buy behaves as before.
4. Price check: the steal from Explore gives the same verdict and profit; type a price over At most: "Not a deal: N% of resale, over your At most M%"; no price: "Resale X: good buy up to Y" or "no good buy: <reason>".
5. Tooltip over the same item in bags: Resale line; Good buy up to matches Price check under the default rule; over a Snipe row, its search's numbers.
6. Explore Steals: expected 1 (Wanderer's Cloak of Holy Wrath on today's data); its reason line names the newest sale; Show the ones left out: each new reason appears somewhere.
7. Set At most to 30: no steals; the card lists up to 3 closest with reasons.
8. Search ideas: "No search ideas yet" with 3 closest groups and why (expected on today's data); after more scan days, cards may appear: none flooded.
9. Sell: unchanged suggestion and words.
10. Sizes 100, 115, 130%: nothing overlaps or spills in any tab.
11. `/qf stats` after a day: sales grow past 10 per item; the file size line is printed.

### 18.5 `docs/GLUE_SPEC.md`
The Explore bullets: the job reads `QF.sup` / `QF.sfc` from Data's market phases; judge through `QF.verdict`. The Data bullet: the market phases and `QF.onMarket`.

---

## 19. Decisions and open questions

### 19.1 Open question (the ledger and calibration cannot settle it)
**The saved file passes 3 MB.** Measured today: 2,790,732 B with 8 history days; the snapshot alone is 978,423 B (phase 2A assumed 0.55-0.80 MB) and the log 640,225 B. History at 14 days adds about 0.6 MB; sales at 14 days add about 0.3-0.6 MB (13.5; the bound caps it). The file will be about 3.4-3.8 MB at steady state with or without 265. The game has no hard limit at 3 MB (it is ledger 163's target), but load and save time grow with it. Levers: `keepDays` (history days), a log trim, a smaller sales bound (`C.SALES_BYTES`), or raise the target. This spec keeps sales within phase 2A's 0.65 MB share and changes nothing else.

### 19.2 Decisions
- Rule source per tab: 7.5.
- A vendor flip with the search's "also flag vendor flips" still stars before the gates (it does not rest on resale).
- A search's "Evidence at least" still applies after the gates (Thin -> hollow star; Solid asked, Some held -> no star, "Some evidence: you ask Solid").
- Without a scan in the last 3 days nothing stars anywhere (`known`): S-known says saturation must be judgeable.
- Ideas' deals (a) use Explore's boxes, so ideas follow the boxes as steals do.
- `Supply up` and the ideas `Flooded` badge are removed: no shown row or card can carry them.
- Near misses: 3 per card, by fewest failing checks (11.4, 12.6).
