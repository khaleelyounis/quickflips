-- Sell tab test (Lua 5.1), from the repo root: lua5.1 tests/glue_sell_test.lua
-- Loads every file listed in QuickFlips.toc into one mock WoW with bags, item locations, the AH's sell, browse,
-- search and owned-auction API and a mock server (a post's CREATED 0.2 s later, its item gone first), fills the Sell
-- mockup's sample data (tests/fixtures/sell_sample.lua) and drives the v2 Sell tab (docs/V2_PHASE3_SPEC.md 17.2):
-- In your bags, pricing on screen, per-row Post (rule 1), the claim of each CREATED, Confirm post, Check now and Check
-- this item now, Your auctions and Cancel; then the Ideas tab. Every mock API and frame-method call is recorded.
-- Exit code 1 on any failure.
local root = (arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."
local ADDON = root .. "/QuickFlips/"
local F = dofile(root .. "/tests/fixtures/sell_sample.lua")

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

-- world ------------------------------------------------------------------------------------------
local W = { time = 1795549090, money = 10 ^ 9, ready = true, map = 1456, items = {}, bags = {}, search = {}, owned = {},
  keyInfo = {}, cancelCost = {}, timers = {}, tickers = {}, printed = {}, tooltipHooks = {}, browse = {}, full = true,
  posts = {}, nextAuction = 70000 }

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
function M.SetText(f, t) f.__text = t; if rawget(f, "__fs") then f.__fs.__text = t end end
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
function M.SetAlpha(f, a) f.__alpha = a end
function M.SetFontObject(f, o) f.__font = o end
function M.GetStringHeight() return 24 end -- two lines of a small font
function M.SetColorTexture(f, ...) f.__color = { ... } end
function M.HasFocus(f) return W.focus == f end
function M.SetFocus(f) W.focus = f end
function M.ClearFocus(f) if W.focus == f then W.focus = nil end end
-- text widths as the layout preview estimates them: characters x 0.55 x the font's size, colour codes left out
local function plainText(t) -- one per character (UTF-8 continuation bytes left out)
  return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|A.-|a", "##"):gsub("[\128-\191]", ""))
end
function M.GetStringWidth(f)
  local font = tostring(rawget(f, "__font") or rawget(f, "__template") or "")
  local px = 12
  if font:find("Med3") or font:find("Medium") then px = 14 elseif font:find("Large") then px = 16 elseif font:find("Huge") then px = 20 end
  return #plainText(rawget(f, "__text")) * 0.55 * px
end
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
function M.GetFontString(f)
  if not rawget(f, "__fs") then f.__fs = newObj("FontString", nil, f); f.__fs.__text = f.__text end
  return f.__fs
end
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
local function slotItem(loc) local b = W.bags[loc.bagID]; return b and b[loc.slotIndex] end
-- as in game: these AH and item calls reject a location with no item in it (Usage error), so callers must check
-- loc:IsValid() (C_Item.DoesItemExist) first
local function held(loc, fn)
  local it = slotItem(loc)
  if not it then error("bad argument #1 to '?' (Usage: " .. fn .. " on an empty item location)", 2) end
  return it
end
-- the mock server: a post's CREATED 0.2 s later (unless W.manual), its item taken from the slot first
local function serve(p, keep)
  if not keep and W.bags[p.loc.bagID][p.loc.slotIndex] == p.item then W.bags[p.loc.bagID][p.loc.slotIndex] = nil end
  W.nextAuction = W.nextAuction + 1
  p.auctionID = W.nextAuction
  fire("AUCTION_HOUSE_AUCTION_CREATED", W.nextAuction)
  fire("BAG_UPDATE_DELAYED")
end
local function restricted(name)
  return function(...)
    pressActions = pressActions + 1
    if not (ctx == "click" and ctxFrame and ctxFrame.__scripts.PostClick) then
      violations[#violations + 1] = name .. " from " .. ctx
    elseif pressActions > 1 then
      violations[#violations + 1] = name .. " twice in one click"
    end
    if name == "PostItem" or name == "ConfirmPostItem" then
      local loc = ...
      local p = { loc = loc, item = slotItem(loc), args = { ... } }
      if name == "PostItem" and W.warnDuring then fire("AUCTION_HOUSE_POST_WARNING") -- Blizzard asks during the call
      elseif name == "PostItem" and W.errDuring then fire(W.errDuring) -- or refuses during it
      else
        W.posts[#W.posts + 1] = p
        if not W.manual then W.timers[#W.timers + 1] = { at = W.time + 0.2, fn = function() serve(p) end } end
      end
    end
  end
end
local function find(pred)
  for _, f in ipairs(frames) do if pred(f) then return f end end
end
local function onClick(f, button) within("click", f, f.__scripts.OnClick, f, button or "LeftButton", false) end
local function postClick(f) within("postclick", f, f.__scripts.PostClick, f, "LeftButton", false) end
local function click(f)
  if f.__type == "CheckButton" then f.__checked = not f.__checked end -- the client toggles it before OnClick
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

-- the v2 shell's reads (phase 2b): the screen, the panel's scale and its edges (none: it docks)
function M.SetScale(f, s) f.__scale = s end
function M.GetScale(f) return f.__scale or 1 end
function M.GetWidth(f) if f == G.UIParent then return 2133 end return f.__w end
function M.GetHeight(f) if f == G.UIParent then return 1200 end return f.__h end
G.C_CVar = { GetCVarBool = function() return true end } -- colour-blind mode: money in letters
G.CreateAtlasMarkup = function(a, w, h) return "|A:" .. a .. ":" .. h .. ":" .. w .. "|a" end
G.GameTooltip = newObj("Frame", "GameTooltip", nil, nil, "GameTooltip")

-- bags: W.bags[bag] = { n = slots, [slot] = item }; an item location is the Blizzard mixin's table
local LocMT = { __index = {} }
local function idOf(x) return type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)")) end
local SLOTNAME = { [1] = "Head", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist", [10] = "Hands", [20] = "Chest" }
local DEP = { 0.05, 0.2, 0.6 }
local API = {
  C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return W.ready end,
    SendBrowseQuery = query("SendBrowseQuery"),
    SendSearchQuery = query("SendSearchQuery"),
    QueryOwnedAuctions = query("QueryOwnedAuctions"),
    RequestMoreBrowseResults = query("RequestMoreBrowseResults"),
    ReplicateItems = query("ReplicateItems"),
    GetBrowseResults = function() return W.browse end,
    HasFullBrowseResults = function() return W.full end,
    GetNumItemSearchResults = function() return #W.search end,
    GetItemSearchResultInfo = function(_, i) return W.search[i] end,
    GetItemKeyInfo = function(k) return W.keyInfo[k.itemID] or { quality = 2, isCommodity = false, isEquipment = true } end,
    GetOwnedAuctions = function() return W.owned end,
    GetTimeLeftBandInfo = function(band) return 0, ({ 1800, 7200, 43200, 172800 })[band] end,
    SupportsCopperValues = function() return true end,
    MakeItemKey = function(id, lvl, sfx, pet) return { itemID = id, itemLevel = lvl or 0, itemSuffix = sfx or 0, battlePetSpeciesID = pet or 0 } end,
    GetItemKeyFromItem = function(loc) local it = held(loc, "GetItemKeyFromItem"); return { itemID = it.id, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 } end,
    GetItemCommodityStatus = function(loc) local it = held(loc, "GetItemCommodityStatus"); return it.commodity and 2 or 1 end,
    IsSellItemValid = function(loc) local it = held(loc, "IsSellItemValid"); return not it.refused end,
    CalculateItemDeposit = function(loc, dur) local it = held(loc, "CalculateItemDeposit"); return math.floor((W.items[it.id].vendor or 0) * DEP[dur]) end,
    GetCancelCost = function(id) return W.cancelCost[id] or 0 end,
    CanCancelAuction = function() return not W.noCancel end,
    PlaceBid = restricted("PlaceBid"),
    PostItem = restricted("PostItem"),
    ConfirmPostItem = restricted("ConfirmPostItem"),
    CancelAuction = restricted("CancelAuction"),
  },
  C_Item = {
    GetItemInfoInstant = function(x)
      local id, it = idOf(x), W.items[idOf(x)]
      if id then return id, "", "", "", 0, it and it.class or 15, it and it.sub or 0 end
    end,
    RequestLoadItemDataByID = function() end,
    GetItemInfo = function(x)
      local it = W.items[idOf(x)]
      if it then return it.name, nil, 2, it.ilvl or 30, it.req or 0, "", "", it.stack or 1, "", 0, it.vendor end
    end,
    GetItemQualityByID = function() return 2 end,
    GetItemInventoryTypeByID = function(x) local it = W.items[idOf(x)]; return it and it.inv end,
    GetItemInventorySlotInfo = function(inv) return SLOTNAME[inv] end,
    GetItemIconByID = function(x) return 5000 + (idOf(x) or 0) end,
    GetItemSubClassInfo = function(class, sub) if class == 4 and sub == 4 then return "Plate" end end,
    GetDetailedItemLevelInfo = function() return 28 end,
    DoesItemExist = function(loc) return slotItem(loc) ~= nil end,
    GetItemGUID = function(loc) local it = slotItem(loc); return it and it.guid end,
  },
  C_Container = {
    GetContainerNumSlots = function(bag) return W.bags[bag] and W.bags[bag].n or 0 end,
    GetContainerItemInfo = function(bag, slot)
      local it = W.bags[bag] and W.bags[bag][slot]
      if it then return { hyperlink = it.link, iconFileID = it.icon, quality = 2, isBound = it.bound or false, itemID = it.id,
        stackCount = it.count or 1, hasNoValue = false, isLocked = false } end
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

-- data: the Sell mockup's bags, listings, lots and fair values (the fixture), plus the glue cases -----------------------
for id, it in pairs(F.items) do
  W.items[id] = { name = it[1], req = it[2], ilvl = it[3], inv = it[4], vendor = it[5], class = it[6] or 4, sub = it[7] or 4, stack = it[8] }
end
W.items[8000] = { name = "Bound Ring", vendor = 100 }
W.items[5000] = { name = "Junk Armor", vendor = 300 }
local guid = 0
local function bagItem(id, sfx, extra)
  guid = guid + 1
  local link = F.items[id] and F.link(id, sfx) or ("|cnIQ2:|Hitem:" .. id .. "::::::::::::|h[" .. W.items[id].name .. "]|h|r")
  local it = { id = id, sfx = sfx, link = link, guid = "Item-" .. guid, icon = 100 + id }
  for k, v in pairs(extra or {}) do it[k] = v end
  return it
end
-- backpack: the mockup's nine rows; bag 1: a bound ring (hidden), the step 1 and step 3 items, Junk Armor (Ideas)
local BAG0, BAG1 = {}, {}
for i, b in ipairs(F.bag) do BAG0[i] = bagItem(b[1], b[2], { count = b[4] }) end
BAG1 = { bagItem(8000, nil, { bound = true }), bagItem(9322, "of the Bear"), bagItem(9324), bagItem(5000) }
local function fillBags()
  W.bags[0], W.bags[1] = { n = 16 }, { n = 8 }
  for i, it in ipairs(BAG0) do W.bags[0][i] = it end
  for i, it in ipairs(BAG1) do W.bags[1][i] = it end
end
fillBags()
local today = math.floor(W.time / 86400)
local function lg(ago, e, id, sfx, extra)
  local r = { t = W.time - ago, e = e, name = F.name(id, sfx), link = F.link(id, sfx), key = F.key(id, sfx), house = "F" }
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end
local LOG = {}
for k = 1, 2 do -- the Commander's Leggings' two sales at 12g 99s: its last sale (Your usual)
  LOG[#LOG + 1] = lg((8 - k) * 86400, "buy", 9302, "of the Champion", { amt = 50000 })
  LOG[#LOG + 1] = lg((8 - k) * 86400 - 100, "post", 9302, "of the Champion", { amt = 129900, dep = 3300, dur = 2, fair = 117900 })
  LOG[#LOG + 1] = lg((8 - k) * 86400 - 50000, "sold", 9302, "of the Champion", { amt = 123405 })
end
for i, b in ipairs(F.bag) do
  if b[3] then LOG[#LOG + 1] = lg(9000 - i * 10, "buy", b[1], b[2], { amt = b[3] }) end
end
LOG[#LOG + 1] = lg(8000, "buy", 9322, "of the Bear", { amt = 15000 })
LOG[#LOG + 1] = lg(7990, "buy", 9324, nil, { amt = 31000 })

local ns = {}
local Core -- loaded below
G.QuickFlipsDB = { log = LOG, sfxBonus = F.bonus(today), h = { F = F.history(today), G = {} } }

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
for id in pairs(F.items) do QF.db.items[id] = F.facts(id) end
QF.loadItems()
QF.db.snap.F = { t = W.time - 35 * 60, n = 120, u = "", i = F.snap(Core) }
-- fair values: Data.lua's layers stand in (QF.market's f, as Sell and the post log read it)
local realMarket = QF.market
QF.market = function(key, id)
  local itemID = id or (key and Core.itemIDFromKey(key))
  local f = F.market(itemID)
  return f.v, f.ev, 8, nil, f
end
QF.fairChanged()
local LOG0 = {} -- the log as loaded: each test starts from it (its posts consume the lots)
for i, r in ipairs(QF.db.log) do LOG0[i] = r end

local function ex(c) return QF.money(c, "exact") end -- money as the screen shows it (colour-blind letters here)
local function tb(c) return QF.money(c, "table") end
local function pr(c) return QF.money(c, "price") end
local function tab(label) -- a tab of panel.tabBar by its label
  for _, b in pairs(QF.panel.tabBar.tabs) do if b.label.__text == label then return b end end
end
local function created()
  local n = 0
  for _, c in ipairs(calls) do if c.name == "CreateFrame" or c.name:find(":Create") and c.name ~= "ItemLocation:CreateFromBagAndSlot" then n = n + 1 end end
  return n
end
local QUERIES = { "SendBrowseQuery", "SendSearchQuery", "QueryOwnedAuctions", "ReplicateItems", "RequestMoreBrowseResults", "PlaceBid",
  "PostItem", "ConfirmPostItem", "CancelAuction" }
local function sent()
  local n = 0
  for _, q in ipairs(QUERIES) do n = n + count("C_AuctionHouse." .. q) end
  return n
end

-- the Sell page and its parts, as UI.lua names them
local page, bagList, D, RU, A, top
local function row(i) return bagList.rows[i] end
local function names()
  local t = {}
  for _, r in ipairs(bagList.rows) do if r.__shown and r.item then t[#t + 1] = r.item.name end end
  return t
end
local function rowNamed(name) for _, r in ipairs(bagList.rows) do if r.__shown and r.item and r.item.name == name then return r end end end
local function bags() fire("BAG_UPDATE_DELAYED") end
local function noticeText() return page.notice.__shown and (page.notice.__text or "") end
local function barText()
  local t = {}
  for _, f in ipairs(frames) do if f.__parent == page.notice and f.__type == "FontString" and f.__shown then t[#t + 1] = f.__text or "" end end
  return table.concat(t, "")
end
local function reset()
  S.pend, S.warn, S.late, S.note, S.cancel, S.check, S.trace = nil, nil, {}, nil, nil, nil, nil
  S.rowMode, S.custom, S.dur, S.x, S.same, S.posted, S.released, S.live, S.liveItem = {}, {}, {}, {}, {}, {}, {}, {}, {}
  S.mode, S.sort, S.order, S.view, S.sel = "suggested", "bag", nil, "bags", nil
  W.timers, W.posts, W.focus = {}, {}, nil
  W.ready, W.manual, W.errDuring, W.warnDuring, W.money = true, nil, nil, nil, 10 ^ 9
  QF.db.opt.sellDetails, QF.db.opt.sellDur = true, 2
  QF.db.log = {}
  for i, r in ipairs(LOG0) do QF.db.log[i] = r end
  QF.db.snap.F.t = W.time - 35 * 60
  QF.fairChanged()
  fillBags()
  bagList.offset = 0
  bags()
end
local function link(id, name) return "|cnIQ2:|Hitem:" .. id .. "::::::::::::|h[" .. name .. "]|h|r" end
local function postsLogged(from)
  local t = {}
  for i = from + 1, #QF.db.log do if QF.db.log[i].e == "post" then t[#t + 1] = QF.db.log[i] end end
  return t
end

-- tests ------------------------------------------------------------------------------------------
local LOFTY, CMD, EMERALD, GLORIOUS = F.name(9301, "of the Defender"), F.name(9302, "of the Champion"), F.name(9303, "of the Defender"),
  F.name(9304, "of the Defender")
local GAUNT, VAMB, ORE, BOOTS, LEGS = F.name(9305, "of the Knight"), F.name(9306, "of the Champion"), F.name(9307), F.name(9308, "of the Champion"),
  F.name(9309, "of the Champion")
local STEP1, STEP3 = F.name(9322, "of the Bear"), F.name(9324)

T("floating: the Sell tab shows and prices, sends nothing and arms no post", function()
  slash("ledger") -- the AH has never been opened: the panel floats
  local sell = tab("Sell")
  eq(sell.__points[1][2], tab("Market"), "the fourth tab, after Market")
  click(sell)
  page = QF.ui.pages.sell
  bagList, D, RU, A, top = page.bagList, page.D, page.RU, page.A, page.top
  eq(page.__shown, true, "Sell works floating")
  local at = page.__points[1]
  eq(at[1] .. " " .. at[2] .. " " .. at[3], "TOPLEFT 0 0", "Sell is v2 (7.1): at the panel's top, not re-hosted 16 px lower")
  eq(QF.db.opt.sellDetails, true, "a new install shows the details"); eq(D.frame.__shown, true)
  eq(row(1).item.name, LOFTY, "priced from scan data")
  eq(row(1).pb.__enabled, false, "Post disabled"); eq(row(1).pb.tooltipText, "Open the Auction House", "and says why")
  eq(row(1).pb.post, nil, "no prepared post")
  eq(D.checkNow.__enabled, false, "Check now needs the AH"); eq(D.checkItem.__enabled, false, "Check this item now too")
  eq(sent(), 0, "nothing sent")
  QF.panel:Hide()
end)

T("the bag list (178): every sellable item in bag order, bound hidden, a stack greyed; lots flagged; no request", function()
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
  reset()
  QF.db.opt.sellDetails = false -- 11 rows in view
  bags()
  eq(table.concat(names(), "|"), table.concat({ LOFTY, CMD, EMERALD, GLORIOUS, GAUNT, VAMB, ORE, BOOTS, LEGS, STEP1, STEP3 }, "|"),
    "bag order; the bound ring hidden")
  eq(top.view.parts[1].__text, "In your bags 12", "the count: items and the stack (Junk Armor is the 12th)")
  local ore = rowNamed(ORE)
  eq(ore.item.kind, "stack"); eq(ore.name.__text, "|cff1eff00Iron Ore ×35|r", "its count")
  eq(ore.meta.__text, "Stackable: sell it in Blizzard's Sell tab"); eq(ore.__alpha, 0.7, "greyed")
  eq(ore.pb.__shown, false, "no Post"); eq(ore.at.__text, "-", "no price"); eq(ore.rank.__text, "-")
  eq(row(1).item.lot.cost, 26969, "a ledger lot: its cost"); eq(rowNamed(ORE).item.lot, nil, "no lot")
  -- each stackable test alone: a stack of 2 of an item that stacks to 1, and a single item that stacks to 20
  local two, one = bagItem(9311, nil, { count = 2 }), bagItem(9307)
  W.bags[0][10], W.bags[0][11] = two, one -- rows 10 and 11, in view
  bags()
  local function rowOf(g) for _, r in ipairs(bagList.rows) do if r.__shown and r.item.guid == g then return r end end end
  eq(rowOf(two.guid).item.kind, "stack", "a stack count above 1"); eq(rowOf(one.guid).item.kind, "stack", "a stack size above 1")
  W.bags[0][10], W.bags[0][11] = nil, nil
  bags()
  local n = 0
  for _, c in ipairs(calls) do
    if c.name == "C_AuctionHouse.IsSellItemValid" then
      n = n + 1
      ok(c.n == 2 and c.args[2] == false, "IsSellItemValid without Blizzard's error message")
    end
  end
  ok(n > 0, "IsSellItemValid read at the AH")
  eq(sent(), 0, "no request")
  QF.db.opt.sellDetails = true
  bags()
end)

T("6.4 on screen: price, rank, from and You make of every mockup row (acceptance 6: the Lofty rank)", function()
  reset()
  QF.db.opt.sellDetails = false
  bags()
  local want = { -- List at, Among similar, from, You make
    [LOFTY] = { "7g 98s", "12th of 16", "from 1g 87s", "+4g 88s" }, [CMD] = { "12g 99s", "4th of 5", "from 2g 75s", "+6g 74s" },
    [EMERALD] = { "5g 99s", "6th of 13", "from 2g 66s", "+2g 44s" }, [GLORIOUS] = { "4g 21s 06c", "29th of 32", "from 1g 15s", "+0s" },
    [GAUNT] = { "4g 49s", "Cheapest of 3", "from 4g 50s", "+1g 16s" }, [VAMB] = { "5g 14s", "19th of 20", "from 2g 10s", "+2g 88s" },
  }
  for name, w in pairs(want) do
    local r = rowNamed(name)
    eq(r.boxText.__text, w[1], name .. " List at"); eq(r.rank.__text, w[2], name .. " rank"); eq(r.from.__text, w[3], name .. " from")
    eq(r.make.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), w[4], name .. " You make")
  end
  ok(rowNamed(LOFTY).make.__text:find("4g 88s", 1, true), "You make = floor(79,800 x 0.95) - 26,969")
  eq(rowNamed(GAUNT).rank.__font, "GameFontHighlight", "Cheapest of 3 drops to 12 px (wider than 98 px at 14)")
  eq(rowNamed(LOFTY).rank.__font, "GameFontHighlightMedium", "12th of 16 stays 14 px")
  ok(rowNamed(LOFTY).rankTip.tipText:find("the 12th cheapest of 16 similar listings at your last scan (yours included, any suffix). Cheapest: 1g 87s. 3 under 3g 49s count here but not in the suggestion.", 1, true),
    "the rank's tooltip: " .. tostring(rowNamed(LOFTY).rankTip.tipText))
  eq(sent(), 0, "every row priced from scan data, no request")
  -- your own listing is left out of L: a Templar Legplates posted at 7g 00s takes one 7g 00s listing out
  QF.logEvent({ e = "post", name = "Templar Legplates", key = "9311", link = F.link(9311), amt = 70000, dep = 1 }) -- wipes the memos
  eq(rowNamed(LOFTY).rank.__text, "11th of 15", "one of the three 7g 00s is yours")
end)

T("the meta line's drop order, history's cases, the deposit without a basis, the posted row's sentence", function()
  reset()
  QF.db.opt.sellDetails = false
  bags()
  local lofty = rowNamed(LOFTY)
  eq(lofty.meta.__text, "Legs · paid 2g 69s 69c · 3 cheap skipped", "Req. dropped first")
  eq(lofty.metaFull, "Legs · Req. 50 · paid 2g 69s 69c · 3 cheap skipped", "the tooltip's full line")
  eq(rowNamed(EMERALD).meta.__text, "Chest · paid 3g 25s · same suffix: 1 listed")
  eq(rowNamed(LEGS).meta.__text, "Legs · paid 1g 25s · same suffix: none")
  QF.db.opt.sellDetails = true
  -- history: another suffix sold; sales seen; your own sales (Commander's, in the detail test)
  QF.db.log[#QF.db.log + 1] = lg(3 * 86400, "buy", 9303, "of the Champion", { amt = 1000 })
  QF.db.log[#QF.db.log + 1] = lg(3 * 86400 - 10, "post", 9303, "of the Champion", { amt = 129900, dep = 1 })
  QF.db.log[#QF.db.log + 1] = lg(2 * 86400, "sold", 9303, "of the Champion", { amt = 123405 })
  bags()
  QF.showSell(EMERALD)
  eq(D.hist.__text, "Listed per scan day: 3g 11s-5g 60s · another suffix sold at 12g 99s")
  QF.db.sales.F["9305"] = Core.salesPush(nil, today, { { p = 50000 }, { p = 52000 } })
  QF.showSell(GAUNT)
  eq(D.hist.__text, "Listed per scan day: 4g 50s-5g 25s · 2 sales seen, last 5g 20s")
  QF.db.sales.F["9305"] = nil
  QF.showSell(LOFTY)
  eq(D.hist.__text, "Listed per scan day: 6g 21s-6g 45s · no sales seen yet")
  -- no basis: "-" for You make, the vendor price on the deposit line, the floor at vendor + 1c
  W.bags[1][5] = bagItem(9301, "of the Defender")
  bags()
  QF.showSell(LOFTY)
  local guidB = W.bags[1][5].guid
  S.sel = guidB
  bags()
  eq(D.dep.__text, "8 h deposit 25s 34c, back if sold · vendor pays 1g 26s")
  eq(D.meta.__text, "Legs · Req. 50 · ilvl 55", "nothing paid")
  F.fair[9301] = 10000 -- a fair value under what a vendor pays, and no basis: held at the vendor price + 1c
  bags()
  eq(D.why.__text, "Fair value 1g 00s is under what a vendor pays, so the price is held at the vendor price + 1c, 1g 26s 71c.")
  eq(D.boxes[1].__text .. ":" .. D.boxes[2].__text .. ":" .. D.boxes[3].__text, "1:26:71", "12,670 + 1c")
  F.fair[9301] = 69900
  W.bags[1][5] = nil
  -- the posted row's sentence
  reset()
  click(row(1).pb)
  advance(0.2)
  click(row(1))
  eq(D.why.__text, "Posted for 8 h at 7g 98s. The row stays where it was, so the rows below never move.")
  eq(row(1).meta.__text, "Posted for 8 h at 7g 98s")
  eq(row(1).make.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), "+4g 88s", "its You make from its own basis")
end)

T("You make and the floor with sunk deposits (17.5 #4); same item on a row without a suffix is its own ID only", function()
  reset()
  QF.db.opt.sellDetails = false
  -- Lofty posted once at a 25s 34c deposit that expired: its lot has 2,534 sunk, so its basis is 29,503
  QF.db.log[#QF.db.log + 1] = lg(5000, "post", 9301, "of the Defender", { amt = 79800, dep = 2534, dur = 2 })
  QF.db.log[#QF.db.log + 1] = lg(4000, "expired", 9301, "of the Defender")
  bags()
  local r = row(1)
  eq(r.item.lot.sunk, 2534); eq(r.boxText.__text, "7g 98s")
  eq(r.make.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), "+4g 63s", "floor(79,800 x 0.95) - (26,969 + 2,534)")
  S.custom[r.item.guid] = 30000 -- over the cost's break-even (2g 83s 89c), under the basis's
  bags()
  eq(r.meta.__text, "Below break-even (" .. ex(Core.breakEven(29503, 0.05)) .. "): loses money", "the floor counts the sunk deposit")
  S.custom = {}
  QF.db.opt.sellDetails = true
  QF.showSell(LOFTY)
  eq(D.meta.__text, "Legs · Req. 50 · ilvl 55 · you paid 2g 95s 03c")
  -- a gear item without a suffix: its "same item" listings are its own ID's, not every unsuffixed similar one
  F.fair[9311] = 60000
  W.bags[0][10] = bagItem(9311)
  QF.db.opt.sellDetails = false
  bags()
  local same, base = 0, 0
  local t = rowNamed("Templar Legplates")
  for _, e in ipairs(t.item.m.L) do
    if e.same then same = same + 1 end
    if e.id == 9311 then base = base + 1 end
  end
  eq(same, 6, "its own six"); eq(base, 6); ok(#t.item.m.L > 6, "other unsuffixed legs are listed too")
  eq(t.meta.__text, "Legs · Req. 52 · same item: 6 listed")
  F.fair[9311], W.bags[0][10] = nil, nil
  QF.db.opt.sellDetails = true
end)

T("acceptance 5: every bag row has a price, no-price items through each fallback step with its words", function()
  reset()
  QF.db.opt.sellDetails = false
  bags()
  local g, s1, s3 = rowNamed(GAUNT), rowNamed(STEP1), rowNamed(STEP3)
  eq(s1.boxText.__text, "2g 99s", "step 1: p75 of the 3 similar listings - 1s"); eq(s1.meta.__text, "No price: under 3 in 4 similar listings")
  eq(g.boxText.__text, "4g 49s", "step 2: 1s under its cheapest"); eq(g.meta.__text, "No price: 1s under its cheapest, 4g 50s")
  eq(s3.boxText.__text, "3g 26s 32c", "step 3: break-even"); eq(s3.meta.__text, "No price: set it yourself")
  eq(s3.boxEdge.t.__color[1], 1, "step 3: the box outlined gold"); eq(g.boxEdge.t.__color[1], 0x6b / 255, "step 2: the frame edge")
  for _, n in ipairs({ GAUNT, STEP1, STEP3 }) do
    eq(rowNamed(n).meta.__tc[1], 0xe8 / 255, n .. ": the meta in warn")
    ok(rowNamed(n).pb.post, n .. ": armed with its price")
  end
  for _, r in ipairs(bagList.rows) do
    if r.__shown and r.item.kind == "item" then ok(r.pb.post and r.pb.post.buyout > 0, r.item.name .. " has a price") end
  end
  QF.showSell(STEP3)
  eq(D.why.__text, "No fair value and nothing similar listed: set the price yourself. It starts at break-even, 3g 26s 32c.")
  eq(D.boxes[1].edge.t.__shown, true, "its boxes outlined")
  QF.showSell(GAUNT)
  eq(D.why.__text, "No fair value yet (no similar items, 2 listings): 1s under its cheapest listing at your last scan (4g 50s): 4g 49s. Check this item now for live prices.")
  QF.showSell(STEP1)
  eq(D.why.__text, "No fair value yet (no similar items, 2 listings). Kept under 3 in 4 of the 3 similar listings: 2g 99s.")
end)

T("acceptance 1: 6 posts in 6 clicks give 6 auctions at the shown prices and 6 log posts for the right items", function()
  reset()
  QF.db.opt.sellDetails = false
  bags()
  local before, logged, shown = count("C_AuctionHouse.PostItem"), #QF.db.log, names()
  local want = {}
  for k = 1, 6 do
    local r = row(k)
    local p = r.pb.post
    ok(p, "row " .. k .. " armed: " .. tostring(r.pb.tooltipText))
    want[k] = { name = r.item.name, key = r.item.key, loc = p.loc, price = p.buyout, dep = p.dep }
    click(r.pb)
    local c = lastCall("C_AuctionHouse.PostItem")
    eq(c.args[1], want[k].loc, "row k's location"); eq(c.args[2], 2, "8 h"); eq(c.args[3], 1, "one item"); eq(c.args[4], nil, "no bid")
    eq(c.args[5], want[k].price, "its shown price")
    eq(row(k).posting.__shown, true, "Posting..."); eq(row(k).pb.__shown, false, "its Post hidden")
    eq(row(k + 1).item.name, shown[k + 1], "the next row's item, before CREATED")
    advance(0.2) -- CREATED, the item gone first, then BAG_UPDATE_DELAYED
    eq(row(k).item.kind, "posted", "row " .. k .. " is its placeholder"); eq(row(k).item.name, shown[k], "in its own position")
    eq(row(k).postedText.__text, "Posted 8 h"); eq(row(k).check.__shown, true, "the tick")
    eq(row(k + 1).item.name, shown[k + 1], "the next row's item never changes")
  end
  eq(count("C_AuctionHouse.PostItem") - before, 6, "exactly 6 PostItem calls")
  local p = postsLogged(logged)
  eq(#p, 6, "6 post entries")
  for k = 1, 6 do
    eq(p[k].name, want[k].name, "post " .. k .. " name"); eq(p[k].key, want[k].key, "key"); eq(p[k].amt, want[k].price, "amt")
    eq(p[k].dep, want[k].dep, "dep"); eq(p[k].dur, 2, "dur"); ok(p[k].id, "the auction ID")
  end
  eq(want[1].price, 79800); eq(want[2].price, 129900); eq(want[3].price, 59900); eq(want[4].price, 42106); eq(want[5].price, 44900)
  eq(want[6].price, 51400, "6.4's prices")
  eq(p[1].fair, 69900, "the post's fair value (Your usual's markup)")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("acceptance 2: a UI_ERROR_MESSAGE during post 2 never books post 3 as item 2, nor 2 as 3", function()
  -- (a) the error was real: no CREATED for 2
  reset()
  W.manual = true
  local logged = #QF.db.log
  click(row(2).pb)
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong")
  eq(S.pend, nil, "post 2 released"); eq(barText(), "The post failed: see Blizzard's message", "the notice")
  eq(#postsLogged(logged), 0, "nothing logged")
  ok(row(3).pb.post, "Post re-enabled")
  click(row(3).pb)
  serve(W.posts[#W.posts])
  local p = postsLogged(logged)
  eq(#p, 1); eq(p[1].name, EMERALD, "post 3's CREATED books item 3")
  eq(row(2).item.kind, "item", "item 2 stays an item row"); eq(row(2).item.name, CMD)
  -- (b) it was unrelated: post 2's CREATED comes after post 3's
  reset()
  W.manual = true
  logged = #QF.db.log
  click(row(2).pb)
  local p2 = W.posts[#W.posts]
  fire("UI_ERROR_MESSAGE", 1, "Not enough rage")
  click(row(3).pb)
  local p3 = W.posts[#W.posts]
  serve(p3)
  serve(p2)
  p = postsLogged(logged)
  eq(#p, 2); eq(p[1].name, EMERALD, "post 3's CREATED: item 3"); eq(p[1].id, p3.auctionID)
  eq(p[2].name, CMD, "post 2's late CREATED: item 2, not 3"); eq(p[2].id, p2.auctionID); eq(p[2].amt, 129900)
  eq(row(2).item.kind, "posted"); eq(row(3).item.kind, "posted")
end)

T("acceptance 2c: a failed post retried on the same item leaves no stale post to claim a later CREATED", function()
  reset()
  W.manual = true
  local logged = #QF.db.log
  click(row(2).pb)
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong")
  advance(1) -- the retry a second later (oldest-first would pick the failed one)
  ok(row(2).pb.post, "item 2 still in the bags: its Post re-armed")
  click(row(2))
  D.boxes[1].__text, D.boxes[2].__text, D.boxes[3].__text = "12", "00", "00"
  D.boxes[1].__scripts.OnTextChanged(D.boxes[1], true) -- a new price for the retry
  eq(row(2).pb.post.buyout, 120000)
  click(row(2).pb) -- the retry: same item
  serve(W.posts[#W.posts])
  eq(S.pend, nil, "the retry's CREATED resolves it"); eq(#S.late, 0, "the failed post of the same item dropped too")
  advance(5)
  eq(barText() == "No answer from the server: check Your auctions", false, "no false No answer")
  click(row(3).pb)
  serve(W.posts[#W.posts])
  local p = postsLogged(logged)
  eq(#p, 2); eq(p[1].name, CMD, "the retry books item 2"); eq(p[1].amt, 120000, "at the retry's price")
  eq(p[2].name, EMERALD, "post 3 booked as item 3")
  eq(#S.late, 0)
  -- the error was unrelated and the retry waits for a confirm: the first post's CREATED also ends the retry
  reset()
  W.manual = true
  logged = #QF.db.log
  click(row(2).pb)
  fire("UI_ERROR_MESSAGE", 1, "Not enough rage")
  W.warnDuring = true
  click(row(2).pb)
  W.warnDuring = nil
  ok(S.warn, "the retry waits for Confirm post")
  serve(W.posts[#W.posts]) -- the first post went through
  eq(S.pend, nil, "the item's auction exists: the retry dropped"); eq(S.warn, nil, "Confirm post has nothing to confirm")
  eq(#S.late, 0); p = postsLogged(logged)
  eq(#p, 1); eq(p[1].name, CMD)
end)

T("acceptance 3: a CREATED after the 5 s timeout books its own item; a late one with both still in the bags books nothing", function()
  reset()
  W.manual = true
  local logged = #QF.db.log
  click(row(2).pb)
  local p2 = W.posts[#W.posts]
  advance(5)
  eq(S.pend, nil, "released after 5 s"); eq(barText(), "No answer from the server: check Your auctions")
  eq(#S.late, 1, "kept for a late CREATED")
  click(row(3).pb)
  local p3 = W.posts[#W.posts]
  serve(p2) -- item 2 removed first
  local p = postsLogged(logged)
  eq(#p, 1); eq(p[1].name, CMD, "the late CREATED books item 2"); eq(p[1].id, p2.auctionID)
  ok(S.pend, "post 3 still the unresolved one")
  serve(p3)
  p = postsLogged(logged)
  eq(#p, 2); eq(p[2].name, EMERALD, "post 3's CREATED books item 3")
  -- both still in the bags: not ours, logged unfilled
  click(row(4).pb)
  advance(5)
  click(row(5).pb)
  local n = #QF.db.log
  fire("AUCTION_HOUSE_AUCTION_CREATED", 99001) -- nothing has left the bags
  local e = QF.db.log[#QF.db.log]
  eq(#QF.db.log, n + 1); eq(e.e, "post"); eq(e.id, 99001); eq(e.name, nil, "unfilled: no item named"); eq(e.amt, nil)
  ok(S.pend, "post 5 still pending"); eq(#S.late, 1, "post 4 still late")
  local four = S.late[1]
  advance(61) -- post 5 times out on the way (5 s), post 4 is 61 s late
  eq(QF.claimPost(99002), nil, "nothing has left the bags")
  for _, x in ipairs(S.late) do ok(x ~= four, "late entries expire after 60 s") end
  eq(#S.late, 1, "post 5 (released after 5 s) is still kept")
end)

T("acceptance 4 and 7: a click while a post is unresolved does nothing; a double-click never posts the next row", function()
  reset()
  W.manual = true
  local before = count("C_AuctionHouse.PostItem")
  click(row(1).pb)
  ok(S.pend, "unresolved")
  for i = 1, 5 do
    local pb = row(i).pb
    eq(pb.post, nil, "row " .. i .. ": no prepared post")
    if i > 1 then eq(pb.__enabled, false, "disabled"); eq(pb.tooltipText, "Waiting for the last post to be confirmed") end
    click(pb) -- OnClick reads nil: no call
  end
  eq(count("C_AuctionHouse.PostItem"), before + 1, "no other PostItem"); eq(count("C_AuctionHouse.ConfirmPostItem"), 0)
  -- a double-click: two clicks on row 2's Post in one frame
  reset()
  before = count("C_AuctionHouse.PostItem")
  local second = row(2)
  click(row(1).pb)
  click(row(1).pb)
  eq(count("C_AuctionHouse.PostItem"), before + 1, "one PostItem for two clicks")
  advance(0.2)
  eq(row(1).item.kind, "posted", "row 1 a placeholder, not moved")
  eq(row(1).pb.__shown, false, "no Post under the pointer")
  local n = sent()
  click(row(1)) -- the second click lands on row 1 itself
  eq(sent(), n, "it selects; nothing sent"); eq(S.sel, row(1).item.guid)
  eq(row(2), second); eq(row(2).item.kind, "item", "row 2 unposted"); eq(row(2).item.name, CMD)
end)

T("acceptance 7 on the release paths: a released post whose item has left keeps its row; the next row never slides under the pointer", function()
  -- an unrelated UI error releases post 2, then its item leaves before the double-click's second click
  reset()
  W.manual = true
  local before, second = count("C_AuctionHouse.PostItem"), row(2)
  click(row(2).pb)
  fire("UI_ERROR_MESSAGE", 1, "Not enough rage")
  eq(S.pend, nil, "released"); eq(#S.late, 1)
  W.bags[0][2] = nil -- the server took it: the post went through, its CREATED not here yet
  bags()
  eq(row(2), second); eq(row(2).item.kind, "posting", "its row stays, a placeholder"); eq(row(2).item.name, CMD)
  eq(row(2).posting.__shown, true, "Posting..."); eq(row(2).pb.__shown, false, "no Post under the pointer"); eq(row(2).pb.post, nil)
  eq(row(2).make.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), "+6g 74s", "its You make from its post's model")
  eq(row(3).item.name, EMERALD, "the next row has not moved up"); ok(row(3).pb.post, "the others armed again")
  click(row(2).pb)
  eq(count("C_AuctionHouse.PostItem"), before + 1, "the second click posts nothing")
  local logged = #QF.db.log
  serve(W.posts[#W.posts])
  eq(postsLogged(logged)[1].name, CMD, "its late CREATED books item 2")
  eq(row(2).item.kind, "posted", "the posted placeholder, same row"); eq(row(3).item.name, EMERALD)
  -- the 5 s timeout with the item already gone
  reset()
  W.manual = true
  click(row(2).pb)
  W.bags[0][2] = nil
  bags()
  eq(row(2).item.kind, "posting")
  advance(5)
  eq(barText(), "No answer from the server: check Your auctions")
  bags()
  eq(row(2).item.kind, "posting", "still its row after the timeout"); eq(row(2).pb.post, nil); eq(row(3).item.name, EMERALD)
  click(row(2))
  eq(D.why.__text, "Posting for 8 h at 12g 99s: waiting for the server. The row stays where it was.")
  S.dur[row(3).item.guid] = 3
  bags()
  click(row(3).pb) -- another post now pending, for 24 h
  ok(S.pend and S.pend.dur == 3)
  click(row(2))
  eq(D.why.__text, "Posting for 8 h at 12g 99s: waiting for the server. The row stays where it was.", "its own duration, not the pending one's")
  -- released placeholders go with the page, as the posted ones
  click(tab("Ledger")); click(tab("Sell"))
  eq(next(S.released), nil); eq(row(2).item.name, EMERALD, "gone with the page")
end)

T("the other release paths: AUCTION_HOUSE_POST_ERROR, the AH closing and Confirm post's own 5 s", function()
  reset()
  W.manual = true
  click(row(1).pb)
  fire("AUCTION_HOUSE_POST_ERROR")
  eq(S.pend, nil, "POST_ERROR releases it"); eq(#S.late, 1, "kept for a late CREATED")
  eq(barText(), "The post failed: see Blizzard's message"); ok(row(2).pb.post, "Post on again")
  reset()
  W.errDuring = "AUCTION_HOUSE_POST_ERROR"
  click(row(1).pb)
  W.errDuring = nil
  eq(S.pend, nil, "a POST_ERROR during the call: nothing pending"); eq(barText(), "The post failed: see Blizzard's message")
  -- the AH closes with a post pending and a posted placeholder: the post released, the placeholders cleared
  reset()
  click(row(1).pb)
  advance(0.2)
  eq(row(1).item.kind, "posted")
  W.manual = true
  click(row(2).pb)
  W.bags[0][2] = nil -- its item already gone: a posting placeholder
  bags()
  eq(row(2).item.kind, "posting")
  fire("AUCTION_HOUSE_CLOSED")
  eq(S.pend, nil, "released when the AH closes"); eq(#S.late, 1, "kept for a late CREATED")
  eq(next(S.posted), nil, "the placeholders cleared"); eq(next(S.released), nil)
  eq(row(1).item.name, EMERALD, "the posted and the posting rows both gone")
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
  ok(row(1).pb.post, "armed again")
  -- Confirm post and no CREATED: released after 5 s, so the Post buttons never stay off until the AH closes
  reset()
  W.manual = true
  click(row(1).pb)
  fire("AUCTION_HOUSE_POST_WARNING")
  click(page.confirm)
  ok(S.pend, "still the unresolved post"); eq(row(2).pb.post, nil)
  advance(5)
  eq(S.pend, nil, "released 5 s after Confirm"); eq(#S.late, 1)
  eq(barText(), "No answer from the server: check Your auctions"); ok(row(2).pb.post, "Post on again")
end)

T("acceptance 8: no request on selection, tab open or any control that sends nothing", function()
  reset()
  local n, v = sent(), #violations
  click(tab("Snipe")); click(tab("Sell")) -- showing the tab
  click(top.view.parts[2]); click(top.view.parts[1]) -- the views
  click(row(3)); click(row(2).box); click(row(1).rankTip) -- rows, List at, the rank
  for _, name in ipairs({ "quick", "fair", "usual", "suggested" }) do click(RU.pts[name]) end -- ruler points
  click(D.minus); click(D.plus); click(D.sameBox); click(D.sameBox)
  for i = 1, 4 do click(top.mode.parts[i]) end
  click(top.sort); click(top.sort); click(top.details); click(top.details)
  click(top.dur.parts[3]); click(top.dur.parts[2]); click(D.dur.parts[1]); click(D.dur.parts[2])
  D.boxes[1].__text = "9"
  D.boxes[1].__scripts.OnTextChanged(D.boxes[1], true) -- typing
  D.boxes[1].__scripts.OnEnterPressed(D.boxes[1]) -- Enter: the next row, never a post
  bagList.__scripts.OnMouseWheel(bagList, -1); bagList.__scripts.OnMouseWheel(bagList, 1)
  runTickers()
  eq(sent(), n, "nothing sent"); eq(#violations, v, table.concat(violations, "; "))
end)

T("acceptance 9: the restricted lines exact and set once; every Post, Confirm and Cancel button as rule 1", function()
  local src = readFile(ADDON .. "SellUI.lua")
  local POST = 'local function postOnClick(self) local p = self.post; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.PostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end'
  for _, l in ipairs({ POST, 'pb:SetScript("OnClick", postOnClick)',
    'confirm:SetScript("OnClick", function() local p = QF.sell.warn; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.ConfirmPostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end)',
    'b:SetScript("OnClick", function(self) local id = self.auctionID; if id then C_AuctionHouse.CancelAuction(id) end end)',
  }) do
    local _, n = src:gsub(l:gsub("%p", "%%%0"), "")
    eq(n, 1, "exactly once: " .. l)
  end
  for _, fn in ipairs({ "PostItem", "ConfirmPostItem", "CancelAuction" }) do
    eq(select(2, src:gsub("C_AuctionHouse%." .. fn .. "%(", "")), 1, fn .. " appears once")
  end
  for _, bad in ipairs({ "pcall", "securecall", "HookScript", "PreClick", "OnMouseDown", "OnMouseUp", "hooksecurefunc" }) do
    ok(not src:find(bad, 1, true), "SellUI.lua contains " .. bad)
  end
  -- Blizzard's AH frame is only read, in one place: its Sell slot's item (ledger 189)
  eq(select(2, src:gsub("AuctionHouseFrame", "")), 1, "AuctionHouseFrame named once")
  ok(src:find("  local ah = AuctionHouseFrame\n  local sf = ah and ah.ItemSellFrame\n  local loc = sf and sf.GetItem and sf:GetItem()\n", 1, true),
    "only ItemSellFrame:GetItem() is read")
  local ui = readFile(ADDON .. "UI.lua")
  ok(ui:find('buy:SetScript("OnClick", function() local t = QF.snipe.target; if t then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)', 1, true), "Buy's line")
  local buttons, postFn = { page.confirm }, nil
  for _, r in ipairs(bagList.rows) do buttons[#buttons + 1] = r.pb end
  for _, r in ipairs(page.aucList.rows) do buttons[#buttons + 1] = r.cancel end
  eq(#buttons, 1 + 11 + 10, "11 Post, 1 Confirm, 10 Cancel buttons")
  for i, b in ipairs(buttons) do
    eq(b.__type, "Button"); eq(b.__template, "UIPanelButtonTemplate"); eq(b.__name, nil, "no global name")
    eq(table.concat(b.__clicks, ","), "LeftButtonUp", "left clicks only")
    for k in pairs(b.__scripts) do ok(k == "OnClick" or k == "PostClick", "a " .. k .. " script") end
    local sets = 0
    for _, c in ipairs(calls) do
      if c.self == b and c.name:find(":SetScript$") then
        if c.args[1] == "OnClick" then sets = sets + 1 end
        ok(c.args[1] == "OnClick" or c.args[1] == "PostClick", "a " .. tostring(c.args[1]))
      end
      ok(not (c.self == b and c.name:find(":HookScript$")), "hooked")
    end
    eq(sets, 1, "OnClick set exactly once")
    if i > 1 and i <= 12 then
      postFn = postFn or b.__scripts.OnClick
      eq(b.__scripts.OnClick, postFn, "every row's Post shares the one OnClick")
    end
  end
end)

T("a row whose item left its slot before the bag rescan: the 1 s repaint asks no AH item call about the empty slot", function()
  -- in game (2026-11-27): SellUI's tick repainted a row whose slot had just gone empty, and CalculateItemDeposit raised
  -- a Usage error on that location; the strict mock raises the same error, so this fails if any call skips the check
  reset()
  local r1 = row(1)
  local name = r1.item.name
  W.bags[0][1] = nil -- gone (posted elsewhere, or moved), no BAG_UPDATE_DELAYED yet
  local n = #calls
  runTickers()
  eq(rowNamed(name) ~= nil, true, "the row stays until the rescan")
  eq(rowNamed(name).pb.post, nil, "nothing prepared for an empty slot")
  eq(rowNamed(name).pb.tooltipText, "It moved in your bags: click Post again")
  local asked = 0
  for k = n + 1, #calls do
    local c, a = calls[k].name, calls[k].args and calls[k].args[1]
    if (c == "C_AuctionHouse.CalculateItemDeposit" or c == "C_AuctionHouse.IsSellItemValid"
      or c == "C_AuctionHouse.GetItemCommodityStatus") and type(a) == "table" and a.bagID == 0 and a.slotIndex == 1 then
      asked = asked + 1
    end
  end
  eq(asked, 0, "no AH item call on the empty slot (the other rows' items are still there and may be asked)")
end)

T("PostClick paths: nothing armed, the item moved, an error or a warning during the call; every Post off before the guard", function()
  reset()
  W.manual = true
  local r1 = row(1)
  local armed = r1.pb.post
  r1.pb.post = nil
  local n = #calls
  postClick(r1.pb) -- OnClick read nil: no call, nothing booked or disabled
  eq(S.pend, nil); for k = n + 1, #calls do ok(calls[k].name ~= "Button:Disable", "nothing disabled") end
  -- the item moved to another slot before the click: OnClick's guard fails, so no call
  r1.pb.post = armed
  local it = W.bags[0][1]
  W.bags[0][1], W.bags[0][12] = nil, it
  n = #calls
  click(r1.pb)
  local off = 0
  for k = n + 1, #calls do if calls[k].name == "Button:Disable" then off = off + 1 end end
  eq(off, 11, "every row's Post disabled first, even here")
  eq(S.pend, nil, "no pending post"); eq(barText(), "It moved in your bags: click Post again")
  eq(#W.posts, 0, "no PostItem reached the server")
  -- another item in its slot: the slot is valid, the GUID is not the row's, so OnClick makes no call
  W.bags[0][1] = bagItem(9308, "of the Champion")
  r1.pb.post = armed
  local before = count("C_AuctionHouse.PostItem")
  click(r1.pb)
  eq(count("C_AuctionHouse.PostItem"), before, "the GUID guard: no PostItem for another item"); eq(S.pend, nil)
  eq(barText(), "It moved in your bags: click Post again")
  -- an error during the call itself
  reset()
  W.errDuring = "AUCTION_HOUSE_SHOW_ERROR"
  click(row(1).pb)
  eq(S.pend, nil, "not pending"); eq(barText(), "The post failed: see Blizzard's message")
  ok(row(1).pb.post, "Post on again")
  -- a warning during the call: straight to Confirm
  reset()
  W.warnDuring = true
  click(row(1).pb)
  ok(S.pend and S.warn == S.pend, "pending and waiting for the confirm")
  eq(page.confirm.__shown, true, "Confirm post shown")
  ok(barText():find("^Blizzard asks you to confirm: "), barText())
  W.warnDuring = nil
end)

T("the claim rule: one pending post claimed with its item in the bags; with late ones, the oldest that left; Blizzard's posts unfilled", function()
  reset()
  W.manual = true
  click(row(1).pb)
  local p = QF.claimPost(80001) -- the item is still in the bags (no bag read needed)
  ok(p, "claimed"); eq(p.name, LOFTY); eq(p.amt, 79800); eq(p.qty, 1); eq(p.dur, 2)
  eq(S.trace.here, true, "in its slot after the click"); eq(S.trace.gone, false, "still in the bags at CREATED")
  ok(S.trace.after, "the CREATED delay")
  bags()
  eq(row(1).item.kind, "posted", "the placeholder (the item still in the bag is not listed twice)")
  eq(row(2).item.name, CMD, "the posted item still in its slot is not a second row")
  W.bags[0][1] = nil -- now it leaves
  bags()
  eq(row(1).item.kind, "posted"); eq(row(2).item.name, CMD, "nothing slides up when it leaves")
  eq(QF.claimPost(80002), nil, "no candidate: not ours (a post from Blizzard's own Sell tab)")
  -- with a late post, only an item that left is claimed, oldest first
  reset()
  W.manual = true
  click(row(2).pb); advance(5)
  click(row(3).pb); advance(5)
  click(row(4).pb)
  eq(#S.late, 2)
  eq(QF.claimPost(80003), nil, "none has left the bags: not by order alone")
  W.bags[0][3], W.bags[0][2] = nil, nil
  eq(QF.claimPost(80004).name, CMD, "the oldest that left: item 2")
  eq(QF.claimPost(80005).name, EMERALD, "then item 3")
  eq(#S.late, 0, "both claimed")
  eq(QF.claimPost(80006).name, GLORIOUS, "now the one unresolved post's (no bag read)")
  -- the call took the item before PostClick ran (open check 12): still booked as pending, and /qf stats says so
  reset()
  W.manual = true
  local pb = row(1).pb
  onClick(pb)
  W.bags[0][1] = nil
  postClick(pb)
  ok(S.pend, "pending: the call took it"); eq(S.trace.here, false, "not in its slot after the click")
  serve(W.posts[#W.posts])
  eq(S.trace.gone, true); eq(row(1).item.kind, "posted"); eq(row(2).item.name, CMD)
  local said = #W.printed
  slash("stats")
  local line
  for i = said + 1, #W.printed do if W.printed[i]:find("last Sell post", 1, true) then line = W.printed[i] end end
  ok(line and line:find("in its slot after the click: no · gone from the bags at CREATED: yes", 1, true), tostring(line))
end)

T("the enable rule (11.2): each condition alone disables Post with its reason; THROTTLED_SYSTEM_READY re-enables", function()
  reset()
  local function why() bags(); return row(1).pb.post == nil and row(1).pb.tooltipText end
  eq(why(), false, "armed")
  eq(row(1).pb.tooltipText, "Posts this one item for 8 h at 7g 98s. AH action: 1 auction.")
  W.ready = false
  eq(why(), "Busy: the Auction House needs a moment")
  W.ready = true
  fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  ok(row(1).pb.post, "re-enabled at once"); eq(row(1).pb.__enabled, true)
  W.money = 2533
  eq(why(), "Not enough gold for the 25s 34c deposit")
  W.money = 10 ^ 9
  S.custom[row(1).item.guid] = 0
  eq(why(), "Enter a price")
  S.custom = {}
  W.bags[0][1].refused = true
  bags()
  eq(row(1).item.name, CMD, "an item the AH refuses is hidden at the AH")
  W.bags[0][1].refused = nil
  W.bags[0][1].commodity = true
  bags()
  eq(row(1).item.kind, "stack", "a commodity is a stack row"); eq(row(1).pb.__shown, false, "no Post at all")
  W.bags[0][1].commodity = nil
  bags()
  local it = W.bags[0][1]
  local was = it.guid
  it.guid = "Item-elsewhere" -- the slot holds another item (GUID) since the last rebuild
  runTickers() -- the 1 s tick re-arms from the rows it has
  eq(row(1).pb.post, nil); eq(row(1).pb.tooltipText, "It moved in your bags: click Post again")
  it.guid = was
  -- the AH stops taking the item, or calls it a commodity, after the last rebuild: the tick's re-arm says so
  it.refused = true
  runTickers()
  eq(row(1).pb.post, nil); eq(row(1).pb.tooltipText, "Blizzard won't take this item")
  it.refused, it.commodity = nil, true
  runTickers()
  eq(row(1).pb.post, nil); eq(row(1).pb.tooltipText, "Blizzard won't take this item", "not an Item for the AH")
  it.commodity = nil
  reset()
  S.warn = { loc = row(1).item.loc, guid = "x", name = "X", buyout = 1 }
  bags()
  eq(row(1).pb.tooltipText, "Waiting for the last post to be confirmed")
  S.warn = nil
  fire("AUCTION_HOUSE_CLOSED")
  eq(row(1).pb.tooltipText, "Open the Auction House")
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
  ok(row(1).pb.post, "armed again")
end)

T("Blizzard's Sell slot (ledger 189): its item gets no prepared post and says why; re-checked on bag and cursor events and show; only GetItem read", function()
  reset()
  local seen, held, sf = {}, nil, nil
  local function strict(name, fields) -- every read and write of Blizzard's frames recorded
    return setmetatable({}, { __index = function(_, k) seen[#seen + 1] = name .. "." .. tostring(k); return fields[k] end,
      __newindex = function(_, k) seen[#seen + 1] = name .. "." .. tostring(k) .. "=" end })
  end
  sf = strict("ItemSellFrame", { GetItem = function(self) seen[#seen + 1] = "GetItem(" .. tostring(self == sf) .. ")"; return held end })
  G.AuctionHouseFrame = strict("AuctionHouseFrame", { ItemSellFrame = sf })
  bags()
  ok(row(2).pb.post, "nothing in Blizzard's slot: armed")
  held = { bagID = 0, slotIndex = 2 } -- the Commander's Leggings dropped into Blizzard's Sell slot (it stays in its bag slot)
  fire("CURSOR_CHANGED")
  local why = "In Blizzard's Sell tab: post it there, or take it out"
  local r = row(2)
  eq(r.item.name, CMD); eq(r.pb.post, nil, "no prepared post"); eq(r.pb.__enabled, false); eq(r.pb.tooltipText, why)
  eq(r.meta.__text, "In Blizzard's Sell tab: post or take it out", "the row says why, in the line's room")
  eq(r.metaFull, why, "its tooltip in full"); eq(r.meta.__tc[1], 0xe8 / 255, "in warn")
  ok(row(1).pb.post and row(3).pb.post, "the other rows armed")
  local n = count("C_AuctionHouse.PostItem")
  click(r.pb)
  eq(count("C_AuctionHouse.PostItem"), n, "the unchanged OnClick reads nil: nothing posted"); eq(S.pend, nil)
  held = nil
  fire("CURSOR_CHANGED")
  ok(row(2).pb.post, "taken out: armed again"); eq(row(2).meta.__text, "Legs · paid 5g 60s · 2 cheap skipped", "its own meta again")
  held = { bagID = 0, slotIndex = 2 }
  bags()
  eq(row(2).pb.post, nil, "re-checked on BAG_UPDATE_DELAYED")
  held = nil
  bags()
  ok(row(2).pb.post)
  click(tab("Ledger"))
  held = { bagID = 0, slotIndex = 3 }
  click(tab("Sell"))
  eq(row(3).pb.tooltipText, why, "re-checked when the page shows"); ok(row(2).pb.post)
  held = { bagID = 1, slotIndex = 3 } -- the same slot number in another bag is not it
  bags()
  ok(row(3).pb.post, "bag and slot both compared")
  QF.db.opt.sellDetails = false
  held = { bagID = 0, slotIndex = 7 } -- the Iron Ore stack: a stack row has no Post and keeps its own line
  bags()
  eq(rowNamed(ORE).meta.__text, "Stackable: sell it in Blizzard's Sell tab")
  QF.db.opt.sellDetails = true
  for _, s in ipairs(seen) do
    ok(s == "AuctionHouseFrame.ItemSellFrame" or s == "ItemSellFrame.GetItem" or s == "GetItem(true)", "touched Blizzard's frame: " .. s)
  end
  ok(#seen > 0, "it was read")
  -- nothing read while the AH is closed; nil at every step is no item
  local k = #seen
  fire("AUCTION_HOUSE_CLOSED")
  eq(#seen, k, "not read away from the AH")
  G.AuctionHouseFrame = nil -- before the AH opens again, so the harness panel keeps floating
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
  for _, ah in ipairs({ false, strict("AuctionHouseFrame", {}), strict("AuctionHouseFrame", { ItemSellFrame = strict("ItemSellFrame", {}) }) }) do
    G.AuctionHouseFrame = ah or nil
    bags()
    ok(row(2).pb.post and row(3).pb.post, "no AH frame, no ItemSellFrame or no GetItem: every row armed")
  end
  G.AuctionHouseFrame = nil
  bags()
end)

T("an error or a warning from an earlier frame is not this click's (11.3: the same frame only)", function()
  reset()
  W.manual = true
  local logged = #QF.db.log
  fire("UI_ERROR_MESSAGE", 1, "Not enough rage") -- nothing pending
  advance(10)
  click(row(2).pb)
  ok(S.pend and S.pend.guid == row(2).item.guid, "row 2's post is pending")
  ok(barText() ~= "The post failed: see Blizzard's message", "no failure notice")
  serve(W.posts[#W.posts])
  eq(row(2).item.kind, "posted", "a placeholder in place"); eq(row(3).item.name, EMERALD, "the next row has not slid up")
  local p = postsLogged(logged)
  eq(#p, 1); eq(p[1].name, CMD, "booked as the clicked item")
  local n = count("C_AuctionHouse.PostItem")
  click(row(2).pb)
  eq(count("C_AuctionHouse.PostItem"), n, "the same spot clicked again posts nothing")
  reset()
  W.manual = true
  fire("AUCTION_HOUSE_POST_WARNING") -- nothing pending
  advance(10)
  click(row(3).pb)
  ok(S.pend, "pending"); eq(S.warn, nil, "no Confirm post for an old warning"); eq(page.confirm.__shown, false)
end)

T("bag 4 counts for the claim: a released post's item dragged to the fourth bag is not the next post's auction", function()
  reset()
  W.manual = true
  local logged = #QF.db.log
  click(row(2).pb)
  fire("UI_ERROR_MESSAGE", 1, "Not enough rage") -- post 2 released, kept for a late CREATED
  local it = W.bags[0][2]
  W.bags[0][2], W.bags[4] = nil, { n = 2, [1] = it } -- still in the bags
  bags()
  advance(1)
  local r = rowNamed(EMERALD)
  local price = r.pb.post.buyout
  click(r.pb)
  serve(W.posts[#W.posts])
  local p = postsLogged(logged)
  eq(#p, 1); eq(p[1].name, EMERALD, "the clicked item, not the one in bag 4"); eq(p[1].amt, price)
  eq(#S.late, 1, "post 2 still waits for its own CREATED")
  W.bags[4] = nil
  bags()
end)

T("rows never move: two placeholders in one slot keep their order; nothing selected selects the first item row", function()
  reset()
  click(row(1).pb)
  advance(0.2)
  W.bags[0][1], W.bags[0][8] = W.bags[0][8], nil -- the Revenant Boots moved into the posted Lofty Legguards' slot
  bags()
  eq(row(1).item.kind, "posted"); eq(row(2).item.name, BOOTS, "the boots after the placeholder")
  advance(1)
  click(row(2).pb)
  advance(0.2)
  eq(row(1).item.name, LOFTY, "the older placeholder first"); eq(row(2).item.name, BOOTS); eq(row(2).item.kind, "posted")
  eq(row(3).item.name, CMD, "the rows below never moved")
  reset()
  W.bags[0][1], W.bags[0][7] = W.bags[0][7], W.bags[0][1] -- the Iron Ore stack first
  S.sel = nil
  bags()
  eq(row(1).item.kind, "stack"); eq(S.sel, row(2).item.guid, "the first item row, not the stack")
end)

T("Your usual's markup (6.3): the median ask / fair of the flips once 10 record a fair, on screen", function()
  reset()
  for k = 1, 10 do -- ten Templar Legplates flips listed at 1.5x their fair; with the two Commander's at 1.10 the median is 1.50
    QF.db.log[#QF.db.log + 1] = lg(6000 - k * 30, "buy", 9311, nil, { amt = 40000 })
    QF.db.log[#QF.db.log + 1] = lg(6000 - k * 30 - 10, "post", 9311, nil, { amt = 75000, dep = 1, dur = 2, fair = 50000 })
    QF.db.log[#QF.db.log + 1] = lg(6000 - k * 30 - 20, "sold", 9311, nil, { amt = 71250 })
  end
  bags()
  click(top.mode.parts[4])
  eq(top.caption.__text, "Your last sale, else 1.50x fair")
  eq(row(1).boxText.__text, "10g 48s", "Lofty: 6g 99s x 1.50, to the silver")
  click(row(1))
  eq(D.why.__text:match("^Your usual: 1%.50x fair, 10g 48s%.") ~= nil, true, D.why.__text)
  click(top.mode.parts[1])
end)

T("POST_WARNING: the bar and Confirm post, its one ConfirmPostItem; the 60 s timeout drops it; Confirm's CREATED books it", function()
  reset()
  W.manual = true
  local logged, confirms = #QF.db.log, count("C_AuctionHouse.ConfirmPostItem")
  click(row(1).pb)
  fire("AUCTION_HOUSE_POST_WARNING")
  eq(barText(), "Blizzard asks you to confirm: |cff1eff00" .. LOFTY .. "|r at 7g 98s 00c")
  eq(page.confirm.__shown, true); eq(page.confirm.__text, "Confirm post")
  eq(page.confirm.tooltipText, "Posts it as Blizzard asked. AH action: 1 auction.")
  advance(30)
  ok(S.warn, "still waiting (no automatic confirm)"); eq(count("C_AuctionHouse.ConfirmPostItem"), confirms)
  eq(QF.claimPost(81000), nil, "a CREATED while it waits for the confirm is not it")
  click(page.confirm)
  local c = lastCall("C_AuctionHouse.ConfirmPostItem")
  local p = W.posts[1]
  eq(c.args[1], p.loc); eq(c.args[2], 2); eq(c.args[3], 1); eq(c.args[4], nil); eq(c.args[5], 79800)
  eq(S.warn, nil); ok(S.pend, "still the unresolved post"); eq(page.confirm.__shown, false)
  serve(W.posts[#W.posts])
  local posts = postsLogged(logged)
  eq(#posts, 1); eq(posts[1].name, LOFTY, "Confirm's CREATED books it")
  -- not confirmed in 60 s: dropped, not kept for a late CREATED
  reset()
  W.manual = true
  click(row(2).pb)
  fire("AUCTION_HOUSE_POST_WARNING")
  advance(61)
  eq(S.pend, nil); eq(S.warn, nil); eq(#S.late, 0, "dropped"); eq(barText(), "Not confirmed: post it again to list it")
  eq(count("C_AuctionHouse.ConfirmPostItem"), confirms + 1, "never automatic")
end)

T("rows stay in place: a placeholder keeps its index across bag updates; Most profit is fixed; the page hiding clears them", function()
  reset()
  click(row(1).pb)
  advance(0.2)
  eq(row(1).item.kind, "posted")
  W.bags[0][1] = bagItem(9308, "of the Champion") -- a new item in the posted one's slot
  bags()
  eq(row(1).item.kind, "posted", "the placeholder first"); eq(row(2).item.name, BOOTS, "the new item after it"); eq(row(3).item.name, CMD)
  W.bags[0][1] = nil
  bags()
  eq(row(1).item.kind, "posted"); eq(row(2).item.name, CMD, "nothing slides up")
  -- Most profit: fixed when chosen, kept by refreshes and a typed price
  click(top.sort)
  eq(top.sort.__text, "Sort: Most profit")
  local order = names()
  eq(order[1], CMD, "the most profit first: +6g 74s"); eq(S.order[#S.order], W.bags[0][7].guid, "the stack last")
  eq(S.order[#S.order - 1], W.bags[1][4].guid, "Junk Armor (no basis) before it")
  S.custom[W.bags[0][9].guid] = 999999
  bags()
  eq(table.concat(names(), "|"), table.concat(order, "|"), "a typed price and a refresh never re-sort")
  W.bags[1][5] = bagItem(9301, "of the Defender")
  bags()
  eq(S.order[#S.order], W.bags[1][5].guid, "a new item goes to the end")
  click(tab("Ledger")); click(tab("Sell")) -- shown again: the order is fixed again (4.4)
  eq(names()[1], LEGS, "the 99g typed on the Overlord's Legplates now first")
  click(top.sort)
  eq(top.sort.__text, "Sort: Bag order")
  click(tab("Ledger")); click(tab("Sell"))
  eq(next(S.posted), nil, "placeholders cleared when the page hid")
  eq(row(1).item.name, CMD, "the posted item is gone for good")
  W.bags[1][5] = nil
end)

T("selection, a typed price, a mode, a duration and a range follow the item's GUID; BAG_UPDATE_DELAYED only while visible", function()
  reset()
  click(row(3))
  local g = row(3).item.guid
  S.custom[g], S.rowMode[g], S.dur[g], S.x[g] = 65000, "quick", 3, 5
  local it = W.bags[0][3]
  QF.db.opt.sellDetails = false
  W.bags[0][3], W.bags[0][12] = nil, it -- moved further down the backpack
  bags()
  local r = rowNamed(EMERALD)
  eq(S.sel, g, "still selected"); eq(r.item.guid, g)
  eq(r.boxText.__text, "6g 50s", "its typed price"); eq(D.within.__text, "within 5", "its range")
  ok(r.pb.tooltipText:find("for 24 h", 1, true), "its Post says 24 h")
  QF.db.opt.sellDetails = true
  bags()
  eq(D.dur.i, 3, "its duration")
  local n = 0
  click(tab("Ledger"))
  local before = count("C_Container.GetContainerNumSlots")
  bags()
  eq(count("C_Container.GetContainerNumSlots"), before, "no rescan while hidden")
  click(tab("Sell"))
  ok(count("C_Container.GetContainerNumSlots") > before, "rescanned on show")
  eq(n, 0)
  -- the other rebuilds (4.3): item info arriving (one for a burst, 0.2 s later, none while hidden) and a scan's end
  reset()
  QF.db.opt.sellDetails = false
  bags()
  W.bags[0][10] = bagItem(9311) -- no bag event
  local t0 = #W.timers
  fire("GET_ITEM_INFO_RECEIVED"); fire("GET_ITEM_INFO_RECEIVED")
  eq(#W.timers, t0 + 1, "one refresh for a burst"); eq(rowNamed("Templar Legplates"), nil, "not at once")
  advance(0.2)
  ok(rowNamed("Templar Legplates"), "rebuilt 0.2 s later")
  W.bags[0][10] = nil
  QF.fire(QF.onScanDone)
  eq(rowNamed("Templar Legplates"), nil, "rebuilt after a scan")
  click(tab("Ledger"))
  t0 = #W.timers
  fire("GET_ITEM_INFO_RECEIVED")
  eq(#W.timers, t0, "nothing while hidden")
  click(tab("Sell"))
  QF.db.opt.sellDetails = true
end)

T("lots: matched by name and link key, oldest first, one per item in bag order; another link key not matched", function()
  reset()
  local led = QF.ledger()
  eq(row(1).item.lot.cost, 26969)
  QF.showSell(STEP1)
  eq(rowNamed(STEP1).item.lot.cost, 15000)
  -- a Lofty of another suffix whose name has a lot logged with the Defender's link: another link key, no lot
  QF.db.opt.sellDetails = false
  local champ = bagItem(9301, "of the Defender")
  champ.link = F.link(9301, "of the Champion"):gsub("of the Champion%]", "of the Defender]") -- the name, another key
  W.bags[0][10] = champ
  bagList.offset = 0
  bags()
  local two = {}
  for _, r in ipairs(bagList.rows) do if r.__shown and r.item.name == LOFTY then two[#two + 1] = r end end
  eq(#two, 2, "both listed"); eq(two[2].item.key, "9301:b902"); eq(two[2].item.lot, nil, "no lot of its key")
  eq(two[1].item.lot.cost, 26969)
  -- the other key first in bag order: it still takes no lot, and the Defender after it keeps its own
  local own = W.bags[0][1]
  W.bags[0][1], W.bags[0][10] = champ, own
  bags()
  eq(row(1).item.guid, champ.guid); eq(row(1).item.lot, nil, "another link key, even first")
  local mine
  for _, r in ipairs(bagList.rows) do if r.__shown and r.item.guid == own.guid then mine = r end end
  eq(mine.item.lot and mine.item.lot.cost, 26969, "the lot goes to its own key")
  W.bags[0][1] = own
  -- two Loftys of the Defender, one lot: the first in bag order gets it
  W.bags[0][10] = bagItem(9301, "of the Defender")
  bags()
  local first, second
  for _, r in ipairs(bagList.rows) do
    if r.__shown and r.item.name == LOFTY then if first then second = r else first = r end end
  end
  eq(first.item.lot and first.item.lot.cost, 26969, "the first in bag order"); eq(second.item.lot, nil, "the second: no lot left")
  eq(second.make.__text, "|cffc2bcb2-|r", "You make: - without a basis")
  -- two lots of that name: the oldest to the first in bag order, the newer to the next
  QF.db.log[#QF.db.log + 1] = lg(3000, "buy", 9301, "of the Defender", { amt = 50000 })
  bags()
  eq(first.item.lot and first.item.lot.cost, 26969, "the oldest lot first"); eq(second.item.lot and second.item.lot.cost, 50000, "then the newer")
  W.bags[0][10] = nil
  -- the fourth bag is read too (the backpack and four bags)
  W.bags[4] = { n = 2, [2] = bagItem(9311) }
  bags()
  QF.showSell("Templar Legplates")
  eq(S.sel, W.bags[4][2].guid, "an item in bag 4 is listed")
  W.bags[4], bagList.offset = nil, 0
  bags()
  -- a posted lot is on the AH, not in the bags: a newer buy (above), then a post (of the oldest lot): the bag item gets the newer
  QF.db.log[#QF.db.log + 1] = lg(2000, "post", 9301, "of the Defender", { amt = 79800, dep = 2534, dur = 2 })
  bags()
  eq(row(1).item.lot.cost, 50000, "the posted lot (26,969) is skipped")
  QF.db.opt.sellDetails = true
  bags()
  eq(led ~= nil, true)
end)

T("the detail (9): meta, the row's duration, the ruler's ticks and points, the reasoning for each case, history and deposit", function()
  reset()
  click(row(1))
  eq(D.name.__text, "|cff1eff00" .. LOFTY .. "|r")
  eq(D.meta.__text, "Legs · Req. 50 · ilvl 55 · you paid 2g 69s 69c")
  eq(D.boxes[1].__text, "7"); eq(D.boxes[2].__text, "98"); eq(D.boxes[3].__text, "00")
  eq(D.why.__text, 'Your usual 8g 73s is above 10 of 12 similar plate legs: kept under the top quarter, 7g 98s. Skipped 3 under 3g 49s (likely sniped). No other "of the Defender" is listed.')
  eq(D.hist.__text, "Listed per scan day: 6g 21s-6g 45s · no sales seen yet")
  eq(D.dep.__text, "8 h deposit 25s 34c, back if sold · break-even 2g 83s 89c")
  -- the ruler: 9.3's Lofty positions
  local u = RU.u
  eq(u.lo, 15000); eq(u.hi, 105000); eq(u.price, 288); eq(u.fair, 244); eq(#u.ticks, 12, "15 listings, 12 distinct ticks")
  eq(RU.mark.__text, "Suggested 7g 98s · 114%"); eq(RU.lo.__text, "1g 50s"); eq(RU.hi.__text, "10g 50s")
  eq(RU.bandLabel.__text, "listed 6g 21s-6g 45s")
  eq(RU.labels.suggested.__shown, false, "the chosen point's label is the marker's")
  eq(RU.labels.quick.__shown, true); eq(RU.labels.fair.__shown, true); eq(RU.labels.usual.__shown, true)
  eq(RU.pts.suggested.dot.__color[1], 1, "the chosen point gold"); eq(RU.pts.quick.dot.__color[1], 0x0d / 255, "the others off")
  -- the points: Quick, Fair, Your usual and back; the row's own mode, its typed price cleared
  click(RU.pts.quick)
  eq(row(1).boxText.__text, "6g 20s", "Quick: 1s under 6g 21s"); eq(D.why.__text, "Quick: 1s under the cheapest similar listing at 80% of fair or more (6g 21s). Sells fastest, makes least.")
  eq(row(2).boxText.__text, "12g 99s", "the other rows keep Suggested")
  click(RU.pts.fair)
  eq(row(1).boxText.__text, "6g 99s"); eq(D.why.__text, "Fair value 6g 99s, Some evidence: 4 similar items, 3 listings.")
  click(RU.pts.usual)
  eq(row(1).boxText.__text, "8g 73s")
  eq(D.why.__text, "Your usual: 1.25x fair (a default until 10 sales record fair), 8g 73s. It would be the 14th cheapest of 16.")
  click(RU.pts.suggested)
  -- a typed price below break-even
  D.boxes[1].__text, D.boxes[2].__text, D.boxes[3].__text = "2", "00", "00"
  D.boxes[1].__scripts.OnTextChanged(D.boxes[1], true)
  eq(row(1).boxText.__text, "2g 00s", "at once in its row"); eq(row(1).meta.__text, "Below break-even (2g 83s 89c): loses money")
  eq(D.why.__text, "Your own price: 29% of fair value, 2nd of 16 similar listings. Click a point on the ruler to go back to a suggestion.")
  eq(row(1).pb.post.buyout, 20000, "a click on Post now posts the typed price")
  click(RU.pts.suggested)
  eq(row(1).boxText.__text, "7g 98s", "back to the suggestion")
  -- the other cases
  click(row(2))
  eq(D.why.__text, 'Only 2 similar listings counted, too few to compare: your usual 12g 99s (your last sale). Skipped 2 under 5g 89s (likely sniped). No other "of the Champion" is listed.')
  eq(D.hist.__text, "Listed per scan day: 7g 09s-12g 50s · you sold 2 at 12g 99s")
  click(RU.pts.usual)
  eq(D.why.__text, "Your usual: your last sale, 12g 99s. It would be the 4th cheapest of 5.")
  click(RU.pts.suggested)
  click(row(3))
  eq(D.why.__text, 'Your usual 7g 92s is above 9 of 10 similar plate chests: kept under the top quarter, 6g 99s. 1s under the other "of the Defender" at 6g 00s: 5g 99s.',
    "the rival tail always; the cheap one only while 3 lines hold it")
  click(row(4))
  eq(D.why.__text, "Fair value 2g 86s is under what you paid (4g 00s), so the price is held at break-even, 4g 21s 06c. Listing lower loses money.")
  eq(row(4).meta.__text, "Paid 4g 00s, fair 2g 86s: at break-even")
  eq(RU.all.__shown, true, "every choice under the marker: said once"); eq(RU.all.__text, "All choices are at break-even")
  QF.showSell(STEP3)
  for _, k in ipairs({ "minus", "within", "plus", "sameBox" }) do eq(D[k].__shown, false, "other goods: no " .. k) end
  ok(D.scope.__text:find("any level", 1, true), "other goods: any level: " .. D.scope.__text)
  eq(D.list.empty.__text, "None of this item was listed at your last scan. Check this item now for live prices.")
  QF.showSell(VAMB)
  eq(RU.all.__shown, false, "choices apart")
  for _, k in ipairs({ "minus", "within", "plus", "sameBox" }) do eq(D[k].__shown, true, "gear: " .. k) end
  ok(D.why.__text:find("^Your usual 6g 42s is over the top quarter of 14 similar plate bracers, but a cheap market never pushes it below fair: 5g 14s%."), D.why.__text)
  eq(rowNamed(VAMB).meta.__text, "Held at fair 5g 14s: above most similar", "held at fair: said in warn on its row")
  eq(rowNamed(VAMB).meta.__tc[1], 0xe8 / 255, "in warn")
  click(RU.pts.fair)
  ok(not rowNamed(VAMB).meta.__text:find("Held", 1, true), "only the Suggested choice is held")
  click(RU.pts.suggested)
  QF.showSell(ORE)
  eq(D.meta.__text, "Stackable: sell it in Blizzard's Sell tab"); eq(D.stackL.__shown, true); eq(D.stackR.__shown, true)
  eq(D.checkNow.__shown, false, "nothing to compare")
  -- the row's duration: its Post, deposit and placeholder say it; New posts last unchanged
  QF.showSell(LOFTY)
  click(D.dur.parts[3])
  eq(D.dep.__text, "24 h deposit 76s 02c, back if sold · break-even 2g 83s 89c"); ok(row(1).pb.tooltipText:find("for 24 h"))
  eq(row(2).pb.tooltipText:find("for 8 h", 1, true) ~= nil, true, "the others 8 h"); eq(QF.db.opt.sellDur, 2)
  click(row(1).pb)
  advance(0.2)
  eq(row(1).postedText.__text, "Posted 24 h"); eq(QF.db.log[#QF.db.log].dur, 3, "logged with its duration")
  local dep = QF.db.log[#QF.db.log].dep
  eq(dep, 7602, "and its deposit")
end)

T("the Suggest row and New posts last: one mode for every row (its own points cleared); 8 h by default, Blizzard's never touched", function()
  reset()
  eq(QF.db.opt.sellDur, 2, "8 h"); eq(top.dur.i, 2)
  S.rowMode[row(1).item.guid] = "fair"
  click(top.mode.parts[2]) -- Quick
  eq(S.mode, "quick"); eq(next(S.rowMode), nil, "every row's own mode cleared")
  eq(row(1).boxText.__text, "6g 20s"); eq(rowNamed(GAUNT).boxText.__text, "4g 49s", "no fair value: its fallback price")
  eq(top.caption.__text, "1s under the cheapest near fair")
  click(top.mode.parts[4])
  eq(top.caption.__text, "Your last sale, else 1.25x fair"); eq(row(2).boxText.__text, "12g 99s")
  click(top.mode.parts[1])
  S.dur[row(2).item.guid] = 1 -- row 2's own 2 h (the detail's duration)
  click(top.dur.parts[3])
  eq(QF.db.opt.sellDur, 3, "QuickFlips' own setting"); ok(row(1).pb.tooltipText:find("for 24 h"))
  eq(S.dur[row(2).item.guid], 1, "a row's own duration is kept (10)"); ok(row(2).pb.tooltipText:find("for 2 h", 1, true), row(2).pb.tooltipText)
  S.dur = {}
  click(top.dur.parts[2])
  for _, c in ipairs(calls) do ok(not c.name:find("SetCVar"), "a CVar written: " .. c.name) end
  click(top.details)
  eq(QF.db.opt.sellDetails, false, "saved"); eq(D.frame.__shown, false); eq(top.details.__text, "Show details")
  eq(bagList.__h, 26 + 11 * 38 + 3, "11 rows"); eq(row(11).__shown, true)
  click(top.details)
  eq(bagList.__h, 26 + 5 * 38 + 3, "5 rows with details"); eq(row(6).__shown, false)
end)

T("Similar listed now: most expensive first, yours slotted in; the stepper; Same suffix only; the empty texts and captions", function()
  reset()
  click(row(1))
  local list = D.list
  local t = {}
  for _, r in ipairs(list.rows) do if r.__shown then t[#t + 1] = (r.name.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) .. "=" .. r.price.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end end
  eq(table.concat(t, ";"), "High Chief's Legguards=10g 00s;Revenant Leggings=9g 50s;Revenant Leggings=7g 99s;Revenant Leggings=7g 99s;> Yours at this price=7g 98s",
    "most expensive first, yours after the last at or above it")
  D.boxes[1].__text, D.boxes[2].__text, D.boxes[3].__text = "7", "99", "00" -- the same price as two listings: yours after them
  D.boxes[1].__scripts.OnTextChanged(D.boxes[1], true)
  t = {}
  for _, r in ipairs(list.rows) do if r.__shown then t[#t + 1] = (r.name.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) .. "=" .. r.price.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end end
  eq(table.concat(t, ";"), "High Chief's Legguards=10g 00s;Revenant Leggings=9g 50s;Revenant Leggings=7g 99s;Revenant Leggings=7g 99s;> Yours at this price=7g 99s",
    "yours after the listings at your price (9.6)")
  click(RU.pts.suggested)
  eq(D.scope.__text, "Uncommon plate legs, req. 47-53, any suffix")
  eq(D.cap.__text, "From your last scan, 35 min ago: every similar listing, as a buyer sees them.")
  click(D.minus)
  eq(D.within.__text, "within 2"); eq(row(1).rank.__text, "9th of 12", "Revenant Leggings (req. 47) out of range: 7g 49s now")
  eq(D.scope.__text, "Uncommon plate legs, req. 48-52, any suffix")
  click(D.plus)
  eq(row(1).rank.__text, "12th of 16")
  click(D.sameBox)
  eq(list.empty.__text, 'None ends in "of the Defender" in req. 47-53, so nothing to undercut.')
  eq(row(1).rank.__text, "12th of 16", "the rank still uses every listing")
  bags()
  eq(row(1).rank.__text, "12th of 16", "after a rebuild too"); eq(row(1).boxText.__text, "7g 98s", "and the price")
  click(D.sameBox)
  for _ = 1, 3 do click(D.minus) end
  for _ = 1, 3 do click(D.minus) end
  eq(D.minus.__enabled, false, "0 at the narrowest")
  S.x = {}
  QF.db.snap.F.t = W.time - 4 * 86400 -- no scan in the last 3 days
  QF.fairChanged()
  bags()
  eq(list.empty.__text, "No scan in the last 3 days: press Scan, or Check now for live prices.")
  eq(row(1).rank.__text, "None similar"); eq(row(1).from.__text, "listed now")
  QF.db.snap.F.t = W.time - 35 * 60
  QF.fairChanged()
  bags()
end)

T("Check now: one browse for the type, slot, quality and range; none closed or busy; the live set for that row and range only", function()
  reset()
  click(row(1))
  local n = count("C_AuctionHouse.SendBrowseQuery")
  W.ready = false
  click(D.checkNow)
  eq(count("C_AuctionHouse.SendBrowseQuery"), n, "busy: nothing sent"); eq(barText(), "Busy: press again")
  W.ready = true
  click(D.checkNow)
  eq(count("C_AuctionHouse.SendBrowseQuery"), n + 1, "one browse")
  local q = lastCall("C_AuctionHouse.SendBrowseQuery").args[1]
  eq(q.minLevel, 47); eq(q.maxLevel, 53); eq(q.filters[1], 8, "Uncommon")
  eq(#q.itemClassFilters, 1); eq(q.itemClassFilters[1].classID, 4); eq(q.itemClassFilters[1].subClassID, 4); eq(q.itemClassFilters[1].inventoryType, 7)
  eq(QF.snipe.owned, false, "Snipe no longer owns the browse"); eq(QF.snipe.sellWait, true)
  W.browse = { { itemKey = { itemID = 9311, itemLevel = 57, itemSuffix = 0 }, minPrice = 70000, totalQuantity = 2, containsOwnerItem = false },
    { itemKey = { itemID = 9301, itemLevel = 55, itemSuffix = 901 }, minPrice = 90000, totalQuantity = 1, containsOwnerItem = false } }
  W.full = false
  QF.db.sfxId[901] = nil
  W.keyInfo[9301] = { itemName = LOFTY, quality = 2, isCommodity = false, isEquipment = true }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  W.keyInfo[9301] = nil
  eq(QF.db.sfxId[901], "of the Defender", "the suffix learned from the row's name (the live list shows it)")
  eq(row(1).rank.__text, "2nd of 3", "the live set replaces L"); eq(row(1).from.__text, "from 7g 00s")
  eq(row(1).boxText.__text, "8g 73s", "2 counted: your usual; the same-suffix 9g 00s is over it: no rival")
  local same = 0
  for _, e in ipairs(row(1).item.m.L) do if e.same then same = same + 1 end end
  eq(same, 1, "a live row is the same suffix by its suffix name (a browse has no link)")
  eq(D.cap.__text, "Live, just now: the lowest per item and suffix. First 500 only.", "the short form fits 2 lines")
  eq(rowNamed(CMD).rank.__text, "4th of 5", "only that row")
  click(D.minus)
  eq(row(1).rank.__text, "9th of 12", "another range: the scan's set again")
  click(D.plus)
  eq(row(1).rank.__text, "2nd of 3")
  advance(901)
  bags()
  eq(row(1).rank.__text, "12th of 16", "after 15 min: the scan's set")
  -- a foreign browse: refused with the notice
  click(D.checkNow)
  W.browse = { { itemKey = { itemID = 9315, itemLevel = 59, itemSuffix = 0 }, minPrice = 70000, totalQuantity = 1, containsOwnerItem = false } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(barText(), "Replaced by another search: press Check now again"); eq(row(1).rank.__text, "12th of 16")
  click(D.checkNow)
  fire("AUCTION_HOUSE_BROWSE_FAILURE")
  eq(barText(), "The search failed: press Check now again")
  -- Robe with Chest; other goods and unknown levels disabled
  click(row(3))
  click(D.checkNow)
  q = lastCall("C_AuctionHouse.SendBrowseQuery").args[1]
  eq(#q.itemClassFilters, 2, "Chest brings Robe"); eq(q.itemClassFilters[2].inventoryType, 20)
  QF.db.items[9303] = (F.facts(9303):gsub("^4:4:5:", "4:4:20:")) -- the same item as a Robe: it searches as a Chest
  QF.loadItems()
  bags()
  click(row(3))
  click(D.checkNow)
  q = lastCall("C_AuctionHouse.SendBrowseQuery").args[1]
  eq(#q.itemClassFilters, 2, "Robe is counted as Chest"); eq(q.itemClassFilters[1].inventoryType, 5); eq(q.itemClassFilters[2].inventoryType, 20)
  QF.db.items[9303] = F.facts(9303)
  QF.loadItems()
  QF.showSell(STEP3)
  eq(D.checkNow.__shown, true); eq(D.checkNow.__enabled, false); eq(D.checkNow.tipText, "Only for armor and weapons: use Check this item now")
  local f = W.items[9301]
  QF.db.items[9301] = "4:4:7:2::55::12670"
  f.req = nil
  QF.loadItems()
  QF.showSell(LOFTY)
  eq(D.checkNow.__enabled, false); eq(D.checkNow.tipText, "Its required level isn't known yet")
  QF.db.items[9301], f.req = F.facts(9301), 50
  QF.loadItems()
  fire("AUCTION_HOUSE_CLOSED")
  eq(D.checkNow.__enabled, false); eq(D.checkNow.tipText, "Open the Auction House")
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
  -- a browse row holding your own listing at its lowest price (your ask) is left out of the live set
  reset()
  QF.logEvent({ e = "post", name = "Templar Legplates", key = "9311", link = F.link(9311), amt = 70000, dep = 1 })
  click(row(1))
  click(D.checkNow)
  W.browse = { { itemKey = { itemID = 9311, itemLevel = 57, itemSuffix = 0 }, minPrice = 70000, totalQuantity = 2, containsOwnerItem = true },
    { itemKey = { itemID = 9301, itemLevel = 55, itemSuffix = 901 }, minPrice = 90000, totalQuantity = 1, containsOwnerItem = false } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(#row(1).item.m.L, 1, "only the other listing"); eq(row(1).rank.__text, "Cheapest of 2")
  W.browse, W.full = {}, true
end)

T("Check now and Snipe: the next F6 re-runs Snipe's search from page 1; Snipe judges nothing from Sell's rows", function()
  reset()
  QF.db.searches = { { name = "Plate", text = "", classes = { 4 }, qualities = { 2 }, minLevel = 45, maxLevel = 60, ilvlMin = 0, ilvlMax = 0,
    maxPct = 0.6, minProfit = 0, suffixes = {}, uncollected = false, vendor = true, sound = true, rotate = true } }
  local st = QF.snipe
  st.current, st.owned, st.full, st.page, st.replaced = QF.db.searches[1], true, false, 1, nil -- Snipe owns an incomplete browse
  click(row(1))
  click(D.checkNow)
  eq(st.owned, false, "Load more hides")
  local rows = #st.all
  W.browse = { { itemKey = { itemID = 9311, itemLevel = 57, itemSuffix = 0 }, minPrice = 70000, totalQuantity = 1, containsOwnerItem = false } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(#st.all, rows, "Snipe judged nothing"); eq(st.sellWait, nil)
  local more, browse = count("C_AuctionHouse.RequestMoreBrowseResults"), count("C_AuctionHouse.SendBrowseQuery")
  within("binding", nil, G.QuickFlips_Next)
  eq(count("C_AuctionHouse.RequestMoreBrowseResults"), more, "never a page 2 of Sell's check")
  eq(count("C_AuctionHouse.SendBrowseQuery"), browse + 1, "Snipe's search again, from page 1")
  -- F6 before Sell's answer (9.6): Snipe's own search takes the browse back, so its results are judged, not thrown away
  click(D.checkNow)
  eq(st.sellWait, true)
  within("binding", nil, G.QuickFlips_Next)
  eq(st.sellWait, nil, "send clears it")
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- Snipe's rows (the plate legs above)
  eq(#st.all, 1, "Snipe judged its own results"); ok(st.status ~= "replaced" and not st.replaced, "not replaced")
  W.browse = {}
  QF.db.searches = {}
end)

T("Check now's answer: for the row that asked, once, of its quality only; under half of fair is not counted; step 2 from the item's own listing", function()
  local function browseRow(id, lvl, sfx, p) return { itemKey = { itemID = id, itemLevel = lvl, itemSuffix = sfx }, minPrice = p, totalQuantity = 1,
    containsOwnerItem = false } end
  reset()
  click(row(1))
  click(D.checkNow)
  click(row(2)) -- another row selected before the answer comes
  W.browse = { browseRow(9311, 57, 0, 34950), browseRow(9312, 52, 0, 34900) } -- exactly half of Lofty's 6g 99s fair, and 50c under it
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(row(1).rank.__text, "Top of 3", "the Lofty Legguards' own live set"); eq(row(2).rank.__text, "4th of 5", "not the selected row's")
  click(row(1))
  local notes = {}
  for _, r in ipairs(D.list.rows) do if r.__shown then notes[#notes + 1] = r.note.__text end end
  eq(table.concat(notes, "|"), "||not counted", "yours, then the one at exactly half of fair (counted), then the one under it")
  -- a later browse (Snipe's), even one that fits: Check now already has its answer
  W.browse = { browseRow(9314, 54, 0, 50000) }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(row(1).rank.__text, "Top of 3", "the live set kept"); eq(page.notice.__shown, false, "no notice")
  -- an answer with another quality in it is someone else's
  click(D.checkNow)
  W.keyInfo[9312] = { quality = 3, isCommodity = false, isEquipment = true } -- Rare: not this query's Uncommon
  W.browse = { browseRow(9312, 52, 0, 20000) }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  W.keyInfo[9312] = nil
  eq(barText(), "Replaced by another search: press Check now again"); eq(row(1).rank.__text, "Top of 3", "the live set kept")
  -- no fair value and 2 similar listings: step 2 is 1s under the item's own cheapest, not another item's
  QF.showSell(STEP1)
  click(D.checkNow)
  W.browse = { browseRow(9322, 50, 906, 45000), browseRow(9323, 49, 0, 20000) }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  local s1 = rowNamed(STEP1)
  eq(s1.boxText.__text, "4g 49s", "1s under its own 4g 50s"); eq(s1.meta.__text, "No price: 1s under its cheapest, 4g 50s")
  W.browse = {}
end)

T("Check this item now: one item search for the generic key; its listings replace the base item's in L", function()
  reset()
  QF.showSell(GAUNT)
  local n = count("C_AuctionHouse.SendSearchQuery")
  W.ready = false
  click(D.checkItem)
  eq(count("C_AuctionHouse.SendSearchQuery"), n, "busy: nothing sent"); eq(barText(), "Busy: press again")
  W.ready = true
  -- a search for one level or suffix of it (Your auctions' Check next, Blizzard's list) is not every listing
  W.search = { { auctionID = 4, buyoutAmount = 30000, quantity = 1, itemLink = F.link(9305, "of the Bear") } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9305, itemLevel = 60, itemSuffix = 0, battlePetSpeciesID = 0 })
  eq(S.liveItem[9305], nil); eq(rowNamed(GAUNT).boxText.__text, "4g 49s", "still the scan's cheapest")
  click(D.checkItem)
  eq(count("C_AuctionHouse.SendSearchQuery"), n + 1)
  local k = lastCall("C_AuctionHouse.SendSearchQuery").args[1]
  eq(k.itemID, 9305); eq(k.itemLevel, 0); eq(k.itemSuffix, 0, "the generic key: every suffix")
  W.search = { { auctionID = 1, buyoutAmount = 41000, quantity = 1, itemLink = F.link(9305, "of the Knight") },
    { auctionID = 2, buyoutAmount = 47000, quantity = 1, itemLink = F.link(9305, "of the Bear") },
    { auctionID = 3, buyoutAmount = 30000, quantity = 1, itemLink = F.link(9305, "of the Bear"), containsOwnerItem = true } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", k)
  local r = rowNamed(GAUNT)
  eq(r.boxText.__text, "4g 09s", "step 2 from the live cheapest: 4g 10s - 1s"); eq(r.rank.__text, "Cheapest of 3")
  eq(r.meta.__text, "No price: 1s under its cheapest, 4g 10s")
  ok(D.checkItem.tipText:find("Last checked just now", 1, true), "the tooltip says when")
  local same = 0
  for _, x in ipairs(r.item.m.L) do if x.same then same = same + 1 end end
  eq(same, 1, "the live Knight listing is the same suffix")
  advance(901)
  bags()
  eq(rowNamed(GAUNT).boxText.__text, "4g 49s", "after 15 min: the scan's cheapest again"); eq(rowNamed(GAUNT).rank.__text, "Cheapest of 3")
  W.search = {}
end)

T("Your auctions (184): every status and chip, the relist words with fees at the default duration, Refresh and Check next", function()
  reset()
  click(top.view.parts[2])
  eq(page.auctions.__shown, true); eq(page.bags.__shown, false); eq(top.details.__shown, false, "Hide details is bags only")
  local n = sent()
  eq(A.list.empty.__text, "Press Refresh to list your auctions (1 request), or open Blizzard's Auctions tab.")
  eq(sent(), n, "nothing queried on opening")
  W.ready = false
  click(A.refresh)
  eq(sent(), n, "busy: nothing"); eq(A.status.__text, "Busy: press again")
  W.ready = true
  click(A.refresh)
  eq(count("C_AuctionHouse.QueryOwnedAuctions"), 1, "one query")
  W.owned, W.cancelCost = {}, {}
  for i, a in ipairs(F.owned) do
    local id = 9400 + i
    W.items[id] = { name = a[1], vendor = a[7] * 5, inv = a[2] }
    W.owned[i] = { auctionID = 7000 + i, itemKey = { itemID = id, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 },
      itemLink = "|cnIQ2:|Hitem:" .. id .. "::::::::::::|h[" .. a[1] .. "]|h|r", status = a[8] and 1 or 0, quantity = 1, buyoutAmount = a[3],
      timeLeftSeconds = a[6] }
    W.cancelCost[7000 + i] = a[7]
    if not a[8] then QF.db.log[#QF.db.log + 1] = { t = W.time - 100, e = "buy", name = a[1], amt = a[4], house = "F" } end
  end
  for i = 1, #F.owned do
    if not F.owned[i][8] then
      for k = 1, F.owned[i][5] do
        QF.db.log[#QF.db.log + 1] = { t = W.time - 90 + k, e = "post", name = F.owned[i][1], amt = F.owned[i][3], dep = 1, house = "F" }
        if k < F.owned[i][5] then QF.db.log[#QF.db.log + 1] = { t = W.time - 90 + k, e = "expired", name = F.owned[i][1], house = "F" } end
      end
    end
  end
  fire("OWNED_AUCTIONS_UPDATED")
  for i, c in pairs(F.checked) do S.lows[Core.itemKeyString(W.owned[i].itemKey)] = { low = c[1] or nil, n = 1, t = W.time - c[2] * 60 } end
  bags()
  eq(top.view.parts[2].__text, "Your auctions 23")
  local r = page.aucList.rows
  eq(r[1].chip.label.__text, "Lowest"); eq(r[1].chip.check.__shown, true); eq(r[1].cells[3].__text, "3g 99s"); eq(r[1].when.__text, "5 min ago")
  eq(r[2].chip.label.__text, "Undercut"); eq(r[2].by.__text, "by 1s"); eq(r[2].meta.__text, "Relisting doesn't pay: 1s gap, 20s fees")
  eq(r[2].meta.__tc[1], 0xe8 / 255, "amber")
  eq(r[3].chip.label.__text, "Sold"); eq(r[3].meta.__text, "Sold for 4g 48s · mail in about 1 h"); eq(r[3].left.__text, "sold")
  eq(r[3].cancel.__shown, false, "no Cancel on a sold one")
  eq(r[3].cells[2].__text, pr(44800), "a sold one keeps its price (12.2)"); eq(r[3].cells[2].__tc[1], 0xc2 / 255, "in sec")
  eq(r[1].cells[2].__tc[1], 1, "an active one's in white")
  eq(r[4].meta.__text, "Relisting pays: 50s gap, 10s fees"); eq(r[4].by.__text, "by 50s")
  eq(r[5].chip.label.__text, "Not checked"); eq(r[5].when.__text, "|cffffd100next to check|r", "the one Check next checks")
  eq(r[5].meta.__text, "Shoulder · paid 2g 00s · posted 5×"); eq(r[1].left.__text, "18 h left")
  eq(r[6].when.__text, "not checked")
  eq(A.checked.__text, "Checked 6 of 22", "the sold one needs no check")
  eq(A.status.__text, "Read just now: 23 auctions (1 sold).")
  -- the relist fees follow New posts last: a new deposit at 24 h costs more
  QF.db.opt.sellDur = 3
  bags()
  eq(r[4].meta.__text, "Relisting pays: 50s gap, 20s fees", "5s cancel + the 24 h deposit 15s")
  QF.db.opt.sellDur = 2
  bags()
  -- the strip
  click(r[2])
  eq(A.sText.__text, "Undercut by 1s: relisting at 3g 98s costs 20s in fees, more than the 1s gap. Not worth it.")
  eq(A.sMeta.__text, " · Shoulder · paid 92s 88c · posted once · 19 h left")
  click(r[4])
  eq(A.sText.__text, "Undercut by 50s: relisting at 4g 49s costs 10s in fees, less than the 50s gap. Worth relisting: Cancel, then post it from In your bags.")
  click(r[1])
  eq(A.sText.__text, "Yours is the cheapest listing of this item; the next one is 3g 99s (checked 5 min ago).")
  click(r[5])
  eq(A.sText.__text, "Not checked in the last 15 min. Check next checks your auctions one at a time, never-checked first (1 search each).")
  click(r[3])
  eq(A.sText.__text, "Sold for 4g 48s. The gold comes by mail in about an hour; the Ledger books it when you read the mail.")
  -- Check next: the first unchecked in list order, one search per press
  n = count("C_AuctionHouse.SendSearchQuery")
  click(A.checkBtn)
  eq(count("C_AuctionHouse.SendSearchQuery"), n + 1)
  eq(lastCall("C_AuctionHouse.SendSearchQuery").args[1].itemID, 9405, "High Chief's Pauldrons, never checked")
  eq(A.status.__text, "Checking " .. F.owned[5][1] .. "...")
  W.search = { { auctionID = 99, buyoutAmount = 52500, quantity = 1, itemLink = "x" } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", W.owned[5].itemKey)
  eq(r[5].chip.label.__text, "Lowest"); eq(r[6].when.__text, "|cffffd100next to check|r"); eq(A.checked.__text, "Checked 7 of 22")
  eq(A.status.__text, "Read just now: 23 auctions (1 sold).", "its answer ends Checking...")
  -- a dropped Check next says Busy instead of Checking... for ever
  click(A.checkBtn)
  eq(lastCall("C_AuctionHouse.SendSearchQuery").args[1].itemID, 9406)
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  eq(S.waiting, nil); eq(A.status.__text, "Busy: press again")
  -- the rows Blizzard's list loads as it scrolls count as well (ITEM_SEARCH_RESULTS_ADDED)
  W.search = { { auctionID = 98, buyoutAmount = 60000, quantity = 1, itemLink = "x" } }
  fire("ITEM_SEARCH_RESULTS_ADDED", W.owned[6].itemKey)
  eq(r[6].chip.label.__text, "Lowest"); eq(A.checked.__text, "Checked 8 of 22")
  W.search = {}
  -- another listing at exactly your price: yours is still the lowest
  local ks = Core.itemKeyString(W.owned[6].itemKey)
  S.lows[ks] = { low = 49900, n = 1, t = W.time }
  bags()
  eq(r[6].chip.label.__text, "Lowest", "an equal price is Lowest")
  S.lows[ks] = nil
  bags()
  -- Refresh and Check next stay enabled (12.5): their clicks refuse while busy or closed, and send nothing
  local q, s, v = count("C_AuctionHouse.QueryOwnedAuctions"), count("C_AuctionHouse.SendSearchQuery"), #violations
  W.ready, S.status = false, nil
  click(A.checkBtn)
  eq(A.status.__text, "Busy: press again", "Check next busy")
  W.ready = true
  fire("AUCTION_HOUSE_CLOSED")
  click(A.refresh)
  eq(A.status.__text, "Open the Auction House", "Refresh closed")
  S.status = nil
  ok(A.next, "Check next has an auction to check")
  click(A.checkBtn)
  eq(A.status.__text, "Open the Auction House", "Check next closed")
  eq(count("C_AuctionHouse.QueryOwnedAuctions"), q, "no query"); eq(count("C_AuctionHouse.SendSearchQuery"), s, "no search")
  eq(#violations, v, table.concat(violations, "; "))
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
  eq(page.auctions.__shown, true, "still Your auctions")
end)

T("Cancel (P13, the label fix): its cost on a button that fits; one call; the row stays greyed; the 1 s disarm", function()
  local r = page.aucList.rows
  eq(r[1].cancel.__text, "Cancel 5s", "no zero copper"); ok(r[1].cancel.__w < 106, "fits its button")
  local letters = G.C_CVar.GetCVarBool
  G.C_CVar.GetCVarBool = function() return false end -- the game's default: coins, not colour-blind letters
  bags()
  eq(r[1].cancel.__text, "Cancel 5|A:coin-silver:10:10|a", "no zero copper in coins either")
  W.cancelCost[7001] = 9288
  bags()
  eq(r[1].cancel.__text, "Cancel 92|A:coin-silver:10:10|a 88|A:coin-copper:10:10|a", "a copper that is not zero stays")
  W.cancelCost[7001] = 12000
  bags()
  eq(r[1].cancel.__text, "Cancel 1|A:coin-gold:10:10|a 20|A:coin-silver:10:10|a")
  G.C_CVar.GetCVarBool = letters
  W.cancelCost[7001] = 9288
  bags()
  eq(r[1].cancel.__text, "Cancel 92s 88c"); eq(r[1].cancel.__w, 106, "capped at 106")
  W.cancelCost[7001] = 12000
  bags()
  eq(r[1].cancel.__text, "Cancel 1g 20s", "no copper at 1g and over"); ok(r[1].cancel.__w <= 106, "fits its button")
  eq(r[1].cancel.tooltipText, "Cancels this one auction for 1g 20s; the item comes back by mail. AH action: 1 cancel.", "the tooltip as the label")
  W.cancelCost[7001] = 0
  bags()
  eq(r[1].cancel.__text, "Cancel"); eq(r[1].cancel.__w, 72, "the 72 minimum")
  W.cancelCost[7001] = 500
  bags()
  eq(r[2].cancel.tooltipText, "Cancels this one auction for 10s; the item comes back by mail. AH action: 1 cancel.", "12.6's short form")
  local before = count("C_AuctionHouse.CancelAuction")
  click(r[2].cancel)
  eq(count("C_AuctionHouse.CancelAuction"), before + 1); eq(lastCall("C_AuctionHouse.CancelAuction").args[1], 7002)
  eq(A.status.__text, "Cancelling..."); eq(r[2].cancel.__text, "Cancelling...")
  for i = 1, 10 do if r[i].cancel.__shown then eq(r[i].cancel.auctionID, nil, "every Cancel off while it waits") end end
  eq(r[1].cancel.tooltipText, "Waiting for the last cancel")
  local logN = #QF.db.log
  fire("AUCTION_CANCELED", 7099) -- someone bought another auction
  eq(#QF.db.log, logN, "another auction's AUCTION_CANCELED does nothing"); ok(S.cancel, "still waiting")
  fire("AUCTION_CANCELED", 7002)
  local e = QF.db.log[#QF.db.log]
  eq(e.e, "fee"); eq(e.cost, 1000); eq(e.id, 7002)
  eq(r[2].item.auctionID, 7002, "the row stays in place"); eq(r[2].__alpha, 0.6); eq(r[2].chip.label.__text, "Cancelled")
  eq(r[2].cancel.__shown, false); eq(r[2].meta.__text, "Cancelled: it comes back by mail")
  eq(r[2].left.__text, "-", "no time left on a cancelled one"); eq(r[2].cells[2].__tc[1], 0xc2 / 255, "its price in sec")
  click(r[2])
  ok(A.sMeta.__text:find("posted once", 1, true) and not A.sMeta.__text:find("left", 1, true), "the strip leaves the time out: " .. A.sMeta.__text)
  eq(A.sText.__text, "Cancelled. It comes back by mail; post it again from In your bags. Refresh drops it from this list.")
  eq(r[1].cancel.auctionID, nil, "disarmed"); eq(r[1].cancel.tooltipText, "Off for 1 s after a cancel, so a double-click cannot cancel the next one")
  click(r[1].cancel)
  eq(count("C_AuctionHouse.CancelAuction"), before + 1, "a double-click's second click cancels nothing")
  advance(1)
  eq(r[1].cancel.auctionID, 7001, "armed again after 1 s")
  -- an owned list whose IDs changed: off 1 s too
  table.remove(W.owned, 2)
  fire("OWNED_AUCTIONS_UPDATED")
  eq(r[2].item.auctionID, 7003, "the cancelled one gone at the next read"); eq(r[1].cancel.auctionID, nil, "the rows moved: off 1 s")
  advance(1)
  eq(r[1].cancel.auctionID, 7001)
  W.money = 100
  bags()
  eq(r[1].cancel.tooltipText, "Not enough gold to cancel (5s)")
  W.money = 10 ^ 9
  bags()
  -- a cancel with no answer
  click(r[1].cancel)
  advance(10)
  eq(A.status.__text, "No answer to the cancel: Refresh to check"); eq(S.cancel, nil)
  click(top.view.parts[1])
end)

T("Cancel's guards (12.6): an auction Blizzard won't cancel, or the AH closed: no armed Cancel, and a click sends nothing", function()
  click(top.view.parts[2])
  local r, before = page.aucList.rows, count("C_AuctionHouse.CancelAuction")
  ok(r[1].cancel.auctionID, "armed at the AH: " .. tostring(r[1].cancel.tooltipText))
  W.noCancel = true
  bags()
  eq(r[1].cancel.auctionID, nil); eq(r[1].cancel.__enabled, false); eq(r[1].cancel.tooltipText, "Blizzard won't cancel this one")
  click(r[1].cancel)
  W.noCancel = nil
  fire("AUCTION_HOUSE_CLOSED")
  slash("ledger") -- floating: Your auctions still listed
  click(tab("Sell"))
  eq(page.auctions.__shown, true, "Your auctions, floating")
  for i = 1, 10 do
    if r[i].cancel.__shown then eq(r[i].cancel.auctionID, nil, "row " .. i); eq(r[i].cancel.tooltipText, "Open the Auction House") end
  end
  click(r[1].cancel)
  eq(count("C_AuctionHouse.CancelAuction"), before, "nothing sent")
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
end)

T("Your auctions: a read clears the cancelled marks; Check next with every check fresh takes the oldest; a generic-key search checks too", function()
  click(top.view.parts[2])
  local r = page.aucList.rows
  -- the owned-auctions read is the truth (12.5): a cancelled one still listed is active again
  S.cancelled[r[1].item.auctionID] = true
  bags()
  eq(r[1].chip.label.__text, "Cancelled")
  fire("OWNED_AUCTIONS_UPDATED") -- the same list
  eq(r[1].chip.label.__text == "Cancelled", false, "cleared by the read"); eq(r[1].cancel.__shown, true)
  -- every checkable auction checked in the last 15 min: the oldest check is next
  local lows = S.lows
  S.lows = {}
  for _, a in ipairs(W.owned) do S.lows[Core.itemKeyString(a.itemKey)] = { n = 0, t = W.time - 60 } end
  local oldest, newest = W.owned[4], W.owned[6]
  S.lows[Core.itemKeyString(oldest.itemKey)].t, S.lows[Core.itemKeyString(newest.itemKey)].t = W.time - 600, W.time - 1
  bags()
  eq(A.checkBtn.tipText, "Checks " .. QF.itemName(oldest.itemLink) .. ". Sends 1 search.")
  S.lows = lows
  -- Check this item now's generic key is an item search too: an auction of that key is checked by it (9.7)
  local keep = W.owned
  W.owned = { { auctionID = 7101, itemKey = { itemID = 9324, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = F.link(9324),
    status = 0, quantity = 1, buyoutAmount = 70000, timeLeftSeconds = 3600 } }
  fire("OWNED_AUCTIONS_UPDATED")
  QF.showSell(STEP3)
  click(D.checkItem)
  W.search = { { auctionID = 5, buyoutAmount = 65000, quantity = 1, itemLink = F.link(9324) } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", lastCall("C_AuctionHouse.SendSearchQuery").args[1])
  W.search = {}
  click(top.view.parts[2])
  eq(r[1].chip.label.__text, "Undercut", "checked by Check this item now"); eq(r[1].by.__text, "by 50s")
  W.owned = keep
  fire("OWNED_AUCTIONS_UPDATED")
  advance(1) -- the list changed: Cancel back after its 1 s
  click(top.view.parts[1])
end)

T("QF.showSell: the bags view with that item selected and in view; a missing name gives the notice; no request", function()
  reset()
  click(top.view.parts[2])
  local n = sent()
  QF.showSell(STEP3)
  eq(S.view, "bags"); eq(page.bags.__shown, true)
  eq(S.sel, rowNamed(STEP3).item.guid, "selected"); ok(rowNamed(STEP3).__shown, "scrolled into view")
  QF.showSell("Nothing Like It")
  eq(barText(), "Nothing Like It is not in your bags")
  advance(8)
  eq(page.notice.__shown, false, "8 s, then gone")
  eq(sent(), n, "nothing sent")
end)

T("Enter in the price boxes selects the next item row (skipping a stack) and never posts", function()
  reset()
  QF.db.opt.sellDetails = true
  QF.showSell(VAMB)
  local n = count("C_AuctionHouse.PostItem")
  D.boxes[2].__scripts.OnEnterPressed(D.boxes[2])
  eq(S.sel, rowNamed(BOOTS).item.guid, "Iron Ore skipped"); eq(W.focus, D.boxes[1], "its gold box focused")
  eq(count("C_AuctionHouse.PostItem"), n, "never a post")
end)

T("frames once: no frame, font string or texture created by a refresh, a view, a selection, a notice, a post, a claim or a cancel", function()
  reset()
  local made = created()
  bags(); click(top.view.parts[2]); click(top.view.parts[1]); click(top.details); click(top.details)
  click(row(3)); click(RU.pts.quick); click(D.sameBox); click(D.sameBox); click(D.checkNow); click(D.checkItem)
  QF.showSell("Nothing Like It")
  click(row(1).pb); advance(0.2)
  W.manual = true
  click(row(2).pb); fire("AUCTION_HOUSE_POST_WARNING"); click(page.confirm); serve(W.posts[#W.posts])
  runTickers()
  eq(created(), made, "nothing created")
end)

T("every Sell control of the click table (13) clicked once: the requests per click match it", function()
  reset()
  W.manual = true
  local function sends(label, f, want)
    local before = {}
    for _, q in ipairs(QUERIES) do before[q] = count("C_AuctionHouse." .. q) end
    click(f)
    local got = {}
    for _, q in ipairs(QUERIES) do
      local d = count("C_AuctionHouse." .. q) - before[q]
      if d > 0 then got[#got + 1] = q .. "=" .. d end
    end
    eq(table.concat(got, ","), want or "", label)
  end
  for i = 1, 2 do sends("the view switch", top.view.parts[i]) end
  sends("Hide details", top.details); sends("Show details", top.details)
  for i = 1, 3 do sends("New posts last", top.dur.parts[i]) end
  click(top.dur.parts[2])
  for i = 1, 4 do sends("Suggest", top.mode.parts[i]) end
  sends("Sort", top.sort); sends("Sort", top.sort)
  sends("a row", row(1)); sends("List at", row(1).box)
  for i = 1, 3 do sends("the row's duration", D.dur.parts[i]) end
  click(D.dur.parts[2])
  for _, name in ipairs({ "quick", "fair", "usual", "suggested" }) do sends("a ruler point", RU.pts[name]) end
  sends("the stepper", D.minus); sends("the stepper", D.plus); sends("Same suffix only", D.sameBox); sends("Same suffix only", D.sameBox)
  sends("Check now", D.checkNow, "SendBrowseQuery=1")
  sends("Check this item now", D.checkItem, "SendSearchQuery=1")
  sends("Post", row(1).pb, "PostItem=1")
  fire("AUCTION_HOUSE_POST_WARNING")
  sends("Confirm post", page.confirm, "ConfirmPostItem=1")
  serve(W.posts[#W.posts])
  click(top.view.parts[2])
  sends("Refresh", A.refresh, "QueryOwnedAuctions=1")
  sends("Check next", A.checkBtn, "SendSearchQuery=1")
  advance(2)
  sends("Cancel", page.aucList.rows[1].cancel, "CancelAuction=1")
  click(top.view.parts[1])
  eq(#violations, 0, table.concat(violations, "; "))
end)

-- Ideas tab (docs/PHASE6_SPEC.md B) -------------------------------------------------------------------
local ideasPage, ideaCards, ideaBars = nil, {}, {}
reset()
S.owned, S.ownedIDs = nil, nil -- no UNDERCUT cards from the auctions above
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
  eq(count.__text:match("^%d+ suggestions"), #cards .. " suggestions", "N suggestions")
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

T("Open in Sell: the Sell tab with that item selected in bag order, and no search", function()
  local n = sent()
  click(cardOf("STALE LOT:Junk Armor").act)
  eq(page.__shown, true, "the Sell tab"); eq(ideasPage.__shown, false, "Ideas hidden")
  local r = rowNamed("Junk Armor")
  ok(r, "in view"); eq(S.sel, r.item.guid, "the item selected"); eq(r.sel.__shown, true, "highlighted")
  eq(sent(), n, "no search")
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
  ok(count("C_AuctionHouse.PostItem") >= 12 and count("C_AuctionHouse.ConfirmPostItem") >= 2 and count("C_AuctionHouse.CancelAuction") >= 3,
    "the flows above ran")
  for _, c in ipairs(calls) do ok(not c.name:find("^AuctionHouseFrame"), "called " .. c.name) end
  local allowed = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true, QuickFlips_Next = true,
    BINDING_HEADER_QUICKFLIPS = true, BINDING_NAME_QUICKFLIPS_NEXT = true }
  for _, k in ipairs(writes) do ok(allowed[k], "wrote global " .. k) end
  for nsName in pairs(API) do
    for k, fn in pairs(G[nsName]) do eq(fn, API_FNS[nsName .. "." .. k], nsName .. "." .. k .. " is the original") end
  end
  eq(realMarket ~= nil, true)
end)

print(("glue_sell_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
