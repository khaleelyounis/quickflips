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
local SUB, INV = {}, {} -- subclass (7th return; 0 for the rest), inventory type (none: no similar items)
local SLOTNAME = { [1] = "Head", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist",
  [10] = "Hands", [16] = "Back" }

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
function M.SetWidth(f, w) f.__w = w end
function M.SetSize(f, w, h) f.__w, f.__h = w, h or w end
function M.GetStringHeight(f) return f.__text and f.__text ~= "" and 24 or 0 end
function M.IsOwned(f, owner) return W.tipOwner == owner end
function M.SetOwner(f, owner) W.tipOwner = owner end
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
-- frames until no OnUpdate is left: Data.lua's login job after ADDON_LOADED, its keys phase after a scan
local function settle() for _ = 1, 100000 do if tick() == 0 then return end end error("an OnUpdate never ended") end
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

-- the v2 shell's reads (phase 2b): the screen, the panel's scale and its edges (none: it docks), text widths, focus
function M.SetScale(f, s) f.__scale = s end
function M.GetScale(f) return f.__scale or 1 end
function M.GetWidth(f) if f == G.UIParent then return 2133 end return f.__w end
function M.GetHeight(f) if f == G.UIParent then return 1200 end return f.__h end
function M.GetStringWidth(f) return #(tostring(rawget(f, "__text") or "")) * 6 end
function M.HasFocus() return false end
G.C_CVar = { GetCVarBool = function() return true end } -- colour-blind mode: money in letters
G.CreateAtlasMarkup = function(a, w, h) return "|A:" .. a .. ":" .. h .. ":" .. w .. "|a" end
G.GameTooltip = newObj("Frame", "GameTooltip", nil, nil, "GameTooltip")
-- G.AuctionHouseFrame stays nil until the first AH open: Blizzard_AuctionHouseUI loads on demand

local function itemInfo(x)
  local id = type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
  local it = W.items[id]
  if it then return it.name, nil, 2, it.ilvl or 30, it.req or 25, "", "", 1, "", 0, it.vendor end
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
      return r.name or "x", nil, r.count, r.q, nil, r.level or 1, nil, 0, 0, r.buyout, 0, nil, nil, nil, nil, 0, r.id, true
    end,
    GetReplicateItemLink = function(i) return W.rows[i + 1].link end,
    GetReplicateItemTimeLeft = function(i) return W.rows[i + 1].left end,
    IsThrottledMessageSystemReady = function() return W.ready end,
    SendBrowseQuery = query("SendBrowseQuery"),
    RequestMoreBrowseResults = query("RequestMoreBrowseResults"),
    HasFullBrowseResults = function() return W.full ~= false end,
    GetBrowseResults = function() return W.browse end,
    SendSearchQuery = query("SendSearchQuery"),
    GetNumItemSearchResults = function() return #W.search end,
    GetItemSearchResultInfo = function(_, i) return W.search[i] end,
    GetItemKeyInfo = function(k)
      W.ms = W.ms + (W.rowCost or 0) -- judging a row costs frame time when a test says so
      if W.keyInfoFn then return W.keyInfoFn(k) end
      return W.keyInfo[k.itemID]
    end,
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
    GetItemInfoInstant = function(id) if CLASS[id] then return id, "", "", EQUIP[id] or "", 0, CLASS[id], SUB[id] or 0 end end,
    GetItemInventoryTypeByID = function(id) return INV[id] end,
    GetItemInventorySlotInfo = function(inv) return SLOTNAME[inv] end,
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
  CreateFrame = function(otype, name, parent, tpl)
    local o = newObj(otype, name, parent, tpl)
    if tpl == "BasicFrameTemplateWithInset" then -- the template's parts the addon uses
      o.TitleText, o.CloseButton = newObj("FontString", nil, o, nil, "TitleText"), newObj("Button", nil, o, nil, "CloseButton")
    end
    return o
  end,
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
    "fair", "verdict", "factsFor", "setItem", "ruleOf", "defaultRule", "fairSources", "fairWhy", "fairChanged", "lvlMode",
    "loadMore", "snipeDrop", "rotating", "deposit", "logEvent", "startScan", "scanState", "searchQuery", "openDeal", "togglePanel",
    "itemName", "fixNames", "ledger", "toggleLedger", "ctx", "hours", "observed", "showMarket", "showSell" }) do
    eq(type(QF[k]), "function", "QF." .. k)
  end
  for _, k in ipairs({ "onReady", "onAH", "onScanDone", "onDeals", "onTarget", "onLog", "snipe", "auctionCache", "ui", "sell" }) do
    eq(type(QF[k]), "table", "QF." .. k)
  end
end)

T("ADDON_LOADED applies defaults over the saved table", function()
  fire("ADDON_LOADED", "QuickFlips")
  settle() -- the login job: decode, upkeep, memos
  eq(QF.db, G.QuickFlipsDB, "QF.db is QuickFlipsDB")
  eq(QF.db.opt.keepDays, 14, "defaults filled"); eq(type(QF.db.items), "table"); eq(type(QF.db.sfxId), "table")
  ok(QF.db.h.F["3842"], "saved history kept")
  eq(QF.house(), "F", "faction AH at Thunder Bluff")
end)

