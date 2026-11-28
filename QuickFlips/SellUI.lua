local _, ns = ...
local QF, Core = ns.QF, ns.Core
local ui = QF.ui
local C, FONTS = ui.C, ui.FONTS

-- The Sell tab (docs/V2_PHASE3_SPEC.md): In your bags, every sellable item priced, ranked among similar listings and
-- posted with one click on its own row; Your auctions, with their status, Check next and Cancel. UI.lua builds the
-- panel and calls ui.buildSell once; a refresh only sets text, colours, sizes, points and visibility. Rule 1: the
-- OnClick of Post, Confirm post and Cancel is that one restricted call plus pure reads, and all bookkeeping runs in
-- PostClick. A search or query is one per click, only with the AH open and the throttle ready; events, timers and
-- showing the tab send nothing.
local FRESH, WAIT = 900, 10 -- a listing seen in a search or Check now counts for 15 min; a cancel waits 10 s
local DURS = { "2 h", "8 h", "24 h" } -- PostItem's duration index on Forever
local SORT = { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } }
local OWN_SORT = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
local AH_ONLY, BUSY = "Open the Auction House", "Busy: press again"
local NONE = {}
local MODES = { "suggested", "quick", "fair", "usual" }
local LABEL = { suggested = "Suggested", quick = "Quick", fair = "Fair", usual = "Your usual" }
local QNAME = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }
local COINS = { "coin-gold", "coin-silver", "coin-copper" }
local W = 400 -- the Sell ruler's width
-- Your auctions' status chips (12.3): text, fill, edge, text colour, check
local CHIP = { lowest = { "Lowest", "1e1b18", "ffd100", "ffd100", true }, undercut = { "Undercut", "2a1a00", "6b4a00", "ffb84a" },
  sold = { "Sold", "0f2207", "2d5a1a", "8fe36f", true }, unchecked = { "Not checked", "1e1b18", "4d4842", "c2bcb2" },
  cancelled = { "Cancelled", "1e1b18", "4d4842", "e6e0d6" } }

