local _, ns = ...
local QF, Core = ns.QF, ns.Core
local ui = QF.ui
local C, FONTS = ui.C, ui.FONTS

-- The Sell tab (docs/V2_SELL_FOCUS_SPEC.md, a delta on docs/V2_PHASE3_SPEC.md). In your bags shows one item at a
-- time: a queue of tiles, the item's header, the listings near it (or its history) and the price strip with the one
-- Post button. Your auctions lists your auctions with their status, Check next and Cancel. UI.lua builds the panel
-- and calls ui.buildSell once; a paint only sets text, colours, sizes, points, alpha and visibility. Rule 1: the
-- OnClick of Post, Confirm post and Cancel is that one restricted call plus pure reads, and all bookkeeping runs in
-- PostClick. A search or query is one per click, only with the AH open and the throttle ready, with one exception
-- (ledger 208, spec 21.1): an item that comes into view in In your bags sends at most one search for itself by itself,
-- at once or once on AUCTION_HOUSE_THROTTLED_SYSTEM_READY while it is still in view; never with the AH closed or the
-- page hidden, never a second one for that arrival, never a queue. Apart from it, events, timers and focus changes
-- send nothing, and Post, Confirm post and Cancel go only from their own click. Post may take every copy of the item in
-- view in its one PostItem (ledger 209: its quantity); each copy is booked by its GUID as it leaves the bags.
local FRESH, WAIT = 900, 10 -- a listing seen in a search or a Check counts for 15 min; a cancel waits 10 s
local DURS = { "2 h", "8 h", "24 h" } -- PostItem's duration index on Forever
local OWN_SORT = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
local AH_ONLY, BUSY = "Open the Auction House", "Busy: press again"
local NONE = {}
local CARDS = { "suggested", "quick", "fair", "usual" }
local LABEL = { suggested = "Suggested", quick = "Quick", fair = "Fair", usual = "Your usual" }
local COINS = { "coin-gold", "coin-silver", "coin-copper" }
-- a snapshot listing's time-left band (0-3), as the list says it and as its tooltip says it
local BAND = { [0] = "under 30 min left", "30 min-2 h left", "2-12 h left", "12-48 h left" }
local BAND_TIP = { [0] = "Short: under 30 minutes left", "Medium: 30 minutes to 2 hours left", "Long: 2 to 12 hours left",
  "Very long: 12 to 48 hours left" }
local ROOM = 284 -- the nearby list's height
local HEIGHT = { divider = 24, hrow = 24, hnote = 24 } -- every other line is 26
-- Your auctions' status chips (P3 12.3): text, fill, edge, text colour, check
local CHIP = { lowest = { "Lowest", "1e1b18", "ffd100", "ffd100", true }, undercut = { "Undercut", "2a1a00", "6b4a00", "ffb84a" },
  sold = { "Sold", "0f2207", "2d5a1a", "8fe36f", true }, unchecked = { "Not checked", "1e1b18", "4d4842", "c2bcb2" },
  cancelled = { "Cancelled", "1e1b18", "4d4842", "e6e0d6" } }

