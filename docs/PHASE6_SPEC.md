# QuickFlips phase 6: Ideas, alerts and bankroll guard

This is the last phase of the plan. It adds:
- an **Ideas** tab of suggestion cards, each with a one-line reason;
- the sale alert and chat lines;
- a login summary;
- spending caps.

The user wants everything built (2026-11-25). The approved mockups are `<scratch>\design\project\Ideas.dc.html` and `Alerts.dc.html`. Copy their structure, not their CSS.

Read first:
- `docs/GLUE_SPEC.md` rules 1-7;
- `docs/LEDGER_SPEC.md`, `docs/PHASE4_SPEC.md` and `docs/PHASE5_SPEC.md` (Ideas reads their data);
- `Mail.lua`, for the sale chat line that already exists.

## A. Ideas engine (pure, `QuickFlips/Ideas.lua`, loaded after Ledger.lua)
- `Ideas.build(input)` takes one plain table and returns cards `{ id, kind, title, why, action }`, sorted by a score.
  - `input` holds: ledger items and flips, open lots, `now`, cut, per-key stats and market values, owned auctions with their statuses (phase 5), the flooded list and the hour activity (phase 4), and options.
  - `id` is stable (kind plus key or name), so a dismissal sticks.
- Each rule is a small local function with its own tests. A rule gives no card when its data is missing or thin, and that is silent.

| Kind | When | Title / why (examples in the mockup) | Action |
|---|---|---|---|
| REPEAT WINNER | at least 3 profitable flips of a name, win rate at least 2/3, and no saved search already targets it | "Snipe <name> under <maxBuy(0.3)>": flips, sell-through, why the price | **Create saved search** (name = item name, text = base name, maxPct = maxBuy / market, suffix = its suffix when known) |
| UNDERCUT | an owned auction is UNDERCUT (phase 5 status) | "<name>: lowest is now X"; yours, sells in N days at lowest, repost deposit | **Open in Sell** |
| STALE LOT | an open lot is stale (held over 7 days or posted 3+ times) | held / posted; vendor value; the fastest-selling price this week (median of early prices for its key) | **Open in Sell** |
| FLOODED | an item you hold, or have flipped, is in the flooded list | "Hold <name> until <best post hour>": listed now and the ratio | none |
| TREND | trend up at least 10% with at most 3 listed, for an item you hold or have flipped | "<name> is up N% this week with thin supply": suggest 1.1 × market | none |
| TRAP | `Core.isTrap` (phase 4) for an item with a saved search or an open lot | "Avoid <name>": the reason | none |
| FOCUS | at least 10 flips in 30 days across at least 2 slots | "<slot>s earn the most per day held": the top 3 slots by profit per day held, with the slot from `C_Item.GetItemInfoInstant(link)` equipLoc | none |
| GOBLIN AH | both houses have a market value for a key you hold, and the other house nets at least 10% more after its cut and deposit | "<name> sells higher in <other house>" | none |

- **Dismiss.** The card's X stores `db.dismissed[id] = today`. A dismissed card comes back after 7 days, or as soon as its title changes, because the title is part of the stored value.
- **Actions.**
  - "Create saved search" adds the search and opens the editor on it, so the user can check it before saving it as is. Nothing is sent.
  - "Open in Sell" switches to the Sell tab with that item selected. It does NOT search: the user clicks it, since one click is one request.

## B. Ideas tab (fifth tab: Snipe | Ledger | Market | Sell | Ideas)
- **Bars.** Two at the top, each shown only when its cap is set:
  - "Spent today · X of Y cap", the sum of today's buys (server day);
  - "Gold tied up · X of Y cap", from the ledger's tiedUp.
  
  The fill turns red at or over 100%.
- **Cards.** "N suggestions", then a scroll list of cards. Each card has:
  - its kind tag, in the mockup colours;
  - a title in white `GameFontNormal` style;
  - the reason in grey, wrapping up to 3 lines;
  - an optional action button and the dismiss X.
- **Building.** Cards are built from a fixed pool of card frames, created once. The list rebuilds on show, on onLog, and on OWNED_AUCTIONS_UPDATED or scan done while visible.
- **Floating.** The tab works floating. Actions that need the AH are disabled with the "Open the auction house" tooltip.

## C. Bankroll guard
- **Options**, all in gold and all 0 = off (the default): `dailyCap`, `itemCap` and `tiedCap`. They are set with `/qf opt dailyCap 300`, etc. Help lists them, and `/qf opt` validation accepts them.
- **The Buy button.** When the target's buyout would push today's spend over `dailyCap`, or the target is over `itemCap`, the Buy button reads "Over daily cap (Y)" or "Over item cap (Y)" and is disabled. This happens in the refresh only. **The Buy OnClick stays exactly as it is.**
- **Tied-up warning.** When tiedUp is over `tiedCap`, the Snipe status line adds a red "gold tied up over cap". It is a warning only.

## D. Alerts (mockup `Alerts.dc.html`)
- **Sale alert.** When the existing CHAT_MSG_SYSTEM sale line fires, also show a centre-screen alert of our own: "Sold <name>" in gold, with "about <signed profit> profit" or "for about X" under it. It fades after 4 s, using our own frame and animation. It is shown only when `opt.alert`, which defaults to 1. Keep the secret-value guard.
- **The chat line** gets the existing toast's wording, plus " Gold arrives by mail in ~60 min."
- **New deal line.** When a Next press finds a NEW deal that passes its search, print "New deal: [link] for X (about +Y). Press <key> at the auction house." Print it at most once per deal per session, and only when `opt.dealChat`, which defaults to 1.
- **Login summary.**
  - On the first `PLAYER_ENTERING_WORLD` of a session (not on `/reload`), print: "Since yesterday: <signed profit> profit, N sold, M expired."
  - If the last inbox pass saw uncollected auction money, add " <money> waiting in your mailbox (at your last visit)." Keep that sum on each inbox pass as `db.mailMoney`.
  - Then print "N suggestions in Ideas, including K stale lot(s)" when there are any.
  - It is shown only when `opt.loginSummary`, which defaults to 1.

## Rules
- Nothing in this phase sends a server request or an AH action without a click.
- No hooks on `C_AuctionHouse` or AuctionHouseFrame. Frames are built once, and every name is verified on forever, including the animation API used for the fade.
- No new globals. Bindings are unchanged.

## Tests
- **Pure Ideas:**
  - each rule fires at its threshold and not just below it, and gives no card on thin data;
  - ids are stable;
  - dismissal expiry and the title-change re-show;
  - the sort order;
  - REPEAT WINNER's maxPct maths;
  - FOCUS's per-day maths;
  - GOBLIN's cut and deposit maths.
- **Glue:**
  - the Ideas tab renders from the card pool (no frames on refresh);
  - dismiss persists;
  - "Create saved search" adds a search and opens the editor with no request;
  - "Open in Sell" switches the tab without a search;
  - the caps disable Buy with the right label and leave the OnClick untouched (exact source line, one SetScript);
  - the tied-up warning;
  - the sale alert shows and fades and respects `opt.alert`;
  - the new-deal line prints once;
  - the login summary on the first PLAYER_ENTERING_WORLD only, not on reload;
  - mailMoney.
- **Layout preview:** the Ideas tab with 8 cards (one of each kind), with caps on and off, and the sale alert.
- **Suites and mutations:** all suites green. Mutation-check the rule thresholds, the dismissal expiry and the cap gating.
