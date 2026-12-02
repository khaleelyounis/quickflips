-- Explore tab test (Lua 5.1), from the repo root: lua5.1 tests/glue_explore_test.lua
-- Loads every file listed in QuickFlips.toc into one mock WoW (the world of glue_sell_test.lua: every mock API and
-- frame-method call recorded, a query outside a press or with the AH closed or busy is a violation), fills a small
-- snapshot of the Explore mockup's items and drives the Explore tab (docs/V2_PHASE5_SPEC.md 16.2): the job, its slices
-- and invalidation, every view, the filters and Like, Snipe it, Save as search, Search in Snipe, the states, the login
-- summary's stale line and the caps. Exit code 1 on any failure.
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
local W = { time = 1796058800, subNames = {}, rows = {}, money = 10 ^ 9, ready = true, map = 1456, items = {}, bags = {}, search = {}, owned = {},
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
  if name == "SendSearchQuery" then fits = arg.itemID == it.id and (arg.itemSuffix or 0) == 0 and (arg.itemLevel or 0) == 0
  elseif name == "SendBrowseQuery" then
    local req = it.id and W_items[it.id] and W_items[it.id].req
    fits = req ~= nil and arg.minLevel <= req and arg.maxLevel >= req
  end
  if fits then autoAt, autos = arrivals, autos + 1 end
  return fits
end
local function query(name)
  return function(arg)
    pressQueries = pressQueries + 1
    local auto = (name == "SendBrowseQuery" or name == "SendSearchQuery") and autoFits(name, arg)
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
    GetNumItemSearchResults = function() return #W.search end,
    GetItemSearchResultInfo = function(_, i) return W.search[i] end,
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


-- data: the Explore mockup's leather chests and plate legs, a sword, an item whose suffix isn't learned, a pet --------
local NOW = W.time
local TODAY = math.floor(NOW / 86400)
local SCAN_T = NOW - 2100 -- the scan 35 min ago
local function lk(id, name, bonus) return "|cnIQ2:|Hitem:" .. id .. "::::::::::::" .. (bonus and ("1:" .. bonus) or "") .. "|h[" .. name .. "]|h|r" end
-- id = { name, class, sub, inv, q, req, ilvl, vendor }
local ITEMS = {
  [9001] = { "Nightscape Tunic", 4, 2, 5, 2, 36, 41, 10000 },
  [9002] = { "Guardian Armor", 4, 2, 20, 2, 37, 42, 10000 }, -- a robe: a chest
  [9003] = { "Templar Legplates", 4, 4, 7, 2, 52, 57, 12000 },
  [9004] = { "Lofty Legguards", 4, 4, 7, 2, 50, 55, 12670 },
  [9005] = { "Ravager's Greatsword", 2, 8, 17, 2, 37, 42, 9000 },
  [9006] = { "Unnamed Boots", 4, 4, 8, 2, 50, 55, 5000 },
  [9007] = { "Shadowhide Vest", 4, 2, 5, 2, 38, 43, 10000 }, -- sales only
  [9009] = { "Brutal Claymore", 2, 8, 17, 2, 46, 51, 9000 }, -- sales only
  [9011] = { "Recipe: Fine Tunic", 9, 3, 0, 2, nil, nil, 2000 }, -- sales only
  [9012] = { "Ringmail Vest", 4, 3, 5, 2, 30, 35, 6000 }, -- its Owl priced on 9013's alone: Thin, no entry
  [9013] = { "Chain Hauberk", 4, 3, 5, 2, 31, 36, 6000 },
}
local SFX = { [100] = "of the Monkey", [101] = "of the Monkey", [102] = "of Agility", [103] = "of the Bear", [104] = "of the Defender",
  [105] = "of the Whale", [106] = "of the Owl" }
local LISTED = { -- id, bonus (nil: no suffix), unit buyouts
  { 9001, 100, { 19500, 79000, 85000, 90000 } }, { 9001, 101, { 30000 } }, { 9001, 102, { 24000, 60000, 62000 } },
  { 9002, 103, { 21000, 66000, 70000 } }, { 9003, 100, { 15000, 60000, 62000 } }, { 9004, 104, { 20000, 70000, 72000 } },
  { 9005, nil, { 10000, 50000, 52000 } }, { 9006, 999, { 1000, 40000 } },
  { 9012, 106, { 10000 } }, { 9013, 106, { 40000, 42000, 44000 } },
}
for id, t in pairs(ITEMS) do
  W.items[id] = { name = t[1], class = t[2], sub = t[3], inv = t[4], req = t[6], ilvl = t[7], vendor = t[8] }
end
W.items[82800] = { name = "Pet Cage", class = 17, sub = 0 }
W.subNames = { ["4.2"] = "Leather", ["4.4"] = "Plate", ["2.8"] = "Two-Handed Swords" }
local function nameOf(id, bonus) return ITEMS[id][1] .. (bonus and SFX[bonus] and (" " .. SFX[bonus]) or "") end
local ROWS = {}
for _, l in ipairs(LISTED) do
  for _, p in ipairs(l[3]) do ROWS[#ROWS + 1] = { id = l[1], name = nameOf(l[1], l[2]), link = lk(l[1], nameOf(l[1], l[2]), l[2]), buyout = p } end
end
ROWS[#ROWS + 1] = { id = 82800, name = "Pet", buyout = 100, q = 3, link = "|cff0070dd|Hbattlepet:1234:25:3:1200:300:300:0000000000000000|h[Pet]|h|r" }
local SEARCH_KEYS = { "name", "text", "classes", "qualities", "minLevel", "maxLevel", "ilvlMin", "ilvlMax", "maxPct", "minProfit",
  "suffixes", "uncollected", "vendor", "sound", "rotate", "minEv", "sim" }
local function plate()
  return { name = "Plate", text = "", classes = { 4, { class = 4, sub = 4 } }, qualities = { 2, 3, 4 }, minLevel = 45, maxLevel = 60,
    ilvlMin = 0, ilvlMax = 0, maxPct = 0.7, minProfit = 10000, suffixes = { "of the Champion", "of the Defender", "of the Knight",
    "of the Physician" }, uncollected = false, vendor = true, sound = true, rotate = true, minEv = "Some", sim = 3 }
end
local POST = { e = "post", t = NOW - 3 * 3600, key = "9004:b104", link = lk(9004, nameOf(9004, 104), 104), name = nameOf(9004, 104),
  amt = 72000, qty = 1, dur = 3, house = "F", id = 70001 }
local SALES = {
  ["9007"] = (TODAY - 2) .. ":40000:b105," .. (TODAY - 1) .. ":42000:b105," .. TODAY .. ":41000:b105," .. TODAY .. ":43000:b105",
  ["9009"] = TODAY .. ":50000", ["9011"] = (TODAY - 1) .. ":3000," .. TODAY .. ":3200",
}

local ns = {}
G.QuickFlipsDB = { log = { POST }, searches = { plate() }, sfxBonus = { ["of the Whale"] = { b105 = TODAY } } }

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
local function slash(msg) within("slash", nil, G.SlashCmdList.QUICKFLIPS, msg) end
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
local QUERIES = { "SendBrowseQuery", "SendSearchQuery", "RequestMoreBrowseResults", "ReplicateItems", "QueryOwnedAuctions",
  "PlaceBid", "PostItem", "ConfirmPostItem", "CancelAuction" }
local function sent()
  local n = 0
  for _, q in ipairs(QUERIES) do n = n + count("C_AuctionHouse." .. q) end
  return n
end
local function m(c, mode) return plain(QF.money(c, mode or "table")) end
local function entry(key) for _, e in ipairs(X.entries) do if e.key == key then return e end end end
local function tipOf(f) -- the tooltip lines a hover shows
  local from = #calls
  within("hover", f, f.__scripts.OnEnter, f)
  local t = {}
  for i = from + 1, #calls do
    local c = calls[i]
    if c.name == "GameTooltip:SetText" or c.name == "GameTooltip:AddLine" then t[#t + 1] = plain(c.args[1]) end
  end
  return table.concat(t, " | ")
end
local function shownRows(tbl)
  local t = {}
  if not M.IsVisible(tbl) then return t end
  for _, r in ipairs(tbl.rows) do if r.__shown and r.item then t[#t + 1] = r end end
  return t
end
local function fairCalls(fn) -- QF.fair calls made by fn
  local real, n = QF.fair, 0
  QF.fair = function(...) n = n + 1; return real(...) end
  fn()
  QF.fair = real
  return n
end
local function selectView(i) click(page().views.parts[i]) end
local function pickValue(btn, text) -- a filter button, then the pick list row with that text
  click(btn)
  local pk = page().pick
  for _ = 1, 40 do
    for _, r in ipairs(pk.rows) do
      if r.__shown and r.item and r.item.text == text then click(r); return true end
    end
    within("wheel", pk, pk.__scripts.OnMouseWheel, pk, -1) -- the wheel scrolls it
  end
  pk:Hide()
  error("no pick row " .. text)
end
local function setBox(box, text) box.__text = text; within("click", box, box.__scripts.OnEditFocusLost, box) end
local function snapshot() -- the entries as plain values, to compare passes
  local t = {}
  for _, e in ipairs(X.entries) do t[#t + 1] = e.key .. "=" .. e.v .. "/" .. e.ev .. "/" .. e.p .. "/" .. e.n .. "/" .. e.gain end
  table.sort(t)
  return table.concat(t, ";")
end
local function answer(results) -- an item search answer for the key Snipe is waiting on
  W.search = results
  fire("ITEM_SEARCH_RESULTS_UPDATED", QF.snipe.itemKey or lastCall("C_AuctionHouse.SendSearchQuery").args[1])
  W.search = {}
  pump()
  QF.db.live.F = {} -- Sell records every answer into db.live: the next test starts from the scan alone
  QF.fairChanged()
end
local function res(id, bonus, price, aid) return { auctionID = aid or price, buyoutAmount = price, quantity = 1, itemLink = lk(id, nameOf(id, bonus), bonus) } end

-- login, the AH opened, the Explore tab before any scan, then one scan 35 min ago ----------------------------------
fire("ADDON_LOADED", "QuickFlips")
pump()
local OPT0 = { QF.db.opt.defaultMaxPct, QF.db.opt.defaultMinProfit }
QF.db.opt.defaultMaxPct, QF.db.opt.defaultMinProfit = 0.65, 25000 -- read when the page is built; set back in fresh_install_explore
fire("AUCTION_HOUSE_SHOW")
QF.db.sales.F = SALES
for id in pairs(SALES) do
  local t = ITEMS[tonumber(id)]
  QF.setItem(tonumber(id), { class = t[2], sub = t[3], inv = t[4], q = t[5], req = t[6], ilvl = t[7], vendor = t[8] })
end

T("fresh_install_explore: the Explore tab opens on the no-scan card; nothing sent; a scan fills it with ideas", function()
  local s0 = sent()
  click(tab("Explore")); pump()
  eq(page().__shown, true, "the Explore page")
  eq(page().card.__shown, true, "the card")
  eq(page().card.title.__text, "Explore needs a scan")
  eq(page().card.body.__text, "QuickFlips finds flips in a full scan of the Auction House, and you haven't scanned yet. Scan now: about a "
    .. "minute, and it can run once every 15 minutes.")
  eq(plain(page().explainer.__text), "No scan yet: Explore lists the flips in your last full scan.")
  eq(page().views.__shown, false, "rows 94-156 hidden"); eq(sent(), s0, "nothing sent")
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
  eq(#X.entries > 0, true, "entries")
  eq(page().card.__shown, false, "no card")
  eq(page().atMost.__text, "65", "At most starts at /qf opt defaultMaxPct")
  eq(page().minProfit.__text, "2", "Min profit at defaultMinProfit, rounded down to whole gold")
  -- the filter uses that 2g too, not 2g 50s: an idea making 2g 25s is listed
  local e, p0 = entry("9001|of Agility"), entry("9001|of Agility").p
  e.p = e.gain - 22500
  setBox(page().atMost, "65"); selectView(2)
  local listed = false
  for _, r in ipairs(shownRows(page().under)) do listed = listed or r.item == e end
  eq(listed, true, "a 2g 25s idea passes the default Min profit")
  e.p = p0; setBox(page().atMost, "65"); selectView(1)
  QF.db.opt.defaultMaxPct, QF.db.opt.defaultMinProfit = OPT0[1], OPT0[2]
  setBox(page().atMost, "60"); setBox(page().minProfit, "1")
end)

-- no item data for 9008 (a snapshot key db.items lacks)
QF.db.snap.F.i["9008"] = Core.snapEncode({ ["0"] = { 5000 * 4 + 3 } })

T("explore_entries: one entry per item + suffix name over every part, others only, Some+ at or under fair; the skips counted", function()
  X.stale = true; show()
  local keys = {}
  for _, e in ipairs(X.entries) do keys[#keys + 1] = e.key end
  table.sort(keys)
  eq(table.concat(keys, ","), "9001|of Agility,9001|of the Monkey,9002|of the Bear,9003|of the Monkey,9004|of the Defender,9005|0")
  local e = entry("9001|of the Monkey")
  eq(e.n, 5, "both parts of the name"); eq(e.p, 19500); eq(e.p2, 30000, "from part B"); eq(e.p3, 79000); eq(e.p4, 85000)
  eq(e.parts.b100 and e.parts.b101 and true, true, "parts A and B"); eq(e.sfx, "of the Monkey"); eq(e.mine, 0)
  local fx = QF.factsFor(9001, nil, nil, true); fx.sfx = "of the Monkey"
  local f = QF.fair("9001", 9001, QF.ctx(), 19500, fx)
  eq(e.v, f.v, "QF.fair at its cheapest listing"); eq(e.ev, f.ev); eq(e.v, 82000)
  eq(e.gain, Core.profit(0, e.v, { cut = 0.05, deposit = 2000, str = f.st and f.st.str }), "gain = Core.profit(0, v, o)")
  eq(e.dep, 2000, "the 8 h deposit")
  local g = Core.priceGap(e, 0.05, 0)
  eq(g.k, 2, "k 2: 30,000 then 79,000"); eq(g.next, 79000); eq(g.buy, 49500)
  local d = entry("9004|of the Defender")
  eq(d.mine, 1, "your post up at the scan"); eq(d.n, 2, "others only")
  eq(entry("9005|0").sfx, nil, "no suffix"); eq(entry("9005|0").g, "2.8.0.2.35")
  eq(X.noName, 2, "9006's two listings: suffix not learned"); eq(X.noFacts, 1, "9008: no item data")
  eq(X.total, 10, "every key of snap.i, the pet included")
  eq(X.done, 10)
  eq(X.keys, 8, "item + suffix names with another seller's listing")
  local fx2 = QF.factsFor(9012, nil, nil, true); fx2.sfx = "of the Owl"
  eq(QF.fair("9012", 9012, QF.ctx(), 10000, fx2).ev, "Thin", "9012's Owl is Thin")
  eq(entry("9012|of the Owl"), nil, "a Thin fair value makes no entry")
  -- a sell-through of 1/8 (6 vanished near expiry, none early): 3 posts, so 2 lost deposits come off the gain
  local pts = {}
  for i = 1, 6 do pts[i] = { d = TODAY - 7 + i, min = 80000, med = 82000, n = 4, s = 0, early = 0, late = i == 6 and 6 or 0, new = 0 } end
  QF.db.h.F["9001"] = Core.encode(pts)
  QF.fairChanged()
  X.stale = true; show()
  e = entry("9001|of the Monkey")
  eq(e.st and e.st.str, 1 / 8, "the item's sell-through")
  eq(e.gain, math.floor(e.v * 0.95) - 4000, "the gain: the 5% cut and 2 lost 2000 deposits")
  QF.db.h.F["9001"] = nil
  QF.fairChanged()
  X.stale = true; show()
end)

T("explore_group_titles: every rule of 7.2, with a fallback", function()
  local function title(g) return (X.titleOf(g)) end
  eq(title("4.2.5.2.35"), "Leather chests · Uncommon · req. 35-39")
  eq(title("4.0.11.3.50"), "Rings · Rare · req. 50-54")
  eq(title("4.6.0.2.35"), "Shields · Uncommon · req. 35-39")
  eq(title("4.0.4.2.35"), "Shirts · Uncommon · req. 35-39"); eq(title("4.0.19.2.35"), "Tabards · Uncommon · req. 35-39")
  eq(title("4.0.13.2.35"), "Other armor · Uncommon · req. 35-39", "sub 0, a slot with no noun")
  eq(title("4.1.13.2.35"), "Cloth armor · Uncommon · req. 35-39", "sub 1, no noun")
  W.subNames["4.7"] = "Librams"
  eq(title("4.7.0.4.i55"), "Librams · Epic · ilvl 55-59", "a relic by its client name")
  W.subNames["4.7"] = nil
  eq(title("4.7.0.4.i55"), "Other armor · Epic · ilvl 55-59", "nil: Other armor")
  eq(title("2.8.0.2.35"), "Two-Handed Swords · Uncommon · req. 35-39")
  eq(title("2.99.0.2.-"), "Weapons · Uncommon · any level", "nil: Weapons")
  eq(title("9.0.0.2.-"), "Recipes · Uncommon · any level"); eq(title("15.0.0.2.-"), "Other items · Uncommon · any level")
  eq(title("4.4.7.2.50"), "Plate legs · Uncommon · req. 50-54")
end)

T("explore_sends_nothing: the tab, the job, every view, filter, pick, Like, selection, hover, Open all, Save as search and Cancel", function()
  local s0 = sent()
  X.stale = true; show()
  for i = 1, 4 do selectView(i) end
  selectView(1)
  local P = page()
  for _, r in ipairs(shownRows(P.groups)) do click(r); tipOf(r) end
  for _, r in ipairs(shownRows(P.preview.rows)) do click(r); tipOf(r) end
  click(P.preview.open)
  for _, r in ipairs(shownRows(P.under)) do click(r); tipOf(r) end
  click(P.groupBar.back)
  selectView(3)
  for _, r in ipairs(shownRows(P.gaps)) do click(r); tipOf(r) end
  selectView(4)
  for _, r in ipairs(shownRows(P.sells)) do click(r); tipOf(r) end
  selectView(2)
  pickValue(P.filters.type, "Plate"); pickValue(P.filters.type, "Any")
  pickValue(P.filters.slot, "Legs"); pickValue(P.filters.slot, "Any")
  pickValue(P.filters.quality, "Rare+"); pickValue(P.filters.quality, "Uncommon+")
  pickValue(P.filters.sfx, "of the Monkey"); pickValue(P.filters.sfx, "Any")
  pickValue(P.filters.like, "Plate"); pickValue(P.filters.like, "None")
  setBox(P.filters.reqLo, "50"); setBox(P.filters.reqLo, "")
  setBox(P.minProfit, "3"); setBox(P.minProfit, "1"); setBox(P.atMost, "70"); setBox(P.atMost, "60")
  click(P.detail.save)
  click(find(function(f) return f.__text == "Cancel" and rawget(f.__parent, "inputs") end))
  eq(sent(), s0, "zero requests or actions")
  eq(#violations, 0, table.concat(violations, "; "))
end)

T("explore_job_slices: 5 ms frames plus one unit; no unit while a scan runs or the login job does; the progress words", function()
  local real = { snap = QF.db.snap.F, items = QF.db.items, dps = G.debugprofilestop, scan = QF.scanState, job = QF.jobRunning }
  local items, groups = {}, {}
  for k, v in pairs(QF.db.items) do items[k] = v end
  for i = 1, 2000 do
    local id = 20000 + i
    W.items[id] = { name = "Gear " .. i, class = 4, sub = 1 + i % 4, inv = ({ 1, 3, 5, 6, 7, 8, 9, 10 })[1 + i % 8], req = 30 + i % 20, vendor = 1000 }
    items[id] = Core.itemEncode({ class = 4, sub = 1 + i % 4, inv = W.items[id].inv, q = 2, req = 30 + i % 20, ilvl = 35, vendor = 1000 })
    groups[tostring(id)] = Core.snapEncode({ ["0"] = { 4000 * 4 + 3, 9000 * 4 + 3, 9500 * 4 + 3 } })
  end
  QF.db.items = items
  QF.loadItems()
  QF.db.snap.F = { t = SCAN_T, n = 6000, u = "", i = groups }
  local clock, fair = 0, QF.fair
  G.debugprofilestop = function() return clock end
  QF.fair = function(...) clock = clock + 0.06; return fair(...) end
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
  -- one unit per frame (the clock passes 5 ms at the second check), to stop at half the items
  G.debugprofilestop = function() clock = clock + 2.5; return clock end
  X.stale = true
  click(tab("Snipe")); click(tab("Explore"))
  within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) -- the start unit
  eq(X.done, 0, "a new pass from 0")
  for _ = 1, 20000 do
    if X.done >= 1000 then break end
    within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016)
  end
  eq(plain(page().explainer.__text), "Reading your last scan: 50% (1,000 of 2,000 items). Sends nothing.")
  eq(page().card.title.__text, "Reading your last scan"); eq(page().card.body.__text, "50% (1,000 of 2,000 items). It sends nothing; ideas show when it ends.")
  eq(page().views.parts[1].count.__text, "-", "every count - while the pass runs")
  -- a scan running, or the login job: frames do no unit
  local done = X.done
  QF.scanState = function() return { running = true, nextIn = 0 } end
  local n = fairCalls(function() for _ = 1, 20 do within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) end end)
  eq(X.done, done, "no unit while a scan runs"); eq(n, 0)
  QF.scanState = real.scan
  QF.jobRunning = function() return true end
  n = fairCalls(function() for _ = 1, 20 do within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) end end)
  eq(X.done, done, "no unit while Data.lua's job runs"); eq(n, 0)
  QF.jobRunning = real.job
  within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016)
  ok(X.done >= done, "runs again")
  -- the real login job (its keys phase starts after every scan): Explore's frames do no unit until it ends
  QF.fire(QF.onScanDone)
  eq(QF.jobRunning(), true, "Data.lua's keys job runs after a scan")
  click(tab("Snipe")); click(tab("Explore"))
  local dataJob = {}
  for _, f in ipairs(frames) do if f.__scripts.OnUpdate and f ~= explore then dataJob[#dataJob + 1] = f end end
  eq(#dataJob, 1, "Data.lua's job frame")
  n = fairCalls(function() for _ = 1, 20 do within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) end end)
  eq(n, 0, "no unit while the real login job runs")
  for _ = 1, 100000 do
    if not QF.jobRunning() then break end
    within("onupdate", dataJob[1], dataJob[1].__scripts.OnUpdate, dataJob[1], 0.016)
  end
  eq(QF.jobRunning(), false, "the job ended")
  n = fairCalls(function() for _ = 1, 5 do within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) end end)
  ok(n > 0, "then Explore runs")
  G.debugprofilestop, QF.fair = real.dps, fair
  QF.db.snap.F, QF.db.items = real.snap, real.items
  QF.loadItems()
  for i = 1, 2000 do W.items[20000 + i] = nil end
  X.stale = true; show()
  eq(X.state, "done")
end)

T("explore_refilter_light: the candidates take one filter pass; gaps and sales are filtered unsorted; the pass's end repaints in a frame of its own", function()
  X.stale = true; show()
  local real, seen = Core.exploreFilter, {}
  Core.exploreFilter = function(list, F, unsorted)
    seen[#seen + 1] = { all = list == X.entries, unsorted = unsorted }
    return real(list, F, unsorted)
  end
  setBox(page().minProfit, "2")
  Core.exploreFilter = real
  local overAll, sorted = 0, 0
  for _, s in ipairs(seen) do
    if s.all then overAll = overAll + 1 end
    if not s.unsorted then sorted = sorted + 1 end
  end
  setBox(page().minProfit, "1")
  -- a frozen clock: every unit fits one frame, then the end (refilter + repaint) runs alone in the next
  local dps = G.debugprofilestop
  G.debugprofilestop = function() return 0 end
  X.stale = true
  click(tab("Snipe")); click(tab("Explore"))
  local explore
  for _, f in ipairs(frames) do if f.__scripts.OnUpdate then explore = f end end
  local frameN, doneAt
  for i = 1, 10 do
    local before = X.done
    within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016)
    if X.state == "done" then frameN, doneAt = i, before; break end
  end
  G.debugprofilestop = dps
  X.stale = true; show()
  eq(#seen, 3, "ideas, gaps, sales"); eq(overAll, 1, "one pass over every candidate (the ideas)")
  eq(sorted, 1, "only the ideas are sorted")
  eq(frameN, 2, "the end in the second frame"); eq(doneAt, X.total, "every item walked before the end's frame")
end)

T("explore_fresh_c_on_ledger: a unit after the ledger moved takes a fresh c and memo; the same ledger keeps it", function()
  local clock = 0
  local dps = G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end
  X.stale = true
  click(tab("Snipe")); click(tab("Explore"))
  local explore
  for _, f in ipairs(frames) do if f.__scripts.OnUpdate then explore = f end end
  local function frame() within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) end
  frame(); frame()
  local c = X.c
  frame()
  eq(X.c, c, "the same ledger: the same c")
  local realLed = QF.ledger
  local moved = setmetatable({}, { __index = realLed() })
  QF.ledger = function() return moved end
  frame()
  ok(X.c ~= c, "a fresh c"); ok(X.c.memo ~= c.memo, "and a fresh memo"); eq(X.c.led, moved)
  local c2 = X.c
  frame()
  eq(X.c, c2, "kept while the ledger stays")
  QF.ledger = realLed
  G.debugprofilestop = dps
  pump()
  eq(X.state, "done")
end)

local MONKEY = "9001|of the Monkey"
local function under(key) -- the Underpriced view with that idea selected
  X.stale = true; show()
  selectView(2)
  for _, r in ipairs(shownRows(page().under)) do if r.item.key == key then click(r); return r end end
  error("no row " .. key)
end

T("explore_detail_equals_row: the row's Fair value, the strip, the hover and Snipe it's d.f.v are one amount; a later c repaints the row", function()
  local r = under(MONKEY)
  local e = r.item
  eq(plain(r.cells[3].__text), m(e.v), "the row's cell")
  eq(plain(page().detail.fair.__text), "Fair value " .. m(e.v), "the strip")
  ok(tipOf(r):find("Fair value " .. m(e.v), 1, true), "the hover")
  W.time = W.time + 1
  click(page().detail.snipe)
  eq(QF.snipe.opened.f.v, e.v, "Snipe it sends that f")
  click(tab("Explore"))
  -- 6 h after the pass (its c.now): the selection takes a fresh value and the row repaints to it
  local v0 = e.v
  W.time = NOW + 6 * 3600 + 1
  QF.fairChanged()
  local cut = QF.db.snap.F.i["9001"] -- a cheaper copy of part B, seen by the fresh look only: the value moves
  QF.db.live.F["9001"] = { ["of the Monkey"] = W.time .. ":2:40000,41000" }
  QF.fairChanged()
  X.at = W.time -- the pass is still valid at the show (the 3 h rule is its own test)
  click(tab("Snipe")); click(tab("Explore")); pump()
  for _, row in ipairs(shownRows(page().under)) do if row.item.key == MONKEY then r = row end end
  click(r)
  ok(e.v ~= v0, "the entry took the fresh v: " .. e.v)
  eq(e.gain, math.floor(e.v * 0.95) - 2000, "its gain again: the 5% cut and one lost 2000 deposit (50% sell-through)")
  eq(plain(r.cells[3].__text), m(e.v), "the row repainted at once")
  eq(plain(page().detail.fair.__text), "Fair value " .. m(e.v), "the strip equals it")
  W.time = W.time + 1
  click(page().detail.snipe)
  eq(QF.snipe.opened.f.v, e.v, "and Snipe it")
  QF.db.live.F["9001"] = nil
  QF.db.snap.F.i["9001"] = cut
  W.time = NOW
  QF.fairChanged()
  click(tab("Explore"))
end)

T("explore_invalidate_scan: after onScanDone the next show runs a whole pass over the new snapshot", function()
  X.stale = true; show()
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
  pump()
end)

T("explore_invalidate_live: a live answer judges again only its similar-items group; the other entries stay the same tables", function()
  X.stale = true; show()
  local keep = entry("9001|of Agility")
  local n = fairCalls(function() QF.recordLive(9003, "of the Monkey", { 61000, 62000 }, 2); pump() end)
  eq(n, 2, "9003 and 9004 (plate legs): their two names")
  eq(entry("9001|of Agility"), keep, "the other entries untouched")
  QF.db.live.F["9003"] = nil
  QF.fairChanged()
end)

T("explore_invalidate_log: a post judges its group again; a buy nothing", function()
  X.stale = true; show()
  local n = fairCalls(function()
    within("click", nil, QF.logEvent, { e = "buy", id = 1, link = lk(9003, nameOf(9003, 100), 100), key = "9003:b100", name = nameOf(9003, 100), amt = 15000 })
    pump()
  end)
  eq(n, 0, "a buy changes no fair value")
  local before = X.c
  local dirty = 0
  n = fairCalls(function()
    within("click", nil, QF.logEvent, { e = "post", id = 2, link = lk(9003, nameOf(9003, 100), 100), key = "9003:b100", name = nameOf(9003, 100),
      amt = 90000, qty = 1, dur = 3, fair = false })
    dirty = n
    pump()
  end)
  eq(n, 2, "9003 and 9004 again")
  ok(X.c ~= before, "with a fresh c")
  table.remove(QF.db.log); table.remove(QF.db.log)
  QF.fairChanged()
end)

T("explore_invalidate_rules: house, opt.sim, a new day and 3 h make a whole pass; a search edit only the found units", function()
  X.stale = true; show()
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
  W.time = mid - 600; X.stale = true; show()
  ok(whole(function() W.time = mid + 900 end), "a new UTC day")
  W.time = NOW; X.stale = true; show()
  ok(not whole(function() end), "nothing changed: the same pass")
  local fs = entry("9004|of the Defender").fs
  eq(fs, ",1,", "Plate finds the Defender")
  local n = fairCalls(function()
    ok(not whole(function() QF.db.searches[1].suffixes = { "of the Monkey" } end), "a search edit")
    pump()
  end)
  eq(n, 0, "no fair value again"); eq(entry("9004|of the Defender").fs, ",", "fs recomputed"); eq(entry("9003|of the Monkey").fs, ",1,")
  QF.db.searches[1] = plate(); show(); pump()
end)

T("explore_event_mid_pass: a live answer during a pass: the pass ends, then its group; the old rows stay during the dirty run", function()
  X.stale = true; show()
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end
  X.stale = true
  click(tab("Snipe")); click(tab("Explore"))
  local explore
  for _, f in ipairs(frames) do if f.__scripts.OnUpdate then explore = f end end
  local function frame() within("onupdate", explore, explore.__scripts.OnUpdate, explore, 0.016) end
  for _ = 1, 6 do frame() end
  QF.recordLive(9001, "of the Monkey", { 50000, 52000 }, 2)
  eq(X.state, "running"); ok(next(X.dirty) ~= nil, "only marked")
  for _ = 1, 20000 do if X.state ~= "running" then break end frame() end
  eq(X.state, "done", "the pass ended")
  local dirtyRun = explore.__scripts.OnUpdate ~= nil
  ok(dirtyRun, "then the dirty run")
  eq(page().card.__shown, false, "the old rows stay: no progress card")
  for _ = 1, 20000 do if not explore.__scripts.OnUpdate then break end frame() end
  G.debugprofilestop = dps
  local after = snapshot()
  X.stale = true; show()
  eq(snapshot(), after, "the same entries as a whole pass")
  QF.db.live.F["9001"] = nil; QF.fairChanged()
  X.stale = true; show()
end)

T("explore_search_levels: a saved search's required levels decide what it finds, Like and Not in your searches", function()
  local s = plate()
  s.minLevel = 51 -- the Defender is req. 50
  QF.db.searches = { s }
  X.stale = true; show()
  eq(entry("9004|of the Defender").fs, ",", "under Plate's 51")
  s.minLevel, s.maxLevel = 45, 49
  X.stale = true; show()
  eq(entry("9004|of the Defender").fs, ",", "over Plate's 49")
  selectView(2)
  local shown = false
  for _, r in ipairs(shownRows(page().under)) do
    if r.item.key == "9004|of the Defender" then for _, b in ipairs(r.badges) do if b.kind == "notin" then shown = b.__shown end end end
  end
  eq(shown, true, "Not in your searches")
  pickValue(page().filters.like, "Plate")
  eq(page().card.title.__text, "No underpriced listings match these filters", "Like Plate finds nothing at 45-49")
  pickValue(page().filters.like, "None")
  selectView(1)
  QF.db.searches = { plate() }
  X.stale = true; show()
  eq(entry("9004|of the Defender").fs, ",1,", "45-60 finds it")
end)

T("explore_snipe_it_one_request: one SendSearchQuery on the generic key, Buyout sort; Snipe shown; the entry from Explore", function()
  under(MONKEY)
  local s0 = count("C_AuctionHouse.SendSearchQuery")
  W.time = W.time + 1
  click(page().detail.snipe)
  eq(count("C_AuctionHouse.SendSearchQuery"), s0 + 1)
  local c = lastCall("C_AuctionHouse.SendSearchQuery")
  local k = c.args[1]
  eq(k.itemID .. ":" .. k.itemLevel .. ":" .. k.itemSuffix .. ":" .. k.battlePetSpeciesID, "9001:0:0:0", "the generic ItemKey")
  eq(c.args[2][1].sortOrder, G.Enum.AuctionHouseSortOrder.Buyout); eq(c.args[2][1].reverseSort, false)
  eq(QF.ui.pages.snipe.__shown, true, "the Snipe tab")
  eq(QF.snipe.opened.from, "explore"); eq(QF.snipe.opened.onlySfx, "of the Monkey"); eq(QF.snipe.opened.row.min, 19500)
  eq(#violations, 0, table.concat(violations, "; "))
  -- a cheaper listing with no suffix never arms nor counts for an entry of the Monkey
  answer({ res(9001, nil, 15000, 1), res(9001, 100, 19000, 2) })
  eq(QF.snipe.target and QF.snipe.target.buyout, 19000, "the Monkey's listing armed")
  eq(QF.snipe.opened.seen.n, 1, "only the Monkey's"); eq(QF.snipe.opened.seen.other, 1, "the suffixless one is another suffix")
  QF.snipe.target = nil
end)

T("explore_snipe_it_closed_busy: closed: disabled, a forced click sends nothing; busy and a commodity: nothing, the footnote says why", function()
  under(MONKEY)
  local s0 = sent()
  W.ready = false
  click(page().detail.snipe)
  eq(sent(), s0, "busy: nothing sent"); eq(page().__shown, true, "the tab stays")
  eq(plain(page().footnote.__text), "Busy: press again")
  W.ready = true
  click(page().under.rows[1]) -- the next click clears it
  ok(plain(page().footnote.__text):find("^Ideas come from your last scan"), "the footnote back")
  under(MONKEY)
  W.keyInfo[9001] = { quality = 2, isCommodity = true }
  click(page().detail.snipe)
  eq(sent(), s0, "a commodity: nothing sent")
  eq(plain(page().footnote.__text), "A commodity: buy it in Blizzard's Buy tab.")
  W.keyInfo[9001] = nil
  fire("AUCTION_HOUSE_CLOSED")
  eq(page().detail.snipe.__enabled, false, "the AH closes: Snipe it greyed at once")
  slash("ledger") -- floating
  click(tab("Explore")); pump()
  eq(page().__shown, true, "Explore works away from the AH")
  selectView(2)
  eq(page().detail.snipe.__enabled, false, "Snipe it disabled"); eq(page().detail.save.__enabled, false, "Save as search")
  eq(tipOf(page().detail.snipe), "Open the Auction House")
  onClick(page().detail.snipe)
  eq(sent(), s0, "a forced click sends nothing")
  fire("AUCTION_HOUSE_SHOW")
  eq(page().detail.snipe.__enabled, true, "the AH opens: Snipe it ready at once")
  click(tab("Explore")); pump()
end)

T("snipe_it_same_suffix_only: Buy arms the idea's cheapest of its suffix name (any part); a part with no name never; 0 matches only 0", function()
  under(MONKEY)
  W.time = W.time + 1
  click(page().detail.snipe)
  answer({ res(9001, 102, 15000, 1), res(9001, 100, 25000, 2), res(9001, 101, 27000, 3), res(9001, 999, 9000, 4) })
  eq(QF.snipe.status, "target"); eq(QF.snipe.target.buyout, 25000, "the Monkey's cheapest, not Agility's 15,000")
  eq(QF.snipe.opened.seen.n, 2, "both parts of the name"); eq(QF.snipe.opened.seen.other, 2, "Agility and the unnamed part")
  click(tab("Explore")); pump()
  under("9005|0")
  W.time = W.time + 1
  click(page().detail.snipe)
  eq(QF.snipe.opened.onlySfx, "0")
  answer({ res(9005, 100, 8000, 5), res(9005, nil, 12000, 6) })
  eq(QF.snipe.target.buyout, 12000, "no suffix matches only part 0")
  click(tab("Explore")); pump()
end)

T("snipe_it_gap_arms_kth: the gap's Snipe it arms up to its k-th listing and nothing dearer", function()
  X.stale = true; show()
  selectView(3)
  for _, r in ipairs(shownRows(page().gaps)) do if r.item.key == MONKEY then click(r) end end
  W.time = W.time + 1
  click(page().gapDetail.snipe)
  local d = QF.snipe.opened
  eq(d.row.min, 30000, "row.min = the 2nd listing"); eq(d.search.maxPct, 30000 / d.f.v, "maxPct = ps[k] / v")
  answer({ res(9001, 100, 19500, 11) })
  eq(QF.snipe.status, "target", "the first arms 19,500")
  within("click", nil, QF.openDeal, d)
  answer({ res(9001, 101, 30000, 12) })
  eq(QF.snipe.status, "target", "30,000 = row.min arms, though over At most 60%"); eq(QF.snipe.target.buyout, 30000)
  within("click", nil, QF.openDeal, d)
  answer({ res(9001, 100, 40000, 13) })
  eq(QF.snipe.status, "gone", "40,000 does not arm"); eq(QF.snipe.target, nil)
  click(tab("Explore")); pump()
end)

T("snipe_it_other_suffix_only / snipe_it_empty: no target, othersfx with its tooltip; an empty answer nolisting", function()
  under(MONKEY)
  W.time = W.time + 1
  click(page().detail.snipe)
  answer({ res(9001, 102, 15000, 21), res(9001, 102, 16000, 22) })
  eq(QF.snipe.target, nil); eq(QF.snipe.status, "othersfx")
  runTickers()
  eq(plain(QF.ui.pages.snipe.body.status.__text), "Only other suffixes listed now")
  local tipFrame = find(function(f) return type(rawget(f, "tipText")) == "string" and f.tipText:find("^Its item search came back") end)
  ok(tipFrame, "the status line's tooltip")
  eq(tipFrame.tipText, "Its item search came back with 2 listings, none of them of the Monkey: it sold, or the Auction House answered for other suffixes only. Sends nothing.")
  click(tab("Explore")); pump()
  under(MONKEY)
  W.time = W.time + 1
  click(page().detail.snipe)
  answer({})
  eq(QF.snipe.status, "nolisting")
  click(tab("Explore")); pump()
end)

T("snipe_rows_unchanged: an entry without onlySfx arms on the first result, any suffix", function()
  local k = { itemID = 9001, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
  local d = { row = { itemKey = k, key = Core.itemKeyString(k), min = 30000 }, key = "9001", name = "Nightscape Tunic", quality = 2,
    search = { name = "Scan deals", vendor = false, minProfit = 0, maxPct = 0.6 } }
  within("click", nil, QF.openDeal, d)
  answer({ res(9001, 102, 15000, 31), res(9001, 100, 25000, 32) })
  eq(QF.snipe.target.buyout, 15000, "the first result"); eq(d.seen.n, 2); eq(d.seen.other, 0)
end)

T("snipe_explore_card: the Explore card while the idea is opened; a search ends it; < Explore sends nothing and shows Explore", function()
  under(MONKEY)
  W.time = W.time + 1
  click(page().detail.snipe)
  pump()
  local card = QF.ui.pages.snipe.body.card
  eq(card.__shown, true, "the card")
  eq(plain(card.text.__text), "From Explore: Nightscape Tunic of the Monkey, " .. m(19500, "price") .. " at your last scan. Its item search "
    .. "checks the live price: Buy is ready only for a listing of the Monkey at a deal price.")
  eq(card.buttons.explore.__shown, true, "< Explore"); eq(card.bar.__shown, false, "no amber bar")
  local s0 = sent()
  click(card.buttons.explore)
  eq(sent(), s0, "< Explore sends nothing"); eq(page().__shown, true, "Explore shown")
  click(tab("Snipe"))
  W.time = W.time + 1
  within("click", nil, QF.runSearch, QF.db.searches[1])
  ok(not card.__shown or not plain(card.text.__text):find("From Explore", 1, true), "a search ends it")
  click(tab("Explore")); pump()
end)

T("explore_to_price_check: after Snipe it, Snipe's Price check > opens the idea's item, suffix and price with the same fair value; sends nothing", function()
  local e = under(MONKEY).item
  W.time = W.time + 1
  click(page().detail.snipe)
  pump()
  local s0, pc = sent(), QF.ui.pages.price
  click(QF.ui.pages.snipe.body.detail.market)
  eq(pc.__shown, true, "Price check shown"); eq(sent(), s0, "Price check > sends nothing")
  eq(plain(pc.lookup.box.__text), "Nightscape Tunic of the Monkey", "the idea's item and suffix")
  eq(pc.P.item.price, 19500, "at the idea's price")
  eq(pc.P.f.v, e.v, "the same fair value as Explore's")
  click(tab("Explore")); pump()
end)

T("explore_not_in_searches: the badges, their words, the group badge; no saved search: none and the footnote's tail", function()
  X.stale = true; show()
  selectView(2)
  local rows = {}
  for _, r in ipairs(shownRows(page().under)) do rows[r.item.key] = r end
  local function badge(r) for _, b in ipairs(r.badges) do if b.kind == "notin" then return b end end end
  eq(badge(rows["9003|of the Monkey"]).__shown, true, "Templar of the Monkey: not in")
  eq(badge(rows["9004|of the Defender"]).__shown, false, "Lofty of the Defender: found")
  eq(badge(rows["9003|of the Monkey"]).tipText, "None of your saved searches would find it. Closest: your Plate search, which wants "
    .. "of the Champion, of the Defender, of the Knight or of the Physician.")
  eq(badge(rows[MONKEY]).tipText, "None of your saved searches would find it. Closest: your Plate search, which wants other types or slots.")
  selectView(1)
  local g = {}
  for _, r in ipairs(shownRows(page().groups)) do g[r.item.g] = r end
  eq(plain(g["4.4.7.2.50"].badge.label.__text), "1 not in your searches"); eq(g["4.4.7.2.50"].badge.__shown, true)
  eq(plain(g["4.2.5.2.35"].badge.label.__text), "Not in your searches")
  local saved = QF.db.searches
  QF.db.searches = {}
  X.stale = true; show()
  for _, r in ipairs(shownRows(page().groups)) do eq(r.badge.__shown, false, "no badge with no searches") end
  ok(plain(page().footnote.__text):find(" · no saved searches yet: Save as search makes one.", 1, true), "the footnote's tail")
  selectView(2)
  for _, r in ipairs(shownRows(page().under)) do eq(badge(r).__shown, false, "no badge") end
  QF.db.searches = saved
  X.stale = true; show()
end)

local function editor() return find(function(f) return rawget(f, "inputs") end) end
T("explore_like: Like Plate keeps what Plate finds with its limits; None restores; a deleted search resets; flipped by name", function()
  X.stale = true; show()
  local P = page()
  setBox(P.minProfit, "2")
  pickValue(P.filters.like, "Plate")
  eq(P.atMost.__text, "70"); eq(P.minProfit.__text, "1", "Plate's limits")
  selectView(2)
  local keys = {}
  for _, r in ipairs(shownRows(P.under)) do keys[#keys + 1] = r.item.key end
  eq(table.concat(keys, ","), "9004|of the Defender", "only what Plate finds")
  pickValue(P.filters.like, "None")
  eq(P.atMost.__text, "60"); eq(P.minProfit.__text, "2", "the earlier values back")
  pickValue(P.filters.like, "Plate")
  setBox(P.atMost, "65") -- changed while Like is on: it stays at None; the unchanged Min profit goes back
  pickValue(P.filters.like, "None")
  eq(P.atMost.__text, "65", "At most changed while Like was on stays"); eq(P.minProfit.__text, "2", "Min profit back")
  setBox(P.atMost, "60")
  pickValue(P.filters.like, "Plate")
  table.remove(QF.db.searches, 1)
  show()
  eq(plain(P.filters.like.label.__text), "None", "a deleted search resets Like"); eq(P.atMost.__text, "60")
  QF.db.searches = { plate() }
  setBox(P.minProfit, "1")
  -- Items you've flipped: disabled with none, then a sold flip on part B matches the entry merging A and B
  click(P.filters.like)
  local off
  for _, r in ipairs(P.pick.rows) do if r.__shown and r.item and r.item.value == "flipped" then off = r.item end end
  eq(off.text, "Items you've flipped (none yet)"); eq(off.off, true)
  P.pick:Hide()
  local L1 = lk(9001, nameOf(9001, 101), 101)
  local log = QF.db.log
  for _, e in ipairs({ { e = "buy", t = NOW - 5 * 86400, key = "9001:b101", link = L1, name = nameOf(9001, 101), amt = 20000, id = 801 },
    { e = "post", t = NOW - 5 * 86400 + 60, key = "9001:b101", link = L1, name = nameOf(9001, 101), amt = 60000, qty = 1, dur = 3, id = 802 },
    { e = "sold", t = NOW - 4 * 86400, key = "9001:b101", link = L1, name = nameOf(9001, 101), amt = 57000, ask = 60000 } }) do
    e.house = "F"; log[#log + 1] = e
  end
  QF.fairChanged()
  X.stale = true; show()
  pickValue(P.filters.like, "Items you've flipped")
  eq(plain(P.filters.like.label.__text), "Flipped")
  selectView(2)
  keys = {}
  for _, r in ipairs(shownRows(P.under)) do keys[#keys + 1] = r.item.key end
  eq(table.concat(keys, ","), MONKEY, "the flipped name")
  pickValue(P.filters.like, "None")
  for _ = 1, 3 do table.remove(log) end
  QF.fairChanged()
  X.stale = true; show()
  -- a search with no % limit: At most 100; its min profit in whole gold, rounded down (1g 50s: 1g)
  local wide = plate()
  wide.name, wide.maxPct, wide.minProfit, wide.suffixes = "Wide", 0, 15000, {}
  QF.db.searches = { plate(), wide }
  X.stale = true; show()
  pickValue(P.filters.like, "Wide")
  eq(P.atMost.__text, "100", "no limit: 100%, not the default 60"); eq(P.minProfit.__text, "1")
  selectView(1)
  for _, r in ipairs(shownRows(P.groups)) do if r.item.g == "4.4.7.2.50" then click(r) end end
  click(P.preview.open)
  ok(plain(P.groupBar.words.__text):find("· min profit 1g$"), "whole gold, not 1g 50s: " .. plain(P.groupBar.words.__text))
  click(P.groupBar.back)
  pickValue(P.filters.like, "None")
  QF.db.searches = { plate() }
  X.stale = true; show()
end)

T("explore_save_as_search: the editor prefilled, From Explore; Cancel keeps nothing; Save adds one; a duplicate is refused", function()
  under(MONKEY)
  local n0, s0 = #QF.db.searches, sent()
  click(page().detail.save)
  local ed = editor()
  eq(ed.__shown, true, "the editor on the Snipe tab")
  eq(ed.inputs.name.__text, "Leather chests 35-39 of the Monkey")
  eq(ed.inputs.minLevel.__text, "35"); eq(ed.inputs.maxLevel.__text, "39"); eq(ed.inputs.maxPct.__text, "60"); eq(ed.inputs.gold.__text, "1")
  eq(plain(ed.status.__text), "From Explore: check it, then Save. Nothing is kept until you do.")
  ok(plain(ed.read.__text):find("Leather armor %(Chest%)") or plain(ed.read.__text):find("leather", 1, true), "type and slot: " .. plain(ed.read.__text))
  ok(plain(ed.read.__text):find("of the Monkey", 1, true), "the suffix")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == ed end))
  eq(#QF.db.searches, n0, "Cancel keeps nothing")
  click(tab("Explore")); pump()
  under(MONKEY)
  click(page().detail.save)
  click(find(function(f) return f.__text == "Save" and f.__parent == editor() end))
  eq(#QF.db.searches, n0 + 1, "Save adds one")
  local s = QF.db.searches[n0 + 1]
  eq(s.suffixes[1], "of the Monkey"); eq(s.qualities[1], 2); eq(s.minLevel, 35); eq(s.maxPct, 0.6); eq(s.minProfit, 10000)
  click(tab("Explore")); pump()
  under(MONKEY)
  click(page().detail.save)
  click(find(function(f) return f.__text == "Save" and f.__parent == editor() end))
  eq(#QF.db.searches, n0 + 1, "a duplicate name is refused")
  eq(plain(editor().status.__text), "Another search already has that name.")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == editor() end))
  -- a weapon: the extra filter; a recipe group (Sells fast): the Recipes chip
  click(tab("Explore")); pump()
  under("9005|0")
  click(page().detail.save)
  eq(plain(editor().status.__text), "From Explore: limited to two-handed swords (1 more filter). Check it, then Save. Nothing is kept until you do.")
  ok(plain(editor().read.__text):find("1 more filter", 1, true), "the read-back: " .. plain(editor().read.__text))
  click(find(function(f) return f.__text == "Cancel" and f.__parent == editor() end))
  click(tab("Explore")); pump()
  selectView(4)
  for _, r in ipairs(shownRows(page().sells)) do if r.item.g == "9.0.0.2.-" then click(r) end end
  click(page().sellsBar.save)
  local ed2 = editor()
  local recipes = ed2.tchips[8]
  eq(recipes.on, true, "the Recipes chip")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == ed2 end))
  eq(sent(), s0, "Save as search sends nothing")
  QF.db.searches = { plate() }
  click(tab("Explore")); pump()
end)

T("explore_search_in_snipe: one SendBrowseQuery; a temporary Sells fast search on blank(); judged with no error; nothing closed or busy", function()
  X.stale = true; show()
  selectView(4)
  for _, r in ipairs(shownRows(page().sells)) do if r.item.g == "4.2.5.2.35" then click(r) end end
  local b0 = count("C_AuctionHouse.SendBrowseQuery")
  W.ready = false
  click(page().sellsBar.search)
  eq(count("C_AuctionHouse.SendBrowseQuery"), b0, "busy: nothing"); eq(plain(page().footnote.__text), "Busy: press again")
  W.ready = true
  setBox(page().atMost, "50"); setBox(page().minProfit, "3") -- the filters' own rule never reaches the search
  click(page().sellsBar.search)
  eq(count("C_AuctionHouse.SendBrowseQuery"), b0 + 1, "one browse")
  local q = lastCall("C_AuctionHouse.SendBrowseQuery").args[1]
  local cls = {}
  for _, c in ipairs(q.itemClassFilters) do cls[#cls + 1] = c.classID .. "." .. tostring(c.subClassID) .. "." .. tostring(c.inventoryType) end
  eq(table.concat(cls, ","), "4.2.5,4.2.20", "leather chests (robes too)"); eq(q.minLevel .. "-" .. q.maxLevel, "35-39", "the band")
  eq(#q.filters .. ":" .. tostring(q.filters[1]), "1:" .. G.Enum.AuctionHouseFilter.UncommonQuality, "the group's quality")
  local s = QF.snipe.current
  eq(s.name, "Sells fast: Leather chests · Uncommon · req. 35-39")
  for k, v in pairs(QF.ui.blank()) do ok(s[k] ~= nil, "blank()'s " .. k) end
  eq(s.maxPct, QF.db.opt.defaultMaxPct); eq(s.minProfit, QF.db.opt.defaultMinProfit); eq(s.rotate, false)
  setBox(page().atMost, "60"); setBox(page().minProfit, "1")
  for _, x in ipairs(QF.db.searches) do ok(x ~= s, "not saved") end
  W.browse = { { itemKey = { itemID = 9001, itemLevel = 41, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 19500, totalQuantity = 5 } }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); W.browse = {}
  pump()
  eq(#QF.snipe.all, 1, "its page judged")
  eq(QF.ui.pages.snipe.__shown, true)
  click(tab("Explore")); pump()
  QF.db.suffixSeen["of the Whale"] = W.time -- the sales' suffix in the Suffix pick list
  pickValue(page().filters.sfx, "of the Whale")
  for _, r in ipairs(shownRows(page().sells)) do if r.item.g == "4.2.5.2.35" then click(r) end end
  click(page().sellsBar.search)
  eq(count("C_AuctionHouse.SendBrowseQuery"), b0 + 2)
  eq(table.concat(QF.snipe.current.suffixes, ","), "of the Whale", "the Suffix filter reaches the search")
  click(tab("Explore")); pump()
  pickValue(page().filters.sfx, "Any")
  QF.db.suffixSeen["of the Whale"] = nil
end)

T("explore_gaps_words: the row, meta, story, ladder and sum of the Monkey's gap", function()
  X.stale = true; show()
  selectView(3)
  local r
  for _, x in ipairs(shownRows(page().gaps)) do if x.item.key == MONKEY then r = x; click(x) end end
  local e, g = r.item.e, r.item.gap
  eq(g.k, 2); eq(g.profit, 96410)
  eq(plain(r.meta.__text), "Chest · Req. 36 · 2 at " .. m(19500, "price") .. "-" .. m(30000, "price") .. ", next " .. m(79000, "price"))
  eq(plain(r.cells[2].__text), m(49500, "price")); eq(plain(r.cells[3].__text), m(78900, "price")); eq(r.cells[4].__text, "×2")
  local d = page().gapDetail
  eq(plain(d.story.__text), "2 of this item of the Monkey sit at " .. m(19500, "price") .. " and " .. m(30000, "price")
    .. "; the next one is " .. m(79000, "price") .. ", under fair value " .. m(82000, "price") .. ".")
  local lines = {}
  for _, l in ipairs(d.ladder) do if l.tag.__shown then lines[#lines + 1] = plain(l.tag.label.__text) .. "|" .. plain(l.money.__text) .. "|" .. l.note.__text end end
  eq(table.concat(lines, " / "), "Buy 1|" .. m(19500, "price") .. "|24% of fair value / Buy 2|" .. m(30000, "price") .. "|37% of fair value / "
    .. "Next listing|" .. m(79000, "price") .. "|96% of fair value: the price the gap closes at / Relist at|" .. m(78900, "price") .. "|1s under the next listing")
  eq(plain(d.sum.__text), "Buy 2 for " .. m(49500, "price") .. ", relist each at " .. m(78900, "price") .. ": about " .. m(96410, "signed")
    .. " after the 5% cut and one lost deposit each.")
  local function has() for _, x in ipairs(shownRows(page().gaps)) do if x.item.key == MONKEY then return true end end return false end
  setBox(page().atMost, "10")
  eq(has(), true, "At most never filters Price gaps (the Monkey's cheapest is 24% of fair)")
  setBox(page().atMost, "60")
  setBox(page().minProfit, "10")
  eq(has(), false, "Min profit applies to the gap's own profit (9g 64s)")
  setBox(page().minProfit, "9")
  eq(has(), true)
  setBox(page().minProfit, "1")
end)

T("explore_sells_fast: rows by per day with their words, typical sale and cheapest; the empty cards", function()
  X.stale = true; show()
  selectView(4)
  local rows = shownRows(page().sells)
  eq(#rows, 3)
  eq(rows[1].item.g, "4.2.5.2.35"); eq(plain(rows[1].words.__text), "about 1 a day (4 sales seen in 3 days)")
  eq(plain(rows[1].cells[2].__text), m(41500, "price"), "the typical sale"); eq(plain(rows[1].cells[3].__text), m(19500, "price"), "the cheapest now")
  eq(rows[2].item.g, "9.0.0.2.-"); eq(plain(rows[2].words.__text), "2 sales seen in 3 days"); eq(rows[2].cells[3].__text, "-")
  eq(plain(rows[3].words.__text), "1 sale seen in 3 days")
  eq(page().views.parts[4].count.__text, "3")
  -- your own sale 20 days ago: outside Sells fast's 14 days
  local L1, log = lk(9001, nameOf(9001, 101), 101), QF.db.log
  for _, e in ipairs({ { e = "buy", t = NOW - 21 * 86400, key = "9001:b101", link = L1, name = nameOf(9001, 101), amt = 20000, id = 811 },
    { e = "post", t = NOW - 21 * 86400 + 60, key = "9001:b101", link = L1, name = nameOf(9001, 101), amt = 60000, qty = 1, dur = 3, id = 812 },
    { e = "sold", t = NOW - 20 * 86400, key = "9001:b101", link = L1, name = nameOf(9001, 101), amt = 57000, ask = 60000 } }) do
    e.house = "F"; log[#log + 1] = e
  end
  QF.fairChanged()
  X.stale = true; show()
  selectView(4)
  eq(plain(shownRows(page().sells)[1].words.__text), "about 1 a day (4 sales seen in 3 days)", "not counted")
  for _ = 1, 3 do table.remove(log) end
  QF.fairChanged()
  X.stale = true; show()
  selectView(4)
  -- the Suffix filter: Cheapest at last scan is of that suffix only (no Whale chest is listed)
  QF.db.suffixSeen["of the Whale"] = W.time
  pickValue(page().filters.sfx, "of the Whale")
  rows = shownRows(page().sells)
  eq(rows[1].item.g, "4.2.5.2.35"); eq(rows[1].cells[3].__text, "-", "no listing of the Whale")
  pickValue(page().filters.sfx, "Any")
  QF.db.suffixSeen["of the Whale"] = nil
  pickValue(page().filters.type, "Plate")
  eq(page().card.__shown, true); eq(page().card.title.__text, "No sales seen with these filters")
  pickValue(page().filters.type, "Any")
  local sales = QF.db.sales.F
  QF.db.sales.F = {}
  X.stale = true; show()
  selectView(4)
  eq(page().card.title.__text, "Sells fast needs sales data")
  eq(page().card.body.__text, "QuickFlips sees a sale when a listing disappears between two scans a few hours apart. Scan again later this session.")
  eq(page().views.parts[4].count.__text, "-", "no sales: -")
  QF.db.sales.F = sales
  X.stale = true; show()
end)

T("explore_states: stale at 3 and 4 days, filters with no result and their suggestions, an emptied group, an uncached name", function()
  local snap = QF.db.snap.F
  for _, n in ipairs({ 3, 4 }) do
    QF.db.snap.F = { t = (TODAY - n) * 86400 + 3600, n = snap.n, u = "", i = snap.i }
    X.stale = true; show()
    eq(page().card.title.__text, "Your last scan is too old")
    eq(page().card.body.__text, "Your last scan is from " .. n .. " days ago. Gear prices need a scan from today or the 2 days before, so "
      .. "Explore waits for a new one. Scan now: about a minute.")
    eq(plain(page().explainer.__text), "Your last scan is from " .. n .. " days ago: Explore needs one from the last 3 days.")
    eq(page().card.scan.__shown, true, "Scan now")
  end
  QF.db.snap.F = snap
  X.stale = true; show()
  selectView(1)
  setBox(page().minProfit, "9")
  eq(page().card.title.__text, "No underpriced listings match these filters")
  eq(page().card.body.__text, "Try At most 70% of fair or Min profit 0g.")
  setBox(page().minProfit, "1")
  -- an opened group a filter empties: back to All groups
  selectView(1)
  for _, r in ipairs(shownRows(page().groups)) do if r.item.g == "4.4.7.2.50" then click(r) end end
  click(page().preview.open)
  eq(page().groupBar.__shown, true, "the group bar"); eq(page().filterRow.__shown, false)
  eq(plain(page().groupBar.chip.label.__text), "Plate legs · Uncommon · req. 50-54  ×")
  setBox(page().atMost, "20")
  eq(page().groupBar.__shown, false, "emptied: back to All groups")
  setBox(page().atMost, "60")
  -- an uncached base name, filled in when it arrives
  local name, saved = W.items[9003].name, QF.db.names[9003]
  W.items[9003].name = nil
  X.stale = true; show()
  selectView(2)
  local function nameRow()
    for _, r in ipairs(shownRows(page().under)) do if r.item.key == "9003|of the Monkey" then return plain(r.name.__text) end end
  end
  eq(nameRow(), "Templar Legplates of the Monkey", "a cold cache: the name the scan saved")
  QF.db.names[9003] = nil
  local legs = plate(); legs.name, legs.text, legs.suffixes = "Zed legs", "zzz", {} -- a Name text the legs lack
  QF.db.searches[2] = legs
  X.stale = true; show()
  selectView(2)
  eq(nameRow(), "Item 9003 of the Monkey")
  eq(entry("9003|of the Monkey").fs, ",2,", "no name yet: the text test is skipped")
  QF.db.names[9003] = saved
  W.items[9003].name = name
  -- a burst of names in one frame: each entry's fs at once, one repaint in the next frame
  local real, n, ids = Core.exploreGroups, 0, {}
  Core.exploreGroups = function(...) n = n + 1; return real(...) end
  for id in pairs(X.groupOf) do ids[#ids + 1] = id; X.names[id] = nil end
  for _, id in ipairs(ids) do fire("GET_ITEM_INFO_RECEIVED", id, true) end
  eq(entry("9003|of the Monkey").fs, ",", "the name arrived: found again with it, at once")
  eq(entry("9004|of the Defender").fs, ",1,", "a late name keeps the searches that find it")
  eq(n, 0, "no repaint inside the burst"); eq(nameRow(), "Item 9003 of the Monkey")
  pump(1)
  eq(n, 1, #ids .. " names: one repaint"); ok(#ids > 1, "a burst")
  eq(nameRow(), "Templar Legplates of the Monkey")
  -- a later name in a later frame repaints again
  X.names[9003], W.items[9003].name = nil, "Gilded Legplates"
  fire("GET_ITEM_INFO_RECEIVED", 9003, true)
  eq(n, 1); eq(nameRow(), "Templar Legplates of the Monkey")
  pump(1)
  Core.exploreGroups = real
  eq(n, 2, "a later name: a second repaint")
  eq(nameRow(), "Gilded Legplates of the Monkey")
  W.items[9003].name = name
  pump()
  do -- the tab hidden before the next frame: nothing left running; a name that arrives while hidden is kept
    local real3, c = Core.exploreGroups, 0
    Core.exploreGroups = function(...) c = c + 1; return real3(...) end
    local function ups() local k = 0 for _, f in ipairs(frames) do if f.__scripts.OnUpdate then k = k + 1 end end return k end
    X.names[9003], W.items[9003].name = nil, "Race Legplates"
    fire("GET_ITEM_INFO_RECEIVED", 9003, true)
    click(tab("Snipe")); pump(1)
    eq(ups(), 0, "hidden before the frame: nothing left running"); eq(c, 0, "no repaint while hidden")
    click(tab("Explore")); eq(c, 1, "shown again: one repaint"); eq(nameRow(), "Race Legplates of the Monkey")
    pump(1); eq(c, 1, "and no second one")
    fire("GET_ITEM_INFO_RECEIVED", 9003, true); pump(1); eq(c, 1, "a name already known: no repaint")
    X.names[9003], W.items[9003].name = nil, nil
    fire("GET_ITEM_INFO_RECEIVED", 9003, true); pump(1); eq(c, 1, "still no name: no repaint")
    click(tab("Snipe"))
    X.names[9003], W.items[9003].name = nil, "Hidden Legplates"
    entry("9003|of the Monkey").fs = ",2," -- as a pass with no name left it
    fire("GET_ITEM_INFO_RECEIVED", 9003, true)
    click(tab("Explore")); eq(nameRow(), "Hidden Legplates of the Monkey", "a name while hidden is kept")
    eq(entry("9003|of the Monkey").fs, ",", "and its searches found again while hidden")
    Core.exploreGroups = real3
    W.items[9003].name, X.names[9003] = name, name
    pump()
  end
  do -- a late name updates every entry of its item
    local n1, s1, keep = W.items[9001].name, QF.db.names[9001], QF.db.searches
    local lea = plate(); lea.name, lea.text, lea.suffixes, lea.classes, lea.minLevel, lea.maxLevel = "Lea", "zzz", {}, { 4, { class = 4, sub = 2 } }, 30, 40
    local lea2 = plate(); lea2.name, lea2.suffixes, lea2.classes, lea2.minLevel, lea2.maxLevel = "Lea2", {}, lea.classes, 30, 40
    QF.db.searches = { lea, lea2 }; W.items[9001].name, QF.db.names[9001] = nil, nil; X.stale = true; show()
    eq(entry("9001|of Agility").fs .. " " .. entry("9001|of the Monkey").fs, ",1,2, ,1,2,", "no name yet: the text test is skipped")
    W.items[9001].name = n1; fire("GET_ITEM_INFO_RECEIVED", 9001, true)
    eq(entry("9001|of Agility").fs .. " " .. entry("9001|of the Monkey").fs, ",2, ,2,", "the name lacks the text: both entries lose that search, keep the other")
    QF.db.searches, QF.db.names[9001] = keep, s1; X.stale = true; show()
  end
  QF.db.searches[2] = nil
  selectView(1)
end)

T("caps_still_work: an Explore-armed Buy is greyed over the daily and the item cap; the Ledger card's Spent today line", function()
  local o = QF.db.opt
  o.dailyCap = 300
  local log = QF.db.log
  log[#log + 1] = { e = "buy", t = NOW - 60, key = "9002:b103", link = lk(9002, nameOf(9002, 103), 103), name = nameOf(9002, 103),
    amt = 2980000, id = 901, house = "F" }
  under(MONKEY)
  W.time = W.time + 1
  click(page().detail.snipe)
  answer({ res(9001, 100, 25000, 41) })
  runTickers()
  local buy = QF.ui.pages.snipe.body.buy
  eq(buy.__text, "Over your daily cap (300g)"); eq(buy.__enabled, false)
  o.dailyCap, o.itemCap = 0, 1
  runTickers()
  eq(buy.__text, "Over your item cap (1g)"); eq(buy.__enabled, false)
  o.itemCap, o.dailyCap = 0, 300
  click(tab("Ledger"))
  local title = find(function(f) return f.__text == "In unsold stock" end)
  eq(tipOf(title.__parent):match("Spent today: [^|]*$"), "Spent today: 298g of your 300g daily cap.")
  local sub = title.__parent.sub.__text
  o.dailyCap = 0
  ok(not tipOf(title.__parent):find("Spent today", 1, true), "no line with no daily cap")
  eq(title.__parent.sub.__text, sub, "the caption unchanged")
  table.remove(log)
  QF.fairChanged()
  click(tab("Explore")); pump()
end)

T("explore_gap_to_price_check: the card names the idea's price; Price check judges the price in its boxes; the preview's Snipe it", function()
  X.stale = true; show()
  selectView(3)
  for _, r in ipairs(shownRows(page().gaps)) do if r.item.key == MONKEY then click(r) end end
  W.time = W.time + 1
  click(page().gapDetail.snipe)
  pump()
  local d = QF.snipe.opened
  eq(plain(QF.ui.pages.snipe.body.card.text.__text):match("Monkey, (.-) at your last scan"), m(19500, "price"),
    "the card: the idea's price, not the gap's 2nd listing")
  local pc = QF.ui.pages.price
  click(QF.ui.pages.snipe.body.detail.market)
  local P = pc.P
  eq(P.item.price, 30000, "the boxes: the gap's row.min"); eq(P.f, d.f, "the entry's fair value")
  local v = QF.verdict(30000, P.f, P.rule, P.c, P.fx.vendor)
  eq(P.v.pct, v.pct); eq(P.v.profit, v.profit, "the verdict at 30,000, not Explore's at 19,500")
  ok(plain(pc.head.line.__text):find(plain(QF.money(v.profit, "signed")), 1, true), "the line's profit: " .. plain(pc.head.line.__text))
  -- the preview's Snipe it sends for the preview's selected row
  click(tab("Explore")); pump()
  selectView(1)
  for _, r in ipairs(shownRows(page().groups)) do if r.item.n >= 2 then click(r); break end end
  local rows = shownRows(page().preview.rows)
  ok(#rows >= 2, "a preview of 2 or more")
  click(rows[2])
  local e, q0 = rows[2].item, count("C_AuctionHouse.SendSearchQuery")
  W.time = W.time + 1
  click(page().preview.snipe)
  eq(count("C_AuctionHouse.SendSearchQuery"), q0 + 1, "one item search")
  local o = QF.snipe.opened
  eq(o.id .. "|" .. o.onlySfx .. "|" .. o.row.min, e.id .. "|" .. (e.sfx or "0") .. "|" .. e.p, "the selected preview row, at its own price")
  click(tab("Explore")); pump()
end)

T("explore_searches_change_mid_dirty: a dirty run, then the found units of every entry; the strip reads the current searches", function()
  local leather = plate(); leather.name, leather.classes, leather.minLevel, leather.suffixes = "Leather", { 4, { class = 4, sub = 2 } }, 30, {}
  QF.db.searches[2] = leather
  X.stale = true; show()
  eq(entry("9004|of the Defender").fs, ",1,", "Plate finds the Defender"); eq(entry(MONKEY).fs, ",2,", "Leather the Monkey")
  selectView(2)
  for _, r in ipairs(shownRows(page().under)) do if r.item.key == MONKEY then click(r) end end
  click(tab("Snipe"))
  QF.recordLive(9001, "of the Monkey", { 50000, 52000 }, 2) -- an answer while hidden: the leather chests dirty
  table.remove(QF.db.searches, 1) -- Plate deleted: Leather is search 1
  local okk, err = pcall(function() click(tab("Explore")) end)
  ok(okk, "no Lua error on the return: " .. tostring(err))
  eq(plain(page().detail.verdict.__text):match("Your (%a+) search finds it too"), "Leather", "the current searches")
  ok(not plain(page().detail.verdict.__text):find("00c deposit", 1, true), "the deposit as money words: " .. plain(page().detail.verdict.__text))
  pump()
  eq(entry("9004|of the Defender").fs, ",", "not dirty, found again: no search finds it now")
  eq(entry("9003|of the Monkey").fs, ",", "the plate Monkey neither")
  for _, x in ipairs(X.entries) do if x.id == 9001 then eq(x.fs, ",1,", x.key .. ": Leather is search 1") end end
  QF.db.searches = { plate() }; QF.db.live.F = {}; QF.fairChanged()
  X.stale = true; show()
end)

T("explore_dirty_keeps_rows: a filter change during a dirty run keeps the old rows; a busy note goes at the next filter", function()
  X.stale = true; show()
  selectView(2)
  local function keys() local t = {}; for _, r in ipairs(shownRows(page().under)) do t[#t + 1] = r.item.key end; return table.concat(t, ",") end
  local before = keys()
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end
  QF.recordLive(9001, "of the Monkey", { 50000, 52000 }, 2)
  local job
  for _, f in ipairs(frames) do if f.__scripts.OnUpdate then job = f end end
  local n = 0
  while job.__scripts.OnUpdate do -- a frame of the dirty run (2 units), then a filter commit, which refilters
    within("onupdate", job, job.__scripts.OnUpdate, job, 0.016)
    if job.__scripts.OnUpdate then
      n = n + 1
      setBox(page().minProfit, page().minProfit.__text)
      eq(keys(), before, "the old rows stay during the dirty run, frame " .. n)
    end
  end
  ok(n >= 3, "frames mid-run: " .. n)
  G.debugprofilestop = dps
  pump()
  eq(#shownRows(page().under) > 0, true)
  QF.db.live.F = {}; QF.fairChanged()
  W.ready = false
  click(page().detail.snipe)
  eq(plain(page().footnote.__text), "Busy: press again")
  W.ready = true
  setBox(page().minProfit, page().minProfit.__text)
  ok(plain(page().footnote.__text) ~= "Busy: press again", "a number box clears it")
  W.ready = false
  click(page().detail.snipe)
  pickValue(page().filters.sfx, "Any")
  ok(plain(page().footnote.__text) ~= "Busy: press again", "a filter pick clears it")
  W.ready = true
end)

T("explore_auto_select_fresh: an automatic selection takes a fresh value, not one left by an earlier hover", function()
  X.stale = true; show()
  selectView(2)
  local rows = shownRows(page().under)
  local first = rows[1]
  for _, r in ipairs(rows) do if r.item.sfx ~= first.item.sfx then click(r); break end end
  tipOf(first) -- a hover of the row not selected leaves its value
  local old = first.item.live
  ok(old ~= nil, "the hover's value")
  pickValue(page().filters.sfx, first.item.sfx or "No suffix") -- the selected row filtered out: the first is selected for you
  ok(first.item.live ~= old, "a fresh value at the automatic selection")
  pickValue(page().filters.sfx, "Any")
end)

T("explore frames are made once: refreshes, views and filters create nothing", function()
  X.stale = true; show()
  local function made()
    local n = 0
    for name, k in pairs(tally) do if name == "CreateFrame" or name:find(":Create") and name ~= "ItemLocation:CreateFromBagAndSlot" then n = n + k end end
    return n
  end
  local n0 = made()
  for i = 1, 4 do selectView(i) end
  selectView(1)
  pickValue(page().filters.sfx, "of the Monkey"); pickValue(page().filters.sfx, "Any")
  X.stale = true; show()
  eq(made(), n0, "no CreateFrame, font string or texture after the build")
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

T("explore_late_name_mid_pass: a name arriving while a whole pass runs names the row and its Name text is tested", function()
  local name, saved, keep = W.items[9003].name, QF.db.names[9003], QF.db.searches
  local legs = plate(); legs.name, legs.text, legs.suffixes = "Zed legs", "zzz", {}
  QF.db.searches = { plate(), legs }
  W.items[9003].name, QF.db.names[9003] = nil, nil
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end -- one unit per frame
  X.stale = true; click(tab("Snipe")); click(tab("Explore"))
  pump(1); eq(X.groupOf[9003], nil, "the start unit reset the pass")
  for _ = 1, 20000 do if X.groupOf[9003] then break end; pump(1) end
  eq(X.state, "running", "9003 decoded, the pass still running"); eq(X.names[9003], nil, "uncached at decode")
  W.items[9003].name = name; fire("GET_ITEM_INFO_RECEIVED", 9003, true)
  G.debugprofilestop = dps; pump()
  eq(X.state, "done")
  eq(X.names[9003], name, "the late name kept")
  eq(entry("9003|of the Monkey").fs, ",", "Zed legs' Name text tested with the name")
  QF.db.searches, QF.db.names[9003] = keep, saved
  X.stale = true; show()
end)
T("explore_card_scan_tick: the Explore card's Scan now stays enabled across a tick while a scan may send, greyed with its countdown in a cooldown", function()
  local snap = QF.db.snap.F
  QF.db.snap.F = { t = (TODAY - 4) * 86400 + 3600, n = snap.n, u = "", i = snap.i }
  X.stale = true; show()
  eq(page().card.title.__text, "Your last scan is too old"); eq(page().card.scan.__shown, true)
  eq(QF.ahOpen, true); eq(QF.scanState().running, false); eq(QF.scanState().nextIn, 0, "no cooldown")
  eq(page().card.scan.__enabled, true, "after the refresh")
  runTickers()
  eq(page().card.scan.__enabled, true, "after a tick")
  local real = QF.scanState
  QF.scanState = function() return { running = false, nextIn = 125 } end
  runTickers()
  eq(page().card.scan.__enabled, false, "a cooldown: greyed at the tick")
  eq(plain(page().card.scan.__text), "Next scan in 2:05", "with its countdown")
  QF.scanState = real
  QF.db.snap.F = snap
  X.stale = true; show()
end)
T("explore_late_name_no_entry: a late name of a pass item with no entry: its sale's Name text is tested at the next refind", function()
  local name, saved, keep, sales = W.items[9012].name, QF.db.names[9012], QF.db.searches, QF.db.sales.F
  local mail = plate(); mail.name, mail.text, mail.suffixes, mail.classes, mail.minLevel, mail.maxLevel = "Mailz", "zzz", {}, { 4, { class = 4, sub = 3 } }, 25, 35
  QF.db.searches = { mail }
  local s2 = {}; for k, v in pairs(sales) do s2[k] = v end; s2["9012"] = TODAY .. ":9000:b106"; QF.db.sales.F = s2
  W.items[9012].name, QF.db.names[9012] = nil, nil
  X.stale = true; show()
  eq(X.byId[9012], nil, "9012: no entry"); ok(X.groupOf[9012], "in the pass")
  local function sale() for _, s in ipairs(X.sales) do if s.id == 9012 then return s end end end
  eq(sale().fs, ",1,", "nameless: the text test skipped")
  W.items[9012].name = name; fire("GET_ITEM_INFO_RECEIVED", 9012, true); pump()
  mail.name = "Mailz2"; show() -- a search edit: the found units again
  eq(sale().fs, ",", "named: Mailz2's Name text tested")
  QF.db.searches, QF.db.names[9012], QF.db.sales.F = keep, saved, sales
  X.stale = true; show()
end)
T("explore_sales_only_name: a name for a sales-only item (outside the pass) leaves its sale's membership as it was", function()
  local keep = QF.db.searches
  local lea = plate(); lea.name, lea.text, lea.suffixes, lea.classes, lea.minLevel, lea.maxLevel = "Leaz", "zzz", {}, { 4, { class = 4, sub = 2 } }, 30, 40
  QF.db.searches = { lea }
  X.stale = true; show()
  eq(X.groupOf[9007], nil, "9007: sales only")
  local function sale() for _, s in ipairs(X.sales) do if s.id == 9007 then return s end end end
  eq(sale().fs, ",1,", "nameless")
  fire("GET_ITEM_INFO_RECEIVED", 9007, true); pump()
  lea.name = "Leaz2"; show()
  eq(sale().fs, ",1,", "unchanged after a refind")
  QF.db.searches = keep; X.stale = true; show()
end)
T("explore_card_scan_tick_more: the card's Scan now counts down and is enabled again at the tick its cooldown ends; with the AH closed a tick keeps it greyed", function()
  local snap, real = QF.db.snap.F, QF.scanState
  QF.db.snap.F = { t = (TODAY - 4) * 86400 + 3600, n = snap.n, u = "", i = snap.i }
  X.stale = true; show()
  eq(page().card.title.__text, "Your last scan is too old"); eq(page().card.scan.__shown, true)
  QF.scanState = function() return { running = false, nextIn = 125 } end
  runTickers()
  eq(page().card.scan.__enabled, false, "a cooldown: greyed"); eq(plain(page().card.scan.__text), "Next scan in 2:05")
  QF.scanState = function() return { running = false, nextIn = 124 } end
  runTickers()
  eq(plain(page().card.scan.__text), "Next scan in 2:04", "the countdown moves at each tick")
  QF.scanState = function() return { running = false, nextIn = 0 } end
  runTickers()
  eq(page().card.scan.__enabled, true, "the cooldown ended: enabled at the tick"); eq(plain(page().card.scan.__text), "Scan now")
  QF.scanState = real
  fire("AUCTION_HOUSE_CLOSED")
  eq(M.IsVisible(page()), true, "the floating panel stays"); eq(page().card.scan.__enabled, false, "the AH closed: greyed")
  runTickers()
  eq(page().card.scan.__enabled, false, "and still greyed at a tick")
  fire("AUCTION_HOUSE_SHOW")
  QF.db.snap.F = snap
  X.stale = true; show()
end)
T("explore_late_name_dirty_run: a name arriving while a dirty run runs is kept and its Name text tested", function()
  local name, saved, keep = W.items[9003].name, QF.db.names[9003], QF.db.searches
  local legs = plate(); legs.name, legs.text, legs.suffixes = "Zed legs", "zzz", {}
  QF.db.searches = { plate(), legs }
  W.items[9003].name, QF.db.names[9003] = nil, nil
  X.stale = true; show()
  eq(X.names[9003], nil, "uncached"); eq(entry("9003|of the Monkey").fs, ",2,", "nameless: the text test skipped")
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end -- one unit per frame
  within("event", nil, QF.fire, QF.onLive, 9001) -- an answer for the leather chests: a dirty run of their group
  pump(1)
  W.items[9003].name = name; fire("GET_ITEM_INFO_RECEIVED", 9003, true)
  G.debugprofilestop = dps; pump()
  eq(X.names[9003], name, "the late name kept")
  eq(entry("9003|of the Monkey").fs, ",", "Zed legs' Name text tested with the name")
  QF.db.searches, QF.db.names[9003] = keep, saved
  X.stale = true; show()
end)
T("explore_late_name_dirty_race: a name arriving after a dirty run found its item's new entries, before the run's end", function()
  local name, saved, keep = W.items[9003].name, QF.db.names[9003], QF.db.searches
  local legs = plate(); legs.name, legs.text, legs.suffixes = "Zed legs", "zzz", {}
  QF.db.searches = { plate(), legs }
  W.items[9003].name, QF.db.names[9003] = nil, nil
  X.stale = true; show()
  eq(entry("9003|of the Monkey").fs, ",2,", "nameless")
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end
  local realSF, hit = Core.searchFinds, false
  Core.searchFinds = function(s, q, it)
    if it.sfx == "of the Monkey" and it.class == 4 and it.sub == 4 and it.name == nil then hit = true end
    return realSF(s, q, it)
  end
  within("event", nil, QF.fire, QF.onLive, 9003) -- 9003's own group: a dirty run re-judges it
  for _ = 1, 2000 do if hit then break end; pump(1) end
  W.items[9003].name = name; fire("GET_ITEM_INFO_RECEIVED", 9003, true)
  Core.searchFinds = realSF
  G.debugprofilestop = dps; pump()
  local fs = entry("9003|of the Monkey").fs
  QF.db.searches, QF.db.names[9003] = keep, saved
  X.stale = true; show()
  ok(hit, "the dirty run found 9003's new entry")
  eq(fs, ",", "the new entry's Name text tested with the late name")
end)
T("explore_late_name_dirty_race_two: a late name during a dirty run tests the Name text on every new entry of the item", function()
  local name, saved, keep = W.items[9001].name, QF.db.names[9001], QF.db.searches
  local lea = plate(); lea.name, lea.text, lea.suffixes, lea.classes, lea.minLevel, lea.maxLevel = "Lea", "zzz", {}, { 4, { class = 4, sub = 2 } }, 30, 40
  local lea2 = plate(); lea2.name, lea2.suffixes, lea2.classes, lea2.minLevel, lea2.maxLevel = "Lea2", {}, lea.classes, 30, 40
  QF.db.searches = { lea, lea2 }
  W.items[9001].name, QF.db.names[9001] = nil, nil
  X.stale = true; show()
  eq(entry("9001|of Agility").fs .. " " .. entry("9001|of the Monkey").fs, ",1,2, ,1,2,", "nameless")
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end -- one unit per frame
  local realSF, hits = Core.searchFinds, {}
  Core.searchFinds = function(s, q, it)
    if it.class == 4 and it.sub == 2 and it.name == nil and it.sfx then hits[it.sfx] = true end
    return realSF(s, q, it)
  end
  within("event", nil, QF.fire, QF.onLive, 9001) -- 9001's group: a dirty run re-judges both its entries
  for _ = 1, 2000 do if hits["of Agility"] and hits["of the Monkey"] then break end; pump(1) end
  W.items[9001].name = name; fire("GET_ITEM_INFO_RECEIVED", 9001, true)
  Core.searchFinds = realSF
  G.debugprofilestop = dps; pump()
  local fs = entry("9001|of Agility").fs .. " " .. entry("9001|of the Monkey").fs
  QF.db.searches, QF.db.names[9001] = keep, saved
  X.stale = true; show()
  ok(hits["of Agility"] and hits["of the Monkey"], "the dirty run found both new entries")
  eq(fs, ",2, ,2,", "both: Lea's Name text tested, Lea2 still finds them")
end)
T("explore_late_name_dirty_new_entry: a late name during a dirty run, for an item that had no entry before the run", function()
  local name, saved, keep, realFair = W.items[9003].name, QF.db.names[9003], QF.db.searches, QF.fair
  local legs = plate(); legs.name, legs.text, legs.suffixes = "Zed legs", "zzz", {}
  QF.db.searches = { plate(), legs }
  W.items[9003].name, QF.db.names[9003] = nil, nil
  QF.fair = function(hk, id, ...) -- the whole pass: 9003 is no candidate
    local f = realFair(hk, id, ...)
    if id == 9003 then return { v = 1, ev = f.ev, st = f.st } end
    return f
  end
  X.stale = true; show()
  QF.fair = realFair
  local before, grouped = X.byId[9003], X.groupOf[9003] ~= nil
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end -- one unit per frame
  local realSF, hit = Core.searchFinds, false
  Core.searchFinds = function(s, q, it)
    if it.sfx == "of the Monkey" and it.class == 4 and it.sub == 4 and it.name == nil then hit = true end
    return realSF(s, q, it)
  end
  within("event", nil, QF.fire, QF.onLive, 9003) -- a dirty run judges 9003 again, now a candidate
  for _ = 1, 2000 do if hit then break end; pump(1) end
  W.items[9003].name = name
  local fine, err = pcall(fire, "GET_ITEM_INFO_RECEIVED", 9003, true)
  Core.searchFinds = realSF
  G.debugprofilestop = dps; pump()
  local e = entry("9003|of the Monkey")
  local fs = e and e.fs
  QF.db.searches, QF.db.names[9003] = keep, saved
  X.stale = true; show()
  eq(before, nil, "no entry before the run"); ok(grouped, "in the pass"); ok(hit, "the dirty run found its new entry")
  ok(fine, "the name event raised no error: " .. tostring(err))
  eq(fs, ",", "the new entry's Name text tested with the late name")
end)
T("explore_late_name_dirty_show_frame: a name arriving in the frame between a dirty run's last found unit and its end", function()
  local name, saved, keep = W.items[9003].name, QF.db.names[9003], QF.db.searches
  local legs = plate(); legs.name, legs.text, legs.suffixes = "Zed legs", "zzz", {}
  QF.db.searches = { plate(), legs }
  W.items[9003].name, QF.db.names[9003] = nil, nil
  X.stale = true; show()
  eq(entry("9003|of the Monkey").fs, ",2,", "nameless")
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end -- one unit per frame
  local realSF, hit, n = Core.searchFinds, false, 0
  Core.searchFinds = function(s, q, it)
    n = n + 1
    if it.sfx == "of the Monkey" and it.class == 4 and it.sub == 4 and it.name == nil then hit = true end
    return realSF(s, q, it)
  end
  within("event", nil, QF.fire, QF.onLive, 9003) -- 9003's own group: a dirty run re-judges it
  for _ = 1, 2000 do if hit then break end; pump(1) end
  local entries, window = X.entries, false
  for _ = 1, 2000 do -- the first frame with no found unit ends the found phase; the run's end is the next frame
    local n0 = n; pump(1)
    if X.entries ~= entries then break end
    if n == n0 then window = true; break end
  end
  W.items[9003].name = name; fire("GET_ITEM_INFO_RECEIVED", 9003, true)
  Core.searchFinds = realSF
  G.debugprofilestop = dps; pump()
  local fs = entry("9003|of the Monkey").fs
  QF.db.searches, QF.db.names[9003] = keep, saved
  X.stale = true; show()
  ok(hit, "the dirty run found 9003's new entry"); ok(window, "the name came before the run's end")
  eq(fs, ",", "the new entry's Name text tested with the late name")
end)
T("explore_late_name_refind: a name arriving while a refind runs (no dirty run's entries)", function()
  local name, saved, keep = W.items[9003].name, QF.db.names[9003], QF.db.searches
  local legs = plate(); legs.name, legs.text, legs.suffixes = "Zed legs", "zzz", {}
  QF.db.searches = { plate(), legs }
  W.items[9003].name, QF.db.names[9003] = nil, nil
  X.stale = true; show()
  eq(entry("9003|of the Monkey").fs, ",2,", "nameless")
  legs.name = "Zed legs 2" -- a search edit: the next show starts a refind
  click(tab("Snipe")); click(tab("Explore")) -- no frame yet: the refind is running
  W.items[9003].name = name
  local fine, err = pcall(fire, "GET_ITEM_INFO_RECEIVED", 9003, true)
  pump()
  local fs = entry("9003|of the Monkey").fs
  QF.db.searches, QF.db.names[9003] = keep, saved
  X.stale = true; show()
  ok(fine, "the name event raised no error: " .. tostring(err))
  eq(fs, ",", "the Name text tested with the name")
end)
T("explore_late_name_pass_found: a name arriving while a whole pass runs, after its entry's found unit, before the pass's end", function()
  local name, saved, keep = W.items[9003].name, QF.db.names[9003], QF.db.searches
  local legs = plate(); legs.name, legs.text, legs.suffixes = "Zed legs", "zzz", {}
  QF.db.searches = { plate(), legs }
  W.items[9003].name, QF.db.names[9003] = nil, nil
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end -- one unit per frame
  local realSF, hit = Core.searchFinds, false
  Core.searchFinds = function(s, q, it)
    if it.sfx == "of the Monkey" and it.class == 4 and it.sub == 4 and it.name == nil then hit = true end
    return realSF(s, q, it)
  end
  X.stale = true; click(tab("Snipe")); click(tab("Explore")) -- a whole pass
  for _ = 1, 20000 do if hit then break end; pump(1) end
  local running = X.state == "running"
  W.items[9003].name = name; fire("GET_ITEM_INFO_RECEIVED", 9003, true)
  Core.searchFinds = realSF
  G.debugprofilestop = dps; pump()
  local fs = entry("9003|of the Monkey").fs
  QF.db.searches, QF.db.names[9003] = keep, saved
  X.stale = true; show()
  ok(hit, "the pass found 9003's entry while nameless"); ok(running, "before the pass's end")
  eq(fs, ",", "the entry's Name text tested with the late name")
end)
T("explore_late_name_refind_found: a name arriving while a refind runs, after its entry's found unit", function()
  local name, saved, keep = W.items[9003].name, QF.db.names[9003], QF.db.searches
  local legs = plate(); legs.name, legs.text, legs.suffixes = "Zed legs", "zzz", {}
  QF.db.searches = { plate(), legs }
  W.items[9003].name, QF.db.names[9003] = nil, nil
  X.stale = true; show()
  eq(entry("9003|of the Monkey").fs, ",2,", "nameless")
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end -- one unit per frame
  local realSF, hit = Core.searchFinds, false
  Core.searchFinds = function(s, q, it)
    if it.sfx == "of the Monkey" and it.class == 4 and it.sub == 4 and it.name == nil then hit = true end
    return realSF(s, q, it)
  end
  legs.name = "Zed legs 2" -- a search edit: the next show starts a refind
  click(tab("Snipe")); click(tab("Explore"))
  for _ = 1, 2000 do if hit then break end; pump(1) end
  W.items[9003].name = name; fire("GET_ITEM_INFO_RECEIVED", 9003, true)
  Core.searchFinds = realSF
  G.debugprofilestop = dps; pump()
  local fs = entry("9003|of the Monkey").fs
  QF.db.searches, QF.db.names[9003] = keep, saved
  X.stale = true; show()
  ok(hit, "the refind found 9003's entry while nameless")
  eq(fs, ",", "the entry's Name text tested with the late name")
end)
T("explore_late_name_dirty_repaint: a name arriving while a dirty run of another group runs repaints in the next frame, before the run's end", function()
  local name, saved = W.items[9003].name, QF.db.names[9003]
  W.items[9003].name, QF.db.names[9003] = nil, nil
  X.stale = true; show()
  selectView(2)
  local function nameRow()
    for _, r in ipairs(shownRows(page().under)) do if r.item.key == "9003|of the Monkey" then return plain(r.name.__text) end end
  end
  local before = nameRow()
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end -- one unit per frame
  within("event", nil, QF.fire, QF.onLive, 9001) -- an answer for the leather chests: a dirty run of their group
  pump(1)
  local entries = X.entries
  W.items[9003].name = name; fire("GET_ITEM_INFO_RECEIVED", 9003, true)
  pump(1)
  local row, running = nameRow(), X.entries == entries
  G.debugprofilestop = dps; pump()
  QF.db.names[9003] = saved
  X.stale = true; show()
  selectView(1)
  eq(before, "Item 9003 of the Monkey", "nameless"); ok(running, "the run still running")
  eq(row, "Templar Legplates of the Monkey", "named in the next frame")
end)
T("explore_late_name_dirty_old_rows: a name arriving while a dirty run re-judges its item tests the Name text on the rows still shown", function()
  local name, saved, keep = W.items[9003].name, QF.db.names[9003], QF.db.searches
  local legs = plate(); legs.name, legs.text, legs.suffixes = "Zed legs", "zzz", {}
  QF.db.searches = { plate(), legs }
  W.items[9003].name, QF.db.names[9003] = nil, nil
  X.stale = true; show()
  local old = entry("9003|of the Monkey")
  local fs0 = old.fs
  local clock, dps = 0, G.debugprofilestop
  G.debugprofilestop = function() clock = clock + 2.5; return clock end -- one unit per frame
  within("event", nil, QF.fire, QF.onLive, 9003) -- 9003's own group: a dirty run re-judges it
  pump(1)
  W.items[9003].name = name; fire("GET_ITEM_INFO_RECEIVED", 9003, true)
  local fs, still = old.fs, entry("9003|of the Monkey") == old
  G.debugprofilestop = dps; pump()
  QF.db.searches, QF.db.names[9003] = keep, saved
  X.stale = true; show()
  eq(fs0, ",2,", "nameless"); ok(still, "the old row still shown")
  eq(fs, ",", "the old row's Name text tested with the late name")
end)
T("explore_under_hover_no_loop: hovering an Underpriced row that is not selected repaints it once; the repaint re-opening that row's tooltip does not repaint again", function()
  local sel = under(MONKEY)
  local r
  for _, row in ipairs(shownRows(page().under)) do if row ~= sel then r = row end end
  ok(r, "a second row")
  local tip = tipOf(r) -- in the game this looped until the stack overflowed
  ok(tip:find("Sends nothing", 1, true), "its tooltip: " .. tip)
  ok(G.GameTooltip:IsOwned(r), "the hovered row owns the tooltip")
  r.__scripts.OnLeave(r)
  ok(not G.GameTooltip:IsOwned(r), "and not after it leaves")
  ok(tipOf(r):find("Sends nothing", 1, true), "a second hover works too")
  r.__scripts.OnLeave(r)
end)

T("explore_under_hover_repaints: hovering a row that is not selected gives it the fresh fair value and repaints its cells", function()
  under("9005|0")
  local v0 = entry(MONKEY).v
  W.time = NOW + 6 * 3600 + 1
  QF.fairChanged()
  local cut = QF.db.snap.F.i["9001"]
  QF.db.live.F["9001"] = { ["of the Monkey"] = W.time .. ":2:40000,41000" }
  QF.fairChanged()
  X.at = W.time
  click(tab("Snipe")); click(tab("Explore")); pump()
  local r
  for _, row in ipairs(shownRows(page().under)) do if row.item.key == MONKEY then r = row end end
  ok(r, "Monkey shown")
  ok(not r.sel.__shown, "Monkey not selected")
  local e = r.item
  eq(e.v, v0, "stale before the hover")
  tipOf(r)
  ok(e.v ~= v0, "the hover took the fresh v: " .. e.v)
  eq(plain(r.cells[3].__text), m(e.v), "and repainted the row")
  r.__scripts.OnLeave(r)
  QF.db.live.F["9001"] = nil
  QF.db.snap.F.i["9001"] = cut
  W.time = NOW
  QF.fairChanged()
  click(tab("Explore"))
end)

print(("glue_explore_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
