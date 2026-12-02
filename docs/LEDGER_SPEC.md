# QuickFlips phase 3: trade ledger spec

Builds on `docs/CORE_SPEC.md` (pure `ns.Core`, `ns.Ledger`) and `docs/GLUE_SPEC.md` (phases 1+2 glue). Read both first; GLUE_SPEC's **Non-negotiable rules 1-7 apply unchanged**. Requirement ledger items 68-80.

**Goal:** turn the silent trade log (`db.log`, phase 1) into realized profit. Sales, expiries and cancels come from auction mail; buys and posts are already captured. A ledger window shows flips, totals, what you're holding and a CSV export.

**API ground truth** (local copies; verify every name you use):
- Global strings: `...\gs\g.lua` (forever branch GlobalStrings). Confirmed there:
  - `AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"`
  - `AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"`
  - `AUCTION_WON_MAIL_SUBJECT = "Auction won: %s"`
  - `AUCTION_REMOVED_MAIL_SUBJECT = "Auction canceled: %s"` (one L)
  - `ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."`
- Blizzard's own inbox code: `...\mail\MailFrame.lua`. Header: `packageIcon, stationeryIcon, sender, subject, money, CODAmount, daysLeft, itemCount, wasRead, wasReturned, textCreated, canReply, isGM = GetInboxHeaderInfo(i)`. Invoice: `invoiceType, itemName, playerName, bid, buyout, deposit, consignment, moneyDelay, etaHour, etaMin, count, commerceAuction = GetInboxInvoiceInfo(i)`.
- API docs: `...\docs\` (`AuctionHouseDocumentation.lua`: `OwnedAuctionInfo` has `timeLeftSeconds` (nilable) and `timeLeft` (band, nilable); `C_AuctionHouse.GetTimeLeftBandInfo(band)` returns `timeLeftMinSeconds, timeLeftMaxSeconds`. `ItemDocumentation.lua`: `C_Item.GetItemInfo`, `C_Item.GetItemInfoInstant`, `C_Item.RequestLoadItemDataByID`).
- `...` = a temporary local scratch folder (not kept in the repo).
- Probe facts: mail subjects can read "Retrieving data" until loaded, so re-read on `MAIL_INBOX_UPDATE`. Expired mail has no invoice. Reading headers does not mark mail read. Sold/won invoices have never been seen in game (P10 open), so **amounts come from the header `money`, never from the invoice**.
- Never read the local Auctionator, Baganator or Syndicator folders.

## Extra rules for this phase
- **Mail is read-only.** Never call `TakeInboxMoney`, `TakeInboxItem`, `AutoLootMailItem`, `DeleteInboxItem`, `ReturnInboxItem`, `GetInboxText` (it marks mail read), `CheckInbox` or `SetOpeningAll`. Never touch, hook or read fields of `MailFrame`, `InboxFrame` or `OpenMailFrame`.
- No new globals. `/qf ledger` goes through the existing `SlashCmdList.QUICKFLIPS`.
- Pure files stay pure (`tests/run.lua` purity check).

## Files
TOC load order becomes: `Core.lua, Ledger.lua, Data.lua, Mail.lua, Scan.lua, Sniper.lua, UI.lua, LedgerUI.lua`.
- **Worker A:** `Ledger.lua` (pure additions), `Data.lua` (changes), new `Mail.lua`, the TOC, `tests/ledger_test.lua`, new `tests/glue_mail_test.lua`, fixes to `tests/glue_data_scan_test.lua`, and the new pure functions appended to `docs/CORE_SPEC.md`'s Ledger section.
- **Worker B:** new `LedgerUI.lua`, `UI.lua` (Ledger button + helper export), new `tests/glue_ledger_ui_test.lua` (or additions to `tests/glue_sniper_ui_test.lua`).
- Each worker edits only its own files.

## Pure additions: Ledger.lua (worker A)
- **`L.sortEvents(log)`** returns a new array of the log entries whose `name` is a non-empty string, sorted by `t` ascending; equal `t` keeps log order (stable: sort on `t`, then original index). Entries are the same tables (not copies).
- **`L.newMail(seen, used, subject, money, expiresAt)`**: `seen[subject.."|"..money]` is a list of exact mail expiries; `used` is a table the caller makes fresh for each inbox pass. Takes the first stored expiry in the list that is within 120 s of `expiresAt` and not yet in `used`, marks it used and returns false. Otherwise appends `expiresAt`, marks it used and returns true. Why: a re-read of the same mail can be off by up to about a minute (a stale inbox snapshot read after a /reload), while identical mails (copies posted, expired or sold together at one price) can be seconds apart or equal, so each stored expiry may stand for only one mail per pass. The caller feeds a pass's mails in expiry order, so they pair up with the (arrival-ordered) list in order. (Replaces the first design, `L.mailId` with 600 s buckets and `L.mailSeen` checking +-60 s: that merged separate identical mails, losing sales.)
- **`L.postDuration(left, minS, maxS, elapsed)`** returns the posted duration index `1|2|3` (2 h / 8 h / 24 h = 7200 / 28800 / 86400 s) or nil.
  - If `left` (seconds) is given: `total = left + elapsed`; return the index whose duration is nearest `total`, but only if within 600 s of it; else nil.
  - Else if `minS` and `maxS` are given: the candidates are the durations `D` with `D - elapsed` in `(minS, maxS + 60]`. Exactly one candidate returns its index; zero or several return nil.
  - Else nil.
- **`L.byItem(flips)`** groups non-farmed flips by `name` into `{name, n, profit, wins}` (`wins` counts `profit > 0`), sorted by `profit` descending, ties by `name` ascending.
- Tests in `tests/ledger_test.lua` for each, including: stable sort with equal `t`, unnamed entries dropped; `newMail` re-reads within 120 s (121 s is another mail), identical mails in one pass and minutes apart, a different money not matching; `postDuration` for all three durations by seconds, by band (fresh 2 h in Medium, 8 h in Long, 24 h in VeryLong, a 24 h auction 13 h later in Long), the 600 s limit and a fresh 8 h in Long at 0 and 59 s, an ambiguous band giving nil; `byItem` ordering and farmed exclusion.

## Data.lua changes (worker A)
- Defaults add `mailSeen = {}` (subject|money -> list of expiresAt) and `mailRaw = {}`. At `ADDON_LOADED`, drop stored expiries `< QF.now()`, then empty lists and any non-list entry.
- **`QF.onLog`** = `QF.hooks()`. `QF.logEvent` fires `QF.fire(QF.onLog, r)` after appending.
- **Names.** `nameOf(link)` returns nil instead of `""`. New **`QF.itemName(link)`**: the bracket name if non-empty, else `C_Item.GetItemInfo(link)` (first return) if it returns one, else call `C_Item.RequestLoadItemDataByID(itemID)` (itemID from `C_Item.GetItemInfoInstant(link)`) and return nil. Use it wherever a name is taken from a link (purchase capture, owned-auction fill).
- **`QF.fixNames()`**: for every log entry with a `link` and a nil or `""` name, set `name = QF.itemName(link)` when that returns a name. Cheap enough to run before each ledger build (only touches nameless entries).
- **Owned-auction fill** (`OWNED_AUCTIONS_UPDATED`, existing): besides `link/key/name/amt`, set `qty = a.quantity` and, when possible, `dep`:
  - `minS, maxS = C_AuctionHouse.GetTimeLeftBandInfo(a.timeLeft)` when `a.timeLeft` is not nil;
  - `dur = Ledger.postDuration(a.timeLeftSeconds, minS, maxS, QF.now() - r.t)`;
  - `vendor = select(11, C_Item.GetItemInfo(a.itemLink))`;
  - if `dur` and `vendor`: `dep = QF.deposit(vendor, dur) * (a.quantity or 1)`, and `dur` is stored too. Otherwise `dep` stays nil (counted as 0).
  - P12 verified the faction formula exactly (vendor x 0.05/0.20/0.60); the goblin x5 is unverified, which is fine.
- **Slash:** `/qf ledger` calls `QF.toggleLedger()` (from LedgerUI.lua; if nil, say it isn't loaded). Add `"/qf ledger - your flips, profit and what you hold"` to help.

## Mail.lua (worker A)
`local _, ns = ...; local QF, L = ns.QF, ns.Ledger`. One frame, events `MAIL_INBOX_UPDATE` and `CHAT_MSG_SYSTEM`.

**Reading mail, on every `MAIL_INBOX_UPDATE`:**
1. `QF.fixNames()` once.
2. For `i = 1, GetInboxNumItems()`: read the header. Skip if `subject` or `daysLeft` is nil.
3. `kind, name = L.parseSubject(subject, FMTS)` with `FMTS = {sold = AUCTION_SOLD_MAIL_SUBJECT, expired = AUCTION_EXPIRED_MAIL_SUBJECT, won = AUCTION_WON_MAIL_SUBJECT, removed = AUCTION_REMOVED_MAIL_SUBJECT}` (built on first use). No kind: skip (it will be re-read next update).
4. `money = money or 0`. Skip a `sold` mail with money 0: its money was taken and Blizzard deletes it only when it is closed. `expiresAt = anchor + math.floor(daysLeft * 86400 + 0.5)`. Anchors come from the last non-empty pass (`prev`: `subject|money|daysLeft` -> anchor, session-local): a group of identical mails (`subject|money`) whose every key was in `prev` reads exactly as before (the client keeps `daysLeft` as a snapshot between fetches), so each keeps its anchor; otherwise every mail in the group anchors to now (a live countdown, or a refetch). Per value alone would be wrong: a later identical mail can read a value an earlier one had. An anchor older than now adds 1 to `db.mailSnap` (telemetry: large counts mean a snapshot client; a live float countdown gives a few). Collect the pass's mails, sort them by `expiresAt` (then inbox index), and handle each only if `L.newMail(db.mailSeen, used, subject, money, expiresAt)` (one `used = {}` per pass). Steps 5 and 6 follow in that order.
5. Raw capture: append to `db.mailRaw` `{t = QF.now(), kind, sender, subject, money, daysLeft, itemCount, inv = {GetInboxInvoiceInfo(i)}}` (pack all returns; may be empty); keep only the newest 20.
6. Log:
   - `sold`: find the newest `db.log` entry with `e == "post"` and that `name`; log `{e = "sold", name, amt = money, key = post and post.key, link = post and post.link}`.
   - `expired`: log `{e = "expired", name}`.
   - `removed`: log `{e = "cancel", name, cost = 0}`.
   - `won`: log nothing (the buy was logged at `AUCTION_HOUSE_PURCHASE_COMPLETED`).
- A sold event's `t` is when the mail was first read, so hold times include mailbox delay. That keeps the log in time order (a sale is always read after its post).

**Sale toast, on `CHAT_MSG_SYSTEM(msg)`:**
- If `issecretvalue` exists and `issecretvalue(msg)`, return (CHAT_MSG_SYSTEM text is secret during chat lockdown; the mail still records the sale).
- `name = msg:match(SOLD_PATTERN)`, with `SOLD_PATTERN = L.subjectPattern(ERR_AUCTION_SOLD_S)` built once. No match: return immediately (this event is frequent).
- `QF.fixNames()`; `post` = newest log `post` with that name; `led = QF.ledger()`; `lot` = the first lot in `led.open` with that name and `posted == true`.
- If `post` and `post.amt`: `net = math.floor(post.amt * (1 - db.opt.cut[post.house or QF.house()]))`.
  - With a non-farmed `lot`: `QF.say("Sold " .. (post.link or name) .. ", about " .. signed(net - lot.cost - (lot.sunk - (post.dep or 0))) .. " profit")`.
  - Otherwise: `QF.say("Sold " .. (post.link or name) .. " for about " .. money(net))`.
- No post: `QF.say("Sold " .. name)`.
- `signed(c)` = `"+"`/`"-"` then `GetMoneyString(math.abs(c), true)`.
- If `db.opt.sound` and `SOUNDKIT.LOOT_WINDOW_COIN_SOUND`: `PlaySound(SOUNDKIT.LOOT_WINDOW_COIN_SOUND)`.
- Logs nothing; the mail is the record.

**`QF.ledger()`** (contract for worker B):
```lua
function QF.ledger()
  QF.fixNames()
  local r = L.replay(L.sortEvents(QF.db.log))   -- r.flips (sell order), r.open (oldest first)
  local now = QF.now()
  r.s7, r.s30, r.sAll = L.summary(r.flips, now, 7), L.summary(r.flips, now, 30), L.summary(r.flips, now)
  r.hold = L.openStats(r.open, now)              -- {lots, tiedUp, stale}
  r.items = L.byItem(r.flips)
  r.csv = function() return L.csv(r.flips) end
  return r
