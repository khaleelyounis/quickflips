local _, ns = ...
local QF = ns.QF or {}
ns.QF = QF
local Core = ns.Core

BINDING_HEADER_QUICKFLIPS = "QuickFlips"
BINDING_NAME_QUICKFLIPS_NEXT = "Next saved search"

QF.snipe = { i = 0, prev = {}, deals = {} }
QF.onDeals, QF.onTarget = {}, {}

local function fire(list)
  for _, fn in ipairs(list) do fn() end
end

-- Judging a 500-row browse batch takes tens of ms once history builds up, so it runs in 5 ms slices.
local BUDGET_MS = 5
local judging = CreateFrame("Frame")
local job -- the batch being judged, nil when idle

local function cancelJob()
  job = nil
  judging:SetScript("OnUpdate", nil)
end

local F = Enum.AuctionHouseFilter
local QUALITY = { [0] = F.PoorQuality, [1] = F.CommonQuality, [2] = F.UncommonQuality, [3] = F.RareQuality, [4] = F.EpicQuality }

local ARMOR, CHEST, ROBE = Enum.ItemClass.Armor, Enum.InventoryType.IndexChestType, Enum.InventoryType.IndexRobeType
-- The most class filters Blizzard's own categories send in one query: Armor, 49 (Mainline Blizzard_AuctionData.lua;
-- Camelot's is 54). Which data forever loads is unconfirmed, so the smaller.
local MAX_CLASS_FILTERS = 49

