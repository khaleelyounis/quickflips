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
One string per item key and per AH: points joined by `";"`, each `"d:min:med:n:s:early:late:new"`. All fields are integers and points are sorted by `d` ascending.
- **`d`**: day number (`C.day`).
- **`min`, `med`**: lowest and median unit buyout seen that day.
- **`n`, `s`**: listings and distinct sellers in the latest scan that day.
- **`early`, `late`, `new`**: that day's sums from scan diffs. `early` means the listing vanished while time was left (counted as sold); `late` means it vanished near expiry; `new` means newly seen.

Functions:
- `C.decode(str)`: returns an array of `{d=,min=,med=,n=,s=,early=,late=,new=}`. `""` or `nil` gives `{}`.
- `C.encode(points)`: returns a string. `C.encode(C.decode(x)) == x` for valid `x`.
- `C.commitDay(str, pt, today, keepDays)`: `pt` holds today's fields (no `d`) and returns the new string.
  - If the last point is today: `min` is the lower of the old and new values (ignoring 0 or nil), `med`, `n` and `s` take the new values, and `early`, `late` and `new` are added.
  - Otherwise it appends `{d=today, ...}`.
  - Then it drops points with `d < today - keepDays + 1`. It may return `""`.
- `C.prune(h, today, keepDays)`: `h` is a table `key -> str`. It drops old points in place, deletes keys left empty, and returns the number of keys deleted.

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

### Market value
- `C.marketValue(a)`: `a = {sold = {copper,...} or nil, hist = str or nil, lastSale = copper or nil, today = day, minDays = 3}`. Returns `value, source, samples`, taking the first of these that applies:
  1. If `#sold >= 3`: `C.median(sold)`, `"E"`, `#sold`.
  2. If there are at least `minDays` points with `d > today-7`: the median of their `min`, `"M"`, the point count.
  3. If `lastSale` is set: `lastSale`, `"S"`, 1.
  4. Otherwise `nil`.
- `C.pushSold(str, price, keep)`: `str` is a comma list of the last early-vanish prices. It appends `price`, keeps the newest `keep` (default 10), and returns the new string. `C.soldList(str)` returns an array of numbers.

### Deal maths
- `C.deal(p, o)`: `p` is the listing price in copper. `o` has these fields:
  - `market` (required);
  - `cut` (0.05 faction, 0.15 goblin);
  - `deposit` (copper per post);
  - `str` (nil means 0.5);
  - `samples` (nil means 0);
  - `vendor` (vendor sell price, may be nil);
  - `copperOK` (bool).

  Calculation:
  - `S = copperOK and market or C.floorSilver(market)`
  - `posts = math.min(1/str, 3)`
  - `net = math.floor(S*(1-cut)) - math.floor(deposit*posts + 0.5)`
  - `profit = net - p`; `roi = profit / p`, or `nil` if `p` is 0
  - `confidence = math.min(1, samples/5)`; `score = profit * confidence`

  Returns `{profit, roi, net, posts, confidence, score, vendorFlip, vendorProfit}`. `vendorFlip = vendor ~= nil and vendor > p`, with `vendorProfit = vendor - p` when it is a vendor flip.
- `C.maxBuy(R, o)`: returns `math.floor(net / (1+R))`, using the same `o` and `net` as `C.deal`.
- `C.isHit(p, d, rule)`: `rule = {minProfit=, maxPct=, minConfidence=0.4, market=}`.
  - If `d.vendorFlip`, it returns `true`.
  - Otherwise it returns `true` only when all of these hold:
    - `d.profit >= minProfit`;
    - `p <= market*maxPct`, when `maxPct` is set;
    - `d.confidence >= minConfidence`.
- `C.depositEstimate(vendor, dur, k, goblin, copperOK)`: `k` is `{[1]=,[2]=,[3]=}` multipliers.
  - The estimate is `math.floor(vendor * k[dur] * (goblin and 5 or 1))`.
  - The minimum is 100, or 1 when `copperOK`.
  - A nil vendor counts as 0.

### Sniper (manual: one key press = at most one query)
- `C.browseDiff(prev, rows)`: `prev` maps key to `"min:qty"` (may be nil); `rows` is an array of `{key=, min=, qty=}`.
  - It returns `nextMap, flagged`. `flagged` is an array of `{key=, why=}` in the order of `rows`.
  - `why` is `"new"` if the key is not in `prev`, `"cheaper"` if `min` dropped, or `"more"` if `qty` rose (in that priority).
  - Unchanged rows aren't flagged. An unchanged second pass flags nothing.
