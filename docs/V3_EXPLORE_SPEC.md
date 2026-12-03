# QuickFlips Explore v3: Steals and Search ideas (build spec)

Status: written 2026-12-02 for ledger "Explore v3", items 250-257, and its decision lines (rule R, the good-suffix rule, the flood rule, the search score). The evidence base is the investigation run that day on a copy of the owner's saved file (house F: one snapshot of 87,776 gear listings, 8 history days, 2 days of seen sales, 380 sold flips). Its numbers are quoted where a threshold comes from them. Each choice the ledger leaves open has a **Decision (default):** line the owner can override. Code citations are `file:line` at HEAD `9abc55f` (release 0.3.1). "**new**" marks anything that does not exist yet.

**Explore v3 = two sections over the whole last scan:**
- **Steals**: listings to buy now, judged against what they resell for (a new *resale value*, rule R), with a suffix gate, a vendor-price gate and a flood gate. Check now (1 item search) and Buy (1 purchase) sit right in Explore.
- **Search ideas**: at most 5 saved searches worth adding to Snipe, scored from the owner's own flips and the steals now, each with a one-line data reason. Add to Snipe saves one; Edit first opens the editor. Both send nothing.

The four 0.3 views, the filter bar and Like go (section 11). In this build Snipe, Price check, Sell and the tooltip keep judging by fair value; ledger 258 moves Snipe, Price check and the tooltip to resale right after it, and Sell stays on fair value (259) (section 4.6).

---

## 1. Hard rules (unchanged; every suite checks them)

- **P13:** a restricted call (`PlaceBid`, `PostItem`, `CancelAuction`, `StartCommoditiesPurchase`, `ConfirmPostItem`) sits alone in its button's OnClick with only pure reads; all bookkeeping (disable, state, logging) goes in PostClick; never pcall it. One click or key press = at most one server request or AH action. Every search needs the AH open and `C_AuctionHouse.IsThrottledMessageSystemReady()`, and starts from a click or press (the only automatic search is Sell's arrival check, rule 208).
- No hooks on `C_AuctionHouse` or `AuctionHouseFrame`; Blizzard frames untouched; no new globals; no named frames.
- Whole-scan work is time-sliced (about 5 ms per frame) and never runs while a scan is applying or the login job runs (`ExploreUI.lua:232-244`, kept).
- Spending caps (daily, per item) grey out every Buy, Explore's included.
- No other player's name (auction owners, mail senders or buyers) in any file or output. The snapshot holds no owners.
- No authoring-tool markers anywhere (comments, docs, commits); deliberate limits are commented `-- Limit: ...`; no temporary-folder paths in repo files. Plain short commit messages.
- Plain words in the UI; money in its own columns.

## 2. Requirements map

| Ledger | What | Sections |
|---|---|---|
| 250 | Bad suffixes never shown as deals because better suffixes lift fair value; root cause fixed; shared with Snipe, Price check, Sell, tooltip? | 4, 5, 8; 4.6 (shared: yes; the other tabs move to resale in 258, Sell keeps fair in 259) |
| 251 | Steals over the whole scan: good suffixes, or Rare/Epic, below a value from the same suffix, best first | 8 |
| 252 | Buy in Explore: Check now (1 item search), then Buy (1 PlaceBid, P13) | 9 |
| 253, 257 | Search ideas: few, crisp, scored on real data, one-line reason, one-click add, sends nothing | 10 |
| 254 | "Brought" = buy now in Explore; no Bought list | 9.6 |
| 256 | Saturation everywhere in Explore | 6, 12 |
| 255 | The rules, tests, mutation gate, layout lint, fresh install, spec, checklist, README, CHANGELOG | 1, 13-17 |

## 3. File by file

