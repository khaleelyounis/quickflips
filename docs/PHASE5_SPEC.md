# QuickFlips phase 5: selling tools (Sell tab)

Phase 5 of the plan: post from QuickFlips with a suggested price and duration, watch your own auctions for undercuts, and cancel with one click. The user wants everything built (2026-11-25). The approved mockup is `<scratch>\design\project\Sell.dc.html`. Copy its structure, not its CSS.

Read first:
- `docs/GLUE_SPEC.md`, all of it, with "Non-negotiable rules" 1-7 above all. Rule 1 (P13) is the heart of this phase:
  - our own Post and Cancel buttons may call `C_AuctionHouse.PostItem` and `C_AuctionHouse.CancelAuction` directly;
  - the button's OnClick holds ONLY that one call, plus pure reads;
  - everything else goes in PostClick;
  - no pcall, no Disable and no state change before the call.
- `docs/LEDGER_SPEC.md`, `docs/UI_SPEC.md`, `docs/UI2_SPEC.md` and `docs/PHASE4_SPEC.md`;
- `Data.lua`: `QF.pendingPost` is already consumed on `AUCTION_HOUSE_AUCTION_CREATED`. Read also `auctionCache` and `OWNED_AUCTIONS_UPDATED`.

## API ground truth to verify first (forever branch of Gethe/wow-ui-source)
Report exists / signature / source line for each:
- `C_AuctionHouse.PostItem(item, duration, quantity, bid, buyout)`, and which arguments are nilable;
- `C_AuctionHouse.CalculateItemDeposit(item, duration, quantity)`;
- `AUCTION_HOUSE_POST_WARNING` and `AUCTION_HOUSE_POST_ERROR`, plus what Blizzard's Sell frame does on them (`ConfirmPostItem`?);
- `C_AuctionHouse.ConfirmPostItem`;
- `C_AuctionHouse.QueryOwnedAuctions(sorts)`, `GetOwnedAuctions`, `GetNumOwnedAuctions`, and the `OwnedAuctionInfo` fields (status, auctionID, itemKey, itemLink, buyoutAmount, timeLeftSeconds, quantity);
- `Enum.AuctionStatus`;
- `C_AuctionHouse.CancelAuction(auctionID)`, `C_AuctionHouse.GetCancelCost(auctionID)`, and any cancel-throttle API;
- `AUCTION_CANCELED`;
- `ItemLocation:CreateFromBagAndSlot`, `C_Item.DoesItemExist`, `C_Container.GetContainerNumSlots/GetContainerItemInfo/GetContainerItemLink`;
- `C_AuctionHouse.GetItemSearchResultInfo` fields (`containsOwnerItem`, `owners`).

If something does not exist, design around it and say so. Example: no cancel throttle API means drop the "Cancels left" line.

## A. Choosing what to sell
- **"In your bags"** at the top of the Sell tab is a short list: every item in the bags that matches an open ledger lot not currently posted, by name and link key. A shift-clicked item (same `ChatEdit_InsertLink` rule as phase 4, only if verified safe) or a right-clicked Holding row is added on top.
  - Finding items is pure bag reads with no requests. Rescan the bags on `BAG_UPDATE_DELAYED` while the Sell tab is visible, and on show.
- **Selecting an item** is one click, and it sends one `SendSearchQuery` for its item key, but only while the AH is open and the system is ready. A busy system says "busy, press again", as Next does. The result fills:
  - the lowest other listing, which excludes our own (`containsOwnerItem`/`owners`);
  - the number of listings.
- **The header** follows the mockup: icon, name in quality colour, then "Bought X · lowest listed Y · market Z (src)".

## B. Price, duration and preview (pure maths in Core.lua, tested)
- **Suggested buyout.** Match the lowest other listing, because the probe showed equal prices sell newest first. Floor it at the vendor price plus 1 copper. With no listing, use the market value, and with no market value, leave the box empty.
  - If the suggestion is below break-even (`ceil((cost + sunk) / (1 - cut))`), show the red line "Below break-even (X)". Still allow it.
- **The price box.** Gold and silver boxes, copper allowed only if `SupportsCopperValues()`. Tab moves between them.
- **Duration.** Buttons 2 h, 8 h and 24 h. The suggestion comes from `daysToSell` (phase 4 stats):
  - 2 h when it's at most 2/24 of a day;
  - 8 h when it's at most 8/24;
  - otherwise 24 h.
  
  The label reads "Duration (suggested: 24 h)".
