# QuickFlips 0.4.2 spec (ledger 280-284a)

Amends `docs/V2_PHASE2B_SPEC.md` (rows answer the left button only, no hidden right-clicks: 10, 201, 783) and
`docs/GLUE_SPEC.md` rule 5 (one approved call on `AuctionHouseFrame`). Everything else stands.

## 1. Exact-key item search (282)
Forever keys an item by `itemID:itemLevel:itemSuffix:battlePetSpeciesID` and `SendSearchQuery` matches the key exactly:
every real gear key has `itemLevel > 0`, so `id:0:0:0` answered 0 rows ("Sold out: someone bought it").
- `QF.searchKey(id, only, ilvl)` (Sniper.lua): `only` is a suffix name, `"0"` (none) or nil (any). The suffix id is
  `db.sfxId` reversed (0 for none; always 0 for non-gear). The item level is `ilvl`, else the client's
  (`C_Item.GetItemInfo`, a pure read). With a suffix id and an item level > 0: `MakeItemKey(id, ilvl, sfxId)`. Else, for
  weapons and armor (class 2, 4), the cleared key `MakeItemKey(id)` and a second result `true`: ask it with
  `SendSellSearchQuery`, which answers every variant (Blizzard's Sell tab path). Non-gear with no item level known yet:
  nil (its `id:0:0:0` would answer no listing); Explore, Price check and Sell then say "Item info loading: press again"
  and send nothing (the client's read has asked for the item, so the next press has its level).
- `QF.itemSearch(key, sell)`: one `SendSellSearchQuery` or `SendSearchQuery`, Buyout sort. `QF.openDeal` sends
  `d.row.itemKey` with `d.sell`; Snipe rows keep their browse key. `onItem` still pairs the answer by key string.
- Users: Explore Check now (`e.sfx or "0"`, the entry's level), Price check Check listings now (the picked suffix; Any
  suffix -> nil; `onlySfx` still filters the answer), Sell Check this item now (any suffix, the row's level: gear the
  Sell tab's way, goods their exact key).
- Suffix ids are learned from Snipe's browse rows, Check nearby now and item-search answers (and the keymap at load),
  never from a scan: a scan-only user asks every suffixed check the Sell tab's way until one of those has met that
  suffix.
- `QF.everyListing(key)`: suffix 0 and (level 0 or not gear). Only such answers fill Sell's `liveItem` and Price
  check's every-suffix words; an exact-key answer is one variant.
- Limit (void since 0.4.3, docs/V043_SPEC.md 8): an exact-key answer in Price check does not update Listed now (Sell keeps every-listing answers only). Now every answer is recorded for its suffixes.
- Limit: the reverse map assumes one id per suffix name (true on the real file: 49 and 49).
- Limit: the cleared-key (every-variant) answer is read from its first batch only (`onItem` has no
  ITEM_SEARCH_RESULTS_ADDED), sorted across every suffix: a wanted suffix past that batch (many cheaper copies of other
  suffixes) reads "Only other suffixes listed now" in Explore and no Buy. Once that suffix's id is learned (above),
  the exact key is asked and its answer holds that suffix only.

## 2. Explore buy words (283)
The strip's idle status: "Check now looks it up: 1 search.\nAt Ready to buy, press Buy (1 purchase)." (2 lines, 270 px).
The steals footnote ends "To buy: Check now (1 search), then Buy (1 purchase) at Ready to buy." (2 lines at 716 px).

## 3. Saved ideas stay covered (284a)
- Add to Snipe stores `s.idea = card key` on the new search; the editor's Save keeps the edited search's `s.idea`, so a
  renamed search stays its card's.
- A card is covered by a saved search with `s.idea == key` or `s.name ==` the idea's own name (Add to Snipe's name
  before " 2"): `cd.cover = { s, share = 1, idea = true }`, checked after the share cover. Covered cards sort after
  uncovered ones (as 10.5), so with 5 cards shown a covered card can drop off past the 5th.
- Idea-covered cards: badge `In your searches`, Add to Snipe reads `Saved` and is disabled (and `addToSnipe` refuses
  it), note `In Snipe as "<name>".`, tooltip `Your "<name>" search is this idea, saved to Snipe, so Add to Snipe is off.`
  A share-covered card keeps Add to Snipe (10.5: "saves this one as its own search").

## 4. Item rows: right-click and Shift-click (280, 281)
One helper, `itemRow.click(b, left, of, right)` in UI.lua (exported as `QF.ui.itemClick`; makeTable takes `t.price`):
- registers `LeftButtonUp` and `RightButtonUp`; `of(self)` is the row's item as `QF.showPrice` takes it, or nil.
- Right-click: `QF.showPrice(of(self))`, or `right(self)` (Price check's own rows: as their left click). Sends nothing.
- Shift + left-click with an item: the base name (`db.names[id]`, else the client's name for the id) and the row's
  suffix (`x.onlySfx`, else `x.sfx`, else `QF.sfxOfKey(x.key)`; Price check's Similar rows: the suffix checked, its
  gear Listed rows: their own), as "Base of the Monkey" (ledger 289: the user's in-game test showed Forever's server
  then lists that suffix only); no suffix ("0"), any ("?"), or none learned: the base name; no item id, or no base name known: the row's name;
  into `AuctionHouseFrame:SetSearchText(name)` only inside `if AuctionHouseFrame and AuctionHouseFrame:IsShown()`. The
  row's tooltip then says "Press Search in Blizzard's Buy tab", or "Open Blizzard's Buy tab first" when SetSearchText
  returns false (another Blizzard tab) or the AH is not shown. Sends nothing; the row's left action does not run.
- Any other click: the row's left action, unchanged.
- The rows' tooltips end with "Right-click: open in Price check. Shift-click: put its name in Blizzard's search box (Buy tab)."
- A "+N more" row (Price check's Listed and Similar) has no item: no Shift, no hint.
- Wired: Snipe results; Explore steals, left-out rows and the no-steals near misses; Ledger's three tables; Sell's
  tiles, nearby `listing` and `similar` lines and Your auctions; Price check's Listed and Similar rows.
  `QF.showPrice` keeps `x.sfx` given apart from the key (`x.sfx or QF.sfxOfKey(x.key) or "0"`).
- Never on Buy, Post, Confirm post or Cancel (P13: one call, left button only). No hooks, globals or named frames.
- Never `StartSearch`, `SendBrowseQuery`, `SelectBrowseResult`, `SetDisplayMode` or `SearchBar` on Blizzard's frames.

## 5. Tests and gate
Key-aware mocks in the explore, sell and integration tests (a key QuickFlips asked with `SendSearchQuery` answers only
its exact listings; `SendSellSearchQuery` needs a cleared key and answers every listing of the item; a key nobody asked,
Blizzard's own search, gets the rows as given). The explore and integration `answer()` fire the key sent, and `onItem`'s
pairing decides. `tests/fixtures/real_keys.lua` holds 11 real browse keys. Audits allow `AuctionHouseFrame:IsShown` and
`:SetSearchText` only, `RightButton` only inside `itemRow.click`. Mutation gate: run in a throwaway copy.
