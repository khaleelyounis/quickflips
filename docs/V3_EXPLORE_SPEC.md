# QuickFlips Explore v3: Steals and Search ideas (build spec)

Status: written 2026-12-02 for ledger "Explore v3", items 250-257, and its decision lines (rule R, the good-suffix rule, the flood rule, the search score). The evidence base is the investigation run that day on a copy of the owner's saved file (house F: one snapshot of 87,776 gear listings, 8 history days, 2 days of seen sales, 380 sold flips). Its numbers are quoted where a threshold comes from them. Each choice the ledger leaves open has a **Decision (default):** line the owner can override. Code citations are `file:line` at HEAD `9abc55f` (release 0.3.1). "**new**" marks anything that does not exist yet.

**Explore v3 = two sections over the whole last scan:**
- **Steals**: listings to buy now, judged against what they resell for (a new *resale value*, rule R), with a suffix gate, a vendor-price gate and a flood gate. Check now (1 item search) and Buy (1 purchase) sit right in Explore.
- **Search ideas**: at most 5 saved searches worth adding to Snipe, scored from the owner's own flips and the steals now, each with a one-line data reason. Add to Snipe saves one; Edit first opens the editor. Both send nothing.

The four 0.3 views, the filter bar and Like go (section 11). Snipe, Price check, Sell and the tooltip keep judging by fair value (section 4.6).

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
| 250 | Bad suffixes never shown as deals because better suffixes lift fair value; root cause fixed; shared with Snipe, Price check, Sell, tooltip? | 4, 5, 8; 4.6 (shared: yes; scope decision) |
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
| `Data.lua` | `keysOf` adds `k.lo` (4.3); `gearFair` and the non-gear branch of `QF.fair` add `f.rIn`, `f.r`, `f.rTerm`, `f.rEv` (4.2); **new** session table `QF.sfc` and `QF.sfxClassOf(house, class, sub, name)` (5.4). Nothing new is saved. |
| `Sniper.lua` | `onItem` collects the same-suffix unit prices and asks `o.judge` when the entry has one (9.3). |
| `UI.lua` | One Buy factory for Snipe and Explore (9.4); `STATUS.notdeal`; exports `ui.buyButton`, `ui.paintBuy`, `ui.STATUS`; **new** badge kind `rare` (12). |
| `ExploreUI.lua` | Rewritten page (13) and job phases (7). |
| `Mail.lua`, `Scan.lua`, `PriceUI.lua`, `SellUI.lua`, `LedgerUI.lua` | Unchanged. |
| `tests/` | `core_test.lua` (new pure tests, retired ones deleted), `glue_explore_test.lua` (rewritten on its mock world), `glue_sniper_ui_test.lua` (the PlaceBid source test, 15.3), `layout_preview.lua` (16), `glue_fresh_test.lua` (Explore words, 13.5). |
| Docs | this spec; `docs/V3_EXPLORE_TEST.md` (17.1); `README.md`, `QuickFlips/README.txt`, `CHANGELOG.md` (17.2). |

---

## 4. Resale value (rule R)

### 4.1 What it is
What a copy bought now can be relisted and sold for: sales first; without sales, the cheapest substitute a buyer has. It never exceeds fair value. Evidence for it: at keys with sales the cheapest ask divided by the sale price is 1.00 (sales happen at the floor), and 470 of the 478 suffixed 0.3 ideas had another suffix of the same item listed within 10% of their price.

### 4.2 Where it is computed
In `QF.fair` (`Data.lua:661`), so every caller gets it with fair value (only Explore reads it now, 4.6). Fields added to `f`:
- `f.rIn` = the terms (copper): `{ fair, sale, ns, salesFrom, next, better, betterName, sim }` (4.3), or nil.
- `f.r, f.rTerm = Core.resale(f.rIn)` (4.4): whole silver, or nil; the term that set it: `"sales" | "next" | "better" | "sim" | "fair"`.
- `f.rEv`: the resale's evidence. `f.ev` when `f.rIn.sale` is set, else the lower of `f.ev` and `"Some"` (a resale without a sale behind it never shows Solid).