- **Three cards:**
  - **Deposit (lost if it doesn't sell):** `CalculateItemDeposit` when it exists, else `QF.deposit(vendor, dur)`.
  - **You receive if sold:** buyout − floor(buyout × cut) + deposit. Sold mail refunds the deposit; check `db.mailRaw` sold invoices if any exist.
  - **Profit on this lot:** buyout − floor(buyout × cut) − cost − sunk, signed.

## C. Post button (restricted, P13 pattern)
- A full-width "Post <item> (24 h)", disabled until an item, a price and a duration are set, the AH is open, and nothing is pending.
- **OnClick:** exactly `function() local p = QF.sell.ready; if p then C_AuctionHouse.PostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end`, or the verified argument order. Nothing else.
- **PostClick:**
  - set `QF.pendingPost = { link, key, name, amt = buyout, dep, dur, qty }`;
  - mark the post pending and disable the button;
  - clear the pending state on `AUCTION_HOUSE_AUCTION_CREATED`, on POST_ERROR, or after 10 s, then re-enable.
  - first repeat OnClick's pure reads (slot valid, same GUID): when they fail, no call went out, so book nothing. A POST_ERROR or SHOW_ERROR fired during the call itself (before PostClick) also books nothing.
- **On POST_WARNING** (when it exists): show a small "Confirm post" button whose OnClick holds only the `ConfirmPostItem` call with the same arguments. Never auto-confirm.
- **After the post** is created, the item leaves "In your bags" and the auction shows in Your auctions after the next refresh.

## D. Your auctions and the undercut watch
- **The list** is read from `GetOwnedAuctions()` whenever `OWNED_AUCTIONS_UPDATED` fires, including when Blizzard's own Auctions tab queries them.
  - A **Refresh** button sends one `QueryOwnedAuctions`, from the click only.
  - Showing the tab sends nothing.
- **Status per auction:**
  - **SOLD** when `status` is sold, with "gold arrives by mail in ~60 min";
  - **LOWEST** when our buyout is at or below the lowest other listing known for that key;
  - **UNDERCUT** when a lower one is known;
  - **unchecked** in grey when nothing is known yet.
  - "Known" means from `auctionCache` or from a search result for that key within the last 15 minutes.
- **Check prices.** A **Check next (k of N)** button: each press sends one `SendSearchQuery` for the next unchecked or oldest-checked owned item. It works like Next and has the same busy rule.
- **Row detail.** "Yours X · lowest Y · Z h left".
  - When undercut: if (yours − lowest) × (1 − cut) is less than the cancel cost plus a new deposit, show "relisting costs more than it gains" in orange.
- **Cancel** shows on UNDERCUT rows, as "Cancel <cost>" with the cost from `GetCancelCost`.
  - **OnClick:** only `C_AuctionHouse.CancelAuction(id)`, with `id` read from the row.
  - **PostClick:** record a pending cancel `{auctionID, cost, name}` and disable that row's Cancel.
  - On `AUCTION_CANCELED(auctionID)` matching the pending cancel, log `{e = "fee", name, cost}`. AUCTION_CANCELED also fires for bought auctions, so act only on our pending ID.
  - Then keep every Cancel disarmed 1 s more: the next auction moves up into the row, and a double-click's second click must not cancel it.
  - The mail's own "cancel" event still marks the lot unposted, exactly as today.
- **Cancel throttle.** If a throttle API exists, show "Cancels left before slowdown: N". Otherwise leave the line out.

## E. Ledger addition (pure)
- `L.replay` handles `e = "fee"` by adding `cost` to the oldest posted lot's `sunk` with that name. If there is none, it goes to the oldest lot, and if there is no lot it is ignored. `posted` does not change.
- Update `LEDGER_SPEC.md` and the tests.

## Rules
- **One click is one AH action** (Post, Confirm, Cancel) or one server request (select, Check next, Refresh). Nothing runs from events, timers, OnShow or slash commands.
- Every restricted OnClick is a single call. Tests assert:
  - exactly one SetScript("OnClick") per restricted button;
  - no PreClick, HookScript or OnMouseDown on them;
  - the OnClick source line is exact;
  - nothing changes state before the call.
- No hooks on `C_AuctionHouse` or AuctionHouseFrame, and no Blizzard frame touched. Frames are built once, with no new globals, and every name is verified on forever.

## Tests
- **Pure:**
  - the suggested buyout: match lowest, the vendor floor, no listing, break-even flag;
  - the duration suggestion boundaries;
  - the receive and profit maths, including the 5% floor;
  - the relist-not-worth-it rule;
  - the `fee` replay.
- **Glue:**
  - the bag list matches only unposted open lots;
  - selecting sends exactly one search, and none with the AH closed or busy;
  - the Post OnClick makes exactly one call with the right arguments, PostClick sets pendingPost, and AUCTION_CREATED logs the post with its deposit;
  - POST_WARNING shows Confirm, which makes exactly one ConfirmPostItem call;
  - Refresh sends one QueryOwnedAuctions and showing the tab sends none;
  - the statuses (SOLD, LOWEST, UNDERCUT, unchecked);
  - Check next makes one search per press;
  - the Cancel OnClick makes one call, and AUCTION_CANCELED for our ID logs a fee while one for another ID does nothing;
  - no frames created on refresh.
- **Layout preview:** Sell tab states (an item selected with full data, Your auctions with every status, a POST_WARNING confirm).
- **Suites and mutations:** all suites green. Mutation-check every restricted OnClick, the AUCTION_CANCELED ID match, the busy and closed gating, and the floor and break-even maths.
