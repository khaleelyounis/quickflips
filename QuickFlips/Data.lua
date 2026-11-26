local _, ns = ...
local Core, Ledger = ns.Core, ns.Ledger
local QF = ns.QF or {}
ns.QF = QF

local TAG = "|cffffd100QuickFlips|r "
local GOBLIN_MAPS = { [1446] = true, [1434] = true, [1452] = true } -- classic uiMapIDs: Tanaris, Stranglethorn Vale, Winterspring
local CACHE_MAX = 5000
local OPTS = { defaultmaxpct = "defaultMaxPct", defaultminprofit = "defaultMinProfit", mindays = "minDays", keepdays = "keepDays",
  dailycap = "dailyCap", itemcap = "itemCap", tiedcap = "tiedCap", alert = "alert", dealchat = "dealChat", loginsummary = "loginSummary" }

local function defaults()
  return {
    v = 1, lastScan = 0, house = "auto",
    opt = { cut = { F = 0.05, G = 0.15 }, k = { 0.05, 0.20, 0.60 }, goblinDepositMult = 5,
            keepDays = 14, minDays = 3, defaultMaxPct = 0.6, defaultMinProfit = 10000, sound = true,
            dailyCap = 0, itemCap = 0, tiedCap = 0, -- bankroll caps in gold, 0 = off (UI.lua, IdeasUI.lua)
            alert = 1, dealChat = 1, loginSummary = 1 }, -- 1 = on: the sale alert, the new-deal line, the login summary
    h = { F = {}, G = {} },
    sold = { F = {}, G = {} },
    keymap = {},
    log = {},
    searches = {},
    mailSeen = {}, -- subject|money -> {expiresAt, ...} (Ledger.newMail)
    mailRaw = {},
    suffixSeen = {}, -- "of the Bear" -> QF.today() it was last seen (QF.learnSuffix)
    sfxBonus = {}, -- "of the Bear" -> { ["b12754"] = QF.today() } link key parts seen with it (QF.learnSuffix)
    hours = { F = {}, G = {} }, -- day -> Core hour rows from scan pairs (Scan.lua finish)
    dismissed = {}, -- Ideas card id -> "day|title" (Ideas.dismiss)
  } -- scanDeals and flooded (Scan.lua finish) stay nil until the first scan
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
QF.onReady, QF.onAH, QF.onLog, QF.onScanDone = QF.hooks(), QF.hooks(), QF.hooks(), QF.hooks()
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

-- Log entries whose name is missing (each entry is checked once, as it is appended) or was just filled in
-- by the post fill: neither this nor a cached QF.ledger() walks the whole log. True when a name changed.
local pending, checked = {}, 0

function QF.fixNames()
  local log, changed = QF.db.log, false
  for i = checked + 1, #log do
    local r = log[i]
    if r.link and (r.name == nil or r.name == "") then pending[r] = true end
  end
  checked = #log
  for r in pairs(pending) do
    r.name = QF.itemName(r.link) or r.name
    if r.name and r.name ~= "" then pending[r], changed = nil, true end
  end
  return changed
end

-- Browse ItemKey string -> the link key its suffix gave (QF.marketKeyFor), or false; per house, this session only.
-- Never saved: db.keymap holds only what an item search proved.
local inferred = { F = {}, G = {} }
local function forget() for _, t in pairs(inferred) do wipe(t) end end
QF.onScanDone(forget) -- new history can change the best candidate

-- Suffixes seen in data that already arrives (browse rows, scan rows, item search results, log links), for the
-- editor's checkboxes; given the row's link key, also the key part that suffix carried there ("b12754", db.sfxBonus).
-- Both are written only when new or first seen today.
function QF.learnSuffix(name, base, isVariant, key)
  local sfx = name and Core.suffixOf(name, base, isVariant)
  if not sfx then return end
  local db, today = QF.db, QF.today()
  if db.suffixSeen[sfx] ~= today then db.suffixSeen[sfx] = today end
  local part = key and key:match("^%d+:(.+)") -- the link key past its itemID, in Core.keyFromLink's format
  if not part then return end
  if not db.sfxBonus[sfx] then db.sfxBonus[sfx] = {} end
  local parts = db.sfxBonus[sfx]
  if parts[part] == nil then forget() end -- a new candidate for every row with this suffix
  if parts[part] ~= today then parts[part] = today end
