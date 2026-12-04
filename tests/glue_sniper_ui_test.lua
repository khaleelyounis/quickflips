-- Worker B glue test (Lua 5.1), from the repo root: lua5.1 tests/glue_sniper_ui_test.lua
-- Loads the real Core.lua, Sniper.lua and UI.lua into a mock WoW. Every mock API call (C_*, globals,
-- frame methods, pcall, QF.* stubs for Data.lua/Scan.lua) is recorded in `calls`. Exit code 1 on failure.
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

-- call log -------------------------------------------------------------------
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

-- mock frames (mock state lives in __ fields so it never clashes with the addon's own fields)
local S = { ready = true, money = 10 ^ 9, time = 1000, browse = {}, search = {}, keyInfo = {}, items = {},
  timers = {}, tickers = {}, printed = {}, hasTransmog = false, ms = 0, tick = 0 }
local frames = {}
local M = {}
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
function M.SetSearchText(f, t) f.__search = t; return S.buyTab end -- AuctionHouseFrameMixin's: true only in a Buy mode
function M.SetFocus(f) S.focus = f end
function M.ClearFocus(f) -- as in game: losing focus fires OnEditFocusLost
  if S.focus == f then S.focus = nil; if f.__scripts.OnEditFocusLost then f.__scripts.OnEditFocusLost(f) end end
end
function M.SetPoint(f, ...) f.__points = f.__points or {}; f.__points[#f.__points + 1] = { ... } end
function M.ClearAllPoints(f) f.__points = {} end
function M.LockHighlight(f) f.__locked = true end
function M.SetFrameStrata(f, s) f.__strata = s end
function M.UnlockHighlight(f) f.__locked = false end
function M.SetTexture(f, t) f.__tex = t end
function M.SetAtlas(f, a) f.__atlas = a end
function M.SetFontObject(f, font) f.__font = font end
function M.SetVertexColor(f, ...) f.__vc = { ... } end
function M.IsOwned(f, owner) return S.tipOwner == owner end
function M.SetWidth(f, w) f.__w = w end
function M.SetSize(f, w, h) f.__w, f.__h = w, h or w end
function M.SetHeight(f, h) f.__h = h end
function M.SetTextColor(f, r, g, b) f.__tc = { r, g, b } end
function M.SetAlpha(f, a) f.__alpha = a end
function M.GetStringHeight(f) return f.__text and f.__text ~= "" and 24 or 0 end -- two lines of a small font

local Obj, newObj = {}
function M.GetFontString(f) f.__fs = f.__fs or newObj("FontString", nil, f); if f.__type ~= "FontString" and rawget(f, "__text") then f.__fs.__text = f.__text end return f.__fs end
function newObj(otype, name, parent, tpl, label)
  local o = setmetatable({ __type = otype, __name = name, __parent = parent, __template = tpl, __label = label or otype,
    __scripts = {}, __events = {}, __shown = true, __enabled = true }, Obj)
  frames[#frames + 1] = o
  return o
end
function M.CreateFontString(f, name, layer, tpl) return newObj("FontString", name, f, tpl) end
function M.CreateTexture(f, name, layer, tpl) return newObj("Texture", name, f, tpl) end
Obj.__index = function(o, k) -- any CamelCase method exists and is recorded
  if type(k) ~= "string" or not k:match("^%u") then return nil end
  return function(self, ...)
    calls[#calls + 1] = { name = rawget(self, "__label") .. ":" .. k, args = { ... }, self = self }
    if M[k] then return M[k](self, ...) end
  end
end

local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.__events[event] and f.__scripts.OnEvent then f.__scripts.OnEvent(f, event, ...) end
  end
end
local function find(pred)
  for _, f in ipairs(frames) do if pred(f) then return f end end
end
local function click(f) f.__scripts.OnClick(f, "LeftButton", false) end

-- mock WoW globals -----------------------------------------------------------
local G = {
  string = string, table = table, math = math, pairs = pairs, ipairs = ipairs, tonumber = tonumber, tostring = tostring,
  type = type, select = select, next = next, unpack = unpack, error = error, assert = assert,
  setmetatable = setmetatable, getmetatable = getmetatable, rawget = rawget, rawset = rawset,
}
G.Enum = {
  AuctionHouseFilter = { UncollectedOnly = 1, PoorQuality = 6, CommonQuality = 7, UncommonQuality = 8, RareQuality = 9, EpicQuality = 10 },
  AuctionHouseSortOrder = { Price = 0, Buyout = 4 },
  ItemClass = { Weapon = 2, Armor = 4, Recipe = 9, Miscellaneous = 15 },
  ItemArmorSubclass = { Generic = 0, Cloth = 1, Leather = 2, Mail = 3, Plate = 4, Shield = 6 }, -- forever's values
  InventoryType = { IndexHeadType = 1, IndexNeckType = 2, IndexShoulderType = 3, IndexChestType = 5, IndexWaistType = 6,
    IndexLegsType = 7, IndexFeetType = 8, IndexWristType = 9, IndexHandType = 10, IndexFingerType = 11, IndexTrinketType = 12,
    IndexCloakType = 16, IndexRobeType = 20, IndexHoldableType = 23 },
}
G.SOUNDKIT = { RAID_WARNING = 8959 }
G.ITEM_QUALITY_COLORS = { [2] = { hex = "|cff1eff00", r = 0.1, g = 1, b = 0 }, [3] = { hex = "|cff0070dd", r = 0, g = 0.4, b = 0.9 },
  [4] = { hex = "|cffa335ee", r = 0.6, g = 0.2, b = 0.9 } }
G.UIParent = newObj("Frame", "UIParent", nil, nil, "UIParent")
G.GameTooltip = newObj("Frame", "GameTooltip", nil, nil, "GameTooltip")
G.AuctionHouseFrame = newObj("Frame", "AuctionHouseFrame", nil, nil, "AuctionHouseFrame")

local API = {
  C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return S.ready end,
    SendBrowseQuery = function() end,
    GetBrowseResults = function() return S.browse end,
    SendSearchQuery = function() end,
    GetNumItemSearchResults = function() return #S.search end,
    GetItemSearchResultInfo = function(_, i) return S.search[i] end,
    GetItemKeyInfo = function(k) return S.keyInfo[k.itemID] end,
    PlaceBid = function() end,
    RequestMoreBrowseResults = function() end,
    HasFullBrowseResults = function() return S.full ~= false end, -- complete unless a test says otherwise
  },
  C_Item = {
    GetItemInfo = function(id)
      local it = S.items[id]
      if it then return it.name, nil, nil, nil, nil, nil, nil, nil, nil, nil, it.vendor end
    end,
    GetItemQualityByID = function() return 2 end,
    GetItemIconByID = function(id) return 1000 + id end,
    GetItemSubClassInfo = function(class, sub) return class == 4 and ({ [0] = "Miscellaneous", [1] = "", [4] = "Plate", [6] = "Shields" })[sub] end,
    GetItemInfoInstant = function(id) local it = S.items[id]; if it then return id, "", "", "", 0, it.class or 4, 0 end end,
    GetItemInventoryTypeByID = function(id) return S.items[id] and S.items[id].inv end,
    GetItemInventorySlotInfo = function(inv) return ({ [1] = "Head", [6] = "Waist", [7] = "Legs", [16] = "Back" })[inv] end,
  },
  C_TransmogCollection = { PlayerHasTransmogByItemInfo = function() return S.hasTransmog end },
  C_Timer = {
    After = function(sec, fn) S.timers[#S.timers + 1] = { sec = sec, fn = fn } end,
    NewTicker = function(sec, fn)
      local t = { sec = sec, fn = fn }
      t.Cancel = rec("ticker:Cancel", function() t.cancelled = true end)
      S.tickers[#S.tickers + 1] = t
      return t
    end,
  },
}
for nsName, t in pairs(API) do
  G[nsName] = {}
  for k, fn in pairs(t) do G[nsName][k] = rec(nsName .. "." .. k, fn) end
end
local GLOBAL_FN = {
  CreateFrame = function(otype, name, parent, tpl)
    local o = newObj(otype, name, parent, tpl)
    if tpl == "BasicFrameTemplateWithInset" then -- the template's parts the addon uses
      o.TitleText, o.CloseButton = newObj("FontString", nil, o, nil, "TitleText"), newObj("Button", nil, o, nil, "CloseButton")
    end
    return o
  end,
  date = function(fmt, t) return os.date("!" .. fmt, t) end,
  GetTime = function() return S.time end,
  debugprofilestop = function() S.ms = S.ms + S.tick; return S.ms end, -- tick 0: never yields
  GetMoney = function() return S.money end,
  GetMoneyString = function(c) return c .. "c" end,
  GetBindingKey = function() return S.bindKey end,
  IsShiftKeyDown = function() return S.shift end,
  PlaySound = function() end,
  print = function(...) S.printed[#S.printed + 1] = table.concat({ ... }, " ") end,
  pcall = pcall,
}
for k, fn in pairs(GLOBAL_FN) do G[k] = rec(k, fn) end
local API_FNS = {} -- every C_* function as the mock built it, to prove the addon never replaces one
for nsName in pairs(API) do for k, fn in pairs(G[nsName]) do API_FNS[nsName .. "." .. k] = fn end end

local writes = {}
local env = setmetatable({}, {
  __index = function(_, k)
    local v = G[k]
    if v == nil then error("read unknown global " .. tostring(k), 2) end
    return v
  end,
  __newindex = function(_, k, v) writes[#writes + 1] = k; G[k] = v end,
})

-- load Core, then worker A's contract as stubs, then the files under test
local ns = {}
local function load(f)
  local chunk = assert(loadfile(ADDON .. f))
  setfenv(chunk, env)
  chunk("QuickFlips", ns)
end
load("Core.lua")
local Core = ns.Core

-- Data.lua's fair-value contract, stubbed: MARKET[h key] = a fair value with Some evidence from 6 similar items,
-- or { v, ev, wm, wo, ns, vary }; nothing: no price. Verdicts are the real Core.verdict, with a 100c deposit.
local MARKET = {}
local ahCallbacks = {}
local db = { v = 1, lastScan = 0, house = "auto", names = {},
  opt = { cut = { F = 0.05, G = 0.15 }, k = { 0.05, 0.20, 0.60 }, goblinDepositMult = 5, keepDays = 30,
    defaultMaxPct = 0.6, defaultMinProfit = 10000, sound = true, dailyCap = 0, itemCap = 0, tiedCap = 0, dealChat = 1,
    alert = 1, loginSummary = 1, size = 1, dock = true, sim = 3, sellDur = 2 },
  h = { F = {}, G = {} }, sold = { F = {}, G = {} }, keymap = {}, log = {}, searches = {}, sfxId = {} }
local QF = { db = db, ahOpen = false }
ns.QF = QF
-- geometry: the screen (UIParent units) and the panel's own edges, in UIParent units (S.top, S.right, S.left);
-- the panel reads them in its own scaled units, as GetTop does in game
S.uiW, S.uiH = 2133, 1200
function M.SetScale(f, s) f.__scale = s end
function M.GetScale(f) return f.__scale or 1 end
function M.GetWidth(f) if f == G.UIParent then return S.uiW end return f.__w end
function M.GetHeight(f) if f == G.UIParent then return S.uiH end return f.__h end
local function edgeOf(k) return function(f) if f == QF.panel and S[k] then return S[k] / (f.__scale or 1) end end end
M.GetLeft = edgeOf("left")
local topOf = edgeOf("top")
function M.GetTop(f) -- as in game: a clamped panel is lifted until its bottom and the tab bar (34 below) are on screen
  local t = topOf(f)
  if t and f == QF.panel and f.__clamped then t = math.max(t, 620 + 34) end
  return t
end
function M.SetClampedToScreen(f, v) f.__clamped = v end
local rightOf = edgeOf("right")
function M.GetRight(f) -- as in game: a clamped panel is pulled back on screen, so its right edge never passes the screen's
  local r = rightOf(f)
  if r and f.__clamped then r = math.min(r, S.uiW / (f.__scale or 1)) end
  return r
end
function M.GetStringWidth(f) return #(tostring(f.__text or "")) * 6 end
function M.HasFocus(f) return S.focus == f end
local function hooks() return setmetatable({}, { __call = function(t, fn) t[#t + 1] = fn end }) end
QF.onScanDone, QF.onLog, QF.onMarket = hooks(), hooks(), hooks()
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
local STUBS = {
  onAH = function(fn) ahCallbacks[#ahCallbacks + 1] = fn end,
  keyFromLink = function(link) return Core.keyFromLink(link) end,
  sfxOfKey = function(key) return S.sfxOf and key and S.sfxOf[key] end, -- Data.lua's: a link key's learned suffix
  house = function() return "F" end,
  cut = function() return 0.05 end,
  scanState = function() return S.scan or { running = false, nextIn = 0 } end,
  startScan = function() end,
  fair = function(hk, id, c, price, fx)
    local m = MARKET[hk]
    if type(m) == "number" then m = { v = m } end
    local f = { st = S.stats and S.stats[hk] or { str = 0.5 }, has = m ~= nil, nm = 0, no = 0, ns = 0, wm = 0, wo = 0, ws = 0, gear = true }
    if m then
      f.v, f.ev, f.vary = m.v, m.ev or "Some", m.vary
      f.wm, f.nm, f.wo, f.no, f.ws, f.ns = m.wm or 6, m.wm or 6, m.wo or 0, m.wo or 0, (m.ns or 0) * 3, m.ns or 0
      -- the judge's facts (Data.lua's f.j): the resale is the fair value, a sale at it, one copy listed; m.r, m.newest
      -- (false: no sale), m.copies override; m.depth is passed on, and no gate reads it (V043 G)
      if f.v then
        f.r, f.rEv = m.r == nil and f.v or m.r or nil, m.rEv or f.ev -- m.r false: no resale
        f.j = { r = f.r, rEv = f.rEv, newest = m.newest ~= false and (m.newest or f.r) or nil, q = 2, cls = "good",
          depth = m.depth, copies = m.copies or 1, hk = hk }
      end
    end
    f.name = fx and fx.sfx == "?" and not (m and m.suffixed) and "0" or fx and fx.sfx -- "?" only on an item with suffixes
    if not f.v and c.noScan then f.why = "noscan" end
    return f
  end,
  verdict = function(price, f, rule, c, vendor) -- Data.lua's terms: the market memo read unless S.reading
    return Core.verdict(price, f, rule, { cut = 0.05, deposit = 100, str = f.st.str, vendor = vendor, nosfx = f.name == "?",
      m = { ready = not S.reading, fresh = not S.noScan, s0 = { known = true }, s1 = {} } })
  end,
  gateWords = function(g, x, rule, form) -- Data.lua's (tested in glue_integration_test): the word form, "(long)" after
    local W = { reading = "reading your last scan", listed = "too many copies", evidence = "too little data",
      known = "too little data", flooded = "flooded", profit = "under your " .. Core.goldText(rule.minProfit or 0) .. " minimum",
      vendor = "vendor price",
      price = (rule.maxPct or 0) > 0 and ("over your " .. math.floor(rule.maxPct * 100 + 0.5) .. "% limit") or "above resale" }
    return (W[g] or g) .. (form == "long" and " (long)" or "")
  end,
  resaleWords = function(x) return x.V and x.V < x.r and "newest sale" or "resale" end,
  ruleOf = function(s) return { maxPct = s.maxPct or 0, minProfit = s.minProfit or 0, minEv = s.minEv or "Some", vendor = s.vendor } end,
  factsFor = function(id, k, q)
    local it = S.items[id] or {}
    return { class = it.class or 4, sub = it.sub, inv = it.inv, q = q or it.q or 2, req = it.req,
      ilvl = k and (k.itemLevel or 0) > 0 and k.itemLevel or it.ilvl, vendor = it.vendor, cold = it.cold }
  end,
  fairSources = function(f, long) -- Data.lua's (tested in glue_data_scan_test), its layered words; long: "(long)" after
    local p = {}
    if f.wm > 0 then p[#p + 1] = plural(f.nm, "similar item") end
    if f.wo > 0 then p[#p + 1] = plural(f.no, "listing") end
    if f.ws > 0 then p[#p + 1] = plural(f.ns, "sale") end
    return table.concat(p, ", ") .. (f.vary and ", prices vary a lot" or "") .. (long and " (long)" or "")
  end,
  fairWhy = function(f) -- Data.lua's words for the three cases
    return f.why == "noscan" and "No price · no scan yet" or f.why == "vary" and "No price: prices vary a lot" or "No price: too few prices"
  end,
  learnSuffix = function(name, base, isVariant, key, sfx) -- Data.lua's sfxId part
    local s = name and Core.suffixOf(name, base, isVariant)
    if s and sfx and sfx > 0 then db.sfxId[sfx] = s end
  end,
  ctx = function() return { house = "F", today = 1, copperOK = true, noScan = S.noScan } end,
  today = function() return 1 end, -- Data.lua's server day, as ctx's
  suffixes = function() return S.sfx or {} end, -- Data.lua's A-Z union of seen and saved suffixes
  ledger = function() return { byName = S.byName or {}, hold = { tiedUp = S.tiedUp or 0 } } end, -- Mail.lua's cached build
  spentToday = function() return S.spent or 0 end, -- Data.lua's sum of today's buys
  money = function(c, mode) return Core.moneyText(c, mode) end, -- Data.lua's, in colour-blind letters
  now = function() return S.now or 1764000000 end,
  fairChanged = function() end,
}
for k, fn in pairs(STUBS) do QF[k] = rec("QF." .. k, fn) end

load("Sniper.lua")
load("UI.lua")

local function setAH(open)
  QF.ahOpen = open
  for _, fn in ipairs(ahCallbacks) do fn(open) end
end
-- browse results arrive, then frames render until judging is done
local function browse()
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  for _ = 1, 1000 do
    local f
    for _, x in ipairs(frames) do if x.__scripts.OnUpdate then f = x end end
    if not f then return end
    f.__scripts.OnUpdate(f, 0.016)
  end
  error("judging never finished")
end
local function search(t)
  local s = { name = "S", text = "", classes = {}, qualities = { 2, 3 }, minLevel = 0, maxLevel = 0, ilvlMin = 0,
    ilvlMax = 0, maxPct = 0.6, minProfit = 10000, suffixes = {}, uncollected = false, vendor = true, sound = true, rotate = true }
  for k, v in pairs(t) do s[k] = v end
  return s
end
local function key(id, lvl, sfx) return { itemID = id, itemLevel = lvl or 0, itemSuffix = sfx or 0, battlePetSpeciesID = 0 } end
local function browseRow(id, min, extra)
  extra = extra or {}
  return { itemKey = key(id, extra.lvl, extra.sfx), minPrice = min, totalQuantity = extra.qty or 1, containsOwnerItem = extra.own or false }
end
local function ids(list)
  local t = {}
  for i, d in ipairs(list) do t[i] = d.row.itemKey.itemID end
  return table.concat(t, ",")
end
local function rowIDs() return ids(QF.snipe.rows) end
local function leftIDs() return ids(QF.snipe.left) end
local function judge() -- frames render until judging is done
  for _ = 1, 1000 do
    local f
    for _, x in ipairs(frames) do if x.__scripts.OnUpdate then f = x end end
    if not f then return end
    f.__scripts.OnUpdate(f, 0.016)
  end
  error("judging never finished")
end
local function added(list) -- the next page arrives (S.full: whether it is the last)
  fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", list)
  judge()
end
local function requests() -- every server request the mock counts
  local n = 0
  for _, c in ipairs(calls) do
    if c.name:find("^C_AuctionHouse%.") and (c.name:find("Send") or c.name:find("RequestMore") or c.name:find("Replicate")
      or c.name:find("QueryOwned") or c.name:find("PlaceBid")) then n = n + 1 end
  end
  return n
end

-- tests ----------------------------------------------------------------------
T("Next: one SendBrowseQuery per press, none when closed, busy or empty; rotation wraps", function()
  db.searches = { search { name = "A", uncollected = true, classes = { 4, { class = 2, sub = 7 } } },
    search { name = "B", rotate = false }, search { name = "C" } }
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.SendBrowseQuery"), 0, "closed AH sends nothing")
  eq(QF.snipe.status, "closed", "status")
  setAH(true)
  S.ready = false
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.SendBrowseQuery"), 0, "busy sends nothing")
  eq(QF.snipe.status, "busy", "status")
  eq(QF.snipe.i, 0, "busy leaves the rotation alone")
  S.ready = true
  local order = {}
  for n = 1, 3 do
    G.QuickFlips_Next()
    eq(count("C_AuctionHouse.SendBrowseQuery"), n, "one query per press")
    order[n] = QF.snipe.current.name
  end
  eq(table.concat(order), "ACA", "rotation skips rotate=false and wraps")
  local q = lastCall("C_AuctionHouse.SendBrowseQuery").args[1]
  eq(lastCall("C_AuctionHouse.SendBrowseQuery").n, 1, "the query alone, not searchQuery's slot check too")
  eq(q.searchString, "", "searchString")
  eq(q.sorts[1].sortOrder, 0, "sort by Price")
  eq(q.sorts[1].reverseSort, false, "ascending")
  eq(#q.filters, 3, "two qualities + uncollected")
  eq(q.filters[1], 8, "Uncommon")
  eq(q.filters[2], 9, "Rare")
  eq(q.filters[3], 1, "UncollectedOnly")
  eq(q.itemClassFilters[1].classID, 4, "class")
  eq(q.itemClassFilters[2].classID, 2, "subclass entry class")
  eq(q.itemClassFilters[2].subClassID, 7, "subclass entry sub")
  eq(QF.snipe.waiting, "browse", "waiting")
  db.searches = {}
  G.QuickFlips_Next()
  eq(QF.snipe.status, "none", "no searches")
  eq(count("C_AuctionHouse.SendBrowseQuery"), 3, "none sends nothing")
end)

T("every row is listed with a value or a reason: ★ by profit, ☆, % of fair, then no price; NEW only on a first look", function()
  db.searches = { search { name = "D" } }
  MARKET["100"], MARKET["101"], MARKET["102"], MARKET["104"] = 100000, 100000, 100000, 200000
  MARKET["105"] = { v = 100000, ev = "Thin", wm = 4 }
  S.items[103] = { name = "Junk", vendor = 5000 }
  S.keyInfo[100] = { itemName = "Pants of the Monkey", quality = 2, isEquipment = true }
  S.browse = { browseRow(100, 20000), browseRow(101, 90000), browseRow(102, 1000, { own = true }),
    browseRow(103, 3000), browseRow(104, 50000), browseRow(105, 30000), browseRow(106, 5000) }
  local sounds = count("PlaySound")
  G.QuickFlips_Next()
  browse()
  local st = QF.snipe
  eq(st.waiting, nil, "waiting cleared"); eq(st.owned, true, "Snipe's browse"); eq(st.page, 1)
  eq(rowIDs(), "104,100,103,105,101,106", "★ by profit (the vendor flip 103 too), ☆ 105, 101 at 90%, 106 without a price")
  eq(leftIDs(), "102", "your own listing is left out, not dropped")
  local by = {}
  for _, d in ipairs(st.rows) do by[d.id] = d end
  eq(by[104].v.star, "full"); eq(by[104].v.sort, 190000 - 100 - 50000, "sorted by profit")
  eq(by[103].v.star, "full"); eq(by[103].v.flipProfit, 2000, "a vendor flip with the search's vendor rule")
  eq(by[105].v.star, nil, "Thin evidence: no star"); eq(by[105].v.why, "evidence", "too little data, still listed")
  eq(by[101].v.why, "price"); eq(by[106].v.why, "noprice")
  eq(st.left[1].left, "own")
  local n = st.n
  eq(n.found .. "|" .. n.match .. "|" .. n.priced .. "|" .. n.deals .. "|" .. n.left.own, "7|6|4|3|1", "the funnel counts")
  eq(st.lastDeals.D, 3, "the search's deals kept for its chip pill")
  for _, d in ipairs(st.all) do eq(d.isNew, true, "first look: new") end
  eq(by[100].name, "Pants of the Monkey", "name from item key info"); eq(by[103].name, "Junk", "else the item's own")
  eq(count("PlaySound"), sounds + 1, "sound on new ★ deals"); eq(lastCall("PlaySound").args[1], 8959, "raid warning")
  G.QuickFlips_Next()
  browse()
  eq(rowIDs(), "104,100,103,105,101,106", "the same on the second look")
  for _, d in ipairs(st.all) do eq(d.isNew, false, "an unchanged second look is not new") end
  eq(count("PlaySound"), sounds + 1, "no sound without new deals")
end)

T("left out by reason: item level, other suffix, no suffix, commodity, no buyout; suffix by id; a loading row is listed unstarred", function()
  db.searches = { search { name = "E", ilvlMin = 50, ilvlMax = 70, suffixes = { "of the Monkey" }, vendor = false } }
  for id = 200, 209 do MARKET[tostring(id)] = 100000 end
  MARKET["204"] = nil
  S.items[204] = { name = "Vendor thing", vendor = 9000 }
  S.keyInfo[201] = { itemName = "Pants of the Bear", quality = 2 }
  S.keyInfo[202] = { itemName = "Pants of the Monkey", quality = 2 }
  S.keyInfo[204] = { itemName = "Vendor thing of the Monkey", quality = 2 }
  S.keyInfo[205] = { itemName = "Potion of the Monkey", quality = 2, isCommodity = true }
  S.keyInfo[199] = { itemName = "Plain Robe", quality = 2 }
  db.sfxId[14332], db.sfxId[14334] = "of the Monkey", "of the Knight" -- learned earlier: names not loaded yet
  S.browse = { browseRow(199, 1000, { lvl = 60 }), browseRow(200, 1000, { lvl = 40 }), browseRow(201, 1000, { lvl = 60, sfx = 7 }), browseRow(202, 1000, { lvl = 60, sfx = 8 }),
    browseRow(203, 1000, { lvl = 60 }), browseRow(204, 1000, { lvl = 60, sfx = 9 }), browseRow(205, 1000, { lvl = 60 }),
    browseRow(206, 0, { lvl = 60 }), browseRow(207, 1000, { lvl = 60, sfx = 14333 }), browseRow(208, 1000, { lvl = 60, sfx = 14332 }),
    browseRow(209, 1000, { lvl = 60, sfx = 14334 }), browseRow(198, 1000, { lvl = 71 }), browseRow(197, 1000, { lvl = 70, sfx = 14332 }),
    browseRow(196, 90000, { lvl = 50, sfx = 14332 }) } -- 196 at the search's lowest item level: kept
  MARKET["197"], MARKET["196"] = 100000, 100000
  G.QuickFlips_Next()
  browse()
  local st = QF.snipe
  -- the loading row (1% of fair, a deal were it decided) sorts by its % among the non-deals: before 196 at 90%
  eq(rowIDs(), "197,202,208,207,196,204", "the name match and the id matches starred (197 at the top item level), the loading row, 196 over the limit, the vendor flip with vendor off")
  local by = {}
  for _, d in ipairs(st.all) do by[d.id] = d end
  eq(by[208].v.star, "full", "of the Monkey by its itemSuffix id, before its name loads")
  eq(by[208].name, "Item 208 of the Monkey", "the id's suffix after the item's name (here not cached either)")
  eq(by[207].loading, true); eq(by[207].v.star, nil, "undecided: never starred"); eq(by[207].v.why, "loading")
  eq(by[204].v.star, nil, "a vendor flip with the search's vendor flag off"); eq(by[204].v.why, "noprice")
  eq(leftIDs(), "206,198,199,200,201,203,205,209", "by price")
  eq(by[200].left, "ilvl"); eq(by[198].left, "ilvl", "over the search's top item level")
  eq(by[201].left, "suffix"); eq(by[201].sfx, "of the Bear", "its suffix from its name")
  eq(by[203].left, "nosuffix", "no name and itemSuffix 0: no suffix"); eq(by[205].left, "commodity"); eq(by[206].left, "nobuy")
  eq(by[199].left, "nosuffix", "a known plain name and itemSuffix 0: no suffix")
  eq(by[209].left, "suffix"); eq(by[209].sfx, "of the Knight", "another suffix by its id")
  local L = st.n.left
  eq(L.suffix .. L.nosuffix .. L.own .. L.ilvl .. L.commodity .. L.nobuy, "220211", "counts by reason")
  eq(by[201].v.star, nil, "a left-out row is never starred")
  db.sfxId = {}
end)

T("browse rows learn suffixes and their ids only when itemSuffix > 0 and the name is known; no extra API call", function()
  db.searches = { search { name = "L", suffixes = { "of the Monkey" } } }
  S.keyInfo[210] = { itemName = "Pants of the Bear", quality = 2 }   -- a suffix variant, left out by the search
  S.keyInfo[211] = { itemName = "Robe of Power", quality = 2 }       -- itemSuffix 0: a plain name, not learned
  S.keyInfo[212] = nil                                               -- name not known yet
  local rows = { browseRow(210, 1000), browseRow(211, 1000), browseRow(212, 1000) }
  rows[1].itemKey.itemSuffix, rows[3].itemKey.itemSuffix = 7, 9
  S.browse = rows
  local learned, infos = count("QF.learnSuffix"), count("C_AuctionHouse.GetItemKeyInfo")
  G.QuickFlips_Next()
  browse()
  eq(count("QF.learnSuffix"), learned + 1, "one learn")
  local c = lastCall("QF.learnSuffix").args
  eq(c[1], "Pants of the Bear", "the row's name"); eq(c[2], nil, "no base"); eq(c[3], true, "a known variant"); eq(c[5], 7, "its id")
  eq(count("C_AuctionHouse.GetItemKeyInfo"), infos + 6, "per row: one read for the ownership check, one for judging")
  db.sfxId = {}
end)

T("a big browse batch is judged in 5 ms slices after the event frame; a new press cancels it, an AH close does not", function()
  setAH(true)
  S.ready, S.tick = true, 1 -- each clock read costs 1 ms, so one slice judges 5 rows
  db.searches = { search { name = "J" }, search { name = "K" } }
  QF.snipe.i = 0
  S.browse = {}
  for id = 300, 311 do MARKET[tostring(id)] = 100000; S.browse[#S.browse + 1] = browseRow(id, 1000) end
  local function updater() return find(function(x) return x.__scripts.OnUpdate ~= nil end) end
  G.QuickFlips_Next() -- J
  local judged, ctxs = count("QF.fair"), count("QF.ctx")
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(count("QF.fair"), judged, "the event frame judges nothing")
  local f = updater()
  assert(f, "judging runs on OnUpdate")
  eq(QF.snipe.status, "query", "still searching")
  f.__scripts.OnUpdate(f, 0.016)
  eq(count("QF.fair"), judged + 5, "one 5 ms slice")
  f.__scripts.OnUpdate(f, 0.016)
  eq(QF.snipe.status, "query", "second slice")
  f.__scripts.OnUpdate(f, 0.016)
  eq(QF.snipe.status, "done", "third slice finishes")
  eq(#QF.snipe.rows, 12, "every row judged once")
  eq(count("QF.fair"), judged + 12, "no row judged twice")
  eq(count("QF.ctx"), ctxs + 1, "one ctx for the batch, not one per row")
  eq(updater(), nil, "OnUpdate cleared when done")
  G.QuickFlips_Next() -- K, judged in part
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  updater().__scripts.OnUpdate(updater(), 0.016)
  assert(updater(), "K mid-batch")
  G.QuickFlips_Next() -- J again
  eq(updater(), nil, "a new press drops the unfinished batch")
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  assert(updater(), "J mid-batch")
  updater().__scripts.OnUpdate(updater(), 0.016) -- 5 of the 12 judged
  setAH(false)
  assert(updater(), "closing the AH keeps the batch: judging only reads")
  judge() -- frames go on rendering with the AH closed
  eq(#QF.snipe.rows, 12, "none of J's rows lost"); eq(QF.snipe.n.found .. "|" .. QF.snipe.n.match, "12|12", "and all counted")
  eq(QF.snipe.replaced, nil, "J was complete: nothing to run again")
  setAH(true)
  G.QuickFlips_Next() -- K again
  browse()
  eq(#QF.snipe.rows, 12, "K finished")
  for _, d in ipairs(QF.snipe.rows) do eq(d.isNew, true, "the dropped K batch never became 'seen'") end
  -- a row click while a batch is judged keeps its own status
  local d = QF.snipe.rows[1]
  G.QuickFlips_Next() -- J
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  QF.openDeal(d)
  eq(QF.snipe.status, "opening", "row click mid-batch")
  browse()
  eq(QF.snipe.status, "opening", "finishing the batch does not hide the row click")
  eq(QF.snipe.itemKey, d.row.itemKey, "and its page 1 arriving keeps the item search's wait")
  QF.snipe.itemKey = nil
  d = QF.snipe.rows[1]
  G.QuickFlips_Next() -- K
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  S.ready = false
  QF.openDeal(d)
  eq(QF.snipe.status, "busy", "refused row click mid-batch")
  browse()
  eq(QF.snipe.status, "busy", "finishing the batch does not hide the refusal")
  S.ready = true
  G.QuickFlips_Next() -- J
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  setAH(false)
  eq(QF.snipe.status, nil, "closing the AH mid-batch clears 'searching...'")
  setAH(true)
  G.QuickFlips_Next() -- K
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  updater().__scripts.OnUpdate(updater(), 0.016)
  local twelve = S.browse
  S.browse = { browseRow(300, 1000), browseRow(301, 1000) } -- K's page 1 again, mid-batch: the half-judged one is dropped
  browse()
  eq(rowIDs(), "300,301", "only the new page's rows"); eq(QF.snipe.n.found, 2)
  S.browse = twelve
  -- a row bought while it still waits in the queue is never judged back into the lists
  G.QuickFlips_Next()
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  QF.snipeDrop("311:0:0:0")
  judge()
  eq(#QF.snipe.rows, 11); eq(QF.snipe.byKey["311:0:0:0"], nil); eq(QF.snipe.n.found, 11)
  S.tick = 0
end)

T("a failed or dropped query stops the wait; a browse that does not fit the query is never judged", function()
  db.searches = { search { name = "F", classes = { 4 } } }
  MARKET["300"] = 100000
  S.items[390] = { class = 2 } -- a weapon: not from an armor search
  for _, e in ipairs({ "AUCTION_HOUSE_BROWSE_FAILURE", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" }) do
    G.QuickFlips_Next()
    eq(QF.snipe.waiting, "browse", "waiting")
    fire(e)
    eq(QF.snipe.waiting, nil, e .. " clears the wait")
    eq(QF.snipe.status, "busy", "status")
    S.browse = { browseRow(390, 1000) } -- e.g. Blizzard's own Weapons category
    local fair = count("QF.fair")
    browse()
    eq(count("QF.fair"), fair, "foreign results are not judged after " .. e)
    eq(QF.snipe.owned, false, "not Snipe's")
  end
  S.browse = { browseRow(300, 1000) } -- an armor row: it fits, so it is taken as the search's page 1 (by design)
  browse()
  eq(QF.snipe.owned, true); eq(rowIDs(), "300")
  QF.snipe.waiting = "more"
  fire("AUCTION_HOUSE_BROWSE_FAILURE")
  eq(QF.snipe.waiting, nil, "a page request that failed stops its wait too")
  QF.snipe.waiting, QF.snipe.itemKey = "more", key(300) -- a page and a row click's item search on their way
  fire("AUCTION_HOUSE_BROWSE_FAILURE")
  eq(QF.snipe.waiting, nil); eq(QF.snipe.itemKey ~= nil, true, "a browse failure leaves the item search waiting")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  eq(QF.snipe.itemKey, nil, "a dropped message may be the item search: its wait stops too"); eq(QF.snipe.status, "busy")
  QF.snipe.status = "done"
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  eq(QF.snipe.status, "done", "nothing waiting: a dropped message is someone else's")
  S.items[390] = nil
end)

T("openDeal sends exactly one SendSearchQuery, none when closed or busy", function()
  db.searches = { search { name = "D" } }
  S.browse = { browseRow(100, 20000) }
  G.QuickFlips_Next()
  browse()
  local d = QF.snipe.rows[1]
  local before = count("C_AuctionHouse.SendSearchQuery")
  QF.ahOpen = false -- the panel floats: a row click must not query
  QF.openDeal(d)
  QF.ahOpen = true
  eq(count("C_AuctionHouse.SendSearchQuery"), before, "closed sends nothing")
  eq(QF.snipe.status, "closed", "status")
  S.ready = false
  QF.openDeal(d)
  eq(count("C_AuctionHouse.SendSearchQuery"), before, "busy sends nothing")
  eq(QF.snipe.status, "busy", "status")
  S.ready = true
  QF.openDeal(d)
  eq(count("C_AuctionHouse.SendSearchQuery"), before + 1, "one query")
  local a = lastCall("C_AuctionHouse.SendSearchQuery").args
  eq(a[1], d.row.itemKey, "itemKey")
  eq(a[2][1].sortOrder, 4, "sort by Buyout")
  eq(a[2][1].reverseSort, false, "ascending")
  eq(a[3], true, "separateOwnerItems")
  eq(QF.snipe.itemKey, d.row.itemKey, "waiting for that item search"); eq(QF.snipe.waiting, nil, "not a browse wait")
end)

local LINK = "|cff1eff00|Hitem:100::::::::20:1::1:1:12755|h[Pants of the Monkey]|h|r"
T("target is the first buyout row that is not own or account", function()
  S.search = {
    { auctionID = 1, buyoutAmount = 100, quantity = 1, itemLink = LINK, containsOwnerItem = true, containsAccountItem = false },
    { auctionID = 2, buyoutAmount = 200, quantity = 1, itemLink = LINK, containsOwnerItem = false, containsAccountItem = true },
    { auctionID = 3, quantity = 1, itemLink = LINK, containsOwnerItem = false, containsAccountItem = false },
    { auctionID = 4, buyoutAmount = 21000, quantity = 1, itemLink = LINK, containsOwnerItem = false, containsAccountItem = false },
    { auctionID = 5, buyoutAmount = 22000, quantity = 1, itemLink = LINK, containsOwnerItem = false, containsAccountItem = false },
  }
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(999))
  eq(QF.snipe.target, nil, "other item keys are ignored")
  eq(QF.snipe.itemKey ~= nil, true, "still waiting")
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(100)) -- equal fields, different table
  local t = QF.snipe.target
  eq(t and t.auctionID, 4, "auction")
  eq(t.buyout, 21000, "buyout")
  eq(t.name, "Pants of the Monkey", "name")
  eq(t.link, LINK, "link")
  eq(t.t, S.time, "stamped")
  eq(t.uncollected, true, "uncollected gear")
  eq(QF.snipe.itemKey, nil, "waiting cleared")
  local t0 = t
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(100)) -- Blizzard's own search of the same item, later: not Snipe's
  eq(QF.snipe.target, t0, "results nobody here asked for are ignored")
end)

T("Buy button: OnClick makes exactly one call, PlaceBid; PostClick does the bookkeeping", function()
  local buy = find(function(f) return f.__scripts.PostClick end)
  assert(buy, "buy button exists")
  eq(buy.__name, nil, "no global name")
  eq(buy.__template, "UIPanelButtonTemplate", "template")
  eq(buy.__type, "Button", "type")
  eq(buy.__clicks and #buy.__clicks, 1, "one click type")
  eq(buy.__clicks[1], "LeftButtonUp", "LeftButtonUp")
  for k in pairs(buy.__scripts) do -- nothing else may run in the same click, before or after OnClick (its tooltip only on hover)
    assert(k == "OnClick" or k == "PostClick" or k == "OnEnter" or k == "OnLeave", "Buy has a " .. k .. " script")
  end
  local tipText
  buy.__scripts.OnEnter(buy)
  tipText = lastCall("GameTooltip:SetText").args[1]
  eq(tipText, "Buys this one auction. AH action: 1 purchase.", "Buy's tooltip says what it sends")
  local sets = 0
  for _, c in ipairs(calls) do
    assert(not (c.self == buy and c.name:find(":HookScript$")), "Buy script hooked")
    if c.self == buy and c.name:find(":SetScript$") and c.args[1] == "OnClick" then sets = sets + 1 end
  end
  eq(sets, 1, "OnClick set once, so nothing wraps it")
  local t = QF.snipe.target
  local refresh = QF.onTarget[1]
  refresh()
  eq(buy.__enabled, true, "enabled for a fresh, affordable target with the AH open")
  eq(buy.__text, "Buy · 2g 10s 00c", "text: exact money")
  eq(buy.__locked, true, "armed: the highlight locked")
  S.money = 20999; refresh()
  eq(buy.__enabled, false, "disabled without enough money")
  S.money = 10 ^ 9; S.time = S.time + 121; refresh()
  eq(buy.__enabled, false, "disabled for a stale target")
  S.time = S.time - 121; QF.ahOpen = false; refresh()
  eq(buy.__enabled, false, "disabled with the AH closed")
  QF.ahOpen = true; refresh()

  local before = #calls
  click(buy)
  eq(#calls - before, 1, "OnClick makes exactly one call")
  eq(calls[before + 1].name, "C_AuctionHouse.PlaceBid", "and it is PlaceBid")
  eq(calls[before + 1].args[1], 4, "auctionID")
  eq(calls[before + 1].args[2], 21000, "buyout")
  eq(QF.snipe.target, t, "OnClick changes no state")
  eq(buy.__enabled, true, "OnClick does not disable")

  buy.__scripts.PostClick(buy, "LeftButton", false)
  eq(buy.__enabled, false, "PostClick disables")
  eq(QF.snipe.target, nil, "PostClick clears the target")
  eq(S.timers[#S.timers].sec, 10, "10 s fallback timer")
  eq(buy.__text, "Buying...", "pending text")
  QF.snipe.target = { auctionID = 5, buyout = 100, name = "Y", key = "1:0:0:0", t = S.time } -- armed while pending
  refresh()
  eq(buy.__enabled, false, "no Buy while a purchase is pending")
  QF.snipe.target = nil
  refresh()

  before = #calls
  click(buy)
  eq(#calls - before, 0, "no target, no call")

  local printed = #S.printed
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 999)
  eq(#S.printed, printed, "someone else's purchase is ignored")
  eq(buy.__text, "Buying...", "still pending")
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 4)
  assert(S.printed[#S.printed]:find("Bought " .. LINK .. " for 2g 10s 00c", 1, true), "bought message")
  eq(QF.snipe.byKey["100:0:0:0"], nil, "the bought row leaves the lists"); eq(#QF.snipe.rows, 0); eq(QF.snipe.n.found, 0, "and the counts")
  eq(buy.__text, "Click a deal to check it, then Buy", "no longer pending")

  -- 100g and up: Buy and the Bought line still show every copper
  QF.snipe.target = { auctionID = 8, buyout = 1502530, name = "W", key = "1:0:0:0", t = S.time }
  refresh()
  eq(buy.__text, "Buy · 150g 25s 30c", "exact Buy label")
  click(buy)
  buy.__scripts.PostClick(buy, "LeftButton", false)
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 8)
  assert(S.printed[#S.printed]:find("Bought W for 150g 25s 30c", 1, true), "exact bought message")

  -- the 10 s timeout also releases the button
  QF.snipe.target = { auctionID = 6, buyout = 500, name = "X", key = "1:0:0:0", t = S.time }
  click(buy)
  buy.__scripts.PostClick(buy, "LeftButton", false)
  eq(buy.__text, "Buying...", "pending again")
  S.timers[#S.timers].fn()
  eq(buy.__text, "Click a deal to check it, then Buy", "timer cleared pending")
  eq(count("C_AuctionHouse.PlaceBid"), 3, "PlaceBid only ever ran from the three clicks")
end)

T("no target when the cheapest listing left is no longer a deal", function()
  local d = { row = { itemKey = key(100), min = 20000 }, search = search { name = "G" } }
  QF.openDeal(d)
  S.search = { { auctionID = 7, buyoutAmount = 99000, quantity = 1, itemLink = LINK, containsOwnerItem = false, containsAccountItem = false } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(100))
  eq(QF.snipe.target, nil, "not armed: the 20000 listing was bought by someone else")
  eq(QF.snipe.status, "gone", "status")
  eq(find(function(f) return f.__scripts.PostClick end).__enabled, false, "Buy stays disabled")
  S.search[1].buyoutAmount = 20000
  QF.openDeal(d)
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(100))
  eq(QF.snipe.target and QF.snipe.target.auctionID, 7, "the listed price still arms")
  QF.snipe.target = nil
  -- a ★ row whose cheapest listing went up but is still a deal at that price (judged against V) arms Buy too
  MARKET["108"] = { v = 100000, wm = 4 }
  QF.openDeal({ row = { itemKey = key(108), min = 20000 }, search = search { name = "G", sim = 7 }, v = { star = "full" } })
  S.search = { { auctionID = 9, buyoutAmount = 25000, quantity = 1, itemLink = LINK, containsOwnerItem = false, containsAccountItem = false } }
  local n = #calls
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(108))
  eq(QF.snipe.target and QF.snipe.target.auctionID, 9, "still ★ at 25000: armed"); eq(QF.snipe.status, "target")
  MARKET["108"].newest = 40000 -- V = min(R, the newest sale): 25000 is 62% of V, over the 60% limit
  QF.snipe.target = nil
  QF.openDeal({ row = { itemKey = key(108), min = 20000 }, search = search { name = "G", sim = 7 }, v = { star = "full" } })
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(108))
  eq(QF.snipe.target, nil, "re-judged by V: not armed")
  MARKET["108"].newest = nil
  QF.openDeal({ row = { itemKey = key(108), min = 20000 }, search = search { name = "G", sim = 7 }, v = { star = "full" } })
  n = #calls
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(108))
  local sims = {}
  for i = n + 1, #calls do if calls[i].name == "QF.ctx" then sims[#sims + 1] = tostring(calls[i].args[1]) end end
  eq(sims[1], "7", "judged again with the search's own similar window")
  QF.snipe.target, MARKET["108"] = nil, nil
  -- a row that was not starred (its name still loading) is armed only at its listed price
  MARKET["109"] = 100000
  QF.openDeal({ row = { itemKey = key(109), min = 20000 }, search = search { name = "G" }, v = { why = "loading", rank = 3 } })
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(109))
  eq(QF.snipe.target, nil, "25000 is over its 20000: not armed, though a deal by value"); eq(QF.snipe.status, "gone")
  MARKET["109"] = nil
end)

T("source: PlaceBid appears once, alone in the Buy OnClick", function()
  local f = assert(io.open(ADDON .. "UI.lua", "rb"))
  local src = f:read("*a")
  f:close()
  local n = select(2, src:gsub("PlaceBid", ""))
  eq(n, 1, "one PlaceBid in UI.lua")
  assert(src:find('b:SetScript("OnClick", function(self) local t = QF.snipe.target; if t and (not self.mine or self.mine()) then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)', 1, true),
    "exact OnClick shape")
  f = assert(io.open(ADDON .. "Sniper.lua", "rb"))
  src = f:read("*a")
  f:close()
  assert(not src:find("PlaceBid"), "Sniper.lua never calls PlaceBid")
  f = assert(io.open(ADDON .. "ExploreUI.lua", "rb"))
  src = f:read("*a")
  f:close()
  assert(not src:find("PlaceBid"), "ExploreUI.lua never calls PlaceBid")
end)

-- the editor's suffix boxes: their labels in order (hidden boxes left out), a box by its label, a click on it
local function boxes(editor)
  local t = {}
  for _, cb in ipairs(editor.boxes) do
    if cb.__shown then t[#t + 1] = cb.label.__text .. (cb.__checked and "+" or "") end
  end
  return table.concat(t, "|")
end
local function sfxBox(editor, text)
  for _, cb in ipairs(editor.boxes) do if cb.__shown and cb.label.__text == text then return cb end end
end
local function tick(cb, v) cb.__checked = v; click(cb) end -- the client toggles a CheckButton before its OnClick

T("bankroll caps: Buy disabled as Over daily cap (Y) / Over item cap (Y) in the refresh; its OnClick untouched", function()
  local buy = find(function(f) return f.__scripts.PostClick end)
  local onClick, refresh, o = buy.__scripts.OnClick, QF.onTarget[1], db.opt
  setAH(true)
  QF.snipe.target = { auctionID = 9, buyout = 6000, name = "Capped", key = "1:0:0:0", t = S.time }
  o.dailyCap, S.spent = 1, 4000 -- 1g: 4000 + 6000 is exactly the cap
  refresh()
  eq(buy.__enabled, true, "at the daily cap: allowed"); eq(buy.__text, "Buy · 60s 00c")
  S.spent = 4001; refresh()
  eq(buy.__enabled, false, "over the daily cap"); eq(buy.__text, "Over your daily cap (1g)")
  o.itemCap = 0.5; refresh()
  eq(buy.__text, "Over your daily cap (1g)", "the daily cap first")
  o.dailyCap = 0; refresh()
  eq(buy.__enabled, false, "over the item cap"); eq(buy.__text, "Over your item cap (50s 00c)")
  o.itemCap = 0.5999; refresh()
  eq(buy.__enabled, false, "1c over the item cap"); eq(buy.__text, "Over your item cap (59s 99c)")
  o.itemCap = 0.6; refresh()
  eq(buy.__enabled, true, "at the item cap: allowed"); eq(buy.__text, "Buy · 60s 00c")
  QF.snipe.target.buyout = 30000; o.itemCap = 2; refresh()
  eq(buy.__text, "Over your item cap (2g)", "a whole-gold cap in whole gold"); QF.snipe.target.buyout = 6000; o.itemCap = 0.6
  o.itemCap, S.spent = 0, 10 ^ 9; refresh()
  eq(buy.__enabled, true, "0 = off, whatever was spent")
  o.dailyCap = 1; S.tickers[#S.tickers].fn() -- the 1 s ticker gates too
  eq(buy.__enabled, false, "gated by the ticker"); eq(buy.__text, "Over your daily cap (1g)")
  QF.snipe.target.t = S.time - 121; refresh() -- a stale target reads plain Buy, over the cap or not
  eq(buy.__enabled, false, "stale"); eq(buy.__text, "Click a deal to check it, then Buy", "no cap label on a stale target")
  QF.snipe.target.t = S.time
  local before = #calls
  click(buy) -- a disabled button gets no click in game; even so the OnClick is the same one call
  eq(#calls - before, 1, "OnClick still makes exactly one call"); eq(calls[before + 1].name, "C_AuctionHouse.PlaceBid")
  eq(buy.__scripts.OnClick, onClick, "the same OnClick")
  local sets = 0
  for _, c in ipairs(calls) do
    if c.self == buy and c.name:find(":SetScript$") and c.args[1] == "OnClick" then sets = sets + 1 end
  end
  eq(sets, 1, "set once")
  o.dailyCap, S.spent, QF.snipe.target = 0, 0, nil
  refresh()
end)

T("unsold stock over its cap: an amber status line with its tooltip instead of the status; a warning only", function()
  local st, refresh, o = QF.snipe, QF.onDeals[1], db.opt
  db.searches = { search { name = "A" } }
  st.current, st.i, st.status, st.page, st.full, st.at = db.searches[1], 1, "done", 1, true, S.time
  local status = QF.ui.pages.snipe.body.status
  o.tiedCap, S.tiedUp = 2, 20000 -- exactly 2g: no warning
  refresh()
  eq(status.__text, "A · all pages loaded · 0 s ago", "at the cap")
  S.tiedUp = 20001; refresh()
  eq(status.__text, "|cffe8b45aUnsold stock over your cap|r", "over it: the warning instead")
  local holder = find(function(f) return rawget(f, "tipText") == "Your unsold stock is 2g 00s, over your 2g 00s cap (Options). A warning only: Buy still works." end)
  assert(holder, "its tooltip names the stock and the cap")
  st.current, st.page = nil, 0; refresh()
  eq(status.__text, "|cffe8b45aUnsold stock over your cap|r", "no search yet")
  st.current = db.searches[1]
  local before = count("C_AuctionHouse.SendBrowseQuery")
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.SendBrowseQuery"), before + 1, "Next still searches")
  o.tiedCap = 0; refresh()
  assert(not status.__text:find("over your cap"), "0 = off")
  S.tiedUp, st.current = 0, nil
end)

T("new-deal line: once per deal (key and price) per session, not on a search's first look; price, profit, Next key; opt.dealChat", function()
  setAH(true)
  db.searches = { search { name = "P", qualities = { 2, 3, 4 } }, search { name = "Q", qualities = { 2, 3, 4 } } } -- the Epic cap fits
  QF.snipe.i, QF.snipe.prev = 0, {}
  for id = 700, 704 do MARKET[tostring(id)] = 100000 end
  S.keyInfo[700] = { itemName = "Told Blade", quality = 3 }
  S.keyInfo[701] = { itemName = "Quiet Ring", quality = 2 }
  S.keyInfo[702] = { itemName = "Keyless Cap", quality = 4 }
  S.keyInfo[703] = { itemName = "Old Axe", quality = 2 }
  S.keyInfo[704] = { itemName = "Vendor Gem", quality = 2 }
  S.items[704] = { name = "Vendor Gem", vendor = 200000 }
  S.browse = { browseRow(703, 30000) }
  S.bindKey = "F5"
  local function news(from)
    local t = {}
    for i = from + 1, #S.printed do if S.printed[i]:find("New deal:", 1, true) then t[#t + 1] = S.printed[i] end end
    return t
  end
  local function dealOf(id)
    for _, d in ipairs(QF.snipe.rows) do if d.row.itemKey.itemID == id then return d end end
  end
  local p = #S.printed
  G.QuickFlips_Next(); browse() -- P
  eq(QF.snipe.rows[1].isNew, true, "every row is new on a search's first look")
  G.QuickFlips_Next(); browse() -- Q
  eq(#news(p), 0, "a search's first look this session: no lines")
  S.browse = { browseRow(703, 30000), browseRow(700, 30000) }
  G.QuickFlips_Next(); browse() -- P
  local d = dealOf(700)
  eq(d.isNew, true, "a new deal")
  local lines = news(p)
  eq(#lines, 1, "one line")
  local said = table.concat(S.printed, "\n", p + 1)
  assert(said:find("|cffffd100QuickFlips|r 1 new deal in P", 1, true), "one new deal, in the singular: " .. said)
  eq(lines[1], "|cffffd100QuickFlips|r New deal: |cff0070dd[Told Blade]|r 3g 00s 00c (30% of resale, about |cff5fe08f"
    .. Core.moneyText(d.v.sort, "signed") .. "|r). Press F5 at the auction house.")
  p = #S.printed
  G.QuickFlips_Next(); browse() -- Q: the same listing is new to this search
  eq(dealOf(700).isNew, true, "new in Q")
  eq(#news(p), 0, "already told this session")
  G.QuickFlips_Next(); browse() -- P again: not new
  eq(#news(p), 0, "nothing new")
  S.browse = { browseRow(703, 30000), browseRow(700, 25000) }
  G.QuickFlips_Next(); browse() -- Q: relisted cheaper, a new deal
  lines = news(p)
  eq(#lines, 1, "a cheaper relisting is told")
  assert(lines[1]:find("[Told Blade]|r 2g 50s 00c", 1, true), lines[1])
  p = #S.printed
  db.opt.dealChat = 0
  S.browse = { browseRow(703, 30000), browseRow(700, 25000), browseRow(701, 40000) }
  G.QuickFlips_Next(); browse() -- P
  eq(dealOf(701).isNew, true, "the ring is new")
  eq(#news(p), 0, "dealChat 0: no line")
  db.opt.dealChat, S.bindKey = 1, nil
  S.browse = { browseRow(702, 50000) }
  G.QuickFlips_Next(); browse() -- Q
  lines = news(p)
  eq(#lines, 1, "a third deal")
  eq(lines[1]:match("Press (.*)$"), "Next at the auction house.", "no key bound")
  assert(lines[1]:find("|cffa335ee[Keyless Cap]|r", 1, true), "in its quality colour")
  p = #S.printed
  S.browse = { browseRow(701, 40000), browseRow(704, 30000) }
  G.QuickFlips_Next(); browse() -- P: the ring again, not new, never told; the gem vendors for more than it resells
  eq(dealOf(701).isNew, false, "seen before")
  local gem = dealOf(704).v
  eq(gem.flipProfit, 170000); eq(gem.profit < gem.flipProfit, true, "vendoring beats reselling")
  lines = news(p)
  eq(#lines, 1, "only NEW deals are told")
  assert(lines[1]:find("[Vendor Gem]|r 3g 00s 00c (30% of resale, about |cff5fe08f+17g 00s|r)", 1, true), lines[1])
  -- a new Thin row is listed but not starred, told nor sounded; the sound needs the search's and the option's switches
  MARKET["705"], MARKET["706"], MARKET["707"] = { v = 100000, ev = "Thin", wm = 4 }, 100000, 100000
  S.keyInfo[705], S.keyInfo[706], S.keyInfo[707] = { itemName = "Thin Hood", quality = 2 }, { itemName = "Mute Hood", quality = 2 },
    { itemName = "Hushed Hood", quality = 2 }
  local sounds
  p, sounds = #S.printed, count("PlaySound")
  S.browse = { browseRow(705, 30000) }
  G.QuickFlips_Next(); browse() -- Q
  eq(dealOf(705).v.star, nil); eq(dealOf(705).isNew, true)
  eq(#news(p), 0, "a new Thin row is not told"); eq(count("PlaySound"), sounds, "nor sounded")
  db.searches[1].sound = false
  S.browse = { browseRow(706, 30000) }
  G.QuickFlips_Next(); browse() -- P, its sound off
  eq(#news(p), 1, "told"); eq(count("PlaySound"), sounds, "the search's sound off: silent")
  db.opt.sound = false
  S.browse = { browseRow(707, 30000) }
  G.QuickFlips_Next(); browse() -- Q, sound option off
  eq(#news(p), 2, "told"); eq(count("PlaySound"), sounds, "the sound option off: silent")
  db.opt.sound = true
  -- a vendor flip without a fair value says so
  p = #S.printed
  S.items[708], S.keyInfo[708] = { name = "Shiny Rock", vendor = 6100 }, { itemName = "Shiny Rock", quality = 2 }
  S.browse = { browseRow(708, 4500) }
  G.QuickFlips_Next(); browse() -- P
  local rock = dealOf(708)
  eq(rock.v.star, "full"); eq(rock.v.pct, nil, "no fair value")
  lines = news(p)
  eq(#lines, 1, "a vendor flip is told")
  eq(lines[1], "|cffffd100QuickFlips|r New deal: |cff1eff00[Shiny Rock]|r 45s 00c (vendor flip, about |cff5fe08f"
    .. Core.moneyText(rock.v.sort, "signed") .. "|r). Press Next at the auction house.")
  db.searches, QF.snipe.current = {}, nil
end)

local function classFilters(classes)
  local q, check = QF.searchQuery(search { classes = classes })
  local t = {}
  for i, f in ipairs(q.itemClassFilters) do t[i] = f.classID .. ":" .. tostring(f.subClassID) .. ":" .. tostring(f.inventoryType) end
  return table.concat(t, " "), check
end
local function AR(sub, inv) return { class = 4, sub = sub, inv = inv } end
local function keys(set)
  local t = {}
  for k in pairs(set or {}) do t[#t + 1] = k end
  table.sort(t)
  return table.concat(t, ",")
end

T("searchQuery: Armor alone is plain; types replace it; without Armor types and slots are ignored; Weapon as before", function()
  eq(classFilters({ 4 }), "4:nil:nil", "plain Armor")
  eq(select(2, classFilters({ 4 })), nil, "no client check")
  eq(classFilters({ 4, AR(3), AR(4) }), "4:3:nil 4:4:nil", "two types: two subclass entries, no plain Armor")
  eq(classFilters({ 2, AR(3), AR(nil, 7) }), "2:nil:nil", "types and slots ignored while Armor is unchecked")
  eq(classFilters({ AR(3), AR(nil, 7) }), "", "nothing without Armor")
  eq(classFilters({ 4, 2, AR(3) }), "4:3:nil 2:nil:nil", "mixed with Weapon, in place")
  eq(classFilters({ 2, 4, AR(3) }), "2:nil:nil 4:3:nil", "Armor second stays second")
  eq(classFilters({ 4, 2 }), "4:nil:nil 2:nil:nil", "an old search sends what it always did")
  eq(classFilters({ { class = 2, sub = 7, inv = 13 } }), "2:7:13", "any table entry maps inv to inventoryType")
  eq(classFilters({ 4, { class = 2, sub = 7 } }), "4:nil:nil 2:7:nil", "a weapon subclass entry is no armor type")
end)

T("searchQuery: valid armor type x slot pairs only: slots alone, Chest adds Robe, all or none valid sends the type alone", function()
  eq(classFilters({ 4, AR(nil, 7), AR(nil, 1) }), "4:nil:7 4:nil:1", "slots only, any armor type")
  eq(classFilters({ 4, AR(nil, 5) }), "4:nil:5 4:nil:20", "Chest sends Robe too")
  eq(classFilters({ 4, AR(3), AR(4), AR(nil, 7), AR(nil, 5) }), "4:3:7 4:3:5 4:3:20 4:4:7 4:4:5 4:4:20", "every valid type x slot pair")
  eq(classFilters({ 4, AR(3, 7) }), "4:3:7", "one entry with both")
  local plate = { 4, AR(4) }
  for _, i in ipairs({ 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12, 23 }) do plate[#plate + 1] = AR(nil, i) end
  eq(classFilters(plate), "4:4:nil", "the user's Plate search, Plate x 13 slots: one filter, Plate alone")
  eq(classFilters({ 4, AR(4), AR(nil, 7), AR(nil, 8) }), "4:4:7 4:4:8", "Plate legs and feet: 2")
  eq(classFilters({ 4, AR(4), AR(nil, 2), AR(nil, 16), AR(nil, 7) }), "4:4:7", "Plate x Neck and Back are never sent")
  eq(classFilters({ 4, AR(1), AR(nil, 16) }), "4:1:16", "Cloth + Back")
  eq(classFilters({ 4, AR(6), AR(nil, 1), AR(nil, 5) }), "4:6:nil", "Shield alone")
  local all = { 4, 2 }
  for _, t in ipairs({ 1, 2, 3, 4, 6, 0 }) do all[#all + 1] = AR(t) end
  for _, i in ipairs({ 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12, 23 }) do all[#all + 1] = AR(nil, i) end -- every slot but Head: the most
  local q = QF.searchQuery(search { classes = all })
  eq(#q.itemClassFilters <= 42, true, #q.itemClassFilters .. " filters: at most 41 armor ones plus Weapon")
  eq(select("#", QF.searchQuery(search { classes = all })), 1, "the query alone: no slot check is left")
end)

-- a search exactly as the user's saved file holds it, as a string with sorted keys and exact numbers
local function entry(id, price, m, x)
  x = x or {}
  local k = key(id, x.lvl, x.sfx)
  local d = { row = { key = Core.itemKeyString(k), itemKey = k, min = price, qty = x.qty or 1, own = x.own }, id = id, key = tostring(id),
    page = x.page or 1, name = x.name or ("Item " .. id), quality = x.q or 2, search = x.search or search { name = "T" }, isNew = x.isNew,
    uncollected = x.uncollected, slot = x.slot, req = x.req, ilvl = x.ilvl, vendor = x.vendor, left = x.left, sfx = x.sfxName,
    loading = x.loading }
  MARKET[tostring(id)] = m
  if price > 0 then
    d.f = QF.fair(d.key, id, QF.ctx(), price)
    d.v, d.st = QF.verdict(price, d.f, QF.ruleOf(d.search), nil, x.vendor), d.f.st
    local base = d.v.V or d.v.r -- Sniper.judge's loading override
    if d.loading then d.v.star, d.v.why, d.v.rank, d.v.sort = nil, "loading", base and 3 or 4, base and d.v.pct or price end
    if d.left then d.v.star = nil end
  end
  return d
end
local PLATE = search { name = "Plate", maxPct = 0.7, qualities = { 2, 3, 4 }, suffixes = { "of the Defender" } }
-- Snipe v2 (docs/V2_PHASE2B_SPEC.md 7) ---------------------------------------------------------------------------
local function SB() return QF.ui.pages.snipe.body end
local function snipeTable() return SB().deals end
local function counts(t)
  local n = { found = 0, match = 0, priced = 0, deals = 0, thin = 0, left = { suffix = 0, nosuffix = 0, own = 0, ilvl = 0, commodity = 0, nobuy = 0 } }
  for k, v in pairs(t or {}) do if type(v) == "table" then for r, x in pairs(v) do n.left[r] = x end else n[k] = v end end
  return n
end
local HOLLOW, STAR = "|A:auctionhouse-icon-favorite-off:12:12|a", "|A:auctionhouse-icon-favorite:12:12|a"
-- the funnel's shown stages as one line: "500+ found (cheapest first, page 1) > 63 match your filters > ..."
local function funnelText()
  local fun, t = SB().fun, {}
  for i, st in ipairs(fun.stages) do
    if st.__shown then
      t[#t + 1] = (i > 1 and (fun.seps[i].__shown and " > " or " ") or "") .. tostring(st.num.__text) .. " " .. tostring(st.label.__text)
    end
  end
  return table.concat(t)
end
local function moreText() return SB().more.__text end
local function noteText() local c = SB().card; return c.__shown and c.text.__text or nil end
local function tipOf(f) -- f's tooltip text (GameTooltip:SetText), or nil
  if not (f and f.__scripts.OnEnter) then return nil end
  local n = #calls
  f.__scripts.OnEnter(f)
  for i = #calls, n + 1, -1 do if calls[i].name == "GameTooltip:SetText" then return calls[i].args[1] end end
end
local function colorOf(t) -- a texture's last SetColorTexture, as hex
  for i = #calls, 1, -1 do
    local c = calls[i]
    if c.self == t and c.name:find(":SetColorTexture$") then
      local a = c.args
      return ("%02x%02x%02x"):format(math.floor(a[1] * 255 + 0.5), math.floor(a[2] * 255 + 0.5), math.floor(a[3] * 255 + 0.5)), a[4]
    end
  end
end
local function firstTexture(f) return find(function(x) return x.__parent == f and x.__type == "Texture" end) end
local function pipsOn(p) -- the filled evidence squares (a gold edge): Solid 3, Some 2, Thin 1
  local n = 0
  for _, q in ipairs(p.sq) do if colorOf(firstTexture(q)) == "ffd100" then n = n + 1 end end
  return n
end
local function tc(fs) return fs.__tc and ("%02x%02x%02x"):format(math.floor(fs.__tc[1] * 255 + 0.5), math.floor(fs.__tc[2] * 255 + 0.5),
  math.floor(fs.__tc[3] * 255 + 0.5)) end
local function editorFrame() return find(function(f) return rawget(f, "inputs") end) end
local function lastPt(f) local p = f.__points; return p[#p] end
local function dump(v) -- a table as text, keys sorted
  if type(v) ~= "table" then return tostring(v) end
  local keys, t = {}, {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for _, k in ipairs(keys) do t[#t + 1] = tostring(k) .. "=" .. dump(v[k]) end
  return "{" .. table.concat(t, ",") .. "}"
end
local function names()
  local t = {}
  for i, x in ipairs(db.searches) do t[i] = x.name end
  return table.concat(t, ",")
end
local function plate(t) -- the user's Plate search: Plate plus all 13 slots ticked (5 of them no Plate item has)
  local s = search { name = "Plate", classes = { 4, AR(4) }, qualities = { 2, 3, 4 }, minLevel = 45, maxLevel = 60, maxPct = 0.7,
    suffixes = { "of the Champion", "of the Defender", "of the Knight", "of the Physician" } }
  for _, inv in ipairs({ 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12, 23 }) do s.classes[#s.classes + 1] = AR(nil, inv) end
  for k, v in pairs(t or {}) do s[k] = v end
  return s
end
-- Snipe's state for the drawing tests, then the refresh the events would run
local function draw(t)
  local st = QF.snipe
  st.current, st.i, st.page, st.full, st.owned, st.replaced, st.status, st.at = PLATE, 1, 1, false, true, nil, "done", S.time - 12
  st.showLeft, st.filter, st.rows, st.left, st.n, st.noScan, st.target, st.opened, st.waiting = false, "match", {}, {}, counts(), false, nil, nil, nil
  for k, v in pairs(t or {}) do if v == false then st[k] = nil else st[k] = v end end
  QF.onDeals[1]()
end

T("chips: one per search while they fit, More (N) for the rest; the rotation dot, the deal pill, the current one gold", function()
  setAH(true)
  db.searches = {}
  for i = 1, 10 do db.searches[i] = search { name = "Search " .. i, rotate = i ~= 2 } end
  local st, B = QF.snipe, SB()
  st.lastDeals = { ["Search 1"] = 4 }
  draw({ current = db.searches[1], page = 0 })
  -- 6 px a character in the mock: a chip is 24 + name + 10 (82), Search 1 adds 6 + its 18 px pill; the room left of
  -- + New search is 748 - Edit "Search 1" (114) - 8 - + New search (92) - 8 - 12 = 514: four chips and More (6)
  local shown = {}
  for _, c in ipairs(B.chips) do if c.__shown then shown[#shown + 1] = c.s.name end end
  eq(table.concat(shown, ","), "Search 1,Search 2,Search 3,Search 4", "the chips that fit")
  eq(B.moreChip.__shown, true); eq(B.moreChip.label.__text, "More (6)")
  eq(B.chips[1].pill.__shown, true); eq(B.chips[1].pill.label.__text, "4", "the deals at its last run")
  eq(B.chips[2].pill.__shown, false, "no run yet: no pill")
  eq(colorOf(firstTexture(B.chips[1].dot)), "ffd100", "in the Next rotation: a gold dot")
  eq(colorOf(firstTexture(B.chips[2].dot)), "6b665f", "out of it: the off-dot look")
  local bg, a = colorOf(B.chips[1].bg)
  eq(bg .. ":" .. a, "ffd100:0.08", "the current search: gold at 0.08"); eq(colorOf(B.chips[3].bg), "2c2925", "the others: the chip fill")
  eq(colorOf(B.chips[1].edge.t), "ffd100", "a gold edge"); eq(colorOf(B.chips[3].edge.t), "4d4842")
  eq(B.editBtn.__text, 'Edit "Search 1"')
  eq(tipOf(B.chips[2]), "Search 2 · not in Next rotation. Click to search it now. Sends 1 search.")
  eq(tipOf(B.chips[1]), "Search 1 · in Next rotation · 4 deals at its last run. Click to search it now. Sends 1 search.")
  eq(tipOf(B.newChip), "Opens the editor for a new search. Sends nothing.")
  eq(tipOf(B.editBtn), "Opens the editor for Search 1. Sends nothing.")
  -- the popover: the rest, a row click runs it
  local r0 = requests()
  click(B.moreChip)
  eq(B.morePop.__shown, true, "More (6) opens the list"); eq(B.morePop.rows[1].item, db.searches[5])
  eq(B.morePop.__strata, "DIALOG")
  eq(requests(), r0, "opening it sends nothing")
  click(B.morePop.rows[2])
  eq(requests(), r0 + 1, "a row click runs that search"); eq(st.current, db.searches[6])
  eq(B.morePop.__shown, false, "and closes the list")
  eq(B.chips[1].edge.t and colorOf(B.chips[1].edge.t), "4d4842", "the current chip follows the search")
  -- a long name reads Edit search
  db.searches[6].name = "A very long search name for the edit button"
  QF.onDeals[1]()
  eq(B.editBtn.__text, "Edit search", "a quoted label past 160 px")
  click(B.moreChip); eq(B.morePop.__shown, true)
  click(B.chips[3])
  eq(st.current, db.searches[3]); eq(B.morePop.__shown, false, "a chip click closes the list too")
  db.searches = {}
  QF.onDeals[1]()
  eq(B.moreChip.__shown, false); eq(B.editBtn.__text, "Edit search", "no searches")
  st.lastDeals, st.current = {}, nil
end)

T("chip click: one SendBrowseQuery for that search, none when closed or busy; the rotation moves to it, so Next runs the one after", function()
  db.searches = { search { name = "A" }, search { name = "B", rotate = false }, search { name = "C" }, search { name = "D" } }
  local st, B = QF.snipe, SB()
  draw({ current = false, i = 0, page = 0 })
  setAH(false)
  local b0 = count("C_AuctionHouse.SendBrowseQuery")
  click(B.chips[3])
  eq(count("C_AuctionHouse.SendBrowseQuery"), b0, "closed: nothing"); eq(st.status, "closed")
  setAH(true)
  S.ready = false
  click(B.chips[3])
  eq(count("C_AuctionHouse.SendBrowseQuery"), b0, "busy: nothing"); eq(st.status, "busy")
  S.ready = true
  click(B.chips[3])
  eq(count("C_AuctionHouse.SendBrowseQuery"), b0 + 1, "exactly one"); eq(st.current.name, "C"); eq(st.status, "query")
  eq(lastCall("C_AuctionHouse.SendBrowseQuery").n, 1, "the query alone")
  eq(st.i, 2, "C is the 2nd rotating search")
  G.QuickFlips_Next()
  eq(st.current.name, "D", "the next press runs the search after it")
  click(B.chips[2])
  eq(st.current.name, "B", "a search out of the rotation runs too"); eq(st.i, 3, "and leaves the rotation where it was")
  local r0 = requests()
  click(B.newChip)
  eq(editorFrame().__shown, true, "+ New search opens the editor"); eq(requests(), r0, "and sends nothing")
  eq(editorFrame().title.__text, "New search")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == editorFrame() end))
  click(B.editBtn)
  eq(editorFrame().__shown, true, "Edit opens it"); eq(editorFrame().inputs.name.__text, "B", "for the current search")
  eq(requests(), r0, "nothing sent")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == editorFrame() end))
  eq(B.__shown, true, "back on Snipe")
end)

T("summary: the search in one line, its tooltip the editor's read-back; before any search, the one the next press runs", function()
  local p = plate()
  db.searches = { p }
  draw({ current = false, i = 0, page = 0 })
  eq(SB().summary.__text, "Plate armor, all 8 slots · Req. 45-60 · Uncommon+ · 4 suffixes · Deal: at most 70% of resale, 1g+ profit")
  eq(SB().summary.tipText, Core.readBack(p))
  draw({ current = p })
  eq(SB().summary.__text, Core.searchSummary(p))
end)

T("funnel: one row of stages; 0 in amber, deals gold; the match and deals filters list rows and send nothing", function()
  S.bindKey = "F5"
  local d1 = entry(14928, 26969, { v = 69900, wm = 4, wo = 3 }, { name = "Lofty", search = PLATE })
  local d2 = entry(106, 30000, { v = 100000, wm = 4 }, { name = "Fine Belt", search = PLATE })
  local d3 = entry(101, 90000, 100000, { name = "Dear Belt", search = PLATE })
  draw({ rows = { d1, d2, d3 }, n = counts({ found = 500, match = 63, priced = 59, deals = 4, left = { suffix = 398, nosuffix = 33, own = 6 } }) })
  local fun = SB().fun
  eq(funnelText(), "500+ found (cheapest first, page 1) > 63 match your filters > 59 have a resale > 4 deals")
  eq(tc(fun.stages[4].num), "ffd100", "deals gold"); eq(fun.stages[5] and fun.stages[5].__shown or false, false, "no thin stage")
  eq(tc(fun.stages[1].num), "ffffff")
  eq(tipOf(fun.stages[1]), "The 500 cheapest rows so far, one per item, item level and suffix. The server has more: F5 gets page 2.")
  eq(tipOf(fun.stages[2]), "437 left out: 398 other suffixes, 33 with no suffix, 6 your own listings. Click to list all 63.")
  eq(tipOf(fun.stages[3]), "4 have no resale value: too little data so far.")
  eq(tipOf(fun.stages[4]), "55 priced listings are not deals: over your 70% limit, under 1g profit, or another check (each row says "
    .. "which). Click to list only the 4 deals.")
  eq(fun.stages[2].line.__shown, true, "match: the default filter, underlined"); eq(fun.stages[4].line.__shown, false)
  local r0 = requests()
  click(fun.stages[4])
  eq(QF.snipe.filter, "deals"); eq(requests(), r0, "a filter sends nothing")
  eq(fun.stages[4].line.__shown, true); eq(fun.stages[2].line.__shown, false, "the underline moves")
  local t = snipeTable()
  eq(t.rows[1].item, d1); eq(t.rows[2].item, d2, "the ★ rows"); eq(t.rows[3].__shown, false, "no rank 3 row")
  click(fun.stages[2])
  eq(QF.snipe.filter, "match"); eq(t.rows[3].item, d3, "every listed row again")
  QF.snipe.showLeft = true; QF.onDeals[1]()
  eq(fun.stages[2].line.__shown or fun.stages[4].line.__shown, false, "left-out rows shown: no underline")
  click(fun.stages[4])
  eq(QF.snipe.showLeft, false, "a filter click leaves the left-out rows"); eq(fun.stages[4].line.__shown, true)
  eq(t.rows[1].item, d1); eq(t.rows[3].__shown, false, "and lists the deals")
  draw({ n = counts({ found = 1183, match = 0, priced = 0, deals = 0 }), full = true, page = 3 })
  eq(funnelText(), "1,183 found (all 3 pages) > 0 match your filters", "state B: complete, the row ends at its 0")
  eq(tc(fun.stages[2].num), "e8b45a", "a 0 in amber")
  eq(tipOf(fun.stages[1]), "Every row the server has for this search.")
  draw({ n = counts({ found = 500, match = 63, priced = 0 }) })
  eq(funnelText(), "500+ found (cheapest first, page 1) > 63 match your filters > 0 have a resale", "state C: no deals part")
  draw({ n = counts({ found = 500, match = 63, priced = 59 }) })
  eq(funnelText(), "500+ found (cheapest first, page 1) > 63 match your filters > 59 have a resale > 0 deals",
    "state D: its 0 is the last stage")
  eq(tc(fun.stages[4].num), "e8b45a")
  draw({ n = counts({ found = 0 }), full = true })
  eq(funnelText(), "0 found > - match your filters > - have a resale > - deals", "state A: the later stages a dim -")
  eq(tc(fun.stages[1].num), "e8b45a"); eq(tc(fun.stages[2].num), "8a8580"); eq(tc(fun.stages[4].num), "8a8580")
  eq(tipOf(fun.stages[3]), nil); eq(fun.stages[2].line.__shown, false)
  local r1 = requests(); click(fun.stages[4]); eq(QF.snipe.filter, "match", "a dim stage is no filter"); eq(requests(), r1)
  draw({ page = 0 })
  eq(funnelText(), "", "empty before a search's first page")
  S.bindKey = nil
end)

T("more-pages line: the texts with the key and without; Load more's one request; Show left-out toggles and sends nothing", function()
  S.bindKey = "F5"
  local B = SB()
  draw({ page = 2, n = counts({ found = 1000, match = 3 }), left = { entry(301, 1000, 100000, { left = "own" }) } })
  eq(moreText(), "More Plate listings on the server: press F5 for page 3 · "); eq(B.loadLink.__shown, true)
  eq(tc(B.more), "e8b45a", "amber"); eq(tipOf(B.loadLink), "Gets the next page of this search, the same as F5. Sends 1 search.")
  eq(B.leftLink.__shown, true); eq(B.leftLink.__text, "Show left-out (1)")
  eq(tipOf(B.leftLink), "Lists the rows your filters left out, with the reason. Sends nothing.")
  local m0 = count("C_AuctionHouse.RequestMoreBrowseResults")
  click(B.loadLink)
  eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m0 + 1, "Load more: one request"); eq(B.loadLink.__enabled, false, "a page on its way")
  click(B.loadLink)
  eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m0 + 1, "nothing more while it comes")
  local r0 = requests()
  click(B.leftLink)
  eq(QF.snipe.showLeft, true); eq(B.leftLink.__text, "Show matches (3)"); eq(requests(), r0, "nothing sent")
  click(B.leftLink)
  eq(QF.snipe.showLeft, false)
  draw({ owned = false, replaced = true })
  eq(moreText(), "Results were replaced by another search: F5 runs Plate again"); eq(B.loadLink.__shown, false)
  draw({ owned = false, replaced = "closed" })
  eq(moreText(), "The Auction House was closed: F5 runs Plate again")
  draw({ full = true, page = 3 })
  eq(moreText(), "All 3 pages loaded"); eq(tc(B.more), "c2bcb2", "complete: the secondary colour")
  draw({ full = true, page = 1 })
  eq(moreText(), "All listings loaded")
  S.bindKey = nil
  draw({})
  eq(moreText(), "More Plate listings on the server: press Next for page 2 · ", "no key bound")
  assert(not moreText():find("Explore"), "no Explore link on the more-pages line (not built, docs/V2_PHASE5_SPEC.md 21)")
end)

T("rows: name, star slot, badges, meta, Price, Fair value with pips, the verdict chip, Profit; ★ tint and edge; left out at 0.6", function()
  setAH(true)
  local open = search { name = "Open", maxPct = 0, minEv = "Solid" }
  local d1 = entry(14928, 26969, { v = 69900, wm = 4, wo = 3 }, { lvl = 55, sfx = 14333, slot = "Legs", req = 50, page = 2, isNew = true,
    uncollected = true, name = "Lofty Legguards", search = PLATE, ilvl = 55 })
  local d2 = entry(103, 4500, nil, { vendor = 6100, q = 3, name = "Axe", search = PLATE })
  local d3 = entry(105, 30000, { v = 100000, ev = "Thin", wm = 4 }, { name = "Thin Belt", search = PLATE })
  local d4 = entry(101, 90000, 100000, { name = "Dear Belt", search = PLATE })
  local d5 = entry(107, 55000, 60000, { search = open, name = "Small Belt", qty = 3 })
  local d6 = entry(109, 120000, { v = 100000, ev = "Solid" }, { name = "High Belt", search = PLATE })
  draw({ page = 2, rows = { d1, d2, d3, d4, d5, d6 }, opened = d1, n = counts({ found = 1000, match = 6, deals = 2, thin = 1 }) })
  local r = snipeTable().rows
  eq(r[1].name.__text, "|cff1eff00Lofty Legguards|r", "the name in its quality colour")
  eq(r[1].star.__shown, true); eq(r[1].star.__atlas, "auctionhouse-icon-favorite", "★: the full star art")
  eq(r[1].tint.__shown, true, "★: the deal tint"); eq(r[1].bar.__shown, true, "and the 4 px gold edge")
  eq(r[3].star.__shown, false, "Thin evidence: no star"); eq(r[3].tint.__shown, false); eq(r[3].bar.__shown, false)
  eq(r[4].star.__shown, false, "no star"); eq(r[4].tint.__shown, false)
  eq(tipOf(r[1].starTip), "Passes this search's rule: at most 70% of resale, at least 1g profit, Some evidence or better, and every "
    .. "saturation check.")
  eq(r[1].sel.__shown, true, "the opened row: the selected fill"); eq(r[2].sel.__shown, false)
  eq(r[1].selEdge.t.__shown and r[1].selEdge.l.__shown, true, "and its 1 px edge"); eq(r[2].selEdge.t.__shown, false)
  eq(r[1].badges.new.__shown and r[1].badges.uncollected.__shown, true, "NEW and Uncollected")
  eq(tipOf(r[1].badges.new), "First seen this session"); eq(tipOf(r[1].badges.uncollected), "An appearance you haven't collected")
  eq(r[2].badges.vendor.__shown, true); eq(tipOf(r[2].badges.vendor), "Priced under what a vendor pays")
  eq(r[1].meta.__text, "Legs · Req. 50 · ilvl 55 · page 2", "slot, level, the ★ reason, the newest page")
  eq(r[2].meta.__text, "Vendor pays 61s 00c"); eq(r[3].meta.__text, "Too little data", "a gate's word form, capitalised")
  eq(r[4].meta.__text, "Over your 70% limit"); eq(r[5].meta.__text, "Under your 1g minimum · ×3", "and the 3 of them")
  eq(r[6].meta.__text, "Over your 70% limit")
  eq(r[1].cells[2].__text, "2g 69s 69c", "price mode: copper when not 0"); eq(r[1].cells[3].__text, "6g 99s", "table mode")
  eq(r[1].pips.__shown, true); eq(r[2].cells[3].__text, "|cffc2bcb2-|r", "no fair value"); eq(r[2].pips.__shown, false)
  eq(pipsOn(r[1].pips) .. pipsOn(r[3].pips) .. pipsOn(r[6].pips), "213", "pips filled: Some 2, Thin 1, Solid 3")
  eq(r[1].vchip.label.__text, "39%"); eq(r[1].vchip.band, "Very low"); eq(r[4].vchip.band, "Fair")
  eq(r[1].cells[5].__text, "|cff5fe08f" .. Core.moneyText(d1.v.sort, "signed") .. "|r", "rank 1: the sort profit, signed")
  eq(r[4].cells[5].__text, "|cff5fe08f+49s|r", "rank 3: its profit")
  eq(r[6].cells[5].__text, "|cffff8a7a" .. Core.moneyText(d6.v.profit, "signed") .. "|r", "a loss in the minus colour")
  for _, row in ipairs(r) do
    eq(table.concat(row.__clicks or {}, ","), "LeftButtonUp,RightButtonUp", "the left and right buttons (280)")
    eq(row.__scripts.OnMouseUp, nil, "no OnMouseUp handler")
  end
  -- right-click: the row's entry in Price check (280); Shift + left-click: its name with its suffix in Blizzard's search box
  -- (281); neither sends anything or opens the row
  local real, r0, opened, ah = QF.showPrice, requests(), QF.snipe.opened, G.AuctionHouseFrame
  QF.showPrice = rec("QF.showPrice")
  r[3].__scripts.OnClick(r[3], "RightButton", false)
  eq(count("QF.showPrice"), 1); eq(lastCall("QF.showPrice").args[1], d3, "right-click: the row's entry")
  db.names[105], d3.name = "Thin Belt", "Thin Belt of the Owl" -- the base name and the suffix, not the entry's name
  local sfx0, only0 = d3.sfx, d3.onlySfx
  S.shift, S.buyTab = true, true
  d3.sfx, d3.onlySfx = "of the Bear", nil
  click(r[3])
  eq(lastCall("AuctionHouseFrame:SetSearchText").args[1], "Thin Belt of the Bear", "Shift: the base name and its suffix (289)")
  eq(lastCall("GameTooltip:SetText").args[1], "Press Search in Blizzard's Buy tab")
  d3.onlySfx = "of the Eagle" -- Explore's and Price check's entries: the suffix checked comes first, as in QF.showPrice
  click(r[3])
  eq(lastCall("AuctionHouseFrame:SetSearchText").args[1], "Thin Belt of the Eagle", "Shift: the entry's own suffix first")
  for _, none in ipairs({ "0", "?" }) do -- no suffix, or any suffix: the base name
    d3.onlySfx = none
    click(r[3])
    eq(lastCall("AuctionHouseFrame:SetSearchText").args[1], "Thin Belt", "Shift, suffix " .. none .. ": the base name")
  end
  d3.sfx, d3.onlySfx = nil, nil -- a suffix not learned: the base name
  click(r[3])
  eq(lastCall("AuctionHouseFrame:SetSearchText").args[1], "Thin Belt", "Shift, no suffix known: the base name")
  d3.sfx = "of the Bear"
  S.items[105], db.names[105] = { name = "Thin Belt" }, nil -- no stored name: the client's base name (GetItemInfo)
  click(r[3])
  eq(lastCall("AuctionHouseFrame:SetSearchText").args[1], "Thin Belt of the Bear", "Shift: GetItemInfo's base name and the suffix")
  S.items[105] = nil -- no base name known at all: the row's own name, no error
  eq(pcall(click, r[3]), true, "Shift, no base name: no error")
  eq(lastCall("AuctionHouseFrame:SetSearchText").args[1], "Thin Belt of the Owl", "Shift, no base name: the row's name")
  S.items[105], db.names[105], d3.sfx, d3.onlySfx = nil, "Thin Belt", sfx0, only0
  S.buyTab = false -- Blizzard's Sell or Auctions tab: SetSearchText says no
  click(r[3])
  eq(lastCall("GameTooltip:SetText").args[1], "Open Blizzard's Buy tab first")
  local n = count("AuctionHouseFrame:SetSearchText")
  ah.__shown = false
  click(r[3])
  eq(count("AuctionHouseFrame:SetSearchText"), n, "the AH hidden: not called"); eq(lastCall("GameTooltip:SetText").args[1], "Open Blizzard's Buy tab first")
  ah.__shown, S.shift, db.names[105], d3.name = true, false, nil, "Thin Belt"
  eq(requests(), r0, "right and Shift send nothing"); eq(QF.snipe.opened, opened, "nor open the row")
  eq(count("QF.showPrice"), 1, "Shift is not a right-click")
  for _, c in ipairs(calls) do
    if c.name:find("^AuctionHouseFrame:") then assert(c.name == "AuctionHouseFrame:IsShown" or c.name == "AuctionHouseFrame:SetSearchText", c.name) end
  end
  local c0 = #calls
  r[3].__scripts.OnEnter(r[3])
  local hint
  for i = c0 + 1, #calls do if calls[i].name == "GameTooltip:AddLine" then hint = calls[i].args[1] end end
  eq(hint, "Right-click: open in Price check. Shift-click: put its name in Blizzard's search box (Buy tab).", "the tooltip's last line")
  QF.showPrice = real
  -- the long name moves the badges to line 2; the meta text follows them
  d4.isNew, d4.name = true, "A name long enough to push the badges off the first line"
  QF.onDeals[1]()
  eq(lastPt(r[4].badges.new)[2] .. "," .. lastPt(r[4].badges.new)[3], "40,-20", "the badge starts line 2"); eq(r[4].badges.new.__h, 18)
  eq(lastPt(r[4].meta)[2], 40 + r[4].badges.new.__w + 6, "the meta text follows the line-2 badges")
  eq(lastPt(r[1].meta)[2], 40, "with the badges on line 1 the meta text starts line 2")
  eq(r[1].badges.new.__h, 20, "line 1 badges stay 20 tall"); eq(lastPt(r[1].badges.new)[3], -2)
  eq(r[4].name.__w, 296, "a long name stops at 296 px, so it ends in ..."); eq(r[1].name.__w, #r[1].name.__text * 6, "a short one: its width")
  d4.isNew, d4.name = nil, "Dear Belt"
  -- the badge order: NEW, Uncollected, Risky, Vendor flip
  local all4 = entry(103, 4500, nil, { vendor = 6100, isNew = true, uncollected = true, name = "Axe", search = PLATE })
  all4.st = { obs = 5, str = 0.19 }
  draw({ rows = { all4 } })
  local xs = {}
  for i, k in ipairs({ "new", "uncollected", "risky", "vendor" }) do
    eq(r[1].badges[k].__shown, true, k); xs[i] = lastPt(r[1].badges[k])[2]
  end
  eq(xs[1] < xs[2] and xs[2] < xs[3] and xs[3] < xs[4], true, "left to right: " .. table.concat(xs, ","))
  draw({ rows = { entry(110, 30000, { v = 100000, ev = "Some" }, { search = search { name = "S", minEv = "Solid", maxPct = 0.7 } }) } })
  eq(r[1].meta.__text, "Some evidence: you ask Solid", "the search's own evidence minimum")
  -- no price, loading, left out
  local d7 = entry(106, 5000, nil, { name = "Plain Belt", search = PLATE })
  local d8 = entry(207, 1000, 100000, { loading = true, search = PLATE })
  draw({ rows = { d7, d8 }, left = { entry(303, 1000, 100000, { left = "suffix", sfxName = "of the Bear", search = PLATE }) } })
  eq(r[1].meta.__text, "No price: too few prices"); eq(r[1].vchip.label.__text, "No price"); eq(r[1].cells[5].__text, "|cffc2bcb2-|r")
  eq(tipOf(r[1].vchip), "No price: too few prices", "the No price chip says why (QF.fairWhy)")
  eq(r[2].meta.__text, "Loading name...")
  click(SB().leftLink)
  eq(r[1].meta.__text, "Left out: other suffix"); eq(r[1].__alpha, 0.6, "left-out rows drawn at 0.6")
  eq(r[1].vchip.__shown, false); eq(r[1].cells[4].__text, "|cffc2bcb2-|r", "% of fair: -"); eq(r[1].cells[5].__text, "|cffc2bcb2-|r")
  eq(r[1].star.__shown, false)
  click(SB().leftLink)
  -- the row click and hover
  draw({ rows = { d1 } })
  local q0 = count("C_AuctionHouse.SendSearchQuery")
  click(r[1])
  eq(count("C_AuctionHouse.SendSearchQuery"), q0 + 1, "a row click: one item search")
  r[1].__scripts.OnEnter(r[1])
  eq(table.concat(lastCall("GameTooltip:SetItemKey").args, ","), "14928,55,14333", "the row's ItemKey")
  eq(QF.snipe.tip.d, d1, "the tooltip block reads this row")
  r[1].__scripts.OnLeave(r[1])
  draw({ page = 0 })
end)

T("rows: every meta reason the table lists; x3 only from 3; Fair value in table money; the star tip's evidence words", function()
  setAH(true)
  local r = snipeTable().rows
  local vary = entry(117, 5000, nil, { search = PLATE })
  vary.f.why = "vary"
  local two = entry(116, 55000, 60000, { search = search { name = "Open", maxPct = 0, minEv = "Solid" }, qty = 2 })
  local cents = entry(115, 30000, { v = 69901 }, { search = PLATE })
  draw({ rows = { vary, two, cents } })
  eq(r[1].meta.__text, "No price: prices vary a lot")
  eq(r[2].meta.__text, "Under your 1g minimum", "2 of them: no x2")
  eq(r[3].cells[3].__text, "6g 99s", "Fair value in table money: no copper (price money reads 6g 99s 01c)")
  draw({ showLeft = true, n = counts({ found = 10, match = 5 }), left = { entry(304, 1000, 100000, { left = "ilvl", lvl = 62, search = PLATE }),
    entry(305, 1000, 100000, { left = "nosuffix", search = PLATE }), entry(306, 1000, 100000, { left = "own", search = PLATE }),
    entry(307, 1000, 100000, { left = "commodity", search = PLATE }), entry(308, 1000, 100000, { left = "nobuy", search = PLATE }) } })
  eq(r[1].meta.__text, "Left out: item level 62", "the row's own item level")
  eq(r[2].meta.__text .. "|" .. r[3].meta.__text .. "|" .. r[4].meta.__text .. "|" .. r[5].meta.__text,
    "Left out: no suffix|Left out: your own listing|Left out: stackable|Left out: no buyout")
  local thin = search { name = "T", maxPct = 0.7, minEv = "Thin" }
  local solid = search { name = "S", maxPct = 0.7, minEv = "Solid" }
  draw({ rows = { entry(118, 30000, { v = 100000, ev = "Thin" }, { search = thin }), entry(119, 30000, { v = 100000, ev = "Solid" }, { search = solid }) } })
  eq(r[1].star.__shown, false, "a saved Thin reads as Some: Thin evidence never stars"); eq(r[1].meta.__text, "Too little data")
  eq(tipOf(r[2].starTip), "Passes this search's rule: at most 70% of resale, at least 1g profit, Solid evidence, and every saturation check.")
  draw({ page = 0 })
end)

T("rows: Risky from the ledger or the sell-through; You hold N for the exact name only, with its tooltip", function()
  local a = entry(105, 20000, 100000, { name = "Sinker", search = PLATE })
  local b = entry(106, 30000, 100000, { name = "Floater", search = PLATE })
  a.st = { obs = 5, str = 0.19 }
  draw({ rows = { a, b } })
  local r = snipeTable().rows
  eq(r[1].badges.risky.__shown, true, "sell-through 19% over 5 scans"); eq(r[2].badges.risky.__shown, false)
  eq(tipOf(r[1].badges.risky), "Risky: only 19% of its listings sold, over 5 scans")
  eq(r[1].badges.risky.label.__text, "Risky", "the badge's word")
  S.byName = { Floater = { item = { n = 2, wins = 0, medianROI = -0.01 }, open = {} },
    Sinker = { open = { { cost = 9288, posted = true, ask = 39900 }, { cost = 100 } } } }
  QF.onDeals[1]()
  eq(r[2].badges.risky.__shown, true); eq(tipOf(r[2].badges.risky), "Risky: you lost money on 2 of 2 flips")
  eq(r[1].yours.__shown, true); eq(r[1].yours.label.__text, "You hold 2")
  eq(tipOf(r[1].yours), "You bought one at 92s 88c and have it listed at 3g 99s (2 in all). Buy another only if you can sell both.")
  eq(r[2].yours.__shown, false, "no open lot")
  S.byName = { ["Sinker of the Bear"] = { open = { { cost = 100 } } } }
  QF.onDeals[1]()
  eq(r[1].yours.__shown, false, "another suffix of the item is not this one")
  a.name = "Sinker of the Defender"
  QF.onDeals[1]()
  eq(r[1].yours.__shown, false, "nor for a row with its own suffix")
  a.name = "Sinker"
  S.byName = { Sinker = { open = { { cost = 9288 } } } }
  QF.onDeals[1]()
  eq(tipOf(r[1].yours), "You bought one at 92s 88c and it is in your bags. Buy another only if you can sell both.")
  S.byName = nil
  draw({ page = 0 })
end)

-- the saturation warning (docs/V2_SELL_FOCUS_SPEC.md 24)
local function tipAll(f) -- f's whole tooltip: SetText's title, then each AddLine, joined by " | "; nil: none
  local n = #calls
  f.__scripts.OnEnter(f)
  local t = {}
  for i = n + 1, #calls do
    if calls[i].name == "GameTooltip:SetText" or calls[i].name == "GameTooltip:AddLine" then t[#t + 1] = calls[i].args[1] end
  end
  return #t > 0 and table.concat(t, " | ") or nil
end
T("saturation: a row with 2 or more listed gets 'N listed' and a tooltip of what is known; its reason stays; nothing sent", function()
  setAH(true)
  local r = snipeTable().rows
  local four = entry(120, 26969, { v = 69900 }, { search = PLATE, qty = 4, name = "Lofty Legguards", slot = "Legs", req = 50, ilvl = 55 })
  local two = entry(121, 30000, { v = 100000, wm = 4 }, { search = PLATE, qty = 2, name = "Fine Belt" })
  local one = entry(122, 26969, { v = 69900 }, { search = PLATE, name = "Lone Belt" })
  local dear = entry(123, 90000, 100000, { search = PLATE, qty = 3, name = "Dear Belt" })
  local r0 = requests()
  draw({ rows = { four, two, one, dear } })
  eq(r[1].badges.crowd.__shown, true, "★ with 4 listed"); eq(r[1].badges.crowd.label.__text, "4 listed")
  eq(r[1].meta.__text, "Legs · Req. 50 · ilvl 55 · ×4", "its reason and ×4 (the listed gate says saturated)")
  eq(r[2].badges.crowd.__shown, true, "from 2"); eq(r[2].badges.crowd.label.__text, "2 listed")
  eq(r[3].badges.crowd.__shown, false, "one listed: no badge"); eq(r[3].meta.__text, "Some evidence")
  eq(r[4].badges.crowd.__shown, true, "a warning on any row"); eq(r[4].meta.__text, "Over your 70% limit · ×3", "a non-deal keeps ×3")
  eq(colorOf(firstTexture(r[1].badges.crowd)), "2a1a00", "the amber (Stale) look")
  eq(r[2].meta.__text, "Some evidence", "its reason")
  -- a long name moves the badges to line 2: the meta text drops the slot, the Req., then shortens its words
  four.isNew, four.uncollected, four.name = true, true, "A name long enough to push the badges off the first line"
  QF.onDeals[1]()
  eq(lastPt(r[1].badges.crowd)[3], -20, "the badge on line 2, after NEW and Uncollected")
  local function x(b) return lastPt(r[1].badges[b])[2] end
  eq(x("new") < x("uncollected") and x("uncollected") < x("crowd"), true, "N listed is the last badge (24.2): " .. x("new") .. " " .. x("uncollected") .. " " .. x("crowd"))
  eq(r[1].meta.__text, "ilvl 55 · ×4", "room for the reason alone")
  four.uncollected = nil -- NEW and 4 listed only: room for the Req. but not the slot
  QF.onDeals[1]()
  eq(r[1].meta.__text, "Legs · Req. 50 · ilvl 55 · ×4", "NEW and 4 listed only: room for it all")
  four.uncollected = true
  four.st = { obs = 5, str = 0.19 } -- and Risky: less room still
  QF.onDeals[1]()
  eq(r[1].badges.risky.__shown, true); eq(r[1].meta.__text, "ilvl 55", "the reason alone")
  eq(r[1].meta.__w <= 344 - lastPt(r[1].meta)[2], true, "inside x 344")
  four.isNew, four.uncollected, four.name, four.st = nil, nil, "Lofty Legguards", four.f.st
  QF.onDeals[1]()
  eq(lastPt(r[1].badges.crowd)[3], -2, "on line 1 after the name")
  four.isNew = true
  QF.onDeals[1]()
  eq(x("new") < x("crowd"), true, "and after NEW on line 1: " .. x("new") .. " " .. x("crowd")); eq(lastPt(r[1].badges.new)[3], -2)
  four.isNew = nil
  QF.onDeals[1]()
  eq(tipAll(r[1].badges.crowd), "4 listed: may be saturated | 4 listed by other sellers, from 2g 69s 69c: a browse row shows only the cheapest price and how many."
    .. " | Click the row to search it: the answer says how many are listed now."
    .. " | Many copies at once can mean more supply than buyers, so it may be slow to resell. A warning: the row keeps its place.",
    "before its item search: the browse row's count and cheapest, no history known")
  -- the newest view of this item + suffix: the scan's, a Sell check's, or none at a fresh scan
  four.f.key = { prices = { 30000 }, n = 1, t = QF.now() - 3 * 3600, scan = true }
  local t = tipAll(r[1].badges.crowd)
  eq(t:match("| (At[^|]*) |"), "At your last scan, 3 h ago: 1 listed.")
  four.f.key.t = QF.now() - 3599
  eq(tipAll(r[1].badges.crowd):match("| (At[^|]*) |"), "At your last scan, 59 min ago: 1 listed.", "minutes under an hour")
  four.f.key.t = QF.now() - 3600
  eq(tipAll(r[1].badges.crowd):match("| (At[^|]*) |"), "At your last scan, 1 h ago: 1 listed.", "hours from an hour")
  four.f.key = { prices = { 30000, 31000 }, n = 2, t = QF.now() - 125 * 60 }
  eq(tipAll(r[1].badges.crowd):match("| (At[^|]*) |"), "At your last Sell check, 2 h ago: 2 listed.")
  four.f.key = { outs = {} }
  eq(tipAll(r[1].badges.crowd):match("| (At[^|]*) |"), nil, "no snapshot: nothing said")
  db.snap = { F = { t = 86400 * 1 } }
  eq(tipAll(r[1].badges.crowd):match("| (At[^|]*) |"), "At your last scan: none listed.", "a fresh scan without it")
  db.snap = { F = { t = 86400 * -2 } }
  eq(tipAll(r[1].badges.crowd):match("| (At[^|]*) |"), nil, "a scan 3 days before today: nothing said")
  db.snap = { F = { t = 86400 * 1 } }
  four.f.gear = false
  eq(tipAll(r[1].badges.crowd):match("| (At[^|]*) |"), nil, "goods: no per-suffix view")
  db.snap, four.f.gear, four.f.key = nil, true, nil
  four.f.name = "?" -- a grouped row (itemSuffix 0, its suffix unknown): its 4 are of several suffixes, no warning
  QF.onDeals[1]()
  eq(r[1].badges.crowd.__shown, false, "grouped: no badge"); eq(r[1].meta.__text, "Legs · Req. 50 · ilvl 55 · ×4", "its reason and ×4")
  four.f.name = nil
  QF.onDeals[1]()
  eq(requests(), r0, "drawing and hovering send nothing")
  -- the row's item search: how many others list it, how many under fair value; the badge follows that count
  S.search = {
    { auctionID = 1, buyoutAmount = 26969, quantity = 1, containsOwnerItem = false, containsAccountItem = false },
    { auctionID = 2, buyoutAmount = 40000, quantity = 1, containsOwnerItem = true, containsAccountItem = false },
    { auctionID = 3, buyoutAmount = 69899, quantity = 1, containsOwnerItem = false, containsAccountItem = false },
    { auctionID = 4, buyoutAmount = 69900, quantity = 1, containsOwnerItem = false, containsAccountItem = false },
    { auctionID = 5, buyoutAmount = 0, quantity = 1, containsOwnerItem = false, containsAccountItem = false },
    { auctionID = 6, buyoutAmount = 50000, quantity = 1, containsOwnerItem = false, containsAccountItem = true },
    { auctionID = 7, buyoutAmount = 120000, quantity = 2, containsOwnerItem = false, containsAccountItem = false }, -- 6g 00s each
  }
  click(r[1])
  eq(requests(), r0 + 1, "the row click: its one item search")
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(120))
  eq(four.seen.n .. "/" .. tostring(four.seen.under), "4/3", "others' listings with a buyout, and those under 6g 99s by unit price")
  eq(r[1].badges.crowd.label.__text, "4 listed", "the answer's count")
  eq(tipAll(r[1].badges.crowd), "4 listed: may be saturated | Its item search: 4 listings by other sellers, 3 under fair value (6g 99s)."
    .. " | Many copies at once can mean more supply than buyers, so it may be slow to resell. A warning: the row keeps its place.")
  eq(requests(), r0 + 1, "the answer sends nothing")
  S.search = { { auctionID = 1, buyoutAmount = 26969, quantity = 1, containsOwnerItem = false, containsAccountItem = false } }
  click(r[1]); fire("ITEM_SEARCH_RESULTS_UPDATED", key(120))
  eq(r[1].badges.crowd.__shown, false, "the others sold: 1 left, no warning"); eq(r[1].meta.__text, "Legs · Req. 50 · ilvl 55", "its reason back, no ×4")
  eq(tipAll(r[1].badges.crowd), nil, "and no tooltip")
  -- no fair value (a vendor flip): the count only
  local flip = entry(125, 4500, nil, { vendor = 6100, search = PLATE, name = "Axe", qty = 2 })
  draw({ rows = { flip } })
  S.search = { { auctionID = 1, buyoutAmount = 4500, quantity = 1, containsOwnerItem = false, containsAccountItem = false },
    { auctionID = 2, buyoutAmount = 4600, quantity = 1, containsOwnerItem = false, containsAccountItem = false } }
  click(r[1]); fire("ITEM_SEARCH_RESULTS_UPDATED", key(125))
  eq(tipAll(r[1].badges.crowd):match("^[^|]*| ([^|]*) |"), "Its item search: 2 listings by other sellers.", "no fair value: no under count")
  S.search = {}
  draw({ page = 0 })
end)

T("saturation through a real browse: the browse row's total, the order and the stars unchanged, nothing sent", function()
  db.searches = { search { name = "Sat" } }
  MARKET["130"], MARKET["131"] = 100000, 100000
  S.browse = { browseRow(130, 20000, { qty = 5 }), browseRow(131, 30000) }
  QF.runSearch(db.searches[1])
  browse()
  eq(rowIDs(), "130,131", "the saturated deal keeps its place by profit")
  local st = QF.snipe
  eq((st.rows[1].v.star or "-") .. (st.rows[2].v.star or "-"), "fullfull", "both stay ★")
  local r0 = requests()
  QF.onDeals[1]()
  local r = snipeTable().rows
  eq(r[1].badges.crowd.label.__text, "5 listed"); eq(r[1].badges.crowd.__shown, true); eq(r[2].badges.crowd.__shown, false)
  eq(requests(), r0, "nothing sent")
  db.searches, S.browse = {}, {}
  draw({ page = 0 })
end)

T("detail strip: the placeholder, the ruler, fair value with pips and sources, each verdict sentence, Price check > sends nothing", function()
  local D = SB().detail
  draw({})
  eq(D.hint.__shown, true); eq(D.hint.__text, "Click a row to see where its price sits and get Buy ready."); eq(D.verdict.__shown, false)
  local lofty = entry(14928, 26969, { v = 69900, wm = 4, wo = 3 }, { name = "Lofty", search = PLATE, slot = "Legs" })
  lofty.f.vm, lofty.f.vo, lofty.f.range = 74900, 63300, "req. 47-53"
  lofty.class, lofty.sub, lofty.inv = 4, 4, 7
  lofty.v.lost = 0
  draw({ opened = lofty })
  eq(D.hint.__shown, false); eq(D.ruler.__shown, true)
  eq(D.fair.__text, "Resale 6g 99s (fair 6g 99s)", "the base and the fair value")
  eq(D.ev.__shown, false, "the line is full"); eq(pipsOn(D.pips), 2, "Some: 2 pips")
  eq(D.src.__text, "Resale (some evidence). 4 similar items, 3 listings (long)",
    "where the base comes from, its evidence, then QF.fairSources' long words (Sell spec 23.4)")
  eq(D.verdict.__text, STAR .. " Deal: 39% of resale, about " .. QF.ui.signed(lofty.v.profit) .. " profit after the 5% cut.",
    "no deposit part with no lost deposit")
  lofty.v.lost = 2534
  QF.onDeals[1]()
  eq(D.verdict.__text, STAR .. " Deal: 39% of resale, about " .. QF.ui.signed(lofty.v.profit) .. " profit after the 5% cut and a 25s 34c deposit.")
  local cut = QF.cut
  QF.cut = function() return 0.15 end -- the Goblin AH
  QF.onDeals[1]()
  eq(D.verdict.__text, STAR .. " Deal: 39% of resale, about " .. QF.ui.signed(lofty.v.profit) .. " profit after the 15% cut and a 25s 34c deposit.",
    "the house's own cut")
  QF.cut = cut
  local function sentence(d) draw({ opened = d }); return D.verdict.__text end
  eq(sentence(entry(103, 4500, nil, { vendor = 6100, search = PLATE })), STAR .. " Vendor flip: a vendor pays 61s 00c for it, 16s 00c more than this price.")
  eq(sentence(entry(105, 33600, { v = 67200, ev = "Thin", wm = 4 }, { search = PLATE })), "Not a deal: too little data (long).",
    "a gate: its long words")
  local pre = "Resale (thin evidence). " -- the strip's line is full: the base's words and evidence lead the sources
  eq(D.src.__text:sub(1, #pre), pre); eq(pipsOn(D.pips), 1, "Thin: 1 pip")
  -- words too long for their room: the strip's 4 lines take the short words
  local srcs = QF.fairSources
  QF.fairSources = function(_, long) return long and ("Mostly " .. ("this item of the Knight "):rep(7)) or ("short " .. ("words "):rep(16)) end
  sentence(entry(105, 33600, { v = 67200, ev = "Thin", wm = 4 }, { search = PLATE }))
  eq(D.src.__text, pre .. "short " .. ("words "):rep(16), "over the strip's 4 lines: the short words")
  QF.fairSources = function(_, long) return long and "Mostly this item of the Knight (61%): 2 listed" or "short" end
  sentence(entry(105, 33600, { v = 67200, ev = "Thin", wm = 4 }, { search = PLATE }))
  eq(D.src.__text, pre .. "Mostly this item of the Knight (61%): 2 listed", "the long words when they fit")
  local gear = "Mostly this item of the Knight (50%): 3 listed from 6g 83s, checked 2 min ago · similar items of the Knight 37% (3, req. 52-58)"
  QF.fairSources = function(_, long) return long and gear or "short" end
  sentence(entry(105, 33600, { v = 67200, ev = "Thin", wm = 4 }, { search = PLATE }))
  QF.fairSources = srcs
  eq(D.src.__text, pre .. "short", "with the base's words, 151 characters: over the 4 lines, the short words")
  draw({ opened = entry(114, 30000, { v = 100000, ev = "Solid" }, { search = PLATE }) })
  eq(D.src.__text:sub(1, 25), "Resale (solid evidence). "); eq(pipsOn(D.pips), 3, "Solid: 3 pips")
  eq(sentence(entry(107, 9212, 15000, { search = PLATE })), "Not a deal: under your 1g minimum (long).")
  eq(sentence(entry(108, 34500, 39900, { search = PLATE })), "Not a deal: over your 70% limit (long).")
  eq(sentence(entry(109, 46700, 39900, { search = search { name = "O", maxPct = 0 } })), "Not a deal: above resale (long).")
  local listed = entry(126, 30000, { v = 100000, copies = 3 }, { search = PLATE })
  eq(listed.v.gate, "listed"); eq(sentence(listed), "Not a deal: too many copies (long).", "a saturation gate")
  eq(sentence(entry(110, 30000, { v = 100000, ev = "Some" }, { search = search { name = "S", minEv = "Solid", maxPct = 0.7 } })),
    "Not starred: Some evidence; this search asks for Solid.")
  eq(sentence(entry(111, 5000, nil, { search = PLATE })), "No fair value yet: too few prices.")
  eq(D.fair.__text, "No fair value yet"); eq(D.src.__text, "Too few prices"); eq(D.ruler.__shown, false)
  eq(sentence(entry(112, 5000, 100000, { loading = true, search = PLATE })), "Name still loading: checked again when it arrives.")
  eq(sentence(entry(113, 5000, 100000, { left = "suffix", sfxName = "of the Wolf", search = PLATE })),
    "Left out: other suffix (of the Wolf). Show matches to go back.")
  local shown
  local real = QF.showPrice
  QF.showPrice = rec("QF.showPrice", function(x) shown = x end)
  local r0 = requests()
  eq(D.market.__text, "Price check >")
  click(D.market)
  eq(shown, QF.snipe.opened, "Price check > opens the row's item"); eq(requests(), r0, "and sends nothing")
  eq(tipOf(D.market), "Opens this item in Price check, at this row's price. Sends nothing.")
  QF.showPrice = real
  draw({ page = 0 })
end)

T("footer: the status words; Next's labels, key cap and primary look before a search; Buy's labels and the name line", function()
  setAH(true)
  db.searches = { search { name = "A" }, search { name = "B" } }
  local B = SB()
  S.bindKey = "F5"
  draw({ current = false, i = 0, page = 0, status = false })
  eq(B.status.__text, "No search yet"); eq(B.next.__text, "Next search · A"); eq(B.next.kind, "primary", "before any search: primary")
  eq(tipOf(B.next), "Runs A, the next search in rotation. Sends 1 search.")
  local cap = find(function(f) return f.__parent == B.next and rawget(f, "label") end)
  eq(cap.__shown, true); eq(cap.label.__text, "F5", "the key cap")
  local nfs = B.next:GetFontString()
  eq(lastPt(nfs)[2], math.floor((248 - nfs.__w - (cap.__w + 6)) / 2), "the label and its key cap centred as a pair")
  draw({ current = db.searches[1], page = 1, status = "done" })
  eq(B.status.__text, "A · page 1 loaded · 12 s ago"); eq(B.next.__text, "Next page · A page 2"); eq(B.next.kind, "secondary")
  eq(tipOf(B.next), "Gets page 2 of A. Sends 1 search.")
  db.searches[1].name = "A search name far too long for the Next button"
  QF.onDeals[1]()
  eq(B.next:GetFontString().__w, 248 - 16 - cap:GetWidth() - 6, "a long label ends where the key cap's room starts")
  db.searches[1].name = "A"
  for st, text in pairs({ closed = "Open the Auction House", busy = "Busy: press again", none = "No saved searches yet",
    opening = "Checking...", target = "Ready to buy", nolisting = "Sold out: someone bought it", gone = "Sold out: next one isn't a deal",
    replaced = "Replaced by another search", query = "Searching A...", more = "Loading page 2..." }) do
    draw({ current = db.searches[1], page = 1, status = st })
    eq(B.status.__text, text, st)
  end
  draw({ current = db.searches[1], page = 3, full = true, status = "done" })
  eq(B.status.__text, "A · all 3 pages loaded · 12 s ago"); eq(B.next.__text, "Next search · B")
  draw({ current = db.searches[1], page = 1, owned = false, replaced = true })
  eq(B.next.__text, "Search again · A"); eq(tipOf(B.next), "Runs A again. Sends 1 search.")
  S.bindKey = nil
  QF.onDeals[1]()
  eq(cap.__shown, false, "no key: no cap"); eq(tipOf(B.next), "Runs A again. Sends 1 search. Set a key in Key Bindings > QuickFlips.")
  -- Buy
  local buy = B.buy
  draw({ target = false })
  eq(buy.__text, "Click a deal to check it, then Buy"); eq(buy.__enabled, false); eq(B.nameLine.__text, "")
  draw({ status = "opening" })
  eq(buy.__text, "Checking...")
  draw({ target = { auctionID = 1, buyout = 26969, name = "Lofty Legguards", key = "1:0:0:0", t = S.time } })
  eq(buy.__text, "Buy · 2g 69s 69c"); eq(buy.__enabled, true); eq(B.nameLine.__text, "Lofty Legguards", "the name over Buy")
  S.money = 100
  QF.onDeals[1]()
  eq(buy.__text, "Not enough gold"); eq(buy.__enabled, false)
  S.money = 10 ^ 9
  setAH(false)
  QF.onDeals[1]()
  eq(buy.__text, "Open the Auction House")
  setAH(true)
  draw({ page = 0 })
end)

T("state card: before a search, A, B, C and D with their buttons; what each sends; no thin link", function()
  S.bindKey = "F5"
  local p = plate({ minLevel = 58, maxLevel = 60, qualities = { 4 } })
  db.searches = { p }
  local card = SB().card
  draw({ current = false, i = 0, page = 0 })
  eq(noteText(), "Press F5 or click Plate to search."); eq(card.bar.__shown, false, "no stage is 0 yet")
  S.bindKey = nil
  QF.onDeals[1]()
  eq(noteText(), "Click Next or Plate to search. Tip: set a key in Key Bindings > QuickFlips.")
  db.searches = {}
  QF.onDeals[1]()
  eq(noteText(), "Press Scan first (about a minute): it prices every item. Make a saved search with + New search, then click Next.")
  local snap = db.snap
  db.snap = { [QF.house()] = { t = QF.now(), n = 0, i = {} } }
  for _, fn in ipairs(QF.onScanDone) do fn() end -- a finished scan alone repaints the card (no deal list to rejudge)
  eq(noteText(), "Make a saved search with + New search, then click Next.", "scanned: no Scan first")
  db.snap = snap
  db.searches = { p }
  S.bindKey = "F5"
  draw({ current = p, full = true })
  eq(noteText(), "The Auction House has no listings for this search right now. It asked for: Plate armor, required level 58-60, Epic. "
    .. "Try a wider level range or Rare quality.")
  eq(card.bar.__shown, true, "a 0 stage: the amber bar")
  eq(card.buttons.edit.__shown, true); eq(card.buttons.load.__shown, false); eq(card.buttons.scan.__shown, false)
  draw({ current = p, n = counts({ found = 500, left = { suffix = 431, nosuffix = 63, own = 6 } }), left = { entry(301, 1000, 100000, { left = "own" }) } })
  eq(noteText(), "None of the first 500 cheapest ends in any of your 4 suffixes: 431 have other suffixes, 63 none, 6 are yours. "
    .. "More are on the server: press F5 for page 2.")
  eq(card.buttons.load.__shown and card.buttons.left.__shown and card.buttons.edit.__shown, true, "Load more, Show left-out, Edit search")
  local m0 = count("C_AuctionHouse.RequestMoreBrowseResults")
  click(card.buttons.load)
  eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m0 + 1, "Load more: one request")
  local r0 = requests()
  click(card.buttons.left)
  eq(QF.snipe.showLeft, true); eq(card.buttons.left.__text, "Hide left-out", "the card stays with Hide left-out")
  click(card.buttons.left)
  eq(requests(), r0, "Show / Hide left-out send nothing")
  click(card.buttons.edit)
  eq(editorFrame().__shown, true, "Edit search opens the editor"); eq(requests(), r0, "nothing sent")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == editorFrame() end))
  draw({ current = p, full = true, n = counts({ found = 500, left = { suffix = 431, nosuffix = 63, own = 6 } }), left = { entry(301, 1000, 100000, { left = "own" }) } })
  eq(card.buttons.load.__shown, false, "every page loaded: no Load more"); eq(card.buttons.left.__shown, true)
  local none = entry(201, 30000, nil, { search = PLATE })
  draw({ current = p, full = true, rows = { none }, noScan = true, n = counts({ found = 1, match = 1 }) })
  eq(noteText(), "QuickFlips prices items from a full scan of the Auction House, and you haven't scanned yet. Scan now: about a "
    .. "minute, and it can run once every 15 minutes.")
  eq(card.buttons.scan.__shown, true); eq(card.buttons.scan.kind, "primary"); eq(card.buttons.scan.__w, 200); eq(card.buttons.scan.__h, 44)
  eq(card.__h, 44 + 16, "the card: its tallest button (taller than the text) plus 16")
  local scans = count("QF.startScan")
  click(card.buttons.scan)
  eq(count("QF.startScan"), scans + 1, "Scan now: one scan")
  S.scan = { running = false, nextIn = 702 }
  QF.onDeals[1]()
  eq(card.buttons.scan.__text, "Next scan in 11:42"); eq(card.buttons.scan.__enabled, false, "the cooldown")
  S.scan = nil
  local thin = entry(105, 33600, { v = 67200, ev = "Thin", wm = 4 }, { name = "High Chief's Legguards", search = p })
  local close = entry(108, 34500, 39900, { name = "Templar Crown", search = p })
  draw({ current = p, rows = { close }, n = counts({ found = 500, match = 1, priced = 1 }) })
  eq(noteText(), "No " .. STAR .. " deals right now. Closest: Templar Crown at 86% of resale (over your 70% limit (long)). This is "
    .. "page 1 of the cheapest: press F5 for page 2.")
  eq(card.buttons.thin, nil, "no thin link")
  eq(card.text.__w, 696, "the text takes the card's width")
  draw({ current = p, rows = { thin, close }, n = counts({ found = 500, match = 2, priced = 2, deals = 1 }) })
  eq(noteText(), nil, "★ deals listed: no card")
  S.bindKey = nil
  draw({ page = 0 })
end)

-- Saved-search editor v2 (8) -------------------------------------------------------------------------------------
local function openOn(s) -- the editor on saved search s (or a new one)
  db.searches = { s }
  draw({ current = s })
  click(SB().editBtn)
  return editorFrame()
end
local function chipNamed(list, name) for _, c in ipairs(list) do if c.label.__text == name then return c end end end
local function shownSlots(ed)
  local t = {}
  for _, c in ipairs(ed.schips) do if c.__shown then t[#t + 1] = c.label.__text end end
  return table.concat(t, ",")
end
local function save(ed) click(find(function(f) return f.__text == "Save" and f.__parent == ed end)) end

T("editor: type chips to classes and back; all six as the plain 4; an unknown entry kept; an old plain search byte for byte", function()
  local ed = openOn(search { name = "W", classes = { 2 } })
  eq(chipNamed(ed.tchips, "Weapons").on, true); eq(chipNamed(ed.tchips, "Plate").on, false); eq(ed.allSlots.__shown, false, "no armor: no slots")
  save(ed)
  eq(dump(db.searches[1].classes), dump({ 2 }), "Weapons: the plain class 2, byte for byte")
  for _, old in ipairs({ { 4 }, { 9 }, { 15 }, { 4, 2 } }) do
    ed = openOn(search { name = "O", classes = old })
    save(ed)
    eq(dump(db.searches[1].classes), dump(old), "an old plain search: " .. dump(old))
  end
  ed = openOn(search { name = "A", classes = { 4 } })
  for _, n in ipairs({ "Cloth", "Leather", "Mail", "Plate", "Shields", "Jewelry & other" }) do eq(chipNamed(ed.tchips, n).on, true, n .. " on") end
  click(chipNamed(ed.tchips, "Mail")); click(chipNamed(ed.tchips, "Plate")); click(chipNamed(ed.tchips, "Shields"))
  click(chipNamed(ed.tchips, "Jewelry & other"))
  save(ed)
  eq(dump(db.searches[1].classes), dump({ 4, AR(1), AR(2) }), "Cloth + Leather")
  ed = openOn(search { name = "J", classes = {} })
  click(chipNamed(ed.tchips, "Jewelry & other"))
  save(ed)
  eq(dump(db.searches[1].classes), dump({ 4, AR(0) }), "Jewelry & other is the Generic subclass 0, not Cloth")
  ed = openOn(search { name = "K", classes = { 4, AR(4), { class = 2, sub = 7 } } })
  save(ed)
  eq(dump(db.searches[1].classes), dump({ 4, AR(4), { class = 2, sub = 7 } }), "a weapon subclass entry kept as it is")
  ed = openOn(search { name = "R", classes = {} })
  click(chipNamed(ed.tchips, "Recipes")); click(chipNamed(ed.tchips, "Other"))
  save(ed)
  eq(dump(db.searches[1].classes), dump({ 9, 15 }))
end)

T("editor: only the chosen types' slots; All slots saves none; a few save one each; the old slots note, its popover, the second search", function()
  local p = plate()
  local ed = openOn(p)
  eq(shownSlots(ed), "Head,Shoulder,Chest,Wrist,Hands,Waist,Legs,Feet", "Plate: its 8 slots, never Neck or Back")
  eq(ed.allSlots.on, true, "all 8 picked: All slots")
  eq(ed.note.__shown, true); eq(ed.note.label.__text, "Save removes 5 slots that never match")
  eq(tipOf(ed.allSlots), "All 8 plate slots: sends one filter. Pick a few to send one per slot.")
  click(chipNamed(ed.tchips, "Cloth"))
  eq(shownSlots(ed), "Head,Shoulder,Back,Chest,Wrist,Hands,Waist,Legs,Feet", "Cloth adds Back")
  eq(ed.note.label.__text, "Save removes 4 slots that never match", "Back can match now")
  click(chipNamed(ed.tchips, "Cloth"))
  local r0 = requests()
  local before = dump(p)
  click(ed.note.details)
  eq(ed.pop.__shown, true, "details: the popover")
  eq(ed.pop.body.__text, "Your old Plate search also ticked Neck, Back, Finger, Trinket and Off-hand. No Plate item uses those slots, "
    .. "so they never matched anything. Save removes them.")
  eq(ed.pop.after.__text, "Cloth cloaks + Jewelry & other, with the same 4 suffixes, levels and deal rule. Sends nothing.")
  click(find(function(f) return f.__text == "Make a second search for cloaks & jewelry" end))
  eq(#db.searches, 2, "saved as its own search"); local s2 = db.searches[2]
  eq(s2.name, "Cloaks & jewelry"); eq(dump(s2.classes), dump({ 4, AR(1), AR(0), AR(nil, 16), AR(nil, 2), AR(nil, 11), AR(nil, 12), AR(nil, 23) }))
  eq(dump(s2.suffixes), dump(p.suffixes)); eq(s2.minLevel .. "-" .. s2.maxLevel, "45-60"); eq(s2.maxPct, 0.7)
  eq(ed.pop.__shown, false); eq(ed.status.__text, 'Saved a second search, "Cloaks & jewelry". Sent nothing.')
  eq(db.searches[1], p, "the edited search itself is not saved"); eq(dump(p), before, "nor changed"); eq(requests(), r0, "nothing sent")
  click(ed.note.details)
  click(find(function(f) return f.__text == "Make a second search for cloaks & jewelry" end))
  eq(db.searches[3].name, "Cloaks & jewelry 2", "a taken name gets a number")
  save(ed)
  eq(dump(db.searches[1].classes), dump({ 4, AR(4) }), "Save drops the impossible slots and, all 8 picked, the slot entries")
  eq(ed.note.label.__text, "|cff5fe08fRemoved Neck, Back, Finger, Trinket and Off-hand.|r")
  ed = openOn(search { name = "L", classes = { 4, AR(4) } })
  click(chipNamed(ed.schips, "Legs")); click(chipNamed(ed.schips, "Chest"))
  eq(ed.allSlots.on, false)
  save(ed)
  eq(dump(db.searches[1].classes), dump({ 4, AR(4), AR(nil, 5), AR(nil, 7) }), "two slots: one entry each")
  ed = openOn(db.searches[1])
  eq(chipNamed(ed.schips, "Legs").on and chipNamed(ed.schips, "Chest").on, true, "they open picked")
  click(ed.allSlots)
  save(ed)
  eq(dump(db.searches[1].classes), dump({ 4, AR(4) }), "All slots saves no slot entry")
  ed = openOn(db.searches[1])
  for _, c in ipairs(ed.schips) do if c.__shown then click(c) end end
  save(ed)
  eq(dump(db.searches[1].classes), dump({ 4, AR(4) }), "every shown slot picked one by one: no slot entry either")
end)

T("editor: Evidence at least (Some, Solid) and Similar items are saved and used; the read-back follows every change", function()
  local ed = openOn(search { name = "E", classes = { 4, AR(4) }, suffixes = {} })
  eq(ed.ev.i, 1, "Some by default"); eq(#ed.ev.parts, 2, "Some and Solid only"); eq(ed.inputs.sim.__text, "3", "opt.sim for an old search")
  click(ed.ev.parts[2])
  eq(ed.ev.i, 2)
  assert(ed.read.__text:find("Solid evidence", 1, true), ed.read.__text)
  ed.inputs.sim.__text = "5"
  save(ed)
  local s = db.searches[1]
  eq(s.minEv, "Solid"); eq(s.sim, 5)
  eq(QF.ruleOf(s).minEv, "Solid", "the rule reads it")
  -- a Some row: no star with Solid, ★ with Some
  MARKET["105"] = { v = 100000, wm = 4 }
  S.browse = { browseRow(105, 30000) }
  setAH(true)
  QF.runSearch(s)
  browse()
  eq(QF.snipe.rows[1].v.star, nil, "Some evidence, Solid asked"); eq(QF.snipe.rows[1].v.why, "minev")
  eq(lastCall("QF.ctx").args[1], 5, "the batch's ctx gets the search's similar window")
  s.minEv = nil
  QF.snipe.filter = "deals"
  QF.runSearch(s)
  eq(QF.snipe.filter, "match", "a new search lists every row again")
  browse()
  eq(QF.snipe.rows[1].v.star, "full", "Some again: ★")
  MARKET["105"] = nil
end)

T("editor: Similar items, uncollected and the two chips round-trip on Save; a new search starts at opt.sim; no negatives", function()
  local ed = openOn(search { name = "R", classes = { 4, AR(4) }, sim = 5, uncollected = true })
  eq(ed.inputs.sim.__text, "5", "the search's own Similar items, not opt.sim's 3")
  eq(ed.uncollected.__checked, true, "Only appearances I haven't collected, as saved")
  eq(ed.rotate.on and ed.sound.on, true, "both chips on")
  tick(ed.uncollected, false)
  click(ed.rotate); click(ed.sound)
  eq(ed.rotate.on or ed.sound.on, false, "a click toggles each chip")
  save(ed)
  local x = db.searches[1]
  eq(x.sim, 5, "Save keeps 5"); eq(x.uncollected, false); eq(x.rotate, false); eq(x.sound, false)
  ed = openOn(x)
  eq(ed.inputs.sim.__text, "5"); eq(ed.uncollected.__checked, false); eq(ed.rotate.on, false)
  tick(ed.uncollected, true); click(ed.rotate)
  save(ed)
  eq(db.searches[1].uncollected, true, "ticked and saved"); eq(db.searches[1].rotate, true, "back in the rotation")
  ed = openOn(db.searches[1])
  for _, f in ipairs({ { "minLevel", "Req. level" }, { "maxPct", "Price at most" }, { "silver", "Profit at least" }, { "sim", "Similar items" },
    { "ilvlMax", "Item level" } }) do
    local was = ed.inputs[f[1]].__text
    ed.inputs[f[1]].__text = "-5"
    save(ed)
    eq(ed.status.__text, "|cffff8a7aNot a valid number: " .. f[2] .. "|r", f[1] .. " below 0")
    eq(ed.__shown, true, f[1] .. ": not saved")
    ed.inputs[f[1]].__text = was
  end
  ed.inputs.sim.__text = "7"
  click(ed.addSfx)
  eq(ed.sec2sum.__text, "At most 60% of resale, 1g+ profit, Some evidence or better, similar within 7 levels, vendor flips on.",
    "section 2 folded: the summary reads the boxes")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == ed end))
  eq(db.searches[1].sim, 5, "Cancel kept it")
  db.opt.sim = 5
  click(SB().newChip)
  eq(editorFrame().inputs.sim.__text, "5", "a new search starts at opt.sim")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == ed end))
  db.opt.sim = 3
end)

T("editor: the left column fits its inset with Type and Slots wrapped to 3 rows and the old slots note; 1 slot in the singular", function()
  local ed = openOn(search { name = "Body armor", classes = { 4, AR(1), AR(2), AR(3), AR(4), AR(nil, 1), AR(nil, 3), AR(nil, 5), AR(nil, 7),
    AR(nil, 10), AR(nil, 8), AR(nil, 2) }, minLevel = 45, maxLevel = 60, qualities = { 2, 3, 4 } })
  eq(ed.note.__shown, true, "Neck can't be Cloth, Leather, Mail or Plate")
  eq(ed.note.label.__text, "Save removes 1 slot that never matches")
  click(ed.note.details)
  eq(ed.pop.body.__text, "Your old Body armor search also ticked Neck. No Cloth, Leather, Mail or Plate item uses that slot, so it never "
    .. "matched anything. Save removes it.")
  click(find(function(f) return f.__text == "Close" and f.__parent == ed.pop end))
  -- the Name has row (28 tall) ends inside the 352 px inner area: at 7 px a byte Type and Slots take 3 rows each, so with
  -- the note it would end at 366; the chips are then 20 tall, 2 apart
  local function nameHasBottom() return -lastPt(ed.inputs.text)[5] - 10 + 28 end
  eq(chipNamed(ed.tchips, "Plate").__h, 24, "with room: 24 px chips"); assert(nameHasBottom() <= 352, "ends at " .. nameHasBottom())
  local function made()
    local n = 0
    for _, c in ipairs(calls) do if c.name == "CreateFrame" or c.name:find(":Create") then n = n + 1 end end
    return n
  end
  local real, before = M.GetStringWidth, made()
  M.GetStringWidth = function(f) return #(tostring(f.__text or "")) * 7 end
  click(ed.ev.parts[2]) -- a refresh at those widths
  eq(chipNamed(ed.tchips, "Plate").__h, 20, "tight: 20 px chips"); eq(chipNamed(ed.schips, "Head").__h, 20)
  eq(nameHasBottom(), 334, "Name has ends inside the inset")
  M.GetStringWidth = real
  click(ed.ev.parts[2])
  eq(chipNamed(ed.tchips, "Plate").__h, 24, "room again: 24 px")
  eq(made(), before, "the tight relayout and back create no frames, font strings or textures")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == ed end))
  -- reachable while editing: tick Jewelry & other, pick Neck, untick Jewelry & other
  ed = openOn(search { name = "Legs", classes = { 4, AR(4), AR(nil, 7) } })
  eq(ed.note.__shown, false)
  click(chipNamed(ed.tchips, "Jewelry & other")); click(chipNamed(ed.schips, "Neck")); click(chipNamed(ed.tchips, "Jewelry & other"))
  eq(ed.note.label.__text, "Save removes 1 slot that never matches", "Neck dropped again")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == ed end))
end)

T("the scroll thumb only while rows are hidden, at least 16 tall; the warning icon only on an amber more-pages line", function()
  setAH(true)
  local track = snipeTable().track
  local many = {}
  for i = 1, 100 do many[i] = entry(600 + i, 5000, nil, { search = PLATE }) end
  draw({ rows = { many[1], many[2], many[3] } })
  eq(track.thumb.__shown, false, "every row shown: no thumb")
  draw({ rows = many })
  eq(track.thumb.__shown, true, "rows hidden: the thumb"); eq(track.thumb.__h, 16, "a few of 100 rows: the 16 px minimum")
  local icon = find(function(f) return f.__tex == QF.ui.ALERT and f.__parent == SB() end)
  draw({})
  eq(icon.__shown, true, "more pages on the server: the icon")
  draw({ full = true })
  eq(moreText(), "All listings loaded"); eq(icon.__shown, false, "complete: no icon")
  draw({ page = 0 })
end)

T("copy says 1 of a thing in the singular: the deal stage, its tips", function()
  draw({ n = counts({ found = 10, match = 3, priced = 2, deals = 1 }) })
  local fun = SB().fun
  eq(funnelText(), "10+ found (cheapest first, page 1) > 3 match your filters > 2 have a resale > 1 deal")
  eq(tipOf(fun.stages[3]), "1 has no resale value: too little data so far.")
  eq(tipOf(fun.stages[4]), "1 priced listing is not a deal: over your 70% limit, under 1g profit, or another check (each row says "
    .. "which). Click to list only the 1 deal.")
  draw({ page = 0 })
end)

T("editor: section 2 and the picker are never both open; tokens in 2 rows with +N more; the picker pages by 10, checked first", function()
  S.sfx = {}
  for i = 1, 25 do S.sfx[i] = ("of the Suffix %02d"):format(i) end
  local p = search { name = "S", classes = { 4 }, suffixes = { "of the Suffix 20", "of the Suffix 03", "of the Suffix 11", "of the Suffix 07",
    "of the Suffix 15", "of the Suffix 01" } }
  local ed = openOn(p)
  eq(ed.picker.__shown, false); eq(ed.sec2sum.__shown, false, "section 2 open")
  local shown = 0
  for _, t in ipairs(ed.tokens) do if t.__shown then shown = shown + 1 end end
  eq(ed.moreSfx.__shown, true, "more tokens than 2 rows: +N more"); eq(ed.addSfx.__shown, true, "+ Add suffix: the title line's link")
  eq(shown, 4, "two 130 px tokens a row"); eq(ed.moreSfx.label.__text, "+2 more"); eq(ed.anySfx.__shown, false)
  click(ed.moreSfx)
  eq(ed.picker.__shown, true, "+N more opens the picker"); eq(ed.sec2sum.__shown, true, "and folds section 2")
  eq(ed.inputs.maxPct.__shown, false, "folded: its rows hidden")
  local labels = {}
  for i, cb in ipairs(ed.boxes) do labels[i] = cb.label.__text end
  eq(table.concat(labels, "|", 1, 6), "of the Suffix 01|of the Suffix 03|of the Suffix 07|of the Suffix 11|of the Suffix 15|of the Suffix 20",
    "checked first, A-Z")
  eq(ed.boxes[1].__checked, true); eq(ed.boxes[7].__checked, false); eq(ed.boxes[7].label.__text, "of the Suffix 02", "then the rest A-Z")
  eq(ed.page.__text, "15 more"); eq(ed.holder.__text, "Filter 25 known suffixes")
  click(ed.page)
  eq(ed.boxes[1].label.__text, "of the Suffix 08", "the next 10"); eq(ed.page.__text, "5 more")
  ed.boxes[1].__checked = true; click(ed.boxes[1])
  eq(ed.boxes[1].label.__text, "of the Suffix 08", "the order holds while open")
  ed.picker.__scripts.OnMouseWheel(ed.picker, -1)
  eq(ed.page.__text, "Back to the top"); click(ed.page)
  eq(ed.boxes[1].label.__text, "of the Suffix 01")
  click(ed.sec2)
  eq(ed.picker.__shown, false, "opening section 2 closes the picker"); eq(ed.sec2sum.__shown, false)
  save(ed)
  eq(#db.searches[1].suffixes, 7, "the checked one added"); eq(db.searches[1].suffixes[1], "of the Suffix 01", "saved A-Z")
  local function tokens(e) local n = 0; for _, t in ipairs(e.tokens) do if t.__shown then n = n + 1 end end; return n end
  ed = openOn(search { name = "F", classes = { 4 }, suffixes = { "of the Suffix 01", "of the Suffix 02", "of the Suffix 03", "of the Suffix 04" } })
  eq(tokens(ed), 4, "four suffixes: every token in 2 rows"); eq(ed.moreSfx.__shown, false); eq(ed.anySfx.__shown, false)
  ed = openOn(search { name = "E", classes = { 4 } })
  eq(tokens(ed), 0); eq(ed.anySfx.__shown, true, "none picked: Empty = any suffix"); eq(ed.addSfx.__shown, true)
  S.sfx = nil
end)

T("editor: two-step Delete; Save sends nothing, Save and search one; Cancel and < Snipe discard; validation; the Tab order", function()
  local a, b = search { name = "A" }, search { name = "B" }
  db.searches = { a, b }
  draw({ current = a })
  click(SB().editBtn)
  local ed = editorFrame()
  eq(ed.del.__shown, true, "Delete for a saved search")
  local r0 = requests()
  click(ed.del)
  eq(ed.del.__text, "Yes, delete"); eq(ed.status.__text, 'Delete "A" for good? Click Yes, delete. Sends nothing.')
  eq(#db.searches, 2, "not deleted on one click")
  click(ed.ev.parts[2])
  eq(ed.del.__text, "Delete", "any other click puts it back"); eq(ed.status.__text, "")
  click(ed.del); click(ed.del)
  eq(names(), "B", "deleted on the second click"); eq(ed.__shown, false, "and the editor closes"); eq(requests(), r0)
  click(SB().newChip)
  eq(ed.del.__shown, false, "no Delete for a new search")
  click(find(function(f) return f.__text == "Save" and f.__parent == ed end))
  eq(ed.status.__text, "|cffff8a7aName is required.|r")
  ed.inputs.name.__text = "B"
  save(ed)
  eq(ed.status.__text, "|cffff8a7aAnother search already has that name.|r")
  ed.inputs.name.__text, ed.inputs.maxPct.__text = "C", "x"
  save(ed)
  eq(ed.status.__text, "|cffff8a7aNot a valid number: Price at most|r")
  ed.inputs.maxPct.__text, ed.inputs.gold.__text, ed.inputs.silver.__text = "55", "1", "50"
  save(ed)
  eq(names(), "B,C", "a new search goes last"); eq(db.searches[2].maxPct, 0.55, "percent to fraction")
  eq(db.searches[2].minProfit, 15000, "gold and silver to copper"); eq(db.searches[2].minEv, "Some"); eq(db.searches[2].sim, 3)
  eq(requests(), r0, "Save sends nothing")
  click(SB().editBtn)
  ed.inputs.name.__text = "C2"
  setAH(true)
  click(find(function(f) return f.__text == "Save and search" end))
  eq(requests(), r0 + 1, "Save and search: one SendBrowseQuery"); eq(QF.snipe.current.name, "C2")
  click(SB().editBtn)
  ed.inputs.name.__text = "Changed"
  click(find(function(f) return f.__text == "Cancel" and f.__parent == ed end))
  eq(names(), "B,C2", "Cancel discards")
  click(SB().editBtn)
  ed.inputs.name.__text = "Changed"
  click(find(function(f) return f.__text == "< Snipe" end))
  eq(names(), "B,C2", "< Snipe discards"); eq(SB().__shown, true)
  -- Tab: Name, Req. from, Req. to, Name has, then section 2's boxes; the filter box only with the picker open
  click(SB().editBtn)
  local order, at = {}, ed.inputs.name
  for _ = 1, 11 do
    order[#order + 1] = at
    at.__scripts.OnTabPressed(at)
    at = S.focus
  end
  local I = ed.inputs
  eq(order[2] == I.minLevel and order[3] == I.maxLevel and order[4] == I.text and order[5] == I.maxPct and order[6] == I.gold
    and order[7] == I.silver and order[8] == I.sim and order[9] == I.ilvlMin and order[10] == I.ilvlMax and order[11] == I.name, true,
    "Tab order, wrapping without the filter box")
  S.shift = true
  I.name.__scripts.OnTabPressed(I.name)
  eq(S.focus, I.ilvlMax, "Shift-Tab goes back"); S.shift = false
  click(ed.addSfx)
  I.text.__scripts.OnTabPressed(I.text)
  eq(S.focus, I.filter, "the picker open: its filter box, section 2's boxes skipped while it is folded")
  I.filter.__scripts.OnTabPressed(I.filter)
  eq(S.focus, I.name, "and round to the name")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == ed end))
end)

T("paging: one RequestMoreBrowseResults per press while Snipe owns an incomplete browse; pages merge; then the next search", function()
  setAH(true)
  db.searches = { search { name = "P1" }, search { name = "P2" } }
  local st = QF.snipe
  st.i, st.current, st.replaced, st.owned = 0, nil, nil, false
  for id = 400, 409 do MARKET[tostring(id)] = 100000 end
  S.full = false
  S.browse = { browseRow(400, 10000), browseRow(401, 95000) }
  local r0, m0 = requests(), count("C_AuctionHouse.RequestMoreBrowseResults")
  G.QuickFlips_Next(); browse()
  eq(requests(), r0 + 1); eq(st.owned, true); eq(st.full, false); eq(st.page, 1); eq(st.current.name, "P1")
  G.QuickFlips_Next()
  eq(requests(), r0 + 2, "one request"); eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m0 + 1, "a page, not a new search")
  eq(st.waiting, "more"); eq(st.status, "more")
  S.time = S.time + 4
  G.QuickFlips_Next()
  eq(requests(), r0 + 2, "within 5 s of the page request: nothing"); eq(st.status, "wait")
  S.time = S.time + 1
  G.QuickFlips_Next()
  eq(requests(), r0 + 3, "5 s on: asked again"); eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m0 + 2)
  G.QuickFlips_Next()
  eq(requests(), r0 + 3, "pressed again at once: nothing"); eq(st.status, "wait")
  added({ browseRow(402, 20000), browseRow(400, 9000) }) -- 400 again, cheaper: it replaces the page-1 entry
  eq(st.page, 2); eq(st.waiting, nil); eq(st.full, false)
  eq(st.status, "done", "the page arrived after a wait press: no longer loading")
  eq(rowIDs(), "400,402,401", "merged, judged and re-sorted")
  eq(#st.all, 3, "a repeated ItemKey is counted once"); eq(st.n.found, 3)
  eq(st.byKey["400:0:0:0"].page, 2); eq(st.byKey["400:0:0:0"].row.min, 9000)
  local d = st.byKey["402:0:0:0"]
  eq(d.isNew, true, "a search's first look: every page new")
  added({ browseRow(403, 30000) }) -- Blizzard's own list asked for it: the rows fit, so the next page
  eq(st.page, 3); eq(rowIDs(), "400,402,403,401")
  S.full = true
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m0 + 3)
  added({ browseRow(404, 40000) })
  eq(st.full, true); eq(st.page, 4); eq(st.owned, true)
  local q = count("C_AuctionHouse.SendBrowseQuery")
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.SendBrowseQuery"), q + 1, "after the last page: the next saved search")
  eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m0 + 3); eq(st.current.name, "P2"); eq(st.owned, false)
  S.browse = {}
  browse()
  eq(st.page, 1); eq(st.n.found, 0, "P2 found nothing"); eq(#st.rows, 0)
  G.QuickFlips_Next() -- P1 again: the pages it saw before are not new now
  S.full = false
  S.browse = { browseRow(400, 9000), browseRow(402, 20000) }
  browse()
  eq(st.byKey["400:0:0:0"].isNew, false, "seen on its last look"); S.full = true
  added({ browseRow(405, 1000) })
  eq(st.byKey["405:0:0:0"].isNew, true, "a new row on page 2 is new")
  S.full = nil
end)

T("Load more: shown only while Snipe owns an incomplete browse; one request; nothing while a page is on its way", function()
  setAH(true)
  db.searches = { search { name = "LM" } }
  local st, refresh = QF.snipe, QF.onDeals[1]
  st.i, st.replaced = 0, nil
  local load = find(function(f) return f.__text == "Load more" end)
  S.full = false
  S.browse = { browseRow(410, 10000) }
  G.QuickFlips_Next(); browse()
  eq(load.__shown, true, "more on the server")
  local r0 = requests()
  S.ready = false
  click(load)
  eq(requests(), r0, "throttled: nothing sent"); eq(st.status, "busy")
  S.ready = true
  click(load)
  eq(requests(), r0 + 1, "one request"); eq(lastCall("C_AuctionHouse.RequestMoreBrowseResults") ~= nil, true)
  eq(load.__enabled, false, "disabled while the page is on its way")
  click(load)
  eq(requests(), r0 + 1, "a second click sends nothing"); eq(st.status, "busy")
  S.full = true
  added({ browseRow(411, 20000) })
  eq(load.__shown, false, "all pages loaded")
  click(load)
  eq(requests(), r0 + 1, "hidden or not, nothing to load")
  -- an empty last page still finishes the drain: counts, status
  S.full = false
  G.QuickFlips_Next(); browse()
  G.QuickFlips_Next()
  eq(st.status, "more")
  S.full = true
  added({})
  eq(st.page, 2); eq(st.status, "done", "no longer loading"); eq(st.n.found, 1); eq(load.__shown, false)
  S.full = nil
end)

T("a row click and paging coexist: pages arriving keep the item search's wait, so Buy arms", function()
  setAH(true)
  db.searches = { search { name = "RC" } }
  local st = QF.snipe
  st.i, st.replaced, st.target = 0, nil, nil
  MARKET["430"], MARKET["431"] = 100000, 100000
  S.full = false
  S.browse = { browseRow(430, 20000) }
  G.QuickFlips_Next(); browse()
  G.QuickFlips_Next() -- page 2 asked for
  eq(st.waiting, "more")
  local d = st.byKey["430:0:0:0"]
  QF.openDeal(d) -- the row click while page 2 is on its way
  eq(st.waiting, "more", "the row click leaves the page wait"); eq(st.status, "opening")
  local r0 = requests()
  G.QuickFlips_Next()
  eq(requests(), r0, "a press under 5 s after the page request still sends nothing"); eq(st.status, "wait")
  added({ browseRow(431, 30000) }) -- page 2
  eq(st.page, 2); eq(st.waiting, nil)
  added({ browseRow(432, 40000) }) -- Blizzard's list scrolled: an ADDED nobody here asked for
  eq(st.page, 3); eq(st.itemKey, d.row.itemKey, "still waiting for the item search")
  S.search = { { auctionID = 11, buyoutAmount = 20000, quantity = 1, itemLink = LINK, containsOwnerItem = false, containsAccountItem = false } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(430))
  eq(st.target and st.target.auctionID, 11, "Buy armed after the pages arrived"); eq(st.status, "target")
  -- the other order: the click, then a page asked for and arriving, then the item results
  st.target = nil
  S.full = false
  QF.openDeal(d)
  G.QuickFlips_Next()
  eq(st.waiting, "more", "a page asked for after the click"); eq(st.itemKey, d.row.itemKey, "the click still waits")
  S.full = true
  added({ browseRow(433, 50000) }) -- the last page
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(430))
  eq(st.target and st.target.auctionID, 11, "armed")
  st.target = nil
  QF.openDeal(d)
  G.QuickFlips_Next() -- all pages loaded: the next search
  eq(st.status, "query"); eq(st.itemKey, d.row.itemKey, "a new search leaves the row click waiting too")
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(430))
  eq(st.target and st.target.auctionID, 11, "and its results still arm Buy")
  st.target = nil
  QF.openDeal(d)
  setAH(false); setAH(true) -- the AH closed before the results came: they no longer arm Buy
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(430))
  eq(st.target, nil, "an item search from before the AH closed is not waited for")
  S.search, S.full = {}, nil
end)

T("a new search starts empty: no funnel, more-pages line, message or rows of the last one while its page 1 is on its way or failed", function()
  setAH(true)
  db.searches = { search { name = "N1" }, search { name = "N2" } }
  local st, note = QF.snipe, SB().card
  st.i, st.replaced = 0, nil
  local leftBtn = find(function(f) return f.__type == "Button" and (f.__text or ""):find("^Show left%-out") end)
  MARKET["420"] = 100000
  S.browse = { browseRow(420, 95000), browseRow(421, 0) } -- priced but no deal, and one without a buyout
  G.QuickFlips_Next(); browse()
  assert(funnelText():find("^2 found %(all pages%) > 1 match your filters"), "N1's funnel")
  assert(note.__shown and note.text.__text:find("^No "), "N1's message D: " .. tostring(note.text.__text))
  eq(leftBtn.__shown, true)
  local function empty(label)
    eq(funnelText() .. moreText(), "", label .. ": no funnel or more-pages line")
    eq(note.__shown, false, label .. ": no state message"); eq(rowIDs() .. leftIDs(), "", label .. ": no rows")
    eq(leftBtn.__shown, false, label .. ": no Show left-out"); eq(st.page, 0); eq(st.n.found, 0)
  end
  local status = SB().status
  local nextBtn = find(function(f) return f.__scripts.OnClick == G.QuickFlips_Next end)
  G.QuickFlips_Next()
  eq(st.current.name, "N2"); eq(st.waiting, "browse")
  empty("N2 sent")
  eq(nextBtn.__text, "Next search · N1", "not Snipe's browse yet: no next page"); eq(status.__text, "Searching N2...")
  fire("AUCTION_HOUSE_BROWSE_FAILURE")
  eq(st.status, "busy"); empty("N2 failed")
  -- the AH closes while N1's page 1 is on its way: the next press runs N1 again, and the status says no results came
  G.QuickFlips_Next()
  eq(st.current.name, "N1"); eq(st.waiting, "browse")
  setAH(false); setAH(true)
  QF.onDeals[1]()
  eq(st.replaced, "closed"); eq(funnelText(), "", "no funnel"); eq(note.__shown, false, "no message"); eq(rowIDs() .. leftIDs(), "")
  eq(moreText(), "The Auction House was closed: Next runs N1 again"); eq(nextBtn.__text, "Search again · N1")
  eq(status.__text, "N1 · no results yet")
  local q, m = count("C_AuctionHouse.SendBrowseQuery"), count("C_AuctionHouse.RequestMoreBrowseResults")
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.SendBrowseQuery"), q + 1, "one query: N1 again"); eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m)
  eq(st.current.name, "N1"); eq(st.status, "again"); eq(st.replaced, nil)
  MARKET["420"] = nil
end)

T("Sell's Check now (QF.browseTaken) while Snipe owns an incomplete browse: Load more hides, Next runs it from page 1, nothing judged", function()
  setAH(true)
  db.searches = { search { name = "Own", classes = { 4 } } }
  local st = QF.snipe
  st.i, st.replaced = 0, nil
  local load = find(function(f) return f.__text == "Load more" end)
  S.full = false
  S.browse = { browseRow(410, 10000) }
  G.QuickFlips_Next(); browse()
  eq(st.owned, true); eq(load.__shown, true, "page 1 of more: Load more")
  QF.browseTaken() -- SellUI.lua, just before its own SendBrowseQuery
  eq(st.owned, false); eq(st.sellWait, true); eq(load.__shown, false, "Load more hides at once")
  S.browse = { browseRow(410, 9000), browseRow(412, 1) } -- Sell's rows, even ones that fit Snipe's query
  local fair = count("QF.fair")
  browse()
  eq(count("QF.fair"), fair, "Sell's rows are not judged"); eq(rowIDs(), "410", "Snipe's rows stay"); eq(st.sellWait, nil)
  eq(st.owned, false); eq(st.replaced, true)
  added({ browseRow(413, 1) })
  eq(rowIDs(), "410", "nor an ADDED")
  local m, q = count("C_AuctionHouse.RequestMoreBrowseResults"), count("C_AuctionHouse.SendBrowseQuery")
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m, "never a page 2 of Sell's check")
  eq(count("C_AuctionHouse.SendBrowseQuery"), q + 1, "Snipe's search again from page 1"); eq(st.sellWait, nil, "a send clears the wait")
  S.browse = { browseRow(410, 10000) }
  browse()
  eq(st.owned, true, "its own page 1 again")
  S.full = nil
end)

T("ownership: a foreign browse is not judged and hides Load more; the next press runs the search again; ADDED ignored; AH close", function()
  setAH(true)
  db.searches = { search { name = "Own", classes = { 4 } } }
  local st = QF.snipe
  st.i, st.replaced = 0, nil
  S.items[500] = { class = 2 } -- a weapon, from someone else's browse
  local load = find(function(f) return f.__text == "Load more" end)
  local nextBtn = find(function(f) return f.__scripts.OnClick == G.QuickFlips_Next end)
  S.full = false
  S.browse = { browseRow(410, 10000) }
  G.QuickFlips_Next(); browse()
  eq(st.owned, true)
  S.browse = { browseRow(500, 1), browseRow(410, 10000) }
  local fair = count("QF.fair")
  browse()
  eq(count("QF.fair"), fair, "not judged"); eq(rowIDs(), "410", "the rows stay"); eq(st.n.found, 1, "the counts stay")
  eq(st.owned, false); eq(st.replaced, true); eq(load.__shown, false, "Load more hidden")
  eq(moreText(), "Results were replaced by another search: Next runs Own again")
  eq(nextBtn.__text, "Search again · Own")
  local m0 = count("C_AuctionHouse.RequestMoreBrowseResults")
  click(load)
  eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m0, "Load more sends nothing for a browse Snipe does not own")
  S.browse = {} -- an empty browse while Snipe waits for nothing: someone else's too
  browse()
  eq(rowIDs(), "410", "an empty foreign browse clears nothing"); eq(st.owned, false); eq(st.replaced, true)
  added({ browseRow(411, 1000) })
  eq(rowIDs(), "410", "an ADDED while not Snipe's is ignored"); eq(st.page, 1)
  local m, q = count("C_AuctionHouse.RequestMoreBrowseResults"), count("C_AuctionHouse.SendBrowseQuery")
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.SendBrowseQuery"), q + 1, "the search again from page 1"); eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m)
  eq(st.status, "again"); eq(st.current.name, "Own")
  S.browse = { browseRow(410, 10000) }
  browse()
  eq(st.owned, true); eq(st.replaced, nil)
  setAH(false)
  eq(st.replaced, "closed", "closed mid-paging"); eq(st.owned, false); eq(rowIDs(), "410", "the rows stay")
  setAH(true)
  QF.onDeals[1]()
  eq(moreText(), "The Auction House was closed: Next runs Own again")
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.SendBrowseQuery"), q + 2, "reopened: the search again"); eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m)
  S.browse = { browseRow(500, 1) } -- someone else's browse lands while Snipe's page 1 is on its way (no rows yet)
  browse()
  eq(st.replaced, true, "a foreign browse while waiting for page 1"); eq(st.waiting, nil); eq(st.status, "replaced")
  eq(st.page, 0, "nothing judged")
  S.browse = { browseRow(410, 10000) } -- Snipe's own page 1, later: still adopted
  st.showLeft = true
  browse()
  eq(st.owned, true); eq(st.replaced, nil, "adopting page 1 clears replaced"); eq(st.page, 1)
  eq(st.showLeft, false, "a new page 1 shows the matches")
  added({ browseRow(500, 1) })
  eq(st.owned, false, "an ADDED row that does not fit: someone else's"); eq(st.replaced, true); eq(rowIDs(), "410")
  G.QuickFlips_Next() -- again
  browse()
  eq(st.owned, true)
  S.items[501], S.keyInfo[501] = { class = 4 }, { itemName = "Epic Plate", quality = 4 }
  S.browse = { browseRow(501, 1) } -- armor, but Epic by its item key info: Own asks for Uncommon and Rare
  browse()
  eq(st.owned, false, "the item key info's quality does not fit"); eq(st.replaced, true); eq(rowIDs(), "410")
  S.items[500], S.items[501], S.keyInfo[501], S.full = nil, nil, nil, nil
end)

T("state messages: before any search, A no listings, B none match, C no scan, D no ★ deals", function()
  local st, refresh = QF.snipe, QF.onDeals[1]
  local function text() return noteText() end
  db.searches = { search { name = "Plate" } }
  st.current, st.page, st.owned, st.replaced, st.rows, st.left, st.n, st.showLeft = nil, 0, false, nil, {}, {}, counts(), false
  S.bindKey = "F"; refresh()
  eq(text(), "Press F or click Plate to search.", "before any search")
  S.bindKey = nil; refresh(); eq(text(), "Click Next or Plate to search. Tip: set a key in Key Bindings > QuickFlips.")
  db.searches = { search { name = "Off", rotate = false } }; refresh()
  eq(text(), "Press Scan first (about a minute): it prices every item. Make a saved search with + New search, then click Next.",
    "nothing in the rotation")
  local plate = search { name = "Plate", classes = { 4, AR(4) }, minLevel = 58, maxLevel = 60, qualities = { 4 } }
  db.searches = { plate }
  st.current = plate; refresh()
  eq(text(), nil, "waiting for page 1: no message (the status line says searching)")
  st.page, st.full = 1, true; refresh()
  eq(text(), "The Auction House has no listings for this search right now. It asked for: Plate armor, required level 58-60, Epic. "
    .. "Try a wider level range or Rare quality.", "A")
  st.current = search { name = "Any", classes = { 2 }, text = "blade" }; refresh()
  eq(text(), 'The Auction House has no listings for this search right now. It asked for: weapons, Uncommon, Rare, name has "blade". '
    .. "Try a wider search.", "A without a level or a high quality")
  st.current = search { name = "Arm", classes = { 4 }, maxLevel = 60 }; refresh()
  eq(text(), "The Auction House has no listings for this search right now. It asked for: armor, required level 1-60, Uncommon, Rare. "
    .. "Try a wider level range.", "A: plain Armor, a top level only")
  st.current.minLevel, st.current.maxLevel = 58, 0; refresh()
  eq(text(), "The Auction House has no listings for this search right now. It asked for: armor, required level 58+, Uncommon, Rare. "
    .. "Try a wider level range.", "A: a bottom level only")
  st.current = search { name = "Bear", suffixes = { "of the Bear" } }
  st.n, st.full, st.owned = counts({ found = 500, left = { suffix = 431, nosuffix = 63, own = 6 } }), false, true
  S.bindKey = "F"; refresh()
  eq(text(), 'None of the first 500 cheapest ends in "of the Bear": 431 have other suffixes, 63 none, 6 are yours. '
    .. "More are on the server: press F for page 2.", "B, one suffix, more pages")
  for _, gone in ipairs({ true, "closed" }) do -- a foreign browse or an AH close: F runs the search again, so no page hint
    st.owned, st.replaced = false, gone; refresh()
    eq(text(), 'None of the first 500 cheapest ends in "of the Bear": 431 have other suffixes, 63 none, 6 are yours.',
      "B, more pages, replaced " .. tostring(gone))
  end
  st.owned, st.replaced = true, nil
  st.current.suffixes, st.full = { "of the Champion", "of the Defender", "of the Knight", "of the Physician" }, true; refresh()
  eq(text(), "None of the 500 listings (all pages) ends in any of your 4 suffixes: 431 have other suffixes, 63 none, 6 are yours.",
    "B, 4 suffixes, complete")
  st.current.suffixes = { "of the Bear", "of the Owl", "of the Wolf" }
  st.n = counts({ found = 3, left = { suffix = 1, own = 1, ilvl = 1 } }); refresh()
  eq(text(), 'None of the 3 listings (all pages) ends in "of the Bear", "of the Owl" or "of the Wolf": 1 has another suffix, '
    .. "1 is yours, 1 is outside your item levels.", "B, 3 suffixes, singulars")
  st.n = counts({ found = 1, left = { own = 1 } }); refresh()
  eq(text(), 'None of the 1 listing (all pages) ends in "of the Bear", "of the Owl" or "of the Wolf": 1 is yours.', "B, 1 listing")
  st.current.suffixes = {}; refresh()
  eq(text(), "None of the 1 listing (all pages) match your filters: 1 is yours.", "B, 1 listing, no suffix filter")
  st.current.suffixes, st.full = {}, false
  st.n = counts({ found = 2, left = { commodity = 1, nobuy = 1 } }); refresh()
  eq(text(), "None of the first 2 cheapest match your filters: 1 is stackable, 1 has no buyout.", "B without a suffix filter")
  st.n, st.noScan = counts({ found = 3, match = 3 }), true; refresh()
  eq(text(), "QuickFlips prices items from a full scan of the Auction House, and you haven't scanned yet. Scan now: about a minute, "
    .. "and it can run once every 15 minutes.", "C")
  st.noScan = false; refresh()
  eq(text(), "No " .. "|A:auctionhouse-icon-favorite:12:12|a" .. " deals right now: none of these 3 listings has a resale value yet.",
    "D, nothing priced")
  local s70 = search { name = "Plate", maxPct = 0.7 }
  local close = entry(10168, 34400, 40000, { name = "Templar Crown of the Defender", search = s70 }) -- 86%
  local thin = entry(14962, 35000, { v = 70000, ev = "Thin", wm = 4 }, { name = "High Chief's Legguards of the Defender", search = s70 })
  local far = entry(10170, 38000, 40000, { name = "Far Helm", search = s70 })
  st.current, st.rows = s70, { thin, close, far }
  for i = 2, 3 do assert(Core.rowOrder(st.rows[i - 1], st.rows[i]), "rows in table order") end
  st.n = counts({ found = 3, match = 3, priced = 3 }); refresh()
  eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. Closest: High Chief's Legguards of the Defender at 50% of "
    .. "resale (too little data (long)). This is page 1 of the cheapest: press F for page 2.", "D: the lowest %, more pages")
  for _, gone in ipairs({ true, "closed" }) do
    st.owned, st.replaced = false, gone; refresh()
    eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. Closest: High Chief's Legguards of the Defender at 50% of "
      .. "resale (too little data (long)).", "D, more pages, replaced " .. tostring(gone) .. ": no page hint")
  end
  st.owned, st.replaced = true, nil
  local low = entry(10169, 59000, 60000, { name = "Thin Margin", search = search { name = "Open", maxPct = 0 } })
  st.rows, st.full = { low }, true
  st.n = counts({ found = 1, match = 1, priced = 1 }); refresh()
  eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. Closest: Thin Margin at 98% of resale (under your 1g "
    .. "minimum (long)).", "the closest under its minimum profit")
  st.rows = { entry(10172, 20000, 40000, { name = "Item 10172", search = s70, loading = true }) }; refresh()
  eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. Closest: Item 10172 at 50% of resale (name still loading).",
    "the closest still loading its name")
  local gated = entry(10173, 20000, { v = 40000, r = false }, { name = "Bare Helm", search = s70 })
  gated.v.why, gated.v.gate = "listed", "listed" -- no base, a gate: the card counts the gates
  st.rows = { gated, gated }; st.n = counts({ found = 2, match = 2, priced = 0 }); refresh()
  eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. 2 with too many copies listed.", "no base: the gate counts")
  local ev = entry(10174, 20000, { v = 40000, r = false }, { name = "Bare Boots", search = s70 })
  local kn = entry(10175, 20000, { v = 40000, r = false }, { name = "Bare Belt", search = s70 })
  ev.v.why, ev.v.gate, kn.v.why, kn.v.gate = "evidence", "evidence", "known", "known"
  st.rows = { ev, kn, gated }; st.n = counts({ found = 3, match = 3, priced = 0 }); refresh()
  eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. 2 with too little data, 1 with too many copies listed.",
    "evidence and known count under one word")
  -- under the message, scrolling to the end still shows the last row whole
  local nine, list = {}, snipeTable()
  for i = 1, 9 do nine[i] = entry(10180 + i, 30000 + i * 100, 40000, { name = "Helm " .. i, search = s70 }) end
  st.rows = nine; refresh()
  for _ = 1, 20 do list.__scripts.OnMouseWheel(list, -1) end
  local lastShown
  for _, r in ipairs(list.rows) do if r.__shown then lastShown = r.item end end
  eq(lastShown, nine[9], "the last row reachable"); list.offset = 0
  st.showLeft = true; refresh()
  eq(text(), nil, "no message while showing left-out")
  st.current, st.rows, st.n, st.showLeft, st.page, st.full, st.owned = nil, {}, counts(), false, 0, nil, false
  S.bindKey = nil
end)

T("message C comes from the judged batch's ctx: no scan yet, then gone once a batch is judged after a scan", function()
  setAH(true)
  db.searches = { search { name = "NS" } }
  local st = QF.snipe
  st.i, st.replaced = 0, nil
  S.noScan, S.browse = true, { browseRow(440, 5000) }
  G.QuickFlips_Next(); browse()
  eq(st.noScan, true, "copied from the batch's ctx")
  eq(noteText(), "QuickFlips prices items from a full scan of the Auction House, and you haven't scanned yet. "
    .. "Scan now: about a minute, and it can run once every 15 minutes.", "C")
  eq(snipeTable().rows[1].meta.__text, "No price · no scan yet")
  S.noScan = nil
  G.QuickFlips_Next(); browse()
  eq(st.noScan, nil)
  eq(noteText(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now: this listing has no resale value yet.", "D now, 1 listing")
end)

T("suffix by id, and the re-judge when item info arrives: Loading name... moves to its place; no request", function()
  setAH(true)
  db.searches = { search { name = "Sfx", suffixes = { "of the Monkey" } } }
  local st = QF.snipe
  st.i, st.replaced = 0, nil
  db.sfxId = {}
  MARKET["520"], MARKET["521"], MARKET["522"] = 100000, 100000, 100000
  S.keyInfo[520], S.keyInfo[521] = nil, { itemName = "Hat of the Monkey", quality = 2 }
  S.browse = { browseRow(520, 1000, { sfx = 14399 }), browseRow(521, 2000, { sfx = 14398 }) }
  G.QuickFlips_Next(); browse()
  eq(rowIDs(), "521,520"); local d = st.byKey["520:0:14399:0"]
  eq(d.loading, true, "no name and an unknown id: undecided"); eq(d.v.star, nil); eq(d.name, "Item 520")
  eq(snipeTable().rows[2].meta.__text, "Loading name...")
  local sent, fair = requests(), count("QF.fair")
  fire("ITEM_KEY_ITEM_INFO_RECEIVED", 521); judge()
  eq(count("QF.fair"), fair, "a row whose info was there is not judged again")
  S.keyInfo[520] = { itemName = "Gloves of the Bear", quality = 2 }
  fire("ITEM_KEY_ITEM_INFO_RECEIVED", 520)
  setAH(false) -- the AH closes before the re-judge runs: it still runs, and the row is not lost
  judge(); setAH(true)
  eq(rowIDs(), "521", "the row moved"); eq(leftIDs(), "520"); eq(d.left, "suffix"); eq(d.sfx, "of the Bear")
  eq(d.name, "Gloves of the Bear"); eq(db.sfxId[14399], "of the Bear", "and its id is learned")
  eq(st.n.left.suffix, 1, "recounted"); eq(st.n.match, 1)
  eq(requests(), sent, "item info events send nothing")
  fire("GET_ITEM_INFO_RECEIVED", 520, false); eq(count("QF.fair"), fair + 1, "an item that never loads is not judged again")
  S.browse = { browseRow(522, 1000, { sfx = 14399 }) }
  G.QuickFlips_Next(); browse()
  eq(st.byKey["522:0:14399:0"].left, "suffix", "now known by its id before its name loads"); eq(st.byKey["522:0:14399:0"].loading, nil)
  local d2 = st.byKey["522:0:14399:0"]
  eq(d2.cold, true, "no item key info yet")
  S.keyInfo[522] = { itemName = "Boots of the Monkey", quality = 2 }
  fair, sent = count("QF.fair"), requests()
  fire("GET_ITEM_INFO_RECEIVED", 522, true); judge()
  eq(count("QF.fair"), fair + 1, "GetItemInfo's answer judges a cold row again too"); eq(d2.name, "Boots of the Monkey")
  eq(d2.left, nil, "its name now decides: of the Monkey"); eq(rowIDs(), "522"); eq(requests(), sent, "and sends nothing")
  -- its name known, but GetItemInfo had nothing cached (no required level yet): judged again when GetItemInfo answers
  S.keyInfo[523], S.items[523] = { itemName = "Ring of the Monkey", quality = 2 }, { cold = true }
  S.browse = { browseRow(523, 1000) }
  G.QuickFlips_Next(); browse()
  local d3 = st.byKey["523:0:0:0"]
  eq(d3.cold, true, "GetItemInfo not cached"); eq(d3.req, nil)
  sent, fair = requests(), count("QF.fair")
  fire("GET_ITEM_INFO_RECEIVED", 523, false); judge()
  eq(count("QF.fair"), fair, "a failed load judges nothing: judging again would only ask again")
  S.items[523] = { req = 44 }
  fire("GET_ITEM_INFO_RECEIVED", 523, true); judge()
  eq(d3.req, 44, "judged again: its required level now known"); eq(d3.cold, nil); eq(requests(), sent, "nothing sent")
  S.keyInfo[523], S.items[523] = nil, nil
  db.sfxId = {}
end)

T("re-judging on new history or new asks plays no sound; the press that sends nothing changes nothing", function()
  setAH(true)
  db.searches = { search { name = "RJ" } }
  local st = QF.snipe
  st.i, st.replaced = 0, nil
  MARKET["530"], MARKET["531"] = 100000, 100000
  S.browse = { browseRow(530, 1000), browseRow(531, 2000) }
  G.QuickFlips_Next(); browse()
  eq(rowIDs(), "530,531", "both ★, the bigger profit first")
  local sounds, fair, d = count("PlaySound"), count("QF.fair"), st.byKey["530:0:0:0"]
  MARKET["530"] = 1000
  for _, fn in ipairs(QF.onScanDone) do fn() end
  judge()
  eq(count("QF.fair"), fair + 2, "every row again"); eq(d.v.star, nil, "with the new value"); eq(count("PlaySound"), sounds)
  eq(rowIDs(), "531,530", "re-sorted: the judged lists replace the shown ones")
  MARKET["530"] = 100000
  for _, fn in ipairs(QF.onLog) do fn({ e = "buy" }) end
  judge(); eq(count("QF.fair"), fair + 2, "a buy changes no ask")
  for _, fn in ipairs(QF.onLog) do fn({ e = "post" }) end
  judge(); eq(count("QF.fair"), fair + 4, "a post does"); eq(d.v.star, "full"); eq(count("PlaySound"), sounds, "no sound")
  eq(rowIDs(), "530,531")
  local snap = st.rows[1]
  S.ready = false
  G.QuickFlips_Next()
  eq(st.rows[1], snap, "a busy press changes no data"); eq(st.owned, true); eq(st.status, "busy")
  S.ready = true
end)

T("judging reads: the itemID's h key, the row's price and facts; the vendor price from the facts", function()
  setAH(true)
  db.searches = { search { name = "MK" } }
  QF.snipe.i, QF.snipe.replaced = 0, nil
  S.items[107] = { name = "Gauntlets", vendor = 10, inv = 6 }
  S.keyInfo[107] = { itemName = "Gauntlets of the Bear", quality = 3 }
  S.browse = { browseRow(108, 1500, { lvl = 33 }), browseRow(107, 1000, { lvl = 33, sfx = 5 }) }
  MARKET["107"] = 100000
  G.QuickFlips_Next()
  browse()
  local a = lastCall("QF.fair").args
  eq(a[1], "107", "the plain itemID h key, every suffix pooled"); eq(a[2], 107); eq(a[4], 1000, "the row's price")
  eq(a[5].ilvl, 33, "facts with the ItemKey's item level"); eq(a[5].q, 3, "and its quality")
  eq(a[5].sfx, "of the Bear", "its suffix by name")
  local grouped
  for _, c in ipairs(calls) do if c.name == "QF.fair" and c.args[2] == 108 then grouped = c.args[5] end end
  eq(grouped and grouped.sfx, "?", "itemSuffix 0 and no name: its suffix is not known (Data.lua: the base value, or none)")
  local f = lastCall("QF.factsFor").args
  eq(f[1], 107); eq(f[2], S.browse[2].itemKey); eq(f[3], 3)
  eq(lastCall("QF.verdict").args[5], 10, "the vendor price for flips and deposits")
  eq(QF.snipe.rows[1].slot, "Waist", "the slot name from the facts' inventory type")
  S.items[107] = nil
end)

T("one_judge_snipe: a row failing listed stays listed with no star; a grouped row; the noun; the deals filter", function()
  setAH(true)
  local r = snipeTable().rows
  local star = entry(122, 30000, 100000, { search = PLATE })
  local listed = entry(120, 30000, { v = 100000, copies = 3 }, { search = PLATE })
  local grouped = entry(121, 30000, 100000, { search = PLATE })
  grouped.f.name = "?" -- a browse row of an item with suffixes, itemSuffix 0
  grouped.v = QF.verdict(30000, grouped.f, QF.ruleOf(PLATE))
  draw({ rows = { star, listed, grouped } })
  eq(star.v.star, "full"); eq(listed.v.star, nil); eq(listed.v.gate, "listed"); eq(grouped.v.why, "nosfx")
  eq(r[2].star.__shown, false); eq(r[2].meta.__text, "Too many copies", "listed, with its word")
  local deep = entry(124, 30000, { v = 100000, depth = 40, copies = 1 }, { search = PLATE })
  eq(deep.v.star, "full", "40 listed over every suffix, 1 of this key: a full star (V043 G)")
  eq(r[3].meta.__text, "Suffix not known yet", "never too little data")
  eq((tipOf(r[1].vchip) or ""):find("% of resale", 1, true) ~= nil, true, "the row's noun: " .. tostring(tipOf(r[1].vchip)))
  draw({ rows = { star, listed, grouped }, filter = "deals" })
  local n = 0
  for _, x in ipairs(r) do if x.__shown and x.item then n = n + 1 end end
  eq(n, 1, "the deals filter: the star only"); eq(r[1].item, star)
  draw({ page = 0 })
end)

T("snipe_sort_loading: through Sniper.judge, a loading row with a base sorts by % among the gated rows; one without a base is rank 4; priced counts rows with a base", function()
  db.searches = { search { name = "L", maxPct = 0.7, suffixes = { "of the Defender" } } }
  MARKET["150"] = { v = 100000, copies = 3 } -- named, gated (listed), 40%
  MARKET["151"] = 100000 -- name loading, a base: 30%
  MARKET["152"] = { v = 100000, r = false, newest = false } -- name loading, a fair value but no base
  S.keyInfo[150] = { itemName = "Item 150 of the Defender", quality = 2 }
  S.browse = { browseRow(150, 40000), browseRow(151, 30000, { sfx = 9001 }), browseRow(152, 20000, { sfx = 9002 }) }
  setAH(true)
  QF.snipe.current, QF.snipe.i, QF.snipe.waiting = nil, 0, nil
  G.QuickFlips_Next()
  browse()
  judge()
  local st = QF.snipe
  eq(rowIDs(), "151,150,152", "by % of the base among rank 3, then the row with no base")
  local by = {}
  for _, d in ipairs(st.rows) do by[d.id] = d end
  eq(by[151].v.why, "loading"); eq(by[151].v.rank, 3); eq(by[150].v.gate, "listed"); eq(by[150].v.rank, 3)
  eq(by[152].v.why, "loading"); eq(by[152].v.rank, 4, "a fair value is not a base")
  eq(st.n.priced, 2, "rows with a base only")
  S.keyInfo[150] = nil
end)

T("snipe_rejudge_market: rows judged before the market is ready say so, then star once QF.onMarket fires", function()
  db.searches = { search { name = "M" } }
  MARKET["140"] = 100000
  S.browse = { browseRow(140, 20000) }
  S.reading = true
  setAH(true)
  QF.snipe.current, QF.snipe.i, QF.snipe.waiting = nil, 0, nil
  G.QuickFlips_Next()
  browse()
  judge()
  local d = QF.snipe.rows[1]
  eq(d.v.star, nil); eq(d.v.gate, "reading")
  S.reading = nil
  for _, fn in ipairs(QF.onMarket) do fn() end
  judge()
  d = QF.snipe.rows[1]
  eq(d.id, 140); eq(d.v.star, "full", "judged again by the market memo")
end)

T("refreshes create no frames, font strings or textures", function()
  local function created()
    local n = 0
    for _, c in ipairs(calls) do
      if c.name == "CreateFrame" or c.name:find(":Create") then n = n + 1 end
    end
    return n
  end
  local n = created()
  QF.onDeals[1]()
  QF.onTarget[1]()
  S.tickers[#S.tickers].fn()
  eq(created(), n, "nothing created")
  -- chips and the More popover, rows, the detail strip, the funnel filters, the card, the editor and its picker
  db.searches = {}
  for i = 1, 10 do db.searches[i] = search { name = "Search " .. i, classes = { 4, AR(4) } } end
  local st, B = QF.snipe, SB()
  local d1 = entry(14928, 26969, { v = 69900, wm = 4, wo = 3 }, { name = "Lofty", search = PLATE })
  local d2 = entry(105, 30000, { v = 100000, ev = "Thin", wm = 4 }, { name = "Thin", search = PLATE })
  draw({ current = db.searches[1], rows = { d1, d2 }, opened = d1, n = counts({ found = 2, match = 2, priced = 2, deals = 1, thin = 1 }) })
  n = created()
  click(B.moreChip); click(B.moreChip)
  click(B.fun.stages[4]); click(B.fun.stages[2])
  click(B.leftLink); click(B.leftLink)
  draw({ current = db.searches[1], rows = {}, n = counts({ found = 3 }) }) -- the card
  draw({ current = db.searches[1], rows = { d2, d1 }, opened = d2 })
  S.sfx = {}
  for i = 1, 30 do S.sfx[i] = "of X" .. i end
  click(B.editBtn)
  local editor = editorFrame()
  click(editor.addSfx); click(editor.page); editor.picker.__scripts.OnMouseWheel(editor.picker, -1)
  tick(editor.boxes[1], true)
  click(chipNamed(editor.tchips, "Cloth")); click(chipNamed(editor.schips, "Back")); click(editor.allSlots)
  click(editor.sec2); click(editor.del)
  click(find(function(f) return f.__text == "Cancel" and f.__parent == editor end))
  click(B.newChip)
  click(find(function(f) return f.__text == "Cancel" and f.__parent == editor end))
  S.tickers[#S.tickers].fn()
  eq(created(), n, "nothing created by chips, rows, the strip, filters, the card, the editor or the picker")
  S.sfx, db.searches = nil, {}
  draw({ page = 0 })
end)

-- the shell (phase 2b 6, 9) --------------------------------------------------------------------------------
local ICON = "Interface\\AddOns\\QuickFlips\\Media\\Icon"
local function argsOf(f, method) -- the last call of method on f
  for i = #calls, 1, -1 do
    local c = calls[i]
    if c.self == f and c.name:find(":" .. method .. "$") then return c.args end
  end
end
local function atlasOwner(atlas) -- the frame holding a texture set to atlas
  for _, c in ipairs(calls) do
    if c.name:find(":SetAtlas$") and c.args[1] == atlas then return c.self.__parent end
  end
end
local function dockButton()
  for _, c in ipairs(calls) do if c.name:find(":SetNormalAtlas$") then return c.self end end
end
local function tipText(f) -- what f's tooltip says (GameTooltip:SetText's text), or nil
  local before = #calls
  if f.__scripts.OnEnter then f.__scripts.OnEnter(f) end
  for i = #calls, before + 1, -1 do
    if calls[i].name == "GameTooltip:SetText" then return calls[i].args[1] end
  end
end
local function created()
  local n = 0
  for _, c in ipairs(calls) do
    if c.name == "CreateFrame" or c.name:find(":Create") then n = n + 1 end
  end
  return n
end
local function sizeSeg() return find(function(f) return rawget(f, "parts") and f.parts[1].__text == "100%" end) end
local function optionsPage() return find(function(f) return f.__text == "< Back" end).__parent end
local function gear() return atlasOwner("questlog-icon-setting") end
local function lastPoint(f) local p = f.__points; return p[#p] end

T("shell: 760 x 620 from the template, the title bar, and five tabs on panel.tabBar in the design's order", function()
  setAH(true)
  local panel = QF.panel
  eq(panel.__template, "BasicFrameTemplateWithInset")
  local sz = argsOf(panel, "SetSize")
  eq(sz[1] .. "x" .. sz[2], "760x620")
  eq(panel.TitleText.__text, "QuickFlips"); eq(argsOf(panel.TitleText, "SetFontObject")[1], "GameFontNormalLarge")
  local logo = find(function(f) return f.__tex == ICON and f.__parent == panel end)
  eq(argsOf(logo, "SetSize")[1], 20, "20 px logo")
  local p = logo.__points[1]
  eq(p[1] .. "," .. p[2] .. "," .. p[3], "TOPLEFT,8,-2")
  local dock, g = dockButton(), gear()
  eq(dock.__points[1][2], panel.CloseButton, "Dock / Float left of the close button")
  eq(g.__points[1][2], dock, "the gear left of Dock / Float")
  eq(g.__template, "UIPanelButtonTemplate")
  local bar = panel.tabBar
  eq(bar.__parent, panel, "panel.tabBar")
  local bp = bar.__points[1]
  eq(bp[1] .. "," .. tostring(bp[2] == panel) .. "," .. bp[3] .. "," .. bp[4] .. "," .. bp[5], "TOPLEFT,true,BOTTOMLEFT,0,2")
  local order, prev = {}, nil
  for _, k in ipairs({ "snipe", "explore", "price", "sell", "ledger" }) do
    local b = bar.tabs[k]
    eq(b.__parent, bar, k .. " on the tab bar")
    order[#order + 1] = b.label.__text
    if prev then eq(b.__points[1][2], prev, k .. " right of the one before"); eq(b.__points[1][4], 2, k .. ": 2 apart") end
    prev = b
  end
  eq(table.concat(order, ","), "Snipe,Explore,Price check,Sell,Ledger")
  for _, f in ipairs(frames) do
    local t = tostring(rawget(f, "__text") or "")
    assert(not t:find("Market") and not t:find("Ideas"), "no retired tab is named: " .. t)
  end
end)

T("tabs: a click shows only its page and closes Options; sends nothing; Snipe greyed away from the AH", function()
  setAH(true)
  local bar, pages, before = QF.panel.tabBar, QF.ui.pages, requests()
  click(gear())
  eq(optionsPage().__shown, true, "Options open")
  for _, k in ipairs({ "ledger", "price", "sell", "explore", "snipe" }) do
    click(bar.tabs[k])
    for name, pg in pairs(pages) do eq(pg.__shown, name == k, k .. ": page " .. name) end
    eq(optionsPage().__shown, false, "a tab closes Options")
    eq(argsOf(bar.tabs[k], "SetHeight")[1], 36, "the active tab is 36 tall")
    eq(argsOf(bar.tabs[k].label, "SetFontObject")[1], "GameFontNormalMed3", "active: 14 px gold")
  end
  eq(argsOf(bar.tabs.ledger, "SetHeight")[1], 34, "inactive 34")
  eq(argsOf(bar.tabs.ledger.label, "SetFontObject")[1], "GameFontHighlightMedium")
  local w = argsOf(bar.tabs.sell, "SetWidth")[1]
  eq(w, 110, "max(110, text + 36)")
  eq(requests(), before, "tabs send nothing")
  eq(tc(bar.tabs.ledger.label), "e6e0d6", "an inactive tab: body text")
  click(bar.tabs.ledger)
  setAH(false)
  eq(bar.tabs.snipe.__enabled, false, "Snipe greyed with the AH closed")
  eq(tc(bar.tabs.snipe.label), "8a8580", "in dim text")
  eq(tipText(bar.tabs.snipe), "Open the Auction House")
  setAH(true)
  eq(bar.tabs.snipe.__enabled, true)
  eq(tipText(bar.tabs.snipe), nil, "no tooltip while enabled")
end)

T("tabs: the Snipe tab's gold pill counts the current search's deals", function()
  setAH(true)
  local st, b = QF.snipe, QF.panel.tabBar.tabs.snipe
  db.searches = { search { name = "P" } }
  st.current, st.page, st.n = db.searches[1], 1, { found = 9, match = 9, priced = 9, deals = 4, thin = 0, left = {} }
  QF.onDeals[1]()
  eq(b.pill.__shown, true); eq(b.pill.label.__text, "4")
  eq(tipText(b), "P: 4 deals in its results.", "the pill's number explained")
  eq(argsOf(b, "SetWidth")[1], math.max(110, 5 * 6 + 6 + (6 + 12) + 36), "the label, 6, the pill (text + 12), padding 36")
  st.n.deals = 0
  QF.onDeals[1]()
  eq(b.pill.__shown, false, "no pill without deals")
  eq(tipText(b), nil, "and no tooltip")
  st.current, st.page = nil, 0
end)

T("Size: only sizes that fit are offered, a greyed one says why; a click scales and saves; a saved size that no longer fits gives way", function()
  local o = db.opt
  o.size, o.dock, o.pos = 1, true, nil
  S.top, S.right = 1096, 1600 -- UI scale 0.64 on 1080p: docked under the AH's top
  setAH(true)
  click(gear())
  local seg = sizeSeg()
  for i = 1, 3 do eq(seg.parts[i].__enabled, true, "room 1096: part " .. i) end
  local before = requests()
  click(seg.parts[2])
  eq(o.size, 1.15, "saved"); eq(argsOf(QF.panel, "SetScale")[1], 1.15, "SetScale at once")
  local p = lastPoint(QF.panel)
  eq(p[1] .. "," .. tostring(p[2] == G.AuctionHouseFrame) .. "," .. p[3] .. "," .. p[4] .. "," .. p[5],
    "TOPLEFT,true,TOPRIGHT," .. 4 / 1.15 .. ",0", "docked 4 units right of the AH at any size")
  eq(argsOf(seg.parts[2], "SetNormalFontObject")[1], "GameFontNormalMed3", "the chosen part is secondary")
  eq(argsOf(seg.parts[1], "SetNormalFontObject")[1], "GameFontHighlightMedium", "the others quiet")
  S.top = 664 -- UI scale 1.0: 100% only
  click(seg.parts[1])
  eq(seg.parts[1].__enabled, true); eq(seg.parts[2].__enabled, false); eq(seg.parts[3].__enabled, false)
  eq(tipText(seg.parts[3]), "Too tall for your screen at this UI scale.")
  eq(tipText(seg.parts[1]), nil, "an offered part has no reason")
  S.top = 800
  o.size = 1.3 -- saved earlier at a smaller UI scale
  setAH(false); setAH(true)
  eq(argsOf(QF.panel, "SetScale")[1], 1.15, "the largest size that fits")
  eq(o.size, 1.3, "the saved size is kept")
  click(gear())
  eq(argsOf(seg.parts[2], "SetNormalFontObject")[1], "GameFontNormalMed3", "115% shown chosen")
  S.top = 1096
  setAH(false); setAH(true)
  eq(argsOf(QF.panel, "SetScale")[1], 1.3, "back when it fits again")
  S.top, S.right = 653, 1600
  setAH(false); setAH(true)
  eq(argsOf(QF.panel, "SetScale")[1], 1, "none fits: 100%")
  eq(requests(), before, "Size sends nothing")
  o.size, S.top = 1, 1096
  setAH(false); setAH(true)
end)

T("Size: too wide to dock at the saved size but docked at a smaller one: the size is picked again under the AH's top", function()
  local o = db.opt
  local realRight, w, h = M.GetRight, S.uiW, S.uiH
  S.uiW, S.uiH = 1800, 800 -- a wide, short screen with the AH's right edge at 840
  M.GetRight = function(f)
    if f == QF.panel then local s = f.__scale or 1; return (844 + 760 * s) / s end
    return realRight(f)
  end
  o.size, o.dock, o.pos = 1.3, true, nil
  S.top = 696
  setAH(false); setAH(true)
  -- 130%: right edge 1832 > 1800, floats; the screen's 800 picks 115%, which docks (1718); under the AH's top 696
  -- only 100% fits (654), so the size is picked again
  eq(argsOf(QF.panel, "SetScale")[1], 1, "100% under a top of 696")
  eq(lastPoint(QF.panel)[3], "TOPRIGHT", "docked")
  eq(o.size, 1.3, "the saved size is kept")
  M.GetRight, S.uiW, S.uiH = realRight, w, h
  o.size, S.top, S.right = 1, 1096, 1584
  setAH(false); setAH(true)
end)

T("dock and float: measured on our own panel; too wide floats at opt.pos with one note a session; drag saves UIParent units", function()
  local o = db.opt
  o.size, o.dock, o.pos = 1, true, nil
  S.top, S.right, S.left = 1096, 1584, 824
  setAH(true)
  local p = lastPoint(QF.panel)
  eq(p[1] .. "," .. tostring(p[2] == G.AuctionHouseFrame) .. "," .. p[3] .. "," .. p[4] .. "," .. p[5], "TOPLEFT,true,TOPRIGHT,4,0")
  local dock = dockButton()
  eq(argsOf(dock, "SetNormalAtlas")[1], "RedButton-Expand", "docked: click floats it")
  eq(argsOf(dock, "SetHighlightAtlas")[1], "RedButton-Highlight")
  eq(tipText(dock), "Docked beside the Auction House. Click to float it where you drag it. Sends nothing.")
  local notes = #S.printed
  S.right = 2200 -- past the screen's 2133
  o.pos = { x = 130, y = 1170 }
  setAH(false); setAH(true)
  p = lastPoint(QF.panel)
  eq(p[1] .. "," .. tostring(p[2] == G.UIParent) .. "," .. p[3] .. "," .. p[4] .. "," .. p[5], "TOPLEFT,true,BOTTOMLEFT,130,1170")
  eq(#S.printed, notes + 1, "one note: measured with the clamp off, or the clamp would pull it back over the AH")
  eq(QF.panel.__clamped, true, "and clamped to the screen again")
  eq(S.printed[#S.printed], "|cffffd100QuickFlips|r Too wide to dock beside the Auction House at this size and UI scale: drag the panel anywhere.")
  setAH(false); setAH(true)
  eq(#S.printed, notes + 1, "once per session")
  eq(argsOf(dock, "SetNormalAtlas")[1], "RedButton-Condense", "floating: click docks it")
  eq(argsOf(dock, "SetDisabledAtlas")[1], "RedButton-Condense-disabled")
  click(gear())
  local cap = find(function(f) return f.__text == "Floating: too wide to dock at this size" end)
  assert(cap and cap.__parent == optionsPage(), "the Dock caption says why")
  click(gear())
  -- a drag while floating saves the top-left corner in UIParent units, whatever the size
  S.right = 1600
  o.dock = false
  QF.panel.__scale = 1.3
  S.left, S.top = 300, 1000
  QF.panel.__scripts.OnDragStop(QF.panel)
  assert(math.abs(o.pos.x - 300) < 1e-9 and math.abs(o.pos.y - 1000) < 1e-9, "pos x scale: " .. o.pos.x .. "," .. o.pos.y)
  QF.panel.__scripts.OnDragStart(QF.panel)
  eq(argsOf(QF.panel, "StartMoving") ~= nil, true, "moves while floating")
  -- the toggle flips opt.dock and places at once
  o.dock, S.top = true, 1096
  setAH(false); setAH(true)
  local starts = count("Frame:StartMoving")
  QF.panel.__scripts.OnDragStart(QF.panel)
  eq(count("Frame:StartMoving"), starts, "docked: no drag")
  local pos = o.pos
  QF.panel.__scripts.OnDragStop(QF.panel)
  eq(o.pos, pos, "docked: the drag saves nothing")
  local before = requests()
  click(dock)
  eq(o.dock, false, "floated"); eq(argsOf(dock, "SetNormalAtlas")[1], "RedButton-Condense")
  eq(tipText(dock), "Floating. Click to dock it beside the Auction House. Sends nothing.")
  p = lastPoint(QF.panel)
  eq(p[3], "BOTTOMLEFT", "at opt.pos")
  click(dock)
  eq(o.dock, true, "docked again"); eq(lastPoint(QF.panel)[3], "TOPRIGHT")
  eq(requests(), before, "Dock / Float sends nothing")
  -- a saved floating position comes back at any size: UIParent units over the scale
  o.size, o.dock, o.pos = 1.15, false, { x = 230, y = 1150 }
  setAH(false); setAH(true)
  p = lastPoint(QF.panel)
  eq(argsOf(QF.panel, "SetScale")[1], 1.15)
  assert(p[3] == "BOTTOMLEFT" and math.abs(p[4] - 230 / 1.15) < 1e-9 and math.abs(p[5] - 1150 / 1.15) < 1e-9,
    "floating at 115%: " .. tostring(p[4]) .. "," .. tostring(p[5]))
  -- the width fit is at the size: the right edge in screen units (GetRight x scale) against the screen's 2133
  o.dock, o.pos, S.right = true, nil, 2200
  setAH(false); setAH(true)
  eq(argsOf(QF.panel, "SetScale")[1], 1.15); eq(lastPoint(QF.panel)[1], "CENTER", "115%: 2200 is past the screen, it floats")
  S.right = 2100
  setAH(false); setAH(true)
  eq(lastPoint(QF.panel)[3], "TOPRIGHT", "115%: 2100 fits, it docks")
  S.right = 1600
  o.size, o.dock = 1, true
  setAH(false); setAH(true)
  o.pos = nil
  setAH(false)
  eq(QF.panel.__shown, false, "a docked panel hides with the AH")
  QF.toggleLedger()
  eq(QF.panel.__shown, true, "/qf ledger away from the AH")
  eq(lastPoint(QF.panel)[1], "CENTER", "floats centred without a saved position")
  eq(dock.__enabled, false, "Dock / Float needs the AH"); eq(tipText(dock), "Open the Auction House")
  setAH(true)
  eq(lastPoint(QF.panel)[3], "TOPRIGHT", "docks when the AH opens")
end)

T("header strip: house and cut, the last scan, amber past 3 h, Scan with its cooldown; one scan per click", function()
  setAH(true)
  local hd = QF.panel.header
  local texts = {}
  for _, f in ipairs(frames) do if f.__parent == hd and f.__type == "FontString" then texts[#texts + 1] = f end end
  local house, scan = texts[1], texts[2]
  local scanBtn = find(function(f) return f.__parent == hd and f.__type == "Button" end)
  local now = 1764000000
  S.now, db.snap = now, { F = { t = now - 35 * 60, n = 87605 } }
  S.tickers[#S.tickers].fn()
  eq(house.__text, "Faction AH · 5% cut")
  local house0, cut0 = QF.house, QF.cut
  QF.house, QF.cut = function() return "G" end, function() return 0.15 end
  S.tickers[#S.tickers].fn()
  eq(house.__text, "Goblin AH · 15% cut", "the goblin house and its cut")
  QF.house, QF.cut = house0, cut0
  S.tickers[#S.tickers].fn()
  eq(scan.__text, "Last scan " .. os.date("!%H:%M", now - 35 * 60) .. " · 35 min ago · 87,605 listings")
  db.snap.F.t = now - 47 * 3600 - 1800
  S.tickers[#S.tickers].fn()
  eq(scan.__text, "|cffe8b45aPrices are from 47 h ago: Scan|r", "amber past 3 h")
  db.snap.F.t = now - 3 * 3600
  S.tickers[#S.tickers].fn()
  assert(scan.__text:find("^Last scan .* · 3 h ago · "), "3 h exactly: not yet amber")
  db.snap.F.t = now - 4 * 3600
  S.tickers[#S.tickers].fn()
  eq(scan.__text, "|cffe8b45aPrices are from 4 h ago: Scan|r", "4 h: amber")
  db.snap.F.t = now - 3 * 86400
  S.tickers[#S.tickers].fn()
  eq(scan.__text, "|cffe8b45aPrices are from 3 days ago: Scan|r")
  db.snap = {}
  S.tickers[#S.tickers].fn()
  eq(scan.__text, "No scan yet: Scan prices every item (about a minute)")
  eq(tipText(find(function(f) return f.__parent == hd and f.__type == "Frame" end)),
    "Fair values come from your last full scan. Scan again for fresher prices.")
  eq(scanBtn.__text, "Scan"); eq(scanBtn.__enabled, true)
  eq(argsOf(scanBtn, "SetSize")[1] .. "x" .. argsOf(scanBtn, "SetSize")[2], "164x28")
  eq(tipText(scanBtn), "Full scan of the Auction House. Sends 1 scan (once every 15 min).")
  local n = count("QF.startScan")
  click(scanBtn)
  eq(count("QF.startScan"), n + 1, "one scan per click")
  S.scan = { running = false, nextIn = 702 }
  S.tickers[#S.tickers].fn()
  eq(scanBtn.__text, "Next scan in 11:42"); eq(scanBtn.__enabled, false)
  S.scan = { running = true, nextIn = 900 }
  S.tickers[#S.tickers].fn()
  eq(scanBtn.__text, "Scanning..."); eq(scanBtn.__enabled, false)
  S.scan = nil
  setAH(false)
  eq(scanBtn.__enabled, false, "closed"); eq(tipText(scanBtn), "Open the Auction House")
  setAH(true)
  db.snap, S.now = nil, nil
end)

T("Options: the gear opens and closes it; every control writes its key and sends nothing; a bad number is put back", function()
  setAH(true)
  local o, before = db.opt, requests()
  click(gear())
  local page = optionsPage()
  eq(page.__shown, true)
  for _, pg in pairs(QF.ui.pages) do eq(pg.__shown, false, "in place of the page") end
  local function under(pred) return find(function(f) return f.__parent and (f.__parent == page or f.__parent.__parent == page) and pred(f) end) end
  local function checkOf(label) return under(function(f) return f.__type == "CheckButton" and f.label.__text == label end) end
  local dur = find(function(f) return rawget(f, "parts") and f.parts[1].__text == "2 h" end)
  eq(argsOf(dur.parts[2], "SetNormalFontObject")[1], "GameFontNormalMed3", "8 h by default")
  click(dur.parts[3]); eq(o.sellDur, 3, "24 h")
  local sound = checkOf("Play a sound for new deals")
  tick(sound, false); eq(o.sound, false)
  tick(sound, true); eq(o.sound, true)
  for _, c in ipairs({ { "New-deal line in chat", "dealChat" }, { "Sale alert on screen", "alert" }, { "Login summary in chat", "loginSummary" } }) do
    local cb = checkOf(c[1])
    eq(cb.__checked, true, c[1] .. " shows the saved 1")
    tick(cb, false); eq(o[c[2]], 0, c[2])
    tick(cb, true); eq(o[c[2]], 1, c[2])
  end
  local boxes = {}
  for _, f in ipairs(frames) do if f.__parent == page and f.__type == "EditBox" then boxes[f.key] = f end end
  local function enter(key, text) S.focus = boxes[key]; boxes[key].__text = text; boxes[key].__scripts.OnEnterPressed(boxes[key]) end
  enter("dailyCap", "300"); eq(o.dailyCap, 300)
  local capCap = find(function(f) return f.__parent == page and rawget(f, "normal") and f.normal:find("^0 = off") end)
  enter("dailyCap", "lots"); eq(o.dailyCap, 300, "kept"); eq(boxes.dailyCap.__text, "300", "the last good one back")
  eq(capCap.__text, "|cffff8a7aNot a number: kept 300g|r")
  enter("dailyCap", "-5"); eq(o.dailyCap, 300, "below 0 is not a cap")
  enter("itemCap", "25"); eq(o.itemCap, 25); eq(capCap.__text, capCap.normal, "the caption back after a good change")
  boxes.tiedCap.__text = "1000"; boxes.tiedCap.__scripts.OnEditFocusLost(boxes.tiedCap); eq(o.tiedCap, 1000, "on losing focus too")
  local fc = count("QF.fairChanged")
  enter("sim", "5"); eq(o.sim, 5); eq(count("QF.fairChanged"), fc + 1, "similar items: the fair values change")
  enter("sim", "5"); eq(count("QF.fairChanged"), fc + 1, "no change, no wipe")
  enter("sim", "11"); eq(o.sim, 5, "1 to 10 only")
  local simCap = find(function(f) return f.__parent == page and rawget(f, "normal") and f.normal:find("^For new searches") end)
  eq(simCap.__text, "|cffff8a7aNot a number: kept 5|r")
  local dockBox = checkOf("Dock beside the Auction House")
  tick(dockBox, false); eq(o.dock, false, "Dock acts at once"); eq(lastPoint(QF.panel)[1], "CENTER")
  tick(dockBox, true); eq(o.dock, true); eq(lastPoint(QF.panel)[3], "TOPRIGHT")
  eq(find(function(f) return f.__parent == page and f.__text == "Docked" end) ~= nil, true, "its caption")
  eq(requests(), before, "Options sends nothing")
  click(gear())
  eq(page.__shown, false, "the gear closes it"); eq(QF.ui.pages.snipe.__shown, true, "the page back")
  click(gear())
  click(find(function(f) return f.__text == "< Back" end))
  eq(page.__shown, false, "< Back closes it")
  eq(tipText(gear()), "Options: size, docking, sounds, chat lines and spending caps. Sends nothing.")
  o.sellDur, o.dailyCap, o.itemCap, o.tiedCap, o.sim = 2, 0, 0, 0, 3
end)

T("Options: closing it shows the page it opened over, from every tab, by the gear or < Back", function()
  setAH(true)
  local bar, pages = QF.panel.tabBar, QF.ui.pages
  for _, k in ipairs({ "explore", "price", "sell", "ledger", "snipe" }) do
    click(bar.tabs[k])
    for _, how in ipairs({ "gear", "< Back" }) do
      click(gear())
      eq(optionsPage().__shown, true, k .. ": Options open")
      click(how == "gear" and gear() or find(function(f) return f.__text == "< Back" end))
      eq(optionsPage().__shown, false, k .. ": " .. how .. " closes it")
      for name, pg in pairs(pages) do eq(pg.__shown, name == k, k .. " after " .. how .. ": page " .. name) end
    end
  end
end)

T("frames once: tabs, Size, Dock / Float, Options and the header create nothing", function()
  setAH(true)
  local n = created()
  local bar = QF.panel.tabBar
  for _, k in ipairs({ "ledger", "sell", "snipe" }) do click(bar.tabs[k]) end
  click(gear())
  click(sizeSeg().parts[2]); click(sizeSeg().parts[1])
  click(gear())
  click(dockButton()); click(dockButton())
  S.tickers[#S.tickers].fn()
  setAH(false); setAH(true)
  eq(created(), n, "nothing created")
end)

T("restricted buttons: Buy's line once in UI.lua; no PreClick, HookScript or OnMouseDown in UI.lua or SellUI.lua; no right-click", function()
  local function src(f) local h = assert(io.open(ADDON .. f, "rb")); local s = h:read("*a"); h:close(); return s end
  local ui = src("UI.lua")
  local line = 'b:SetScript("OnClick", function(self) local t = QF.snipe.target; if t and (not self.mine or self.mine()) then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)'
  local n, at = 0, 1
  while true do
    local i = ui:find(line, at, true)
    if not i then break end
    n, at = n + 1, i + 1
  end
  eq(n, 1, "the Buy line exactly once")
  for _, f in ipairs({ "UI.lua", "SellUI.lua" }) do
    local s = src(f)
    for _, bad in ipairs({ "PreClick", "HookScript", "OnMouseDown" }) do assert(not s:find(bad, 1, true), f .. " has " .. bad) end
  end
  -- right-clicks only in UI.lua's one item-row helper (280): rows register it there; no other file names the button
  for _, f in ipairs({ "UI.lua", "LedgerUI.lua", "ExploreUI.lua", "SellUI.lua", "PriceUI.lua" }) do
    assert(not src(f):find("OnMouseUp", 1, true), f .. " has an OnMouseUp handler")
    eq(select(2, src(f):gsub("RightButton", "")), f == "UI.lua" and 2 or 0, f .. ": RightButton")
  end
  local u = src("UI.lua")
  local a, b = u:find("function itemRow.click", 1, true), u:find("function itemRow.hint", 1, true)
  eq(select(2, u:sub(a, b):gsub("RightButton", "")), 2, "RightButton only inside itemRow.click")
  local buy = find(function(f) return f.__scripts.PostClick end)
  eq(buy.__name, nil, "no global name"); eq(buy.__template, "UIPanelButtonTemplate")
  eq(#buy.__clicks, 1); eq(buy.__clicks[1], "LeftButtonUp")
end)

-- shared widgets (phase 2b 5) ------------------------------------------------------------------------------
local function pointOf(f, point) -- the last SetPoint of f at point: its x, y
  for i = #f.__points, 1, -1 do
    local p = f.__points[i]
    if p[1] == point then
      if type(p[2]) == "number" then return p[2], p[3] end
      return p[4], p[5]
    end
  end
end
local function hexOf(t) -- a SetColorTexture's colour as hex
  local a = argsOf(t, "SetColorTexture")
  return ("%02x%02x%02x"):format(math.floor(a[1] * 255 + 0.5), math.floor(a[2] * 255 + 0.5), math.floor(a[3] * 255 + 0.5))
end

T("widgets: the verdict chip per band boundary, its glyph and tooltip; the No price look", function()
  local ui = QF.ui
  local v = ui.vchip(G.CreateFrame("Frame"))
  eq(argsOf(v, "SetSize")[1] .. "x" .. argsOf(v, "SetSize")[2], "64x22")
  local want = { [50] = { "Very low", "76eecb", "down" }, [51] = { "Low", "43c09f", "down" }, [80] = { "Low", "43c09f", "down" },
    [81] = { "Fair", "7e7a73" }, [110] = { "Fair", "7e7a73" }, [111] = { "High", "a14400", "up" }, [150] = { "High", "a14400", "up" },
    [151] = { "Very high", "6f0e0f", "up" } }
  for pct, w in pairs(want) do
    local p, band = Core.band(pct * 1000, 100000)
    eq(band, w[1], pct .. "%")
    v:set(p, band)
    eq(hexOf(v.bg), w[2], pct .. "% fill"); eq(v.bg.__shown, true)
    eq(v.label.__text, pct .. "%")
    if w[3] then
      eq(argsOf(v.glyph, "SetAtlas")[1], "auctionhouse-ui-sortarrow")
      local tc = argsOf(v.glyph, "SetTexCoord")
      eq(table.concat(tc, ","), w[3] == "up" and "0,1,0,1" or "0,1,1,0", pct .. "% arrow " .. w[3])
      eq(argsOf(v.glyph, "SetSize")[1], 10)
    else
      eq(argsOf(v.glyph, "SetSize")[1], 8, "Fair: an 8 px square")
    end
    eq(tipText(v), w[1] .. ": " .. pct .. "% of fair value")
  end
  v:set(151, "Very high")
  eq(v.edge.t.__shown, true, "Very high has its edge")
  v:set(39, "Very low")
  eq(v.edge.t.__shown, false, "the others none")
  local tc = argsOf(v.label, "SetTextColor")
  eq(tc[1] < 0.1, true, "dark text on the light bands")
  v:set(nil)
  eq(v.label.__text, "No price"); eq(v.bg.__shown, false, "no fill"); eq(v.edge.t.__shown, true, "a dim edge")
  eq(v.glyph.__shown, false, "no glyph")
  v.tipText = "No price: too few prices"
  eq(tipText(v), "No price: too few prices", "the caller's reason")
end)

T("tip_lines: the tip helper: strings as 0.4.2; a label and its value, gold headers, grey notes, gaps; the hint last", function()
  local ui = QF.ui
  local f, out = G.CreateFrame("Frame"), nil
  ui.tip(f, function() return out[1], out[2] end)
  local function num(x) return type(x) == "number" and ("%.3g"):format(x) or tostring(x) end
  local function col(hex) local r, g, b = ui.rgb(hex); return num(r) .. "," .. num(g) .. "," .. num(b) end
  local function show(title, lines) -- every GameTooltip call but SetOwner, in order
    out = { title, lines }
    local n, t = #calls, {}
    f.__scripts.OnEnter(f)
    for i = n + 1, #calls do
      local c = calls[i]
      if c.name:find("^GameTooltip:") and c.name ~= "GameTooltip:SetOwner" then
        local a = {}
        for k = 1, #c.args do a[k] = num(c.args[k]) end
        t[#t + 1] = c.name:sub(13) .. "(" .. table.concat(a, ",") .. ")"
      end
    end
    return table.concat(t, " ")
  end
  eq(show("Sends nothing."), "SetText(Sends nothing.,1,1,1,1,true) Show()", "a string: white, wrapped, as 0.4.2")
  eq(show("Title", { "one", "two" }), "SetText(Title,1,0.82,0,1,true) AddLine(one,1,1,1,true) AddLine(two,1,1,1,true) Show()",
    "a title and strings: gold, then white wrapped lines, as 0.4.2")
  local s0 = count("GameTooltip:SetText")
  eq(show({ l = "Resale", r = "3g" }, { { l = "Estimate", r = "3g  used", lc = "plus", rc = "plus" }, { l = "Evidence", r = "Some" },
    { h = "Built from" }, "a white line", { gap = true }, { note = "A grey note." } }),
    "AddDoubleLine(Resale,3g,1,0.82,0,1,1,1) AddDoubleLine(Estimate,3g  used," .. col("5fe08f") .. "," .. col("5fe08f") .. ") "
    .. "AddDoubleLine(Evidence,Some,1,1,1,1,1,1) AddLine(Built from,1,0.82,0) AddLine(a white line,1,1,1,true) AddLine( ) "
    .. "AddLine(A grey note.," .. col("c2bcb2") .. ",true) Show()", "pairs: the title gold and first, its value white")
  eq(count("GameTooltip:SetText"), s0, "a table title: no SetText")
  eq(show({ l = "Resale", r = "1g", rc = "sec" }), "AddDoubleLine(Resale,1g,1,0.82,0," .. col("c2bcb2") .. ") Show()",
    "a token on the title's value")
  f.itemOf = function() return { id = 1 } end
  local t = show({ l = "Row", r = "1g" }, { { note = "Note." } })
  eq(t:find("AddLine(Note.," .. col("c2bcb2") .. ",true) AddLine(Right-click: open in Price check.", 1, true) ~= nil
    and t:sub(-27) == ",0.76,0.74,0.7,true) Show()" and select(2, t:gsub("Right%-click", "")) == 1, true,
    "an item row's hint after the note, last, once: " .. t)
  f.itemOf = nil
  local shows = count("GameTooltip:Show")
  eq(show(nil), "", "nil: nothing"); eq(count("GameTooltip:Show"), shows, "nil: no Show")
end)

T("widgets: the price ruler draws the Lofty example and keeps its labels clear of the ends", function()
  local r = QF.ui.ruler(G.CreateFrame("Frame"), 440)
  local f = { v = 69900, lo = 50000, hi = 100000, p25 = 62100, p75 = 79900 }
  r:set(26969, f)
  eq(r.__shown, true)
  local z = {}
  for i = 1, 5 do
    local zone = r.zones[i]
    if zone.__shown then z[#z + 1] = pointOf(zone, "TOPLEFT") .. "+" .. argsOf(zone, "SetWidth")[1] .. ":" .. hexOf(zone.bg) end
  end
  eq(table.concat(z, " "), "0+64:76eecb 64+115:43c09f 179+114:7e7a73 293+147:a14400", "the zones at full strength")
  eq(pointOf(r.tick, "TOPLEFT"), 254, "the fair tick, 2 px on 255")
  eq(pointOf(r.marker, "TOPLEFT"), 15, "the marker on 20")
  eq(table.concat(argsOf(r.marker, "SetTexCoord"), ","), "0,1,1,0", "pointing down")
  eq(pointOf(r.line, "TOPLEFT"), 212, "the bracket from 212"); eq(argsOf(r.line, "SetWidth")[1], 98, "to 310")
  eq(pointOf(r.rend, "TOPLEFT"), 308)
  eq(r.title.__text, "Where 2g 69s 69c sits"); eq(r.fair.__text, "Fair 6g 99s")
  eq(r.mark.__text, "2g 69s 69c · 39%")
  eq(pointOf(r.mark, "TOPLEFT"), 46, "near the left end the label starts 46 px in")
  eq(r.lo.__text, "2g 33s"); eq(r.hi.__text, "10g 37s"); eq(r.typical.__text, "typical 6g 21s-7g 99s")
  local tw = #r.typical.__text * 6
  eq(pointOf(r.typical, "TOPLEFT"), math.floor(261 - tw / 2 + 0.5), "centred on the bracket")
  eq(tipText(r.zones[1]), "Very low: under 50% of fair value")
  r:set(99000, f) -- near the right end
  local mw = #r.mark.__text * 6
  eq(pointOf(r.mark, "TOPLEFT"), 440 - 46 - mw, "near the right end it ends 46 px in")
  r:set(300000, f) -- far over fair: fair sits at 52, the bracket at 39-68
  eq(pointOf(r.fair, "TOPLEFT"), #r.title.__text * 6 + 8, "the fair label starts 8 px after the title")
  eq(pointOf(r.typical, "TOPLEFT"), 56, "the typical label at least 56 px in")
  local before = created()
  r:set(26969, { v = 69900 })
  eq(r.line.__shown, false, "no p25: no bracket"); eq(r.typical.__shown, false)
  r:set(26969, { ev = "Thin" })
  eq(r.__shown, false, "no fair value: hidden")
  eq(created(), before, "set creates nothing")
end)

T("widgets: funnel, seg, chip, badge, pips and key cap size themselves to their text; set creates nothing", function()
  local ui, p = QF.ui, G.CreateFrame("Frame")
  local fn = ui.funnel(p, 5)
  local picked
  local before = created()
  fn:set({ { n = "500+", label = "found" }, { n = "63", label = "match your filters", on = true, click = function() picked = "match" end },
    { n = "59", label = "have a fair value" }, { n = "4", label = "deals", color = "gold", tip = "Click to list only the 4 deals." },
    { n = "+1", label = "thin", color = "gold", joined = true } })
  eq(pointOf(fn.stages[1], "LEFT"), 0)
  local w1 = 4 * 6 + 5 + 5 * 6
  eq(pointOf(fn.seps[2], "LEFT"), w1 + 8, "> 8 px after the stage"); eq(pointOf(fn.stages[2], "LEFT"), w1 + 16 + 6, "and 8 px before the next")
  eq(fn.seps[5].__shown, false, "thin joins the deals without >"); eq(fn.stages[5].__shown, true)
  eq(fn.stages[2].line.__shown, true, "the active filter underlined"); eq(fn.stages[1].line.__shown, false)
  eq(argsOf(fn.stages[4].num, "SetTextColor")[1], 1, "deals gold"); eq(argsOf(fn.stages[4].num, "SetTextColor")[3], 0)
  local sent = requests()
  click(fn.stages[2]); eq(picked, "match"); click(fn.stages[1])
  eq(requests(), sent, "filters send nothing")
  eq(tipText(fn.stages[4]), "Click to list only the 4 deals.")
  fn:set({ { n = "0", label = "found", color = "warn" } })
  eq(fn.stages[2].__shown, false); eq(fn.seps[2].__shown, false)
  local s = ui.seg(p, { "7 days", "30 days", "All time" }, 30, function(i) picked = i end, { 80, 90, 100 })
  eq(argsOf(s, "SetSize")[1], 80 + 90 + 100 + 2, "1 px apart")
  s:set(2); eq(argsOf(s.parts[2], "SetNormalFontObject")[1], "GameFontNormalMed3"); eq(argsOf(s.parts[1], "SetNormalFontObject")[1], "GameFontHighlightMedium")
  s:enable(3, false, "Not now"); eq(s.parts[3].__enabled, false); eq(tipText(s.parts[3]), "Not now")
  click(s.parts[1]); eq(picked, 1)
  local c = ui.chip(p, 24, 12)
  c:set("Plate", true)
  eq(argsOf(c, "SetWidth")[1], 14 + 5 * 6 + 20, "padding 10, the check 10 + 4, the text"); eq(c.check.__shown, true)
  eq(hexOf(c.edge.t), "ffd100", "on: a gold edge")
  c:set("Plate", false)
  eq(argsOf(c, "SetWidth")[1], 5 * 6 + 20); eq(c.check.__shown, false); eq(hexOf(c.edge.t), "4d4842")
  local b = ui.badge(p, "risky")
  b:set("Risky", "Risky: you lost money on 2 of 2 flips")
  eq(argsOf(b, "SetWidth")[1], 5 * 6 + 12); eq(argsOf(b, "SetHeight")[1], 20); eq(tipText(b), "Risky: you lost money on 2 of 2 flips")
  eq(argsOf(ui.badge(p, "yours", 18), "SetHeight")[1], 18, "18 tall in a meta line")
  local pp = ui.pips(p)
  pp:set(2)
  local function texOf(q) local t = {}; for _, x in ipairs(frames) do if x.__parent == q and x.__type == "Texture" then t[#t + 1] = x end end; return t end
  eq(hexOf(texOf(pp.sq[2])[2]), "ffd100", "Some: two gold pips"); eq(hexOf(texOf(pp.sq[3])[1]), "6b665f", "an off pip: a frame edge")
  eq(hexOf(texOf(pp.sq[3])[2]), "0d0c0a", "around a dark fill")
  local k = ui.keycap(p)
  k:set("F6"); eq(k.__shown, true); eq(argsOf(k, "SetWidth")[1], 2 * 6 + 10)
  k:set(nil); eq(k.__shown, false, "hidden without a key")
  local n = created()
  fn:set({ { n = "1", label = "found" } }); s:set(1); c:set("x", true); b:set("NEW"); pp:set(3); k:set("F6")
  eq(created(), n, "setters create nothing")
  eq(created() - before > 0, true)
end)

T("makeTable knobs: header height, fonts and tooltips, gap 0, make, line height and count, hover highlight", function()
  local items = { { name = "A" }, { name = "B" } }
  local made, box = 0, nil
  box = QF.ui.makeTable(G.CreateFrame("Frame"), { cols = { { "Item" }, { "Paid", 96, "What you paid for it" }, { "Profit", 104 } },
    rows = 5, h = 32, icon = 24, head = 26, headFont = "GameFontNormal", nameFont = "GameFontHighlightMedium",
    cellFont = "GameFontHighlightMedium", gap = 0, lines = 4, lineH = 16, lineFont = { "GameFontHighlight", "body" }, hl = "hover",
    count = function(x) return x.name == "A" and 2 or 9 end, id = function(x) return x.name end,
    make = function(r) made = made + 1; r.extra = true end, items = function() return items end,
    fill = function(r, x) r.name:SetText(x.name) end, detail = function(lines, x) for _, l in ipairs(lines) do l:SetText(x.name) end end })
  eq(made, 5, "make once per pooled row"); eq(box.rows[1].extra, true)
  eq(argsOf(box, "SetHeight")[1], 26 + 5 * 32 + 3)
  eq(argsOf(box.rows[1], "SetHighlightTexture")[1].__type, "Texture", "a hover colour texture")
  eq(argsOf(box.rows[1].name, "SetFontObject")[1], "GameFontHighlightMedium")
  eq(argsOf(box.rows[1].cells[2], "SetFontObject")[1], "GameFontHighlightMedium")
  eq(argsOf(box.rows[1].lines[1], "SetFontObject")[1], "GameFontHighlight")
  local p2 = box.rows[1].lines[2].__points[1]
  eq(p2[3], -32 - 16, "lines 16 px apart")
  local tipFrame = find(function(f) return f.__parent == box and f.__type == "Frame" and f.__scripts.OnEnter end)
  eq(tipText(tipFrame), "What you paid for it", "a header tooltip")
  local cellX = {}
  for k = 2, 3 do for _, p in ipairs(box.rows[1].cells[k].__points) do if p[1] == "RIGHT" then cellX[k] = p[4] end end end
  eq(cellX[3] .. "," .. cellX[2], "-4,-108", "gap 0: the columns at their full width")
  box.refresh()
  click(box.rows[1])
  eq(box.rows[1].lines[2].__shown, true); eq(box.rows[1].lines[3].__shown, false, "count: 2 lines for A")
  eq(argsOf(box.rows[1], "SetHeight")[1], 32 + 2 * 16 + 4)
  click(box.rows[2])
  eq(box.rows[2].lines[4].__shown, true, "at most t.lines"); eq(argsOf(box.rows[2], "SetHeight")[1], 32 + 4 * 16 + 4)
end)

T("panel follows the AH; ticker runs only while shown", function()
  local panel = QF.panel
  eq(panel.__parent, G.UIParent, "parented to UIParent")
  eq(panel.__template, "BasicFrameTemplateWithInset", "template")
  local ticker = S.tickers[#S.tickers]
  setAH(false)
  eq(panel.__shown, false, "hidden with the AH")
  eq(ticker.cancelled, true, "ticker stopped")
  QF.togglePanel()
  eq(panel.__shown, false, "toggle does nothing while the AH is closed")
  setAH(true)
  eq(panel.__shown, true, "shown with the AH")
  QF.togglePanel()
  eq(panel.__shown, false, "toggle hides")
  QF.togglePanel()
  eq(panel.__shown, true, "toggle shows")
end)

T("nothing touches AuctionHouseFrame; no pcall around PlaceBid; only allowed globals written", function()
  for _, c in ipairs(calls) do
    -- DECISION 281: IsShown and the one SetSearchText, nothing else
    assert(not c.name:find("^AuctionHouseFrame:") or c.name == "AuctionHouseFrame:IsShown" or c.name == "AuctionHouseFrame:SetSearchText",
      "called " .. c.name)
  end
  for i, c in ipairs(calls) do
    if c.name == "C_AuctionHouse.PlaceBid" then
      assert(calls[i - 1].name ~= "pcall", "PlaceBid inside pcall")
    end
  end
  local allowed = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true, QuickFlips_Next = true,
    BINDING_HEADER_QUICKFLIPS = true, BINDING_NAME_QUICKFLIPS_NEXT = true }
  for _, k in ipairs(writes) do assert(allowed[k], "wrote global " .. k) end
  eq(type(G.QuickFlips_Next), "function", "QuickFlips_Next defined")
  for _, c in ipairs(calls) do -- a named frame is a new global in game
    if c.name == "CreateFrame" then eq(c.args[2], nil, "a frame named " .. tostring(c.args[2])) end
  end
  local h = assert(io.open(ADDON .. "QuickFlips.toc", "rb"))
  local toc = h:read("*a")
  h:close()
  for f in toc:gmatch("([%w_]+%.lua)") do -- every file the game loads: frames nameless, nothing re-parented
    h = assert(io.open(ADDON .. f, "rb"))
    local src = h:read("*a")
    h:close()
    for args in src:gmatch("CreateFrame%s*(%b())") do
      assert(args:match('^%(%s*"%w+"%s*%)$') or args:match('^%(%s*"%w+"%s*,%s*nil%s*[,)]'), f .. ": a named frame " .. args)
    end
    assert(not src:find("SetParent", 1, true), f .. " re-parents a frame (the restricted buttons are set once)")
  end
  for nsName in pairs(API) do -- no wrapper can run code before PlaceBid (or any other C_ call)
    for k, fn in pairs(G[nsName]) do eq(fn, API_FNS[nsName .. "." .. k], nsName .. "." .. k .. " is the original") end
  end
end)

T("section 16: every control, clicked once, sends what the table says and nothing more", function()
  setAH(true)
  S.ready, S.scan = true, nil
  db.searches = { search { name = "A" }, search { name = "B" } }
  for i = 3, 10 do db.searches[i] = search { name = "S" .. i } end
  local B = SB()
  local function sends(label, f, want, scans)
    assert(f and f.__scripts.OnClick, label .. ": a control with a click")
    local r0, s0 = requests(), count("QF.startScan")
    click(f)
    eq(requests() - r0, want, label .. ": requests")
    eq(count("QF.startScan") - s0, scans or 0, label .. ": scans")
  end
  local thin = entry(105, 33600, { v = 67200, ev = "Thin", wm = 4 }, { search = db.searches[1] })
  local function state(t) draw(t or { current = db.searches[1], rows = { thin }, opened = thin, n = counts({ found = 1, match = 1, priced = 1 }) }) end
  state()
  sends("Scan (header)", find(function(f) return f.__parent == QF.panel.header and f.__type == "Button" end), 0, 1)
  sends("+ New search", B.newChip, 0); click(find(function(f) return f.__text == "Cancel" and f.__parent == editorFrame() end))
  sends("Edit", B.editBtn, 0); click(find(function(f) return f.__text == "Cancel" and f.__parent == editorFrame() end))
  sends("More (N)", B.moreChip, 0)
  sends("a More row", B.morePop.rows[1], 1)
  state(); sends("a search chip", B.chips[2], 1)
  state(); sends("the match filter", B.fun.stages[2], 0); sends("the deals filter", B.fun.stages[4], 0)
  state(); sends("Show left-out", B.leftLink, 0)
  QF.showPrice = rec("QF.showPrice")
  state(); sends("Price check >", B.detail.market, 0)
  QF.showPrice = nil
  state(); sends("a result row", snipeTable().rows[1], 1)
  state(); sends("Load more", B.loadLink, 1)
  state(); sends("Next", B.next, 1)
  state({ current = db.searches[1], rows = {}, n = counts({ found = 2, left = { own = 2 } }), left = { entry(301, 1000, 100000, { left = "own" }) } })
  sends("Load more (card)", SB().card.buttons.load, 1)
  sends("Show left-out (card)", SB().card.buttons.left, 0)
  sends("Edit search (card)", SB().card.buttons.edit, 0)
  local ed = editorFrame()
  for _, c in ipairs({ ed.tchips[4], ed.schips[1], ed.allSlots, ed.qchips[1], ed.rotate, ed.sound, ed.uncollected, ed.vendor, ed.sec2, ed.addSfx,
    ed.page, ed.del, ed.del }) do
    if c.__type == "CheckButton" then c.__checked = not c.__checked end
    sends("an editor control", c, 0)
  end
  click(SB().editBtn)
  sends("Cancel", find(function(f) return f.__text == "Cancel" and f.__parent == editorFrame() end), 0)
  click(SB().editBtn)
  sends("< Snipe", find(function(f) return f.__text == "< Snipe" end), 0)
  click(SB().editBtn)
  sends("Save", find(function(f) return f.__text == "Save" and f.__parent == editorFrame() end), 0)
  click(SB().editBtn)
  sends("Save and search", find(function(f) return f.__text == "Save and search" end), 1)
  state({ current = db.searches[1], rows = { entry(201, 30000, nil, { search = db.searches[1] }) }, noScan = true, full = true,
    n = counts({ found = 1, match = 1 }) })
  sends("Scan now", SB().card.buttons.scan, 0, 1)
  state({ current = db.searches[1], target = { auctionID = 77, buyout = 5000, name = "X", key = "1:0:0:0", t = S.time } })
  local r0 = requests()
  click(B.buy)
  eq(requests() - r0, 1, "Buy: one PlaceBid"); eq(lastCall("C_AuctionHouse.PlaceBid").args[1], 77)
  for _, t in ipairs({ "Explore", "Price check", "Sell", "Ledger", "Snipe" }) do sends("the " .. t .. " tab", find(function(f) return f.__parent == QF.panel.tabBar and f.label and f.label.__text == t end), 0) end
  local g = atlasOwner("questlog-icon-setting")
  sends("the gear", g, 0)
  local seg = find(function(f) return rawget(f, "parts") and f.parts[1].__text == "100%" end)
  sends("Size 100%", seg.parts[1], 0)
  sends("< Back", find(function(f) return f.__text == "< Back" end), 0)
  sends("Dock / Float", dockButton(), 0); sends("Dock / Float again", dockButton(), 0)
  QF.panel:Show()
  draw({ page = 0 })
  db.searches = {}
end)

print(("glue_sniper_ui_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
