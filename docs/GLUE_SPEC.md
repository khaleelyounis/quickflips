# QuickFlips phases 1 and 2: in-game glue and UI spec

This spec builds on the pure core (`docs/CORE_SPEC.md`: `ns.Core`, `ns.Ledger`) and the in-game probe results (ledger items 40-54; plan section "Probe results"). Read both first.

**Target:** World of Warcraft: Forever, client 1.60.1 (build 71091), with the retail 12.1.5 UI/API. TOC `## Interface: 16001`; Lua 5.1.

**API ground truth:** Blizzard's generated docs on the `forever` branch: `https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/<X>Documentation.lua`. Local copies of the AH sources and docs were kept locally (`ahsrc`, `docs`), not in the repo.
- Verify every enum and field name there, e.g. `Enum.AuctionHouseFilter.*`, `Enum.AuctionHouseSortOrder.*`, `Enum.ItemClass`, `ItemSearchResultInfo`, `BrowseResultInfo`.
- Never read the local Auctionator, Baganator or Syndicator folders (author request; All Rights Reserved).

## Non-negotiable rules
These are hard rules; the reviewers check every one.
1. **Restricted calls.** Each of our Buy, Post and Cancel buttons is a `Button` from `UIPanelButtonTemplate`, created with **no global name**, `RegisterForClicks("LeftButtonUp")`.
   - Its `OnClick` holds **only** the restricted call (`C_AuctionHouse.PlaceBid(id, buyout)` / `PostItem(...)` / `ConfirmPostItem(...)` / `CancelAuction(id)`), plus pure reads before it if needed.
   - All bookkeeping goes in `PostClick`: disable, logging, state changes, timers, chat output.
   - Never put the call in `pcall`/`xpcall`/`securecall`; never call `:Disable()`, a log function or a timer before it.
   - No restricted call may run from a slash command, event handler, timer, `OnUpdate`, key binding or macro.
   - One click is at most one restricted call.
   - (P8 was blocked by work done before the call; P13 passed with this exact pattern.)
2. **Queries.** Every server query (`SendBrowseQuery`, `RequestMoreBrowseResults`, `SendSearchQuery`, `SendSellSearchQuery`, `ReplicateItems`, `QueryOwnedAuctions`) runs from a key press, click or typed slash command, at most one query per press.
   - **One exception (ledger 208, user-requested; docs/V2_SELL_FOCUS_SPEC.md 21.1):** when an item comes into view in Sell's In your bags, SellUI.lua sends at most one search for that item by itself (Check nearby now's browse for gear, else Check this item now's search), at once, or once on `AUCTION_HOUSE_THROTTLED_SYSTEM_READY` if that item is still the one in view and the page is shown. Never with the AH closed or the page hidden, never twice for one arrival, never for a stack or a posted or posting item, not within 60 s of the same kind of check of that item, and never a queue. Restricted calls are never automatic.
   - Never queue a query for later, never repeat on a timer, never query while the AH is closed.
   - Before a browse/search query, check `C_AuctionHouse.IsThrottledMessageSystemReady()`. If it isn't ready, show "busy" and do nothing (`Core.nextAction` encodes this for the Next press).
3. **Full scan cooldown.** `ReplicateItems` runs at most once per 900 s. Save `db.lastScan = GetServerTime()` at call time and refuse within 900 s, even after `/reload`.
4. **Frame budget.** Scan processing is time-sliced: keep working while `debugprofilestop() - t0 < 5` ms, then yield to the next frame (`OnUpdate` on our own frame). 214,776 rows took 875 ms in one frame in the probe.
5. **No taint of Blizzard's AH.**
   - Never call methods on, set fields of, replace scripts on, or `hooksecurefunc` anything under `AuctionHouseFrame`.
   - Never call Blizzard AH Lua wrappers (`AuctionHouseFrame:SendBrowseQuery`, `SelectBrowseResult`, `SetPostItem`, `StaticPopup_Show` of AH dialogs, ...).
   - Never `hooksecurefunc(C_AuctionHouse, ...)`.
   - Allowed: anchoring our own frames to `AuctionHouseFrame` (`SetPoint(..., AuctionHouseFrame, ...)`) and reading `AuctionHouseFrame:IsShown()`.
   - **One exception (ledger 281, user-approved DECISION 2026-12-03):** a Shift + left-click on a QuickFlips item row calls `AuctionHouseFrame:SetSearchText(<item name with its suffix>)` (ledger 289; the base name when the suffix is none, any or not learned), only inside `if AuctionHouseFrame and AuctionHouseFrame:IsShown()`, from UI.lua's one item-row helper. It fills Blizzard's search box and sends nothing; the player presses Blizzard's Search. Blizzard's mixin returns false outside its Buy modes: the row's tooltip then says "Open Blizzard's Buy tab first". No other call on `AuctionHouseFrame` or its children beyond the read-only `ItemSellFrame:GetItem()` (ledger 189): never `StartSearch`, `SendBrowseQuery`, `SelectBrowseResult`, `SetDisplayMode` or `SearchBar`, so Blizzard's own Buy keeps its secure path. glue_integration_test's audit holds this.
6. **Purity.** No Auctionator code or APIs, no libraries, no in-game ads, no automatic whispers, no outside-the-game data.
7. **Globals.** The only globals allowed are:
   - `QuickFlipsDB` (SavedVariables);
   - `SLASH_QUICKFLIPS1`, `SlashCmdList.QUICKFLIPS`;
   - `QuickFlips_Next` (the key-binding entry point);
   - `BINDING_HEADER_QUICKFLIPS`, `BINDING_NAME_QUICKFLIPS_NEXT`.

## Files
TOC load order: `Core.lua`, `Ledger.lua`, `Data.lua`, `Scan.lua`, `Sniper.lua`, `UI.lua`.

```
QuickFlips/QuickFlips.toc    ## Interface: 16001 · ## Title: QuickFlips · ## Notes: ... · ## Author: Khaleel · ## Version: 0.1.0 · ## SavedVariables: QuickFlipsDB
QuickFlips/Bindings.xml      <Bindings><Binding name="QUICKFLIPS_NEXT" header="QUICKFLIPS">QuickFlips_Next()</Binding></Bindings>
QuickFlips/Data.lua          (worker A) DB, house, market lookup, trade capture, tooltip, slash command
QuickFlips/Scan.lua          (worker A) full-scan driver
QuickFlips/Sniper.lua        (worker B) saved searches, Next, browse/search handling, deals, Buy arming
QuickFlips/UI.lua            (worker B) panel, lists, search editor, buttons
```

Each glue file starts with `local _, ns = ...`, and the files share one table: `local QF = ns.QF or {}; ns.QF = QF`. Data.lua creates it and the others extend it.

## Shared contract
Implement exactly these names; the other worker relies on them.

### Data.lua (worker A)
- **`QF.db`**: the live `QuickFlipsDB` table after `ADDON_LOADED`. Defaults (fill missing keys only):
  ```lua
  { v = 2, lastScan = 0, house = "auto",            -- "auto" | "F" | "G"; v 1: before the phase 2a migration
    opt = { cut = { F = 0.05, G = 0.15 }, k = { 0.05, 0.20, 0.60 }, goblinDepositMult = 5,
            keepDays = 14, defaultMaxPct = 0.6, defaultMinProfit = 10000, sound = true },
    h = { F = {}, G = {} },        -- base item (itemID or "p:<species>") -> Core history string (v2 phase 2a)
    snap = {},                     -- house -> the last scan { t, n, u, i = { [base item] = Core.snapEncode string } }
    sales = { F = {}, G = {} },    -- base item -> scan-detected sales, Core.salesPush string
    sfx = { F = {}, G = {} },      -- "class.sub" -> { [suffix name] = "factor:samples" } from the last scan
    keymap = {},                   -- Core.itemKeyString(itemKey) -> link key learned from item searches
    sfxBonus = {},                 -- suffix text -> { [link key part, e.g. "b12754"] = day } (docs/FIX1_SPEC.md)
    sfxId = {},                    -- browse itemSuffix id -> suffix text (v2 phase 1)
    items = {},                    -- itemID -> "class:sub:inv:q:req:ilvl:lvl:vendor" (v2 phase 1)
    log = {},                      -- Ledger events (see capture), append-only
    searches = {},                 -- saved searches (Sniper.lua owns the shape)
  }
  ```
  - On `ADDON_LOADED` for our addon: apply defaults, build the suffix-name map from `db.sfxBonus`, learn suffixes from the log and the keymap, then start the login job (v2 phase 2a, docs/V2_PHASE2A_SPEC.md 7): one frame created at file load whose `OnUpdate` runs 5 ms slices, never in a frame where a scan runs. Its phases: `facts` (`db.items` decoded into the similar-items index; `QF.needFacts()` finishes it at once for any reader), `upkeep` while `(db.v or 1) < 2` or `db.pruned ~= today` (the one-time migration, else the daily prune: history per base item through `Core.trimHistory`, sales pruned, `db.sold` converted and removed, snapshots over 3 days old removed, `v = 2` last; `QF.upkeepRunning()` is true until it ends and scans are refused meanwhile) and `usual` (the fair-value memos pre-warmed; again after every scan). Nothing is pruned or decoded synchronously at login.
  - Then fire `QF.onReady()` callbacks, a list that other files append to.
