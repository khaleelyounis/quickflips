-- A brand-new player (QuickFlipsDB nil), from the repo root: lua5.1 tests/glue_fresh_test.lua
-- Mock WoW as in tests/glue_sell_test.lua (bags, item locations, the AH API), no fixtures, four invented bag items.
-- Session 1 drives ADDON_LOADED and the login, tooltips, /qf and each subcommand, the Next key with the AH closed, the AH
-- opening, every tab, the editor, Sell with no scan, Your auctions, the Ledger views, Options, Scan cut short, the
-- mailbox and a sold chat line. Session 2 is a /reload 20 min later from the DB session 1 saved (plain data only).
-- Each session: no Lua error, no query outside a press, no global beyond the five WoW needs, and the first-run words.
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
local ADDON = "./QuickFlips/"

-- One game session; saved: the DB text the last session wrote (nil: a first install). Returns what it saw.
local function session(saved)
  local out = {} -- the transcript: chat lines, panel text, tooltips
  local function print(s) out[#out + 1] = s end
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
  local W = { time = 1795549090, money = 10 ^ 9, ready = true, map = 1456, items = {}, bags = {}, search = {}, owned = {},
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
    local args, nargs = { ... }, select("#", ...)
    local fine, err = xpcall(function() return fn(unpack(args, 1, nargs)) end, debug.traceback)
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


  -- harness additions --------------------------------------------------------------------------------
  function M.CreateAnimationGroup(f) return newObj("AnimationGroup", nil, f) end
  function M.CreateAnimation(f) return newObj("Animation", nil, f) end
  function M.GetChildren() end
  local function tick()
    local n = 0
    for _, f in ipairs(frames) do
      local u = f.__scripts.OnUpdate
      if u and M.IsVisible(f) then n = n + 1; within("onupdate", f, u, f, 0.016) end
    end
    return n
  end
  local function settle() for _ = 1, 20000 do if tick() == 0 then return end end print("NOTE: an OnUpdate still runs after 20000 frames") end

  -- a new player's bags: invented items, none from any saved file
  local function lnk(id, name) return "|cnIQ2:|Hitem:" .. id .. "::::::::::::|h[" .. name .. "]|h|r" end
  W.items[90001] = { name = "Test Plate Leggings of the Bear", class = 4, sub = 4, inv = 7, req = 30, ilvl = 35, vendor = 500 }
  W.items[90002] = { name = "Test Cloth Gloves", class = 4, sub = 1, inv = 10, req = 20, ilvl = 25, vendor = 120 }
  W.items[90003] = { name = "Test Ore", class = 7, sub = 7, vendor = 50, stack = 20 }
  W.items[90004] = { name = "Test Bound Ring", class = 4, sub = 0, inv = 11, vendor = 100 }
  W.bags[0] = { n = 16,
    { id = 90001, link = lnk(90001, "Test Plate Leggings of the Bear"), guid = "Item-1", icon = 1 },
    { id = 90002, link = lnk(90002, "Test Cloth Gloves"), guid = "Item-2", icon = 2 },
    { id = 90003, link = lnk(90003, "Test Ore"), guid = "Item-3", icon = 3, count = 12 },
    { id = 90004, link = lnk(90004, "Test Bound Ring"), guid = "Item-4", icon = 4, bound = true } }

  -- the saved file: nil on a first install, else what the last session wrote
  G.QuickFlipsDB = saved and assert(loadstring(saved))() or nil
  if saved then W.time = W.time + 1200 end -- the /reload comes 20 min later: the scan cooldown is over
  local ns = {}
  local toc = readFile(ADDON .. "QuickFlips.toc")
  local loadErr = {}
  for line in toc:gmatch("[^\r\n]+") do
    local f = line:match("^%s*([%w_]+%.lua)%s*$")
    if f then
      local chunk = assert(loadfile(ADDON .. f))
      setfenv(chunk, env)
      local fine, err = xpcall(function() chunk("QuickFlips", ns) end, debug.traceback)
      if not fine then loadErr[#loadErr + 1] = f .. ": " .. err end
    end
  end
  local QF = ns.QF
  ctx = "test"
  W_items = W.items

  -- recording -----------------------------------------------------------------------------------------
  local errors, seenPrint = {}, 0
  local function plain(s)
    return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|A:coin%-(%a)%a*:[^|]*|a", "%1"):gsub("|A.-|a", "*"))
  end
  local function under(f, top) while f do if f == top then return true end f = f.__parent end end
  local function screen(label)
    print("== " .. label)
    for i = seenPrint + 1, #W.printed do print("  chat: " .. plain(W.printed[i])) end
    seenPrint = #W.printed
    local top = QF.panel
    if not (top and M.IsVisible(top)) then print("  (panel not shown)"); return end
    local seen = {}
    for _, f in ipairs(frames) do
      local t = rawget(f, "__text")
      if t and t ~= "" and M.IsVisible(f) and under(f, top) and f.__type ~= "EditBox" then
        local s = plain(t)
        if not seen[s] then seen[s] = true; print("  [" .. f.__type .. (f.__enabled == false and ",off" or "") .. "] " .. s) end
      end
    end
  end
  local function step(label, fn)
    local fine, err = xpcall(fn, debug.traceback)
    if not fine then errors[#errors + 1] = label .. ": " .. tostring(err); print("!! ERROR in " .. label .. ":\n" .. tostring(err)) end
    local f2, e2 = xpcall(function() screen(label) end, debug.traceback)
    if not f2 then print("!! screen dump failed: " .. tostring(e2)) end
  end
  local function slash(msg) within("slash", nil, G.SlashCmdList.QUICKFLIPS, msg) end
  local function tabBtn(k) return QF.panel.tabBar.tabs[k] end
  local function gear()
    for _, c in ipairs(calls) do
      if c.name == "Texture:SetAtlas" and c.args[1] == "questlog-icon-setting" then return c.self.__parent end
    end
  end
  local function byText(t, top)
    for _, f in ipairs(frames) do
      if (rawget(f, "__text") == t or (rawget(f, "label") and f.label.__text == t)) and M.IsVisible(f) and (not top or under(f, top)) then return f end
    end
  end
  local function tooltip(link)
    local tt = { lines = {} }
    function tt:IsForbidden() return false end
    function tt:GetItem() return "n", link end
    function tt:AddLine(s) self.lines[#self.lines + 1] = plain(s) end
    function tt:AddDoubleLine(l, r) self.lines[#self.lines + 1] = plain(l) .. " = " .. plain(r) end
    for _, h in ipairs(W.tooltipHooks) do within("tooltip", nil, h.fn, tt, { hyperlink = link }) end
    print("  tooltip " .. plain(link) .. ":\n    " .. table.concat(tt.lines, "\n    "))
  end
  local function hoverTip(f) -- a button's GameTooltip text, as tip() sets it on enter
    if not (f and f.__scripts.OnEnter) then return end
    local before = #calls
    within("hover", f, f.__scripts.OnEnter, f)
    local out = {}
    for i = before + 1, #calls do
      local c = calls[i]
      if c.name:find("^GameTooltip:Add") or c.name == "GameTooltip:SetText" then out[#out + 1] = plain(c.args[1]) .. (c.args[2] and type(c.args[2]) == "string" and (" = " .. plain(c.args[2])) or "") end
    end
    if f.__scripts.OnLeave then within("hover", f, f.__scripts.OnLeave, f) end
    print("  hover '" .. plain(rawget(f, "__text") or (rawget(f, "label") and f.label.__text) or "?") .. "': " .. table.concat(out, " | "))
  end

  -- the session -------------------------------------------------------------------------------------
  for _, e in ipairs(loadErr) do errors[#errors + 1] = e end
  step("ADDON_LOADED + login job", function() fire("ADDON_LOADED", "QuickFlips"); settle() end)
  step("PLAYER_ENTERING_WORLD", function() fire("PLAYER_ENTERING_WORLD", not saved, saved and true or false) end)
  step("tooltip, AH closed, no scan", function()
    tooltip(W.bags[0][1].link); tooltip(W.bags[0][2].link); tooltip(W.bags[0][3].link)
  end)
  step("/qf with the AH closed", function() slash("") end)
  step("/qf help", function() slash("help") end)
  step("/qf stats", function() slash("stats") end)
  step("/qf scan with the AH closed", function() slash("scan") end)
  step("/qf house", function() slash("house") end)
  step("/qf house auto", function() slash("house auto") end)
  step("/qf opt", function() slash("opt") end)
  if not saved then step("/qf opt keepdays 10", function() slash("opt keepdays 10") end) end
  step("/qf bogus", function() slash("bogus") end)
  step("/qf ledger with the AH closed", function() slash("ledger") end)
  step("/qf ledger again (closes)", function() slash("ledger") end)
  step("Next key with the AH closed", function() within("binding", nil, G.QuickFlips_Next) end)
  local closedStatus = QF.snipe and QF.snipe.status
  step("AUCTION_HOUSE_SHOW", function()
    if not G.AuctionHouseFrame then -- Blizzard_AuctionHouseUI, loaded on the first open; its Sell slot empty
      G.AuctionHouseFrame = newObj("Frame", "AuctionHouseFrame", nil, nil, "AuctionHouseFrame")
      rawset(G.AuctionHouseFrame, "ItemSellFrame", { GetItem = function() end })
    end
    fire("AUCTION_HOUSE_SHOW"); runTickers()
  end)
  local openStatus = QF.snipe and QF.snipe.status
  step("hover Scan and Next", function() hoverTip(byText("Scan", QF.panel)); hoverTip(byText("Next search", QF.panel)) end)
  step("Snipe: Next key, no saved searches", function() within("binding", nil, G.QuickFlips_Next) end)
  step("Snipe: click Next search, no saved searches", function() click(byText("Next search", QF.panel)) end)
  step("Snipe: + New search (editor)", function() click(QF.ui.pages.snipe.body.newChip) end)
  step("editor: Cancel", function() click(byText("Cancel", QF.panel)) end)
  step("Snipe: Edit search with no saved search", function() click(byText("Edit search", QF.panel)) end)
  step("back from Edit search", function() local b = byText("Cancel", QF.panel) or byText("< Snipe", QF.panel); if b then click(b) end end)
  step("tab Explore", function() click(tabBtn("explore")); runTickers() end)
  step("Explore: hover Scan now", function() hoverTip(byText("Scan now", QF.ui.pages.explore)) end)
  step("tab Price check", function() click(tabBtn("price")) end)
  step("Price check: type a bag item name, then Enter", function()
    local box = QF.ui.pages.price.lookup.box
    box.__text = "Test Cloth Gloves"
    within("click", box, box.__scripts.OnTextChanged, box, true)
    within("click", box, box.__scripts.OnEnterPressed, box)
  end)
  step("Price check: hover Check listings now", function() hoverTip(QF.ui.pages.price.check) end)
  step("tab Sell (bags, no scan)", function() click(tabBtn("sell")); advance(1); runTickers() end)
  step("Sell: the nearby check answers with no listings", function()
    W.browse, W.full = {}, true; fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); advance(1); runTickers()
  end)
  step("Sell: next item (>)", function()
    click(byText(">", QF.ui.pages.sell)); W.browse = {}; fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); advance(1); runTickers()
  end)
  step("Sell: hover Post", function() hoverTip(byText("Post", QF.ui.pages.sell)) end)
  step("Sell: Your auctions (no auctions)", function() click(byText("Your auctions", QF.panel)) end)
  step("Sell: OWNED_AUCTIONS_UPDATED, none", function() W.owned = {}; fire("OWNED_AUCTIONS_UPDATED") end)
  step("Sell: back to In your bags", function() click(byText("In your bags 3", QF.panel) or byText("In your bags", QF.panel)) end)
  step("tab Ledger", function() click(tabBtn("ledger")) end)
  step("Ledger: every view", function()
    for _, w in ipairs({ "Unsold", "Sold flips", "Totals by item" }) do
      local b = byText(w, QF.panel)
      if b then click(b); screen("Ledger view " .. w) end
    end
  end)
  step("Options (gear)", function() click(tabBtn("snipe")); click(gear()) end)
  step("Options: < Back", function() click(byText("< Back", QF.panel)) end)
  step("tooltip, AH open, no scan", function() tooltip(W.bags[0][1].link); tooltip(W.bags[0][2].link) end)
  step("press Scan", function() click(byText("Scan", QF.panel)); runTickers() end)
  step("AUCTION_HOUSE_CLOSED mid-scan", function() fire("AUCTION_HOUSE_CLOSED") end)
  step("mailbox: empty inbox", function() fire("MAIL_INBOX_UPDATE") end)
  step("chat: sold line for an item QuickFlips never saw", function()
    fire("CHAT_MSG_SYSTEM", G.ERR_AUCTION_SOLD_S:format("Test Cloth Gloves"))
  end)
  step("/qf stats at the end", function() slash("stats") end)

  -- the saved file, as WoW writes it (plain data only)
  local function ser(v, ind, seen)
    local t = type(v)
    if t == "string" then return ("%q"):format(v) elseif t ~= "table" then
      if t == "function" or t == "userdata" or t == "thread" then error("unsavable " .. t) end
      return tostring(v)
    end
    if seen[v] then error("a table saved twice (cycle or shared)") end
    seen[v] = true
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local o = { "{\n" }
    for _, k in ipairs(keys) do
      o[#o + 1] = ind .. "  [" .. (type(k) == "string" and ("%q"):format(k) or tostring(k)) .. "] = " .. ser(v[k], ind .. "  ", seen) .. ",\n"
    end
    o[#o + 1] = ind .. "}"
    return table.concat(o)
  end
  local fine, dump = pcall(ser, G.QuickFlipsDB, "", {})
  if not fine then errors[#errors + 1] = "saving QuickFlipsDB: " .. dump; dump = nil end
  local bad = {}
  local ALLOWED = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true, QuickFlips_Next = true, BINDING_HEADER_QUICKFLIPS = true,
    BINDING_NAME_QUICKFLIPS_NEXT = true }
  for _, k in ipairs(writes) do if not ALLOWED[k] then bad[#bad + 1] = k end end
  return { out = table.concat(out, "\n"), errors = errors, violations = violations, globals = bad, dump = dump and ("return " .. dump),
    QF = QF, closedStatus = closedStatus, openStatus = openStatus }
end

local function has(s, text) return s.out:find(text, 1, true) ~= nil end
local function noProblems(s)
  eq(#s.errors, 0, "Lua errors:\n" .. table.concat(s.errors, "\n"))
  eq(#s.violations, 0, "rule violations: " .. table.concat(s.violations, "; "))
  eq(#s.globals, 0, "globals beyond the five: " .. table.concat(s.globals, ", "))
  ok(s.dump, "the DB saves as plain data")
end

local s1 = session(nil)
T("first install: login, tooltips, /qf, every tab, Sell, Ledger, Options, Scan, mail: no Lua error, no rule broken", function()
  noProblems(s1)
end)
T("first install: every empty state says Scan first", function()
  ok(has(s1, "QuickFlips open the Auction House and press Scan (about a minute) to price every item."), "login: what to do")
  ok(not has(s1, "Since yesterday"), "no row of zeros at the first login")
  ok(has(s1, "Fair value = none yet: press Scan at the Auction House"), "tooltip")
  ok(has(s1, "Press Scan first (about a minute): it prices every item. Make a saved search with + New search, then click Next."),
    "Snipe card")
  ok(has(s1, "No scan yet: Scan prices every item (about a minute)"), "header")
  ok(has(s1, "Explore needs a scan"), "Explore: the no-scan card")
  ok(has(s1, "QuickFlips finds flips in a full scan of the Auction House, and you haven't scanned yet. Scan now: about a minute, "
    .. "and it can run once every 15 minutes."), "Explore: its words")
  ok(has(s1, "No scan yet: Explore finds steals and search ideas in your last full scan."), "Explore: the explainer")
  ok(has(s1, "No scan yet"), "Price check: no scan yet")
  ok(has(s1, "Open the Auction House and press Scan (about a minute); then type any item it saw."), "Price check: press Scan")
  ok(has(s1, 'No item called "Test Cloth Gloves" in your scans'), "Price check: a typed bag item, not found")
  ok(not has(s1, "Ideas") and not has(s1, "Market"), "no retired tab named anywhere")
  ok(has(s1, "No scan yet and nothing similar listed: it starts at the vendor price + 1c,"), "Sell note")
  ok(has(s1, "Press Scan, or set the price yourself."), "Sell: Scan or set it")
  ok(has(s1, "Open a mailbox to book sales"), "Ledger before any mail")
  ok(has(s1, "No sold flips in this range yet: buy in Snipe, post it in Sell, then open a mailbox"), "Ledger: Sold, Totals")
  ok(has(s1, "Nothing unsold. What you buy at the Auction House shows here until it sells."), "Ledger: Unsold")
  ok(not has(s1, "everything you bought has sold"), "no claim of past buys on a fresh install")
  ok(has(s1, "last scan sent: never"), "/qf stats")
  ok(has(s1, "defaultMaxPct 0.7 (= 70% of resale)"), "/qf help gives the units")
  ok(not has(s1, "level check") and not has(s1, "replicate level"), "no developer line in /qf stats")
  ok(not has(s1, "5% cut and"), "the cut is not a fixed 5%")
end)
T("first install: Next with the AH closed says open it; opening it clears that", function()
  eq(s1.closedStatus, "closed"); eq(s1.openStatus, nil, "the open AH is not told to open")
end)

local s2 = session(s1.dump)
T("/reload from the saved first-run DB: no Lua error, no rule broken, no login line", function()
  noProblems(s2)
  ok(not has(s2, "open the Auction House and press Scan (about"), "a reload says nothing at login")
end)
T("/reload: a saved setting wins over its default", function()
  eq(s1.QF.db.opt.keepDays, 10, "set in session 1"); eq(s2.QF.db.opt.keepDays, 10, "kept after the reload")
end)

T("first install: no star anywhere; no Good buy up to without a fair value", function()
  ok(not has(s1, "★") and not has(s1, "Passes this search's rule"), "no star")
  ok(not has(s1, "Good buy up to = "), "no Good buy up to line")
end)

-- a v2 file a day later: its sales strings
local SALES = "20775:5000,20780:6000"
local d3 = s1.dump:gsub('%["pruned"%] = %d+', '["pruned"] = 20780', 1)
d3 = d3:gsub('%["sales"%] = {\n    %["F"%] = {\n    },', '["sales"] = {\n    ["F"] = {\n      ["9001"] = "' .. SALES .. '",\n    },', 1)
local s3 = session(d3)
T("upkeep on a v2 file changes no sales string; a saved Thin rule reads as Some", function()
  noProblems(s3)
  eq(s3.QF.db.pruned, s3.QF.today(), "the upkeep ran")
  eq(s3.QF.db.sales.F["9001"], SALES, "14 days kept, the string unchanged")
  local s = { name = "Old thin", maxPct = 0.6, minProfit = 10000, minEv = "Thin" } -- the session's own steps want no search
  eq(s3.QF.ruleOf(s).minEv, "Some", "read as Some"); eq(s.minEv, "Thin", "the saved search is not changed")
end)

T("no scan in 3 days: rows say so, not too little data or suffix data (word and long)", function()
  local QF = s3.QF
  local rule, c = QF.defaultRule(), QF.ctx()
  eq(QF.marketReady(c.house), true, "the memo knows there is no fresh scan")
  local function judge(cls, newest)
    local v = QF.verdict(1000, { v = 100000, j = { r = 100000, rEv = "Some", newest = newest, cls = cls, q = 2, hk = "9001" } }, rule, c)
    eq(v.star, nil, cls .. ": no star")
    return v.gate, QF.gateWords(v.gate, v.x, rule, "word"), QF.gateWords(v.gate, v.x, rule, "long")
  end
  for _, case in ipairs({ { "unknown", 100000, "unknown" }, { "good", nil, "evidence" }, { "good", 100000, "known" } }) do
    local g, w, l = judge(case[1], case[2])
    eq(g, case[3]); eq(w, "no recent scan", g .. " word"); eq(l, "no scan in the last 3 days", g .. " long")
  end
  local g, w = judge("none", 100000)
  eq(g, "suffix"); eq(w, "no good suffix", "a missing suffix is still the reason")
  eq(QF.gateWords("known", { fresh = true }, rule, "long"), "too few days of supply history")
end)

print(("glue_fresh_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
