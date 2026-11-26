# QuickFlips phases 1 and 2: in-game glue and UI spec

This spec builds on the pure core (`docs/CORE_SPEC.md`: `ns.Core`, `ns.Ledger`) and the in-game probe results (ledger items 40-54; plan section "Probe results"). Read both first.

**Target:** World of Warcraft: Forever, client 1.60.1 (build 71091), with the retail 12.1.5 UI/API. TOC `## Interface: 16001`; Lua 5.1.

**API ground truth:** Blizzard's generated docs on the `forever` branch: `https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/<X>Documentation.lua`. Local copies of the AH sources and docs were kept in a temporary scratch folder (`ahsrc`, `docs`), not in the repo.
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
2. **Queries.** Every server query (`SendBrowseQuery`, `SendSearchQuery`, `ReplicateItems`) runs from a key press, click or typed slash command, at most one query per press.
   - Never queue a query for later, never repeat on a timer, never query while the AH is closed.
   - Before a browse/search query, check `C_AuctionHouse.IsThrottledMessageSystemReady()`. If it isn't ready, show "busy" and do nothing (`Core.pressNext` already encodes this).
3. **Full scan cooldown.** `ReplicateItems` runs at most once per 900 s. Save `db.lastScan = GetServerTime()` at call time and refuse within 900 s, even after `/reload`.
4. **Frame budget.** Scan processing is time-sliced: keep working while `debugprofilestop() - t0 < 5` ms, then yield to the next frame (`OnUpdate` on our own frame). 214,776 rows took 875 ms in one frame in the probe.
5. **No taint of Blizzard's AH.**
   - Never call methods on, set fields of, replace scripts on, or `hooksecurefunc` anything under `AuctionHouseFrame`.
   - Never call Blizzard AH Lua wrappers (`AuctionHouseFrame:SendBrowseQuery`, `SelectBrowseResult`, `SetPostItem`, `StaticPopup_Show` of AH dialogs, ...).
   - Never `hooksecurefunc(C_AuctionHouse, ...)`.
   - Allowed: anchoring our own frames to `AuctionHouseFrame` (`SetPoint(..., AuctionHouseFrame, ...)`) and reading `AuctionHouseFrame:IsShown()`.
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
  { v = 1, lastScan = 0, house = "auto",            -- "auto" | "F" | "G"
    opt = { cut = { F = 0.05, G = 0.15 }, k = { 0.05, 0.20, 0.60 }, goblinDepositMult = 5,
            keepDays = 14, minDays = 3, defaultMaxPct = 0.6, defaultMinProfit = 10000, sound = true },
    h = { F = {}, G = {} },        -- key -> Core history string
    sold = { F = {}, G = {} },     -- key -> Core.pushSold string (early-vanish prices)
    keymap = {},                   -- Core.itemKeyString(itemKey) -> link key learned from item searches
    sfxBonus = {},                 -- suffix text -> { [link key part, e.g. "b12754"] = day } (docs/FIX1_SPEC.md)
    log = {},                      -- Ledger events (see capture), append-only
    searches = {},                 -- saved searches (Sniper.lua owns the shape)
  }
  ```
  - On `ADDON_LOADED` for our addon: apply defaults, run `Core.prune(h[house], today, keepDays)` for both houses, and the same for the `sold` lists if they are older than `keepDays` (simple: leave `sold` as is).
  - Then fire `QF.onReady()` callbacks, a list that other files append to.
- **`QF.today()`** returns `Core.day(GetServerTime())`. **`QF.now()`** returns `GetServerTime()`.
- **`QF.house()`** returns `"F"` or `"G"`. It is `db.house` unless that is `"auto"`; for `"auto"` it is `"G"` when `C_Map.GetBestMapForUnit("player")` is one of the goblin AH zones, else `"F"`.
  - Classic uiMapIDs: Tanaris 1446 (Gadgetzan), Stranglethorn Vale 1434 (Booty Bay), Winterspring 1452 (Everlook). Verify against the forever-branch UiMap docs if possible; keep them in one table.
- **`QF.cut()`** returns `db.opt.cut[QF.house()]`.
- **`QF.keyFromLink(link)`** returns `Core.keyFromLink(link)`. **`QF.idKey(itemID)`** returns `tostring(itemID)`.
- **`QF.market(key, itemID)`** returns `value, source, samples`, or nil (phase 4: plus the history string they came from, for the Market tab).
  - It calls `Core.marketValue{ sold = Core.soldList(db.sold[house][key]), hist = db.h[house][key], lastSale = QF.lastSale(key), today = QF.today(), minDays = db.opt.minDays }`.
  - If that gives nil and `itemID` is given, it retries with key `QF.idKey(itemID)`.
- **`QF.lastSale(key)`** returns the amount of the newest `log` entry with `e == "sold"` for that key, or nil. Sales are only logged from phase 3; it is fine that this returns nil now.
- **`QF.deposit(vendor, dur)`** returns `Core.depositEstimate(vendor, dur, db.opt.k, QF.house() == "G", C_AuctionHouse.SupportsCopperValues())`.
- **`QF.dealFor(price, key, itemID, vendor, link)`** looks up the market value and returns `deal, market, source`, or nil when there is no market value and no vendor flip (phase 4: plus the `Core.stats` behind them, which Sniper keeps on each deal as `st`, with the market key as `key`, for TRAP).
  - It uses `Core.deal(price, {market, cut = QF.cut(), deposit = QF.deposit(vendor, 3), str = <from Core.stats(hist,today).str>, samples, vendor, copperOK = C_AuctionHouse.SupportsCopperValues()})`.
- **`QF.logEvent(e)`**: appends `{t = QF.now(), e = ..., name = ..., link = ..., key = ..., amt = ..., dep = ..., id = ..., house = QF.house()}` to `db.log`.
- **`QF.ahOpen`** (boolean), kept by `AUCTION_HOUSE_SHOW` / `AUCTION_HOUSE_CLOSED`.
- **`QF.onAH(fn)`** registers `fn(isOpen)` callbacks, which UI.lua uses to show and hide the panel.
- **`QF.auctionCache`**: `auctionID -> {link, buyout, qty, key, itemKey}`, filled from **every** `ITEM_SEARCH_RESULTS_UPDATED(itemKey)` and `ITEM_SEARCH_RESULTS_ADDED(itemKey)` (rows Blizzard's list loads on scroll) by reading `C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)` for `i = 1..GetNumItemSearchResults(itemKey)`.
  - Cap it at 5,000 entries; wipe it when the AH closes.
  - The same handler records `db.keymap[Core.itemKeyString(itemKey)] = QF.keyFromLink(firstRow.itemLink)`.
  - Sniper.lua also consumes this event, so the handler must not swallow it; each file registers its own frame.
- **Trade capture** (silent; phase 3 builds the views):
  - `AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID)`: if `QF.auctionCache[auctionID]` exists, log `{e="buy", id, link, key, name = (link:match("%[(.-)%]")), amt = buyout}`.
    - This also catches buys made in Blizzard's own UI; the probe confirmed the event fires for them.
    - `AUCTION_CANCELED` also fires for a bought auction, so **ignore** `AUCTION_CANCELED` for buys.
  - **Posts from our own button:** SellUI.lua's Post sets `QF.pendingPost = {link, key, name, amt = buyout, dep, dur, qty}` in its PostClick (docs/PHASE5_SPEC.md C). On `AUCTION_HOUSE_AUCTION_CREATED(auctionID)`, if `pendingPost` is set, log `{e = "post", id = auctionID, ...pendingPost}` and clear it.
  - **Posts from Blizzard's UI** (no `pendingPost`): log `{e="post", id=auctionID}`.
    - Fill in `link/name/key/amt` later, passively, when `OWNED_AUCTIONS_UPDATED` fires: Blizzard's Auctions tab queries this itself, and we never query for it. Read `C_AuctionHouse.GetOwnedAuctions()` and match on `auctionID`.
    - Leave `dep` as nil.
  - Cancel from our own button (docs/PHASE5_SPEC.md D, LEDGER_SPEC.md "Phase 5 addition"): SellUI.lua logs `{e="fee", id, name, link, cost}` when `AUCTION_CANCELED` arrives for its pending cancel, never a `cancel`; the "Auction canceled" mail stays the only cancel record, for our cancels and Blizzard's.
- **Tooltip:** `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data) ... end)`.
  - Get the link with `tt:GetItem()`. If it is nil or the tooltip is forbidden, return.
  - Add a blank line and `"QuickFlips"` in gold, then double lines:
    - `Market value (E|M|S)` with the money string, computed from `QF.keyFromLink(link)` and the itemID fallback;
    - `Listed · sell-through` from `Core.stats` (`listings` and `str` as a percentage);
    - `Max buy (30% return)` from `Core.maxBuy(0.3, o)`;
    - `Your last buy` from `db.log`.
  - Phase 4 (mockup `Tooltip.dc.html`): the market value line ends in `Core.trendText`; then `Your flips` (`n · signed profit`), `Last buy / sell` (replaces `Your last buy`: the cached last buy per key / the newest flip's net for the name, `-` when one is unknown), `Open lots` (`n, bought <age> ago`, the oldest lot) and a red `TRAP: <reason>` line from `Core.isTrap`. The name's figures come from `QF.ledger().byName`, the cached build, so a tooltip never replays the log.
  - Skip any line whose value is unknown. Use `GetMoneyString(c, true)` for money.
  - It must be cheap: no loops over the whole log on every tooltip. Cache the last buy per key in a table, updated whenever `QF.logEvent` logs a buy.
- **Slash** `/qf`:
  - no argument: toggles the panel, via `QF.togglePanel` from UI.lua, which may be nil before UI loads;
  - `scan`: `QF.startScan()`;
  - `stats`: prints key counts per house, the log size and the last scan age;
  - `house F|G|auto`;
  - `opt <name> <number>`: only for the top-level numeric options `defaultMaxPct`, `defaultMinProfit`, `minDays`, `keepDays`;
  - `help`.
  - Every message starts with `|cffffd100QuickFlips|r`.

### Scan.lua (worker A)
**`QF.startScan()`** can be called from the panel's Scan button and from `/qf scan`.
- **Refusals** (print the reason and do nothing): the AH is not open; a scan is already running; `QF.now() - db.lastScan < 900` (print the remaining mm:ss).
- **Start:**
  - set `db.lastScan = QF.now()`;
  - register `REPLICATE_ITEM_LIST_UPDATE` on our scan frame;
  - call `C_AuctionHouse.ReplicateItems()` and print "Scanning… (data arrives in about 15 s)".
  - If no event arrives in 60 s, unregister and print a failure message. The cooldown stays spent.
- **On the first `REPLICATE_ITEM_LIST_UPDATE`:** unregister it, read `n = C_AuctionHouse.GetNumReplicateItems()`, and start the time-sliced pass over `i = 0..n-1`.
- **Per row**, take `name, _, count, quality, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID, hasAllInfo = C_AuctionHouse.GetReplicateItemInfo(i)`.
  - Skip it if `buyout` is 0 or `count` is 0.
  - `classID = select(6, C_Item.GetItemInfoInstant(itemID))`. Keep only Weapon, Armor, Recipe, Battle Pet and Miscellaneous; verify the `Enum.ItemClass` names.
  - Rows with `hasAllInfo` false or `quality == -1`: call `C_Item.RequestLoadItemDataByID(itemID)` once per itemID, remember `i` for a retry pass, and continue.
  - Keep `quality >= 2` only.
  - `link = C_AuctionHouse.GetReplicateItemLink(i)`, `key = QF.keyFromLink(link)`. If the key is nil, skip the row.
  - `unit = math.floor(buyout / count)`.
  - Accumulate into `agg[key]` and, when `key ~= tostring(itemID)`, also into `agg[tostring(itemID)]`: the lowest unit price, a list of unit prices (for the median), and the count.
  - Fingerprints: `fp = key .. "|" .. (owner or "") .. "|" .. buyout .. "|" .. count`, plus `"#" .. n` to tell identical listings apart, where `n` is that base's occurrence number in this scan. Set `cur[fp] = {key, seller = owner or "", buyout = unit, bucket = C_AuctionHouse.GetReplicateItemTimeLeft(i)}`.
- **Retry pass:** after the main pass, wait 3 s (`C_Timer.After`) and run one time-sliced pass over the remembered indexes. Rows still missing data are dropped; count them for `/qf stats`.
  - If the AH closes at any point, abort: the replicate data is gone. Print "scan aborted".
- **Commit**, also time-sliced, per agg key: `db.h[house][key] = Core.commitDay(db.h[house][key], {min, med = Core.median(list), n = count, s = 0, early = e, late = l, new = w}, today, keepDays)`.
  - `s` is 0 because sellers are hidden.
  - `e`, `l` and `w` come from the diff; they are 0 when there is no diff.
- **Diff:**
  - If `QF.prevScan` exists, was taken ≤ 1800 s ago and is in the same house, `byKey = Core.scanDiff(QF.prevScan.fps, cur)`.
  - Its counts feed the commit above, and each `earlyPrices` entry goes into `db.sold[house][key] = Core.pushSold(...)` (keep 10).
  - Only diff what was observed: a kept row dropped for missing item data or a nil key marks its itemID unread (all pet keys share one mark), and keys whose itemID is unread in this scan or the previous one get no diff. A `REPLICATE_ITEM_LIST_UPDATE` with `n == 0` is not taken as the scan (the 60 s timer fails it).
  - Then `QF.prevScan = {t, house, fps = cur, unread}`. It is kept in session memory only, never saved, and dropped after 1800 s.
- **Finish:** print "Scan done: N listings, K items, M skipped (no item data yet)" and call `QF.onScanDone` callbacks (UI refresh).
- **`QF.scanState()`** returns `{running = bool, nextIn = seconds or 0}` for the UI countdown.
- **Phase 4 additions** (docs/PHASE4_SPEC.md A):
  - The scan reads `QF.ctx()` (`{house, today, copperOK}`) and the realm hour (`GetGameTime()`, as Blizzard's GameTimeUtil does) once at start. `QF.market(key, itemID, c)`, `QF.deposit(vendor, dur, c)` and `QF.dealFor(price, key, itemID, vendor, link, c)` take that `c` (optional; default `QF.ctx()`), so judging keys makes no API calls.
  - Per row it keeps, from what it already read, the first link, name and quality of each link key, the item class, and the vendor price (the 11th return of the one `GetItemInfo` per item).
  - The commit adds each key's diff `new`/`early` to its class (pets are class 17); a key only the previous scan had takes the previous scan's class (`prevScan.cls`).
  - A time-sliced `judge` pass after the commit checks link keys only (keys with listings this scan): `QF.dealFor` with the scan's `c` against `opt.defaultMinProfit`/`opt.defaultMaxPct` (market rule only, no vendor flips) into `db.scanDeals` (top 50 by profit), and `Core.floodRatio` into `db.flooded` (top 30 by ratio), both `{t, house, list}`, replaced at every finish.
  - A scan pair (diff) adds `Core.hourAdd(day.m, hour, minutes, 1)` and per class `Core.hourAdd(day[class], hour, new, early)` to `db.hours[house][today]`, then `Core.pruneDays`. `QF.hours(cls)` is `Core.hourTotals` for the current house; `QF.observed()` is its `{minutes, days}`.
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
  - calls `Core.pressNext(QF.snipe, QF.ahOpen, C_AuctionHouse.IsThrottledMessageSystemReady(), #list)`;
  - on `"query", i`: `QF.snipe.current = list[i]`, `C_AuctionHouse.SendBrowseQuery(QF.searchQuery(list[i]))`, `QF.snipe.waiting = "browse"`;
  - otherwise it shows the status: `closed`, `busy` or `none` (none = "no saved searches yet").
  - `QF.snipe = {i = 0}`.
  - This is at most one query per press and never queued.
- **`AUCTION_HOUSE_BROWSE_RESULTS_UPDATED`:** handle it only when `QF.snipe.waiting == "browse"`, and clear `waiting`.
  - Build rows from `C_AuctionHouse.GetBrowseResults()`: `{key = Core.itemKeyString(r.itemKey), itemKey = r.itemKey, min = r.minPrice, qty = r.totalQuantity, own = r.containsOwnerItem}`.
  - Run `Core.browseDiff(QF.snipe.prev[searchName], rows)`. Store the returned map in `QF.snipe.prev[searchName]` (memory only) when judging finishes, so a dropped batch is flagged NEW again.
  - **Judging is time-sliced** (5 ms slices on OnUpdate; the event handler itself only builds rows and diffs, about 2 ms, so a frame that runs both stays near 7 ms): a 500-row batch costs tens of ms once history builds up. A new Next press or the AH closing drops the unfinished batch; `status` stays `query` until it finishes, then becomes `done` unless a press or deal click changed it meanwhile. Closing the AH clears `status`.
  - **For each row:**
    - market key = `QF.marketKeyFor(row, name, base, ctx)`: `db.keymap[row.key]`, else for `itemSuffix > 0` the suffix's learned bonus with history here, else `tostring(itemKey.itemID)` (docs/FIX1_SPEC.md);
    - `base, ..., vendor = C_Item.GetItemInfo(itemKey.itemID)` (may be nil if not cached);
    - `deal = QF.dealFor(row.min, mkey, itemID, vendor, nil, ctx)`, with the same one `QF.ctx()`.
  - **Filters:**
    - `ilvlMin/ilvlMax` against `itemKey.itemLevel`, where 0 means no limit;
    - `suffixes`, checked against `C_AuctionHouse.GetItemKeyInfo(itemKey)`'s `itemName`, skipped when nil;
    - `Core.isHit(row.min, deal, {minProfit = s.minProfit, maxPct = s.maxPct, market = market})`, or `deal.vendorFlip` when `s.vendor` is true;
    - skip rows that are our own.
  - **Results:**
    - `QF.snipe.deals` = the hits sorted by `deal.score` descending, each `{row, deal, market, source, isNew = (flagged by browseDiff)}`;
    - if any hit is new and `s.sound` is on, `PlaySound(SOUNDKIT.RAID_WARNING)` and print one chat line;
    - call `QF.onDeals` callbacks.
- **`QF.openDeal(d)`:** UI.lua calls it from a deal row's OnClick. It is one query and only runs if `IsThrottledMessageSystemReady()`. It calls:
  ```lua
  C_AuctionHouse.SendSearchQuery(d.row.itemKey, {{sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false}}, true)
  ```
  and sets `QF.snipe.waiting = "item"; QF.snipe.itemKey = d.row.itemKey`.
- **`ITEM_SEARCH_RESULTS_UPDATED(itemKey)`:** handle it when `waiting == "item"` and `Core.itemKeyString(itemKey) == Core.itemKeyString(QF.snipe.itemKey)`.
  - Read the rows and take the first with `buyoutAmount > 0` that is not `containsOwnerItem` and not `containsAccountItem`.
  - Recompute the deal with the exact `QF.keyFromLink(itemLink)`.
  - Uncollected check: `C_TransmogCollection.PlayerHasTransmogByItemInfo(link) == false`, inside pcall.
  - Set `QF.snipe.target = {auctionID, buyout, link, name, deal, uncollected}`, clear `waiting`, and call `QF.onTarget` callbacks.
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
  - Each row shows the item name in quality color (from `C_Item.GetItemQualityByID` or the link), price, market with its source letter, profit, ROI %, and badges: `NEW`, `VENDOR`, `UNCOLLECTED`.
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
  - After `AUCTION_HOUSE_PURCHASE_COMPLETED` for `t.auctionID`, print "Bought X for Y" and remove that deal from the list.
- **Post, Confirm post and Cancel** live on the Sell tab (SellUI.lua, docs/PHASE5_SPEC.md C-D), under the same rule 1 pattern as Buy.
- **Look:** use Blizzard's own templates and fonts (`GameFontNormal` is gold and `GameFontHighlight` is white) so it looks native. Money uses `GetMoneyString`. Quality colors use `ITEM_QUALITY_COLORS[q].hex` or `C_Item.GetItemQualityColor` if present.
- Expose `QF.togglePanel()`.
- **Phase 4** (docs/PHASE4_SPEC.md B-C, item 124):
  - A third tab, **Market** (MarketUI.lua, after LedgerUI.lua in the TOC), which works docked and floating. `QF.showMarket(item)` shows `{name, key, quality, link}` there: a Snipe deal (right-click), `QF.ui.ledgerItem(name)` (right-click in any Ledger view), a scan list row (click) or a name typed in the Item box and Enter (Snipe deals, both scan lists and the ledger's names; the first A-Z containing the text, an exact name first, with "1 of N matches").
  - Shift-click is not built: on forever `ChatEdit_InsertLink` is only a deprecated alias (Blizzard_DeprecatedChatInfo, loaded with the `loadDeprecationFallbacks` CVar) and Blizzard calls `ChatFrameUtil.InsertLink` itself, so a hook on the global never runs.
  - **Ctrl-click** on a Scan deals row while the AH is open is one `QF.openDeal` (one `SendSearchQuery`) against the default deal rule, then the Snipe tab. The ItemKey comes from `QF.itemKeyOf(key)` (`db.keymap`, an earlier item search of that link key, else an ItemKey a browse row inferred this session), else `{itemID, C_Item.GetDetailedItemLevelInfo(link), 0, 0}` (a suffix variant's `itemSuffix` is not in its link). With the AH closed the row only shows the item, and its tooltip says "Open the auction house". A row with no ItemKey (a pet never searched) promises no Ctrl-click search.
  - Both lists show only when their `house` is `QF.house()`; otherwise they are empty ("Run a Scan here to fill this").
  - Built once: the Item box, 8 cards, 14 bar frames with one texture each, 2 x 24 hour cells, two lists (`makeTable`, 6 rows). A refresh only sets text, colours, heights and visibility. It runs on show, on a choice, and on `onScanDone` / `onLog` while visible.
  - Best hours use the item's class, or every class when that class shows activity in fewer than 3 hours.
  - The Snipe deal badges show a red **TRAP** first; `makeTable` takes `t.right(item)` for right-clicks (rows then register `LeftButtonUp` and `RightButtonUp`).
  - The logo (`Interface\AddOns\QuickFlips\Media\Icon`, 16 px) sits left of the panel title and inside the toggle button's left edge (the button is 116 px, so its centred text clears it).
- **Phase 6** (docs/PHASE6_SPEC.md B-D):
  - **Data.lua.** `opt.dailyCap`, `itemCap` and `tiedCap` (gold, 0 = off) and `opt.alert`, `dealChat` and `loginSummary` (1 = on) are defaults and `/qf opt` names. `QF.spentToday()` sums today's buys, walking the log back to its first older entry (the log is in time order).
  - **Ideas tab.** A fifth tab, **Ideas** (IdeasUI.lua, after SellUI.lua in the TOC), works docked and floating.
    - It holds the two cap bars, "N suggestions" and a pool of 6 cards, built once. Each card has a tag, a title, a reason of up to 3 lines, an action and an X. The mouse wheel scrolls one card at a time.
    - It refreshes on show and, while visible, on onLog, onScanDone, onAH and `QF.sell.onOwned`. SellUI.lua fires that hook after reading the owned auctions, so the order of the two event handlers does not matter.
    - "Create saved search" calls `QF.ui.addSearch(t)`: the editor defaults plus `t`, added last and opened in the editor on the Snipe tab. It is disabled away from the AH, as Snipe is.
    - "Open in Sell" calls `QF.showSell(name, true)`: the item is selected, and no search is sent.
    - The X calls `Ideas.dismiss`.
  - **Buy.** The refresh (`tick`) disables Buy and labels it:
    - "Over daily cap (Y)" when `QF.spentToday()` plus the buyout is over dailyCap;
    - otherwise "Over item cap (Y)" when the buyout is over itemCap.

    The OnClick is unchanged.
  - **Snipe status.** While `QF.ledger().hold.tiedUp` is over tiedCap, the status line starts with a red "gold tied up over cap", which replaces "Search i of n:" so the line still fits.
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
  - **Sniper.lua.** "New deal: [name] for X (about +Y). Press <key> at the auction house." prints once per ItemKey and price per session, only with opt.dealChat, and not on a search's first look this session (every row is NEW then). A browse row has no link, so the bracketed name is coloured by quality and is not clickable.

## Tests (pure Lua, no game)
Write one standalone test script per worker that loads the real addon files into a **mock WoW environment** and asserts the rules. Run each with `lua5.1 tests/<file>.lua` from the repo root; it exits 1 on failure.
- **Worker A, `tests/glue_data_scan_test.lua`:**
  - defaults are applied and the house is detected;
  - the market lookup falls back to the itemID key;
  - buy capture comes from the auction cache on PURCHASE_COMPLETED, and AUCTION_CANCELED is ignored;
  - a post is logged with `pendingPost`, and an unknown post is filled in from `OWNED_AUCTIONS_UPDATED`;
  - the scan refuses within 900 s, including after a simulated reload with the same db table;
  - the scan processes rows in slices: assert that one OnUpdate tick never exceeds the budget when the mock `debugprofilestop` advances per row;
  - the retry pass, the commit into `h` for both the link key and the itemID key, and the diff feeding `sold` on a second scan within 30 min;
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