### 4.3 The terms, from data the addon already has
Gear (`gearFair`, `Data.lua:617-659`), for the judged key `s` (the suffix name, `"0"` none) at `price`:
- **fair** = `f.v` (whole silver). No `f.v`: `f.rIn = nil`. `s == "?"` (a Snipe grouped row): `f.rIn = nil`.
- **sales**: the "seen" and "sold" outcomes of `own.keys[s].outs` (`keysOf`, `Data.lua:433-452`): other sellers' sales the scans saw (`db.sales`, 14 days, the 10 newest per base item, a sale under half the key's view left out as a snipe, rule 157) and the owner's sold flips (`led.outs`, 14 days, `Mail.lua:66-72`), each at its unit price. None on the own key: the same outcomes of key `s` on every similar item `gearFair` already reads (`items[2..]`: same `Core.simGroup`, within `c.simX` levels). `sale = C.medianRaw(prices)`, `ns = #prices`, `salesFrom = "item" | "similar"`; no price anywhere: `sale`, `ns`, `salesFrom` nil.
- **next** (the next copy): the cheapest of `own.keys[s].prices` (other sellers only: the snapshot's not-yours listings, or the newer `db.live` answer) after removing **one** price equal to `price` (the listing itself always left out, as `C.liveView` does for the view, `Core.lua:577-587`). For Explore's entry at its cheapest listing this is its second-cheapest (`e.p2`). None left: nil.
- **better** (the cheapest same-or-better suffix of the item): the lowest `k.lo` over `own.keys[name]`, `name ~= s`, `name ~= "0"`, `k.lo` set, where `Core.sameOrBetter(F[s], F[name], cls(s), cls(name))` (5.5) with `F` = the type's factor table (`factorsOf(c.house, class.sub)`, `Data.lua:458`) and `cls` = `QF.sfxClassOf` (5.4). `betterName` = that name. `s == "0"`: nil.
- **sim** (the same suffix on similar items): the lowest `k.lo` of key `s` over `items[2..]`. None: nil.
- **New `k.lo`** in `keysOf`: in the loop that sets `k.view` (`Data.lua:439-441`), `k.lo = math.min(unpack(k.prices))` (a loop, not `unpack`, for long lists). Memoized with the keys.

Non-gear (the `Core.fair` branch, `Data.lua:671-675`): keep the `Core.ownLayer` result in a local `own`; `fair = f.v`; `sale = f.vs`, `ns = f.ns` (`Core.fair`'s merged sales, `Core.lua:506-559`; nil when `ns == 0`), `salesFrom = "item"`; `next = own.list and own.list[1]` (the listed prices less your posts and one at `price`, already sorted); `better`, `sim` nil.

### 4.4 `C.resale(t)` (**new**, pure) -> `r, term` or nil
```lua
function C.resale(t)
  if not (t and t.fair) then return nil end
  local r, term = t.fair, "fair"
  local function cap(v, name) if v and v < r then r, term = v, name end end -- strict: a tie keeps the earlier term
  if t.sale then -- sales first: min(fair, median sale, next copy - 1s)
    cap(t.sale, "sales"); cap(t.next and t.next - 100, "next")
  else -- the cheapest substitute, each minus 1s
    cap(t.next and t.next - 100, "next"); cap(t.better and t.better - 100, "better"); cap(t.sim and t.sim - 100, "sim")
  end
  r = C.floorSilver(math.floor(r))
  if r <= 0 then return nil end
  return r, term
end
```
- 1s = 100 copper. Fair is not lowered by 1s; the median sale is not lowered (the investigation's rule, `lib_fast.lua dealValue`).
- **New** `C.medianRaw(list)`: the existing `lmedian` (`Core.lua:561-566`, unfloored, mean of the middle two) exported under this name; nil for an empty list.

### 4.5 Words for the reason line (Explore, 8.4)
| term | Words (money as `QF.money(x, "price")`) |
|---|---|
| sales, item | `sells for 6g 10s (5 sales)` (singular "1 sale") |
| sales, similar | `sells for 6g 10s (5 sales on similar items)` |
| next | `next copy lists at 4g 85s` |
| better | `this item of the Knight lists at 11g 89s` (`betterName`) |
| sim | `of the Tiger on similar items lists at 7g 24s` (non-gear never) |
| fair | `fair value 5g 84s` |

### 4.6 Scope (ledger 250's question)
Snipe, Price check, Sell and the tooltip all reach gear value through `QF.fair` and share every mechanism (investigation section 6: `Sniper.lua:172`, `:494`; `PriceUI.lua:133`, `:142`, `:211`; `Data.lua:711-716`, `:863`). **Decision (default):** they keep judging by `f.v` until the owner decides; `f.r` is there for them. Asked in the brief: whether Snipe's star, Price check's verdict and Sell's suggested price move to resale.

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
- **New** `QF.sfxClassOf(house, class, sub, name)`: `"none"` for name nil or `"0"`; else the stored class when `QF.sfc[house]` exists with `t == db.snap[house].t`, else `"unknown"`. Data.lua owns `QF.sfc` (declared beside the other memos); `QF.onScanDone` clears it for that house.
- Cost: one more decode of each snapshot item (the 0.3 sizing check measured 34-66 ms for all of them), sliced at 5 ms.
- Classes on the real file (investigation section 4; a `*` there marks classes by sales): Plate good = Holy Wrath, Bear, Knight, Physician, Healing, Gorilla, Tiger, Defender, Champion; Plate horrible = Monkey, Stamina, Power, Boar, Whale, Intellect, Wolf, Agility, Spirit, Owl, Defense, Falcon, all resistances; staff, ranged and wand all unknown.

### 5.5 Same-or-better
**New** `C.SFX_RANK = { good = 2, mid = 1, horrible = 0 }` and:
```lua
function C.sameOrBetter(myF, theirF, myCls, theirCls)
  if myF then return theirF ~= nil and theirF >= myF end -- by the type's ask factor when this suffix has one
  local a, b = C.SFX_RANK[myCls], C.SFX_RANK[theirCls] -- else by class: good >= mid >= horrible
  return a ~= nil and b ~= nil and b >= a
end
```
"unknown" and "none" rank nothing, so an unknown suffix gets no better term. On the real file the class branch removed 3 ideas (Dreadblade, Deadly Kris, Warlord's Axe), all weapons whose equal-or-better suffixes list cheaper.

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
  if usual < 5 then return nil, false, usual end
  local ratio = (n / tot) / C.medianRaw(shares)
  return ratio, ratio >= 1.5 and n >= 10, usual
end
```
An item is **flooded** when its share of the day's listings is at least 1.5 times its usual share and it has at least 10 listings now; "usual" = the median share over the 7 prior days, with at least 4 of them and a usual count of at least 5. No point on `d0`: not flooded, ratio nil. Backing (2,570 items): at a ratio of 1.5 or more a listing sells within 2 days a third to a half as often (1.2 and 0.9 seen sales per 100 listings against 3.4 under 1.25), and the floor falls more often. 691 items are flooded on the real file.
- Explore's `X.flood(id)` -> `ratio, flooded, priceRatio`, memoized per pass: `C.supply(X.sup[id][d0].n, X.tot[d0], prior)`; `priceRatio` = `X.sup[id][d0].med / C.medianRaw(prior meds)` when 4 or more prior meds, else nil.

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
- `gate0` = the rule-independent gate: `Core.stealGate` (8.2) with `maxPct = math.huge, minProfit = -math.huge` (so only vendor, suffix, unknown, flooded or evidence can come back).
- 0.3's `fs`, `g`, `lo`, `hi`, `kind`, `p3`, `p4` are dropped.

### 7.4 Cost
The real file through the harness: 10,038 entries. The new phases add one decode of the snapshot and one of the history (each item once). Budget: no frame over 5 ms plus one unit; largest unit under 2 ms; whole pass on the real file reported by the real-data check (15.4).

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
  if (x.q or 0) < 3 and x.cls == "horrible" then return "suffix" end
  if (x.q or 0) < 3 and x.cls == "unknown" then return "unknown" end
  if x.flooded then return "flooded" end
  if not x.r or (EVR[x.rEv] or 0) < 2 then return "evidence" end
  if x.p > x.maxPct * x.r then return "price" end
  if x.profit < x.minProfit then return "profit" end
end
```
- **Vendor:** price above 1.25 x vendor (`fx.vendor`; none or 0 passes). For req 45-60 green weapons the floor is the vendor price (Painbringer 4.68 vendor vs 4.71 floor).
- **Suffix:** good, mid and none (no suffix) pass; Rare and Epic pass whatever the suffix (4 Rare gear items carry one; no Epic does). **Decision (default): unknown fails too** (a deviation from "not horrible"): on the real file the only extra listings an "unknown passes" gate lets in are 4 weapons with no sale and no class term, priced against hopeful asks (Sharpshooter Harquebus of the Boar at 4.70 against 38.74; Wizard's Hand of Frost Protection at 10.00 against 24.99). The investigation's 21 exclude them.
- **Flooded:** 6.2.
- **Evidence:** `rEv` at least Some. Every entry already has `f.ev` Some or better, so this only fails when `r` is nil.
- **Price and profit:** `p <= maxPct × r` and `profit >= minProfit`, `profit = Core.profit(p, r, { cut = opt.cut[house], deposit = e.dep, str = e.str })` (`Core.lua:741`; `e.dep` = the 8 h deposit, as 0.3). The rule: Explore's At most and Min profit boxes, which start at `QF.defaultRule()` (`opt.defaultMaxPct` 0.6, `opt.defaultMinProfit` 1g).

### 8.3 Ranking
Profit against resale, highest first; ties by `key` ascending. `L.steals` is rebuilt by `refilter()` from `X.entries` (one pass, no sort of the left-out until shown).

### 8.4 A row (Snipe's table look, `ExploreUI.lua:1342-1392` reused)
Columns (736 wide): **Item** | **Price** 106 | **Resale** 104 (money, then pips) | **% of resale** 70 (the `vchip`, `Core.band(p, r)`) | **Profit** 88 (signed).
- Line 1: icon, the name `<base> <suffix>` in its quality colour, badges after it (12.1).
- Line 2 (12 px, `sec`): the reason, `Resale: <words of 4.5>`, e.g. "Resale: sells for 6g 10s (5 sales)".
- Click: selects (sends nothing), shows the detail strip (9.1). Hover tooltip: name; "4g 00s at your last scan, 25 min ago"; "Resale 11g 88s · Some evidence"; the reason; "Fair value (from listings) 12g 67s"; the saturation lines (12.1); "Click to see it below. Sends nothing."

### 8.5 "Show the ones left out (N)"
- A link under the table. `N` = the entries that are underpriced against **fair** under the same rule (`p <= maxPct × f.v` and `e.gain - e.p >= minProfit`: what 0.3 listed as Underpriced) and fail a gate. On the real file about 500 (0.3 showed 521 ideas; 21 pass).
- Click: the table lists them instead (profit against fair, highest first), the link reads "Back to the steals (21)". Their line 2 reads `Left out: <gate words>`:

| Gate | Words |
|---|---|
| vendor | `at the vendor price (a vendor pays 4g 15s)` |
| suffix | `a bad suffix for plate` (the pool word of 12.3) |
| unknown | `too little data on this suffix for one-handed weapons` |
| flooded | `flooded: 2.1x its usual share of listings (37 listed)` |
| price, profit | `not cheap against its resale: <words of 4.5>` |
| evidence | `no resale value with enough data` |

- The link's tooltip counts them by gate: "Left out of 521 underpriced listings: 172 flooded, 154 at the vendor price, 42 bad suffix, 55 too little suffix data, 98 not cheap against resale. Sends nothing." (parts with 0 left out.)
- A left-out row selected: the strip shows its gate in full; Check now and Buy are hidden.

---

## 9. Buy in Explore

### 9.1 The detail strip (a selected steal)
Left column (x 12-440): name (14 px, quality colour); meta (12 px `sec`): slot · Req. N · type words (`metaOf`, kept); "Resale 11g 88s" (14 px) + pips + "Some evidence"; why (12 px, 2 lines): the reason of 4.5 as a sentence plus "Fair value from listings: 12g 67s."; "About +6g 90s profit after the 5% cut, at 34% of resale."; saturation (12.1). Right column (x 458-728): status line (12 px), **Check now**, **Buy**, a note (9.5).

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
- `judgeLive(e, unit, units)` (ExploreUI.lua, reads only): `f = QF.fair(tostring(e.id), e.id, QF.ctx(), unit, fx)` with `fx.sfx = e.sfx` (the listing left out of its own view); `t` = a copy of `f.rIn` with `t.next = units[2]` (the live next copy; nil when it is the only one); `r, term = Core.resale(t)`; `profit` as 8.2 at `unit`; `gate = Core.stealGate({ p = unit, r = r, profit = profit, rEv = f.rEv, cls = e.cls, q = e.q, vendor = fx.vendor, flooded = e.flooded, maxPct = F.maxPct, minProfit = F.minProfit })`; stores `e.live = { unit, r, term, t, profit, gate }`; returns `gate == nil`. `f.rIn` nil: not armed, `e.live.gate = "evidence"`.

### 9.4 One Buy machinery for Snipe and Explore (`UI.lua`)
`createBuy` (`UI.lua:1566-1594`) becomes a factory; the Buy part of `tick` (`UI.lua:1512-1521`) becomes `paintBuy(b)`:
```lua
local buys = {} -- every Buy button; tick paints each
local function buyPost(self) -- PostClick: the bookkeeping, moved unchanged from createBuy
  local t = QF.snipe.target
  if not t then return end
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
  b:SetScript("OnClick", function() local t = QF.snipe.target; if t then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)
  b:SetScript("PostClick", buyPost)
  b.mine, b.idle, b.after = o.mine, o.idle, o.after
  buys[#buys + 1] = b
  return b
end
```
`paintBuy(b)`: `t = QF.snipe.target`; `mine = not b.mine or b.mine()`; `fresh = t and mine and GetTime() - t.t <= 120`; then today's lines with `fresh`: `capped = fresh and not pending and overCap(t.buyout)`; `poor = fresh and GetMoney() < t.buyout`; `armed = fresh and not capped and not pending and QF.ahOpen and not poor`; label `not QF.ahOpen and AH_ONLY or pending and "Buying..." or capped or (fresh and poor and "Not enough gold") or fresh and ("Buy · " .. m(t.buyout, "exact")) or (mine and st.status == "opening" and "Checking...") or b.idle`.
- Snipe: `buy = buyButton(p, 440, 44, { idle = "Click a deal to check it, then Buy" })`, placed as today (`p.buy` kept).
- Explore: `buyButton(strip, 270, 44, { mine = function() return V.d ~= nil and QF.snipe.opened == V.d and V.sel.steals == V.d.ekey end, idle = "Check now first", after = function() V.buying = V.d end })`.
- `tick` paints every button in `buys`; Explore also calls `ui.paintBuy` in its refresh and registers `QF.onTarget` to repaint while shown.
- So one OnClick line holds the only `PlaceBid` in the addon; the same `pending` means one purchase at a time across both tabs; the caps (`overCap`, `UI.lua:1410-1416`), enough gold, the 120 s freshness and the AH check apply to both. The shared target means Snipe's Buy is armed too after Explore's Check now (same listing, same rules).
- Exported: `QF.ui.buyButton`, `QF.ui.paintBuy`, `QF.ui.STATUS`.

### 9.5 Status words in the strip
While `QF.snipe.opened == V.d`: `ui.STATUS[st.status]` ("Checking...", "Ready to buy", "Sold out: someone bought it", "Sold out: next one isn't a deal", "Not a steal at the live price", "Only other suffixes listed now", "Busy: press again"), plus for notdeal and gone the live reason from `e.live` (`"Its next copy now lists at 4g 90s."`, words of 4.5 in the past tense where the term changed, or "It is flooded." etc. per gate). Otherwise "Check now looks it up: 1 search." The note under Buy: "Buy buys this one listing from another seller."

### 9.6 After a buy
- `AUCTION_HOUSE_PURCHASE_COMPLETED`: UI.lua's handler prints "Bought ..." and clears `pending` (`UI.lua:2886-2898`, unchanged); Data.lua books the buy from the item search's auction cache (`Data.lua:988-1023`): the Ledger books it as today.
- Explore's `QF.onLog` handler: an `e == "buy"` record whose key's item and suffix name equal an entry's sets `e.bought = true`; `refilter` leaves bought entries out of Steals; the strip reads "Bought for 4g 00s. It is in your Ledger." No Bought list (ledger 254).

---

## 10. Search ideas (Explore's second section)

### 10.1 Buckets (candidates)
`C.reqBand10(req)` (**new**): nil when `req` is nil or <= 0; `1, 9` under 10; `50, 60` from 50; else `req - req % 10, that + 9`. `bucketOf(fx, name)` (ExploreUI.lua) for gear only (class 2 or 4), `req` = `fx.req` (unknown: no bucket):
| Quality | Bucket key | Suffix rule |
|---|---|---|
| Epic (4) | `"E"` | any (Epic gear, any level) |
| Rare (3) | `"R." .. class .. "." .. lo` | any |
| Uncommon (2) | `"U." .. pool .. "." .. lo` | `QF.sfxClassOf(...) == "good"`; armor pools only for the `Core.TYPE_NAMES` subs (1, 2, 3, 4, 6, 0) |
Fixed, non-overlapping bands, no slot dimension. **Decision (default):** no merged bands and no slots: a wider bucket always scores higher (deals per day add up), and slots thin the evidence.

### 10.2 What each bucket counts
- **Listings, seen sales (whole pass only, in `decode`):** for each suffix name of the item with other-seller listings: `L += #others`; `S +=` the number of "seen" outcomes of `QF.itemKeys(id, c)[name]` (memoized keys, reads); `flL += #others` when the item is flooded; the item into `items`. The market rate over all gear names: `X.mL`, `X.mS` the same way. Real file: 87,776 listings, 1,914 seen sales, 2.2 per 100.
- **Steals now (`U`):** the current steals in the bucket (flooded ones are never steals), with their profits.
- **Your flips:** `QF.ledger().flips`, not farmed, `sellT` within the last 14 days, key -> item facts and suffix name -> `bucketOf`; their `profit`. `days = max(1, min(14, (now - the oldest such sellT) / 86400))`.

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
Deals per day x typical profit (gold) x min(2, sell-through / market) x (1 - flooded share); shown only with at least 10 own flips or 2 steals now. Cards: the shown buckets by score (ties by key), **at most 5, fewer when fewer qualify, never padded**.
- Expected on the real file (checked with this exact rule): Plate · Uncommon · Req. 50-60 (86.0; 164 flips, 3.78g, 7.5 per 100, 51% flooded), Plate · Req. 40-49 (35.1), Cloth · Req. 40-49 (9.1), Leather · Req. 40-49 (2.8), Leather · Req. 50-60 (2.0). No Rare or Epic card (0 steals; Rare armor 50-60 is 64% flooded and sells 0.3 per 100).

### 10.4 A card (736 x 80)
- **Name** (14 px, gold): `<kind> · <quality> · Req. lo-hi · good suffixes`; e.g. "Plate · Uncommon · Req. 50-60 · good suffixes", "Weapons · Rare · Req. 50-60", "Armor and weapons · Epic". Kind words: the pool words of 12.3 capitalised; Rare: "Armor" or "Weapons".
- **Badges** after the name: `Flooded` (12.2), `Already in your searches` (10.5).
- **Reason** (12 px, one line, cut with "..."): parts joined by ", ": "164 of your flips in 7 days" (when > 0), "2 steals now" (when > 0), "3g 78s typical profit", "sells 7.5 per 100 listed", "51% flooded now" (when 10% or more).
- **Facts** (12 px `sec`): "Suffixes: Holy Wrath, Bear, Knight, Physician +5 · supply 1.2x usual · asks 11% under usual" (the first 4 good names by sale ratio then factor, "+N" for the rest; Rare/Epic: no suffix part; no trend: "supply: too few days of data").
- **Add to Snipe** (secondary 120 x 28) and **Edit first** (quiet 104 x 28) at the right; a note under them after a save.

### 10.5 "Already in your searches"
The card's evidence = its steals and its flips' keys (distinct item + suffix), each as `C.searchFinds`'s listing (`{ class, sub, inv, q, req, ilvl, sfx, name }`, today's `itemOf`). For each saved search (sent as Snipe sends it, today's `searchQs`), the share it finds. The best share >= 0.75: the badge, tooltip "Your Plate search already finds 93% of what this idea is built on. Add to Snipe saves a wider one anyway." Recomputed at every refilter (at most 5 cards, a few hundred tests). On the real file the Plate 45-60 search covers both plate cards.

### 10.6 Add to Snipe (sends nothing)
- `s = QF.ui.blank()` (`UI.lua:1810-1815`), then: `classes` = armor `{ 4, { class = 4, sub = sub } }`; weapons role `{ { class = 2, sub = x } ... }` for every sub of that role in `C.WEAPON_ROLE` (ascending); Rare armor `{ 4 }`, Rare weapons `{ 2 }`; Epic `{ 4, 2 }`. `qualities = { q }`. `minLevel, maxLevel` = the band (Epic 0, 0). `suffixes` = the pool's good names, sorted (Uncommon only; else `{}`). `maxPct = F.maxPct`, `minProfit = F.minProfit`, `minEv = "Some"`, `sim = opt.sim`; `rotate`, `sound`, `vendor` as `blank()`.
- `name`: "Plate 50-60 good suffixes", "1H weapons 40-49 good suffixes", "Rare armor 50-60", "Epic gear"; taken: " 2", " 3", ... (as `secondSearch`, `UI.lua:2135-2150`).
- `table.insert(QF.db.searches, s)`. Card note: 'Saved "Plate 50-60 good suffixes" to Snipe. Sent nothing.'; the card then shows "Already in your searches". Works with the AH closed (it only saves).
- Snipe judges this search by fair value (4.6).

### 10.7 Edit first (sends nothing)
The same table without saving: `QF.ui.newSearch(t, "From Explore: check it, then Save. Nothing is kept until you do.")` (`UI.lua:2754-2758`): Snipe tab, editor prefilled. Disabled with the AH closed (the editor lives on the Snipe tab): tooltip "Open the Auction House: the editor lives on the Snipe tab." A weapons card's subclass list shows as "N more filters" in the editor (as 0.3, `docs/V2_PHASE5_SPEC.md` 10).

---

## 11. What goes, what stays

| Retired | Why |
|---|---|
| Where the flips are, Underpriced, Price gaps, Sells fast (tables, preview, gap detail, sells bar, their footnotes) | Steals and Search ideas replace them; their totals added false ideas (the first group's 154.93 g was 14 vendor-floor weapon ideas, none kept by rule R) |
| Like, Type, Slot, Quality, Req., Suffix filters and the pick list | Steals are few (about 21) and ranked; the categories are what Search ideas give. Fewer controls, nothing hidden |
| Snipe it (switch to Snipe) | Check now + Buy in place (9) |
| Save as search, Search in Snipe | Add to Snipe and Edit first (10.6, 10.7) |
| Not in your searches, Risky badges | "Already in your searches" on cards; Risky's trap check stays in Snipe and Price check |
| `UNIT.sales`, `UNIT.found`, `refind`, `sigOf`, `findsOf`, `notInWhy`, `ownSales`, `cheapestOf`, `X.sales`, `X.byGroup`, `X.groupOf`, `X.cheap` | their views retired |
| `C.exploreBand`, `C.exploreGroupKey`, `C.exploreFilter`, `C.exploreGroups`, `C.priceGap`, `C.sellsFast`, `C.searchWants` and their core tests | their only callers retired |

Stays: **At most N% of resale** and **Min profit** (the rule both sections use; session only; start at `QF.defaultRule()`), the explainer and its tooltip, Scan now on the cards, the GET_ITEM_INFO_RECEIVED repaint (names only, `ExploreUI.lua:1590-1601` without the `fs` lines), the login summary (no Explore count, `Mail.lua` unchanged), the spending caps (9.4) and the Ledger card's Spent today line, Snipe's "From Explore" card.

---

## 12. Saturation, in plain words

### 12.1 Steals
Badges (display order; dropped when short of room in this order: quality, Good suffix, N listed, Supply up):
| Badge | Kind (colours) | When | Tooltip |
|---|---|---|---|
| `Good suffix` | `vendor` (green) | `cls == "good"` | "of the Knight sells well on plate: 1.3x the item's usual price (11 sales)." (or "... asks run 1.2x the item's usual price (40 listings)" when classed by factor) |
| `Rare` / `Epic` | **new** `rare` (`0a1830`, `1f4a80`, `5aa8ff`) / `uncollected` | q 3 / 4 | "A Rare item: judged on its price, not its suffix." |
| `3 listed` | `crowd` | `n >= 2` | "3 listed by other sellers at your last scan, from 4g 00s. More copies at once can be slow to resell." |
| `Supply up` | `stale` (amber) | `1.25 <= ratio < 1.5` | "This item has 1.3x its usual share of listings: it may resell slower." |
Strip saturation line: "2 listed by other sellers · supply 1.1x usual · asks 5% under usual" (each part only when known; "supply: too few days of data").

### 12.2 Search ideas
`Flooded` badge (`risky` colours) when the flooded share is 40% or more: "51% of this group's listings are on items with at least 1.5x their usual supply. Steals there are left out; expect slower resale." Card tooltip adds the daily supply: "Supply by day (1.0 = usual): 0.7 0.7 0.8 1.0 1.0 1.1 1.3 1.2".

### 12.3 Pool words
4.1 cloth, 4.2 leather, 4.3 mail, 4.4 plate, 4.6 shields, 4.0 jewelry & other, other armor "armor"; W.1H one-handed weapons, W.2H two-handed weapons, W.staff staves, W.ranged ranged weapons, W.wand wands.

---

## 13. The page (panel coordinates, Size 100%, y down from the panel top)

### 13.1 Rows
| y | Part |
|---|---|
| 70-90 | Explainer (12 px, 590 wide): "Steals and search ideas from your last scan of 87,776 listings, 25 min ago." Tooltip: listings, item + suffix groups, entries, left out (your own, pets, unnamed suffixes, no item data), "Sends nothing." Right: Min profit box (kept, `ExploreUI.lua:1119-1128`). |
| 94-124 | Section switch `ui.seg` with two parts "Steals" 150 and "Search ideas" 170, each with its count ("-" while running); right: "At most [60] % of resale" (box 36 wide, 1-100). |
| 128-382 | Steals: the table (head 26, 6 rows of 38, scroll track). Ideas: cards at y 128 + 88 (i - 1), 80 tall (the fifth ends at 560). |
| 388-404 | Steals: "Show the ones left out (N)" link (or "Back to the steals (N)"). |
| 410-566 | Steals: the detail strip (736 x 156; 9.1), hidden with no selection. |
| 574-590 | Footnote (12 px `sec`): Steals "From your last scan, 25 min ago: some may have sold. Check now looks one up (1 search); Buy buys it." Ideas: "Built from your flips of the last 14 days and the steals now. Add to Snipe saves a search; it sends nothing." Busy / commodity words replace it in amber until the next click. |

The first steal is selected automatically (no request). Room checks: strip right column 270 wide holds "Buy · 999g 99s 99c" at 16 px; card names are cut so the badges stay whole, keeping at least 200 px of name; badges drop `Already in your searches` before `Flooded`.

### 13.2 States (a card replaces the section area, as 0.3's `cardOf`, `ExploreUI.lua:1061-1084`)
| State | Title / body | Button |
|---|---|---|
| No scan (fresh install) | "Explore needs a scan" / as 0.3 | Scan now |
| Scan older than 2 days (`Core.snapFresh` false) | "Your last scan is too old" / as 0.3 | Scan now |
| Pass running | "Reading your last scan" / "41%. It sends nothing; steals and ideas show when it ends." | none |
| No steals, some left out | "No steals in your last scan right now" / "All 521 underpriced listings were left out: 172 flooded, 154 at the vendor price, ... Show the ones left out to see why." (card y 128-382; the link stays) | none |
| No steals, nothing underpriced | "No steals in your last scan right now" / "Nothing in it is under its fair value with enough data. Scan again later." | none |
| No search ideas | "No search ideas yet" / "An idea needs 10 of your own flips in one group within 14 days, or 2 steals in it now. Your flips in 14 days: 12." | none |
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
| `resale_sales_branch` | sale set: min(fair, sale, next - 100); better and sim ignored; term "sales" / "next" / "fair"; next nil |
| `resale_caps_branch` | no sale: each of next, better, sim - 100 can set it; a tie keeps the earlier term; floored to silver; result <= 0 -> nil; fair nil -> nil |
| `medianRaw` | odd, even (unfloored mean), empty nil |
| `sfxClass_bounds` | ns 5 vs 4; sr 0.8 good, 0.7999 mid, 0.4 mid, 0.3999 horrible; nf 20 vs 19; factor 1.1, 1.0999, 0.75, 0.7499; sales branch wins over factor; nothing: unknown |
| `sameOrBetter` | by factor (equal counts, lower not, their factor nil not); by class (good >= mid >= horrible; unknown or none never) |
| `sfxPool_roles` | every `C.WEAPON_ROLE` sub; sub 14 and 20 nil; armor `"4.0"`, `"4.6"` |
| `supply_flood` | ratio 1.5 with n 10 flooded; 1.4999 not; n 9 not; 3 prior days nil; usual 4.5 nil; shares, not raw counts, set the ratio (a day with double totals) |
| `reqBand10` | 1, 9, 10, 49, 50, 60, 0 and nil |
| `stealGate_order` | each gate alone at its boundary: p = 1.25 x vendor fails, + 1 passes; horrible / unknown fail at q 2, pass at q 3 and 4; none passes; flooded; rEv Thin; p = maxPct x r passes, + 1 fails; profit = minProfit passes, - 1 fails; the first failing gate is returned |
| `ideaScore` | the real file's Plate 50-60 inputs give 86.0 +- 0.1; the min(2, ...) cap; flooded share 1 gives 0; flips 10 / 9 and U 2 / 1 for shown; score 0 never shown |

### 15.2 `tests/glue_explore_test.lua` (rewritten on its mock world: every API call recorded; a query outside a press, with the AH closed or busy, twice in a press, or a restricted call outside an OnClick that has a PostClick is a violation)
Fixture: the 0.3 Plate mockup items plus a 2H weapon with a horrible suffix at the item floor, an item at the vendor price, a flooded item (8 history days), a Rare no-suffix item, an unknown-suffix weapon with hopeful asks, seen sales on two keys, 12 flips in one bucket, a saved Plate search.
| Test | Checks |
|---|---|
| `fresh_install_explore` | the no-scan card; nothing sent; a scan fills Steals |
| `explore_job_phases` | classes, classify, supply, items, show in order; `QF.sfc` set for the snapshot's `t`; units under 5 ms frames plus one; no unit while a scan runs or the login job does |
| `explore_classes` | the fixture's suffixes get good / mid / horrible / unknown; weapons pooled by role |
| `explore_resale_fields` | an entry's `r`, `rTerm`, `rEv`; the listing left out (`next` = `p2`); a key with sales uses them; Solid only with sales |
| `explore_steals_gates` | each fixture trap lands in left-out with its gate and words; the good-suffix steal passes; ranked by profit |
| `explore_left_out_toggle` | N, the toggle, the tooltip counts, the reasons; the strip hides Check now and Buy |
| `explore_rule_boxes` | At most and Min profit change Steals and N; they start at the default rule |
| `explore_check_now_one_request` | 1 `SendSearchQuery` on the generic key, Buyout sort; no tab switch; AH closed disabled; busy and commodity send nothing and say why |
| `explore_buy_p13` | after an answer: "Buy · price" armed; OnClick makes exactly one call, `PlaceBid`; PostClick disables, sets pending; a second click does nothing; Snipe's Buy greys too ("Buying...") |
| `explore_buy_rejudge` | live next copy within reach: "Not a steal at the live price" with its reason; cheapest gone and next not a steal: "Sold out: next one isn't a deal"; other suffix only; empty answer |
| `explore_buy_freshness_caps` | 120 s fresh, 121 s greyed; daily and item cap labels; not enough gold; AH closed |
| `explore_buy_other_row` | after selecting another steal: "Check now first", disabled |
| `explore_bought` | purchase completed: the buy is logged with the item's key; the steal leaves Steals; the strip's words |
| `explore_ideas_cards` | the fixture's bucket card with its name, reason, facts, badges; at most 5; none padded; the evidence bar (9 flips and 1 steal: no card) |
| `explore_add_to_snipe` | sends nothing; one search with classes, qualities, levels, suffixes, rule; a taken name gets " 2"; works with the AH closed; the card then shows "Already in your searches" |
| `explore_edit_first` | sends nothing; the editor prefilled with the same fields and the From Explore note; Cancel keeps nothing; disabled with the AH closed |
| `explore_states` | stale at 3 days, running, no steals (both bodies), no ideas, AH closed |
| `explore_invalidate` | scan done, live answer (dirty group only), post log, new day, 3 h, house, opt.sim (kept 0.3 tests, adapted) |
| `explore frames are made once`, `audit` | kept: no frame created on refresh; no rule 1/2 violation, AuctionHouseFrame untouched, only allowed globals |
| `snipe_rows_unchanged`, `snipe_it_same_suffix_only`, `snipe_explore_card` | kept: Snipe rows and Price check arm as before (no `judge`); the suffix filter; the From Explore card |
| `caps_still_work` | adapted to Explore's Buy; the Ledger card's Spent today line |

### 15.3 Other suites
- `glue_sniper_ui_test.lua:779-791` "source: PlaceBid appears once": PlaceBid once in UI.lua, in `b:SetScript("OnClick", ...)` exactly as 9.4; none in ExploreUI.lua or Sniper.lua.
- `glue_integration_test.lua:2626-2627` (ExploreUI.lua names no frame): kept.
- Every `tests/*_test.lua` and `tests/run.lua` green (551 at the start, the retired tests removed, the new added); `luac5.1 -p QuickFlips/*.lua` clean; the layout lint (16).

### 15.4 Mutation gate (each must make a named test fail)
`C.resale`: `- 100` -> `- 1`; `<` -> `<=`; better or sim used in the sales branch; next dropped from either branch; sim dropped; no floor. `C.sfxClass`: 5 -> 4; 0.8 -> 0.79; `< 0.4` -> `<= 0.4`; 20 -> 19; 1.1 -> 1.0; 0.75 -> 0.8; the factor branch first. `C.sameOrBetter`: `>=` -> `>`; unknown ranked as mid. `C.supply`: 1.5 -> 1.4; `n >= 10` -> `n > 10`; 4 -> 3 days; usual 5 -> 4; raw counts in place of shares. `C.stealGate`: `<= 1.25` -> `< 1.25`; unknown passes; horrible passes at q 2; Rare not exempt; flood skipped; `>` -> `>=` on price; `<` -> `<=` on profit. `gearFair`: the listing not left out of `next`; `k.lo` from the first price instead of the lowest; similar-item sales ignored. `C.ideaScore`: the `min(2, ...)` cap removed; `(1 - flood)` removed; evidence bar 10 -> 9 or 2 -> 1; more than 5 cards; padding to 5. Buy: bookkeeping moved into OnClick; PlaceBid in PostClick; `mine()` ignored; 120 -> 121; caps skipped for Explore's Buy; `o.judge` ignored (armed by `row.min`); Check now without the throttle test; Check now sending twice. Add to Snipe / Edit first: any request sent; the suffix list empty; saving on Edit first.

### 15.5 Real-data check (outside the repository)
A script `v3check.lua`, kept beside the investigation's scripts (not in the repo), sets `INV_ADDON` to the built clone's `QuickFlips/` folder and `SV_PATH` to the copy of the saved file, then runs the investigation's `harness.lua` (the glue world over the real file). It prints, with item names only (no ledger lines, no names of people):
1. harness violations (must be 0);
2. Steals count (expected about 21: 17 good, 4 mid, all Uncommon) and the top 10: name, suffix, price, resale, profit, % of resale, term, evidence;
3. left-out counts by gate;
4. the search idea cards: name, score, reason, facts, badges (expected 10.3; top "Plate · Uncommon · Req. 50-60 · good suffixes", with "Already in your searches" and "Flooded");
5. timing: with `HARNESS.G.debugprofilestop` replaced by `os.clock() * 1000`, a fresh pass (`X.stale = true`, page hidden and shown) pumped one frame at a time: frames, total ms, the longest frame, the largest unit.
Differences from the investigation's 21 are explained in the report (expected: none, since the gate set equals the investigation's `good()` on this file).

---

## 16. Layout preview states (`tests/layout_preview.lua`)
Fixture: `QF.explore` filled directly (entries with `r`, `cls`, `flooded`, `gate0`; `X.b`, `X.mL`, `X.mS`) and `QF.sfc` set; no player names. Each state lints with only `panel>tabBar` lines (the preview renders Size 100%; the panel scales as a whole at 115% and 130%).
`explore_steals` (first selected, strip) · `explore_steal_long` (longest name with all four badges, quality dropped first) · `explore_steal_checking` · `explore_steal_armed` ("Buy · 12g 34s 56c") · `explore_steal_capped` · `explore_steal_notdeal` (status and reason) · `explore_left_out` · `explore_ideas` (5 cards) · `explore_idea_long` (longest name with both badges) · `explore_idea_saved` (note after Add to Snipe) · `explore_steals_none` · `explore_ideas_none` · `explore_running` · `explore_noscan` · `explore_stale` · `explore_stale3` · `explore_closed` · `first_explore` · `snipe_from_explore` · `snipe_from_explore_armed` · `snipe_othersfx`. Removed: every 0.3 Explore state not listed.

---

## 17. Checklist and docs

### 17.1 `docs/V3_EXPLORE_TEST.md` (outline; steps as "Where | Do this | Looks right if")
1. After updating, open the AH and Explore: "Reading your last scan" then Steals (or the no-steals card); nothing in chat; the header's scan line unchanged.
2. Steals: each row's suffix is good or mid (or Rare/Epic), reason line present, no row at the vendor price, Supply up / N listed badges with plain tooltips.
3. Show the ones left out: a known trap (a bad suffix at the item's floor, a flooded item) is there with its gate; the link's tooltip counts.
4. Select a steal; Check now once: one search (the AH's own list may flash), status "Ready to buy" and "Buy · price"; wait 2 minutes: Buy greys.
5. Check now again, Buy: bought; chat "Bought ..."; the row leaves Steals; Ledger > Bought shows it with the price.
6. A steal sold meanwhile: "Sold out: ..." or "Not a steal at the live price" with its reason; Buy stays grey.
7. Spending caps: set Per item below a steal's price: Buy reads "Over your item cap"; Daily the same.
8. Search ideas: at most 5 cards; plate with "Already in your searches" if the Plate search exists; Flooded where shown; reasons read plainly.
9. Add to Snipe: a new chip in Snipe with the card's levels, quality and suffixes; nothing searched until a press. Edit first: the editor prefilled; Cancel keeps nothing.
10. AH closed (/qf ledger then Explore): everything reads; Check now, Buy, Edit first greyed.
11. Sizes 100, 115, 130%: nothing overlaps or spills.
12. Snipe, Price check, Sell, tooltip: unchanged values (fair value).

### 17.2 README.md, README.txt, CHANGELOG
- `README.md` "Explore" section (`README.md:50-60`) rewritten: title "Explore: steals to buy now and searches worth adding"; what a steal is (cheapest listing per item + suffix, judged against its resale value: sales first, else the next copy, a same-or-better suffix of the item, or the same suffix on similar items, each minus 1s, never above fair value); the gates in one list (bad or unknown suffix, vendor price, flooded, the At most / Min profit rule); the left-out list; Check now (1 search) and Buy (1 purchase, caps apply); Search ideas (score in plain words, at most 5, Add to Snipe / Edit first send nothing); the job's 5 ms slices. Line 92 ("One model is used everywhere") gains: "Explore judges steals by resale value; the other tabs show fair value."
- `QuickFlips/README.txt`: the Explore bullet (lines 13-14): "Explore: steals in your whole last scan, judged by what they resell for, to buy right there, and search ideas to add to Snipe,"; step 5 (lines 53-54): "Explore: open it after a scan. Pick a steal, Check now, then Buy. Search ideas: Add to Snipe saves one."
- `CHANGELOG.md`, new section on top:
```
## 0.4.0 - 2026-12-02

- Explore is rebuilt around two sections. Steals: listings to buy now, judged against what they resell for (recent sales, else the next copy or a better suffix of the same item), so a bad suffix at the item's cheapest price is no longer shown as a deal. Bad suffixes, vendor-price items and flooded items are left out, and "Show the ones left out" says why for each.
- Buy right in Explore: Check now looks the listing up (1 search), then Buy buys it (1 purchase). Spending caps apply as in Snipe.
- Search ideas: up to 5 saved searches backed by your own flips and today's steals, each with a one-line reason and a Flooded warning when supply is high. Add to Snipe saves one; Edit first opens the editor. Neither sends anything.
- The four old Explore views and their filters are gone; At most and Min profit stay.
```
Version 0.4.0 is set by `release.ps1 -Version 0.4.0` (TOC and README.txt) only after the owner okays the build.

---

## 18. Decisions (default) and open questions
1. Unknown suffixes fail the Steals gate (8.2); the literal "not horrible" would add 4 false weapon deals on the real file.
2. One steal per item + suffix, its cheapest copy (8.1); buying a cluster (0.3 Price gaps) is gone.
3. Snipe, Price check, Sell and the tooltip keep fair value (4.6); a search added from an idea is judged by fair in Snipe, so Snipe can star a listing Explore would leave out. Owner to decide whether they move to resale, and whether Sell's suggested price should undercut the next copy.
4. Suffix classes are recomputed per snapshot in session memory (5.4), not saved; other tabs see them only after Explore has run once in the session (they do not use them yet).
5. Search-idea buckets use fixed 10-level bands and no slots (10.1): the investigation's merged Jewelry 20-49 idea (3 steals) does not appear, since each band holds 1.
6. "Already in your searches" at 75% coverage (10.5); "Flooded" card badge at a 40% flooded share (12.2); "Supply up" at 1.25x (12.1).
7. Thresholds (0.8 / 0.4 sale ratio, 1.1 / 0.75 factor, 1.5x flood, the score) are fitted to one file with 2 days of sales; the classes will move as the 14-day window fills. A later check: log every steal and whether a relisted copy sold within 48 h.
8. Rare and Epic pass the suffix gate whatever their suffix (8.2).
