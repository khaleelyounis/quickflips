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
local CLASS = { [14928] = 4, [3842] = 4, [9774] = 4, [12998] = 2, [2589] = 4, [118] = 0, [2000] = 15, [3843] = 4, [5000] = 4 }
local EQUIP = { [3842] = "INVTYPE_LEGS" } -- GetItemInfoInstant's equipLoc (4th return); "" for the rest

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
function M.SetHeight(f, h) f.__h = h end
function M.LockHighlight(f) f.__locked = true end
function M.UnlockHighlight(f) f.__locked = false end
function M.SetColorTexture(f, ...) f.__color = { ... } end
function M.SetTextColor(f, ...) f.__tc = { ... } end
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
function M.CreateAnimationGroup(f) return newObj("AnimationGroup", nil, f) end
function M.CreateAnimation(f) return newObj("Animation", nil, f) end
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
  AuctionStatus = { Active = 0, Sold = 1 }, ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 },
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
      return r.name or "x", nil, r.count, r.q, nil, 1, nil, 0, 0, r.buyout, 0, nil, nil, nil, nil, 0, r.id, true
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
    PostItem = false, ConfirmPostItem = false, CancelAuction = false, -- the Sell tab (glue_sell_test.lua drives it)
    QueryOwnedAuctions = query("QueryOwnedAuctions"),
    GetItemCommodityStatus = function() return 1 end, GetItemKeyFromItem = function() end, IsSellItemValid = function() return true end,
    CalculateItemDeposit = function() end, GetCancelCost = function() return 0 end, CanCancelAuction = function() return true end,
  },
  C_Item = {
    GetItemInfoInstant = function(id) if CLASS[id] then return id, "", "", EQUIP[id] or "", 0, CLASS[id], 0 end end,
    RequestLoadItemDataByID = function(id) W.loaded[id] = true end,
    GetItemInfo = itemInfo,
    GetItemQualityByID = function() return 2 end,
    GetItemIconByID = function(x) return 5000 end,
    GetItemSubClassInfo = function() end, -- the editor falls back to its English labels
    GetDetailedItemLevelInfo = function() return 28 end,
    GetItemGUID = function() end, DoesItemExist = function() return false end,
  },
  C_Map = { GetBestMapForUnit = function() return W.map end },
  C_Container = { GetContainerNumSlots = function() return 0 end, GetContainerItemInfo = function() end }, -- empty bags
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
  GetGameTime = function() return 13, 5 end,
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
  IsControlKeyDown = function() return W.ctrl end,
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
  local tt = { lines = {}, colors = {} }
  function tt:IsForbidden() return false end
  function tt:GetItem() return "n", lnk end
  function tt:AddLine(s, ...) self.lines[#self.lines + 1] = s; self.colors[s] = { ... } end
  function tt:AddDoubleLine(l, r) self.lines[#self.lines + 1] = l .. "=" .. r end
  for _, h in ipairs(W.tooltipHooks) do
    if h.kind == G.Enum.TooltipDataType.Item then h.fn(tt, {}) end
  end
  return table.concat(tt.lines, "\n"), tt.colors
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
  eq(table.concat(files, ","), "Core.lua,Ledger.lua,Ideas.lua,Data.lua,Mail.lua,Scan.lua,Sniper.lua,UI.lua,LedgerUI.lua,MarketUI.lua,SellUI.lua,IdeasUI.lua", "TOC load order")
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
    "itemName", "fixNames", "ledger", "toggleLedger", "ctx", "hours", "observed", "showMarket", "showSell" }) do
    eq(type(QF[k]), "function", "QF." .. k)
  end
  for _, k in ipairs({ "onReady", "onAH", "onScanDone", "onDeals", "onTarget", "onLog", "snipe", "auctionCache", "ui", "sell" }) do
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
  eq(s:find("Last buy", 1, true), nil, "no buy yet")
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
  ok(tooltip(GIL):find("Last buy / sell=15000c / -", 1, true), "tooltip shows the buy")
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
  ok(said("Sold " .. GIL .. ", about |cff1eff00+" .. profit .. "c|r profit. Gold arrives by mail in ~60 min."),
    "toast: " .. tostring(W.printed[#W.printed]))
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

-- Market tab ---------------------------------------------------------------------------------------
local mbox -- the Item box; its parent is the Market page
local function mpage() return mbox.__parent end
local function under(f, p) while f do if f == p then return true end f = f.__parent end end
local function mtext(prefix)
  local f = find(function(x) return x.__type == "FontString" and under(x, mpage()) and type(x.__text) == "string"
    and x.__text:find(prefix, 1, true) == 1 end)
  return f and f.__text
end
local function mcard(title)
  local box = find(function(f) return f.__text == title and under(f, mpage()) end).__parent
  return find(function(f) return f.__parent == box and f.__type == "FontString" and f.__text ~= title end).__text
end
local function mlist() return find(function(f) return rawget(f, "rows") and f.__parent == mpage() and f.__shown end) end
local function mtab(text) return find(function(f) return f.__text == text and f.__parent == panel end) end
local function typeName(s) mbox.__text = s; mbox.__scripts.OnEnterPressed(mbox) end
local function rightClick(f) within("click", f, f.__scripts.OnClick, f, "RightButton", false) end
local function framesOf(field) -- the bars or hour cells, in creation order
  local t = {}
  for _, f in ipairs(frames) do if rawget(f, field) then t[#t + 1] = f end end
  return t
end
local function created()
  local n = 0
  for _, c in ipairs(calls) do if c.name == "CreateFrame" or c.name:find(":Create") then n = n + 1 end end
  return n
end
local hourAdd = Core.hourAdd
local function richHistory() -- 14 days but one, lows rising 40100..41400, 2 early and 1 late a day
  local pts = {}
  for i = 1, 14 do
    if i ~= 9 then pts[#pts + 1] = { d = QF.today() - 14 + i, min = 40000 + i * 100, med = 45000, n = 4, s = 0, early = 2, late = 1, new = 2 } end
  end
  return Core.encode(pts)
end

T("market: the third tab; a right-click in Snipe or Ledger shows the item; cards, bars and hours", function()
  mbox = find(function(f) return f.__type == "EditBox" and f.__scripts.OnEnterPressed end)
  ok(mbox, "an Item box")
  eq(mtab("Market").__points[1][4], 12 + 2 * 94, "Market is the third tab")
  click(mtab("Market"))
  eq(mpage().__shown, true, "Market page shown")
  eq(mtext("Right-click"), "Right-click an item in Snipe or Ledger, or type a name", "no item yet")
  eq(mtext("Based on"), "Based on 0 observed hours over 0 days", "nothing observed yet")
  click(mtab("Snipe"))
  local deals = find(function(f) return rawget(f, "rows") and f.rows[1].item == QF.snipe.deals[1] end)
  local sent = count("C_AuctionHouse.SendSearchQuery")
  rightClick(deals.rows[1]) -- the Junk Armor vendor flip
  eq(mpage().__shown, true, "a right-click on a deal opens the Market tab")
  eq(mbox.__text, "Junk Armor", "with its name")
  eq(mtext("No scan data"), "No scan data for this item yet", "and no history")
  eq(count("C_AuctionHouse.SendSearchQuery"), sent, "a right-click sends nothing")

  local saved = QF.db.h.F["3842"]
  QF.db.h.F["3842"] = richHistory()
  local day = {} -- a scan pair at 12-14 h: armor busy at three hours, weapons far busier
  day.m = hourAdd(hourAdd(hourAdd(nil, 12, 30, 1), 13, 30, 1), 14, 30, 1)
  day[4] = hourAdd(hourAdd(hourAdd(nil, 12, 1, 3), 13, 6, 0), 14, 2, 1)
  day[2] = hourAdd(nil, 13, 100, 100)
  QF.db.hours.F = { [QF.today()] = day }
  click(mtab("Ledger"))
  local ledgerRows = find(function(f) return rawget(f, "rows") and f.__parent ~= mpage() and f.__shown and f.rows[1].item
    and f.rows[1].item.name == "Green Iron Leggings" end)
  rightClick(ledgerRows.rows[1])
  eq(mpage().__shown, true, "a right-click on a ledger row opens the Market tab")
  eq(mbox.__text, "Green Iron Leggings", "name")
  eq(mbox.__tc[1], 0.1, "in its quality colour (from the log's link)")
  eq(mtext("Market value"), "Market value |cff808080(M)|r", "source")
  eq(find(function(f) return f.__text == "41150c" and under(f, mpage()) end) ~= nil, true, "market value")
  eq(mtext("Based on"), "Based on 2 observed hours over 1 day", "observed")
  eq(mcard("Sell-through"), "66%", "27/41")
  eq(mcard("Sales / day"), "2.0", "26 early over 13 days")
  eq(mcard("Days to sell"), "0.5", "as the cheapest")
  eq(mcard("Trend 7d / 14d"), "|cff1eff00+1%|r", "up is green")
  eq(mcard("Listed now"), 4, "listings")
  eq(mcard("Samples"), "6 (M)", "samples and source")
  eq(mcard("Volatility"), "Low", "volatility")
  eq(mcard("Your flips"), "1 · |cff1eff00+23000c|r", "the ledger's flip")
  local bars = framesOf("bar")
  eq(#bars, 14, "14 bars")
  eq(bars[9].bar.__shown, false, "no data that day: a gap")
  eq(bars[1].bar.__h, 12, "the window's lowest is the shortest, still visible")
  eq(bars[8].bar.__h, 12 + 7 / 13 * 26, "linear between the window's lowest and highest")
  eq(bars[14].bar.__h, 38, "today's is the highest here")
  eq(bars[14].bar.__color[1], 1, "today gold"); eq(bars[13].bar.__color[1], 0.42, "the rest grey")
  ok(bars[14].tip:find(" · 41400c$"), "hover: date and price: " .. bars[14].tip)
  ok(bars[9].tip:find(" · no data$"), "a gap says so")
  local cells = framesOf("fill")
  eq(#cells, 48, "2 x 24 hour cells")
  local post, snipe = cells[13], cells[24 + 14] -- 12 h Post, 13 h Snipe
  eq(post.tip, "12:00 · 6.0 per hour · 30 min observed", "Post = early per observed hour, armor only")
  eq(post.fill.__color[1], 1, "the busiest hour is the brightest")
  eq(cells[14].fill.__color[1], 0.118, "13 h: none early, the darkest observed shade")
  eq(cells[15].fill.__color[1], 0.42, "14 h: a third of the top, the third shade")
  eq(snipe.tip, "13:00 · 12.0 per hour · 30 min observed", "Snipe = new listings per observed hour")
  eq(cells[1].tip, "00:00 · not observed yet", "an hour no scan pair saw")
  eq(cells[1].edge.__color[1], 0.35, "grey border"); eq(cells[1].fill.__color[1], 0.06, "dark")
  ok(not mtext("Best hours"):find("all items", 1, true), "the item's own class")
  local rich = QF.db.h.F["3842"]
  QF.db.h.F["3842"] = Core.encode({ { d = QF.today(), min = 40000, med = 40000, n = 1, s = 0, early = 1, late = 1, new = 0 } })
  QF.showMarket(QF.ui.ledgerItem("Green Iron Leggings"))
  eq(mcard("Sell-through"), "-", "fewer than 3 observations")
  QF.db.h.F["3842"] = rich
  day[4] = hourAdd(hourAdd(nil, 12, 1, 3), 13, 6, 0) -- armor active in 2 hours only: every class
  QF.showMarket(QF.ui.ledgerItem("Green Iron Leggings"))
  ok(mtext("Best hours"):find("all items", 1, true), "falls back to all classes")
  eq(cells[14].tip, "13:00 · 200.0 per hour · 30 min observed", "weapons included")
  day[4] = hourAdd(hourAdd(hourAdd(nil, 12, 1, 3), 13, 6, 0), 14, 2, 1) -- armor at three hours again
  day[2] = hourAdd(hourAdd(day[2], 12, 0, 4), 14, 1, 0) -- weapons at three hours too
  day[17] = hourAdd(hourAdd(hourAdd(nil, 12, 0, 7), 13, 2, 0), 14, 1, 0)
  QF.db.h.F["12998"], QF.db.h.F["p:1234"] = rich, rich
  QF.showMarket({ key = "12998", name = "Some Weapon" }) -- class 2 in the mock
  ok(not mtext("Best hours"):find("all items", 1, true), "a weapon reads its own class")
  eq(post.tip, "12:00 · 8.0 per hour · 30 min observed", "weapon Post, not armor's 6.0")
  eq(snipe.tip, "13:00 · 200.0 per hour · 30 min observed", "weapon Snipe, not armor's 12.0")
  QF.showMarket({ key = "p:1234", name = "Some Pet" })
  eq(post.tip, "12:00 · 14.0 per hour · 30 min observed", "a pet key reads the battle pet rows")
  eq(snipe.tip, "13:00 · 4.0 per hour · 30 min observed")
  day[2] = hourAdd(nil, 13, 100, 100) -- weapons back to one hour: every class, while armor has three
  QF.showMarket({ key = "12998", name = "Some Weapon" })
  ok(mtext("Best hours"):find("all items", 1, true), "the weapon falls back to all classes")
  QF.db.h.F["3842"], QF.db.h.F["12998"], QF.db.h.F["p:1234"], day[17] = saved, nil, nil, nil
end)

T("market: typed names, the scan lists and their rows; Ctrl-click is one item search with the AH open", function()
  typeName("leggings") -- before the scan lists: the ledger's names and the Snipe deals only
  eq(mbox.__text, "Green Iron Leggings", "a ledger name")
  eq(mtext("Market value"), "Market value |cff808080(M)|r", "with its link key")
  typeName("junk")
  eq(mbox.__text, "Junk Armor", "a Snipe deal name")
  QF.db.scanDeals = { t = W.time, house = "F", list = {
    { key = "3842", link = GIL, name = "Green Iron Leggings", quality = 2, price = 30000, profit = 5000, market = 41150, source = "M" },
    { key = "9774", link = link(9774, "Late Loader"), name = "Late Loader", quality = 2, price = 7000, profit = -200 } } }
  QF.db.flooded = { t = W.time, house = "F", list = { { key = "2000", name = "Filler", quality = 2, n = 20, ratio = 2.5 } } }
  typeName("late")
  eq(mbox.__text, "Late Loader", "a part of a known name")
  eq(mtext("No scan data"), "No scan data for this item yet", "chosen, no history")
  typeName("e")
  eq(mbox.__text, "Filler", "several: the first A-Z")
  ok(find(function(f) return f.__text == "|cff8080801 of 3 matches|r" end), "with the count")
  typeName("er")
  ok(find(function(f) return f.__text == "|cff8080801 of 2 matches|r" end), "two matches: Filler, Late Loader")
  table.insert(QF.db.flooded.list, { key = "2001", name = "Loader", quality = 2, n = 9, ratio = 3 })
  typeName("loader")
  eq(mbox.__text, "Loader", "an exact name wins over an earlier A-Z match (Late Loader)")
  table.remove(QF.db.flooded.list)
  typeName("GREEN IRON LEGGINGS")
  eq(mbox.__text, "Green Iron Leggings", "an exact name, any case")
  ok(not find(function(f) return type(f.__text) == "string" and f.__text:find("matches") and under(f, mpage()) end), "one match: no count")
  typeName("zzz")
  ok(find(function(f) return f.__text == "|cff808080No item matches that name|r" end), "no match")
  eq(mtext("Right-click"), "Right-click an item in Snipe or Ledger, or type a name", "and no item")
  typeName("leggings")
  typeName("   ")
  ok(find(function(f) return f.__text == "|cff808080No item matches that name|r" end), "blank text matches nothing")
  eq(mtext("Right-click"), "Right-click an item in Snipe or Ledger, or type a name", "and clears the item")
  QF.fire(QF.onScanDone) -- the scan's lists arrive while the tab is shown
  eq(find(function(f) return f.__text == "Scan deals (2)" end).__locked, true, "Scan deals (2), selected")
  ok(find(function(f) return f.__text == "Flooded markets (1)" end), "Flooded markets (1)")
  eq(mtext("From the scan at"), "From the scan at " .. os.date("%H:%M", W.time), "the list's age")
  local list = mlist()
  local r1, r2 = list.rows[1], list.rows[2]
  eq(r1.name.__text, "|cff1eff00Green Iron Leggings|r", "item")
  eq(r1.cells[2].__text, "30000c", "price"); eq(r1.cells[3].__text, "|cff1eff00+5000c|r", "profit signed")
  eq(r2.cells[3].__text, "|cffff4a3a-200c|r", "a loss red")
  r1.__scripts.OnEnter(r1)
  eq(lastCall("GameTooltip:SetHyperlink").args[1], GIL, "row tooltip: the item")
  eq(lastCall("GameTooltip:AddLine").args[1], "Ctrl-click: search it, ready to Buy", "and the Ctrl-click hint")
  local sent = count("C_AuctionHouse.SendSearchQuery")
  click(r2)
  eq(mbox.__text, "Late Loader", "a row click shows it")
  eq(r2.__locked, true, "its row stays highlighted")
  eq(count("C_AuctionHouse.SendSearchQuery"), sent, "a plain click sends nothing")
  W.ready = false
  W.ctrl = true
  click(r1)
  eq(count("C_AuctionHouse.SendSearchQuery"), sent, "busy: nothing sent")
  eq(QF.snipe.status, "busy", "busy")
  W.ready = true
  click(r1)
  eq(count("C_AuctionHouse.SendSearchQuery"), sent + 1, "Ctrl-click: one item search")
  local k = lastCall("C_AuctionHouse.SendSearchQuery").args[1]
  eq(Core.itemKeyString(k), "3842:31:0:0", "the item key an earlier search taught (keymap)")
  eq(mpage().__shown, false, "the Snipe tab")
  eq(find(function(f) return f.__text == "New" and f.__parent.__parent == panel end).__parent.__shown, true, "is shown")
  W.search = { { auctionID = 701, buyoutAmount = 30000, quantity = 1, itemLink = GIL, itemKey = k, containsOwnerItem = false, containsAccountItem = false } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", k)
  runTickers()
  eq(QF.snipe.target and QF.snipe.target.auctionID, 701, "the listing is ready")
  eq(buy.__enabled, true, "Buy enabled"); eq(buy.__text, "Buy Green Iron Leggings for 30000c", "Buy text")
  click(mtab("Market"))
  click(mlist().rows[2])
  eq(count("C_AuctionHouse.SendSearchQuery"), sent + 2, "a never-searched deal: one search too")
  k = lastCall("C_AuctionHouse.SendSearchQuery").args[1]
  eq(Core.itemKeyString(k), "9774:28:0:0", "its itemID, item level from the link, no suffix")
  click(mtab("Market"))
  click(find(function(f) return f.__text == "Flooded markets (1)" end))
  local fl = mlist()
  eq(fl.rows[1].cells[2].__text, 20, "listed"); eq(fl.rows[1].cells[3].__text, "2.5×", "x usual")
  click(fl.rows[1])
  eq(count("C_AuctionHouse.SendSearchQuery"), sent + 2, "Ctrl-click on a flooded row sends nothing")
  eq(mbox.__text, "Filler", "it shows the item")
  W.ctrl = false
  QF.db.flooded = nil
  QF.fire(QF.onScanDone)
  eq(fl.empty.__shown, true, "Run a Scan here to fill this")
  eq(fl.empty.__text, "Run a Scan here to fill this")
  click(find(function(f) return f.__text == "Scan deals (2)" end))
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("market: refreshes create no frames, font strings or textures", function()
  local n = created()
  QF.showMarket(QF.ui.ledgerItem("Green Iron Leggings"))
  typeName("late")
  click(find(function(f) return f.__text == "Flooded markets (0)" end))
  click(find(function(f) return f.__text == "Scan deals (2)" end))
  QF.fire(QF.onScanDone)
  QF.fire(QF.onLog, {})
  mlist().__scripts.OnMouseWheel(mlist(), -1)
  eq(created(), n, "nothing created")
end)

T("market lists: only the scan of the current house; a pet row promises a Ctrl-click search only when one is sent", function()
  click(mtab("Market"))
  local deals, flooded = QF.db.scanDeals, QF.db.flooded
  QF.db.scanDeals = { t = W.time, house = "G", list = {
    { key = "3842", link = GIL, name = "Green Iron Leggings", quality = 2, price = 30000, profit = 5000 } } }
  QF.db.flooded = { t = W.time, house = "G", list = { { key = "2000", name = "Filler", quality = 2, n = 20, ratio = 2.5 } } }
  QF.fire(QF.onScanDone)
  ok(find(function(f) return f.__text == "Scan deals (0)" end), "a goblin scan at the faction AH: no deals")
  ok(find(function(f) return f.__text == "Flooded markets (0)" end), "and no floods")
  local list = mlist()
  eq(list.empty.__shown, true, "the empty state"); eq(list.empty.__text, "Run a Scan here to fill this")
  eq(list.rows[1].__shown, false, "no row")
  eq(mtext("From the scan at"), nil, "no age line")
  typeName("filler")
  eq(mbox.__text, "filler", "its names are not offered")
  ok(find(function(f) return f.__text == "|cff808080No item matches that name|r" end), "no match")
  local map = W.map
  W.map = 1446 -- Tanaris: the goblin AH opens while the tab shows
  fire("AUCTION_HOUSE_SHOW")
  ok(find(function(f) return f.__text == "Scan deals (1)" end), "at the goblin AH they show")
  eq(mtext("From the scan at"), "From the scan at " .. os.date("%H:%M", W.time), "with their age")
  W.map = map
  QF.db.scanDeals = { t = W.time, house = "F", list = { { key = "p:1234", name = "Pet", quality = 3, price = 10000, profit = 20000 } } }
  QF.fire(QF.onScanDone)
  local r1, lines, sent = mlist().rows[1], count("GameTooltip:AddLine"), count("C_AuctionHouse.SendSearchQuery")
  r1.__scripts.OnEnter(r1)
  eq(lastCall("GameTooltip:SetText").args[1], "Pet", "the pet's name")
  eq(count("GameTooltip:AddLine"), lines, "a pet never searched: no Ctrl-click promise")
  W.ctrl = true; click(r1); W.ctrl = false
  eq(count("C_AuctionHouse.SendSearchQuery"), sent, "and Ctrl-click sends nothing")
  QF.db.keymap["82800:25:0:1234"] = "p:1234"
  r1.__scripts.OnEnter(r1)
  eq(count("GameTooltip:AddLine"), lines + 1, "a pet an item search taught: one line")
  eq(lastCall("GameTooltip:AddLine").args[1], "Ctrl-click: search it, ready to Buy", "the promise")
  W.ctrl = true; click(r1); W.ctrl = false
  eq(count("C_AuctionHouse.SendSearchQuery"), sent + 1, "and sent")
  eq(Core.itemKeyString(lastCall("C_AuctionHouse.SendSearchQuery").args[1]), "82800:25:0:1234", "its ItemKey")
  W.search = {}
  fire("ITEM_SEARCH_RESULTS_UPDATED", lastCall("C_AuctionHouse.SendSearchQuery").args[1])
  QF.db.keymap["82800:25:0:1234"] = nil
  QF.db.scanDeals, QF.db.flooded = deals, flooded
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("tooltip lines: trend, Your flips, Last buy / sell, Open lots, TRAP; the ledger is built once, not per tooltip", function()
  local L, replays = ns.Ledger, 0
  local replay = L.replay
  L.replay = function(...) replays = replays + 1; return replay(...) end
  local saved = QF.db.h.F["3842"]
  QF.db.h.F["3842"] = richHistory()
  local net = QF.ledger().flips[1].net
  replays = 0
  local s = tooltip(GIL)
  ok(s:find("Market value (M)=41150c |cff1eff00+1%|r", 1, true), "trend after the market value: " .. s)
  ok(s:find("Your flips=|cff1eff001 · +23000c|r", 1, true), "your flips: " .. s)
  ok(s:find("Last buy / sell=15000c / " .. net .. "c", 1, true), "last buy / sell: " .. s)
  eq(s:find("Open lots", 1, true), nil, "nothing held")
  eq(s:find("TRAP", 1, true), nil, "no trap")
  local order = {}
  for _, l in ipairs({ "Market value", "Listed", "Max buy", "Your flips", "Last buy" }) do order[#order + 1] = s:find(l, 1, true) end
  for i = 2, #order do ok(order[i] > order[i - 1], "lines in the mockup's order") end
  tooltip(GIL); tooltip(GIL)
  eq(replays, 0, "three tooltips, no replay (the ledger is cached)")
  QF.logEvent({ e = "buy", name = "Green Iron Leggings", link = GIL, key = "3842", amt = 12000 })
  ok(tooltip(GIL):find("Open lots=1, bought 0 min ago", 1, true), "the new log entry shows at once")
  advance(3 * 86400)
  s = tooltip(GIL)
  ok(s:find("Open lots=1, bought 3 days ago", 1, true), "open lots: " .. s)
  ok(s:find("Last buy / sell=12000c / " .. net .. "c", 1, true), "the newest buy")
  QF.logEvent({ e = "post", name = "Green Iron Leggings", dep = 0 })
  local built = replays
  QF.logEvent({ e = "sold", name = "Green Iron Leggings", amt = 50000 })
  s = tooltip(GIL)
  ok(s:find("Last buy / sell=12000c / 50000c", 1, true), "the newest sale: " .. s)
  ok(s:find("Your flips=|cff1eff002 · +" .. (23000 + 38000) .. "c|r", 1, true), "two flips: " .. s)
  tooltip(GIL); tooltip(GIL)
  eq(replays, built + 1, "one rebuild for the new log entry (Market refresh or tooltip), none per tooltip")
  local pts = Core.decode(QF.db.h.F["3842"]) -- 6 vanished near expiry, none early: sell-through 13%
  for _, p in ipairs(pts) do p.early, p.late = 0, 0 end
  pts[#pts].late = 6
  QF.db.h.F["3842"] = Core.encode(pts)
  s = tooltip(GIL)
  ok(s:find("TRAP: sell-through 13% over 6 observations", 1, true), "TRAP line: " .. s)
  QF.showMarket(QF.ui.ledgerItem("Green Iron Leggings"))
  ok(find(function(f) return f.__text == "|cffff4a3aTRAP|r  " end), "TRAP in the Market header")
  QF.db.h.F["3842"], L.replay = saved, replay
end)

T("tooltip and Market: a losing item is a TRAP by median ROI; Your flips red; Open lots counts and ages the oldest", function()
  local LB = link(6100, "Losing Blade")
  W.items[6100] = { name = "Losing Blade", vendor = 100 }
  for _ = 1, 2 do
    QF.logEvent({ e = "buy", name = "Losing Blade", link = LB, key = "6100", amt = 20000 })
    QF.logEvent({ e = "post", name = "Losing Blade", dep = 0 })
    QF.logEvent({ e = "sold", name = "Losing Blade", amt = 10000 })
  end
  local s, colors = tooltip(LB)
  ok(s:find("Your flips=|cffff4a3a2 · -20000c|r", 1, true), "a loss: red and signed: " .. s)
  ok(s:find("TRAP: median ROI -50% over 2 flips", 1, true), "TRAP by the ledger, with no history: " .. s)
  local c = colors["TRAP: median ROI -50% over 2 flips"]
  eq(c[1] .. "," .. c[2] .. "," .. c[3], "1,0.29,0.23", "the TRAP line is red")
  eq(s:find("Open lots", 1, true), nil, "nothing held")
  QF.showMarket(QF.ui.ledgerItem("Losing Blade"))
  ok(find(function(f) return f.__text == "|cffff4a3aTRAP|r  " end), "TRAP in the Market header")
  local tipF = find(function(f) return f.__scripts and f.__scripts.OnEnter and rawget(f, "tip") and under(f, mpage())
    and f.tip:find("^TRAP") end)
  eq(tipF.tip, "TRAP: median ROI -50% over 2 flips", "its reason on hover")
  tipF.__scripts.OnEnter(tipF)
  eq(lastCall("GameTooltip:SetText").args[1], tipF.tip, "hover shows it")
  local src = find(function(f) return rawget(f, "tip") and f.tip:find("^E: ") end)
  ok(src and src.tip:find("\nM: ", 1, true) and src.tip:find("\nS: ", 1, true), "the source letters explained on hover")
  QF.showMarket(QF.ui.ledgerItem("Green Iron Leggings"))
  eq(tipF.tip, nil, "no TRAP, no hover text")
  local shown = count("GameTooltip:Show")
  tipF.__scripts.OnEnter(tipF)
  eq(count("GameTooltip:Show"), shown, "and hovering shows nothing")
  QF.logEvent({ e = "buy", name = "Losing Blade", link = LB, key = "6100", amt = 20000 })
  advance(1800)
  ok(tooltip(LB):find("Open lots=1, bought 30 min ago", 1, true), "under an hour in minutes")
  QF.logEvent({ e = "buy", name = "Losing Blade", link = LB, key = "6100", amt = 21000 })
  advance(4.5 * 3600)
  s = tooltip(LB)
  ok(s:find("Open lots=2, bought 5 h ago", 1, true), "two lots, the oldest one's age in hours: " .. s)
  ok(s:find("Last buy / sell=21000c / 10000c", 1, true), "the newest buy and sale: " .. s)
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

T("market floating (AH closed): it renders; Ctrl-click searches nothing; the hint says to open the AH", function()
  QF.db.scanDeals.list ={ { key = "3842", link = GIL, name = "Green Iron Leggings", quality = 2, price = 30000, profit = 5000 } }
  slash("ledger")
  eq(panel.__shown, true, "the panel floats")
  click(mtab("Market"))
  eq(mpage().__shown, true, "Market works floating")
  eq(mtab("Snipe").__enabled, false, "Snipe greyed")
  local sent = count("C_AuctionHouse.SendSearchQuery")
  local r1 = mlist().rows[1]
  W.ctrl = true
  click(r1)
  W.ctrl = false
  eq(count("C_AuctionHouse.SendSearchQuery"), sent, "nothing sent")
  eq(mpage().__shown, true, "stays on Market")
  eq(mbox.__text, "Green Iron Leggings", "the row's item")
  r1.__scripts.OnEnter(r1)
  eq(lastCall("GameTooltip:AddLine").args[1], "Ctrl-click search: Open the auction house", "hint")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("fix 1: Lofty Legguards of the Defender at 26969c is a deal on the user's Plate search once a scan row taught its bonus", function()
  fire("AUCTION_HOUSE_SHOW")
  local LOFTY = "|cnIQ2:|Hitem:14928::::::::1:1491::1:1:12754:1:28:4550:::::|h[Lofty Legguards of the Defender]|h|r"
  local function days(...) -- the three days before today
    local p = {}
    for i, m in ipairs({ ... }) do p[i] = pt(QF.today() - 4 + i, m) end
    return Core.encode(p)
  end
  QF.db.h.F["14928:b12754"] = days(89000, 91000, 90000) -- the variant's lows: about 9g
  QF.db.h.F["14928"] = days(30000, 30000, 30000) -- the plain itemID's
  W.items[14928] = { name = "Lofty Legguards", vendor = 12670 }
  W.keyInfo[14928] = { itemName = "Lofty Legguards of the Defender", quality = 2, isEquipment = true }
  local plate = { name = "Plate", text = "", classes = { 4, { class = 4, sub = 4 } }, qualities = { 2, 3, 4 }, minLevel = 45,
    maxLevel = 60, ilvlMin = 0, ilvlMax = 400, maxPct = 0.7, minProfit = 10000, uncollected = false, vendor = true, sound = true,
    rotate = true, suffixes = { "of the Champion", "of the Defender", "of the Knight", "of the Physician" } }
  for _, inv in ipairs({ 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12 }) do plate.classes[#plate.classes + 1] = { class = 4, inv = inv } end
  local searches = QF.db.searches
  QF.db.searches, QF.snipe.i = { plate }, 0
  W.browse = { { itemKey = { itemID = 14928, itemLevel = 50, itemSuffix = 14333, battlePetSpeciesID = 0 }, minPrice = 26969,
    totalQuantity = 1, containsOwnerItem = false } }
  local function snipe()
    pressBinding(bindingBody)
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    local from = #calls
    tick()
    local api, clocks = {}, 0 -- the calls between the slice's first two clock reads: judging the one row
    for i = from + 1, #calls do
      if calls[i].name == "debugprofilestop" then clocks = clocks + 1 elseif clocks == 1 then api[#api + 1] = calls[i].name end
    end
    table.sort(api)
    return table.concat(api, ",")
  end
  eq(QF.db.sfxBonus["of the Defender"], nil, "nothing learned yet")
  local before = snipe()
  eq(#QF.snipe.deals, 0, "without the suffix's bonus: judged on the itemID's 3g, no deal (the old behaviour)")
  advance(901)
  slash("scan")
  W.rows = { { id = 14928, q = 2, count = 1, buyout = 90000, left = 3, link = LOFTY, name = "Lofty Legguards of the Defender" } }
  fire("REPLICATE_ITEM_LIST_UPDATE")
  for _ = 1, 50 do
    if not QF.scanState().running then break end
    if tick() == 0 then advance(3) end
  end
  eq(QF.scanState().running, false, "scan finished")
  eq(QF.db.sfxBonus["of the Defender"].b12754, QF.today(), "the scan row taught of the Defender -> b12754")
  local api = snipe()
  local d = QF.snipe.deals[1]
  eq(#QF.snipe.deals, 1, "now a deal")
  eq(d.key, "14928:b12754", "under the suffix's link key"); eq(d.market, 90000, "9g"); eq(d.source, "M")
  eq(d.row.min, 26969, "at 2g 69s 69c"); ok(d.deal.profit >= 10000, "past minProfit: " .. d.deal.profit)
  eq(QF.db.keymap["14928:50:14333:0"], nil, "inferred, not written to db.keymap")
  QF.db.scanDeals = { t = W.time, house = "F", list = { { key = "14928:b12754", link = LOFTY, name = "Lofty Legguards of the Defender",
    quality = 2, price = 26969, profit = 40000 } } }
  click(mtab("Market"))
  click(find(function(f) return type(f.__text) == "string" and f.__text:find("^Scan deals") and f.__parent == mpage() end))
  W.ctrl = true; click(mlist().rows[1]); W.ctrl = false
  eq(Core.itemKeyString(lastCall("C_AuctionHouse.SendSearchQuery").args[1]), "14928:50:14333:0",
    "Ctrl-click on the scan deal searches the ItemKey the browse row inferred, not itemSuffix 0")
  eq(api, "C_AuctionHouse.GetItemKeyInfo,C_AuctionHouse.SupportsCopperValues,C_Item.GetItemInfo,C_Map.GetBestMapForUnit,"
    .. "GetServerTime,GetServerTime", "judging reads what it read before the fix: key info, item info, one ctx, the day")
  eq(before, api, "with or without a learned bonus")
  QF.db.searches = searches
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("ideas: QF.ideas builds Ideas.build's input from data already kept; reads only; the slot read once per name", function()
  local I, S = ns.Ideas, QF.sell
  local build, got = I.build, nil
  I.build = function(x) got = x; return build(x) end
  G._G, G.INVTYPE_LEGS = G, "Legs"
  local LB, d = link(6100, "Losing Blade"), QF.today()
  local function pts(min) return Core.encode({ pt(d - 2, min), pt(d - 1, min), pt(d, min) }) end
  local hG, flooded, owned = QF.db.h.G["3842"], QF.db.flooded, S.owned
  QF.db.h.G["3842"] = pts(60000)
  QF.db.flooded = { t = W.time, house = "F", list = { { key = "6100", name = "Losing Blade", quality = 2, n = 20, ratio = 2.5 } } }
  local ik = { itemID = 6100, itemLevel = 20, itemSuffix = 0, battlePetSpeciesID = 0 }
  S.owned = { { auctionID = 9, itemLink = LB, itemKey = ik, buyoutAmount = 30000, quantity = 1, status = 0 } }
  S.lows[Core.itemKeyString(ik)] = { low = 25000, n = 3, t = W.time }
  local from = #calls
  local cards = QF.ideas()
  for i = from + 1, #calls do
    local n = calls[i].name
    ok(n == "C_AuctionHouse.SupportsCopperValues" or not (n:find("^C_AuctionHouse") or n:find("Create")), "QF.ideas called " .. n)
  end
  eq(got.house, "F"); eq(got.cut, QF.db.opt.cut); eq(got.k, QF.db.opt.k); eq(got.copperOK, true)
  eq(got.searches, QF.db.searches); eq(got.dismissed, QF.db.dismissed); eq(got.today, d); eq(got.now, W.time)
  local led = QF.ledger()
  eq(got.flips, led.flips); eq(got.open, led.open); eq(got.items, led.items)
  local gil = got.info["Green Iron Leggings"]
  eq(gil.market.F, (QF.market("3842", 3842)), "this house's value"); eq(gil.market.G, 60000, "the goblin AH's from its history")
  eq(gil.src.G, "M"); eq(gil.vendor, 500); eq(gil.base, "Green Iron Leggings"); eq(gil.slot, "Legs", "INVTYPE_LEGS's text")
  local st = Core.stats(select(4, QF.market("3842", 3842)), d)
  eq(gil.st.listings, st.listings, "Core.stats of this house"); eq(gil.st.str, st.str); ok(gil.st.listings ~= 3, "not the goblin AH's")
  local lb = got.info["Losing Blade"]
  eq(lb.slot, nil, "no equip slot"); eq(lb.market.F, nil, "no market value"); eq(lb.vendor, 100)
  eq(#got.owned, 1); eq(got.owned[1].name, "Losing Blade"); eq(got.owned[1].status, "undercut")
  eq(got.owned[1].yours, 30000); eq(got.owned[1].low, 25000)
  eq(got.flooded, QF.db.flooded.list); eq(got.hours.mins[0] ~= nil, true, "QF.hours()")
  local ids = {}
  for _, c in ipairs(cards) do ids[c.id] = c end
  ok(ids["UNDERCUT:Losing Blade"] and ids["FLOODED:Losing Blade"] and ids["TRAP:Losing Blade"], "the held loser's cards")
  eq(ids["UNDERCUT:Losing Blade"].title, "Losing Blade: lowest is now 2g 50s")
  local instant = count("C_Item.GetItemInfoInstant")
  I.dismiss(QF.db.dismissed, ids["UNDERCUT:Losing Blade"], QF.today())
  QF.db.flooded.house = "G"
  for _, c in ipairs(QF.ideas()) do ok(c.id ~= "UNDERCUT:Losing Blade" and c.kind ~= "FLOODED", c.id .. " still shows") end
  eq(#got.flooded, 0, "the other house's flood list is left out")
  eq(count("C_Item.GetItemInfoInstant"), instant, "slots are cached per name")
  I.build, QF.db.h.G["3842"], QF.db.flooded, S.owned, QF.db.dismissed = build, hG, flooded, owned, {}
  S.lows[Core.itemKeyString(ik)] = nil
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("audit: restricted calls, queries, Blizzard frames, globals", function()
  eq(#violations, 0, "rule 1/2 violations: " .. table.concat(violations, "; "))
  eq(count("C_AuctionHouse.PlaceBid"), 1, "PlaceBid only from the one Buy click")
  eq(count("C_AuctionHouse.PostItem") + count("C_AuctionHouse.ConfirmPostItem") + count("C_AuctionHouse.CancelAuction"), 0)
  for _, c in ipairs(calls) do
    ok(not c.name:find("^AuctionHouseFrame:"), "called " .. c.name)
  end
  for _, f in ipairs({ "Data.lua", "Mail.lua", "Scan.lua", "Sniper.lua", "UI.lua", "LedgerUI.lua", "MarketUI.lua", "SellUI.lua", "IdeasUI.lua" }) do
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
