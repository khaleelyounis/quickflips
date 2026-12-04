-- Explore tab test (Lua 5.1), from the repo root: lua5.1 tests/glue_explore_test.lua
-- Loads every file listed in QuickFlips.toc into one mock WoW (the world of glue_sell_test.lua: every mock API and
-- frame-method call recorded, a query outside a press or with the AH closed or busy is a violation), fills a small
-- snapshot with the traps of docs/V3_EXPLORE_SPEC.md 15.2 and drives Explore v3: the job and its phases, the suffix
-- classes, the resale value, Steals and the left-out, the rule boxes, Check now and Buy (P13, the live re-judge, the
-- caps), Search ideas and their cards, Add to Snipe, Edit first, the states and invalidation. Exit code 1 on any failure.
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
local W = { time = 1796058800, subNames = {}, rows = {}, money = 10 ^ 9, ready = true, map = 1456, items = {}, bags = {}, search = {}, owned = {}, sold = {},
  keyInfo = {}, cancelCost = {}, timers = {}, tickers = {}, printed = {}, tooltipHooks = {}, browse = {}, full = true,
  posts = {}, nextAuction = 70000 }

-- mock frames: any CamelCase method exists and is recorded; mock state lives in __ fields
local frames, M, Obj = {}, {}, {}
function M.SetScript(f, k, fn) f.__scripts[k] = fn end
function M.GetScript(f, k) return f.__scripts[k] end
function M.GetParent(f) return f.__parent end
function M.Show(f) if not f.__shown then f.__shown = true; if f.__scripts.OnShow and M.IsVisible(f) then f.__scripts.OnShow(f) end end end
function M.SetOwner(f, owner) f.__owner = owner end -- the game: owned from SetOwner until Hide
function M.IsOwned(f, owner) return f.__owner == owner end
function M.Hide(f) f.__owner = nil; if f.__shown then f.__shown = false; if f.__scripts.OnHide then f.__scripts.OnHide(f) end end end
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
-- the key-aware server (ledger 282): a listing's ItemKey is its browse key, id:ilvl:suffixId:0 (a weapon's or armor
-- piece's link bonus stands in for the suffix id; anything else: suffix 0). SendSearchQuery(k) answers only the listings
-- keyed k; SendSellSearchQuery(k) takes only a cleared k and answers every listing of k.itemID (W.sold).
local function keyStr(k) return k.itemID .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0) .. ":" .. (k.battlePetSpeciesID or 0) end
local function rowKey(r) -- a listing's key: its item level always (a recipe's too), its suffix id for gear only
  local id = tonumber(r.itemLink:match("item:(%d+)"))
  local it = W.items[id] or {}
  local sx = (it.class == 2 or it.class == 4) and r.itemLink:match(":1:(%d+)|h") or 0
  return id .. ":" .. (it.ilvl or 0) .. ":" .. sx .. ":0"
