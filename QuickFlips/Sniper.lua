local _, ns = ...
local QF = ns.QF or {}
ns.QF = QF
local Core = ns.Core

BINDING_HEADER_QUICKFLIPS = "QuickFlips"
BINDING_NAME_QUICKFLIPS_NEXT = "Next saved search"

-- Snipe lists every browse row of the search it sent, each with a fair value or the reason it has none, and
-- counts the rows it leaves out by reason. st.rows: listed, in Core.rowOrder; st.left: left out, by price.
local LEFT = { "suffix", "nosuffix", "own", "ilvl", "commodity", "nobuy" }
local function counts()
  local n = { found = 0, match = 0, priced = 0, deals = 0, left = {} }
  for _, r in ipairs(LEFT) do n.left[r] = 0 end
  return n
end
-- lastDeals: search name -> its deals at its last run this session (the chips' pills); filter: "match" (every
-- listed row) or "deals" (the starred rows), the funnel's two filters
QF.snipe = { i = 0, prev = {}, page = 0, all = {}, byKey = {}, byID = {}, rows = {}, left = {}, n = counts(), lastDeals = {},
  filter = "match" }
QF.onDeals, QF.onTarget = {}, {}

local function fire(list)
  for _, fn in ipairs(list) do fn() end
end

-- Judging a 500-row page takes tens of ms once history builds up, so it runs in 5 ms slices.
local BUDGET_MS = 5
local judging = CreateFrame("Frame")
-- { q = entries to judge, i = next, c = the batch's QF.ctx(), rebuild = { rows, left } while every row is judged
-- again (the lists on screen stay until the batch ends) }, nil when idle
local job
local pend = {} -- entries from browse pages since the last finished batch: their NEW deals are told

local function cancelJob()
  if job then for _, d in ipairs(job.q) do d.queued = nil end end
  job, pend = nil, {}
  judging:SetScript("OnUpdate", nil)
end

local F = Enum.AuctionHouseFilter
local QUALITY = { [0] = F.PoorQuality, [1] = F.CommonQuality, [2] = F.UncommonQuality, [3] = F.RareQuality, [4] = F.EpicQuality }
local ARMOR = Enum.ItemClass.Armor

