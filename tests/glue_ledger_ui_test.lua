-- Worker B ledger UI test (Lua 5.1), from the repo root: lua5.1 tests/glue_ledger_ui_test.lua
-- Loads the real Core, Ledger, Mail, Sniper, UI and LedgerUI into a mock WoW (Data.lua is stubbed) and drives the
-- panel's tabs, the floating /qf ledger window and the Ledger tab. Every mock call is recorded. Exit code 1 on failure.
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

-- mock frames (mock state lives in __ fields); Show/Hide run OnShow/OnHide down the shown children, as WoW does
local S = { time = 1000, money = 10 ^ 9, cached = {} }
local frames = {}
local M = {}
local function visible(f)
  while f do
    if not f.__shown then return false end
    f = f.__parent
  end
  return true
end
local function under(f, top)
  while f do
    if f == top then return true end
    f = f.__parent
  end
end
local function cascade(top, script)
  for _, f in ipairs(frames) do
    if under(f, top) and visible(f) and f.__scripts[script] then f.__scripts[script](f) end
  end
end
function M.SetScript(f, k, fn) f.__scripts[k] = fn end
function M.Show(f)
  if f.__shown then return end
  f.__shown = true
  if visible(f) then cascade(f, "OnShow") end
end
function M.Hide(f)
  if not f.__shown then return end
  local was = visible(f)
  if was then cascade(f, "OnHide") end
  f.__shown = false
