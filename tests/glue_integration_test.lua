-- Integration test (Lua 5.1), from the repo root: lua5.1 tests/glue_integration_test.lua
-- Loads every file listed in QuickFlips.toc, in order, into one mock WoW and drives the whole flow:
-- load -> AH open -> scan -> tooltip -> saved search -> Next (key binding) -> deals -> open deal ->
-- target -> Buy -> purchase logged -> /qf ledger -> post -> sold mail -> flip listed; then an AH close
-- mid-scan; then the global-write audit.
-- Every mock API and frame-method call is recorded. Exit code 1 on any failure.
local root = (arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."
local ADDON = root .. "/QuickFlips/"

local passed, failed = 0, 0
local function T(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function ok(v, msg) if not v then error(msg or "assertion failed", 2) end end
local function readFile(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

-- call log ---------------------------------------------------------------------------------------
local calls = {}
local function rec(name, fn)
  return function(...)
    calls[#calls + 1] = { name = name, args = { ... } }
    if fn then return fn(...) end
  end
end
local function count(name)
  local n = 0
  for _, c in ipairs(calls) do if c.name == name then n = n + 1 end end
  return n
end
local function lastCall(name)
  for i = #calls, 1, -1 do if calls[i].name == name then return calls[i] end end
end

-- world ------------------------------------------------------------------------------------------
local W = { time = 1795549090, ms = 0, money = 10 ^ 9, ready = true, map = 1456, hasTransmog = true,
  rows = {}, browse = {}, search = {}, owned = {}, keyInfo = {}, items = {}, loaded = {}, inbox = {},
  timers = {}, tickers = {}, printed = {}, tooltipHooks = {} }
local CLASS = { [3842] = 4, [9774] = 4, [12998] = 2, [2589] = 4, [118] = 0, [2000] = 15, [3843] = 4, [5000] = 4 }

-- mock frames: any CamelCase method exists and is recorded; mock state lives in __ fields
local frames, M, Obj = {}, {}, {}
function M.SetScript(f, k, fn) f.__scripts[k] = fn end
function M.GetScript(f, k) return f.__scripts[k] end
function M.Show(f) if not f.__shown then f.__shown = true; if f.__scripts.OnShow then f.__scripts.OnShow(f) end end end
function M.Hide(f) if f.__shown then f.__shown = false; if f.__scripts.OnHide then f.__scripts.OnHide(f) end end end
function M.SetShown(f, v) if v then M.Show(f) else M.Hide(f) end end
function M.IsShown(f) return f.__shown end
function M.Enable(f) f.__enabled = true end
function M.Disable(f) f.__enabled = false end
function M.SetEnabled(f, v) f.__enabled = v and true or false end
function M.IsEnabled(f) return f.__enabled end
function M.SetText(f, t) f.__text = t end
function M.GetText(f) return f.__text end
function M.SetChecked(f, v) f.__checked = v and true or false end
function M.GetChecked(f) return f.__checked end
function M.RegisterEvent(f, e) f.__events[e] = true end
function M.UnregisterEvent(f, e) f.__events[e] = nil end
function M.RegisterForClicks(f, ...) f.__clicks = { ... } end
function M.SetPoint(f, ...) f.__points[#f.__points + 1] = { ... } end
function M.ClearAllPoints(f) f.__points = {} end
function M.IsVisible(f)
  while f do
    if not f.__shown then return false end
    f = f.__parent
  end
  return true
end
local function newObj(otype, name, parent, tpl, label)
  local o = setmetatable({ __type = otype, __name = name, __parent = parent, __template = tpl, __label = label or otype,
    __scripts = {}, __events = {}, __points = {}, __shown = true, __enabled = true }, Obj)
  frames[#frames + 1] = o
  return o
end
function M.CreateFontString(f, name, layer, tpl) return newObj("FontString", name, f, tpl) end
function M.CreateTexture(f, name, layer, tpl) return newObj("Texture", name, f, tpl) end
function M.GetFontString(f) f.__fs = f.__fs or newObj("FontString", nil, f); return f.__fs end
Obj.__index = function(o, k)
  if type(k) ~= "string" or not k:match("^%u") then return nil end
  return function(self, ...)
    calls[#calls + 1] = { name = rawget(self, "__label") .. ":" .. k, args = { ... } }
    if M[k] then return M[k](self, ...) end
  end
end

-- Rule 2 guard: every dispatch into addon code runs inside a context. The query mocks below
-- record a violation unless the context is a press (click, key binding, typed slash command),
-- the AH is open and it is the press's first query; PlaceBid only inside the Buy OnClick.
local ctx, ctxFrame, pressQueries, violations = "load", nil, 0, {}
local PRESS = { click = true, binding = true, slash = true }
local function within(c, frame, fn, ...)
  local oc, of = ctx, ctxFrame
  ctx, ctxFrame = c, frame
  if PRESS[c] then pressQueries = 0 end
  local fine, err = pcall(fn, ...)
  ctx, ctxFrame = oc, of
  if not fine then error(err, 0) end
end
local function query(name)
  return function()
    pressQueries = pressQueries + 1
    local why = (not PRESS[ctx] and ("from " .. ctx)) or (not W.open and "while the AH is closed")
      or (pressQueries > 1 and "twice in one press") or nil
    if name == "ReplicateItems" then
      if W.lastRep and W.time - W.lastRep < 900 then why = why or "within 900 s" end
      W.lastRep = W.time
    elseif not W.ready then
      why = why or "while the throttle is busy"
    end
    if why then violations[#violations + 1] = name .. " " .. why end
  end
end

local function fire(event, ...)
  if event == "AUCTION_HOUSE_SHOW" then W.open = true elseif event == "AUCTION_HOUSE_CLOSED" then W.open = false end
  for _, f in ipairs(frames) do
    if f.__events[event] and f.__scripts.OnEvent then within("event", f, f.__scripts.OnEvent, f, event, ...) end
  end
end
local function registered(event)
  for _, f in ipairs(frames) do if f.__events[event] then return true end end
  return false
end
local function find(pred)
  for _, f in ipairs(frames) do if pred(f) then return f end end
end
local function onClick(f) within("click", f, f.__scripts.OnClick, f, "LeftButton", false) end
local function postClick(f) within("postclick", f, f.__scripts.PostClick, f, "LeftButton", false) end
local function click(f)
  onClick(f)
  if f.__scripts.PostClick then postClick(f) end
end
-- one rendered frame: every OnUpdate script once; returns how many ran
local function tick()
  local n = 0
  for _, f in ipairs(frames) do
    local u = f.__scripts.OnUpdate
    if u then n = n + 1; within("onupdate", f, u, f, 0.016) end
  end
  return n
end
local function advance(sec)
  W.time = W.time + sec
  local due, keep = {}, {}
  for _, t in ipairs(W.timers) do if t.at <= W.time then due[#due + 1] = t else keep[#keep + 1] = t end end
  W.timers = keep
  for _, t in ipairs(due) do within("timer", nil, t.fn) end
end
local function runTickers()
  for _, t in ipairs(W.tickers) do if not t.cancelled then within("ticker", nil, t.fn) end end
end
local function said(text)
  for _, p in ipairs(W.printed) do if p:find(text, 1, true) then return p end end
end

-- mock WoW API -------------------------------------------------------------------------------------
local G = {
  string = string, table = table, math = math, pairs = pairs, ipairs = ipairs, tonumber = tonumber, tostring = tostring,
  type = type, select = select, next = next, unpack = unpack, error = error, assert = assert, pcall = pcall,
  setmetatable = setmetatable, getmetatable = getmetatable, rawget = rawget, rawset = rawset,
}
G.Enum = {
  ItemClass = { Consumable = 0, Weapon = 2, Armor = 4, Tradegoods = 7, Recipe = 9, Miscellaneous = 15, Battlepet = 17 },
  ItemArmorSubclass = { Generic = 0, Cloth = 1, Leather = 2, Mail = 3, Plate = 4, Shield = 6 },
  InventoryType = { IndexHeadType = 1, IndexNeckType = 2, IndexShoulderType = 3, IndexChestType = 5, IndexWaistType = 6,
    IndexLegsType = 7, IndexFeetType = 8, IndexWristType = 9, IndexHandType = 10, IndexFingerType = 11, IndexTrinketType = 12,
    IndexCloakType = 16, IndexRobeType = 20, IndexHoldableType = 23 },
  TooltipDataType = { Item = 0 },
  AuctionHouseFilter = { UncollectedOnly = 1, PoorQuality = 6, CommonQuality = 7, UncommonQuality = 8, RareQuality = 9, EpicQuality = 10 },
  AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4 },
}
G.SOUNDKIT = { RAID_WARNING = 8959 }
G.ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff", r = 1, g = 1, b = 1 }, [2] = { hex = "|cff1eff00", r = 0.1, g = 1, b = 0 },
  [3] = { hex = "|cff0070dd", r = 0, g = 0.4, b = 0.9 }, [4] = { hex = "|cffa335ee", r = 0.6, g = 0.2, b = 0.9 } }
G.SlashCmdList = {}
G.date = os.date
G.AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
G.AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
G.AUCTION_WON_MAIL_SUBJECT = "Auction won: %s"
G.AUCTION_REMOVED_MAIL_SUBJECT = "Auction canceled: %s"
G.ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."
G.UIParent = newObj("Frame", "UIParent", nil, nil, "UIParent")
G.GameTooltip = newObj("Frame", "GameTooltip", nil, nil, "GameTooltip")
-- G.AuctionHouseFrame stays nil until the first AH open: Blizzard_AuctionHouseUI loads on demand

local function itemInfo(x)
  local id = type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
  local it = W.items[id]
  if it then return it.name, nil, 2, 30, 25, "", "", 1, "", 0, it.vendor end
end
local API = {
  C_AuctionHouse = {
    ReplicateItems = query("ReplicateItems"),
    GetNumReplicateItems = function() return #W.rows end,
    GetReplicateItemInfo = function(i)
      W.ms = W.ms + 1 -- each row costs 1 ms of frame time
      local r = W.rows[i + 1]
      if r.missing and not (r.loads and W.loaded[r.id]) then
        return "", nil, r.count, -1, nil, 1, nil, 0, 0, r.buyout, 0, nil, nil, nil, nil, 0, r.id, false
      end
      return "x", nil, r.count, r.q, nil, 1, nil, 0, 0, r.buyout, 0, nil, nil, nil, nil, 0, r.id, true
    end,
    GetReplicateItemLink = function(i) return W.rows[i + 1].link end,
    GetReplicateItemTimeLeft = function(i) return W.rows[i + 1].left end,
    IsThrottledMessageSystemReady = function() return W.ready end,
    SendBrowseQuery = query("SendBrowseQuery"),
    GetBrowseResults = function() return W.browse end,
    SendSearchQuery = query("SendSearchQuery"),
    GetNumItemSearchResults = function() return #W.search end,
    GetItemSearchResultInfo = function(_, i) return W.search[i] end,
    GetItemKeyInfo = function(k) return W.keyInfo[k.itemID] end,
    GetOwnedAuctions = function() return W.owned end,
    GetTimeLeftBandInfo = function() end,
    SupportsCopperValues = function() return true end,
    PlaceBid = function()
      if not (ctx == "click" and ctxFrame and ctxFrame.__scripts.PostClick) then
        violations[#violations + 1] = "PlaceBid from " .. ctx
      end
    end,
    PostItem = false, ConfirmPostItem = false, CancelAuction = false,
  },
  C_Item = {
    GetItemInfoInstant = function(id) if CLASS[id] then return id, "", "", "", 0, CLASS[id], 0 end end,
    RequestLoadItemDataByID = function(id) W.loaded[id] = true end,
    GetItemInfo = itemInfo,
    GetItemQualityByID = function() return 2 end,
    GetItemIconByID = function(x) return 5000 end,
    GetItemSubClassInfo = function() end, -- the editor falls back to its English labels
  },
  C_Map = { GetBestMapForUnit = function() return W.map end },
  C_TransmogCollection = { PlayerHasTransmogByItemInfo = function() return W.hasTransmog end },
  C_Timer = {
    After = function(sec, fn) W.timers[#W.timers + 1] = { at = W.time + sec, fn = fn } end,
    NewTicker = function(sec, fn)
      local t = { sec = sec, fn = fn }
      t.Cancel = function() t.cancelled = true end
      W.tickers[#W.tickers + 1] = t
      return t
    end,
  },
  TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) W.tooltipHooks[#W.tooltipHooks + 1] = { kind = kind, fn = fn } end },
}
for nsName, t in pairs(API) do
  G[nsName] = {}
  for k, fn in pairs(t) do G[nsName][k] = rec(nsName .. "." .. k, fn or nil) end
end
local API_FNS = {} -- every C_* function as the mock built it, before any addon file loads
for nsName in pairs(API) do for k, fn in pairs(G[nsName]) do API_FNS[nsName .. "." .. k] = fn end end
local GLOBAL_FN = {
  CreateFrame = function(otype, name, parent, tpl) return newObj(otype, name, parent, tpl) end,
  GetServerTime = function() return W.time end,
  GetTime = function() return W.time end,
  debugprofilestop = function() return W.ms end,
  GetMoney = function() return W.money end,
  GetMoneyString = function(c) assert(c >= 0, "GetMoneyString got a negative"); return c .. "c" end,
  -- the inbox is only ever read: any other mail call is an unknown global and errors
  GetInboxNumItems = function() return #W.inbox, #W.inbox end,
  GetInboxHeaderInfo = function(i)
    local m = W.inbox[i]
    return nil, nil, "Auction House", m.subject, m.money, 0, m.daysLeft, 0, false, false, false, false, false
  end,
  GetInboxInvoiceInfo = function() end,
  GetBindingKey = function() return nil end,
  PlaySound = function() end,
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
  print = function(...) W.printed[#W.printed + 1] = table.concat({ ... }, " ") end,
}
for k, fn in pairs(GLOBAL_FN) do G[k] = rec(k, fn) end

-- strict environment: unknown reads error, every global write is recorded
local MAYBE_NIL = { QuickFlipsDB = true, AuctionHouseFrame = true, issecretvalue = true }
local writes = {}
local env = setmetatable({}, {
  __index = function(_, k)
    local v = G[k]
    if v == nil and not MAYBE_NIL[k] then error("read unknown global " .. tostring(k), 2) end
    return v
  end,
  __newindex = function(_, k, v) writes[#writes + 1] = k; G[k] = v end,
})

-- load the addon exactly as the TOC lists it -------------------------------------------------------
local toc = readFile(ADDON .. "QuickFlips.toc")
local files = {}
for line in toc:gmatch("[^\r\n]+") do
  local f = line:match("^%s*([%w_]+%.lua)%s*$")
  if f then files[#files + 1] = f end
end
local ns = {}
for _, f in ipairs(files) do
  local chunk = assert(loadfile(ADDON .. f))
  setfenv(chunk, env)
  chunk("QuickFlips", ns)
end
local QF, Core = ns.QF, ns.Core
ctx = "test" -- addon code the test calls directly is not a press either

local function link(id, name)
  return "|cnIQ2:|Hitem:" .. id .. "::::::::1:1491:::::::::|h[" .. name .. "]|h|r"
end
local GIL = link(3842, "Green Iron Leggings")
local today = math.floor(W.time / 86400)
local function pt(d, min) return { d = d, min = min, med = min, n = 3, s = 0, early = 0, late = 0, new = 0 } end

-- SavedVariables load after the files run and before ADDON_LOADED: two earlier days of history
G.QuickFlipsDB = { h = { F = { ["3842"] = Core.encode({ pt(today - 2, 40000), pt(today - 1, 42000) }) } } }
W.items[3842] = { name = "Green Iron Leggings", vendor = 500 }
W.items[5000] = { name = "Junk Armor", vendor = 300 }
W.keyInfo[3842] = { itemName = "Green Iron Leggings", quality = 2, isEquipment = true }

local function tooltip(lnk)
  local tt = { lines = {} }
  function tt:IsForbidden() return false end
  function tt:GetItem() return "n", lnk end
  function tt:AddLine(s) self.lines[#self.lines + 1] = s end
  function tt:AddDoubleLine(l, r) self.lines[#self.lines + 1] = l .. "=" .. r end
  for _, h in ipairs(W.tooltipHooks) do
    if h.kind == G.Enum.TooltipDataType.Item then h.fn(tt, {}) end
  end
  return table.concat(tt.lines, "\n")
end

local function pressBinding(body)
  local f = assert(loadstring(body))
  setfenv(f, env)
  within("binding", nil, f)
end
local function slash(msg) within("slash", nil, G.SlashCmdList.QUICKFLIPS, msg) end

local panel, buy, bindingBody
local IK = { itemID = 3842, itemLevel = 31, itemSuffix = 0, battlePetSpeciesID = 0 }

-- tests ------------------------------------------------------------------------------------------
T("TOC and Bindings.xml", function()
  eq(table.concat(files, ","), "Core.lua,Ledger.lua,Data.lua,Mail.lua,Scan.lua,Sniper.lua,UI.lua,LedgerUI.lua", "TOC load order")
  ok(toc:find("## Interface: 16001", 1, true), "interface 16001")
  ok(toc:find("## SavedVariables: QuickFlipsDB", 1, true), "saved variables")
  local xml = readFile(ADDON .. "Bindings.xml")
  local name, header, body = xml:match('<Binding%s+name="([%w_]+)"%s+header="([%w_]+)"%s*>(.-)</Binding>')
  eq(name, "QUICKFLIPS_NEXT", "binding name")
  eq(header, "QUICKFLIPS", "binding header")
  eq(type(G["BINDING_HEADER_" .. header]), "string", "header label defined")
  eq(type(G["BINDING_NAME_" .. name]), "string", "binding label defined")
  bindingBody = body
  ok(body:find("QuickFlips_Next()", 1, true), "binding calls QuickFlips_Next")
  eq(type(G.QuickFlips_Next), "function", "QuickFlips_Next defined")
end)

T("every cross-file QF name exists once all files are loaded", function()
  for _, k in ipairs({ "hooks", "fire", "say", "now", "today", "house", "cut", "keyFromLink", "idKey", "market",
    "lastSale", "deposit", "dealFor", "logEvent", "startScan", "scanState", "searchQuery", "openDeal", "togglePanel",
    "itemName", "fixNames", "ledger", "toggleLedger" }) do
    eq(type(QF[k]), "function", "QF." .. k)
  end
  for _, k in ipairs({ "onReady", "onAH", "onScanDone", "onDeals", "onTarget", "onLog", "snipe", "auctionCache", "ui" }) do
    eq(type(QF[k]), "table", "QF." .. k)
  end
end)

T("ADDON_LOADED applies defaults over the saved table", function()
  fire("ADDON_LOADED", "QuickFlips")
  eq(QF.db, G.QuickFlipsDB, "QF.db is QuickFlipsDB")
  eq(QF.db.opt.minDays, 3, "defaults filled")
  ok(QF.db.h.F["3842"], "saved history kept")
  eq(QF.house(), "F", "faction AH at Thunder Bluff")
end)

T("first AH open: panel created and docked once AuctionHouseFrame exists", function()
  fire("AUCTION_HOUSE_SHOW")
  eq(QF.ahOpen, true, "ahOpen")
  panel = QF.panel
  ok(panel, "panel created")
  eq(panel.__shown, true, "panel shown")
  eq(panel.__parent, G.UIParent, "parented to UIParent")
  eq(panel.__template, "BasicFrameTemplateWithInset", "template")
  local ticker = W.tickers[#W.tickers]
  ok(ticker and not ticker.cancelled, "ticker running while shown")
  G.AuctionHouseFrame = newObj("Frame", "AuctionHouseFrame", nil, nil, "AuctionHouseFrame") -- Blizzard UI now loaded
  runTickers()
  local p = panel.__points[1]
  ok(p, "panel anchored")
  eq(p[1], "TOPLEFT"); eq(p[2], G.AuctionHouseFrame, "anchored to AuctionHouseFrame"); eq(p[3], "TOPRIGHT")
  local toggle = find(function(f) return f.__text == "QuickFlips" and f.__parent == G.UIParent end)
  ok(toggle and toggle.__points[1] and toggle.__points[1][2] == G.AuctionHouseFrame, "toggle anchored")
  eq(#panel.__points, 1, "docked once")
end)

local function scanRows()
  local rows = {
    { id = 3842, q = 2, count = 1, buyout = 41000, left = 3, link = GIL },
    { id = 3842, q = 2, count = 1, buyout = 45000, left = 4, link = GIL },
    { id = 9774, q = 2, count = 1, buyout = 8000, left = 3, link = link(9774, "Late Loader"), missing = true, loads = true },
    { id = 12998, q = 2, count = 1, buyout = 45000, left = 3, missing = true },
    { id = 2589, q = 1, count = 1, buyout = 500, left = 3, link = link(2589, "Plain Thing") },
    { id = 118, q = 2, count = 1, buyout = 500, left = 3, link = link(118, "Potion") },
  }
  for i = 1, 20 do
    rows[#rows + 1] = { id = 2000, q = 2, count = 1, buyout = 1000 + i, left = 3, link = link(2000, "Filler") }
  end
  return rows
end

T("scan from the panel button: one ReplicateItems, time-sliced, retry pass, commit", function()
  W.rows = scanRows()
  local scanBtn = find(function(f) return f.__text == "Scan" and f.__parent == panel end)
  eq(scanBtn.__enabled, true, "Scan enabled before the first scan")
  local done = 0
  QF.onScanDone(function() done = done + 1 end)
  click(scanBtn)
  eq(count("C_AuctionHouse.ReplicateItems"), 1, "one ReplicateItems")
  eq(QF.db.lastScan, W.time, "cooldown saved at call time")
  fire("REPLICATE_ITEM_LIST_UPDATE")
  local worst, frames_ = 0, 0
  for _ = 1, 200 do
    if not QF.scanState().running then break end
    local before = W.ms
    if tick() == 0 then advance(3) else frames_ = frames_ + 1 end
    if W.ms - before > worst then worst = W.ms - before end
  end
  eq(QF.scanState().running, false, "scan finished")
  ok(worst <= 5, "a frame spent " .. worst .. " ms")
  ok(frames_ >= 5, "only " .. frames_ .. " frames")
  ok(said("Scan done: 23 listings, 3 items, 1 skipped"), "done message: " .. tostring(W.printed[#W.printed]))
  eq(count("C_Item.RequestLoadItemDataByID"), 2, "one load request per missing item")
  eq(done, 1, "onScanDone")
  local pts = Core.decode(QF.db.h.F["3842"])
  eq(#pts, 3, "today appended to the saved history")
  eq(pts[3].min, 41000, "today's min"); eq(pts[3].n, 2, "listings")
  ok(QF.db.h.F["9774"], "retried row committed")
  eq(QF.db.h.F["12998"], nil, "still-missing row dropped")
  eq(QF.db.h.F["2589"], nil, "quality 1 dropped"); eq(QF.db.h.F["118"], nil, "consumable dropped")
  runTickers()
  eq(scanBtn.__enabled, false, "Scan disabled during the cooldown")
end)

T("tooltip on a scanned item", function()
  local s = tooltip(GIL)
  ok(s:find("QuickFlips", 1, true), "header: " .. s)
  ok(s:find("Market value (M)=41000c", 1, true), "market: " .. s)
  ok(s:find("Listed · sell-through=2 · 50%", 1, true), "listed: " .. s)
  ok(s:find("Max buy (30% return)=29500c", 1, true), "max buy: " .. s)
  eq(s:find("Your last buy", 1, true), nil, "no buy yet")
end)

T("create a saved search in the editor", function()
  local newBtn = find(function(f) return f.__text == "New" and f.__parent.__parent == panel end) -- on the Snipe tab
  click(newBtn)
  local editor = find(function(f) return rawget(f, "inputs") end)
  eq(editor.__shown, true, "editor open")
  editor.inputs.name.__text = "Green legs"
  editor.inputs.minProfit.__text = "1"
  editor.checks["c4"].__checked = true
  click(find(function(f) return f.__text == "Save" and f.__parent == editor end))
  eq(#QF.db.searches, 1, "saved")
  local s = QF.db.searches[1]
  eq(s.name, "Green legs"); eq(s.minProfit, 10000, "gold to copper"); eq(s.maxPct, 0.6, "default max %")
  eq(s.rotate, true, "in rotation")
end)

T("key binding sends one browse query; results become deals", function()
  pressBinding(bindingBody)
  eq(count("C_AuctionHouse.SendBrowseQuery"), 1, "one query")
  local q = lastCall("C_AuctionHouse.SendBrowseQuery").args[1]
  eq(table.concat(q.filters, ","), "8,9,10", "quality filters")
  eq(q.itemClassFilters[1].classID, 4, "armor")
  eq(q.sorts[1].sortOrder, 0, "by price")
  eq(QF.snipe.waiting, "browse", "waiting")
  W.browse = {
    { itemKey = IK, minPrice = 15000, totalQuantity = 1, containsOwnerItem = false },
    { itemKey = { itemID = 3843, itemLevel = 31, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 10, totalQuantity = 1, containsOwnerItem = true },
    { itemKey = { itemID = 2000, itemLevel = 1, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 900, totalQuantity = 5, containsOwnerItem = false },
    { itemKey = { itemID = 5000, itemLevel = 10, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 100, totalQuantity = 1, containsOwnerItem = false },
    { itemKey = { itemID = 7414, itemLevel = 28, itemSuffix = 12, battlePetSpeciesID = 0 }, minPrice = 900, totalQuantity = 1, containsOwnerItem = false },
  }
  W.keyInfo[7414] = { itemName = "Infiltrator Pants of the Eagle", quality = 2, isEquipment = true } -- no market: no deal
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(QF.snipe.waiting, nil, "waiting cleared")
  eq(#QF.snipe.deals, 0, "judging waits for the next frame")
  tick()
  local deals = QF.snipe.deals
  eq(#deals, 2, "market deal and vendor flip; own row and no-market row skipped")
  eq(deals[1].row.itemKey.itemID, 3842, "best score first")
  eq(deals[1].market, 41000, "market from the scan history"); eq(deals[1].source, "M")
  eq(deals[1].deal.profit, 23350, "profit"); eq(deals[1].isNew, true, "NEW")
  eq(deals[2].row.itemKey.itemID, 5000); eq(deals[2].deal.vendorFlip, true, "vendor flip")
  eq(count("PlaySound"), 1, "one sound"); ok(said("2 new deal(s) in Green legs"), "chat line")
  local list = find(function(f) return rawget(f, "rows") and f.rows[1].item == deals[1] end)
  ok(list, "deal list shows the deals")
  local r1, r2 = list.rows[1], list.rows[2]
  eq(r1.name.__text, "|cff1eff00Green Iron Leggings|r", "row 1 name in its quality colour")
  ok(r1.tags.__text:find("NEW", 1, true), "row 1 NEW")
  eq(r1.meta.__text, "ilvl 31", "item level")
  eq(r1.cells[2].__text, "15000c", "price")
  eq(r1.cells[3].__text, "41000c |cff808080M|r", "market and source")
  eq(r1.cells[4].__text, "|cff1eff00+23350c|r", "profit, signed and green")
  eq(r1.cells[5].__text, "|cff1eff00155%|r", "ROI")
  ok(r2.tags.__text:find("VENDOR", 1, true), "row 2 badge")
  eq(r2.cells[4].__text, "|cff1eff00+200c|r", "vendor profit shown")
  eq(r2.cells[5].__text, "", "no ROI for a vendor flip")
  eq(QF.db.suffixSeen["of the Eagle"], QF.today(), "the itemSuffix > 0 row taught its suffix")
  eq(table.concat(QF.suffixes(), "|"), "of the Eagle", "and only that one")
  click(find(function(f) return f.__text == "New" and f.__parent.__parent == panel end))
  local editor = find(function(f) return rawget(f, "inputs") end)
  eq(editor.boxes[1].label.__text, "of the Eagle", "the editor offers it as a checkbox")
  eq(editor.boxes[1].__checked, false, "unchecked for a new search")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == editor end))
end)

T("open a deal: one item search; Data and Sniper both see the results", function()
  local list = find(function(f) return rawget(f, "rows") and f.rows[1].item == QF.snipe.deals[1] end)
  click(list.rows[1])
  eq(count("C_AuctionHouse.SendSearchQuery"), 1, "one item search")
  eq(lastCall("C_AuctionHouse.SendSearchQuery").args[1], IK, "item key")
  W.search = {
    { auctionID = 501, buyoutAmount = 14000, quantity = 1, itemLink = GIL, itemKey = IK, containsOwnerItem = true, containsAccountItem = false },
    { auctionID = 502, buyoutAmount = 14500, quantity = 1, itemLink = GIL, itemKey = IK, containsOwnerItem = false, containsAccountItem = true },
    { auctionID = 503, buyoutAmount = 15000, quantity = 1, itemLink = GIL, itemKey = IK, containsOwnerItem = false, containsAccountItem = false },
  }
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3842, itemLevel = 31, itemSuffix = 0, battlePetSpeciesID = 0 })
  ok(QF.auctionCache[501] and QF.auctionCache[503], "Data cached every row")
  eq(QF.db.keymap["3842:31:0:0"], "3842", "Data learned the link key")
  local t = QF.snipe.target
  eq(t and t.auctionID, 503, "Sniper picked the first row that is not own or account")
  eq(t.buyout, 15000); eq(t.name, "Green Iron Leggings"); eq(t.uncollected, false, "appearance known")
end)

T("Buy: OnClick makes exactly one API call, PlaceBid; the purchase is logged", function()
  buy = find(function(f) return f.__scripts.PostClick end)
  ok(buy, "buy button")
  eq(buy.__name, nil, "no global name"); eq(buy.__template, "UIPanelButtonTemplate")
  eq(buy.__clicks and buy.__clicks[1], "LeftButtonUp")
  eq(buy.__enabled, true, "enabled for a fresh target")
  eq(buy.__text, "Buy Green Iron Leggings for 15000c", "text")
  local before = #calls
  onClick(buy)
  eq(#calls - before, 1, "OnClick made exactly one call")
  eq(calls[before + 1].name, "C_AuctionHouse.PlaceBid", "and it is PlaceBid")
  eq(calls[before + 1].args[1], 503); eq(calls[before + 1].args[2], 15000)
  postClick(buy)
  eq(buy.__enabled, false, "PostClick disables"); eq(buy.__text, "Buying...")
  local n = #QF.db.log
  fire("AUCTION_CANCELED", 503) -- also fires for a bought auction; must not log anything
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 503)
  eq(#QF.db.log, n + 1, "one log entry")
  local e = QF.db.log[#QF.db.log]
  eq(e.e, "buy"); eq(e.id, 503); eq(e.amt, 15000); eq(e.name, "Green Iron Leggings"); eq(e.key, "3842")
  eq(e.link, GIL); eq(e.house, "F"); eq(e.t, W.time)
  ok(said("Bought " .. GIL .. " for 15000c"), "chat")
  eq(#QF.snipe.deals, 1, "bought deal removed")
  eq(buy.__text, "Buy", "no target")
  ok(tooltip(GIL):find("Your last buy=15000c", 1, true), "tooltip shows the buy")
end)

T("ledger: /qf ledger opens the Ledger tab; buy, post and sold mail make one flip and the tab lists it", function()
  slash("ledger")
  local page = find(function(f) return f.__text == "Export CSV" end).__parent
  eq(page.__parent, panel, "a page of the panel, not a window"); eq(page.__shown, true, "Ledger tab shown")
  eq(panel.__shown, true, "panel shown"); eq(panel.__points[1][2], G.AuctionHouseFrame, "docked at the AH")
  local list = find(function(f) return rawget(f, "rows") and f.__parent == page and f.__shown end)
  local function line(prefix) return find(function(f) return f.__parent == page and (f.__text or ""):find(prefix, 1, true) == 1 end) end
  local function card(title)
    local box = find(function(f) return f.__text == title end).__parent
    return find(function(f) return f.__parent == box and f.__type == "FontString" and f.__text ~= title end).__text
  end
  eq(line("Gold tied up:").__text, "Gold tied up: 15000c in 1 open lot", "the buy is held")
  eq(line("Mail not read yet").__text, "Mail not read yet", "no inbox pass yet")
  -- post from Blizzard's UI: the link and deposit arrive with the owned-auctions list
  fire("AUCTION_HOUSE_AUCTION_CREATED", 601)
  advance(30)
  W.owned = { { auctionID = 601, itemLink = GIL, buyoutAmount = 40000, quantity = 1, timeLeftSeconds = 28800 - 30 } }
  fire("OWNED_AUCTIONS_UPDATED")
  local post = QF.db.log[#QF.db.log]
  eq(post.e, "post"); eq(post.name, "Green Iron Leggings"); eq(post.dur, 2, "8 h")
  local dep = QF.deposit(500, 2)
  ok(dep > 0, "deposit known"); eq(post.dep, dep, "dep")
  eq(list.rows[1].item, nil, "no flip yet")
  local profit = 38000 - 15000 -- the sale refunds the deposit
  fire("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Green Iron Leggings.")
  ok(said("Sold " .. GIL .. ", about +" .. profit .. "c profit"), "toast: " .. tostring(W.printed[#W.printed]))
  advance(3600)
  W.inbox = { { subject = "Auction successful: Green Iron Leggings", money = 38000 + dep, daysLeft = 29.96 } }
  local n = #QF.db.log
  fire("MAIL_INBOX_UPDATE"); fire("MAIL_INBOX_UPDATE")
  eq(#QF.db.log, n + 1, "one sold event")
  local led = QF.ledger()
  eq(#led.flips, 1, "one flip"); eq(led.flips[1].profit, profit, "profit = money - cost - dep, the toast agrees")
  eq(#led.open, 0, "nothing held")
  eq(list.rows[1].name.__text, "|cff1eff00Green Iron Leggings|r", "refreshed on the sale, coloured by the log's link")
  eq(list.rows[1].cells[4].__text, "|cff1eff00+" .. profit .. "c|r", "flip profit")
  eq(card("Realized profit"), "|cff1eff00+" .. profit .. "c|r", "7-day card")
  eq(line("Gold tied up:").__text, "Gold tied up: 0c in 0 open lots")
  eq(QF.db.mailReadAt, W.time, "readInbox stamps the pass")
  eq(line("Last mail read").__text, "Last mail read 0 min ago", "last mail read")
  click(find(function(f) return f.__text == "Snipe" and f.__parent == panel end))
  eq(page.__shown, false, "the Snipe tab hides the Ledger tab")
end)

T("events, timers, tickers and OnUpdate never send a query (rule 2)", function()
  local queries = count("C_AuctionHouse.SendBrowseQuery") + count("C_AuctionHouse.SendSearchQuery")
  local reps = count("C_AuctionHouse.ReplicateItems")
  ok(#QF.db.searches > 0, "a saved search is present")
  W.ready = false
  pressBinding(bindingBody) -- busy: refused, and nothing may be queued for later
  eq(QF.snipe.status, "busy")
  W.ready = true
  for _, e in ipairs({ "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
    "AUCTION_HOUSE_BROWSE_FAILURE", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" }) do fire(e) end
  advance(901); runTickers(); tick()
  slash("scan") -- a whole scan with saved searches present; onScanDone must not trigger a search
  eq(count("C_AuctionHouse.ReplicateItems"), reps + 1, "the slash command started one scan")
  W.rows = scanRows()
  fire("REPLICATE_ITEM_LIST_UPDATE")
  for _ = 1, 200 do
    if not QF.scanState().running then break end
    if tick() == 0 then advance(3) end
    runTickers()
  end
  eq(QF.scanState().running, false, "scan finished")
  advance(1800); runTickers(); tick()
  eq(count("C_AuctionHouse.SendBrowseQuery") + count("C_AuctionHouse.SendSearchQuery"), queries, "no browse or item query")
  eq(count("C_AuctionHouse.ReplicateItems"), reps + 1, "no other scan")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("AH close mid-scan aborts it; nothing is sent while closed", function()
  local reps = count("C_AuctionHouse.ReplicateItems")
  advance(901)
  slash("scan")
  eq(count("C_AuctionHouse.ReplicateItems"), reps + 1, "another scan started from /qf scan")
  W.rows = scanRows()
  local before = QF.db.h.F["3842"]
  fire("REPLICATE_ITEM_LIST_UPDATE")
  tick()
  ok(QF.scanState().running, "mid-pass")
  local ticker = W.tickers[#W.tickers]
  fire("AUCTION_HOUSE_CLOSED")
  ok(said("scan aborted"), "abort message")
  eq(QF.scanState().running, false, "stopped"); eq(tick(), 0, "no OnUpdate left")
  eq(registered("REPLICATE_ITEM_LIST_UPDATE"), false, "event unregistered")
  advance(3)
  eq(tick(), 0, "nothing restarts")
  eq(QF.db.h.F["3842"], before, "nothing committed")
  eq(panel.__shown, false, "panel hidden"); eq(ticker.cancelled, true, "ticker stopped")
  eq(next(QF.auctionCache), nil, "auction cache wiped")
  pressBinding(bindingBody)
  eq(QF.snipe.status, "closed"); eq(count("C_AuctionHouse.SendBrowseQuery"), 1, "no query while closed")
  slash("scan")
  eq(count("C_AuctionHouse.ReplicateItems"), reps + 1, "no scan while closed")
end)

T("audit: restricted calls, queries, Blizzard frames, globals", function()
  eq(#violations, 0, "rule 1/2 violations: " .. table.concat(violations, "; "))
  eq(count("C_AuctionHouse.PlaceBid"), 1, "PlaceBid only from the one Buy click")
  eq(count("C_AuctionHouse.PostItem") + count("C_AuctionHouse.ConfirmPostItem") + count("C_AuctionHouse.CancelAuction"), 0)
  for _, c in ipairs(calls) do
    ok(not c.name:find("^AuctionHouseFrame:"), "called " .. c.name)
  end
  for _, f in ipairs({ "Data.lua", "Mail.lua", "Scan.lua", "Sniper.lua", "UI.lua", "LedgerUI.lua" }) do
    local src = readFile(ADDON .. f)
    for _, bad in ipairs({ "hooksecurefunc", "securecall", "xpcall", "StaticPopup", "AuctionHouseFrame:", "AuctionHouseFrame%.",
      "Auctionator", "MailFrame", "InboxFrame" }) do
      ok(not src:find(bad), f .. " contains " .. bad)
    end
  end
  local allowed = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true, QuickFlips_Next = true,
    BINDING_HEADER_QUICKFLIPS = true, BINDING_NAME_QUICKFLIPS_NEXT = true }
  for _, k in ipairs(writes) do ok(allowed[k], "wrote global " .. k) end
  eq(type(G.SlashCmdList.QUICKFLIPS), "function", "slash handler")
  for nsName in pairs(API) do -- no addon file wraps a C_ function, so nothing can run before PlaceBid
    for k, fn in pairs(G[nsName]) do eq(fn, API_FNS[nsName .. "." .. k], nsName .. "." .. k .. " is the original") end
  end
end)

print(("glue_integration_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
