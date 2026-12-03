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
function M.SetSearchText(f, t) return S.buyTab end -- AuctionHouseFrameMixin's: true only in a Buy mode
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
function M.SetHeight(f, h) f.__h = h end
function M.SetSize(f, w, h) f.__w, f.__h = w, h or w end
function M.SetWidth(f, w) f.__w = w end
function M.SetTextColor(f, r, g, b) f.__tc = { r, g, b } end
function M.RegisterForClicks(f, ...) f.__clicks = { ... } end
function M.GetStringHeight() return 12 end -- one line of a small font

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
  ItemArmorSubclass = { Generic = 0, Cloth = 1, Leather = 2, Mail = 3, Plate = 4, Shield = 6 },
  InventoryType = { IndexHeadType = 1, IndexNeckType = 2, IndexShoulderType = 3, IndexChestType = 5, IndexWaistType = 6,
    IndexLegsType = 7, IndexFeetType = 8, IndexWristType = 9, IndexHandType = 10, IndexFingerType = 11, IndexTrinketType = 12,
    IndexCloakType = 16, IndexRobeType = 20, IndexHoldableType = 23 },
}
G.SOUNDKIT = { RAID_WARNING = 8959 }
G.ITEM_QUALITY_COLORS = { [2] = { hex = "|cff1eff00", r = 0.1, g = 1, b = 0 }, [3] = { hex = "|cff0070dd", r = 0, g = 0.4, b = 0.9 },
  [4] = { hex = "|cffa335ee", r = 0.6, g = 0.2, b = 0.9 } }
G.ChatFontNormal = { font = "ChatFontNormal" }
G.UIParent = newObj("Frame", "UIParent", nil, nil, "UIParent")

-- the v2 shell's reads (phase 2b): the screen, the panel's scale and its edges (none: it docks), text widths, focus
function M.SetScale(f, s) f.__scale = s end
function M.GetScale(f) return f.__scale or 1 end
function M.GetWidth(f) if f == G.UIParent then return 2133 end return f.__w end
function M.GetHeight(f) if f == G.UIParent then return 1200 end return f.__h end
function M.GetStringWidth(f) return #(tostring(rawget(f, "__text") or "")) * 6 end
function M.HasFocus() return false end
function M.IsEnabled(f) return f.__enabled end
G.C_CVar = { GetCVarBool = function() return true end } -- colour-blind mode: money in letters
G.CreateAtlasMarkup = function(a, w, h) return "|A:" .. a .. ":" .. h .. ":" .. w .. "|a" end
G.AuctionHouseFrame = newObj("Frame", "AuctionHouseFrame", nil, nil, "AuctionHouseFrame")
G.GameTooltip = newObj("Frame", "GameTooltip", nil, nil, "GameTooltip")

