# QuickFlips pure core: spec

`QuickFlips/Core.lua`, `QuickFlips/Ledger.lua` and `QuickFlips/Ideas.lua` are **pure Lua 5.1**. They run unchanged inside WoW and under `lua5.1 tests/run.lua`.

## Rules for both files
- First line: `local _, ns = ...`. Each file exports one table: `ns.Core = C` or `ns.Ledger = L`.
- Use only `string`, `table`, `math` and the base functions (`pairs`, `ipairs`, `tonumber`, `tostring`, `type`, `select`, `next`, `unpack`, `error`, `assert`, `pcall`, `setmetatable`, `getmetatable`, `rawget`, `rawset`).
- Never use WoW globals (`strsplit`, `wipe`, `tinsert`, `C_*`, `GetTime`, `GetServerTime`, `time()`, `date()`, `print`, `_G`).
  - Time is always passed in as an argument, in epoch seconds.
  - The test runner loads each file in a sandbox that errors on any unknown global read or write, and greps for the banned names.
- No Lua 5.2+ syntax: no `goto`, `//`, `bit32` or `utf8`, and no integer division operator. Use `math.floor`.
- Money is an integer number of copper. 1 silver = 100, 1 gold = 10000.
- Keep it small. No classes, no metatables for objects, no speculative options.

## Core.lua (`ns.Core`, called `C` below)

### Money and time
- `C.floorSilver(c)`: returns `c` rounded down to a whole silver (a multiple of 100). Forever item auctions may reject copper.
- `C.day(t)`: returns `math.floor(t / 86400)`.

### Item keys
- `C.keyFromLink(link)` turns an item link or bare item string into a stable key. It returns `nil` for anything it can't parse.
  - It accepts `"|cffxxxxxx|Hitem:...|h[Name]|h|r"` and bare `"item:..."`. Item string fields are colon-separated and **may be empty**: `item:itemID:enchantID:gem1:gem2:gem3:gem4:suffixID:uniqueID:linkLevel:specializationID:modifiersMask:itemContext:numBonusIDs:bonusID1:...`. Split explicitly; empty fields count as positions.
  - The key is `tostring(itemID)`, then `":s" .. suffixID` if suffixID is non-empty and non-zero, then `":b" .. bonusIDs` if numBonusIDs > 0. The bonus IDs are sorted ascending as numbers and joined with `"."`.
  - These fields are **ignored**: enchant, gems, uniqueID, linkLevel, specializationID, modifiers, context, everything after the bonus IDs.
  - Battle pets: `"|Hbattlepet:speciesID:..."` gives `"p:" .. speciesID`.
  - Examples:
    - `item:10259::::::::14:1485::1:1:12753` gives `"10259:b12753"`. Field 7 is empty, so there's no suffix part.
    - `item:15420:0:0:0:0:0:1017:12345:30:0:0:0:0` gives `"15420:s1017"`.
    - The same item with a different uniqueID or linkLevel gives the same key.
- `C.itemIDFromKey(key)`: the leading number, or `nil` for pet keys.
- `C.itemKeyString(k)`: turns an AH ItemKey table `{itemID, itemLevel, itemSuffix, battlePetSpeciesID}` (missing fields count as 0) into `"id:lvl:suffix:pet"`. Used only to tell browse rows apart.
- `C.suffixOf(name, base, isVariant)`: the suffix text of an item name, or nil. With `base` known and `name` starting with `base .. " "`, the rest of the name; otherwise, only when `isVariant` (a browse row with `itemSuffix > 0`), the last `" of ..."` tail; otherwise nil, so "Robe of Power" never gives "of Power" (docs/UI2_SPEC.md).

### Daily history codec
One string per base item (an itemID, or `p:<species>` for a battle pet; v2 phase 2a: no item + suffix keys) and per AH: points joined by `";"`, each `"d:min:med:n:s:early:late:new"`. All fields are integers and points are sorted by `d` ascending. Trailing fields equal to 0 are not written, but a point always has at least 4 fields.
- **`d`**: day number (`C.day`).
- **`min`, `med`**: lowest and median unit buyout seen that day.
- **`n`, `s`**: listings and distinct sellers in the latest scan that day.
- **`early`, `late`, `new`**: that day's sums from scan diffs. `early` means the listing vanished while time was left (counted as sold); `late` means it vanished near expiry; `new` means newly seen.

