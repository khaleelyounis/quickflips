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
local W = { time = 1795549090, ms = 0, asked = {}, money = 10 ^ 9, ready = true, map = 1456, hasTransmog = true,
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
function M.EnableMouse(f, v) f.__mouse = v end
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
function M.SetSearchText(f, t) f.__search = t; return W.buyTab end -- AuctionHouseFrameMixin's: true only in a Buy mode
function M.SetPoint(f, ...) f.__points[#f.__points + 1] = { ... } end
function M.ClearAllPoints(f) f.__points = {} end
function M.SetHeight(f, h) f.__h = h end
function M.LockHighlight(f) f.__locked = true end
function M.UnlockHighlight(f) f.__locked = false end
function M.SetColorTexture(f, ...) f.__color = { ... } end
function M.SetTextColor(f, ...) f.__tc = { ... } end
function M.SetWidth(f, w) f.__w = w end
function M.SetMaxLines(f, n) f.__maxLines = n end
function M.SetSize(f, w, h) f.__w, f.__h = w, h or w end
function M.SetAllPoints(f, rel) f.__all = rel end -- a hover frame over a font string (over())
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
local function keyStr(k) return k.itemID .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0) .. ":" .. (k.battlePetSpeciesID or 0) end
local function query(name)
  return function(arg)
    pressQueries = pressQueries + 1
    if name == "SendSearchQuery" or name == "SendSellSearchQuery" then -- the key-aware server below answers it as asked
      W.asked[keyStr(arg)], W.lastKey = name == "SendSellSearchQuery" and "sell" or "search", arg
      if name == "SendSellSearchQuery" and ((arg.itemLevel or 0) ~= 0 or (arg.itemSuffix or 0) ~= 0) then
        violations[#violations + 1] = "SendSellSearchQuery on an uncleared key " .. keyStr(arg)
      end
    end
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
-- The key-aware server (ledger 282): a listing's ItemKey is its browse key, id:ilvl:suffixId:0 (a row's own itemKey; else
-- for a weapon or armor piece r.sx, else its link's bonus, stands in for the suffix id; anything else: suffix 0).
-- A key QuickFlips asked with SendSearchQuery is answered with the listings keyed exactly so; with SendSellSearchQuery
-- (a cleared key), every listing of the item. A key nobody here asked (Blizzard's own search) gets W.search whole.
local function rowKey(r) -- a listing's key: its item level always (a recipe's too), its suffix id for gear only
  if r.itemKey and r.sx == nil then return keyStr(r.itemKey) end
  local id = tonumber(r.itemLink:match("item:(%d+)"))
  local sx = (CLASS[id] == 2 or CLASS[id] == 4) and (r.sx or r.itemLink:match(":1:(%d+)|h")) or 0
  return id .. ":" .. (W.items[id] and W.items[id].ilvl or 0) .. ":" .. sx .. ":0"
end
local function served(k)
  local ks = keyStr(k)
  local how = W.asked[ks]
  if not how then return W.search end
  local out = {}
  for _, r in ipairs(W.search) do
    local rk = rowKey(r)
    if rk == ks or (how == "sell" and tonumber(rk:match("^%d+")) == k.itemID) then out[#out + 1] = r end
  end
  return out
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
    SendSellSearchQuery = query("SendSellSearchQuery"),
    GetNumItemSearchResults = function(k) return #served(k) end,
    GetItemSearchResultInfo = function(k, i) return served(k)[i] end,
    MakeItemKey = function(id, lvl, sfx, pet) return { itemID = id, itemLevel = lvl or 0, itemSuffix = sfx or 0, battlePetSpeciesID = pet or 0 } end,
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
  IsShiftKeyDown = function() return W.shift end,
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
  eq(table.concat(files, ","), "Core.lua,Ledger.lua,Data.lua,Mail.lua,Scan.lua,Sniper.lua,UI.lua,LedgerUI.lua,PriceUI.lua,SellUI.lua,ExploreUI.lua", "TOC load order")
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
    "itemName", "fixNames", "ledger", "toggleLedger", "ctx", "jobRunning", "recordLive", "showPrice", "showSell", "itemKeys",
    "goodBuy", "searchesFor" }) do
    eq(type(QF[k]), "function", "QF." .. k)
  end
  for _, k in ipairs({ "onReady", "onAH", "onScanDone", "onLive", "onDeals", "onTarget", "onLog", "snipe", "auctionCache", "ui", "sell", "explore" }) do
    eq(type(QF[k]), "table", "QF." .. k)
  end
  for _, k in ipairs({ "showMarket", "observed", "itemKeyOf", "hours", "mineAt", "ideas" }) do eq(QF[k], nil, "QF." .. k .. " is retired") end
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
  eq(s, " \nQuickFlips\nFair value=4g 20s · Some evidence\nResale=4g 09s · next copy lists at 4g 10s\nTypical=4g 10s - 4g 40s\n"
    .. "At last scan=6 listed (all suffixes)\nSells=not seen yet\nGood buy up to=none: too little data\nYou=no trades yet",
    "the median of the daily medians (6 listings), the resale, the middle half, the fresh scan; no sale in 14 days: no Good buy "
    .. "up to (the one judge), no buy yet")
end)

