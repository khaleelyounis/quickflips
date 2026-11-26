-- Worker A glue tests (Lua 5.1): lua5.1 tests/glue_data_scan_test.lua
-- Loads Core, Ledger, Data and Scan in TOC order into a mock WoW world. Exit code 1 on any failure.
local root = (arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\][^/\\]+%.lua$") or "."
local ADDON = root .. "/QuickFlips/"
local MINE = { ["Core.lua"] = true, ["Ledger.lua"] = true, ["Data.lua"] = true, ["Scan.lua"] = true }
local ALLOWED = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true, QuickFlips_Next = true,
  BINDING_HEADER_QUICKFLIPS = true, BINDING_NAME_QUICKFLIPS_NEXT = true }
local TAG = "|cffffd100QuickFlips|r"

local passed, failed = 0, 0
local function T(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function ok(v, msg) if not v then error(msg or "assertion failed", 2) end end

-- Mock world -----------------------------------------------------------------------------------
local ITEMS = { [7414] = 4, [3842] = 4, [9774] = 4, [12998] = 2, [2589] = 15, [118] = 0, [5500] = 15, [2000] = 4,
  [10129] = 4, [15420] = 4, [82800] = 17 }
local INV = {} -- itemID -> inventory type; none: no similar-items group

local function newWorld(db)
  local w = { time = 1795549090, hour = 13, ms = 0, frames = {}, timers = {}, printed = {}, calls = {}, rows = {}, search = {},
    owned = {}, map = 1456, loaded = {}, tooltip = {}, vendor = {}, base = {}, lvl = {} }
  local function record(name, ...) w.calls[#w.calls + 1] = { name = name, ... } end
  function w.count(name)
    local n = 0
    for _, c in ipairs(w.calls) do if c.name == name then n = n + 1 end end
    return n
  end

  local env = {}
  env.print = function(s) w.printed[#w.printed + 1] = tostring(s) end
  env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
  env.GetServerTime = function() return w.time end
  env.GetGameTime = function() return w.hour, 5 end -- realm clock (hour, minute)
  env.debugprofilestop = function() return w.ms end
  env.GetMoneyString = function(c) return tostring(c) .. "c" end
  env.SlashCmdList = {}
  env.Enum = { ItemClass = { Consumable = 0, Weapon = 2, Armor = 4, Recipe = 9, Miscellaneous = 15, Battlepet = 17 },
    TooltipDataType = { Item = 0 } }
  env.TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) w.tooltip[#w.tooltip + 1] = { kind = kind, fn = fn } end }
  env.C_Timer = { After = function(sec, fn) w.timers[#w.timers + 1] = { at = w.time + sec, fn = fn } end }
  env.C_Map = { GetBestMapForUnit = function() return w.map end }
  env.C_Item = {
    GetItemInfoInstant = function(id) if ITEMS[id] then return id, "", "", "", 0, ITEMS[id], 0 end end,
    GetItemInventoryTypeByID = function(id) record("GetItemInventoryTypeByID", id); return INV[id] end,
    GetItemQualityByID = function() return 2 end,
    RequestLoadItemDataByID = function(id) record("RequestLoadItemDataByID", id); w.loaded[id] = true end,
    GetItemInfo = function(link)
      local id = type(link) == "number" and link or tonumber(link:match("item:(%d+)"))
      record("GetItemInfo", id)
      local l = w.lvl[id] or { 1, 1 } -- item level, required level
      if w.vendor[id] or w.base[id] then return w.base[id] or "n", link, 2, l[1], l[2], "", "", 1, "", 0, w.vendor[id] end
    end,
  }
  env.C_AuctionHouse = {
    ReplicateItems = function() record("ReplicateItems") end,
    GetNumReplicateItems = function() return #w.rows end,
    GetReplicateItemInfo = function(i)
      w.ms = w.ms + 1 -- each row costs 1 ms of frame time
      local r = w.rows[i + 1]
      if r.missing and not (r.loads and w.loaded[r.id]) then
        return "", nil, r.count, -1, nil, 1, nil, 0, 0, r.buyout, 0, nil, nil, nil, nil, 0, r.id, false
      end
      return r.name or "x", nil, r.count, r.q, nil, r.level or 1, nil, 0, 0, r.buyout, 0, nil, nil, nil, nil, 0, r.id, true
    end,
    GetReplicateItemLink = function(i) return w.rows[i + 1].link end,
    GetReplicateItemTimeLeft = function(i) return w.rows[i + 1].left end,
    GetNumItemSearchResults = function() return #w.search end,
    GetItemSearchResultInfo = function(_, i) return w.search[i] end,
    GetOwnedAuctions = function() return w.owned end,
    SupportsCopperValues = function() return true end,
    IsThrottledMessageSystemReady = function() return true end,
  }
  env.CreateFrame = function()
    local f = { scripts = {}, events = {} }
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:GetScript(k) return self.scripts[k] end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:UnregisterEvent(e) self.events[e] = nil end
    function f:IsEventRegistered(e) return self.events[e] == true end
    w.frames[#w.frames + 1] = f
    return f
  end

  function w.fire(event, ...)
    for _, f in ipairs(w.frames) do
      if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
  end
  function w.registered(event)
    for _, f in ipairs(w.frames) do if f.events[event] then return true end end
    return false
  end
  -- one frame: every OnUpdate script once; returns how many ran
  function w.tick()
    local n = 0
    for _, f in ipairs(w.frames) do
      local u = f.scripts.OnUpdate
      if u then n = n + 1; u(f, 0.016) end
    end
    return n
  end
  function w.advance(sec)
    w.time = w.time + sec
    local due, keep = {}, {}
    for _, t in ipairs(w.timers) do if t.at <= w.time then due[#due + 1] = t else keep[#keep + 1] = t end end
    w.timers = keep
    for _, t in ipairs(due) do t.fn() end
  end
  function w.said(text)
    for _, p in ipairs(w.printed) do if p:find(text, 1, true) then return p end end
  end

  w.env = setmetatable(env, {
    __index = _G,
    __newindex = function(t, k, v)
      if not ALLOWED[k] then error("global write '" .. tostring(k) .. "'", 2) end
      rawset(t, k, v)
    end,
  })
  rawset(env, "QuickFlipsDB", db)

  local ns, loadedFiles = {}, {}
  for line in io.lines(ADDON .. "QuickFlips.toc") do
    local f = line:match("^%s*([%w_]+%.lua)%s*$")
    if f and MINE[f] then
      local chunk = assert(loadfile(ADDON .. f))
      setfenv(chunk, w.env)
      chunk("QuickFlips", ns)
      loadedFiles[#loadedFiles + 1] = f
    end
  end
  w.files, w.ns, w.QF, w.Core = table.concat(loadedFiles, ","), ns, ns.QF, ns.Core
  return w
end

-- a WoW-style item link
local function link(id, name, bonus)
  return "|cnIQ2:|Hitem:" .. id .. "::::::::1:1491:::" .. (bonus and ("1:" .. bonus) or "") .. "::::::|h[" .. name .. "]|h|r"
end

local function fillers()
  local t = {}
  for i = 1, 30 do
    t[i] = { id = 2000, q = 2, count = 1, buyout = 1000 + i * 10, left = (i % 4) + 1, link = link(2000, "Filler") }
  end
  return t
end

local function scanRows()
  local rows = {
    { id = 7414, q = 2, count = 1, buyout = 9000, left = 4, link = link(7414, "Infiltrator Pants of the Eagle", 12718) },
    { id = 7414, q = 2, count = 1, buyout = 12000, left = 3, link = link(7414, "Infiltrator Pants of the Monkey", 12721) },
    { id = 3842, q = 2, count = 1, buyout = 3798, left = 3, link = link(3842, "Green Iron Leggings") },
    { id = 9774, q = 2, count = 1, buyout = 7998, left = 3, link = link(9774, "Late Loader"), missing = true, loads = true },
    { id = 12998, q = 2, count = 1, buyout = 45000, left = 3, missing = true },
    { id = 12998, q = 2, count = 1, buyout = 46000, left = 3, missing = true },
    { id = 2589, q = 1, count = 1, buyout = 500, left = 3, link = link(2589, "Linen Cloth") },
    { id = 118, q = 2, count = 1, buyout = 500, left = 3, link = link(118, "Potion") },
    { id = 3842, q = 2, count = 1, buyout = 0, left = 3, link = link(3842, "Green Iron Leggings") },
    { id = 3842, q = 2, count = 1, buyout = 4000, left = 2, link = link(3842, "Green Iron Leggings") },
    { id = 3842, q = 2, count = 1, buyout = 4000, left = 2, link = link(3842, "Green Iron Leggings") },
    { id = 5500, q = 2, count = 5, buyout = 5001, left = 4, link = link(5500, "Misc Stack") },
  }
  for _, r in ipairs(fillers()) do rows[#rows + 1] = r end
  return rows
end

-- drive a started scan to the end; returns the most ms any single frame spent
local function runScan(w)
  w.fire("REPLICATE_ITEM_LIST_UPDATE")
  local worst, ticks = 0, 0
  for _ = 1, 2000 do
    if not w.QF.scanState().running then return worst, ticks end
    local before = w.ms
    if w.tick() == 0 then w.advance(3) else ticks = ticks + 1 end
    if w.ms - before > worst then worst = w.ms - before end
  end
  error("scan did not finish")
end

local function point(w, key)
  local pts = w.Core.decode(w.QF.db.h.F[key])
  return pts[#pts]
end

local function allTagged(w)
  for _, p in ipairs(w.printed) do
    if p:sub(1, #TAG) ~= TAG then return false, p end
  end
  return true
end

-- Data.lua ---------------------------------------------------------------------------------------
local A = newWorld(nil)
local readyCalls, ahCalls = 0, {}
table.insert(A.QF.onReady, function() readyCalls = readyCalls + 1 end)
A.QF.onAH(function(open) ahCalls[#ahCalls + 1] = open end)

T("loads only worker A files in TOC order", function()
  eq(A.files, "Core.lua,Ledger.lua,Data.lua,Scan.lua", "files")
end)

T("defaults are applied on ADDON_LOADED for our addon only", function()
  A.fire("ADDON_LOADED", "SomethingElse")
  eq(A.QF.db, nil, "db before our ADDON_LOADED")
  A.fire("ADDON_LOADED", "QuickFlips")
  local db = A.QF.db
  eq(db, A.env.QuickFlipsDB, "QF.db is QuickFlipsDB")
  eq(db.v, 1); eq(db.lastScan, 0); eq(db.house, "auto")
  eq(db.opt.cut.F, 0.05); eq(db.opt.cut.G, 0.15); eq(db.opt.k[3], 0.60); eq(db.opt.keepDays, 14)
  eq(db.opt.minDays, nil, "retired"); eq(db.opt.defaultMaxPct, 0.6); eq(db.opt.defaultMinProfit, 10000); eq(db.opt.sound, true)
  ok(db.h.F and db.h.G and db.sold.F and db.sold.G and db.keymap and db.log and db.searches, "tables")
  eq(next(db.items), nil, "items"); eq(next(db.sfxId), nil, "sfxId"); eq(db.lvlCheck, nil, "lvlCheck stays nil until a scan")
  eq(readyCalls, 1, "onReady fired once")
  eq(A.registered("ADDON_LOADED"), false, "ADDON_LOADED unregistered")
end)

T("defaults fill missing keys only, and old history is pruned", function()
  local today = math.floor(1795549090 / 86400)
  local fresh = today .. ":100:100:1:0:0:0:0"
  local db = { house = "G", opt = { minDays = 5, defaultMaxPct = 0.5 }, h = { F = { old = "1:1:1:1:0:0:0:0", fresh = fresh } } }
  local B = newWorld(db)
  B.fire("ADDON_LOADED", "QuickFlips")
  eq(B.QF.db, db, "same table")
  eq(db.house, "G"); eq(db.opt.defaultMaxPct, 0.5); eq(db.opt.keepDays, 14); eq(db.opt.cut.F, 0.05)
  eq(db.opt.minDays, nil, "the retired option is dropped from an old saved file")
  eq(db.h.F.old, nil, "old key pruned"); eq(db.h.F.fresh, fresh, "fresh key kept"); ok(db.h.G, "h.G added")
  eq(db.pruned, today, "prune day saved")
  db.h.F.old = "1:1:1:1:0:0:0:0"
  newWorld(db).fire("ADDON_LOADED", "QuickFlips")
  eq(db.h.F.old, "1:1:1:1:0:0:0:0", "a /reload the same day does not prune again")
  local C = newWorld(db)
  C.time = C.time + 86400
  C.fire("ADDON_LOADED", "QuickFlips")
  eq(db.h.F.old, nil, "pruned again the next day")
end)

T("house detection and cut", function()
  A.map = 1456; eq(A.QF.house(), "F"); eq(A.QF.cut(), 0.05)
  A.map = 1446; eq(A.QF.house(), "G"); eq(A.QF.cut(), 0.15)
  A.map = 1434; eq(A.QF.house(), "G")
  A.map = 1452; eq(A.QF.house(), "G")
  A.map = nil; eq(A.QF.house(), "F", "unknown map")
  A.QF.db.house = "F"; A.map = 1446; eq(A.QF.house(), "F", "override")
  A.QF.db.house = "auto"; A.map = 1456
  eq(A.QF.today(), math.floor(A.time / 86400)); eq(A.QF.now(), A.time)
  eq(A.QF.idKey(15420), "15420"); eq(A.QF.keyFromLink(link(7414, "X", 12718)), "7414:b12718")
end)

T("QF.market: fair value, evidence word, weight and the itemID's history, whatever the link key", function()
  local today = A.QF.today()
  A.QF.db.h.F["15420"] = A.Core.encode({
    { d = today - 2, min = 3000, med = 3500, n = 4, s = 0, early = 1, late = 0, new = 0 },
    { d = today - 1, min = 2000, med = 2500, n = 4, s = 0, early = 1, late = 1, new = 0 },
    { d = today, min = 4000, med = 4500, n = 5, s = 0, early = 0, late = 0, new = 1 },
  })
  local v, ev, w, hist = A.QF.market("15420:s1017", 15420)
  eq(v, 3500, "the median of the daily medians"); eq(ev, "Thin", "5 listings"); eq(w, 5); eq(hist, A.QF.db.h.F["15420"])
  eq((A.QF.market("15420:s1017")), 3500, "the itemID from the key itself")
  eq(select(3, A.QF.market("15420:b9", 15420, nil, 4000)), 4, "judging a listing at the newest minimum: that listing left out")
  A.QF.db.sold.F["15420"] = "100,200,300"
  v, ev, w = A.QF.market("15420", 15420)
  eq(v, 3500, "scan sales under half the listing value are snipes, dropped"); eq(w, 5)
  A.QF.db.sold.F["15420"] = "3000,3200,3400"
  v, ev, w = A.QF.market("15420", 15420)
  eq(w, 14, "3 sales x 3 + 5"); eq(ev, "Some"); eq(v, 3300, "(9 x 3200 + 5 x 3500) / 14, whole silver")
  A.QF.db.sold.F["15420:s1017"] = "100000,100000,100000" -- link keys never feed sales
  eq((A.QF.market("15420:s1017", 15420)), 3300, "only the plain itemID key")
  A.QF.db.sold.F["15420"], A.QF.db.sold.F["15420:s1017"] = nil, nil
end)

T("QF.verdict: the 8 h deposit and one lost relist at 50% sell-through; vendor flips; QF.deposit", function()
  local QF, Core = A.QF, A.Core
  local f = QF.fair("15420", 15420, nil, 1000)
  eq(f.v, 3500)
  local dep = QF.deposit(5598, 2)
  eq(dep, 1119, "8 h: 20% of the vendor price"); eq(QF.deposit(5598, 1), 279, "2 h"); eq(QF.deposit(5598, 3), 3358, "24 h")
  local v = QF.verdict(1000, f, QF.defaultRule(), nil, 5598)
  local lost = math.floor(dep * (1 / f.st.str - 1) + 0.5)
  eq(v.profit, math.floor(3500 * 0.95) - lost - 1000, "fair less the cut, the lost deposit and the price")
  eq(v.pct, 29); eq(v.band, "Very low"); eq(v.star, nil); eq(v.why, "profit", "under the default 10000 minimum")
  local flip = QF.verdict(1000, f, { maxPct = 0, minProfit = 0, minEv = "Some", vendor = true }, nil, 1500)
  eq(flip.star, "full"); eq(flip.flipProfit, 500, "a vendor flip with the search's vendor rule")
  eq(QF.verdict(1000, f, QF.defaultRule(), nil, 1500).star, nil, "the default rule has vendor flips off")
  local r = QF.ruleOf({ maxPct = 0.7, minProfit = 10000, vendor = true })
  eq(r.maxPct .. "|" .. r.minProfit .. "|" .. r.minEv .. "|" .. tostring(r.vendor), "0.7|10000|Some|true", "a search's rule")
  local d = QF.defaultRule()
  eq(d.maxPct .. "|" .. d.minProfit .. "|" .. d.minEv .. "|" .. tostring(d.vendor), "0.6|10000|Some|false", "the default rule")
end)

local KNIGHT = "|cnIQ2:|Hitem:10129::::::::1:1491::1:1:12755:1:28:5252:::::|h[Name of the Knight]|h|r"
local IK = { itemID = 10129, itemLevel = 30, itemSuffix = 14333, battlePetSpeciesID = 0 }

T("item search fills the auction cache and the keymap", function()
  A.fire("AUCTION_HOUSE_SHOW")
  eq(A.QF.ahOpen, true); eq(ahCalls[#ahCalls], true, "onAH(true)")
  A.search = {
    { auctionID = 101, itemLink = KNIGHT, buyoutAmount = 5000, quantity = 1, itemKey = IK },
    { auctionID = 102, itemLink = KNIGHT, buyoutAmount = 6000, quantity = 1, itemKey = IK },
  }
  A.fire("ITEM_SEARCH_RESULTS_UPDATED", IK)
  local c = A.QF.auctionCache[101]
  ok(c, "cached"); eq(c.buyout, 5000); eq(c.key, "10129:b12755"); eq(c.link, KNIGHT); eq(c.qty, 1); eq(c.itemKey, IK)
  eq(A.QF.db.keymap["10129:30:14333:0"], "10129:b12755", "keymap")
end)

T("buy capture: PURCHASE_COMPLETED logs from the cache, AUCTION_CANCELED is ignored", function()
  local n = #A.QF.db.log
  A.fire("AUCTION_CANCELED", 101)
  eq(#A.QF.db.log, n, "cancel ignored")
  A.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 999)
  eq(#A.QF.db.log, n, "unknown auction ignored")
  A.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 101)
  eq(#A.QF.db.log, n + 1, "logged")
  local e = A.QF.db.log[#A.QF.db.log]
  eq(e.e, "buy"); eq(e.id, 101); eq(e.amt, 5000); eq(e.name, "Name of the Knight"); eq(e.key, "10129:b12755")
  eq(e.link, KNIGHT); eq(e.house, "F"); eq(e.t, A.time)
  A.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 101)
  eq(#A.QF.db.log, n + 1, "no double log")
end)

T("rows Blizzard's list loads on scroll (ITEM_SEARCH_RESULTS_ADDED) are captured too", function()
  A.search[#A.search + 1] = { auctionID = 103, itemLink = link(3842, "Green Iron Leggings"), buyoutAmount = 6500, quantity = 1, itemKey = IK }
  A.fire("ITEM_SEARCH_RESULTS_ADDED", IK)
  local n = #A.QF.db.log
  A.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 103)
  eq(#A.QF.db.log, n + 1, "logged")
  eq(A.QF.db.log[n + 1].amt, 6500); eq(A.QF.db.log[n + 1].key, "3842")
end)

T("post with pendingPost, and a Blizzard-UI post filled from OWNED_AUCTIONS_UPDATED", function()
  A.QF.pendingPost = { link = KNIGHT, key = "10129:b12755", name = "Name of the Knight", amt = 7000, dep = 279, dur = 1 }
  A.fire("AUCTION_HOUSE_AUCTION_CREATED", 201)
  local e = A.QF.db.log[#A.QF.db.log]
  eq(e.e, "post"); eq(e.id, 201); eq(e.amt, 7000); eq(e.dep, 279); eq(e.key, "10129:b12755"); eq(e.dur, 1)
  eq(A.QF.pendingPost, nil, "pendingPost cleared")
  A.fire("AUCTION_HOUSE_AUCTION_CREATED", 202)
  e = A.QF.db.log[#A.QF.db.log]
  eq(e.e, "post"); eq(e.id, 202); eq(e.link, nil); eq(e.amt, nil)
  A.owned = { { auctionID = 300, itemLink = link(3842, "Other"), buyoutAmount = 1 },
    { auctionID = 202, itemLink = link(3842, "Green Iron Leggings"), buyoutAmount = 8000 } }
  A.fire("OWNED_AUCTIONS_UPDATED")
  eq(e.link, link(3842, "Green Iron Leggings")); eq(e.key, "3842"); eq(e.name, "Green Iron Leggings"); eq(e.amt, 8000)
  eq(e.dep, nil, "no deposit when the time left is unknown"); eq(e.qty, nil, "no quantity given")
  A.fire("AUCTION_HOUSE_AUCTION_CREATED", 203) -- stays unfilled for the reload test
end)

local function tooltipLines(w, lnk, forbidden, data)
  local tt = { lines = {} }
  function tt:IsForbidden() return forbidden end
  function tt:GetItem() return "n", lnk end
  function tt:AddLine(s) self.lines[#self.lines + 1] = s end
  function tt:AddDoubleLine(l, r) self.lines[#self.lines + 1] = l .. "=" .. r end
  for _, h in ipairs(w.tooltip) do
    if h.kind == w.env.Enum.TooltipDataType.Item then h.fn(tt, data or {}) end
  end
  return table.concat(tt.lines, "\n")
end

T("tooltip block: fair value, based on, listed, good buy up to, last buy; nothing when unknown or forbidden", function()
  local s = tooltipLines(A, KNIGHT)
  ok(s:find("Last buy / sell=5000c / -", 1, true), "last buy: " .. s)
  ok(s:find("QuickFlips", 1, true), "header")
  eq(s:find("Fair value", 1, true), nil, "no fair value for the knight")
  local sfx = "|cnIQ2:|Hitem:15420:0:0:0:0:0:1017:12345:30:0:0:0:0|h[Thing of the Owl]|h|r"
  s = tooltipLines(A, sfx)
  ok(s:find("Fair value=3500c · Thin 0%", 1, true), "fair value, evidence and the trend: " .. s)
  ok(s:find("Based on=5 listings at your last scan", 1, true), "based on: " .. s)
  ok(s:find("Listed · sell-through=5 · 60%", 1, true), "listed: " .. s)
  eq(s:find("Good buy up to", 1, true), nil, "no price passes the default 10000 minimum on 3500c")
  eq(s:find("Market value", 1, true), nil, "the old line is gone"); eq(s:find("Max buy", 1, true), nil, "and Max buy")
  local today = A.QF.today()
  local h = A.QF.db.h.F["15420"]
  A.QF.db.h.F["15420"] = A.Core.encode({ { d = today, min = 90000, med = 100000, n = 12, s = 0, early = 0, late = 0, new = 0 } })
  s = tooltipLines(A, sfx)
  ok(s:find("Fair value=100000c · Some", 1, true), s)
  -- the default rule (60%, 10000): min(60000, 95000 - 1 lost deposit - 10000), whole silver
  ok(s:find("Good buy up to=60000c", 1, true), "good buy up to: " .. s)
  A.QF.db.h.F["15420"] = h
  eq(tooltipLines(A, link(999, "Nothing")), "", "unknown item adds nothing")
  eq(tooltipLines(A, nil), "", "nil link")
  ok(tooltipLines(A, nil, false, { id = 15420 }):find("Fair value=3500c", 1, true), "no link (Browse row): itemID from the data")
  eq(tooltipLines(A, sfx, true), "", "forbidden")
end)

T("auction cache is capped and wiped when the AH closes", function()
  A.search = {}
  for i = 1, 3000 do A.search[i] = { auctionID = 10000 + i, itemLink = KNIGHT, buyoutAmount = 1, quantity = 1, itemKey = IK } end
  A.fire("ITEM_SEARCH_RESULTS_UPDATED", IK)
  for i = 1, 3000 do A.search[i] = { auctionID = 20000 + i, itemLink = KNIGHT, buyoutAmount = 1, quantity = 1, itemKey = IK } end
  A.fire("ITEM_SEARCH_RESULTS_UPDATED", IK)
  local n = 0
  for _ in pairs(A.QF.auctionCache) do n = n + 1 end
  ok(n <= 5000, "capped: " .. n); ok(A.QF.auctionCache[23000], "newest search kept")
  A.fire("AUCTION_HOUSE_CLOSED")
  eq(A.QF.ahOpen, false); eq(next(A.QF.auctionCache), nil, "wiped"); eq(ahCalls[#ahCalls], false, "onAH(false)")
end)

T("slash command", function()
  local slash = A.env.SlashCmdList.QUICKFLIPS
  eq(A.env.SLASH_QUICKFLIPS1, "/qf")
  slash("house g"); eq(A.QF.db.house, "G")
  slash("house auto"); eq(A.QF.db.house, "auto")
  slash("house x"); eq(A.QF.db.house, "auto", "bad house")
  slash("opt minDays 4"); eq(A.QF.db.opt.minDays, nil, "minDays is retired"); ok(A.said("usage: /qf opt"), "usage")
  slash("opt defaultMinProfit 25000"); eq(A.QF.db.opt.defaultMinProfit, 25000)
  slash("opt keepDays 0"); eq(A.QF.db.opt.keepDays, 14, "keepDays 0 refused")
  slash("opt cut 3"); eq(A.QF.db.opt.cut.F, 0.05, "not a top-level numeric option")
  slash("opt defaultMinProfit x"); eq(A.QF.db.opt.defaultMinProfit, 25000, "not a number")
  A.QF.db.opt.defaultMinProfit = 10000
  local toggled = 0
  slash(""); ok(A.said("panel is not loaded"), "no panel yet")
  A.QF.togglePanel = function() toggled = toggled + 1 end
  slash(""); eq(toggled, 1, "toggle")
  A.printed = {}
  slash("stats"); ok(A.said("log events"), "stats"); ok(A.said("last scan: never"), "never scanned")
  ok(A.said("items: 0 known (about 0.0 KB)"), "items line"); ok(A.said("level check: no scan yet"), "level check line")
  slash("help"); ok(A.said("/qf scan"), "help"); eq(A.said("minDays"), nil, "minDays left the help")
  slash("scan"); ok(A.said("open the Auction House"), "scan via slash refused while closed")
  local good, bad = allTagged(A); ok(good, "untagged message: " .. tostring(bad))
end)

T("reload rebuilds the last-buy cache and unfilled posts from the log", function()
  local A2 = newWorld(A.QF.db)
  A2.fire("ADDON_LOADED", "QuickFlips")
  ok(tooltipLines(A2, KNIGHT):find("Last buy / sell=5000c / -", 1, true), "last buy after reload")
  A2.owned = { { auctionID = 203, itemLink = KNIGHT, buyoutAmount = 9100 } }
  A2.fire("OWNED_AUCTIONS_UPDATED")
  local e = A2.QF.db.log[#A2.QF.db.log]
  eq(e.id, 203); eq(e.amt, 9100); eq(e.key, "10129:b12755")
end)

-- Scan.lua --------------------------------------------------------------------------------------
local S = newWorld(nil)
S.fire("ADDON_LOADED", "QuickFlips")
local doneCalls = 0
S.QF.onScanDone(function() doneCalls = doneCalls + 1 end)
S.rows = scanRows()

T("scan refuses while the AH is closed", function()
  S.QF.startScan()
  eq(S.count("ReplicateItems"), 0); ok(S.said("open the Auction House"), "message")
  eq(S.QF.db.lastScan, 0, "cooldown untouched")
end)

T("scan starts once and refuses while running", function()
  S.fire("AUCTION_HOUSE_SHOW")
  S.QF.startScan()
  eq(S.count("ReplicateItems"), 1, "one ReplicateItems")
  eq(S.QF.db.lastScan, S.time, "lastScan saved at call time")
  ok(S.registered("REPLICATE_ITEM_LIST_UPDATE"), "event registered")
  ok(S.said("Scanning"), "scanning message")
  eq(S.QF.scanState().running, true)
  S.QF.startScan()
  eq(S.count("ReplicateItems"), 1, "still one"); ok(S.said("already running"), "running message")
end)

T("scan is time-sliced, retries missing rows and commits link and itemID keys", function()
  local worst, ticks = runScan(S)
  ok(worst <= 5, "a frame spent " .. worst .. " ms"); ok(ticks >= 9, "only " .. ticks .. " frames")
  eq(S.registered("REPLICATE_ITEM_LIST_UPDATE"), false, "unregistered after first update")
  eq(S.count("RequestLoadItemDataByID"), 2, "one request per missing itemID")
  ok(S.said("Scan done: 37 listings, 6 items, 2 skipped"), "done message: " .. tostring(S.printed[#S.printed]))
  eq(S.QF.scanSkipped, 2); eq(doneCalls, 1, "onScanDone")
  local p = point(S, "7414:b12718"); eq(p.min, 9000); eq(p.n, 1); eq(p.s, 0); eq(p.new, 0)
  p = point(S, "7414"); eq(p.min, 9000); eq(p.med, 10500); eq(p.n, 2)
  p = point(S, "3842"); eq(p.min, 3798); eq(p.med, 4000); eq(p.n, 3)
  p = point(S, "5500"); eq(p.min, 1000, "unit price of a stack")
  p = point(S, "9774"); eq(p.min, 7998, "retried row committed")
  p = point(S, "2000"); eq(p.n, 30); eq(p.min, 1010)
  eq(S.QF.db.h.F["12998"], nil, "rows still missing data dropped")
  eq(S.QF.db.h.F["2589"], nil, "quality 1 dropped"); eq(S.QF.db.h.F["118"], nil, "consumable dropped")
  local fps = S.QF.prevScan.fps["3842"]
  ok(fps["3842||4000|1#1"] and fps["3842||4000|1#2"], "identical listings told apart")
  eq(S.QF.scanState().running, false); eq(S.tick(), 0, "no OnUpdate left")
end)

T("scan refuses within 900 s, also after a reload with the same db", function()
  S.time = S.QF.db.lastScan + 60
  S.QF.startScan()
  eq(S.count("ReplicateItems"), 1); ok(S.said("next full scan in 14:00"), "remaining time")
  eq(S.QF.scanState().nextIn, 840)
  local R = newWorld(S.QF.db)
  R.time = S.time + 100
  R.fire("ADDON_LOADED", "QuickFlips")
  R.fire("AUCTION_HOUSE_SHOW")
  R.QF.startScan()
  eq(R.count("ReplicateItems"), 0, "refused after reload"); ok(R.said("next full scan in 12:20"), "remaining after reload")
end)

T("a second scan within 30 min feeds the diff into history and sold", function()
  S.advance(900 - 60 + 1)
  local rows = scanRows()
  table.remove(rows, 1)                 -- 7414:b12718 vanished with time left: early, 9000
  for i = #rows, 1, -1 do
    local r = rows[i]
    if r.id == 2000 and (r.buyout == 1040 or r.buyout == 1020) then table.remove(rows, i) end -- late (left 1), early (left 3)
  end
  rows[#rows + 1] = { id = 2000, q = 2, count = 1, buyout = 5000, left = 4, link = link(2000, "Filler") }
  S.rows = rows
  S.QF.startScan()
  eq(S.count("ReplicateItems"), 2, "one per startScan")
  runScan(S)
  eq(S.QF.db.sold.F["7414:b12718"], "9000", "sold out key feeds sold")
  eq(S.QF.db.sold.F["2000"], "1020", "early price")
  local p = point(S, "2000")
  eq(p.early, 1); eq(p.late, 1); eq(p.new, 1); eq(p.n, 29)
  p = point(S, "7414:b12718"); eq(p.n, 1, "vanished key history untouched")
  p = point(S, "3842"); eq(p.early + p.late + p.new, 0, "unchanged key")
  eq(#S.Core.decode(S.QF.db.h.F["2000"]), 1, "same day merged")
end)

T("no diff when the previous scan is older than 30 min", function()
  S.advance(1801)
  S.rows ={ { id = 2000, q = 2, count = 1, buyout = 7777, left = 4, link = link(2000, "Filler") } }
  local before = point(S, "2000")
  S.QF.startScan()
  runScan(S)
  local p = point(S, "2000")
  eq(p.new, before.new, "no new counted"); eq(p.early, before.early, "no early counted")
end)

T("no data within 60 s fails the scan and keeps the cooldown", function()
  S.advance(901)
  S.QF.startScan()
  local started = S.QF.db.lastScan
  S.advance(59)
  eq(S.QF.scanState().running, true, "still waiting at 59 s")
  S.advance(1)
  eq(S.QF.scanState().running, false); ok(S.said("scan failed"), "failure message")
  eq(S.registered("REPLICATE_ITEM_LIST_UPDATE"), false, "unregistered")
  eq(S.QF.db.lastScan, started, "cooldown stays spent")
end)

T("closing the AH aborts a scan mid-pass and during the retry wait", function()
  S.rows = scanRows()
  S.advance(901)
  S.QF.startScan()
  S.fire("REPLICATE_ITEM_LIST_UPDATE")
  S.tick()
  local before = S.QF.db.h.F["7414"]
  S.fire("AUCTION_HOUSE_CLOSED")
  ok(S.said("scan aborted"), "abort message"); eq(S.QF.scanState().running, false); eq(S.tick(), 0, "OnUpdate cleared")
  eq(S.QF.db.h.F["7414"], before, "nothing committed")
  S.fire("AUCTION_HOUSE_SHOW")
  S.advance(901)
  S.QF.startScan()
  S.fire("REPLICATE_ITEM_LIST_UPDATE")
  while S.tick() > 0 do end            -- main pass done, now waiting 3 s for the retry pass
  eq(S.QF.scanState().running, true, "in retry wait")
  S.printed = {}
  S.fire("AUCTION_HOUSE_CLOSED")
  ok(S.said("scan aborted"), "abort in retry wait")
  S.advance(3)
  eq(S.tick(), 0, "retry timer does not restart a dead scan")
  S.QF.startScan()
  eq(S.count("ReplicateItems"), 6, "exactly one ReplicateItems per started scan")
  local good, bad = allTagged(S); ok(good, "untagged message: " .. tostring(bad))
end)

T("rows without item data, or an empty list, never look sold or new", function()
  local U = newWorld(nil)
  U.fire("ADDON_LOADED", "QuickFlips")
  U.fire("AUCTION_HOUSE_SHOW")
  U.rows = scanRows()
  U.QF.startScan(); runScan(U)
  U.advance(901)
  local rows = scanRows() -- the same listings, but 7414 and 3842 have no item data this time
  for _, r in ipairs(rows) do if r.id == 7414 or r.id == 3842 then r.missing = true end end
  U.rows = rows
  U.QF.startScan(); runScan(U)
  eq(U.QF.db.sold.F["7414:b12718"], nil, "unread listing is not a sale")
  eq(U.QF.db.sold.F["3842"], nil, "unread listings are not sales")
  local p = point(U, "2000"); eq(p.early + p.late + p.new, 0, "keys read in both scans still diff (unchanged)")
  U.advance(901)
  U.rows = scanRows() -- readable again: they must not count as new either
  U.QF.startScan(); runScan(U)
  eq(point(U, "3842").new, 0, "re-read listings are not new")
  U.advance(901)
  local prev = U.QF.prevScan
  U.rows = {}
  U.QF.startScan()
  U.fire("REPLICATE_ITEM_LIST_UPDATE")
  eq(U.QF.scanState().running, true, "an empty list is not taken as the scan")
  U.advance(60)
  ok(U.said("scan failed"), "then the scan fails"); eq(U.QF.prevScan, prev, "diff base kept")
  eq(next(U.QF.db.sold.F), nil, "nothing booked as sold")
  U.advance(1800)
  eq(U.QF.prevScan, nil, "fingerprints freed once too old to diff")
end)

-- Phase 4: hour activity, scan deals, flooded markets ---------------------------------------------
-- Every C_* call plus the clock reads the addon makes, by name, in call order (runScan's own
-- scanState checks are left out).
local function apiLog(w)
  local log, quiet = {}, false
  local function wrap(name, fn) return function(...) if not quiet then log[#log + 1] = name end return fn(...) end end
  for _, nsName in ipairs({ "C_AuctionHouse", "C_Item", "C_Map", "C_Timer" }) do
    local t = w.env[nsName]
    for k, fn in pairs(t) do t[k] = wrap(nsName .. "." .. k, fn) end
  end
  for _, g in ipairs({ "GetServerTime", "GetGameTime" }) do rawset(w.env, g, wrap(g, rawget(w.env, g))) end
  local state = w.QF.scanState
  w.QF.scanState = function() quiet = true; local r = state(); quiet = false; return r end
  return log
end
local function tally(log, from, to)
  local n = {}
  for i = from or 1, to or #log do n[log[i]] = (n[log[i]] or 0) + 1 end
  return n
end
local function named(rows)
  for _, r in ipairs(rows) do r.name = r.link and r.link:match("%[(.-)%]") end
  return rows
end
local PET = { id = 82800, q = 3, count = 1, buyout = 5000, left = 4, name = "Pet",
  link = "|cff0070dd|Hbattlepet:1234:25:3:1200:300:300:0000000000000000|h[Pet]|h|r" }

local H = newWorld(nil)
H.fire("ADDON_LOADED", "QuickFlips")
local HT = math.floor(H.time / 86400)
local function earlier(n, min, count)
  local p = {}
  for i = n, 1, -1 do p[#p + 1] = { d = HT - i, min = min, med = min, n = count, s = 0, early = 0, late = 0, new = 0 } end
  return H.Core.encode(p)
end

-- scanRows plus six listings each at the going price: the own-prices layer counts (6+ listings left), so the
-- cheap rows have a fair value with Some evidence. The extras stay in every later scan of these tests.
local function dealRows()
  local rows = named(scanRows())
  for _ = 1, 6 do
    rows[#rows + 1] = { id = 7414, q = 2, count = 1, buyout = 90000, left = 4, link = link(7414, "Infiltrator Pants of the Eagle", 12718) }
    rows[#rows + 1] = { id = 3842, q = 2, count = 1, buyout = 40000, left = 4, link = link(3842, "Green Iron Leggings") }
    rows[#rows + 1] = { id = 5500, q = 2, count = 5, buyout = 250000, left = 4, link = link(5500, "Misc Stack") }
  end
  return named(rows)
end

T("scan deals: link keys passing the default rule, top by profit, names, vendor and fair value from data already read", function()
  local db = H.QF.db
  eq(db.scanDeals, nil, "nil until a scan"); eq(db.flooded, nil)
  eq(type(db.hours.F), "table", "hours default"); eq(type(db.hours.G), "table")
  -- as many listings before as now (no flood) for 3842 and 5500; the fillers 30 now over 10 before
  db.h.F["3842"], db.h.F["5500"], db.h.F["2000"] = earlier(3, 40000, 9), earlier(3, 50000, 7), earlier(3, 1000, 10)
  db.h.F["7414"] = earlier(3, 90000, 2) -- the itemID key: every suffix variant's own prices
  db.hours.F[HT - 14] = { m = H.Core.hourAdd(nil, 3, 30, 1) }
  db.hours.F[HT - 13] = { m = H.Core.hourAdd(nil, 2, 30, 1), [4] = H.Core.hourAdd(nil, 2, 6, 3) }
  H.vendor[3842], H.base[3842] = 500, "Green Iron Leggings"
  H.fire("AUCTION_HOUSE_SHOW")
  H.rows = dealRows()
  H.QF.startScan(); runScan(H)
  local sd = db.scanDeals
  local keys = {}
  for i, x in ipairs(sd.list) do keys[i] = x.key end
  eq(sd.t, db.lastScan); eq(sd.house, "F")
  eq(table.concat(keys, ","), "7414:b12718,7414:b12721,5500,3842", "link keys only, by profit (not by price)")
  local v = sd.list[1]
  eq(v.name, "Infiltrator Pants of the Eagle"); eq(v.price, 9000); eq(v.market, 90000, "the itemID's fair value")
  eq(v.source, "Some")
  eq(v.profit, 85500 - 1 - 9000, "one lost 8 h deposit (1c: no vendor price)")
  local d = sd.list[4]
  eq(d.name, "Green Iron Leggings"); eq(d.quality, 2); eq(d.link, link(3842, "Green Iron Leggings"))
  eq(d.price, 3798); eq(d.market, 40000, "median of the daily medians, 3 earlier days and today"); eq(d.source, "Some")
  eq(d.profit, 38000 - 100 - 3798, "one lost 8 h deposit from the vendor price read with the base name")
  eq(sd.list[3].price, 1000, "unit price of a stack"); eq(sd.list[3].profit, 47500 - 1 - 1000)
  local fl = db.flooded
  eq(fl.t, db.lastScan); eq(fl.house, "F"); eq(#fl.list, 1)
  eq(fl.list[1].key, "2000"); eq(fl.list[1].name, "Filler"); eq(fl.list[1].quality, 2); eq(fl.list[1].n, 30)
  eq(fl.list[1].ratio, 3, "30 now over an average of 10")
  eq(H.QF.observed().minutes, 30, "no pair yet: the old rows only"); eq(H.QF.observed().days, 1, "today-14 is outside")
  eq(db.hours.F[HT - 14] ~= nil, true, "nothing pruned without a pair")
end)

local scan2Log, scan2End
T("a scan pair adds new and early per class under the scan's server hour, and its minutes once", function()
  local db = H.QF.db
  H.advance(1000)
  H.hour = 14
  local rows = dealRows()
  table.remove(rows, 1) -- 7414:b12718's 9000 listing gone with time left: early, Armor (its class from the previous scan)
  for i = #rows, 1, -1 do
    if rows[i].id == 2000 and (rows[i].buyout == 1040 or rows[i].buyout == 1020) then table.remove(rows, i) end -- late, early
  end
  rows[#rows + 1] = { id = 2000, q = 2, count = 1, buyout = 5000, left = 4, link = link(2000, "Filler"), name = "Filler" } -- new, Armor
  rows[#rows + 1] = { id = 5500, q = 2, count = 5, buyout = 9000, left = 4, link = link(5500, "Misc Stack"), name = "Misc Stack" } -- new, Misc
  rows[#rows + 1] = PET -- new, Battle Pets
  H.rows = rows
  scan2Log = apiLog(H)
  H.QF.startScan(); runScan(H)
  scan2End = #scan2Log
  local day = db.hours.F[HT]
  local m, pairs1 = H.Core.hourDecode(day.m)
  eq(m[14], 17, "1000 s since the last scan, rounded"); eq(pairs1[14], 1, "one pair"); eq(m[13], 0, "not the first scan's hour")
  local n4, e4 = H.Core.hourDecode(day[4])
  eq(n4[14], 1, "Armor new"); eq(e4[14], 2, "Armor early (a late one is not counted)")
  local n15, e15 = H.Core.hourDecode(day[15])
  eq(n15[14], 1); eq(e15[14], 0)
  eq(H.Core.hourDecode(day[17])[14], 1, "pets under their own class")
  eq(db.hours.F[HT - 14], nil, "pruned to keepDays"); ok(db.hours.F[HT - 13], "today-13 kept")
  local o = H.QF.observed()
  eq(o.minutes, 47); eq(o.days, 2)
  eq(H.QF.hours(4).early[14], 2); eq(H.QF.hours(4).early[2], 3, "older day"); eq(H.QF.hours().new[14], 3, "all classes")
  eq(db.scanDeals.t, db.lastScan, "lists replaced by the newest scan")
  eq(db.scanDeals.list[1].key, "7414:b12721", "the sold 9000 listing is gone"); eq(#db.scanDeals.list, 3)
end)

T("no API call per row or key beyond the reads the scan already made", function()
  local log = scan2Log
  local last = 0
  for i = 1, scan2End do
    local name = log[i]
    if name:find("Replicate") or name:find("C_Item") then last = i end
  end
  local after = tally(log, last + 1, scan2End)
  eq(after["C_Timer.After"], 1, "the fingerprint free timer")
  for name, n in pairs(after) do ok(name == "C_Timer.After", "commit / judge / finish called " .. name .. " x" .. n) end
  local function scanCalls(rows)
    H.advance(900)
    H.rows = rows
    local from = #log + 1
    H.QF.startScan(); runScan(H)
    return tally(log, from)
  end
  local base = scanCalls(named(scanRows()))
  eq(base["C_Item.GetItemInfoInstant"], base["C_AuctionHouse.GetReplicateItemInfo"] - 1,
    "one class read per row read (the buyout-0 row stops first), none per key")
  local more = named(scanRows())
  for i = 1, 30 do more[#more + 1] = { id = 2000, q = 2, count = 1, buyout = 20000 + i, left = 3, link = link(2000, "Filler"), name = "Filler" } end
  local plus = scanCalls(more)
  local PER_ROW = { ["C_AuctionHouse.GetReplicateItemInfo"] = 30, ["C_Item.GetItemInfoInstant"] = 30,
    ["C_AuctionHouse.GetReplicateItemLink"] = 30, ["C_AuctionHouse.GetReplicateItemTimeLeft"] = 30 }
  for name in pairs(plus) do eq(plus[name] - (base[name] or 0), PER_ROW[name] or 0, name .. " for 30 more rows") end
  for name in pairs(base) do ok(plus[name], name .. " missing") end
end)

T("closing the AH while the scan judges its keys does not abort it", function()
  local fair, fired = H.QF.fair, false
  H.QF.fair = function(...)
    if not fired then fired = true; H.fire("AUCTION_HOUSE_CLOSED") end
    return fair(...)
  end
  H.advance(900)
  H.rows = named(scanRows())
  H.printed = {}
  H.QF.startScan(); runScan(H)
  H.QF.fair = fair
  ok(fired, "judged"); eq(H.said("aborted"), nil, "not aborted"); ok(H.said("Scan done"), "finished")
  eq(H.QF.db.scanDeals.t, H.QF.db.lastScan, "lists saved")
end)

T("closing the AH once the retry pass is armed aborts it", function()
  H.fire("AUCTION_HOUSE_SHOW")
  H.advance(901)
  H.rows = named(scanRows())
  H.QF.startScan()
  H.fire("REPLICATE_ITEM_LIST_UPDATE")
  while H.tick() > 0 do end -- main pass done, the retry waits 3 s
  H.advance(3)              -- the retry pass is armed, not yet run
  H.printed = {}
  H.fire("AUCTION_HOUSE_CLOSED")
  ok(H.said("scan aborted"), "aborted in the retry pass"); eq(H.tick(), 0, "OnUpdate cleared")
end)

-- 3 earlier days of history for key, relative to today now; a 1-row listing of item id
local function hist(key, min, count)
  local t, p = H.QF.today(), {}
  for i = 3, 1, -1 do p[#p + 1] = { d = t - i, min = min, med = min, n = count or 1, s = 0, early = 0, late = 0, new = 0 } end
  H.QF.db.h.F[key] = H.Core.encode(p)
end
local function item(id, buyout)
  ITEMS[id] = 4
  return { id = id, q = 2, count = 1, buyout = buyout, left = 4, link = link(id, "Item " .. id), name = "Item " .. id }
end
local function going(rows, id, price) -- six listings at the going price: a fair value with Some evidence
  for _ = 1, 6 do rows[#rows + 1] = item(id, price) end
  return rows
end
local function listKeys(field)
  local t = {}
  for i, x in ipairs(H.QF.db[field].list) do t[i] = x.key end
  return t
end

T("scan deals: the default rule drops a price over 60% of market, a profit under 10000 and a vendor-only flip", function()
  H.fire("AUCTION_HOUSE_SHOW")
  H.advance(901)
  hist("30001", 100000); hist("30002", 100000); hist("30003", 10000)
  H.vendor[30004] = 50000 -- above its price, but no history: no market
  H.rows = going(going(going({ item(30001, 20000), item(30002, 70000), item(30003, 1000), item(30004, 1000) },
    30001, 100000), 30002, 100000), 30003, 10000)
  H.QF.startScan(); runScan(H)
  eq(table.concat(listKeys("scanDeals"), ","), "30001", "only the deal passing both thresholds")
  ok(H.QF.db.scanDeals.list[1].profit >= 10000, "it passes minProfit")
end)

T("scan deals: an itemID key is judged at its own cheapest listing, not a variant's, so a deal is listed once", function()
  H.advance(901)
  hist("30005", 100000)
  H.rows = going({ item(30005, 70000), { id = 30005, q = 2, count = 1, buyout = 20000, left = 4,
    link = link(30005, "Item 30005 of the Bear", 12718), name = "Item 30005 of the Bear" } }, 30005, 100000)
  H.QF.startScan(); runScan(H)
  eq(table.concat(listKeys("scanDeals"), ","), "30005:b12718", "the plain key's own 70000 is over the 60% limit")
  eq(H.QF.db.scanDeals.list[1].price, 20000)
end)

T("scan lists keep the top 50 deals by profit and the top 30 floods by ratio; commit and judge stay sliced", function()
  H.advance(901)
  local rows = {}
  for i = 1, 51 do -- profit falls as i rises
    hist(tostring(31000 + i), 40000, 7) -- listed as often before: no flood
    rows[#rows + 1] = item(31000 + i, 1000 + i * 10)
    going(rows, 31000 + i, 40000)
  end
  for j = 1, 31 do -- j + 32 listed now over j before: ratio (j + 32) / j falls as n rises
    hist(tostring(32000 + j), 1000, j)
    for _ = 1, j + 32 do rows[#rows + 1] = item(32000 + j, 1000) end
  end
  H.rows = rows
  local fair, commitDay = H.QF.fair, H.Core.commitDay
  H.QF.fair = function(...) H.ms = H.ms + 1; return fair(...) end -- 1 ms per judged key
  H.Core.commitDay = function(...) H.ms = H.ms + 1; return commitDay(...) end -- 1 ms per committed key
  H.QF.startScan()
  local worst = runScan(H)
  H.QF.fair, H.Core.commitDay = fair, commitDay
  eq(worst <= 5, true, "worst frame " .. worst .. " ms within the 5 ms budget")
  local d, fl = listKeys("scanDeals"), listKeys("flooded")
  eq(#d, 50, "50 deals"); eq(d[1], "31001", "best profit first"); eq(d[50], "31050", "the 51st dropped")
  eq(#fl, 30, "30 floods"); eq(fl[1], "32001", "highest ratio first, not most listed"); eq(fl[30], "32030", "the lowest ratio dropped")
  eq(H.QF.db.flooded.list[1].n, 33); eq(H.QF.db.flooded.list[1].ratio, 33)
end)

T("the scan floods a key without a week of history, a pet, and a suffix variant by its own history, not its itemID's", function()
  H.advance(901)
  local t = H.QF.today()
  local old = {} -- 8 to 13 days ago only: inside the flood window, outside the market's 7 days
  for i = 13, 8, -1 do old[#old + 1] = { d = t - i, min = 1000, med = 1000, n = 1, s = 0, early = 0, late = 0, new = 0 } end
  H.QF.db.h.F["33001"] = H.Core.encode(old)
  hist("p:5679", 5000)
  hist("33002:b100", 1000, 1); hist("33002", 1000, 10)  -- the variant floods, its itemID does not
  hist("33003:b100", 1000, 10); hist("33003", 1000, 1)  -- the reverse
  local rows = {}
  for i = 1, 6 do
    rows[#rows + 1] = item(33001, 1000 + i)
    rows[#rows + 1] = { id = 82800, q = 3, count = 1, buyout = 5000 + i, left = 4, name = "Pet",
      link = "|cff0070dd|Hbattlepet:5679:25:3:1200:300:300:0000000000000000|h[Pet]|h|r" }
    for _, id in ipairs({ 33002, 33003 }) do
      local r = item(id, 1000 + i)
      r.link = link(id, "Item " .. id, 100)
      rows[#rows + 1] = r
    end
  end
  H.rows = rows
  H.QF.startScan(); runScan(H)
  local fl = {}
  for _, k in ipairs(listKeys("flooded")) do fl[k] = true end
  ok(fl["33001"], "flooded without a market"); ok(fl["p:5679"], "a pet floods")
  ok(fl["33002:b100"], "the variant's own history floods"); eq(fl["33003:b100"], nil, "its itemID's history does not count")
  eq(fl["33002"], nil); eq(fl["33003"], nil, "itemID keys repeat their variants: not judged")
end)

T("a scan pair exactly 30 min apart counts its minutes; 30 min and 1 s apart is no pair", function()
  local function pairScan(gap) -- the previous scan moved back to gap s before this one
    H.advance(901)
    H.QF.prevScan.t = H.time - gap
    H.rows = named(fillers())
    H.QF.startScan(); runScan(H)
  end
  local m0 = H.QF.observed().minutes
  pairScan(1800)
  eq(H.QF.observed().minutes, m0 + 30, "1800 s: a pair of 30 min")
  pairScan(1801)
  eq(H.QF.observed().minutes, m0 + 30, "1801 s: no pair")
end)

T("a scan pair at the goblin house goes to hours.G; F is untouched; hours and observed read the current house", function()
  local db = H.QF.db
  local function snap(t)
    local out = {}
    for d, day in pairs(t) do for k, v in pairs(day) do out[#out + 1] = d .. "." .. k .. "=" .. v end end
    table.sort(out)
    return table.concat(out, "|")
  end
  local fBefore, fMin = snap(db.hours.F), H.QF.observed().minutes
  H.map, H.hour = 1446, 9
  H.advance(901); H.rows = named(fillers())
  H.QF.startScan(); runScan(H) -- the previous scan was at F: no pair
  eq(next(db.hours.G), nil, "a scan after one at the other house pairs nothing")
  H.advance(901)
  local rows = named(fillers())
  rows[#rows + 1] = { id = 2000, q = 2, count = 1, buyout = 7000, left = 4, link = link(2000, "Filler"), name = "Filler" } -- new, Armor
  H.rows = rows
  H.QF.startScan(); runScan(H)
  local day = db.hours.G[math.floor(H.time / 86400)]
  local m, n = H.Core.hourDecode(day.m)
  eq(m[9], 15, "901 s pair under the scan's hour"); eq(n[9], 1)
  eq(H.Core.hourDecode(day[4])[9], 1, "Armor new at G")
  eq(snap(db.hours.F), fBefore, "F hours untouched")
  eq(H.QF.observed().minutes, 15, "observed reads G"); eq(H.QF.observed().days, 1)
  eq(H.QF.hours(4).new[9], 1, "hours reads G")
  H.map = 1456
  eq(H.QF.observed().minutes, fMin, "back at F: F's minutes"); eq(H.QF.hours(4).new[9], 0)
end)

T("a key gone completely books its early under its own class from the previous scan, not Armor", function()
  H.hour = 20
  local pet = { id = 82800, q = 3, count = 1, buyout = 5000, left = 4, name = "Pet",
    link = "|cff0070dd|Hbattlepet:4321:25:3:1200:300:300:0000000000000000|h[Pet]|h|r" }
  local sword = { id = 12998, q = 2, count = 1, buyout = 45000, left = 3, link = link(12998, "Sword"), name = "Sword" }
  H.advance(901); H.rows = { sword, pet, fillers()[1] }
  H.QF.startScan(); runScan(H) -- after a G scan: no pair
  H.advance(901); H.rows = { fillers()[1] } -- the sword and the pet gone with time left: early
  H.QF.startScan(); runScan(H)
  local day = H.QF.db.hours.F[H.QF.today()]
  local _, e2 = H.Core.hourDecode(day[2]); local _, e17 = H.Core.hourDecode(day[17]); local _, e4 = H.Core.hourDecode(day[4])
  eq(e2[20], 1, "Weapon early"); eq(e17[20], 1, "pet early"); eq(e4[20], 0, "nothing under Armor")
end)

-- Suffixes ------------------------------------------------------------------------------------------
local function keys(t)
  local out = {}
  for k in pairs(t) do out[#out + 1] = k end
  table.sort(out)
  return table.concat(out, "|")
end

T("suffixes: the login pass learns from log links; scan rows learn by base subtraction, one base read per item", function()
  local P = newWorld({ log = {
    { t = 1, e = "buy", name = "Infiltrator Pants of the Owl", link = link(7414, "Infiltrator Pants of the Owl") },
    { t = 2, e = "buy", name = "Green Iron Leggings", link = link(3842, "Green Iron Leggings") },
    { t = 3, e = "buy", name = "Robe of Power" }, -- no link, nothing to read
    { t = 4, e = "sold", name = "Infiltrator Pants of the Owl", link = link(7414, "Infiltrator Pants of the Owl") },
    { t = 5, e = "buy", name = "Robe of Power", link = link(10130, "Robe of Power") }, -- cached, plain: no "of Power"
    { t = 6, e = "buy", name = "Robe of Power of the Knight", link = link(10129, "Robe of Power of the Knight") }, -- base not cached
  } })
  P.base[7414], P.base[3842], P.base[10130] = "Infiltrator Pants", "Green Iron Leggings", "Robe of Power"
  local before = P.count("GetItemInfo")
  P.fire("ADDON_LOADED", "QuickFlips")
  eq(P.count("GetItemInfo") - before, 4, "login: one base read per item, not per log entry")
  local today = math.floor(P.time / 86400)
  eq(keys(P.QF.db.suffixSeen), "of the Owl", "login: only the suffix variant")
  eq(P.QF.db.suffixSeen["of the Owl"], today, "stamped with today")
  P.fire("AUCTION_HOUSE_SHOW")
  local function row(id, name) return { id = id, q = 2, count = 1, buyout = 9000, left = 3, link = link(id, name), name = name } end
  P.rows = { row(7414, "Infiltrator Pants of the Eagle"), row(7414, "Infiltrator Pants of the Monkey"),
    row(3842, "Green Iron Leggings"), row(10129, "Robe of Power of the Knight"), -- 10129: base name not cached
    row(3842, "Rusty Green Iron Leggings of the Bear") } -- a name that does not start with its base: no guess
  for _, r in ipairs(fillers()) do P.rows[#P.rows + 1] = r end
  local reads = P.count("GetItemInfo")
  P.QF.startScan()
  local worst = runScan(P)
  ok(worst <= 5, "a frame spent " .. worst .. " ms")
  eq(keys(P.QF.db.suffixSeen), "of the Eagle|of the Monkey|of the Owl", "scan rows; no base, no guess")
  eq(P.count("GetItemInfo") - reads, 4, "one base read per item per scan: 7414, 3842, 10129, 2000")
end)

T("suffixes: db.suffixSeen is written only for a new suffix or a new day; QF.suffixes is seen + saved, A-Z", function()
  local P = newWorld(nil)
  P.fire("ADDON_LOADED", "QuickFlips")
  local store, writes = {}, 0
  P.QF.db.suffixSeen = setmetatable({}, { __index = store, __newindex = function(_, k, v) writes = writes + 1; store[k] = v end })
  P.QF.learnSuffix("Pants of the Bear", "Pants")
  eq(writes, 1, "new"); eq(store["of the Bear"], math.floor(P.time / 86400))
  P.QF.learnSuffix("Boots of the Bear", "Boots")
  eq(writes, 1, "same suffix, same day: no write")
  P.QF.learnSuffix("Pants", "Pants"); P.QF.learnSuffix(nil, "Pants"); P.QF.learnSuffix("Robe of Power", nil, false)
  eq(writes, 1, "no suffix, no write")
  P.time = P.time + 86400
  P.QF.learnSuffix("Pants of the Bear", "Pants")
  eq(writes, 2, "a new day"); eq(store["of the Bear"], math.floor(P.time / 86400))
  P.QF.db.suffixSeen = { ["of the Owl"] = 1, ["of the Bear"] = 2 }
  P.QF.db.searches = { { name = "a", suffixes = { "of the Monkey", "of the Bear" } }, { name = "b", suffixes = {} } }
  eq(table.concat(P.QF.suffixes(), "|"), "of the Bear|of the Monkey|of the Owl", "union, A-Z, no duplicates")
end)

-- Suffix learning: sfxBonus, sfxId, the keymap ----------------------------------------------------
local function fixWorld(db, base)
  local P = newWorld(db)
  for id, name in pairs(base or {}) do P.base[id] = name end
  P.fire("ADDON_LOADED", "QuickFlips")
  return P
end

T("fix 1: learning suffix bonuses from scan rows, item search results and the keymap at login", function()
  local KN = "|cnIQ2:|Hitem:10129::::::::1:1491::1:1:12755:1:28:5252:::::|h[Name of the Knight]|h|r"
  local P = fixWorld({ log = {
      { t = 1, e = "buy", name = "Name of the Knight", link = KN }, -- base not cached; the keymap says it is a variant
      { t = 2, e = "buy", name = "Robe of the Eagle", link = link(10130, "Robe of the Eagle", 12718) }, -- itemSuffix 0 in the keymap
      { t = 3, e = "buy", name = "Pants of the Owl", link = link(7414, "Pants of the Owl", 12720) }, -- base cached
      { t = 4, e = "post", link = (KN:gsub("%[.-%]", "[]")) }, -- a later "[]" link, no name: the one found stays
      { t = 5, e = "post", name = "Cap of the Knight", link = link(10131, "", 12756) }, -- only "[]" links: the entry's name
    }, keymap = { ["10129:30:14334:0"] = "10129:b12755", ["10131:30:14334:0"] = "10131:b12756", ["10130:20:0:0"] = "10130:b12718", ["3842:31:7:0"] = "3842:b9",
      ["7414:0:0:0"] = "7414:b12720" } },
    { [7414] = "Pants" })
  local today = P.QF.today()
  local sb = P.QF.db.sfxBonus
  eq(sb["of the Knight"] and sb["of the Knight"].b12755, today, "keymap entry with itemSuffix > 0 and a log name")
  eq(sb["of the Knight"] and sb["of the Knight"].b12756, today, "a link with an empty name: the entry's own name")
  eq(sb["of the Eagle"], nil, "itemSuffix 0 and no base: no guess")
  eq(sb["of the Owl"] and sb["of the Owl"].b12720, today, "a log link with its base name")
  eq(keys(sb), "of the Knight|of the Owl", "nothing else: no log name for 3842:b9")
  local km = P.QF.db.keymap
  eq(km["7414:0:0:0"], nil, "login drops keymap entries a generic id:0:0:0 search taught (R9)")
  eq(km["10129:30:14334:0"], "10129:b12755", "and keeps the specific ones")
  eq(P.QF.db.sfxId[14334], "of the Knight", "keymap entries with a log name seed db.sfxId")
  eq(P.QF.db.sfxId[7], nil, "no log name for 3842:b9: no id")
  -- item search results: each result's own ItemKey says whether it is a suffix variant
  P.fire("AUCTION_HOUSE_SHOW")
  local MK = { itemID = 15000, itemLevel = 40, itemSuffix = 14303, battlePetSpeciesID = 0 }
  P.search = { { auctionID = 1, itemLink = link(15000, "Boots of the Monkey", 12721), buyoutAmount = 10, quantity = 1, itemKey = MK },
    { auctionID = 2, itemLink = link(15000, "Boots of the Monkey", 12722), buyoutAmount = 11, quantity = 1, itemKey = MK },
    { auctionID = 3, itemLink = link(15000, "", 12723), buyoutAmount = 12, quantity = 1, itemKey = MK } }
  P.fire("ITEM_SEARCH_RESULTS_UPDATED", MK)
  eq(keys(sb["of the Monkey"]), "b12721|b12722", "every result's bonus; an uncached name teaches nothing")
  eq(P.QF.db.sfxId[14303], "of the Monkey", "and the suffix id")
  local PK = { itemID = 15001, itemLevel = 40, itemSuffix = 0, battlePetSpeciesID = 0 }
  P.search = { { auctionID = 4, itemLink = link(15001, "Gloves of the Bear", 12730), buyoutAmount = 10, quantity = 1, itemKey = PK } }
  P.fire("ITEM_SEARCH_RESULTS_UPDATED", PK)
  eq(sb["of the Bear"], nil, "itemSuffix 0: no base name, no guess")
  -- scan rows: base subtraction, the row's link key
  local function row(id, name, bonus) return { id = id, q = 2, count = 1, buyout = 9000, left = 3, link = link(id, name, bonus), name = name } end
  P.rows = { row(7414, "Pants of the Whale", 12740), row(7414, "Pants", nil), row(3842, "Green of the Fox", 12741),
    row(7414, "Pants of the Tiger") }
  P.rows[4].link = "|cff0070dd|Hbattlepet:4321:25:3:1200:300:300:0000000000000000|h[Pet]|h|r"
  P.base[3842] = nil
  P.QF.startScan(); runScan(P)
  eq(sb["of the Whale"] and sb["of the Whale"].b12740, today, "a scan row teaches its suffix's bonus")
  eq(sb["of the Fox"], nil, "base not cached: nothing")
  eq(P.QF.db.suffixSeen["of the Tiger"], today, "a row with no item key part still teaches the suffix")
  eq(sb["of the Tiger"], nil, "but no bonus")
end)

T("fix 1: db.sfxBonus is written only for a new suffix, a new bonus or a new day", function()
  local P = fixWorld(nil)
  local QF = P.QF
  local function counted(t, n) return setmetatable({}, { __index = t, __newindex = function(_, k, v) n[1] = n[1] + 1; rawset(t, k, v) end }) end
  local top, inner = { 0 }, { 0 }
  local raw = {}
  QF.db.sfxBonus = counted(raw, top)
  QF.learnSuffix("Pants of the Bear", "Pants", nil, "7:b1")
  eq(top[1], 1, "a new suffix")
  local parts = raw["of the Bear"]
  raw["of the Bear"] = counted(parts, inner)
  QF.learnSuffix("Boots of the Bear", "Boots", nil, "8:b1")
  eq(top[1] + inner[1], 1, "same part, same day: no write")
  QF.learnSuffix("Boots of the Bear", "Boots", nil, "8:b2")
  eq(inner[1], 1, "a new part"); eq(top[1], 1)
  QF.learnSuffix("Boots of the Bear", "Boots", nil, "8"); QF.learnSuffix("Boots of the Bear", "Boots", nil, "p:12")
  QF.learnSuffix("Boots of the Bear", "Boots"); QF.learnSuffix("Robe of Power", nil, false, "9:b3")
  eq(top[1] + inner[1], 2, "no part (plain or pet key, no key) or no suffix: no write")
  P.time = P.time + 86400
  QF.learnSuffix("Pants of the Bear", "Pants", nil, "7:b1")
  eq(inner[1], 2, "a new day"); eq(parts.b1, QF.today())
end)

T("item searches: only a specific ItemKey teaches the keymap; each result's own itemSuffix teaches db.sfxId", function()
  local P = fixWorld(nil)
  local QF = P.QF
  P.fire("AUCTION_HOUSE_SHOW")
  local G0 = { itemID = 10129, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
  local function res(id, sfx, name, bonus)
    return { auctionID = id, itemLink = link(10129, name, bonus), buyoutAmount = 10, quantity = 1,
      itemKey = { itemID = 10129, itemLevel = 30, itemSuffix = sfx, battlePetSpeciesID = 0 } }
  end
  P.search = { res(1, 14334, "Revenant Gauntlets of the Knight", 12755), res(2, 14332, "Revenant Gauntlets of the Champion", 12754) }
  P.fire("ITEM_SEARCH_RESULTS_UPDATED", G0)
  eq(QF.db.keymap["10129:0:0:0"], nil, "a generic search teaches no keymap entry: its first row is any suffix (R9)")
  eq(QF.db.sfxId[14334], "of the Knight"); eq(QF.db.sfxId[14332], "of the Champion", "a generic search teaches many ids at once")
  P.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10129, itemLevel = 30, itemSuffix = 14334, battlePetSpeciesID = 0 })
  eq(QF.db.keymap["10129:30:14334:0"], "10129:b12755", "a specific search does")
  local writes, store = 0, QF.db.sfxId
  QF.db.sfxId = setmetatable({}, { __index = store, __newindex = function(_, k, v) writes = writes + 1; rawset(store, k, v) end })
  P.fire("ITEM_SEARCH_RESULTS_UPDATED", G0)
  eq(writes, 0, "known ids: no write")
  QF.learnSuffix("Boots of the Bear", nil, true, nil, 14334)
  eq(writes, 1, "a changed name: one write"); eq(store[14334], "of the Bear")
  QF.db.sfxId = store
  local PET = { itemID = 82800, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 4321 }
  P.search = { { auctionID = 3, itemLink = "|cff0070dd|Hbattlepet:4321:25:3:1200:300:300:0000000000000000|h[Pet]|h|r",
    buyoutAmount = 10, quantity = 1, itemKey = PET } }
  P.fire("ITEM_SEARCH_RESULTS_UPDATED", PET)
  eq(QF.db.keymap["82800:0:0:4321"], "p:4321", "a pet's species makes its ItemKey specific")
end)

T("a scan fills db.items from the reads it already makes: merge, pets skipped, written only when changed", function()
  local P = fixWorld(nil)
  local QF, db = P.QF, P.QF.db
  INV[7414], INV[3842] = 7, 7
  P.base[7414], P.vendor[7414], P.lvl[7414] = "Infiltrator Pants", 1500, { 30, 25 }
  P.fire("AUCTION_HOUSE_SHOW")
  P.rows = { { id = 7414, q = 2, count = 1, buyout = 9000, left = 4, level = 25, link = link(7414, "Infiltrator Pants of the Eagle", 12718) },
    { id = 7414, q = 2, count = 1, buyout = 9500, left = 4, level = 25, link = link(7414, "Infiltrator Pants of the Owl", 12720) },
    { id = 3842, q = 2, count = 1, buyout = 4000, left = 4, level = 31, link = link(3842, "Green Iron Leggings") }, -- not cached
    { id = 82800, q = 3, count = 1, buyout = 5000, left = 4, name = "Pet",
      link = "|cff0070dd|Hbattlepet:4321:25:3:1200:300:300:0000000000000000|h[Pet]|h|r" } }
  local inv = P.count("GetItemInventoryTypeByID")
  QF.startScan()
  local worst = runScan(P)
  ok(worst <= 5, "the fill runs inside the 5 ms slices: a frame spent " .. worst .. " ms")
  eq(db.items[7414], "4:0:7:2:25:30:25:1500", "class:sub:inv:q:req:ilvl:lvl:vendor")
  eq(db.items[3842], "4:0:7:2:::31:", "uncached: no required level, item level or vendor price yet")
  eq(db.items[82800], nil, "battle pets share one cage itemID: skipped")
  eq(P.count("GetItemInventoryTypeByID") - inv, 2, "one inventory type read per item per scan, none per row")
  eq(P.count("ReplicateItems"), 1, "no other request")
  P.base[3842], P.lvl[3842] = "Green Iron Leggings", { 31, 26 }
  P.advance(901); QF.startScan(); runScan(P)
  eq(db.items[3842], "4:0:7:2:26:31:31:", "learned fields overwrite")
  P.base[3842], P.lvl[3842] = nil, nil
  local writes, store = 0, db.items
  db.items = setmetatable({}, { __index = store, __newindex = function(_, k, v) writes = writes + 1; rawset(store, k, v) end })
  P.advance(901); QF.startScan(); runScan(P)
  eq(store[3842], "4:0:7:2:26:31:31:", "a scan without the item cached keeps what was learned")
  eq(writes, 0, "nothing changed: nothing written")
  db.items = store
  P.base[3842], P.lvl[3842] = "Green Iron Leggings", { 31, 0 } -- GetItemInfo's required level 0: none
  P.advance(901); QF.startScan(); runScan(P)
  eq(store[3842], "4:0:7:2:26:31:31:", "a required level of 0 is never stored")
  eq(QF.factsFor(3842).cold, false, "GetItemInfo had the item cached")
  P.base[3842], P.lvl[3842] = nil, nil
  local fx = QF.factsFor(3842, { itemID = 3842, itemLevel = 77, itemSuffix = 0, battlePetSpeciesID = 0 }, 4)
  eq(fx.cold, true, "GetItemInfo had nothing cached"); eq(fx.q, 4, "the ItemKey's quality over the stored 2")
  eq(fx.ilvl, 77, "the ItemKey's item level over the stored 31")
  INV[9774] = 6
  eq(QF.factsFor(9774).inv, 6, "an item not in db.items: the client's inventory type, read live")
  INV[9774] = nil
  P.base[9775], P.lvl[9775] = "Plain Cloak", { 0, 0 } -- GetItemInfo's item level and required level 0: unknown, not 0
  local fz = QF.factsFor(9775)
  eq(fz.req, nil, "no required level"); eq(fz.ilvl, nil, "no item level"); eq(fz.cold, false)
  P.base[9775], P.lvl[9775] = nil, nil
  local R = fixWorld(db) -- a reload decodes db.items into the similar-items index
  eq(R.QF.factsFor(3842, nil, nil, true).inv, 7, "the facts come back")
  INV[7414], INV[3842] = nil, nil
end)

T("level check: counted per scan over cached items with a required level; lvlMode at 95% of 50+; both /qf stats lines", function()
  local P = fixWorld(nil)
  local QF, db = P.QF, P.QF.db
  P.fire("AUCTION_HOUSE_SHOW")
  local rows = {}
  for i = 1, 60 do
    local id = 40000 + i
    ITEMS[id], P.base[id], P.lvl[id] = 4, "Item " .. id, { 50 + i % 3, 45 }
    rows[i] = { id = id, q = 2, count = 1, buyout = 1000, left = 4, level = i <= 58 and 45 or 50 + i % 3, link = link(id, "Item " .. id) }
  end
  for i = 61, 62 do -- not cached: no required level to check them against
    local id = 40000 + i
    ITEMS[id] = 4
    rows[i] = { id = id, q = 2, count = 1, buyout = 1000, left = 4, level = 45, link = link(id, "Item " .. id) }
  end
  P.rows = rows
  QF.startScan(); runScan(P)
  local lc = db.lvlCheck
  eq(lc.n, 60, "the two uncached items are not counted"); eq(lc.req, 58); eq(lc.ilvl, 2, "the last two equal their item level")
  eq(lc.t, db.lastScan)
  eq(QF.lvlMode(), "req", "58 of 60 is 97%")
  P.rows = { rows[61], rows[62] } -- a scan with no cached item checks nothing: the last check stays
  P.advance(901); QF.startScan(); runScan(P)
  eq(db.lvlCheck, lc, "kept"); eq(QF.lvlMode(), "req")
  P.rows = rows
  P.printed = {}
  P.env.SlashCmdList.QUICKFLIPS("stats")
  ok(P.said("items: 62 known (about "), "items line: the uncached two are known by class")
  ok(P.said("level check (last scan): 60 cached items; replicate level = required level for 58 (97%), = item level for 2 (3%)"),
    "level check line: " .. tostring(P.printed[#P.printed]))
  db.lvlCheck = { n = 49, req = 49, ilvl = 0 }; eq(QF.lvlMode(), nil, "under 50 items: lvl unused")
  db.lvlCheck = { n = 100, req = 94, ilvl = 0 }; eq(QF.lvlMode(), nil, "94%: unused")
  db.lvlCheck = { n = 100, req = 0, ilvl = 95 }; eq(QF.lvlMode(), "ilvl")
  db.lvlCheck = { n = 100, req = 0, ilvl = 94 }; eq(QF.lvlMode(), nil, "94% item level: unused too")
  db.lvlCheck = nil
  for i = 1, 62 do ITEMS[40000 + i] = nil end
end)

-- plate legs (group 4.4.7.2): required levels in the 5th field, item level 5 more
local function plateWorld(meds, extra)
  local today = math.floor(1795549090 / 86400)
  local items, h = {}, {}
  for id, x in pairs(meds) do
    items[id] = "4:4:" .. (x.inv or 7) .. ":2:" .. x.req .. ":" .. (x.req + 5) .. "::"
    if x.med then h[tostring(id)] = today .. ":" .. x.med .. ":" .. x.med .. ":1:0:0:0:0" end
  end
  for k, v in pairs(extra or {}) do h[k] = v end
  return fixWorld({ items = items, h = { F = h, G = {} } })
end

T("fair value glue: similar items from db.items within 3 levels, the judged itemID left out, each once; memos wiped by scans and asks", function()
  local P = plateWorld({ [50000] = { req = 50, med = 200000 }, -- the judged item: never one of its own similar items
    [50001] = { req = 47, med = 70000 }, [50002] = { req = 52, med = 80000 }, [50003] = { req = 53, med = 50000 },
    [50004] = { req = 49, med = 100000 }, [50005] = { req = 54, med = 1 }, -- 4 levels away
    [50006] = { req = 50 }, -- no history: no usual price
    [50007] = { req = 50, med = 1, inv = 6 } }) -- another slot
  local QF = P.QF
  local f = QF.fair("50000", 50000, nil, nil)
  eq(f.nm, 4, "47, 49, 52 and 53"); eq(f.wm, 4); eq(f.range, "req. 47-53"); eq(f.gear, true)
  eq(f.v, 75000, "their median"); eq(f.ev, "Thin", "4 similar items alone")
  eq(QF.fairSources(f, true), "4 similar items (req. 47-53)")
  P.QF.db.h.F["50001"] = math.floor(1795549090 / 86400) .. ":170000:170000:1:0:0:0:0"
  eq(QF.fair("50000", 50000).v, 75000, "memoized until something changes")
  QF.fire(QF.onScanDone)
  eq(QF.fair("50000", 50000).v, 90000, "a scan wipes the memos")
  local c = QF.ctx()
  c.asks = { [50002] = { 80000 } } -- your own open post: its day's median is not a usual price
  QF.fairChanged()
  eq(QF.fair("50000", 50000, c).nm, 3, "an item whose newest median is your own ask is left out")
  P.QF.db.h.F["50003"] = math.floor(1795549090 / 86400) .. ":40000:40000:1:0:0:0:0"
  eq(QF.fair("50000", 50000, c).nm, 3, "memoized")
  QF.logEvent({ e = "post", name = "Plate Legs", key = "50000", amt = 1 })
  eq(QF.fair("50000", 50000).v, 90000, "a post wipes the memos too: 170000, 80000, 40000, 100000")
  QF.logEvent({ e = "buy", name = "Plate Legs", key = "50000", amt = 1 })
  P.QF.db.h.F["50004"] = math.floor(1795549090 / 86400) .. ":10:10:1:0:0:0:0"
  eq(QF.fair("50000", 50000).v, 90000, "a buy changes no ask: still memoized")
  P.QF.db.h.F["50004"] = math.floor(1795549090 / 86400) .. ":90000:90000:1:0:0:0:0"
  P.time = P.time + 86400
  eq(QF.fair("50000", 50000).v, 85000, "a new UTC day wipes the memos: 170000, 80000, 40000, 90000")
  P.time = P.time - 86400
  local fi =QF.fair("50000", 50000, nil, nil, QF.factsFor(50000, { itemID = 50000, itemLevel = 99 }))
  eq(fi.range, "req. 47-53", "a known required level is never replaced by item level")
end)

T("noScan, and the no-price and sources texts", function()
  local P = fixWorld(nil)
  local QF = P.QF
  eq(QF.ctx().noScan, true, "nothing scanned")
  QF.db.items[1] = "4:0:::::"
  eq(QF.ctx().noScan, true, "items known (the other house's scan) but no history at this house")
  QF.db.items[1] = nil
  local f = QF.fair("3842", 3842)
  eq(f.v, nil); eq(f.why, "noscan"); eq(QF.fairWhy(f), "No price · no scan yet")
  QF.db.h.F["1"] = "1:1:1:1:0:0:0:0"
  eq(QF.ctx().noScan, true, "history but no items yet")
  QF.db.items[1] = "4:0:::::"
  eq(QF.ctx().noScan, false)
  f = QF.fair("3842", 3842)
  eq(f.why, "none"); eq(QF.fairWhy(f), "No price: no history", "not gear: no similar items part")
  eq(QF.fairWhy({ why = "vary" }), "No price: prices vary a lot")
  eq(QF.fairWhy({ gear = true, nm = 2, has = false, no = 0 }), "No price: 2 similar items, no history")
  eq(QF.fairWhy({ gear = true, nm = 0, has = true, no = 0 }), "No price: no similar items, no listings")
  eq(QF.fairWhy({ gear = true, nm = 1, has = true, no = 1 }), "No price: 1 similar item, 1 listing")
  eq(QF.fairWhy({ gear = true, nm = 2, has = true, no = 3 }), "No price: 2 similar items, 3 listings")
  local lofty = { wm = 4, nm = 4, wo = 3, no = 3, ws = 0, ns = 0, range = "req. 47-53" }
  eq(QF.fairSources(lofty), "4 similar items, 3 listings")
  eq(QF.fairSources(lofty, true), "4 similar items (req. 47-53), 3 listings at your last scan")
  eq(QF.fairSources({ wm = 0, wo = 10, no = 12, ws = 0 }), "12 listings", "the listings counted, not their capped weight")
  eq(QF.fairSources({ wm = 15, nm = 20, wo = 0, ws = 0 }), "20 similar items", "the similar items counted, not their capped weight")
  eq(QF.fairSources({ wm = 0, wo = 0, ws = 3, ns = 1, vary = true }), "1 sale, prices vary a lot")
end)

T("the scan wipes the fair-value memos at its commit end, so its deals judge similar items at today's prices", function()
  local y = math.floor(1795549090 / 86400) - 1
  local meds, extra = { [60000] = { req = 50 } }, {}
  for i = 1, 6 do meds[60000 + i] = { req = 50 }; extra[tostring(60000 + i)] = y .. ":100000:100000:1:0:0:0:0" end
  local P = plateWorld(meds, extra)
  local QF = P.QF
  for i = 0, 6 do ITEMS[60000 + i], INV[60000 + i] = 4, 7 end
  P.env.C_Item.GetItemInfoInstant = function(id) if ITEMS[id] then return id, "", "", "", 0, ITEMS[id], id >= 60000 and 4 or 0 end end
  eq(QF.fair("60000", 60000).v, 100000, "yesterday's medians, memoized now")
  P.fire("AUCTION_HOUSE_SHOW")
  local rows = { item(60000, 20000) }
  for i = 1, 6 do rows[#rows + 1] = item(60000 + i, 50000) end
  P.rows = rows
  QF.startScan(); runScan(P)
  local d = QF.db.scanDeals.list
  eq(#d, 1); eq(d[1].key, "60000")
  eq(d[1].market, 50000, "today's medians of its 6 similar items, not the memo's 100000")
  for i = 0, 6 do ITEMS[60000 + i], INV[60000 + i] = nil, nil end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
