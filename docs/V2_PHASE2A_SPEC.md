# QuickFlips v2 phase 2a: data and model (build spec)

Status: approved 2026-11-26 ("Yes, start 2a"). This spec is self-contained: build from it, `docs/V2_PHASE1_SPEC.md` (what phase 1 built, not rebuilt here) and the repo. Section numbers such as "phase 1 §5.2" point into the phase 1 spec.

**Phase 2a = the data and the model, behind today's layout.** Same 560 x 520 panel, same tabs, same rows. Phase 2a adds:
- `snap`: the last scan per house, every listing once with its price, time-left band and suffix;
- sale detection against `snap` whatever the gap, per item + suffix, into a persisted `sales` table;
- layer 2 (this item's own prices) weighted by the listings in `snap`;
- history per base item only, with a trimmed codec and a one-time migration of existing saved files;
- suffix factors, joined by suffix name;
- the similar-items index, built in 5 ms slices after login and after each scan;
- `fair` recorded on every new post and sold log entry.

**What changes on screen** (nothing else does; phase 2b brings the new look):
- the item tooltip gains a `Suffix` line when a suffix factor applies (§6.4);
- fair values of suffix items move when a factor applies, the same number on every screen;
- once sales are seen, rows and tooltips name them ("1 sale") and more rows earn a star;
- `/qf stats` gains lines (§5.9); the Market tab's Flooded list holds base items only (§4.4).

Target: World of Warcraft: Forever, client 1.60.1, retail 12.1.5 UI/API, TOC 16001, Lua 5.1. The game loads `QuickFlips/` live through a junction, so every save is live in the game. Keep the tree loadable at all times: build and test in a copy, then copy whole files over.

---

## 1. Hard rules (GLUE_SPEC "Non-negotiable rules"; unchanged from phase 1 §1)

1. **P13 restricted buttons.** The Buy `OnClick` stays byte-identical and set once: `buy:SetScript("OnClick", function() local t = QF.snipe.target; if t then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)`. SellUI.lua's Post, Confirm and Cancel lines are not touched. Phase 2a edits no UI file: UI.lua, SellUI.lua, MarketUI.lua, LedgerUI.lua and IdeasUI.lua stay unchanged.
2. **One press, one request.** One click or key press sends at most one server request or AH action. Nothing is sent from events, timers, `OnUpdate` or `OnShow`. `ReplicateItems` at most once per 900 s. **Phase 2a adds no request of any kind**: everything here reads data the scan, the ledger and the client already have.
3. **Time slicing.** Every scan-side loop, the snapshot write, the saved-data upkeep (migration and daily prune) and the similar-items index build run in 5 ms slices per frame. A single unit of work is far below 5 ms (§9.4).
4. **No hooks, no globals, frames once.** No hooks on `C_AuctionHouse` or `AuctionHouseFrame`; no Blizzard frame modified; no new globals (only `QuickFlipsDB`, `SLASH_QUICKFLIPS1`, `SlashCmdList.QUICKFLIPS`, `QuickFlips_Next`, `BINDING_HEADER_QUICKFLIPS`, `BINDING_NAME_QUICKFLIPS_NEXT`). The one new frame (Data.lua's job frame) is created once at file load.
5. **Forever names only.** Phase 2a uses no API, event, template or atlas name that the code does not already use (§15).
6. **No outside code.** No Auctionator code, API or libraries; no libraries at all.
7. **Repo hygiene.** No authoring-tool attributions, no scratch or temp paths, no player names in any repo file (code, tests, docs, fixtures). Never write under the WoW install folder. The user's saved file is read only from a copy kept outside the repo. Do not commit.

---

## 2. Requirements (ledger "v2 phase 2a")

| # | Requirement | Where |
|---|---|---|
| 155 | This spec: a delta on phase 1, self-contained (no scratch paths, no tool attributions), every item below cited. | this file |
| 156 | `snap`: the last scan per house, each listing once with its price, time-left band and suffix, packed; written when a scan finishes, read back after /reload; size measured on the real-scan fixture. | 4.1, 5, 9 |
| 157 | Sale detection against `snap` whatever the gap: per item + suffix; band windows Medium < 30 min, Long < 2 h, Very long < 12 h; replicate time-left 1-4 never mixed with the item-search enum 0-3; relist guard per item + suffix; a vanish under half of the listing value is a snipe, not the going price (still counted); sales stored with their suffix (14 days, up to 10 per item); own sold mails feed sales at exact prices; what replaces `db.sold` / `db.hours` stated and migrated. | 4.2, 4.6, 5.3-5.5, 6.1 |
| 158 | Layer 2 weight from `snap`: distinct listings at the last scan, own listings removed, one listing at the judged price removed, at least 3 left (replaces phase 1's newest-day-count rule). | 6.2 |
| 159 | History per base item only, trimmed codec, one-time migration: correct on the backed-up real file (Lofty and other plate items before/after), idempotent, no Lua error on login with an old file, nothing the phase 1 model needs is lost. | 4.4, 7.1, 7.2 |
| 160 | Suffix factors: median over items of (this suffix's listing / that item's all-suffix median), recomputed each scan, used only with 10+ samples, clamped 0.25-4x, keyed by suffix name (sfxBonus and sfxId both map to names); applied to fair value; the tooltip line says so. | 4.3, 5.6, 6.4 |
| 161 | The similar-items index is built in 5 ms slices after login and after each scan, with no hitch; Snipe judges correctly while it builds. | 7.3 |
| 162 | `fair` and its evidence recorded on every new post and sold log entry. | 8 |
| 163 | Tests and acceptance: 95%+ of the real-scan Plate replay rows priced after one scan; after a simulated /reload every listing's suffix is read back and a sale of one suffix is detected while another suffix of the same item relists; a 14-day simulation keeps the saved file at or under 3 MB; 5 ms slices hold for the scan, the snapshot write and the index build; all suites green; luac clean; key logic mutation-checked; restricted lines untouched; one request per press; nothing sent from events, timers or OnShow. | 10 |
| 164 | In-game checklist `docs/V2_PHASE2A_TEST.md` (two scans with a /reload between, a sale seen, file size, no hitch). | 11 |
| V25 | Fresh-eyes verification of phase 2a passes. | 13 |

---

## 3. What changes, old → new

| Today (after phase 1) | Phase 2a |
|---|---|
| Scan pairs only in memory (`QF.prevScan`, 30 min, Scan.lua:102-107, 158-160): no pair has ever happened in the user's file. | `db.snap[house]` holds the last scan in the saved file; the next scan pairs with it whatever the gap (§5.3). `QF.prevScan`, its 30 min timer, `Core.fingerprint` and `Core.scanDiff` are deleted. |
| `db.sold[house][key]`: scan-pair prices, no day, no suffix (empty in the user's file). | `db.sales[house][hk]`: day, price, suffix group; 14 days, 10 per item (§4.2). `db.sold` is converted and removed (§7.1); `Core.soldList` / `Core.pushSold` deleted. |
| `db.hours`: hour activity from 15-30 min pairs. | Unchanged format and meaning: still fed only by pairs at most 30 min apart, now from `snap` (§5.5). Readers retire with the Market heat map (phase 4) and Ideas (phase 5). |
| `db.h`: every link key (item + suffix) and every base item; 8-field points (`d:min:med:n:s:early:late:new`). | Base items only (the itemID, or `p:<species>` for pets); trailing zero fields dropped (§4.4). |
| Layer 2 weight: the newest day's count in `h` (phase 1 §5.2). | The item's listings in `snap` after removals (§6.2); the phase 1 rule stays only as the fallback while a house has no fresh snapshot. |
| Set T ("prices vary a lot"): similar usual prices + the own layer's day median. | Similar usual prices + each own listing in `snap` after removals (§6.3), as design 2.4 defines T. |
| Suffix factor: 1 everywhere. | Per armor or weapon type and suffix name, from each scan (§5.6, §6.4). |
| `facts` / `groups` decoded in `ADDON_LOADED`; the daily `Core.prune` of every history string in `ADDON_LOADED` ("seconds on a full db", Data.lua:484). | One sliced job after login: decode items, then upkeep (migration or daily prune), then pre-warm the price memos; the price memos are pre-warmed again after every scan (§7). |
| Log entries carry no value. | `post` and `sold` entries carry `fair` and `fairEv` (§8). |

---

## 4. Saved data

The house key is `F` (faction AH) or `G` (goblin AH), as `QF.house()`. The **history key** `hk` of an item is `tostring(itemID)`, or the scan key `p:<species>` for a battle pet (the same keys `db.h` already uses for base items).

### 4.1 `db.snap` (ledger 156)

```lua
db.snap = {
  F = {
    t = 1795737167,          -- the scan's start time (db.lastScan when it was started)
    n = 77716,               -- listings read into this snapshot
    u = "12998:45000.46000,15420:?,pet:9000", -- per itemID ("pet": any battle pet) with a row the scan could not read,
                             -- those rows' unit prices joined by "."; "?" when one price is unknown; "" when none
                             -- (ledger 226; an entry saved before it, an id alone, reads as "?")
    i = {                    -- one string per base item
      ["14928"] = "b12728=6uwz;b12753=995z",
      ["3842"]  = "0=bq2,cch,cch",  -- 3,798 c with 2-12 h left, twice 4,000 c with 30 min-2 h left
    },
  },
  -- G appears after a scan at the goblin AH
}
```

- **Each listing once.** Scan.lua adds a suffix listing to both its link key and its itemID key in `agg` (Scan.lua:83-87); `snap` writes it once, in its suffix group of its base item. Writing both would count every suffix listing twice.
- **Group** = the listing's scan key past its itemID: `key:match("^%d+:(.+)$")`, for example `b12754` (the bonus part, the same string `db.sfxBonus` maps to a suffix name), `s123` or `b123.456`. A key with nothing past its itemID, and every battle pet, is group `0`.
- **Token** = `Core.b36(unit * 4 + band)`: the unit buyout (`floor(buyout / count)`, as `h`) times 4 plus the band, in base 36 with digits `0-9a-z`. Decode with `tonumber(tok, 36)`; `price = floor(x / 4)`, `band = x % 4`.
- **Band** (0-3) = `Core.bandOf(GetReplicateItemTimeLeft(i))`: replicate value 1 → 0 (Short), 2 → 1 (Medium), 3 → 2 (Long), 4 → 3 (Very long); any other value → 0. This is the only place a replicate time-left value is converted, and nothing from an item search (whose enum is already 0-3) is ever written into `snap` (§5.4).
- **String**: groups joined by `;`, each `group=tok,tok`; group `0` first, then the rest in string order; tokens in ascending numeric order (price, then band). Empty groups are not written. The same input always gives the same string.
- **Sizes of a token**: 3 chars up to 11,663 c (1g 16s), 4 up to 419,903 c (41g 99s), 5 up to 15,116,543 c (1,511g).
- **Example** (the backup copy of the user's file, §7.2): at its last scan Lofty Legguards had 2 listings, of Agility (`b12728`) at 80,000 and of the Champion (`b12753`) at 107,945 (its base record `20783:62100:93972:2`: n 2, median 93,972). With band 3 that is `"b12728=6uwz;b12753=995z"`.
- **Write** (§5): the commit builds the new string of each base item into a staging table, one base item per unit of work; the apply step stores `db.snap[house] = { t, n, u, i }` in one assignment. The old snapshot stays untouched until then, so the commit pairs every item against the old one. Like every saved field, it reaches the file at the next logout or /reload.
- **Read back**: plain strings in the saved file; nothing is decoded at login. Readers decode one item at a time with `Core.snapDecode`: the next scan's commit (pairing), `QF.snapListed` (layer 2 and T, memoized, §6.2) and the index job (§7.3).
- **Age**: the daily upkeep (§7.1) removes a house's snapshot older than 3 days: it can no longer pair (12 h at most) or weigh layer 2 (3 days).
- **Size**: about 0.55-0.63 MB for this house (§9). It is overwritten by each scan and grows only with the house's listing count.

### 4.2 `db.sales` (ledger 157)

```lua
db.sales = { F = { ["14928"] = "20790:26969:b12754,20791:31500:b12726", ["3842"] = "20790:4000" }, G = {} }
```

- Per history key, one string of entries `day:price[:group]` joined by `,`, oldest first. `day` is the server day (`Core.day`), `price` the unit price in copper, `group` the listing's snap group; `:group` is left out for group `0`.
- **Only scan-detected sales** are stored here (§5.3). Your own sales stay in the log, where the ledger already turns them into flips with their exact posted price (`flip.ask`) and their link key (which holds the suffix); `QF.ctx().sales` reads them as in phase 1 (§6.1). Copying them here would count them twice.
- **Caps**: at most 10 entries per item (the oldest drop first) and only entries with `day > today - 14`. `Core.salesPush` applies both on every write; the daily upkeep prunes the whole table (an item left with none is removed).
- **Readers**: `QF.scanSalePrices(house, hk, today)` (layer 1, §6.1), `QF.ideas` (`x.sold`, replacing `db.sold`), `/qf stats`.
- Snipe-priced sales are stored too (they still count toward "sells fast", design 2.2); the fair value leaves them out when it reads them (§6.1).

### 4.3 `db.sfx` (ledger 160)

```lua
db.sfx = { F = { ["4.4"] = { ["of the Knight"] = "1.31:87", ["of Healing"] = "0.52:38" } }, G = {} }
```

- Per house, per **type** (`class .. "." .. sub`: `4.4` is Armor·Plate, `2.8` a weapon subclass), per suffix **name**: `"factor:samples"`, the factor with 2 decimals. Only pairs with 10 or more samples are stored.
- Replaced as a whole for the house at each scan's apply step ("recomputed each scan"). Armor (class 4) and weapons (class 2) only.

### 4.4 `db.h`: history per base item, trimmed codec (ledger 159)

- **Keys**: base items only. A key that `Core.isVariantKey` matches (`^%d+:`: an itemID followed by a colon) is never written again; the migration removes the existing ones (§7.1). Pet keys `p:<species>` are base keys.
- **Codec**: a point is `d:min:med:n:s:early:late:new` as before, but `Core.encode` drops trailing fields equal to 0 and never writes fewer than 4 fields. `Core.decode` accepts 4 to 8 fields per point (a missing field is 0), so every existing string still decodes. Examples: `20783:62100:93972:2`; with one early sale `20783:62100:93972:2:0:1`.
- **Writes**: Scan.lua commits each base item's point as today (`Core.commitDay`). `early`, `late` and `new` are filled only from a pair at most 30 min apart (§5.5), so for most points they are 0 and dropped.
- **Who reads variant history today**: nothing that values an item (every fair-value caller reads the base key; phase 1 §6.4). The only reader is Scan.lua's flood list, which judged suffix keys by their own history; after 2a the flood list (Market tab "Flooded") holds base items only.
- Measured on the user's file: 25.9 → 18.5 chars per point on average (§7.2).

### 4.5 Log entries

`post` and `sold` entries gain `fair` (copper, whole silver) and `fairEv` (`"Solid"`, `"Some"` or `"Thin"`) when they are written (§8). Old entries are not changed.

### 4.6 Defaults, removed and kept fields, the version flag

- `defaults()`: `v = 2`; add `snap = {}`, `sales = { F = {}, G = {} }`, `sfx = { F = {}, G = {} }`; remove `sold`. `fill()` adds the new tables to an old file; an old file keeps its `v = 1` and its `db.sold` until the migration runs.
- **`db.v`** is the version flag: the migration runs while `(db.v or 1) < 2` and sets `v = 2` as its last step. A new install starts at 2 and has nothing to migrate.
- **`db.sold`**: converted into `db.sales` and set to nil by the migration (§7.1). Nothing reads it after 2a.
- **`db.hours`**: kept, unchanged (§5.5).
- Unchanged: `items`, `keymap`, `sfxBonus`, `sfxId`, `suffixSeen`, `log`, `searches`, mail fields, `lvlCheck`, `scanDeals`, `flooded`, `opt`.

---

## 5. Scan.lua (ledger 156, 157, 160)

### 5.1 Phases

`wait → main → retrywait → retry → prevkeys → commit → factors → apply → judge → finish`. `main`, `retry`, `prevkeys`, `commit`, `factors` and `judge` do one unit per call inside the existing `step` loop (5 ms per frame, Scan.lua:228-233); `apply` is a single unit. `READING` (the phases that need replicate data) is unchanged, so an AH close after `retry` lets the scan finish.

`QF.startScan` refuses, with `saved data is being updated: try again in a few seconds.`, while the upkeep job runs (§7.1). Everything else in it is unchanged; it no longer sets `s.sold`.

### 5.2 `readRow` additions

After `key` and `unit` are known (Scan.lua:80-84), for a read row:
- `hk = Core.itemIDFromKey(key) and QF.idKey(itemID) or key` (a pet's key is its own history key);
- `g = key == hk and "0" or key:match("^%d+:(.+)$")`;
- `s.tok[hk][g]` (created on first use) gets `unit * 4 + Core.bandOf(left)`, with `left = C_AuctionHouse.GetReplicateItemTimeLeft(i)`;
- `s.tl[left]` counts the raw values seen (any value outside 1-4 counts as `other`), for `/qf stats`;
- `s.kmin[key] = min(s.kmin[key] or unit, unit)`: the key's own cheapest, which the judge needs (an itemID key's `agg` also holds its variants' listings).

Removed: the fingerprints (`s.cur`, `s.seen`, `Core.fingerprint`). `add`, `s.agg`, `s.keys`, `s.listings`, `s.items`, `unread` and the `items` fill are unchanged.

### 5.3 Pairing: `beginCommit`, `prevkeys`, `commit` (ledger 157)

**`beginCommit(s)`:**
- `old = db.snap[s.house]`.
- **The gap** `G = s.t - old.t`: from the start of the snapshot's scan to the start of this one (both are the moment `ReplicateItems` was asked for; the data arrives up to about 15 s later in both scans, and the 60 s margin below covers that).
- Pairing is on (`s.old = old`) when `old` exists and `s.listings >= old.n / 2`. Otherwise this is a **first scan** for the house: no pairing, no sales, no counters. The half rule refuses a partial read (a house can't lose half its listings in 12 h; a short replicate list would book every missing listing as sold).
- **House changes**: snapshots are per house, so a scan at G pairs only with G's last scan, whatever F holds.
- `s.oldUnread` = `old.u` read back: itemID → its unread rows' unit prices, `{ false }` for `?` or an entry without `:`. `s.count = G <= 1800` (the counters window, §5.5). With `s.count`, `s.pairMin = floor(G / 60 + 0.5)` as today.
- `s.phase = s.old and "prevkeys" or "commit"`.

**`prevkeys`**: walks `old.i` with `next()` (the old snapshot is not modified during the commit) and appends every history key without listings this scan (`not s.agg[hk]`) to `s.keys`, as today's walk over `s.prev`.

**`commit`**, one key of `s.keys` per unit; a variant key (`Core.isVariantKey`) is skipped (it is still judged later). For a base key `hk` with `id = Core.itemIDFromKey(hk) or "pet"`:
1. **Diff**, when `s.old` and every price in `s.unread[id]` and `s.oldUnread[id]` is known (a row that couldn't be read proves nothing, so it is protected by its price, not by skipping its item; ledger 226):
   `d = Core.snapDiff(Core.snapDecode(old.i[hk]), s.tok[hk] or {}, G, mine(id) .. s.unread[id], s.oldUnread[id])`, where `mine(id)` is a fresh list of your open post asks of that itemID, the asks of your sales of it in the last 14 days and your cancels since the old scan (`s.ctx.asks[id]`, `s.ctx.sales[id]`, `s.ctx.cancels[id]`), followed by this scan's unread prices of the item (a vanished listing at such a price is that row, still up: never a sale); the old scan's unread prices go in as `was` (a listing at such a price is that row read now: never new; 5.4). Both are copies: `mine` is consumed as it matches, `was` only read.
   - An unread row's price: `floor(buyout / count)`, which the replicate row gives without item data; `false` when it does not. An item with a `false` in either scan is not paired (today's rule, for that case only).
   - Unread rows are common, not rare: on the saved data every read item had one in every scan (3,824 of 3,824, 3,877 of 3,877, 3,768 of 3,768), so the whole-item skip this replaced never paired anything. The first scan after the change pairs nothing (every saved `u` entry is an id alone); the next pairs.
   - Both protections can only undercount: an unread row covers one vanished listing at its price in any group of the item, and `was` one new listing, and only where that is unambiguous (5.4).
2. **History** (when `s.agg[hk]`): `med = Core.median(a.list)`; stage `s.newH[hk] = Core.commitDay(s.h[hk], { min = a.min, med = med, n = a.n, s = 0, early, late, new }, s.today, s.keepDays)`, with `early`, `late`, `new` from `d` only when `s.count`, else 0.
3. **Sales**: when `d` has sales, stage `s.newSales[hk] = Core.salesPush(s.sales[hk], s.today, d.sales)` (`s.sales = db.sales[house]`) and add their number to `s.nSales`.
4. **Snapshot**: when `s.tok[hk]`, stage `s.newSnap[hk] = Core.snapEncode(s.tok[hk])`.
5. **Suffix samples** (§5.6) from `s.tok[hk]` and `med`.
6. **Hours**: when `d` and `s.count`, add `d.new` and `d.early` to `s.act[cls]` as today; `cls` is `s.cls[hk]`, else the class in `facts` (pets: Battlepet).

Nothing in `commit` writes the saved file: `db.h`, `db.sales` and `db.snap` change only in `apply`, so a /reload during the commit leaves them exactly as before the scan (the cooldown stays spent, as today).

### 5.4 `Core.snapDiff(old, new, gap, mine, was)`: the pairing algorithm

`old` and `new` map a group to its token numbers (`Core.snapDecode` output; `new` may hold unsorted lists, the function sorts). `mine` is a list of prices, consumed as they match. `was` (optional, ledger 226) is the old scan's unread prices of the item, read only: after step 1 has found every group's new listings, at a price where the item has no more new listings than `was` has rows they are those rows, read now, neither counted new nor seen by the relist guard; where it has more, `new` loses one per row but the guard sees all of them (an unread row's group is unknown, so a relist in one group and the row read in another at the same price must not make a sale). Returns `{ early, late, new, sales = { { p = price, g = group }, ... } }`.

For every group in either table:
1. **Match by price, band-aware.** For each price, take the old bands and the new bands, both sorted high to low, and walk them: while both remain, if the old band ≥ the new band they are the same listing (bands only ever fall), advance both; otherwise the new one can't be any old listing at that price, count it **new** and advance it. New listings left over are **new**; old ones left over **vanished**. Of several equal-price old listings, the ones with the least time left are the ones that vanish, the safe choice.
2. **Each vanished listing**, in this order:

| Test | Result |
|---|---|
| its price is in `mine` (remove that one price from `mine`) | **your own listing**: nothing counted. Its sale, if it sold, comes from your mail at the exact price. |
| its group has any **new** listing (step 1) in this scan | **relist** (same item + suffix back at another price, or at the same price with more time): nothing counted |
| `gap + 60 < BAND_MIN[band]` | **sold**: `early + 1`, and `{ p = price, g = group }` into `sales` |
| `band == 0` and `gap <= 1800` | **late** (it had under 30 min left: most likely expired): `late + 1` |
| otherwise | not counted: it may have expired |

`C.BAND_MIN = { [0] = 0, [1] = 1800, [2] = 7200, [3] = 43200 }`, the least time each band can have left (Blizzard's band minimums; checked in game with `GetTimeLeftBandInfo`, §11 step 12):

| Band | Replicate value | Least time left | Sold only when the gap is under |
|---|---|---|---|
| 0 Short | 1 (and any unknown value) | under 30 min | never |
| 1 Medium | 2 | 30 min | 29 min (1,740 s) |
| 2 Long | 3 | 2 h | 1 h 59 min (7,140 s) |
| 3 Very long | 4 | 12 h | 11 h 59 min (43,140 s) |

So scans hours apart still see the sales of fresh 24 h and 8 h listings.

- **Relist guard per item + suffix, whole group.** A busy base item almost always has some new listing at another price, so a pooled guard would see no sales at all; per group, most groups hold 1-2 listings. `Limit: a group where one listing sold and another was relisted in the same gap records no sale (an undercount); pair each new listing with one vanished listing if busy groups matter`.
- **Cancels**: sellers are hidden, so a cancel that isn't reposted looks like a sale. Medians and the snipe rule limit the damage (design 2.10).
- **The snipe-price rule** is applied when sales are read, not here (§6.1).

### 5.5 Counters: `h` early / late / new and `db.hours` (what replaces `db.hours`)

- `early`, `late` and `new` go into the base item's history point, and `db.hours` gets its row, **only when the gap is at most 30 min** (`s.count`), exactly the window they always had (15-30 min, as the 900 s cooldown sets the low end).
- Why: `C.stats` turns `early`/`late` into sell-through (`str`), which sets profit's expected posts and the TRAP line. Longer gaps see sales but never expiries (a listing is only seen expiring in its last 30 min), so feeding them in would push every item's sell-through towards 100%.
- Sales (§4.2) use every gap the band rule allows; they are the new evidence.
- `db.hours` keeps its format, its readers (Market heat map until phase 4, Ideas until phase 5) and its meaning, so nothing in it is migrated.

### 5.6 Suffix samples and `factors` (ledger 160)

In `commit`, for a base item whose `facts` class is 2 or 4, `Core.sfxSamples(tok, med, QF.sfxName)` (§6.5):
- the groups other than `0` with a known name (`QF.sfxName(group)`, §6.4) are pooled by name, so a name with several bonus parts (1-4 on real data) is one set of prices;
- the item gives samples only when it has at least 2 distinct names; then for each name one sample `Core.median(that name's pooled prices) / M`, appended to `s.sfxS[type][name]` (`type = class .. "." .. sub`), where `M` = `med`, the median of all the item's listings at this scan (every group);
- an item with a single name (one group, or several groups of that one name) gives no sample: with no other suffix beside it, its ratio says nothing about that suffix.

`factors`: one `(type, name)` per unit: `f = Core.sfxFactor(samples)`; when `f`, stage `s.newSfx[type][name] = ("%.2f:%d"):format(f, #samples)`.

### 5.7 `apply` (one unit)

```lua
for k, v in pairs(s.newH) do s.h[k] = v end
for k, v in pairs(s.newSales) do s.sales[k] = v end
db.snap[s.house] = { t = s.t, n = s.listings, u = unreadString(s.unread), i = s.newSnap }
db.sfx[s.house] = s.newSfx
QF.fairChanged()                -- the old memos describe the old data
s.phase, s.j = "judge", 0
```
About 0.2 ms for 4,184 history strings in lua5.1 (§9.4). `unreadString` joins one entry per key of `s.unread` (itemIDs, `pet`) with `,`: `id:p.p` with its unread rows' unit prices ascending, or `id:?` when one is unknown.

### 5.8 `judge` and `finish`

- `judge` walks `s.keys` with `s.kmin[k]` (keys with their own listings this scan): `price = s.kmin[k]`; `fx = QF.factsFor(id, nil, nil, true)`; `fx.sfx = QF.sfxName(part of k)` for a variant key; `f = QF.fair(hk, id, s.ctx, price, fx)` (after `apply`, `s.ctx.mine = QF.mineAt(s.ctx)`: your posts up at the new snapshot); the rest as today. The flood check runs for every base item with listings this scan (one listed only with suffixes too; its entry takes the base name, else its first row's) and reads `s.h[k]`, so only base keys can flood.
- `finish`: `scanDeals`, `flooded`, `lvlCheck`, and `db.hours` when `s.pairMin`, as today. Session memory for `/qf stats`: `QF.scanTL = s.tl`, `QF.scanPair = { sales = s.nSales, gap = G }` (nil for a first scan). The `Scan done: …` line is unchanged. Remove `QF.prevScan` and its `C_Timer.After(DIFF_S, …)`.

### 5.9 `/qf stats` (Data.lua) new lines

- `snapshot: <n> listings in <g> groups over <i> items, about <x.xx> MB, <age> ago` (this house), or `snapshot: none yet (a scan makes one)`.
- `last pair: <s> sales seen, gap <m> min` / `last scan: first scan here, no pair`, from `QF.scanPair` (only after a scan this session).
- `sales seen: <s> over <i> items in the last 14 days`.
- `suffix factors: <k> suffix and type pairs with 10+ samples`.
- `time left (last scan): 1: <a>, 2: <b>, 3: <c>, 4: <d>, other: <e>` (session memory). Open check: expect only 1-4.
- `saved data: about <x.xx> MB (history <a>, snapshot <b>, items <c>, sales <d>, log <e>)`: sizes estimated as Σ(#value + 16) per string; log entries as Σ over fields (#name + #tostring(value) + 8) + 4.

`<n>` etc. are plain numbers (`%d`). The existing `faction AH <n> items` line now counts base items.

---

## 6. The model (Core.lua pure, Data.lua glue)

### 6.1 Layer 1: sales (ledger 157)

- **Scan sales**: `QF.scanSalePrices(house, hk, today)` = the prices of `Core.salesList(db.sales[house][hk], today)`, oldest first. They replace phase 1's `db.sold` input (`L.scan` of `Core.fair`).
- **Own sales**: unchanged from phase 1 §5.4 (`c.sales[id]`: asks of your sold flips in the last 14 days, the 10 newest, newest last). They are exact: the posted buyout that sold.
- **Combining** (unchanged `Core.fair` step 1): scan sales under half the listing value `lv` (layers 2 + 3 combined) are **snipes**: left out of the value (kept when there is no `lv`); then scan sales, then own sales; the 10 newest count; `ws = 3 x min(ns, 5)`; value = the median.
- A snipe is still stored in `db.sales` and, inside the counters window, in `early`, so it still counts toward "sells fast" (design 2.2).

### 6.2 Layer 2 weight from `snap` (ledger 158)

`QF.snapListed(house, hk, today)` returns the sorted unit prices of every listing of the item (every group) in `db.snap[house]`, or `{}` when the snapshot has no listing of it; it returns nil when the house has no snapshot or its day (`Core.day(t)`) is before `today - 2` (the 3-day window phase 1 uses). Memoized per house and item in `listedMemo`, wiped by `QF.fairChanged`.

`Core.ownLayer(hist, today, asks, price, listed)`:
- **Value**: unchanged (median of the daily medians over 7 days, ask-median days skipped).
- **With `listed`** (a fresh snapshot exists):
  - `rest` = a copy of `listed`; for each own open ask, remove one listing at exactly that price when there is one; then, with `price`, remove one listing at exactly that price when there is one;
  - `n = #rest`; `w = (v and n >= 3) and min(n, 10) or 0`; `list = rest` (for T, §6.3).
- **Without `listed`**: phase 1's rule exactly (newest day's count minus your asks minus 1 at a matching minimum). It holds from the upgrade until the house's first 2a scan, so nothing loses its price in between.
- Returns `{ v, n, w, med, has, list }`.

Why this is better than phase 1: own listings are removed by matching their price instead of by subtracting their count, and the judged listing is removed only when it really was in the last scan.

### 6.3 Set T (design 2.4, 2.6)

In `Core.fair` step 6, T = every similar usual price when that layer counts, plus, when the own layer counts, **each price in `own.list`** (else `own.med`, the phase 1 fallback). The test and the downgrade are unchanged. `Core.fair` also returns `p25` and `p75` of T when `#T >= 3` (design 2.4's "typical" range; not shown before phase 2b).
- Lofty with the design's sample: T = 50,000 / 62,100 / 64,500 / 70,000 / 70,000 / 79,900 / 100,000; p25 62,100, p75 79,900: no downgrade, typical 6g 21s-7g 99s.
- Checked on `tests/fixtures/plate_scan.lua` (148 plate items listed on day 20783, required level 45-60, the listings approximated from the day's suffix records): phase 1's T gives Solid 34 / Some 79 / Thin 29 / none 6 (45 vary); the per-listing T gives 41 / 69 / 32 / 6 (41 vary). The priced count is the same.

### 6.4 Suffix factor (ledger 160)

**Names.** `QF.sfxName(group)` maps a snap group / link-key part to a suffix name through an inverse of `db.sfxBonus` (`partName[part] = name`), built in `ADDON_LOADED` from `db.sfxBonus` and updated by `QF.learnSuffix` when it adds a part. Browse rows already carry the name: `d.sfx` comes from `db.sfxId[itemSuffix]` or the row name (phase 1 §8.5). `QF.sfxOfKey(key)` = `QF.sfxName(key:match("^%d+:(.+)$"))`. In the user's file every bonus part maps to exactly one name (87 parts, 46 names, 1-4 parts per name) and every `sfxId` id to one name (32 ids); the Plate search's suffixes are of the Champion `b12753`, of the Defender `b12754`, of the Knight `b12755`, of the Physician `b12748`/`b12911`/`b12912`.

**Formula** (`Core.sfxFactor(samples)`): nil with fewer than 10 samples; else `median(samples)`, clamped to 0.25-4, rounded to 2 decimals. Samples come from each scan (§5.6): one per item, its suffix group's median over that item's median of all listings.

**Lookup** (`QF.sfxFactor(house, fx)`): `fx.sfx` (a name) and `fx.class`/`fx.sub` → `db.sfx[house][class .. "." .. sub][name]` → the factor, or nil.

**Applied**: `Core.fair(L)` takes `L.factor`: `v = floorSilver(floor((ws*vs + wo*vo + wm*vm) / W * (L.factor or 1)))` (design 2.4: the suffix factor times the weighted average); a result under 1 silver is no price, as today. Evidence, T and the snipe test use the unscaled layers (all of them are any-suffix prices). `f.factor` and `f.sfx` are returned.

**Who passes a suffix**:
- Snipe (Sniper.lua judge): `fx.sfx = d.sfx` before `QF.fair` (one line);
- `QF.market(key, …)`: `fx = QF.factsFor(id)`, `fx.sfx = QF.sfxOfKey(key)`; so Sell, Ledger, Market, Ideas and the log's `fair` get the same suffix-adjusted value as the tooltip;
- the tooltip: the Snipe row's `d.sfx`, else `QF.sfxOfKey(key)` of the tooltip's link;
- the scan judge (§5.8).
A row whose suffix is unknown (`Loading name...`), and every item without a suffix, uses no factor.

**Where shown**: the item tooltip gets, right after `Based on`, the line `Suffix` = `<name> <type> usually lists at <pct>% of the price of other suffixes`, where `pct = floor(factor * 100 + 0.5)` and `type = C_Item.GetItemSubClassInfo(class, sub):lower()` (for example `of Healing plate usually lists at 52% of the price of other suffixes`). It shows only when a factor applied and `pct ~= 100`. Rows and their third line are unchanged. (The design's detail strip is phase 2b.)

**What it will do to the Plate search** (an estimate, to watch in game): the design expected about 1.0 for the four Plate suffixes, from an earlier file and a different ratio. On the backup copy the same formula over the day's per-suffix records (which also hold listings from earlier scans that day, so not a true snapshot) gives of the Champion 1.10 (93 samples), of the Defender 1.56 (71), of the Knight 2.23 (87), of the Physician 1.55 (49). If the first real snapshot agrees, those suffixes' fair values rise and more of them are starred. The checklist prints the real factors (§11 step 5).

### 6.5 Core API (pure; string/table/math only; tests in core_test.lua)

| Function | In | Out |
|---|---|---|
| `C.decode(str)` / `C.encode(points)` | history string / points | points (4-8 fields read, missing = 0) / trimmed string |
| `C.trimHistory(k, v, today, keepDays)` | one `h` entry | its trimmed, pruned string, or nil for a variant key or a history with no point left |
| `C.isVariantKey(k)` | key | true for `^%d+:` |
| `C.BAND_MIN`, `C.bandOf(left)` | replicate time-left | band 0-3 |
| `C.b36(n)` | non-negative integer | base-36 string |
| `C.snapEncode(groups)` / `C.snapDecode(str)` | `{ [group] = { token numbers } }` / string | string / groups (sorted lists); `snapDecode(nil)` = `{}` |
| `C.snapPrices(str)` | snap string | sorted unit prices, every group |
| `C.snapFresh(snap, today)` | a house's `snap`, day | true when its scan's day is within 3 days (it may weigh layer 2) |
| `C.snapDiff(old, new, gap, mine)` | §5.4 | `{ early, late, new, sales }` |
| `C.salesPush(str, today, adds)` | string, day, `{ {p, g} }` | string: old entries within 14 days, then `adds` dated today, the 10 newest |
| `C.salesList(str, today)` | string, day | `{ {d, p, g} }` within 14 days, oldest first |
| `C.soldToSales(sold, sales, today)` | one house's old `db.sold`, its sales map, day | the sales map: every old price dated today under its base item, 10 per item |
| `C.upkeep(db, today, keepDays)` | the saved db | the same db after §7.1's steps in one synchronous pass (used by tests and `tests/tools/migrate_report.lua`); a second run changes nothing |
| `C.sfxSamples(tok, med, nameOf)` | one item's snap groups, its median, group → name or nil | `{ [name] = median of that name's pooled groups / med }`; `{}` under 2 names (§5.6) |
| `C.sfxFactor(samples)` | ratios | factor or nil |
| `C.ownLayer(hist, today, asks, price, listed)` | §6.2 | `{ v, n, w, med, has, list }` |
| `C.fair(L)` | phase 1 §5.5 plus `L.factor` and `own.list` | f plus `factor`, `p25`, `p75` |

Delete `C.soldList`, `C.pushSold`, `C.scanDiff`, `C.fingerprint` and `C.prune` with their tests (retired code is removed; `C.trimHistory` replaces `C.prune`). Everything else in phase 1 §5.10 stays.

### 6.6 `QF.fair` (Data.lua)

```lua
local f = Core.fair({ own = Core.ownLayer(hist, c.today, asks, price, QF.snapListed(c.house, hk, c.today)),
  sim = sim and sim.prices, sales = id and c.sales[id] or nil,
  scan = QF.scanSalePrices(c.house, hk, c.today), factor = fx and fx.sfx and QF.sfxFactor(c.house, fx) })
f.sfx = fx and fx.sfx
```
Everything else in phase 1 §6.1 is unchanged. `QF.ideas` reads `x.sold = QF.scanSalePrices(c.house, tostring(id), c.today)`.

---

## 7. Data.lua jobs: upkeep (migration, daily prune) and the similar-items index

One frame, `job`, created at file load. Its `OnUpdate` runs units of the current phase while `debugprofilestop() - t0 < 5`, and does nothing in a frame where a scan is running (`QF.scanState and QF.scanState().running`), so scan and job never share a frame's budget. At the end of `ADDON_LOADED` (instead of today's synchronous `Core.prune` block and `QF.loadItems()`), it starts with the phases `facts`, then `upkeep` when `(db.v or 1) < 2 or db.pruned ~= QF.today()`, then `usual`. `QF.upkeepRunning()` is true while `upkeep` has not finished.

### 7.1 `upkeep`: the one-time migration and the daily prune (ledger 159)

The same pass does both; on a migrated file it is the daily prune.
1. **History**, for each house in `F`, `G`: walk `db.h[house]` with a `next()` cursor, one key per unit: `v2 = Core.trimHistory(k, v, today, keepDays)`; `newH[k] = v2` when not nil. When the walk ends: `db.h[house] = newH`. The old table is never modified, so readers (Snipe, tooltips) keep reading a complete table until the swap, and nothing else writes `db.h` meanwhile (scans wait, §5.1).
2. **Sales**, for each house: the same walk over `db.sales[house]` with `Core.salesPush(v, today, {})`, dropping an empty result; then swap.
3. **`db.sold`** (one unit; `Limit: db.sold only ever held prices of 15-30 min pairs, empty in every file seen; one unit converts it`): for each house and key `k` with prices: `hk = tostring(Core.itemIDFromKey(k) or k)`, group = `k`'s part past the itemID or `0`; push every price as a sale dated today, at most 10; then `db.sold = nil`. Conversion and removal happen in the same unit, so a rerun can't convert twice.
4. **Snapshots**: remove `db.snap[house]` older than 3 days (§4.1).
5. **Done**: `db.v = 2`, `db.pruned = today`.

- **Idempotent**: `Core.trimHistory` of a trimmed base string returns the same string; variant keys are gone after one pass; `db.sold` is gone after step 3. Running the whole pass again on its own output changes nothing (test, and §7.2).
- **Interrupted** (logout or /reload in the middle): each table is swapped only when its walk ends, and `v = 2` is set last, so the next login runs the pass again from a consistent file and reaches the same result.
- **An error in one unit** (no trigger in real data: every key and value in the backup is a string): the walk moves past a key only once that key's new value is written, so the next frame runs the failed unit again and no key's history is dropped (test). A key that failed every time would stop the pass there, with `v = 1` and scans refused, rather than lose its history.
- **Old file at login**: no Lua error. Old 8-field points decode; `fill()` supplies `snap`, `sales`, `sfx`; until the pass ends every reader sees the old (complete) `h`, and the fair value never reads a variant key.
- **Nothing the phase 1 model needs is lost**: it reads base history keys, `items`, `sfxId`, `sfxBonus` and the ledger, all kept. The test compares every plate item's fair value before and after (§10).
- Cost: 36,214 keys took 83 ms in lua5.1 (about 2.3 µs a key), so about 17 frames of 5 ms.

### 7.2 The user's real file, before and after (ledger 159)

Measured on a read-only copy of the user's saved file taken before any 2a code ran (2,711,984 bytes; last scan 2026-11-26 23:52 UTC, server day 20783), with the migration as specified run for a login on day 20784 (keepDays 14: every point from day 20771 on is kept). Verification reruns this on a fresh copy (kept outside the repo) with `tests/tools/migrate_report.lua` and must print the same.

| | Before | After |
|---|---|---|
| `h.F` keys | 36,214: 4,184 base items + 32,030 item + suffix keys | 4,184 base items |
| history points | 61,121 (day 20782: 32,092; day 20783: 29,029), 25.9 chars each | 8,189, 18.5 chars each |
| `h` in the file | 2,434,983 B | 225,442 B |
| whole file | 2,711,984 B | 502,403 B |
| `db.sold` | `{ F = {}, G = {} }` (empty) | removed; `db.sales = { F = {}, G = {} }` (nothing to convert) |
| `db.hours` | `{ F = {}, G = {} }` (empty) | unchanged |
| `db.v` | 1 | 2 |
| a second run | | identical tables |

**Lofty Legguards (14928)** (`items` = `4:4:7:2:50:55:50:12673`):
- before: `["14928"] = "20782:24500:62100:3:0:0:0:0;20783:62100:93972:2:0:0:0:0"` plus 9 suffix keys: `14928:b12722` `20782:70069:70069:1:0:0:0:0`, `14928:b12726` `20782:26969:26969:1:0:0:0:0`, `14928:b12728` `20783:80000:80000:1:0:0:0:0`, `14928:b12732` `20782:24500:24500:1:0:0:0:0`, `14928:b12734` `20782:62100:62100:1:0:0:0:0;20783:62100:62100:1:0:0:0:0`, `14928:b12748` `20782:24500:24500:1:0:0:0:0`, `14928:b12752` `20782:59999:70000:1:0:0:0:0;20783:70000:70000:1:0:0:0:0`, `14928:b12753` `20783:64500:107945:1:0:0:0:0`, `14928:b12759` `20782:85000:85000:1:0:0:0:0`.
- after: `["14928"] = "20782:24500:62100:3;20783:62100:93972:2"`, and no `14928:` key.
- Its fair value is unchanged by the migration (the base key holds it). In this file its last scan saw 2 listings, so layer 2 does not count for it (under 3) before or after; the first 2a scan's snapshot decides that from then on.

**Templar Legplates (10169)** (`4:4:7:2:52:57:52:14230`):
- before: `["10169"] = "20782:18700:85250:8:0:0:0:0;20783:18700:50000:3:0:0:0:0"` plus 19 suffix keys (for example `10169:b12735` `20782:67700:70500:1:0:0:0:0;20783:70500:70500:2:0:0:0:0`, `10169:b12755` `20782:60000:101400:1:0:0:0:0;20783:100800:100800:1:0:0:0:0`);
- after: `["10169"] = "20782:18700:85250:8;20783:18700:50000:3"`.

**Revenant Leggings (10133)** (`4:4:7:2:47:52:47:10792`):
- before: `["10133"] = "20782:19000:87698:1:0:0:0:0;20783:15000:20000:5:0:0:0:0"` plus 16 suffix keys (for example `10133:b12753` `20782:59999:74999:2:0:0:0:0;20783:79999:79999:2:0:0:0:0`);
- after: `["10133"] = "20782:19000:87698:1;20783:15000:20000:5"`.

The suffix keys' prices are not lost as evidence: the next scan's snapshot holds every listing with its suffix, and sales keep their suffix.

### 7.3 The similar-items index (ledger 161)

The index is what `similar()` and layer 2 read: `facts` and `groups` (phase 1 §4.1), `usualMemo[house][id]` (each item's usual price) and `listedMemo[house][hk]` (its snapshot prices).

- **`facts`** (login only): one `db.items` entry per unit (`index(id, Core.itemDecode(s))`, phase 1's `QF.loadItems` body, now sliced); 3,732 items took 12 ms in lua5.1, about 3 frames.
- **`usual`** (after login, and again after every scan): for each itemID in `db.items` with a similar-items group, one per unit: fill `usualMemo[house][id]` (`Core.usual` of its history) and `listedMemo[house][tostring(id)]` (`QF.snapListed`) for `QF.house()`. 4,184 items took 20 ms in lua5.1. `QF.onScanDone` restarts this phase; `apply` has already wiped the memos (§5.7).
- **Judging correctly while it builds**:
  - Every reader of `facts`/`groups` (`similar`, `QF.factsFor`, `QF.setItem`) calls `QF.needFacts()` first, which finishes the `facts` phase at once if it hasn't finished (at most about 12 ms, and only when something is judged in the first frames after login). So no reader ever sees a partial group.
  - During `usual`, a memo that isn't filled yet is computed on the spot and stored, exactly as phase 1 does today. The values are the same either way; the phase only makes the first Snipe page after a login or a scan faster.
- `QF.loadItems()` stays as the synchronous full rebuild (tests replace `db.items` with it).
- Replace phase 1's `ceiling:` comment in `QF.loadItems` with one saying it is sliced in the job and finished on demand by `QF.needFacts`.

---

## 8. `fair` on post and sold log entries (ledger 162)

- `QF.logEvent(e)`: for `e.e == "post"` or `"sold"` with a `key` and no `e.fair`, before the entry is appended: `r.fair, r.fairEv = QF.fairNow(r.key)`, which is `QF.market(r.key)` in a `pcall` (an error leaves both nil, and the entry is still logged). No price is passed: the new post is not in the snapshot, so nothing must be removed for it. The value is the suffix-adjusted fair value of that link key at that moment (§6.4). A caller that has worked the value out already passes `fair` and `fairEv` (`fair = false`: none), and `logEvent` stores `false` as nil.
  - Posts from QuickFlips' Sell tab carry `key` in `QF.pendingPost` (SellUI's PostClick, unchanged).
  - Sold entries carry the key Mail.lua takes from the newest matching post (unchanged). An inbox pass works out the fair value of every new sale first (`QF.fairNow`) and only then logs them. Each logged entry drops the ledger cache and wipes the fair-value memos (a sale is an ask event), so logging as it went would rebuild the ledger and the similar-items layer once per sale: 30 sales took 27 ms in one handler on the real file's 402-entry log, against 2 ms this way. Every sale of a pass is therefore valued at the moment the pass reads the inbox.
- `OWNED_AUCTIONS_UPDATED` fill (a post made in Blizzard's own UI gets its link here): after the fill loop, for every entry it filled that has no `fair`: `r.fair, r.fairEv = QF.market(r.key)`. After the loop, not inside it, so the ledger the context builds already sees the filled deposits (the reason behind the comment on `QF.deposit`).
- No fair value (none known yet): both stay nil. An entry without a key never gets one.
- Purpose: Sell's "Your usual" markup (design 4.5, D5: your asks over the fair value at the time) in phase 3. Nothing reads them in 2a.

---

## 9. Saved-file budget (design 6: at or under 3 MB at steady state)

### 9.1 How sizes are measured

`tests/tools/sv_size.lua` returns `size(db)`: the byte count of the SavedVariables text the game writes for `QuickFlipsDB`: `\r\nQuickFlipsDB = ` + value + `\r\n`; a table is `{\r\n`, then its array part as `value,\r\n` and every other pair as `["key"] = value,\r\n` (`[n] = ` for number keys), then `}`; strings `%q`-quoted, integers `%.0f`, other numbers `%.14g`, booleans as words, no indentation. On the backup copy it gives 2,711,943 bytes for a 2,711,984-byte file (41 bytes off). `/qf stats` uses the cheaper estimate of §5.9.

### 9.2 Measured on the backup copy

| | Bytes |
|---|---|
| Whole file before | 2,711,984 (h 2,434,983, items 133,729, log 99,218 for 402 entries, scanDeals 14,226, mailSeen 13,671, mailRaw 6,011, sfxBonus 3,124, keymap 2,961, the rest under 2 KB each) |
| After the migration | 502,403 |
| `snap` after one simulated scan | 625,261: 4,064 items, 27,480 groups, 90,490 listings (tokens: 59,687 of 3 chars, 24,238 of 4, 618 of 5); the largest item holds 575 listings |
| `sfx` from that scan | 13,093 (398 type + suffix pairs with 10+ samples) |
| After the migration and one simulated scan | about 1,219,900 (h 304,550 with the scan's new day point for the 4,064 listed items, snap 625,261, sfx 13,093) |

The simulated scan is built from the backup's day-20783 records: every listing once, suffix records in their groups, the rest of each base item's count in group `0`, band 3. It over-counts somewhat: a suffix record keeps the listing of an earlier scan that day when the last scan no longer had it. The base records at the last scan add up to 77,716 listings, so a real snapshot of that scan is about 0.55 MB.

### 9.3 Projected 14 days

| Part | Expected | Worst case |
|---|---|---|
| `h`: 4,184 base items, 14 points each of today's size | 1.30 MB (measured with 14 points per key) | about 1.4 MB with about 60-120 new items a day (day-only items: 120 on 20782, 59 on 20783) |
| `snap` | 0.55-0.63 MB | 0.78 MB if every token were 5 chars |
| `items` | 0.14 MB | 0.16 MB |
| `sales` | about 0.2 MB | 0.65 MB: every listed item holding 10 sales (measured; the 1,596 items with suffix groups carry the group text) |
| `sfx` | 0.01 MB | 0.01 MB |
| everything else as today | 0.14 MB | 0.14 MB |
| **Total** | **about 2.4 MB** | **about 2.9-3.1 MB** (3.1 only if every part is at its worst at once) |

- The trade log is not part of 2a: it is the ledger and is never pruned. At the user's pace while testing (196 entries a day at about 247 B) it adds about 0.3-0.7 MB per 14 days on top of either column. If the file passes 3 MB in game, the levers are `keepDays` (history days) and a log trim, which is not in this phase.
- The 14-day simulation (§10.5) checks the worst case of sales against the 3 MB cap.

### 9.4 Unit costs (lua5.1 on the development machine; the game's Lua is similar or faster)

| Unit | Cost |
|---|---|
| migration or daily prune, one history key | about 2.3 µs |
| `facts`, one item | about 3 µs |
| `usual`, one item | about 5 µs |
| commit, the largest item (575 listings: decode + sort + diff + encode) | about 0.3 ms |
| `apply` (4,184 strings) | about 0.2 ms |

---

## 10. Tests and acceptance (ledger 163)

Every suite from the repo root: `lua5.1 tests/run.lua` (core_test, ledger_test, ideas_test) and every `tests/glue_*_test.lua`, plus `lua5.1 tests/layout_preview.lua <outDir>` (lint: only the accepted tab-button "3 outside" lines) and `luac5.1 -p` on every `.lua` under `QuickFlips/` and `tests/` (fixtures and tools too). All green. 303 tests today; the retired ones are deleted, not skipped.

### 10.1 core_test (pure)

- **Codec**: `decode` reads 4, 5, 7 and 8 fields (missing = 0) and rejects 3 or 9; `encode` drops trailing zeros and never writes under 4 fields; an old 8-field string re-encodes trimmed and decodes to the same points; `commitDay` on trimmed strings (same-day merge, new day, keepDays cut).
- **`trimHistory`**: a variant key → nil; a pet key kept; a base 8-field string → trimmed; points older than keepDays dropped; a string with no point left → nil; idempotent on its own output.
- **`bandOf`**: 1-4 → 0-3; 0, 5 and nil → 0.
- **`b36` / `snapEncode` / `snapDecode` / `snapPrices`**: round trip; group `0` first, then string order; tokens sorted; bands 0-3; prices 1, 11,663 (3 chars), 11,664 (4 chars), 419,904 (5 chars) and 2^40; an empty group is not written; `snapDecode(nil)` is `{}`; the Lofty example `"b12728=6uwz;b12753=995z"` decodes to 80,000 and 107,945 in band 3.
- **`snapDiff`**:
  - identical scans: nothing;
  - band thresholds: band 1 at gap 1,739 sold, 1,740 not; band 2 at 7,139 / 7,140; band 3 at 43,139 / 43,140; band 0 never sold;
  - late: band 0 vanished at gap 1,800 → late 1; at 1,801 → nothing;
  - band-aware matching: old `{ 10000@3, 10000@1 }`, new `{ 10000@3 }`, gap 3,600 → the band-1 listing vanished: no sale (a count-only match would sell the band-3 one);
  - a band that rose: old `{ 10000@1 }`, new `{ 10000@3 }`, gap 600 → new 1, and the vanished one is a relist (its group has a new listing): no sale;
  - relist guard per group: one item, group A vanished with no new A listing → 1 sale; group B vanished while B has a new listing at another price → no sale;
  - own: old `{ 26969@3 }`, new `{}`, `mine = { 26969 }` → nothing and `mine` emptied; `mine = { 26970 }` → 1 sale; two vanished at 26,969 with `mine = { 26969 }` → 1 sale;
  - new counts every unmatched new listing.
- **`salesPush` / `salesList`**: 12 pushes over 3 days keep the 10 newest; an entry 14 days old is dropped (13 days kept); group `0` written without `:group`; oldest first.
- **`sfxFactor`**: 9 samples → nil; 10 → their median; 0.2 → 0.25; 5 → 4; rounds to 2 decimals.
- **`ownLayer` with `listed`**: Lofty sample `{ 62100, 64500, 70000 }`, price 26,969 → n 3, w 3, v 63,300; price 62,100 → n 2, w 0; asks `{ 64500 }` → n 2; an ask not listed `{ 12345 }` → n 3; 12 listings → w 10; `listed = {}` → n 0; `listed = nil` → phase 1's results exactly (the existing ownLayer tests keep passing).
- **`fair`**: T per listing (the design's Lofty T: no vary, `p25` 62,100, `p75` 79,900); a spread that triggers vary only through own listings; `factor` 1.56 on Lofty's 69,957 → 109,100 (floor of 109,132.9, then whole silver); a factor that takes the value under 1 silver → no price; no factor → phase 1's numbers (Lofty 69,900, weight 7, Some).
- Delete the `scanDiff`, `fingerprint`, `pushSold`/`soldList` and `prune` tests.

### 10.2 glue_data_scan_test (Data.lua + Scan.lua in the mock world)

- **Snapshot write**: a scan writes `db.snap.F` with `t = db.lastScan`, `n`, `u` and one string per base item; a suffix listing appears once, in its group, never also in `0`; pets in `p:<species>` / group `0`; tokens equal `unit * 4 + band`; a stack's unit price; unread rows in `u` as `id:p.p` (their unit prices) or `id:?`.
- **The /reload acceptance** (ledger 163):
  1. Scan 1 at time t0 with Lofty (14928, class 4, sub 4, inv 7, q 2): `of the Defender` (bonus 12754) at 26,969 time-left 4; `of the Wolf` (12726) at 26,969 time-left 4; `of the Bear` (12722) at 70,000 time-left 3; plus fillers.
  2. `db.snap.F.i["14928"] == "b12722=601u;b12726=2b8n;b12754=2b8n"`.
  3. Simulated /reload: a new world on the same `db` (files loaded again, `ADDON_LOADED`, ticks until the job ends). For every row of scan 1, `Core.snapDecode` of its item returns exactly its group, price and band, and each group's token multiset equals the rows'.
  4. Scan 2 at t0 + 3,600: Defender gone; Wolf gone and a new Wolf at 24,000 time-left 4; Bear unchanged (time-left 3); fillers unchanged.
  5. `db.sales.F["14928"] == <today> .. ":26969:b12754"`, and nothing else for 14928; the Bear is not a sale; the history point of 14928 has early, late and new 0 (gap over 30 min); `db.hours` unchanged; the new snapshot holds `b12722=601u;b12726=222r`.
  6. The same with scan 2 at t0 + 1,000: early 1, late 0, new 1 in 14928's point, and an hours row for that scan's hour.
- **Gap rules end to end**: gap 3,600: a band-2 vanish is a sale, a band-1 vanish is not; gap 50,000: no sale; a first scan in G while F has a snapshot: no sale, a G snapshot written; a scan that reads under half of the last scan's listings: no sale, the snapshot replaced; exactly half pairs.
- **Own listings**: a vanished listing at your open post's unit ask is no sale; of two vanished listings at one open post's ask, one is a sale; one at the ask of your sale of that item (flip in the last 14 days) is no sale.
- **Unread** (ledger 226): a two-scan fixture pairs next to unread rows: a sale is booked beside an unread row of the same item, the unread row (in `mine`) is not, a row unread last scan and read now (in `was`) is not new and does not trip the relist guard; a repost is a relist, a Short listing gone within 30 min is late; your open post is never a sale; an unread row with no price (`id:?`) and a legacy `u` entry (an id alone) leave that item unpaired for one pair while the others pair.
- **Layer 2 from the snapshot**: `QF.fair` weight = the snapshot's listings of the item less one per matching ask and one at the judged price; a snapshot older than 3 days → nil and the phase 1 rule.
- **Sales into the value**: scan sales reach `QF.fair` (`f.ws`, "1 sale" in `QF.fairSources`); a sale under half the listing value is stored but not in the value; sales older than 14 days are not read.
- **Suffix factors**: with 10+ plate items that have both of the Knight (bonus 12755, priced 1.5x) and 2+ other named groups, a scan stores `db.sfx.F["4.4"]["of the Knight"]`; a Snipe row named by `sfxId` and a tooltip over a link with bonus 12755 both apply it; the tooltip line reads `of the Knight plate usually lists at 150% of the price of other suffixes`; with 9 items, no factor and no line; a factor of 1.00 gives no line; an item with one named group gives no sample; a later scan with under 10 samples leaves no factor (recomputed each scan, never merged into the last one's); 10 cloth items with the same names, all at one price, keep their own `db.sfx.F["4.1"]` factors, so a cloth Knight is not valued with plate's 1.50. The tooltip over a Snipe row takes the row's suffix (glue_integration_test: the row tooltip has no link).
- **Migration** (ledger 159):
  - An old db (`v = 1`; variant and base keys in 8-field points; `db.sold.F = { ["7414:b12718"] = "9000", ["3842"] = "4000,4100" }`; an `hours` row) → after `ADDON_LOADED` and ticks: `v = 2`; only base keys, trimmed; `db.sales.F["7414"] == <today> .. ":9000:b12718"`, `db.sales.F["3842"] == <today> .. ":4000," .. <today> .. ":4100"`; `db.sold == nil`; `hours` unchanged; `db.pruned` today.
  - Idempotent: setting `v = 1` again and rerunning changes no table.
  - Interrupted: a new world on the same db after 3 job frames, then ticks to the end → the same result.
  - No Lua error: `tests/fixtures/plate_scan.lua`'s `h` (the real pre-2a format) as an old db logs in cleanly.
  - Nothing lost: for every plate item of that fixture, `QF.fair` gives the same `v`, `ev` and `w` before and after the migration.
  - `QF.startScan` during the pass prints the refusal and sends no `ReplicateItems`; after it, one scan sends one.
  - The login job gives `Core.upkeep`'s result (`h`, `sales`, `snap`, `sold`, `v`, `pruned`) for the migration and for the next day's daily prune: sales 14 days old and snapshots over 3 days old removed by the job the game runs.
  - No synchronous prune or decode is left in `ADDON_LOADED`.
- **`fair` on log entries** (ledger 162): a post through `QF.pendingPost` with a key; a Blizzard-UI post filled on `OWNED_AUCTIONS_UPDATED`; a sold mail (glue_mail_test) → each has `fair` equal to `QF.market(key)` at that moment and `fairEv`; an entry without a key has neither. An inbox pass of 30 sales builds the ledger once and reads each similar item's usual price once; a sale with no fair value, or whose fair value errors, is logged with neither.
- **Index** (ledger 161): after `ADDON_LOADED`, verdicts for a set of plate rows judged (a) before any job tick (`QF.needFacts` completes `facts` at once), (b) between `usual` ticks and (c) after the job, are identical; after a scan the `usual` phase runs again; a memo wipe mid-way through `usual` makes it read the asks again (its memos equal ones computed afterwards).
- **5 ms slices**: with each unit charged 1 ms of mock time (wrap `Core.snapDiff`, `Core.snapEncode`, `Core.commitDay`, `Core.sfxFactor`, `Core.trimHistory`, `Core.itemDecode`, `Core.usual`; each replicate row already costs 1 ms), the worst frame is at most 5 ms during the scan (rows, commit = the snapshot write, factors), the upkeep and the index; the job runs no unit in a frame where a scan runs. Until `apply`, every frame of a paired scan ends with `db.h`, `db.sales` and `db.snap` exactly as before the scan (§5.3: a /reload mid-commit loses nothing).
- **`/qf stats`**: the new lines of §5.9; a time-left value outside 1-4 counts as `other`.
- Replace the tests that used `QF.prevScan`, `db.sold` and fingerprints ("a second scan within 30 min feeds the diff…", "no diff when the previous scan is older than 30 min", "rows without item data…") with their snapshot versions above. The flood test of a suffix variant by its own history (line 839) becomes "a suffix variant does not flood; its base item does".

### 10.3 glue_integration_test (real TOC files, mocked AH)

- **Real-scan Plate replay after one scan** (ledger 163: at least 95% priced). Replicate rows built from `tests/fixtures/plate_scan.lua` (documented in a comment): for each plate item's base record on the fixture day with `n` listings, `n` rows whose median and minimum equal the record (`n = 1`: one at `med`; `n = 2`: `min` and `2*med - min`; `n >= 3`: one at `min` and `n - 1` at `med`); each row's link carries the bonus of the item's suffix records that day in turn, cheapest record first (round robin), or no bonus when the item has none; name `"Plate <id>"` plus the suffix name; time-left 4; quality and level from `items`. Two variants, each warm and cold (phase 1 §12.6 rule, itemID mod 5 in 2-4 uncached):
  - **fresh**: `db.h` and `db.snap` empty, one scan at the fixture's time, then the replay;
  - **upgrade**: `db.h = SX.h` with `db.v = 1`, the job to its end (migration), one scan, then the replay.
  Accept when at least 95% of the suffix-matching rows are priced in every run. Print: the coverage line, and the snapshot of the fixture's scan (`snapshot: <n> listings, <g> groups, <i> items, <bytes> B`, measured with `sv_size`; ledger 156's size on the real-scan fixture).
  Note: the browse rows (phase 1's `scanRowsOf`) take each ItemKey's lowest price of the day, which these rows need not hold, so the "one listing at the judged price" removal does not always apply here. Coverage, not deal values, is what this replay checks.
- **Hand fixture after a scan**: the phase 1 replay of `tests/fixtures/plate_items.lua` (§12.2-12.5 there) after a scan built the same way (every listing in group `0`): Lofty Legguards of the Defender at 26,969 is still `f.v == 69900`, `wm == 4`, `wo == 3`, Some, ★, profit 36,902 (no factor: fewer than 10 samples). The other ★/☆ rows are printed; differences from phase 1's table come only from T per listing.
- The existing phase 1 replays (h only, no snapshot) keep passing unchanged: they exercise the fallback rule.
- **Rules**: the "events, timers, tickers and OnUpdate never send" test covers the job frame and the new scan phases; one request per press across every replay (`violations == 0`); the audit test (no new globals, nothing touches `AuctionHouseFrame`, `PlaceBid` only from the one Buy click) unchanged.

### 10.4 glue_mail_test, glue_sell_test, glue_sniper_ui_test

- glue_mail_test: a sold mail's entry carries `fair`/`fairEv`; `QF.ledger().asks` / `.sales` unchanged; a pass of 30 sales: one ledger build, every value worked out before any is logged; two Blizzard-UI posts filled by one `OWNED_AUCTIONS_UPDATED` are each valued with both as open asks (after the fill loop).
- glue_sell_test: a Sell post's entry carries `fair`/`fairEv`; the Post, Confirm and Cancel OnClick tests unchanged.
- glue_sniper_ui_test: unchanged; its Buy OnClick identity tests (exact source string, set once, one PlaceBid) keep passing, and its `QF.fair` stubs ignore `fx.sfx`.

### 10.5 glue_budget_test (new): the 14-day simulation (ledger 163)

Drives the real Data.lua + Scan.lua (mock world as glue_data_scan_test) through 28 scans: on each of 14 days, scan A at 12:00 and scan B at 13:00 server time.
- **Items**: 3,930 itemIDs with `db.items` entries of today's length (class 15, so no similar-items groups slow the judge): 1,600 "suffix" items (13 groups each, `b12718` … `b12730`, 1 or 2 listings per group alternately: 20,800 groups, 31,200 listings) and 2,330 plain items (group `0`, 24 listings each: 55,920 listings). Totals 3,930 items, 23,130 groups, 87,120 listings: today's size.
- **Prices** (a fixed linear congruential generator, seed in the file): 66% between 2,000 and 11,000 c, 33% between 12,000 and 400,000 c, 1% between 500,000 and 5,000,000 c (today's token-length mix); each new day moves every price by a step within ±10%. Time-left: 4 for 60% of listings, 3 for 25%, 2 for 10%, 1 for 5%.
- **Sales**: between A and B, in each suffix item the first listing of every group whose index is the day number mod 4 vanishes, and in each plain item its 3 cheapest listings vanish (no new listing in those groups), so every item reaches the 10-sale cap within about 4 days: the worst case for `sales`. Between B and the next day's A everything is re-listed (gap 23 h: no sale).
- **Padding**: 160,000 B added for the parts the simulation doesn't hold (the backup's log, mail, keymap, searches, options and scan lists: 143,209 B; its suffix factors: 13,093 B; the simulated items are class 15 and make none).
- **Assert** after every scan: `sv_size` of `db.snap` at or under 0.8 MB; the whole file (`sv_size(db)` + padding) at or under 3 MB. Print a table per day: h, snap, items, sales, sfx, total. Expected at day 14: about 2.8-2.9 MB.
- Expected runtime: about 1-3 s per scan in lua5.1. It lives in its own file so the other suites stay fast.

### 10.6 Tools (never run in game, never write their input)

- `tests/tools/sv_size.lua` (§9.1), used by glue_budget_test, glue_integration_test and migrate_report.
- `tests/tools/migrate_report.lua <copy of QuickFlips.lua> [day] [itemIDs]` (defaults: day 20784; 14928 10169 10133): loads the copy, runs `Core.upkeep` on it (§7.1's steps in one pass) and again on its output, and prints the §7.2 table, each listed item's base and suffix keys before and its base key after, the idempotency check and the file sizes. It prints history keys and strings only, nothing from the log or the mail.

### 10.7 Mutation checks (make each change, run the suites, confirm at least one test fails, revert; list the results in the verification)

1. `snapDiff` ignoring bands (any vanish within any gap is a sale).
2. A band window one band too long (Medium using Long's 7,200 s).
3. The 60 s margin removed.
4. Matching by count only (not band-aware).
5. The relist guard pooled per base item.
6. The relist guard removed.
7. The own-listing (`mine`) exclusion removed, or not consuming a matched price.
8. The snipe rule removed (sales under half of the listing value used in the value).
9. Suffix listings written to both their group and group `0`.
10. The commit diffing against the new snapshot (apply before commit), or `prevkeys` skipped.
11. Counters applied for gaps over 30 min; or `db.hours` fed from them.
12. The partial-read guard removed; or the unread protection removed (this scan's unread prices not in `mine`, `was` not passed or not consumed, an unknown price taken as known, or the whole-item skip back).
13. Sales without the 10 cap, or without the 14-day prune.
14. Layer 2 from the snapshot without removing own asks; without removing the judged price; with the threshold 2 instead of 3.
15. Layer 2 using the phase 1 rule while a fresh snapshot exists; or using a snapshot older than 3 days.
16. T without the own listings (phase 1's T kept).
17. The suffix factor used under 10 samples; the clamp removed; keyed by bonus id instead of name (a Snipe row named by `sfxId` then misses it); not applied in `QF.market`; items with one named group counted.
18. The migration keeping variant keys; not trimming; converting `db.sold` without removing it (a rerun converts twice); setting `v = 2` first; running while `v = 2` and pruned today.
19. Scans allowed during the upkeep.
20. Upkeep or index in one frame (not sliced); the job running in the same frame as a scan.
21. `QF.needFacts` not called (a reader before the `facts` phase ends gets partial groups).
22. `fair` not recorded on the post fill or on a sold entry; or recorded with the post's own price passed.
23. `decode` rejecting 8-field points (an old file loses its history).
24. Band mapping without the `- 1` (replicate 1-4 used as 0-3).
25. The scan judge without the variant key's suffix (`fx.sfx`); `QF.learnSuffix` not naming a part it adds (a suffix first seen in a scan gives no factor that session).
26. An inbox pass logging each sale as it values it; `logEvent` valuing an entry passed with `fair` (also `false`); the fair-value lookup outside its `pcall`.
27. The upkeep moving past a key before its new value is written (an error drops that key's history).
28. Suffix factors merged into the last scan's (per type or per name) instead of replaced.
29. The login job's upkeep not pruning sales, or not removing snapshots over 3 days old.
30. The commit writing `db.h`, `db.sales` or the old snapshot's strings before `apply`.
31. The half rule as `>` (exactly half no longer pairs); late counted for a band other than 0; the Snipe-row tooltip taking the link's suffix; the post fill valuing each post inside its loop; Ideas' `x.sold` left empty; a base item's flood entry under its first row's suffix name; the `usual` phase keeping its context after a memo wipe.
32. Suffix factors read under one type for every item (a cloth Knight takes plate's factor); Ideas' `x.sold` read by the link key (a suffix item loses its sales); `mine` listing an open ask twice (two vanished listings at one ask both excluded); a time-left value outside 1-4 counted as 4 instead of `other`.

### 10.8 Acceptance lines (ledger 163)

- ≥ 95% of the real-scan Plate replay rows priced after one scan (10.3), fresh and upgrade, warm and cold.
- After a simulated /reload every listing's suffix is read back from `snap`, and a sale of one suffix is detected while another suffix of the same item relists (10.2).
- The 14-day simulation keeps `snap` ≤ 0.8 MB and the file ≤ 3 MB (10.5).
- 5 ms slices hold for the scan, the snapshot write, the upkeep and the index build (10.2).
- All suites green; luac clean; layout lint as before; every mutation in 10.7 caught.
- `git diff` shows the Buy OnClick line and SellUI's restricted lines unchanged (no UI file changes at all).
- One request per press; nothing sent from events, timers, OnUpdate or OnShow.

---

## 11. In-game checklist: content for `docs/V2_PHASE2A_TEST.md` (ledger 164)

Write it like `docs/V2_PHASE1_TEST.md`: a short intro (QuickFlips now keeps your last scan with every listing's suffix, sees sales between two scans even hours apart, and keeps price history per item only, which shrinks the saved file), "Before you start", a numbered table (Where / Do this / Looks right if), notes, and "When you're done". Every step sends nothing beyond the click or key press it names.

**Before you start**
1. With the game at the character screen or closed, look at the size of `WTF\Account\<your account>\SavedVariables\QuickFlips.lua` in File Explorer and write it down (about 2.7 MB). A copy of this file from before this update already exists. To undo the one-time update below, put back that copy and the previous QuickFlips files together: the previous version run on the updated file would delete all its price history at the next login.
2. `/console scriptErrors 1` if it is not still on. Your Next key is written as **F**.

**Checks (about 40 minutes, most of it waiting between the two scans)**

| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | anywhere | Type `/reload` | no freeze; the game is playable at once. Within a few seconds the one-time update has run |
| 2 | anywhere | Type `/run local n=0 for k in pairs(QuickFlipsDB.h.F) do if k:find(":") then n=n+1 end end print(n, QuickFlipsDB.v, QuickFlipsDB.sold)` | it prints `0 2 nil`. `/qf stats` shows `faction AH 4184 items` (or close: one per item, no longer one per item and suffix). **Write down** the `saved data:` line |
| 3 | Snipe tab | Press **F** on Plate (1 search) | the same kind of list as before the update: values come from the same data until your next scan |
| 4 | at the AH | Click **Scan** once (1 full scan). Wait for "Scan done", then `/qf stats` | `snapshot: … listings in … groups over … items, about 0.5-0.7 MB, … ago`; `last scan: first scan here, no pair`; `time left (last scan): 1: …, 2: …, 3: …, 4: …, other: 0`. **Write down** the snapshot line and the time-left line (the `other` count must be 0) |
| 5 | anywhere | Type `/run for n,v in pairs(QuickFlipsDB.sfx.F["4.4"] or {}) do if n:find("Champion") or n:find("Defender") or n:find("Knight") or n:find("Physician") then print(n,v) end end` | up to four lines such as `of the Knight 1.31:87` (factor : samples). **Write them down** |
| 6 | Snipe tab | Press **F** on Plate (1 search); hover a row whose suffix printed a factor that isn't 1.00 | the tooltip shows a `Suffix` line, for example `of the Knight plate usually lists at 131% of the price of other suffixes`, and its `Fair value` equals the row's |
| 7 | anywhere | Type `/reload`, then `/qf stats` | the `snapshot:` line is the same as in step 4 (read back from the saved file) |
| 8 | at the AH | Wait at least 15 minutes, and less than 2 hours if you can (stay or come back). Click **Scan** (1 full scan), then `/qf stats` | `last pair: N sales seen, gap M min` and `sales seen: … over … items in the last 14 days`. **Write down** N and M. With M under 30 the gap also feeds sell-through; over 12 h it reads 0 sales, which is expected |
| 9 | Snipe tab | Press **F** on Plate (1 search) | some rows' third line names sales (`Some evidence: 4 similar items, 1 sale`), and there may be more stars than in step 6. **Write down** the deal count of the funnel's second line in steps 6 and 9 |
| 10 | Sell tab | Post one item you meant to sell anyway (your click), then type `/run local l=QuickFlipsDB.log local r=l[#l] print(r.e, r.fair, r.fairEv)` | `post` followed by a number and `Some`, `Solid` or `Thin` (or `post nil nil` for an item with no fair value yet) |
| 11 | anywhere | During steps 1, 4 and 8, watch for freezes | no freeze longer than a blink while the scan finishes or after a /reload |
| 12 | anywhere | Type `/dump C_AuctionHouse.GetTimeLeftBandInfo(1)`, then `(2)` and `(3)` (zero requests) | `1800 7200`, `7200 43200`, `43200 172800` (or similar). **Write down** anything else: the sale windows rely on the first number of each |
| 13 | character screen | Log out to the character screen; look at the file size again | about 1.1-1.4 MB (it was about 2.7 MB). **Write it down** |

**Notes**
- A sale is a listing that disappeared between your two scans while it still had time left. Scans don't show sellers, so a cancelled auction can look like a sale; medians keep one odd price from moving fair value.
- Suffix factors compare each suffix with the same items' other suffixes; a factor over 1 raises fair value for that suffix.

**When you're done**: `/reload`; report the file sizes (before-start step 1 and step 13), the `saved data:` line (step 2), the snapshot and time-left lines (step 4), the four factors (step 5), N and M (step 8), the two deal counts (steps 6 and 9), step 12 if it differs, and any Lua error.

---

## 12. Files touched

- **Core.lua**: §6.5 (new and changed functions; deletions).
- **Data.lua**: defaults (§4.6); the job (§7); `partName`, `QF.sfxName`, `QF.sfxOfKey`, `QF.sfxFactor`, `QF.snapListed`, `QF.scanSalePrices`, `QF.needFacts`, `QF.upkeepRunning`; `QF.fair` (§6.6), `QF.market` (sfx), `QF.ideas` (`x.sold`); the tooltip `Suffix` line; `QF.logEvent` and the `OWNED_AUCTIONS_UPDATED` fill (§8); `ADDON_LOADED` (no prune, no synchronous `loadItems`; `partName` built from `db.sfxBonus` before the log and keymap loops, which call `QF.learnSuffix`; job started at the end); `/qf stats` (§5.9).
- **Scan.lua**: §5.
- **Sniper.lua**: `fx.sfx = d.sfx` before `QF.fair` in `judge` (one line).
- **Mail.lua**: `readInbox` works out the fair value of every new sale of a pass (`QF.fairNow`) before it logs any (§8).
- **Ledger.lua, UI.lua, SellUI.lua, MarketUI.lua, LedgerUI.lua, Ideas.lua, IdeasUI.lua**: unchanged.
- **Tests**: core_test, glue_data_scan_test, glue_integration_test, glue_mail_test, glue_sell_test, new glue_budget_test; new `tests/tools/sv_size.lua`, `tests/tools/migrate_report.lua`. glue_sniper_ui_test and the fixtures unchanged.
- **Docs**: `docs/V2_PHASE2A_TEST.md` (§11); `docs/CORE_SPEC.md`'s function list (add §6.5's functions, remove the deleted ones); `docs/GLUE_SPEC.md`'s Data.lua and Scan.lua entries (defaults, the login job, `QF.market`, `QF.logEvent`, the tooltip `Suffix` line, `/qf stats`, the scan's upkeep refusal).

---

## 13. Acceptance (V25 fresh-eyes verification)

- Every ledger item 155-164 is met (the table in §2 points to each).
- Every suite is green, `luac -p` is clean, the layout lint holds only the accepted tab lines.
- Every mutation in §10.7 makes a test fail.
- `tests/tools/migrate_report.lua` on a fresh copy of the user's pre-2a saved file (kept outside the repo) prints the §7.2 numbers and strings, and the idempotency check passes.
- The integration test prints the real-scan coverage (at least 95% in every run) and the fixture snapshot's size; the budget test prints its per-day table and stays under the caps.
- `git diff` shows no change to UI.lua or SellUI.lua (so the Buy OnClick line and SellUI's restricted lines are unchanged); no new globals (the audit test).
- No tool attribution, scratch path or player name in any changed file; no fixture changed.

---

## 14. Decisions and deviations

1. **Own sales stay in the log** and are merged at read time (phase 1's `c.sales`), not copied into `db.sales`. The log is already their saved record and holds the suffix in each flip's key; a copy would count them twice and need its own migration. The design's "sales" layer is `db.sales` plus the ledger.
2. **The relist guard is per item + suffix group, whole group** (§5.4, limit note): any new listing in the group makes every vanished one in it a relist.
3. **Counters keep their 30-minute meaning** (§5.5); sales use every gap the bands allow. Otherwise long gaps, which see sales but no expiries, would push sell-through to 100% and break expected posts and TRAP.
4. **Safety margins**: a 60 s margin on every band window (both scans' data arrive up to about 15 s after the request); no pairing when a scan reads under half the last one's listings; a snapshot older than 3 days is removed.
5. **Phase 1's layer 2 rule stays as the fallback** until a house has a fresh snapshot, so the upgrade loses no price before the first 2a scan.
6. **T per listing is built now** (design 2.4; phase 1 §16 item 2 deferred it to `snap`), and `Core.fair` returns T's p25/p75 ("typical", the ruler's stats). The **Sell suggestion** of design 7's phase 2a bullet moves to phase 3, whose spec defines it with the inputs it needs (similar listings now, same-suffix rivals, "Your usual"); 2a records `fair` on posts and sales so it can be computed then. Fair value, evidence, bands, profit and good-buy-up-to already exist from phase 1.
7. **The suffix factor on real data may be far from the design's ~1.0** for the four Plate suffixes (§6.4 estimate: 1.1-2.2). It is applied as designed; the checklist reports the real values before phase 2b.
8. **Sales omit the group for group `0`**, and the budget's worst case is measured (§9.3) rather than the design's 0.1 MB, which assumed few sales. With every item at the 10-sale cap the file is about 2.9 MB at today's scan size (the simulation, §10.5), and at most about 3.1 MB with every part at its worst at once, before log growth.
9. **The flood list holds base items only** (variant history is gone).
10. **The migration and the daily prune left `ADDON_LOADED`** for the sliced job; scans wait for it (a refusal line only if Scan is clicked within the first seconds).
11. **No new chat lines**: everything new is in `/qf stats`, so nothing is printed unasked.
12. **The similar-items index is the phase 1 memos, pre-warmed in slices**, plus the sliced `facts` decode, finished on demand. A value never depends on whether the index has finished.
13. **Out of phase 2a**: the new look, chips, detail strip and per-search ±X (2b); the Sell suggestion and "Your usual" (3); Price check (4); Explore and "Sells fast" (5); a log trim.

---

## 15. Forever names used

Phase 2a adds no API, event, template or atlas name. The ones it relies on are already used and were checked on the forever branch of Gethe/wow-ui-source in earlier phases:
- `C_AuctionHouse.GetReplicateItemTimeLeft` (Scan.lua), `C_AuctionHouse.GetTimeLeftBandInfo` (Data.lua, SellUI.lua; the checklist's `/dump` only), `C_AuctionHouse.GetReplicateItemInfo` / `GetReplicateItemLink` / `GetNumReplicateItems`;
- `C_Item.GetItemSubClassInfo` (UI.lua), `C_Item.GetItemInfoInstant`, `C_Item.GetItemInfo`;
- `CreateFrame`, `Frame:SetScript("OnUpdate")`, `debugprofilestop`, `C_Timer.After`.

Base 36 uses Lua's own `tonumber(s, 36)` and arithmetic.