-- The browse query for s. The plain Armor class (4) stands for its armor types x slots, valid pairs only
-- (Core.armorFilters); without the plain Armor class the { class = 4, sub = t } and { class = 4, inv = i } entries
-- are ignored.
function QF.searchQuery(s)
  local filters, types, slots, classes = {}, {}, {}, {}
  for _, q in ipairs(s.qualities) do filters[#filters + 1] = QUALITY[q] end
  if s.uncollected then filters[#filters + 1] = F.UncollectedOnly end
  for _, c in ipairs(s.classes) do
    if type(c) == "table" and c.class == ARMOR then
      if c.sub then types[#types + 1] = c.sub end
      if c.inv then slots[#slots + 1] = c.inv end
    end
  end
  for _, c in ipairs(s.classes) do
    if c == ARMOR then
      for _, f in ipairs(Core.armorFilters(types, slots)) do
        classes[#classes + 1] = { classID = ARMOR, subClassID = f.sub, inventoryType = f.inv }
      end
    elseif type(c) ~= "table" then
      classes[#classes + 1] = { classID = c }
    elseif c.class ~= ARMOR then
      classes[#classes + 1] = { classID = c.class, subClassID = c.sub, inventoryType = c.inv }
    end
  end
  return {
    searchString = s.text,
    sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } },
    minLevel = s.minLevel,
    maxLevel = s.maxLevel,
    filters = filters,
    itemClassFilters = classes,
  }
end

-- The saved searches that would return listing it = { class, sub, inv, q, req, ilvl, sfx, name }, in saved order:
-- Core.searchFinds against each search as send records it (docs/V2_PHASE4_SPEC.md 17.3). Builds tables, sends nothing.
function QF.searchesFor(it)
  local out = {}
  for _, s in ipairs(QF.db.searches) do
    local quals = {}
    for _, x in ipairs(s.qualities) do quals[x] = true end
    local q = { classes = QF.searchQuery(s).itemClassFilters, qualities = quals, minLevel = s.minLevel, maxLevel = s.maxLevel }
    if Core.searchFinds(s, q, it) then out[#out + 1] = s end
  end
  return out
end

local function rotating()
  local list = {}
  for _, s in ipairs(QF.db.searches) do
    if s.rotate then list[#list + 1] = s end
  end
  return list
end
QF.rotating = rotating

local function unlist(list, d)
  for i = #list, 1, -1 do
    if list[i] == d then return table.remove(list, i) end
  end
end

local function byPrice(a, b)
  if a.row.min ~= b.row.min then return a.row.min < b.row.min end
  return a.row.key < b.row.key
end

local function recount()
  local st = QF.snipe
  local n = st.n
  n.found, n.match, n.priced, n.deals = #st.all, #st.rows, 0, 0
  for _, r in ipairs(LEFT) do n.left[r] = 0 end
  for _, d in ipairs(st.rows) do
    if d.v.V or d.v.r then n.priced = n.priced + 1 end -- a base to judge against (docs/V31_SPEC.md 7.4)
    if d.v.star == "full" then n.deals = n.deals + 1 end
  end
  for _, d in ipairs(st.left) do n.left[d.left] = n.left[d.left] + 1 end
end

local function hasSuffix(name, list)
  for _, sfx in ipairs(list) do
    if name:find(sfx, 1, true) then return true end
  end
end

local function isOneOf(x, list)
  for _, v in ipairs(list) do if v == x then return true end end
end

-- One row entry against its search: left-out checks, the suffix (by name, else by itemSuffix id), the fair value
-- and verdict, the display fields; then into st.rows or st.left. Reads only.
local function judge(d, c)
  local st, s, row = QF.snipe, d.search, d.row
  local k, id = row.itemKey, d.id
  d.left, d.loading, d.sfx = nil, nil, nil
  if row.own then
    d.left = "own"
  elseif row.min <= 0 then
    d.left = "nobuy"
  else
    local lvl = k.itemLevel or 0
    if (s.ilvlMin > 0 and lvl < s.ilvlMin) or (s.ilvlMax > 0 and lvl > s.ilvlMax) then d.left = "ilvl" end
  end
  local info = C_AuctionHouse.GetItemKeyInfo(k)
  -- commodities answer item searches with COMMODITY_SEARCH_RESULTS_UPDATED and need a commodity purchase
  if not d.left and info and info.isCommodity then d.left = "commodity" end
  local name, sx = info and info.itemName, k.itemSuffix or 0
  if name and sx > 0 then QF.learnSuffix(name, nil, true, nil, sx) end -- a suffix variant: its suffix and id
  d.sfx = sx > 0 and QF.db.sfxId[sx] or nil
  if #s.suffixes > 0 and not d.left then
    if name then
      if not hasSuffix(name, s.suffixes) then
        d.left = sx > 0 and "suffix" or "nosuffix"
        d.sfx = d.sfx or (sx > 0 and Core.suffixOf(name, nil, true)) or nil
      end
    elseif d.sfx then
      if not isOneOf(d.sfx, s.suffixes) then d.left = "suffix" end
    elseif sx == 0 then
      d.left = "nosuffix"
    else
      d.loading = true -- listed, never starred, until its name or its id's suffix is known
    end
  end
  local fx = QF.factsFor(id, k, info and info.quality)
  fx.sfx = d.sfx or "?" -- the suffix factor of this row's suffix; "?": not known (grouped, or loading), the base value
  d.f, d.v, d.st = nil, nil, nil
  if row.min > 0 then
    d.f = QF.fair(d.key, id, c, row.min, fx)
    d.v = QF.verdict(row.min, d.f, QF.ruleOf(s), c, fx.vendor)
    d.st = d.f.st
    if d.loading then -- by its base, so a rank-3 row always sorts by %
      local base = d.v.V or d.v.r
      d.v.star, d.v.why, d.v.rank = nil, "loading", base and 3 or 4
      d.v.sort = base and d.v.pct or row.min
    elseif d.left then
      d.v.star = nil
    end
  end
  d.cold = info == nil or fx.cold
  d.name = name or ((C_Item.GetItemInfo(id) or ("Item " .. id)) .. (d.sfx and (" " .. d.sfx) or ""))
  d.quality = info and info.quality or fx.q
  local slot = fx.inv and fx.inv > 0 and C_Item.GetItemInventorySlotInfo(fx.inv)
  d.slot = slot ~= "" and slot or nil
  d.req, d.ilvl, d.vendor = fx.req, fx.ilvl, fx.vendor
  local into = job and job.rebuild or st
  if d.left then Core.insertSorted(into.left, d, byPrice) else Core.insertSorted(into.rows, d, Core.rowOrder) end
end

-- The new deals already printed this session: ItemKey string and price.
local told = {}

-- "New deal: [name] 2g 69s 69c (39% of resale, about +3g 69s). Press <key> at the auction house.", once per deal
-- per session; a vendor flip without a resale reads "(vendor flip, about +16s)".
local function tell(d)
  local id = d.row.key .. "@" .. d.row.min
  if told[id] then return end
  told[id] = true
  local q, ui, key = ITEM_QUALITY_COLORS[d.quality], QF.ui, GetBindingKey("QUICKFLIPS_NEXT")
  print("|cffffd100QuickFlips|r New deal: " .. (q and q.hex or "|cffffffff") .. "[" .. d.name .. "]|r " .. QF.money(d.row.min, "exact")
    .. " (" .. (d.v.pct and (d.v.pct .. "% of resale, ") or "vendor flip, ") .. "about " .. ui.signed(d.v.sort) .. "). Press "
    .. (key or "Next") .. " at the auction house.")
end

-- The queue is empty: counts, status, then this batch's NEW deals (chat, sound), then the refresh.
local function finish()
  local st, s = QF.snipe, QF.snipe.current
  recount()
  if s then st.lastDeals[s.name] = st.n.deals end
  if st.status == "query" or st.status == "more" or st.status == "again" or st.status == "wait" then st.status = "done" end
  local run = st.run
  if s and run and #pend > 0 then
    local looked, news = run.base ~= nil, 0 -- a search's first look this session flags every row NEW: no chat lines then
    st.prev[s.name] = run.map -- only now, so a cancelled batch is flagged NEW again next time
    for _, d in ipairs(pend) do
      if d.isNew and not d.dead and d.v and d.v.star == "full" then
        news = news + 1
        if looked and QF.db.opt.dealChat ~= 0 then tell(d) end
      end
    end
    if news > 0 and s.sound and QF.db.opt.sound then
      PlaySound(SOUNDKIT.RAID_WARNING)
      print("|cffffd100QuickFlips|r " .. news .. " new deal" .. (news == 1 and "" or "s") .. " in " .. s.name)
    end
  end
  pend = {}
  fire(QF.onDeals)
end

local function step()
  local j, t0 = job, debugprofilestop()
  if not j.c then
    j.c = QF.ctx(QF.snipe.current and QF.snipe.current.sim) -- once per batch, not per row; the search's similar window
    QF.snipe.noScan = j.c.noScan
  end
  while j.i <= #j.q do
    local d = j.q[j.i]
    j.i = j.i + 1
    d.queued = nil
    if not d.dead then judge(d, j.c) end
    if debugprofilestop() - t0 >= BUDGET_MS then return end
  end
  if j.rebuild then QF.snipe.rows, QF.snipe.left = j.rebuild.rows, j.rebuild.left end
  job = nil
  judging:SetScript("OnUpdate", nil)
  finish()
end

local function start()
  if not job then
    job = { q = {}, i = 1 }
    judging:SetScript("OnUpdate", step) -- the event itself judges nothing
  end
  return job
end

local function enqueue(d)
  if d.queued or d.dead then return end
  d.queued = true
  table.insert(start().q, d)
end

local function out(d) -- d out of whichever lists hold it
  local st, b = QF.snipe, job and job.rebuild
  unlist(st.rows, d); unlist(st.left, d)
  if b then unlist(b.rows, d); unlist(b.left, d) end
end

-- Judge entries again (their item info arrived, new history, new asks): out of their list, back in the queue.
-- all: every entry, into fresh lists that replace the shown ones when the batch ends.
local function rejudge(list, all)
  if all and #list > 0 then start().rebuild = { rows = {}, left = {} } end
  if job then job.c = nil end -- a fresh ctx: the asks or the history changed
  for _, d in ipairs(list) do
    if not d.queued and not d.dead then
      if not all then out(d) end
      enqueue(d)
    end
  end
end

local function drop(d)
  local st = QF.snipe
  d.dead = true
  out(d); unlist(st.all, d); unlist(st.byID[d.id] or {}, d)
  st.byKey[d.row.key] = nil
end

-- A page of browse results into the run: merged by ItemKey (a repeated one replaces the earlier entry), NEW
-- against the search's last look, queued for judging.
local function addPage(list, page)
  local st, s = QF.snipe, QF.snipe.current
  local rows, keys = {}, {}
  for _, r in ipairs(list) do
    local k = r.itemKey
    local d = { row = { key = Core.itemKeyString(k), itemKey = k, min = r.minPrice, qty = r.totalQuantity, own = r.containsOwnerItem },
      id = k.itemID, page = page, key = tostring(k.itemID), search = s, uncollected = s.uncollected }
    if st.byKey[d.row.key] then drop(st.byKey[d.row.key]) end
    st.byKey[d.row.key] = d
    st.all[#st.all + 1] = d
    st.byID[d.id] = st.byID[d.id] or {}
    table.insert(st.byID[d.id], d)
    rows[#rows + 1], keys[#keys + 1] = d, d.row
  end
  local map, flagged = Core.browseDiff(st.run.base, keys)
  for key, v in pairs(map) do st.run.map[key] = v end
  local new = {}
  for _, f in ipairs(flagged) do new[f.key] = true end
  for _, d in ipairs(rows) do
    d.isNew = new[d.row.key] or false
    pend[#pend + 1] = d
    enqueue(d)
  end
  st.n.found = #st.all
end

-- Ownership: a row set is Snipe's when every row fits the query Snipe recorded when it sent its search.
local function fits(list)
  local q = QF.snipe.query
  if not q then return false end
  for _, r in ipairs(list) do
    local k = r.itemKey
    local info = C_AuctionHouse.GetItemKeyInfo(k)
    if not Core.fits(q, QF.factsFor(k.itemID, k, info and info.quality)) then return false end
  end
  return true
end

-- Someone else's browse (Blizzard's Buy tab): judge nothing, keep the rows; the next press runs the search again.
local function foreign()
  local st = QF.snipe
  st.owned = false
  if #st.all > 0 or st.waiting == "browse" then
    st.replaced, st.waiting, st.status = true, nil, "replaced"
  end
  fire(QF.onDeals)
end

local function onUpdated()
  local st = QF.snipe
  if st.sellWait then st.sellWait = nil; return foreign() end -- the Sell tab's Check now: never Snipe's rows
  local list = C_AuctionHouse.GetBrowseResults()
  if not (st.query and st.current and ((#list > 0 and fits(list)) or (#list == 0 and st.waiting == "browse"))) then
    return foreign()
  end
  cancelJob()
  st.owned, st.replaced, st.waiting, st.page, st.at = true, nil, nil, 1, GetTime()
  st.full, st.showLeft = C_AuctionHouse.HasFullBrowseResults(), false
  st.all, st.byKey, st.byID, st.rows, st.left, st.n = {}, {}, {}, {}, {}, counts()
  st.run = { base = st.prev[st.current.name], map = {} }
  addPage(list, 1)
  if #list == 0 then finish() end -- nothing to judge: the counts and the messages now
end

-- The next page: Blizzard's own list appends this payload too (tAppendAll in Blizzard_AuctionHouseBrowseResultsFrame).
local function onAdded(added)
  local st = QF.snipe
  if not st.owned then return end
  added = added or {}
  if not fits(added) then return foreign() end
  st.page, st.waiting, st.at, st.full = st.page + 1, nil, GetTime(), C_AuctionHouse.HasFullBrowseResults()
  addPage(added, st.page)
  if #added == 0 then finish() else fire(QF.onDeals) end
end

-- Snipe sends search s from page 1 and records what it asked for.
local function send(s)
  local st = QF.snipe
  cancelJob()
  local q, quals = QF.searchQuery(s), {}
  for _, x in ipairs(s.qualities) do quals[x] = true end
  st.query = { classes = q.itemClassFilters, qualities = quals, minLevel = s.minLevel, maxLevel = s.maxLevel }
  C_AuctionHouse.SendBrowseQuery(q)
  st.current, st.waiting, st.sentAt, st.replaced, st.owned, st.full, st.sellWait = s, "browse", GetTime(), nil, false, nil, nil
  -- a new search starts empty: no pages, rows or counts of the last one while (or if never) its page 1 arrives
  st.page, st.showLeft, st.all, st.byKey, st.byID, st.rows, st.left, st.n = 0, false, {}, {}, {}, {}, {}, counts()
  st.filter = "match"
  if QF.ui and QF.ui.select then QF.ui.select(s) end -- its chip becomes the current one
end

-- A search chip click, a "More (N)" row and Save and search: one SendBrowseQuery for s, nothing when the AH is
-- closed or busy. A search in the rotation moves the rotation to it, so the next press continues after it.
function QF.runSearch(s)
  local st = QF.snipe
  if not QF.ahOpen then
    st.status = "closed"
  elseif not C_AuctionHouse.IsThrottledMessageSystemReady() then
    st.status = "busy"
  else
    send(s)
    for i, x in ipairs(rotating()) do if x == s then st.i = i end end
    st.status = "query"
  end
  fire(QF.onDeals)
end

-- Key binding and Next button: one request per press (Core.nextAction), nothing queued.
function QuickFlips_Next()
  local list, st = rotating(), QF.snipe
  local res, i = Core.nextAction(st, QF.ahOpen, C_AuctionHouse.IsThrottledMessageSystemReady(), #list, GetTime())
  if res == "more" then
    C_AuctionHouse.RequestMoreBrowseResults()
    st.waiting, st.sentAt = "more", GetTime()
  elseif res == "again" then
    send(st.current)
  elseif res == "query" then
    send(list[i])
  end
  st.status = res
  fire(QF.onDeals)
end

-- The Sell tab is about to send its own browse (Check now): Snipe no longer owns the browse, so Load more hides,
-- the next press runs Snipe's search again from page 1, and the results that come next are not judged.
function QF.browseTaken()
  local st = QF.snipe
  st.owned, st.sellWait = false, true
  fire(QF.onDeals)
end

-- Load more: one RequestMoreBrowseResults while Snipe owns an incomplete browse and no page is on its way.
function QF.loadMore()
  local st = QF.snipe
  if QF.ahOpen and C_AuctionHouse.IsThrottledMessageSystemReady() and st.owned and not st.full and st.waiting ~= "more" then
    C_AuctionHouse.RequestMoreBrowseResults()
    st.waiting, st.sentAt, st.status = "more", GetTime(), "more"
  else
    st.status = "busy"
  end
  fire(QF.onDeals)
end

-- A bought ItemKey leaves the lists (UI.lua's purchase handler).
function QF.snipeDrop(key)
  local d = QF.snipe.byKey[key]
  if not d then return end
  drop(d)
  recount()
end

-- The ItemKey of one item search by itemID (ledger 282). Forever lists an item (not a commodity) only under its exact
-- key id:itemLevel:suffixId:0 (a recipe too, at its item level), and SendSearchQuery matches keys exactly: that key when
-- the item level is known (ilvl, else the client's) and the suffix's browse id is learned (db.sfxId reversed; only "0",
-- or not a weapon or armor piece: suffix 0). Else a weapon's or armor piece's cleared key id:0:0:0 with sell = true, for
-- SendSellSearchQuery (Blizzard's Sell tab path), which answers every variant. Anything else with no item level known
-- yet: nil, nothing to send (its id:0:0:0 answers no listing; the caller says "Item info loading: press again").
-- only: the suffix name the answer is read for ("0": none, nil: any).
local function gear(id) local cls = select(6, C_Item.GetItemInfoInstant(id)); return cls == 2 or cls == 4 end
function QF.searchKey(id, only, ilvl)
  local g = gear(id)
  local sx = (only == "0" or not g) and 0 or nil
  for k, name in pairs(QF.db.sfxId) do if name == only then sx = k end end
  if not (ilvl and ilvl > 0) then ilvl = select(4, C_Item.GetItemInfo(id)) end -- a pure read; asks the client to load it
  if sx and ilvl and ilvl > 0 then return C_AuctionHouse.MakeItemKey(id, ilvl, sx) end
  if g then return C_AuctionHouse.MakeItemKey(id), true end
end
-- Does k's answer hold every listing of its item? The cleared key's (the Sell tab's way), or a no-suffix key of an
-- item that never has a suffix (not a weapon or armor piece). Sell keeps those as the item's live set (liveItem).
function QF.everyListing(k)
  return (k.itemSuffix or 0) == 0 and ((k.itemLevel or 0) == 0 or not gear(k.itemID))
end

-- Every item search QuickFlips sends: k, Buyout sort; sell (QF.searchKey's second result) asks the Sell tab's way.
-- The answer's ITEM_SEARCH_RESULTS_UPDATED carries the key sent, so onItem and Sell pair it by its key string.
local SORT = { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } }
function QF.itemSearch(k, sell)
  if sell then C_AuctionHouse.SendSellSearchQuery(k, SORT, true) else C_AuctionHouse.SendSearchQuery(k, SORT, true) end
end

-- Row click: one item search query (a Snipe row: its browse key; Explore's and Price check's: QF.searchKey's, d.sell).
-- Its wait is st.itemKey, apart from st.waiting (browse pages), so a page arriving or asked for meanwhile never drops it.
function QF.openDeal(d)
  local st = QF.snipe
  if not QF.ahOpen or not C_AuctionHouse.IsThrottledMessageSystemReady() then
    st.status = QF.ahOpen and "busy" or "closed"
    fire(QF.onDeals)
    return
  end
  QF.itemSearch(d.row.itemKey, d.sell)
  st.itemKey, st.opened = d.row.itemKey, d
  st.target, st.status = nil, "opening"
  fire(QF.onTarget)
end

-- An item search result's link key part ("b12754"; "0" for none), as Sell reads it.
local function partOf(link) return (link and Core.keyFromLink(link) or ""):match("^%d+:(.+)$") or "0" end

local function onItem(itemKey)
  local st = QF.snipe
  if not st.itemKey or Core.itemKeyString(itemKey) ~= Core.itemKeyString(st.itemKey) then return end
  st.itemKey = nil
  -- r: the cheapest other seller's buyout; o.seen: how many other sellers' listings the answer holds and how many are
  -- under the row's fair value (the saturation badge, docs/V2_SELL_FOCUS_SPEC.md 24). An entry with o.onlySfx (Explore's
  -- or Price check's: a suffix name, "0" for none) takes only results of that suffix name; the rest are counted in
  -- seen.other. units: the counted results' unit prices, cheapest first (an entry's o.judge reads them). Reads only.
  local r, o, units = nil, st.opened, {}
  local fv, n, under, other, only = o.f and o.f.v, 0, 0, 0, o.onlySfx
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
    local x = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if x and (x.buyoutAmount or 0) > 0 and not x.containsOwnerItem and not x.containsAccountItem then
      local pt = only and partOf(x.itemLink)
      if only and (pt == "0" and "0" or QF.sfxName(pt)) ~= only then -- a part with no learned name never matches
        other = other + 1
      else
        r, n = r or x, n + 1
        units[#units + 1] = math.floor(x.buyoutAmount / math.max(x.quantity or 1, 1))
        if fv and x.buyoutAmount / math.max(x.quantity or 1, 1) < fv then under = under + 1 end
      end
    end
  end
  o.seen = { n = n, under = fv and under, other = other }
  st.target, st.status = nil, (not r and other > 0) and "othersfx" or "nolisting"
  if r then
    local id, link = itemKey.itemID, r.itemLink
    local info = C_AuctionHouse.GetItemKeyInfo(itemKey)
    local unit = math.floor(r.buyoutAmount / math.max(r.quantity or 1, 1))
    -- the listed one may have sold meanwhile: arm Buy at its price or below, or while a starred row stays starred
    -- (a Price check entry: the lower of its typed price and its Good buy up to); an entry with o.judge (Explore's)
    -- is judged again at the live prices instead
    local armed
    if o.judge then
      armed = o.judge(unit, units)
    else
      armed = unit <= o.row.min
      if not armed and (not o.v or o.v.star) then
        local c = QF.ctx(o.search.sim)
        local f = o.f or QF.fair(tostring(id), id, c, unit)
        armed = QF.verdict(unit, f, QF.ruleOf(o.search), c, (select(11, C_Item.GetItemInfo(id)))).star ~= nil
      end
    end
    if not armed then
      st.status = (o.judge and unit <= o.row.min) and "notdeal" or "gone"
    else
      local uncollected = false
      if link and info and info.isEquipment then -- non-gear would always read "not collected"
        local ok, has = pcall(C_TransmogCollection.PlayerHasTransmogByItemInfo, link)
        uncollected = ok and has == false
      end
      st.target = { auctionID = r.auctionID, buyout = r.buyoutAmount, link = link, uncollected = uncollected,
        name = (link and link:match("%[(.-)%]")) or (info and info.itemName) or ("item " .. id),
        key = Core.itemKeyString(itemKey), t = GetTime() }
      if uncollected then o.uncollected = true end
      st.status = "target"
    end
  end
  fire(QF.onTarget)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_KEY_ITEM_INFO_RECEIVED",
  "GET_ITEM_INFO_RECEIVED" }) do ev:RegisterEvent(e) end
-- Events only read and judge: none sends a request.
ev:SetScript("OnEvent", function(_, event, a, b)
  local st = QF.snipe
  if event == "ITEM_SEARCH_RESULTS_UPDATED" then
    onItem(a)
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    onUpdated()
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
    onAdded(a)
  elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" or event == "GET_ITEM_INFO_RECEIVED" then
    if event == "GET_ITEM_INFO_RECEIVED" and b == false then return end -- never loads: judging again asks again
    local cold = {}
    for _, d in ipairs(st.byID[a] or {}) do if d.cold or d.loading then cold[#cold + 1] = d end end
    if #cold > 0 then rejudge(cold) end
  elseif st.waiting or (st.itemKey and event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") then
    -- our query failed or was dropped: stop waiting, or Blizzard's next results would be taken as ours (a dropped
    -- message may be either request, so both waits stop)
    if event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then st.itemKey = nil end
    st.waiting, st.status = nil, "busy"
    fire(QF.onDeals)
  end
end)

-- New history (Data.lua wiped its memos first) or new asks: every row again, with no sound.
QF.onScanDone(function() rejudge(QF.snipe.all, true) end)
QF.onMarket(function() rejudge(QF.snipe.all, true) end) -- rows judged while the last scan was read now judge in full
local ASKS = { post = true, sold = true, expired = true, cancel = true }
QF.onLog(function(r) if ASKS[r.e] then rejudge(QF.snipe.all, true) end end)

-- AH closed: a batch being judged keeps going (judging only reads), so no row is lost and reopening shows them all.
-- A browse cut short (more pages on the server, or page 1 still on its way) is run again by the next press.
QF.onAH(function(open)
  if not open then
    local st = QF.snipe
    if st.waiting == "browse" or (st.owned and not st.full) then st.replaced = "closed" end
    st.owned, st.waiting, st.itemKey, st.target, st.status = false, nil, nil, nil, nil
  elseif QF.snipe.status == "closed" then
    QF.snipe.status = nil -- a press made while it was closed: its "Open the Auction House" is done
  end
end)