Functions:
- `C.decode(str)`: returns an array of `{d=,min=,med=,n=,s=,early=,late=,new=}`, reading 4 to 8 fields per point (a missing field is 0; a point of 3 or 9 fields is skipped). `""` or `nil` gives `{}`.
- `C.encode(points)`: returns a string, trailing zero fields dropped, never under 4 fields. `C.encode(C.decode(x)) == x` for a trimmed `x`; an old 8-field string re-encodes trimmed.
- `C.commitDay(str, pt, today, keepDays)`: `pt` holds today's fields (no `d`) and returns the new string.
  - If the last point is today: `min` is the lower of the old and new values (ignoring 0 or nil), `med`, `n` and `s` take the new values, and `early`, `late` and `new` are added.
  - Otherwise it appends `{d=today, ...}`.
  - Then it drops points with `d < today - keepDays + 1`. It may return `""`.
- `C.isVariantKey(k)`: true for an item + suffix key (`^%d+:`).
- `C.trimHistory(k, v, today, keepDays)`: one `h` entry trimmed and pruned to keepDays; nil for a variant key or when no point is left. Idempotent.
- `C.upkeep(db, today, keepDays)`: the one-time migration and the daily prune in one synchronous pass (Data.lua's login job runs the same steps in 5 ms slices; tests and `tests/tools/migrate_report.lua` use this one): history through `C.trimHistory`, sales through `C.salesPush`, `db.sold` converted by `C.soldToSales` and removed, snapshots `C.snapFresh` no longer holds removed, then `v = 2` and `pruned = today`. A second run changes nothing.

### Snapshot and sales (v2 phase 2a, docs/V2_PHASE2A_SPEC.md 4.1, 4.2, 5.4)
- `C.BAND_MIN = { [0] = 0, 1800, 7200, 43200 }` and `C.bandOf(left)`: replicate time-left 1-4 to bands 0-3, anything else 0. Never fed an item search's 0-3 value.
- `C.b36(n)`: a non-negative integer in base 36 (`0-9a-z`). Decoding reads 6 digits at a time, so prices past 2^32 copper stay exact.
- `C.snapEncode(groups)` / `C.snapDecode(str)`: `{ [group] = { unit * 4 + band, ... } }` to and from `"group=tok,tok;group=tok"`, group `0` first, then string order, tokens ascending; empty groups are not written; `snapDecode(nil)` is `{}`. `C.snapPrices(str)`: every listing's unit price, sorted.
- `C.snapFresh(snap, today)`: the snapshot's day is within 3 days (it may still weigh layer 2).
- `C.snapDiff(old, new, gap, mine, was)`: one base item's pair. Listings match by price, bands high to low (a band only falls); `was` is the old scan's unread rows' prices (ledger 226): at a price where the item has no more new listings than `was` has rows, they are those rows read now (neither new nor a relist); where it has more, `new` loses one per row but every one of them is a relist for its group (which is new is unknown); a vanished one is yours or a row this scan could not read (its price in `mine`, consumed once), a relist (its group has a new listing), sold (`gap + 60 < C.BAND_MIN[band]`), late (band 0 and gap at most 1800 s) or not counted. Returns `{ early, late, new, sales = { { p, g } } }`.
- `C.salesList(str, today)` / `C.salesPush(str, today, adds)`: `"day:price[:group]"` joined by `","`, oldest first, `:group` left out for group `0`; only days after `today - 14`, at most the 10 newest. `C.soldToSales(sold, sales, today)`: one house's old `db.sold` into its sales map, dated today.
- `C.sfxSamples(tok, med, nameOf)`: one item's ratios of each suffix name's median over the item's median of every listing; groups sharing a name are pooled; under 2 names give none. `C.sfxFactor(samples)`: their median, clamped 0.25-4, 2 decimals; nil under 10 samples.

### Statistics
- `C.median(list)`: works on a sorted copy. With an even count it returns `math.floor((a+b)/2)`. An empty list gives `nil`.
- `C.quantile(list, q)`: nearest rank on a sorted copy, `sorted[max(1, ceil(q*n))]`. An empty list gives `nil`.
- `C.str(early, late)`: `(early+1)/(early+late+2)`.
- `C.stats(str, today)`: uses points with `d > today-14`, and returns `{days, salesPerDay, str, obs, trend, volatility, listings}`.
  - `days`: number of such points (observed days).
  - `obs`: the summed `early + late` (how many disappearances `str` rests on).
  - `salesPerDay`: sum of `early` divided by `days`, or `nil` if `days` is 0.
  - `str`: `C.str` of the summed `early` and `late`.
  - `trend`: median of `min` over points with `d > today-7`, divided by the median of `min` over the 14 days, minus 1. `nil` unless each window has at least 3 points.
  - `volatility`: `(quantile(mins,0.75) - quantile(mins,0.25)) / median(mins)` over 14 days. `nil` under 4 points.
  - `listings`: `n` of the latest point.
- `C.daysToSell(cheaper, salesPerDay)`: `(cheaper+1)/salesPerDay`, or `nil` if `salesPerDay` is nil or 0.

### Retired
- The market value `C.marketValue` (sources E, M, S), `C.deal` and `C.isHit` were retired in v2 phase 1: the fair value below replaces them.
- `C.prune`, `C.pushSold`, `C.soldList`, `C.fingerprint` and `C.scanDiff` were retired in v2 phase 2a: `C.trimHistory`, the sales codec and `C.snapDiff` replace them.

### Fair value (v2 phase 1, docs/V2_PHASE1_SPEC.md 5)
`C.itemEncode` / `C.itemDecode` (the `db.items` string), `C.simGroup`, `C.near`, `C.ownLayer`, `C.fair`, `C.band`, `C.profit`, `C.goodBuy`, `C.verdict`, `C.rowOrder`, `C.insertSorted`, `C.ARMOR_SLOTS`, `C.armorFilters`, `C.fits` and `C.nextAction`, as V2_PHASE1_SPEC.md 5.10 defines them, with phase 2a's changes (V2_PHASE2A_SPEC.md 6.2-6.5):
- `C.ownLayer(hist, today, asks, price, listed)`: with `listed` (the snapshot's sorted prices) the weight is its listings less one per open ask and one at the judged price, matched by price (`>= 3`, max 10), and `list` holds them; `listed` nil keeps phase 1's rule.
- `C.fair(L)`: T holds each price of `own.list` (else `own.med`); `p25` and `p75` of T when it has 3 or more; `L.factor` scales the weighted value only (evidence, T and the snipe test stay unscaled); returns `factor`.
- `C.usual` is retired (ledger 222): gear takes `C.fairSfx`; `C.fair` with `C.ownLayer` and no similar items prices every other good (pets, recipes, misc).

### Suffix-first fair value (ledger 222-224, docs/V2_SELL_FOCUS_SPEC.md 23)
Every price is a logarithm. A key is an item + suffix name (`"0"`: none). `C.SFX = { H = 172800, K = 1, RHO = 0.9, NCAP = 5 }`; `d(age) = 0.5 ^ (age / H)`; `shrink(m, n, prior) = (n m + K prior) / (n + K)`, a missing m passing the prior and a missing prior passing m; medians here are unfloored.
- `C.liveView(prices, t, judged)`: one market look at a key, `prices` the others' unit prices it showed (a scan or an item search: every listing; a browse row: its cheapest only). With `judged`, one listing at that price leaves first (a listing never prices itself). Returns `{ m = median, w = min(#prices, NCAP), t }`, or nil when none is left.
- `C.fairSfx(o)`: `o = { t, sfx, items = { [1] = the judged item, [2..] = its similar items }, factor = { [name] = factor } }`, an item `{ [name] = { view, outs = { { ask, out, t } } } }` (`out` "sold", "seen" (another seller's sale your scans detected, ledger 226: weighed as "sold"), "expired" or "cancel"). A key's KV: the weighted mean of log(view.m) (weight view.w x d) and log of each sale's ask (weight d); each expiry or cancel at log(RHO x ask), weight d, joins only where it is under the rest. `B(i)` = the weighted mean of KV - log F over an item's suffixes with a factor (the judged item's own suffix left out); `P0` = median of B over the items + log F(yours) (F("0") = 1, and F("?") = 1 for a suffix that is not known, the base value; no factor for yours: no P0); `P1` = shrink(median of the similar items' KV for your suffix, n1 = sum of min(weight, 1), P0); the judged key's expiries join only under `shrink(its rest, P1)`; `v = shrink(its KV, its weight n2, P1)`; `f.v = floorSilver(floor(exp v))`. Shares: `s2 = n2 / (n2 + K)` (1 with no P1, 0 with no evidence of the key), `s1 = (1 - s2) n1 / (n1 + K)` (1 - s2 with no P0, 0 with no similar item of your suffix), `s0` the rest; `layer` = the largest ("item", "similar", "other"; ties to the first). Evidence: round(n2) >= 3 Solid, round(n2) >= 1 or round(n1) >= 3 Some, else Thin, one step lower when T (the similar items' values for your suffix and this key's view) has 3 or more and p75 > 3 x p25 (interpolated quantiles); below Thin `why = "vary"`; no level at all `why = "none"`. Also returns `n2, n1, nsim, own (m, w, nl, ns, ne), p0, p1, factor, mid` (exp of the similar items' median), `simAt` (their indices), `lo, hi, p25, p75` of T.
- `C.liveEncode(t, n, prices)`: `"<t>:<n>:<p1>,<p2>,..."`, the 10 cheapest, sorted (the input is not changed); `C.liveDecode(s)` returns `{ t, n, prices }`, nil for anything else.
- `C.sellPrice` (Sell spec 22.1, 23.5): rule 214 follows the cheapest exact listing whatever its ratio to fair, except a lone one (`r.exactN` would be 1) only up to 1.25 x fair (decision D1: `xn == 1 and x * 4 > fair * 5` sets `r.over = x` and the price is as without it; `r.exact`, `r.exactN` unset); 2 or more listed are followed at any ratio; with no fair value it always follows. Quick is never above Suggested: `r.quick = min(r.quick, target)` before flooring, `r.quickCap = true` when that lowered it.

### Deal maths
- `C.maxBuy(R, o)`: returns `math.floor(net / (1+R))` (Ideas.lua's REPEAT WINNER). `o = {market, cut, deposit, str, copperOK}`:
  - `S = copperOK and market or C.floorSilver(market)`; `posts = math.min(1/str, 3)` (`str` nil means 0.5);
  - `net = math.floor(S*(1-cut)) - math.floor(deposit*posts + 0.5)`.
- `C.depositEstimate(vendor, dur, k, goblin, copperOK)`: `k` is `{[1]=,[2]=,[3]=}` multipliers.
  - The estimate is `math.floor(vendor * k[dur] * (goblin and 5 or 1))`.
  - The minimum is 100, or 1 when `copperOK`.
  - A nil vendor counts as 0.

### Sniper (manual: one key press = at most one query)
- `C.browseDiff(prev, rows)`: `prev` maps key to `"min:qty"` (may be nil); `rows` is an array of `{key=, min=, qty=}`.
  - It returns `nextMap, flagged`. `flagged` is an array of `{key=, why=}` in the order of `rows`.
  - `why` is `"new"` if the key is not in `prev`, `"cheaper"` if `min` dropped, or `"more"` if `qty` rose (in that priority).
  - Unchanged rows aren't flagged. An unchanged second pass flags nothing.
- `C.crowd(d)` (ledger 225, docs/V2_SELL_FOCUS_SPEC.md 24): for a row entry with a star (★ or ☆) that is not left out, the count of its item + suffix's listings by other sellers (`d.seen.n`, the row's item search answer, else `d.row.qty`) when it is 2 or more; else nil. A warning only: `C.rowOrder` never reads it.
- `C.nextAction(st, ahOpen, ready, n, now)` (v2 phase 1; replaces `C.pressNext`): the first that applies of `"closed"`, `"none"`, `"busy"` (nothing is queued and `st` is unchanged), `"wait"` (a page asked for under 5 s ago), `"more"` (Snipe owns an incomplete browse), `"again"` (its browse was replaced), else `st.i = st.i % n + 1` and `"query", st.i`.

### Market view (phase 4, docs/PHASE4_SPEC.md)
- **Hour rows.** A string of 24 fields `"a:b"` (server hours 0-23) joined by `","`, two counters per hour. Scan.lua keeps one table per day: `rows[day] = { m = <minutes:pairs row>, [classID] = <new:early row> }`.
  - `C.hourDecode(str)`: returns two arrays `a, b` indexed 0-23. A nil, empty or short row reads as zeros; fields past 24 are ignored.
  - `C.hourAdd(str, hour, x, y)`: adds `x` and `y` to that hour's counters and returns the new 24-field string.
  - `C.pruneDays(rows, today, keepDays)`: deletes days `< today - keepDays + 1` in place.
  - `C.hourTotals(rows, today, keepDays, cls)`: sums the days in `(today - keepDays, today]`. Returns `{new, early, mins}` (arrays 0-23; `new`/`early` for class `cls`, or all classes when `cls` is nil), `minutes` (all observed minutes) and `days` (days with a minutes row).
- `C.pushTop(list, x, n, field)`: `list` is sorted by `x[field]`, largest first. Inserts `x` after its equals and keeps at most `n` entries; `x` is dropped when it would land past `n`. O(n) per call, so a top list is kept during a time-sliced pass with no sort at the end.
- `C.floodRatio(str, today)`: today's listing count `now` (the point with `d == today`) against the average `n` of the earlier points with `today-14 <= d < today`. Returns `now * days / sum` when `now >= 5`, `days >= 3` and `now * days > 2 * sum` (more than 2x, compared in integers so 2.0x exactly is no flood); otherwise nil.
- `C.isTrap(item, st)`: `item` is the `L.byItem` row for the name (or nil), `st` is `C.stats` (or nil). Returns `true, reason` when:
  - `item.n >= 2` and `item.medianROI < 0`: reason `"median ROI -12% over 3 flips"`; else
  - `st.obs >= 5` and `st.str < 0.2`: reason `"sell-through 14% over 5 observations"`.
  - Otherwise `false`.
- `C.trendText(t)` (reworded in v2 phase 4 for Price check's trend line): nil for nil; `p` = the rounded percentage of `|t|`; `"flat"` when `p` is 0; else `"up p%"` or `"down p%"`, no colour codes (the caller colours the line). `C.volatilityLabel` went with the Market tab.

### Price check (v2 phase 4, docs/V2_PHASE4_SPEC.md 17.1)
- `C.nameMatches(want, list, limit, more)` -> `out, total, done`: `want` trimmed and lower-cased; under 2 characters `{}, 0, true`. `list` = `{ { id, name, low } }`. Tiers: 1 `low == want`, 2 `low` starts with `want`, 3 a word of `low` starts with it, 4 anywhere; each entry in its first tier only; each tier A-Z by `low`, then by id. `out` = the first `limit`; `total` = every match looked at. `more` (optional, the glue's clock) is called after every 500 entries while entries remain; false stops the pass (`done` false).
- `C.splitName(text, suffixes)` -> `base, sfx`: the longest name in `suffixes` that ends `text` after a space, any case; `base` trimmed, `sfx` as listed; none or nothing before it: `text, nil`.
- `C.crowding(hist, scanDay, now)` -> `t`: `{}` without `scanDay`; else `t.now`, and `t.days`, `t.sum` over the points with `scanDay - 14 <= d < scanDay` (`C.floodRatio`'s window); with 3 or more days `t.usual = sum / days`, `t.ratio = now / usual`, `t.flooded` = `now >= 5 and now * days > 2 * sum`, `t.few` = `usual >= 4 and ratio <= 0.5`.
- `C.paceText(n, days)`: nil for no sale; `per = n / days`: `"about N a day"` (per >= 1), `"about N a week"` (per x 7 >= 1), else `"about 1 every N days"` (each rounded half up).
- `C.moveWord(p25, p75)`: nil unless both and `p25 > 0`; `p75 / p25` under 1.3 `"A little"`, under 2 `"Some"`, else `"A lot"`.
- `C.dayBars(hist, today, keepDays, n, W)` -> `bars, lo, hi`: the newest `n` points with `d > today - keepDays` and `min > 0`, oldest first, each `{ d, lo = min, hi = max(min, med), n, x0, x1 }` on one scale over the drawn bars (`x(p) = floor((p - lo) / (hi - lo) * W + 0.5)`, at least 2 px, kept inside W); no span: `floor(W / 2) - 1 .. + 1`.
- `C.searchFinds(s, q, it)` -> `true`, or `false, step` (docs/V2_PHASE5_SPEC.md 6.4; one copy for both phases): would saved search `s` (recorded as `q`, the way Snipe records what it sends) return listing `it = { class, sub, inv, q, req, ilvl, sfx, name }`? Steps: `"type"`, `"quality"`, `"level"` (`C.fits` in three parts), `"name"` (Name has against a known name, plain and lower-cased), `"ilvl"` (a known item level outside `ilvlMin..ilvlMax`, 0 = any), `"suffix"` (a suffix list and no `it.sfx` or one not in it). Unknown facts pass; "Uncollected only" and the deal rule are not checked.

## Ledger.lua (`ns.Ledger`, called `L` below)

Each event has the shape `{t=, e=, name=, amt=, dep=, cost=}`.

**Event types:**
- `"buy"`: `amt` is the price paid.
- `"post"`: `dep` is the deposit; `amt` is the buyout and is informational only.
- `"cancel"`: `cost` is the cancel cost.
- `"fee"` (phase 5): `cost` is what our own Cancel button paid (`GetCancelCost`); the mail's own `"cancel"` still unposts the lot.
- `"expired"`: no amounts.
- `"sold"`: `amt` is the money received in the mail.

**Matching key:** `name` is the full item name, suffix included.

**`L.replay(events)`** (events sorted by `t` ascending). For each `name` it keeps a FIFO list of lots, each `{name, buyT, cost, sunk=0, posts=0, posted=false, farmed=false}`.
- **buy:** append a new lot.
- **post:** take the oldest lot with `posted=false`. If there is none, append a farmed lot `{cost=0, farmed=true, buyT=t}` and use it. Then `sunk += dep or 0`, `posts += 1`, `posted = true`.
- **expired / cancel:** take the oldest lot with `posted=true`, if there is one. Then `sunk += cost or 0` and `posted = false`. A lot with an ask adds `{ key, ask, t }` (the mail's time) to `r.cancels` or `r.expires` (ledger 223): the fair value's outcomes.
- **fee:** take the oldest lot with `posted=true`, else the oldest lot, else ignore it. Then `sunk += cost or 0`; `posted` does not change.
- **sold:** take the oldest `posted` lot, else the oldest lot, else a new farmed lot. Remove it and append a flip:
  - `{name, buyT, sellT=t, cost, sunk, net=amt, posts, farmed}`
  - `profit = amt - cost - sunk`
  - `roi = profit/(cost+sunk)`, or `nil` if that sum is 0
  - `held = t - buyT`

Returns `{flips = {...}, open = {...}}`. `open` holds the remaining lots, oldest first, across all names.

**Other functions:**
- `L.summary(flips, now, days)`: considers only non-farmed flips with `sellT > now - days*86400`, or all of them if `days` is nil. Returns `{n, profit (sum), wins (profit > 0), winRate (nil if n is 0), medianROI, medianHold}`. The medians follow the same rule as `C.median`, but on plain numbers: an even count gives the plain average, not floored.
- `L.openStats(open, now)`: returns `{lots, tiedUp, stale}`. `tiedUp` is the sum of `cost + sunk`. `stale` counts lots with `now - buyT > 7*86400` or `posts >= 3`.
- `L.subjectPattern(fmt)`: turns a format such as `"Auction successful: %s"` into an anchored Lua pattern (`^...$`). It escapes magic characters and replaces `%s` with `(.+)`.
- `L.parseSubject(subject, fmts)`: `fmts = {sold=, expired=, won=, removed=}` format strings. Returns `kind, itemName` for the first match, or `nil`.
- `L.csv(flips)`: a header line `name,bought,sold,cost,sunk,net,profit,roi,held_hours,posts`, then one line per flip.
  - A name containing a comma or a quote is quoted, with inner quotes doubled.
  - `roi` uses 2 decimals, or is empty when nil.
  - `held_hours` is `held/3600` with 1 decimal.
  - Lines are joined with `"\n"`.
- `L.sortEvents(log)`: a new array of the log entries whose `name` is a non-empty string, sorted by `t` ascending. Equal `t` keeps log order (stable). The entries are the same tables, not copies.
- `L.newMail(seen, used, subject, money, expiresAt)`: `seen[subject.."|"..money]` is a list of exact mail expiries; `used` is a table the caller makes fresh for each inbox pass. Takes the first stored expiry in the list that is within 120 s of `expiresAt` and not yet in `used`, marks it used and returns false. Otherwise appends `expiresAt`, marks it used and returns true. Why: a re-read of the same mail can be off by up to about a minute (a stale inbox snapshot read after a /reload), while identical mails (copies posted, expired or sold together at one price) can be seconds apart or equal, so each stored expiry may stand for only one mail per pass. The caller feeds a pass's mails in expiry order, so they pair up with the (arrival-ordered) list in order.
- `L.postDuration(left, minS, maxS, elapsed)`: the posted duration index `1|2|3` (7200 / 28800 / 86400 s), or `nil`.
  - With `left` (seconds): the index whose duration is within 600 s of `left + elapsed`.
  - Else with `minS` and `maxS` (a time-left band): the durations `D` with `D - elapsed` in `(minS, maxS + 60]` (time left is never above `D - elapsed`, so a fresh 2 h auction is never a candidate for Long). Exactly one gives its index; none or several give `nil`.
  - Else `nil`.
- `L.byItem(flips)`: non-farmed flips grouped by `name` into `{name, n, profit, wins, medianROI, medianHold, lastSell}` (`wins` counts `profit > 0`; the medians skip nil values and are nil with none; `lastSell` is the newest `sellT`), sorted by `profit` descending, ties by `name` ascending.

## Ideas.lua (`ns.Ideas`, called `I` below; docs/PHASE6_SPEC.md A)

Suggestion cards for the Ideas tab. Pure like the files above; it also uses `ns.Core` (`maxBuy`, `depositEstimate`, `netSale`, `daysToSell`, `isTrap`, `median`, `suffixOf`). `Data.lua`'s `QF.ideas()` gathers the input from data already kept (no request, no AH call) and returns `I.build`'s cards.

**`I.build(input)`** returns the cards `{ id, kind, title, why, score, action }`. `input` holds:
- `now` (epoch seconds), `today` (day number), `house` (`"F"` or `"G"`, where the player is);
- `cut = { F, G }`, `k` (deposit multipliers, as `C.depositEstimate`), `copperOK`;
- `flips`, `open`, `items`: `QF.ledger()`'s `r.flips`, `r.open` and `r.items`;
- `info`: name -> `{ market = { F, G }, src = { F, G }, st, sold, vendor, base, slot }`: both houses' `QF.market` value and source letter, this house's `C.stats`, this house's scan-detected sale prices (`QF.scanSalePrices`), the vendor price and base name (`GetItemInfo`), and the equip slot's label (`GetItemInfoInstant`'s equipLoc as its global string, cached per name; nil for none). `market` and `src` are always tables; any value may be nil;
- `owned`: `{ name, status, yours, low }` per owned auction, `status` as the Sell tab shows it (`"sold"`, `"lowest"`, `"undercut"`, `"unchecked"`);
- `flooded`: this house's `db.flooded.list` (`{ name, n, ratio }`), else empty;
- `hours`: `QF.hours()` (`early` and `mins`, 0-23), or nil;
- `searches`: `db.searches`; `dismissed`: `db.dismissed`.

Missing lists count as empty. Money in titles and reasons reads like `"7g 10s"`. "Yours" below means a name with an open lot (held) or a flip (sold). One card per name and kind, `id = kind .. ":" .. name` (FOCUS: `"FOCUS:slots"`), so the id stays when the title changes.

| Kind | When (all `>=` unless stated) | Score |
|---|---|---|
| REPEAT WINNER | an `items` row with `wins >= 3` and `wins * 3 >= n * 2`, a market value here, and no saved search that has the name, or whose `text` is in the name (any case) with an empty suffix list or one the name contains. `max = C.maxBuy(0.3, {market, cut, deposit = one 24 h deposit here, str = st.str, copperOK})`; `maxPct = floor(max * 100 / market) / 100` must be above 0. Action `{ text = "Create saved search", search = { name, text = base or name, maxPct, suffixes = { C.suffixOf(name, base) } } }` | the item's profit |
| UNDERCUT | an `owned` entry with status `"undercut"` and a `low`. The reason adds the days to sell at the lowest (`C.daysToSell(0, st.salesPerDay)`) and a 24 h deposit when known. Action `{ text = "Open in Sell", name }` | `yours - low` |
| STALE LOT | an open lot held over 7 days (`now - buyT > 7 * 86400`) or posted 3+ times (the oldest such lot per name). The title says "held over a week" and/or "posted N times", never the day count, so a dismissal holds while the lot ages. The reason adds the vendor price and the median of `sold`. Action as UNDERCUT | `cost + sunk` |
| FLOODED | a `flooded` entry that is yours. "until HH:00 server time": the hour with the most `early` per observed minute, when at least 3 hours were observed; otherwise "for now" | `ratio` |
| TREND | yours, `st.trend >= 0.1`, `st.listings <= 3` and a market value here; suggests `floor(1.1 * market)` | `trend` |
| TRAP | `C.isTrap(items row, st)` for a name with an open lot or that a saved search finds (as REPEAT WINNER); the reason is isTrap's | 0 |
| FOCUS | 10+ non-farmed flips with a slot sold in the last 30 days (`sellT > now - 30 * 86400`) across 2+ slots. Per slot, profit per day held = summed profit / max(summed held days, 1/24); the top 3, the best above 0 | 0 |
| GOBLIN AH | an open lot with fair values in both houses, neither on Thin evidence (v2 phase 1; before: source not `"S"`), where the other house's `C.netSale(market, cut) - its 24 h deposit` is above 0 and `>= 1.1 x` this house's (in integers: `b * 10 >= a * 11`) | `b - a` |

Cards are sorted by kind in the order above (the mockup's), then `score` descending, then `id`. A card is left out while `dismissed[id]` is `day .. "|" .. title` with this title; `I.build` deletes entries 7+ days old (`today - day >= 7`) and malformed ones, so a card comes back on day 7, or at once when its title changes.

**`I.dismiss(dismissed, card, today)`** sets `dismissed[card.id] = today .. "|" .. card.title`.

## Tests
`tests/run.lua` loads `Core.lua`, `Ledger.lua` and `Ideas.lua` into `ns` (each file it loads gets the purity check) and runs `tests/core_test.lua`, `tests/ledger_test.lua` and `tests/ideas_test.lua`; change it only to add a pure file or its tests. Each test file sees `ns`, `T(name, fn)`, `eq(actual, expected, msg)`, `near(actual, expected, eps, msg)` and the standard library.

Every function above has at least one test, and these cases are required:
- the `keyFromLink` examples and the uniqueID/linkLevel invariance;
- encode/decode round trip;
- `commitDay` merging the same day, appending a new day, and trimming;
- the trimmed codec (4-8 fields read, trailing zeros dropped) and `trimHistory` (variant keys gone, idempotent);
- the fair-value functions: every threshold boundary, the never-circular rules, the Lofty example and the plate fixture totals (V2_PHASE1_SPEC.md 12.8);
- `maxBuy`;
- an unchanged second `browseDiff` pass flagging nothing;
- the `nextAction` rules: closed, busy (no state change), wait, more, again and wrap-around;
- `snapDiff`: every band window at its 60 s margin, late, band-aware matching, the relist guard per group, your own asks consumed once; `was` once per price, across groups, not a relist when unambiguous, a relist when more are new than rows were unread (a relist in one group, the row read in another at its price); the sales caps; `sfxFactor` at 9 and 10 samples and its clamp; `upkeep` idempotent;
- `replay`: buy then post then sold, post with no buy (farmed), post then expired then post then sold (both deposits counted), cancel cost, and two lots of the same name matched FIFO;
- the `csv` quoting;
- `tests/ideas_test.lua`: each Ideas rule at its threshold and just below it, and silent on thin data; ids; the dismissal expiry and title change; the sort; REPEAT WINNER's maxPct, FOCUS's per-day and GOBLIN AH's cut and deposit maths.