end

-- The market key of a browse row or ItemKey: the link key an item search taught (db.keymap); else, for a suffix
-- variant whose name is known, the itemID plus a part seen with its suffix that has history in this house (the
-- newest day, then the most points); else the itemID. c: a QF.ctx(), so the house costs no API call.
function QF.marketKeyFor(x, name, base, c)
  local k = x.itemKey or x
  local ks, id = Core.itemKeyString(k), tostring(k.itemID)
  if QF.db.keymap[ks] then return QF.db.keymap[ks] end
  if (k.itemSuffix or 0) == 0 or not name then return id end
  local house = c and c.house or QF.house()
  local key = inferred[house][ks]
  if key == nil then
    local sfx, h, newest, most = Core.suffixOf(name, base, true), QF.db.h[house]
    key = false
    for part in pairs(sfx and QF.db.sfxBonus[sfx] or {}) do
      local pts = Core.decode(h[id .. ":" .. part])
      local last = pts[#pts]
      if last and (not key or last.d > newest or (last.d == newest and #pts > most)) then
        key, newest, most = id .. ":" .. part, last.d, #pts
      end
    end
    inferred[house][ks] = key
  end
  return key or id
end

-- The ItemKey string a link key came from: an item search's (db.keymap), else one inferred this session.
function QF.itemKeyOf(key)
  for ks, v in pairs(QF.db.keymap) do if v == key then return ks end end
  for ks, v in pairs(inferred[QF.house()]) do if v == key then return ks end end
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

-- Today's buys (server day), for the daily cap. The log is in time order, so the walk stops at the first older entry.
function QF.spentToday()
  local log, today, sum = QF.db.log, QF.today(), 0
  for i = #log, 1, -1 do
    local r = log[i]
    if Core.day(r.t) < today then break end
    if r.e == "buy" then sum = sum + (r.amt or 0) end
  end
  return sum
end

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

-- What a quote reads from the game. A scan reads it once at its start, so judging its keys makes no API calls.
function QF.ctx()
  return { house = QF.house(), today = QF.today(), copperOK = C_AuctionHouse.SupportsCopperValues() }
end

-- Market value for one key, plus the history string it read.
local function marketOf(key, c)
  local db = QF.db
  local hist = db.h[c.house][key]
  local v, src, n = Core.marketValue({ sold = Core.soldList(db.sold[c.house][key]), hist = hist,
    lastSale = QF.lastSale(key), today = c.today, minDays = db.opt.minDays })
  return v, src, n, hist
end

-- Exact key first, then the itemID key. The history follows whichever key answered.
local function lookup(key, itemID, c)
  local v, src, n, hist = marketOf(key, c)
  if not v and itemID then
    local v2, src2, n2, hist2 = marketOf(QF.idKey(itemID), c)
    if v2 or not hist then v, src, n, hist = v2, src2, n2, hist2 end
  end
  return v, src, n, hist
end

-- value, source, samples and the history string they came from; c: a QF.ctx(), optional
function QF.market(key, itemID, c) return lookup(key, itemID, c or QF.ctx()) end

function QF.deposit(vendor, dur, c)
  c = c or QF.ctx()
  return Core.depositEstimate(vendor, dur, QF.db.opt.k, c.house == "G", c.copperOK)
end

-- The options Core.deal / Core.maxBuy take (o.market may be nil), the market source and Core.stats.
local function quote(key, itemID, vendor, c)
  c = c or QF.ctx()
  local market, source, samples, hist = lookup(key, itemID, c)
  local st = Core.stats(hist, c.today)
  return { market = market, cut = QF.db.opt.cut[c.house], deposit = QF.deposit(vendor, 3, c), str = st.str,
    samples = samples, vendor = vendor, copperOK = c.copperOK }, source, st
end

-- deal, market, source and the Core.stats behind them (for TRAP)
function QF.dealFor(price, key, itemID, vendor, link, c)
  local o, source, st = quote(key or QF.keyFromLink(link), itemID, vendor, c)
  local market = o.market
  if not market and not (vendor and vendor > price) then return nil end
  o.market = market or 0 -- vendor-only flip: no resale value known
  return Core.deal(price, o), market, source, st
end

-- Scan-pair activity in this house over keepDays (Core.hourTotals); cls nil = every class.
function QF.hours(cls) return Core.hourTotals(QF.db.hours[QF.house()], QF.today(), QF.db.opt.keepDays, cls) end

function QF.observed()
  local t = QF.hours()
  return { minutes = t.minutes, days = t.days }
end

-- The Ideas cards (Ideas.build) from what is already kept: the ledger, both houses' market values, this house's
-- stats, early prices, flood list and hours, the Sell tab's owned auctions. Pure reads, nothing sent.
local slots = {} -- name -> its equip slot's label (GetItemInfoInstant's equipLoc), or false for none
function QF.ideas()
  local db, c, led = QF.db, QF.ctx(), QF.ledger()
  local info = {}
  local function add(name, link, key)
    key = key or QF.keyFromLink(link)
    if not name or not key or info[name] then return end
    local id = Core.itemIDFromKey(key)
    local x = { market = {}, src = {}, sold = Core.soldList(db.sold[c.house][key]) }
    for _, h in ipairs({ "F", "G" }) do
      local v, src, _, hist = lookup(key, id, { house = h, today = c.today, copperOK = c.copperOK })
      x.market[h], x.src[h] = v, src
      if h == c.house then x.st = Core.stats(hist, c.today) end
    end
    if id then
      local base, _, _, _, _, _, _, _, _, _, vendor = C_Item.GetItemInfo(id)
      x.base, x.vendor = base, vendor
    end
    if slots[name] == nil and id then
      local loc = select(4, C_Item.GetItemInfoInstant(id))
      slots[name] = loc and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP_IGNORE" and (_G[loc] or loc) or false
    end
    x.slot = slots[name] or nil
    info[name] = x
  end
  for name, link in pairs(led.links) do add(name, link) end
  local owned, S = {}, QF.sell
  for _, a in ipairs(S and S.owned or {}) do
    local st, yours, k = S.statusOf(a)
    local name = a.itemLink and QF.itemName(a.itemLink)
    if name then
      owned[#owned + 1] = { name = name, status = st, yours = yours, low = k and k.low }
      add(name, a.itemLink)
    end
  end
  local fl = db.flooded and db.flooded.house == c.house and db.flooded.list or {}
  for _, e in ipairs(fl) do add(e.name, nil, e.key) end
  return ns.Ideas.build({ now = QF.now(), today = c.today, house = c.house, cut = db.opt.cut, k = db.opt.k,
    copperOK = c.copperOK, flips = led.flips, open = led.open, items = led.items, info = info, owned = owned,
    flooded = fl, hours = QF.hours(), searches = db.searches, dismissed = db.dismissed })
end

-- Tooltip
local function money(c) return GetMoneyString(c, true) end
local function ago(s)
  return s >= 2 * 86400 and math.floor(s / 86400) .. " days" or s >= 3600 and math.floor(s / 3600) .. " h" or math.floor(s / 60) .. " min"
end

TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
  if not QF.db or tt:IsForbidden() or not tt.GetItem then return end
  local name, link = tt:GetItem()
  -- tooltip data from SetItemKey (Blizzard's Browse rows) may carry no link, only the itemID
  local key = QF.keyFromLink(link) or (data and data.id and QF.idKey(data.id))
  if not key then return end
  local o, source, st = quote(key, Core.itemIDFromKey(key), (select(11, C_Item.GetItemInfo(link or data.id))))
  local lines = {}
  if o.market then
    local trend = Core.trendText(st.trend)
    lines[#lines + 1] = { "Market value (" .. source .. ")", money(o.market) .. (trend and (" " .. trend) or "") }
  end
  if st.listings then
    lines[#lines + 1] = { "Listed · sell-through", st.listings .. " · " .. math.floor(st.str * 100 + 0.5) .. "%" }
  end
  local maxBuy = o.market and Core.maxBuy(0.3, o)
  if maxBuy and maxBuy > 0 then
    lines[#lines + 1] = { "Max buy (30% return)", money(maxBuy) }
  end
  -- this name in the ledger: QF.ledger() (Mail.lua) is cached, so a tooltip never replays the log
  local led = QF.ledger and QF.ledger()
  local mine = led and led.byName[nameOf(link) or name]
  local it, sold, lot = mine and mine.item, mine and mine.flips[#mine.flips], mine and mine.open[1]
  if it then
    lines[#lines + 1] = { "Your flips", (it.profit < 0 and "|cffff4a3a" or "|cff1eff00") .. it.n .. " · "
      .. (it.profit < 0 and "-" or "+") .. money(math.abs(it.profit)) .. "|r" }
  end
  if lastBuy[key] or sold then
    lines[#lines + 1] = { "Last buy / sell", (lastBuy[key] and money(lastBuy[key]) or "-") .. " / " .. (sold and money(sold.net) or "-") }
  end
  if lot then
    lines[#lines + 1] = { "Open lots", #mine.open .. ", bought " .. ago(QF.now() - lot.buyT) .. " ago" }
  end
  local trap, why = Core.isTrap(it, st)
  if trap then lines[#lines + 1] = { "TRAP: " .. why } end
  if #lines == 0 then return end
  tt:AddLine(" ")
  tt:AddLine("QuickFlips", 1, 0.82, 0)
  for _, l in ipairs(lines) do
    if l[2] then tt:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1) else tt:AddLine(l[1], 1, 0.29, 0.23) end
  end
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
  local bases, names = {}, {} -- one GetItemInfo per item; link key -> its name in a log link
  for _, r in ipairs(db.log) do
    remember(r)
    local id = r.link and tonumber(r.link:match("item:(%d+)")) -- suffixes and their bonuses from the log, as scan rows learn them
    if id then
      local key = QF.keyFromLink(r.link)
      names[key] = nameOf(r.link) or names[key] or r.name -- a later "[]" link keeps the name already found
      if bases[id] == nil then bases[id] = C_Item.GetItemInfo(id) or false end
      if bases[id] then QF.learnSuffix(names[key], bases[id], nil, key) end
    end
  end
  for ks, key in pairs(db.keymap) do -- itemSuffix > 0: a suffix variant, so its log name needs no base name
    if names[key] and (tonumber(ks:match("^%d+:%d+:(%d+)")) or 0) > 0 then QF.learnSuffix(names[key], nil, true, key) end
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
  local learned, variant = nil, (itemKey.itemSuffix or 0) > 0
  for i = 1, n do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if r then
      local key = QF.keyFromLink(r.itemLink)
      if variant then QF.learnSuffix(nameOf(r.itemLink), nil, true, key) end -- a suffix variant's name and bonus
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
      pending[r] = true -- the post now joins the ledger replay: fixNames reports it (or names it later)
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
  QF.say("/qf opt dailyCap|itemCap|tiedCap <gold> - spending caps, 0 = off")
  QF.say("/qf opt alert|dealChat|loginSummary 1|0 - sale alert, new-deal line, login summary")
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
      QF.say("usage: /qf opt <name> <number>; /qf help lists the names")
    end
  else
    help()
  end
end