-- Any C_AuctionHouse call at all fails the "no restricted call / no query" test below.
G.C_AuctionHouse = setmetatable({}, { __index = function(_, k) return rec("C_AuctionHouse." .. k) end })
local function itemID(link) return tonumber(link:match("item:(%d+)")) end
G.C_Item = {
  GetItemQualityByID = rec("C_Item.GetItemQualityByID", function(link) return S.cached[itemID(link)] end),
  GetItemIconByID = rec("C_Item.GetItemIconByID", function(link) return 2000 + itemID(link) end),
  GetItemSubClassInfo = function() end, -- the search editor's armor type labels
  GetItemInfo = function(id) return S.names and S.names[id] end, -- the base name of a cached item
}
G.C_Timer = {
  After = rec("C_Timer.After"),
  NewTicker = rec("C_Timer.NewTicker", function(_, fn) S.tick = fn; return { Cancel = function() end } end),
}
local GLOBAL_FN = {
  CreateFrame = function(otype, name, parent, tpl)
    local o = newObj(otype, name, parent, tpl)
    if tpl == "BasicFrameTemplateWithInset" then -- the template's parts the addon uses
      o.TitleText, o.CloseButton = newObj("FontString", nil, o, nil, "TitleText"), newObj("Button", nil, o, nil, "CloseButton")
    end
    return o
  end,
  GetTime = function() return S.time end,
  GetMoney = function() return S.money end,
  IsShiftKeyDown = function() return S.shift end,
  GetMoneyString = function(c) assert(c >= 0, "GetMoneyString got a negative"); return c .. "c" end,
  GetBindingKey = function() end,
  print = function() end,
  date = function(fmt, t) assert(fmt == "%b %d %H:%M" or fmt == "%b %d", "date format " .. fmt); return "<" .. t .. ">" end, -- WoW's global date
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
local db = { log = {}, searches = {}, names = {}, opt = { cut = { F = 0.05, G = 0.15 }, dailyCap = 0, itemCap = 0, tiedCap = 0,
  size = 1, dock = true, sim = 3, sellDur = 2 } }
local QF = { db = db, ahOpen = false }
ns.QF = QF
local ahCallbacks = {}
QF.onAH = function(fn) ahCallbacks[#ahCallbacks + 1] = fn end
QF.onLog = setmetatable({}, { __call = function(t, fn) t[#t + 1] = fn end })
QF.onScanDone = setmetatable({}, { __call = function(t, fn) t[#t + 1] = fn end })
QF.onMarket = setmetatable({}, { __call = function(t, fn) t[#t + 1] = fn end })
QF.now = function() return NOW end
QF.house = function() return "F" end
QF.cut = function() return 0.05 end
QF.scanState = function() return { running = false, nextIn = 0 } end
QF.keyFromLink = function(link) return ns.Core.keyFromLink(link) end
QF.sfxOfKey = function(key) return S.sfxOf and key and S.sfxOf[key] end -- Data.lua's: a link key's learned suffix
QF.fixNames = function() end
QF.spentToday = function() return 0 end
QF.money = function(c, mode) return ns.Core.moneyText(c, mode) end -- Data.lua's, in colour-blind letters
QF.market = rec("QF.market", function(key) -- Data.lua's: v, ev, weight, history and the whole fair value table
  local v, ev = S.market and S.market[key], "Some" -- a number (Some evidence) or { v, ev }
  if type(v) == "table" then v, ev = v.v, v.ev end
  if v then return v, ev, 7, nil, { v = v, ev = ev, wm = 4, nm = 4, wo = 0, no = 0, ws = 0, ns = 0 } end
end)
QF.fairSources = function(f) return f.nm .. " similar items" end -- Data.lua's short form
QF.fairWhy = function() return "No price: no similar items, no history" end
QF.showPrice, QF.showSell = rec("QF.showPrice"), rec("QF.showSell") -- PriceUI.lua's and SellUI.lua's

load("Mail.lua")
local realLedger = QF.ledger
QF.ledger = rec("QF.ledger", function() -- S.extraOpen: one more open lot for a test, on the real build
  local r = realLedger()
  if S.extraOpen then
    local copy = {}
    for k, v in pairs(r) do copy[k] = v end
    copy.open = {}
    for i, x in ipairs(r.open) do copy.open[i] = x end
    copy.open[#copy.open + 1] = S.extraOpen
    return copy
  end
  return r
end)
load("Sniper.lua")
load("UI.lua")
load("LedgerUI.lua")

local function setAH(open)
  QF.ahOpen = open
  for _, fn in ipairs(ahCallbacks) do fn(open) end
end
local function link(id, name, q) return "|cnIQ" .. q .. ":|Hitem:" .. id .. "::::::::20:::::|h[" .. name .. "]|h|r" end
local LINK_A, LINK_B_OLD, LINK_B, LINK_E = link(100, "A", 3), link(200, "B", 2), link(201, "B", 4), link(300, "E", 2)
S.market = { ["300"] = 1000 } -- E has a market value, D (no link) and G (no link) none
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
  ev(NOW - 2 * D, "buy", "E", { amt = 500, link = LINK_E }),     -- 3 posts: stale, listed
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

local function tab(text) -- a tab of panel.tabBar by its label
  for _, b in pairs(QF.panel.tabBar.tabs) do if b.label.__text == text then return b end end
end
local function active(b) -- the active tab's label is 14 px gold
  for i = #calls, 1, -1 do
    if calls[i].self == b.label and calls[i].name:find(":SetFontObject$") then return calls[i].args[1] == "GameFontNormalMed3" end
  end
end
local function tipOf(f) -- f's tooltip text, or nil
  local n = #calls
  f.__scripts.OnEnter(f)
  for i = #calls, n + 1, -1 do if calls[i].name == "GameTooltip:SetText" then return calls[i].args[1] end end
end
local function pipsOn(p) -- the filled evidence squares: each square's edge texture last painted gold (1, 0.82, 0)
  local n = 0
  for _, q in ipairs(p.sq) do
    local e = find(function(x) return x.__parent == q and x.__type == "Texture" end)
    for i = #calls, 1, -1 do
      local c = calls[i]
      if c.self == e and c.name:find(":SetColorTexture$") then
        if c.args[1] == 1 and c.args[3] == 0 then n = n + 1 end
        break
      end
    end
  end
  return n
end
local function btn(text) return find(function(f) return f.__text == text and f.__template == "UIPanelButtonTemplate" end) end
local function page() return btn("Export CSV").__parent end
local function snipePage() return QF.ui.pages.snipe end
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
  for k = 2, 9 do t[#t + 1] = r.cells[k] and tostring(r.cells[k].__text) end -- cells start at 2, so # is unreliable
  return table.concat(t, " | ")
end
-- an accordion row: its shown detail lines, its marker, and its current top offset in the table
local function details(r)
  local t = {}
  for _, l in ipairs(r.lines) do if l.__shown then t[#t + 1] = l.__text end end
  return table.concat(t, "\n")
end
local function topY(r)
  for i = #r.__points, 1, -1 do if r.__points[i][1] == "TOPLEFT" then return r.__points[i][3] end end
end
local function openRows()
  local t = {}
  for i, r in ipairs(shownRows()) do if r.mark.__text == "-" then t[#t + 1] = i end end
  return table.concat(t, ",")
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
local CAPTION_SOLD = "Things you bought and sold. Profit is after the AH cut and every deposit you paid."
local LOFTY_BEAR, LOFTY_WOLF, LOFTY_OWL = link(400, "Lofty Legguards of the Bear", 2), link(401, "Lofty Legguards of the Wolf", 2),
  link(402, "Lofty Legguards of the Owl", 2)
S.names = { [400] = "Lofty Legguards", [401] = "Lofty Legguards", [402] = "Lofty Legguards" }
local PLUS, MINUS = "|cff5fe08f", "|cffff8a7a" -- signed money (phase 2b tokens)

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
  eq(m(999999), "99g 99s", "under 100g: gold and silver")
  eq(m(1000000), "100g", "100g")
  eq(m(12345678), "1,234g", "1,234g 56s 78c shows 1,234g")
  eq(m(1502530), "150g", "150g 25s 30c shows 150g")
  eq(sg(1502530), PLUS .. "+150g 25s|r", "a gain: gold and silver")
  eq(sg(-12345678), MINUS .. "-1,234g 56s|r", "a loss, sign kept")
  eq(QF.ui.exact(26969), "2g 69s 69c", "exact")
end)

T("tabs: our own buttons under the panel switch the pages; one ledger build per switch", function()
  local snipe, ledger = tab("Snipe"), tab("Ledger")
  assert(snipe and ledger, "two tabs on the panel")
  for _, b in ipairs({ snipe, ledger }) do
    eq(b.__template, nil, "plain button, not a PanelTemplates tab")
    eq(b.__name, nil, "no global name")
    eq(b.__parent, QF.panel.tabBar, "on our tab bar, under the bottom edge")
  end
  eq(snipePage().__shown, true, "Snipe page first")
  eq(page().__shown, false, "Ledger page hidden")
  eq(active(snipe), true, "selected tab gold")
  eq(active(ledger), false, "other tab not")
  local editor = find(function(f) return rawget(f, "inputs") end)
  editor:Show()
  eq(visible(editor), true, "editor open on Snipe")
  click(ledger)
  eq(visible(editor), false, "the editor hides with the Snipe page")
  editor:Hide()
  eq(page().__shown, true, "Ledger page shown")
  eq(snipePage().__shown, false, "Snipe page hidden")
  eq(active(ledger), true, "Ledger active")
  eq(active(snipe), false, "Snipe not")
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
  eq(tipOf(snipe), "Open the Auction House", "tooltip")
  eq(snipe.__motion, true, "a disabled tab still gets OnEnter, so the tooltip shows")
  eq(find(function(f) return f.__text == "Scan" end).__enabled, false, "no Scan away from the AH")
  eq(lastCall("Frame:SetClampRectInsets").args[4], -34, "the tab bar is inside the clamp rect (36 tall, 2 over the edge)")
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
  eq(tipOf(snipe), nil, "no tooltip")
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

-- Ledger v2 (docs/V2_PHASE2B_SPEC.md 10) ------------------------------------------------------------------------
local function cardOf(title) -- a card's value and caption
  local box = find(function(f) return f.__text == title and f.__type == "FontString" and rawget(f.__parent, "value") end).__parent
  local t = {}
  for _, f in ipairs(frames) do if f.__parent == box and f.__type == "FontString" and f.__text ~= title then t[#t + 1] = f end end
  return t[1].__text, t[2].__text, t[1]
end
local function view(label) click(btn(label)) end
local function heads() -- the shown table's header labels
  local t = {}
  for k = 1, 9 do if list().heads[k] then t[#t + 1] = list().heads[k].__text end end
  return table.concat(t, " | ")
end
local function shown(f) return visible(f) end

T("views: Sold flips, Unsold and Totals by item with their counts, captions and columns", function()
  eq(btn("Sold flips").__shown, true, "the three views")
  eq(btn("Sold flips").count.__text, "2", "Sold flips in 7 days: C, B")
  eq(btn("Unsold").count.__text, "3", "D, E, G")
  eq(btn("Totals by item").count.__text, "1", "B (the farmed C is left out)")
  eq(heads(), "Item | Paid | Sold for | Profit | Days held")
  eq(text("Things you bought and sold."), CAPTION_SOLD, "the Sold flips caption")
  view("Unsold")
  eq(heads(), "Item | Paid | Fair now | Profit at fair | Where")
  assert(text("Things you bought that haven't sold yet"):find("The date range doesn't apply here.", 1, true), "Unsold caption")
  view("Totals by item")
  eq(heads(), "Item (all suffixes) | Flips | Profit | Profit per day held")
  eq(text("Your profit per item"), "Your profit per item across all its flips (all suffixes together; open a row for each suffix).")
  for k, tipText in pairs({ [2] = "Sold flips of this item in the range",
    [4] = "Profit divided by the days you held it; a flip sold the same day counts as 1 day" }) do
    eq(tipOf(list().headTips[k]), tipText, "header tooltip " .. k)
  end
  view("Sold flips")
end)

T("range: Sold flips, Totals and the first three cards follow it; Unsold says Right now instead", function()
  eq(btn("7 days").__shown, true)
  eq(text("applies to Sold flips"), "applies to Sold flips and Totals by item", "what the range applies to")
  local v, sub = cardOf("Profit")
  eq(v, MINUS .. "-11s|r", "7 days: B's -1100"); eq(sub, "1 flip sold in 7 days")
  eq((cardOf("Typical flip")), MINUS .. "-11s|r", "the median of one")
  v, sub = cardOf("Sold at a profit")
  eq(v, "0 of 1"); eq(sub, "0%")
  click(btn("30 days"))
  v, sub = cardOf("Profit")
  eq(v, MINUS .. "-6s 50c|r", "A +450 and B -1100"); eq(sub, "2 flips sold in 30 days")
  eq((cardOf("Typical flip")), MINUS .. "-3s 25c|r", "the mean of the middle two")
  eq((cardOf("Sold at a profit")), "1 of 2")
  eq(btn("Sold flips").count.__text, "3", "C, B, A"); eq(btn("Totals by item").count.__text, "2", "A and B")
  click(btn("All time"))
  v, sub = cardOf("Profit")
  eq(v, MINUS .. "-4s 50c|r", "Z too"); eq(sub, "3 flips sold, all time")
  eq((cardOf("Typical flip")), PLUS .. "+2s|r", "the middle of -1100, 200, 450")
  eq(btn("Sold flips").count.__text, "4")
  view("Unsold")
  eq(visible(btn("7 days")), false, "no range on Unsold"); eq(visible(btn("All time")), false)
  eq(find(function(f) return f.__text == "Right now" end).__shown, true, "Right now in its place")
  eq(find(function(f) return f.__text == "Unsold is what you hold now; the range applies to the other two views." end).__shown, true)
  eq(btn("Unsold").count.__text, "3", "Unsold is the same in any range")
  view("Sold flips")
  eq(visible(btn("All time")), true, "the range comes back with its value")
  eq(btn("Sold flips").count.__text, "4", "still All time")
  click(btn("7 days"))
end)

T("cards: In unsold stock is always right now, amber over its cap with the cap in the caption", function()
  local v, sub, fs = cardOf("In unsold stock")
  eq(v, "42s 60c", "D 3000 + E 500 + 60 sunk + G 700"); eq(sub, "3 items · 2 stale", "D held 8 days, E posted 3 times")
  db.opt.tiedCap = 0.4 -- 40s in gold
  click(btn("30 days"))
  v, sub, fs = cardOf("In unsold stock")
  eq(sub, "3 items · 2 stale · of 40s 00c cap"); eq(fs.__tc and fs.__tc[1] > 0.9 and fs.__tc[3] < 0.4, true, "amber over the cap")
  db.opt.tiedCap = 1
  click(btn("7 days"))
  v, sub, fs = cardOf("In unsold stock")
  eq(fs.__tc[3] > 0.9, true, "white under the cap")
  db.opt.tiedCap = 0
end)

T("Sold flips: newest first, Paid ('farmed'), Sold for, signed Profit, Days held", function()
  local r = shownRows()
  local names = {}
  for i, x in ipairs(r) do names[i] = x.name.__text end
  eq(#r, 2, table.concat(names, ","))
  eq(r[1].name.__text, "|cffffffffC|r"); eq(cells(r[1]), "|cffc2bcb2farmed|r | 5s 00c | " .. PLUS .. "+4s 90c|r | under 1")
  eq(cells(r[2]), "20s 00c | 10s 00c | " .. MINUS .. "-11s|r | 7", "B: held 7 days")
end)

T("Unsold: oldest first; Paid, Fair now with pips or the No price chip, profit at fair with sunk, Where and Stale", function()
  view("Unsold")
  local r = shownRows()
  eq(#r, 3)
  eq(r[1].name.__text, "|cffffffffD|r"); eq(r[1].vchip.__shown, true, "no link: the No price chip"); eq(r[1].pips.__shown, false)
  r[1].vchip:set(40, "Very low") -- the Ledger's chip is made with no noun: a % on it is of fair value
  eq(tipOf(r[1].vchip), "Very low: 40% of fair value"); r[1].vchip:set(nil)
  eq(r[1].cells[4].__text, "|cffc2bcb2-|r", "no fair value: -"); eq(r[1].cells[5].__text, "In bags"); eq(r[1].badge.__shown, true, "8 days: Stale")
  eq(tipOf(r[1].badge), "Stale: held over 7 days or posted 3 or more times without selling.")
  eq(r[2].cells[3].__text, "10s 00c", "E's fair value"); eq(r[2].pips.__shown, true); eq(r[2].vchip.__shown, false)
  eq(pipsOn(r[2].pips), 2, "Some: 2 pips")
  S.market["300"] = { v = 1000, ev = "Thin" }
  view("Unsold")
  eq(pipsOn(shownRows()[2].pips), 1, "Thin: 1 pip")
  S.market["300"] = { v = 1000, ev = "Solid" }
  view("Unsold")
  eq(pipsOn(shownRows()[2].pips), 3, "Solid: 3 pips")
  S.market["300"] = 1000
  view("Unsold")
  r = shownRows()
  eq(r[2].cells[4].__text, PLUS .. "+3s 90c|r", "950 kept - (500 + 60 deposits lost)")
  eq(r[2].cells[5].__text, "Listed"); eq(r[2].where.__text, "posted 3×"); eq(r[2].badge.__shown, true, "posted 3 times: Stale")
  eq(r[3].cells[5].__text, "In bags"); eq(r[3].badge.__shown, false, "G: an hour old")
  local function bx(row) local p = row.badge.__points; return p[#p][1] .. " " .. p[#p][4] end
  eq(bx(r[1]), "LEFT -120", "Where reads left: Stale at the column start")
  eq(bx(r[2]), "LEFT " .. (-120 + #r[2].where.__text * 6 + 6), "6 px after posted 3x (6 px a byte in the mock)")
  -- a listed ask under 90% of fair: "below fair value" instead of the posts
  db.log[#db.log + 1] = ev(NOW - 50, "post", "G", { dep = 5, amt = 899 })
  db.log[#db.log + 1] = ev(NOW - 40, "post", "G2", { dep = 5, amt = 1 }) -- farmed, unnamed link: no price
  S.market["9"] = 1000
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  r = shownRows()
  eq(r[3].cells[5].__text, "Listed 8s 99c", "G now listed at its ask")
  db.log[#db.log], db.log[#db.log - 1] = nil, nil
  S.market["9"] = nil
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  view("Sold flips")
end)

T("Unsold: below fair value under 90% of it; at 90% the posts", function()
  local lot = { name = "E", buyT = NOW - D, cost = 500, sunk = 0, posts = 2, posted = true, ask = 899 }
  S.extraOpen = lot
  view("Unsold")
  local r = shownRows()
  eq(r[#r].where.__text, "|cffe8b45abelow fair value|r", "899 of 1000: under 90%")
  lot.ask = 900
  view("Unsold")
  eq(shownRows()[#shownRows()].where.__text, "posted 2×", "900 is 90%")
  lot.posts = 1
  view("Unsold")
  eq(shownRows()[#shownRows()].where.__text, "", "posted once: no count")
  S.extraOpen = nil
  view("Sold flips")
end)

T("Totals by item: one row per base item from the range's flips, suffixes merged, days and profit per day", function()
  db.log[#db.log + 1] = ev(NOW - 3 * D, "buy", "Lofty Legguards of the Bear", { amt = 1000, link = LOFTY_BEAR })
  db.log[#db.log + 1] = ev(NOW - 2 * D - 10, "sold", "Lofty Legguards of the Bear", { amt = 1300 })
  db.log[#db.log + 1] = ev(NOW - 2 * D, "buy", "Lofty Legguards of the Wolf", { amt = 1000, link = LOFTY_WOLF })
  db.log[#db.log + 1] = ev(NOW - 2 * D + H, "sold", "Lofty Legguards of the Wolf", { amt = 1900 })
  db.log[#db.log + 1] = ev(NOW - 60 * D, "buy", "Lofty Legguards of the Owl", { amt = 1000, link = LOFTY_OWL }) -- outside the range
  db.log[#db.log + 1] = ev(NOW - 59 * D, "sold", "Lofty Legguards of the Owl", { amt = 9000 })
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  view("Totals by item")
  local r = shownRows()
  eq(#r, 2, "Lofty Legguards and B")
  eq(r[1].name.__text:find("Lofty Legguards|r", 1, true) ~= nil, true, "the base name: " .. tostring(r[1].name.__text))
  eq(cells(r[1]), "2 | " .. PLUS .. "+12s|r | " .. PLUS .. "+6s|r",
    "2 flips, 300 + 900, each sold within a day (1 + 1 days): 1200 / 2")
  click(r[1])
  eq(details(r[1]), "of the Wolf · 1 flip · " .. PLUS .. "+9s|r\nof the Bear · 1 flip · " .. PLUS .. "+3s|r",
    "a line per suffix, most profit first (not by name)")
  eq(r[1].market.__shown, true, "Price check > on line 1")
  click(r[1].market)
  eq(lastCall("QF.showPrice").args[1].name, "Lofty Legguards of the Wolf", "Price check > opens the most profitable suffix")
  click(r[1])
  -- more than 4 suffixes: the 4th line sums the rest
  local n, id = #db.log, 410
  for s, p in pairs({ Fox = 500, Boar = 200, Eagle = 400, Owl = 100 }) do
    local name = "Lofty Legguards of the " .. s
    id = id + 1
    S.names[id] = "Lofty Legguards"
    db.log[#db.log + 1] = ev(NOW - 3 * D, "buy", name, { amt = 1000, link = link(id, name, 2) })
    db.log[#db.log + 1] = ev(NOW - 2 * D, "sold", name, { amt = 1000 + p })
  end
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  r = shownRows()
  click(r[1])
  eq(details(r[1]), "of the Wolf · 1 flip · " .. PLUS .. "+9s|r\nof the Fox · 1 flip · " .. PLUS .. "+5s|r\nof the Eagle · 1 flip · "
    .. PLUS .. "+4s|r\n3 more suffixes · " .. PLUS .. "+6s|r", "Bear 300, Boar 200 and Owl 100 in one line")
  click(r[1])
  for _ = n + 1, #db.log do db.log[#db.log] = nil end
  for i = 411, id do S.names[i] = nil end
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  click(btn("All time"))
  eq(shownRows()[1].cells[2].__text, "3", "All time: the Owl flip joins")
  click(btn("7 days"))
  for _ = 1, 6 do db.log[#db.log] = nil end
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  view("Sold flips")
end)

T("Totals by item: the client's base name keeps a plain \"Robe of Power\" whole, not a suffix of Robe", function()
  S.names[403], S.names[404] = "Robe of Power", "Robe of Wisdom"
  local n = #db.log
  db.log[n + 1] = ev(NOW - 3 * D, "buy", "Robe of Power", { amt = 1000, link = link(403, "Robe of Power", 2) })
  db.log[n + 2] = ev(NOW - 2 * D, "sold", "Robe of Power", { amt = 1900 })
  db.log[n + 3] = ev(NOW - 3 * D, "buy", "Robe of Wisdom", { amt = 1000, link = link(404, "Robe of Wisdom", 2) })
  db.log[n + 4] = ev(NOW - 2 * D, "sold", "Robe of Wisdom", { amt = 1300 })
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  view("Totals by item")
  local flips = {}
  for _, r in ipairs(shownRows()) do flips[r.name.__text:match("^|c%x%x%x%x%x%x%x%x(.-)|r$") or r.name.__text] = r.cells[2].__text end
  eq(flips["Robe of Power"], "1", "its own row"); eq(flips["Robe of Wisdom"], "1", "its own row"); eq(flips.Robe, nil, "not merged as Robe")
  for _ = 1, 4 do db.log[#db.log] = nil end
  S.names[403], S.names[404] = nil, nil
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  view("Sold flips")
end)

T("accordion: one row open at a time, remembered by record; Sold flips 2 lines, Unsold 4, Totals one per suffix", function()
  local r = shownRows()
  eq(openRows(), "", "all closed"); eq(r[1].mark.__text, "+")
  click(r[2])
  eq(openRows(), "2")
  eq(details(r[2]), "Bought <" .. (NOW - 9 * D) .. "> for 20s 00c · sold <" .. (NOW - 2 * D) .. "> · the mail paid 10s 00c (after the cut)\n"
    .. "Deposits 1s 00c · posted once · held 7.0 days", "Sold flips: the buy, the sale and the mail; deposits, posts, held")
  eq(r[2].market.__shown, true, "Price check > after line 2"); eq(r[2].sell.__shown, false)
  click(r[1])
  eq(openRows(), "1", "one open at a time")
  eq(details(r[1]):find("^Farmed: no buy recorded · sold <", 1) ~= nil, true, "farmed")
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  eq(openRows(), "1", "a refresh keeps it open by its record")
  click(btn("30 days"))
  eq(openRows(), "", "a range change closes it")
  click(shownRows()[1])
  view("Unsold")
  eq(openRows(), "", "a view change closes it")
  r = shownRows()
  click(r[2])
  eq(details(r[2]), "Bought <" .. (NOW - 2 * D) .. "> for 5s 00c · posted 3 times, now listed\n"
    .. "Deposits lost so far 60c · break-even now 5s 90c\nFair value 10s 00c, Some evidence: 4 similar items\n"
    .. "Stale: try about 10s 00c, or relist where it sells.", "Unsold: 4 lines")
  eq(r[2].market.__shown, true); eq(r[2].sell.__shown, false, "listed: no Sell >")
  click(r[1])
  eq(details(r[1]), "Bought <" .. (NOW - 8 * D) .. "> for 30s 00c · in your bags, not listed now\n"
    .. "Deposits lost so far 0c · break-even now 31s 58c\nNo price: no link for this item yet\nStale: relist where it sells.")
  eq(r[1].sell.__shown, true, "in bags: Sell >")
  click(r[1])
  click(btn("7 days"))
  view("Sold flips")
end)

T("a view change closes the open row: back on Sold flips none is open", function()
  view("Sold flips")
  click(shownRows()[1])
  eq(openRows(), "1")
  view("Unsold")
  view("Sold flips")
  eq(openRows(), "", "closed by the view change")
end)

T("an open sold row's money is exact, the table's is not: the mail paid 234g 56s 78c in a 234g cell", function()
  local n = #db.log
  db.log[n + 1] = ev(NOW - 3 * H, "buy", "Rich", { amt = 2000000 })
  db.log[n + 2] = ev(NOW - 2 * H, "sold", "Rich", { amt = 2345678 })
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  view("Sold flips")
  local r = shownRows()[1]
  eq(r.cells[3].__text, "234g", "Sold for: whole gold from 100g up")
  click(r)
  assert(details(r):find(" · the mail paid 234g 56s 78c (after the cut)", 1, true), details(r))
  click(r)
  db.log[n + 2], db.log[n + 1] = nil, nil
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
end)

T("Totals by item: suffixes merge on the name while the client hasn't cached the item yet (after login)", function()
  local names, n = S.names, #db.log
  S.names = {} -- GetItemInfo returns nothing yet
  db.log[n + 1] = ev(NOW - 3 * D, "buy", "Lofty Legguards of the Bear", { amt = 1000, link = LOFTY_BEAR })
  db.log[n + 2] = ev(NOW - 2 * D - 10, "sold", "Lofty Legguards of the Bear", { amt = 1300 })
  db.log[n + 3] = ev(NOW - 2 * D, "buy", "Lofty Legguards of the Wolf", { amt = 1000, link = LOFTY_WOLF })
  db.log[n + 4] = ev(NOW - 2 * D + H, "sold", "Lofty Legguards of the Wolf", { amt = 1900 })
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  view("Totals by item")
  local lofty = {}
  for _, r in ipairs(shownRows()) do if r.name.__text:find("Lofty", 1, true) then lofty[#lofty + 1] = r end end
  eq(#lofty, 1, "one row for both suffixes")
  eq(lofty[1].name.__text:find("Lofty Legguards|r", 1, true) ~= nil, true, "named by the base: " .. lofty[1].name.__text)
  eq(lofty[1].cells[2].__text, "2")
  for i = n + 4, n + 1, -1 do db.log[i] = nil end
  S.names = names
  for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  view("Sold flips")
end)

T("an empty ledger: Typical flip reads -, each view says it is empty in its own words", function()
  local log = db.log
  db.log = {}
  view("Sold flips")
  eq((cardOf("Typical flip")), "-", "no flips: -")
  eq(list().empty.__shown, true); eq(list().empty.__text, "No sold flips in this range yet: buy in Snipe, post it in Sell, then open a mailbox to book the sale.")
  view("Unsold")
  eq(list().empty.__shown, true); eq(list().empty.__text, "Nothing unsold. What you buy at the Auction House shows here until it sells.")
  view("Totals by item")
  eq(list().empty.__shown, true); eq(list().empty.__text, "No sold flips in this range yet: buy in Snipe, post it in Sell, then open a mailbox to book the sale.")
  db.log = log
  view("Sold flips")
  eq(list().empty.__shown, false, "rows again")
end)

T("Unsold line 4: below cost, below fair value, listed at a share of fair, in your bags", function()
  local base = { name = "E", buyT = NOW - D, cost = 500, sunk = 0, posts = 1, posted = true, ask = 1200 }
  local function line4(lot)
    S.extraOpen = lot
    view("Unsold")
    local r = shownRows()[#shownRows()]
    click(r)
    local t, sell = r.lines[4].__text, r.sell.__shown
    click(r)
    return t, sell
  end
  eq(line4(base), "Listed at 120% of fair value.")
  base.ask = 800
  eq(line4(base), "Below fair value: listed at 80% of fair value.")
  base.cost = 990
  eq(line4(base), "Below cost: fair value 10s 00c is under what you paid; selling at fair loses about 40c.", "950 kept, 990 paid")
  base.cost, base.posted, base.ask = 500, false, nil
  local t, sell = line4(base)
  eq(t, "In your bags: post it from the Sell tab."); eq(sell, true)
  S.extraOpen = nil
  view("Sold flips")
end)

T("Price check > and Sell > call their functions and send nothing; rows answer the left and right buttons", function()
  local r = shownRows()
  click(r[2])
  local n = count("QF.showPrice")
  click(r[2].market)
  eq(count("QF.showPrice"), n + 1); eq(lastCall("QF.showPrice").args[1].name, "B", "the row's item")
  click(r[2])
  local open = r[2].__parent.open
  r[2].__scripts.OnClick(r[2], "RightButton", false) -- 280: as Price check >, the accordion untouched
  eq(count("QF.showPrice"), n + 2); eq(lastCall("QF.showPrice").args[1].name, "B", "right-click: the row's item")
  eq(r[2].__parent.open, open, "right-click: no row opened or closed")
  S.shift = true -- 281: Shift + left-click fills Blizzard's box (here SetSearchText says no), no row opened
  click(r[2])
  eq(r[2].__parent.open, open, "Shift: no row opened or closed"); eq(count("QF.showPrice"), n + 2)
  eq(lastCall("GameTooltip:SetText").args[1], "Open Blizzard's Buy tab first")
  local it = lastCall("QF.showPrice").args[1] -- B's item as the right-click gave it: its link key
  local id = ns.Core.itemIDFromKey(it.key)
  S.buyTab, S.names[id], S.sfxOf = true, "Bee Belt", { [it.key] = "of the Bear" } -- 289: the key's suffix
  click(r[2])
  eq(lastCall("AuctionHouseFrame:SetSearchText").args[1], "Bee Belt of the Bear", "Shift: the base name and the key's suffix")
  S.sfxOf = nil -- the key's suffix not learned: the base name
  click(r[2])
  eq(lastCall("AuctionHouseFrame:SetSearchText").args[1], "Bee Belt", "Shift, suffix not learned: the base name")
  S.shift, S.buyTab, S.names[id] = false, nil, nil
  view("Unsold")
  r = shownRows()
  S.shift, S.buyTab = true, true -- D has no link, so no item id: the row's own name goes in Blizzard's box
  local s0 = count("AuctionHouseFrame:SetSearchText")
  click(r[1])
  eq(count("AuctionHouseFrame:SetSearchText"), s0 + 1, "Shift, no item id: Blizzard's box filled")
  eq(lastCall("AuctionHouseFrame:SetSearchText").args[1], "D", "Shift, no item id: the row's name")
  eq(lastCall("GameTooltip:SetText").args[1], "Press Search in Blizzard's Buy tab")
  S.shift, S.buyTab = false, nil
  click(r[1])
  click(r[1].sell)
  eq(lastCall("QF.showSell").args[1], "D", "Sell > puts it on top of Sell")
  click(r[1])
  for _, t in ipairs({ "sold", "unsold", "totals" }) do
    for _, row in ipairs(find(function(f) return rawget(f, "rows") and f.__parent == page() and f.__shown end).rows) do
      eq(table.concat(row.__clicks or {}, ","), "LeftButtonUp,RightButtonUp", "left and right buttons (280)")
    end
  end
  view("Sold flips")
end)

T("best and worst: non-farmed flips inside the range only", function()
  eq(text("Best: "), "Best: |cffa335eeB|r " .. MINUS .. "-11s|r", "7 days: one flip, no Worst")
  click(btn("30 days"))
  eq(text("Best: "), "Best: |cff0070ddA|r " .. PLUS .. "+4s 50c|r · Worst: |cffa335eeB|r " .. MINUS .. "-11s|r")
  click(btn("All time"))
  eq(text("Best: "), "Best: |cff0070ddA|r " .. PLUS .. "+4s 50c|r · Worst: |cffa335eeB|r " .. MINUS .. "-11s|r", "Z's +200 is neither")
  click(btn("7 days"))
end)

T("no ROI, Holding or Items on screen; text never below 12 px", function()
  for _, v in ipairs({ "Sold flips", "Unsold", "Totals by item" }) do
    view(v)
    click(shownRows()[1])
    for _, f in ipairs(frames) do
      if f.__type == "FontString" and visible(f) and under(f, page()) and type(f.__text) == "string" then
        for _, w in ipairs({ "ROI", "Holding", "%f[%a]Items%f[%A]", "Median" }) do
          assert(not f.__text:find(w), w .. " on screen: " .. f.__text)
        end
      end
    end
    click(shownRows()[1])
  end
  for _, c in ipairs(calls) do
    if c.name:find(":SetFontObject$") and under(c.self, page()) then
      assert(not tostring(c.args[1]):find("Small"), "a small font in the Ledger: " .. tostring(c.args[1]))
    end
  end
  view("Sold flips")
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
  click(btn("Unsold"))
  click(btn("Totals by item"))
  click(btn("Sold flips"))
  click(btn("7 days"))
  eq(count("QF.ledger"), builds + 5, "five refreshes")
  eq(created(), n, "nothing created")
  click(btn("All time"))
  for _, v in ipairs({ "Sold flips", "Unsold", "Totals by item" }) do -- open, switch, close, scroll and refresh with a row open
    click(btn(v))
    local t = list()
    click(t.rows[1]); click(t.rows[2]); click(t.rows[2]); click(t.rows[1])
    t.__scripts.OnMouseWheel(t, -1); t.__scripts.OnMouseWheel(t, 1)
    for _, fn in ipairs(QF.onLog) do fn(db.log[#db.log]) end
  end
  click(btn("Sold flips"))
  click(btn("7 days"))
  eq(created(), n, "nothing created by opening, closing or scrolling rows")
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
    assert(not c.name:find("^AuctionHouseFrame:") or c.name == "AuctionHouseFrame:IsShown" or c.name == "AuctionHouseFrame:SetSearchText",
      "called " .. c.name) -- DECISION 281
  end
end)

print(("glue_ledger_ui_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
