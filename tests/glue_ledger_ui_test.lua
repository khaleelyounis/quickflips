-- Worker B ledger UI test (Lua 5.1), from the repo root: lua5.1 tests/glue_ledger_ui_test.lua
-- Loads the real Core, Ledger, Sniper, UI and LedgerUI into a mock WoW; QF.ledger/QF.onLog follow the
-- contract in docs/LEDGER_SPEC.md (Data.lua is stubbed). Every mock call is recorded. Exit code 1 on failure.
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

-- mock frames (mock state lives in __ fields) ---------------------------------
local S = { time = 1000, money = 10 ^ 9 }
local frames = {}
local M = {}
function M.SetScript(f, k, fn) f.__scripts[k] = fn end
function M.Show(f) if not f.__shown then f.__shown = true; if f.__scripts.OnShow then f.__scripts.OnShow(f) end end end
function M.Hide(f) if f.__shown then f.__shown = false; if f.__scripts.OnHide then f.__scripts.OnHide(f) end end end
function M.SetShown(f, v) if v then M.Show(f) else M.Hide(f) end end
function M.IsShown(f) return f.__shown end
function M.Enable(f) f.__enabled = true end
function M.Disable(f) f.__enabled = false end
function M.SetEnabled(f, v) f.__enabled = v and true or false end
function M.SetText(f, t) f.__text = t end
function M.GetText(f) return f.__text end
function M.RegisterEvent(f, e) f.__events[e] = true end
function M.SetFocus(f) S.focus = f end
function M.SetPoint(f, ...) f.__point = { ... } end
function M.SetFrameStrata(f, s) f.__strata = s end