-- S (QF.sell): session memory. lows: ItemKey string -> { low, n, t } from every item search; owned: the last
-- GetOwnedAuctions(); view: "bags" or "auctions"; focus: the GUID in view (only setFocus writes it) and focusAt its
-- last index; armAt: Post waits until then (only holdPost writes it); choice / custom / showAll: per GUID, the card
-- picked, a typed price and "show all"; body: "nearby" or "history"; lineOffset: the list's scroll; page: the queue's
-- first row; said: the line under Post { text, colour, check, guid = the item whose post it is about (its outcome
-- shows over that item's last-scan words, 21.3) }; cap: Check's outcome in the caption; sort / order:
-- the Most profit order (GUIDs); posted: GUID -> a posted row's placeholder; pend: the one unresolved post; late:
-- posts released without a CREATED (60 s); released: GUID -> each of them, for its tile (P3 4.4); warn: the post
-- Blizzard asked to confirm (Confirm's OnClick reads it); live: GUID -> Check nearby now's set; liveItem: itemID ->
-- Check this item now's set; check: Check nearby now's wait; status: Your auctions' line; cancel: the cancel in
-- flight; cancelled: auctionIDs cancelled this visit; trace: the last post, for /qf stats; browsed: itemID -> { name,
-- ilvl } from Check nearby now's rows (GetItemKeyInfo's name, the key's item level), for items with no stored name.
-- seen: the item last in view with the AH open (21.1); auto: GUID -> that item's one automatic search { guid, row, kind,
-- k, sent, tok }, or { guid, row, k, stale } once it failed or timed out: the item in view's, and each sent one still
-- out after its item left view (it runs to its answer or its 5 s, so coming back gets the wait back); checked:
-- "near:<GUID>:<Levels>" / "item:<itemID>" -> GetTime() of the last check of that kind; noFresh: the same keys -> true
-- while that check's last automatic search had no answer;
-- moved: the automatic search just answered { guid, price } (its price shown while it waited); one: GUID -> true when
-- Post takes 1 of several copies (21.4); settle: { p, tok }, the released post of several a late CREATED booked a copy
-- of, whose other copies settle (21.5).
local S = { lows = {}, onLive = QF.hooks(), view = "bags", sort = "bag", armAt = 0, body = "nearby", lineOffset = 0,
  page = 1, choice = {}, custom = {}, showAll = {}, posted = {}, late = {}, released = {}, live = {}, liveItem = {},
  cancelled = {}, browsed = {}, checked = {}, noFresh = {}, one = {}, auto = {} }
QF.sell = S -- onLive(itemKey): after each item search answer (Price check)

local page, bagsView, aucView, confirm, pb -- pb: the one Post button
-- the header strip, the queue, the item header, the body, the price strip, empty bags, Your auctions, the notice bar
local T, Q, H, B, P, E, A, N = {}, {}, {}, {}, {}, {}, {}, {}
local rows = {} -- the queue: item, stack, posting and posted rows

local function m(c, mode) return QF.money(c, mode or "table") end
local function ex(c) return QF.money(c, "price") end -- every unit, no zero copper ("6g 67s", "9g 98s 99c")
local function colored(token, s) return "|cff" .. (C[token] or token) .. s .. "|r" end
local function ready() return C_AuctionHouse.IsThrottledMessageSystemReady() end
local function fresh(ks) local k = ks and S.lows[ks]; if k and QF.now() - k.t <= FRESH then return k end end
local function pctOf(p, fair) return math.floor(p / fair * 100 + 0.5) end
local function ago(s) return s < 60 and "just now" or ui.ago(s) end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
local function short(c) return (QF.money(c, "signed"):gsub("^%+", "")) end -- "1s", "50s", "3g 49s": no zero copper
local function partOf(key) return key and key:match("^%d+:(.+)$") or "0" end
-- How many lines s takes at 12 px in w px: a greedy word wrap at 6.6 px a character (a coin as two), the layout
-- preview's estimate. Limit: real Friz is a little narrower, so a tail that fits here fits in game; measure the
-- font string itself if a tail is ever dropped that would have fit.
local function lines12(s, w)
  s = s:gsub("|A.-|a", "~~"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local n, x, room = 1, 0, w / 6.6
  for word in s:gmatch("%S+") do
    if x > 0 and x + 1 + #word > room then n, x = n + 1, #word else x = x + (x > 0 and 1 or 0) + #word end
  end
  return n
end
-- What you keep if it sells: the price less the cut, less what you paid with the deposits already lost.
local function make(price, basis) if basis and price and price > 0 then return math.floor(price * (1 - QF.cut())) - basis end end

-- fn after sec seconds unless the token was stopped (an event came first, or a newer wait replaced it)
local function after(sec, fn)
  local t = {}
  C_Timer.After(sec, function() if not t.off then t.off = true; fn() end end)
  return t
end
local function stop(t) if t then t.off = true end end

-- Is this item (GUID) in any slot of the backpack and the four bags? Pure reads.
local function inBags(guid)
  for bag = 0, 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
      if loc:IsValid() and C_Item.GetItemGUID(loc) == guid then return true end
    end
  end
  return false
end

-- Is this row's item the one in Blizzard's own Sell tab slot? Blizzard keeps the location it was given (SetItem) and
-- never watches the bags, so that item posted or moved from here leaves its slot erroring on hover. Read only: the
-- frame's GetItem and nothing else, each step nil-safe (Blizzard's AH UI loads on demand).
local BLIZZ = "In Blizzard's Sell tab: post it there, or take it out"
local function inBlizzardSell(row)
  local ah = AuctionHouseFrame
  local sf = ah and ah.ItemSellFrame
  local loc = sf and sf.GetItem and sf:GetItem()
  return loc and loc.bagID == row.bag and loc.slotIndex == row.slot or false
end

local refresh, paint, arrive
local function live() if page and page:IsVisible() then refresh() end end

-- The notice bar's message for 8 s (a display timer; it sends nothing): "<name> is not in your bags".
local function notice(msg)
  stop(S.noteTok)
  S.note = msg
  S.noteTok = after(8, function() S.note = nil; if paint then paint() end end)
  paint()
end

-- Check's outcome in the body's caption for 8 s (a display timer; it sends nothing).
local function caption(text, tip)
  stop(S.capTok)
  S.cap = { text = text, tip = tip }
  S.capTok = after(8, function() S.cap = nil; if paint then paint() end end)
  paint()
end

-- Post waits 1 s (9.3): after a Post click, after every CREATED, after every focus change and after an automatic
-- search's answer that moves the price (21.3), each with its own repaint (which only reads and repaints). The only
-- writer of S.armAt.
local function holdPost() S.armAt = GetTime() + 1; C_Timer.After(1, function() if paint then paint() end end) end

-- The queue (5) -------------------------------------------------------------------------------------------------
local function indexOf(guid) for i, r in ipairs(rows) do if r.guid == guid then return i end end end
local function focusRow() local i = indexOf(S.focus); return i and rows[i] end
-- Is this GUID a copy of the unresolved post not booked yet (21.4: one post may take several copies)?
local function pendHas(guid)
  for _, c in ipairs(S.pend and (S.pend.copies or { S.pend }) or NONE) do if c.guid == guid and not c.booked then return true end end
  return false
end
local function posting(row) return row.kind == "posting" or pendHas(row.guid) end
local function postable(row) return row.kind == "item" and not posting(row) and not S.posted[row.guid] end
-- the nearest row from index i in direction dir that is an item not posted or posting
local function nearest(i, dir)
  for k = i + dir, dir > 0 and #rows or 1, dir do if postable(rows[k]) then return rows[k] end end
end

-- The queue's window from row first (5.3): rows and page tiles { page = its first row, text }, at most 6. Page starts
-- are 1, 6, 10, 14, ...: page 1 shows rows 1-5 and a next tile, a later page a previous tile, 4 rows and a next tile,
-- or the last 5 rows at most.
local function lastOf(n, first) return first == 1 and 5 or (n - first + 1 <= 5 and n or first + 3) end
local function pageOf(n, first)
  local out = {}
  if n <= 6 then
    for i = 1, n do out[i] = { i = i } end
    return out
  end
  if first > 1 then out[1] = { page = first == 6 and 1 or first - 4, text = "< 1-" .. (first - 1) } end
  local last = lastOf(n, first)
  for i = first, last do out[#out + 1] = { i = i } end
  if last < n then out[#out + 1] = { page = last + 1, text = (last + 1) .. "-" .. n .. " >" } end
  return out
end
local function pageFor(i, n)
  local first = 1
  while n > 6 and i > lastOf(n, first) do first = lastOf(n, first) + 1 end
  return first
end

-- The only writer of S.focus (9.4): Post waits 1 s, the body shows the listings from the top, the queue shows it.
local function setFocus(guid)
  if guid == S.focus then return end
  holdPost()
  S.focus, S.body, S.lineOffset = guid, "nearby", 0
  local i = indexOf(guid)
  if i then S.focusAt, S.page = i, pageFor(i, #rows) end
end

-- Posting (9) ---------------------------------------------------------------------------------------------------
-- A post released without a CREATED (no answer, an error, the AH closed): kept 60 s in S.late for a late CREATED.
-- A post with a copy booked, or a CREATED waiting for its copy, is never released: the server took it, and giveUp
-- books the copies that left at its 60 s (21.5).
local function release(msg)
  local p = S.pend
  if not p or p.n or p.ids then return end
  stop(p.tok)
  S.pend, S.warn = nil, nil
  for _, c in ipairs(p.copies or { p }) do -- every copy not booked, each its own post of 1 (21.5)
    if not c.booked then
      c.lateAt, c.of = GetTime(), p.copies and p -- a copy of a post of several knows that post (settleLate)
      S.late[#S.late + 1] = c
      S.released[c.guid] = c -- its tile stays a placeholder if the item has left (P3 4.4)
    end
  end
  if msg then S.said = { msg, "warn", guid = p.guid } end
  live()
end

-- One copy of post p booked (21.5): its tile a posted placeholder in place, and the log entry Data.lua (or pair, giveUp
-- or the settle) logs for it, so each copy is its own post with its own lot.
local function book(p, c)
  c.booked, p.n = true, (p.n or 0) + 1
  S.posted[c.guid] = { kind = "posted", guid = c.guid, bag = c.bag, slot = c.slot, dur = p.dur, price = p.buyout, name = p.name,
    link = p.link, key = p.key, id = p.id, icon = c.icon, quality = c.quality, at = GetTime(), m = c.m, lot = c.lot }
  return { link = p.link, key = p.key, name = p.name, amt = p.buyout, dep = p.dep, dur = p.dur, qty = 1 }
end
-- The first copy of post p not booked whose item has left the bags (a post of 1: itself).
local function left(p) for _, c in ipairs(p.copies or { p }) do if not c.booked and not inBags(c.guid) then return c end end end
-- Post p is booked: it resolves, and the focus moves on when a copy it booked is the item in view (9.5). Only p
-- itself leaves S.pend, never another post that shares its first copy; or, as P3, the post Blizzard asked to confirm
-- when copy c (just booked on an older post) is one of its items, as that item has made its auction.
local function finish(p, c)
  if S.pend and (S.pend == p or c and S.warn and pendHas(c.guid)) then stop(S.pend.tok); S.pend, S.warn = nil, nil end
  for _, x in ipairs(p.copies or { p }) do
    if x.booked and x.guid == S.focus then -- the next item after it that is not posted, posting or a stack; else before it
      local i = indexOf(S.focus)
      local nxt = i and (nearest(i, 1) or nearest(i, -1))
      if nxt then setFocus(nxt.guid) end
      break
    end
  end
  local n = p.n or 1 -- several: no duration (each tile shows it), so the longest names stay within 2 lines
  S.said = { n > 1 and ("Posted " .. n .. " × " .. p.name .. " at " .. ex(p.buyout) .. " each.")
    or ("Posted " .. p.name .. " for " .. DURS[p.dur] .. " at " .. ex(p.buyout) .. "."), "plus", true }
end
-- The CREATEDs of post p that came before any copy had left (p.ids) go, one each, to its copies as they are seen gone
-- from the bags (the bag update, giveUp), by GUID (21.5); the last copy booked resolves it.
local function pair(p)
  while p and p.ids and p.ids[1] and left(p) do
    local e = book(p, left(p))
    e.e, e.id = "post", table.remove(p.ids, 1)
    QF.logEvent(e)
    if p.n >= p.qty then finish(p) end
  end
end
-- 5 s after the click that sent the post (Post, or Confirm post): with no CREATED it is released (9.5). A post of
-- several waits for every copy's CREATED, Post held, until 60 s after that click (21.5); then, with none booked, it is
-- released, else it had one CREATED for the whole post: every other copy that has left the bags is booked and logged
-- here, and the copies still in the bags stay items. First the CREATEDs that came before their copy left go to the
-- copies gone (pair); one with no copy gone is logged unfilled, as Data.lua logs a post not ours. Limit: with one
-- CREATED per post Post stays held the 60 s; /qf stats counts the CREATEDs (checklist step 27), and once it shows which
-- Forever does this can book at once.
local function giveUp(p)
  local sent = GetTime()
  local function f()
    if S.pend ~= p then return end
    if p.copies and GetTime() < sent + 60 then p.tok = after(sent + 60 - GetTime(), f); return end
    pair(p)
    for _, id in ipairs(p.ids or NONE) do QF.logEvent({ e = "post", id = id }) end
    p.ids = nil
    if not p.n then return release("No answer from the server: check Your auctions.") end
    for _, c in ipairs(p.copies) do
      if not c.booked and not inBags(c.guid) then
        local e = book(p, c)
        e.e = "post"
        QF.logEvent(e)
      end
    end
    finish(p)
    live()
  end
  return f
end
-- A late CREATED booked a copy of a released post of several (21.5): when its late posts end, 60 s after the release
-- (at), or at once when the next Post is clicked or another post's late copy is booked, every other late copy of it
-- that has left the bags (and is not a copy of the pending post) is booked and logged here, and all its late posts
-- leave S.late, so none can take a later post's CREATED. Limit: a Post clicked after the release but before the
-- late CREATED is pending when it comes, so with one CREATED per post its own CREATED can still book an older late
-- copy; /qf stats (step 27) says which Forever does.
local function settleLate()
  local s = S.settle
  if not s then return end
  stop(s.tok)
  S.settle = nil
  for _, c in ipairs(S.late) do
    if c.of == s.p and not inBags(c.guid) and not pendHas(c.guid) then
      local e = book(s.p, c)
      e.e = "post"
      QF.logEvent(e)
    end
  end
  for i = #S.late, 1, -1 do if S.late[i].of == s.p then table.remove(S.late, i) end end
end
local function settleSoon(p, at)
  if S.settle and S.settle.p ~= p then settleLate() end
  if not S.settle then S.settle = { p = p, tok = after(at + 60 - GetTime(), function() settleLate(); finish(p); live() end) } end
end

-- Blizzard asked to confirm the pending post: Confirm post on the notice bar, 60 s, never an automatic confirm.
local function warned()
  local p = S.pend
  S.warn = p
  stop(p.tok)
  p.tok = after(60, function()
    if S.pend ~= p then return end
    S.pend, S.warn = nil, nil -- no auction exists without the confirm: dropped, not kept for a late CREATED
    S.said = { "Not confirmed: post it again to list it.", "warn", guid = p.guid }
    live()
  end)
end

local function disableAllPost()
  pb.post = nil
  pb:Disable()
end

-- The Post button's two scripts (rule 1). OnClick: only the PostItem call behind the slot and GUID reads of the
-- prepared table (nil while it may not post); PostClick: Post off and held 1 s at once, then the bookkeeping.
local function postOnClick(self) local p = self.post; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.PostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end

-- OnClick's guard passing means it called PostItem; failing with the item elsewhere in the bags means it moved
-- before the click (no call); failing with it nowhere means the call took it. A warning or an error during the call
-- itself fires before this, in the same frame (warnAt / errAt). The post is booked only at its CREATED.
local function postPostClick(self)
  local p = self.post
  local warn, err = S.warnAt == GetTime(), S.errAt == GetTime()
  S.warnAt, S.errAt = nil, nil
  if not p then return end -- OnClick read nil: it made no call
  disableAllPost(); holdPost() -- before any guard: a second click of a double-click hits a disabled button
  S.said = nil
  local here = p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid
  S.trace = { here = here, at = GetTime(), qty = p.qty }
  if not here and inBags(p.guid) then S.said = { "It moved in your bags: click Post again.", "warn", guid = p.guid }; return paint() end
  if err then S.said = { "The post failed: see Blizzard's message.", "warn", guid = p.guid }; return paint() end
  local x = {}
  for k, v in pairs(p) do x[k] = v end
  x.at, x.row = GetTime(), p.guid
  if p.qty > 1 then -- one record per copy it may take (21.4), each its own post of 1 if it is released
    x.copies = {}
    for _, r in ipairs(p.cands) do
      local c = {}
      for k, v in pairs(x) do c[k] = v end
      c.guid, c.bag, c.slot, c.loc, c.lot, c.m, c.icon, c.quality, c.row = r.guid, r.bag, r.slot, r.loc, r.lot, r.m, r.icon, r.quality, r.guid
      c.qty, c.copies = 1, nil
      x.copies[#x.copies + 1] = c
    end
  end
  S.pend = x
  settleLate() -- you moved on: a released post's other copies settle before this post's CREATED can come (21.5)
  if warn then warned() else x.tok = after(5, giveUp(x)) end
  refresh()
end

-- Which post a CREATED belongs to (Data.lua books it), never by order alone: the one unresolved post, or among it and
-- the released ones, the oldest with a copy that has left the bags; which copy, by its GUID (21.5). nil: not ours
-- (logged unfilled, filled from Refresh); false: a post of several with no copy gone yet (late posts or not), booked
-- by pair. Every CREATED holds Post first; ours moves the focus on, after its last copy, when it is still the one in
-- view (9.5).
function QF.claimPost(auctionID)
  holdPost() -- before anything that can refresh: the next item never has Post enabled at once
  local now = GetTime()
  if S.trace then S.trace.created = (S.trace.created or 0) + 1 end -- every CREATED since the last click (/qf stats)
  for i = #S.late, 1, -1 do if now - S.late[i].lateAt > 60 then table.remove(S.late, i) end end
  local pend = not S.warn and S.pend
  local list = {}
  if pend then list[1] = pend end
  for _, p in ipairs(S.late) do list[#list + 1] = p end
  local p
  if #list == 1 and list[1] == S.pend then
    p = S.pend -- Limit: a Blizzard Sell tab post in the same 0.3 s would be booked as ours; /qf stats tells if a bag read can decide
  else
    table.sort(list, function(a, b) return a.at < b.at end)
    for _, x in ipairs(list) do if left(x) then p = x; break end end
    p = p or pend and pend.copies and pend -- nothing of ours gone yet: the pending post of several keeps the ID (21.5)
  end
  if not p then return nil end
  -- One item makes one auction: its newest post (a retry after a failure) is booked, and every older post of any of
  -- its copies dropped (a failed post of several left one late post of 1 per copy).
  if pend and pendHas(p.guid) then p = pend else for _, x in ipairs(S.late) do if x.guid == p.guid then p = x end end end
  for _, x in ipairs(p.copies or { p }) do
    for i = #S.late, 1, -1 do if S.late[i].guid == x.guid then table.remove(S.late, i) end end
  end
  local c = left(p) or not p.copies and p -- the copy that left the bags (a post of 1: itself, even before it leaves)
  if S.trace then S.trace.gone, S.trace.after = c and not inBags(c.guid), now - p.at end
  if not c then -- a post of several and no copy gone yet (the CREATED came first): its ID waits for one (pair)
    p.ids = p.ids or {}
    p.ids[#p.ids + 1] = auctionID
    return false -- Data.lua logs nothing now
  end
  local q = p.of or p -- a late copy of a post of several is booked on that post, whose other copies then settle
  local e = book(q, c)
  if p.of then settleSoon(q, p.lateAt); finish(q, c)
  elseif q.n >= (q.qty or 1) or S.pend ~= q then finish(q, c) end -- else more copies to come: Post held (giveUp's 60 s)
  live()
  return e
end

-- Bags (P3 4) -----------------------------------------------------------------------------------------------------
-- Every sellable item in bag order (bound and AH-refused items hidden), stackables as greyed rows, each posted row's
-- placeholder in its old slot before what fills it now, the posting row's and a released post's too once its item has
-- left. The ledger's unposted lots go to the items of their name (and link key), oldest first, in bag order. Pure
-- reads, no request.
local function scanBags()
  local led, open = QF.ledger(), QF.ahOpen
  local want, taken, out, at, used = {}, {}, {}, {}, {}
  for _, lot in ipairs(led.open) do
    if not lot.posted then
      want[lot.name] = want[lot.name] or {}
      table.insert(want[lot.name], lot)
    end
  end
  local held, seen = {}, {}
  for _, p in pairs(S.posted) do held[#held + 1], seen[p.guid] = p, true end
  -- the pending post's and every released one's (an error or the timeout may come before the item leaves): a row
  -- whose item has left never vanishes, so a second click never lands on the next row. Limit: an item that failed
  -- to post and then leaves another way (vendor, bank) also stays a placeholder until the page hides or the AH closes
  local function hold(pd)
    if seen[pd.guid] or inBags(pd.guid) then return end
    seen[pd.guid] = true
    held[#held + 1] = { kind = "posting", guid = pd.guid, bag = pd.bag, slot = pd.slot, dur = pd.dur, price = pd.buyout,
      name = pd.name, link = pd.link, key = pd.key, id = pd.id, icon = pd.icon, quality = pd.quality, at = pd.at, m = pd.m, lot = pd.lot }
  end
  for _, c in ipairs(S.pend and (S.pend.copies or { S.pend }) or NONE) do if not c.booked then hold(c) end end
  for _, pd in pairs(S.released) do hold(pd) end
  table.sort(held, function(a, b) return a.at < b.at end)
  for _, p in ipairs(held) do
    local k = p.bag .. ":" .. p.slot
    at[k] = at[k] or {}
    table.insert(at[k], p)
  end
  for bag = 0, 4 do -- the backpack and four bags
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      for _, p in ipairs(at[bag .. ":" .. slot] or NONE) do out[#out + 1], used[p] = p, true end
      local it = C_Container.GetContainerItemInfo(bag, slot)
      local link = it and not it.isBound and it.hyperlink
      local loc = link and ItemLocation:CreateFromBagAndSlot(bag, slot)
      if loc and not (open and not C_AuctionHouse.IsSellItemValid(loc, false)) then -- false: no Blizzard error
        local guid = C_Item.GetItemGUID(loc)
        if guid and not S.posted[guid] then
          local key = QF.keyFromLink(link)
          local id = key and Core.itemIDFromKey(key) or it.itemID
          local name = QF.itemName(link) or ("Item " .. tostring(id))
          local stack = (it.stackCount or 1) > 1 or (select(8, C_Item.GetItemInfo(link)) or 1) > 1
            or (open and C_AuctionHouse.GetItemCommodityStatus(loc) == Enum.ItemCommodityStatus.Commodity)
          local row = { kind = stack and "stack" or "item", bag = bag, slot = slot, loc = loc, guid = guid, link = link, key = key,
            id = id, name = name, icon = it.iconFileID, quality = it.quality, count = it.stackCount or 1 }
          local logged = led.links[name]
          if key and (not logged or QF.keyFromLink(logged) == key) then
            taken[name] = (taken[name] or 0) + 1
            row.lot = want[name] and want[name][taken[name]]
          end
          out[#out + 1] = row
        end
      end
    end
  end
  for _, p in ipairs(held) do if not used[p] then out[#out + 1] = p end end -- its slot is gone (a bag swapped)
  return out
end

-- Pricing (P3 5, 6; 6.2) ------------------------------------------------------------------------------------------
-- L: every similar listing within opt.sim levels (decision 1 A: the Levels setting never moves a price), yours left
-- out (7.2): Check nearby now's live set while fresh and at least that wide, else the last scan's; Check this item
-- now's live listings in place of the base item's own. same: your suffix (P3 5.2).
local function listings(row, fx, c)
  local x, now = QF.db.opt.sim, QF.now()
  local lv = S.live[row.guid]
  if lv and (now - lv.at > FRESH or lv.x < x) then lv = nil end
  local li = S.liveItem[row.id]
  if li and now - li.at > FRESH then li = nil end
  local snap = QF.similarListings(row.id, fx, x, c)
  local part, sfx, at = partOf(row.key), QF.sfxOfKey(row.key), fx.req or fx.ilvl
  local L = {}
  local function add(e)
    if e.mine then return end
    local same
    if part ~= "0" then same = e.part == part or (sfx ~= nil and e.sfx == sfx) else same = e.id == row.id and e.part == "0" end
    L[#L + 1] = { p = e.p, same = same, base = e.id == row.id, id = e.id, sfx = e.sfx, n = e.n }
  end
  if lv then
    for _, e in ipairs(lv.list) do
      if not (li and e.id == row.id) and e.lvl and at and math.abs(e.lvl - at) <= x then add(e) end
    end
  else
    for _, e in ipairs(snap.list) do if not (li and e.id == row.id) then add(e) end end
  end
  for _, e in ipairs(li and li.list or NONE) do add(e) end
  table.sort(L, function(a, b) return a.p < b.p end)
  return L, lv or snap, li
end

-- A row's model: its facts, fair value, L, the pricing r, the card points, its basis and last sale. The price counts
-- your suffix only (Sell spec 23.5): L = the similar listings with same set.
local function model(row, c, led, now)
  local fx = QF.factsFor(row.id)
  fx.sfx = QF.sfxOfKey(row.key)
  local all, src, li = listings(row, fx, c)
  local L = {}
  for _, e in ipairs(all) do if e.same then L[#L + 1] = e end end
  local _, _, _, _, f = QF.market(row.key, row.id, c)
  local basis = row.lot and row.lot.cost + row.lot.sunk
  local last, sold = Core.lastSale(led.flips, row.key, now)
  local r = Core.sellPrice({ fair = f.v, L = L, last = last, markup = S.markup, basis = basis, vendor = fx.vendor, cut = QF.cut(),
    copperOK = c.copperOK })
  local pts = {}
  for _, p in ipairs(Core.sellChoices(r)) do pts[p[1]] = p[2] end
  local at, x = fx.req or fx.ilvl, QF.db.opt.sim
  return { f = f, fx = fx, L = L, src = src, li = li, r = r, pts = pts, basis = basis, last = last, sold = sold,
    part = partOf(row.key), sfx = fx.sfx, gear = Core.simGroup(fx.class, fx.sub, fx.inv, fx.q) ~= nil,
    range = at and ((fx.req and "req. " or "ilvl ") .. (at - x) .. "-" .. (at + x)) }
end

-- The price a row shows and the card it is (nil: a typed price): the pending post's, a placeholder's, a typed one,
-- the chosen card's, else Suggested (a card a row hasn't got shows Suggested).
local function priceOf(row)
  if pendHas(row.guid) then return S.pend.buyout, S.pend.chosen end
  if row.kind ~= "item" then return row.price, nil end
  local typed = S.custom[row.guid]
  if typed then return typed, nil end
  local card = S.choice[row.guid] or "suggested"
  if row.m.pts[card] then return row.m.pts[card], card end
  return row.m.pts.suggested, "suggested"
end

-- Was the chosen point's own value under the floor (so it shows the floor)?
local function held(r, chosen)
  local raw = chosen == "suggested" and r.target or chosen and r[chosen]
  return raw ~= nil and raw < r.floor
end

-- The row's item is still in the slot it was read from. The AH item calls (CalculateItemDeposit, IsSellItemValid,
-- GetItemCommodityStatus) raise a Usage error on a slot that has gone empty (posted, moved), which a repaint can
-- meet before the bag rescan, so every such call on a stored row checks this first (scanBags builds its own
-- location from an occupied slot in the same pass).
local function inSlot(row)
  return row.loc and row.loc:IsValid() and C_Item.GetItemGUID(row.loc) == row.guid
end

local function depositOf(row, dur)
  local d = QF.ahOpen and inSlot(row) and C_AuctionHouse.CalculateItemDeposit(row.loc, dur, 1)
  return d or QF.deposit(row.m and row.m.fx.vendor or select(11, C_Item.GetItemInfo(row.link)), dur)
end

-- The copies one Post may take (21.4): the item in view, then the queue's other rows with its link key (the same
-- item and suffix) that are not posted, posting or in Blizzard's Sell slot; and how many: all of them when Blizzard's
-- count (GetAvailablePostCount, nil-safe) is exactly ours, so every copy leaves and nothing else can; else 1.
local function copiesOf(row)
  local cs = { row }
  if not (postable(row) and row.key and QF.ahOpen and inSlot(row)) then return cs, 1 end
  for _, r in ipairs(rows) do
    if r ~= row and r.key == row.key and postable(r) and not inBlizzardSell(r) then cs[#cs + 1] = r end
  end
  local f, n = C_AuctionHouse.GetAvailablePostCount, nil
  if #cs > 1 and f then n = f(row.loc) end
  return cs, n == #cs and #cs > 1 and n or 1
end

-- "plate legs" (the type and slot), or "listings of this item" for other goods.
local function nounOf(mm)
  local fx = mm.fx
  if not mm.gear then return "listings of this item" end
  local ty = C_Item.GetItemSubClassInfo(fx.class, fx.sub)
  local slot = ui.NOUNS[fx.inv]
  if fx.class ~= 4 then return ty and ty:lower() or "weapons" end
  return ((ty and ty ~= "") and (ty:lower() .. " ") or "") .. (slot or "items")
end

-- "No price: 2 similar items, no history" without its "No price" (as UI.lua's whyWords).
local function whyWords(f) return (QF.fairWhy(f):gsub("^No price: ", ""):gsub("^No price · ", "")) end

-- Names, with no item-info request (7.7) ------------------------------------------------------------------------
-- itemID -> base name from the ledger's links (a name with its suffix name taken off the end), once per ledger table.
local baseMemo = {}
local function baseNames(led)
  if baseMemo.led == led then return baseMemo.map end
  local map = {}
  for name, link in pairs(led.links) do
    local key = QF.keyFromLink(link)
    local id = key and Core.itemIDFromKey(key)
    if id and not map[id] then
      local sfx = QF.sfxOfKey(key)
      if not key:find(":") then map[id] = name
      elseif sfx and name:sub(-#sfx - 1) == " " .. sfx then map[id] = name:sub(1, -#sfx - 2) end
    end
  end
  baseMemo.led, baseMemo.map = led, map
  return map
end
-- The ledger's name, else the client's only when it is cached, else a browse row's (S.browsed), else "Plate legs,
-- req 54, item 250591".
local function nameOf(id)
  local n = baseNames(QF.ledger())[id]
  if n then return n end
  if C_Item.IsItemDataCachedByID(id) then
    n = C_Item.GetItemInfo(id)
    if n then return n end
  end
  if S.browsed[id] and S.browsed[id].name then return S.browsed[id].name end
  local fx = QF.factsFor(id, nil, nil, true) -- db.items only: no client read
  local ty = fx.class and C_Item.GetItemSubClassInfo(fx.class, fx.sub)
  local slot = fx.inv and fx.inv > 0 and C_Item.GetItemInventorySlotInfo(fx.inv)
  local what = (ty and ty ~= "" and ty or "Item") .. (slot and slot ~= "" and (" " .. slot:lower()) or "")
  return what .. (fx.req and (", req " .. fx.req) or "") .. ", item " .. id
end

-- Nearby listings (7.4) -----------------------------------------------------------------------------------------
-- The focused row's groups at price, your suffix only (ledger 207): group 1 from Check this item now's set while
-- fresh, else Check nearby now's for this range, else the last scan; group 3 from the last scan within
-- opt.sellRange, with the browse's rows over it. Pure reads.
local function nearbyOf(row, price)
  local mm, x, now = row.m, QF.db.opt.sellRange, QF.now()
  local fx = mm.fx
  local snap = QF.similarListings(row.id, fx, x, QF.ctx())
  local lv = S.live[row.guid]
  if not (lv and now - lv.at <= FRESH and lv.x == x) then lv = nil end
  local li = S.liveItem[row.id]
  if li and now - li.at > FRESH then li = nil end
  -- a browse row with itemSuffix 0 of an item with suffixes groups its variants (FIX1_SPEC): it says nothing of your
  -- suffix, so it is left out, and the browse speaks for this item only with a row that is not grouped (or none)
  local function grouped(e) return mm.part ~= "0" and e.part == "0" end
  local g, p = false, false
  for _, e in ipairs(lv and lv.list or NONE) do if e.id == row.id then if grouped(e) then g = true else p = true end end end
  local byLive = lv and (p or not g)
  local own, sim, other = {}, {}, lv and {} or nil
  for _, e in ipairs(snap.list) do
    if e.id ~= row.id then sim[#sim + 1] = e elseif not (li or byLive) then own[#own + 1] = e end
  end
  for _, e in ipairs(lv and lv.list or NONE) do
    if grouped(e) then -- left out: never another suffix
    elseif e.id ~= row.id then other[#other + 1] = e
    elseif not li then
      if mm.sfx and e.sfx == mm.sfx and e.part ~= mm.part then -- a browse row names its suffix by id ("~N"): yours by name
        local x = {}
        for k, v in pairs(e) do x[k] = v end
        e, x.part = x, mm.part
      end
      own[#own + 1] = e
    end
  end
  for _, e in ipairs(li and li.list or NONE) do own[#own + 1] = e end
  local nb = Core.sellNearby({ id = row.id, part = mm.part, sfx = mm.sfx, lvl = fx.req or fx.ilvl, ilvl = fx.req == nil,
    price = price or 0, posted = row.kind == "posted", simX = QF.db.opt.sim, range = x, own = own, sim = sim, live = other,
    showAll = S.showAll[row.guid], money = function(c, mode) return QF.money(c, mode == "exact" and "price" or mode) end })
  nb.snap, nb.lv, nb.li = snap, lv, li
  local at = fx.req or fx.ilvl
  nb.range = at and ((fx.req and "req. " or "ilvl ") .. (at - x) .. "-" .. (at + x))
  return nb
end

-- The list's lines for Nearby listings (7.5): group 1, then group 3 with the divider (your suffix only).
local function nearbyLines(row, nb)
  local out = {}
  local function add(it) out[#out + 1] = it end
  if row.kind == "stack" then
    add({ kind = "note", text = "Nothing to compare: stacks are priced in Blizzard's Sell tab." })
    return out
  end
  if nb.snap.stale and not (nb.lv or nb.li) then
    add({ kind = "note", warn = true, text = (QF.db.snap[QF.house()] and "No scan in the last 3 days" or "No scan yet")
      .. ": press Scan, or Check nearby now for live prices." })
    return out
  end
  add({ kind = "g1", g = nb.g1 })
  for _, l in ipairs(nb.g1.lines) do add(l) end
  add({ kind = "g3", g = nb.g3 })
  if not QF.db.opt.sellFold3 then
    if not row.m.gear then
      add({ kind = "note", text = "Similar items are compared for armor and weapons only." })
    elseif nb.g3.items == 0 then
      add({ kind = "note", text = nb.g3.none .. " Widen the levels or Check nearby now." })
    else
      for i, l in ipairs(nb.g3.lines) do l.k = i; add(l) end
    end
  end
  return out
end

-- History (10): listing prices per scan day (kept per base item, so every suffix), then your sales, this one's log
-- lines and the sales seen in scans, of your suffix only (ledger 210; the price model is by suffix too, spec 23).
local function historyLines(row)
  local out, db, house, today, led = {}, QF.db, QF.house(), QF.today(), QF.ledger()
  local part, sfx = partOf(row.key), QF.sfxOfKey(row.key)
  local which = part == "0" and "no suffix" or sfx or "your suffix"
  local none = part == "0" and "No sales yet." or "No sales of this suffix yet."

  local function head(t) out[#out + 1] = { kind = "hhead", text = t } end
  local function note(t) out[#out + 1] = { kind = "hnote", text = t } end
  local function hrow(a, b, l1, m1, l2, m2) out[#out + 1] = { kind = "hrow", a = a, b = b, l1 = l1, m1 = m1, l2 = l2, m2 = m2 } end
  local function day(t) return date("%b %d", t) end
  local function noon(d) return d * 86400 + 43200 end -- a scan day's date anywhere
  head("Listing prices at your scans · this item, every suffix (listings, not sales)")
  local days = {}
  for _, p in ipairs(Core.decode(db.h[house][tostring(row.id)])) do if p.d > today - 7 and p.n > 0 then days[#days + 1] = p end end
  table.sort(days, function(a, b) return a.d > b.d end)
  for _, p in ipairs(days) do hrow(day(noon(p.d)), p.n .. " listed", "lowest", ex(p.min), "median", ex(p.med)) end
  if #days == 0 then note("Not listed in your scans in the last 7 days.") end
  head("Your sales of this item · " .. which)
  local n = 0
  for i = #led.flips, 1, -1 do
    local f = led.flips[i]
    if f.key == row.key then -- this item and suffix (as Core.lastSale)
      n = n + 1
      hrow(day(f.sellT), f.name, f.ask and "sold" or nil, f.ask and ex(f.ask) or nil, nil, ui.signed(f.profit))
    end
  end
  if n == 0 then note(none) end
  head("This one in your log")
  n = 0
  for _, e in ipairs(led.events or NONE) do
    if e.name == row.name then
      n = n + 1
      if e.e == "buy" then hrow(day(e.t), "Bought", nil, nil, nil, e.amt and ex(e.amt))
      elseif e.e == "post" then hrow(day(e.t), "Posted" .. (e.fair and (" (fair value then " .. m(e.fair) .. ")") or ""), nil, nil, nil, e.amt and ex(e.amt))
      elseif e.e == "sold" then hrow(day(e.t), "Sold", nil, nil, nil, e.amt and ex(e.amt))
      elseif e.e == "cancel" then note(day(e.t) .. " · Cancelled: it came back by mail")
      elseif e.e == "expired" then note(day(e.t) .. " · The post expired and the item came back to your bags")
      else n = n - 1 end
    end
  end
  if n == 0 then note("Nothing logged for this one yet.") end
  head("Sales seen in your scans (14 days) · " .. which)
  local seen = Core.salesList(db.sales[house] and db.sales[house][tostring(row.id)], today)
  n = 0
  for i = #seen, 1, -1 do
    local s = seen[i]
    if s.g == part then n = n + 1; hrow(day(noon(s.d)), "sold", nil, ex(s.p)) end
  end
  if n == 0 then note(none) end
  return out
end

-- The reason (8.2) ----------------------------------------------------------------------------------------------
local function quoted(s) return '"' .. s .. '"' end

-- The Suggested tail from group 1 (items with a suffix, no rival).
local function tailOf(row, price, nb)
  local sfx = row.m.sfx
  if row.m.part == "0" or not sfx or not nb or nb.snap.stale and not (nb.lv or nb.li) then return "" end
  local g = nb.g1
  if g.onlyYours then return " Only yours is listed with " .. quoted(sfx) .. "." end
  if g.n == 0 then return " No other " .. quoted(sfx) .. " is listed." end
  if g.cheapest >= price then return " The other " .. quoted(sfx) .. " is above you, at " .. ex(g.cheapest) .. "." end
  -- this exact item listed always sets the price (214), so a cheaper one here is from another check than the price's
  return " The cheaper " .. quoted(sfx) .. " at " .. ex(g.cheapest) .. " is not in the listings this price counts."
end

-- The one sentence under the boxes: its text and whether it is amber.
local function whyOf(row, price, chosen, nb, extra) -- extra: room kept for 21.4's total
  if row.kind == "stack" then
    return "QuickFlips posts one item per click. Stacks need Blizzard's own quantity box, so they stay in Blizzard's Sell tab."
  end
  if row.kind == "posted" then
    return "Posted for " .. DURS[row.dur] .. " at " .. ex(row.price) .. ". Its tile keeps its place with a check, so nothing moves under the mouse."
  end
  if posting(row) then
    return "Posting for " .. DURS[row.dur or S.pend.dur] .. " at " .. ex(price) .. ": waiting for the server. Its tile keeps its place."
  end
  local mm = row.m
  local r, f = mm.r, mm.f
  if not chosen then
    if not price or price < 1 then return "Enter a price in the boxes, or click a choice above." end
    if price < r.floor then
      return (mm.basis and ("Below break-even (" .. ex(r.floor) .. "): you would lose money.")
        or ("Below the vendor price (" .. ex(r.floor - 1) .. "): a vendor pays more.")) .. " Click a choice above to go back to a suggestion.", true
    end
    return "Your own price" .. (r.fair and (", " .. pctOf(price, r.fair) .. "% of fair value " .. m(r.fair)) or "")
      .. ". Click a choice above to go back to a suggestion."
  end
  local scan = (mm.src.full ~= nil or mm.li) and "just now" or "at your last scan"
  if chosen == "suggested" and r.step == 1 then
    return "No fair value yet (" .. whyWords(f) .. (mm.range and (" at " .. mm.range) or "") .. "), so it is kept under 3 in 4 of the "
      .. #mm.L .. " similar listings" .. (mm.range and (" in " .. mm.range) or "") .. ".", true
  elseif chosen == "suggested" and r.step == 2 then
    return "No fair value yet (" .. whyWords(f) .. "): 1s under its cheapest listing " .. scan .. ", " .. ex(r.cheapest) .. ".", true
  elseif chosen == "suggested" and r.step == 3 then
    local scanned = QF.db.snap[QF.house()] -- none yet: say Scan (2 lines at 464 px)
    return (scanned and "No fair value" or "No scan yet") .. " and nothing similar listed: it starts at "
      .. (mm.basis and "break-even, " or "the vendor price + 1c, ")
      .. ex(price) .. (scanned and ". Set the price yourself." or ". Press Scan, or set the price yourself."), true
  end
  -- ledger 214: this exact item listed sets Suggested, and Quick when it is the lower
  if r.exact and (chosen == "suggested" or chosen == "quick" and r.quick == r.exact - 100) then
    local n, at = r.exactN, ex(r.exact)
    local s = chosen == "quick" and ("Quick: 1s under the cheapest of this exact item, " .. at)
      or n == 1 and ("1 of this exact item is listed at " .. at) or (n .. " of this exact item are listed from " .. at)
    if held(r, chosen) then
      return s .. (r.exact < r.floor and ", under " or ", within 1s of ") .. (mm.basis
        and ("your break-even " .. ex(r.floor) .. ", so it is held at break-even.") or "the vendor price + 1c, so it is held there."), true
    end
    return s .. (chosen == "quick" and "." or n == 1 and ", so it goes 1s under it." or ", so it goes 1s under them.")
  end
  if held(r, chosen) and r.fair then
    if mm.basis then return "Fair value " .. m(r.fair) .. " is under what you paid (" .. m(mm.basis) .. "), so it is held at break-even, " .. ex(price) .. ".", true end
    return "Fair value " .. m(r.fair) .. " is under what a vendor pays, so it is held at the vendor price + 1c, " .. ex(price) .. ".", true
  end
  if chosen == "quick" then
    if r.quickCap then return "Quick: never above Suggested, so it is " .. ex(price) .. " too." end
    if r.quick < r.fair then return "Quick: 1s under the cheapest similar listing at 80% of fair value or more. Sells fastest, makes least." end
    return "Quick: no similar listing is at 80% of fair value or more, so Quick is fair value, " .. m(r.fair) .. "."
  elseif chosen == "fair" then -- what drove it (23.4) in 2 lines, else its short words (the card's tooltip has all)
    local s = "Fair value " .. m(f.v) .. ", " .. f.ev .. " evidence: "
    local long = s .. QF.fairSources(f, true) .. "."
    if lines12(long, 464) <= 2 then return long end
    return s .. QF.fairSources(f) .. "."
  elseif chosen == "usual" then
    if r.usualWhy == "last" then return "Your usual: your last sale of this item and suffix, " .. ex(price) .. "." end
    return "Your usual: " .. ("%.2fx"):format(S.markup) .. " fair value " .. m(r.fair)
      .. (S.markupDefault and " (a default until 10 of your sales record fair value)" or "") .. ", " .. ex(price) .. "."
  end
  local u = r.usual
  if r.rival then
    local sfx, s = mm.sfx, nil
    local who = "Another listing of this item"
    if mm.part ~= "0" then
      who = "Another " .. quoted(sfx or "of your suffix")
      for _, e in ipairs(mm.L) do
        if e.same and e.p == r.rival then
          if not e.base then who = nameOf(e.id) .. " " .. quoted(e.sfx or sfx or "of your suffix") end
          break
        end
      end
    end
    s = who .. " is listed at " .. ex(r.rival) .. ", so it goes 1s under it"
    if lines12(s .. "; your usual " .. ex(u) .. " would sit above it." .. extra, 464) <= 2 then return s .. "; your usual " .. ex(u) .. " would sit above it." end
    return s .. "."
  end
  local s
  if r.counted < 3 then
    s = (r.counted == 0 and "No similar listing" or ("Only " .. plural(r.counted, "similar listing"))) .. " counted, too few to compare: your usual " .. ex(u) .. "."
  elseif r.fairFloor then
    s = "Held at fair value: your usual " .. ex(u) .. " is over the top quarter (" .. ex(r.cap) .. ") of " .. r.counted .. " similar listings."
  elseif r.capped then
    s = "Kept 1s under the top quarter (" .. ex(r.cap) .. ") of " .. r.counted .. " similar listings, down from your usual " .. ex(u) .. "."
  else
    s = "Your usual " .. ex(u) .. " stands: it is under the top quarter (" .. ex(r.cap) .. ") of " .. r.counted .. " similar listings."
  end
  local tail = tailOf(row, price, nb)
  if lines12(s .. tail .. extra, 464) <= 2 then return s .. tail end
  return s
end

-- The line under Post (9.6): text, colour, whether the check shows.
local function statusOf(row, blizz, price, qty)
  if not QF.ahOpen then return "Open the Auction House to post.", "sec" end
  if row.kind == "stack" then return "Stacks are posted in Blizzard's Sell tab.", "sec" end
  if posting(row) or S.pend and S.pend.guid == row.guid then -- its first copy may be booked before the others (21.5)
    return "Waiting for the server to confirm. Nothing else posts meanwhile.", "body"
  end
  if blizz then return "In Blizzard's own Sell slot: post it there, or take it out first.", "warn" end
  local a, said = row.kind == "item" and S.auto[row.guid], S.said -- its one automatic search (21.3); a posted tile has none
  if a and not a.stale then
    return (a.kind == "near" and "Checking nearby..." or "Checking this item...") .. " Post unlocks with the answer, within seconds.", "body"
  end
  -- what became of this item's own post comes before the last-scan words; any other line after them
  if said and (said.guid == row.guid or not a) then return said[1], said[2], said[3] end
  if a then return "No fresh answer: the prices are from your last scan.", "warn" end
  if row.kind == "posted" then return "Posted. Pick another item above, or Next.", "plus" end
  if qty > 1 and price then return qty .. " auctions for " .. DURS[QF.db.opt.sellDur] .. ", " .. ex(price * qty) .. " in all. Then the next item comes up.", "sec" end
  return "1 auction for " .. DURS[QF.db.opt.sellDur] .. ". Once it is confirmed, the next item comes up.", "sec"
end

-- Post's prepared table and its label (9.2): the only writer of pb.post besides disableAllPost. Every condition of
-- P3 11.2 holds and GetTime() >= S.armAt, else nil, the button off and its label says why.
local function arm(row, price, chosen, blizz, cs, qty)
  local dur, kind, a, mv = QF.db.opt.sellDur, row.kind, S.auto[row.guid], S.moved
  local label, why, dep
  S.moved = nil -- the automatic search just answered: a price it moved holds Post 1 s, as nothing moves under the mouse
  if mv and mv.guid == row.guid and mv.price ~= price then holdPost() end
  if not QF.ahOpen then label, why = AH_ONLY, AH_ONLY
  elseif kind == "stack" then label, why = "Stack: use Blizzard's tab", "QuickFlips posts one item per click. Stacks need Blizzard's own quantity box."
  elseif posting(row) or S.pend and S.pend.guid == row.guid then label, why = "Posting...", "Waiting for the server to confirm this post."
  elseif kind == "posted" then label, why = "Posted " .. DURS[row.dur], "Already posted."
  elseif S.pend or S.warn then label, why = "Waiting for the last post", "Waiting for the last post to be confirmed."
  elseif blizz then label, why = "In Blizzard's Sell tab", BLIZZ
  elseif a and not a.stale then -- 21.3
    a.price = price -- the price shown while it waits
    label, why = "Checking...", "Post waits for the latest listings (the one search this item sent by itself), 5 s at most once it is sent."
  elseif GetTime() < S.armAt then
    label, why = "Ready in 1 s", "Post waits 1 s after a post and after the item in view changes, so a double-click can never post this one."
  elseif not ready() then label, why = "Busy: a moment", "Busy: the Auction House needs a moment"
  elseif not price or price < 1 then label, why = "Enter a price", "Enter a price"
  else
    dep = depositOf(row, dur)
    if GetMoney() < dep * qty then label, why = "Not enough gold", "Not enough gold for the " .. m(dep * qty) .. " deposit"
    elseif not inSlot(row) then label, why = "It moved in your bags", "It moved in your bags: wait a moment"
    elseif not (C_AuctionHouse.IsSellItemValid(row.loc, false)
      and C_AuctionHouse.GetItemCommodityStatus(row.loc) == Enum.ItemCommodityStatus.Item) then
      label, why = "Blizzard won't take it", "Blizzard won't take this item"
    end
  end
  pb.post = not why and { loc = row.loc, guid = row.guid, dur = dur, buyout = price, dep = dep, link = row.link,
    key = row.key, id = row.id, name = row.name, bag = row.bag, slot = row.slot, icon = row.icon, quality = row.quality, m = row.m,
    chosen = chosen, lot = row.lot, qty = qty, cands = qty > 1 and cs or nil } or nil
  pb:SetEnabled(pb.post ~= nil)
  pb:SetText(label or (qty > 1 and ("Post all " .. qty) or ("Post · " .. ex(price))))
  pb.tooltipText = why or (qty > 1 and ("Posts all " .. qty .. " copies for " .. DURS[dur] .. " at " .. ex(price) .. " each, "
    .. ex(price * qty) .. " in all. AH action: 1 post of " .. qty .. " auctions.")
    or ("Posts this one item for " .. DURS[dur] .. " at " .. ex(price) .. ". AH action: 1 auction."))
  pb.check:SetShown(kind == "posted")
end

-- Your auctions (P3 12, unchanged) --------------------------------------------------------------------------------
local function unitPrice(amount, qty) return math.floor(amount / math.max(qty or 1, 1)) end
local function aucName(a) return a.itemLink and QF.itemName(a.itemLink) or ("Item " .. a.itemKey.itemID) end
-- Items for Price check and Blizzard's search box (ledger 280, 281): a bag row with its suffix, an auction.
local function rowItem(row)
  return row and { name = row.name, link = row.link, key = row.key, sfx = row.m and row.m.part ~= "0" and row.m.sfx or nil }
end
local function aucItem(a)
  return { name = aucName(a), link = a.itemLink, key = a.itemLink and QF.keyFromLink(a.itemLink) or tostring(a.itemKey.itemID) }
end

-- sold / lowest / undercut against the lowest other listing an item search showed in the last 15 min, else
-- unchecked; cancelled for one cancelled this visit
local function statusOfAuction(a)
  local yours = a.buyoutAmount and unitPrice(a.buyoutAmount, a.quantity)
  if a.status == Enum.AuctionStatus.Sold then return "sold", yours end -- its price stays on its row, in sec
  local k = fresh(Core.itemKeyString(a.itemKey))
  if S.cancelled[a.auctionID] then return "cancelled", yours, k end
  if not (yours and k) then return "unchecked", yours end
  return (not k.low or yours <= k.low) and "lowest" or "undercut", yours, k
end

-- What Check next walks: active owned items with a buyout, one per ItemKey, not commodities (an item search can't
-- price them); and which is next: the first with no check in 15 min, else the oldest check. k: how many are fresh.
local function checkList()
  local list, seen, nxt, oldest, k = {}, {}, nil, nil, 0
  for _, a in ipairs(S.owned or NONE) do
    local ks, it = Core.itemKeyString(a.itemKey), QF.ahOpen and C_AuctionHouse.GetItemKeyInfo(a.itemKey)
    if a.status ~= Enum.AuctionStatus.Sold and not S.cancelled[a.auctionID] and a.buyoutAmount and not seen[ks]
      and not (it and it.isCommodity) then
      seen[ks] = true
      list[#list + 1] = a
      if fresh(ks) then
        k = k + 1
        if not oldest or S.lows[ks].t < oldest.t then oldest = { a = a, t = S.lows[ks].t } end
      elseif not nxt then
        nxt = a
      end
    end
  end
  return list, nxt or (oldest and oldest.a), k
end

local function lotOf(name)
  local mine = QF.ledger().byName[name]
  for _, lot in ipairs(mine and mine.open or NONE) do if lot.posted then return lot end end
end

local function timeLeft(a, st)
  if st == "sold" then return "sold" elseif st == "cancelled" then return "-" end -- "-": no time on its row or in the strip
  local left = a.timeLeftSeconds or a.timeLeft and select(2, C_AuctionHouse.GetTimeLeftBandInfo(a.timeLeft)) -- the band's top
  left = left and left - (QF.now() - (S.ownedAt or QF.now()))
  if not left or left <= 0 then return "-" end
  return left < 3600 and (math.ceil(left / 60) .. " min left") or (math.ceil(left / 3600) .. " h left")
end

-- The relist rule (P3 12.4): relisting at the lowest pays when the gap after the cut covers the cancel cost and a new
-- deposit at the default duration.
local function relistOf(a, yours, low)
  local cost = QF.ahOpen and C_AuctionHouse.GetCancelCost(a.auctionID) or 0
  local link = a.itemLink
  local fees = cost + QF.deposit(link and select(11, C_Item.GetItemInfo(link)), QF.db.opt.sellDur)
  return not Core.relistLoses(yours, low, QF.cut(), cost, fees - cost), yours - low, fees
end

local function aucMeta(a, st, yours, k)
  if st == "sold" then return "Sold for " .. m(a.buyoutAmount or a.bidAmount or 0) .. " · mail in about 1 h" end
  if st == "cancelled" then return "Cancelled: it comes back by mail" end
  if st == "undercut" then
    local pays, gap, fees = relistOf(a, yours, k.low)
    return (pays and "Relisting pays: " or "Relisting doesn't pay: ") .. short(gap) .. " gap, " .. short(fees) .. " fees", true
  end
  local p, name = {}, aucName(a)
  local fx = QF.factsFor(a.itemKey.itemID)
  local slot = fx.inv and fx.inv > 0 and C_Item.GetItemInventorySlotInfo(fx.inv)
  if slot and slot ~= "" then p[#p + 1] = slot end
  local lot = lotOf(name)
  if lot then
    p[#p + 1] = lot.farmed and "farmed" or ("paid " .. m(lot.cost))
    p[#p + 1] = lot.posts <= 1 and "posted once" or ("posted " .. lot.posts .. "×")
  end
  return table.concat(p, " · ")
end

local function disarm()
  stop(S.disarmed)
  local t
  t = after(1, function() if S.disarmed == t then S.disarmed = nil end; if paint then paint() end end)
  S.disarmed = t
end

local function endCancel(msg)
  stop(S.cancelTok)
  S.cancel, S.cancelTok, S.status = nil, nil, msg
  live()
end

local function selLook(r)
  r.sel = ui.fill(r, "5a8cff", 0.22, "BACKGROUND")
  r.selEdge = ui.edge(r, "96beff", 1, 0.55)
end

local function fillAuc(r, a)
  local st, yours, k = statusOfAuction(a)
  local link, id = a.itemLink, a.itemKey.itemID
  ui.setItem(r, aucName(a), C_Item.GetItemQualityByID(link or id), C_Item.GetItemIconByID(id))
  ui.styled(r.name, FONTS[14][2])
  if r.name:GetStringWidth() > 286 then ui.styled(r.name, FONTS[12][2]) end
  local sel = S.aSel == a.auctionID
  r.sel:SetShown(sel)
  r.selEdge:show(sel)
  local done = st == "sold" or st == "cancelled"
  r:SetAlpha(st == "cancelled" and 0.6 or 1)
  local meta, warn = aucMeta(a, st, yours, k)
  r.meta:SetText(meta)
  r.meta:SetTextColor(ui.rgb(warn and C.warn or C.sec))
  r.cells[2]:SetText(yours and m(yours, "price") or "-")
  r.cells[2]:SetTextColor(ui.rgb(done and C.sec or C.white))
  r.left:SetText(timeLeft(a, st))
  r.cells[3]:SetText(done and "-" or not k and "-" or k.low and m(k.low, "price") or "none")
  r.when:SetText(done and "" or k and ago(QF.now() - k.t) or a == A.next and colored("gold", "next to check") or "not checked")
  local ch = CHIP[st]
  r.chip.bg:set(ch[2])
  r.chip.edge:set(ch[3])
  r.chip.label:SetText(ch[1])
  r.chip.label:SetTextColor(ui.rgb(ch[4]))
  r.chip.check:SetShown(ch[5] == true)
  r.chip.label:SetPoint("LEFT", ch[5] and 20 or 6, 0)
  r.chip:SetWidth((ch[5] and 14 or 0) + r.chip.label:GetStringWidth() + 12)
  r.chip.tipText = st == "lowest" and (k.low and ("Yours is the cheapest: the next other listing is " .. m(k.low) .. ".") or "No other listing of this item.")
    or st == "undercut" and ("Another listing is " .. short(yours - k.low) .. " cheaper.") or st == "sold" and "Sold: the gold comes by mail."
    or st == "cancelled" and "Cancelled this visit; Refresh drops it from the list." or "Not checked in the last 15 min: Check next."
  r.by:SetText(st == "undercut" and ("by " .. short(yours - k.low)) or "")
  -- Cancel: its auctionID only while it may be clicked, so a click then does nothing
  local b = r.cancel
  b:SetShown(not done)
  if done then b.auctionID = nil; return end
  local cost = QF.ahOpen and C_AuctionHouse.GetCancelCost(a.auctionID) or 0
  local mine = S.cancel and S.cancel.auctionID == a.auctionID
  -- under 1g the table money with no zero copper ("Cancel 5s", coins or letters); from 1g it has no copper; the
  -- tooltips say it the same way
  local say = cost < 10000 and short(cost) or m(cost)
  b:SetText(mine and "Cancelling..." or cost > 0 and ("Cancel " .. say) or "Cancel")
  b:SetWidth(math.min(106, math.max(72, math.ceil(b:GetFontString():GetStringWidth()) + 20)))
  local why = not QF.ahOpen and AH_ONLY or S.cancel and "Waiting for the last cancel"
    or S.disarmed and "Off for 1 s after a cancel, so a double-click cannot cancel the next one"
    or not C_AuctionHouse.CanCancelAuction(a.auctionID) and "Blizzard won't cancel this one"
    or GetMoney() < cost and ("Not enough gold to cancel (" .. say .. ")") or nil
  b:SetEnabled(why == nil)
  b.auctionID, b.cost, b.name, b.link = not why and a.auctionID or nil, cost, aucName(a), link
  b.tooltipText = why or ("Cancels this one auction for " .. say .. "; the item comes back by mail. AH action: 1 cancel.")
end

local STRIP = {
  lowest = function(k) return k.low and ("Yours is the cheapest listing of this item; the next one is " .. m(k.low) .. " (checked "
    .. ago(QF.now() - k.t) .. ").") or ("No other listing of this item (checked " .. ago(QF.now() - k.t) .. "). Yours is the one buyers see.") end,
  unchecked = function() return "Not checked in the last 15 min. Check next checks your auctions one at a time, never-checked first (1 search each)." end,
  sold = function(_, a) return "Sold for " .. m(a.buyoutAmount or a.bidAmount or 0) .. ". The gold comes by mail in about an hour; the Ledger books it when you read the mail." end,
  cancelled = function() return "Cancelled. It comes back by mail; post it again from In your bags. Refresh drops it from this list." end,
}
local function fillStrip()
  local a
  for _, x in ipairs(S.owned or NONE) do if x.auctionID == S.aSel then a = x end end
  A.sName:SetShown(a ~= nil)
  A.sMeta:SetShown(a ~= nil)
  if not a then
    A.sText:SetText("Click an auction to see whether relisting pays.")
    A.sText:SetTextColor(ui.rgb(C.sec))
    return
  end
  local st, yours, k = statusOfAuction(a)
  local q = C_Item.GetItemQualityByID(a.itemLink or a.itemKey.itemID)
  local c = q and ITEM_QUALITY_COLORS[q]
  A.sName:SetText((c and c.hex or "|cffffffff") .. aucName(a) .. "|r")
  A.sName:SetWidth(math.min(300, A.sName:GetStringWidth()))
  local p = { "" }
  local fx = QF.factsFor(a.itemKey.itemID)
  local slot = fx.inv and fx.inv > 0 and C_Item.GetItemInventorySlotInfo(fx.inv)
  if slot and slot ~= "" then p[#p + 1] = slot end
  local lot = lotOf(aucName(a))
  if lot then
    p[#p + 1] = lot.farmed and "farmed" or ("paid " .. m(lot.cost))
    p[#p + 1] = lot.posts <= 1 and "posted once" or ("posted " .. lot.posts .. "×")
  end
  local left = timeLeft(a, st)
  if left ~= "-" and left ~= "sold" then p[#p + 1] = left end
  A.sMeta:SetText(table.concat(p, " · "))
  local warn = false
  local text
  if st == "undercut" then
    local pays, gap, fees = relistOf(a, yours, k.low)
    warn = not pays
    text = pays and ("Undercut by " .. short(gap) .. ": relisting at " .. m(k.low, "price") .. " costs " .. short(fees) .. " in fees, less than the "
      .. short(gap) .. " gap. Worth relisting: Cancel, then post it from In your bags.")
      or ("Undercut by " .. short(gap) .. ": relisting at " .. m(k.low, "price") .. " costs " .. short(fees) .. " in fees, more than the "
      .. short(gap) .. " gap. Not worth it.")
  else
    text = STRIP[st](k, a)
  end
  A.sText:SetText(text)
  A.sText:SetTextColor(ui.rgb(warn and C.warn or C.body))
end

local function paintAuctions()
  local list, nxt, k = checkList()
  A.next = nxt
  local cb = A.checkBtn
  cb:SetEnabled(#list > 0)
  cb.tipText = #list == 0 and "Every auction was checked in the last 15 min." or ("Checks " .. aucName(nxt) .. ". Sends 1 search.")
  A.checked:SetText(#list > 0 and ("Checked " .. k .. " of " .. #list) or "")
  local owned = S.owned
  local sold = 0
  for _, a in ipairs(owned or NONE) do if a.status == Enum.AuctionStatus.Sold then sold = sold + 1 end end
  A.status:SetText(S.status or owned and ("Read " .. ago(QF.now() - S.ownedAt) .. ": " .. plural(#owned, "auction")
    .. (sold > 0 and (" (" .. sold .. " sold)") or "") .. ".") or "")
  A.status:SetTextColor(ui.rgb(S.statusWarn and S.status and C.warn or C.sec))
  A.list.empty:SetText(owned and "No auctions up." or not QF.ahOpen and "Open the Auction House and press Refresh."
    or "Press Refresh to list your auctions (1 request), or open Blizzard's Auctions tab.")
  A.list.refresh()
  fillStrip()
end

-- Paint (4-12) ----------------------------------------------------------------------------------------------------
local function fitSeg(s, pad)
  local x = 0
  for _, b in ipairs(s.parts) do
    local w = math.ceil(b:GetFontString():GetStringWidth()) + pad
    b:SetWidth(w)
    b:SetPoint("TOPLEFT", x, 0)
    x = x + w + 1
  end
  s:SetWidth(x - 1)
end

-- A font string set for one use: size, colour token, text, at x from its parent's left (right-aligned there with
-- how == "right"), or x px after another font string (how); as wide as its text, up to max (then it ends in "...").
local function put(fs, px, token, text, x, how, max)
  ui.styled(fs, { FONTS[px][token == "gold" and 1 or 2], token })
  fs:SetText(text)
  fs:ClearAllPoints()
  local parent = fs:GetParent()
  if how == "right" then
    fs:SetJustifyH("RIGHT")
    fs:SetPoint("RIGHT", parent, "LEFT", x, 0)
  else
    fs:SetJustifyH("LEFT")
    if how then fs:SetPoint("LEFT", how, "RIGHT", x, 0) else fs:SetPoint("LEFT", parent, "LEFT", x, 0) end
  end
  fs:SetWidth(0) -- unconstrained, to measure the whole text
  fs:SetWidth(math.min(max or 718, math.ceil(fs:GetStringWidth()) + 2))
  fs:Show()
  return fs
end

local function qhex(q) local c = q and ITEM_QUALITY_COLORS[q]; return c and c.hex or "|cffffffff" end

-- One line of the list (7.5): every part hidden, then the kind's own shown and set.
local V = {} -- what the lines read: the focused row, its quality and suffix, its nearby groups
local COL = { lvl = 400, n = 466, lo = 590, med = 710 } -- group 3's columns (Level and Listed from the left, money right-aligned)
local function sfxWords() return V.sfx and ("with " .. quoted(V.sfx)) or "without a suffix" end
local function fillLine(l, it)
  for _, fs in ipairs(l.fs) do fs:Hide() end
  for _, t in ipairs(l.parts) do t:Hide() end
  l:SetAlpha(1)
  l.act, l.tipText, l.it = nil, nil, it
  local f, kind, row = l.fs, it.kind, V.row
  local function bg(hex, a) l.bg:set(hex, a); l.bg:Show() end
  local function bar(w) l.bar:SetWidth(w); l.bar:Show() end
  local function chev(x, open)
    if open then
      l.chev:ClearAllPoints()
      l.chev:SetPoint("LEFT", x, 0)
      l.chev:Show()
    else
      put(f[8], 14, "gold", ">", x)
    end
  end
  if kind == "g1" then
    local g = it.g
    bg(C.gold, 0.14); bar(4)
    put(f[1], 14, "gold", "This item" .. (V.sfx and (" · " .. V.sfx) or ""), 12)
    put(f[2], 12, g.gold and "gold" or "body", g.count, 8, f[1])
    put(f[3], 12, "sec", g.summary, 710, "right", 710 - 12 - f[1]:GetWidth() - 8 - f[2]:GetWidth() - 16)
    l.tipText = (V.sfx and ("Your exact item with your suffix: the listings a " .. quoted(V.sfx) .. " buyer compares first.")
      or "This item: the listings a buyer compares first.")
      .. (g.onlyYours and " Only your own listing has this suffix: no other seller to undercut." or "")
  elseif kind == "g3" then
    local g = it.g
    bg(C.head, 1); l.under:Show()
    chev(4, not QF.db.opt.sellFold3)
    put(f[1], 14, "gold", "Similar items · " .. (V.sfx or "no suffix"), 18)
    local room = COL.lvl - 4 - 18 - f[1]:GetWidth() - 8
    local wide = put(f[2], 12, "body", g.title, 8, f[1]):GetWidth() > room -- then "8-34 cheaper" alone (216)
    put(f[2], 12, "body", wide and (g.nc .. " cheaper") or g.title, 8, f[1], room)
    local range = V.nb.range -- the numbers only ("50-60"), never into Listed (the tooltip says the range in words)
    put(f[3], 12, "gold", range and (range:gsub("^%a+%.? ", "")) or "Level", COL.lvl, nil, COL.n - COL.lvl - 8)
    put(f[4], 12, "gold", "Listed", COL.n)
    put(f[5], 12, "gold", "Cheapest", COL.lo, "right")
    put(f[6], 12, "gold", "Median", COL.med, "right")
    l.tipText = "Similar " .. nounOf(row.m) .. " " .. sfxWords() .. ": same armor type, slot and quality, "
      .. (range or "any level") .. ". " .. plural(g.listings, "listing") .. " over " .. plural(g.items, "item") .. "; "
      .. g.nc .. " of them " .. (g.nc == "1" and "is" or "are") .. " cheaper than yours. Only listings "
      .. sfxWords() .. " are shown and counted here, as the suggestion counts them; fair value adds other suffixes only as a "
      .. "fallback. Closest "
      .. "level first, then cheapest; one row per item. Click to fold or open. Sends nothing."
    l.act = function() QF.db.opt.sellFold3 = not QF.db.opt.sellFold3; paint() end
  elseif kind == "listing" then
    bg(C.gold, 0.05)
    local name = row.name
    local n = it.n > 1 and not it.from and (" ×" .. it.n) or "" -- a browse row: its count goes with its cheapest
    put(f[1], 14, "white", qhex(V.quality) .. name .. n .. "|r", 22, nil, 390)
    if it.mine then
      l.badge:ClearAllPoints()
      l.badge:SetPoint("LEFT", 412, 0)
      l.badge:Show()
    end
    local words = type(it.band) == "number" and BAND[it.band] or it.band == "live" and "live" or it.band or ""
    put(f[2], 12, "sec", words, 476)
    put(f[3], 14, it.mine and "body" or "white", it.from and ((it.n > 1 and (it.n .. " listed, from ") or "from ") .. ex(it.p))
      or ex(it.p), 710, "right")
    local when = type(it.band) == "number" and (BAND_TIP[it.band] .. " at your last scan")
      or it.band == "live" and "live: the cheapest of this item and suffix now" or (it.band and (it.band .. " now")) or ""
    l.tipText = name .. " · " .. ex(it.p) .. " · " .. (it.from and (plural(it.n, "listing") .. ", from this price: only the "
      .. "cheapest price is known") or (plural(it.n, "listing") .. " at this price")) .. " · " .. when
      .. (it.mine and " · your own listing, not counted" or "")
  elseif kind == "marker" then
    bg(C.gold, 0.10); bar(3)
    put(f[1], 12, "gold", ">", 8)
    put(f[2], 12, "gold", it.text, 22, nil, 450)
    put(f[3], 12, "gold", row.kind == "posted" and "posted" or "not listed yet", 476)
    put(f[4], 14, "gold", ex(it.p), 710, "right")
    l.tipText = "Where your price would sit, cheapest first, as a buyer sees them."
  elseif kind == "more" then
    bg(C.gold, 0.05)
    put(f[1], 12, "gold", it.text, 22)
    l.tipText = "Shows every listing of this item with your suffix. Sends nothing."
    local guid = row.guid
    l.act = function() S.showAll[guid] = true; paint() end
  elseif kind == "none" then
    bg(C.gold, 0.05)
    put(f[1], 12, "gold", it.text, 22, nil, 690)
  elseif kind == "note" then
    put(f[1], 12, it.warn and "warn" or "sec", it.text, 22, nil, 690)
  elseif kind == "similar" then
    if it.k % 2 == 0 then bg("ffffff", 0.035) end
    if not it.counted then l:SetAlpha(0.88) end
    local name = nameOf(it.id)
    local bw = it.mine and l.badge:GetWidth() + 4 or 0
    put(f[1], 14, "white", qhex(V.quality) .. name .. "|r", 18, nil, COL.lvl - 10 - 18 - bw)
    if it.mine then
      l.badge:ClearAllPoints()
      l.badge:SetPoint("LEFT", f[1], "RIGHT", 4, 0)
      l.badge:Show()
    end
    local d = it.dl and (it.dl > 0 and ("+" .. it.dl) or tostring(it.dl))
    local b = S.browsed[it.id]
    local kl = b and b.ilvl -- a browse-only item: the key's item level, shown only (never in L)
    put(f[2], 12, "body", it.lvl and (it.lvl .. " (" .. d .. ")") or kl and ("ilvl " .. kl) or "-", COL.lvl)
    put(f[3], 14, "body", tostring(it.n), COL.n)
    put(f[4], 14, "white", ex(it.lo), COL.lo, "right")
    put(f[5], 14, "body", it.med and ex(it.med) or "-", COL.med, "right")
    local lvl, ps = QF.factsFor(it.id, nil, nil, true), {}
    for i = 1, math.min(#it.ps, 6) do ps[i] = ex(it.ps[i]) end
    local il = lvl.ilvl or not lvl.req and kl
    l.tipText = name .. (lvl.req and (" · req. " .. lvl.req) or "") .. (il and (" · ilvl " .. il) or "") .. " · "
      .. plural(it.n, "listing") .. " " .. sfxWords() .. (it.live and (" now, cheapest " .. ex(it.lo))
        or (" at your last scan: " .. table.concat(ps, ", ") .. (#it.ps > 6 and (" and " .. (#it.ps - 6) .. " more") or "")))
      .. (it.med and (" · median " .. ex(it.med)) or "")
      .. (it.mine and (" · " .. it.nm .. " of them yours") or "") .. " · " .. (it.counted and "counted in fair value" or "shown only")
  elseif kind == "divider" then
    l.top:Show()
    put(f[1], 12, "body", it.text, 18, nil, 692)
    l.tipText = it.text
  elseif kind == "hhead" then
    bg(C.head, 1)
    put(f[1], 14, "gold", it.text, 8, nil, 700)
  elseif kind == "hrow" then
    put(f[1], 12, "sec", it.a, 22, nil, 96)
    put(f[2], 12, "body", it.b, 118, nil, 300)
    if it.m1 then
      put(f[4], 14, "white", it.m1, 560, "right")
      if it.l1 then put(f[3], 12, "body", it.l1, 0, "right"); f[3]:ClearAllPoints(); f[3]:SetPoint("RIGHT", f[4], "LEFT", -4, 0) end
    end
    if it.m2 then
      put(f[6], 14, "white", it.m2, 710, "right")
      if it.l2 then put(f[5], 12, "body", it.l2, 0, "right"); f[5]:ClearAllPoints(); f[5]:SetPoint("RIGHT", f[6], "LEFT", -4, 0) end
    end
  elseif kind == "hnote" then
    put(f[1], 12, "sec", it.text, 22, nil, 690)
  end
end

-- Lay the lines out from S.lineOffset, each at its height; a line whose bottom would pass the list's 284 px hides.
local function layoutLines(items)
  for _, it in ipairs(items) do it.h = HEIGHT[it.kind] or 26 end
  local maxOff, h = 0, 0 -- the largest offset that still ends with the last line at the bottom
  for k = #items, 1, -1 do
    h = h + items[k].h
    if h > ROOM then maxOff = k; break end
  end
  S.lineOffset = math.max(0, math.min(S.lineOffset, maxOff))
  local y, shown = 0, 0
  for i, l in ipairs(B.lines) do
    local it = items[S.lineOffset + i]
    local on = it ~= nil and y + it.h <= ROOM
    l:SetShown(on)
    if on then
      l:ClearAllPoints()
      l:SetPoint("TOPLEFT", B.list, "TOPLEFT", 0, -y)
      l:SetHeight(it.h)
      fillLine(l, it)
      y, shown = y + it.h, shown + 1
      if GameTooltip:IsOwned(l) then l:GetScript("OnEnter")(l) end -- the line's new tooltip
    else
      y = math.huge -- the lines after a hidden one stay hidden
    end
  end
  local t, all = B.track, #items
  t.thumb:SetShown(all > shown)
  if all > shown then
    t.thumb:SetHeight(math.max(16, math.floor(ROOM * shown / all)))
    t.thumb:ClearAllPoints()
    t.thumb:SetPoint("TOP", 0, -math.floor(ROOM * S.lineOffset / all))
  end
end

-- The queue row (5.2-5.4).
local function tileTip(row, price, chosen, blizz)
  local what = row.kind == "posted" and ("posted for " .. DURS[row.dur] .. " at " .. ex(row.price))
    or posting(row) and "posting" or row.kind == "stack" and "a stack: sell it in Blizzard's Sell tab"
    or ((chosen and LABEL[chosen]:lower() or "your price") .. " " .. (price and ex(price) or "-"))
  return row.name .. " · " .. what .. (blizz and " · in Blizzard's Sell tab" or "") .. ". Click to show it. Sends nothing."
end
local function fillTile(t, slot)
  t.slot = slot
  local row = slot.i and rows[slot.i]
  t.icon:SetShown(row ~= nil)
  t.border:SetShown(row ~= nil)
  t.check:Hide()
  t.alert:Hide()
  t.text:ClearAllPoints()
  if not row then -- a page tile
    t.edge:set(C.line2)
    t.tint:Hide()
    t:SetAlpha(1)
    t.text:SetPoint("CENTER")
    t.text:SetWidth(86)
    t.text:SetJustifyH("CENTER")
    ui.styled(t.text, { FONTS[12][2], "body" })
    t.text:SetText(slot.text)
    t.tipText = "More items: shows " .. (slot.text:gsub("[<>]", ""):gsub("^%s+", ""):gsub("%s+$", "")) .. ". Sends nothing."
    return
  end
  local on = row.guid == S.focus
  t.edge:set(on and C.gold or C.line2)
  t.tint:SetShown(on)
  local kind = row.kind
  t:SetAlpha(kind == "stack" and 0.6 or kind == "posted" and 0.75 or 1)
  t.icon:SetTexture(row.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
  local c = row.quality and ITEM_QUALITY_COLORS[row.quality]
  if kind == "posted" then t.border:SetVertexColor(ui.rgb(C.dim)) else t.border:SetVertexColor(c and c.r or 1, c and c.g or 1, c and c.b or 1) end
  t.text:SetJustifyH("LEFT")
  local blizz = kind == "item" and QF.ahOpen and inBlizzardSell(row)
  t.alert:SetShown(blizz)
  local price, chosen
  if kind == "posted" then
    t.check:Show()
    t.text:SetPoint("LEFT", 42, 0)
    t.text:SetWidth(48)
    ui.styled(t.text, { FONTS[12][2], "plus" })
    t.text:SetText(DURS[row.dur])
  else
    t.text:SetPoint("LEFT", 28, 0)
    t.text:SetWidth(62)
    if posting(row) then
      ui.styled(t.text, { FONTS[12][2], "body" })
      t.text:SetText("Posting")
    elseif kind == "stack" then
      ui.styled(t.text, { FONTS[12][2], "sec" })
      t.text:SetText("Stack")
    else
      price, chosen = priceOf(row)
      ui.styled(t.text, { FONTS[12][2], on and "white" or "body" })
      t.text:SetWidth(0) -- unconstrained, to measure (as put): copper only where it fits, the tooltip has it always
      t.text:SetText(price and price > 0 and ex(price) or "-")
      if t.text:GetStringWidth() > 62 then t.text:SetText(m(price)) end
      t.text:SetWidth(62)
    end
  end
  t.tipText = tileTip(row, price, chosen, blizz)
end

local function paintQueue()
  local n, i = #rows, indexOf(S.focus)
  Q.empty:SetShown(n == 0)
  Q.prev:SetShown(n > 0)
  Q.next:SetShown(n > 0)
  Q.pos:SetShown(n > 0)
  if S.page ~= pageFor(math.min(S.page, n), n) then S.page = pageFor(i or 1, n) end -- rows changed: a page start again
  local slots = pageOf(n, S.page)
  for k, t in ipairs(Q.tiles) do
    t:SetShown(slots[k] ~= nil)
    if slots[k] then fillTile(t, slots[k]) end
  end
  local before, later = i and nearest(i, -1), i and nearest(i, 1)
  Q.prev:SetEnabled(before ~= nil)
  Q.next:SetEnabled(later ~= nil)
  Q.prev.tipText = before and "Previous: the item before this one that isn't posted yet. Sends nothing." or "No earlier item to post"
  Q.next.tipText = later and "Next: the item after this one that isn't posted yet. Sends nothing." or "No later item to post"
  Q.pos:SetText(i and (i .. " of " .. n) or "")
end

-- The item header (6.1): icon, name, the meta line (shortened to fit) and Check this item now.
local function metaOf(row, drop)
  if row.kind == "stack" then return "Stackable: sell it in Blizzard's Sell tab" end
  local fx, p = row.m.fx, {}
  local slot = fx.inv and fx.inv > 0 and C_Item.GetItemInventorySlotInfo(fx.inv)
  if slot and slot ~= "" then p[#p + 1] = slot end
  local ty = drop < 2 and fx.class and C_Item.GetItemSubClassInfo(fx.class, fx.sub)
  if ty and ty ~= "" then p[#p + 1] = ty end
  if fx.req then p[#p + 1] = "Req. " .. fx.req end
  if fx.ilvl and drop < 3 then p[#p + 1] = "ilvl " .. fx.ilvl end
  local lot, basis = row.lot, row.m.basis
  if lot and lot.farmed then p[#p + 1] = "farmed"
  elseif basis then
    p[#p + 1] = "cost " .. ex(basis) .. ((lot and drop < 1) and (" (paid " .. ex(lot.cost) .. ", deposits " .. ex(lot.sunk) .. ")") or "")
  end
  return table.concat(p, " · ")
end
local function paintHead(row)
  local c = row.quality and ITEM_QUALITY_COLORS[row.quality]
  H.icon:SetTexture(row.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
  H.border:SetVertexColor(c and c.r or 1, c and c.g or 1, c and c.b or 1)
  H.name:SetText(qhex(row.quality) .. row.name .. (row.kind == "stack" and row.count > 1 and (" ×" .. row.count) or "") .. "|r")
  local ck = H.check
  ck:SetShown(row.kind ~= "stack")
  local li = row.m and S.liveItem[row.id]
  if li and QF.now() - li.at > FRESH then li = nil end
  ck:SetText(li and ("Checked " .. ago(QF.now() - li.at)) or "Check this item now")
  ck:SetWidth(math.ceil(ck:GetFontString():GetStringWidth()) + 24)
  ck:SetEnabled(QF.ahOpen == true and row.m ~= nil)
  ck.tipText = not QF.ahOpen and AH_ONLY or "Asks the AH for every live listing of this item (all suffixes). Sends 1 search."
  local room = (row.kind == "stack" and 736 or 736 - ck:GetWidth() - 8) - 46
  H.meta:SetWidth(0) -- unconstrained while it is measured
  local full = metaOf(row, 0)
  H.meta:SetText(full)
  H.meta.tipText = full
  for drop = 1, 3 do if H.meta:GetStringWidth() > room then H.meta:SetText(metaOf(row, drop)) end end
  H.meta:SetWidth(room)
end

-- The body's header bar (7.1) and its list.
local function paintBody(row, nb)
  local nearby = S.body == "nearby"
  B.view:set(nearby and 1 or 2)
  B.view.parts[1]:SetText("Nearby listings" .. (nb and (" " .. nb.total) or ""))
  fitSeg(B.view, 24)
  for _, f in ipairs(B.nearbyOnly) do f:SetShown(nearby) end
  B.histCap:SetShown(not nearby)
  local mm, x = row.m, QF.db.opt.sellRange
  B.minus:SetEnabled(x > 0)
  B.plus:SetEnabled(x < 20)
  B.range:SetText("+-" .. x)
  local fx = mm and mm.fx
  local at = fx and (fx.req or fx.ilvl)
  B.range.tipText = at and ("Showing " .. nb.range .. ". Fair value and the suggestion count " .. mm.range .. ".")
    or "One level range for every item. Sends nothing."
  -- Check nearby now (7.6)
  local cn, why = B.checkNow, nil
  if not QF.ahOpen then why = AH_ONLY
  elseif not mm then why = "Nothing to compare for a stack"
  elseif row.kind ~= "item" then why = row.kind == "posted" and "Already posted" or "Posting: waiting for the server"
  elseif not mm.gear then why = "Only for armor and weapons: use Check this item now"
  elseif not fx.req then why = "Its required level isn't known yet" end
  cn:SetEnabled(why == nil)
  cn.tipText = why or ("Asks the AH for this type, slot and quality at " .. (nb and nb.range or "this range") .. ". Sends 1 search.")
  -- the caption: Check's outcome, a live set, the snapshot, or no snapshot
  local cap, color, tip
  if S.cap then
    cap, color, tip = S.cap.text, "warn", S.cap.tip
  elseif nb and nb.lv then
    cap, color = "Live, " .. ago(QF.now() - nb.lv.at), "plus"
    tip = "A browse returns the cheapest listing of each item and suffix, with its count. Medians stay from your last scan."
      .. (nb.lv.full and "" or " First 500 only.")
  elseif nb and not nb.snap.stale then
    local age = ui.ago(QF.now() - nb.snap.at)
    cap, color, tip = "Last scan, " .. age, "sec", "From your last full scan, " .. age .. ": every listing with your suffix. Nothing was asked for to show this."
  elseif nb then
    local any = QF.db.snap[QF.house()] ~= nil
    cap, color = any and "No scan in 3 days" or "No scan yet", "warn"
    tip = (any and "No scan in the last 3 days" or "No scan yet") .. ": press Scan, or Check nearby now for live prices."
  else
    cap, color, tip = "", "sec", nil
  end
  B.cap:SetText(cap)
  B.cap:SetTextColor(ui.rgb(C[color]))
  B.cap.tipText = tip
  B.cap:ClearAllPoints()
  B.cap:SetPoint("RIGHT", cn, "LEFT", -6, 0)
  B.cap:SetPoint("LEFT", B.plus, "RIGHT", 6, 0)
  local items = nearby and (nb and nearbyLines(row, nb) or nearbyLines(row, nil)) or historyLines(row)
  layoutLines(items)
end

-- The price strip (8).
local function setBoxes(p)
  local b = P.boxes
  for i = 1, 3 do if b[i]:HasFocus() then return end end -- never under the cursor
  local on = p and p > 0
  b[1]:SetText(on and tostring(math.floor(p / 10000)) or "")
  b[2]:SetText(on and ("%02d"):format(math.floor(p / 100) % 100) or "")
  b[3]:SetText(on and P.copper and ("%02d"):format(p % 100) or "")
end
local function boxValue()
  local b = P.boxes
  return (tonumber(b[1]:GetText()) or 0) * 10000 + (tonumber(b[2]:GetText()) or 0) * 100 + (P.copper and tonumber(b[3]:GetText()) or 0)
end

local CARD_TIP = {
  suggested = "Your usual price, kept under 3 in 4 similar listings with your suffix, never below fair value, and 1s under another"
    .. " seller with your suffix; with this exact item listed, 1s under its cheapest (a lone one only up to 1.25x fair value).",
  quick = "1s under the cheapest similar listing with your suffix at 80% of fair value or more, never above fair value or Suggested.",
  usual = "Your last sale of this item and suffix, else 1.25x fair value (a default until 10 of your sales record fair value).",
}
local function paintStrip(row, price, chosen, blizz, nb)
  local mm, item = row.m, row.kind == "item" and not posting(row)
  local cs, all = copiesOf(row)
  local qty = S.one[row.guid] and 1 or all -- 21.4: every copy unless "1" is chosen
  for k, name in ipairs(CARDS) do
    local cd = P.cards[k]
    local p = mm and mm.pts[name]
    cd:SetEnabled(item and p ~= nil)
    ui.setKind(cd, item and chosen == name and "secondary" or "quiet")
    local label = name == "fair" and mm and mm.f.ev and ("Fair · " .. mm.f.ev) or LABEL[name]
    put(cd.label, 12, not (item and p) and "dim" or chosen == name and "gold" or "body", label, 8)
    cd.label:ClearAllPoints()
    cd.label:SetPoint("TOPLEFT", 8, -5)
    local same = name == "usual" and p and mm.pts.suggested == p
    if p and not same then -- exact, as Post shows it; at 12 px when that is over the card's 94 px (copper kept)
      local tok = item and "white" or "dim"
      if put(cd.price, 14, tok, ex(p), 8):GetStringWidth() > 94 then put(cd.price, 12, tok, ex(p), 8) end
    else
      put(cd.price, 12, p and (item and "sec" or "dim") or "dim", same and "= Suggested" or "No fair value", 8)
    end
    cd.price:ClearAllPoints()
    cd.price:SetPoint("TOPLEFT", 8, -21)
    local f = mm and mm.f
    cd.tipText = (name == "fair" and (f and f.v and ("Fair value " .. m(f.v) .. ": " .. QF.fairSources(f, true) .. ".") or "No fair value yet.")
      or CARD_TIP[name]) .. (p and (" " .. LABEL[name] .. ": " .. ex(p) .. ".") or "") .. " Sends nothing."
  end
  -- List at, You make, the deposit
  setBoxes(price)
  for _, b in ipairs(P.boxes) do if item then b:Enable() else b:Disable() end end -- EditBox: Enable / Disable
  local mk = row.kind ~= "stack" and make(price, mm and mm.basis)
  for k = 2, qty do local b = make(price, cs[k].m and cs[k].m.basis); mk = mk and b and mk + b end -- each copy's own cost
  P.make:SetText(mk and ui.signed(mk) or colored("sec", "-"))
  P.make.tipText = mk and qty > 1 and ("After the " .. math.floor(QF.cut() * 100 + 0.5) .. "% cut, over each copy's own cost, for all "
    .. qty .. ". The deposits come back if they sell.")
    or mm and mm.basis and ("After the " .. math.floor(QF.cut() * 100 + 0.5) .. "% cut, over your cost of " .. ex(mm.basis)
    .. ". The deposit comes back if it sells.") or "No cost is known for it (farmed, or not in your log)."
  local dur = QF.db.opt.sellDur
  P.dep:SetShown(row.kind ~= "stack")
  if row.kind ~= "stack" then
    local dep = depositOf(row, dur)
    P.dep:SetText("Deposit " .. m(dep * qty) .. (qty > 1 and (" for all " .. qty) or ", back if sold"))
    P.dep.tipText = "Deposit for " .. DURS[dur] .. ", about " .. m(dep) .. (qty > 1 and (" each, " .. m(dep * qty) .. " for all " .. qty) or "") .. "."
      .. (mm and mm.basis and (" Break-even " .. ex(Core.breakEven(mm.basis, QF.cut())) .. ".")
        or (mm and (mm.fx.vendor or 0) > 0 and (" · vendor pays " .. m(mm.fx.vendor)) or ""))
  end
  P.boxTip = mm and (mm.basis and (" Break-even is " .. ex(Core.breakEven(mm.basis, QF.cut())) .. ".")
    or ((mm.fx.vendor or 0) > 0 and (" A vendor pays " .. ex(mm.fx.vendor) .. ".")) or "") or ""
  -- the reason, the duration, Post and its status
  local extra = qty > 1 and (" " .. qty .. " copies: " .. ex(price * qty) .. " in all.") or ""
  local why, amber = whyOf(row, price, chosen, nb, extra)
  if qty > 1 and lines12(why .. extra, 464) > 2 then extra = " All " .. qty .. ": " .. ex(price * qty) .. "." end -- the short form
  P.why:SetText(why .. extra)
  P.why:SetTextColor(ui.rgb(amber and C.warn or C.body))
  P.dur:set(dur)
  P.all:SetShown(all > 1) -- "1 / all" (21.4), Post narrower beside it
  P.all:set(qty > 1 and 2 or 1)
  pb:SetWidth(all > 1 and 183 or 240)
  arm(row, price, chosen, blizz, cs, qty)
  local text, color, check = statusOf(row, blizz, price, qty)
  P.statusCheck:SetShown(check == true)
  P.status:ClearAllPoints()
  P.status:SetPoint("TOPLEFT", check and 500 or 486, -92)
  P.status:SetWidth(check and 226 or 240)
  P.status:SetText(text)
  P.status:SetTextColor(ui.rgb(C[color]))
end

-- Empty bags (12.4).
local function paintEmpty()
  local n = S.owned and #S.owned
  E.body:SetText("Bound items are hidden, and stacks go in Blizzard's own Sell tab. "
    .. (n and ("Your " .. plural(n, "auction") .. " " .. (n == 1 and "is" or "are")) or "Your auctions are") .. " listed in Your auctions.")
  ui.relabel(E.btn, n and ("Your auctions (" .. n .. ") >") or "Your auctions >")
  E.btn:SetWidth(math.ceil(E.btn:GetFontString():GetStringWidth()) + 24)
end

local function paintNotice()
  local w = S.warn
  N.frame:SetShown(w ~= nil or S.note ~= nil)
  confirm:SetShown(w ~= nil)
  N.icon:SetShown(w == nil)
  N.name:SetShown(w ~= nil)
  N.tail:SetShown(w ~= nil)
  if w then
    N.text:SetText("Blizzard asks you to confirm: ")
    N.name:SetText(qhex(w.quality) .. w.name .. "|r")
    N.name:SetWidth(math.min(300, N.name:GetStringWidth()))
    N.tail:SetText(" at " .. ex(w.buyout))
  elseif S.note then
    N.text:SetText(S.note)
  end
end

local function paintBags()
  local n, row = #rows, focusRow()
  arrive(row) -- 21.1: an item that has just come into view sends its one search
  T.order:SetShown(n > 0)
  ui.relabel(T.order, S.sort == "profit" and "Most profit" or "Bag order")
  T.order:SetWidth(math.ceil(T.order:GetFontString():GetStringWidth()) + 17)
  paintQueue()
  local empty = row == nil
  H.frame:SetShown(not empty)
  B.frame:SetShown(not empty)
  P.frame:SetShown(not empty)
  E.frame:SetShown(empty)
  if empty then
    disableAllPost() -- nothing in view: nothing to post
    return paintEmpty()
  end
  local price, chosen = priceOf(row)
  local blizz = row.kind == "item" and QF.ahOpen and inBlizzardSell(row)
  local nb = row.m and nearbyOf(row, price)
  V.row, V.nb, V.quality, V.sfx = row, nb, row.m and row.m.fx.q or row.quality, row.m and row.m.part ~= "0" and row.m.sfx or nil
  paintHead(row)
  paintBody(row, nb)
  paintStrip(row, price, chosen, blizz, nb)
end

function paint()
  if not (page and page:IsVisible()) then return end
  local bagsOn = S.view == "bags"
  bagsView:SetShown(bagsOn)
  aucView:SetShown(not bagsOn)
  T.view:set(bagsOn and 1 or 2)
  T.view.parts[1]:SetText("In your bags " .. #rows)
  T.view.parts[2]:SetText("Your auctions" .. (S.owned and (" " .. #S.owned) or ""))
  fitSeg(T.view, 24)
  paintNotice()
  if bagsOn then paintBags() else S.seen = nil; T.order:Hide(); paintAuctions() end -- back to In your bags: an arrival
end

-- The Most profit order (P3 4.4), fixed when chosen or shown: You make, highest first; no basis, then stackables last.
local function profitOrder()
  local list = {}
  for i, row in ipairs(rows) do
    local price = row.kind ~= "stack" and priceOf(row)
    local mk = price and make(price, row.m and row.m.basis)
    list[i] = { guid = row.guid, i = i, g = row.kind == "stack" and 2 or mk and 0 or 1, v = mk or 0 }
  end
  table.sort(list, function(a, b)
    if a.g ~= b.g then return a.g < b.g end
    if a.v ~= b.v then return a.v > b.v end
    return a.i < b.i
  end)
  S.order = {}
  for i, x in ipairs(list) do S.order[i] = x.guid end
end
local function ordered(list)
  local pos, keep = {}, {}
  for i, g in ipairs(S.order) do pos[g] = i end
  for _, row in ipairs(list) do if pos[row.guid] then keep[#keep + 1] = row end end
  table.sort(keep, function(a, b) return pos[a.guid] < pos[b.guid] end)
  for _, row in ipairs(list) do
    if not pos[row.guid] then
      keep[#keep + 1] = row
      S.order[#S.order + 1] = row.guid
    end
  end
  return keep
end

-- Rebuild the queue and its models (pure reads), keep the focus on its item (or move it on: 9.4), then paint.
function refresh()
  if not page then return end
  local list = scanBags()
  local c, led, now = QF.ctx(), QF.ledger(), QF.now()
  S.markup, S.markupN, S.markupDefault = Core.sellMarkup(led.flips)
  local items, stacks = {}, {}
  for _, row in ipairs(list) do
    if row.kind == "item" then row.m = model(row, c, led, now) end
    if row.kind == "stack" then stacks[#stacks + 1] = row else items[#items + 1] = row end
  end
  for _, row in ipairs(stacks) do items[#items + 1] = row end -- stacks last, each part in bag order
  rows = S.sort == "profit" and S.order and ordered(items) or items
  if not indexOf(S.focus) then -- the focused item left with no post of ours (or nothing was focused yet)
    local at, pick = math.min(S.focusAt or 1, #rows + 1), nil
    for k = at, #rows do if postable(rows[k]) then pick = rows[k]; break end end
    for k = at - 1, 1, -1 do if not pick and postable(rows[k]) then pick = rows[k] end end
    pick = pick or rows[1]
    setFocus(pick and pick.guid)
  end
  S.focusAt = indexOf(S.focus) or S.focusAt
  paint()
end

-- Clicks that send ---------------------------------------------------------------------------------------------------
-- Check nearby now's one browse (7.6) for this row: its type, slot, quality and the Levels range; Snipe is told first.
-- The caller checked the AH and the throttle.
local function sendNear(row)
  local fx, x = row.m.fx, QF.db.opt.sellRange
  local classes = fx.class == 4 and { 4, { class = 4, sub = fx.sub }, { class = 4, inv = fx.inv == 20 and 5 or fx.inv } }
    or { { class = fx.class, sub = fx.sub } }
  local quality = fx.q or row.quality
  local q = QF.searchQuery({ text = "", qualities = { quality }, classes = classes, minLevel = math.max(1, fx.req - x), maxLevel = fx.req + x })
  QF.browseTaken()
  C_AuctionHouse.SendBrowseQuery(q)
  S.check = { guid = row.guid, x = x, waiting = true,
    q = { classes = q.itemClassFilters, qualities = { [quality] = true }, minLevel = q.minLevel, maxLevel = q.maxLevel } }
  local k = "near:" .. row.guid .. ":" .. x
  S.checked[k], S.noFresh[k] = GetTime(), nil
  stop(S.capTok)
  S.cap = nil
end
local function checkNow()
  local row = focusRow()
  if not (row and row.kind == "item" and row.m) then return end
  if not QF.ahOpen then return caption(AH_ONLY, AH_ONLY) end
  if not ready() then return caption(BUSY, "Busy: the Auction House needs a moment") end
  if not (row.m.gear and row.m.fx.req) then return end
  sendNear(row)
  paint()
end

-- Check this item now (7.6): one item search for every listing of the item (QF.searchKey with any suffix: gear's cleared
-- key the Sell tab's way, SendSellSearchQuery; anything else its exact key with SendSearchQuery). false: nothing sent (an
-- item with no suffix whose item level the client has not loaded yet).
local function sendItem(row)
  local key, sell = QF.searchKey(row.id, nil, row.m and row.m.fx.ilvl)
  if not key then return false end
  QF.itemSearch(key, sell)
  local k = "item:" .. row.id
  S.checked[k], S.noFresh[k] = GetTime(), nil
  return true
end
local function checkItem()
  local row = focusRow()
  if not (row and row.m) then return end
  if not QF.ahOpen then return caption(AH_ONLY, AH_ONLY) end
  if not ready() then return caption(BUSY, "Busy: the Auction House needs a moment") end
  if not sendItem(row) then return caption("Item info loading: press again", "Item info loading: press again") end
  paint()
end

-- The one search an item that comes into view sends by itself (21.1-21.3). Post waits for its answer, 5 s at most
-- once it is sent; with no answer, a failure or a replaced browse it unlocks and the line under Post says the prices
-- are the scan's (also when that item comes back into view under 60 s, until a search of that kind is sent again).
local function autoEnd(a, ok)
  if S.auto[a.guid] ~= a then return end
  stop(a.tok)
  S.auto[a.guid] = not ok and { guid = a.guid, row = a.row, k = a.k, stale = true } or nil
  S.noFresh[a.k] = not ok or nil
  if ok and not a.stale then S.moved = { guid = a.guid, price = a.price } end
end
local function autoWait(a) stop(a.tok); a.tok = after(5, function() autoEnd(a, false); if paint then paint() end end) end
local function autoSend(a)
  a.sent = true
  if a.kind == "near" then sendNear(a.row) else sendItem(a.row) end
  autoWait(a)
end
-- Every paint of In your bags passes the item in view; a new one (with the AH open) is an arrival: one search, the
-- browse for gear, else the item search; none for a stack, a posted or posting tile, or under 60 s after the same
-- kind of check of it. The throttle not ready: it waits for THROTTLED_SYSTEM_READY, the only one waiting. While a
-- post is unresolved nothing comes into view: the item in view when it resolves is the arrival (so no search goes out
-- between the auctions of a Post all).
local function recent(k) return GetTime() - (S.checked[k] or -60) < 60 end
-- At each arrival (21.3) a search still waiting for the throttle is cancelled and the last-scan words go; a sent one
-- runs on to its answer or its 5 s, so an item back in view before then has its wait again (its check is under 60 s
-- old: arrive leaves it), and one back after a 5 s with no answer has the last-scan words again (S.noFresh).
function arrive(row)
  if S.pend then return end
  local key = QF.ahOpen and row and row.guid or nil
  if key == S.seen then return end
  S.seen = key
  for g, a in pairs(S.auto) do if not a.sent then stop(a.tok); S.auto[g] = nil end end
  if not (key and postable(row) and row.m) then return end
  local fx = row.m.fx
  local kind = row.m.gear and fx.req and "near" or "item"
  local k = kind == "near" and ("near:" .. row.guid .. ":" .. QF.db.opt.sellRange) or ("item:" .. row.id)
  if recent(k) then
    if S.noFresh[k] then S.auto[key] = { guid = key, row = row, k = k, stale = true } end -- still the scan's prices
    return
  end
  local a = { guid = key, row = row, kind = kind, k = k }
  S.auto[key] = a
  autoWait(a)
  if ready() then autoSend(a) end
end

-- Events --------------------------------------------------------------------------------------------------------------
local ev = {}

-- A result's time left in the list's words (from its band's top).
local function leftWords(band)
  local s = band and select(2, C_AuctionHouse.GetTimeLeftBandInfo(band))
  if not s then return "live" end
  return s <= 1800 and BAND[0] or s <= 7200 and BAND[1] or s <= 43200 and BAND[2] or BAND[3]
end

-- Every item search, ours or Blizzard's: the lowest other listing and the count (Your auctions); a generic key's
-- results (QF.everyListing) are every live listing of that item, all suffixes, yours marked (Check this item now).
-- Every answer, an exact key's too, is its suffixes' newest look in db.live (docs/V043_SPEC.md 8).
function ev.ITEM_SEARCH_RESULTS_UPDATED(itemKey)
  local low, n, list = nil, 0, {}
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if r and (r.buyoutAmount or 0) > 0 then
      local u = unitPrice(r.buyoutAmount, r.quantity)
      local mine = r.containsOwnerItem or r.containsAccountItem or false
      if not mine then low, n = math.min(low or u, u), n + 1 end
      local part = partOf(QF.keyFromLink(r.itemLink))
      list[#list + 1] = { p = u, n = 1, id = itemKey.itemID, part = part, sfx = part ~= "0" and QF.sfxName(part) or nil,
        band = leftWords(r.timeLeft), mine = mine }
    end
  end
  local ks = Core.itemKeyString(itemKey)
  S.lows[ks] = { low = low, n = n, t = QF.now() }
  local by = {} -- each suffix's others' prices: that key's newest look, for the fair value (23.3)
  for _, e in ipairs(list) do
    local name = e.part == "0" and "0" or e.sfx
    if name and not e.mine then by[name] = by[name] or {}; table.insert(by[name], e.p) end
  end
  for name, ps in pairs(by) do QF.recordLive(itemKey.itemID, name, ps, #ps) end
  if QF.everyListing(itemKey) then
    S.liveItem[itemKey.itemID] = { at = QF.now(), list = list }
    -- answered (21.3), also by the button's search while it waits; a later answer also clears the last-scan words
    for _, a in pairs(S.auto) do if a.row.id == itemKey.itemID and (a.stale or a.kind == "item") then autoEnd(a, true) end end
  end
  if S.waiting == ks then S.waiting, S.status = nil, nil end
  live()
  QF.fire(S.onLive, itemKey)
end
ev.ITEM_SEARCH_RESULTS_ADDED = ev.ITEM_SEARCH_RESULTS_UPDATED -- rows Blizzard's list loads as it scrolls

-- Your posted copies a browse row b can hold (7.6): that item with the row's suffix (an item without one: both nil),
-- asking more than its cheapest.
local function yoursIn(led, b)
  local k, n = b.itemKey, 0
  for _, lot in ipairs(led.open) do
    if lot.ask and lot.ask > b.minPrice and Core.itemIDFromKey(lot.key or "") == k.itemID
      and QF.sfxOfKey(lot.key) == QF.db.sfxId[k.itemSuffix or 0] then n = n + 1 end
  end
  return n
end

-- Check nearby now's answer: ours only when every row fits what it asked for (as Snipe's check), else someone else's.
-- Your own rows are kept, marked (7.6).
function ev.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
  local ck = S.check
  if not (ck and ck.waiting) then return end
  ck.waiting = false
  local res = C_AuctionHouse.GetBrowseResults()
  for _, b in ipairs(res) do
    local k = b.itemKey
    local info = C_AuctionHouse.GetItemKeyInfo(k)
    if not Core.fits(ck.q, QF.factsFor(k.itemID, k, info and info.quality)) then
      if S.auto[ck.guid] then autoEnd(S.auto[ck.guid], false) end
      return caption("Replaced: press again", "Replaced by another search: press Check nearby now again")
    end
  end
  local led, list = QF.ledger(), {}
  for _, b in ipairs(res) do
    local k, own = b.itemKey, false
    for _, p in ipairs(b.containsOwnerItem and led.asks[k.itemID] or NONE) do if p == b.minPrice then own = true end end
    -- the others': a row holding yours whose cheapest is not your ask counts your copies in it fewer (at least 1, never
    -- under 1: its cheapest is another seller's); one whose cheapest is yours keeps its total (7.6)
    local n = b.totalQuantity or 1
    if b.containsOwnerItem and not own then n = math.max(1, n - math.max(1, yoursIn(led, b))) end
    if (b.minPrice or 0) > 0 then
      local sx, info = k.itemSuffix or 0, C_AuctionHouse.GetItemKeyInfo(k)
      if sx > 0 and info and info.itemName then QF.learnSuffix(info.itemName, nil, true, nil, sx) end -- as Snipe: its suffix's name
      local fx = QF.factsFor(k.itemID, nil, nil, true)
      if info and info.itemName then -- its base name (its suffix name off the end) and, with no stored level, the key's
        local name, sn = info.itemName, QF.db.sfxId[sx]
        if sx > 0 and sn and name:sub(-#sn - 1) == " " .. sn then name = name:sub(1, -#sn - 2) end
        S.browsed[k.itemID] = { name = name, ilvl = not (fx.req or fx.ilvl) and (k.itemLevel or 0) > 0 and k.itemLevel or nil }
      end
      list[#list + 1] = { p = b.minPrice, n = n, id = k.itemID, part = sx == 0 and "0" or ("~" .. sx),
        sfx = QF.db.sfxId[sx], band = "live", lvl = fx.req or fx.ilvl, mine = own or nil, from = true } -- its cheapest only
      -- that key's newest look, for the fair value (23.3): one price, its cheapest; a grouped row (suffix 0) says none
      if not own and sx > 0 then QF.recordLive(k.itemID, QF.db.sfxId[sx], { b.minPrice }, n) end
    end
  end
  S.live[ck.guid] = { x = ck.x, at = QF.now(), full = C_AuctionHouse.HasFullBrowseResults(), list = list }
  if S.auto[ck.guid] then autoEnd(S.auto[ck.guid], true) end -- answered (21.3)
  live()
end
function ev.AUCTION_HOUSE_BROWSE_FAILURE()
  if S.check and S.check.waiting then
    S.check.waiting = false
    if S.auto[S.check.guid] then autoEnd(S.auto[S.check.guid], false) end
    caption("Failed: press again", "The search failed: press Check nearby now again")
  end
end

-- Ours from Refresh, or Blizzard's Auctions tab querying them itself. A changed list moves rows: Cancel off for 1 s.
function ev.OWNED_AUCTIONS_UPDATED()
  local old = S.ownedIDs
  S.owned, S.ownedAt, S.ownedIDs, S.cancelled = C_AuctionHouse.GetOwnedAuctions(), QF.now(), {}, {}
  for i, a in ipairs(S.owned) do S.ownedIDs[i] = a.auctionID end
  if old then
    local changed = #old ~= #S.ownedIDs
    for i, id in ipairs(S.ownedIDs) do if old[i] ~= id then changed = true end end
    if changed then disarm() end
  end
  live()
end

-- Blizzard asks to confirm: our Confirm post, never an automatic confirm. A warning or an error while nothing of ours
-- is pending may come during our Post's own call, before its PostClick: that PostClick (same frame) takes it.
function ev.AUCTION_HOUSE_POST_WARNING()
  if S.pend then warned(); live() else S.warnAt = GetTime() end
end
local function failed()
  if S.pend then release("The post failed: see Blizzard's message.") else S.errAt = GetTime() end
end
ev.AUCTION_HOUSE_POST_ERROR = failed
ev.UI_ERROR_MESSAGE = failed -- any message: a late CREATED still books the right item (P3 11.4)
-- Most failures (not enough gold, item not found, busy) come here, not as POST_ERROR.
function ev.AUCTION_HOUSE_SHOW_ERROR()
  if not S.pend and S.cancel then return endCancel("The cancel failed: see Blizzard's message") end
  failed()
end

-- Also fires for an auction someone bought, so only our pending cancel's ID counts. Mail logs the cancel itself. The
-- row stays in place, greyed; every Cancel stays off 1 s more, so a double-click's second click cancels nothing.
function ev.AUCTION_CANCELED(auctionID)
  local c = S.cancel
  if not c or c.auctionID ~= auctionID then return end
  stop(S.cancelTok)
  S.cancel, S.cancelTok = nil, nil
  QF.logEvent({ e = "fee", id = auctionID, name = c.name, link = c.link, cost = c.cost })
  S.cancelled[auctionID] = true
  S.status, S.statusWarn = "Cancelled: it comes back by mail", false -- the row stays, greyed; the strip names it
  disarm()
  live()
end

-- our Check next was dropped: say so, or "Checking..." would stay up
function ev.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
  if S.waiting then
    S.waiting, S.status, S.statusWarn = nil, BUSY, true
    paint()
  end
end
function ev.AUCTION_HOUSE_THROTTLED_SYSTEM_READY()
  local a = S.auto[S.focus] -- 21.1: the arrival's one search, sent now only if that item is still the one in view
  if a and not (a.sent or a.stale) and a.guid == S.seen and page and page:IsVisible() and S.view == "bags"
    and QF.ahOpen and ready() then
    if recent(a.k) then a.sent = true else autoSend(a) end -- a click sent the same search meanwhile: its answer ends the wait
  end
  paint()
end
function ev.BAG_UPDATE_DELAYED() pair(S.pend); live() end -- a copy gone: a CREATED that came first books it (21.5)
function ev.CURSOR_CHANGED() paint() end -- an item dropped in or taken out of Blizzard's Sell slot: Post again or not
-- names and stack sizes arriving: one refresh for a burst
local soon
function ev.GET_ITEM_INFO_RECEIVED()
  if soon or not (page and page:IsVisible()) then return end
  soon = true
  C_Timer.After(0.2, function() soon = false; live() end)
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...) ev[event](...) end)
for name in pairs(ev) do frame:RegisterEvent(name) end

QF.onLog(live) -- a post, sale or cancel changes which lots wait in the bags
QF.onScanDone(live)
QF.onAH(function(open)
  if not open then
    release(nil)
    if S.cancel then endCancel(nil) end
    S.posted, S.released, S.waiting, S.status, S.check = {}, {}, nil, nil, nil
  end
  live()
end)
ui.onTick[#ui.onTick + 1] = function() if page and page:IsVisible() then paint() end end -- gold, the throttle, the hold

-- Ledger's "Sell >": the bags view with that item in focus, on its Nearby
-- listings; nothing sent.
function QF.showSell(name)
  if not page then return end
  refresh() -- the rows now, before In your bags shows: it comes into view on this item, one arrival (21.1)
  S.view = "bags"
  for _, row in ipairs(rows) do
    if row.name == name then
      setFocus(row.guid)
      S.body, S.lineOffset = "nearby", 0
      if page:IsVisible() then return paint() end
      return ui.showTab("sell") -- its OnShow refreshes and paints
    end
  end
  if page:IsVisible() then paint() else ui.showTab("sell") end
  notice(name .. " is not in your bags")
end

-- Build ---------------------------------------------------------------------------------------------------------------
-- A restricted-call button (rule 1): no global name, left clicks only; the caller sets OnClick and PostClick once.
local function actionButton(parent)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:RegisterForClicks("LeftButtonUp")
  b:SetMotionScriptsWhileDisabled(true) -- tooltipText ("Open the Auction House") on a disabled button
  return b
end

local function words(parent, px, token, t)
  local fs = ui.text(parent, px, token)
  fs:SetText(t or "")
  return fs
end
local function tipped(fs) -- a font string's own tooltip (fs.tipText), on a frame over it
  local f = CreateFrame("Frame", nil, fs:GetParent())
  f:SetAllPoints(fs)
  ui.tip(f, function() return fs.tipText end)
  return f
end
local function at(f, parent, x, y) f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y) end

-- A table's scroll track (Snipe's): a thumb as tall as the share of rows shown, placed by the offset.
local function track(box, count)
  local t = CreateFrame("Frame", nil, box)
  box.track = t
  t:SetPoint("TOPRIGHT", -3, -26)
  t:SetWidth(10)
  ui.fill(t, "000000", 0.35)
  local tl = t:CreateTexture(nil, "BORDER")
  tl:SetPoint("TOPLEFT")
  tl:SetPoint("BOTTOMLEFT")
  tl:SetWidth(1)
  tl:SetColorTexture(ui.rgb(C.line))
  t.thumb = t:CreateTexture(nil, "ARTWORK")
  t.thumb:SetWidth(8)
  t.thumb:SetColorTexture(ui.rgb(C.frame))
  if not count then return t end
  local inner = box.refresh
  box.refresh = function()
    inner()
    local all, n = count(), 0
    for _, r in ipairs(box.rows) do if r:IsShown() then n = n + 1 end end
    t:SetHeight(t.room)
    t.thumb:SetShown(all > n)
    if all > n then
      t.thumb:SetHeight(math.max(16, math.floor(t.room * n / all)))
      t.thumb:SetPoint("TOP", 0, -math.floor(t.room * box.offset / all))
    end
  end
  return t
end

local function makeAuc(r)
  r.icon:SetPoint("LEFT", r, "TOPLEFT", 5, -19)
  r.name:ClearAllPoints()
  r.name:SetPoint("TOPLEFT", 44, -4)
  r.name:SetWidth(286)
  selLook(r)
  r.meta = ui.line(r, FONTS[12][2], 286)
  r.meta:SetPoint("TOPLEFT", 44, -21)
  for k = 2, 3 do
    r.cells[k]:ClearAllPoints()
    r.cells[k]:SetPoint("TOPRIGHT", r, "TOPLEFT", k == 2 and 416 or 508, -4)
  end
  ui.styled(r.cells[3], { FONTS[14][2], "body" })
  r.left = words(r, 12, "sec")
  r.left:SetPoint("TOPRIGHT", r, "TOPLEFT", 416, -21)
  r.when = words(r, 12, "sec")
  r.when:SetPoint("TOPRIGHT", r, "TOPLEFT", 508, -21)
  local c = CreateFrame("Frame", nil, r)
  c:SetHeight(18)
  c:SetPoint("TOPLEFT", 520, -3)
  c.bg = ui.fill(c, C.chip)
  c.edge = ui.edge(c, C.line2)
  c.check = c:CreateTexture(nil, "ARTWORK")
  c.check:SetAtlas(ui.CHECK)
  c.check:SetSize(10, 10)
  c.check:SetPoint("LEFT", 6, 0)
  c.label = words(c, 12, "white")
  ui.tip(c, function(self) return self.tipText end)
  r.chip = c
  r.by = words(r, 12, "warn")
  r.by:SetPoint("TOPLEFT", 520, -23)
end

-- The ▼ art (2b's sort arrow, pointing down) in gold.
local function arrow(parent)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetAtlas(ui.ARROW)
  t:SetDesaturated(true)
  t:SetVertexColor(ui.rgb(C.gold))
  t:SetTexCoord(unpack(ui.ARROW_DOWN))
  t:SetSize(10, 8)
  return t
end

local function buildQueue(bv)
  local q = ui.inset(bv)
  Q.frame = q
  at(q, bv, 12, 72)
  q:SetSize(736, 32)
  local function step(dir)
    if GetTime() - (S.confirmAt or -9) < 1 then return end -- a double-click's 2nd click on Confirm post lands on >
    local i = indexOf(S.focus)
    local r = i and nearest(i, dir)
    if r then setFocus(r.guid); paint() end
  end
  Q.prev = ui.btn(q, "quiet", 28, 26, "<", function() step(-1) end)
  at(Q.prev, q, 3, 3)
  ui.tip(Q.prev, function(self) return self.tipText end)
  Q.next = ui.btn(q, "quiet", 28, 26, ">", function() step(1) end)
  at(Q.next, q, 623, 3)
  ui.tip(Q.next, function(self) return self.tipText end)
  Q.tiles = {}
  for k = 1, 6 do
    local t = CreateFrame("Button", nil, q)
    t:SetSize(94, 26)
    at(t, q, 35 + 98 * (k - 1), 3)
    ui.fill(t, C.head)
    t.tint = ui.fill(t, C.gold, 0.12, "BORDER")
    t.edge = ui.edge(t, C.line2)
    t.icon = t:CreateTexture(nil, "ARTWORK")
    t.icon:SetSize(20, 20)
    t.icon:SetPoint("TOPLEFT", 4, -3)
    t.border = t:CreateTexture(nil, "OVERLAY")
    t.border:SetTexture("Interface\\Common\\WhiteIconFrame")
    t.border:SetAllPoints(t.icon)
    t.check = t:CreateTexture(nil, "ARTWORK")
    t.check:SetAtlas(ui.CHECK)
    t.check:SetSize(10, 10)
    t.check:SetPoint("LEFT", 28, 0)
    t.alert = t:CreateTexture(nil, "OVERLAY", nil, 1)
    t.alert:SetTexture(ui.ALERT)
    t.alert:SetSize(12, 12)
    t.alert:SetPoint("TOPLEFT", t.border, "TOPLEFT", -3, 2) -- on the icon's corner: tile (1, -1)
    t.text = ui.line(t, FONTS[12][2], 62)
    ui.itemClick(t, function(self)
      local s = self.slot
      if s.page then S.page = s.page elseif rows[s.i] then setFocus(rows[s.i].guid) end
      paint()
    end, function(self) return self.slot and self.slot.i and rowItem(rows[self.slot.i]) end)
    ui.tip(t, function(self) return self.tipText end)
    Q.tiles[k] = t
  end
  Q.pos = words(q, 14, "white")
  Q.pos:SetPoint("RIGHT", q, "TOPLEFT", 733, -16)
  Q.empty = words(q, 12, "sec", "No items to sell in your bags. Bound items are hidden.")
  Q.empty:SetPoint("LEFT", q, "TOPLEFT", 12, -16)
  q:EnableMouseWheel(true)
  q:SetScript("OnMouseWheel", function(_, delta) -- one page; never changes focus
    local n = #rows
    if n <= 6 then return end
    if delta < 0 and lastOf(n, S.page) < n then S.page = lastOf(n, S.page) + 1
    elseif delta > 0 and S.page > 1 then S.page = S.page == 6 and 1 or S.page - 4 end
    paint()
  end)
end

local function buildHead(bv)
  local h = CreateFrame("Frame", nil, bv)
  H.frame = h
  at(h, bv, 12, 108)
  h:SetSize(736, 40)
  H.icon = h:CreateTexture(nil, "ARTWORK")
  H.icon:SetSize(36, 36)
  H.icon:SetPoint("TOPLEFT", 0, -2)
  H.border = h:CreateTexture(nil, "OVERLAY")
  H.border:SetTexture("Interface\\Common\\WhiteIconFrame")
  H.border:SetAllPoints(H.icon)
  H.name = ui.line(h, FONTS[16][2], 500)
  H.name:SetPoint("TOPLEFT", 46, 0)
  H.meta = ui.line(h, FONTS[12][2], 500)
  H.meta:SetTextColor(ui.rgb(C.sec))
  H.meta:SetPoint("TOPLEFT", 46, -21)
  tipped(H.meta)
  H.check = ui.btn(h, "quiet", 160, 28, "Check this item now", checkItem)
  H.check:SetPoint("TOPRIGHT", 0, -6)
  ui.tip(H.check, function(self) return self.tipText end)
end

local function buildBody(bv)
  local b = ui.inset(bv)
  B.frame = b
  at(b, bv, 12, 152)
  b:SetSize(736, 326)
  B.view = ui.seg(b, { "Nearby listings", "History" }, 30, function(i)
    S.body, S.lineOffset = i == 1 and "nearby" or "history", 0
    paint()
  end)
  at(B.view, b, 8, 4)
  B.view.tips[1] = "Listings with your suffix near this item at your last scan. Sends nothing."
  B.view.tips[2] = "This item's listing prices, and your sales, log and sales seen with your suffix. Sends nothing."
  local lv = words(b, 12, "gold", "Levels")
  lv:SetPoint("LEFT", B.view, "RIGHT", 14, 0)
  local function step(by)
    local o = QF.db.opt
    o.sellRange = math.max(0, math.min(20, o.sellRange + by))
    refresh() -- group 3 and its range; under decision 1 A no price moves; nothing sent
  end
  B.minus = ui.btn(b, "quiet", 24, 24, "-", function() step(-1) end)
  B.minus:SetPoint("LEFT", lv, "RIGHT", 6, 0)
  ui.tip(B.minus, function() return "Narrower level range. Sends nothing." end)
  B.range = ui.line(b, FONTS[14][2], 34, "CENTER")
  B.range:SetPoint("LEFT", B.minus, "RIGHT", 0, 0)
  B.rangeTip = tipped(B.range)
  B.plus = ui.btn(b, "quiet", 24, 24, "+", function() step(1) end)
  B.plus:SetPoint("LEFT", B.minus, "RIGHT", 34, 0)
  ui.tip(B.plus, function() return "Wider level range. Sends nothing." end)
  B.checkNow = ui.btn(b, "secondary", 140, 26, "Check nearby now", checkNow)
  B.checkNow:SetWidth(math.ceil(B.checkNow:GetFontString():GetStringWidth()) + 24)
  B.checkNow:SetPoint("TOPRIGHT", -8, -6)
  ui.tip(B.checkNow, function(self) return self.tipText end)
  B.cap = ui.line(b, FONTS[12][2], nil, "RIGHT")
  B.capTip = tipped(B.cap)
  B.histCap = words(b, 12, "sec", "From your saved scans and your own log. Sends nothing.")
  B.histCap:SetPoint("LEFT", B.view, "RIGHT", 14, 0)
  B.nearbyOnly = { lv, B.minus, B.range, B.rangeTip, B.plus, B.checkNow, B.cap, B.capTip }
  -- the list (7.5): 12 pooled lines, every kind's parts on each
  local list = CreateFrame("Frame", nil, b)
  B.list = list
  at(list, b, 4, 38)
  list:SetSize(718, ROOM)
  B.lines = {}
  for i = 1, 12 do
    local l = CreateFrame("Button", nil, list)
    l:SetSize(718, 26)
    l:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * 26)
    l.bg = ui.fill(l, C.head)
    l.bar = l:CreateTexture(nil, "BORDER")
    l.bar:SetColorTexture(ui.rgb(C.gold))
    l.bar:SetPoint("TOPLEFT")
    l.bar:SetPoint("BOTTOMLEFT")
    l.under = l:CreateTexture(nil, "BORDER")
    l.under:SetColorTexture(ui.rgb(C.line2))
    l.under:SetPoint("BOTTOMLEFT")
    l.under:SetPoint("BOTTOMRIGHT")
    l.under:SetHeight(1)
    l.top = l:CreateTexture(nil, "BORDER")
    l.top:SetColorTexture(ui.rgb(C.dim))
    l.top:SetPoint("TOPLEFT")
    l.top:SetPoint("TOPRIGHT")
    l.top:SetHeight(1)
    l.chev = arrow(l)
    l.fs = {}
    for k = 1, 8 do l.fs[k] = ui.line(l, FONTS[12][2]) end
    l.badge = ui.badge(l, "yours", 18)
    l.badge:set("Yours", "Your own listing at your last scan: shown, never counted in the suggestion or fair value")
    l.parts = { l.bg, l.bar, l.under, l.top, l.chev, l.badge }
    local hl = l:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)
    l:SetHighlightTexture(hl)
    ui.itemClick(l, function(self) if self.act then self.act() end end, function(self)
      local it = self.it
      if it and it.kind == "listing" then return rowItem(V.row) end
      if it and it.kind == "similar" then return { key = tostring(it.id), sfx = V.sfx or "0", name = nameOf(it.id) } end
    end)
    ui.tip(l, function(self) return self.tipText end)
    B.lines[i] = l
  end
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(_, delta) -- one line; layoutLines clamps it
    S.lineOffset = math.max(0, S.lineOffset - delta)
    paint()
  end)
  B.track = track(b)
  B.track:ClearAllPoints()
  at(B.track, b, 722, 38)
  B.track:SetHeight(ROOM)
end

local function buildStrip(bv)
  local s = ui.inset(bv)
  P.frame = s
  at(s, bv, 12, 482)
  s:SetSize(736, 124)
  P.cards = {}
  for k, name in ipairs(CARDS) do
    local cd = ui.btn(s, "quiet", 110, 40, nil, function()
      local row = focusRow()
      if not row then return end
      S.choice[row.guid], S.custom[row.guid] = name, nil
      paint()
    end)
    at(cd, s, 10 + 118 * (k - 1), 8)
    cd.label = ui.line(cd, FONTS[12][2])
    cd.price = ui.line(cd, FONTS[14][2])
    ui.tip(cd, function(self) return self.tipText end)
    P.cards[k] = cd
  end
  P.listAt = words(s, 12, "gold", "List at")
  P.listAt:SetPoint("LEFT", s, "TOPLEFT", 10, -71)
  P.copper = C_AuctionHouse.SupportsCopperValues()
  P.boxes = {}
  local x = 10 + math.ceil(P.listAt:GetStringWidth()) + 10
  for i, c in ipairs({ { 52, 4 }, { 38, 2 }, { 38, 2 } }) do
    local b = CreateFrame("EditBox", nil, s, "InputBoxTemplate")
    b:SetAutoFocus(false)
    b:SetNumeric(true)
    b:SetMaxLetters(c[2])
    b:SetSize(c[1], 34)
    b:SetFontObject(FONTS[20][2])
    b:SetJustifyH("RIGHT")
    b:SetPoint("LEFT", s, "TOPLEFT", x, -71)
    b:SetScript("OnTextChanged", function(_, user)
      local row = focusRow()
      if not (user and row and row.kind == "item") then return end
      S.custom[row.guid] = boxValue()
      paint() -- the price, You make, the reason and Post (re-armed only through arm's rule)
    end)
    b:SetScript("OnTabPressed", function() -- Tab / Shift-Tab between the shown boxes
      local n = P.copper and 3 or 2
      P.boxes[(i + (IsShiftKeyDown() and n - 2 or 0)) % n + 1]:SetFocus()
    end)
    b:SetScript("OnEnterPressed", function() -- keeps the price; never posts, never changes item
      for _, x2 in ipairs(P.boxes) do x2:ClearFocus() end
      paint()
    end)
    b:SetScript("OnEscapePressed", b.ClearFocus)
    ui.tip(b, function() return "Type your own price. Enter keeps it and never posts." .. (P.boxTip or "") .. " Sends nothing." end)
    local coin = s:CreateTexture(nil, "ARTWORK")
    coin:SetAtlas(COINS[i])
    coin:SetSize(10, 10)
    coin:SetPoint("LEFT", b, "RIGHT", 2, 0)
    if i == 3 and not P.copper then b:Hide(); coin:Hide() end
    P.boxes[i] = b
    x = x + c[1] + 18
  end
  P.makeLbl = words(s, 12, "gold", "You make")
  at(P.makeLbl, s, 264, 55)
  P.make = words(s, 14, "white")
  P.make:SetPoint("LEFT", P.makeLbl, "RIGHT", 6, 0)
  tipped(P.make)
  P.dep = ui.line(s, FONTS[12][2], 210)
  P.dep:SetTextColor(ui.rgb(C.sec))
  at(P.dep, s, 264, 75)
  tipped(P.dep)
  P.why = words(s, 12, "body")
  at(P.why, s, 10, 92)
  P.why:SetSize(464, 31)
  P.why:SetJustifyH("LEFT")
  P.why:SetJustifyV("TOP")
  P.why:SetWordWrap(true)
  P.why:SetMaxLines(2)
  P.durLbl = words(s, 12, "gold", "Post for")
  P.durLbl:SetPoint("LEFT", s, "TOPLEFT", 486, -23)
  P.dur = ui.seg(s, DURS, 30, function(i)
    QF.db.opt.sellDur = i
    paint()
  end, 52)
  P.dur:SetPoint("TOPRIGHT", s, "TOPLEFT", 726, -8)
  for i = 1, 3 do P.dur.tips[i] = "QuickFlips' own default for every post, saved. Blizzard's duration setting is never changed. Sends nothing." end
  -- Post (9.1): the one restricted button, its two scripts set once
  pb = CreateFrame("Button", nil, s, "UIPanelButtonTemplate")
  pb:RegisterForClicks("LeftButtonUp")
  pb:SetMotionScriptsWhileDisabled(true)
  pb:SetScript("OnClick", postOnClick)
  pb:SetScript("PostClick", postPostClick)
  ui.setKind(pb, "primary")
  pb:SetSize(240, 44)
  at(pb, s, 486, 44)
  pb:SetText("Post")
  -- "1 / all" (21.4): Post takes this copy only, or every copy; per item, sends nothing
  P.all = ui.seg(s, { "1", "all" }, 28, function(i)
    local row = focusRow()
    if row then S.one[row.guid] = i == 1 or nil end
    paint()
  end, { 24, 28 })
  at(P.all, s, 673, 52)
  P.all.tips[1] = "Post this copy only. Sends nothing."
  P.all.tips[2] = "Post every copy of this item with this suffix, in one click at this price each. Sends nothing."
  P.all:Hide()
  pb.check = pb:CreateTexture(nil, "OVERLAY")
  pb.check:SetAtlas(ui.CHECK)
  pb.check:SetSize(10, 10)
  pb.check:SetPoint("RIGHT", pb:GetFontString(), "LEFT", -4, 0)
  P.statusCheck = s:CreateTexture(nil, "ARTWORK")
  P.statusCheck:SetAtlas(ui.CHECK)
  P.statusCheck:SetSize(10, 10)
  at(P.statusCheck, s, 486, 94)
  P.status = words(s, 12, "sec")
  at(P.status, s, 486, 92)
  P.status:SetSize(240, 31)
  P.status:SetJustifyH("LEFT")
  P.status:SetJustifyV("TOP")
  P.status:SetWordWrap(true)
  P.status:SetMaxLines(2)
end

local function buildEmpty(bv)
  local e = ui.inset(bv)
  E.frame = e
  at(e, bv, 12, 108)
  e:SetSize(736, 498)
  E.title = words(e, 16, "gold", "Nothing to sell in your bags")
  E.title:SetPoint("TOP", 0, -200)
  E.body = words(e, 12, "body")
  E.body:SetPoint("TOP", E.title, "BOTTOM", 0, -12)
  E.body:SetWidth(460)
  E.body:SetJustifyH("CENTER")
  E.body:SetWordWrap(true)
  E.btn = ui.btn(e, "quiet", 160, 28, "Your auctions >", function() S.view = "auctions"; paint() end)
  E.btn:SetPoint("TOP", E.body, "BOTTOM", 0, -12)
  ui.tip(E.btn, function() return "Your auctions, their status and Cancel. Sends nothing." end)
end

local function buildAuctions(pg)
  aucView = CreateFrame("Frame", nil, pg)
  aucView:SetAllPoints()
  local av = aucView
  A.refresh = ui.btn(av, "quiet", 96, 28, "Refresh", function()
    if not QF.ahOpen then S.status, S.statusWarn = AH_ONLY, true
    elseif not ready() then S.status, S.statusWarn = BUSY, true
    else
      C_AuctionHouse.QueryOwnedAuctions(OWN_SORT)
      S.status = nil
    end
    paint()
  end)
  A.refresh:SetPoint("TOPLEFT", 12, -74)
  ui.tip(A.refresh, function() return "Asks the Auction House for your auctions. Sends 1 request." end)
  A.checkBtn = ui.btn(av, "secondary", 132, 30, "Check next", function()
    local a = A.next
    if not a then return end
    if not QF.ahOpen then S.status, S.statusWarn = AH_ONLY, true
    elseif not ready() then S.status, S.statusWarn = BUSY, true
    else
      QF.itemSearch(a.itemKey) -- the auction's own key: SendSearchQuery
      S.waiting, S.status, S.statusWarn = Core.itemKeyString(a.itemKey), "Checking " .. aucName(a) .. "...", false
    end
    paint()
  end)
  A.checkBtn:SetPoint("LEFT", A.refresh, "RIGHT", 8, 0)
  ui.tip(A.checkBtn, function(self) return self.tipText end)
  A.checked = words(av, 12, "sec")
  A.checked:SetPoint("LEFT", A.checkBtn, "RIGHT", 8, 0)
  A.status = ui.line(av, FONTS[12][2], 360, "RIGHT")
  A.status:SetPoint("RIGHT", av, "TOPLEFT", 748, -88)
  local AT = { "Your auctions as the Auction House lists them, cheapest first. Rows never re-sort.",
    "Your buyout and the time it has left.",
    "The cheapest other listing of this item (same item level and suffix) seen in an item search in the last 15 min, yours left out.",
    "Lowest, Undercut, Sold or Not checked.", "What Blizzard charges to cancel each one." }
  A.list = ui.makeTable(av, { cols = { { "Item", nil, AT[1] }, { "Your price", 92, AT[2] }, { "Lowest now", 92, AT[3] },
      { "Status", 98, AT[4] }, { "Cancel (cost)", 106, AT[5] } }, gap = 0, pad = 10, rows = 11, h = 38, icon = 30, head = 26,
    headFont = FONTS[12][1], nameFont = FONTS[14][2], cellFont = FONTS[14][2], hl = "hover", fill = fillAuc,
    items = function() return S.owned or NONE end, click = function(a) S.aSel = a.auctionID; paint() end, empty = "", price = aucItem,
    tip = function(a) if a.itemLink then GameTooltip:SetHyperlink(a.itemLink) else GameTooltip:SetText(aucName(a)) end return true end,
    make = makeAuc })
  for _, r in ipairs(A.list.rows) do
    local b = actionButton(r)
    b:SetHeight(28)
    b:SetNormalFontObject(FONTS[12][1])
    b:SetHighlightFontObject(FONTS[12][2])
    b:SetDisabledFontObject(FONTS[12][3])
    b:SetPoint("RIGHT", r, "TOPLEFT", 716, -19)
    b:SetScript("OnClick", function(self) local id = self.auctionID; if id then C_AuctionHouse.CancelAuction(id) end end)
    b:SetScript("PostClick", function(self)
      if not self.auctionID then return end
      local c = { auctionID = self.auctionID, cost = self.cost, name = self.name, link = self.link }
      S.cancel, S.status, S.statusWarn = c, "Cancelling...", false
      stop(S.cancelTok)
      S.cancelTok = after(WAIT, function() if S.cancel == c then endCancel("No answer to the cancel: Refresh to check") end end)
      refresh() -- every Cancel off while S.cancel is set
    end)
    r.cancel = b
  end
  A.list:SetPoint("TOPLEFT", 12, -108)
  A.list:SetWidth(736)
  A.list.heads[1]:ClearAllPoints()
  A.list.heads[1]:SetPoint("LEFT", A.list, "TOPLEFT", 43, -14)
  for k, right in pairs({ [2] = 422, [3] = 514 }) do
    A.list.heads[k]:ClearAllPoints()
    A.list.heads[k]:SetPoint("RIGHT", A.list, "TOPLEFT", 3 + right - 6, -14)
  end
  A.list.heads[4]:ClearAllPoints()
  A.list.heads[4]:SetPoint("LEFT", A.list, "TOPLEFT", 3 + 520, -14)
  A.list.heads[5]:ClearAllPoints()
  A.list.heads[5]:SetPoint("RIGHT", A.list, "TOPLEFT", 3 + 716, -14)
  ui.styled(A.list.empty, { FONTS[12][2], "sec" })
  track(A.list, function() return #(S.owned or NONE) end)
  A.list.track.room = 11 * 38
  local strip = ui.inset(av)
  strip:SetPoint("TOPLEFT", 12, -556)
  strip:SetSize(736, 50)
  A.sName = ui.line(strip, FONTS[14][2], 300)
  A.sName:SetPoint("TOPLEFT", 10, -6)
  A.sMeta = ui.line(strip, FONTS[12][2], 400)
  A.sMeta:SetTextColor(ui.rgb(C.sec))
  A.sMeta:SetPoint("LEFT", A.sName, "RIGHT", 0, 0)
  A.sText = ui.line(strip, FONTS[12][2], 716)
  A.sText:SetPoint("TOPLEFT", 10, -27)
end

function ui.buildSell(pg)
  page = pg
  -- the header strip (4.2): the view switch and Order; UI.lua lays out the house, the scan line and Scan
  T.view = ui.seg(pg, { "In your bags", "Your auctions" }, 30, function(i)
    S.view = i == 1 and "bags" or "auctions"
    paint()
  end, 140)
  T.view:SetPoint("TOPLEFT", 12, -35)
  T.view.tips[1] = "Every sellable item in your bags, one at a time. Sends nothing."
  T.view.tips[2] = "Your auctions, their status and Cancel. Sends nothing."
  T.order = ui.btn(pg, "link", nil, 16, "Bag order", function()
    if S.sort == "profit" then
      S.sort, S.order = "bag", nil
      refresh()
    else
      S.sort = "profit"
      profitOrder()
      rows = ordered(rows)
      S.focusAt = indexOf(S.focus) or S.focusAt
      local i = indexOf(S.focus)
      if i then S.page = pageFor(i, #rows) end
      paint()
    end
  end)
  T.order:GetFontString():ClearAllPoints()
  T.order:GetFontString():SetPoint("LEFT", 2, 0)
  T.order:SetPoint("LEFT", T.view, "RIGHT", 8, 0)
  T.orderArrow = arrow(T.order)
  T.orderArrow:SetPoint("LEFT", T.order:GetFontString(), "RIGHT", 3, 0)
  ui.tip(T.order, function()
    return "Bag order, or most profit first. The order is set when you choose it and never changes under the mouse. Sends nothing."
  end)

  -- In your bags (4.3)
  bagsView = CreateFrame("Frame", nil, pg)
  bagsView:SetAllPoints()
  buildQueue(bagsView)
  buildHead(bagsView)
  buildBody(bagsView)
  buildStrip(bagsView)
  buildEmpty(bagsView)
  buildAuctions(pg)

  -- the notice bar (4.1): over the queue row and the auctions controls row, above them; Confirm post and "<name> is
  -- not in your bags" only
  local nb = CreateFrame("Frame", nil, pg)
  N.frame = nb
  nb:SetFrameStrata("HIGH")
  nb:SetPoint("TOPLEFT", 12, -72)
  nb:SetSize(736, 32)
  ui.fill(nb, "15120f")
  ui.fill(nb, C.warn, 0.10, "BORDER")
  ui.edge(nb, "8a6a2a")
  N.icon = nb:CreateTexture(nil, "ARTWORK")
  N.icon:SetTexture(ui.ALERT)
  N.icon:SetSize(12, 12)
  N.icon:SetPoint("LEFT", 8, 0)
  N.text = words(nb, 12, "body")
  N.text:SetPoint("LEFT", 24, 0)
  N.name = ui.line(nb, FONTS[12][2], 300)
  N.name:SetPoint("LEFT", N.text, "RIGHT", 0, 0)
  N.tail = words(nb, 12, "body")
  N.tail:SetPoint("LEFT", N.name, "RIGHT", 0, 0)
  confirm = actionButton(nb)
  ui.setKind(confirm, "secondary")
  confirm:SetSize(120, 26)
  confirm:SetPoint("RIGHT", -8, 0)
  confirm:SetText("Confirm post")
  confirm.tooltipText = "Posts it as Blizzard asked. AH action: 1 auction."
  confirm:SetScript("OnClick", function() local p = QF.sell.warn; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.ConfirmPostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end)
  confirm:SetScript("PostClick", function()
    if not S.warn then return end
    local p = S.warn
    S.warn, S.confirmAt = nil, GetTime()
    stop(p.tok)
    p.tok = after(5, giveUp(p))
    refresh()
  end)
  nb:Hide()

  pg:SetScript("OnShow", function()
    refresh()
    if S.sort == "profit" then -- the order is fixed again each time the page shows
      profitOrder()
      rows = ordered(rows)
      paint()
    end
  end)
  pg:SetScript("OnHide", function() -- the placeholders go with the page; showing it again is an arrival (21.1)
    S.posted, S.released, S.seen = {}, {}, nil
  end)
  -- the page's parts by name (the layout preview's paths and the tests read them)
  pg.top, pg.bags, pg.queue, pg.head, pg.body, pg.strip, pg.empty = T, bagsView, Q.frame, H.frame, B.frame, P.frame, E.frame
  pg.Q, pg.H, pg.B, pg.P, pg.E, pg.A = Q, H, B, P, E, A
  pg.post, P.post = pb, pb
  pg.auctions, pg.aucList, pg.notice, pg.confirm = aucView, A.list, nb, confirm
end
