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
local INV, SUB = {}, {} -- itemID -> inventory type (none: no similar-items group), subclass (none: 0)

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
  env.C_CVar = { GetCVarBool = function(name) record("GetCVarBool", name); return w.colorblind end }
  env.CreateAtlasMarkup = function(a, wd, h) return "|A:" .. a .. ":" .. h .. ":" .. wd .. "|a" end
  env.SlashCmdList = {}
  env.Enum = { ItemClass = { Consumable = 0, Weapon = 2, Armor = 4, Recipe = 9, Miscellaneous = 15, Battlepet = 17 },
    TooltipDataType = { Item = 0 } }
  env.TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) w.tooltip[#w.tooltip + 1] = { kind = kind, fn = fn } end }
  env.C_Timer = { After = function(sec, fn) w.timers[#w.timers + 1] = { at = w.time + sec, fn = fn } end }
  env.C_Map = { GetBestMapForUnit = function() return w.map end }
  env.C_Item = {
    GetItemInfoInstant = function(id) if ITEMS[id] then return id, "", "", "", 0, ITEMS[id], SUB[id] or 0 end end,
    GetItemInventoryTypeByID = function(id) record("GetItemInventoryTypeByID", id); return INV[id] end,
    GetItemQualityByID = function() return 2 end,
    GetItemSubClassInfo = function(cls, sub) if cls == 4 and sub == 4 then return "Plate" end end,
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

-- frames until no OnUpdate is left (Data.lua's login job, the keys phase after a scan); returns the frames run
local function drain(w)
  for i = 1, 100000 do if w.tick() == 0 then return i - 1 end end
  error("an OnUpdate never ended")
end
-- ADDON_LOADED, then the login job to its end (decode, upkeep, memos)
local function login(w)
  w.fire("ADDON_LOADED", "QuickFlips")
  drain(w)
  return w
end

-- drive a started scan to the end, then (unless keepJob) the job it restarts; returns the most ms any single frame spent
local function runScan(w, keepJob)
  w.fire("REPLICATE_ITEM_LIST_UPDATE")
  local worst, ticks = 0, 0
  for _ = 1, 2000 do
    if not w.QF.scanState().running then
      if not keepJob then drain(w) end
      return worst, ticks
    end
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
  login(A)
  local db = A.QF.db
  eq(db, A.env.QuickFlipsDB, "QF.db is QuickFlipsDB")
  eq(db.v, 2, "a new install starts at 2"); eq(db.lastScan, 0); eq(db.house, "auto")
  eq(db.opt.cut.F, 0.05); eq(db.opt.cut.G, 0.15); eq(db.opt.k[3], 0.60); eq(db.opt.keepDays, 14)
  eq(db.opt.minDays, nil, "retired"); eq(db.opt.defaultMaxPct, 0.7, "At most 70%"); eq(db.max70, true, "a new install needs no upgrade"); eq(db.opt.defaultMinProfit, 10000); eq(db.opt.sound, true)
  eq(db.opt.size, 1, "Size 100%"); eq(db.opt.dock, true, "docked"); eq(db.opt.pos, nil, "no float position yet")
  eq(db.opt.sim, 3, "similar items within 3 levels (D3)"); eq(db.opt.sellDur, 2, "new posts last 8 h")
  ok(db.h.F and db.h.G and db.sales.F and db.sales.G and db.sfx.F and db.sfx.G and db.snap and db.keymap and db.log
    and db.searches, "tables"); eq(db.sold, nil, "db.sold is gone")
  eq(next(db.items), nil, "items"); eq(next(db.sfxId), nil, "sfxId"); eq(db.lvlCheck, nil, "lvlCheck stays nil until a scan")
  eq(readyCalls, 1, "onReady fired once")
  eq(A.registered("ADDON_LOADED"), false, "ADDON_LOADED unregistered")
end)

T("defaults fill missing keys only, and old history is pruned", function()
  local today = math.floor(1795549090 / 86400)
  local fresh = today .. ":100:100:1" -- the trimmed codec: a pruned string is re-encoded without trailing zeros
  local db = { house = "G", opt = { minDays = 5, defaultMaxPct = 0.5 },
    h = { F = { old = "1:1:1:1:0:0:0:0", fresh = fresh, ["7414:b1"] = fresh } } }
  local B = newWorld(db)
  login(B)
  eq(B.QF.db, db, "same table")
  eq(db.house, "G"); eq(db.opt.defaultMaxPct, 0.5); eq(db.opt.keepDays, 14); eq(db.opt.cut.F, 0.05)
  eq(db.opt.minDays, nil, "the retired option is dropped from an old saved file")
  eq(db.h.F.old, nil, "old key pruned"); eq(db.h.F.fresh, fresh, "fresh key kept"); ok(db.h.G, "h.G added")
  eq(db.h.F["7414:b1"], nil, "history per base item only")
  eq(db.pruned, today, "prune day saved")
  db.h.F.old = "1:1:1:1:0:0:0:0"
  login(newWorld(db))
  eq(db.h.F.old, "1:1:1:1:0:0:0:0", "a /reload the same day does not prune again")
  local C = newWorld(db)
  C.time = C.time + 86400
  login(C)
  eq(db.h.F.old, nil, "pruned again the next day")
end)

T("At most 70% (0.4.1): a stored 60% moves to 70% once; 65%, 80% and saved searches stay", function()
  local function load(pct)
    local db = { opt = { defaultMaxPct = pct }, searches = { { name = "S", maxPct = 0.6 } } }
    login(newWorld(db))
    return db
  end
  local db = load(0.6)
  eq(db.opt.defaultMaxPct, 0.7, "0.4.0's 60% moves"); eq(db.max70, true, "the one-time flag")
  eq(db.searches[1].maxPct, 0.6, "a saved search keeps its own %")
  db.opt.defaultMaxPct = 0.6 -- set again after the upgrade
  login(newWorld(db))
  eq(db.opt.defaultMaxPct, 0.6, "once: a 60% set after the upgrade stays")
  eq(load(0.65).opt.defaultMaxPct, 0.65, "a user-set 65% stays"); eq(load(0.8).opt.defaultMaxPct, 0.8, "80% stays")
  eq(load(nil).opt.defaultMaxPct, 0.7, "none stored: the default")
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
  local function sales(...) -- db.sales entries dated today, group 0
    local t = {}
    for i, p in ipairs({ ... }) do t[i] = { p = p, g = "0" } end
    return A.Core.salesPush(nil, today, t)
  end
  A.QF.db.sales.F["15420"] = sales(100, 200, 300)
  v, ev, w = A.QF.market("15420", 15420)
  eq(v, 3500, "scan sales under half the listing value are snipes, dropped"); eq(w, 5)
  A.QF.db.sales.F["15420"] = sales(3000, 3200, 3400)
  v, ev, w = A.QF.market("15420", 15420)
  eq(w, 14, "3 sales x 3 + 5"); eq(ev, "Some"); eq(v, 3300, "(9 x 3200 + 5 x 3500) / 14, whole silver")
  A.QF.db.sales.F["15420:s1017"] = sales(100000, 100000, 100000) -- sales are kept per base item only
  eq((A.QF.market("15420:s1017", 15420)), 3300, "only the base item's sales")
  A.QF.db.sales.F["15420"] = A.Core.salesPush(nil, today - 14, { { p = 3000, g = "0" }, { p = 3200, g = "0" } })
  eq(select(3, A.QF.market("15420", 15420)), 5, "sales 14 days old are not read")
  A.QF.db.sales.F["15420"], A.QF.db.sales.F["15420:s1017"] = nil, nil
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
  eq(v.pct, 29); eq(v.band, "Very low"); eq(v.star, nil); eq(v.why, "vendor", "a vendor pays more: the first gate")
  local flip = QF.verdict(1000, f, { maxPct = 0, minProfit = 0, minEv = "Some", vendor = true }, nil, 1500)
  eq(flip.star, "full"); eq(flip.flipProfit, 500, "a vendor flip with the search's vendor rule")
  eq(QF.verdict(1000, f, QF.defaultRule(), nil, 1500).star, nil, "the default rule has vendor flips off")
  local r = QF.ruleOf({ maxPct = 0.7, minProfit = 10000, vendor = true })
  eq(r.maxPct .. "|" .. r.minProfit .. "|" .. r.minEv .. "|" .. tostring(r.vendor), "0.7|10000|Some|true", "a search's rule")
  eq(QF.ruleOf({ minEv = "Solid" }).minEv, "Solid", "the search's own evidence minimum")
  eq(QF.ruleOf({ minEv = "Thin" }).minEv, "Some", "a saved Thin reads as Some")
  local d = QF.defaultRule()
  eq(d.maxPct .. "|" .. d.minProfit .. "|" .. d.minEv .. "|" .. tostring(d.vendor), "0.7|10000|Some|false", "the default rule")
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

T("a post claimed by QF.claimPost (SellUI.lua), and a Blizzard-UI post filled from OWNED_AUCTIONS_UPDATED", function()
  local asked = {}
  A.QF.claimPost = function(id) -- SellUI.lua's: the entry of the post this CREATED is, or nil (not ours)
    asked[#asked + 1] = id
    if id == 201 then return { link = KNIGHT, key = "10129:b12755", name = "Name of the Knight", amt = 7000, dep = 279, dur = 1, qty = 1 } end
  end
  A.fire("AUCTION_HOUSE_AUCTION_CREATED", 201)
  local e = A.QF.db.log[#A.QF.db.log]
  eq(e.e, "post"); eq(e.id, 201); eq(e.amt, 7000); eq(e.dep, 279); eq(e.key, "10129:b12755"); eq(e.dur, 1)
  eq(asked[1], 201, "asked with the auction ID"); eq(A.QF.pendingPost, nil, "no pendingPost any more")
  A.fire("AUCTION_HOUSE_AUCTION_CREATED", 202)
  e = A.QF.db.log[#A.QF.db.log]
  eq(e.e, "post"); eq(e.id, 202); eq(e.link, nil); eq(e.amt, nil)
  A.owned = { { auctionID = 300, itemLink = link(3842, "Other"), buyoutAmount = 1 },
    { auctionID = 202, itemLink = link(3842, "Green Iron Leggings"), buyoutAmount = 8000 } }
  A.fire("OWNED_AUCTIONS_UPDATED")
  eq(e.link, link(3842, "Green Iron Leggings")); eq(e.key, "3842"); eq(e.name, "Green Iron Leggings"); eq(e.amt, 8000)
  eq(e.dep, nil, "no deposit when the time left is unknown"); eq(e.qty, nil, "no quantity given")
  eq(#asked, 2, "every CREATED asks")
  A.QF.claimPost = nil -- without SellUI.lua: every post is logged unfilled
  A.fire("AUCTION_HOUSE_AUCTION_CREATED", 203) -- stays unfilled for the reload test
  eq(A.QF.db.log[#A.QF.db.log].id, 203); eq(A.QF.db.log[#A.QF.db.log].link, nil)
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
  return (table.concat(tt.lines, "\n"):gsub("|A:coin%-(%a)%a*:10:10|a", "%1")) -- QF.money's 10 px coins as g, s, c
end

T("tooltip block (12.1): plain-words label / value lines; the retired lines gone; nothing without a key or when forbidden", function()
  local s = tooltipLines(A, KNIGHT)
  eq(s, " \nQuickFlips\nFair value=none yet: press Scan at the Auction House\nSells=not seen yet\nYou=bought 50s 00c",
    "a bag item with a buy: its last buy, exact; no scan yet says Scan")
  local sfx = "|cnIQ2:|Hitem:15420:0:0:0:0:0:1017:12345:30:0:0:0:0|h[Thing of the Owl]|h|r"
  s = tooltipLines(A, sfx)
  eq(s, " \nQuickFlips\nFair value=35s 00c · Thin evidence\nResale=35s 00c · fair value 35s 00c\nSells=not seen yet\n"
    .. "Good buy up to=none: no recent scan\nYou=no trades yet",
    "fair value (table money) and its evidence in words, no trend; the resale; no Good buy up to without a scan in 3 days, with its word")
  for _, old in ipairs({ "Based on", "sell-through", "Listed", "TRAP", "Your flips", "Open lots", "Last buy", "Market value", "Max buy" }) do
    eq(s:find(old, 1, true), nil, old .. " is retired")
  end
  local today = A.QF.today()
  local h = A.QF.db.h.F["15420"]
  A.QF.db.h.F["15420"] = A.Core.encode({ { d = today, min = 90000, med = 100000, n = 12, s = 0, early = 0, late = 0, new = 0 } })
  s = tooltipLines(A, sfx)
  ok(s:find("Fair value=10g 00s · Some evidence", 1, true), s)
  -- no fresh scan: no Good buy up to, and the missing scan is the word (glue_integration_test's one_judge_tooltip has one)
  ok(s:find("Good buy up to=none: no recent scan", 1, true), "good buy up to: " .. s)
  A.QF.db.h.F["15420"] = h
  eq(tooltipLines(A, link(999, "Nothing")), " \nQuickFlips\nFair value=none yet: press Scan at the Auction House\nSells=not seen yet\nYou=no trades yet",
    "an item with no data: Sells and You")
  eq(tooltipLines(A, nil), "", "nil link")
  ok(tooltipLines(A, nil, false, { id = 15420 }):find("Fair value=35s 00c", 1, true), "no link (Browse row): itemID from the data")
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
  slash("stats"); ok(A.said("log events"), "stats"); ok(A.said("last scan sent: never"), "never scanned")
  ok(A.said("items: 0 known (about 0.0 KB)"), "items line"); eq(A.said("level check"), nil, "no level check line")
  slash("help"); ok(A.said("/qf scan"), "help"); eq(A.said("minDays"), nil, "minDays left the help")
  slash("scan"); ok(A.said("open the Auction House"), "scan via slash refused while closed")
  local good, bad = allTagged(A); ok(good, "untagged message: " .. tostring(bad))
end)

T("reload rebuilds the last-buy cache and unfilled posts from the log", function()
  local A2 = newWorld(A.QF.db)
  login(A2)
  ok(tooltipLines(A2, KNIGHT):find("You=bought 50s 00c", 1, true), "last buy after reload")
  A2.owned = { { auctionID = 203, itemLink = KNIGHT, buyoutAmount = 9100 } }
  A2.fire("OWNED_AUCTIONS_UPDATED")
  local e = A2.QF.db.log[#A2.QF.db.log]
  eq(e.id, 203); eq(e.amt, 9100); eq(e.key, "10129:b12755")
end)

-- Scan.lua --------------------------------------------------------------------------------------
local S = newWorld(nil)
login(S)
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

T("scan is time-sliced, retries missing rows, commits base items and writes the snapshot", function()
  local worst, ticks = runScan(S)
  ok(worst <= 5, "a frame spent " .. worst .. " ms"); ok(ticks >= 9, "only " .. ticks .. " frames")
  eq(S.registered("REPLICATE_ITEM_LIST_UPDATE"), false, "unregistered after first update")
  eq(S.count("RequestLoadItemDataByID"), 2, "one request per missing itemID")
  ok(S.said("Scan done: 37 listings, 6 items, 2 skipped"), "done message: " .. tostring(S.printed[#S.printed]))
  eq(S.QF.scanSkipped, 2); eq(doneCalls, 1, "onScanDone")
  eq(S.QF.db.h.F["7414:b12718"], nil, "no history per item + suffix")
  local p = point(S, "7414"); eq(p.min, 9000); eq(p.med, 10500); eq(p.n, 2); eq(p.s, 0); eq(p.new, 0)
  p = point(S, "3842"); eq(p.min, 3798); eq(p.med, 4000); eq(p.n, 3)
  p = point(S, "5500"); eq(p.min, 1000, "unit price of a stack")
  p = point(S, "9774"); eq(p.min, 7998, "retried row committed")
  p = point(S, "2000"); eq(p.n, 30); eq(p.min, 1010)
  eq(S.QF.db.h.F["12998"], nil, "rows still missing data dropped")
  eq(S.QF.db.h.F["2589"], nil, "quality 1 dropped"); eq(S.QF.db.h.F["118"], nil, "consumable dropped")
  -- the snapshot (ledger 156): each listing once as unit * 4 + band, in its suffix group of its base item
  local snap, b36 = S.QF.db.snap.F, S.Core.b36
  eq(snap.t, S.QF.db.lastScan, "the scan's start"); eq(snap.n, 37); eq(snap.u, "12998:45000.46000", "the item with unread rows, at their unit prices")
  eq(snap.i["7414"], "b12718=" .. b36(9000 * 4 + 3) .. ";b12721=" .. b36(12000 * 4 + 2), "suffix listings in their groups only")
  eq(snap.i["3842"], "0=" .. b36(3798 * 4 + 2) .. "," .. b36(4000 * 4 + 1) .. "," .. b36(4000 * 4 + 1),
    "identical listings both kept; time left 2 is band 1, 3 is band 2")
  eq(snap.i["5500"], "0=" .. b36(1000 * 4 + 3), "a stack's unit price"); eq(snap.i["9774"], "0=" .. b36(7998 * 4 + 2))
  eq(snap.i["7414:b12718"], nil); eq(snap.i["12998"], nil); eq(snap.i["2589"], nil)
  local n = 0
  for _ in pairs(snap.i) do n = n + 1 end
  eq(n, 5, "7414, 3842, 5500, 9774, 2000")
  eq(#S.Core.snapPrices(snap.i["2000"]), 30)
  local tl = S.QF.scanTL
  eq(table.concat({ tl[1], tl[2], tl[3], tl[4], tl.other }, " "), "7 10 11 9 0", "raw time-left values counted")
  eq(S.QF.scanState().running, false); eq(S.tick(), 0, "no OnUpdate left")
end)

T("Price check's saved data: a scan writes db.names from its item read (not pets, not uncached) and db.scanAt, 14 days", function()
  local N = login(newWorld(nil))
  N.fire("AUCTION_HOUSE_SHOW")
  local db, today = N.QF.db, N.Core.day(N.time)
  eq(next(db.names), nil, "names: empty at install"); eq(next(db.scanAt.F), nil); eq(next(db.scanAt.G), nil)
  N.base[7414], N.base[3842], N.base[82800] = "Infiltrator Pants", "Green Iron Leggings", "Pet Cage"
  db.names[3842] = "Old Name" -- a renamed item: the scan's read wins
  db.scanAt.F[today - 14], db.scanAt.F[today - 13] = 111, 222
  local rows = scanRows()
  rows[#rows + 1] = { id = 82800, q = 2, count = 1, buyout = 3000, left = 3, link = "|cff0070dd|Hbattlepet:1234:1:3:100:10:10:0|h[Cat]|h|r" }
  N.rows = rows
  N.QF.startScan()
  local reads = N.count("GetItemInfo")
  runScan(N)
  eq(db.names[7414], "Infiltrator Pants", "the base name, once per item"); eq(db.names[3842], "Green Iron Leggings")
  eq(db.names[82800], nil, "a battle pet cage is not a name"); eq(db.names[2000], nil, "an uncached base writes nothing")
  eq(N.count("GetItemInfo") - reads <= 8, true, "no extra item reads: " .. (N.count("GetItemInfo") - reads))
  eq(db.scanAt.F[today], db.lastScan, "today's last scan: its start time")
  eq(db.scanAt.F[today - 14], nil, "15 days back: pruned"); eq(db.scanAt.F[today - 13], 222, "14 days kept")
  eq(next(db.scanAt.G), nil, "the other house untouched")
  N.advance(901)
  N.QF.startScan()
  runScan(N)
  eq(db.scanAt.F[today], db.lastScan, "a later scan the same day replaces it")
end)

T("scan refuses within 900 s, also after a reload with the same db", function()
  S.time = S.QF.db.lastScan + 60
  S.QF.startScan()
  eq(S.count("ReplicateItems"), 1); ok(S.said("next full scan in 14:00"), "remaining time")
  eq(S.QF.scanState().nextIn, 840)
  local R = newWorld(S.QF.db)
  R.time = S.time + 100
  login(R)
  R.fire("AUCTION_HOUSE_SHOW")
  R.QF.startScan()
  eq(R.count("ReplicateItems"), 0, "refused after reload"); ok(R.said("next full scan in 12:20"), "remaining after reload")
end)

local function without(rows, drop) -- rows less those drop(r) is true for
  for i = #rows, 1, -1 do if drop(rows[i]) then table.remove(rows, i) end end
  return rows
end

T("a second scan within 30 min: sales into db.sales; early, late and new into the history point", function()
  S.advance(900 - 60 + 1) -- 901 s after the first scan started
  local rows = without(scanRows(), function(r)
    return r.buyout == 9000 -- 7414:b12718, time left 4: its group has no new listing, so sold
      or (r.id == 2000 and (r.buyout == 1040 or r.buyout == 1020)) -- left 1: late; left 3: sold
  end)
  rows[#rows + 1] = { id = 5500, q = 2, count = 1, buyout = 7000, left = 4, link = link(5500, "Misc Stack") } -- new
  S.rows = rows
  S.QF.startScan()
  eq(S.count("ReplicateItems"), 2, "one per startScan")
  runScan(S)
  local today = S.QF.today()
  eq(S.QF.db.sales.F["7414"], today .. ":9000:b12718", "the sale under its base item, with its suffix group")
  eq(S.QF.db.sales.F["2000"], today .. ":1020", "group 0 written without its part")
  eq(S.QF.scanPair.sales, 2); eq(S.QF.scanPair.gap, 901)
  local p = point(S, "2000")
  eq(p.early, 1); eq(p.late, 1); eq(p.new, 0); eq(p.n, 28)
  p = point(S, "7414"); eq(p.early, 1); eq(p.n, 1)
  eq(point(S, "5500").new, 1)
  p = point(S, "3842"); eq(p.early + p.late + p.new, 0, "unchanged item")
  eq(#S.Core.decode(S.QF.db.h.F["2000"]), 1, "same day merged")
end)

T("a pair over 30 min apart: sales by the band windows; no counters", function()
  S.advance(1801)
  local p0 = point(S, "2000")
  local rows = without(scanRows(), function(r)
    return r.buyout == 9000 or r.buyout == 12000 -- 7414:b12721, time left 3 (2 h or more): sold at a 30 min gap
      or (r.id == 3842 and r.buyout == 4000) -- time left 2 (30 min or more): may have expired
      or (r.id == 2000 and (r.buyout == 1040 or r.buyout == 1020 or r.buyout == 1080)) -- 1080: left 1, not late now
  end)
  rows[#rows + 1] = { id = 5500, q = 2, count = 1, buyout = 7000, left = 4, link = link(5500, "Misc Stack") }
  S.rows = rows
  S.QF.startScan(); runScan(S)
  local today = S.QF.today()
  eq(S.QF.db.sales.F["7414"], today .. ":9000:b12718," .. today .. ":12000:b12721")
  eq(S.QF.db.sales.F["3842"], nil, "a band-1 listing at a 30 min gap is not a sale")
  eq(S.QF.db.sales.F["2000"], today .. ":1020", "nor a band-0 one")
  local p = point(S, "2000")
  eq(p.early .. p.late .. p.new, p0.early .. p0.late .. p0.new, "no counters over 30 min")
  ok(S.QF.scanPair.gap > 1800)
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
  login(U)
  U.fire("AUCTION_HOUSE_SHOW")
  U.rows = scanRows()
  U.QF.startScan(); runScan(U)
  U.advance(901)
  local rows = scanRows() -- the same listings, but 7414 and 3842 have no item data this time
  for _, r in ipairs(rows) do if r.id == 7414 or r.id == 3842 then r.missing = true end end
  U.rows = rows
  U.QF.startScan(); runScan(U)
  eq(U.QF.db.sales.F["7414"], nil, "unread listings are not sales")
  eq(U.QF.db.sales.F["3842"], nil, "unread listings are not sales")
  eq(U.QF.db.snap.F.u, "12998:45000.46000,3842:3798.4000.4000,7414:9000.12000", "the unread rows' prices, for the next pair")
  local p = point(U, "2000"); eq(p.early + p.late + p.new, 0, "items read in both scans still pair (unchanged)")
  U.advance(901)
  U.rows = scanRows() -- readable again: they must not count as new either
  U.QF.startScan(); runScan(U)
  eq(point(U, "3842").new, 0, "re-read listings are not new")
  U.advance(901)
  local snap = U.QF.db.snap.F
  U.rows = {}
  U.QF.startScan()
  U.fire("REPLICATE_ITEM_LIST_UPDATE")
  eq(U.QF.scanState().running, true, "an empty list is not taken as the scan")
  U.advance(60)
  ok(U.said("scan failed"), "then the scan fails"); eq(U.QF.db.snap.F, snap, "the snapshot kept")
  eq(next(U.QF.db.sales.F), nil, "nothing booked as sold")
end)

T("a scan that reads under half the last one's listings pairs nothing and replaces the snapshot", function()
  local U = login(newWorld(nil))
  U.fire("AUCTION_HOUSE_SHOW")
  U.rows = fillers()
  U.QF.startScan(); runScan(U)
  U.advance(901)
  U.rows = { fillers()[1], fillers()[2], fillers()[3], fillers()[4], fillers()[5], fillers()[6], fillers()[7],
    fillers()[8], fillers()[9], fillers()[10], fillers()[11], fillers()[12], fillers()[13], fillers()[14] } -- 14 of 30
  U.QF.startScan(); runScan(U)
  eq(next(U.QF.db.sales.F), nil, "16 missing listings are no sales"); eq(U.QF.scanPair, nil, "a first scan")
  eq(U.QF.db.snap.F.n, 14, "replaced"); eq(point(U, "2000").early, 0)
  U.advance(901)
  U.rows = fillers() -- 15 of 30 would pair: here the 14 pair, 16 are new
  U.QF.startScan(); runScan(U)
  eq(U.QF.scanPair.sales, 0); eq(point(U, "2000").new, 16)
  U.advance(901)
  U.rows = { unpack(fillers(), 1, 15) } -- exactly half of the last scan's 30
  U.QF.startScan(); runScan(U)
  ok(U.QF.scanPair, "exactly half pairs")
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
login(H)
local HT = math.floor(H.time / 86400)
local function earlier(n, min, count)
  local p = {}
  for i = n, 1, -1 do p[#p + 1] = { d = HT - i, min = min, med = min, n = count, s = 0, early = 0, late = 0, new = 0 } end
  return H.Core.encode(p)
end

-- scanRows plus six listings each at the going price: the own-prices layer counts (6+ listings left), so the
-- cheap rows have a fair value with Some evidence. The extras stay in every later scan of these tests.
local function dealRows()
  -- without 3842's two 4000 listings: next to its 40000 ones they would vary a lot (layer 2's spread is per listing)
  local rows = without(named(scanRows()), function(r) return r.id == 3842 and r.buyout == 4000 end)
  for _ = 1, 6 do
    rows[#rows + 1] = { id = 7414, q = 2, count = 1, buyout = 90000, left = 4, link = link(7414, "Infiltrator Pants of the Eagle", 12718) }
    rows[#rows + 1] = { id = 3842, q = 2, count = 1, buyout = 40000, left = 4, link = link(3842, "Green Iron Leggings") }
    rows[#rows + 1] = { id = 5500, q = 2, count = 5, buyout = 250000, left = 4, link = link(5500, "Misc Stack") }
  end
  return named(rows)
end

local scan2Log, scan2End
T("a scan writes no deal, flood or hour list (phase 5 retired them); old ones go at load; its commit reads no fair value", function()
  local db = H.QF.db
  db.h.F["3842"], db.h.F["5500"], db.h.F["2000"] = earlier(3, 40000, 9), earlier(3, 50000, 7), earlier(3, 1000, 10)
  db.h.F["7414"] = earlier(3, 90000, 8)
  H.vendor[3842], H.base[3842] = 500, "Green Iron Leggings"
  H.fire("AUCTION_HOUSE_SHOW")
  H.rows = dealRows()
  H.QF.startScan(); runScan(H)
  eq(db.scanDeals, nil); eq(db.flooded, nil); eq(db.hours, nil)
  eq(H.QF.hours, nil, "QF.hours gone"); eq(H.QF.observed, nil); eq(H.QF.mineAt, nil); eq(H.Core.pushTop, nil); eq(H.Core.floodRatio, nil)
  eq(H.Core.hourAdd, nil); eq(H.Core.hourTotals, nil)
  -- a second scan within 30 min: the pair's counters still go into the history point
  H.advance(1000)
  local rows = dealRows()
  table.remove(rows, 1) -- 7414:b12718's 9000 listing gone with time left: early
  rows[#rows + 1] = { id = 5500, q = 2, count = 5, buyout = 9000, left = 4, link = link(5500, "Misc Stack"), name = "Misc Stack" } -- new
  rows[#rows + 1] = PET
  H.rows = rows
  scan2Log = apiLog(H)
  H.QF.onScanDone(function() scan2End = scan2End or #scan2Log end) -- the scan's end, before the job it restarts
  local fair, priced = H.QF.fair, 0
  H.QF.fair = function(...) priced = priced + 1; return fair(...) end
  H.QF.startScan(); runScan(H)
  H.QF.fair = fair
  eq(priced, 0, "no fair value per key: the judge phase is gone")
  eq(point(H, "7414").early, 1, "early"); eq(point(H, "5500").new, 1, "new")
  eq(db.scanDeals, nil); eq(db.hours, nil)
  -- an old file's lists are removed at load
  local W = newWorld({ scanDeals = { t = 1, house = "F", list = {} }, flooded = { t = 1, house = "F", list = {} },
    hours = { F = { [1] = { m = "" } }, G = {} }, dismissed = { ["TRAP:x"] = "1|x" } })
  login(W)
  eq(W.QF.db.scanDeals, nil); eq(W.QF.db.flooded, nil); eq(W.QF.db.hours, nil); eq(W.QF.db.dismissed, nil)
end)

T("no API call per row or key beyond the reads the scan already made", function()
  local log = scan2Log
  local last = 0
  for i = 1, scan2End do
    local name = log[i]
    if name:find("Replicate") or name:find("C_Item") then last = i end
  end
  local after = tally(log, last + 1, scan2End)
  for name, n in pairs(after) do ok(false, "commit / factors / apply / finish called " .. name .. " x" .. n) end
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

T("closing the AH while the scan commits its keys does not abort it", function()
  local commitDay, fired = H.Core.commitDay, false
  H.Core.commitDay = function(...)
    if not fired then fired = true; H.fire("AUCTION_HOUSE_CLOSED") end
    return commitDay(...)
  end
  H.advance(900)
  H.rows = named(scanRows())
  H.printed = {}
  H.QF.startScan(); runScan(H)
  H.Core.commitDay = commitDay
  ok(fired, "committing"); eq(H.said("aborted"), nil, "not aborted"); ok(H.said("Scan done"), "finished")
  eq(H.QF.db.snap.F.t, H.QF.db.lastScan, "the snapshot saved")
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

T("the commit stays sliced", function()
  H.fire("AUCTION_HOUSE_SHOW")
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
  local commitDay, committed = H.Core.commitDay, 0
  H.Core.commitDay = function(...) H.ms, committed = H.ms + 1, committed + 1; return commitDay(...) end -- 1 ms per committed key
  H.QF.startScan()
  local worst = runScan(H)
  H.Core.commitDay = commitDay
  eq(worst <= 5, true, "worst frame " .. worst .. " ms within the 5 ms budget")
  eq(committed >= 82, true, "every item committed: " .. committed)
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
  login(P)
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
  login(P)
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
  login(P)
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

T("level check: counted per scan over cached items with a required level; lvlMode at 95% of 50+; the /qf stats items line", function()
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
  db.lvlCheck = { n = 49, req = 49, ilvl = 0 }; eq(QF.lvlMode(), nil, "under 50 items: lvl unused")
  db.lvlCheck = { n = 100, req = 94, ilvl = 0 }; eq(QF.lvlMode(), nil, "94%: unused")
  db.lvlCheck = { n = 100, req = 0, ilvl = 95 }; eq(QF.lvlMode(), "ilvl")
  db.lvlCheck = { n = 100, req = 0, ilvl = 94 }; eq(QF.lvlMode(), nil, "94% item level: unused too")
  db.lvlCheck = nil
  for i = 1, 62 do ITEMS[40000 + i] = nil end
end)

-- plate legs (group 4.4.7.2): required levels in the 5th field, item level 5 more; x.p: its one listing at the last
-- scan (now), without a suffix (group 0), as the gear model reads it; extra: more history strings
local function plateWorld(meds, extra)
  local today = math.floor(1795549090 / 86400)
  local items, h, snap = {}, { ["1"] = today .. ":1:1:1:0:0:0:0" }, {}
  for id, x in pairs(meds) do items[id] = "4:4:" .. (x.inv or 7) .. ":2:" .. x.req .. ":" .. (x.req + 5) .. "::" end
  for k, v in pairs(extra or {}) do h[k] = v end
  local P = fixWorld({ items = items, h = { F = h, G = {} } })
  for id, x in pairs(meds) do if x.p then snap[tostring(id)] = "0=" .. P.Core.b36(x.p * 4) end end
  P.QF.db.snap.F = { t = 1795549090, n = 1, u = "", i = snap }
  P.QF.fairChanged()
  P.colorblind = true -- money in letters
  return P
end

T("gear's fair value glue: similar items from db.items within 3 levels with your suffix, the judged item left out, each once; the keys memo wiped by scans, logs and a new day", function()
  local P = plateWorld({ [50000] = { req = 50 }, -- the judged item: never one of its own similar items
    [50001] = { req = 47, p = 70000 }, [50002] = { req = 52, p = 80000 }, [50003] = { req = 53, p = 50000 },
    [50004] = { req = 49, p = 100000 }, [50005] = { req = 54, p = 1 }, -- 4 levels away
    [50006] = { req = 50 }, -- nothing listed
    [50007] = { req = 50, p = 1, inv = 6 } }) -- another slot
  local QF = P.QF
  local f = QF.fair("50000", 50000, nil, nil)
  eq(f.gear, true); eq(f.name, "0", "no suffix"); eq(f.nsim, 4, "47, 49, 52 and 53"); eq(f.simRange, "req. 47-53")
  eq(f.range, "req. 47-53"); eq(f.layer, "similar")
  eq(f.v, 74800, "their middle: sqrt(70000 x 80000) = 74,833"); eq(f.ev, "Some", "4 similar items with your suffix")
  eq(f.w, 4, "listings' worth: 4 similar, none of this key")
  eq(QF.fairSources(f), "4 similar items without a suffix (req. 47-53)")
  eq(QF.fairSources(f, true), "Mostly similar items without a suffix (80%): 4 items, req. 47-53, middle 7g 48s 33c · "
    .. "other suffixes 20%")
  local snap = QF.db.snap.F.i
  snap["50001"] = "0=" .. P.Core.b36(170000 * 4)
  eq(QF.fair("50000", 50000).v, 74800, "memoized until something changes")
  QF.fire(QF.onScanDone)
  eq(QF.fair("50000", 50000).v, 89400, "a scan wipes the memos: 80000 and 100000")
  snap["50003"] = "0=" .. P.Core.b36(40000 * 4)
  eq(QF.fair("50000", 50000).v, 89400, "memoized")
  QF.logEvent({ e = "post", name = "Plate Legs", key = "50000", amt = 1 })
  eq(QF.fair("50000", 50000).v, 89400, "a post wipes the memos (170000, 80000, 40000, 100000: the middle two)")
  snap["50004"] = "0=" .. P.Core.b36(10 * 4)
  QF.logEvent({ e = "buy", name = "Plate Legs", key = "50000", amt = 1 })
  eq(QF.fair("50000", 50000).v, 89400, "a buy changes no outcome: still memoized")
  snap["50004"] = "0=" .. P.Core.b36(90000 * 4)
  P.time = P.time + 86400
  eq(QF.fair("50000", 50000).v, 84800, "a new UTC day wipes the memos: 80000 and 90000")
  P.time = P.time - 86400
  local fi = QF.fair("50000", 50000, nil, nil, QF.factsFor(50000, { itemID = 50000, itemLevel = 99 }))
  eq(fi.range, "req. 47-53", "a known required level is never replaced by item level")
  -- one listing of this item: the item drives it; judged at that price (a Snipe row), the listing leaves its own view
  snap["50000"] = "0=" .. P.Core.b36(60000 * 4)
  QF.fairChanged()
  f = QF.fair("50000", 50000)
  eq(f.layer, "item"); eq(f.key.n, 1); eq(f.key.scan, true); eq(f.v, 71300, "shrunk half way: sqrt(60000 x 84853)")
  eq(QF.fairSources(f), "this item without a suffix: 1 listed from 6g 00s")
  eq(QF.fair("50000", 50000, nil, 60000).v, 84800, "judged at 60000: the similar items alone")
  eq(QF.fair("50000", 50000, nil, 59900).v, 71300, "another price leaves nothing out")
end)

T("similar items: the level window is QF.ctx's simX (a search's own), else opt.sim; one keys memo for every window", function()
  local P = plateWorld({ [50000] = { req = 50 }, [50001] = { req = 47, p = 70000 }, [50002] = { req = 52, p = 80000 },
    [50003] = { req = 53, p = 50000 }, [50004] = { req = 49, p = 100000 }, [50005] = { req = 54, p = 90000 } }) -- 4 away
  local QF = P.QF
  eq(QF.ctx().simX, 3, "opt.sim"); eq(QF.ctx(5).simX, 5, "a search's own")
  local f3, f5 = QF.fair("50000", 50000, QF.ctx(3)), QF.fair("50000", 50000, QF.ctx(5))
  eq(f3.nsim, 4, "within 3: 47, 49, 52 and 53"); eq(f3.range, "req. 47-53"); eq(f3.simRange, "req. 47-53")
  eq(f5.nsim, 5, "within 5: 54 counts too"); eq(f5.range, "req. 45-55"); eq(f5.simRange, "req. 47-54")
  eq(f3.v, 74800); eq(f5.v, 79900, "the middle of 5: 80000 through a logarithm is 79,999.99..., to the silver")
  QF.db.opt.sim = 5
  eq(QF.fair("50000", 50000).range, "req. 45-55", "the default window follows opt.sim")
  QF.db.opt.sim = 3
end)

T("QF.money: Core.money's parts with 10 px coins, or the letters in colour-blind mode", function()
  local W = newWorld()
  login(W)
  local QF = W.QF
  local n = W.count("GetCVarBool")
  W.colorblind = false
  eq(QF.money(26969, "exact"), "2|A:coin-gold:10:10|a 69|A:coin-silver:10:10|a 69|A:coin-copper:10:10|a")
  eq(QF.money(-12400, "signed"), "-1|A:coin-gold:10:10|a 24|A:coin-silver:10:10|a", "the sign first, ASCII")
  W.colorblind = true
  eq(QF.money(26969, "exact"), "2g 69s 69c"); eq(QF.money(15025330, "table"), "1,502g"); eq(QF.money(9000, "price"), "90s 00c")
  eq(QF.money(0, "signed"), "+0s")
  eq(W.count("GetCVarBool"), n + 6, "read per call"); eq(W.calls[#W.calls][1], "colorblindMode", "the CVar GetMoneyString reads")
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
  eq(QF.fairWhy({ has = true, no = 0 }), "No price: no listings"); eq(QF.fairWhy({ has = true, no = 3 }), "No price: 3 listings")
  -- gear (Sell spec 23.4): by your suffix
  eq(QF.fairWhy({ gear = true, name = "of the Knight", why = "none" }), "No price: nothing of the Knight in 3 days")
  eq(QF.fairWhy({ gear = true, name = "of the Knight", why = "vary" }), "No price: prices of the Knight vary a lot")
  eq(QF.fairWhy({ gear = true, name = "0", why = "none" }), "No price: nothing without a suffix in 3 days")
  eq(QF.fairWhy({ gear = true, name = "of the Knight", why = "noscan" }), "No price · no scan yet")
  local lofty = { wm = 4, nm = 4, wo = 3, no = 3, ws = 0, ns = 0, range = "req. 47-53" }
  eq(QF.fairSources(lofty), "4 similar items, 3 listings")
  eq(QF.fairSources(lofty, true), "4 similar items (req. 47-53), 3 listings at your last scan")
  eq(QF.fairSources({ wm = 0, wo = 10, no = 12, ws = 0 }), "12 listings", "the listings counted, not their capped weight")
  eq(QF.fairSources({ wm = 15, nm = 20, wo = 0, ws = 0 }), "20 similar items", "the similar items counted, not their capped weight")
  eq(QF.fairSources({ wm = 0, wo = 0, ws = 3, ns = 1, vary = true }), "1 sale, prices vary a lot")
  -- gear: the layer that drove it, every number from f (the screenshot's case, its browse row 2 min ago)
  P.colorblind = true
  local now = QF.now()
  local item = { gear = true, name = "of the Knight", v = 83400, layer = "item", s2 = 0.5, s1 = 0.37, s0 = 0.13, nsim = 3,
    simRange = "req. 52-58", mid = 101900, own = { ne = 0 },
    key = { prices = { 68300 }, n = 3, t = now - 120, outs = { { out = "expired", ask = 125700 }, { out = "expired", ask = 125700 } } } }
  eq(QF.fairSources(item), "this item of the Knight: 3 listed from 6g 83s", "expiries the value did not use are not named")
  eq(QF.fairSources(item, true), "Mostly this item of the Knight (50%): 3 listed from 6g 83s, checked 2 min ago · similar items "
    .. "of the Knight 37% (3, req. 52-58) · other suffixes 13%")
  item.key = { prices = { 94900, 94900 }, n = 2, t = now - 17 * 3600, scan = true, outs = { { out = "sold", ask = 46600 },
    { out = "sold", ask = 52000 }, { out = "expired", ask = 125700 }, { out = "cancel", ask = 125800 } } }
  item.own.ne = 2
  eq(QF.fairSources(item), "this item of the Knight: 2 listed from 9g 49s; you sold 2; 2 of your posts expired or were cancelled from 12g 57s")
  eq(QF.fairSources(item, true), "Mostly this item of the Knight (50%): 2 listed from 9g 49s at your last scan, 17 h ago · "
    .. "similar items of the Knight 37% (3, req. 52-58) · other suffixes 13%. You sold 2 here (from 4g 66s). 2 of your posts "
    .. "expired or were cancelled from 12g 57s, so it stays under that")
  item.own.ne = 1
  eq(QF.fairSources(item), "this item of the Knight: 2 listed from 9g 49s; you sold 2; 1 of your posts expired at 12g 57s",
    "the cheapest one used: the expiry, not the cancel")
  item.key.outs[3].ask = 125900
  eq(QF.fairSources(item), "this item of the Knight: 2 listed from 9g 49s; you sold 2; 1 of your posts was cancelled at 12g 58s")
  item.key, item.own.ne = { outs = { { out = "expired", ask = 30000 } } }, 1
  eq(QF.fairSources(item), "this item of the Knight: 1 of your posts expired at 3g 00s", "no listings: the outcomes alone")
  eq(QF.fairSources(item, true):match("^(.-) · "), "Mostly this item of the Knight (50%): your posts")
  item.key, item.own.ne = { outs = { { out = "seen", ask = 30000 } } }, 0
  eq(QF.fairSources(item, true):match("^(.-) · "), "Mostly this item of the Knight (50%): sales seen",
    "no listing, only sales your scans saw: those, not your posts")
  local sim = { gear = true, name = "of the Knight", v = 101900, layer = "similar", s2 = 0.2, s1 = 0.72, s0 = 0.08, nsim = 1,
    mid = 101900, simRange = "req. 52", key = { prices = { 99000 }, n = 1, t = now - 60, scan = true } }
  eq(QF.fairSources(sim), "1 similar item of the Knight (req. 52)")
  eq(QF.fairSources(sim, true), "Mostly similar items of the Knight (72%): 1 item, req. 52, middle 10g 19s · this item 20% "
    .. "(1 listed from 9g 90s at your last scan, 1 min ago) · other suffixes 8%")
  local other = { gear = true, name = "0", v = 50000, layer = "other", s2 = 0, s1 = 0, s0 = 1, nsim = 0, factor = 1 }
  eq(QF.fairSources(other), "other suffixes, scaled to no suffix")
  eq(QF.fairSources(other, true), "Mostly other suffixes of this and similar items, scaled to no suffix", "no factor words for none")
  eq(QF.fairSources({ gear = true, name = "of the Knight", why = "none" }), "No price: nothing of the Knight in 3 days")
end)

T("keyFacts: the judged key's own sales, the sales seen and the expiries the value used, each counted with its low", function()
  local QF = fixWorld(nil).QF
  local f = { own = { ne = 2 }, key = { outs = { { out = "sold", ask = 52000 }, { out = "sold", ask = 46600 },
    { out = "seen", ask = 30000 }, { out = "seen", ask = 29000 }, { out = "seen", ask = 31000 }, { out = "expired", ask = 200000 },
    { out = "cancel", ask = 125800 }, { out = "expired", ask = 125700 } } } }
  local x = QF.keyFacts(f)
  eq(x.ns, 2, "yours sold"); eq(x.lo, 46600, "their lowest")
  eq(x.nv, 3, "seen sold"); eq(x.lv, 29000, "their lowest")
  eq(x.ne, 2, "the expiries the value used: own.ne")
  eq(#x.ex .. ": " .. x.ex[1].ask .. " " .. x.ex[1].out .. ", " .. x.ex[2].ask .. " " .. x.ex[2].out, "2: 125700 expired, 125800 cancel",
    "the cheapest ne of them, cheapest first")
  local none = QF.keyFacts({ gear = true })
  eq(none.ns .. none.nv .. none.ne .. #none.ex, "0000", "no key: nothing"); eq(none.lo, nil); eq(none.lv, nil)
end)

T("the scan wipes the fair-value memos at its commit end, so a fair value after it judges similar items at today's prices", function()
  local meds = { [60000] = { req = 50 } }
  for i = 1, 6 do meds[60000 + i] = { req = 50, p = 100000 } end
  local P = plateWorld(meds)
  local QF = P.QF
  QF.db.snap.F.t = P.time - 86400 -- yesterday's scan
  for i = 0, 6 do ITEMS[60000 + i], INV[60000 + i] = 4, 7 end
  P.env.C_Item.GetItemInfoInstant = function(id) if ITEMS[id] then return id, "", "", "", 0, ITEMS[id], id >= 60000 and 4 or 0 end end
  eq(QF.fair("60000", 60000).v, 100000, "yesterday's listings of its similar items, memoized now")
  P.fire("AUCTION_HOUSE_SHOW")
  local rows = { item(60000, 20000) }
  for i = 1, 6 do rows[#rows + 1] = item(60000 + i, 50000) end
  P.rows = rows
  QF.startScan(); runScan(P)
  eq(QF.fair("60000", 60000, nil, 20000).v, 49900, "today's listings of its 6 similar items (its own is the judged one), not the memo's 100000")
  for i = 0, 6 do ITEMS[60000 + i], INV[60000 + i] = nil, nil end
end)

-- Phase 2a: the snapshot, sales, layer 2, suffix factors, the upkeep and the index ---------------------------------
local function dump(v) -- a table as one string, keys sorted
  if type(v) ~= "table" then return type(v) == "string" and ("%q"):format(v) or tostring(v) end
  local keys, out = {}, {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. dump(v[k]) end
  return "{" .. table.concat(out, ",") .. "}"
end
local function row(id, name, bonus, price, left)
  return { id = id, q = 2, count = 1, buyout = price, left = left or 4, link = link(id, name, bonus), name = name }
end
local function plus(rows, extra) for _, r in ipairs(extra) do rows[#rows + 1] = r end return rows end
local function lofty(sfx, bonus, price, left) return row(14928, "Lofty Legguards " .. sfx, bonus, price, left) end

T("2a /reload acceptance: every listing's suffix read back; a sale of one suffix while another relists", function()
  ITEMS[14928] = 4
  for _, gap in ipairs({ 3600, 1000 }) do
    local W = login(newWorld(nil))
    W.fire("AUCTION_HOUSE_SHOW")
    local scan1 = plus({ lofty("of the Defender", 12754, 26969, 4), lofty("of the Wolf", 12726, 26969, 4),
      lofty("of the Bear", 12722, 70000, 3) }, fillers())
    W.rows = scan1
    W.QF.startScan(); runScan(W)
    local db, t0 = W.QF.db, W.QF.db.lastScan
    eq(db.snap.F.i["14928"], "b12722=601u;b12726=2b8n;b12754=2b8n", "the spec's string")
    local R = newWorld(db) -- a /reload: the files again on the same saved table
    R.time = W.time
    login(R)
    local want = {}
    for _, r in ipairs(scan1) do
      local key, hk = R.Core.keyFromLink(r.link), tostring(r.id)
      local g = key:match("^%d+:(.+)$") or "0"
      want[hk] = want[hk] or {}
      want[hk][g] = want[hk][g] or {}
      table.insert(want[hk][g], math.floor(r.buyout / r.count) * 4 + R.Core.bandOf(r.left))
    end
    for hk, groups in pairs(want) do
      local got = R.Core.snapDecode(db.snap.F.i[hk])
      for g, list in pairs(groups) do
        table.sort(list)
        eq(table.concat(got[g] or {}, ","), table.concat(list, ","), "read back " .. hk .. " " .. g)
      end
      for g in pairs(got) do ok(groups[g], "an extra group " .. g) end
    end
    R.fire("AUCTION_HOUSE_SHOW")
    R.time = t0 + gap
    R.rows = plus({ lofty("of the Wolf", 12726, 24000, 4), lofty("of the Bear", 12722, 70000, 3) }, fillers())
    R.QF.startScan(); runScan(R)
    local today, p = R.QF.today(), point(R, "14928")
    eq(db.sales.F["14928"], today .. ":26969:b12754", gap .. ": the Defender sold; the Wolf relisted; the Bear stayed")
    eq(db.snap.F.i["14928"], "b12722=601u;b12726=222r")
    local f = R.QF.fair("14928", 14928)
    eq(f.ns, 1); eq(f.ws, 3); ok(R.QF.fairSources(f):find("1 sale", 1, true), "the sale reaches the fair value")
    if gap == 3600 then
      eq(p.early .. p.late .. p.new, "000", "counters only within 30 min")
    else
      eq(p.early .. p.late .. p.new, "101", "within 30 min: early 1 (the Defender), new 1 (the Wolf at 24000)")
    end
  end
end)

T("2a gap rules end to end: an hour sees long listings sell; 50,000 s none; a first scan at G pairs nothing", function()
  local W = login(newWorld(nil))
  W.fire("AUCTION_HOUSE_SHOW")
  local three = { row(3842, "Green Iron Leggings", nil, 5000, 3), row(9774, "Late Loader", nil, 6000, 2),
    row(5500, "Misc Stack", nil, 7000, 4) } -- bands 2 (2 h+), 1 (30 min+), 3 (12 h+)
  W.rows = plus(fillers(), three)
  W.QF.startScan(); runScan(W)
  W.time = W.QF.db.lastScan + 3600
  W.rows = fillers()
  W.QF.startScan(); runScan(W)
  local db, today = W.QF.db, W.QF.today()
  eq(db.sales.F["3842"], today .. ":5000", "band 2 at 1 h: sold"); eq(db.sales.F["5500"], today .. ":7000", "band 3: sold")
  eq(db.sales.F["9774"], nil, "band 1 at 1 h: it may have expired")
  W.advance(901); W.rows = plus(fillers(), three)
  W.QF.startScan(); runScan(W)
  W.time = W.QF.db.lastScan + 50000
  W.rows = fillers()
  W.QF.startScan(); runScan(W)
  eq(#W.Core.salesList(db.sales.F["5500"], W.QF.today()), 1, "50,000 s: even a very long listing may have expired")
  eq(#W.Core.salesList(db.sales.F["3842"], W.QF.today()), 1); eq(W.QF.scanPair.sales, 0)
  local fSnap = db.snap.F
  W.map = 1446
  W.advance(901); W.rows = fillers()
  W.QF.startScan(); runScan(W)
  eq(W.QF.scanPair, nil, "a first scan at G"); eq(next(db.sales.G), nil); eq(db.snap.G.n, 30, "a G snapshot written")
  eq(db.snap.F, fSnap, "F's untouched")
  W.map = 1456
end)

T("2a own listings: a vanish at an open post's ask or a recent sale's ask is yours, not a sale", function()
  local W = login(newWorld(nil))
  W.fire("AUCTION_HOUSE_SHOW")
  W.QF.ledger = function() return { asks = { [3842] = { 5000 } }, sales = { [9774] = { 6000 } } } end
  W.rows = plus(fillers(), { row(3842, "Green Iron Leggings", nil, 5000), row(9774, "Late Loader", nil, 6000),
    row(5500, "Misc Stack", nil, 7000), row(3842, "Green Iron Leggings", nil, 5000) })
  W.QF.startScan(); runScan(W)
  W.advance(901); W.rows = fillers()
  W.QF.startScan(); runScan(W)
  local db = W.QF.db
  eq(db.sales.F["3842"], W.QF.today() .. ":5000", "two vanished at your one open post's ask: one is yours, one a sale")
  eq(db.sales.F["9774"], nil, "your sale's ask (its mail is the record)")
  eq(db.sales.F["5500"], W.QF.today() .. ":7000", "someone else's")
  W.QF.ledger = nil
end)

T("phase 3 (185): your own cancel is not a sale; without the cancel it is; a cancel read before the old scan shields nothing", function()
  local function pair(cancels, cancelT)
    local W = login(newWorld(nil))
    W.fire("AUCTION_HOUSE_SHOW")
    W.rows = plus(fillers(), { row(3842, "Green Iron Leggings", nil, 39900, 3) }) -- band 3: 12 h+ left
    W.QF.startScan(); runScan(W)
    local t0 = W.QF.db.lastScan
    -- the cancel mail read between the scans (cancelT after the old scan), or before it
    W.QF.ledger = function() return { asks = {}, sales = {}, cancels = cancels and { [3842] = { { ask = 39900, t = t0 + cancelT } } } or {} } end
    W.advance(901); W.rows = fillers()
    W.QF.startScan(); runScan(W)
    local got = W.QF.db.sales.F["3842"]
    W.QF.ledger = nil
    return got, W
  end
  local got, W = pair(true, 60)
  eq(got, nil, "your cancelled listing vanished: no sale stored")
  got, W = pair(false)
  eq(got, W.QF.today() .. ":39900", "the same vanish without your cancel: a sale")
  got, W = pair(true, -60)
  eq(got, W.QF.today() .. ":39900", "a cancel read before the old scan (its listing wasn't in it) shields a stranger's")
  -- QF.ctx carries them from QF.ledger(): Mail.lua's r.cancels by itemID
  local X = login(newWorld(nil))
  X.QF.ledger = function() return { asks = {}, sales = {}, cancels = { [1] = { { ask = 5, t = 1 } } } } end
  eq(X.QF.ctx().cancels[1][1].ask, 5, "QF.ctx adds cancels")
  X.QF.ledger = nil
end)

-- Ledger 226: a row a scan could not read protects its price, not its whole item, so items pair (two-scan fixture)
local function unreadRow(id, price, left) return { id = id, q = 2, count = 1, buyout = price, left = left or 4, missing = true } end
local GIL = "Green Iron Leggings"

T("226 two scans pair next to unread rows: a sale, a relist, a late one; your post and the unread rows are never sold or new", function()
  local W = login(newWorld(nil))
  W.fire("AUCTION_HOUSE_SHOW")
  W.QF.ledger = function() return { asks = { [3842] = { 8000 } }, sales = {}, cancels = {} } end
  W.rows = plus(fillers(), { row(3842, GIL, nil, 5000), row(3842, GIL, nil, 6000), unreadRow(3842, 7000),
    row(3842, GIL, nil, 8000), row(3842, GIL, nil, 8500), row(9774, "Late Loader", nil, 4000),
    row(5500, "Misc Stack", nil, 3000, 1), row(5500, "Misc Stack", nil, 3500) })
  W.QF.startScan(); runScan(W)
  local db = W.QF.db
  eq(db.snap.F.u, "3842:7000", "the unread row's unit price")
  local p0 = point(W, "3842")
  -- 1,000 s later: 5000 sold; 6000 still up but unread now; 7000 read now; your 8000 gone; 8500 up, its link gives no key
  -- (unread at its price, read in the main pass: before the retry's 6000); 9774 reposted at 4500
  -- (a cancel and repost); 5500's Short listing gone (it may have expired)
  W.advance(1000)
  W.rows = plus(fillers(), { unreadRow(3842, 6000), row(3842, GIL, nil, 7000),
    { id = 3842, q = 2, count = 1, buyout = 8500, left = 4 }, row(9774, "Late Loader", nil, 4500),
    row(5500, "Misc Stack", nil, 3500) })
  W.QF.startScan(); runScan(W)
  local today = W.QF.today()
  eq(db.sales.F["3842"], today .. ":5000", "the one sale, next to an unread row")
  eq(W.QF.scanPair.sales, 1, "the pair ran: neither the unread 6000 and 8500 nor your 8000 is a sale")
  local p = point(W, "3842")
  eq((p.early - p0.early) .. (p.new - p0.new) .. (p.late - p0.late), "100", "early 1; the 7000 read now is not new")
  eq(db.sales.F["9774"], nil, "a vanish whose group has a new listing is a relist")
  eq(point(W, "9774").new, 1, "the repost is new")
  eq(db.sales.F["5500"], nil); eq(point(W, "5500").late, 1, "a Short listing gone within 30 min: late, never sold")
  eq(db.snap.F.u, "3842:6000.8500", "both unread rows, a row with no key too, prices ascending")
  -- 1,000 s on, everything read again: the 6000 is not new and nothing is sold
  p0 = point(W, "3842")
  W.advance(1000)
  W.rows = plus(fillers(), { row(3842, GIL, nil, 6000), row(3842, GIL, nil, 7000), row(9774, "Late Loader", nil, 4500),
    row(5500, "Misc Stack", nil, 3500) })
  W.QF.startScan(); runScan(W)
  eq(point(W, "3842").new, p0.new, "the unread row read again is not new"); eq(W.QF.scanPair.sales, 0)
  eq(db.snap.F.u, "", "no unread row")
  W.QF.ledger = nil
end)

T("226 an unread row with no price, or a snapshot saved before prices were kept, pairs nothing for that item", function()
  local W = login(newWorld(nil))
  W.fire("AUCTION_HOUSE_SHOW")
  W.rows = plus(fillers(), { row(3842, GIL, nil, 5000), unreadRow(3842, nil), row(9774, "Late Loader", nil, 4000) })
  W.QF.startScan(); runScan(W)
  local db = W.QF.db
  eq(db.snap.F.u, "3842:?", "a price unknown")
  W.advance(1000)
  W.rows = fillers()
  W.QF.startScan(); runScan(W)
  eq(db.sales.F["3842"], nil, "the item is not paired after a scan with an unknown price")
  eq(db.sales.F["9774"], W.QF.today() .. ":4000", "the others are")
  -- a saved u from before (ids only) reads as unknown: that item waits one scan
  W.advance(1000)
  W.rows = plus(fillers(), { row(3842, GIL, nil, 5000), row(9774, "Late Loader", nil, 4000) })
  W.QF.startScan(); runScan(W)
  db.snap.F.u = "3842"
  W.advance(1000)
  W.rows = fillers()
  W.QF.startScan(); runScan(W)
  eq(db.sales.F["3842"], nil, "a legacy entry pairs nothing")
  eq(#W.Core.salesList(db.sales.F["9774"], W.QF.today()), 2, "the item not on the list pairs")
  eq(db.snap.F.u, "", "rewritten in the new form")
  -- this scan's unread row with no price: the last scan's 5000 is gone, but the item is not paired
  W.advance(1000)
  W.rows = plus(fillers(), { row(3842, GIL, nil, 5000), row(9774, "Late Loader", nil, 4000) })
  W.QF.startScan(); runScan(W)
  W.advance(1000)
  W.rows = plus(fillers(), { unreadRow(3842, nil) })
  W.QF.startScan(); runScan(W)
  eq(db.sales.F["3842"], nil, "an unknown price this scan: not paired either")
  eq(#W.Core.salesList(db.sales.F["9774"], W.QF.today()), 3, "the others pair")
  eq(db.snap.F.u, "3842:?")
end)

T("2a layers 1 and 2 from scan data: the snapshot's listings less asks and the judged one; snipes stored, not valued", function()
  local W = login(newWorld(nil))
  W.fire("AUCTION_HOUSE_SHOW")
  local five = {}
  for i = 0, 4 do five[#five + 1] = row(3842, "Green Iron Leggings", nil, 10000 + i * 1000) end
  W.rows = plus(plus(fillers(), five), { row(3842, "Green Iron Leggings", nil, 4000), row(3842, "Green Iron Leggings", nil, 11500) })
  W.QF.startScan(); runScan(W)
  W.advance(901); W.rows = plus(fillers(), five) -- the 4000 (under half the listing value) and the 11500 sold
  W.QF.startScan(); runScan(W)
  local QF, db, today = W.QF, W.QF.db, W.QF.today()
  eq(db.sales.F["3842"], today .. ":4000," .. today .. ":11500", "both stored")
  eq(#QF.snapListed("F", "3842", today), 5)
  local c = QF.ctx()
  local f = QF.fair("3842", 3842, c, 10000)
  eq(f.no, 4, "5 listed less the judged one"); eq(f.wo, 4); eq(f.ns, 1, "the 4000 snipe is not in the value")
  c.asks = { [3842] = { 13000 } } -- (an ask at 12000 would also skip the day whose median it is)
  QF.fairChanged()
  f = QF.fair("3842", 3842, c, 11000)
  eq(f.no, 3, "less your open post and the judged listing"); eq(f.wo, 3)
  eq(QF.fair("3842", 3842, c, 99999).no, 4, "a price not listed removes nothing")
  db.snap.F.t = db.snap.F.t - 3 * 86400 -- a snapshot older than 3 days
  QF.fairChanged()
  eq(QF.snapListed("F", "3842", today), nil)
  eq(QF.fair("3842", 3842, c, 11000).no, 4, "phase 1's rule: the newest point's 5 listings less your one post")
end)

T("Sell focus (V2_SELL_FOCUS_SPEC 7.2, 7.3): ctx().mine is your posts up at the scan; similarListings marks, never removes; the own layer leaves Yours out", function()
  local W = login(newWorld(nil))
  W.fire("AUCTION_HOUSE_SHOW")
  local six = {}
  for i = 0, 4 do six[#six + 1] = row(3842, "Green Iron Leggings", nil, 10000 + i * 1000) end
  six[#six + 1] = row(3842, "Green Iron Leggings", nil, 12000) -- a second listing at 12000: a stranger's
  W.rows = plus(fillers(), six)
  W.QF.startScan(); runScan(W)
  local QF, db = W.QF, W.QF.db
  local T0, L = db.snap.F.t, link(3842, "Green Iron Leggings")
  local function lg(e, dt, amt, dur)
    db.log[#db.log + 1] = { e = e, t = T0 + dt, name = "Green Iron Leggings", key = "3842", link = L, amt = amt, qty = 1, dur = dur,
      house = "F" }
  end
  lg("buy", -7200, 5000); lg("post", -3600, 12000, 2) -- an 8 h post an hour before the scan: up at it
  lg("buy", -7100, 5000); lg("post", 60, 13000, 2) -- one posted after the scan
  lg("buy", -7000, 5000); lg("post", -30000, 11000, 1); lg("expired", -22000) -- a 2 h post that ran out long before
  -- Mail.lua is not loaded here: QF.ledger() as it builds events and the open asks (both 8 h posts are still open)
  local LG = W.ns.Ledger
  local led = { events = LG.sortEvents(db.log), asks = { [3842] = { 12000, 13000 } }, sales = {}, cancels = {} }
  QF.ledger = function() return led end
  QF.fairChanged()
  local c = QF.ctx()
  local mine = c.mine[3842]
  ok(mine, "yours at the scan, by itemID")
  eq(table.concat(mine.prices, ","), "12000", "only the post up at the scan"); eq(mine.at["0:12000"], 1, "its part and price")
  local list, n, marked = QF.similarListings(3842, QF.factsFor(3842), 3, c).list, 0, 0
  for _, e in ipairs(list) do
    if e.id == 3842 then
      n = n + 1
      ok(e.band and e.lvl ~= false, "band and lvl carried")
      if e.mine then marked = marked + 1; eq(e.p, 12000) end
    end
  end
  eq(n, 6, "every listing kept: an open ask (13000) no longer removes one"); eq(marked, 1, "one post marks one of the two 12000 listings")
  -- fair value's own layer: your listing leaves it; your open ask made after the scan removes nothing
  eq(QF.fair("3842", 3842, c).no, 5, "6 listed less yours")
  c.mine = {}
  QF.fairChanged()
  eq(QF.fair("3842", 3842, c).no, 4, "without the rule: less both open asks (12000 and 13000)")
  -- memoized on the ledger and the scan: a new scan after your post ran out marks nothing
  db.snap.F.t = T0 + 9 * 3600
  QF.fairChanged()
  eq(next(QF.ctx().mine), nil, "8 h later nothing is up")
  db.snap.F.t = T0 - 3 * 86400 - 3600
  eq(next(QF.ctx().mine), nil, "no fresh snapshot: none")
end)

local function plateItems(w, ids)
  for _, id in ipairs(ids) do ITEMS[id], SUB[id], INV[id], w.base[id] = 4, 4, 7, "Plate " .. id end
end
local function clearItems(ids) for _, id in ipairs(ids) do ITEMS[id], SUB[id], INV[id] = nil, nil, nil end end
local SFX_DB = function()
  return { sfxBonus = { ["of the Knight"] = { b12755 = 1 }, ["of the Bear"] = { b12722 = 1 }, ["of the Wolf"] = { b12726 = 1 } },
    sfxId = { [14334] = "of the Knight" } }
end
local function knightRows(ids, oneGroup)
  local rows = {}
  for _, id in ipairs(ids) do
    rows[#rows + 1] = row(id, "Plate " .. id .. " of the Knight", 12755, 15000)
    if oneGroup and id == oneGroup then
      rows[#rows + 1] = row(id, "Plate " .. id, nil, 10000)
    else
      rows[#rows + 1] = row(id, "Plate " .. id .. " of the Bear", 12722, 10000)
      rows[#rows + 1] = row(id, "Plate " .. id .. " of the Wolf", 12726, 10000)
    end
  end
  return rows
end

T("2a suffix factors: 10+ samples per type and name; the Snipe row (by sfxId), the tooltip and QF.market apply them", function()
  local ids, cloth = {}, {}
  for i = 1, 10 do ids[i], cloth[i] = 41000 + i, 42000 + i end
  local W = login(newWorld(SFX_DB()))
  plateItems(W, ids)
  W.fire("AUCTION_HOUSE_SHOW")
  W.rows = knightRows(ids)
  for _, id in ipairs(cloth) do -- the same names on cloth (4.1), every suffix at one price: cloth's own factors
    ITEMS[id], SUB[id], INV[id], W.base[id] = 4, 1, 7, "Cloth " .. id
    plus(W.rows, { row(id, "Cloth " .. id .. " of the Knight", 12755, 10000), row(id, "Cloth " .. id .. " of the Bear", 12722, 10000),
      row(id, "Cloth " .. id .. " of the Wolf", 12726, 10000) })
  end
  local QF = W.QF
  QF.startScan(); runScan(W)
  local sfx = QF.db.sfx.F["4.4"]
  eq(sfx and sfx["of the Knight"], "1.50:10"); eq(sfx["of the Bear"], "1.00:10")
  -- the key priced by its suffix at its one 15000 listing (the judged one), so the 9 similar Knights decide
  local kfx = QF.factsFor(41001, nil, nil, true)
  kfx.sfx = QF.sfxOfKey("41001:b12755")
  local judged = QF.fair("41001", 41001, nil, 15000, kfx).v
  eq(judged, (QF.market("41001:b12755")), "at its listing: the same value as QF.market (its listing left out or not)")
  eq(judged, 15000)
  eq(QF.fair("41001", 41001, nil, 15000, QF.factsFor(41001, nil, nil, true)).v, 10000,
    "without the suffix: the other suffixes, each over its factor (no suffix is 1)")
  local fx = QF.factsFor(41001)
  fx.sfx = QF.db.sfxId[14334] -- what Snipe's judge does with a row's itemSuffix id
  local f = QF.fair("41001", 41001, nil, 9000, fx)
  eq(f.factor, 1.5); eq(f.sfx, "of the Knight"); eq(f.v, 15000, "this key and the similar Knights at 15000")
  eq(f.layer, "item"); eq(f.nsim, 9)
  eq((QF.market("41001:b12755")), 15000, "QF.market by the link key's suffix"); eq((QF.market("41001")), 10000)
  eq(QF.db.sfx.F["4.1"] and QF.db.sfx.F["4.1"]["of the Knight"], "1.00:10", "factors kept per armor or weapon type")
  eq((QF.market("42001:b12755")), 10000, "a cloth Knight is priced by cloth Knights")
  local s = tooltipLines(W, link(41001, "Plate 41001 of the Knight", 12755))
  ok(s:find("Fair value=1g 50s · Some evidence", 1, true), s)
  ok(s:find("Typical=1g 50s - 1g 50s", 1, true), "the middle half of the same-suffix values: " .. s)
  ok(s:find("Listed=1 of the Knight at your last scan (3 all suffixes)", 1, true), "a fresh snapshot: its listings: " .. s)
  ok(s:find("Your posts=none yet", 1, true), s); ok(s:find("Mostly=this item of the Knight: 1 listed from 1g 50s", 1, true), s)
  eq(s:find("Suffix=", 1, true), nil, "this item drove it: no factor line")
  eq(tooltipLines(W, link(41001, "Plate 41001 of the Bear", 12722)):find("Suffix", 1, true), nil, "a factor of 1.00: no line")
  -- no Knight listed anywhere: other suffixes scaled to the Knight drive it, and the tooltip names the factor
  for _, id in ipairs(ids) do
    QF.db.snap.F.i[tostring(id)] = QF.db.snap.F.i[tostring(id)]:gsub("b12755=[^;]*;?", ""):gsub(";$", "")
  end
  QF.fairChanged()
  local o = select(5, QF.market("41001:b12755"))
  eq(o.layer, "other"); eq(o.v, 15000, "10000 x 1.50"); eq(o.ev, "Thin")
  eq(QF.fairSources(o), "other suffixes, scaled to the Knight")
  eq(QF.fairSources(o, true), 'Mostly other suffixes of this and similar items, scaled to the Knight ("of the Knight" plate lists at '
    .. "150% of other suffixes)")
  s = tooltipLines(W, link(41001, "Plate 41001 of the Knight", 12755))
  ok(s:find("Listed=none of the Knight at your last scan (2 all suffixes)", 1, true), s)
  ok(s:find("Suffix=of the Knight plate usually lists at 150% of the price of other suffixes", 1, true), s)
  W.printed = {}
  W.env.SlashCmdList.QUICKFLIPS("stats")
  ok(W.said("suffix factors: 6 suffix and type pairs with 10+ samples"), "stats")
  clearItems(ids); clearItems(cloth)
end)

T("2a suffix factors: over the item's median, not its cheapest listing; kept and read per house", function()
  local ids = {}
  for i = 1, 10 do ids[i] = 41300 + i end
  local W = login(newWorld(SFX_DB()))
  plateItems(W, ids)
  W.fire("AUCTION_HOUSE_SHOW")
  W.rows = knightRows(ids) -- F: every Knight 15000, Bear and Wolf 10000
  W.QF.startScan(); runScan(W)
  W.map = 1446 -- G: a cheaper Wolf too; each item 8000, 10000, 10000, 15000: median 10000, cheapest 8000
  W.advance(901)
  W.rows = knightRows(ids)
  for _, id in ipairs(ids) do W.rows[#W.rows + 1] = row(id, "Plate " .. id .. " of the Wolf", 12726, 8000) end
  W.QF.startScan(); runScan(W)
  W.map = 1456
  local sfx = W.QF.db.sfx
  eq(sfx.G["4.4"]["of the Knight"], "1.50:10", "15000 / the median 10000 (over the cheapest: 1.88)")
  eq(sfx.G["4.4"]["of the Wolf"], "0.90:10", "the Wolf group's median 9000 / 10000"); eq(sfx.G["4.4"]["of the Bear"], "1.00:10")
  eq(sfx.F["4.4"]["of the Wolf"], "1.00:10", "F's own factors kept")
  local fx = W.QF.factsFor(41301)
  fx.sfx = "of the Wolf"
  eq(W.QF.sfxFactor("G", fx), 0.9, "read at G"); eq(W.QF.sfxFactor("F", fx), 1, "read at F")
  clearItems(ids)
end)

T("2a suffix factors: 9 samples give none; an item with one named group gives no sample", function()
  local ids = {}
  for i = 1, 10 do ids[i] = 41100 + i end
  local W = login(newWorld(SFX_DB()))
  plateItems(W, ids)
  W.fire("AUCTION_HOUSE_SHOW")
  W.rows = knightRows(ids, 41110) -- 41110: of the Knight and a plain listing, one named group
  W.QF.startScan(); runScan(W)
  eq(W.QF.db.sfx.F["4.4"] and W.QF.db.sfx.F["4.4"]["of the Knight"], nil, "9 samples")
  eq(tooltipLines(W, link(41101, "Plate 41101 of the Knight", 12755)):find("Suffix", 1, true), nil, "no line")
  clearItems(ids)
end)

T("2a suffix factors: bonus parts first seen in a scan's rows are named that session and give that scan's factors", function()
  local ids = {}
  for i = 1, 10 do ids[i] = 41200 + i end
  local W = login(newWorld(nil)) -- no db.sfxBonus: every part is learnt from the rows' names (QF.learnSuffix)
  plateItems(W, ids)
  W.fire("AUCTION_HOUSE_SHOW")
  W.rows = knightRows(ids)
  W.QF.startScan(); runScan(W)
  eq(W.QF.sfxName("b12755"), "of the Knight", "named in the same session")
  local sfx = W.QF.db.sfx.F["4.4"]
  eq(sfx and sfx["of the Knight"], "1.50:10", "the factor from that same scan"); eq(sfx["of the Wolf"], "1.00:10")
  W.advance(901)
  W.rows = knightRows(ids, ids[10]) -- 9 items with 2+ named groups now
  W.QF.startScan(); runScan(W)
  eq(W.QF.db.sfx.F["4.4"], nil, "recomputed each scan: under 10 samples now, the old factors are gone")
  clearItems(ids)
end)

local function oldDb(today, extra) -- extra: that many more item + suffix keys
  local function p(d, min, med, n, e) return { d = d, min = min, med = med, n = n, s = 0, early = e or 0, late = 0, new = 0 } end
  local function old8(pts) -- the pre-2a codec: every point 8 fields
    local s = {}
    for i, x in ipairs(pts) do s[i] = table.concat({ x.d, x.min, x.med, x.n, x.s, x.early, x.late, x.new }, ":") end
    return table.concat(s, ";")
  end
  local db = { v = 1, lastScan = 0,
    h = { F = { ["7414"] = old8({ p(today - 1, 9000, 10500, 2), p(today, 9000, 9000, 1, 1) }),
                ["7414:b12718"] = old8({ p(today, 9000, 9000, 1) }), ["7414:s1017:b12755"] = old8({ p(today, 1, 1, 1) }),
                ["p:1234"] = old8({ p(today, 500, 600, 2) }), ["9999"] = old8({ p(today - 20, 1, 1, 1) }) },
          G = { ["3842"] = old8({ p(today, 4000, 4000, 1) }) } },
    sold = { F = { ["7414:b12718"] = "9000", ["3842"] = "4000,4100" }, G = {} } }
  for i = 1, extra or 0 do db.h.F["7414:b" .. i] = old8({ p(today, i, i, 1) }) end
  return db
end

T("2a migration: an old file at login; base keys trimmed; db.sold into sales and removed; idempotent; interrupted", function()
  local today = math.floor(1795549090 / 86400)
  local db = oldDb(today)
  local W = newWorld(db)
  W.fire("ADDON_LOADED", "QuickFlips")
  eq(db.v, 1, "not before the job"); eq(W.QF.upkeepRunning(), true)
  W.fire("AUCTION_HOUSE_SHOW")
  W.QF.startScan()
  ok(W.said("saved data is being updated: try again in a few seconds."), "refused"); eq(W.count("ReplicateItems"), 0)
  eq(W.QF.db.lastScan, 0, "the cooldown untouched")
  drain(W)
  eq(W.QF.upkeepRunning(), false)
  eq(db.v, 2); eq(db.pruned, today); eq(db.sold, nil, "db.sold removed")
  eq(dump(db.h.F), dump({ ["7414"] = (today - 1) .. ":9000:10500:2;" .. today .. ":9000:9000:1:0:1",
    ["p:1234"] = today .. ":500:600:2" }), "base keys only, trimmed, pruned")
  eq(db.h.G["3842"], today .. ":4000:4000:1")
  eq(db.sales.F["7414"], today .. ":9000:b12718"); eq(db.sales.F["3842"], today .. ":4000," .. today .. ":4100")
  W.QF.startScan(); eq(W.count("ReplicateItems"), 1, "after it, one scan sends one")
  local after = dump(db)
  local db2 = db
  db2.v = 1
  login(newWorld(db2))
  eq(dump(db2), after, "a second run changes nothing")
  -- interrupted: each history key costs 1 ms, so 3 frames end mid-walk; a new world on the same db finishes it
  local db3 = oldDb(today, 20)
  local X = newWorld(db3)
  local trim = X.Core.trimHistory
  X.Core.trimHistory = function(...) X.ms = X.ms + 1; return trim(...) end
  X.fire("ADDON_LOADED", "QuickFlips")
  X.tick(); X.tick(); X.tick()
  eq(db3.v, 1, "still mid-pass")
  login(newWorld(db3))
  local ref = oldDb(today, 20)
  login(newWorld(ref))
  ref.lastScan, db3.lastScan = 0, 0
  eq(dump(db3), dump(ref), "the same result")
  -- a unit that errors runs again in the next frame: its key is never dropped
  local db4, failedOnce = oldDb(today), false
  local Y = newWorld(db4)
  local trim4 = Y.Core.trimHistory
  Y.Core.trimHistory = function(k, ...)
    if k == "7414" and not failedOnce then failedOnce = true; error("one error") end
    return trim4(k, ...)
  end
  Y.fire("ADDON_LOADED", "QuickFlips")
  ok(not pcall(drain, Y), "the error reached the frame"); eq(db4.v, 1)
  drain(Y)
  local ref4 = oldDb(today)
  login(newWorld(ref4))
  eq(dump(db4), dump(ref4), "the same result as a clean pass")
end)

T("2a the login job's upkeep gives Core.upkeep's result: the migration, then the next day's prune", function()
  local today = math.floor(1795549090 / 86400)
  local function copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = copy(v) end
    return c
  end
  local function old(db) -- sales and snapshots for the prune: one sale 14 days old, one in date; one snapshot 3 days old
    db.sales = { F = { ["3842"] = (today - 14) .. ":1," .. (today - 1) .. ":4000:b1", ["9774"] = (today - 20) .. ":5" },
      G = { ["5500"] = (today - 14) .. ":2," .. (today - 1) .. ":7000", ["2589"] = (today - 20) .. ":6" } }
    db.snap = { F = { t = today * 86400, n = 1, u = "", i = {} }, G = { t = (today - 3) * 86400, n = 1, u = "", i = {} } }
    return db
  end
  local function same(db, day, label)
    local ref = A.Core.upkeep(copy(db), day, 14)
    local W = newWorld(db)
    W.time = W.time + (day - today) * 86400
    login(W)
    for _, k in ipairs({ "h", "sales", "snap", "sold", "v", "pruned" }) do eq(dump(db[k]), dump(ref[k]), label .. ": " .. k) end
  end
  local db = old(oldDb(today))
  same(db, today, "the migration")
  eq(db.sales.F["9774"], nil, "a sale 14+ days old pruned"); eq(db.snap.G, nil, "a snapshot 3 days old removed")
  eq(db.sales.G["2589"], nil, "the goblin AH's sales pruned too")
  ok(db.snap.F, "a fresh one kept")
  old(db) -- v = 2 now: the next day runs the daily prune
  same(db, today + 1, "the daily prune")
  eq(db.sales.F["3842"], (today - 1) .. ":4000:b1", "pruned on the next day"); eq(db.snap.G, nil)
  eq(db.sales.G["5500"], (today - 1) .. ":7000", "at G too")
end)

local SX = dofile(root .. "/tests/fixtures/plate_scan.lua")
T("2a migration of the real-scan fixture's history: no Lua error; every plate item's fair value, evidence and weight kept", function()
  local h = {}
  for k, v in pairs(SX.h) do h[k] = v end
  local db = { v = 1, h = { F = h, G = {} }, items = SX.items, sfxId = SX.sfxId, sfxBonus = SX.sfxBonus, lvlCheck = SX.lvlCheck }
  local W = newWorld(db)
  W.time = SX.t
  W.fire("ADDON_LOADED", "QuickFlips")
  local function all()
    local c, out = W.QF.ctx(), {}
    for id in pairs(SX.items) do
      local f = W.QF.fair(tostring(id), id, c, nil, W.QF.factsFor(id, nil, nil, true))
      out[#out + 1] = id .. "=" .. tostring(f.v) .. ":" .. tostring(f.ev) .. ":" .. f.w
    end
    table.sort(out)
    return table.concat(out, " ")
  end
  local before = all()
  drain(W)
  eq(db.v, 2)
  for k in pairs(db.h.F) do ok(not W.Core.isVariantKey(k), "variant key " .. k) end
  eq(all(), before, "the phase 1 model reads base keys only")
end)

T("2a fair and its evidence on post entries (a claimed post and the OWNED_AUCTIONS_UPDATED fill); none without a key", function()
  local W = login(newWorld(nil))
  local QF, today = W.QF, W.QF.today()
  QF.db.h.F["3842"] = W.Core.encode({ { d = today, min = 40000, med = 41000, n = 6 } })
  -- posted at the newest minimum: passing the post's price would leave one listing out (Thin)
  QF.claimPost = function(id)
    if id == 501 then return { link = link(3842, "Green Iron Leggings"), key = "3842", name = "Green Iron Leggings", amt = 40000 } end
  end
  local v, ev = QF.market("3842")
  W.fire("AUCTION_HOUSE_AUCTION_CREATED", 501)
  local e = QF.db.log[#QF.db.log]
  eq(e.fair, v); eq(e.fairEv, ev); eq(v, 41000); eq(ev, "Some")
  W.fire("AUCTION_HOUSE_AUCTION_CREATED", 502) -- posted in Blizzard's UI: no key yet
  local b = QF.db.log[#QF.db.log]
  eq(b.fair, nil); eq(b.fairEv, nil)
  W.owned = { { auctionID = 502, itemLink = link(3842, "Green Iron Leggings"), buyoutAmount = 40000 } }
  W.fire("OWNED_AUCTIONS_UPDATED")
  eq(b.key, "3842"); eq(b.fair, 41000, "filled with its link"); eq(b.fairEv, "Some")
  QF.logEvent({ e = "post", name = "No Key" })
  eq(QF.db.log[#QF.db.log].fair, nil, "no key, no fair value")
  QF.logEvent({ e = "buy", key = "3842", name = "Green Iron Leggings", amt = 1 })
  eq(QF.db.log[#QF.db.log].fair, nil, "buys carry none")
end)

-- a world logged in on db with no job tick yet (pruned today: no upkeep), every unit charged 1 ms once
local function charged(w, names)
  rawset(w.env, "debugprofilestop", function() w.unit = false; return w.ms end) -- each slice loop reads it per unit
  for _, n in ipairs(names) do
    local fn = w.Core[n]
    w.Core[n] = function(...)
      if not w.unit then w.unit, w.ms = true, w.ms + 1 end
      return fn(...)
    end
  end
end
local UNITS = { "snapDiff", "snapEncode", "commitDay", "sfxFactor", "trimHistory", "itemDecode", "snapDecode" }
local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n) local s = "" repeat local d = n % 36; s = B36:sub(d + 1, d + 1) .. s; n = (n - d) / 36 until n == 0 return s end
-- 20 plate legs at levels 48-52, each with 4 listings without a suffix at the scan (now): the gear model's views
local function indexWorld(base)
  local ids, items, snap = {}, {}, {}
  local today = math.floor(1795549090 / 86400)
  for i = 1, 20 do
    ids[i] = base + i
    items[ids[i]] = "4:4:7:2:" .. (48 + i % 5) .. ":" .. (53 + i % 5) .. "::"
    local t = b36((20000 + i * 1000) * 4)
    snap[tostring(ids[i])] = "0=" .. t .. "," .. t .. "," .. t .. "," .. t
  end
  local W = newWorld({ items = items, h = { F = { ["1"] = today .. ":1:1:1" }, G = {} }, v = 2, pruned = today,
    snap = { F = { t = 1795549090, n = 80, u = "", i = snap } } })
  charged(W, UNITS)
  plateItems(W, ids)
  return W, ids
end

T("2a index: verdicts before any job tick, mid-way and after are the same; the keys phase runs again after a scan", function()
  local W, ids = indexWorld(42000)
  W.fire("ADDON_LOADED", "QuickFlips")
  local function verdicts()
    local out, c = {}, W.QF.ctx()
    for _, id in ipairs(ids) do
      local f = W.QF.fair(tostring(id), id, c, 15000)
      local v = W.QF.verdict(15000, f, W.QF.defaultRule(), c)
      out[#out + 1] = id .. ":" .. tostring(f.v) .. ":" .. tostring(f.ev) .. ":" .. f.w .. ":" .. (v.star or "-")
    end
    return table.concat(out, " ")
  end
  local a = verdicts() -- QF.needFacts finishes the decode at once
  W.QF.fairChanged()
  W.tick(); W.tick() -- 10 units of the keys phase
  local b = verdicts()
  drain(W)
  eq(verdicts(), a, "after the job"); eq(b, a, "mid-way")
  eq(a:find("nil", 1, true), nil, "every item priced: " .. a)
  W.fire("AUCTION_HOUSE_SHOW")
  W.rows = { row(ids[1], "Plate " .. ids[1], nil, 30000) }
  W.QF.startScan(); runScan(W, true)
  local n = 0
  for _, f in ipairs(W.frames) do if f.scripts.OnUpdate then n = n + 1 end end
  eq(n, 1, "the job's keys phase restarted by the scan")
  ok(drain(W) >= 1, "it runs")
  clearItems(ids)
end)

T("2a index: a memo wipe mid-way through the keys phase makes it read the ledger again", function()
  local W, ids = indexWorld(42100)
  local decode, calls = W.Core.snapDecode, 0
  W.Core.snapDecode = function(...) calls = calls + 1; return decode(...) end
  W.fire("ADDON_LOADED", "QuickFlips")
  for _ = 1, 100 do if calls > 0 then break end W.tick() end
  ok(calls > 0 and calls < 20, "mid-way through the keys phase: " .. calls)
  local outs = {} -- a sale of each at 30000 logged now (onLog wipes the memos)
  for _, id in ipairs(ids) do outs[id] = { { key = tostring(id), ask = 30000, out = "sold", t = W.time } } end
  W.QF.ledger = function() return { asks = {}, sales = {}, outs = outs } end
  W.QF.fairChanged()
  drain(W)
  local function verdicts()
    local out, c = {}, W.QF.ctx()
    for _, id in ipairs(ids) do
      local f = W.QF.fair(tostring(id), id, c, 15000)
      out[#out + 1] = id .. ":" .. tostring(f.v) .. ":" .. f.own.ns
    end
    return table.concat(out, " ")
  end
  local a = verdicts()
  W.QF.fairChanged()
  eq(a, verdicts(), "the memos the job filled are the ones computed now")
  eq(select(2, a:gsub(":1", "")), 20, "each with its sale: " .. a)
  W.QF.ledger = nil
  clearItems(ids)
end)

T("2a 5 ms slices: scan rows, commit (the snapshot write), factors, upkeep and index; no job unit in a scan's frame; the commit writes nothing before apply", function()
  local ids, items, h = {}, {}, {}
  local today = math.floor(1795549090 / 86400)
  for i = 1, 40 do
    ids[i] = 43000 + i
    items[ids[i]] = "4:4:7:2:50:55::"
    h[tostring(ids[i])] = today .. ":10000:10000:3:0:0:0:0"
    h[ids[i] .. ":b12755"] = today .. ":15000:15000:1:0:0:0:0" -- variant keys for the migration to drop
  end
  local db = SFX_DB()
  db.items, db.h, db.v = items, { F = h, G = {} }, 1
  local W = newWorld(db)
  charged(W, UNITS)
  plateItems(W, ids)
  local reads = 0
  local gri = W.env.C_AuctionHouse.GetReplicateItemInfo
  W.env.C_AuctionHouse.GetReplicateItemInfo = function(i) reads = reads + 1; return gri(i) end
  local function busy() for _, f in ipairs(W.frames) do if f.scripts.OnUpdate then return true end end end
  local function frames(stop)
    local worst, n = 0, 0
    for _ = 1, 5000 do
      if stop() then return worst, n end
      local before = W.ms
      if W.tick() == 0 then W.advance(3) else n = n + 1 end
      worst = math.max(worst, W.ms - before)
    end
    error("never stopped")
  end
  W.fire("ADDON_LOADED", "QuickFlips")
  local worst, n = frames(function() return not busy() end)
  ok(worst <= 5, "login job: a frame spent " .. worst .. " ms")
  ok(n >= 24, "login job in " .. n .. " frames (40 items' facts, 80 history keys; no snapshot for the keys phase yet)")
  eq(db.v, 2)
  W.fire("AUCTION_HOUSE_SHOW")
  W.rows = knightRows(ids)
  W.QF.startScan()
  W.fire("REPLICATE_ITEM_LIST_UPDATE")
  worst, n = frames(function() return not W.QF.scanState().running end)
  ok(worst <= 5, "first scan: a frame spent " .. worst .. " ms"); ok(n >= 30, "first scan in " .. n .. " frames")
  eq(W.QF.db.sfx.F["4.4"]["of the Knight"], "1.50:40", "factors made")
  W.advance(901)
  local rows = knightRows(ids)
  for i = #rows, 1, -3 do table.remove(rows, i) end -- every Wolf listing sold: a pair with sales
  W.rows = rows
  local liveView, calls = W.Core.liveView, 0 -- the keys phase's per-key work (a scan's judge reads none while rows come)
  W.Core.liveView = function(...) calls = calls + 1; return liveView(...) end
  local commitDay, commits = W.Core.commitDay, 0
  W.Core.commitDay = function(...) commits = commits + 1; return commitDay(...) end
  reads = 0
  local snap0, saved, mid = db.snap.F, dump({ db.h, db.sales, db.snap }), 0
  -- the prevkeys walk charged 1 ms per old snapshot key it visits, by next or by pairs: one key per unit
  local oldI, walked = snap0.i, 0
  local function step(t, k)
    if t == oldI then walked, W.ms = walked + 1, W.ms + 1 end
    return next(t, k)
  end
  rawset(W.env, "next", step)
  rawset(W.env, "pairs", function(t) return step, t, nil end)
  W.QF.startScan()
  W.fire("REPLICATE_ITEM_LIST_UPDATE")
  local during
  worst, n = frames(function()
    if reads < #rows then during = calls end
    if db.snap.F == snap0 then -- apply not run yet: a /reload now would find the saved data as it was (spec 5.3)
      eq(dump({ db.h, db.sales, db.snap }), saved, "the commit wrote the saved file")
      if commits > 0 then mid = mid + 1 end
    end
    return not W.QF.scanState().running
  end)
  rawset(W.env, "next", nil); rawset(W.env, "pairs", nil)
  ok(walked > #ids, "the prevkeys walk visited the old snapshot: " .. walked)
  ok(mid >= 2, "frames that ended mid-commit: " .. mid)
  ok(worst <= 5, "paired scan: a frame spent " .. worst .. " ms"); eq(W.QF.scanPair.sales, 40)
  eq(during, 0, "the job's pending keys phase ran nothing while the scan read rows")
  ok(drain(W) > 0, "it runs after the scan"); ok(calls > 0)
  clearItems(ids)
end)

-- The suffix-first fair value through Data.lua (docs/V2_SELL_FOCUS_SPEC.md 23) -------------------------------------
-- The screenshot case (tests/fixtures/sell_case.lua): the saved data's keys of Emerald Breastplate's group, a part
-- "x<n>" named for each suffix, your outcomes through QF.ledger's outs. Returns the world and the judged link key.
local CASE = dofile(root .. "/tests/fixtures/sell_case.lua")
local function caseWorld()
  local items, snapI, parts, outs = {}, {}, {}, {}
  local function partOf(name)
    if name == "0" then return "0" end
    if not parts[name] then
      local n = 0
      for _ in pairs(parts) do n = n + 1 end
      parts[name] = "x" .. (n + 1)
    end
    return parts[name]
  end
  local W = newWorld({ h = { F = { ["1"] = math.floor(CASE.t / 86400) .. ":1:1:1" }, G = {} },
    lvlCheck = { n = 100, req = CASE.mode == "req" and 100 or 0, ilvl = CASE.mode == "ilvl" and 100 or 0 } })
  login(W)
  local QF, C = W.QF, W.Core
  W.time = CASE.t
  for _, it in ipairs(CASE.items) do
    items[it.id] = it.facts
    local groups = {}
    for name, k in pairs(it.keys) do
      local part = partOf(name)
      if part ~= "0" then QF.learnSuffix("Item " .. name, "Item", nil, it.id .. ":" .. part) end
      groups[part] = {}
      for _, p in ipairs(k.prices) do table.insert(groups[part], p * 4) end
      for _, o in ipairs(k.outs) do
        outs[it.id] = outs[it.id] or {}
        table.insert(outs[it.id], { key = it.id .. ":" .. part, ask = o.ask, out = o.out, t = o.t })
      end
    end
    snapI[tostring(it.id)] = C.snapEncode(groups)
  end
  QF.db.items, QF.db.snap.F = items, { t = CASE.scan, n = 1, u = "", i = snapI }
  QF.db.sfx.F = { [CASE.ty] = CASE.factor }
  QF.loadItems()
  QF.ledger = function() return { asks = {}, sales = {}, cancels = {}, outs = outs, byName = {} } end
  QF.fairChanged()
  W.colorblind = true
  return W, CASE.id .. ":" .. partOf(CASE.sfx)
end

T("23 the screenshot case: 9g 76s from the saved data; the browse row's 3 from 6g 83s gives 8g 34s, Suggested and Quick 6g 82s; an item search's 3 give 7g 55s", function()
  local W, key = caseWorld()
  local QF, C = W.QF, W.Core
  local sent = W.count("C_AuctionHouse.SendBrowseQuery") + W.count("C_AuctionHouse.SendSearchQuery")
  local v, ev, w, _, f = QF.market(key)
  eq(v, 97600, "the saved data only (today's model: 12g 83s)"); eq(ev, "Some"); eq(f.layer, "item")
  eq(f.key.n, 2); eq(f.key.scan, true); eq(f.own.ne, 0, "the two 12g 57s expiries sit above it: unused"); eq(f.nsim, 3)
  eq(QF.fairSources(f, true), "Mostly this item of the Knight (61%): 2 listed from 9g 49s at your last scan, 17 h ago · similar "
    .. "items of the Knight 29% (3, req. 52-58) · other suffixes 10%")
  -- Check nearby now's answer: this key's row (3 from 6g 83s) is recorded and is its newest view
  QF.recordLive(CASE.id, "of the Knight", { 68300 }, 3)
  eq(QF.db.live.F[tostring(CASE.id)]["of the Knight"], CASE.t .. ":3:68300", "one price: a browse row shows its cheapest")
  v, ev, w, _, f = QF.market(key)
  eq(v, 83400, "8g 34s"); eq(ev, "Some"); eq(f.layer, "item"); eq(f.key.n, 3); eq(f.key.scan, nil)
  eq(QF.fairSources(f), "this item of the Knight: 3 listed from 6g 83s")
  local long = QF.fairSources(f, true)
  eq(long, "Mostly this item of the Knight (50%): 3 listed from 6g 83s, checked 0 min ago · similar items of the Knight 37% "
    .. "(3, req. 52-58) · other suffixes 13%")
  eq(long:find("12g 57s", 1, true), nil, "the expiries above it are not named")
  -- Sell's pricing on it (rule 214): the browse row, yours out; another item with the suffix at 11g 37s 99c
  local r = C.sellPrice({ fair = v, L = { { p = 68300, n = 3, same = true, base = true }, { p = 113799, same = true } },
    markup = 0.97, basis = 41839, vendor = 16204, cut = 0.05, copperOK = true })
  local pts = {}
  for _, x in ipairs(C.sellChoices(r)) do pts[x[1]] = x[2] end
  eq(pts.suggested, 68200, "6g 82s"); eq(pts.quick, 68200)
  -- the same value everywhere with no listing judged: Sell (QF.market), the tooltip, QF.fair as Snipe calls it
  local fx = QF.factsFor(CASE.id)
  fx.sfx = "of the Knight"
  eq(QF.fair(tostring(CASE.id), CASE.id, QF.ctx(), nil, fx).v, v, "QF.fair")
  -- a Snipe row at that listing's price: it leaves its own view (none left), so the similar items and the rest price it
  local judged = QF.fair(tostring(CASE.id), CASE.id, QF.ctx(), 68300, fx)
  eq(judged.key.view, nil); eq(judged.layer, "similar"); ok(judged.v > v, judged.v)
  eq(QF.fair(tostring(CASE.id), CASE.id, QF.ctx(), 68301, fx).v, v, "another price takes nothing out")
  -- a context with no ledger (Ideas' other house) reads the keys without your outcomes, then yours come back
  local bare = { house = "F", today = QF.today(), simX = 3, copperOK = true, asks = {}, sales = {} }
  local without = QF.fair(tostring(CASE.id), CASE.id, bare, nil, fx)
  ok(without.v ~= v, "no outcomes: another value " .. tostring(without.v)); eq(without.key.outs, nil)
  eq(QF.fair(tostring(CASE.id), CASE.id, QF.ctx(), nil, fx).v, v, "the keys memo follows the ledger it was built for")
  -- an item search's answer instead: every price, weight 3
  QF.recordLive(CASE.id, "of the Knight", { 68300, 68300, 68300 }, 3)
  v, ev = QF.market(key)
  eq(v, 75500, "7g 55s"); eq(ev, "Solid")
  eq(W.count("C_AuctionHouse.SendBrowseQuery") + W.count("C_AuctionHouse.SendSearchQuery"), sent, "nothing sent")
  QF.ledger = nil
end)

T("226 scan-detected sales join their key's outcomes as sold; one under half the key's view is a snipe and stays out", function()
  local W, key = caseWorld()
  local QF = W.QF
  local part, today = key:match("^%d+:(.+)$"), QF.today()
  local _, _, _, _, f0 = QF.market(key)
  local ns0, view = f0.own.ns, f0.key.view.m
  QF.db.sales.F[tostring(CASE.id)] = today .. ":" .. math.floor(view / 2) - 1 .. ":" .. part .. "," .. today .. ":90000:" .. part
  QF.fairChanged()
  local _, _, _, _, f = QF.market(key)
  eq(f.own.ns, ns0 + 1, "the 9g sale joins; the one under half the view does not")
  local seen = 0
  for _, o in ipairs(f.key.outs) do if o.out == "seen" then seen = seen + 1; eq(o.ask, 90000); eq(o.t, today * 86400 + 43200) end end
  eq(seen, 1)
  ok(f.v ~= f0.v, "it moves the value: " .. tostring(f0.v) .. " -> " .. tostring(f.v))
  ok(QF.fairSources(f, true):find(". 1 sold by others at your scans (from 9g 00s)", 1, true), QF.fairSources(f, true))
  ok(QF.fairSources(f):find("; 1 seen sold", 1, true), QF.fairSources(f))
  ok(not QF.fairSources(f, true):find("expired", 1, true), "a seen sale is never read as an expiry")
  -- the tooltip on this key's link (its suffix by a bonus part) says so on its own line (spec 23.4)
  QF.learnSuffix("Item of the Knight", "Item", nil, CASE.id .. ":b12755")
  local lnk = link(CASE.id, "Item of the Knight", 12755)
  local s = tooltipLines(W, lnk)
  ok(s:find("Others sold=1 seen at your scans (14 days, this suffix)", 1, true), s)
  ok(s:find("Your posts=2 expired (14 days, this suffix)", 1, true), "a seen sale is not one of yours: " .. s)
  -- exactly half is not a snipe
  QF.db.sales.F[tostring(CASE.id)] = today .. ":" .. math.ceil(view / 2) .. ":" .. part
  QF.fairChanged()
  _, _, _, _, f = QF.market(key)
  eq(f.own.ns, ns0 + 1, "a sale at half the view joins")
  QF.db.sales.F[tostring(CASE.id)] = nil
  QF.fairChanged()
  eq(tooltipLines(W, lnk):find("Others sold", 1, true), nil, "no sale seen: no line")
  QF.ledger = nil
end)

T("23 a recorded answer ages from its own time: its weight decays and the words say when it was checked", function()
  local W, key = caseWorld()
  local QF = W.QF
  QF.recordLive(CASE.id, "of the Knight", { 68300 }, 3)
  local v0 = QF.market(key)
  W.time = W.time + 6 * 3600
  QF.fairChanged()
  local v, _, _, _, f = QF.market(key)
  eq(f.key.t, CASE.t, "dated at its answer, not at the reading")
  ok(QF.fairSources(f, true):find("3 listed from 6g 83s, checked 6 h ago", 1, true), QF.fairSources(f, true))
  ok(v > v0, "6 h older, it weighs less: the saved data pulls the value back up from " .. v0 .. " (" .. v .. ")")
  W.time = W.time - 6 * 3600
  QF.ledger = nil
end)

T("Snipe's unknown suffix ('?'): an item listed with suffixes is priced on them at factor 1, said plainly; one without any is no suffix", function()
  local W = caseWorld()
  local QF = W.QF
  local fx = QF.factsFor(CASE.id)
  fx.sfx = "?"
  local f = QF.fair(tostring(CASE.id), CASE.id, QF.ctx(), 60000, fx)
  eq(f.name, "?"); eq(f.layer, "other", "no key and no similar item has it: the other suffixes alone"); eq(f.factor, 1)
  eq(f.key, nil); eq(f.nsim, 0); eq(f.ev, "Thin")
  eq(f.v, math.floor(f.p0) - math.floor(f.p0) % 100, "the base value: P0 at factor 1")
  eq(QF.fairSources(f), "other suffixes (its own suffix is unknown)")
  eq(QF.fairSources(f, true), "Mostly other suffixes of this and similar items (its own suffix is unknown)")
  f.v, f.why, f.layer = nil, "none", nil
  eq(QF.fairWhy(f), "No price: its suffix is unknown, and no other suffix to go by")
  QF.ledger = nil
  -- an item the data shows only without a suffix: "?" is no suffix, the same value as for none
  local meds = { [60000] = { req = 50 } }
  for i = 1, 3 do meds[60000 + i] = { req = 50, p = 100000 } end
  local P = plateWorld(meds)
  for i = 0, 3 do ITEMS[60000 + i], INV[60000 + i] = 4, 7 end
  local q = P.QF.factsFor(60001)
  q.sfx = "?"
  local g = P.QF.fair("60001", 60001, nil, nil, q)
  eq(g.name, "0"); eq(g.v, P.QF.fair("60001", 60001).v)
  for i = 0, 3 do ITEMS[60000 + i], INV[60000 + i] = nil, nil end
end)

T("23 db.live: a scan drops the answers older than it and keeps a newer one; the newest view wins until then", function()
  local meds = { [60000] = { req = 50 } }
  for i = 1, 3 do meds[60000 + i] = { req = 50, p = 100000 } end
  local P = plateWorld(meds)
  local QF = P.QF
  for i = 0, 3 do ITEMS[60000 + i], INV[60000 + i] = 4, 7 end
  P.env.C_Item.GetItemInfoInstant = function(id) if ITEMS[id] then return id, "", "", "", 0, ITEMS[id], id >= 60000 and 4 or 0 end end
  eq(QF.fair("60001", 60001).key.scan, true, "the scan's view")
  QF.recordLive(60001, "0", { 90000 }, 2)
  eq(QF.db.live.F["60001"]["0"], P.time .. ":2:90000")
  local f = QF.fair("60001", 60001)
  eq(f.key.n, 2, "a recorded answer replaces the scan's view of that key"); eq(f.key.scan, nil); eq(f.key.prices[1], 90000)
  QF.recordLive(60001, "of the Bear", {}, 0)
  eq(QF.db.live.F["60001"]["of the Bear"], nil, "no price: nothing written")
  QF.recordLive(99999, "0", { 5 }, 1)
  eq(QF.db.live.F["99999"], nil, "not gear: nothing written")
  P.advance(60)
  P.fire("AUCTION_HOUSE_SHOW")
  local rows = { item(60000, 20000) }
  for i = 1, 3 do rows[#rows + 1] = item(60000 + i, 50000) end
  P.rows = rows
  QF.db.live.G["60001"] = { ["0"] = (P.time - 86400) .. ":1:1000" } -- the other house's answer: not this scan's
  QF.startScan()
  QF.recordLive(60003, "0", { 71000 }, 1) -- an answer in the scan's start second: kept too
  P.time = P.time + 1
  local at = P.time
  QF.recordLive(60002, "0", { 70000 }, 1) -- an answer while the scan reads: newer than its start
  runScan(P)
  eq(QF.db.live.F["60001"], nil, "older than the scan: dropped")
  eq(QF.db.live.G["60001"]["0"], (at - 1 - 86400) .. ":1:1000", "a scan of F leaves G's answers")
  QF.db.live.G = {}
  eq(QF.db.live.F["60002"]["0"], at .. ":1:70000", "newer than the scan: kept"); eq(QF.db.snap.F.t, at - 1)
  eq(QF.db.live.F["60003"]["0"], (at - 1) .. ":1:71000", "recorded in the scan's start second: kept")
  eq(QF.fair("60001", 60001).key.scan, true, "the new scan's view"); eq(QF.fair("60001", 60001).key.prices[1], 50000)
  eq(QF.fair("60002", 60002).key.n, 1, "the answer after the scan's start still wins")
  for i = 0, 3 do ITEMS[60000 + i], INV[60000 + i] = nil, nil end
end)

T("23 db.live at login: answers over 3 days old go in the upkeep, a bad string goes, the count is kept: at 3000 keys a new key is skipped, a key there still updates", function()
  local today = math.floor(1795549090 / 86400)
  local old, recent, items, live = 1795549090 - 3 * 86400 - 60, 1795549090 - 2 * 86400, {}, {}
  for i = 1, 1000 do
    items[80000 + i] = "4:4:7:2:50:55::"
    live[tostring(80000 + i)] = { ["0"] = recent .. ":1:5000", ["of the Bear"] = recent .. ":2:6000,6100", ["of the Owl"] = recent .. ":1:7000" }
  end
  items[81001] = "4:4:7:2:50:55::"
  live["80001"]["0"] = old .. ":1:5000" -- 3 days and a minute: the upkeep's
  live["80002"]["0"] = "garbage"
  local W = newWorld({ items = items, live = { F = live, G = {} }, h = { F = { ["1"] = today .. ":1:1:1" }, G = {} }, v = 2, pruned = today - 1 })
  login(W)
  local QF = W.QF
  eq(QF.db.live.F["80001"]["0"], nil, "over 3 days: gone"); eq(QF.db.live.F["80002"]["0"], nil, "a string that does not decode: gone")
  eq(QF.db.live.F["80003"]["0"], recent .. ":1:5000", "2 days: kept")
  W.printed = {}
  W.env.SlashCmdList.QUICKFLIPS("stats")
  local line
  for _, l in ipairs(W.printed) do if l:find("saved data", 1, true) then line = l end end
  ok(line and line:find("live 2998 keys", 1, true), tostring(line))
  QF.recordLive(80003, "of the Bear", { 6500 }, 1) -- keys already there, answered again: the count stays 2998
  QF.recordLive(80004, "of the Bear", { 6500 }, 1)
  QF.recordLive(81001, "0", { 1000 }, 1)
  QF.recordLive(81001, "of the Bear", { 1000 }, 1)
  QF.recordLive(81001, "of the Owl", { 1000 }, 1)
  eq(QF.db.live.F["81001"]["of the Owl"], nil, "2998 + 2 = 3000: the third new key is skipped")
  eq(QF.db.live.F["81001"]["0"], W.time .. ":1:1000"); eq(QF.db.live.F["81001"]["of the Bear"], W.time .. ":1:1000",
    "the two under the cap are written")
  QF.recordLive(80003, "0", { 4000 }, 3)
  eq(QF.db.live.F["80003"]["0"], W.time .. ":3:4000", "a key already there still updates at the cap")
  QF.recordLive(80001, "0", { 4000 }, 3) -- this key was pruned: new again, past the cap
  eq(QF.db.live.F["80001"]["0"], nil)
end)

T("23 db.live at a same-day login (no upkeep): the count is still taken, so at 2999 keys one new key is written and the next skipped", function()
  local today = math.floor(1795549090 / 86400)
  local recent, items, live = 1795549090 - 3600, {}, {}
  for i = 1, 1000 do
    items[80000 + i] = "4:4:7:2:50:55::"
    live[tostring(80000 + i)] = { ["0"] = recent .. ":1:5000", ["of the Bear"] = recent .. ":2:6000,6100", ["of the Owl"] = recent .. ":1:7000" }
  end
  live["80001"]["0"] = nil -- 2999 keys
  items[81001] = "4:4:7:2:50:55::"
  local W = newWorld({ items = items, live = { F = live, G = {} }, h = { F = { ["1"] = today .. ":1:1:1" }, G = {} }, v = 2, pruned = today })
  login(W)
  local QF = W.QF
  QF.recordLive(81001, "0", { 1000 }, 1)
  QF.recordLive(81001, "of the Bear", { 1000 }, 1)
  eq(QF.db.live.F["81001"]["0"], W.time .. ":1:1000", "the 3000th key: written")
  eq(QF.db.live.F["81001"]["of the Bear"], nil, "the 3001st: skipped")
  local n = 0
  for _, keys in pairs(QF.db.live.F) do for _ in pairs(keys) do n = n + 1 end end
  eq(n, 3000)
end)

T("23 db.live's saved size stays under 145 KB a house: a write that would grow it past that is skipped, a smaller one is not", function()
  local svSize = dofile(root .. "/tests/tools/sv_size.lua")
  local items = {}
  for i = 1, 2000 do items[82000 + i] = "4:4:7:2:50:55::" end
  local W = login(newWorld({ items = items }))
  local QF = W.QF
  local ten = { 123456, 123457, 123458, 123459, 123460, 123461, 123462, 123463, 123464, 123465 }
  local n = 0
  for i = 1, 2000 do
    QF.recordLive(82000 + i, "of the Bear", ten, 12)
    if not QF.db.live.F[tostring(82000 + i)] then break end
    n = n + 1
  end
  local bytes = svSize({ live = { F = QF.db.live.F } }) - svSize({ live = { F = {} } })
  ok(n > 1000 and n < 2000, "written until the cap: " .. n); ok(bytes <= 145000 and bytes > 144000, "saved bytes " .. bytes)
  QF.recordLive(82001, "of the Bear", { 5000 }, 1)
  eq(QF.db.live.F["82001"]["of the Bear"], W.time .. ":1:5000", "a smaller answer for a key there: written")
  QF.recordLive(82001, "of the Owl", ten, 12)
  eq(QF.db.live.F["82001"]["of the Owl"], nil, "a new key that would pass the cap: skipped")
  print(("db.live at its byte cap: %d keys of 10 prices, %d bytes saved"):format(n, bytes))
  -- over the cap at login (more than 145 KB saved): a key may still shrink, never grow
  local over = {}
  for i = 1, 1400 do over[tostring(82000 + i)] = { ["of the Bear"] = W.time .. ":12:" .. table.concat(ten, ",") } end
  local X = login(newWorld({ items = items, live = { F = over, G = {} } }))
  X.QF.recordLive(82001, "of the Bear", { 5000 }, 1)
  eq(X.QF.db.live.F["82001"]["of the Bear"], X.time .. ":1:5000", "over the cap: a smaller answer is written")
  X.QF.recordLive(82002, "of the Bear", { 1000001, 1000002, 1000003, 1000004, 1000005, 1000006, 1000007, 1000008, 1000009,
    1000010 }, 120) -- 7-digit prices: a longer string than the 6-digit one there
  eq(X.QF.db.live.F["82002"]["of the Bear"], W.time .. ":12:" .. table.concat(ten, ","), "a bigger one is not")
  -- under the cap at login, then more answers: the login's count holds every saved byte, so the cap still holds
  local some = {}
  for i = 1, 600 do some[tostring(82000 + i)] = { ["of the Bear"] = W.time .. ":12:" .. table.concat(ten, ",") } end
  local Y = login(newWorld({ items = items, live = { F = some, G = {} } }))
  for i = 601, 2000 do Y.QF.recordLive(82000 + i, "of the Bear", ten, 12) end
  bytes = svSize({ live = { F = Y.QF.db.live.F } }) - svSize({ live = { F = {} } })
  ok(bytes <= 145000 and bytes > 144000, "saved bytes after a login with 600 keys saved, then more answers: " .. bytes)
end)

T("23 non-gear (no similar-items group): QF.fair is Core.fair over its own listings and sales, as before", function()
  local P = fixWorld(nil)
  local QF, C = P.QF, P.Core
  local today = QF.today()
  QF.db.h.F["3842"] = today .. ":40000:41000:7"
  QF.db.items[1] = "4:0:::::"
  local f = QF.fair("3842", 3842)
  local want = C.fair({ own = C.ownLayer(QF.db.h.F["3842"], today, nil, nil, nil), scan = {} })
  eq(f.gear, false); eq(f.v, want.v); eq(f.ev, want.ev); eq(f.w, want.w); eq(f.v, 41000); eq(f.layer, nil)
  eq(QF.fairSources(f, true), "7 listings at your last scan", "the layered words")
end)

T("2a /qf stats: snapshot, pair, sales, factors, time left and the saved data's size", function()
  local W = login(newWorld(nil))
  W.printed = {}
  W.env.SlashCmdList.QUICKFLIPS("stats")
  ok(W.said("snapshot: none yet (a scan makes one)"), "no snapshot"); eq(W.said("last pair"), nil)
  W.fire("AUCTION_HOUSE_SHOW")
  W.rows = plus(fillers(), { lofty("of the Defender", 12754, 26969, 4) })
  W.QF.startScan(); runScan(W)
  W.printed = {}
  W.env.SlashCmdList.QUICKFLIPS("stats")
  ok(W.said("last scan: first scan here, no pair"), "first scan")
  W.time = W.QF.db.lastScan + 3600
  W.rows = fillers()
  W.rows[3].left = 0 -- a value outside the replicate's 1-4 (was 4)
  W.QF.startScan(); runScan(W)
  W.advance(120)
  W.printed = {}
  W.env.SlashCmdList.QUICKFLIPS("stats")
  ok(W.said("snapshot: 30 listings in 1 groups over 1 items, about 0.00 MB, 2 min ago"), "snapshot line")
  ok(W.said("last pair: 1 sales seen, gap 60 min"), "pair line")
  ok(W.said("sales seen: 1 over 1 items in the last 14 days"), "sales line")
  ok(W.said("suffix factors: 0 suffix and type pairs with 10+ samples"), "factors line")
  ok(W.said("time left (last scan): 1: 7, 2: 8, 3: 8, 4: 6, other: 1"), "time-left line: a value outside 1-4 is other")
  ok(W.said("saved data: about 0.00 MB (history 0.00, snapshot 0.00, items 0.00, names 0.00, sales 0.00, log 0.00, live 0 keys 0.00)"), "size line")
  ok(W.said("faction AH 2 items"), "base items only")
  -- phase 3: the last Sell post (open check 12), in its three forms
  ok(W.said("last Sell post: none this session"), "no Sell post yet")
  W.QF.sell = { trace = { here = true, at = 1 } }
  W.printed = {}
  W.env.SlashCmdList.QUICKFLIPS("stats")
  ok(W.said("last Sell post: in its slot after the click: yes · gone from the bags at CREATED: - · CREATED after -"), "before CREATED")
  W.QF.sell.trace = { here = false, gone = true, after = 0.214, at = 1 }
  W.printed = {}
  W.env.SlashCmdList.QUICKFLIPS("stats")
  ok(W.said("last Sell post: in its slot after the click: no · gone from the bags at CREATED: yes · CREATED after 0.21 s"), "after CREATED")
  W.QF.sell = nil
  local good, bad = allTagged(W); ok(good, "untagged: " .. tostring(bad))
  -- sizes that show: a 50,000 B snapshot (one key: 49,984 + 16) and a 30,002 B log (one record: 4 + #"e" + 29,989 + 8)
  local X = login(newWorld(nil))
  X.QF.db.snap.F = { t = X.QF.now(), n = 1, u = "", i = { ["1"] = ("a"):rep(49984) } }
  X.QF.db.log = { { e = ("x"):rep(29989) } }
  X.QF.db.names = { [1] = ("n"):rep(19984) } -- a 20,000 B name table (never pruned): counted too
  X.env.SlashCmdList.QUICKFLIPS("stats")
  ok(X.said("snapshot: 0 listings in 1 groups over 1 items, about 0.05 MB, 0 min ago"), "snapshot size")
  ok(X.said("saved data: about 0.10 MB (history 0.00, snapshot 0.05, items 0.00, names 0.02, sales 0.00, log 0.03, live 0 keys 0.00)"), "saved size, log and names included")
end)

T("two scans with a post made between them: the fair value after the second leaves it out, as Sell, Snipe and the tooltip do", function()
  local meds = { [60000] = { req = 50 } }
  for i = 1, 3 do meds[60000 + i] = { req = 50, p = 100000 } end
  local P = plateWorld(meds)
  local QF = P.QF
  for i = 0, 3 do ITEMS[60000 + i], INV[60000 + i] = 4, 7 end
  P.env.C_Item.GetItemInfoInstant = function(id) if ITEMS[id] then return id, "", "", "", 0, ITEMS[id], id >= 60000 and 4 or 0 end end
  local led = { asks = {}, sales = {}, cancels = {}, outs = {}, byName = {}, events = {} }
  QF.ledger = function() return led end
  QF.fairChanged()
  P.advance(3600)
  P.fire("AUCTION_HOUSE_SHOW")
  local others = { item(60001, 30000), item(60001, 31000), item(60000, 90000), item(60002, 100000), item(60003, 100000) }
  P.rows = others
  QF.startScan(); runScan(P) -- scan 1: no post of yours
  P.advance(60) -- your post, between the scans
  led.events = { { e = "post", name = "Item 60001", key = "60001", t = P.time, dur = 3, amt = 150000, qty = 1 } }
  led.asks = { [60001] = { 150000 } }
  QF.fairChanged()
  P.advance(900)
  P.rows = plus({ item(60001, 150000) }, others)
  QF.startScan(); runScan(P) -- scan 2: yours is up
  local fresh = QF.fair("60001", 60001, QF.ctx(), 30000)
  eq(table.concat(fresh.key.prices, ","), "30000,31000", "yours is not market evidence")
  QF.ledger = nil
  for i = 0, 3 do ITEMS[60000 + i], INV[60000 + i] = nil, nil end
end)

T("market_memo and keysOf: lo1, lo2 and copies; the memo after a scan, d1 the newest scanned day before d0", function()
  local meds = { [60000] = { req = 50 } }
  for i = 1, 3 do meds[60000 + i] = { req = 50, p = 100000 } end
  local P = plateWorld(meds)
  local QF, C = P.QF, P.Core
  for i = 0, 3 do ITEMS[60000 + i], INV[60000 + i] = 4, 7 end
  P.env.C_Item.GetItemInfoInstant = function(id) if ITEMS[id] then return id, "", "", "", 0, ITEMS[id], id >= 60000 and 4 or 0 end end
  P.advance(3600)
  P.fire("AUCTION_HOUSE_SHOW")
  P.rows = { item(60001, 30000), item(60001, 31000), item(60001, 45000), item(60000, 90000), item(60002, 100000) }
  QF.startScan(); runScan(P)
  P.advance(2 * 86400) -- a day with no scan between
  QF.startScan(); runScan(P)
  local snap, m = QF.db.snap.F, QF.sup.F
  ok(m and m.t == snap.t, "the memo is the last scan's, built by the login job after it")
  eq(m.d0, C.day(snap.t)); eq(m.d1, m.d0 - 2, "d1: the newest day with a scan, not d0 - 1")
  ok(m.s["60001"] and m.s["60001"][m.d0] and m.s["60001"][m.d1], "keyed by the history key, both days")
  local s0, s1 = QF.supplyOf("F", "60001")
  eq(s0.known, true); eq(s1.known, true)
  eq(QF.marketReady("F"), true)
  local f = QF.fair("60001", 60001, QF.ctx(), 30000, QF.factsFor(60001))
  eq(f.j.depth, nil, "no depth (V043 G)"); eq(f.j.lo1, 30000); eq(f.j.lo2, 31000); eq(f.j.copies, 3)
  for i = 0, 3 do ITEMS[60000 + i], INV[60000 + i] = nil, nil end
end)

T("the judge's facts on the real Data path: reading, pets in the memo, lo2 / copies with yours, n7's and n14's windows, a suffix's cap, S-own", function()
  local meds = { [60000] = { req = 50 } }
  for i = 1, 3 do meds[60000 + i] = { req = 50, p = 100000 } end
  local P = plateWorld(meds)
  local QF, C = P.QF, P.Core
  for i = 0, 3 do ITEMS[60000 + i], INV[60000 + i] = 4, 7 end
  P.env.C_Item.GetItemInfoInstant = function(id) if ITEMS[id] then return id, "", "", "", 0, ITEMS[id], id >= 60000 and 4 or 0 end end
  P.advance(3600)
  P.fire("AUCTION_HOUSE_SHOW")
  P.rows = { item(60001, 30000), item(60001, 31000), item(60001, 45000), item(60000, 90000), item(60002, 100000) }
  QF.startScan(); runScan(P)
  P.advance(86400)
  local today = QF.today()
  QF.db.h.F["p:1234"] = C.encode({ { d = today - 1, min = 500, med = 600, n = 2, s = 0, early = 0, late = 0, new = 0 },
    { d = today, min = 400, med = 500, n = 3, s = 0, early = 0, late = 0, new = 0 } }) -- a pet's history
  QF.startScan(); runScan(P, true) -- the scan is done, the job after it is not
  local rule, KEY = QF.defaultRule(), link(60001, "Item 60001")
  local function judged(price, c)
    c = c or QF.ctx()
    local f = QF.fair("60001", 60001, c, price, QF.factsFor(60001))
    return f, QF.verdict(price, f, rule, c)
  end
  -- before the market phases end: the real memo says reading, everywhere
  eq(QF.marketReady("F"), false, "the phases still run")
  local f, v = judged(30000)
  eq(v.gate, "reading"); eq(v.star, nil)
  local g, gate = QF.goodBuy(f, rule, QF.ctx())
  eq(g, nil); eq(gate, "reading")
  ok(tooltipLines(P, KEY):find("Good buy up to=none yet: reading your last scan", 1, true), tooltipLines(P, KEY))
  drain(P)
  eq(QF.marketReady("F"), true)
  f, v = judged(30000)
  ok(v.gate ~= "reading", "judged in full once QF.onMarket fired: " .. tostring(v.gate))
  ok(not tooltipLines(P, KEY):find("reading your last scan", 1, true), "the tooltip too")
  -- pets: the supply memo is keyed by hk, pets included
  local m = QF.sup.F
  ok(m.s["p:1234"] and m.s["p:1234"][m.d0], "the pet's d0 point")
  eq(QF.supplyOf("F", "p:1234").n, 3, "the pet's own supply, not 'nothing listed'")
  -- a key with no gear group (the pet) takes the same facts: its listings low first, a cap from its own 7-day sales
  local ip, b36p = QF.db.snap.F.i, C.b36
  ip["p:1234"] = "0=" .. b36p(400 * 4) .. "," .. b36p(450 * 4) .. "," .. b36p(700 * 4)
  QF.db.sales.F["p:1234"] = (today - 1) .. ":401," .. (today - 2) .. ":402," .. today .. ":403"
  QF.fairChanged()
  local fp = QF.fair("p:1234", nil, QF.ctx(), 400)
  eq(fp.gear, false); eq(fp.j.lo1, 400); eq(fp.j.lo2, 450); eq(fp.j.copies, 3); eq(fp.j.depth, nil)
  eq(fp.j.n7, 3); eq(fp.j.copyCap, 3, "3 sales in 7 days: a cap of 3, not 2")
  -- non-gear's 14-day window (266): a sale 13 days ago counts and passes evidence, one 14 days ago does not
  ip["p:1234"] = ip["p:1234"] .. ("," .. b36p(500 * 4)):rep(4) -- 7 listed: Some evidence with one sale
  QF.db.sales.F["p:1234"] = (today - 13) .. ":401," .. (today - 14) .. ":402"
  QF.fairChanged()
  fp = QF.fair("p:1234", nil, QF.ctx(), 400)
  eq(fp.j.n14, 1, "13 days ago in, 14 out"); eq(fp.j.newest, 401); eq(fp.j.n7, 0)
  local vp = QF.verdict(400, fp, rule, QF.ctx())
  ok(not table.concat(C.stealGate(vp.x, true), ","):find("evidence", 1, true), "a 13-day-old sale is evidence")
  ip["p:1234"], QF.db.sales.F["p:1234"] = nil, nil
  QF.fairChanged()
  -- lo1, lo2 and copies: every listing of the item, yours too, in token order (not sorted)
  local i, b36 = QF.db.snap.F.i, C.b36
  local was = i["60001"]
  i["60001"] = "0=" .. b36(45000 * 4) .. "," .. b36(31000 * 4) .. "," .. b36(30000 * 4) .. "," .. b36(60001 * 4)
  QF.fairChanged()
  local c = QF.ctx()
  c.mine = { [60001] = { at = { ["0:60001"] = 1 }, prices = { 60001 } } } -- your post up at the scan
  f, v = judged(30000, c)
  eq(f.j.depth, nil); eq(f.j.lo1, 30000); eq(f.j.lo2, 31000, "a lower price later keeps the old low as lo2")
  eq(f.j.copies, 4, "3 others + yours")
  i["60001"] = "0=" .. b36(30000 * 4) .. "," .. b36(31000 * 4) .. "," .. b36(60001 * 4)
  QF.fairChanged()
  f, v = judged(30000, c)
  eq(f.j.copies, 3, "2 others + yours"); eq(f.j.copyCap, 2)
  local all = table.concat(C.stealGate(v.x, true), ",")
  ok(all:find("listed", 1, true), "yours counts toward too many copies: " .. all)
  -- a suffix-less key's cap: its sales of 7 days, not 14
  i["60001"] = "0=" .. b36(30000 * 4) .. "," .. b36(31000 * 4) .. "," .. b36(45000 * 4) .. "," .. b36(46000 * 4)
  local function sold(days) -- distinct prices, never under half the key's view (rule 157)
    local t = {}
    for k, d in ipairs(days) do t[k] = (today - d) .. ":" .. (40000 + k) end
    QF.db.sales.F["60001"] = table.concat(t, ",")
    QF.fairChanged()
    return judged(30000)
  end
  f, v = sold({ 10, 10, 10, 10, 10, 2 })
  eq(f.j.copies, 4); eq(f.j.n7, 1, "one sale in 7 days"); eq(f.j.copyCap, 2)
  ok(table.concat(C.stealGate(v.x, true), ","):find("listed", 1, true), "4 copies over a cap of 2")
  f, v = sold({ 10, 10, 3, 3, 3, 2 })
  eq(f.j.n7, 4); eq(f.j.copyCap, 4)
  ok(not table.concat(C.stealGate(v.x, true), ","):find("listed", 1, true), "4 copies within a cap of 4")
  -- gear's 14-day window (266): a sale seen 13 days ago counts and passes evidence; your sale 14 days ago does not
  f, v = sold({ 13 })
  eq(f.j.n14, 1, "seen 13 days ago: in the window"); eq(f.j.newest, 40001); eq(f.j.n7, 0)
  ok(not table.concat(C.stealGate(v.x, true), ","):find("evidence", 1, true), "a 13-day-old sale is evidence")
  QF.db.sales.F["60001"] = nil
  QF.fairChanged()
  local cs = QF.ctx()
  cs.outs = { [60001] = { { out = "sold", t = (today - 14) * 86400 + 43200, key = "60001", ask = 40000 } } }
  f, v = judged(30000, cs)
  eq(f.j.n14, 0, "your sale 14 days ago: out of the window"); eq(f.j.newest, nil)
  ok(table.concat(C.stealGate(v.x, true), ","):find("evidence", 1, true), "no sale in 14 days: evidence fails")
  -- a suffixed key's cap is 2 whatever its 7-day sales (263)
  QF.learnSuffix("Item 60001 of the Bear", "Item 60001", true, "60001:b12722")
  i["60001"] = "b12722=" .. b36(30000 * 4) .. "," .. b36(31000 * 4) .. "," .. b36(45000 * 4)
  QF.db.sales.F["60001"] = (today - 1) .. ":40001:b12722," .. (today - 2) .. ":40002:b12722," .. (today - 3) .. ":40003:b12722"
  QF.fairChanged()
  local fb, cb = QF.factsFor(60001), QF.ctx()
  fb.sfx = "of the Bear"
  f = QF.fair("60001", 60001, cb, 30000, fb)
  v = QF.verdict(30000, f, rule, cb)
  eq(f.name, "of the Bear"); eq(f.j.n7, 3); eq(f.j.copies, 3); eq(f.j.copyCap, 2, "a suffix: 2, not its 3 sales")
  ok(table.concat(C.stealGate(v.x, true), ","):find("listed", 1, true), "3 copies over a cap of 2")
  QF.db.sales.F["60001"] = nil
  -- S-own: your expired or cancelled post on this key in the last 7 days
  local function yours(out, ago)
    local cx = QF.ctx()
    cx.outs = { [60001] = { { out = out, t = cx.now - ago, key = "60001", ask = 50000 } } }
    local fy, vy = judged(30000, cx)
    return fy.j.yoursBad, table.concat(C.stealGate(vy.x, true), ",")
  end
  local bad, gates = yours("expired", 7 * 86400 - 60)
  eq(bad, true); ok(gates:find("yours", 1, true), "an expiry 7 days ago less a minute: " .. gates)
  bad, gates = yours("expired", 7 * 86400 + 60)
  eq(bad, false); ok(not gates:find("yours", 1, true), "7 days and a minute: out of the window")
  bad, gates = yours("cancel", 3600)
  eq(bad, true, "a cancel counts too"); ok(gates:find("yours", 1, true), gates)
  -- S-own on a key with no gear group: the same 7 days of your expired or cancelled posts, with a sale in 14 days
  ip["2589"] = "0=" .. b36(10000 * 4) .. "," .. b36(50000 * 4)
  QF.db.sales.F["2589"] = (today - 1) .. ":50001," .. (today - 3) .. ":50002"
  QF.fairChanged()
  local function yoursNG(out, ago)
    local cx = QF.ctx()
    cx.outs = { [2589] = { { out = out, t = cx.now - ago, key = "2589", ask = 50000 } } }
    local fn = QF.fair("2589", 2589, cx, 10000)
    eq(fn.gear, false); eq(fn.j.n14, 2)
    return QF.verdict(10000, fn, rule, cx).gate
  end
  eq(yoursNG("expired", 7 * 86400 - 60), "yours", "non-gear: an expiry 7 days ago less a minute")
  eq(yoursNG("cancel", 3600), "yours", "non-gear: a cancel")
  eq(yoursNG("expired", 8 * 86400), nil, "non-gear: 8 days ago, out of the window")
  ip["2589"], QF.db.sales.F["2589"] = nil, nil
  QF.fairChanged()
  i["60001"] = was
  for k = 0, 3 do ITEMS[60000 + k], INV[60000 + k] = nil, nil end
end)

-- An item with suffixes (docs/V043_SPEC.md G): 60001's Bear and Owl keys judged on a fresh snapshot; judged(sfx, bear,
-- owl, none) lists those copies (at 30000, 40000, 50000) and returns the judged key's f and every gate it fails.
local function suffixWorld()
  local meds = { [60000] = { req = 50 } }
  for i = 1, 3 do meds[60000 + i] = { req = 50, p = 100000 } end
  local P = plateWorld(meds)
  local QF, C = P.QF, P.Core
  for i = 0, 3 do ITEMS[60000 + i], INV[60000 + i] = 4, 7 end
  P.env.C_Item.GetItemInfoInstant = function(id) if ITEMS[id] then return id, "", "", "", 0, ITEMS[id], id >= 60000 and 4 or 0 end end
  P.advance(3600)
  P.fire("AUCTION_HOUSE_SHOW")
  P.rows = { item(60001, 30000), item(60001, 31000), item(60000, 90000), item(60002, 100000) }
  QF.startScan(); runScan(P)
  local rule, b36, i = QF.defaultRule(), C.b36, QF.db.snap.F.i
  QF.learnSuffix("Item 60001 of the Bear", "Item 60001", true, "60001:b12722")
  QF.learnSuffix("Item 60001 of the Owl", "Item 60001", true, "60001:b12723")
  local function toks(p, n) return (("," .. b36(p * 4)):rep(n):sub(2)) end -- n copies at p
  local function judged(sfx, bear, owl, none)
    i["60001"] = "b12722=" .. toks(30000, bear) .. ";b12723=" .. toks(40000, owl) .. (none and (";0=" .. toks(50000, none)) or "")
    QF.fairChanged()
    local fx, c, p = QF.factsFor(60001), QF.ctx(), sfx == "0" and 50000 or 30000
    fx.sfx = sfx
    local f = QF.fair("60001", 60001, c, p, fx)
    return f, table.concat(C.stealGate(QF.verdict(p, f, rule, c).x, true), ",")
  end
  local function done()
    i["60001"], QF.db.sales.F = nil, {}
    QF.fairChanged()
    for k = 0, 3 do ITEMS[60000 + k], INV[60000 + k] = nil, nil end
  end
  return P, QF, judged, done
end

T("listed_this_key: the listed gate counts the judged key's copies, not the item's other suffixes (V043 G)", function()
  local _, _, judged, done = suffixWorld()
  local f, all = judged("of the Bear", 2, 25)
  eq(f.j.copies, 2); ok(not all:find("listed", 1, true), "27 of the item, 2 of the Bear: no listed: " .. all)
  f, all = judged("of the Bear", 3, 25)
  eq(f.j.copies, 3); ok(all:find("listed", 1, true), "3 of the Bear: listed: " .. all)
  f, all = judged("0", 25, 0, 2)
  eq(f.name, "0"); eq(f.j.copies, 2); ok(not all:find("listed", 1, true), "a 0 key of a suffixed item: its own copies: " .. all)
  f, all = judged("0", 25, 0, 3)
  eq(f.j.copies, 3); ok(all:find("listed", 1, true), "3 copies of the 0 key: listed: " .. all)
  done()
end)

T("newestDay: f.j.newestDay is the newest counted sale's day (V043 1)", function()
  local _, QF, judged, done = suffixWorld()
  local today = QF.today()
  QF.db.sales.F["60001"] = (today - 3) .. ":30500:b12722," .. (today - 1) .. ":30400:b12722," .. (today - 1) .. ":15000:b12722,"
    .. today .. ":14999:b12722" -- the last is under half the Bear's view: left out (rule 157)
  local f = judged("of the Bear", 2, 25)
  eq(f.j.newestDay, today - 1, "the newest kept sale's day, not the left-out one's"); eq(f.j.newest, 15000)
  QF.db.sales.F["60001"] = nil
  eq(judged("of the Bear", 2, 25).j.newestDay, nil, "no sale: no day")
  done()
end)

T("keysOf's k.left and QF.salesDays: the seen sales rule 157 left out; the house's sales days (V043 2)", function()
  local _, QF, judged, done = suffixWorld()
  local today = QF.today()
  QF.db.sales.F["60001"] = (today - 3) .. ":30500:b12722," .. (today - 1) .. ":30400:b12722," .. (today - 1) .. ":15000:b12722,"
    .. today .. ":14999:b12722"
  judged("of the Bear", 2, 25)
  local k = QF.itemKeys(60001)["of the Bear"]
  eq(k.view.m, 30000)
  local kept = {}
  for _, o in ipairs(k.outs) do kept[#kept + 1] = o.ask end
  table.sort(kept)
  eq(table.concat(kept, ","), "15000,30400,30500", "half the view exactly is kept")
  eq(#k.left, 1); eq(k.left[1].ask, 14999); eq(k.left[1].out, "seen"); eq(k.left[1].t, today * 86400 + 43200, "dated as outs")
  -- every item's sales days within 14, never db.h's span; memoized until a scan
  QF.db.sales.F = { ["60001"] = (today - 1) .. ":30400:b12722," .. (today - 3) .. ":30500", ["60002"] = (today - 3) .. ":1,"
    .. (today - 13) .. ":2," .. (today - 14) .. ":3" }
  eq(QF.salesDays("F", today), 3, "days 1, 3 and 13 ago; 14 ago is out"); eq(QF.salesDays("G", today), 0)
  QF.db.sales.F["60003"] = (today - 5) .. ":4"
  eq(QF.salesDays("F", today), 3, "memoized")
  QF.fire(QF.onScanDone)
  eq(QF.salesDays("F", today), 4, "a scan wipes the memo")
  done()
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
