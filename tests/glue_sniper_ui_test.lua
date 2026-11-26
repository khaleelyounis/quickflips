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
function M.SetFocus(f) S.focus = f end
function M.SetPoint(f, ...) f.__points = f.__points or {}; f.__points[#f.__points + 1] = { ... } end
function M.ClearAllPoints(f) f.__points = {} end
function M.LockHighlight(f) f.__locked = true end
function M.SetFrameStrata(f, s) f.__strata = s end
function M.UnlockHighlight(f) f.__locked = false end
function M.SetTexture(f, t) f.__tex = t end
function M.SetFontObject(f, font) f.__font = font end
function M.SetVertexColor(f, ...) f.__vc = { ... } end
function M.IsOwned(f, owner) return S.tipOwner == owner end
function M.SetWidth(f, w) f.__w = w end
function M.GetStringHeight(f) return f.__text and f.__text ~= "" and 24 or 0 end -- two lines of a small font

local Obj, newObj = {}
function M.GetFontString(f) f.__fs = f.__fs or newObj("FontString", nil, f); return f.__fs end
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
    GetItemSubClassInfo = function(class, sub) return class == 4 and ({ [0] = "Miscellaneous", [1] = "", [6] = "Shields" })[sub] end,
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
  CreateFrame = function(otype, name, parent, tpl) return newObj(otype, name, parent, tpl) end,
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
local db = { v = 1, lastScan = 0, house = "auto",
  opt = { cut = { F = 0.05, G = 0.15 }, k = { 0.05, 0.20, 0.60 }, goblinDepositMult = 5, keepDays = 30,
    defaultMaxPct = 0.6, defaultMinProfit = 10000, sound = true, dailyCap = 0, itemCap = 0, tiedCap = 0, dealChat = 1 },
  h = { F = {}, G = {} }, sold = { F = {}, G = {} }, keymap = {}, log = {}, searches = {}, sfxId = {} }
local QF = { db = db, ahOpen = false }
ns.QF = QF
local function hooks() return setmetatable({}, { __call = function(t, fn) t[#t + 1] = fn end }) end
QF.onScanDone, QF.onLog = hooks(), hooks()
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
local STUBS = {
  onAH = function(fn) ahCallbacks[#ahCallbacks + 1] = fn end,
  keyFromLink = function(link) return Core.keyFromLink(link) end,
  house = function() return "F" end,
  cut = function() return 0.05 end,
  scanState = function() return { running = false, nextIn = 0 } end,
  startScan = function() end,
  fair = function(hk, id, c, price, fx)
    local m = MARKET[hk]
    if type(m) == "number" then m = { v = m } end
    local f = { st = S.stats and S.stats[hk] or { str = 0.5 }, has = m ~= nil, nm = 0, no = 0, ns = 0, wm = 0, wo = 0, ws = 0, gear = true }
    if m then
      f.v, f.ev, f.vary = m.v, m.ev or "Some", m.vary
      f.wm, f.nm, f.wo, f.no, f.ws, f.ns = m.wm or 6, m.wm or 6, m.wo or 0, m.wo or 0, (m.ns or 0) * 3, m.ns or 0
    end
    if not f.v and c.noScan then f.why = "noscan" end
    return f
  end,
  verdict = function(price, f, rule, c, vendor)
    return Core.verdict(price, f, rule, { cut = 0.05, deposit = 100, str = f.st.str, vendor = vendor })
  end,
  ruleOf = function(s) return { maxPct = s.maxPct or 0, minProfit = s.minProfit or 0, minEv = "Some", vendor = s.vendor } end,
  factsFor = function(id, k, q)
    local it = S.items[id] or {}
    return { class = it.class or 4, sub = it.sub, inv = it.inv, q = q or it.q or 2, req = it.req,
      ilvl = k and (k.itemLevel or 0) > 0 and k.itemLevel or it.ilvl, vendor = it.vendor, cold = it.cold }
  end,
  fairSources = function(f) -- Data.lua's (tested in glue_data_scan_test), short form
    local p = {}
    if f.wm > 0 then p[#p + 1] = plural(f.nm, "similar item") end
    if f.wo > 0 then p[#p + 1] = plural(f.no, "listing") end
    if f.ws > 0 then p[#p + 1] = plural(f.ns, "sale") end
    return table.concat(p, ", ") .. (f.vary and ", prices vary a lot" or "")
  end,
  fairWhy = function(f) return f.why == "noscan" and "No price · no scan yet" or "No price: no similar items, no history" end,
  learnSuffix = function(name, base, isVariant, key, sfx) -- Data.lua's sfxId part
    local s = name and Core.suffixOf(name, base, isVariant)
    if s and sfx and sfx > 0 then db.sfxId[sfx] = s end
  end,
  ctx = function() return { house = "F", today = 1, copperOK = true, noScan = S.noScan } end,
  suffixes = function() return S.sfx or {} end, -- Data.lua's A-Z union of seen and saved suffixes
  ledger = function() return { byName = S.byName or {}, hold = { tiedUp = S.tiedUp or 0 } } end, -- Mail.lua's cached build
  spentToday = function() return S.spent or 0 end, -- Data.lua's sum of today's buys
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
  eq(by[105].v.star, "hollow", "Thin evidence: the hollow star"); eq(by[101].v.why, "limit"); eq(by[106].v.why, "noprice")
  eq(st.left[1].left, "own")
  local n = st.n
  eq(n.found .. "|" .. n.match .. "|" .. n.priced .. "|" .. n.deals .. "|" .. n.thin .. "|" .. n.left.own, "7|6|4|3|1|1", "the funnel counts")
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
  for k in pairs(buy.__scripts) do -- nothing else may run in the same click, before or after OnClick
    assert(k == "OnClick" or k == "PostClick", "Buy has a " .. k .. " script")
  end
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
  eq(buy.__text, "Buy Pants of the Monkey for 21000c", "text")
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
  assert(S.printed[#S.printed]:find("Bought " .. LINK .. " for 21000c", 1, true), "bought message")
  eq(QF.snipe.byKey["100:0:0:0"], nil, "the bought row leaves the lists"); eq(#QF.snipe.rows, 0); eq(QF.snipe.n.found, 0, "and the counts")
  eq(buy.__text, "Buy", "no longer pending")

  -- 100g and up: Buy and the Bought line still show every copper
  QF.snipe.target = { auctionID = 8, buyout = 1502530, name = "W", key = "1:0:0:0", t = S.time }
  refresh()
  eq(buy.__text, "Buy W for 1502530c", "exact Buy label")
  click(buy)
  buy.__scripts.PostClick(buy, "LeftButton", false)
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 8)
  assert(S.printed[#S.printed]:find("Bought W for 1502530c", 1, true), "exact bought message")

  -- the 10 s timeout also releases the button
  QF.snipe.target = { auctionID = 6, buyout = 500, name = "X", key = "1:0:0:0", t = S.time }
  click(buy)
  buy.__scripts.PostClick(buy, "LeftButton", false)
  eq(buy.__text, "Buying...", "pending again")
  S.timers[#S.timers].fn()
  eq(buy.__text, "Buy", "timer cleared pending")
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
  -- a ☆ row whose cheapest listing went up but is still a ☆ deal at that price arms Buy too
  MARKET["108"] = { v = 100000, ev = "Thin", wm = 4 }
  QF.openDeal({ row = { itemKey = key(108), min = 20000 }, search = search { name = "G" }, v = { star = "hollow" } })
  S.search = { { auctionID = 9, buyoutAmount = 25000, quantity = 1, itemLink = LINK, containsOwnerItem = false, containsAccountItem = false } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(108))
  eq(QF.snipe.target and QF.snipe.target.auctionID, 9, "still ☆ at 25000: armed"); eq(QF.snipe.status, "target")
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
  assert(src:find('buy:SetScript("OnClick", function() local t = QF.snipe.target; if t then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)', 1, true),
    "exact OnClick shape")
  f = assert(io.open(ADDON .. "Sniper.lua", "rb"))
  src = f:read("*a")
  f:close()
  assert(not src:find("PlaceBid"), "Sniper.lua never calls PlaceBid")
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
  eq(buy.__enabled, true, "at the daily cap: allowed"); eq(buy.__text, "Buy Capped for 6000c")
  S.spent = 4001; refresh()
  eq(buy.__enabled, false, "over the daily cap"); eq(buy.__text, "Over daily cap (10000c)")
  o.itemCap = 0.5; refresh()
  eq(buy.__text, "Over daily cap (10000c)", "the daily cap first")
  o.dailyCap = 0; refresh()
  eq(buy.__enabled, false, "over the item cap"); eq(buy.__text, "Over item cap (5000c)")
  o.itemCap = 0.5999; refresh()
  eq(buy.__enabled, false, "1c over the item cap"); eq(buy.__text, "Over item cap (5999c)")
  o.itemCap = 0.6; refresh()
  eq(buy.__enabled, true, "at the item cap: allowed"); eq(buy.__text, "Buy Capped for 6000c")
  o.itemCap, S.spent = 0, 10 ^ 9; refresh()
  eq(buy.__enabled, true, "0 = off, whatever was spent")
  o.dailyCap = 1; S.tickers[#S.tickers].fn() -- the 1 s ticker gates too
  eq(buy.__enabled, false, "gated by the ticker"); eq(buy.__text, "Over daily cap (10000c)")
  QF.snipe.target.t = S.time - 121; refresh() -- a stale target reads plain Buy, over the cap or not
  eq(buy.__enabled, false, "stale"); eq(buy.__text, "Buy", "no cap label on a stale target")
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

T("tied-up warning: red first in the Snipe status line when the ledger's tiedUp is over tiedCap; a warning only", function()
  local st, refresh, o = QF.snipe, QF.onDeals[1], db.opt
  db.searches = { search { name = "A" } }
  st.current, st.i, st.status, st.page, st.full, st.at = db.searches[1], 1, "done", 1, true, S.time
  local status = find(function(f) local p = f.__points and f.__points[1]; return f.__type == "FontString" and p and p[1] == "BOTTOMLEFT" and p[3] == 58 end)
  o.tiedCap, S.tiedUp = 2, 20000 -- exactly 2g: no warning
  refresh()
  eq(status.__text, "A · all listings loaded · 0 s ago", "at the cap")
  S.tiedUp = 20001; refresh()
  eq(status.__text, "|cffff4a3agold tied up over cap|r|cff808080 · |rA · all listings loaded · 0 s ago", "over it: first")
  st.current, st.page = nil, 0; refresh()
  eq(status.__text, "|cffff4a3agold tied up over cap|r|cff808080 · |rNo search yet", "no search yet")
  st.current = db.searches[1]
  local before = count("C_AuctionHouse.SendBrowseQuery")
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.SendBrowseQuery"), before + 1, "Next still searches")
  o.tiedCap = 0; refresh()
  assert(not status.__text:find("tied up"), "0 = off")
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
  eq(lines[1], "|cffffd100QuickFlips|r New deal: |cff0070dd[Told Blade]|r for 30000c (30% of fair value, about |cff1eff00+"
    .. d.v.sort .. "c|r). Press F5 at the auction house.")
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
  assert(lines[1]:find("[Told Blade]|r for 25000c", 1, true), lines[1])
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
  eq(lines[1]:match("Press (.*)$"), "Next search at the auction house.", "no key bound")
  assert(lines[1]:find("|cffa335ee[Keyless Cap]|r", 1, true), "in its quality colour")
  p = #S.printed
  S.browse = { browseRow(701, 40000), browseRow(704, 30000) }
  G.QuickFlips_Next(); browse() -- P: the ring again, not new, never told; the gem vendors for more than it resells
  eq(dealOf(701).isNew, false, "seen before")
  local gem = dealOf(704).v
  eq(gem.flipProfit, 170000); eq(gem.profit < gem.flipProfit, true, "vendoring beats reselling")
  lines = news(p)
  eq(#lines, 1, "only NEW deals are told")
  assert(lines[1]:find("[Vendor Gem]|r for 30000c (30% of fair value, about |cff1eff00+170000c|r)", 1, true), lines[1])
  -- a new ☆ is listed but neither told nor sounded; the sound needs the search's and the option's switches
  MARKET["705"], MARKET["706"], MARKET["707"] = { v = 100000, ev = "Thin", wm = 4 }, 100000, 100000
  S.keyInfo[705], S.keyInfo[706], S.keyInfo[707] = { itemName = "Thin Hood", quality = 2 }, { itemName = "Mute Hood", quality = 2 },
    { itemName = "Hushed Hood", quality = 2 }
  local sounds
  p, sounds = #S.printed, count("PlaySound")
  S.browse = { browseRow(705, 30000) }
  G.QuickFlips_Next(); browse() -- Q
  eq(dealOf(705).v.star, "hollow"); eq(dealOf(705).isNew, true)
  eq(#news(p), 0, "a new ☆ is not told"); eq(count("PlaySound"), sounds, "nor sounded")
  db.searches[1].sound = false
  S.browse = { browseRow(706, 30000) }
  G.QuickFlips_Next(); browse() -- P, its sound off
  eq(#news(p), 1, "told"); eq(count("PlaySound"), sounds, "the search's sound off: silent")
  db.opt.sound = false
  S.browse = { browseRow(707, 30000) }
  G.QuickFlips_Next(); browse() -- Q, sound option off
  eq(#news(p), 2, "told"); eq(count("PlaySound"), sounds, "the sound option off: silent")
  db.opt.sound = true
  db.searches, QF.snipe.current = {}, nil
end)

T("editor stores gold as copper and percent as a fraction; validates numbers", function()
  db.searches = {}
  S.sfx = { "of the Bear", "of the Monkey", "of the Owl" }
  local newBtn = find(function(f) return f.__text == "New" and f.__template == "UIPanelButtonTemplate" end)
  local editor = find(function(f) return rawget(f, "inputs") end)
  click(newBtn)
  eq(editor.__shown, true, "editor shown")
  local inp, chk = editor.inputs, editor.checks
  eq(inp.maxPct.__text, "60", "default max %")
  eq(inp.minProfit.__text, "1", "default min profit in gold")
  inp.name.__text = "  Cloth legs "
  inp.minProfit.__text = "2.5"
  inp.maxPct.__text = "45"
  inp.ilvlMin.__text = ""
  eq(inp.suffixes, nil, "no Suffixes input any more")
  tick(sfxBox(editor, "of the Owl"), true)
  tick(sfxBox(editor, "of the Monkey"), true)
  chk.q4.__checked = false
  chk.c4.__checked = true
  local save = find(function(f) return f.__text == "Save" and f.__parent == editor end)
  click(save)
  eq(#db.searches, 1, "saved")
  local s = db.searches[1]
  eq(s.name, "Cloth legs", "trimmed name")
  eq(s.minProfit, 25000, "2.5 g = 25000 copper")
  eq(s.maxPct, 0.45, "45% = 0.45")
  eq(s.ilvlMin, 0, "empty = 0")
  eq(table.concat(s.suffixes, "|"), "of the Monkey|of the Owl", "checked suffixes, A-Z")
  eq(table.concat(s.qualities, ","), "2,3", "qualities")
  eq(table.concat(s.classes, ","), "4", "classes")
  eq(s.rotate, true, "rotate default")
  eq(editor.__shown, false, "editor closed")

  click(newBtn)
  inp.name.__text = "Other"
  inp.minProfit.__text = "abc"
  click(save)
  eq(#db.searches, 1, "bad number not saved")
  assert(editor.err.__text ~= "", "error shown")
  inp.minProfit.__text = "1"
  inp.name.__text = "Cloth legs"
  click(save)
  eq(#db.searches, 1, "duplicate name not saved")
end)

T("Tab / Shift-Tab move through the editor inputs and wrap", function()
  local editor = find(function(f) return rawget(f, "inputs") end)
  local inp = editor.inputs
  local function tab(eb, shift) S.shift = shift; eb.__scripts.OnTabPressed(eb); S.shift = nil; return S.focus end
  eq(tab(inp.name), inp.text, "name -> search text")
  eq(tab(inp.maxPct), inp.minProfit, "max % -> min profit")
  eq(tab(inp.ilvlMin), inp.ilvlMax, "min item lvl -> max item lvl")
  eq(tab(inp.ilvlMax), inp.name, "last wraps to first")
  eq(tab(inp.text, true), inp.name, "shift: search text -> name")
  eq(tab(inp.name, true), inp.ilvlMax, "shift: first wraps to last")
  local order, back, at = { "name", "text", "minLevel", "maxLevel", "maxPct", "minProfit", "ilvlMin", "ilvlMax" }, {}, inp.name
  for i, k in ipairs(order) do
    eq(at, inp[k], "Tab step " .. i)
    at = tab(at)
  end
  eq(at, inp.name, "the full cycle wraps")
  for i = #order, 1, -1 do back[#back + 1] = order[i] end
  for i, k in ipairs(back) do at = tab(at, true); eq(at, inp[k], "Shift-Tab step " .. i) end
  for i = 2, #order do -- the Tab order is the reading order: top to bottom, left to right
    local a, b = inp[order[i - 1]].__points[1], inp[order[i]].__points[1]
    assert(b[3] < a[3] or (b[3] == a[3] and b[2] > a[2]), order[i] .. " reads after " .. order[i - 1])
  end
end)

-- armor types and slots: the query's class filters as "class:sub:inv", and an armor entry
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
local function dump(v)
  if type(v) == "number" then return ("%.17g"):format(v) end
  if type(v) ~= "table" then return type(v) == "string" and ("%q"):format(v) or tostring(v) end
  local ks, t = {}, {}
  for k in pairs(v) do ks[#ks + 1] = k end
  table.sort(ks, function(a, b) return tostring(a) < tostring(b) end)
  for _, k in ipairs(ks) do t[#t + 1] = tostring(k) .. "=" .. dump(v[k]) end
  return "{" .. table.concat(t, ",") .. "}"
end
local function armorBoxes(editor) -- the checked type and slot boxes, whether they are enabled, and any other box greyed
  local t, on, off = {}, nil, {}
  for k, cb in pairs(editor.checks) do
    if k:find("^[si]%d") then
      if cb.__checked then t[#t + 1] = k end
      if on == nil then on = cb.__enabled elseif on ~= cb.__enabled then on = "mixed" end
    elseif cb.__enabled ~= true then off[#off + 1] = k end
  end
  table.sort(t); table.sort(off)
  return table.concat(t, ","), on, table.concat(off, ",")
end
local function editSearch(i)
  local searchList = find(function(f) return rawget(f, "rows") end)
  searchList.refresh()
  click(searchList.rows[i])
  click(find(function(f) return f.__text == "Edit" and f.__template == "UIPanelButtonTemplate" end))
end

T("editor: Armor type and Slot boxes, labelled by the client, greyed and enabled with Armor; clicks send nothing", function()
  local editor = find(function(f) return rawget(f, "inputs") end)
  local chk = editor.checks
  db.searches = {}
  local ah = 0
  for _, c in ipairs(calls) do if c.name:find("^C_AuctionHouse%.") then ah = ah + 1 end end
  click(find(function(f) return f.__text == "New" and f.__template == "UIPanelButtonTemplate" end))
  local labels = {}
  for _, k in ipairs({ "s1", "s2", "s3", "s4", "s6", "s0", "i1", "i2", "i3", "i16", "i5", "i9", "i10", "i6", "i7", "i8", "i11",
    "i12", "i23" }) do labels[#labels + 1] = chk[k].label.__text end
  eq(table.concat(labels, ","), "Cloth,Leather,Mail,Plate,Shields,Miscellaneous,Head,Neck,Shoulder,Back,Chest,Wrist,Hands,"
    .. "Waist,Legs,Feet,Finger,Trinket,Off-hand", "6 types (client names, English without one) and 13 slots")
  local n = 0
  for k in pairs(chk) do if k:find("^[si]%d") then n = n + 1 end end
  eq(n, 19, "no other type or slot boxes")
  local set, on, off = armorBoxes(editor)
  eq(set, "", "a new search has none checked"); eq(on, false, "greyed out without Armor")
  eq(off, "", "Armor and every other box stay enabled")
  eq(chk.s3.label.__font, "GameFontDisableSmall", "grey label")
  for _, l in ipairs(editor.armorLabels) do eq(l.__font, "GameFontDisableSmall", "grey row label " .. l.__text) end
  eq(#editor.armorLabels, 2, "the Armor type and Slot row labels")
  for k, cb in pairs(chk) do
    local w
    for _, c in ipairs(calls) do if c.self == cb and c.name:find(":SetSize$") then w = c.args[1] end end
    eq(w, k:find("^[si]%d") and 22 or 24, k .. " box size")
  end
  tick(chk.c4, true)
  set, on = armorBoxes(editor)
  eq(on, true, "Armor checked enables them all")
  eq(chk.i23.label.__font, "GameFontHighlightSmall", "white label")
  for _, l in ipairs(editor.armorLabels) do eq(l.__font, "GameFontHighlightSmall", "white row label " .. l.__text) end
  chk.s3.__checked, chk.i7.__checked = true, true -- plain boxes: the client toggles them, no script
  tick(chk.c4, false)
  set, on, off = armorBoxes(editor)
  eq(on, false, "unchecking Armor greys them again"); eq(set, "i7,s3", "and keeps their checks")
  eq(off, "", "but no other box")
  editor.inputs.name.__text = "Off"
  click(find(function(f) return f.__text == "Save" and f.__parent == editor end))
  eq(dump(db.searches[1].classes), dump({ AR(3), AR(nil, 7) }), "kept in the saved search")
  eq(classFilters(db.searches[1].classes), "", "and ignored by the query")
  editSearch(1)
  set, on, off = armorBoxes(editor)
  eq(set, "i7,s3", "reopened with the kept checks"); eq(on, false, "still greyed"); eq(off, "", "the rest enabled")
  editor:Hide()
  local ah2 = 0
  for _, c in ipairs(calls) do if c.name:find("^C_AuctionHouse%.") then ah2 = ah2 + 1 end end
  eq(ah2, ah, "editor clicks make no auction house call")
  db.searches = {}
end)

T("editor round trip: old searches save byte for byte; types and slots open ticked and save the same classes", function()
  local editor = find(function(f) return rawget(f, "inputs") end)
  local save = find(function(f) return f.__text == "Save" and f.__parent == editor end)
  local real = { maxPct = 0.25, suffixes = { "of the Champion", "of the Defender", "of the Knight", "of the Physician" },
    qualities = { 2, 3, 4 }, sound = true, text = "", vendor = true, classes = { 4, 2 }, ilvlMin = 0, minLevel = 45, maxLevel = 0,
    ilvlMax = 0, name = "Plate", rotate = true, uncollected = false, minProfit = 2500 } -- the user's saved search, 2026-11-25
  local armor = search { name = "Mail and plate", classes = { 4, 2, AR(3), AR(4), AR(nil, 5), AR(nil, 7) } }
  local both = search { name = "Both", classes = { 4, AR(3, 7) } }
  local plain = { dump(real), dump(armor) }
  db.searches = { real, armor, both }
  S.sfx = { "of the Champion", "of the Owl" }
  editSearch(1)
  eq(armorBoxes(editor), "", "an old search: no type or slot")
  eq(editor.checks.c4.__checked and editor.checks.c2.__checked, true, "Armor and Weapon")
  click(save)
  eq(dump(db.searches[1]), plain[1], "saved unchanged, byte for byte")
  editSearch(2)
  local set, on = armorBoxes(editor)
  eq(set, "i5,i7,s3,s4", "Mail, Plate, Chest and Legs ticked"); eq(on, "mixed", "enabled with Armor, but slots Mail and Plate lack greyed")
  click(save)
  eq(dump(db.searches[2]), plain[2], "saved unchanged")
  eq(classFilters(db.searches[2].classes), "4:3:5 4:3:20 4:3:7 4:4:5 4:4:20 4:4:7 2:nil:nil", "and its query")
  editSearch(3)
  eq(armorBoxes(editor), "i7,s3", "an entry with both ticks both")
  click(save)
  eq(classFilters(db.searches[3].classes), "4:3:7", "saved as a type and a slot: the same query")
  db.searches = {}
end)

T("editor: greyed or enabled follows the opened search, not the one before", function()
  local editor = find(function(f) return rawget(f, "inputs") end)
  db.searches = { search { name = "Armor", classes = { 4, AR(3) } }, search { name = "Old", classes = { 2, AR(4), AR(nil, 7) } },
    search { name = "Armor only", classes = { 4 } } }
  local on = {}
  for i = 1, 3 do
    editSearch(i)
    local _, e = armorBoxes(editor)
    on[i] = tostring(e)
  end
  editor:Hide()
  eq(table.concat(on, ","), "mixed,false,true", "Armor + Mail (slots Mail lacks greyed), no Armor greyed even with saved ticks, Armor alone all enabled")
  db.searches = {}
end)

T("armor boxes: opening, gating and saving create no frames, font strings or textures", function()
  local editor = find(function(f) return rawget(f, "inputs") end)
  db.searches = { search { name = "M", classes = { 4, AR(3), AR(nil, 7) } } }
  local function created()
    local n = 0
    for _, c in ipairs(calls) do if c.name == "CreateFrame" or c.name:find(":Create") then n = n + 1 end end
    return n
  end
  local n = created()
  editSearch(1)
  tick(editor.checks.c4, false); tick(editor.checks.c4, true)
  editor.checks.s4.__checked = true
  click(find(function(f) return f.__text == "Save" and f.__parent == editor end))
  editSearch(1)
  editor:Hide()
  eq(created(), n, "nothing created")
  db.searches = {}
end)

T("suffix picker: the search's own checked first, then the rest A-Z, fixed while open; count, Clear, save A-Z", function()
  db.searches = { search { name = "P", suffixes = { "of the Owl", "of the Bear" } } } -- Owl never seen in data
  S.sfx = { "of Healing", "of the Bear", "of the Eagle", "of the Monkey" }
  local editor = find(function(f) return rawget(f, "inputs") end)
  local searchList = find(function(f) return rawget(f, "rows") end)
  local save = find(function(f) return f.__text == "Save" and f.__parent == editor end)
  local clear = find(function(f) return f.__text == "Clear" and f.__parent == editor end)
  searchList.refresh()
  click(searchList.rows[1]); click(find(function(f) return f.__text == "Edit" end))
  eq(boxes(editor), "of the Bear+|of the Owl+|of Healing|of the Eagle|of the Monkey", "checked first, an unseen one kept")
  eq(editor.sfxCount.__text, "2 checked", "count")
  eq(editor.sfxNone.__shown, false, "no empty line")
  tick(sfxBox(editor, "of the Eagle"), true)
  tick(sfxBox(editor, "of the Bear"), false)
  eq(boxes(editor), "of the Bear|of the Owl+|of Healing|of the Eagle+|of the Monkey", "the order holds while open")
  eq(editor.sfxCount.__text, "2 checked", "count after two clicks")
  click(save)
  eq(table.concat(db.searches[1].suffixes, "|"), "of the Eagle|of the Owl", "saved A-Z, the unseen one kept")
  click(searchList.rows[1]); click(find(function(f) return f.__text == "Edit" end))
  eq(boxes(editor), "of the Eagle+|of the Owl+|of Healing|of the Bear|of the Monkey", "reopened: now Eagle comes first")
  click(clear)
  eq(boxes(editor), "of the Eagle|of the Owl|of Healing|of the Bear|of the Monkey", "Clear unchecks all, order kept")
  eq(editor.sfxCount.__text, "0 checked", "count after Clear")
  click(save)
  eq(#db.searches[1].suffixes, 0, "none checked = any suffix")
end)

T("suffix picker: 3 x 3 boxes, the wheel scrolls a row with more than 9; empty state; editor at most 600 px", function()
  local editor = find(function(f) return rawget(f, "inputs") end)
  local all = {}
  for i = 1, 20 do all[i] = ("of S%02d"):format(i) end
  S.sfx = all
  db.searches = {}
  click(find(function(f) return f.__text == "New" and f.__template == "UIPanelButtonTemplate" end))
  eq(#editor.boxes, 9, "a pool of 9 (3 rows: the armor type and slot rows took the 4th)")
  local function first() return editor.boxes[1].label.__text end
  eq(boxes(editor), table.concat(all, "|", 1, 9), "rows 1-3")
  local grid = editor.boxes[1].__parent
  grid.__scripts.OnMouseWheel(grid, -1)
  eq(first(), "of S04", "one row down")
  for _ = 1, 5 do grid.__scripts.OnMouseWheel(grid, -1) end
  eq(boxes(editor), table.concat(all, "|", 13, 20), "stops at the last row; the empty box is hidden")
  tick(sfxBox(editor, "of S20"), true)
  for _ = 1, 9 do grid.__scripts.OnMouseWheel(grid, 1) end
  eq(first(), "of S01", "back to the top")
  eq(editor.sfxCount.__text, "1 checked|cff808080 · 20 known|r", "a box scrolled away keeps its check; more than 12 says how many")
  click(find(function(f) return f.__text == "Clear" and f.__parent == editor end))
  eq(editor.sfxCount.__text, "0 checked|cff808080 · 20 known|r", "Clear unchecks a box scrolled out of view too")
  editor.inputs.name.__text = "Wide"
  click(find(function(f) return f.__text == "Save" and f.__parent == editor end))
  eq(#db.searches, 1, "saved"); eq(#db.searches[1].suffixes, 0, "nothing checked after Clear")
  db.searches = {}
  click(find(function(f) return f.__text == "New" and f.__template == "UIPanelButtonTemplate" end))
  grid.__scripts.OnMouseWheel(grid, -1)
  click(find(function(f) return f.__text == "New" and f.__template == "UIPanelButtonTemplate" end))
  eq(first(), "of S01", "a reopened editor starts at the top")
  local hit
  for _, c in ipairs(calls) do if c.self == editor.boxes[5] and c.name:find(":SetHitRectInsets$") then hit = table.concat(c.args, ",") end end
  eq(hit, "0,-140,0,0", "the label toggles its box: the hit area runs over the 140 px label")
  editor.__scripts.OnMouseWheel(editor, -1) -- the dialog itself swallows the wheel elsewhere
  eq(first(), "of S01", "the wheel outside the grid does nothing")
  S.sfx = {}
  click(find(function(f) return f.__text == "New" and f.__template == "UIPanelButtonTemplate" end))
  eq(boxes(editor), "", "no boxes")
  eq(editor.sfxNone.__shown, true, "empty line shown")
  eq(editor.sfxNone.__text, "No suffixes seen yet. Run a Scan, or a search that finds suffix items.", "empty text")
  local h
  for _, c in ipairs(calls) do if c.self == editor and c.name:find(":SetSize$") then h = c.args[2] end end
  assert(h and h <= 600, "editor height " .. tostring(h))
  editor:Hide()
end)

T("suffix picker: a box checked and then scrolled out of view is saved", function()
  local editor = find(function(f) return rawget(f, "inputs") end)
  local all = {}
  for i = 1, 20 do all[i] = ("of S%02d"):format(i) end
  S.sfx = all
  db.searches = {}
  click(find(function(f) return f.__text == "New" and f.__template == "UIPanelButtonTemplate" end))
  local grid = editor.boxes[1].__parent
  for _ = 1, 6 do grid.__scripts.OnMouseWheel(grid, -1) end
  tick(sfxBox(editor, "of S20"), true)
  for _ = 1, 9 do grid.__scripts.OnMouseWheel(grid, 1) end
  eq(editor.boxes[1].label.__text, "of S01", "S20 is out of view")
  editor.inputs.name.__text = "Far"
  click(find(function(f) return f.__text == "Save" and f.__parent == editor end))
  eq(table.concat(db.searches[1].suffixes, "|"), "of S20", "the hidden check is saved")
  db.searches = {}
end)

local function btn(text) return find(function(f) return f.__text == text and f.__template == "UIPanelButtonTemplate" end) end
local function names()
  local t = {}
  for i, s in ipairs(db.searches) do t[i] = s.name end
  return table.concat(t, ",")
end

T("Delete is in the editor: hidden for a new search, confirmed in our own box, removes the edited one", function()
  db.searches = { search { name = "A" }, search { name = "B" }, search { name = "C" } }
  local searchList = find(function(f) return rawget(f, "rows") end)
  local editor = find(function(f) return rawget(f, "inputs") end)
  local del = find(function(f) return f.__text == "Delete" and f.__parent == editor end)
  local yes = find(function(f) return f.__text == "Delete" and f.__parent ~= editor end)
  assert(del and yes, "Delete in the editor and in the confirm box")
  eq(find(function(f) return f.__text == "Delete" and f.__parent ~= editor and f.__parent ~= yes.__parent end), nil,
    "no other Delete button (the panel's one is gone)")
  click(btn("New"))
  eq(del.__shown, false, "no Delete for a new search")
  eq(editor.title.__text, "New saved search", "new title")
  searchList.refresh()
  click(searchList.rows[2])
  eq(searchList.rows[2].__locked, true, "the selected search stays highlighted")
  eq(searchList.rows[1].__locked, false, "others not")
  eq(btn("Edit").__enabled, true, "Edit with a selection")
  searchList.rows[1].__scripts.OnEnter(searchList.rows[1])
  eq(lastCall("GameTooltip:SetText").args[1], "A", "the full search name on hover")
  click(btn("Edit"))
  eq(del.__shown, true, "Delete when editing")
  eq(editor.title.__text, "Edit saved search", "edit title")
  eq(yes.__parent.__strata, "DIALOG", "confirm above the HIGH editor")
  eq(editor.__strata, "HIGH", "editor strata")
  click(del)
  eq(names(), "A,B,C", "not deleted before confirming")
  eq(yes.__parent.__shown, true, "confirm shown")
  eq(yes.__parent.text.__text, 'Delete "B"?', "asks about the edited search")
  click(find(function(f) return f.__text == "Cancel" and f.__parent == yes.__parent end))
  eq(names(), "A,B,C", "cancel keeps it")
  eq(editor.__shown, true, "editor still open")
  click(searchList.rows[3]) -- picking another row meanwhile does not change what Delete removes
  click(del); click(yes)
  eq(names(), "A,C", "the edited search is deleted")
  eq(editor.__shown, false, "editor closed")
  eq(yes.__parent.__shown, false, "confirm closed")
  eq(btn("Edit").__enabled, false, "Edit disabled with nothing selected")
  assert(editor.__scripts.OnMouseWheel and yes.__parent.__scripts.OnMouseWheel, "the dialogs catch the mouse wheel")
end)

T("editing saves in place by identity; a new search goes last", function()
  local searchList = find(function(f) return rawget(f, "rows") end)
  local editor = find(function(f) return rawget(f, "inputs") end)
  local save = find(function(f) return f.__text == "Save" and f.__parent == editor end)
  searchList.refresh()
  click(searchList.rows[2]); click(btn("Edit"))
  eq(editor.inputs.name.__text, "C", "editing C")
  table.insert(db.searches, 1, search { name = "Z" }) -- the list changes while the editor is open
  editor.inputs.name.__text = "C cheap"
  click(save)
  eq(names(), "Z,A,C cheap", "C edited in place")
  click(btn("New"))
  editor.inputs.name.__text = "N"
  click(save)
  eq(names(), "Z,A,C cheap,N", "new goes last")
end)

-- a row entry as Sniper.lua builds it, judged by the stubbed fair value (MARKET) and the real Core.verdict
local function entry(id, price, m, x)
  x = x or {}
  local k = key(id, x.lvl, x.sfx)
  local d = { row = { key = Core.itemKeyString(k), itemKey = k, min = price, qty = x.qty or 1, own = x.own }, id = id, key = tostring(id),
    page = x.page or 1, name = x.name or ("Item " .. id), quality = x.q or 2, search = x.search or search { name = "T" }, isNew = x.isNew,
    uncollected = x.uncollected, slot = x.slot, req = x.req, vendor = x.vendor, left = x.left, sfx = x.sfxName, loading = x.loading }
  MARKET[tostring(id)] = m
  if price > 0 then
    d.f = QF.fair(d.key, id, QF.ctx(), price)
    d.v, d.st = QF.verdict(price, d.f, QF.ruleOf(d.search), nil, x.vendor), d.f.st
    if d.loading then d.v.star, d.v.why, d.v.rank, d.v.sort = nil, "loading", d.f.v and 3 or 4, d.f.v and d.v.pct or price end
    if d.left then d.v.star = nil end
  end
  return d
end
local PLATE = search { name = "Plate", maxPct = 0.7, qualities = { 2, 3, 4 }, suffixes = { "of the Defender" } }
local function snipeTable() return find(function(f) return rawget(f, "rows") and f.rows[1].why end) end

T("rows table: ★/☆ name, badges, meta, Price / Fair value / % of fair / Profit, line 3 with evidence or the reason, tooltip", function()
  setAH(true)
  local st, list = QF.snipe, snipeTable()
  local open = search { name = "Open", maxPct = 0 }
  local d1 = entry(14928, 26969, { v = 69900, wm = 4, wo = 3 }, { lvl = 55, sfx = 14333, slot = "Legs", req = 50, page = 2, isNew = true,
    uncollected = true, name = "Lofty Legguards of the Defender", search = PLATE })
  local d2 = entry(103, 4500, nil, { vendor = 6100, q = 3, name = "Axe" })
  local d3 = entry(105, 30000, { v = 100000, ev = "Thin", wm = 4 }, { name = "Thin Belt" })
  local d4 = entry(101, 90000, 100000, { name = "Dear Belt" })
  local d5 = entry(107, 55000, 60000, { search = open, name = "Small Belt", qty = 3, lvl = 20 })
  local d6 = entry(108, 59000, 60000, { search = open, name = "Loss Belt" })
  local d7 = entry(109, 120000, 100000, { name = "High Belt" })
  local d8 = entry(106, 5000, nil, { name = "Plain Belt" })
  st.current, st.page, st.full, st.rows, st.left = PLATE, 2, false, { d1, d2, d3, d4, d5, d6, d7, d8 }, {}
  st.n.deals, st.opened = 2, d1
  QF.onDeals[1]()
  local r = list.rows
  eq(r[1].name.__text, "|A:auctionhouse-icon-favorite:12:12|a |cff1eff00Lofty Legguards of the Defender|r", "★ before the quality name")
  eq(r[1].icon.__tex, 1000 + 14928, "icon from GetItemIconByID"); eq(r[1].border.__vc[2], 1, "border tinted by quality")
  eq(r[1].tags.__text, " |cffffd100NEW|r |cffd9a8ffUNCOLLECTED|r |cff808080page 2|r", "NEW, UNCOLLECTED, and the newest page's rows")
  eq(r[1].meta.__text, "ilvl 55")
  eq(r[1].cells[2].__text, "26969c"); eq(r[1].cells[3].__text, "69900c"); eq(r[1].cells[4].__text, "39%")
  eq(r[1].cells[5].__text, "|cff1eff00+" .. (66405 - 100 - 26969) .. "c|r", "profit, signed and green")
  eq(r[1].why.__text, "Legs · Req. 50 · Some evidence: 4 similar items, 3 listings", "line 3: slot, level, evidence")
  eq(r[1].__locked, true, "the opened row stays highlighted"); eq(r[2].__locked, false)
  eq(r[2].name.__text, "|A:auctionhouse-icon-favorite:12:12|a |cff0070ddAxe|r"); eq(r[2].tags.__text, " |cff1eff00VENDOR|r")
  eq(r[2].cells[3].__text, "|cff808080-|r", "no fair value"); eq(r[2].cells[4].__text, ""); eq(r[2].cells[5].__text, "|cff1eff00+1600c|r")
  eq(r[2].why.__text, "Vendor flip: sells to a vendor for 6100c")
  eq(r[3].name.__text, "|A:auctionhouse-icon-favorite-off:12:12|a |cff1eff00Thin Belt|r", "☆")
  eq(r[3].why.__text, "Thin evidence (4 similar items): |A:auctionhouse-icon-favorite-off:12:12|a only")
  eq(r[4].name.__text, "|cff1eff00Dear Belt|r", "no star"); eq(r[4].cells[4].__text, "90%")
  eq(r[4].why.__text, "90% of fair: over your 60% limit"); eq(r[4].cells[5].__text, "|cff1eff00+4900c|r", "a non-deal's profit")
  eq(r[5].meta.__text, "ilvl 20 ×3", "and the quantity"); eq(r[5].why.__text, "Profit 1900c is under your 10000c minimum")
  eq(r[6].why.__text, "Profit -2100c is under your 10000c minimum"); eq(r[6].cells[5].__text, "|cffff4a3a-2100c|r", "a loss red")
  eq(r[7].why.__text, "Above fair value"); eq(r[7].cells[4].__text, "120%")
  eq(r[8].why.__text, "No price: no similar items, no history", "Data.lua's reason"); eq(r[8].cells[5].__text, "")
  eq(list.note.__shown, false, "★ deals listed: no message")
  r[1].__scripts.OnEnter(r[1])
  eq(table.concat(lastCall("GameTooltip:SetItemKey").args, ","), "14928,55,14333", "the row's ItemKey")
  eq(st.tip.r, r[1]); eq(st.tip.d, d1, "the tooltip processor reads this row's price and rule")
  eq(calls[#calls].name, "GameTooltip:Show", "shown")
  r[1].__scripts.OnLeave(r[1]); eq(calls[#calls].name, "GameTooltip:Hide")
  -- left out, and a row whose name still loads
  local function L(id, reason, x) x = x or {}; x.left = reason; return entry(id, x.price or 1000, 100000, x) end
  st.left = { L(301, "nobuy", { price = 0 }), L(302, "own"), L(303, "suffix", { sfxName = "of the Bear" }), L(304, "suffix"),
    L(305, "nosuffix"), L(306, "ilvl", { lvl = 40, search = search { name = "I", ilvlMin = 50 } }), L(307, "commodity") }
  st.rows = { entry(207, 1000, 100000, { loading = true }) }
  st.n.match = 1
  QF.onDeals[1]()
  eq(r[1].why.__text, "Loading name...", "listed, never starred, until its name or suffix id is known")
  eq(r[1].name.__text, "|cff1eff00Item 207|r")
  local left = find(function(f) return f.__text == "Show left-out (7)" end)
  assert(left and left.__shown, "Show left-out (7)")
  local sent = requests()
  click(left)
  eq(st.showLeft, true); eq(left.__text, "Show matches (1)")
  local why = {}
  for i = 1, 7 do why[i] = r[i].why.__text end
  eq(table.concat(why, "|"), "No buyout price|Your own listing|Other suffix: of the Bear|Other suffix|No suffix|"
    .. "Item level 40 is outside 50-any|Stackable: buy it in Blizzard's Auction House", "every left-out reason")
  eq(r[2].name.__text, "|cff1eff00Item 302|r", "left-out rows show no star")
  click(left)
  eq(st.showLeft, false); eq(r[1].why.__text, "Loading name...", "back to the matches")
  eq(requests(), sent, "Show left-out / Show matches send nothing")
  st.rows, st.left = {}, {}
  QF.onDeals[1]()
  eq(left.__shown, false, "hidden with nothing left out")
  st.showLeft = true; QF.onDeals[1]()
  eq(left.__shown, true, "while showing left-out it stays, even with none left: the matches are one click away")
  eq(left.__text, "Show matches (1)")
  st.showLeft = false; QF.onDeals[1]()
  local many = {}
  for i = 1, 13 do many[i] = i % 2 == 0 and d2 or d4 end
  st.rows = many
  QF.onDeals[1]()
  list.__scripts.OnMouseWheel(list, -1)
  eq(r[1].index, 2, "wheel down scrolls one row"); eq(r[1].name.__text, "|A:auctionhouse-icon-favorite:12:12|a |cff0070ddAxe|r")
  for _ = 1, 9 do list.__scripts.OnMouseWheel(list, -1) end
  eq(r[1].index, 6, "stops at the last row (8 rows of 38 px)")
  local before = count("QF.fair")
  QF.onDeals[1]()
  eq(count("QF.fair"), before, "drawing judges nothing")
  st.rows, st.current, st.page, st.full, st.opened, st.tip = {}, nil, 0, nil, nil, nil
  st.n.deals = 0
end)

T("TRAP: red in the row badges from the ledger or the sell-through; judging keeps the stats and the itemID's h key", function()
  setAH(true)
  db.searches = { search { name = "T" } }
  MARKET["105"], MARKET["106"] = 100000, 100000
  S.stats = { ["105"] = { obs = 5, str = 0.19 }, ["106"] = { obs = 4, str = 0.1 } } -- 5 observations: a trap; 4: too few
  S.keyInfo[105] = { itemName = "Sinker", quality = 2 }
  S.keyInfo[106] = { itemName = "Floater", quality = 2 }
  S.browse = { browseRow(105, 20000, { lvl = 20 }), browseRow(106, 30000) }
  G.QuickFlips_Next()
  browse()
  local d1, d2 = QF.snipe.rows[1], QF.snipe.rows[2]
  eq(d1.name, "Sinker", "best first")
  eq(d1.st, S.stats["105"], "the stats behind the fair value are kept")
  eq(d1.key, "105", "the itemID's h key, for the Market tab"); eq(d2.key, "106")
  local r = snipeTable().rows
  eq(r[1].tags.__text, " |cffff4a3aTRAP|r |cffffd100NEW|r", "sell-through 19% over 5: TRAP, red, first")
  eq(r[2].tags.__text, " |cffffd100NEW|r", "4 observations are too few")
  S.byName = { Floater = { item = { n = 2, medianROI = -0.01 } } }
  QF.onDeals[1]()
  eq(r[2].tags.__text, " |cffff4a3aTRAP|r |cffffd100NEW|r", "median ROI below 0 over 2 flips")
  S.byName = { Floater = { item = { n = 1, medianROI = -0.5 } } }
  QF.onDeals[1]()
  eq(r[2].tags.__text, " |cffffd100NEW|r", "one flip is not enough")
  S.byName, S.stats = nil, nil
  -- right-click: the Market tab for that row, nothing sent; a left click still opens it
  eq(table.concat(r[1].__clicks or {}, ","), "LeftButtonUp,RightButtonUp", "rows take right-clicks")
  local shown
  QF.showMarket = rec("QF.showMarket", function(x) shown = x end)
  local before = count("C_AuctionHouse.SendSearchQuery")
  r[1].__scripts.OnClick(r[1], "RightButton", false)
  eq(shown, d1, "right-click shows this row on the Market tab")
  eq(count("C_AuctionHouse.SendSearchQuery"), before, "and sends nothing")
  click(r[1])
  eq(count("C_AuctionHouse.SendSearchQuery"), before + 1, "a left click is still one item search")
  eq(count("QF.showMarket"), 1, "and does not open the Market tab")
  QF.showMarket = nil
end)

local function fsAt(y) -- the Snipe page's lines over the table: funnel A (-58), B (-72), the more-pages line (-92)
  return find(function(f) local p = f.__points and f.__points[1]; return f.__type == "FontString" and p and p[1] == "TOPLEFT" and p[2] == 160 and p[3] == y end)
end
local function counts(t)
  local n = { found = 0, match = 0, priced = 0, deals = 0, thin = 0, left = { suffix = 0, nosuffix = 0, own = 0, ilvl = 0, commodity = 0, nobuy = 0 } }
  for k, v in pairs(t or {}) do if type(v) == "table" then for r, x in pairs(v) do n.left[r] = x end else n[k] = v end end
  return n
end
local HOLLOW = "|A:auctionhouse-icon-favorite-off:12:12|a"

T("saved-search meta, the funnel, the more-pages line, Load more, status line, Next label and key hint", function()
  db.searches = { search { name = "A" }, search { name = "B", rotate = false }, search { name = "C" } }
  local st, refresh = QF.snipe, QF.onDeals[1]
  st.current, st.i, st.status, st.page, st.full, st.owned, st.replaced, st.at = db.searches[3], 2, "done", 1, true, true, nil, S.time - 75
  st.n = counts({ found = 1183, match = 63, priced = 59, deals = 3, thin = 1 })
  local searchList = find(function(f) return rawget(f, "rows") end)
  local status = find(function(f) local p = f.__points and f.__points[1]; return f.__type == "FontString" and p and p[1] == "BOTTOMLEFT" and p[3] == 58 end)
  local nextBtn = find(function(f) return f.__scripts.OnClick == G.QuickFlips_Next end)
  local load = find(function(f) return f.__text == "Load more" end)
  local A, B, more = fsAt(-58), fsAt(-72), fsAt(-92)
  S.bindKey = "F5"
  refresh()
  eq(searchList.rows[1].meta.__text, "", "nothing for another search"); eq(searchList.rows[2].meta.__text, "off", "off when not in rotation")
  eq(searchList.rows[3].meta.__text, "3 deals", "the current search's deal count")
  assert(find(function(f) return f.__text == "Faction AH · 5% cut" end), "house and cut in the header")
  eq(A.__text, "1,183 found (all pages) > 63 match your filters", "funnel A, one complete page")
  eq(B.__text, "> 59 have a fair value > 3 deals +1 " .. HOLLOW .. " thin", "funnel B")
  eq(more.__text, "|cff808080All listings loaded|r"); eq(load.__shown, false, "no Load more when complete")
  eq(status.__text, "C · all listings loaded · 1 min ago")
  eq(nextBtn.__text, "Next search · A (F5)", "the next rotating search, and the key")
  eq(find(function(f) return f.__text == "Set a key in Key Bindings > QuickFlips" end), nil, "no hint with a key")
  st.page, st.full, st.at = 3, false, S.time - 12
  refresh()
  eq(A.__text, "1,183+ found (cheapest first, page 3) > 63 match your filters", "more on the server")
  eq(more.__text, "|cffe8b45aMore C listings on the server: press F5 for page 4|r"); eq(more.__w, 304, "beside Load more")
  eq(load.__shown, true); eq(load.__enabled, true)
  eq(status.__text, "C · page 3 loaded · 12 s ago"); eq(nextBtn.__text, "Next page · C page 4 (F5)")
  st.waiting, st.status = "more", "more"; refresh()
  eq(load.__enabled, false, "a page on its way"); eq(status.__text, "loading page 4...")
  st.status = "wait"; refresh(); eq(status.__text, "loading page 4...")
  st.waiting, st.status = nil, "query"; refresh(); eq(status.__text, "searching C...")
  st.status = "busy"; refresh(); eq(status.__text, "busy, press again")
  st.status, st.owned, st.replaced = "replaced", false, true; refresh()
  eq(more.__text, "|cffe8b45aResults were replaced by another search: F5 runs C again|r"); eq(more.__w, 390); eq(load.__shown, false)
  eq(nextBtn.__text, "Search again · C (F5)"); eq(status.__text, "results replaced by another search")
  st.replaced, st.status = "closed", "done"; refresh()
  eq(more.__text, "|cffe8b45aThe Auction House was closed: F5 runs C again|r"); eq(nextBtn.__text, "Search again · C (F5)")
  st.replaced, st.full = nil, true; refresh()
  eq(A.__text, "1,183 found (all 3 pages) > 63 match your filters"); eq(more.__text, "|cff808080All 3 pages loaded|r")
  eq(status.__text, "C · all 3 pages loaded · 12 s ago")
  st.n.thin, st.n.deals = 0, 1; refresh(); eq(B.__text, "> 59 have a fair value > 1 deal", "no thin part at 0")
  S.bindKey = nil
  st.owned, st.full = true, false; refresh()
  eq(nextBtn.__text, "Next page · C page 4", "no key")
  eq(more.__text, "|cffe8b45aMore C listings on the server: press Next for page 4|r")
  assert(find(function(f) return f.__text == "Set a key in Key Bindings > QuickFlips" end), "hint without a key")
  st.page, st.current, st.owned = 0, nil, false; refresh()
  eq(A.__text, ""); eq(B.__text, "", "both lines empty before a search's first page"); eq(more.__text, "")
  eq(status.__text, "No search yet"); eq(nextBtn.__text, "Next search · A")
  local before = count("C_AuctionHouse.SendBrowseQuery")
  click(nextBtn)
  eq(count("C_AuctionHouse.SendBrowseQuery"), before + 1, "Next runs one query")
  eq(searchList.rows[1].__locked, true, "and the search list selects that search")
  st.n, st.status = counts(), nil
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
  local st, note = QF.snipe, snipeTable().note
  st.i, st.replaced = 0, nil
  local A, B, more = fsAt(-58), fsAt(-72), fsAt(-92)
  local leftBtn = find(function(f) return f.__type == "Button" and (f.__text or ""):find("^Show left%-out") end)
  MARKET["420"] = 100000
  S.browse = { browseRow(420, 95000), browseRow(421, 0) } -- priced but no deal, and one without a buyout
  G.QuickFlips_Next(); browse()
  eq(A.__text, "2 found (all pages) > 1 match your filters", "N1's funnel")
  assert(note.__shown and note.__text:find("^No "), "N1's message D: " .. tostring(note.__text))
  eq(leftBtn.__shown, true)
  local function empty(label)
    eq(A.__text .. B.__text .. more.__text, "", label .. ": no funnel or more-pages line")
    eq(note.__shown, false, label .. ": no state message"); eq(rowIDs() .. leftIDs(), "", label .. ": no rows")
    eq(leftBtn.__shown, false, label .. ": no Show left-out"); eq(st.page, 0); eq(st.n.found, 0)
  end
  local status = find(function(f) local p = f.__points and f.__points[1]; return f.__type == "FontString" and p and p[1] == "BOTTOMLEFT" and p[3] == 58 end)
  local nextBtn = find(function(f) return f.__scripts.OnClick == G.QuickFlips_Next end)
  G.QuickFlips_Next()
  eq(st.current.name, "N2"); eq(st.waiting, "browse")
  empty("N2 sent")
  eq(nextBtn.__text, "Next search · N1", "not Snipe's browse yet: no next page"); eq(status.__text, "searching N2...")
  fire("AUCTION_HOUSE_BROWSE_FAILURE")
  eq(st.status, "busy"); empty("N2 failed")
  -- the AH closes while N1's page 1 is on its way: the next press runs N1 again, and the status says no results came
  G.QuickFlips_Next()
  eq(st.current.name, "N1"); eq(st.waiting, "browse")
  setAH(false); setAH(true)
  QF.onDeals[1]()
  eq(st.replaced, "closed"); eq(A.__text .. B.__text, "", "no funnel"); eq(note.__shown, false, "no message"); eq(rowIDs() .. leftIDs(), "")
  eq(more.__text, "|cffe8b45aThe Auction House was closed: Next runs N1 again|r"); eq(nextBtn.__text, "Search again · N1")
  eq(status.__text, "N1 · no results yet")
  local q, m = count("C_AuctionHouse.SendBrowseQuery"), count("C_AuctionHouse.RequestMoreBrowseResults")
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.SendBrowseQuery"), q + 1, "one query: N1 again"); eq(count("C_AuctionHouse.RequestMoreBrowseResults"), m)
  eq(st.current.name, "N1"); eq(st.status, "again"); eq(st.replaced, nil)
  MARKET["420"] = nil
end)

T("ownership: a foreign browse is not judged and hides Load more; the next press runs the search again; ADDED ignored; AH close", function()
  setAH(true)
  db.searches = { search { name = "Own", classes = { 4 } } }
  local st = QF.snipe
  st.i, st.replaced = 0, nil
  S.items[500] = { class = 2 } -- a weapon, from someone else's browse
  local load = find(function(f) return f.__text == "Load more" end)
  local more = fsAt(-92)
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
  eq(more.__text, "|cffe8b45aResults were replaced by another search: Next runs Own again|r")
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
  eq(more.__text, "|cffe8b45aThe Auction House was closed: Next runs Own again|r")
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
  local st, refresh, note = QF.snipe, QF.onDeals[1], snipeTable().note
  local function text() return note.__shown and note.__text or nil end
  db.searches = { search { name = "Plate" } }
  st.current, st.page, st.owned, st.replaced, st.rows, st.left, st.n, st.showLeft = nil, 0, false, nil, {}, {}, counts(), false
  S.bindKey = "F"; refresh()
  eq(text(), "Press F or click Next to search Plate.", "before any search")
  S.bindKey = nil; refresh(); eq(text(), "Click Next to search Plate.")
  db.searches = { search { name = "Off", rotate = false } }; refresh()
  eq(text(), "Make a saved search with New, then press Next.")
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
  st.current.suffixes, st.full = {}, false
  st.n = counts({ found = 2, left = { commodity = 1, nobuy = 1 } }); refresh()
  eq(text(), "None of the first 2 cheapest match your filters: 1 is stackable, 1 has no buyout.", "B without a suffix filter")
  st.n, st.noScan = counts({ found = 3, match = 3 }), true; refresh()
  eq(text(), "QuickFlips prices items from a full scan of the Auction House, and you haven't scanned yet. Scan now: about a minute, "
    .. "once every 15 minutes.", "C")
  st.noScan = false; refresh()
  eq(text(), "No " .. "|A:auctionhouse-icon-favorite:12:12|a" .. " deals right now: none of these 3 listings has a fair value yet.",
    "D, nothing priced")
  local s70 = search { name = "Plate", maxPct = 0.7 }
  local close = entry(10168, 34400, 40000, { name = "Templar Crown of the Defender", search = s70 }) -- 86%
  local thin = entry(14962, 35000, { v = 70000, ev = "Thin", wm = 4 }, { name = "High Chief's Legguards of the Defender", search = s70 })
  -- a second ☆ (less profit) and a second near miss (95%) after them: the message names the first ☆ and the lowest %
  local thin2 = entry(14964, 36000, { v = 70000, ev = "Thin", wm = 4 }, { name = "Second Thin", search = s70 })
  local far = entry(10170, 38000, 40000, { name = "Far Helm", search = s70 })
  st.current, st.rows = s70, { thin, thin2, close, far }
  for i = 2, 4 do assert(Core.rowOrder(st.rows[i - 1], st.rows[i]), "rows in table order") end
  st.n = counts({ found = 4, match = 4, priced = 4, thin = 2 }); refresh()
  eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. Closest: Templar Crown of the Defender at 86% of fair value "
    .. "(your limit is 70%). High Chief's Legguards of the Defender is a " .. HOLLOW .. " thin deal at 50%: only 4 similar items back "
    .. "its fair value. This is page 1 of the cheapest: press F for page 2.", "D: closest, thin, more pages")
  for _, gone in ipairs({ true, "closed" }) do
    st.owned, st.replaced = false, gone; refresh()
    eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. Closest: Templar Crown of the Defender at 86% of fair value "
      .. "(your limit is 70%). High Chief's Legguards of the Defender is a " .. HOLLOW .. " thin deal at 50%: only 4 similar items back "
      .. "its fair value.", "D, more pages, replaced " .. tostring(gone) .. ": no page hint")
  end
  st.owned, st.replaced = true, nil
  local sale = entry(14963, 20000, { v = 50000, ev = "Thin", wm = 0, ns = 1 }, { name = "Sold Cap", search = s70 })
  st.rows, st.full = { sale }, true
  st.n = counts({ found = 1, match = 1, priced = 1, thin = 1 }); refresh()
  eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. Sold Cap is a " .. HOLLOW .. " thin deal at 40%: only 1 sale "
    .. "backs its fair value.", "one sale backs")
  local low = entry(10169, 59000, 60000, { name = "Thin Margin", search = search { name = "Open", maxPct = 0 } })
  st.rows = { low }
  st.n = counts({ found = 1, match = 1, priced = 1 }); refresh()
  eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. Closest: Thin Margin at 98% of fair value (profit -2100c, "
    .. "your minimum is 10000c).", "the closest under its minimum profit")
  st.rows = { entry(10171, 50000, 40000, { name = "Over Helm", search = s70 }) }; refresh()
  eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. Closest: Over Helm at 125% of fair value (above fair value).",
    "the closest above its fair value")
  st.rows = { entry(10172, 20000, 40000, { name = "Item 10172", search = s70, loading = true }) }; refresh()
  eq(text(), "No |A:auctionhouse-icon-favorite:12:12|a deals right now. Closest: Item 10172 at 50% of fair value (name still loading).",
    "the closest still loading its name")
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
  local st, note = QF.snipe, snipeTable().note
  st.i, st.replaced = 0, nil
  S.noScan, S.browse = true, { browseRow(440, 5000) }
  G.QuickFlips_Next(); browse()
  eq(st.noScan, true, "copied from the batch's ctx")
  eq(note.__shown and note.__text, "QuickFlips prices items from a full scan of the Auction House, and you haven't scanned yet. "
    .. "Scan now: about a minute, once every 15 minutes.", "C")
  eq(snipeTable().rows[1].why.__text, "No price · no scan yet")
  S.noScan = nil
  G.QuickFlips_Next(); browse()
  eq(st.noScan, nil)
  eq(note.__text, "No |A:auctionhouse-icon-favorite:12:12|a deals right now: none of these 1 listings has a fair value yet.", "D now")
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
  eq(snipeTable().rows[2].why.__text, "Loading name...")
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
  S.browse = { browseRow(107, 1000, { lvl = 33, sfx = 5 }) }
  MARKET["107"] = 100000
  G.QuickFlips_Next()
  browse()
  local a = lastCall("QF.fair").args
  eq(a[1], "107", "the plain itemID h key, every suffix pooled"); eq(a[2], 107); eq(a[4], 1000, "the row's price")
  eq(a[5].ilvl, 33, "facts with the ItemKey's item level"); eq(a[5].q, 3, "and its quality")
  local f = lastCall("QF.factsFor").args
  eq(f[1], 107); eq(f[2], S.browse[1].itemKey); eq(f[3], 3)
  eq(lastCall("QF.verdict").args[5], 10, "the vendor price for flips and deposits")
  eq(QF.snipe.rows[1].slot, "Waist", "the slot name from the facts' inventory type")
  S.items[107] = nil
end)

T("editor greying: Plate greys the slots it can't have, unchecked so Save drops them; Cloth enables Back; Armor off keeps ticks", function()
  local editor = find(function(f) return rawget(f, "inputs") end)
  local chk = editor.checks
  local plate = search { name = "Plate", classes = { 4, AR(4) } }
  for _, i in ipairs({ 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12, 23 }) do plate.classes[#plate.classes + 1] = AR(nil, i) end
  db.searches = { plate }
  local sent = requests()
  editSearch(1)
  local function state(k) return (chk[k].__checked and "x" or "-") .. (chk[k].__enabled and "" or "g") end
  local t = {}
  for _, k in ipairs({ "i1", "i2", "i3", "i16", "i5", "i9", "i10", "i6", "i7", "i8", "i11", "i12", "i23" }) do t[#t + 1] = state(k) end
  eq(table.concat(t, " "), "x -g x -g x x x x x x -g -g -g", "Neck, Back, Finger, Trinket and Off-hand greyed and unchecked")
  eq(chk.i2.label.__font, "GameFontDisableSmall", "a grey label")
  tick(chk.s1, true)
  eq(state("i16"), "-", "Cloth can have Back: enabled again, still unchecked"); eq(state("i2"), "-g", "neither can have Neck")
  tick(chk.s1, false)
  eq(state("i16"), "-g")
  click(find(function(f) return f.__text == "Save" and f.__parent == editor end))
  eq(dump(db.searches[1].classes), dump({ 4, AR(4), AR(nil, 1), AR(nil, 3), AR(nil, 5), AR(nil, 9), AR(nil, 10), AR(nil, 6), AR(nil, 7),
    AR(nil, 8) }), "saved without them")
  eq(classFilters(db.searches[1].classes), "4:4:nil", "the same one filter as before")
  editSearch(1)
  tick(chk.c4, false)
  eq(state("i7") .. " " .. state("s4") .. " " .. state("i2"), "xg xg -g", "Armor off greys everything and keeps the ticks")
  editor:Hide()
  eq(requests(), sent, "editor clicks send nothing")
  assert(find(function(f) return f.__text == "Max % of fair" end), "the Max % of fair label")
  db.searches = {}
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
  local editor = find(function(f) return rawget(f, "inputs") end) -- the suffix picker: open, scroll, check, Clear
  S.sfx = {}
  for i = 1, 30 do S.sfx[i] = "of X" .. i end
  local newBtn = find(function(f) return f.__text == "New" and f.__template == "UIPanelButtonTemplate" end)
  click(newBtn)
  local grid = editor.boxes[1].__parent
  grid.__scripts.OnMouseWheel(grid, -1)
  tick(editor.boxes[1], true)
  click(find(function(f) return f.__text == "Clear" end))
  click(newBtn)
  editor:Hide()
  eq(created(), n, "nothing created by the picker")
end)

T("logo: 16 px left of the panel title, and left of the toggle button's centred text", function()
  local ICON = "Interface\\AddOns\\QuickFlips\\Media\\Icon"
  local title = find(function(f) return f.__type == "FontString" and f.__parent == QF.panel and f.__text == "QuickFlips" end)
  local logo = find(function(f) return f.__tex == ICON and f.__parent == QF.panel end)
  assert(logo, "logo on the panel")
  local p = logo.__points[1]
  eq(p[1] .. "," .. tostring(p[2] == title) .. "," .. p[3] .. "," .. p[4], "RIGHT,true,LEFT,-4", "just left of the title text")
  local toggle = find(function(f) return f.__text == "QuickFlips" and f.__parent == G.UIParent end)
  local icon = find(function(f) return f.__tex == ICON and f.__parent == toggle end)
  assert(icon, "logo on the toggle button")
  eq(icon.__points[1][1] .. "," .. icon.__points[1][2], "LEFT,6", "inside its left edge")
  local function size(f) local c; for _, x in ipairs(calls) do if x.self == f and x.name:find(":SetSize$") then c = x end end; return c.args end
  eq(size(logo)[1], 16, "16 px"); eq(size(icon)[1], 16, "16 px")
  eq(size(toggle)[1], 116, "the button is wide enough that its centred text clears the icon")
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
    assert(not c.name:find("^AuctionHouseFrame:"), "called " .. c.name)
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
  for nsName in pairs(API) do -- no wrapper can run code before PlaceBid (or any other C_ call)
    for k, fn in pairs(G[nsName]) do eq(fn, API_FNS[nsName .. "." .. k], nsName .. "." .. k .. " is the original") end
  end
end)

print(("glue_sniper_ui_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