end
```
- **Cache (phase 4).** The build is kept and returned again until `QF.onLog` fires, `QF.fixNames()` reports a changed name, `db.log` is another table or another length, or the build is 60 s old (the 7- and 30-day windows move). The result also has `r.links` (name -> newest link) and `r.byName[name] = { item = <its r.items row, nil when only farmed>, flips = <its flips, sell order>, open = <its open lots, oldest first> }`, so a tooltip reads one name without a walk.
- **`QF.fixNames()` (phase 4)** checks each log entry once, as it is appended (an index into `db.log`), and keeps the nameless ones, plus a post the owned-auction fill just completed, in a pending set. Each call only retries that set and returns true when a name changed.

## LedgerUI.lua (worker B)
- **`UI.lua` exports** its helpers at the end of the file: `QF.ui = { label = label, button = button, makeList = makeList }`. LedgerUI loads after UI.lua.
- **AH panel button:** in `create()`, `button(panel, "Ledger", 90, function() QF.toggleLedger() end)` at `BOTTOMLEFT 136, 12` (between Next search and Buy).
- **`QF.toggleLedger()`** creates the window on first use, then toggles it. Works anywhere (mailbox, open world), not only at the AH.
- **Window:** `CreateFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")`, no global name, 560 x 480, `CENTER`, `SetMovable(true)`, `EnableMouse(true)`, `RegisterForDrag("LeftButton")`, `OnDragStart` = `StartMoving`, `OnDragStop` = `StopMovingOrSizing`, `SetClampedToScreen(true)`, title "QuickFlips ledger". Closes with the template's X. Hidden at creation, then shown, so `OnShow` runs.
- **Summary** (top, `GameFontHighlight` lines):
  - `Last 7 days`, `Last 30 days`, `All time`: `<signed profit> · N flips · W% won · ROI R% · held H` (median ROI and median hold; show `-` for nil values).
  - `Holding: N items · <money> tied up · S stale`.