end
function M.SetShown(f, v) if v then M.Show(f) else M.Hide(f) end end
function M.IsShown(f) return f.__shown end
function M.IsVisible(f) return visible(f) end
function M.Enable(f) f.__enabled = true end
function M.Disable(f) f.__enabled = false end
function M.SetEnabled(f, v) f.__enabled = v and true or false end
function M.SetText(f, t) f.__text = t end
function M.GetText(f) return f.__text end
function M.RegisterEvent(f, e) f.__events[e] = true end
function M.SetFocus(f) S.focus = f end
function M.SetPoint(f, ...) f.__points[#f.__points + 1] = { ... } end
function M.ClearAllPoints(f) f.__points = {} end
function M.SetFrameStrata(f, s) f.__strata = s end
function M.LockHighlight(f) f.__locked = true end
function M.UnlockHighlight(f) f.__locked = false end
function M.SetAlpha(f, a) f.__alpha = a end
function M.SetTexture(f, t) f.__tex = t end
function M.SetVertexColor(f, ...) f.__vc = { ... } end
function M.SetMotionScriptsWhileDisabled(f, v) f.__motion = v end

local Obj, newObj = {}
function M.GetFontString(f) f.__fs = f.__fs or newObj("FontString", nil, f); return f.__fs end
function newObj(otype, name, parent, tpl, label)
  local o = setmetatable({ __type = otype, __name = name, __parent = parent, __template = tpl, __label = label or otype,
    __scripts = {}, __events = {}, __points = {}, __shown = true, __enabled = true }, Obj)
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
G.ITEM_QUALITY_COLORS = { [2] = { hex = "|cff1eff00", r = 0.1, g = 1, b = 0 }, [3] = { hex = "|cff0070dd", r = 0, g = 0.4, b = 0.9 },
  [4] = { hex = "|cffa335ee", r = 0.6, g = 0.2, b = 0.9 } }
G.ChatFontNormal = { font = "ChatFontNormal" }
G.UIParent = newObj("Frame", "UIParent", nil, nil, "UIParent")
G.AuctionHouseFrame = newObj("Frame", "AuctionHouseFrame", nil, nil, "AuctionHouseFrame")
G.GameTooltip = newObj("Frame", "GameTooltip", nil, nil, "GameTooltip")

-- Any C_AuctionHouse call at all fails the "no restricted call / no query" test below.
G.C_AuctionHouse = setmetatable({}, { __index = function(_, k) return rec("C_AuctionHouse." .. k) end })
local function itemID(link) return tonumber(link:match("item:(%d+)")) end
G.C_Item = {
  GetItemQualityByID = rec("C_Item.GetItemQualityByID", function(link) return S.cached[itemID(link)] end),
  GetItemIconByID = rec("C_Item.GetItemIconByID", function(link) return 2000 + itemID(link) end),
}
G.C_Timer = {
  After = rec("C_Timer.After"),
  NewTicker = rec("C_Timer.NewTicker", function(_, fn) S.tick = fn; return { Cancel = function() end } end),
}
local GLOBAL_FN = {
  CreateFrame = function(otype, name, parent, tpl) return newObj(otype, name, parent, tpl) end,
  GetTime = function() return S.time end,
  GetMoney = function() return S.money end,
  GetMoneyString = function(c) assert(c >= 0, "GetMoneyString got a negative"); return c .. "c" end,
  GetBindingKey = function() end,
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

-- worker A's Data.lua contract; QF.ledger itself is the real one from Mail.lua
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
QF.fixNames = function() end

load("Mail.lua")
QF.ledger = rec("QF.ledger", QF.ledger)
load("Sniper.lua")
load("UI.lua")
load("LedgerUI.lua")

local function setAH(open)
  QF.ahOpen = open
  for _, fn in ipairs(ahCallbacks) do fn(open) end
end
local function link(id, name, q) return "|cnIQ" .. q .. ":|Hitem:" .. id .. "::::::::20:::::|h[" .. name .. "]|h|r" end
local LINK_A, LINK_B_OLD, LINK_B = link(100, "A", 3), link(200, "B", 2), link(201, "B", 4)
S.cached[201] = 4 -- B's newest link is cached; A's is not, so its colour comes from the link
local function ev(t, e, name, extra)
  local r = { t = t, e = e, name = name }
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end
db.log = {
  ev(NOW - 40 * D, "buy", "Z", { amt = 100 }),
  ev(NOW - 39 * D, "sold", "Z", { amt = 300 }),                  -- +200, roi 2, held 24 h
  ev(NOW - 10 * D, "buy", "A", { amt = 1000, link = LINK_A }),
  ev(NOW - 10 * D + 100, "post", "A", { dep = 50 }),
  ev(NOW - 10 * D + H, "sold", "A", { amt = 1500 }),             -- +450, roi 0.43, held 1 h
  ev(NOW - 9 * D, "buy", "B", { amt = 2000, link = LINK_B_OLD }), -- bought before the 7-day cut, sold after it
  ev(NOW - 8 * D, "buy", "D", { amt = 3000 }),                   -- held 8 d: stale, in bags
  ev(NOW - 5 * D + 60, "post", "B", { dep = 100 }),
  ev(NOW - 2 * D, "buy", "E", { amt = 500 }),                    -- 3 posts: stale, listed
  ev(NOW - 2 * D, "sold", "B", { amt = 1000, link = LINK_B }),   -- -1100, roi -0.52, held 7 d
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

local function tab(text) return find(function(f) return f.__text == text and f.__parent == QF.panel end) end
local function btn(text) return find(function(f) return f.__text == text and f.__template == "UIPanelButtonTemplate" end) end
local function page() return btn("Export CSV").__parent end
local function snipePage() return btn("New").__parent end
-- the shown table of the Ledger tab and its shown rows
local function list()
  return find(function(f) return rawget(f, "rows") and f.__parent == page() and f.__shown end)
end
local function shownRows()
  local t = {}
  for _, r in ipairs(list().rows) do if r.__shown then t[#t + 1] = r end end
  return t
end
local function cells(r)
  local t = {}
  for k = 2, #r.cells do t[#t + 1] = tostring(r.cells[k].__text) end
  return table.concat(t, " | ")
end
local function text(prefix)
  local f = find(function(x) return x.__parent and x.__type == "FontString" and type(x.__text) == "string"
    and x.__text:find(prefix, 1, true) == 1 end)
  return f and f.__text
end
local function card(title)
  local box = find(function(f) return f.__text == title end).__parent
  return find(function(f) return f.__parent == box and f.__type == "FontString" and f.__text ~= title end).__text
end
local GREEN, RED, GREY = "|cff1eff00", "|cffff4a3a", "|cff808080"

-- tests ----------------------------------------------------------------------
T("UI.lua shares its builders; the panel has no Ledger button, the old window is gone", function()
  for _, k in ipairs({ "label", "line", "button", "pick", "inset", "setItem", "makeTable", "money", "signed", "plural", "buildLedger" }) do
    eq(type(QF.ui[k]), "function", "QF.ui." .. k)
  end
  setAH(true)
  eq(QF.panel.__shown, true, "panel shown with the AH")
  eq(count("QF.ledger"), 0, "no ledger build until the Ledger tab shows")
  eq(find(function(f) return f.__template == "BasicFrameTemplateWithInset" and f.__parent == G.UIParent and f ~= QF.panel end),
    nil, "no separate ledger window")
end)

T("table money: whole gold from 100g up, exact below; signed keeps the sign", function()
  local m, sg = QF.ui.money, QF.ui.signed
  eq(m(999999), "999999c", "99g 99s 99c stays exact")
  eq(m(1000000), "1000000c", "100g")
  eq(m(12345678), "12340000c", "1,234g 56s 78c shows 1,234g")
  eq(m(1502530), "1500000c", "150g 25s 30c shows 150g")
  eq(sg(1502530), GREEN .. "+1500000c|r", "a gain rounds too")
  eq(sg(-12345678), RED .. "-12340000c|r", "a loss rounds toward zero, sign kept")
end)

T("tabs: our own buttons under the panel switch the pages; one ledger build per switch", function()
  local snipe, ledger = tab("Snipe"), tab("Ledger")
  assert(snipe and ledger, "two tabs on the panel")
  for _, b in ipairs({ snipe, ledger }) do
    eq(b.__template, "UIPanelButtonTemplate", "plain button, not a PanelTemplates tab")
    eq(b.__name, nil, "no global name")
    eq(b.__points[1][1], "TOPLEFT", "anchor")
    eq(b.__points[1][2], QF.panel, "anchored to our panel")
    eq(b.__points[1][3], "BOTTOMLEFT", "under the bottom edge")
  end
  eq(snipePage().__shown, true, "Snipe page first")
  eq(page().__shown, false, "Ledger page hidden")
  eq(snipe.__locked, true, "selected tab highlighted")
  eq(ledger.__alpha, 0.7, "other tab dimmed")
  local editor = find(function(f) return rawget(f, "inputs") end)
  editor:Show()
  eq(visible(editor), true, "editor open on Snipe")
  click(ledger)
  eq(visible(editor), false, "the editor hides with the Snipe page")
  editor:Hide()
  eq(page().__shown, true, "Ledger page shown")
  eq(snipePage().__shown, false, "Snipe page hidden")
  eq(ledger.__locked, true, "Ledger highlighted")
  eq(snipe.__locked, false, "Snipe not")
  eq(snipe.__alpha, 0.7, "Snipe dimmed")
  eq(count("QF.ledger"), 1, "one build on the switch")
  click(snipe)
  eq(snipePage().__shown, true, "back to Snipe")
  eq(count("QF.ledger"), 1, "Snipe builds no ledger")
end)

T("/qf ledger at the AH shows the Ledger tab docked; again hides the panel", function()
  QF.toggleLedger()
  eq(page().__shown, true, "Ledger tab")
  eq(QF.panel.__shown, true, "shown")
  eq(QF.panel.__points[1][2], G.AuctionHouseFrame, "still docked")
  eq(tab("Snipe").__enabled, true, "Snipe usable at the AH")
  QF.toggleLedger()
  eq(QF.panel.__shown, false, "hidden")
end)

T("/qf ledger with the AH closed floats the panel; opening the AH re-docks it", function()
  setAH(false)
  eq(QF.panel.__shown, false, "hidden with the AH")
  local builds = count("QF.ledger")
  QF.toggleLedger()
  local p = QF.panel
  eq(p.__shown, true, "floating ledger shown")
  eq(#p.__points, 1, "one anchor")
  eq(p.__points[1][1], "CENTER", "centered")
  eq(page().__shown, true, "on the Ledger tab")
  eq(count("QF.ledger"), builds + 1, "one build")
  local snipe = tab("Snipe")
  eq(snipe.__enabled, false, "Snipe disabled while floating")
  eq(snipe.tooltipText, "Open the auction house", "tooltip")
  eq(snipe.__motion, true, "a disabled tab still gets OnEnter, so the tooltip shows")
  eq(find(function(f) return f.__text == "Scan" end).__enabled, false, "no Scan away from the AH")
  eq(lastCall("Frame:SetClampRectInsets").args[4], -24, "the tabs are inside the clamp rect")
  assert(lastCall("Frame:SetMovable") and lastCall("Frame:RegisterForDrag"), "movable")
  assert(lastCall("Frame:SetClampedToScreen"), "clamped")
  local moves = count("Frame:StartMoving")
  p.__scripts.OnDragStart(p)
  eq(count("Frame:StartMoving"), moves + 1, "drags while floating")
  setAH(false) -- a close while floating
  eq(p.__shown, true, "the floating ledger stays until its X")
  setAH(true)
  eq(#p.__points, 1, "one anchor")
  eq(p.__points[1][1], "TOPLEFT", "docked")
  eq(p.__points[1][2], G.AuctionHouseFrame, "to AuctionHouseFrame")
  eq(p.__points[1][3], "TOPRIGHT", "right of it")
  eq(snipe.__enabled, true, "Snipe enabled again")
  eq(snipe.tooltipText, nil, "no tooltip")
  eq(page().__shown, true, "stays on the Ledger tab")
  p.__scripts.OnDragStart(p)
  eq(count("Frame:StartMoving"), moves + 1, "a docked panel does not move")
  setAH(false)
  eq(p.__shown, false, "a docked panel closes with the AH")
  QF.toggleLedger()
  eq(p.__points[1][1], "CENTER", "floats again")
  p:Hide() -- its X
  setAH(true)
  eq(snipePage().__shown, true, "opening the AH on a hidden panel shows Snipe")
  eq(p.__points[1][2], G.AuctionHouseFrame, "docked")
  click(tab("Ledger"))
end)

T("range: 7 days hides older flips and picks the 7-day cards; 30 days and All time widen both", function()
  eq(btn("7 days").__locked, true, "7 days selected first")
  eq(btn("30 days").__alpha, 0.7, "others dimmed")
  local r = shownRows()
  eq(#r, 2, "two flips sold within 7 days")
  eq(r[1].name.__text, "|cffffffffC|r  |cff808080farmed|r", "newest first, farmed suffix, white without a link")
  eq(r[2].name.__text, "|cffa335eeB|r", "B")
  eq(card("Realized profit"), RED .. "-1100c|r", "7-day profit, red with minus")
  eq(card("Win rate"), "0%", "win rate")
  eq(card("Median ROI"), "-52%", "median ROI")
  eq(card("Median hold"), "7.0 d", "median hold: B counts by its sale time")
  click(btn("30 days"))
  eq(btn("30 days").__locked, true, "30 days selected")
  eq(btn("7 days").__locked, false, "7 days not")
  eq(#shownRows(), 3, "A is within 30 days")
  eq(card("Realized profit"), RED .. "-650c|r", "30-day profit")
  eq(card("Win rate"), "50%", "30-day win rate")
  eq(card("Median ROI"), "-5%", "30-day ROI")
  eq(card("Median hold"), "3.5 d", "30-day hold")
  click(btn("All time"))
  r = shownRows()
  eq(#r, 4, "all four flips")
  eq(r[4].name.__text, "|cffffffffZ|r", "oldest last")
  eq(card("Realized profit"), RED .. "-450c|r", "all-time profit")
  eq(card("Win rate"), "67%", "all-time win rate")
  eq(card("Median ROI"), "43%", "all-time ROI")
  eq(card("Median hold"), "24.0 h", "all-time hold")
  click(btn("7 days"))
end)

T("range cut is exactly 7 and 30 days; 100g+ cells and the tied-up line show whole gold", function()
  local saved = db.log
  db.log = {
    ev(NOW - 31 * D, "buy", "W", { amt = 1502530 }), ev(NOW - 30.1 * D, "sold", "W", { amt = 3005060 }),
    ev(NOW - 31 * D, "buy", "X", { amt = 1 }), ev(NOW - 29.9 * D, "sold", "X", { amt = 2 }),
    ev(NOW - 8 * D, "buy", "Y", { amt = 1 }), ev(NOW - 7.1 * D, "sold", "Y", { amt = 2 }),
    ev(NOW - 8 * D, "buy", "V", { amt = 1 }), ev(NOW - 6.9 * D, "sold", "V", { amt = 2 }),
    ev(NOW - H, "buy", "U", { amt = 1502530 }),
  }
  click(btn("Flips"))
  click(btn("7 days"))
  eq(#shownRows(), 1, "6.9 d in, 7.1 d out")
  click(btn("30 days"))
  eq(#shownRows(), 3, "29.9 d in, 30.1 d out")
  click(btn("All time"))
  eq(cells(shownRows()[4]), "1500000c | 3000000c | " .. GREEN .. "+1500000c|r | 100% | 21.6 h | 0", "100g+ cells show whole gold")
  eq(text("Gold tied up"), "Gold tied up: 1500000c in 1 open lot", "tied-up line rounds")
  click(btn("Holding"))
  eq(cells(shownRows()[1]), "1500000c | 1.0 h | 0 | in bags", "Holding cost rounds")
  db.log = saved
  click(btn("Flips"))
  click(btn("7 days"))
end)

T("stat cards show '-' with no flips in range", function()
  local saved = db.log
  db.log = { ev(NOW - H, "buy", "G", { amt = 700 }) }
  click(btn("7 days"))
  eq(card("Realized profit"), GREEN .. "+0c|r", "zero is green with +")
  eq(card("Win rate"), "-", "no win rate")
  eq(card("Median ROI"), "-", "no ROI")
  eq(card("Median hold"), "-", "no hold")
  eq(text("Best:"), nil, "no best line")
  db.log = saved
  click(btn("7 days"))
end)

T("tied-up line, stale count and Last mail read", function()
  eq(text("Gold tied up"), "Gold tied up: 4260c in 3 open lots", "tied up")
  eq(text(RED .. "2 stale"), RED .. "2 stale|r" .. GREY .. " (over 7 days or posted 3+ times)|r", "stale in red")
  eq(text("Mail not read yet"), "Mail not read yet", "no mail read")
  db.mailReadAt = NOW - 14 * 60 - 30
  S.tick() -- the panel's 1 s ticker keeps the line current while the Ledger tab is visible
  eq(text("Last mail read"), "Last mail read 14 min ago", "minutes since the last inbox pass")
end)

T("Flips columns: Bought ('-' farmed), Sold, signed Profit, ROI, Held, Posts", function()
  click(btn("All time"))
  click(btn("Flips"))
  eq(btn("Flips").__locked, true, "Flips selected")
  local header = {}
  for _, f in ipairs(frames) do
    if f.__parent == list() and f.__type == "FontString" and f.__text and f.__text ~= "" then header[#header + 1] = f.__text end
  end
  eq(table.concat(header, ","), "Item,Bought,Sold,Profit,ROI,Held,Posts", "columns")
  local r = shownRows()
  eq(cells(r[1]), "- | 500c | " .. GREEN .. "+490c|r | - | 2.0 h | 1", "farmed C: no buy, no ROI")
  eq(cells(r[2]), "2000c | 1000c | " .. RED .. "-1100c|r | -52% | 7.0 d | 1", "loss B")
  eq(cells(r[3]), "1000c | 1500c | " .. GREEN .. "+450c|r | 43% | 1.0 h | 1", "A")
  eq(cells(r[4]), "100c | 300c | " .. GREEN .. "+200c|r | 200% | 24.0 h | 0", "Z")
end)

T("links: names, icons, borders and tooltips from the newest log link; white without one", function()
  local r = shownRows()
  eq(r[2].name.__text, "|cffa335eeB|r", "B coloured by its newest (cached) link")
  eq(r[2].icon.__tex, 2201, "icon from the newest link")
  eq(r[2].border.__vc[1], 0.6, "border tinted")
  eq(r[3].name.__text, "|cff0070ddA|r", "uncached link: the colour code in the link")
  eq(r[3].icon.__tex, 2100, "A icon")
  eq(r[1].icon.__tex, "Interface\\Icons\\INV_Misc_QuestionMark", "no link: a question mark")
  eq(r[1].border.__vc[1], 1, "white border")
  eq(QF.ledger().links.B, LINK_B, "QF.ledger().links: newest link per name")
  r[3].__scripts.OnEnter(r[3])
  eq(lastCall("GameTooltip:SetHyperlink").args[1], LINK_A, "tooltip from the link")
  eq(calls[#calls].name, "GameTooltip:Show", "shown")
  local n = count("GameTooltip:SetHyperlink")
  r[1].__scripts.OnEnter(r[1])
  eq(count("GameTooltip:SetHyperlink"), n, "no link, no item tooltip")
  eq(calls[#calls].name, "GameTooltip:Hide", "nothing to show")
  r[1].__scripts.OnLeave(r[1])
  eq(calls[#calls].name, "GameTooltip:Hide", "hidden on leave")
end)

T("Holding: oldest first, cost + deposits, held, posts, listed / in bags with a STALE tag", function()
  local builds = count("QF.ledger")
  click(btn("Holding"))
  eq(count("QF.ledger"), builds + 1, "view switch rebuilds once")
  eq(btn("Holding").__locked, true, "Holding selected")
  eq(btn("Flips").__locked, false, "Flips not")
  local r = shownRows()
  eq(#r, 3, "three open lots")
  eq(r[1].name.__text, "|cffffffffD|r", "D oldest")
  eq(cells(r[1]), "3000c | 8.0 d | 0 | in bags  |cffff8000STALE|r", "stale by age")
  eq(cells(r[2]), "560c | 2.0 d | 3 | listed  |cffff8000STALE|r", "stale by 3 posts; cost + deposits; 48 h as days")
  eq(cells(r[3]), "700c | 1.0 h | 0 | in bags", "fresh lot")
end)

T("Items: best first; Best and Worst lines, Worst hidden under 2 items", function()
  click(btn("Items"))
  local r = shownRows()
  eq(#r, 3, "three items, farmed excluded")
  eq(r[1].name.__text, "|cff0070ddA|r", "best")
  eq(cells(r[1]), "1 | " .. GREEN .. "+450c|r | 1", "A")
  eq(r[3].name.__text, "|cffa335eeB|r", "worst")
  eq(cells(r[3]), "1 | " .. RED .. "-1100c|r | 0", "B")
  eq(text("Best:"), "Best: |cff0070ddA|r " .. GREEN .. "+450c|r over 1 flip", "best line")
  eq(text("Worst:"), "Worst: |cffa335eeB|r " .. RED .. "-1100c|r over 1 flip", "worst line")
  local saved = db.log
  db.log = { ev(NOW - 2 * H, "buy", "A", { amt = 1 }), ev(NOW - H, "sold", "A", { amt = 3 }),
    ev(NOW - 2 * H, "buy", "A", { amt = 1 }), ev(NOW - H, "sold", "A", { amt = 3 }) }
  click(btn("Items"))
  eq(text("Best:"), "Best: |cffffffffA|r " .. GREEN .. "+4c|r over 2 flips", "plural")
  eq(text("Worst:"), nil, "no Worst line with one item")
  db.log = saved
  click(btn("Flips"))
end)

T("Export CSV: copy box with the CSV, highlighted and focused; Escape hides it", function()
  click(btn("Export CSV"))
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

T("refreshes create no frames, font strings or textures", function()
  local function created()
    local n = 0
    for _, c in ipairs(calls) do
      if c.name == "CreateFrame" or c.name:find(":Create") then n = n + 1 end
    end
    return n
  end
  local n, builds = created(), count("QF.ledger")
  click(btn("30 days"))
  click(btn("Holding"))
  click(btn("Items"))
  click(btn("Flips"))
  click(btn("7 days"))
  eq(count("QF.ledger"), builds + 5, "five refreshes")
  eq(created(), n, "nothing created")
end)

T("onLog refreshes only while the Ledger tab is visible", function()
  eq(page().__shown and QF.panel.__shown, true, "Ledger tab shown")
  local builds = count("QF.ledger")
  db.log[#db.log + 1] = ev(NOW - 60, "buy", "N", { amt = 5 })
  db.log[#db.log + 1] = ev(NOW - 30, "sold", "N", { amt = 9 })
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  eq(count("QF.ledger"), builds + 1, "one build on a log event while shown")
  eq(shownRows()[1].name.__text, "|cffffffffN|r", "new sale on top")
  click(tab("Snipe"))
  builds = count("QF.ledger")
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  eq(count("QF.ledger"), builds, "no build on the Snipe tab")
  click(tab("Ledger"))
  QF.panel:Hide()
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
