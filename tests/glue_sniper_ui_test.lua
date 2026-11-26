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

local MARKET = {} -- market key -> value
local ahCallbacks = {}
local db = { v = 1, lastScan = 0, house = "auto",
  opt = { cut = { F = 0.05, G = 0.15 }, k = { 0.05, 0.20, 0.60 }, goblinDepositMult = 5, keepDays = 30, minDays = 3,
    defaultMaxPct = 0.6, defaultMinProfit = 10000, sound = true, dailyCap = 0, itemCap = 0, tiedCap = 0, dealChat = 1 },
  h = { F = {}, G = {} }, sold = { F = {}, G = {} }, keymap = {}, log = {}, searches = {} }
local QF = { db = db, ahOpen = false }
ns.QF = QF
local STUBS = {
  onAH = function(fn) ahCallbacks[#ahCallbacks + 1] = fn end,
  keyFromLink = function(link) return Core.keyFromLink(link) end,
  house = function() return "F" end,
  cut = function() return 0.05 end,
  scanState = function() return { running = false, nextIn = 0 } end,
  startScan = function() end,
  dealFor = function(price, key, itemID, vendor)
    local m = MARKET[key] or MARKET[tostring(itemID)]
    if not m and not (vendor and vendor > price) then return nil end
    local d = Core.deal(price, { market = m or 0, cut = 0.05, deposit = 100, samples = 5, vendor = vendor, copperOK = true })
    return d, m, m and "M", S.stats and S.stats[key] -- the Core.stats behind the market value
  end,
  learnSuffix = function() end,
  ctx = function() return { house = "F", today = 1, copperOK = true } end,
  marketKeyFor = function(x) -- Data.lua's, for a row or an ItemKey: the keymap, else the itemID here
    local k = x.itemKey or x
    return db.keymap[Core.itemKeyString(k)] or tostring(k.itemID)
  end,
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
local function key(id, lvl) return { itemID = id, itemLevel = lvl or 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
local function browseRow(id, min, extra)
  local r = { itemKey = key(id, extra and extra.lvl), minPrice = min, totalQuantity = 1, containsOwnerItem = extra and extra.own or false }
  return r
end
local function dealIDs()
  local t = {}
  for i, d in ipairs(QF.snipe.deals) do t[i] = d.row.itemKey.itemID end
  return table.concat(t, ",")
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

T("browse results produce deals sorted by score; NEW only on the first pass", function()
  db.searches = { search { name = "D" } }
  MARKET["100"], MARKET["101"], MARKET["102"] = 100000, 100000, 100000
  db.keymap["104:0:0:0"] = "104:b12755"
  MARKET["104:b12755"] = 200000
  S.items[103] = { name = "Junk", vendor = 5000 }
  S.keyInfo[100] = { itemName = "Pants of the Monkey", quality = 2, isEquipment = true }
  S.browse = { browseRow(100, 20000), browseRow(101, 90000), browseRow(102, 1000, { own = true }),
    browseRow(103, 3000), browseRow(104, 50000) }
  QF.snipe.waiting = nil
  browse()
  eq(#QF.snipe.deals, 0, "results we did not ask for are ignored")
  local sounds = count("PlaySound")
  G.QuickFlips_Next()
  browse()
  eq(QF.snipe.waiting, nil, "waiting cleared")
  eq(dealIDs(), "104,100,103", "hits by score: keymap market, market, vendor flip; too dear and own skipped")
  for _, d in ipairs(QF.snipe.deals) do eq(d.isNew, true, "first pass is new") end
  eq(QF.snipe.deals[2].name, "Pants of the Monkey", "name from item key info")
  eq(QF.snipe.deals[2].source, "M", "source")
  eq(QF.snipe.deals[3].deal.vendorFlip, true, "vendor flip")
  eq(count("PlaySound"), sounds + 1, "sound on new deals")
  eq(lastCall("PlaySound").args[1], 8959, "raid warning")
  G.QuickFlips_Next()
  browse()
  eq(dealIDs(), "104,100,103", "same deals on the second pass")
  for _, d in ipairs(QF.snipe.deals) do eq(d.isNew, false, "unchanged second pass is not new") end
  eq(count("PlaySound"), sounds + 1, "no sound without new deals")
end)

T("browse filters: item level, suffix, vendor flag", function()
  db.searches = { search { name = "E", ilvlMin = 50, suffixes = { "of the Monkey" }, vendor = false } }
  for id = 200, 204 do MARKET[tostring(id)] = 100000 end
  MARKET["204"] = nil
  S.items[204] = { name = "Vendor thing", vendor = 9000 }
  S.keyInfo[201] = { itemName = "Pants of the Bear", quality = 2 }
  S.keyInfo[202] = { itemName = "Pants of the Monkey", quality = 2 }
  MARKET["205"] = 100000
  S.keyInfo[205] = { itemName = "Potion of the Monkey", quality = 2, isCommodity = true }
  S.browse = { browseRow(200, 1000, { lvl = 40 }), browseRow(201, 1000, { lvl = 60 }), browseRow(202, 1000, { lvl = 60 }),
    browseRow(203, 1000, { lvl = 60 }), browseRow(204, 1000, { lvl = 60 }), browseRow(205, 1000, { lvl = 60 }) }
  G.QuickFlips_Next()
  browse()
  local ids = {}
  for _, d in ipairs(QF.snipe.deals) do ids[#ids + 1] = d.row.itemKey.itemID end
  table.sort(ids)
  eq(table.concat(ids, ","), "202,203", "ilvl < 50, wrong suffix, vendor flip with vendor=false and commodity are dropped")
end)

T("browse rows learn suffixes only when itemSuffix > 0 and the name is known; no extra API call", function()
  db.searches = { search { name = "L", suffixes = { "of the Monkey" } } }
  S.keyInfo[210] = { itemName = "Pants of the Bear", quality = 2 }   -- a suffix variant, filtered out by the search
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
  eq(c[1], "Pants of the Bear", "the row's name"); eq(c[2], nil, "no base"); eq(c[3], true, "a known variant")
  eq(count("C_AuctionHouse.GetItemKeyInfo"), infos + 3, "the one key-info read per row judging already does")
end)

T("a big browse batch is judged in 5 ms slices after the event frame; a new press or AH close cancels it", function()
  setAH(true)
  S.ready, S.tick = true, 1 -- each clock read costs 1 ms, so one slice judges 5 rows
  db.searches = { search { name = "J" }, search { name = "K" } }
  QF.snipe.i = 0
  S.browse = {}
  for id = 300, 311 do MARKET[tostring(id)] = 100000; S.browse[#S.browse + 1] = browseRow(id, 1000) end
  local function updater() return find(function(x) return x.__scripts.OnUpdate ~= nil end) end
  G.QuickFlips_Next() -- J
  local judged = count("QF.dealFor")
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  eq(count("QF.dealFor"), judged, "the event frame judges nothing")
  local f = updater()
  assert(f, "judging runs on OnUpdate")
  eq(QF.snipe.status, "query", "still searching")
  f.__scripts.OnUpdate(f, 0.016)
  eq(count("QF.dealFor"), judged + 5, "one 5 ms slice")
  f.__scripts.OnUpdate(f, 0.016)
  eq(QF.snipe.status, "query", "second slice")
  f.__scripts.OnUpdate(f, 0.016)
  eq(QF.snipe.status, "done", "third slice finishes")
  eq(#QF.snipe.deals, 12, "every row judged once")
  eq(count("QF.dealFor"), judged + 12, "no row judged twice")
  eq(updater(), nil, "OnUpdate cleared when done")
  G.QuickFlips_Next() -- K, judged in part
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  updater().__scripts.OnUpdate(updater(), 0.016)
  assert(updater(), "K mid-batch")
  G.QuickFlips_Next() -- J again
  eq(updater(), nil, "a new press drops the unfinished batch")
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  assert(updater(), "J mid-batch")
  setAH(false)
  eq(updater(), nil, "closing the AH drops the unfinished batch")
  setAH(true)
  G.QuickFlips_Next() -- K again
  browse()
  eq(#QF.snipe.deals, 12, "K finished")
  for _, d in ipairs(QF.snipe.deals) do eq(d.isNew, true, "the dropped K batch never became 'seen'") end
  -- a deal click while a batch is judged keeps its own status
  G.QuickFlips_Next() -- J
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  QF.openDeal(QF.snipe.deals[1])
  eq(QF.snipe.status, "opening", "deal click mid-batch")
  browse()
  eq(QF.snipe.status, "opening", "finishing the batch does not hide the deal click")
  QF.snipe.waiting = nil
  G.QuickFlips_Next() -- K
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  S.ready = false
  QF.openDeal(QF.snipe.deals[1])
  eq(QF.snipe.status, "busy", "refused deal click mid-batch")
  browse()
  eq(QF.snipe.status, "busy", "finishing the batch does not hide the refusal")
  S.ready = true
  G.QuickFlips_Next() -- J
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  setAH(false)
  eq(QF.snipe.status, nil, "closing the AH mid-batch clears 'searching...'")
  setAH(true)
  S.tick = 0
end)

T("a failed or dropped query stops the wait, so Blizzard's next results are not judged", function()
  db.searches = { search { name = "F" } }
  MARKET["300"] = 100000
  S.browse = { browseRow(300, 1000) }
  for _, e in ipairs({ "AUCTION_HOUSE_BROWSE_FAILURE", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" }) do
    QF.snipe.deals = {}
    G.QuickFlips_Next()
    eq(QF.snipe.waiting, "browse", "waiting")
    fire(e)
    eq(QF.snipe.waiting, nil, e .. " clears the wait")
    eq(QF.snipe.status, "busy", "status")
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- e.g. Blizzard's own category click
    eq(#QF.snipe.deals, 0, "foreign results ignored after " .. e)
  end
end)

T("openDeal sends exactly one SendSearchQuery, none when closed or busy", function()
  db.searches = { search { name = "D" } }
  S.browse = { browseRow(100, 20000) }
  G.QuickFlips_Next()
  browse()
  local d = QF.snipe.deals[1]
  local before = count("C_AuctionHouse.SendSearchQuery")
  QF.ahOpen = false -- the panel floats: a deal row click must not query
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
  eq(QF.snipe.waiting, "item", "waiting")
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
  eq(QF.snipe.waiting, "item", "still waiting")
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(100)) -- equal fields, different table
  local t = QF.snipe.target
  eq(t and t.auctionID, 4, "auction")
  eq(t.buyout, 21000, "buyout")
  eq(t.name, "Pants of the Monkey", "name")
  eq(t.link, LINK, "link")
  eq(t.t, S.time, "stamped")
  eq(t.uncollected, true, "uncollected gear")
  eq(t.deal.profit, 95000 - 200 - 21000, "deal recomputed from the exact price")
  eq(QF.snipe.waiting, nil, "waiting cleared")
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
  eq(#QF.snipe.deals, 0, "bought deal removed")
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
  st.current, st.i, st.status, st.deals = db.searches[1], 1, "done", {}
  local status = find(function(f) return type(f.__text) == "string" and f.__text:find("Search %d") end)
  o.tiedCap, S.tiedUp = 2, 20000 -- exactly 2g: no warning
  refresh()
  eq(status.__text, "|cff808080Search 1 of 1:|r A|cff808080 · 0 deals|r", "at the cap")
  S.tiedUp = 20001; refresh()
  eq(status.__text, "|cffff4a3agold tied up over cap|r|cff808080 ·|r A|cff808080 · 0 deals|r", "over it: first, for Search i of n")
  st.current = nil; refresh()
  eq(status.__text, "|cffff4a3agold tied up over cap|r|cff808080 · 0 deals|r", "no search yet")
  st.current = db.searches[1]
  local before = count("C_AuctionHouse.SendBrowseQuery")
  G.QuickFlips_Next()
  eq(count("C_AuctionHouse.SendBrowseQuery"), before + 1, "Next still searches")
  o.tiedCap = 0; refresh()
  assert(not status.__text:find("tied up"), "0 = off")
  S.tiedUp, st.current, st.deals = 0, nil, {}
end)

T("new-deal line: once per deal (key and price) per session, not on a search's first look; price, profit, Next key; opt.dealChat", function()
  setAH(true)
  db.searches = { search { name = "P" }, search { name = "Q" } }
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
    for _, d in ipairs(QF.snipe.deals) do if d.row.itemKey.itemID == id then return d end end
  end
  local p = #S.printed
  G.QuickFlips_Next(); browse() -- P
  eq(QF.snipe.deals[1].isNew, true, "every row is new on a search's first look")
  G.QuickFlips_Next(); browse() -- Q
  eq(#news(p), 0, "a search's first look this session: no lines")
  S.browse = { browseRow(703, 30000), browseRow(700, 30000) }
  G.QuickFlips_Next(); browse() -- P
  local d = dealOf(700)
  eq(d.isNew, true, "a new deal")
  local lines = news(p)
  eq(#lines, 1, "one line")
  eq(lines[1], "|cffffd100QuickFlips|r New deal: |cff0070dd[Told Blade]|r for 30000c (about |cff1eff00+" .. d.deal.profit
    .. "c|r). Press F5 at the auction house.")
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
  local gem = dealOf(704).deal
  eq(gem.vendorProfit, 170000); eq(gem.profit < gem.vendorProfit, true, "vendoring beats reselling")
  lines = news(p)
  eq(#lines, 1, "only NEW deals are told")
  assert(lines[1]:find("[Vendor Gem]|r for 30000c (about |cff1eff00+170000c|r)", 1, true), lines[1])
  db.searches, QF.snipe.deals, QF.snipe.current = {}, {}, nil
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

T("searchQuery: slots only, Chest adds Robe, types x slots, and the 49-filter cap falls back to types", function()
  eq(classFilters({ 4, AR(nil, 7), AR(nil, 1) }), "4:nil:7 4:nil:1", "slots only")
  eq(classFilters({ 4, AR(nil, 5) }), "4:nil:5 4:nil:20", "Chest sends Robe too")
  eq(classFilters({ 4, AR(3), AR(4), AR(nil, 7), AR(nil, 5) }), "4:3:7 4:3:5 4:3:20 4:4:7 4:4:5 4:4:20", "every type x slot pair")
  eq(classFilters({ 4, AR(3, 7) }), "4:3:7", "one entry with both")
  local all = { 4 }
  for _, t in ipairs({ 1, 2, 3, 4, 6, 0 }) do all[#all + 1] = AR(t) end
  for _, i in ipairs({ 1, 2, 3, 16, 9, 10, 6, 7 }) do all[#all + 1] = AR(nil, i) end
  all[#all + 1] = 2
  local q, check = QF.searchQuery(search { classes = all })
  eq(#q.itemClassFilters, 49, "6 x 8 pairs + Weapon = 49, as many as Blizzard's own Mainline Armor category sends")
  eq(check, nil, "the server filters them all")
  all[#all + 1] = 9
  local f
  f, check = classFilters(all)
  eq(f, "4:1:nil 4:2:nil 4:3:nil 4:4:nil 4:6:nil 4:0:nil 2:nil:nil 9:nil:nil", "50: types only, Weapon and Recipe kept")
  eq(keys(check), "1,2,3,6,7,9,10,16", "the slots are checked on each result")
  f, check = classFilters({ 4, AR(1), AR(2), AR(3), AR(4), AR(nil, 1), AR(nil, 2), AR(nil, 3), AR(nil, 16), AR(nil, 5), AR(nil, 9),
    AR(nil, 10), AR(nil, 6), AR(nil, 7), AR(nil, 8), AR(nil, 11), AR(nil, 12), AR(nil, 23) })
  eq(f, "4:1:nil 4:2:nil 4:3:nil 4:4:nil", "4 x 14 = 56: types only")
  eq(keys(check), "1,2,3,5,6,7,8,9,10,11,12,16,20,23", "Robe checked with Chest")
end)

T("browse: past the cap the armor slot is checked on each result; under it nothing extra is called", function()
  local classes = { 4, 2 }
  for _, t in ipairs({ 1, 2, 3, 4, 6, 0 }) do classes[#classes + 1] = AR(t) end
  for _, i in ipairs({ 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12 }) do classes[#classes + 1] = AR(nil, i) end -- no Off-hand
  db.searches = { search { name = "Wide", classes = classes } }
  for id = 300, 304 do MARKET[tostring(id)] = 100000 end
  S.items[300] = { name = "Legs", inv = 7 }
  S.items[301] = { name = "Orb", inv = 23 } -- an armor off-hand: not checked
  S.items[302] = { name = "Axe", inv = 13, class = 2 } -- a weapon: the armor slots do not apply
  S.items[303] = { name = "Robe", inv = 20 }
  S.browse = { browseRow(300, 1000), browseRow(301, 1000), browseRow(302, 1000), browseRow(303, 1000) }
  G.QuickFlips_Next()
  browse()
  local ids = {}
  for _, d in ipairs(QF.snipe.deals) do ids[#ids + 1] = d.row.itemKey.itemID end
  table.sort(ids)
  eq(table.concat(ids, ","), "300,302,303", "the off-hand is dropped; legs, the weapon and the robe (Chest) stay")
  db.searches = { search { name = "Narrow", classes = { 4, AR(3), AR(nil, 7) } } }
  local before = count("C_Item.GetItemInventoryTypeByID") + count("C_Item.GetItemInfoInstant")
  G.QuickFlips_Next()
  browse()
  eq(#QF.snipe.deals, 4, "the server filtered: every row is judged as before")
  eq(count("C_Item.GetItemInventoryTypeByID") + count("C_Item.GetItemInfoInstant"), before, "no client check")
  db.searches = {}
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
  eq(set, "i5,i7,s3,s4", "Mail, Plate, Chest and Legs ticked"); eq(on, true, "enabled with Armor")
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
  eq(table.concat(on, ","), "true,false,true", "Armor enabled, no Armor greyed even with saved ticks, Armor again enabled")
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

T("deals table: icon, quality name, ilvl, badges, signed coloured profit, ROI rules, empty line, tooltip", function()
  setAH(true)
  local dealList = find(function(f) return rawget(f, "rows") and f.rows[1].cells[5] end)
  local d1 = { row = { key = "100:26:0:0", itemKey = key(100, 26), min = 42000 }, deal = { profit = 51100, roi = 1.2167 },
    market = 98000, source = "E", isNew = true, name = "Bandit Cinch", quality = 2, uncollected = true }
  local d2 = { row = { key = "103:0:0:0", itemKey = key(103), min = 4500 },
    deal = { profit = -4600, roi = -1.02, vendorFlip = true, vendorProfit = 1600 }, name = "Axe", quality = 3 }
  local d3 = { row = { key = "106:38:0:0", itemKey = key(106, 38), min = 1802530 }, deal = { profit = -9500, roi = -0.0528 },
    market = 2102530, source = "M", name = "Robe", quality = 4 }
  QF.snipe.deals, QF.snipe.opened = { d1, d2, d3 }, d1
  QF.onDeals[1]()
  local r = dealList.rows
  eq(r[1].name.__text, "|cff1eff00Bandit Cinch|r", "name in the quality colour")
  eq(r[1].icon.__tex, 1100, "icon from GetItemIconByID")
  eq(r[1].border.__vc[2], 1, "border tinted by quality")
  eq(r[1].tags.__text, " |cffffd100NEW|r |cffd9a8ffUNCOLLECTED|r", "NEW gold, UNCOLLECTED purple")
  eq(r[1].meta.__text, "ilvl 26", "item level")
  eq(r[1].cells[2].__text, "42000c", "price")
  eq(r[1].cells[3].__text, "98000c |cff808080E|r", "market with its source letter")
  eq(r[1].cells[4].__text, "|cff1eff00+51100c|r", "profit green with +")
  eq(r[1].cells[5].__text, "|cff1eff00121%|r", "ROI")
  eq(r[1].__locked, true, "the opened deal stays highlighted")
  eq(r[2].__locked, false, "others not")
  eq(r[2].name.__text, "|cff0070ddAxe|r", "rare colour")
  eq(r[2].tags.__text, " |cff1eff00VENDOR|r", "VENDOR green")
  eq(r[2].meta.__text, "", "no item level 0")
  eq(r[2].cells[3].__text, "|cff808080-|r", "no market")
  eq(r[2].cells[4].__text, "|cff1eff00+1600c|r", "the larger of profit and vendor profit")
  eq(r[2].cells[5].__text, "", "no ROI for a vendor flip")
  eq(r[3].cells[4].__text, "|cffff4a3a-9500c|r", "loss red, sign before the coins")
  eq(r[3].cells[5].__text, "|cffff4a3a-5%|r", "negative ROI red")
  eq(r[3].cells[2].__text, "1800000c", "100g+ price shows whole gold")
  eq(r[3].cells[3].__text, "2100000c |cff808080M|r", "100g+ market too")
  eq(dealList.empty.__shown, false, "no empty line with deals")
  eq(r[4].__shown, false, "unused rows hidden")
  r[1].__scripts.OnEnter(r[1])
  local tip = lastCall("GameTooltip:SetItemKey")
  assert(tip, "SetItemKey")
  eq(table.concat(tip.args, ","), "100,26,0", "item key as numbers")
  eq(lastCall("GameTooltip:SetOwner").args[1], r[1], "owner")
  eq(calls[#calls].name, "GameTooltip:Show", "shown")
  r[1].__scripts.OnLeave(r[1])
  eq(calls[#calls].name, "GameTooltip:Hide", "hidden on leave")
  S.tipOwner = r[1] -- a tooltip left open over a row follows the row's new item
  QF.snipe.deals = { d2, d3 }
  QF.onDeals[1]()
  eq(lastCall("GameTooltip:SetItemKey").args[1], 103, "open tooltip shows the row's new item")
  S.tipOwner = r[3]
  local hides = count("GameTooltip:Hide")
  QF.onDeals[1]()
  eq(count("GameTooltip:Hide"), hides + 1, "and hides when its row empties")
  S.tipOwner = nil
  local many = {}
  for i = 1, 13 do many[i] = i % 2 == 0 and d2 or d3 end
  QF.snipe.deals = many
  QF.onDeals[1]()
  dealList.__scripts.OnMouseWheel(dealList, -1)
  eq(r[1].index, 2, "wheel down scrolls one row")
  eq(r[1].name.__text, "|cff0070ddAxe|r", "and redraws")
  for _ = 1, 5 do dealList.__scripts.OnMouseWheel(dealList, -1) end
  eq(r[1].index, 3, "stops at the last row")
  dealList.__scripts.OnMouseWheel(dealList, 1)
  eq(r[1].index, 2, "wheel up")
  local before = count("QF.dealFor")
  QF.snipe.deals = {}
  QF.onDeals[1]()
  eq(dealList.empty.__shown, true, "empty line")
  eq(dealList.empty.__text, "No deals yet: press your Next key or click Next search", "empty text")
  eq(r[1].__shown, false, "rows hidden")
  eq(count("QF.dealFor"), before, "drawing judges nothing")
end)

T("TRAP: red in the deal badges from the ledger or the sell-through; judging keeps the stats and market key", function()
  setAH(true)
  db.searches = { search { name = "T" } }
  db.keymap["105:20:0:0"] = "105:b9"
  MARKET["105:b9"], MARKET["106"] = 100000, 100000
  S.stats = { ["105:b9"] = { obs = 5, str = 0.19 }, ["106"] = { obs = 4, str = 0.1 } } -- 5 observations: a trap; 4: too few
  S.keyInfo[105] = { itemName = "Sinker", quality = 2 }
  S.keyInfo[106] = { itemName = "Floater", quality = 2 }
  S.browse = { browseRow(105, 20000, { lvl = 20 }), browseRow(106, 30000) }
  G.QuickFlips_Next()
  browse()
  local d1, d2 = QF.snipe.deals[1], QF.snipe.deals[2]
  eq(d1.name, "Sinker", "best first")
  eq(d1.st, S.stats["105:b9"], "the stats behind the market value are kept")
  eq(d1.key, "105:b9", "and the market key the keymap gave")
  eq(d2.key, "106", "else the itemID key")
  local dealList = find(function(f) return rawget(f, "rows") and f.rows[1].cells[5] end)
  local r = dealList.rows
  eq(r[1].tags.__text, " |cffff4a3aTRAP|r |cffffd100NEW|r", "sell-through 19% over 5: TRAP, red, first")
  eq(r[2].tags.__text, " |cffffd100NEW|r", "4 observations are too few")
  S.byName = { Floater = { item = { n = 2, medianROI = -0.01 } } }
  QF.onDeals[1]()
  eq(r[2].tags.__text, " |cffff4a3aTRAP|r |cffffd100NEW|r", "median ROI below 0 over 2 flips")
  S.byName = { Floater = { item = { n = 1, medianROI = -0.5 } } }
  QF.onDeals[1]()
  eq(r[2].tags.__text, " |cffffd100NEW|r", "one flip is not enough")
  S.byName, S.stats = nil, nil
  -- right-click: the Market tab for that deal, nothing sent; a left click still opens it
  eq(table.concat(r[1].__clicks or {}, ","), "LeftButtonUp,RightButtonUp", "deal rows take right-clicks")
  local shown
  QF.showMarket = rec("QF.showMarket", function(x) shown = x end)
  local before = count("C_AuctionHouse.SendSearchQuery")
  r[1].__scripts.OnClick(r[1], "RightButton", false)
  eq(shown, d1, "right-click shows this deal on the Market tab")
  eq(count("C_AuctionHouse.SendSearchQuery"), before, "and sends nothing")
  click(r[1])
  eq(count("C_AuctionHouse.SendSearchQuery"), before + 1, "a left click is still one item search")
  eq(count("QF.showMarket"), 1, "and does not open the Market tab")
  QF.showMarket = nil
end)

T("saved-search meta, deals title, status line, Next label and key hint", function()
  db.searches = { search { name = "A" }, search { name = "B", rotate = false }, search { name = "C" } }
  local st = QF.snipe
  local function d() return { row = { itemKey = key(100) , min = 1 }, deal = { profit = 1 }, name = "X" } end
  st.current, st.i, st.status, st.deals = db.searches[3], 2, "done", { d(), d(), d() }
  local refresh = QF.onDeals[1]
  local searchList = find(function(f) return rawget(f, "rows") end)
  S.bindKey = "F5"
  refresh()
  eq(searchList.rows[1].meta.__text, "", "nothing for another search")
  eq(searchList.rows[2].meta.__text, "off", "off when not in rotation")
  eq(searchList.rows[3].meta.__text, "3 deals", "deal count for the current search")
  local title = find(function(f) return type(f.__text) == "string" and f.__text:find("^Deals") end)
  eq(title.__text, 'Deals in "C"', "deals title")
  assert(find(function(f) return f.__text == "Faction AH · 5% cut" end), "house and cut in the header")
  local status = find(function(f) return type(f.__text) == "string" and f.__text:find("Search %d") end)
  eq(status.__text, "|cff808080Search 2 of 2:|r C|cff808080 · 3 deals|r", "status")
  st.status = "busy"
  refresh()
  eq(status.__text, "|cff808080Search 2 of 2:|r C|cff808080 · busy, press again|r", "status words")
  local nextBtn = find(function(f) return f.__scripts.OnClick == G.QuickFlips_Next end)
  eq(nextBtn.__text, "Next search (F5)", "key in the label")
  local hint = find(function(f) return f.__text == "Set a key in Key Bindings > QuickFlips" end)
  eq(hint, nil, "no hint with a key")
  S.bindKey = nil
  refresh()
  eq(nextBtn.__text, "Next search", "no key")
  assert(find(function(f) return f.__text == "Set a key in Key Bindings > QuickFlips" end), "hint without a key")
  local before = count("C_AuctionHouse.SendBrowseQuery")
  click(nextBtn)
  eq(count("C_AuctionHouse.SendBrowseQuery"), before + 1, "Next search runs one query")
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

T("fix 1: judge asks Data for the market key (row, name, base name, the quote's ctx); a link-less result asks it too", function()
  setAH(true)
  db.searches = { search { name = "MK" } }
  S.items[107] = { name = "Gauntlets", vendor = 10 }
  S.keyInfo[107] = { itemName = "Gauntlets of the Bear", quality = 2 }
  S.browse = { browseRow(107, 1000) }
  S.browse[1].itemKey.itemSuffix = 5
  db.keymap["107:0:5:0"] = "107:b1"
  MARKET["107:b1"] = 100000
  local ctxs = count("QF.ctx")
  G.QuickFlips_Next()
  browse()
  local a = lastCall("QF.marketKeyFor").args
  eq(a[1].key, "107:0:5:0", "the browse row"); eq(a[2], "Gauntlets of the Bear", "its name"); eq(a[3], "Gauntlets", "the base name")
  eq(count("QF.ctx"), ctxs + 1, "one ctx for the row")
  eq(type(a[4]), "table", "passed on"); eq(lastCall("QF.dealFor").args[6], a[4], "the quote uses the same one")
  eq(QF.snipe.deals[1].key, "107:b1", "the deal keeps that key")
  QF.openDeal(QF.snipe.deals[1])
  S.search = { { auctionID = 9, buyoutAmount = 1000, quantity = 1, containsOwnerItem = false, containsAccountItem = false } }
  local asked = count("QF.marketKeyFor")
  fire("ITEM_SEARCH_RESULTS_UPDATED", S.browse[1].itemKey)
  eq(count("QF.marketKeyFor"), asked + 1, "no link: the ItemKey's market key")
  eq(lastCall("QF.marketKeyFor").args[2], "Gauntlets of the Bear", "with the key info's name")
  eq(lastCall("QF.dealFor").args[2], "107:b1", "quoted under it")
  eq(QF.snipe.target and QF.snipe.target.auctionID, 9, "and armed")
  QF.snipe.target, db.keymap["107:0:5:0"] = nil, nil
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