- **Mode buttons:** `Flips`, `Holding`, `Items`, and `Export` on the right. The active mode's button is disabled (simple, no PanelTemplates).
- **List:** `QF.ui.makeList(frame, 9, 32, items, fill, onClick)`, clicks do nothing (`function() end`).
  - Flips, newest sale first: text `name` (+ `  |cff808080farmed|r`); sub `<signed profit coloured |cff40ff40 or |cffff4040> · ROI R% · held H · N post(s) · <date "%b %d" of sellT>`.
  - Holding, oldest first: text `name` (+ `  |cffff8000STALE|r` when `now - buyT > 7 days` or `posts >= 3`); sub `cost <money(cost + sunk)> · held H · N post(s) · <"listed" or "in bags">` (`posted`).
  - Items, best first: text `name`; sub `N flips · <signed profit> · W won`.
- **Formats:** money via `GetMoneyString(c, true)` with the sign handled separately (it does not take negatives). Hold time `H`: under 48 h `"%.1f h"`, else `"%.1f d"`. ROI `"%d%%"` of `roi * 100`, rounded.
- **Refresh:** on `OnShow`, and from `QF.onLog` only while the window is shown. Each refresh calls `QF.ledger()` once.
- **Export:** opens a child copy box (`BasicFrameTemplateWithInset`, strata `DIALOG`, about 500 x 300) holding a `ScrollFrame` with `UIPanelScrollFrameTemplate` (verify it exists for Mainline/forever; if not, use a plain `ScrollFrame` with mouse-wheel scrolling) and a multi-line `EditBox` (`SetMultiLine(true)`, `SetAutoFocus(false)`, `SetFontObject(ChatFontNormal)`). It sets the text to `QF.ledger().csv()`, then `HighlightText()` and `SetFocus()`. `OnEscapePressed` hides the box. Label: "Press Ctrl+C to copy, then paste into a spreadsheet."

