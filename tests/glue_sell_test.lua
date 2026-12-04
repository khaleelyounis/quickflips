-- Sell tab test (Lua 5.1), from the repo root: lua5.1 tests/glue_sell_test.lua
-- Loads every file listed in QuickFlips.toc into one mock WoW with bags, item locations, the AH's sell, browse,
-- search and owned-auction API and a mock server (a post's CREATED W.cdelay s later, 0.2 by default, its item gone
-- first; a post of N copies takes N and fires N CREATEDs, or one with W.oneCreated), fills the user's real sample (tests/fixtures/sell_nearby.lua) for In your bags and the Sell mockup's
-- auctions (tests/fixtures/sell_sample.lua) for Your auctions, and drives the Sell tab one item at a time
-- (docs/V2_SELL_FOCUS_SPEC.md 15.3): the queue, the nearby listings, the price strip, the one Post with its advance and
-- 1 s hold (rule 1), the claim of each CREATED, Confirm post, both Checks, History, every state, Your auctions and
-- Cancel. Every mock API and frame-method call is recorded. Exit code 1 on any failure.
local root = (arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."
local ADDON = root .. "/QuickFlips/"
local F = dofile(root .. "/tests/fixtures/sell_sample.lua")
local NB = dofile(root .. "/tests/fixtures/sell_nearby.lua")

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
local calls, tally = {}, {} -- tally: calls per name (count() reads it, not the whole log)
local function rec(name, fn)
  return function(...)
    calls[#calls + 1] = { name = name, args = { ... }, n = select("#", ...) }
    tally[name] = (tally[name] or 0) + 1
    if fn then return fn(...) end
  end
end
local function count(name) return tally[name] or 0 end
local function lastCall(name)
  for i = #calls, 1, -1 do if calls[i].name == name then return calls[i] end end
end

-- world ------------------------------------------------------------------------------------------
local W = { time = NB.now, money = 10 ^ 9, ready = true, map = 1456, items = {}, bags = {}, search = {}, owned = {}, asked = {},
  keyInfo = {}, cancelCost = {}, timers = {}, tickers = {}, printed = {}, tooltipHooks = {}, browse = {}, full = true,
  posts = {}, nextAuction = 70000 }

-- mock frames: any CamelCase method exists and is recorded; mock state lives in __ fields
local frames, M, Obj = {}, {}, {}
function M.SetScript(f, k, fn) f.__scripts[k] = fn end
function M.GetScript(f, k) return f.__scripts[k] end
function M.GetParent(f) return f.__parent end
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
    local name = rawget(self, "__label") .. ":" .. k
    calls[#calls + 1] = { name = name, args = { ... }, self = self }
    tally[name] = (tally[name] or 0) + 1
    if M[k] then return M[k](self, ...) end
  end
end

-- Rule 1/2 guard: every dispatch into addon code runs inside a context. A query is fine only inside a press with
-- the AH open, as the press's first query, with the throttle ready; a restricted call only inside an OnClick of a
-- button that has a PostClick, at most one per click.
-- The one exception (spec 21.1): a search outside a press is fine only as the one an item that has just come into view
-- sends for itself. The mock counts arrivals on its own: the item in view (In your bags shown, the AH open) changing to
-- an item is one; each allows one search for that item (its itemID; a browse whose level range holds its req).
local ctx, ctxFrame, pressQueries, pressActions, violations = "load", nil, 0, 0, {}
local PRESS = { click = true, binding = true, slash = true }
local viewItem -- set once the addon is loaded: the bag item in view, or nil
local seenKey, arrivals, autoAt, autos = nil, 0, 0, 0
local function observe()
  local it = viewItem and viewItem()
  local k = it and it.guid
  if k ~= seenKey then seenKey = k; if k then arrivals = arrivals + 1 end end
  return it
end
local function within(c, frame, fn, ...)
  observe()
  local oc, of = ctx, ctxFrame
  ctx, ctxFrame = c, frame
  if PRESS[c] then pressQueries, pressActions = 0, 0 end
  local fine, err = pcall(fn, ...)
  ctx, ctxFrame = oc, of
  observe()
  if not fine then error(err, 0) end
end
local function fire(event, ...)
  if event == "AUCTION_HOUSE_SHOW" then W.open = true elseif event == "AUCTION_HOUSE_CLOSED" then W.open = false end
  for _, f in ipairs(frames) do
    if f.__events[event] and f.__scripts.OnEvent then within("event", f, f.__scripts.OnEvent, f, event, ...) end
  end
end
local W_items -- W.items, below
local function autoFits(name, arg) -- this search is the one the latest arrival may send (and it is used up)
  local it = observe()
  if not it or autoAt == arrivals or not arg then return false end
  local fits
  if name == "SendSellSearchQuery" then fits = arg.itemID == it.id and (arg.itemSuffix or 0) == 0 and (arg.itemLevel or 0) == 0
  elseif name == "SendSearchQuery" then fits = arg.itemID == it.id and (arg.itemSuffix or 0) == 0 -- goods: its exact key (282)
  elseif name == "SendBrowseQuery" then
    local req = it.id and W_items[it.id] and W_items[it.id].req
    fits = req ~= nil and arg.minLevel <= req and arg.maxLevel >= req
  end
  if fits then autoAt, autos = arrivals, autos + 1 end
  return fits
end
-- The key-aware server (ledger 282), as glue_explore_test's: a listing's ItemKey is id:ilvl:suffixId:0 (the client's
-- item level; for a weapon or armor piece its link's bonus stands in for the suffix id; anything else: suffix 0; a row's
-- own itemKey when it has one). A key
-- QuickFlips asked with SendSearchQuery is answered with the listings keyed exactly so; with SendSellSearchQuery (a
-- cleared key only), every listing of the item. A key nobody here asked (Blizzard's own search) gets W.search whole.
local function keyStr(k) return k.itemID .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0) .. ":" .. (k.battlePetSpeciesID or 0) end
local function gearID(id) local it = W_items and W_items[id]; return it ~= nil and (it.class == 2 or it.class == 4) end
local function rowKey(r)
  if r.itemKey then return keyStr(r.itemKey) end
  local id = tonumber((r.itemLink or ""):match("item:(%d+)"))
  if not id then return "" end
  local sx = gearID(id) and r.itemLink:match(":1:(%d+)|h") or 0
  return id .. ":" .. (W_items[id] and W_items[id].ilvl or 30) .. ":" .. sx .. ":0"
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
local function query(name)
  return function(arg)
    pressQueries = pressQueries + 1
    if name == "SendSearchQuery" or name == "SendSellSearchQuery" then
      W.asked[keyStr(arg)], W.lastKey = name == "SendSellSearchQuery" and "sell" or "search", arg
      if name == "SendSellSearchQuery" and ((arg.itemLevel or 0) ~= 0 or (arg.itemSuffix or 0) ~= 0) then
        violations[#violations + 1] = "SendSellSearchQuery on an uncleared key " .. keyStr(arg)
      end
    end
    local auto = (name == "SendBrowseQuery" or name == "SendSearchQuery" or name == "SendSellSearchQuery") and autoFits(name, arg)
    local why = (not PRESS[ctx] and not auto and ("from " .. ctx)) or (not W.open and "while the AH is closed")
      or (PRESS[ctx] and pressQueries > 1 and "twice in one press") or (not W.ready and "while the throttle is busy") or nil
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
-- the mock server: a post's CREATED W.cdelay s later (0.2 by default; none with W.manual), its item taken from the slot
-- first; a quantity N takes N - 1 more copies (the same item and suffix, bag order) and fires one CREATED per auction,
-- or one for the whole post with W.oneCreated (spec 21.5)
local function serve(p, keep)
  local n = p.args[3] or 1
  if not keep then
    if W.bags[p.loc.bagID][p.loc.slotIndex] == p.item then W.bags[p.loc.bagID][p.loc.slotIndex] = nil end
    local more = n - 1
    for b = 0, 4 do
      for sl = 1, W.bags[b] and W.bags[b].n or 0 do
        local it = W.bags[b][sl]
        if more > 0 and it and p.item and it.id == p.item.id and it.sfx == p.item.sfx then W.bags[b][sl], more = nil, more - 1 end
      end
    end
  end
  p.ids, p.auctionID = {}, nil
  for _ = 1, W.oneCreated and 1 or n do
    W.nextAuction = W.nextAuction + 1
    p.ids[#p.ids + 1], p.auctionID = W.nextAuction, p.auctionID or W.nextAuction
    fire("AUCTION_HOUSE_AUCTION_CREATED", W.nextAuction)
  end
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
        if not W.manual then W.timers[#W.timers + 1] = { at = W.time + (W.cdelay or 0.2), fn = function() serve(p) end } end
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
    SendSellSearchQuery = query("SendSellSearchQuery"),
    QueryOwnedAuctions = query("QueryOwnedAuctions"),
    RequestMoreBrowseResults = query("RequestMoreBrowseResults"),
    ReplicateItems = query("ReplicateItems"),
    GetBrowseResults = function() return W.browse end,
    HasFullBrowseResults = function() return W.full end,
    GetNumItemSearchResults = function(k) return #served(k) end,
    GetItemSearchResultInfo = function(k, i) return served(k)[i] end,
    GetItemKeyInfo = function(k) return W.keyInfo[k.itemID] or { quality = 2, isCommodity = false, isEquipment = true } end,
    GetOwnedAuctions = function() return W.owned end,
    GetTimeLeftBandInfo = function(band) return 0, ({ [0] = 1800, 7200, 43200, 172800 })[band] end, -- Short = 0 .. VeryLong = 3
    SupportsCopperValues = function() return true end,
    MakeItemKey = function(id, lvl, sfx, pet) return { itemID = id, itemLevel = lvl or 0, itemSuffix = sfx or 0, battlePetSpeciesID = pet or 0 } end,
    GetItemKeyFromItem = function(loc) local it = held(loc, "GetItemKeyFromItem"); return { itemID = it.id, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 } end,
    GetItemCommodityStatus = function(loc) local it = held(loc, "GetItemCommodityStatus"); return it.commodity and 2 or 1 end,
    IsSellItemValid = function(loc) local it = held(loc, "IsSellItemValid"); return not it.refused end,
    CalculateItemDeposit = function(loc, dur) local it = held(loc, "CalculateItemDeposit"); return math.floor((W.items[it.id].vendor or 0) * DEP[dur]) end,
    GetAvailablePostCount = function(loc) -- copies of this item and suffix in the bags (W.postCount: what Forever says instead)
      local it, n = held(loc, "GetAvailablePostCount"), 0
      if W.postCount ~= nil then return W.postCount end
      for b = 0, 4 do for sl = 1, W.bags[b] and W.bags[b].n or 0 do
        local x = W.bags[b][sl]
        if x and x.id == it.id and x.sfx == it.sfx then n = n + 1 end
      end end
      return n
    end,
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
    IsItemDataCachedByID = function(x) local it = W.items[idOf(x)]; return it ~= nil and it.name ~= nil end,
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

-- data: the user's six bag items and every listing near them (tests/fixtures/sell_nearby.lua) for In your bags; the
-- Sell mockup's auctions (tests/fixtures/sell_sample.lua) for Your auctions; a stack, and Junk Armor (goods) --------
local function decode(s) local t, i = {}, 0; for x in (s .. ":"):gmatch("([^:]*):") do i = i + 1; t[i] = tonumber(x) end; return t end
for id, it in pairs(F.items) do
  W.items[id] = { name = it[1], req = it[2], ilvl = it[3], inv = it[4], vendor = it[5], class = it[6] or 4, sub = it[7] or 4, stack = it[8] }
end
for id, it in pairs(NB.items) do
  local f = decode(it[2]) -- class, sub, inv, quality, req, ilvl, lvl, vendor
  W.items[id] = { name = it[1] or nil, class = f[1], sub = f[2], inv = f[3], req = f[5], ilvl = f[6], vendor = f[8] }
end
W.items[8000] = { name = "Bound Ring", vendor = 100 }
W.items[31340] = { name = "Plain Gauntlets", class = 4, sub = 4, inv = 10, req = 0, ilvl = 20, vendor = 500 } -- gear, RequiredLevel 0
W.items[5000] = { name = "Junk Armor", vendor = 300 }
W.items[2772] = { name = "Iron Ore", vendor = 150, class = 7, sub = 7, stack = 20 }
local guid = 0
local function bagItem(id, sfx, extra)
  guid = guid + 1
  local link = NB.items[id] and NB.link(id, sfx) or F.items[id] and F.link(id, sfx)
    or ("|cnIQ2:|Hitem:" .. id .. "::::::::::::|h[" .. W.items[id].name .. "]|h|r")
  local it = { id = id, sfx = sfx, link = link, guid = "Item-" .. guid, icon = 100 + id }
  for k, v in pairs(extra or {}) do it[k] = v end
  return it
end
-- bag 0 slots 1-6: the six, in bag order; a stack and Junk Armor go in only where a test puts them
local SIX, NAMES = {}, {}
for i, b in ipairs(NB.bag) do SIX[i], NAMES[i] = bagItem(b.id, b.sfx), NB.name(b.id, b.sfx) end
local JADE, GAUNT, REV, CROWN, LEGS, PAUL = unpack(NAMES)
local ORE, JUNK = bagItem(2772, nil, { count = 35 }), bagItem(5000)
local THOR, THORIUM = bagItem(12414), NB.name(12414) -- plate legs with no suffix (req 55)
local function fillBags(extra)
  W.bags[0], W.bags[1] = { n = 16 }, { n = 8 }
  for i, it in ipairs(SIX) do W.bags[0][i] = it end
  for k, it in pairs(extra or {}) do W.bags[0][k] = it end
end
fillBags()
local today = math.floor(W.time / 86400)
local LOG = {}
for i, e in ipairs(NB.log) do
  local x = { house = "F" }
  for k, v in pairs(e) do x[k] = v end
  LOG[i] = x
end
local bonus, hist = {}, {}
for name, part in pairs(NB.SFX) do bonus[name] = { [part] = today } end
for name, b in pairs(F.SFX) do bonus[name] = bonus[name] or {}; bonus[name]["b" .. b] = today end
for id, s in pairs(NB.h) do hist[tostring(id)] = s end

local ns = {}
local Core -- loaded below
G.QuickFlipsDB = { log = LOG, sfxBonus = bonus, h = { F = hist, G = {} } }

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
W_items = W.items
viewItem = function()
  local pg = QF.ui.pages and QF.ui.pages.sell
  if not (pg and M.IsVisible(pg) and S.view == "bags" and W.open and S.focus) then return nil end
  for b = 0, 4 do
    for sl = 1, W.bags[b] and W.bags[b].n or 0 do local it = W.bags[b][sl]; if it and it.guid == S.focus then return it end end
  end
  return { guid = S.focus } -- in view, not in the bags (a posted tile): no search fits it
end
-- 21.2's 60 s rule as a test seam: quiet() makes every item "checked just now", so the tests that are not about the
-- automatic search read as before; autoOn() is the real rule
local function quiet() S.checked = setmetatable({}, { __index = function() return W.time end, __newindex = function() end }) end
local function autoOn() S.checked = {} end
local function slash(msg) within("slash", nil, G.SlashCmdList.QUICKFLIPS, msg) end

fire("ADDON_LOADED", "QuickFlips")
for id in pairs(F.items) do QF.db.items[id] = F.facts(id) end
for id, it in pairs(NB.items) do QF.db.items[id] = it[2] end
QF.loadItems()
QF.db.snap.F = { t = NB.scanAt, n = 997, u = "", i = NB.snap(Core) }
-- fair values: the source's at +-3 for the six (QF.market's f, as Sell and the post log read it), the mockup's else;
-- in the layered table's words (gear false: Sell's screens read any f the same way; the suffix model's own words are
-- tested through realMarket)
local FAIR = {}
for _, b in ipairs(NB.bag) do FAIR[b.id] = b.fair end
local realMarket = QF.market
QF.market = function(key, id)
  local itemID = id or (key and Core.itemIDFromKey(key))
  local f = FAIR[itemID]
  if f then
    local x = { has = true, gear = false }
    for k, v in pairs(f) do x[k] = v end
    local req = W.items[itemID].req
    x.range = "req. " .. (req - 3) .. "-" .. (req + 3)
    return x.v, x.ev, 8, nil, x
  end
  local s = F.market(itemID or 0)
  return s.v, s.ev, 8, nil, s
end
QF.fairChanged()
local LOG0 = {} -- the log as loaded: each test starts from it (its posts consume the lots)
for i, r in ipairs(QF.db.log) do LOG0[i] = r end

local function ex(c) return QF.money(c, "exact") end -- money as the screen shows it (colour-blind letters here)
local function tb(c) return QF.money(c, "table") end
local function pr(c) return QF.money(c, "price") end
local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function tab(label) -- a tab of panel.tabBar by its label
  for _, b in pairs(QF.panel.tabBar.tabs) do if b.label.__text == label then return b end end
end
local function created()
  local n = 0
  for name, k in pairs(tally) do
    if name == "CreateFrame" or name:find(":Create") and name ~= "ItemLocation:CreateFromBagAndSlot" then n = n + k end
  end
  return n
end
local QUERIES = { "SendBrowseQuery", "SendSearchQuery", "SendSellSearchQuery", "QueryOwnedAuctions", "ReplicateItems", "RequestMoreBrowseResults", "PlaceBid",
  "PostItem", "ConfirmPostItem", "CancelAuction" }
local function sent()
  local n = 0
  for _, q in ipairs(QUERIES) do n = n + count("C_AuctionHouse." .. q) end
  return n
end

-- the Sell page and its parts, as SellUI.lua names them
local page, top, Q, H, B, P, E, A, post
local function bags() fire("BAG_UPDATE_DELAYED") end
local function barText()
  local t = {}
  for _, f in ipairs(frames) do if f.__parent == page.notice and f.__type == "FontString" and f.__shown then t[#t + 1] = f.__text or "" end end
  return table.concat(t, "")
end
local function focusName() return plain(H.name.__text) end
local function status() return plain(P.status.__text) end
local function tileNamed(name) -- the shown tile of that item (its tooltip starts with the name)
  for _, t in ipairs(Q.tiles) do
    local p = name .. " · "
    if t.__shown and t.tipText and t.tipText:sub(1, #p) == p then return t end
  end
end
local function tileTexts()
  local t = {}
  for _, x in ipairs(Q.tiles) do if x.__shown then t[#t + 1] = plain(x.text.__text) end end
  return table.concat(t, "|")
end
local function shownLines()
  local t = {}
  for _, l in ipairs(B.lines) do if l.__shown then t[#t + 1] = l end end
  return t
end
local function lineText(l) -- a line's shown words, plain, in part order; [Yours] for the badge
  local t = {}
  for _, fs in ipairs(l.fs) do if fs.__shown and (fs.__text or "") ~= "" then t[#t + 1] = (plain(fs.__text):gsub("%s+$", "")) end end
  if l.badge.__shown then t[#t + 1] = "[Yours]" end
  return table.concat(t, " | ")
end
local function lineOf(kind, k) -- the k-th shown line of a kind
  local n = 0
  for _, l in ipairs(shownLines()) do
    if l.it.kind == kind then n = n + 1; if n == (k or 1) then return l end end
  end
end
local function similarInView()
  local n = 0
  for _, l in ipairs(shownLines()) do if l.it.kind == "similar" then n = n + 1 end end
  return n
end
local function runUntil(t) -- every timer due by t runs at its own time, in order, then the clock stands at t
  while true do
    local nxt
    for _, x in ipairs(W.timers) do if x.at <= t and (not nxt or x.at < nxt.at) then nxt = x end end
    if not nxt then break end
    if nxt.at > W.time then W.time = nxt.at end
    advance(0)
  end
  if t > W.time then W.time = t end
  advance(0)
end
local function focus(name) click(tileNamed(name)); advance(1) end -- a tile, then Post's 1 s
local function reset(extra)
  S.pend, S.warn, S.late, S.note, S.cancel, S.check, S.trace, S.said, S.cap, S.confirmAt = nil, nil, {}, nil, nil, nil, nil, nil, nil, nil
  S.disarmed = nil -- its timer goes with W.timers below
  S.choice, S.custom, S.showAll, S.posted, S.released, S.live, S.liveItem = {}, {}, {}, {}, {}, {}, {}
  S.sort, S.order, S.view, S.focus, S.focusAt, S.body, S.lineOffset, S.page = "bag", nil, "bags", nil, nil, "nearby", 0, 1
  S.auto, S.seen, S.one, S.noFresh, S.moved, S.settle = {}, nil, {}, {}, nil, nil
  quiet()
  W.timers, W.posts, W.focus = {}, {}, nil
  W.ready, W.manual, W.errDuring, W.warnDuring, W.money, W.cdelay = true, nil, nil, nil, 10 ^ 9, nil
  W.postCount, W.oneCreated = nil, nil
  W.time = math.floor(W.time) + 2 -- a whole second: the hold's sums compare exactly
  local o = QF.db.opt
  o.sellDur, o.sellRange, o.sellFold3 = 2, 10, false
  QF.db.log = {}
  for i, r in ipairs(LOG0) do QF.db.log[i] = r end
  QF.db.snap.F.t = NB.scanAt
  QF.fairChanged()
  fillBags(extra)
  bags()
  advance(1) -- the first focus's 1 s
end
local function postsLogged(from)
  local t = {}
  for i = from + 1, #QF.db.log do if QF.db.log[i].e == "post" then t[#t + 1] = QF.db.log[i] end end
  return t
end
local function link(id, name) return "|cnIQ2:|Hitem:" .. id .. "::::::::::::|h[" .. name .. "]|h|r" end
local function typePrice(g, s, c) -- typed into the boxes (the user's OnTextChanged)
  local b = P.boxes
  b[1].__text, b[2].__text, b[3].__text = g, s, c
  b[1].__scripts.OnTextChanged(b[1], true)
end

-- tests: In your bags, one item at a time (docs/V2_SELL_FOCUS_SPEC.md 15.3) --------------------------------------
T("floating, before the AH: the focus view from the saved scan; Post and both Checks say Open the Auction House; nothing sent", function()
  slash("ledger") -- the AH has never been opened: the panel floats
  local sell = tab("Sell")
  eq(sell.__points[1][2], tab("Price check"), "the fourth tab, after Price check")
  click(sell)
  page = QF.ui.pages.sell
  top, Q, H, B, P, E, A, post = page.top, page.Q, page.H, page.B, page.P, page.E, page.A, page.post
  eq(page.__shown, true, "Sell works floating")
  local o = QF.db.opt
  eq(o.sellRange, 10, "Levels +-10 by default"); eq(o.sellFold2, nil, "no other-suffix group to fold (ledger 207)"); eq(o.sellFold3, false, "group 3 open")
  eq(o.sellDetails, nil, "no Hide details any more"); eq(o.sellDur, 2, "8 h")
  eq(focusName(), JADE, "the first item in focus")
  eq(post.__enabled, false); eq(post.__text, "Open the Auction House"); eq(post.post, nil, "no prepared post")
  eq(B.checkNow.__enabled, false); eq(B.checkNow.tipText, "Open the Auction House")
  eq(H.check.__enabled, false); eq(H.check.tipText, "Open the Auction House")
  eq(status(), "Open the Auction House to post.")
  eq(plain(lineOf("g1").fs[2].__text), "1 listed · only yours", "everything from the saved scan")
  eq(sent(), 0, "nothing sent")
  QF.panel:Hide()
end)

T("the queue: six tiles with their prices, 1 of 6, the arrows; a stack at the end, skipped by < and >; nothing sent", function()
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
  reset({ [1] = ORE, [7] = SIX[1] }) -- the stack first in the bag: still the last tile
  eq(top.view.parts[1].__text, "In your bags 7")
  eq(tileTexts(), "3g 99s|4g 56s|7g 57s|36g 82s|9g 98s|6-7 >", "bag order, the stack after the items, a next tile")
  reset()
  eq(tileTexts(), "6g 67s|3g 99s|4g 56s|7g 57s|36g 82s|9g 98s", "the six's tile prices (table money where copper is too wide)")
  eq(Q.pos.__text, "1 of 6"); eq(Q.prev.__enabled, false); eq(Q.prev.tipText, "No earlier item to post")
  eq(Q.next.__enabled, true)
  local t1 = tileNamed(JADE)
  eq(t1.edge.t.__color[1], 1, "the focused tile's gold edge"); eq(t1.tint.__shown, true)
  eq(t1.tipText, JADE .. " · suggested 6g 67s. Click to show it. Sends nothing.")
  eq(tileNamed(GAUNT).tint.__shown, false)
  local n = sent()
  click(Q.next)
  eq(focusName(), GAUNT); eq(Q.pos.__text, "2 of 6")
  click(Q.prev)
  eq(focusName(), JADE)
  reset({ [7] = ORE })
  eq(tileTexts(), "6g 67s|3g 99s|4g 56s|7g 57s|36g 82s|6-7 >", "7 rows: page 1 shows 5 and a next tile")
  click(Q.tiles[6]) -- the page tile: the page moves, the focus does not
  eq(tileTexts(), "< 1-5|9g 98s|Stack", "page 2: the previous tile, the last item and the stack")
  eq(focusName(), JADE, "a page tile never changes focus")
  local st = tileNamed(ORE.link:match("%[(.-)%]"))
  eq(st.__alpha, 0.6, "the stack greyed"); eq(st.tipText, "Iron Ore · a stack: sell it in Blizzard's Sell tab. Click to show it. Sends nothing.")
  click(tileNamed(PAUL)); advance(1)
  eq(Q.next.__enabled, false, "> skips the stack: nothing after the last item"); eq(Q.next.tipText, "No later item to post")
  click(st)
  eq(focusName(), "Iron Ore ×35")
  eq(plain(H.meta.__text), "Stackable: sell it in Blizzard's Sell tab")
  click(Q.prev)
  eq(focusName(), PAUL, "< from the stack: the last item")
  eq(sent(), n, "nothing sent")
end)

T("the bag rules (P3 4.1-4.3, spec 3.2): a bound item hidden; an AH-refused one hidden at the AH; a commodity a Stack tile", function()
  reset()
  local it = W.bags[0][1]
  ok(tileNamed(JADE), "Jade shown first")
  it.bound = true
  bags()
  eq(tileNamed(JADE), nil, "bound: hidden"); eq(top.view.parts[1].__text, "In your bags 5")
  it.bound, it.refused = nil, true
  bags()
  eq(tileNamed(JADE), nil, "refused by the AH: hidden")
  it.refused, it.commodity = nil, true
  bags()
  eq(tileNamed(JADE) and plain(tileNamed(JADE).text.__text), "Stack", "a commodity is a stack, not priced as an item")
  it.commodity = nil
  bags()
end)

T("acceptance 1: 6 items in 6 clicks with advance: 6 PostItem at the shown prices, 6 log posts, tiles in place, focus on", function()
  reset()
  local logged, before = #QF.db.log, count("C_AuctionHouse.PostItem")
  local want = {}
  for k = 1, 6 do
    eq(focusName(), NAMES[k], "item " .. k .. " in focus")
    local p = post.post
    ok(p, "item " .. k .. " armed: " .. tostring(post.tooltipText))
    want[k] = { loc = p.loc, price = p.buyout, dep = p.dep, key = p.key }
    eq(post.__text, "Post · " .. pr(p.buyout))
    click(post)
    local c = lastCall("C_AuctionHouse.PostItem")
    eq(c.args[1], want[k].loc, "item k's location"); eq(c.args[2], 2, "8 h"); eq(c.args[3], 1, "one item"); eq(c.args[4], nil, "no bid")
    eq(c.args[5], want[k].price, "its shown price")
    eq(post.post, nil); eq(post.__text, "Posting..."); eq(plain(tileNamed(NAMES[k]).text.__text), "Posting")
    advance(0.2) -- CREATED: the item gone first, then BAG_UPDATE_DELAYED
    for j = 1, 6 do -- posted or not, every tile keeps its bag place after each post
      ok(Q.tiles[j].tipText:find(NAMES[j], 1, true) == 1, "after post " .. k .. ", tile " .. j .. " in its place: " .. tostring(Q.tiles[j].tipText))
    end
    eq(focusName(), NAMES[math.min(k + 1, 6)], "advanced to the next item (the last stays)")
    eq(post.post, nil, "held"); if k < 6 then eq(post.__text, "Ready in 1 s") end
    eq(status(), "Posted " .. NAMES[k] .. " for 8 h at " .. pr(want[k].price) .. ".")
    eq(P.statusCheck.__shown, true, "with the check")
    advance(1)
  end
  eq(count("C_AuctionHouse.PostItem") - before, 6, "exactly 6 PostItem calls")
  local p = postsLogged(logged)
  eq(#p, 6, "6 post entries")
  for k = 1, 6 do
    eq(p[k].name, NAMES[k], "post " .. k .. " name"); eq(p[k].key, want[k].key, "key"); eq(p[k].amt, want[k].price, "amt")
    eq(p[k].dep, want[k].dep, "dep"); eq(p[k].dur, 2, "dur"); ok(p[k].id, "the auction ID")
    local t = Q.tiles[k]
    ok(t.tipText:find(NAMES[k], 1, true) == 1, "tile " .. k .. " in its own place")
    eq(t.check.__shown, true); eq(t.text.__text, "8 h"); eq(t.__alpha, 0.75)
  end
  local prices = {}
  for k = 1, 6 do prices[k] = want[k].price end
  eq(table.concat(prices, ","), "66700,39900,45699,75799,368200,99899", "the six Suggested prices (Commander's Leggings: its usual stands, Sell spec 23.5)")
  eq(focusName(), PAUL, "after the 6th the focus stays"); eq(post.__text, "Posted 8 h"); eq(post.check.__shown, true)
  click(tileNamed(GAUNT))
  eq(lineText(lineOf("marker")), "> | Posted at · 1 cheaper above, yours | posted | 3g 99s", "a posted item's marker: Posted at")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("acceptance 2: an error or the timeout never books the wrong item; a late CREATED moves focus only if its item is in view", function()
  reset()
  W.manual = true
  local logged = #QF.db.log
  focus(GAUNT)
  click(post)
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong")
  eq(S.pend, nil, "released"); eq(status(), "The post failed: see Blizzard's message."); eq(P.status.__tc[1], 0xe8 / 255, "amber")
  eq(focusName(), GAUNT, "an error never advances"); eq(#postsLogged(logged), 0, "nothing logged")
  focus(REV)
  click(post)
  serve(W.posts[#W.posts])
  local p = postsLogged(logged)
  eq(#p, 1); eq(p[1].name, REV, "item 3's CREATED books item 3"); eq(focusName(), CROWN)
  -- (b) item 2's CREATED after item 3's: books item 2, and the focus (moved on by 3's advance) stays
  reset()
  W.manual = true
  logged = #QF.db.log
  focus(GAUNT); click(post)
  local p2 = W.posts[#W.posts]
  fire("UI_ERROR_MESSAGE", 1, "Not enough rage")
  focus(REV); click(post)
  local p3 = W.posts[#W.posts]
  serve(p3)
  eq(focusName(), CROWN, "3's CREATED advances")
  serve(p2)
  p = postsLogged(logged)
  eq(#p, 2); eq(p[1].name, REV); eq(p[1].id, p3.auctionID)
  eq(p[2].name, GAUNT, "2's late CREATED: item 2"); eq(p[2].id, p2.auctionID); eq(p[2].amt, 39900)
  eq(focusName(), CROWN, "its item was not in view: the focus stays")
  -- the 5 s timeout never advances; its late CREATED books its item and advances only while it is in view
  reset()
  W.manual = true
  logged = #QF.db.log
  focus(GAUNT); click(post)
  local q2 = W.posts[#W.posts]
  advance(5)
  eq(S.pend, nil); eq(status(), "No answer from the server: check Your auctions."); eq(focusName(), GAUNT)
  serve(q2)
  eq(postsLogged(logged)[1].name, GAUNT); eq(focusName(), REV, "still in view: it advances")
  reset()
  W.manual = true
  logged = #QF.db.log
  focus(GAUNT); click(post)
  q2 = W.posts[#W.posts]
  advance(5)
  focus(LEGS)
  serve(q2)
  eq(postsLogged(logged)[1].name, GAUNT); eq(focusName(), LEGS, "you moved on: the focus stays where you went")
  eq(post.post, nil, "but every CREATED holds Post 1 s")
  advance(1)
  ok(post.post, "then it arms")
  -- a late CREATED for the item in view: the advance skips the item that is posting now
  reset()
  W.manual = true
  logged = #QF.db.log
  focus(GAUNT); click(post)
  q2 = W.posts[#W.posts]
  fire("UI_ERROR_MESSAGE", 1, "Not enough rage")
  focus(REV); click(post) -- now pending, still in the bags
  focus(GAUNT)
  serve(q2)
  eq(postsLogged(logged)[1].name, GAUNT); eq(focusName(), CROWN, "past the posting item")
  -- with both items still in the bags a CREATED is not ours: logged unfilled
  reset()
  W.manual = true
  focus(GAUNT); click(post); advance(5)
  focus(REV); click(post)
  local n = #QF.db.log
  fire("AUCTION_HOUSE_AUCTION_CREATED", 99001)
  local e = QF.db.log[#QF.db.log]
  eq(#QF.db.log, n + 1); eq(e.id, 99001); eq(e.name, nil, "unfilled: no item named"); eq(focusName(), REV)
  ok(S.pend, "post 3 still pending")
end)

T("acceptance 3: a double-click within 1 s never posts the next item (CREATED at 0.1 s and 0.3 s); the CREATED's own timer re-arms", function()
  for _, cd in ipairs({ 0.1, 0.3 }) do
    reset()
    W.cdelay = cd
    local before, t0 = count("C_AuctionHouse.PostItem"), W.time
    click(post)
    for _, dt in ipairs({ 0.05, 0.2, 0.5, 0.95, cd + 1 - 0.01 }) do
      runUntil(t0 + dt)
      eq(post.post, nil, cd .. ": nothing armed at +" .. dt)
      click(post)
    end
    eq(count("C_AuctionHouse.PostItem") - before, 1, cd .. ": one PostItem in all")
    eq(focusName(), GAUNT, "the next item came up"); eq(post.__text, "Ready in 1 s")
    runUntil(t0 + cd + 1) -- no ticker: only the timers
    ok(post.post, cd .. ": the CREATED's own repaint arms Post at cdelay + 1"); eq(post.__text, "Post · 3g 99s")
    eq(lastCall("C_AuctionHouse.PostItem").args[5], 66700, "the one post was item 1's")
  end
end)

T("acceptance 4: a late CREATED at 1.5 s, BAG_UPDATE_DELAYED before and right after it: Post off until 2.5 s", function()
  reset()
  W.manual = true
  local t0 = W.time
  click(post)
  runUntil(t0 + 1.5)
  bags()
  eq(post.post, nil, "still posting"); eq(post.__text, "Posting...")
  serve(W.posts[#W.posts]) -- its CREATED, then the server's BAG_UPDATE_DELAYED
  bags()
  eq(focusName(), GAUNT); eq(post.post, nil, "a refresh inside the hold arms nothing")
  runUntil(t0 + 1.5 + 0.99)
  eq(post.post, nil)
  runUntil(t0 + 1.5 + 1)
  ok(post.post, "on at 2.5 s")
end)

T("acceptance 5: the focused item leaves with no post: the next item comes up, Post held 1 s; the last one's: the one before", function()
  reset()
  focus(GAUNT)
  W.bags[0][2] = nil
  bags()
  eq(focusName(), REV, "the next item"); eq(post.post, nil); eq(post.__text, "Ready in 1 s")
  advance(1)
  ok(post.post, "then armed")
  focus(PAUL)
  W.bags[0][6] = nil
  bags()
  eq(focusName(), LEGS, "nothing after it: the one before")
end)

T("acceptance 6: a typed price inside the hold leaves Post off; after it, Post arms with the typed price; Enter never posts", function()
  reset()
  click(tileNamed(GAUNT))
  typePrice("5", "00", "00")
  eq(post.post, nil, "typing never arms inside the hold")
  advance(1)
  ok(post.post); eq(post.post.buyout, 50000); eq(post.__text, "Post · 5g 00s")
  local n = count("C_AuctionHouse.PostItem")
  W.focus = P.boxes[2]
  P.boxes[2].__scripts.OnEnterPressed(P.boxes[2])
  eq(W.focus, nil, "Enter leaves the box"); eq(focusName(), GAUNT, "and keeps the item"); eq(post.post.buyout, 50000, "and the price")
  eq(count("C_AuctionHouse.PostItem"), n, "never a post")
  eq(plain(P.why.__text), "Your own price, 105% of fair value 4g 78s. Click a choice above to go back to a suggestion.")
end)

T("acceptance 7: PostClick's early returns (it moved, an error during the call) hold Post 1 s, then it re-arms", function()
  reset()
  W.manual = true
  local it = W.bags[0][1]
  W.bags[0][1], W.bags[0][12] = nil, it -- moved before the click, no bag event yet
  click(post)
  eq(#W.posts, 0, "OnClick's guard: no PostItem"); eq(S.pend, nil)
  eq(post.post, nil); eq(status(), "It moved in your bags: click Post again.")
  bags()
  eq(focusName(), JADE, "the focus follows its GUID"); eq(post.post, nil, "held 1 s")
  advance(1)
  ok(post.post, "re-armed"); eq(post.post.loc.slotIndex, 12, "at its new slot")
  reset()
  W.errDuring = "AUCTION_HOUSE_SHOW_ERROR"
  click(post)
  W.errDuring = nil
  eq(S.pend, nil); eq(status(), "The post failed: see Blizzard's message."); eq(post.post, nil, "held")
  advance(1)
  ok(post.post, "re-armed")
end)

T("acceptance 8: every manual focus change holds Post 1 s: a tile, <, >, QF.showSell", function()
  reset()
  ok(post.post)
  for _, step in ipairs({ function() click(tileNamed(REV)) end, function() click(Q.prev) end, function() click(Q.next) end,
    function() QF.showSell(LEGS) end }) do
    step()
    eq(post.post, nil, "held"); eq(post.__text, "Ready in 1 s")
    eq(post.tooltipText, "Post waits 1 s after a post and after the item in view changes, so a double-click can never post this one.")
    advance(1)
    ok(post.post, "armed after 1 s")
  end
  eq(focusName(), LEGS)
  local t = W.time
  click(tileNamed(LEGS)) -- the item already in view: no change, no hold
  ok(post.post, "the same item: not held"); eq(W.time, t)
end)

T("acceptance 9 (as 21.1 amends it): only each arrival's one search on the tab, views, tiles, arrows; nothing on page tiles, wheels, Order, body, folds, show all, Levels, cards, typing, keys, durations", function()
  local more = {}
  for k = 7, 12 do more[k] = bagItem(10208, "of the Champion") end -- 12 rows: the page tiles
  reset(more)
  autoOn() -- the real 60 s rule: each item that comes into view may send its one search
  local n, v, info, a0 = sent(), #violations, #calls, autos
  click(tab("Snipe")); click(tab("Sell"))
  click(top.view.parts[2]); click(top.view.parts[1])
  for _, t in ipairs(Q.tiles) do click(t) end
  click(Q.prev); click(Q.next)
  Q.frame.__scripts.OnMouseWheel(Q.frame, -1); Q.frame.__scripts.OnMouseWheel(Q.frame, 1)
  click(top.order); click(top.order)
  click(B.view.parts[2]); click(B.view.parts[1])
  click(lineOf("g3")); click(lineOf("g3"))
  B.list.__scripts.OnMouseWheel(B.list, -1); B.list.__scripts.OnMouseWheel(B.list, 1)
  click(B.minus); click(B.plus)
  for _, c in ipairs(P.cards) do click(c) end
  typePrice("9", "00", "00")
  P.boxes[1].__scripts.OnTabPressed(P.boxes[1]); P.boxes[1].__scripts.OnEnterPressed(P.boxes[1]); P.boxes[1].__scripts.OnEscapePressed(P.boxes[1])
  for i = 1, 3 do click(P.dur.parts[i]) end
  click(P.dur.parts[2])
  -- show all: a group 1 of six listings (Check this item now's answer, an event)
  QF.showSell(GAUNT)
  W.search = {}
  for k = 1, 6 do W.search[k] = { auctionID = 600 + k, buyoutAmount = 40000 + k * 1000, quantity = 1, itemLink = NB.link(10380, "of the Champion") } end
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10380, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  W.search = {}
  local mline = lineOf("more")
  ok(mline, "a show all line"); click(mline)
  eq(lineOf("more"), nil, "every listing shown")
  -- empty bags: Your auctions (4) >
  W.bags[0] = { n = 16 }
  bags()
  click(E.btn)
  eq(S.view, "auctions")
  click(top.view.parts[1])
  fillBags()
  bags()
  fillBags({ [7] = THOR })
  bags()
  local labels = {}
  for _, name in ipairs({ JADE, GAUNT, REV, CROWN, LEGS, PAUL, THORIUM }) do -- every item's list, scrolled through
    QF.showSell(name)
    for _ = 1, 40 do
      for _, l in ipairs(shownLines()) do if l.it.kind == "similar" then labels[#labels + 1] = plain(l.fs[1].__text) end end
      B.list.__scripts.OnMouseWheel(B.list, -1)
    end
  end
  ok(table.concat(labels, "|"):find("Plate legs, req 54, item 250591", 1, true), "an uncached similar item drawn, its plain label")
  runTickers()
  ok(autos - a0 >= 6, "the items brought into view sent their searches: " .. (autos - a0))
  eq(sent() - n, autos - a0, "nothing sent but 21.1's one search per arrival"); eq(#violations, v, table.concat(violations, "; "))
  -- no item-info request for a similar item that is not cached (the 7 unnamed ones: their plain labels show)
  for k = info + 1, #calls do
    local c = calls[k]
    if c.name == "C_Item.GetItemInfo" or c.name == "C_Item.RequestLoadItemDataByID" then
      local id = type(c.args[1]) == "number" and c.args[1] or tonumber(tostring(c.args[1]):match("item:(%d+)"))
      ok(not (NB.items[id] and NB.items[id][1] == false), c.name .. " for an uncached similar item " .. tostring(id))
    end
  end
end)

T("acceptance 10: the restricted lines exact and set once; Post, Confirm and every Cancel as rule 1; the hold's one writer", function()
  local src = readFile(ADDON .. "SellUI.lua")
  local POST = 'local function postOnClick(self) local p = self.post; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.PostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end'
  for _, l in ipairs({ POST, 'pb:SetScript("OnClick", postOnClick)',
    'confirm:SetScript("OnClick", function() local p = QF.sell.warn; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.ConfirmPostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end)',
    'b:SetScript("OnClick", function(self) local id = self.auctionID; if id then C_AuctionHouse.CancelAuction(id) end end)',
  }) do
    local _, n = src:gsub(l:gsub("%p", "%%%0"), "")
    eq(n, 1, "exactly once: " .. l)
  end
  eq(select(2, src:gsub('SetScript%("OnClick", postOnClick%)', "")), 1, "postOnClick set once in the whole file")
  for _, fn in ipairs({ "PostItem", "ConfirmPostItem", "CancelAuction" }) do
    eq(select(2, src:gsub("C_AuctionHouse%." .. fn .. "%(", "")), 1, fn .. " appears once")
  end
  for _, bad in ipairs({ "pcall", "securecall", "HookScript", "PreClick", "OnMouseDown", "OnMouseUp", "hooksecurefunc" }) do
    ok(not src:find(bad, 1, true), "SellUI.lua contains " .. bad)
  end
  eq(select(2, src:gsub("AuctionHouseFrame", "")), 1, "AuctionHouseFrame named once")
  ok(src:find("  local ah = AuctionHouseFrame\n  local sf = ah and ah.ItemSellFrame\n  local loc = sf and sf.GetItem and sf:GetItem()\n", 1, true),
    "only ItemSellFrame:GetItem() is read")
  local ui = readFile(ADDON .. "UI.lua")
  ok(ui:find('b:SetScript("OnClick", function(self) local t = QF.snipe.target; if t and (not self.mine or self.mine()) then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)', 1, true), "Buy's line")
  -- the hold (9.3): S.armAt written in one place, holdPost called from four; pb.post written only by arm and disableAllPost
  eq(select(2, src:gsub("S%.armAt =", "")), 1, "S.armAt = once")
  ok(src:find("local function holdPost() S.armAt = GetTime() + 1; C_Timer.After(1, function() if paint then paint() end end) end", 1, true), "holdPost as 9.3")
  local calls3 = 0
  for line in src:gmatch("[^\n]+") do
    local _, k = line:gsub("holdPost%(%)", "")
    if line:find("local function holdPost()", 1, true) then k = k - 1 end
    calls3 = calls3 + k
  end
  eq(calls3, 4, "holdPost() from exactly 4 places")
  ok(src:find("disableAllPost(); holdPost()", 1, true), "PostClick: the hold right after disableAllPost")
  ok(src:find("function QF.claimPost(auctionID)\n  holdPost()", 1, true), "claimPost: the hold its first statement")
  ok(src:find("  if guid == S.focus then return end\n  holdPost()\n", 1, true), "setFocus: the hold before the focus moves")
  ok(src:find("  if mv and mv.guid == row.guid and mv.price ~= price then holdPost() end\n", 1, true), "arm: an answer that moves the price (21.3)")
  local writers = {}
  local fn
  for line in src:gmatch("[^\n]+") do
    fn = line:match("^local function ([%w_]+)") or line:match("^function ([%w_.]+)") or fn
    if line:find("%.post = ") and not line:find("%.post = pb") then writers[#writers + 1] = fn end -- pb itself: the frame tree
  end
  eq(table.concat(writers, ","), "disableAllPost,arm", "pb.post written by arm and disableAllPost only")
  -- the buttons
  local buttons = { page.post, page.confirm }
  for _, r in ipairs(page.aucList.rows) do buttons[#buttons + 1] = r.cancel end
  eq(#buttons, 1 + 1 + 11, "1 Post, 1 Confirm, 11 Cancel buttons")
  for _, b in ipairs(buttons) do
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
  end
  local n = 0
  for _, f in ipairs(frames) do if f.__scripts.OnClick == page.post.__scripts.OnClick then n = n + 1 end end
  eq(n, 1, "one button holds postOnClick")
end)

-- 208 (spec 21.1-21.3): the one search an item that comes into view sends by itself --------------------------------
local function searches() return count("C_AuctionHouse.SendBrowseQuery") + count("C_AuctionHouse.SendSearchQuery")
  + count("C_AuctionHouse.SendSellSearchQuery") end
local function sendsOnly(label, fn, want) -- the searches fn sends, and nothing else
  local n0, s0 = sent(), searches()
  fn()
  eq(searches() - s0, want, label .. ": searches"); eq(sent() - n0, want, label .. ": nothing else sent")
end
local function maxLevel() return lastCall("C_AuctionHouse.SendBrowseQuery").args[1].maxLevel end

T("208: an item that comes into view sends one search by itself: the tab, a tile, < >, QF.showSell, the advance, the AH opening", function()
  reset()
  autoOn()
  local v = #violations
  local taken, realTaken = 0, QF.browseTaken
  QF.browseTaken = function(...) taken = taken + 1; return realTaken(...) end
  sendsOnly("the tab shown again", function() click(tab("Snipe")); click(tab("Sell")) end, 1)
  QF.browseTaken = realTaken
  eq(taken, 1, "Snipe told (QF.browseTaken), as for the button")
  local q = lastCall("C_AuctionHouse.SendBrowseQuery").args[1]
  eq(q.minLevel, 36); eq(q.maxLevel, 56, "Jade: Check nearby now's browse, req 46 +-10")
  sendsOnly("the same item back in view within 60 s", function() click(top.view.parts[2]); click(top.view.parts[1]) end, 0)
  sendsOnly("a tile", function() click(tileNamed(GAUNT)) end, 1)
  eq(maxLevel(), 65, "the Gauntlets' own range")
  sendsOnly(">", function() click(Q.next) end, 1)
  eq(maxLevel(), 59, "the chestplate's")
  sendsOnly("<, to an item checked under 60 s ago", function() click(Q.prev) end, 0)
  sendsOnly("QF.showSell", function() QF.showSell(CROWN) end, 1)
  sendsOnly("a repaint, the ticker, a card, typing, Levels, the body, a fold", function()
    bags(); runTickers(); click(P.cards[2]); typePrice("8", "00", "00"); click(B.minus); click(B.plus)
    click(B.view.parts[2]); click(B.view.parts[1]); click(lineOf("g3")); click(lineOf("g3"))
  end, 0)
  sendsOnly("a minute on one item: never again by itself", function()
    for _ = 1, 7 do advance(10); runTickers() end
  end, 0)
  ok(post.post, "the Crown's search had no answer: Post unlocked"); eq(post.post.buyout, 80000, "at the typed price")
  local s0 = searches()
  click(post)
  advance(0.2) -- its CREATED moves the focus on: the next item's one search, sent from the event
  eq(focusName(), LEGS); eq(searches() - s0, 1, "the advance brought the leggings into view")
  eq(post.__text, "Checking...")
  fire("AUCTION_HOUSE_CLOSED")
  sendsOnly("a focus change with the AH closed", function() QF.showSell(PAUL) end, 0)
  sendsOnly("the AH opening with Sell shown", function() fire("AUCTION_HOUSE_SHOW"); click(tab("Sell")) end, 1)
  eq(focusName(), PAUL); eq(maxLevel(), 68, "for the item in view")
  sendsOnly("the page hidden: nothing", function()
    click(tab("Snipe")); bags(); runTickers(); fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  end, 0)
  sendsOnly("shown again on an item checked under 60 s ago", function() click(tab("Sell")) end, 0)
  advance(59.9)
  sendsOnly("shown again 59.9 s after its check", function() click(tab("Snipe")); click(tab("Sell")) end, 0)
  advance(0.2)
  sendsOnly("shown again 60.1 s after its check", function() click(tab("Snipe")); click(tab("Sell")) end, 1)
  eq(#violations, v, table.concat(violations, "; "))
end)

T("208: none for a stack or a posted tile; Check this item now's search for goods that are not gear", function()
  reset({ [7] = ORE })
  autoOn()
  sendsOnly("a stack", function() QF.showSell("Iron Ore") end, 0)
  eq(post.__text, "Stack: use Blizzard's tab")
  reset()
  click(post)
  advance(0.2)
  autoOn()
  sendsOnly("a posted tile", function() click(tileNamed(JADE)) end, 0)
  eq(post.__text, "Posted 8 h")
  reset({ [7] = JUNK })
  autoOn()
  local g0 = count("C_AuctionHouse.SendSearchQuery")
  sendsOnly("goods", function() QF.showSell("Junk Armor") end, 1)
  eq(count("C_AuctionHouse.SendSearchQuery"), g0 + 1, "goods: SendSearchQuery, as before (282)")
  local k = lastCall("C_AuctionHouse.SendSearchQuery").args[1]
  eq(keyStr(k), "5000:30:0:0", "its exact key: Forever keys an item at its item level")
  advance(1)
  eq(post.__text, "Checking..."); eq(status(), "Checking this item... Post unlocks with the answer, within seconds.", "not nearby: the item search")
  local before = plain(P.cards[1].price.__text)
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 14920, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  eq(post.__text, "Checking...", "another item's answer never ends this wait (21.2)")
  eq(status(), "Checking this item... Post unlocks with the answer, within seconds.")
  W.search = { { auctionID = 650, buyoutAmount = 900, quantity = 1, itemLink = JUNK.link } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", k) -- the exact key of an item with no suffixes: every listing of it (QF.everyListing)
  W.search = {}
  ok(plain(P.cards[1].price.__text) ~= before, "the answer moved the price")
  eq(#QF.sell.liveItem[5000].list, 1, "kept as the item's live set")
  eq(post.post, nil, "a moved price: Post waits 1 s (9.3)"); eq(post.__text, "Ready in 1 s")
  advance(1)
  ok(post.post, "then its answer unlocks Post"); eq(H.check.__text, "Checked just now")
  -- gear whose required level is not known (GetItemInfo's RequiredLevel 0): the item search, never the browse (21.2)
  reset({ [7] = bagItem(31340) })
  autoOn()
  local b0 = count("C_AuctionHouse.SendBrowseQuery")
  sendsOnly("gear with no required level", function() QF.showSell("Plain Gauntlets") end, 1)
  eq(count("C_AuctionHouse.SendBrowseQuery"), b0, "no browse")
  eq(lastCall("C_AuctionHouse.SendSellSearchQuery").args[1].itemID, 31340, "gear: SendSellSearchQuery on its cleared key (282)")
  eq(post.__text, "Checking..."); eq(status(), "Checking this item... Post unlocks with the answer, within seconds.")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("208: Post waits for the answer (21.3), 5 s at most; failed or replaced unlock with the scan's words; a typed price is kept", function()
  reset()
  autoOn()
  click(tileNamed(GAUNT))
  eq(post.post, nil); eq(post.__text, "Checking..."); eq(status(), "Checking nearby... Post unlocks with the answer, within seconds.")
  eq(post.tooltipText, "Post waits for the latest listings (the one search this item sent by itself), 5 s at most once it is sent.")
  advance(1)
  eq(post.post, nil, "past the 1 s hold, still waiting"); eq(post.__text, "Checking...")
  typePrice("4", "50", "00") -- typed while it waits
  W.browse = {}
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  ok(post.post, "the answer unlocks Post"); eq(post.post.buyout, 45000, "the typed price kept through the answer")
  eq(P.boxes[1].__text, "4"); eq(P.boxes[2].__text, "50")
  eq(plain(B.cap.__text), "Live, just now", "the answer shown as Check nearby now's")
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.")
  click(tileNamed(REV))
  advance(4.9)
  eq(post.__text, "Checking...", "no answer yet")
  advance(0.1)
  ok(post.post, "5 s: Post unlocks"); eq(status(), "No fresh answer: the prices are from your last scan."); eq(P.status.__tc[1], 0xe8 / 255, "amber")
  eq(plain(B.cap.__text), "Last scan, 4 h ago")
  sendsOnly("away and back under 60 s", function() click(tileNamed(GAUNT)); click(tileNamed(REV)) end, 0)
  eq(status(), "No fresh answer: the prices are from your last scan.", "back under 60 s: still the scan's prices")
  sendsOnly("Check nearby now", function() click(B.checkNow) end, 1)
  click(tileNamed(GAUNT))
  W.browse = {}
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- its answer, with another item in view
  sendsOnly("back again", function() click(tileNamed(REV)) end, 0)
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.", "a search sent since: not the scan's words")
  click(tileNamed(CROWN))
  fire("AUCTION_HOUSE_BROWSE_FAILURE")
  advance(1)
  ok(post.post, "failed: unlocked"); eq(status(), "No fresh answer: the prices are from your last scan.")
  click(tileNamed(LEGS))
  W.browse = { { itemKey = { itemID = 5000, itemLevel = 1, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 100, totalQuantity = 1 } }
  W.keyInfo[5000] = { quality = 0 }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  W.keyInfo[5000], W.browse = nil, {}
  advance(1)
  ok(post.post, "replaced: unlocked"); eq(status(), "No fresh answer: the prices are from your last scan.")
  eq(plain(B.cap.__text), "Replaced: press again")
  click(tileNamed(PAUL))
  eq(status(), "Checking nearby... Post unlocks with the answer, within seconds.", "the next item: its own wait, not the last one's words")
end)

T("208: the throttle not ready: one search on THROTTLED_SYSTEM_READY, only while that item is in view; never a queue", function()
  reset()
  autoOn()
  W.ready = false
  sendsOnly("busy at the arrival", function() click(tileNamed(GAUNT)) end, 0)
  eq(post.__text, "Checking...", "Post waits for it")
  sendsOnly("the event while the throttle is still busy", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 0)
  W.ready = true
  sendsOnly("ready: the one search", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 1)
  eq(maxLevel(), 65, "for the item in view")
  sendsOnly("ready again: no second", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 0)
  W.ready = false
  click(tileNamed(REV)); click(tileNamed(CROWN)) -- two arrivals while busy: only the item in view waits
  W.ready = true
  sendsOnly("ready: only the item in view", function()
    fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY"); fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  end, 1)
  eq(maxLevel(), 61, "the Crown's req 51 +-10, never the chestplate's")
  W.ready = false
  click(tileNamed(LEGS)); click(tileNamed(GAUNT)) -- the leggings wait, then an item checked under 60 s ago comes into view
  W.ready = true
  sendsOnly("ready: the leggings are no longer in view", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 0)
  W.ready = false
  click(tileNamed(LEGS))
  click(tab("Snipe")) -- hidden before the throttle is ready
  W.ready = true
  sendsOnly("ready with the page hidden", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 0)
  W.ready = false
  click(tab("Sell")) -- shown again: an arrival of its own, still busy
  fire("AUCTION_HOUSE_CLOSED")
  W.ready = true
  sendsOnly("ready with the AH closed", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 0)
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
  W.ready = false
  click(tileNamed(PAUL))
  advance(5)
  eq(status(), "No fresh answer: the prices are from your last scan.", "5 s waiting: the scan's prices")
  W.ready = true
  sendsOnly("ready after its 5 s: none", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 0)
  ok(post.post, "Post unlocked")
  reset() -- Your auctions shown while it waits: nothing on THROTTLED_SYSTEM_READY; back in the bags it is a new arrival
  autoOn()
  W.ready = false
  click(tileNamed(GAUNT))
  click(top.view.parts[2])
  W.ready = true
  sendsOnly("ready with Your auctions shown", function()
    fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY"); fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  end, 0)
  sendsOnly("In your bags again: the item's one search", function() click(top.view.parts[1]) end, 1)
  eq(maxLevel(), 65)
  reset() -- Levels changed while it waits: still the one search, at the new range
  autoOn()
  W.ready = false
  click(tileNamed(GAUNT))
  click(B.minus)
  W.ready = true
  sendsOnly("ready twice after a Levels change", function()
    fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY"); fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  end, 1)
  eq(maxLevel(), 64, "req 55 +-9")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("208: the throttle busy 4 s at the arrival: the 5 s runs from THROTTLED_SYSTEM_READY's send, not from the arrival", function()
  reset()
  autoOn()
  W.ready = false
  sendsOnly("busy at the arrival", function() click(tileNamed(GAUNT)) end, 0)
  advance(4)
  W.ready = true
  sendsOnly("ready: the one search", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 1)
  advance(1.5)
  eq(post.post, nil, "1.5 s after the send: still waiting"); eq(post.__text, "Checking...")
  eq(status(), "Checking nearby... Post unlocks with the answer, within seconds.")
  advance(3.4)
  eq(post.post, nil, "4.9 s after the send"); eq(post.__text, "Checking...")
  advance(0.1)
  ok(post.post, "5 s after the send: Post unlocks"); eq(status(), "No fresh answer: the prices are from your last scan.")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("208: Check nearby now clicked while the arrival's search waits: THROTTLED_SYSTEM_READY sends no second; its answer ends the wait", function()
  reset()
  autoOn()
  W.ready = false
  click(tileNamed(GAUNT))
  advance(1)
  W.ready = true -- ready before its event comes
  sendsOnly("the click", function() click(B.checkNow) end, 1)
  sendsOnly("ready: the click's search was this one", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 0)
  eq(post.__text, "Checking...")
  W.browse = {}
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(post.__text, "Ready in 1 s", "the answer moved the price: 1 s (9.3)"); advance(1)
  ok(post.post, "the answer unlocks Post"); eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.")
  reset({ [7] = JUNK }) -- the same for Check this item now's search
  autoOn()
  W.ready = false
  QF.showSell("Junk Armor")
  advance(1)
  W.ready = true
  sendsOnly("the click", function() click(H.check) end, 1)
  sendsOnly("ready: no second", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 0)
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  advance(5)
  ok(post.post, "unlocked"); eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.", "its answer, not the scan's words")
  -- the click's answer before THROTTLED_SYSTEM_READY comes: it ends the wait at once, and that event sends nothing
  reset({ [7] = JUNK })
  autoOn()
  W.ready = false
  QF.showSell("Junk Armor")
  advance(1)
  W.ready = true
  sendsOnly("the click", function() click(H.check) end, 1)
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  ok(post.post, "the answer unlocks Post"); eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.")
  sendsOnly("ready afterwards: nothing", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 0)
  eq(#violations, 0, table.concat(violations, "; "))
end)

-- 209 (spec 21.4-21.5): Post all copies of the item in view ------------------------------------------------------------
local function copyOf(i) return bagItem(SIX[i].id, SIX[i].sfx) end
local function jadeLots(n) -- n more Jade Legplates of the Champion bought, so each copy has a lot of its own
  for _ = 1, n do QF.logEvent({ e = "buy", name = JADE, link = SIX[1].link, key = QF.keyFromLink(SIX[1].link), amt = 30000 }) end
end

T("209: Post all 3: the toggle, the totals, one PostItem of 3 at the unit price; a CREATED per auction books each copy, then the advance", function()
  local c2, c3 = copyOf(1), copyOf(1)
  reset({ [2] = c2, [3] = c3, [7] = bagItem(14920, "of the Knight") })
  jadeLots(2)
  eq(focusName(), JADE)
  eq(post.__text, "Post all 3"); eq(P.all.__shown, true); eq(P.all.i, 2, "all by default"); eq(post.__w, 183, "Post beside the toggle")
  eq(post.tooltipText, "Posts all 3 copies for 8 h at 6g 67s each, 20g 01s in all. AH action: 1 post of 3 auctions.")
  eq(plain(P.dep.__text), "Deposit " .. tb(1948 * 3) .. " for all 3")
  eq(plain(P.make.__text), plain(QF.ui.signed(37417 + 2 * (math.floor(66700 * 0.95) - 30000))), "You make: each copy over its own cost")
  ok(plain(P.why.__text):find(" 3 copies: 20g 01s in all.", 1, true), "the reason's total: " .. plain(P.why.__text))
  eq(status(), "3 auctions for 8 h, 20g 01s in all. Then the next item comes up.")
  W.money = 1948 * 2 -- two deposits' worth: not enough for all 3
  bags()
  eq(post.__text, "Not enough gold"); eq(post.tooltipText, "Not enough gold for the " .. tb(1948 * 3) .. " deposit")
  W.money = 10 ^ 9
  bags()
  local n0, logged = count("C_AuctionHouse.PostItem"), #QF.db.log
  W.manual = true
  click(post); click(post) -- a double-click
  eq(count("C_AuctionHouse.PostItem") - n0, 1, "one PostItem")
  local c = lastCall("C_AuctionHouse.PostItem")
  eq(c.args[1].slotIndex, 1); eq(c.args[3], 3, "quantity 3"); eq(c.args[5], 66700, "the unit buyout")
  eq(tileTexts(), "Posting|Posting|Posting|7g 57s|36g 82s|6-7 >", "every copy posting")
  eq(post.__text, "Posting...")
  local sp = W.posts[#W.posts]
  serve(sp) -- the three copies leave, three CREATEDs, then the bag update
  local p = postsLogged(logged)
  eq(#p, 3, "3 posts")
  for k = 1, 3 do
    eq(p[k].name, JADE); eq(p[k].amt, 66700, "the unit price"); eq(p[k].dep, 1948, "one copy's deposit"); eq(p[k].qty, 1)
    eq(p[k].id, sp.ids[k], "its own auction")
  end
  for _, g in ipairs({ SIX[1].guid, c2.guid, c3.guid }) do ok(S.posted[g], "each copy booked by its GUID") end
  local l1, l2, l3 = S.posted[SIX[1].guid].lot, S.posted[c2.guid].lot, S.posted[c3.guid].lot
  ok(l1 and l2 and l3 and l1 ~= l2 and l2 ~= l3 and l1 ~= l3, "each copy's record has its own lot")
  eq(tileTexts(), "8 h|8 h|8 h|7g 57s|36g 82s|6-7 >", "each tile in its own place")
  eq(focusName(), CROWN, "after the last copy, the next item"); eq(status(), "Posted 3 × " .. JADE .. " at 6g 67s each.")
  local lots = 0
  for _, lot in ipairs(QF.ledger().byName[JADE].open) do if lot.posted then lots = lots + 1 end end
  eq(lots, 3, "three lots posted, one per copy"); eq(S.pend, nil)
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("209: each copy by its GUID, never by the count of CREATEDs; held until the last; the 1 / all toggle; Confirm passes N", function()
  local c2, c3 = copyOf(1), copyOf(1)
  reset({ [2] = c2, [3] = c3 })
  W.manual = true
  W.postCount = 2 -- Blizzard counts 2 of our 3 copies: something differs, so one at a time (21.4)
  bags()
  eq(post.__text, "Post · 6g 67s"); eq(P.all.__shown, false)
  W.postCount = nil
  bags()
  eq(post.__text, "Post all 3")
  click(post)
  eq(lastCall("C_AuctionHouse.PostItem").args[3], 3, "quantity 3")
  local logged = #QF.db.log
  W.bags[0][3] = nil -- the third copy leaves first
  fire("AUCTION_HOUSE_AUCTION_CREATED", 81001)
  eq(#postsLogged(logged), 1); ok(S.posted[c3.guid], "the copy that left is booked"); eq(S.posted[SIX[1].guid], nil, "not the first in order")
  eq(post.__text, "Posting...", "held until the last copy"); eq(focusName(), JADE)
  W.bags[0][1], W.bags[0][2] = nil, nil
  fire("AUCTION_HOUSE_AUCTION_CREATED", 81002); fire("AUCTION_HOUSE_AUCTION_CREATED", 81005)
  bags()
  eq(#postsLogged(logged), 3); ok(S.posted[SIX[1].guid] and S.posted[c2.guid], "each copy by its GUID")
  eq(focusName(), CROWN, "after the last copy, the next item"); eq(S.pend, nil)
  -- both CREATEDs before the bag update: nothing booked until the copies are seen gone, then each by its GUID with
  -- its own auction, and the advance never lands on a copy just booked
  reset({ [2] = copyOf(1) })
  W.manual = true
  logged = #QF.db.log
  click(post)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 81003); fire("AUCTION_HOUSE_AUCTION_CREATED", 81004)
  eq(#postsLogged(logged), 0, "no copy gone yet: nothing logged"); eq(focusName(), JADE); eq(post.__text, "Posting...")
  eq(tileTexts():match("^[^|]+|[^|]+"), "Posting|Posting")
  W.bags[0][1], W.bags[0][2] = nil, nil
  bags()
  local p = postsLogged(logged)
  eq(#p, 2); eq(p[1].id, 81003); eq(p[2].id, 81004); eq(p[2].name, JADE)
  eq(focusName(), REV, "past both copies"); eq(tileTexts(), "8 h|8 h|4g 56s|7g 57s|36g 82s|9g 98s")
  -- the toggle's 1
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  click(P.all.parts[1])
  eq(P.all.i, 1); eq(post.__text, "Post · 6g 67s"); eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.")
  eq(plain(P.dep.__text), "Deposit " .. tb(1948) .. ", back if sold")
  click(post)
  eq(lastCall("C_AuctionHouse.PostItem").args[3], 1, "1: quantity 1")
  advance(0.2)
  advance(1)
  eq(focusName(), JADE, "the next copy comes up"); eq(post.__text, "Post all 2", "all again for it: per item")
  -- Confirm
  reset({ [2] = copyOf(1) })
  W.manual = true
  click(post); fire("AUCTION_HOUSE_POST_WARNING")
  click(page.confirm)
  eq(lastCall("C_AuctionHouse.ConfirmPostItem").args[3], 2, "Confirm post passes the same quantity")
  serve(W.posts[#W.posts])
  eq(focusName(), REV, "both booked, the advance")
end)

T("209: one CREATED for the whole post: one copy at once, the rest by GUID 60 s after the click, then the advance; a later CREATED is not ours", function()
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.oneCreated = true
  local logged = #QF.db.log
  click(post)
  advance(0.2)
  eq(#postsLogged(logged), 1, "one at its CREATED"); eq(post.__text, "Posting..."); eq(focusName(), JADE)
  eq(tileTexts(), "8 h|Posting|Posting|7g 57s|36g 82s|9g 98s")
  advance(59)
  eq(#postsLogged(logged), 1, "still waiting for more CREATEDs at 59.2 s"); eq(post.__text, "Posting..."); eq(post.post, nil)
  eq(tileTexts(), "8 h|Posting|Posting|7g 57s|36g 82s|9g 98s", "never an item again while it waits")
  advance(0.8)
  local p = postsLogged(logged)
  eq(#p, 3, "the other two booked by GUID 60 s after the click"); eq(p[2].id, nil); eq(p[3].name, JADE); eq(p[3].dep, 1948)
  eq(tileTexts(), "8 h|8 h|8 h|7g 57s|36g 82s|9g 98s"); eq(focusName(), CROWN, "then the advance")
  eq(status(), "Posted 3 × " .. JADE .. " at 6g 67s each.")
  eq(S.trace.created, 1, "/qf stats: 1 CREATED"); eq(S.trace.qty, 3)
  local said = #W.printed
  slash("stats")
  local line
  for i = said + 1, #W.printed do if W.printed[i]:find("last Sell post", 1, true) then line = W.printed[i] end end
  ok(line and line:find(" · 1 CREATED for 3 auctions", 1, true), tostring(line))
  local n = #QF.db.log
  advance(10)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 82001) -- a stack posted in Blizzard's own Sell tab
  eq(#QF.db.log, n + 1, "not ours: logged unfilled, never taken for a copy of the post"); eq(QF.db.log[#QF.db.log].name, nil)
  eq(S.trace.created, 2, "/qf stats counts every CREATED since the click, ours or not")
  -- one CREATED, and a copy still in the bags at the settle: only the two that left are booked
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.manual = true
  logged = #QF.db.log
  click(post)
  W.bags[0][1], W.bags[0][2] = nil, nil
  fire("AUCTION_HOUSE_AUCTION_CREATED", 83001); fire("BAG_UPDATE_DELAYED")
  advance(60)
  eq(#postsLogged(logged), 2, "the copy still in the bags is not booked"); eq(S.posted[W.bags[0][3].guid], nil)
  -- one CREATED per auction, 6 s apart (slow): Post held through them, each copy booked by its own, nothing twice
  for _, together in ipairs({ false, true }) do
    reset({ [2] = copyOf(1), [3] = copyOf(1) })
    W.manual = true
    logged = #QF.db.log
    click(post)
    if together then W.bags[0][1], W.bags[0][2], W.bags[0][3] = nil, nil, nil else W.bags[0][1] = nil end
    fire("AUCTION_HOUSE_AUCTION_CREATED", 83101); bags()
    advance(6)
    eq(S.pend ~= nil, true, "still pending at 6 s"); eq(post.__text, "Posting..."); eq(post.post, nil)
    eq(tileTexts():match("^[^|]+|[^|]+|[^|]+"), "8 h|Posting|Posting", "the copies still posting, never Post all 2")
    if not together then W.bags[0][2] = nil end
    fire("AUCTION_HOUSE_AUCTION_CREATED", 83102); bags()
    advance(6)
    if not together then W.bags[0][3] = nil end
    fire("AUCTION_HOUSE_AUCTION_CREATED", 83103); bags()
    advance(60)
    local q = postsLogged(logged)
    eq(#q, 3, "3 auctions, 3 posts (together: " .. tostring(together) .. ")")
    for k = 1, 3 do eq(q[k].name, JADE, "ours, none unfilled"); eq(q[k].id, 83100 + k, "its own auction") end
    eq(focusName(), CROWN); eq(S.pend, nil)
  end
  -- an error releases every copy not booked, each its own post of 1
  reset({ [2] = copyOf(1) })
  W.manual = true
  click(post)
  fire("UI_ERROR_MESSAGE", 1, "Item not found")
  eq(#S.late, 2, "two late posts of 1"); eq(S.late[1].qty, 1); eq(S.late[2].guid, W.bags[0][2].guid)
end)

T("209: a Post all's CREATEDs after its release: each copy booked once, no late post left, the next post is its own", function()
  -- one CREATED for the whole post, 61 s after the click: held 60 s, then released; one copy at the late CREATED, the
  -- others when its late posts end, 60 s after the release
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.oneCreated, W.cdelay = true, 61
  local logged = #QF.db.log
  click(post)
  advance(5)
  eq(#S.late, 0, "a post of several: still held at 5 s"); eq(post.__text, "Posting...")
  advance(55)
  eq(#S.late, 3, "released at 60 s: three late posts of 1"); eq(status(), "No answer from the server: check Your auctions.")
  advance(1)
  eq(#postsLogged(logged), 1, "the late CREATED books one copy"); eq(#S.late, 2, "the other two wait for more CREATEDs")
  advance(58)
  eq(#postsLogged(logged), 1, "still waiting 1 s before the late posts end")
  advance(1)
  local p = postsLogged(logged)
  eq(#p, 3, "the other two booked by GUID when the late posts end")
  for k = 1, 3 do eq(p[k].name, JADE); eq(p[k].dep, 1948) end
  eq(#S.late, 0, "no late post left to take a later CREATED"); eq(focusName(), CROWN)
  eq(status(), "Posted 3 × " .. JADE .. " at 6g 67s each."); eq(tileTexts(), "8 h|8 h|8 h|7g 57s|36g 82s|9g 98s")
  W.oneCreated, W.cdelay = nil, nil
  advance(1)
  click(post)
  advance(0.2)
  p = postsLogged(logged)
  eq(#p, 4); eq(p[4].name, CROWN, "the next post's CREATED books that post"); eq(S.pend, nil)
  -- one CREATED per auction, all after the release: each books its own copy, with its own auction
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.cdelay = 61
  logged = #QF.db.log
  click(post)
  advance(60)
  eq(#S.late, 3)
  advance(1)
  local sp = W.posts[#W.posts]
  advance(5)
  p = postsLogged(logged)
  eq(#p, 3)
  for k = 1, 3 do eq(p[k].name, JADE); eq(p[k].id, sp.ids[k], "its own auction") end
  eq(#S.late, 0); eq(focusName(), CROWN)
  -- the next Post clicked before its late posts end: the other copies are booked at that click, so its CREATED is its own
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.oneCreated, W.cdelay = true, 61
  logged = #QF.db.log
  click(post)
  advance(60); advance(1)
  eq(#postsLogged(logged), 1); eq(#S.late, 2)
  W.oneCreated, W.cdelay = nil, nil
  focus(CROWN)
  click(post)
  eq(#postsLogged(logged), 3, "the click books the other two"); eq(#S.late, 0)
  advance(0.2)
  p = postsLogged(logged)
  eq(#p, 4); eq(p[4].name, CROWN, "the Crown's CREATED books the Crown"); eq(S.pend, nil)
  advance(60)
  eq(#postsLogged(logged), 4, "nothing booked twice")
  -- a copy still in the bags when they settle is not booked, and its late post goes too
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.manual = true
  logged = #QF.db.log
  local c3 = W.bags[0][3]
  click(post)
  advance(60)
  W.bags[0][1], W.bags[0][2] = nil, nil
  fire("AUCTION_HOUSE_AUCTION_CREATED", 87001)
  advance(60)
  eq(#postsLogged(logged), 2, "the two that left"); eq(S.posted[c3.guid], nil); eq(#S.late, 0)
  -- two released posts of several: a late copy of the second booked settles the first at once
  reset({ [2] = copyOf(1), [3] = copyOf(1), [7] = copyOf(4) })
  W.manual = true
  logged = #QF.db.log
  click(post)
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong")
  focus(CROWN)
  eq(post.__text, "Post all 2")
  click(post)
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong")
  eq(#S.late, 5)
  W.bags[0][1], W.bags[0][2] = nil, nil -- two of the three Jade copies were taken, one CREATED each
  fire("AUCTION_HOUSE_AUCTION_CREATED", 87101); fire("AUCTION_HOUSE_AUCTION_CREATED", 87102)
  W.bags[0][4], W.bags[0][7] = nil, nil
  fire("AUCTION_HOUSE_AUCTION_CREATED", 87103)
  eq(#S.late, 1, "only the second post's other copy waits")
  advance(60)
  p = postsLogged(logged)
  eq(#p, 4); eq(p[1].name, JADE); eq(p[2].name, JADE); eq(p[3].name, CROWN); eq(p[4].name, CROWN); eq(#S.late, 0)
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("209: once a copy is booked, an error or the AH closing never releases the post: the settle or the CREATEDs book the rest", function()
  local function gone() W.bags[0][1], W.bags[0][2], W.bags[0][3] = nil, nil, nil end
  -- one CREATED for the post, then any error: the copies that left are booked 60 s after the click, never late posts
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.manual = true
  local logged = #QF.db.log
  click(post)
  gone()
  fire("AUCTION_HOUSE_AUCTION_CREATED", 85001)
  fire("UI_ERROR_MESSAGE", 1, "You can't do that yet")
  eq(#S.late, 0, "not released"); eq(post.__text, "Posting..."); eq(status(), "Waiting for the server to confirm. Nothing else posts meanwhile.")
  advance(60)
  eq(#postsLogged(logged), 3, "all three booked"); eq(focusName(), CROWN); eq(#S.late, 0); eq(S.pend, nil)
  -- one CREATED per auction with an error between: each later CREATED books its copy, with its own auction
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.manual = true
  logged = #QF.db.log
  click(post)
  gone()
  fire("AUCTION_HOUSE_AUCTION_CREATED", 85101)
  fire("UI_ERROR_MESSAGE", 1, "You can't do that yet")
  fire("AUCTION_HOUSE_AUCTION_CREATED", 85102); fire("AUCTION_HOUSE_AUCTION_CREATED", 85103)
  local p = postsLogged(logged)
  eq(#p, 3)
  for k = 1, 3 do eq(p[k].id, 85100 + k); eq(p[k].name, JADE, "ours, not unfilled") end
  eq(focusName(), CROWN); eq(#S.late, 0)
  -- the AH closing after the first CREATED: the settle still books the copies that left
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.manual = true
  logged = #QF.db.log
  click(post)
  gone()
  fire("AUCTION_HOUSE_AUCTION_CREATED", 85201)
  fire("AUCTION_HOUSE_CLOSED")
  advance(60)
  eq(#postsLogged(logged), 3, "booked with the AH closed"); eq(#S.late, 0); eq(S.pend, nil)
  fire("AUCTION_HOUSE_SHOW")
end)

T("208 with 209: nothing comes into view while a post is out (a posting copy, another item); the item in view when it resolves does", function()
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  autoOn()
  W.manual = true
  click(post)
  eq(lastCall("C_AuctionHouse.PostItem").args[3], 3)
  local g2 = W.bags[0][2].guid
  sendsOnly("a tile of a copy that is posting", function() click(Q.tiles[2]) end, 0)
  eq(S.focus, g2, "that copy in view"); eq(post.__text, "Posting...")
  sendsOnly("back to the first copy", function() click(Q.tiles[1]) end, 0)
  sendsOnly("the last CREATED: the next item's one search", function()
    W.bags[0][1], W.bags[0][2], W.bags[0][3] = nil, nil, nil
    fire("AUCTION_HOUSE_AUCTION_CREATED", 86001); fire("AUCTION_HOUSE_AUCTION_CREATED", 86002)
    fire("AUCTION_HOUSE_AUCTION_CREATED", 86003)
  end, 1)
  eq(focusName(), CROWN); eq(maxLevel(), 61, "for the item now in view")
  -- another item brought into view while the post is out: nothing comes into view until the post resolves
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  autoOn()
  W.manual = true
  click(post)
  sendsOnly("another item while the post is out", function() click(tileNamed(CROWN)) end, 0)
  eq(post.__text, "Waiting for the last post")
  sendsOnly("the post resolves: the item in view is the arrival, one search", function()
    W.bags[0][1], W.bags[0][2], W.bags[0][3] = nil, nil, nil
    fire("AUCTION_HOUSE_AUCTION_CREATED", 86101); fire("AUCTION_HOUSE_AUCTION_CREATED", 86102)
    fire("AUCTION_HOUSE_AUCTION_CREATED", 86103)
  end, 1)
  eq(focusName(), CROWN, "the focus stays where it was put"); eq(maxLevel(), 61); eq(post.__text, "Checking...")
  -- a released post whose item has left stays a "Posting" placeholder: bringing it into view sends nothing
  reset()
  autoOn()
  W.manual = true
  local g = S.focus
  click(post)
  W.bags[0][1] = nil -- the call took it
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong")
  bags()
  eq(tileTexts():match("^[^|]+"), "Posting")
  sendsOnly("another tile", function() click(Q.tiles[2]) end, 1)
  sendsOnly("the placeholder's tile", function() click(Q.tiles[1]) end, 0)
  eq(S.focus, g, "the placeholder in view")
  -- a post of 1 out: nothing comes into view either; the item in view when its CREATED comes does
  reset()
  autoOn()
  W.manual = true
  click(post)
  eq(lastCall("C_AuctionHouse.PostItem").args[3], 1)
  sendsOnly("another item while a post of 1 is out", function() click(tileNamed(CROWN)) end, 0)
  eq(post.__text, "Waiting for the last post")
  sendsOnly("its CREATED: the item in view comes into view", function()
    W.bags[0][1] = nil
    fire("AUCTION_HOUSE_AUCTION_CREATED", 86201)
  end, 1)
  eq(focusName(), CROWN); eq(maxLevel(), 61); eq(post.__text, "Checking...")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("208: the last-scan words go when a later answer for that item comes (Check this item now on goods)", function()
  reset({ [7] = JUNK })
  autoOn()
  QF.showSell("Junk Armor")
  advance(5)
  eq(status(), "No fresh answer: the prices are from your last scan.")
  advance(56) -- past its 60 s, so the button's search is the only one
  click(H.check)
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.", "the answer, not the scan's words")
  eq(next(S.auto), nil)
  -- its answer with another item in view: the click's search was sent, so coming back shows no scan's words
  advance(61)
  QF.showSell(GAUNT); QF.showSell("Junk Armor"); advance(5)
  eq(status(), "No fresh answer: the prices are from your last scan.")
  QF.showSell(GAUNT); QF.showSell("Junk Armor")
  eq(status(), "No fresh answer: the prices are from your last scan.", "back under 60 s")
  sendsOnly("Check this item now", function() click(H.check) end, 1)
  QF.showSell(GAUNT)
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  sendsOnly("back", function() QF.showSell("Junk Armor") end, 0)
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("209: a Post all retried after an error: the retry books each copy once; no late post is left", function()
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.manual = true
  local logged = #QF.db.log
  click(post)
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong")
  eq(#S.late, 3, "three late posts of 1")
  advance(1)
  typePrice("7", "00", "00")
  advance(1)
  eq(post.__text, "Post all 3")
  click(post)
  eq(lastCall("C_AuctionHouse.PostItem").args[3], 3)
  W.bags[0][1], W.bags[0][2], W.bags[0][3] = nil, nil, nil
  fire("AUCTION_HOUSE_AUCTION_CREATED", 84001)
  eq(#S.late, 0, "its first CREATED drops the failed post of every copy")
  fire("AUCTION_HOUSE_AUCTION_CREATED", 84002); fire("AUCTION_HOUSE_AUCTION_CREATED", 84003); fire("BAG_UPDATE_DELAYED")
  advance(6)
  local p = postsLogged(logged)
  eq(#p, 3, "three copies, three posts"); eq(#S.late, 0)
  for k = 1, 3 do eq(p[k].amt, 70000, "at the retry's price") end
end)

T("209: at most one unresolved post: a late copy of a released Post all never resolves a later post of its first copy", function()
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.manual = true
  local logged = #QF.db.log
  click(post)
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong")
  eq(#S.late, 3, "released: three late posts of 1")
  W.bags[0][3] = nil -- the third copy leaves the bags another way
  bags()
  advance(55)
  click(P.all.parts[1])
  advance(1)
  eq(post.__text, "Post · 6g 67s")
  local n0 = count("C_AuctionHouse.PostItem")
  click(post) -- 56 s after the release
  local q = S.pend
  ok(q and q.guid == SIX[1].guid and q.qty == 1, "the first copy's post of 1 pending")
  fire("AUCTION_HOUSE_AUCTION_CREATED", 99001) -- the third copy's CREATED: a late copy of the released post
  eq(S.pend, q, "the first copy's post is still the unresolved one"); eq(S.focus, SIX[1].guid, "its copy in view, not booked: no advance")
  advance(1)
  eq(post.post, nil); eq(post.__text, "Posting...")
  click(post)
  eq(count("C_AuctionHouse.PostItem") - n0, 1, "no second PostItem while it is out")
  W.bags[0][1] = nil -- the pending post took the first copy; its CREATED comes after the released post's late posts end
  bags()
  advance(3)
  eq(#postsLogged(logged), 1, "the late settle leaves the pending post's copy to its CREATED"); eq(S.pend, q)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 99002) -- the first copy's own
  eq(S.pend, nil)
  local p = postsLogged(logged)
  eq(#p, 2); eq(p[1].id, 99001); eq(p[2].id, 99002)
  advance(60)
  eq(#postsLogged(logged), 2, "the second copy, still in the bags, never booked"); eq(#S.late, 0)
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("9.6 with 208: once the item's own search had no answer, its post's outcome still shows (failed, no answer, it moved)", function()
  local function stale() -- the Gauntlets in view, their search with no answer
    reset()
    autoOn()
    click(tileNamed(GAUNT))
    advance(5)
    eq(status(), "No fresh answer: the prices are from your last scan.")
    advance(1)
    W.manual = true
  end
  stale()
  W.errDuring = "AUCTION_HOUSE_POST_ERROR" -- refused during the call itself (PostClick's words)
  click(post)
  W.errDuring = nil
  eq(S.pend, nil); eq(status(), "The post failed: see Blizzard's message.")
  stale()
  click(post)
  fire("UI_ERROR_MESSAGE", 1, "Item not found") -- after the call (the release's words)
  eq(status(), "The post failed: see Blizzard's message.")
  click(tileNamed(REV)) -- another item, its own search, no answer: its scan's words, not the Gauntlets' failure
  advance(5)
  eq(status(), "No fresh answer: the prices are from your last scan.")
  stale()
  click(post)
  advance(5)
  eq(status(), "No answer from the server: check Your auctions."); ok(post.post, "Post again")
  stale()
  local it = W.bags[0][2]
  W.bags[0][2], W.bags[0][9] = nil, it -- moved, no bag update yet
  click(post)
  eq(status(), "It moved in your bags: click Post again.")
  stale()
  click(post)
  fire("AUCTION_HOUSE_POST_WARNING")
  advance(60)
  eq(status(), "Not confirmed: post it again to list it.")
  stale() -- posted: the next item's own search with no answer shows its scan's words, not the Posted line
  W.manual = nil
  click(post)
  advance(0.2)
  ok(focusName() ~= GAUNT, "the next item")
  advance(5)
  eq(status(), "No fresh answer: the prices are from your last scan.")
end)

T("208: an answer of another kind, or another item's, never ends a wait (21.2)", function()
  reset()
  autoOn()
  click(tileNamed(GAUNT))
  advance(1)
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = SIX[2].id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  eq(post.post, nil, "an item search answer for this item: still waiting for its browse"); eq(post.__text, "Checking...")
  eq(status(), "Checking nearby... Post unlocks with the answer, within seconds.")
  W.browse = {}
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  advance(1)
  ok(post.post, "its own answer ends it")
  reset() -- the Gauntlets' browse answered with the chestplate in view, its search waiting for the throttle
  autoOn()
  click(tileNamed(GAUNT))
  W.ready = false
  click(tileNamed(REV))
  W.browse = {}
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  advance(1)
  eq(post.post, nil, "another item's answer: the chestplate still waits"); eq(post.__text, "Checking...")
  W.ready = true
  sendsOnly("ready: the chestplate's one search", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 1)
  eq(maxLevel(), 59)
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("219: an item back in view while its own search is still out gets its wait back (Your auctions, the Snipe tab, another tile)", function()
  local function back(label, away) -- the Gauntlets' browse out, past the focus hold; away and back; then its answer
    reset()
    autoOn()
    click(tileNamed(GAUNT))
    advance(1.25)
    eq(post.__text, "Checking...")
    sendsOnly(label, away, 0)
    eq(post.post, nil, label .. ": Post not armed while its search is out"); eq(post.__text, "Checking...")
    eq(status(), "Checking nearby... Post unlocks with the answer, within seconds.")
    W.ready = true
    W.browse = {}
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    eq(plain(B.cap.__text), "Live, just now", label .. ": its answer taken")
    eq(post.post, nil, label .. ": the answer moved the price, so 1 s (9.3)"); eq(post.__text, "Ready in 1 s")
    advance(1)
    ok(post.post, label .. ": then Post"); eq(post.post.buyout, 59700)
    eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.")
  end
  back("Your auctions and back", function() click(top.view.parts[2]); click(top.view.parts[1]) end)
  back("the Snipe tab and back", function() click(tab("Snipe")); click(tab("Sell")) end)
  back("another tile (its search waiting for the throttle) and back", function()
    W.ready = false
    click(tileNamed(REV)); advance(0.25); click(tileNamed(GAUNT))
  end)
  sendsOnly("THROTTLED_SYSTEM_READY: the chestplate's wait went with it", function() fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end, 0)
  -- the 5 s still runs from the send: back 3 s after it, still waiting at 4.75 s, the last-scan words at 5 s
  reset()
  autoOn()
  click(tileNamed(GAUNT))
  advance(2)
  click(top.view.parts[2]); advance(1); click(top.view.parts[1])
  advance(1.75)
  eq(post.post, nil, "4.75 s after the send"); eq(post.__text, "Checking...")
  advance(0.25)
  ok(post.post, "5 s after the send: Post unlocks"); eq(status(), "No fresh answer: the prices are from your last scan.")
  -- Levels changed while away: another check (its own key), so one new search and its own 5 s; the first one's end
  -- changes nothing
  reset()
  autoOn()
  click(tileNamed(GAUNT))
  click(tileNamed(REV)); click(B.minus)
  advance(1)
  sendsOnly("back at +-9", function() click(tileNamed(GAUNT)) end, 1)
  eq(maxLevel(), 64)
  advance(4.5)
  eq(post.post, nil, "5.5 s after the first send, 4.5 s after its own"); eq(post.__text, "Checking...")
  advance(0.5)
  ok(post.post, "5 s after its own send"); eq(status(), "No fresh answer: the prices are from your last scan.")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("219: an item back in view under 60 s after its own search had no answer: the last-scan words again, nothing sent", function()
  reset()
  autoOn()
  click(tileNamed(GAUNT))
  advance(2)
  click(tab("Snipe"))
  advance(10) -- its 5 s ends while the page is hidden
  sendsOnly("the Sell tab again", function() click(tab("Sell")) end, 0)
  eq(status(), "No fresh answer: the prices are from your last scan.")
  advance(1)
  ok(post.post, "Post unlocked")
  reset() -- its 5 s ends while another item is in view
  autoOn()
  click(tileNamed(GAUNT))
  advance(0.5)
  click(tileNamed(REV))
  advance(5)
  sendsOnly("back to it", function() click(tileNamed(GAUNT)) end, 0)
  eq(status(), "No fresh answer: the prices are from your last scan.")
  local n = 0
  for _ in pairs(S.auto) do n = n + 1 end
  eq(n, 1, "only the item in view's state is kept")
  sendsOnly("Your auctions and back", function() click(top.view.parts[2]); click(top.view.parts[1]) end, 0)
  eq(status(), "No fresh answer: the prices are from your last scan.")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("219: the last item posted after its own search had no answer shows its Posted line, never the last-scan words (21.3)", function()
  reset()
  for k = 2, 6 do W.bags[0][k] = nil end
  bags()
  autoOn()
  click(tab("Snipe")); click(tab("Sell")) -- Jade comes into view: its one search, no answer
  advance(5); advance(1)
  eq(status(), "No fresh answer: the prices are from your last scan.")
  click(post)
  advance(0.2); advance(1)
  eq(focusName(), JADE, "nothing left to advance to"); eq(post.__text, "Posted 8 h")
  eq(status(), "Posted " .. JADE .. " for 8 h at 6g 67s.")
  reset({ [2] = copyOf(1) }) -- the same with a Post all of the last two copies
  for k = 3, 6 do W.bags[0][k] = nil end
  bags()
  autoOn()
  click(tab("Snipe")); click(tab("Sell"))
  advance(5); advance(1)
  eq(post.__text, "Post all 2")
  click(post)
  advance(0.2); advance(1)
  eq(post.__text, "Posted 8 h"); eq(status(), "Posted 2 × " .. JADE .. " at 6g 67s each.")
end)

T("219: a Post all books a copy only once it has left the bags: a CREATED that comes first waits; a copy still there is never posted", function()
  -- one CREATED per auction, both before the bag update; the server took copies 1 and 3, then an error
  local c2, c3 = copyOf(1), copyOf(1)
  reset({ [2] = c2, [3] = c3 })
  W.manual = true
  local logged = #QF.db.log
  click(post)
  eq(lastCall("C_AuctionHouse.PostItem").args[3], 3)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 91001); fire("AUCTION_HOUSE_AUCTION_CREATED", 91002)
  eq(#postsLogged(logged), 0, "no copy gone yet: nothing booked"); eq(tileTexts():match("^[^|]+|[^|]+|[^|]+"), "Posting|Posting|Posting")
  W.bags[0][1], W.bags[0][3] = nil, nil
  fire("UI_ERROR_MESSAGE", 1, "Internal auction error")
  eq(#S.late, 0, "a CREATED came: never released"); eq(post.__text, "Posting...")
  bags()
  local p = postsLogged(logged)
  eq(#p, 2, "the two that left, each with its auction"); eq(p[1].id, 91001); eq(p[2].id, 91002); eq(p[2].name, JADE)
  ok(S.posted[SIX[1].guid] and S.posted[c3.guid], "copies 1 and 3, by GUID"); eq(S.posted[c2.guid], nil)
  eq(post.__text, "Posting...", "held to its 60 s")
  advance(61)
  eq(#postsLogged(logged), 2, "2 auctions, 2 posts"); eq(S.pend, nil); eq(S.posted[c2.guid], nil, "copy 2 never booked")
  eq(tileTexts(), "8 h|6g 67s|8 h|7g 57s|36g 82s|9g 98s", "copy 2 an item again")
  eq(S.focus, c2.guid, "the advance: the next item not posted")
  advance(1)
  eq(post.__text, "Post · 6g 67s", "postable again"); ok(post.post); eq(status(), "Posted 2 × " .. JADE .. " at 6g 67s each.")
  -- one CREATED for the post, before the bag update; the server took copies 2 and 3
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.manual = true
  logged = #QF.db.log
  click(post)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 92001)
  W.bags[0][2], W.bags[0][3] = nil, nil
  bags()
  p = postsLogged(logged)
  eq(#p, 1); eq(p[1].id, 92001, "the first copy seen gone takes it")
  advance(61)
  p = postsLogged(logged)
  eq(#p, 2, "2 auctions, 2 posts"); eq(p[2].id, nil, "the other copy that left, at the 60 s"); eq(S.posted[SIX[1].guid], nil, "copy 1 never booked")
  eq(tileTexts(), "6g 67s|8 h|8 h|7g 57s|36g 82s|9g 98s"); eq(S.focus, SIX[1].guid, "no copy it booked in view: no advance")
  eq(post.__text, "Post · 6g 67s", "copy 1 postable again"); ok(post.post)
  -- a CREATED and no copy ever seen gone: at the 60 s the ID is logged unfilled (not ours) and the copies released
  reset({ [2] = copyOf(1) })
  W.manual = true
  logged = #QF.db.log
  click(post)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 93001)
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong")
  ok(S.pend, "not released by the error")
  advance(60)
  p = postsLogged(logged)
  eq(#p, 1); eq(p[1].id, 93001); eq(p[1].name, nil, "unfilled: Data.lua fills it from the owned auctions")
  eq(S.pend, nil); eq(#S.late, 2, "released"); eq(status(), "No answer from the server: check Your auctions.")
  eq(tileTexts():match("^[^|]+|[^|]+"), "6g 67s|6g 67s", "both items again")
  -- the CREATED first, the copies gone and no bag update seen before the 60 s: the ID goes to the first copy gone
  reset({ [2] = copyOf(1) })
  W.manual = true
  logged = #QF.db.log
  click(post)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 94001)
  W.bags[0][1], W.bags[0][2] = nil, nil
  advance(60)
  p = postsLogged(logged)
  eq(#p, 2); eq(p[1].id, 94001); eq(p[1].name, JADE); eq(p[2].id, nil); eq(p[2].name, JADE); eq(S.pend, nil)
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("209: Confirm post's Post all with one CREATED for the post: held 60 s from the confirm, then every copy that left is booked", function()
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.manual = true
  local logged = #QF.db.log
  click(post); fire("AUCTION_HOUSE_POST_WARNING")
  advance(3)
  click(page.confirm)
  eq(lastCall("C_AuctionHouse.ConfirmPostItem").args[3], 3)
  W.bags[0][1], W.bags[0][2], W.bags[0][3] = nil, nil, nil
  fire("AUCTION_HOUSE_AUCTION_CREATED", 95001); bags()
  advance(10)
  ok(S.pend, "a post of several: not released at 5 s"); eq(post.__text, "Posting..."); eq(#postsLogged(logged), 1)
  advance(49.75)
  eq(#postsLogged(logged), 1, "59.75 s after the confirm: still waiting"); eq(post.__text, "Posting...")
  advance(0.25)
  eq(#postsLogged(logged), 3, "60 s after the confirm: the other two booked"); eq(S.pend, nil); eq(focusName(), CROWN)
  eq(status(), "Posted 3 × " .. JADE .. " at 6g 67s each.")
end)

T("209: quantity 1 when GetAvailablePostCount is missing or is not exactly our count, and for a copy with another suffix", function()
  reset({ [2] = copyOf(1), [7] = bagItem(14920, "of the Knight") })
  eq(post.__text, "Post all 2")
  local f = G.C_AuctionHouse.GetAvailablePostCount
  G.C_AuctionHouse.GetAvailablePostCount = nil
  bags()
  eq(post.__text, "Post · 6g 67s", "missing: 1"); eq(P.all.__shown, false); eq(post.__w, 240)
  G.C_AuctionHouse.GetAvailablePostCount = f
  -- 3: Blizzard counts the Knight copy too; 9: copies we did not count; either could take another item at this price
  for _, n in ipairs({ 1, 0, "x", 3, 9 }) do W.postCount = n; bags(); eq(post.__text, "Post · 6g 67s", "says " .. tostring(n)) end
  W.postCount = nil
  G.C_AuctionHouse.GetAvailablePostCount = nil
  bags()
  click(post)
  G.C_AuctionHouse.GetAvailablePostCount = f
  eq(lastCall("C_AuctionHouse.PostItem").args[3], 1, "missing: PostItem of 1")
  advance(0.2)
  advance(1)
  W.postCount = 3 -- Blizzard counts the other suffix too: never merged
  QF.showSell("Jade Legplates of the Knight")
  advance(1)
  ok(post.__text:find("^Post · "), "another suffix: its own Post of 1: " .. post.__text); eq(P.all.__shown, false)
  -- a copy in Blizzard's own Sell slot is never one of ours: Blizzard counts 3, we count 2, so 1
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  G.AuctionHouseFrame = { ItemSellFrame = { GetItem = function() return { bagID = 0, slotIndex = 3 } end } }
  bags()
  eq(post.__text, "Post · 6g 67s", "the copy in Blizzard's slot is not counted"); eq(P.all.__shown, false)
  G.AuctionHouseFrame = nil
  bags()
  eq(post.__text, "Post all 3", "taken out: all 3")
end)

T("on screen: each item's cards, You make, deposit, reason, groups and the first view's similar rows (15.2 through the glue)", function()
  reset()
  -- the price counts your suffix only (Sell spec 23.5): Quick is 1s under a listing with your suffix (or fair value)
  local want = {
    { "6g 67s", "5g 34s", "Fair · Solid", "5g 34s", "= Suggested", "+3g 74s", "Deposit 19s 48c, back if sold",
      'Your usual 6g 67s stands: it is under the top quarter (6g 99s 99c) of 4 similar listings. Only yours is listed with "of the Champion".', 5 },
    { "3g 99s", "3g 99s", "Fair · Solid", "4g 78s", "5g 97s", "+1g 93s", "Deposit 16s 93c, back if sold",
      "3 of this exact item are listed from 4g 00s, so it goes 1s under them.", 4 }, -- 214: this exact item
    { "4g 56s 99c", "4g 56s 99c", "Fair · Solid", "6g 35s", "7g 93s", "+74s 51c", "Deposit 23s 81c, back if sold",
      "1 of this exact item is listed at 4g 57s 99c, so it goes 1s under it.", 5 }, -- 214: at 72% of fair, still matched
    { "7g 57s 99c", "6g 54s", "Fair · Solid", "6g 54s", "8g 17s", "+5g 01s", "Deposit 20s 06c, back if sold",
      'Lofty Helm "of the Knight" is listed at 7g 58s 99c, so it goes 1s under it; your usual 8g 17s would sit above it.', 6 },
    { "36g 82s", "29g 46s", "Fair · Some", "29g 46s", "= Suggested", "+29g 80s", "Deposit 37s 61c, back if sold",
      'No similar listing counted, too few to compare: your usual 36g 82s. Only yours is listed with "of Holy Wrath".', 1 },
    { "9g 98s 99c", "No fair value", "Fair", "No fair value", "No fair value", "+3g 20s", "Deposit 28s 35c, back if sold",
      "No fair value yet (prices vary a lot at req. 55-61), so it is kept under 3 in 4 of the 3 similar listings in req. 55-61.", 4 },
  }
  for k, w in ipairs(want) do
    QF.showSell(NAMES[k])
    local c = P.cards
    eq(plain(c[1].price.__text), w[1], NAMES[k] .. " Suggested")
    if w[2] then eq(plain(c[2].price.__text), w[2], NAMES[k] .. " Quick") end
    eq(plain(c[3].label.__text), w[3]); eq(plain(c[3].price.__text), w[4], NAMES[k] .. " Fair")
    eq(plain(c[4].price.__text), w[5], NAMES[k] .. " Your usual")
    eq(plain(P.make.__text), w[6], NAMES[k] .. " You make"); eq(P.dep.__text, w[7], NAMES[k] .. " deposit")
    eq(plain(P.why.__text), w[8], NAMES[k] .. " reason")
    eq(P.why.__tc[1], k == 6 and 0xe8 / 255 or 0xe6 / 255, NAMES[k] .. " amber only without a fair value")
    eq(similarInView(), w[9], NAMES[k] .. " similar rows in the first view")
    eq(c[1].__enabled, true)
  end
  eq(P.cards[2].__enabled, false, "Hyperion: Quick off"); eq(P.cards[3].__enabled, false); eq(P.cards[4].__enabled, false)
  -- a card's price is exact (as Post shows it); over 94 px at 14 px it goes to 12 px, copper kept (217)
  local realW = M.GetStringWidth
  M.GetStringWidth = function(f) return realW(f) * 1.3 end
  QF.showSell(PAUL)
  M.GetStringWidth = realW
  eq(plain(P.cards[1].price.__text), "9g 98s 99c", "over 94 px: never truncated copper")
  eq(P.cards[1].price.__font, QF.ui.FONTS[12][2], "at 12 px")
  QF.showSell(PAUL)
  eq(plain(P.cards[1].price.__text), "9g 98s 99c"); eq(P.cards[1].price.__font, QF.ui.FONTS[14][2], "14 px when it fits")
  -- the group 3 headers of 15.2, as drawn: your suffix only (ledger 207), no other-suffix group
  local heads = {
    { "5 items · 4 cheaper", "36-56" }, { "4 items · 4 cheaper", "45-65" }, { "5 items · 2 cheaper", "39-59" },
    { "6 items · 1 cheaper", "41-61" }, { "1 item · 1 cheaper", "47-67" }, { "4 items · 4 cheaper", "48-68" },
  }
  for k, w in ipairs(heads) do
    QF.showSell(NAMES[k])
    eq(lineOf("g2"), nil, NAMES[k] .. ": no other-suffix group")
    eq(lineText(lineOf("g3")), "Similar items · " .. NB.bag[k].sfx .. " | " .. w[1] .. " | " .. w[2] .. " | Listed | Cheapest | Median",
      NAMES[k] .. " group 3")
    for _, l in ipairs(shownLines()) do
      ok(l.it.kind ~= "listing" or plain(l.fs[1].__text):find(NB.bag[k].sfx, 1, true), NAMES[k] .. ": a listing of another suffix")
    end
  end
  -- Jade's groups drawn
  QF.showSell(JADE)
  eq(B.view.parts[1].__text, "Nearby listings 10", "1 + 9, your suffix only")
  local L = shownLines()
  eq(lineText(L[1]), "This item · of the Champion | 1 listed · only yours | no other seller to undercut")
  eq(lineText(L[2]), "> | Your price · cheapest here | not listed yet | 6g 67s")
  eq(lineText(L[3]), JADE .. " | 2-12 h left | 6g 99s 99c | [Yours]")
  eq(lineText(L[4]), "Similar items · of the Champion | 5 items · 4 cheaper | 36-56 | Listed | Cheapest | Median")
  eq(lineText(L[5]), "Revenant Leggings | 47 (+1) | 2 | 6g 99s 99c | 6g 99s 99c", "exact money, as List at (217)")
  eq(L[5].tipText, 'Revenant Leggings · req. 47 · ilvl 52 · 2 listings with "of the Champion" at your last scan: 6g 99s 99c, '
    .. "6g 99s 99c · median 6g 99s 99c · counted in fair value")
  eq(lineText(L[8]), "Embossed Plate Leggings | 40 (-6) | 3 | 72s 75c | 6g 06s 06c")
  ok(L[8].tipText:find(': 72s 75c, 6g 06s 06c, 6g 87s 60c · median 6g 06s 06c · shown only$'), L[8].tipText)
  eq(#L, 10, "every row in view")
  eq(L[3].tipText, JADE .. " · 6g 99s 99c · 1 listing at this price · Long: 2 to 12 hours left at your last scan · your own listing, not counted")
  eq(L[3].badge.tipText, "Your own listing at your last scan: shown, never counted in the suggestion or fair value")
  ok(L[4].tipText:find('Only listings with "of the Champion" are shown and counted here, as the suggestion counts them; fair value adds other suffixes only as a fallback.', 1, true), L[4].tipText)
  eq(plain(B.cap.__text), "Last scan, 4 h ago"); eq(B.cap.__tc[1], 0xc2 / 255)
  eq(B.cap.tipText, "From your last full scan, 4 h ago: every listing with your suffix. Nothing was asked for to show this.")
  -- Gauntlets: group 1's four lines, the marker in place
  QF.showSell(GAUNT)
  L = shownLines()
  eq(lineText(L[1]), "This item · of the Champion | 4 listed | cheapest not yours 4g 00s")
  eq(lineText(L[2]), GAUNT .. " | 2-12 h left | 3g 98s 99c | [Yours]")
  eq(lineText(L[3]), "> | Your price · 1 cheaper above, yours | not listed yet | 3g 99s")
  eq(lineText(L[4]), GAUNT .. " ×2 | 30 min-2 h left | 4g 00s"); eq(lineText(L[5]), GAUNT .. " | 2-12 h left | 4g 00s")
  -- Templar Crown: your other posts' listings with your suffix carry Yours
  QF.showSell(CROWN)
  local yours = {}
  for _, l in ipairs(shownLines()) do if l.it.kind == "similar" and l.badge.__shown then yours[#yours + 1] = plain(l.fs[1].__text) end end
  eq(table.concat(yours, ", "), "Heroic Skullcap, Commander's Helm")
  -- Hyperion: none listed, the divider among the first rows, the rows below it dimmed
  QF.showSell(PAUL)
  L = shownLines()
  eq(lineText(L[1]), "This item · of the Knight | none listed")
  eq(lineText(L[2]), 'None listed with "of the Knight": yours would be the only one.')
  local div = lineOf("divider")
  eq(lineText(div), "Above the line: req. 55-61, counted in fair value and the suggestion. Below: shown only.")
  eq(div.top.__shown, true)
  eq(lineOf("similar", 1).__alpha, 1, "above the line"); eq(lineOf("similar", 2).__alpha, 0.88, "below it dimmed")
  -- Commander's Leggings at +-2: nothing with "of Holy Wrath" near, said plainly
  QF.showSell(LEGS)
  QF.db.opt.sellRange = 2
  QF.showSell(JADE); QF.showSell(LEGS)
  eq(lineText(lineOf("g3")), "Similar items · of Holy Wrath | none listed | 55-59 | Listed | Cheapest | Median")
  eq(lineText(lineOf("note")), 'Nothing with "of Holy Wrath" is listed within +-2 levels. Widen the levels or Check nearby now.')
  eq(lineOf("similar"), nil); eq(lineOf("divider"), nil)
  QF.db.opt.sellRange = 10
  -- an item without a suffix: the similar items' listings without one; the unnamed Forever items keep the plain label
  reset({ [7] = THOR })
  QF.showSell(THORIUM)
  ok(lineText(lineOf("g1")):find("^This item | "), lineText(lineOf("g1")))
  ok(lineText(lineOf("g3")):find("^Similar items · no suffix | "), lineText(lineOf("g3")))
  local labels = {}
  for _ = 1, 12 do -- scrolled through, a line at a time
    for _, l in ipairs(shownLines()) do if l.it.kind == "similar" then labels[#labels + 1] = plain(l.fs[1].__text) end end
    B.list.__scripts.OnMouseWheel(B.list, -1)
  end
  ok(table.concat(labels, "|"):find("Plate legs, req 54, item 250591", 1, true), table.concat(labels, "|"))
  ok(table.concat(labels, "|"):find("Imbued Plate Leggings", 1, true), "a cached item's own name")
  reset()
end)

T("Yours (7.2): Jade's own listing is Yours and out of L; a later scan without your post up marks nothing", function()
  reset()
  QF.showSell(JADE)
  eq(lineOf("listing").badge.__shown, true, "Yours")
  local function pricing() QF.showSell(GAUNT); QF.showSell(JADE); return plain(P.why.__text) end
  eq(pricing():match("of (%d+) similar listings"), "4", "your listing never counted (4 others with your suffix)")
  -- a scan at 04:13: Jade's post expired at 04:00, so the same listing is a stranger's now
  QF.db.snap.F.t = NB.now - 60
  QF.fairChanged()
  QF.ledger()
  bags()
  QF.showSell(GAUNT); QF.showSell(JADE)
  eq(lineOf("listing").badge.__shown, false, "not yours at the new scan")
  eq(plain(lineOf("g1").fs[2].__text), "1 listed")
  eq(pricing(), "Your usual 6g 67s stands: it is under the top quarter (6g 99s 99c) of 5 similar listings.",
    "a stranger's now, counted; this exact item at 1.31 x fair is over 1.25 x (D1): not followed")
  QF.db.snap.F.t = NB.scanAt
  QF.fairChanged()
end)

T("Levels: 0..20 and saved, disabled at the ends; the price, the cards and the reason never move (decision 1 A)", function()
  reset()
  eq(QF.db.opt.sellRange, 10, "default 10"); eq(B.range.__text, "+-10"); eq(G.QuickFlipsDB.opt, QF.db.opt, "a saved setting")
  eq(B.range.tipText, "Showing req. 36-56. Fair value and the suggestion count req. 43-49.")
  local base = { plain(P.cards[1].price.__text), plain(P.cards[2].price.__text), plain(P.why.__text), post.post and post.post.buyout }
  local function same(at)
    eq(plain(P.cards[1].price.__text), base[1], at); eq(plain(P.cards[2].price.__text), base[2], at); eq(plain(P.why.__text), base[3], at)
  end
  for _ = 1, 7 do click(B.minus) end
  eq(QF.db.opt.sellRange, 3); same("at 3")
  eq(plain(lineOf("g3").fs[3].__text), "43-49"); eq(lineOf("divider"), nil, "no divider at +-3")
  for _ = 1, 3 do click(B.minus) end
  eq(B.minus.__enabled, false, "0: - off"); same("at 0")
  click(B.minus)
  eq(QF.db.opt.sellRange, 0, "never below 0")
  for _ = 1, 20 do click(B.plus) end
  eq(QF.db.opt.sellRange, 20); eq(B.plus.__enabled, false, "20: + off"); same("at 20")
  eq(plain(lineOf("g3").fs[3].__text), "26-66")
  click(B.plus)
  eq(QF.db.opt.sellRange, 20, "never above 20")
  QF.showSell(GAUNT)
  eq(B.range.__text, "+-20", "one setting for every item")
  QF.db.opt.sellRange = 10
end)

T("folds: no other-suffix group (ledger 207); group 3 open and saves; group 1 never folds", function()
  reset()
  QF.showSell(GAUNT)
  eq(QF.db.opt.sellFold2, nil, "no group 2 to fold"); eq(lineOf("g2"), nil)
  eq(QF.db.opt.sellFold3, false, "group 3 open"); eq(similarInView(), 4)
  click(lineOf("g3"))
  eq(QF.db.opt.sellFold3, true, "group 3 folded, saved"); eq(similarInView(), 0)
  click(lineOf("g3"))
  eq(QF.db.opt.sellFold3, false)
  click(lineOf("g1"))
  ok(lineOf("marker"), "group 1 always open")
end)

T("Check nearby now: one browse at the Levels range, Robe with Chest; refused closed or busy; the live overlay; a foreign browse", function()
  reset()
  QF.showSell(REV)
  W.ready = false
  local n = count("C_AuctionHouse.SendBrowseQuery")
  click(B.checkNow)
  eq(count("C_AuctionHouse.SendBrowseQuery"), n, "busy: nothing"); eq(plain(B.cap.__text), "Busy: press again"); eq(B.cap.__tc[1], 0xe8 / 255)
  advance(8)
  eq(plain(B.cap.__text), "Last scan, 4 h ago", "8 s, then the caption again")
  W.ready = true
  local taken, realTaken = 0, QF.browseTaken
  QF.browseTaken = function(...) taken = taken + 1; return realTaken(...) end
  click(B.checkNow)
  QF.browseTaken = realTaken
  eq(count("C_AuctionHouse.SendBrowseQuery"), n + 1, "one browse"); eq(taken, 1, "Snipe told first (QF.browseTaken)")
  local q = lastCall("C_AuctionHouse.SendBrowseQuery").args[1]
  eq(q.minLevel, 39); eq(q.maxLevel, 59, "req 49 +-10")
  local inv = {}
  for _, f in ipairs(q.itemClassFilters) do if f.inventoryType then inv[#inv + 1] = f.inventoryType end end
  table.sort(inv)
  eq(table.concat(inv, ","), "5,20", "Chest with Robe, one request")
  QF.db.sfxId[777] = "of the Defender" -- as a browse row's suffix id is learned (Snipe)
  local function rowOf(id)
    for _, l in ipairs(shownLines()) do if l.it.kind == "similar" and l.it.id == id then return l end end
  end
  ok(rowOf(10164), "Templar Chestplate with your suffix at the scan")
  W.browse = { { itemKey = { itemID = 10203, itemLevel = 52, itemSuffix = 777, battlePetSpeciesID = 0 }, minPrice = 50000, totalQuantity = 3 },
    { itemKey = { itemID = 10203, itemLevel = 52, itemSuffix = 776, battlePetSpeciesID = 0 }, minPrice = 20000, totalQuantity = 5 },
    { itemKey = { itemID = 10164, itemLevel = 58, itemSuffix = 776, battlePetSpeciesID = 0 }, minPrice = 30000, totalQuantity = 1 },
    { itemKey = { itemID = 10128, itemLevel = 54, itemSuffix = 777, battlePetSpeciesID = 0 }, minPrice = 61000, totalQuantity = 2 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(plain(B.cap.__text), "Live, just now"); eq(B.cap.__tc[1], 0x5f / 255, "green")
  eq(B.cap.tipText, "A browse returns the cheapest listing of each item and suffix, with its count. Medians stay from your last scan.")
  local over = rowOf(10203)
  ok(over, "Overlord's Chestplate in view"); eq(over.it.n, 3, "Listed from the browse, your suffix only")
  eq(over.it.lo, 50000, "Cheapest from the browse: its other suffix's 20000 left out"); eq(over.it.med, 63700, "Median stays from the scan")
  eq(rowOf(10164), nil, "the browse has Templar Chestplate only with another suffix: no row")
  eq(lineText(lineOf("listing")):find("| live |", 1, true) ~= nil, true, "group 1 from the browse: time left live")
  -- a foreign browse (Snipe's, another type)
  click(B.checkNow)
  W.browse = { { itemKey = { itemID = 5000, itemLevel = 1, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 100, totalQuantity = 1 } }
  W.keyInfo[5000] = { quality = 0 }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(plain(B.cap.__text), "Replaced: press again"); eq(B.cap.tipText, "Replaced by another search: press Check nearby now again")
  W.keyInfo[5000], W.browse = nil, {}
  click(B.checkNow)
  fire("AUCTION_HOUSE_BROWSE_FAILURE")
  eq(plain(B.cap.__text), "Failed: press again")
  S.live = {}
  fire("AUCTION_HOUSE_CLOSED")
  eq(B.checkNow.__enabled, false); eq(B.checkNow.tipText, "Open the Auction House")
  n = count("C_AuctionHouse.SendBrowseQuery")
  click(B.checkNow)
  eq(count("C_AuctionHouse.SendBrowseQuery"), n, "closed: nothing")
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
end)

T("Check nearby now: your own browse row is Yours (7.6, decision 16), another browse row is not", function()
  reset()
  QF.showSell(CROWN)
  advance(1)
  QF.db.sfxId[778] = "of the Knight"
  click(B.checkNow)
  W.browse = { { itemKey = { itemID = 14935, itemLevel = 60, itemSuffix = 778, battlePetSpeciesID = 0 }, minPrice = 89999, totalQuantity = 1, containsOwnerItem = true },
    { itemKey = { itemID = 14925, itemLevel = 57, itemSuffix = 778, battlePetSpeciesID = 0 }, minPrice = 75899, totalQuantity = 1 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  local rows = {}
  for _, l in ipairs(shownLines()) do if l.it.kind == "similar" then rows[l.it.id] = l end end
  ok(rows[14935], "Heroic Skullcap shown live"); eq(rows[14935] and rows[14935].it.live, true, "from the browse")
  eq(rows[14935] and rows[14935].it.mine, true, "your own browse row is Yours")
  eq(rows[14935] and rows[14935].badge.__shown, true, "with the badge")
  ok(rows[14925], "Lofty Helm shown live"); eq(rows[14925] and rows[14925].it.mine, nil, "a browse row without your listing is not")
  -- the rule's two halves apart: the owner flag at a price you never asked, or your ask without the flag, is not Yours
  for _, c in ipairs({ { 80000, true, "the owner flag at another price" }, { 89999, nil, "your ask without the owner flag" } }) do
    click(B.checkNow)
    W.browse = { { itemKey = { itemID = 14935, itemLevel = 60, itemSuffix = 778, battlePetSpeciesID = 0 }, minPrice = c[1], totalQuantity = 1, containsOwnerItem = c[2] } }
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    W.browse = {}
    local r
    for _, l in ipairs(shownLines()) do if l.it.kind == "similar" and l.it.id == 14935 then r = l end end
    ok(r and r.it.live, c[3] .. ": shown live"); eq(r.it.mine, nil, c[3] .. ": not Yours"); eq(r.badge.__shown, false, c[3] .. ": no badge")
  end
end)

T("Check nearby now and the price (7.6, decision 1 A): priced from only at +-3 or wider, from its rows within +-3; shown only at its own Levels", function()
  reset()
  QF.showSell(REV)
  advance(1)
  QF.db.sfxId[777] = "of the Defender"
  local function browse(rows) -- one Check nearby now answered: { itemID, itemLevel, minPrice } with your suffix
    click(B.checkNow)
    W.browse = {}
    for i, r in ipairs(rows) do
      W.browse[i] = { itemKey = { itemID = r[1], itemLevel = r[2], itemSuffix = 777, battlePetSpeciesID = 0 }, minPrice = r[3], totalQuantity = 1 }
    end
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    W.browse = {}
  end
  local base = { plain(P.cards[1].price.__text), plain(P.why.__text) }
  for _ = 1, 8 do click(B.minus) end
  eq(QF.db.opt.sellRange, 2, "Levels 2: narrower than the price's +-3")
  browse({ { 10203, 52, 50000 } })
  eq(plain(B.cap.__text), "Live, just now", "the +-2 live set shows in the list")
  eq(plain(P.cards[1].price.__text), base[1], "but never moves the price"); eq(plain(P.why.__text), base[2], "nor the reason")
  for _ = 1, 8 do click(B.plus) end
  eq(QF.db.opt.sellRange, 10)
  browse({ { 10203, 52, 61000 }, { 14939, 46, 52000 }, { 10086, 49, 58000 } }) -- req 47, 41 and 44
  eq(plain(P.cards[1].price.__text), "6g 09s", "a +-10 live set prices from its rows within +-3 only")
  ok(plain(P.why.__text):find("Overlord's Chestplate", 1, true), "the rival is Overlord's Chestplate (req 47): " .. plain(P.why.__text))
  for _ = 1, 5 do click(B.minus) end
  eq(QF.db.opt.sellRange, 5)
  eq(plain(B.cap.__text), "Last scan, 4 h ago", "another Levels: the list from the scan again, not the +-10 live set")
  eq(plain(P.cards[1].price.__text), "6g 09s", "but the price still from it (+-10 covers +-3)")
  advance(16 * 60)
  bags()
  eq(plain(P.cards[1].price.__text), base[1], "16 min later the price is the scan's again")
  QF.db.opt.sellRange = 10
  S.live = {}
end)

T("Check this item now: one item search for the generic key (gear: the Sell tab's SendSellSearchQuery, 282); group 1 from it with its time left, owner rows Yours; S.lows without them", function()
  reset()
  QF.showSell(GAUNT)
  local n, q = count("C_AuctionHouse.SendSellSearchQuery"), count("C_AuctionHouse.SendSearchQuery")
  W.ready = false
  click(H.check)
  W.ready = true
  eq(count("C_AuctionHouse.SendSellSearchQuery"), n, "busy: nothing sent"); eq(plain(B.cap.__text), "Busy: press again")
  local before = plain(P.why.__text)
  click(H.check)
  eq(count("C_AuctionHouse.SendSellSearchQuery"), n + 1, "gear: every variant the Sell tab's way")
  eq(count("C_AuctionHouse.SendSearchQuery"), q, "never SendSearchQuery on gear's cleared key: Forever answers nothing")
  local k = lastCall("C_AuctionHouse.SendSellSearchQuery").args[1]
  eq(k.itemID, 10380); eq(k.itemSuffix, 0); eq(k.itemLevel, 0)
  W.search = { { auctionID = 611, buyoutAmount = 39899, quantity = 1, timeLeft = 3, containsOwnerItem = true, itemLink = NB.link(10380, "of the Champion") },
    { auctionID = 612, buyoutAmount = 41000, quantity = 1, timeLeft = 2, itemLink = NB.link(10380, "of the Champion") },
    { auctionID = 613, buyoutAmount = 30000, quantity = 1, timeLeft = 1, itemLink = NB.link(10380, "of the Knight") } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", k)
  W.search = {}
  eq(plain(H.check.__text), "Checked just now")
  eq(S.lows[Core.itemKeyString(k)].low, 30000, "S.lows leaves your row out"); eq(S.lows[Core.itemKeyString(k)].n, 2)
  local L = shownLines()
  eq(lineText(L[1]), "This item · of the Champion | 2 listed | cheapest not yours 4g 10s")
  eq(lineText(L[2]), GAUNT .. " | 12-48 h left | 3g 98s 99c | [Yours]", "the owner row Yours, its time left")
  eq(lineText(L[4]), GAUNT .. " | 2-12 h left | 4g 10s")
  eq(lineOf("listing", 3), nil, "the \"of the Knight\" result is not shown"); eq(lineOf("g2"), nil)
  eq(B.view.parts[1].__text, "Nearby listings 7", "2 + 5 with your suffix")
  -- its listings replace the base item's scan rows in L (P3 5.3): the live 4g 10s is the rival, not the scan's 4g 00s
  ok(before:find("4g 00s", 1, true), "from the scan: " .. before)
  ok(plain(P.why.__text):find("is listed at 4g 10s, so it goes 1s under it", 1, true), "from the search: " .. plain(P.why.__text))
  eq(plain(P.cards[1].price.__text), "4g 09s")
end)

-- every line of the list, scrolled through from the top (the i-th shown line is item lineOffset + i)
local function allLines()
  B.list.__scripts.OnMouseWheel(B.list, 99)
  local t = {}
  for _ = 1, 40 do
    for i, l in ipairs(shownLines()) do t[S.lineOffset + i] = lineText(l) end
    B.list.__scripts.OnMouseWheel(B.list, -1)
  end
  return table.concat(t, "\n")
end

T("History (10, ledger 210): listing prices of every suffix; your sales, log and sales seen of your suffix only; nothing sent", function()
  local CHAMP = NB.name(10382, "of the Champion")
  reset({ [7] = bagItem(10382, "of the Champion"), [8] = THOR })
  local sales, d1, d2 = QF.db.sales.F, os.date("%b %d", (today - 1) * 86400 + 43200), os.date("%b %d", (today - 2) * 86400 + 43200)
  sales["10382"] = (today - 1) .. ":120000:b12753," .. (today - 2) .. ":250000:b12759" -- seen sold: one of each suffix
  local n = sent()
  click(B.view.parts[2])
  eq(S.body, "history"); eq(B.histCap.__shown, true); eq(B.checkNow.__shown, false); eq(B.minus.__shown, false)
  eq(B.view.tips[2], "This item's listing prices, and your sales, log and sales seen with your suffix. Sends nothing.")
  local s = allLines()
  ok(s:find("Listing prices at your scans · this item, every suffix (listings, not sales)", 1, true), s)
  ok(s:find("Nov 27 | 6 listed | lowest | 2g 00s | median | 4g 37s", 1, true), s)
  ok(s:find("Your sales of this item · of the Champion\nNo sales of this suffix yet.\nThis one in your log", 1, true), s)
  ok(not s:find("Holy Wrath", 1, true), "Jade's sale with another suffix is not shown: " .. s)
  ok(s:find("Sales seen in your scans (14 days) · of the Champion\nNo sales of this suffix yet.", 1, true), s)
  click(Q.next)
  eq(S.body, "nearby", "a focus change returns to Nearby listings")
  -- Commander's Leggings of the Champion: its three sales and its seen sale; of Holy Wrath: none of the Champion's
  QF.showSell(CHAMP); click(B.view.parts[2])
  s = allLines()
  eq(select(2, s:gsub(CHAMP:gsub("%p", "%%%0") .. " | sold | 12g 99s 99c", "")), 3, "your three sales of this suffix: " .. s)
  ok(s:find("Sales seen in your scans (14 days) · of the Champion\n" .. d1 .. " | sold | 12g 00s\n", 1, true)
    or s:sub(-#(d1 .. " | sold | 12g 00s")) == d1 .. " | sold | 12g 00s", s)
  ok(not s:find("25g 00s", 1, true), "the other suffix's seen sale is not shown: " .. s)
  QF.showSell(LEGS); click(B.view.parts[2])
  s = allLines()
  ok(s:find("Your sales of this item · of Holy Wrath\nNo sales of this suffix yet.", 1, true), "the Champion's sales left out: " .. s)
  ok(s:find("Sales seen in your scans (14 days) · of Holy Wrath\n" .. d2 .. " | sold | 25g 00s", 1, true), s)
  ok(not s:find("12g", 1, true), s)
  -- an item without a suffix; Revenant Chestplate's log lines
  QF.showSell(THORIUM); click(B.view.parts[2])
  s = allLines()
  ok(s:find("Your sales of this item · no suffix\nNo sales yet.", 1, true), s)
  QF.showSell(REV); click(B.view.parts[2])
  s = allLines()
  ok(s:find("This one in your log", 1, true), s)
  ok(s:find("Bought | 3g 35s 82c", 1, true), s); ok(s:find("| 6g 99s 99c", 1, true), s) -- exact, as the board's
  eq(sent(), n, "nothing sent")
  sales["10382"] = nil
end)

T("states: Blizzard's Sell slot (ledger 189) read only through GetItem; the stack; AH closed; no scan; posting; empty bags", function()
  reset()
  local held, seen, sf = nil, {}, nil
  local function strict(name, fields)
    return setmetatable({}, { __index = function(_, k) seen[#seen + 1] = name .. "." .. tostring(k); return fields[k] end,
      __newindex = function(_, k) seen[#seen + 1] = name .. "." .. tostring(k) .. "=" end })
  end
  sf = strict("ItemSellFrame", { GetItem = function(self) seen[#seen + 1] = "GetItem(" .. tostring(self == sf) .. ")"; return held end })
  G.AuctionHouseFrame = strict("AuctionHouseFrame", { ItemSellFrame = sf })
  QF.showSell(CROWN); advance(1)
  ok(post.post, "nothing in Blizzard's slot: armed")
  held = { bagID = 0, slotIndex = 4 }
  fire("CURSOR_CHANGED")
  eq(post.post, nil); eq(post.__text, "In Blizzard's Sell tab"); eq(post.tooltipText, "In Blizzard's Sell tab: post it there, or take it out")
  eq(status(), "In Blizzard's own Sell slot: post it there, or take it out first."); eq(P.status.__tc[1], 0xe8 / 255)
  eq(tileNamed(CROWN).alert.__shown, true, "its tile's mark"); eq(tileNamed(JADE).alert.__shown, false)
  ok(tileNamed(CROWN).tipText:find(" · in Blizzard's Sell tab. Click", 1, true), tileNamed(CROWN).tipText)
  held = nil
  fire("CURSOR_CHANGED")
  ok(post.post, "taken out: armed again")
  held = { bagID = 0, slotIndex = 4 }
  bags()
  eq(post.post, nil, "re-checked on BAG_UPDATE_DELAYED")
  held = nil
  for _, s in ipairs(seen) do
    ok(s == "AuctionHouseFrame.ItemSellFrame" or s == "ItemSellFrame.GetItem" or s == "GetItem(true)", "touched Blizzard's frame: " .. s)
  end
  G.AuctionHouseFrame = nil
  -- the stack in focus
  reset({ [7] = ORE })
  click(Q.tiles[6]); click(tileNamed("Iron Ore"))
  eq(plain(H.meta.__text), "Stackable: sell it in Blizzard's Sell tab"); eq(H.check.__shown, false)
  eq(lineText(shownLines()[1]), "Nothing to compare: stacks are priced in Blizzard's Sell tab.")
  eq(post.__text, "Stack: use Blizzard's tab"); eq(post.post, nil)
  for _, c in ipairs(P.cards) do eq(c.__enabled, false, "cards off") end
  for _, b in ipairs(P.boxes) do eq(b.__enabled, false, "boxes off") end
  eq(status(), "Stacks are posted in Blizzard's Sell tab.")
  -- posting
  reset()
  W.manual = true
  click(post)
  eq(plain(tileNamed(JADE).text.__text), "Posting"); eq(post.__text, "Posting...")
  eq(status(), "Waiting for the server to confirm. Nothing else posts meanwhile.")
  click(tileNamed(GAUNT)); advance(1)
  eq(post.__text, "Waiting for the last post", "another item while one is unresolved"); eq(post.post, nil)
  fire("AUCTION_HOUSE_CLOSED")
  eq(S.pend, nil, "the AH closing releases the unresolved post")
  fire("AUCTION_HOUSE_SHOW")
  -- the AH closed: everything from the saved scan
  reset()
  fire("AUCTION_HOUSE_CLOSED")
  slash("ledger")
  click(tab("Sell"))
  eq(post.__text, "Open the Auction House"); eq(B.checkNow.__enabled, false); eq(H.check.__enabled, false)
  ok(lineOf("similar"), "the listings still show")
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
  -- no scan in 3 days, and none at all
  reset()
  QF.db.snap.F.t = NB.now - 4 * 86400
  QF.fairChanged()
  bags()
  eq(plain(B.cap.__text), "No scan in 3 days"); eq(B.cap.__tc[1], 0xe8 / 255)
  eq(lineText(shownLines()[1]), "No scan in the last 3 days: press Scan, or Check nearby now for live prices.")
  eq(#shownLines(), 1, "one note for the three groups")
  ok(plain(P.why.__text):find("^No similar listing counted, too few to compare: your usual "), P.why.__text)
  local snap = QF.db.snap.F
  QF.db.snap.F = nil
  QF.fairChanged()
  bags()
  eq(plain(B.cap.__text), "No scan yet")
  eq(lineText(shownLines()[1]), "No scan yet: press Scan, or Check nearby now for live prices.")
  QF.db.snap.F = snap
  snap.t = NB.scanAt
  QF.fairChanged()
  -- empty bags
  reset()
  W.bags[0] = { n = 16 }
  bags()
  eq(page.head.__shown, false); eq(page.body.__shown, false); eq(page.strip.__shown, false); eq(page.empty.__shown, true)
  eq(Q.empty.__shown, true); eq(Q.empty.__text, "No items to sell in your bags. Bound items are hidden.")
  eq(top.order.__shown, false); eq(Q.prev.__shown, false); eq(Q.next.__shown, false)
  eq(E.title.__text, "Nothing to sell in your bags")
  eq(E.body.__text, "Bound items are hidden, and stacks go in Blizzard's own Sell tab. Your auctions are listed in Your auctions.")
  eq(E.btn.__text, "Your auctions >")
  eq(top.view.parts[1].__text, "In your bags 0")
end)

T("POST_WARNING: the bar over the queue and Confirm post, one ConfirmPostItem; its CREATED books and advances; the 60 s and 5 s words", function()
  reset()
  W.manual = true
  local logged, confirms = #QF.db.log, count("C_AuctionHouse.ConfirmPostItem")
  click(post)
  fire("AUCTION_HOUSE_POST_WARNING")
  eq(barText(), "Blizzard asks you to confirm: |cff1eff00" .. JADE .. "|r at 6g 67s")
  eq(page.notice.__points[1][3], -72, "over the queue row"); eq(page.confirm.__shown, true)
  click(page.confirm)
  eq(count("C_AuctionHouse.ConfirmPostItem"), confirms + 1)
  local c = lastCall("C_AuctionHouse.ConfirmPostItem")
  eq(c.args[2], 2); eq(c.args[3], 1); eq(c.args[5], 66700)
  ok(S.pend, "still the unresolved post")
  click(Q.next)
  eq(focusName(), JADE, "a double-click's 2nd click, on the > under Confirm, moves nothing")
  serve(W.posts[#W.posts])
  eq(postsLogged(logged)[1].name, JADE, "Confirm's CREATED books it"); eq(focusName(), GAUNT, "and advances")
  advance(1); click(Q.next)
  eq(focusName(), REV, "> works again 1 s after Confirm")
  reset()
  W.manual = true
  click(post)
  fire("AUCTION_HOUSE_POST_WARNING")
  advance(61)
  eq(S.pend, nil); eq(#S.late, 0, "dropped"); eq(status(), "Not confirmed: post it again to list it.")
  reset()
  W.manual = true
  click(post)
  fire("AUCTION_HOUSE_POST_WARNING")
  click(page.confirm)
  advance(5)
  eq(S.pend, nil); eq(status(), "No answer from the server: check Your auctions.")
end)

T("the claim rule (P3 11.4) kept: one pending post claimed in the bags; with late ones the oldest that left; Blizzard's unfilled", function()
  reset()
  W.manual = true
  click(post)
  local p = QF.claimPost(80001)
  ok(p, "claimed"); eq(p.name, JADE); eq(p.amt, 66700); eq(p.qty, 1); eq(p.dur, 2)
  eq(focusName(), GAUNT, "advanced")
  eq(QF.claimPost(80002), nil, "no candidate: not ours")
  eq(post.post, nil, "but every CREATED holds Post")
  reset()
  W.manual = true
  focus(GAUNT); click(post); advance(5)
  focus(REV); click(post); advance(5)
  focus(CROWN); click(post)
  eq(#S.late, 2)
  eq(QF.claimPost(80003), nil, "none has left the bags: not by order alone")
  W.bags[0][3], W.bags[0][2] = nil, nil
  eq(QF.claimPost(80004).name, GAUNT, "the oldest that left")
  eq(QF.claimPost(80005).name, REV)
  eq(QF.claimPost(80006).name, CROWN, "the one unresolved post's")
end)

T("an earlier frame's error is not this click's; a row whose slot emptied asks no AH item call; bag 4 counts for the claim", function()
  reset()
  W.manual = true
  local logged = #QF.db.log
  fire("UI_ERROR_MESSAGE", 1, "Not enough rage")
  advance(10)
  click(post)
  ok(S.pend, "pending"); serve(W.posts[#W.posts])
  eq(postsLogged(logged)[1].name, JADE)
  reset()
  W.bags[0][1] = nil -- gone, no BAG_UPDATE_DELAYED yet
  local n = #calls
  runTickers()
  eq(post.post, nil); eq(post.__text, "It moved in your bags")
  for k = n + 1, #calls do
    local c, a = calls[k].name, calls[k].args and calls[k].args[1]
    ok(not ((c == "C_AuctionHouse.CalculateItemDeposit" or c == "C_AuctionHouse.IsSellItemValid" or c == "C_AuctionHouse.GetItemCommodityStatus")
      and type(a) == "table" and a.bagID == 0 and a.slotIndex == 1), "an AH item call on the empty slot")
  end
  reset({ [2] = copyOf(1) }) -- two copies: no GetAvailablePostCount on the emptied slot (21.4), nor with the AH closed
  eq(post.__text, "Post all 2")
  W.bags[0][1] = nil
  runTickers()
  eq(post.post, nil); eq(post.__text, "It moved in your bags"); eq(P.all.__shown, false)
  reset({ [2] = copyOf(1) }) -- both copies still in the bags when the AH closes
  local c0 = count("C_AuctionHouse.GetAvailablePostCount")
  fire("AUCTION_HOUSE_CLOSED")
  bags(); runTickers()
  eq(count("C_AuctionHouse.GetAvailablePostCount"), c0, "not asked with the AH closed"); eq(post.__text, "Open the Auction House")
  eq(P.all.__shown, false, "no 1 / all toggle with the AH closed"); eq(plain(P.dep.__text), "Deposit 19s 48c, back if sold", "the deposit of one")
  fire("AUCTION_HOUSE_SHOW")
  reset()
  W.manual = true
  logged = #QF.db.log
  focus(GAUNT); click(post)
  fire("UI_ERROR_MESSAGE", 1, "Not enough rage")
  local it = W.bags[0][2]
  W.bags[0][2], W.bags[4] = nil, { n = 2, [1] = it }
  bags()
  focus(REV); click(post)
  serve(W.posts[#W.posts])
  eq(postsLogged(logged)[1].name, REV, "the clicked item, not the one in bag 4"); eq(#S.late, 1)
  W.bags[4] = nil
end)

T("the enable rule: busy, gold, a price, the GUID, Blizzard refusing, another post; THROTTLED_SYSTEM_READY re-arms", function()
  reset()
  eq(post.tooltipText, "Posts this one item for 8 h at 6g 67s. AH action: 1 auction.")
  W.ready = false
  bags()
  eq(post.__text, "Busy: a moment"); eq(post.post, nil)
  W.ready = true
  fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  ok(post.post, "re-armed at once")
  W.money = 1000
  bags()
  eq(post.__text, "Not enough gold"); eq(post.tooltipText, "Not enough gold for the 19s 48c deposit")
  W.money = 10 ^ 9
  S.custom[S.focus] = 0
  bags()
  eq(post.__text, "Enter a price")
  S.custom = {}
  local it = W.bags[0][1]
  local was = it.guid
  it.guid = "Item-elsewhere"
  runTickers()
  eq(post.__text, "It moved in your bags"); eq(post.tooltipText, "It moved in your bags: wait a moment")
  it.guid = was
  it.refused = true
  runTickers()
  eq(post.__text, "Blizzard won't take it")
  it.refused, it.commodity = nil, true -- a commodity to the AH since the last rebuild: not an Item, no post
  runTickers()
  eq(post.__text, "Blizzard won't take it"); eq(post.post, nil)
  it.commodity = nil
  S.warn = { loc = it, guid = "x", name = "X", buyout = 1 }
  bags()
  eq(post.__text, "Waiting for the last post")
  S.warn = nil
  bags()
  ok(post.post)
end)

T("the queue: Most profit fixed when chosen and on show, not by a card or a typed price; 12 rows page; the wheel; focus pulls the page", function()
  reset()
  click(top.order)
  eq(plain(top.order.__text), "Most profit")
  local order = tileTexts()
  eq(order, "36g 82s|7g 57s|6g 67s|9g 98s|3g 99s|4g 56s", "You make, highest first")
  click(P.cards[2])
  typePrice("99", "00", "00")
  eq(tileTexts(), (order:gsub("6g 67s", "99g 00s")), "a card and a typed price never re-sort: Jade keeps its place")
  page:Hide(); page:Show()
  eq(tileTexts():match("^[^|]+"), "99g 00s", "on show the order is fixed again: Jade's typed price first")
  click(top.order)
  eq(plain(top.order.__text), "Bag order")
  local more = {}
  for k = 7, 12 do more[k] = bagItem(10208, "of the Champion") end
  reset(more)
  eq(tileTexts():match("|([^|]+)$"), "6-12 >")
  click(Q.tiles[6])
  eq(tileTexts():match("^[^|]+"), "< 1-5"); eq(tileTexts():match("|([^|]+)$"), "10-12 >")
  click(Q.tiles[6])
  eq(tileTexts():match("^[^|]+"), "< 1-9")
  click(Q.tiles[1])
  eq(tileTexts():match("^[^|]+"), "< 1-5", "the previous tile: one page back, not to page 1")
  click(Q.tiles[6])
  Q.frame.__scripts.OnMouseWheel(Q.frame, 1)
  eq(tileTexts():match("|([^|]+)$"), "10-12 >", "the wheel: one page back")
  Q.frame.__scripts.OnMouseWheel(Q.frame, 1)
  eq(tileTexts():match("|([^|]+)$"), "6-12 >")
  eq(focusName(), JADE, "paging never moves the focus")
  for _ = 1, 6 do click(Q.next) end
  eq(Q.pos.__text, "7 of 12"); eq(tileTexts():match("^[^|]+"), "< 1-5", "the focus pulls its page")
end)

T("QF.showSell: the bags view with that item in focus, on Nearby; a missing name gives the notice; only the item's one search", function()
  reset()
  autoOn()
  click(top.view.parts[2])
  click(B.view.parts[2])
  local n = sent()
  QF.showSell(REV)
  eq(S.view, "bags"); eq(page.bags.__shown, true); eq(focusName(), REV); eq(S.body, "nearby")
  eq(sent(), n + 1, "Rev came into view: its one search (21.1)")
  QF.showSell("Nothing Like It")
  eq(barText(), "Nothing Like It is not in your bags")
  advance(8)
  eq(page.notice.__shown, false, "8 s, then gone")
  eq(sent(), n + 1, "nothing else sent")
  click(tab("Snipe"))
  QF.showSell(CROWN) -- the page hidden: it shows on the Crown, one arrival (not the item before it, then the Crown)
  eq(focusName(), CROWN); eq(sent(), n + 2, "one search for the Crown only")
  eq(lastCall("C_AuctionHouse.SendBrowseQuery").args[1].maxLevel, 61, "the Crown's own range")
end)

T("text >= 12 px: every font string and button font under the Sell page is one of ui.FONTS' objects", function()
  local allowed = {}
  for _, f in pairs(QF.ui.FONTS) do for _, name in ipairs(f) do allowed[name] = true end end
  local function under(f) while f do if f == page then return true end f = f.__parent end end
  for _, f in ipairs(frames) do
    if under(f) and f.__type == "FontString" then
      local font = rawget(f, "__font") or rawget(f, "__template")
      ok(font == nil or allowed[font], "a font string in " .. tostring(font) .. ": " .. tostring(f.__text))
    end
  end
  for _, c in ipairs(calls) do
    if c.self and under(c.self) and (c.name:find(":SetNormalFontObject$") or c.name:find(":SetHighlightFontObject$")
      or c.name:find(":SetDisabledFontObject$") or c.name:find(":SetFontObject$")) then
      ok(allowed[c.args[1]], c.name .. " " .. tostring(c.args[1]))
    end
  end
end)

T("frames once: nothing created by a paint, focus, fold, body switch, live set, post, claim, Confirm or cancel", function()
  reset()
  local made = created()
  bags(); click(top.view.parts[2]); click(top.view.parts[1]); click(Q.next); click(B.view.parts[2]); click(B.view.parts[1])
  click(lineOf("g3")); click(lineOf("g3")); click(P.cards[3]); typePrice("7", "00", "00"); click(B.checkNow); click(H.check)
  W.browse = { { itemKey = { itemID = 10208, itemLevel = 50, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 50000, totalQuantity = 3 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  W.browse = {}
  QF.showSell("Nothing Like It")
  advance(1)
  click(post); advance(0.2); advance(1)
  W.manual = true
  click(post); fire("AUCTION_HOUSE_POST_WARNING"); click(page.confirm); serve(W.posts[#W.posts])
  runTickers()
  eq(created(), made, "nothing created")
end)


T("Your auctions (184): every status and chip, the relist words with fees at the default duration, Refresh and Check next", function()
  reset()
  click(top.view.parts[2])
  eq(page.auctions.__shown, true); eq(page.bags.__shown, false); eq(top.order.__shown, false, "Order is bags only")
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
  W.search = { { auctionID = 99, buyoutAmount = 52500, quantity = 1, itemLink = "x", itemKey = W.owned[5].itemKey } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", W.owned[5].itemKey)
  eq(S.lows[Core.itemKeyString(W.owned[5].itemKey)].low, 52500, "the auction's own key (asked) answers its listing")
  eq(r[5].chip.label.__text, "Lowest"); eq(r[6].when.__text, "|cffffd100next to check|r"); eq(A.checked.__text, "Checked 7 of 22")
  eq(A.status.__text, "Read just now: 23 auctions (1 sold).", "its answer ends Checking...")
  -- a dropped Check next says Busy instead of Checking... for ever
  click(A.checkBtn)
  eq(lastCall("C_AuctionHouse.SendSearchQuery").args[1].itemID, 9406)
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  eq(S.waiting, nil); eq(A.status.__text, "Busy: press again")
  -- the rows Blizzard's list loads as it scrolls count as well (ITEM_SEARCH_RESULTS_ADDED)
  W.search = { { auctionID = 98, buyoutAmount = 60000, quantity = 1, itemLink = "x", itemKey = W.owned[6].itemKey } }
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
  for i = 1, 11 do if r[i].cancel.__shown then eq(r[i].cancel.auctionID, nil, "every Cancel off while it waits") end end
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

T("280/281: tiles, nearby lines and Your auctions open their item in Price check on a right-click; Shift fills Blizzard's box; nothing sent, the focus and selection kept", function()
  local real, got = QF.showPrice, nil
  QF.showPrice = function(x) got = x end
  click(top.view.parts[2]) -- Your auctions
  local r, s0, sel = page.aucList.rows[1], sent(), S.aSel
  eq(table.concat(r.__clicks, ","), "LeftButtonUp,RightButtonUp"); eq(table.concat(r.cancel.__clicks, ","), "LeftButtonUp", "Cancel: left only (P13)")
  onClick(r, "RightButton")
  local a = r.item
  eq(got.name, plain(r.name.__text), "an auction: its item"); eq(got.key, a.itemLink and QF.keyFromLink(a.itemLink) or tostring(a.itemKey.itemID))
  W.shift = true
  onClick(r)
  W.shift = false
  eq(S.aSel, sel, "the selection kept"); eq(sent(), s0, "no request, no cancel")
  click(top.view.parts[1]) -- In your bags
  local focus, t = S.focus, nil
  for k = 1, 5 do if Q.tiles[k].__shown and Q.tiles[k].tipText and not Q.tiles[k].tipText:find(focusName(), 1, true) then t = t or Q.tiles[k] end end
  s0 = sent()
  got = nil
  onClick(t, "RightButton")
  ok(got and t.tipText:find(got.name .. " · ", 1, true) == 1 and got.sfx == "of the Champion", "a tile: its item, " .. tostring(got and got.name))
  eq(S.focus, focus, "right-click: the focus kept")
  W.shift = true
  onClick(t)
  W.shift = false
  eq(S.focus, focus, "Shift: the focus kept"); eq(lastCall("GameTooltip:SetText").args[1], "Open Blizzard's Buy tab first")
  local l = lineOf("listing")
  ok(l, "a listing line in view")
  onClick(l, "RightButton"); eq(got.name, (focusName():gsub(" ×%d+$", "")), "a listing line: the item in focus")
  l = lineOf("similar")
  ok(l, "a similar line in view")
  onClick(l, "RightButton")
  eq(got.key, tostring(l.it.id), "a similar line: that item")
  eq(sent(), s0, "right and Shift send nothing")
  QF.showPrice = real
end)

T("sell_item_rows (280/281): Shift on a line with no item runs its left click; a suffixed auction keeps its suffix; a similar line keeps the focus suffix; tiles show the hint", function()
  click(top.view.parts[1]) -- In your bags
  local l = lineOf("g1")
  ok(l, "a group line in view")
  W.shift = true
  local fine, err = pcall(onClick, l)
  W.shift = false
  ok(fine, "Shift on a line with no item: " .. tostring(err))
  l = lineOf("similar")
  ok(l, "a similar line")
  local x = l.itemOf(l)
  local want = (focusName():gsub(" ×%d+$", "")):match(" (of .+)$") or "0"
  ok(want ~= "0", "a suffixed focus: " .. focusName()); eq(x.sfx, want, "a similar line: the focused item's suffix")
  local t
  for k = 1, 5 do if Q.tiles[k].__shown and Q.tiles[k].tipText then t = t or Q.tiles[k] end end
  t.__scripts.OnEnter(t)
  local c = lastCall("GameTooltip:AddLine")
  eq(c and c.args[1], "Right-click: open in Price check. Shift-click: put its name in Blizzard's search box (Buy tab).", "a tile's hint")
  click(top.view.parts[2]) -- Your auctions
  local r = page.aucList.rows[1]
  local a = r.item
  local keep = a.itemLink
  a.itemLink = NB.link(10380, "of the Champion")
  x = r.itemOf(r)
  a.itemLink = keep
  eq(x.key, QF.keyFromLink(NB.link(10380, "of the Champion")), "a suffixed auction: its link key")
  ok(x.key ~= tostring(a.itemKey.itemID), "not the bare id")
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
  for i = 1, 11 do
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
  W.owned = { { auctionID = 7101, itemKey = { itemID = 14920, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = NB.link(14920),
    status = 0, quantity = 1, buyoutAmount = 70000, timeLeftSeconds = 3600 } }
  fire("OWNED_AUCTIONS_UPDATED")
  QF.showSell(JADE)
  click(H.check)
  W.search = { { auctionID = 5, buyoutAmount = 65000, quantity = 1, itemLink = NB.link(14920) } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", W.lastKey)
  W.search = {}
  click(top.view.parts[2])
  eq(r[1].chip.label.__text, "Undercut", "checked by Check this item now"); eq(r[1].by.__text, "by 50s")
  W.owned = keep
  fire("OWNED_AUCTIONS_UPDATED")
  advance(1) -- the list changed: Cancel back after its 1 s
  click(top.view.parts[1])
end)

T("every Sell control of the click table (13, as 21.1 amends it) clicked once: the requests per click match it", function()
  reset()
  autoOn()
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
  sends("the view switch: Your auctions", top.view.parts[2])
  sends("the view switch: In your bags, its item back in view (21.1)", top.view.parts[1], "SendBrowseQuery=1")
  sends("a tile of the item in view", Q.tiles[1])
  for k = 2, 6 do sends("a tile: the item it brings into view, its one search (21.1)", Q.tiles[k], "SendBrowseQuery=1") end
  sends("<: checked under 60 s ago", Q.prev); sends(">: checked under 60 s ago", Q.next); sends("Order", top.order); sends("Order", top.order)
  for i = 1, 2 do sends("the view switch, back within 60 s", top.view.parts[i]) end
  sends("History", B.view.parts[2]); sends("Nearby listings", B.view.parts[1])
  sends("group 3's fold", lineOf("g3")); sends("group 3's fold", lineOf("g3"))
  sends("Levels -", B.minus); sends("Levels +", B.plus)
  for i = 1, 4 do sends("a card", P.cards[i]) end
  for i = 1, 3 do sends("Post for", P.dur.parts[i]) end
  click(P.dur.parts[2])
  sends("Check nearby now", B.checkNow, "SendBrowseQuery=1")
  sends("Check this item now", H.check, "SendSellSearchQuery=1") -- gear (282)
  click(top.view.parts[1])
  advance(5) -- the item in view's own search had no answer: Post unlocks (21.3)
  sends("Post", post, "PostItem=1")
  fire("AUCTION_HOUSE_POST_WARNING")
  sends("Confirm post", page.confirm, "ConfirmPostItem=1")
  serve(W.posts[#W.posts])
  click(top.view.parts[2])
  sends("Refresh", A.refresh, "QueryOwnedAuctions=1")
  W.owned = { { auctionID = 7201, itemKey = { itemID = 9401, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 }, status = 0, quantity = 1,
    buyoutAmount = 40000, timeLeftSeconds = 3600, itemLink = "|cnIQ2:|Hitem:9401::::::::::::|h[Owned]|h|r" } }
  W.items[9401] = W.items[9401] or { name = "Owned", vendor = 100, inv = 3 }
  fire("OWNED_AUCTIONS_UPDATED")
  sends("Check next", A.checkBtn, "SendSearchQuery=1")
  advance(2)
  sends("Cancel", page.aucList.rows[1].cancel, "CancelAuction=1")
  advance(10)
  click(top.view.parts[1])
  reset({ [2] = copyOf(1) }) -- two copies: the 1 / all toggle (21.4)
  autoOn()
  S.checked["near:" .. SIX[1].guid .. ":10"] = W.time -- its own search sent a moment ago
  bags()
  eq(P.all.__shown, true)
  sends("1 / all: 1", P.all.parts[1]); sends("1 / all: all", P.all.parts[2])
  eq(#violations, 0, table.concat(violations, "; "))
  W.owned = {}
  fire("OWNED_AUCTIONS_UPDATED")
  S.owned, S.ownedIDs = nil, nil
end)

-- P3's post, claim, bag, lot and sort rules kept by the spec (3.2, 9.5, 9.8), the live sets, the strip's choices and
-- the list's details, each test failing on the change it names (ledger 212, 213) ------------------------------------
local function wheel(d) B.list.__scripts.OnMouseWheel(B.list, d) end
local function similarRow(id) -- the similar row of that item, scrolled into view from the top
  wheel(99)
  for _ = 1, 40 do
    for _, l in ipairs(shownLines()) do if l.it.kind == "similar" and l.it.id == id then return l end end
    wheel(-1)
  end
end

T("the advance (9.5): the last item's CREATED moves the focus back to the nearest unposted item; nothing postable: the first row", function()
  reset()
  focus(PAUL)
  click(post)
  advance(0.2)
  eq(focusName(), LEGS, "nothing after it: the one before")
  reset()
  W.bags[0] = { n = 16, [1] = ORE } -- the focused item leaves; only a stack is left
  bags()
  eq(focusName(), "Iron Ore ×35", "the first row, though it is a stack"); eq(page.empty.__shown, false)
end)

T("a warning during the PostItem call (P3 11.6): straight to Confirm post; a stranger's CREATED meanwhile is not ours; Confirm's books it", function()
  reset()
  local logged = #QF.db.log
  W.warnDuring = true
  click(post)
  W.warnDuring = nil
  ok(S.pend and S.warn == S.pend, "pending and waiting for the confirm")
  eq(page.confirm.__shown, true); ok(barText():find("^Blizzard asks you to confirm: "), barText())
  local n = #QF.db.log
  fire("AUCTION_HOUSE_AUCTION_CREATED", 99002) -- someone else's post (Blizzard's Sell tab)
  eq(#QF.db.log, n + 1); eq(QF.db.log[#QF.db.log].name, nil, "logged unfilled, not as the unconfirmed Jade")
  ok(S.warn, "still waiting for its confirm")
  click(page.confirm)
  advance(0.2)
  local p = postsLogged(logged)
  eq(#p, 2); eq(p[1].name, nil, "the stranger's, unfilled"); eq(p[2].name, JADE, "Confirm's CREATED books Jade"); eq(focusName(), GAUNT)
end)

T("a failed post retried on the same item (P3 11.4): the retry's CREATED books the retry's price; no stale post is left", function()
  reset()
  W.manual = true
  local logged = #QF.db.log
  focus(GAUNT)
  click(post)
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong")
  advance(1)
  typePrice("12", "00", "00")
  advance(1)
  ok(post.post, "re-armed"); eq(post.post.buyout, 120000)
  click(post)
  serve(W.posts[#W.posts])
  local p = postsLogged(logged)
  eq(#p, 1); eq(p[1].name, GAUNT); eq(p[1].amt, 120000, "at the retry's price")
  eq(#S.late, 0, "the failed post of the same item dropped too"); eq(S.pend, nil)
  -- the failed post's late CREATED while Blizzard asks to confirm the retry: the item made its auction, the retry goes
  reset()
  W.manual = true
  logged = #QF.db.log
  focus(GAUNT)
  click(post)
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong")
  advance(2)
  click(post)
  fire("AUCTION_HOUSE_POST_WARNING")
  ok(S.warn, "the retry waits for Confirm post")
  W.bags[0][2] = nil -- the first post took it after all
  fire("AUCTION_HOUSE_AUCTION_CREATED", 88001)
  eq(#postsLogged(logged), 1); eq(S.pend, nil, "the retry dropped"); eq(S.warn, nil)
end)

T("the call took the item before PostClick (P3 11.3): still pending, its CREATED books it, /qf stats says so", function()
  reset()
  W.manual = true
  local logged = #QF.db.log
  local orig = G.C_AuctionHouse.PostItem
  G.C_AuctionHouse.PostItem = function(loc, ...) orig(loc, ...); W.bags[loc.bagID][loc.slotIndex] = nil end
  click(post)
  G.C_AuctionHouse.PostItem = orig
  ok(S.pend, "pending: the call took it"); eq(S.trace and S.trace.here, false, "not in its slot after the click")
  eq(status(), "Waiting for the server to confirm. Nothing else posts meanwhile.")
  serve(W.posts[#W.posts])
  local p = postsLogged(logged)
  eq(#p, 1); eq(p[1].name, JADE, "its CREATED books Jade"); eq(S.trace.gone, true)
  local said = #W.printed
  slash("stats")
  local line
  for i = said + 1, #W.printed do if W.printed[i]:find("last Sell post", 1, true) then line = W.printed[i] end end
  ok(line and line:find("in its slot after the click: no · gone from the bags at CREATED: yes", 1, true), tostring(line))
end)

T("another item dropped into the posted item's slot: OnClick sends nothing and PostClick says it moved (the GUID guard)", function()
  reset()
  W.manual = true
  local jade = W.bags[0][1]
  W.bags[0][1], W.bags[0][12] = JUNK, jade -- Jade moved, Junk Armor dropped into its slot, no bag event yet
  click(post)
  eq(#W.posts, 0, "OnClick's GUID guard: no PostItem"); eq(S.pend, nil, "nothing pending")
  eq(status(), "It moved in your bags: click Post again.")
end)

T("the other release paths: POST_ERROR, during the call too; a release is claimable 60 s only; a new click clears the old words", function()
  reset()
  W.manual = true
  click(post)
  fire("AUCTION_HOUSE_POST_ERROR")
  eq(S.pend, nil, "POST_ERROR releases it"); eq(#S.late, 1, "kept for a late CREATED")
  eq(status(), "The post failed: see Blizzard's message.")
  reset()
  W.errDuring = "AUCTION_HOUSE_POST_ERROR"
  click(post)
  W.errDuring = nil
  eq(S.pend, nil, "a POST_ERROR during the call: nothing pending"); eq(status(), "The post failed: see Blizzard's message.")
  -- released by the 5 s timeout, then 61 s on: its item leaving is not its CREATED any more
  reset()
  W.manual = true
  focus(GAUNT); click(post); advance(5)
  eq(#S.late, 1)
  advance(61)
  W.bags[0][2] = nil
  eq(QF.claimPost(80010), nil, "over 60 s after its release: not ours")
  -- a new post clears the line under Post: an earlier failure's words never stay on another item
  reset()
  W.manual = true
  focus(GAUNT); click(post)
  fire("UI_ERROR_MESSAGE", 1, "Not enough rage")
  eq(status(), "The post failed: see Blizzard's message.")
  focus(REV); click(post)
  click(tileNamed(GAUNT))
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.", "the failure's words gone with the new click")
end)

T("placeholders (P3 4.4): a posting item that left keeps its tile, pending and released; two in one slot keep their order", function()
  reset()
  W.manual = true
  focus(GAUNT); click(post)
  W.bags[0][2] = nil -- the server took it; its CREATED not here yet
  bags()
  ok(Q.tiles[2].tipText:find(GAUNT, 1, true) == 1, "pending: tile 2 still the gauntlets: " .. Q.tiles[2].tipText)
  eq(plain(Q.tiles[2].text.__text), "Posting"); ok(Q.tiles[3].tipText:find(REV, 1, true) == 1, "the next tile has not moved")
  advance(5) -- no answer: released
  bags()
  ok(Q.tiles[2].tipText:find(GAUNT, 1, true) == 1, "released: still in place: " .. Q.tiles[2].tipText)
  eq(plain(Q.tiles[2].text.__text), "Posting")
  -- Hyperion moved into the posted Jade's slot, then posted from there: the older placeholder first
  reset()
  click(post); advance(0.2); advance(1)
  W.bags[0][1], W.bags[0][6] = W.bags[0][6], nil
  bags()
  ok(Q.tiles[1].tipText:find(JADE, 1, true) == 1); ok(Q.tiles[2].tipText:find(PAUL, 1, true) == 1, "Hyperion after the placeholder")
  focus(PAUL); click(post); advance(0.2)
  ok(Q.tiles[1].tipText:find(JADE, 1, true) == 1, "the older placeholder first: " .. Q.tiles[1].tipText)
  ok(Q.tiles[2].tipText:find(PAUL, 1, true) == 1, Q.tiles[2].tipText)
  ok(Q.tiles[3].tipText:find(GAUNT, 1, true) == 1, "the tiles after them never moved")
end)

T("placeholders go when the AH closes and when the page hides", function()
  reset()
  click(post); advance(0.2)
  eq(Q.tiles[1].check.__shown, true, "Jade's posted tile")
  fire("AUCTION_HOUSE_CLOSED")
  eq(next(S.posted), nil, "the AH closing clears them")
  fire("AUCTION_HOUSE_SHOW"); click(tab("Sell"))
  ok(Q.tiles[1].tipText:find(GAUNT, 1, true) == 1, "Jade's tile gone: " .. Q.tiles[1].tipText)
  reset()
  click(post); advance(0.2)
  click(tab("Ledger")); click(tab("Sell"))
  eq(next(S.posted), nil, "the page hiding clears them")
  ok(Q.tiles[1].tipText:find(GAUNT, 1, true) == 1, Q.tiles[1].tipText)
end)

T("Post for 2 h and 24 h: PostItem, the booked post, the deposit, Post's tooltip and the status follow it", function()
  local DEP = { "Deposit 4s 87c, back if sold", "Deposit 19s 48c, back if sold", "Deposit 58s 46c, back if sold" }
  for _, d in ipairs({ 1, 3 }) do
    reset()
    local logged = #QF.db.log
    click(P.dur.parts[d])
    eq(QF.db.opt.sellDur, d); eq(P.dep.__text, DEP[d], "the deposit for " .. d)
    ok(post.post, "armed"); eq(post.tooltipText, "Posts this one item for " .. ({ "2 h", "8 h", "24 h" })[d] .. " at 6g 67s. AH action: 1 auction.")
    click(post)
    eq(lastCall("C_AuctionHouse.PostItem").args[2], d, "PostItem's duration")
    advance(0.2)
    eq(postsLogged(logged)[1].dur, d, "booked at that duration")
    eq(status(), "Posted " .. JADE .. " for " .. ({ "2 h", "8 h", "24 h" })[d] .. " at 6g 67s.")
  end
  QF.db.opt.sellDur = 2
end)

T("the cards (8.1): a click prices Post at that card and drops a typed price; off while posting; a pending post keeps its price", function()
  reset()
  click(P.cards[2])
  ok(post.post, "armed"); eq(post.__text, "Post · 5g 34s", "Quick: no listing with your suffix at 80% of fair or more, so fair")
  ok(plain(P.why.__text):find("^Quick:"), plain(P.why.__text))
  typePrice("9", "00", "00")
  advance(1)
  eq(post.post.buyout, 90000)
  click(P.cards[1])
  eq(post.post and post.post.buyout, 66700, "a card after a typed price: back to Suggested")
  -- posting: the cards off; the item's price is the pending post's, whatever the model says meanwhile
  reset()
  W.manual = true
  focus(GAUNT); click(post)
  for _, c in ipairs(P.cards) do eq(c.__enabled, false, "cards off while it posts") end
  click(H.check)
  W.search = { { auctionID = 721, buyoutAmount = 41000, quantity = 1, timeLeft = 2, itemLink = NB.link(10380, "of the Champion") } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", W.lastKey)
  W.search = {}
  eq(plain(P.why.__text), "Posting for 8 h at 3g 99s: waiting for the server. Its tile keeps its place.", "the pending post's price, not 4g 09s")
  S.liveItem = {}
end)

T("the boxes: a text change that is not the user's sets no price; a box being typed in is never overwritten by a repaint", function()
  reset()
  P.boxes[1].__text = "8"
  P.boxes[1].__scripts.OnTextChanged(P.boxes[1], false) -- SetText's own change
  eq(S.custom[S.focus], nil, "no typed price"); eq(post.post.buyout, 66700)
  W.focus = P.boxes[1]
  P.boxes[1].__text = "1"
  runTickers()
  eq(P.boxes[1].__text, "1", "under the cursor: kept")
  W.focus = nil
  runTickers()
  eq(P.boxes[1].__text, "6", "then set again")
end)

T("the bag rules (P3 4.1-4.3): a stackable with a count of 1 is a Stack; lots one per item, by name and link key, posted ones skipped", function()
  reset({ [7] = bagItem(2772, nil, { count = 1 }) })
  click(Q.tiles[6]) -- page 2
  eq(tileNamed("Iron Ore") and plain(tileNamed("Iron Ore").text.__text), "Stack", "it stacks to 20")
  -- a second Jade: the one lot logged goes to the first in bag order
  reset({ [7] = bagItem(14920, "of the Champion") })
  ok(H.meta.tipText:find("paid " .. pr(24000), 1, true), "the first Jade has the lot: " .. H.meta.tipText)
  click(Q.tiles[6])
  local t
  for _, x in ipairs(Q.tiles) do if x.__shown and x.slot and x.slot.i == 7 then t = x end end
  click(t); advance(1)
  eq(focusName(), JADE)
  ok(not plain(H.meta.tipText):find("cost", 1, true), "no lot left for the second: " .. H.meta.tipText)
  -- the same name with another link key gets no lot
  local other = bagItem(14920, nil, { link = "|cnIQ2:|Hitem:14920::::::::::::1:9999|h[" .. JADE .. "]|h|r" })
  reset({ [1] = other })
  eq(focusName(), JADE)
  ok(not H.meta.tipText:find("cost", 1, true), "another link key: no lot: " .. H.meta.tipText)
  -- a newer buy, then a post (of the oldest lot, now on the AH): the bag item gets the newer one
  reset()
  local key, lk = NB.key(14920, "of the Champion"), NB.link(14920, "of the Champion")
  QF.db.log[#QF.db.log + 1] = { t = W.time - 50, e = "buy", name = JADE, key = key, link = lk, amt = 50000, house = "F" }
  QF.db.log[#QF.db.log + 1] = { t = W.time - 40, e = "post", name = JADE, key = key, link = lk, amt = 69999, dep = 1948, dur = 2, qty = 1, house = "F" }
  bags()
  ok(H.meta.tipText:find("paid " .. pr(50000), 1, true), "the posted lot is skipped: " .. H.meta.tipText)
end)

T("Your usual's markup (6.3): the median ask / fair of your flips once 10 record a fair value, on the card and in the sentence", function()
  reset()
  for k = 1, 10 do -- ten flips listed at 1.5x their fair value
    local t, name = W.time - 900 + k * 30, "Markup Test " .. k
    QF.db.log[#QF.db.log + 1] = { t = t, e = "buy", name = name, amt = 40000, house = "F" }
    QF.db.log[#QF.db.log + 1] = { t = t + 1, e = "post", name = name, amt = 75000, dep = 1, dur = 2, qty = 1, fair = 50000, house = "F" }
    QF.db.log[#QF.db.log + 1] = { t = t + 2, e = "sold", name = name, amt = 71250, house = "F" }
  end
  bags()
  eq(plain(P.cards[4].price.__text), "8g 01s", "1.50x Jade's fair value 5g 34s, to the silver")
  click(P.cards[4])
  eq(plain(P.why.__text), "Your usual: 1.50x fair value 5g 34s, 8g 01s.")
end)

T("Most profit (P3 4.4): a refresh never re-sorts; a new item goes to the end", function()
  reset()
  click(top.order)
  local order = tileTexts()
  bags()
  eq(tileTexts(), order, "a refresh keeps the order")
  W.bags[0][8] = bagItem(10208, "of the Champion")
  bags()
  local function five(s) return s:match("^([^|]+|[^|]+|[^|]+|[^|]+|[^|]+)") end
  eq(five(tileTexts()), five(order), "the new item is not put in front"); eq(S.order[#S.order], W.bags[0][8].guid, "it goes to the end")
  click(top.order)
end)

T("the queue: a focus change shows the list from the top; the focus moves on from the focused item's current place; pages re-align", function()
  reset({ [7] = THOR, [8] = bagItem(12414) })
  QF.db.opt.sellRange = 20 -- the two Thorium Leggings' lists scroll
  QF.showSell(THORIUM)
  wheel(-1); wheel(-1); wheel(-1)
  eq(S.lineOffset, 3)
  click(Q.next)
  eq(S.lineOffset, 0, "the next item from the top"); eq(shownLines()[1].it.kind, "g1")
  QF.db.opt.sellRange = 10
  -- Revenant in focus, Jade leaves (Revenant is now 2nd), then Revenant leaves: the item now at its place
  reset()
  focus(REV)
  W.bags[0][1] = nil
  bags()
  W.bags[0][3] = nil
  bags()
  eq(focusName(), CROWN, "the row now at Revenant's place, not one further")
  -- on page 3 of 12, five items leave: the page starts again where the focus is
  local more = {}
  for k = 7, 12 do more[k] = bagItem(10208, "of the Champion") end
  reset(more)
  click(Q.tiles[6]); click(Q.tiles[6])
  eq(tileTexts():match("^[^|]+"), "< 1-9")
  for k = 8, 12 do W.bags[0][k] = nil end
  bags()
  eq(tileTexts():match("|([^|]+)$"), "6-7 >", "page 1 again: " .. tileTexts())
end)

T("the 1 s hold (9.3): still off at 0.995 s, on at 1 s, a repaint at each", function()
  reset()
  local t0 = W.time
  click(Q.next)
  runUntil(t0 + 0.995)
  runTickers()
  eq(post.post, nil, "held at 0.995 s")
  runUntil(t0 + 1)
  ok(post.post, "armed at 1 s")
end)

T("live sets (7.6): Check this item now's set wins over the browse for group 1 and the price; each is shown and priced 15 min only", function()
  reset()
  QF.showSell(GAUNT); advance(1)
  QF.db.sfxId[779] = "of the Champion"
  click(B.checkNow)
  W.browse = { { itemKey = { itemID = 10380, itemLevel = 60, itemSuffix = 779, battlePetSpeciesID = 0 }, minPrice = 40000, totalQuantity = 3 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); W.browse = {}
  eq(plain(lineOf("g1").fs[2].__text), "3 listed", "group 1 from the browse")
  click(H.check)
  W.search = { { auctionID = 711, buyoutAmount = 41000, quantity = 1, timeLeft = 2, itemLink = NB.link(10380, "of the Champion") } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", W.lastKey); W.search = {}
  eq(plain(lineOf("g1").fs[2].__text), "1 listed", "group 1 from the item search only")
  eq(plain(P.cards[1].price.__text), "4g 09s", "priced under the search's 4g 10s, the browse's 4g 00s left out")
  advance(16 * 60)
  bags()
  eq(plain(H.check.__text), "Check this item now", "16 min: the button forgets it")
  eq(plain(lineOf("g1").fs[2].__text), "4 listed", "group 1 from the scan again")
  eq(plain(P.cards[1].price.__text), "3g 99s", "and the price")
  ok(plain(B.cap.__text):find("^Last scan"), "the browse is no longer shown: " .. plain(B.cap.__text))
  -- an item search for a key with an item level (Check next's) is not Check this item now's
  S.liveItem = {}
  W.search = { { auctionID = 712, buyoutAmount = 41000, quantity = 1, timeLeft = 2, itemLink = NB.link(10380, "of the Champion") } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10380, itemLevel = 60, itemSuffix = 0, battlePetSpeciesID = 0 }); W.search = {}
  eq(S.liveItem[10380], nil); eq(plain(lineOf("g1").fs[2].__text), "4 listed")
  -- the browse keeps the range it was sent at: Levels changed before its answer
  click(B.checkNow)
  click(B.minus)
  W.browse = { { itemKey = { itemID = 10380, itemLevel = 60, itemSuffix = 779, battlePetSpeciesID = 0 }, minPrice = 40000, totalQuantity = 3 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); W.browse = {}
  ok(plain(B.cap.__text):find("^Last scan"), "sent at +-10, shown only at +-10: " .. plain(B.cap.__text))
  click(B.plus)
  eq(plain(B.cap.__text), "Live, just now")
  S.live, S.liveItem = {}, {}
  QF.db.sfxId[779] = nil
end)

T("Check nearby now's answer (7.6, 213): taken once; a suffix id learned by name; a grouped row never hides; a browse-only item named", function()
  reset()
  QF.showSell(REV); advance(1) -- of the Defender
  click(B.checkNow)
  W.keyInfo[10203] = { quality = 2, itemName = "Overlord's Chestplate of the Defender" }
  W.keyInfo[31340] = { quality = 2, itemName = "Shiny Breastplate of the Defender" }
  W.items[31340] = { class = 4, sub = 4, inv = 5 } -- not in db.items, not cached
  W.browse = { { itemKey = { itemID = 10203, itemLevel = 52, itemSuffix = 781, battlePetSpeciesID = 0 }, minPrice = 50000, totalQuantity = 3 },
    { itemKey = { itemID = 10164, itemLevel = 58, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 30000, totalQuantity = 4 },
    { itemKey = { itemID = 10128, itemLevel = 54, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 20000, totalQuantity = 6 },
    { itemKey = { itemID = 31340, itemLevel = 52, itemSuffix = 781, battlePetSpeciesID = 0 }, minPrice = 45000, totalQuantity = 1 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(QF.db.sfxId[781], "of the Defender", "the new suffix id learned from the row's name")
  eq(plain(B.cap.__text), "Live, just now")
  local over = similarRow(10203)
  ok(over and over.it.live, "Overlord's Chestplate from the browse, your suffix by the learned name"); eq(over.it.n, 3)
  local tc = similarRow(10164)
  ok(tc and not tc.it.live, "Templar Chestplate: its grouped row (itemSuffix 0) says nothing of your suffix: the scan's row stays")
  eq(plain(lineOf("g1").fs[2].__text), "2 listed", "the item's own grouped row neither: group 1 from the scan")
  local shiny = similarRow(31340)
  ok(shiny, "a browse-only item")
  eq(plain(shiny.fs[1].__text), "Shiny Breastplate", "its name from the key's info, the suffix taken off")
  eq(plain(shiny.fs[2].__text), "ilvl 52", "its level from the key")
  ok(shiny.tipText:find('^Shiny Breastplate · ilvl 52 · 1 listing with "of the Defender" now'), shiny.tipText)
  -- a second answer (another addon's or Blizzard's browse) is not taken
  W.browse = { { itemKey = { itemID = 10203, itemLevel = 52, itemSuffix = 781, battlePetSpeciesID = 0 }, minPrice = 10000, totalQuantity = 9 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(similarRow(10203).it.n, 3, "the first answer stays"); eq(plain(B.cap.__text), "Live, just now")
  W.browse, W.keyInfo[10203], W.keyInfo[31340], W.items[31340], QF.db.sfxId[781] = {}, nil, nil, nil, nil
  S.live = {}
  -- an item without a suffix: a browse row without one is its own kind, shown live
  reset({ [7] = THOR })
  QF.showSell(THORIUM); advance(1)
  click(B.checkNow)
  W.browse = { { itemKey = { itemID = 10373, itemLevel = 61, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 25000, totalQuantity = 2 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); W.browse = {}
  local imb = similarRow(10373)
  ok(imb and imb.it.live, "Imbued Plate Leggings live"); eq(imb.it.n, 2); eq(imb.it.lo, 25000)
  S.live = {}
end)

T("the similar rows: stripes, a long name's room, six prices then the rest counted, N of them yours", function()
  reset()
  eq(lineOf("similar", 1).bg.__shown, false); eq(lineOf("similar", 2).bg.__shown, true, "every second row striped")
  local realW = M.GetStringWidth
  M.GetStringWidth = function(f) return realW(f) * 2 end
  QF.showSell(GAUNT)
  M.GetStringWidth = realW
  eq(lineOf("listing").fs[1].__w, 390, "a long name ends before the Yours badge at 412")
  -- your two listings of Commander's Helm (two posts up at the scan): "2 of them yours"
  reset({ [7] = THOR })
  QF.db.log[#QF.db.log + 1] = { t = NB.scanAt - 3600, e = "post", name = NB.name(10379, "of the Knight"), key = NB.key(10379, "of the Knight"),
    link = NB.link(10379, "of the Knight"), amt = 104499, dur = 2, qty = 1, house = "F" }
  QF.fairChanged()
  QF.showSell(CROWN)
  ok(similarRow(10379).tipText:find(" · 2 of them yours · shown only$"), similarRow(10379).tipText)
  ok(similarRow(14935).tipText:find(" · 1 of them yours · shown only$"), similarRow(14935).tipText)
  QF.showSell(THORIUM)
  ok(similarRow(10373).tipText:find(": 2g 69s, 2g 69s, 2g 69s, 2g 69s, 2g 69s, 2g 69s and 13 more · median 2g 70s", 1, true),
    "six prices, then how many more: " .. similarRow(10373).tipText)
  reset()
end)

T("the list: at its end it is full (one line up hides the last line); goods: their note and no Check nearby now", function()
  reset({ [7] = THOR })
  QF.db.opt.sellRange = 20
  QF.showSell(THORIUM)
  for _ = 1, 40 do wheel(-1) end
  local L = shownLines()
  local last = lineText(L[#L])
  eq(last, "Ornate Mithril Pants | 40 (-15) | 38 | 2g 29s | 2g 45s 98c", "at the end: the last row, the farthest level")
  wheel(1)
  L = shownLines()
  ok(lineText(L[#L]) ~= last, "one line up: the last line no longer fits, so the end scrolled no further than it")
  QF.db.opt.sellRange = 10
  reset({ [7] = JUNK })
  QF.showSell("Junk Armor")
  eq(lineText(lineOf("note")), "Similar items are compared for armor and weapons only.")
  eq(B.checkNow.__enabled, false); eq(B.checkNow.tipText, "Only for armor and weapons: use Check this item now")
  local n = count("C_AuctionHouse.SendBrowseQuery")
  click(B.checkNow)
  eq(count("C_AuctionHouse.SendBrowseQuery"), n, "a click sends nothing")
end)

T("the reason: a no-suffix item's own listings are this exact item; no fair value with only another suffix's live listing: break-even", function()
  reset({ [7] = THOR })
  FAIR[12414] = { v = 22000, ev = "Some", nm = 3, no = 6, ns = 0, wm = 3, wo = 6, ws = 0 }
  QF.showSell(THORIUM)
  eq(plain(P.why.__text), "6 of this exact item are listed from 1g 94s, so it goes 1s under them.", "214: no suffix, the same item")
  FAIR[12414] = nil
  reset()
  QF.db.snap.F.t = NB.now - 4 * 86400 -- no scan in 3 days: only Check this item now's listing
  QF.fairChanged()
  bags()
  QF.showSell(PAUL)
  click(H.check)
  -- another suffix of the item: not counted (the price counts your suffix only, 23.5), so nothing similar is listed
  W.search = { { auctionID = 911, buyoutAmount = 120050, quantity = 1, timeLeft = 2, itemLink = NB.link(10390, "of the Champion") } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", W.lastKey); W.search = {}
  eq(plain(P.why.__text), "No fair value and nothing similar listed: it starts at break-even, 6g 61s 43c. Set the price yourself.")
  QF.db.snap.F.t = NB.scanAt
  QF.fairChanged()
  S.liveItem = {}
end)

T("Check nearby now's query: Robe for a robe, minLevel never under 1; off without a required level; the Sell tab's Scan fits its label", function()
  reset()
  local was = QF.db.items[10128]
  QF.db.items[10128] = was:gsub("^(%d+:%d+:)5:", "%120:") -- Revenant Chestplate as a robe
  QF.loadItems()
  QF.showSell(REV)
  click(B.checkNow)
  local inv = {}
  for _, f in ipairs(lastCall("C_AuctionHouse.SendBrowseQuery").args[1].itemClassFilters) do if f.inventoryType then inv[#inv + 1] = f.inventoryType end end
  table.sort(inv)
  eq(table.concat(inv, ","), "5,20", "a robe asks for Chest and Robe")
  QF.db.items[10128] = was
  QF.db.items[31338] = "4:4:7:2:5:10::100" -- req 5
  QF.db.items[31339] = "4:4:7:2::50::100" -- no required level known
  W.items[31338] = { name = "Low Legplates", class = 4, sub = 4, inv = 7, req = 5, ilvl = 10, vendor = 100 }
  W.items[31339] = { name = "Odd Legplates", class = 4, sub = 4, inv = 7, ilvl = 50, vendor = 100 }
  QF.loadItems()
  reset({ [7] = bagItem(31338), [8] = bagItem(31339) })
  advance(1)
  QF.showSell("Low Legplates")
  click(B.checkNow)
  local q = lastCall("C_AuctionHouse.SendBrowseQuery").args[1]
  eq(q.minLevel, 1, "req 5 - 10: never under 1"); eq(q.maxLevel, 15)
  QF.showSell("Odd Legplates")
  eq(B.checkNow.__enabled, false); eq(B.checkNow.tipText, "Its required level isn't known yet")
  QF.db.items[31338], QF.db.items[31339], W.items[31338], W.items[31339] = nil, nil, nil, nil
  QF.loadItems()
  reset()
  local scan = find(function(f) return f.__type == "Button" and f.__text == "Scan" end)
  eq(scan.__w, 72, "on the Sell tab Scan is as wide as its label, 72 at least")
  click(tab("Snipe"))
  eq(scan.__w, 164, "elsewhere 164")
  click(tab("Sell"))
end)

T("a posted item in view (213): Check nearby now off with its reason; its reason sentence and status; Check this item now closed", function()
  reset()
  click(post); advance(0.2); advance(1)
  W.manual = true
  click(post) -- Gaunt now pending: the line under Post cleared
  click(tileNamed(JADE)); advance(1)
  eq(B.checkNow.__enabled, false); eq(B.checkNow.tipText, "Already posted")
  local n = count("C_AuctionHouse.SendBrowseQuery")
  click(B.checkNow)
  eq(count("C_AuctionHouse.SendBrowseQuery"), n, "nothing sent")
  eq(plain(P.why.__text), "Posted for 8 h at 6g 67s. Its tile keeps its place with a check, so nothing moves under the mouse.")
  eq(status(), "Posted. Pick another item above, or Next.")
  -- the AH closed: Check this item now sends nothing
  reset()
  fire("AUCTION_HOUSE_CLOSED")
  slash("ledger")
  click(tab("Sell"))
  n = count("C_AuctionHouse.SendSearchQuery")
  click(H.check)
  eq(count("C_AuctionHouse.SendSearchQuery"), n, "closed: nothing sent"); eq(plain(B.cap.__text), "Open the Auction House")
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
end)

T("Cancel: Blizzard's error ends a cancel in flight with its words; the AH closing ends it too", function()
  reset()
  W.owned = { { auctionID = 7301, itemKey = { itemID = 9401, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 }, status = 0, quantity = 1,
    buyoutAmount = 40000, timeLeftSeconds = 3600, itemLink = "|cnIQ2:|Hitem:9401::::::::::::|h[Owned]|h|r" } }
  W.items[9401] = W.items[9401] or { name = "Owned", vendor = 100, inv = 3 }
  fire("OWNED_AUCTIONS_UPDATED")
  click(top.view.parts[2])
  advance(2)
  local r = page.aucList.rows[1]
  click(r.cancel)
  ok(S.cancel, "in flight")
  fire("AUCTION_HOUSE_SHOW_ERROR")
  eq(S.cancel, nil); eq(A.status.__text, "The cancel failed: see Blizzard's message")
  click(r.cancel)
  ok(S.cancel, "in flight again")
  fire("AUCTION_HOUSE_CLOSED")
  eq(S.cancel, nil, "the AH closing ends it")
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Sell"))
  eq(r.cancel.auctionID, 7301, "Cancel armed again, not waiting for the old one")
  W.owned = {}
  fire("OWNED_AUCTIONS_UPDATED")
  S.owned, S.ownedIDs = nil, nil
  advance(1)
  click(top.view.parts[1])
end)

T("a fresh browse without the focused item: group 1 comes from the browse (none listed), not the scan", function()
  reset()
  QF.showSell(REV); advance(1)
  local before = plain(lineOf("g1").fs[2].__text)
  click(B.checkNow)
  W.browse = { { itemKey = { itemID = 10203, itemLevel = 52, itemSuffix = 781, battlePetSpeciesID = 0 }, minPrice = 50000, totalQuantity = 3 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); W.browse = {}
  local after = plain(lineOf("g1").fs[2].__text)
  ok(before ~= after, "the scan's count was shown before: " .. before)
  ok(after:lower():find("none listed") ~= nil, "group 1 reads none listed: " .. after)
  S.live = {}
end)

-- 219 (spec 21.3, 21.5), last so their waits leave the scan's age in the tests above as it was -------------------------
T("219: released posts waiting change nothing: a Post all's CREATEDs that come first wait for its copies; one that left takes its own", function()
  local c2, c3 = copyOf(1), copyOf(1)
  reset({ [7] = c2, [8] = c3 })
  W.manual = true
  local logged = #QF.db.log
  QF.showSell(GAUNT); advance(1)
  click(post); fire("AUCTION_HOUSE_POST_ERROR")
  eq(#S.late, 1, "the Gauntlets' failed post waits 60 s for a late CREATED")
  QF.showSell(JADE); advance(1)
  eq(post.__text, "Post all 3")
  click(post)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 98001); fire("AUCTION_HOUSE_AUCTION_CREATED", 98002)
  eq(#postsLogged(logged), 0, "no copy gone yet: nothing logged"); eq(#S.pend.ids, 2, "both IDs wait on the Post all")
  W.bags[0][1], W.bags[0][8] = nil, nil -- the server took copies 1 and 3
  fire("UI_ERROR_MESSAGE", 1, "Internal auction error")
  ok(S.pend and S.pend.qty == 3, "an ID waits: the error never releases it"); eq(post.__text, "Posting...")
  bags()
  local p = postsLogged(logged)
  eq(#p, 2, "the two that left"); eq(p[1].id, 98001); eq(p[1].name, JADE); eq(p[2].id, 98002); eq(p[2].name, JADE)
  ok(S.posted[SIX[1].guid] and S.posted[c3.guid], "copies 1 and 3, by GUID"); eq(S.posted[c2.guid], nil)
  advance(60)
  eq(#postsLogged(logged), 2, "2 auctions, 2 posts"); eq(S.pend, nil); eq(S.posted[c2.guid], nil, "copy 2 never booked")
  eq(status(), "Posted 2 × " .. JADE .. " at 6g 67s each.")
  QF.showSell(CROWN); advance(1) -- the next post's CREATED is its own
  eq(W.bags[0][4].guid, SIX[4].guid)
  click(post)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 98003)
  W.bags[0][4] = nil
  bags()
  advance(61)
  p = postsLogged(logged)
  eq(#p, 3, "the Crown's post, nothing more"); eq(p[3].id, 98003); eq(p[3].name, CROWN)
  -- the failed post is this Post all itself (a retry): its 3 late posts wait, the retry's CREATEDs come first
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.manual = true
  logged = #QF.db.log
  click(post); fire("AUCTION_HOUSE_POST_ERROR")
  eq(#S.late, 3)
  advance(1)
  click(post)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 97001); fire("AUCTION_HOUSE_AUCTION_CREATED", 97002)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 97003)
  eq(#postsLogged(logged), 0, "the retry's IDs wait"); eq(#S.late, 0, "the retry is the newest post of each copy")
  W.bags[0][1], W.bags[0][2], W.bags[0][3] = nil, nil, nil
  bags()
  p = postsLogged(logged)
  eq(#p, 3); eq(p[1].id, 97001); eq(p[3].id, 97003); eq(p[3].name, JADE); eq(S.pend, nil); eq(focusName(), CROWN)
  -- a released post whose item has left still takes its late CREATED before a pending Post all with nothing gone
  reset({ [7] = copyOf(1), [8] = copyOf(1) })
  W.manual = true
  logged = #QF.db.log
  QF.showSell(GAUNT); advance(1)
  click(post); W.bags[0][2] = nil -- the call took it, then an error
  fire("UI_ERROR_MESSAGE", 1, "Something went wrong"); bags()
  QF.showSell(JADE); advance(1)
  click(post)
  eq(lastCall("C_AuctionHouse.PostItem").args[3], 3)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 96001)
  p = postsLogged(logged)
  eq(#p, 1); eq(p[1].name, GAUNT, "the Gauntlets' late CREATED"); eq(p[1].id, 96001); eq(S.pend.ids, nil, "nothing waits on the Post all")
  -- Blizzard asks to confirm a Post all: a CREATED meanwhile is not ours (no auction exists before the confirm)
  reset({ [2] = copyOf(1), [3] = copyOf(1) })
  W.manual = true
  logged = #QF.db.log
  click(post); fire("AUCTION_HOUSE_POST_WARNING")
  fire("AUCTION_HOUSE_AUCTION_CREATED", 96101)
  p = postsLogged(logged)
  eq(#p, 1, "not ours: logged at once"); eq(p[1].name, nil, "unfilled"); eq(S.pend.ids, nil)
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("219: an item search answer ends the wait of the item it answers, in view or not (never only the item in view's)", function()
  reset({ [7] = JUNK })
  autoOn()
  QF.showSell(GAUNT); advance(0.25) -- the Gauntlets' browse out
  QF.showSell("Junk Armor"); advance(0.25) -- Junk Armor's item search out
  sendsOnly("back to the Gauntlets", function() QF.showSell(GAUNT) end, 0)
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  eq(post.__text, "Checking...", "the Gauntlets still wait for their browse")
  sendsOnly("back to Junk Armor", function() QF.showSell("Junk Armor") end, 0)
  advance(1)
  ok(post.post, "its answer came while it was out of view: no wait"); eq(post.__text, "Post · 3s 01c")
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.")
  advance(5)
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.", "its 5 s ended with its answer")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("219: an answer that came while its item was out of view and moved its price holds Post 1 s when that item is shown", function()
  reset()
  autoOn()
  W.manual = true
  S.checked["near:" .. SIX[2].guid .. ":" .. QF.db.opt.sellRange] = W.time -- the Gauntlets checked just now: no search
  click(tileNamed(REV)); advance(0.25) -- the chestplate's browse out
  eq(post.__text, "Checking...")
  click(tileNamed(GAUNT)); advance(1)
  eq(post.__text, "Post · 3g 99s")
  click(post)
  click(tab("Snipe"))
  W.browse = {}
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- the chestplate's answer, out of view, the page hidden
  W.bags[0][2] = nil
  fire("AUCTION_HOUSE_AUCTION_CREATED", 99001); bags()
  eq(S.focus, SIX[3].guid, "the advance, the page hidden")
  advance(2)
  sendsOnly("Sell shown", function() click(tab("Sell")) end, 0)
  eq(focusName(), REV); eq(post.post, nil, "its price moved (4g 56s 99c to 7g 93s): 1 s"); eq(post.__text, "Ready in 1 s")
  advance(1)
  eq(post.__text, "Post · 7g 93s"); ok(post.post)
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("221: a failed post waiting, a Post all with slow per-auction CREATEDs: copy 1 booked, then CREATED 2 before copy 2 leaves: its ID waits", function()
  local c2, c3 = copyOf(1), copyOf(1)
  reset({ [7] = c2, [8] = c3 })
  W.manual = true
  local logged = #QF.db.log
  QF.showSell(GAUNT); advance(1.1)
  click(post); fire("AUCTION_HOUSE_POST_ERROR")
  eq(#S.late, 1, "the Gauntlets' failed post waits in S.late")
  QF.showSell(JADE); advance(1.1)
  click(post)
  W.bags[0][1] = nil; bags()
  fire("AUCTION_HOUSE_AUCTION_CREATED", 94001)
  eq(#postsLogged(logged), 1, "copy 1 booked"); eq(S.pend and S.pend.n, 1)
  advance(6)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 94002)
  eq(#postsLogged(logged), 1, "CREATED 2 before copy 2 leaves: nothing logged"); eq(#S.pend.ids, 1, "its ID waits on the Post all")
  W.bags[0][7] = nil; bags()
  advance(6)
  W.bags[0][8] = nil; bags()
  fire("AUCTION_HOUSE_AUCTION_CREATED", 94003)
  advance(61)
  local p = postsLogged(logged)
  eq(#p, 3, "3 posts, nothing unfilled")
  for i = 1, 3 do eq(p[i].id, 94000 + i); eq(p[i].name, JADE) end
  eq(S.pend, nil); eq(status(), "Posted 3 × " .. JADE .. " at 6g 67s each.")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("221: the arrival's search waiting for the throttle: 'Checking nearby...' under Post", function()
  reset()
  autoOn()
  W.ready = false
  sendsOnly("the Gauntlets' tile, the throttle busy", function() click(tileNamed(GAUNT)) end, 0)
  eq(post.__text, "Checking...")
  eq(status(), "Checking nearby... Post unlocks with the answer, within seconds.")
  W.ready = true
  runTickers() -- ready, but THROTTLED_SYSTEM_READY not here yet: still waiting
  eq(post.__text, "Checking..."); eq(status(), "Checking nearby... Post unlocks with the answer, within seconds.", "ready before the event")
  -- not gear: the item search waiting for the throttle has its own words
  reset({ [7] = JUNK })
  autoOn()
  W.ready = false
  sendsOnly("Junk Armor, the throttle busy", function() QF.showSell("Junk Armor") end, 0)
  eq(post.__text, "Checking...")
  eq(status(), "Checking this item... Post unlocks with the answer, within seconds.")
  advance(1)
  W.ready = true
  click(H.check) -- Check this item now's answer moves the price before the event: it ends the wait with the 1 s hold
  W.search = { { auctionID = 650, buyoutAmount = 900, quantity = 1, itemLink = JUNK.link } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  W.search = {}
  eq(post.post, nil, "the price moved: held 1 s"); eq(post.__text, "Ready in 1 s")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("221: last-scan words: Check nearby now's answer arms Post at once (no 1 s); an answered search of either kind clears the words, also for a non-gear item's own late item search", function()
  reset()
  autoOn()
  QF.showSell(GAUNT); advance(5.1)
  eq(post.__text, "Post · 3g 99s"); eq(status(), "No fresh answer: the prices are from your last scan.")
  advance(1)
  sendsOnly("Check nearby now", function() click(B.checkNow) end, 1)
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- moves the price: no wait, so no hold
  ok(post.post, "armed at once"); eq(post.__text, "Post · 5g 97s")
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.")
  -- Check this item now's answer clears the browse's last-scan words, also when the item comes back under 60 s
  reset()
  autoOn()
  QF.showSell(GAUNT); advance(5.1)
  eq(status(), "No fresh answer: the prices are from your last scan.")
  click(H.check)
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = SIX[2].id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.")
  QF.showSell(CROWN); advance(1)
  sendsOnly("back under 60 s", function() QF.showSell(GAUNT) end, 0)
  advance(1)
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.", "answered: not the last-scan words")
  eq(#violations, 0, table.concat(violations, "; "))
  -- not gear: its own item search answers after the 5 s; that clears the words too, also back under 60 s
  reset({ [7] = JUNK })
  autoOn()
  QF.showSell("Junk Armor"); advance(5.1)
  eq(status(), "No fresh answer: the prices are from your last scan.")
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.", "late item answer: words gone in view")
  ok(post.post, "late item answer: armed at once (no wait was running, so no 1 s)"); eq(post.__text, "Post · 3s 01c")
  QF.showSell(CROWN); advance(1)
  sendsOnly("Junk back under 60 s", function() QF.showSell("Junk Armor") end, 0)
  advance(1)
  eq(status(), "1 auction for 8 h. Once it is confirmed, the next item comes up.", "Junk back under 60 s: not the last-scan words")
  eq(#violations, 0, table.concat(violations, "; "))
end)

-- The suffix model's inputs from Sell (docs/V2_SELL_FOCUS_SPEC.md 23.3): answers that already arrived, nothing sent.
T("23: Sell's answers into db.live, nothing sent: a browse row (one price, its count), an item search (each suffix's 10 cheapest, yours out); not yours, not grouped, not goods; the real model reads them", function()
  reset()
  QF.db.live.F = {}
  QF.db.sfxId[777] = "of the Defender"
  QF.showSell(REV); advance(1)
  local asks = QF.ledger().asks
  local keep = asks[10203]
  asks[10203] = { 61000 } -- an open post of yours: a browse row whose cheapest is it is yours
  click(B.checkNow)
  W.browse = {
    { itemKey = { itemID = 10128, itemLevel = 49, itemSuffix = 777, battlePetSpeciesID = 0 }, minPrice = 68300, totalQuantity = 3 },
    { itemKey = { itemID = 10164, itemLevel = 53, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 50000, totalQuantity = 4 },
    { itemKey = { itemID = 10203, itemLevel = 52, itemSuffix = 777, battlePetSpeciesID = 0 }, minPrice = 61000, totalQuantity = 2,
      containsOwnerItem = true },
  }
  local n0 = #calls
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  W.browse = {}
  for i = n0 + 1, #calls do ok(not calls[i].name:find("^C_AuctionHouse%.Send"), "the answer sent " .. calls[i].name) end
  eq(QF.db.live.F["10128"]["of the Defender"], W.time .. ":3:68300", "this item's row: its cheapest, its count")
  eq(QF.db.live.F["10164"], nil, "itemSuffix 0 (grouped variants): says nothing of a suffix")
  eq(QF.db.live.F["10203"], nil, "yours: not market evidence")
  asks[10203] = keep
  local key = QF.keyFromLink(SIX[3].link)
  local f = select(5, realMarket(key, 10128))
  eq(f.key.n, 3, "the real model reads it: the newest view of this key"); eq(f.key.scan, nil)
  eq(realMarket(key, 10128), (QF.fair("10128", 10128, nil, nil, (function() local x = QF.factsFor(10128); x.sfx = "of the Defender"; return x end)()).v))
  -- Check this item now's answer: every suffix in it, yours out, the 10 cheapest; it replaces the browse row's look
  click(H.check)
  W.search = {}
  for i = 1, 12 do
    W.search[i] = { auctionID = 700 + i, buyoutAmount = 70000 + i * 100, quantity = 1, timeLeft = 2, itemLink = NB.link(10128, "of the Defender"),
      containsOwnerItem = i == 1 }
  end
  W.search[13] = { auctionID = 720, buyoutAmount = 99000, quantity = 1, timeLeft = 2, itemLink = NB.link(10128, "of the Champion") }
  n0 = #calls
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10128, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  W.search = {}
  for i = n0 + 1, #calls do ok(not calls[i].name:find("^C_AuctionHouse%.Send"), "the answer sent " .. calls[i].name) end
  eq(QF.db.live.F["10128"]["of the Defender"], W.time .. ":11:70200,70300,70400,70500,70600,70700,70800,70900,71000,71100",
    "11 not yours: the 10 cheapest")
  eq(QF.db.live.F["10128"]["of the Champion"], W.time .. ":1:99000")
  f = select(5, realMarket(key, 10128))
  eq(f.key.n, 11); eq(f.key.view.w, 5, "at most 5 listings' worth")
  -- your own listing at the scan (Jade's 6g 99s 99c post) is never this key's evidence
  local jade = select(5, realMarket(QF.keyFromLink(SIX[1].link), SIX[1].id))
  eq(jade.key and jade.key.prices, nil, "Jade of the Champion: only yours was listed")
  -- goods: nothing written
  W.search = { { auctionID = 650, buyoutAmount = 900, quantity = 1, itemLink = JUNK.link } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  W.search = {}
  eq(QF.db.live.F["5000"], nil, "not gear")
  QF.db.live.F = {}
  QF.fairChanged()
  S.liveItem, S.live = {}, {}
  eq(#violations, 0, table.concat(violations, "; "))
  reset()
end)

-- A one-suffix check stays (docs/V043_SPEC.md 8): an exact key's answer is its suffix's newest look in db.live too.
T("exact_answer_recorded: an exact key's answer into db.live, its suffix only, QF.onLive once; every listing as before; none found writes nothing", function()
  reset()
  QF.db.live.F = {}
  QF.db.sfxId[777] = "of the Defender"
  local fired = {}
  QF.onLive(function(id) fired[#fired + 1] = id end)
  local function answer(k, rows)
    W.search = rows
    local n0 = #calls
    fire("ITEM_SEARCH_RESULTS_UPDATED", k)
    W.search = {}
    for i = n0 + 1, #calls do ok(not calls[i].name:find("^C_AuctionHouse%.Send"), "the answer sent " .. calls[i].name) end
  end
  local function row(id, p, sfx, mine)
    return { auctionID = id, buyoutAmount = p, quantity = 1, timeLeft = 2, itemLink = NB.link(10128, sfx), containsOwnerItem = mine }
  end
  local exact = { itemID = 10128, itemLevel = 49, itemSuffix = 777, battlePetSpeciesID = 0 }
  answer(exact, { row(801, 70100, "of the Defender"), row(802, 70200, "of the Defender"), row(803, 60000, "of the Defender", true) })
  eq(QF.db.live.F["10128"]["of the Defender"], W.time .. ":2:70100,70200", "its others' prices, yours out")
  eq(#fired, 1, "QF.onLive once"); eq(fired[1], 10128)
  eq(S.liveItem[10128], nil, "an exact key's answer is not every listing")
  local f = select(5, realMarket(QF.keyFromLink(SIX[3].link), 10128))
  eq(f.key.n, 2, "the real model reads it"); eq(f.key.scan, nil)
  -- every listing: each suffix, and the item's live set, as before
  answer({ itemID = 10128, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
    { row(811, 71000, "of the Defender"), row(812, 99000, "of the Champion") })
  eq(QF.db.live.F["10128"]["of the Defender"], W.time .. ":1:71000"); eq(QF.db.live.F["10128"]["of the Champion"], W.time .. ":1:99000")
  eq(#fired, 3, "one per suffix"); eq(#S.liveItem[10128].list, 2)
  -- none found: nothing written (recordLive refuses an empty list); the key's low says none
  QF.db.live.F, S.liveItem = {}, {}
  answer(exact, { row(821, 50000, "of the Defender", true) })
  eq(QF.db.live.F["10128"], nil, "only yours: nothing recorded"); eq(#fired, 3)
  local lo = S.lows[Core.itemKeyString(exact)]
  eq(lo.n, 0); eq(lo.low, nil); eq(lo.t, W.time)
  table.remove(QF.onLive)
  QF.db.live.F = {}
  QF.fairChanged()
  S.liveItem, S.live = {}, {}
  eq(#violations, 0, table.concat(violations, "; "))
  reset()
end)

-- The price fix (ledger 214-217, spec 22): the screenshot's numbers on Revenant Chestplate "of the Defender" (fair
-- 12g 83s here), Check nearby now answering 3 of it from 6g 83s and Overlord's Chestplate with the suffix at 11g 37s 99c.
T("214-217: this exact item listed sets Suggested and Quick; the reasons; 'N listed, from'; the marker; the header; copper", function()
  reset()
  local fair0 = FAIR[10128]
  FAIR[10128] = { v = 128300, ev = "Some", nm = 11, no = 26, ns = 3, wm = 11, wo = 10, ws = 9 } -- held: Sell's screens only
  QF.fairChanged(); bags()
  QF.db.sfxId[777] = "of the Defender"
  local function browse(rows)
    click(B.checkNow)
    W.browse = {}
    for i, r in ipairs(rows) do
      W.browse[i] = { itemKey = { itemID = r[1], itemLevel = r[2], itemSuffix = 777, battlePetSpeciesID = 0 }, minPrice = r[3],
        totalQuantity = r[4], containsOwnerItem = r[5] }
    end
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    W.browse = {}
  end
  QF.showSell(REV); advance(1)
  browse({ { 10203, 52, 113799, 1 } }) -- without this exact item: the rival as before, its copper kept on the card
  eq(plain(P.cards[1].price.__text), "11g 36s 99c", "Suggested 1s under Overlord's Chestplate")
  ok(plain(P.why.__text):find('is listed at 11g 37s 99c, so it goes 1s under it', 1, true), plain(P.why.__text))
  browse({ { 10128, 49, 68300, 3 }, { 10203, 52, 113799, 1 } })
  eq(plain(P.cards[1].price.__text), "6g 82s"); eq(plain(P.cards[2].price.__text), "6g 82s", "Quick too")
  eq(post.post and post.post.buyout, 68200, "Post arms at it")
  eq(plain(P.why.__text), "3 of this exact item are listed from 6g 83s, so it goes 1s under them.")
  local realW, g1 = M.GetStringWidth, lineOf("listing")
  eq(lineText(g1), REV .. " | live | 3 listed, from 6g 83s", "a browse row: its count with its cheapest (216)")
  ok(g1.tipText:find("3 listings, from this price: only the cheapest price is known", 1, true), g1.tipText)
  eq(lineText(lineOf("marker")), "> | Your price · cheapest here | not listed yet | 6g 82s")
  browse({ { 10128, 49, 68300, 3, true }, { 10203, 52, 113799, 1 } }) -- one of the 3 yours, at another price: 2 others
  eq(plain(P.why.__text), "2 of this exact item are listed from 6g 83s, so it goes 1s under them.")
  eq(lineText(lineOf("listing")), REV .. " | live | 2 listed, from 6g 83s", "the others' count")
  eq(QF.db.live.F["10128"]["of the Defender"], W.time .. ":2:68300", "and recorded so")
  browse({ { 10128, 49, 68300, 1, true } })
  eq(QF.db.live.F["10128"]["of the Defender"], W.time .. ":1:68300", "a lone row with the flag at another price stays one (7.6)")
  browse({ { 10128, 49, 68300, 3 }, { 10203, 52, 30000, 5 } }) -- a similar browse row of 5 from 3g 00s: 1 to 5 cheaper
  local g3 = lineOf("g3")
  eq(plain(g3.fs[2].__text), "4-8 cheaper", "its 4 others maybe cheaper; '5 items · ' left out, no room for it here")
  ok(g3.tipText:find(" 9 listings over 5 items; 4-8 of them are cheaper than yours.", 1, true), g3.tipText)
  browse({ { 10128, 49, 68300, 3 }, { 10203, 52, 113799, 1 } })
  click(P.cards[2])
  eq(plain(P.why.__text), "Quick: 1s under the cheapest of this exact item, 6g 83s.")
  browse({ { 10128, 49, 120000, 1 }, { 10203, 52, 105000, 1 } }) -- a similar item at 80% of fair or more is lower: Quick is today's
  click(P.cards[2])
  eq(plain(P.cards[1].price.__text), "11g 99s"); eq(plain(P.cards[2].price.__text), "10g 49s")
  eq(plain(P.why.__text), "Quick: 1s under the cheapest similar listing at 80% of fair value or more. Sells fastest, makes least.")
  browse({ { 10128, 49, 160376, 1 } }) -- over 1.25 x fair (D1): not followed; Suggested is your usual 1.25 x fair
  click(P.cards[1])
  eq(plain(P.cards[1].price.__text), "16g 03s"); eq(plain(P.cards[2].price.__text), "12g 83s", "Quick: fair value")
  browse({ { 10128, 49, 160375, 1 } }) -- exactly 1.25 x fair: followed
  eq(plain(P.cards[1].price.__text), "16g 02s 75c")
  eq(plain(P.why.__text), "1 of this exact item is listed at 16g 03s 75c, so it goes 1s under it.")
  browse({ { 10128, 49, 160376, 3 } }) -- D1 is for a lone listing: 3 over 1.25 x fair are followed
  eq(plain(P.cards[1].price.__text), "16g 02s 76c")
  eq(plain(P.why.__text), "3 of this exact item are listed from 16g 03s 76c, so it goes 1s under them.")
  browse({ { 10128, 49, 68300, 3 }, { 10203, 52, 113799, 1 } })
  click(P.cards[4]) -- Your usual 1.25 x 12g 83s: the browse row is 1 to 3 listings under it
  eq(lineText(lineOf("marker")), "> | Your price · 1-3 cheaper above | not listed yet | 16g 03s")
  -- below break-even: held there, said plainly
  click(P.cards[1])
  browse({ { 10128, 49, 30000, 2 } })
  eq(plain(P.cards[1].price.__text), "3g 78s 56c")
  eq(plain(P.why.__text), "2 of this exact item are listed from 3g 00s, under your break-even 3g 78s 56c, so it is held at break-even.")
  eq(P.why.__tc[1], 0xe8 / 255, "amber")
  browse({ { 10128, 49, 37900, 1 } })
  eq(plain(P.why.__text), "1 of this exact item is listed at 3g 79s, within 1s of your break-even 3g 78s 56c, so it is held at break-even.")
  eq(lineText(lineOf("listing")), REV .. " | live | from 3g 79s", "a browse row of 1: its price only")
  browse({ { 10128, 49, 37856, 1 } })
  ok(plain(P.why.__text):find("at 3g 78s 56c, within 1s of your break-even", 1, true), "at break-even is not under it: " .. plain(P.why.__text))
  -- the group 3 header: numbers only, never into Listed, at every Levels and however wide the font draws
  for x = 0, 20 do
    QF.db.opt.sellRange = x
    QF.showSell(GAUNT); QF.showSell(REV)
    local h = lineOf("g3").fs[3]
    ok(plain(h.__text):find("^%d+%-%d+$"), "numbers only: " .. plain(h.__text)); ok(h.__w <= 466 - 400 - 8, "at Levels " .. x)
  end
  QF.db.opt.sellRange = 10
  M.GetStringWidth = function(f) return realW(f) * 2 end
  QF.showSell(GAUNT); QF.showSell(REV)
  M.GetStringWidth = realW
  eq(lineOf("g3").fs[3].__w, 58, "capped before Listed")
  -- a tile: copper where it fits, table money where not; the tooltip always exact
  S.live = {}
  QF.showSell(REV)
  ok(tileNamed(REV).tipText:find("suggested 4g 56s 99c", 1, true), tileNamed(REV).tipText)
  eq(plain(tileNamed(REV).text.__text), "4g 56s")
  M.GetStringWidth = function(f) return realW(f) * 0.8 end -- a narrower font: the copper fits
  QF.showSell(GAUNT); QF.showSell(REV)
  M.GetStringWidth = realW
  eq(plain(tileNamed(REV).text.__text), "4g 56s 99c", "exact where it fits")
  QF.showSell(REV)
  typePrice("0", "56", "99")
  eq(plain(tileNamed(REV).text.__text), "56s 99c")
  FAIR[10128] = fair0
  reset()
end)

-- no-suffix goods by their item search: each row counts 1; under the vendor price + 1c (no cost known) it is held there
T("214: an item search's rows of this item, no suffix, no cost: held at the vendor price + 1c", function()
  reset({ [7] = THOR })
  local vendor = W.items[12414].vendor
  W.items[12414].vendor = 5000
  FAIR[12414] = { v = 22000, ev = "Some", nm = 3, no = 6, ns = 0, wm = 3, wo = 6, ws = 0 }
  bags()
  QF.showSell(THORIUM); advance(1)
  click(H.check)
  W.search = { { auctionID = 912, buyoutAmount = 4000, quantity = 1, timeLeft = 2, itemLink = THOR.link },
    { auctionID = 913, buyoutAmount = 4500, quantity = 1, timeLeft = 3, itemLink = THOR.link } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", W.lastKey); W.search = {}
  eq(plain(P.why.__text), "2 of this exact item are listed from 40s 00c, under the vendor price + 1c, so it is held there.")
  eq(plain(P.cards[1].price.__text), "50s 01c")
  W.items[12414].vendor, FAIR[12414], S.liveItem = vendor, nil, {}
  reset()
end)

T("23: the Fair card on the suffix model: the long words over 2 lines give the short ones (the tooltip keeps the long); Quick capped by Suggested says so", function()
  reset()
  local stub = QF.market
  QF.market = realMarket
  QF.db.live.F = {}
  QF.fairChanged()
  QF.showSell(JADE); advance(1)
  QF.db.sfxId[12753] = "of the Champion"
  click(B.checkNow)
  W.browse = { { itemKey = { itemID = SIX[1].id, itemLevel = 50, itemSuffix = 12753, battlePetSpeciesID = 0 }, minPrice = 68300,
    totalQuantity = 3 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  W.browse = {}
  click(P.cards[3])
  local f = select(5, QF.market(QF.keyFromLink(SIX[1].link), SIX[1].id))
  eq(plain(P.why.__text), "Fair value " .. plain(QF.money(f.v, "table")) .. ", " .. f.ev .. " evidence: " .. plain(QF.fairSources(f)) .. ".",
    "the short words")
  ok(plain(P.cards[3].tipText):find(plain(QF.fairSources(f, true)), 1, true), "the card's tooltip: the long words")
  ok(#QF.fairSources(f, true) > 120, "the long words pass 2 lines here")
  QF.market = stub
  QF.db.live.F, S.live = {}, {} -- the browse row's 3 at 6g 83s would set Suggested (214, not lone: D1 does not hold it)
  QF.fairChanged()
  -- Quick: never above Suggested (a last sale under fair sets Suggested)
  local real = Core.sellPrice
  Core.sellPrice = function(o) o.last = 50000; return real(o) end
  QF.fairChanged(); QF.showSell(JADE)
  click(P.cards[2])
  eq(plain(P.cards[1].price.__text), "5g 00s"); eq(plain(P.cards[2].price.__text), "5g 00s")
  eq(plain(P.why.__text), "Quick: never above Suggested, so it is 5g 00s too.")
  Core.sellPrice = real
  QF.fairChanged()
  reset()
end)

T("259: Sell prices by fair value, never the resale: a resale under fair value changes no price and no word", function()
  reset()
  local stub, real, fairs = QF.market, Core.sellPrice, {}
  Core.sellPrice = function(o) fairs[#fairs + 1] = o.fair; return real(o) end
  local function look()
    fairs = {}
    QF.fairChanged(); QF.showSell(JADE); advance(1)
    local t = { why = plain(P.why.__text), fairs = table.concat(fairs, ",") }
    for i = 1, 3 do t[i] = plain(P.cards[i].price.__text) .. "|" .. tostring(P.cards[i].tipText) end
    return t
  end
  local fine, err = pcall(function()
    local before = look()
    QF.market = function(...)
      local v, ev, w, h, f = stub(...)
      if f and f.v then f.r, f.rTerm, f.rIn = math.floor(f.v / 2), "next", { fair = f.v, next = math.floor(f.v / 2) } end
      return v, ev, w, h, f
    end
    local after = look()
    local f = select(5, QF.market(QF.keyFromLink(SIX[1].link), SIX[1].id))
    ok(f.r < f.v, "the resale is under fair value here"); ok(#fairs > 0, "Sell priced its rows")
    eq(after.fairs, before.fairs, "Core.sellPrice gets fair value, row by row")
    for i = 1, 3 do eq(after[i], before[i], "card " .. i .. ": the same price and words") end
    eq(after.why, before.why, "the same reason")
    for i = 1, 3 do ok(not after[i]:find("resale", 1, true), "no resale on card " .. i) end
    ok(not after.why:find("resale", 1, true), "no resale in the reason")
  end)
  QF.market, Core.sellPrice = stub, real
  QF.fairChanged()
  reset()
  if not fine then error(err, 0) end
end)

T("217: the reason's Your usual (a last sale with copper), the cap and the 'above you' tail in exact money", function()
  reset()
  local real, last, tweak = Core.sellPrice, nil, nil
  Core.sellPrice = function(o)
    if last then o.last = last end
    local r = real(o)
    if tweak then tweak(r) end
    return r
  end
  -- the branch flags are forced after the price: only the sentence's money is checked here
  local function why(name, l, t)
    last, tweak = l, t
    QF.fairChanged(); QF.showSell(name)
    return plain(P.why.__text)
  end
  eq(why(JADE, 66799),
    'Your usual 6g 67s 99c stands: it is under the top quarter (6g 99s 99c) of 4 similar listings. Only yours is listed with "of the Champion".')
  eq(why(JADE, 66799, function(r) r.capped = true end),
    'Kept 1s under the top quarter (6g 99s 99c) of 4 similar listings, down from your usual 6g 67s 99c.')
  eq(why(JADE, 66799, function(r) r.fairFloor = true end),
    'Held at fair value: your usual 6g 67s 99c is over the top quarter (6g 99s 99c) of 4 similar listings.')
  eq(why(REV, 79399, function(r) r.exact, r.exactN, r.counted = nil, nil, 0 end),
    'No similar listing counted, too few to compare: your usual 7g 93s 99c. The other "of the Defender" is above you, at 4g 57s 99c.')
  eq(why(CROWN, 81799),
    'Lofty Helm "of the Knight" is listed at 7g 58s 99c, so it goes 1s under it; your usual 8g 17s 99c would sit above it.')
  Core.sellPrice = real
  QF.fairChanged()
  reset()
end)
-- A browse row holding your copies (7.6): its cheapest yours keeps its total; else your copies in it (that item and
-- suffix, asking more than its cheapest) come off the others' count, so D1 sees a lone listing as one.
T("7.6: a browse row holding yours: its cheapest yours keeps its total; your copies in it come off the others' count (D1 then holds back a lone one)", function()
  reset()
  local fair0 = FAIR[10128]
  FAIR[10128] = { v = 128300, ev = "Some", nm = 11, no = 26, ns = 3, wm = 11, wo = 10, ws = 9 }
  QF.fairChanged(); bags()
  QF.db.sfxId[777] = "of the Defender"
  QF.db.live.F = {}
  local function browse(rows)
    click(B.checkNow)
    W.browse = {}
    for i, r in ipairs(rows) do
      W.browse[i] = { itemKey = { itemID = r[1], itemLevel = r[2], itemSuffix = 777, battlePetSpeciesID = 0 }, minPrice = r[3],
        totalQuantity = r[4], containsOwnerItem = r[5] }
    end
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    W.browse = {}
  end
  QF.showSell(REV); advance(1)
  local asks = QF.ledger().asks
  asks[10128] = { 55500 }
  browse({ { 10128, 49, 55500, 3, true }, { 10203, 52, 113799, 1 } }) -- 3 in the row, its cheapest your ask
  eq(lineText(lineOf("listing")), REV .. " | live | 3 listed, from 5g 55s | [Yours]", "its cheapest yours: all 3 counted")
  eq(lineText(lineOf("marker")), "> | Your price · 1-3 cheaper above, yours | not listed yet | 11g 36s 99c")
  eq(QF.db.live.F["10128"], nil, "yours: not recorded")
  -- your posts: 2 of this item and suffix at 40g (a Post all), one with another suffix, one under the row's cheapest
  -- (it would be the cheapest if it were up) and another item's with the suffix: only the first 2 are in the row
  local function posted(id, sfx, amt)
    QF.db.log[#QF.db.log + 1] = { t = W.time - 60, e = "post", name = NB.name(id, sfx), key = NB.key(id, sfx), link = NB.link(id, sfx),
      amt = amt, dur = 2, qty = 1, house = "F" }
  end
  posted(10128, "of the Defender", 400000); posted(10128, "of the Defender", 400000); posted(10128, "of the Champion", 400000)
  posted(10128, "of the Defender", 150000); posted(10203, "of the Defender", 400000)
  QF.fairChanged(); QF.showSell(REV)
  browse({ { 10128, 49, 200000, 3, true } }) -- your 2 and one other seller's at 20g (over 1.25 x fair 12g 83s)
  eq(lineText(lineOf("listing")), REV .. " | live | from 20g 00s", "one other seller's")
  eq(QF.db.live.F["10128"]["of the Defender"], W.time .. ":1:200000", "recorded as one")
  eq(plain(P.cards[1].price.__text), "16g 03s", "a lone listing over 1.25 x fair is not followed (D1): your usual")
  browse({ { 10128, 49, 200000, 4, true } }) -- 2 others
  eq(lineText(lineOf("listing")), REV .. " | live | 2 listed, from 20g 00s")
  eq(plain(P.why.__text), "2 of this exact item are listed from 20g 00s, so it goes 1s under them.")
  eq(plain(P.cards[1].price.__text), "19g 99s")
  FAIR[10128] = fair0
  QF.db.live.F, S.live = {}, {}
  -- an item without a suffix (itemSuffix 0): your copies of that item are in its row
  reset({ [7] = THOR })
  posted(12414, nil, 9000); posted(12414, nil, 9000)
  QF.fairChanged(); QF.showSell(THORIUM)
  click(B.checkNow)
  W.browse = { { itemKey = { itemID = 12414, itemLevel = 63, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 4000, totalQuantity = 4,
    containsOwnerItem = true } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  W.browse = {}
  eq(lineText(lineOf("listing")), THORIUM .. " | live | 2 listed, from 40s 00c", "4 less your 2")
  QF.db.live.F, S.live = {}, {}
  reset()
end)

-- the Fair card's long words when they fit in 2 lines (23.4); a no-suffix gear item's item search recorded as "0" (23.3)
T("23: the Fair card keeps its long words when they fit; a no-suffix gear item's item search is recorded as '0'", function()
  reset()
  QF.showSell(JADE); advance(1)
  click(P.cards[3])
  eq(plain(P.why.__text), "Fair value 5g 34s, Solid evidence: 9 similar items (req. 43-49), 6 listings at your last scan, 1 sale.")
  reset({ [7] = THOR })
  QF.db.live.F = {}
  QF.showSell(THORIUM); advance(1)
  click(H.check)
  W.search = { { auctionID = 912, buyoutAmount = 4000, quantity = 1, timeLeft = 2, itemLink = THOR.link },
    { auctionID = 913, buyoutAmount = 4500, quantity = 1, timeLeft = 3, itemLink = THOR.link } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", W.lastKey); W.search = {}
  eq(QF.db.live.F["12414"] and QF.db.live.F["12414"]["0"], W.time .. ":2:4000,4500", "no suffix: \"0\"")
  QF.db.live.F, S.liveItem = {}, {}
  QF.fairChanged()
  reset()
end)

T("S.onLive: once per item search answer, UPDATED and ADDED alike, after db.live is written (Price check's repaint)", function()
  local seen = {}
  local n0 = #S.onLive
  S.onLive(function(k) seen[#seen + 1] = { id = k.itemID, live = QF.db.live.F["12414"] and QF.db.live.F["12414"]["0"] } end)
  QF.db.live.F = {}
  W.search = { { auctionID = 914, buyoutAmount = 4000, quantity = 1, timeLeft = 2, itemLink = THOR.link } }
  local k = { itemID = 12414, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
  fire("ITEM_SEARCH_RESULTS_UPDATED", k)
  eq(#seen, 1, "once for UPDATED"); eq(seen[1].id, 12414); eq(seen[1].live, W.time .. ":1:4000", "after recordLive")
  fire("ITEM_SEARCH_RESULTS_ADDED", k)
  eq(#seen, 2, "once for ADDED")
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 12414, itemLevel = 40, itemSuffix = 0, battlePetSpeciesID = 0 })
  eq(#seen, 3, "a specific key's answer too (Price check checks the itemID)")
  W.search = {}
  table.remove(S.onLive, n0 + 1)
  QF.db.live.F, S.liveItem = {}, {}
  QF.fairChanged()
end)

T("282: Check this item now with no key to ask (goods whose item level the game has not loaded): nothing sent, the caption says so", function()
  reset({ [7] = JUNK })
  QF.showSell("Junk Armor")
  local searchKey = QF.searchKey
  QF.searchKey = function() end
  sendsOnly("no key", function() click(H.check) end, 0)
  QF.searchKey = searchKey
  eq(plain(B.cap.__text), "Item info loading: press again")
  sendsOnly("a key again", function() click(H.check) end, 1)
  W.items[5000].ilvl = 0 -- the client gives no item level now: the row's own 30 still asks the exact key
  local fine, err = pcall(sendsOnly, "the row's item level", function() click(H.check) end, 1)
  W.items[5000].ilvl = nil
  if not fine then error(err, 0) end
  eq(keyStr(lastCall("C_AuctionHouse.SendSearchQuery").args[1]), "5000:30:0:0")
  eq(#violations, 0, table.concat(violations, "; "))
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
