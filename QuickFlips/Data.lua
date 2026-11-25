local _, ns = ...
local Core, Ledger = ns.Core, ns.Ledger
local QF = ns.QF or {}
ns.QF = QF

local TAG = "|cffffd100QuickFlips|r "
local GOBLIN_MAPS = { [1446] = true, [1434] = true, [1452] = true } -- classic uiMapIDs: Tanaris, Stranglethorn Vale, Winterspring
local CACHE_MAX = 5000
local OPTS = { defaultmaxpct = "defaultMaxPct", defaultminprofit = "defaultMinProfit", mindays = "minDays", keepdays = "keepDays" }

local function defaults()
  return {
    v = 1, lastScan = 0, house = "auto",
    opt = { cut = { F = 0.05, G = 0.15 }, k = { 0.05, 0.20, 0.60 }, goblinDepositMult = 5,
            keepDays = 14, minDays = 3, defaultMaxPct = 0.6, defaultMinProfit = 10000, sound = true },
    h = { F = {}, G = {} },
    sold = { F = {}, G = {} },
    keymap = {},
    log = {},
    searches = {},
    mailSeen = {}, -- subject|money -> {expiresAt, ...} (Ledger.newMail)
    mailRaw = {},
    suffixSeen = {}, -- "of the Bear" -> QF.today() it was last seen (QF.learnSuffix)
  }
end

-- fill missing keys only, recursing into tables both sides have
local function fill(t, d)
  for k, v in pairs(d) do
    if t[k] == nil then
      t[k] = v
    elseif type(v) == "table" and type(t[k]) == "table" then
      fill(t[k], v)
    end
  end
end

