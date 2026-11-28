# QuickFlips v2 phase 3: Sell supercharged (build spec)

Status: approved 2026-11-27 ("Yes, start Sell"). This spec is self-contained: build from it, `docs/V2_PHASE1_SPEC.md`, `docs/V2_PHASE2A_SPEC.md` and `docs/V2_PHASE2B_SPEC.md` (what those phases built, not rebuilt here) and the repo. "Design §x" names a section of the approved v2 product design; "the Sell mockup" and "the Your auctions mockup" are its approved boards. Everything this phase needs from them is restated below; where this spec and a mockup differ, this spec wins and section 20 says why.

**Phase 3 = the Sell tab rebuilt.** It is a rewrite of `SellUI.lua` on the 2b shell (its tokens, fonts, atlases and builders, 2b sections 4-5), with small listed touches to `Core.lua`, `Ledger.lua`, `Mail.lua`, `Data.lua`, `Scan.lua`, `Sniper.lua` and `UI.lua`:
- **In your bags**: every sellable item in your bags, in bag order, each row with a price already filled in (Suggested by default), where that price ranks among every similar listing ("12th of 16 · from 1g 87s"), what you make, and its own **Post** button;
- the pricing rule of decision D5 (Suggested = your usual price, kept under 3 in 4 counted similar listings, never below fair value, 1s under a same-suffix rival, a fallback chain when there is no fair value, never below break-even), with **Quick**, **Fair** and **Your usual** one click away;
- the selected row's detail: the Sell price ruler, the reasoning in words, the listed-price history, and **Similar listed now** (every similar listing, yours slotted in, a level stepper, **Check now** = 1 browse) plus **Check this item now** (1 item search);
- **Hide details** (about 11 rows in view), new posts at **8 h** by default with a per-row override;
- per-row **Post** under P13, with at most one unresolved post, rows that never move after a post, and Confirm post kept;
- **Your auctions** in the same tab, restyled (Refresh, Check next, status chips, the relist sentence, Cancel with its cost on a button that fits);
- your own cancels no longer count as sales in the scan pairing (the phase 2a gap).

Target: World of Warcraft: Forever, client 1.60.1, retail 12.1.5 UI/API, TOC 16001, Lua 5.1. The game loads `QuickFlips/` live through a junction, so every save is live in the game. Keep the tree loadable at all times: build and test in a copy, then copy whole files over. Do not commit.

User facts that size this phase: UI scale 0.64 (Size 100/115/130% all fit; the 760 x 620 panel docks). Browse pages hold 500 rows. The Next key is **F6**. Faction AH cut 5%. A sold auction refunds its deposit. Gear (suffix items) is mostly listed at 8 h. The user sold Lofty Legguards of the Defender at 9g 99s 99c.

---

## 1. Hard rules (GLUE_SPEC "Non-negotiable rules"; unchanged)

1. **P13 restricted buttons.** Every restricted button is a `UIPanelButtonTemplate` Button with no global name, `RegisterForClicks("LeftButtonUp")`, an `OnClick` that holds only its one `C_AuctionHouse` call behind pure reads, and every other thing (disable, state, logging, timers, chat) in `PostClick`. No `pcall`/`xpcall`/`securecall`, no `Disable`, log or timer before the call. No `PreClick`, `HookScript`, `OnMouseDown` or `OnMouseUp`. Each `OnClick` is set exactly once per button.
   - **Buy** (UI.lua) is not touched: `buy:SetScript("OnClick", function() local t = QF.snipe.target; if t then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)`.
   - **Confirm post** and **Cancel** keep their lines byte for byte (section 11.6, 12.6):
     `confirm:SetScript("OnClick", function() local p = QF.sell.warn; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.ConfirmPostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end)` and
     `b:SetScript("OnClick", function(self) local id = self.auctionID; if id then C_AuctionHouse.CancelAuction(id) end end)`.
   - **Post** (per row) gets one shared function of exactly the proven form, set once per row frame (section 11.1).
2. **One press, one request.** One click or key press sends at most one server request or one AH action (section 13). Nothing is sent from events, timers, `OnUpdate` or `OnShow`. Selecting a row, opening the tab or switching views sends nothing. `IsThrottledMessageSystemReady()` is checked before every request ("Busy: press again" otherwise); nothing is sent while the AH is closed.
3. **No hooks, no globals, frames once.** No hooks on `C_AuctionHouse` or `AuctionHouseFrame`; no Blizzard frame modified; no new globals (the allowed list is unchanged); no named frames. Every frame, font string and texture is created once when the Sell page is built; a refresh only sets text, colours, sizes, points and visibility.
4. **Forever names only.** Every API, event, template, font object and atlas is on the forever branch of Gethe/wow-ui-source (section 19). On-screen text is ASCII plus `·` and `×` (2b 4.5); ✓ ⚠ ▼ and coins are the verified art of 2b 4.3.
5. **No outside code.** No Auctionator code, API or libraries; no libraries at all.
6. **Repo hygiene.** No authoring-tool attributions, no scratch or temp paths, no player names in any repo file. Do not commit.

---

## 2. Requirements (ledger "v2 phase 3")

| # | Requirement | Where |
|---|---|---|
| 177 | This spec (a delta on phases 1-2b, self-contained, every item cited) and the Your auctions mockup board. | this file; the board |
| 178 | Bags list: every sellable item (bound hidden, stackables greyed "sell in Blizzard's Sell tab"), bag order, ledger lots flagged with cost; pure bag reads, no request; rescanned on `BAG_UPDATE_DELAYED` while visible. | 4 |
| 179 | Pure pricing (Core, tested): Suggested / Quick / Fair / Your usual per D5; the 3-in-4 cap over counted similar listings of any suffix; listings under half of fair skipped from the suggestion but counted in the rank and named; 1s under a same-suffix rival; break-even floor `ceil((cost + sunk) / (1 - cut))`; the no-price fallback chain with each step's words; Your usual's markup from the `fair` recorded on post and sold entries. | 6 |
| 180 | Every row shows its price and its rank among every similar listing ("12th of 16 · from 1g 87s") without a click, from scan data, no request. | 5, 6.5, 8 |
| 181 | Selected-row detail: ruler (listed band, every similar listing as a tick, fair, your price), reasoning naming both numbers, Quick / Fair / Your usual on the ruler, Similar listed now (most expensive first, yours slotted in; stepper; Check now = 1 browse), Check this item now = 1 item search, history (listings labelled as listings, your sales, sales seen), Hide / Show details (about 11 rows hidden). | 9 |
| 182 | Default 8 h (QuickFlips' own setting; Blizzard's never touched), per-row override. | 10 |
| 183 | Per-row Post (P13): OnClick only the PostItem call behind slot-valid and same-GUID reads, set once per row frame; bookkeeping in PostClick; at most one unresolved post (every Post disabled until CREATED, an error or 5 s); rows stay in place; a double-click never posts the next row; Confirm on POST_WARNING kept; never automatic. | 11 |
| 184 | Your auctions in the same tab per the new board: Refresh = 1 QueryOwnedAuctions, Check next = 1 search, Cancel per row with its cost, Sold / Lowest / Undercut / Not checked, the relist warning; the Cancel label fits its button; its OnClick stays only CancelAuction. | 12 |
| 185 | Own cancels are not sales: a cancel of your own auction is excluded from the scan's sale pairing. | 14 |
| 186 | Tests and acceptance (design 7, phase 3), layout preview states, suites green, luac clean, mutation-checked. | 16, 17 |
| 187 | In-game checklist `docs/V2_PHASE3_TEST.md`. | 18 |
| 188 | The Your auctions board published to the design canvas page "Redesign (v2)" (the chair). | - |
| V27 | Fresh-eyes verification of phase 3 passes. | 17.6 |

---

## 3. What changes, file by file

| File | Change |
|---|---|
| `SellUI.lua` | Rewritten (sections 4-12). Kept as they are: `QF.sell` (= `S`), `S.lows`, `S.statusOf`, `S.onOwned`, `QF.showSell(name, pick)` (new behaviour, 4.6), the Confirm and Cancel `OnClick` lines. Deleted: the 3-row bag list, the single Post bar, the cards, the old duration buttons, `suggest`, `choose`'s search, `form`, `arm`, `QF.pendingPost` writes. |
| `Core.lua` | New pure functions (6.1): `C.ordinal`, `C.sellMarkup`, `C.sellUsual`, `C.sellPrice`, `C.sellChoices`, `C.sellRank`, `C.rankText`, `C.listedBand`, `C.sellRuler`. Deleted with their tests: `C.suggestBuyout`, `C.suggestDuration` (only the old Sell used them). |
| `Ledger.lua` | `L.replay`: a post sets `lot.fair` (its `fair`); a flip carries `fair`; a `cancel` event that unposts a lot with an ask appends `{ key, ask, t }` to `r.cancels` (6.3, 14). |
| `Mail.lua` | `QF.ledger()`: `r.cancels[itemID]` = the list of `{ ask, t }` from the replay (14). |
| `Data.lua` | `QF.similarListings` (5.1); `QF.ctx` adds `cancels` (14); `ev.AUCTION_HOUSE_AUCTION_CREATED` asks `QF.claimPost(auctionID)` instead of reading `QF.pendingPost` (11.4); `opt.sellDetails` default (15); one `/qf stats` line (11.8). |
| `Scan.lua` | `mine(c, id, since)` adds your cancelled asks since the last snapshot (14). |
| `Sniper.lua` | `QF.browseTaken()` and `st.sellWait` (9.6): Sell's Check now is never adopted as Snipe's browse and clears Snipe's paging. |
| `UI.lua` | The Sell page is no longer re-hosted (`REHOSTED` loses `sell`: `SetAllPoints`); `makeTable` gains `box.setRows(n)` (7.3); `QF.ui` exports `NOUNS` and `ago` (the existing locals). Nothing else. |
| `tests/layout_preview.lua` | Sell sample data and states (16). |
| tests | As section 17. |
| `docs/V2_PHASE3_TEST.md` | New, the in-game checklist (18). |

`Bindings.xml`, the TOC, `LedgerUI.lua`, `MarketUI.lua`, `IdeasUI.lua` and `Ideas.lua` are not edited (IdeasUI keeps calling `QF.showSell`, `QF.sell.onOwned` and `S.statusOf`).

---

## 4. The bag scan (ledger 178)

### 4.1 What is read (pure reads, no request)
`scanBags()` walks bags 0-4 (backpack and four bags), slot 1 to `C_Container.GetContainerNumSlots(bag)`, in that order ("bag order"). For each slot with `it = C_Container.GetContainerItemInfo(bag, slot)`:

| Test | Result |
|---|---|
| `it.isBound` | hidden (never listed) |
| no `it.hyperlink` | skipped |
| AH open and `C_AuctionHouse.IsSellItemValid(loc, false)` false | hidden (the AH won't take it; `false` = no Blizzard error) |
| `(it.stackCount or 1) > 1`, or the item's stack size (`select(8, C_Item.GetItemInfo(link))`, cached only) above 1, or AH open and `GetItemCommodityStatus(loc) == Enum.ItemCommodityStatus.Commodity` | **stackable row**: listed greyed, never priced or posted |
| otherwise | **item row**: priced and postable |

`loc = ItemLocation:CreateFromBagAndSlot(bag, slot)`. A row holds `{ kind ("item"/"stack"), bag, slot, loc, guid = C_Item.GetItemGUID(loc), link, key = QF.keyFromLink(link), id, name = QF.itemName(link), icon = it.iconFileID, quality = it.quality, count = it.stackCount, lot }`.

### 4.2 Ledger lots (the cost basis)
As today's `scanBags`: the ledger's open lots that are **not posted** are matched to bag items by name, and by link key when the log has a link of that name (`led.links[name]`, its `keyFromLink` must equal the item's key), oldest lot first, one lot per bag item in bag order. A matched row gets `lot` (its `cost`, `sunk`, `farmed`); the row's **basis** is `lot.cost + lot.sunk`. A row with no lot has no basis: "You make" shows "-" and the floor is the vendor price + 1c only.

### 4.3 Rescan rules
The list is rebuilt (pure reads only) on: the page's `OnShow`, `BAG_UPDATE_DELAYED` while the page is visible, `QF.onLog`, `QF.onAH`, `QF.onScanDone`, and after a post is claimed (11.4). Rows keep their identity by GUID: the selection, a typed price, a chosen mode, a per-row duration and a per-row level range follow the item's GUID wherever it moves.

### 4.4 Rows that stay in place
- **Posted placeholders.** When a post of a row is claimed (11.4), `S.posted[guid] = { bag, slot, dur, price, name, link, icon, quality, at }`. The item has left the bag, but every rebuild inserts the placeholder at its old `(bag, slot)` position, before whatever item now fills that slot. So the rows under it never move up. Placeholders are cleared when the Sell page hides (tab switch, panel close) or the AH closes.
- **The posting row** keeps its frame until its post resolves (11.3). A post released without a CREATED (11.4) keeps it too: `S.released[guid]` holds each released post, and while its item is in no bag slot every rebuild shows its row as a "Posting..." placeholder in its old position (no Post button), until a late CREATED makes it a posted placeholder. They clear with the posted ones.
- **Sort.** "Sort: Bag order" (default) keeps bag order. "Sort: Most profit" orders the rows by You make (highest first; rows without a basis, then stackables, last; ties in bag order) **when it is chosen or the page is shown**, and that order (`S.order`, a list of GUIDs) is kept by every later rebuild: items still present keep their places, posted placeholders keep theirs, new items are appended at the end, items that left drop out. A typed price never re-sorts the list under the mouse.

### 4.5 Counts and empty states
- The top row's "In your bags N" counts the rows shown (items, stacks and posted placeholders).
- Empty: the table's empty text "No items to sell in your bags. Bound items are hidden." and the detail's "Nothing to sell right now."

### 4.6 `QF.showSell(name, pick)` (Ledger's "Sell >", Ideas' "Open in Sell")
Shows the Sell tab in the bags view and selects the first row of that name, scrolling it into view; no request (`pick` is accepted and ignored: both callers now select). If no row has that name, the notice bar (7.4) says "<name> is not in your bags" for 8 s. `S.extra` and the "put it on top" behaviour are deleted: the list is in bag order.

---

## 5. Similar listings L (ledger 180)

### 5.1 From the last scan: `QF.similarListings(id, fx, x, c)` (Data.lua)
It lives in Data.lua next to `similar()` because it reads the same `facts` and `groups`. With `snap = db.snap[c.house]`:
- **Fresh only**: when `Core.snapFresh(snap, c.today)` is false, it returns `{ list = {}, stale = true }`.
- **Which items**: when `Core.simGroup(fx.class, fx.sub, fx.inv, fx.q)` gives a group, every item `mid` in `groups[g]` **including `id` itself** (a buyer sees this item's other suffixes too) with `Core.near(fx, levels(facts[mid]), x)`; otherwise (recipes, pets, other goods) `id` alone.
- **Which listings**: every token of `snap.i[tostring(mid)]` (`Core.snapDecode`), one entry per listing: `{ p = floor(tok / 4), id = mid, part = group }` (`group` is the snap group: `"0"` for none, else the link-key part such as `"b12754"`), plus `sfx = QF.sfxName(group)` (nil for `"0"` or an unknown part).
- **Own listings removed**: for each ask in `c.asks[mid]`, one entry of that item at exactly that price is removed.
- Returns `{ list (sorted by p ascending), range = "req. 47-53" (or "ilvl 52-58" when only item levels are known), gear = (group ~= nil), at = snap.t }`. Memoized per `house:id:req:ilvl:x` in a memo wiped by `QF.fairChanged` (a scan, new asks).

### 5.2 Same suffix
A row's own part is `rowPart = row.key:match("^%d+:(.+)$") or "0"` and its name `rowSfx = QF.sfxOfKey(row.key)`. An entry is **same** when:
- `rowPart ~= "0"`: `e.part == rowPart`, or `rowSfx` and `e.sfx == rowSfx` (any base item: a Defender buyer compares Defender legs);
- `rowPart == "0"` (no suffix): `e.id == row.id` and `e.part == "0"` (the same plain item).

For live browse entries (5.3), `e.sfx = db.sfxId[itemKey.itemSuffix]` and the no-suffix test is `e.id == row.id and itemSuffix == 0`.

### 5.3 Live sets (after Check now / Check this item now)
- **Check now** (9.6) stores `S.live[guid] = { x, at, full, list }`: one entry per browse row (the lowest price per item + item level + suffix, all a browse returns), `p = row.minPrice`, `id = itemKey.itemID`, `sfx` as 5.2. A row with `containsOwnerItem` whose `minPrice` is one of your asks of that item is skipped. While `S.live[guid]` exists, is under 15 min old (`QF.now() - at <= 900`) and its `x` equals the row's level range, **L is that list**; otherwise L is 5.1's.
- **Check this item now** (9.7) stores `S.liveItem[id] = { at, list }`: every live listing of the base item (all suffixes), `p = floor(buyoutAmount / quantity)`, `part` from `QF.keyFromLink(itemLink)`; rows with `containsOwnerItem` or `containsAccountItem` are skipped. While under 15 min old, the entries of L with `e.id == id` are replaced by this list.

### 5.4 Who reads L
The rank and "from" (6.5), the suggestion's counted set S and the rival (6.2), the fallback (6.2 step 6), Quick, the ruler's ticks and ends (9.3), Similar listed now (9.5) and the meta line's "same suffix: N listed" / "N cheap skipped" (8.3).

---

## 6. Pure pricing (Core.lua; ledger 179)

All functions are pure (string, table and math only) and tested in `core_test.lua`. Money is in copper. `L` is a list of `{ p, same, base }` (`base` = the entry's `id` is the row's base item), as built by 5.

### 6.1 API

| Function | In | Out |
|---|---|---|
| `C.ordinal(n)` | integer >= 1 | "1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "23rd", "101st", "111th", "112th" |
| `C.sellMarkup(flips)` | sold flips (`ask`, `fair`) | `m, n, default`: the median of `ask / fair` over flips with both above 0, rounded to 2 decimals, when `n >= 10`; else `1.25, n, true` |
| `C.sellUsual(last, fair, m)` | your last sale of this exact item + suffix (or nil), fair (or nil), markup | `price, why`: `last, "last"`; else `C.floorSilver(floor(fair * m)), "markup"`; else nil |
| `C.sellPrice(o)` | 6.2 | `r` (6.2) |
| `C.sellChoices(r)` | `r` | the four ruler points `{ { "quick", p }, { "fair", p }, { "suggested", p }, { "usual", p } }`, each floored (6.2 step 7), absent ones left out |
| `C.sellRank(L, price)` | L, price | `k, n, from` (6.5) |
| `C.rankText(k, n)` | rank | line 1 (6.5) |
| `C.listedBand(hist, today)` | an `h` string | `lo, hi`: the lowest and highest daily median over the last 7 days (`d > today - 7`), or nil |
| `C.sellRuler(price, L, band, fair, points, W)` | 9.3 | `{ lo, hi, ticks, band, fair, price, points }` |

The Sell median of ratios is its own (`C.median` floors integers); with an even count it is the mean of the two middle ratios.

### 6.2 `C.sellPrice(o)`
`o = { fair, L, last, markup, basis, vendor, cut, copperOK }`; `fair` is `f.v` from `QF.market(row.key, row.id)` (whole silver, the suffix factor applied) or nil.

1. **Your usual** `u, uwhy = C.sellUsual(o.last, o.fair, o.markup)`.
2. **Quick** (with a fair value): the cheapest `p` in L with `p >= 0.8 * fair`; `quick = min(that - 100, fair)`; none: `quick = fair`.
3. **Counted set S** (with a fair value): every `p` in L with `p >= fair / 2`; the others are **cheap** (`r.cheap` = their count, `r.cheapUnder = fair / 2` rounded down). Cheap listings stay in L: they count in the rank and are ticks on the ruler.
4. **Suggested target**: `#S < 3`: `t = u`. Otherwise `cap = C.quantile(S, 0.75)` (nearest rank) and `t = min(u, max(fair, cap - 100))`; `r.capped = t < u`, `r.fairFloor = r.capped and cap - 100 < fair`.
5. **Same-suffix rival**: the cheapest `p` among entries with `same` and `0.8 * fair <= p <= t`; when there is one, `r.rival = p` and `t = p - 100`.
6. **No fair value** (`fair` nil), the fallback chain; Quick and Fair are absent:
   1. `#L >= 3`: `t = C.quantile(Lp, 0.75) - 100` (Lp = every price in L), `r.step = 1`;
   2. else the base item has entries in L (`base`): `t = min - 100`, `r.step = 2`, `r.cheapest = min`;
   3. else `t = floor` (step 7), `r.step = 3`.
7. **Floor**: `floor = max(o.basis and C.breakEven(o.basis, o.cut) or 0, (o.vendor or 0) + 1)`. `price = max(t, floor)`; `r.held = t < floor`. Every ruler point is floored the same way. Copper is kept (4g 21s 06c); when `copperOK` is false every result is rounded **up** to whole silver.
8. Returns `r = { usual = u, usualWhy = uwhy, quick, fair, cap, counted = #S, cheap, cheapUnder, capped, fairFloor, rival, step, cheapest, floor, target = t, price, held }`.

A row's shown price is `C.sellChoices(r)`'s entry for the row's mode (8.4), or the typed price (9.2).

### 6.3 Your usual: the last sale and the markup
- **Last sale** (`o.last`): the newest of `led.flips` with `flip.key == row.key` (item + suffix, from the post's link key) and `flip.sellT >= now - 14 days`; its `flip.ask` (the unit buyout that sold). Another suffix's sale is never used.
- **Markup**: `C.sellMarkup(led.flips)`. `L.replay` now carries the post's fair value to the flip: on `post`, `lot.fair = ev.fair or lot.fair`; on `sold`, the flip gets `fair = lot.fair`. Every post and sold entry since phase 2a stores `fair` (2a section 8), so this needs no reconstruction. Under 10 such flips the markup is the **default 1.25**, labelled "default" wherever shown. The user's file has none yet, so the board uses 1.25.

### 6.4 Worked examples (the Sell mockup's data; tested in `core_test.lua`)
Range +-3, markup 1.25 (default), cut 5%. Listing prices other than counts, cheapest and medians are illustrative.

| Row | fair | basis | L (prices) | Result |
|---|---|---|---|---|
| Lofty Legguards of the Defender (req. 50) | 69,900 | 26,969 | 62,100 / 64,500 / 70,000 (other Lofty suffixes) · 18,700 22,000 70,000 70,000 75,000 79,000 (Templar Legplates, req. 52) · 25,500 79,900 79,900 95,000 (Revenant Leggings, req. 47) · 50,000 · 100,000 | usual 87,300 (8g 73s); 3 cheap (under 34,950); S = 12, cap 79,900; t = min(87,300, max(69,900, 79,800)) = **79,800 (7g 98s)**; no same-suffix rival; Quick 62,000 (6g 20s); rank **12th of 16, from 1g 87s**; You make +4g 88s (`floor(79,800 x 0.95) - 26,969 = 48,841`) |
| Commander's Leggings of the Champion (req. 57; last sale 129,900) | 117,900 | 56,000 | 125,000 / 57,500 / 27,500 / 225,600 | usual 129,900 (last); 2 cheap; S = 2 < 3, so t = usual = **12g 99s**; rank 4th of 5, from 2g 75s; +6g 74s |
| Emerald Breastplate of the Defender (req. 55) | 63,400 | 32,500 | 60,000 (same suffix) / 60,000 / 129,900 · 26,600 30,000 64,200 64,200 70,000 75,000 · 40,000 40,000 45,000 | usual 79,200; 2 cheap; cap 70,000, t = 69,900; rival 60,000, t = **59,900 (5g 99s)**; rank 6th of 13, from 2g 66s; +2g 44s |
| Glorious Shoulder Pads of the Defender (req. 52) | 28,600 | 40,000 | 31 listings, cheapest 11,500, dearest 68,900 | usual 35,700; 3 cheap; cap 35,000, t = 34,900; under the floor `ceil(40,000 / 0.95)`, so held at **42,106 (4g 21s 06c)**; rank 29th of 32, from 1g 15s; You make +0s |
| Hyperion Gauntlets of the Knight (req. 55) | none | 31,000 | 45,000 / 52,500 (both this item) | step 2: **44,900 (4g 49s)**; Cheapest of 3, from 4g 50s; +1g 16s |
| Hyperion Vambraces of the Champion (req. 55) | 51,400 | 20,000 | 49,900 / 79,900 (this item) · 17 Commander's Vambraces 21,000-45,000 | usual 64,200; 5 cheap; cap 40,000; t = max(51,400, 39,900) = **51,400 (5g 14s)** (a cheap market never pushes below fair); 19th of 20, from 2g 10s |

Further tested cases: step 1 (3 similar listings, no fair: p75 - 1s); step 3 with a basis (break-even) and without one (vendor + 1c; no vendor price: 1c); copper rounding up without copper support; a rival exactly at `t` (counts) and one at 79% of fair (doesn't); `#S == 3` (the cap applies); a cheap listing exactly at `fair / 2` (counted, not cheap); a markup from 10 flips (median used) and from 9 (default); an even number of ratios.

### 6.5 Rank and "from"
`C.sellRank(L, price)`: `n = #L + 1` (yours included), `k = 1 + #{ p in L : p < price }` (yours comes before listings at the same price), `from = min(L)` (nil when L is empty). Every listing counts, cheap ones included: the same listings a buyer sees in Blizzard's browse.

`C.rankText(k, n)`: `n == 1`: "None similar" (line 2 "listed now"); `k == 1`: "Cheapest of n"; `k == n`: "Top of n"; else `C.ordinal(k) .. " of " .. n`. Line 2 is "from " .. `QF.money(from, "table")`.

### 6.6 Words for each case (meta lines, reasoning, captions)
Every sentence below is fixed text with the numbers filled in (`{p}` exact money, `{u}` / `{fair}` / `{cap}` table money). Section 8.3 has the meta lines, 9.4 the reasoning.

---

## 7. The Sell page

### 7.1 Placement
`pages.sell` is anchored `SetAllPoints` to the panel (no longer re-hosted 16 px lower). Content runs y 68-610 (2b 6.1). Both views share the top row; the rest of the page is one of two frames, `bags` and `auctions`, one shown at a time (`S.view`, session memory, "bags" first). All coordinates below are panel coordinates (y down from the panel top), x 12-748 unless stated.

### 7.2 Top row (y 72-104; both views)
| Element | Detail |
|---|---|
| view switch | `ui.seg(page, { "In your bags 9", "Your auctions 23" }, 30, ...)`, TOPLEFT 12, -73: the counts are part of the labels (14 px; "Your auctions" without a count before any read); widths sized to the labels + 24. Sends nothing. |
| Hide details | quiet `ui.btn`, 26 tall, 8 px after the switch, bags view only: "Hide details" / "Show details". Toggles `opt.sellDetails` (saved). Tooltip: "Fold the detail away to see about 11 rows. Sends nothing." / "Show the ruler, the reasoning and the similar listings. Sends nothing." |
| duration | at the right: 12 px `body` "New posts last", then `ui.seg({ "2 h", "8 h", "24 h" }, 30)` with parts 52 wide, writing `opt.sellDur` (1-3, default 2 = 8 h). Tooltip: "QuickFlips' own default for new posts. Blizzard's duration setting is never changed. Sends nothing." |

### 7.3 Bags view regions
| y | Region |
|---|---|
| 108-136 | Suggest row (8.4) |
| 140-359 | the table with details shown: header 26 + **5 rows of 38** (+3) |
| 140-587 | the table with details hidden: **11 rows** (`box.setRows(11)`) |
| 362-606 | the detail inset, 736 x 244 (section 9), hidden with details |

`makeTable` gets one knob: `box.setRows(n)` sets the visible room to `n * t.h`, resizes the box (`head + n * t.h + 3`) and refreshes. The pooled rows are built for the largest count (11) once; rows past the room are hidden by the existing fit logic. Nothing else in `makeTable` changes.

### 7.4 The notice bar (y 106-138; both views)
A frame over the Suggest row (or the auctions controls row), frame level above them, hidden when idle: fill `15120f`, then the warn box (`warn` at 0.10, 1 px `8a6a2a` edge), 12 px text at x 24 with the ⚠ texture (12 x 12) at x 8 when it reports a problem.
- **Confirm** (POST_WARNING, 11.6): "Blizzard asks you to confirm: " + the item name (quality colour, ends in "..." past 300 px) + " at " + exact price, and the **Confirm post** button (`confirm`, 120 x 26, secondary look) at its right. Stays until Confirm, CREATED or the 60 s confirm timeout.
- **Messages**, 8 s each (a display timer; sends nothing), the newest replacing the last: "The post failed: see Blizzard's message", "No answer from the server: check Your auctions", "It moved in your bags: click Post again", "Not confirmed: post it again to list it", "Busy: press again", "Open the Auction House", "<name> is not in your bags", "Replaced by another search: press Check now again", "The search failed: press Check now again".

---

## 8. Rows (ledger 180)

### 8.1 Columns (rows 730 wide inside the inset at x 12, 736 wide)
| Column | x in the row | Width | Header (12 px gold) | Header tooltip |
|---|---|---|---|---|
| icon | 0 | 40 | - | - |
| Item | 40 | 296 | Item | "Every sellable item in your bags, in bag order. Bound items are hidden." |
| List at | 336 | 104 | List at | "The price this row posts at. Click a row to change it." |
| Among similar | 440 | 104 | Among similar | "Where your price ranks among every similar listing at your last scan (any suffix, required level within 3, yours left out), cheapest first: the same listings Blizzard's browse shows." |
| You make | 544 | 88 | You make | "What you keep if it sells: the price less the 5% cut and what you paid (with deposits already lost). The deposit comes back." |
| Post | 632 | 88 | - | - |
| scroll track | 720 | 10 | - | - |

Header labels as 2b 7.6 (Item left at x 40; the value headers right-aligned 6 px inside their columns). The scroll track and thumb are Snipe's (2b 7.6).

### 8.2 Row anatomy (38 px; `makeTable` with `t.make`)
- **Background**: even rows `stripe`; the selected row adds `sel` and its 1 px `selEdge`; hover `t.hl`. Posted placeholders and stackable rows draw at alpha 0.7.
- **Icon** 30 x 30 at x 5 with the quality border (2b).
- **Name** at x 44, +4, 14 px quality colour, at most 290 px (ends in "..."; full name in the tooltip).
- **Meta** at x 44, +21, 12 px `sec` (or `warn`), at most 290 px (8.3).
- **List at**: a Button 100 x 28 at x 338, +5: fill `000000`, 1 px `frame` edge, the price right-aligned 4 px inside (14 px white, `price` mode: "7g 98s", "4g 21s 06c", "12g 99s 99c" fits 92 px). Clicking it selects the row (sends nothing); the g/s/c boxes are in the detail. A no-price step 3 row outlines it in `gold`. A posted placeholder shows its price as 12 px `sec` text instead of the box; a stackable row shows "-".
- **Among similar** (right-aligned at x 538): line 1 (+4) `C.rankText` in 14 px `body` (12 px when the 14 px string is wider than 98 px, as "Cheapest of 32"), line 2 (+21) "from 1g 87s" in 12 px `sec`. Tooltip: "Your price would be the 12th cheapest of 16 similar listings at your last scan (yours included, any suffix). Cheapest: 1g 87s." plus " 3 under 3g 49s count here but not in the suggestion." when some are cheap. After Check now the words "at your last scan" read "just now". Stackable rows "-".
- **You make** (right-aligned at x 626): `floor(price * (1 - cut)) - basis`, 14 px `signed` and coloured; "-" in `sec` without a basis or on a stackable row.
- **Post** (centred in its column, x 640-712, +5): the row's Post button, 72 x 28, secondary look (14 px), label "Post", tooltip "Posts this one item for 8 h at 7g 98s. AH action: 1 auction." While the row's post is unresolved the button is hidden and "Posting..." (12 px `body`) shows in its place. A posted placeholder shows the ✓ atlas (`auctionhouse-icon-checkmark`, 10 x 10) and "Posted 8 h" (12 px `plus`). A stackable row shows nothing.
- **Click** on the row (left button): selects it; sends nothing. **Hover**: Blizzard's item tooltip for the link (with the QuickFlips block, 2b 12.1).

### 8.3 Meta line (one of these, in this order)
| Row | Meta (12 px) |
|---|---|
| stackable | "Stackable: sell it in Blizzard's Sell tab" (`sec`) |
| in Blizzard's own Sell tab slot (11.2) | "In Blizzard's Sell tab: post or take it out" (`warn`); the tooltip has the full reason |
| posted placeholder | "Posted for 8 h at 7g 98s" (`sec`) |
| a typed price below the floor | "Below break-even (4g 21s 06c): you'd lose money" (`warn`) |
| held at the floor (`r.held`) | "Paid 4g 00s, fair 2g 86s: at break-even" (`warn`); with no basis: "Vendor pays more: at vendor price + 1c" |
| Suggested held at fair (`r.fairFloor`, no rival) | "Held at fair 5g 14s: above most similar" (`warn`) |
| no price, step 1 | "No price: under 3 in 4 similar listings" (`warn`) |
| no price, step 2 | "No price: 1s under its cheapest, 4g 50s" (`warn`) |
| no price, step 3 | "No price: set it yourself" (`warn`) |
| otherwise | slot · "Req. N" · "paid X" (or "farmed") · tail, in `sec` |

Tail: gear with a suffix: "same suffix: N listed" when same entries exist, else "N cheap skipped" when `r.cheap > 0`, else "same suffix: none"; gear without a suffix: "same item: N listed" / "N cheap skipped" / "same item: none"; other goods: "N cheap skipped" or nothing. Unknown slot or level parts are left out. When the line is wider than 290 px, "Req. N" is dropped, then the slot. The tooltip always has the full line, and for cheap listings: "3 similar listings under 3g 49s (under half of fair value, likely sniped soon) are left out of the suggestion. They still count in Among similar and show on the ruler."

The board's widths at Friz Quadrata 12 px (0.55 x size per character, the preview's estimate): "Legs · paid 2g 69s 69c · 3 cheap skipped" (the Req. dropped) about 248 px; the warnings at most about 271 px.

### 8.4 Suggest row (y 108-136)
- "Suggest" (14 px gold) at x 12; `ui.seg({ "Suggested", "Quick", "Fair", "Your usual" }, 30)` 8 px after it (parts sized to the labels + 20). The choice is `S.mode` (session memory, "Suggested" first) and applies to every row; a click clears every row's own mode and typed price. Sends nothing.
- Part tooltips: "Your usual price, kept under 3 in 4 similar listings and never below fair value." · "1s under the cheapest similar listing at 80% of fair value or more: sells fastest, makes least." · "Fair value." · "Your last sale of this item and suffix, else your markup x fair value (1.25x, a default until 10 sales record their fair value)." (the markup and "default" from 6.3).
- Caption (12 px `sec`) after the control, per mode: "Your usual, under 3 in 4 similar" / "1s under the cheapest near fair" / "What it usually sells for" / "Your last sale, else 1.25x fair".
- At the right: a link-style button "Sort: Bag order" / "Sort: Most profit" (12 px `body`, toggles, 4.4). Sends nothing.
- A row with no fair value always shows its fallback price, whatever the mode (Quick and Fair don't exist for it; Your usual only when a last sale exists).

---

## 9. The selected row's detail (ledger 181; y 362-606)

An inset 736 x 244 at (12, 362), two columns: **left** x 22-422 (400 wide), a 1 px `line` divider at x 432, **right** x 442-738 (296 wide). Offsets below are from the inset's top. It shows `S.sel` (a GUID; the first item row on the first show). A stackable row shows its name, "Stackable: sell it in Blizzard's Sell tab", and "QuickFlips posts one item per click. Stacks need Blizzard's own quantity box, so they stay in Blizzard's Sell tab." on the left, and "Nothing to compare: stacks are priced in Blizzard's Sell tab." on the right.

### 9.1 Left: name and meta
- +5: the name (14 px quality colour, at most 400 - 8 - the button's width) and, right-aligned on the same line, **Check this item now**: quiet, 24 tall, 12 px text, width = text + 16 (9.7).
- +30: 12 px `sec` "Legs · Req. 50 · ilvl 55 · you paid 2g 69s 69c" (ilvl from the ItemKey or `facts`; "farmed" or nothing without a basis).

### 9.2 Left: List at, duration
At +46, 28 tall: "List at" (12 px gold), then three `InputBoxTemplate` EditBoxes (28 tall, numeric, right-justified: g 44 wide max 7 digits, s 30, c 30 max 2 digits; c only when `C_AuctionHouse.SupportsCopperValues()`), each followed by its 10 px coin atlas; then 12 px "for" and the **row's duration** `ui.seg({ "2 h", "8 h", "24 h" }, 24)` (parts 40 wide) at x 232-354 (section 10).
- The boxes show the row's price. Typing (`OnTextChanged` with `user` true) sets `S.custom[guid]` to the boxes' value and refreshes that row at once (its List at, rank, You make, Post table), so a click on Post right after typing posts the typed price. An empty or 0 value leaves the row unarmed ("Enter a price").
- **Enter** in any box commits and selects the next item row (skipping stackables and placeholders), scrolling it into view and focusing its g box. It never posts. **Tab** / Shift-Tab move between the shown boxes; **Escape** clears focus.
- A no-price step 3 row outlines the boxes 1 px `gold`.

### 9.3 Left: the Sell ruler (+80 to +148, 400 x 68)
Built once in SellUI.lua from the 2b primitives; numbers from `C.sellRuler(price, L, band, fair, points, W = 400)`:
- **Ends**: the span is every L price, the row's price, the band's two ends, fair, and every point's price. `lo = floor(min * 0.9 / 5000) * 5000`, `hi = ceil(max * 1.05 / 5000) * 5000` (`hi = lo + 5000` if equal). `X(v) = max(0, min(W, floor((v - lo) / (hi - lo) * W + 0.5)))`.
- **Ticks**: one per L entry, `{ x = X(p), kind }` with kind `same`, `other` or `cheap` (under `fair / 2`); entries at the same x are drawn once with the highest kind (same > other > cheap); sorted by x.
- **Worked example (tested)**, Lofty: `lo = 15000`, `hi = 105000`; X(18,700) 16, X(62,000) Quick 209, X(62,100) band left 209, X(64,500) band right 220, X(69,900) fair 244, X(79,800) price 288, X(87,300) Your usual 321, X(100,000) 378; 15 listings give 12 distinct ticks.

| Element | y | Detail |
|---|---|---|
| point labels | +0 | 12 px, for each point but the chosen one: "Quick", "Fair" (gold), "Suggested", "Your usual", centred on its x, then nudged right so each starts 6 px after the one before and never passes W (a label that can't fit is hidden) |
| all-choices note | +0 | when the price is a point and every point equals the floor (their labels all sit under the marker): "All choices are at break-even" (no basis: "All choices are at the vendor price + 1c"), 12 px `sec`, centred on X(price), kept within 0..W |
| marker | +16 to +24 | the down arrow (2b 4.3), 10 x 8, white, at X(price) - 5 |
| fair tick | +18 to +40 | 2 px gold at X(fair) - 1 (none without a fair value) |
| ticks | +22 to +36 | 2 x 14: same `gold`, other `body`; cheap 2 x 8 at +25 in `sec`; a pool of 80 textures (limit: past 80 distinct x the rest are not drawn; a bigger pool if wide groups need it) |
| points | +23 to +35 | 12 x 12 Buttons at x - 6: a 2 px gold ring (`ui.edge(b, gold, 2)`) round an `off` fill, gold fill when chosen. Click: that becomes the row's mode (`S.rowMode[guid]`), its typed price is cleared; sends nothing. Tooltip: "Quick 6g 20s: 1s under the cheapest similar listing at 80% of fair value or more. Sends nothing." (and the Suggest part tooltips for the others) |
| track | +26 to +32 | 400 x 6, fill `24211d`, 1 px `line2` edge |
| band | +26 to +32 | `8a8580` from X(band lo) to max(X(lo) + 3, X(band hi)); tooltip "This item's median listed price per scan day: 6g 21s-6g 45s (listings, not sales)" |
| marker label | +38 | 12 px white: the chosen point's name (when the price is a point's) + exact price + " · 114%" (with a fair value), centred on X(price); within 60 px of an end it starts 46 px from that end (2b) |
| end labels | +53 | `table` money, 12 px `sec`, at x 0 and right-aligned at W |
| band label | +53 | "listed 6g 21s-6g 45s" (12 px `sec`), centred on the band, kept within 52..W - 52 |

`band = C.listedBand(db.h[house][tostring(id)], today)` (the base item, all suffixes). Without a band its two elements hide. Without L the ticks hide and the ends span the price and the points.

### 9.4 Left: the reasoning (+150, 400 x 47, 12 px `body`, word wrap, `SetMaxLines(3)`)
The first sentence matching the row, then the tails. `{noun}` = the subclass name in lower case plus the slot noun (`ui.NOUNS`: "plate legs"), or "listings of this item" for other goods.

| Case | Sentence |
|---|---|
| posted | "Posted for 8 h at 7g 98s. The row stays where it was, so the rows below never move." |
| typed price | "Your own price: 114% of fair value, 12th of 16 similar listings. Click a point on the ruler to go back to a suggestion." (no fair value: without the % part) |
| held | "Fair value 2g 86s is under what you paid (4g 00s), so the price is held at break-even, 4g 21s 06c. Listing lower loses money." |
| no price, step 1 | "No fair value yet ({why}). Kept under 3 in 4 of the 5 similar listings: 4g 49s." |
| no price, step 2 | "No fair value yet ({why}): 1s under its cheapest listing at your last scan (4g 50s): 4g 49s. Check this item now for live prices." |
| no price, step 3 | "No fair value and nothing similar listed: set the price yourself. It starts at break-even, 3g 26s 32c." (or "at the vendor price + 1c, 61s 01c") |
| Suggested, capped | "Your usual 8g 73s is above 10 of 12 similar plate legs: kept under the top quarter, at 7g 98s." |
| Suggested, capped at fair | "Your usual 6g 42s is over the top quarter of 14 similar plate bracers, but a cheap market never pushes it below fair: 5g 14s." |
| Suggested, stands | "Your usual 12g 99s (your last sale) is under the top quarter of 3 similar plate legs, so it stands." |
| Suggested, too few | "Only 2 similar listings counted, too few to compare: your usual 12g 99s (your last sale)." |
| Quick | "Quick: 1s under the cheapest similar listing at 80% of fair or more (6g 21s). Sells fastest, makes least." / "Quick: no similar listing is at 80% of fair or more, so Quick is fair value." |
| Fair | "Fair value 6g 99s, Some evidence: 4 similar items, 3 listings." (`QF.fairSources(f)`) |
| Your usual | "Your usual: your last sale, 12g 99s. It would be the 4th cheapest of 5." / "Your usual: 1.25x fair (a default until 10 sales record fair), 8g 73s. It would be the 14th cheapest of 16." |

`{why}` = `QF.fairWhy(f)` without its "No price: " prefix (as UI.lua's `whyWords`). "your last sale" / "1.25x fair, a default" follow `r.usualWhy`.

Tails, appended in this order (Suggested only):
- cheap: " 3 under 3g 49s skipped (likely sniped)."
- rival: ' 1s under the other "of the Defender" at 6g 00s: 5g 99s.'; none (suffix items): ' No other "of the Defender" is listed.'; items without a suffix: " 1s under another listing of this item at 6g 00s: 5g 99s." / nothing.

The Lofty sentence (about 176 characters with its coins) fits 3 lines of 400 px at Friz 12 px; the layout preview checks every sample row.

### 9.5 Left: history and deposit (+199 and +217, 12 px `sec`, one line each, "..." past 400 px, the full line in a tooltip)
- **History**: "Listed per scan day: 6g 21s-6g 45s" (the band; "Not listed in your scans yet" without one), then " · " and the first that applies: "you sold 2 at 12g 99s" (your flips of this key in 14 days: count, newest ask), "another suffix sold at 12g 99s" (a flip of the same base item, other key), "3 sales seen, last 6g 50s" (`QF.scanSalePrices` of the base item), "no sales seen yet". Never called sales unless they are.
- **Deposit**: "Deposit (8 h) 25s 34c, back if sold · break-even 2g 83s 89c" (`table` deposit at the row's duration: `C_AuctionHouse.CalculateItemDeposit(loc, dur, 1)` with the AH open, else `QF.deposit(vendor, dur)`; break-even `exact`, only with a basis; without one " · vendor pays 1g 26s" when a vendor price exists).

### 9.6 Right: Similar listed now (and Check now)
| Offset | Element |
|---|---|
| +8 | "Similar listed now" (14 px gold); **Check now** at the right: secondary, 24 tall, 14 px, width text + 20. Tooltip: "Asks the AH for this type, slot, quality and level range. Sends 1 search." |
| +34 | scope, 12 px `sec`: quality + " " + `{noun}` + ", req. 47-53, " + "any suffix" / "this suffix"; when wider than 296 px the quality word is dropped (the tooltip has the full form) |
| +52 | stepper: quiet 24 x 24 "-" and "+" around "within 3" (14 px white, 62 wide), then 12 px gap and a `UICheckButtonTemplate` (16 px) "Same suffix only" (12 px) |
| +78 to +209 | the list: `makeTable` with no header (`head` 3), 5 rows of 25, wheel scroll |
| +211 | caption, 12 px `sec`, up to 2 lines |

- **Stepper**: the row's level range `S.x[guid]` (session; default `opt.sim`), 0-10. A click changes it and refreshes the row (L, price, rank, ruler); sends nothing. Tooltips "Narrower level range" / "Wider level range".
- **Same suffix only**: per row (`S.same[guid]`, session), filters the list to `same` entries only; the price and rank don't change (they always use all of L). Sends nothing.
- **Other goods** (not gear: the list is the item's own listings): the stepper and Same suffix only are hidden, the scope says "any level", and the empty list says "None of this item was listed at your last scan. Check this item now for live prices."
- **List rows** (25 px): the entry's name (12 px, the row's quality colour; base name from `C_Item.GetItemInfo(id)` plus " " + the suffix name; "Item 12345" until cached), a note right before the price ("same suffix" 12 px gold, "not counted" 12 px `sec` for cheap ones), and the price (14 px, `price` mode, right-aligned in 84 px; `sec` when cheap). Only the name may end in "...". Most expensive first; **"> Yours at this price"** (12 px gold, price gold, fill `gold` at 0.08 with a 2 px gold bar at x 0) goes right after the last entry priced at or above yours, so above-you and below-you read top to bottom and agree with the rank. Row tooltip: "Templar Legplates · Req. 52 · 1g 87s · under half of fair, likely sniped soon: not counted in the suggestion".
- **Empty**: 'Nothing similar was listed at your last scan in req. 47-53. Widen the range or press Check now.'; with Same suffix only: 'None ends in "of the Defender" in req. 47-53, so nothing to undercut.'; without a fresh snapshot: "No scan in the last 3 days: press Scan, or Check now for live prices."
- **Caption**: "From your last scan, 35 min ago: every similar listing, as a buyer sees them." (`ui.ago(QF.now() - snap.t)`); live: "Live, just now: the lowest per item and suffix (all a browse returns)." plus " First 500 only." when the browse was not full; tooltip: "The rank and the ticks use these; the listed-price history stays from your last scan."
- **Check now** = 1 `SendBrowseQuery` (section 13):
  - Refused, nothing sent, with the notice: AH closed ("Open the Auction House"), throttle not ready ("Busy: press again"). Disabled (with the tooltip saying why) for other goods ("Only for armor and weapons: use Check this item now") and for gear whose required level isn't known ("Its required level isn't known yet").
  - The query is `QF.searchQuery(s)` (Sniper.lua, unchanged) for a search-shaped table: `{ text = "", qualities = { row quality }, classes = armor: { 4, { class = 4, sub = sub }, { class = 4, inv = inv } } (Robe counts as Chest: `Core.armorFilters` adds it); weapons: { { class = 2, sub = sub } }, minLevel = req - x, maxLevel = req + x }`.
  - Before sending, `QF.browseTaken()` (Sniper.lua): `st.owned = false`, `st.sellWait = true`, `fire(QF.onDeals)`. Sniper's `onUpdated` begins with `if st.sellWait then st.sellWait = nil; return foreign() end`, and `send()` sets `st.sellWait = nil`. So Snipe never adopts Sell's browse, Load more hides, and the next F6 re-runs Snipe's search from page 1 (one press can never page Sell's query).
  - Sell records `S.check = { guid, x, q = { classes = query.itemClassFilters, qualities = { [quality] = true }, minLevel, maxLevel }, waiting = true }`.
  - `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED` (SellUI's own handler): while `S.check.waiting`, when every row of `C_AuctionHouse.GetBrowseResults()` fits `S.check.q` (`Core.fits` with `QF.factsFor`, as Snipe's check), `S.live[guid]` is stored (5.3) with `full = C_AuctionHouse.HasFullBrowseResults()` and each row's suffix name `QF.db.sfxId[itemSuffix]`, learned first from `GetItemKeyInfo(itemKey).itemName` (`QF.learnSuffix`, as Snipe) so the list names the suffix; otherwise "Replaced by another search: press Check now again". `AUCTION_HOUSE_BROWSE_FAILURE` while waiting: "The search failed: press Check now again". `..._ADDED` is ignored (Sell never pages).

### 9.7 Check this item now = 1 `SendSearchQuery`
`C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(row.id), SORT, true)`: the generic ItemKey (item level 0, suffix 0) returns every suffix's listings (design open check 6). Refused like Check now (AH closed, busy). Results: `ITEM_SEARCH_RESULTS_UPDATED` / `_ADDED` for a key with that itemID, item level 0 and suffix 0 fill `S.liveItem[id]` (5.3); the existing `S.lows` record is kept for every item search (Your auctions, 12.3). Tooltip: "Asks the AH for every live listing of this item (all suffixes). Sends 1 search." plus "Last checked 4 min ago." when it was.

---

## 10. Duration (ledger 182)
- New posts use `opt.sellDur` (1 = 2 h, 2 = 8 h, 3 = 24 h; PostItem's duration index on forever, `DURS` as today), default 2 = **8 h**, set from the top row (7.2) or Options (2b 9). The CVar `auctionHouseDurationDropdown` and Blizzard's own setting are never read or written.
- **Per-row override**: the detail's duration control (9.2) sets `S.dur[guid]` (session) for that row; rows without one follow `opt.sellDur`. A change of the top-row setting does not clear overrides. The row's Post tooltip, the deposit line, the posted placeholder ("Posted 24 h") and the logged post's `dur` and `dep` use the row's duration.

---

## 11. Posting (ledger 183)

### 11.1 The Post button (one per row frame, P13)
Built in the bags table's `t.make(r)`, once per pooled row:
```lua
local pb = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
pb:RegisterForClicks("LeftButtonUp")
pb:SetMotionScriptsWhileDisabled(true)
pb:SetScript("OnClick", postOnClick)
pb:SetScript("PostClick", postPostClick)
```
The one shared OnClick, defined once at file scope, of exactly the proven form (today's line with `self.post` in place of `QF.sell.ready`):
```lua
local function postOnClick(self) local p = self.post; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.PostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end
```
- Tests assert this exact line, the exact line `pb:SetScript("OnClick", postOnClick)`, that each occurs once in SellUI.lua, that `C_AuctionHouse.PostItem(` occurs once, and that each row's Post button gets `OnClick` set exactly once.
- `p.qty` is always 1 (Sell lists single items); the refresh writes it.

### 11.2 What the refresh writes: `pb.post` and the enable rule
For each shown item row, `pb.post` is either nil or the row's prepared table `{ loc, guid, dur, qty = 1, buyout, dep, link, key, name }`, written by every refresh (and by a typed price at once, 9.2). It is set, and the button enabled, only when **all** hold:
- the AH is open; the row is an item row, not posting, not posted;
- no post is unresolved (`S.pend == nil`) and none awaits a confirm (`S.warn == nil`);
- `C_AuctionHouse.IsThrottledMessageSystemReady()`;
- the row has a price (`buyout >= 1`) and `GetMoney() >= dep`;
- `C_AuctionHouse.IsSellItemValid(loc, false)` and `GetItemCommodityStatus(loc) == Enum.ItemCommodityStatus.Item`;
- the slot still holds the row's GUID;
- the item is not the one in Blizzard's own Sell tab slot: `AuctionHouseFrame.ItemSellFrame:GetItem()` (read only, each step nil-safe, only at the AH) is not this row's `bag` and `slot`. Blizzard keeps the location it was given (`SetItem`) and never watches the bags, so that item posted or moved from here leaves Blizzard's slot erroring on hover (ledger 189). Checked on every paint (refresh, `BAG_UPDATE_DELAYED`, `CURSOR_CHANGED`, the page's show, the 1 s ticker).

Otherwise `pb.post = nil` and the button is disabled with its reason as the tooltip: "Open the Auction House", "Waiting for the last post to be confirmed", "Busy: the Auction House needs a moment", "Enter a price", "Not enough gold for the 25s 34c deposit", "Blizzard won't take this item", "In Blizzard's Sell tab: post it there, or take it out". Enabling a button sends nothing. The refresh runs again on `AUCTION_HOUSE_THROTTLED_SYSTEM_READY` and on the 1 s ticker (gold, throttle), as Buy's does.

### 11.3 PostClick (one shared function)
Open check 12 (design 11) asks whether the item is still in its slot while PostClick runs; it is not confirmed yet, so phase 3 takes the path that is right **either way**:
```lua
local function postPostClick(self)
  local p = self.post
  local warn, err = S.warnAt == GetTime(), S.errAt == GetTime()
  S.warnAt, S.errAt = nil, nil
  if not p then return end                     -- OnClick read nil: it made no call
  disableAllPost()                             -- every row's Post, before any guard
  local here = p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid
  S.trace = { here = here, at = GetTime() }    -- /qf stats (11.8)
  if not here and inBags(p.guid) then          -- moved before the click: OnClick made no call
    return notice("It moved in your bags: click Post again")
  end
  if err then return notice("The post failed: see Blizzard's message") end
  S.pend = copy of p, plus { at = GetTime(), row = p.guid }
  if warn then warned() else S.pend.tok = timeout(5, giveUp) end
  refresh()
end
```
- `disableAllPost()` sets every row's `pb.post = nil` and disables it; it changes no other state. A notice return re-enables them through the refresh (11.2).
- `inBags(guid)`: true when any slot of bags 0-4 holds that GUID (pure reads). The guard passing means OnClick's identical guard passed and called PostItem; the guard failing with the GUID elsewhere in the bags means the item moved before the click and no call was made; failing with the GUID nowhere means the call took it.
- `S.warnAt` / `S.errAt` are set by `AUCTION_HOUSE_POST_WARNING` and by an error event (`AUCTION_HOUSE_SHOW_ERROR`, `AUCTION_HOUSE_POST_ERROR`, `UI_ERROR_MESSAGE`) that fires while no post is pending: during our own OnClick's call, before its PostClick in the same frame (today's rule).
- The row of `S.pend` shows "Posting..." (8.2); every other Post is disabled with "Waiting for the last post to be confirmed".

### 11.4 Resolving: CREATED, errors, the 5 s timeout
**At most one unresolved post.** `S.pend` is it; `S.late` is a list of posts released without a CREATED (timed out, errored, the AH closed), each kept 60 s in case a late CREATED is theirs.

`Data.lua`'s handler is the only CREATED listener that books:
```lua
function ev.AUCTION_HOUSE_AUCTION_CREATED(auctionID)
  local e = QF.claimPost and QF.claimPost(auctionID) or {}
  e.e, e.id = "post", auctionID
  QF.logEvent(e)
end
```
`QF.pendingPost` is deleted (writer and reader). A post from Blizzard's own Sell tab claims nothing and is logged as `{ e = "post", id }`, filled from `OWNED_AUCTIONS_UPDATED` as today.

`QF.claimPost(auctionID)` (SellUI.lua) decides which post a CREATED belongs to, never by order alone:
1. Drop `S.late` entries older than 60 s.
2. Candidates: `S.pend` when it is not waiting for a confirm (`S.warn == nil`), plus every `S.late` entry.
3. No candidate: return nil (not ours).
4. Only `S.pend`: it is the one unresolved post, so the CREATED is its (no bag read needed).
5. Otherwise the CREATED belongs to the oldest candidate whose GUID is in no bag slot (`not inBags(guid)`: its item has left, so its post went through). None has left: return nil (the post is logged unfilled and filled from the owned auctions after a Refresh, with the server's own item and price).
6. One item makes one auction: when `S.pend` (not waiting for a confirm) or a newer `S.late` entry has the claimed GUID, the newest of them is the claimed post (a retry after a failure, at the retry's price), and every other post of that GUID is dropped from `S.late` and from `S.pend` / `S.warn` (its timer cancelled). So a failed post retried on the same item never stays behind to claim a later post's CREATED.
7. The claimed post: removed from `S.pend` / `S.late` (its timer cancelled), `S.posted[guid]` set (4.4), `S.trace.gone = not inBags(guid)` and `S.trace.after = GetTime() - at`, and the entry returned: `{ link, key, name, amt = buyout, dep, dur, qty = 1 }` (`QF.logEvent` adds `fair` and `fairEv`, 2a section 8). The page refreshes (Post buttons re-enable under 11.2).

**Release without a CREATED** (`S.pend` moves to `S.late` and `S.released`, the buttons re-enable through 11.2, the notice shows; a released post whose item has left keeps its row as a placeholder, 4.4):
| Event (while `S.pend` exists) | Notice |
|---|---|
| 5 s timeout (`giveUp`) | "No answer from the server: check Your auctions" |
| `AUCTION_HOUSE_SHOW_ERROR`, `AUCTION_HOUSE_POST_ERROR`, `UI_ERROR_MESSAGE` (any message) | "The post failed: see Blizzard's message" |
| the AH closes | none (the page hides with a docked panel) |
| `AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED` | nothing changes (it concerns searches) |

An unrelated `UI_ERROR_MESSAGE` can release a post that then succeeds; its late CREATED is claimed by step 5, so it is still booked as the right item. CREATED normally arrives in 0.1-0.3 s, so clicking down the list gives about 2 posts a second.

### 11.5 Rows stay in place; double-click safety
- A posted row becomes a placeholder in the same position (4.4); the posting row keeps its frame while unresolved; the list never re-sorts on its own (4.4).
- **Double-click**: the first click posts row k and its PostClick disables every Post in the same frame, so the second click hits a disabled button (nothing). If CREATED arrives before the second click, row k is a placeholder with no Post button and has not moved, so the second click lands on row k (it selects it; nothing sent). The next row's Post is never under that click. The release paths (an error, the 5 s timeout) keep this: a released post whose item has left is still a placeholder in its own row (4.4), so a click after it lands on that row, never on the next row moved up.

### 11.6 POST_WARNING and Confirm post
- `AUCTION_HOUSE_POST_WARNING` while `S.pend` (or during the call: `S.warnAt`, 11.3): `S.warn = S.pend` (the same table: `loc, guid, dur, qty, buyout`), the 5 s timer is replaced by a 60 s one ("Not confirmed: post it again to list it", the post is dropped, not kept in `S.late`: no auction exists without a confirm), and the notice bar shows the Confirm prompt (7.4). Never an automatic confirm.
- **Confirm post** keeps its OnClick line byte for byte (section 1). Its PostClick: `if not S.warn then return end`; `S.warn = nil`; a new 5 s timer (`giveUp`); refresh. The post stays the unresolved one until Confirm's CREATED (claimed by 11.4 step 4) or that timeout.
- The Confirm button: `UIPanelButtonTemplate`, no name, `LeftButtonUp`, 120 x 26 in the notice bar, label "Confirm post", tooltip "Posts it as Blizzard asked. AH action: 1 auction."; created once; hidden except during a warning.

### 11.7 There is no Post all
One click is one auction. Enter in the price boxes never posts (9.2).

### 11.8 `/qf stats` (Data.lua, one new line, session memory)
"last Sell post: in its slot after the click: yes · gone from the bags at CREATED: yes · CREATED after 0.21 s" from `QF.sell.trace` ("no" where false; "-" for a part not known yet), or "last Sell post: none this session". It answers open check 12 and whether the bags have updated by CREATED, with no request.

---

## 12. Your auctions (ledger 184; the Your auctions mockup)

### 12.1 Layout (panel coordinates)
| y | Region |
|---|---|
| 72-104 | the top row (7.2), "Your auctions" chosen |
| 108-138 | quiet **Refresh** 96 x 28 at x 12; secondary **Check next** 132 x 30 8 px after it; 12 px `sec` "Checked 6 of 22" 8 px after; the status text (12 px `sec`, `warn` for problems) right-aligned to x 748 |
| 140-549 | the table: header 26 + **10 rows of 38** (+3) |
| 556-606 | the detail strip: an inset 736 x 50 |

### 12.2 Columns (rows 730 wide)
| Column | x | Width | Header | Line 1 (+4) | Line 2 (+21) |
|---|---|---|---|---|---|
| icon | 0 | 40 | - | the 30 px icon | |
| Item | 40 | 290 | Item | name, 14 px quality colour, at most 286 px | meta (12.4) |
| Your price | 330 | 92 | Your price | `price` money, 14 px white (`sec` when sold or cancelled), right-aligned 6 px in | time left, 12 px `sec`: "19 h left", "40 min left" (`ceil`), "sold", "-" |
| Lowest now | 422 | 92 | Lowest now | the cheapest other listing, 14 px `body`; "none" (no other listing); "-" (not checked) | 12 px `sec` "4 min ago" / "just now"; "not checked"; **"next to check"** (12 px gold) on the auction Check next will check |
| Status | 514 | 98 | Status | the chip, 18 tall at +3 (12.3) | Undercut only: "by 50s" (12 px `warn`, `table` money) |
| Cancel (cost) | 612 | 106 | Cancel (cost) | the Cancel button, centred vertically, right edge at x 716 (12.6) | |
| scroll track | 720 | 10 | | | |

Header tooltips: Item "Your auctions as the Auction House lists them, cheapest first. Rows never re-sort."; Your price "Your buyout and the time it has left."; Lowest now "The cheapest other listing of this item (same item level and suffix) seen in an item search in the last 15 min, yours left out."; Status "Lowest, Undercut, Sold or Not checked."; Cancel (cost) "What Blizzard charges to cancel each one."

- **Order**: as `C_AuctionHouse.GetOwnedAuctions()` returns them after `QueryOwnedAuctions(OWN_SORT)` (price ascending, today's sort). The list is never re-sorted locally; a Check next only changes cells.
- **Row click** selects it (sends nothing); hover shows Blizzard's tooltip for its link (as today).
- **Empty**: before any read with the AH open "Press Refresh to list your auctions (1 request), or open Blizzard's Auctions tab."; away from the AH "Open the Auction House and press Refresh."; after a read with none "No auctions up."

### 12.3 Status (`S.statusOf`, unchanged rule) and the chip
`statusOf(a)` stays: `sold` (status Sold), else `lowest` / `undercut` against `S.lows[itemKeyString]` when it is under 15 min old (`yours <= low` or no other listing: lowest), else `unchecked`; plus `cancelled` for an auction cancelled this visit (12.6). The chip (built once per row: `ui.fill`, `ui.edge`, a 10 px check texture, 12 px text; padding 6; recoloured per refresh):

| Status | Text | Fill / edge / text | Check | Tooltip |
|---|---|---|---|---|
| lowest | "Lowest" | `1e1b18` / `ffd100` / `ffd100` | yes | "Yours is the cheapest: the next other listing is 5g 25s." / "No other listing of this item." |
| undercut | "Undercut" | `2a1a00` / `6b4a00` / `ffb84a` | no | "Another listing is 50s cheaper." |
| sold | "Sold" | `0f2207` / `2d5a1a` / `8fe36f` | yes | "Sold: the gold comes by mail." |
| unchecked | "Not checked" | `1e1b18` / `4d4842` / `c2bcb2` | no | "Not checked in the last 15 min: Check next." |
| cancelled | "Cancelled" | `1e1b18` / `4d4842` / `e6e0d6` | no | "Cancelled this visit; Refresh drops it from the list." |

### 12.4 Meta line and the relist rule
- Default: slot · "paid 92s 88c" (the oldest posted lot of that name in the ledger; "farmed"; nothing without one) · "posted once" / "posted 4×" (`lot.posts`).
- **Undercut** (amber): "Relisting doesn't pay: 1s gap, 20s fees" / "Relisting pays: 50s gap, 10s fees", from `Core.relistLoses(yours, low, cut, cancelCost, deposit)` (unchanged): relisting **at the lowest** (equal prices sell newest first) pays only when `(yours - low) x (1 - cut)` is at least the fees; fees = `C_AuctionHouse.GetCancelCost(auctionID)` + a new deposit at **`opt.sellDur`** (`QF.deposit(vendor, opt.sellDur)`; was 24 h).
- Sold: "Sold for 4g 48s · mail in about 1 h". Cancelled: "Cancelled: it comes back by mail".

### 12.5 Refresh, Check next, the detail strip
- **Refresh** = 1 `QueryOwnedAuctions(OWN_SORT)`; refused with the status "Open the Auction House" / "Busy: press again". Tooltip "Asks the Auction House for your auctions. Sends 1 request." `OWNED_AUCTIONS_UPDATED` (ours or Blizzard's Auctions tab) replaces `S.owned`, clears `S.cancelled`, fires `S.onOwned` (IdeasUI), and, when the list's auction IDs changed, disarms every Cancel for 1 s (12.6).
- **Check next** = 1 `SendSearchQuery(a.itemKey, SORT, true)` for the next auction of the checkable list: active (not sold, not cancelled), with a buyout, one per ItemKey, not a commodity (today's `checkList`). Next = the first in list order with no check in the last 15 min; when all are fresh, the oldest check. Refused while closed or busy. Label always "Check next"; tooltip "Checks <name>. Sends 1 search."; disabled with "Every auction was checked in the last 15 min." only when the list is empty. The caption "Checked k of N" counts the checkable auctions with a fresh check.
- **Detail strip** (inset at y 556): +6 the selected auction's name (14 px quality, at most 300 px) and, after it, 12 px `sec` "· Shoulder · paid 92s 88c · posted once · 19 h left"; +27 one sentence, 12 px (`warn` when relisting doesn't pay, else `body`), at most 716 px:
  - undercut, doesn't pay: "Undercut by 1s: relisting at 3g 98s costs 20s in fees, more than the 1s gap. Not worth it."
  - undercut, pays: "Undercut by 50s: relisting at 4g 49s costs 10s in fees, less than the 50s gap. Worth relisting: Cancel, then post it from In your bags."
  - lowest: "Yours is the cheapest listing of this item; the next one is 5g 25s (checked just now)." / "No other listing of this item (checked 2 min ago). Yours is the one buyers see."
  - unchecked: "Not checked in the last 15 min. Check next checks your auctions one at a time, never-checked first (1 search each)."
  - sold: "Sold for 4g 48s. The gold comes by mail in about an hour; the Ledger books it when you read the mail."
  - cancelled: "Cancelled. It comes back by mail; post it again from In your bags. Refresh drops it from this list."
  - none selected: "Click an auction to see whether relisting pays."
- Nothing is queried when the tab or this view opens.

### 12.6 Cancel (P13; the label fix)
- Built once per row in the auctions table's `t.make(r)`: today's block, with only the size, font and anchor lines changed. The `OnClick` line stays byte for byte; PostClick as today (`S.cancel = { auctionID, cost, name, link }`, status "Cancelling...", the 10 s timeout "No answer to the cancel: Refresh to check", refresh), except that `self:Disable()` becomes the refresh disabling every Cancel while `S.cancel` is set.
- **Label and width** (the 2b flaw, "Cancel 6g 20s 00c" about 122 px in a 110 px button): the label is "Cancel " .. `QF.money(cost, "table")` without a zero copper ("Cancel 5s"; no copper at 1g and over), or "Cancel" when the cost is 0; the button's fonts are the 12 px objects (`GameFontNormal` / `GameFontHighlight` / `GameFontDisable`); its width is `max(72, label width + 20)`, at most 106; 28 tall. "Cancel 1g 20s" is about 105 px. While its cancel is in flight the label is "Cancelling...".
- Shown on every active row (not sold, not cancelled). `b.auctionID` is set only when it may be clicked: AH open, no cancel in flight, not disarmed, `C_AuctionHouse.CanCancelAuction(id)`, `GetMoney() >= cost`; otherwise nil and disabled, with the tooltip "Open the Auction House" / "Waiting for the last cancel" / "Off for 1 s after a cancel, so a double-click cannot cancel the next one" / "Blizzard won't cancel this one" / "Not enough gold to cancel (20s)". Enabled tooltip: "Cancels this one auction for 20s; the item comes back by mail. AH action: 1 cancel."
- `AUCTION_CANCELED(auctionID)` for our pending ID: logs the `fee` as today; marks `S.cancelled[auctionID]` (the row **stays in place**, alpha 0.6, chip Cancelled, no button) instead of removing it from `S.owned`; status "Cancelled <link>: it comes back by mail"; then the **1 s disarm** of every Cancel (today's `cancelTok` timer). The row leaves the list at the next owned-auctions read.

---

## 13. Every click and what it sends (phase 3)

| Where | Control | Sends |
|---|---|---|
| Sell | view switch, Hide / Show details, New posts last, Suggest, Sort, row click, List at box, price boxes (typing, Enter, Tab), the row's duration, ruler points, stepper, Same suffix only, list scrolling | nothing |
| Sell | opening the tab or a view | nothing |
| Sell | **Check now** | 1 `SendBrowseQuery` (class, subclass, slot, quality, required level +-X) |
| Sell | **Check this item now** | 1 `SendSearchQuery` (the generic ItemKey of the item: every suffix) |
| Sell | **Post** (per row; enabled only with no unresolved post) | 1 `PostItem`, quantity 1 (P13) |
| Sell | **Confirm post** | 1 `ConfirmPostItem` (P13) |
| Sell > Your auctions | Refresh | 1 `QueryOwnedAuctions` |
| Sell > Your auctions | Check next | 1 `SendSearchQuery` |
| Sell > Your auctions | **Cancel** (per row) | 1 `CancelAuction` (P13, 1 s disarm) |
| everything else | unchanged from phase 2b | unchanged |

Events only read data, set state and enable buttons: `BAG_UPDATE_DELAYED`, `AUCTION_HOUSE_AUCTION_CREATED` (Data.lua, via `QF.claimPost`), `AUCTION_HOUSE_POST_WARNING`, `AUCTION_HOUSE_POST_ERROR`, `AUCTION_HOUSE_SHOW_ERROR`, `UI_ERROR_MESSAGE`, `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`, `AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED`, `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED`, `AUCTION_HOUSE_BROWSE_FAILURE`, `ITEM_SEARCH_RESULTS_UPDATED` / `_ADDED`, `OWNED_AUCTIONS_UPDATED`, `AUCTION_CANCELED`, `GET_ITEM_INFO_RECEIVED` (refresh while visible), `CURSOR_CHANGED` (repaint: Blizzard's Sell slot, 11.2). Timers (5 s post, 60 s confirm, 10 s cancel, 1 s disarm, 8 s notice) only change state and text.

---

## 14. Own cancels are not sales (ledger 185)

Today the pairing's `mine(c, id)` holds your open post asks and the asks of your sales in the last 14 days. A post you cancel stops being "open" when the cancel mail is read (the Ledger's `cancel` event unposts the lot), so at the next scan its vanished listing can count as a sale (the phase 2a gap).

- **`L.replay`**: on a `cancel` event that finds a posted lot with an ask, before clearing it, append `{ key = lot.key, ask = lot.ask, t = ev.t }` to `cancels`; return it as `r.cancels`. (`fee` entries from AUCTION_CANCELED don't unpost the lot, so until the mail arrives the ask is still an open ask: covered.)
- **`QF.ledger()`**: `r.cancels[itemID]` = the list of `{ ask, t }` (by `Core.itemIDFromKey(key)`).
- **`QF.ctx()`**: adds `cancels = led and led.cancels or NONE`.
- **Scan.lua** `mine(c, id, since)`: the open asks, the sales' asks, then every cancelled ask of that item with `t >= since`, where `since = s.old.t` (the old snapshot's scan time). `commitKey` passes it. A cancel read before the old scan is not added (its listing was not in the old snapshot).
- Expired listings need nothing: they sat in the Short band, which never counts as sold (2a 5.4).

---

## 15. Saved data
- New `opt` key `sellDetails = true` (Hide / Show details), added to `defaults()`; `fill` adds it to old files. `opt.sellDur` (2b) is unchanged.
- Log `post` entries are as before (with `fair`, `fairEv`); nothing new is saved per row. Session memory only: `S.view`, `S.mode`, `S.rowMode`, `S.custom`, `S.dur`, `S.x`, `S.same`, `S.sel`, `S.order`, `S.posted`, `S.pend`, `S.late`, `S.released`, `S.warn`, `S.live`, `S.liveItem`, `S.check`, `S.cancelled`, `S.trace`.
- No table grows; the saved file is unchanged in size.

---

## 16. Layout preview (`tests/layout_preview.lua`)

### 16.1 Sample data (the Sell mockup's and the Your auctions mockup's)
- **Items** (new preview ids, all Uncommon plate, class 4 sub 4, with `db.items` facts: slot, required level, item level, vendor): the nine bag rows of the Sell mockup (Lofty Legguards of the Defender req. 50 ilvl 55; Commander's Leggings of the Champion 57; Emerald Breastplate of the Defender 55; Glorious Shoulder Pads of the Defender 52; Hyperion Gauntlets of the Knight 55; Hyperion Vambraces of the Champion 55; Iron Ore x35 (stackable); Revenant Boots of the Champion 45; Overlord's Legplates of the Champion 45) and their similar items (Templar Legplates 52, Revenant Leggings 47, Heavy Lamellar Leggings 49, High Chief's Legguards 49, Revenant Chestplate 54, Bloodforged Chestpiece 52, Heavy Lamellar Pauldrons 49, Revenant Shoulders 49, High Chief's Pauldrons 50, Commander's Vambraces 54, Overlord's Greaves 46).
- **Snapshot**: `db.snap.F` (fresh, 35 min old) holding exactly the mockup's listing prices per item and suffix group (6.4's table and the mockup's lists); `db.h` records giving each bag item its band (Lofty 62,100 / 64,500 on two days); `QF.market` / fair values as 6.4 (Lofty 6g 99s Some; Hyperion Gauntlets none).
- **Ledger**: the nine lots with the mockup's paid prices; one sold flip of Commander's Leggings of the Champion at 12g 99s (its last sale); a posted placeholder for Commander's Leggings (posted 8 h at 12g 99s).
- **Your auctions**: the mockup's 23 owned auctions (prices, time left, one Sold), `S.lows` for its 6 checked ones (Revenant Girdle lowest, Overlord's Spaulders undercut by 1s, Revenant Shoulders by 50s, Glorious Shoulder Pads and Commander's Leggings no other listing, Commander's Helm undercut by 3g 49s), cancel costs and vendor prices so the fees read as the mockup's.

### 16.2 States (each rendered to `<state>.svg`)
`sell_bags` (the Sell mockup: Lofty selected, details shown), `sell_hidden` (details hidden, 11 rows), `sell_posting` (a row Posting..., every other Post greyed), `sell_confirm` (the notice bar with Confirm post), `sell_notice` (the "No answer from the server" bar), `sell_held` (Glorious selected), `sell_noprice` (Hyperion Gauntlets selected, step 2), `sell_step3` (an item with nothing similar: gold outlines), `sell_quick` (Quick chosen for every row), `sell_typed` (a typed price below break-even), `sell_live` (after Check now: live caption, "First 500 only."), `sell_same` (Same suffix only, none listed), `sell_blizzard` (the Emerald Breastplate in Blizzard's own Sell slot: its Post off, its line says why), `sell_stack` (Iron Ore selected), `sell_profit` (Sort: Most profit), `sell_closed` (floating away from the AH: Post, Check now and Check this item now disabled), `sell_empty` (no items), `auctions` (the Your auctions mockup: Overlord's Spaulders selected), `auctions_cancel` (a cancel in flight: "Cancelling...", every Cancel greyed), `auctions_cancelled` (the row greyed in place, the disarm), `auctions_none` (before any read). The re-hosted states `sell_item` and `sell_below` are deleted; `sell_confirm` is redrawn for v2 as above.

### 16.3 Lint acceptance
- Every state: **0 issues** except kind-3 "outside" lines whose path starts with `panel>tabBar` (as 2b). The accepted Sell Cancel kind-2 line ("Cancel 6g 20s 00c" in its 110 px button) **must be gone**, and the tool's note about it is deleted.
- Kind 5 ("outside inset") clean in every state: the detail's columns, the similar list, the ruler, the notice bar, both tables and the auctions strip.
- No mock note "addon wrote global" or "addon used AuctionHouseFrame:".
- The SVGs are looked at against the two mockups: the same regions at the same y, nothing cut, the reasoning in at most 3 lines, every money string whole.

---

## 17. Tests and acceptance (ledger 186)

### 17.1 core_test / ledger_test (pure; `tests/run.lua`)
- `C.ordinal` (the cases of 6.1), `C.rankText` (None similar, Cheapest of 3, Top of 5, 12th of 16).
- `C.sellRank`: Lofty 12 / 16 / 18,700; ties (yours before equals); an empty L.
- `C.sellMarkup`: 9 flips give the default; 10 give their median (odd and even counts, 2 decimals); flips without `fair` or `ask` are skipped; `fair` 0 is skipped.
- `C.sellUsual`: last sale first; markup x fair floored to the silver (69,900 x 1.25 = 87,300); nil without both.
- `C.sellPrice`: every row of 6.4 exactly (price, cheap, cap, rival, quick, step, held, floor) and the further cases listed under it.
- `C.sellChoices`: points floored at break-even; Quick and Fair absent without a fair value; Your usual absent without a last sale or a fair value.
- `C.listedBand`: Lofty's two days give 62,100 / 64,500; days 7 or more back ignored; nil without points.
- `C.sellRuler`: the Lofty positions of 9.3 exactly; the dedupe and its kind priority; equal ends widened by 5,000; X clamped to 0..W.
- `L.replay`: a flip carries the fair of its last post; `r.cancels` gets `{ key, ask, t }` from a cancel of a posted lot (none from a `fee`, none from a cancel with no posted lot).
- Deleted with their code: the `suggestBuyout` and `suggestDuration` tests.

### 17.2 glue_sell_test (rewritten for v2 Sell; the mock world of today's file)
The mock's server: `PostItem` records the call; a scheduled CREATED (`advance(0.2)`) first removes the item from its slot, then fires `AUCTION_HOUSE_AUCTION_CREATED` with a new auction ID; `IsThrottledMessageSystemReady` is a switch; `UI_ERROR_MESSAGE` and the AH errors can be fired at any moment.

**Acceptance (design 7, phase 3):**
1. **6 posts in 6 clicks**: six item rows; for k = 1..6, click row k's Post, `advance(0.2)` (CREATED), throttle ready: exactly 6 `PostItem` calls, each with row k's location, duration 2, quantity 1 and its shown price; 6 log `post` entries whose `name`, `key`, `amt`, `dep` and `dur` are row k's; each row k is a placeholder "Posted 8 h" in its own position; the item shown in row k+1 never changes because of row k's post.
2. **UI_ERROR_MESSAGE during post 2**: after post 2's PostClick, fire `UI_ERROR_MESSAGE`: post 2 is released (notice), nothing logged; post 3 is clicked and its CREATED books item 3. (a) The error was real (no CREATED for 2): item 2 is never booked and stays an item row. (b) It was unrelated and post 2's CREATED comes after post 3's: it books item 2, not 3.
3. **CREATED after the 5 s timeout**: post 2 gets no CREATED in 5 s (notice "No answer..."); post 3 is clicked; post 2's CREATED then arrives (item 2 removed first): it books item 2; post 3's CREATED books item 3. A late CREATED while both items are still in the bags books nothing as ours (logged unfilled).
4. **A click while a post is unresolved does nothing**: while `S.pend`, every Post is disabled and has `post == nil`; calling `postOnClick` with any row's button makes no call; `ConfirmPostItem` and `PostItem` counts unchanged.
5. **Every bag row has a price**, including no-price items: fallback steps 1, 2 and 3 each through the glue (meta words, outline on step 3, price = the floor).
6. **The Lofty sample row's rank and from match every similar listing**: "12th of 16" / "from 1g 87s" on the mockup's snapshot, and "Cheapest of 3" / "from 4g 50s" for Hyperion Gauntlets.
7. **A double-click never posts the next row**: two clicks on row 1's Post in one frame give one `PostItem`; after CREATED, a click at row 1's position hits row 1 (a placeholder: no Post) and sends nothing; row 2 stays unposted.
8. **No request on selection or tab open**: showing the tab, switching views, row clicks, the List at box, ruler points, stepper, Same suffix only, Suggest, Sort, Hide details, the durations, typing and Enter send no `SendBrowseQuery`, `SendSearchQuery`, `QueryOwnedAuctions`, `PostItem` or `CancelAuction`.
9. **Restricted lines**: the `postOnClick` line and `pb:SetScript("OnClick", postOnClick)` exact and once in SellUI.lua; the Confirm and Cancel lines byte for byte; `PostItem(`, `ConfirmPostItem(` and `CancelAuction(` once each; no `pcall`, `securecall`, `HookScript`, `PreClick`, `OnMouseDown`, `OnMouseUp`, `hooksecurefunc` or `AuctionHouseFrame` in SellUI.lua; every Post (11 rows), Confirm and Cancel (10 rows) button is a `UIPanelButtonTemplate` Button with no name, `LeftButtonUp` only, only `OnClick` / `PostClick` scripts, `OnClick` set exactly once each.

**More:**
- Bag scan: bound hidden; `IsSellItemValid` false hidden at the AH; stackCount 35, a stack size above 1 and a commodity each give the greyed stackable row with no price and no Post; bag order; lots matched by name and link key, oldest first; a lot of another link key not matched; `BAG_UPDATE_DELAYED` rebuilds only while visible; selection, typed price, mode, duration and range follow the GUID across a move.
- Rows stay in place: a placeholder keeps its index across `BAG_UPDATE_DELAYED` and a new item in its slot (which lists after it); Most profit keeps its order across a refresh and a typed price; the placeholders clear when the page hides.
- PostClick paths: `post == nil` books nothing and disables nothing; the item moved (GUID elsewhere) gives the notice and no pending post; an error during the call (`errAt`) gives the notice; a warning during the call goes straight to Confirm; `disableAllPost` runs before the guard (a mutant moving it after the guard fails the moved-item case).
- Claim rule: a single pending post is claimed with its item still in the bags; with a late post, only an item that left is claimed, oldest first; a Blizzard-tab post (no pending, no late) is logged unfilled; late entries expire after 60 s.
- Enable rule: each condition of 11.2 alone disables Post with its tooltip; `AUCTION_HOUSE_THROTTLED_SYSTEM_READY` re-enables at once.
- POST_WARNING: the bar and its words; Confirm's single `ConfirmPostItem` with the pending post's arguments; the 60 s timeout drops the post; Confirm's CREATED books it; no automatic confirm.
- Prices on screen: List at, Among similar (14 / 12 px rule), You make with sunk deposits, the meta lines and their drop order, every reasoning sentence of 9.4, history and deposit lines, the four ruler points and their clicks.
- Check now: one `SendBrowseQuery` with the class / sub / slot (Robe with Chest) / quality / level range of the row; none closed or busy; disabled for other goods and unknown levels; the live set replaces L (rank and caption) only for that row and range and for 15 min; a foreign browse is refused with the notice; `QF.browseTaken` sets Snipe's `owned = false` and `sellWait`, so the next F6 sends `SendBrowseQuery` (not `RequestMoreBrowseResults`) and Snipe judges nothing from Sell's rows.
- Check this item now: one `SendSearchQuery` with `MakeItemKey(id)`; its results replace the base item's entries in L (same-suffix and fallback step 2 change accordingly).
- Your auctions: every status and chip; the relist words with the fees at `opt.sellDur`; Refresh's single query; Check next's order, its "next to check" cue and "Checked k of N"; the detail strip sentences; nothing queried on opening; Cancel's label and width (the 72 minimum, "Cancel 1g 20s" under 106), its single call, the row staying in place greyed, the 1 s disarm after AUCTION_CANCELED and after an owned list whose IDs changed; another auction's AUCTION_CANCELED does nothing.
- `QF.showSell` selects and scrolls to the row in bag order; a missing name gives the notice; no request.
- Frames once: no frame, font string or texture is created by any refresh, view switch, Hide / Show details, selection, ruler fill, list fill, notice, Confirm, post, claim, cancel or Check.

### 17.3 glue_data_scan_test
- The two `QF.pendingPost` tests become `QF.claimPost` tests: a claimed entry is logged with its data and `fair`; no claim logs `{ e = "post", id }`, filled from `OWNED_AUCTIONS_UPDATED` as before.
- **Own cancels (185)**: an old snapshot holding your listing at 39,900 (band 3), a cancel mail read between the scans, a new scan without it: no sale is stored; the same without the cancel entry (the listing not yours) stores one; a cancel read before the old scan does not shield a stranger's vanished listing at that price.
- `/qf stats`: the new line in its three forms.

### 17.4 glue_sniper_ui_test, glue_integration_test, glue_ledger_ui_test, ideas_test
- Sniper: Sell's Check now while Snipe owns an incomplete browse: Load more hides, F6 re-runs the search from page 1, and Sell's rows are not judged.
- Integration audit unchanged and passing (no `AuctionHouseFrame:` in addon files, no hooks, only allowed globals, one `PlaceBid`, one `PostItem`, one `ConfirmPostItem`, one `CancelAuction`, no API wrapped), extended: every control of section 13 is clicked once in the mock world and the request count per click matches the table.
- Ledger UI: "Sell >" still calls `QF.showSell(name)` (unchanged). Ideas: unchanged (its owned-auction status still read from `S.statusOf`).

### 17.5 Mutations (each must make a test fail; list the results in the verification)
1. Cheap test `<=` instead of `<` at fair / 2; the cheap skip removed (S = L); cheap listings left out of the rank.
2. p75 by floor instead of ceil; the cap without the 1s; `max(fair, ...)` dropped (a cheap market pushes below fair); `#S < 3` changed to `<= 3`.
3. The rival from any suffix; the 80% bound dropped; a rival above the target counted.
4. The floor without `sunk`; the floor skipped on a ruler point; copper rounded down without copper support.
5. The markup default used at 10 flips; the ratio inverted (fair / ask); another suffix's last sale used for Your usual.
6. Fallback step 1 over base listings only; step 2 skipped; step 3 without the + 1c.
7. Rank: n without yours; ties ranked after yours.
8. PostClick: `disableAllPost` after the guard; the moved-item test dropped (a moved item books a pending post); the claim by order when `S.late` is not empty; the 5 s release removed; release without `S.late`; `THROTTLED_SYSTEM_READY` ignored.
9. A posted row dropped on `BAG_UPDATE_DELAYED` (the rows below slide up); Most profit re-sorting on every refresh.
10. Check now sending while busy or twice; `sellWait` ignored by Sniper (Snipe adopts the Sell browse).
11. Cancel: the row removed on AUCTION_CANCELED; the 1 s disarm dropped; the label in `exact` money (copper at 1g and over).
12. Own cancels: `mine` without cancels (a cancel counted as a sale); cancels before `old.t` included.
13. The relist deposit at 24 h instead of `opt.sellDur`.
14. A request on row select or tab open (any of the five calls).

### 17.6 Acceptance and verification (186, V27)
- **Suites**: all green: `lua5.1 tests/run.lua` and every `lua5.1 tests/glue_*_test.lua` (368 tests today; retired ones deleted, not skipped); `luac5.1 -p` on every `.lua` under `QuickFlips/` and `tests/`.
- **Layout preview**: as 16.3.
- **`git diff`**: Buy's line unchanged; the Confirm and Cancel lines unchanged; the per-row Post line as 11.1.
- **Hygiene**: no tool attribution, scratch path or player name in any changed file.
- **V27**: a fresh-eyes verifier who has read only this spec, the two mockups and the code checks each ledger item 177-187 against the code, the tests and the preview SVGs; re-runs every suite and the preview; reads the diff of the restricted lines; re-checks three names of section 19 on the forever branch; looks at every SVG for clipping. The verdict and findings go in the ledger.

---

## 18. In-game checklist: content for `docs/V2_PHASE3_TEST.md` (ledger 187)

Write it in the style of `docs/V2_PHASE2B_TEST.md`: an opening paragraph, "Before you start", a numbered table (# / Where / Do this / Looks right if), notes, "When you're done". The content:

**Opening**: "The Sell tab is rebuilt. It lists every sellable item in your bags with a price already filled in, shows where that price ranks among similar listings, explains it, and posts each item with one click on its own row. Your auctions moved to a second view in the same tab, with clearer statuses and Cancel buttons that show their cost."

**Before you start**: `/console scriptErrors 1`; the Next key is written as **F6**; screenshots with Print Screen; have 3 or 4 gear items you are happy to list at the suggested price, plus one stack (ore, cloth). Every step sends nothing except the click it names.

| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | at the AH | Open the AH, click the **Sell** tab (nothing sent) | "In your bags N" lists every sellable item in bag order; soulbound items are missing; a stack is greyed "Stackable: sell it in Blizzard's Sell tab"; each gear row shows a List at price, "Nth of M · from ..." and You make; the first gear row is selected with the ruler, the reasoning and Similar listed now below. **Screenshot 1** (compare with the Sell mockup) |
| 2 | Sell | Click a few rows (nothing sent); on one, click the Quick, Fair and Your usual points on the ruler, then Suggested; click **-** and **+** next to "within 3"; tick "Same suffix only" | the price, rank and reasoning change with each; nothing is sent (no "Busy" or search activity) |
| 3 | Sell | Click **Hide details**, then **Show details** (nothing sent) | about 11 rows show while hidden; the choice is kept after `/reload`. **Screenshot 2** (hidden) |
| 4 | Sell | On a gear row, click **Check now** (1 search), then **Check this item now** (1 search) | the caption under Similar listed now says "Live, just now ..."; then press **F6** in the Snipe tab: it starts your search from page 1 (it never loads a "page 2" of the Sell check) |
| 5 | Sell | Look at the top right "New posts last" (8 h chosen). On one row, pick "24 h" next to its price (nothing sent) | that row's Post tooltip and deposit line say 24 h; the others say 8 h. Open Blizzard's own Sell tab: its duration is whatever you had before (untouched) |
| 6 | Sell | **Post** 3 items down the list, one click each, as fast as feels natural (1 AH action per click) | each row shows "Posting..." then a green tick "Posted 8 h" in the same place; while one is posting every other Post is grey; the rows below never move. **Screenshot 3** |
| 7 | Sell | Double-click the Post of the next row (1 AH action) | only that row posts; the row under it is untouched |
| 8 | Sell | If Blizzard ever asks to confirm a post, an amber bar shows "Blizzard asks you to confirm: ..."; click **Confirm post** (1 AH action) | the item posts once. If no confirm ever appears, write "no confirm seen" |
| 9 | chat | Type `/qf stats` (nothing sent) | the line "last Sell post: in its slot after the click: ... · gone from the bags at CREATED: ... · CREATED after ... s". **Write it down** (open check 12) |
| 10 | Sell | Click **Your auctions** (nothing sent), then **Refresh** (1 request), then **Check next** 3 times (1 search each) | your auctions in a table, cheapest first; checked ones say Lowest, Undercut (with "by ...") or Sold; "Checked 3 of N"; an undercut row's grey line says whether relisting pays; clicking a row shows the sentence at the bottom. **Screenshot 4** (compare with the Your auctions mockup) |
| 11 | Your auctions | Only if you want to: **Cancel** one auction (1 AH action) | its button showed "Cancel <cost>" with the whole cost visible; the row greys in place ("Cancelled: it comes back by mail"); every Cancel is grey for about a second. **Screenshot 5** |
| 12 | Blizzard's Auctions tab | Look at the auctions you posted in step 6 (nothing sent) | each shows the price QuickFlips posted (copper included where it had copper) and a time left that fits 8 h (open check 8) |
| 13 | Ledger | Open Ledger > Unsold (nothing sent) | the items from step 6 show as "Listed" at their prices |

Notes: Suggested starts from your usual price (your last sale of that item and suffix, else 1.25x its fair value until 10 sales record their fair value) and is kept under 3 in 4 similar listings, never below fair value, and 1s under another listing with the same suffix. "N cheap skipped" listings are under half of fair value (likely sniped soon): they count in the rank but not in the suggestion. Rows with no fair value still get a price; the amber line says how. Nothing in the Sell tab is sent except Check now, Check this item now, Post, Confirm post, Refresh, Check next and Cancel.

**When you're done**: `/reload`; report the 5 screenshots, step 9's line, whether step 8's confirm appeared, anything that moved under the mouse, and any Lua error.

---

## 19. Forever names used (checked on the forever branch of Gethe/wow-ui-source)

**New in this phase** (Blizzard_APIDocumentationGenerated):
- `C_AuctionHouse.MakeItemKey(itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0)` (AuctionHouseDocumentation.lua): the generic key of Check this item now.
- Event `UI_ERROR_MESSAGE` (`errorType`, `message`) (SystemDocumentation.lua).
- Event `AUCTION_HOUSE_THROTTLED_SYSTEM_READY` (no payload) (AuctionHouseDocumentation.lua).
- Re-checked signatures there: `PostItem(item, duration, quantity, bid?, buyout?)` and `ConfirmPostItem(...)` (same arguments), `CalculateItemDeposit(item, duration, quantity)`, `IsSellItemValid(item, displayError = true)`, `GetItemCommodityStatus(item)`, `GetCancelCost(ownedAuctionID)`, `CanCancelAuction(ownedAuctionID)`, `SendSearchQuery(itemKey, sorts, separateOwnerItems, ...)`, `GetBrowseResults()` (BrowseResultInfo: `itemKey`, `appearanceLink`, `totalQuantity`, `minPrice`, `containsOwnerItem`); OwnedAuctionInfo: `auctionID`, `itemKey`, `itemLink`, `status`, `quantity`, `timeLeftSeconds`, `timeLeft`, `bidAmount`, `buyoutAmount`, `bidder`; events `AUCTION_HOUSE_SHOW_ERROR`, `AUCTION_HOUSE_POST_ERROR`, `AUCTION_HOUSE_POST_WARNING`, `AUCTION_HOUSE_AUCTION_CREATED(auctionID)`, `AUCTION_CANCELED(auctionID)`.

**Added by ledger 189** (Blizzard_AuctionHouseUI on the forever branch): `AuctionHouseFrame` (Blizzard_AuctionHouseFrame.xml) has `parentKey="ItemSellFrame"` (`AuctionHouseItemSellFrameTemplate`; `AuctionHouseItemSellFrameMixin = CreateFromMixins(AuctionHouseSellFrameMixin)`), whose `GetItem()` returns `self.itemLocation` as `SetItem` stored it (Blizzard_AuctionHouseSellFrame.lua); `ItemLocation` fields `bagID`, `slotIndex`; event `CURSOR_CHANGED` (the sell frame's own event list).

**Already used and unchanged**: `SendBrowseQuery`, `HasFullBrowseResults`, `QueryOwnedAuctions`, `GetOwnedAuctions`, `GetItemKeyFromItem`, `GetItemSearchResultInfo`, `GetNumItemSearchResults`, `GetTimeLeftBandInfo`, `SupportsCopperValues`, `IsThrottledMessageSystemReady`, `GetItemKeyInfo`; events `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED`, `AUCTION_HOUSE_BROWSE_FAILURE`, `ITEM_SEARCH_RESULTS_UPDATED` / `_ADDED`, `OWNED_AUCTIONS_UPDATED`, `AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED`, `BAG_UPDATE_DELAYED`, `GET_ITEM_INFO_RECEIVED`; `C_Container.GetContainerNumSlots`, `GetContainerItemInfo` (`isBound`, `stackCount`, `hyperlink`, `iconFileID`, `quality`); `ItemLocation:CreateFromBagAndSlot`, `:IsValid`; `C_Item.GetItemGUID`, `GetItemInfo` (8th return: stack size; 11th: vendor price), `GetItemSubClassInfo`; templates `UIPanelButtonTemplate`, `InputBoxTemplate`, `UICheckButtonTemplate`, `InsetFrameTemplate`; the 2b font objects, atlases (`auctionhouse-icon-checkmark`, `auctionhouse-ui-sortarrow`, `coin-gold` / `-silver` / `-copper`) and `Interface\DialogFrame\UI-Dialog-Icon-AlertNew`; EditBox `SetNumeric`, `SetMaxLetters`, `SetFocus`, `ClearFocus`, `OnEnterPressed`, `OnTabPressed`, `OnEscapePressed`; FontString `SetMaxLines`; `C_Timer.After`, `C_Timer.NewTicker`, `GetMoney`, `GetTime`.

---

## 20. Decisions and deviations
1. **Open check 12 is not settled, so Post takes the path that is right either way** (11.3): PostClick disables every Post before any guard, tells a moved item (GUID elsewhere in the bags: no call) from a posted one, and the booking happens only at CREATED. The check still runs in game (18, step 9) and is answered by `/qf stats`.
2. **`PostItem(p.loc, p.dur, p.qty, nil, p.buyout)` keeps `p.qty`** (always 1) rather than the design's literal 1, so the line stays the proven P13 form with only its source of `p` changed.
3. **`QF.pendingPost` is replaced by `QF.claimPost`** (11.4): one decision in Data.lua's CREATED handler, so the order of two handlers no longer matters and a late CREATED is matched by the item that left the bags.
4. **A single pending post is claimed at CREATED without a bag read** (11.4 step 4), as the design says ("only one post is ever pending"). `Limit:` a post made in Blizzard's own Sell tab within the same ~0.3 s would be booked as ours; step 9's line tells whether the bag read is reliable at CREATED, and if so step 4 can require it.
5. **Columns 296 / 104 / 104 / 88 / 88 plus a 10 px track** (the mockup: 300 / 100 / 110 / 90 / 88): "12g 99s 99c" needs 92 px at Friz 14 px inside the List at box, and the table needs Snipe's scroll cue. "Cheapest of 32" drops to 12 px.
6. **Shorter texts** where the mockup's don't fit at Friz widths: the meta warnings ("Paid 4g 00s, fair 2g 86s: at break-even", "No price: 1s under its cheapest, 4g 50s", "No price: under 3 in 4 similar listings"), the Suggest caption per mode, the scope line ("Uncommon plate legs, req. 47-53, any suffix"), "Listed per scan day", the deposit line, the live caption, and the reasoning without the "(5g 00s-10g 00s)" range (the ruler shows it).
7. **You make subtracts deposits already lost** (`cost + sunk`), so it agrees with break-even and the Ledger's profit (2b decision 12); the design wrote "paid" only. At break-even it reads "+0s".
8. **"Same suffix" for an item without a suffix means the same plain item** (5.2); the design's "(or no suffix)" didn't say which items.
9. **Rows never move by themselves**: posted placeholders, a Most profit order fixed when chosen, cancelled auctions kept greyed until the next owned-auctions read, and a 1 s Cancel disarm when that read changes the list.
10. **Cancel on every active auction** (today: undercut rows only), with its cost on the button in 12 px and a width that follows the label (the 2b flaw).
11. **The relist rule is today's `Core.relistLoses`** (relisting at the lowest), worded with "the 1s gap" instead of the design's "gains 1s"; the new deposit is at the default duration (`opt.sellDur`), not 24 h.
12. **The Undercut chip says "Undercut"**, with "by 50s" on the line under it, and **time left sits under Your price** instead of in its own column: six single-line columns don't fit 730 px with whole money strings.
13. **The per-row duration sits on the List at line**, and the "114% of fair · you make" note is dropped (the ruler's marker label and the row already show both).
14. **Characters**: "> Yours at this price", "Hide details" / "Show details" without arrows, "within 3" instead of "+-3", "+0s" instead of "±0", "x35" as "×35" (2b 4.5).
15. **`QF.showSell` selects the row in bag order** instead of moving the item to the top (the list is bag order by design).
16. **Suggest mode, per-row modes, typed prices, durations and ranges are session memory**; Hide / Show details is saved (the design: "remembered").
17. **Check this item now uses `MakeItemKey(itemID)`**, the generic key that returns every suffix (open check 6); its results only feed this item's entries of L.
18. **Sell's live browse is never paged** (Snipe's Load more and F6 paging belong to Snipe); "First 500 only." says when it was cut.
19. **Any `UI_ERROR_MESSAGE` while a post is pending releases it** (no message filter): the late-CREATED claim keeps a post that then succeeds booked as the right item.
20. **Check next's "Checked k of N" counts checkable auctions** (a sold one needs no check), so the mockup reads "Checked 6 of 22" with 23 auctions.
21. **The Similar listed now rows have no icons** (the mockup's 18 px glyphs): the name, the note and a whole price fit 296 px better.
22. **The markup is not clamped**; it is shown with 2 decimals ("1.25x").
23. **The item in Blizzard's own Sell tab slot is never posted from here** (ledger 189, from the in-game report): its row gets no prepared post and says why. The one read of a Blizzard frame is `ItemSellFrame:GetItem()`; nothing on it is called otherwise, set or hooked, and the restricted OnClick lines are unchanged. The row's line is the short form "In Blizzard's Sell tab: post or take it out" (the full reason, 53 characters, is wider than the 294 px meta line); the Post and row tooltips have the full one.

## 21. Out of phase 3
- Price check (phase 4) and Explore (phase 5).
- Posting stacks or commodities, and a "Post all".
- Paging Sell's live browse; Check now for other goods.
- Re-sorting Your auctions, or relisting in one click (Cancel, then Post, stay two clicks).
- The transmog reads of open check 9.
