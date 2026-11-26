# QuickFlips v2 phase 1: Snipe works (build spec)

Status: approved 2026-11-26 ("Defaults, start": decisions D1-D5 at their defaults). This spec is self-contained: build from it and the repo only.

**Phase 1 = "Snipe works", in today's layout.** Same 560 x 520 panel, same tabs, same look. New size, tabs, chips, detail strip and colours are phase 2b. Phase 1 covers:
- the `items` table;
- the fair-value model (similar items + this item's own prices + own sales);
- Snipe listing every row with a value or a reason;
- the funnel and the state messages;
- paging;
- suffix matching by `itemSuffix` id;
- valid armor type x slot pairs;
- the keymap fix;
- tests on a hand-built plate fixture;
- an in-game checklist.

Target: World of Warcraft: Forever, client 1.60.1, retail 12.1.5 UI/API, TOC 16001, Lua 5.1. The game loads `QuickFlips/` live through a junction, so every save is live in the game. Keep the tree loadable at all times: no half-written files.

---

## 1. Hard rules (GLUE_SPEC "Non-negotiable rules"; tests enforce several)

1. **P13 restricted buttons.** A QuickFlips Buy/Post/Cancel/Confirm button's `OnClick` holds only its one `C_AuctionHouse` call plus pure reads. Bookkeeping goes in `PostClick`. No pcall, Disable or state change before the call.
   - The Buy `OnClick` stays byte-identical and is set once (UI.lua:640 today): `buy:SetScript("OnClick", function() local t = QF.snipe.target; if t then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)`.
   - SellUI.lua's Post, Confirm and Cancel lines are not touched.
2. **One press, one request.** One click or key press sends at most one server request (`SendBrowseQuery`, `RequestMoreBrowseResults`, `SendSearchQuery`, `ReplicateItems`, `QueryOwnedAuctions`) or one AH action.
   - Nothing is sent from timers, `OnUpdate`, events or `OnShow`.
   - `IsThrottledMessageSystemReady()` is checked before every request. Nothing is sent while the AH is closed.
   - The typed `/qf scan` stays: one scan, refused within the persisted 900 s cooldown. `ReplicateItems` runs at most once per 900 s.
3. **Time slicing.** The scan, and Snipe's judging, stay time-sliced at a 5 ms budget per frame.
4. **No hooks and no globals.**
   - No hooks on `C_AuctionHouse` or `AuctionHouseFrame`, and no Blizzard frame is ever modified. Our panel only anchors to `AuctionHouseFrame`.
   - No new globals: only `QuickFlipsDB`, `SLASH_QUICKFLIPS1`, `SlashCmdList.QUICKFLIPS`, `QuickFlips_Next`, `BINDING_HEADER_QUICKFLIPS` and `BINDING_NAME_QUICKFLIPS_NEXT`.
   - Frames are built once; a refresh only sets values.
5. **Forever names only.** Every API, event, template and atlas name used must exist on the `forever` branch of Gethe/wow-ui-source. The new names in this spec were checked there (section 17).
6. **No outside code.** No Auctionator code, API or libraries; never read the Auctionator, Baganator or Syndicator folders. No libraries at all.
7. **Repo hygiene.**
   - Repo files (code, tests, docs, fixtures) carry no authoring-tool attributions and no scratch/temp paths, and never contain other players' names.
   - Never write under the WoW install folder.
   - Do not commit: the verified build is committed separately.

---

## 2. Requirements (ledger "v2 phase 1")

| # | Requirement | Where |
|---|---|---|
| 142 | This spec, self-contained (no scratch paths, no tool attributions), every item below cited. | this file |
| 143 | `items` per itemID: class, subclass, equipLoc (inventory type), quality, item level, replicate `level`, vendor price. Filled during the scan from reads already made, with no new server request. Persisted, filled within the 5 ms slices, size measured. | 4.1, 7 |
| 144 | Pure fair-value core in Core.lua, with tests:<br>- **similar items:** class + subclass + slot + quality, required level ±3, item-level fallback, each item once, at least 3 items, own base item excluded, capped at Some;<br>- **this item's own prices:** newest-day count minus own open posts minus 1 when that day's minimum equals the judged price, at least 3; median of daily medians over 7 days; days whose median equals an own open post skipped;<br>- **own sold mails** become sale samples;<br>- **weights:** 3 per sale (max 5 sales), 1 per own listing (max 10), 1 per similar item (max 15);<br>- **evidence:** Solid / Some / Thin / No price, plus the "prices vary a lot" downgrade;<br>- bands; profit with the real deposit; deal rule maxPct + minProfit + Some evidence; a Thin pass gets the hollow star; vendor flips kept. | 5, 6 |
| 145 | Snipe keeps every browse row that passes the search's own filters, each with a fair value or a reason. Order: ★ by profit, ☆, then % of fair ascending, then no price. Left-out rows are counted by reason. | 8.5-8.7 |
| 146 | The funnel line, the four state messages and the before-search message replace "No deals yet". Each row shows its reason in the meta line. Everything fits today's panel (layout-preview lint clean). | 9 |
| 147 | Paging:<br>- F/Next sends one `RequestMoreBrowseResults` while Snipe owns the last browse and `HasFullBrowseResults()` is false;<br>- `BROWSE_RESULTS_ADDED` rows are merged, judged and re-sorted;<br>- after the last page, F sends the next saved search;<br>- a Load more button;<br>- the ownership check: a foreign browse is not judged, hides Load more, and makes the next F re-run the current search. | 8.2-8.4, 9.4 |
| 148 | Suffix match by `itemSuffix` id before names load, from a learned itemSuffix → name map. Rows are re-judged on `ITEM_KEY_ITEM_INFO_RECEIVED` / `GET_ITEM_INFO_RECEIVED`. | 4.2, 8.5, 8.8 |
| 149 | Only valid armor type x slot pairs are sent. "All valid slots" sends the type alone. The editor greys slots that can't exist for the ticked types. | 8.1, 9.8 |
| 150 | The keymap no longer learns from generic ItemKeys (R9). | 11 |
| 151 | Tests:<br>- the hand-built fixture `tests/fixtures/plate_items.lua`;<br>- the paging replay at P = 500/250/100 with its printed report;<br>- the Lofty assertion;<br>- the cold-cache variant;<br>- the foreign browse;<br>- one request per press;<br>- the Buy OnClick identity;<br>- every suite green, luac clean, key logic mutation-checked.<br>The real-scan fixture and the ≥ 90% coverage assertion wait for the user's next scan. | 12 |
| 152 | In-game checklist `docs/V2_PHASE1_TEST.md`, including `/dump UIParent:GetScale()` (D1) and the zero-request open checks 1 (browse page size) and 2 (replicate `level` = required level). | 13 |
| V23 | Fresh-eyes verification of phase 1 passes. | 12.9, 15 |

---

## 3. Why Snipe showed nothing (the diagnosis this phase fixes)

Replayed through the real code on the user's saved file: 1,370 rows carried a Plate-search suffix (all item classes), 1,364 had no value, and 0 deals were shown.

| # | Cause | Code today |
|---|---|---|
| R1 | No value existed:<br>- M needs minimums from 3 separate days within 7; the data is one evening over 2 UTC days.<br>- E needs 3 scan-pair sales, and no scan pair ever happened.<br>- S (own last sale) is always 1 sample. | Core.lua:209-218; Data.lua:200-216, 239 |
| R2 | Snipe kept only deals. The empty list said "No deals yet: press your Next key", and the status read "0 deals". | Sniper.lua:131, 154-155, 172-176; UI.lua:327-333, 675 |
| R3 | S has confidence 1/5 = 0.2 against a 0.4 bar, so it can never pass. | Core.lua:231, 254 |
| R4 | The previous scan lived in memory only, for 30 min. | Scan.lua:5, 94-99, 145-147 (phase 2a fixes it) |
| R5 | Exact item + suffix keys are too sparse and circular: 85.6% have 2 or fewer listings, and 27 of 55 posted keys priced at the user's own price. | Core.lua:92-113 |
| R6 | A row whose name isn't loaded skips the suffix filter, and nothing re-judges it later. | Sniper.lua:121-126 |
| R7 | Only the first browse page is read. `BROWSE_RESULTS_ADDED` is ignored and `RequestMoreBrowseResults` is never sent. | Sniper.lua:187, 252-254, 261 |
| R8 | The editor allows Plate x Neck/Back/Finger/Trinket/Off-hand (5 dead filters). | Sniper.lua:36-71; UI.lua editor |
| R9 | The keymap learns one suffix's link key from generic ItemKeys (56 of 120 entries are wrong). | Data.lua:414-417 |

---

## 4. Saved data added in phase 1

### 4.1 `db.items` (ledger 143)

- **Key and value:** `db.items[itemID] = "class:sub:inv:q:req:ilvl:lvl:vendor"`. The key is a number; the value is one string with 8 fields, and an empty field means unknown. Example: `[14928] = "4:4:7:2:50:55:50:12670"`.
  - `class`, `sub`: `C_Item.GetItemInfoInstant` returns 6 and 7.
  - `inv`: `C_Item.GetItemInventoryTypeByID(itemID)` (numeric InventoryType).
  - `q`: the replicate row's quality.
  - `req`, `ilvl`, `vendor`: `C_Item.GetItemInfo` returns 5 (itemMinLevel), 4 (itemLevel) and 11 (sellPrice), only when cached. `req` 0 counts as unknown.
  - `lvl`: the replicate row's `level` (`GetReplicateItemInfo` 6th return).
- **When filled:**
  - During a scan's main and retry pass, in `readRow`'s once-per-item-per-scan branch (Scan.lua:64-69 today, where `GetItemInfo` is already called). It is therefore inside the existing 5 ms slices.
  - Battle-pet rows are skipped: every cage shares one itemID.
  - No other writer in phase 1.
  - No new server request: `GetItemInventoryTypeByID` and `GetItemInfoInstant` are client reads, made once per item per scan.
- **Merge:** known new fields overwrite, unknown (nil) fields keep the stored value. The string is written only when it changed, so a level learned in one session is kept in the next.
- **Size:**
  - About 22 chars per value. A saved-file line is about 37 B (`[14928] = "…",` plus newline).
  - The last scan had 3,930 itemIDs in kept classes at quality 2+, so about 145 KB. It grows with new items: 10,000 items is about 0.37 MB.
  - `/qf stats` prints the measured count and size (section 7). Phase 1's total saved-file growth stays about 0.15-0.4 MB, within v2's 3 MB budget.
- **In memory (Data.lua):**
  - `facts[itemID]` holds the decoded table.
  - `groups[groupKey]` lists the itemIDs per similar-items group (5.3).
  - Both are built in `ADDON_LOADED` by one pass over `db.items`. That runs during the loading screen and takes tens of ms for about 10k items. Comment it `-- ceiling: decoded in ADDON_LOADED (loading screen); time-slice with the phase 2a similar-items index if it grows`.
  - `QF.setItem` keeps both in step during scans: it appends a new itemID to its group.

### 4.2 `db.sfxId` (ledger 148)

- `db.sfxId[itemSuffix] = "of the Defender"`: the browse `itemSuffix` id maps to a suffix name, about 100 entries (about 3 KB). Known ids: 14332 Champion, 14333 Defender, 14334 Knight, 14328 Physician.
- Learned through `QF.learnSuffix(name, base, isVariant, key, sfxId)` (new 5th argument). It writes only when the entry is new or changed:
  - in Sniper's judge, when a browse row has `itemSuffix > 0` and `GetItemKeyInfo` returns its name;
  - in Data's `ITEM_SEARCH_RESULTS_UPDATED`/`ADDED`, for every result whose own `r.itemKey.itemSuffix > 0`, with the name from `r.itemLink`. A generic search teaches many ids at once;
  - in `ADDON_LOADED`'s existing keymap loop (Data.lua:373-375), from each `ks` with suffix > 0 and its log name. This seeds the 64 known entries at once.

### 4.3 `db.lvlCheck` (open check 2, automated)

- Each scan counts, over items whose `GetItemInfo` answered with `req > 0`:
  - `n` items;
  - `req`: how many had `lvl == itemMinLevel`;
  - `ilvl`: how many had `lvl == itemLevel`.
- `finish` stores `db.lvlCheck = { n, req, ilvl, t }`, overwriting, when `n > 0`.
- `QF.lvlMode()` reads it:
  - `"req"` when `n >= 50` and `req / n >= 0.95`;
  - else `"ilvl"` when `ilvl / n >= 0.95`;
  - else nil, and `lvl` is unused.
- `/qf stats` prints the rates.

Defaults: `items = {}` and `sfxId = {}` join `defaults()`; `lvlCheck` stays nil until a scan. Remove `minDays` from defaults, `OPTS` and the help text (M retires, section 6.4).

---

## 5. The fair-value model (pure, Core.lua; ledger 144)

Words: **fair value** (what the item usually sells for, in whole silver, rounded down); **evidence** Solid / Some / Thin / none ("No price"); **% of fair**; **profit**; **similar items**.

### 5.1 Facts and levels

- A judged item's facts: `{ class, sub, inv, q, req, ilvl, lvl, vendor }`, from `facts[id]` merged with live reads (section 6.1).
- **Level resolution** (`levels(f)` in Data.lua):
  - `req = f.req or (lvlMode == "req" and f.lvl)`;
  - `ilvl = f.ilvl or (lvlMode == "ilvl" and f.lvl)`;
  - a browse row's ItemKey `itemLevel > 0` is its `ilvl`.
- `C.near(a, b, x)`:
  - both `req` known: `"req"` when `|a.req - b.req| <= x`, else nil (no ilvl fallback when both reqs are known);
  - else both `ilvl` known: `"ilvl"` when `|a.ilvl - b.ilvl| <= x`;
  - else nil (not similar).
- X = 3 (decision D3) is a Data.lua constant `SIM_X = 3`. The per-search X arrives with the phase 2b editor.

### 5.2 Layer 2: this item's own prices

`C.ownLayer(hist, today, asks, price)`:
- `hist` is the `h` string of the base item (the plain itemID key, which pools every suffix). `asks` is the list of the user's open post unit prices for this itemID. `price` is the listing being judged, or nil.
- **Value:** the median of the daily `med` of every point with `d > today - 7` whose `med` is not one of `asks`. Older days never add weight.
- **Weight:**
  - newest = the last point with `d >= today - 2` (else no weight);
  - `n = newest.n - #asks - (price and newest.min == price and 1 or 0)`, floored at 0;
  - it counts only when `n >= 3` and the value exists: `w = min(n, 10)`, else 0.
- **Returns** `{ v, n, w, med = newest.med, has = (any point within 7 days) }`.

### 5.3 Layer 3: similar items

- **Group:** `C.simGroup(class, sub, inv, q)` returns `"class.sub.inv.q"` for armor (class 4) and weapons (class 2) only, else nil.
  - Robe (20) folds into Chest (5).
  - For weapons the subclass is the slot, so inv is written as 0.
  - Plate legs Uncommon is `"4.4.7.2"`.
- **Members:** every itemID in the group except the judged item's own itemID, so its whole base item is left out. A member counts only when `C.near(judged, member, 3)` is true.
- **Usual price:** `C.usual(hist, today, asks)` = the `med` of the newest point with `d >= today - 2` whose `med` is not one of that member's open asks, else nil.
- **Layer:** each member counts once, however many copies or suffixes it has. With `nm` = members that have a usual price, the layer counts only when `nm >= 3`. Then `wm = min(nm, 15)` and the value is the median of the usual prices.
- **Range text:** `"req. a-b"` (judged req ± 3) when the judged item's req is known, else `"ilvl a-b"`.

### 5.4 Layer 1: sales

- **Own sold mails:**
  - prices of the user's own sales of this itemID (any suffix) in the last 14 days, at most the 10 newest;
  - the price is the posted buyout that sold (`flip.ask`, section 6.3), never the mail's net;
  - flips without a known ask are skipped.
  - This retires S and its 0.2-confidence trap (R3).
- **Scan-pair sales:** E's `db.sold[house][itemID]` prices (plain itemID key only; phase 2a replaces them with the persisted `sales` table).
  - A scan sale under half the listing-based value (layers 2+3 combined) is a snipe, not the going price, and is dropped.
- **Layer:** `ns` = the combined list, newest last, capped at 10; `ws = 3 x min(ns, 5)`; value = the median.

### 5.5 Combining, evidence and "prices vary a lot"

`C.fair(L)` with `L = { own = ownLayer, sim = { usual prices } or nil, sales = { own sale prices }, scan = { scan sale prices } }`:
1. **Weights:** `wo = own.w`; `wm = (#sim >= 3) and min(#sim, 15) or 0`. For `ws`: first combine layers 2 and 3 into the listing value `lv = (wo*vo + wm*vm) / (wo + wm)`, drop scan sales under `lv / 2` (keep them all when there is no `lv`), then count as in 5.4.
2. **Total:** `W = ws + wo + wm`. With `W == 0` there is no price: `why = "none"`.
3. **Value:** `v = floorSilver(floor((ws*vs + wo*vo + wm*vm) / W))`. A value of 0 (under 1 silver) is no price: `why = "none"`.
4. **Similar-only:** `simOnly = ws == 0 and wo == 0`.
5. **Evidence:**
   - Solid: `W >= 15` and not simOnly;
   - Some: `W >= 6` (also any `W >= 15` from similar items alone);
   - Thin: `W >= 3`;
   - else none.
6. **"Prices vary a lot":**
   - Set **T** = every similar usual price when that layer counts, plus `own.med` when the own layer counts.
   - When `#T >= 3` and `quantile(T, 0.75) > 3 x quantile(T, 0.25)` (nearest rank, `C.quantile`), set `vary = true` and drop the evidence one step: Solid → Some → Thin → none.
   - Dropping to none clears `v` and sets `why = "vary"`.
   - Phase 1's T uses only usual prices: `h` keeps no single listings, and adding the day minimum would let the cheap listing being judged trigger the downgrade (section 16, item 2).
7. **Returns** `{ v, ev, w, ws, wo, wm, ns, no = own.n, nm, simOnly, vary, why, has = own.has }`.

### 5.6 Never circular

- The judged item's base item is never one of its own similar items (5.3).
- The own layer subtracts one listing at the judged price and every own open post, and needs at least 3 left (5.2).
- Medians everywhere.
- Own posts are removed from every statistic: `asks` are matched by itemID and price. Scans hide sellers.
- A snipe-priced scan sale isn't the going price (5.4).
- Snipe judges against scan data built before the search, never against other rows of the same search.

### 5.7 Bands, profit, good buy up to

- **Band:** `C.band(price, fair)` returns `pct = floor(price/fair*100 + 0.5)` and a name:

  | Name | Price as % of fair |
  |---|---|
  | Very low | ≤ 50% |
  | Low | ≤ 80% |
  | Fair | ≤ 110% |
  | High | ≤ 150% |
  | Very high | above 150% |

- **Profit:** `C.profit(price, fair, o)` with `o = { cut, deposit, str }`:
  - `posts = min(3, max(1, 1 / (o.str or 0.5)))`;
  - `lost = floor(deposit x (posts - 1) + 0.5)`;
  - profit = `floor(fair x (1 - cut)) - lost - price`.
  - A sold auction refunds its deposit, so only relists cost one. Without sales data `str` is 0.5 and posts is 2: about one lost deposit.
- **Deposit:**
  - `QF.deposit(vendor, 2, c)`: the vendor price x the factor for the 8 h default duration (`opt.k[2]` = 0.20; x5 at the goblin house).
  - The existing minimum is 1 c, or 1 s without copper support.
  - Vendor price comes from `items` or a cached `GetItemInfo`. Lofty: 12,670 x 0.20 = **2,534**, the deposit its real 8 h post logged.
  - Today's quote uses the 24 h index; phase 1 uses `DEFAULT_DUR = 2`.
- **Good buy up to:** `C.goodBuy(fair, rule, o) = floorSilver(min(maxPct > 0 and floor(maxPct x fair) or fair, floor(fair x (1 - cut)) - lost - minProfit))`. It returns nil when ≤ 0.

### 5.8 The deal rule and the verdict

- **Rule from a search:** `{ maxPct = s.maxPct (fraction, 0 = no limit), minProfit = s.minProfit (copper), minEv = "Some", vendor = s.vendor }`.
  - `minEv` is fixed at Some in phase 1 (D4). The editor option "give Thin a full ★" is phase 2b.
  - The default rule (tooltip, scan deals) is `{ opt.defaultMaxPct, opt.defaultMinProfit, "Some", vendor = false }`.

`C.verdict(price, f, rule, o)` with `o = { cut, deposit, str, vendor }` returns `{ pct, band, profit, flip, flipProfit, star, why, rank, sort }`:
- **Vendor flip:** `flip = o.vendor and o.vendor > price`, and `flipProfit = vendor - price`. A flip with `rule.vendor` gets star `"full"` and rank 1, with or without a fair value.
- Otherwise, in order:
  1. no `f.v`: rank 4, `why = "noprice"`;
  2. `price > f.v`: rank 3, `"above"`;
  3. `maxPct > 0` and `price > maxPct x f.v`: rank 3, `"limit"`;
  4. `profit < minProfit`: rank 3, `"profit"`;
  5. evidence under `minEv`:
     - Thin: star `"hollow"`, rank 2, `"thin"`;
     - otherwise rank 3, `"evidence"` (not reachable with minEv Some);
  6. else star `"full"`, rank 1.
- **Sort key:** `sort` = `max(profit, flipProfit)` for ranks 1-2, `pct` for rank 3 and `price` for rank 4.

`C.rowOrder(a, b)` (comparator over row entries):
1. rank ascending;
2. within ranks 1-2: sort descending;
3. within rank 3: pct ascending;
4. within rank 4: price ascending;
5. then price ascending;
6. then the ItemKey string.

`C.insertSorted(list, x, less)` does a binary search plus `table.insert`. Snipe keeps its lists sorted this way, so no full sort runs in one frame.

### 5.9 Worked example (the Lofty acceptance numbers)

Lofty Legguards of the Defender, ItemKey `14928:55:14333:0`, at **26,969**, judged on day 20783.

| Layer | Data | Value | Weight |
|---|---|---|---|
| Similar plate legs, Uncommon, req. 47-53 | Templar Legplates 70,000 · Revenant Leggings 79,900 · Heavy Lamellar Leggings 50,000 · High Chief's Legguards 100,000 (each a newest-day median) | median 74,950 | 4 |
| Own prices (all suffixes) | `20782:24500:62100:3`, `20783:62100:64500:3`. Newest n = 3, no own posts, newest min 62,100 ≠ 26,969. Median of daily medians (62,100, 64,500) | 63,300 | 3 |
| Sales | none | - | 0 |

Results:
- **Fair value:** (4 x 74,950 + 3 x 63,300) / 7 = 69,957, kept as **69,900 (6g 99s)**.
- **Evidence:** W = 7, so **Some**. T = 50,000 / 64,500 / 70,000 / 79,900 / 100,000, with p25 64,500 and p75 79,900: no downgrade.
- **% of fair:** 26,969 / 69,900 = **39%**, Very low.
- **Profit:** floor(69,900 x 0.95) = 66,405; minus 2,534 (one lost 8 h deposit); minus 26,969 = **36,902 (about +3g 69s)**.
- **Good buy up to:** min(48,930, 66,405 - 2,534 - 10,000 = 53,871) = 48,930, so **48,900 (4g 89s)**.
- **Star:** ★ under Plate's rule (70%, 1g, Some).
- **Cold cache:** if none of the five items has a cached required level, the same four neighbours are picked by req from `lvl`, or by ilvl 52-58. Same result.

### 5.10 Core API (all pure; string/table/math only; tests in core_test.lua)

| Function | In | Out |
|---|---|---|
| `C.itemEncode(t)` / `C.itemDecode(s)` | `{class, sub, inv, q, req, ilvl, lvl, vendor}` / the 8-field string | string / table (nil fields for empty) |
| `C.simGroup(class, sub, inv, q)` | numbers | group key or nil |
| `C.near(a, b, x)` | `{req, ilvl}` x2, x | `"req"`, `"ilvl"` or nil |
| `C.usual(hist, today, asks)` | h string, day, list | price or nil |
| `C.ownLayer(hist, today, asks, price)` | as 5.2 | `{v, n, w, med, has}` |
| `C.fair(L)` | as 5.5 | f |
| `C.band(price, fair)` | copper x2 | pct, name |
| `C.profit(price, fair, o)` | | copper |
| `C.goodBuy(fair, rule, o)` | | copper or nil |
| `C.verdict(price, f, rule, o)` | | verdict |
| `C.rowOrder(a, b)`, `C.insertSorted(list, x, less)` | | bool / position |
| `C.armorFilters(types, slots)` | armor subclasses, inventory types | `{ {sub, inv}... }` (8.1) |
| `C.fits(q, r)` | recorded query, row facts | bool (8.3) |
| `C.nextAction(st, ahOpen, ready, n, now)` | | action (8.2) |
| `C.ARMOR_SLOTS` | data: valid slots per armor subclass (8.1) | |

Delete `C.marketValue`, `C.deal`, `C.isHit` and `C.pressNext` with their tests: retired code is removed. Keep `netOf`/`C.maxBuy` (Ideas.lua uses it), `C.stats`, `C.median` and `C.quantile`.

---

## 6. Data.lua glue

### 6.1 New functions

- **`QF.ctx()`** returns `{ house, today, copperOK, asks, sales, noScan }`:
  - `asks` and `sales` come from `QF.ledger()` (6.3), guarded by `QF.ledger and` so files loaded without Mail.lua still work;
  - `noScan = next(db.h[house]) == nil or next(db.items) == nil`.
- **`QF.factsFor(id, itemKey, q)`** merges `facts[id]` with live pure reads:
  - `GetItemInfoInstant` for class and sub, and `GetItemInventoryTypeByID` for inv, when `items` lacks them;
  - quality from `q` (ItemKeyInfo), then items, then `GetItemQualityByID`;
  - req, ilvl and vendor from a cached `GetItemInfo` when missing;
  - ilvl from `itemKey.itemLevel` when > 0;
  - then `levels()` (5.1).
- **`QF.setItem(id, t)`:** the merge and write of 4.1; also updates `facts` and `groups`.
- **`QF.fair(hk, id, c, price, fx)`** returns f plus `f.hist` (the `h` string read), `f.st` (`Core.stats(hist, today)`), `f.range` and `f.nm`. It sets `f.why = "noscan"` when there is no value and `c.noScan`.
  - `hk` is the h key: `tostring(itemID)`, or `"p:<species>"` for pets, which have no layer 3. `fx` defaults to `QF.factsFor(id)`.
  - Layers come from `Core.ownLayer(db.h[house][hk], ...)`, `similar()` (5.3, over `groups` with `facts` and `levels`), `c.sales[id]` and `db.sold[house][hk]`.
- **`QF.verdict(price, f, rule, c, vendor)`** builds `o = { cut = opt.cut[house], deposit = QF.deposit(vendor, DEFAULT_DUR, c), str = f.st.str, vendor = vendor }` and calls `Core.verdict`.
- **`QF.market(key, itemID, c, price)`** is the thin wrapper every old caller keeps. With `itemID = itemID or Core.itemIDFromKey(key)` it returns `f.v, f.ev, f.w, f.hist` from `QF.fair(itemID and tostring(itemID) or key, itemID, c or QF.ctx(), price)`.
- **`QF.ruleOf(s)`** (5.8) and **`QF.defaultRule()`**.
- **`QF.fairSources(f, long)`** joins the counted layers:
  - `"4 similar items"` (long form adds `" (req. 47-53)"`);
  - `"3 listings"` (long form adds `" at your last scan"`);
  - `"1 sale"`.
  - Joined with ", ", plus `", prices vary a lot"` when `f.vary`.
- **`QF.fairWhy(f)`** (no-price text, a row's line 3, so in fairSources' short words):
  - `"No price · no scan yet"` (noscan);
  - `"No price: prices vary a lot"` (vary);
  - else `"No price: "` .. parts joined by ", ":
    - for gear: `"no similar items"` or `"<nm> similar item(s)"`;
    - always: `"no history"` when not `f.has`, `"no listings"` when `no == 0`, else `"<no> listing(s)"`.
  - Example: `"No price: 2 similar items, no history"`.
- **`QF.lvlMode()`** (4.3).
- **`QF.fairChanged()`** wipes the memos below.

### 6.2 Memos and invalidation

- `usualMemo[house][itemID]` holds the usual price, or false.
- `simMemo[house .. ":" .. id .. ":" .. req .. ":" .. ilvl]` holds `{ prices, range }`.
- Both are wiped by `QF.fairChanged()`, which runs:
  - at Scan.lua's commit end, before its judge phase;
  - on `QF.onScanDone`;
  - on `QF.onLog` for `post`, `sold`, `expired` and `cancel` (asks change);
  - when `c.today` differs from the day the memos were filled (the 3-day window moved at UTC midnight).
  - Data registers these listeners before Sniper loads, so Data wipes first.

### 6.3 Ledger additions (Ledger.lua pure + Mail.lua)

- **`L.replay`:**
  - on `post`: `lot.ask = floor(ev.amt / max(ev.qty or 1, 1))` when `ev.amt`, and `lot.key = ev.key or lot.key`;
  - on `expired` / `cancel`: `lot.ask = nil`;
  - each flip gets `ask = lot.ask` and `key = lot.key`.
- **`QF.ledger()`** adds:
  - `r.asks[itemID]` = list of `lot.ask` over open lots with `posted` and an ask;
  - `r.sales[itemID]` = asks of flips with `sellT >= now - 14 days`, at most the 10 newest, newest last.

### 6.4 Old sources → new model, and who switches when

| Old | Phase 1 |
|---|---|
| E (`db.sold` scan-pair early prices) | Kept as sale samples (5.4) with the snipe rule, read from the plain itemID key. Phase 2a replaces `db.sold` with `sales`. |
| M (median of daily minimums, 3 days) | **Retired** as a value (`C.marketValue` and `opt.minDays` deleted). Today's `C.stats` trend and volatility (from daily minimums) stay as Market-tab statistics until phase 4. |
| S (own last sale, 1 sample) | Retired. Every own sale in 14 days becomes a sale sample at its posted price (3 weight each). |
| Inference path (`QF.marketKeyFor`, `inferred`, `forget`) | **Deleted**: fair value pools per base item, so the keymap no longer prices anything. `QF.itemKeyOf` keeps only its `db.keymap` walk. |
| `quote`, `marketOf`, `lookup`, `QF.dealFor` | Deleted; replaced by `QF.fair` / `QF.verdict` / `QF.market`. |

**Every caller switches in phase 1.**
- Every caller routes through `QF.market` or `QF.dealFor`.
- The item tooltip appears over Snipe rows, Sell bags, Market and Ledger rows. Any caller left on E/M/S would put two values on screen for one item.
- Replacing `QF.market`'s body is the smallest change that keeps them consistent:

| Caller | Phase 1 change | Later |
|---|---|---|
| Snipe (Sniper.lua) | `QF.fair` + `QF.verdict` per row (section 8) | 2b layout |
| Tooltip (Data.lua) | Section 9.7 | 2b wording |
| Sell (SellUI.lua:109, 173) | Value via `QF.market`. Strings: `"market value"` → `"fair value"`; `"market X (src)"` → `"fair value X (Some)"`. | Phase 3 rebuild |
| Market tab (MarketUI.lua:60) | Value via `QF.market(item.key, id, nil, item.row and item.row.min)`, so a Snipe row opened there shows the same value.<br>Labels: `"Market value"` → `"Fair value"`; card `"Samples"` → `"Evidence"`, showing `"7 (Some)"`; `srcTip` → `"Solid: lots of prices agree. Some: enough to act on. Thin: very few prices."`<br>`QF.snipe.deals` → `QF.snipe.rows` (MarketUI.lua:118). | Phase 4 |
| Ledger holding (LedgerUI.lua:87) | `"Market X (src) · profit at market"` → `"Fair value X (Some) · profit at fair value"`; `"No market value yet"` → `"No fair value yet"` | 2b |
| Ideas (Data.lua `QF.ideas`) | `lookup` → `QF.market` per house, with that house's ctx. Ideas.lua:212 `~= "S"` becomes `~= "Thin"` (both houses); update ideas_test 315-319 to match. | Phase 5 |
| Scan deals (Scan.lua judge) | Section 7 | Phase 5 |
| Editor label `"Max % market"` | `"Max % of fair"` | 2b |

The Market tab keeps its name until phase 4.

### 6.5 Tooltip processor

- When `tt == GameTooltip`, `QF.snipe.tip` is set, `GameTooltip:IsOwned(tip.r)` and `tip.r.item == tip.d`, the price is `tip.d.row.min` and the rule is `QF.ruleOf(tip.d.search)`.
- Otherwise the price is nil and the rule is `QF.defaultRule()`.
- With that price the tooltip computes exactly the row's value (section 9.7).

---

## 7. Scan.lua changes (ledger 143)

- **`readRow`:**
  - Read `level` (6th return of `GetReplicateItemInfo`, now `_`).
  - Replace `select(6, GetItemInfoInstant(itemID))` with `local _, _, _, _, _, cls, sub = C_Item.GetItemInfoInstant(itemID)`.
  - In the `base == nil` branch, read `base, _, _, ilvl, req, …, vendor = C_Item.GetItemInfo(itemID)`. Then, for non-pets, call `QF.setItem(itemID, { class = cls, sub = sub, inv = C_Item.GetItemInventoryTypeByID(itemID), q = quality, req = req, ilvl = ilvl, lvl = level, vendor = vendor })`.
  - Count `s.lc` (4.3). No other per-row work.
- **`WORK.commit`:** when it switches to `"judge"`, call `QF.fairChanged()`.
- **`judge(s, k)`:**
  - `f = QF.fair(id and tostring(id) or k, id, s.ctx, a.min)`;
  - `v = QF.verdict(a.min, f, QF.defaultRule(), s.ctx, s.vendor[id])`;
  - push to `s.deals` when `v.star == "full"`. The default rule has vendor off, so this is the market rule only, as today.
  - Entry: `{ key, link, name, quality, price, profit = v.profit, market = f.v, source = f.ev }`.
  - The flood rule is unchanged.
  - The `ctx` built at scan start carries `asks`, `sales` and `noScan`.
- **`finish`:** store `db.lvlCheck` (4.3).
- **`/qf stats`** (Data.lua) gains two lines:
  - `items: <n> known (about <kb> KB)`, where kb = Σ(#value + 16) / 1024;
  - `level check (last scan): <n> cached items; replicate level = required level for <a> (<p>%), = item level for <b> (<q>%)`.

---

## 8. Sniper.lua

### 8.1 The query: valid type x slot pairs (ledger 149)

`C.ARMOR_SLOTS` (Blizzard's Mainline armor categories on forever; numeric InventoryType):

| Armor subclass | Valid slots |
|---|---|
| Cloth (1) | 1, 3, 5, 6, 7, 8, 9, 10, 16 (Back) |
| Leather (2), Mail (3), Plate (4) | 1 Head, 3 Shoulder, 5 Chest, 6 Waist, 7 Legs, 8 Feet, 9 Wrist, 10 Hands |
| Generic "Other" (0) | 1, 2 Neck, 11 Finger, 12 Trinket, 23 Off-hand |
| Shield (6) | none (subclass alone) |

`C.armorFilters(types, slots)`:
- **No types:** one `{inv = i}` per ticked slot, any armor type, as today.
- **Each type t:** `picked = slots ∩ ARMOR_SLOTS[t]`.
  - When picked is empty, or equals every valid slot of t, send `{sub = t}` alone ("all valid slots" = the type alone).
  - Otherwise send one `{sub = t, inv = i}` per picked slot.
  - Chest (5) always adds Robe (20).
- Everything ticked comes to at most 41 filters, so delete the 49-filter fallback (`MAX_CLASS_FILTERS`, `check`, the per-row slot check at Sniper.lua:120). The user's Plate search (Plate x 13 slots) now sends one filter, `{classID=4, subClassID=4}`.
- `QF.searchQuery(s)` returns only the query.

### 8.2 Presses: `QuickFlips_Next` and Load more (ledger 147)

`C.nextAction(st, ahOpen, ready, n, now)` returns the first that applies:
1. `"closed"`: AH closed;
2. `"none"`: no rotating search;
3. `"busy"`: throttle not ready;
4. `"wait"`: `st.waiting == "more"` and `now - st.sentAt < 5`;
5. `"more"`: `st.owned and st.current and not st.full`;
6. `"again"`: `st.replaced and st.current`;
7. else `st.i = st.i % n + 1`, returning `"query", st.i`.

`QuickFlips_Next` (one press):

| Action | Sends |
|---|---|
| `more` | 1 `RequestMoreBrowseResults()`; `st.waiting, st.sentAt = "more", GetTime()` |
| `again` | 1 `SendBrowseQuery(QF.searchQuery(st.current))` |
| `query` | 1 `SendBrowseQuery` of the next rotating search; `st.current` = it |
| `closed`, `none`, `busy`, `wait` | nothing |

- For `again` and `query`: `cancelJob()`; record `st.query` (8.3); `st.waiting = "browse"`; `st.sentAt = GetTime()`; `st.replaced = nil`; `st.owned = false` and `st.full = nil` (the new browse is not Snipe's until its UPDATED passes 8.3); `selected` (UI) = that search's index.
- The new search starts empty: `page = 0`, `showLeft = false`, and empty `all`, `byKey`, `byID`, `rows`, `left` and counts. So while its page 1 is on its way, or after it failed, no funnel, more-pages line, state message or row of the last search shows.
- `st.status` = the action, then `fire(QF.onDeals)`.
- A press that sends nothing changes no data.

`QF.loadMore()` (Load more button) sends 1 `RequestMoreBrowseResults` only when the AH is open, the throttle is ready, `st.owned and not st.full` and `st.waiting ~= "more"`. Otherwise it sends nothing and the status is busy.

A row click's item search and buys don't touch browse results, so paging continues after them. The other way round holds too: the item search waits in its own field, `st.itemKey` (8.4), so no press, page or browse event drops it.

### 8.3 Whose browse is it (ownership; no hooks)

- **Recorded query** (when Snipe sends): `st.query = { classes = itemClassFilters, qualities = set of s.qualities, minLevel, maxLevel }`.
- **Row facts:** `QF.factsFor(id, itemKey, info and info.quality)`.
- **`C.fits(q, r)`:**
  - Class filters: some filter must have `classID == r.class`, its `subClassID` nil or `== r.sub`, and its `inventoryType` nil or `== r.inv`. Unknown `r.sub`/`r.inv` pass. An empty filter list fits any class.
  - Quality: `r.q` known and the quality set not empty requires `r.q` in the set.
  - Level: only a **known required level** is checked against `minLevel`/`maxLevel` (when > 0). Item level is never compared with the required-level range: it runs about 5 higher and would mark edge rows foreign.
  - `searchString` and Uncollected can't be checked and are ignored.
- A row set is **Snipe's** when every row fits.

`AUCTION_HOUSE_BROWSE_RESULTS_UPDATED` (no payload; rows from `C_AuctionHouse.GetBrowseResults()`):
- `st.query` set and (`#rows > 0` and all fit, or `#rows == 0` and `st.waiting == "browse"`): **page 1 of the current search**.
  - Set `owned = true`, `replaced = nil`, `waiting = nil`, `page = 1`, `at = GetTime()`, `full = C_AuctionHouse.HasFullBrowseResults()`, `showLeft = false`.
  - Replace `all`/`byKey`/`byID`/`rows`/`left`, start the run's NEW base (8.7) and enqueue every row.
- Otherwise: **foreign**.
  - Set `owned = false`. If `st.current` had rows, or `st.waiting == "browse"`, set `replaced = true` and `waiting = nil` (a later fitting UPDATED is still adopted).
  - Judge nothing; keep the rows on screen; fire `onDeals`.

`AUCTION_HOUSE_BROWSE_RESULTS_ADDED(addedBrowseResults)`:
- Use the payload, as Blizzard's own list does: `tAppendAll` in Blizzard_AuctionHouseBrowseResultsFrame.lua.
- Not `owned`: ignore.
- Owned and every added row fits: `page = page + 1`, `waiting = nil`, `at = GetTime()`, `full = HasFullBrowseResults()`. Merge rows (a repeated ItemKey replaces the earlier entry and is counted once) and enqueue them.
  - An ADDED Snipe didn't request (Blizzard's list scrolled our results) is merged the same way. Harmless: those rows fit.
- Owned but a row doesn't fit: foreign, as above.

**Other events:**
- `AUCTION_HOUSE_BROWSE_FAILURE` / `AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED`: when waiting for browse or more, `waiting = nil` and status `"busy"` (today's rule, extended to `"more"`). A dropped message may also be the row click's item search, so DROPPED also sets `itemKey = nil` (and status `"busy"` when only that was waiting).
- **AH closed:** if `waiting == "browse"` (page 1 still on its way) or `owned and not full`, then `replaced = "closed"`, so the next press runs the current search again; set `owned = false`, `waiting = nil`, `itemKey = nil`, `target = nil`, `status = nil`. The rows stay. A batch being judged (a page, or a re-judge) is not cancelled: judging only reads, so it finishes with the AH closed, its rows are counted and listed, and reopening shows them. Cancelling it would leave rows in `all` that are in neither `rows` nor `left`, and a false "none match" screen.

**Accepted behaviour:** a Blizzard browse whose checkable rows all fit is adopted as Snipe's page 1, and F would page it. That is still one request per press, and those rows fit the search. Builders must not add a hook to prevent it; this check is the design.

### 8.4 Snipe state (`QF.snipe`)

`i`, `current`, `query`, `waiting` (`nil`/`"browse"`/`"more"`: the browse request on its way), `sentAt`, `owned`, `replaced` (`nil`/`true`/`"closed"`), `full`, `page`, `at`, `all`, `byKey`, `byID`, `rows` (listed, sorted), `left` (left-out, sorted by price), `n = { found, match, priced, deals, thin, left = { suffix, nosuffix, own, ilvl, commodity, nobuy } }`, `showLeft`, `prev`, `status`, `opened`, `target`, `itemKey` (the row click's item search on its way, nil when none; kept apart from `waiting`, so a page and a row click can be on their way together and the `waiting` writes in 8.2 and 8.3 never drop it), `tip`.

`QF.snipe.deals` is removed: UI, MarketUI, the tests and the layout preview move to `rows`.

**Row entry** `d`:
- `row = { key = ItemKey string, itemKey, min, qty, own }`;
- `id`, `page`;
- `key = tostring(id)` (the h key, for the Market tab), `name`, `quality`;
- `sfx` (suffix name or nil), `loading`, `left` (reason code or nil);
- `f`, `v`, `st` (= `f.st`), `isNew`, `search`, `uncollected`, `slot`, `req`, `ilvl`.

### 8.5 Judging a row (5 ms slices; ledger 145, 148)

Context: `c = QF.ctx()` once per drain, not per row; `rule = QF.ruleOf(s)`.

1. **Left-out checks**, in order:
   - `row.own` → `"own"`;
   - `row.min <= 0` → `"nobuy"` (not priced);
   - item level outside `[ilvlMin, ilvlMax]` (each when > 0) → `"ilvl"`;
   - `info = C_AuctionHouse.GetItemKeyInfo(k)`; `info and info.isCommodity` → `"commodity"`.
2. **Suffix** (only when `#s.suffixes > 0`):
   - Name known (`info.itemName`): match as today (substring). With `itemSuffix > 0`, learn the suffix and `db.sfxId`.
   - Else `itemSuffix > 0` and `db.sfxId[itemSuffix]` known: match if it equals one of `s.suffixes`.
   - Else `itemSuffix == 0`: `"nosuffix"`.
   - Else undecided: `d.loading = true`. The row stays listed and can't be starred until decided.
   - A failed match is `"suffix"` (with `d.sfx` set) or `"nosuffix"`.
3. **Price** (every row with `min > 0`, left-out or not):
   - `fx = QF.factsFor(id, k, info and info.quality)`;
   - `d.f = QF.fair(tostring(id), id, c, row.min, fx)`;
   - `d.v = QF.verdict(row.min, d.f, rule, c, fx.vendor)`. If `d.loading`, force `star = nil`, `why = "loading"`, `rank = d.f.v and 3 or 4`.
4. **Display fields:**
   - `d.name = info and info.itemName or ((base name from GetItemInfo or "Item " .. id) .. (d.sfx and " " .. d.sfx or ""))`, where `d.sfx` = the id-map name when the id is known;
   - `d.quality = info and info.quality or fx.q`;
   - `d.slot = C_Item.GetItemInventorySlotInfo(fx.inv)` when inv > 0;
   - `d.req, d.ilvl` from `levels(fx)`.
5. **Insert** with `C.insertSorted`: into `st.rows` (`C.rowOrder`) when not left out, else into `st.left` (price ascending).

**Re-judge:**
- Remove the entry from its list first, then enqueue it.
- Triggers:
  - `ITEM_KEY_ITEM_INFO_RECEIVED(itemID)` and `GET_ITEM_INFO_RECEIVED(itemID, success)`: the entries in `st.byID[itemID]`;
  - `QF.onScanDone`: every entry;
  - `QF.onLog` with `post`/`sold`/`expired`/`cancel`: every entry.
- These events only re-read and never send. Batches from re-judges play no sound.

### 8.6 Finishing a drain (counts, NEW, sound, chat)

When the queue empties:
- **Counts:**
  - `n.found = #st.all`;
  - `n.match = #st.rows`;
  - `n.priced` = rows with `f.v`;
  - `n.deals` = rows with `star == "full"`;
  - `n.thin` = rows with `star == "hollow"`;
  - `n.left[reason]` counts.
- `st.status = "done"` if it was a query, more, again or wait status.
- For rows from this batch's UPDATED/ADDED: chat line `tell(d)` for ★ (not ☆) rows that are `isNew` when the search was looked at before, once per ItemKey@price as today. Sound once if any new ★ and `s.sound and opt.sound`.
- `fire(QF.onDeals)`.

### 8.7 NEW across pages

- At page 1, `run.base = st.prev[s.name]` and `run.map = {}`.
- Each page runs `Core.browseDiff(run.base, pageRows)`, merges into `run.map`, and sets `st.prev[s.name] = run.map` at each finish.
- "Looked before" means `run.base ~= nil`.

### 8.8 Item search and arming Buy (`onItem`)

- Arm Buy when the cheapest buyable listing's unit price is ≤ `o.row.min`.
- Or, for a ★/☆ row, when `QF.verdict(unit, o.f, QF.ruleOf(o.search), ctx, vendor).star` is still set.
- Otherwise the status is `"gone"`.
- Market's Ctrl-click pseudo-entry (MarketUI.lua:149) has no `o.f`: compute it with `QF.fair`.
- `QF.snipeDrop(key)` removes a bought ItemKey's row and recounts; UI.lua:773 calls it instead of walking `deals`.

---

## 9. UI.lua: Snipe in today's layout (ledger 146)

### 9.1 Geometry

Panel 560 x 520, unchanged; y is measured down from the panel top. Fonts: Small = 10 px, normal = 12 px.

| Region | Frame | Anchor / size | Font |
|---|---|---|---|
| Saved-search list, New, Edit | unchanged | x 10-150, y 76-446 | as today |
| Funnel line A (replaces `dealTitle`) | FontString, one line, no wrap | TOPLEFT (160, -58), w 390 | GameFontHighlightSmall |
| Funnel line B | FontString | TOPLEFT (160, -72), w 254 | GameFontHighlightSmall |
| Show left-out | UIPanelButtonTemplate, small font objects | TOPRIGHT (-10, -70), 132 x 18 | GameFontNormalSmall |
| More-pages line | FontString | TOPLEFT (160, -92), w 304 when Load more shows, else 390 | GameFontHighlightSmall, coloured |
| Load more | UIPanelButtonTemplate, small font objects | TOPRIGHT (-10, -90), 80 x 18 | GameFontNormalSmall |
| Results table | `makeTable`, 3-line rows | TOPLEFT (156, -110) to TOPRIGHT (-10, -110). Header 20 + 8 rows x 38 + 3 = 327, bottom y 437 | |
| Status line | FontString | BOTTOMLEFT (14, 58), w 330 | GameFontHighlightSmall (was 12 px) |
| Key hint | unchanged | BOTTOMLEFT (14, 45) | |
| Next button | UIPanelButtonTemplate, fixed 200 x 22 (no FitToText), small font objects; its font string w 184, no wrap | BOTTOMRIGHT (-10, 46) | GameFontNormalSmall |
| Buy | unchanged (OnClick byte-identical) | full width, bottom 10 | |

Columns, packed from the right with 4 px gaps (row width 388):

| Column | Width |
|---|---|
| Item | the rest |
| Price | 82 |
| Fair value | 60 |
| % of fair | 50 |
| Profit | 88 |

The right cells take 300 px, which leaves 60 px for the line-2 meta. Header labels: "Item", "Price", "Fair value", "% of fair", "Profit". The 50 px cell keeps "% of fair" (about 50 px) off "Fair value".

**`makeTable` options** (other tables unchanged):
- **`t.why = true`:** three-line rows.
  - Name and tags at +12 from the row centre.
  - Meta and cells at 0.
  - A new `r.why` FontString (GameFontDisableSmall) at -12, from `left` to -4 (356 px).
  - With 38 px rows the lines span y 1-13 / 14-24 / 26-36.
- **`t.note = true`:**
  - `box.note`: GameFontHighlightSmall, word wrap, TOPLEFT (8, -head-4) and TOPRIGHT (-8, …) (378 px).
  - The refresh sets `box.noteH = shown and ceil(note:GetStringHeight()) + 8 or 0`.
  - Rows lay out from `head + box.noteH`, and `fits()` uses `room - box.noteH`. Rows that don't fit stay hidden; the existing check does that.
- **`t.tip(item, rowFrame)`:** the second argument is new.

### 9.2 Row content

Atlas markup (both atlases are used by Blizzard's forever AH UI):

```lua
STAR   = "|A:auctionhouse-icon-favorite:12:12|a"
HOLLOW = "|A:auctionhouse-icon-favorite-off:12:12|a"
```

- **Line 1:**
  - The quality-coloured name, prefixed with `STAR .. " "` for ★ and `HOLLOW .. " "` for ☆.
  - Tags right: TRAP (as today), NEW, VENDOR, UNCOLLECTED, and grey `"page n"` when `d.page == st.page and st.page > 1`.
- **Line 2:**
  - Meta: `"ilvl 55"`, plus `" ×3"` when qty > 1.
  - Cells:
    - Price: `cash(min)`;
    - Fair: `cash(f.v)`, or grey `"-"`;
    - %: `v.pct .. "%"`, or empty;
    - Profit: `signed(v.sort)` for ranks 1-2 and `signed(v.profit)` for rank 3, else empty.
- **Line 3:** prefix `(slot .. " · ")` and `("Req. " .. req .. " · ")` when known, then:

| Case | Text |
|---|---|
| loading | `Loading name...` |
| ★ vendor flip, no fair value | `Vendor flip: sells to a vendor for <cash(vendor)>` |
| ★ | `<ev> evidence: <QF.fairSources(f)>`, e.g. `Some evidence: 4 similar items, 3 listings` |
| ☆ | `Thin evidence (<QF.fairSources(f)>): ☆ only`, with HOLLOW for ☆ |
| above | `Above fair value` |
| limit | `<pct>% of fair: over your <maxPct x 100>% limit` |
| profit | `Profit <"-" if negative><cash(abs)> is under your <cash(minProfit)> minimum` |
| evidence | `<ev> evidence: your minimum is <minEv>` |
| noprice | `QF.fairWhy(f)` |
| left: suffix | `Other suffix: <sfx>`; `Other suffix` when unknown |
| left: nosuffix | `No suffix` |
| left: own | `Your own listing` |
| left: ilvl | `Item level <n> is outside <ilvlMin>-<ilvlMax>` (`any` for 0) |
| left: commodity | `Stackable: buy it in Blizzard's Auction House` |
| left: nobuy | `No buyout price` |

- The Lofty row, line 3: `Legs · Req. 50 · Some evidence: 4 similar items, 3 listings` (59 chars, about 325 px).
- A click on any row (listed or left-out) runs `QF.openDeal(d)`. The right-click (Market tab) and the tooltip are kept.

### 9.3 Funnel (two lines; counts cover every page loaded)

- `num()` adds thousands separators (`1,183`).
- **Line A:**
  - not full: `<found>+ found (cheapest first, page <page>) > <match> match your filters`;
  - full, one page: `<found> found (all pages) > <match> match your filters`;
  - full, more pages: `<found> found (all <page> pages) > <match> match your filters`.
- **Line B:** `> <priced> have a fair value > <deals> deal(s)`, plus ` +<thin> ☆ thin` when thin > 0 (☆ = HOLLOW).
- Both lines are empty before the first page of a search.
- Examples:
  - P = 500: `500+ found (cheapest first, page 1) > 63 match your filters` / `> 59 have a fair value > 4 deals +1 ☆ thin`;
  - after page 2: `1,000+ found (cheapest first, page 2) > …`;
  - complete: `1,183 found (all 3 pages) > …`.
- Worst realistic widths: A has 64 chars, about 352 of 390 px; B has 49 chars, about 270 px. Longer cases end in "..." in game.

### 9.4 More-pages line, Load more, Show left-out

KEY = `GetBindingKey("QUICKFLIPS_NEXT")`, or `"Next"`. AMBER = `|cffe8b45a`.

| State | More-pages line | Load more |
|---|---|---|
| owned and not full | AMBER `More <name> listings on the server: press <KEY> for page <page+1>` | shown; enabled unless waiting for more |
| replaced = true | AMBER `Results were replaced by another search: <KEY> runs <name> again` | hidden |
| replaced = "closed" | AMBER `The Auction House was closed: <KEY> runs <name> again` | hidden |
| full, page ≥ 2 | GREY `All <page> pages loaded` | hidden |
| full, page 1 | GREY `All listings loaded` | hidden |
| no page yet | empty | hidden |

**Show left-out:**
- Label: `Show left-out (<n left>)`; while showing left-out, `Show matches (<match>)`.
- Shown when the left-out count > 0 or while showing left-out.
- A click toggles `st.showLeft` and sends nothing. The table then lists `st.left` with its line-3 reasons and no note.

### 9.5 State messages (in `box.note`; the table lists rows below it)

Choose the first that applies (none while showing left-out):

1. **Before any search this session** (`st.current` nil):
   - `Press <KEY> or click Next to search <first rotating search>.`
   - With no key bound: `Click Next to search <name>.`
   - With no rotating search: `Make a saved search with New, then press Next.`
   - Design 4.1 says "or click Plate": there are no chips in phase 1.
2. **Waiting for page 1 with no rows:** no message; the status says "searching…".
3. **A. 0 found:** `The Auction House has no listings for this search right now. It asked for: <summary>. <suggestion>`
   - Summary:
     - types: `C_Item.GetItemSubClassInfo(4, sub) .. " armor"` per armor type, joined; plain Armor gives `armor`; other classes give `weapons`, `recipes`, `miscellaneous`;
     - `required level a-b` (or `a+`; omitted when 0);
     - qualities `Uncommon, Rare, Epic`;
     - `name has "<text>"`.
   - Suggestion: `Try a wider level range` when a level is set, plus ` or <next lower quality> quality` when the lowest ticked quality is above Uncommon, then `.`. With neither: `Try a wider search.`
   - Design example: `… It asked for: Plate armor, required level 58-60, Epic. Try a wider level range or Rare quality.`
4. **B. Found, none match:**
   - With a suffix filter, more pages: `None of the first <found> cheapest ends in <SFX>: <list>. More are on the server: press <KEY> for page <page+1>.` The last sentence shows only while Snipe owns the browse (`owned and not full`, as the more-pages line); after a foreign browse or an AH close the press runs the search again, so it is left out.
   - With a suffix filter, complete: `None of the <found> listings (all pages) ends in <SFX>: <list>.`
   - Without a suffix filter: `None of the first <found> cheapest match your filters: <list>.` / `None of the <found> listings (all pages) match your filters: <list>.`
   - SFX:
     - 1 suffix: `"of the Bear"`;
     - 2-3: `"a", "b" or "c"`;
     - 4+: `any of your <n> suffixes`.
   - List: nonzero counts in this order, joined with ", ":
     - `<n> have other suffixes` (1: `1 has another suffix`);
     - `<n> none`;
     - `<n> are yours` (1: `1 is yours`);
     - `<n> are outside your item levels`;
     - `<n> are stackable`;
     - `<n> have no buyout`.
   - Design example: `None of the first 500 cheapest ends in "of the Bear": 431 have other suffixes, 63 none, 6 are yours. More are on the server: press F for page 2.`
5. **C. No prices** (`ctx.noScan`): exactly `QuickFlips prices items from a full scan of the Auction House, and you haven't scanned yet. Scan now: about a minute, once every 15 minutes.` Rows still list, each with `No price · no scan yet`. The header Scan button is the action.
6. **D. Priced, no ★ deals** (☆ allowed): `No ★ deals right now.`, then:
   - **Closest:** ` Closest: <name> at <pct>% of fair value (<why>).` It uses the rank-3 row with the lowest pct. why is one of:
     - `your limit is <maxPct>%`;
     - `profit <cash>, your minimum is <cash>`;
     - `above fair value`;
     - `name still loading`.
   - **Thin:** for the first ☆ row, ` <name> is a ☆ thin deal at <pct>%: only <QF.fairSources(f)> back its fair value.` ("backs" when the only source is 1 sale).
   - **More pages:** ` This is page <page> of the cheapest: press <KEY> for page <page+1>.` Only while Snipe owns the browse (`owned and not full`), as in B.
   - With no priced row at all: `No ★ deals right now: none of these <match> listings has a fair value yet.`
   - ★/☆ are the atlases.
   - Design example: `No ★ deals right now. Closest: Templar Crown of the Defender at 86% of fair value (your limit is 70%). High Chief's Legguards of the Defender is a ☆ thin deal at 50%: only 4 similar items back its fair value.`

### 9.6 Status line and Next label (set in `tick`, every second, and from `refresh`)

**Status line:**
- The tied-up prefix works as today.
- Then by `st.status`:

| Status | Text |
|---|---|
| closed | `AH closed` |
| busy | `busy, press again` |
| none | `no saved searches yet` |
| query, again | `searching <name>...` |
| more, wait | `loading page <page+1>...` |
| opening | `loading listing...` |
| target | `listing ready` |
| nolisting | `no buyable listing` |
| gone | `price went up since the search` |
| replaced | `results replaced by another search` |

- Else, with `page > 0`: `<name> · page <page> loaded · <age> ago`, or `<name> · all listings loaded · …` / `all <page> pages loaded · …`. Age: `<s> s` under 60, else `<m> min`.
- Else, with a current search (sent, but its page 1 never came: the AH closed): `<name> · no results yet`.
- Else: `No search yet`.

**Next label:**
- `Next page · <name> page <page+1>` while owned and not full;
- `Search again · <name>` while replaced;
- else `Next search · <next rotating name>`, or `Next search`;
- plus ` (<key>)` when bound.

The search list's meta (fillSearch) reads `plural(st.n.deals, "deal")` for the current search.

### 9.7 Row tooltip and item tooltip

`dealTip(d, r)` sets `QF.snipe.tip = { r = r, d = d }`, then calls `GameTooltip:SetItemKey(...)` as today.

The QuickFlips block in the tooltip processor:

| Line | Shown when |
|---|---|
| `Fair value` = `money(f.v) .. " · " .. f.ev`, plus the trend text as today | `f.v` |
| `Based on` = `QF.fairSources(f, true)` | `f.v` |
| `Listed · sell-through` | unchanged |
| `Good buy up to` = `money(goodBuy)` | > 0 |
| Your flips, Last buy / sell, Open lots, TRAP | unchanged |

- Removed lines: `Market value (src)` and `Max buy (30% return)`.
- With the Snipe row's price and search rule, the Lofty tooltip reads `Fair value 69900c · Some` and `Good buy up to 48900c` (mock money format). The row shows the same fair value.

### 9.8 Editor greying (ledger 149)

- `gateArmor()`:
  - `on` = Armor ticked; `types` = the ticked type subclasses;
  - type boxes are enabled when `on`;
  - a slot box is enabled when `on and (#types == 0 or some ticked t has the slot in ARMOR_SLOTS[t])`;
  - when `on` and a slot is not enabled, it is also unchecked, so it is never saved. Greying because Armor is off keeps the ticks, as today.
- Each type box's `OnClick` calls `gateArmor` as well. Clicks still send nothing.
- Opening the user's old Plate search shows Neck, Back, Finger, Trinket and Off-hand greyed and unchecked; Save drops them. Ticking Cloth enables Back.
- The "can't be Plate" amber note and the "second search" popover are phase 2b.

---

## 10. Every Snipe control after phase 1, and what one press sends

| Control (input) | Sends |
|---|---|
| Next button or key binding (`QuickFlips_Next`) | 1 `RequestMoreBrowseResults` while Snipe owns the last browse and it isn't complete; else 1 `SendBrowseQuery` (the current search from page 1 after "replaced"/"closed", else the next rotating search). Nothing when the AH is closed, the throttle is busy, there are no searches, or a page was asked for under 5 s ago. |
| Load more (shown only while owned and not complete) | 1 `RequestMoreBrowseResults` (same guards) |
| Show left-out / Show matches | nothing |
| Result row click (listed or left-out) | 1 `SendSearchQuery` (that ItemKey) |
| Result row right-click (Market tab), row hover (tooltip) | nothing |
| Buy | 1 `PlaceBid` (P13, unchanged) |
| Saved-search list row click | nothing (selects for Edit) |
| New, Edit, editor Save / Cancel / Delete / checkboxes / inputs / suffix picker | nothing |
| Scan (header) | 1 `ReplicateItems` (refused within 900 s) |
| `/qf scan` typed | 1 `ReplicateItems` (same checks) |
| Every other `/qf` command, tabs | nothing |

**Events** never send:
- `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED` / `_ADDED`, `AUCTION_HOUSE_BROWSE_FAILURE`, `AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED`;
- `ITEM_SEARCH_RESULTS_UPDATED` / `_ADDED`, `ITEM_KEY_ITEM_INFO_RECEIVED`, `GET_ITEM_INFO_RECEIVED`;
- `REPLICATE_ITEM_LIST_UPDATE`, AH show and close.

Timers, `OnUpdate` (judge slices, scan slices) and `OnShow` never send either.

---

## 11. Keymap fix (ledger 150)

- Data.lua's `ITEM_SEARCH_RESULTS_UPDATED` writes `db.keymap` only when the searched ItemKey is specific: `itemLevel > 0 or itemSuffix > 0 or battlePetSpeciesID > 0`. A generic `id:0:0:0` search returns every suffix, and its first row taught a random suffix (R9).
- `ADDON_LOADED` deletes existing keymap entries whose ItemKey string matches `^%d+:0:0:0$`.
- The keymap still serves the ledger's links and `QF.itemKeyOf`.

---

## 12. Tests (ledger 151)

### 12.1 Fixture `tests/fixtures/plate_items.lua` (design 7 step 0, option 2)

- A Lua chunk returning a table. Header comment: hand-built from one evening of scans (server days 20782-20783); base item names, item levels and all-suffix cheapest / median / listings at the last scan; no player names; `est = true` marks a required level estimated as item level - 5.
- Every item has `class = 4, sub = 4, q = 2`.
- `h` is the repo codec `d:min:med:n:s:early:late:new`, with zeros after n.
- `exact` is the traded suffix variant listed at the last scan, as `{ suffix name, price, listings }`.
- Items without ilvl have unknown levels, and the replay leaves them out.

Fixed fields:
- `today = 20783`;
- `suffixIds = { [14328] = "of the Physician", [14332] = "of the Champion", [14333] = "of the Defender", [14334] = "of the Knight" }` (real browse ids);
- `seen` = these 44 suffixes, A-Z: of Agility, of Arcane Protection, of Arcane Wrath, of Concentration, of Defense, of Eluding, of Fiery Wrath, of Fire Protection, of Frost Protection, of Frozen Wrath, of Healing, of Holy Wrath, of Intellect, of Magic, of Nature Protection, of Nature's Wrath, of Power, of Regeneration, of Shadow Protection, of Shadow Wrath, of Spirit, of Stamina, of Strength, of the Bandit, of the Bear, of the Beast, of the Boar, of the Champion, of the Channeler, of the Defender, of the Eagle, of the Elder, of the Falcon, of the Gorilla, of the Hierophant, of the Knight, of the Monkey, of the Owl, of the Physician, of the Prophet, of the Sorcerer, of the Tiger, of the Whale, of the Wolf;
- `inject = { id = 14928, ilvl = 55, suffix = 14333, price = 26969 }` (Lofty Legguards of the Defender, listed after the scan).

`h` is day 20783 unless two days are shown.

| id | name | inv | ilvl | req | vendor | h (min:med:n) | exact |
|---|---|---|---|---|---|---|---|
| 14948 | Bloodforged Chestpiece | 5 | 51 | 46 est | | 40000:40000:3 | |
| 14952 | Bloodforged Helmet | 1 | 50 | 45 est | | 17000:17000:5 | of the Knight, 50000, 1 |
| 10379 | Commander's Helm | 1 | 61 | 56 est | | 29800:85100:8 | of the Champion, 67800, 1 |
| 10382 | Commander's Leggings | 7 | 62 | 57 est | | 20782:27500:70999:9 ; 20783:27500:125000:5 | of the Champion, 56000, 1 |
| 10383 | Commander's Pauldrons | 3 | 61 | 56 est | | 29900:47100:6 | of the Champion, 55200, 2 |
| 10377 | Commander's Vambraces | 9 | 59 | 54 est | | 21000:29400:17 | of the Champion, 29400, 4 |
| 9971 | Embossed Plate Pauldrons | 3 | - | - | | 6299:20000:49 | of the Champion, 15000, 4 |
| 10275 | Emerald Breastplate | 5 | 60 | 55 est | | 20782:19900:31050:6 ; 20783:21150:56000:13 | |
| 10277 | Emerald Gauntlets | 10 | 57 | 52 est | | 18800:68800:24 | of the Champion, 21500, 1 |
| 10278 | Emerald Girdle | 6 | 55 | 50 est | | 19000:50700:6 | of the Knight, 76200, 1 |
| 10280 | Emerald Legplates | 7 | 59 | 54 est | | 21900:112500:14 | |
| 10281 | Emerald Pauldrons | 3 | 58 | 53 est | | 19900:20000:7 | of the Champion, 78900, 1 |
| 14981 | Exalted Epaulets | 3 | 62 | 57 est | | (none) | |
| 14977 | Exalted Girdle | 6 | 60 | 55 est | | 29800:89800:2 | of the Champion, 29800, 1 |
| 14971 | Glorious Shoulder Pads | 3 | 57 | 52 est | | 23000:29700:7 | |
| 10087 | Gothic Plate Gauntlets | 10 | - | - | | 8400:16500:34 | of the Champion, 15200, 1 |
| 10091 | Gothic Plate Leggings | 7 | 47 | 42 est | | 9999:36400:16 | |
| 10244 | Heavy Lamellar Leggings | 7 | 54 | 49 est | | 44000:50000:1 | |
| 10245 | Heavy Lamellar Pauldrons | 3 | 53 | 48 est | | 18000:30200:18 | of the Champion, 18000, 1 |
| 14931 | Heroic Armor | 5 | 62 | 57 est | | (none) | |
| 14933 | Heroic Gauntlets | 10 | - | - | | 17700:80000:1 | |
| 14934 | Heroic Girdle | 6 | - | - | | 19900:22900:14 | |
| 14937 | Heroic Pauldrons | 3 | 59 | 54 est | | 30000:30000:1 | |
| 14935 | Heroic Skullcap | 1 | 60 | 55 est | | 30000:30000:1 | |
| 14961 | High Chief's Crown | 1 | 55 | 50 est | | 24700:40000:3 | |
| 14959 | High Chief's Gauntlets | 10 | - | - | | 15000:15000:5 | |
| 14962 | High Chief's Legguards | 7 | 54 | 49 est | | 35000:100000:1 | of the Champion, 35000, 1 |
| 14963 | High Chief's Pauldrons | 3 | 53 | 48 est | | 13000:13700:2 | |
| 10386 | Hyperion Gauntlets | 10 | 62 | 57 est | | 59900:59900:2 | |
| 10387 | Hyperion Girdle | 6 | 61 | 56 est | | 29900:49900:21 | of the Champion, 29900, 2 |
| 10391 | Hyperion Vambraces | 9 | 60 | 55 est | | 20000:51500:11 | of the Champion, 20000, 2 |
| 14915 | Jade Breastplate | 5 | 53 | 48 est | | 24000:36900:5 | of the Champion, 24000, 1 |
| 14919 | Jade Circlet | 1 | - | - | | 12200:12200:2 | |
| 14925 | Lofty Helm | 1 | 57 | 52 est | | 19000:37000:2 | |
| 14928 | Lofty Legguards | 7 | 55 | 50 | 12670 | 20782:24500:62100:3 ; 20783:62100:64500:3 | `listed` = of Magic 62100, of the Champion 64500, of the Beast 70000 |
| 14929 | Lofty Shoulder Pads | 3 | 54 | 49 est | | 18500:23500:2 | |
| 10208 | Overlord's Legplates | 7 | 50 | 45 est | | 12400:33000:15 | of the Champion, 12500, 1 |
| 10209 | Overlord's Spaulders | 3 | 50 | 45 est | | 9288:54800:10 | of the Defender, 9288, 1 |
| 10131 | Revenant Boots | 8 | 50 | 45 est | | 12200:45300:19 | of the Champion, 12200, 1 |
| 10128 | Revenant Chestplate | 5 | 54 | 49 est | | 26600:64200:6 | |
| 10129 | Revenant Gauntlets | 10 | 50 | 45 est | | 8899:50000:17 | |
| 10130 | Revenant Girdle | 6 | 50 | 45 est | | 8999:21700:10 | of the Champion, 9212, 2 |
| 10132 | Revenant Helmet | 1 | 51 | 46 est | | 12400:12500:11 | |
| 10133 | Revenant Leggings | 7 | 52 | 47 est | | 25500:79900:4 | of the Champion, 79900, 2 |
| 10134 | Revenant Shoulders | 3 | 51 | 46 est | | 11500:26000:10 | of the Knight, 67100, 3 |
| 10168 | Templar Crown | 1 | 56 | 51 est | | 34400:39900:7 | of the Champion, 39900, 2 |
| 10165 | Templar Gauntlets | 10 | - | - | | 11500:29900:5 | |
| 10169 | Templar Legplates | 7 | 57 | 52 est | | 18700:70000:6 | |
| 10170 | Templar Pauldrons | 3 | 56 | 51 est | | 25000:70000:5 | of the Champion, 28500, 2 |
| 14942 | Warbringer's Gauntlets | 10 | - | - | | 4500:14500:19 | of the Champion, 13000, 3 |

Lofty's req 50 and ilvl 55 are real; its vendor price comes from its logged 8 h deposit of 2,534. Class and subclass follow the item sets, all classic plate sets; a later real-scan fixture supersedes them.

### 12.2 Replay row generator (in the test, documented in a comment)

1. **Which items:** fixture items with known `req` in 45-60 (estimates count; this stands in for the server's filter) and an `h` record on day 20783.
2. **Lofty:** its three `listed` rows plus the `inject` row.
3. **Every other item** (newest record min, med, n):
   - if `exact`, one row `{ suffix id of exact[1], price exact[2], qty exact[3] }`;
   - then `k = n - (exact and exact[3] or 0)` filler rows with qty 1. Filler j takes the j-th name of `seen` minus the 4 Plate suffixes (40 names, A-Z).
   - Filler 1 is priced `min` unless exact's price equals min, else `med`; every later filler is priced `med`.
4. **Suffix ids:**
   - real ids for the 4 Plate suffixes;
   - `14400 + (index in that 40-name list)` for fillers, marked synthetic.
   - The test seeds `db.sfxId` with all of them; that map is learned in game across sessions.
5. **ItemKey:** `{ itemID, itemLevel = ilvl, itemSuffix = id, battlePetSpeciesID = 0 }`. `minPrice` is the price, `totalQuantity` the qty, `containsOwnerItem = false`.
6. **Sort:** price ascending, then itemID, then suffix id (assumed tie order; open check 1). Cut into pages of P.

### 12.3 Where and how (glue_integration_test.lua; real TOC files, mocked AH)

- Put the replay tests after the market tests and before the final audit. Replace the old "fix 1" test, which tested the deleted inference path.
- Set `W.time` to day 20783 at noon for these tests, and restore it after.
- **Mock additions:**
  - `RequestMoreBrowseResults = query("RequestMoreBrowseResults")`, so it is counted against the press rule;
  - `HasFullBrowseResults = function() return W.full end`;
  - `C_Item.GetItemInventoryTypeByID` and `C_Item.GetItemInventorySlotInfo` (inv → English slot name);
  - `GetItemInfoInstant`: fixture items return class 4 and subclass 4 at returns 6-7;
  - `GetItemInfo` returns `name, nil, 2, ilvl, req, "", "", 1, "", 0, vendor` for cached ids and nil for uncached ones;
  - `GetItemKeyInfo(k)` returns `{ itemName = base .. " " .. suffixName(k.itemSuffix), quality = 2, isCommodity = false, isEquipment = true }` when cached, else nil.
- **State:**
  - `db.items` from the fixture via `Core.itemEncode`, with `lvl = req` (or `ilvl`, per variant) and `vendor`;
  - `db.h.F` = fixture `h` (plain itemID keys);
  - `db.sfxId` seeded;
  - `db.lvlCheck = { n = 100, req = 100, ilvl = 0 }` (mode req), or `{ n = 100, req = 0, ilvl = 100 }` (mode ilvl);
  - no log and no open posts;
  - re-run `ADDON_LOADED`'s facts and groups build, or the test helper the build exposes, so `groups` matches the fixture.
- **Searches:**
  - `Plate`: the user's search: Armor + `{sub 4}` + slots 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12, 23; qualities 2-4; level 45-60; ilvl 0-400; maxPct 0.7; minProfit 10,000; vendor on; sound on; rotate; the 4 suffixes.
  - `Mail legs`: Armor + `{sub 3, inv 7}`, level 40-60, rotate.
- **Driver**, for one press:
  - `pressBinding(bindingBody)`;
  - if that press's call was `SendBrowseQuery` for Plate, set `W.browse` = page 1 and `W.full = (#pages == 1)`, then fire UPDATED; for any other search, serve 0 rows with `W.full = true`;
  - if it was `RequestMoreBrowseResults`, set `W.full = (k + 1 == #pages)` and fire `AUCTION_HOUSE_BROWSE_RESULTS_ADDED` with page k+1 as payload;
  - `tick()` until no OnUpdate remains (5 ms slices advance `W.ms`; give the judge mock row cost so it really yields).

### 12.4 The paging replay (P = 500, 250, 100; warm cache)

- **Reference:** the ★/☆ ItemKey set judged on all rows as one page.
- **Each P:** fresh AH close/open; press through until the press after the last page.
- **Assertions:**
  1. Press 1 sends exactly 1 `SendBrowseQuery` for Plate; its filters equal `{ {classID=4, subClassID=4} }`.
  2. Each later press, until the server is complete, sends exactly 1 `RequestMoreBrowseResults` and nothing else.
  3. The press after the last page sends 1 `SendBrowseQuery` for Mail legs.
  4. After every press before the last, line A matches `^<n x P with separators>%+ found %(cheapest first, page n%) > `. The more-pages line holds `More Plate listings on the server: press Next for page n+1` (no key bound in the mock), and Load more is shown.
  5. After the last page, line A reads `<N> found (all pages)` (one page) or `<N> found (all <k> pages)`; the more-pages line reads `All listings loaded` or `All <k> pages loaded`; Load more is hidden; the Next label reads `Next search · Mail legs`.
  6. After the last page, the listed ★/☆ set equals the reference: no deal lost to paging.
  7. `found` always equals the rows served so far: what `#C_AuctionHouse.GetBrowseResults()` prints in game.
  8. Lofty is ★ on the press the report names.
  9. Zero `violations`.
- **Printed report** (copied into the phase 1 verification), per P:
  - N, pages, presses;
  - Lofty's page, press, list position and star;
  - every ★/☆ with the press it first appears and its list position;
  - how many sit past page 1;
  - the coverage line `priced <a> of <b> suffix-matching rows (<p>%)`. Printed only; the ≥ 90% assertion waits for the real-scan fixture.

**Expected** (hand-computed from these rules; if the build differs, find out why before accepting):

| P | Pages | Lofty | Deals past page 1 |
|---|---|---|---|
| 500 | 1 | row 63: page 1, press 1, ★ | 0 |
| 250 | 2 | row 63: page 1, press 1, ★ | 0 |
| 100 | 3 | row 63: page 1, press 1, ★ | 2 (☆ High Chief's Legguards of the Champion, row 122; ☆ Commander's Leggings of the Champion, row 231) |

- Totals: N = 299 rows; 24 match the Plate suffixes; 23 priced (95.8%); 9 ★ and 3 ☆.
- The 9 ★: Revenant Girdle of the Champion 9,212; Overlord's Spaulders of the Defender 9,288; Revenant Boots of the Champion 12,200; Overlord's Legplates of the Champion 12,500; Hyperion Vambraces of the Champion 20,000; Emerald Gauntlets of the Champion 21,500; Lofty Legguards of the Defender 26,969; Templar Pauldrons of the Champion 28,500; Hyperion Girdle of the Champion 29,900.
- The 3 ☆: Jade Breastplate of the Champion; High Chief's Legguards of the Champion; Commander's Leggings of the Champion.
- The one unpriced match: Exalted Girdle of the Champion, `No price: 1 similar item, 1 listing`. Its own count is 2 - 1 because the min equals its price.

### 12.5 The Lofty assertion

For the entry with ItemKey `14928:55:14333:0`, warm and both cold variants:
- `f.v == 69900`, `f.wm == 4`, `f.wo == 3`, `f.ws == 0`, `f.w == 7`, `f.ev == "Some"`, `not f.vary`;
- `v.pct == 39`, `v.band == "Very low"`, `v.profit == 36902` (lost deposit 2,534), `v.star == "full"`, `v.rank == 1`;
- rendered row:
  - cells `26969c`, `69900c`, `39%`, `+36902c`;
  - line 3 `Legs · Req. 50 · Some evidence: 4 similar items, 3 listings` (in ilvl mode `Legs · Some evidence: 4 similar items, 3 listings`);
- its tooltip shows `Fair value` `69900c · Some`, `Based on` `4 similar items (req. 47-53), 3 listings at your last scan` (ilvl mode `(ilvl 52-58)`), and `Good buy up to 48900c`;
- the chat line names it with `39% of fair value`.

### 12.6 Cold cache

The same replay for P = 500, 250 and 100, run twice: mode `req` (fixture `lvl = req`) and mode `ilvl` (fixture `lvl = ilvl`).
- Uncached are the itemIDs with **itemID mod 5 = 2, 3 or 4**:
  - `GetItemInfo` returns nil;
  - `GetItemKeyInfo` returns nil (names unknown);
  - their `db.items` entries keep class, sub, inv, q, lvl and vendor, with no req and no ilvl.
- Lofty (14928) and its four neighbours are all uncached: Templar Legplates 10169, Revenant Leggings 10133, Heavy Lamellar Leggings 10244, High Chief's Legguards 14962. So the fallback is what stars Lofty.
- **Assert:**
  - Lofty as in 12.5. Its suffix is decided by id 14333; its name reads `Item 14928 of the Defender` until info arrives.
  - The coverage line is printed.
  - Then set the uncached infos, fire `ITEM_KEY_ITEM_INFO_RECEIVED(14928)`, tick: Lofty's name becomes `Lofty Legguards of the Defender`, its values are unchanged, and no request is sent.
  - A row with an unknown suffix id and no name is listed with `Loading name...`. After its info arrives as `of the Bear`, it moves to left-out `suffix`, with no request.

### 12.7 Other glue tests

**glue_integration_test.lua:**
- Foreign browse. After Plate page 1 at P = 100, fire UPDATED with two Cloth rows: 14258 Bloodwoven Cord (class 4, sub 1, inv 6) and 15392 Jadefire Cloak (sub 1, inv 16). Assert:
  - rows and counts unchanged;
  - Load more hidden;
  - the more-pages line `Results were replaced by another search: Next runs Plate again`;
  - the Next label `Search again · Plate`;
  - the next press sends 1 `SendBrowseQuery` (Plate), not `RequestMore`;
  - an ADDED with Plate rows while not owned is ignored.
- AH close mid-paging gives `replaced = "closed"` and that line; after reopening, the next press re-runs Plate.
- AH close mid-judge: a complete page of 299 closed after 3 judge slices is judged to the end (every row in `rows` or `left`); after reopening, funnel A/B, `All listings loaded`, no message, `Next search · Mail legs`, Lofty as in 12.5. The same for page 1 of 100 of an incomplete browse, with the "closed" line, `Search again · Plate` and one `SendBrowseQuery` on the next press; and for Lofty's cold re-judge when the AH closes before it runs.
- Rule 2 while paging: with Snipe owning page 1 of an incomplete browse, every event any file registers (then the AH close), `advance` past timers, the tickers, OnUpdate and a panel hide/show send no `SendBrowseQuery`, `RequestMoreBrowseResults` or `SendSearchQuery`. The replay advances timers and runs the tickers after every press.
- A foreign Plate browse at required level 42 (under 45-60) is not adopted. A rescan that updates two of Lofty's similar items keeps 4 similar items and 69900.
- An unrequested ADDED while owned is merged as the next page.
- One request per press across every replay (`violations == 0`; the harness flags "twice in one press").
- The existing "events, timers, tickers and OnUpdate never send" test, extended to ADDED, `ITEM_KEY_ITEM_INFO_RECEIVED` and `GET_ITEM_INFO_RECEIVED`.
- Scan fills `db.items` with no extra request, and the fill runs inside the existing 5 ms slices.

**glue_sniper_ui_test.lua:**
- Restub `QF.fair` / `QF.verdict` / `QF.ctx` / `QF.factsFor` in place of `dealFor` / `marketKeyFor`.
- Keep the Buy tests (OnClick shape: exact source string, set once, one PlaceBid). They are the **Buy OnClick identity** check.
- New:
  - listing with reasons;
  - order (★ by profit, ☆, pct, no price);
  - left-out counts and the Show left-out toggle (sends nothing);
  - funnel lines;
  - messages A, B (1 suffix, 4 suffixes, complete and more), C, D (closest + thin + more) and before-search;
  - more-pages line variants;
  - Next label variants;
  - Load more visibility and its one request;
  - `nextAction` "wait" for 5 s;
  - suffix by id; R6 re-judge;
  - query valid pairs (Plate x 13 slots → 1 filter; Plate legs+feet → 2; Cloth + Back; Shield alone; no types + Chest → Robe; everything ticked ≤ 41);
  - editor greying and save (old Plate search drops Neck, Back, Finger, Trinket, Off-hand; Cloth enables Back; Armor off keeps ticks);
  - refreshes create no frames, font strings or textures;
  - "nothing touches AuctionHouseFrame, only allowed globals".
- Remove the 49-cap and FIX1 tests.

**glue_data_scan_test.lua:**
- `items` fill and merge;
- `lvlCheck` counts and both `/qf stats` lines;
- `sfxId` from item searches, generic results and keymap seeds;
- keymap: no learning from `id:0:0:0`, and the login cleanup;
- `QF.market` returns fair value, evidence word, weight and the itemID history;
- tooltip lines (9.7);
- memo wipe on scan done and on post/sold logs;
- the `noScan` flag.

**glue_mail_test / glue_ledger_ui_test / glue_sell_test:** update the "Market" strings (6.4). The ledger flip carries `ask`/`key`.
- glue_mail_test runs the real ledger into fair value: a post's unit ask reaches `QF.ledger().asks`, `QF.ctx()` and `QF.fair` (listings less the post, the ask-median day skipped, a similar item at its own ask left out; all back after a cancel); `sales` keep the last 14 days, the 10 newest, newest last.

### 12.8 Pure tests (run.lua: core_test, ledger_test, ideas_test)

- **core_test:**
  - `itemEncode`/`itemDecode` round trip (empty fields);
  - `simGroup` (Robe → Chest, weapons inv 0, nil for recipes);
  - `near` (req both / ilvl fallback / mixed / unknown);
  - `usual` (3-day window, ask-median day skipped);
  - `ownLayer` (Lofty 63,300 / n 3 / w 3; min == price gives n 2 and w 0; asks subtract and skip; cap 10);
  - `fair`:
    - Lofty 69,900 / 7 / Some;
    - 15 similar only → Some; 10 own + 5 similar → Solid;
    - Thin at 4 (High Chief's) → ☆;
    - none;
    - vary: Solid → Some, Thin → none with `why = "vary"`;
    - a scan sale under half dropped; 6 sales weigh 15;
  - `band` at 50 / 80 / 110 / 150;
  - `profit` (Lofty 36,902; str 0.2 → 2 lost deposits; str 1 → none);
  - `goodBuy` (Lofty 48,900);
  - `verdict` (★, ☆, limit, profit, above, noprice, vendor flip with vendor on/off);
  - `rowOrder` + `insertSorted`; `armorFilters`; `fits`; `nextAction`.
  - Delete the `marketValue` / `deal` / `isHit` / `pressNext` tests.
- **ledger_test:** `ask`/`key` on lots and flips; expired and cancel clear the ask.
- **ideas_test 315-319:** `"S"` → `"Thin"`.

### 12.9 Layout preview and mutation checks

**Layout preview** (`tests/layout_preview.lua`):
- Replace the `DEALS` sample with row entries.
- States:
  - `snipe`: ★ rows incl. a vendor flip, ☆, a priced non-deal, No price, the more-pages line, Load more, Show left-out;
  - `snipe_left`; `snipe_before`; `snipe_stateA`, `snipe_stateB`, `snipe_stateC`, `snipe_stateD`; `snipe_replaced`;
  - `snipe_caps`, with the tied-up status;
  - `editor`, the Plate search greyed;
  - `ledger_holding`, the new string.
- Use the Plate search and the sample names. Lint must hold only the accepted tab-button "3 outside" lines.

**Mutation checks** (make each change, run the suites, confirm at least one test fails, revert; list the results in the verification):
1. `ownLayer` without the `- 1` for `newest.min == price`.
2. The similar loop including the judged item's own itemID.
3. `C.fair` without the similar-only cap at Some.
4. The evidence threshold 6 changed to 5.
5. The vary downgrade removed.
6. Profit using 24 h deposits (`DEFAULT_DUR = 3`) or counting every post's deposit.
7. Verdict giving ★ to a Thin pass.
8. The ADDED merge replacing rows instead of merging.
9. `nextAction` returning "more" without `owned`.
10. `C.fits` always true.
11. Suffix-by-id ignored (cold Lofty then reads `Loading name...`).
12. `armorFilters` sending Plate x Neck.
13. The keymap learning from `id:0:0:0`.
14. `QF.fairChanged` not called at Scan's commit end.
15. The tooltip ignoring the Snipe row's price.
16. Messages B and D offering the next page without `owned` (after a foreign browse or an AH close).
17. A page arriving (page 1 or ADDED), a press, or a row click dropping the other's wait (`waiting` vs `itemKey`).
18. The item-level top (`ilvlMax`) ignored; uncached items counted in the level check; the live inventory-type read removed.
19. A foreign browse while page 1 is on its way not marked replaced, or adoption keeping `replaced`.
20. A tooltip from another owner, or from a row frame showing another entry, using the last Snipe row's price and rule.
21. `GET_ITEM_INFO_RECEIVED` not judging cold rows again; chat or sound for a new ☆; sound ignoring its switches; "N similar items" by weight.

**Commands** (repo root):
- `lua5.1 tests/run.lua`;
- `lua5.1 tests/glue_data_scan_test.lua`, `tests/glue_sniper_ui_test.lua`, `tests/glue_integration_test.lua`, `tests/glue_mail_test.lua`, `tests/glue_ledger_ui_test.lua`, `tests/glue_sell_test.lua`;
- `lua5.1 tests/layout_preview.lua <outDir>`, then read `lint.txt`;
- `luac5.1 -p` on every `.lua` under `QuickFlips/` and `tests/`, including `tests/fixtures/`.

All must be green.

---

## 13. In-game checklist: content for `docs/V2_PHASE1_TEST.md` (ledger 152)

Write it as numbered steps with a result line for each. Every step sends nothing beyond the press it names.

1. **Scale (D1, for phase 2b).** Type `/dump UIParent:GetScale()` and record the number.
2. **Scan.** Open the AH and click Scan once (1 `ReplicateItems`). Wait for "Scan done". Type `/qf stats` and record:
   - the `items:` line (count, KB; ledger 143's size);
   - the `level check` line. This is **open check 2**: expect 95%+ on "required level" (or on "item level"); record which.
3. **Before search.** The Snipe table reads `Press F or click Next to search Plate.` (your key), and the funnel is empty.
4. **First press.** Press F once (1 search). The funnel reads `500+ found (cheapest first, page 1) > … match your filters` (or `N found (all pages)`), with line B under it. Then type (zero requests):
   - `/dump #C_AuctionHouse.GetBrowseResults(), C_AuctionHouse.HasFullBrowseResults()`. Record the page size (**open check 1**); it must equal the funnel's found count.
   - `/run local r=C_AuctionHouse.GetBrowseResults() for i=1,math.min(#r,30) do local k=r[i].itemKey print(i,r[i].minPrice,k.itemID,k.itemLevel,k.itemSuffix) end`. Note the order among equal prices: itemID then suffix id?
5. **Rows.** Order is ★, then ☆, then by % of fair, then No price. Every row's third line has evidence or a reason. Hover a ★ row: the tooltip's `Fair value` equals the row's Fair column, and `Good buy up to` is shown.
6. **Paging.** While the amber `More Plate listings on the server: press F for page 2` line shows, press F: exactly one page is added.
   - The funnel found grows (`1,000+ … page 2`), and new rows carry `page 2`.
   - `/dump #C_AuctionHouse.GetBrowseResults()` equals found.
   - Repeat until the button reads `Next search · …` and the funnel reads `N found (all K pages)`. Record K and the presses.
7. **Compare by hand.** Run the same Plate search in Blizzard's Buy tab (Plate, level 45-60, Uncommon+) and scroll to the end. Every cheap listing you would pick by hand is in QuickFlips' list (★, ☆ or with a reason), or under `Show left-out` with its reason. Note any missing.
8. **Show left-out.** Click it: reasons such as `Other suffix: of the Wolf` and `Your own listing`. Click `Show matches` to go back. Nothing is sent.
9. **Foreign browse.** While Plate has more pages, search something else in Blizzard's Buy tab (for example Cloth). QuickFlips shows `Results were replaced by another search: F runs Plate again`, Load more is hidden, and the button reads `Search again · Plate`. No message over the rows says `press F for page 2` any more. Press F: Plate page 1 again (1 search).
10. **States.**
    - A Plate search with only `of the Bear` gives the B message (`None of the first … ends in "of the Bear": …`).
    - Req 58-60, Epic only probably gives A.
    - With no ★ deals, D (Closest …).
    - C is covered by tests.
11. **Editor.** Open Plate: Neck, Back, Finger, Trinket and Off-hand are greyed and unchecked. Tick Cloth: Back enables. Untick Cloth and Save; reopen: the five are gone. The next F still finds the same rows (1 filter sent).
12. **Keymap.** `/run local n=0 for k in pairs(QuickFlipsDB.keymap) do if k:match(":0:0:0$") then n=n+1 end end print(n)` prints 0.
13. **Cold names.** Right after `/reload`, open the AH and press F at once. Suffix rows are matched without `Loading name...` for the four Plate suffixes, and names fill in as they load.
14. **Buy.** Click a ★ row (1 item search). Buy arms (`Buy <name> for …`). Buy it (1 PlaceBid, your click): the chat confirms and the row leaves the list. While a search has more pages, press F (1 page) and click a row at once (1 item search): the page is added and Buy still arms for that row.
15. **Report back:** the scale; the items line; the level-check %; the page size; the tie order; K and the presses for Plate; anything missing in step 7; any Lua error.

---

## 14. Files touched

- **Core.lua:** section 5.10 new functions; deletions as listed.
- **Ledger.lua:** `ask` / `key` (6.3).
- **Data.lua:**
  - section 6;
  - `items` / `sfxId` defaults; `facts` / `groups` build;
  - `learnSuffix` 5th argument;
  - keymap fix (11);
  - `/qf stats` lines;
  - `minDays` removed;
  - tooltip.
- **Mail.lua:** `asks` / `sales` in `QF.ledger()`.
- **Scan.lua:** section 7.
- **Sniper.lua:** section 8. Register `AUCTION_HOUSE_BROWSE_RESULTS_ADDED`, `ITEM_KEY_ITEM_INFO_RECEIVED` and `GET_ITEM_INFO_RECEIVED`.
- **UI.lua:** section 9 (`makeTable` `why` / `note` / tip argument; Snipe page; editor gating; the "Max % of fair" label). The Buy OnClick line is untouched.
- **MarketUI.lua, LedgerUI.lua, SellUI.lua, Ideas.lua:** strings and the single check in 6.4. SellUI's Post / Confirm / Cancel lines are untouched.
- **Tests:** the files in section 12; new `tests/fixtures/plate_items.lua`.
- **Docs:** `docs/V2_PHASE1_TEST.md` (section 13).

---

## 15. Acceptance (V23 fresh-eyes verification checks)

- Every ledger item 142-152 is met.
- Every suite is green.
- `luac -p` is clean.
- Layout lint holds only the accepted tab lines.
- The replay report is printed and matches 12.4, or each difference is explained.
- Every mutation in 12.9 makes a test fail.
- `git diff` shows the Buy OnClick line and SellUI's restricted lines unchanged.
- No new globals (the audit test).
- No tool attribution, scratch path or player name in any changed file.

---

## 16. Decisions and deviations

1. **The left-out reason "slot" is gone, together with the 49-filter fallback.**
   - With valid pairs, everything ticked comes to at most 41 filters, so the fallback was unreachable. Retired code is removed (design 4.8).
   - A row in a slot the query didn't ask for can only come from someone else's browse, so the ownership check handles it.
   - The remaining left-out reasons are: other suffix, no suffix, own listing, item level, commodity, no buyout.
2. **Phase 1's set T:**
   - It uses each similar item's usual price plus this item's own newest-day median.
   - `h` keeps no single listings; per-listing T arrives with `snap` in phase 2a.
   - Using the day minimum would let the cheap listing being judged trigger "prices vary a lot".
   - "Typical" ranges are not shown in phase 1.
3. **The ownership level check uses a known required level only.** It never uses item level against a required-level range.
4. **Open check 2 is automated.** The scan measures how often `lvl` equals the required level and the item level, and `QF.lvlMode()` uses `lvl` only at 95%+ match.
5. **Messages that name design-only controls are adapted:**
   - before-search reads "or click Next" (no chips);
   - the bracketed message buttons map to existing controls: Edit, Load more, Show left-out, header Scan.
6. **Found counts accumulate over pages** ("1,000+ … page 2"), as design 4.1 says counts cover every page loaded. A single complete page reads "N found (all pages)".
7. **Closing the AH mid-paging makes F re-run the current search** ("closed" line).
8. **Every value caller switches in phase 1** (6.4) to avoid two values for one item on screen. Wording and layout of the other tabs stay for their phases.
9. **The `facts`/`groups` index is built synchronously in `ADDON_LOADED`** (loading screen), with a `ceiling:` comment. Phase 2a time-slices it.
10. **Out of phase 1:**
    - phase 2a: `snap`, gap-aware sales, suffix factors (factor = 1 here), per-search ±X, history migration;
    - phase 2b: Thin-gets-★ option, chips, clickable funnel stages, detail strip, the "Last scan: N more deals in Explore" link, You hold / Risky badges, gold row edge and tint;
    - phase 3: the Sell rebuild.

---

## 17. Forever names used (checked on the forever branch of Gethe/wow-ui-source)

**Functions:**
- `C_AuctionHouse.RequestMoreBrowseResults`, `HasFullBrowseResults`, `GetBrowseResults`, `GetItemKeyInfo`, `GetReplicateItemInfo` (its 6th return `level`) (AuctionHouseDocumentation);
- `C_Item.GetItemInfoInstant` (returns `classID` 6, `subClassID` 7), `GetItemInfo`, `GetItemInventoryTypeByID`, `GetItemInventorySlotInfo` (ItemDocumentation);
- `FontString:GetStringHeight` (SimpleFontStringAPIDocumentation).

**Events:**
- `AUCTION_HOUSE_BROWSE_RESULTS_ADDED` (payload `addedBrowseResults`, a table of BrowseResultInfo) and `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED` (no payload);
- `ITEM_KEY_ITEM_INFO_RECEIVED` (payload `itemID`);
- `GET_ITEM_INFO_RECEIVED` (payload `itemID`, `success`).

**Atlases:** `auctionhouse-icon-favorite` and `auctionhouse-icon-favorite-off`, used by Blizzard_AuctionHouseTableBuilder.lua and Blizzard_AuctionHouseSharedTemplates.xml.

**Armor slot data:** Mainline Blizzard_AuctionData.lua.