-- Callback lists: add with QF.onX(fn) or table.insert(QF.onX, fn); QF.fire(QF.onX, ...) calls each.
function QF.hooks() return setmetatable({}, { __call = function(t, fn) t[#t + 1] = fn end }) end
function QF.fire(list, ...) for _, fn in ipairs(list) do fn(...) end end
QF.onReady, QF.onAH, QF.onLog = QF.hooks(), QF.hooks(), QF.hooks()
QF.ahOpen, QF.auctionCache = false, {}

function QF.say(msg) print(TAG .. msg) end
function QF.now() return GetServerTime() end
function QF.today() return Core.day(GetServerTime()) end

function QF.house()
  local h = QF.db and QF.db.house or "auto"
  if h ~= "auto" then return h end
  return GOBLIN_MAPS[C_Map.GetBestMapForUnit("player")] and "G" or "F"
end

function QF.cut() return QF.db.opt.cut[QF.house()] end
function QF.keyFromLink(link) return Core.keyFromLink(link) end
function QF.idKey(itemID) return tostring(itemID) end

local function nameOf(link)
  local name = link and link:match("%[(.-)%]")
  if name ~= "" then return name end
end

-- Some links carry an empty bracket name until the item is cached.
function QF.itemName(link)
  if not link then return nil end
  local name = nameOf(link) or C_Item.GetItemInfo(link)
  if name and name ~= "" then return name end
  local id = C_Item.GetItemInfoInstant(link)
  if id then C_Item.RequestLoadItemDataByID(id) end
end

function QF.fixNames()
  for _, r in ipairs(QF.db.log) do
    if r.link and (r.name == nil or r.name == "") then r.name = QF.itemName(r.link) or r.name end
  end
end

-- Suffixes seen in data that already arrives (browse rows, scan rows, log links), for the editor's
-- checkboxes. db.suffixSeen is written only when a suffix is new or first seen today.
function QF.learnSuffix(name, base, isVariant)
  local sfx = name and Core.suffixOf(name, base, isVariant)
  if not sfx then return end
  local seen, today = QF.db.suffixSeen, QF.today()
  if seen[sfx] ~= today then seen[sfx] = today end
end

-- Every suffix seen, plus every saved search's own, A-Z.
function QF.suffixes()
  local set, out = {}, {}
  for sfx in pairs(QF.db.suffixSeen) do set[sfx] = true end
  for _, s in ipairs(QF.db.searches) do
    for _, sfx in ipairs(s.suffixes) do set[sfx] = true end
  end
  for sfx in pairs(set) do out[#out + 1] = sfx end
  table.sort(out)
  return out
end

-- Per-key caches so the tooltip never walks the log; posts from Blizzard's UI waiting for their link.
local lastBuy, lastSale, unfilled = {}, {}, {}

local function remember(r)
  if r.key and r.e == "buy" then lastBuy[r.key] = r.amt end
  if r.key and r.e == "sold" then lastSale[r.key] = r.amt end
  if r.e == "post" and r.id and not r.link then unfilled[r.id] = r end
end

function QF.lastSale(key) return lastSale[key] end

function QF.logEvent(e)
  local r = {}
  for k, v in pairs(e) do r[k] = v end
  r.t, r.house = QF.now(), QF.house()
  local log = QF.db.log
  log[#log + 1] = r
  remember(r)
  QF.fire(QF.onLog, r)
  return r
end

-- Market value for one key, plus the history string it read.
local function marketOf(key)
  local db, house = QF.db, QF.house()
  local hist = db.h[house][key]
  local v, src, n = Core.marketValue({ sold = Core.soldList(db.sold[house][key]), hist = hist,
    lastSale = QF.lastSale(key), today = QF.today(), minDays = db.opt.minDays })
  return v, src, n, hist
end

-- Exact key first, then the itemID key. The history follows whichever key answered.
local function lookup(key, itemID)
  local v, src, n, hist = marketOf(key)
  if not v and itemID then
    local v2, src2, n2, hist2 = marketOf(QF.idKey(itemID))
    if v2 or not hist then v, src, n, hist = v2, src2, n2, hist2 end
  end
  return v, src, n, hist
end

function QF.market(key, itemID)
  local v, src, n = lookup(key, itemID)
  return v, src, n
end

function QF.deposit(vendor, dur)
  return Core.depositEstimate(vendor, dur, QF.db.opt.k, QF.house() == "G", C_AuctionHouse.SupportsCopperValues())
end

-- The options Core.deal / Core.maxBuy take (o.market may be nil), the market source and Core.stats.
local function quote(key, itemID, vendor)
  local market, source, samples, hist = lookup(key, itemID)
  local st = Core.stats(hist, QF.today())
  return { market = market, cut = QF.cut(), deposit = QF.deposit(vendor, 3), str = st.str, samples = samples,
    vendor = vendor, copperOK = C_AuctionHouse.SupportsCopperValues() }, source, st
end

function QF.dealFor(price, key, itemID, vendor, link)
  local o, source = quote(key or QF.keyFromLink(link), itemID, vendor)
  local market = o.market
  if not market and not (vendor and vendor > price) then return nil end
  o.market = market or 0 -- vendor-only flip: no resale value known
  return Core.deal(price, o), market, source
end

-- Tooltip
local function money(c) return GetMoneyString(c, true) end

TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
  if not QF.db or tt:IsForbidden() or not tt.GetItem then return end
  local _, link = tt:GetItem()
  -- tooltip data from SetItemKey (Blizzard's Browse rows) may carry no link, only the itemID
  local key = QF.keyFromLink(link) or (data and data.id and QF.idKey(data.id))
  if not key then return end
  local o, source, st = quote(key, Core.itemIDFromKey(key), (select(11, C_Item.GetItemInfo(link or data.id))))
  local lines = {}
  if o.market then
    lines[#lines + 1] = { "Market value (" .. source .. ")", money(o.market) }
  end
  if st.listings then
    lines[#lines + 1] = { "Listed · sell-through", st.listings .. " · " .. math.floor(st.str * 100 + 0.5) .. "%" }
  end
  local maxBuy = o.market and Core.maxBuy(0.3, o)
  if maxBuy and maxBuy > 0 then
    lines[#lines + 1] = { "Max buy (30% return)", money(maxBuy) }
  end
  if lastBuy[key] then
    lines[#lines + 1] = { "Your last buy", money(lastBuy[key]) }
  end
  if #lines == 0 then return end
  tt:AddLine(" ")
  tt:AddLine("QuickFlips", 1, 0.82, 0)
  for _, l in ipairs(lines) do tt:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1) end
end)

-- Events
local ev, cacheN = {}, 0
local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...) ev[event](...) end)

function ev.ADDON_LOADED(name)
  if name ~= "QuickFlips" then return end
  frame:UnregisterEvent("ADDON_LOADED")
  QuickFlipsDB = QuickFlipsDB or {}
  local db = QuickFlipsDB
  fill(db, defaults())
  QF.db = db
  if db.pruned ~= QF.today() then -- Core.prune decodes every history string (seconds on a full db): once a day
    Core.prune(db.h.F, QF.today(), db.opt.keepDays)
    Core.prune(db.h.G, QF.today(), db.opt.keepDays)
    db.pruned = QF.today()
  end
  local bases = {} -- one GetItemInfo per item
  for _, r in ipairs(db.log) do
    remember(r)
    local id = r.link and tonumber(r.link:match("item:(%d+)")) -- suffixes from the log, as scan rows learn them
    if id then
      if bases[id] == nil then bases[id] = C_Item.GetItemInfo(id) or false end
      if bases[id] then QF.learnSuffix(nameOf(r.link), bases[id]) end
    end
  end
  for id, list in pairs(db.mailSeen) do
    if type(list) == "table" then
      for k = #list, 1, -1 do
        if list[k] < QF.now() then table.remove(list, k) end
      end
    end
    if type(list) ~= "table" or #list == 0 then db.mailSeen[id] = nil end
  end
  QF.fire(QF.onReady)
end

function ev.AUCTION_HOUSE_SHOW()
  QF.ahOpen = true
  QF.fire(QF.onAH, true)
end

function ev.AUCTION_HOUSE_CLOSED()
  QF.ahOpen = false
  wipe(QF.auctionCache)
  cacheN = 0
  QF.fire(QF.onAH, false)
end

-- Every item search, ours or Blizzard's: remember the rows (for buy capture) and the link key.
function ev.ITEM_SEARCH_RESULTS_UPDATED(itemKey)
  local n = C_AuctionHouse.GetNumItemSearchResults(itemKey)
  if cacheN + n > CACHE_MAX then
    wipe(QF.auctionCache)
    cacheN = 0
  end
  local learned
  for i = 1, n do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if r then
      local key = QF.keyFromLink(r.itemLink)
      if not QF.auctionCache[r.auctionID] then cacheN = cacheN + 1 end
      QF.auctionCache[r.auctionID] = { link = r.itemLink, buyout = r.buyoutAmount, qty = r.quantity, key = key, itemKey = r.itemKey }
      if key and not learned then
        learned = true
        QF.db.keymap[Core.itemKeyString(itemKey)] = key
      end
    end
  end
end
-- Blizzard's item list loads more rows as you scroll; buys from those must be captured too
ev.ITEM_SEARCH_RESULTS_ADDED = ev.ITEM_SEARCH_RESULTS_UPDATED

-- Fires for buys in Blizzard's UI too. AUCTION_CANCELED also fires for a bought auction, so it is not used.
function ev.AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID)
  local c = QF.auctionCache[auctionID]
  if not c then return end
  QF.auctionCache[auctionID] = nil
  cacheN = cacheN - 1
  QF.logEvent({ e = "buy", id = auctionID, link = c.link, key = c.key, name = QF.itemName(c.link), amt = c.buyout })
end

function ev.AUCTION_HOUSE_AUCTION_CREATED(auctionID)
  local e = QF.pendingPost or {}
  QF.pendingPost = nil
  e.e, e.id = "post", auctionID
  QF.logEvent(e)
end

-- Blizzard's Auctions tab queries owned auctions itself; we only read the result.
function ev.OWNED_AUCTIONS_UPDATED()
  if next(unfilled) == nil then return end
  for _, a in ipairs(C_AuctionHouse.GetOwnedAuctions()) do
    local r = unfilled[a.auctionID]
    if r and a.itemLink then
      r.link, r.key, r.name, r.amt = a.itemLink, QF.keyFromLink(a.itemLink), QF.itemName(a.itemLink), a.buyoutAmount
      r.qty = a.quantity
      -- deposit from the posted duration, worked back from the time left
      local minS, maxS
      if a.timeLeft then minS, maxS = C_AuctionHouse.GetTimeLeftBandInfo(a.timeLeft) end
      local dur = Ledger.postDuration(a.timeLeftSeconds, minS, maxS, QF.now() - r.t)
      local vendor = select(11, C_Item.GetItemInfo(a.itemLink))
      if dur and vendor then r.dep, r.dur = QF.deposit(vendor, dur) * (a.quantity or 1), dur end
      unfilled[a.auctionID] = nil
    end
  end
end

for name in pairs(ev) do frame:RegisterEvent(name) end

-- Slash command
local function count(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

local function stats()
  local db = QF.db
  local age = db.lastScan > 0 and (math.floor((QF.now() - db.lastScan) / 60) .. " min ago") or "never"
  QF.say(("faction AH %d items, goblin AH %d items, %d log events"):format(count(db.h.F), count(db.h.G), #db.log))
  QF.say("last scan: " .. age .. (QF.scanSkipped and (", " .. QF.scanSkipped .. " rows skipped (no item data)") or ""))
end

local function help()
  QF.say("/qf - show or hide the panel")
  QF.say("/qf scan - full scan (once per 15 min)")
  QF.say("/qf stats - data and scan summary")
  QF.say("/qf ledger - your flips, profit and what you hold")
  QF.say("/qf house F|G|auto - faction or goblin AH prices")
  QF.say("/qf opt <name> <number> - defaultMaxPct, defaultMinProfit, minDays, keepDays")
end

SLASH_QUICKFLIPS1 = "/qf"
SlashCmdList.QUICKFLIPS = function(msg)
  local cmd, a, b = (msg or ""):match("^%s*(%S*)%s*(%S*)%s*(%S*)")
  cmd = cmd:lower()
  if cmd == "" then
    if QF.togglePanel then QF.togglePanel() else QF.say("the panel is not loaded yet.") end
  elseif cmd == "scan" then
    QF.startScan()
  elseif cmd == "stats" then
    stats()
  elseif cmd == "ledger" then
    if QF.toggleLedger then QF.toggleLedger() else QF.say("the ledger is not loaded.") end
  elseif cmd == "house" then
    local h = ({ f = "F", g = "G", auto = "auto" })[a:lower()]
    if h then
      QF.db.house = h
      QF.say("house: " .. h .. " (using " .. QF.house() .. ")")
    else
      QF.say("usage: /qf house F|G|auto")
    end
  elseif cmd == "opt" then
    local name, v = OPTS[a:lower()], tonumber(b)
    if name and v and v >= 0 and (name ~= "keepDays" or v >= 1) then
      QF.db.opt[name] = v
      QF.say(name .. " = " .. v)
    else
      QF.say("usage: /qf opt defaultMaxPct|defaultMinProfit|minDays|keepDays <number>")
    end
  else
    help()
  end
end
