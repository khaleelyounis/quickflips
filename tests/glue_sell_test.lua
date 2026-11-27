-- Sell tab test (Lua 5.1), from the repo root: lua5.1 tests/glue_sell_test.lua
-- Loads every file listed in QuickFlips.toc into one mock WoW with bags, item locations and the AH's sell and
-- owned-auction API, then drives the Sell tab: the bag list, one search per click, the pricing cards, Post /
-- Confirm post / Cancel (rule 1: OnClick is the one restricted call plus pure reads), the undercut watch, Check next
-- and Refresh. Every mock API and frame-method call is recorded. Exit code 1 on any failure.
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
    calls[#calls + 1] = { name = name, args = { ... }, n = select("#", ...) }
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
local function namesSince(i)
  local t = {}
  for k = i + 1, #calls do t[#t + 1] = calls[k].name end
  return table.concat(t, ",")
end

-- world ------------------------------------------------------------------------------------------
local W = { time = 1795549090, money = 10 ^ 9, ready = true, map = 1456, items = {}, bags = {}, search = {}, owned = {},
  keyInfo = {}, cancelCost = {}, timers = {}, tickers = {}, printed = {}, tooltipHooks = {} }

-- mock frames: any CamelCase method exists and is recorded; mock state lives in __ fields
local frames, M, Obj = {}, {}, {}
function M.SetScript(f, k, fn) f.__scripts[k] = fn end
function M.GetScript(f, k) return f.__scripts[k] end
function M.Show(f) if not f.__shown then f.__shown = true; if f.__scripts.OnShow and M.IsVisible(f) then f.__scripts.OnShow(f) end end end
function M.Hide(f) if f.__shown then f.__shown = false; if f.__scripts.OnHide then f.__scripts.OnHide(f) end end end
function M.SetShown(f, v) if v then M.Show(f) else M.Hide(f) end end
function M.IsShown(f) return f.__shown end
function M.Enable(f) f.__enabled = true end
function M.Disable(f) f.__enabled = false end
function M.SetEnabled(f, v) f.__enabled = v and true or false end
function M.IsEnabled(f) return f.__enabled end
function M.SetText(f, t) f.__text = t end
function M.GetText(f) return f.__text or "" end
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
function M.SetTexture(f, t) f.__tex = t end
function M.SetTextColor(f, ...) f.__tc = { ... } end
function M.SetWidth(f, w) f.__w = w end
function M.SetSize(f, w, h) f.__w, f.__h = w, h or w end
function M.GetStringHeight() return 24 end -- two lines of a small font
function M.SetColorTexture(f, ...) f.__color = { ... } end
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
    calls[#calls + 1] = { name = rawget(self, "__label") .. ":" .. k, args = { ... }, self = self }
    if M[k] then return M[k](self, ...) end
  end
end

-- Rule 1/2 guard: every dispatch into addon code runs inside a context. A query is fine only inside a press with
-- the AH open, as the press's first query, with the throttle ready; a restricted call only inside an OnClick of a
-- button that has a PostClick, at most one per click.
local ctx, ctxFrame, pressQueries, pressActions, violations = "load", nil, 0, 0, {}
local PRESS = { click = true, binding = true, slash = true }
local function within(c, frame, fn, ...)
  local oc, of = ctx, ctxFrame
  ctx, ctxFrame = c, frame
  if PRESS[c] then pressQueries, pressActions = 0, 0 end
  local fine, err = pcall(fn, ...)
  ctx, ctxFrame = oc, of
  if not fine then error(err, 0) end
end
local function fire(event, ...)
  if event == "AUCTION_HOUSE_SHOW" then W.open = true elseif event == "AUCTION_HOUSE_CLOSED" then W.open = false end
  for _, f in ipairs(frames) do
    if f.__events[event] and f.__scripts.OnEvent then within("event", f, f.__scripts.OnEvent, f, event, ...) end
  end
end
local function query(name)
  return function()
    pressQueries = pressQueries + 1
    local why = (not PRESS[ctx] and ("from " .. ctx)) or (not W.open and "while the AH is closed")
      or (pressQueries > 1 and "twice in one press") or (not W.ready and "while the throttle is busy") or nil
    if why then violations[#violations + 1] = name .. " " .. why end
  end
end
local function restricted(name)
  return function()
    pressActions = pressActions + 1
    if not (ctx == "click" and ctxFrame and ctxFrame.__scripts.PostClick) then
      violations[#violations + 1] = name .. " from " .. ctx
    elseif pressActions > 1 then
      violations[#violations + 1] = name .. " twice in one click"
    end
    if name == "PostItem" and W.warnDuring then fire("AUCTION_HOUSE_POST_WARNING") end -- Blizzard asks during the call
    if name == "PostItem" and W.errDuring then fire(W.errDuring) end -- or refuses during it
  end
end
local function find(pred)
  for _, f in ipairs(frames) do if pred(f) then return f end end
end
local function onClick(f, button) within("click", f, f.__scripts.OnClick, f, button or "LeftButton", false) end
local function postClick(f) within("postclick", f, f.__scripts.PostClick, f, "LeftButton", false) end
local function click(f)
  onClick(f)
  if f.__scripts.PostClick then postClick(f) end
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

-- mock WoW API -------------------------------------------------------------------------------------
local G = {
  string = string, table = table, math = math, pairs = pairs, ipairs = ipairs, tonumber = tonumber, tostring = tostring,
  type = type, select = select, next = next, unpack = unpack, error = error, assert = assert,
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
  AuctionStatus = { Active = 0, Sold = 1 },
  ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 },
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

-- bags: W.bags[bag] = { n = slots, [slot] = item }; an item location is the Blizzard mixin's table
local function slotItem(loc) local b = W.bags[loc.bagID]; return b and b[loc.slotIndex] end
local LocMT = { __index = {} }
local function idOf(x) return type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)")) end
local API = {
  C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return W.ready end,
    SendBrowseQuery = query("SendBrowseQuery"),
    SendSearchQuery = query("SendSearchQuery"),
    QueryOwnedAuctions = query("QueryOwnedAuctions"),
    ReplicateItems = query("ReplicateItems"),
    GetBrowseResults = function() return {} end,
    GetNumItemSearchResults = function() return #W.search end,
    GetItemSearchResultInfo = function(_, i) return W.search[i] end,
    GetItemKeyInfo = function(k) return W.keyInfo[k.itemID] end,
    GetOwnedAuctions = function() return W.owned end,
    GetTimeLeftBandInfo = function(band) return 0, ({ 1800, 7200, 43200, 172800 })[band] end,
    SupportsCopperValues = function() return true end,
    GetItemKeyFromItem = function(loc) return slotItem(loc).itemKey end,
    GetItemCommodityStatus = function(loc) local it = slotItem(loc); return it and (it.commodity and 2 or it.status or 1) or 0 end,
    IsSellItemValid = function(loc) return slotItem(loc) ~= nil end,
    CalculateItemDeposit = function(_, dur) return W.calcDeposit and W.calcDeposit[dur] end,
    GetCancelCost = function(id) return W.cancelCost[id] or 0 end,
    CanCancelAuction = function() return not W.noCancel end,
    PlaceBid = restricted("PlaceBid"),
    PostItem = restricted("PostItem"),
    ConfirmPostItem = restricted("ConfirmPostItem"),
    CancelAuction = restricted("CancelAuction"),
  },
  C_Item = {
    GetItemInfoInstant = function(x) local id = idOf(x); if id then return id, "", "", "", 0, 4, 0 end end,
    RequestLoadItemDataByID = function() end,
    GetItemInfo = function(x)
      local it = W.items[idOf(x)]
      if it then return it.name, nil, 2, 30, 25, "", "", 1, "", 0, it.vendor end
    end,
    GetItemQualityByID = function() return 2 end,
    GetItemInventoryTypeByID = function() end, -- no slot: these items have no similar items
    GetItemIconByID = function(x) return 5000 + (idOf(x) or 0) end,
    GetItemSubClassInfo = function() end,
    GetDetailedItemLevelInfo = function() return 28 end,
    DoesItemExist = function(loc) return slotItem(loc) ~= nil end,
    GetItemGUID = function(loc) local it = slotItem(loc); return it and it.guid end,
  },
  C_Container = {
    GetContainerNumSlots = function(bag) return W.bags[bag] and W.bags[bag].n or 0 end,
    GetContainerItemInfo = function(bag, slot)
      local it = W.bags[bag] and W.bags[bag][slot]
      if it then return { hyperlink = it.link, iconFileID = it.icon, quality = 2, isBound = it.bound or false, itemID = it.id,
        stackCount = 1, itemName = W.items[it.id].name, hasNoValue = false, isLocked = false } end
    end,
  },
  C_Map = { GetBestMapForUnit = function() return W.map end },
  C_TransmogCollection = { PlayerHasTransmogByItemInfo = function() return true end },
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
  for k, fn in pairs(t) do G[nsName][k] = rec(nsName .. "." .. k, fn) end
end
local API_FNS = {}
for nsName in pairs(API) do for k, fn in pairs(G[nsName]) do API_FNS[nsName .. "." .. k] = fn end end
LocMT.__index.IsValid = rec("ItemLocation:IsValid", function(self) return G.C_Item.DoesItemExist(self) end)
G.ItemLocation = { CreateFromBagAndSlot = rec("ItemLocation:CreateFromBagAndSlot", function(_, bag, slot)
  return setmetatable({ bagID = bag, slotIndex = slot }, LocMT)
end) }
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
  debugprofilestop = function() return 0 end,
  GetMoney = function() return W.money end,
  GetMoneyString = function(c) assert(c >= 0, "GetMoneyString got a negative"); return c .. "c" end,
  GetInboxNumItems = function() return 0, 0 end,
  GetInboxHeaderInfo = function() end,
  GetInboxInvoiceInfo = function() end,
  GetBindingKey = function() return nil end,
  PlaySound = function() end,
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
  print = function(...) W.printed[#W.printed + 1] = table.concat({ ... }, " ") end,
  IsControlKeyDown = function() return false end,
  IsShiftKeyDown = function() return W.shift end,
  pcall = pcall,
}
for k, fn in pairs(GLOBAL_FN) do G[k] = rec(k, fn) end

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

-- data -------------------------------------------------------------------------------------------------
local function link(id, name, bonus)
  return "|cnIQ2:|Hitem:" .. id .. "::::::::1:1491::" .. (bonus and ("1:1:" .. bonus) or "") .. ":::::::|h[" .. name .. "]|h|r"
end
local function key(id) return { itemID = id, itemLevel = 31, itemSuffix = 0, battlePetSpeciesID = 0 } end
local ITEMS = { -- id = name, vendor
  [3842] = { "Green Iron Leggings", 500 }, [9774] = { "Bright Cloak", 2000 }, [9000] = { "Posted Belt", 100 },
  [8000] = { "Bound Ring", 100 }, [7000] = { "Iron Ore", 5 }, [6100] = { "Keyed Thing", 100 }, [5000] = { "Junk Armor", 300 },
  [4000] = { "Gone Hat", 100 },
}
for id, it in pairs(ITEMS) do W.items[id] = { name = it[1], vendor = it[2] } end
local GIL, CLOAK = link(3842, "Green Iron Leggings"), link(9774, "Bright Cloak")
local guid = 0
local function bagItem(id, extra)
  guid = guid + 1
  local it = { id = id, link = link(id, ITEMS[id][1]), guid = "Item-" .. guid, icon = 100 + id, itemKey = key(id) }
  for k, v in pairs(extra or {}) do it[k] = v end
  return it
end
local function lg(t, e, id, extra)
  local r = { t = W.time - t, e = e, name = ITEMS[id][1], link = link(id, ITEMS[id][1]), key = tostring(id), house = "F" }
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end
W.bags[0] = { n = 16, bagItem(3842), bagItem(3842), bagItem(3842), bagItem(9774), bagItem(9000), bagItem(8000, { bound = true }),
  bagItem(7000, { commodity = true }), bagItem(6100), bagItem(5000) }
W.bags[4] = { n = 8 } -- the Bright Cloak and the rest sit in the last bag
for i = 4, 9 do W.bags[4][i - 3], W.bags[0][i] = W.bags[0][i], nil end
local today = math.floor(W.time / 86400)
local function day(d, min, early) return { d = d, min = min, med = min, n = 3, s = 0, early = early or 1, late = 0, new = 0 } end

local ns = {}
local Core -- loaded below
G.QuickFlipsDB = { log = {
  lg(9000, "buy", 3842, { amt = 15000 }), lg(8990, "buy", 3842, { amt = 16000 }), -- two lots, three in the bags: two rows
  lg(8000, "buy", 9774, { amt = 50000 }),
  lg(7000, "buy", 9000, { amt = 2000 }), lg(6990, "post", 9000, { dep = 50, amt = 3000 }), -- listed: not in the list
  lg(6000, "buy", 8000, { amt = 1000 }), -- soulbound in the bags
  lg(5900, "buy", 7000, { amt = 500 }), -- a commodity
  lg(5800, "buy", 6100, { amt = 700, link = link(6100, "Keyed Thing", 5), key = "6100:b5" }), -- the bags hold another key
  lg(5700, "buy", 4000, { amt = 900 }), -- not in the bags
} }

-- load the addon exactly as the TOC lists it -------------------------------------------------------
local toc = readFile(ADDON .. "QuickFlips.toc")
for line in toc:gmatch("[^\r\n]+") do
  local f = line:match("^%s*([%w_]+%.lua)%s*$")
  if f then
    local chunk = assert(loadfile(ADDON .. f))
    setfenv(chunk, env)
    chunk("QuickFlips", ns)
  end
end
local QF, S = ns.QF, ns.QF.sell
Core = ns.Core
ctx = "test"
local function slash(msg) within("slash", nil, G.SlashCmdList.QUICKFLIPS, msg) end

fire("ADDON_LOADED", "QuickFlips")
QF.db.opt.sellDur = 3 -- new posts last 24 h here (the Options default, 8 h, is tested in pricing)
local function ex(c) return QF.money(c, "exact") end -- money as the screen shows it (colour-blind letters here)
local function tb(c) return QF.money(c, "table") end
local function sg(c) return QF.ui.signed(c) end
local now6 = day(today, 40000)
now6.n = 6 -- 6 listings at the last scan: fair value 40000 (median of the daily medians), Some evidence
QF.db.h.F["3842"] = Core.encode({ day(today - 2, 40000), day(today - 1, 41000), now6 }) -- 1 sale a day
QF.db.h.F["9774"] = Core.encode({ day(today - 2, 90000, 13), day(today - 1, 90000, 13), day(today, 90000, 13) }) -- 13 sales a day

-- the Sell page and its parts, found as a player would
local page, bagList, ownedList, post, confirm, refreshBtn, checkBtn, boxes
local function under(f, p) while f do if f == p then return true end f = f.__parent end end
local function text(prefix)
  local f = find(function(x) return x.__type == "FontString" and under(x, page) and type(x.__text) == "string"
    and x.__text:find(prefix, 1, true) == 1 end)
  return f and f.__text
end
local function card(title)
  local box = find(function(f) return f.__text == title and under(f, page) end).__parent
  return find(function(f) return f.__parent == box and f.__type == "FontString" and f.__text ~= title end).__text
end
local function tab(label) -- a tab of panel.tabBar by its label
  for _, b in pairs(QF.panel.tabBar.tabs) do if b.label.__text == label then return b end end
end
local function rowNames(list)
  local t = {}
  for _, r in ipairs(list.rows) do if r.__shown and r.item then t[#t + 1] = r.item.name or r.name.__text end end
  return table.concat(t, ",")
end
local function bagRow(i) return bagList.rows[i] end
local function typePrice(g, s, c)
  boxes[1].__text, boxes[2].__text, boxes[3].__text = g, s, c
  boxes[1].__scripts.OnTextChanged(boxes[1], true)
end
local function results(itemKey, rows)
  W.search = rows
  fire("ITEM_SEARCH_RESULTS_UPDATED", itemKey)
end
local function row(id, buyout, extra)
  local r = { auctionID = id, buyoutAmount = buyout, quantity = 1, containsOwnerItem = false, containsAccountItem = false }
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end
local function created()
  local n = 0
  for _, c in ipairs(calls) do if c.name == "CreateFrame" or c.name:find(":Create") and c.name ~= "ItemLocation:CreateFromBagAndSlot" then n = n + 1 end end
  return n
end
local READS = { ["ItemLocation:IsValid"] = true, ["C_Item.DoesItemExist"] = true, ["C_Item.GetItemGUID"] = true }
-- OnClick of a restricted button: the calls it made and whether anything changed state
local function snapshot(b)
  return table.concat({ tostring(S.ready), tostring(S.pending), tostring(S.warn), tostring(S.cancel), tostring(S.status),
    tostring(QF.pendingPost), tostring(#QF.db.log), tostring(b.__enabled), tostring(b.__text), tostring(rawget(b, "auctionID")),
    tostring(#W.timers) }, "|")
end
local function bareClick(b)
  local before, snap = #calls, snapshot(b)
  onClick(b)
  local made = {}
  for k = before + 1, #calls do made[#made + 1] = calls[k] end
  return made, snapshot(b) == snap
end

-- tests ------------------------------------------------------------------------------------------
T("Sell is the fourth tab and works floating: it shows and prices, but sends nothing and arms no post", function()
  slash("ledger") -- the AH has never been opened: the panel floats
  local sell = tab("Sell")
  ok(sell, "a Sell tab")
  eq(sell.__points[1][2], tab("Market"), "the fourth tab, after Market")
  click(sell)
  page = find(function(f) return f.__text == "In your bags" end).__parent
  eq(page.__shown, true, "Sell works floating")
  bagList = find(function(f) return rawget(f, "rows") and f.__parent == page and #f.rows == 3 end)
  ownedList = find(function(f) return rawget(f, "rows") and f.__parent == page and #f.rows == 4 end)
  post = find(function(f) return under(f, page) and f.__h == 28 and f.__scripts.PostClick end)
  confirm = find(function(f) return under(f, page) and f.__text == "Confirm post" end)
  refreshBtn = find(function(f) return under(f, page) and f.__text == "Refresh" end)
  checkBtn = find(function(f) return under(f, page) and f.__type == "Button" and (f.__text or ""):find("^Check next") end)
  boxes = {}
  for _, f in ipairs(frames) do if f.__type == "EditBox" and f.__parent == page then boxes[#boxes + 1] = f end end
  ok(bagList and ownedList and post and confirm and refreshBtn and checkBtn and #boxes == 3, "the Sell parts")
  eq(rowNames(bagList), "Green Iron Leggings,Green Iron Leggings,Bright Cloak", "the bag list")
  eq(post.__enabled, false, "Post disabled"); eq(post.tooltipText, "Open the auction house", "and says why")
  eq(refreshBtn.__enabled, false, "Refresh disabled"); eq(refreshBtn.tooltipText, "Open the auction house")
  eq(checkBtn.__enabled, false, "Check next disabled")
  local sent, q = count("C_AuctionHouse.SendSearchQuery"), count("C_AuctionHouse.QueryOwnedAuctions")
  click(bagRow(1))
  eq(count("C_AuctionHouse.SendSearchQuery"), sent, "selecting with the AH closed sends nothing")
  click(refreshBtn); click(checkBtn) -- disabled; even a click that got through sends nothing
  eq(count("C_AuctionHouse.QueryOwnedAuctions"), q, "no Refresh query")
  eq(count("C_AuctionHouse.GetItemKeyFromItem") + count("C_AuctionHouse.GetItemCommodityStatus")
    + count("C_AuctionHouse.IsSellItemValid"), 0, "no AH item reads away from the AH")
  eq(text("Open the auction house to check"), "Open the auction house to check prices and post", "status")
  eq(ownedList.empty.__text, "Open the auction house and press Refresh to list them", "no Refresh to press away from the AH")
  eq(text("|cff1eff00Green"), "|cff1eff00Green Iron Leggings|r", "the header name in its quality colour")
  eq(text("use Sell >"), "use Sell > on an Unsold row in Ledger to add one", "the bag note names the new link")
  eq(text("Bought"), "Bought 1g 50s · lowest not checked · fair value 4g 00s (Some)", "the header line")
  eq(boxes[1].__text .. "|" .. boxes[2].__text .. "|" .. boxes[3].__text, "4|00|00", "suggested: the fair value")
  eq(text("Buyout"), "Buyout (suggested: fair value)")
  eq(card("Deposit (lost if unsold)"), ex(QF.deposit(500, 3)), "the estimate: no CalculateItemDeposit away from the AH")
  eq(count("C_AuctionHouse.CalculateItemDeposit"), 0, "not called floating")
  eq(S.ready, nil, "no armed post"); eq(post.__enabled, false, "Post still disabled")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("the bag list: only unposted open lots, by name and link key, one row per lot; no request", function()
  local sent = count("C_AuctionHouse.SendSearchQuery") + count("C_AuctionHouse.QueryOwnedAuctions")
  fire("AUCTION_HOUSE_SHOW")
  eq(page.__shown, true, "the floating panel stays on Sell")
  eq(rowNames(bagList), "Green Iron Leggings,Green Iron Leggings,Bright Cloak",
    "two of three leggings (two lots); no listed, soulbound, commodity, other-key, lot-less or missing item")
  eq(bagRow(1).cells[2].__text, "|cff808080bought|r 1g 50s", "the oldest lot's cost")
  eq(bagRow(2).cells[2].__text, "|cff808080bought|r 1g 60s", "the next lot")
  eq(bagRow(1).__locked, true, "the selection survives the rescan")
  eq(count("C_AuctionHouse.SendSearchQuery") + count("C_AuctionHouse.QueryOwnedAuctions"), sent, "opening the AH sends nothing")
  W.bags[0][2], W.bags[0][3] = W.bags[0][3], W.bags[0][2] -- a bag sort
  fire("BAG_UPDATE_DELAYED")
  eq(bagRow(1).item.guid, W.bags[0][1].guid, "rescanned")
  W.bags[0][2], W.bags[0][3] = W.bags[0][3], W.bags[0][2]
  fire("BAG_UPDATE_DELAYED")
end)

T("selecting: one SendSearchQuery per click, none while busy; results give the lowest other listing and the count", function()
  W.ready = false
  local sent = count("C_AuctionHouse.SendSearchQuery")
  click(bagRow(1))
  eq(count("C_AuctionHouse.SendSearchQuery"), sent, "busy: nothing sent, nothing queued")
  eq(text("busy"), "busy, press again")
  W.ready = true
  runTickers(); advance(30)
  eq(count("C_AuctionHouse.SendSearchQuery"), sent, "nor later")
  click(bagRow(1))
  eq(count("C_AuctionHouse.SendSearchQuery"), sent + 1, "one search")
  local c = lastCall("C_AuctionHouse.SendSearchQuery")
  eq(Core.itemKeyString(c.args[1]), "3842:31:0:0", "for the item's own ItemKey")
  eq(c.args[2][1].sortOrder, 4, "by buyout"); eq(c.args[3], true, "own listings kept apart")
  eq(text("checking"), "checking prices...")
  results(key(3842), { row(1, 30000, { containsOwnerItem = true }), row(2, 31000, { containsAccountItem = true }),
    row(3, 0), row(4, 35000), row(5, 38000) })
  eq(text("Bought"), "Bought 1g 50s · lowest listed 3g 50s (2 listed) · fair value 4g 00s (Some)", "our own and our alts' left out")
  eq(boxes[1].__text .. "|" .. boxes[2].__text .. "|" .. boxes[3].__text, "3|50|00", "suggested: match the lowest")
  eq(text("Buyout"), "Buyout (suggested: match lowest)")
  eq(text("Duration"), "Duration (suggested: 24 h)", "one sale a day")
  eq(text("checking"), nil, "status cleared")
  W.calcDeposit = { 25, 100, 300 }
  typePrice("3", "50", "00")
  eq(card("Deposit (lost if unsold)"), "3s 00c", "CalculateItemDeposit at the AH")
  eq(lastCall("C_AuctionHouse.CalculateItemDeposit").args[2], 3, "for 24 h"); eq(lastCall("C_AuctionHouse.CalculateItemDeposit").args[3], 1, "one")
  eq(card("You receive if sold"), ex(35000 - 1750 + 300), "buyout - 5% + the deposit back")
  eq(card("Profit on this lot"), sg(35000 - 1750 - 15000), "signed")
  QF.db.house = "G" -- a goblin AH: 15%
  typePrice("1", "76", "47") -- 17647: one below ceil(15000 / 0.85)
  eq(card("You receive if sold"), ex(17647 - 2647 + 300), "the goblin cut")
  eq(card("Profit on this lot"), sg(17647 - 2647 - 15000))
  eq(text("|cffff4a3aBelow"), "|cffff4a3aBelow break-even (1g 76s 48c)|r", "break-even at 15%")
  QF.db.house = "auto"
  typePrice("3", "50", "00")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("pricing: vendor floor, the break-even line, duration choice, copper", function()
  typePrice("1", "57", "89") -- 15789: one below ceil(15000 / 0.95)
  eq(text("|cffff4a3aBelow"), "|cffff4a3aBelow break-even (1g 57s 90c)|r", "red")
  typePrice("1", "57", "90")
  eq(text("|cffff4a3aBelow"), nil, "at break-even: no line")
  typePrice("1", "57", "9") -- 15709
  eq(card("You receive if sold"), ex(15709 - 785 + 300), "the cut rounds down")
  click(find(function(f) return f.__text == "2 h" and f.__parent == page end))
  eq(card("Deposit (lost if unsold)"), "25c", "2 h deposit")
  eq(post.__text, "Post Green Iron Leggings (2 h)", "Post names the duration")
  local made = bareClick(post)
  eq(made[#made].name, "C_AuctionHouse.PostItem"); eq(made[#made].args[2], 1, "and posts for 2 h")
  click(find(function(f) return f.__text == "24 h" and f.__parent == page end))
  -- the Bright Cloak: the lowest other listing is below its vendor price; 13 sales a day
  click(bagRow(3))
  results(key(9774), { row(11, 3000, { quantity = 2 }), row(12, 99000) }) -- 1500 each
  eq(boxes[1].__text .. "|" .. boxes[2].__text .. "|" .. boxes[3].__text, "0|20|01", "never below vendor + 1c")
  eq(text("Duration"), "Duration (suggested: 2 h)", "sells within 2 h")
  eq(post.__text, "Post Bright Cloak (24 h)", "a new post lasts the Options duration, whatever the suggestion")
  QF.db.opt.sellDur = 2
  click(bagRow(1)); click(bagRow(3))
  eq(post.__text, "Post Bright Cloak (8 h)", "the Options default, 8 h")
  QF.db.opt.sellDur = 3
  typePrice("12", "", "") -- edited: a later result keeps the typed price
  results(key(9774), { row(11, 1400) })
  eq(boxes[1].__text, "12", "typed price kept")
  click(bagRow(1)) -- back to the leggings: their own suggestion and duration
  eq(post.__text, "Post Green Iron Leggings (24 h)")
  eq(boxes[1].__text .. "|" .. boxes[2].__text, "3|50")
  local b, s = boxes[1].__scripts.OnTabPressed, nil
  b(boxes[1]); eq(lastCall("EditBox:SetFocus").self, boxes[2], "Tab: gold -> silver")
  boxes[3].__scripts.OnTabPressed(boxes[3]); eq(lastCall("EditBox:SetFocus").self, boxes[1], "copper -> gold")
  W.shift = true; boxes[1].__scripts.OnTabPressed(boxes[1]); W.shift = nil
  eq(lastCall("EditBox:SetFocus").self, boxes[3], "Shift-Tab wraps back")
  s = boxes[3].__shown
  eq(s, true, "copper box shown where the AH takes copper")
end)

T("Post: OnClick is one PostItem call, nothing before it but pure reads; PostClick does the bookkeeping", function()
  eq(post.__enabled, true, "armed: item, price, duration, AH open, nothing pending")
  eq(post.__text, "Post Green Iron Leggings (24 h)")
  eq(lastCall("C_AuctionHouse.IsSellItemValid").args[2], false, "IsSellItemValid without Blizzard's error text")
  local made, same = bareClick(post)
  eq(#made, 4, "the reads and the call: " .. namesSince(#calls - #made))
  for k = 1, 3 do ok(READS[made[k].name], "a pure read: " .. made[k].name) end
  local c = made[4]
  eq(c.name, "C_AuctionHouse.PostItem", "then PostItem, last")
  eq(c.n, 5, "five arguments"); eq(c.args[1].bagID, 0); eq(c.args[1].slotIndex, 1, "the selected slot")
  eq(c.args[2], 3, "24 h"); eq(c.args[3], 1, "quantity 1"); eq(c.args[4], nil, "no bid"); eq(c.args[5], 35000, "the buyout")
  ok(same, "OnClick changed no state")
  eq(post.__enabled, true, "OnClick does not disable")
  postClick(post)
  local pp = QF.pendingPost
  ok(pp, "PostClick sets QF.pendingPost")
  eq(pp.link, GIL); eq(pp.key, "3842"); eq(pp.name, "Green Iron Leggings"); eq(pp.amt, 35000); eq(pp.dep, 300); eq(pp.dur, 3); eq(pp.qty, 1)
  eq(post.__enabled, false, "PostClick disables"); eq(post.__text, "Posting...")
  eq(S.ready, nil, "disarmed")
  local again = bareClick(post)
  eq(#again, 0, "a second click (double-click) posts nothing")
  local n = #QF.db.log
  local fair, fairEv = QF.market("3842")
  fire("AUCTION_HOUSE_AUCTION_CREATED", 701)
  eq(#QF.db.log, n + 1, "one post logged")
  local e = QF.db.log[#QF.db.log]
  eq(e.e, "post"); eq(e.id, 701); eq(e.amt, 35000); eq(e.dep, 300, "with its deposit"); eq(e.name, "Green Iron Leggings"); eq(e.dur, 3)
  eq(e.fair, fair, "the fair value at the post"); eq(e.fairEv, fairEv); ok(fair and fairEv, "a value and its evidence")
  eq(QF.pendingPost, nil, "consumed")
  eq(text("Posted"), "Posted " .. GIL .. ": Refresh lists it below")
  eq(post.__enabled, false, "the posted selection is dropped while the item is still in its slot")
  eq(#bareClick(post), 0, "so a late second click posts nothing")
  W.bags[0][1] = nil -- the item leaves the bags
  fire("BAG_UPDATE_DELAYED")
  eq(rowNames(bagList), "Green Iron Leggings,Bright Cloak", "the posted lot left the list")
  eq(post.__enabled, false, "nothing selected"); eq(post.__text, "Post")
  advance(10)
  eq(text("Posted"), "Posted " .. GIL .. ": Refresh lists it below", "the 10 s fallback is cancelled by the event")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("Post stays disabled without a price, without gold for the deposit, while the throttle is busy", function()
  click(bagRow(1))
  click(find(function(f) return f.__text == "8 h" and f.__parent == page end)) -- picked before the prices came
  results(key(3842), { row(4, 30000, { containsOwnerItem = true }) }) -- only our own listing
  eq(text("Buyout"), "Buyout (suggested: fair value)", "no other listing: the fair value")
  eq(boxes[1].__text .. "|" .. boxes[2].__text, "4|00")
  eq(post.__text, "Post Green Iron Leggings (8 h)", "the picked duration survives the new suggestion")
  click(find(function(f) return f.__text == "24 h" and f.__parent == page end))
  results(key(3842), { row(4, 35000) })
  eq(post.__enabled, true, "armed")
  local it = W.bags[S.sel.loc.bagID][S.sel.loc.slotIndex]
  it.status = 0; typePrice("3", "50", "00")
  eq(post.__enabled, false, "commodity status unknown: not armed"); eq(S.ready, nil)
  it.status = nil; typePrice("3", "50", "00")
  eq(post.__enabled, true, "armed again")
  typePrice("", "", "")
  eq(post.__enabled, false, "no price"); eq(S.ready, nil, "no armed post")
  typePrice("3", "50", "00")
  W.money = 299; runTickers()
  eq(post.__enabled, false, "gold below the deposit"); eq(post.tooltipText, "Not enough gold for the deposit")
  W.money = 10 ^ 9; W.ready = false; runTickers()
  eq(post.__enabled, false, "throttle busy")
  W.ready = true; runTickers()
  eq(post.__enabled, true, "ready again"); eq(post.tooltipText, nil)
end)

T("the GUID guard: an item moved between arming and the click is never posted; the 10 s fallback frees Post", function()
  local was, n = W.bags[0][2], count("C_AuctionHouse.PostItem")
  W.bags[0][2] = bagItem(5000) -- the slot now holds another item (no BAG_UPDATE_DELAYED yet)
  local made = bareClick(post)
  for _, c in ipairs(made) do ok(READS[c.name], "only reads: " .. c.name) end
  eq(count("C_AuctionHouse.PostItem"), n, "no PostItem for the other item")
  postClick(post) -- the same reads: no call went out, so nothing is booked
  eq(QF.pendingPost, nil, "no pendingPost"); eq(S.pending, nil); eq(post.__enabled, true, "still armed")
  W.bags[0][2] = was
  click(post) -- this one goes out, and no answer comes
  eq(post.__enabled, false, "pending")
  local pp = QF.pendingPost
  ok(pp, "pendingPost set")
  advance(9.5)
  eq(post.__text, "Posting...", "still waiting at 9.5 s")
  advance(0.5)
  eq(QF.pendingPost, nil, "no post came: pendingPost dropped, so Data.lua won't log the next post with it")
  eq(S.pending, nil)
  eq(text("no answer"), "no answer from the server: check Your auctions")
  eq(post.__enabled, true, "Post is free again for the still-selected item")
end)

T("POST_WARNING shows Confirm post, whose OnClick is one ConfirmPostItem with the post's arguments; never automatic", function()
  eq(confirm.__shown, false, "no Confirm before a warning")
  click(post)
  local posted = lastCall("C_AuctionHouse.PostItem")
  fire("AUCTION_HOUSE_POST_WARNING")
  eq(count("C_AuctionHouse.ConfirmPostItem"), 0, "the event confirms nothing")
  eq(confirm.__shown, true, "Confirm shown")
  eq(text("Confirm the post"), "Confirm the post here: Blizzard's own Accept does not post it", "and why ours")
  eq(post.__text, "Waiting for your confirm"); eq(post.__enabled, false, "Post waits")
  advance(30); runTickers()
  eq(confirm.__shown, true, "the 10 s fallback waits for the player")
  eq(count("C_AuctionHouse.ConfirmPostItem"), 0, "and never confirms by itself")
  local made, same = bareClick(confirm)
  eq(#made, 4, "the reads and the call")
  for k = 1, 3 do ok(READS[made[k].name], "a pure read: " .. made[k].name) end
  local c = made[4]
  eq(c.name, "C_AuctionHouse.ConfirmPostItem", "then ConfirmPostItem, last")
  eq(c.n, 5, "five arguments")
  for k = 1, 5 do eq(c.args[k], posted.args[k], "argument " .. k .. " as posted") end
  ok(same, "OnClick changed no state")
  postClick(confirm)
  eq(confirm.__shown, false, "PostClick hides it"); eq(text("posting"), "posting...")
  eq(#bareClick(confirm), 0, "a second click confirms nothing")
  local n = #QF.db.log
  fire("AUCTION_HOUSE_AUCTION_CREATED", 702)
  eq(#QF.db.log, n + 1, "the post logged")
  eq(QF.db.log[#QF.db.log].dep, 300, "with its deposit")
  eq(rowNames(bagList), "Bright Cloak", "both leggings lots are listed now")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("a warning while nothing of ours is pending is not ours; one during our Post's own call is; errors end a post", function()
  QF.logEvent({ e = "buy", name = "Green Iron Leggings", link = GIL, key = "3842", amt = 17000 }) -- a third lot
  eq(rowNames(bagList), "Green Iron Leggings,Bright Cloak", "listed again")
  fire("AUCTION_HOUSE_POST_WARNING") -- a post from Blizzard's own Sell tab
  eq(confirm.__shown, false, "no Confirm")
  advance(1)
  click(bagRow(1))
  results(key(3842), { row(4, 35000) })
  click(post)
  eq(confirm.__shown, false, "an older warning is not taken for this post")
  fire("AUCTION_HOUSE_POST_ERROR")
  eq(QF.pendingPost, nil, "POST_ERROR drops pendingPost"); eq(post.__enabled, true, "Post free again")
  eq(text("Blizzard refused"), "Blizzard refused the post")
  W.warnDuring = true
  click(post)
  W.warnDuring = false
  eq(confirm.__shown, true, "warned inside PostItem, before PostClick ran: Confirm shown")
  eq(count("C_AuctionHouse.ConfirmPostItem"), 1, "still only the one confirm click so far")
  advance(59)
  eq(confirm.__shown, true, "waits a minute")
  advance(1)
  eq(confirm.__shown, false, "unconfirmed: dropped"); eq(QF.pendingPost, nil); eq(post.__enabled, true)
  eq(text("not confirmed"), "not confirmed: post again to list it")
  click(post)
  fire("AUCTION_HOUSE_SHOW_ERROR", 2)
  eq(QF.pendingPost, nil, "SHOW_ERROR drops it too"); eq(text("the post failed"), "the post failed: see Blizzard's message")
  eq(post.__enabled, true)
  for _, e in ipairs({ "AUCTION_HOUSE_SHOW_ERROR", "AUCTION_HOUSE_POST_ERROR" }) do
    advance(1); S.status = nil
    W.errDuring = e
    click(post) -- refused inside PostItem, before PostClick ran
    W.errDuring = nil
    eq(QF.pendingPost, nil, e .. " during the call: nothing booked"); eq(S.pending, nil); eq(post.__enabled, true)
    eq(text("the post failed"), "the post failed: see Blizzard's message")
  end
  advance(1)
  click(post)
  fire("AUCTION_HOUSE_CLOSED")
  eq(QF.pendingPost, nil, "closing the AH too"); eq(S.pending, nil)
  eq(post.__enabled, false, "and Post needs the AH"); eq(post.tooltipText, "Open the auction house")
  fire("AUCTION_HOUSE_SHOW")
  eq(page.__shown, true, "still on Sell")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("Refresh: one QueryOwnedAuctions per click; showing the tab, events and ticks send none", function()
  local q = count("C_AuctionHouse.QueryOwnedAuctions")
  eq(text("Your auctions"), "Your auctions|cff808080 (0)|r")
  eq(ownedList.empty.__text, "Press Refresh, or open Blizzard's Auctions tab, to list them", "never read yet")
  click(tab("Ledger")); click(tab("Sell"))
  fire("BAG_UPDATE_DELAYED"); runTickers(); advance(60)
  eq(count("C_AuctionHouse.QueryOwnedAuctions"), q, "nothing without a Refresh click")
  eq(refreshBtn.__enabled, true, "enabled at the AH"); eq(refreshBtn.tooltipText, nil)
  click(refreshBtn)
  eq(count("C_AuctionHouse.QueryOwnedAuctions"), q + 1, "one query")
  eq(lastCall("C_AuctionHouse.QueryOwnedAuctions").args[1][1].sortOrder, 0, "by price")
  W.ready = false
  click(refreshBtn)
  eq(count("C_AuctionHouse.QueryOwnedAuctions"), q + 1, "busy: none")
  eq(text("busy"), "busy, press again")
  W.ready = true
  fire("OWNED_AUCTIONS_UPDATED")
  eq(ownedList.empty.__text, "No auctions up", "read, and empty")
  eq(count("C_AuctionHouse.QueryOwnedAuctions"), q + 1, "the event sends nothing")
  eq(#violations, 0, table.concat(violations, "; "))
end)

local function ownedRow(id)
  for _, r in ipairs(ownedList.rows) do if r.__shown and r.item and r.item.auctionID == id then return r end end
end

T("Your auctions: SOLD, LOWEST, UNDERCUT and unchecked; a search counts for 15 min; a relist that loses is flagged", function()
  W.owned = {
    { auctionID = 801, itemKey = key(4000), itemLink = link(4000, "Gone Hat"), status = 1, quantity = 1, buyoutAmount = 36000 },
    { auctionID = 802, itemKey = key(3842), itemLink = GIL, status = 0, quantity = 1, buyoutAmount = 35000, timeLeftSeconds = 19 * 3600 },
    { auctionID = 803, itemKey = key(9774), itemLink = CLOAK, status = 0, quantity = 1, buyoutAmount = 150000, timeLeftSeconds = 7000 },
    { auctionID = 804, itemKey = key(9000), itemLink = link(9000, "Posted Belt"), status = 0, quantity = 1, buyoutAmount = 3000, timeLeft = 3 },
    { auctionID = 805, itemKey = key(5000), itemLink = link(5000, "Junk Armor"), status = 0, quantity = 2, buyoutAmount = 2600 }, -- 1300 each
  }
  results(key(3842), { row(1, 35000) })
  results(key(9774), { row(2, 141000), row(3, 140000, { containsOwnerItem = true }) })
  results(key(5000), { row(4, 2400, { quantity = 2 }) }) -- 1200 each
  fire("OWNED_AUCTIONS_UPDATED")
  eq(text("Your auctions"), "Your auctions|cff808080 (5)|r")
  local function tag(id) return ownedRow(id).tags.__text end
  local function meta(id) return ownedRow(id).meta.__text end
  eq(tag(801), "|cff7ab4ffSOLD|r"); eq(meta(801), "Sold for 3g 60s · gold arrives by mail in ~60 min")
  eq(tag(802), "|cff1eff00LOWEST|r", "equal to the lowest other listing"); eq(meta(802), "Yours 3g 50s · lowest 3g 50s · 19 h left")
  eq(tag(803), "|cffffb84aUNDERCUT|r", "our own 140000 doesn't count"); eq(meta(803), "Yours 15g 00s · lowest 14g 10s · 2 h left")
  eq(tag(804), "|cff808080unchecked|r", "never searched"); eq(meta(804), "Yours 30s 00c · 12 h left", "the band's top when no seconds")
  for _, id in ipairs({ 801, 802, 804 }) do eq(ownedRow(id).cancel.__shown, false, "no Cancel on " .. id) end
  eq(ownedRow(803).cancel.__shown, true, "Cancel on an undercut row"); eq(ownedRow(803).cancel.__text, "Cancel 0c", "its cost")
  ownedList.__scripts.OnMouseWheel(ownedList, -1)
  eq(tag(805), "|cffffb84aUNDERCUT|r")
  eq(meta(805), "Yours 13s 00c · lowest 12s 00c · |cffff8000relisting costs more than it gains|r",
    "100 x 0.95 = 95 is less than the 180 deposit to relist")
  ownedList.__scripts.OnMouseWheel(ownedList, 1)
  W.cancelCost[803] = 8000 -- now the cancel cost tips 9000 x 0.95 = 8550 under 8000 + 1200
  fire("OWNED_AUCTIONS_UPDATED")
  eq(meta(803), "Yours 15g 00s · lowest 14g 10s · |cffff8000relisting costs more than it gains|r")
  eq(ownedRow(803).cancel.__text, "Cancel 80s 00c")
  W.cancelCost[803] = 7349 -- 8550 > 7349 + 1200 = 8549
  fire("OWNED_AUCTIONS_UPDATED")
  eq(meta(803), "Yours 15g 00s · lowest 14g 10s · 2 h left", "worth relisting")
  W.cancelCost[803] = 2000
  fire("OWNED_AUCTIONS_UPDATED")
  eq(meta(803), "Yours 15g 00s · lowest 14g 10s · 2 h left", "8550 > 2000 + 1200")
  QF.db.house = "G" -- 9000 x 0.85 = 7650 < 2000 + 6000 (the goblin deposit)
  fire("OWNED_AUCTIONS_UPDATED")
  eq(meta(803), "Yours 15g 00s · lowest 14g 10s · |cffff8000relisting costs more than it gains|r", "the goblin cut")
  QF.db.house = "auto"
  W.cancelCost[803] = nil
  advance(900)
  fire("OWNED_AUCTIONS_UPDATED")
  eq(tag(802), "|cff1eff00LOWEST|r", "15 min: still known")
  advance(1)
  fire("OWNED_AUCTIONS_UPDATED")
  eq(tag(802), "|cff808080unchecked|r", "past 15 min: unchecked"); eq(tag(803), "|cff808080unchecked|r")
  eq(tag(801), "|cff7ab4ffSOLD|r", "sold stays sold")
  eq(ownedRow(803).cancel.__shown, false, "no Cancel without a known lower listing")
  advance(3600); fire("BAG_UPDATE_DELAYED") -- no new read
  eq(meta(802), "Yours 3g 50s · 18 h left", "time left counts down from the read")
end)

T("Check next: one search per press, never-checked first, then the oldest check; k of N; busy sends nothing", function()
  W.keyInfo[7000] = { isCommodity = true }
  W.owned[#W.owned + 1] = { auctionID = 806, itemKey = key(7000), status = 0, quantity = 5, buyoutAmount = 500 } -- a commodity
  fire("OWNED_AUCTIONS_UPDATED")
  eq(checkBtn.__text, "Check next (3 of 4)", "4 items (not the sold one, not the commodity); the never-checked belt next")
  eq(checkBtn.__enabled, true)
  local n = count("C_AuctionHouse.SendSearchQuery")
  click(checkBtn)
  eq(count("C_AuctionHouse.SendSearchQuery"), n + 1, "one search")
  eq(Core.itemKeyString(lastCall("C_AuctionHouse.SendSearchQuery").args[1]), "9000:31:0:0", "for the belt")
  eq(lastCall("C_AuctionHouse.SendSearchQuery").args[3], true, "own listings kept apart")
  advance(5)
  results(key(9000), { row(9, 2900) })
  eq(ownedRow(804).tags.__text, "|cffffb84aUNDERCUT|r", "checked")
  eq(checkBtn.__text, "Check next (1 of 4)", "then the oldest check, in list order")
  click(checkBtn)
  eq(Core.itemKeyString(lastCall("C_AuctionHouse.SendSearchQuery").args[1]), "3842:31:0:0")
  results(key(3842), { row(1, 35000) })
  eq(checkBtn.__text, "Check next (2 of 4)")
  results(key(9000), { row(9, 2500, { containsOwnerItem = true }) }) -- only our own listing is left
  eq(ownedRow(804).tags.__text, "|cff1eff00LOWEST|r", "no other listing: lowest")
  W.ready = false
  click(checkBtn)
  eq(count("C_AuctionHouse.SendSearchQuery"), n + 2, "busy: nothing")
  eq(text("busy"), "busy, press again")
  W.ready = true
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("Cancel: OnClick is one CancelAuction call; AUCTION_CANCELED for our ID logs a fee, another ID does nothing", function()
  results(key(9774), { row(2, 141000) })
  results(key(9000), { row(9, 2900) }) -- the belt below it is undercut too
  W.cancelCost[803] = 500
  W.money = 499
  fire("OWNED_AUCTIONS_UPDATED")
  local slot = ownedRow(803)
  local b = slot.cancel
  eq(b.__enabled, false, "gold below the cost"); eq(rawget(b, "auctionID"), nil, "disarmed")
  W.money = 10 ^ 9; W.noCancel = true
  fire("OWNED_AUCTIONS_UPDATED")
  eq(b.__enabled, false, "CanCancelAuction says no"); eq(rawget(b, "auctionID"), nil, "disarmed")
  W.noCancel = nil
  fire("OWNED_AUCTIONS_UPDATED")
  eq(b.__text, "Cancel 5s 00c"); eq(b.__enabled, true)
  local made, same = bareClick(b)
  eq(#made, 1, "one call: " .. namesSince(#calls - #made))
  eq(made[1].name, "C_AuctionHouse.CancelAuction"); eq(made[1].args[1], 803, "the row's auction"); eq(made[1].n, 1)
  ok(same, "OnClick changed no state")
  postClick(b)
  eq(S.cancel.auctionID, 803, "pending cancel"); eq(S.cancel.cost, 500); eq(S.cancel.name, "Bright Cloak")
  eq(b.__enabled, false, "disabled"); eq(text("cancelling"), "cancelling...")
  eq(#bareClick(b), 0, "a second click cancels nothing")
  local junk = ownedRow(805) or (ownedList.__scripts.OnMouseWheel(ownedList, -1) or ownedRow(805))
  eq(#bareClick(junk.cancel), 0, "no other cancel while one is pending")
  ownedList.__scripts.OnMouseWheel(ownedList, 1)
  local n = #QF.db.log
  fire("AUCTION_CANCELED", 999) -- an auction someone bought
  eq(#QF.db.log, n, "another ID logs nothing"); eq(S.cancel.auctionID, 803, "still pending")
  fire("AUCTION_CANCELED", 803)
  eq(#QF.db.log, n + 1, "one entry")
  local e = QF.db.log[#QF.db.log]
  eq(e.e, "fee"); eq(e.name, "Bright Cloak"); eq(e.cost, 500); eq(e.id, 803)
  eq(text("Cancelled"), "Cancelled " .. CLOAK .. ": it comes back by mail")
  eq(ownedRow(803), nil, "gone from Your auctions")
  eq(slot.item.auctionID, 804, "the belt moved up under the pointer"); eq(slot.cancel.__shown, true)
  eq(#bareClick(slot.cancel), 0, "a double-click's second click cancels nothing")
  advance(0.9)
  eq(#bareClick(slot.cancel), 0, "a double-click's second click 0.9 s later cancels nothing")
  eq(slot.cancel.__enabled, false, "still off at 0.9 s")
  fire("AUCTION_CANCELED", 803); fire("AUCTION_HOUSE_SHOW_ERROR", 1)
  eq(#QF.db.log, n + 1, "a repeat logs nothing")
  advance(0.1)
  eq(S.cancel, nil, "1 s later"); eq(text("Cancelled"), "Cancelled " .. CLOAK .. ": it comes back by mail")
  eq(slot.cancel.__enabled, true, "the belt's Cancel works again"); eq(rawget(slot.cancel, "auctionID"), 804)
  eq(QF.ledger().byName["Bright Cloak"].open[1].sunk, 500, "the fee is the lot's cost now")
  for _, x in ipairs(QF.db.log) do ok(x.e ~= "cancel", "our Cancel logs no cancel: the mail does") end
  -- no answer in 10 s, or an error, frees Cancel
  results(key(5000), { row(4, 1200) }) -- the junk armor undercut again (its last check is stale)
  local j = ownedRow(805) or (ownedList.__scripts.OnMouseWheel(ownedList, -1) or ownedRow(805))
  click(j.cancel)
  eq(S.cancel and S.cancel.auctionID, 805)
  advance(10)
  eq(S.cancel, nil, "10 s: no longer pending"); eq(text("no answer"), "no answer to the cancel: Refresh to check")
  click(j.cancel)
  fire("AUCTION_HOUSE_SHOW_ERROR", 1)
  eq(S.cancel, nil, "an error ends it"); eq(#QF.db.log, n + 1, "no fee")
  click(j.cancel)
  eq(S.cancel and S.cancel.auctionID, 805)
  fire("AUCTION_HOUSE_CLOSED")
  eq(S.cancel, nil, "closing the AH ends it")
  fire("AUCTION_HOUSE_SHOW")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("Sell > on an Unsold row in bags puts that item on top of In your bags; no right-click anywhere", function()
  click(tab("Ledger"))
  local ledgerPage = find(function(f) return f.__text == "Export CSV" end).__parent
  click(find(function(f) return f.__text == "Unsold" and f.__type == "Button" end))
  local list = find(function(f) return rawget(f, "rows") and f.__parent == ledgerPage and f.__shown end)
  local function holding(name)
    for _, r in ipairs(list.rows) do if r.__shown and r.item and r.item.name == name then return r end end
  end
  local function sell(name) -- open the row, then its Sell > link
    local r = holding(name)
    if not r.open then click(r) end
    r = holding(name) -- an opened bottom row scrolls into view: its item may sit in another row now
    eq(r.sell.__shown, true, name .. ": Sell > on an in-bags lot")
    click(r.sell)
  end
  for _, r in ipairs(list.rows) do eq(table.concat(r.__clicks or {}, ","), "LeftButtonUp", "rows: the left button only") end
  local sent = count("C_AuctionHouse.SendSearchQuery")
  sell("Bright Cloak")
  eq(page.__shown, true, "the Sell tab")
  eq(bagRow(1).item.name, "Bright Cloak", "on top")
  eq(count("C_AuctionHouse.SendSearchQuery"), sent, "Sell > sends nothing")
  click(bagRow(1))
  results(key(9774), { row(2, 141000) })
  typePrice("6", "00", "00") -- 60000
  eq(card("Profit on this lot"), sg(60000 - 3000 - 50000 - 500), "the cost and the 500 fee")
  typePrice("5", "31", "57") -- ceil(50500 / 0.95) = 53158
  eq(text("|cffff4a3aBelow"), "|cffff4a3aBelow break-even (5g 31s 58c)|r", "break-even counts the fee")
  click(tab("Ledger"))
  local belt = holding("Posted Belt")
  click(belt)
  eq(belt.sell.__shown, false, "a listed lot has no Sell >")
  click(belt)
  sell("Gone Hat")
  eq(text("Gone Hat"), "Gone Hat is not in your bags")
end)

T("floating with auctions listed: no Cancel, Refresh or Check next; nothing sent", function()
  results(key(5000), { row(4, 1200) })
  results(key(9000), { row(9, 2900) })
  fire("OWNED_AUCTIONS_UPDATED")
  ok(ownedRow(805) or ownedRow(804), "undercut rows listed")
  fire("AUCTION_HOUSE_CLOSED")
  eq(page.__shown, true, "the floating panel stays")
  local q, s = count("C_AuctionHouse.QueryOwnedAuctions"), count("C_AuctionHouse.SendSearchQuery")
  for _, r in ipairs(ownedList.rows) do
    if r.__shown and r.cancel.__shown then
      eq(r.cancel.__enabled, false, "Cancel disabled"); eq(rawget(r.cancel, "auctionID"), nil, "and disarmed")
      eq(r.cancel.tooltipText, "Open the auction house")
      eq(#bareClick(r.cancel), 0, "a click cancels nothing")
    end
  end
  eq(count("C_AuctionHouse.GetCancelCost") > 0 and lastCall("C_AuctionHouse.GetCancelCost") ~= nil, true)
  local costs = count("C_AuctionHouse.GetCancelCost")
  fire("OWNED_AUCTIONS_UPDATED") -- a refresh while closed
  eq(count("C_AuctionHouse.GetCancelCost"), costs, "no cancel cost read away from the AH")
  eq(checkBtn.__enabled, false); eq(checkBtn.tooltipText, "Open the auction house")
  click(refreshBtn); click(checkBtn)
  eq(count("C_AuctionHouse.QueryOwnedAuctions"), q, "no query"); eq(count("C_AuctionHouse.SendSearchQuery"), s, "no search")
  fire("AUCTION_HOUSE_SHOW")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("no frames, font strings or textures are created by a refresh", function()
  local before = created()
  click(tab("Snipe")); click(tab("Sell"))
  click(bagRow(1))
  results(key(9774), { row(2, 141000) })
  typePrice("9", "", "")
  fire("OWNED_AUCTIONS_UPDATED"); fire("BAG_UPDATE_DELAYED"); runTickers()
  click(checkBtn)
  click(post); fire("AUCTION_HOUSE_POST_WARNING"); click(confirm); fire("AUCTION_HOUSE_POST_ERROR")
  QF.fire(QF.onLog, {})
  ok(checkBtn.next, "Your auctions listed")
  fire("AUCTION_HOUSE_AUCTION_CREATED", 799) -- a post from Blizzard's own Sell tab
  eq(created(), before, "built once")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("source: each restricted button's OnClick is exactly its one call, set once, with no other click script", function()
  local src = readFile(ADDON .. "SellUI.lua")
  for _, l in ipairs({
    'post:SetScript("OnClick", function() local p = QF.sell.ready; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.PostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end)',
    'confirm:SetScript("OnClick", function() local p = QF.sell.warn; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.ConfirmPostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end)',
    'b:SetScript("OnClick", function(self) local id = self.auctionID; if id then C_AuctionHouse.CancelAuction(id) end end)',
  }) do ok(src:find(l, 1, true), "exact OnClick: " .. l) end
  for _, fn in ipairs({ "PostItem", "ConfirmPostItem", "CancelAuction" }) do
    eq(select(2, src:gsub("C_AuctionHouse%." .. fn .. "%(", "")), 1, fn .. " appears once")
  end
  for _, bad in ipairs({ "pcall", "securecall", "HookScript", "PreClick", "OnMouseDown", "OnMouseUp", "hooksecurefunc", "AuctionHouseFrame" }) do
    ok(not src:find(bad, 1, true), "SellUI.lua contains " .. bad)
  end
  local buttons = { post, confirm }
  for _, r in ipairs(ownedList.rows) do buttons[#buttons + 1] = r.cancel end
  for _, b in ipairs(buttons) do
    eq(b.__type, "Button"); eq(b.__template, "UIPanelButtonTemplate"); eq(b.__name, nil, "no global name")
    eq(table.concat(b.__clicks, ","), "LeftButtonUp", "left clicks only")
    for k in pairs(b.__scripts) do ok(k == "OnClick" or k == "PostClick", "a " .. k .. " script") end
    local sets = 0
    for _, c in ipairs(calls) do
      if c.self == b then
        if c.name:find(":SetScript$") and c.args[1] == "OnClick" then sets = sets + 1 end
        ok(not c.name:find(":HookScript$"), "hooked")
        ok(not (c.name:find(":SetScript$") and (c.args[1] == "PreClick" or c.args[1] == "OnMouseDown")), "a " .. tostring(c.args[1]))
      end
    end
    eq(sets, 1, "OnClick set once")
  end
end)

-- Ideas tab (docs/PHASE6_SPEC.md B) -------------------------------------------------------------------
local QUERIES = { "SendBrowseQuery", "SendSearchQuery", "QueryOwnedAuctions", "ReplicateItems", "PlaceBid", "PostItem",
  "ConfirmPostItem", "CancelAuction" }
local function sent()
  local n = 0
  for _, q in ipairs(QUERIES) do n = n + count("C_AuctionHouse." .. q) end
  return n
end
local ideasPage, ideaCards, ideaBars = nil, {}, {}
local function shownCards()
  local t = {}
  for _, c in ipairs(ideaCards) do if c.__shown then t[#t + 1] = c end end
  return t
end
local function shownTitles()
  local t = {}
  for _, c in ipairs(shownCards()) do t[#t + 1] = c.title.__text end
  return table.concat(t, "|")
end
local function cardOf(id) for _, c in ipairs(shownCards()) do if c.item.id == id then return c end end end
local REPEAT = { id = "REPEAT WINNER:Junk Armor", kind = "REPEAT WINNER", title = "Snipe Junk Armor under 9g", why = "3 of 3 flips profitable.",
  score = 1, action = { text = "Create saved search", search = { name = "Junk Armor", text = "Junk Armor", maxPct = 0.55, suffixes = {} } } }
local realIdeas = QF.ideas

T("Ideas is the second tab: N suggestions, cards from a pool of 6 built once, the mockup's tag colours", function()
  -- a lot held 8 days (STALE LOT, from the real rules), at the front so the log stays in time order
  table.insert(QF.db.log, 1, { t = W.time - 8 * 86400, e = "buy", name = "Junk Armor", link = link(5000, "Junk Armor"), key = "5000",
    house = "F", amt = 3000 })
  local built = 0
  QF.ideas = function() built = built + 1; local list = realIdeas(); table.insert(list, 1, REPEAT); return list end -- a card with a search
  local before = created()
  local ideas = tab("Ideas")
  eq(ideas.__points[1][2], tab("Snipe"), "the second tab, after Snipe")
  click(ideas)
  for _, f in ipairs(frames) do
    if rawget(f, "why") and not rawget(f, "cells") then ideaCards[#ideaCards + 1] = f end -- Snipe rows have a why line too
    if rawget(f, "amount") then ideaBars[#ideaBars + 1] = f end
  end
  eq(#ideaCards, 6, "a pool of 6 cards"); eq(#ideaBars, 2, "two cap bars")
  ideasPage = ideaBars[1].__parent
  eq(ideasPage.__shown, true, "the Ideas page")
  local cards = QF.ideas()
  ok(#cards >= 2, "the REPEAT card and a real STALE LOT")
  local count = find(function(f) return f.__parent == ideasPage and f.__type == "FontString" and (f.__text or ""):find(" suggestion") end)
  eq(count.__text, #cards .. " suggestions", "N suggestions")
  local shown = shownCards()
  for i, c in ipairs(shown) do eq(c.item.id, cards[i].id, "card " .. i .. " in the engine's order") end
  eq(shown[1].tag.__text, "|cff1eff00REPEAT WINNER|r", "the kind tag in its colour")
  eq(shown[1].bg.__color[1], 0x0f / 255, "its background"); eq(shown[1].edge.__color[2], 0x5a / 255, "its border")
  eq(shown[1].title.__text, "Snipe Junk Armor under 9g"); eq(shown[1].why.__text, "3 of 3 flips profitable.")
  eq(shown[1].why.__tc[1], 0.85, "the reason in grey")
  eq(shown[1].act.__shown, true, "an action"); eq(shown[1].act.__text, "Create saved search")
  local stale = cardOf("STALE LOT:Junk Armor")
  ok(stale, "the real STALE LOT card shows")
  eq(stale.title.__text, "Junk Armor: held over a week"); eq(stale.act.__text, "Open in Sell")
  eq(stale.tag.__text, "|cffe8c48aSTALE LOT|r")
  eq(shown[1].__h, 44 + 24 + 8 + 28, "height: title rows, the reason, the action row")
  for _, b in ipairs(ideaBars) do eq(b.__shown, false, "no bar without a cap") end
  local n = created()
  eq(n - before, 0, "nothing created by showing it")
  local b = built
  fire("OWNED_AUCTIONS_UPDATED"); eq(built, b + 1, "rebuilt after the owned auctions are read")
  QF.fire(QF.onScanDone); eq(built, b + 2, "after a scan")
  QF.fire(QF.onLog, {}); eq(built, b + 3, "on onLog")
  click(tab("Sell"))
  fire("OWNED_AUCTIONS_UPDATED"); QF.fire(QF.onScanDone); QF.fire(QF.onLog, {})
  eq(built, b + 3, "not while hidden")
  click(tab("Ideas")); eq(built, b + 4, "on show")
  eq(created(), n, "refreshes create no frames, font strings or textures")
end)

T("cap bars: only when set; spent today and gold tied up of the cap; red at or over 100%; the list moves down", function()
  local o, count = QF.db.opt, find(function(f) return f.__parent == ideasPage and (f.__text or ""):find(" suggestion") end)
  o.dailyCap, o.tiedCap = 1, 1000
  QF.fire(QF.onLog, {})
  local spent, tied = QF.spentToday(), QF.ledger().hold.tiedUp
  ok(spent > 10000 and tied > 0 and tied < 10000000, "over the daily cap, under the tied-up cap")
  local d, t = ideaBars[1], ideaBars[2]
  eq(d.__shown, true); eq(t.__shown, true)
  eq(d.label.__text, "Spent today · " .. tb(spent) .. " of 1g 00s cap")
  eq(t.label.__text, "Gold tied up · " .. tb(tied) .. " of 1,000g cap")
  eq(d.amount.__w, 256, "full"); eq(d.amount.__color[1], 0.9, "red over the cap")
  eq(t.amount.__w, 256 * tied / 10000000, "the share of the cap"); eq(t.amount.__color[3], 0.9, "blue under it")
  eq(count.__points[#count.__points][3], -90, "the count under the bars")
  o.dailyCap = spent / 10000 -- exactly at the cap: red
  QF.fire(QF.onLog, {})
  eq(d.amount.__color[1], 0.9, "red at 100%")
  o.dailyCap = spent / 10000 + 0.01
  QF.fire(QF.onLog, {})
  eq(d.amount.__color[1], 1, "gold below it")
  o.dailyCap = 0
  QF.fire(QF.onLog, {})
  eq(d.__shown, false, "the daily bar hides at 0"); eq(t.__shown, true, "the other stays")
  o.tiedCap = 0
  QF.fire(QF.onLog, {})
  eq(t.__shown, false); eq(count.__points[#count.__points][3], -56, "the count moves back up")
end)

T("Open in Sell: the Sell tab with that item selected, and no search", function()
  local n = sent()
  click(cardOf("STALE LOT:Junk Armor").act)
  eq(page.__shown, true, "the Sell tab"); eq(ideasPage.__shown, false, "Ideas hidden")
  eq(S.sel and S.sel.name, "Junk Armor", "the item selected")
  eq(bagRow(1).item.name, "Junk Armor", "on top of In your bags"); eq(bagRow(1).__locked, true, "highlighted")
  eq(sent(), n, "no search: the user clicks its row for one")
  eq(#violations, 0, table.concat(violations, "; "))
  click(tab("Ideas"))
end)

T("Create saved search: the search added and opened in the editor; nothing sent; greyed out away from the AH", function()
  local n, list = sent(), QF.db.searches
  table.insert(list, 1, { name = "Old Search", text = "old", classes = {}, qualities = { 2 }, minLevel = 0, maxLevel = 0, ilvlMin = 0,
    ilvlMax = 0, maxPct = 0.5, minProfit = 0, suffixes = {}, uncollected = false, vendor = true, sound = true, rotate = true })
  local had = #list
  local c = cardOf("REPEAT WINNER:Junk Armor")
  eq(c.act.__enabled, true, "enabled at the AH")
  click(c.act)
  eq(#list, had + 1, "added"); local s = list[#list]
  eq(s.name, "Junk Armor"); eq(s.text, "Junk Armor"); eq(s.maxPct, 0.55); eq(#s.suffixes, 0)
  eq(s.minProfit, QF.db.opt.defaultMinProfit, "defaults for the rest"); eq(s.rotate, true); eq(table.concat(s.qualities, ","), "2,3,4")
  local editor = find(function(f) return rawget(f, "inputs") end)
  eq(editor.__shown, true, "the editor is open"); eq(editor.inputs.name.__text, "Junk Armor"); eq(editor.inputs.maxPct.__text, "55")
  eq(ideasPage.__shown, false, "on the Snipe tab")
  eq(sent(), n, "nothing sent")
  click(find(function(f) return f.__parent == editor and f.__text == "Cancel" end))
  eq(#list, had + 1, "Cancel keeps it as added")
  table.remove(list)
  fire("AUCTION_HOUSE_CLOSED") -- floating: the panel stays
  click(tab("Ideas"))
  c = cardOf("REPEAT WINNER:Junk Armor")
  eq(ideasPage.__shown, true, "Ideas works floating")
  eq(c.act.__enabled, false, "the editor needs the AH"); eq(c.act.tooltipText, "Open the auction house")
  local stale = cardOf("STALE LOT:Junk Armor")
  eq(stale.act.__enabled, true, "Open in Sell works floating"); eq(stale.act.tooltipText, nil)
  fire("AUCTION_HOUSE_SHOW")
  eq(c.act.__enabled, true, "enabled again with the AH"); eq(c.act.tooltipText, nil)
  eq(sent(), n, "nothing sent")
  table.remove(list, 1)
end)

T("dismiss: the X stores today and the title in db.dismissed; the card stays gone; the wheel scrolls one card", function()
  local stale = cardOf("STALE LOT:Junk Armor")
  local x = find(function(f) return f.__parent == stale and f.__template == "UIPanelCloseButtonNoScripts" end)
  ok(x, "the X")
  local n, made = sent(), created()
  click(x)
  eq(QF.db.dismissed["STALE LOT:Junk Armor"], QF.today() .. "|Junk Armor: held over a week", "stored with the title")
  eq(cardOf("STALE LOT:Junk Armor"), nil, "gone from the list")
  for _, c in ipairs(realIdeas()) do ok(c.id ~= "STALE LOT:Junk Armor", "still gone on a rebuild") end
  eq(sent(), n, "nothing sent")
  -- eight cards, one of each kind: the wheel scrolls one card, stops at the top and once the last shows
  local eight = {}
  for i, k in ipairs({ "REPEAT WINNER", "UNDERCUT", "STALE LOT", "FLOODED", "TREND", "TRAP", "FOCUS", "GOBLIN AH" }) do
    eight[i] = { id = k .. ":x", kind = k, title = "Card " .. i, why = "Why " .. i, score = 0,
      action = i <= 3 and { text = "Open in Sell", name = "x" } or nil }
  end
  QF.ideas = function() return eight end
  QF.fire(QF.onLog, {})
  local list = ideaCards[1].__parent
  local first = shownTitles()
  eq(first, "Card 1|Card 2|Card 3|Card 4", "as many as fit in 436 px: 3 x 104 + 76 and the gaps")
  local count = find(function(f) return f.__parent == ideasPage and (f.__text or ""):find(" suggestion") end)
  eq(count.__text, "8 suggestions · 1-4 shown, scroll for more", "the count says more are below")
  eq(first:sub(1, 13), "Card 1|Card 2", "from the top")
  eq(cardOf("UNDERCUT:x").act.__shown, true, "an action"); eq(cardOf("FLOODED:x").act.__shown, false, "none")
  eq(cardOf("FLOODED:x").__h, 44 + 24 + 8, "no action row")
  list.__scripts.OnMouseWheel(list, 1)
  eq(shownTitles(), first, "the top stops")
  list.__scripts.OnMouseWheel(list, -1)
  eq(shownTitles():sub(1, 13), "Card 2|Card 3", "one card down")
  for _ = 1, 10 do list.__scripts.OnMouseWheel(list, -1) end
  eq(shownTitles(), "Card 4|Card 5|Card 6|Card 7|Card 8", "the wheel stops once the last card shows")
  eq(cardOf("TRAP:x").tag.__text, "|cffff6050RISKY|r", "the TRAP card's tag reads RISKY; its kind stays TRAP")
  eq(count.__text, "8 suggestions · 4-8 shown", "the last card shows")
  local empty = find(function(f) return (f.__text or ""):find("^No suggestions right now") end)
  eq(empty.__shown, false, "no empty label with cards")
  QF.ideas = function() return {} end
  QF.fire(QF.onLog, {})
  eq(empty.__shown, true, "the empty label"); eq(count.__text, "0 suggestions"); eq(shownTitles(), "", "no cards")
  QF.ideas = function() return { eight[5] } end
  QF.fire(QF.onLog, {})
  eq(empty.__shown, false, "hidden again"); eq(count.__text, "1 suggestion", "all shown: no range")
  eq(created(), made, "dismissing and scrolling create nothing")
  QF.ideas = realIdeas
end)

T("audit: no rule 1/2 violation, AuctionHouseFrame untouched, only allowed globals, every C_ function original", function()
  eq(#violations, 0, table.concat(violations, "; "))
  ok(count("C_AuctionHouse.PostItem") >= 5 and count("C_AuctionHouse.ConfirmPostItem") >= 2 and count("C_AuctionHouse.CancelAuction") >= 3,
    "the flows above ran")
  for _, c in ipairs(calls) do ok(not c.name:find("^AuctionHouseFrame"), "called " .. c.name) end
  local allowed = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true, QuickFlips_Next = true,
    BINDING_HEADER_QUICKFLIPS = true, BINDING_NAME_QUICKFLIPS_NEXT = true }
  for _, k in ipairs(writes) do ok(allowed[k], "wrote global " .. k) end
  for nsName in pairs(API) do
    for k, fn in pairs(G[nsName]) do eq(fn, API_FNS[nsName .. "." .. k], nsName .. "." .. k .. " is the original") end
  end
end)

print(("glue_sell_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
