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
  [10129] = 4, [15420] = 4 }

local function newWorld(db)
  local w = { time = 1795549090, ms = 0, frames = {}, timers = {}, printed = {}, calls = {}, rows = {}, search = {},
    owned = {}, map = 1456, loaded = {}, tooltip = {}, vendor = {}, base = {} }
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
    RequestLoadItemDataByID = function(id) record("RequestLoadItemDataByID", id); w.loaded[id] = true end,
    GetItemInfo = function(link)
      local id = type(link) == "number" and link or tonumber(link:match("item:(%d+)"))
      record("GetItemInfo", id)
      if w.vendor[id] or w.base[id] then return w.base[id] or "n", link, 2, 1, 1, "", "", 1, "", 0, w.vendor[id] end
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
      return r.name or "x", nil, r.count, r.q, nil, 1, nil, 0, 0, r.buyout, 0, nil, nil, nil, nil, 0, r.id, true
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
  eq(db.opt.minDays, 3); eq(db.opt.defaultMaxPct, 0.6); eq(db.opt.defaultMinProfit, 10000); eq(db.opt.sound, true)
  ok(db.h.F and db.h.G and db.sold.F and db.sold.G and db.keymap and db.log and db.searches, "tables")
  eq(readyCalls, 1, "onReady fired once")
  eq(A.registered("ADDON_LOADED"), false, "ADDON_LOADED unregistered")
end)

T("defaults fill missing keys only, and old history is pruned", function()
  local today = math.floor(1795549090 / 86400)
  local fresh = today .. ":100:100:1:0:0:0:0"
  local db = { house = "G", opt = { minDays = 5 }, h = { F = { old = "1:1:1:1:0:0:0:0", fresh = fresh } } }
  local B = newWorld(db)
  B.fire("ADDON_LOADED", "QuickFlips")
  eq(B.QF.db, db, "same table")
  eq(db.house, "G"); eq(db.opt.minDays, 5); eq(db.opt.keepDays, 14); eq(db.opt.cut.F, 0.05)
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

T("market lookup falls back to the itemID key", function()
  local today = A.QF.today()
  A.QF.db.h.F["15420"] = A.Core.encode({
    { d = today - 2, min = 3000, med = 3500, n = 4, s = 0, early = 1, late = 0, new = 0 },
    { d = today - 1, min = 2000, med = 2500, n = 4, s = 0, early = 1, late = 1, new = 0 },
    { d = today, min = 4000, med = 4500, n = 5, s = 0, early = 0, late = 0, new = 1 },
  })
  local v, src, n = A.QF.market("15420:s1017", 15420)
  eq(v, 3000, "value"); eq(src, "M", "source"); eq(n, 3, "samples")
  eq(A.QF.market("15420:s1017"), nil, "no fallback without itemID")
  A.QF.db.sold.F["15420:s1017"] = "100,200,300"
  v, src = A.QF.market("15420:s1017", 15420)
  eq(v, 200, "exact key wins"); eq(src, "E")
  A.QF.db.sold.F["15420:s1017"] = nil
end)

T("dealFor uses the market, and returns nil without market or vendor flip", function()
  local deal, market, source = A.QF.dealFor(1000, "15420:s1017", 15420, nil)
  eq(market, 3000); eq(source, "M")
  local st = A.Core.stats(A.QF.db.h.F["15420"], A.QF.today())
  local want = A.Core.deal(1000, { market = 3000, cut = 0.05, deposit = A.QF.deposit(nil, 3), str = st.str, samples = 3,
    copperOK = true })
  eq(deal.profit, want.profit, "profit"); eq(deal.score, want.score, "score")
  eq(A.QF.dealFor(1000, "999", 999, nil), nil, "no market, no vendor")
  eq(A.QF.dealFor(1000, "999", 999, 900), nil, "vendor below price")
  local vd, vm = A.QF.dealFor(1000, "999", 999, 1500)
  ok(vd and vd.vendorFlip, "vendor flip without market"); eq(vd.vendorProfit, 500); eq(vm, nil, "market nil")
  eq(A.QF.deposit(5598, 1), 279, "deposit 2h"); eq(A.QF.deposit(5598, 3), 3358, "deposit 24h")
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

T("tooltip block: market, listed, max buy, last buy; nothing when unknown or forbidden", function()
  local s = tooltipLines(A, KNIGHT)
  ok(s:find("Your last buy=5000c", 1, true), "last buy: " .. s)
  ok(s:find("QuickFlips", 1, true), "header")
  eq(s:find("Market value", 1, true), nil, "no market for the knight")
  local sfx = "|cnIQ2:|Hitem:15420:0:0:0:0:0:1017:12345:30:0:0:0:0|h[Thing of the Owl]|h|r"
  s = tooltipLines(A, sfx)
  ok(s:find("Market value (M)=3000c", 1, true), "market: " .. s)
  ok(s:find("Listed · sell-through=5 · 60%", 1, true), "listed: " .. s)
  ok(s:find("Max buy (30% return)=", 1, true), "max buy: " .. s)
  eq(tooltipLines(A, link(999, "Nothing")), "", "unknown item adds nothing")
  eq(tooltipLines(A, nil), "", "nil link")
  ok(tooltipLines(A, nil, false, { id = 15420 }):find("Market value (M)=3000c", 1, true), "no link (Browse row): itemID from the data")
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
  slash("opt minDays 4"); eq(A.QF.db.opt.minDays, 4)
  slash("opt defaultMinProfit 25000"); eq(A.QF.db.opt.defaultMinProfit, 25000)
  slash("opt keepDays 0"); eq(A.QF.db.opt.keepDays, 14, "keepDays 0 refused")
  slash("opt cut 3"); eq(A.QF.db.opt.cut.F, 0.05, "not a top-level numeric option")
  slash("opt minDays x"); eq(A.QF.db.opt.minDays, 4, "not a number")
  A.QF.db.opt.minDays = 3
  local toggled = 0
  slash(""); ok(A.said("panel is not loaded"), "no panel yet")
  A.QF.togglePanel = function() toggled = toggled + 1 end
  slash(""); eq(toggled, 1, "toggle")
  A.printed = {}
  slash("stats"); ok(A.said("log events"), "stats"); ok(A.said("last scan: never"), "never scanned")
  slash("help"); ok(A.said("/qf scan"), "help")
  slash("scan"); ok(A.said("open the Auction House"), "scan via slash refused while closed")
  local good, bad = allTagged(A); ok(good, "untagged message: " .. tostring(bad))
end)

T("reload rebuilds the last-buy cache and unfilled posts from the log", function()
  local A2 = newWorld(A.QF.db)
  A2.fire("ADDON_LOADED", "QuickFlips")
  ok(tooltipLines(A2, KNIGHT):find("Your last buy=5000c", 1, true), "last buy after reload")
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

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