## Tests
Run each with a Lua 5.1 interpreter (`lua5.1 tests/<file>.lua`) from the repo root; each exits 1 on failure. Model mocks on the existing glue tests (recorded call log, strict env that errors on unknown globals, global-write check).
- **`tests/run.lua`** (fixed file) must stay green, including the new pure tests in `tests/ledger_test.lua`.
- **`tests/glue_mail_test.lua`** (A) loads Core, Ledger, Data, Mail into a mock with an inbox (`GetInboxNumItems`, `GetInboxHeaderInfo`, `GetInboxInvoiceInfo`) and covers:
  - a sold mail gives one `sold` event with `amt` = header money and the key/link of the newest same-name post, and `QF.lastSale(key)` returns it;
  - the same mail across repeated `MAIL_INBOX_UPDATE`, across a simulated `/reload` (reload the files on the same db), and with `daysLeft` jittered by 1 s across a 600 s bucket edge is logged once;
  - "Retrieving data" is skipped, then logged once its real subject loads;
  - expired gives `expired`; "Auction canceled: X" gives `cancel` with cost 0; won logs nothing but is marked seen and captured raw; non-auction mail is ignored;
  - `mailRaw` keeps the newest 20;
  - `mailSeen` entries past their expiry are dropped at load;
  - the owned-auction fill sets `dep` by seconds, by band, and leaves it nil when unknown; `qty` is set;
  - an empty-name link is filled from `C_Item.GetItemInfo`; when not cached, `RequestLoadItemDataByID` is called and a later `fixNames` fills it;
  - the toast prints one line with the right profit for a bought-and-posted item, the "for about" form for a farmed item, and nothing for a non-matching system message; nothing is logged;
  - end to end: buy, post (with dep), sold mail, then `QF.ledger()` gives one flip with `profit = money - cost - dep`;
  - no forbidden mail call (list in "Extra rules"), no `C_AuctionHouse` query or restricted call, no method called on `MailFrame`/`InboxFrame`/`AuctionHouseFrame`, no global writes beyond the allowed list.