T("create a saved search in the editor", function()
  local newChip = find(function(f) return rawget(f, "label") and f.label.__text == "+ New search" and f.__parent == QF.ui.pages.snipe.body end)
  QF.db.opt.defaultMaxPct = 0.65
  click(newChip) -- on the Snipe tab
  local editor = find(function(f) return rawget(f, "inputs") end)
  eq(editor.__shown, true, "editor open")
  eq(editor.inputs.maxPct.__text, "65", "a new search starts at /qf opt defaultMaxPct")
  QF.db.opt.defaultMaxPct, editor.inputs.maxPct.__text = 0.7, "70"
  editor.inputs.name.__text = "Green legs"
  editor.inputs.gold.__text, editor.inputs.silver.__text = "1", "00"
  for i = 1, 6 do click(editor.tchips[i]) end -- all six armor types: the plain Armor class
  click(find(function(f) return f.__text == "Save" and f.__parent == editor end))
  eq(#QF.db.searches, 1, "saved")
  local s = QF.db.searches[1]
  eq(s.name, "Green legs"); eq(s.minProfit, 10000, "gold to copper"); eq(s.maxPct, 0.7, "default max %: 70%")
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
  eq(#rows, 4, "4 listed: the vendor flip, the leggings and two without a price"); eq(#QF.snipe.left, 1, "your own row left out")
  eq(rows[1].row.itemKey.itemID, 5000); eq(rows[1].v.flip, true, "vendor flip"); eq(rows[1].v.star, "full", "★ first")
  eq(rows[2].row.itemKey.itemID, 3842, "no sale in 14 days: no star, listed with its reason")
  eq(rows[2].f.v, 42000, "fair value from the scan history"); eq(rows[2].f.ev, "Some")
  eq(rows[2].v.star, nil); eq(rows[2].v.gate, "evidence"); eq(rows[2].v.r, 40900, "the resale: the next copy, 4g 10s, less 1c")
  eq(rows[2].v.profit, math.floor(40900 * 0.95) - 100 - 15000, "profit against the resale: one lost 8 h deposit")
  eq(rows[2].isNew, true, "NEW")
  eq(rows[3].row.itemKey.itemID, 2001); eq(rows[3].v.why, "noprice"); eq(rows[4].row.itemKey.itemID, 7414)
  eq(count("PlaySound"), 1, "one sound"); ok(said("1 new deal in Green legs"), "chat line")
  local list = find(function(f) return rawget(f, "rows") and f.rows[1].item == rows[1] end)
  ok(list, "the table shows the rows")
  local r1, r2 = list.rows[2], list.rows[1]
  eq(r1.name.__text, "|cff1eff00Green Iron Leggings|r", "the name in its quality colour")
  eq(r1.star.__shown, false, "no star"); eq(r2.star.__shown, true, "★ in the star slot")
  ok(r2.starTip.tipText:find("^Passes this search's rule"), "its tooltip says why")
  eq(r1.badges.new.__shown, true, "NEW")
  eq(r1.meta.__text, "Req. 25 · Too little data", "the required level and the gate's word")
  eq(r1.cells[2].__text, "1g 50s", "price"); eq(r1.cells[3].__text, "4g 09s", "the resale"); eq(r1.vchip.label.__text, "37%", "% of resale")
  eq(r1.cells[5].__text, QF.ui.signed(rows[2].v.profit), "profit, signed")
  eq(r2.badges.vendor.__shown, true, "the flip's badge")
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
  click(list.rows[2]) -- the leggings: no star, so Buy arms at its listed price only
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

-- Price check tab (docs/V2_PHASE4_SPEC.md 18.2) -------------------------------------------------------------------
local function under(f, p) while f do if f == p then return true end f = f.__parent end end
local function created()
  local n = 0
  for _, c in ipairs(calls) do if c.name == "CreateFrame" or c.name:find(":Create") then n = n + 1 end end
  return n
end
local function richHistory() -- 14 days but one, lows rising 40100..41400, 2 early and 1 late a day
  local pts = {}
  for i = 1, 14 do
    if i ~= 9 then pts[#pts + 1] = { d = QF.today() - 14 + i, min = 40000 + i * 100, med = 45000, n = 4, s = 0, early = 2, late = 1, new = 2 } end
  end
  return Core.encode(pts)
end
local function pc() return QF.ui.pages.price end
local function PS() return pc().P end
local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function sent() return count("C_AuctionHouse.SendSearchQuery") + count("C_AuctionHouse.SendBrowseQuery")
  + count("C_AuctionHouse.RequestMoreBrowseResults") + count("C_AuctionHouse.ReplicateItems") + count("C_AuctionHouse.SendSellSearchQuery") end
local function ptype(text, user) -- typed into the Item box (OnTextChanged with userInput)
  local b = pc().lookup.box
  b.__text = text
  within("click", b, b.__scripts.OnTextChanged, b, user ~= false)
end
local function penter(text)
  local b = pc().lookup.box
  if text then b.__text = text end
  within("click", b, b.__scripts.OnEnterPressed, b)
end
local function pprice(g, s, c, enter) -- typed into the price boxes; Enter in the copper box when asked
  local bx = pc().lookup.boxes
  bx[1].__text, bx[2].__text, bx[3].__text = g, s, c
  for _, b in ipairs(bx) do if b.__scripts.OnTextChanged then within("click", b, b.__scripts.OnTextChanged, b, true) end end
  if enter then within("click", bx[3], bx[3].__scripts.OnEnterPressed, bx[3]) end
end
local function pchip() return pc().head.chip.label.__text end
local function pshown(f) return f.__shown and f:IsVisible() end
local function etitle() return pc().empty.title.__text end
-- A hover's lines (docs/V043_SPEC.md 17): OnEnter, then per GameTooltip call { kind = T (SetText), L (AddLine) or D
-- (AddDoubleLine), l, r, lc, rc (hex), wrap }, text plain; hoverOf: the text, a line each, a double line "l | r".
local function hex(r, g, b)
  return r and ("%02x%02x%02x"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end
local function tipRows(f)
  local n, t = #calls, {}
  f.__scripts.OnEnter(f)
  for i = n + 1, #calls do
    local c, a = calls[i], calls[i].args
    if c.name == "GameTooltip:SetText" then t[#t + 1] = { kind = "T", l = plain(a[1]), lc = hex(a[2], a[3], a[4]), wrap = a[6] }
    elseif c.name == "GameTooltip:AddLine" then t[#t + 1] = { kind = "L", l = plain(a[1]), lc = hex(a[2], a[3], a[4]), wrap = a[5] }
    elseif c.name == "GameTooltip:AddDoubleLine" then
      t[#t + 1] = { kind = "D", l = plain(a[1]), r = plain(a[2]), lc = hex(a[3], a[4], a[5]), rc = hex(a[6], a[7], a[8]) }
    end
  end
  return t
end
local function rowsText(rows)
  local t = {}
  for i, r in ipairs(rows) do t[i] = r.kind == "D" and (r.l .. " | " .. r.r) or r.l end
  return table.concat(t, "\n")
end
local function hoverOf(f) return rowsText(tipRows(f)) end
local function rowList(rows, from, to) -- rows from..to as text, "l | r" for a pair
  local t = {}
  for i = from, math.min(to, #rows) do local r = rows[i]; t[#t + 1] = r.kind == "D" and (r.l .. " | " .. r.r) or r.l end
  return table.concat(t, "\n")
end
local function rowOfText(rows, l) for i, r in ipairs(rows) do if r.l == l then return r, i end end end
local function over(region) -- the hover frame laid over a font string
  for _, f in ipairs(frames) do if f.__all == region and f.__scripts.OnEnter then return f end end
end
local function capital(s) return (s:gsub("^%l", string.upper)) end
local function tm(c) return plain(QF.money(c, "table")) end -- a hover's money, as m() in PriceUI
local SEC, PLUS, GOLD, WHITE_HEX = "c2bcb2", "5fe08f", "ffd100", "ffffff"

T("price check: the third tab; the start state; sends nothing", function()
  local bar = QF.panel.tabBar
  eq(bar.tabs.price.label.__text, "Price check", "key price, label Price check")
  eq(bar.tabs.price.__points[1][2], bar.tabs.explore, "the third tab, after Explore")
  eq(bar.tabs.market, nil, "no Market tab")
  local from, s0 = #calls, sent()
  click(tabOf("Price check"))
  eq(pc().__shown, true, "Price check shown")
  eq(QF.db.names[3842], "Green Iron Leggings", "the scan saved its name")
  eq(etitle(), "Is this price a good deal?", "names, no item: the start state")
  eq(pc().empty.hint.__text, "Price check > in Snipe's detail strip or on a Ledger row opens an item here too.")
  eq(pshown(pc().head), false, "no header without an item"); eq(pshown(pc().check), false, "no Check listings now")
  for i = from + 1, #calls do ok(not calls[i].name:find("^C_AuctionHouse%.") or calls[i].name == "C_AuctionHouse.SupportsCopperValues"
    or calls[i].name == "C_AuctionHouse.IsThrottledMessageSystemReady", "opening it called " .. calls[i].name) end
  eq(sent(), s0, "sends nothing")
end)

T("price check: the same value as the Ledger's Fair now and the tooltip", function()
  local key = "3842"
  local s0 = sent()
  QF.showPrice(QF.ui.ledgerItem("Green Iron Leggings"))
  local P = PS()
  eq(pc().__shown, true, "the tab is shown")
  eq(P.item.id, 3842); eq(P.item.sfx, "0", "a link key without a suffix")
  eq(P.f.v, (QF.market(key)), "Fair now's value")
  eq(pc().lookup.box.__text, "Green Iron Leggings", "the box: the name")
  for i = 1, 3 do eq(pc().lookup.boxes[i].__text, "", "price boxes empty") end
  eq(P.good, nil, "six listed by others: no Good buy up to (the one judge)"); eq(P.goodGate, "listed")
  eq(P.alone, 27900, "the price math alone on V 4g 00s"); eq(pshown(pc().fair.math), false, "goods: no price math line (V043 16)")
  eq(pchip(), "Nothing passes the rule")
  eq(hoverOf(pc().head.chip), "Nothing passes the rule\n" .. capital(QF.gateWords("listed", P.goodX, P.rule, "long")),
    "the chip's hover: its words, then the gate's long words")
  local tip = tooltip(GIL)
  ok(tip:find("Fair value=" .. QF.money(P.f.v, "table") .. " · " .. P.f.ev .. " evidence", 1, true), "the tooltip's fair value: " .. tip)
  ok(tip:find("Good buy up to=none: " .. QF.gateWords("listed", P.goodX, P.rule, "word"), 1, true), "the tooltip says the same: " .. tip)
  eq(plain(pc().head.rule.__text), "Green legs rule: at most 70%, 1g profit, Some evidence", "the saved search that returns it")
  QF.showPrice({ name = "Green Iron Leggings", link = GIL, key = key, quality = 4 })
  eq(PS().f.v, (QF.market(key)), "a link whose quality differs: the same value")
  eq(pc().head.line.__text, "Resale 4g 00s: no good buy: too many copies.")
  eq(plain(pc().head.meta.__text), "Req. 25", "no slot in the mock: goods, its required level")
  eq(sent(), s0, "sends nothing")
end)

T("price check: empty states", function()
  local db, P = QF.db, PS()
  local item, last, snap, names, h = P.item, db.lastScan, db.snap, db.names, db.h
  P.item = nil
  db.lastScan, db.snap, db.names, db.h = 0, {}, {}, { F = {}, G = {} }
  QF.fire(QF.onLog, {})
  eq(etitle(), "No scan yet", "a fresh install")
  eq(hoverOf(pc().check), "", "no item: no Check listings now hover")
  ok(pc().empty.body.__text:find("press Scan", 1, true), "what to do")
  eq(pc().empty.hint.__text, "Nothing is sent until you press Scan.")
  db.lastScan = W.time -- the first scan running, or cut short (Scan.lua sets lastScan when it starts)
  QF.fire(QF.onLog, {})
  eq(etitle(), "No scan yet", "no scan has finished yet")
  db.lastScan, db.h = last, h
  QF.fire(QF.onLog, {})
  eq(etitle(), "Your last scan is over 3 days old", "scanned before, no snapshot, no names")
  db.snap = snap
  QF.fire(QF.onLog, {})
  eq(etitle(), "Type an item from your scans", "a fresh snapshot, no names yet")
  ok(pc().empty.body.__text:find("Item names are saved by each scan from now on", 1, true))
  db.names = names
  penter("xyz")
  eq(etitle(), 'No item called "xyz" in your scans', "a name not found")
  eq(pc().lookup.box.__text, "xyz", "the text stays")
  ptype("Green Iron Leggings")
  penter()
  eq(PS().item.id, 3842, "a whole saved name")
  eq(pshown(pc().empty), false)
  P.item = item
end)

T("price check: refreshes create no frames, font strings or textures", function()
  local n = created()
  for _ = 1, 4 do
    QF.showPrice(QF.ui.ledgerItem("Green Iron Leggings"))
    ptype("gre"); ptype("Green Iron Leggings"); penter()
    pprice("1", "00", "00", true)
    penter("zzz")
    QF.fire(QF.onScanDone); QF.fire(QF.onLog, {}); QF.fire(QF.onTarget)
    runTickers()
  end
  QF.showPrice({ key = "p:1234", name = "Some Pet" })
  eq(PS().item.pet, true); eq(pc().check.__enabled, false, "a pet: Check listings now disabled")
  eq(hoverOf(pc().check), "Check listings now\nPets can't be checked from here: search them in Blizzard's Buy tab.")
  eq(pshown(pc().lookup.sfx), false, "goods: no suffix button")
  eq(created(), n, "nothing created")
end)

-- The Plate fixture records no sales, suffix classes or supply days, so nothing in it passes the one judge's market
-- gates. Price check's own tests here (Good buy up to, arming, the rule) read judgeable facts for every key: a sale at
-- its resale, Some evidence behind it, a good suffix, one copy listed, a known market. The fair value, its evidence
-- words and every other number are the fixture's; one_judge_price checks the gates themselves.
local realFair, realSupply, realReady = QF.fair, QF.supplyOf, QF.marketReady
local function judgeable(on)
  if not on then QF.fair, QF.supplyOf, QF.marketReady = realFair, realSupply, realReady; return end
  QF.fair = function(...)
    local f = realFair(...)
    local j = f.j
    if j then j.rEv, j.newest, j.cls, j.copies, j.yoursBad = "Some", j.r, "good", 1, false end
    return f
  end
  QF.supplyOf = function() return { known = true }, {} end
  QF.marketReady = function() return true end
end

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
  eq(s, " \nQuickFlips\nFair value=4g 28s · Some evidence\nResale=4g 00s · newest sale 4g 00s\n"
    .. "Sells=1 sale seen (14 days)\nGood buy up to=none: no recent scan\n"
    .. "You=bought 1g 50s 00c · sold " .. QF.money(QF.ledger().flips[1].ask or net, "exact"),
    "no trend, no Based on, no listings line without a fresh scan; your sale at its asked price is a sale sample; 1 sale sets V, not R")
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
  eq(replays, built + 1, "one rebuild for the new log entry (a tab refresh or tooltip), none per tooltip")
  local pts = Core.decode(QF.db.h.F["3842"]) -- 6 vanished near expiry, none early: sell-through 13%
  for _, p in ipairs(pts) do p.early, p.late = 0, 0 end
  pts[#pts].late = 6
  QF.db.h.F["3842"] = Core.encode(pts)
  local colors
  s, colors = tooltip(GIL)
  ok(s:find("Risky: only 13% of its listings sold, over 6 scans", 1, true), "the Risky line: " .. s)
  local c = colors["Risky: only 13% of its listings sold, over 6 scans"]
  eq(c[1] .. "," .. c[2] .. "," .. c[3], "1,0.54,0.48", "in the minus colour")
  QF.showPrice(QF.ui.ledgerItem("Green Iron Leggings"))
  eq(pc().head.risky.__shown, true, "Risky in Price check's header")
  eq(hoverOf(pc().head.risky), "Risky\nListings sold | 13%\nScans | 6", "its reason on hover")
  -- the sell-through is in Good buy up to: at 13%, 3 posts, so 2 lost deposits of 1s, where 50% would lose 1
  local rule, mp = PS().search, PS().search.minProfit
  rule.minProfit = 20000
  judgeable(true); QF.db.snap = snap -- a known market: this test is the deposits
  penter()
  eq(PS().f.v, 43300, "the scan counts too"); eq(PS().f.rTerm, "next", "1 sale (4g) sets no cap: the next copy 4g 10s - 1s")
  eq(PS().good, 18600, "the resale 4g 09s: 38,855 kept after the cut - 200 lost - 2g profit, to the silver")
  judgeable(false)
  rule.minProfit = mp
  QF.db.h.F["3842"], L.replay, QF.db.snap = saved, replay, snap
  QF.fairChanged()
end)

T("tooltip and Price check: a losing item is a TRAP by median ROI; Your flips red; Open lots counts and ages the oldest", function()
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
  QF.showPrice(QF.ui.ledgerItem("Losing Blade"))
  local H = pc().head
  eq(H.risky.__shown, true, "Risky in Price check's header")
  eq(hoverOf(H.risky), "Risky\nFlips that lost money | 2 of 2", "its reason on hover")
  local last = QF.ledger().byName["Losing Blade"].flips[2]
  eq(plain(pc().listed.history.__text), "Your history: 2 finished flips of it, -2g 00s in total; last sold for "
    .. plain(QF.money(last.ask or last.net, "exact")) .. " (" .. os.date("%b %d", last.sellT) .. ").")
  QF.logEvent({ e = "sold", name = "Losing Blade", amt = 5000 }) -- farmed: no buy, so no profit
  QF.showPrice(QF.ui.ledgerItem("Losing Blade"))
  ok(plain(pc().listed.history.__text):find("^Your history: 2 finished flips of it, %-2g 00s in total"), "a farmed sale is not a flip")
  QF.showPrice(QF.ui.ledgerItem("Green Iron Leggings"))
  eq(H.risky.__shown, false, "no trap: no badge")
  table.remove(QF.db.log)
  QF.fire(QF.onLog, {})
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
  click(tabOf("Price check")) -- Price check shown with an item: its listeners and ticker send nothing either
  QF.showPrice(QF.ui.ledgerItem("Green Iron Leggings"))
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3842, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  fire("ITEM_SEARCH_RESULTS_ADDED", { itemID = 3842, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  QF.fire(QF.onTarget); runTickers()
  for _, fn in ipairs(QF.ui.onTick) do fn() end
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

T("price check floating (AH closed): it renders; nothing is sent", function()
  slash("ledger")
  eq(panel.__shown, true, "the panel floats")
  click(tabOf("Price check"))
  eq(pc().__shown, true, "Price check works floating")
  local s0 = sent()
  QF.showPrice(QF.ui.ledgerItem("Green Iron Leggings"))
  eq(pshown(pc().head), true, "everything from saved data shows")
  eq(pc().check.__enabled, false, "Check listings now disabled")
  eq(hoverOf(pc().check), "Check listings now\nOpen the Auction House")
  eq(pshown(pc().buyLink), false, "no Buy it in Snipe >")
  eq(pc().status.__text, "Open the Auction House to check live listings.")
  ptype("gre"); penter("Green Iron Leggings"); pprice("1", "00", "00", true)
  eq(sent(), s0, "nothing sent")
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
  -- the fixture records no sales, so no row stars (gate evidence): every row judged against a resale, by star or gate
  for i, d in ipairs(QF.snipe.rows) do if d.v.rank <= 3 then t[d.row.key] = { star = d.v.star or d.v.gate, pos = i, d = d } end end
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
      x.star == "full" and "full star" or ("gate " .. x.star), x.d.name, x.d.row.min, x.row, page, x.press, x.pos))
    if x.press > 1 then past = past + 1 end
  end
  local l = r.first[LOFTY_KEY]
  print(("  Lofty Legguards of the Defender: browse row %d, page %d, press %d, position %d, %s"):format(l.row,
    math.floor((l.row - 1) / (r.P or 1)) + 1, l.press, l.pos, l.star))
  print(("  %d deal(s) past page 1"):format(past))
  print(("  priced %d of %d suffix-matching rows (%.1f%%)"):format(r.final.priced, r.final.match, r.final.priced * 100 / r.final.match))
  return past
end

-- The Lofty numbers on the row as judged, drawn and hovered. The replay's scan lists no other "of the Defender" leg
-- near it and none of its own (the injected listing came after the scan), and every plate suffix lists at 1.00: the
-- other suffixes of it and its similar legs, scaled, are its value (Sell spec 23); the fixture has no suffix classes, so gate unknown.
local STALE_GOOD = "none: no good suffix" -- Lofty by its bare item id, the default rule: no suffix (267)
local function assertLofty(label, reqKnown)
  local d = QF.snipe.byKey[LOFTY_KEY]
  ok(d and not d.left, label .. ": Lofty listed")
  local f, v = d.f, d.v
  eq(f.v, 56100, label .. " fair value"); eq(f.layer, "other"); eq(f.nsim, 0); eq(f.w, 0); eq(f.ev, "Thin"); eq(f.vary, nil)
  eq(f.factor, 1)
  eq(v.pct, 48); eq(v.band, "Very low"); eq(v.profit, 23792, label .. " profit, one lost 8 h deposit of 2534")
  eq(v.star, nil, label .. " no star: no suffix class data in the fixture"); eq(v.gate, "unknown"); eq(v.rank, 3)
  local r = lineOf(d)
  eq(r.item, d)
  eq(r.cells[2].__text .. " " .. r.cells[3].__text .. " " .. r.vchip.label.__text .. " " .. r.cells[5].__text,
    "2g 69s 69c 5g 61s 48% |cff5fe08f+2g 37s|r", label .. " cells")
  eq(r.meta.__text, "Legs · " .. (reqKnown and "Req. 50 · " or "") .. "Too little suffix data", label .. " meta line: the gate's word")
  local tip = rowTooltip(r)
  eq(tip["Fair value"], "5g 61s · Thin evidence", label .. " tooltip: the row's fair value")
  eq(tip["Based on"], nil, "retired: the detail strip names the sources")
  eq(tip["Listed"], "none of the Defender at your last scan (3 all suffixes)"); eq(tip["Your posts"], "none yet")
  eq(tip["Mostly"], "other suffixes, scaled to the Defender", label .. " tooltip: what drove it")
  eq(tip["Good buy up to"], "none: too little suffix data", label .. " the row's gate, as the row says")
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
    eq(girdle and girdle.v.rank, 3, "priced by its similar Champion girdle"); eq(girdle.v.star, nil)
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
  local n, full = 0, 0
  for _, s in pairs(ref.final.stars) do n = n + 1; if s.star == "full" then full = full + 1 end end
  eq(full, 0, "no ★: the fixture records no sale and no suffix class")
  eq(n, 24, "every priced row judged against its resale, each with its gate")
  ok(girdle, "the girdle checked")
  local expect = { [500] = { 1, 0 }, [250] = { 2, 3 }, [100] = { 3, 11 } }
  for _, P in ipairs({ 500, 250, 100 }) do
    local r = replay(P, "P = " .. P, function() assertLofty("P = " .. P, true) end)
    r.P = P
    eq(r.pages, expect[P][1], "P = " .. P .. " pages"); eq(r.presses, r.pages + 1, "a press per page, then the next search")
    eq(keys(r.final.stars), want, "P = " .. P .. ": every ★/☆ of the one-page judgement, none lost to paging")
    local l = r.first[LOFTY_KEY]
    eq(l.row, 63, "Lofty is browse row 63"); eq(l.press, 1); eq(l.star, "unknown")
    eq(report("P = " .. P .. " (warm)", r), expect[P][2], "rows judged against a resale first seen past page 1")
  end
  -- the chat line: a look after one that never saw it
  QF.snipe.prev.Plate = {}
  local from = #W.printed
  replay(100000, "chat")
  local line
  for i = from + 1, #W.printed do if W.printed[i]:find("[Lofty Legguards of the Defender]", 1, true) then line = W.printed[i] end end
  eq(line, nil, "no star: no chat line")
  eq(#violations, 0, table.concat(violations, "; "))
  restoreWorld()
end)

-- Price check on the Plate replay (docs/V2_PHASE4_SPEC.md 6.5, 18.2): Lofty Legguards of the Defender, 2g 69s 69c ----
local LOFTY = 14928
local LOFTY_IK = { itemID = LOFTY, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
local PLAIN = 99100 -- a pair of plate boots listed without a suffix (added for these tests; another slot, so no similar item of Lofty)
local pcSaved, LOFTY_D -- the Plate world's saved tables; Lofty's Snipe row entry from the replay
local function resultLink(id, bonus, name) -- an item search result's link: one bonus (the suffix part "b<bonus>")
  local f = { id, "", "", "", "", "", "", "", "", "", "", "", bonus and 1 or "", bonus }
  return "|cnIQ2:|Hitem:" .. table.concat(f, ":") .. "|h[" .. name .. "]|h|r"
end
local aid = 9000
local function res(id, sfx, price, mine, bonus) -- an other seller's listing of id with suffix name sfx (nil: none)
  aid = aid + 1
  local b = bonus or (sfx and SFX_ID[sfx])
  return { auctionID = aid, buyoutAmount = price, quantity = 1, itemLink = resultLink(id, b, "x"), timeLeft = 2, sx = sfx and SFX_ID[sfx] or 0,
    itemKey = { itemID = id, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 }, containsOwnerItem = mine or false,
    containsAccountItem = false }
end
local function answer(list, id) -- the server's listings of the item answer the item search Snipe waits on (Data, Sniper,
  advance(1)                    -- then Sell's handler and S.onLive); none waiting: the generic key, as Blizzard's Sell tab asks
  W.search = list
  local k = QF.snipe.itemKey and W.lastKey -- the key sent: the answer echoes it and onItem pairs it by its key string
  if not (k and k.itemID == (id or LOFTY)) then
    k = { itemID = id or LOFTY, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
    W.asked[keyStr(k)] = W.asked[keyStr(k)] or "sell"
  end
  fire("ITEM_SEARCH_RESULTS_UPDATED", k)
end
local function clearLive()
  QF.pruneLive(function() return false end)
  QF.sell.liveItem[LOFTY], QF.sell.liveItem[PLAIN] = nil, nil
  QF.fairChanged()
end
local function tipsOf(parent) -- every hover of parent's children, hoverOf's text each
  local t = {}
  for _, f in ipairs(frames) do
    if f.__parent == parent and f.__scripts.OnEnter then t[#t + 1] = hoverOf(f) end
  end
  return table.concat(t, "\n")
end
local function rowOf(list, sfx) for i, r in ipairs(list) do if r.sfx == sfx then return i end end end
local function clickMenu(sfx) -- the suffix menu's row for sfx, scrolled into view
  local SM = pc().sfxMenu
  if not SM.__shown then click(pc().lookup.sfx) end
  SM.offset = rowOf(PS().sm, sfx) - 1
  SM.refresh()
  for _, r in ipairs(SM.rows) do if r.__shown and r.item and r.item.sfx == sfx then return click(r) end end
  error("no menu row for " .. sfx)
end
local function gold(fs) local c = fs.__tc; return c and c[1] == 1 and c[3] == 0 end
T("price check: the same value as Snipe's row (the Lofty replay)", function()
  replayWorld("req", false)
  judgeable(true)
  pcSaved = { names = QF.db.names, scanAt = QF.db.scanAt.F }
  QF.db.names = {}
  for _, it in ipairs(FX.items) do QF.db.names[it.id] = it.name end -- as a scan saves them
  replay(100000, "price check", function() LOFTY_D = QF.snipe.byKey[LOFTY_KEY] end)
  local d = LOFTY_D
  click(tabOf("Price check"))
  local s0 = sent()
  QF.showPrice(d)
  local P = PS()
  eq(P.f, d.f, "the row's own fair value table"); eq(P.f.v, 56100); eq(P.f.ev, "Thin")
  eq(QF.fairSources(P.f), QF.fairSources(d.f))
  eq(P.item.sfx, "of the Defender", "the row's suffix"); eq(pc().lookup.box.__text, "Lofty Legguards of the Defender")
  local bx = pc().lookup.boxes
  eq(bx[1].__text .. "/" .. bx[2].__text .. "/" .. bx[3].__text, "2/69/69", "the row's price in the boxes")
  eq(pchip(), "48% · Very low"); eq(pc().head.good.__text, "Good buy up to 3g 92s")
  eq(pc().head.line.__text, "Good buy: |cff5fe08f+2g 37s|r at resale 5g 61s.", "the profit through ui.signed")
  ok(pc().head.rule.__text:find("^Plate rule:"), "the row's search: " .. pc().head.rule.__text)
  eq(hoverOf(over(pc().head.rule)), "Rule | Plate\nThis row's search.", "its tooltip")
  eq((tipRows(over(pc().head.rule))[2] or {}).lc, SEC, "its tooltip: the note grey")
  eq(PS().v, d.v, "the row's verdict")
  -- one suffix (docs/V043_SPEC.md 1): Resale, the judge's evidence (judgeable reads Some), what set it; no ruler
  eq(pc().fair.lbl.__text, "Resale"); eq(pc().fair.value.__text, "5g 61s"); eq(pc().fair.ev.__text, "Some evidence")
  eq(pc().fair.src.__text, "estimate: borrowed, no Defender data on this item", "no Defender listed or sold: all borrowed")
  eq(pc().fair.value.__tc[1], (QF.ui.rgb("c2bcb2")), "a borrowed value in grey")
  eq(pshown(pc().fair.ruler), false, "one suffix: no ruler")
  local t0 = W.time
  W.time = W.time + 6 * 3600 -- the clock on 6 h, and a newer look at the Defender written without S.onLive
  QF.recordLive(LOFTY, "of the Defender", { 30000 }, 1)
  QF.showPrice(d)
  eq(PS().f, d.f, "no answer or scan since: still the row's numbers"); eq(PS().f.v, d.f.v)
  QF.fire(QF.sell.onLive, LOFTY_IK)
  ok(PS().f ~= d.f, "the answer: computed again"); eq(PS().f.key and PS().f.key.n, 1, "with the live key")
  W.time = t0
  clearLive()
  eq(sent(), s0, "sends nothing")
end)

T("price check: suggestions from saved names; Enter with a full name; Enter only; sends nothing", function()
  local s0 = sent()
  QF.fire(QF.onLog, {}) -- the names list is built again
  pprice("", "", "")
  ptype("loft")
  local SG = pc().suggest
  eq(SG.__shown, true, "suggestions after 2 letters")
  local function row(name) for _, r in ipairs(SG.rows) do if r.__shown and plain(r.name.__text) == name then return r end end end
  ok(row("Lofty Legguards"), "Lofty Legguards offered")
  eq(row("Lofty Legguards").cells[2].__text, "Legs · Req. 50 · ×3", "its slot, required level and listings at the scan")
  ptype("lofty legguards of the d")
  eq(SG.__shown, true); eq(plain(SG.rows[1].name.__text), "Lofty Legguards", "again on the text before its last ' of '")
  ptype("l")
  eq(SG.__shown, false, "under 2 characters: none")
  ptype("loft", false)
  eq(SG.__shown, false, "a change that is not typing shows nothing")
  penter("Lofty Legguards of the Defender")
  eq(SG.__shown, false)
  eq(PS().item.id, LOFTY); eq(PS().item.sfx, "of the Defender", "a saved name and a known suffix"); eq(PS().item.entry, nil)
  ok(pchip():find("^Good buy up to"), "no price yet")
  local chip, v = pchip(), PS().v
  pprice("2", "69", "69")
  eq(pchip(), chip, "typing a price changes nothing"); eq(PS().v, v)
  pprice("2", "69", "69", true)
  eq(pchip(), "48% · Very low", "Enter checks it"); eq(PS().item.price, 26969)
  eq(PS().f.v, 56100, "the same value as the row")
  penter("lofty legguards OF THE DEFENDER")
  eq(PS().item.sfx, "of the Defender", "any case")
  penter("Lofty")
  eq(PS().item.base, "Lofty Helm", "else the first suggestion (tier 2, A-Z)"); eq(PS().item.sfx, "?")
  QF.db.names[99950] = "Lofty Legguards" -- a name two itemIDs share
  QF.fire(QF.onLog, {})
  penter("Lofty Legguards")
  eq(PS().item.id, LOFTY, "the lower itemID")
  QF.db.names[99950] = nil
  QF.fire(QF.onLog, {})
  eq(sent(), s0, "sends nothing"); eq(#violations, 0, table.concat(violations, "; "))
end)

T("price check: the 5 ms limit", function()
  local names = QF.db.names
  QF.db.names = {}
  for i = 1, 600 do QF.db.names[900000 + i] = "Lo Thing " .. i end
  QF.fire(QF.onLog, {})
  local real, t = G.debugprofilestop, 0
  G.debugprofilestop = function() t = t + 6; return t end -- 6 ms a call: the first look at the clock stops the pass
  ptype("lo")
  G.debugprofilestop = real
  local sg = PS().sg
  eq(#sg, 8, "7 matches and the note"); eq(sg[8].msg, "Keep typing to narrow it")
  eq(plain(pc().suggest.rows[8].name.__text), "Keep typing to narrow it")
  ptype("lo")
  eq(PS().sg[8].msg, "+593 more: keep typing", "with time: all 600 looked at")
  QF.db.names = names
  QF.fire(QF.onLog, {})
end)

T("price check: has suffixes comes from the item's keys", function()
  -- a pair of plate boots listed only without a suffix (another slot: not a similar item of Lofty)
  CLASS[PLAIN], SUB[PLAIN], INV[PLAIN] = 4, 4, 8
  W.items[PLAIN] = { name = "Plain Boots", vendor = 1000, ilvl = 35, req = 30 }
  QF.db.items[PLAIN] = Core.itemEncode({ class = 4, sub = 4, inv = 8, q = 2, req = 30, ilvl = 35, lvl = 30, vendor = 1000 })
  QF.loadItems()
  QF.db.snap.F.i[tostring(PLAIN)] = Core.snapEncode({ ["0"] = { 50000 * 4 + 2, 50000 * 4 + 2, 52000 * 4 + 2 } })
  QF.db.names[PLAIN] = "Plain Boots"
  QF.fairChanged()
  QF.fire(QF.onLog, {})
  local n = created()
  pprice("", "", "")
  penter("Lofty Legguards")
  eq(PS().item.sfx, "?", "an item with suffixes: Any suffix"); eq(pc().lookup.sfx.__text, "Any suffix")
  eq(pc().sfxMenu.__shown, true, "the suffix menu opens by itself")
  local sm = PS().sm
  eq(sm[1].label .. " | " .. sm[1].meta, "Any suffix | priced on its other suffixes")
  eq(sm[2].label .. " | " .. sm[2].meta, "of Magic | 1 listed from 6g 21s", "its listed suffixes, most sold, most listed, then A-Z")
  eq(sm[3].label, "of the Beast"); eq(sm[4].label, "of the Champion")
  eq(sm[5].sfx, nil, "a divider"); eq(sm[5].label, "Other suffixes of this type")
  ok(rowOf(sm, "of the Defender") > 5, "the type's other suffixes after it")
  eq(pc().head.line.__text, "Fair value 5g 61s for any suffix: pick one.")
  penter("Plain Boots")
  eq(PS().item.sfx, "0", "only keys without a suffix: No suffix"); eq(pc().lookup.sfx.__text, "No suffix")
  eq(rowList(tipRows(pc().lookup.sfx), 1, 1), "Suffix | No suffix", "its hover in words, not 0")
  eq(pc().lookup.sfx.__enabled, true, "the menu can still be opened"); eq(pc().sfxMenu.__shown, false, "not by itself")
  click(pc().lookup.sfx)
  eq(pc().sfxMenu.__shown, true)
  sm = PS().sm
  eq(sm[2].label .. " | " .. sm[2].meta, "No suffix | 3 listed from 5g 00s"); eq(sm[3].label, "Other suffixes of this type")
  ok(rowOf(sm, "of the Defender"), "the plate suffixes under the divider")
  click(pc().lookup.sfx)
  eq(pc().sfxMenu.__shown, false, "a second click closes it")
  eq(created(), n, "the popups were built once")
end)

T("price check: edits from a Snipe entry", function()
  local d = LOFTY_D
  QF.showPrice(d)
  pprice("3", "00", "00", true)
  eq(PS().v.pct, 53, "the typed price, not the row's"); eq(PS().item.entry, d, "a price edit keeps the entry")
  ok(PS().f ~= d.f, "and computes its fair value again at the new price")
  eq(PS().search, d.search, "and its search"); eq(PS().c.simX, QF.db.opt.sim)
  clickMenu("of the Knight")
  eq(PS().item.entry, nil, "a suffix pick drops the entry"); eq(PS().item.sfx, "of the Knight")
  eq(pc().lookup.box.__text, "Lofty Legguards of the Knight"); eq(PS().c.simX, QF.db.opt.sim)
  eq(PS().search.name, "Plate", "the rule from QF.searchesFor (Knight is a Plate suffix)")
  eq(pc().sfxMenu.__shown, false)
end)

T("price check: a Snipe entry keeps its search's level window", function()
  PLATE.sim = 5
  local d
  replay(100000, "price check sim 5", function() d = QF.snipe.byKey[LOFTY_KEY] end)
  click(tabOf("Price check"))
  eq(d.f.range, "req. 45-55", "the row's window")
  QF.showPrice(d)
  eq(PS().c.simX, 5); eq(PS().f.range, d.f.range)
  pprice("3", "00", "00", true)
  eq(PS().f.range, "req. 45-55", "computed again in the row's window")
  ok(pc().listed.rightHead.__text:find("req. 45-55", 1, true), "the similar items' window: " .. pc().listed.rightHead.__text)
  PLATE.sim = nil
end)

T("price check: the rule: the row's search, the first matching search, else the default rule", function()
  local searches, opt = QF.db.searches, QF.db.opt
  pprice("2", "69", "69")
  penter("Lofty Legguards of the Defender")
  eq(PS().search.name, "Plate"); eq(PS().good, 39200); eq(pc().head.good.__text, "Good buy up to 3g 92s")
  eq(plain(pc().head.rule.__text), "Plate rule: at most 70%, 1g profit, Some evidence")
  eq(hoverOf(over(pc().head.rule)), "Rule | Plate\nAlso matching | none\nDefault at most | 70% of resale\nDefault min profit | 1g\n"
    .. "The first of your saved searches whose filters would return this item judges it.", "no other search")
  QF.db.searches = { MAIL_LEGS }
  penter()
  eq(plain(pc().head.rule.__text), "Default rule: at most 70%, 1g profit, Some evidence", "no search returns it")
  eq(PS().good, 39200); eq(pc().head.good.__text, "Good buy up to 3g 92s", "the default rule (70% at install)")
  W.tipOwner = G.UIParent
  eq(tipLines(LOFTY)["Good buy up to"], "3g 92s", "the tooltip's: the same number")
  opt.defaultMaxPct = 0.6
  penter()
  eq(hoverOf(over(pc().head.rule)), "Rule | Default\nAt most | 60% of resale\nMin profit | 1g\n"
    .. "None of your saved searches would return this item.", "the rule tooltip follows /qf opt defaultMaxPct")
  eq(PS().good, 33600, "it follows /qf opt defaultMaxPct"); eq(tipLines(LOFTY)["Good buy up to"], "3g 36s", "as the tooltip does")
  opt.defaultMaxPct = 0.7
  opt.defaultMinProfit = 30000
  penter()
  eq(PS().good, 20700, "the profit binds: 53295 - the 2534 lost deposit - 30000"); eq(tipLines(LOFTY)["Good buy up to"], "2g 07s")
  opt.defaultMinProfit = 10000
  eq(plain(pc().head.rule.__text):sub(1, 25), "Default rule: at most 70%")
  QF.db.searches = searches
  penter("Lofty Legguards of Magic")
  eq(PS().isDefault, true, "Plate lists no of Magic"); ok(plain(pc().head.rule.__text):find("^Default rule:"))
  local twin, twin2 = {}, {}
  for k, v in pairs(PLATE) do twin[k], twin2[k] = v, v end
  twin.name, twin2.name = "Plate twin", "Plate twin 2"
  QF.db.searches = { MAIL_LEGS, PLATE, twin, twin2 }
  opt.defaultMaxPct = 0.6 -- the default rule's own numbers, not the search's (70%)
  penter("Lofty Legguards of the Defender")
  eq(PS().search.name, "Plate", "the first in saved order")
  local rows = tipRows(over(pc().head.rule))
  opt.defaultMaxPct = 0.7
  eq(rowsText(rows), "Rule | Plate\nAlso matching\nPlate twin, Plate twin 2\nDefault at most | 60% of resale\nDefault min profit | 1g\n \n"
    .. "The first of your saved searches whose filters would return this item judges it.", "the rest in its tooltip")
  eq(rows[1].rc .. " " .. rows[2].lc .. " " .. rows[3].lc .. " " .. rows[7].lc, WHITE_HEX .. " " .. GOLD .. " " .. WHITE_HEX .. " " .. SEC,
    "the name white, a gold header, the names white, the note grey")
  QF.db.searches = { PLATE }
  penter("Lofty Legguards of the Defender")
  ok(rowsText(tipRows(over(pc().head.rule))):find("\nAlso matching | none\n", 1, true), "the twins went with their page: "
    .. rowsText(tipRows(over(pc().head.rule))))
  QF.db.searches = {}
  penter()
  eq(PS().isDefault, true); ok(plain(pc().head.rule.__text):find("^Default rule:"), "no saved searches")
  local it = { class = 4, sub = 4, inv = 7, q = 2, req = 50, ilvl = 55 }
  QF.db.searches = { PLATE }
  eq(#QF.searchesFor(it), 0, "Any suffix (no sfx): a suffix-listed search never matches")
  it.sfx = "of the Defender"
  eq(#QF.searchesFor(it), 1)
  it.q = 1
  eq(#QF.searchesFor(it), 0, "a quality the search does not send")
  it.q, it.req = 2, 61
  eq(#QF.searchesFor(it), 0, "over its levels")
  it.req = 50
  local open = {}
  for k, v in pairs(PLATE) do open[k] = v end
  open.suffixes, open.text, it.sfx = {}, "lofty", nil
  QF.db.searches = { open }
  eq(#QF.searchesFor(it), 1, "an unknown name passes a text filter")
  it.name = "Templar Legplates"
  eq(#QF.searchesFor(it), 0, "a known name that lacks it does not")
  open.text, open.ilvlMin, it.name = "", 56, nil
  eq(#QF.searchesFor(it), 0, "under the item level range")
  -- through Price check: the listing's name reaches Name has
  open.text, open.ilvlMin = "templar", 0
  penter("Lofty Legguards of the Defender")
  eq(PS().isDefault, true, "Name has templar: not Lofty Legguards of the Defender")
  open.text = "lofty"
  penter()
  eq(PS().search, open, "Name has lofty finds it")
  -- a Snipe entry: its row's search and its row's facts, whatever matches first
  QF.db.searches = { twin, PLATE }
  QF.showPrice(LOFTY_D)
  eq(PS().search, LOFTY_D.search, "the row's search, not the first match (Plate twin)")
  local d2 = {}
  for k, v in pairs(LOFTY_D) do d2[k] = v end
  d2.quality = 3
  QF.showPrice(d2)
  eq(PS().fx.q, 3, "the row's quality")
  QF.db.searches = searches
end)

-- The Price check tests built on an every-suffix answer: the Defender's suffix id not learned, so Check listings now
-- asks the cleared key the Sell tab's way (SendSellSearchQuery, ledger 282) and the answer holds every suffix.
local function everySuffix(fn)
  local id = SFX_ID["of the Defender"]
  QF.db.sfxId[id] = nil
  local fine, err = pcall(fn)
  QF.db.sfxId[id] = "of the Defender"
  if not fine then error(err, 0) end
end
T("price check: Check listings now is one item search on the suffix's exact key, only with the AH open and the throttle ready", function()
  clearLive()
  pprice("2", "69", "69")
  penter("Lofty Legguards of the Defender")
  local n = count("C_AuctionHouse.SendSearchQuery")
  eq(pc().check.__enabled, true)
  eq(hoverOf(pc().check), "Check listings now\nSends | 1 search\nSearches | of the Defender only\nBuy ready in Snipe up to | 2g 69s\n"
    .. "One item search; Buy is made ready for the cheapest copy at or under the price.")
  W.ready = false
  click(pc().check)
  eq(count("C_AuctionHouse.SendSearchQuery"), n, "busy: nothing sent")
  eq(PS().refused, "busy"); eq(pc().status.__text, "Busy: press again")
  W.ready = true
  click(pc().check)
  eq(count("C_AuctionHouse.SendSearchQuery"), n + 1, "one item search")
  local call = lastCall("C_AuctionHouse.SendSearchQuery")
  eq(Core.itemKeyString(call.args[1]), "14928:55:" .. SFX_ID["of the Defender"] .. ":0", "the exact ItemKey: item level and suffix id")
  eq(call.args[2][1].sortOrder, 4, "by buyout"); eq(PS().refused, nil)
  eq(pc().status.__text, "Checking...")
  eq(pc().check.__enabled, false, "a second click while it waits: disabled")
  eq(QF.ui.pages.price.__shown, true, "the tab stays")
  answer({ res(LOFTY, "of the Beast", 15000) }) -- the server holds a Beast only: the Defender's key answers nothing
  eq(pc().check.__enabled, true, "answered: enabled again")
  eq(pc().status.__text, "Checked: no listing of the Defender right now.")
  eq(pc().listed.title.__text, "Listed at your last scan", "an exact key's answer is not every suffix: Sell keeps none")
  -- the Defender listed: Buy is ready on it (0.4.1 asked SendSearchQuery(14928:0:0:0): Forever answered nothing)
  click(pc().check)
  answer({ res(LOFTY, "of the Beast", 15000), res(LOFTY, "of the Defender", 26000) })
  eq(QF.snipe.target and QF.snipe.target.buyout, 26000, "armed on the Defender")
  -- the exact answer is the Defender's newest look (docs/V043_SPEC.md 8): the page's value counts the listing, so the
  -- status says what it was judged on, as after an every-suffix answer
  eq(PS().f.key and PS().f.key.n, 1, "the fair value read again, with the answer's Defender"); eq(PS().f.key.scan, nil)
  eq(plain(pc().status.__text), "Checked: Buy is ready in Snipe at 2g 60s 00c: resale 5g 61s without it.")
  QF.snipe.target = nil
  -- Any suffix: the cleared key the Sell tab's way, every suffix in one answer
  local q0, s0 = count("C_AuctionHouse.SendSearchQuery"), count("C_AuctionHouse.SendSellSearchQuery")
  penter("Lofty Legguards")
  eq(pc().status.__text, "One search for every listing of this item (all suffixes); then Buy is ready in Snipe.")
  click(pc().check)
  eq(count("C_AuctionHouse.SendSearchQuery"), q0, "no SendSearchQuery"); eq(count("C_AuctionHouse.SendSellSearchQuery"), s0 + 1)
  eq(Core.itemKeyString(lastCall("C_AuctionHouse.SendSellSearchQuery").args[1]), "14928:0:0:0")
  answer({ res(LOFTY, "of the Beast", 15000), res(LOFTY, "of the Defender", 26000) })
  eq(pc().listed.note.__text, "checked just now: 2 listings, 2 suffixes", "Sell kept the every-suffix answer")
  clearLive()
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("price check: the answer repaints live and arms Snipe's Buy on your suffix only", function() everySuffix(function()
  clearLive()
  pprice("2", "69", "69")
  penter("Lofty Legguards of the Defender")
  -- a newer sale under the listing's resale: the status names V, the value it was judged on, not the resale
  local realFair = QF.fair
  QF.fair = function(hk, id, c, price, fx) -- the listing's judgement only; a copy, so no memo keeps it
    local f = realFair(hk, id, c, price, fx)
    if price ~= 31000 or not (f and f.j) then return f end
    local g, j = {}, {}
    for k, v in pairs(f) do g[k] = v end
    for k, v in pairs(f.j) do j[k] = v end
    j.newest, g.j = 48050, j
    return g
  end
  local fine, err = pcall(function()
    click(pc().check)
    answer({ res(LOFTY, "of the Beast", 30000), res(LOFTY, "of the Defender", 31000), res(LOFTY, "of Magic", 60000) })
    eq(plain(pc().status.__text), "Checked: 3 listings, 3 suffixes. Buy is ready in Snipe at 3g 10s 00c: resale 4g 80s without it.",
      "over the Good buy up to above (the page's fair value counts the listing): what it was judged on, V floored to silver")
  end)
  QF.fair = realFair
  if not fine then error(err, 0) end
  eq(QF.snipe.target and QF.snipe.target.buyout, 31000, "the Defender, not the cheaper Beast")
  eq(QF.snipe.opened.seen.n, 1, "only your suffix counted")
  local LS = pc().listed
  eq(LS.title.__text, "Listed now"); eq(LS.note.__text, "checked just now: 3 listings, 3 suffixes")
  eq(pc().facts.slots[1].val.__text, "1 by others: 3g 10s (checked just now)", "one suffix: its Listed row reads the answer")
  eq(pshown(LS.sfxRows[1]), false, "no suffix rows")
  eq(pshown(pc().buyLink), true, "Buy it in Snipe >")
  eq(PS().f.key and PS().f.key.n, 1, "the fair value read again, with the answer's Defender")
  local s0 = sent()
  click(pc().buyLink)
  eq(QF.ui.pages.snipe.__shown, true, "Snipe shown"); eq(sent(), s0, "sends nothing")
  eq(SB().detail.market.__text, "Price check >"); eq(SB().detail.fair.__shown, true, "its detail strip shows the entry")
  click(tabOf("Price check"))
  local t0 = W.time
  W.time = W.time + 121 -- Snipe's 120 s freshness: an old answer no longer arms
  runTickers()
  eq(pshown(pc().buyLink), false, "stale: no Buy it in Snipe >")
  ok(not pc().status.__text:find("Buy is ready", 1, true), "and no ready line: " .. pc().status.__text)
  W.time = t0
  runTickers()
  eq(pshown(pc().buyLink), true)
  QF.showPrice({ key = tostring(PLAIN), name = "Plain Boots" }) -- another item: the check was about Lofty
  eq(PS().item.id, PLAIN)
  eq(pshown(pc().buyLink), false, "no Buy it in Snipe > for another item")
  eq(pc().status.__text, "One search for its listings without a suffix; then Buy is ready in Snipe.", "no suffix: its exact key")
  -- checked here, then Snipe opens and arms its own row of another suffix: Price check neither shows Snipe's search as
  -- its own nor disarms that row
  local T0 = W.time
  local IDLE = "One search for its listings of Magic; then Buy is ready in Snipe."
  pprice("", "", "")
  penter("Lofty Legguards of Magic")
  click(pc().check)
  answer({ res(LOFTY, "of Magic", 60000) })
  eq(QF.snipe.target, nil, "over the Good buy up to: not armed")
  local n0 = #violations
  within("click", nil, QF.openDeal, LOFTY_D) -- a Snipe row click: the Defender
  eq(#violations, n0, table.concat(violations, "; "))
  eq(QF.snipe.status, "opening")
  eq(pc().status.__text, IDLE, "Snipe checks another row: not Checking...")
  advance(1); W.search = { res(LOFTY, "of the Defender", 35000) }
  fire("ITEM_SEARCH_RESULTS_UPDATED", LOFTY_D.row.itemKey) -- the row's own key
  eq(QF.snipe.target and QF.snipe.target.buyout, 35000, "Snipe's own row stays armed"); eq(QF.snipe.status, "target")
  eq(pshown(pc().buyLink), false); eq(pc().status.__text, IDLE)
  QF.snipe.target = nil
  pprice("2", "69", "69")
  penter("Lofty Legguards of the Defender")
  W.time = T0
end) end)

T("price check: a two-suffix answer is not a one-suffix answer; an answer that holds one suffix only", function() everySuffix(function()
  clearLive()
  answer({ res(LOFTY, "of the Beast", 15000), res(LOFTY, "of the Defender", 31000) })
  eq(pc().listed.note.__text, "checked just now: 2 listings, 2 suffixes", "no warning")
  clearLive()
  click(pc().check)
  answer({ res(LOFTY, "of the Beast", 15000) })
  local LS = pc().listed
  eq(LS.note.__text, "the answer held only of the Beast: the other suffixes are from your last scan")
  eq(LS.note.__tc[1], (QF.ui.rgb("e8b45a")), "in the warn colour")
  -- one suffix (docs/V043_SPEC.md 2, 3): the answer had none of the Defender; the others keep their last-scan prices
  eq(pc().facts.slots[1].val.__text, "none by others (checked just now)", "a newer every-suffix answer without it")
  ok(LS.others.__text:find("^3 listed across 3 other suffixes, from 1g 50s%. They are "), LS.others.__text)
  eq(QF.snipe.target, nil, "no Buy")
  eq(pc().status.__text, "Checked: only of the Beast came back. Search of the Defender in Blizzard's Buy tab.")
end) end)

T("price check: Any suffix arms nothing; no suffix comes back as No suffix", function()
  clearLive()
  pprice("", "", "")
  penter("Lofty Legguards")
  click(pc().check)
  -- Any suffix has no resale (the one judge: no suffix picked), so no Good buy up to and Buy arms nothing
  eq(PS().good, nil, "no Good buy up to for any suffix")
  eq(pc().head.line.__text, "Fair value 5g 61s for any suffix: pick one.")
  click(pc().check)
  eq(PS().deal.onlySfx, nil, "Any suffix: no suffix filter"); eq(PS().deal.row.min, 0, "nothing to arm up to")
  answer({ res(LOFTY, "of the Beast", 15000), res(LOFTY, "of the Defender", 31000) })
  eq(QF.snipe.target, nil, "nothing armed")
  eq(pc().status.__text, "Checked. Nothing at a price that passes your rule.")
  pprice("1", "50", "00", true)
  eq(PS().f.name, "?", "the real Data path: no suffix picked"); eq(PS().v.why, "nosfx"); eq(PS().v.rank, 4); eq(PS().v.star, nil)
  ok(pc().head.line.__text:find("for any suffix: pick one.$"), "with a price too, never too little data: " .. pc().head.line.__text)
  click(pc().check)
  eq(PS().deal.row.min, 0, "a typed price for any suffix arms nothing")
  answer({ res(LOFTY, "of the Beast", 15000) })
  eq(QF.snipe.target, nil)
  pprice("", "", "")
  clearLive()
  penter("Plain Boots")
  eq(PS().f.v, 50000, "its own three listings"); eq(PS().good, 34900, "70% of the resale 4g 99s 99c, whole silver")
  click(pc().check)
  eq(PS().deal.onlySfx, "0", "no suffix: only listings without one")
  answer({ res(PLAIN, nil, 20000, false, 99999), res(PLAIN, nil, 25000), res(PLAIN, nil, 49000), res(PLAIN, nil, 51000) }, PLAIN)
  eq(QF.snipe.target and QF.snipe.target.buyout, 25000, "a part with no name is never no suffix")
  QF.showPrice(QF.snipe.opened)
  eq(PS().item.sfx, "0", "back as No suffix, not Any suffix"); eq(pc().lookup.sfx.__text, "No suffix")
  QF.snipe.target = nil
  clearLive()
end)

T("price check: a typed price over Good buy up to never arms above it", function() everySuffix(function()
  clearLive()
  penter("Lofty Legguards of the Defender")
  pprice("8", "00", "00", true)
  eq(pchip(), "143% · High"); eq(pc().head.line.__text, "Not a deal: over your 70% limit.")
  click(pc().check)
  eq(PS().deal.row.min, 39200, "never above Good buy up to")
  answer({ res(LOFTY, "of the Defender", 70000) })
  eq(QF.snipe.target, nil)
  eq(pc().status.__text, "Checked: the cheapest of the Defender is 7g 00s, over 3g 92s, so Buy is not armed.")
  clearLive()
  pprice("3", "00", "00", true)
  click(pc().check)
  eq(PS().deal.row.min, 30000, "the typed price, under Good buy up to")
  answer({ res(LOFTY, "of the Defender", 35000) })
  eq(QF.snipe.target and QF.snipe.target.buyout, 35000, "over the typed price, but it still passes the rule")
  QF.snipe.target = nil
  clearLive()
end) end)

T("price check: how much it moves, how fast it sells, crowding", function()
  clearLive()
  pprice("2", "69", "69")
  local T0 = 20782 * 86400 + 20 * 3600
  QF.db.scanAt.F = { [20782] = T0, [20783] = T0 + 3 * 3600 }
  penter("Lofty Legguards") -- the bars, note and trend: Any suffix (one suffix has its own facts, docs/V043_SPEC.md 2)
  local MV, SP, FX = pc().moves, pc().sells, pc().facts
  eq(pshown(MV), true); eq(pshown(FX), false, "no suffix facts for Any suffix")
  eq(MV.note.__text, "all suffixes · 3 h apart")
  QF.db.scanAt.F = {}
  penter()
  eq(MV.note.__text, "all suffixes · 2 scan days")
  eq(MV.bars[1].label.__text, os.date("%b %d", 20782 * 86400 + 43200), "a day with no saved time: its date")
  eq(MV.bars[2].label.__text, os.date("%b %d", 20783 * 86400 + 43200))
  local function x0(b) local p = b.bar.__points; return p[#p][4] end
  eq(x0(MV.bars[1]) .. "-" .. MV.bars[1].bar.__w, "0-128", "the first bar: 24500 to 62100 on 24500..64500")
  eq(x0(MV.bars[2]) .. "-" .. MV.bars[2].bar.__w, "128-8")
  eq(MV.bars[1].range.__text, "2g 45s - 6g 21s")
  eq(MV.text.__text, "Pick a suffix to see how its price moves.")
  eq(MV.trend.__shown, false, "2 scan days: no trend line")
  eq(SP.pace.__text, "Not seen yet: sales show after two scans a few hours apart, and your own from the mail.")
  eq(SP.crowd.__text, "Crowding: 3 listed by others (all suffixes); usual needs 3 scan days.")
  eq(PS().f.all, 3, "the tooltip's (3 all suffixes)")
  -- the Defender: MV and SP hidden, its crowding in FX's Competing slot 2
  local function slots()
    local t = {}
    for _, s in ipairs(FX.slots) do if pshown(s.val) then t[#t + 1] = s.lbl.__text .. "|" .. plain(s.val.__text) end end
    return t
  end
  penter("Lofty Legguards of the Defender")
  eq(pshown(MV), false); eq(pshown(SP), false); eq(pshown(FX), true)
  local hist = QF.db.h.F[tostring(LOFTY)]
  local pts = Core.decode(hist)
  pts[#pts].n = 9 -- the history counts every listing, yours too: never the "now"
  QF.db.h.F[tostring(LOFTY)] = Core.encode(pts)
  penter()
  local t = slots()
  eq(t[4], "|3 by others across all suffixes; usual needs 3 scan days", "Competing slot 2: the snapshot's 3, not the history's 9")
  QF.db.h.F[tostring(LOFTY)] = hist
  -- two sales of the Defender your scans saw and one of yours (and a Beast: every suffix on Any suffix)
  QF.db.sales.F[tostring(LOFTY)] = Core.salesPush(nil, 20783, { { p = 60000, g = "b" .. SFX_ID["of the Defender"] },
    { p = 61000, g = "b" .. SFX_ID["of the Defender"] }, { p = 50000, g = "b" .. SFX_ID["of the Beast"] } })
  QF.fire(QF.onScanDone) -- db.sales changes at a scan: the house's sales days are counted again
  local name, key = "Lofty Legguards of the Defender", "14928:b" .. SFX_ID["of the Defender"]
  QF.logEvent({ e = "buy", name = name, key = key, amt = 20000, link = resultLink(LOFTY, SFX_ID["of the Defender"], name) })
  QF.logEvent({ e = "post", name = name, key = key, amt = 60000, dep = 0 })
  QF.logEvent({ e = "sold", name = name, amt = 57000 })
  penter()
  local D = QF.salesDays("F", QF.today())
  eq(D, 1, "the fixture's sales: one day")
  t = slots()
  eq(t[2], "Sold|2 seen in " .. D .. " scan day, " .. Core.paceText(2, D) .. " · 1 yours in 14 days, about 1 every 14 days")
  local last = QF.ledger().flips[1]
  eq(t[#t], "You|1 finished flip of it, +" .. plain(QF.money(last.profit, "signed")):sub(2) .. " in total; last sold for 6g 00s 00c ("
    .. os.date("%b %d", last.sellT) .. ").", "its history: the You row")
  eq(pshown(pc().listed.history), false, "no history line with one suffix")
  penter("Lofty Legguards")
  eq(SP.pace.__text, "About 2 a day (4 sales in 2 days: 1 yours, 3 seen at your scans).", "Any suffix: every suffix's, no +")
  eq(plain(pc().listed.history.__text), "Your history: 1 finished flip of it, +" .. plain(QF.money(last.profit, "signed")):sub(2)
    .. " in total; last sold for 6g 00s 00c (" .. os.date("%b %d", last.sellT) .. ").")
  QF.showPrice(QF.ui.ledgerItem(name))
  eq(PS().item.sfx, "of the Defender", "a Ledger row: its link's suffix"); eq(PS().f.v, (QF.market(key)), "Fair now's value")
  for i = 1, 3 do eq(pc().lookup.boxes[i].__text, "", "no price") end
  QF.db.sales.F[tostring(LOFTY)] = nil
  QF.fire(QF.onScanDone)
  QF.db.log = {}
  QF.fire(QF.onLog, {})
end)

T("price check: the trend line from 7 scan days", function()
  local h = QF.db.h.F[tostring(LOFTY)]
  local pts = {}
  for _, d in ipairs({ -12, -11, -10, -9 }) do pts[#pts + 1] = { d = 20783 + d, min = 100, med = 100, n = 3 } end
  for _, d in ipairs({ -5, -4, -3 }) do pts[#pts + 1] = { d = 20783 + d, min = 94, med = 94, n = 3 } end
  QF.db.h.F[tostring(LOFTY)] = Core.encode(pts)
  penter("Lofty Legguards") -- the trend line: Any suffix (one suffix has no MV box)
  local MV = pc().moves
  eq(MV.trend.__shown, true); eq(MV.trend.__text, "Trend: down 6% this week (cheapest, vs 14 days)")
  table.remove(pts, 4)
  QF.db.h.F[tostring(LOFTY)] = Core.encode(pts)
  penter()
  eq(MV.trend.__shown, false, "6 scan days: hidden")
  QF.db.h.F[tostring(LOFTY)] = h
end)

T("price check: Listed rows, similar items, a row click", function()
  clearLive()
  pprice("2", "69", "69")
  penter("Lofty Legguards") -- the suffix rows, chips and a row click: Any suffix (one suffix folds them, docs/V043_SPEC.md 3)
  local LS = pc().listed
  local function rows(list)
    local t = {}
    for _, r in ipairs(list) do
      if r.__shown then t[#t + 1] = plain(r.name.__text) .. " " .. tostring(r.cells[1].__text) .. " " .. tostring(r.cells[2].__text)
        .. (r.chip and r.chip.__shown and (" " .. r.chip.label.__text) or "") end
    end
    return table.concat(t, ", ")
  end
  eq(rows(LS.sfxRows), "of Magic ×1 6g 21s 111%, of the Champion ×1 6g 45s 115%, of the Beast ×1 7g 00s 125%",
    "by cheapest, % of the fair value")
  eq(LS.leftHead.__text, "This item"); eq(pshown(LS.others), false); eq(pshown(LS.pick), false); eq(pshown(LS.share), false)
  eq(LS.typical.__text, "typical"); eq(pshown(LS.leftCols[3]), true, "% of fair")
  eq(LS.note.__text, os.date("%H:%M", QF.db.snap.F.t) .. ", " .. QF.ui.ago(W.time - QF.db.snap.F.t))
  -- one suffix: the other suffixes in one line, a link to the menu, the similar column's share (3, 7)
  penter("Lofty Legguards of the Defender")
  for i, r in ipairs(LS.sfxRows) do eq(pshown(r), false, "row " .. i .. " hidden") end
  for _, x in ipairs(LS.leftCols) do eq(pshown(x), false, "no left column labels") end
  eq(LS.leftHead.__text, "Other suffixes"); eq(LS.typical.__text, "middle")
  eq(LS.others.__text, "3 listed across 3 other suffixes, from 6g 21s. They are 100% of the estimate.", "Magic, Champion, Beast")
  eq(LS.share.__text, "not in the estimate", "no similar item of the Defender listed")
  QF.recordLive(LOFTY, "of the Defender", { 50000, 60000 }, 2)
  penter("Lofty Legguards of the Defender")
  ok(LS.others.__text:find("^3 listed across 3 other suffixes, from 6g 21s%. "), "its own suffix is not another: " .. LS.others.__text)
  QF.recordLive(LOFTY, "of Magic", { 62100, 70000 }, 2)
  penter("Lofty Legguards of the Defender")
  ok(LS.others.__text:find("^4 listed across 3 other suffixes, from 6g 21s%. "), "listings, not suffixes: " .. LS.others.__text)
  local keysOf = QF.itemKeys -- one other suffix listed: singular; none: the line says so
  QF.itemKeys = function(...) local k = keysOf(...); return { ["of the Defender"] = k["of the Defender"], ["of the Champion"] = k["of the Champion"] } end
  penter("Lofty Legguards of the Defender")
  local one = LS.others.__text
  QF.itemKeys = function(...) return { ["of the Defender"] = keysOf(...)["of the Defender"] } end
  penter("Lofty Legguards of the Defender")
  QF.itemKeys = keysOf
  ok(one:find("^1 listed across 1 other suffix, from 6g 45s%. "), one)
  ok(LS.others.__text:find("^No other suffix listed at your last scan%. They are "), LS.others.__text)
  clearLive()
  local inner = QF.fair -- a similar row's hover: against Resale (here a newer sale under it), not the fair value
  QF.fair = function(...) local f = inner(...); if f.j then f.j.newest, f.j.newestDay = 30000, QF.today() end; return f end
  local fine, err = pcall(function()
    QF.fairChanged()
    penter("Lofty Legguards of the Champion")
    local r1, base = LS.simRows[1], PS().goodX and PS().goodX.base
    ok(r1.__shown and base == 30000, "a similar item of the Champion, a resale")
    ok(Core.band(r1.item.lo, base) ~= Core.band(r1.item.lo, PS().f.v), "Resale and fair value give different shares here")
    eq(hoverOf(r1):match("\nCheapest against Resale | (%d+%%)\n"), Core.band(r1.item.lo, base) .. "%")
  end)
  QF.fair = inner
  QF.fairChanged()
  if not fine then error(err, 0) end
  penter("Lofty Legguards of the Defender")
  local s1 = sent()
  pc().sfxMenu:Hide()
  click(LS.pick)
  eq(pc().sfxMenu.__shown, true, "Pick another suffix opens the menu"); eq(sent(), s1, "sends nothing")
  click(LS.pick)
  eq(pc().sfxMenu.__shown, false, "a second click closes it")
  eq(hoverOf(LS.pick), "Pick another suffix\nSends | nothing\nOpens the suffix menu.")
  eq(LS.simNone.__text, 'Nothing with "of the Defender" listed within 3 levels at your last scan.'); eq(LS.simRows[1].__shown, false)
  eq(LS.rightHead.__text, "Similar items of the Defender · req. 47-53")
  ok(tipsOf(LS):find("Similar items | not in the estimate\nSame type, within | 3 levels\nRows shown | up to 4\nSame suffix, at "
    .. "your last scan. The newest sale", 1, true), "the similar column's hover: " .. tipsOf(LS))
  penter("Lofty Legguards")
  ok(not tipsOf(LS):find("Same type, within", 1, true), "Any suffix: no such hover")
  -- more suffixes than rows: the 4th says +N more and lists them in its tooltip
  for _, s in ipairs({ "of the Bear", "of the Owl" }) do QF.recordLive(LOFTY, s, { 80000 }, 1) end
  penter()
  eq(plain(LS.sfxRows[4].name.__text), "+2 more")
  ok(not LS.sfxRows[4].itemOf(LS.sfxRows[4]), "+N more: no item to Shift-click")
  local more = hoverOf(LS.sfxRows[4])
  ok(more:find("^More rows | 2\nEach suffix's cheapest, low to high\n") and not more:find("Right-click", 1, true), "+N more: the rest, no hint: " .. more)
  clearLive()
  penter()
  -- a row click picks that suffix (sends nothing); its similar items: Core.sellNearby's g3 lines of it
  local s0, reads = sent(), count("C_Item.GetItemInfo")
  click(LS.sfxRows[2])
  eq(PS().item.sfx, "of the Champion"); eq(PS().item.entry, nil); eq(sent(), s0, "sends nothing")
  eq(count("C_Item.GetItemInfo"), reads, "no item read for the similar names")
  local fx = QF.factsFor(LOFTY)
  local list = {}
  for _, e in ipairs(QF.similarListings(LOFTY, fx, PS().c.simX, PS().c).list) do if not e.mine then list[#list + 1] = e end end
  local nb = Core.sellNearby({ id = LOFTY, part = "-", sfx = "of the Champion", lvl = 50, ilvl = false, price = 26969,
    simX = PS().c.simX, range = PS().c.simX, own = {}, sim = list })
  local want, got = {}, {}
  for _, l in ipairs(nb.g3.lines) do
    if l.kind == "similar" and #want < 4 then want[#want + 1] = l.id .. " ×" .. l.n .. " " .. QF.money(l.lo, "table") .. " " .. QF.money(l.med, "table") end
  end
  for _, r in ipairs(LS.simRows) do
    if r.__shown then
      got[#got + 1] = r.item.id .. " " .. r.cells[1].__text .. " " .. r.cells[2].__text .. " " .. r.cells[3].__text
      ok(plain(r.name.__text):find("of the Champion", 1, true) or plain(r.name.__text):find("...", 1, true), "named with your suffix")
    end
  end
  ok(#want > 0, "Champion legs near req 50")
  eq(table.concat(got, ", "), table.concat(want, ", "), "the right column: Core.sellNearby's similar lines")
  -- a similar listing of yours (up at the scan) never shows in a similar row
  local e0
  for _, e in ipairs(list) do if not e0 and e.id ~= LOFTY and e.sfx == "of the Champion" then e0 = e end end
  local log0 = QF.db.log
  QF.db.log = { { e = "post", name = "Similar legs", key = e0.id .. ":" .. e0.part, amt = e0.p, qty = 1, dep = 0, dur = 3,
    t = QF.db.snap.F.t - 60, house = QF.house() } }
  QF.fire(QF.onLog, {}); QF.fairChanged()
  penter()
  local list2, mineN = {}, 0
  for _, e in ipairs(QF.similarListings(LOFTY, fx, PS().c.simX, PS().c).list) do
    if e.mine then mineN = mineN + 1 else list2[#list2 + 1] = e end
  end
  eq(mineN, 1, "your post marks one listing")
  nb = Core.sellNearby({ id = LOFTY, part = "-", sfx = "of the Champion", lvl = 50, ilvl = false, price = 26969,
    simX = PS().c.simX, range = PS().c.simX, own = {}, sim = list2 })
  local want2, got2 = {}, {}
  for _, l in ipairs(nb.g3.lines) do
    if l.kind == "similar" and #want2 < 4 then want2[#want2 + 1] = l.id .. " ×" .. l.n .. " " .. QF.money(l.lo, "table") .. " " .. QF.money(l.med, "table") end
  end
  for _, r in ipairs(LS.simRows) do
    if r.__shown then got2[#got2 + 1] = r.item.id .. " " .. r.cells[1].__text .. " " .. r.cells[2].__text .. " " .. r.cells[3].__text end
  end
  eq(table.concat(got2, ", "), table.concat(want2, ", "), "the similar rows without yours")
  ok(table.concat(got2, ", ") ~= table.concat(got, ", "), "yours was in a row")
  QF.db.log = log0
  QF.fire(QF.onLog, {}); QF.fairChanged()
  penter()
  local first = LS.simRows[1].item.id
  click(LS.simRows[1])
  eq(PS().item.id, first, "a similar row opens that item"); eq(PS().item.sfx, "of the Champion", "with your suffix")
  eq(sent(), s0)
  -- 280: a right-click on Price check's own rows picks in place, as a left click; 281: Shift on a row puts its item's
  -- name and suffix (289) in Blizzard's search box and leaves Price check as it is
  local function right(r) within("click", r, r.__scripts.OnClick, r, "RightButton", false) end
  penter("Lofty Legguards")
  right(LS.sfxRows[2])
  eq(PS().item.sfx, "of the Champion", "right-click on a Listed row: that suffix")
  local sim = LS.simRows[1].item.id
  right(LS.simRows[1])
  eq(PS().item.id, sim, "right-click on a Similar row: that item")
  penter("Lofty Legguards of the Champion")
  local ah = G.AuctionHouseFrame
  ah.__shown, W.buyTab, W.shift = true, true, true
  QF.db.names[sim] = QF.db.names[sim] or "Similar legs"
  click(LS.simRows[1])
  eq(ah.__search, QF.db.names[sim] .. " of the Champion", "Shift: the similar item with the suffix checked (289)")
  eq(lastCall("GameTooltip:SetText").args[1], "Press Search in Blizzard's Buy tab")
  eq(PS().item.id, LOFTY, "Shift: Price check stays on its item"); eq(PS().item.sfx, "of the Champion")
  penter("Lofty Legguards") -- the Listed rows: Any suffix
  local listed = {}
  for i = 1, 3 do
    local x = LS.sfxRows[i].item
    listed[x.name] = i
  end
  ok(listed["of the Champion"] and listed["of the Beast"], "Listed rows of two suffixes")
  click(LS.sfxRows[listed["of the Beast"]])
  eq(ah.__search, QF.db.names[LOFTY] .. " of the Beast", "Shift on a Listed row: the item checked with that row's suffix")
  eq(PS().item.sfx, "?", "Shift: the suffix checked is unchanged")
  local beast = LS.sfxRows[listed["of the Beast"]].item
  beast.name = "?b99999" -- a suffix part not learned yet reads "?...": Shift puts the base name
  click(LS.sfxRows[listed["of the Beast"]])
  eq(ah.__search, QF.db.names[LOFTY], "Shift on an unnamed Listed row: the base name")
  beast.name = "of the Beast"
  -- a "+N more" row has no item: no Shift, no hint (Listed and Similar)
  local nearby, a0 = Core.sellNearby, nil
  Core.sellNearby = function(...)
    local nb = nearby(...)
    nb.g3.lines = {}
    for i = 1, 5 do nb.g3.lines[i] = { kind = "similar", id = 99000 + i, n = 1, lo = 10000, med = 12000 } end
    return nb
  end
  penter("Lofty Legguards of the Champion")
  Core.sellNearby = nearby
  local more = LS.simRows[4]
  eq(plain(more.name.__text), "+2 more"); ok(not more.itemOf(more), "a +N more row has no item")
  ok(LS.simRows[3].itemOf(LS.simRows[3]), "a similar row has its item")
  ah.__search = nil
  click(more)
  eq(ah.__search, nil, "Shift on +N more fills nothing")
  a0 = count("GameTooltip:AddLine")
  more.__scripts.OnEnter(more)
  eq(count("GameTooltip:AddLine"), a0, "no right-click/Shift hint on +N more")
  W.buyTab, W.shift = nil, false
  -- QF.showPrice keeps a suffix given apart from the key (Explore and Sell rows' right-click)
  QF.showPrice({ key = tostring(LOFTY), sfx = "of the Bear", name = "Lofty Legguards of the Bear" })
  eq(PS().item.id, LOFTY); eq(PS().item.sfx, "of the Bear", "x.sfx kept"); eq(pc().lookup.box.__text, "Lofty Legguards of the Bear")
  eq(sent(), s0, "right and Shift send nothing")
end)

T("price check: the answer's data judges the armed listing again; a stale arm, a dropped search and an AH closed while it waits", function() everySuffix(function()
  clearLive()
  pprice("2", "69", "69")
  penter("Lofty Legguards of the Defender")
  click(pc().check)
  local armedAt
  QF.onTarget[#QF.onTarget + 1] = function() if armedAt == nil then armedAt = QF.snipe.target and QF.snipe.target.buyout or false end end
  answer({ res(LOFTY, "of the Beast", 15000), res(LOFTY, "of the Defender", 31000), res(LOFTY, "of Magic", 60000) })
  table.remove(QF.onTarget)
  eq(armedAt, 31000, "Snipe armed on the data before the answer")
  eq(QF.snipe.target, nil, "the answer's Beast at 1g 50s moves the fair value: at its own price the Defender is over its Good buy up to")
  eq(QF.snipe.status, "gone"); eq(pshown(pc().buyLink), false, "no Buy it in Snipe >")
  eq(pc().status.__text, "Checked: the cheapest of the Defender is 3g 10s, over 2g 92s, so Buy is not armed.")
  clearLive()
  penter()
  click(pc().check)
  answer({ res(LOFTY, "of the Beast", 30000), res(LOFTY, "of the Defender", 31000), res(LOFTY, "of Magic", 60000) })
  eq(QF.snipe.target and QF.snipe.target.buyout, 31000, "still a deal at its own price: armed")
  local t0 = W.time
  W.time = W.time + 121 -- past Snipe's 120 s freshness
  runTickers()
  eq(pc().status.__text, "Checked 2 min ago: press again to get Buy ready.", "a stale arm is not 'no listing'")
  W.time = t0
  QF.snipe.target = nil
  clearLive()
  click(pc().check)
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  runTickers()
  eq(pc().status.__text, "Busy: press again", "dropped: nothing came back"); eq(pc().check.__enabled, true)
  click(pc().check)
  fire("AUCTION_HOUSE_CLOSED") -- the AH closed while it waited (Sniper.lua clears the wait), then opened again
  fire("AUCTION_HOUSE_SHOW")
  click(tabOf("Price check"))
  eq(pc().status.__text, "One search for every listing of this item (all suffixes); then Buy is ready in Snipe.")
  eq(#violations, 0, table.concat(violations, "; "))
end) end)

T("price check: an entry's verdict only at its own price; a scan since QF.showPrice computes again", function()
  clearLive()
  penter("Lofty Legguards of the Defender")
  pprice("8", "00", "00", true)
  click(pc().check)
  eq(PS().deal.row.min, 39200)
  QF.showPrice(QF.snipe.opened) -- Snipe's Price check > on Price check's own typed deal
  eq(PS().reused, true, "its own fair value")
  eq(pchip(), "143% · High"); eq(pc().head.line.__text, "Not a deal: over your 70% limit.",
    "the verdict at 8g in the boxes, not the deal's at row.min 3g 92s")
  answer({})
  QF.showPrice(LOFTY_D)
  eq(PS().f, LOFTY_D.f, "the row's numbers")
  QF.fire(QF.onScanDone)
  ok(PS().f ~= LOFTY_D.f, "a scan since: computed again"); eq(PS().reused, false)
  clearLive()
end)

T("price check: a goods row's hover; a commodity is refused; the history line without a scan; the ruler title; Enter on an empty box", function()
  clearLive()
  local GOODS = 118
  W.items[GOODS] = W.items[GOODS] or { name = "Minor Healing Potion", vendor = 1, ilvl = 5, req = 1 }
  QF.db.names[GOODS] = "Minor Healing Potion"
  QF.db.snap.F.i[tostring(GOODS)] = Core.snapEncode({ ["0"] = { 500 * 4 + 2, 600 * 4 + 2 } })
  QF.fairChanged()
  QF.fire(QF.onLog, {})
  penter("Minor Healing Potion")
  eq(PS().gear, false, "goods")
  local r = pc().listed.sfxRows[1]
  eq(r.item and r.item.name, "this item")
  eq(hoverOf(r):match("^(.-)\nRight%-click"), "this item | from " .. plain(QF.money(500, "table")) .. "\nListed | 2\nAt your scan | "
    .. os.date("%H:%M", QF.db.snap.F.t), "the snapshot's time, no error; the click hint last")
  local ah, shown0, tab0, shift0 = G.AuctionHouseFrame, G.AuctionHouseFrame.__shown, W.buyTab, W.shift
  ah.__shown, W.buyTab, W.shift = true, true, true -- 289: Shift on a goods row puts the base name, never "... this item"
  click(r)
  eq(ah.__search, "Minor Healing Potion", "Shift on a goods Listed row: the base name")
  ah.__shown, W.buyTab, W.shift = shown0, tab0, shift0
  W.keyInfo[GOODS] = { itemName = "Minor Healing Potion", isCommodity = true, quality = 1 }
  local n = sent()
  click(pc().check)
  eq(sent(), n, "a commodity: nothing sent (its answer never comes as an item search)")
  eq(pc().status.__text, "A commodity: buy it in Blizzard's Buy tab."); eq(pc().check.__enabled, false)
  W.keyInfo[GOODS] = nil
  penter()
  local q0, s0 = count("C_AuctionHouse.SendSearchQuery"), count("C_AuctionHouse.SendSellSearchQuery")
  click(pc().check)
  eq(count("C_AuctionHouse.SendSearchQuery"), q0 + 1, "goods: SendSearchQuery (282)"); eq(count("C_AuctionHouse.SendSellSearchQuery"), s0)
  eq(Core.itemKeyString(lastCall("C_AuctionHouse.SendSearchQuery").args[1]), "118:5:0:0", "its exact key: Forever keys an item at its item level")
  answer({ res(GOODS, nil, 300, true), res(GOODS, nil, 700) }, GOODS)
  r = pc().listed.sfxRows[1]
  eq(r.item.n .. " " .. r.item.lo, "1 700", "after a check: yours never counts in this item's row")
  QF.sell.liveItem[GOODS], QF.snipe.target = nil, nil
  QF.db.snap.F.i[tostring(GOODS)] = nil
  QF.fairChanged()
  pprice("", "", "")
  penter("Lofty Legguards") -- the ruler and the history line: Any suffix (docs/V043_SPEC.md 1, 2)
  eq(pshown(pc().fair.ruler), true)
  eq(plain(pc().fair.ruler.title.__text), "Fair value 5g 61s", "no price: the ruler says Fair value, in table money")
  local snap = QF.db.snap
  QF.db.snap = {}
  QF.fairChanged()
  penter()
  eq(pc().listed.none.__shown, true, "no scan in 3 days")
  eq(pshown(pc().listed.history), true, "the history line needs no scan")
  eq(plain(pc().listed.history.__text), "Your history: no finished flips of this item yet.")
  penter("Lofty Legguards of the Defender")
  local you = pc().facts.slots[5]
  eq(you.lbl.__text .. "|" .. plain(you.val.__text), "You|no finished flips of this item yet.", "one suffix: the You row, no scan needed")
  eq(pc().facts.slots[1].val.__text, "none by others: no scan in the last 3 days")
  QF.db.snap = snap
  QF.fairChanged()
  penter("xyz")
  eq(etitle(), 'No item called "xyz" in your scans')
  penter("")
  eq(etitle(), "Is this price a good deal?", "Enter on an empty box: the not-found line goes")
  -- a pet: its fair value at the typed price (that listing left out), as for every other item
  QF.db.snap.F.i["p:1234"] = Core.snapEncode({ ["0"] = { 40000 * 4 + 2, 50000 * 4 + 2, 60000 * 4 + 2, 70000 * 4 + 2 } })
  QF.db.h.F["p:1234"] = Core.encode({ pt(QF.today() - 1, 50000), pt(QF.today(), 40000) })
  QF.fairChanged()
  QF.showPrice({ key = "p:1234", name = "Some Pet" })
  pprice("4", "00", "00", true)
  eq(PS().item.price, 40000)
  eq(PS().f.v, 45000); eq(PS().f.w, 3, "the other three listings: the one at 4g is the one judged")
  eq(QF.fair("p:1234", nil, PS().c, nil, nil).w, 4, "with no price, all four")
  QF.db.snap.F.i["p:1234"], QF.db.h.F["p:1234"] = nil, nil
  QF.fairChanged()
  pprice("", "", "")
  penter("Lofty Legguards of the Defender")
end)

T("price check: one suffix in the answer warns while another is known from an earlier answer only", function() everySuffix(function()
  clearLive()
  QF.recordLive(LOFTY, "of the Owl", { 80000 }, 1) -- an earlier answer's suffix (not in the snapshot)
  local snap = QF.db.snap
  QF.db.snap = {} -- no fresh snapshot: nothing of the item from a scan
  QF.fairChanged()
  penter("Lofty Legguards of the Defender")
  W.time = W.time + 1
  click(pc().check)
  answer({ res(LOFTY, "of the Beast", 15000) })
  eq(pc().listed.note.__text, "the answer held only of the Beast: the other suffixes are from your last scan")
  QF.db.snap = snap
  QF.snipe.target = nil
  clearLive()
end) end)

T("one_judge_price: Good buy up to = At most % of V; a gate: no good buy with its word, the line the word, its hover the long", function()
  clearLive()
  local inner, tweak = QF.fair, {}
  QF.fair = function(...)
    local f = inner(...)
    if f.j then for k, v in pairs(tweak) do f.j[k] = v end end
    return f
  end
  local function look() QF.fairChanged(); pprice("", "", ""); penter("Lofty Legguards of the Defender"); return PS() end
  tweak.newest, tweak.newestDay = 54000, QF.today() -- a newer sale under the resale: V = min(R, newest)
  local P = look()
  ok(P.rule.maxPct > 0, "the matching saved search's rule: " .. pc().head.rule.__text)
  ok(P.goodX.r > 54000); eq(P.goodX.V, 54000, "V = min(R, newest)"); eq(P.goodX.base, 54000)
  eq(P.good, Core.floorSilver(math.floor(P.rule.maxPct * 54000)), "At most % of V, not of the resale or fair value")
  -- one suffix, no price (docs/V043_SPEC.md 4): the chip gives the answer, the line what it passed on
  eq(pchip(), "Good buy up to " .. QF.money(P.good, "table"))
  eq(pc().head.line.__text, "Passes every check at resale 5g 40s.")
  eq(hoverOf(over(pc().head.line)), "Good buy up to | " .. plain(QF.money(P.good, "table"))
    .. "\nThe most you can pay and still meet the rule below.")
  tweak.copies = 3 -- three copies of the Defender, yours too (others: none listed): gate listed (cap 2)
  P = look()
  eq(P.good, nil); eq(P.goodGate, "listed")
  local long = QF.gateWords("listed", P.goodX, P.rule, "long")
  eq(pc().head.line.__text, "Blocked: too many copies listed: 3 (at most 2).", "this key's copies, yours too (G)")
  eq(pchip(), "No good buy")
  eq(hoverOf(pc().head.chip), "No good buy\n" .. capital(long))
  eq(hoverOf(over(pc().head.line)), "Blocked | 1 check\nToo many copies listed: 3 (at most 2)", "the long form, no profit rows")
  local supply = QF.supplyOf
  QF.supplyOf = function() return { known = true }, { floorR = 0.5 } end -- and prices sliding: also failing, in the hover
  P = look()
  eq(pc().head.line.__text, "Blocked: too many copies listed: 3 (at most 2).", "the first gate on the line")
  eq(hoverOf(over(pc().head.line)), "Blocked | 2 checks\nToo many copies listed: 3 (at most 2)\nAlso failing\n"
    .. "Prices sliding, 50% under usual (all suffixes)")
  local af = tipRows(over(pc().head.line))[3]
  eq(af.l .. " " .. af.lc .. " " .. tostring(af.wrap), "Also failing " .. GOLD .. " nil", "Also failing: a gold header, not wrapped")
  QF.supplyOf = function() return { known = true, ratio = 2 }, { floorR = 0.5 } end
  P = look()
  eq(hoverOf(over(pc().head.line)), "Blocked | 3 checks\nToo many copies listed: 3 (at most 2)\nAlso failing\n"
    .. "Flooded, 2.0x usual supply (all suffixes)\nPrices sliding, 50% under usual (all suffixes)", "two more: a line each")
  QF.supplyOf = function() return { known = true }, { floorR = 0.5 } end
  tweak.copies = 1
  P = look()
  eq(pc().head.line.__text, "Blocked: prices sliding (all suffixes).", "a measure over every suffix says so")
  QF.supplyOf = function() return { known = true, ratio = 2 }, {} end
  P = look()
  eq(pc().head.line.__text, "Blocked: flooded (all suffixes).")
  QF.supplyOf = function() return { known = true, growth = 2 }, {} end
  P = look()
  eq(pc().head.line.__text, "Blocked: supply growing (all suffixes).")
  QF.supplyOf = function() return { known = false }, {} end
  P = look()
  eq(pc().head.line.__text, "Blocked: too little data (all suffixes).", "known: supply history of every suffix")
  local judgeX = Core.judgeX
  Core.judgeX = function(...) local x = judgeX(...); x.fresh = false; return x end
  local fine, err = pcall(look)
  Core.judgeX = judgeX
  if not fine then error(err, 0) end
  eq(pc().head.line.__text, "Blocked: no recent scan.", "no scan in 3 days: one cause, no scope")
  QF.supplyOf = supply
  eq(pshown(pc().fair.ruler), false, "one suffix: no ruler")
  tweak.copies = 3
  pprice("2", "00", "00", true)
  eq(PS().v.gate, "listed"); eq(PS().v.star, nil)
  eq(pc().head.line.__text, "Not a deal: too many copies.")
  eq(plain(pc().head.good.__text), "No good buy: too many copies", "the header's Good buy up to, with the word")
  local lt = hoverOf(over(pc().head.line))
  ok(lt:find("\nNot a deal\n" .. capital(long) .. "\n", 1, true), "the long form on hover: " .. lt)
  ok(lt:find("^Profit | [^\n]+\nCut | %d+%%\nDeposit | 8 h listing\n") and lt:find("\nIf it sells at its resale value, after the cut and "
    .. "the deposit.$"), "a typed price: profit, cut and deposit rows: " .. lt)
  eq(tipRows(over(pc().head.line))[1].r, plain(QF.ui.signed(PS().v.profit)), "Profit signed")
  ok(pchip():find("%% · "), "the chip: % of resale")
  ok(hoverOf(pc().head.chip):find("^[^\n]+ | %d+%% of resale$"), "its hover: of resale: " .. hoverOf(pc().head.chip))
  eq((rowOfText(tipRows(over(pc().head.line)), "Not a deal") or {}).lc, GOLD, "Not a deal: a gold header")
  QF.fair = inner
  pprice("", "", "")
  QF.fairChanged()
  clearLive()
end)

T("one_judge_tooltip: the Resale line from goodBuy's x; Good buy up to none with the word; over a Snipe row its rule", function()
  local d, r = LOFTY_D, snipeTable().rows[1]
  local owner, item, inner = W.tipOwner, r.item, QF.fair
  local function rowTip() -- the row's OnEnter sets QF.snipe.tip; the tooltip then judges the row at its price
    QF.fairChanged()
    r.item, W.tipOwner, QF.snipe.tip = d, r, { r = r, d = d }
    return tipLines(d.id)
  end
  QF.showPrice(d)
  local P = PS()
  ok(P.good, "the row passes Plate's rule")
  local tip = rowTip()
  eq(tip["Good buy up to"], QF.money(P.good, "table"), "Plate's rule over its row, as Price check")
  ok(tip["Resale"]:find("^" .. QF.money(P.goodX.base, "table")), "the Resale line: " .. tostring(tip["Resale"]))
  QF.fair = function(...)
    local f = inner(...)
    if f.j then f.j.copies = 5 end
    return f
  end
  tip = rowTip()
  eq(tip["Good buy up to"], "none: too many copies", "none, with the gate's word")
  QF.fair = inner
  QF.fairChanged()
  W.tipOwner, r.item, QF.snipe.tip = owner, item, nil
end)

local function g3(c) return tostring(math.floor(c / 10000)), tostring(math.floor(c % 10000 / 100)), tostring(c % 100), true end
T("one_judge_agree: Snipe and Price check give one listing one judgement, by the resale under fair value; minev; the price gate", function()
  clearLive()
  local inner, searches, all0 = QF.fair, QF.db.searches, nil
  QF.fair = function(...)
    local f = inner(...)
    if f.j and f.v then f.j.r, f.j.newest = f.v - 6100, f.v + 10000 end -- a resale under fair value; the newest sale above both
    return f
  end
  local fine, err = pcall(function()
    local d, st = LOFTY_D, QF.snipe
    all0, st.all, d.queued, d.dead = st.all, { d }, nil, nil
    QF.fairChanged()
    QF.fire(QF.onMarket) -- Snipe judges its rows again through Sniper.judge
    settle()
    QF.db.searches = { d.search }
    penter("Lofty Legguards of the Defender") -- by name: Price check's own QF.fair and QF.verdict
    pprice(g3(d.row.min))
    local P = PS()
    eq(P.reused, false); eq(P.search, d.search)
    for _, k in ipairs({ "gate", "star", "V", "profit", "pct", "rank" }) do eq(P.v[k], d.v[k], k .. " as Snipe's row") end
    ok(P.v.V < P.f.v, "judged by the resale, under fair value"); eq(P.v.V, P.v.x.r)
    pprice(g3(math.floor(0.75 * P.v.V)))
    eq(PS().v.gate, "price"); eq(pc().head.line.__text, "Not a deal: over your 70% limit.")
    local lt = hoverOf(over(pc().head.line))
    ok(lt:find("\nNot a deal\n75% of resale, over your 70% limit\n", 1, true), lt)
    local solid = {}
    for k, v in pairs(d.search) do solid[k] = v end
    solid.minEv = "Solid"
    QF.db.searches = { solid }
    pprice(g3(d.row.min))
    eq(PS().v.why, "minev"); eq(pc().head.line.__text, "Some evidence: this rule asks for Solid.")
  end)
  QF.fair, QF.db.searches = inner, searches
  if all0 then QF.snipe.all = all0 end
  pprice("", "", "")
  QF.fairChanged()
  clearLive()
  if not fine then error(err, 0) end
end)

T("one_judge_tooltip: no price, the cheapest copy is left out of its own next copy: the same Good buy up to as Price check at that price", function()
  clearLive()
  local searches = QF.db.searches
  QF.db.searches = {} -- the default rule in both
  local fine, err = pcall(function()
    QF.recordLive(LOFTY, "of the Defender", { 26969, 50000 }, 2) -- two Defenders listed: the cheap one binds the next-copy term
    local fx = QF.factsFor(LOFTY)
    fx.sfx = "of the Defender"
    local lo = QF.fair(tostring(LOFTY), LOFTY, QF.ctx(), nil, fx).rIn.next
    eq(lo, 26969)
    local bare = QF.fair(tostring(LOFTY), LOFTY, QF.ctx(), lo, fx)
    ok(bare.r > lo, "the next copy without the cheapest one is dearer")
    local tip = tooltip(resultLink(LOFTY, SFX_ID["of the Defender"], "x"))
    penter("Lofty Legguards of the Defender")
    pprice("", "", "")
    local none = PS().good
    eq(hoverOf(pc().head.chip), "Good buy up to | " .. tm(none) .. "\nThe most you can pay and still meet the rule below.", "the chip's hover")
    pprice(g3(lo))
    ok(PS().good, "a Good buy up to at the cheapest copy")
    eq(none, PS().good, "Price check with no price: as with the cheapest copy typed")
    ok(tip:find("Good buy up to=" .. QF.money(PS().good, "table"), 1, true), "the tooltip: the same number: " .. tip)
  end)
  QF.db.searches = searches
  pprice("", "", "")
  clearLive()
  if not fine then error(err, 0) end
end)

T("price check (282): an exact key's answer never reads an older every-suffix answer; the tip says without a suffix", function()
  clearLive()
  pprice("2", "69", "69")
  everySuffix(function()
    penter("Lofty Legguards of the Defender")
    local ct = hoverOf(pc().check)
    ok(ct:find("\nSearches | all suffixes\nBuy ready in Snipe up to | [^\n]+\nBuy ready for copies | of the Defender\n"),
      "every listing asked, Buy on the Defender's only: " .. ct)
    click(pc().check)
    answer({ res(LOFTY, "of the Beast", 15000) })
  end)
  QF.snipe.target = nil
  ok(QF.sell.liveItem[LOFTY], "Sell kept the every-suffix answer")
  penter("Lofty Legguards of the Defender")
  click(pc().check)
  eq(Core.itemKeyString(lastCall("C_AuctionHouse.SendSearchQuery").args[1]), "14928:55:" .. SFX_ID["of the Defender"] .. ":0")
  ok(PS().deal.row.min > 0, "a price that passes")
  answer({ res(LOFTY, "of the Beast", 15000) }) -- the Defender's key: nothing
  eq(pc().status.__text, "Checked: no listing of the Defender right now.", "not the older answer's suffixes")
  penter("Lofty Legguards of the Defender")
  click(pc().check)
  answer({ res(LOFTY, "of the Defender", 15000) }) -- armed on the exact key's answer
  local w = pc().status.__text
  ok(w:find("^Checked: Buy is ready in Snipe at ") and not w:find("listing") and not w:find("suffix"), "the exact answer's words alone: " .. w)
  QF.snipe.target = nil
  QF.showPrice({ key = tostring(LOFTY), sfx = "0", name = "Lofty Legguards" })
  local ct = hoverOf(pc().check)
  ok(ct:find("\nSearches | without a suffix\n", 1, true), ct)
  -- its item level not loaded: every listing asked, Buy made ready for the copies without a suffix, in words
  local gb, sk = QF.goodBuy, QF.searchKey
  QF.goodBuy = function(...) local g, gate, x, alone = gb(...); return g or 30000, g and gate or nil, x, alone end
  QF.searchKey = function(id) return G.C_AuctionHouse.MakeItemKey(id), true end
  local fine, err = pcall(function()
    QF.showPrice({ key = tostring(LOFTY), sfx = "0", name = "Lofty Legguards" })
    ct = hoverOf(pc().check)
    ok(ct:find("\nSearches | all suffixes\n", 1, true) and ct:find("\nBuy ready for copies | without a suffix\n", 1, true), ct)
  end)
  QF.goodBuy, QF.searchKey = gb, sk
  if not fine then error(err, 0) end
  clearLive()
  penter("Lofty Legguards of the Defender")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("price check (282): goods whose item level the client has not loaded send nothing (Item info loading); loaded: its own key finds its listing", function()
  local GOODS = 99200 -- a recipe: never a suffix, keyed at its item level
  CLASS[GOODS] = 9
  QF.db.names[GOODS] = "Plain Recipe"
  pprice("", "", "")
  QF.showPrice({ key = tostring(GOODS), name = "Plain Recipe" })
  eq(PS().fx.ilvl, nil, "no item level known")
  local s0 = sent()
  click(pc().check)
  eq(sent(), s0, "nothing sent: its id:0:0:0 would answer no listing")
  eq(pc().status.__text, "Item info loading: press again")
  W.items[GOODS] = { name = "Plain Recipe", ilvl = 55, vendor = 100 } -- the client has it now
  click(pc().check)
  eq(sent(), s0 + 1)
  eq(Core.itemKeyString(lastCall("C_AuctionHouse.SendSearchQuery").args[1]), GOODS .. ":55:0:0", "its own key, at the client's item level")
  answer({ res(GOODS, nil, 20000) }, GOODS)
  eq(QF.snipe.opened.seen.n, 1, "its listing found"); ok(QF.snipe.status ~= "nolisting", QF.snipe.status)
  QF.snipe.target, QF.snipe.opened = nil, nil
  CLASS[GOODS], W.items[GOODS], QF.db.names[GOODS] = nil, nil, nil
  PS().item, PS().deal = nil, nil
  clearLive()
  eq(#violations, 0, table.concat(violations, "; "))
end)

-- One suffix (docs/V043_SPEC.md 1-7, 9) ---------------------------------------------------------------------------
-- hooked(fn, body): every QF.fair result passes through fn(f, price) while body runs (over judgeable's facts)
local function hooked(fn, body)
  local inner = QF.fair
  QF.fair = function(hk, id, c, price, fx)
    local f = inner(hk, id, c, price, fx)
    fn(f, price)
    return f
  end
  local fine, err = pcall(body)
  QF.fair = inner
  QF.fairChanged()
  if not fine then error(err, 0) end
end
local function plook(text) QF.fairChanged(); penter(text or "Lofty Legguards of the Defender"); return PS() end
local hoverText = tipsOf -- every hover of parent's children: titles and lines, a double line "l | r"
local function fxPlace() local FXf = pc().facts; local p = FXf.__points[#FXf.__points]; return p[3] .. " " .. FXf.__h end
local function slotTexts()
  local t = {}
  for _, s in ipairs(pc().facts.slots) do if pshown(s.val) then t[#t + 1] = s.lbl.__text .. "|" .. plain(s.val.__text) end end
  return t
end
local function slotOf(start) for _, t in ipairs(slotTexts()) do if t:sub(1, #start) == start then return t end end end
local GREY, WHITE = (QF.ui.rgb("c2bcb2")), (QF.ui.rgb("ffffff"))
local DEF = "b" .. SFX_ID["of the Defender"]
local function sales(list) -- { { day offset, price, suffix group } }: db.sales of Lofty; a scan counts the sales days again
  local s
  for _, e in ipairs(list) do s = Core.salesPush(s, QF.today() + e[1], { { p = e[2], g = e[3] or DEF } }) end
  QF.db.sales.F[tostring(LOFTY)] = s
  QF.fire(QF.onScanDone)
end

T("one_suffix_headline: Resale and what set it; the hover's candidates; Fair value only in the hover; F's and FX's heights", function()
  clearLive()
  pprice("", "", "")
  local F = pc().fair
  -- nothing of the Defender listed or sold: the estimate is all borrowed, grey; no listing set aside, so no borrowed line
  local P = plook()
  eq(F.lbl.__text, "Resale"); eq(F.value.__text, "5g 61s"); eq(F.ev.__text, "Some evidence", "the judge's resale evidence")
  eq(F.src.__text, "estimate: borrowed, no Defender data on this item"); eq(F.value.__tc[1], GREY)
  eq(pshown(F.ruler), false); eq(pshown(F.none), false); eq(pshown(F.borrow), false)
  eq(F.__h, 44); eq(fxPlace(), "-228 164", "FX under a 44-tall F")
  eq(F.src.__w + F.src.__points[#F.src.__points][4], 726, "F.src ends 10 px inside F")
  local tip = hoverText(F)
  ok(tip:find("Resale | 5g 61s\nLowest of these\nEstimate | 5g 61s  used\nFair value | 5g 61s\nEvidence | Thin\nEstimate built from\n"
    .. "Other suffixes | ", 1, true), "the estimate alone, used; built mostly from other suffixes: " .. tip)
  ok(tip:find("\nResale is the lowest of these, rounded down to the silver.\n", 1, true), "nothing set aside: the short note: " .. tip)
  ok(not tip:find("What this item usually sells for", 1, true), "Fair value only in the Resale hover")
  eq(select(2, tip:gsub("\nLowest of these\n", "")), 2, "the Resale hover on F.lbl and on F.src: " .. tip)
  -- two Defenders listed: without the cheapest (the one you'd buy) the next copy sets it; one sale too few to cap it
  QF.recordLive(LOFTY, "of the Defender", { 26969, 50000 }, 2)
  sales({ { 0, 52000 } })
  P = plook()
  eq(P.gf.rTerm, "next"); eq(F.src.__text, "next Defender listed at 5g 00s"); eq(F.value.__tc[1], WHITE, "white again")
  eq(F.value.__text, QF.money(P.goodX.base, "table"))
  tip = hoverText(F)
  ok(tip:find("\nLowest of these\nNext listing, less 1s | 4g 99s  used\nEstimate | " .. tm(P.gf.rIn.fair) .. "\nSale here (1, needs 3) | "
    .. "5g 20s\nFair value | " .. tm(P.f.v) .. "\nEvidence | " .. P.f.ev .. "\n", 1, true), "used on the term only; low to high: " .. tip)
  ok(tip:find(" silver. Fair value counts every copy; the estimate leaves out the cheapest, the one you'd buy.\n", 1, true), tip)
  hooked(function(f) if f.rIn then f.rIn.mine = f.rIn.next end end, function()
    plook()
    eq(F.src.__text, "next Defender listed at 5g 00s (yours)")
    ok(hoverText(F):find("\nNext listing (yours), less 1s | 4g 99s  used\n", 1, true), hoverText(F))
  end)
  hooked(function(f) if f.rIn then f.rIn.mine = f.rIn.next + 10000 end end, function()
    plook()
    eq(F.src.__text, "next Defender listed at 5g 00s", "yours is not the next copy: no (yours)")
    ok(hoverText(F):find("\nNext listing, less 1s | 4g 99s  used\n", 1, true), "nor in the hover: " .. hoverText(F))
  end)
  -- two sales of it: still too few
  sales({ { 0, 52000 }, { -1, 52000 } })
  plook()
  ok(hoverText(F):find("\nSales here, middle (2, needs 3) | 5g 20s\n", 1, true), hoverText(F))
  -- three sales of it under the next copy: they set it
  sales({ { 0, 45000 }, { 0, 45000 }, { -1, 46000 } })
  P = plook()
  eq(P.gf.rTerm, "sales"); eq(F.src.__text, "from 3 Defender sales")
  ok(hoverText(F):find("\nLowest of these\nSales here, middle (3) | 4g 50s  used\n", 1, true), hoverText(F))
  hooked(function(f) if f.rIn then f.rIn.salesFrom = "similar" end end, function()
    plook()
    ok(hoverText(F):find("\nSimilar sales, middle (3, not here) | 4g 50s\n", 1, true), hoverText(F))
  end)
  hooked(function(f) if f.j then f.j.rEv = "Solid" end end, function()
    plook()
    eq(F.ev.__text, "Solid evidence", "the pips and words from the judge's rEv")
  end)
  hooked(function(f) f.ev = "Solid"; if f.j then f.j.rEv = "Some" end end, function() -- the estimate Solid, the resale Some
    plook()
    local gold, lit = table.concat({ QF.ui.rgb(QF.ui.C.gold) }, " ", 1, 3), 0
    for _, q in ipairs(F.pips.sq) do
      for _, t in ipairs(frames) do if t.__parent == q and table.concat(t.__color, " ", 1, 3) == gold then lit = lit + 1; break end end
    end
    eq(F.ev.__text, "Some evidence"); eq(lit, 2, "2 pips: the resale's evidence, not the estimate's")
  end)
  -- the estimate's own share of this item + suffix
  local function share(s2, want, grey)
    hooked(function(f) f.rTerm, f.s2 = "fair", s2 end, function()
      plook()
      eq(F.src.__text, want, "s2 " .. s2); eq(F.value.__tc[1], grey and GREY or WHITE, "s2 " .. s2 .. " colour")
    end)
  end
  share(1, "estimate from this item of the Defender")
  share(0.995, "estimate from this item of the Defender")
  share(0.99, "estimate: 99% this item of the Defender, the rest borrowed")
  share(0.5, "estimate: 50% this item of the Defender, the rest borrowed")
  share(0.005, "estimate: 1% this item of the Defender, the rest borrowed")
  share(0.004, "estimate: borrowed, no Defender data on this item", true)
  -- a newer sale under the resale sets it, before any term: its day (on a similar item: said so)
  hooked(function(f) if f.j then f.j.newest, f.j.newestDay, f.j.newestSim = 30000, QF.today() - 1, true end end, function()
    P = plook()
    eq(P.goodX.V, 30000)
    eq(F.value.__text, "3g 00s", "the headline is base (the sale), not r")
    eq(F.src.__text, "last Defender sale on a similar item (" .. os.date("%b %d", (QF.today() - 1) * 86400 + 43200) .. ")")
    ok(hoverText(F):find("Resale | 3g 00s\nLowest of these\nLast sale, similar item, " .. os.date("%b %d", (QF.today() - 1) * 86400
      + 43200) .. " | 3g 00s  used\n", 1, true), hoverText(F))
  end)
  judgeable(false) -- the real newest sale and its day (Core.saleEvidence, gearFair's f.j)
  local fine, err = pcall(function()
    clearLive()
    QF.recordLive(LOFTY, "of the Defender", { 50000, 60000 }, 2)
    sales({ { -2, 30000 } })
    P = plook()
    ok(P.goodX.V < P.goodX.r, "the sale is under the resale")
    eq(F.src.__text, "last Defender sale (" .. os.date("%b %d", (QF.today() - 2) * 86400 + 43200) .. ")")
    ok(hoverText(F):find("Resale | 3g 00s\nLowest of these\nLast sale here, " .. os.date("%b %d", (QF.today() - 2) * 86400 + 43200)
      .. " | 3g 00s  used\n", 1, true), hoverText(F))
    ok(not hoverText(F):find("Sale here (1, needs 3)", 1, true), "the one sale here is the used row: not again in grey: " .. hoverText(F))
  end)
  judgeable(true)
  if not fine then error(err, 0) end
  -- no resale: 58 tall, what to do
  hooked(function(f) f.v = nil end, function()
    plook()
    eq(F.value.__text, "No resale value"); eq(pshown(F.none), true); eq(pshown(F.pips), false)
    eq(F.src.__text, "Nothing of the Defender in 3 days")
    eq(F.__h, 58); eq(fxPlace(), "-242 150")
    ok(not hoverText(F):find("Resale |", 1, true), "no resale: no Resale hover left from the page before")
  end)
  -- a value but no resale (Core.resale's nil, under 1s): no base, so the no-data words (4); a typed price keeps 0.4.2's chip
  hooked(function(f) if f.j then f.j.r = nil end end, function()
    plook()
    eq(pc().head.line.__text, "No good buy: too little data."); eq(pchip(), "No good buy")
    pprice("2", "00", "00", true)
    eq(pchip(), "Nothing passes the rule", "a price typed")
    pprice("", "", "")
  end)
  -- the suffix button: a name cut clear of its arrow is whole in its hover, and so is a whole one (docs/V043_SPEC.md 17.5)
  local function sfxTip() return hoverOf(pc().lookup.sfx) end
  local note = "\nSends | nothing\nPick the suffix to judge: fair value is priced on that suffix first."
  plook("Lofty Legguards of Shadow Protection")
  eq(pc().lookup.sfx.__text, "of Shadow Prot...")
  eq(sfxTip(), "Suffix | of Shadow Protection" .. note)
  plook()
  eq(sfxTip(), "Suffix | of the Defender" .. note)
  plook("Lofty Legguards")
  eq(sfxTip(), "Suffix | Any suffix" .. note)
  plook()
  -- Any suffix keeps 0.4.2's block
  plook("Lofty Legguards")
  eq(F.lbl.__text, "Fair value"); eq(F.__h, 110); eq(pshown(F.ruler), true); eq(pshown(pc().facts), false)
  eq(F.value.__tc[1], WHITE)
  QF.db.sales.F[tostring(LOFTY)] = nil
  QF.fire(QF.onScanDone)
  clearLive()
end)

T("one_suffix_borrowed: the lone listing you'd buy leaves nothing of the suffix: the value is borrowed, and the page says so", function()
  clearLive()
  pprice("", "", "")
  local F = pc().fair
  QF.recordLive(LOFTY, "of the Defender", { 26969 }, 1)
  local P = plook()
  eq(P.gf.own, nil); ok(P.f.own, "the fair value counts the listing")
  eq(pshown(F.borrow), true)
  eq(F.borrow.__text, "Judged as if you buy the only one listed (2g 69s). Nothing of the Defender is left to price it by, so the "
    .. "estimate is borrowed: " .. QF.fairSources(P.gf, true):gsub("^%u", string.lower) .. ".")
  eq(F.src.__text, "estimate: borrowed, no Defender data on this item"); eq(F.value.__tc[1], GREY)
  eq(F.__h, 86); eq(fxPlace(), "-270 122", "FX under an 86-tall F")
  eq(F.borrow.__maxLines, 3, "3 lines with no price math under it"); eq(pshown(F.mathHover), false, "nor its hover")
  local t = slotTexts()
  eq(#t, 5, "Listed, Sold, Competing x2, You: " .. table.concat(t, "; "))
  -- a sale under half the listing: Left out is a 6th row, and its bottom (116) is the inset's room (122 - 6): shown
  sales({ { 0, 10000 } })
  plook()
  t = slotTexts()
  eq(#t, 6, "6 rows: " .. table.concat(t, "; ")); ok(slotOf("|Left out: "), "Left out"); ok(slotOf("You|"), "You")
  QF.db.sales.F[tostring(LOFTY)] = nil
  QF.fire(QF.onScanDone)
  -- the long form up to 3 x 700 px stays (over 2 x 700 px)
  local sources = QF.fairSources
  QF.fairSources = function(_, long) return long and ("mostly similar items "):rep(7) or "short sources" end
  plook()
  QF.fairSources = sources
  ok(F.borrow.__text:find("borrowed: mostly similar items ", 1, true) and #plain(F.borrow.__text) * 6.6 > 1400, F.borrow.__text)
  -- your own copy listed too: the only one by others
  hooked(function(f) if f.j then f.j.copies = 2 end end, function()
    plook()
    ok(F.borrow.__text:find("^Judged as if you buy the only one listed by others %(2g 69s%)%. "), F.borrow.__text)
  end)
  -- a browse row's answer: 3 listed, the cheapest's price only: not the only one, and the others' prices are not known
  QF.recordLive(LOFTY, "of the Defender", { 26969 }, 3)
  plook()
  eq(pshown(F.borrow), false, "3 listed: no line"); eq(F.__h, 44)
  hooked(function(f) f.rTerm = "fair" end, function()
    plook()
    eq(F.src.__text, "estimate: borrowed, the other copies' prices are not known"); eq(F.value.__tc[1], GREY)
  end)
  QF.recordLive(LOFTY, "of the Defender", { 26969 }, 1)
  pprice("2", "69", "69", true)
  eq(pshown(F.borrow), false, "a price typed: the page's own value")
  pprice("", "", "")
  hooked(function(f, price) if price == 26969 then f.v = nil end end, function()
    plook()
    eq(pshown(F.borrow), false, "no value without it: no line"); eq(F.value.__text, "No resale value")
  end)
  clearLive()
  plook()
  eq(PS().f.own, nil); eq(pshown(F.borrow), false, "nothing of it listed: nothing set aside")
  eq(F.value.__tc[1], GREY)
  plook("Lofty Legguards")
  eq(F.value.__tc[1], WHITE, "Any suffix after a grey Resale: the Fair value white")
  plook()
  eq(select(2, hoverText(F):gsub("\nLowest of these\n", "")), 2, "after Any suffix: the Resale hover on F.src too: " .. hoverText(F))
end)

T("one_suffix_facts: Listed, Sold, Competing and You for the Defender", function()
  clearLive()
  pprice("", "", "")
  local t0, snap = W.time, QF.db.snap.F
  -- Listed at the scan, its time; another day: the date too
  W.time = snap.t + 3600
  plook("Lofty Legguards of Magic")
  eq(slotTexts()[1], "Listed|1 by others: 6g 21s (" .. os.date("%H:%M", snap.t) .. " scan)")
  ok(hoverText(pc().facts):find("Listed | 1 by others\nPrices, cheapest first\n6g 21s\nAt your scan | " .. os.date("%H:%M", snap.t)
    .. "\n", 1, true), "a scan's listings: the scan's time, not a check's age: " .. hoverText(pc().facts))
  plook("Lofty Legguards of the Defender")
  eq(slotTexts()[1], "Listed|none by others (" .. os.date("%H:%M", snap.t) .. " scan)")
  local noneTip = hoverText(pc().facts)
  ok(noneTip:find("Listed | none by others\nAt your scan | " .. os.date("%H:%M", snap.t) .. "\nOthers' listings", 1, true)
    and noneTip:find("\nCompeting, this suffix | none by others\n", 1, true), "none by others, in words: " .. noneTip)
  W.time = snap.t + 86400
  plook("Lofty Legguards of Magic")
  ok(hoverText(pc().facts):find("\nAt your scan | " .. os.date("%b %d %H:%M", snap.t) .. "\n", 1, true), "an older scan: " .. hoverText(pc().facts))
  plook()
  eq(slotTexts()[1], "Listed|none by others (" .. os.date("%b %d %H:%M", snap.t) .. " scan)")
  eq(pc().facts.title.__text, "The Defender on this item")
  -- no scan in 3 days: Competing says so; the other suffixes' line and the similar share go with the columns
  W.time = snap.t + 4 * 86400
  plook()
  eq(slotOf("|No scan"), "|No scan in the last 3 days."); eq(pshown(pc().listed.others), false); eq(pshown(pc().listed.share), false)
  local stale = hoverText(pc().facts)
  ok(stale:find("Listed | none by others\nScan | none in 3 days\nOthers' listings", 1, true) and stale:find("\nCompeting, all suffixes | "
    .. "no scan in 3 days\nOther sellers' listings at your last scan", 1, true), "no scan in 3 days, in its hovers: " .. stale)
  W.time = snap.t + 3600
  -- no sales day in db.sales: Sold says how sales are seen
  local houseSales = QF.db.sales.F
  QF.db.sales.F = {}
  QF.fire(QF.onScanDone)
  plook()
  QF.db.sales.F = houseSales
  QF.fire(QF.onScanDone)
  eq(slotOf("Sold|"), "Sold|none seen yet: sales show after two scans a few hours apart")
  ok(hoverText(pc().facts):find("\nSold | none seen yet\nSales show after two of your scans a few hours apart.\n", 1, true), hoverText(pc().facts))
  -- an exact check's answer stays (8): checked; one that found none, from Sell's lows
  plook()
  click(pc().check)
  answer({ res(LOFTY, "of the Defender", 40000), res(LOFTY, "of the Defender", 30000) })
  QF.snipe.target = nil
  eq(slotTexts()[1], "Listed|2 by others: 3g 00s, 4g 00s (checked just now)")
  ok(hoverText(pc().facts):find("Competing, this suffix | 2 by others\nCheapest | 3g 00s\n", 1, true), "the lowest, not the first answered: "
    .. hoverText(pc().facts))
  click(pc().check)
  answer({})
  eq(slotTexts()[1], "Listed|none by others (checked just now)", "a newer check found none")
  eq(slotOf("Competing|"), "Competing|none of the Defender by others", "Competing agrees with Listed")
  W.time = W.time + 30
  QF.fire(QF.onLog, {})
  ok(hoverText(pc().facts):find("Listed | none by others\nChecked | just now\n", 1, true), "under a minute: " .. hoverText(pc().facts))
  W.time = W.time + 90
  QF.fire(QF.onLog, {})
  eq(slotTexts()[1], "Listed|none by others (checked 2 min ago)")
  ok(hoverText(pc().facts):find("Listed | none by others\nChecked | 2 min ago\n", 1, true), "the check's age: " .. hoverText(pc().facts))
  ok(hoverText(pc().facts):find("\nCompeting, this suffix | none by others\n", 1, true), "Competing's hover agrees: " .. hoverText(pc().facts))
  for _, s in ipairs(pc().facts.slots) do
    if pshown(s.val) and s.lbl.__text == "Competing" then eq(hoverOf(s.hov), "Competing, this suffix | none by others", "no Cheapest row") end
  end
  plook()
  eq(slotTexts()[1], "Listed|2 by others: 3g 00s, 4g 00s (checked 2 min ago)", "a new pick forgets it: the answer kept")
  ok(hoverText(pc().facts):find("Listed | 2 by others\nPrices, cheapest first\n3g 00s, 4g 00s\nChecked | 2 min ago\n", 1, true),
    "the answer's age: " .. hoverText(pc().facts))
  click(pc().check)
  answer({})
  QF.snipe.target = nil
  W.time = W.time + 60
  QF.recordLive(LOFTY, "of the Defender", { 30000, 40000 }, 2)
  QF.fire(QF.onLog, {})
  eq(slotTexts()[1], "Listed|2 by others: 3g 00s, 4g 00s (checked just now)", "a newer answer than the none check stands (8)")
  W.time = W.time + 120
  -- yours (the snapshot's own listings: copies less the others'), and more than the prices kept
  hooked(function(f) if f.j then f.j.copies = 3 end; if f.rIn then f.rIn.mine = 45000 end end, function()
    plook()
    eq(slotTexts()[1], "Listed|2 by others: 3g 00s, 4g 00s (checked 2 min ago) · 1 of yours from 4g 50s")
    ok(hoverText(pc().facts):find("\nYours listed | 1\nYour cheapest | 4g 50s\n", 1, true), "Listed's hover: yours: " .. hoverText(pc().facts))
  end)
  QF.recordLive(LOFTY, "of the Defender", { 30000, 31000 }, 12)
  plook()
  eq(slotTexts()[1], "Listed|12 by others: 3g 00s, 3g 10s +10 more (checked just now)")
  ok(hoverText(pc().facts):find("Listed | 12 by others\nPrices, cheapest first\n3g 00s, 3g 10s, +10 more\n", 1, true), hoverText(pc().facts))
  local many = {}
  for i = 1, 10 do many[i] = 9999900 - i end
  QF.recordLive(LOFTY, "of the Defender", many, 40)
  plook()
  local l = pc().facts.slots[1].val.__text
  ok(l:find(" more %(checked just now%)$") and #plain(l) * 6.6 <= 630, "as many prices as fit 630 px: " .. l)
  ok(l:find(" %+31 more %(checked just now%)$"), "9 fit, a 10th would not: " .. l)
  QF.recordLive(LOFTY, "of the Defender", { 30000, 31000 }, 3)
  plook()
  eq(slotTexts()[1], "Listed|3 by others: 3g 00s, 3g 10s +1 more (checked just now)", "one more than shown")
  -- an every-suffix answer without the Defender, older than the Defender's exact answer, does not make it none
  clearLive()
  plook("Lofty Legguards")
  click(pc().check)
  answer({ res(LOFTY, "of Magic", 62100) })
  QF.snipe.target = nil
  W.time = W.time + 60
  plook()
  click(pc().check)
  answer({ res(LOFTY, "of the Defender", 40000), res(LOFTY, "of the Defender", 30000) })
  QF.snipe.target = nil
  eq(slotTexts()[1], "Listed|2 by others: 3g 00s, 4g 00s (checked just now)", "the newer exact answer stands")
  clearLive()
  -- the suffix's id not learned: Check listings now asks every listing (QF.searchKey); that none is Sell's answer for the
  -- item, which no pick forgets: it stays until the next scan or a reload (8)
  local learned = {}
  for k, name in pairs(QF.db.sfxId) do if name == "of the Defender" then learned[k] = name; QF.db.sfxId[k] = nil end end
  QF.recordLive(LOFTY, "of the Defender", { 30000 }, 1)
  W.time = W.time + 60
  plook()
  click(pc().check)
  eq(PS().deal.sell, true, "every listing asked")
  answer({ res(LOFTY, "of Magic", 62100) })
  QF.snipe.target = nil
  eq(slotTexts()[1], "Listed|none by others (checked just now)")
  W.time = W.time + 60
  plook("Lofty Legguards of Magic")
  plook()
  eq(slotTexts()[1], "Listed|none by others (checked 1 min ago)", "an every-listing none outlasts a pick")
  ok(hoverText(pc().facts):find("Listed | none by others\nChecked | 1 min ago\n", 1, true), "the none check's age, not the key's: "
    .. hoverText(pc().facts))
  for k, name in pairs(learned) do QF.db.sfxId[k] = name end
  clearLive()
  -- Sold: the house's sales days (not db.h's), yours over 14 days; a sale at half the middle listing counts, under it not
  QF.recordLive(LOFTY, "of the Defender", { 40000, 60000 }, 2)
  sales({ { -2, 24900 }, { 0, 30000 }, { 0, 30000 }, { 0, 25000 } })
  QF.db.sales.F["10168"] = Core.salesPush(nil, QF.today() - 4, { { p = 10000, g = "0" } })
  QF.fire(QF.onScanDone)
  local name, key = "Lofty Legguards of the Defender", "14928:" .. DEF
  QF.logEvent({ e = "buy", name = name, key = key, amt = 20000, link = resultLink(LOFTY, SFX_ID["of the Defender"], name) })
  QF.logEvent({ e = "post", name = name, key = key, amt = 57000, dep = 0 })
  QF.logEvent({ e = "sold", name = name, amt = 55000 })
  plook()
  local D, span = QF.salesDays("F", QF.today()), 0
  for _, p in ipairs(Core.decode(QF.db.h.F[tostring(LOFTY)])) do if p.d > QF.today() - 14 then span = math.max(span, QF.today() - p.d + 1) end end
  eq(D, 3); ok(span ~= D, "db.h's span differs: " .. span)
  eq(QF.salesDays("F", QF.today() + 13), 1, "another day: its own 14 days")
  local day0, day2 = os.date("%b %d", QF.today() * 86400 + 43200), os.date("%b %d", (QF.today() - 2) * 86400 + 43200)
  local last = QF.ledger().flips[#QF.ledger().flips]
  local want = { "Listed|2 by others: 4g 00s, 6g 00s (checked just now)",
    "Sold|4 seen in 3 scan days, about 1 a day · 1 yours in 14 days, about 1 every 14 days",
    "|5g 70s 00c (yours), 3g 00s 00c ×2, 2g 50s 00c (" .. day0 .. ")",
    "|Left out: 2g 49s 00c (" .. day2 .. "), under half the middle listing (5g 00s 00c)",
    "Competing|2 of the Defender by others, cheapest 4g 00s",
    "|3 by others across all suffixes; usual needs 3 scan days",
    "You|1 finished flip of it, +" .. plain(QF.money(last.profit, "signed")):sub(2) .. " in total; last sold for 5g 70s 00c ("
      .. os.date("%b %d", last.sellT) .. ")." }
  eq(table.concat(slotTexts(), "\n"), table.concat(want, "\n"))
  local tip = hoverText(pc().facts)
  ok(tip:find("\n" .. day2 .. ", left out | 2g 49s\n", 1, true) and tip:find("\nSold | 4 seen, 1 yours\nDays your scans saw sales | 3\nPace | "
    .. "about 1 a day\nYours in 14 days | 1\nYour pace | about 1 every 14 days\n", 1, true), "Sold's hover: every sale with its day: " .. tip)
  ok(tip:find("Others' listings of this item + suffix only. Your own count toward too many copies.", 1, true))
  ok(tip:find("Listed | 2 by others\nPrices, cheapest first\n4g 00s, 6g 00s\nChecked | just now\n \nOthers' listings", 1, true),
    "Listed's hover: every price, cheapest first")
  ok(tip:find("\nEach sale, newest first\n" .. day0 .. ", yours | 5g 70s\n", 1, true), "Sold's hover: yours marked")
  local at0, at2 = tip:find("\n" .. day0 .. " | 3g 00s\n", 1, true), tip:find("\n" .. day2 .. ", left out | 2g 49s\n", 1, true)
  ok(at0 and at2 and at0 < at2, "Sold's hover: newest day first")
  ok(tip:find("\nCompeting, all suffixes | 3 by others\nUsually about | needs 3 scan days\n", 1, true), tip)
  ok(tip:find("Flooded and supply growing in the header count a share of all listings, so they can disagree.", 1, true))
  ok(tip:find("Competing, this suffix | 2 by others\nCheapest | 4g 00s\n", 1, true), "Competing's own: its cheapest: " .. tip)
  ok((tip .. "\n"):find("\nLast sold, " .. os.date("%b %d", last.sellT) .. " | 5g 70s\n", 1, true), "You: the price asked, not the net: " .. tip)
  local youHov, raw
  for _, s in ipairs(pc().facts.slots) do if pshown(s.val) and s.lbl.__text == "You" then youHov = s.hov end end
  local c0 = #calls
  youHov.__scripts.OnEnter(youHov)
  for i = c0 + 1, #calls do local a = calls[i].args; if calls[i].name == "GameTooltip:AddDoubleLine" and a[1] == "Profit in total" then raw = a[2] end end
  eq(raw, QF.ui.signed(last.profit), "Profit in total: signed, in its colour")
  local soldRows, leftRow = {}, nil
  for _, s in ipairs(pc().facts.slots) do if pshown(s.val) and s.lbl.__text == "Sold" then soldRows = tipRows(s.hov) end end
  for _, r in ipairs(soldRows) do if r.l == day2 .. ", left out" then leftRow = r end end
  eq(leftRow and (leftRow.lc .. " " .. leftRow.rc), SEC .. " " .. SEC, "the left-out sale grey both sides")
  ok(hoverText(pc().fair):find("\nOthers sold 3 here, lowest | 2g 50s\n", 1, true), "the estimate's rows: others' sales here: "
    .. hoverText(pc().fair))
  plook("Lofty Legguards of Magic") -- sales days but none of Magic seen: no Pace row
  for _, s in ipairs(pc().facts.slots) do
    if pshown(s.val) and s.lbl.__text == "Sold" then
      eq(hoverOf(s.hov), "Sold | none seen\nDays your scans saw sales | 3\nA sale is a listing gone between two of your scans a few "
        .. "hours apart; yours come from the mail, so the real number is higher.")
    end
  end
  plook()
  -- Competing's all-suffix slot against the usual (as SP.crowd): few; crowding's flooded in the warn colour; none at all
  local crowding, WARN = Core.crowding, table.concat({ QF.ui.rgb("e8b45a") }, " ")
  local function crowdSlot()
    for _, s in ipairs(pc().facts.slots) do if pshown(s.val) and s.val.__text:find(" across all suffixes", 1, true) then return s end end
  end
  local fine, err = pcall(function()
    Core.crowding = function(_, _, now) return { now = now, usual = 7.6, ratio = now / 7.6, few = true } end
    plook()
    eq(plain(crowdSlot().val.__text), "3 by others across all suffixes, under half the usual 8")
    local few = rowOfText(tipRows(crowdSlot().hov), "Now")
    eq(few and (few.r .. " " .. few.rc), "under half " .. WHITE_HEX, "few: white, only flooded warns")
    Core.crowding = function(_, _, now) return { now = now, usual = 1, ratio = now - 0.4, flooded = true } end
    plook()
    eq(plain(crowdSlot().val.__text), "3 by others across all suffixes, about 3x the usual 1: prices may drop")
    eq(table.concat(crowdSlot().val.__tc, " ", 1, 3), WARN, "flooded: the warn colour")
    local nowRow
    for _, r in ipairs(tipRows(crowdSlot().hov)) do if r.l == "Now" then nowRow = r end end
    eq(nowRow and (nowRow.r .. " " .. nowRow.rc), "about 3x, prices may drop e8b45a", "its hover's Now row in the warn colour")
    Core.crowding = function(_, _, now) return { now = now, usual = 2.6, ratio = now / 2.6 } end
    plook()
    eq(plain(crowdSlot().val.__text), "3 by others across all suffixes (usually about 3)", "rounded")
    eq(rowOfText(tipRows(crowdSlot().hov), "Usually about").r, "3", "its hover rounded too")
  end)
  Core.crowding = crowding
  if not fine then error(err, 0) end
  hooked(function(f) f.all = 0 end, function()
    plook()
    eq(plain(crowdSlot().val.__text), "none by others across all suffixes; usual needs 3 scan days")
    eq(tipRows(crowdSlot().hov)[1].r, "none by others", "its hover's title in words")
  end)
  -- yours of another suffix, an expiry of this one and a seen sale at your price on your day: only the seen sale counts
  local mname, mkey = "Lofty Legguards of Magic", "14928:b" .. SFX_ID["of Magic"]
  QF.logEvent({ e = "buy", name = mname, key = mkey, amt = 20000, link = resultLink(LOFTY, SFX_ID["of Magic"], mname) })
  QF.logEvent({ e = "post", name = mname, key = mkey, amt = 60000, dep = 0 })
  QF.logEvent({ e = "sold", name = mname, amt = 58000 })
  QF.logEvent({ e = "buy", name = name, key = key, amt = 20000, link = resultLink(LOFTY, SFX_ID["of the Defender"], name) })
  QF.logEvent({ e = "post", name = name, key = key, amt = 35000, dep = 0 })
  QF.logEvent({ e = "expired", name = name })
  sales({ { -2, 24900 }, { 0, 30000 }, { 0, 30000 }, { 0, 25000 }, { 0, 57000 } })
  plook()
  eq(slotTexts()[2], "Sold|5 seen in 3 scan days, " .. Core.paceText(5, 3) .. " · 1 yours in 14 days, about 1 every 14 days",
    "yours: this suffix only")
  eq(slotTexts()[3], "|5g 70s 00c (yours), 5g 70s 00c, 3g 00s 00c ×2, 2g 50s 00c (" .. day0 .. ")",
    "no expiry; yours apart from a seen sale at its price")
  ok(slotOf("You|"):find(" · you hold 1%.$"), "the copy back from an expiry: " .. slotOf("You|"))
  plook("Lofty Legguards") -- every suffix: 2 finished flips, 1 copy held
  local ht2 = hoverOf(pc().listed.historyHover)
  ok(ht2:find("^Your history | 2 finished flips\n") and ht2:find("\nYou hold | 1$"), "You hold: the copies held, not the flips: " .. ht2)
  sales({ { 0, 57000 }, { 0, 60000 } }) -- a seen sale at your price after yours in the list: yours still first
  plook()
  eq(slotTexts()[3], "|6g 00s 00c, 5g 70s 00c (yours), 5g 70s 00c (" .. day0 .. ")")
  -- its hover in the row's order: one day dearest first, yours first at one price (seen sales are at noon, yours not)
  local soldNow = {}
  for _, s in ipairs(pc().facts.slots) do if pshown(s.val) and s.lbl.__text == "Sold" then soldNow = tipRows(s.hov) end end
  local _, h0 = rowOfText(soldNow, "Each sale, newest first")
  eq(h0 and rowList(soldNow, h0 + 1, h0 + 3), day0 .. " | 6g 00s\n" .. day0 .. ", yours | 5g 70s\n" .. day0 .. " | 5g 70s",
    "Sold's hover: dearest first on a day, as the row")
  eq(soldNow[h0 + 2].lc .. " " .. soldNow[h0 + 2].rc, WHITE_HEX .. " " .. WHITE_HEX, "yours white: only left-out sales are grey")
  -- a cut row never ends inside a price (docs/V043_SPEC.md 0): two days left out under a 30g middle listing
  QF.recordLive(LOFTY, "of the Defender", { 300000, 300000 }, 2)
  sales({ { -1, 124900 }, { -2, 24900 } })
  plook()
  local day1 = os.date("%b %d", (QF.today() - 1) * 86400 + 43200)
  eq(slotOf("|Left out"), "|Left out: 12g 49s 00c (" .. day1 .. ") · 2g 49s 00c (" .. day2 .. "), under half the middle listing (...",
    "cut before the price, not inside it")
  local ht = hoverText(pc().facts)
  ok(ht:find("\n" .. day1 .. ", left out | 12g 49s\n" .. day2 .. ", left out | 2g 49s\nMiddle listing | 30g 00s\n", 1, true),
    "the whole row in its hover: " .. ht)
  ok(ht:find(" Sales under half the middle listing are left out.", 1, true), "the note says why: " .. ht)
  -- a sale 10 days old still counts: 14 days (2)
  sales({ { -10, 300000 } })
  plook()
  local day10 = os.date("%b %d", (QF.today() - 10) * 86400 + 43200)
  ok(hoverText(pc().facts):find("\n" .. day10 .. " | 30g 00s\n", 1, true), "counted 10 days back: " .. hoverText(pc().facts))
  -- the similar column's, other suffixes' and Resale hover's shares are the judge's (gf, the cheapest copy left out),
  -- not the page's fair value's (1, 3, 7)
  hooked(function(f, price) f.s0, f.s1 = price and 0.8 or 0.83, price and 0.17 or 0.14 end, function()
    local P = plook()
    eq(pc().listed.share.__text, "17% of the estimate")
    ok(tipsOf(pc().listed):find("Similar items | 17% of the estimate\n", 1, true), "the similar heading's hover too")
    ok(pc().listed.others.__text:find("They are 80% of the estimate.", 1, true), pc().listed.others.__text)
    local ht = hoverText(pc().fair)
    ok(P.gf.s0 ~= P.f.s0 and ht:find("\nEstimate built from\nOther suffixes | 80%\n", 1, true)
      and ht:find("\nSimilar items %([^\n]*| 17%%\n") and not ht:find(" | 83%", 1, true), "gf's shares, not the page's fair value's: " .. ht)
  end)
  hooked(function(f) f.s1 = 0.005 end, function()
    plook()
    eq(pc().listed.share.__text, "1% of the estimate")
  end)
  -- the history line is FX's You row here: its hover goes with it
  eq(pshown(pc().listed.history), false); eq(pshown(pc().listed.historyHover), false, "no hover over the hidden line")
  plook("Lofty Legguards")
  eq(pshown(pc().listed.historyHover), true, "Any suffix: the line and its hover")
  QF.db.sales.F[tostring(LOFTY)], QF.db.sales.F["10168"] = nil, nil
  QF.fire(QF.onScanDone)
  QF.db.log = {}
  QF.fire(QF.onLog, {})
  -- nor on a one-digit price's first character: "5c" lands on the cut, so the cut backs up to before it
  clearLive()
  sales({ { 0, 990000 }, { 0, 880000 }, { 0, 770000 }, { 0, 660000 }, { 0, 550000 }, { 0, 440000 }, { 0, 330000 }, { 0, 5 } })
  plook()
  eq(slotTexts()[3], "|99g 00s 00c, 88g 00s 00c, 77g 00s 00c, 66g 00s 00c, 55g 00s 00c, 44g 00s 00c, 33g 00s 00c, ...")
  ok(hoverText(pc().facts):find("Sold | 8 seen\nDays your scans saw sales | 1\n", 1, true), "one sales day: " .. hoverText(pc().facts))
  QF.db.sales.F[tostring(LOFTY)] = nil
  QF.fire(QF.onScanDone)
  local t1 = W.time
  W.time = (QF.today() - 13) * 86400 - 1
  QF.logEvent({ e = "buy", name = name, key = key, amt = 20000, link = resultLink(LOFTY, SFX_ID["of the Defender"], name) })
  QF.logEvent({ e = "post", name = name, key = key, amt = 50000, dep = 0 })
  QF.logEvent({ e = "sold", name = name, amt = 48000 })
  W.time = t1
  plook()
  ok(slotOf("Sold|"):find(" · 1 yours in 14 days", 1, true), "booked as yours: " .. slotOf("Sold|"))
  eq(slotOf("|5g"), nil, "but its day is the 15th: not a counted sale")
  QF.db.log = {}
  QF.fire(QF.onLog, {})
  W.time = t0
  clearLive()
end)

T("menu_sold_rows: two-line rows with listed and sold; sold-only suffixes; most sold first", function()
  clearLive()
  local KN = "b" .. SFX_ID["of the Knight"]
  sales({ { 0, 30000, KN }, { -1, 31000, KN }, { 0, 40000 }, { 0, 60000, "b" .. SFX_ID["of Magic"] } })
  local q = QF.db.sales.F[tostring(LOFTY)] -- and a sale of a suffix not met yet (an unnamed key): not a menu row
  QF.db.sales.F[tostring(LOFTY)] = Core.salesPush(q, QF.today(), { { p = 45000, g = "b77777" } })
  QF.fire(QF.onScanDone)
  local bname, bkey = "Lofty Legguards of the Beast", "14928:b" .. SFX_ID["of the Beast"]
  QF.logEvent({ e = "buy", name = bname, key = bkey, amt = 20000, link = resultLink(LOFTY, SFX_ID["of the Beast"], bname) })
  QF.logEvent({ e = "post", name = bname, key = bkey, amt = 65000, dep = 0 })
  QF.logEvent({ e = "expired", name = bname }) -- an expiry is not a sale
  pprice("", "", "")
  plook("Lofty Legguards")
  local SM = pc().sfxMenu
  eq(SM.__shown, true); eq(SM.__w, 360); eq(SM.rows[1].__h, 32, "two-line rows")
  local sm, t = PS().sm, {}
  for i = 1, 7 do t[i] = sm[i].label .. " | " .. tostring(sm[i].meta) end
  eq(table.concat(t, "\n"), table.concat({ "Any suffix | priced on its other suffixes",
    "of the Knight | none listed · 2 sold, middle 3g 05s",
    "of Magic | 1 listed from 6g 21s · 1 sold, middle 6g 00s",
    "of the Defender | none listed · 1 sold, middle 4g 00s",
    "of the Beast | 1 listed from 7g 00s",
    "of the Champion | 1 listed from 6g 45s",
    "Other suffixes of this type | nil" }, "\n"), "most sold, then most listed, then A-Z")
  eq(SM.rows[2].meta.__text, "none listed · 2 sold, middle 3g 05s"); eq(SM.rows[2].tags.__text, "")
  for _, x in ipairs(sm) do ok(x.label ~= "of the Knight" or x.sfx, "Knight once, above the divider") end
  click(SM.rows[2])
  eq(PS().item.sfx, "of the Knight", "a sold-only suffix picks")
  QF.db.sales.F[tostring(LOFTY)] = Core.salesPush(QF.db.sales.F[tostring(LOFTY)], QF.today(), { { p = 45000, g = "0" } })
  QF.fire(QF.onScanDone)
  plook("Lofty Legguards")
  local zero
  for _, x in ipairs(PS().sm) do if x.sfx == "0" then zero = x end end
  eq(zero and zero.label, "No suffix", "a no-suffix key on a suffixed item")
  QF.db.sales.F[tostring(LOFTY)] = nil
  QF.fire(QF.onScanDone)
  QF.db.log = {}
  QF.fire(QF.onLog, {})
end)

T("risky_scope: one suffix's Risky says all suffixes for the sell-through reason only", function()
  local h = QF.db.h.F[tostring(LOFTY)]
  local pts = Core.decode(h)
  for _, p in ipairs(pts) do p.early, p.late = 0, 0 end
  pts[#pts].late = 6 -- 6 listings gone at their time, none early: sell-through 1/8
  QF.db.h.F[tostring(LOFTY)] = Core.encode(pts)
  pprice("", "", "")
  local H = pc().head
  plook()
  eq(H.risky.__shown, true); eq(hoverOf(H.risky), "Risky\nListings sold | 13%\nScans | 6\nMeasured over | all suffixes")
  plook("Lofty Legguards")
  eq(hoverOf(H.risky), "Risky\nListings sold | 13%\nScans | 6", "Any suffix: no scope row")
  local name, key = "Lofty Legguards of the Defender", "14928:" .. DEF
  for _ = 1, 2 do
    QF.logEvent({ e = "buy", name = name, key = key, amt = 50000, link = resultLink(LOFTY, SFX_ID["of the Defender"], name) })
    QF.logEvent({ e = "post", name = name, key = key, amt = 40000, dep = 0 })
    QF.logEvent({ e = "sold", name = name, amt = 40000 })
  end
  plook()
  eq(hoverOf(H.risky), "Risky\nFlips that lost money | 2 of 2", "the flips reason is this name's: no scope")
  QF.db.h.F[tostring(LOFTY)] = h
  QF.db.log = {}
  QF.fire(QF.onLog, {})
end)

T("price_math_alone: a market gate blocks one suffix: the rule's price math, grey, under the headline; never armed", function()
  clearLive()
  pprice("", "", "")
  local inner, supply, judgeX, letters, dmp = QF.fair, QF.supplyOf, Core.judgeX, G.C_CVar.GetCVarBool, QF.db.opt.defaultMinProfit
  local sources = QF.fairSources
  local tweak, s0, s1 = {}, { known = true }, {}
  QF.fair = function(...)
    local f = inner(...)
    if f.j then for k, v in pairs(tweak) do f.j[k] = v end end
    return f
  end
  QF.supplyOf = function() return s0, s1 end
  local F, H = pc().fair, pc().head
  local fine, err = pcall(function()
    local n0 = sent()
    tweak.newest, tweak.newestDay, tweak.copies, tweak.yoursBad = 54000, QF.today(), 1, false -- V 5g 40s, under the resale
    local P = plook()
    local X, mp = P.good, P.rule.minProfit
    ok(X and X > 0 and mp > 0, "passing: Good buy up to is the price math")
    eq(P.alone, X, "QF.goodBuy's 4th return: the same math on V, ungated")
    eq(pshown(F.math), false, "a good buy: no line"); eq(pshown(F.mathHover), false); eq(F.__h, 44)
    local function line(reason)
      return "Price math alone: up to about " .. QF.money(X, "table") .. " for " .. QF.money(mp, "table") .. " profit (blocked: "
        .. reason .. ")."
    end
    local function shows(reason, msg)
      P = plook()
      eq(P.good, nil, msg); eq(P.alone, X, msg)
      eq(F.math.__text, line(reason), msg)
      eq(pshown(F.math), true, msg); eq(pshown(F.mathHover), true, msg)
    end
    -- each market gate, in the Blocked line's words with its scope
    tweak.copies = 3
    shows("too many copies listed: 3 (at most 2)", "listed")
    eq(H.line.__text, "Blocked: too many copies listed: 3 (at most 2).")
    tweak.copies = 1
    s0 = { known = true, ratio = 2 }
    QF.db.opt.defaultMinProfit = mp * 3 -- the rule in use is the matching saved search's, not the default rule
    shows("flooded (all suffixes)", "flooded")
    QF.db.opt.defaultMinProfit = dmp
    eq(H.line.__text, "Blocked: flooded (all suffixes).")
    eq(F.__h, 60, "one line: F 16 taller"); eq(fxPlace(), "-244 148", "FX under it: 7 rows still fit")
    eq(F.math.__points[#F.math.__points][5], -38, "under the headline")
    local gr, gg, gb = QF.ui.rgb("5fe08f")
    local tc = F.math.__tc
    eq(tc[1], GREY, "grey, as F.src"); ok(not (tc[1] == gr and tc[2] == gg and tc[3] == gb), "not the good buy green")
    eq(hoverOf(F.mathHover), "Price math alone | " .. tm(X) .. "\nAt resale | 5g 40s\nGood buy up to with the market checks left out, "
      .. "still meeting the rule above. Check listings now does not get Buy ready at it.")
    local facts = QF.factsFor -- no vendor bar on the price math (15): an X under 1.25 x the vendor price still shows
    QF.factsFor = function(...) local fx = facts(...); fx.vendor = 40000; return fx end
    P = plook()
    QF.factsFor = facts
    ok(P.alone and P.alone <= Core.BAR.vendor * 40000, "X under 1.25 x vendor: " .. tostring(P.alone))
    eq(pshown(F.math), true, "X under 1.25 x vendor still shows")
    s0 = { known = true, growth = 2 }
    shows("supply growing (all suffixes)", "growing")
    s0, s1 = { known = true }, { floorR = 0.5 }
    shows("prices sliding (all suffixes)", "sliding")
    s0, s1 = { known = false }, {}
    shows("too little data (all suffixes)", "known")
    Core.judgeX = function(...) local x = judgeX(...); x.fresh = false; return x end
    shows("no recent scan", "known with no scan in 3 days: no scope")
    Core.judgeX = judgeX
    s0, tweak.yoursBad = { known = true }, true
    shows("yours did not sell", "yours")
    tweak.copies, tweak.copyCap, tweak.yoursBad = 999, 30, false
    shows("too many copies listed: 999 (at most 19)", "the longest reason")
    eq(F.__h, 60, "107 characters in letters: one line")
    G.C_CVar.GetCVarBool = function() return false end -- coin icons, as in game: 111 characters, over 716 px
    shows("too many copies listed: 999 (at most 19)", "the longest reason, coin icons")
    eq(F.__h, 70, "two lines: F 26 taller"); eq(fxPlace(), "-254 138", "7 rows still fit")
    G.C_CVar.GetCVarBool = letters
    tweak.copies, s1 = 1000, { floorR = 0.5 } -- 51 characters: the Blocked line is cut, and its hover ends with the whole line
    plook()
    local lt, whole = hoverOf(over(H.line)), "\nBlocked: too many copies listed: 1000 (at most 19)."
    ok(H.line.__text:find("%.%.%.$") and lt:find("\nAlso failing\n", 1, true) and lt:sub(-#whole) == whole,
      "the whole line last in its hover, after Also failing: " .. lt)
    s1 = {}
    -- with a price typed: the page's Good buy up to is the typed one's; the line stays
    tweak.copyCap = nil
    tweak.copies = 3
    pprice("2", "00", "00", true)
    P = PS()
    eq(P.v.gate, "listed"); eq(P.goodX.V, 54000)
    eq(F.math.__text, line("too many copies listed: 3 (at most 2)"), "a typed price")
    local outer = QF.fair -- the typed price's own f (P.f), not the cheapest copy's: X from its V
    QF.fair = function(hk, id, c, price, fx) local f = outer(hk, id, c, price, fx); if price == 20000 and f.j then f.j.newest = 55000 end; return f end
    pprice("2", "00", "00", true)
    QF.fair = outer
    P = PS()
    eq(P.goodX.V, 55000); ok(P.alone and P.alone > X, "X from P.f's V: " .. tostring(P.alone))
    ok(F.math.__text:find("up to about " .. QF.money(P.alone, "table") .. " for", 1, true), F.math.__text)
    pprice("8", "00", "00", true) -- over the limit: the header says so, the market gate still blocks Good buy up to
    eq(PS().v.gate, "price"); eq(PS().goodGate, "listed")
    eq(F.math.__text, line("too many copies listed: 3 (at most 2)"), "a typed price over the limit")
    eq(pshown(F.math), true, "a typed price over the limit")
    pprice("", "", "")
    -- with the borrowed line: under it
    QF.recordLive(LOFTY, "of the Defender", { 26969 }, 1)
    shows("too many copies listed: 3 (at most 2)", "borrowed")
    eq(pshown(F.borrow), true)
    eq(F.borrow.__maxLines, 2, "the borrowed line in 2 lines")
    ok(#plain(F.borrow.__text) * 6.6 <= 1400, "fits 2 x 700 px: " .. F.borrow.__text)
    eq(F.math.__points[#F.math.__points][5], -66, "under the borrowed line")
    eq(F.__h, 88); eq(fxPlace(), "-272 120")
    eq(#slotTexts(), 5, "FX keeps its You row"); ok(slotOf("You|"), "the You row")
    sales({ { 0, 10000 } }) -- a 6th row (Left out) past the room (114): it hides the You row (15)
    plook()
    eq(#slotTexts(), 5, table.concat(slotTexts(), "; ")); ok(slotOf("|Left out: ") and not slotOf("You|"), "Left out, no You")
    QF.db.sales.F[tostring(LOFTY)] = nil
    QF.fire(QF.onScanDone)
    QF.fairSources = function() return ("mostly similar items "):rep(7) end -- the whole text over 2 x 700 px, under 3
    plook()
    local b = F.borrow.__text
    local bt = hoverOf(F.borrowHover)
    ok(b:find("%.%.%.$") and #plain(b) * 6.6 <= 1400 and bt:find("^The only one listed by others | 2g 69s\nEstimate built from\n"),
      "cut to 2 lines, what it says in its hover: " .. b .. " / " .. bt)
    ok(bt:find("\nNothing of the Defender is left to price it by, so the estimate is borrowed.$"), bt)
    hooked(function(f, price) if price and f.rIn then f.rIn.next = 31000 end end, function()
      plook()
      ok(hoverOf(F.borrowHover):find("^The only one listed by others | 2g 69s\n"), "the copy you'd buy, not the next after it: "
        .. hoverOf(F.borrowHover))
    end)
    hooked(function(f, price) -- the estimate's layers (the copy left out), not the page's
      if price then f.layer, f.s2, f.s1, f.s0 = "similar", 0, 0.9, 0.1 else f.layer, f.s2, f.s1, f.s0 = "similar", 0, 0.6, 0.4 end
    end, function()
      plook()
      local rows = tipRows(F.borrowHover)
      eq(rows[3] and rows[3].r, "90%", "the estimate's: " .. rowsText(rows))
    end)
    QF.fairSources = function(_, long) return long and ("mostly similar items "):rep(7) or "short sources" end
    plook()
    ok(F.borrow.__text:find("borrowed: short sources.", 1, true), "over 2 x 700 px: the short form first: " .. F.borrow.__text)
    eq(F.borrowTip, nil, "it fits: no older whole text in its hover")
    QF.fairSources = sources
    clearLive()
    -- hidden: Any suffix and No suffix, each after a page that showed it (goods: the Ledger's Fair now test)
    P = plook("Lofty Legguards")
    eq(P.one, false); eq(pshown(F.math), false, "Any suffix"); eq(pshown(F.mathHover), false)
    eq(pshown(F.borrow), false, "Any suffix after a borrowed page: no borrowed line")
    shows("too many copies listed: 3 (at most 2)", "again")
    P = plook("Plain Boots")
    eq(P.item.sfx, "0"); eq(pshown(F.math), false, "No suffix")
    -- hidden: a gate before the market's, a block with no price math, the profit check, a price typed over Good buy up to
    tweak.cls = "horrible"
    P = plook()
    eq(P.goodGate, "suffix"); eq(P.alone, X); eq(pshown(F.math), false, "a bad suffix is not a market gate"); eq(F.__h, 44)
    tweak.cls, tweak.q = "unknown", 2
    P = plook()
    eq(P.goodGate, "unknown"); eq(P.alone, X); eq(pshown(F.math), false, "too little suffix data is not a market gate")
    tweak.cls, tweak.q, tweak.rEv = nil, nil, "Thin"
    P = plook()
    eq(P.goodGate, "evidence"); eq(P.alone, X); eq(pshown(F.math), false, "thin evidence is not a market gate")
    tweak.rEv = nil
    tweak.newest = 100 -- V 1s: no price leaves the profit
    P = plook()
    eq(P.goodGate, "listed"); eq(P.alone, nil); eq(pshown(F.math), false, "blocked, but no price math")
    tweak.copies = 1
    P = plook()
    eq(P.goodGate, "profit"); eq(pshown(F.math), false, "the profit check itself")
    tweak.newest = 54000
    pprice("8", "00", "00", true)
    eq(PS().v.gate, "price"); eq(PS().good, X); eq(pshown(F.math), false, "the price check: Good buy up to stands")
    pprice("", "", "")
    -- Check listings now on a blocked page: Buy is never ready, not even under the price math
    s0 = { known = true, ratio = 2 }
    shows("flooded (all suffixes)", "flooded again")
    eq(sent(), n0, "every repaint above sent nothing")
    local q = count("C_AuctionHouse.SendSearchQuery")
    click(pc().check)
    eq(count("C_AuctionHouse.SendSearchQuery"), q + 1, "one item search")
    eq(PS().deal.row.min, 0, "armed up to Good buy up to only: none")
    answer({ res(LOFTY, "of the Defender", X - 1000) })
    eq(QF.snipe.target, nil, "a copy under the price math: not armed")
    eq(pc().status.__text, "Checked. Nothing at a price that passes your rule.")
  end)
  QF.fair, QF.supplyOf, Core.judgeX, G.C_CVar.GetCVarBool, QF.db.opt.defaultMinProfit = inner, supply, judgeX, letters, dmp
  QF.fairSources = sources
  QF.snipe.target = nil
  pprice("", "", "")
  clearLive()
  plook()
  if not fine then error(err, 0) end
end)

-- docs/V043_SPEC.md 17.7: the Resale hover's rows, money, notes, stale state and widths
local function resaleRows() return tipRows(over(pc().fair.lbl)) end

T("hover_resale_order: candidates low to high, the used one green and first; not used grey and last; layers by share", function()
  clearLive()
  pprice("", "", "")
  QF.recordLive(LOFTY, "of the Defender", { 26969, 50000 }, 2) -- the cheapest set aside: a second note sentence
  local function rin(t) return function(f) if f.rIn then for k, v in pairs(t) do f.rIn[k] = v end end; for k, v in pairs(t.f or {}) do f[k] = v end end end
  -- the Tiger: Sales used and first, then Estimate, then Next
  hooked(rin({ fair = 39000, sale = 33500, ns = 3, salesFrom = "item", next = 62500, mine = false, f = { rTerm = "sales" } }), function()
    plook()
    local rows = resaleRows()
    eq(rowList(rows, 2, 5), "Lowest of these\nSales here, middle (3) | 3g 35s  used\nEstimate | 3g 90s\nNext listing, less 1s | 6g 24s")
    eq(rows[3].lc .. " " .. rows[3].rc .. " " .. rows[4].lc .. " " .. rows[4].rc, PLUS .. " " .. PLUS .. " " .. WHITE_HEX .. " " .. WHITE_HEX,
      "the used row green both sides, the rest white")
    eq(rows[2].lc, GOLD, "a gold header")
    eq(rows[1].kind .. " " .. rows[1].lc, "D " .. GOLD, "the title: Resale and its value, gold")
  end)
  -- yours next; a tie: the used one first, then Estimate, Sales, Next
  hooked(rin({ fair = 49900, sale = 52000, ns = 3, salesFrom = "item", next = 50000, mine = 50000, f = { rTerm = "next" } }), function()
    plook()
    eq(rowList(resaleRows(), 2, 5), "Lowest of these\nNext listing (yours), less 1s | 4g 99s  used\nEstimate | 4g 99s\n"
      .. "Sales here, middle (3) | 5g 20s", "a tie: the used one first")
  end)
  hooked(rin({ fair = 49900, sale = 49900, ns = 4, salesFrom = "item", next = 50000, mine = false, f = { rTerm = "fair" } }), function()
    plook()
    eq(rowList(resaleRows(), 3, 5), "Estimate | 4g 99s  used\nSales here, middle (4) | 4g 99s\nNext listing, less 1s | 4g 99s",
      "a three-way tie: used, then Sales, then Next")
  end)
  -- not used: after the candidates even when lower, grey both sides
  hooked(rin({ fair = 39000, sale = 10000, ns = 2, salesFrom = "item", next = 62500, mine = false, f = { rTerm = "fair" } }), function()
    plook()
    local rows = resaleRows()
    eq(rowList(rows, 3, 6), "Estimate | 3g 90s  used\nNext listing, less 1s | 6g 24s\nSales here, middle (2, needs 3) | 1g 00s\nFair value | "
      .. tm(PS().f.v), "a sale too few: after the candidates, before Fair value")
    eq(rows[5].lc .. " " .. rows[5].rc, SEC .. " " .. SEC, "not used: grey")
  end)
  hooked(rin({ fair = 39000, sale = 13100, ns = 1, salesFrom = "similar", next = 62500, mine = false, f = { rTerm = "fair" } }), function()
    plook()
    ok(rowOfText(resaleRows(), "Similar sale (1, not here)"), rowList(resaleRows(), 1, 20))
  end)
  -- a newer sale under the resale (on a similar item) is used over the term's
  hooked(function(f)
    rin({ fair = 56100, next = 62500, mine = false, ns = false, f = { rTerm = "fair" } })(f)
    if f.j then f.j.newest, f.j.newestDay, f.j.newestSim = 20000, QF.today() - 1, true end
  end, function()
    plook()
    local rows = resaleRows()
    eq(rowList(rows, 1, 5), "Resale | 2g 00s\nLowest of these\nLast sale, similar item, " .. os.date("%b %d", (QF.today() - 1) * 86400 + 43200)
      .. " | 2g 00s  used\nEstimate | 5g 61s\nNext listing, less 1s | 6g 24s")
    eq(rows[4].lc, WHITE_HEX, "the estimate white: the sale set it")
  end)
  -- the next copy at the Estimate's own price: both rows
  hooked(function(f)
    rin({ fair = 50000, sale = 50000, ns = 3, salesFrom = "item", next = 50000, mine = false, f = { rTerm = "fair" } })(f)
  end, function()
    plook()
    ok(rowOfText(resaleRows(), "Next listing, less 1s") and rowOfText(resaleRows(), "Estimate"), rowList(resaleRows(), 1, 8))
  end)
  -- a tie of rows not used: Estimate, Sales, Next (17.5); a middle of two sales' half copper ties at its floor
  hooked(function(f)
    rin({ fair = 49900, sale = 49900.5, ns = 3, salesFrom = "item", next = 50000, mine = false, f = { rTerm = "fair" } })(f)
    if f.j then f.j.newest, f.j.newestDay, f.j.newestSim = 20000, QF.today() - 1, true end
  end, function()
    plook()
    eq(rowList(resaleRows(), 4, 6), "Estimate | 4g 99s\nSales here, middle (3) | 4g 99s\nNext listing, less 1s | 4g 99s",
      "after the used Last sale: " .. rowList(resaleRows(), 1, 8))
  end)
  -- the layers by share, the main one on a tie; Fair value from the page's value, not the estimate's
  hooked(function(f, price)
    f.layer, f.s2, f.s1, f.s0, f.mid, f.nsim, f.simRange = "similar", 0.09, 0.81, 0.10, 12345, 4, "req. 50-55"
    if not price then f.v = f.v and f.v + 1234 end
  end, function()
    local P = plook()
    local rows = resaleRows()
    local _, at = rowOfText(rows, "Estimate built from")
    eq(rows[at + 1].l .. " | " .. rows[at + 1].r, "Similar items (4, req. 50-55) | 81%")
    ok(not rowOfText(rows, "Scaled to"), "the similar layer: no Scaled to: " .. rowList(rows, 1, 30))
    eq(rowList(rows, at + 2, at + 4), "Other suffixes | 10%\nThis item | 9%\nSimilar items' middle | 1g 23s", "largest share first, "
      .. "then the main layer's middle in the page's money")
    ok(P.f.v ~= P.gf.v and rowOfText(rows, "Fair value").r == tm(P.f.v), "Fair value: the page's, not the estimate's")
    ok(rows[#rows].l:find(" Fair value counts every copy; the estimate leaves out the cheapest, the one you'd buy.$"), rows[#rows].l)
    pprice("2", "00", "00", true)
    rows = resaleRows()
    eq(rows[#rows].l, "Resale is the lowest of these, rounded down to the silver.", "a typed price: the second sentence goes")
    ok(rowOfText(rows, "Fair value"), "a typed price: Fair value stays: " .. rowList(rows, 1, 30))
    pprice("", "", "")
  end)
  -- a layer under 1% is left out, the main one always shows; a tie: the main layer first
  hooked(function(f) f.layer, f.s2, f.s1, f.s0 = "similar", 0.004, 0.896, 0.1 end, function()
    plook()
    local rows = resaleRows()
    local _, at = rowOfText(rows, "Estimate built from")
    eq(rows[at + 1].r .. ", " .. rows[at + 2].l .. " | " .. rows[at + 2].r, "90%, Other suffixes | 10%")
    ok(not rowOfText(rows, "This item"), "0.4%: no row: " .. rowList(rows, 1, 30))
  end)
  hooked(function(f) f.layer, f.s2, f.s1, f.s0 = "similar", 0.007, 0.893, 0.1 end, function()
    plook()
    eq((rowOfText(resaleRows(), "This item") or {}).r, "1%", "0.7% shows as 1%: " .. rowList(resaleRows(), 1, 30))
  end)
  hooked(function(f) f.layer, f.s2, f.s1, f.s0 = "similar", 0.45, 0.45, 0.1 end, function()
    plook()
    local rows = resaleRows()
    local _, at = rowOfText(rows, "Estimate built from")
    ok(rows[at + 1].l:find("^Similar items %(") and rows[at + 2].l == "This item", "a tie: the main layer first: " .. rowList(rows, at, at + 3))
  end)
  -- the estimate's layers (the copy you'd buy left out), not the page's; a tie of the others: similar, then other suffixes
  hooked(function(f, price)
    if price then f.layer, f.s2, f.s1, f.s0 = "item", 0.8, 0.1, 0.1 else f.layer, f.s2, f.s1, f.s0 = "item", 0.5, 0.3, 0.2 end
  end, function()
    plook()
    local rows = resaleRows()
    local _, at = rowOfText(rows, "Estimate built from")
    eq(at and (rows[at + 1].l .. " | " .. rows[at + 1].r .. " / " .. rows[at + 3].l .. " | " .. rows[at + 3].r), "This item | 80% / Other suffixes | 10%",
      rowList(rows, 1, 30))
    ok(rows[at + 2].l:find("^Similar items %("), rowList(rows, 1, 30))
  end)
  -- two unsold posts the value used: the lower one's price
  hooked(function(f)
    f.key = setmetatable({ outs = { { out = "expired", ask = 50000 }, { out = "expired", ask = 40000 } } }, { __index = f.key })
    f.own = setmetatable({ ne = 2 }, { __index = f.own })
  end, function()
    plook()
    local r = rowOfText(resaleRows(), "Kept under your 2 unsold posts")
    eq(r and r.r, "4g 00s", "the cheaper unsold post: " .. rowList(resaleRows(), 1, 30))
  end)
  -- one sale of yours and one unsold post: the singular labels, the page's money
  hooked(function(f)
    f.key = setmetatable({ outs = { { out = "sold", ask = 57050 }, { out = "expired", ask = 40000 }, { out = "seen", ask = 45000 } } },
      { __index = f.key })
    f.own = setmetatable({ ne = 1 }, { __index = f.own })
  end, function()
    plook()
    local rows = resaleRows()
    eq((rowOfText(rows, "You sold 1 here") or {}).r, "5g 70s", rowList(rows, 1, 30))
    eq((rowOfText(rows, "Kept under your unsold post") or {}).r, "4g 00s", rowList(rows, 1, 30))
    eq((rowOfText(rows, "Others sold 1 here") or {}).r, "4g 50s", rowList(rows, 1, 30))
  end)
  hooked(function(f) -- two of yours: the count and the lowest
    f.key = setmetatable({ outs = { { out = "sold", ask = 60000 }, { out = "sold", ask = 57050 } } }, { __index = f.key })
  end, function()
    plook()
    eq((rowOfText(resaleRows(), "You sold 2 here, lowest") or {}).r, "5g 70s", rowList(resaleRows(), 1, 30))
  end)
  -- borrowed: the title's value grey
  clearLive()
  plook()
  eq(resaleRows()[1].rc, SEC, "borrowed: grey, as the page's value")
  QF.recordLive(LOFTY, "of the Defender", { 26969, 50000 }, 2)
  plook()
  eq(resaleRows()[1].rc, WHITE_HEX, "the next copy's: white")
  clearLive()
end)

T("hover_money: the page's money in every hover: from 1g no copper, under 1g copper, from 100g whole gold", function()
  clearLive()
  pprice("", "", "")
  QF.recordLive(LOFTY, "of the Defender", { 4412, 26969, 1500000 }, 3)
  sales({ { 0, 1500000 }, { 0, 4412 }, { -1, 26969 } })
  hooked(function(f)
    if f.rIn then f.rIn.fair, f.rIn.next, f.rIn.mine, f.rIn.sale, f.rIn.ns, f.rIn.salesFrom = 1500000, 4512, false, 5212, 3, "item" end
    f.rTerm = "next"
    if f.j and f.rIn then f.j.r = Core.resale(f.rIn); f.j.newest = f.j.r end -- the judge's resale from these terms: 44s 00c
  end, function()
    plook()
    local rows = resaleRows()
    eq(rowOfText(rows, "Estimate").r, "150g", "100g or more: whole gold")
    eq(rowOfText(rows, "Next listing, less 1s").r, "44s 00c  used", "under 1g: the used row at the value Resale took")
    eq(rows[1].l .. " | " .. rows[1].r, "Resale | 44s 00c", "the title's value, as the used row's")
    eq(rowOfText(rows, "Sales here, middle (3)").r, "52s 12c", "under 1g, not used: silver and copper")
    local all = hoverText(pc().fair) .. "\n" .. hoverText(pc().facts) .. "\n" .. tipsOf(pc().listed)
    ok(all:find("\nPrices, cheapest first\n44s 12c, 2g 69s, 150g\n", 1, true), "Listed: " .. all)
    local d0, d1 = os.date("%b %d", QF.today() * 86400 + 43200), os.date("%b %d", (QF.today() - 1) * 86400 + 43200)
    ok(all:find("\n" .. d0 .. " | 150g\n", 1, true) and all:find("\n" .. d0 .. ", left out | 44s 12c\n", 1, true)
      and all:find("\n" .. d1 .. " | 2g 69s\n", 1, true), "Sold: " .. all)
    ok(not all:find("%d+g %d+s %d+c"), "no copper from 1g anywhere: " .. all)
  end)
  QF.db.sales.F[tostring(LOFTY)] = nil
  QF.fire(QF.onScanDone)
  clearLive()
end)

T("hover_listed_order: one suffix on two link parts (each sorted in the scan): Listed's prices cheapest first, Competing's the lowest", function()
  clearLive()
  pprice("", "", "")
  local hk, s0 = tostring(LOFTY), QF.db.snap.F.i[tostring(LOFTY)]
  local g = Core.snapDecode(s0)
  g.b90001, g.b90002 = { 50000 * 4, 90000 * 4 }, { 30000 * 4 } -- the lowest not first in the key's prices
  for _, part in ipairs({ "b90001", "b90002" }) do QF.learnSuffix("Lofty Legguards of the Defender", "Lofty Legguards", nil, hk .. ":" .. part) end
  QF.db.snap.F.i[hk] = Core.snapEncode(g)
  QF.fairChanged()
  plook()
  local t = tipsOf(pc().facts)
  ok(t:find("Listed | 3 by others\nPrices, cheapest first\n3g 00s, 5g 00s, 9g 00s\n", 1, true), "Listed: " .. t)
  ok(t:find("Competing, this suffix | 3 by others\nCheapest | 3g 00s\n", 1, true), "Competing: the lowest: " .. t)
  local P = plook("Lofty Legguards")
  local at
  for i, x in ipairs(P.lsRows) do if x.name == "of the Defender" then at = i end end
  eq(at and at <= 3 and rowList(tipRows(pc().listed.sfxRows[at]), 1, 1), "of the Defender | from 3g 00s", "a Listed row: the lowest")
  QF.db.snap.F.i[hk] = s0
  QF.fairChanged()
end)

local function chars(s) return #plain((s or ""):gsub("|T.-|t", "##")) end -- PriceUI's chars(): a coin icon counts 2
local function kindOf(r) -- T, D, H (gold header), W (white wrapped), N (grey note), G (gap), hint
  if r.kind ~= "L" then return r.kind end
  if r.l:find("^Right%-click") then return "hint" end
  if r.l == " " then return "G" end
  if r.lc == GOLD and not r.wrap then return "H" end
  if r.lc == SEC and r.wrap then return "N" end
  if r.lc == WHITE_HEX and r.wrap then return "W" end
  return "?"
end
local function pageHovers() -- every shown hover under Price check, its rows
  local t = {}
  for _, f in ipairs(frames) do
    if f.__scripts.OnEnter and under(f, pc()) and pshown(f) then
      local rows = tipRows(f)
      if #rows > 0 then t[#t + 1] = rows end
    end
  end
  return t
end
local function eachState(fn) -- E O A N G Pt (inventory.md), and one suffix with a price and blocked: fn(name, hovers)
  clearLive()
  pprice("", "", "")
  penter("")
  fn("E", pageHovers())
  QF.recordLive(LOFTY, "of the Defender", { 26969, 50000 }, 2)
  sales({ { 0, 52000 }, { -1, 4412 }, { -2, 1500000 } })
  plook()
  fn("O", pageHovers())
  pprice("2", "00", "00", true)
  fn("O, a price", pageHovers())
  pprice("", "", "")
  local supply = QF.supplyOf
  QF.supplyOf = function() return { known = true, ratio = 2 }, { floorR = 0.5 } end
  hooked(function(f) if f.j then f.j.copies = 3 end end, function() plook(); fn("O, blocked", pageHovers()) end)
  QF.supplyOf = supply
  plook("Lofty Legguards")
  fn("A", pageHovers())
  plook("Plain Boots")
  fn("N", pageHovers())
  local GOODS = 118
  W.items[GOODS] = W.items[GOODS] or { name = "Minor Healing Potion", vendor = 1, ilvl = 5, req = 1 }
  QF.db.names[GOODS] = "Minor Healing Potion"
  QF.db.snap.F.i[tostring(GOODS)] = Core.snapEncode({ ["0"] = { 500 * 4 + 2, 600 * 4 + 2 } })
  QF.fairChanged()
  penter("Minor Healing Potion")
  fn("G", pageHovers())
  QF.db.snap.F.i["p:1234"] = Core.snapEncode({ ["0"] = { 40000 * 4 + 2, 50000 * 4 + 2, 60000 * 4 + 2, 70000 * 4 + 2 } })
  QF.db.h.F["p:1234"] = Core.encode({ pt(QF.today() - 1, 50000), pt(QF.today(), 40000) })
  QF.fairChanged()
  QF.showPrice({ key = "p:1234", name = "Some Pet" })
  fn("Pt", pageHovers())
  QF.db.snap.F.i["p:1234"], QF.db.h.F["p:1234"] = nil, nil
  QF.db.sales.F[tostring(LOFTY)] = nil
  QF.fire(QF.onScanDone)
  clearLive()
  penter("Lofty Legguards of the Defender")
end

T("hover_check_ready: Check listings now's hover: Buy gets ready at the good price; blocked with no price typed, not ready", function()
  local seen, good, grey = {}, nil, nil
  eachState(function(state)
    if state == "O" or state == "O, blocked" then
      seen[#seen + 1] = state .. ": " .. (hoverOf(pc().check):match("\n(Buy[^\n]*)") or "none")
      if state == "O" then good = PS().good end
      local b, rows = rowOfText(tipRows(pc().check), "Buy"), tipRows(pc().check)
      if state == "O, blocked" then grey = b and (b.lc .. " " .. b.rc) .. " " .. rows[#rows].l end
    end
  end)
  eq(grey, SEC .. " " .. SEC .. " One item search.", "not ready: grey; the note without Buy")
  ok(good and good > 0, "O passes")
  eq(table.concat(seen, "; "), "O: Buy ready in Snipe up to | " .. tm(good or 0) .. "; "
    .. "O, blocked: Buy | not ready: no price passes your rule", "the Buy line")
end)

T("hover_notes_last: in every state each hover's note is last but the hint, one at most, a gap before it under a header", function()
  local seen = 0
  eachState(function(state, hovers)
    ok(#hovers > 0, state .. ": hovers")
    for _, rows in ipairs(hovers) do
      seen = seen + 1
      local kinds, n, h = {}, 0, false
      for i, r in ipairs(rows) do
        kinds[i] = kindOf(r)
        if kinds[i] == "N" then n = n + 1 elseif kinds[i] == "H" then h = true end
      end
      local k = table.concat(kinds, " ")
      local where = state .. ": [" .. k .. "] " .. rowsText(rows)
      ok(not k:find("?", 1, true), "every line a known kind: " .. where)
      ok(n <= 1, "one note at most: " .. where)
      for i = 1, #kinds - 1 do ok(kinds[i] ~= "hint", "the hint last: " .. where) end
      local last = kinds[#kinds] == "hint" and #kinds - 1 or #kinds
      if n == 1 then ok(kinds[last] == "N", "the note after every other line: " .. where) end
      if n == 1 and h then ok(kinds[last - 1] == "G", "a gap before the note under a gold header: " .. where) end
      for i = 1, last do if kinds[i] == "G" then ok(i == last - 1 and kinds[last] == "N", "a gap only before the note: " .. where) end end
    end
  end)
  ok(seen > 60, "hovers checked: " .. seen)
end)

T("hover_width: every double line within 46 characters, every title pair within 40; a long rule name cut", function()
  local widest, at = 0, ""
  eachState(function(state, hovers)
    for _, rows in ipairs(hovers) do
      for i, r in ipairs(rows) do
        if r.kind == "D" then
          local n, max = chars(r.l .. r.r), (i == 1 and r.lc == GOLD) and 40 or 46
          ok(n <= max, state .. ": " .. r.l .. " | " .. r.r .. " is " .. n .. " characters")
          if n > widest then widest, at = n, r.l .. " | " .. r.r end
        end
      end
    end
  end)
  ok(widest > 30, "the widest: " .. at)
  local searches, long = QF.db.searches, {}
  for k, v in pairs(PLATE) do long[k] = v end
  long.name = ("Plate legs of any suffix at all "):rep(2) -- 64 characters
  QF.db.searches = { long }
  plook()
  local r = tipRows(over(pc().head.rule))[1]
  QF.db.searches = searches
  plook()
  ok(r.l == "Rule" and r.r:find("^Plate legs of any suffix") and r.r:find("%.%.%.$") and chars(r.l .. r.r) <= 40,
    "the name cut in the Rule title: " .. r.r .. " (" .. chars(r.l .. r.r) .. ")")
end)

T("hover_stale: each hover from its own page: no Resale left, no Also failing on Any suffix, its own sales, its own history", function()
  clearLive()
  pprice("", "", "")
  plook()
  ok(hoverOf(over(pc().fair.lbl)):find("^Resale | "), "a resale: its hover")
  hooked(function(f) f.v = nil end, function()
    plook()
    eq(hoverOf(over(pc().fair.lbl)), "", "no resale after a resale: no hover")
  end)
  -- Any suffix after a one-suffix page blocked by two checks
  local supply = QF.supplyOf
  QF.supplyOf = function() return { known = true }, { floorR = 0.5 } end
  hooked(function(f) if f.j then f.j.copies = 3 end end, function()
    plook()
    ok(hoverOf(over(pc().head.line)):find("\nAlso failing\n", 1, true), "blocked twice: Also failing")
    plook("Lofty Legguards")
    local lt = hoverOf(over(pc().head.line))
    ok(not lt:find("Also failing", 1, true) and lt:find("^Profit | "), "Any suffix: its own line's hover: " .. lt)
  end)
  QF.supplyOf = supply
  -- a second key's Sold hover: its own sales only
  sales({ { 0, 52000 }, { -1, 48000 } })
  plook()
  local function soldTip()
    for _, s in ipairs(pc().facts.slots) do if pshown(s.val) and s.lbl.__text == "Sold" then return hoverOf(s.hov) end end
  end
  ok(soldTip():find("\nEach sale, newest first\n", 1, true), "the Defender's sales: " .. soldTip())
  ok(soldTip():find("so the real number is higher.$"), "sales but none left out: no left-out sentence: " .. soldTip())
  plook("Lofty Legguards of Magic")
  local st = soldTip()
  ok(not st:find("Each sale", 1, true) and not st:find("5g 20s", 1, true), "Magic: none of the Defender's: " .. st)
  sales({ { 0, 52000 } })
  plook()
  ok(soldTip():find("\nPace | " .. Core.paceText(1, 1) .. "\n", 1, true) and soldTip():find("\nEach sale, newest first\n", 1, true),
    "one sale: its pace and header too: " .. soldTip())
  QF.db.sales.F[tostring(LOFTY)] = nil
  QF.fire(QF.onScanDone)
  -- the You row and the Your history line: one builder, each page its own
  local name, key = "Lofty Legguards of the Defender", "14928:" .. DEF
  QF.logEvent({ e = "buy", name = name, key = key, amt = 20000, link = resultLink(LOFTY, SFX_ID["of the Defender"], name) })
  QF.logEvent({ e = "post", name = name, key = key, amt = 40000, dep = 0 })
  QF.logEvent({ e = "sold", name = name, amt = 40000 })
  local function youTip()
    for _, s in ipairs(pc().facts.slots) do if pshown(s.val) and s.lbl.__text == "You" then return hoverOf(s.hov) end end
  end
  plook()
  ok(youTip():find("^Your history | 1 finished flip\nProfit in total | [^\n]+\nLast sold, "), youTip())
  plook("Lofty Legguards of Magic")
  eq(youTip(), "Your history | no finished flips yet", "another suffix: none of the Defender's")
  plook("Lofty Legguards")
  ok(hoverOf(pc().listed.historyHover):find("^Your history | 1 finished flip\n"), "Any suffix: every suffix's flips")
  QF.db.log = {}
  QF.fire(QF.onLog, {})
  plook("Lofty Legguards")
  eq(hoverOf(pc().listed.historyHover), "Your history | no finished flips yet", "the line's hover after the log is cleared")
  plook()
  clearLive()
end)

T("hover_rows: each row's own fact: Any suffix's profit with a price, the vendor's money, More rows' newest check, a similar row's value, a long bar row, Fair value none, the sentence's range", function()
  clearLive()
  -- a price typed on Any suffix: no resale to take a profit from, not "needs a price"
  pprice("3", "00", "00")
  plook("Lofty Legguards")
  eq(tipRows(over(pc().head.line))[1].r, "no resale value", "Any suffix, 3g typed: " .. hoverOf(over(pc().head.line)))
  eq(tipRows(over(pc().head.line))[1].rc, SEC, "no profit: grey")
  pprice("", "", "")
  -- the vendor's price in the page's money: no copper from 1g (Explore and Snipe keep theirs)
  local facts = QF.factsFor
  QF.factsFor = function(...) local fx = facts(...); fx.vendor = 39139; return fx end
  local fine, err = pcall(function()
    local P = plook()
    eq(P.goodGate, "vendor")
    eq(hoverOf(over(pc().head.line)), "Blocked | 1 check\nA vendor pays 3g 91s, about this price")
    ok(hoverOf(pc().head.chip):find("\nA vendor pays 3g 91s, about this price", 1, true), hoverOf(pc().head.chip))
    eq(QF.gateWords("vendor", P.goodX, P.rule, "long"), "a vendor pays 3g 91s 39c, about this price", "shared words unchanged")
    pprice("4", "50", "00", true) -- a typed price over the vendor's but under 1.25x: Not a deal, the same money
    eq(PS().v.why, "vendor")
    ok(hoverOf(over(pc().head.line)):find("\nNot a deal\nA vendor pays 3g 91s, about this price\n", 1, true), hoverOf(over(pc().head.line)))
    pprice("3", "00", "00") -- Any suffix under the vendor's price, a rule that takes vendor flips: Buy ready, every suffix's copies
    local ruleOf = QF.ruleOf
    QF.ruleOf = function(s) local r = ruleOf(s); r.vendor = true; return r end
    local fine2, err2 = pcall(plook, "Lofty Legguards")
    QF.ruleOf = ruleOf
    if not fine2 then error(err2, 0) end
    local ct = hoverOf(pc().check)
    ok(PS().v.star == "full" and ct:find("\nSearches | all suffixes\nBuy ready in Snipe up to | 3g 00s\nOne item search", 1, true),
      "no Buy ready for copies on Any suffix: " .. ct)
    ok(not hoverOf(over(pc().head.line)):find("Not a deal", 1, true), "a vendor flip that passes: " .. hoverOf(over(pc().head.line)))
    pprice("", "", "")
  end)
  QF.factsFor = facts
  QF.fairChanged()
  if not fine then error(err, 0) end
  -- More rows: the newest check's age
  local t0 = W.time
  QF.recordLive(LOFTY, "of the Bear", { 80000 }, 1)
  QF.recordLive(LOFTY, "of the Exceedingly Long Test Suffix", { 90000 }, 1)
  QF.recordLive(LOFTY, "of the Boar", { 80000 }, 1)
  W.time = W.time + 120
  QF.recordLive(LOFTY, "of the Owl", { 75000 }, 1)
  W.time = W.time + 60
  plook("Lofty Legguards")
  local more = tipRows(pc().listed.sfxRows[4])
  local ck = rowOfText(more, "Checked")
  eq(ck and ck.r, QF.ui.ago(60), "the newest check's age: " .. rowsText(more))
  eq(rowList(more, 2, 4), "Each suffix's cheapest, low to high\nof the Owl, 1 listed, checked | 7g 50s\n"
    .. "of the Bear, 1 listed, checked | 8g 00s", "rows 4 on, cheapest first")
  eq(rowList(more, 5, 6), "of the Boar, 1 listed, checked | 8g 00s\nof the Exceedingly..., 1 listed, checked | 9g 00s",
    "a tie A to Z; a long label cut to fit, its count kept")
  W.time = t0
  clearLive()
  -- No suffix: a similar row against the page's fair value, not the judge's
  local nearby = Core.sellNearby
  Core.sellNearby = function(...)
    local nb = nearby(...)
    nb.g3.lines = { { kind = "similar", id = 99001, n = 1, lo = 40000, med = 45000 } }
    return nb
  end
  QF.showPrice({ key = tostring(LOFTY), sfx = "0", name = "Lofty Legguards" })
  Core.sellNearby = nearby
  local P = PS()
  ok(P.f.v and not P.one, "a fair value, not one suffix")
  P.gf = setmetatable({ v = P.f.v * 2 }, { __index = P.gf })
  eq(hoverOf(pc().listed.simRows[1]):match("\nCheapest against fair value | (%d+%%)"), Core.band(40000, P.f.v) .. "%")
  ok(hoverOf(pc().listed.simRows[1]):find("\nListed | 1\nCheapest | 4g 00s\n", 1, true), "the page's money: " .. hoverOf(pc().listed.simRows[1]))
  ok(Core.band(40000, P.f.v) ~= Core.band(40000, P.gf.v), "the two values differ")
  -- a bar row over 46 characters (coin icons count 2) drops its time
  local letters, at, d1 = G.C_CVar.GetCVarBool, QF.db.scanAt.F, QF.today() - 1
  QF.db.scanAt.F = { [d1] = d1 * 86400 + 40000, [QF.today()] = QF.now() - 60 }
  G.C_CVar.GetCVarBool = function() return false end
  fine, err = pcall(function()
    hooked(function(f)
      f.hist = Core.encode({ { d = QF.today() - QF.db.opt.keepDays, min = 30000, med = 30000, n = 5, s = 0, early = 0, late = 0, new = 0 },
        { d = d1 - 2, min = 0, med = 0, n = 0, s = 0, early = 0, late = 0, new = 0 }, -- kept days only; no listing: no row
        { d = d1 - 1, min = 50000, med = 0, n = 3, s = 0, early = 0, late = 0, new = 0 }, -- no middle: the cheapest twice
        { d = d1, min = 999999, med = 999999, n = 2400, s = 0, early = 0, late = 0, new = 0 }, pt(QF.today(), 40000) })
    end, function()
      plook("Lofty Legguards")
      local rows = tipRows(pc().moves.bars[1])
      ok(rowOfText(rows, os.date("%b %d", d1 * 86400 + 43200) .. ", 2400 listed"), "the time dropped: " .. rowsText(rows))
      eq(rowList(rows, 1, 2) .. " " .. rows[2].lc, "Cheapest to middle listing | all suffixes\nEach scan day's last scan, oldest first "
        .. GOLD, "the title and the gold header")
      eq(#rows .. " " .. rowList(rows, 3, 4), "5 " .. os.date("%b %d", (d1 - 1) * 86400 + 43200) .. ", 3 listed | " .. tm(50000) .. " to " .. tm(50000)
        .. "\n" .. os.date("%b %d", d1 * 86400 + 43200) .. ", 2400 listed | " .. tm(999999) .. " to " .. tm(999999), "oldest first: " .. rowsText(rows))
      eq(rows[5].l, os.date("%H:%M", QF.now() - 60) .. " scan, 3 listed", "today's: its scan's time")
    end)
  end)
  G.C_CVar.GetCVarBool, QF.db.scanAt.F = letters, at
  if not fine then error(err, 0) end
  -- a fair value: its header over the layers, a gap before the note
  plook("Lofty Legguards")
  local fv = tipRows(over(pc().fair.lbl))
  eq(rowList(fv, 1, 3) .. " " .. fv[3].lc, "Fair value | " .. tm(PS().f.v) .. "\nEvidence | " .. PS().f.ev .. "\nBuilt from " .. GOLD)
  eq(fv[1].rc, WHITE_HEX, "the value white")
  eq(fv[#fv - 1].l .. "|" .. tostring(fv[#fv - 1].lc) .. "|" .. tostring(fv[#fv - 1].wrap), " |nil|nil", "a gap (a plain blank line) before the note: "
    .. rowsText(fv))
  -- No suffix, no fair value: Profit needs a price, grey; the cut line's whole text after the rows, before the note
  local why = QF.fairWhy
  QF.fairWhy = function() return "No price: " .. ("nothing much here "):rep(4) end
  fine, err = pcall(function()
    hooked(function(f) f.v = nil end, function()
      plook("Plain Boots")
      local rows = tipRows(over(pc().head.line))
      ok(pc().head.line.__text:find("%.%.%.$"), "the line cut: " .. pc().head.line.__text)
      eq(rowsText(rows), "Profit | needs a price\nCut | " .. rows[2].r .. "\nDeposit | 8 h listing\n" .. QF.fairWhy() .. "\nIf it sells "
        .. "at its resale value, after the cut and the deposit.")
      eq(rows[1].rc, SEC, "needs a price: grey")
      plook() -- one suffix, no price, no gate: the cut line's whole text alone
      ok(pc().head.line.__text:find("%.%.%.$"), "the line cut: " .. pc().head.line.__text)
      eq(hoverOf(over(pc().head.line)), QF.fairWhy(), "the whole line")
    end)
  end)
  QF.fairWhy = why
  if not fine then error(err, 0) end
  -- no fair value: Fair value's label still says so; its source line has no hover (not the last page's Resale)
  plook()
  ok(PS().resaleTip, "a Resale hover before")
  hooked(function(f) f.v = nil end, function()
    plook("Lofty Legguards")
    eq(hoverOf(over(pc().fair.src)), "", "no value: no hover over the source line")
    eq(hoverOf(over(pc().fair.lbl)), "Fair value | none\nWhat this item usually sells for, from your scans, your own sales and what "
      .. "is listed now; your suffix first.")
    eq(tipRows(over(pc().fair.lbl))[1].rc, SEC, "none: grey")
    eq(hoverOf(pc().head.chip), "No price\n" .. capital((QF.fairWhy(PS().f):gsub("^No price: ", ""))), "the chip: why")
  end)
  hooked(function(f) f.v, f.why = nil, "noscan" end, function()
    plook()
    eq(hoverOf(pc().head.chip), "No price\nNo scan yet", "the dot form's reason alone")
  end)
  -- the moves sentence: its typical range
  hooked(function(f) f.p25, f.p75 = 62100, 79900 end, function()
    plook("Lofty Legguards")
    eq(hoverOf(over(pc().moves.text)), "Typical | 6g 21s-7g 99s\nThe middle half of your suffix's values: one usual price per "
      .. "similar item, and this item's own listings.")
  end)
  plook()
  clearLive()
end)

T("hover_facts: the rows of the goods, layer, moves, Listed column and name hovers; the chip's note with no gate", function()
  clearLive()
  -- the long words the Blocked, Not a deal and Also failing hovers read
  eq(QF.gateWords("reading", {}, {}, "long"), "reading your last scan: judged when it ends")
  eq(QF.gateWords("evidence", { r = 50000, rEv = "Solid", cls = "good" }, {}, "long"),
    "no sale of this item + suffix, or of this suffix on similar items, in 14 days", "Solid is not thin")
  eq(plain(QF.gateWords("profit", { profit = 5000 }, { minProfit = 10000 }, "long")), "only " .. plain(QF.money(5000, "signed"))
    .. " profit, under your " .. Core.goldText(10000) .. " minimum")
  eq(QF.gateWords("profit", {}, { minProfit = 10000 }, "long"), "no price leaves enough profit, under your " .. Core.goldText(10000) .. " minimum")
  pprice("", "", "")
  -- no gate and no good buy (the copy you'd buy leaves no value): the chip's note
  QF.recordLive(LOFTY, "of the Defender", { 26969, 50000 }, 2)
  hooked(function(f, price) if price then f.v = nil end end, function()
    plook()
    eq(hoverOf(pc().head.chip), "No good buy\nNo price meets the rule below at this resale.")
  end)
  clearLive()
  -- goods: their counts and the price spread
  local GOODS = 118
  W.items[GOODS] = W.items[GOODS] or { name = "Minor Healing Potion", vendor = 1, ilvl = 5, req = 1 }
  QF.db.names[GOODS] = "Minor Healing Potion"
  QF.db.snap.F.i[tostring(GOODS)] = Core.snapEncode({ ["0"] = { 500 * 4 + 2, 600 * 4 + 2 } })
  hooked(function(f)
    f.v, f.ev = f.v or 600, f.ev or "Thin"
    f.wm, f.range, f.nm, f.wo, f.no, f.ws, f.ns, f.vary = 0.5, "req. 1-5", 3, 0.3, 2, 0.2, 4, true
  end, function()
    penter("Minor Healing Potion")
    eq(PS().gear, false)
    local rows = tipRows(over(pc().fair.lbl))
    local _, at = rowOfText(rows, "Built from")
    eq(at and rowList(rows, at + 1, at + 4), "Similar items (req. 1-5) | 3\nListed at your last scan | 2\nSales seen | 4\nPrices | vary a lot",
      rowsText(rows))
  end)
  hooked(function(f) -- under 3 similar items or listings: no weight, no row
    f.v, f.ev = f.v or 600, f.ev or "Thin"
    f.wm, f.nm, f.wo, f.no, f.ws, f.ns, f.vary = 0, 2, 0, 2, 0, 0, true
  end, function()
    penter("Minor Healing Potion")
    local rows = tipRows(over(pc().fair.lbl))
    local _, at = rowOfText(rows, "Built from")
    eq(at and (rows[at + 1].l .. " | " .. rows[at + 1].r), "Prices | vary a lot", "no weight, no row; a spread with no sales: " .. rowsText(rows))
  end)
  -- goods: a check's answer newer than the scan; its row says when it was checked
  QF.sell.liveItem[GOODS] = { at = QF.now(), list = { { p = 450, part = "0" }, { p = 480, part = "0", mine = true } } }
  penter("Minor Healing Potion")
  eq(rowList(tipRows(pc().listed.sfxRows[1]), 1, 3), "this item | from " .. tm(450) .. "\nListed | 1\nChecked | " .. QF.ui.ago(0), "the answer's row")
  local gb = QF.goodBuy
  QF.goodBuy = function(...) local g, gate, x, alone = gb(...); return g or 300, g and gate or nil, x, alone end
  local fine1, err1 = pcall(function()
    penter("Minor Healing Potion")
    local ct = hoverOf(pc().check)
    ok(ct:find("\nBuy ready in Snipe up to | ", 1, true) and not ct:find("copies", 1, true), "goods: no copies row: " .. ct)
  end)
  QF.goodBuy = gb
  if not fine1 then error(err1, 0) end
  QF.sell.liveItem[GOODS] = nil
  QF.db.snap.F.i[tostring(GOODS)] = nil
  -- the other suffixes' layer: what it is scaled to, and how the suffix lists against the others
  hooked(function(f) f.layer, f.factor, f.mid = "other", 0.85, 12345 end, function()
    plook("Plain Boots")
    local t = hoverOf(over(pc().fair.lbl))
    ok(t:find("\nScaled to | no suffix\nNo suffix lists at | 85% of others\n", 1, true), "No suffix: " .. t)
    ok(not t:find("Similar items' middle", 1, true), "the other layer: no similar middle: " .. t)
    plook("Lofty Legguards")
    t = hoverOf(over(pc().fair.lbl))
    ok(t:find("\nScaled to | unknown suffix\n", 1, true), "Any suffix: " .. t)
  end)
  hooked(function(f) f.layer, f.factor = "other", 1 end, function()
    plook()
    local t = rowsText(resaleRows())
    ok(t:find("\nScaled to | Defender\n", 1, true) and not t:find(" lists at", 1, true), "at 100%: no lists at row: " .. t)
  end)
  hooked(function(f, price) -- Fair value's hover: the page's own layers, not the estimate's
    if price then f.layer, f.s2, f.s1, f.s0 = "similar", 0.1, 0.8, 0.1 else f.layer, f.s2, f.s1, f.s0 = "similar", 0.1, 0.6, 0.3 end
  end, function()
    local P = plook("Plain Boots")
    local rows = tipRows(over(pc().fair.lbl))
    local _, at = rowOfText(rows, "Built from")
    eq(tostring(P.gf ~= P.f) .. " " .. tostring(at and rows[at + 1].r), "true 60%", "the page's own layers: " .. rowsText(rows))
  end)
  hooked(function(f) f.layer, f.factor = "other", nil end, function()
    plook()
    local t = rowsText(resaleRows())
    ok(t:find("\nScaled to | Defender\n", 1, true) and not t:find(" lists at", 1, true), "no factor: Scaled to alone: " .. t)
  end)
  hooked(function(f) f.layer, f.factor = "other", 0.998 end, function()
    plook()
    local t = rowsText(resaleRows())
    ok(not t:find(" lists at", 1, true), "99.8% reads 100%: no lists at row: " .. t)
  end)
  -- gear with no layer: the reason, a white wrapped line
  hooked(function(f) f.layer = nil end, function()
    local P = plook("Lofty Legguards")
    local rows = tipRows(over(pc().fair.lbl))
    local _, at = rowOfText(rows, "Built from")
    local why = capital((QF.fairWhy(P.f):gsub("^No price: ", ""):gsub("^No price · ", "")))
    eq(at and (rows[at + 1].l .. " " .. rows[at + 1].lc .. " " .. tostring(rows[at + 1].wrap)), why .. " " .. WHITE_HEX .. " true", rowsText(rows))
  end)
  -- the price boxes, Buy it in Snipe, the pace and crowding lines
  eq(hoverOf(pc().lookup.boxes[1]), "Price\nSends | nothing\nOptional: the price you are looking at. Enter checks it.")
  eq(hoverOf(pc().lookup.box), "Item\nSends | nothing\nType any item seen in your scans. Enter checks it from saved data.")
  eq(over(pc().head.line).__mouse, true, "a hover laid over text takes the mouse")
  hoverOf(over(pc().head.line))
  eq(lastCall("GameTooltip:SetOwner").args[2], "ANCHOR_RIGHT", "the hover to the right")
  pc().lookup.box.__scripts.OnLeave(pc().lookup.box)
  eq(calls[#calls].name, "GameTooltip:Hide", "the hover goes with the mouse")
  -- Your history over every suffix: names past the base and a space only; the newest sale, of a tie the first in the ledger
  local ledger = QF.ledger
  QF.ledger = function()
    local t0 = QF.now() - 3600
    return setmetatable({ byName = {
      ["Lofty Legguards of the Owl"] = { flips = { { profit = 50, sellT = t0 - 60, ask = 40000 }, { profit = 100, sellT = t0, ask = 50000 },
        { profit = 200, sellT = t0, ask = 60000 } },
        open = { {}, {} } },
      ["Lofty Legguardsmith"] = { flips = { { profit = 999, sellT = t0 + 60, ask = 100 } }, open = {} } } }, { __index = ledger() })
  end
  local fine0, err0 = pcall(function()
    plook("Lofty Legguards")
    local rows = tipRows(pc().listed.historyHover)
    eq(rowList(rows, 1, 1) .. " / " .. ((rows[3] or {}).r or "") .. " / " .. ((rowOfText(rows, "You hold") or {}).r or ""),
      "Your history | 3 finished flips / 5g 00s / 2", rowsText(rows))
  end)
  QF.ledger = ledger
  if not fine0 then error(err0, 0) end
  eq(hoverOf(pc().buyLink), "Buy it in Snipe\nSends | nothing\nBuy | 1 purchase\nOpens Snipe with Buy ready for this listing.")
  plook("Lofty Legguards")
  eq(hoverOf(over(pc().sells.pace)), "Sales counted | this suffix, 14 days\nA sale is a listing gone between two of your scans a few hours "
    .. "apart; yours come from the mail, so the real number is higher.")
  eq(hoverOf(over(pc().sells.crowd)), "Crowding | all suffixes\nOther sellers' listings at your last scan, against the average of your "
    .. "earlier scan days (it needs 3).")
  -- the moves sentence with no range: the title alone; the trend's word
  hooked(function(f) f.p25, f.st = nil, { days = 9, trend = -0.2 } end, function()
    plook("Lofty Legguards")
    eq(rowList(tipRows(over(pc().moves.text)), 1, 1), "Typical")
    eq(rowList(tipRows(over(pc().moves.trend)), 1, 1), "Trend | " .. Core.trendText(-0.2))
    eq(hoverOf(pc().fair.ruler.bracket), "", "no Typical: no bracket hover")
  end)
  hooked(function(f) f.st = { days = 9 } end, function()
    plook("Lofty Legguards")
    eq(rowList(tipRows(over(pc().moves.trend)), 1, 1), "Trend | ", "no trend: no word")
  end)
  -- the Profit hover's cut: the house's
  local house = QF.house()
  local cut0 = QF.db.opt.cut[house]
  QF.db.opt.cut[house] = 0.15
  plook("Lofty Legguards")
  local cutRow = rowOfText(tipRows(over(pc().head.line)), "Cut")
  QF.db.opt.cut[house] = cut0
  eq(cutRow and cutRow.r, "15%", "the house's cut")
  -- how much it moves: the note's and the trend's rows
  plook("Lofty Legguards")
  eq(hoverOf(over(pc().moves.note)), "Bars and trend | all suffixes\nSentence above them | your suffix only\nPrice history is kept per item, not "
    .. "per suffix.")
  eq(rowList(tipRows(over(pc().moves.trend)), 2, 3), "Measured over | all suffixes\nThe cheapest listing per scan day: this week's middle "
    .. "against the last 14 days'.")
  -- Listed rows: none listed; a row's chip against fair value; More rows with a scan row and a check
  QF.showPrice({ key = tostring(LOFTY), sfx = "0", name = "Lofty Legguards" })
  local P = PS()
  eq(P.lsRows[1].none and rowList(tipRows(pc().listed.sfxRows[1]), 1, 1), "without a suffix | none listed", "a suffix none listed, in words")
  QF.recordLive(LOFTY, "0", { 99000 }, 1)
  QF.showPrice({ key = tostring(LOFTY), sfx = "0", name = "Lofty Legguards" })
  eq(rowList(tipRows(pc().listed.sfxRows[1]), 1, 1), "without a suffix | from " .. tm(99000), "this suffix first, dearer or not")
  clearLive()
  P = plook("Lofty Legguards")
  ok(hoverOf(pc().listed.sfxRows[1].chip):find("^[^\n]+ | %d+%% of fair value$"), hoverOf(pc().listed.sfxRows[1].chip))
  QF.recordLive(LOFTY, "of the Owl", { 61000 }, 1)
  P = plook("Lofty Legguards")
  eq(#P.lsRows .. " " .. tipRows(pc().listed.sfxRows[4])[1].l, "4 " .. P.lsRows[4].label, "exactly 4 rows: the 4th its own")
  QF.recordLive(LOFTY, "of the Bear", { 80000 }, 1)
  P = plook("Lofty Legguards")
  local more = tipRows(pc().listed.sfxRows[4])
  ok(P.lsRows[4].scan and not P.lsRows[5].scan, "a scan row, then a checked one, past the 3rd")
  eq(rowList(more, #more - 1, #more), "At your scan | " .. os.date("%H:%M", P.lsRows[4].t) .. "\nChecked | " .. QF.ui.ago(0),
    "the scan's time, then the check's age: " .. rowsText(more))
  clearLive()
  QF.recordLive(LOFTY, "?7777", { 1000 }, 1) -- a suffix id not learned yet
  P = plook("Lofty Legguards")
  eq(P.lsRows[1].name .. " / " .. rowList(tipRows(pc().listed.sfxRows[1]), 1, 1), "?7777 / an unnamed suffix | from " .. tm(1000))
  clearLive()
  -- similar rows on one suffix: the name with the suffix; More similar items counts the rows past the 3rd
  local nearby = Core.sellNearby
  local nSim = 5
  Core.sellNearby = function(...)
    local nb = nearby(...)
    nb.g3.lines = {}
    for i = 1, nSim do nb.g3.lines[i] = { kind = "similar", id = 99000 + i, n = 1, lo = 40000 + i, med = 45000 } end
    return nb
  end
  local fine, err = pcall(function()
    plook()
    eq(tipRows(pc().listed.simRows[1])[1].l, "Item 99001 of the Defender")
    eq(hoverOf(pc().listed.simRows[4]), "More similar items | 2")
    nSim = 4
    plook()
    eq(tipRows(pc().listed.simRows[4])[1].l, "Item 99004 of the Defender", "exactly 4: the 4th is its own row")
  end)
  Core.sellNearby = nearby
  if not fine then error(err, 0) end
  -- the item name's hover: the whole name when cut, none on the next page with a short one
  local long = ("A Very Long Pet Name "):rep(4)
  QF.showPrice({ key = "p:1234", name = long })
  eq(hoverOf(over(pc().head.name)), long, "cut: the whole name")
  plook()
  eq(hoverOf(over(pc().head.name)), "", "a short name: no hover left from the last page")
  clearLive()
end)

T("ruler_hovers: Price check's own on its ruler (Snipe's detail strip keeps 0.4.2's): each zone its band and range, the bracket the typical range", function()
  clearLive()
  pprice("", "", "")
  local P = plook("Lofty Legguards")
  local R = pc().fair.ruler
  local zt = {}
  for _, z in ipairs(R.zones) do if pshown(z) then zt[#zt + 1] = hoverOf(z) end end
  eq(table.concat(zt, "\n"), "Very low | under 50% of fair value\nLow | 50-80% of fair value\nFair | 80-110% of fair value\n"
    .. "High | 110-150% of fair value\nVery high | over 150% of fair value", "each zone: its band, its range")
  eq(tipRows(R.zones[1])[1].kind, "D", "a label and its value, not a sentence")
  hooked(function(f) f.p25, f.p75 = 62100, 79900 end, function()
    plook("Lofty Legguards")
    eq(pshown(R.bracket), true)
    eq(hoverOf(R.bracket), "Typical | 6g 21s-7g 99s\nThe middle half of your suffix's values: similar items' and this item's own "
      .. "listings.")
  end)
  local others = 0 -- Snipe's detail strip: its own ruler, UI.lua's widget as 0.4.2
  for _, f in ipairs(frames) do
    if f ~= R and f.zones and f.bracket and f.zones[1] and f.zones[1].tipText then
      others = others + 1
      ok(not under(f, pc()), "the other ruler is not Price check's")
      eq(hoverOf(f.zones[1]), f.zones[1].tipText, "a string as 0.4.2")
    end
  end
  ok(others > 0, "Snipe's ruler drawn")
end)

T("price check: refreshes create no frames; the Plate world restored", function()
  local n = created()
  local d = LOFTY_D
  for _ = 1, 20 do
    QF.showPrice(d); ptype("loft"); penter("Lofty Legguards"); click(pc().lookup.sfx); penter("Plain Boots")
    QF.fire(QF.sell.onLive, LOFTY_IK); QF.fire(QF.onTarget); runTickers()
  end
  eq(created(), n, "nothing created")
  for _, f in ipairs({ PLAIN }) do CLASS[f], SUB[f], INV[f], W.items[f] = nil, nil, nil, nil end
  QF.db.names, QF.db.scanAt.F = pcSaved.names, pcSaved.scanAt
  QF.snipe.opened, QF.snipe.target, QF.snipe.itemKey = nil, nil, nil
  PS().item, PS().deal = nil, nil
  judgeable(false)
  restoreWorld()
  eq(#violations, 0, table.concat(violations, "; "))
end)

-- Lofty's item info arrives: its name fills in, its values stay, and nothing is sent.
local function filled(d, mode)
  local function sent() return count("C_AuctionHouse.SendBrowseQuery") + count("C_AuctionHouse.RequestMoreBrowseResults") + count("C_AuctionHouse.SendSearchQuery")
    + count("C_AuctionHouse.SendSellSearchQuery") end
  local before = sent()
  W.loadedInfo[14928] = true
  W.items[14928] = { name = "Lofty Legguards", vendor = 12670, ilvl = 55, req = 50 }
  fire("ITEM_KEY_ITEM_INFO_RECEIVED", 14928)
  drain()
  eq(d.name, "Lofty Legguards of the Defender", mode .. ": the name fills in"); eq(d.f.v, 56100, "the value is unchanged")
  eq(d.v.profit, 23792); eq(d.v.star, nil); eq(d.v.gate, "unknown")
  eq(sent(), before, "and no request is sent")
  -- its similar items follow the required level it now has (the similar-items memo is keyed by req and ilvl)
  eq(d.f.range, "req. 47-53", mode .. ": similar items by req")
  QF.snipe.opened = d -- the detail strip names them
  QF.fire(QF.onTarget)
  eq(SB().detail.src.__text:match("%. (.*)$"), "Mostly other suffixes of this and similar items, scaled to the Defender",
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
  eq(funnelText(), "299 found (all pages) > 24 match your filters > 24 have a resale > 0 deals")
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
  eq(d.name, "Lofty Legguards of the Defender"); eq(stars()[LOFTY_KEY] and stars()[LOFTY_KEY].star, "unknown", "Lofty listed with its gate")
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
      local st, m, p, p1 = QF.snipe, 0, 0, { rows = 0, match = 0, priced = 0, deals = 0 }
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
            if d.v.star == "full" then p1.deals = p1.deals + 1 end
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
    print(("real scan replay (%s, req mode): %d rows, %d page(s) of 500, %d presses; matched %d, priced %d, deals %d")
      :format(mode, r.N, r.pages, r.presses, n.match, n.priced, n.deals))
    print(("  page 1: %d rows, matched %d, priced %d, deals %d (in game v3: 500, 67, 66, 4)")
      :format(p1.rows, p1.match, p1.priced, p1.deals))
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
      print(("2a real scan replay (%s) after one scan: matched %d, priced %d (%.1f%%), deals %d, %d rows with a suffix factor")
        :format(label, res.m, res.p, res.p * 100 / res.m, res.n.deals, res.applied))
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

T("audit: restricted calls, queries, Blizzard frames, globals", function()
  eq(#violations, 0, "rule 1/2 violations: " .. table.concat(violations, "; "))
  eq(count("C_AuctionHouse.PlaceBid"), 1, "PlaceBid only from the one Buy click")
  eq(count("C_AuctionHouse.PostItem") + count("C_AuctionHouse.ConfirmPostItem") + count("C_AuctionHouse.CancelAuction"), 0)
  for _, c in ipairs(calls) do -- DECISION 281: IsShown and SetSearchText, nothing else
    ok(not c.name:find("^AuctionHouseFrame:") or c.name == "AuctionHouseFrame:IsShown" or c.name == "AuctionHouseFrame:SetSearchText",
      "called " .. c.name)
  end
  for _, f in ipairs({ "Data.lua", "Mail.lua", "Scan.lua", "Sniper.lua", "UI.lua", "LedgerUI.lua", "PriceUI.lua", "SellUI.lua", "ExploreUI.lua" }) do
    local src = readFile(ADDON .. f)
    for _, bad in ipairs({ "hooksecurefunc", "securecall", "xpcall", "StaticPopup", "AuctionHouseFrame%.",
      "Auctionator", "MailFrame", "InboxFrame",
      -- 281: nothing runs Blizzard's search or moves its frame; the player presses Search
      "StartSearch", ":SendBrowseQuery", "SelectBrowseResult", "SetDisplayMode", "SearchBar", "SearchBox" }) do
      ok(not src:find(bad), f .. " contains " .. bad)
    end
    local m = {} -- the methods called on AuctionHouseFrame: only UI.lua's guard and its one SetSearchText
    for k in src:gmatch("AuctionHouseFrame:(%w+)") do m[#m + 1] = k end
    eq(table.concat(m, ","), f == "UI.lua" and "IsShown,SetSearchText" or "", f .. ": AuctionHouseFrame methods")
  end
  local u = readFile(ADDON .. "UI.lua")
  ok(u:find("if name and AuctionHouseFrame and AuctionHouseFrame:IsShown() then put = AuctionHouseFrame:SetSearchText(name) == true end",
    1, true), "SetSearchText only while AuctionHouseFrame is shown")
  local allowed = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true, QuickFlips_Next = true,
    BINDING_HEADER_QUICKFLIPS = true, BINDING_NAME_QUICKFLIPS_NEXT = true }
  for _, k in ipairs(writes) do ok(allowed[k], "wrote global " .. k) end
  -- explore_globals_frames: ExploreUI.lua names no frame (writes above: no global; its frames are built once: glue_explore_test)
  local ex = readFile(ADDON .. "ExploreUI.lua"):gsub("%-%-[^\n]*", "")
  ok(not ex:find('CreateFrame%(%s*"%w+"%s*,%s*"'), "ExploreUI.lua names a frame")
  eq(type(G.SlashCmdList.QUICKFLIPS), "function", "slash handler")
  for nsName in pairs(API) do -- no addon file wraps a C_ function, so nothing can run before PlaceBid
    for k, fn in pairs(G[nsName]) do eq(fn, API_FNS[nsName .. "." .. k], nsName .. "." .. k .. " is the original") end
  end
end)

print(("glue_integration_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
