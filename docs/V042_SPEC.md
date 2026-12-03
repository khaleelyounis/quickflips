# QuickFlips 0.4.2 spec (ledger 280-284a)

Amends `docs/V2_PHASE2B_SPEC.md` (rows answer the left button only, no hidden right-clicks: 10, 201, 783) and
`docs/GLUE_SPEC.md` rule 5 (one approved call on `AuctionHouseFrame`). Everything else stands.

## 1. Exact-key item search (282)
Forever keys an item by `itemID:itemLevel:itemSuffix:battlePetSpeciesID` and `SendSearchQuery` matches the key exactly:
every real gear key has `itemLevel > 0`, so `id:0:0:0` answered 0 rows ("Sold out: someone bought it").
- `QF.searchKey(id, only, ilvl)` (Sniper.lua): `only` is a suffix name, `"0"` (none) or nil (any). The suffix id is
  `db.sfxId` reversed (0 for none; always 0 for non-gear). With a suffix id and `ilvl > 0`: `MakeItemKey(id, ilvl, sfxId)`.
  Else the cleared key `MakeItemKey(id)`, and for weapons and armor (class 2, 4) a second result `true`: ask it with
  `SendSellSearchQuery`, which answers every variant (Blizzard's Sell tab path). Non-gear without a level stays on
  `SendSearchQuery`.
- `QF.itemSearch(key, sell)`: one `SendSellSearchQuery` or `SendSearchQuery`, Buyout sort. `QF.openDeal` sends
  `d.row.itemKey` with `d.sell`; Snipe rows keep their browse key. `onItem` still pairs the answer by key string.
- Users: Explore Check now (`e.sfx or "0"`, the entry's level), Price check Check listings now (the picked suffix; Any
  suffix -> nil; `onlySfx` still filters the answer), Sell Check this item now (any suffix, the row's level).
- `QF.everyListing(key)`: suffix 0 and (level 0 or not gear). Only such answers fill Sell's `liveItem` and Price
  check's every-suffix words; an exact-key answer is one variant.
- Limit: an exact-key answer in Price check does not update Listed now (Sell keeps every-listing answers only).
- Limit: the reverse map assumes one id per suffix name (true on the real file: 49 and 49).

## 2. Explore buy words (283)
The strip's idle status: "Check now looks it up: 1 search.\nAt Ready to buy, Buy buys that listing." (2 lines, 270 px).
The steals footnote ends "To buy: Check now (1 search) -> Ready to buy -> Buy buys that one listing." (2 lines at 716 px).

## 3. Saved ideas stay covered (284a)
- Add to Snipe stores `s.idea = card key` on the new search.
- A card is covered by a saved search with `s.idea == key` or `s.name ==` the idea's own name (Add to Snipe's name
  before " 2"): `cd.cover = { s, share = 1, idea = true }`, checked after the share cover. Covered cards sort after
  uncovered ones (as 10.5).
- Idea-covered cards: badge `In your searches`, Add to Snipe reads `Saved` and is disabled (and `addToSnipe` refuses
  it), note `In Snipe as "<name>".`, tooltip `Your "<name>" search is this idea, saved to Snipe, so Add to Snipe is off.`
  A share-covered card keeps Add to Snipe (10.5: "saves this one as its own search").

## 4. Item rows: right-click and Shift-click (280, 281)
One helper, `itemRow.click(b, left, of, right)` in UI.lua (exported as `QF.ui.itemClick`; makeTable takes `t.price`):
- registers `LeftButtonUp` and `RightButtonUp`; `of(self)` is the row's item as `QF.showPrice` takes it, or nil.
- Right-click: `QF.showPrice(of(self))`, or `right(self)` (Price check's own rows: as their left click). Sends nothing.
- Shift + left-click with an item: base name (`db.names[id]`, else the client's name for the id, else the row's name)
  into `AuctionHouseFrame:SetSearchText(name)` only inside `if AuctionHouseFrame and AuctionHouseFrame:IsShown()`. The
  row's tooltip then says "Press Search in Blizzard's Buy tab", or "Open Blizzard's Buy tab first" when SetSearchText
  returns false (another Blizzard tab) or the AH is not shown. Sends nothing; the row's left action does not run.
- Any other click: the row's left action, unchanged.
- The rows' tooltips end with "Right-click: open in Price check. Shift-click: find in Blizzard's search box."
- Wired: Snipe results; Explore steals, left-out rows and the no-steals near misses; Ledger's three tables; Sell's
  tiles, nearby `listing` and `similar` lines and Your auctions; Price check's Listed and Similar rows.
  `QF.showPrice` keeps `x.sfx` given apart from the key (`x.sfx or QF.sfxOfKey(x.key) or "0"`).
- Never on Buy, Post, Confirm post or Cancel (P13: one call, left button only). No hooks, globals or named frames.
- Never `StartSearch`, `SendBrowseQuery`, `SelectBrowseResult`, `SetDisplayMode` or `SearchBar` on Blizzard's frames.

## 5. Tests and gate
Key-aware mocks in the explore, sell and integration tests (a search answers only its exact key; `SendSellSearchQuery`
needs a cleared key); `tests/fixtures/real_keys.lua` holds 11 real browse keys. Audits allow `AuctionHouseFrame:IsShown`
and `:SetSearchText` only, `RightButton` only inside `itemRow.click`. Mutation gate: 31 mutants, run in a throwaway copy.