-- s.classes as itemClassFilters. The plain Armor class (4) stands for one entry per armor type x slot pair, from
-- the { class = 4, sub = t } and { class = 4, inv = i } entries; without the plain Armor class they are ignored.
local function classFilters(s, types, slots)
  local out = {}
  for _, c in ipairs(s.classes) do
    if c == ARMOR then -- no types (or no slots): one pass without that field
      for _, t in ipairs(#types > 0 and types or { false }) do
        for _, i in ipairs(#slots > 0 and slots or { false }) do
          out[#out + 1] = { classID = ARMOR, subClassID = t or nil, inventoryType = i or nil }
        end
      end
    elseif type(c) ~= "table" then
      out[#out + 1] = { classID = c }
    elseif c.class ~= ARMOR then
      out[#out + 1] = { classID = c.class, subClassID = c.sub, inventoryType = c.inv }
    end
  end
  return out
end

-- The browse query for s, and the armor slots each result is checked against when the server can't filter them (nil).
function QF.searchQuery(s)
  local filters, types, slots, check = {}, {}, {}, nil
  for _, q in ipairs(s.qualities) do filters[#filters + 1] = QUALITY[q] end
  if s.uncollected then filters[#filters + 1] = F.UncollectedOnly end
  for _, c in ipairs(s.classes) do
    if type(c) == "table" and c.class == ARMOR then
      if c.sub then types[#types + 1] = c.sub end
      if c.inv then slots[#slots + 1] = c.inv end
      if c.inv == CHEST then slots[#slots + 1] = ROBE end -- Blizzard's Chest categories send Robe too
    end
  end
  local classes = classFilters(s, types, slots)
  if #classes > MAX_CLASS_FILTERS then -- too many pairs: send the types and check the slot on each result
    check = {}
    for _, i in ipairs(slots) do check[i] = true end
    classes = classFilters(s, types, {})
  end
  return {
    searchString = s.text,
    sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } },
    minLevel = s.minLevel,
    maxLevel = s.maxLevel,
    filters = filters,
    itemClassFilters = classes,
  }, check
end

-- Key binding and Next button: at most one browse query per press, nothing queued.
function QuickFlips_Next()
  local list = {}
  for _, s in ipairs(QF.db.searches) do
    if s.rotate then list[#list + 1] = s end
  end
  local st = QF.snipe
  local res, i = Core.pressNext(st, QF.ahOpen, C_AuctionHouse.IsThrottledMessageSystemReady(), #list)
  if res == "query" then
    cancelJob()
    st.current = list[i]
    C_AuctionHouse.SendBrowseQuery((QF.searchQuery(list[i]))) -- the query only, not the slot check
    st.waiting = "browse"
  end
  st.status = res
  fire(QF.onDeals)
end

local function hasSuffix(name, list)
  for _, sfx in ipairs(list) do
    if name:find(sfx, 1, true) then return true end
  end
end

-- Does price pass search s's rule? isHit alone would also pass vendor flips, so give it the
-- market fields only and honour s.vendor here.
local function isDeal(s, price, deal, market)
  return (s.vendor and deal.vendorFlip) or (market and Core.isHit(price,
    { profit = deal.profit, confidence = deal.confidence },
    { minProfit = s.minProfit, maxPct = s.maxPct > 0 and s.maxPct or nil, market = market })) or false
end

-- One browse row against search s; returns the deal entry for a hit, else nil. slots: searchQuery's armor slot check.
local function judge(s, row, isNew, slots)
  if row.own or row.min <= 0 then return end
  local k, id = row.itemKey, row.itemKey.itemID
  local lvl = k.itemLevel or 0
  if (s.ilvlMin > 0 and lvl < s.ilvlMin) or (s.ilvlMax > 0 and lvl > s.ilvlMax) then return end
  if slots and select(6, C_Item.GetItemInfoInstant(id)) == ARMOR and not slots[C_Item.GetItemInventoryTypeByID(id)] then return end
  local info = C_AuctionHouse.GetItemKeyInfo(k)
  -- commodities answer item searches with COMMODITY_SEARCH_RESULTS_UPDATED and need a commodity purchase
  if info and info.isCommodity then return end
  local name = info and info.itemName
  if name and (k.itemSuffix or 0) > 0 then QF.learnSuffix(name, nil, true) end -- a suffix variant: learn its suffix
  if name and #s.suffixes > 0 and not hasSuffix(name, s.suffixes) then return end
  local base, _, _, _, _, _, _, _, _, _, vendor = C_Item.GetItemInfo(id)
  local c = QF.ctx() -- one read for the market key and the quote
  local key = QF.marketKeyFor(row, name, base, c)
  local deal, market, source, st = QF.dealFor(row.min, key, id, vendor, nil, c)
  if not deal or not isDeal(s, row.min, deal, market) then return end
  return { row = row, key = key, deal = deal, market = market, source = source, st = st, isNew = isNew, search = s,
    name = name or base or ("item " .. id), quality = info and info.quality or C_Item.GetItemQualityByID(id), uncollected = s.uncollected }
end

-- The new deals already printed this session: ItemKey string and price.
local told = {}

-- "New deal: [name] for X (about +Y). Press <key> at the auction house.", once per deal per session.
local function tell(d)
  local id = d.row.key .. "@" .. d.row.min
  if told[id] then return end
  told[id] = true
  local q, ui, key = ITEM_QUALITY_COLORS[d.quality], QF.ui, GetBindingKey("QUICKFLIPS_NEXT")
  local profit = math.max(d.deal.profit, d.deal.vendorProfit or d.deal.profit) -- as the deals table shows it
  print("|cffffd100QuickFlips|r New deal: " .. (q and q.hex or "|cffffffff") .. "[" .. d.name .. "]|r for " .. ui.money(d.row.min)
    .. " (about " .. ui.signed(profit) .. "). Press " .. (key or "Next search") .. " at the auction house.")
end

local function finish(j)
  local st, s = QF.snipe, j.s
  local looked = st.prev[s.name] ~= nil -- a search's first look this session flags every row NEW: no chat lines then
  st.prev[s.name] = j.map -- only now, so a cancelled batch is flagged NEW again next time
  table.sort(j.deals, function(a, b) return a.deal.score > b.deal.score end)
  st.deals = j.deals
  if st.status == "query" then st.status = "done" end -- a press or deal click meanwhile keeps its own status
  if j.newCount > 0 and s.sound and QF.db.opt.sound then
    PlaySound(SOUNDKIT.RAID_WARNING)
    print("|cffffd100QuickFlips|r " .. j.newCount .. " new deal(s) in " .. s.name)
  end
  if looked and QF.db.opt.dealChat ~= 0 then
    for _, d in ipairs(j.deals) do if d.isNew then tell(d) end end
  end
  fire(QF.onDeals)
end

local function judgeStep()
  local j, t0 = job, debugprofilestop()
  while j.i <= #j.rows do
    local row = j.rows[j.i]
    j.i = j.i + 1
    local d = judge(j.s, row, j.new[row.key] or false, j.slots)
    if d then
      j.deals[#j.deals + 1] = d
      if d.isNew then j.newCount = j.newCount + 1 end
    end
    if debugprofilestop() - t0 >= BUDGET_MS then return end
  end
  cancelJob()
  finish(j)
end

local function onBrowse()
  local st, s = QF.snipe, QF.snipe.current
  st.waiting = nil
  local rows = {}
  for _, r in ipairs(C_AuctionHouse.GetBrowseResults()) do
    rows[#rows + 1] = { key = Core.itemKeyString(r.itemKey), itemKey = r.itemKey, min = r.minPrice,
      qty = r.totalQuantity, own = r.containsOwnerItem }
  end
  local map, flagged = Core.browseDiff(st.prev[s.name], rows)
  local new = {}
  for _, f in ipairs(flagged) do new[f.key] = true end
  job = { s = s, slots = select(2, QF.searchQuery(s)), rows = rows, map = map, new = new, i = 1, deals = {}, newCount = 0 }
  judging:SetScript("OnUpdate", judgeStep) -- the event itself judges nothing (row build + diff is ~2 ms)
end

-- Deal row click: one item search query.
function QF.openDeal(d)
  local st = QF.snipe
  if not QF.ahOpen or not C_AuctionHouse.IsThrottledMessageSystemReady() then
    st.status = QF.ahOpen and "busy" or "closed"
    fire(QF.onDeals)
    return
  end
  C_AuctionHouse.SendSearchQuery(d.row.itemKey, { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } }, true)
  st.waiting, st.itemKey, st.opened = "item", d.row.itemKey, d
  st.target, st.status = nil, "opening"
  fire(QF.onTarget)
end

local function onItem(itemKey)
  local st = QF.snipe
  if st.waiting ~= "item" or Core.itemKeyString(itemKey) ~= Core.itemKeyString(st.itemKey) then return end
  st.waiting = nil
  local r
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
    local x = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if x and (x.buyoutAmount or 0) > 0 and not x.containsOwnerItem and not x.containsAccountItem then
      r = x
      break
    end
  end
  st.target, st.status = nil, "nolisting"
  if r then
    local id, link = itemKey.itemID, r.itemLink
    local info = C_AuctionHouse.GetItemKeyInfo(itemKey)
    local unit = math.floor(r.buyoutAmount / math.max(r.quantity or 1, 1))
    local deal, market = QF.dealFor(unit, QF.keyFromLink(link) or QF.marketKeyFor(itemKey, info and info.itemName), id,
      select(11, C_Item.GetItemInfo(id)), link)
    local o = st.opened
    -- the listed one may have sold meanwhile: arm Buy only while the cheapest left is still a deal
    if unit > o.row.min and not (deal and isDeal(o.search, unit, deal, market)) then
      st.status = "gone"
    else
      local uncollected = false
      if link and info and info.isEquipment then -- non-gear would always read "not collected"
        local ok, has = pcall(C_TransmogCollection.PlayerHasTransmogByItemInfo, link)
        uncollected = ok and has == false
      end
      st.target = { auctionID = r.auctionID, buyout = r.buyoutAmount, link = link, deal = deal, uncollected = uncollected,
        name = (link and link:match("%[(.-)%]")) or (info and info.itemName) or ("item " .. id),
        key = Core.itemKeyString(itemKey), t = GetTime() }
      if uncollected then o.uncollected = true end
      st.status = "target"
    end
  end
  fire(QF.onTarget)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
ev:RegisterEvent("AUCTION_HOUSE_BROWSE_FAILURE")
ev:RegisterEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
ev:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
ev:SetScript("OnEvent", function(_, event, itemKey)
  local st = QF.snipe
  if event == "ITEM_SEARCH_RESULTS_UPDATED" then
    onItem(itemKey)
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    if st.waiting == "browse" then onBrowse() end
  elseif st.waiting == "browse" or (st.waiting and event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") then
    -- our query failed or was dropped: stop waiting, or Blizzard's next results would be taken as ours
    st.waiting, st.status = nil, "busy"
    fire(QF.onDeals)
  end
end)

QF.onAH(function(open)
  if not open then
    cancelJob()
    QF.snipe.waiting, QF.snipe.target, QF.snipe.status = nil, nil, nil -- reopening shows the last deals, not "searching..."
  end
end)
