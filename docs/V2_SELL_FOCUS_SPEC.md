# QuickFlips v2: Sell, one item at a time (build spec)

Status: design approved 2026-11-28 ("Yes, defaults, build"); amended 2026-11-29 for ledger 207 (your suffix only: section 7.8, which wins over anything older here) and for ledger 210 and 213 (History shows your suffix only, section 10; a grouped browse row never hides a row, 7.8; Check nearby now off on a posted item, 7.6; a browse-only item's name and level, 7.7; "N of them yours", 7.8) and for ledger 208, 209 and 211 (one search by itself when an item comes into view, and Post all copies: section 21, which wins over anything older here). This spec is self-contained: build from it, `docs/V2_PHASE3_SPEC.md` (the Sell tab as built, cited as "P3 x.y") and the repo. It is a **delta on P3 and today's `SellUI.lua`**: what is not named here stays as it is. "The boards" are the approved Sell focus boards (the focused item, its states, and the shared panel they mount); everything this build needs from them is restated below, and where this spec and a board differ, this spec wins and section 19 says why.

The user's words: "The content is there, but it is too squished... very clear per item... when I'm selling an item, I immediately want to see all nearby items, including the same one with the same affix, with a default of +-10 levels... focused on each item at a time, so each segment is not squished into quadrants."

And on 2026-11-29 (ledger 207): "for the sell tab I only care about seeing items of the same suffix of the item being sold".

Decisions taken (the defaults):
1. **A**: the list shows +-10 required levels (a stepper, 0-20); fair value and the suggestion keep counting +-3 (`opt.sim`, decision D3). Moving the stepper never moves a price.
2. After a post, focus **advances to the next item**; Post waits at least 1 s.
3. ~~"This item, other suffixes" starts folded~~: superseded by ledger 207, the group is gone (7.8).
4. The **price ruler is dropped** (`C.sellRuler` deleted).
5. "The same one with the same affix" is the gold group 1; since ledger 207 the whole list is your suffix only (7.8): group 3 lists only similar items with a listing of your suffix, counted over those listings. There is no "Your suffix first" switch.

Target: World of Warcraft: Forever, client 1.60.1, retail 12.1.5 UI/API, TOC 16001, Lua 5.1. The game loads `QuickFlips/` live through a junction and the user plays with it: keep the tree loadable at all times (build and test in a copy, then copy whole files over). Do not commit.

User facts: UI scale 0.64, the 760 x 620 panel docks; Faction AH cut 5%; gear is listed one item per auction, mostly at 8 h; the real sample (section 15.1) is house F, last full scan 2026-11-27 23:49 UTC.

---

## 1. Hard rules (GLUE_SPEC "Non-negotiable rules"; P3 1, unchanged)

1. **P13 restricted buttons.** A restricted button is a `UIPanelButtonTemplate` Button with no global name, `RegisterForClicks("LeftButtonUp")`, an `OnClick` that holds only its one `C_AuctionHouse` call behind pure reads, set exactly once, and every other thing in `PostClick`. No `pcall`/`xpcall`/`securecall`, no `Disable`, log, state change or timer before the call; no `PreClick`, `HookScript`, `OnMouseDown`, `OnMouseUp`.
   - **Post** keeps the proven line byte for byte (it is in `SellUI.lua` today):
     `local function postOnClick(self) local p = self.post; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.PostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end`
     and now there is **one** Post button, so `pb:SetScript("OnClick", postOnClick)` runs once in the whole file.
   - **Buy** (UI.lua), **Confirm post** and **Cancel** lines stay byte-identical to HEAD:
     `buy:SetScript("OnClick", function() local t = QF.snipe.target; if t then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)`,
     `confirm:SetScript("OnClick", function() local p = QF.sell.warn; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.ConfirmPostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end)`,
     `b:SetScript("OnClick", function(self) local id = self.auctionID; if id then C_AuctionHouse.CancelAuction(id) end end)`.
2. **One click, at most one request or AH action.** Nothing is sent on navigation, selection, focus change, tab or view open, folding, the stepper, events, timers, `OnUpdate` or `OnShow`, **except the one search an item that comes into view sends by itself (ledger 208, section 21.1)**. `IsThrottledMessageSystemReady()` before every request; nothing while the AH is closed. **At most one unresolved post. A double-click never posts a second item** (section 9).
3. **No Blizzard frame modified.** The one read stays the read-only, nil-safe `AuctionHouseFrame.ItemSellFrame:GetItem()` (ledger 189). No hooks, no new globals, no named frames. Every frame, font string and texture is created once in `ui.buildSell`; a paint only sets text, colours, sizes, points, alpha and visibility.
4. **Forever names only** (section 18). On-screen text is ASCII plus `·` and `×`; ✓ ⚠ ▼ and the coins are the 2b art (P3 1.4). So the boards' `‹ ›` are `<` `>`, `…` is `...`, `−` is `-`, `▸` is `>`, `±10` is `+-10`.
5. **No outside code**: no Auctionator, no libraries.
6. **Repo hygiene**: no authoring-tool attributions, no scratch or temp paths, no player names in any repo file (code, tests, fixtures, docs).

---

## 2. Requirements (ledger "Sell focus build")

| # | Requirement | Where |
|---|---|---|
| 198 | This spec: a delta on P3 and today's SellUI.lua, self-contained, every item cited. | this file |
| 199 | One item at a time: the queue strip of bag-item tiles each with its price, Previous / Next and "N of M", click a tile to jump (order fixed when chosen; nothing sent); the item header; the nearby body; the price strip; no quadrants; fits 760 x 620 at Size 100% with text >= 12 px. | 4, 5, 6 |
| 200 | Nearby listings from the last snapshot with no request: group 1 (gold, always open, "only yours" / "none listed"), group 2 (removed by 207), group 3 (same class, subclass, slot, quality; +-10 by default; one global saved stepper; one row per item; closest level then cheapest; the design's columns; the +-3 divider); the "Your price · N cheaper above" marker; Check nearby now = 1 browse, Check this item now = 1 item search. | 7 |
| 201 | Yours at scan time: a snapshot listing is Yours when it matches one of your posts (item, suffix, unit price) still up at the scan; shown with a badge, never counted in the suggestion, rank or fair value. | 7.2, 7.3 |
| 202 | Price strip: four one-click cards, large boxes, one plain sentence with real numbers, You make, deposit, 8 h default, a large Post; decision 1 A; no ruler. | 8 |
| 203 | Post flow: one Post, the P13 line set once; one unresolved post; advance after CREATED; Post disarmed >= 1 s after any Post click and after any automatic or manual focus change (CREATED inside the double-click window included); Confirm kept; the Blizzard-slot and inSlot guards kept; posts booked only at CREATED, matched to the item that left the bags. | 9 |
| 204 | History behind its own switch; Your auctions unchanged and one click away; every board state (after Post with the disarm, no fair value, Blizzard's Sell slot, stack, empty bags, AH closed, no scan). | 10, 11, 12 |
| 205 | Tests and acceptance on the real sample (fixture with no player names); 6 posts in 6 clicks with advance; error/timeout never books the wrong item; a double-click within 1 s never posts the next item (CREATED at 0.1 s and 0.3 s); nothing sent on navigation, selection, tab open; every restricted OnClick exact and set once; preview states for every board state, nothing clipped; suites green; luac clean; mutation-checked. | 15, 16, 17 |
| 206 | In-game checklist `docs/V2_SELL_FOCUS_TEST.md`. | 20 |
| 207 | Your suffix only: group 1 stays; group 2 removed; group 3 only similar items (same class, subclass, slot, quality, +-10 by default) with a listing of your suffix, each row over those listings (count, cheapest, median; their prices in the tooltip); the marker and every "N cheaper" over your suffix's listings; plain empty states; the price model unchanged (decision 1 A) and said so. | 7.8 |
| V29 | Fresh-eyes verification passes. | 17.4 |

---

## 3. What is removed, what stays, file by file

### 3.1 Removed (with their tests)
- The bags **table** (`bagList`, `makeBag`, `fillBag`, the per-row Post buttons, `reveal`, `shownRows`), the **detail quadrant** (`D`: name, meta, boxes, row duration, reasoning, history and deposit lines, Similar listed now, its stepper and Same suffix only), the **ruler** (`RU`, `setRuler`, `TICK`, `W`), the global **Suggest row** (`T.mode`, `T.caption`, `S.mode`), **Hide / Show details** (`T.details`, `opt.sellDetails`), the top-row **"New posts last"** control (`T.dur`; the setting moves into the price strip), the **per-row duration** (`S.dur`, `durOf`), the per-row level range (`S.x`) and `S.same`.
- `Core.lua`: `C.sellRuler`, `C.listedBand`, `C.rankText`, `C.ordinal` (no caller is left).
- `UI.lua`: `box.setRows` in `makeTable` (Sell was its only caller).
- `Data.lua`: `sellDetails` in `defaults()` (an old saved file keeps the key; nothing reads it).

### 3.2 Stays as it is (P3 sections)
The bag scan, lots and cost basis (4.1-4.3), posted placeholders (4.4, now tiles), `QF.showSell` (4.6, now focuses), similar listings L and the same-suffix rule (5.1-5.2, with section 7.2's change), live sets (5.3), all pricing in `Core.sellPrice` / `C.sellChoices` / `C.sellMarkup` / `C.sellUsual` / `C.lastSale` / `C.breakEven` (6, unchanged), `C.sellRank` (now only for 7.4's counts), `postOnClick`, `postPostClick` (+ one call), `inBags`, `inSlot`, `inBlizzardSell`, `release`, `giveUp`, `warned`, `QF.claimPost`'s claim rule (11.4, + the advance), the 5 s timeout, POST_WARNING and Confirm (11.6), `opt.sellDur` (default 2 = 8 h; Blizzard's duration never read or written), deposit and You make (`make`, `depositOf`), Check now's query and Snipe hand-off (9.6, range changed), Check this item now (9.7), `/qf stats` (11.8), Your auctions (12, moved up, section 11), own cancels (14), the events list (13).

### 3.3 Files
| File | Change |
|---|---|
| `SellUI.lua` | The bags view rewritten (sections 4-10); Your auctions moved up 34 px with 11 rows (11). |
| `Core.lua` | New pure `C.sellNearby` (7.4). `C.ownLayer` gains a 6th argument `mine` (7.3). Removed: 3.1. |
| `Ledger.lua` | New pure `L.upAt(events, T)` (7.2). |
| `Mail.lua` | `QF.ledger()` keeps `r.events = events` (the sorted list it already builds). |
| `Data.lua` | `QF.ctx()` adds `mine` (7.2); `QF.similarListings` marks instead of removing and adds `band`, `lvl`, `mine` (7.2); `QF.fair` passes `c.mine` to `ownLayer` (7.3); `defaults()`: `sellRange = 10`, `sellFold3 = false`, `sellDetails` removed (no `sellFold2`: 7.8). |
| `UI.lua` | The header strip's own layout on the Sell tab (4.2); `box.setRows` removed. Buy untouched. |
| `Sniper.lua`, `Scan.lua`, `LedgerUI.lua`, `IdeasUI.lua`, `MarketUI.lua`, `Ideas.lua`, TOC, `Bindings.xml` | Not edited. IdeasUI keeps `QF.showSell(name, true)`, `QF.sell.onOwned`, `S.statusOf`. |
| tests | Section 15-16; new fixture `tests/fixtures/sell_nearby.lua`. |
| `docs/V2_SELL_FOCUS_TEST.md` | New (section 20). |

---

## 4. Layout and frame tree (760 x 620 panel; panel coordinates, y down from the top)

### 4.1 Regions
| y | Region | Built as |
|---|---|---|
| 0-32 | Title bar | unchanged |
| 32-68 | Header strip | Sell's view switch and Order on the left, the shared header's scan caption and Scan on the right (4.2) |
| 72-104 | Queue row | inset 736 x 32 at (12, 72) (section 5) |
| 108-148 | Item header | (6.1) |
| 152-478 | Nearby inset | inset 736 x 326 at (12, 152): header bar y 156-186, the list y 190-474 (**284 px**) (section 7) |
| 482-606 | Price strip | inset 736 x 124 at (12, 482) (section 8) |
| 620+ | Tabs | unchanged |

Empty bags: the item header, the nearby inset and the price strip hide; one inset 736 x 498 at (12, 108) shows instead (12.4). The notice bar (P3 7.4) moves to (12, 72) 736 x 32, over the queue row, frame strata HIGH; it now carries only the Confirm prompt and "<name> is not in your bags" (8 s).

### 4.2 Header strip (y 32-68)
- **View switch** `T.view = ui.seg(page, { "In your bags 6", "Your auctions 4" }, 30, ...)`, TOPLEFT (12, -35), parts sized to their labels + 24 (P3 7.2's `fitSeg`), both views. Counts as P3 4.5 (tiles shown; owned auctions after a read).
- **Order**: a `ui.btn(page, "link", ...)` 12 px, LEFT 8 px after the switch, label "Bag order" or "Most profit" followed by the ▼ art (`ui.ARROW`, `ui.ARROW_DOWN`, 10 x 8). Bags view with at least one tile only. Toggles P3 4.4's order (`S.sort`, `profitOrder`, `ordered`); sends nothing. Tooltip: "Bag order, or most profit first. The order is set when you choose it and never changes under the mouse. Sends nothing."
- **Shared header on the Sell tab** (UI.lua `header()`, and on every tab switch): while `shown == "sell"`, `houseText` ("Faction AH · 5% cut") and `scanText` are two right-aligned 12 px lines whose right edge is 8 px left of `scanBtn` (houseText TOPRIGHT y -3, scanText TOPRIGHT y -18 of the header frame), `scanText` uses the short form "Last scan 23:49 · 4 h ago" (`warn` colour when over 3 h old; "No scan yet" without a snapshot; the long form stays its tooltip), and `scanBtn` is `max(72, label width + 24)` wide. On every other tab both go back to today's points, text and 164 px width. Only points, text and width change (rule 3).

### 4.3 Frame tree (built once in `ui.buildSell`; fields on the page for the tests and the preview)
```
pages.sell (SetAllPoints)                          pg.top = T
  T.view, T.order                                  header strip (4.2)
  bagsView (SetAllPoints)                          pg.bags
    Q  inset (12,72) 736x32                        pg.queue   (5)
       Q.prev, Q.tiles[1..6], Q.next, Q.pos, Q.empty
    H  frame (12,108) 736x40                       pg.head    (6.1)
       H.icon (36, quality border), H.name, H.meta, H.check
    B  inset (12,152) 736x326                      pg.body    (7)
       B.view, B.levels, B.minus, B.range, B.plus, B.cap, B.checkNow, B.histCap
       B.list (inset x 4, y 38, 718x284; wheel) + B.lines[1..12] + B.track (10x284 at inset x 722)
    P  inset (12,482) 736x124                      pg.strip   (8)
       P.cards[1..4], P.listAt, P.boxes[1..3] + coins, P.makeLbl, P.make, P.dep, P.why,
       P.durLbl, P.dur, P.post (= pg.post), P.status, P.statusCheck
    E  inset (12,108) 736x498                      pg.empty   (12.4)
  aucView                                          pg.auctions, pg.aucList (11)
  N  notice bar (12,72) 736x32 + confirm           pg.notice, pg.confirm
```

---

## 5. The queue row (ledger 199; y 72-104)

### 5.1 Contents and order
- Every row `scanBags()` returns (P3 4.1-4.4: items, posted placeholders in their old slot, posting / released placeholders), **with stacks moved to the end** (a stable partition: non-stack rows in bag order, then stacks in bag order). "Most profit" (P3 4.4) already puts stacks last; its order is fixed when chosen or when the page shows, and a card pick or a typed price never re-sorts.
- `rows` (this list) is the queue. `N` = `#rows`; "1 of 6" is the focused row's index in `rows` and `#rows` (14 px white, right-aligned at panel x 745, y 88).

### 5.2 Tiles (inset coordinates; the inset's inner row starts at (3, 3))
- `Q.prev` quiet 28 x 26 "<" at (3, 3); tiles 94 x 26 at (35 + 98(k - 1), 3), k = 1..6; `Q.next` quiet 28 x 26 ">" at (623, 3); `Q.pos` right-aligned at inset x 733.
- A tile is a plain Button (not restricted): `ui.fill` `head`, a 1 px `line2` edge (`gold` when focused, plus a `gold` fill at 0.12), an icon 20 x 20 at (4, -3) with the quality border (`Interface\Common\WhiteIconFrame` tinted, as `makeTable`; `dim` when posted), and at x 28 one of:
  - an item: its price in `table` money, 12 px (`white` when focused, `body` otherwise), at most 62 px;
  - posting (`S.pend` or a released placeholder): "Posting" (12 px `body`);
  - posted: the ✓ atlas 10 x 10 then "8 h" (12 px `plus`; the post's own duration);
  - a stack: "Stack" (12 px `sec`), the tile at alpha 0.6 (posted ones 0.75);
  - plus the ⚠ texture (`ui.ALERT`, 12 x 12 at (1, -1)) when the item is the one in Blizzard's own Sell slot (`inBlizzardSell`, AH open only).
- Tile tooltip: "Jade Legplates of the Champion · suggested 6g 67s. Click to show it. Sends nothing." (`exact` money; "posted for 8 h at 6g 67s", "posting", "a stack: sell it in Blizzard's Sell tab" in place of the price part; " · in Blizzard's Sell tab" appended when it is).
- **Click** a tile: `setFocus(guid)` (9.4). Sends nothing.
- `Q.prev` / `Q.next`: `setFocus` of the nearest row before / after the focused one in `rows` whose kind is `item` and that is not posted or posting; disabled (with "No earlier item to post" / "No later item to post") when there is none. Tooltips "Previous: the item before this one that isn't posted yet. Sends nothing." / "Next: ...".

### 5.3 Pages (more than 6 rows)
A pure local `pageOf(n, first)` gives the window: page 1 starts at 1 and shows rows 1-6 when `n <= 6`, else rows 1-5 and a **next tile** "6-12 >" (the remaining range); a later page starting at `first` shows a **previous tile** "< 1-5" (rows before it), then rows `first..first + 3` and a next tile, or, when at most 5 rows remain, rows `first..n`. Page starts are 1, 6, 10, 14, ... A page tile has no icon, centred 12 px `body` text; clicking it, or the wheel over the queue inset, moves one page; sends nothing and never changes focus. `S.page` (session) follows the focus: whenever the focused row is outside the window, the page that holds it is shown.

### 5.4 Empty
No rows: the tiles, arrows, `Q.pos` and Order hide; `Q.empty` "No items to sell in your bags. Bound items are hidden." (12 px `sec`, at inset (12, -10)).

---

## 6. The focused item

### 6.1 Item header (y 108-148)
- `H.icon` 36 x 36 at (12, 110) with the quality border. `H.name` at (58, 108): 16 px (`FONTS[16]`), the quality colour, 500 wide, ends "...".
- `H.meta` at (58, 129), 12 px `sec`, width = (the button's left) - 8 - 58: "Legs · Plate · Req. 46 · ilvl 51 · cost 2g 59s 48c (paid 2g 40s, deposits 19s 48c)" (`exact` money; slot `C_Item.GetItemInventorySlotInfo(inv)`, type `C_Item.GetItemSubClassInfo(class, sub)`; "farmed" or nothing without a basis). When too wide, drop the "(paid ..., deposits ...)" part, then the type, then "ilvl N". The full line is its tooltip.
- `H.check` **Check this item now**: quiet, 28 tall, width label + 24, TOPRIGHT (748, -114). Label "Check this item now", or "Checked just now" / "Checked 4 min ago" while `S.liveItem[id]` is fresh (15 min). Disabled with "Open the Auction House" when closed; hidden for a stack. Sends 1 search (7.6).
- Stack in focus: the meta line reads "Stackable: sell it in Blizzard's Sell tab".

### 6.2 The model per item (pure reads, no request)
`refresh()` (P3) builds `row.m` for every `item` row as today's `model()`, except:
- the pricing window is always `opt.sim` (no `S.x`); L = `listings(row, fx, opt.sim, c)` with every `mine` entry left out (7.2) and the live rules of 7.6;
- `row.m.near` is not built here: the nearby list is built for the focused row only, at paint (7.4).

`priceOf(row)` (P3) with `S.choice[guid]` (the card) in place of `S.rowMode` / `S.mode`: the pending post's buyout; a posted placeholder's price; a typed `S.custom[guid]`; the chosen card's point; Suggested when the card has none.

---

## 7. Nearby listings, the main body (ledger 200, 201)

### 7.1 Header bar (inset y 4-34; panel y 156-186)
- `B.view = ui.seg(B, { "Nearby listings 10", "History" }, 30, ...)` at inset (8, -4); the count is every listing with your suffix in groups 1 and 3 (folded ones included; 7.8). `S.body` ("nearby" first). **Every focus change sets `S.body = "nearby"`.** Sends nothing.
- Nearby only: "Levels" (12 px gold), `B.minus` quiet 24 x 24 "-", `B.range` 14 px white 34 wide centred "+-10", `B.plus` quiet 24 x 24 "+". They step `opt.sellRange` by 1 within **0-20** (saved, default 10; disabled at the ends), one setting for every item, and refresh; sends nothing, and under decision 1 A never changes a price. Tooltips: "Narrower level range. Sends nothing." / "Wider level range. Sends nothing."; on the value: "Showing req. 36-56. Fair value and the suggestion count req. 43-49."
- `B.checkNow` **Check nearby now**: secondary, 26 tall, width label + 24, TOPRIGHT inset (728, -6) (7.6).
- `B.cap`: 12 px, right-aligned 6 px left of `B.checkNow`, starting 6 px after `B.plus`, ends "...", the long form in its tooltip:

| When | Text (colour) | Tooltip |
|---|---|---|
| from the snapshot | "Last scan, 4 h ago" (`sec`; `ui.ago`) | "From your last full scan, 4 h ago: every listing with your suffix. Nothing was asked for to show this." |
| a live browse for this item and range | "Live, just now" / "Live, 3 min ago" (`plus`) | "A browse returns the cheapest listing of each item and suffix, with its count. Medians stay from your last scan." + " First 500 only." when not full |
| search outcome, 8 s (a display timer) | "Replaced: press again", "Failed: press again", "Busy: press again", "Open the Auction House" (`warn`) | "Replaced by another search: press Check nearby now again", "The search failed: press Check nearby now again", "Busy: the Auction House needs a moment", "Open the Auction House" |
| no fresh snapshot | "No scan in 3 days" / "No scan yet" (`warn`) | the group note's words (7.5) |

- History view: the Levels controls, `B.cap` and `B.checkNow` hide; `B.histCap` "From your saved scans and your own log. Sends nothing." (12 px `sec`) shows after the switch. The switch's History tooltip: "This item's listing prices, and your sales, log and sales seen with your suffix. Sends nothing." (10).

### 7.2 Which listings are yours (ledger 201)
**Rule.** A listing of the last snapshot is **Yours** when it matches, by item, suffix and unit price, a post of yours that was **up at the snapshot's time** `T = snap.t`: posted before `T`, its duration not run out by `T`, and not closed (sold, expired, cancelled) by an event logged before `T`. It holds even when the item has since come back or been posted again. One post marks at most one listing.

**`L.upAt(events, T)`** (Ledger.lua, pure; `events` = `L.sortEvents(log)`, time-ordered). One walk over **all** events, keeping per name a FIFO of open posts:
- `post`: push `{ name, key = ev.key, ask = ev.amt and floor(ev.amt / max(ev.qty or 1, 1)), t = ev.t, dur = ev.dur }` (every post is pushed, even one without `key` or `amt`, so the pairing matches `L.replay`'s);
- `sold`, `expired`, `cancel`: pop the oldest open post of that name and set its `close = { e = ev.e, t = ev.t }` (the replay's `oldest(name, true)` order). `fee` closes nothing (as in the replay; the cancel mail does).
- Returns, in post order, every post with `key` and `ask`, `t < T`, `t + DUR[dur or 3] > T` (`DUR = { 7200, 28800, 86400 }`) and `not close or close.t >= T`, each as `{ name, key, ask, t, dur, closed = close and close.e }`.
- `Limit:` a post with no `dur` counts as 24 h; a cancel done before the scan whose mail is read after it, or a sale before the scan read after it, still counts as up (no listing of it is in the snapshot, so only a stranger's listing at exactly your price could be marked).

**`QF.ledger()`** (Mail.lua) keeps `r.events = events`.

**`QF.ctx()`** (Data.lua) adds `mine = yoursAt(led, house)`: for the house's snapshot when `Core.snapFresh`, from `L.upAt(led.events, snap.t)`, `mine[itemID] = { prices = { ask, ... }, at = { ["<part>:<price>"] = count } }` with `itemID = Core.itemIDFromKey(key)` and `part = key:match("^%d+:(.+)$") or "0"` (the snapshot's own group names, Scan.lua). Memoized on the ledger table and `snap.t` (a new log or a new scan rebuilds it); `NONE` without a fresh snapshot.

**`QF.similarListings(id, fx, x, c)`** (P3 5.1) no longer removes your asks. Every token becomes `{ p = floor(tok / 4), band = tok % 4, id = mid, part, sfx, lvl = req or ilvl of mid (levels(), as Core.near uses), mine }`, where `mine` is true while `c.mine[mid].at[part .. ":" .. p]` still has a count (consumed one per listing, in token order). The memo is unchanged (`QF.fairChanged` wipes it on every post, sale, expiry, cancel and scan).

**Who leaves Yours out:** the pricing L (6.2), every "N cheaper" count (7.4), group 1's "cheapest" (7.4), and fair value (7.3). Yours rows are **shown** with a **Yours** badge (`ui.badge(parent, "yours", 18)`, tooltip "Your own listing at your last scan: shown, never counted in the suggestion or fair value").

### 7.3 Fair value leaves Yours out
`Core.ownLayer(hist, today, asks, price, listed, mine)`: when `mine` is a non-empty list, it is removed from `listed` **in place of** `asks` (each price once); otherwise today's removal of `asks`. The history-median skip still uses `asks`. `QF.fair` passes `id and c.mine[id] and c.mine[id].prices`. So your listing in the snapshot never adds to the own layer's count, whether or not its post is still open (Jade Legplates' expired 8 h post), and an open post made after the scan no longer removes a stranger's listing. `Core.similar` / `Core.usual` and Scan.lua's sale pairing are unchanged.

### 7.4 Grouping: `C.sellNearby(o)` (Core.lua, pure)
**In:** `o = { id, part, sfx, lvl, price, simX, range, own, sim, live, showAll }` where `own` is the entries of this base item (every suffix: the snapshot's, or Check this item now's, 7.6), `sim` the snapshot entries of the other items of the group within `range` levels, `live` the browse entries of other items or nil; each entry `{ p, n (1 for a listing; a browse row's totalQuantity), id, part, sfx, band (0-3, or a word for live), lvl, mine }`; `price` the shown price (6.2).

**Group 1, this item with your suffix**: `own` entries with `part == o.part` (for an item with no suffix: `part == "0"`).
- `n` = listings, `others` = not mine, `cheapest` = the lowest `p` not mine. Count text: `n == 0` "none listed"; `others == 0` "n listed · only yours"; else "n listed". Summary: `others > 0`: ("cheapest not yours " when `n > others`, else "cheapest ") .. exact cheapest; only yours: "no other seller to undercut"; none: "". The count is `gold` when only yours or none, else `body`.
- Lines: sort by `p`, then `part`, then `band`, then mine last; **merge** consecutive entries with equal `p`, `part`, `band` and `mine` into one line with `n` summed ("×2"). With more than 3 merged lines and not `showAll`: keep the cheapest 2 and add a **more** line `{ m, lo, hi }` ("+5 more, 4g 00s to 7g 99s · show all"; "+1 more, 4g 00s · show all"). The **marker** `{ k, km }` goes before the first kept line with `p >= price`, else after the kept lines (before "more"); `k` = listings with `p < price` (counting `n`; a live browse row counts 1), `km` = those mine. `n == 0`: one **none** line and no marker. So group 1 is never more than 4 lines.

**Group 2** (this item, other suffixes): **removed** by ledger 207 (7.8). `own` entries with another part are left out of everything.

**Group 3, similar items within the range** (as amended by 7.8: only entries with your suffix, so `n`, `lo`, `med`, `mine` and `cheaper` are over those; `sn` / `slo` are gone): one item per distinct `id` of `sim`: `lvl`, `dl = lvl - o.lvl` (signed), `d = |dl|` (unknown level: `d = math.huge`, shown last), `n` = listings, `lo` = cheapest, `med` = `Core.median` of its prices, `sn` / `slo` = how many carry your suffix (`e.part == o.part`, or `o.sfx` and `e.sfx == o.sfx`: P3 5.2) and the cheapest of them, `mine` = any listing mine, `cheaper` = not mine with `p < price` (every "cheaper" count is `C.sellRank(notMine, price) - 1`), `counted = d <= simX`. With `live`: `n`, `lo`, `sn`, `slo` and `mine` come from that item's browse rows (`n` summed), `med` stays from the snapshot (nil for an item the snapshot lacks), and items only in `live` are added. **Sorted by `d`, then `lo`, then `id`.** Totals: `items`, `listings` (sum of `n`), `cheaper` (sum).
- **Divider**: only when `range > simX` and there is at least one item: before the first item with `d > simX`, else after the last item. Text: "Above the line: req. 43-49, counted in fair value and the suggestion (every suffix). Below: shown only." (7.8) (`lvl - simX`-`lvl + simX`; "ilvl" when only item levels are known).

**Out:** `{ g1 = { n, others, cheapest, onlyYours, lines }, g3 = { items, listings, cheaper, div, title, none, lines }, total }` (no `g2`; 7.8). The "Nearby listings" count is `total` = g1.n + g3.listings.

### 7.5 The list's lines (`B.lines`, 12 pooled Buttons 718 wide)
Built once; every part of every kind exists on each line and is shown per kind. Lines lay out top to bottom from `S.lineOffset`, each at its height; a line whose bottom would pass 284 hides. The wheel moves the offset by one line (clamped so the last line can end at the bottom); `B.track` is P3's scroll track. The offset resets to 0 on a focus change and on a body switch. x positions are list-relative.

| Kind | Height | Parts | Click / tooltip |
|---|---|---|---|
| g1 header | 26 | fill `gold` 0.14, 4 px `gold` bar at x 0; title 14 px gold at x 12 "This item · of the Champion" ("This item" without a suffix); count 12 px 8 px after; summary 12 px `sec` right-aligned at 710, ends "..." | none (always open) / "Your exact item with your suffix: the listings a "of the Champion" buyer compares first." + " Only your own listing has this suffix: no other seller to undercut." when only yours |
| ~~g2 header~~ (removed, 7.8) | 26 | fill `head`, 1 px `line2` under; chevron at x 8 (open: ▼ art 10 x 8; folded: ">" 14 px gold); title 14 px gold at x 22 "Jade Legplates, other suffixes" (base name, 7.7); count; summary as g1 | toggles `opt.sellFold2` (saved) / "Jade Legplates with any other suffix: the same base item a buyer sees in the same browse. Click to fold or open. Sends nothing." |
| listing | 26 | name 14 px quality colour at x 22, at most 390 px ("Jade Legplates of the Champion ×2"; group 1 only since 7.8); Yours badge at x 412; time left 12 px `sec` at x 476: "under 30 min left", "30 min-2 h left", "2-12 h left", "12-48 h left" (band 0-3), "live" for a browse row; price `price` money 14 px right-aligned at 710 (`body` when mine). Group 1 lines fill `gold` 0.05; group 2 alternate the 0.035 stripe | tooltip "Jade Legplates of the Champion · 6g 99s 99c · 2 listings at this price · Long: 2 to 12 hours left at your last scan · your own listing, not counted" |
| marker | 26 | fill `gold` 0.10, 3 px `gold` bar at x 0; ">" 12 px gold at x 8; label 12 px gold at x 22: "Your price · 4 cheaper above", "Your price · cheapest here", "Your price · 1 cheaper above, yours", "... 3 cheaper above, 1 of them yours" ("Posted at · ..." when the focused item is posted); "not listed yet" ("posted") 12 px gold at x 476; the price 14 px gold right-aligned at 710 | "Where your price would sit, cheapest first, as a buyer sees them." |
| more | 26 | fill `gold` 0.05; text 12 px gold at x 22 | `S.showAll[guid] = true`, refresh / "Shows every listing of this item with your suffix. Sends nothing." |
| none | 26 | fill `gold` 0.05; 12 px gold at x 22: 'None listed with "of the Knight": yours would be the only one.' ("None of this item is listed: yours would be the only one." without a suffix) | - |
| note | 26 | 12 px at x 22, `sec` (or `warn` for the scan notes) | - |
| g3 header | 26 | **as amended in 7.8** (title "Similar items · of the Champion", columns at 400 / 466 / 590 / 710, no suffix column). Was: fill `head`, `line2` under; chevron at x 4; "Similar items" 14 px gold at x 18, then 12 px `body` "28 items · 192 cheaper" ("none listed"), ends "..." at x 278; column labels 12 px gold: "Req. 36-56" at x 278, "Listed" at x 350, "Cheapest" right-aligned at 482, "Median" right-aligned at 582, "of the Champion" right-aligned at 710 (blank for an item without a suffix) | toggles `opt.sellFold3` (saved, default open) / "Similar plate legs: same armor type, slot and quality, any suffix, req. 36-56. 256 listings over 28 items; 192 of them are cheaper than yours. Closest level first, then cheapest; one row per item. Click to fold or open. Sends nothing." |
| similar | 26 | **as amended in 7.8** (your suffix's listings only; no "2 · " column). Was: name 14 px quality colour at x 18 (7.7), then the Yours badge, together at most 260 px; "45 (-1)" ("46 (0)", "51 (+5)", "-" unknown) 12 px `body` at x 278; Listed 14 px `body` at x 350; Cheapest `table` money 14 px right-aligned at 482; Median `table` money 14 px `body` right-aligned at 582; "2 · " 12 px gold + `table` money 14 px gold right-aligned at 710 when `sn > 0`. Alternating stripe; **alpha 0.88 below the divider** | "Revenant Leggings · req. 47 · ilvl 52 · 7 listed at your last scan · cheapest 2g 49s 99c, median 5g 95s · 2 with "of the Champion", from 6g 99s 99c · counted in fair value" ("shown only" below the line; "N of them yours", 7.8) |
| divider | 24 | 1 px `dim` line at the top; 12 px `body` at x 18, ends "..." | the full text |
| history header | 26 | fill `head`; 14 px gold at x 8 | - |
| history row | 24 | a: 12 px `sec` at x 22 (96 wide); b: 12 px `body` at x 118, ends "..." at 418; l1 + m1 right-aligned at 560; l2 + m2 right-aligned at 710 (12 px label, 14 px money) | - |
| history note | 24 | 12 px `sec` at x 22 | - |

**Line order (Nearby):** g1 header, group 1 lines; g3 header, its items with the divider in place when open (or the note 'Nothing with "of the Champion" is listed within +-10 levels. Widen the levels or Check nearby now.' (7.8); for goods that are not armor or weapons: "Similar items are compared for armor and weapons only."). Without a fresh snapshot and no live set, the three groups are one note: "No scan in the last 3 days: press Scan, or Check nearby now for live prices." ("No scan yet: ..." without any snapshot). A stack in focus: one note "Nothing to compare: stacks are priced in Blizzard's Sell tab."

**The first view keeps at least 4 similar rows** (when there are that many): above the first similar row there are at most g1 header + 4 lines + g3 header = 6 x 26 = 156 px; with the divider among the first rows, 284 - 156 - 24 = 104 = 4 rows. On the real sample (15.1) every row with your suffix is in the first view: Jade Legplates 5, Commander's Gauntlets 4, Revenant Chestplate 5, Templar Crown 6, Commander's Leggings 1, Hyperion Pauldrons 4.

### 7.6 Check nearby now and Check this item now (each 1 request; P3 9.6, 9.7)
- **Check nearby now** = P3's `checkNow()` with `x = opt.sellRange` (`minLevel = max(1, req - x)`, `maxLevel = req + x`): plate (the item's class), its subclass, its slot (Robe with Chest, `Core.armorFilters`, still 1 request), its quality. Refused with nothing sent and the caption: closed "Open the Auction House", busy "Busy: press again". Disabled for goods that aren't armor or weapons ("Only for armor and weapons: use Check this item now"), for an unknown required level ("Its required level isn't known yet") and, with its reason in the tooltip, for a posted item in view ("Already posted"; a posting placeholder: "Posting: waiting for the server"), whose click `checkNow()` already ignored (ledger 213). `QF.browseTaken()` first, as today. The answer handler is P3's, except that a row with `containsOwnerItem` whose `minPrice` is one of your asks of that item is **kept** with `mine = true` (not skipped), and each entry carries `n` = the others' count: `totalQuantity`, less your posted copies it can hold for a row with `containsOwnerItem` whose `minPrice` is not your ask (your open posts of that item with the row's suffix, none for an item without one, asking more than `minPrice`; at least 1 off, since one of them is yours, and never under 1, since its cheapest is another seller's); a row whose `minPrice` is your ask keeps its `totalQuantity` (`mine`, left out of the price); a foreign browse → caption "Replaced: press again"; failure → "Failed: press again". `S.live[guid] = { x, at, full, list }`.
  - **Shown** while fresh (15 min) and `x == opt.sellRange`: group 1 shows one live line per item + suffix of this item with your suffix (time left "live"); group 3 takes the live `n`, `lo`, `mine` of your suffix's rows (7.4, 7.8); the caption turns green.
  - **Pricing** (P3 5.3): while fresh and `x >= opt.sim`, L is the live list's entries with a known level within `opt.sim` of the item's and not mine.
- **Check this item now** = P3's `checkItem()` unchanged (`SendSearchQuery(C_AuctionHouse.MakeItemKey(id), SORT, true)`). `ITEM_SEARCH_RESULTS_UPDATED` / `_ADDED` for the generic key now store every result in `S.liveItem[id].list` as `{ p, n = 1, id, part, sfx, band = the words of select(2, C_AuctionHouse.GetTimeLeftBandInfo(r.timeLeft)) (<= 1800 "under 30 min left", <= 7200 "30 min-2 h left", <= 43200 "2-12 h left", else "12-48 h left"), mine = r.containsOwnerItem or r.containsAccountItem }`; `S.lows` is unchanged (owner and account rows still left out there). While fresh, group 1 is built from this list (every live listing with your suffix, its time left; 7.8) and, for pricing, it replaces the base item's entries of L, mine left out (P3 5.3).

### 7.7 Names, with no item-info request
`nameOf(id)` for group 3, in order: (1) the ledger: a map `id -> base name` built once per ledger table from `led.links` (each name's key's itemID; the name with its suffix name `QF.sfxOfKey(key)` removed from the end, or the whole name for a key without a suffix; a suffixed name whose suffix name is unknown is skipped); (2) `C_Item.GetItemInfo(id)` **only if `C_Item.IsItemDataCachedByID(id)`**; (3) the name a Check nearby now row gave (`S.browsed[id].name`: `C_AuctionHouse.GetItemKeyInfo(itemKey).itemName`, read by the answer handler anyway, with the suffix name of its `itemSuffix` (`db.sfxId`) taken off the end; ledger 213); (4) the plain label "Plate legs, req 54, item 250591" (`C_Item.GetItemSubClassInfo(class, sub)` + " " + the slot name in lower case + ", req " + req + ", item " + id). (The focused item's own base name, `baseOf`, went with group 2.) So a focus change never calls `GetItemInfo` or `RequestLoadItemDataByID` for an uncached similar item (`GET_ITEM_INFO_RECEIVED` refreshes, as today). A browse-only item (no stored required or item level) keeps the key's item level, `S.browsed[id].ilvl = itemKey.itemLevel`: its row's Level reads "ilvl 52" and its tooltip "· ilvl 52". It is shown only: the entry's `lvl` stays nil, so the row sorts last, below the divider, and never enters L (decision 1 A).

### 7.8 Your suffix only (ledger 207, 2026-11-29)
The user: "for the sell tab I only care about seeing items of the same suffix of the item being sold". **Your suffix** is the focused item's: a listing has it when `e.part == o.part`, or `o.sfx` and `e.sfx == o.sfx` (P3 5.2: by link part, or by name for a browse row's "~N" part). An item **without a suffix** (`part == "0"`) matches listings without one. This section wins over 7.1-7.7 where they differ.

**What the list shows**
- **Group 1** (this item, your suffix): unchanged: gold, always open, "n listed · only yours" / "none listed" said plainly, the marker, the cap with "show all".
- **Group 2** (this item, other suffixes): **removed**: no header, no lines, no fold, no `opt.sellFold2` (an old saved file keeps the key; nothing reads it). Check this item now's other-suffix results are not shown.
- **Group 3** (similar items: same class, subclass, slot and quality within `opt.sellRange`, +-10 by default): **one row only for an item with at least one listing of your suffix**, and every number on the row is over those listings alone: Listed = their count, Cheapest = the cheapest of them, Median = `Core.median` of their prices (one listing: its price), `mine` = one of them is Yours, `cheaper` = those not Yours under your price. Their prices are in the row's tooltip (up to 6, then "and N more"). An item with only other suffixes has no row. Sorted, divided and dimmed as 7.4.
- **Live** (Check nearby now): an item the browse returned is the browse's: its rows with your suffix (`n` summed, `lo`, `mine`; `med` from the snapshot's listings with your suffix), or **no row** when the browse has it only with other suffixes; an item the browse did not return keeps the snapshot's row; an item only in the browse with your suffix is added (`med` nil). **A grouped row** (ledger 213): a browse row with `itemSuffix = 0` while the focused item has a suffix groups several variants (FIX1_SPEC), so it says nothing of your suffix: `nearbyOf` leaves it out of the live set, so it never counts as another suffix and never hides an item's snapshot row; group 1 stays the snapshot's when the browse has the focused item only as such rows. For an item without a suffix a row with `itemSuffix = 0` is its own kind, as before. Pricing (L) is unchanged: such a row's price is still a similar listing.
- **Counts**: the "Your price" marker counts group 1 (your suffix) only; the group 3 header's "N cheaper" and every row's `cheaper` count your suffix's listings only; "Nearby listings N" = group 1 + group 3's listings with your suffix.

**Lines (7.5 as amended)**
| Kind | Change |
|---|---|
| g3 header | Title 14 px gold at x 18: "Similar items · of the Champion" ("Similar items · no suffix" without one); count 12 px `body` 8 px after ("5 items · 4 cheaper", "none listed"), ends "..." 4 px before x 400; column labels 12 px gold: "Req. 36-56" at x 400, "Listed" at x 466, "Cheapest" right-aligned at 590, "Median" right-aligned at 710; no suffix column. Tooltip: 'Similar plate legs with "of the Champion": same armor type, slot and quality, req. 36-56. 9 listings over 5 items; 4 of them are cheaper than yours. Only listings with "of the Champion" are shown and counted here; fair value and the suggestion still count every suffix. Closest level first, then cheapest; one row per item. Click to fold or open. Sends nothing.' |
| similar | Name 14 px quality colour at x 18 with the Yours badge, together at most 372 px (was 260: the freed suffix column and group 2's room); "47 (+1)" 12 px `body` at x 400; Listed 14 px `body` at x 466; Cheapest `table` money 14 px right-aligned at 590; Median `table` money 14 px `body` right-aligned at 710. Tooltip: 'Revenant Leggings · req. 47 · ilvl 52 · 2 listings with "of the Champion" at your last scan: 6g 99s 99c, 6g 99s 99c · median 6g 99s · counted in fair value' (live: "... 2 listings with "of the Champion" now, cheapest 6g 99s 99c ..."; "· 1 of them yours", "· 2 of them yours": the row's `nm`, how many of its listings are Yours, a browse row counting 1; "shown only" below the line) |
| divider | "Above the line: req. 43-49, counted in fair value and the suggestion (every suffix). Below: shown only." ("(every suffix)" because the rows above show your suffix only while the price counts them all; "Below:" keeps the line within 692 px) |
| note (group 3 empty) | 'Nothing with "of Holy Wrath" is listed within +-2 levels. Widen the levels or Check nearby now.' ("No similar item without a suffix is listed within +-2 levels. ..." without a suffix; "Nothing with your suffix ..." when its name is unknown). With group 1's 'None listed with "of the Knight": yours would be the only one.', the view says plainly when nothing with your suffix is listed nearby. |

**`C.sellNearby` (7.4 as amended)**: no `g2`; group 3 filters `sim` and `live` by your suffix before grouping, keeps per row `ps` (its sorted prices), and sets `g3.none` (the note's first sentence) when it has no row. `total = g1.n + g3.listings`.

**The price model is unchanged (decision 1 A).** L, fair value, Suggested, Quick, Your usual, the reason sentences and You make are exactly as before: they count every suffix of the similar items within `opt.sim` (+-3), and only the rival rule (1s under another listing with your suffix, P3 5.2) looks at your suffix, and that rival is always in the list (at Levels 3 or wider). No strong reason to change it was found, and one against: within +-3 the sample has only 1 to 4 listings with your suffix per item (Commander's Leggings 1, Revenant Chestplate 2: under the 3 the top-quarter cap needs), against 22 to 42 counted today, so a your-suffix-only price would rest on a handful of listings or fall back to "too few to compare". So a sentence may say "of 41 similar listings" while the list shows fewer; the divider's "(every suffix)", the g3 tooltip and the checklist's notes say why.

**On the real sample** (15.1; group 3 rows as "id level-distance n cheapest median", "|" the divider):
| Item | Group 1 | Group 3 | Nearby listings |
|---|---|---|---|
| Jade Legplates | "1 listed · only yours" | 5 items · 4 cheaper: 10133 +1 2 69999 69999, 10208 -1 2 69999 69999, \|, 9970 -6 3 7275 60606, 14900 -6 1 26199, 14945 -6 1 31999 | 10 |
| Commander's Gauntlets | "4 listed" | 4 items · 4 cheaper: 10386 +2 1 30000, \|, 10165 -5 1 32500, 14926 -7 1 44999, 14959 -8 2 30199 30199 | 9 |
| Revenant Chestplate | "2 listed" | 5 items · 3 cheaper: 10203 -2 1 63700, \|, 10164 +4 1 120000, 10086 -5 1 27599, 14939 -8 1 50000, 9966 -9 1 44399 | 7 |
| Templar Crown | "1 listed · only yours" | 6 items · 1 cheaper: 14925 +1 1 75899, 10279 +2 2 90000 93650, \|, 14935 +4 1 89999 (Yours), 10379 +5 3 104499 (Yours), 10207 -7 1 89900, 14907 -8 1 45995 | 10 |
| Commander's Leggings | "1 listed · only yours" | 1 item · 1 cheaper: 10280 -3 1 139999, \| ; at Levels +-2: none, 'Nothing with "of Holy Wrath" is listed within +-2 levels.' | 2 |
| Hyperion Pauldrons | "none listed" | 4 items · 4 cheaper: 10383 -2 3 99999 99999, \|, 14971 -6 2 83499 87999, 14963 -10 1 42500, 10245 -10 1 47199 | 7 |

Templar's third post up at the scan (14919 "of Holy Wrath") is another suffix, so it is not shown. Prices, cards, reasons and You make are those of 8.2 and 15.2, unchanged.

---

## 8. The price strip (ledger 202; inset (12, 482) 736 x 124; inset coordinates)

| Element | Place | Detail |
|---|---|---|
| `P.cards[1..4]` | (10 + 118(k - 1), 8), 110 x 40 each | Plain Buttons (not restricted): label 12 px at (8, -5), price `exact` money 14 px at (8, -21) (as the boards and Post show it; `table` money only when that is over the 94 px inside the card), or a 12 px note there. Chosen: `ui.setKind`-style secondary look (red art, gold text); others quiet; no value: disabled, `dim`. Labels: "Suggested", "Quick", "Fair · Solid" (`f.ev`; "Fair" without one), "Your usual". |
| `P.listAt` | LEFT (10, -71) | "List at" 12 px gold |
| `P.boxes` | after the label: g 52, s 38, c 38 wide, 34 tall, 10 px coin after each, 4 px gaps | `InputBoxTemplate`, numeric, right-justified, `FONTS[20]` (`GameFontHighlightHuge`); g max 4 digits, s and c 2; c and its coin only with `C_AuctionHouse.SupportsCopperValues()`; disabled while the focused item is posted or a stack |
| `P.makeLbl`, `P.make` | (264, -55) | "You make" 12 px gold, then `floor(price x (1 - cut)) - basis` signed money 14 px (`plus` / `minus`); "-" in `sec` without a basis. Tooltip "After the 5% cut, over your cost of 2g 59s 48c. The deposit comes back if it sells." |
| `P.dep` | (264, -75), 210 wide | "Deposit 19s 48c, back if it sells" 12 px `sec` (`depositOf(row, opt.sellDur)`, `table` money); tooltip "Deposit for 8 h, about 19s 48c. Break-even 2g 73s 14c." (" · vendor pays 97s 44c" without a basis) |
| `P.why` | (10, -92), 464 x 31 | the reason (8.2), 12 px, word wrap, `SetMaxLines(2)`, `body` or `warn` |
| `P.durLbl`, `P.dur` | "Post for" 12 px gold at LEFT (486, -23); `ui.seg({ "2 h", "8 h", "24 h" }, 30, ..., 52)` TOPRIGHT (726, -8) | writes `opt.sellDur` (saved; the Options control writes the same key); tooltip "QuickFlips' own default for every post, saved. Blizzard's duration setting is never changed. Sends nothing." |
| `P.post` | (486, -44), 240 x 44 | the one Post button (9.1), primary look (16 px) |
| `P.status`, `P.statusCheck` | (486, -92), 240 x 31 | the status line (9.6), 12 px, 2 lines; the ✓ art 10 x 10 before "Posted ..." |

### 8.1 Cards, boxes and Enter
- Points from `C.sellChoices(r)` (P3 6.1): Suggested (always), Quick and Fair (with a fair value), Your usual (a last sale or a fair value). A card with none is disabled with its note: "No fair value". When Your usual's point equals Suggested's, its card shows "= Suggested" in place of the price (still clickable; the tooltip gives the price).
- Click a card: `S.choice[guid] = name`, `S.custom[guid] = nil`, paint. Sends nothing. Default Suggested for every item; session memory per GUID.
- Card tooltips: Suggested "Your usual price, kept under 3 in 4 similar listings, never below fair value, and 1s under another seller with your suffix." · Quick "1s under the cheapest similar listing at 80% of fair value or more, never above fair." · Fair "Fair value 5g 34s: 9 similar items (req. 43-49), 6 listings at your last scan, 1 sale." (`QF.fairSources(f, true)`; "No fair value yet.") · Your usual "Your last sale of this item and suffix, else 1.25x fair value (a default until 10 of your sales record fair value)." Each ends " Sends nothing."
- Boxes: show the shown price (`setBoxes`, never under the cursor). Typing (`OnTextChanged` with `user`) sets `S.custom[guid]` and paints (so Post is re-armed only through 9.2's rule). **Enter** clears focus only: it never posts and never changes item. Tab / Shift-Tab and Escape as P3 9.2. Tooltip "Type your own price. Enter keeps it and never posts. Break-even is 2g 73s 14c. Sends nothing."

### 8.2 The reason (one sentence, two lines at most)
`{p}` exact money, `{u}` `{fair}` `{cap}` `{x}` table money, `{sfx}` the suffix name in quotes, `{range}` "req. 43-49" (`opt.sim`). First match wins; amber rows are `warn`.

| Case | Sentence |
|---|---|
| posted | "Posted for 8 h at {p}. Its tile keeps its place with a check, so nothing moves under the mouse." |
| typed below the floor (amber) | "Below break-even ({floor}): you would lose money. Click a choice above to go back to a suggestion." ("Below the vendor price ...: a vendor pays more." without a basis) |
| typed | "Your own price, 125% of fair value {fair}. Click a choice above to go back to a suggestion." (without the % part when there is no fair value) |
| no fair value, step 1 (amber) | "No fair value yet ({why} at {range}), so it is kept under 3 in 4 of the {#L} similar listings in {range}." (`{why}` = P3's `whyWords(f)`) |
| step 2 (amber) | "No fair value yet ({why}): 1s under its cheapest listing at your last scan, {cheapest}." |
| step 3 (amber) | "No fair value and nothing similar listed: it starts at break-even, {p}. Set the price yourself." ("at the vendor price + 1c, {p}") |
| held at the floor (amber) | "Fair value {fair} is under what you paid ({basis}), so it is held at break-even, {p}." |
| Quick | "Quick: 1s under the cheapest similar listing at 80% of fair value or more. Sells fastest, makes least." / "Quick: no similar listing is at 80% of fair value or more, so Quick is fair value, {fair}." |
| Fair | "Fair value {fair}, Solid evidence: {QF.fairSources(f, true)}." |
| Your usual | "Your usual: your last sale of this item and suffix, {p}." / "Your usual: 1.25x fair value {fair} (a default until 10 of your sales record fair value), {p}." |
| Suggested, rival on this item | 'Another {sfx} is listed at {rival}, so it goes 1s under it; your usual {u} would sit above it.' |
| Suggested, rival on another item | '{name} {sfx} is listed at {rival}, so it goes 1s under it; your usual {u} would sit above it.' (`{name}` = `nameOf` of the rival entry: the first `same` entry of L at `r.rival`) |
| Suggested, too few | "Only {counted} similar listings counted, too few to compare: your usual {u}." + tail ("No similar listing counted, ..." at 0) |
| Suggested, held at fair (`r.fairFloor`) | "Held at fair value: your usual {u} is over the top quarter ({cap}) of {counted} similar listings." + tail |
| Suggested, capped | "Kept 1s under the top quarter ({cap}) of {counted} similar listings, down from your usual {u}." + tail |
| Suggested, stands | "Your usual {u} stands: it is under the top quarter ({cap}) of {counted} similar listings." + tail |

Tail (items with a suffix, no rival), from group 1: only yours ' Only yours is listed with {sfx}.'; none ' No other {sfx} is listed.'; the cheapest other at or above the price ' The other {sfx} is above you, at {x}.'; a cheaper one (under 80% of fair, so not matched) ' The cheaper {sfx} at {x} is under 80% of fair, so it is not matched.' Items without a suffix: no tail. **When `lines12(s .. tail, 464) > 2` the tail is dropped; a rival sentence over 2 lines drops "; your usual ... above it".** The words "last scan" read "just now" while a live set is in use.

On the real sample (option A, 15.1), Suggested reads:
- Jade Legplates: 'Your usual 6g 67s stands: it is under the top quarter (6g 99s) of 41 similar listings. Only yours is listed with "of the Champion".'
- Commander's Gauntlets: 'Another "of the Champion" is listed at 4g 00s, so it goes 1s under it; your usual 5g 97s would sit above it.'
- Revenant Chestplate: 'Overlord's Chestplate "of the Defender" is listed at 6g 37s, so it goes 1s under it; your usual 7g 93s would sit above it.'
- Templar Crown: 'Lofty Helm "of the Knight" is listed at 7g 58s, so it goes 1s under it; your usual 8g 17s would sit above it.'
- Commander's Leggings of Holy Wrath: 'Held at fair value: your usual 36g 82s is over the top quarter (17g 48s) of 22 similar listings. Only yours is listed with "of Holy Wrath".'
- Hyperion Pauldrons (amber): "No fair value yet (prices vary a lot at req. 55-61), so it is kept under 3 in 4 of the 23 similar listings in req. 55-61."

---

## 9. Posting (ledger 203)

### 9.1 The Post button (one, P13)
Built once in the price strip:
```lua
local pb = CreateFrame("Button", nil, P.frame, "UIPanelButtonTemplate")
pb:RegisterForClicks("LeftButtonUp")
pb:SetMotionScriptsWhileDisabled(true)
pb:SetScript("OnClick", postOnClick)
pb:SetScript("PostClick", postPostClick)
```
`postOnClick` is the unchanged file-scope line (section 1). `ui.setKind(pb, "primary")`, 240 x 44.

### 9.2 `arm()`: the only writer of `pb.post` (besides `disableAllPost`)
Every paint calls `arm()` for the focused row (the refresh, `BAG_UPDATE_DELAYED`, the 1 s ticker, `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`, `CURSOR_CHANGED`, the page's show, a typed price, a card, the re-arm timer). `pb.post` is the prepared table `{ loc, guid, dur = opt.sellDur, qty = 1, buyout, dep, link, key, name, bag, slot, icon, quality, m, chosen }` only when **every** P3 11.2 condition holds **and** `GetTime() >= S.armAt`; else nil and the button disabled. The label says why (the first that applies; tooltip = the full reason):

| Condition | Label | Tooltip |
|---|---|---|
| AH closed | "Open the Auction House" | "Open the Auction House" |
| focused row is a stack | "Stack: use Blizzard's tab" | "QuickFlips posts one item per click. Stacks need Blizzard's own quantity box." |
| posted | the ✓ art (a 10 x 10 texture on the button, left of the text) + "Posted 8 h" | "Already posted." |
| this item's post is unresolved | "Posting..." | "Waiting for the server to confirm this post." |
| another post unresolved or awaiting Confirm | "Waiting for the last post" | "Waiting for the last post to be confirmed." |
| in Blizzard's own Sell slot | "In Blizzard's Sell tab" | P3's `BLIZZ` |
| `GetTime() < S.armAt` | "Ready in 1 s" | "Post waits 1 s after a post and after the item in view changes, so a double-click can never post this one." |
| throttle not ready | "Busy: a moment" | "Busy: the Auction House needs a moment" |
| no price | "Enter a price" | "Enter a price" |
| gold short of the deposit | "Not enough gold" | "Not enough gold for the 19s 48c deposit" |
| the slot no longer holds the GUID | "It moved in your bags" | "It moved in your bags: wait a moment" |
| `IsSellItemValid` / commodity status | "Blizzard won't take it" | "Blizzard won't take this item" |
| armed | "Post · 6g 67s" (`exact`) | "Posts this one item for 8 h at 6g 67s. AH action: 1 auction." |

Every AH item call on the stored location stays behind `inSlot(row)` (ledger 191). The label fits 224 px at 16 px (the longest, "Waiting for the last post", about 220 px).

### 9.3 `holdPost()`: the 1 s disarm
```lua
local function holdPost() S.armAt = GetTime() + 1; C_Timer.After(1, function() if paint then paint() end end) end
```
`S.armAt` starts at 0 and is written **only here**; `holdPost()` is called from exactly three places (four since 21.3: `arm`, after an automatic search's answer that moves the price), and every call schedules its own repaint (which only reads and repaints; `paint` returns at once when the page is hidden):
1. **`postPostClick`**: P3 11.3 with one line, right after `disableAllPost()` (so the "It moved in your bags" and "The post failed" returns are held too): `disableAllPost(); holdPost()`. It also sets `S.status = nil`.
2. **`QF.claimPost`**, as its **first statement**, on every CREATED (ours or not), before anything that can refresh.
3. **`setFocus(guid)`**, on every focus change (9.4).

### 9.4 `setFocus(guid)`: the only writer of `S.focus`
`if guid == S.focus then return end; holdPost(); S.focus = guid; S.body = "nearby"; S.lineOffset = 0; the page follows (5.3)`. Callers: a tile, `Q.prev` / `Q.next`, `QF.showSell`, the advance (9.5), and `refresh()` when `S.focus` is no longer in `rows` (the focused item left the bags with no post of ours: the first `item` row, not posted or posting, at or after its last index `S.focusAt`, else before it, else the first row), including the first focus when the page first shows. Ledger 203 asks for the disarm after **manual** focus changes too, so a tile click followed by Post within 1 s shows "Ready in 1 s".

### 9.5 Advance after CREATED (`QF.claimPost`)
In this order:
1. `holdPost()` (9.3);
2. P3 11.4 steps 1-7 unchanged (which post the CREATED is; `S.posted[guid]` so the tile shows ✓ in place; the entry returned to Data.lua). Not ours: return nil (Blizzard's own Sell tab posts are logged unfilled, as today);
3. if `S.focus == claimed.guid`: `setFocus` of the first row **after** it in `rows` whose kind is `item` and that is not posted or posting; none: the nearest such row **before** it; none at all: focus stays ("Posted 8 h"). If the user had moved focus, it stays where they went;
4. `S.status = "Posted Jade Legplates of the Champion for 8 h at 6g 67s."` (`plus`, with the ✓ art);
5. one refresh (`live()`), then return the entry. (Data.lua's `QF.logEvent` then fires `onLog`, another refresh: `S.armAt` already holds.)

A released post (error, 5 s timeout) never advances; a late CREATED of it is claimed by the same rule and advances only if its item is still in focus. A released post whose item has left stays a "Posting" tile until a late CREATED (P3 4.4).

### 9.6 Status line (under Post; 12 px, 2 lines in 240 px)
| State | Text (colour) |
|---|---|
| idle | "1 auction for 8 h. Once it is confirmed, the next item comes up." (`sec`) |
| this item posting | "Waiting for the server to confirm. Nothing else posts meanwhile." (`body`) |
| after a claim (until the next Post click) | ✓ "Posted Jade Legplates of the Champion for 8 h at 6g 67s." (`plus`) |
| released by an error | "The post failed: see Blizzard's message." (`warn`) |
| released by the 5 s timeout | "No answer from the server: check Your auctions." (`warn`) |
| moved before the click | "It moved in your bags: click Post again." (`warn`) |
| the 60 s confirm timeout | "Not confirmed: post it again to list it." (`warn`) |
| in Blizzard's Sell slot | "In Blizzard's own Sell slot: post it there, or take it out first." (`warn`) |
| focused item posted | "Posted. Pick another item above, or Next." (`plus`) |
| stack | "Stacks are posted in Blizzard's Sell tab." (`sec`) |
| AH closed | "Open the Auction House to post." (`sec`) |
The P3 notice messages for posts (`release`, the confirm timeout, "It moved") go to `S.status` instead of `notice()`.

### 9.7 Double-click, step by step (the tests of 15.3)
- Click 1 at t 0 posts item k: PostClick disables Post and holds until 1.0.
- Click 2 at t <= 1.0 hits a disabled button with `post == nil`: nothing.
- CREATED at 0.1-0.3 s: hold until 1.1-1.3 first, then item k+1 comes up "Ready in 1 s"; every click before then does nothing; the CREATED's own repaint enables Post at 1.1-1.3 with no other event.
- A late CREATED at 1.5 s: hold until 2.5 before focus moves; a refresh in between leaves `pb.post` nil.
- The tiles and arrows are about 400 px from Post and send nothing.

### 9.8 POST_WARNING and Confirm
P3 11.6 unchanged, with the bar over the queue row (4.1): "Blizzard asks you to confirm: Jade Legplates of the Champion at 6g 67s [Confirm post]", about 420 px above Post. Confirm's OnClick is byte-identical; its PostClick as today, and it stamps `S.confirmAt = GetTime()`: for 1 s after it, < and > do nothing (Confirm sits over >, so the second click of a double-click would move the focus and its CREATED would not advance). The post stays the unresolved one until its CREATED, which advances (9.5). There is still no Post all and no key that posts.

---

## 10. History, behind its own switch (ledger 204, 210; P3 9.5's sources)
`S.body == "history"` fills the same 12 lines (7.5 kinds), from saved data only. **Your suffix only** (ledger 210, as 7.8 for the list): sections 2-4 show the focused item's suffix (`partOf(row.key)`; "no suffix" for a key without one). Section 1 keeps every suffix because `db.h` holds one history per base item (Scan.lua commits it per itemID): there is no per-suffix listing history to show, and its header says so. Other suffixes' sales still feed the price model's pooled layers unchanged (decision 1 A: `QF.market`, `Core.sellMarkup` and `Core.lastSale` are not touched).
1. "Listing prices at your scans · this item, every suffix (listings, not sales)": one row per day of `Core.decode(db.h[house][tostring(id)])` within 7 days, newest first: a `date("%b %d", d * 86400)` ("Nov 27"), b "17 listed", l1 "lowest" + `min`, l2 "median" + `med`.
2. "Your sales of this item · of the Champion" ("· no suffix"; "· your suffix" when the name is unknown): flips whose key is the row's key (item and suffix, as `Core.lastSale`), newest first: a the sell date, b the flip's name, l1 "sold" + `ask`, m2 the signed profit (`plus` / `minus`); none: "No sales of this suffix yet." ("No sales yet." without a suffix).
3. "This one in your log": the log entries of `row.name` (its name carries its suffix), oldest first: buy "Bought" + amt; post "Posted (fair value then 4g 28s)" + amt; sold "Sold" + amt; cancel "Cancelled: it came back by mail"; expired "The post expired and the item came back to your bags" (notes for the last two).
4. "Sales seen in your scans (14 days) · of the Champion": `Core.salesList(db.sales[house][hk], today)` entries whose group is the row's suffix part, newest first: a date, b "sold", m1 the price; none: "No sales of this suffix yet." ("No sales yet.").
Amounts are `exact` money as on the boards (the profit `signed`; the fair value inside "Posted (...)" `table`, as in sentences). Every focus change returns to Nearby listings. Sends nothing.

---

## 11. Your auctions (unchanged, moved up 34 px)
The view of P3 12 with the view switch now in the header strip: its controls row at y 72-104 (`A.refresh` TOPLEFT (12, -74); Check next, "Checked k of N" and the status text as today on that row, the status right-aligned at x 748, y -88), the table at (12, 108) with **11 rows** (`rows = 11`, header 26 + 11 x 38 + 3 = 447, to y 555; `A.list.track.room = 11 * 38`), the strip unchanged at y 556-606. Each of the 11 rows builds its Cancel once (today's block). Everything else (statuses, relist words, Refresh, Check next, Cancel's label, its 1 s disarm) is unchanged. The empty-bags state links here (12.4).

---

## 12. States (ledger 204)

| State | What shows |
|---|---|
| **Focus** (the default board) | Jade Legplates focused, Suggested, Levels +-10, your suffix only (7.8); Post "Ready in 1 s" for 1 s after the page shows, then "Post · 6g 67s". |
| **After Post** (board A) | Jade's tile "✓ 8 h" in place, Commander's Gauntlets focused, Post "Ready in 1 s", status "Posted Jade Legplates of the Champion for 8 h at 6g 67s." |
| **No fair value** (board B) | Hyperion Pauldrons: Quick, Fair, Your usual disabled "No fair value"; Suggested 9g 98s 99c from fallback step 1; the amber reason (8.2); group 1 "none listed" with its line. |
| **In Blizzard's Sell slot** (board C) | Templar Crown: its tile's ⚠, Post "In Blizzard's Sell tab", the amber status; everything else shows (ledger 189, re-checked on every paint and `CURSOR_CHANGED`). |
| **Empty bags** (board D) | 12.4. |
| **Stack** | A greyed "Stack" tile at the end; focused: the meta "Stackable: sell it in Blizzard's Sell tab", the body note, the cards and boxes disabled, Post "Stack: use Blizzard's tab". Next and Previous skip stacks. |
| **Posting** | Tile "Posting", Post "Posting...", status "Waiting for the server to confirm...". The strip can still be browsed (sends nothing). |
| **AH closed** | Everything from the saved scan; Post, Check nearby now and Check this item now disabled "Open the Auction House". |
| **No scan** | Over 3 days: the groups' one note and the caption "No scan in 3 days"; none at all: "No scan yet: ..."; prices from P3's fallbacks (L empty). |
| **Search outcome** | The caption in amber for 8 s (7.1). |
| **Confirm** | The notice bar over the queue row with Confirm post. |

### 12.4 Empty bags
The queue row's `Q.empty`; Order and the arrows hidden; `H`, `B`, `P` hidden; `E` shows "Nothing to sell in your bags" (16 px gold, centred, y -200 in `E`), "Bound items are hidden, and stacks go in Blizzard's own Sell tab. Your 4 auctions are listed in Your auctions." (12 px `body`, 460 wide, centred; "Your auctions are listed in Your auctions." before any read), and a quiet button "Your auctions (4) >" ("Your auctions >") that sets `S.view = "auctions"`. Sends nothing.

---

## 13. Every click and what it sends

| Control | Sends |
|---|---|
| Queue tile, < / > (both do nothing for 1 s after Confirm post, 9.8), page tile, queue wheel, Order | nothing |
| Nearby listings / History, the group 3 fold header, "+N more · show all", list wheel | nothing |
| Levels - / + | nothing |
| **Check nearby now** | 1 `SendBrowseQuery` (class, subclass, slot, quality, req +- Levels) |
| **Check this item now** | 1 `SendSearchQuery` (generic ItemKey, every suffix) |
| Cards, price boxes (typing, Enter, Tab, Escape) | nothing |
| Post for 2 h / 8 h / 24 h | nothing |
| **Post** | 1 `PostItem`, quantity 1, or N for "Post all N" (P13; one unresolved; 1 s hold; 21.4) |
| **Confirm post** | 1 `ConfirmPostItem` (P13) |
| In your bags / Your auctions, "Your auctions (4) >" | nothing |
| Opening the tab, any focus change | nothing, except the one automatic search of 21.1 when an item comes into view |
| Post's "1 / all" toggle | nothing |
| Scan (header) | 1 `ReplicateItems` (900 s cooldown) |
| Your auctions: Refresh / Check next / Cancel | as P3 13 |

Events only read, set state and repaint: CREATED (claim, hold, advance), the errors, POST_WARNING, `BAG_UPDATE_DELAYED`, `CURSOR_CHANGED`, browse and search results, `THROTTLED_SYSTEM_READY`, `OWNED_AUCTIONS_UPDATED`, `AUCTION_CANCELED`, `GET_ITEM_INFO_RECEIVED`. Timers (the re-arm repaint, 5 s post, 60 s confirm, 10 s cancel, 1 s Cancel disarm, 8 s notice and caption) only change state and text.

---

## 14. Saved data and session memory
- **Saved** (`opt`, added to `defaults()`, `fill` adds them to old files): `sellRange = 10` (0-20), `sellFold3 = false`; `sellDur` unchanged (`sellFold2` went with group 2, 7.8). `sellDetails` leaves `defaults()`.
- **Session** (`S`): `focus`, `focusAt`, `armAt`, `choice`, `custom`, `showAll`, `body`, `lineOffset`, `page`, `status`, `cap`, `sort`, `order`, `posted`, `pend`, `late`, `released`, `warn`, `confirmAt`, `live`, `liveItem`, `check`, `cancel`, `cancelled`, `trace`, `lows`, `owned`, `browsed` (itemID -> the name and, for a browse-only item, the key's item level from Check nearby now's rows, 7.7). Removed: `sel`, `mode`, `rowMode`, `dur`, `x`, `same`.
- No table grows; the log entries are as before.

---

## 15. Tests and acceptance (ledger 205)

### 15.1 The real-sample fixture: `tests/fixtures/sell_nearby.lua`
Plain data (no builders beyond what sell_sample.lua has), converted once from the user's own scan and trade log, holding **no player names** (the source has none: listings carry item, suffix, price and time-left band only). Header comment: "The user's scan of 2026-11-27 23:49 UTC (house F) and log, six bag items and every listing within 10 required levels of each. No player names." Contents:
- `scanAt = 1795823349`, `now = 1795839240` (2026-11-28 04:14 UTC), cut 0.05, markup 1.25 (default).
- **Six bag items** (plate, quality 2; bag 0 slots 1-6 in this order): Jade Legplates of the Champion (14920, `b12753`, legs, req 46, ilvl 51, vendor 9744, paid 24000, deposit 1948, posted 69999 at 11-27 19:46 for 8 h, expired logged 11-28 04:00, fair 53400 Solid); Commander's Gauntlets of the Champion (10380, `b12753`, hands, 55/60, 8468, 16900, 1693, posted 39899 at 22:53, fair 47800 Solid); Revenant Chestplate of the Defender (10128, `b12754`, chest, 49/54, 11907, 33582, 2381, posted 69999 at 22:53, fair 63500 Solid); Templar Crown of the Knight (10168, `b12755`, head, 51/56, 10032, 19900, 2006, posted 69999 at 22:54, fair 65400 Solid); Commander's Leggings of Holy Wrath (10382, `b12759`, legs, 57/62, 18808, 48000, 3761, posted 259999 at 22:52, fair 294600 Some); Hyperion Pauldrons of the Knight (10390, `b12755`, shoulder, 58/63, 14175, 60000, 2835, posted 129999 at 19:16 for 2 h, expired logged 21:20, no fair value: "prices vary a lot"). The four 22:5x posts are 8 h and get an "expired" logged at 04:10 (the boards show them as back in the bags; their 8 h had not run out at 23:49, so each one's listing is Yours).
- **Listings**: for each of the six and every similar item of its group within +-10 (110 items), every snapshot listing `{ part, price, band }`, each item once, plus its facts (`4:4:inv:2:req:ilvl::vendor`) and base name (the real names; the 7 new Forever items without a known name have none, so the plain label shows). Suffix names map to link-key parts (the four known ones above; the others get fixed made-up parts, as sell_sample.lua's `SFX`).
- **Other posts of yours** behind the listings the source flags as yours on other items (Commander's Gauntlets' group: 14967 "of the Defender" 53500; Revenant's: 14904 "of the Champion" 89999; Templar's: 14919 "of Holy Wrath" 79999, 14935 "of the Knight" 89999, 10379 "of the Knight" 119999): one 8 h post each at 23:00, never closed.
- **History and sales**: each bag item's `h` string (three days, e.g. Jade `20782:32230:43079:4;20783:25000:39965:10;20784:20000:43749:6`) and your flips of these base items (e.g. "Jade Legplates of Holy Wrath" bought 30000, posted 79999 with fair 92500, sold 11-28 04:12 for net 77948).

### 15.2 Pure tests (`tests/run.lua`: core_test, ledger_test)
- **`L.upAt`**: Jade's 8 h post at 19:46 with its expiry logged at 04:00 is up at 23:49; a post at 23:50 is not; Hyperion's 2 h post at 19:16 is not (ran out at 21:16); a `sold` or `cancel` logged before `T` closes it, one logged after leaves it up with `closed`; two posts of one name pair FIFO; a post without key or amt is paired but not returned; a `fee` closes nothing; no `dur` counts as 24 h.
- **`C.ownLayer` with `mine`**: `listed` {..., 69999}, `asks` {} and `mine` {69999} gives n one less than without `mine`; `mine` nil keeps today's removal of `asks` (every existing ownLayer test unchanged).
- **`C.sellNearby` on the fixture** (price = each item's Suggested; simX 3; range 10). **Since 7.8 the Group 2 column below is retired and the Group 3 column is replaced by 7.8's table** (the tests pin every row; each row is checked against the fixture's own listings with your suffix, and every item with one has its row):

| Item | Suggested (r.counted / cheap / cap / rival / step) | Group 1 | Marker | Group 2 header | Group 3 |
|---|---|---|---|---|---|
| Jade Legplates | 66700 (41 / 26 / 69999 / - / -) | "1 listed · only yours", "no other seller to undercut"; lines: marker, 69999 Yours | "Your price · cheapest here" | "5 listed · from 2g 00s to 7g 99s · 4 cheaper than yours" | 28 items, 256 listings, 192 cheaper; req 36-56; divider after the 8 items within +-3; first: 10208 (req 45, 22 listed, cheapest 14400, median 49999, 2 · 69999) |
| Commander's Gauntlets | 39900 (42 / 28 / 60000 / 40000 / -) | "4 listed", "cheapest not yours 4g 00s"; lines: 39899 Yours, marker, 40000 ×2 (30 min-2 h), 40000 | "Your price · 1 cheaper above, yours" | "14 listed · from 1g 93s to 13g 93s · 7 cheaper than yours" | 16 items, 153, 103 cheaper; 6 within +-3 |
| Revenant Chestplate | 63600 (37 / 10 / 65000 / 63700 / -) | "2 listed", "cheapest not yours 4g 57s 99c"; 45799, marker, 69999 Yours | "Your price · 1 cheaper above" | "15 listed · from 3g 35s to 13g 28s · 9 cheaper than yours" | 29, 210, 160; 8 within |
| Templar Crown | 75799 (39 / 55 / 80399 / 75899 / -) | "1 listed · only yours"; 69999 Yours, marker | "Your price · 1 cheaper above, yours" | "16 listed · from 1g 80s to 10g 80s · 13 cheaper than yours" | 25, 213, 181; 10 within |
| Commander's Leggings | 294600 (22 / 47 / 174800 / - / -) | "1 listed · only yours"; 259999 Yours, marker | "Your price · 1 cheaper above, yours" | "9 listed · from 3g 80s to 19g 74s · 9 cheaper than yours" | 14, 85, 85; 7 within |
| Hyperion Pauldrons | 99899 (23 L / - / - / - / step 1) | "none listed"; one none line, no marker | - | "3 listed · from 6g 00s to 26g 99s · 2 cheaper than yours" | 11, 91, 83; 1 within |

  Also (7.8): no `g2`; group 1 other suffixes left out (the total too); an item with only other suffixes has no row; your suffix by part and by name; the median and `cheaper` over your suffix only; the live browse authoritative per item; `g3.none` with and without a suffix and with an unknown suffix name; Commander's Leggings at +-2 has no row. And: You make 37417, 19312, 24457, 50103, 228109, 32069; L sizes 67, 70, 47, 94, 69, 23 (Jade's own 69999 is not in L; with it, 68 and counted 42, which a mutant must hit); the cap rule with more than 3 merged lines (a synthetic group of 6: 2 kept, the marker, "+4 more, 4g 00s to 7g 99s · show all"; `showAll` lists all); merging keeps different suffixes and bands apart; the marker at the end when every line is cheaper; ", 2 of them yours"; the divider absent when range <= 3 and at the end when every item is within 3; an item with unknown level last; live: `lo` / `n` / `sn` from the browse, `med` from the scan, a live-only item added.
- Deleted with their code: the tests of `C.sellRuler`, `C.listedBand`, `C.rankText`, `C.ordinal`.

### 15.3 glue_sell_test (rewritten for the focus view; P3's mock world, the fixture of 15.1 for the bags, sell_sample.lua kept for Your auctions)
The mock server as today (`PostItem` records; CREATED after `W.cdelay`, default 0.2, the item removed first; `W.manual` for hand-fired CREATEDs). The six items in bag 0, AH open, `GetTime` = the mock clock.

**Acceptance:**
1. **6 items in 6 clicks with advance**: show the tab, `advance(1)`; then 6 times: click `pg.post`, `advance(0.2)` (CREATED), `advance(1)`: exactly 6 `PostItem` calls with item k's location, duration 2, quantity 1 and its shown price; 6 log `post` entries with item k's name, key, amt, dep, dur; focus moved to item k+1 after each CREATED; after every post (not only the 6th) tiles 1-6 are in bag order, each in its own place; tiles 1-6 show ✓ "8 h"; after the 6th, focus stays on item 6 ("Posted 8 h"), and a posted item with listings of its suffix shows the marker "Posted at · ...".
2. **Error or timeout never books the wrong item**: `UI_ERROR_MESSAGE` right after post 2's PostClick: released, status "The post failed...", focus stays on item 2, nothing logged; click tile 3, `advance(1)`, Post: its CREATED books item 3. (a) No CREATED for 2: item 2 never booked. (b) Item 2's CREATED after item 3's: books item 2, and focus (on item 4 after 3's advance) does not move. A CREATED after the 5 s timeout books its own item and moves focus only if that item is focused; with both items still in the bags it books nothing as ours.
3. **Double-click within 1 s never posts the next item**: for `W.cdelay` = 0.1 and 0.3: click Post, second clicks at +0.05, +0.2, +0.5, +0.95 and just before `cdelay + 1`: one `PostItem` in all; the next item's `pg.post.post` is nil until `GetTime() >= cdelay + 1`; with tickers not run, the CREATED's own timer enables Post at `cdelay + 1`.
4. **A late CREATED at 1.5 s** (manual): `BAG_UPDATE_DELAYED` fired before and right after it: `post == nil` and disabled until 2.5, enabled at 2.5.
5. **Focus not chosen**: the focused item removed from the bags with no post, `BAG_UPDATE_DELAYED`: the next item focused, its `post` nil for 1 s.
6. **A typed price inside the hold** leaves `post` nil; after it, Post arms with the typed price.
7. **PostClick's early returns** ("It moved" with the GUID elsewhere; an error during the call): Post off for 1 s, then re-armed.
8. **Manual focus changes** (a tile, <, >, `QF.showSell`): Post off for 1 s each; < and > do nothing for 1 s after Confirm post (9.8).
9. **Nothing sent** on: showing the tab, both view switches, tiles, arrows, page tiles, both wheels, Order, the body switch, both folds, show all, Levels -/+, cards, typing, Enter, Tab, the durations, "Your auctions (4) >": no `SendBrowseQuery`, `SendSearchQuery`, `QueryOwnedAuctions`, `ReplicateItems`, `PostItem`, `ConfirmPostItem`, `CancelAuction`; and no `C_Item.GetItemInfo` or `RequestLoadItemDataByID` for an uncached similar item (the mock's `IsItemDataCachedByID` is false for the 7 unnamed ones, whose plain labels show).
10. **Restricted lines**: the `postOnClick` line and `pb:SetScript("OnClick", postOnClick)` exact and once each in SellUI.lua; `C_AuctionHouse.PostItem(`, `ConfirmPostItem(`, `CancelAuction(` once each; the Confirm and Cancel lines and UI.lua's Buy line byte-identical; no `pcall`, `securecall`, `HookScript`, `PreClick`, `OnMouseDown`, `OnMouseUp`, `hooksecurefunc` in SellUI.lua and no `AuctionHouseFrame` other than the one `ItemSellFrame:GetItem()` read; the Post button (1), Confirm (1) and every Cancel (11) are `UIPanelButtonTemplate` Buttons with no name, `LeftButtonUp` only, only `OnClick` / `PostClick` scripts, `OnClick` set exactly once each; `S.armAt =` occurs once (in `holdPost`) and `holdPost()` is called from exactly 4 places (21.3); `%.post = ` occurs only in `arm` and `disableAllPost`.

**More:**
- On screen with the fixture: each item's tile price, cards (Jade: Quick 4g 58s 72c, Fair · Solid 5g 34s, Your usual "= Suggested"; table money when a card's exact price is over 94 px), History's exact amounts ("Bought 3g 35s 82c"), You make, deposit, the reason sentences of 8.2, the group lines of 7.8 drawn (no other-suffix line anywhere; the g3 header "Similar items · <suffix> | 5 items · 4 cheaper | Req. 36-56 | Listed | Cheapest | Median"; row tooltips with their prices), the first view's similar rows (5, 4, 5, 6, 1, 4), the Yours badges (Templar: Heroic Skullcap and Commander's Helm), "Nearby listings 10" (Jade: 1 + 9), Commander's Leggings at +-2 with 7.8's note, and an item without a suffix (Thorium Leggings added) whose rows are the no-suffix listings, the 7 unnamed ones among them with their plain labels.
- Yours: Jade's listing is Yours and out of L; after a scan whose snapshot no longer holds it, nothing is Yours; fair value's own-layer count for 14920 is one less with the rule (glue_data_scan_test, 15.4).
- Levels: 0..20 (disabled at the ends), saved in `opt.sellRange` across a reload of the mock, default 10; the shown price, the cards and the reason are identical at 0, 3, 10 and 20 (decision 1 A); group 3 and its title range change.
- Folds: no group 2 (`opt.sellFold2` nil); group 3 open, `opt.sellFold3` saved; group 1 has no fold.
- Check nearby now: one `SendBrowseQuery` with the level range of `opt.sellRange` and Robe with Chest for the chestplate; refused closed or busy (caption); the live overlay of 7.6 and 7.8 (a browse row of another suffix left out; an item the browse has only with another suffix loses its row); a foreign browse "Replaced: press again"; `QF.browseTaken` as P3. A browse row with `containsOwnerItem` at one of your asks is kept Yours (`mine`, the badge; 7.6), a row without it is not, and neither half alone makes a row Yours (the flag at another price; your ask without the flag). The price and the live set (decision 1 A): a live set narrower than `opt.sim` (Levels 2) shows in the list but never moves the price or the reason; a +-10 one prices from its rows within +-3 only (Revenant Chestplate: 6g 09s under Overlord's Chestplate, req 47, not the req 41 or 44 rows); at another Levels the list is the scan's again ("Last scan, 4 h ago").
- Check this item now: refused busy (nothing sent, "Busy: press again"); one `SendSearchQuery(MakeItemKey(id))`; group 1 from the results with their time-left words and owner rows as Yours, other suffixes not shown; the label "Checked just now"; `S.lows` unchanged; its listings replace the base item's scan rows in L (P3 5.3: Gauntlets 4g 09s under the live 4g 10s, not under the scan's 4g 00s).
- Bag rules (P3 4.1-4.3, kept by 3.2): a bound item is hidden; an item the AH refuses is hidden at the AH; a commodity is a Stack tile, not priced as an item; and `arm()` refuses an item that has become a commodity since the last rebuild ("Blizzard won't take it").
- History (10, ledger 210): Jade's listing prices (every suffix) and "No sales of this suffix yet." for its sales though a sale of it with another suffix is logged; Commander's Leggings of the Champion (added to the bags) lists its three sales of that suffix and its one seen sale; of Holy Wrath none of the Champion's, its own seen sale only; an item without a suffix "No sales yet."; Revenant Chestplate's log lines; a focus change returns to Nearby.
- P3's post and claim rules (ledger 212): a warning during the `PostItem` call goes straight to Confirm post and a stranger's CREATED meanwhile is logged unfilled; a failed post retried on the same item is booked at the retry's price with no stale post left; the call taking the item before PostClick is still pending, booked at its CREATED and named so by `/qf stats`; another item dropped into the slot sends nothing and says it moved (PostClick's GUID read); `AUCTION_HOUSE_POST_ERROR` releases, during the call too; a release is claimable 60 s only; a new click clears the old words under Post; placeholders: a posting item that left keeps its tile pending and released, two in one slot keep their order, the AH closing and the page hiding clear them; the last item's CREATED moves the focus back; with nothing postable the first row (a stack).
- The strip (ledger 212): 2 h and 24 h reach `PostItem`, the booked post, the deposit ("4s 87c", "58s 46c" for Jade), Post's tooltip and the status; a card click prices Post at that card and drops a typed price; the cards are off while posting and a pending post keeps its own price when the model moves; a programmatic text change sets no price; a box under the cursor is never overwritten; Your usual's markup from 10 flips (1.50x: "8g 01s").
- Bags and the queue (ledger 212): a stackable with a count of 1 is a Stack; one lot per item in bag order, none for another link key, a posted lot skipped; Most profit kept by a refresh, a new item at the end; a focus change shows the list from the top; the focus moves on from the item's current place; the page re-aligns when rows go; Post still off at 0.995 s.
- Live sets and the list (ledgers 212, 213): Check this item now's set wins over the browse for group 1 and the price, and both stop being shown and priced after 15 min; a key with an item level is not Check this item now's; the browse keeps the range it was sent at; the answer is taken once; a new suffix id is learned by name; a grouped row (itemSuffix 0) never hides the scan's row, for the focused item's group 1 too; a browse-only item shows its name and "ilvl 52"; an item without a suffix takes its plain browse rows; stripes, a long name's 390 px, six prices then "and 13 more", "2 of them yours"; the list scrolls no further than its last line; goods: the note and no Check nearby now; the no-suffix rival words; "just now" for step 2 from a live listing; Robe with Chest for a robe, `minLevel` never under 1, off with no required level; the Sell tab's Scan 72 px; on a posted item Check nearby now off ("Already posted"), its sentence and status; Check this item now sends nothing with the AH closed; a cancel in flight ended by Blizzard's error and by the AH closing.
- States of section 12, each through the glue (stack focused, Blizzard's slot, empty bags, AH closed, no scan, posting, Confirm with its single `ConfirmPostItem`, the 60 s and 5 s timeouts' status words); the AH closing releases an unresolved post.
- Queue: stacks at the end, skipped by < >; Most profit fixed when chosen and again on show (a typed price re-sorts only then), not on a card or typed price; 12 rows page as 5.3 ("6-12 >", "< 1-5", "10-12 >"), the previous-page tile one page back, the wheel pages, focus pulls the page.
- `QF.showSell(name)` focuses that item (bags view, Nearby); a missing name shows the notice; no request.
- Text >= 12 px: every font string and button font under `pages.sell` is one of `ui.FONTS`' objects.
- Frames once: no frame, font string or texture is created after `ui.buildSell` by any paint, focus change, fold, body switch, live set, post, claim, Confirm or cancel.
- Your auctions: P3's tests, with 11 rows and the new y.
- The click table (13): every control clicked once, the requests per click match it.

### 15.4 Other suites
- **glue_data_scan_test**: `QF.similarListings` marks instead of removing (an open ask no longer removes a listing; a post up at the scan marks one listing of its part and price, a second equal listing stays unmarked); `QF.ctx().mine`; fair value's own layer with `mine` (15.2's case through `QF.market`); the `claimPost` tests unchanged.
- **glue_integration_test**: the audit unchanged and passing (one `PlaceBid`, `PostItem`, `ConfirmPostItem`, `CancelAuction`; no hooks; allowed globals only).
- **glue_sniper_ui_test, glue_ledger_ui_test, glue_mail_test, ideas_test, glue_budget_test**: unchanged and passing (fair values that move only through 7.3's rule are updated with a one-line reason in the test).

### 15.5 Mutations (each must make a test fail; list the results in the verification)
1. `holdPost()` removed from PostClick, or placed after the early returns.
2. In `claimPost`, `holdPost()` after the advance or after the refresh.
3. `holdPost` without its own repaint timer (the click's timer only).
4. `setFocus` without `holdPost` (manual or automatic).
5. `arm()` without the `GetTime() >= S.armAt` condition.
6. The typed-price handler writing `pb.post` itself.
7. Advance in PostClick (before CREATED); advance on an error or the timeout; advance when focus was moved by the user.
8. Next / the advance landing on a posted, posting or stack row.
9. `L.upAt`: a post after `T` counted; the duration ignored; a close before `T` ignored; FIFO pairing reversed.
10. The Yours match without the suffix part, or without the price; one post marking two listings.
11. Yours listings counted in L, in a "cheaper" count, in group 1's "cheapest", or in fair value (`mine` ignored by `ownLayer`).
12. Merging ignoring `band` or `part`; the group 1 cap not applied; the marker before the first line `> price` instead of `>= price`.
13. Group 3 including the item itself; sorted by cheapest first; the divider at `d >= simX`; the divider shown when range <= simX.
14. Pricing L from `opt.sellRange` instead of `opt.sim` (the stepper moves the price).
15. Check nearby now with `opt.sim` as its range; sending while closed or busy, or twice.
16. `GetItemInfo` for a similar item without the cached check.
17. A request on a tile, an arrow, a fold, the stepper or opening the tab.
18. (7.8) The your-suffix filter removed, by part only or by name only; a browse row without your suffix keeping the scan's row; the median over every suffix; group 1 taking other suffixes; no note when nothing has your suffix; the Sell glue dropping the suffix name; `sellFold2` back in `defaults()`.
19. The Sell header without its own layout (the preview's overlap lint).
20. Any restricted line changed (Post, Confirm, Cancel, Buy).
21. The P3 rules and guards the rewrite keeps: bound, AH-refused or commodity rows listed as items (4.1-4.3); `arm()` without the commodity-status check; a posted placeholder moved out of its slot; Check this item now without its busy guard, or its rows added to L beside the scan's; L's live-set guards dropped (`lv.x < x`, the +-3 filter) or the list's (`lv.x == x`); the browse Yours rule with either half alone; the AH close keeping the pending post; Most profit not fixed on show; the previous-page tile to page 1; `upAt` returning a post without a key; the "Posted at" marker words ignoring a posted row.
22. (ledger 212) Every gap the V29 mutation run found: the post and claim rules (the warning or error during the call, the claim while Confirm waits, the newest post of an item, the call that took the item, the 60 s window, the /qf stats trace), the placeholders (pending, released, their order in one slot, cleared on AH close and page hide), the durations and cards, the advance back, the live sets' freshness and precedence, the bag, lot, sort and markup rules, and the list details named in 15.3.
23. (ledger 210) History's sales of every suffix (your sales by itemID; sales seen without the group filter); its empty words or headers losing the suffix.
24. (ledger 213) Check nearby now enabled on a posted item; a grouped browse row kept (hiding the scan's row) or standing for group 1; a no-suffix item's plain browse rows dropped; a browse-only item's name or level not stored, not used or not shown; the yours count fixed at 1.

### 15.6 Acceptance and verification
- **Suites**: all green: `lua5.1 tests/run.lua` and every `lua5.1 tests/glue_*_test.lua` (409 today; retired tests deleted, not skipped); `luac5.1 -p` on every `.lua` under `QuickFlips/` and `tests/`.
- **Layout preview**: section 16, 0 issues except kind-3 lines whose path starts with `panel>tabBar`.
- **`git diff`**: Buy, Post (`postOnClick`), Confirm and Cancel lines unchanged.
- **Hygiene**: no tool attribution, scratch path or player name in any changed or new file.

---

## 16. Layout preview (`tests/layout_preview.lua`)

### 16.1 Data
Load `tests/fixtures/sell_nearby.lua` for the bags view (its six items in bag 0, its snapshot as `db.snap.F` with `t = scanAt`, its `db.items`, `h`, log and suffix names; `QF.market` stubbed with its fair values as today's preview stubs the P3 sample; the mock clock at `now`; `IsItemDataCachedByID` true except the 7 unnamed items). Your auctions keeps the P3 sample (`sell_sample.lua`'s owned auctions). The P3 Sell states and the `sell_why` pass are replaced by these.

### 16.2 States (each to `<state>.svg`)
| State | Shows |
|---|---|
| `sell_focus` | the default board: Jade focused, armed |
| `sell_after_post` | board A: Jade posted (CREATED at 0.2 s), Gauntlets focused, "Ready in 1 s", the status |
| `sell_nofair` | board B: Hyperion Pauldrons |
| `sell_blizzard` | board C: Templar Crown in Blizzard's Sell slot |
| `sell_empty` | board D: no items |
| `sell_stack` | an Iron Ore x35 stack added at the end, focused |
| `sell_posting` | Post clicked, no CREATED yet |
| `sell_confirm` | POST_WARNING: the bar over the queue row |
| `sell_failed` | an error after the click: the amber status |
| `sell_closed` | floating away from the AH |
| `sell_noscan` | the snapshot 4 days old |
| `sell_search_outcome` | "Replaced: press again" in the caption |
| `sell_live` | after Check nearby now (8 browse rows, 4 with your suffix, not full) |
| `sell_exact` | 22: Check nearby now with 3 of Jade's own item and suffix from 6g 83s: "3 listed, from", Suggested 6g 82s and its reason |
| `sell_item_checked` | after Check this item now on Gauntlets ("Checked just now") |
| `sell_suffix_none` | Commander's Leggings at Levels +-2: nothing with "of Holy Wrath" near (7.8's note) |
| `sell_show_all` | a group 1 of 6 listings with "show all" pressed |
| `sell_range0`, `sell_range20` | Levels at 0 and at 20 |
| `sell_history` | Revenant Chestplate's History |
| `sell_quick`, `sell_typed` | the Quick card; a typed price under break-even |
| `sell_posted_focus` | every item posted: focus on the last, "Posted 8 h" |
| `sell_paged` | 12 rows: page tiles, the header with "In your bags 12", "Your auctions 23", "Most profit" and "Next scan in 14:59" (the widest header) |
| `auctions`, `auctions_cancel`, `auctions_cancelled`, `auctions_none` | Your auctions (P3's states, 11 rows) |

### 16.3 Lint acceptance
- Every state: 0 issues except kind-3 lines under `panel>tabBar` (the only accepted lint): no overlap (kind 1, the header strip included), nothing truncated (kind 2), nothing outside its inset (kind 5). The sample's strings must fit as drawn; an ellipsis is only a fallback for longer names in game.
- Not drawn, also reported (as P3's `sell_why`): for each of the six items and each card, `P.why`, `P.status` and `P.post`'s label fit (at most 2 lines; the label within 224 px).
- No mock note "addon wrote global" or "addon used AuctionHouseFrame:".
- The SVGs are compared with the boards: the regions at the same y, the 284 px list, at least 3 similar rows in `sell_focus` / `sell_after_post` / `sell_nofair` / `sell_blizzard`, every money string whole.

---

## 17. Verification (V29)
A fresh-eyes verifier who has read only this spec, P3, the boards and the code checks each ledger item 198-207 against the code, the tests and the SVGs; re-runs every suite and the preview; reads the diff of the four restricted lines; runs the mutations of 15.5 and lists the results; re-checks section 18's new name on the forever branch; looks at every SVG for clipping. The verdict and findings go in the ledger.

---

## 18. Forever names (Gethe/wow-ui-source, `forever` branch)
**New in this build**, checked in `Blizzard_APIDocumentationGenerated`:
- `C_Item.IsItemDataCachedByID(itemInfo) -> isCached` (ItemDocumentation.lua, namespace `C_Item`).
- `ItemSearchResultInfo.timeLeft` (`AuctionHouseTimeLeftBand`, AuctionHouseDocumentation.lua), read only through the already-used `C_AuctionHouse.GetTimeLeftBandInfo`.
- `BrowseResultInfo.totalQuantity` (AuctionHouseDocumentation.lua; already listed in P3 19).

**Already used and unchanged**: everything of P3 19, `GameFontNormalHuge` / `GameFontHighlightHuge` / `GameFontDisableHuge` and `GameFontNormalLarge` (2b's `FONTS`), `C_Item.GetItemInventorySlotInfo`, `C_Item.GetItemSubClassInfo`, `Frame:EnableMouseWheel` / `OnMouseWheel`, `Texture:SetDesaturated`, `SetTexCoord`, `date`, `C_Timer.After`, `GetTime`.

---

## 19. Decisions and deviations
1. **Post is held after every focus change, manual ones too** (9.4). The design held only focus the user did not choose; ledger 203 asks for "any automatic or manual focus change". One function writes the focus and holds, so the rule has no exceptions to test.
2. **`holdPost` is one function with three callers** (9.3) instead of three writes of `S.armAt`, so each write schedules its own repaint by construction.
3. **The board's Revenant Chestplate (6g 49s) and Templar Crown (8g 02s 99c) differ from the shipped pricing**: P3 5.2 counts a same-suffix listing of **another base item** as the rival, so Core gives 6g 36s (1s under Overlord's Chestplate "of the Defender" at 6g 37s) and 7g 57s 99c (1s under Lofty Helm "of the Knight" at 7g 58s); the board's sample generator only looked at the same base item. Core is unchanged (decision 1 A), so the build shows Core's prices, with a rival sentence that names the other item (8.2). Jade Legplates (6g 67s), Commander's Gauntlets (3g 99s), Commander's Leggings (29g 46s) and Hyperion Pauldrons (9g 98s 99c) match the board.
4. **Jade's counts move by one** against the board's notes (41 counted, rank set 67) because its own expired post's listing is now Yours and leaves L, as ledger 201 asks; its price is unchanged.
5. **Fair value leaves Yours out through `ownLayer`'s new `mine` argument** (7.3) rather than by widening `c.asks`: widening the asks would also change Scan.lua's sale pairing and double-count posts that are in the sales and cancels lists. Only items with a Yours listing at the scan change.
6. **`L.upAt` pairs closes exactly as `L.replay` does** (sold, expired, cancel; not `fee`), so "open now" and "up at the scan" never disagree about the same post.
7. **Live browse rows count once** in the marker (only their cheapest price is known); the "N cheaper" counts of group 3 stay from the snapshot unless the item is live.
8. **Group 3 money is `table` money** (no copper at 1g and over; the tooltip has it exact): "16g 28s 99c" does not fit 84 px at Friz 14 px. Group 1-2 prices, the cards (8) and History (10) keep copper (`price` money).
9. **Column widths 18 / 260 / 72 / 48 / 92 / 100 / 128** (the board: 18 / flex / 72 / 52 / 92 / 100 / 128): the group 3 header's "28 items · 192 cheaper" needs the 4 px.
10. **"+-10"** in the stepper (2b 4.5 writes ± as words; "within 10" leaves the caption too little room in the header bar).
11. **Short words where the board's don't fit at Friz widths**: "Posting" on a tile, "Stack: use Blizzard's tab" (the board's "Stacks: ..." is about 229 px), the caption's search outcomes, the status lines of 9.6, the Order link without "Order:".
12. **The shared header is laid out per tab** (4.2): the view switch takes the strip's left, so on the Sell tab the house and scan lines stack at the right in their short form and Scan fits its label.
13. **Your auctions moves up 34 px and gains a row** (11): the switch left its old row; the approved board is otherwise unchanged.
14. **Group 3 folds and is saved**; group 1 never folds (the design: "always open"). (Group 2 folded too until 7.8 removed it.)
15. ~~Group 2 lines merge only equal suffixes~~ (group 2 removed, 7.8).
16. **Your own listings are shown in live sets too** (badged, not counted), where P3 skipped them.
17. **The removed helpers are deleted, not kept unused** (3.1).

**Build notes** (what the build does where these words did not quite hold; each is tested or shown in the preview):
18. **Exact amounts in the `price` form.** Where this spec says `exact`, the screen shows `QF.money(c, "price")`: every unit, no zero copper ("Post · 6g 67s", "cheapest not yours 4g 00s", "paid 2g 40s"), as the examples above read; `Core.sellNearby` is handed a money function that does the same (its own `exact` default prints "4g 00s 00c").
19. **The line under Post is `S.said`**, not `S.status`: Your auctions keeps `S.status` for its own status line (section 11 unchanged).
20. **"Deposit 19s 48c, back if sold"** (P3's words): "back if it sells" estimates 224 px in the 210 px line.
21. **Commander's Leggings' Suggested sentence drops its tail**: with ' Only yours is listed with "of Holy Wrath".' it needs 3 lines by 8.2's own estimate, so 8.2's rule leaves it out (the example in 8.2 kept it).
22. **A browse row of the focused item is matched to your suffix by its suffix name**: browse rows name their suffix by ID ("~N" parts), never by the link-key part group 1 compares.
23. **History's scan days are dated at the day's noon** (as Market's chart), so every time zone shows the scan day's own date.
24. **The tile's warning mark is anchored on the icon's border** at the tile's (1, -1); the layout preview counts a region anchored onto another, directly or through such a chain, as part of it (not an overlap).

**Ledger 207** (your suffix only):
25. **Your suffix only (ledger 207, 7.8)** supersedes decision 3, the boards' group 2 and their your-suffix column: the rows themselves are your suffix's. The price model stays as decision 1 A (7.8 says why).
26. **An item without a suffix compares with listings without one** (7.8), the same reading of "same suffix"; the pricing's rival rule for it is unchanged (its own base item only, P3 5.2).
27. **A browse is authoritative per item it returned** (7.8): an item in the browse only with other suffixes loses its row rather than showing the snapshot's listing with your suffix as if it were still up. A grouped row (itemSuffix 0 on a suffixed item, ledger 213) is not another suffix: it is left out, so it never takes a row away.
28. **History shows your suffix only** (ledger 210), except its listing prices, which are kept per base item only; the header says "every suffix" there rather than showing nothing.

## 20. In-game checklist: content for `docs/V2_SELL_FOCUS_TEST.md` (ledger 206)
Write it in the style of `docs/V2_PHASE2B_TEST.md`: an opening paragraph, "Before you start", a numbered table (# / Where / Do this / Looks right if), notes, "When you're done". The content:

**Opening**: "The Sell tab now shows one item at a time. A row of tiles at the top holds every item in your bags with its price; the item in view fills the panel: the listings near it with your suffix only (the same item with your suffix first, then similar items within 10 levels that have a listing with your suffix), one price with four choices, one sentence saying why, and one big Post. After each post the next item comes up, and Post waits a second so a double-click can never post it."

**Before you start**: `/console scriptErrors 1`; the Next key is written as **F6**; screenshots with Print Screen; have 4 or 5 gear items you are happy to list at the suggested price, plus one stack (ore, cloth). Every step sends nothing except the click it names.

| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | at the AH | Open the AH, click **Sell** (nothing sent) | the header shows "In your bags N | Your auctions" at the left and "Faction AH · 5% cut" over "Last scan ..." at the right, nothing overlapping; the tiles row shows your items with prices, the stack last as a grey "Stack"; "1 of N"; the first item fills the panel; Post reads "Ready in 1 s" for a second, then "Post · <price>". **Screenshot 1** |
| 2 | Sell | Look at the listings (nothing sent) | a gold "This item · <your suffix>" group ("only yours" / "none listed" said plainly); no "other suffixes" line; "Similar items · <your suffix>" with only items that have a listing with your suffix, each row counting only those; a line "Above the line: req. ..." among them; no listing of another suffix anywhere |
| 3 | Sell | Click a few tiles, then < and > (nothing sent) | the item changes each time; Post shows "Ready in 1 s" for a second after each change; no tile moves |
| 4 | Sell | Click **-** and **+** next to "Levels" (nothing sent); `/reload`, open the tab again | the similar rows and the "Req. ..." range change; the price, the four choices and the sentence do not; after the reload the setting is kept |
| 5 | Sell | Click **-** next to "Levels" until no similar item with your suffix is left (nothing sent) | 'Nothing with "<your suffix>" is listed within +-N levels. Widen the levels or Check nearby now.'; the price and sentence unchanged; **+** back to 10 |
| 6 | Sell | Click Quick, Fair, Your usual, then Suggested; type a price in the boxes and press Enter (nothing sent) | the price, You make and the sentence change; Enter only leaves the box: nothing posts and the item stays |
| 7 | Sell | Pick "24 h" under "Post for", then "8 h" again (nothing sent) | the deposit line follows; open Blizzard's own Sell tab: its duration is what you had before |
| 8 | Sell | **Post** one item (1 AH action) | its tile shows "Posting" then a tick "8 h" in the same place; the next item comes up with Post "Ready in 1 s"; the line under Post says "Posted <item> for 8 h at <price>." **Screenshot 2** |
| 9 | Sell | **Double-click** Post on the item now in view (1 AH action) | only that item posts; the item after it comes up and Post waits a second |
| 10 | Sell | Post 2 more down the row, one click each once Post is ready (1 AH action each) | each posts once and the next comes up |
| 11 | Sell | On an item you posted earlier that came back unsold, look at the gold group (nothing sent) | its own old listing (if it was still up at your last scan) carries **Yours** and the group says "only yours"; the sentence never treats it as a rival. **Screenshot 3** |
| 12 | Sell | Click **Check nearby now** (1 search); then press **F6** in the Snipe tab | the caption turns green "Live, just now"; Snipe starts its own search from page 1 |
| 13 | Sell | Click **Check this item now** (1 search) | the button reads "Checked just now"; the gold group lists every live listing with your suffix and its time left |
| 14 | Sell | Click **History**, then click another tile (nothing sent) | History shows listing prices per scan day, your sales of this item, its log lines and sales seen; the new tile opens on Nearby listings again |
| 15 | Blizzard's Sell tab | Put one gear item into Blizzard's own Sell slot, come back to QuickFlips' Sell tab and click that item's tile (nothing sent) | its tile has a warning mark; Post reads "In Blizzard's Sell tab"; take the item out of Blizzard's slot: Post works again. **Screenshot 4** |
| 16 | Sell | Click the grey Stack tile (nothing sent) | "Stackable: sell it in Blizzard's Sell tab"; Post reads "Stack: use Blizzard's tab"; < and > skip it |
| 17 | Sell | If Blizzard ever asks to confirm a post, an amber bar shows over the tiles; click **Confirm post** (1 AH action) | the item posts once and the next comes up. If no confirm ever appears, write "no confirm seen" |
| 18 | Sell | Click **Your auctions** (nothing sent), **Refresh** (1 request), **Check next** once (1 search) | your auctions, one row more than before, the posts of steps 8-10 among them at their prices |
| 19 | floating | Close the AH with the panel floating (nothing sent) | everything still shows; Post, Check nearby now and Check this item now say "Open the Auction House" |
| 20 | chat | Type `/qf stats` (nothing sent) | the "last Sell post: ..." line. **Write it down** |
| 21 | Ledger | Open Ledger > Unsold (nothing sent) | the items you posted show as Listed at their prices |

Notes: the list shows your suffix only; the price model is unchanged and still counts every suffix within 3 levels (7.8). Suggested starts from your usual price (your last sale of that item and suffix, else 1.25x its fair value until 10 sales record their fair value), is kept under 3 in 4 similar listings within 3 levels, never below fair value, and 1s under another listing with your suffix (on any similar item). The Levels setting only changes what you see; the price always counts 3 levels either side, and the line in the list marks which rows those are. A listing marked Yours is one of your own posts that was up when you last scanned; it is never counted. Nothing in the Sell tab is sent except Check nearby now, Check this item now, Post, Confirm post, Scan, Refresh, Check next and Cancel.

**When you're done**: `/reload`; report the 4 screenshots, step 20's line, whether step 17's confirm appeared, anything that moved under the mouse or posted twice, and any Lua error.

---

## 21. Auto-check and Post all copies (ledger 208, 209, 211; 2026-11-29)
The user: "whenever I go to sell the next item it automatically checks nearby now so that it has the latest, so that all I have to do is hit post if I accept the price", and "if I have multiple of the same item, is there a way to post them all at the same time" (yes: `PostItem` takes a quantity). This section wins over sections 1-20 where they differ (rule 2 of section 1, 9.2, 9.5, 9.6, 12 and 13).

### 21.1 The rule change (user-requested)
Until now nothing was sent on navigation, focus changes, tab open, events or timers. There is now **exactly one exception**: when an item **comes into view** in In your bags, QuickFlips sends **at most one search for that item by itself**, at once when the throttle is ready, else **once** on `AUCTION_HOUSE_THROTTLED_SYSTEM_READY` if that item is still the one in view and the Sell page is still shown. Everything else stays:
- Buy, Post, Confirm post and Cancel are sent only from their own click (P13 unchanged; the Post `OnClick` is the same line, set once, and passes `p.qty`).
- One click is at most one request or AH action.
- No search while the AH is closed or the Sell page is hidden.
- Never more than one automatic search per arrival, and no queue of searches: an arrival replaces the one still waiting for the throttle, and a focus change before it goes cancels it. Nothing is ever re-sent on a timer.

**Comes into view** = the item in view, with In your bags shown and the AH open, becomes this item: the advance after a post, < / >, a tile, `QF.showSell`, the focus moving on when the item in view leaves the bags, showing the Sell tab, switching to In your bags, or the AH opening with Sell shown. A repaint, the ticker, a card, typing, Levels, the body switch, a fold or a page tile is not an arrival. `paintBags` compares the item in view with `S.seen` (the last one seen in view); the page hiding, Your auctions showing and the AH closing reset `S.seen`, so coming back is an arrival. `QF.showSell` sets the focus before it shows the page, so opening Sell on an item is one arrival, not two. While a post is unresolved nothing comes into view (`arrive` returns before it reads the item): the item in view when the post resolves is the arrival, so no search goes out between the auctions of a Post all and none is spent while Post cannot be used.

### 21.2 Which search, and when none
- Gear with a known required level (`row.m.gear` and `fx.req`): Check nearby now's browse (7.6: class, subclass, slot, quality, req +- `opt.sellRange`; `QF.browseTaken()` first, so Snipe starts its own search from page 1 as for the button).
- Anything else: Check this item now's item search (7.6: the generic key).
- **None** for a stack or commodity, a posted or posting tile, with the AH closed, and when that item had a check of the same kind **under 60 s ago**, by the button or an arrival (`S.checked["near:<GUID>:<Levels>"]` and `S.checked["item:<itemID>"]` hold `GetTime()` at each send). The 60 s is read again on `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`: when the button sent the same check while the arrival's search waited for the throttle, nothing more is sent and that click's answer ends the wait (an answer of the same kind for this item ends it even before that event). Check nearby now and Check this item now stay, unchanged.

### 21.3 States and Post gating
`S.auto[GUID] = { guid, row, kind, k, sent, tok }` is that item's one automatic search (`{ guid, row, k, stale }` once it failed or had no answer), kept **per item GUID**: the item in view's, and each one already sent whose item has since left view.

**Leaving view and coming back (ledger 219).** At each arrival (21.1) every entry not sent is dropped: a search still waiting for the throttle is cancelled (it never goes) and the last-scan words go with the item that leaves; a **sent** search runs on to its answer, its failure or its 5 s whether its item is in view or not (the page hidden, Your auctions, another tile or tab, the AH closed). So the map holds the item in view and the sent searches of the last 5 s, nothing more. Then:
- An item that comes back into view **while its own automatic search is still out** gets its wait back: no second search (its check is under 60 s old), Post stays "Checking..." with "Checking nearby..." (the browse) or "Checking this item..." (the item search) under it, its answer ends the wait as below (an answer that moves the price holds Post 1 s through `S.moved`), and the **5 s still run from the send**: coming back never restarts them. (Levels changed meanwhile makes it another check, 21.2: one new search with its own 5 s, and the first one's end changes nothing.)
- An item whose search had no answer (its 5 s ended, failed or replaced, in view or not) and that comes back **under 60 s** after that send shows "No fresh answer: the prices are from your last scan." again and **sends nothing** (`S.noFresh[k]`).

| State | Post (9.2) | Under Post (9.6) |
|---|---|---|
| waiting for the throttle, or sent and not answered | "Checking..." disabled; tooltip "Post waits for the latest listings (the one search this item sent by itself), 5 s at most once it is sent." | "Checking nearby... Post unlocks with the answer, within seconds." for the browse, "Checking this item... Post unlocks with the answer, within seconds." for the item search (`body`). Not "5 s": with the throttle busy at the arrival it waits up to 5 s for the throttle, then up to 5 s from the send |
| answered (the browse taken as ours, 7.6; or an item search for its generic key) | 9.2's rules again | 9.6's rules again |
| failed, replaced, or no answer 5 s after the send (or 5 s after the arrival while it waits) | 9.2's rules again | "No fresh answer: the prices are from your last scan." (`warn`) until the item in view changes or an answer for it comes; and again whenever it comes back into view under 60 s (no search then). An answered search of either kind for it (Check nearby now's browse for it, or an item search for its generic key such as Check this item now's) that comes while it shows them clears them, also for its coming back under 60 s, as does a new search of the kind its automatic search was (`S.noFresh[k]`, cleared at that send and at that answer). An answer for it clears them whether or not it is in view, as long as QuickFlips still holds that item's search (`S.auto[guid]`). That record is dropped when another item comes into view after the search ended unanswered (5 s, failed or replaced); it is kept while no item comes into view (the Snipe tab, Your auctions, the page hidden). An answer after the drop clears nothing |

In 9.2's table the row comes after "In Blizzard's Sell tab" and before "Ready in 1 s". Under Post (9.6), after "In Blizzard's own Sell slot": "Checking..."'s words; then the line a Post click left about **this** item's post (`S.said` carries that post's GUID: "It moved in your bags: click Post again.", "The post failed: see Blizzard's message.", "No answer from the server: check Your auctions.", "Not confirmed: post it again to list it."); then the last-scan words; then any other `S.said` line (such as the last item's "Posted ...") and the post words. The "Checking..." and last-scan words are only for an item that can still be posted (`row.kind == "item"`): a **posted tile in view never shows them**, so the "Posted <item> for 8 h at <price>." (or "Posted N × ...") line of the item in view is never replaced by the last-scan words (ledger 219), even when its own search had no answer just before the post (the last item posted, with nothing left to advance to). So the last-scan words never hide what became of this item's post, and the last post's "Posted ..." line or another item's failure never hides the next item's last-scan words. An answer ends the wait of **the item it answers, in view or not** (the browse: the item `S.check` names; the item search: each waiting item of that itemID), never the item in view's instead: an item whose answer came while another was in view has no wait and its live prices when it comes back. An answer that moves the price from the one shown while it waited (`a.price`, kept by `arm`) holds Post 1 s (`holdPost()` from `arm`, 9.3: nothing moves under the mouse as Post enables), for its item in view or not: `S.moved` names that item and the next `arm` reads it once, so an item whose answer came with the page hidden and that is in view when Sell shows again (the advance after a post made on the Snipe tab) gets the 1 s there; an answer that leaves the price as it was (a typed price, or the same Suggested) unlocks Post at once. The answer repaints the cards, the reason and You make (7.6's live sets); a typed price is kept (`S.custom` is never touched, and a box being typed in is never overwritten, 8.1). The caption shows the search's outcome as for the button (7.1).

### 21.4 Post all copies (209)
- **Copies** of the item in view: the queue rows with the same link key (so the same item and the same suffix: copies whose suffix differs are never merged), kind `item`, not posted or posting, not in Blizzard's Sell slot; the item in view first, then queue order. `N = #copies` only when `C_AuctionHouse.GetAvailablePostCount(row.loc)` (`GetAvailablePostCount(item) -> listCount`, in the forever branch's AuctionHouseDocumentation.lua, so new to section 18) returns exactly `#copies` and that is above 1, read only with the AH open and behind `inSlot(row)`. Any other answer gives **N = 1**, which is exactly the build before 209: a missing function, a non-number, 1 or less, more than our copies (Blizzard's pool holds an item we did not count, such as a copy with another suffix or the one in Blizzard's Sell slot, which a post of N could take at this price) or fewer (Blizzard would leave some of our copies, and the CREATEDs could come before the bag update says which). So every candidate copy leaves, and nothing else can.
- When N > 1 the price strip shows a small toggle **"1 / all"** right of Post (`ui.seg`, parts 24 and 28 px, 28 tall at strip (673, 52); Post narrows to 183 px), default **all**, per item (`S.one[guid]`, session; sends nothing). Post reads **"Post all 3"**; tooltip "Posts all 3 copies for 8 h at 6g 67s each, 20g 01s in all. AH action: 1 post of 3 auctions."; "1" gives today's "Post · 6g 67s".
- The totals for N: You make is the sum over the first N copies (each copy's own lot and basis; "-" when one has no basis); the deposit line reads "Deposit 58s 44c for all 3" (its tooltip "about 19s 48c each"); the reason gets " 3 copies: 20g 01s in all." (Suggested's tail and the rival's "; your usual ..." are dropped first so it stays 2 lines; still over 2 lines, the short " All 3: 20g 01s."); idle under Post: "3 auctions for 8 h, 20g 01s in all. Then the next item comes up."; "Not enough gold" compares the whole deposit.
- **The one Post click**: the P13 `OnClick` is unchanged and still one call, `PostItem(p.loc, p.dur, p.qty, nil, p.buyout)` with `p.qty = N` and the unit buyout. PostClick makes the pending post with `copies` (one record per candidate copy, each its own GUID, slot, lot and model). At most one unresolved post: while it is pending every copy's tile reads "Posting", and a second click hits a disabled button.
- **The queue**: the copies stay N separate tiles (the queue already has one tile per bag item); each becomes ✓ "8 h" in its own place as it is booked. No "×N" tile.

### 21.5 Booking each copy (both CREATED behaviours)
Each copy is booked **by its GUID as it leaves the bags**, never by the count of events alone: a booked copy is `S.posted[guid]` (its ✓ tile) and one trade-log `post` entry `{ link, key, name, amt = unit buyout, dep = one copy's deposit, dur, qty = 1 }`, so each copy is its own post and takes its own lot in the ledger replay (FIFO by name).
- **A copy is booked only once it has left the bags, by GUID, never by CREATED order (ledger 219).** A CREATED while a post of several is pending and no copy not booked has left the bags yet (the CREATED came before the bag update) books nothing: `QF.claimPost` keeps its auction ID on that post (`p.ids`, in order) and returns false, so Data.lua logs nothing then. **A released post still waiting in `S.late` for a late CREATED changes nothing here**: it takes a CREATED only once a copy of it has left the bags (the oldest such post first, P3 11.4); with none gone, the ID still waits on the pending post of several, which is then never released by an error (a pending post of 1 with released posts waiting and nothing gone is P3's: not ours). The waiting IDs go, oldest first, to the copies seen gone, by GUID, each logged then by SellUI.lua with that auction ID (`pair`): at each `BAG_UPDATE_DELAYED`, and first thing at the 60 s below. The last copy booked resolves the post. A post with an ID waiting is the server's: an error or the AH closing never releases it, as one with a copy booked. At the resolution (every copy booked, or the 60 s) exactly the copies that left the bags are logged as posts: a copy still in the bags is never logged or shown as posted, and is an item again, postable (Post all 3 where the server took copies 1 and 3, with both CREATEDs before the bag update: 2 posts with their 2 auction IDs, and copy 2 an item; one CREATED for the post and the server took copies 2 and 3: copy 2 takes the ID, copy 3 is booked at the 60 s, copy 1 stays an item and in view). An ID still waiting at the 60 s with no copy gone is logged unfilled (filled from the owned auctions, as a post not ours) and the post is then released as one with no CREATED. A post of 1 keeps P3's rule: its CREATED books it at once, even before its item leaves.
- **One `AUCTION_HOUSE_AUCTION_CREATED` per auction** (N events): each CREATED books one copy, the first not booked whose GUID has left the bags (none left yet: its ID waits, as above), and Data.lua logs it with that auction ID. The post stays unresolved, Post held "Posting...", until the N-th (or the 60 s below); then the focus advances (9.5) and the status reads "Posted 3 × Jade Legplates of the Champion at 6g 67s each." (no duration: each tile shows it, and the longest names stay within 2 lines).
- **One CREATED per post** (1 event for N auctions): the CREATED books one copy as above (or its ID waits for the first copy seen gone); the post stays unresolved, Post held "Posting...", until **60 s after the click that sent it** (Post, or Confirm post; a CREATED never restarts it: ledger 209's "until all N arrived or the 60 s timeout"); then every other copy whose GUID has left the bags is booked and logged by SellUI.lua itself (no auction ID), copies still in the bags are left as items, the post resolves and the focus advances. Within those 60 s no copy comes back as an item, so per-auction CREATEDs that are slow (6 s apart, say) are each booked by their own CREATED and nothing is logged twice. A CREATED after that matches nothing of ours: `QF.claimPost` returns nil and Data.lua logs it unfilled, as any Blizzard Sell tab post (P3), so a stack posted there later is never lost. `/qf stats` adds " · N CREATED for M auctions" to its last Sell post line after a Post all (`S.trace.created`: every CREATED since that click, ours or not, so slow per-auction CREATEDs show too; `S.trace.qty`), so the checklist shows which of the two Forever does. Forever's AuctionHouseDocumentation.lua also lists `AUCTION_MULTISELL_START` / `_UPDATE` / `_FAILURE`, so a post of N is most likely N posts the client sends one after another, each with its own CREATED; nothing here reads those events.
- No CREATED at all in those 60 s: released (9.5's "No answer from the server: check Your auctions."; a post of 1 keeps 9.5's 5 s); every copy not booked goes to `S.late` as its own post of 1 for 60 s, each linked to its post (`c.of`), so a late CREATED still books by GUID. **CREATEDs after the release**, in both behaviours: a late CREATED books its copy on that post (`p.n` counts it, "Posted 2 × ..." as they come) and starts the post's **late settle** (`S.settle`, not restarted): when its late posts end, 60 s after the release, every other late copy of that post whose GUID has left the bags and is not a copy of the pending post is booked and logged by SellUI.lua (no auction ID), and **every late post of that post leaves `S.late`** (the copies still in the bags stay items), so none can take a later post's CREATED. With one CREATED per auction each late copy is booked by its own CREATED and the settle books nothing more; with one CREATED for the post the settle books the other copies. The settle runs at once, before the next post's CREATED can come, when the next Post is clicked (in PostClick, after the post is pending, so nothing comes into view) and when a late copy of another post is booked (FIFO: this post then has no copy left that has left the bags). An error releases the same way; the AH closing too. Once a copy is booked the server has taken the post, so an error (any `UI_ERROR_MESSAGE` counts, P3 11.4) or the AH closing never releases it: the end of its 60 s books the copies that left, in either CREATED behaviour. A retry (P3 11.4) is the newest post of each of its copies: the CREATED that matches a late post of 1 whose copy is in the pending post books the pending post, and every late post of any of its copies is dropped, so a copy is never booked twice.
- The advance (9.5) runs only after the last copy is booked, and only when a copy this post booked is the item in view. The first copy's CREATED holds Post 1 s as every CREATED does (9.3).
- **At most one unresolved post**: a post resolves only itself (`S.pend == p`, never by GUID), so a late copy of a released Post all never resolves a later post of its first copy (Post all 3, an error, copy 3 leaves another way, "1", Post copy 1, then copy 3's CREATED: copy 1's post stays pending, Post stays off, no second `PostItem`). As P3, a late copy booked while Blizzard asks to confirm a post of that same item drops that post (the item has made its auction).
- `Limit:` with one CREATED for the whole post, Post stays held "Posting..." the full 60 s before the rest are booked and the advance (the ledger's timeout: nothing else tells it apart from per-auction CREATEDs that are slow). Per-auction CREATEDs more than 60 s apart, or a released post's still coming after the next Post click, would be booked at the end and then logged again, unfilled or as the next post. And a Post clicked between a release and its late CREATED is pending when that CREATED comes: with one CREATED per post, the next CREATED goes to the oldest late copy that has left the bags, so that post's own CREATED can book a copy of the released post. Kept until `/qf stats` shows Forever's behaviour (checklist step 27); then one CREATED per post can book the rest at once, or one per auction can drop the end-of-wait booking.

### 21.6 Tests and previews (211)
- **glue_sell_test**: the mock answers `GetAvailablePostCount` with the bag's count of the same item and suffix (`W.postCount` overrides; nil removes the function), and `PostItem(loc, dur, N)` takes N copies (the clicked one, then the same item and suffix in bag order) and fires one CREATED per auction, or one for the post with `W.oneCreated`. The rule 1/2 guard accepts a search outside a click only as 21.1's: AH open, throttle ready, In your bags shown, for the item in view (its itemID; a browse whose level range holds its required level), at most one per arrival (the mock counts arrivals itself). The audit test stays strict and passes. Old "nothing sent on a focus change / tab open" checks now ask for 21.1's one search. The other tests run with every item "checked under 60 s ago" (a test seam on `S.checked`), so they read as before.
- **208**: exactly one search per arrival (tab open, tile, < >, advance, `QF.showSell`, AH open with Sell shown, back to In your bags), the browse for gear and the item search for a non-gear item; none with the AH closed, the page hidden, under 60 s, for a stack, for a posted tile or a copy that is posting; the throttle-ready send only while that item is still in view, once, and none after a focus change, after a Levels change sent it once, or after Check nearby now clicked meanwhile (whose answer ends the wait); Post held "Checking..." until the answer or 5 s, then the last-scan words, which never hide what became of this item's post ("The post failed", "No answer from the server", "It moved in your bags", "Not confirmed"), while the last item's "Posted ..." or failure never hides them; Your auctions shown while the arrival waits for the throttle sends nothing on THROTTLED_SYSTEM_READY; a failed or replaced answer unlocks too; a typed price kept through the answer; an answer that moves the price holds Post 1 s ("Ready in 1 s"); "Checking this item..." for the item search; the last-scan words again when the item comes back under 60 s, and not after a search of that kind was sent meanwhile (either Check button, its answer with another item in view).
- **209**: "Post all 3" with the toggle; one `PostItem` with quantity 3 at the unit price; N CREATEDs book the 3 copies by GUID with their own lots and advance after the last; one CREATED books one at once and the other two 60 s after the click (still "Posting..." at 59 s, no copy an item again), then advances, and `/qf stats` says "1 CREATED for 3 auctions"; a CREATED 10 s later (a Blizzard tab post) is logged unfilled; one CREATED per auction 6 s apart (the copies leaving one by one, or all at once): Post held through them, 3 posts each with its own auction, none unfilled; CREATEDs 61 s after the click (after the release at 60 s, not at 5 s): with one CREATED for the post 3 Jade posts when its late posts end and no late post left, then the next post's CREATED books that post; with one per auction each copy with its own auction; the next Post clicked before the late posts end books the other copies at the click and its CREATED is its own; a late copy of a released Post all never resolves a later post of its first copy (no second `PostItem`, its copy not advanced past, and the late settle leaves that copy to the pending post's CREATED); a copy still in the bags is not booked by the late settle and its late post goes; a late copy of a second released post settles the first at once; a Post all retried after an error logs exactly 3 posts at the retry's price and leaves no late post; after a booked copy, an error or the AH closing releases nothing (the settle or the later CREATEDs book the rest); the toggle's "1" posts 1, and the toggle sends nothing (the click table); `GetAvailablePostCount` never asked on an emptied slot or with the AH closed; each copy's record with its own lot; a missing `GetAvailablePostCount`, a count of 1 or less, a non-number, a count above or below ours and copies with another suffix give "Post · ..." and quantity 1; the totals of You make, the deposit and the reason; a double-click never posts twice.
- **219, 220**: an item back in view while its own search is out (Your auctions, the Snipe tab, another tile whose search waited for the throttle) sends nothing, keeps Post "Checking..." with the browse's words, and its answer holds Post 1 s, then arms it at the new price; back 3 s after the send it still waits at 4.75 s and has the last-scan words at 5 s; back after a Levels change it sends one search at the new range and waits its own 5 s; an item whose 5 s ended while the page was hidden or another item was in view shows the last-scan words again when it comes back under 60 s, sends nothing, and the state map holds only the item in view; the last item posted (of 1, and a Post all of 2) after its search had no answer shows its "Posted ..." line; a Post all with both per-auction CREATEDs before the bag update and the server taking copies 1 and 3 (then an error) logs nothing until the bag update, is not released, logs 2 posts with their auction IDs and leaves copy 2 an item, postable and in view; one CREATED for the post before the bag update with copies 2 and 3 taken logs 2 posts and leaves copy 1 postable, no advance; a CREATED and no copy gone by the 60 s logs that ID unfilled and releases the post; a CREATED first and the copies gone with no bag update seen by the 60 s pairs it there; Confirm post's Post all with one CREATED is held to 60 s after the confirm (59.75 s still "Posting...") and then books all 3; an item search answer for this item during the browse wait, another item's item search answer during an item wait, or another item's browse answer while this item's search waits for the throttle never ends the wait; gear with RequiredLevel 0 sends Check this item now's search, never the browse; nothing comes into view while a post of 1 is out (the item in view sends its search at the CREATED); `AUCTION_HOUSE_THROTTLED_SYSTEM_READY` sends nothing while the throttle is still busy; with a failed post waiting in `S.late`, a partial Post all 3 (copies 1 and 3 taken) whose CREATEDs come before the bag update keeps both IDs, is not released by the error, logs 2 Jade posts with their IDs at the bag update and nothing more at its 60 s, and the next post's CREATED books that post; a Post all retried after an error (its own 3 late posts waiting) whose CREATEDs come first keeps the 3 IDs, leaves no late post and logs 3 posts with them at the bag update; a released post whose item has left still takes its late CREATED while a Post all is pending with nothing gone; a CREATED while Blizzard asks to confirm a Post all is not ours (logged unfilled at once); an item search answer that comes while its item is out of view ends that item's wait (back in view: Post armed at its live price, no last-scan words at 5 s); an answer that moved the price of an item out of view, with the page hidden, holds Post 1 s when that item is in view as Sell shows again.
- **Previews**: `sell_checking` ("Checking..." on Post, "Checking nearby..." under it) and `sell_post_all` (three copies of Jade: "Post all 3", the toggle, the totals); the others unchanged.
- **Mutations** (each must make a test fail): two searches per arrival; a search with the AH closed, the page hidden, under 60 s, for a stack or a posted tile; the throttle-ready send for an item no longer in view, or twice; Post not held while the search is out, or held past the 5 s; the answer dropping a typed price; quantity 1 in place of N; the N copies booked by event count with no GUID check, or not each booked; the advance before the last copy; no fallback to 1 when `GetAvailablePostCount` is missing, says 1 or differs from our count, or asked with the AH closed or on an emptied slot; a post of several released or booked by the end-of-wait at 5 s; a post resolved by another post's copy of the same first item; the advance past a copy the post did not book; the last-scan words over this item's post outcome, or another item's line over them; the toggle sending a search; the throttle-ready send with Your auctions shown; each copy given the first copy's lot; a retried Post all booked by its old late posts; an error after a booked copy releasing the post; a posting copy sending a search; a released copy not linked to its post, no late settle, its late posts left in `S.late`, the settle booking a copy still in the bags, no settle at the next Post click or at another post's late copy, a late copy booked on itself; no hold after an answer that moves the price; the last-scan words dropped when the item comes back, or kept after a search of that kind was sent; "Checking nearby..." for the item search; (219, 220) a sent search dropped when its item leaves view (at the arrival, the page hiding or Your auctions), a waiting or stale entry kept past an arrival, an old search's end acting on its item's newer wait, an answer ending the item in view's wait instead of its own, no stale state or no `S.noFresh` after no answer, the last-scan words on a posted tile, a CREATED that comes first booking a copy by order or logged at once (by SellUI.lua or Data.lua), an error releasing a post with an ID waiting, no pairing at the bag update or at the 60 s, the last copy paired not resolving, an ID used twice, a waiting ID with no copy gone not logged or keeping the post unresolved, a post of 1 waiting for its item, Confirm post's post of several released at 5 s, an item search answer of another kind or another item ending a wait, gear with no required level sending the browse, an arrival during a post of 1, the throttle-ready send without `ready()`, a released post in `S.late` making a Post all's early CREATEDs unfilled (or the Post all releasable by an error), the pending post of several taking a CREATED that a released post which left owns, or one that comes while Blizzard asks to confirm it, a pending post of 1 taking one nobody claims, an item search answer ending only the item in view's wait, and `S.moved` set only for the item in view.

## 22. The price fix: this exact item's listings (ledger 214-218; 2026-11-30)
The user's screenshot: Emerald Breastplate "of the Knight", fair value 12g 83s (Some); Check nearby now showed this item with that suffix "×3 ... 6g 83s" (other sellers'); Suggested and Quick were both 11g 36s 99c, 1s under Commander's Armor "of the Knight" (a different item); the marker read "1 cheaper above"; the group 3 header read "Req. 50-60Listed". Cause: `Core.sellPrice` took a same-suffix rival (and Quick's nearest listing) only at 80% of fair or more, and never told this exact item from similar ones; the fair value (12g 83s = the pooled base 78,287 x the type-wide Knight plate factor 1.64) never used this item's own listings. This section wins over sections 1-21 where they differ (6.x's rival, 7.4's marker counts, 8.1's card money, 8.2's money and rows, 16.2).

### 22.1 Suggested and Quick (214)
- **This exact item** = the entries of L (5) with `base` and `same`: the same item with your suffix (an item without a suffix: the same item without one), not yours (L never holds yours: 7.2), from Check nearby now's browse, Check this item now's search or the last scan, whichever L takes (7.6). Each L entry carries `n` (`listings()`: a browse row's `totalQuantity`; a search row or a scan listing 1).
- `Core.sellPrice` sets `r.exact` (the cheapest of them) and `r.exactN` (their n summed). With `r.exact`: **Suggested** = `r.exact - 1s` whatever its ratio under fair, and above fair too, except a lone listing (`r.exactN` 1) only up to 1.25 x fair (decision D1, 2026-11-30: a lone exact listing over that is not followed, `r.over` is it and the price is as without it; 2 or more listed are followed at any ratio; with no fair value it always follows), after every other branch (the cap, the rival and the no-fair steps 1-2 no longer apply: `r.step` and `r.rival` nil). **Quick** is never above Suggested, with or without this exact item (`r.quick = min(r.quick, target)`, `r.quickCap` when that lowered it; reason "Quick: never above Suggested, so it is <price> too."). The 80%-of-fair guard stays for similar (other) items only. Fair and Your usual are unchanged: they are the "wait for more" choices.
- Suggested's tail (8.2) for a cheaper listing with your suffix in group 1 now reads ' The cheaper {sfx} at {x} is not in the listings this price counts.' (group 1 and the price can come from different checks, 7.6; the 80% words no longer apply to this item).
- The card tooltips (8.1): Suggested "Your usual price, kept under 3 in 4 similar listings with your suffix, never below fair value, and 1s under another seller with your suffix; with this exact item listed, 1s under its cheapest (a lone one only up to 1.25x fair value)."; Quick "1s under the cheapest similar listing with your suffix at 80% of fair value or more, never above fair value or Suggested."
- The floor is unchanged: under break-even (or the vendor price + 1c without a cost) the price is held there (`r.held`), Quick too (`C.sellChoices`).
- The reason (8.2), before its "held at the floor" row, for Suggested, and for Quick when Quick is `r.exact - 1s` (amber only when held):

| Case | Sentence |
|---|---|
| Suggested, n > 1 | "3 of this exact item are listed from 6g 83s, so it goes 1s under them." |
| Suggested, n = 1 | "1 of this exact item is listed at 6g 83s, so it goes 1s under it." |
| Quick | "Quick: 1s under the cheapest of this exact item, 6g 83s." |
| held (amber) | "2 of this exact item are listed from 3g 00s, under your break-even 3g 78s 56c, so it is held at break-even."; "within 1s of your break-even" when the listing is at or over break-even but 1s under it is not; without a cost "... under the vendor price + 1c, so it is held there." (Quick: the Quick sentence with the same tail) |

### 22.2 Fair value in Sell (215): superseded
215's Sell-only blend was never shipped: section 23's one model replaces it for every caller (decision 2026-11-30). This exact item's listings pull Fair through its newest view (a Check nearby now or Check this item now answer replaces the scan's view of that key) and the model; the Fair card's reason names the layer that drove it (23.4). `QF.market` and `QF.fair` take no `exact`; `Core.fair` has no `L.exact`.

### 22.3 A browse row is its cheapest of n (216)
- Check nearby now's entries carry `from = true` (not inferred from `band == "live"`, which Check this item now's rows can also have); `listingLines` copies it onto the line.
- Group 1's line for it: no " ×n" after the name; the price column reads "3 listed, from 6g 83s" ("from 6g 83s" for 1); tooltip "<name> · 6g 83s · 3 listings, from this price: only the cheapest price is known · live: ...".
- The marker: a `from` entry under the price counts 1 in `k` and its other n - 1 in `kx` (maybe cheaper); any other entry counts its n. With `kx > 0` it reads "Your price · 1-3 cheaper above" (k - (k + kx)), with ", yours" / ", N of them yours" as before; else as before.
- Group 3: each similar row adds `kx` = n - 1 for each of its browse rows that is not yours and under the price; `g3.nc` = "2" or "2-4"; the title "5 items · 2-4 cheaper", and "2-4 cheaper" alone when the title does not fit before the level column; its tooltip "... 2-4 of them are cheaper than yours."

### 22.4 The header and copper (217)
- Group 3's header shows the level range as numbers only ("50-60", "100-120" for item levels; "Level" without one) at `COL.lvl`, at most `COL.n - COL.lvl - 8` (58 px) wide, so it never reaches "Listed" at any Levels; the tooltip names it in words.
- Exact money (`ex()`, copper when it is not zero, as List at, Post, the marker and the listing lines) for every listing or price amount in the reason (`{rival}`, `{cap}`, `{x}`, step 2's `{cheapest}`), the similar rows' Cheapest and Median (and the tooltip's median), and the cards: a card over 94 px at 14 px draws the same exact money at 12 px (never truncated copper). A queue tile shows exact money when it fits its 62 px, else table money, with exact money in its tooltip. Group 1's "+N more, lo to hi" line uses exact money too. Your usual in the reason is exact money (a last sale can carry copper; a markup usual is whole silver, where both read the same). Table money stays for fair value, the deposit and what you paid.

### 22.5 Tests and previews (218)
- core_test: the case (`fair 128300`, L = 3 from 68300 + 113799 another item with the suffix, cost 41839, vendor 16204): exact 68300 x3, Suggested = Quick = 68200, floor 44042, not held; without this exact item 113699 (the rival); another suffix of the item is not exact; the cheapest in any order; below the floor (40000 x2): 39900 held at 44042, Quick too; exactly 1.25 x fair (160375) followed, a lone one 1c over (160376) not (`r.over`, D1), 2 at 160376 (one row of 2, or two rows of 1) followed; Heavy Lamellar's lone listing at 3.07 x fair not followed (32300 / 32300); Quick the lower of the two; Quick capped by a last sale under fair (`r.quickCap`); no fair value. `C.sellNearby`: a browse row of 3 at 68300: "Your price · 1-3 cheaper above" at 113699, "cheapest here" at 68200, "3 listed"; a browse row of yours under the price counts 1 yours ("2-6 cheaper above, 1 of them yours"); a scan listing of 3 counts 3; group 3 "4 items · 2-4 cheaper" (yours, over the price and non-browse rows add no kx).
- glue_sell_test: the reason and Quick's sentences, the held and within-1s wording, the vendor wording on an item search, "3 listed, from 6g 83s" and its tooltip, "1-3 cheaper above", group 3's "4-8 cheaper" fallback, the header at every Levels and capped at 58 px, the card and tile copper, the reason's Your usual (a last sale with copper), `{cap}` and the "above you" tail in exact money, D1 at 1.25 x fair and 1c over it (a lone listing), and a browse row of 3 at 1c over it followed; a browse row holding your copies: two of yours (a Post all) and one other seller's over 1.25 x fair is a lone listing (not followed), a row of 3 whose cheapest is yours keeps 3 ("1-3 cheaper above, yours").
- Preview `sell_exact`: Check nearby now with 3 of Jade "of the Champion" from 6g 83s, Revenant Leggings at 11g 37s 99c and Overlord's Legplates 5 from 3g 00s.

## 23. Suffix-first fair value, one model for every caller (ledger 222-224, decisions D1 and D2; 2026-11-30)
User: "It should be priced against the same suffixes as the primary driver, and data around that should always be evolving." This section wins over sections 1-22 and over the phase specs where they differ for gear (an item with a similar-items group: armor and weapons). Every other good keeps `Core.fair` over its own listings and sales, with no similar items, byte for byte as before.

### 23.1 The model
- A **key** is an item + suffix name ("0": none). Its evidence: its **newest market view** (23.2) at weight min(#prices, 5), **your sales** at weight 1 each and **sales your scans saw** (another seller's listing gone between two scans, `db.sales`; ledger 226) at weight 1 each too, every weight halved per 2 days of age; **your expiries and cancels** at 0.9 x their ask join only where they are under the rest (an expiry is an upper bound: it lowers, never raises). Formulas: docs/CORE_SPEC.md, `C.fairSfx`.
- **Levels**, in logarithms, each shrunk toward the one under it with strength 1 (`shrink(m, n, prior) = (n m + prior) / (n + 1)`): other suffixes of this item and its similar items, each divided by its own suffix factor (`db.sfx`, the last scan), median over the items, times your suffix's factor (P0); similar items (same class, subclass, slot, quality, within `opt.sim` = 3 levels) with your suffix, their median (P1); this item with your suffix (the value). With nothing of any suffix there is no price (no pooled fallback; Sell spec 23.1).
- **Evidence**: listings' worth rounded (a fresh 3-listing view is 2.99): Solid = 3 of this key; Some = 1 of this key, or 3 similar items with your suffix; else Thin; one step lower when your suffix's values spread (p75 > 3 x p25). **Which layer drove it** (`f.layer`): the largest share of item, similar, other.
- **The judged listing**: Snipe, scan deals and the tooltip over a Snipe row judge a price; one listing at it leaves the judged key's view first, so a listing never prices itself (a lone bait listing still shows as a deal).
- **A Snipe row whose suffix is unknown** (`fx.sfx = "?"`: a browse row with `itemSuffix 0`, grouped variants, or an `itemSuffix` not named yet; the tooltip over that row the same): an item the data shows with a suffix is priced on its other suffixes and those of its similar items at factor 1 (P0 with F = 1, the base value; layer "other", Thin), worded "other suffixes (its own suffix is unknown)" (long: "Mostly other suffixes of this and similar items (its own suffix is unknown)"), no price "No price: its suffix is unknown, and no other suffix to go by"; an item the data shows only without a suffix is priced as no suffix ("0").
- Defaults: half-life 2 days, strength 1, 0.9 x ask for an expiry, at most 5 listings' worth per view, outcomes of 14 days. Chosen by a backtest on the saved data's 743 post outcomes (R + S AUC 0.686 against today's 0.567, sold-price error 13.0% against 21.7%, Task 2's later-scan error 28.3%); the model must keep R + S AUC >= 0.66 and the sold bias within +-10% (the build reproduces the reference exactly).

### 23.2 Where each key's data comes from (no new request)
- **Newest view**: `db.live`'s answer for that key when there is one (always newer than the scan: a scan empties older ones), else the fresh snapshot's (3 days) listings of that key that are not yours (`Core.markYours`, 7.2). D2: only the newest look is kept; nothing older is averaged in.
- **Your outcomes**: `QF.ledger().outs` (GLUE_SPEC, "Suffix-first fair value"): flips with an ask sold in 14 days, and `L.replay`'s expiries and cancels (paired with their post oldest first) in 14 days, at their unit ask and the mail's time.
- **Sales your scans saw** (ledger 226): `db.sales` of the item in 14 days, each on its group's suffix name at its price, dated at its day's noon (the file keeps the day only), as outcome `"seen"`. One under half that key's newest view is a snipe and stays out (rule 157, as `Core.fair`'s). Your own listings do not become one: the pair consumes your open asks, your sales of 14 days and your cancels since the old scan (`mine`). Not covered: a post made in Blizzard's own Sell tab before its ask is logged, and a post with no key; either can book as a scan sale.
- **Never**: your own listings as market evidence (scans: yours at the scan; item search: `containsOwnerItem` / `containsAccountItem`; browse: a row whose cheapest is your ask); Snipe's browse pages; absence (a suffix missing from an answer keeps its scan view).

### 23.3 What Sell records
- **Check nearby now** (and 208's automatic browse): each row not yours, with `itemSuffix > 0` and a known name (`db.sfxId`), of a gear item: one price (its cheapest, all a browse row shows) and the others' count (its `totalQuantity` less your copies in it: 7.6), `"<t>:<n>:<price>"`. A row with `itemSuffix 0` (grouped variants, ledger 213) writes nothing.
- **Check this item now** (and 208's automatic one, and Blizzard's own) for the generic key: each suffix name in the answer ("0" for none), the others' unit prices (yours left out), the 10 cheapest, n = how many. A suffix with no other seller's listing writes nothing.
- Each write repaints the cards (the Fair value and Suggested follow at once). The saved table: `db.live[house][itemID][name]`; at most 3,000 keys and 145,000 bytes of saved text per house (a new key past either is skipped; a key there is still replaced while it fits; a write that grows the text past the cap is skipped). Emptied of what is older than each scan (at its apply) and of what is over 3 days old (the login upkeep). Growth 0 per week; measured at the byte cap: 1,160 keys of 10 prices, 145,000 bytes. `/qf stats` shows "live N keys".
- Migration: none (`fill()` adds `db.live`; `db.v` stays 2). Outcomes come from the log already saved.

### 23.4 The words: which layer drove it
`QF.fairSources(f, long)` and `QF.fairWhy(f)` (Data.lua), so the Fair card, its tooltip, the item tooltip, Snipe's detail strip and thin-deal lines and the Ledger read the same; every amount in `ex()` form.

| driver | short (Snipe thin-deal line, Ledger, tooltip "Mostly", the Fair card when the long does not fit 2 lines) | long (the Fair card reason, its tooltip, Snipe's detail strip) |
|---|---|---|
| this item, from a check | "this item of the Knight: 3 listed from 6g 83s" | "Mostly this item of the Knight (50%): 3 listed from 6g 83s, checked 2 min ago · similar items of the Knight 37% (3, req. 52-58) · other suffixes 13%" |
| this item, from the scan | "this item of the Knight: 2 listed from 9g 49s" | "... 2 listed from 9g 49s at your last scan, 17 h ago ..." |
| your outcomes | adds "; you sold 3" and, only when expiries were used, "; 2 of your posts expired at 12g 57s" ("from" when they differ; "were cancelled", or "expired or were cancelled", when cancels are among those used) | adds ". You sold 3 here (from 4g 66s). 2 of your posts expired at 12g 57s, so it stays under that"; no listing: "your posts" in place of the listings |
| sales your scans saw (ledger 226) | adds "; 2 seen sold" after your sales | adds ". 2 sold by others at your scans (from 9g 00s)" after your sales; with no listing and no outcome of yours: "sales seen" in place of the listings |
| similar items | "3 similar items of the Knight (req. 52-58)" | "Mostly similar items of the Knight (72%): 3 items, req. 52-58, middle 10g 19s · this item 20% (...) · other suffixes 8%" |
| other suffixes | "other suffixes, scaled to the Knight" | "Mostly other suffixes of this and similar items, scaled to the Knight ("of the Knight" plate lists at 164% of other suffixes)" (no parenthesis at 100%) |
| no price | "No price: nothing of the Knight in 3 days"; "No price: prices of the Knight vary a lot"; "No price · no scan yet" | the same |

A layer under 1% is left out; "of the Knight" reads "without a suffix" for none ("scaled to no suffix"). The Fair card reads "Fair value 8g 34s, Some evidence: <long>." when that fits 2 lines, else the short words (its tooltip keeps the long). **The item tooltip** (gear): Fair value, Typical (p25-p75 of your suffix's values), **Listed** ("3 of the Knight from 6g 83s (checked 2 min ago)", "2 of the Knight at your last scan (26 all suffixes)", "none of the Knight at your last scan (26 all suffixes)"), **Yours** ("3 sold, 2 expired, 1 cancelled (14 days, this suffix)" or "none yet"), **Others sold** ("2 seen at your scans (14 days, this suffix)", only when there is one), **Mostly** (the short words), Good buy up to, You, and the **Suffix** factor line only when other suffixes drove it. Snipe: a row's no-price reason is `QF.fairWhy(f)`; its thin-deal lines read "Thin deal at 50% of fair value: <short>, so no sound or chat line" and "<name> is a ☆ thin deal at 50% (<short>)". Market's Evidence card shows `f.w` = listings' worth of your suffix (this key plus similar items).

### 23.5 Sell's price counts your suffix only
- `model()` passes `Core.sellPrice` the similar listings with `same` set (this item and similar items with your suffix; an item without a suffix: its own listings), yours left out: the 3-in-4 cap, Quick's nearest listing at 80% of fair or more, "N similar listings" and the no-fair steps count those alone. So Quick no longer undercuts another suffix, and with fewer than 3 such listings counted Your usual stands (Commander's Leggings of Holy Wrath in the sample: 36g 82s, 1.25 x fair, where every suffix's cap held it at fair, 29g 46s).
- Step 2 ("1s under its cheapest listing") no longer occurs in Sell: every listing of this item in that list is this exact item (rule 214). With no fair value and only another suffix of this item listed, the price starts at break-even (step 3).
- The similar rows' tooltip says "Only listings with "of the Champion" are shown and counted here, as the suggestion counts them; fair value adds other suffixes only as a fallback."; the divider "Above the line: req. 43-49, counted in fair value and the suggestion. Below: shown only."

### 23.6 Effect and known limits
- The screenshot (Emerald Breastplate of the Knight, 11-30 17:13, `tests/fixtures/sell_case.lua`): today's 12g 83s becomes **9g 76s** Some from the saved data (this item 61%: 2 listed from 9g 49s; similar items of the Knight 29%; other suffixes 10%); with Check nearby now's row "3 listed from 6g 83s" **8g 34s** Some (50 / 37 / 13%), Suggested and Quick **6g 82s**; with Check this item now's 3 at 6g 83s, 7g 55s Solid. The two expiries at 12g 57s sit above the value and are neither used nor named.
- A lone listing far under the market moves its key's Fair far (one at 10% of the market gives about 32%); Sell (rule 214) and Snipe (the judged listing) are protected, and the next scan or check replaces it.
- Values pass through logarithms, so a value equal to one listing's price can floor 1s under it (80,000 reads 79,900).
- D1 (1.25 x fair) leaves a lone exact listing far above Fair to "wait for more" (Heavy Lamellar Pauldrons of the Champion: 10g 25s 76c listed, Fair 3g 34s: Suggested stays 2g 76s 99c).

### 23.7 Tests
- core_test: `C.fairSfx` on the model's fixture (A1-A6, B1, B2, C1, C2, D1, E1, V1, exact values, the shares summing to 1, no suffix), `C.liveView` (median, cap 5, the judged listing, none left), the codec round trip, the Sell cases S1-S4 (214 on the new Fair, the floor, D1, Quick <= Suggested), the Plate fixture by hand (24 rows priced, the 10 ☆, Lofty 5g 61s).
- glue: the screenshot case through Data.lua (9g 76s, 8g 34s, 6g 82s, 7g 55s; the words; nothing sent); Sell's browse and item search answers written with no request (yours, grouped and goods rows not); the newest view wins and a scan empties older answers but keeps a newer one; the upkeep's 3 days, the key and byte caps, `/qf stats`; `L.replay`'s expires and `QF.ledger().outs`; the same value for Sell, the tooltip, Snipe and scan deals; goods byte for byte; the restricted OnClick lines unchanged.
- Ledger 226: core_test `C.fairSfx` A7 (a "seen" sale weighs as a sale, never an expiry) and `C.snapDiff`'s `was`; glue_data_scan_test: the two-scan fixture (a sale next to an unread row, the unread row and your open post never sold, a row read again never new, a repost a relist, a Short listing late, an unknown price and a legacy `u` leave their item unpaired once), and scan sales into the screenshot case's outcomes (the 9g sale joins and moves Fair; one under half the view does not; exactly half does; the words).

## 24. Snipe: a saturation warning (ledger 225; 2026-11-30)
User: "in the snipe tab if there are multiples of the same item listed as a deal, I want a warning about that in the snipe potentially flagging it. That could mean saturation and not necessarily something I want to snipe". This section amends docs/V2_PHASE2B_SPEC.md 7.7 (row anatomy: badges and the meta line) and 4.1 (badge colours).

### 24.1 Which rows
- A **saturated row** is a listed row (not left out) with a star, ★ or ☆, whose item + suffix other sellers list **2 or more** of (`Core.crowd(d)`, the count, else nil).
- The count: the row's item search answer when it has one (`d.seen.n`, 24.3), else the browse row's `totalQuantity`. A browse row is one ItemKey (item + suffix), and a row holding one of your own listings is left out ("your own listing"), so every listed row counts other sellers' listings only. A grouped row (`itemSuffix` 0 on an item the data shows with suffixes, priced as an unknown suffix `"?"`, ledger 213) mixes suffixes, so it has no count and no warning; a row of an item without a suffix counts as above.
- **A warning, not a filter.** The row stays listed with its star, verdict, profit and funnel counts; `Core.rowOrder` never reads the count, so the order is unchanged; the NEW-deal chat line and sound are unchanged. Weighing the score down is left out on purpose: the count says nothing about how fast the item sells, and the user decides.
- Nothing is sent for it: the count is read from the browse answer and from the item search a row click already sends (1 `SendSearchQuery`, as before).

### 24.2 What it shows
- **Badge** "N listed" (e.g. "4 listed"), the last in the badge order (NEW, Uncollected, Risky, Vendor flip, N listed), amber (fill `2a1a00`, edge `6b4a00`, text `ffb84a`, the Stale look); it moves to line 2 with the others under the same rule (name plus badges past x 344).
- **Plain words** on the meta line, in place of the row's reason and its "×N": "Legs · Req. 50 · may be saturated" (the reason stays visible elsewhere: the star and its tooltip, the pips, the Vendor flip badge and the detail strip). The meta line drops the slot, then the Req., then reads "saturated?" when the room is shorter still.
- **Tooltip** on the badge, gold title "N listed: may be saturated", then only what is known:
  - before the row's item search: "4 listed by other sellers, from 2g 69s 69c: a browse row shows only the cheapest price and how many." and "Click the row to search it: the answer says how many are under fair value.";
  - after it: "Its item search: 3 listings by other sellers, 2 under fair value (6g 99s)." (no fair value, a vendor flip: "Its item search: 2 listings by other sellers.");
  - the newest view of that item + suffix that the fair value uses (gear, section 23.2: `f.key`): "At your last scan, 3 h ago: 1 listed." or "At your last Sell check, 2 h ago: 2 listed."; with a fresh scan (3 days) that had none of it: "At your last scan: none listed."; otherwise nothing (there is no per-suffix history beyond the newest view, so no "usually" is invented; goods say nothing here);
  - always: "Many copies at once can mean more supply than buyers, so it may be slow to resell. A warning only: the row keeps its star and its place."

### 24.3 The item search's count
`onItem` (Sniper.lua) reads every result of the row's item search: the listings with a buyout that are not yours (`containsOwnerItem`, `containsAccountItem`) are counted (`d.seen.n`), and those whose unit price is under the row's fair value (`d.seen.under`, none without a fair value). Buy still arms on the cheapest of them, as before. A new browse makes new rows, so an answer never outlives its search. When the answer counts 1, the badge and the words go (the others sold) and the meta line reads as before; "×N" also follows the answer's count.

### 24.4 Known limits
- An item search answer is read as it arrives; if Blizzard pages it, the count is of the listings it returned.
- When five badges share line 2 (NEW, Uncollected, Risky, Vendor flip and N listed under a long name), the meta line has no room left and ends in "..." (the detail strip has every word).

### 24.5 Tests
- core_test: `Core.crowd` (★ and ☆ from 2, one copy, no star, left out, the item search's count over the browse row's both ways, unjudged, a grouped row none) and `Core.rowOrder` keeping a saturated deal's place.
- glue_sniper_ui_test: the badge, its colour, line and words; the meta words and their shortening to "saturated?" inside x 344; no badge for one copy or a non-deal (which keeps "×3"); the tooltip before and after the item search, each newest-view line and the none-known cases; the row click's one search counted by others' listings with a buyout and those under fair value; a real browse keeping the order and the stars; nothing sent by drawing, hovering or the answer.
- Layout preview: `snipe_saturated` (a ★ of 4 on line 1 after a short name, a ☆ of 2, and a long-named ★ of 12 with NEW and Uncollected on line 2 reading "saturated?"); lint only panel>tabBar.