local Obj, newObj = {}
function M.GetFontString(f) f.__fs = f.__fs or newObj("FontString", nil, f); return f.__fs end
function newObj(otype, name, parent, tpl, label)
  local o = setmetatable({ __type = otype, __name = name, __parent = parent, __template = tpl, __label = label or otype,
    __scripts = {}, __events = {}, __shown = true, __enabled = true }, Obj)
  frames[#frames + 1] = o
  return o
end
function M.CreateFontString(f, name, layer, tpl) return newObj("FontString", name, f, tpl) end
Obj.__index = function(o, k) -- any CamelCase method exists and is recorded
  if type(k) ~= "string" or not k:match("^%u") then return nil end
  return function(self, ...)
    calls[#calls + 1] = { name = rawget(self, "__label") .. ":" .. k, args = { ... }, self = self }
    if M[k] then return M[k](self, ...) end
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
G.ITEM_QUALITY_COLORS = {}
G.ChatFontNormal = { font = "ChatFontNormal" }
G.UIParent = newObj("Frame", "UIParent", nil, nil, "UIParent")
G.AuctionHouseFrame = newObj("Frame", "AuctionHouseFrame", nil, nil, "AuctionHouseFrame")

-- Any C_AuctionHouse call at all fails the "no restricted call / no query" test below.
G.C_AuctionHouse = setmetatable({}, { __index = function(_, k) return rec("C_AuctionHouse." .. k) end })
G.C_Timer = {
  After = rec("C_Timer.After"),
  NewTicker = rec("C_Timer.NewTicker", function() return { Cancel = function() end } end),
}
local GLOBAL_FN = {
  CreateFrame = function(otype, name, parent, tpl) return newObj(otype, name, parent, tpl) end,
  GetTime = function() return S.time end,
  GetMoney = function() return S.money end,
  GetMoneyString = function(c) assert(c >= 0, "GetMoneyString got a negative"); return c .. "c" end,
  GetBindingKey = function() end,
  date = os.date,
  print = function() end,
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

local ns = {}
local function load(f)
  local chunk = assert(loadfile(ADDON .. f))
  setfenv(chunk, env)
  chunk("QuickFlips", ns)
end
load("Core.lua")
load("Ledger.lua")
local L = ns.Ledger

-- worker A's Data.lua contract ---------------------------------------------------
local NOW = 1000000000
local H, D = 3600, 86400
local db = { log = {}, searches = {}, opt = { cut = { F = 0.05, G = 0.15 } } }
local QF = { db = db, ahOpen = false }
ns.QF = QF
local ahCallbacks = {}
QF.onAH = function(fn) ahCallbacks[#ahCallbacks + 1] = fn end
QF.onLog = setmetatable({}, { __call = function(t, fn) t[#t + 1] = fn end })
QF.now = function() return NOW end
QF.house = function() return "F" end
QF.cut = function() return 0.05 end
QF.scanState = function() return { running = false, nextIn = 0 } end
QF.keyFromLink = function(link) return ns.Core.keyFromLink(link) end

local sortEvents = L.sortEvents or function(log) -- stand-in until worker A lands it
  local idx, out = {}, {}
  for i, e in ipairs(log) do if type(e.name) == "string" and e.name ~= "" then idx[#idx + 1] = i end end
  table.sort(idx, function(a, b) if log[a].t ~= log[b].t then return log[a].t < log[b].t end return a < b end)
  for i, k in ipairs(idx) do out[i] = log[k] end
  return out
end
local byItem = L.byItem or function(flips)
  local by, out = {}, {}
  for _, f in ipairs(flips) do
    if not f.farmed then
      local it = by[f.name]
      if not it then it = { name = f.name, n = 0, profit = 0, wins = 0 }; by[f.name] = it; out[#out + 1] = it end
      it.n, it.profit = it.n + 1, it.profit + f.profit
      if f.profit > 0 then it.wins = it.wins + 1 end
    end
  end
  table.sort(out, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end return a.name < b.name end)
  return out
end
QF.ledger = rec("QF.ledger", function()
  local r = L.replay(sortEvents(db.log))
  local now = QF.now()
  r.s7, r.s30, r.sAll = L.summary(r.flips, now, 7), L.summary(r.flips, now, 30), L.summary(r.flips, now)
  r.hold = L.openStats(r.open, now)
  r.items = byItem(r.flips)
  r.csv = function() return L.csv(r.flips) end
  return r
end)

load("Sniper.lua")
load("UI.lua")
load("LedgerUI.lua")

local realToggle = QF.toggleLedger
QF.toggleLedger = rec("QF.toggleLedger", realToggle)

local function ev(t, e, name, extra)
  local r = { t = t, e = e, name = name }
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end
db.log = {
  ev(NOW - 40 * D, "buy", "Z", { amt = 100 }),
  ev(NOW - 39 * D, "sold", "Z", { amt = 300 }),                  -- +200, roi 2, held 24 h
  ev(NOW - 10 * D, "buy", "A", { amt = 1000 }),
  ev(NOW - 10 * D + 100, "post", "A", { dep = 50 }),
  ev(NOW - 10 * D + H, "sold", "A", { amt = 1500 }),             -- +450, roi 0.43, held 1 h
  ev(NOW - 8 * D, "buy", "D", { amt = 3000 }),                   -- held 8 d: stale, in bags
  ev(NOW - 5 * D, "buy", "B", { amt = 2000 }),
  ev(NOW - 5 * D + 60, "post", "B", { dep = 100 }),
  ev(NOW - 2 * D, "buy", "E", { amt = 500 }),                    -- 3 posts: stale, listed
  ev(NOW - 2 * D, "sold", "B", { amt = 1000 }),                  -- -1100, roi -0.52, held 3 d
  ev(NOW - 2 * D + 10, "post", "E", { dep = 20 }),
  ev(NOW - 2 * D + 20, "expired", "E"),
  ev(NOW - 2 * D + 30, "post", "E", { dep = 20 }),
  ev(NOW - 2 * D + 40, "cancel", "E", { cost = 0 }),
  ev(NOW - 2 * D + 50, "post", "E", { dep = 20 }),
  ev(NOW - D, "post", "C", { dep = 10 }),                        -- farmed
  ev(NOW - D + 2 * H, "sold", "C", { amt = 500 }),               -- +490, held 2 h
  ev(NOW - H, "buy", "G", { amt = 700 }),
  ev(NOW - H, "buy", "", { amt = 1 }),                           -- unnamed: dropped
}

local function win() return find(function(f) return f.__template == "BasicFrameTemplateWithInset" and f.__parent == G.UIParent and f ~= QF.panel end) end
local function btn(text, parent) return find(function(f) return f.__text == text and f.__parent == parent end) end
local function list() return find(function(f) return rawget(f, "rows") and f.__parent == win() end) end
local function shownRows()
  local t = {}
  for _, r in ipairs(list().rows) do if r.__shown then t[#t + 1] = r end end
  return t
end
local function day(t) return os.date("%b %d", t) end

-- tests ----------------------------------------------------------------------
T("UI.lua exports its helpers; the AH panel's Ledger button calls QF.toggleLedger", function()
  eq(type(QF.ui.label), "function", "label")
  eq(type(QF.ui.button), "function", "button")
  eq(type(QF.ui.makeList), "function", "makeList")
  QF.ahOpen = true
  for _, fn in ipairs(ahCallbacks) do fn(true) end
  local b = btn("Ledger", QF.panel)
  assert(b, "Ledger button on the panel")
  eq(b.__template, "UIPanelButtonTemplate", "template")
  eq(b.__point[1], "BOTTOMLEFT", "anchor")
  eq(b.__point[2], 136, "x")
  eq(b.__point[3], 12, "y")
  eq(win(), nil, "no ledger window before first use")
  click(b)
  eq(count("QF.toggleLedger"), 1, "toggleLedger called")
  assert(win() and win().__shown, "window opened from the button")
  click(b)
  eq(win().__shown, false, "second click hides it")
end)

T("toggleLedger creates once, shows and hides; OnShow refreshes with one ledger build", function()
  local w = win()
  eq(w.__name, nil, "no global name")
  local n = count("CreateFrame")
  local builds = count("QF.ledger")
  QF.toggleLedger()
  eq(w.__shown, true, "shown")
  eq(count("QF.ledger"), builds + 1, "one ledger build per show")
  QF.toggleLedger()
  eq(w.__shown, false, "hidden")
  eq(count("CreateFrame"), n, "created only once")
  for _, m in ipairs({ "SetMovable", "EnableMouse", "RegisterForDrag", "SetClampedToScreen" }) do
    assert(lastCall("Frame:" .. m), m)
  end
  eq(lastCall("Frame:SetSize").args[1], 560, "width")
  assert(w.__scripts.OnDragStart and w.__scripts.OnDragStop, "draggable")
  assert(find(function(f) return f.__text == "QuickFlips ledger" and f.__parent == w end), "title")
  QF.toggleLedger()
end)

T("summary lines: signed profit, flips, win rate, ROI, hold; holding line", function()
  local w = win()
  local function line(prefix) return find(function(f) return f.__parent == w and type(f.__text) == "string" and f.__text:find("^" .. prefix) end).__text end
  eq(line("Last 7 days"), "Last 7 days: -1100c · 1 flips · 0% won · ROI -52% · held 3.0 d", "7 days")
  eq(line("Last 30 days"), "Last 30 days: -650c · 2 flips · 50% won · ROI -5% · held 36.5 h", "30 days")
  eq(line("All time"), "All time: -450c · 3 flips · 67% won · ROI 43% · held 24.0 h", "all time")
  eq(line("Holding:"), "Holding: 3 items · 4260c tied up · 2 stale", "holding")
end)

T("Flips: newest sale first, profit green/red with sign, farmed marker", function()
  eq(btn("Flips", win()).__enabled, false, "active mode disabled")
  eq(btn("Holding", win()).__enabled, true, "other modes enabled")
  local r = shownRows()
  eq(#r, 4, "four flips")
  eq(r[1].text.__text, "C  |cff808080farmed|r", "farmed marker")
  eq(r[1].sub.__text, "|cff40ff40+490c|r · ROI 4900% · held 2.0 h · 1 post · " .. day(NOW - D + 2 * H), "farmed sub")
  eq(r[2].text.__text, "B", "B")
  eq(r[2].sub.__text, "|cffff4040-1100c|r · ROI -52% · held 3.0 d · 1 post · " .. day(NOW - 2 * D), "loss in red with minus")
  eq(r[3].text.__text, "A", "A")
  eq(r[3].sub.__text, "|cff40ff40+450c|r · ROI 43% · held 1.0 h · 1 post · " .. day(NOW - 10 * D + H), "A sub")
  eq(r[4].text.__text, "Z", "oldest last")
  eq(r[4].sub.__text, "|cff40ff40+200c|r · ROI 200% · held 24.0 h · 0 posts · " .. day(NOW - 39 * D), "Z sub")
end)

T("Holding: oldest first, STALE by age or posts, listed vs in bags", function()
  local builds = count("QF.ledger")
  click(btn("Holding", win()))
  eq(count("QF.ledger"), builds + 1, "mode switch rebuilds once")
  eq(btn("Holding", win()).__enabled, false, "active mode disabled")
  eq(btn("Flips", win()).__enabled, true, "flips enabled")
  local r = shownRows()
  eq(#r, 3, "three open lots")
  eq(r[1].text.__text, "D  |cffff8000STALE|r", "stale by age")
  eq(r[1].sub.__text, "cost 3000c · held 8.0 d · 0 posts · in bags", "D sub")
  eq(r[2].text.__text, "E  |cffff8000STALE|r", "stale by 3 posts")
  eq(r[2].sub.__text, "cost 560c · held 2.0 d · 3 posts · listed", "E sub: cost + deposits, 48 h shows as days")
  eq(r[3].text.__text, "G", "fresh lot")
  eq(r[3].sub.__text, "cost 700c · held 1.0 h · 0 posts · in bags", "G sub")
end)

T("Items: best first, farmed excluded, signed profit", function()
  click(btn("Items", win()))
  local r = shownRows()
  eq(#r, 3, "three items")
  eq(r[1].text.__text, "A", "best")
  eq(r[1].sub.__text, "1 flips · +450c · 1 won", "A")
  eq(r[2].text.__text, "Z", "second")
  eq(r[3].text.__text, "B", "worst")
  eq(r[3].sub.__text, "1 flips · -1100c · 0 won", "B negative")
  click(btn("Flips", win()))
end)

T("Export: copy box with the CSV, highlighted and focused; Escape hides it", function()
  click(btn("Export", win()))
  local eb = find(function(f) return f.__type == "EditBox" and f.__parent.__type == "ScrollFrame" end)
  assert(eb, "edit box")
  local box = eb.__parent.__parent
  eq(eb.__parent.__template, "UIPanelScrollFrameTemplate", "scroll template")
  eq(box.__template, "BasicFrameTemplateWithInset", "box template")
  eq(box.__strata, "DIALOG", "strata")
  eq(box.__shown, true, "shown")
  eq(eb.__text, L.csv(QF.ledger().flips), "CSV text")
  assert(eb.__text:find("^name,bought,sold"), "CSV header")
  local hl = lastCall("EditBox:HighlightText")
  assert(hl and hl.self == eb, "highlighted")
  eq(S.focus, eb, "focused")
  eq(lastCall("EditBox:SetMultiLine").args[1], true, "multi-line")
  eq(lastCall("EditBox:SetAutoFocus").args[1], false, "no auto focus")
  eq(lastCall("EditBox:SetFontObject").args[1], G.ChatFontNormal, "font")
  assert(find(function(f) return f.__parent == box and f.__text == "Press Ctrl+C to copy, then paste into a spreadsheet." end), "label")
  eb.__scripts.OnEscapePressed(eb)
  eq(box.__shown, false, "Escape hides")
end)

T("onLog refreshes only while the window is shown", function()
  eq(win().__shown, true, "shown")
  local builds = count("QF.ledger")
  db.log[#db.log + 1] = ev(NOW - 60, "buy", "N", { amt = 5 })
  db.log[#db.log + 1] = ev(NOW - 30, "sold", "N", { amt = 9 })
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  eq(count("QF.ledger"), builds + 1, "one build on a log event while shown")
  eq(shownRows()[1].text.__text, "N", "new sale on top")
  QF.toggleLedger()
  builds = count("QF.ledger")
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  eq(count("QF.ledger"), builds, "no build while hidden")
end)

T("no global writes beyond the allowed list; no AH or restricted call; no Blizzard frame touched", function()
  local allowed = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true, QuickFlips_Next = true,
    BINDING_HEADER_QUICKFLIPS = true, BINDING_NAME_QUICKFLIPS_NEXT = true }
  for _, k in ipairs(writes) do assert(allowed[k], "wrote global " .. k) end
  for _, c in ipairs(calls) do
    assert(not c.name:find("^C_AuctionHouse%."), "called " .. c.name)
    assert(not c.name:find("^AuctionHouseFrame:"), "called " .. c.name)
  end
end)

print(("glue_ledger_ui_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