end
local function served(k)
  local out, s = {}, keyStr(k)
  for _, r in ipairs(W.search) do
    local rk = rowKey(r)
    if rk == s or (W.sold[s] and tonumber(rk:match("^%d+")) == k.itemID) then out[#out + 1] = r end
  end
  return out
end
local function query(name)
  return function(arg)
    pressQueries = pressQueries + 1
    if name == "SendSearchQuery" or name == "SendSellSearchQuery" then
      W.sold[keyStr(arg)] = name == "SendSellSearchQuery" or nil
      W.lastKey = arg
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
    GetNumReplicateItems = function() return #W.rows end,
    GetReplicateItemInfo = function(i)
      local r = W.rows[i + 1]
      return r.name, nil, 1, r.q or 2, nil, 1, nil, 0, 0, r.buyout, 0, nil, nil, nil, nil, 0, r.id, true
    end,
    GetReplicateItemLink = function(i) return W.rows[i + 1].link end,
    GetReplicateItemTimeLeft = function(i) return W.rows[i + 1].left or 4 end,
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
      if it and not it.cold then return it.name, nil, 2, it.ilvl or 30, it.req or 0, "", "", it.stack or 1, "", 0, it.vendor end -- cold: not cached
    end,
    GetItemQualityByID = function() return 2 end,
    GetItemInventoryTypeByID = function(x) local it = W.items[idOf(x)]; return it and it.inv end,
    GetItemInventorySlotInfo = function(inv) return SLOTNAME[inv] end,
    GetItemIconByID = function(x) return 5000 + (idOf(x) or 0) end,
    GetItemSubClassInfo = function(class, sub) return W.subNames[class .. "." .. sub] end,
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


-- data: the Explore mockup's leather chests and plate legs plus the v3 traps (docs/V3_EXPLORE_SPEC.md 15.2) ---------
local NOW = W.time
local TODAY = math.floor(NOW / 86400)
local SCAN_T = NOW - 2100 -- the scan 35 min ago
local DAY = 86400
local function lk(id, name, bonus) return "|cnIQ2:|Hitem:" .. id .. "::::::::::::" .. (bonus and ("1:" .. bonus) or "") .. "|h[" .. name .. "]|h|r" end
-- id = { name, class, sub, inv, q, req, ilvl, vendor }
local ITEMS = {
  [9001] = { "Nightscape Tunic", 4, 2, 5, 2, 36, 41, 10000 },
  [9002] = { "Guardian Armor", 4, 2, 20, 2, 37, 42, 10000 }, -- a robe: a chest
  [9003] = { "Templar Legplates", 4, 4, 7, 2, 52, 57, 12000 },
  [9004] = { "Lofty Legguards", 4, 4, 7, 2, 50, 55, 12670 },
  [9005] = { "Ravager's Greatsword", 2, 8, 17, 2, 37, 42, 9000 }, -- at the vendor price
  [9006] = { "Unnamed Boots", 4, 4, 8, 2, 50, 55, 5000 }, -- a suffix never learned
  [9012] = { "Ringmail Vest", 4, 3, 5, 2, 30, 35, 6000 }, -- its Owl priced on 9013's alone: Thin, no entry
  [9013] = { "Chain Hauberk", 4, 3, 5, 2, 31, 36, 6000 }, -- the Owl: one suffix name per mail item, no samples
  [9014] = { "Wolfhide Belt", 4, 2, 6, 2, 38, 43, 4000 }, -- the leather classes' sales
  [9015] = { "Bulwark Sabatons", 4, 4, 8, 2, 56, 61, 6000 }, -- the plate classes' sales
  [9016] = { "Heavy War Axe", 2, 1, 17, 2, 45, 50, 3000 }, -- of the Whale at the item floor: horrible in 2H
  [9017] = { "Thunder Rifle", 2, 3, 15, 2, 40, 45, 3000 }, -- of the Boar against hopeful asks: unknown
  [9018] = { "Sturdy Fishing Pole", 2, 20, 17, 2, 20, 25, 500 }, -- no pool
  [9019] = { "Stormforged Axe", 2, 1, 17, 3, 55, 60, 6000 }, -- Rare, no suffix
  [9021] = { "Silver Band", 4, 0, 11, 2, 40, 45, 20 }, -- the next copy at 1s 50c: no resale
  [9024] = { "Wolfstalker Leggings", 4, 2, 7, 2, 42, 47, 1500 }, -- leather 40-49
  [9025] = { "Wolfstalker Gloves", 4, 2, 10, 2, 44, 49, 1200 },
  [9026] = { "Wolfstalker Boots", 4, 2, 8, 2, 46, 51, 1400 }, -- flooded
}
local SFX = { [100] = "of the Monkey", [101] = "of the Monkey", [102] = "of Agility", [103] = "of the Bear", [104] = "of the Defender",
  [105] = "of the Whale", [106] = "of the Owl", [107] = "of the Boar", [108] = "of the Tiger", [109] = "of the Eagle" }
local function rep(p, n) local t = {}; for i = 1, n do t[i] = p end; return t end
local function cat(...) local t = {}; for _, x in ipairs({ ... }) do for _, v in ipairs(x) do t[#t + 1] = v end end; return t end
local LISTED = { -- id, bonus (nil: no suffix), unit buyouts, quality
  { 9001, 100, { 19500, 79000, 85000, 90000 } }, { 9001, 101, { 30000 } }, { 9001, 102, { 24000, 60000, 62000 } },
  { 9002, 103, { 21000, 50000 } }, { 9003, 100, { 16000, 60000, 62000 } }, { 9004, 104, { 20000, 72000 } },
  { 9005, nil, { 10000, 50000, 52000 } }, { 9006, 999, { 1000, 40000 } },
  { 9012, 106, { 10000 } }, { 9013, 106, { 10000, 40000, 42000, 44000 } },
  { 9014, 102, { 50000, 50000, 50000 } }, { 9015, 100, { 40000, 40000, 40000 } },
  { 9016, 105, { 12000, 30000, 31000 } }, { 9016, 103, { 30000, 31000, 32000 } },
  { 9017, 107, { 20000, 60000, 62000 } }, { 9017, 108, { 60000, 62000, 64000 } },
  { 9018, 109, { 5000, 20000, 21000 } }, { 9018, 106, { 20000, 21000, 22000 } },
  { 9019, nil, { 10000, 40000 }, 3 },
  { 9021, nil, { 100, 150, 40000, 41000, 42000 } },
  { 9024, 100, { 5000, 40000 } }, { 9024, 102, { 8000, 30000 } },
  { 9025, 103, { 6000, 30000, 30000, 31000, 31000, 32000, 32000, 33000 } }, { 9025, 100, { 25000 } },
  { 9026, 100, cat({ 20000 }, rep(35000, 10), { 36000 }) },
}
for id, t in pairs(ITEMS) do
  W.items[id] = { name = t[1], class = t[2], sub = t[3], inv = t[4], req = t[6], ilvl = t[7], vendor = t[8] }
end
W.items[82800] = { name = "Pet Cage", class = 17, sub = 0 }
W.subNames = { ["4.2"] = "Leather", ["4.4"] = "Plate", ["4.3"] = "Mail", ["2.8"] = "Two-Handed Swords", ["2.1"] = "Two-Handed Axes",
  ["2.3"] = "Guns", ["2.20"] = "Fishing Poles" }
local function nameOf(id, bonus) return ITEMS[id][1] .. (bonus and SFX[bonus] and (" " .. SFX[bonus]) or "") end
local ROWS = {}
for _, l in ipairs(LISTED) do
  for _, p in ipairs(l[3]) do
    ROWS[#ROWS + 1] = { id = l[1], name = nameOf(l[1], l[2]), link = lk(l[1], nameOf(l[1], l[2]), l[2]), buyout = p, q = l[4] }
  end
end
ROWS[#ROWS + 1] = { id = 82800, name = "Pet", buyout = 100, q = 3, link = "|cff0070dd|Hbattlepet:1234:25:3:1200:300:300:0000000000000000|h[Pet]|h|r" }
local function plate()
  return { name = "Plate", text = "", classes = { 4, { class = 4, sub = 4 } }, qualities = { 2, 3, 4 }, minLevel = 45, maxLevel = 60,
    ilvlMin = 0, ilvlMax = 0, maxPct = 0.7, minProfit = 10000, suffixes = { "of the Champion", "of the Defender", "of the Knight",
    "of the Physician" }, uncollected = false, vendor = true, sound = true, rotate = true, minEv = "Some", sim = 3 }
end
-- your posts up at the scan: one Defender at 72,000 and one Bear at 50,000 (under the Bear's resale)
local POST = { e = "post", t = NOW - 3 * 3600, key = "9004:b104", link = lk(9004, nameOf(9004, 104), 104), name = nameOf(9004, 104),
  amt = 72000, qty = 1, dur = 3, house = "F", id = 70001 }
local POST2 = { e = "post", t = NOW - 3 * 3600 + 60, key = "9002:b103", link = lk(9002, nameOf(9002, 103), 103), name = nameOf(9002, 103),
  amt = 50000, qty = 1, dur = 3, house = "F", id = 70002 }
-- flips: buy, post, sold; each sold record carries its house
local LOG = {}
local function flip(id, bonus, buy, ask, net, sellT, house)
  local name, key = nameOf(id, bonus), id .. (bonus and (":b" .. bonus) or "")
  LOG[#LOG + 1] = { e = "buy", t = sellT - 7200, name = name, amt = buy, key = key, house = house, link = lk(id, name, bonus) }
  LOG[#LOG + 1] = { e = "post", t = sellT - 3600, name = name, amt = ask, qty = 1, dur = 3, key = key, house = house, link = lk(id, name, bonus) }
  LOG[#LOG + 1] = { e = "sold", t = sellT, name = name, amt = net, key = key, house = house, link = lk(id, name, bonus) }
end
for i = 1, 6 do flip(9001, 100, 50000, 80000, 70000, NOW - (14 - 2 * i) * DAY, "F") end -- 12, 10 .. 2 days ago
for i = 1, 6 do flip(9002, 103, 48000, 68000, 64000, NOW - (13 - 2 * i) * DAY, "F") end -- 11 .. 1 days ago
for i = 1, 2 do flip(9001, 100, 50000, 80000, 70000, NOW - 3 * DAY + i * 9000, "G") end -- another house
for i = 1, 10 do flip(9004, 104, 20000, 70000, 66500, NOW - 2 * DAY + i * 9000, "F") end -- one day's worth
for i = 1, 9 do flip(9019, nil, 10000, 40000, 38000, NOW - 4 * DAY + i * 9000, "F") end -- under the evidence bar
LOG[#LOG + 1] = POST
LOG[#LOG + 1] = POST2
local FLIPS_F = 31
-- other sellers' sales the scans saw (db.sales): the classes' samples and the seen sales
local function sales(list) -- { { daysAgo, price, bonus or nil, count } }
  local t = {}
  for _, s in ipairs(list) do
    for _ = 1, s[4] or 1 do t[#t + 1] = (TODAY - s[1]) .. ":" .. s[2] .. (s[3] and (":b" .. s[3]) or "") end
  end
  return table.concat(t, ",")
end
local SALES = {
  ["9014"] = sales({ { 5, 45000, 100, 5 }, { 4, 30000, 102, 5 }, { 3, 50000, 103, 5 } }), -- leather: Monkey 0.9, Agility 0.6, Bear 1.0
  ["9015"] = sales({ { 5, 36000, 104, 5 }, { 4, 8000, 100, 5 } }), -- plate: Defender 0.9, Monkey 0.2
  ["9016"] = sales({ { 3, 5000, 105, 3 }, { 2, 30000, 103, 5 } }), -- 2H: the Whale's first 3, the Bear 0.98
  ["9005"] = sales({ { 2, 8000, 105, 2 } }), -- 2H: the Whale's other 2 (pooled by role)
  ["9001"] = sales({ { 2, 55000, 102, 3 } }), -- seen sales on two keys
  ["9002"] = sales({ { 1, 66000, 103, 1 } }),
  ["9004"] = sales({ { 1, 68000, 104, 2 } }),
  ["9019"] = sales({ { 1, 40000, nil, 1 } }),
  ["9024"] = sales({ { 1, 40000, 100, 2 } }),
}

local ns = {}
G.QuickFlipsDB = { log = LOG, searches = { plate() }, sfxBonus = {} }

local toc = readFile(ADDON .. "QuickFlips.toc")
for line in toc:gmatch("[^\r\n]+") do
  local f = line:match("^%s*([%w_]+%.lua)%s*$")
  if f then
    local chunk = assert(loadfile(ADDON .. f))
    setfenv(chunk, env)
    chunk("QuickFlips", ns)
  end
end
local QF, Core = ns.QF, ns.Core
local X = QF.explore
ctx = "test"
W_items = W.items
viewItem = function() return nil end -- no Sell focus in these tests: no automatic search is allowed

-- helpers ------------------------------------------------------------------------------------------------
local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|A.-|a", "")) end
local function pump(n) -- every OnUpdate once per frame, n frames or until none is set
  for _ = 1, n or 5000 do
    local any = false
    for _, f in ipairs(frames) do
      if f.__scripts.OnUpdate then any = true; within("onupdate", f, f.__scripts.OnUpdate, f, 0.016) end
    end
    if not any then return end
  end
  if not n then error("an OnUpdate never ended", 2) end
end
local function tab(label) for _, b in pairs(QF.panel.tabBar.tabs) do if b.label.__text == label then return b end end end
local function page() return QF.ui.pages.explore end
local function show() click(tab("Snipe")); click(tab("Explore")); pump() end
local function fresh() -- the AH open, a whole pass, the Steals list and the rule at 60% and 1g
  if not QF.ahOpen then fire("AUCTION_HOUSE_SHOW") end
  X.stale = true; show()
  if X.V.showLeft then click(page().leftLink) end
  if X.V.section ~= "steals" then click(page().sections.parts[1]) end
  if X.F.maxPct ~= 0.6 or X.F.minProfit ~= 10000 then
    page().atMost.__text = "60" -- each box's text just before its commit: a commit's repaint syncs the other box
    within("click", page().atMost, page().atMost.__scripts.OnEditFocusLost, page().atMost)
    page().minProfit.__text = "1"
    within("click", page().minProfit, page().minProfit.__scripts.OnEditFocusLost, page().minProfit)
  end
end
local function fits(actual, full) -- full, or full cut with "..."
  actual = plain(actual)
  if actual == full then return true end
  local head = actual:match("^(.*)%.%.%.$")
  return head ~= nil and #head > 0 and full:sub(1, #head) == head
end
local QUERIES = { "SendBrowseQuery", "SendSearchQuery", "SendSellSearchQuery", "RequestMoreBrowseResults", "ReplicateItems", "QueryOwnedAuctions",
  "PlaceBid", "PostItem", "ConfirmPostItem", "CancelAuction" }
local function sent()
  local n = 0
  for _, q in ipairs(QUERIES) do n = n + count("C_AuctionHouse." .. q) end
  return n
end
local function m(c, mode) return plain(QF.money(c, mode or "table")) end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
local function entry(key) for _, e in ipairs(X.entries) do if e.key == key then return e end end end
local function tipOf(f) -- the tooltip lines a hover shows
  local from = #calls
  within("hover", f, f.__scripts.OnEnter, f)
  local t = {}
  for i = from + 1, #calls do
    local c = calls[i]
    if c.name == "GameTooltip:SetText" or c.name == "GameTooltip:AddLine" then t[#t + 1] = plain(c.args[1]) end
  end
  if f.__scripts.OnLeave then within("hover", f, f.__scripts.OnLeave, f) end
  return table.concat(t, " | ")
end
local function shownRows(tbl)
  local t = {}
  if not M.IsVisible(tbl) then return t end
  for _, r in ipairs(tbl.rows) do if r.__shown and r.item then t[#t + 1] = r end end
  return t
end
local function rowOf(key) for _, r in ipairs(shownRows(page().steals)) do if r.item.key == key then return r end end end
local function keysShown()
  local t = {}
  for _, r in ipairs(shownRows(page().steals)) do t[#t + 1] = r.item.key end
  return table.concat(t, ",")
end
local function fairCalls(fn) -- QF.fair calls made by fn
  local real, n = QF.fair, 0
  QF.fair = function(...) n = n + 1; return real(...) end
  fn()
  QF.fair = real
  return n
end
local function setBox(box, text) box.__text = text; within("click", box, box.__scripts.OnEditFocusLost, box) end
local function answer(results) -- the item's listings on the server; the answer echoes the key sent (onItem pairs it)
  W.search = results
  fire("ITEM_SEARCH_RESULTS_UPDATED", W.lastKey)
  W.search = {}
  pump()
  QF.db.live.F = {} -- Sell records every answer into db.live: the next test starts from the scan alone
  QF.fairChanged()
end
local function res(id, bonus, price, aid) return { auctionID = aid or price, buyoutAmount = price, quantity = 1, itemLink = lk(id, nameOf(id, bonus), bonus) } end
local function strip() return page().strip end
local function sel(key) -- select a steal (or a left-out row) by key, scrolling the table to it
  local P = page()
  for off = 0, 40 do
    P.steals.offset = off
    P.steals.refresh()
    local r = rowOf(key)
    if r then click(r); return r end
  end
  error("no row " .. key)
end
local PRIOR = { ["9026"] = 5, ["9025"] = 6 } -- the flooded item: 5 a day, 12 now; the Supply up one: 6, 9 now
local function history() -- 7 days before the scan for every key: the same count as at the scan but PRIOR
  local d0 = Core.day(SCAN_T)
  for hk, str in pairs(QF.db.h.F) do
    local pts = Core.decode(str)
    local now
    for _, p in ipairs(pts) do if p.d == d0 then now = p end end
    if now then
      local out = {}
      for d = d0 - 7, d0 - 1 do
        out[#out + 1] = { d = d, min = now.min, med = now.med, n = PRIOR[hk] or now.n, s = 0, early = 0, late = 0, new = 0 }
      end
      for _, p in ipairs(pts) do if p.d >= d0 then out[#out + 1] = p end end
      QF.db.h.F[hk] = Core.encode(out)
    end
  end
  QF.fairChanged()
end
local function slash(msg) within("slash", nil, G.SlashCmdList.QUICKFLIPS, msg) end
local function editor() return find(function(f) return rawget(f, "inputs") end) end
local function cardBy(name) -- the shown idea card with that name
  for _, c in ipairs(page().cards) do if c.__shown and plain(c.name.__text) == name then return c end end
end
local function shownCards()
  local t = {}
  for _, c in ipairs(page().cards) do if c.__shown then t[#t + 1] = plain(c.name.__text) end end
  return table.concat(t, " / ")
end
local function ideas() click(page().sections.parts[2]) end
local function group(o) -- an idea group passing every bar (docs/V31_SPEC.md 12.3); o overrides
  local g = { L = 40, S = 30, skeys = 10, sdays = {}, flL = 0, crowdL = 0, items = {}, floors = {} }
  for i = 1, 8 do g.sdays[X.d0 - i] = true end
  g.deals = { { d = X.d0 - 1, profit = 20000 }, { d = X.d0 - 2, profit = 20000 } }
  for k, v in pairs(o or {}) do g[k] = v end
  return g
end
local function injectIdeas(b) -- these groups in place of the pass's (a market selling 1 per 2 listed), then a refilter
  X.b, X.mL, X.mS, X.held = b, 1000, 500, {}
  setBox(page().atMost, "60")
end
local function steals() click(page().sections.parts[1]) end
local function check() click(strip().check) end -- Check now
local function buyText() return plain(page().buy.__text) end
local function status() return plain(strip().status.__text) end
local function arm(key, results) -- select a steal, Check now, its answer
  fresh()
  sel(key)
  W.time = W.time + 1
  check()
  answer(results)
  runTickers()
end
local DEF, BEAR = "9004|of the Defender", "9002|of the Bear"

-- login, the AH opened, the Explore tab before any scan, then one scan 35 min ago ----------------------------------
fire("ADDON_LOADED", "QuickFlips")
pump()
local OPT0 = { QF.db.opt.defaultMaxPct, QF.db.opt.defaultMinProfit }
QF.db.opt.defaultMaxPct, QF.db.opt.defaultMinProfit = 0.65, 25000 -- read when the page is built; set back in fresh_install_explore
fire("AUCTION_HOUSE_SHOW")
QF.db.sales.F = SALES

T("fresh_install_explore: the no-scan card; nothing sent; a scan fills Steals; the rule starts at the default", function()
  local s0 = sent()
  click(tab("Explore")); pump()
  eq(page().__shown, true, "the Explore page")
  eq(page().card.__shown, true, "the card")
  eq(page().card.title.__text, "Explore needs a scan")
  eq(page().card.body.__text, "QuickFlips finds flips in a full scan of the Auction House, and you haven't scanned yet. Scan now: about a "
    .. "minute, and it can run once every 15 minutes.")
  eq(plain(page().explainer.__text), "No scan yet: Explore finds steals and search ideas in your last full scan.")
  eq(page().sections.__shown, false, "rows 94-124 hidden"); eq(page().steals.__shown, false); eq(sent(), s0, "nothing sent")
  eq(X.state, "idle", "nothing runs")
  -- Scan now: one ReplicateItems, refused in its cooldown
  W.time, W.rows = SCAN_T, ROWS
  click(page().card.scan)
  eq(count("C_AuctionHouse.ReplicateItems"), 1, "one scan")
  fire("REPLICATE_ITEM_LIST_UPDATE")
  pump()
  eq(QF.scanState().running, false, "the scan finished")
  eq(QF.db.snap.F.n, #ROWS, "every listing in the snapshot")
  W.time = SCAN_T + 60
  click(page().card.scan)
  eq(count("C_AuctionHouse.ReplicateItems"), 1, "refused in the cooldown")
  W.time = NOW
  pump()
  eq(X.state, "done", "the pass ran after the scan, the tab shown")
  ok(#X.L.steals > 0, "steals")
  eq(page().card.__shown, false, "no card"); eq(page().steals.__shown, true, "the table")
  eq(page().atMost.__text, "65", "At most starts at /qf opt defaultMaxPct")
  eq(page().minProfit.__text, "2", "Min profit at defaultMinProfit, rounded down to whole gold")
  eq(X.F.minProfit, 20000, "the rule uses that 2g too, not 2g 50s"); eq(X.F.maxPct, 0.65)
  eq(OPT0[1], 0.7, "a new install's At most: 70% (0.4.1)")
  QF.db.opt.defaultMaxPct, QF.db.opt.defaultMinProfit = OPT0[1], OPT0[2]
  setBox(page().atMost, "60"); setBox(page().minProfit, "1")
  eq(#violations, 0, table.concat(violations, "; "))
end)

history() -- 7 days before the scan: the flood rule's window

T("explore_job_phases: classes, classify, supply, items, show in order; QF.sfc for the snapshot's t; the slices; no unit while a scan or the login job runs", function()
  local real = { samples = Core.sfxSamples, class = Core.sfxClass, decode = Core.decode, fair = QF.fair }
  local seq, atFair = {}, nil
  local function tag(name, fn) return function(...) seq[#seq + 1] = name; return fn(...) end end
  Core.sfxSamples, Core.sfxClass, Core.decode = tag("classes", real.samples), tag("classify", real.class), tag("supply", real.decode)
  QF.fair = function(...)
    if not atFair then atFair = { sfc = QF.sfc.F and QF.sfc.F.t, tot = QF.sup.F ~= nil, state = X.state } end
    seq[#seq + 1] = "items"
    return real.fair(...)
  end
  QF.sup.F, QF.sfc.F = nil, nil -- Data's market phases again (QF.marketReady starts them), then Explore's items
  fresh()
  Core.sfxSamples, Core.sfxClass, Core.decode, QF.fair = real.samples, real.class, real.decode, real.fair
  local first, last = {}, {}
  for i, s in ipairs(seq) do first[s] = first[s] or i; last[s] = i end
  ok(first.classes and first.classify and first.supply and first.items, "every phase ran")
  ok(last.classes < first.classify, "classes before classify"); ok(last.classify < first.supply, "classify before supply")
  ok(first.supply < first.items, "supply before items")
  eq(atFair.sfc, QF.db.snap.F.t, "QF.sfc set for the snapshot's t before the first entry"); eq(atFair.tot, true, "Data's supply memo before Explore's items")
  eq(atFair.state, "running"); eq(X.state, "done", "show at the end")
  eq(QF.sfc.F.t, QF.db.snap.F.t)
  local nh = 0
  for _ in pairs(QF.db.h.F) do nh = nh + 1 end
  local ni = 0
  for _ in pairs(QF.db.snap.F.i) do ni = ni + 1 end
  eq(X.total, ni, "one unit per snapshot item (the market phases are Data's)"); eq(X.done, X.total)
  -- the slices: 2,000 gear items, a frame 5 ms plus one unit
  local keep = { snap = QF.db.snap.F, items = QF.db.items, dps = G.debugprofilestop, scan = QF.scanState, job = QF.jobRunning }
  local items, groups = {}, {}
  for k, v in pairs(QF.db.items) do items[k] = v end
  for i = 1, 2000 do
    local id = 20000 + i
    W.items[id] = { name = "Gear " .. i, class = 4, sub = 1 + i % 4, inv = ({ 1, 3, 5, 6, 7, 8, 9, 10 })[1 + i % 8], req = 30 + i % 20, vendor = 1000 }
    items[id] = Core.itemEncode({ class = 4, sub = 1 + i % 4, inv = W.items[id].inv, q = 2, req = 30 + i % 20, ilvl = 35, vendor = 1000 })
    groups[tostring(id)] = Core.snapEncode({ ["0"] = { 4000 * 4 + 3, 9000 * 4 + 3, 9500 * 4 + 3 } })
  end
  local fine, err = pcall(function()
  QF.db.items = items
  QF.loadItems()
  QF.db.snap.F = { t = SCAN_T, n = 6000, u = "", i = groups }
  local clock = 0
  G.debugprofilestop = function() return clock end
  QF.fair = function(...) clock = clock + 0.06; return real.fair(...) end
  X.stale = true
  click(tab("Snipe")); click(tab("Explore"))
  local explore -- Explore's job frame: the one OnUpdate left once Data.lua's job is idle
  for _, f in ipairs(frames) do if f.__scripts.OnUpdate then explore = f end end
  local worst, frameN = 0, 0
  while X.state == "running" and frameN < 100000 do
    local c0 = clock
    within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016)
    worst, frameN = math.max(worst, clock - c0), frameN + 1
  end
  eq(X.state, "done"); eq(X.total, 2000)
  ok(worst <= 5 + 0.06 + 1e-9, "a frame ran " .. worst .. " ms")
  ok(frameN > 10, "sliced over " .. frameN .. " frames")
  -- one unit per frame (the clock passes 5 ms at the second check), to stop at half the units
  G.debugprofilestop = function() clock = clock + 2.5; return clock end
  X.stale = true
  click(tab("Snipe")); click(tab("Explore"))
  within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) -- the start unit
  eq(X.done, 0, "a new pass from 0")
  for _ = 1, 20000 do
    if X.done >= X.total / 2 then break end
    within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016)
  end
  local pct = math.floor(X.done / X.total * 100)
  eq(plain(page().explainer.__text), "Reading your last scan: " .. pct .. "%. Sends nothing.")
  eq(page().card.title.__text, "Reading your last scan"); eq(page().card.body.__text, pct .. "%. It sends nothing; steals and ideas show when it ends.")
  eq(page().sections.parts[1].count.__text, "-", "every count - while the pass runs"); eq(page().sections.parts[2].count.__text, "-")
  -- a scan running, or the login job: frames do no unit
  local done = X.done
  QF.scanState = function() return { running = true, nextIn = 0 } end
  local n = fairCalls(function() for _ = 1, 20 do within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) end end)
  eq(X.done, done, "no unit while a scan runs"); eq(n, 0)
  QF.scanState = keep.scan
  QF.jobRunning = function() return true end
  n = fairCalls(function() for _ = 1, 20 do within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) end end)
  eq(X.done, done, "no unit while Data.lua's job runs"); eq(n, 0)
  QF.jobRunning = keep.job
  for _ = 1, 3 do within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) end -- an item: decode, its name, its end
  ok(X.done > done, "runs again")
  -- the real login job (its keys phase starts after every scan): Explore's frames do no unit until it ends
  QF.fire(QF.onScanDone)
  eq(QF.jobRunning(), true, "Data.lua's keys job runs after a scan")
  click(tab("Snipe")); click(tab("Explore"))
  local dataJob = {}
  for _, f in ipairs(frames) do if f.__scripts.OnUpdate and f ~= explore then dataJob[#dataJob + 1] = f end end
  eq(#dataJob, 1, "Data.lua's job frame")
  done = X.done
  for _ = 1, 20 do if explore.__scripts.OnUpdate then within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) end end
  eq(X.done, done, "no unit while the real login job runs")
  for _ = 1, 100000 do
    if not QF.jobRunning() then break end
    within("onupdate", dataJob[1], dataJob[1].__scripts.OnUpdate, dataJob[1], 0.016)
  end
  eq(QF.jobRunning(), false, "the job ended")
  for _ = 1, 3 do within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) end
  ok(X.done ~= done and X.state == "running", "then Explore runs: a new pass")
  end)
  G.debugprofilestop, QF.fair, QF.scanState, QF.jobRunning = keep.dps, real.fair, keep.scan, keep.job
  QF.db.snap.F, QF.db.items = keep.snap, keep.items
  QF.sup.F, QF.sfc.F = nil, nil -- the gear snapshot had the same t: the market again for the real one
  QF.loadItems()
  for i = 1, 2000 do W.items[20000 + i] = nil end
  fresh()
  if not fine then error(err, 0) end
  eq(X.state, "done")
end)

T("explore_classes: good, mid, horrible, unknown; weapons pooled by role; no pool and no samples read unknown, never nil; a stale table", function()
  fresh()
  local function cls(class, sub, name) return QF.sfxClassOf("F", class, sub, name) end
  eq(cls(4, 2, "of the Monkey"), "good"); eq(cls(4, 2, "of Agility"), "mid"); eq(cls(4, 2, "of the Bear"), "good")
  eq(cls(4, 4, "of the Defender"), "good"); eq(cls(4, 4, "of the Monkey"), "horrible", "a good leather suffix is horrible on plate")
  eq(cls(2, 1, "of the Whale"), "horrible", "2H axes"); eq(cls(2, 8, "of the Whale"), "horrible", "2H swords: the same pool")
  eq(QF.sfc.F.why["W.2H"]["of the Whale"].ns, 5, "3 sales on the axe and 2 on the sword: pooled by role")
  eq(cls(2, 1, "of the Bear"), "good")
  eq(cls(2, 3, "of the Boar"), "unknown", "a ranged suffix with one sample")
  eq(cls(2, 20, "of the Eagle"), "unknown", "a fishing pole: no pool"); eq(cls(4, 3, "of the Owl"), "unknown", "no samples")
  eq(cls(4, 2, "of the Lion"), "unknown", "a name with no samples"); eq(cls(4, 2, "0"), "none"); eq(cls(4, 2, nil), "none")
  eq(QF.sfxClassOf("G", 4, 2, "of the Monkey"), "unknown", "no table for that house")
  for _, k in ipairs({ "9018|of the Eagle", "9013|of the Owl", "9017|of the Boar" }) do
    eq(entry(k).cls, "unknown", k); eq(entry(k).gate, "unknown", k)
    local left = false
    for _, e in ipairs(X.L.left) do left = left or e.key == k end
    ok(left, k .. " left out")
  end
  local t = QF.sfc.F.t
  QF.sfc.F.t = t - 1
  eq(cls(4, 2, "of the Monkey"), "unknown", "a table of another snapshot")
  QF.sfc.F.t = t
end)

T("explore_resale_fields: r, rTerm, rEv; the listing left out; a partial answer's next; your cheaper copy; sales; Solid only with sales", function()
  fresh()
  local e = entry("9001|of the Monkey")
  eq(e.rIn.next, e.p2, "the listing left out: next = p2"); eq(e.p2, 30000); eq(e.r, 29900); eq(e.rTerm, "next")
  eq(e.rIn.sale, 80000, "your 6 sales of the Monkey (house F and G)"); eq(e.rIn.salesFrom, "item")
  e = entry(BEAR)
  eq(e.rIn.mine, 50000, "your copy up at 50,000"); eq(e.rIn.next, 50000, "the next copy: yours"); eq(e.r, 49900)
  eq(e.rTerm, "next"); eq(e.rEv, "Some", "one other listing and one sale")
  e = entry("9001|of Agility")
  eq(e.rTerm, "sales", "3 seen sales of the item"); eq(e.rIn.sale, 55000); eq(e.rIn.ns, 3); eq(e.r, 55000, "0.4.1: the Monkey at 19,500 sets no cap"); eq(e.rEv, "Solid")
  e = entry("9025|of the Bear")
  eq(e.rTerm, "next", "no sale: the Monkey at 25,000 no longer caps it; its own next copy does"); eq(e.r, 29900)
  eq(e.ev, "Solid"); eq(e.rEv, "Some", "Solid only with a sale behind it")
  e = entry("9024|of the Monkey")
  eq(e.rIn.ns, 2); eq(e.rIn.sale, 40000); eq(e.rTerm, "fair", "2 sales of its own set no cap"); eq(e.r, e.v)
  eq(e.rIn.salesFrom, "item", "its own 2 sales, never mixed with similar items'")
  eq(e.x.V, 39900, "V: min(R, the newest sale)")
  e = entry("9024|of Agility")
  eq(e.r, 29900, "the Monkey at 5,000 no longer caps it"); eq(e.rTerm, "next")
  e = entry("9013|of the Owl")
  eq(e.rTerm, "fair", "the Owl on a similar mail chest at 10,000 no longer caps it"); eq(e.r, 29200); eq(e.r, e.v)
  e = entry("9021|0")
  eq(e.rIn.next, 150); eq(e.r, nil, "a next copy at 1s 50c: no resale"); eq(e.profit, nil)
  -- a partial live answer: one price of 4 listed; the next copy from the snapshot's prices
  QF.recordLive(9004, "of the Defender", { 20000 }, 4)
  pump()
  e = entry(DEF)
  eq(e.rIn.next, 20000, "k.sp holds no other copy: the removed price itself")
  QF.db.live.F = {}
  QF.fairChanged()
  -- without the snapshot's prices: the removed price itself (a cluster); the Bear on 9001 is priced on 9002's
  QF.recordLive(9001, "of the Bear", { 30000 }, 3)
  local fx = QF.factsFor(9001, nil, nil, true)
  fx.sfx = "of the Bear"
  local f = QF.fair("9001", 9001, QF.ctx(), 30000, fx)
  ok(f.rIn, "a resale for the Bear on 9001")
  eq(f.rIn.next, 30000, "no k.sp: the removed price")
  QF.db.live.F = {}
  QF.fairChanged()
end)

T("explore_steals_gates: each trap left out with its gate; the 1s 50c entry with - cells; the steals ranked by profit", function()
  fresh()
  eq(keysShown(), "9004|of the Defender,9024|of the Monkey,9019|0,9002|of the Bear")
  for i = 2, #X.L.steals do ok(X.L.steals[i - 1].profit >= X.L.steals[i].profit, "by profit") end
  local G0 = { ["9005|0"] = "vendor", ["9003|of the Monkey"] = "suffix", ["9016|of the Whale"] = "suffix", ["9013|of the Owl"] = "unknown",
    ["9017|of the Boar"] = "unknown", ["9018|of the Eagle"] = "unknown", ["9026|of the Monkey"] = "evidence", ["9021|0"] = "suffix",
    ["9001|of the Monkey"] = "price", ["9024|of Agility"] = "suffix", ["9001|of Agility"] = "suffix", ["9025|of the Bear"] = "evidence" }
  for k, g in pairs(G0) do eq(entry(k).gate, g, k) end
  eq(#X.L.left, 12, "every trap"); eq(X.L.under, 16)
  eq(entry(DEF).cls, "good"); eq(entry(DEF).gate, nil, "the good-suffix steal passes")
  eq(entry("9019|0").q, 3); eq(entry("9019|0").gate, nil, "the Rare one, no suffix")
  eq(entry("9021|0").gate, "suffix", "an Uncommon with no suffix is no steal (267)")
  eq(entry("9001|of Agility").cls, "mid"); eq(entry("9001|of Agility").gate, "suffix", "an Uncommon mid suffix is left out")
  -- the first steal's row: its cells and words
  local r = rowOf(DEF)
  ok(fits(r.name.__text, "Lofty Legguards of the Defender"), plain(r.name.__text))
  eq(plain(r.cells[2].__text), m(20000, "price")); eq(plain(r.cells[3].__text), m(entry(DEF).base))
  eq(plain(r.cells[5].__text), plain(QF.ui.signed(entry(DEF).profit)))
  ok(fits(r.line2.__text, "Resale: newest sale " .. m(68000, "price")), "V: the newest sale under the resale: " .. plain(r.line2.__text))
  eq(r.vchip.__shown, true); eq(r.pips.__shown, true)
  ok(tipOf(r.vchip):find("% of resale", 1, true), "the chip's noun: " .. tipOf(r.vchip))
  local function badges(row) local t = {}; for _, b in ipairs(row.badges) do if b.on then t[#t + 1] = b.kind end end; return table.concat(t, ",") end
  eq(badges(rowOf(DEF)), "", "the whole name wins over its badges"); eq(plain(rowOf(DEF).name.__text), "Lofty Legguards of the Defender")
  eq(badges(rowOf("9019|0")), "rare,crowd", "a short name keeps both"); eq(badges(rowOf("9002|of the Bear")), "good")
  ok(tipOf(rowOf("9002|of the Bear")):find("No sales seen", 1, true) == nil, "the Bear's resale has its sales")
  local tip = tipOf(rowOf(DEF))
  ok(tip:find("Resale " .. m(68000, "price") .. " · Solid evidence", 1, true), tip)
  ok(tip:find("Of the Defender sells well on plate: 0.9x the item's usual price (7 sales).", 1, true), tip)
  ok(tip:find("| Fair value " .. m(69600, "price") .. " |", 1, true), "fair value, not 'from listings': " .. tip)
  ok(tip:find("Click to see it below. Sends nothing.", 1, true), tip)
  -- the 1s 50c entry (Uncommon, no suffix): left out by its suffix (267), its cells "-", no error
  click(page().leftLink)
  local ev = sel("9021|0")
  eq(plain(ev.cells[3].__text), "-"); eq(plain(ev.cells[4].__text), "-"); eq(plain(ev.cells[5].__text), "-")
  eq(ev.vchip.__shown, false); eq(ev.pips.__shown, false)
  eq(plain(ev.line2.__text), "Left out: no good suffix")
  eq(plain(strip().resale.__text), "Resale -"); eq(plain(strip().profit.__text), "")
  -- an Uncommon mid suffix: left out, its sales term in the strip, no Good suffix badge, no "it passes" line
  local mid = sel("9001|of Agility")
  eq(plain(mid.line2.__text), "Left out: average suffix", "the word form; the hover has the long")
  eq(badges(mid), "crowd", "a mid suffix: no Good suffix")
  ok(plain(strip().why.__text):find("^Sells for " .. m(55000, "price") .. " %(3 sales%)%."), "the sales term: " .. plain(strip().why.__text))
  tip = tipOf(mid)
  ok(tip:find("Left out: an average suffix for leather", 1, true), tip)
  ok(not tip:find("it passes", 1, true), "no 'it passes' line on a left-out row: " .. tip)
  click(page().leftLink)
end)

T("explore_left_out_toggle: N, the toggle, the tooltip counts, the reasons; a left-out row's strip has no Check now or Buy", function()
  fresh()
  local s0 = sent()
  local link = page().leftLink
  eq(plain(link.__text), "Show the ones left out (12)")
  eq(tipOf(link), "Left out: 12 of 16 underpriced listings: 1 at the vendor price, 5 with a bad, average or no suffix, 3 with too little "
    .. "suffix data, 2 with too little data, 1 not cheap against resale. Sends nothing.")
  click(link)
  eq(plain(link.__text), "Back to the steals (4)")
  for i = 2, #X.L.leftSorted do
    local a, b = X.L.leftSorted[i - 1], X.L.leftSorted[i]
    ok(a.gain - a.p >= b.gain - b.p, "profit against fair, highest first")
  end
  local avg = "an average suffix for leather (Uncommon items need a good one)"
  local words = { -- the row: the gate's word; the strip: its long words
    ["9005|0"] = { "vendor price", "a vendor pays " .. m(9000, "price") .. ", about this price" },
    ["9003|of the Monkey"] = { "bad suffix", "a bad suffix for plate" },
    ["9016|of the Whale"] = { "bad suffix", "a bad suffix for two-handed weapons" },
    ["9013|of the Owl"] = { "too little suffix data", "too little data on this suffix for mail" },
    ["9018|of the Eagle"] = { "too little suffix data", "too little data on this suffix" },
    ["9026|of the Monkey"] = { "too little data", "no sale of this item + suffix, or of this suffix on similar items, in 14 days" },
    ["9021|0"] = { "no good suffix", "no suffix: Uncommon items need a good one" },
    ["9001|of the Monkey"] = { "over your At most", "65% of resale, over your At most 60%" },
    ["9024|of Agility"] = { "average suffix", avg }, ["9001|of Agility"] = { "average suffix", avg } }
  for k, w in pairs(words) do
    local r = sel(k)
    eq(plain(r.line2.__text), "Left out: " .. w[1], k); eq(status(), "Left out: " .. w[2] .. ".", k)
  end
  -- the strip: the gate in full, no Check now, no Buy
  sel("9013|of the Owl")
  eq(plain(strip().why.__text), "Fair value " .. m(entry("9013|of the Owl").v, "price") .. ". No sales seen: from listings only.",
    "the fair term, said once")
  eq(strip().check.__shown, false); eq(page().buy.__shown, false); eq(strip().note.__shown, false)
  local q0 = count("C_AuctionHouse.SendSearchQuery")
  onClick(strip().check) -- forced: a left-out row never sends
  eq(count("C_AuctionHouse.SendSearchQuery"), q0, "a left-out row can't Check now")
  ok(plain(page().footnote.__text):find("^Left out of Steals, with the reason for each"), "the left-out footnote: " .. plain(page().footnote.__text))
  click(link)
  eq(plain(link.__text), "Show the ones left out (12)"); eq(strip().check.__shown, true); eq(page().buy.__shown, true)
  eq(sent(), s0, "the link, the rows and their hovers send nothing")
end)

T("explore_rule_boxes: At most and Min profit change Steals and N; a tighter At most re-judges an armed Buy and disarms it, sending nothing", function()
  fresh()
  local function underN()
    local n = 0
    for _, e in ipairs(X.entries) do
      if e.gate and e.p <= X.F.maxPct * e.v and e.gain - e.p >= X.F.minProfit then n = n + 1 end
    end
    return n
  end
  setBox(page().atMost, "40")
  eq(keysShown(), "9004|of the Defender,9024|of the Monkey,9019|0", "the Bear at 42% of its resale is out")
  eq(#X.L.left, underN()); eq(plain(page().leftLink.__text), "Show the ones left out (" .. underN() .. ")")
  eq(plain(page().sections.parts[1].count.__text), "3")
  setBox(page().minProfit, "3")
  eq(keysShown(), "9004|of the Defender,9024|of the Monkey"); eq(#X.L.left, underN())

  setBox(page().minProfit, "x")
  eq(page().minProfit.__text, "3", "not a number: kept")
  setBox(page().atMost, "60") -- Min profit 3: a left-out on profit says so
  local pe
  for _, e in ipairs(X.L.left) do if e.gate == "profit" then pe = e end end
  ok(pe, "a profit gate"); click(page().leftLink)
  local line = sel(pe.key).line2.__text
  click(page().leftLink)
  eq(plain(line), "Left out: under your Min profit")
  setBox(page().atMost, "60"); setBox(page().minProfit, "1")
  eq(#X.L.steals, 4)
  -- armed for the Bear at a live 25,000: 50.1% of its resale; At most 50 re-judges it (the scan's 21,000 still passes)
  arm(BEAR, { res(9002, 103, 25000, 801), res(9002, 103, 66000, 802) })
  eq(QF.snipe.status, "target"); eq(QF.snipe.target.buyout, 25000)
  eq(buyText(), "Buy · " .. m(25000, "exact"))
  local s0 = sent()
  setBox(page().atMost, "50")
  eq(sent(), s0, "nothing sent")
  eq(QF.snipe.target, nil, "disarmed"); eq(QF.snipe.status, "notdeal")
  eq(X.V.sel.steals, BEAR, "still selected")
  eq(status(), "Not a steal at the live price\nFair value " .. m(46000, "price") .. " (7 sales).", "the live resale's term changed")
  eq(buyText(), "Check now first"); eq(page().buy.__enabled, false)
  setBox(page().atMost, "60")
  eq(QF.snipe.target, nil, "loosening never re-arms")
  eq(status(), "Passes your new rule: Check now again.", "but the verdict is judged again")
end)

T("explore_check_now_one_request: 1 SendSearchQuery on the steal's exact key, Buyout sort; no tab switch; closed, busy and a commodity send nothing", function()
  QF.db.sfxId[104] = "of the Defender" -- learned (a browse row or an exact item search taught it)
  X.V.sel = {}
  fresh()
  eq(X.V.sel.steals, DEF, "the first steal selected")
  eq(status(), "Check now looks it up: 1 search.\nAt Ready to buy, press Buy (1 purchase)."); eq(buyText(), "Check now first"); eq(page().buy.__enabled, false)
  local s0 = count("C_AuctionHouse.SendSearchQuery")
  W.time = W.time + 1
  check()
  eq(count("C_AuctionHouse.SendSearchQuery"), s0 + 1)
  local c = lastCall("C_AuctionHouse.SendSearchQuery")
  local k = c.args[1]
  eq(keyStr(k), "9004:55:104:0", "the exact ItemKey: its item level and suffix id, as Snipe's row would carry it")
  eq(c.args[2][1].sortOrder, G.Enum.AuctionHouseSortOrder.Buyout); eq(c.args[2][1].reverseSort, false); eq(c.args[3], true)
  eq(page().__shown, true, "Explore stays"); eq(QF.ui.pages.snipe.__shown, false)
  local d = QF.snipe.opened
  eq(d.from, "explore"); eq(d.onlySfx, "of the Defender"); eq(d.row.min, 20000); eq(type(d.judge), "function"); eq(d.ekey, DEF)
  eq(status(), "Checking..."); eq(buyText(), "Checking...")
  check()
  eq(count("C_AuctionHouse.SendSearchQuery"), s0 + 2, "a second click: a fresh one")
  eq(#violations, 0, table.concat(violations, "; "))
  QF.snipe.itemKey = nil
  -- the AH closed: Check now's handler itself refuses (nothing changes, nothing sent)
  local d0, o0, st0, q1 = X.V.d, QF.snipe.opened, QF.snipe.status, sent()
  QF.ahOpen = false
  within("click", strip().check, strip().check.__scripts.OnClick, strip().check, "LeftButton", false)
  QF.ahOpen = true
  eq(X.V.d, d0, "V.d untouched"); eq(QF.snipe.opened, o0, "nothing opened"); eq(QF.snipe.status, st0); eq(sent(), q1)
  -- busy and a commodity: nothing sent, the footnote says why
  local q0 = sent()
  W.ready = false
  check()
  eq(sent(), q0, "busy: nothing sent")
  eq(plain(page().footnote.__text), "Busy: press again")
  W.ready = true
  sel("9024|of the Monkey") -- the next click clears it
  ok(plain(page().footnote.__text):find("^From your last scan"), "the footnote back")
  ok(plain(page().footnote.__text):find("To buy: Check now (1 search), then Buy (1 purchase) at Ready to buy.", 1, true), "the footnote states the buy flow (283)")
  W.keyInfo[9024] = { quality = 2, isCommodity = true }
  check()
  eq(sent(), q0, "a commodity: nothing sent")
  eq(plain(page().footnote.__text), "A commodity: buy it in Blizzard's Buy tab.")
  W.keyInfo[9024] = nil
  local searchKey = QF.searchKey
  QF.searchKey = function() end -- goods whose item level the game has not loaded: no key to ask (282)
  check()
  QF.searchKey = searchKey
  eq(sent(), q0, "no key: nothing sent"); eq(plain(page().footnote.__text), "Item info loading: press again")
  fire("AUCTION_HOUSE_CLOSED")
  slash("ledger") -- floating
  click(tab("Explore")); pump()
  eq(page().__shown, true, "Explore works away from the AH")
  eq(strip().check.__enabled, false, "Check now disabled")
  eq(tipOf(strip().check), "Open the Auction House")
  onClick(strip().check)
  eq(sent(), q0, "a forced click sends nothing")
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Explore")); pump()
  eq(strip().check.__enabled, true)
end)

T("explore_check_now_exact_key (282): a Defender steal asks 9004:55:104:0 and reaches Ready to buy; the generic key finds nothing", function()
  QF.db.sfxId[104] = "of the Defender"
  local server = { res(9004, 104, 20000, 2101), res(9004, 104, 70000, 2102), res(9004, 100, 9000, 2103) } -- a cheaper Monkey too
  arm(DEF, server)
  local c = lastCall("C_AuctionHouse.SendSearchQuery")
  eq(keyStr(c.args[1]), "9004:55:104:0")
  eq(Core.itemKeyString(QF.snipe.opened.row.itemKey), "9004:55:104:0", "onItem waits on the key sent")
  eq(QF.snipe.status, "target"); eq(status(), "Ready to buy")
  eq(QF.snipe.target.auctionID, 2101, "Buy armed on the Defender's cheapest listing")
  eq(QF.snipe.opened.seen.n, 2, "the answer holds only this key's listings"); eq(QF.snipe.opened.seen.other, 0)
  eq(buyText(), "Buy · " .. m(20000, "exact")); eq(page().buy.__enabled, true)
  -- 0.4.1 asked the generic key with SendSearchQuery: Forever lists gear only at its item level, so nothing came back
  local d0 = QF.snipe.opened
  local g = { itemID = 9004, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
  d0.row.itemKey, d0.row.key, d0.sell = g, keyStr(g), nil
  within("click", nil, QF.openDeal, d0)
  answer(server)
  eq(QF.snipe.status, "nolisting", "the generic key: no listing")
  eq(status(), "Sold out: someone bought it")
  QF.snipe.target = nil
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("explore_check_now_unlearned_suffix (282): no suffix id yet: 1 SendSellSearchQuery on 9004:0:0:0, read for the Defender only; no suffix: id:ilvl:0:0", function()
  QF.db.sfxId[104] = nil
  local q0, s0 = count("C_AuctionHouse.SendSearchQuery"), count("C_AuctionHouse.SendSellSearchQuery")
  arm(DEF, { res(9004, 100, 9000, 2201), res(9004, 104, 21000, 2202), res(9004, 104, 70000, 2203) })
  eq(count("C_AuctionHouse.SendSearchQuery"), q0, "no SendSearchQuery"); eq(count("C_AuctionHouse.SendSellSearchQuery"), s0 + 1)
  local c = lastCall("C_AuctionHouse.SendSellSearchQuery")
  eq(keyStr(c.args[1]), "9004:0:0:0", "the cleared key"); eq(c.args[2][1].sortOrder, G.Enum.AuctionHouseSortOrder.Buyout); eq(c.args[3], true)
  eq(QF.snipe.opened.sell, true)
  eq(QF.snipe.status, "target"); eq(status(), "Ready to buy")
  eq(QF.snipe.target.auctionID, 2202, "the Defender's cheapest, not the Monkey's 9,000")
  eq(QF.snipe.opened.seen.other, 1, "the Monkey counted as another suffix")
  QF.snipe.target = nil
  -- the Rare with no suffix: its exact key carries suffix 0
  local q1 = count("C_AuctionHouse.SendSearchQuery")
  arm("9019|0", { res(9019, nil, 10000, 2204), res(9019, nil, 40000, 2205) })
  eq(count("C_AuctionHouse.SendSearchQuery"), q1 + 1)
  eq(keyStr(lastCall("C_AuctionHouse.SendSearchQuery").args[1]), "9019:60:0:0")
  eq(QF.snipe.target and QF.snipe.target.auctionID, 2204)
  QF.snipe.target = nil
  QF.db.sfxId[104] = "of the Defender"
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("explore_check_now_cold_item (282): the client has not cached the steal's item: 1 SendSearchQuery on the exact key from the stored level, no Sell-tab search", function()
  QF.db.sfxId[104] = "of the Defender"
  W.items[9004].cold = true -- GetItemInfo returns nil: only the steal's stored item level gives 55
  local q0, s0 = count("C_AuctionHouse.SendSearchQuery"), count("C_AuctionHouse.SendSellSearchQuery")
  local fine, err = pcall(arm, DEF, { res(9004, 104, 20000, 3101) })
  W.items[9004].cold = nil
  if not fine then error(err, 0) end
  eq(count("C_AuctionHouse.SendSellSearchQuery"), s0, "no Sell-tab search")
  eq(count("C_AuctionHouse.SendSearchQuery"), q0 + 1, "one exact search")
  eq(keyStr(lastCall("C_AuctionHouse.SendSearchQuery").args[1]), "9004:55:104:0", "the exact key from the steal's level")
  eq(QF.snipe.target and QF.snipe.target.auctionID, 3101, "Buy armed on it")
  QF.snipe.target = nil
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("explore_buy_p13: armed after an answer; OnClick makes one call, PlaceBid; PostClick books it; pending greys both Buys; another's target never buys", function()
  arm(DEF, { res(9004, 104, 20000, 901), res(9004, 104, 70000, 902) })
  eq(QF.snipe.status, "target")
  eq(status(), "Ready to buy")
  eq(buyText(), "Buy · " .. m(20000, "exact")); eq(page().buy.__enabled, true)
  local snipeBuy = QF.ui.pages.snipe.body.buy
  eq(plain(snipeBuy.__text), "Buy · " .. m(20000, "exact"), "the shared target arms Snipe's Buy too")
  local from = #calls
  onClick(page().buy)
  local api = {}
  for i = from + 1, #calls do if calls[i].name:find("^C_") or calls[i].name:find("^[%u][%w]+$") then api[#api + 1] = calls[i].name end end
  eq(table.concat(api, ","), "C_AuctionHouse.PlaceBid", "OnClick: exactly one call")
  eq(lastCall("C_AuctionHouse.PlaceBid").args[1], 901); eq(lastCall("C_AuctionHouse.PlaceBid").args[2], 20000)
  postClick(page().buy)
  eq(page().buy.__enabled, false, "PostClick disables it"); ok(QF.ui.pending(), "pending")
  eq(QF.snipe.target, nil); eq(X.V.buying, X.V.d)
  runTickers()
  eq(buyText(), "Buying..."); eq(plain(snipeBuy.__text), "Buying...", "one purchase at a time across both tabs")
  eq(status(), "Buying...")
  local n0 = count("C_AuctionHouse.PlaceBid")
  click(page().buy)
  eq(count("C_AuctionHouse.PlaceBid"), n0, "a second click while pending: nothing")
  eq(#violations, 0, table.concat(violations, "; "))
  fire("AUCTION_HOUSE_SHOW_ERROR")
  runTickers()
  -- Snipe's own target: Explore's Buy (forced enabled) does nothing
  QF.snipe.opened = { row = { min = 1 }, key = "9001", name = "x", search = { name = "Plate" } }
  QF.snipe.target = { auctionID = 903, buyout = 1000, t = W.time, name = "x", key = "9001:0:0:0" }
  page().buy.__enabled = true
  click(page().buy)
  eq(count("C_AuctionHouse.PlaceBid"), n0, "not Explore's: no call"); eq(QF.ui.pending(), nil, "no pending")
  QF.snipe.target, QF.snipe.opened = nil, nil
  X.V.failed = nil
end)

T("explore_buy_rejudge: the live next copy, a sold cheapest, armed at the next price with live money, other suffixes, empty", function()
  arm(BEAR, { res(9002, 103, 21000, 1001), res(9002, 103, 24000, 1002) })
  eq(QF.snipe.status, "notdeal"); eq(QF.snipe.target, nil)
  eq(status(), "Not a steal at the live price\nIts next copy now lists at " .. m(24000, "price") .. ".")
  eq(X.V.de.judged.t.next, 24000, "units[2]")
  arm(BEAR, { res(9002, 103, 60000, 1003), res(9002, 103, 66000, 1004) })
  eq(QF.snipe.status, "gone"); eq(status(), "Sold out: next one isn't a deal\nFair value " .. m(46000, "price") .. " (7 sales).")
  arm(BEAR, { res(9002, 103, 25000, 1005), res(9002, 103, 66000, 1006) })
  eq(QF.snipe.status, "target", "armed at the next price: units[2] (66,000, capped by your 50,000) is the next copy")
  eq(QF.snipe.target.buyout, 25000)
  local jd = X.V.de.judged
  eq(jd.unit, 25000); eq(jd.t.next, 50000); eq(jd.r, 46000, "the live answer's fair value is under the next copy")
  eq(plain(strip().resale.__text), "Live price " .. m(25000, "price") .. " (was " .. m(21000, "price") .. ") · resale " .. m(46000, "price"))
  eq(plain(strip().profit.__text), "About " .. plain(QF.money(jd.profit, "signed")) .. " profit after the 5% cut, at "
    .. Core.band(25000, 46000) .. "% of resale.")
  eq(buyText(), "Buy · " .. m(25000, "exact"))
  arm(BEAR, { res(9002, 100, 5000, 1007) })
  eq(QF.snipe.status, "othersfx"); eq(status(), "Only other suffixes listed now")
  arm(BEAR, {})
  eq(QF.snipe.status, "nolisting"); eq(status(), "Sold out: someone bought it")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("explore_buy_freshness_caps: 120 s fresh, 121 s greyed; the daily and item caps; not enough gold; the AH closed", function()
  arm(DEF, { res(9004, 104, 20000, 1101) })
  local t0 = W.time
  W.time = t0 + 120; runTickers()
  eq(buyText(), "Buy · " .. m(20000, "exact")); eq(page().buy.__enabled, true)
  W.time = t0 + 121; runTickers()
  eq(buyText(), "Check now first"); eq(page().buy.__enabled, false)
  eq(status(), "Check now again: the live price is over 2 minutes old.", "never Ready to buy beside a grey Buy")
  ok(not plain(strip().resale.__text):find("^Live price"), "the strip back to the scan's numbers")
  arm(DEF, { res(9004, 104, 20000, 1102) })
  local o = QF.db.opt
  o.dailyCap = 1; runTickers()
  eq(buyText(), "Over your daily cap (1g)"); eq(page().buy.__enabled, false)
  o.dailyCap, o.itemCap = 0, 1; runTickers()
  eq(buyText(), "Over your item cap (1g)"); eq(page().buy.__enabled, false)
  o.itemCap = 0
  local money = W.money
  W.money = 100; runTickers()
  eq(buyText(), "Not enough gold"); eq(page().buy.__enabled, false)
  W.money = money; runTickers()
  eq(page().buy.__enabled, true)
  fire("AUCTION_HOUSE_CLOSED"); runTickers()
  eq(buyText(), "Open the Auction House"); eq(page().buy.__enabled, false)
  fire("AUCTION_HOUSE_SHOW")
  QF.snipe.target = nil
end)

T("explore_buy_failed: an error after Buy, and the 10 s timeout: 'did not go through', never Ready to buy; V.buying cleared", function()
  arm(DEF, { res(9004, 104, 20000, 1201) })
  click(page().buy)
  eq(X.V.buying, X.V.d)
  fire("AUCTION_HOUSE_SHOW_ERROR")
  runTickers()
  eq(QF.ui.pending(), nil); eq(X.V.buying, nil, "cleared")
  eq(status(), "The purchase did not go through. Check now again.")
  arm(DEF, { res(9004, 104, 20000, 1202) })
  eq(status(), "Ready to buy", "a new check")
  click(page().buy)
  advance(10)
  runTickers()
  eq(QF.ui.pending(), nil, "the timeout"); eq(X.V.buying, nil)
  eq(status(), "The purchase did not go through. Check now again.")
  X.V.failed = nil
end)

T("explore_buy_other_row: armed for one steal, another selected: Check now first, disabled", function()
  arm(DEF, { res(9004, 104, 20000, 1301) })
  eq(page().buy.__enabled, true)
  sel("9024|of the Monkey")
  runTickers()
  eq(buyText(), "Check now first"); eq(page().buy.__enabled, false)
  eq(status(), "Check now looks it up: 1 search.\nAt Ready to buy, press Buy (1 purchase).")
  local n0 = count("C_AuctionHouse.PlaceBid")
  onClick(page().buy)
  eq(count("C_AuctionHouse.PlaceBid"), n0, "a forced click buys nothing")
  QF.snipe.target = nil
end)

T("explore_bought: the purchase completed: the buy logged with the item's key; the steal leaves Steals; the strip's words", function()
  arm(DEF, { res(9004, 104, 20000, 1401) })
  local n = #QF.db.log
  click(page().buy)
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1401)
  eq(#QF.db.log, n + 1, "the buy logged")
  local r = QF.db.log[n + 1]
  eq(r.e, "buy"); eq(r.key, "9004:b104"); eq(r.amt, 20000)
  eq(QF.ui.pending(), nil)
  for _, e in ipairs(X.L.steals) do ok(e.key ~= DEF, "left Steals") end
  eq(X.V.buying, nil)
  eq(status(), "Bought for " .. m(20000, "price") .. ". It is in your Ledger.")
  eq(strip().check.__shown, false); eq(page().buy.__shown, false)
  table.remove(QF.db.log, n + 1)
  QF.fire(QF.onLog, {})
  X.V.bought, X.bought = nil, {}
  QF.fairChanged()
end)

T("explore_v31_ideas: a group passing every bar shows with 0 flips; a flooded one with flips stays hidden; ranking; at most 5; near misses", function()
  fresh()
  ideas()
  injectIdeas({ ["U.4.3.30"] = group(), ["U.4.4.50"] = group({ L = 100, flL = 30 }) })
  eq(shownCards(), "Mail 30-39 · good suffixes", "no flips needed; the flooded plate group hidden for all its 10 flips")
  eq(X.L.cards[1].flips, 0); eq(#X.L.cards, 1)
  eq(plain(page().sections.parts[2].count.__text), "1")
  local b = {}
  for i, k in ipairs({ "U.4.2.10", "U.4.2.20", "U.4.3.30", "U.4.3.40", "U.4.4.40", "R.4.0.50", "E.armor" }) do b[k] = group({ S = 20 + 2 * i }) end
  injectIdeas(b)
  eq(#X.L.cards, 5, "at most 5"); eq(page().cards[5].__shown, true)
  for i = 2, #X.L.cards do ok(X.L.cards[i - 1].score >= X.L.cards[i].score, "ranked by score") end
  b = {}
  b["U.4.2.10"] = group({ flL = 20 }) -- one bar: flooded
  b["U.4.2.30"] = group({ flL = 20, S = 40 }) -- one bar too, more sales: before it
  b["U.4.2.20"] = group({ flL = 20, crowdL = 30 }) -- two
  b["U.4.3.30"] = group({ flL = 20, crowdL = 30, floors = { a = 0.5 } }) -- three
  b["U.4.3.40"] = group({ flL = 20, crowdL = 30, floors = { a = 0.5 }, deals = {} }) -- four: not shown
  b["U.4.4.40"] = group({ L = 19, S = 19, flL = 10 }) -- under 20 listed: never a near miss
  injectIdeas(b)
  eq(#X.L.cards, 0)
  local near = {}
  for i, cd in ipairs(X.L.nearCards) do near[i] = cd.key .. ":" .. table.concat(cd.fails, "+") end
  eq(table.concat(near, " "), "U.4.2.30:flooded U.4.2.10:flooded U.4.2.20:flooded+listed", "fewest bars first, then most sales; 3 at most")
  local c = page().card
  eq(c.title.__text, "No search ideas yet"); ok(c.body.__text:find("Closest:$"), c.body.__text)
  for i = 1, 3 do eq(c.near[i].__shown, true); ok(plain(c.near[i].l1.__text) ~= "", "near miss " .. i .. ": its name") end
  eq(plain(c.near[1].l1.__text), "Leather 30-39 · good suffixes"); eq(plain(c.near[1].l2.__text), "50% of its listings flooded")
  X.stale = true
  steals()
end)

T("explore_add_to_snipe: sends nothing; one search with the card's fields; the AH closed; Saved, disabled; covered after a reload, sorted last (284a)", function()
  QF.db.searches = { plate() }
  fresh()
  ideas()
  local two = function() return { ["U.4.2.30"] = group(), ["U.4.4.50"] = group({ S = 40 }) } end -- Leather 30-39, Plate 50-60
  injectIdeas(two())
  local s0, n0 = sent(), #QF.db.searches
  setBox(page().atMost, "40"); setBox(page().minProfit, "3") -- the boxes, not the default rule
  local c = cardBy("Leather 30-39 · good suffixes")
  ok(tipOf(c.add):find("Saves this idea as a Snipe search: Leather 30-39 good suffixes.", 1, true), "the tooltip")
  click(c.add)
  eq(#QF.db.searches, n0 + 1)
  local s = QF.db.searches[n0 + 1]
  eq(s.name, "Leather 30-39 good suffixes")
  eq(s.classes[1], 4); eq(s.classes[2].class, 4); eq(s.classes[2].sub, 2); eq(#s.classes, 2)
  eq(table.concat(s.qualities, ","), "2"); eq(s.minLevel, 30); eq(s.maxLevel, 39)
  eq(table.concat(s.suffixes, ","), "of the Bear,of the Monkey")
  eq(s.maxPct, 0.4); eq(s.minProfit, 30000); eq(s.minEv, "Some"); eq(s.sim, QF.db.opt.sim)
  eq(s.idea, "U.4.2.30", "the card's key kept on the search (284a)")
  c = cardBy("Leather 30-39 · good suffixes")
  eq(plain(c.note.__text), 'Saved "Leather 30-39 good suffixes" to Snipe. Sent nothing.')
  eq(c.badges[1].on, true, "In your searches"); eq(plain(c.add.__text), "Saved"); eq(c.add.__enabled, false)
  click(c.add)
  eq(#QF.db.searches, n0 + 1, "a second click saves nothing")
  X.V.saved = {} -- as after a /reload: still covered, Add to Snipe off (284a)
  setBox(page().atMost, "60")
  c = cardBy("Leather 30-39 · good suffixes")
  eq(c.badges[1].on, true, "In your searches"); eq(plain(c.add.__text), "Saved"); eq(c.add.__enabled, false)
  eq(plain(c.note.__text), 'In Snipe as "Leather 30-39 good suffixes".')
  ok(tipOf(c):find('Your "Leather 30-39 good suffixes" search is this idea, saved to Snipe, so Add to Snipe is off.', 1, true), "tip")
  onClick(c.add)
  eq(#QF.db.searches, n0 + 1, "no duplicate after a reload")
  fire("AUCTION_HOUSE_CLOSED")
  slash("ledger")
  click(tab("Explore")); pump()
  ideas()
  local p = cardBy("Plate 50-60 · good suffixes")
  eq(p.add.__enabled, true, "works with the AH closed")
  click(p.add)
  s = QF.db.searches[n0 + 2]
  eq(s.name, "Plate 50-60 good suffixes"); eq(table.concat(s.suffixes, ","), "of the Defender"); eq(s.minLevel, 50); eq(s.maxLevel, 60)
  eq(sent(), s0, "sends nothing")
  fire("AUCTION_HOUSE_SHOW")
  -- a double click on the first card's Add to Snipe saves once: after a save the cards keep their places until the
  -- next pass or a rule box change (the saved card is covered now and would sort last)
  QF.db.searches, X.V.saved = { plate() }, {}
  fresh()
  ideas()
  injectIdeas(two())
  local first, name1, n1 = page().cards[1], plain(page().cards[1].name.__text), #QF.db.searches
  eq(first.badges[1].on, false, "the first card is not covered yet: " .. shownCards())
  click(first.add); click(first.add)
  eq(#QF.db.searches, n1 + 1, "a double click saves once")
  eq(plain(page().cards[1].name.__text), name1, "the saved card keeps its place"); eq(page().cards[1].add.__enabled, false)
  X.stale = true; show() -- the next pass: by score again (both covered now)
  ideas(); injectIdeas(two())
  ok(plain(page().cards[1].name.__text) ~= name1, "sorted again after a pass: " .. shownCards())
  QF.db.searches, X.V.saved = { plate() }, {}
  fresh()
  ideas()
  injectIdeas(two())
  first = page().cards[1]
  eq(plain(first.name.__text), name1, "uncovered first again")
  click(first.add)
  eq(plain(page().cards[1].name.__text), name1, "kept in place")
  setBox(page().atMost, "60") -- a rule box change: by score again
  ok(plain(page().cards[1].name.__text) ~= name1, "sorted again after a box change: " .. shownCards())
  QF.db.searches = { plate() }
  click(tab("Explore")); pump()
  steals()
end)

T("explore_idea_cover: a saved idea stays covered after a reload by its key or its name, sorts last, Add to Snipe off (284a)", function()
  QF.db.searches, X.V.saved = {}, {}
  fresh()
  ideas()
  -- no steal or flip of these groups: no share cover, as on the real file
  injectIdeas({ ["U.4.1.20"] = group({ S = 50 }), ["U.4.3.40"] = group() })
  local cloth, mail = "Cloth 20-29 · good suffixes", "Mail 40-49 · good suffixes"
  eq(shownCards(), cloth .. " / " .. mail, "by score")
  eq(cardBy(cloth).badges[1].on, false)
  click(cardBy(cloth).add)
  local s = QF.db.searches[1]
  eq(#QF.db.searches, 1); eq(s.idea, "U.4.1.20")
  local function covered(why, box)
    X.V.saved = {} -- as after a /reload
    setBox(page().atMost, box) -- a rule box change sorts again
    eq(shownCards(), mail .. " / " .. cloth, "covered sorts last: " .. why)
    local c = cardBy(cloth)
    eq(c.badges[1].on, true, why); eq(plain(c.add.__text), "Saved"); eq(c.add.__enabled, false)
    onClick(c.add)
    eq(#QF.db.searches, 1, "no duplicate: " .. why)
    eq(cardBy(mail).badges[1].on, false, "the other card stays uncovered")
  end
  covered("the key and the name", "50")
  s.name = "My cloth"
  covered("the key", "60")
  s.name, s.idea = "Cloth 20-29 good suffixes", nil -- saved before 0.4.2
  covered("the name", "50")
  s.name = "My cloth"
  X.V.saved = {}
  setBox(page().atMost, "60")
  eq(shownCards(), cloth .. " / " .. mail, "neither: uncovered again")
  eq(cardBy(cloth).add.__enabled, true)
  QF.db.searches, X.V.saved = { plate() }, {}
end)

T("explore_idea_edited (284a): Add to Snipe's search edited and renamed in the editor keeps its idea; the card stays covered", function()
  QF.db.searches, X.V.saved = {}, {}
  fresh()
  ideas()
  injectIdeas({ ["U.4.1.20"] = group({ S = 50 }), ["U.4.3.40"] = group() })
  local cloth = "Cloth 20-29 · good suffixes"
  click(cardBy(cloth).add)
  QF.ui.select(QF.db.searches[1])
  click(tab("Snipe")); pump()
  click(find(function(f) return f.__text == "Edit search" or plain(f.__text):find('^Edit "Cloth') ~= nil end))
  local ed = editor()
  eq(ed.__shown, true, "the editor on the saved search")
  ed.inputs.name.__text = "My cloth"
  click(find(function(f) return f.__text == "Save" and f.__parent == ed end))
  local s = QF.db.searches[1]
  eq(#QF.db.searches, 1); eq(s.name, "My cloth"); eq(s.idea, "U.4.1.20", "the edited search keeps its card's key")
  click(tab("Explore")); pump()
  ideas()
  X.V.saved = {} -- as after a /reload
  setBox(page().atMost, "50")
  local c = cardBy(cloth)
  eq(c.badges[1].on, true, "In your searches"); eq(c.add.__enabled, false)
  eq(plain(c.note.__text), 'In Snipe as "My cloth".')
  onClick(c.add)
  eq(#QF.db.searches, 1, "no duplicate")
  QF.db.searches, X.V.saved = { plate() }, {}
end)

T("explore_edit_first: sends nothing; the editor prefilled with the From Explore note; Cancel keeps nothing; disabled with the AH closed", function()
  QF.db.searches = { plate() }
  fresh()
  ideas()
  injectIdeas({ ["U.4.2.30"] = group() }) -- one card: Leather 30-39
  local s0, n0 = sent(), #QF.db.searches
  click(cardBy("Leather 30-39 · good suffixes").edit)
  local ed = editor()
  eq(ed.__shown, true, "the editor on the Snipe tab"); eq(QF.ui.pages.snipe.__shown, true)
  eq(ed.inputs.name.__text, "Leather 30-39 good suffixes")
  eq(ed.inputs.minLevel.__text, "30"); eq(ed.inputs.maxLevel.__text, "39"); eq(ed.inputs.maxPct.__text, "60"); eq(ed.inputs.gold.__text, "1")
  eq(plain(ed.status.__text), "From Explore: check it, then Save. Nothing is kept until you do.")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == ed end))
  eq(#QF.db.searches, n0, "Cancel keeps nothing")
  eq(sent(), s0, "sends nothing")
  click(tab("Explore")); pump()
  ideas()
  local same = plate()
  same.name = "Leather 30-39 good suffixes"
  QF.db.searches[#QF.db.searches + 1] = same -- covers the card by name -- covers the card by name
  setBox(page().atMost, "50")
  eq(cardBy("Leather 30-39 · good suffixes").add.__enabled, false, "covered: Add to Snipe off")
  click(cardBy("Leather 30-39 · good suffixes").edit)
  eq(editor().inputs.name.__text, "Leather 30-39 good suffixes 2", "a taken name gets 2")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == editor() end))
  table.remove(QF.db.searches)
  click(tab("Explore")); pump()
  ideas()
  fire("AUCTION_HOUSE_CLOSED")
  slash("ledger")
  click(tab("Explore")); pump()
  local c = cardBy("Leather 30-39 · good suffixes")
  eq(c.edit.__enabled, false)
  eq(tipOf(c.edit), "Open the Auction House: the editor lives on the Snipe tab.")
  onClick(c.edit)
  eq(QF.ui.pages.explore.__shown, true, "a forced click opens nothing")
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Explore")); pump()
  steals()
end)

T("explore_states: stale at 3 days, running, no steals (both bodies, the Rare and Epic line), no ideas, the AH closed", function()
  fresh()
  local snap = QF.db.snap.F
  local t0 = snap.t
  snap.t = t0 - 3 * DAY
  fresh()
  eq(page().card.title.__text, "Your last scan is too old")
  eq(page().card.body.__text, "Your last scan is from 3 days ago. Gear prices need a scan from today or the 2 days before, so Explore waits "
    .. "for a new one. Scan now: about a minute.")
  eq(page().sections.__shown, false, "rows 94-124 hidden"); eq(page().steals.__shown, false)
  snap.t = t0
  QF.fire(QF.onScanDone)
  fresh()
  eq(page().card.__shown, false)
  -- running
  local real = G.debugprofilestop
  local clock = 0
  G.debugprofilestop = function() clock = clock + 2.5; return clock end
  X.stale = true
  click(tab("Snipe")); click(tab("Explore"))
  pump(3)
  eq(X.state, "running"); eq(page().card.title.__text, "Reading your last scan"); eq(page().steals.__shown, false)
  G.debugprofilestop = real
  pump()
  -- no steals, some left out (two bought, the Rare axe over At most 25)
  X.bought["9024|of the Monkey"] = true
  setBox(page().atMost, "25")
  eq(#X.L.steals, 0)
  eq(page().card.title.__text, "No steals in your last scan right now")
  eq(page().card.body.__text, "All 5 underpriced listings were left out: 1 at the vendor price, 1 with a bad, average or no suffix, 1 with "
    .. "too little suffix data, 1 with too little data, 1 not cheap against resale. Show the ones left out to see why.\nClosest:",
    "the Rare and Epic line gives way to the near misses when they do not fit")
  local nr = page().card.near
  eq(plain(nr[1].l1.__text), "Wolfstalker Gloves of the Bear · " .. m(6000, "price") .. " · +2g 21s at resale")
  eq(plain(nr[1].l2.__text), "too little data, too many copies, flooded", "fewest gates first, each in words")
  eq(plain(nr[2].l1.__text), "Nightscape Tunic of the Monkey · " .. m(19500, "price") .. " · +69s 05c at resale")
  eq(plain(nr[2].l2.__text), "over your At most, under your Min profit, too many copies"); eq(nr[3].__shown, false, "two candidates")
  ok(plain(page().footnote.__text):find("^From your last scan, %d+ min ago: some may have sold%.$"), "no Check now words with no steals")
  eq(page().leftLink.__shown, true, "the link stays")
  X.bought = {}
  -- nothing underpriced
  setBox(page().minProfit, "9999")
  eq(page().card.body.__text, plural(X.L.ruleOnly, "listing") .. " under fair value, none at At most 25% and Min profit 9999g: raise At "
    .. "most or lower Min profit to see more.", "the boxes, not the scan")
  ok(X.L.ruleOnly > 0)
  setBox(page().minProfit, "1"); setBox(page().atMost, "60")
  -- no ideas: no flips
  local led = QF.ledger
  QF.ledger = function() return { flips = {} } end
  local fine, err = pcall(function()
  setBox(page().atMost, "60")
  ideas()
  eq(page().card.title.__text, "No search ideas yet")
  ok(page().card.body.__text:find("^An idea needs sales on many items of one group, bargains on 2 different days and a calm market%. "
    .. "None qualifies in your last scans%. Your flips only rank ideas that qualify%."), page().card.body.__text)
  end)
  QF.ledger = led
  if not fine then error(err, 0) end
  steals()
  -- the AH closed: everything reads; Check now, Buy and Edit first disabled; Add to Snipe works
  fire("AUCTION_HOUSE_CLOSED")
  slash("ledger")
  click(tab("Explore")); pump()
  eq(#shownRows(page().steals), 4, "the steals read")
  eq(strip().check.__enabled, false); eq(buyText(), "Open the Auction House")
  ideas()
  injectIdeas({ ["U.4.2.30"] = group() })
  eq(cardBy("Leather 30-39 · good suffixes").edit.__enabled, false); eq(cardBy("Leather 30-39 · good suffixes").add.__enabled, true)
  fire("AUCTION_HOUSE_SHOW")
  click(tab("Explore")); pump()
  steals()
end)

T("explore_invalidate: scan done, a live answer (its group only), a post, a buy, a new day, 3 h, the house, opt.sim", function()
  fresh()
  -- scan done: a whole pass over the new snapshot at the next show
  local snap = QF.db.snap.F
  QF.db.snap.F = { t = snap.t + 60, n = snap.n, u = "", i = {} }
  for k, v in pairs(snap.i) do QF.db.snap.F.i[k] = v end
  QF.db.snap.F.i["9005"] = Core.snapEncode({ ["0"] = { 9000 * 4 + 3, 50000 * 4 + 3, 52000 * 4 + 3 } })
  click(tab("Snipe"))
  QF.fire(QF.onScanDone)
  eq(X.state, "idle", "stale: waits for the next show")
  click(tab("Explore")); pump()
  eq(X.state, "done"); eq(entry("9005|0").p, 9000, "the new snapshot")
  QF.db.snap.F = snap
  QF.fire(QF.onScanDone)
  fresh()
  -- a live answer: only its similar-items group
  local keep = entry("9001|of Agility")
  local n = fairCalls(function() QF.recordLive(9003, "of the Monkey", { 61000, 62000 }, 2); pump() end)
  eq(n, 2, "9003 and 9004 (plate legs): their two names")
  eq(entry("9001|of Agility"), keep, "the other entries untouched")
  QF.db.live.F = {}
  QF.fairChanged()
  -- a buy changes no fair value; a post judges its group again with a fresh c
  fresh()
  n = fairCalls(function()
    within("click", nil, QF.logEvent, { e = "buy", id = 1, link = lk(9003, nameOf(9003, 100), 100), key = "9003:b100", name = nameOf(9003, 100), amt = 16000 })
    pump()
  end)
  eq(n, 0, "a buy changes no fair value")
  local before = X.c
  n = fairCalls(function()
    within("click", nil, QF.logEvent, { e = "post", id = 2, link = lk(9003, nameOf(9003, 100), 100), key = "9003:b100", name = nameOf(9003, 100),
      amt = 90000, qty = 1, dur = 3, fair = false })
    pump()
  end)
  eq(n, 2, "9003 and 9004 again")
  ok(X.c ~= before, "with a fresh c")
  table.remove(QF.db.log); table.remove(QF.db.log)
  QF.fire(QF.onLog, {})
  X.V.bought, X.bought = nil, {}
  QF.fairChanged()
  -- the rules: house, opt.sim, a new day and 3 h make a whole pass
  fresh()
  local function whole(fn)
    local at = X.at
    W.time = W.time + 1
    fn()
    show()
    return X.at ~= at
  end
  ok(whole(function() QF.db.opt.sim = 4 end), "opt.sim"); QF.db.opt.sim = 3; show()
  ok(whole(function() QF.db.snap.G = QF.db.snap.F; QF.db.house = "G" end), "house"); eq(X.house, "G")
  QF.db.house, QF.db.snap.G = "auto", nil; show(); eq(X.house, "F")
  ok(whole(function() W.time = W.time + 3 * 3600 end), "3 h")
  local mid = (math.floor(W.time / 86400) + 1) * 86400 -- a pass at 23:50 UTC, shown again at 00:15: under 3 h
  W.time = mid - 600; fresh()
  ok(whole(function() W.time = mid + 900 end), "a new UTC day")
  W.time = NOW; fresh()
  ok(not whole(function() end), "nothing changed: the same pass")
  W.time = NOW; fresh()
end)

local function jobFrame() -- a pass just started from a tab switch, one unit per frame; nothing else runs an OnUpdate
  X.stale = true
  click(tab("Snipe")); click(tab("Explore"))
  local job
  for _, f in ipairs(frames) do if f.__scripts.OnUpdate then job = f end end
  return job, function() within("onupdate", job, job.__scripts.OnUpdate, job, 0.016) end
end
local function slowClock() -- one unit per frame
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end
  return function() G.debugprofilestop = dps end
end
local function judged() -- every entry's key, price, resale and rule-free gate, sorted
  local t = {}
  for _, e in ipairs(X.entries) do t[#t + 1] = e.key .. "=" .. e.p .. "," .. tostring(e.r) .. "," .. tostring(e.gate0) end
  table.sort(t)
  return table.concat(t, "\n")
end

T("explore_fresh_c_on_ledger: a unit after the ledger moved mid-pass takes a fresh c and memo; the same ledger keeps it", function()
  fresh()
  local undo = slowClock()
  local _, frame = jobFrame()
  frame(); frame()
  local c = X.c
  frame()
  eq(X.c, c, "the same ledger: the same c")
  local realLed = QF.ledger
  local moved = setmetatable({}, { __index = realLed() })
  QF.ledger = function() return moved end
  frame()
  eq(X.state, "running", "still mid-pass")
  ok(X.c ~= c, "a fresh c"); ok(X.c.memo ~= c.memo, "and a fresh memo"); eq(X.c.led, moved)
  local c2 = X.c
  frame()
  eq(X.c, c2, "kept while the ledger stays")
  QF.ledger = realLed
  undo(); pump()
  eq(X.state, "done")
end)

T("explore_event_mid_pass: a live answer during a pass: the pass ends, then its group; the old rows stay; no key twice; a whole pass's entries", function()
  fresh()
  local undo = slowClock()
  local job, frame = jobFrame()
  frame() -- the start unit: new tables
  for _ = 1, 20000 do if entry("9001|of the Monkey") then break end frame() end -- judged by this pass
  eq(X.state, "running")
  QF.recordLive(9001, "of the Monkey", { 50000, 52000 }, 2) -- the next copy up: a higher resale
  eq(X.state, "running"); ok(next(X.dirty) ~= nil, "only marked")
  for _ = 1, 20000 do if X.state ~= "running" then break end frame() end
  eq(X.state, "done", "the pass ended")
  local atEnd, rows = judged(), keysShown()
  ok(rows ~= "", "its steals shown")
  ok(job.__scripts.OnUpdate ~= nil, "then the dirty run")
  frame()
  ok(job.__scripts.OnUpdate ~= nil, "the dirty run still running")
  eq(page().card.__shown, false, "no progress card"); eq(keysShown(), rows, "the old rows stay")
  for _ = 1, 20000 do if not job.__scripts.OnUpdate then break end frame() end
  undo()
  local seen, twice = {}, nil
  for _, e in ipairs(X.entries) do if seen[e.key] then twice = e.key end; seen[e.key] = true end
  eq(twice, nil, "no key twice")
  local after = judged()
  ok(after ~= atEnd, "the dirty run judged the answer the pass had missed")
  X.stale = true; show()
  eq(judged(), after, "the same entries as a whole pass")
  QF.db.live.F = {}; QF.fairChanged()
  fresh()
end)

T("explore_late_name: an uncached item's row reads Item N, then its name one frame after GET_ITEM_INFO_RECEIVED; a burst repaints once", function()
  fresh()
  local keys = {}
  for k in keysShown():gmatch("[^,]+") do keys[#keys + 1] = k end
  local k1, k2
  for _, k in ipairs(keys) do
    if not k1 then k1 = k elseif Core.itemIDFromKey(k) ~= Core.itemIDFromKey(k1) then k2 = k; break end
  end
  ok(k1 and k2, "two steals of two items")
  local ids = { tonumber(k1:match("^%d+")), tonumber(k2:match("^%d+")) }
  local saved = {}
  for i, id in ipairs(ids) do saved[i] = { W.items[id].name, QF.db.names[id] }; W.items[id].name, QF.db.names[id] = nil, nil end
  X.stale = true; show()
  local function nameOfRow(k) return plain(rowOf(k).name.__text) end
  local sfx1 = rowOf(k1).item.sfx
  eq(nameOfRow(k1), "Item " .. ids[1] .. (sfx1 and (" " .. sfx1) or ""), "nameless")
  for i, id in ipairs(ids) do W.items[id].name = saved[i][1] end
  local P, n = page(), 0
  local real = P.steals.refresh
  P.steals.refresh = function(...) n = n + 1; return real(...) end
  fire("GET_ITEM_INFO_RECEIVED", ids[1], false); pump(1)
  eq(n, 0, "a failed load: nothing"); eq(X.names[ids[1]], nil)
  fire("GET_ITEM_INFO_RECEIVED", ids[1], true); fire("GET_ITEM_INFO_RECEIVED", ids[2], true)
  eq(n, 0, "not in the event")
  ok(nameOfRow(k1):find("^Item "), "still Item N before the frame")
  pump(1)
  P.steals.refresh = real
  eq(n, 1, "a burst repaints once")
  eq(nameOfRow(k1), saved[1][1] .. (sfx1 and (" " .. sfx1) or ""), "named in the next frame")
  eq(X.names[ids[2]], saved[2][1], "the other name kept")
  for i, id in ipairs(ids) do QF.db.names[id] = saved[i][2] end
  fresh()
end)

T("explore_sends_nothing: the section switch, rows, the link, the boxes, hovers, the cards' hovers", function()
  fresh()
  local s0 = sent()
  for _, r in ipairs(shownRows(page().steals)) do click(r); tipOf(r) end
  click(page().leftLink)
  for _, r in ipairs(shownRows(page().steals)) do click(r); tipOf(r) end
  click(page().leftLink)
  tipOf(page().leftLink)
  setBox(page().atMost, "50"); setBox(page().atMost, "60"); setBox(page().minProfit, "2"); setBox(page().minProfit, "1")
  ideas()
  for _, c in ipairs(page().cards) do if c.__shown then tipOf(c); tipOf(c.add); tipOf(c.edit) end end
  steals()
  eq(sent(), s0, "zero requests or actions")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("snipe_it_same_suffix_only: Buy arms the steal's own suffix name (any part); a part with no name never; 0 matches only 0", function()
  arm("9024|of the Monkey", { res(9024, 102, 3000, 1501), res(9024, 100, 5000, 1502), res(9024, 100, 40000, 1506), res(9024, 999, 2000, 1503) })
  eq(QF.snipe.status, "target"); eq(QF.snipe.target.buyout, 5000, "the Monkey's cheapest, not Agility's 3,000")
  eq(QF.snipe.opened.seen.n, 2); eq(QF.snipe.opened.seen.other, 2, "Agility and the unnamed part")
  arm("9019|0", { res(9019, 100, 8000, 1504), res(9019, nil, 10000, 1505) })
  eq(QF.snipe.opened.onlySfx, "0")
  eq(QF.snipe.target and QF.snipe.target.buyout, 10000, "no suffix matches only part 0")
  QF.snipe.target = nil
end)

T("snipe_rows_unchanged: an entry without judge arms on the first result, any suffix, as before", function()
  local k = { itemID = 9001, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } -- asked the Sell tab's way: every suffix
  local d = { row = { itemKey = k, key = Core.itemKeyString(k), min = 30000 }, sell = true, key = "9001", name = "Nightscape Tunic", quality = 2,
    search = { name = "Scan deals", vendor = false, minProfit = 0, maxPct = 0.6 } }
  within("click", nil, QF.openDeal, d)
  answer({ res(9001, 102, 15000, 1601), res(9001, 100, 25000, 1602) })
  eq(QF.snipe.target.buyout, 15000, "the first result"); eq(d.seen.n, 2); eq(d.seen.other, 0)
  within("click", nil, QF.openDeal, d)
  answer({ res(9001, 102, 31000, 1603) })
  eq(QF.snipe.status, "gone", "over row.min and not starred: gone, never notdeal")
  QF.snipe.target = nil
end)

T("snipe_explore_card: Snipe's From Explore card after Check now; < Explore sends nothing and shows Explore; a search ends it", function()
  fresh()
  sel(DEF)
  W.time = W.time + 1
  check()
  click(tab("Snipe")); pump()
  local card = QF.ui.pages.snipe.body.card
  eq(card.__shown, true, "the card")
  eq(plain(card.text.__text), "From Explore: Lofty Legguards of the Defender, " .. m(20000, "price") .. " at your last scan. Its item search "
    .. "checks the live price: Buy is ready only for a listing of Lofty Legguards of the Defender that is still a steal.")
  eq(card.buttons.explore.__shown, true, "< Explore")
  local s0 = sent()
  click(card.buttons.explore)
  eq(sent(), s0, "< Explore sends nothing"); eq(page().__shown, true, "Explore shown")
  click(tab("Snipe"))
  W.time = W.time + 1
  within("click", nil, QF.runSearch, QF.db.searches[1])
  ok(not card.__shown or not plain(card.text.__text):find("From Explore", 1, true), "a search ends it")
  QF.snipe.itemKey = nil
  click(tab("Explore")); pump()
end)

T("caps_still_work: Explore's armed Buy is greyed over the daily cap; the Ledger card's Spent today line", function()
  local o = QF.db.opt
  o.dailyCap = 300
  local log = QF.db.log
  log[#log + 1] = { e = "buy", t = NOW - 60, key = "9002:b103", link = lk(9002, nameOf(9002, 103), 103), name = nameOf(9002, 103),
    amt = 2980000, id = 901, house = "F" }
  arm(DEF, { res(9004, 104, 25000, 1701) })
  eq(QF.snipe.status, "target")
  eq(buyText(), "Over your daily cap (300g)"); eq(page().buy.__enabled, false)
  eq(plain(QF.ui.pages.snipe.body.buy.__text), "Over your daily cap (300g)", "Snipe's too")
  o.dailyCap, o.itemCap = 0, 1
  runTickers()
  eq(buyText(), "Over your item cap (1g)"); eq(page().buy.__enabled, false)
  o.itemCap, o.dailyCap = 0, 300
  click(tab("Ledger"))
  local title = find(function(f) return f.__text == "In unsold stock" end)
  eq(tipOf(title.__parent):match("Spent today: [^|]*$"), "Spent today: 298g of your 300g daily cap.")
  o.dailyCap = 0
  ok(not tipOf(title.__parent):find("Spent today", 1, true), "no line with no daily cap")
  table.remove(log)
  QF.fire(QF.onLog, {})
  X.V.bought = nil
  QF.snipe.target = nil
  QF.fairChanged()
  click(tab("Explore")); pump()
end)

T("explore_resale_terms: a cluster's next copy; similar items' sales, other suffixes and similar copies set no cap; non-gear; your lowest copy", function()
  fresh()
  local function fairOf(id, name, price) local fx = QF.factsFor(id, nil, nil, true); fx.sfx = name; return QF.fair(tostring(id), id, QF.ctx(), price, fx) end
  -- a cluster at one price: only the listing itself is left out, the second copy at that price is the next copy
  QF.recordLive(9004, "of the Defender", { 20000, 20000, 70000 }, 3)
  local f = fairOf(9004, "of the Defender", 20000)
  eq(f.rIn.next, 20000, "the second copy at the same price is the next copy"); eq(f.r, 19900); eq(f.rTerm, "next")
  QF.db.live.F = {}; QF.fairChanged()
  -- no sale of the item + suffix: the similar chest's Bear sales, labelled similar, set no cap (0.4.1): R is fair
  f = fairOf(9001, "of the Bear", 30000)
  ok(f.rIn and f.rIn.sale, "a sale from the similar chest")
  eq(f.rIn.salesFrom, "similar"); ok(f.rIn.ns >= 3); eq(f.rIn.sale, 68000)
  eq(f.rTerm, "fair", "3+ sales only on similar items: no cap"); eq(f.r, f.v); eq(f.r, 46000)
  eq(plain(QF.termWords(f.rTerm, f.rIn)), "fair value " .. m(46000, "price") .. " (" .. f.rIn.ns .. " sales, similar items)",
    "the words name the similar items' sales behind fair")
  -- a cheaper other suffix of the item, listed live: no cap (0.4.1); the item's own next copy still caps
  QF.recordLive(9024, "of the Bear", { 3000 }, 1)
  f = fairOf(9024, "of Agility", 8000)
  eq(f.rTerm, "next", "the Bear at 3,000 does not cap Agility"); eq(f.r, 29900)
  QF.db.live.F = {}; QF.fairChanged()
  -- non-gear: its next listed copy and its sales
  f = QF.fair("9019", 9019, QF.ctx(), 10000, { class = 7, sub = 0, q = 3 })
  ok(f.rIn, "a resale for non-gear"); eq(f.gear, false)
  eq(f.rIn.next, 40000, "the next listed copy, the listing itself left out")
  ok(f.rIn.sale, "its sales"); eq(f.rIn.salesFrom, "item")
  -- the cheapest copy on similar items; the lowest of your own copies
  QF.setItem(9030, { class = 4, sub = 2, inv = 5, q = 2, req = 36, ilvl = 41, vendor = 10000 })
  QF.recordLive(9002, "of the Monkey", { 15000 }, 1); QF.recordLive(9030, "of the Monkey", { 12000 }, 1)
  f = fairOf(9001, "of the Monkey", 19500)
  eq(f.rTerm, "next", "0.4.1: a cheaper Monkey on a similar chest (12,000) sets no cap"); eq(f.r, 29900)
  QF.db.live.F = {}; QF.fairChanged()
  local post = { e = "post", t = NOW - 3 * 3600 + 120, key = "9002:b103", link = lk(9002, nameOf(9002, 103), 103), name = nameOf(9002, 103),
    amt = 66000, qty = 1, dur = 3, house = "F", id = 70003 }
  table.insert(QF.db.log, post); QF.fire(QF.onLog, post); QF.fairChanged(); fresh()
  local mine, nx = entry(BEAR).rIn.mine, entry(BEAR).rIn.next
  for i = #QF.db.log, 1, -1 do if QF.db.log[i] == post then table.remove(QF.db.log, i) end end
  QF.db.items[9030] = nil; QF.loadItems()
  QF.fire(QF.onLog, {}); QF.fairChanged(); fresh()
  eq(mine, 50000, "the lower of your two copies"); eq(nx, 50000)
  -- your copies of one suffix name under two suffix parts (Monkey is b100 and b101): the lowest, whichever comes first
  local function mineOf(at)
    local c = QF.ctx()
    c.mine = { [9001] = { prices = {}, at = at } }
    local fx = QF.factsFor(9001, nil, nil, true)
    fx.sfx = "of the Monkey"
    return QF.fair("9001", 9001, c, 19500, fx).rIn.mine
  end
  eq(mineOf({ ["b100:79000"] = 1, ["b101:30000"] = 1 }), 30000, "b101's copy is the lower")
  eq(mineOf({ ["b100:19500"] = 1, ["b101:30000"] = 1 }), 19500, "b100's copy is the lower")
end)

T("lone_cheap_copy_tooltip: no price: Fair value counts the lone cheap copy; the Resale's fair value leaves it out and says so", function()
  fresh()
  local function tip(id, bonus) -- the tooltip's QuickFlips label -> value lines over id's link, no Snipe row
    local tt, link = G.GameTooltip, lk(id, nameOf(id, bonus), bonus)
    rawset(tt, "GetItem", function() return nameOf(id, bonus), link end)
    local from, t = #calls, {}
    for _, h in ipairs(W.tooltipHooks) do within("hover", nil, h.fn, tt, { id = id }) end
    for i = from + 1, #calls do if calls[i].name == "GameTooltip:AddDoubleLine" then t[calls[i].args[1]] = plain(calls[i].args[2]) end end
    rawset(tt, "GetItem", nil)
    return t
  end
  local t = tip(9013, 106) -- the Owl: one copy at 10,000, the rest at 40,000+
  eq(t["Fair value"], m(30800) .. " · Solid evidence", "QF.fair with no price: the 10,000 copy counted, as the Ledger's Fair now")
  eq(t["Resale"], m(29200) .. " · fair value " .. m(29200, "price") .. " without the cheapest copy",
    "R's fair leaves the copy being judged out, and the words say so")
  t = tip(9026, 100) -- the Monkey: fair is the same with or without its 20,000 copy
  eq(t["Fair value"], m(34900) .. " · Solid evidence")
  eq(t["Resale"], m(34900) .. " · fair value " .. m(34900, "price"), "the same fair value: nothing to say")
end)

T("explore_d1_flood: flooded on the scanned day before the last only, on the real Data path: the judge and the entry say flooded", function()
  local was, d1 = QF.db.h.F["9004"], Core.day(SCAN_T) - 1
  local function rerun(str) -- Data's market phases again on this history, then a whole pass
    QF.db.h.F["9004"] = str
    QF.sup.F, QF.sfc.F = nil, nil
    QF.fairChanged()
    fresh()
  end
  local pts = Core.decode(was)
  for _, p in ipairs(pts) do if p.d == d1 then p.n = 12 end end -- 2 a day, 12 on d1 alone
  rerun(Core.encode(pts))
  local s0, s1 = QF.supplyOf("F", "9004")
  eq(s0.ratio, nil, "d0 not flooded"); ok((s1.ratio or 0) >= Core.BAR.flood, "d1 flooded: " .. tostring(s1.ratio))
  local fx, c = QF.factsFor(9004), QF.ctx()
  fx.sfx = "of the Defender"
  local v = QF.verdict(20000, QF.fair("9004", 9004, c, 20000, fx), { maxPct = X.F.maxPct, minProfit = X.F.minProfit, minEv = "Some" },
    c, fx.vendor)
  eq(v.gate, "flooded", "the judge reads d1's supply")
  eq(entry(DEF).gate, "flooded", "Explore's entry too")
  rerun(was)
  eq(entry(DEF).gate, nil, "back to a steal")
end)

T("explore_live_gates: the live judge's own class, vendor, flood, profit at the live price, a missing or Thin resale; stacks at unit prices; a looser rule says so", function()
  -- profit at the live unit price, as a number
  arm(BEAR, { res(9002, 103, 25000, 1701), res(9002, 103, 66000, 1702) })
  local e, jd = X.V.de, X.V.de.judged
  eq(jd.profit, jd.vd.profit, "the one judge's profit"); eq(jd.vd.x.p, 25000, "at the live unit price"); ok(jd.profit < e.profit)
  eq(jd.base, jd.vd.V or jd.r)
  QF.snipe.target = nil
  -- the vendor floor at the live price
  arm(DEF, { res(9004, 104, 15000, 1703), res(9004, 104, 70000, 1704) }) -- 15,000 <= 1.25 x 12,670
  eq(QF.snipe.target, nil); eq(X.V.de.judged.gate, "vendor")
  -- the stored facts keep Buy off on their own: the market's supply, the suffix class, the resale's evidence
  local real = { fair = QF.fair, supply = QF.supplyOf }
  local function armWith(fair, supply, results)
    fresh(); sel(DEF); W.time = W.time + 1; check()
    QF.fair, QF.supplyOf = fair or real.fair, supply or real.supply
    local fine, err = pcall(answer, results)
    QF.fair, QF.supplyOf = real.fair, real.supply
    if not fine then error(err, 0) end
    runTickers()
  end
  local function facts(k, v) return function(...) local f = real.fair(...); if f.j then f.j[k] = v end; return f end end
  armWith(nil, function() return { known = true, n = 30, ratio = 1.4 }, {} end, { res(9004, 104, 20000, 1705), res(9004, 104, 70000, 1706) })
  eq(QF.snipe.target, nil); eq(X.V.de.judged.gate, "flooded")
  ok(status():find("^Not a steal at the live price"), status())
  armWith(facts("cls", "horrible"), nil, { res(9004, 104, 20000, 1707), res(9004, 104, 70000, 1708) })
  eq(QF.snipe.target, nil); eq(X.V.de.judged.gate, "suffix")
  armWith(function(...) local f = real.fair(...); f.rIn = nil; if f.j then f.j.r = nil end; return f end, nil,
    { res(9004, 104, 20000, 1709), res(9004, 104, 70000, 1710) })
  eq(QF.snipe.target, nil); eq(X.V.de.judged.gate, "evidence", "no resale")
  armWith(facts("rEv", "Thin"), nil, { res(9004, 104, 20000, 1711), res(9004, 104, 70000, 1712) })
  eq(QF.snipe.target, nil, "Thin: not armed"); eq(X.V.de.judged.gate, "evidence")
  -- a stack: unit prices
  arm(DEF, { { auctionID = 1713, buyoutAmount = 40000, quantity = 2, itemLink = lk(9004, nameOf(9004, 104), 104) }, res(9004, 104, 70000, 1714) })
  eq(X.V.de.judged.unit, 20000); eq(X.V.de.judged.units[1], 20000, "units are unit prices")
  QF.snipe.target = nil
  -- not a steal at the live price: the strip shows the live numbers; a looser rule says it passes now, without arming
  arm(BEAR, { res(9002, 103, 21000, 1715), res(9002, 103, 30000, 1716) })
  eq(QF.snipe.status, "notdeal")
  ok(plain(strip().resale.__text):find("^Live price " .. m(21000, "price") .. " · resale " .. m(29900, "price")), plain(strip().resale.__text))
  ok(plain(strip().why.__text):find("^Next copy lists at " .. m(30000, "price") .. "%. Fair value "), plain(strip().why.__text))
  setBox(page().atMost, "100"); setBox(page().minProfit, "0")
  eq(X.V.de.judged.gate, nil, "passes the looser rule"); eq(status(), "Passes your new rule: Check now again.")
  eq(QF.snipe.target, nil, "not armed without a new answer"); eq(buyText(), "Check now first")
  setBox(page().atMost, "60"); setBox(page().minProfit, "1")
  eq(status(), "Not a steal at the live price\nIts next copy now lists at " .. m(30000, "price") .. ".", "tightened again: the reason back")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("explore_bought_lasts: out of Steals for every pass of the same snapshot; a new snapshot ends it and Buy; a purchase nothing logged", function()
  local t0 = W.time
  arm(DEF, { res(9004, 104, 20000, 1801) })
  local n = #QF.db.log
  click(page().buy)
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1801)
  eq(#QF.db.log, n + 1)
  local at = X.at
  W.time = W.time + 3 * 3600 + 1
  show()
  ok(X.at ~= at, "a whole pass of the same snapshot")
  eq(X.bought[DEF], true, "the bought listing stays out")
  for _, e in ipairs(X.L.steals) do ok(e.key ~= DEF, "not back in Steals") end
  -- a new snapshot: the bought set, Bought and Buy's state end with the old one
  local snap = QF.db.snap.F
  QF.db.snap.F = { t = snap.t + 60, n = snap.n, u = "", i = snap.i }
  QF.fire(QF.onScanDone); pump()
  eq(X.bought[DEF], nil); eq(X.V.bought, nil); eq(X.V.d, nil); eq(X.V.de, nil)
  local back = false
  for _, e in ipairs(X.L.steals) do back = back or e.key == DEF end
  ok(back, "listed in the new snapshot: a steal again")
  QF.db.snap.F = snap
  table.remove(QF.db.log, n + 1)
  QF.fire(QF.onLog, {}); QF.fire(QF.onScanDone)
  W.time = t0
  -- the purchase went through but nothing logged it (the cache was wiped): Bought, not "did not go through"
  arm(DEF, { res(9004, 104, 20000, 1802) })
  n = #QF.db.log
  click(page().buy)
  QF.auctionCache[1802] = nil
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1802)
  runTickers()
  eq(#QF.db.log, n, "nothing logged"); eq(X.V.failed, nil); eq(X.V.buying, nil)
  eq(status(), "Bought for " .. m(20000, "price") .. ".", "no Ledger claim")
  for _, e in ipairs(X.L.steals) do ok(e.key ~= DEF, "left Steals") end
  X.V.bought, X.bought = nil, {}
  -- buying one suffix of an item leaves its other suffixes in Steals
  fresh()
  local r = { e = "buy", t = NOW, name = nameOf(9024, 102), amt = 8000, key = "9024:b102", house = "F" }
  table.insert(QF.db.log, r); QF.fire(QF.onLog, r)
  local still = false
  for _, e in ipairs(X.L.steals) do still = still or e.key == "9024|of the Monkey" end
  table.remove(QF.db.log); X.bought = {}; X.V.bought = nil; QF.fire(QF.onLog, {}); QF.fairChanged()
  ok(still, "the Monkey stays a steal after buying the Agility")
  -- another auction bought or logged while Explore's Buy is pending: the steal is not marked bought
  arm(DEF, { res(9004, 104, 20000, 4501) })
  click(page().buy)
  ok(X.V.buying, "pending")
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 9999)
  eq(X.bought[DEF], nil, "another auction's purchase: the steal stays"); ok(X.V.buying ~= nil, "Explore's Buy still pending")
  r = { e = "buy", t = NOW, id = 9998, name = "x", amt = 5, key = "9001:b100", house = "F" }
  table.insert(QF.db.log, r); QF.fire(QF.onLog, r)
  eq(X.bought[DEF], nil, "another auction logged: the steal stays")
  table.remove(QF.db.log)
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 4501)
  eq(X.bought[DEF], true, "its own auction: bought")
  X.V.bought, X.bought = nil, {}
  QF.fire(QF.onLog, {}); QF.fairChanged()
  fresh()
end)

T("explore_check_again: a new Check now forgets the last answer; the listing gone, the strip is back to the scan's numbers", function()
  arm(BEAR, { res(9002, 103, 25000, 881), res(9002, 103, 66000, 882) })
  eq(QF.snipe.status, "target")
  ok(plain(strip().resale.__text):find("^Live price " .. m(25000, "price")), plain(strip().resale.__text))
  W.time = W.time + 1
  check()
  answer({})
  runTickers()
  eq(QF.snipe.status, "nolisting"); eq(status(), "Sold out: someone bought it")
  ok(plain(strip().resale.__text):find("^Resale "), "not the last answer's live price: " .. plain(strip().resale.__text))
  QF.snipe.target = nil
  fresh()
end)

T("explore_edges: the rule boxes' edges; the strip's words", function()
  fresh()
  -- the boxes' edges: a price exactly At most x fair and a gain exactly Min profit still count
  local x = entry("9005|0")
  local v0, g0 = x.v, x.gain
  x.v, x.gain = x.p * 2, x.p + 10000
  setBox(page().atMost, "50")
  local inLeft = false
  for _, y in ipairs(X.L.left) do inLeft = inLeft or y == x end
  x.v, x.gain = v0, g0
  setBox(page().atMost, "60")
  ok(inLeft, "at exactly 50% of fair and exactly 1g: counted")
  -- the strip: the meta line, fair value once, the class
  sel(DEF)
  eq(plain(strip().meta.__text), "Legs · Req. 50 · plate · good suffix")
  eq(plain(strip().why.__text), "Newest sale " .. m(68000, "price") .. ".", "the sale value: the newest sale, under the resale")
end)

T("explore_ideas_edges: 14 days; farmed flips; the cover share at 75%", function()
  fresh()
  local led, xb = QF.ledger, X.b
  local fine, err = pcall(function()
    local function flips(key, k, sellT, extra)
      local t = {}
      for i = 1, k do t[i] = { key = key, profit = 10000, sellT = sellT or NOW - DAY, house = "F", farmed = extra } end
      return t
    end
    X.b, X.mL, X.mS, X.held = { ["U.4.2.40"] = group() }, 1000, 500, {}
    QF.ledger = function() return { flips = flips("9024:b100", 1, NOW - 14.5 * DAY) } end
    setBox(page().atMost, "60")
    eq(X.L.flips, 0, "a flip 14.5 days ago is not counted")
    QF.ledger = function() return { flips = flips("9024:b100", 1, nil, true) } end
    setBox(page().atMost, "60")
    eq(X.L.flips, 0, "a farmed flip is not counted")
    -- the cover share: 3 of 4 evidence listings found is covered, 2 of 4 is not
    X.b = { ["U.4.2.30"] = group() }
    local fl = {}
    for _, k in ipairs({ "9001:b100", "9002:b103", "9014:b100", "9014:b103" }) do for _, f in ipairs(flips(k, 3)) do fl[#fl + 1] = f end end
    QF.ledger = function() return { flips = fl } end
    local s = plate()
    s.name, s.classes, s.qualities, s.minLevel, s.maxLevel, s.suffixes = "Leather", { 4, { class = 4, sub = 2 } }, { 2 }, 30, 39, {}
    s.ilvlMin = 42
    QF.db.searches = { s }
    setBox(page().atMost, "60")
    local function cover() for _, cd in ipairs(X.L.cards) do if cd.key == "U.4.2.30" then return cd.cover end end end
    ok(cover() and math.abs(cover().share - 0.75) < 1e-9, "3 of 4: covered")
    s.ilvlMin = 43
    setBox(page().atMost, "60")
    eq(cover(), nil, "2 of 4: not covered")
  end)
  QF.ledger, X.b = led, xb
  QF.db.searches = { plate() }
  if not fine then error(err, 0) end
  fresh()
end)

T("explore_v31_steal: a similar item's sale makes a steal and caps V, not R; a suffix-less key only by its own sale", function()
  local sales0, t = QF.db.sales.F, {}
  for k, v in pairs(sales0) do t[k] = v end
  W.items[9027] = { name = "Wolfstalker Breeches", class = 4, sub = 2, inv = 7, req = 43, ilvl = 48, vendor = 1500 }
  W.items[9028] = { name = "Stormforged Cleaver", class = 2, sub = 1, inv = 17, req = 55, ilvl = 60, vendor = 6000 }
  QF.setItem(9027, { class = 4, sub = 2, inv = 7, q = 2, req = 43, ilvl = 48, vendor = 1500 })
  QF.setItem(9028, { class = 2, sub = 1, inv = 17, q = 3, req = 55, ilvl = 60, vendor = 6000 })
  t["9024"], t["9019"] = nil, nil -- their own sales gone; the same suffix (or none) sold on a similar item
  t["9027"], t["9028"] = sales({ { 1, 35000, 100, 2 } }), sales({ { 1, 30000, nil, 1 } })
  QF.db.sales.F = t
  local fine, err = pcall(function()
    QF.fairChanged(); fresh()
    local e = entry("9024|of the Monkey")
    eq(e.gate, nil, "the Monkey sold on similar legs: a steal")
    eq(e.rTerm, "fair", "that sale sets no cap on R (0.4.1): fair, which draws on it"); eq(e.r, e.v); ok(e.r > 35000)
    eq(e.x.V, 35000, "V: min(R, the newest qualifying sale), similar items' too"); eq(e.x.newestSim, true)
    eq(QF.resaleWords(e.x, e.rTerm, e.rIn), "newest sale " .. m(35000, "price") .. " (similar items)")
    local z = entry("9019|0").x
    ok(z.V and z.V > 30000, "a suffix-less key: its own sales only (your flips), never the similar cleaver's 3g: " .. tostring(z.V))
    QF.setItem(9024, { q = 3 }); QF.setItem(9027, { q = 3 }) -- the same at Rare: a similar Rare's sale of the suffix
    QF.fairChanged(); X.stale = true; fresh()
    local r = entry("9024|of the Monkey")
    eq(r.q, 3); eq(r.gate, nil, "a Rare with a suffix: the similar item's sale counts"); eq(r.x.newestSim, true)
  end)
  QF.setItem(9024, { q = 2 })
  QF.db.sales.F = sales0
  QF.db.items[9027], QF.db.items[9028], W.items[9027], W.items[9028] = nil, nil, nil, nil
  QF.loadItems(); QF.fairChanged(); X.stale = true; fresh()
  if not fine then error(err, 0) end
  eq(entry("9024|of the Monkey").gate, nil); eq(entry("9019|0").gate, nil, "back by its own sale")
end)

T("explore_right_and_shift_click: right-click opens the steal in Price check, Shift fills Blizzard's box; both send nothing and keep the selection (280, 281)", function()
  fresh()
  steals()
  sel(DEF)
  local r, s0 = rowOf(BEAR), sent()
  eq(table.concat(r.__clicks, ","), "LeftButtonUp,RightButtonUp")
  onClick(r, "RightButton")
  local P = QF.ui.pages.price.P
  eq(QF.ui.pages.price.__shown, true, "the Price check tab"); eq(P.item.id, 9002); eq(P.item.sfx, "of the Bear", "the steal's suffix")
  eq(sent(), s0, "right-click sends nothing"); eq(X.V.sel.steals, DEF, "nor selects the row")
  click(tab("Explore")); pump()
  r = rowOf(BEAR)
  W.shift = true
  onClick(r)
  W.shift = false
  eq(lastCall("GameTooltip:SetText").args[1], "Open Blizzard's Buy tab first", "Blizzard's AH UI not loaded")
  eq(sent(), s0, "Shift sends nothing"); eq(X.V.sel.steals, DEF, "nor runs the left click")
  eq(QF.ui.pages.explore.__shown, true)
  onClick(r)
  eq(X.V.sel.steals, BEAR, "a plain click selects it")
end)

T("explore_v31_gateof: an entry passing the box-free gates is judged again with the boxes, no error; e.v stays fair value", function()
  fresh()
  local e = entry(DEF)
  eq(e.gate0, nil); local v = e.v
  setBox(page().atMost, "10")
  eq(e.gate, "price"); eq(e.v, v, "fair value, not the sale value")
  setBox(page().minProfit, "9")
  eq(e.gate, "price", "the first failing gate")
  setBox(page().atMost, "60")
  eq(e.gate, "profit")
  setBox(page().minProfit, "1")
  eq(e.gate, nil)
end)

T("explore_v31_near: fewest gates, then profit, then key; 3 at most; a no-V entry under Min profit left out; line 2 cut with its hover", function()
  fresh()
  local real = X.entries
  local function e(key, p, profit, V, x)
    x.p, x.r, x.V, x.base, x.profit, x.ready, x.fresh = p, 50000, V, V or 50000, V and profit or nil, true, true
    x.rEv, x.cls, x.q, x.s0, x.s1 = "Some", "good", 2, x.s0 or { known = true }, {}
    return { key = key, id = 9001, sfx = "of the Bear", name = "of the Bear", p = p, v = 60000, gain = 55000, r = 50000, V = V,
      profit = profit, x = x, q = 2, n = 3 }
  end
  local ok2, err = pcall(function()
    X.entries = {
      e("a", 10000, 30000, 49900, { copies = 3 }), e("b", 10000, 35000, 49900, { copies = 3 }),
      e("c", 10000, 30000, 49900, { copies = 3 }), e("aa", 10000, 30000, nil, {}), -- no sale: evidence, a deal at R
      e("d", 10000, 90000, 49900, { copies = 3, s0 = { known = true, ratio = 2 } }), -- two gates
      e("e", 10000, 5000, nil, {}) } -- no sale, under Min profit at R: not a candidate
    setBox(page().atMost, "60")
    local n = X.L.near
    eq(#X.L.steals, 0); eq(#n, 3, "3 at most")
    eq(n[1].key .. "," .. n[2].key .. "," .. n[3].key, "b,a,aa", "one gate first; then profit; then key")
    eq(X.entries[6].fails, nil, "the no-V entry under Min profit at R is no candidate")
    -- one candidate failing 7 gates: line 2 is cut, its hover holds the whole words
    X.entries = { e("z", 40000, 7000, 49900, { copies = 3, s0 = { known = true, ratio = 2, growth = 2 }, slide0 = 0.5, yoursBad = true }) }
    X.entries[1].v = 100000 -- under fair value with the boxes: left out, so judged for the card
    setBox(page().atMost, "61")
    eq(page().card.near[1].__shown, true)
    local r = page().card.near[1]
    local real, got, s0 = QF.showPrice, nil, sent() -- 280: a near miss's right-click opens its item in Price check
    QF.showPrice = function(x) got = x end
    onClick(r, "RightButton")
    QF.showPrice = real
    eq(got and (got.key .. "|" .. got.sfx .. "|" .. got.name), "9001|of the Bear|" .. plain(r.l1.__text):match("^(.-) · "), "its item")
    eq(sent(), s0, "sends nothing"); eq(table.concat(r.__clicks, ","), "LeftButtonUp,RightButtonUp")
    local full = "over your At most, under your Min profit, too many copies, flooded, supply growing, prices sliding, yours did not sell"
    eq(r.tipText, full)
    ok(plain(r.l2.__text) ~= full and plain(r.l2.__text):find("%.%.%.$"), "cut: " .. plain(r.l2.__text))
    -- two gates with one word (no sale, too few days of supply history) say it once
    X.entries = { e("k", 10000, 30000, nil, { s0 = { known = false } }) }
    setBox(page().atMost, "60")
    eq(table.concat(X.entries[1].fails, "+"), "evidence+known")
    eq(page().card.near[1].tipText, "too little data", "one word once")
    -- Explore asks for Some evidence, not Solid: a Some resale with a sale under it is a steal
    X.entries = { e("s", 10000, 30000, 49900, {}) }
    setBox(page().atMost, "60")
    eq(X.entries[1].x.rEv, "Some"); eq(#X.L.steals, 1, "Some evidence is enough in Explore")
  end)
  X.entries = real
  setBox(page().atMost, "60")
  if not ok2 then error(err, 0) end
end)

T("explore_waits_market: no pass until QF.onMarket; QF.sfc comes from Data's job with Explore never opened", function()
  click(tab("Snipe"))
  QF.sup.F, QF.sfc.F = nil, nil
  QF.fire(QF.onScanDone) -- Data's keys job, then its market phases; the Explore tab is not shown
  pump()
  eq(QF.jobRunning(), false); eq(QF.sfc.F and QF.sfc.F.t, QF.db.snap.F.t, "the classes from Data's job")
  eq(QF.sup.F and QF.sup.F.t, QF.db.snap.F.t, "the supply memo too")
  local ready = QF.marketReady
  QF.marketReady = function() return false end
  X.stale = true
  local fine, err = pcall(function()
    click(tab("Explore")); pump()
    ok(X.state ~= "running" or X.done == 0, "no unit while the market is not ready")
    eq(page().card.title.__text, "Reading your last scan")
  end)
  QF.marketReady = ready
  if not fine then error(err, 0) end
  QF.fire(QF.onMarket)
  pump()
  eq(X.state, "done", "the pass ran after QF.onMarket")
  steals()
end)

T("explore_v31_ideas_pass: a whole pass's group counts: L, S, mST, steals and raw bargains as deals, s7, flL, d1, good suffixes", function()
  local sales0, t, snap9019 = QF.db.sales.F, {}, QF.db.snap.F.i["9019"]
  for k, v in pairs(sales0) do t[k] = v end
  t["9026"] = sales({ { 1, 6000, 100 }, { 1, 9000, 100 } }) -- under half the Monkey boots' view: bargains, not outs
  t["9025"] = sales({ { 1, 5000, 100 } }) -- the gloves' Monkey: one other copy listed, so never a bargain
  t["9019"] = sales({ { 1, 40000 }, { 10, 39000 }, { 10, 38000 } }) -- the axe: 1 sale in 7 days, 3 in 14
  local parts = Core.snapDecode(snap9019)
  local top = parts["0"][#parts["0"]]
  for _ = 1, 4 do table.insert(parts["0"], top) end -- 6 copies of the Rare axe
  QF.db.sales.F, QF.db.snap.F.i["9019"] = t, Core.snapEncode(parts)
  local real, got = Core.ideaBars, {}
  Core.ideaBars = function(b, mST, need) got[b.key] = { b = b, mST = mST }; return real(b, mST, need) end
  local fine, err = pcall(function()
    QF.fairChanged(); X.stale = true; fresh()
    local sumL, sumS = 0, 0
    for _, g in pairs(got) do sumL, sumS = sumL + g.b.L, sumS + g.b.S end
    eq(X.mL, sumL); eq(X.mS, sumS)
    for k, g in pairs(got) do eq(g.mST, sumS / sumL, k .. ": the market's sales per listing, over every group") end
    local lea = got["U.4.2.40"].b
    eq(lea.L, 23, "good suffixes only: 9024 Monkey 2, 9025 Bear 8 and Monkey 1, 9026 Monkey 12 (Agility is average)")
    eq(lea.S, 1, "one distinct seen sale; the cheap ones are not outs")
    eq(lea.flL, 12, "the flooded boots only, not the gloves at 1.3x with 9 listed")
    ok(lea.ratio1 ~= nil and lea.growth1 ~= nil, "the d1 trend")
    local deals = {}
    for _, d in ipairs(lea.deals) do deals[#deals + 1] = (d.d - X.d0) .. "/" .. d.profit end
    table.sort(deals)
    local p = entry("9024|of the Monkey").profit
    eq(table.concat(deals, " "), table.concat({ "-1/10000", "-1/13000", "0/" .. p }, " "),
      "the steal now; the boots' bargains at 9g 50s floor less the cut (13000, and 10000 exactly); none from the gloves' lone copy")
    for _, o in ipairs(QF.itemKeys(9026)["of the Monkey"].outs or {}) do ok(o.ask ~= 6000 and o.ask ~= 9000, "rule 157 keeps them out of outs") end
    eq(got["U.4.2.30"].b.L, 7, "the tunic's and belt's Agility (average) stay out of the Uncommon group")
    local axe
    for _, g in pairs(got) do if g.b.items["9019"] then axe = g.b end end
    eq(axe.crowdL, 6, "6 copies > twice 1 sale in 7 days: crowded (3 sales in 14 days would not be)")
  end)
  Core.ideaBars, QF.db.sales.F, QF.db.snap.F.i["9019"] = real, sales0, snap9019
  QF.fairChanged(); X.stale = true; fresh()
  if not fine then error(err, 0) end
end)

T("explore_v31_gates: each gate's long words from x, the worse of d0 and d1; evidence and known count as one", function()
  local ex = { maxPct = 0.6, minProfit = 10000, src = "explore" }
  local function long(g, x) return QF.gateWords(g, x, ex, "long") end
  eq(long("flooded", { s0 = { ratio = 1.3 }, s1 = { ratio = 1.6 } }), "flooded, 1.6x usual supply")
  eq(long("growing", { s0 = { growth = 1.9 }, s1 = { growth = 1.5 } }), "supply growing, 1.9x in 2 days")
  eq(long("sliding", { slide0 = 0.95, slide1 = 0.80 }), "prices sliding, 20% under usual")
  -- a named suffix's market gates are measured over all suffixes; no suffix, and goods (cls nil), say no scope (V043 G)
  for cls, tail in pairs({ good = " (all suffixes)", none = "" }) do
    eq(long("flooded", { cls = cls, s0 = { ratio = 1.3 } }), "flooded, 1.3x usual supply" .. tail, cls)
    eq(long("growing", { cls = cls, s0 = { growth = 1.9 } }), "supply growing, 1.9x in 2 days" .. tail, cls)
    eq(long("sliding", { cls = cls, slide0 = 0.80 }), "prices sliding, 20% under usual" .. tail, cls)
    eq(long("known", { cls = cls, fresh = true }), "too few days of supply history" .. tail, cls)
  end
  eq(long("known", { cls = "good", fresh = false }), "no scan in the last 3 days", "no scan: no scope")
  eq(long("evidence", { fresh = true }), "no resale value")
  eq(long("evidence", { fresh = true, r = 1, rEv = "Thin" }), "the resale rests on thin data")
  eq(long("evidence", { fresh = true, r = 1, rEv = "Some", cls = "good" }),
    "no sale of this item + suffix, or of this suffix on similar items, in 14 days")
  eq(long("evidence", { fresh = true, r = 1, rEv = "Some", cls = "none" }), "no sale of this item in 14 days")
  eq(long("known", { fresh = false }), "no scan in the last 3 days"); eq(long("known", { fresh = true }), "too few days of supply history")
  eq(long("listed", { copies = 3, copyCap = 2, cls = "good" }), "too many copies listed: 3 (at most 2)", "this item + suffix only")
  eq(long("listed", { copies = 27, copyCap = 30, cls = "none" }), "too many copies listed: 27 (at most 19)", "20 copies fail")
  eq(long("listed", { copies = 3 }), "too many copies listed: 3 (at most 2)", "no cap: 2")
  eq(QF.gateWords("listed", {}, {}, "word"), "too many copies")
  eq(long("price", { p = 53, base = 100 }), "53% of resale, over your At most 60%")
  eq(QF.gateWords("price", { p = 53, base = 100 }, { maxPct = 0.5 }, "long"), "53% of resale, over your 50% limit")
  eq(QF.gateWords("price", { p = 120, base = 100 }, { maxPct = 0 }, "word"), "above resale", "At most 0: resale itself is the limit")
  eq(QF.gateWords("price", { p = 120, base = 100 }, { maxPct = 0 }, "long"), "120% of resale: above resale")
  -- the left-out link counts evidence and known under one word
  fresh()
  local real = X.entries
  local function e(key, V, s0)
    local x = { p = 10000, r = 50000, V = V, base = V or 50000, profit = V and 30000, ready = true, fresh = true, rEv = "Some",
      cls = "good", q = 2, s0 = s0, s1 = {} }
    return { key = key, id = 9001, sfx = "of the Bear", name = "of the Bear", p = 10000, v = 60000, gain = 55000, r = 50000, V = V,
      profit = 30000, x = x, q = 2, n = 1 }
  end
  local fine, err = pcall(function()
    X.entries = { e("ev", nil, { known = true }), e("kn", 49900, { known = false }) }
    setBox(page().atMost, "60")
    eq(X.entries[1].gate, "evidence"); eq(X.entries[2].gate, "known")
    eq(tipOf(page().leftLink), "Left out: 2 of 2 underpriced listings: 2 with too little data. Sends nothing.")
    local li = e("li", 49900, { known = true })
    li.x.copies = 3
    X.entries = { e("ev", nil, { known = true }), li }
    setBox(page().atMost, "60")
    eq(li.gate, "listed")
    eq(tipOf(page().leftLink), "Left out: 2 of 2 underpriced listings: 1 with too little data, 1 with too many copies listed. "
      .. "Sends nothing.")
  end)
  X.entries = real
  setBox(page().atMost, "60")
  if not fine then error(err, 0) end
end)

T("explore frames are made once: refreshes, sections, the link and the boxes create nothing", function()
  fresh()
  local function made()
    local n = 0
    for name, k in pairs(tally) do if name == "CreateFrame" or name:find(":Create") and name ~= "ItemLocation:CreateFromBagAndSlot" then n = n + k end end
    return n
  end
  local n0 = made()
  ideas(); steals()
  click(page().leftLink); click(page().leftLink)
  setBox(page().atMost, "50"); setBox(page().atMost, "60")
  fresh()
  eq(made(), n0, "no CreateFrame, font string or texture after the build")
end)

T("searchkey_real_data (282): every real browse key built again from the stored (else the client's) item level and the learned suffix id; unbuildable: gear the Sell tab's way, goods nothing", function()
  local keys = dofile(root .. "/tests/fixtures/real_keys.lua")
  local keepItems, keepSfx = {}, {}
  for id, n in pairs(QF.db.sfxId) do keepSfx[id] = n end
  QF.db.sfxId = {} -- the real file's: one id per name (49 of each)
  for _, r in ipairs(keys) do
    keepItems[r[1]] = W.items[r[1]]
    W.items[r[1]] = { class = r[2], sub = 0, ilvl = r[3] }
    if r[4] > 0 then QF.db.sfxId[r[4]] = r[5] end
  end
  local fine, err = pcall(function()
    for _, r in ipairs(keys) do
      local id, cls, ilvl, sx, name, want = unpack(r)
      local gear = cls == 2 or cls == 4
      local k, sell = QF.searchKey(id, name, ilvl)
      eq(keyStr(k), want, "built again"); eq(sell, nil, want .. ": SendSearchQuery")
      eq(QF.everyListing(k), not gear, want .. ": every listing of it only when it never has a suffix")
      eq(keyStr((QF.searchKey(id, name, nil))), want, want .. ": none stored: the client's item level")
      for _, client in ipairs({ "cold", "0" }) do -- the client has not loaded it yet, or gives an item level of 0
        if client == "cold" then W.items[id].cold = true else W.items[id].ilvl = 0 end
        for _, lv in ipairs({ -1, 0 }) do -- no item level (nil), an item level of 0: none known
          k, sell = QF.searchKey(id, name, lv >= 0 and lv or nil)
          if gear then
            eq(keyStr(k), id .. ":0:0:0", want .. ": no item level, the cleared key"); eq(sell, true, want .. ": the Sell tab's way")
            eq(QF.everyListing(k), true)
          else
            eq(k, nil, want .. ": goods with no item level known: nothing to ask (id:0:0:0 answers no listing)")
          end
        end
        W.items[id].cold, W.items[id].ilvl = nil, ilvl
      end
      if gear then eq(QF.everyListing({ itemID = id, itemLevel = 0, itemSuffix = 14332, battlePetSpeciesID = 0 }), false, "a suffix: one variant") end
      if sx > 0 then
        QF.db.sfxId[sx] = nil
        k, sell = QF.searchKey(id, name, ilvl)
        eq(keyStr(k), id .. ":0:0:0", want .. ": suffix id not learned"); eq(sell, true)
        eq(keyStr((QF.searchKey(id, nil, ilvl))), id .. ":0:0:0", want .. ": any suffix")
        QF.db.sfxId[sx] = name
      else
        eq(keyStr((QF.searchKey(id, nil, ilvl))), gear and (id .. ":0:0:0") or want, want .. ": any suffix (goods have none)")
      end
    end
  end)
  for _, r in ipairs(keys) do W.items[r[1]] = keepItems[r[1]] end
  QF.db.sfxId = keepSfx
  if not fine then error(err, 0) end
end)

T("explore_onitem_pairs_exact_key (282): another key of the same item never answers Check now; its own key does", function()
  QF.db.sfxId[104] = "of the Defender"
  fresh(); sel(DEF); W.time = W.time + 1; check()
  eq(keyStr(QF.snipe.itemKey), "9004:55:104:0")
  W.search = { res(9004, 104, 20000, 3101) }
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9004, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }) -- Sell's or Blizzard's search
  W.search = {}
  eq(QF.snipe.status, "opening", "still waiting on its own key"); ok(QF.snipe.itemKey ~= nil, "the wait kept")
  answer({ res(9004, 104, 20000, 3102) })
  eq(QF.snipe.status, "target"); eq(QF.snipe.target and QF.snipe.target.auctionID, 3102)
  QF.snipe.target = nil
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("explore_status_lookup (283): Snipe opened another row, or no target left: the buy-flow words again", function()
  local LOOK = "Check now looks it up: 1 search.\nAt Ready to buy, press Buy (1 purchase)."
  QF.db.sfxId[104] = "of the Defender"
  arm(DEF, { res(9004, 104, 20000, 3201) })
  eq(status(), "Ready to buy")
  QF.snipe.target = nil -- status stays "target"
  sel(DEF)
  eq(status(), LOOK, "target status, no target")
  arm(DEF, { res(9004, 104, 20000, 3202) })
  local k = { itemID = 9001, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
  local d = { row = { itemKey = k, key = Core.itemKeyString(k), min = 30000 }, sell = true, key = "9001", name = "Nightscape Tunic", quality = 2,
    search = { name = "Scan deals", vendor = false, minProfit = 0, maxPct = 0.6 } }
  W.time = W.time + 1
  within("click", nil, QF.openDeal, d)
  sel(DEF)
  eq(status(), LOOK, "Snipe opened another row")
  answer({})
  QF.snipe.target = nil
end)

T("audit: no rule 1/2 violation, AuctionHouseFrame untouched, only allowed globals, every C_ function original", function()
  eq(#violations, 0, table.concat(violations, "; "))
  for _, c in ipairs(calls) do ok(not c.name:find("^AuctionHouseFrame"), "called " .. c.name) end
  local allowed = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true, QuickFlips_Next = true,
    BINDING_HEADER_QUICKFLIPS = true, BINDING_NAME_QUICKFLIPS_NEXT = true }
  for _, k in ipairs(writes) do ok(allowed[k], "wrote global " .. k) end
  for nsName in pairs(API) do
    for k, fn in pairs(G[nsName]) do eq(fn, API_FNS[nsName .. "." .. k], nsName .. "." .. k .. " is the original") end
  end
end)

print(("glue_explore_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
