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
    calls[#calls + 1] = { name = rawget(self, "__label") .. ":" .. k, args = { ... } }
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
}
G.SOUNDKIT = { RAID_WARNING = 8959 }
G.ITEM_QUALITY_COLORS = { [2] = { hex = "|cff1eff00" }, [3] = { hex = "|cff0070dd" }, [4] = { hex = "|cffa335ee" } }
G.UIParent = newObj("Frame", "UIParent", nil, nil, "UIParent")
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
    defaultMaxPct = 0.6, defaultMinProfit = 10000, sound = true },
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
    return d, m, m and "M"
  end,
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

T("openDeal sends exactly one SendSearchQuery, none when busy", function()
  db.searches = { search { name = "D" } }
  S.browse = { browseRow(100, 20000) }
  G.QuickFlips_Next()
  browse()
  local d = QF.snipe.deals[1]
  local before = count("C_AuctionHouse.SendSearchQuery")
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

  -- the 10 s timeout also releases the button
  QF.snipe.target = { auctionID = 6, buyout = 500, name = "X", key = "1:0:0:0", t = S.time }
  click(buy)
  buy.__scripts.PostClick(buy, "LeftButton", false)
  eq(buy.__text, "Buying...", "pending again")
  S.timers[#S.timers].fn()
  eq(buy.__text, "Buy", "timer cleared pending")
  eq(count("C_AuctionHouse.PlaceBid"), 2, "PlaceBid only ever ran from the two clicks")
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

T("editor stores gold as copper and percent as a fraction; validates numbers", function()
  db.searches = {}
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
  inp.suffixes.__text = "of the Monkey, of the Owl ,"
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
  eq(table.concat(s.suffixes, "|"), "of the Monkey|of the Owl", "suffixes")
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
  eq(tab(inp.suffixes), inp.name, "last wraps to first")
  eq(tab(inp.text, true), inp.name, "shift: search text -> name")
  eq(tab(inp.name, true), inp.suffixes, "shift: first wraps to last")
end)

T("delete asks with our own confirm frame", function()
  local searchList = find(function(f) return rawget(f, "rows") end)
  click(searchList.rows[1])
  local del = find(function(f) return f.__text == "Delete" and f.__parent == QF.panel end)
  click(del)
  eq(#db.searches, 1, "not deleted before confirming")
  local yes = find(function(f) return f.__text == "Delete" and f.__parent ~= QF.panel end)
  eq(yes.__parent.__shown, true, "confirm shown")
  click(yes)
  eq(#db.searches, 0, "deleted after confirming")
end)

T("deleting a search while the editor is open does not misdirect Save", function()
  db.searches = { search { name = "A" }, search { name = "B" }, search { name = "C" }, search { name = "D" } }
  local panel = QF.panel
  local searchList = find(function(f) return rawget(f, "rows") end)
  local editor = find(function(f) return rawget(f, "inputs") end)
  local editBtn = find(function(f) return f.__text == "Edit" and f.__parent == panel end)
  local del = find(function(f) return f.__text == "Delete" and f.__parent == panel end)
  local yes = find(function(f) return f.__text == "Delete" and f.__parent ~= panel end)
  local save = find(function(f) return f.__text == "Save" and f.__parent == editor end)
  local function names()
    local t = {}
    for i, s in ipairs(db.searches) do t[i] = s.name end
    return table.concat(t, ",")
  end
  searchList.refresh()
  click(searchList.rows[3]); click(editBtn)
  eq(editor.inputs.name.__text, "C", "editing C")
  click(searchList.rows[1]); click(del); click(yes) -- the list stays clickable beside the editor
  editor.inputs.name.__text = "C cheap"
  click(save)
  eq(names(), "B,C cheap,D", "C edited in place, D kept")
  click(searchList.rows[3]); click(editBtn)
  click(searchList.rows[1]); click(del); click(yes)
  click(save)
  eq(editor.err.__text, "", "unchanged name saves")
  eq(names(), "C cheap,D", "D saved in place")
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
end)

print(("glue_sniper_ui_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
