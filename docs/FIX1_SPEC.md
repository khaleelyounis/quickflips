# Fix 1: suffix items get their market value in Snipe

## The bug (found 2026-11-25 from the user's in-game report)
The user's "Plate" search has 4 suffixes. They saw "Lofty Legguards of the Defender" listed at 2g 69s 69c, and these sell for about 9g. It never showed as a deal in Snipe.

The cause is a key mismatch:
- The full scan stores price history under the **link key** (`Core.keyFromLink`, e.g. `10391:b12754`, from the suffix's bonus ID).
- A browse row is identified by its **ItemKey** (`itemID:itemLevel:itemSuffix:pet`, e.g. `10391:60:14333:0`).
- `judge` in Sniper.lua bridges the two only through `db.keymap`, which is learned **only from item searches**. The user's file holds just 92 entries.
- For any other suffix item, the lookup falls back to the plain itemID key, which has no history, so `QF.market` returns nil and the row is never a deal.

Evidence from the user's keymap, where `itemSuffix` is mapped to the link bonus:
- 14332 → 12753;
- 14333 → 12754;
- 14334 → 12755;
- 14328 → 12748 or 12911, so the same suffix can carry more than one bonus.

48 browse keys have `itemSuffix = 0` even though their link carries a bonus. Those rows group several variants together.

## The fix
- **Learn suffix text → bonus IDs** wherever a link and its name are both known, without new API calls:
  - **Scan rows:** the name and cached base already exist for suffix learning (UI2_SPEC A), and the bonus comes from the row's link key.
  - **Item search results** (`ITEM_SEARCH_RESULTS_UPDATED`): use the result's link and name.
  - **Existing `db.keymap` entries** at login, when the name is known.
  
  Store it as `db.sfxBonus[suffixText] = { [bonusKeyPart] = today }`. It stays small: tens of suffixes, each with a few bonuses. Use the same key part format `Core.keyFromLink` produces.
- **Resolve a browse row's market key** in this order:
  1. `db.keymap[row.key]`, learned from an item search (authoritative);
  2. when `row.itemKey.itemSuffix > 0` and the name is known:
     - work out the suffix with `Core.suffixOf(name, base, true)`;
     - try `itemID:b<bonus>` for each bonus learned for that suffix;
     - pick the candidate with history in the current house, and if several have it, the one with the newest day, then the most points;
  3. the plain itemID key, as today.
  
  Cache the results in a session-only table: never write inferred keys into `db.keymap`.
- **Make it one helper**, `QF.marketKeyFor(row or itemKey, name)` in Data.lua, used by Sniper's `judge` and by every other place that maps an ItemKey to a market key. That includes `MarketUI.lua`'s reverse walk where it applies, and the phase 4 code.

## Tests
- **The Lofty Legguards case:**
  - a scan row teaches "of the Defender" → bonus 12754;
  - history exists under `<id>:b12754` with a market value of about 9g;
  - a browse row `{itemID = id, itemLevel = 50, itemSuffix = 14333}` named "Lofty Legguards of the Defender" at 26969c on the user's Plate search (maxPct 0.7, minProfit 1g, 4 suffixes) becomes a deal with that market value;
  - with no sfxBonus entry, it does not (today's behaviour).
- **Edge cases:**
  - two bonuses for one suffix, where only one has history: that one is used;
  - both have history: the newest day wins;
  - `itemSuffix = 0`: no inference;
  - a keymap entry always wins;
  - no new API calls in `judge` (count them);
  - no writes to `db.keymap` from inference.
- **Learning:** from a scan row, from an item search result, and from keymap at login. Writes happen only when an entry is new or its day changed.
- **Checks:** mutation-check the resolution order and the guards. All suites green, `luac -p` clean.
