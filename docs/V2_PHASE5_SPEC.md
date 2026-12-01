# QuickFlips v2 phase 5: Explore (build spec)

Status: written 2026-12-01 from the owner's standing decisions (ledger "v2 phases 4 (Price check) and 5 (Explore)": every v2 design default taken on 2026-11-26, the one-model fair value of 2026-11-30, the same-suffix rule of 2026-11-29). Each choice the design leaves open has a **Decision (default):** line the owner can override. This spec is self-contained: build from it, the earlier phase specs (`docs/V2_PHASE2B_SPEC.md`, `docs/V2_PHASE3_SPEC.md`, `docs/V2_SELL_FOCUS_SPEC.md`) for what those phases built, and the repo. "Design §x" names a section of the approved v2 product design; "the Explore mockup" is its approved board. Where this spec and the mockup differ, this spec wins and section 20 says why.

Code citations are `file:line` at repo HEAD `f1f056e` (the sharing commits on top of `84da16e`). "**new**" marks anything that does not exist yet.

**Phase 5 = the Ideas tab replaced by Explore**, a flip finder over the whole last scan:
- four views of one scan: **Where the flips are** (groups by type, slot, quality and 5-level band, most total profit first, "Not in your searches" on what your saved searches miss), **Underpriced** (every idea, Snipe's columns), **Price gaps** and **Sells fast**;
- every idea is one item + suffix name's cheapest listing (not yours) in the last scan's snapshot, every snapshot part of that suffix name merged (the unit `keysOf` and Sell's `db.live` answers use), priced by `QF.fair`, the one model Sell, Snipe and the tooltip use;
- local filters that send nothing, with an optional **Like:** that copies a saved search, never the default;
- **Snipe it** = the one item search Snipe already sends for a row, landing the idea in Snipe with Buy armed on the idea's own suffix; **Save as search** opens the editor prefilled and saves nothing; **Search in Snipe** (Sells fast) = one browse;
- the whole-scan work in a time-sliced job (about 5 ms per frame) with a memo and exact invalidation;
- the Ideas engine and tab deleted; each card's signal accounted for; the login summary and the spending caps kept working.

Target: World of Warcraft: Forever, client 1.60.1, retail 12.1.5 UI/API, TOC 16001, Lua 5.1. The game loads `QuickFlips/` live.

**Amended at the build (owner's decisions of 2026-12-01, the ledger's "v2 phases 4 and 5"):** phases 4 and 5 are built in parallel from `f1f056e` and merged; this phase owns `C.searchFinds` (phase 4 builds the identical function from 6.4; the merge keeps one copy), the removal of Scan.lua's judge phase and every shared deletion of section 19 (done in this phase, not at the merge), `QF.ui.blank`, `QF.jobRunning` and the `C.fairSfx` memo. The Stale chip in Sell rows is not built (section 20). The version becomes 0.3.0 with the new tabs. Section 23 lists what the build did differently and why.

User facts that size this phase: UI scale 0.64 (Size 100/115/130% all fit; the 760 x 620 panel docks). Browse pages hold 500 rows. The Next key is F6. Faction AH cut 5%. A sold auction refunds its deposit. The last scans held 73,340 to 104,517 listings in 19,426 to 22,392 item + suffix groups over about 3,800 items (section 5.6).

---

## 1. Hard rules (GLUE_SPEC "Non-negotiable rules"; unchanged)

1. **P13.** The four restricted `OnClick` lines stay byte for byte: Buy `UI.lua:1565`, Post, Confirm post and Cancel in `SellUI.lua` (`docs/V2_SELL_FOCUS_SPEC.md` 9). Explore has no restricted button: Snipe it, Search in Snipe and Scan now are ordinary buttons whose click handler makes one request call (the same as Snipe's row click, `UI.lua:1672`).
2. **One press, one request.** One click or key press sends at most one server request or AH action, only with the AH open and `C_AuctionHouse.IsThrottledMessageSystemReady()` true (section 12). Nothing is sent by the job, timers, events, `OnShow`, tab opens, view switches, filter changes or typing.
3. **No hooks, no globals, frames once.** No hooks on `C_AuctionHouse` or `AuctionHouseFrame`; no Blizzard frame modified; no new globals; no named frames. Every Explore frame, font string and texture is created once in `ui.buildExplore`; a refresh only sets text, colours, sizes, points and visibility.
4. **Time slicing.** Whole-scan work runs in our own unnamed frame's `OnUpdate`, about 5 ms per frame, never in a frame where a scan runs (section 5).
5. **Pure maths in Core.lua** with tests; no WoW call there (`tests/run.lua`'s purity check).
6. **No player names**; on-screen text ASCII plus `·` and `×` (2b 4.5); glyphs are the verified art of 2b 4.3 (the sort arrow, the coins). "←" "›" "–" of the mockup are written `<` `>` `-` in game, as "< Back" (`UI.lua:2657`) and "Req. 50-60" already are.
7. **No libraries, no outside code.** Repo hygiene: no authoring-tool attributions, no temporary-folder paths, no player names in any repo file.

---

## 2. Requirements (ledger "v2 phases 4 and 5")

| # | Requirement | Where |
|---|---|---|
| 236 | Explore replaces Ideas: Where the flips are (type, slot, quality, 5-level band; total profit; "Not in your searches"), Underpriced, Price gaps, Sells fast (empty until sales are seen); each idea one snapshot listing named base item + suffix, priced by `QF.fair`. | 7, 8 |
| 237 | Local filters that send nothing (Like, Type, Slot, Quality, Req., Suffix, Min profit, "At most N% of fair"); whole-scan work time-sliced, never while a scan applies. | 5, 7.6, 8.3 |
| 238 | Snipe it (1 search, the request Snipe sends for a row), Save as search (editor prefilled, sends nothing), Search in Snipe (1 search); Ideas cards retired with their signals moved or recorded; login summary and spending caps keep working. | 9, 10, 11, 13 |
| 239 (phase 5 part) | P13 lines byte-identical; one click = at most one request; no new globals, named frames or hooks; lint only `panel>tabBar` at every Size; fresh-install empty states for every new view; this spec as `docs/V2_PHASE5_SPEC.md`; checklist `docs/V2_PHASE5_TEST.md`; README updated; the zip rebuilt (at the merge, section 19). | 1, 8.9, 16, 17, 19 |
| 240 (phase 5 part) | The owner runs `docs/V2_PHASE5_TEST.md` in game. | 18 |
| V33 | Fresh-eyes verification of phases 4 and 5 together. | 16.6 |

---

## 3. Later decisions that win over the design, and what changes file by file

### 3.1 What overrides the design
- **One fair value.** Ideas, groups, gaps and the detail strip all read `QF.fair` (`Data.lua:664`), gear through `gearFair` (`Data.lua:621`): this item + your suffix first, then similar items + your suffix, then other suffixes scaled (`docs/V2_SELL_FOCUS_SPEC.md` 23). No Explore-only value. The design's "suffix-adjusted Price gaps" across suffixes are dropped (3.1 next point).
- **Same suffix, as in Sell** (ledger 207): an idea is one item + suffix **name** (every snapshot part that carries that name, as `keysOf` merges them, `keys[keyName(e.part)]` `Data.lua:424-425`, and as Sell records live answers, `local name = e.part == "0" and "0" or e.sfx` `SellUI.lua:1826`). Price gaps compare listings of the same item + suffix name only. The Suffix filter picks one suffix. Snipe it arms only a listing of the idea's suffix name.
- **Saturation** (ledger 225, `docs/V2_SELL_FOCUS_SPEC.md` 24): an idea whose item + suffix name other sellers list 2 or more times carries the same "N listed" badge and colour as a Snipe deal (`crowd`), with its own tooltip (8.4; Snipe's title "N listed: may be saturated", `UI.lua:1039`, speaks of a live search). A warning only: sorting never reads it.
- **Scan pairing and `db.sales`** (ledger 226, Sell focus 23): Sells fast reads `db.sales` (scan-detected sales, `Core.salesList`, `Core.lua:342`) and your own sold flips.
- **`db.live` answers** move fair values (`keysOf`, `Data.lua:431-434`) and invalidate the items they touch (5.4); they never add or remove an idea.
- **The current shell** (2b, phase 3, Sell focus): Explore is built with `QF.ui`'s builders (`UI.lua:2933-2942`), fonts `FONTS` 12/14/16/20 (`UI.lua:28-31`), colour tokens `C` (`UI.lua:23-25`), and Snipe's row geometry (`UI.lua:997-1054`).

### 3.2 File by file

| File | Change |
|---|---|
| `ExploreUI.lua` | **New** (after `SellUI.lua` in the TOC, where `IdeasUI.lua` was): `QF.explore` (session state), the job (5), the filters (7.6), the page (8), Snipe it, Save as search and Search in Snipe (9-11). |
| `Core.lua` | `C.fairSfx(o, P, M)`: optional per-pass memo (6.1). **New** pure functions (6.2-6.8): `C.exploreBand`, `C.exploreGroupKey`, `C.searchFinds`, `C.exploreFilter`, `C.exploreGroups`, `C.priceGap`, `C.sellsFast`. Deleted with their tests: `C.maxBuy` (`Core.lua:436`) and `C.netSale` (`Core.lua:815`), whose only caller was `Ideas.lua` (`Ideas.lua:78`, `:204`); the section comment "Deal maths (Ideas.lua's maxBuy)" (`Core.lua:428`) loses its Ideas words (`netOf` stays if another caller reads it, else goes with `C.maxBuy`). |
| `Data.lua` | `gearFair` passes `c.memo` to `Core.fairSfx` (`Data.lua:643`); **new** `QF.onLive` callback list fired by `QF.recordLive` when it writes (`Data.lua:493-504`); **new** `function QF.jobRunning() return J ~= nil end` beside `QF.upkeepRunning` (`Data.lua:322`; `J` is the login job, `Data.lua:243`); `QF.ideas` and its `slots` deleted (`Data.lua:839-882`); `db.dismissed` dropped from the defaults (`Data.lua:40`) and set to nil at load (next to `db.opt.minDays = nil`, `Data.lua:1000`); the `opt` comment "(UI.lua, IdeasUI.lua)" (`Data.lua:19`) reads "(UI.lua, LedgerUI.lua)". |
| `Sniper.lua` | `onItem` (`Sniper.lua:445-490`): an entry with **new** field `o.onlySfx` (Explore's: the idea's suffix name, `"0"` for none) takes only results of that suffix name; a new status `othersfx` (9.3). Nothing else. |
| `UI.lua` | Tab `ideas` becomes `explore`, label "Explore" (`UI.lua:1467`); `REHOSTED` loses `ideas` (`UI.lua:2813`); `buildIdeas` call becomes `buildExplore(pages.explore)` (`UI.lua:2828`); `BADGES` gains `notin` (`UI.lua:35-38`); `STATUS` gains `othersfx` (`UI.lua:719-721`); the Snipe card's Explore note and its "< Explore" button (9.4); `addSearch` (`UI.lua:2736-2746`) replaced by `newSearch` and `openEditor`'s prefill (10); `QF.ui` exports `num`, `newSearch` and `blank` (`UI.lua:1795`) instead of `addSearch` (`UI.lua:2942`); comments: "(saved, or from Ideas)" (`UI.lua:740`) reads "(saved, or a temporary one)", the shared-with list (`UI.lua:2931`) names ExploreUI.lua for IdeasUI.lua. |
| `LedgerUI.lua` | The "In unsold stock" card's tooltip (`LedgerUI.lua:378-379`) gains the Spent today line (13.3): `card()` (`LedgerUI.lua:292-307`) takes `tipText` as a string or a function. Nothing else. |
| `Mail.lua` | The login summary's Ideas line becomes a stale-lots line (13.2). |
| `SellUI.lua` | `S.onOwned` and `S.statusOf` are deleted if no reader is left (their only readers were IdeasUI and `QF.ideas`: `IdeasUI.lua:177`, `Data.lua:870`): `SellUI.lua:57` (`onOwned = QF.hooks()`), `:60` (comment), `:918`, `:1910`; the comment "an Ideas card's 'Open in Sell'" (`SellUI.lua:1984`) drops those words. |
| `Ideas.lua`, `IdeasUI.lua`, `tests/ideas_test.lua` | Deleted. |
| `QuickFlips.toc` | Remove `Ideas.lua` (`QuickFlips.toc:12`); `IdeasUI.lua` (`:21`) becomes `ExploreUI.lua`. |
| `tests/run.lua` | `PURE` drops `"Ideas.lua"` (`tests/run.lua:6`), `TESTS` drops `"ideas_test.lua"` (`:7`). |
| `README.txt` | Line 11 "Market and Ideas: ..." loses "Ideas"; an Explore line (13.5). |
| `docs/CORE_SPEC.md`, `docs/GLUE_SPEC.md` | The Ideas section (`CORE_SPEC.md:170-199`) replaced by Explore's; in the shared test-runner text (`CORE_SPEC.md:200-216`) only the Ideas words change (`:202` drops `Ideas.lua` and `tests/ideas_test.lua`, `:216` goes); `CORE_SPEC.md:3` drops `Ideas.lua` from the pure files; `C.maxBuy` (`CORE_SPEC.md:94`) and `C.netSale` removed; the new Core functions and `C.fairSfx`'s memo documented. `GLUE_SPEC.md:239-244` (the Ideas tab) replaced by Explore's; `:264` "(Sell, Market, Ledger, Ideas, ...)" reads Explore; `:270` "Five tabs ... Snipe, Ideas, Market, Sell, Ledger" reads Explore. |
| tests | Section 16. `docs/V2_PHASE5_TEST.md` new (18). |

`Ledger.lua` and `Bindings.xml` are not edited in this phase. `Scan.lua` loses its judge phase and its deal, flood and hour lists (amended: done in this phase, section 19); `MarketUI.lua` is touched only where a deletion forces it (its hour heat map and "observed hours" line no longer read anything; phase 4 replaces the file).

---

## 4. Data Explore reads (no request; all already kept)

| What | Where it lives | Read with |
|---|---|---|
| The last scan's listings, each with its unit price, time-left band and suffix part | `db.snap[house] = { t, n, u, i }`, `i[itemID] = "part=tok,tok;..."` (`Data.lua:25`, written by `Scan.lua:308`; group part from the link, `Scan.lua:104`) | `Core.snapDecode` (`Core.lua:245`), `Core.snapFresh` (`Core.lua:264`, within 3 days) |
| Which listings at the scan were yours | the ledger's posts up at `snap.t` | `QF.ctx().mine` (`Data.lua:537-544`, `yoursAt` `Data.lua:524-532`), `Core.markYours` (`Core.lua:1362`) as `keysOf` does (`Data.lua:418-421`) |
| Item facts (class, subclass, slot, quality, required and item level, vendor price) | `db.items` | `QF.factsFor(id, nil, nil, true)` (`Data.lua:377`; stored facts only, as the scan's judge, `Scan.lua:197`) |
| Suffix names of snapshot parts | `db.sfxBonus` | `QF.sfxName(part)` (`Data.lua:121`) |
| Fair value, evidence, sources, why none | `QF.fair(hk, id, c, price, fx)` | `Data.lua:664`; `QF.fairSources` (`:765`), `QF.fairWhy` (`:817`) |
| Profit | `QF.verdict` terms: cut `db.opt.cut[house]`, the 8 h deposit `QF.deposit(vendor, 2, c)` (`Data.lua:199`, `DEFAULT_DUR` `Data.lua:9`), sell-through `f.st.str` | `Core.profit` (`Core.lua:737`) |
| Scan-detected sales | `db.sales[house][itemID]` "day:price:part" | `Core.salesList` (`Core.lua:342`) |
| Your flips, lots, items, stale lots | `QF.ledger()` (`Mail.lua:32-80`): `flips` (key, ask, sellT, profit), `byName[name].item` (Risky), `hold.stale` | `Core.isTrap` (`Core.lua:989`), `L.openStats` (`Ledger.lua:97`) |
| Saved searches | `db.searches` | `QF.searchQuery(s)` (`Sniper.lua:48`) for the classes as sent |
| Base names, icons | client cache | `C_Item.GetItemInfo(id)` (first return), `C_Item.GetItemIconByID(id)` (as `UI.lua:1058`) |

Pets (`"p:<species>"` keys) are left out of Explore: their Snipe search needs a species ItemKey the snapshot lacks. A listing whose suffix part has no learned name (its item was uncached at the scan) is left out and counted (8.1 tooltip).

---

## 5. The whole-scan job (ledger 237)

### 5.1 What one pass does
A pass walks every item of `db.snap[house].i` (`next()` cursor, one unit at a time) and builds `QF.explore.entries`: one **entry** per item + suffix name that has at least one other seller's listing, a fair value with Some evidence or better, and its cheapest other listing at or under fair value (a **candidate**). It also fills `gmin` (every name's cheapest other listing per group, for Sells fast) and the sales list (5.3).

At the pass start it counts the items: `total` = the keys of `snap.i` (one `next()` walk, about 3,800 keys, under 1 ms; pets included and counted done when skipped). The progress is `done / total` items (8.1). **Decision (default):** count items, not item + suffix names, because names are known only once each item string is decoded (34-66 ms for all, 5.6, more than one frame).

### 5.2 Units (each well under 5 ms)
- **items** (one item + suffix name per unit; the first unit of an item decodes it):
  1. `hk` numeric only (pets skipped). `fx = QF.factsFor(id, nil, nil, true)`; no `fx.class`: skip the item (counted "no item data").
  2. First unit of the item: `list` = every listing of `Core.snapDecode(snap.i[hk])` as `{ p, id, part }` (the loop of `keysOf`, `Data.lua:418-420`), then `Core.markYours(list, c.mine)` (`Data.lua:421`). Each listing's **name** is `"0"` for part `"0"`, else `QF.sfxName(part)` (the `keyName` rule of `Data.lua:402`, without its `"?" .. part` placeholder); a part with no learned name: its listings are skipped and counted. Per name: `others` = the listings not yours, from every part of that name, sorted ascending by `p` (tokens are ascending only within one part, `Core.lua:231-243`, so merging parts needs the sort), `parts` = the set of parts seen, `mine` = how many are yours. `names[id] = C_Item.GetItemInfo(id)` (nil when uncached; 8.6). `groupOf[id] = Core.exploreGroupKey(fx)` (6.3); the item joins `byGroup[groupOf[id]]` and, for gear, `bySim[Core.simGroup(...)]` (`Core.lua:465`).
  3. Each name (one unit): skip when `#others == 0` (only yours). `sfx` = nil for name `"0"`, else the name. Update `gmin[g]` and `gmin[g .. "|" .. (sfx or "0")]` with `others[1]`. `fx.sfx = sfx`; `f = QF.fair(hk, id, c, others[1], fx)` (the listing never prices itself, `Data.lua:630-634`; `keysOf` prices the same merged name, `Data.lua:424-425`). Candidate when `f.v`, `f.ev ~= "Thin"` and `others[1] <= f.v`: append the entry (5.5).
  - Example: an item with part A at 19,500 and 79,000 and part B at 30,000, both "of the Monkey": one entry, `others` 19,500 / 30,000 / 79,000, `n` 3, `parts` {A, B}. Per part, A alone would show a false gap (19,500 then 79,000) under a 3g copy.
- **sales** (one `db.sales[house]` item per unit; 5.3).
- **found** (one entry or sale per unit): `e.fs` = the saved searches that find it (6.4), as the string `",1,3,"` of their indexes (`","` = none). Each search's `q` (6.4) is built once at the start of the found units (per pass, and again when the searches change). Runs again alone when the searches change (5.4).

### 5.3 Sales units
For each item in `db.sales[house]`: each `Core.salesList(str, today)` entry `{ d, p, g }` (g = the part) becomes `{ d, p, id, g = groupOf[id] or exploreGroupKey(facts), sfx (the part's name, as 5.2.2), key }`. Your own sold flips are added at refilter time from `QF.ledger().flips` (a few hundred at most): `f.sellT` within 14 days, `f.ask` the price, `f.key` the item + suffix (link key, `Core.keyFromLink`, `Core.lua:20`), turned into the name key of 5.5 (`id .. "|" ..` the part's name).

### 5.4 Memo and invalidation
`QF.explore` (**new**, session only, never saved) holds the pass: `{ state = "idle" | "running" | "done", house, snapT, simX, today, at, total, done, entries, byKey, byGroup, bySim, gmin, sales, names, groupOf, dirty = {}, sig, c }`.

| Event | Effect |
|---|---|
| New scan (`QF.onScanDone`, `Data.lua:58`) | Whole pass stale: restarts now if Explore is shown, else at its next show. A pass running when the scan starts restarts after it. |
| New live answer (`QF.recordLive` writes; **new** `QF.onLive(id)` fired at its end) | `dirty[group]` for `id`'s similar-items group (`Core.simGroup` of its facts), or `dirty[id]` for an item without one. Every item of that group is judged again (5.2): a live answer moves its own key and its similar items' and other-suffix layers, all inside that group (`gearFair` reads only `groups[g]`, `Data.lua:636-641`). |
| New ledger entry (`QF.onLog(r)`, `r.e` post, sold, expired or cancel: the `ASKS` of `Data.lua:227-228`) | The same for `Core.itemIDFromKey(r.key)` (no key yet: nothing). A buy changes no fair value; its effects (You hold, Risky, Items you've flipped) are read at display time. |
| House change (`QF.house()` differs from `house`) | Whole pass stale. |
| `opt.sim` changed (Options, `UI.lua:2685`) | Whole pass stale (`simX ~= QF.db.opt.sim`). |
| A new UTC day (`QF.today() ~= today`) | Whole pass stale (the 3-day window and the recency weights, `memoFor`, `Data.lua:221-223`). |
| Pass older than 3 hours at a show | Whole pass stale. **Decision (default):** rebuild after 3 h; the recency weights (half-life 2 days, `C.SFX`, `Core.lua:570`) drift about 4% in 3 h, and the header turns amber at 3 h too (`UI.lua:1440`). |
| Saved searches changed (signature `sig` differs at a refilter: each search's name, text, levels, item levels, qualities, classes and suffixes, joined) | Only the **found** units run again. |

**Dirty units.** When `dirty` is not empty and the pass is done, the job runs the items units for every item of each dirty group again with a fresh `c = QF.ctx()` and a fresh memo: first it removes those items' entries and `gmin` contributions, then rebuilds them and runs their **found** units. Events during a pass only add to `dirty`; the pass takes a fresh `c` at its next unit (its memo goes with the old `c`) and runs the dirty units when its walk ends.
- **Decision (default):** during a dirty-only re-run the page keeps showing the old rows (no progress card, no "-" counts) and repaints when it ends. It starts at once when Explore is shown, else at its next show (as a stale pass, 5.7).

**A fresh `c` when the ledger moves.** At each unit the job compares `QF.ledger()` with `c.led` (`Data.lua:543`); `QF.ledger()` builds a new table at most every 60 s (`Mail.lua:34`). When they differ it takes a fresh `c = QF.ctx()` with a fresh memo before the unit. Otherwise `keysOf`'s memo, keyed by `c.outs` and `c.mine` (`Data.lua:410-413`), would be rebuilt each time the job and a caller with a fresh `c` (Sell, the tooltip) take turns.

**The fair memo.** Each pass's `c` gets `c.memo = { kv = setmetatable({}, { __mode = "k" }), b = setmetatable({}, { __mode = "k" }) }` (**new** field; `QF.ctx` makes a new table per call, so no other caller has one; weak keys, so the item tables of a wiped `keysOf` memo can be freed). `gearFair` passes it on: `Core.fairSfx({ ... }, nil, c.memo)` at `Data.lua:643`. Data.lua's own memos (`keysOf` per item, `factorsOf` per type, `Data.lua:408-467`) are still wiped by `QF.fairChanged` (`Data.lua:213-219`) on every scan, every ask, every `db.live` write and a new day; a wipe makes `keysOf` build new tables, so the pass memo simply misses (6.1).

### 5.5 An entry (all numbers in copper)
`{ key, id, sfx, parts, p, p2, p3, p4, n, mine, v, ev, gain, dep, g, class, sub, inv, q, req, ilvl, lo, hi, kind, fs }`:
`key` = **new** name key `id .. "|" .. (sfx or "0")` (not a link key: one name can carry several parts, `db.sfxBonus[name]` is a set of parts, `Data.lua:36`); `sfx` = the suffix name, nil for none; `parts` = the set of snapshot parts of that name seen; `p`..`p4` = the 4 cheapest other listings over all those parts; `n` = other listings of the name (every part); `mine` = yours; `v`, `ev` = `f.v`, `f.ev`; `gain = Core.profit(0, v, o)` with `o = { cut, deposit = dep, str = f.st and f.st.str }`, so an idea's profit is `gain - p` (`Core.profit` is linear in price, `Core.lua:737`); `dep` = the 8 h deposit; `g` = group key; `lo`, `hi`, `kind` = its band (6.2); `fs` = 5.2.

### 5.6 Cost, measured
Measured in lua5.1 on read-only copies of the saved file from three scans, running Data.lua's per-key work (`keysOf`, the similar items within `opt.sim` = 3, `Core.fairSfx`) for every gear key at its cheapest listing:

| Scan | Listings | Item + suffix groups (gear keys) | Items | Today | With the memo (6.1) | 5 ms frames with the memo | At 60 / 30 fps |
|---|---|---|---|---|---|---|---|
| 11-27 23:49 | 87,236 | 19,842 (19,336) | 3,824 | 188-195 µs a key, 3.6-3.8 s | 59.6 µs, 1.15 s | 231 | 3.9 / 7.7 s |
| 11-29 23:54 | 104,517 | 22,392 (21,874) | 3,877 | 208-215 µs, 4.6-4.7 s | 61.9-64.7 µs, 1.35-1.42 s | 271-283 | 4.5-4.7 / 9.0-9.4 s |
| 11-30 19:48 | 73,340 | 19,426 (18,930) | 3,768 | 184-193 µs, 3.5-3.6 s | 60.1-60.3 µs, 1.14 s | 228-229 | 3.8 / 7.6 s |

- Each fair-value call looks at a median of 11 items (90th percentile 21-22, at most 36). The memo results were identical on every key (v, evidence, layer, typical range: 19,336 of 19,336, 21,874 of 21,874, 18,930 of 18,930).
- Decoding every item string: 34-66 ms; `keysOf` for every gear item (Data.lua's keys phase already does it after login and each scan): 62-75 ms.
- Candidates (cheapest at or under fair, Some or better): 7,426 to 9,736 of the keys; ideas at 60% and 1g: about 390 to 600 in about 200 to 250 groups. One numeric filter pass over the candidates: under 0.5 ms.
- Non-gear items (about 500 per scan) take `Core.fair` on their own listings: a few µs each.
- **Decision (default):** add the memo. Without it the first pass takes 12-16 s at 60 fps. In-game speed is not measured; the progress line (8.1) covers a slower client.

### 5.7 When it runs
- **Decision (default):** it starts when the Explore page shows and the pass is not valid (5.4), or after a scan while Explore is shown; it never starts at login (no cost unless Explore is used). It keeps running when you leave the tab, so coming back shows the result.
- Each frame: return at once while `QF.scanState().running` (`Scan.lua:389-392`, the same test as `Data.lua:260`) or **new** `QF.jobRunning()` (Data.lua's login job in any phase: facts, upkeep or keys, `Data.lua:240-268`; it covers `QF.upkeepRunning()`, `Data.lua:322`); else units while `debugprofilestop() - t0 < 5`. So Explore never shares a frame with Data.lua's job (no 10 ms frames after a scan), and `QF.factsFor`'s `QF.needFacts()` (`Data.lua:378`, `:325-327`) never finishes the facts phase inside one of Explore's units.
- Results appear when the walk (and any dirty units) end; until then the page shows the progress (8.1).
- Session memory: the candidates (up to about 10,000 small tables) plus `names`, `gmin` and the indexes; kept for the session.

---

## 6. New and changed Core functions (pure; `tests/core_test.lua`)

### 6.1 `C.fairSfx(o, P, M)` (changed: optional `M`)
`M = { kv = {}, b = {} }` (the caller may make both weak-keyed, 5.4) or nil. With `M`, for every similar item (`i >= 2`): its key evidence `kvs[i]` is `M.kv[o.items[i]]`, computed once (`Core.lua:639`), and its base value `bs` entry is `M.b[o.items[i]]` (`false` for none), computed once with `B(i)` (`Core.lua:652`). The judged item (`i = 1`) is never memoized (it may be a copy with one listing out of its view, `Data.lua:630-634`). Results are identical with or without `M`.
- Valid only while `o.t` is the same and no item table it has seen changes: the caller makes a new `M` per pass (per `c`, so per `c.now`), and `keysOf`'s tables are never changed after they are built (a wipe builds new ones). A similar item's `B` uses the judged item's factor table, which is the same for every item of a similar-items group (the group fixes class and subclass, `Core.lua:465-470`), and a table only ever appears as a similar item of its own group.
- Example: the three scans above, every key identical (5.6).

### 6.2 `C.exploreBand(req, ilvl)` (**new**) -> `lo, hi, kind`
Required level when known (`> 0`), else item level, else nil: `lo = max(1, x - x % 5)`, `hi = x - x % 5 + 4`, `kind` "req" or "ilvl".
- `(36)` -> 35, 39, "req"; `(50)` -> 50, 54, "req"; `(3)` -> 1, 4, "req"; `(nil, 57)` -> 55, 59, "ilvl"; `(0, 0)` -> nil.

### 6.3 `C.exploreGroupKey(fx)` (**new**) -> key, `lo`, `hi`, `kind`
`class .. "." .. sub .. "." .. slot .. "." .. q .. "." .. band` with `sub` = the subclass for armor (4) and weapons (2), else 0; `slot` = the inventory type for armor (Robe 20 counts as Chest 5, as `C.simGroup`), else 0; `band` = `lo` for "req", `"i" .. lo` for "ilvl", `"-"` for none.
- Nightscape Tunic (4, 2, inv 5, q 2, req 36) -> `"4.2.5.2.35"`; a robe (4, 1, inv 20, q 2, req 33) -> `"4.1.5.2.30"`; a two-handed sword (2, 8, q 2, req 37) -> `"2.8.0.2.35"`; a recipe with no level (9, 3, q 2) -> `"9.0.0.2.-"`.

### 6.4 `C.searchFinds(s, q, it)` (**new**) -> `true`, or `false, step`: "Not in your searches" exactly
Would saved search `s` return listing `it` = `{ class, sub, inv, q, req, ilvl, sfx, name }` (`sfx`: a name, nil for none; `name`: base name + suffix, nil when unknown)? `q` is the search as Snipe records it when sending, `{ classes = QF.searchQuery(s).itemClassFilters, qualities = set of s.qualities, minLevel = s.minLevel, maxLevel = s.maxLevel }` (`Sniper.lua:359-361`), built by the glue once per search at the start of the found units (5.2; not per refilter: the found units are the only callers).

Every field a saved search has (`blank()`, `UI.lua:1795-1800`) and whether it decides "finds":

| Field | Where Snipe applies it | Counts |
|---|---|---|
| `classes` (plain classes, armor types, slots) | sent: `itemClassFilters` (`Sniper.lua:52-68`) | yes, step 1 "type" |
| `qualities` | sent: quality filters (`Sniper.lua:50`) | yes, step 1 "quality" |
| `minLevel`, `maxLevel` | sent (required level) (`Sniper.lua:72-73`) | yes, step 1 "level" |
| `text` (Name has) | sent: `searchString` (`Sniper.lua:70`) | yes, step 2 "name" |
| `uncollected` | sent: the Uncollected only filter (`Sniper.lua:51`) | no (see the decision) |
| `ilvlMin`, `ilvlMax` | Snipe's judge, the row's item level (`Sniper.lua:132-133`) | yes, step 3 "ilvl" |
| `suffixes` | Snipe's judge (`Sniper.lua:141-154`) | yes, step 3 "suffix" |
| `maxPct`, `minProfit`, `minEv`, `vendor`, `sim` | the deal rule and its value window | no |
| `name`, `rotate`, `sound` | labels and behaviour | no |

1. Server side, as sent: `C.fits` (`Core.lua:894`) run in three parts so the failing one is known: `{ classes = q.classes }` ("type": class, subclass and inventory type against the type x slot filters `QF.searchQuery` sends, `C.armorFilters` `Core.lua:872`, which adds Robe beside Chest), `{ qualities = q.qualities }` ("quality"), `{ minLevel, maxLevel }` ("level"; an unknown required level passes).
2. Name has: `s.text ~= ""` and a known `it.name` that does not contain it (plain find, both lower-cased) -> `false, "name"`. An unknown name passes.
3. Snipe's own checks (`judge`, `Sniper.lua:123-154`): item level outside `s.ilvlMin`..`s.ilvlMax` (0 = any) -> `"ilvl"`; `s.suffixes` not empty and `it.sfx` nil -> `"suffix"` (Snipe's "no suffix"); `it.sfx` not in `s.suffixes` -> `"suffix"`.
4. Else true. **Decision (default):** "Uncollected only" is not checked (it needs a client transmog read per listing): such a search counts as finding the listing. The deal rule (max %, min profit, evidence) is not part of "finds": a search that would list it unstarred still finds it. Every saved search counts, in Next rotation or not. Name has is read as a plain, case-insensitive part of the full name, which is how the Auction House's search box behaves for whole words.

Examples, with the Plate search (`classes = { 4, { class = 4, sub = 4 } }`, qualities 2-4, req 45-60, suffixes of the Champion, of the Defender, of the Knight, of the Physician):
- Templar Legplates of the Monkey (4, 4, 7, 2, req 52): fits, but its suffix is not in the list -> `false, "suffix"` (the mockup's "Plate legs · Uncommon · req. 50-54 [Not in your searches]").
- Lofty Legguards of the Defender (4, 4, 7, 2, req 50) -> true.
- Nightscape Tunic of the Monkey (4, 2, 5, 2, req 36): leather fails the class filter -> `false, "type"`.
- Commander's Leggings of the Champion at req 61 (the search stops at 60) -> `false, "level"`; the same with an unknown required level -> true.
- The same search with no suffixes and text "templar": Templar Legplates of the Monkey -> true; text "lofty" -> `false, "name"`; an unknown name passes.
- A listing without a suffix against the Plate search -> `false, "suffix"`.

`it.fs` (5.2) = `","` plus each finding search's index and a comma. "Not in your searches" = `fs == ","`.

### 6.5 `C.exploreFilter(entries, F)` (**new**) -> ideas
`F = { maxPct, minProfit, qmin, cls, sub, inv, reqLo, reqHi, sfx, like, flipped }`. An entry is an idea when, in this order (cheapest tests first):
1. `e.p <= F.maxPct * e.v` and `e.gain - e.p >= F.minProfit` (with the candidate rule, 5.1, this is exactly `C.verdict(e.p, f, { maxPct, minProfit, minEv = "Some", vendor = false }, o).star == "full"`, `Core.lua:748-776`);
2. `e.q >= F.qmin`;
3. `F.cls`: `e.class == F.cls` and (`F.sub` nil or `e.sub == F.sub`); `F.inv`: `e.inv` (20 read as 5) `== F.inv`;
4. `F.reqLo` or `F.reqHi` set: `e.req` known and inside; unknown is out;
5. `F.sfx`: `"0"` keeps no suffix, a name keeps that suffix;
6. `F.like`: a string `",i,"` keeps `e.fs` containing it (plain find); `"flipped"` keeps `F.flipped[e.key]` (`F.flipped` = the set of name keys `id .. "|" .. name` of your sold flips, built by the glue from `QF.ledger().flips[].key`, so every part of a flipped suffix name matches).
Sorted by profit `e.gain - e.p` (largest first), then `e.key`.
- Example (the mockup, cut 5%, a 20s deposit, sell-through 50% so one lost deposit, `C.profit` `Core.lua:729-737`): Nightscape Tunic of the Monkey p 19,500, v 86,500: gain = floor(86,500 x 0.95) - 2,000 = 80,175; profit 60,675 (+6g 06s); 23% of fair (`C.band`, `Core.lua:720`) <= 60% -> idea. Templar Crown of the Defender 3g 45s at fair 3g 99s: 86% > 60% -> out.

### 6.6 `C.exploreGroups(ideas)` (**new**) -> groups
One group per `e.g`: `{ g, n, total = sum of profits, ideas (profit order), notIn = how many have fs == "," }`, sorted by `total` (largest first), then `g`.
- Example, the mockup's Leather chests · Uncommon · req. 35-39 (cut 5%, deposit 2,000): of the Monkey 19,500 / 86,500 -> +60,675; of Agility 24,000 / 79,000 -> +49,050; of the Whale 33,000 / 72,000 -> +33,400; Guardian Armor of the Bear 21,000 / 66,000 -> +39,700; of Stamina 25,500 / 61,000 -> +30,450; n 5, total 213,275 ("+21g 32s", the mockup's number), best of the Monkey.

### 6.7 `C.priceGap(e, cut, minProfit)` (**new**) -> gap or nil
Same item + suffix only. With `ps = { e.p, e.p2, e.p3, e.p4 }`, for `k` = 1 to 3 while `ps[k + 1]`: a gap at `k` when `ps[k] <= 0.6 x ps[k + 1]` and `ps[k + 1] <= 1.1 x e.v`. Then `relist = ps[k + 1] - 100` (1s under the next listing), `buy = ps[1] + ... + ps[k]`, `profit = k x (floor(relist x (1 - cut)) - e.dep) - buy` (one lost deposit per item). Returns the `k` with the largest profit at or over `minProfit`: `{ k, buy, next, relist, profit }`.
- `ps` 19,500 / 24,000 / 79,000 / 95,000, v 86,500, dep 2,000: k 1 no (19,500 > 14,400); k 2 yes (24,000 <= 47,400; 79,000 <= 95,150): relist 78,900, keep 74,955 each, profit 2 x 72,955 - 43,500 = 102,410 (+10g 24s); k 3 no -> k 2.
- `ps` 27,500 / 56,000, v 58,900: k 1: relist 55,900, keep 53,105, profit 53,105 - 2,000 - 27,500 = 23,605 (+2g 36s).
- Next over 110% of fair (`ps` 19,500 / 96,000, v 86,500) -> nil. A profit under `minProfit` -> nil.
- Review note: the gap's profit charges one full 8 h deposit per item, while `C.profit` charges `lostDeposit` by sell-through (`Core.lua:729-737`). Kept: the design gives the gap rule ("profit counts one lost deposit per item", design 4.3), and a relist 1s under the next listing is the price most exposed to an undercut. The gap's sum line names it ("one lost deposit each", 8.7), so the two views say which rule they use.

### 6.8 `C.sellsFast(sales, today)` (**new**) -> groups
`sales` = `{ { d, p, g, own } }` (day, price, group key; `own` true for your own sold flips). `days` = `today - (the oldest d of the scan-seen sales) + 1`, or of your own sales when no scan-seen sale is left after the filters, clamped 1-14, the same for every group (how long QuickFlips has been seeing sales; **Decision (default):** your own flips count as sales but don't stretch `days`, so one old flip doesn't make every group look slow). Per group: `n`, `perDay = n / days`, `typical = C.median(prices)` (`Core.lua:145`). Sorted by `perDay`, then `n`, then `g`.
- Words: `perDay >= 1`: "about N a day (M sales seen in D days)" with `N = math.floor(perDay + 0.5)`; else "M sales seen in D days". Singular "1 sale", "1 day".
- 6 sales in group G on days today-2, today-1 and today, the oldest sale anywhere today-2: days 3, perDay 2, words "about 2 a day (6 sales seen in 3 days)". 7 sales in 3 days: perDay 2.33, "about 2 a day (7 sales seen in 3 days)". One sale: "1 sale seen in 3 days". Under 1 a day: "4 sales seen in 9 days". Every sale today, first day: "about 3 a day (3 sales seen in 1 day)".

---

## 7. The idea kinds, the filters and Like

### 7.1 Underpriced
The ideas of `C.exploreFilter` (6.5). An idea is the item + suffix name's cheapest other listing at the last scan (every part of the name, 5.2). **Decision (default):** one idea per item + suffix name; its other listings under the limit are counted, not separate ideas (the design counted every listing; the owner's saturation rule makes repeated copies a warning, and Price gaps is the view for buying several).

### 7.2 Where the flips are
`C.exploreGroups` of the ideas. A group's title (the glue builds it; `QF.ui.NOUNS` is exported, `UI.lua:2941`), first rule that applies:
1. Armor subclass 6: "Shields".
2. Armor subclass in `C.TYPE_NAMES` other than 0 (`Core.lua:1091`: 1-4) with a slot noun (`NOUNS`, `UI.lua:724-725`): `<Type> <noun>` ("Leather chests", "Plate legs").
3. Armor subclass 0 (Jewelry & other) with a noun: the noun alone, capitalised ("Rings", "Necks", "Trinkets", "Off-hands", "Cloaks").
4. Armor subclass 0, a slot `NOUNS` lacks: inv 4 "Shirts", inv 19 "Tabards" (**new** Explore-only words), any other "Other armor".
5. Armor subclass 1-4 with a slot `NOUNS` lacks: "<Type> armor" ("Cloth armor").
6. Armor subclass outside `C.TYPE_NAMES` (5 cosmetic, 7-10 relics; the scan keeps every armor, `Scan.lua:7`): the client's name `C_Item.GetItemSubClassInfo(4, sub)` (as `Data.lua:654` reads it for any class), else "Other armor" when it returns nil or "".
7. Weapons: `C_Item.GetItemSubClassInfo(2, sub)`, else "Weapons".
8. Class 9 "Recipes"; class 15 "Other items"; any other class "Other items".
Then " · " and the quality ("Uncommon", "Rare", "Epic"), then " · " and "req. 35-39", "ilvl 55-59" or "any level". Example: "Leather chests · Uncommon · req. 35-39". No rule concatenates a nil (every branch ends in a fixed word).

### 7.3 Price gaps
`C.priceGap` over every entry with `p2` that passes the filters except At most (7.6), sorted by profit. **Decision (default):** a gap is within one item + suffix name (every part of the name, so a same-name copy on another part closes the gap); the design's gaps across suffixes (scaled by suffix factors) are dropped, as Sell compares your suffix only.

### 7.4 Sells fast
`C.sellsFast` over the sales of 5.3 plus your own sold flips of the last 14 days, after the filters except At most and Min profit. Each group shows its cheapest other listing at the last scan (`gmin[g]`, or `gmin[g .. "|" .. sfx]` with a Suffix filter; "-" while the pass runs). **Decision (default):** your own sales count with the scan-seen ones (as Price check's "how fast it sells").

### 7.5 Not in your searches
`fs == ","` (6.4). **Decision (default):** with no saved searches the badge never shows (every idea would carry it); the preview footnote says how to make one (8.5).

### 7.6 Filters (all local, session only, send nothing)
| Filter | Values | Default | Applies to |
|---|---|---|---|
| Min profit [ ]g | whole gold 0-9999 | `opt.defaultMinProfit` (1g), whole gold | Underpriced, groups, gaps |
| At most [ ]% of fair | 1-100 | `opt.defaultMaxPct` x 100 (60) | Underpriced, groups (greyed on Gaps and Sells fast, tooltip "Price gaps and Sells fast don't use this limit.") |
| Like | None; each saved search (its order in `db.searches`); "Items you've flipped" | None (never a search) | every view |
| Type | Any, Cloth, Leather, Mail, Plate, Shields, Jewelry & other, Weapons, Recipes, Other items (the pick list's words; the button shows "Jewelry" and "Other" for the two long ones, 8.3). Jewelry & other keeps armor subclass 0 and every armor subclass outside `C.TYPE_NAMES` (cosmetic, relics) | Any | every view |
| Slot | Any, then the slots `C.editorSlots` gives for the Type (`Core.lua:1096`; Type Any: every armor slot; a non-armor Type: disabled, tooltip "Only armor has slots.") | Any | every view |
| Quality | Uncommon+, Rare+, Epic | Uncommon+ (the scan keeps Uncommon and better, `Scan.lua:66`) | every view |
| Req. [ ]-[ ] | 1-60 each, empty = any | any | every view |
| Suffix | Any, No suffix, then every suffix name seen (`QF.suffixes()`, `Data.lua:147`) | Any | every view |

- **Like: a saved search** sets `F.like = ",i,"` (exactly the ideas that search finds, 6.4) and copies its At most (`maxPct` x 100, clamped 1-100; a search with no limit gives 100) and Min profit (`minProfit`, rounded down to whole gold). The other filters stay as they are and narrow further. Changing At most or Min profit afterwards keeps Like. **Decision (default):** Like is a "found by this search" filter, not a copy of the search's type, slot and level into the other boxes.
- **Decision (default):** Like back to None puts At most and Min profit back to the values they had before a saved search was picked (unless you changed them while Like was on: then they stay). When the searches change (a new `sig`, 5.4: a search saved, edited, deleted or reordered), a Like on a saved search resets to None the same way, because `",i,"` would point at another search.
- **Like: Items you've flipped** keeps ideas whose item + suffix name is that of one of your sold flips (`F.flipped`, 6.5). With no flips the entry reads "Items you've flipped (none yet)" and is disabled; the button shows "Flipped". (Ideas' REPEAT WINNER, 13.1.)
- Number boxes are checked on Enter or focus lost (the Options `numBox` rule, `UI.lua:2632-2655`): a bad value puts the last good one back.
- Every change refilters at once (`C.exploreFilter` + groups + gaps; under 0.5 ms measured over the largest scan's 9,736 candidates) and keeps the selection when that idea or group is still listed, else selects the first. An opened group (8.3) that a change empties closes: the view goes back to All groups.
- **Decision (default):** filters live for the session; a /reload restores the defaults (no new saved data).

---

## 8. The Explore page (panel coordinates, Size 100%, y down from the panel top)

The page is `pages.explore`, `SetAllPoints` like Sell (not re-hosted). Content runs y 68-610; the bottom tabs read Snipe · Explore · Market · Sell · Ledger in this phase (phase 4 renames Market). Fonts: 12 px `FONTS[12]`, 14 px `FONTS[14]`, 16 px `FONTS[16]`, 20 px `FONTS[20]`; never below 12 px. Money: `QF.money` modes "table", "price", "exact", "signed" (`Data.lua:66-71`); profit text through `ui.signed` (green `+` / red `-`). Every view's frames exist from the build and are shown or hidden by the view switch. The page's parts by name, for the layout preview and the tests (as Snipe's, `UI.lua:1774-1776`): `pg.explainer`, `pg.minProfit`, `pg.views`, `pg.atMost`, `pg.filters` (`.like`, `.type`, `.slot`, `.quality`, `.reqLo`, `.reqHi`, `.sfx`), `pg.groupBar`, `pg.pick`, `pg.groups`, `pg.preview`, `pg.under`, `pg.detail`, `pg.gaps`, `pg.gapDetail`, `pg.sells`, `pg.sellsBar`, `pg.card`, `pg.footnote`.

### 8.1 Row 70-90: explainer and Min profit
- Left (x 12, at most 590 wide, 12 px `body`, one line, "..." past it):
  - done: "Ideas found in your last scan of 104,517 listings: items listed well under fair value." (the count is `snap.n`, with commas; about 85 characters, 561 px);
  - running: "Reading your last scan: 41% (1,560 of 3,800 items). Sends nothing." (`done` and `total` of 5.1);
  - no scan: "No scan yet: Explore lists the flips in your last full scan.";
  - stale (`Core.snapFresh` false, `Core.lua:264`): "Your last scan is from 4 days ago: Explore needs one from the last 3 days." N = `QF.today() - Core.day(snap.t)` (server days, `Data.lua:73`, `Core.lua:7`), so N is 3 or more whenever this shows, and "the last 3 days" means today and the 2 days before, the `snapFresh` rule. N = 3: "Your last scan is from 3 days ago: ...".
  - Tooltip (done): "From your last scan at 21:59: 104,517 listings in 22,392 item + suffix groups; 9,736 are at or under fair value with Some evidence or better. Left out: your own listings, pets, 41 listings whose suffix isn't known yet and 3 items with no item data. Sends nothing."
- Right (right edge x 748): "Min profit" (12 px `body`), a 40 x 24 number box (14 px; 4 digits inside `InputBoxTemplate`'s insets), the 10 px gold coin. Tooltip "The least profit an idea must make, after the AH cut and about one lost deposit. Sends nothing."

### 8.2 Row 94-124: view switch and At most
- `ui.seg` with 4 parts, 30 tall, widths 196 / 128 / 122 / 116 (x 12-574; "At most" starts at about x 599), each label 14 px plus a 12 px `sec` count after it, centred as Ledger's (`LedgerUI.lua:239-246`): "Where the flips are 8", "Underpriced 21", "Price gaps 3", "Sells fast 4" ("Sells fast -" with no sales; every count "-" while the pass runs). A count over 999 reads "999+", so the longest label, "Where the flips are 999+", is about 178 px in 196. Default Where the flips are; the chosen view is session memory.
  - Tooltips: "Groups of underpriced listings across your whole last scan. Sends nothing." · "Every underpriced listing, best profit first. Sends nothing." · "Cheap listings of one item and suffix with the next one well above them. Sends nothing." · "Groups that sell most each day, from sales seen between your scans and your own. Sends nothing."
- Right (right edge x 748): "At most" (12 px `body`), a 36 x 24 number box, "% of fair" (12 px `body`). Tooltip "Underpriced means at most this share of fair value. Like: a saved search sets its own limit. Sends nothing."

### 8.3 Row 128-156: the filter bar
Six controls left to right, 8 px apart; each label 12 px `body` then about 4 px then a 26-tall filter button (a `ui.chip`-style button, `UI.lua:226`, with 12 px text, the down arrow `ARROW` 8 px at its right, "..." past its width). Text room = button width - 20 (padding and arrow), at 6.6 px a character (`fits`, `UI.lua:1306-1311`):

| Control | Label x (width) | Button x, width | Text room | Longest value it must show |
|---|---|---|---|---|
| Like | 12 (26) | 42, 80 | 60 | "Flipped" (42); a saved search's name is cut with "...", its full name in the tooltip |
| Type | 130 (26) | 160, 70 | 50 | "Leather", "Shields", "Weapons", "Recipes", "Jewelry" (7 characters, 46); the pick list says "Jewelry & other" and "Other items", the button "Jewelry" and "Other" |
| Slot | 238 (26) | 268, 76 | 56 | "Shoulder", "Off-hand" (53) |
| Quality | no label | 352, 84 (text in the quality's colour) | 64 | "Uncommon+" (59) |
| Req. | 444 (26) | box 474, 26; "-" at 504; box 514, 26 (ends 540) | 2 digits | "60" |
| Suffix | 548 (40) | 592, 140 (ends 732) | 120 | "of Nature's Wrath" (17 characters, 112) |

- **Decision (default):** Quality has no word label (its value, "Uncommon+", says what it is; its tooltip says "Quality"). Without that the six don't fit 736 px with every value whole (section 20).
- A filter button opens the **pick list**: one shared `makeTable` (`UI.lua:526`) of 8 rows x 26, DIALOG strata, as Snipe's `morePop` (`UI.lua:1611-1630`), under the button, at least 200 wide; the wheel scrolls it; a click picks and closes it; another filter button, a view switch, a tab or hiding the page closes it. Tooltip of each button: "<what it filters>. Sends nothing."
- Every width above is checked by the layout lint (17); the build may move a control within the row to fit, never shrinking text below 12 px.
- **Opened group** (8.6): the row shows instead "< All groups" (12 px link, x 12), a 26-tall chip with the group title and "×" (clears it), and 12 px `sec` "Other filters: any suffix · Uncommon+ · min profit 1g" (the active filters in words).

### 8.4 Badges on idea rows
After the name, 6 px apart, in this order. On Underpriced rows (two lines) Snipe's rule applies: past x 344 they move to the meta line (`UI.lua:1092-1098`). On one-line rows and lines with no meta line (the preview rows, a group's title line) the overflow rule is: the name or title is cut with "..." so the badges that fit stay whole after it, the name keeping at least 160 px; badges that still don't fit are dropped in this order: N listed first, then Risky, then Not in your searches (each reason stays in the row tooltip).
- **Not in your searches** (`notin`: `10202a` / `2a5470` / `8fd0ff`, **new** `BADGES` entry): tooltip "None of your saved searches would find it. Closest: your Plate search, which wants <words>." The closest search is the one whose failing step (6.4) comes latest (type < quality < level < name < ilvl < suffix), the first in `db.searches` on a tie. Words per step: type "other types or slots"; quality "Rare or better" (its qualities, `C.searchSummary`'s words, `Core.lua:1189`); level "required level 45-60"; name 'a name with "templar"'; ilvl "item level 50-60"; suffix "of the Champion, of the Defender, of the Knight or of the Physician" (more than 4: "one of its 6 suffixes").
- **Risky** (`Core.isTrap(QF.ledger().byName[name].item, f.st)`, the Snipe rule, `UI.lua:1075-1076`): tooltip "Risky: <reason>".
- **N listed** (`crowd`, Snipe's badge and colour, its own tooltip) when `e.n >= 2`: tooltip "3 listed by other sellers at your last scan, from 1g 95s. Many copies at once can mean more supply than buyers, so it may be slow to resell. A warning only: the idea keeps its place."

### 8.5 Where the flips are (default view)
**Groups table, y 160-451** (`makeTable`, header 24, 6 rows of 44, + 3 = 291 px as `makeTable` sizes it, `UI.lua:526`; two-line rows, icon 30, hover highlight, wheel scroll, a 10 px scroll track as Snipe's):
- Header (12 px gold): "Where the flips are: type · slot · quality · required level" | "Underpriced" | "Total profit".
- Columns: icon 40 (the best idea's item icon) · title (rest, about 450) · Underpriced 96 · Total profit 112 · ">" 28 (14 px gold, decorative).
- Line 1: the title (14 px bold `body`), then "Not in your searches" when every idea is, or "2 not in your searches" when some are (8.4 badge), by the overflow rule of 8.4: the title is cut with "..." before the badge (e.g. "Two-handed swords · Uncommon · ilvl 55-59" about 316 px plus the 157 px badge: the title is cut to about 287 px).
- Line 2 (12 px `sec`): "Best: Nightscape Tunic of the Monkey at 23% of fair, +6g 06s".
- Underpriced: the count (16 px bold white) over "underpriced" (12 px `sec`). Total profit: the signed total (14 px bold, green) over "about, in total" (12 px `sec`).
- Selected: Snipe's selection fill (`5a8cff` at 0.22 with the `96beff` edge, `UI.lua:1004-1005`). Click selects (the preview follows); it sends nothing.
- Row tooltip: "Leather chests · Uncommon · req. 35-39: 5 underpriced, about +21g 32s in total. Click to preview; Open all lists them. Sends nothing."

**Preview, y 454-606** (inset 736 x 152; title row +5..+33, rows +37..+121, footnote +128..+144):
- Title row at +5 (28 tall): "Leather chests · Uncommon · req. 35-39 · top 3 of 5" (14 px gold, "..." past its room); at the right "Open all 5 >" (12 px link) then **Snipe it** (secondary, 96 x 28, acts on the selected preview row).
- Rows at +37, 3 x 28 (`makeTable` with no header): icon 20 · name (14 px bold, quality colour, about 440 px with its badges, the 8.4 overflow rule: a name with all three badges, about 500 px, keeps the name cut with "..." and drops N listed first) · price 96 ("price" mode) · the % chip (`ui.vchip`, 64 x 22) in 76 · profit 92 (signed, green). The first row is selected when the group changes; click selects (sends nothing). Row tooltip: "Nightscape Tunic of the Monkey · 1g 95s at your last scan · 23% of fair value. Select it, then Snipe it checks it live (1 search)."
- Footnote at +128 (12 px `sec`): "Underpriced = at most 60% of fair, 1g+ profit, Some+ evidence · may have sold: Snipe it checks live." ("any profit" at Min profit 0). With no saved searches it ends instead " · no saved searches yet: Save as search makes one."

### 8.6 Underpriced (and an opened group)
**Table, y 160-417**: Snipe's table exactly (`UI.lua:1668-1693`): header 26 "Item | Price | Fair value | % of fair | Profit" (12 px gold, Snipe's tooltips), 6 rows of 38, columns Price 106 · Fair value 104 · % of fair 70 · Profit 88 (gap 0, pad 16), the 10 px track. Row geometry as Snipe's `makeRow` (`UI.lua:997-1054`) without the star, tint and gold bar (no ideas are stars):
- name (14 px bold, quality colour, at most 296 px) and the badges (8.4);
- meta (12 px `sec`): "Chest · Req. 36 · leather chests" (slot from `C_Item.GetItemInventorySlotInfo`, as `Sniper.lua:172`; "ilvl 55" when the required level is unknown; the group's noun in lower case);
- Price `p` ("price"), Fair value `v` (`body`) with the pips (`ui.pips`), the chip (`ui.vchip`), Profit (signed).
- Row tooltip (QuickFlips' own, not the item tooltip: a snapshot listing has no link, so the item tooltip would price the plain item): title = the name in its quality colour; lines "1g 95s at your last scan, 35 min ago", "Fair value 8g 65s · Some evidence", the short sources (`QF.fairSources(f)`, from the row's live fair value, below), "3 listed by other sellers" when n >= 2, the Not in your searches reason. Then "Click to see it below. Sends nothing."
- Click selects; the first row is selected when the list changes and the selection is gone.
- **The row's live fair value (one rule for the hover, the detail strip and Snipe it).** **Decision (default):** a fresh `c = QF.ctx()` and one `f = QF.fair(tostring(e.id), e.id, c, e.p, fx)` with `fx.sfx = e.sfx`, at the selection (and at a hover of an unselected row), at price `e.p`. If `f.v` or `f.ev` differs from the entry's (a later `c.now` moves the recency weights, `C.SFX` half-life 2 days, `Core.lua:570`; a `db.live` write the dirty units haven't reached yet), the entry takes the new `v`, `ev` and `gain` and that row's cells repaint at once (the order changes only at the next refilter). The detail strip shows that same `f`; Snipe it sends `d.f` = that same `f` (9.2), so Snipe's strip shows the amount Explore showed.
- Base names: `names[id]` from the client cache only. Uncached: "Item 12345 of the Monkey" (as Snipe's judge, `Sniper.lua:170`), refilled when `GET_ITEM_INFO_RECEIVED` fires (an event Snipe and Sell already listen to, `Sniper.lua:495`, `SellUI.lua:1962`). The job never calls `C_Item.RequestLoadItemDataByID`.

**Detail strip, y 422-566** (inset 736 x 144; for the selected row the `f` above and `v = QF.verdict(e.p, f, rule, c, fx.vendor)` with the Explore rule):
- Left (x 6, 440 wide): `ui.ruler(..., 440)` at +0 ("Where 1g 95s sits", zones, fair tick, typical bracket, marker; `UI.lua:336-417`); at +80 the verdict (12 px white, word wrap, at most 2 lines, 440 wide): "23% of fair value, about +6g 06s profit after the 5% cut and a 20s deposit." then " None of your saved searches would find it." / " Your Plate search finds it too." (the first finding search) / nothing with no saved searches. With no lost deposit the deposit words drop.
- Right (x 458, 270 wide): at +4 "Fair value 8g 65s" (14 px bold `body`) + pips + "Some evidence" (12 px `sec`); at +24 the sources (12 px `sec`, at most 3 lines): `QF.fairSources(f, true)` when it fits 3 lines, else the short one (Snipe's rule, `UI.lua:1314-1317`).
- At +86: **Snipe it** (primary, 130 x 44, x 458) and **Save as search** (secondary, 132 x 30, x 598, at +93).
- **Footnote, y 572-588** (12 px `sec`): "Ideas come from your last scan, 35 min ago, so some may have sold. Snipe it checks the live price with 1 search and gets Buy ready."

### 8.7 Price gaps
- **Table, y 160-303**: header 26 "Item | Buy all for | Relist at | Listings | Profit" (widths: Buy all for 98, Relist at 104, Listings 70, Profit 96), 3 rows of 38, wheel scroll. Row: name "<base> <suffix>"; meta "Chest · Req. 36 · 2 at 1g 95s-2g 40s, next 7g 90s" (the tunic of 6.7; one listing: "1 at 2g 75s, next 5g 60s"); Buy all for (price), Relist at (`body`), Listings "×2" (14 px bold white, centred), Profit (signed). Sorted by profit; click selects.
- **Detail, y 308-548** (inset 736 x 240; x padding 12; each part's y offset from the inset's top):

| Part | y offset (height) | What |
|---|---|---|
| Name | +10 (18) | the name (14 px gold) |
| Story | +34 (32: at most 2 lines of 16, 712 wide, word wrap) | (12 px `body`) "2 of this item of the Monkey sit at 1g 95s and 2g 40s; the next one is 7g 90s, under fair value 8g 65s." ("1 of this item ... sits at"; "just over fair value" when next > fair; "without a suffix" for none) |
| Ladder | +72 (80: 4 lines of 20) | a tag (badge look, 18 tall) + money (14 px) + 12 px `sec` note: "Buy 1" 1g 95s "23% of fair value" · "Buy 2" 2g 40s "28% of fair value" · "Next listing" 7g 90s "91% of fair value: the price the gap closes at" · "Relist at" 7g 89s "1s under the next listing" (k 3: Buy 1-3, so 5 lines would not fit; the Buy lines then merge into one: "Buy 3" "1g 95s, 2g 40s, 2g 60s") |
| Sum | +158 (16) | (12 px `sec`) "Buy 2 for 4g 35s, relist each at 7g 89s: about +10g 24s after the 5% cut and one lost deposit each." |
| Snipe it | +184 (44), x 12 | **Snipe it** (primary, 130 x 44); beside it at x 154, centred on the button, 12 px `sec` "Snipe it gets Buy ready for the cheapest; press it again after each buy." |
| | 228-240 | bottom padding 12 |
- Footnote y 554-570 (12 px `sec`): "A gap: the cheapest 1-3 listings of one item and suffix at most 60% of the next one, which is within 110% of fair value."

### 8.8 Sells fast
- **Table, y 160-451** (291 px as 8.5): header 24 "Sells fast: type · slot · quality · required level" | "Typical sale" | "Cheapest at last scan"; 6 rows of 44; widths Typical sale 104, Cheapest 120. Line 1 the title (14 px bold `body`, cut with "..."); line 2 (12 px `sec`) "about 2 a day (6 sales seen in 3 days)" (6.8); money cells. Click selects.
- **Bar, y 454-548** (inset): the selected group's title (14 px gold) at +8; at +40 **Search in Snipe** (secondary, 150 x 30) and **Save as search** (quiet, 130 x 28); at +78 (12 px `sec`): "Sales are listings that disappeared between two of your scans, plus your own sales, over the last 14 days."
- **Empty** (no sales after the filters, or none at all): the card of 8.9 in y 160-548 with the mockup's words: title "Sells fast needs sales data" (16 px gold), "QuickFlips sees a sale when a listing disappears between two scans a few hours apart. Scan again later this session." (12 px `body`), "Once sales are seen, this lists the groups that sell most each day (type · slot · quality · 5-level band), with their typical sale price and their cheapest listing now, plus Search in Snipe and Save as search." (12 px `sec`). With sales but none after the filters: "No sales seen with these filters." only.

### 8.9 States and empty states
A **card** (inset, 3 px amber bar at its left, padding 20/24; title 16 px gold, body 12 px `body`, optional primary) replaces the view area (y 160-606) in these states; rows 94-156 are hidden in the first two.

| State | Title / body | Button |
|---|---|---|
| No scan (fresh install, or every snapshot removed) | "Explore needs a scan" / "QuickFlips finds flips in a full scan of the Auction House, and you haven't scanned yet. Scan now: about a minute, and it can run once every 15 minutes." | **Scan now** (primary 200 x 44): 1 `ReplicateItems` via `QF.startScan()` (`Scan.lua:350`); label "Next scan in 11:42" in cooldown, "Scanning..." while one runs, disabled with "Open the Auction House" away from it (the header's words, `UI.lua:1426-1431`) |
| Snapshot older than 3 days (`Core.snapFresh` false) | "Your last scan is too old" / "Your last scan is from 4 days ago. Gear prices need a scan from today or the 2 days before, so Explore waits for a new one. Scan now: about a minute." (N as 8.1; N = 3: "from 3 days ago") | Scan now, as above |
| Pass running (a whole pass; a dirty-only re-run keeps the old rows, 5.4) | "Reading your last scan" / "41% (1,560 of 3,800 items). It sends nothing; ideas show when it ends." | none |
| Nothing after the filters (groups or Underpriced) | "No underpriced listings match these filters" / "Try At most 70% of fair, or Min profit 0g." (the suggestions that apply: At most + 10 when under 90; Min profit 0g when over 0; "Like: None" when a Like is on) | none |
| No price gaps | "No price gaps with these filters" / "A gap needs 2 or more listings of one item and suffix, the cheapest at most 60% of the next." | none |
| No saved searches | not a card: no "Not in your searches" badges; the footnote of 8.5 | - |
| AH closed (floating panel) | not a card: everything reads and filters; Snipe it, Save as search, Search in Snipe and Scan now are disabled with the tooltip "Open the Auction House" | - |

A scan older than 3 hours but fresh shows only the header's amber line (`UI.lua:1440-1441`); the footnotes say "5 h ago". An item never scanned never appears in Explore (ideas come only from the snapshot); Price check (phase 4) is where it is looked up.

---

## 9. Snipe it (ledger 238)

### 9.1 The request
It is the request Snipe sends for a row: `QF.openDeal(d)` (`Sniper.lua:432-443`), which sends exactly `C_AuctionHouse.SendSearchQuery(d.row.itemKey, { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } }, true)` (`Sniper.lua:439`), refuses while the AH is closed or the throttle isn't ready, sets `st.itemKey`, `st.opened = d`, status "opening" and fires `QF.onTarget`. Market's Ctrl-click already opens Snipe this way (`MarketUI.lua:147-157`).
- The key: `C_AuctionHouse.MakeItemKey(e.id)`, the generic ItemKey of the base item (every suffix), the same key Sell's Check this item now sends (`SellUI.lua:1737`). **Decision (default):** the generic key, as design §5 says, not a keymap's specific key; open check 6 (a generic search returns every suffix) is not run yet, so the answer is filtered to the idea's suffix and degrades as 9.3 says.
- The click (Explore's own handler, before `QF.openDeal`): AH closed: the button is disabled. Throttle not ready: nothing is sent, the tab stays, the current view's footnote line (8.5 preview footnote, 8.6 footnote, 8.7 footnote, 8.8 bar's note) reads "Busy: press again" until the next click or view switch. A commodity (`C_AuctionHouse.GetItemKeyInfo(k)`, a read `onItem` already makes, `Sniper.lua:464`, returns `isCommodity`, which Snipe's judge reads, `Sniper.lua:136-137`): nothing is sent, the footnote line reads "A commodity: buy it in Blizzard's Buy tab." (a commodity answers with `COMMODITY_SEARCH_RESULTS_UPDATED`, so Snipe would wait on "Checking..." for good). Info not cached yet (nil): sent as usual (risk, 21). Else build `d` (9.2), call `QF.openDeal(d)` (the one request), then `QF.ui.showTab("snipe")`.

### 9.2 The entry Snipe receives
`d = { row = { itemKey = k, key = Core.itemKeyString(k), min = e.p, qty = e.n }, id = e.id, key = tostring(e.id), onlySfx = e.sfx or "0", sfx = e.sfx, from = "explore", at = GetTime(), name = <base> .. " " .. <suffix>, quality = e.q, search = s, f = f, v = v, st = f.st, slot, req, ilvl, vendor }` with `s = { name = "Explore", maxPct = F.maxPct, minProfit = F.minProfit, minEv = "Some", vendor = false, sim = c.simX, suffixes = {}, qualities = {}, classes = {}, text = "", ilvlMin = 0, ilvlMax = 0 }`, `f` = the selected row's live fair value (8.6: fresh `c`, price `e.p`, `fx.sfx = e.sfx`; the preview's selected row the same), `v = QF.verdict(e.p, f, QF.ruleOf(s), c, fx.vendor)`. These are the fields Snipe's detail strip, verdict and `onItem` read (`UI.lua:1347-1370`, `:1319-1345`, `Sniper.lua:445-490`).
- **From the gap detail** (8.7, gap `{ k, ... }` with `ps` of 6.7): `d.row.min = ps[k]` (the dearest listing the gap buys) and `s.maxPct = ps[k] / e.v`, so `onItem` (`Sniper.lua:468-472`) arms each of the k listings in turn and nothing dearer. Example: `ps` 55,000 / 56,000 / 94,000, v 86,500: a gap at k 2; after the 55,000 buy, the next press finds 56,000 <= `row.min` 56,000 and arms it, though it is 65% of fair (over At most 60%: with `row.min = e.p` it would read "Sold out: next one isn't a deal"). A new listing at 70,000 does not arm (over `row.min` and over `s.maxPct`).

### 9.3 Sniper.lua `onItem`: the idea's suffix only (changed)
- In the results loop (`Sniper.lua:453-459`), when `o.onlySfx` is set, a result counts only when its link's part carries the idea's suffix name (by name only, the unit of 5.2: one name can carry several parts, `db.sfxBonus`, `Data.lua:36`): `local pt = partOf(x.itemLink); local same = (pt == "0" and "0" or QF.sfxName(pt)) == o.onlySfx`, with **new** local `partOf(link)` = `(Core.keyFromLink(link) or ""):match("^%d+:(.+)$") or "0"` (Sell reads item-search parts the same way, `SellUI.lua:1815`). A part with no learned name never matches. Results of other suffixes are counted in `other`. `o.seen.n` and `under` count only the same suffix name (the saturation badge stays honest).
- With no same-suffix result and `other > 0`: `st.status = "othersfx"`, **new** `STATUS.othersfx = "Only other suffixes listed now"` (fits the 248 px status line), and the status line's tooltip: "Its item search came back with 6 listings, none of them of the Monkey: it sold, or the Auction House answered for other suffixes only. Sends nothing." With no result at all: today's "nolisting" ("Sold out: someone bought it").
- Arming is today's rule on the cheapest same-suffix result (`Sniper.lua:466-487`): at or under `o.row.min`, or still a deal by the entry's rule (`o.search`; the gap variant of 9.2). Buy's OnClick is untouched.
- Rows without `o.onlySfx` (every Snipe row, Market's Ctrl-click) behave exactly as today.
- The answer also reaches Sell's handler, which records every suffix's listings into `db.live` (`SellUI.lua:1822-1829`): Explore re-judges that item's group (5.4).

### 9.4 Where the idea lands in Snipe
- `QF.snipe.opened = d`: the detail strip shows it (ruler, fair value, sources, verdict, `UI.lua:1347-1370`); the footer shows "Checking..." then "Buy · 1g 95s" with the name line, as for a row (`UI.lua:1504-1508`).
- **Decision (default):** the idea is not added to Snipe's table: the table keeps the current search's rows and counts. Instead the state card (`stateNote`, `UI.lua:1206`) shows first, while `st.opened == d`, `d.from == "explore"` and no Snipe search has been sent since (`(st.sentAt or 0) < d.at`; `send` and Next's "more" set `st.sentAt`, `Sniper.lua:363`, `:392`):
  "From Explore: Nightscape Tunic of the Monkey, 1g 95s at your last scan. Its item search checks the live price: Buy is ready only for a listing of the Monkey at a deal price." with no amber bar and one **new** quiet button "< Explore" (110 x 28; `CARD_ORDER` gains `"explore"`, `UI.lua:1266`; `card.buttons.explore`, `UI.lua:1706`) that calls `QF.ui.showTab("explore")` and sends nothing (tooltip "Back to Explore. Sends nothing.").
- A row click, a chip, F or Next in Snipe end it as for any opened row.
- Spending caps apply to the armed Buy as to any target (13.3).

---

## 10. Save as search (sends nothing)

- From the Underpriced detail strip (the selected idea) and the Sells fast bar (the selected group). Disabled away from the AH (the editor lives on the Snipe tab, which is disabled then, `UI.lua:1473`), tooltip "Open the Auction House: the editor lives on the Snipe tab."; else tooltip "Opens the search editor with this idea's type, slot, quality, levels and suffix filled in. Nothing is saved until you press Save. Sends nothing."
- **UI.lua**: `addSearch` (`UI.lua:2736-2746`, which saved the search at once) is replaced by **new** `newSearch(t)`: `showTab("snipe")`, `refresh()`, `openEditor(nil, t)`. `QF.ui.blank` (**new** export of the local `blank()`, `UI.lua:1795-1800`) returns a new search with every field the judge and `send` read (`text`, `minLevel`, `maxLevel`, `ilvlMin`, `ilvlMax`, `suffixes`, `qualities`, `classes`, ...), for Search in Snipe (11). `openEditor` (`UI.lua:2045`) gains the prefill: for a new search (`s` nil) every field of `with` is copied onto `blank()` (`UI.lua:1795-1800`) before the inputs are filled; the status line (`UI.lua:2086`) reads "Evidence at least is Thin now: Save to keep it." only for an existing search with `with.minEv` (today's thin link), and "From Explore: check it, then Save. Nothing is kept until you do." for a prefilled new one. Cancel keeps nothing; Save adds the search last (`saveEditor`, `UI.lua:2095`), which rejects a duplicate name as today.
- The prefill `t` from an idea `e` (from a Sells fast group: its type, slot, quality and band, and the Suffix filter's suffix if one is set):
  - `classes`: armor `{ 4, { class = 4, sub = e.sub }, { class = 4, inv = <slot, Robe as Chest> } }` (Shields: `{ 4, { class = 4, sub = 6 } }`; an armor subclass outside `C.TYPE_NAMES` or a slot outside `C.SLOT_NAMES` is left out, so the search is the wider plain armor); weapons `{ { class = 2, sub = e.sub } }`; else `{ e.class }` (Sell's Check nearby now builds the same classes, `SellUI.lua:1712-1713`);
  - what the editor shows (`C.searchParts`, `Core.lua:1109-1123`): armor as its Armor, type and slot chips; Recipes `{ 9 }` and Other items `{ 15 }` as their chips (`C.CLASS_NAMES`, `Core.lua:1092`). A weapon's `{ class = 2, sub }` is no chip: it lands in `p.extra` and the summary reads "1 more filter" (`Core.lua:1170`). **Decision (default):** keep the weapon type as that extra filter (the search stays as narrow as the idea, and Snipe sends it as `classID 2, subClassID sub`, `Sniper.lua:65-66`); the owner can Cancel, but can't untick it in the editor. For weapons the status line reads "From Explore: limited to two-handed swords (1 more filter). Check it, then Save. Nothing is kept until you do." (the subclass name of 7.2, lower case).
  - `qualities = { e.q }`; `minLevel, maxLevel` = the band for "req" (else 0, 0 and `ilvlMin, ilvlMax` = the band for "ilvl");
  - `suffixes = { e.sfx }` when it has one, else `{}`; `maxPct = F.maxPct`, `minProfit = F.minProfit`, `minEv = "Some"`, `sim = opt.sim`;
  - `name` = the group's words without the quality, ASCII: "Leather chests 35-39 of the Monkey" (a group: "Leather chests 35-39").

---

## 11. Search in Snipe (Sells fast; 1 browse)

The selected group as a temporary search, not saved: `s = QF.ui.blank()` (10), then every field of the prefill of 10 copied onto it, then `name = "Sells fast: " .. title`, `rotate = false`, `sound = false`, and the default deal rule put back over the prefill's (`maxPct = opt.defaultMaxPct`, `minProfit = opt.defaultMinProfit`, the values `blank()` gives, `UI.lua:1798`). So every field `judge` (`Sniper.lua:123-154`) and `send` (`Sniper.lua:356-363`) read exists. The click: AH closed: disabled ("Open the Auction House"); throttle not ready: "Busy: press again", nothing sent, the tab stays; else `QF.runSearch(s)` (`Sniper.lua:372-384`: one `SendBrowseQuery`, `QF.searchQuery`'s filters) and `QF.ui.showTab("snipe")`. Snipe shows its results like any search (the summary reads the temporary search; F pages it while Snipe owns its browse, `Core.nextAction`, `Core.lua:844-853`). Tooltip: "Runs a Snipe search for Plate legs · Uncommon · req. 50-54 (not saved). Sends 1 search."

---

## 12. Every click and what it sends (phase 5)

| Where | Control | Sends |
|---|---|---|
| Explore | View switch, filter buttons and their pick lists, number boxes (typing, Enter), Like, group row, preview row, table row, gap row, Sells fast row, Open all, < All groups, the group chip's ×, Save as search | nothing |
| Explore | **Snipe it** (preview, detail strip, gap detail) | 1 `SendSearchQuery` (generic ItemKey, Buyout sort) via `QF.openDeal` |
| Explore | **Search in Snipe** | 1 `SendBrowseQuery` via `QF.runSearch` |
| Explore | **Scan now** (no-scan and stale cards) | 1 `ReplicateItems` via `QF.startScan` (refused within 900 s) |
| Explore | showing the tab, the job, events, timers | nothing |
| Snipe | the Explore card's "< Explore" | nothing |
| Ledger | hovering the "In unsold stock" card (its Spent today line, 13.3) | nothing |

Events Explore listens to only read: `QF.onScanDone`, `QF.onLog`, **new** `QF.onLive`, `QF.onAH` (button states). The rest of the click table is unchanged (`docs/V2_SELL_FOCUS_SPEC.md` 13).

---

## 13. Ideas retired: where each signal went, the login summary, the caps

### 13.1 Every card (Ideas.lua)
| Card | Its signal | Now |
|---|---|---|
| REPEAT WINNER (`Ideas.lua:71-91`) | 3+ profitable flips, 2 in 3 won, no saved search finds it: "Create saved search" | Explore's **Like: Items you've flipped** (7.6) plus **Save as search** (10); the win-rate threshold is dropped (Explore's ideas already need a deal price). |
| UNDERCUT (`Ideas.lua:94-107`) | an owned auction someone listed below | Sell > Your auctions: the Undercut chip and the relist sentence (`SellUI.lua:33`, `:908-916`, `:1087-1092`). Already built. |
| STALE LOT (`Ideas.lua:111-128`) | a lot held over 7 days or posted 3+ times | Ledger > Unsold's Stale badge (`LedgerUI.lua:344-345`) and the Ledger card's "N stale" (`LedgerUI.lua:226-230`); the login summary's line (13.2). Not in Sell: a recorded deviation from design 4.3 ("Stale lot goes to Ledger > Unsold and the Sell rows"), section 20. |
| FLOODED (`Ideas.lua:131-141`) | an item you hold or sold listed over 2x usual (`db.flooded`) | Snipe's "N listed: may be saturated" badge (`UI.lua:1018-1040`, `Core.crowd` `Core.lua:794`), Explore's "N listed" badge (8.4), Price check's Crowding line (phase 4, ledger 234). |
| TREND (`Ideas.lua:144-153`) | up 10%+ this week, 3 or fewer listed | Price check's "how much it moves" (phase 4, ledger 234). Not in Explore. |
| TRAP (`Ideas.lua:156-173`) | `Core.isTrap` | The Risky badge: Snipe rows (`UI.lua:1076`), the tooltip (`Data.lua:957-958`), Explore rows (8.4, new). |
| FOCUS (`Ideas.lua:177-201`) | the slots that earn most per day held | **Not moved** (recorded): Ledger > Totals by item answers which items earn; a per-slot profit per day held is dropped. |
| GOBLIN AH (`Ideas.lua:207-222`) | the other house nets 10%+ more | **Dropped** (recorded): design §4.3, no goblin data exists in practice. |
| The cap bars (`IdeasUI.lua:17`, `:82-93`) | Spent today of the daily cap; gold tied up of its cap | 13.3. |
| The dismissals (`Ideas.lua:254`, `db.dismissed`) | hide a card for 7 days | Gone with the cards; `db.dismissed` set to nil at load. |

### 13.2 The login summary (Mail.lua)
`summary()` (`Mail.lua:210-228`) keeps its first-run line (`Mail.lua:212-215`) and its "Since yesterday" line. The Ideas line (`Mail.lua:223-227`, `QF.ideas()`) becomes:
`local stale = led.hold.stale` (`Ledger.lua:97-101`); when over 0: "2 stale lots in Ledger > Unsold: held over a week or posted 3 times." (singular "1 stale lot"). The comment at `Mail.lua:209` ends "and the stale lots". **Decision (default):** no Explore count at login (it needs the whole-scan pass, which only runs when Explore opens). The Options check "Login summary in chat" (`UI.lua:2693-2694`) and `/qf opt loginSummary` are unchanged.

### 13.3 The spending caps
- The caps live in `db.opt.dailyCap`, `itemCap`, `tiedCap` (`Data.lua:19`), set in Options (`UI.lua:2700-2711`) and `/qf opt` (`Data.lua:12`).
- Unchanged and still working: Buy's guard (`overCap`, `UI.lua:1403-1409`, read by `tick`, `UI.lua:1489-1510`) for every armed target, Explore's included; the unsold-stock warning on Snipe's status line (`UI.lua:1492-1497`); the Ledger card's "of 300g cap" (`LedgerUI.lua:226-230`).
- As design 4.3 and 4.8 say ("Spending caps move to the Ledger card and the Buy guard"; "The Ideas cap bars (moved to the Ledger card)"): the tied-up cap is already on the Ledger card ("· of 300g cap", `LedgerUI.lua:230`); the daily cap's "Spent today" bar moves to the same card, as the last line of the "In unsold stock" card's tooltip (`LedgerUI.lua:378-379`), shown when `dailyCap > 0`: "Spent today: 45g 20s of your 300g daily cap." (`QF.spentToday()`, `Data.lua:167`; `dailyCap` 0: no line). The card's 158 px caption already holds "34 items · 6 stale · of 500g cap" and the 10 px between the cards (y 108-172) and the views (y 182) can't hold a 12 px line, so the words go in the tooltip; the guard on Buy is where the cap acts. `card()` (`LedgerUI.lua:292-307`) takes `tipText` as a string or a function (`type(tipText) == "function" and tipText() or tipText`). No Options change.

### 13.4 Deleted with Ideas
`Ideas.lua`, `IdeasUI.lua`, `QF.ideas` and `slots` (`Data.lua:839-882`), `tests/ideas_test.lua`, `C.maxBuy`, `C.netSale` and their tests, `S.onOwned` / `S.statusOf` exports (3.2), `addSearch` (replaced), the Ideas layout-preview states and fixture (`tests/layout_preview.lua`, the `IDEAS` block and states `ideas`, `ideas_scrolled`, `ideas_caps`, `first_ideas`), and every remaining Ideas mention in comments and docs listed in 3.2 (`UI.lua:740`, `:2931`, `SellUI.lua:60`, `:918`, `:1984`, `Core.lua:428`, `Data.lua:19`, `CORE_SPEC.md:3`, `:94`, `:170-199`, `:202`, `:216`, `GLUE_SPEC.md:239-244`, `:264`, `:270`). Checked at the end by `grep -n -E "Ideas\.lua|IdeasUI|QF\.ideas|ideas_test|buildIdeas|\"ideas\"|Ideas tab|Ideas card|from Ideas|and Ideas"` over `QuickFlips/`, `tests/`, `docs/CORE_SPEC.md`, `docs/GLUE_SPEC.md` and `README.txt`: no hit (Explore's own word "ideas", as in "Ideas found in your last scan", stays).

### 13.5 README.txt
Line 11 "- Market and Ideas: price history and suggestions from your own data." becomes "- Explore: the flips in your whole last scan, including ones your saved searches miss." (phase 4 adds its Price check line; the merge keeps both, section 19). "First steps" gains after step 4: "Explore: open it after a scan to see underpriced listings across the whole Auction House; Snipe it checks one live."

---

## 14. Saved data and session memory
- **No new saved data.** Removed: `db.dismissed` (nil at load). Explore's state (`QF.explore`) and its filters are session memory.
- The merge (19) may also drop `db.scanDeals` and `db.flooded`.

---

## 15. Forever names used (all already used by the addon)
`C_AuctionHouse.MakeItemKey` (`SellUI.lua:1737`), `SendSearchQuery` (`Sniper.lua:439`), `SendBrowseQuery` (`Sniper.lua:362`), `IsThrottledMessageSystemReady` (`Sniper.lua:376`), `GetNumItemSearchResults` / `GetItemSearchResultInfo` (`Sniper.lua:453-454`), `C_Item.GetItemInfo`, `GetItemIconByID` (`UI.lua:1058`), `GetItemSubClassInfo` (`Data.lua:654`), `GetItemInventorySlotInfo` (`Sniper.lua:172`), `debugprofilestop` (`Data.lua:261`), templates `InsetFrameTemplate` (`UI.lua:485`), `UIPanelButtonTemplate`, `InputBoxTemplate` (`UI.lua:2159`), atlas `auctionhouse-ui-sortarrow` (`UI.lua:41`), `coin-gold` (`Data.lua:65`). Nothing new.

---

## 16. Tests and acceptance

### 16.1 core_test.lua (pure, `tests/run.lua`)
| Test | Asserts |
|---|---|
| `fairSfx_memo_identical` | On the `sell_case` and `plate_scan` fixtures, every key: `C.fairSfx(o)` and `C.fairSfx(o, nil, M)` give equal `v`, `ev`, `layer`, `s0`-`s2`, `lo`, `hi`, `p25`, `p75`, `mid`; a second call with the same `M` after one similar item's table is replaced by a new one still equals the plain result. |
| `fairSfx_memo_judged_not_cached` | With `M`, `M.kv` never holds `o.items[1]`. |
| `exploreBand_examples` | The five cases of 6.2. |
| `exploreGroupKey_examples` | The four keys of 6.3. |
| `searchFinds_plate` | The six cases of 6.4, each with its step; the closest-search words of 8.4. |
| `exploreFilter_matches_verdict` | Over a grid of prices (5% to 100% of fair), fairs, evidence Some/Solid, `maxPct` 0.4/0.6/0.7, `minProfit` 0/1g/5g: `C.exploreFilter` keeps an entry exactly when `C.verdict(...).star == "full"` with `vendor = false`. |
| `exploreFilter_order_and_filters` | Profit order, ties by key; each filter of 6.5 alone (quality, type, slot with a robe, unknown level out with Req. set, suffix "0" and a name, Like string, flipped). |
| `exploreGroups_board` | The Leather chests example: n 5, total 213,275, best of the Monkey 60,675; two groups sorted by total; `notIn` counts. |
| `priceGap_examples` | The four cases of 6.7 (k 2 at 102,410; k 1 at 23,605; nil over 110%; nil under minProfit). |
| `sellsFast_rate` | The cases of 6.8 (6 in 3 days -> 2 a day; 7 in 3 days -> "about 2 a day"; "1 sale", "1 day"; 4 in 9 days has no "a day"), the 14-day clamp, and own sales: one own flip 12 days old beside scan-seen sales from today-2 leaves `days` 3. |
| removed | `maxBuy` and `netSale` tests deleted with the functions. |

### 16.2 glue_explore_test.lua (**new**; the mock world of `glue_sell_test.lua` / `glue_sniper_ui_test.lua`: every mock API call recorded)
| Test | Asserts |
|---|---|
| `explore_sends_nothing` | Showing the tab, running the job to the end, every view, every filter and pick, Like, group / preview / row / gap / Sells fast selection, hovers, Open all, < All groups, Save as search and Cancel: zero calls of the request and action list `SendBrowseQuery`, `SendSearchQuery`, `RequestMoreBrowseResults`, `ReplicateItems`, `QueryOwnedAuctions` (the calls `glue_integration_test.lua`'s mock records as requests, `tests/glue_integration_test.lua:230-264`) and `PlaceBid`, `PostItem`, `ConfirmPostItem`, `CancelAuction` (its actions, `:258-263`); read-only calls such as `SupportsCopperValues` (`Data.lua:540`, `:201`) and `GetItemKeyInfo` are allowed. |
| `explore_job_slices` | With a 2,000-key snapshot and a mocked `debugprofilestop` advancing 0.06 ms per `QF.fair`: no frame runs past 5 ms plus one unit; while `QF.scanState().running` frames do no unit; while `QF.jobRunning()` (login job in its facts, upkeep or keys phase) frames do no unit and `QF.needFacts` is never reached from a unit with the facts phase pending. |
| `explore_progress_count` | `total` = the keys of `snap.i` (pets included); after half the items, the explainer reads "Reading your last scan: 50% (1,000 of 2,000 items). Sends nothing." |
| `explore_entries` | On a fixture with yours, others, a no-suffix key, an unnamed part, a pet and an item with no facts: entries only for others' names at or under fair with Some+; `p`..`p4`, `n`, `mine`, `gain = Core.profit(0, v, o)`; the skips counted. Plus one item with two parts A (19,500, 79,000) and B (30,000) of the same name "of the Monkey": exactly one entry, `key` "id|of the Monkey", `n` 3, `p2` 30,000 (from part B), `parts` {A, B}; `C.priceGap` on it finds k 2 (30,000 then 79,000), never "buy 1 at 19,500, relist at 78,900". |
| `explore_group_titles` | Every rule of 7.2: "Leather chests", "Rings", "Shields", "Shirts", "Tabards", "Other armor" (sub 0, a slot with no noun), "Cloth armor" (sub 1, no noun), a relic (sub 7) with the mocked client name "Librams" and with `GetItemSubClassInfo` returning nil -> "Other armor", "Two-handed swords" and nil -> "Weapons", "Recipes", "Other items"; each with " · Uncommon · req. 35-39"; no Lua error. |
| `explore_detail_equals_row` | With no event between: the selected row's Fair value cell, the detail strip's "Fair value", the hover's line and Snipe it's `d.f.v` are the same amount. With `QF.now` moved 6 h after the pass: selecting the row repaints its cells to the fresh `v` and the strip and `d.f.v` equal it. |
| `explore_fresh_c_on_ledger` | A pass whose `c.led` differs from `QF.ledger()` at a unit takes a fresh `c` (and memo) before that unit; with the same ledger it keeps `c`. |
| `explore_invalidate_scan` | After `QF.fire(QF.onScanDone)` the next show runs a full pass over the new snapshot (entries reflect it). |
| `explore_invalidate_live` | `QF.recordLive(id, ...)` -> only the items of `id`'s similar-items group are judged again (count of `QF.fair` calls = their keys); the other entries are the same tables. |
| `explore_invalidate_log` | A post log entry for `id` -> the same; a buy -> nothing judged again. |
| `explore_invalidate_rules` | House change, `opt.sim` change, a new UTC day, and a pass older than 3 h at a show -> full pass; a saved-search edit -> only `fs` recomputed. |
| `explore_event_mid_pass` | With `QF.now` frozen for the whole test: a live answer during a pass: the pass ends, then the dirty group runs; final entries equal a fresh full pass; while the dirty-only re-run runs the old rows stay shown (no progress card). |
| `explore_snipe_it_one_request` | AH open, throttle ready: one click -> exactly one `SendSearchQuery` with itemKey `{ itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }` and the Buyout sort; the Snipe tab shown; `QF.snipe.opened.from == "explore"`, `.onlySfx == (e.sfx or "0")`. |
| `explore_snipe_it_closed_busy` | AH closed: the button disabled, a forced click sends nothing; throttle not ready: nothing sent, the tab stays, the current view's footnote reads "Busy: press again"; a commodity (`GetItemKeyInfo` mocked `isCommodity = true`): nothing sent, "A commodity: buy it in Blizzard's Buy tab." |
| `snipe_it_same_suffix_only` | The answer holds a cheaper listing of another suffix and two of the idea's: Buy arms the idea's cheapest; `o.seen.n == 2`. A listing on another part of the same suffix name also matches; a part with no learned name never does; `onlySfx = "0"` matches only part "0". |
| `snipe_it_gap_arms_kth` | From the gap detail with `ps` 55,000 / 56,000 / 94,000, v 86,500 (k 2): the first answer arms 55,000; an answer whose cheapest same-suffix listing is 56,000 arms it (status "target", not "gone"); an answer whose cheapest is 70,000 does not arm. |
| `snipe_it_other_suffix_only` | The answer holds only other suffixes: no target; status `othersfx`, "Only other suffixes listed now", and its tooltip. |
| `snipe_it_empty` | Empty answer: "nolisting". |
| `snipe_rows_unchanged` | A Snipe row (no `part`) still arms on the first result as today. |
| `snipe_explore_card` | After Snipe it the state card reads the 9.4 text with "< Explore"; it goes after a chip search (`st.sentAt` later); "< Explore" sends nothing and shows Explore. |
| `explore_not_in_searches` | With the Plate search: of the Monkey badge on, of the Defender off; the group badge reads "Not in your searches" / "1 not in your searches"; with no searches no badge anywhere and the footnote's tail. |
| `explore_like` | Like: Plate keeps only ideas Plate finds and sets At most 70, Min profit 1g; Like back to None restores 60 and the earlier Min profit; a search deleted while Like: Plate is on resets Like to None; Like: Items you've flipped keeps only flipped names (a flip on part A matches the entry merging parts A and B); with no flips it is disabled. |
| `explore_save_as_search` | Save as search opens the editor with the 10 prefill (classes, qualities, levels, suffix, max %, min profit, name) and the From Explore status; Cancel leaves `db.searches` unchanged; Save adds exactly one; a duplicate name is refused. A weapon idea: the summary reads "... 1 more filter" and the status line "From Explore: limited to two-handed swords (1 more filter). ..."; a recipe idea shows the Recipes chip. |
| `explore_search_in_snipe` | One `SendBrowseQuery` with the group's filters; `QF.snipe.current.name` starts "Sells fast: "; the search has every field of `QF.ui.blank()` (`text`, `ilvlMin`, `ilvlMax`, `suffixes`, ...) and the judge runs on its page with no Lua error; `maxPct` and `minProfit` are the defaults; not in `db.searches`; nothing when closed or busy. |
| `explore_gaps_words` | The 6.7 example's row, meta, story, ladder and sum, exactly. |
| `explore_sells_fast` | Empty `db.sales`: the card text; with sales and own flips: rows by per day, the words of 6.8, the cheapest at last scan. |
| `explore_states` | No snapshot: the no-scan card and Scan now (1 `ReplicateItems` per click, refused in cooldown); a snapshot from 3 server days ago: the stale card "Your last scan is from 3 days ago. Gear prices need a scan from today or the 2 days before, ..." and the explainer "Your last scan is from 3 days ago: Explore needs one from the last 3 days."; from 4 days ago: the same with 4; running: the progress line; filters with no result: the suggestions; an opened group a filter empties: back to All groups; an uncached base name reads "Item 12345 of the Monkey" and fills in after a mocked `GET_ITEM_INFO_RECEIVED`. |
| `login_summary_stale` (in `glue_mail_test.lua`) | 2 stale lots -> "2 stale lots in Ledger > Unsold: held over a week or posted 3 times."; none -> no line; no "Ideas" anywhere; the first-run line unchanged. |
| `caps_still_work` | Daily cap 300g, 280g spent: an Explore-armed 25g Buy reads "Over your daily cap (300g)" and is disabled; the item cap the same; the Ledger "In unsold stock" card's tooltip ends "Spent today: 280g of your 300g daily cap."; with `dailyCap` 0 no such line; the card's caption text unchanged; Options unchanged. |
| `fresh_install_explore` (in `glue_fresh_test.lua`) | From a blank DB: the Explore tab opens with the no-scan card, no Lua error, nothing sent; after a mocked scan the pass runs and the tab shows ideas. |
| `explore_globals_frames` (in `glue_integration_test.lua`'s audit) | No global written by `ExploreUI.lua`; no named frame; every Explore frame created once (no `CreateFrame` after build). |
| `p13_lines_identical` | The Buy, Post, Confirm and Cancel `OnClick` lines equal `f1f056e`'s byte for byte, each set once. |
| existing suites | Every `tests/*_test.lua` green, with the Ideas references removed or moved (`glue_integration_test.lua`, `glue_mail_test.lua`, `glue_fresh_test.lua`, `glue_sniper_ui_test.lua`, `glue_ledger_ui_test.lua`, `layout_preview.lua`); `luac -p` clean on every file. |

### 16.3 Mutations (each must make a named test fail; listed in the verification)
`C.exploreFilter` `<=` to `<` on maxPct; drop the profit test; `C.priceGap` 0.6 to 0.7, drop the 110% check, `- 100` to `- 1`; `C.searchFinds` skip the suffix step, pass a nil suffix; `C.exploreBand` `x % 5` to `x % 10`; the memo caching `i = 1`; `onItem` ignoring `o.onlySfx`, or matching by part instead of name; the items units keyed by part instead of suffix name; `QF.onLive` not fired; the dirty group taken as `{ id }` only; the job not yielding while a scan runs or while `QF.jobRunning()`; no fresh `c` when the ledger moves; the gap's Snipe it with `row.min = e.p`; the detail strip on a fresh `c` without repainting the row; Search in Snipe built without `blank()`; a group title with no fallback (nil subclass name); Snipe it sending with the row's specific key; Save as search saving at once; the login summary still calling `QF.ideas`.

### 16.4 Acceptance
All of 16.1-16.3; the layout preview (17) with only the accepted `panel>tabBar` lines at Size 100, 115 and 130%; the restricted lines identical; no new globals, hooks or named frames; hygiene (no temporary-folder paths, authoring-tool mentions or player names).

### 16.5 Sizing check in the verification
Run the job's units headless (a test tool, not shipped) over a sanitized copy of a real snapshot of at least 85,000 listings: report keys, ms per key with and without the memo, frames at 5 ms, and the largest single unit (must be under 2 ms).

### 16.6 V33
The fresh-eyes verifier checks phases 4 and 5 merged (19).

---

## 17. Layout preview states (`tests/layout_preview.lua`)
Sample data: the Explore mockup's (the Plate rows are the real sample; the other groups and gaps illustrative, no player names), a Plate saved search, sales for Sells fast. Each state renders to `<state>.svg` with lint only `panel>tabBar`.

`explore_groups` (default board: 6 groups, the first selected, its preview) · `explore_preview2` (the second preview row selected) · `explore_long_title` (a group titled "Two-handed swords · Uncommon · ilvl 55-59" with "2 not in your searches": the title cut before the badge) · `explore_long_preview` (a preview row with the longest name and all three badges: N listed dropped) · `explore_filters_longest` (every filter button at its longest value: Like a 20-character search name, Type "Jewelry", Slot "Shoulder", "Uncommon+", Req. 60-60, Suffix "of Nature's Wrath"; view counts "999+") · `explore_open_group` (Open all 5: the group bar and its chip) · `explore_under` (Underpriced, the Monkey selected, the detail strip) · `explore_under_badges` (the longest name with all three badges, moved to line 2) · `explore_gaps` (the gap example selected) · `explore_gaps_long` (a gap whose story takes 2 lines and k 3, so the Buy lines merge) · `explore_sells` (sales present) · `explore_sells_empty` (the mockup's card) · `explore_noscan` · `explore_stale` · `explore_running` (41%) · `explore_none` (filters with no result) · `explore_nosearches` (no badges, the footnote tail) · `explore_like` (Like: Plate) · `explore_pick_suffix` (the Suffix pick list open over the groups) · `explore_closed` (floating, the four buttons disabled) · `first_explore` (a blank DB) · `snipe_from_explore` (Snipe with the Explore card, Checking...) · `snipe_from_explore_armed` (Buy armed) · `snipe_othersfx` · `explore_stale3` (the stale card at "from 3 days ago"). The Spent today line is a tooltip, so it has no layout state (`caps_still_work` checks its words). Removed: `ideas`, `ideas_scrolled`, `ideas_caps`, `first_ideas`.

---

## 18. In-game checklist
The draft is `docs/V2_PHASE5_TEST.md` (steps: Where | Do this | Looks right if). Its Snipe it steps also run open check 6 for Explore (the phase 4 checklist has the full check).

---

## 19. Merge with phase 4 (Price check, built in parallel; as merged: section 24)
Both phases edit these; the merge keeps both changes:
- `UI.lua:1467` `TABS`: `{ "snipe", "Snipe" }, { "explore", "Explore" }, { <phase 4's key>, "Price check" }, { "sell", "Sell" }, { "ledger", "Ledger" }`.
- `UI.lua:2813` `REHOSTED`: empty after both, so it and its use in the page loop (`UI.lua:2814-2819`) go.
- `UI.lua:2826-2828` the build calls; `QuickFlips.toc` (both swap a file); `README.txt` line 11 and First steps; `docs/CORE_SPEC.md` and `docs/GLUE_SPEC.md`; `tests/layout_preview.lua`, `tests/glue_fresh_test.lua`, `tests/glue_integration_test.lua`.
- `Sniper.lua` `onItem`: if Price check also opens Snipe on one suffix, it uses this spec's `o.onlySfx` filter (by suffix name); one path only.
- **Decision (default), amended: done in this phase** (the ledger's ownership decision): delete what no file reads any more, checked by grep: Scan.lua's `judge` phase and its deal and flood lists (`Scan.lua:191-208`, `:212-213`, `:312`, `:316-324`, the `deals`, `floods` and `rule` fields at `:373`), `QF.mineAt` (`Data.lua:548`), `Core.pushTop` and `Core.floodRatio` with their tests, `db.scanDeals` and `db.flooded` (nil at load, the comment at `Data.lua:41`); and `QF.hours` / `QF.observed` with `db.hours` and Scan.lua's hour rows if Price check doesn't read them. Removing the judge phase also saves the scan 12-16 s of slices (it prices every key as 5.6 measures).
- The TOC version becomes 0.3.0 and the zip is rebuilt with `package.ps1` once, after the merge.

---

## 20. Decisions (default) and deviations from the mockup
Every **Decision (default)** above, in one list:
1. One idea per item + suffix name, every part of the name merged (its cheapest other listing); its other copies are counted (5.2, 7.1).
2. Price gaps within one item + suffix name only; no cross-suffix scaling (3.1, 6.7).
3. Like = "found by this search" plus its max % and min profit, not a copy into the other boxes; back to None (or a searches change) restores At most and Min profit (7.6).
4. "Not in your searches" ignores Uncollected only and the deal rule; every saved search counts, in rotation or not (6.4).
5. No badge at all with no saved searches (7.5).
6. Your own sales count in Sells fast but don't stretch its day count (6.8, 7.4).
7. Filters are session memory (7.6).
8. The fair memo in `C.fairSfx` (5.6).
9. A pass is rebuilt after 3 h (5.4).
10. Snipe it uses the generic ItemKey and filters the answer to the idea's suffix name (9.1, 9.3).
11. The idea lands in Snipe's detail strip and footer with an Explore card, not in its table (9.4).
12. No Explore count in the login summary (13.2).
13. Deletion of the unread scan lists and hours, in this phase (19, amended).
14. The job starts only when Explore shows, never at login (5.7).
15. Snipe's "Last scan: N more deals in Explore >" link is not built (21).
16. The progress counts items, not item + suffix names (5.1).
17. A dirty-only re-run keeps the old rows on screen (5.4).
18. The hover, the detail strip and Snipe it share one fresh fair value per selection, and the row repaints to it (8.6).
19. A weapon's type stays an extra filter in Save as search (10).
20. Quality has no word label in the filter bar (8.3).
21. Snipe it on a known commodity sends nothing (9.1).

Deviations from the design (recorded, not open):
- **Stale lot not in the Sell rows.** Design 4.3 says "Stale lot goes to Ledger > Unsold and the Sell rows". The Sell focus (`docs/V2_SELL_FOCUS_SPEC.md`, built and approved after the design, so it wins) has no lot rows with a badge slot: its bag tiles and Your auctions rows carry only the "Yours" badge (`SellUI.lua:2249-2250`), and adding one is a Sell focus change outside phase 5. Ledger > Unsold's Stale badge, the Ledger card's "N stale" and the login line (13.2) carry the signal. Owner may add it in a Sell pass.
- **At most is greyed on Price gaps and Sells fast.** The Explore board says At most "filters every view". A gap's cheap listings are judged against the next listing (60%), not fair value, and Sells fast lists groups, not listings, so a fair-value share has nothing to filter there (7.6).

Deviations from the mockup (and why):
- **Decision (default):** "Min profit" sits on the explainer row's right and the explainer is shorter: the seven filters and the At most box don't fit one 736 px row at 12 px (8.1, 8.3).
- **Decision (default):** the group row has no double-click open: click selects, "Open all N >" opens (fewer surprise clicks).
- ASCII `<` `>` `-` for the mockup's arrows and dashes (1.6); all text 12 px or larger (the mockup's 13 px lines are 12 px).
- **Decision (default):** Underpriced shows 6 rows (Snipe's count) and the detail strip sits at 422-566.
- Price gaps: same suffix only, so "Nightscape Tunic (2 suffixes)" reads as one key per row.

---

## 21. Open risks and out of phase 5
- **Open check 6** is not run: if a generic item search answers one suffix only, Snipe it says "Only other suffixes listed now" for most ideas (9.3). The fix then is the keymap's specific key (`QF.itemKeyOf`, `Data.lua:142`) when known; a one-line change in 9.1.
- **In-game speed** of the pass is estimated from lua5.1 (4-5 s at 60 fps with the memo). A slower client only lengthens the progress line; frames stay at 5 ms.
- **Memory**: up to about 10,000 small entry tables for the session.
- **Commodities with uncached item key info** are still sent (9.1); Snipe then waits on "Checking..." until another click, as Market's Ctrl-click does today.
- **The Stale-in-Sell deviation** (20) leaves design 4.3 partly unbuilt until a Sell pass adds it.
- Item-search links and replicate links are assumed to name their suffixes the same way (Sell already relies on it, `SellUI.lua:1815`); 9.3 matches by suffix name, so an item-search part id that differs from the snapshot's still matches once `db.sfxBonus` has learned it. A part never learned does not match (counted in `other`, so the status may read "Only other suffixes listed now").
- **Decision (default): not built** (recorded): Snipe's "Last scan: N more Plate deals in Explore >" link (the more-pages line has no room without moving Show left-out, 2b 7.5; Like: Plate gives the same list); 2b's "N left-out listings would be deals with another suffix" (the owner's same-suffix rule); the design's per-listing ideas (decision 1).

---

## 22. Change log
- **Revision 3 (2026-12-01), the build:** the ledger's amendments (top of this spec, 3.2, 19, 20) and section 23.
- **Revision 2 (2026-12-01), after the review (1 blocker, 12 should, 19 nit):**
  - B1: an idea is now one item + suffix **name** with every snapshot part of that name merged (5.1, 5.2, 5.5, 7.1, 7.3); entry key `id|name`, fields `sfx` and `parts`; Snipe it filters by name (`o.onlySfx`, 9.2, 9.3); Like: flipped matches by name (6.5); test fixture with two parts of one name (`explore_entries`).
  - S1: the gap's Snipe it sets `row.min = ps[k]` and `maxPct = ps[k] / v` (9.2); test `snipe_it_gap_arms_kth`.
  - S2: one fresh fair value per selection for the hover, detail strip and Snipe it; the row repaints to it (8.6); test `explore_detail_equals_row`.
  - S3: progress counts items (`total` = keys of `snap.i`, 5.1); words in 8.1 and 8.9; test `explore_progress_count`.
  - S4: `QF.ui.blank` exported; Search in Snipe builds on it (10, 11).
  - S5: stale words "from N days ago" with N = `today - day(snap.t)` and "today or the 2 days before" (8.1, 8.9); both N = 3 and 4 tested.
  - S6: Spent today goes to the Ledger card's tooltip as the design says (13.3), not Options; Stale in Sell recorded as a design deviation with its reason (13.1, 20).
  - S7: the gap detail has y offsets that fit 240 px (8.7); `explore_gaps_long`.
  - S8: new filter bar widths with text room per button, short Type labels, no Quality label (8.3); `explore_filters_longest`.
  - S9: group-title rules with fallbacks for every armor subclass and slot (7.2); Jewelry & other takes the other armor subclasses (7.6); `explore_group_titles`.
  - S10: `explore_sends_nothing` asserts the request and action list only.
  - S11: weapon type kept as an extra filter, with its editor words; Recipes and Other items chips (10).
  - S12: overflow rule for one-line rows and group titles (8.4, 8.5); `explore_long_title`, `explore_long_preview`.
  - Nits: Ideas mentions in comments and docs listed (3.2, 13.4); own badge tooltip (3.1, 8.4); shorter running explainer; Min profit box 40; seg widths and "999+" (8.2); tables 291 px, preview and Sells fast bar from 454 (8.5, 8.8); At most greying recorded (20); `QF.jobRunning()` yield covers the facts and keys phases (5.7); fresh `c` when the ledger moves and weak-keyed memo (5.4); frozen clock in `explore_event_mid_pass`; dirty-only re-run display (5.4); Sells fast words and day count (6.8); gap deposit rule kept with a review note (6.7); examples made consistent (8.1, 8.7); Like restore and reset (7.6); emptied opened group and uncached names (7.6, 8.6); "Busy" place and commodities (9.1); checklist fixes (`V2_PHASE5_TEST.md`).
  - Review note (rejected drift): the review says `db.snap` is written at `Scan.lua:319`; it is written at `Scan.lua:308` (`db.snap[s.house] = { t = s.t, n = s.listings, ... }`); `:319` is `WORK.judge`. The citation stays. The `sfxBonus` default is at `Data.lua:36`, not `:34` as the review says.
- **Revision 1 (2026-12-01):** first draft.

---

## 23. As built (2026-12-01): what differs from the sections above, and why
- **Deletions done here, not at the merge** (19, amended): Scan.lua's judge phase, `s.deals`, `s.floods`, `s.rule`, `s.vendor`, the hour rows (`s.hour`, `s.act`, `s.pairMin`); `QF.mineAt`, `QF.hours`, `QF.observed`; `Core.pushTop`, `Core.floodRatio`, `Core.hourDecode`, `hourAdd`, `pruneDays`, `hourTotals` with their tests; `db.scanDeals`, `db.flooded`, `db.hours` and `db.dismissed` set to nil at load. The scan's aggregate keeps base items only (variant keys were there for the judge). Price check (phase 4) reads none of them. MarketUI.lua's hour heat map and observed line read nothing now (phase 4 removes the file).
- **No `gmin` table** (5.2, 5.4): a group's cheapest listing at the last scan (Sells fast) is read at display time from each item's cheapest per suffix name (`cheap`), over the group's items: a dirty run needs no removal step.
- **Min profit on Price gaps** applies to the gap's own profit (`C.priceGap`'s `minProfit`), not to the single listing's: a cheap pair can make a good gap while its cheapest alone is under Min profit.
- **"Cheapest at last scan"** is 140 px wide (8.8 says 120): the 12 px header is about 139 px.
- **Req. boxes** use 12 px text: two digits do not fit a 26 px `InputBoxTemplate` at 14 px.
- **Footnotes wrap** to a second line where they are longer than 716 px (the Underpriced and Price gaps footnotes); both stay inside the page.
- **The pick list** opens under its button's right edge when it would pass the panel (the Suffix button).
- **Tests:** `fresh_install_explore` is in `tests/glue_explore_test.lua` (a mocked full scan, then the pass), the no-scan card is also checked in `tests/glue_fresh_test.lua`; `p13_lines_identical` is checked at the build by a sorted `git grep` of `C_AuctionHouse.`, `OnClick`, `PostClick`, `hooksecurefunc` and `CreateFrame` against `f1f056e` (only additions in ExploreUI.lua; nothing changed); `caps_still_work` uses 298g spent and a 2g 50s armed buy. `QF.explore.titleOf` is exported for the group-title test. The layout preview renders Size 100% only (it has no size option).
- **One idea name per item + suffix name**: a listing whose suffix part is not learned is left out and counted, as 4 says; pets are counted as done items.

## 24. As merged with phase 4 (0.3.0)
- **One "would a saved search return this listing" test:** `C.searchFinds` as `docs/V2_PHASE5_SPEC.md` 6.4 defines it, in Core.lua beside `C.searchWants`, tested by phase 5's `searchFinds_plate` (phase 4's copy and its test are gone; their "an unknown item level passes" case is in phase 5's test). Price check's `QF.searchesFor(it)` (Sniper.lua) loops over the saved searches with it; Explore calls it with its own cached query.
- **Phase 5's deletions stand:** Scan.lua's judge phase and its deal, flood and hour lists, `QF.hours`, `QF.observed`, `QF.mineAt`, `QF.ideas`, `Core.pushTop`, `Core.floodRatio`, the hour helpers (`Core.pruneDays` among them), `S.onOwned` and `S.statusOf`. Phase 4's `finish` trims `db.scanAt` to `keepDays` with its own one-line loop, since `Core.pruneDays` is gone. The defaults gain `names` and `scanAt` and lose `hours` and `dismissed`.
- **Sniper.lua `onItem`:** phase 5's one `o.onlySfx` path (by suffix name, with the `othersfx` status); Price check's entries set `onlySfx` too.
- **UI.lua:** `TABS` is Snipe, Explore, Price check, Sell, Ledger; every page is v2, so `REHOSTED` and its 16 px offset are gone (each page `SetAllPoints`); both build calls stay. **SellUI.lua** keeps `S.onLive` (Price check's repaint) and loses `S.onOwned`; Data.lua's `QF.onLive` (Explore's dirty marks) stays beside it.
- **QuickFlips.toc:** `PriceUI.lua` in `MarketUI.lua`'s place, `ExploreUI.lua` in `IdeasUI.lua`'s, `Ideas.lua` gone; `## Version: 0.3.0`. README.txt lists the tabs in that order.
- **Tests:** `glue_fresh_test.lua` opens Explore and Price check from a blank DB; `glue_sniper_ui_test.lua` checks the five tabs in order and that no text names Market or Ideas; `glue_data_scan_test.lua` is phase 5's with phase 4's `db.names` / `db.scanAt` test; `glue_integration_test.lua` keeps phase 4's Price check tests (the third tab, after Explore); `glue_explore_test.lua` gains `explore_to_price_check` (Snipe it, then Snipe's "Price check >": the idea's item, suffix and price, the same fair value, nothing sent); the layout preview drops the Market states and their fixture lists.

## 25. After the merge review (0.3.0)
- **A dirty run builds aside (5.4, decision 17):** its entries, `byId` and `cheap` go in at its end, so a filter change during it lists the old rows.
- **Saved searches changed during a dirty run:** only a whole pass or a found-only run stamps `X.sig`; a run that ends with `X.sig ~= sigOf()` runs the found units of every entry. The detail strip's "Your ... search finds it too" reads the current searches, so a deleted search is never indexed.
- **Snipe it's entry** carries `vAt = e.p` (the idea's price, where `v` is judged): Snipe's Explore card names it, and Price check reuses `v` only at that price (a gap's `row.min` is its k-th listing).
- **An automatic selection** (the first row of a list) takes its fresh value as a click does (8.6).
- **Base names** come from `db.names` (saved by each scan) before the client cache; when a name arrives later, that item's entries are found again (a saved search's Name text), and so are the new entries of a dirty run still running, which take the old ones' place at its end. A burst of names repaints once, in the next frame.
- **Nits:** the deposit in the detail strip is "a 20s deposit"; a filter pick or a number box clears "Busy: press again"; the ledger check runs once a frame, outside the 5 ms loop.