| File | Change |
|---|---|
| `Core.lua` | **new** pure functions (4.4, 5.3, 6.2, 8.2, 10.3): `C.medianRaw`, `C.resale`, `C.sfxClass`, `C.SFX_RANK`, `C.sameOrBetter`, `C.WEAPON_ROLE`, `C.sfxPool`, `C.supply`, `C.reqBand10`, `C.stealGate`, `C.ideaScore`. **Deleted** (only Explore 0.3 used them): `C.exploreBand`, `C.exploreGroupKey`, `C.exploreFilter`, `C.exploreGroups`, `C.priceGap`, `C.sellsFast`, `C.searchWants` (`Core.lua:1579-1740`). `C.searchFinds` stays (Sniper.lua and 10.5 use it). |
| `Data.lua` | `keysOf` adds `k.lo`, `k.sp` and the item's `mineLo` (4.3); `gearFair` and the non-gear branch of `QF.fair` add `f.rIn`, `f.r`, `f.rTerm`, `f.rEv` (4.2); **new** session table `QF.sfc` and `QF.sfxClassOf(house, class, sub, name)` (5.4). Nothing new is saved. |
| `Sniper.lua` | `onItem` collects the same-suffix unit prices and asks `o.judge` when the entry has one (9.3). |
| `UI.lua` | One Buy factory for Snipe and Explore (9.4); `STATUS.notdeal`; exports `ui.buyButton`, `ui.paintBuy`, `ui.STATUS`; **new** badge kinds `rare`, `epic`, `supply` (12). |
| `Ledger.lua` | Each flip also carries `house` (its sell record's `r.house`; nil on old records) (10.2). |
| `ExploreUI.lua` | Rewritten page (13) and job phases (7). |
| `Mail.lua`, `Scan.lua`, `PriceUI.lua`, `SellUI.lua`, `LedgerUI.lua` | Unchanged. |
| `tests/` | `core_test.lua` (new pure tests, retired ones deleted), `glue_explore_test.lua` (rewritten on its mock world), `glue_sniper_ui_test.lua` (the PlaceBid source test, 15.3), `layout_preview.lua` (16), `glue_fresh_test.lua` (Explore words, 13.5). |
| Docs | this spec; `docs/V3_EXPLORE_TEST.md` (17.1); `README.md`, `QuickFlips/README.txt`, `CHANGELOG.md` (17.2). |

---

## 4. Resale value (rule R)
**Superseded in 0.4.1** (docs/V31_SPEC.md 4.5): the better and sim terms, their words (4.5) and k.lo are gone; sales cap R only when solid (3+ of this item + suffix).

### 4.1 What it is
What a copy bought now can be relisted and sold for: sales first; without sales, the cheapest substitute a buyer has. It never exceeds fair value. Evidence for it: at keys with sales the cheapest ask divided by the sale price is 1.00 (sales happen at the floor), and 470 of the 478 suffixed 0.3 ideas had another suffix of the same item listed within 10% of their price.

### 4.2 Where it is computed
In `QF.fair` (`Data.lua:661`), so every caller gets it with fair value (only Explore reads it in this build; Snipe, Price check and the tooltip read it in 258, 4.6). Fields added to `f`:
- `f.rIn` = the terms (copper): `{ fair, sale, ns, salesFrom, next, better, betterName, sim }` (4.3), or nil.
- `f.r, f.rTerm = Core.resale(f.rIn)` (4.4): whole silver, or nil; the term that set it: `"sales" | "next" | "better" | "sim" | "fair"`.
- `f.rEv`: the resale's evidence. `f.ev` when `f.rIn.sale` is set, else the lower of `f.ev` and `"Some"` (a resale without a sale behind it never shows Solid).

### 4.3 The terms, from data the addon already has
Gear (`gearFair`, `Data.lua:617-659`), for the judged key `s` (the suffix name, `"0"` none) at `price`:
- **fair** = `f.v` (whole silver). No `f.v`: `f.rIn = nil`. `s == "?"` (a Snipe grouped row): `f.rIn = nil`.
- **sales**: the "seen" and "sold" outcomes of `own.keys[s].outs` (`keysOf`, `Data.lua:433-452`): other sellers' sales the scans saw (`db.sales`, 14 days, the 10 newest per base item, a sale under half the key's view left out as a snipe, rule 157) and the owner's sold flips (`led.outs`, 14 days, `Mail.lua:66-72`), each at its unit price. None on the own key: the same outcomes of key `s` on every similar item `gearFair` already reads (`items[2..]`: same `Core.simGroup`, within `c.simX` levels). `sale = C.medianRaw(prices)`, `ns = #prices`, `salesFrom = "item" | "similar"`; no price anywhere: `sale`, `ns`, `salesFrom` nil. Limit: the owner's sold outcomes (`led.outs`) carry no house, so with two houses one house's sold flips count as sales in the other (as fair value does today).
- **next** (the next copy): the cheapest of `own.keys[s].prices` (other sellers only: the snapshot's not-yours listings, or the newer `db.live` answer) after removing **one** price equal to `price` (the listing itself always left out, as `C.liveView` does for the view, `Core.lua:577-587`).
  - A partial answer: a browse row stores only its cheapest price (`QF.recordLive(..., { b.minPrice }, n)`, `SellUI.lua:1884`), so `k.n > #k.prices`. When nothing is left after the removal, next is taken the same way from `k.sp` (**new**: the snapshot's prices of that key, kept by `keysOf` when a live answer replaces them); with no `k.sp`, next = the removed price itself (the unseen copies are at that price or above: treated as a cluster).
  - Your own copy: `next = math.min(next or math.huge, mineLo[s])` when `mineLo[s]` is set, where **new** `mineLo[name]` (returned by `keysOf` beside `keys` and `all`) is the lowest of your own snapshot listings on that key (the ones `Core.markYours` marks). A copy bought now competes with the one you already list.
  - For Explore's entry at its cheapest listing this is its snapshot second-cheapest (`e.p2`) unless you list one cheaper. None left: nil.
- **better** (the cheapest same-or-better suffix of the item): the lowest `k.lo` over `own.keys[name]`, `name ~= s`, `name ~= "0"`, `k.lo` set, where `Core.sameOrBetter(cls(s), cls(name))` (5.5) with `cls` = `QF.sfxClassOf` (5.4). `betterName` = that name. `s == "0"`: nil.
- **sim** (the same suffix on similar items): the lowest `k.lo` of key `s` over `items[2..]`. None: nil.
- **New `k.lo`** in `keysOf`: in the loop that sets `k.view` (`Data.lua:439-441`), `for _, p in ipairs(k.prices) do if not k.lo or p < k.lo then k.lo = p end end`. Memoized with the keys.

Non-gear (the `Core.fair` branch, `Data.lua:671-675`): keep the `Core.ownLayer` result in a local `own`; `fair = f.v`; `sale = f.vs`, `ns = f.ns` (`Core.fair`'s merged sales, `Core.lua:506-559`; nil when `ns == 0`), `salesFrom = "item"`; `next = own.list and own.list[1]` (the listed prices less your posts and one at `price`, already sorted); `better`, `sim` nil. Limit: no own-copy cap for non-gear.

### 4.4 `C.resale(t)` (**new**, pure) -> `r, term` or nil

```lua
function C.resale(t)
  if not (t and t.fair) then return nil end
  local r, term = t.fair, "fair"
  local function cap(v, name) if v and v < r then r, term = v, name end end -- strict: a tie keeps the earlier term
  cap(t.sale, "sales"); cap(t.next and t.next - 100, "next") -- min(fair, median sale, next copy - 1s)
  if not (t.sale and t.salesFrom == "item" and t.ns >= 3) then -- no solid sales of this item + suffix: substitutes too
    cap(t.better and t.better - 100, "better"); cap(t.sim and t.sim - 100, "sim")
  end
  r = C.floorSilver(math.floor(r))
  if r <= 0 then return nil end
  return r, term
end
```
- 1s = 100 copper. Fair is not lowered by 1s; the median sale is not lowered. Because the result is floored to whole silver, the real offset under a copper-bearing next copy is 1s to 1s 99c (next 5g 00s 50c gives 4g 99s).
- **Decision (default): sales first only when they are solid** (3 or more sales of this item + suffix). A thin sale (1-2 sales, or sales only on similar items) still caps the value but no longer switches off the substitutes: sales happen at the floor, so a same-or-better suffix or the same suffix on similar items listed below it now is the better bound. On the real file this drops 7 of the investigation's 21 steals, each resting on 1-3 sales, mostly of similar items, with a substitute listed far below: Sentry's Cape of Fiery Wrath (1.80 vs the same suffix on a similar item at 0.13), Marble Circle of Agility (5.89 vs 2.65), Mercurial Cloak of the Sorcerer (4.34 vs 1.63), Brutish Helmet of the Champion (3.11 vs 1.00), Mystical Orb of the Sorcerer (9.67 vs 6.50), Heavy Lamellar Pauldrons of the Knight and Amber Hoop of Agility. 14 remain (3 after 5.5's class rank, 2 after 8.2's good-only rule for Uncommon). The pure rule R ("any sale: sales first") is one condition away if the owner prefers it.
- **New** `C.medianRaw(list)`: the existing `lmedian` (`Core.lua:561-566`, unfloored, mean of the middle two) exported under this name; nil for an empty list.

### 4.5 Words for the reason line (Explore, 8.4)
| term | Words (money as `QF.money(x, "price")`) |
|---|---|
| sales, item | `sells for 6g 10s (5 sales)` (singular "1 sale") |
| sales, similar | `sells for 6g 10s (1 sale, similar items)` |
| next | `next copy lists at 4g 85s` |
| better | `Knight version lists at 11g 89s` (`betterName` without a leading "of the " or "of ": "Holy Wrath version") |
| sim | `Tiger on similar items lists at 7g 24s` (the same short suffix word; non-gear never) |
| fair | `fair value 5g 84s`; with a thin sale behind it: `fair value 5g 84s (1 sale, similar items)` |
Long lines are cut with "..." in the table (8.4); the strip (9.1) has two lines for them.

### 4.6 Scope (ledger 250's question)
Snipe, Price check, Sell and the tooltip all reach gear value through `QF.fair` and share every mechanism (`Sniper.lua:172`, `:494`; `PriceUI.lua:133`, `:142`, `:211`; `Data.lua:711-716`, `:863`). The owner has answered: Snipe's stars, Price check and the tooltip move to resale with the same gates (ledger 258, built right after this spec in the same 0.4.0 update), and Sell keeps fair value (259). In this build they keep judging by `f.v`; `f.r` is in every `QF.fair` result for 258. A Snipe grouped browse row (`s == "?"`, `Sniper.lua:169`) gets no resale here (`f.rIn = nil`); how 258 judges it is that spec's question.

---

## 5. Suffix classes: good, mid, horrible, unknown

### 5.1 Pools
- Armor: one pool per type, key `"4." .. sub` (Cloth 1, Leather 2, Mail 3, Plate 4, Shields 6, Jewelry & other 0 and any other armor subclass by its own sub).
- Weapons pooled by role (per-subclass samples are too few: 10-17): **new** `C.WEAPON_ROLE = { [0] = "1H", [4] = "1H", [7] = "1H", [13] = "1H", [15] = "1H", [1] = "2H", [5] = "2H", [6] = "2H", [8] = "2H", [10] = "staff", [2] = "ranged", [3] = "ranged", [16] = "ranged", [18] = "ranged", [19] = "wand" }`; pool key `"W." .. role`; other weapon subclasses (fishing poles, misc) have no pool.
- **New** `C.sfxPool(class, sub)`: `"4." .. sub` for class 4 with a sub; `"W." .. C.WEAPON_ROLE[sub]` for class 2 when mapped; else nil.

### 5.2 Inputs (per pool and suffix name), from the last snapshot and `db.sales`
For every base item of the snapshot (`db.snap[house].i`, numeric keys) whose facts have class 2 or 4 and a pool:
- `med = Core.median(Core.snapPrices(str))` (every listing of the item, all suffixes).
- **Ask samples:** `Core.sfxSamples(Core.snapDecode(str), med, QF.sfxName)` (`Core.lua:405-418`): one ratio per suffix name per item; appended to `pool[name].f`.
- **Sale ratios:** each entry of `Core.salesList(db.sales[house][hk], c.today)` (14 days) whose group `g ~= "0"` has a name (`QF.sfxName(g)`), when `med > 0`: `p / med` appended to `pool[name].r`.

### 5.3 `C.sfxClass(ns, sr, factor, nf)` (**new**, pure)
```lua
function C.sfxClass(ns, sr, factor, nf)
  if ns >= 5 and sr then return sr >= 0.8 and "good" or sr < 0.4 and "horrible" or "mid" end
  if factor and nf >= 20 then return factor >= 1.1 and "good" or factor < 0.75 and "horrible" or "mid" end
  return "unknown"
end
```
Called with `ns = #pool[name].r`, `sr = C.medianRaw(pool[name].r)`, `factor = Core.sfxFactor(pool[name].f)` (`Core.lua:420-427`: nil under 10 samples, clamped 0.25-4), `nf = #pool[name].f`. For armor the recomputed factors equal `db.sfx` (365 of 365 on the real file), so one path serves armor and weapons. A suffix-less key (`"0"`) has class `"none"` (never stored).

### 5.4 Computed once per snapshot, session only
- Explore's job computes the classes in its first two phases (7.2) and stores **new** `QF.sfc[house] = { t = snap.t, cls = { [pool] = { [name] = class } }, why = { [pool] = { [name] = { ns, sr, factor, nf } } } }` (session memory, not saved: nothing new in the saved file, no migration, no fresh-install case).
- **New** `QF.sfxClassOf(house, class, sub, name)`: `"none"` for name nil or `"0"`; else
  ```lua
  local m, pool = QF.sfc[house], Core.sfxPool(class, sub)
  return m and m.t == snap.t and pool and m.cls[pool] and m.cls[pool][name] or "unknown"
  ```
  so a stale or missing table, an item with no pool (a suffixed fishing pole, sub 20; misc, sub 14) and a name with no samples in its pool (a suffix seen only on items showing one suffix name, `Core.sfxSamples` gives those none) are all `"unknown"`, never nil. Data.lua owns `QF.sfc` (declared beside the other memos); `QF.onScanDone` clears it for that house.
- Cost: one more decode of each snapshot item (the 0.3 sizing check measured 34-66 ms for all of them), sliced at 5 ms.
- Classes on the real file (from the investigation): Plate good = Holy Wrath, Bear, Knight, Physician, Healing, Gorilla, Tiger, Defender, Champion; Plate horrible = Monkey, Stamina, Power, Boar, Whale, Intellect, Wolf, Agility, Spirit, Owl, Defense, Falcon, all resistances; staff, ranged and wand all unknown.

### 5.5 Same-or-better
**Removed in 0.4.1** (docs/V31_SPEC.md 4.5): C.sameOrBetter and C.SFX_RANK are gone; no suffix is ranked against another for resale.
**New** `C.SFX_RANK = { good = 2, mid = 1, horrible = 0 }` and:
```lua
function C.sameOrBetter(myCls, theirCls)
  local a, b = C.SFX_RANK[myCls], C.SFX_RANK[theirCls] -- by class: good >= mid >= horrible
  return a ~= nil and b ~= nil and b >= a
end
```
"unknown" and "none" rank nothing, so an unknown suffix gets no better term. Never by the ask factor alone: factors are compressed (a type's top factor is about 1.3), so a suffix with its type's top factor never met a better one and fell back to fair, while a good suffix with a lower factor did; the class follows the sale ratio wherever 5 sales exist. On the real file this took out 3 steals whose resale was fair because their suffix had the top ask factor (Bear and Gorilla items with cheaper Knight or Physician copies listed). On the real file the class branch removed 3 ideas (Dreadblade, Deadly Kris, Warlord's Axe), all weapons whose equal-or-better suffixes list cheaper.

---

## 6. Supply and flooding

### 6.1 Inputs
`db.h[house]` (one history string per base item, one point per day from that day's last scan; `Core.decode` gives `{ d, n, med, ... }`). `d0 = Core.day(snap.t)`; the window is days `d0 - 7 .. d0`.
- `X.tot[d]` = the sum of `p.n` over **every** history key (pets included) for each day in the window: the day's total listings, since the day's last scan runs at different times.
- `X.sup[id][d] = { n = p.n, med = p.med }` for numeric keys and days in the window.

### 6.2 `C.supply(n, tot, prior)` (**new**, pure) -> `ratio, flooded, usual`
```lua
function C.supply(n, tot, prior) -- prior: { { n, tot } } for the days d0-7 .. d0-1 that have a point
  if not n or not tot or tot <= 0 or #prior < 4 then return nil, false end
  local shares, raw = {}, {}
  for i, p in ipairs(prior) do shares[i], raw[i] = p.n / p.tot, p.n end
  local usual = C.medianRaw(raw)
  if usual < 5 and n < 10 then return nil, false, usual end -- thin then and thin now: no judgement
  local ratio = (n / tot) / C.medianRaw(shares)
  return ratio, ratio >= 1.5 and n >= 10, usual
end
```
An item is **flooded** when its share of the day's listings is at least 1.5 times its usual share and it has at least 10 listings now; "usual" = the median share over the 7 prior days, with at least 4 of them. A usual count under 5 is judged only when the item has 10 or more listings now: an item that went from about 2 to 30 is the leveling wave on a thin item (88 such items on the real file, none holding a steal). No point on `d0`: not flooded, ratio nil. Limit: an item with fewer than 4 prior days (new to the market) is never flooded. Backing (2,570 items): at a ratio of 1.5 or more a listing sells within 2 days a third to a half as often (1.2 and 0.9 seen sales per 100 listings against 3.4 under 1.25), and the floor falls more often. 691 items are flooded on the real file.
- Explore's `X.flood(id)` -> `ratio, flooded, priceRatio`, memoized per pass: `local s = X.sup[id] and X.sup[id][d0]`; no `s`: `nil, false, nil`; else `C.supply(s.n, X.tot[d0], prior)`; `priceRatio` = `X.sup[id][d0].med / C.medianRaw(prior meds)` when 4 or more prior meds, else nil.

### 6.3 A group's supply trend (Search ideas)
For a bucket's set of items (10.2): `share_d = Σ X.sup[id][d].n / X.tot[d]` for each window day with `X.tot[d] > 0`; `usual = C.medianRaw(share_d of the prior days)` with at least 4 prior days (else no trend); `index_d = share_d / usual`; "now" = `index_d0`. Asks: the median over the bucket's items of their `priceRatio`. Shown in the card's tooltip and facts line (12.2); the score uses the flooded share (10.3), not the trend.

### 6.4 Not built
Distinct sellers are not in the data (the snapshot stores no owners): no seller count anywhere. Supply is per base item (history merges suffixes).

---

## 7. The whole-scan job

### 7.1 Kept from 0.3
`run()`, the 5 ms budget, yielding while `QF.scanState().running` or `QF.jobRunning()`, the fresh `c` when the ledger moves, `valid()`, `ensure()`, the dirty runs on `QF.onLive` and post/sold/expired/cancel log events, the `QF.onScanDone` reset and the progress line (`ExploreUI.lua:28-294`). The job starts only when Explore shows (never at login).

### 7.2 Phases of a whole pass (each unit well under 2 ms)
| Phase | Unit | Result |
|---|---|---|
| `classes` (**new**) | one snapshot item | its ask samples and sale ratios into `j.pools` (5.2) |
| `classify` (**new**) | one pool | `QF.sfc[house]` for that pool (5.3, 5.4) |
| `supply` (**new**) | one history key of `db.h[house]` (a key list taken at the start) | `X.tot`, `X.sup` (6.1) |
| `items` (kept) | one item, then one suffix name per unit | entries (7.3) and bucket counts (10.2) |
| `show` (kept) | the end | `X.state = "done"`, refilter, repaint |

The 0.3 `sales` and `found` phases, `refind`, `sigOf` and `findsOf` are deleted (their only users retire, section 11). A dirty run is `items` then `show` for the dirty items only: classes, supply and bucket counts are the scan's and stay (Limit: a live answer does not move them). Progress: `X.total = 2 × #snapshot items + #history keys`, `X.done` counts units of a whole pass; words "Reading your last scan: 41%. Sends nothing."

### 7.3 An entry (the unit of judgement, as 0.3)
One per item + suffix name: its cheapest other-seller listing in the snapshot, every part of the name merged, when `QF.fair` at that price has `f.v`, evidence Some or Solid and `price <= f.v` (`ExploreUI.lua:80-100`, kept). Added fields:
- `r, rTerm, rIn, rEv` = `f.r, f.rTerm, f.rIn, f.rEv`;
- `cls` = `QF.sfxClassOf(house, class, sub, name)`;
- `ratio, flooded, priceRatio` = `X.flood(id)`;
- `gate0` = the rule-independent gate: `Core.stealGate` (8.2) with `maxPct = math.huge, minProfit = -math.huge` (so only vendor, suffix, unknown, flooded or evidence can come back), its `profit = r and Core.profit(...)`: `r` is nil whenever every cap lands under 1s (a next copy under 2s), and `Core.profit` / `Core.band` must never see a nil value.
- 0.3's `fs`, `g`, `lo`, `hi`, `kind`, `p3`, `p4` are dropped.

### 7.4 Cost
The real file in the test world: 10,038 entries. The new phases add one decode of the snapshot and one of the history (each item once). Budget: no frame over 5 ms plus one unit; largest unit under 2 ms; whole pass on the real file reported by the real-data check (15.5).

---

## 8. Steals (Explore's first section)

### 8.1 Which listings
Every entry of the last scan (7.3: each item + suffix's cheapest listing by another seller) that passes **all** gates of 8.2 under the current rule. **Decision (default):** one row per item + suffix, its cheapest copy. A pricier copy of the same key is never a steal when the cheapest is not (its resale is capped by the same terms), and a cluster at one price is not a steal (the next copy is the relist cap). 0.3's Price gaps (buy the cluster) are retired.

### 8.2 `C.stealGate(x)` (**new**, pure) -> nil (passes) or the first failing gate, in this order
`x = { p, r, profit, rEv, cls, q, vendor, flooded, maxPct, minProfit }`
```lua
local EVR = { Thin = 1, Some = 2, Solid = 3 }
function C.stealGate(x)
  if x.vendor and x.p <= 1.25 * x.vendor then return "vendor" end
  if x.cls == "horrible" or ((x.q or 0) < 3 and x.cls == "mid") then return "suffix" end -- Uncommon: good suffixes only
  if (x.q or 0) < 3 and x.cls == "unknown" then return "unknown" end
  if x.flooded then return "flooded" end
  if not x.r or (EVR[x.rEv] or 0) < 2 then return "evidence" end
  if x.p > x.maxPct * x.r then return "price" end
  if x.profit < x.minProfit then return "profit" end -- x.profit is set whenever x.r is
end
```
- **Vendor:** price above 1.25 x vendor (`fx.vendor`; none or 0 passes). For req 45-60 green weapons the floor is the vendor price (Painbringer 4.68 vendor vs 4.71 floor).
- **Suffix:** good and none (no suffix) pass; mid passes on Rare and Epic only (ledger 251: "good suffixes, or blues and epics"; 18.9); horrible fails at every quality; unknown fails under Rare, and Rare and Epic pass with an unknown suffix (4 Rare gear items carry one, too few to class; no Epic does). **Decision (default): unknown fails too** (a deviation from "not horrible"): on the real file the only extra listings an "unknown passes" gate lets in are 4 weapons with no sale and no class term, priced against hopeful asks (Sharpshooter Harquebus of the Boar at 4.70 against 38.74; Wizard's Hand of Frost Protection at 10.00 against 24.99). The investigation already excludes them.
- **Deliberate deviations from the investigation's suffix test** (no effect on the real file, where both keep the same listings): Uncommon gear with no suffix passes (fixed-stat greens are judged on price like any item; the investigation failed them), and a Rare or Epic with a horrible suffix fails (a Rare of the Whale is still a bad suffix; the investigation passed it).
- **Flooded:** 6.2.
- **Evidence:** `rEv` at least Some. Every entry already has `f.ev` Some or better, so this only fails when `r` is nil.
- **Price and profit:** `p <= maxPct × r` and `profit >= minProfit`, `profit = r and Core.profit(p, r, { cut = opt.cut[house], deposit = e.dep, str = e.str })` (`Core.lua:741`; `e.dep` = the 8 h deposit, as 0.3). The rule: Explore's At most and Min profit boxes, which start at `QF.defaultRule()` (`opt.defaultMaxPct` 0.6, `opt.defaultMinProfit` 1g).

### 8.3 Ranking
Profit against resale, highest first; ties by `key` ascending. `L.steals` is rebuilt by `refilter()` from `X.entries` (one pass, no sort of the left-out until shown).

### 8.4 A row (Snipe's table look, `ExploreUI.lua:1342-1392` reused)
Columns (736 wide): **Item** 358 | **Price** 106 | **Resale** 104 (money, then pips) | **% of resale** 80 (the `vchip`, `Core.band(p, r)`) | **Profit** 88 (signed). With `r` nil (only left-out rows, gate "evidence") Resale, % of resale and Profit read "-" and `Core.band` / `Core.profit` are not called.
- Line 1: icon, the name `<base> <suffix>` in its quality colour, badges after it (12.1).
- Line 2 (12 px, `sec`, cut with "..." past the Item column): the reason, `Resale: <words of 4.5>`, e.g. "Resale: sells for 6g 10s (5 sales)".
- Click: selects (sends nothing), shows the detail strip (9.1). Hover tooltip: name; "4g 00s at your last scan, 25 min ago"; "Resale 11g 88s · Some evidence"; the reason; "Fair value 12g 67s"; when no sale stands behind the resale, "No sales seen: the resale is from listings only."; for a mid suffix (a Rare or Epic; never on a left-out row) "An average suffix for plate: it passes on a Rare or Epic, but sells for less than the good ones."; the saturation lines (12.1); "Click to see it below. Sends nothing."

### 8.5 "Show the ones left out (N)"
- A link under the table. `N` = the entries that are underpriced against **fair** under the same rule (`p <= maxPct × f.v` and `e.gain - e.p >= minProfit`: what 0.3 listed as Underpriced) and fail a gate. On the real file 519 (0.3 showed 521 ideas; 2 pass, 4.4, 5.5 and 8.2).
- Click: the table lists them instead (profit against fair, highest first), the link reads "Back to the steals (2)". Their line 2 (cut with "..." past the Item column) reads `Left out: <gate words>`:

| Gate | Words |
|---|---|
| vendor | `a vendor pays 4g 15s` |
| suffix | `a bad suffix for plate` (the pool word of 12.3); an Uncommon mid suffix: `an average suffix for plate` |
| unknown | `too little data on this suffix` (the strip adds the pool: "... for one-handed weapons") |
| flooded | `flooded, 2.1x usual supply (37 listed)` |
| price | `53% of resale, over your At most 50%` (the strip adds the resale words of 4.5) |
| profit | `only +40s 00c profit, under your Min profit` |
| evidence | `no resale value with enough data` |

- The link's tooltip counts them by the gate `C.stealGate` returns first, in gate order, parts with 0 left out: "Left out: 519 of 521 underpriced listings: 154 at the vendor price, 116 with a bad or average suffix, 19 with too little suffix data, 71 flooded, 159 not cheap against resale. Sends nothing." (Those are the real file's counts under 4.4 and 5.5; the investigation's per-mechanism counts overlap and are not these.)
- A left-out row selected: the strip shows its gate in full; Check now and Buy are hidden.

---

## 9. Buy in Explore

### 9.1 The detail strip (a selected steal)
Left column (x 12-440): name (14 px, quality colour); meta (12 px `sec`): slot · Req. N · type words (`metaOf`, kept); "Resale 11g 88s" (14 px) + pips + "Some evidence"; why (12 px, 2 lines): the reason of 4.5 as a sentence, plus "Fair value 12g 67s." when the term is not fair, plus "No sales seen: from listings only." when no sale stands behind it; "About +6g 90s profit after the 5% cut, at 34% of resale."; saturation (12.1). Right column (x 458-728): status (12 px, up to 2 lines), **Check now** (270 x 28), **Buy** (270 x 44), a note (9.5).
- Once Buy is armed for this steal (`QF.snipe.opened == V.d`, status "target"), the money lines come from the live judgement `e.judged` (9.3), not the snapshot: "Live price 4g 50s (was 4g 00s) · resale 11g 00s" and "About +5g 20s profit after the 5% cut, at 41% of resale." (the "was" part only when the prices differ). Buy never buys at a price the strip does not show.

### 9.2 Check now (exactly 1 item search)
The request Snipe sends for a row: `QF.openDeal(d)` (`Sniper.lua:445-457`): `SendSearchQuery(MakeItemKey(e.id), Buyout sort, true)`, refused while the AH is closed or the throttle is busy.
- Explore's handler first: AH closed: the button is disabled (tooltip "Open the Auction House"). Throttle busy: nothing sent, status "Busy: press again". Commodity (`GetItemKeyInfo(k).isCommodity`): nothing sent, "A commodity: buy it in Blizzard's Buy tab."
- `d` as 0.3's Snipe it (`ExploreUI.lua:523-541`): `row = { itemKey = k, key = Core.itemKeyString(k), min = e.p, qty = e.n }`, `id`, `key = tostring(e.id)`, `onlySfx = e.sfx or "0"`, `sfx`, `from = "explore"`, `at = GetTime()`, `name`, `quality`, `search` (name "Explore", the box rule, `minEv = "Some"`, `vendor = false`, `sim = c.simX`, empty lists, `text = ""`, ilvl 0), `f`, `v`, `st`, `slot`, `req`, `ilvl`, `vendor`, `vAt = e.p`, plus **new** `judge = function(unit, units) return judgeLive(e, unit, units) end`.
- Explore keeps `V.d = d`. It does **not** switch to Snipe (0.3 did). If the owner opens Snipe, its "From Explore" card (`UI.lua:1211-1215`) shows as today.
- One click = one `SendSearchQuery`; a second click sends a fresh one (each its own press).

### 9.3 The live re-judge (`Sniper.lua` `onItem`, changed)
- In the results loop (`Sniper.lua:470-481`), each counted same-suffix result also appends its unit price `math.floor(x.buyoutAmount / math.max(x.quantity or 1, 1))` to a local `units` (answer order: Buyout ascending, other sellers only: `containsOwnerItem` and `containsAccountItem` skipped as today).
- Arming: when `o.judge` exists, `armed = o.judge(unit, units)` replaces both of today's tests (`Sniper.lua:488-493`); otherwise today's rule, unchanged (Snipe rows, Price check).
- Not armed: `st.status = (o.judge and unit <= o.row.min) and "notdeal" or "gone"`. **New** `STATUS.notdeal = "Not a steal at the live price"` (fits 248 px).
- `judgeLive(e, unit, units)` (ExploreUI.lua, reads only): `f = QF.fair(tostring(e.id), e.id, QF.ctx(), unit, fx)` with `fx.sfx = e.sfx` (the listing left out of its own view); `t` = a copy of `f.rIn` with `t.next = units[2]` (the live next copy; nil when it is the only one), then capped by `mineLo[e.sfx]` as 4.3; `r, term = Core.resale(t)`; `profit = r and ...` as 8.2 at `unit`; `gate = Core.stealGate({ p = unit, r = r, profit = profit, rEv = f.rEv, cls = e.cls, q = e.q, vendor = fx.vendor, flooded = e.flooded, maxPct = F.maxPct, minProfit = F.minProfit })`; stores `e.judged = { unit = unit, units = units, r = r, term = term, t = t, profit = profit, gate = gate }`; returns `gate == nil`. `f.rIn` nil: not armed, `e.judged.gate = "evidence"`.
- `e.judged` is a new name: 0.3's `liveFair` and its `e.live` cache (`ExploreUI.lua:529-531`) are deleted with Snipe it.
- Limit: `QF.fair` at `unit` still sees the snapshot's `e.p` in the key's view when that copy sold; it only nudges `f.v`, which caps the resale only when it is the lowest term.
- The rule boxes: when At most or Min profit changes while Buy is armed for `V.d`, `judgeLive(e, e.judged.unit, e.judged.units)` runs again (reads only, sends nothing) and `QF.snipe.target` is cleared when it fails; the strip then reads "Not a steal at the live price" with its reason.

### 9.4 One Buy machinery for Snipe and Explore (`UI.lua`)
`createBuy` (`UI.lua:1566-1594`) becomes a factory; the Buy part of `tick` (`UI.lua:1512-1521`) becomes `paintBuy(b)`:
```lua
local buys = {} -- every Buy button; tick paints each
local function buyPost(self) -- PostClick: the bookkeeping, moved unchanged from createBuy
  local t = QF.snipe.target
  if not t or (self.mine and not self.mine()) then return end -- the same test as OnClick: nothing was sent
  self:Disable()
  pending = t
  QF.snipe.target = nil
  C_Timer.After(10, function() if pending == t then pending = nil; refresh() end end)
  if self.after then self.after(t) end
  refresh()
end
local function buyButton(p, w, h, o) -- o: { mine = fn or nil, idle = label, after = fn or nil }
  local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  -- RegisterForClicks, size, fonts, GetFontString width w - 28, no wrap: as createBuy
  b:SetScript("OnClick", function(self) local t = QF.snipe.target; if t and (not self.mine or self.mine()) then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)
  b:SetScript("PostClick", buyPost)
  b.mine, b.idle, b.after = o.mine, o.idle, o.after
  buys[#buys + 1] = b
  return b
end
```
`paintBuy(b)`: `t = QF.snipe.target`; `mine = not b.mine or b.mine()`; `fresh = t and mine and GetTime() - t.t <= 120`; then today's lines with `fresh`: `capped = fresh and not pending and overCap(t.buyout)`; `poor = fresh and GetMoney() < t.buyout`; `armed = fresh and not capped and not pending and QF.ahOpen and not poor`; label `not QF.ahOpen and AH_ONLY or pending and "Buying..." or capped or (fresh and poor and "Not enough gold") or fresh and ("Buy · " .. m(t.buyout, "exact")) or (mine and st.status == "opening" and "Checking...") or b.idle`.
- `mine` is a pure read (it compares `V.d`, `QF.snipe.opened` and `V.sel`), so the OnClick keeps P13; the disabled button is the first guard, this test the second.
- Long cap labels such as "Over your daily cap (1,000g)" are cut with "..." in Explore's 242 px label (accepted).
- Snipe: `buy = buyButton(p, 440, 44, { idle = "Click a deal to check it, then Buy" })`, placed as today (`p.buy` kept).
- Explore: `buyButton(strip, 270, 44, { mine = function() return V.d ~= nil and QF.snipe.opened == V.d and V.sel.steals == V.d.ekey end, idle = "Check now first", after = function() V.buying = V.d end })`.
- `tick` paints every button in `buys`; Explore also calls `ui.paintBuy` in its refresh and registers `QF.onTarget` to repaint while shown.
- So one OnClick line holds the only `PlaceBid` in the addon; the same `pending` means one purchase at a time across both tabs; the caps (`overCap`, `UI.lua:1410-1416`), enough gold, the 120 s freshness and the AH check apply to both. The shared target means Snipe's Buy is armed too after Explore's Check now (same listing, same rules).
- Exported: `QF.ui.buyButton`, `QF.ui.paintBuy`, `QF.ui.STATUS`.

### 9.5 Status words in the strip
While `QF.snipe.opened == V.d`: `ui.STATUS[st.status]` ("Checking...", "Ready to buy", "Sold out: someone bought it", "Sold out: next one isn't a deal", "Not a steal at the live price", "Only other suffixes listed now", "Busy: press again"), plus for notdeal and gone the live reason from `e.judged` on a second line (`"Its next copy now lists at 4g 90s."`, words of 4.5 where the term changed, or "It is flooded." etc. per gate). Otherwise "Check now looks it up: 1 search." The note under Buy: "Buy buys this one listing from another seller."
- "Ready to buy" shows only while `QF.snipe.target` exists for `V.d` (status "target" alone is not enough: PostClick clears the target and leaves the status) and the answer is at most 120 s old; after that: "Check now again: the live price is over 2 minutes old." The strip's live money lines follow the same 120 s.
- A box change re-judges the live answer whenever there is one (armed or not) and disarms only an armed Buy; a notdeal or gone answer that passes the new rule reads "Passes your new rule: Check now again."
- `V.buying` is set by Buy's `after`. While it is set and `pending` is: "Buying...". On `AUCTION_HOUSE_SHOW_ERROR` or the 10 s timeout (pending cleared, no purchase): "The purchase did not go through. Check now again." On a purchase: 9.6. `V.buying` is cleared in all three cases.

### 9.6 After a buy
- `AUCTION_HOUSE_PURCHASE_COMPLETED`: UI.lua's handler prints "Bought ..." and clears `pending` (`UI.lua:2886-2898`, unchanged); Data.lua books the buy from the item search's auction cache (`Data.lua:988-1023`): the Ledger books it as today.
- Explore's `QF.onLog` handler: an `e == "buy"` record matched first by the auction id Buy was pressed on (`V.bid`), else by the key's item and suffix name, sets the entry bought; `refilter` leaves bought entries out of Steals; the strip reads "Bought for 4g 00s. It is in your Ledger."; `V.buying` is cleared. When `AUCTION_HOUSE_PURCHASE_COMPLETED` arrives with no log record (the auction cache missed it), the entry is still marked bought and the strip reads "Bought for 4g 00s." without the Ledger claim. Bought entries last for the snapshot: a new pass of the same snapshot keeps them. No Bought list (ledger 254).

---

## 10. Search ideas (Explore's second section)

### 10.1 Buckets (candidates)
`C.reqBand10(req)` (**new**): nil when `req` is nil or <= 0; `1, 9` under 10; `50, 60` from 50; else `req - req % 10, that + 9`. `bucketOf(fx, name)` (ExploreUI.lua) for gear only (class 2 or 4), `req` = `fx.req` (unknown: no bucket):
| Quality | Bucket key | Suffix rule |
|---|---|---|
| Epic (4) | `"E"` | any (Epic gear, any level) |
| Rare (3) | `"R." .. class .. "." .. lo` | any |
| Uncommon (2) | `"U." .. pool .. "." .. lo` | `QF.sfxClassOf(...) == "good"`; armor pools only for the `Core.TYPE_NAMES` subs (1, 2, 3, 4, 6, 0) |
Fixed, non-overlapping bands, no slot dimension. **Decision (default):** no merged bands and no slots: a wider bucket always scores higher (deals per day add up), and slots thin the evidence. The cost: an idea spread thinly over several bands (the investigation's Jewelry 20-49, 1 steal per band) never shows. Asked of the owner (18.5) rather than built.

### 10.2 What each bucket counts
- **Listings, seen sales (whole pass only, in `decode`):** for each suffix name of the item with other-seller listings: `L += #others`; for every suffix key of the item, a sold-out name too (sales empty a name's listings): `S +=` the number of "seen" outcomes of `QF.itemKeys(id, c)[name]` (memoized keys, reads); `flL += #others` when the item is flooded; the item into `items`. The market rate over all gear names: `X.mL`, `X.mS` the same way. Real file: 87,776 listings, 1,914 seen sales, 2.2 per 100.
- **Steals now (`U`):** the current steals in the bucket (flooded ones are never steals), with their profits.
- **Your flips:** `QF.ledger().flips`, not farmed, `sellT` within the last 14 days, `f.house == X.house` or nil (an old record), key -> item facts and suffix name -> `bucketOf`; their `profit`. `days = max(1, min(14, (now - the oldest such sellT) / 86400))`: **one value over every qualifying flip of the house**, not per bucket (a bucket whose 10 flips fell on one day still divides by the house's days).

### 10.3 `C.ideaScore(b, mST, days)` (**new**, pure) -> `score, shown`
```lua
function C.ideaScore(b, mST, days) -- b = { U, flips, profits, L, S, flL }
  local profit = C.medianRaw(b.profits) or 0
  local st = b.L > 0 and b.S / b.L or 0
  local flood = b.L > 0 and b.flL / b.L or 0
  local w = mST > 0 and math.min(2, st / mST) or 0
  local score = (b.U + b.flips / days) * profit / 10000 * w * (1 - flood)
  return score, score > 0 and (b.flips >= 10 or b.U >= 2), { profit = profit, st = st, flood = flood }
end
```
Deals per day x typical profit (gold) x min(2, sell-through / market) x (1 - flooded share); shown only with at least 10 own flips or 2 steals now. Three more bars, in ExploreUI.lua's card pick:
- **Steals-only bar:** without 10 of your flips, a card needs 3 steals now, or 2 where the group sells at least as fast as the market (`w = st / mST >= 1`); and some seen sales (a group with none scores 0).
- **Flood bar:** a bucket with a flooded share of 40% or more is shown only with 10 or more of your own flips in it (your flips prove it pays even flooded; steals alone do not).
- **Order:** the shown buckets not covered by a saved search (10.5) first, by score, then the covered ones by score (ties by key). **At most 5, fewer when fewer qualify, never padded.**
- Expected on the real file under the investigation's steals (21; checked with this exact score): Plate 50-60 (86.0; 164 flips, 3.78g, 7.5 per 100, 51% flooded; covered), Plate 40-49 (35.1; covered), Cloth 40-49 (9.1), Leather 40-49 (2.8); Leather 50-60 (2.0, 42% flooded, no flips of note) is now held back by the flood bar. With 4.4, 5.5 and 8.2 (2 steals) the real-data check (15.5) shows 2 cards: Plate 50-60 (80.1, covered) and Plate 40-49 (31.9, covered); Cloth 40-49 (2 steals, sells 2.1 per 100 against a 2.2 market) is held back by the steals-only bar. No Rare or Epic card (0 steals; Rare armor 50-60 is 64% flooded and sells 0.3 per 100).

### 10.4 A card (736 x 80)
The text column is x 12-480 (about 468 px); **Add to Snipe** (secondary 120 x 28) and **Edit first** (quiet 104 x 28) sit at the right (x 492-724), a note under them after a save. Lines (each cut with "..." past the text column):
- **Name** (14 px, gold, y + 6): `<kind> lo-hi · good suffixes`; e.g. "Plate 50-60 · good suffixes" (Uncommon is implied), "Rare weapons 50-60", "Epic gear". Kind words: the pool words of 12.3 capitalised; Rare: "Rare armor" or "Rare weapons". Badges after it: `Flooded` (12.2), `In your searches` (10.5).
- **Saturation** (12 px, y + 26), first so it is never the part cut: "51% flooded · supply 1.2x usual · prices 11% under usual" (each part when known; flooded share only when 10% or more; no trend: "supply: too few days of data").
- **Reason** (12 px, y + 42): parts joined by " · ": "164 flips in 7 days" (when > 0), "2 steals now" (when > 0), "3g 78s typical profit" (whole silver), "sells 7.3 per 100 listed (market 2.2)".
- **Suffixes** (12 px `sec`, y + 58): "Suffixes: Bear, Physician, Champion, Knight +5" (the first 4 good names: by sale ratio where 5 sales exist, then by factor; "+N" for the rest; Rare/Epic: "Any suffix").
- Saturation words: "51% on flooded items · ...". The reason and suffix lines run the full card width under the buttons (712 px) unless the card shows its saved note (468).

### 10.5 "In your searches"
The card's evidence = its steals and its flips' keys (distinct item + suffix), each as `C.searchFinds`'s listing (`{ class, sub, inv, q, req, ilvl, sfx, name }`, today's `itemOf`). For each saved search (sent as Snipe sends it, today's `searchQs`), the share it finds. The best share >= 0.75: the badge `In your searches` and the card sorts after uncovered ones (10.3); tooltip "Your Plate search already finds 93% of what this idea is built on. Add to Snipe saves this one as its own search." Recomputed at every refilter (at most 5 cards, a few hundred tests). On the real file the Plate 45-60 search covers both plate cards.

### 10.6 Add to Snipe (sends nothing)
- `s = QF.ui.blank()` (`UI.lua:1810-1815`), then: `classes` = armor `{ 4, { class = 4, sub = sub } }`; weapons role `{ { class = 2, sub = x } ... }` for every sub of that role in `C.WEAPON_ROLE` (ascending); Rare armor `{ 4 }`, Rare weapons `{ 2 }`; Epic `{ 4, 2 }`. `qualities = { q }`. `minLevel, maxLevel` = the band (Epic 0, 0). `suffixes` = the pool's good names, sorted (Uncommon only; else `{}`). `maxPct = F.maxPct`, `minProfit = F.minProfit`, `minEv = "Some"`, `sim = opt.sim`; `rotate`, `sound`, `vendor` as `blank()`.
- `name`: "Plate 50-60 good suffixes", "1H weapons 40-49 good suffixes", "Rare armor 50-60", "Epic gear"; taken: " 2", " 3", ... (as `secondSearch`, `UI.lua:2135-2150`).
- `table.insert(QF.db.searches, s)`. Card note: 'Saved "Plate 50-60 good suffixes" to Snipe. Sent nothing.'; the card then shows `In your searches`, and its Add to Snipe reads "Saved" and stays disabled until the card set changes (a new pass or refilter that changes the cards). The save does not re-sort the cards (the saved one is covered now and would sort last, moving another card under the pointer): they keep their places until the next pass or a rule box change, so a double click saves once. Works with the AH closed (it only saves).
- How Snipe judges it: by fair value in this build, by resale from ledger 258 (same 0.4.0 update), which moves every Snipe search, so no per-search flag is needed. Until 258 is built the card tooltip adds: "Snipe judges by fair value for now, so it may star some listings Explore leaves out."

### 10.7 Edit first (sends nothing)
The same table without saving: `QF.ui.newSearch(t, "From Explore: check it, then Save. Nothing is kept until you do.")` (`UI.lua:2754-2758`): Snipe tab, editor prefilled. Disabled with the AH closed (the editor lives on the Snipe tab): tooltip "Open the Auction House: the editor lives on the Snipe tab." A weapons card's subclass list shows as "N more filters" in the editor (as 0.3, `docs/V2_PHASE5_SPEC.md` 10).

---

## 11. What goes, what stays

| Retired | Why |
|---|---|
| Where the flips are, Underpriced, Price gaps, Sells fast (tables, preview, gap detail, sells bar, their footnotes) | Steals and Search ideas replace them; their totals added false ideas (the first group's 154.93 g was 14 vendor-floor weapon ideas, none kept by rule R) |
| Like, Type, Slot, Quality, Req., Suffix filters and the pick list | Steals are few (about 14) and ranked; the categories are what Search ideas give. Fewer controls, nothing hidden |
| Snipe it (switch to Snipe) | Check now + Buy in place (9) |
| Save as search, Search in Snipe | Add to Snipe and Edit first (10.6, 10.7) |
| Not in your searches, Risky badges | "In your searches" on cards; Risky's trap check stays in Snipe and Price check |
| `UNIT.sales`, `UNIT.found`, `refind`, `sigOf`, `findsOf`, `notInWhy`, `ownSales`, `cheapestOf`, `X.sales`, `X.byGroup`, `X.groupOf`, `X.cheap` | their views retired |
| `C.exploreBand`, `C.exploreGroupKey`, `C.exploreFilter`, `C.exploreGroups`, `C.priceGap`, `C.sellsFast`, `C.searchWants` and their core tests | their only callers retired |

Stays: **At most N% of resale** and **Min profit** (the rule both sections use; session only; start at `QF.defaultRule()`), the explainer and its tooltip, Scan now on the cards, the GET_ITEM_INFO_RECEIVED repaint (names only, `ExploreUI.lua:1590-1601` without the `fs` lines), the login summary (no Explore count, `Mail.lua` unchanged), the spending caps (9.4) and the Ledger card's Spent today line, Snipe's "From Explore" card.

---

## 12. Saturation, in plain words

### 12.1 Steals
Badges (display order; dropped when short of room in this order: quality, N listed (the strip says it too), Good suffix (the strip's meta line says it too); Supply never drops). A name cut for the badges keeps its suffix: "Arachnidian Brac... of Holy Wrath". The strip's meta line ends with the class: "good suffix", "average suffix" or "bad suffix".
| Badge | Kind (colours) | When | Tooltip |
|---|---|---|---|
| `Good suffix` | `vendor` (green) | `cls == "good"` | "of the Knight sells well on plate: 1.3x the item's usual price (11 sales)." (or "... asks run 1.2x the item's usual price (40 listings)" when classed by factor) |
| `Rare` / `Epic` | **new** `rare` (`0a1830`, `1f4a80`, `5aa8ff`) / **new** `epic` (`1e0a2e`, `5e2a8a`, `c88cff`) | q 3 / 4 | "A Rare item: judged on its price; any suffix but a bad one." |
| `3 listed` | `crowd` | `n >= 2` | "3 listed by other sellers at your last scan, from 4g 00s. More copies at once can be slow to resell." |
| `Supply up` / `Supply 1.8x` | **new** `supply` (`2a1200`, `7a3600`, `ff9a40`, a deeper amber than `crowd`) | `ratio >= 1.25` ("Supply 1.8x" from 1.5x; an item with under 10 listed is not flooded, so a steal can carry it) | "This item has 1.3x its usual share of listings: it may resell slower." |
`uncollected` keeps its Snipe meaning only. Strip saturation line (fits the 428 px column): "2 listed · supply 1.1x usual · prices 5% under usual" (each part only when known; "supply: too few days of data").

### 12.2 Search ideas
`Flooded` badge (`risky` colours) when the flooded share is 40% or more (such a card shows only with 10+ of your flips, 10.3): "51% of this group's listings are on items with at least 1.5x their usual supply. Steals there are left out; expect slower resale." Card tooltip adds the daily supply: "Supply by day (1.0 = usual): 0.7 0.7 0.8 1.0 1.0 1.1 1.3 1.2".

### 12.3 Pool words
4.1 cloth, 4.2 leather, 4.3 mail, 4.4 plate, 4.6 shields, 4.0 jewelry & other, other armor "armor"; W.1H one-handed weapons, W.2H two-handed weapons, W.staff staves, W.ranged ranged weapons, W.wand wands.

---

## 13. The page (panel coordinates, Size 100%, y down from the panel top)

### 13.1 Rows
| y | Part |
|---|---|
| 70-90 | Explainer (12 px, 590 wide): "Steals and search ideas from your last scan of 87,776 listings, 25 min ago." Tooltip: listings, item + suffix groups, entries, left out (your own, pets, unnamed suffixes, no item data), a Rare and Epic line computed from the entries ("Rare and Epic: 35 underpriced in this scan, 0 steals: their copies sit at one price, or they are flooded."), "Sends nothing." Right: Min profit box (kept, `ExploreUI.lua:1119-1128`). |
| 94-124 | Section switch `ui.seg` with two parts "Steals" 150 and "Search ideas" 170, each with its count ("-" while running); right: "At most [60] % of resale" (box 36 wide, 1-100). |
| 128-382 | Steals: the table (head 26, 6 rows of 38, scroll track). Ideas: cards at y 128 + 88 (i - 1), 80 tall (the fifth ends at 560). |
| 388-404 | Steals: "Show the ones left out (N)" link (or "Back to the steals (N)"). |
| 410-566 | Steals: the detail strip (736 x 156; 9.1), hidden with no selection. |
| 574-590 | Footnote (12 px `sec`): Steals "From your last scan, 25 min ago: some may have sold. Check now looks one up (1 search); Buy buys it." Ideas: "Built from your flips of the last 14 days and the steals now. Add to Snipe saves a search; it sends nothing." Busy / commodity words replace it in amber until the next click. |

The first steal is selected automatically (no request). Room checks: strip right column 270 wide holds "Buy · 999g 99s 99c" at 16 px; card names are cut so the badges stay whole, keeping at least 200 px of name; badges drop `In your searches` before `Flooded`; a left-out row's line 2 and a steal's reason are cut with "..." past the 358 px Item column; the strip's status has 2 lines.

### 13.2 States (a card replaces the section area, as 0.3's `cardOf`, `ExploreUI.lua:1061-1084`)
| State | Title / body | Button |
|---|---|---|
| No scan (fresh install) | "Explore needs a scan" / as 0.3 | Scan now |
| Scan older than 2 days (`Core.snapFresh` false) | "Your last scan is too old" / as 0.3 | Scan now |
| Pass running | "Reading your last scan" / "41%. It sends nothing; steals and ideas show when it ends." | none |
| No steals, some left out | "No steals in your last scan right now" / "All 521 underpriced listings were left out: 154 at the vendor price, 116 with a bad or average suffix, ... Show the ones left out to see why." plus the Rare and Epic line when any were underpriced (counts as the left-out tooltip, 8.5) (card y 128-382; the link stays) | none |
| No steals, only your boxes keep them out | "No steals in your last scan right now" / "12 listings under fair value, none at At most 60% and Min profit 1g: raise At most or lower Min profit to see more." | none |
| No steals, nothing underpriced | "No steals in your last scan right now" / "Nothing in it is under its fair value with enough data. Scan again later." | none |
| No search ideas | "No search ideas yet" / "An idea needs 10 of your own flips in one group within 14 days, or steals in it now (3, or 2 where it sells as fast as the market). It also needs sales seen in the group, and a flooded group needs the 10 flips. Your flips in 14 days: 12." plus the Rare and Epic line ("Rare and Epic: 35 underpriced in this scan, 0 steals (left out: ...)." ) | none |
| AH closed (floating panel) | not a card: everything reads; Check now, Buy and Edit first disabled ("Open the Auction House"); Add to Snipe works | - |
Rows 94-124 are hidden in the first two states, as 0.3.

### 13.3 Fresh install and thin data
- No scan: the no-scan card; nothing runs.
- First scan, no history before it: `C.supply` has fewer than 4 prior days, so nothing is flooded and every trend reads "supply: too few days of data".
- No seen sales yet (they need two scans a few hours apart): classes come from ask factors only (20+ samples), so most weapon suffixes are unknown and fail the suffix gate; resale uses the substitutes only.
- No flips: ideas only from 2+ steals in a bucket.

### 13.4 Every click and what it sends
| Control | Sends |
|---|---|
| Section switch, row, left-out link, At most, Min profit, hover | nothing |
| Check now | 1 `SendSearchQuery` (AH open, throttle ready), else nothing |
| Buy | 1 `PlaceBid` (P13 button, PostClick bookkeeping) |
| Add to Snipe, Edit first | nothing |
| Scan now (state cards) | 1 `ReplicateItems` via `QF.startScan()` |

### 13.5 Other suites' words
`glue_fresh_test.lua:648-651`: the no-scan card keeps its words; the explainer with no scan becomes "No scan yet: Explore finds steals and search ideas in your last full scan."

---

## 14. Data kept (session only; nothing new saved)
`X` (QF.explore): `state`, `house`, `snapT`, `n`, `simX`, `today`, `at`, `stale`, `entries`, `byId`, `names`, `bySim`, `dirty`, `total`, `done`, `noName`, `noFacts`, `keys`, **new** `tot`, `sup`, `fl` (flood memo), `b` (buckets: `L`, `S`, `flL`, `items`), `mL`, `mS`. `QF.sfc` (5.4). `L` (refilter): `steals`, `left`, `gates` (counts), `cards`. `V`: `section` ("steals" | "ideas"), `showLeft`, `sel` (`steals`, `left`), `d`, `buying`, `note`.

---

## 15. Tests

### 15.1 `tests/core_test.lua` (pure; boundaries on both sides)
| Test | Checks |
|---|---|
| `resale_sales_branch` | 3 sales of the item: min(fair, sale, next - 100); better and sim ignored; term "sales" / "next" / "fair"; next nil. Prices carry copper (next 50050 gives 49900, so `- 100` -> `- 1` fails), and `rTerm` is asserted on each tie |
| `resale_thin_sales` | 2 sales of the item, or 3 on similar items: better and sim cap it too; 3 of the item: they do not |
| `resale_caps_branch` | no sale: each of next, better, sim - 100 can set it; a tie keeps the earlier term (asserted by `rTerm`); copper-bearing inputs floored to silver; result <= 0 -> nil (next 15000: nil); fair nil -> nil |
| `resale_nil_gate` | `r` nil with `f.v` set: `C.stealGate` returns "evidence" and nothing calls `Core.profit` or `Core.band` with nil (no error) |
| `medianRaw` | odd, even (unfloored mean), empty nil |
| `sfxClass_bounds` | ns 5 vs 4; sr 0.8 good, 0.7999 mid, 0.4 mid, 0.3999 horrible; nf 20 vs 19; factor 1.1, 1.0999, 0.75, 0.7499; sales branch wins over factor; nothing: unknown |
| `sameOrBetter` | by class only (good >= mid >= horrible; equal counts; unknown or none never, on either side) |
| `supply_median_share` | the usual share is the median of the prior shares, not their mean or last |
| `sfxPool_roles` | every `C.WEAPON_ROLE` sub; sub 14 and 20 nil; armor `"4.0"`, `"4.6"` |
| `supply_flood` | ratio 1.5 with n 10 flooded; 1.4999 not; n 9 not; 3 prior days nil; usual 4.5 with n 9 nil; usual 2 with n 30 flooded; shares, not raw counts, set the ratio (a day with double totals) |
| `reqBand10` | 1, 9, 10, 49, 50, 60, 0 and nil |
| `stealGate_order` | each gate alone at its boundary: p = 1.25 x vendor fails, + 1 passes; horrible fails at q 2, 3 and 4; mid fails at q 1 and 2 (before the flood gate), passes at q 3 and 4; unknown fails at q 2, passes at q 3 and 4; none passes at q 2; flooded; rEv Thin; p = maxPct x r passes, + 1 fails; profit = minProfit passes, - 1 fails; the first failing gate is returned |
| `ideaScore` | the real file's Plate 50-60 inputs give 86.0 +- 0.1; the min(2, ...) cap; flooded share 1 gives 0; flips 10 / 9 and U 2 / 1 for shown; score 0 never shown |

### 15.2 `tests/glue_explore_test.lua` (rewritten on its mock world: every API call recorded; a query outside a press, with the AH closed or busy, twice in a press, or a restricted call outside an OnClick that has a PostClick is a violation)
Fixture: the 0.3 Plate mockup items plus a 2H weapon with a horrible suffix at the item floor, an item at the vendor price, a flooded item (8 history days), a Rare no-suffix item, an unknown-suffix weapon with hopeful asks, a suffixed fishing pole (no pool), a suffix seen only on an item showing one suffix name, an entry whose next copy is 1s 50c (resale nil), a key with a partial live answer (one price, n 4), a key you list one copy of below the resale, seen sales on two keys, 12 flips in one bucket and 2 flips of house G in it, a bucket 45% flooded with 2 steals and no flips, a saved Plate search.
| Test | Checks |
|---|---|
| `fresh_install_explore` | the no-scan card; nothing sent; a scan fills Steals |
| `explore_job_phases` | classes, classify, supply, items, show in order; `QF.sfc` set for the snapshot's `t`; units under 5 ms frames plus one; no unit while a scan runs or the login job does |
| `explore_classes` | the fixture's suffixes get good / mid / horrible / unknown; weapons pooled by role; the fishing pole and the no-samples name come back "unknown" (never nil) and land in left-out as "unknown"; a stale `QF.sfc` gives "unknown" |
| `explore_resale_fields` | an entry's `r`, `rTerm`, `rEv`; the listing left out (`next` = `p2`); the partial live answer takes `next` from `k.sp`, and without `k.sp` from the removed price; your own cheaper copy caps `next`; a key with sales uses them; Solid only with sales |
| `explore_steals_gates` | each fixture trap lands in left-out with its gate and words; the 1s 50c entry is left out as "evidence" with "-" cells and no error; the good-suffix steal passes; an Uncommon mid suffix is left out as "an average suffix for leather" (its sales term in the strip, no "it passes" line); Supply up from exactly 1.25x, its number from exactly 1.5x; ranked by profit |
| `explore_left_out_toggle` | N, the toggle, the tooltip counts, the reasons; the strip hides Check now and Buy |
| `explore_rule_boxes` | At most and Min profit change Steals and N; they start at the default rule; tightening At most while Buy is armed re-judges (nothing sent) and disarms it |
| `explore_check_now_one_request` | 1 `SendSearchQuery` on the generic key, Buyout sort; no tab switch; AH closed disabled; busy and commodity send nothing and say why |
| `explore_buy_p13` | after an answer: "Buy · price" armed; OnClick makes exactly one call, `PlaceBid`; PostClick disables, sets pending; a second click while pending does nothing (no second `PlaceBid`); Snipe's Buy greys too ("Buying..."); Explore's Buy clicked while the target is Snipe's (forced enabled): no call, no pending |
| `explore_buy_rejudge` | live next copy within reach: "Not a steal at the live price" with its reason; cheapest gone and next not a steal: "Sold out: next one isn't a deal"; cheapest gone and the next still a steal: armed at the next price, the strip shows "Live price ... (was ...)" and the live profit; the live next copy is `units[2]`, not `units[1]`; other suffix only; empty answer |
| `explore_buy_freshness_caps` | 120 s fresh, 121 s greyed; daily and item cap labels; not enough gold; AH closed |
| `explore_buy_failed` | `AUCTION_HOUSE_SHOW_ERROR` after Buy, and the 10 s timeout: the strip reads "The purchase did not go through. Check now again.", never "Ready to buy"; `V.buying` cleared |
| `explore_buy_other_row` | after selecting another steal: "Check now first", disabled |
| `explore_bought` | purchase completed: the buy is logged with the item's key; the steal leaves Steals; the strip's words |
| `explore_ideas_cards` | the fixture's bucket card with its name, saturation, reason, suffixes, badges; at most 5; none padded; the evidence bar (9 flips and 1 steal: no card); the 45% flooded bucket with no flips: no card; a covered card sorts after an uncovered one; house G's flips not counted; `days` is one value for the house |
| `explore_add_to_snipe` | sends nothing; one search with classes, qualities, levels, suffixes, rule; a taken name gets " 2"; works with the AH closed; the card then shows `In your searches` and its button reads "Saved", disabled: a second click saves nothing; a double click on the first card's button (not found again) saves once, the cards keep their places until the next pass or a box change, then sort again |
| `explore_edit_first` | sends nothing; the editor prefilled with the same fields and the From Explore note; Cancel keeps nothing; disabled with the AH closed |
| `explore_states` | stale at 3 days, running, no steals (all three bodies, with the Rare and Epic line), no ideas, AH closed |
| `explore_resale_terms` | each resale term through the pass (sales, next, better by class, sim), thin sales, `rTerm` on the entry |
| `explore_live_gates` | the live re-judge with the entry's flood, class and the boxes; a box change re-judges a notdeal answer ("Passes your new rule"); 120 s on the strip's money |
| `explore_bought_lasts` | bought kept over a new pass of the same snapshot, cleared on a new snapshot or house; the auction-id match; a purchase with no log record; another auction's purchase event or buy log while Explore's Buy is pending leaves the steal |
| `explore_check_again` | Check now again after an armed answer, the listing gone: "Sold out: someone bought it", the strip back to the scan's numbers (the old answer forgotten) |
| `explore_edges` | AH closed Check now; left-out gate words; meta and why lines; exactly 3 prior days: no price ratio, the cards' supply "too few days of data" (4 days: a number) |
| `explore_ideas_edges` | the steals-only bar, the score's caps and the card pick edges |
| `explore_invalidate` | scan done, live answer (dirty group only), post log, new day, 3 h, house, opt.sim (kept 0.3 tests, adapted) |
| `explore_fresh_c_on_ledger` | the ledger moving mid-pass gives the next unit a fresh `c` and memo; the same ledger keeps it (kept 0.3 test, adapted) |
| `explore_event_mid_pass` | a live answer after its item was judged in a pass: the pass ends, then its group's dirty run; the old rows stay shown (no progress card); no key twice; the final entries equal a fresh whole pass (kept 0.3 test, adapted) |
| `explore_late_name` | an uncached item's row reads "Item N ..."; a failed load changes nothing; its name shows one frame after `GET_ITEM_INFO_RECEIVED`, and a burst of names repaints once |
| `explore frames are made once`, `audit` | kept: no frame created on refresh; no rule 1/2 violation, AuctionHouseFrame untouched, only allowed globals |
| `snipe_rows_unchanged`, `snipe_it_same_suffix_only`, `snipe_explore_card` | kept: Snipe rows and Price check arm as before (no `judge`); the suffix filter; the From Explore card |
| `caps_still_work` | adapted to Explore's Buy; the Ledger card's Spent today line |

### 15.3 Other suites
- `glue_sniper_ui_test.lua:779-791` "source: PlaceBid appears once": PlaceBid once in UI.lua, in `b:SetScript("OnClick", ...)` exactly as 9.4; none in ExploreUI.lua or Sniper.lua.
- `glue_integration_test.lua:2626-2627` (ExploreUI.lua names no frame): kept.
- Every `tests/*_test.lua` and `tests/run.lua` green (551 at the start, the retired tests removed, the new added); `luac5.1 -p QuickFlips/*.lua` clean; the layout lint (16).

### 15.4 Mutation gate (each must make the named test fail)
| Where | Mutation | Killed by |
|---|---|---|
| `C.resale` | `- 100` -> `- 1`; `<` -> `<=` | `resale_sales_branch`, `resale_caps_branch` (copper prices, `rTerm` on ties) |
| `C.resale` | better or sim used under 3 sales of the item; better or sim skipped under thin sales; `ns >= 3` -> `ns >= 2`; next dropped; sim dropped; better dropped; no floor | `resale_sales_branch`, `resale_thin_sales`, `resale_caps_branch` |
| `C.sfxClass` | 5 -> 4; 0.8 -> 0.79; `< 0.4` -> `<= 0.4`; 20 -> 19; 1.1 -> 1.0; 0.75 -> 0.8; the factor branch first | `sfxClass_bounds` |
| `C.sameOrBetter` | `>=` -> `>`; unknown ranked as mid; always true (any suffix counts as better); ranked by ask factor | `sameOrBetter`, `explore_resale_fields`, `explore_resale_terms` |
| `C.supply` usual | mean or last prior share in place of the median | `supply_median_share` |
| Card pick | the steals-only bar dropped (3 -> 2, `w >= 1` dropped); seen sales not required | `explore_ideas_edges` |
| Bought | `X.bought` wiped every pass; the auction-id match dropped (event or log); the purchase event ignored | `explore_bought_lasts` |
| Check now | the last answer's `e.judged` kept on a new Check now | `explore_check_again` |
| Job (7.1, 11) | no fresh `c` when the ledger moves; events during a pass never re-run; a dirty run keeps its items' old entries; the late name not stored, not repainted, repainted per name, or `ok == false` read as loaded | `explore_fresh_c_on_ledger`, `explore_event_mid_pass`, `explore_late_name` |
| Supply | 4 -> 3 prior days for the cards' trend or the price ratio; Supply up at `> 1.25`; its number at `> 1.5` | `explore_edges`, `explore_steals_gates` |
| Words | the `sim` term with the full suffix name; mid called bad; the "it passes" line on a left-out mid | `explore_left_out_toggle`, `explore_steals_gates` |
| Live re-judge (2) | re-judged only while armed; 120 s dropped from the strip's money | `explore_live_gates` |
| `QF.sfxClassOf` | the `t == snap.t` test dropped; nil returned for a missing name or pool | `explore_classes` |
| `C.supply` | 1.5 -> 1.4; `n >= 10` -> `n > 10`; 4 -> 3 days; the thin test back to `usual < 5` alone; raw counts in place of shares | `supply_flood` |
| `C.stealGate` | `<= 1.25` -> `< 1.25`; unknown passes; horrible passes at q 2 or at q 3; mid passes at q 2; mid fails at q 3; Rare not exempt from unknown; flood skipped; `>` -> `>=` on price; `<` -> `<=` on profit; profit read before the evidence test | `stealGate_order`, `resale_nil_gate` |
| `gearFair` | the listing not left out of `next`; `k.lo` from the first price; similar-item sales ignored; `k.sp` ignored on a partial answer; `mineLo` ignored; `mineLo` your first copy, not your lowest (two suffix parts) | `explore_resale_fields`, `explore_resale_terms` |
| `C.ideaScore` / card pick | the `min(2, ...)` cap removed; `(1 - flood)` removed; evidence bar 10 -> 9 or 2 -> 1; flood bar removed; covered cards not sorted last; `days` per bucket; other house's flips counted; more than 5 cards; padding to 5 | `ideaScore`, `explore_ideas_cards` |
| Check now | without the AH-open test; without the throttle test; sending twice; a left-out row can Check now | `explore_check_now_one_request`, `explore_left_out_toggle` |
| Buy | bookkeeping moved into OnClick; PlaceBid in PostClick; `mine()` ignored in paintBuy, OnClick or PostClick; 120 -> 121; caps skipped for Explore's Buy; `poor` removed; `pending` ignored; `QF.ahOpen` dropped from armed; `o.judge` ignored (armed by `row.min`) | `explore_buy_p13`, `explore_buy_freshness_caps`, `explore_buy_other_row` |
| Live re-judge | `units[1]` used as the next copy; `e.flooded` or `e.cls` left out of the live gate; the default rule in place of Explore's boxes; profit at `e.p` instead of `unit`; the strip's money from the snapshot once armed; no re-judge on a box change | `explore_buy_rejudge`, `explore_rule_boxes` |
| Strip after a failure | "Ready to buy" from the status alone; `V.buying` not cleared | `explore_buy_failed` |
| Add to Snipe / Edit first | any request sent; the suffix list empty; saving on Edit first; Add to Snipe left enabled after a save; the cards re-sorted right after a save; the pin kept over a pass or a box change | `explore_add_to_snipe`, `explore_edit_first` |

### 15.5 Real-data check (outside the repository)
A script kept with the owner's working notes, not in the repository, loads the built addon in the glue test world over a copy of the saved file. It prints, with item names only (no ledger lines, no names of people):
1. world violations (must be 0);
2. Steals count (expected 2 under 4.4's thin-sale decision, 5.5's class rank and 8.2's good-only rule for Uncommon: 2 good, both Uncommon) and the top 10: name, suffix, price, resale, profit, % of resale, term, evidence;
3. left-out counts by first failing gate (expected: 519 of 521; 154 at the vendor price, 116 with a bad or average suffix, 19 with too little suffix data, 71 flooded, 159 not cheap against resale (153 price, 6 profit));
4. the search idea cards: name, score, reason, facts, badges (10.3);
5. timing: with `debugprofilestop` replaced by `os.clock() * 1000` (1 ms steps; the mock UI is slower than the game's, and single 15-21 ms frames land in any small function, so they are the machine, not a unit), a fresh pass (`X.stale = true`, page hidden and shown) pumped one frame at a time: frames, total ms, the longest frame, the largest unit.
Known, harmless differences from the investigation's inputs (none changes a steal on the real file; do not chase them): the non-gear sale is `Core.fair`'s `f.vs` (scan sales under half the level dropped, plus your own, last 10), not the item's seen plus sold outcomes; the 5.2 sale-ratio median uses `Core.median` (floored) and has no quality filter, where the investigation's armor tables used an unfloored median (the recomputed factors still match 365 of 365); the suffix gate's two deviations (8.2). Any other difference is explained in the report.

---

## 16. Layout preview states (`tests/layout_preview.lua`)
Fixture: `QF.explore` filled directly (entries with `r`, `cls`, `flooded`, `gate0`; `X.b`, `X.mL`, `X.mS`) and `QF.sfc` set; no player names. Each state lints with only `panel>tabBar` lines (the preview renders Size 100%; the panel scales as a whole at 115% and 130%).
`explore_steals` (first selected, strip) · `explore_steal_long` (longest name with all four badges, quality dropped first) · `explore_steal_checking` · `explore_steal_armed` ("Buy · 12g 34s 56c") · `explore_steal_capped` · `explore_steal_notdeal` (status and reason, 2 lines) · `explore_steal_live` (armed at a live price other than the snapshot's: "Live price ... (was ...)") · `explore_buying` ("Buying...") · `explore_bought` ("Bought for ... It is in your Ledger.") · `explore_buy_failed` · `explore_busy` (the busy and commodity footnotes in amber) · `explore_left_out` · `explore_left_long` (the longest left-out line 2: "Left out: Nature's Wrath version lists at 99g 99s 99c") · `explore_left_selected` (a left-out row's strip: gate in full, no buttons) · `explore_ideas` (5 cards) · `explore_idea_long` (longest name with both badges) · `explore_idea_flooded_reason` (a flooded, covered card: all four lines at their longest) · `explore_idea_saved` (note after Add to Snipe, "Saved" disabled) · `explore_steals_none_left` · `explore_steals_none_empty` · `explore_ideas_none` · `explore_running` · `explore_noscan` · `explore_stale` · `explore_stale3` · `explore_closed` · `first_explore` · `snipe_from_explore` · `snipe_from_explore_armed` · `snipe_othersfx`. Removed: every 0.3 Explore state not listed.

---

## 17. Checklist and docs

### 17.1 `docs/V3_EXPLORE_TEST.md` (outline; steps as "Where | Do this | Looks right if")
1. After updating, open the AH and Explore: "Reading your last scan" then Steals (or the no-steals card); nothing in chat; the header's scan line unchanged.
2. Steals: each row's suffix is good (a Rare or Epic: any but bad), reason line present, no row at the vendor price, Supply up / N listed badges with plain tooltips.
3. Show the ones left out: a known trap (a bad suffix at the item's floor, a flooded item) is there with its gate; the link's tooltip counts.
4. Select a steal; Check now once: one search (the AH's own list may flash), status "Ready to buy" and "Buy · price"; wait 2 minutes: Buy greys.
5. Check now again, Buy: bought; chat "Bought ..."; the row leaves Steals; Ledger > Bought shows it with the price.
6. A steal sold meanwhile: "Sold out: ..." or "Not a steal at the live price" with its reason; Buy stays grey.
7. Spending caps: set Per item below a steal's price: Buy reads "Over your item cap"; Daily the same.
8. Search ideas: at most 5 cards; plate cards with "In your searches" if the Plate search exists, after the uncovered cards; Flooded where shown; Add to Snipe then reads "Saved"; reasons read plainly.
9. Add to Snipe: a new chip in Snipe with the card's levels, quality and suffixes; nothing searched until a press. Edit first: the editor prefilled; Cancel keeps nothing.
10. AH closed (/qf ledger then Explore): everything reads; Check now, Buy, Edit first greyed.
11. Sizes 100, 115, 130%: nothing overlaps or spills.
12. Snipe, Price check, Sell, tooltip: unchanged values (fair value) until ledger 258 is built.

### 17.2 README.md, README.txt, CHANGELOG
- `README.md` "Explore" section (`README.md:50-61`, the views table and the filters/buttons paragraph included) rewritten: title "Explore: steals to buy now and searches worth adding"; what a steal is (cheapest listing per item + suffix, judged against its resale value: sales first, else the next copy, a same-or-better suffix of the item, or the same suffix on similar items, each minus 1s, never above fair value); the gates in one list (bad or unknown suffix, vendor price, flooded, the At most / Min profit rule); the left-out list; Check now (1 search) and Buy (1 purchase, caps apply); Search ideas (score in plain words, at most 5, Add to Snipe / Edit first send nothing); the job's 5 ms slices. Line 92 ("One model is used everywhere") gains: "Explore judges steals by resale value; the other tabs show fair value." Line 164 (the one-click list): "Snipe it" becomes "Check now (Explore)", and Explore's Buy joins Buy.
- `docs/GLUE_SPEC.md:238-242` (the Explore tab bullets): rewritten for v3: the job's phases (7.2), Check now and the shared Buy (9.2-9.4), Add to Snipe / Edit first (10.6-10.7); the filters, Like, Snipe it, Search in Snipe and Save as search lines go.
- `QuickFlips/README.txt`: the Explore bullet (lines 13-14): "Explore: steals in your whole last scan, judged by what they resell for, to buy right there, and search ideas to add to Snipe,"; step 5 (lines 53-54): "Explore: open it after a scan. Pick a steal, Check now, then Buy. Search ideas: Add to Snipe saves one." ("Snipe it" goes.)
- `CHANGELOG.md`, new section on top:
```
## 0.4.0 - 2026-12-02

- Explore is rebuilt around two sections. Steals: listings to buy now, judged against what they resell for (recent sales, else the next copy or a better suffix of the same item), so a bad suffix at the item's cheapest price is no longer shown as a deal. Bad and average suffixes (Uncommon steals need a good one), vendor-price items and flooded items are left out, and "Show the ones left out" says why for each.
- Buy right in Explore: Check now looks the listing up (1 search), then Buy buys it (1 purchase). Spending caps apply as in Snipe.
- Search ideas: up to 5 saved searches backed by your own flips and today's steals, each with a one-line reason and a Flooded warning when supply is high. Add to Snipe saves one; Edit first opens the editor. Neither sends anything.
- The four old Explore views and their filters are gone, and so is Like; At most and Min profit stay. Snipe it is now Check now + Buy right in Explore; Save as search and Search in Snipe are now Add to Snipe / Edit first on a search idea.
```
Version 0.4.0 is set by `release.ps1 -Version 0.4.0` (TOC and README.txt) only after the owner okays the build.

---

## 18. Decisions (default) and open questions
1. Unknown suffixes fail the Steals gate under Rare (8.2). The investigation's numbers already exclude them; the literal "not horrible" would add 4 false weapon deals on the real file.
2. One steal per item + suffix, its cheapest copy (8.1); buying a cluster (0.3 Price gaps) is gone.
3. Scope (answered by the owner): Snipe's stars, Price check and the tooltip move to resale in ledger 258, built right after this spec in the same 0.4.0 update; Sell keeps fair value (259). Until 258 is built, a search added from an idea is judged by fair in Snipe and its card tooltip says so (10.6).
4. Suffix classes are recomputed per snapshot in session memory (5.4), not saved; other tabs see them only after Explore has run once in the session (they do not use them yet; 258 decides whether they must).
5. Search-idea buckets use fixed 10-level bands and no slots (10.1). **Question for the owner:** an idea spread over several bands, such as the investigation's Jewelry 20-49 (1 steal per band, 2.9x market, 8% flooded), never shows. Should adjacent bands that each fail the bar be merged, up to 30 levels?
6. "In your searches" at 75% coverage (10.5); "Flooded" card badge at a 40% flooded share, and such a card only with 10+ of your flips (10.3, 12.2); "Supply up" at 1.25x (12.1).
7. Thresholds (0.8 / 0.4 sale ratio, 1.1 / 0.75 factor, 1.5x flood, the score) are fitted to one file with 2 days of sales; the classes will move as the 14-day window fills. A later check: log every steal and whether a relisted copy sold within 48 h.
8. Rare and Epic pass the suffix gate with an unknown suffix; a horrible suffix fails at every quality, and Uncommon no-suffix gear passes (8.2, both deliberate deviations from the investigation).
9. Uncommon steals need a good suffix (or none); mid passes on Rare and Epic only (8.2). Ledger 251 is the owner's own words ("good suffixes, or blues and epics"), so they win over the chair's "suffix not horrible" default. On the real file it takes out Commander's Helm of Magic (a mid suffix at the item's floor, resale from one unsold mid ask): 3 steals become 2. If the owner wants average suffixes back, it is the one `mid` condition in `C.stealGate`.
10. Sales first only with 3 or more sales of this item + suffix (4.4): 21 steals become 14 on the real file. The pure rule R is one condition away.
11. **Question for the owner:** a no-suffix item's `sim` term is the cheapest copy of a different item of the same slot, type and quality within 3 levels. For leveling gear that is a real substitute, and it keeps hopeful-ask blues out (Deanship Claymore at 0.93 against 30g asks would pass without it), so it stays. Without it, 3 more blues pass on the real file (Burning War Axe, Mechbuilder's Overalls, Deanship Claymore). Keep it?

---

## Review resolutions
| Id | Result | Where / why |
|---|---|---|
| data-D1 | fixed | 5.4: `QF.sfxClassOf` returns "unknown" for no pool or no stored name, never nil; `explore_classes`, mutation |
| data-D2 | fixed | 4.3: a partial live answer takes the next copy from the snapshot's prices of the key (`k.sp`), else the removed price (a cluster); `explore_resale_fields` |
| data-D3 | fixed | 4.4 Decision: sales first only with 3+ sales of the item + suffix; thin sales keep the substitute caps; 21 -> 14 on the real file; 18.10 |
| data-D4 | fixed | 4.6, 10.6, 18.3: the owner moved Snipe to resale (ledger 258, same update); a card tooltip says so until then; no per-search flag needed |
| data-D5 | rejected | the sim term stays for no-suffix items: similar blues are real substitutes for leveling buyers, and dropping it lets Deanship Claymore (0.93 against 30g asks) in; asked of the owner in 18.11 |
| data-D6 | fixed | 8.2: horrible fails at every quality, unknown only under Rare; Uncommon no-suffix passes; both listed as deviations (8.2, 18.8) |
| data-D7 | fixed | 8.5 tooltip and 15.5 item 3: first-gate counts, 507 of 521 |
| data-D8 | fixed | 6.2: a thin item is judged once it has 10+ listings; `X.flood` guards a missing point; fewer than 4 days stays a Limit; `supply_flood` |
| data-D9 | fixed | 10.2 counts only this house's flips (Ledger.lua flips carry `house`); the sold outcomes in the sales term are a stated Limit (4.3) |
| data-D10 | fixed | 4.3: your own cheaper copy caps the next copy (`mineLo`), also live (9.3); judgeLive's fair at `unit` is a stated Limit |
| data-D11 | fixed | 4.4 states the 1s to 1s 99c offset; 15.1 uses copper prices and asserts `rTerm` on ties |
| data-D12 | fixed | 15.5 lists the harmless input differences; 18.1 reworded |
| rules-B1 | fixed | 7.3, 8.2, 9.3: `profit = r and ...`; 8.4: "-" cells when `r` is nil; `resale_nil_gate`, 1s 50c fixture entry |
| rules-M1 | fixed | 10.3: flood bar (40%+ needs 10+ flips; Leather 50-60 goes), covered cards sorted last; the band merge (Jewelry 20-49) is put to the owner (18.5), not built |
| rules-M2 | fixed | 9.1: once armed, the strip's money lines come from the live judgement; `explore_buy_rejudge`, `explore_steal_live`, mutation |
| rules-M3 | fixed | 15.4 rewritten as a table naming the killing test for each mutation, the listed ones added |
| rules-M4 | fixed | as data-D4 |
| rules-M5 | fixed | 10.4: text column 468 px, saturation on its own line first, short names and `In your searches`; 8.4: % of resale 80 wide; 8.5 and 4.5: shorter words; 9.1: 2-line status; new layout states |
| rules-m1 | fixed | as data-D7 |
| rules-m2 | fixed | 9.3: `e.judged`; `liveFair` and `e.live` deleted |
| rules-m3 | fixed | 9.5: "Ready to buy" only with a target; failure words; `V.buying` cleared; `explore_buy_failed` |
| rules-m4 | fixed | 9.3: a box change re-judges and disarms; `explore_rule_boxes` |
| rules-m5 | fixed | 10.6: "Saved", disabled until the cards change |
| rules-m6 | fixed | 17.2: README.md 50-61 and 164, GLUE_SPEC 238-242, CHANGELOG names what replaced Like, Snipe it, Save as search, Search in Snipe |
| rules-m7 | rejected | with ledger 258, Snipe, Price check and the tooltip read `f.r` too; an opt-in would be removed in the next item; the extra work is one loop over the item's memoized suffix keys |
| rules-m8 | fixed | 18.9 and the mid-suffix tooltip line (8.4) |
| rules-m9 | fixed | 16: bought, buying, failed, busy, left-selected, both no-steals bodies, flooded covered card; Check now 270 x 28 (9.1) |
| rules-m10 | fixed | 13.1 explainer tooltip and 13.2 bodies: the Rare and Epic line |
| rules-m11 | fixed | 10.2: one `days` over every flip of the house; tested |
| rules-n1 | fixed | 7.4 cites 15.5; 4.3 writes the loop |
| rules-n2 | fixed | 4.5, 10.4, 10.5 wording |
| rules-n3 | fixed | 12.1: new `supply` and `epic` badge kinds |
| rules-n4 | fixed | out-of-repo script names and section numbers dropped (4.4, 4.6, 5.4, 7.4, 15.5) |
| rules-n5 | fixed | 9.4: a pure `mine()` read in OnClick and PostClick; long cap labels cut, accepted |

### Review of the built code
| Id | Result | Where / why |
|---|---|---|
| realdata-B1 | fixed | 5.5: same-or-better by class only; 3 steals on the real file |
| realdata-M1 | fixed | 8.2: an Uncommon steal needs a good suffix (ledger 251, 18.9); 15.5 shows 2 good steals |
| realdata-M2 | fixed | 10.3 steals-only bar; 10.4 "(market N)" |
| realdata-M3 | kept | 10.3's order (uncovered first) stays; on the real file both cards are covered |
| realdata-m1 | rejected | the band merge is 18.5, the owner's |
| realdata-m2 | fixed | "No sales seen" in the strip and row tooltip (8.4, 9.1) rather than Thin evidence, which would leave every listings-only steal out |
| realdata-m4 | not built | a new gate; 5.5 already removed those steals |
| code-M1, code-m1 to m5 | fixed | 9.5, 9.6; `explore_live_gates`, `explore_bought_lasts` |
| code-n1 | fixed | 10.2 states seen sales on every key |
| code-n2, realdata-m3 | measured | 15.5 item 5: the refilter loop is 3.7 ms over 10,038 entries; the rest of the show frame is `makeCards`' loops (10.3 ms with the page hidden, against 13.4 ms for 0.3.1's refilter), not the mock UI |
| tests-M1 to M6, m2 to m8 | fixed | 15.1, 15.2, 15.4 rows added |
| ui-U1 to U17 | fixed | 8.4, 8.5, 10.4, 12.1, 13.2, 16; U12 (c) left: the sales window varies with the data and the market figure gives the context |

### Review of the built code, cycle 2
| Id | Result | Where / why |
|---|---|---|
| F1 | fixed | 8.2, 18.9: Uncommon steals take good suffixes only (ledger 251's words); mid passes on Rare and Epic; "an average suffix for plate" in the left-out words; `stealGate_order`, `explore_steals_gates`; 2 steals on the real file |
| F2 | fixed | 10.6: after Add to Snipe the cards keep their places until the next pass or a box change; `explore_add_to_snipe` |
| F3 | fixed | 15.2, 15.4: killing tests for U7, U13 (`explore_bought_lasts`), U40 (`explore_resale_terms`), U56 (`explore_check_again`), U35, U36 (`explore_edges`), U37, U38 (`explore_steals_gates`) |
| F4 | fixed | 4.5: the `sim` words use the short suffix word (`explore_left_out_toggle`); code-n2 note corrected; 16: the preview fixture's leather and cloth classes as on the real file |