- **`QF.today()`** returns `Core.day(GetServerTime())`. **`QF.now()`** returns `GetServerTime()`.
- **`QF.house()`** returns `"F"` or `"G"`. It is `db.house` unless that is `"auto"`; for `"auto"` it is `"G"` when `C_Map.GetBestMapForUnit("player")` is one of the goblin AH zones, else `"F"`.
  - Classic uiMapIDs: Tanaris 1446 (Gadgetzan), Stranglethorn Vale 1434 (Booty Bay), Winterspring 1452 (Everlook). Verify against the forever-branch UiMap docs if possible; keep them in one table.
- **`QF.cut()`** returns `db.opt.cut[QF.house()]`.
- **`QF.keyFromLink(link)`** returns `Core.keyFromLink(link)`. **`QF.idKey(itemID)`** returns `tostring(itemID)`.
- **`QF.market(key, itemID, c, price)`** returns `fairValue, evidence, weight, hist` (v2 phase 1: the fair value of `QF.fair` on the itemID's history, every suffix pooled; evidence is `Solid`, `Some` or `Thin`; v2 phase 2a: the link key's suffix factor applies). The old M/E/S market value, `QF.lastSale`, `QF.dealFor`, `QF.marketKeyFor` and its inferred keys are gone.
- **`QF.deposit(vendor, dur, c)`** returns `Core.depositEstimate(vendor, dur, db.opt.k, house == "G", copperOK)`, from `c` when given. It never builds a `QF.ctx()` (that builds the ledger, and the post fill asks for a deposit mid-fill).
- **`QF.logEvent(e)`**: appends `{t = QF.now(), e = ..., name = ..., link = ..., key = ..., amt = ..., dep = ..., id = ..., house = QF.house()}` to `db.log`. v2 phase 2a: a `post` or `sold` entry with a `key` also gets `fair, fairEv = QF.fairNow(key)` (`QF.market(key)`, no price, in a `pcall`: an error leaves both nil and the entry is still logged) unless the caller passes `fair` already (`false`: none; Mail.lua works out every sale of an inbox pass before it logs any), and so does a Blizzard-UI post when `OWNED_AUCTIONS_UPDATED` fills its key (after the fill loop).
- **`QF.ahOpen`** (boolean), kept by `AUCTION_HOUSE_SHOW` / `AUCTION_HOUSE_CLOSED`.
- **`QF.onAH(fn)`** registers `fn(isOpen)` callbacks, which UI.lua uses to show and hide the panel.
- **`QF.auctionCache`**: `auctionID -> {link, buyout, qty, key, itemKey}`, filled from **every** `ITEM_SEARCH_RESULTS_UPDATED(itemKey)` and `ITEM_SEARCH_RESULTS_ADDED(itemKey)` (rows Blizzard's list loads on scroll) by reading `C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)` for `i = 1..GetNumItemSearchResults(itemKey)`.
  - Cap it at 5,000 entries; wipe it when the AH closes.
  - The same handler records `db.keymap[Core.itemKeyString(itemKey)] = QF.keyFromLink(firstRow.itemLink)`, only for a specific ItemKey (`itemLevel > 0`, `itemSuffix > 0` or `battlePetSpeciesID > 0`): a generic `id:0:0:0` search returns every suffix (R9). Every result whose own ItemKey has `itemSuffix > 0` teaches `db.sfxId`.
  - Sniper.lua also consumes this event, so the handler must not swallow it; each file registers its own frame.
- **Trade capture** (silent; phase 3 builds the views):
  - `AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID)`: if `QF.auctionCache[auctionID]` exists, log `{e="buy", id, link, key, name = (link:match("%[(.-)%]")), amt = buyout}`.
    - This also catches buys made in Blizzard's own UI; the probe confirmed the event fires for them.
    - `AUCTION_CANCELED` also fires for a bought auction, so **ignore** `AUCTION_CANCELED` for buys.
  - **Posts from our own buttons** (v2 phase 3, docs/V2_PHASE3_SPEC.md 11.4; `QF.pendingPost` is gone): on `AUCTION_HOUSE_AUCTION_CREATED(auctionID)` Data.lua asks `QF.claimPost(auctionID)` (SellUI.lua) which of the Sell tab's posts it is, and logs `{e = "post", id = auctionID, ...that entry}` (`link, key, name, amt = buyout, dep, dur, qty = 1`); `false` means ours but no copy of a Post all has left the bags yet (also while released posts wait for a late CREATED), so Data.lua logs nothing and SellUI.lua logs it with that ID once a copy is seen gone (docs/V2_SELL_FOCUS_SPEC.md 21.5). The claim is never by order alone: the one unresolved post, or among it and the posts released without a CREATED (kept 60 s), the oldest whose item has left the bags.
  - **Posts from Blizzard's UI** (no claim): log `{e="post", id=auctionID}`.
    - Fill in `link/name/key/amt` later, passively, when `OWNED_AUCTIONS_UPDATED` fires: Blizzard's Auctions tab queries this itself, and we never query for it. Read `C_AuctionHouse.GetOwnedAuctions()` and match on `auctionID`.
    - Leave `dep` as nil.
  - Cancel from our own button (docs/PHASE5_SPEC.md D, LEDGER_SPEC.md "Phase 5 addition"): SellUI.lua logs `{e="fee", id, name, link, cost}` when `AUCTION_CANCELED` arrives for its pending cancel, never a `cancel`; the "Auction canceled" mail stays the only cancel record, for our cancels and Blizzard's.
- **Tooltip:** `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data) ... end)`.
  - Get the link with `tt:GetItem()`. If it is nil or the tooltip is forbidden, return.
  - Add a blank line and `"QuickFlips"` in gold, then double lines:
    - v2 phase 1: `Fair value` (money · evidence, then the trend) and `Based on` (`QF.fairSources(f, true)`), over a Snipe row with that row's price, facts and search rule, else no price and the default rule; v2 phase 2a: then `Suffix` (`<name> <type> usually lists at <pct>% of the price of other suffixes`) when a suffix factor other than 100% applied (the Snipe row's suffix, else the link's);
    - `Listed · sell-through` from `Core.stats` (`listings` and `str` as a percentage);
    - `Good buy up to` from `Core.goodBuy` (the old `Market value (E|M|S)` and `Max buy (30% return)` lines are gone);
    - `Your last buy` from `db.log`.
  - Phase 4 (mockup `Tooltip.dc.html`): the market value line ends in `Core.trendText`; then `Your flips` (`n · signed profit`), `Last buy / sell` (replaces `Your last buy`: the cached last buy per key / the newest flip's net for the name, `-` when one is unknown), `Open lots` (`n, bought <age> ago`, the oldest lot) and a red `TRAP: <reason>` line from `Core.isTrap`. The name's figures come from `QF.ledger().byName`, the cached build, so a tooltip never replays the log.
  - Skip any line whose value is unknown. Use `GetMoneyString(c, true)` for money.
  - It must be cheap: no loops over the whole log on every tooltip. Cache the last buy per key in a table, updated whenever `QF.logEvent` logs a buy.
- **Slash** `/qf`:
  - no argument: toggles the panel, via `QF.togglePanel` from UI.lua, which may be nil before UI loads;
  - `scan`: `QF.startScan()`;
  - `stats`: prints key counts per house, the log size and the last scan age; v2 phase 1 adds the `items:` count and size and the `level check` line; v2 phase 2a the snapshot, last pair, sales seen, suffix factors, time-left and saved-data lines (docs/V2_PHASE2A_SPEC.md 5.9);
  - `house F|G|auto`;
  - `opt <name> <number>`: only for the top-level numeric options `defaultMaxPct`, `defaultMinProfit`, `keepDays` (and the phase 6 caps and switches; `minDays` retired in v2 phase 1);
  - `help`.
  - Every message starts with `|cffffd100QuickFlips|r`.

### Scan.lua (worker A)
**`QF.startScan()`** can be called from the panel's Scan button and from `/qf scan`.
- **Refusals** (print the reason and do nothing): the AH is not open; a scan is already running; the login job's upkeep runs (`saved data is being updated: try again in a few seconds.`); `QF.now() - db.lastScan < 900` (print the remaining mm:ss).
- **Start:**
  - set `db.lastScan = QF.now()`;
  - register `REPLICATE_ITEM_LIST_UPDATE` on our scan frame;
  - call `C_AuctionHouse.ReplicateItems()` and print "Scanning… (data arrives in about 15 s)".
  - If no event arrives in 60 s, unregister and print a failure message. The cooldown stays spent.
- **On the first `REPLICATE_ITEM_LIST_UPDATE`:** unregister it, read `n = C_AuctionHouse.GetNumReplicateItems()`, and start the time-sliced pass over `i = 0..n-1`.
- **Per row**, take `name, _, count, quality, _, level, _, _, _, buyout, _, _, _, _, _, _, itemID, hasAllInfo = C_AuctionHouse.GetReplicateItemInfo(i)` (sellers are hidden in Forever's full scan).
  - Skip it if `buyout` is 0 or `count` is 0.
  - `classID = select(6, C_Item.GetItemInfoInstant(itemID))`. Keep only Weapon, Armor, Recipe, Battle Pet and Miscellaneous; verify the `Enum.ItemClass` names.
  - Rows with `hasAllInfo` false or `quality == -1`: call `C_Item.RequestLoadItemDataByID(itemID)` once per itemID, remember `i` for a retry pass, and continue.
  - Keep `quality >= 2` only.
  - `link = C_AuctionHouse.GetReplicateItemLink(i)`, `key = QF.keyFromLink(link)`. If the key is nil, the row is not aggregated; its unit price joins its item's unread list (below).
  - `unit = math.floor(buyout / count)`.
  - Accumulate into `agg[key]` and, when `key ~= tostring(itemID)`, also into `agg[tostring(itemID)]`: the lowest unit price, a list of unit prices (for the median), and the count.
  - The snapshot (v2 phase 2a): each listing once, in its suffix group of its base item, as `unit * 4 + Core.bandOf(C_AuctionHouse.GetReplicateItemTimeLeft(i))`; the raw time-left values counted for `/qf stats`.
- **Retry pass:** after the main pass, wait 3 s (`C_Timer.After`) and run one time-sliced pass over the remembered indexes. Rows still missing data are dropped; count them for `/qf stats`, and their unit price (`floor(buyout / count)`, known without item data; `false` when not) joins their item's unread list ("pet" for every battle pet).
  - If the AH closes at any point, abort: the replicate data is gone. Print "scan aborted".
- **Commit** (v2 phase 2a, docs/V2_PHASE2A_SPEC.md 5), time-sliced, one base item per unit, staged and written to the saved file only by the one-unit `apply` step (history, sales, `db.snap[house] = {t, n, u, i}`, `db.sfx[house]`, then `QF.fairChanged()`):
  - **Pair** with `db.snap[house]` whatever the gap, unless this scan read under half its listings (then it is a first scan): `Core.snapDiff(old item, new item, gap, your asks of the item)`. Sales go into `db.sales` with their suffix group; a row either scan could not read is protected by its unit price (ledger 226): this scan's unread prices of the item join `mine` (a vanished listing at one is that row, still up: no sale), the last scan's go in as `was` (a listing at one is that row read now: not new); only an item with an unknown unread price in either scan is not paired. `db.snap[house].u` saves the lists as `id:p.p` or `id:?` (an id alone, saved before, reads as `?`). A `REPLICATE_ITEM_LIST_UPDATE` with `n == 0` is not taken as the scan (the 60 s timer fails it).
  - **History**: `db.h[house][hk] = Core.commitDay(db.h[house][hk], {min, med = Core.median(list), n = count, s = 0, early, late, new}, today, keepDays)` for base items only; `early`, `late` and `new` only from a pair at most 30 min apart. `s` is 0 because sellers are hidden.
  - **Suffix factors**: each armor or weapon item with 2 or more named suffix groups gives one sample per name; a `factors` phase stores `Core.sfxFactor` of each type and name with 10 or more.
- **Finish:** print "Scan done: N listings, K items, M skipped (no item data yet)" and call `QF.onScanDone` callbacks (UI refresh).
- **`QF.scanState()`** returns `{running = bool, nextIn = seconds or 0}` for the UI countdown.
- **Phase 4 additions** (docs/PHASE4_SPEC.md A):
  - The scan reads `QF.ctx()` (`{house, today, copperOK, asks, sales, noScan}`) once at start, for its sale pairing (your own asks). `QF.fair`, `QF.verdict`, `QF.market` and `QF.deposit` take a `c` (optional; default `QF.ctx()`).
  - Per row it keeps, from what it already read, the first link, name and quality of each link key, the item class, and the vendor price (the 11th return of the one `GetItemInfo` per item).
  - The commit adds each base item's pair `new`/`early` (within 30 min) to its class (pets are class 17); an item only the last snapshot had takes its class from `db.items`.
  - v2 phase 5: the scan ends with its `apply` (no judge pass, no deal, flood or hour list: Explore reads the whole snapshot instead, docs/V2_PHASE5_SPEC.md 19). `db.scanDeals`, `db.flooded`, `db.hours` and `db.dismissed` are set to nil at load; `QF.mineAt`, `QF.hours` and `QF.observed` are gone.
  - Closing the AH aborts only the phases that read replicate data (wait, main, retry wait, retry).

### Sniper.lua (worker B)
- **Saved search shape** (`db.searches[i]`):
  ```lua
  { name = "Mail legs under 60%", text = "", classes = { 4 }, -- Enum.ItemClass ids, optional subclass: { {class=4, sub=3} }
    qualities = { 2, 3 }, minLevel = 0, maxLevel = 0, ilvlMin = 0, ilvlMax = 0,
    maxPct = 0.6, minProfit = 10000, suffixes = { "of the Monkey" }, uncollected = false,
    vendor = true, sound = true, rotate = true }
  ```
- **`QF.searchQuery(s)`** builds the `SendBrowseQuery` table:
  - `{ searchString = s.text, sorts = {{sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false}}, minLevel = s.minLevel, maxLevel = s.maxLevel, filters = <quality enum values + UncollectedOnly if s.uncollected>, itemClassFilters = <{classID=, subClassID=} list> }`
  - Verify the field names against `AuctionHouseBrowseQuery` in the docs.
- **`QuickFlips_Next()`** (global; used by Bindings.xml and the panel's Next button):
  - builds the list of `rotate == true` searches;
  - calls `Core.nextAction(QF.snipe, QF.ahOpen, C_AuctionHouse.IsThrottledMessageSystemReady(), #list, GetTime())` (v2 phase 1; `Core.pressNext` is gone);
  - on `"more"`: one `RequestMoreBrowseResults()` (the next page of the browse Snipe owns); on `"again"`: the current search from page 1; on `"query", i`: `QF.snipe.current = list[i]` and one `SendBrowseQuery(QF.searchQuery(list[i]))`;
  - otherwise it shows the status: `closed`, `busy`, `none` (none = "no saved searches yet") or `wait` (a page asked for under 5 s ago).
  - `QF.snipe = {i = 0}`.
  - This is at most one query per press and never queued.
- **`AUCTION_HOUSE_BROWSE_RESULTS_UPDATED`** (v2 phase 1: handled when every row fits the query Snipe recorded, its page 1; anything else is someone else's browse, not judged, and the next press runs the search again. `AUCTION_HOUSE_BROWSE_RESULTS_ADDED` pages are merged the same way; see docs/V2_PHASE1_SPEC.md 8.3):
  - Build rows from `C_AuctionHouse.GetBrowseResults()`: `{key = Core.itemKeyString(r.itemKey), itemKey = r.itemKey, min = r.minPrice, qty = r.totalQuantity, own = r.containsOwnerItem}`.
  - Run `Core.browseDiff(QF.snipe.prev[searchName], rows)`. Store the returned map in `QF.snipe.prev[searchName]` (memory only) when judging finishes, so a dropped batch is flagged NEW again.
  - **Judging is time-sliced** (5 ms slices on OnUpdate; the event handler itself only builds rows and diffs, about 2 ms, so a frame that runs both stays near 7 ms): a 500-row batch costs tens of ms once history builds up. A new Next press drops the unfinished batch (its search's rows are replaced); closing the AH does not (v2 phase 1): judging only reads, so the batch finishes and every row stays counted and listed; `status` stays `query` until it finishes, then becomes `done` unless a press or deal click changed it meanwhile. Closing the AH clears `status`.
  - **For each row** (v2 phase 1): the left-out checks (own, no buyout, item level, commodity), the suffix by name or, before the name loads, by `db.sfxId[itemSuffix]` (undecided rows list as "Loading name..." and are never starred), then `QF.fair(tostring(itemID), itemID, ctx, row.min, QF.factsFor(...))` with `fx.sfx` the row's suffix name or `"?"` when it is not known (Sell spec 23.1) and `QF.verdict(...)` with `QF.ruleOf(s)`, one `QF.ctx()` per batch.
  - **Results:**
    - `QF.snipe.rows` = every listed row in `Core.rowOrder` (full stars by profit, hollow stars, % of fair, no price); `QF.snipe.left` = the left-out rows by price, each with its reason; `QF.snipe.n` the funnel counts. `QF.snipe.deals` is gone;
    - if any hit is new and `s.sound` is on, `PlaySound(SOUNDKIT.RAID_WARNING)` and print one chat line;
    - call `QF.onDeals` callbacks.
- **`QF.openDeal(d)`:** UI.lua calls it from a deal row's OnClick. It is one query and only runs if `IsThrottledMessageSystemReady()`. It calls:
  ```lua
  C_AuctionHouse.SendSearchQuery(d.row.itemKey, {{sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false}}, true)
  ```
  and sets `QF.snipe.itemKey = d.row.itemKey` (v2 phase 1: the item search's own wait, apart from `waiting`, which browse pages use; see docs/V2_PHASE1_SPEC.md 8.4).
- **`ITEM_SEARCH_RESULTS_UPDATED(itemKey)`:** handle it when `QF.snipe.itemKey` is set and `Core.itemKeyString(itemKey) == Core.itemKeyString(QF.snipe.itemKey)`.
  - Read the rows and take the first with `buyoutAmount > 0` that is not `containsOwnerItem` and not `containsAccountItem`.
  - Arm at the listed price or below, or (v2 phase 1) while `QF.verdict` at the cheapest unit price keeps the row's star.
  - Uncollected check: `C_TransmogCollection.PlayerHasTransmogByItemInfo(link) == false`, inside pcall.
  - Set `QF.snipe.target = {auctionID, buyout, link, name, uncollected, key, t}`, clear `itemKey`, and call `QF.onTarget` callbacks.
  - **Stale guard:** UI.lua shows the target only while `QF.snipe.target.t` is within the last 120 s.
- **`QF.buyTarget()` does NOT exist.** The Buy button's OnClick in UI.lua calls `C_AuctionHouse.PlaceBid(t.auctionID, t.buyout)` directly (rule 1). Sniper.lua only provides the data.

### UI.lua (worker B)
- **Panel:** one frame, `QF.panel`, created on the first `AUCTION_HOUSE_SHOW`.
  - Parent `UIParent`, anchored `TOPLEFT` to `AuctionHouseFrame`'s `TOPRIGHT` at (4, 0), size 560×520.
  - Template `BasicFrameTemplateWithInset` (or `PortraitFrameTemplate` if the former is missing on Forever), so it gets Blizzard's classic look.
  - Title "QuickFlips". Movable is optional.
  - It hides with the AH (via `QF.onAH`), and `/qf` toggles it.
  - A small `UIPanelButtonTemplate` toggle button sits at `AuctionHouseFrame`'s top-right. It is parented to `UIParent`, anchored to `AuctionHouseFrame` and shown with the AH.
- **Header:** the house and cut ("Faction AH · 5% cut"), a scan countdown from `QF.scanState()` refreshed once a second by a ticker that runs only while the panel is shown, and a Scan button that calls `QF.startScan()`.
- **Left column, saved searches** (the list of `db.searches`):
  - Click selects a search (it does not search).
  - **New** opens the editor with defaults; **Edit** opens it for the selected search; **Delete** removes it. Delete asks for confirmation with our own small confirm frame, never a Blizzard StaticPopup.
- **Search editor:** a simple child frame with:
  - `InputBoxTemplate` fields: name, text, minLevel, maxLevel, ilvlMin, ilvlMax, maxPct (%), minProfit (gold), and suffixes (comma separated);
  - `UICheckButtonTemplate` checkboxes: Uncommon, Rare, Epic, Uncollected only, Flag vendor flips, Sound, Include in rotation;
  - class checkboxes: Armor, Weapon, Recipe, Misc;
  - Save and Cancel.
  - On save, validate the numbers and store gold inputs as copper.
- **Deals list:** a `ScrollBox` (`CreateScrollBoxListLinearView` + `ScrollUtil.InitScrollBoxListWithScrollBar`, verified present by probe P3), or a simple pooled row list if the ScrollBox setup fights you.
  - Each row shows the item name in quality color (from `C_Item.GetItemQualityByID` or the link), price, market with its source letter, profit, ROI %, and badges: `NEW`, `VENDOR`, `UNCOLLECTED`. v2 phase 1: three-line rows, a star before the name, columns Price, Fair value, % of fair and Profit, line 3 the evidence or the reason; the funnel, the more-pages line, Load more, Show left-out and the state messages (docs/V2_PHASE1_SPEC.md 9).
  - Clicking a row calls `QF.openDeal(d)`. That is one query, so it is allowed on a click.
- **Footer:**
  - status text: the current search name, plus `busy` / `closed` / `no searches`;
  - the **Next search** button (`OnClick = QuickFlips_Next`, an allowed query) with a hint showing the bound key (`GetBindingKey("QUICKFLIPS_NEXT")`) or "set a key in Key Bindings › QuickFlips";
  - the **Buy** button.
- **Buy button** (rule 1, exact shape):
  ```lua
  local buy = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  buy:RegisterForClicks("LeftButtonUp")
  buy:SetScript("OnClick", function() local t = QF.snipe.target; if t then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)
  buy:SetScript("PostClick", function() ...disable until AUCTION_HOUSE_PURCHASE_COMPLETED / AUCTION_HOUSE_SHOW_ERROR or 10 s; clear target; refresh... end)
  ```
  - The `if t then` is a pure read and allowed.
  - The button is enabled only when a fresh target exists (≤ 120 s), `GetMoney() >= t.buyout` and the AH is open. Its text is `"Buy " .. name .. " for " .. GetMoneyString(buyout, true)`.
  - After `AUCTION_HOUSE_PURCHASE_COMPLETED` for `t.auctionID`, print "Bought X for Y" and remove that row (`QF.snipeDrop(key)`).
- **Post, Confirm post and Cancel** live on the Sell tab (SellUI.lua, docs/PHASE5_SPEC.md C-D; v2 phase 3: one Post per bag row, docs/V2_PHASE3_SPEC.md 11), under the same rule 1 pattern as Buy.
- **Look:** use Blizzard's own templates and fonts (`GameFontNormal` is gold and `GameFontHighlight` is white) so it looks native. Money uses `GetMoneyString`. Quality colors use `ITEM_QUALITY_COLORS[q].hex` or `C_Item.GetItemQualityColor` if present.
- Expose `QF.togglePanel()`.
- **Phase 4** (docs/PHASE4_SPEC.md B-C, item 124; the Market tab, replaced by v2 phase 4's Price check at the end of this section):
  - A third tab, **Market** (MarketUI.lua, after LedgerUI.lua in the TOC), which works docked and floating. `QF.showMarket(item)` shows `{name, key, quality, link}` there: a Snipe deal (right-click; its Fair value, evidence and weight are the row's own `d.f`, the value the Snipe row shows for its suffix, levels and price), `QF.ui.ledgerItem(name)` (right-click in any Ledger view), a scan list row (click) or a name typed in the Item box and Enter (Snipe deals, both scan lists and the ledger's names; the first A-Z containing the text, an exact name first, with "1 of N matches").
  - Shift-click is not built: on forever `ChatEdit_InsertLink` is only a deprecated alias (Blizzard_DeprecatedChatInfo, loaded with the `loadDeprecationFallbacks` CVar) and Blizzard calls `ChatFrameUtil.InsertLink` itself, so a hook on the global never runs.
  - **Ctrl-click** on a Scan deals row while the AH is open is one `QF.openDeal` (one `SendSearchQuery`) against the default deal rule, then the Snipe tab. The ItemKey comes from `QF.itemKeyOf(key)` (`db.keymap`, an earlier item search of that link key), else `{itemID, C_Item.GetDetailedItemLevelInfo(link), 0, 0}` (a suffix variant's `itemSuffix` is not in its link). With the AH closed the row only shows the item, and its tooltip says "Open the auction house". A row with no ItemKey (a pet never searched) promises no Ctrl-click search.
  - Both lists show only when their `house` is `QF.house()`; otherwise they are empty ("Run a Scan here to fill this").
  - Built once: the Item box, 8 cards, 14 bar frames with one texture each, 2 x 24 hour cells, two lists (`makeTable`, 6 rows). A refresh only sets text, colours, heights and visibility. It runs on show, on a choice, and on `onScanDone` / `onLog` while visible.
  - Best hours use the item's class, or every class when that class shows activity in fewer than 3 hours.
  - The Snipe deal badges show a red **TRAP** first; `makeTable` takes `t.right(item)` for right-clicks (rows then register `LeftButtonUp` and `RightButtonUp`).
  - The logo (`Interface\AddOns\QuickFlips\Media\Icon`, 16 px) sits left of the panel title and inside the toggle button's left edge (the button is 116 px, so its centred text clears it).
- **Phase 6** (docs/PHASE6_SPEC.md B-D):
  - **Data.lua.** `opt.dailyCap`, `itemCap` and `tiedCap` (gold, 0 = off) and `opt.alert`, `dealChat` and `loginSummary` (1 = on) are defaults and `/qf opt` names. `QF.spentToday()` sums today's buys, walking the log back to its first older entry (the log is in time order).
  - **Explore tab** (v3, docs/V3_EXPLORE_SPEC.md; it replaced v2 phase 5's views). The second tab (ExploreUI.lua, after SellUI.lua in the TOC), docked and floating: Steals and Search ideas from the whole last scan.
    - `QF.explore` is the session's pass: a job on its own unnamed frame, one unit at a time, at most about 5 ms a frame, never in a frame where a scan runs (`QF.scanState().running`) or Data.lua's login job does (`QF.jobRunning()`). Phases: `start`, `items` (an item's decode, then one item + suffix name: `QF.fair` at its cheapest other listing with the pass's `c.memo`, judged by `QF.verdict` under the At most and Min profit boxes: `e.vd`, its facts `e.x` and the box-free gate `e.gate0`; `e.v` stays the fair value; on a whole pass the idea groups' counts), `show` (the refilter, the idea bars and the repaint in a frame of their own). It reads the suffix classes (`QF.sfc`) and supply (`QF.sup`) from Data.lua's market phases and starts only once they are done for the last scan (`QF.marketReady`; `QF.onMarket` starts it then). A unit after `QF.ledger()` moved takes a fresh `c`. It starts when the tab shows and the pass no longer holds (a scan, another house, `opt.sim`, a new UTC day, 3 h), never at login.
    - Data.lua's login job (and the job after each scan) runs the market phases after `keys` (docs/V31_SPEC.md 5.3): `classes`, `classify` (into `QF.sfc[house]`), `supply` (into `QF.sup[house]`, with `d0` and `d1`, the newest scanned day before it), then fires `QF.onMarket`: Snipe judges its rows again, Price check repaints and Explore starts its pass. Snipe, Price check, the tooltip and Explore judge through the one judge (`Core.judgeX`, `Core.stealGate`, `Core.verdict`, `Core.goodBuyAt`, via `QF.verdict` and `QF.goodBuy`).
    - `QF.onLive(id)` (Data.lua, fired by `QF.recordLive` when it writes) and `QF.onLog` (post, sold, expired, cancel) mark the item's similar-items group dirty; a done pass judges those items again (`items` then `show`; the rows stay meanwhile). A buy logged takes its steal off the list.
    - **Check now** calls `QF.openDeal` (one `SendSearchQuery`, the generic `C_AuctionHouse.MakeItemKey(id)`, Buyout sort) with `onlySfx` = the steal's suffix name and a `judge` that re-judges the entry at the live unit price and next copy (reads only); a commodity or a busy throttle sends nothing and says why. **Buy** is `ui.buyButton`, the one Buy Snipe uses: PlaceBid alone in its OnClick, the bookkeeping in PostClick; armed only while Snipe's opened deal is this Check now's and its steal is selected, fresh (120 s), under the caps, with gold and the AH open. The rule boxes judge an armed Buy again and disarm it when it fails.
    - **Add to Snipe** appends the card's search table to `db.searches` (a free name, the card's levels, quality, classes and good suffixes); **Edit first** calls `QF.ui.newSearch(t, note)`: the editor on the Snipe tab, prefilled, saved only by Save. Neither sends anything.
    - Sniper.lua's `onItem`: an entry with `o.onlySfx` takes only results of that suffix name (a part with no learned name never matches); none but others: status `othersfx`. Snipe's state card shows "From Explore: ..." with "< Explore" until Snipe sends a search of its own.
    - The login summary's last line names the stale lots (`QF.ledger().hold.stale`); the Ledger "In unsold stock" card's tooltip ends "Spent today: X of your Yg daily cap." while a daily cap is set. Buy's cap guard is unchanged.
  - **Buy.** The refresh (`tick`) disables Buy and labels it:
    - "Over daily cap (Y)" when `QF.spentToday()` plus the buyout is over dailyCap;
    - otherwise "Over item cap (Y)" when the buyout is over itemCap.

    The OnClick is unchanged.
  - **Snipe status.** While `QF.ledger().hold.tiedUp` is over tiedCap, the status line starts with a red "gold tied up over cap" (v2 phase 1: before the status text).
  - **Mail.lua.**
    - The sale chat line ends with " Gold arrives by mail in ~60 min."
    - The centre-screen alert is our own frame, built at the first sale and shown only with opt.alert. An Alpha animation fades it: a 4 s delay, then 1 s. These names are verified on forever:
      - `CreateAnimationGroup` (SimpleAnimatableObjectAPI);
      - `CreateAnimation`, `Play` and `Stop` (SimpleAnimGroupAPI);
      - `SetFromAlpha` and `SetToAlpha` (SimpleAnimAlphaAPI);
      - `SetStartDelay` and `SetDuration` (SimpleAnimAPI);
      - the `OnFinished` script, as Blizzard's ActionButtonSpellAlerts.lua sets it.
    - Each inbox pass stores `db.mailMoney`, the auction money not yet taken.
    - The login summary runs on `PLAYER_ENTERING_WORLD` when isInitialLogin is true and isReloadingUi is false (the SystemDocumentation payload).
  - **Sniper.lua.** "New deal: [name] for X (P% of fair value, about +Y). Press <key> at the auction house." (the percentage since v2 phase 1) prints for full stars once per ItemKey and price per session, only with opt.dealChat, and not on a search's first look this session (every row is NEW then). A browse row has no link, so the bracketed name is coloured by quality and is not clickable.

- **v2 phase 1** (docs/V2_PHASE1_SPEC.md, ledger items 142-152): Snipe works, in today's layout.
  - **Data.lua.** `db.items` (filled by scans from reads they already make), `db.sfxId`, `db.lvlCheck`; the fair-value glue `QF.ctx` (adds `asks`, `sales`, `noScan`), `QF.factsFor`, `QF.setItem`, `QF.loadItems`, `QF.fair`, `QF.verdict`, `QF.market`, `QF.ruleOf`, `QF.defaultRule`, `QF.fairSources`, `QF.fairWhy`, `QF.lvlMode`, `QF.fairChanged` (memos wiped on scan done and on post, sold, expired and cancel logs). Every value caller (Sell, Price check, Ledger, Explore, tooltip) reads the fair value.
  - **Mail.lua / Ledger.lua.** `QF.ledger()` adds `asks[itemID]` (your open posts' unit prices) and `sales[itemID]` (what your sales of the last 14 days asked); lots and flips carry `ask` and `key`.
  - **Sniper.lua.** Paging (`RequestMoreBrowseResults`, one per press, `QF.loadMore`), the ownership check (`Core.fits`; no hooks: a Blizzard browse whose rows all fit is taken as Snipe's page 1, by design), valid armor type x slot pairs (`Core.armorFilters`; the 49-filter fallback is gone), suffix by id, re-judging on `ITEM_KEY_ITEM_INFO_RECEIVED` / `GET_ITEM_INFO_RECEIVED` (rows still loading) and on scans and asks (the rows on screen stay until the batch ends). Events never send.
  - **UI.lua.** The rows table with reasons, funnel, more-pages line, Load more, Show left-out, the state messages, the status line and Next label; the editor greys and unchecks slots no ticked armor type can have, and labels "Max % of fair". The Buy OnClick is unchanged.

- **v2 phase 2b** (docs/V2_PHASE2B_SPEC.md, ledger items 166-175): the new look. Where this list and the items above differ, this wins.
  - **Panel.** 760 x 620, Size 100 / 115 / 130% by `SetScale` (only sizes whose 654 x size fits the room are offered), docked `TOPLEFT` to `AuctionHouseFrame` `TOPRIGHT` at 4 / size when our own right edge fits the screen, else floating at `opt.pos` (UIParent units, saved on drag) with one chat note a session. No method is ever called on `AuctionHouseFrame`. A docked panel hides with the AH; a floating one stays until its close button. Five tabs on `panel.tabBar`: Snipe, Explore, Price check, Sell, Ledger. Options sits behind the gear.
  - **Snipe.** Search chips replace the saved-search list (a chip click is `QF.runSearch(s)`: 1 `SendBrowseQuery`, none when the AH is closed or busy; the rotation moves to it). The funnel's match and deals stages are filters (`st.filter`, nothing sent). Load more and Show left-out are links on the more-pages line; the state messages are a card under the table header, with their own buttons. The row right-click is gone: the detail strip's "Market >" opens the Market tab. Rows answer the left button only, and makeTable has no `t.right`.
  - **Editor.** Chips for the item types (the plain 4 is saved once with any armor type; all six as the plain 4 alone; entries without a chip are kept), slots only of the chosen types, Evidence at least (`s.minEv`) and Similar items (`s.sim`) per search. Delete is two clicks in the editor's footer; our own confirm frame is gone.
  - **Ledger.** Sold flips, Unsold and Totals by item; "Market >" and "Sell >" links in the open rows replace the right-clicks.
  - **Tooltip and chat.** The tooltip block reads Fair value, Typical, At last scan, Sells, Good buy up to, You, Suffix and a Risky line; "Based on", "Listed · sell-through", "Your flips", "Last buy / sell", "Open lots" and TRAP are gone. The new-deal line shows the exact price with coins.
  - **Sniper.lua.** `QF.runSearch(s)`, `st.lastDeals` (the chips' pills), `st.filter`; each batch uses `QF.ctx(s.sim)`. `QF.ruleOf(s)` reads `s.minEv`.
  - **Data.lua.** `QF.money(c, mode)` builds all on-screen money; `QF.market` also returns the fair value table.

- **v2 phase 3** (docs/V2_PHASE3_SPEC.md, ledger items 177-188): Sell supercharged. Where this list and the items above differ, this wins.
  - **SellUI.lua** is rewritten on the 2b shell. *In your bags*: every sellable item in bag order (bound and AH-refused items hidden, stackables greyed), each row priced by `Core.sellPrice` over the similar listings (Suggested, Quick, Fair, Your usual), ranked among them ("12th of 16 · from 1g 87s"), with You make and its own Post; a posted row stays in place as a placeholder. The selected row's detail: the price boxes and the row's duration, the Sell ruler, the reasoning, the listed-price history and the deposit, and Similar listed now (stepper, Same suffix only). *Your auctions*: Refresh, Check next, status chips, the relist words and Cancel with its cost on a button that fits.
  - **Rule 1 on every row's Post.** One shared OnClick, set once per row frame: `local function postOnClick(self) local p = self.post; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.PostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end`. `self.post` is the row's prepared table, written by the refresh only while the row may post (the AH open, no unresolved post, the throttle ready, a price, gold for the deposit, Blizzard takes the item, the slot holds its GUID). PostClick disables every Post before any guard, tells an item that moved (no call) from one the call took, and starts the one unresolved post; the 5 s timeout, an AH error or `UI_ERROR_MESSAGE` releases it. Confirm post and Cancel keep their OnClick lines byte for byte.
  - **Requests.** Check now = 1 `SendBrowseQuery` (type, slot, quality, required level +-X; `QF.browseTaken()` first, so Snipe never adopts it and its next press starts from page 1), Check this item now = 1 `SendSearchQuery` (`MakeItemKey(itemID)`, every suffix), Refresh, Check next and Cancel as before. Everything else on the tab sends nothing; showing it sends nothing.
  - **Data.lua.** `QF.similarListings(id, fx, x, c)` (the last scan's listings of the item's similar-items group within x levels, the item itself included, your own asks left out; memoized, wiped by `QF.fairChanged`), `QF.ctx` adds `cancels`, `opt.sellDetails`, the CREATED handler asks `QF.claimPost`, and `/qf stats` adds "last Sell post: ...".
  - **Own cancels are not sales.** `L.replay` returns `r.cancels` (`{ key, ask, t }` for each cancel mail that unposted a lot with an ask) and carries a post's `fair` to its flip; `QF.ledger()` keys the cancels by itemID; Scan.lua's pairing counts your cancelled asks since the old snapshot's scan as yours.
  - **Sniper.lua.** `QF.browseTaken()` and `st.sellWait`. **UI.lua.** Sell is no longer re-hosted; `makeTable` gains `box.setRows(n)`; `QF.ui` exports `NOUNS` and `ago`.
  - **Build notes** (where the build differs from the phase 3 spec's words, so that every layout preview state is clean):
    - the reasoning keeps the rival tail always and adds the cheap and "No other ..." tails only while 3 lines of 400 px hold them (the preview's 6.6 px a character); the capped sentence reads "kept under the top quarter, 7g 98s." (the mockup's) and the cheap tail "Skipped 3 under 3g 49s (likely sniped).";
    - "Below break-even (2g 83s 89c): loses money"; the deposit line reads "8 h deposit 25s 34c, back if sold · break-even ...";
    - a bag row's name and meta start at x 42, 294 wide (to the Item column's end); a name too wide at 14 px drops to 12 px in Your auctions and in the detail, where Check this item now ends at x 414 (the divider);
    - the row's duration follows "for" after the coin boxes (about x 270-390, not 232-354: the boxes and coins need the room);
    - Similar listed now: a name too long for its row shows its suffix's own word ("Glorious Shoulder Pads · Knight"); with Same suffix only and nothing listed there is no "Yours" row, so the empty text shows; the live caption drops "(all a browse returns)" when "First 500 only." would not fit 2 lines;
    - ruler points at the same place (within 12 px) are drawn once, the chosen one first;
    - Your auctions' gaps, fees and "by" use short money ("1s", "20s fees"); its status after a cancel is "Cancelled: it comes back by mail" (the row and the strip name the item); Cancel shows the table money without a zero copper ("Cancel 5s", in coins and in letters; from 1g there is no copper);
    - the notice bar sits in the HIGH strata (above the Suggest row) rather than a raised frame level;
    - Check now's minimum level is at least 1;
    - the click table of section 13 is audited in `tests/glue_sell_test.lua` (its mock world has bags and a server), not in the integration test.

- **Sell focus build** (docs/V2_SELL_FOCUS_SPEC.md, ledger items 198-207, 210, 213): Sell, one item at a time. Where this list and the items above differ, this wins.
  - **SellUI.lua.** *In your bags* is a queue of tiles (each item with its price; < and >; "N of M"; page tiles past 6 rows), the item in view with its header, its nearby listings, your suffix only (ledger 207: this item with your suffix; similar items within `opt.sellRange` = 10 levels with at least one listing of your suffix, one row per item over those listings alone, closest level first, with the +-3 line; no other-suffix group) or its History, and the price strip: four cards, the boxes, You make, the deposit, one sentence and **one** Post. Your auctions is unchanged, 34 px higher with 11 rows.
  - **Rule 1 on the one Post.** `postOnClick` (the phase 3 line, byte for byte) is set once, on the one Post button. `arm()` alone writes `pb.post` (with `disableAllPost`), only while every phase 3 condition holds and `GetTime() >= S.armAt`. `holdPost()` (`S.armAt = GetTime() + 1` with its own 1 s repaint) runs in PostClick right after `disableAllPost()`, as `QF.claimPost`'s first statement on every CREATED, and on every focus change (`setFocus`, the only writer of `S.focus`). The CREATED of the post in view moves the focus to the next item not posted, posting or a stack; an error or the 5 s timeout never does.
  - **Requests.** Check nearby now = 1 `SendBrowseQuery` at req +- `opt.sellRange` (phase 3's Check now; `QF.browseTaken()` first), Check this item now = 1 `SendSearchQuery` (the generic key), Refresh, Check next and Cancel as before. Tiles, arrows, page tiles, folds, Levels, cards, typing, History and showing the tab send nothing (since ledger 208: except the one search of an item that comes into view, rule 2); a similar item's name never asks for item info (`C_Item.IsItemDataCachedByID` first, else a plain label).
  - **Yours at the scan.** `L.upAt(events, T)` (Ledger.lua) lists your posts up at the snapshot's time; `QF.ledger()` keeps `r.events`; `QF.ctx()` adds `mine` (`Core.yoursAt`, memoized on the ledger table and the scan); `QF.similarListings` marks one listing per such post (`mine`, with `band` and `lvl`) instead of removing your asks; the pricing L, every "cheaper" count, group 1's cheapest and fair value's own layer (`Core.ownLayer`'s 6th argument) leave them out.
  - **Core.lua.** `C.sellNearby`, `C.yoursAt`, `C.markYours`; `C.sellRuler`, `C.listedBand`, `C.rankText` and `C.ordinal` removed. **Data.lua.** `opt.sellRange = 10`, `opt.sellFold3 = false` (no `sellFold2`: group 2 is gone); `opt.sellDetails` gone. **UI.lua.** The header strip's own layout on the Sell tab (the house and the short scan line stacked at the right, Scan as wide as its label); `box.setRows` removed.
  - **Build notes** (where the build differs from the spec's words): the spec's `exact` amounts show in the `price` form (every unit, no zero copper: "Post · 6g 67s", "cheapest not yours 4g 00s", "paid 2g 40s"), as its own examples read; the line under Post is `S.said` (Your auctions keeps `S.status`); the deposit line reads "Deposit 19s 48c, back if sold" (the longer words estimate 224 px in its 210); Commander's Leggings' reason drops its tail, which would need a third line (8.2's rule); a browse row of the item in view counts as your suffix by its suffix name (browse rows carry the suffix ID, not the link key part); History's scan days are dated at noon (as Market's); the tile's warning mark is anchored on the icon's border, and the layout preview counts a region anchored onto another through such a chain as part of it.
  - **Ledger 208, 209 (docs/V2_SELL_FOCUS_SPEC.md 21).** The one automatic search of rule 2's exception: Post shows "Checking..." until its answer, 5 s at most once it is sent, then unlocks (with no answer: "No fresh answer: the prices are from your last scan."; an answer that moves the price holds Post 1 s first). Post all: with several copies of the item in view (same link key, so the same suffix) and `C_AuctionHouse.GetAvailablePostCount` exactly our count of them (nil-safe; any other answer: 1), Post reads "Post all N" beside a "1 / all" switch and its one unchanged `OnClick` passes `p.qty = N`; each copy is booked by its GUID once it has left the bags (a CREATED that comes first waits for a copy seen gone; a copy still in the bags is never booked), one `post` log entry of quantity 1 per copy. A post of several stays unresolved, Post held, until every copy's CREATED or 60 s after its click (a CREATED never restarts it): with one CREATED per auction each CREATED books one copy; with one CREATED per post the other copies that left are booked at the 60 s, and a later CREATED is not ours (logged unfilled); with none it is released at the 60 s. CREATEDs after the post was released (the 60 s, an error) book their copies the same way, and that post's other late copies (not the pending post's) are booked and dropped from the late list when its late posts end, 60 s after the release, or at the next Post click, so none takes a later post's CREATED; once a copy is booked, an error or the AH closing never releases the post (the end of its 60 s books the rest). A post resolves only itself, never another post of the same first copy, so there is never more than one unresolved post. `/qf stats` counts every CREATED since the last Post all.
  - **Ledger 210 and 213.** History shows the sales of your suffix only (your sales by the item's key, sales seen by its group; listing prices stay per base item, as `db.h` keeps them); a Check nearby now row with `itemSuffix = 0` for a suffixed item groups variants and is left out, so it never hides a row; Check nearby now is off on a posted item ("Already posted"); a browse-only similar item shows `GetItemKeyInfo`'s name and the key's item level (shown only, never priced); the similar tooltip counts your listings ("2 of them yours").
- **Suffix-first fair value** (docs/V2_SELL_FOCUS_SPEC.md 23, ledger 222-224; where this and the items above differ, this wins):
  - **Data.lua.** `QF.fair` is the one entry point for every caller (Sell through `QF.market`, the tooltip, Snipe, Explore, Ledger, Price check, the fair logged on posts and sales). Gear (`Core.simGroup` of its facts) takes `gearFair`: `keysOf(c, id)` for the item and every other item of its group within `c.simX` levels (`Core.near`), the judged key's view rebuilt without one listing at `price` (`Core.liveView`), `factorsOf(house, "class.sub")` (`db.sfx`, name -> number), `Core.fairSfx` at `c.now` (with `c.memo` when the caller's `c` has one: Explore's pass); it adds `key`, `all`, `name`, `simRange`, `ty`, `gear`, `w = round(n2 + n1)` and `range`. Everything else keeps `Core.fair` over `Core.ownLayer` with no similar items, as before. `similar()` and the usual-price memo are gone; `db.h` still feeds `f.st`, Price check and goods.
  - `keysOf(c, id)`: the fresh snapshot's listings of the item that are not yours (`Core.markYours` with `c.mine`) by suffix name (`"0"`, else `QF.sfxName(part)`, else `"?<part>"`), each replaced by `db.live`'s answer for that key when there is one, plus `c.outs[id]` by its key's name, plus the scan-detected sales of the item (`db.sales`, 14 days, ledger 226) as `{ ask, out = "seen", t = its day's noon }` on their group's name, except one under half that key's view (a snipe, rule 157). Memo per house and item for one `(c.outs, c.mine)`, wiped by `QF.fairChanged` with `factorMemo` (scans, posts, sales, expiries, cancels, a new UTC day, every recorded answer). The login job's `keys` phase (was `usual`) pre-warms it for every gear item in 5 ms slices and runs again after a scan.
  - `db.live = { F = {}, G = {} }` (`fill()` adds it; `db.v` stays 2): `itemID -> { [name] = Core.liveEncode string }`. `QF.recordLive(id, name, prices, n)` writes one key (gear only, a name and a price needed), at most 3,000 keys a house (a new key past it is skipped, a key there still replaced; the count is kept by `QF.pruneLive`), then `QF.fairChanged()`. `QF.pruneLive(keep, house)`: drops what `keep(t)` refuses and recounts; at `ADDON_LOADED` (strings that do not decode go), in the upkeep's last unit (3 days, the snapshot's rule) and at a scan's apply (`Scan.lua`: older than the scan's start). `/qf stats` adds "live N keys" and their size to the saved-data line.
  - `QF.ctx()` adds `outs` (`QF.ledger().outs`) and `now`. **Mail.lua.** `QF.ledger()` builds `r.outs[itemID]` = `{ key, ask, out, t }` for flips with an ask sold in 14 days and for `L.replay`'s `expires` and `cancels` in 14 days. **Ledger.lua.** `L.replay` returns `expires` like `cancels`.
  - **SellUI.lua.** Answers already received are recorded, nothing is sent for it: Check nearby now's browse (and 208's automatic one) writes each row not yours with `itemSuffix > 0` and a known name (`db.sfxId`) as one price (its cheapest) and the others' count (`totalQuantity` less your copies in it, Sell spec 7.6); an item search for the generic key (Check this item now, 208's, Blizzard's own) writes each suffix's others' unit prices (`"0"` for none). `model()` prices on L's `same` listings only (Sell spec 23.5).
  - **Words** (`QF.fairSources(f, long)`, `QF.fairWhy(f)`): gear names the layer that drove it (Sell spec 23.4); the tooltip's gear lines are Fair value, Typical, Listed, Yours, Others sold (only with a seen sale), Mostly, Good buy, You and, only when other suffixes drove it, Suffix. **UI.lua.** The detail strip's sources are `QF.fairSources(f, true)`; the thin-deal sentences use the short words; a row's no-price reason is `QF.fairWhy(f)`.

- **Snipe saturation warning** (docs/V2_SELL_FOCUS_SPEC.md 24, ledger 225): **Sniper.lua** `onItem` counts the row's item search answer (others' listings with a buyout, and those under the row's fair value) into `d.seen = { n, under }`, reads only. **UI.lua** the `crowd` badge ("N listed", last in `BADGE_ORDER`), its hover tooltip (built when shown, from `d.seen`, the browse row and `d.f.key`), and `metaText`'s "may be saturated" / "saturated?" (level 3) in place of the reason for a `Core.crowd` row. No request, frame per row built once, no change to sorting, stars, chat lines or sounds.

- **Price check** (docs/V2_PHASE4_SPEC.md, v2 phase 4; replaces the Market tab: where this and the items above differ, this wins):
  - **PriceUI.lua** (in MarketUI.lua's place in the TOC; tab key `price`, label "Price check"): `ui.buildPrice(p)` builds every frame once (a v2 page, `SetAllPoints`); `QF.showPrice(x)` opens a Snipe row entry (its item, suffix, price, level window and search; its own `f` / `v` reused until a price edit, an answer for the item or a scan), a `QF.ui.ledgerItem(name)` (its link's item and suffix, no price) or nil, fills the boxes and shows the tab, sending nothing. Typing suggests saved names (`Core.nameMatches`, 5 ms at most a keystroke); Enter, a pick or a price Enter checks from saved data: `QF.fair` (the one model), `QF.verdict`, `QF.goodBuy`, the rule of the first saved search `QF.searchesFor` returns, else `QF.defaultRule()`. **Check listings now** is its one request: `QF.openDeal` of a Snipe-shaped entry for `C_AuctionHouse.MakeItemKey(itemID)` (every suffix) with `onlySfx` (your suffix name, "0" none, nil any) and `row.min` = the lower of the typed price and Good buy up to (never above it); refused while the AH is closed or the throttle is not ready ("Busy: press again"). It repaints on `QF.sell.onLive`, `QF.onTarget`, `QF.onScanDone`, `QF.onLog`, `QF.onAH`; `ui.onTick` only sets the footer.
  - **Data.lua.** Defaults gain `names = {}` (itemID -> base name) and `scanAt = { F = {}, G = {} }` (day -> that day's last full scan, server time). `QF.itemKeys(id, c)` = `keysOf(c, id).keys`; `QF.goodBuy(f, rule, c, vendor)` = `Core.goodBuy(f.v, rule, the tooltip's terms)` (the tooltip calls it). `QF.itemKeyOf` and `QF.observed` are gone.
  - **Scan.lua.** `readRow` writes `db.names[itemID]` from the `GetItemInfo` read it already makes (not for battle pets, not when the base name is not cached); `finish` writes `db.scanAt[house][today] = s.t` and prunes it to `keepDays`. The deals judge and its lists are gone (phase 5, above).
  - **Sniper.lua.** `QF.searchesFor(it)`: the saved searches, in order, that `Core.searchFinds` says would return listing `it`, each recorded as `send` records it (no request). `onItem` counts only results of `o.onlySfx` when an entry has one (a part whose name is not learned never matches).
  - **SellUI.lua.** `S.onLive = QF.hooks()`, fired with the itemKey at the end of every item search answer (`ITEM_SEARCH_RESULTS_UPDATED` and `_ADDED`), after `db.live` is written.
  - **UI.lua / LedgerUI.lua.** The tab, the build call; Snipe's detail strip link and the Ledger rows' link read "Price check >" and call `QF.showPrice`.
  - **0.4.3 (docs/V043_SPEC.md):** with `P.one` (gear, named suffix) PriceUI.lua builds Resale in inset F, the new insets FX ("The suffix on this item") and LS.others / LS.pick, `F.borrow` and the Blocked line, from `QF.itemKeys`, `Core.salesList`, `QF.salesDays` and the price-free judge's `f.j` (`newestDay`, `copies`); the suffix menu rows carry sold counts (`k.outs`). SellUI's answer handler records every answer's suffixes in `db.live`. `listed` counts this key's copies only (`keysOf` has no `depth`). Any suffix, No suffix, goods and pets are unchanged.

## Tests (pure Lua, no game)
Write one standalone test script per worker that loads the real addon files into a **mock WoW environment** and asserts the rules. Run each with a Lua 5.1 interpreter (`lua5.1 tests/<file>.lua`) from the repo root; it exits 1 on failure.
- **Worker A, `tests/glue_data_scan_test.lua`:**
  - defaults are applied and the house is detected;
  - the market lookup falls back to the itemID key;
  - buy capture comes from the auction cache on PURCHASE_COMPLETED, and AUCTION_CANCELED is ignored;
  - a post is logged with what `QF.claimPost` returns (v2 phase 3; `pendingPost` before), and an unknown post is filled in from `OWNED_AUCTIONS_UPDATED`;
  - the scan refuses within 900 s, including after a simulated reload with the same db table;
  - the scan processes rows in slices: assert that one OnUpdate tick never exceeds the budget when the mock `debugprofilestop` advances per row;
  - the retry pass, the commit into `h` per base item, the snapshot written and read back after a /reload, sales by the band windows at any gap, and the counters only within 30 min (v2 phase 2a; the 14-day size check is `tests/glue_budget_test.lua`);
  - an AH close aborts the scan;
  - `ReplicateItems` is called exactly once per `startScan`.
- **Worker B, `tests/glue_sniper_ui_test.lua`:**
  - `QuickFlips_Next` sends exactly one `SendBrowseQuery` per call, and none when the AH is closed or the system isn't ready;
  - the rotation wraps;
  - browse results produce deals, with NEW flagged only on the first pass;
  - `openDeal` sends exactly one `SendSearchQuery`;
  - the target is chosen from search rows, skipping own and account rows;
  - **the Buy button's OnClick, with every mock API call recorded, makes exactly one call, `PlaceBid`, and nothing before it.** Do this by inspecting the recorded call log after invoking the script. PostClick does the disabling;
  - the editor turns gold inputs into copper;
  - there are no global writes other than the allowed names. Wrap `_G` in a recording metatable.
- `tests/run.lua`, the pure core runner, must stay green.

## In-game checklist
After integration, write `docs/PHASE12_TEST.md`: 8-12 numbered steps the user runs in game (restart, enable QuickFlips, scan, tooltips, create a search, bind a key, press Next, open a deal, buy one cheap item, `/reload`, and what to report). Mirror the style of `docs/PROBE.md`.