- **`tests/glue_ledger_ui_test.lua`** (B) covers: `QF.toggleLedger` creates, shows and hides; summary text for profit, win rate and holding; each list mode's rows (order, colours, farmed and STALE markers, signed money with a negative profit); Export shows the box with the CSV text, highlighted and focused; `onLog` refreshes only while shown; the AH panel's Ledger button calls `QF.toggleLedger`; no global writes; no restricted call.
- **`tests/glue_integration_test.lua`** loads the full TOC order (integration step after A and B).
- Mutation-check the key logic (dedup, postDuration, sold key lookup, toast maths): break it, see a test fail, restore from a byte-identical backup.

## Phase 5 addition: cancel fees (docs/PHASE5_SPEC.md E)
- The Sell tab's Cancel button logs `{e = "fee", id = auctionID, name, link, cost}` when `AUCTION_CANCELED` arrives for its own pending cancel (`cost` from `C_AuctionHouse.GetCancelCost`, often 0 on Forever). It never logs a `cancel`: the "Auction canceled" mail stays the only cancel record.
- `L.replay` handles `fee`: `cost` goes to the `sunk` of the oldest lot with that name and `posted == true`, else the oldest lot with that name, else it is ignored (no farmed lot is made). `posted` does not change; the mail's later `cancel` unposts the lot as before.
- Known edge: `AUCTION_CANCELED` also fires when an auction sells, so a sale racing our pending cancel of that same auction logs a `fee` for a cancel that failed. `GetCancelCost` is 0 for buyout-only posts on Forever, so `sunk` is unaffected in practice.
- Posts from the Sell tab's Post button set `QF.pendingPost = {link, key, name, amt = buyout, dep, dur, qty}` in its PostClick, so `AUCTION_HOUSE_AUCTION_CREATED` logs them with their deposit (`CalculateItemDeposit`, else `QF.deposit`). A post that never arrives (an error, no answer in 10 s, the AH closing) drops that `pendingPost`, so a later post from Blizzard's UI is not logged with its data.
- Tests: `tests/ledger_test.lua` (fee to the oldest posted lot, else the oldest, else ignored; posted unchanged; fee plus deposits in a flip) and `tests/glue_sell_test.lua` (AUCTION_CANCELED for our pending ID logs one fee; another ID, which also fires for a bought auction, logs nothing).