- `C.pressNext(st, ahOpen, ready, n)`: `st = {i=}` is the index of the last search sent, or 0.
  - Returns `"closed"` if `not ahOpen`.
  - Returns `"none"` if `n == 0`.
  - Returns `"busy"` if `not ready`; nothing is queued and `st` is unchanged.
  - Otherwise it sets `st.i = st.i % n + 1` and returns `"query", st.i`.

### Full-scan diff (supply and demand)
- `C.scanDiff(prev, cur)`: both map a fingerprint to an entry `{key=, seller=, buyout=, bucket=}`.
  - The fingerprint is `C.fingerprint(key, seller, buyout, count)`, which is `key.."|"..seller.."|"..buyout.."|"..count`.
  - `bucket` is the AH time-left band: 1 = short (under 30 min), 2, 3, 4 = longest.
  - Returns `byKey`, a table mapping key to `{new=0, early=0, late=0, earlyPrices={}}`:
    - **New:** a fingerprint in `cur` and not in `prev` adds 1 to `new`.
    - **Vanished:** a fingerprint in `prev` and not in `cur` is one of these:
      - **relist:** if the same `key` and `seller` has a fingerprint in `cur` that isn't in `prev`, it is not counted at all. An empty or nil `seller` (Forever hides owners) never counts as a relist;
      - **late:** otherwise, if `bucket == 1`, it adds 1 to `late`;
      - **early:** otherwise it adds 1 to `early`, and the unit buyout (`buyout`) is appended to `earlyPrices`.
  - The caller only calls this when the two scans are at most 30 minutes apart.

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
- `C.volatilityLabel(v)`: `"-"` for nil, `"Low"` below 0.1, `"Medium"` below 0.25, else `"High"`.
- `C.trendText(t)`: nil for nil; the rounded percentage of `|t|`; `"0%"` when that is 0; otherwise green `"|cff1eff00+N%|r"` up or red `"|cffff4a3a-N%|r"` down. (A sign, not an arrow: the arrow glyphs of the mockup are not in the game font as far as is known.)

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
- **expired / cancel:** take the oldest lot with `posted=true`, if there is one. Then `sunk += cost or 0` and `posted = false`.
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
- `info`: name -> `{ market = { F, G }, src = { F, G }, st, sold, vendor, base, slot }`: both houses' `QF.market` value and source letter, this house's `C.stats`, this house's early-vanish prices (`C.soldList`), the vendor price and base name (`GetItemInfo`), and the equip slot's label (`GetItemInfoInstant`'s equipLoc as its global string, cached per name; nil for none). `market` and `src` are always tables; any value may be nil;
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
| GOBLIN AH | an open lot with market values from scans (source not `"S"`) in both houses, where the other house's `C.netSale(market, cut) - its 24 h deposit` is above 0 and `>= 1.1 x` this house's (in integers: `b * 10 >= a * 11`) | `b - a` |

Cards are sorted by kind in the order above (the mockup's), then `score` descending, then `id`. A card is left out while `dismissed[id]` is `day .. "|" .. title` with this title; `I.build` deletes entries 7+ days old (`today - day >= 7`) and malformed ones, so a card comes back on day 7, or at once when its title changes.

**`I.dismiss(dismissed, card, today)`** sets `dismissed[card.id] = today .. "|" .. card.title`.

## Tests
`tests/run.lua` loads `Core.lua`, `Ledger.lua` and `Ideas.lua` into `ns` (each file it loads gets the purity check) and runs `tests/core_test.lua`, `tests/ledger_test.lua` and `tests/ideas_test.lua`; change it only to add a pure file or its tests. Each test file sees `ns`, `T(name, fn)`, `eq(actual, expected, msg)`, `near(actual, expected, eps, msg)` and the standard library.

Every function above has at least one test, and these cases are required:
- the `keyFromLink` examples and the uniqueID/linkLevel invariance;
- encode/decode round trip;
- `commitDay` merging the same day, appending a new day, and trimming;
- `prune` deleting empty keys;
- `marketValue` taking each source in turn, plus the `nil` case;
- `deal` boundaries: `str` nil, `posts` capped at 3, and the vendor flip;
- `maxBuy`;
- an unchanged second `browseDiff` pass flagging nothing;
- the `pressNext` rules: closed, busy (no state change), and wrap-around;
- `scanDiff` new, early, late and relist;
- `replay`: buy then post then sold, post with no buy (farmed), post then expired then post then sold (both deposits counted), cancel cost, and two lots of the same name matched FIFO;
- the `csv` quoting;
- `tests/ideas_test.lua`: each Ideas rule at its threshold and just below it, and silent on thin data; ids; the dismissal expiry and title change; the sort; REPEAT WINNER's maxPct, FOCUS's per-day and GOBLIN AH's cut and deposit maths.