-- S (QF.sell): session memory. lows: ItemKey string -> { low, n, t } from every item search; owned: the last
-- GetOwnedAuctions(); view: "bags" or "auctions"; mode: the Suggest choice; rowMode / custom / dur / x / same: per item
-- GUID, its own point, typed price, duration, level range and Same suffix only; sel: the selected GUID; order: the Most
-- profit order (GUIDs); posted: GUID -> a posted row's placeholder; pend: the one unresolved post; late: posts released
-- without a CREATED (60 s); released: GUID -> each of them, for its row (4.4); warn: the post Blizzard asked to confirm
-- (Confirm's OnClick reads it); live: GUID -> Check now's set; liveItem: itemID -> Check this item now's set; check:
-- Check now's wait; cancel: the cancel in flight; cancelled: auctionIDs cancelled this visit; trace: the last post, for
-- /qf stats.
local S = { lows = {}, onOwned = QF.hooks(), view = "bags", mode = "suggested", sort = "bag", rowMode = {}, custom = {},
  dur = {}, x = {}, same = {}, posted = {}, late = {}, released = {}, live = {}, liveItem = {}, cancelled = {} }
QF.sell = S -- onOwned: after each owned-auctions read (the Ideas tab)

local page, bagsView, aucView, confirm
local T, D, RU, A, N = {}, {}, {}, {}, {} -- the top rows, the bags detail, its ruler, Your auctions, the notice bar
local rows = {} -- In your bags as shown: item, stack, posting and posted rows

local function m(c, mode) return QF.money(c, mode or "table") end
local function colored(token, s) return "|cff" .. (C[token] or token) .. s .. "|r" end
local function ready() return C_AuctionHouse.IsThrottledMessageSystemReady() end
local function fresh(ks) local k = ks and S.lows[ks]; if k and QF.now() - k.t <= FRESH then return k end end
local function durOf(guid) return S.dur[guid] or QF.db.opt.sellDur end
local function pctOf(p, fair) return math.floor(p / fair * 100 + 0.5) end
local function ago(s) return s < 60 and "just now" or ui.ago(s) end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
local function short(c) return (QF.money(c, "signed"):gsub("^%+", "")) end -- "1s", "50s", "3g 49s": no zero copper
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

local refresh, paint
local function live() if page and page:IsVisible() then refresh() end end

-- The notice bar's message for 8 s (a display timer; it sends nothing).
local function notice(msg)
  stop(S.noteTok)
  S.note = msg
  S.noteTok = after(8, function() S.note = nil; if paint then paint() end end)
  paint()
end

-- Posting (11) ----------------------------------------------------------------------------------------------------
-- A post released without a CREATED (no answer, an error, the AH closed): kept 60 s in S.late for a late CREATED.
local function release(msg)
  local p = S.pend
  if not p then return end
  stop(p.tok)
  S.pend, S.warn = nil, nil
  p.lateAt = GetTime()
  S.late[#S.late + 1] = p
  S.released[p.guid] = p -- its row stays a placeholder if the item has left (4.4)
  if msg then notice(msg) else live() end
end
local function giveUp(p)
  return function() if S.pend == p then release("No answer from the server: check Your auctions") end end
end

-- Blizzard asked to confirm the pending post: Confirm post on the notice bar, 60 s, never an automatic confirm.
local function warned()
  local p = S.pend
  S.warn = p
  stop(p.tok)
  p.tok = after(60, function()
    if S.pend ~= p then return end
    S.pend, S.warn = nil, nil -- no auction exists without the confirm: dropped, not kept for a late CREATED
    notice("Not confirmed: post it again to list it")
  end)
end

local bagList -- In your bags' table (its rows hold the Post buttons)
local function disableAllPost()
  for _, r in ipairs(bagList.rows) do
    r.pb.post = nil
    r.pb:Disable()
  end
end

-- Every row's Post button shares these two (rule 1). OnClick: only the PostItem call behind the slot and GUID reads
-- of the row's prepared table (nil while it may not post); PostClick: every Post off at once, then the bookkeeping.
local function postOnClick(self) local p = self.post; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.PostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end

-- OnClick's guard passing means it called PostItem; failing with the item elsewhere in the bags means it moved
-- before the click (no call); failing with it nowhere means the call took it. A warning or an error during the call
-- itself fires before this, in the same frame (warnAt / errAt). The post is booked only at its CREATED.
local function postPostClick(self)
  local p = self.post
  local warn, err = S.warnAt == GetTime(), S.errAt == GetTime()
  S.warnAt, S.errAt = nil, nil
  if not p then return end -- OnClick read nil: it made no call
  disableAllPost() -- every row's Post, before any guard: a second click of a double-click hits a disabled button
  local here = p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid
  S.trace = { here = here, at = GetTime() }
  if not here and inBags(p.guid) then return notice("It moved in your bags: click Post again") end
  if err then return notice("The post failed: see Blizzard's message") end
  local x = {}
  for k, v in pairs(p) do x[k] = v end
  x.at, x.row = GetTime(), p.guid
  S.pend = x
  if warn then warned() else x.tok = after(5, giveUp(x)) end
  refresh()
end

-- Which post a CREATED belongs to (Data.lua books it), never by order alone: the one unresolved post, or among it and
-- the released ones, the oldest whose item has left the bags. nil: not ours (logged unfilled, filled from Refresh).
function QF.claimPost(auctionID)
  local now = GetTime()
  for i = #S.late, 1, -1 do if now - S.late[i].lateAt > 60 then table.remove(S.late, i) end end
  local list = {}
  if S.pend and not S.warn then list[1] = S.pend end
  for _, p in ipairs(S.late) do list[#list + 1] = p end
  local p
  if #list == 1 and list[1] == S.pend then
    p = S.pend -- Limit: a Blizzard Sell tab post in the same 0.3 s would be booked as ours; /qf stats tells if a bag read can decide
  else
    table.sort(list, function(a, b) return a.at < b.at end)
    for _, x in ipairs(list) do if not inBags(x.guid) then p = x; break end end
  end
  if not p then return nil end
  -- One item makes one auction: its newest post (a retry after a failure) is booked, every other post of it dropped.
  local pend = not S.warn and S.pend
  if pend and pend.guid == p.guid then p = pend else for _, x in ipairs(S.late) do if x.guid == p.guid then p = x end end end
  for i = #S.late, 1, -1 do if S.late[i].guid == p.guid then table.remove(S.late, i) end end
  if S.pend and S.pend.guid == p.guid then stop(S.pend.tok); S.pend, S.warn = nil, nil end
  local gone = not inBags(p.guid)
  S.posted[p.guid] = { kind = "posted", guid = p.guid, bag = p.bag, slot = p.slot, dur = p.dur, price = p.buyout, name = p.name,
    link = p.link, icon = p.icon, quality = p.quality, at = now, m = p.m }
  if S.trace then S.trace.gone, S.trace.after = gone, now - p.at end
  live()
  return { link = p.link, key = p.key, name = p.name, amt = p.buyout, dep = p.dep, dur = p.dur, qty = 1 }
end

-- Bags (4) --------------------------------------------------------------------------------------------------------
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
      name = pd.name, link = pd.link, icon = pd.icon, quality = pd.quality, at = pd.at, m = pd.m }
  end
  if S.pend then hold(S.pend) end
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

-- Pricing (5, 6) --------------------------------------------------------------------------------------------------
-- L: every similar listing with same (5.2) and base: Check now's live set for this range while fresh, else the last
-- scan's; Check this item now's live listings in place of the base item's own.
local function listings(row, fx, x, c)
  local lv, src = S.live[row.guid], nil
  if lv and QF.now() - lv.at <= FRESH and lv.x == x then src = lv else src = QF.similarListings(row.id, fx, x, c) end
  local li = S.liveItem[row.id]
  if li and QF.now() - li.at > FRESH then li = nil end
  local part, sfx = row.key and row.key:match("^%d+:(.+)$") or "0", QF.sfxOfKey(row.key)
  local L = {}
  local function add(e)
    local same
    if part ~= "0" then same = e.part == part or (sfx ~= nil and e.sfx == sfx) else same = e.id == row.id and e.part == "0" end
    L[#L + 1] = { p = e.p, same = same, base = e.id == row.id, id = e.id, sfx = e.sfx }
  end
  for _, e in ipairs(src.list) do if not (li and e.id == row.id) then add(e) end end
  for _, e in ipairs(li and li.list or NONE) do add(e) end
  table.sort(L, function(a, b) return a.p < b.p end)
  return L, src, li
end

-- A row's model: its facts, fair value, L, the pricing r, the ruler points, its basis, band and last sale.
local function model(row, c, led, now)
  local fx = QF.factsFor(row.id)
  fx.sfx = QF.sfxOfKey(row.key)
  local x = S.x[row.guid] or QF.db.opt.sim
  local _, _, _, _, f = QF.market(row.key, row.id, c)
  local L, src, li = listings(row, fx, x, c)
  local basis = row.lot and row.lot.cost + row.lot.sunk
  local last, sold = Core.lastSale(led.flips, row.key, now)
  local r = Core.sellPrice({ fair = f.v, L = L, last = last, markup = S.markup, basis = basis, vendor = fx.vendor, cut = QF.cut(),
    copperOK = c.copperOK })
  local pts = {}
  for _, p in ipairs(Core.sellChoices(r)) do pts[p[1]] = p[2] end
  local lo, hi = Core.listedBand(QF.db.h[c.house][tostring(row.id)], c.today)
  local at = fx.req or fx.ilvl
  return { f = f, fx = fx, x = x, L = L, src = src, li = li, r = r, pts = pts, basis = basis, last = last, sold = sold,
    band = lo and { lo, hi }, gear = Core.simGroup(fx.class, fx.sub, fx.inv, fx.q) ~= nil,
    range = at and ((fx.req and "req. " or "ilvl ") .. (at - x) .. "-" .. (at + x)) }
end

-- The price a row shows and the point it is (nil: a typed price): its own point, else the Suggest choice; a point a
-- row hasn't got (Quick and Fair without a fair value) shows Suggested.
local function priceOf(row)
  if S.pend and S.pend.guid == row.guid then return S.pend.buyout, S.pend.chosen end
  if row.kind ~= "item" then return row.price, nil end
  local typed = S.custom[row.guid]
  if typed then return typed, nil end
  local mode = S.rowMode[row.guid] or S.mode
  if row.m.pts[mode] then return row.m.pts[mode], mode end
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

-- "plate legs" (the type and slot), or "listings of this item" for other goods.
local function nounOf(mm)
  local fx = mm.fx
  if not mm.gear then return "listings of this item" end
  local ty = C_Item.GetItemSubClassInfo(fx.class, fx.sub)
  local slot = ui.NOUNS[fx.inv]
  if fx.class ~= 4 then return ty and ty:lower() or "weapons" end
  return ((ty and ty ~= "") and (ty:lower() .. " ") or "") .. (slot or "items")
end

local function usualWords(mm)
  if mm.r.usualWhy == "last" then return "your last sale" end
  return ("%.2fx fair"):format(S.markup) .. (S.markupDefault and ", a default" or "")
end

-- "No price: 2 similar items, no history" without its "No price" (as UI.lua's whyWords).
local function whyWords(f) return (QF.fairWhy(f):gsub("^No price: ", ""):gsub("^No price · ", "")) end

local function liveWords(mm) return (mm.src.full ~= nil or mm.li) and "just now" or "at your last scan" end

-- The meta line (8.3): text, warn, and the full line with the cheap note for the tooltip. drop: 1 drops Req., 2 the slot too.
local function metaOf(row, price, chosen, drop)
  if row.kind == "stack" then return "Stackable: sell it in Blizzard's Sell tab" end
  if row.kind == "posted" then return "Posted for " .. DURS[row.dur] .. " at " .. m(row.price, "price") end
  local mm = row.m
  if not mm then return "Posting for " .. DURS[row.dur] .. " at " .. m(row.price, "price") end
  local r = mm.r
  if not chosen and price and price > 0 and price < r.floor then
    return mm.basis and ("Below break-even (" .. m(r.floor, "exact") .. "): loses money")
      or ("Below vendor price (" .. m(r.floor - 1, "exact") .. "): a vendor pays more"), true
  end
  if held(r, chosen) then
    if mm.basis then return "Paid " .. m(mm.basis) .. (r.fair and (", fair " .. m(r.fair)) or "") .. ": at break-even", true end
    return "Vendor pays more: at vendor price + 1c", true
  end
  if chosen == "suggested" and r.fairFloor and not r.rival then return "Held at fair " .. m(price, "price") .. ": above most similar", true end
  if r.step == 1 then return "No price: under 3 in 4 similar listings", true end
  if r.step == 2 then return "No price: 1s under its cheapest, " .. m(r.cheapest), true end
  if r.step == 3 then return "No price: set it yourself", true end
  local fx, p = mm.fx, {}
  local slot = fx.inv and fx.inv > 0 and C_Item.GetItemInventorySlotInfo(fx.inv)
  if slot and slot ~= "" and (drop or 0) < 2 then p[#p + 1] = slot end
  if fx.req and (drop or 0) < 1 then p[#p + 1] = "Req. " .. fx.req end
  local lot = row.lot
  if lot then p[#p + 1] = lot.farmed and "farmed" or ("paid " .. m(mm.basis, "price")) end
  local same = 0
  for _, e in ipairs(mm.L) do if e.same then same = same + 1 end end
  local suffix = row.key and row.key:find("^%d+:") ~= nil
  local word = suffix and "same suffix" or "same item"
  if mm.gear and same > 0 then p[#p + 1] = word .. ": " .. same .. " listed"
  elseif r.cheap > 0 then p[#p + 1] = r.cheap .. " cheap skipped"
  elseif mm.gear then p[#p + 1] = word .. ": none" end
  return table.concat(p, " · ")
end

local function rankWords(k, n, what)
  if n == 1 then return "Nothing similar is listed" .. (what or "") .. "." end
  return (k == 1 and "the cheapest" or ("the " .. Core.ordinal(k) .. " cheapest")) .. " of " .. n
end

-- The reasoning (9.4): the first sentence that matches the row, then the Suggested tails.
local function whyOf(row, price, chosen)
  if row.kind == "posted" then
    return "Posted for " .. DURS[row.dur] .. " at " .. m(row.price, "price") .. ". The row stays where it was, so the rows below never move."
  end
  if row.kind == "posting" or S.pend and S.pend.guid == row.guid then
    return "Posting for " .. DURS[row.dur or S.pend.dur] .. " at " .. m(price, "price") .. ": waiting for the server. The row stays where it was."
  end
  local mm = row.m
  local r, f = mm.r, mm.f
  if not chosen then
    if not price or price < 1 then return "Enter a price in the boxes, or click a point on the ruler for a suggestion." end
    local k, n = Core.sellRank(mm.L, price)
    return "Your own price: " .. (r.fair and (pctOf(price, r.fair) .. "% of fair value, ") or "") .. Core.ordinal(k) .. " of " .. n
      .. " similar listings. Click a point on the ruler to go back to a suggestion."
  end
  if held(r, chosen) and r.fair then
    if mm.basis then
      return "Fair value " .. m(r.fair) .. " is under what you paid (" .. m(mm.basis) .. "), so the price is held at break-even, "
        .. m(price, "price") .. ". Listing lower loses money."
    end
    return "Fair value " .. m(r.fair) .. " is under what a vendor pays, so the price is held at the vendor price + 1c, " .. m(price, "price") .. "."
  end
  local scan = liveWords(mm)
  if r.step == 1 then
    return "No fair value yet (" .. whyWords(f) .. "). Kept under 3 in 4 of the " .. #mm.L .. " similar listings: " .. m(price, "price") .. "."
  elseif r.step == 2 then
    return "No fair value yet (" .. whyWords(f) .. "): 1s under its cheapest listing " .. scan .. " (" .. m(r.cheapest, "price") .. "): "
      .. m(price, "price") .. ". Check this item now for live prices."
  elseif r.step == 3 then
    return "No fair value and nothing similar listed: set the price yourself. It starts at "
      .. (mm.basis and "break-even, " or "the vendor price + 1c, ") .. m(r.floor, "exact") .. "."
  end
  local noun, u = nounOf(mm), r.usual
  if chosen == "suggested" then
    local s
    if r.counted < 3 then
      s = "Only " .. plural(r.counted, "similar listing") .. " counted, too few to compare: your usual " .. m(u) .. " (" .. usualWords(mm) .. ")."
    else
      local t = math.min(u, math.max(r.fair, r.cap - 100))
      if r.fairFloor then
        s = "Your usual " .. m(u) .. " is over the top quarter of " .. r.counted .. " similar " .. noun
          .. ", but a cheap market never pushes it below fair: " .. m(t, "price") .. "."
      elseif r.capped then
        local below = 0
        for _, e in ipairs(mm.L) do if e.p * 2 >= r.fair and e.p < u then below = below + 1 end end
        s = "Your usual " .. m(u) .. " is above " .. below .. " of " .. r.counted .. " similar " .. noun .. ": kept under the top quarter, "
          .. m(t, "price") .. "."
      else
        s = "Your usual " .. m(u) .. " (" .. usualWords(mm) .. ") is under the top quarter of " .. r.counted .. " similar " .. noun .. ", so it stands."
      end
    end
    local cheap = r.cheap > 0 and (" Skipped " .. r.cheap .. " under " .. m(r.cheapUnder) .. " (likely sniped).") or ""
    local sfx = QF.sfxOfKey(row.key)
    local same = false
    for _, e in ipairs(mm.L) do if e.same then same = true end end
    local rival, none = "", ""
    if row.key and row.key:find("^%d+:") then
      if r.rival then rival = ' 1s under the other "' .. (sfx or "same suffix") .. '" at ' .. m(r.rival) .. ": " .. m(price, "price") .. "."
      elseif not same and sfx then none = ' No other "' .. sfx .. '" is listed.' end
    elseif r.rival then
      rival = " 1s under another listing of this item at " .. m(r.rival) .. ": " .. m(price, "price") .. "."
    end
    if lines12(s .. cheap .. rival .. none, W) <= 3 then return s .. cheap .. rival .. none end
    if lines12(s .. cheap .. rival, W) <= 3 then return s .. cheap .. rival end
    return s .. rival
  end
  local k, n = Core.sellRank(mm.L, price)
  if chosen == "quick" then
    if r.quick < r.fair then
      return "Quick: 1s under the cheapest similar listing at 80% of fair or more (" .. m(r.quick + 100, "price") .. "). Sells fastest, makes least."
    end
    for _, e in ipairs(mm.L) do
      if e.p * 5 >= r.fair * 4 then return "Quick: the cheapest similar listing at 80% of fair or more is above fair value, so Quick is fair value." end
    end
    return "Quick: no similar listing is at 80% of fair or more, so Quick is fair value."
  elseif chosen == "fair" then
    return "Fair value " .. m(f.v) .. ", " .. f.ev .. " evidence: " .. QF.fairSources(f) .. "."
  end
  local w = rankWords(k, n)
  return "Your usual: " .. (r.usualWhy == "last" and "your last sale" or (("%.2fx fair"):format(S.markup)
    .. (S.markupDefault and " (a default until 10 sales record fair)" or ""))) .. ", " .. m(price, "price") .. "."
    .. (n == 1 and (" " .. w) or (" It would be " .. w .. "."))
end

-- History and deposit (9.5).
local function historyOf(row)
  local mm = row.m
  local s = mm.band and ("Listed per scan day: " .. m(mm.band[1]) .. "-" .. m(mm.band[2])) or "Not listed in your scans yet"
  if mm.sold > 0 then return s .. " · you sold " .. mm.sold .. " at " .. m(mm.last) end
  local flips = QF.ledger().flips
  for i = #flips, 1, -1 do
    local f = flips[i]
    if f.ask and f.key and f.key ~= row.key and Core.itemIDFromKey(f.key) == row.id then return s .. " · another suffix sold at " .. m(f.ask) end
  end
  local seen = QF.scanSalePrices(QF.house(), tostring(row.id), QF.today())
  return s .. " · " .. (#seen > 0 and (plural(#seen, "sale") .. " seen, last " .. m(seen[#seen])) or "no sales seen yet")
end
local function depositLine(row)
  local dur = durOf(row.guid)
  local s = DURS[dur] .. " deposit " .. m(depositOf(row, dur)) .. ", back if sold"
  if row.m.basis then return s .. " · break-even " .. m(Core.breakEven(row.m.basis, QF.cut()), "exact") end
  if (row.m.fx.vendor or 0) > 0 then return s .. " · vendor pays " .. m(row.m.fx.vendor) end
  return s
end

-- Rows (8) ----------------------------------------------------------------------------------------------------------
local function selRow() for _, r in ipairs(rows) do if r.guid == S.sel then return r end end end
local function indexOf(guid) for i, r in ipairs(rows) do if r.guid == guid then return i end end end

-- The rows in view, the selected one kept in view.
local function shownRows() return QF.db.opt.sellDetails and 5 or 11 end
local function reveal(guid)
  local i, n = indexOf(guid), shownRows()
  if not i then return end
  if i <= bagList.offset then bagList.offset = i - 1 elseif i > bagList.offset + n then bagList.offset = i - n end
end
local function pick(row)
  if not row then return end
  S.sel = row.guid
  paint()
end

-- Post's prepared table and its enable rule (11.2): nil and the reason, or the table PostItem reads.
local function arm(r, row, price, chosen, blizz)
  local pb, dur = r.pb, durOf(row.guid)
  local dep = depositOf(row, dur)
  local why
  if not QF.ahOpen then why = AH_ONLY
  elseif blizz then why = BLIZZ
  elseif S.pend or S.warn then why = "Waiting for the last post to be confirmed"
  elseif not ready() then why = "Busy: the Auction House needs a moment"
  elseif not price or price < 1 then why = "Enter a price"
  elseif GetMoney() < dep then why = "Not enough gold for the " .. m(dep) .. " deposit"
  elseif not inSlot(row) then why = "It moved in your bags: click Post again"
  elseif not (C_AuctionHouse.IsSellItemValid(row.loc, false)
    and C_AuctionHouse.GetItemCommodityStatus(row.loc) == Enum.ItemCommodityStatus.Item) then why = "Blizzard won't take this item" end
  pb.post = not why and { loc = row.loc, guid = row.guid, dur = dur, qty = 1, buyout = price, dep = dep, link = row.link, key = row.key,
    name = row.name, bag = row.bag, slot = row.slot, icon = row.icon, quality = row.quality, m = row.m,
    chosen = chosen } or nil
  pb:SetEnabled(pb.post ~= nil)
  pb.tooltipText = why or ("Posts this one item for " .. DURS[dur] .. " at " .. m(price, "price") .. ". AH action: 1 auction.")
end

local function rankTip(mm, price, k, n, from)
  local r = mm.r
  if n == 1 then return "Nothing similar is listed " .. liveWords(mm) .. "." end
  return "Your price would be " .. rankWords(k, n) .. " similar listings " .. liveWords(mm) .. " (yours included, any suffix). Cheapest: "
    .. m(from) .. "." .. (r.cheap > 0 and (" " .. r.cheap .. " under " .. m(r.cheapUnder) .. " count here but not in the suggestion.") or "")
end

local function fillBag(r, row)
  local sel = S.sel == row.guid
  r.sel:SetShown(sel)
  r.selEdge:show(sel)
  local kind = row.kind
  local stack, posted = kind == "stack", kind == "posted"
  local item = kind == "item" or kind == "posting"
  r:SetAlpha((stack or posted) and 0.7 or 1)
  ui.setItem(r, row.name .. (stack and row.count > 1 and (" ×" .. row.count) or ""), row.quality, row.icon)
  local price, chosen = priceOf(row)
  local mm = row.m
  -- meta: the full line, else without Req., else without the slot too; an item in Blizzard's Sell slot says so
  local blizz = kind == "item" and QF.ahOpen and inBlizzardSell(row)
  local meta, warn = "In Blizzard's Sell tab: post or take it out", true -- the short form: BLIZZ is wider than the line
  if not blizz then meta, warn = metaOf(row, price, chosen) end
  r.meta:SetText(meta)
  r.metaFull = blizz and BLIZZ or meta
  for drop = 1, 2 do if not warn and r.meta:GetStringWidth() > 294 then r.meta:SetText((metaOf(row, price, chosen, drop))) end end
  r.meta:SetTextColor(ui.rgb(warn and C.warn or C.sec))
  -- List at
  r.box:SetShown(item)
  r.at:SetShown(not item)
  if item then
    r.boxText:SetText(price and price > 0 and m(price, "price") or "-")
    r.boxEdge:set(mm and mm.r.step == 3 and C.gold or C.frame)
  else
    r.at:SetText(posted and m(row.price, "price") or "-")
  end
  -- Among similar
  r.rankTip.tipText = nil
  if mm and price and price > 0 then
    local k, n, from = Core.sellRank(mm.L, price)
    ui.styled(r.rank, { FONTS[14][2], "body" })
    r.rank:SetText(Core.rankText(k, n))
    if r.rank:GetStringWidth() > 98 then ui.styled(r.rank, { FONTS[12][2], "body" }) end
    r.from:SetText(from and ("from " .. m(from)) or "listed now")
    r.rankTip.tipText = rankTip(mm, price, k, n, from)
  else
    ui.styled(r.rank, { FONTS[14][2], "sec" })
    r.rank:SetText("-")
    r.from:SetText("")
  end
  -- You make
  local mk = make(price, mm and mm.basis) -- a placeholder keeps its post's model
  r.make:SetText(not stack and mk and ui.signed(mk) or colored("sec", "-"))
  -- Post, Posting..., Posted 8 h
  local posting = S.pend ~= nil and S.pend.guid == row.guid
  r.pb:SetShown(kind == "item" and not posting)
  r.posting:SetShown(posting or kind == "posting")
  r.check:SetShown(posted)
  r.postedText:SetShown(posted)
  if posted then r.postedText:SetText("Posted " .. DURS[row.dur]) end
  if kind == "item" and not posting then arm(r, row, price, chosen, blizz) else r.pb.post = nil end
end

-- The ruler (9.3) ---------------------------------------------------------------------------------------------------
local TICK = { same = C.gold, other = C.body, cheap = C.sec }
local function setRuler(row, price, chosen)
  local mm = row.m
  local pts = Core.sellChoices(mm.r)
  local u = Core.sellRuler(price, mm.L, mm.band, mm.r.fair, pts, W)
  RU.u = u
  -- point labels: all but the chosen one, left to right, each 6 px after the one before, hidden past W
  local order = {}
  for i, p in ipairs(u.points) do order[i] = p end
  table.sort(order, function(a, b) return a.x < b.x end)
  local x0 = -6
  for _, l in pairs(RU.labels) do l:Hide() end
  for _, p in ipairs(order) do
    local l = RU.labels[p.name]
    if p.name ~= chosen then
      l:SetText(LABEL[p.name])
      local w = l:GetStringWidth()
      local left = math.max(x0 + 6, math.floor(p.x - w / 2 + 0.5), 0)
      if left + w <= W then
        l:SetPoint("TOPLEFT", left, 0)
        l:Show()
        x0 = left + w
      end
    end
  end
  -- every choice on the floor (held at break-even): their labels are all under the marker, so say it once
  local all = chosen ~= nil and #order > 1
  for _, p in ipairs(order) do if p.p ~= mm.r.floor then all = false end end
  RU.all:SetShown(all)
  if all then
    RU.all:SetText(mm.basis and "All choices are at break-even" or "All choices are at the vendor price + 1c")
    local w = RU.all:GetStringWidth()
    RU.all:SetPoint("TOPLEFT", math.max(0, math.min(W - w, math.floor(u.price - w / 2 + 0.5))), 0)
  end
  RU.marker:SetPoint("TOPLEFT", u.price - 5, -16)
  RU.fairTick:SetShown(u.fair ~= nil)
  if u.fair then RU.fairTick:SetPoint("TOPLEFT", u.fair - 1, -18) end
  for i, t in ipairs(RU.ticks) do
    local k = u.ticks[i]
    t:SetShown(k ~= nil)
    if k then
      t:SetColorTexture(ui.rgb(TICK[k.kind]))
      t:SetHeight(k.kind == "cheap" and 8 or 14)
      t:SetPoint("TOPLEFT", k.x - 1, k.kind == "cheap" and -25 or -22)
    end
  end
  for _, b in pairs(RU.pts) do b:Hide() end
  local drawn = {}
  table.sort(order, function(a, b)
    local ca, cb = a.name == chosen, b.name == chosen
    if ca ~= cb then return ca end
    return a.x < b.x
  end)
  for _, p in ipairs(order) do
    local free = true
    for _, x in ipairs(drawn) do if math.abs(x - p.x) < 12 then free = false end end
    local b = RU.pts[p.name]
    if free then -- a point on another (the same price, near enough) is that point
      drawn[#drawn + 1] = p.x
      b.p = p.p
      b:SetPoint("TOPLEFT", p.x - 6, -23)
      b.dot:SetColorTexture(ui.rgb(p.name == chosen and C.gold or C.off))
      b:Show()
    elseif p.name ~= chosen then
      RU.labels[p.name]:Hide()
    end
  end
  local band = u.band
  RU.band:SetShown(band ~= nil)
  RU.bandTip:SetShown(band ~= nil)
  RU.bandLabel:SetShown(band ~= nil)
  if band then
    RU.band:SetPoint("TOPLEFT", band[1], -26)
    RU.band:SetWidth(band[2] - band[1])
    local words = m(mm.band[1]) .. "-" .. m(mm.band[2])
    RU.bandTip.tipText = "This item's median listed price per scan day: " .. words .. " (listings, not sales)"
    RU.bandLabel:SetText("listed " .. words)
    local bw = RU.bandLabel:GetStringWidth()
    RU.bandLabel:SetPoint("TOPLEFT", math.max(52, math.min(W - 52 - bw, math.floor((band[1] + band[2]) / 2 - bw / 2 + 0.5))), -53)
  end
  RU.mark:SetText((chosen and (LABEL[chosen] .. " ") or "") .. m(price, "price") .. (mm.r.fair and (" · " .. pctOf(price, mm.r.fair) .. "%") or ""))
  local mw = RU.mark:GetStringWidth()
  local lo, hi = u.price < 60 and 46 or 0, u.price > W - 60 and W - 46 or W
  RU.mark:SetPoint("TOPLEFT", math.max(lo, math.min(hi - mw, math.floor(u.price - mw / 2 + 0.5))), -38)
  RU.lo:SetText(m(u.lo))
  RU.hi:SetText(m(u.hi))
end

-- Similar listed now (9.6) ------------------------------------------------------------------------------------------
local simItems = {} -- the list's rows: { e } most expensive first, with { yours = price } slotted in
local function simList(row, price)
  for i = #simItems, 1, -1 do simItems[i] = nil end
  local mm = row.m
  local only = S.same[row.guid]
  local placed = not (price and price > 0) -- no price: no "yours" row
  for i = #mm.L, 1, -1 do
    local e = mm.L[i]
    if not only or e.same then
      if not placed and e.p < price then simItems[#simItems + 1], placed = { yours = price }, true end
      simItems[#simItems + 1] = { e = e }
    end
  end
  if not placed and #simItems > 0 then simItems[#simItems + 1] = { yours = price } end
end

local function baseName(id) return C_Item.GetItemInfo(id) or ("Item " .. id) end

-- Detail (9) --------------------------------------------------------------------------------------------------------
local function boxValue()
  local b = D.boxes
  return (tonumber(b[1]:GetText()) or 0) * 10000 + (tonumber(b[2]:GetText()) or 0) * 100 + (D.copper and tonumber(b[3]:GetText()) or 0)
end
local function setBoxes(p)
  local b = D.boxes
  for i = 1, 3 do if b[i]:HasFocus() then return end end -- never under the cursor
  local on = p and p > 0
  b[1]:SetText(on and tostring(math.floor(p / 10000)) or "")
  b[2]:SetText(on and ("%02d"):format(math.floor(p / 100) % 100) or "")
  b[3]:SetText(on and D.copper and ("%02d"):format(p % 100) or "")
end

local function fillDetail()
  local row = selRow()
  local kind = row and row.kind
  local priced = kind == "item" and row.m ~= nil
  for _, f in ipairs(D.priced) do f:SetShown(priced) end
  D.nothing:SetShown(row == nil)
  D.stackL:SetShown(kind == "stack")
  D.stackR:SetShown(kind == "stack")
  D.postedR:SetShown(kind == "posted" or kind == "posting")
  D.name:SetShown(row ~= nil)
  D.meta:SetShown(row ~= nil)
  D.why:SetShown(row ~= nil and kind ~= "stack")
  if not row then return end
  local c = row.quality and ITEM_QUALITY_COLORS[row.quality]
  D.name:SetText((c and c.hex or "|cffffffff") .. row.name .. "|r")
  local price, chosen = priceOf(row)
  ui.styled(D.name, FONTS[14][2])
  if kind == "stack" then
    D.name:SetWidth(400)
    D.meta:SetText("Stackable: sell it in Blizzard's Sell tab")
    return
  end
  if not priced then
    D.name:SetWidth(400)
    D.meta:SetText(metaOf(row, price, chosen))
    D.why:SetText(whyOf(row, price, chosen))
    return
  end
  local mm = row.m
  local fx = mm.fx
  -- name and meta
  local ck = D.checkItem
  local li = S.liveItem[row.id]
  ck:SetEnabled(QF.ahOpen == true)
  ck.tipText = not QF.ahOpen and AH_ONLY or ("Asks the AH for every live listing of this item (all suffixes). Sends 1 search."
    .. (li and (" Last checked " .. ago(QF.now() - li.at) .. ".") or ""))
  local room = 404 - 8 - ck:GetWidth()
  D.name:SetWidth(room)
  ui.styled(D.name, FONTS[14][2])
  if D.name:GetStringWidth() > room then ui.styled(D.name, FONTS[12][2]) end
  local p = {}
  local slot = fx.inv and fx.inv > 0 and C_Item.GetItemInventorySlotInfo(fx.inv)
  if slot and slot ~= "" then p[#p + 1] = slot end
  if fx.req then p[#p + 1] = "Req. " .. fx.req end
  if fx.ilvl then p[#p + 1] = "ilvl " .. fx.ilvl end
  if row.lot then p[#p + 1] = row.lot.farmed and "farmed" or ("you paid " .. m(mm.basis, "price")) end
  D.meta:SetText(table.concat(p, " · "))
  -- List at and the row's duration
  setBoxes(price)
  for _, b in ipairs(D.boxes) do b.edge:show(mm.r.step == 3) end
  D.dur:set(durOf(row.guid))
  -- the ruler, the reasoning, history and deposit
  setRuler(row, price or 0, chosen)
  D.why:SetText(whyOf(row, price, chosen))
  D.hist.tipText, D.dep.tipText = historyOf(row), depositLine(row) -- the full lines, should they end in "..."
  D.hist:SetText(D.hist.tipText)
  D.dep:SetText(D.dep.tipText)
  -- Similar listed now
  local cn, why = D.checkNow, nil
  if not QF.ahOpen then why = AH_ONLY
  elseif not mm.gear then why = "Only for armor and weapons: use Check this item now"
  elseif not fx.req then why = "Its required level isn't known yet" end
  cn:SetEnabled(why == nil)
  cn.tipText = why or "Asks the AH for this type, slot, quality and level range. Sends 1 search."
  local only = S.same[row.guid] == true
  local q = QNAME[fx.q or row.quality or 1] or ""
  local tail = ", " .. (mm.gear and mm.range or "any level") .. ", " .. (only and "this suffix" or "any suffix")
  D.scope.tipText = q .. " " .. nounOf(mm) .. tail
  D.scope:SetText(D.scope.tipText)
  if D.scope:GetStringWidth() > 296 then D.scope:SetText((nounOf(mm):gsub("^%l", string.upper)) .. tail) end
  D.within:SetText("within " .. mm.x)
  D.minus:SetEnabled(mm.x > 0)
  D.plus:SetEnabled(mm.x < 10)
  D.sameBox:SetChecked(only)
  for _, f in ipairs(D.gearOnly) do f:SetShown(mm.gear) end -- other goods: no level range or suffix to narrow
  simList(row, price)
  local sfx = QF.sfxOfKey(row.key)
  D.list.empty:SetText(mm.src.stale and not mm.li and "No scan in the last 3 days: press Scan, or Check now for live prices."
    or not mm.gear and "None of this item was listed at your last scan. Check this item now for live prices."
    or only and ('None ends in "' .. (sfx or "this suffix") .. '" in ' .. (mm.range or "range") .. ", so nothing to undercut.")
    or ("Nothing similar was listed at your last scan in " .. (mm.range or "range") .. ". Widen the range or press Check now."))
  D.list.row = row
  D.list.refresh()
  local lv = mm.src.full ~= nil and mm.src
  local live = lv and ("Live, " .. ago(QF.now() - lv.at) .. ": the lowest per item and suffix (all a browse returns).")
  if lv and not lv.full then
    live = lines12(live .. " First 500 only.", 296) <= 2 and (live .. " First 500 only.")
      or ("Live, " .. ago(QF.now() - lv.at) .. ": the lowest per item and suffix. First 500 only.")
  end
  D.cap:SetText(live
    or mm.src.at and ("From your last scan, " .. ui.ago(QF.now() - mm.src.at) .. ": every similar listing, as a buyer sees them.") or "")
end

-- Your auctions (12) ------------------------------------------------------------------------------------------------
local function unitPrice(amount, qty) return math.floor(amount / math.max(qty or 1, 1)) end
local function nameOf(a) return a.itemLink and QF.itemName(a.itemLink) or ("Item " .. a.itemKey.itemID) end

-- sold / lowest / undercut against the lowest other listing an item search showed in the last 15 min, else
-- unchecked; cancelled for one cancelled this visit
local function statusOf(a)
  local yours = a.buyoutAmount and unitPrice(a.buyoutAmount, a.quantity)
  if a.status == Enum.AuctionStatus.Sold then return "sold", yours end -- its price stays on its row, in sec
  local k = fresh(Core.itemKeyString(a.itemKey))
  if S.cancelled[a.auctionID] then return "cancelled", yours, k end
  if not (yours and k) then return "unchecked", yours end
  return (not k.low or yours <= k.low) and "lowest" or "undercut", yours, k
end
S.statusOf = statusOf -- for the Ideas cards (QF.ideas)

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

-- The relist rule (12.4): relisting at the lowest pays when the gap after the cut covers the cancel cost and a new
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
  local p, name = {}, nameOf(a)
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

local function fillAuc(r, a)
  local st, yours, k = statusOf(a)
  local link, id = a.itemLink, a.itemKey.itemID
  ui.setItem(r, nameOf(a), C_Item.GetItemQualityByID(link or id), C_Item.GetItemIconByID(id))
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
  b.auctionID, b.cost, b.name, b.link = not why and a.auctionID or nil, cost, nameOf(a), link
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
  local st, yours, k = statusOf(a)
  local q = C_Item.GetItemQualityByID(a.itemLink or a.itemKey.itemID)
  local c = q and ITEM_QUALITY_COLORS[q]
  A.sName:SetText((c and c.hex or "|cffffffff") .. nameOf(a) .. "|r")
  A.sName:SetWidth(math.min(300, A.sName:GetStringWidth()))
  local p = { "" }
  local fx = QF.factsFor(a.itemKey.itemID)
  local slot = fx.inv and fx.inv > 0 and C_Item.GetItemInventorySlotInfo(fx.inv)
  if slot and slot ~= "" then p[#p + 1] = slot end
  local lot = lotOf(nameOf(a))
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
  cb.tipText = #list == 0 and "Every auction was checked in the last 15 min." or ("Checks " .. nameOf(nxt) .. ". Sends 1 search.")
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

-- Paint and refresh ------------------------------------------------------------------------------------------------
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

local function paintNotice()
  local w = S.warn
  N.frame:SetShown(w ~= nil or S.note ~= nil)
  confirm:SetShown(w ~= nil)
  N.icon:SetShown(w == nil)
  N.name:SetShown(w ~= nil)
  N.tail:SetShown(w ~= nil)
  if w then
    local c = w.quality and ITEM_QUALITY_COLORS[w.quality]
    N.text:SetText("Blizzard asks you to confirm: ")
    N.name:SetText((c and c.hex or "|cffffffff") .. w.name .. "|r")
    N.name:SetWidth(math.min(300, N.name:GetStringWidth()))
    N.tail:SetText(" at " .. m(w.buyout, "exact"))
  elseif S.note then
    N.text:SetText(S.note)
  end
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
  T.details:SetShown(bagsOn)
  ui.relabel(T.details, QF.db.opt.sellDetails and "Hide details" or "Show details")
  T.details:SetWidth(T.details:GetFontString():GetStringWidth() + 24)
  T.dur:set(QF.db.opt.sellDur)
  paintNotice()
  if bagsOn then
    local mode = S.mode
    for i, md in ipairs(MODES) do if md == mode then T.mode:set(i) end end
    T.caption:SetText(mode == "suggested" and "Your usual, under 3 in 4 similar" or mode == "quick" and "1s under the cheapest near fair"
      or mode == "fair" and "What it usually sells for" or ("Your last sale, else " .. ("%.2f"):format(S.markup or 1.25) .. "x fair"))
    T.mode.tips[4] = "Your last sale of this item and suffix, else your markup x fair value (" .. ("%.2f"):format(S.markup or 1.25) .. "x"
      .. (S.markupDefault ~= false and ", a default until 10 sales record their fair value" or "") .. ")."
    ui.relabel(T.sort, S.sort == "profit" and "Sort: Most profit" or "Sort: Bag order")
    local details = QF.db.opt.sellDetails
    D.frame:SetShown(details)
    bagList.track.room = shownRows() * 38
    bagList.setRows(shownRows())
    fillDetail()
  else
    paintAuctions()
  end
end

-- The Most profit order (4.4), fixed when chosen or shown: You make, highest first; no basis, then stackables last.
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

-- Rebuild the bag rows and their models (pure reads), then paint.
function refresh()
  if not page then return end
  local list = scanBags()
  local c, led, now = QF.ctx(), QF.ledger(), QF.now()
  S.markup, S.markupN, S.markupDefault = Core.sellMarkup(led.flips)
  for _, row in ipairs(list) do
    if row.kind == "item" then row.m = model(row, c, led, now) end
  end
  rows = S.sort == "profit" and S.order and ordered(list) or list
  if not indexOf(S.sel) then
    S.sel = nil
    for _, row in ipairs(rows) do if row.kind == "item" then S.sel = row.guid; break end end
    S.sel = S.sel or (rows[1] and rows[1].guid)
  end
  paint()
end

-- Clicks that send ---------------------------------------------------------------------------------------------------
-- Check now (9.6): one browse for this type, slot, quality and level range; Snipe is told first (QF.browseTaken).
local function checkNow()
  local row = selRow()
  if not (row and row.kind == "item") then return end
  if not QF.ahOpen then return notice(AH_ONLY) end
  if not ready() then return notice(BUSY) end
  local fx, x = row.m.fx, row.m.x
  if not (row.m.gear and fx.req) then return end
  local classes = fx.class == 4 and { 4, { class = 4, sub = fx.sub }, { class = 4, inv = fx.inv == 20 and 5 or fx.inv } }
    or { { class = fx.class, sub = fx.sub } }
  local quality = fx.q or row.quality
  local q = QF.searchQuery({ text = "", qualities = { quality }, classes = classes, minLevel = math.max(1, fx.req - x), maxLevel = fx.req + x })
  QF.browseTaken()
  C_AuctionHouse.SendBrowseQuery(q)
  S.check = { guid = row.guid, x = x, waiting = true,
    q = { classes = q.itemClassFilters, qualities = { [quality] = true }, minLevel = q.minLevel, maxLevel = q.maxLevel } }
  paint()
end

-- Check this item now (9.7): one item search for the generic key (every suffix).
local function checkItem()
  local row = selRow()
  if not (row and row.kind == "item") then return end
  if not QF.ahOpen then return notice(AH_ONLY) end
  if not ready() then return notice(BUSY) end
  C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(row.id), SORT, true)
  paint()
end

-- Events --------------------------------------------------------------------------------------------------------------
local ev = {}

-- Every item search, ours or Blizzard's: the lowest other listing and the count (Your auctions); a generic key's
-- results are every live listing of that item, all suffixes (Check this item now).
function ev.ITEM_SEARCH_RESULTS_UPDATED(itemKey)
  local low, n, list = nil, 0, {}
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if r and (r.buyoutAmount or 0) > 0 and not r.containsOwnerItem and not r.containsAccountItem then
      local u = unitPrice(r.buyoutAmount, r.quantity)
      low, n = math.min(low or u, u), n + 1
      local key = QF.keyFromLink(r.itemLink)
      local part = key and key:match("^%d+:(.+)$") or "0"
      list[#list + 1] = { p = u, id = itemKey.itemID, part = part, sfx = part ~= "0" and QF.sfxName(part) or nil }
    end
  end
  local ks = Core.itemKeyString(itemKey)
  S.lows[ks] = { low = low, n = n, t = QF.now() }
  if (itemKey.itemLevel or 0) == 0 and (itemKey.itemSuffix or 0) == 0 then S.liveItem[itemKey.itemID] = { at = QF.now(), list = list } end
  if S.waiting == ks then S.waiting, S.status = nil, nil end
  live()
end
ev.ITEM_SEARCH_RESULTS_ADDED = ev.ITEM_SEARCH_RESULTS_UPDATED -- rows Blizzard's list loads as it scrolls

-- Check now's answer: ours only when every row fits what it asked for (as Snipe's check), else someone else's.
function ev.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
  local ck = S.check
  if not (ck and ck.waiting) then return end
  ck.waiting = false
  local res = C_AuctionHouse.GetBrowseResults()
  for _, b in ipairs(res) do
    local k = b.itemKey
    local info = C_AuctionHouse.GetItemKeyInfo(k)
    if not Core.fits(ck.q, QF.factsFor(k.itemID, k, info and info.quality)) then
      return notice("Replaced by another search: press Check now again")
    end
  end
  local asks, list = QF.ledger().asks, {}
  for _, b in ipairs(res) do
    local k, own = b.itemKey, false
    for _, p in ipairs(b.containsOwnerItem and asks[k.itemID] or NONE) do if p == b.minPrice then own = true end end
    if not own and (b.minPrice or 0) > 0 then
      local sx, info = k.itemSuffix or 0, C_AuctionHouse.GetItemKeyInfo(k)
      if sx > 0 and info and info.itemName then QF.learnSuffix(info.itemName, nil, true, nil, sx) end -- as Snipe: its suffix's name
      list[#list + 1] = { p = b.minPrice, id = k.itemID, part = sx == 0 and "0" or ("~" .. sx), sfx = QF.db.sfxId[sx] }
    end
  end
  S.live[ck.guid] = { x = ck.x, at = QF.now(), full = C_AuctionHouse.HasFullBrowseResults(), list = list }
  live()
end
function ev.AUCTION_HOUSE_BROWSE_FAILURE()
  if S.check and S.check.waiting then
    S.check.waiting = false
    notice("The search failed: press Check now again")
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
  QF.fire(S.onOwned)
end

-- Blizzard asks to confirm: our Confirm post, never an automatic confirm. A warning or an error while nothing of ours
-- is pending may come during our Post's own call, before its PostClick: that PostClick (same frame) takes it.
function ev.AUCTION_HOUSE_POST_WARNING()
  if S.pend then warned(); live() else S.warnAt = GetTime() end
end
local function failed()
  if S.pend then release("The post failed: see Blizzard's message") else S.errAt = GetTime() end
end
ev.AUCTION_HOUSE_POST_ERROR = failed
ev.UI_ERROR_MESSAGE = failed -- any message: a late CREATED still books the right item (11.4)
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
function ev.AUCTION_HOUSE_THROTTLED_SYSTEM_READY() paint() end
ev.BAG_UPDATE_DELAYED = live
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
ui.onTick[#ui.onTick + 1] = function() if page and page:IsVisible() then paint() end end -- gold, the AH throttle

-- Ledger's "Sell >" and an Ideas card's "Open in Sell": the bags view with that item's first row selected and in view;
-- nothing sent (pick is accepted: both callers select).
function QF.showSell(name)
  if not page then return end
  S.view = "bags"
  if page:IsVisible() then refresh() else ui.showTab("sell") end -- its OnShow refreshes
  for _, row in ipairs(rows) do
    if row.name == name then
      S.sel = row.guid
      reveal(row.guid)
      return paint()
    end
  end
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

-- A quiet button in 12 px.
local function small(parent, w, h, label, onClick)
  local b = ui.btn(parent, "quiet", w, h, label, onClick)
  b:SetNormalFontObject(FONTS[12][2])
  b:SetHighlightFontObject(FONTS[12][2])
  b:SetDisabledFontObject(FONTS[12][3])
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
end

-- A row's selection look (Snipe's).
local function selLook(r)
  r.sel = ui.fill(r, "5a8cff", 0.22, "BACKGROUND")
  r.selEdge = ui.edge(r, "96beff", 1, 0.55)
end

local function makeBag(r)
  r.icon:SetPoint("LEFT", r, "TOPLEFT", 5, -19)
  r.name:ClearAllPoints()
  r.name:SetPoint("TOPLEFT", 42, -4)
  r.name:SetWidth(294)
  selLook(r)
  r.meta = ui.line(r, FONTS[12][2], 294)
  r.meta:SetPoint("TOPLEFT", 42, -21)
  -- List at: a box that selects the row (the price boxes are in the detail)
  r.box = CreateFrame("Button", nil, r)
  r.box:SetSize(100, 28)
  r.box:SetPoint("TOPLEFT", 338, -5)
  ui.fill(r.box, "000000")
  r.boxEdge = ui.edge(r.box, C.frame)
  r.boxText = ui.line(r.box, FONTS[14][2], 92, "RIGHT")
  r.boxText:SetPoint("RIGHT", -4, 0)
  r.box:RegisterForClicks("LeftButtonUp")
  r.box:SetScript("OnClick", function() pick(r.item) end)
  r.at = words(r, 12, "sec")
  r.at:SetPoint("RIGHT", r, "TOPLEFT", 434, -19)
  -- Among similar
  r.rankTip = CreateFrame("Button", nil, r) -- the rank's tooltip; a click selects the row
  r.rankTip:SetPoint("TOPLEFT", 440, 0)
  r.rankTip:SetSize(104, 38)
  r.rankTip:RegisterForClicks("LeftButtonUp")
  r.rankTip:SetScript("OnClick", function() pick(r.item) end)
  ui.tip(r.rankTip, function(self) return self.tipText end)
  r.rank = words(r.rankTip, 14, "body")
  r.rank:SetPoint("TOPRIGHT", r, "TOPLEFT", 538, -4)
  r.from = words(r.rankTip, 12, "sec")
  r.from:SetPoint("TOPRIGHT", r, "TOPLEFT", 538, -21)
  -- You make
  r.make = words(r, 14, "white")
  r.make:SetPoint("RIGHT", r, "TOPLEFT", 626, -19)
  -- Post (rule 1): one shared OnClick and PostClick, set once per row frame
  local pb = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
  pb:RegisterForClicks("LeftButtonUp")
  pb:SetMotionScriptsWhileDisabled(true)
  pb:SetScript("OnClick", postOnClick)
  pb:SetScript("PostClick", postPostClick)
  ui.setKind(pb, "secondary")
  pb:SetSize(72, 28)
  pb:SetPoint("TOPLEFT", 640, -5)
  pb:SetText("Post")
  r.pb = pb
  r.posting = words(r, 12, "body", "Posting...")
  r.posting:SetPoint("CENTER", r, "TOPLEFT", 676, -19)
  r.check = r:CreateTexture(nil, "ARTWORK")
  r.check:SetAtlas(ui.CHECK)
  r.check:SetSize(10, 10)
  r.check:SetPoint("LEFT", r, "TOPLEFT", 638, -19)
  r.postedText = words(r, 12, "plus")
  r.postedText:SetPoint("LEFT", r.check, "RIGHT", 4, 0)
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

function ui.buildSell(pg)
  page = pg
  -- the top row (7.2), both views
  T.view = ui.seg(pg, { "In your bags", "Your auctions" }, 30, function(i)
    S.view = i == 1 and "bags" or "auctions"
    paint()
  end, 140)
  T.view:SetPoint("TOPLEFT", 12, -73)
  T.view.tips[1] = "Every sellable item in your bags, priced. Sends nothing."
  T.view.tips[2] = "Your auctions, their status and Cancel. Sends nothing."
  T.details = ui.btn(pg, "quiet", 110, 26, "Hide details", function()
    QF.db.opt.sellDetails = not QF.db.opt.sellDetails
    paint()
  end)
  T.details:SetPoint("LEFT", T.view, "RIGHT", 8, 0)
  ui.tip(T.details, function()
    return QF.db.opt.sellDetails and "Fold the detail away to see about 11 rows. Sends nothing."
      or "Show the ruler, the reasoning and the similar listings. Sends nothing."
  end)
  T.dur = ui.seg(pg, DURS, 30, function(i)
    QF.db.opt.sellDur = i
    paint()
  end, 52)
  T.dur:SetPoint("TOPRIGHT", -12, -73)
  for i = 1, 3 do T.dur.tips[i] = "QuickFlips' own default for new posts. Blizzard's duration setting is never changed. Sends nothing." end
  words(pg, 12, "body", "New posts last"):SetPoint("RIGHT", T.dur, "LEFT", -8, 0)

  -- In your bags (7.3)
  bagsView = CreateFrame("Frame", nil, pg)
  bagsView:SetAllPoints()
  local bv = bagsView
  words(bv, 14, "gold", "Suggest"):SetPoint("LEFT", bv, "TOPLEFT", 12, -122)
  T.mode = ui.seg(bv, { "Suggested", "Quick", "Fair", "Your usual" }, 30, function(i)
    S.mode, S.rowMode, S.custom = MODES[i], {}, {}
    paint()
  end)
  T.mode:SetPoint("TOPLEFT", 74, -107)
  fitSeg(T.mode, 20)
  T.mode.tips = { "Your usual price, kept under 3 in 4 similar listings and never below fair value.",
    "1s under the cheapest similar listing at 80% of fair value or more: sells fastest, makes least.", "Fair value.", "" }
  T.caption = words(bv, 12, "sec")
  T.caption:SetPoint("LEFT", T.mode, "RIGHT", 8, 0)
  T.sort = ui.btn(bv, "link", nil, 16, "Sort: Bag order", function()
    if S.sort == "profit" then
      S.sort, S.order = "bag", nil
      refresh()
    else
      S.sort = "profit"
      profitOrder()
      rows = ordered(rows)
      paint()
    end
  end)
  T.sort:SetNormalFontObject(FONTS[12][2])
  T.sort:SetPoint("RIGHT", bv, "TOPLEFT", 748, -122)
  ui.tip(T.sort, function() return "Bag order, or most profit first (fixed when chosen, so rows never move under the mouse). Sends nothing." end)

  local HT = { "Every sellable item in your bags, in bag order. Bound items are hidden.",
    "The price this row posts at. Click a row to change it.",
    "Where your price ranks among every similar listing at your last scan (any suffix, required level within 3, yours left out), "
      .. "cheapest first: the same listings Blizzard's browse shows.",
    "What you keep if it sells: the price less the 5% cut and what you paid (with deposits already lost). The deposit comes back." }
  bagList = ui.makeTable(bv, { cols = { { "Item", nil, HT[1] }, { "List at", 104, HT[2] }, { "Among similar", 104, HT[3] },
      { "You make", 88, HT[4] }, { "", 88 } }, gap = 0, pad = 10, rows = 11, h = 38, icon = 30, head = 26, headFont = FONTS[12][1],
    nameFont = FONTS[14][2], hl = "hover", make = makeBag, fill = fillBag, items = function() return rows end,
    click = function(row) pick(row) end, empty = "No items to sell in your bags. Bound items are hidden.",
    tip = function(row, r)
      GameTooltip:SetHyperlink(row.link)
      if r.metaFull then GameTooltip:AddLine(r.metaFull, 1, 1, 1, true) end
      local mm = row.m
      if mm and mm.r.cheap > 0 then
        GameTooltip:AddLine(mm.r.cheap .. " similar listing" .. (mm.r.cheap == 1 and "" or "s") .. " under " .. m(mm.r.cheapUnder)
          .. " (under half of fair value, likely sniped soon) are left out of the suggestion. They still count in Among similar and show on the ruler.",
          1, 1, 1, true)
      end
      return true
    end })
  bagList:SetPoint("TOPLEFT", 12, -140)
  bagList:SetWidth(736)
  bagList.heads[1]:ClearAllPoints()
  bagList.heads[1]:SetPoint("LEFT", bagList, "TOPLEFT", 43, -14)
  for k, right in pairs({ [2] = 440, [3] = 544, [4] = 632 }) do
    bagList.heads[k]:ClearAllPoints()
    bagList.heads[k]:SetPoint("RIGHT", bagList, "TOPLEFT", 3 + right - 6, -14)
  end
  ui.styled(bagList.empty, { FONTS[12][2], "sec" })
  track(bagList, function() return #rows end)

  -- the detail (9): an inset 736 x 244, the left column 10-410, the right 430-726
  local d = ui.inset(bv)
  D.frame = d
  d:SetPoint("TOPLEFT", 12, -362)
  d:SetSize(736, 244)
  local div = d:CreateTexture(nil, "ARTWORK")
  div:SetColorTexture(ui.rgb(C.line))
  div:SetPoint("TOPLEFT", 420, -8)
  div:SetSize(1, 228)
  D.priced = {}
  local function priced(f) D.priced[#D.priced + 1] = f; return f end
  D.name = ui.line(d, FONTS[14][2], 400)
  D.name:SetPoint("TOPLEFT", 10, -5)
  D.checkItem = priced(small(d, 120, 24, "Check this item now", checkItem))
  D.checkItem:SetWidth(D.checkItem:GetFontString():GetStringWidth() + 16)
  D.checkItem:SetPoint("TOPRIGHT", d, "TOPLEFT", 414, -2)
  ui.tip(D.checkItem, function(self) return self.tipText end)
  D.meta = ui.line(d, FONTS[12][2], 400)
  D.meta:SetTextColor(ui.rgb(C.sec))
  D.meta:SetPoint("TOPLEFT", 10, -30)
  D.nothing = words(d, 12, "sec", "Nothing to sell right now.")
  D.nothing:SetPoint("TOPLEFT", 10, -10)
  D.stackL = words(d, 12, "body",
    "QuickFlips posts one item per click. Stacks need Blizzard's own quantity box, so they stay in Blizzard's Sell tab.")
  D.stackL:SetPoint("TOPLEFT", 10, -50)
  D.stackL:SetWidth(400)
  D.stackL:SetJustifyH("LEFT")
  D.stackL:SetWordWrap(true)
  D.stackR = words(d, 12, "sec", "Nothing to compare: stacks are priced in Blizzard's Sell tab.")
  D.stackR:SetPoint("TOPLEFT", 430, -10)
  D.stackR:SetWidth(296)
  D.stackR:SetJustifyH("LEFT")
  D.stackR:SetWordWrap(true)
  D.postedR = words(d, 12, "sec", "Posted: Your auctions lists it after a Refresh.")
  D.postedR:SetPoint("TOPLEFT", 430, -10)
  -- List at: g, s and c boxes with their coins, then "for" and the row's duration (9.2)
  local lbl = priced(words(d, 12, "gold", "List at"))
  lbl:SetPoint("LEFT", d, "TOPLEFT", 10, -60)
  D.copper = C_AuctionHouse.SupportsCopperValues()
  D.boxes = {}
  local x = 10 + math.ceil(lbl:GetStringWidth()) + 10
  for i, c in ipairs({ { 44, 7 }, { 30, 2 }, { 30, 2 } }) do
    local b = priced(CreateFrame("EditBox", nil, d, "InputBoxTemplate"))
    b:SetAutoFocus(false)
    b:SetNumeric(true)
    b:SetMaxLetters(c[2])
    b:SetSize(c[1], 28)
    b:SetFontObject(FONTS[14][2])
    b:SetJustifyH("RIGHT")
    b:SetPoint("LEFT", d, "TOPLEFT", x, -60)
    b.edge = ui.edge(b, C.gold)
    b.edge:show(false)
    b:SetScript("OnTextChanged", function(_, user)
      local row = selRow()
      if not (user and row and row.kind == "item") then return end
      S.custom[row.guid] = boxValue()
      paint() -- this row's List at, rank, You make and Post at once
    end)
    b:SetScript("OnTabPressed", function() -- Tab / Shift-Tab between the shown boxes
      local n = D.copper and 3 or 2
      D.boxes[(i + (IsShiftKeyDown() and n - 2 or 0)) % n + 1]:SetFocus()
    end)
    b:SetScript("OnEnterPressed", function() -- the next item row, in view, its gold box focused; never a post
      local at = indexOf(S.sel)
      for k = (at or 0) + 1, #rows do
        if rows[k].kind == "item" then
          S.sel = rows[k].guid
          reveal(S.sel)
          break
        end
      end
      for _, x2 in ipairs(D.boxes) do x2:ClearFocus() end
      paint()
      D.boxes[1]:SetFocus()
    end)
    b:SetScript("OnEscapePressed", b.ClearFocus)
    local coin = priced(d:CreateTexture(nil, "ARTWORK"))
    coin:SetAtlas(COINS[i])
    coin:SetSize(10, 10)
    coin:SetPoint("LEFT", b, "RIGHT", 2, 0)
    if i == 3 and not D.copper then b:Hide(); coin:Hide(); D.priced[#D.priced - 1], D.priced[#D.priced] = nil, nil end
    D.boxes[i] = b
    if i < 3 or D.copper then x = x + c[1] + 18 end
  end
  local forText = priced(words(d, 12, "body", "for"))
  forText:SetPoint("LEFT", d, "TOPLEFT", x, -60)
  D.dur = priced(ui.seg(d, DURS, 24, function(i)
    local row = selRow()
    if row then S.dur[row.guid] = i end
    paint()
  end, 40))
  D.dur:SetPoint("LEFT", forText, "RIGHT", 6, 0)
  for i = 1, 3 do D.dur.tips[i] = "This item's own duration (others follow New posts last). Sends nothing." end

  -- the Sell ruler (9.3), 400 x 68 at +80
  local ru = priced(CreateFrame("Frame", nil, d))
  RU.frame = ru
  ru:SetPoint("TOPLEFT", 10, -80)
  ru:SetSize(W, 68)
  local function bar(layer, sub, hex, w, h)
    local t = ru:CreateTexture(nil, layer, nil, sub)
    t:SetColorTexture(ui.rgb(hex))
    t:SetSize(w, h)
    return t
  end
  bar("ARTWORK", 0, C.line2, W, 6):SetPoint("TOPLEFT", 0, -26)
  bar("ARTWORK", 1, "24211d", W - 2, 4):SetPoint("TOPLEFT", 1, -27)
  RU.band = bar("ARTWORK", 2, C.dim, 3, 6)
  RU.bandTip = CreateFrame("Frame", nil, ru)
  RU.bandTip:SetAllPoints(RU.band)
  ui.tip(RU.bandTip, function(self) return self.tipText end)
  RU.ticks = {}
  for i = 1, 80 do RU.ticks[i] = bar("OVERLAY", 0, C.body, 2, 14) end -- Limit: past 80 distinct x the rest are not drawn
  RU.fairTick = bar("OVERLAY", 1, C.gold, 2, 22)
  RU.marker = ru:CreateTexture(nil, "OVERLAY", nil, 2)
  RU.marker:SetAtlas(ui.ARROW)
  RU.marker:SetDesaturated(true) -- white, whatever the art's own colour
  RU.marker:SetTexCoord(unpack(ui.ARROW_DOWN))
  RU.marker:SetSize(10, 8)
  RU.labels, RU.pts = {}, {}
  local PT_TIPS = { quick = "1s under the cheapest similar listing at 80% of fair value or more.",
    fair = "Fair value.", suggested = "Your usual price, kept under 3 in 4 similar listings and never below fair value.",
    usual = "Your last sale of this item and suffix, else your markup x fair value." }
  for _, name in ipairs(MODES) do
    RU.labels[name] = words(ru, 12, name == "fair" and "gold" or "body", LABEL[name])
    local b = CreateFrame("Button", nil, ru)
    b:SetSize(12, 12)
    ui.edge(b, C.gold, 2)
    b.dot = b:CreateTexture(nil, "ARTWORK")
    b.dot:SetPoint("TOPLEFT", 2, -2)
    b.dot:SetPoint("BOTTOMRIGHT", -2, 2)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", function()
      local row = selRow()
      if not row then return end
      S.rowMode[row.guid], S.custom[row.guid] = name, nil
      paint()
    end)
    ui.tip(b, function(self) return LABEL[name] .. " " .. m(self.p or 0, "price") .. ": " .. PT_TIPS[name] .. " Sends nothing." end)
    RU.pts[name] = b
  end
  RU.all = words(ru, 12, "sec")
  RU.mark = words(ru, 12, "white")
  RU.lo = words(ru, 12, "sec")
  RU.lo:SetPoint("TOPLEFT", 0, -53)
  RU.hi = words(ru, 12, "sec")
  RU.hi:SetPoint("TOPRIGHT", 0, -53)
  RU.bandLabel = words(ru, 12, "sec")

  -- the reasoning (+150), history (+199) and deposit (+217)
  D.why = words(d, 12, "body")
  D.why:SetPoint("TOPLEFT", 10, -150)
  D.why:SetSize(400, 47)
  D.why:SetJustifyH("LEFT")
  D.why:SetJustifyV("TOP")
  D.why:SetWordWrap(true)
  D.why:SetMaxLines(3)
  D.hist = priced(ui.line(d, FONTS[12][2], 400))
  D.hist:SetTextColor(ui.rgb(C.sec))
  D.hist:SetPoint("TOPLEFT", 10, -199)
  priced(tipped(D.hist))
  D.dep = priced(ui.line(d, FONTS[12][2], 400))
  D.dep:SetTextColor(ui.rgb(C.sec))
  D.dep:SetPoint("TOPLEFT", 10, -217)
  priced(tipped(D.dep))

  -- Similar listed now (9.6)
  priced(words(d, 14, "gold", "Similar listed now")):SetPoint("TOPLEFT", 430, -8)
  D.checkNow = priced(ui.btn(d, "secondary", 100, 24, "Check now", checkNow))
  D.checkNow:SetWidth(D.checkNow:GetFontString():GetStringWidth() + 20)
  D.checkNow:SetPoint("TOPRIGHT", d, "TOPLEFT", 726, -3)
  ui.tip(D.checkNow, function(self) return self.tipText end)
  D.scope = priced(ui.line(d, FONTS[12][2], 296))
  D.scope:SetTextColor(ui.rgb(C.sec))
  D.scope:SetPoint("TOPLEFT", 430, -34)
  priced(tipped(D.scope))
  local function step(by)
    local row = selRow()
    if not (row and row.m) then return end
    S.x[row.guid] = math.max(0, math.min(10, row.m.x + by))
    refresh() -- this row's L, price, rank and ruler again; nothing sent
  end
  D.minus = priced(ui.btn(d, "quiet", 24, 24, "-", function() step(-1) end))
  D.minus:SetPoint("TOPLEFT", 430, -52)
  ui.tip(D.minus, function() return "Narrower level range. Sends nothing." end)
  D.within = priced(ui.line(d, FONTS[14][2], 62, "CENTER"))
  D.within:SetPoint("LEFT", D.minus, "RIGHT", 0, 0)
  D.plus = priced(ui.btn(d, "quiet", 24, 24, "+", function() step(1) end))
  D.plus:SetPoint("LEFT", D.minus, "RIGHT", 62, 0)
  ui.tip(D.plus, function() return "Wider level range. Sends nothing." end)
  D.sameBox = priced(CreateFrame("CheckButton", nil, d, "UICheckButtonTemplate"))
  D.sameBox:SetSize(16, 16)
  D.sameBox:SetPoint("LEFT", D.plus, "RIGHT", 12, 0)
  words(D.sameBox, 12, "body", "Same suffix only"):SetPoint("LEFT", D.sameBox, "RIGHT", 4, 0)
  D.sameBox:SetScript("OnClick", function(self)
    local row = selRow()
    if row then S.same[row.guid] = self:GetChecked() and true or nil end
    paint()
  end)
  ui.tip(D.sameBox, function() return "Lists only the same suffix; the price and rank still use every similar listing. Sends nothing." end)
  D.gearOnly = { D.minus, D.within, D.plus, D.sameBox }
  D.list = priced(ui.makeTable(d, { cols = { {} }, rows = 5, h = 25, hl = "hover", items = function() return simItems end,
    make = function(r)
      r.name:ClearAllPoints()
      r.name:SetPoint("LEFT", r, "TOPLEFT", 6, -12)
      ui.styled(r.name, FONTS[12][2])
      r.price = words(r, 14, "white")
      r.price:SetPoint("RIGHT", r, "TOPRIGHT", -8, -12)
      r.note = words(r, 12, "sec")
      r.note:SetPoint("RIGHT", r.price, "LEFT", -6, 0)
      r.mine = ui.fill(r, C.gold, 0.08)
      r.bar = r:CreateTexture(nil, "ARTWORK")
      r.bar:SetColorTexture(ui.rgb(C.gold))
      r.bar:SetPoint("TOPLEFT")
      r.bar:SetPoint("BOTTOMLEFT")
      r.bar:SetWidth(2)
    end,
    fill = function(r, it)
      local row = D.list.row
      local fair = row.m.r.fair
      r.mine:SetShown(it.yours ~= nil)
      r.bar:SetShown(it.yours ~= nil)
      if it.yours then
        r.name:SetText(colored("gold", "> Yours at this price"))
        r.note:SetText("")
        r.price:SetText(colored("gold", m(it.yours, "price")))
      else
        local e = it.e
        local cheap = fair and e.p * 2 < fair
        local c = row.quality and ITEM_QUALITY_COLORS[row.quality]
        r.note:SetText(cheap and "not counted" or e.same and colored("gold", "same suffix") or "")
        r.price:SetText(cheap and colored("sec", m(e.p, "price")) or m(e.p, "price"))
        r.name:SetText((c and c.hex or "|cffffffff") .. baseName(e.id) .. (e.sfx and (" " .. e.sfx) or "") .. "|r")
        local room = 290 - 6 - 8 - r.price:GetStringWidth() - 6 - (r.note:GetText() ~= "" and r.note:GetStringWidth() + 6 or 0)
        if e.sfx and r.name:GetStringWidth() > room then -- "Glorious Shoulder Pads · Knight": the suffix's own word
          r.name:SetText((c and c.hex or "|cffffffff") .. baseName(e.id) .. " · " .. e.sfx:gsub("^of the ", ""):gsub("^of ", "") .. "|r")
        end
      end
      r.name:SetWidth(math.max(20, 290 - 6 - 8 - r.price:GetStringWidth() - 6 - (r.note:GetText() ~= "" and r.note:GetStringWidth() + 6 or 0)))
    end,
    tip = function(it)
      if it.yours then GameTooltip:SetText("Your price: " .. m(it.yours, "price") .. ". Above it the dearer listings, below it the cheaper ones.", 1, 1, 1, 1, true); return true end
      local e, fair = it.e, D.list.row.m.r.fair
      local req = QF.factsFor(e.id).req
      GameTooltip:SetText(baseName(e.id) .. (e.sfx and (" " .. e.sfx) or "") .. (req and (" · Req. " .. req) or "") .. " · " .. m(e.p, "price")
        .. (fair and e.p * 2 < fair and " · under half of fair, likely sniped soon: not counted in the suggestion" or e.same and " · same suffix" or ""),
        1, 1, 1, 1, true)
      return true
    end, empty = "" }))
  D.list:SetPoint("TOPLEFT", 430, -78)
  D.list:SetWidth(296)
  ui.styled(D.list.empty, { FONTS[12][2], "sec" })
  D.list.empty:SetWidth(280)
  D.list.empty:SetWordWrap(true)
  D.cap = priced(words(d, 12, "sec"))
  D.cap:SetPoint("TOPLEFT", 430, -211)
  D.cap:SetWidth(296)
  D.cap:SetJustifyH("LEFT")
  D.cap:SetWordWrap(true)
  D.cap:SetMaxLines(2)
  D.cap.tipText = "The rank and the ticks use these; the listed-price history stays from your last scan."
  priced(tipped(D.cap))

  -- Your auctions (12)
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
  A.refresh:SetPoint("TOPLEFT", 12, -109)
  ui.tip(A.refresh, function() return "Asks the Auction House for your auctions. Sends 1 request." end)
  A.checkBtn = ui.btn(av, "secondary", 132, 30, "Check next", function()
    local a = A.next
    if not a then return end
    if not QF.ahOpen then S.status, S.statusWarn = AH_ONLY, true
    elseif not ready() then S.status, S.statusWarn = BUSY, true
    else
      C_AuctionHouse.SendSearchQuery(a.itemKey, SORT, true)
      S.waiting, S.status, S.statusWarn = Core.itemKeyString(a.itemKey), "Checking " .. nameOf(a) .. "...", false
    end
    paint()
  end)
  A.checkBtn:SetPoint("LEFT", A.refresh, "RIGHT", 8, 0)
  ui.tip(A.checkBtn, function(self) return self.tipText end)
  A.checked = words(av, 12, "sec")
  A.checked:SetPoint("LEFT", A.checkBtn, "RIGHT", 8, 0)
  A.status = ui.line(av, FONTS[12][2], 360, "RIGHT")
  A.status:SetPoint("RIGHT", av, "TOPLEFT", 748, -123)
  local AT = { "Your auctions as the Auction House lists them, cheapest first. Rows never re-sort.",
    "Your buyout and the time it has left.",
    "The cheapest other listing of this item (same item level and suffix) seen in an item search in the last 15 min, yours left out.",
    "Lowest, Undercut, Sold or Not checked.", "What Blizzard charges to cancel each one." }
  A.list = ui.makeTable(av, { cols = { { "Item", nil, AT[1] }, { "Your price", 92, AT[2] }, { "Lowest now", 92, AT[3] },
      { "Status", 98, AT[4] }, { "Cancel (cost)", 106, AT[5] } }, gap = 0, pad = 10, rows = 10, h = 38, icon = 30, head = 26,
    headFont = FONTS[12][1], nameFont = FONTS[14][2], cellFont = FONTS[14][2], hl = "hover", fill = fillAuc,
    items = function() return S.owned or NONE end, click = function(a) S.aSel = a.auctionID; paint() end, empty = "",
    tip = function(a) if a.itemLink then GameTooltip:SetHyperlink(a.itemLink) else GameTooltip:SetText(nameOf(a)) end return true end,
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
  A.list:SetPoint("TOPLEFT", 12, -140)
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
  A.list.track.room = 10 * 38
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

  -- the notice bar (7.4), over the Suggest row and the auctions controls row, above them
  local nb = CreateFrame("Frame", nil, pg)
  N.frame = nb
  nb:SetFrameStrata("HIGH")
  nb:SetPoint("TOPLEFT", 12, -106)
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
    S.warn = nil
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
  pg:SetScript("OnHide", function() S.posted, S.released = {}, {} end) -- the placeholders go with the page
  -- the page's parts by name (the layout preview's paths and the tests read them)
  pg.bags, pg.bagList, pg.detail, pg.ruler, pg.auctions, pg.aucList, pg.notice, pg.confirm = bagsView, bagList, d, ru, aucView, A.list, nb, confirm
  pg.top, pg.D, pg.A, pg.RU = T, D, A, RU
end