T("first AH open: panel created; it docks on an AH show once AuctionHouseFrame exists, never from a timer", function()
  fire("AUCTION_HOUSE_SHOW")
  eq(QF.ahOpen, true, "ahOpen")
  panel = QF.panel
  ok(panel, "panel created")
  eq(panel.__shown, true, "panel shown")
  eq(panel.__parent, G.UIParent, "parented to UIParent")
  eq(panel.__template, "BasicFrameTemplateWithInset", "template")
  local ticker = W.tickers[#W.tickers]
  ok(ticker and not ticker.cancelled, "ticker running while shown")
  eq(panel.__points[1][1], "CENTER", "no AuctionHouseFrame yet: it floats")
  G.AuctionHouseFrame = newObj("Frame", "AuctionHouseFrame", nil, nil, "AuctionHouseFrame") -- Blizzard UI now loaded
  runTickers()
  eq(panel.__points[1][1], "CENTER", "the 1 s ticker never places the panel")
  fire("AUCTION_HOUSE_CLOSED")
  eq(panel.__shown, true, "a floating panel stays when the AH closes")
  fire("AUCTION_HOUSE_SHOW")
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
    { id = 3842, q = 2, count = 1, buyout = 41000, left = 4, link = GIL }, { id = 3842, q = 2, count = 1, buyout = 42000, left = 4, link = GIL },
    { id = 3842, q = 2, count = 1, buyout = 43000, left = 4, link = GIL }, { id = 3842, q = 2, count = 1, buyout = 44000, left = 4, link = GIL },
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
  local scanBtn = find(function(f) return f.__text == "Scan" and f.__parent == panel.header end)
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
  settle()
  ok(worst <= 5, "a frame spent " .. worst .. " ms")
  ok(frames_ >= 5, "only " .. frames_ .. " frames")
  ok(said("Scan done: 27 listings, 3 items, 1 skipped"), "done message: " .. tostring(W.printed[#W.printed]))
  eq(count("C_Item.RequestLoadItemDataByID"), 2, "one load request per missing item")
  eq(done, 1, "onScanDone")
  local pts = Core.decode(QF.db.h.F["3842"])
  eq(#pts, 3, "today appended to the saved history")
  eq(pts[3].min, 41000, "today's min"); eq(pts[3].n, 6, "listings")
  eq(QF.db.items[3842], "4:0::2:25:30:1:500", "the scan filled db.items from its reads"); eq(QF.db.items[12998], nil, "unread: nothing")
  ok(QF.db.h.F["9774"], "retried row committed")
  eq(QF.db.h.F["12998"], nil, "still-missing row dropped")
  eq(QF.db.h.F["2589"], nil, "quality 1 dropped"); eq(QF.db.h.F["118"], nil, "consumable dropped")
  runTickers()
  eq(scanBtn.__enabled, false, "Scan disabled during the cooldown")
end)

T("tooltip on a scanned item", function()
  local s = tooltip(GIL)
  ok(s:find("QuickFlips", 1, true), "header: " .. s)
  eq(s, " \nQuickFlips\nFair value=4g 20s · Some evidence\nTypical=4g 10s - 4g 40s\nAt last scan=6 listed (all suffixes)\n"
    .. "Sells=not seen yet\nGood buy up to=2g 52s\nYou=no trades yet",
    "the median of the daily medians (6 listings), the middle half, the fresh scan, 60% of fair (the default rule), no buy yet")
end)

T("create a saved search in the editor", function()
  local newChip = find(function(f) return rawget(f, "label") and f.label.__text == "+ New search" and f.__parent == QF.ui.pages.snipe.body end)
  click(newChip) -- on the Snipe tab
  local editor = find(function(f) return rawget(f, "inputs") end)
  eq(editor.__shown, true, "editor open")
  editor.inputs.name.__text = "Green legs"
  editor.inputs.gold.__text, editor.inputs.silver.__text = "1", "00"
  for i = 1, 6 do click(editor.tchips[i]) end -- all six armor types: the plain Armor class
  click(find(function(f) return f.__text == "Save" and f.__parent == editor end))
  eq(#QF.db.searches, 1, "saved")
  local s = QF.db.searches[1]
  eq(s.name, "Green legs"); eq(s.minProfit, 10000, "gold to copper"); eq(s.maxPct, 0.6, "default max %")
  eq(s.rotate, true, "in rotation")
end)

T("key binding sends one browse query; every row is listed with a value or a reason", function()
  pressBinding(bindingBody)
  eq(count("C_AuctionHouse.SendBrowseQuery"), 1, "one query")
  local q = lastCall("C_AuctionHouse.SendBrowseQuery").args[1]
  eq(table.concat(q.filters, ","), "8,9,10", "quality filters")
  eq(q.itemClassFilters[1].classID, 4, "armor")
  eq(q.sorts[1].sortOrder, 0, "by price")
  eq(QF.snipe.waiting, "browse", "waiting")
  CLASS[2001] = 4
  W.browse = {
    { itemKey = IK, minPrice = 15000, totalQuantity = 1, containsOwnerItem = false },
    { itemKey = { itemID = 3843, itemLevel = 31, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 10, totalQuantity = 1, containsOwnerItem = true },
    { itemKey = { itemID = 2001, itemLevel = 1, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 900, totalQuantity = 5, containsOwnerItem = false },
    { itemKey = { itemID = 5000, itemLevel = 10, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 100, totalQuantity = 1, containsOwnerItem = false },
    { itemKey = { itemID = 7414, itemLevel = 28, itemSuffix = 12, battlePetSpeciesID = 0 }, minPrice = 900, totalQuantity = 1, containsOwnerItem = false },
  }
  W.keyInfo[7414] = { itemName = "Infiltrator Pants of the Eagle", quality = 2, isEquipment = true } -- no history: no price
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(QF.snipe.waiting, nil, "waiting cleared"); eq(QF.snipe.owned, true, "Snipe's browse")
  eq(#QF.snipe.rows, 0, "judging waits for the next frame")
  tick()
  local rows = QF.snipe.rows
  eq(#rows, 4, "4 listed: the fair value deal, the vendor flip and two without a price"); eq(#QF.snipe.left, 1, "your own row left out")
  eq(rows[1].row.itemKey.itemID, 3842, "★ by profit first")
  eq(rows[1].f.v, 42000, "fair value from the scan history"); eq(rows[1].f.ev, "Some")
  eq(rows[1].v.profit, 39900 - 100 - 15000, "profit: one lost 8 h deposit"); eq(rows[1].isNew, true, "NEW")
  eq(rows[2].row.itemKey.itemID, 5000); eq(rows[2].v.flip, true, "vendor flip"); eq(rows[2].v.star, "full")
  eq(rows[3].row.itemKey.itemID, 2001); eq(rows[3].v.why, "noprice"); eq(rows[4].row.itemKey.itemID, 7414)
  eq(count("PlaySound"), 1, "one sound"); ok(said("2 new deals in Green legs"), "chat line")
  local list = find(function(f) return rawget(f, "rows") and f.rows[1].item == rows[1] end)
  ok(list, "the table shows the rows")
  local r1, r2 = list.rows[1], list.rows[2]
  eq(r1.name.__text, "|cff1eff00Green Iron Leggings|r", "the name in its quality colour")
  eq(r1.star.__shown, true, "★ in the star slot")
  ok(r1.starTip.tipText:find("^Passes this search's rule"), "its tooltip says why")
  eq(r1.badges.new.__shown, true, "row 1 NEW")
  eq(r1.meta.__text, "Req. 25 · ilvl 31", "the required level and the item level")
  eq(r1.cells[2].__text, "1g 50s", "price"); eq(r1.cells[3].__text, "4g 20s", "fair value"); eq(r1.vchip.label.__text, "36%", "% of fair")
  eq(r1.cells[5].__text, "|cff5fe08f+2g 48s|r", "profit, signed and green")
  eq(r2.badges.vendor.__shown, true, "row 2 badge")
  eq(r2.cells[5].__text, "|cff5fe08f+2s|r", "vendor profit shown"); eq(r2.meta.__text, "Req. 25 · Vendor pays 3s 00c")
  ok(list.rows[3].meta.__text:find("No price: no history · ×5", 1, true), "a reason for every row (QF.fairWhy), and the 5 of them: "
    .. tostring(list.rows[3].meta.__text))
  eq(QF.db.suffixSeen["of the Eagle"], QF.today(), "the itemSuffix > 0 row taught its suffix")
  eq(QF.db.sfxId[12], "of the Eagle", "and its id")
  eq(table.concat(QF.suffixes(), "|"), "of the Eagle", "and only that one")
  click(QF.ui.pages.snipe.body.newChip)
  local editor = find(function(f) return rawget(f, "inputs") end)
  click(editor.addSfx) -- the suffix picker
  eq(editor.boxes[1].label.__text, "of the Eagle", "the editor offers it as a checkbox")
  eq(editor.boxes[1].__checked, false, "unchecked for a new search")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == editor end))
end)

T("open a deal: one item search; Data and Sniper both see the results", function()
  local list = find(function(f) return rawget(f, "rows") and f.rows[1].item == QF.snipe.rows[1] end)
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
  eq(buy.__text, "Buy · 1g 50s 00c", "text: exact money")
  eq(QF.ui.pages.snipe.body.nameLine.__text, "Green Iron Leggings", "the name over Buy")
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
  ok(said("Bought " .. GIL .. " for 1g 50s 00c"), "chat")
  eq(QF.snipe.byKey["3842:31:0:0"], nil, "the bought row leaves the list"); eq(#QF.snipe.rows, 3)
  eq(buy.__text, "Click a deal to check it, then Buy", "no target")
  ok(tooltip(GIL):find("You=bought 1g 50s 00c", 1, true), "tooltip shows the buy")
end)

local function tabOf(text) -- a tab of panel.tabBar by its label
  for _, b in pairs(QF.panel.tabBar.tabs) do if b.label.__text == text then return b end end
end

T("ledger: /qf ledger opens the Ledger tab; buy, post and sold mail make one flip and the tab lists it", function()
  slash("ledger")
  local page = find(function(f) return f.__text == "Export CSV" end).__parent
  eq(page.__parent, panel, "a page of the panel, not a window"); eq(page.__shown, true, "Ledger tab shown")
  eq(panel.__shown, true, "panel shown"); eq(panel.__points[1][2], G.AuctionHouseFrame, "docked at the AH")
  local list = find(function(f) return rawget(f, "rows") and f.__parent == page and f.__shown end)
  local function line(prefix) return find(function(f) return f.__parent == page and (f.__text or ""):find(prefix, 1, true) == 1 end) end
  local function card(title) -- a Ledger card's value and caption
    local box = find(function(f) return f.__text == title and rawget(f.__parent, "value") end).__parent
    return box.value.__text, box.sub.__text
  end
  local v, sub = card("In unsold stock")
  eq(v .. " / " .. sub, "1g 50s / 1 item · 0 stale", "the buy is held")
  eq(line("Open a mailbox").__text, "Open a mailbox to book sales", "no inbox pass yet")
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
  eq(list.rows[1].cells[4].__text, QF.ui.signed(profit), "flip profit"); eq(QF.ui.signed(profit), "|cff5fe08f+2g 30s|r")
  eq((card("Profit")), QF.ui.signed(profit), "7-day card")
  v, sub = card("In unsold stock")
  eq(v .. " / " .. sub, "0c / 0 items · 0 stale")
  eq(QF.db.mailReadAt, W.time, "readInbox stamps the pass")
  eq(line("Last mail read").__text, "Last mail read 0 min ago", "last mail read")
  click(tabOf("Snipe"))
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
local function mtab(text) return tabOf(text) end
local function typeName(s) mbox.__text = s; mbox.__scripts.OnEnterPressed(mbox) end
local function rightClick(f) within("click", f, f.__scripts.OnClick, f, "RightButton", false) end
local function framesOf(field) -- the bars or hour cells, in creation order
  local t = {}
  for _, f in ipairs(frames) do if rawget(f, field) and under(f, mpage()) then t[#t + 1] = f end end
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
  mbox = find(function(f) return f.__type == "EditBox" and f.__scripts.OnEnterPressed and under(f, QF.ui.pages.market) end)
  ok(mbox, "an Item box")
  eq(mtab("Market").__points[1][2], mtab("Ideas"), "Market is the third tab, after Ideas")
  click(mtab("Market"))
  eq(mpage().__shown, true, "Market page shown")
  eq(mtext("Use Market"), "Use Market > in Snipe or Ledger, or type a name", "no item yet")
  eq(mtext("No observed"), "No observed hours yet: they come from your scans", "nothing observed yet")
  click(mtab("Snipe"))
  local deals = find(function(f) return rawget(f, "rows") and f.rows[1].item == QF.snipe.rows[1] end)
  local sent = count("C_AuctionHouse.SendSearchQuery")
  eq(table.concat(deals.rows[1].__clicks, ","), "LeftButtonUp", "rows answer the left button only: no right-click")
  QF.snipe.opened = deals.rows[1].item -- the row last clicked: the detail strip shows it (the click itself is one item search)
  QF.fire(QF.onTarget)
  click(QF.ui.pages.snipe.body.detail.market) -- the Junk Armor vendor flip's "Market >"
  eq(mpage().__shown, true, "Market > in the detail strip opens the Market tab")
  eq(mbox.__text, "Junk Armor", "with its name")
  eq(mtext("No scan data"), "No scan data for this item yet", "and no history")
  eq(count("C_AuctionHouse.SendSearchQuery"), sent, "Market > sends nothing")
  QF.snipe.opened = nil

  local saved, snap = QF.db.h.F["3842"], QF.db.snap
  QF.db.h.F["3842"], QF.db.snap = richHistory(), {} -- history only (phase 1's layer 2 rule): the numbers below
  QF.fairChanged()
  local day = {} -- a scan pair at 12-14 h: armor busy at three hours, weapons far busier
  day.m = hourAdd(hourAdd(hourAdd(nil, 12, 30, 1), 13, 30, 1), 14, 30, 1)
  day[4] = hourAdd(hourAdd(hourAdd(nil, 12, 1, 3), 13, 6, 0), 14, 2, 1)
  day[2] = hourAdd(nil, 13, 100, 100)
  QF.db.hours.F = { [QF.today()] = day }
  click(mtab("Ledger"))
  local ledgerRows = find(function(f) return rawget(f, "rows") and f.__parent ~= mpage() and f.__shown and f.rows[1].item
    and f.rows[1].item.name == "Green Iron Leggings" end)
  click(ledgerRows.rows[1]) -- the accordion row opens, with "Market >"
  click(ledgerRows.rows[1].market)
  eq(mpage().__shown, true, "Market > on a ledger row opens the Market tab")
  eq(mbox.__text, "Green Iron Leggings", "name")
  eq(mbox.__tc[1], 0.1, "in its quality colour (from the log's link)")
  eq(mtext("Fair value"), "Fair value |cff808080(Some)|r", "its evidence")
  eq(find(function(f) return f.__text == "4g 28s 00c" and under(f, mpage()) end) ~= nil, true, "fair value: (3 x your 40000c sale + 4 x 45000c) / 7")
  eq(mtext("Based on"), "Based on 2 observed hours over 1 day", "observed")
  eq(mcard("Sell-through"), "66%", "27/41")
  eq(mcard("Sales / day"), "2.0", "26 early over 13 days")
  eq(mcard("Days to sell"), "0.5", "as the cheapest")
  eq(mcard("Trend 7d / 14d"), "|cff1eff00+1%|r", "up is green")
  eq(mcard("Listed now"), 4, "listings")
  eq(mcard("Evidence"), "7 (Some)", "weight and evidence")
  eq(mcard("Volatility"), "Low", "volatility")
  eq(mcard("Your flips"), "1 · |cff5fe08f+2g 30s|r", "the ledger's flip")
  local bars = framesOf("bar")
  eq(#bars, 14, "14 bars")
  eq(bars[9].bar.__shown, false, "no data that day: a gap")
  eq(bars[1].bar.__h, 12, "the window's lowest is the shortest, still visible")
  eq(bars[8].bar.__h, 12 + 7 / 13 * 26, "linear between the window's lowest and highest")
  eq(bars[14].bar.__h, 38, "today's is the highest here")
  eq(bars[14].bar.__color[1], 1, "today gold"); eq(bars[13].bar.__color[1], 0.42, "the rest grey")
  ok(bars[14].tip:find(" · 4g 14s 00c$"), "hover: date and price: " .. bars[14].tip)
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
  -- a Snipe row opened here shows the row's own fair value (its suffix, levels and price), never the plain key's 4g 28s
  QF.showMarket({ key = "3842", name = "Green Iron Leggings", row = { min = 30000 },
    f = { v = 51234, ev = "Thin", w = 2, hist = QF.db.h.F["3842"] } })
  eq(mtext("Fair value"), "Fair value |cff808080(Thin)|r", "the row's evidence")
  eq(find(function(f) return f.__text == "5g 12s 34c" and under(f, mpage()) end) ~= nil, true, "the row's value")
  eq(mcard("Evidence"), "2 (Thin)", "the row's weight")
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
  QF.db.snap = snap
  QF.fairChanged()
end)

T("market: typed names, the scan lists and their rows; Ctrl-click is one item search with the AH open", function()
  typeName("leggings") -- before the scan lists: the ledger's names and the Snipe deals only
  eq(mbox.__text, "Green Iron Leggings", "a ledger name")
  eq(mtext("Fair value"), "Fair value |cff808080(Some)|r", "with its link key")
  typeName("junk")
  eq(mbox.__text, "Junk Armor", "a Snipe deal name")
  QF.db.scanDeals = { t = W.time, house = "F", list = {
    { key = "3842", link = GIL, name = "Green Iron Leggings", quality = 2, price = 30000, profit = 5000, market = 42800, source = "Some" },
    { key = "9774", link = link(9774, "Late Loader"), name = "Late Loader", quality = 2, price = 7000, profit = -200 } } }
  QF.db.flooded = { t = W.time, house = "F", list = { { key = "2000", name = "Filler", quality = 2, n = 20, ratio = 2.5 } } }
  typeName("late")
  eq(mbox.__text, "Late Loader", "a part of a known name")
  eq(mtext("No scan data"), "No scan data for this item yet", "chosen, no history")
  typeName("e")
  eq(mbox.__text, "Filler", "several: the first A-Z")
  ok(find(function(f) return f.__text == "|cff8080801 of 5 matches|r" end), "with the count (Snipe's rows add two names)")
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
  eq(mtext("Use Market"), "Use Market > in Snipe or Ledger, or type a name", "and no item")
  typeName("leggings")
  typeName("   ")
  ok(find(function(f) return f.__text == "|cff808080No item matches that name|r" end), "blank text matches nothing")
  eq(mtext("Use Market"), "Use Market > in Snipe or Ledger, or type a name", "and clears the item")
  QF.fire(QF.onScanDone) -- the scan's lists arrive while the tab is shown
  eq(find(function(f) return f.__text == "Scan deals (2)" end).__locked, true, "Scan deals (2), selected")
  ok(find(function(f) return f.__text == "Flooded markets (1)" end), "Flooded markets (1)")
  eq(mtext("From the scan at"), "From the scan at " .. os.date("%H:%M", W.time), "the list's age")
  local list = mlist()
  local r1, r2 = list.rows[1], list.rows[2]
  eq(r1.name.__text, "|cff1eff00Green Iron Leggings|r", "item")
  eq(r1.cells[2].__text, "3g 00s", "price"); eq(r1.cells[3].__text, "|cff5fe08f+50s|r", "profit signed")
  eq(r2.cells[3].__text, "|cffff8a7a-2s|r", "a loss red")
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
  eq(QF.ui.pages.snipe.__shown, true, "is shown")
  W.search = { { auctionID = 701, buyoutAmount = 30000, quantity = 1, itemLink = GIL, itemKey = k, containsOwnerItem = false, containsAccountItem = false } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", k)
  runTickers()
  eq(QF.snipe.target and QF.snipe.target.auctionID, 701, "the listing is ready")
  eq(buy.__enabled, true, "Buy enabled"); eq(buy.__text, "Buy · 3g 00s 00c", "Buy text")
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

T("tooltip block (12.1): fair value, typical, sells, good buy, You and Risky in plain words; the ledger is built once, not per tooltip", function()
  local L, replays = ns.Ledger, 0
  local replay = L.replay
  L.replay = function(...) replays = replays + 1; return replay(...) end
  local saved, snap = QF.db.h.F["3842"], QF.db.snap
  QF.db.h.F["3842"], QF.db.snap = richHistory(), {} -- history only (phase 1's layer 2 rule)
  QF.fairChanged()
  local net = QF.ledger().flips[1].net
  replays = 0
  local s = tooltip(GIL)
  eq(s, " \nQuickFlips\nFair value=4g 28s · Some evidence\nSells=1 sale seen (14 days)\nGood buy up to=2g 56s\n"
    .. "You=bought 1g 50s 00c · sold " .. QF.money(QF.ledger().flips[1].ask or net, "exact"),
    "no trend, no Based on, no listings line without a fresh scan; your sale at its asked price is a sale sample")
  for _, old in ipairs({ "Based on", "Listed", "sell-through", "Your flips", "Last buy", "Open lots", "TRAP" }) do
    eq(s:find(old, 1, true), nil, old .. " is retired")
  end
  tooltip(GIL); tooltip(GIL)
  eq(replays, 0, "three tooltips, no replay (the ledger is cached)")
  QF.logEvent({ e = "buy", name = "Green Iron Leggings", link = GIL, key = "3842", amt = 12000 })
  ok(tooltip(GIL):find("You=bought 1g 20s 00c · sold ", 1, true), "the new log entry shows at once: the newest buy")
  ok(tooltip(GIL):find(" · holding 1$"), "and the open lot")
  QF.logEvent({ e = "post", name = "Green Iron Leggings", dep = 0, amt = 50000 })
  local built = replays
  QF.logEvent({ e = "sold", name = "Green Iron Leggings", amt = 47500 })
  s = tooltip(GIL)
  ok(s:find("You=bought 1g 20s 00c · sold 5g 00s 00c", 1, true), "the newest sale at its ask, nothing held: " .. s)
  tooltip(GIL); tooltip(GIL)
  eq(replays, built + 1, "one rebuild for the new log entry (Market refresh or tooltip), none per tooltip")
  local pts = Core.decode(QF.db.h.F["3842"]) -- 6 vanished near expiry, none early: sell-through 13%
  for _, p in ipairs(pts) do p.early, p.late = 0, 0 end
  pts[#pts].late = 6
  QF.db.h.F["3842"] = Core.encode(pts)
  local colors
  s, colors = tooltip(GIL)
  ok(s:find("Risky: only 13% of its listings sold, over 6 scans", 1, true), "the Risky line: " .. s)
  local c = colors["Risky: only 13% of its listings sold, over 6 scans"]
  eq(c[1] .. "," .. c[2] .. "," .. c[3], "1,0.54,0.48", "in the minus colour")
  QF.showMarket(QF.ui.ledgerItem("Green Iron Leggings"))
  ok(find(function(f) return f.__text == "|cffff4a3aRisky|r  " end), "Risky in the Market header")
  QF.db.h.F["3842"], L.replay, QF.db.snap = saved, replay, snap
  QF.fairChanged()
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
  ok(s:find("You=bought 2g 00s 00c · sold 1g 00s 00c", 1, true), "your last buy and sale: " .. s)
  ok(s:find("Risky: you lost money on 2 of 2 flips", 1, true), "Risky by the ledger, with no history: " .. s)
  local c = colors["Risky: you lost money on 2 of 2 flips"]
  eq(c[1] .. "," .. c[2] .. "," .. c[3], "1,0.54,0.48", "the Risky line in the minus colour")
  eq(s:find("holding", 1, true), nil, "nothing held")
  QF.showMarket(QF.ui.ledgerItem("Losing Blade"))
  ok(find(function(f) return f.__text == "|cffff4a3aRisky|r  " end), "Risky in the Market header")
  local tipF = find(function(f) return f.__scripts and f.__scripts.OnEnter and rawget(f, "tip") and under(f, mpage())
    and f.tip:find("^Risky") end)
  eq(tipF.tip, "Risky: you lost money on 2 of 2 flips", "its reason on hover")
  tipF.__scripts.OnEnter(tipF)
  eq(lastCall("GameTooltip:SetText").args[1], tipF.tip, "hover shows it")
  local src = find(function(f) return rawget(f, "tip") and f.tip:find("^Solid: ") end)
  ok(src and src.tip:find("Some: enough to act on.", 1, true) and src.tip:find("Thin: very few prices.", 1, true),
    "the evidence words explained on hover")
  QF.showMarket(QF.ui.ledgerItem("Green Iron Leggings"))
  eq(tipF.tip, nil, "no TRAP, no hover text")
  local shown = count("GameTooltip:Show")
  tipF.__scripts.OnEnter(tipF)
  eq(count("GameTooltip:Show"), shown, "and hovering shows nothing")
  QF.logEvent({ e = "buy", name = "Losing Blade", link = LB, key = "6100", amt = 20000 })
  advance(1800)
  ok(tooltip(LB):find("You=bought 2g 00s 00c · sold 1g 00s 00c · holding 1", 1, true), "holding 1")
  QF.logEvent({ e = "buy", name = "Losing Blade", link = LB, key = "6100", amt = 21000 })
  advance(4.5 * 3600)
  s = tooltip(LB)
  ok(s:find("You=bought 2g 10s 00c · sold 1g 00s 00c · holding 2", 1, true), "the newest buy and sale, two lots: " .. s)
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
    "AUCTION_HOUSE_BROWSE_FAILURE", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" }) do fire(e) end
  for _, e in ipairs({ "ITEM_KEY_ITEM_INFO_RECEIVED", "GET_ITEM_INFO_RECEIVED" }) do fire(e, 3842, true); fire(e, 7414, true) end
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
  advance(1800); runTickers(); settle()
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

-- Plate replay (v2 phase 1): the hand-built fixture served as browse pages of P rows ---------------------------
local FX = dofile(root .. "/tests/fixtures/plate_items.lua")
local PLATE_SFX, OTHERS, SFX_ID, SFX_NAME, BY_ID = {}, {}, {}, {}, {}
for id, name in pairs(FX.suffixIds) do PLATE_SFX[name], SFX_ID[name], SFX_NAME[id] = true, id, name end
for _, name in ipairs(FX.seen) do if not PLATE_SFX[name] then OTHERS[#OTHERS + 1] = name end end -- 40 names, A-Z
for i, name in ipairs(OTHERS) do SFX_ID[name], SFX_NAME[14400 + i] = 14400 + i, name end -- synthetic ids
for _, it in ipairs(FX.items) do BY_ID[it.id] = it end
local LOFTY_KEY = "14928:55:14333:0"

-- The replay rows: fixture items with a known required level 45-60 (estimates count: they stand in for the server's
-- level filter) and a record on the fixture's day. Lofty: its three listed rows plus the injected one. Every other
-- item: its exact suffix row, then (listings - exact's) filler rows of quantity 1 named by the non-Plate suffixes A-Z,
-- the first at the day's minimum (at its median when the exact row has the minimum), the rest at the median.
-- Sorted by price, then itemID, then suffix id (the tie order is assumed: open check 1 records the real one).
local function replayRows()
  local rows = {}
  local function add(it, sfx, price, qty)
    rows[#rows + 1] = { itemKey = { itemID = it.id, itemLevel = it.ilvl, itemSuffix = SFX_ID[sfx], battlePetSpeciesID = 0 },
      minPrice = price, totalQuantity = qty, containsOwnerItem = false }
  end
  for _, it in ipairs(FX.items) do
    local pts = Core.decode(it.h)
    local p = pts[#pts]
    if it.req and it.req >= 45 and it.req <= 60 and p and p.d == FX.today then
      if it.listed then
        for _, x in ipairs(it.listed) do add(it, x[1], x[2], x[3]) end
        add(it, SFX_NAME[FX.inject.suffix], FX.inject.price, 1)
      else
        local e = it.exact
        if e then add(it, e[1], e[2], e[3]) end
        for j = 1, p.n - (e and e[3] or 0) do add(it, OTHERS[j], (j == 1 and not (e and e[2] == p.min)) and p.min or p.med, 1) end
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.minPrice ~= b.minPrice then return a.minPrice < b.minPrice end
    if a.itemKey.itemID ~= b.itemKey.itemID then return a.itemKey.itemID < b.itemKey.itemID end
    return a.itemKey.itemSuffix < b.itemKey.itemSuffix
  end)
  return rows
end

local function cold(id) return id % 5 >= 2 end -- the cold variant: itemID mod 5 = 2, 3 or 4 is not cached
local PLATE = { name = "Plate", text = "", classes = { 4, { class = 4, sub = 4 } }, qualities = { 2, 3, 4 }, minLevel = 45, maxLevel = 60,
  ilvlMin = 0, ilvlMax = 400, maxPct = 0.7, minProfit = 10000, uncollected = false, vendor = true, sound = true, rotate = true,
  suffixes = { "of the Champion", "of the Defender", "of the Knight", "of the Physician" } }
for _, inv in ipairs({ 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12, 23 }) do PLATE.classes[#PLATE.classes + 1] = { class = 4, inv = inv } end
local MAIL_LEGS = { name = "Mail legs", text = "", classes = { 4, { class = 4, sub = 3, inv = 7 } }, qualities = { 2, 3, 4 }, minLevel = 40,
  maxLevel = 60, ilvlMin = 0, ilvlMax = 0, maxPct = 0.6, minProfit = 10000, uncollected = false, vendor = true, sound = true,
  rotate = true, suffixes = {} }

local saved -- the integration state the replay swaps out
local function replayWorld(mode, isCold)
  local db = QF.db
  saved = saved or { time = W.time, h = db.h.F, sales = db.sales.F, snap = db.snap, items = db.items, sfxId = db.sfxId,
    lvlCheck = db.lvlCheck, log = db.log, searches = db.searches, seen = db.suffixSeen, bonus = db.sfxBonus }
  W.time = FX.today * 86400 + 43200 -- noon on the fixture's day
  local items, h = {}, {}
  W.loadedInfo = {}
  for _, it in ipairs(FX.items) do
    local c = isCold and cold(it.id)
    CLASS[it.id], SUB[it.id], INV[it.id] = 4, 4, it.inv
    W.items[it.id] = not c and { name = it.name, vendor = it.vendor, ilvl = it.ilvl or 0, req = it.req or 0 } or nil
    items[it.id] = Core.itemEncode({ class = 4, sub = 4, inv = it.inv, q = 2, req = not c and it.req or nil,
      ilvl = not c and it.ilvl or nil, lvl = mode == "req" and it.req or it.ilvl, vendor = it.vendor })
    h[tostring(it.id)] = it.h
  end
  W.keyInfoFn = function(k)
    local it = BY_ID[k.itemID]
    if not it then return W.keyInfo[k.itemID] end
    if isCold and cold(it.id) and not W.loadedInfo[it.id] then return nil end -- names not loaded yet
    return { itemName = it.name .. (SFX_NAME[k.itemSuffix] and (" " .. SFX_NAME[k.itemSuffix]) or ""), quality = 2,
      isCommodity = false, isEquipment = true }
  end
  db.h.F, db.sales.F, db.snap, db.items, db.log, db.searches = h, {}, {}, items, {}, { PLATE, MAIL_LEGS }
  db.sfxId, db.suffixSeen, db.sfxBonus = {}, {}, {}
  for id, name in pairs(SFX_NAME) do db.sfxId[id] = name end -- learned in game across sessions
  -- the evening's scan: every replay row but the injected one (Lofty of the Defender, listed after it), each suffix its
  -- link key part "b<id>" (named as a scan row names it); the gear model's views of every key
  local groups, n = {}, 0
  for _, r in ipairs(replayRows()) do
    local k = r.itemKey
    if not (k.itemID == FX.inject.id and k.itemSuffix == FX.inject.suffix) then
      local id, part = tostring(k.itemID), "b" .. k.itemSuffix
      QF.learnSuffix(BY_ID[k.itemID].name .. " " .. SFX_NAME[k.itemSuffix], BY_ID[k.itemID].name, nil, id .. ":" .. part)
      groups[id] = groups[id] or {}
      groups[id][part] = groups[id][part] or {}
      for _ = 1, r.totalQuantity do table.insert(groups[id][part], r.minPrice * 4) end
      n = n + r.totalQuantity
    end
  end
  local snapI = {}
  for id, g in pairs(groups) do snapI[id] = Core.snapEncode(g) end
  db.snap = { F = { t = W.time, n = n, u = "", i = snapI } }
  -- that scan's suffix factors for plate: every suffix at 1.00 (the fixture records no suffix premium)
  local flat = {}
  for _, name in pairs(SFX_NAME) do flat[name] = "1.00:10" end
  saved.sfx = saved.sfx or db.sfx.F
  db.sfx.F = { ["4.4"] = flat }
  db.lvlCheck = mode == "req" and { n = 100, req = 100, ilvl = 0 } or { n = 100, req = 0, ilvl = 100 }
  QF.loadItems()
  QF.snipe.i, QF.snipe.prev.Plate, W.rowCost = 0, nil, 1 -- judging a row costs 1 ms: 5 rows per frame
end
local function restoreWorld()
  local db = QF.db
  W.time, db.h.F, db.sales.F, db.snap, db.items, db.sfxId = saved.time, saved.h, saved.sales, saved.snap, saved.items, saved.sfxId
  db.lvlCheck, db.log, db.searches, db.suffixSeen, db.sfxBonus = saved.lvlCheck, saved.log, saved.searches, saved.seen, saved.bonus
  db.sfx.F = saved.sfx
  for _, it in ipairs(FX.items) do CLASS[it.id], SUB[it.id], INV[it.id], W.items[it.id] = nil, nil, nil, nil end
  W.keyInfoFn, W.rowCost, W.full, saved = nil, nil, nil, nil
  QF.loadItems()
end

local function drain() for _ = 1, 10000 do if tick() == 0 then return end end error("judging never finished") end
local function SB() return QF.ui.pages.snipe.body end
local function snipeTable() return SB().deals end
-- the funnel's shown stages as one line, "500+ found (cheapest first, page 1) > 63 match your filters > ..."
local function funnelText()
  local fun, t = SB().fun, {}
  for i, st in ipairs(fun.stages) do
    if st.__shown then
      t[#t + 1] = (i > 1 and (fun.seps[i].__shown and " > " or " ") or "") .. tostring(st.num.__text) .. " " .. tostring(st.label.__text)
    end
  end
  return table.concat(t)
end
local function moreLine() return SB().more.__text end
local function nextButton() return find(function(f) return f.__scripts.OnClick == G.QuickFlips_Next end) end
local function loadMore() return SB().loadLink end
local function stars()
  local t = {}
  for i, d in ipairs(QF.snipe.rows) do if d.v.star then t[d.row.key] = { star = d.v.star, pos = i, d = d } end end
  return t
end
local function keys(set) local t = {}; for k in pairs(set) do t[#t + 1] = k end; table.sort(t); return table.concat(t, " ") end
-- the row tooltip: the row's OnEnter, then the TooltipDataProcessor call SetItemKey makes in game
local function tipLines(id) -- GameTooltip's QuickFlips lines for item id, from whatever owns the tooltip now
  local from, t = #calls, {}
  for _, h in ipairs(W.tooltipHooks) do h.fn(G.GameTooltip, { id = id }) end
  for i = from + 1, #calls do if calls[i].name == "GameTooltip:AddDoubleLine" then t[calls[i].args[1]] = calls[i].args[2] end end
  return t
end
local function rowTooltip(r)
  r.__scripts.OnEnter(r)
  local t = tipLines(r.item.id)
  r.__scripts.OnLeave(r)
  return t
end
local function lineOf(d) -- d's row frame, scrolled into view (left-out rows: in the Show left-out list)
  local list, st = snipeTable(), QF.snipe
  st.showLeft = d.left ~= nil
  for i, x in ipairs(st.showLeft and st.left or st.rows) do if x == d then list.offset = i - 1 end end
  list.refresh()
  for _, r in ipairs(list.rows) do if r.item == d and r.__shown then return r end end
end

-- One P: a fresh AH open, then presses through to the press after the last page. Returns the press log for the report.
local function replay(P, label, atLast, rows)
  rows = rows or replayRows()
  local pages = {}
  for i, r in ipairs(rows) do
    local p = math.floor((i - 1) / P) + 1
    pages[p] = pages[p] or {}
    table.insert(pages[p], r)
  end
  local rowOf = {}
  for i, r in ipairs(rows) do rowOf[Core.itemKeyString(r.itemKey)] = i end
  fire("AUCTION_HOUSE_CLOSED"); fire("AUCTION_HOUSE_SHOW")
  local st, k, press, first, final, done = QF.snipe, 0, 0, {}, nil, false
  repeat
    local b0, m0 = count("C_AuctionHouse.SendBrowseQuery"), count("C_AuctionHouse.RequestMoreBrowseResults")
    pressBinding(bindingBody)
    press = press + 1
    local b, m = count("C_AuctionHouse.SendBrowseQuery") - b0, count("C_AuctionHouse.RequestMoreBrowseResults") - m0
    if press == 1 then
      eq(b .. m, "10", label .. " press 1: one SendBrowseQuery"); eq(st.current.name, "Plate")
      local f = lastCall("C_AuctionHouse.SendBrowseQuery").args[1].itemClassFilters
      eq(#f, 1, "one filter"); eq(f[1].classID .. ":" .. tostring(f[1].subClassID) .. ":" .. tostring(f[1].inventoryType), "4:4:nil",
        "{ classID = 4, subClassID = 4 }")
    elseif press <= #pages then
      eq(b .. m, "01", label .. " press " .. press .. ": exactly one RequestMoreBrowseResults")
    else
      eq(b .. m, "10", label .. " the press after the last page: one SendBrowseQuery"); eq(st.current.name, "Mail legs")
      eq(funnelText() .. moreLine(), "", label .. " Mail legs on its way: nothing of Plate's pages")
    end
    if b == 1 and st.current.name == "Plate" then
      k = 1
      W.browse, W.full = {}, #pages == 1
      for _, r in ipairs(pages[1]) do W.browse[#W.browse + 1] = r end
      fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    elseif b == 1 then
      W.browse, W.full, done = {}, true, true -- Mail legs: nothing at these levels
      fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    elseif m == 1 then
      k = k + 1
      W.full = k == #pages
      for _, r in ipairs(pages[k]) do W.browse[#W.browse + 1] = r end -- Blizzard's own list appends the page too
      fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", pages[k])
    end
    drain()
    advance(1); runTickers() -- timers and the panel ticker run between presses: any request from them is a violation
    if not done then
      eq(st.n.found, #W.browse, label .. " found = the rows served so far (#GetBrowseResults)")
      for key, s in pairs(stars()) do
        if not first[key] then first[key] = { press = press, pos = s.pos, star = s.star, d = s.d, row = rowOf[key] } end
      end
      if k < #pages then
        local n = ("%d"):format(k * P):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
        ok(funnelText():find("^" .. n .. "%+ found %(cheapest first, page " .. k .. "%) > "), label .. " funnel: " .. funnelText())
        eq(moreLine(), "More Plate listings on the server: press Next for page " .. (k + 1) .. " · ")
        eq(loadMore().__shown, true, "Load more shown")
      else
        ok(funnelText():find(#rows .. " found (all " .. (k > 1 and (k .. " ") or "") .. "pages) > " .. st.n.match .. " match your filters", 1, true),
          label .. " funnel: " .. funnelText())
        eq(moreLine(), k > 1 and ("All " .. k .. " pages loaded") or "All listings loaded")
        eq(loadMore().__shown, false, "Load more hidden"); eq(nextButton().__text, "Next search · Mail legs")
        final = { stars = stars(), match = st.n.match, priced = st.n.priced }
        if atLast then atLast() end -- the last Plate page, before the press that moves on
      end
    end
  until done or press > 20
  ok(done, label .. " never reached the next search")
  return { N = #rows, pages = #pages, presses = press, first = first, final = final }
end

local function report(label, r)
  print(("replay %s: N = %d rows, %d page(s), %d presses"):format(label, r.N, r.pages, r.presses))
  local list, past = {}, 0
  for key, x in pairs(r.first) do list[#list + 1] = x end
  table.sort(list, function(a, b) return a.row < b.row end)
  for _, x in ipairs(list) do
    local page = math.floor((x.row - 1) / (r.P or 1)) + 1
    print(("  %s %s at %dc: browse row %d (page %d), first listed on press %d at position %d"):format(
      x.star == "full" and "full star" or "hollow star", x.d.name, x.d.row.min, x.row, page, x.press, x.pos))
    if x.press > 1 then past = past + 1 end
  end
  local l = r.first[LOFTY_KEY]
  print(("  Lofty Legguards of the Defender: browse row %d, page %d, press %d, position %d, %s star"):format(l.row,
    math.floor((l.row - 1) / (r.P or 1)) + 1, l.press, l.pos, l.star))
  print(("  %d deal(s) past page 1"):format(past))
  print(("  priced %d of %d suffix-matching rows (%.1f%%)"):format(r.final.priced, r.final.match, r.final.priced * 100 / r.final.match))
  return past
end

-- The Lofty numbers on the row as judged, drawn and hovered. The replay's scan lists no other "of the Defender" leg
-- near it and none of its own (the injected listing came after the scan), and every plate suffix lists at 1.00: the
-- other suffixes of it and its similar legs, scaled, are its value (Sell spec 23), Thin, so a hollow star.
local STALE_GOOD = "3g 36s" -- Lofty under the default 60% rule, with no row price
local function assertLofty(label, reqKnown)
  local d = QF.snipe.byKey[LOFTY_KEY]
  ok(d and not d.left, label .. ": Lofty listed")
  local f, v = d.f, d.v
  eq(f.v, 56100, label .. " fair value"); eq(f.layer, "other"); eq(f.nsim, 0); eq(f.w, 0); eq(f.ev, "Thin"); eq(f.vary, nil)
  eq(f.factor, 1)
  eq(v.pct, 48); eq(v.band, "Very low"); eq(v.profit, 23792, label .. " profit, one lost 8 h deposit of 2534"); eq(v.star, "hollow")
  eq(v.rank, 2)
  local r = lineOf(d)
  eq(r.item, d)
  eq(r.cells[2].__text .. " " .. r.cells[3].__text .. " " .. r.vchip.label.__text .. " " .. r.cells[5].__text,
    "2g 69s 69c 5g 61s 48% |cff5fe08f+2g 37s|r", label .. " cells")
  eq(r.meta.__text, "Thin evidence: |A:auctionhouse-icon-favorite-off:12:12|a only", label .. " meta line")
  local tip = rowTooltip(r)
  eq(tip["Fair value"], "5g 61s · Thin evidence", label .. " tooltip: the row's fair value")
  eq(tip["Based on"], nil, "retired: the detail strip names the sources")
  eq(tip["Listed"], "none of the Defender at your last scan (3 all suffixes)"); eq(tip["Your posts"], "none yet")
  eq(tip["Mostly"], "other suffixes, scaled to the Defender", label .. " tooltip: what drove it")
  eq(tip["Good buy up to"], "3g 92s", label .. " under Plate's rule at the row's price")
  local keepSfx = d.sfx
  d.sfx = nil -- as a grouped browse row (itemSuffix 0): the tooltip prices it as Snipe's judge does, suffix not known
  local u = rowTooltip(r)
  eq(u["Mostly"], "other suffixes (its own suffix is unknown)", label .. " unknown suffix: the base value, said plainly")
  eq(u["Listed"], nil, label .. " no Listed line for a suffix not known")
  d.sfx = keepSfx
  -- a later tooltip of the same item from anything else (Blizzard's Browse row), or from this row frame once it
  -- shows another entry, takes no Snipe row's price or rule
  local owner, keep = W.tipOwner, r.item
  W.tipOwner = G.UIParent
  local other = tipLines(d.id)
  eq(other["Good buy up to"], STALE_GOOD, label .. " another owner: the default rule, no row price")
  W.tipOwner, r.item = r, nil
  eq(tipLines(d.id)["Good buy up to"], STALE_GOOD, label .. " the row frame scrolled to another entry")
  W.tipOwner, r.item = owner, keep
  snipeTable().offset = 0
  return d
end

T("Plate replay at P = 500 / 250 / 100, warm cache: one request per press, every ★/☆ found, Lofty ★ on press 1", function()
  replayWorld("req", false)
  local girdle
  local ref = replay(100000, "reference", function()
    for _, d in ipairs(QF.snipe.rows) do if d.name == "Exalted Girdle of the Champion" then girdle = d end end
    eq(girdle and girdle.v.star, "hollow", "priced by its similar Champion girdle: Thin")
    eq(girdle.f.layer, "similar"); eq(girdle.f.simRange, "req. 56")
    assertLofty("warm", true)
    -- every row's meta line fits x 40-344 at the layout preview's estimate (chars x 0.55 x 12 px; a 12 px atlas icon)
    for _, which in ipairs({ "rows", "left" }) do
      for _, d in ipairs(QF.snipe[which]) do
        local t, icons = lineOf(d).meta.__text:gsub("|A:[^|]*|a", "")
        t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        local n = 0
        for _ in t:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end
        ok(n * 6.6 + icons * 12 <= 304, "the meta line fits: " .. t)
      end
    end
    QF.snipe.showLeft = false
    -- Lofty of Magic is listed at the day's minimum: judged at its own price, that listing leaves its own key (none left)
    local magic = QF.snipe.byKey["14928:55:" .. SFX_ID["of Magic"] .. ":0"]
    eq(magic.left, "suffix"); eq(magic.f.v, 56100, "other suffixes only"); eq(magic.f.ev, "Thin"); eq(magic.f.key.n, 1)
    local tip = rowTooltip(lineOf(magic))
    eq(tip["Fair value"], "5g 61s · Thin evidence", "the tooltip judges the row's own price, as the row does")
    QF.snipe.showLeft = false
  end)
  local want = keys(ref.final.stars)
  eq(ref.N, 299, "299 rows"); eq(ref.final.match, 24, "24 match the Plate suffixes"); eq(ref.final.priced, 24, "24 priced")
  local full, hollow = {}, {}
  for _, s in pairs(ref.final.stars) do
    if s.star == "full" then full[#full + 1] = s.d.row.min else hollow[#hollow + 1] = s.d.name end
  end
  table.sort(full); table.sort(hollow)
  eq(table.concat(full, ","), "", "no ★: no key here has 3 listings' worth of its own suffix, or 3 similar items with it")
  eq(table.concat(hollow, ", "), "Commander's Leggings of the Champion, Emerald Gauntlets of the Champion, Exalted Girdle of the "
    .. "Champion, Heavy Lamellar Pauldrons of the Champion, High Chief's Legguards of the Champion, Jade Breastplate of the Champion, "
    .. "Lofty Legguards of the Defender, Overlord's Legplates of the Champion, Overlord's Spaulders of the Defender, Revenant Boots of "
    .. "the Champion", "the 10 ☆")
  ok(girdle, "the girdle checked")
  local expect = { [500] = { 1, 0 }, [250] = { 2, 0 }, [100] = { 3, 2 } }
  for _, P in ipairs({ 500, 250, 100 }) do
    local r = replay(P, "P = " .. P, function() assertLofty("P = " .. P, true) end)
    r.P = P
    eq(r.pages, expect[P][1], "P = " .. P .. " pages"); eq(r.presses, r.pages + 1, "a press per page, then the next search")
    eq(keys(r.final.stars), want, "P = " .. P .. ": every ★/☆ of the one-page judgement, none lost to paging")
    local l = r.first[LOFTY_KEY]
    eq(l.row, 63, "Lofty is browse row 63"); eq(l.press, 1); eq(l.star, "hollow")
    eq(report("P = " .. P .. " (warm)", r), expect[P][2], "deals past page 1")
  end
  -- the chat line: a look after one that never saw it
  QF.snipe.prev.Plate = {}
  local from = #W.printed
  replay(100000, "chat")
  local line
  for i = from + 1, #W.printed do if W.printed[i]:find("[Lofty Legguards of the Defender]", 1, true) then line = W.printed[i] end end
  eq(line, nil, "a ☆ (Thin) deal: no chat line")
  eq(#violations, 0, table.concat(violations, "; "))
  restoreWorld()
end)

-- Lofty's item info arrives: its name fills in, its values stay, and nothing is sent.
local function filled(d, mode)
  local function sent() return count("C_AuctionHouse.SendBrowseQuery") + count("C_AuctionHouse.RequestMoreBrowseResults") + count("C_AuctionHouse.SendSearchQuery") end
  local before = sent()
  W.loadedInfo[14928] = true
  W.items[14928] = { name = "Lofty Legguards", vendor = 12670, ilvl = 55, req = 50 }
  fire("ITEM_KEY_ITEM_INFO_RECEIVED", 14928)
  drain()
  eq(d.name, "Lofty Legguards of the Defender", mode .. ": the name fills in"); eq(d.f.v, 56100, "the value is unchanged")
  eq(d.v.profit, 23792); eq(d.v.star, "hollow")
  eq(sent(), before, "and no request is sent")
  -- its similar items follow the required level it now has (the similar-items memo is keyed by req and ilvl)
  eq(d.f.range, "req. 47-53", mode .. ": similar items by req")
  QF.snipe.opened = d -- the detail strip names them
  QF.fire(QF.onTarget)
  eq(SB().detail.src.__text, "Mostly other suffixes of this and similar items, scaled to the Defender",
    mode .. ": the detail strip's sources (QF.fairSources' long words)")
  QF.snipe.opened = nil
  QF.snipe.showLeft, snipeTable().offset = false, 0
end

T("Plate replay, cold cache (req and ilvl modes): suffixes by id, Lofty ★ by the level fallback; names fill in with no request", function()
  for _, mode in ipairs({ "req", "ilvl" }) do
    replayWorld(mode, true)
    local ref = replay(100000, "cold " .. mode .. " reference")
    for _, P in ipairs({ 500, 250, 100 }) do
      local d
      local r = replay(P, "cold " .. mode .. " P = " .. P, function()
        d = assertLofty("cold " .. mode .. " P = " .. P, mode == "req")
        eq(d.name, "Item 14928 of the Defender", "matched by itemSuffix 14333 before its name loads")
        if P == 100 then filled(d, mode) end
      end)
      r.P = P
      eq(keys(r.final.stars), keys(ref.final.stars), "cold " .. mode .. " P = " .. P .. ": the same deals")
      report("P = " .. P .. " (cold, " .. mode .. ")", r)
      ok(d, "Lofty checked")
    end
    -- an unknown suffix id with no name: listed as loading, then left out once its name says of the Bear
    QF.snipe.i = 0
    pressBinding(bindingBody)
    W.browse, W.full = { { itemKey = { itemID = 10133, itemLevel = 52, itemSuffix = 14599, battlePetSpeciesID = 0 }, minPrice = 9999,
      totalQuantity = 1, containsOwnerItem = false } }, true
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    drain()
    local x = QF.snipe.byKey["10133:52:14599:0"]
    eq(x.loading, true); eq(lineOf(x).meta.__text, "Legs · " .. (mode == "req" and "Req. 47 · " or "") .. "Loading name...")
    sent = count("C_AuctionHouse.SendBrowseQuery") + count("C_AuctionHouse.SendSearchQuery")
    SFX_NAME[14599], W.loadedInfo[10133] = "of the Bear", true
    fire("ITEM_KEY_ITEM_INFO_RECEIVED", 10133)
    drain()
    eq(x.left, "suffix", "left out: another suffix"); eq(x.sfx, "of the Bear"); eq(#QF.snipe.rows, 0)
    eq(count("C_AuctionHouse.SendBrowseQuery") + count("C_AuctionHouse.SendSearchQuery"), sent, "no request")
    SFX_NAME[14599] = nil
    restoreWorld()
  end
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("ownership: a foreign browse mid-paging, an ADDED while not owned, an unrequested ADDED while owned, an AH close", function()
  replayWorld("req", false)
  local rows = replayRows()
  local st = QF.snipe
  fire("AUCTION_HOUSE_CLOSED"); fire("AUCTION_HOUSE_SHOW")
  pressBinding(bindingBody)
  W.browse, W.full = {}, false
  for i = 1, 100 do W.browse[i] = rows[i] end
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  drain()
  eq(st.owned, true); eq(st.page, 1)
  local listed, found = #st.rows, st.n.found
  -- Blizzard's Plate browse at lower levels: Plate, Uncommon, but required level 42 is under Plate's 45-60
  W.browse = { { itemKey = { itemID = 10091, itemLevel = 47, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 9999, totalQuantity = 1 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  drain()
  eq(st.owned, false, "levels outside the recorded query: someone else's"); eq(st.replaced, true); eq(st.page, 1)
  eq(st.n.found, found, "counts unchanged"); eq(st.byKey["10091:47:0:0"], nil, "not judged")
  CLASS[14258], SUB[14258], INV[14258], CLASS[15392], SUB[15392], INV[15392] = 4, 1, 6, 4, 1, 16 -- Cloth: Bloodwoven Cord, Jadefire Cloak
  W.browse = { { itemKey = { itemID = 14258, itemLevel = 51, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 5000, totalQuantity = 1 },
    { itemKey = { itemID = 15392, itemLevel = 50, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 6000, totalQuantity = 1 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  drain()
  eq(#st.rows, listed, "rows unchanged"); eq(st.n.found, found, "counts unchanged"); eq(st.byKey["14258:51:0:0"], nil, "not judged")
  eq(loadMore().__shown, false, "Load more hidden")
  eq(moreLine(), "Results were replaced by another search: Next runs Plate again")
  eq(nextButton().__text, "Search again · Plate")
  local more = {}
  for i = 101, 200 do more[#more + 1] = rows[i] end
  fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", more)
  drain()
  eq(st.page, 1, "an ADDED with Plate rows while not owned is ignored"); eq(st.n.found, found)
  local b, m = count("C_AuctionHouse.SendBrowseQuery"), count("C_AuctionHouse.RequestMoreBrowseResults")
  pressBinding(bindingBody)
  eq(count("C_AuctionHouse.SendBrowseQuery") - b, 1, "the next press runs Plate again"); eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m)
  eq(st.current.name, "Plate")
  W.browse = {}
  for i = 1, 100 do W.browse[i] = rows[i] end
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  drain()
  eq(st.owned, true)
  fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", more) -- Blizzard's list scrolled our results: the rows fit
  drain()
  eq(st.page, 2, "an unrequested ADDED while owned is the next page"); eq(st.n.found, 200)
  fire("AUCTION_HOUSE_CLOSED")
  eq(st.replaced, "closed"); eq(st.owned, false)
  fire("AUCTION_HOUSE_SHOW")
  QF.onDeals[1]()
  eq(moreLine(), "The Auction House was closed: Next runs Plate again")
  b, m = count("C_AuctionHouse.SendBrowseQuery"), count("C_AuctionHouse.RequestMoreBrowseResults")
  pressBinding(bindingBody)
  eq(count("C_AuctionHouse.SendBrowseQuery") - b, 1, "after reopening, the next press re-runs Plate")
  eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m); eq(st.current.name, "Plate")
  W.browse = {}
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  drain()
  CLASS[14258], SUB[14258], INV[14258], CLASS[15392], SUB[15392], INV[15392] = nil, nil, nil, nil, nil, nil
  eq(#violations, 0, table.concat(violations, "; "))
  restoreWorld()
end)

-- Plate's page 1 for Snipe: the first n replay rows served, then only `frames` judge slices (5 rows a frame).
local function plateFirst(rows, n, full, frames)
  fire("AUCTION_HOUSE_CLOSED"); fire("AUCTION_HOUSE_SHOW")
  QF.snipe.i, QF.snipe.replaced = 0, nil -- the rotation from its start
  pressBinding(bindingBody)
  eq(QF.snipe.status .. " " .. QF.snipe.current.name, "query Plate")
  W.browse, W.full = {}, full
  for i = 1, n do W.browse[i] = rows[i] end
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  for _ = 1, frames do tick() end
end

T("AH closed while a page is judged: judging finishes, no row is lost, the screen stays honest; a cut-off browse runs again", function()
  replayWorld("req", false)
  local rows, st = replayRows(), QF.snipe
  local note = SB().card
  plateFirst(rows, #rows, true, 3) -- one complete page of 299 rows, closed after 3 judge slices
  ok(#st.rows + #st.left < 20, "mid-judge: " .. (#st.rows + #st.left) .. " judged")
  fire("AUCTION_HOUSE_CLOSED")
  drain() -- frames go on rendering with the AH closed
  fire("AUCTION_HOUSE_SHOW")
  eq(#st.all, 299); eq(#st.rows + #st.left, 299, "every row judged, none lost")
  eq(funnelText(), "299 found (all pages) > 24 match your filters > 24 have a fair value > 0 deals +10 "
    .. "|A:auctionhouse-icon-favorite-off:12:12|a thin")
  eq(moreLine(), "All listings loaded"); eq(note.__shown, true, "no ★ deal: the state message (D)")
  eq(nextButton().__text, "Next search · Mail legs", "complete: the next press moves on")
  assertLofty("closed mid-judge", true)
  -- page 1 of an incomplete browse, closed after 3 slices: judged all the same, and the next press runs Plate again
  plateFirst(rows, 100, false, 3)
  fire("AUCTION_HOUSE_CLOSED"); drain(); fire("AUCTION_HOUSE_SHOW")
  eq(#st.rows + #st.left, 100, "every row of page 1 judged")
  ok(funnelText():find("^100%+ found %(cheapest first, page 1%) > %d+ match your filters > "), "funnel: " .. funnelText())
  eq(moreLine(), "The Auction House was closed: Next runs Plate again"); eq(loadMore().__shown, false)
  eq(nextButton().__text, "Search again · Plate")
  assertLofty("closed mid-paging", true)
  local b, m = count("C_AuctionHouse.SendBrowseQuery"), count("C_AuctionHouse.RequestMoreBrowseResults")
  pressBinding(bindingBody)
  eq(count("C_AuctionHouse.SendBrowseQuery") - b, 1, "one request: Plate from page 1"); eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m)
  eq(st.current.name, "Plate"); eq(st.status, "again")
  -- cold names: Lofty's item info arrives, and the AH closes before its re-judge runs
  replayWorld("ilvl", true)
  plateFirst(rows, #rows, true, 0); drain()
  local d = st.byKey[LOFTY_KEY]
  W.loadedInfo[14928] = true
  W.items[14928] = { name = "Lofty Legguards", vendor = 12670, ilvl = 55, req = 50 }
  fire("ITEM_KEY_ITEM_INFO_RECEIVED", 14928)
  fire("AUCTION_HOUSE_CLOSED"); drain(); fire("AUCTION_HOUSE_SHOW")
  eq(#st.rows + #st.left, #st.all, "the re-judged rows are back in their lists")
  eq(d.name, "Lofty Legguards of the Defender"); eq(stars()[LOFTY_KEY] and stars()[LOFTY_KEY].star, "hollow", "Lofty listed, ☆")
  eq(#violations, 0, table.concat(violations, "; "))
  restoreWorld()
end)

T("while Snipe owns an incomplete browse, no event, timer, ticker, OnUpdate or panel show sends a request (rule 2)", function()
  replayWorld("req", true) -- cold names: the item info events find rows to judge again
  local rows, st = replayRows(), QF.snipe
  local function sent()
    return count("C_AuctionHouse.SendBrowseQuery") + count("C_AuctionHouse.RequestMoreBrowseResults") + count("C_AuctionHouse.SendSearchQuery")
  end
  plateFirst(rows, 100, false, 0); drain()
  ok(st.owned and not st.full, "Snipe owns page 1 of an incomplete browse")
  local cold
  for i = 1, 100 do
    local d = st.byKey[Core.itemKeyString(rows[i].itemKey)]
    if not cold and d and d.cold then cold = d.id end
  end
  ok(cold, "a cold row")
  local page2 = {}
  for i = 101, 200 do page2[#page2 + 1] = rows[i] end
  local ARGS = { ADDON_LOADED = { "Blizzard_AuctionHouseUI" }, ITEM_KEY_ITEM_INFO_RECEIVED = { cold }, GET_ITEM_INFO_RECEIVED = { cold, true },
    AUCTION_HOUSE_BROWSE_RESULTS_ADDED = { page2 }, ITEM_SEARCH_RESULTS_UPDATED = { IK }, ITEM_SEARCH_RESULTS_ADDED = { IK },
    AUCTION_HOUSE_PURCHASE_COMPLETED = { 0 }, AUCTION_HOUSE_AUCTION_CREATED = { 0 }, AUCTION_CANCELED = { 0 }, CHAT_MSG_SYSTEM = { "x" } }
  local set, list = {}, {}
  for _, f in ipairs(frames) do for e in pairs(f.__events) do set[e] = true end end
  set.AUCTION_HOUSE_CLOSED = nil -- last: it ends Snipe's ownership
  for e in pairs(set) do list[#list + 1] = e end
  table.sort(list)
  ok(set.ITEM_KEY_ITEM_INFO_RECEIVED and set.GET_ITEM_INFO_RECEIVED and set.AUCTION_HOUSE_BROWSE_RESULTS_ADDED, "Snipe's events listed")
  local before = sent()
  for _, e in ipairs(list) do
    fire(e, unpack(ARGS[e] or {}))
    drain(); advance(2); runTickers()
    within("onshow", panel, function() panel:Hide(); panel:Show() end)
    ok(st.owned and not st.full, e .. ": Snipe still owns the incomplete browse")
    eq(sent(), before, "nothing sent after " .. e)
  end
  fire("AUCTION_HOUSE_CLOSED"); drain(); advance(2); runTickers()
  eq(sent(), before, "nor once the AH closes")
  fire("AUCTION_HOUSE_SHOW")
  eq(#violations, 0, table.concat(violations, "; "))
  restoreWorld()
end)

T("a rescan that updates two of Lofty's similar items still counts each once (each item one entry in its group)", function()
  replayWorld("req", false)
  local function judged() -- Lofty of the Champion at its own listing: its similar Champion legs, and the fair value
    local fx = QF.factsFor(14928)
    fx.sfx = "of the Champion"
    local f = QF.fair("14928", 14928, QF.ctx(), 64500, fx)
    return f.nsim .. " " .. tostring(f.simRange) .. " " .. tostring(f.v)
  end
  local before = judged()
  eq(before, "2 req. 47-49 53900", "before")
  QF.setItem(10169, { vendor = 999 }); QF.setItem(10133, { vendor = 998 }) -- a later scan learns a field of each
  QF.fairChanged()
  eq(judged(), before, "after: each similar item once")
  restoreWorld()
end)

-- Real-scan replay (ledger 154): tests/fixtures/plate_scan.lua, stripped from a saved file after a full scan by
-- tests/tools/make_plate_fixture.lua. The browse rows the server would return for the saved Plate search, rebuilt
-- from that scan: plate items whose required level (db.items req, else the replicate level: mode req) is in the
-- search's levels and whose quality it asks for; one row per ItemKey { itemID, item level, suffix id } at the lowest
-- price its history keys hold on the newest day (a suffix key's bonus part is named by sfxBonus, the name's id is in
-- sfxId; an item with no suffix key that day is one itemSuffix 0 row at its base key's price), quantity the keys'
-- listings. Cheapest first, ties by itemID then suffix id. Item names are not in the fixture: "Plate <id>" stands in.
-- The suffix keys keep the day's lowest price of any scan that day, so a variant sold since the last scan can still
-- be a row: these rows need not equal a live browse.
local SX = dofile(root .. "/tests/fixtures/plate_scan.lua")
local SX_ID, SX_BONUS = {}, {}
for id, name in pairs(SX.sfxId) do SX_ID[name] = id end
for name, parts in pairs(SX.sfxBonus) do for p in pairs(parts) do SX_BONUS[p] = name end end
local function scanRowsOf(s)
  local quals, best, truth = {}, {}, {}
  for _, q in ipairs(s.qualities) do quals[q] = true end
  for hk, v in pairs(SX.h) do
    local id, part = hk:match("^(%d+):?(.*)$")
    local f, pts = Core.itemDecode(SX.items[tonumber(id)]), Core.decode(v)
    local req, p = f.req or f.lvl, pts[#pts]
    if req and req >= s.minLevel and req <= s.maxLevel and quals[f.q] and p.d == SX.today then
      local name = SX_BONUS[part]
      local sx = part == "" and 0 or assert(SX_ID[name], "a suffix with no id")
      local k = { itemID = tonumber(id), itemLevel = f.ilvl or 0, itemSuffix = sx, battlePetSpeciesID = 0 }
      local ks = Core.itemKeyString(k)
      local r = best[ks] or { itemKey = k, minPrice = p.min, totalQuantity = 0, containsOwnerItem = false }
      r.minPrice, r.totalQuantity, best[ks], truth[ks] = math.min(r.minPrice, p.min), r.totalQuantity + p.n, r, name
    end
  end
  local rows = {}
  for ks, r in pairs(best) do
    local base = r.itemKey.itemSuffix == 0 and r.itemKey.itemID .. ":" .. r.itemKey.itemLevel
    -- the base key is every variant's listings: a row only for an item with no variant listed that day
    local variant = false
    if base then for x in pairs(best) do if x ~= ks and x:find("^" .. r.itemKey.itemID .. ":") then variant = true end end end
    if not variant then rows[#rows + 1] = r end
  end
  table.sort(rows, function(a, b)
    if a.minPrice ~= b.minPrice then return a.minPrice < b.minPrice end
    if a.itemKey.itemID ~= b.itemKey.itemID then return a.itemKey.itemID < b.itemKey.itemID end
    return a.itemKey.itemSuffix < b.itemKey.itemSuffix
  end)
  return rows, truth
end

local scanSaved
local function scanWorld(isCold)
  local db = QF.db
  scanSaved = { time = W.time, h = db.h.F, sales = db.sales.F, snap = db.snap, items = db.items, sfxId = db.sfxId,
    lvlCheck = db.lvlCheck, log = db.log, searches = db.searches, class = {}, sub = {}, inv = {}, wi = {} }
  local items = {}
  for id, s in pairs(SX.items) do
    local f = Core.itemDecode(s)
    scanSaved.class[id], scanSaved.sub[id], scanSaved.inv[id], scanSaved.wi[id] = CLASS[id], SUB[id], INV[id], W.items[id]
    CLASS[id], SUB[id], INV[id] = f.class, f.sub, f.inv
    if isCold and cold(id) then
      W.items[id], f.req, f.ilvl = nil, nil, nil -- uncached: no item info, no req or ilvl stored
    else
      W.items[id] = { name = "Plate " .. id, vendor = f.vendor, ilvl = f.ilvl or 0, req = f.req or 0 }
    end
    items[id] = Core.itemEncode(f)
  end
  W.loadedInfo = {}
  W.keyInfoFn = function(k)
    local s = SX.items[k.itemID]
    if not s then return W.keyInfo[k.itemID] end
    if isCold and cold(k.itemID) then return nil end
    local sfx = SX.sfxId[k.itemSuffix]
    return { itemName = "Plate " .. k.itemID .. (sfx and (" " .. sfx) or ""), quality = Core.itemDecode(s).q,
      isCommodity = false, isEquipment = true }
  end
  W.time = SX.t
  db.h.F, db.sales.F, db.snap, db.items, db.log, db.searches, db.sfxId = SX.h, {}, {}, items, {}, { SX.search, MAIL_LEGS }, SX.sfxId
  db.lvlCheck = SX.lvlCheck
  QF.loadItems()
  QF.snipe.i, QF.snipe.prev.Plate, W.rowCost = 0, nil, 1
  QF.snipe.replaced, QF.snipe.current = nil, nil -- press 1 sends the scan's own Plate search, not "again" an earlier one
end
local function scanRestore()
  local db, s = QF.db, scanSaved
  W.time, db.h.F, db.sales.F, db.snap, db.items, db.sfxId, db.lvlCheck = s.time, s.h, s.sales, s.snap, s.items, s.sfxId, s.lvlCheck
  db.log, db.searches = s.log, s.searches
  for id in pairs(SX.items) do CLASS[id], SUB[id], INV[id], W.items[id] = s.class[id], s.sub[id], s.inv[id], s.wi[id] end
  W.keyInfoFn, W.rowCost, W.full, scanSaved = nil, nil, nil, nil
  QF.loadItems()
end

T("Plate replay from the real scan's rows with no scan in 3 days, P = 500, warm and cold: every suffix row matched, none priced (no pooled fallback)", function()
  eq(SX.opt.cut.F, QF.db.opt.cut.F, "the scan's cut is the one the judge uses")
  eq(table.concat(SX.opt.k, " "), table.concat(QF.db.opt.k, " "), "and its deposit rates")
  for _, mode in ipairs({ "warm", "cold" }) do
    scanWorld(mode == "cold")
    eq(QF.lvlMode(), "req", "the scan's level check: the replicate level is the required level")
    local rows, truth = scanRowsOf(SX.search)
    local want = {}
    for _, sfx in ipairs(SX.search.suffixes) do want[sfx] = true end
    local res
    local r = replay(500, "real scan " .. mode, function()
      local st, m, p, p1 = QF.snipe, 0, 0, { rows = 0, match = 0, priced = 0, deals = 0, thin = 0 }
      ok(st.current == SX.search, "Snipe judged the scan's own Plate search")
      for _, x in ipairs(rows) do
        local ks = Core.itemKeyString(x.itemKey)
        if want[truth[ks]] then
          local d = st.byKey[ks]
          m = m + 1
          if d.f and d.f.v then p = p + 1 end
          eq(d.f and QF.fairWhy(d.f), "No price: nothing " .. d.sfx .. " in 3 days", mode .. ": " .. d.name)
        end
      end
      for _, d in ipairs(st.all) do
        if d.page == 1 then
          p1.rows = p1.rows + 1
          if not d.left then
            p1.match = p1.match + 1
            if d.f and d.f.v then p1.priced = p1.priced + 1 end
            if d.v.star == "full" then p1.deals = p1.deals + 1 elseif d.v.star == "hollow" then p1.thin = p1.thin + 1 end
          end
        end
      end
      local top = {}
      for _, d in ipairs(st.rows) do
        if d.v.star == "full" and #top < 5 then
          top[#top + 1] = ("%s %dc, fair %dc, %d%% of fair, +%dc"):format(d.name, d.row.min, d.f.v, d.v.pct, d.v.profit)
        end
      end
      eq(st.n.match, m, mode .. ": every listed row is a suffix match (no suffix left loading)")
      res = { match = m, priced = p, n = st.n, p1 = p1, top = top }
    end, rows)
    local n, p1 = res.n, res.p1
    print(("real scan replay (%s, req mode): %d rows, %d page(s) of 500, %d presses; matched %d, priced %d, deals %d, thin %d")
      :format(mode, r.N, r.pages, r.presses, n.match, n.priced, n.deals, n.thin))
    print(("  page 1: %d rows, matched %d, priced %d, deals %d, thin %d (in game: 500, 67, 66, 4, 1)")
      :format(p1.rows, p1.match, p1.priced, p1.deals, p1.thin))
    for i, t in ipairs(res.top) do print(("  deal %d: %s"):format(i, t)) end
    print(("  priced %d of %d suffix-matching rows (%.1f%%)"):format(res.priced, res.match, res.priced * 100 / res.match))
    ok(res.match > 0 and res.priced == 0, mode .. ": history alone prices no gear (Sell spec 23.1): the 2a replay scans first")
    eq(#violations, 0, table.concat(violations, "; "))
    scanRestore()
  end
end)

-- Phase 2a: the same replays after a full scan (ledger 163). Replicate rows from a fixture's records: for each plate
-- item's base record on the fixture day with n listings, n rows whose median and minimum equal the record (n = 1: one at
-- the median; n = 2: the minimum and 2 x median - minimum; n >= 3: one at the minimum, n - 1 at the median); each row's
-- link carries the bonus of the item's suffix records that day in turn, cheapest record first, or none without one;
-- named "Plate <id>" plus the suffix name; time left 4; quality and level from items.
local svSize = dofile(root .. "/tests/tools/sv_size.lua")
local function partLink(id, name, part) -- a link whose key is "<id>:<part>" (part nil: the plain itemID)
  local f = { id, "", "", "", "", "", "", "", "", "", "", "", "0" }
  f[7] = part and part:match("s(%d+)") or ""
  local b = part and part:match("b([%d.]+)")
  if b then
    for x in b:gmatch("%d+") do f[#f + 1] = x end
    f[13] = tostring(#f - 13)
  end
  return "|cnIQ2:|Hitem:" .. table.concat(f, ":") .. "::::|h[" .. name .. "]|h|r"
end
local function recordRows(h, today, items, nameOf)
  local recs, rows = {}, {}
  for hk, v in pairs(h) do
    local id, part = hk:match("^(%d+):(.+)$")
    local pts = Core.decode(v)
    if id and pts[#pts] and pts[#pts].d == today then
      recs[id] = recs[id] or {}
      table.insert(recs[id], { part = part, min = pts[#pts].min })
    end
  end
  for id, x in pairs(items) do
    local pts = Core.decode(h[tostring(id)])
    local p = pts[#pts]
    if p and p.d == today then
      local r = recs[tostring(id)] or {}
      table.sort(r, function(a, b) if a.min ~= b.min then return a.min < b.min end return a.part < b.part end)
      for j = 1, p.n do
        local price = (p.n == 1 and p.med) or (j == 1 and p.min) or (p.n == 2 and 2 * p.med - p.min) or p.med
        local rec = r[(j - 1) % math.max(1, #r) + 1]
        local name = "Plate " .. id .. (rec and nameOf(rec.part) and (" " .. nameOf(rec.part)) or "")
        rows[#rows + 1] = { id = id, q = x.q, count = 1, buyout = price, left = 4, level = x.lvl, name = name,
          link = partLink(id, name, rec and rec.part) }
      end
    end
  end
  table.sort(rows, function(a, b) if a.id ~= b.id then return a.id < b.id end return a.buyout < b.buyout end)
  return rows
end

local dataFrame -- Data.lua's event frame: a simulated login on the same saved table
local function relogin()
  dataFrame = dataFrame or find(function(f) return f.__events.ITEM_SEARCH_RESULTS_ADDED and f.__events.OWNED_AUCTIONS_UPDATED end)
  within("event", dataFrame, dataFrame.__scripts.OnEvent, dataFrame, "ADDON_LOADED", "QuickFlips")
  settle()
end
local function fullScan(rows) -- one Scan click's worth: /qf scan, the data, the slices, the job after it
  QF.db.lastScan, W.lastRep, W.rows = 0, nil, rows
  fire("AUCTION_HOUSE_SHOW")
  slash("scan")
  fire("REPLICATE_ITEM_LIST_UPDATE")
  local worst = 0
  for _ = 1, 100000 do
    if not QF.scanState().running then break end
    local before = W.ms
    if tick() == 0 then advance(3) end
    worst = math.max(worst, W.ms - before)
  end
  eq(QF.scanState().running, false, "the scan finished")
  settle()
  return worst
end

T("2a real-scan Plate replay after one scan, fresh and upgraded, warm and cold: >= 95% of suffix-matching rows priced", function()
  for _, variant in ipairs({ "fresh", "upgrade" }) do
    for _, mode in ipairs({ "warm", "cold" }) do
      local label = variant .. " " .. mode
      scanWorld(mode == "cold")
      local db = QF.db
      local sfxBonus, h = db.sfxBonus, {}
      for k, v in pairs(SX.h) do h[k] = v end
      db.h.F, db.sfxBonus, db.sales.F, db.sfx.F, db.snap = variant == "upgrade" and h or {}, SX.sfxBonus, {}, {}, {}
      db.v, db.pruned = variant == "upgrade" and 1 or 2, nil
      relogin() -- the login job: the migration for the upgrade
      eq(db.v, 2, label .. ": migrated")
      for k in pairs(db.h.F) do ok(not Core.isVariantKey(k), label .. ": variant key " .. k) end
      local items = {}
      for id, s in pairs(SX.items) do items[id] = Core.itemDecode(s) end
      local scanRows_ = recordRows(SX.h, SX.today, items, function(part) return SX_BONUS[part] end)
      local worst = fullScan(scanRows_)
      ok(worst <= 5, label .. ": a scan frame spent " .. worst .. " ms")
      local snap, g, i = db.snap.F, 0, 0
      for _, v in pairs(snap.i) do i = i + 1; for _ in v:gmatch("[^;]+") do g = g + 1 end end
      eq(snap.n, #scanRows_, label .. ": every row once")
      if variant == "fresh" and mode == "warm" then
        print(("snapshot of the real-scan fixture's scan: %d listings, %d groups, %d items, %d B"):format(snap.n, g, i,
          svSize({ snap = { F = snap } }) - svSize({})))
      end
      local rows, truth = scanRowsOf(SX.search)
      local want, res = {}, nil
      for _, sfx in ipairs(SX.search.suffixes) do want[sfx] = true end
      replay(500, "2a " .. label, function()
        local m, p = 0, 0
        for _, x in ipairs(rows) do
          if want[truth[Core.itemKeyString(x.itemKey)]] then
            local d = QF.snipe.byKey[Core.itemKeyString(x.itemKey)]
            m = m + 1
            if d.f and d.f.v then p = p + 1 end
          end
        end
        local fac, applied, hover = db.sfx.F["4.4"] or {}, 0, nil -- each row's suffix factor, by its name (Snipe: d.sfx)
        eq(fac["of the Champion"], "1.00:60", label .. ": a suffix's median over its items' medians (each row's own listings)")
        for name, v in pairs(fac) do eq(v:match("^[^:]+"), "1.00", label .. ": " .. name .. "'s factor value") end
        for _, d in ipairs(QF.snipe.rows) do
          local f = d.sfx and fac[d.sfx] and tonumber(fac[d.sfx]:match("^[^:]+"))
          if d.f then eq(d.f.factor, f, label .. ": " .. d.name .. "'s suffix factor") end
          if f then applied = applied + 1 end
          if f and d.f.v then hover = hover or d end
        end
        if hover then -- the row tooltip has no link (SetItemKey): the row's own suffix names its key and factor
          local keep = fac[hover.sfx] -- these rows give every suffix 1.00; 1.50 would show a factor line
          fac[hover.sfx] = "1.50:10"
          QF.fairChanged()
          local tip = rowTooltip(lineOf(hover))
          local f = QF.fair(hover.key, hover.id, QF.ctx(SX.search.sim), hover.row.min, hover.fx or (function()
            local x = QF.factsFor(hover.id, hover.row.itemKey); x.sfx = hover.sfx; return x end)())
          eq(tip["Mostly"], QF.fairSources(f), label .. ": the row's driver, by its suffix")
          eq(tip["Suffix"] ~= nil, f.layer == "other", label .. ": the factor line only when other suffixes drove it")
          fac[hover.sfx] = keep
          QF.fairChanged()
          snipeTable().offset = 0
        end
        res = { m = m, p = p, n = QF.snipe.n, applied = applied, hover = hover }
      end, rows)
      ok(res.applied > 0, label .. ": suffix factors applied to Snipe rows")
      ok(res.hover, label .. ": a suffix row hovered")
      print(("2a real scan replay (%s) after one scan: matched %d, priced %d (%.1f%%), deals %d, thin %d, %d rows with a suffix factor")
        :format(label, res.m, res.p, res.p * 100 / res.m, res.n.deals, res.n.thin, res.applied))
      ok(res.m > 0 and res.p >= 0.95 * res.m, label .. ": at least 95% of the suffix-matching rows priced")
      eq(#violations, 0, table.concat(violations, "; "))
      db.sfxBonus, db.sfx.F = sfxBonus, {}
      scanRestore()
    end
  end
end)

T("2a hand fixture after a scan (every listing in group 0): no suffix listed and no factor, so a suffixed row has no price", function()
  replayWorld("req", false)
  local items = {}
  for _, it in ipairs(FX.items) do items[it.id] = { q = 2, lvl = it.req } end
  local h = {}
  for _, it in ipairs(FX.items) do h[tostring(it.id)] = it.h end
  W.time = FX.today * 86400 + 43200
  fullScan(recordRows(h, FX.today, items, function() end))
  W.time = FX.today * 86400 + 43200
  eq(next(QF.db.sfx.F), nil, "no suffix factor: no suffix listings")
  replay(500, "hand fixture after a scan", function()
    local d = QF.snipe.byKey[LOFTY_KEY]
    ok(d and not d.left, "Lofty listed")
    eq(d.f.v, nil, "nothing of the Defender, no factor: no pooled fallback (Sell spec 23.1)"); eq(d.f.why, "none")
    eq(lineOf(d).meta.__text, "No price: nothing of the Defender in 3 days")
    eq(d.v.why, "noprice")
    local f = QF.fair("14928", 14928, QF.ctx()) -- the item without a suffix: its group 0 listings
    ok(f.v and f.layer == "item", "group 0 prices the no-suffix key: " .. tostring(f.v))
  end)
  eq(#violations, 0, table.concat(violations, "; "))
  restoreWorld()
end)

T("ideas: QF.ideas builds Ideas.build's input from data already kept; reads only; the slot read once per name", function()
  local I, S = ns.Ideas, QF.sell
  local build, got = I.build, nil
  I.build = function(x) got = x; return build(x) end
  G._G, G.INVTYPE_LEGS = G, "Legs"
  local LB, d = link(6100, "Losing Blade"), QF.today()
  local function pts(min) return Core.encode({ pt(d - 2, min), pt(d - 1, min), pt(d, min) }) end
  local hG, flooded, owned, salesF = QF.db.h.G["3842"], QF.db.flooded, S.owned, QF.db.sales.F["3842"]
  QF.db.h.G["3842"] = pts(60000)
  local sales6200 = QF.db.sales.F["6200"]
  QF.db.sales.F["3842"] = Core.salesPush(nil, d, { { p = 52000, g = "0" }, { p = 51000, g = "b1" } })
  QF.db.sales.F["6200"] = Core.salesPush(nil, d, { { p = 61000, g = "b12755" } })
  QF.db.flooded = { t = W.time, house = "F", list = { { key = "6100", name = "Losing Blade", quality = 2, n = 20, ratio = 2.5 },
    { key = "6200:b12755", name = "Suffix Blade of the Knight", quality = 2, n = 20, ratio = 2.5 } } }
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
  eq(gil.src.G, "Thin", "3 listings there"); eq(gil.vendor, 500); eq(gil.base, "Green Iron Leggings"); eq(gil.slot, "Legs", "INVTYPE_LEGS's text")
  eq(table.concat(gil.sold, ","), "52000,51000", "this house's scan sales of the item (db.sales)")
  eq(table.concat(got.info["Suffix Blade of the Knight"].sold, ","), "61000", "a suffix item's sales: read under its base item")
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
  EQUIP[3842] = "INVTYPE_CHEST" -- read again, the slot would change
  I.dismiss(QF.db.dismissed, ids["UNDERCUT:Losing Blade"], QF.today())
  QF.db.flooded.house = "G"
  for _, c in ipairs(QF.ideas()) do ok(c.id ~= "UNDERCUT:Losing Blade" and c.kind ~= "FLOODED", c.id .. " still shows") end
  eq(#got.flooded, 0, "the other house's flood list is left out")
  eq(got.info["Green Iron Leggings"].slot, "Legs", "slots are cached per name: read once")
  EQUIP[3842] = "INVTYPE_LEGS"
  I.build, QF.db.h.G["3842"], QF.db.flooded, S.owned, QF.db.dismissed = build, hG, flooded, owned, {}
  QF.db.sales.F["3842"], QF.db.sales.F["6200"] = salesF, sales6200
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
