local _, ns = ...
local QF = ns.QF
local ui = QF.ui

-- The Ledger tab of the panel (UI.lua builds the panel and calls ui.buildLedger once).
local TPL = "BasicFrameTemplateWithInset"
local DAY = 86400
local RANGES = { { 7, "7 days" }, { 30, "30 days" }, { false, "All time" } }
-- key, label, rows, row height, two-line rows (flips: the long names get the whole top line)
local VIEWS = { { "flips", "Flips", 9, 28, true }, { "holding", "Holding", 11, 22 }, { "items", "Items", 11, 22 } }
local M, GREY, RED = ui.MONEY, ui.GREY, ui.RED
local COLS = {
  flips = { { "Item" }, { "Bought", M }, { "Sold", M }, { "Profit", M + 6 }, { "ROI", 34 }, { "Held", 40 }, { "Posts", 30 } },
  holding = { { "Item" }, { "Cost", M }, { "Held", 40 }, { "Posts", 30 }, { "Status", 92 } },
  items = { { "Item" }, { "Flips", 40 }, { "Profit", M + 6 }, { "Won", 40 } },
}

local page, copy, mailText, tiedText, staleText, bestText, worstText
local cards, rangeBtns, viewBtns, tables, rows = {}, {}, {}, {}, {}
local range, view, now, led = 1, "flips", 0, nil -- range: an index into RANGES

local money, signed = ui.money, ui.signed
local function pct(x) return x and ("%d%%"):format(math.floor(x * 100 + 0.5)) or "-" end
local function hold(s)
  if not s then return "-" end
  return s < 48 * 3600 and ("%.1f h"):format(s / 3600) or ("%.1f d"):format(s / DAY)
end

-- Ledger rows know only a name; the newest log link for it gives the icon, colour and tooltip.
local function quality(link)
  return link and (C_Item.GetItemQualityByID(link) or tonumber(link:match("|cnIQ(%d)")))
end
local function item(r, name, suffix)
  local link = led.links[name]
  ui.setItem(r, name, quality(link), link and C_Item.GetItemIconByID(link), suffix)
end
local function colored(name)
  local c = ITEM_QUALITY_COLORS[quality(led.links[name])]
  return (c and c.hex or "|cffffffff") .. name .. "|r"
end

local FILL = {
  flips = function(r, f)
    item(r, f.name, f.farmed and ("  " .. GREY .. "farmed|r"))
    local c = r.cells
    c[2]:SetText(f.farmed and "-" or money(f.cost))
    c[3]:SetText(money(f.net))
    c[4]:SetText(signed(f.profit))
    c[5]:SetText(f.farmed and "-" or pct(f.roi)) -- farmed: profit over deposits says nothing
    c[6]:SetText(hold(f.held))
    c[7]:SetText(f.posts)
  end,
  holding = function(r, lot)
    local stale = now - lot.buyT > 7 * DAY or lot.posts >= 3 -- as Ledger.openStats counts them
    item(r, lot.name)
    local c = r.cells
    c[2]:SetText(money(lot.cost + lot.sunk))
    c[3]:SetText(hold(now - lot.buyT))
    c[4]:SetText(lot.posts)
    c[5]:SetText((lot.posted and "listed" or "in bags") .. (stale and "  |cffff8000STALE|r" or ""))
  end,
  items = function(r, it)
    item(r, it.name)
    r.cells[2]:SetText(it.n)
    r.cells[3]:SetText(signed(it.profit))
    r.cells[4]:SetText(it.wins)
  end,
}

local function tip(x)
  local link = led.links[x.name]
  if link then GameTooltip:SetHyperlink(link) end
  return link ~= nil
end

local function mailLine()
  local at = QF.db.mailReadAt
  mailText:SetText(at and ("Last mail read " .. math.floor((QF.now() - at) / 60) .. " min ago") or "Mail not read yet")
end

local function refresh()
  led, now = QF.ledger(), QF.now()
  local days = RANGES[range][1]
  local s = days == 7 and led.s7 or days == 30 and led.s30 or led.sAll
  cards[1]:SetText(signed(s.profit))
  cards[2]:SetText(pct(s.winRate))
  cards[3]:SetText(pct(s.medianROI))
  cards[4]:SetText(hold(s.medianHold))
  local h = led.hold
  tiedText:SetText("Gold tied up: " .. money(h.tiedUp) .. " in " .. ui.plural(h.lots, "open lot"))
  staleText:SetText((h.stale > 0 and RED or GREY) .. h.stale .. " stale|r" .. GREY .. " (over 7 days or posted 3+ times)|r")
  mailLine()
  rows.flips = {} -- newest sale first, sold within the range (the cut Ledger.summary uses)
  for i = #led.flips, 1, -1 do
    local f = led.flips[i]
    if not days or f.sellT > now - days * DAY then rows.flips[#rows.flips + 1] = f end
  end
  rows.holding, rows.items = led.open, led.items
  local best, worst, n = led.items[1], led.items[#led.items], #led.items
  bestText:SetText(best and ("Best: " .. colored(best.name) .. " " .. signed(best.profit) .. " over " .. ui.plural(best.n, "flip")) or "")
  worstText:SetText(n >= 2 and ("Worst: " .. colored(worst.name) .. " " .. signed(worst.profit) .. " over " .. ui.plural(worst.n, "flip")) or "")
  ui.pick(rangeBtns, range)
  ui.pick(viewBtns, view)
  for k, t in pairs(tables) do t:SetShown(k == view) end
  tables[view].refresh()
end

local function export()
  if not copy then
    copy = CreateFrame("Frame", nil, page, TPL)
    copy:SetFrameStrata("DIALOG")
    copy:SetSize(500, 300)
    copy:SetPoint("CENTER")
    copy:EnableMouse(true)
    ui.label(copy, "Press Ctrl+C to copy, then paste into a spreadsheet.", "GameFontHighlight"):SetPoint("TOP", 0, -5)
    local sf = CreateFrame("ScrollFrame", nil, copy, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 12, -32)
    sf:SetPoint("BOTTOMRIGHT", -32, 12)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFontObject(ChatFontNormal)
    eb:SetWidth(450)
    eb:SetScript("OnEscapePressed", function() copy:Hide() end)
    sf:SetScrollChild(eb)
    copy.edit = eb
  end
  copy.edit:SetText(QF.ledger().csv())
  copy:Show()
  copy.edit:HighlightText()
  copy.edit:SetFocus()
end

-- A stat card: a small inset with a gold title over a white value; returns the value.
local function card(title, x, w)
  local box = ui.inset(page)
  box:SetPoint("TOPLEFT", x, -86)
  box:SetSize(w, 46)
  ui.label(box, title, "GameFontNormalSmall"):SetPoint("TOPLEFT", 8, -8)
  local v = ui.line(box, "GameFontHighlightLarge", w - 16)
  v:SetPoint("TOPLEFT", 8, -22)
  return v
end

function ui.buildLedger(p)
  page = p
  for i, rg in ipairs(RANGES) do
    rangeBtns[i] = ui.button(p, rg[2], 72, function() range = i; refresh() end)
    rangeBtns[i]:SetPoint("TOPLEFT", 10 + (i - 1) * 76, -58)
  end
  mailText = ui.label(p, "", "GameFontDisableSmall")
  mailText:SetPoint("TOPRIGHT", -14, -64)
  cards[1] = card("Realized profit", 10, 180)
  cards[2] = card("Win rate", 196, 114)
  cards[3] = card("Median ROI", 316, 114)
  cards[4] = card("Median hold", 436, 114)
  staleText = ui.label(p, "", "GameFontHighlightSmall")
  staleText:SetPoint("TOPRIGHT", -14, -142)
  tiedText = ui.line(p, "GameFontHighlight") -- ends in "..." before the stale text at extreme values
  tiedText:SetPoint("TOPLEFT", 14, -140)
  tiedText:SetPoint("TOPRIGHT", staleText, "TOPLEFT", -8, 2)
  for i, v in ipairs(VIEWS) do
    local b = ui.button(p, v[2], 72, function()
      view, tables[v[1]].offset = v[1], 0
      refresh()
    end, 20)
    b:SetPoint("TOPLEFT", 10 + (i - 1) * 76, -160)
    viewBtns[v[1]] = b
    tables[v[1]] = ui.makeTable(p, { cols = COLS[v[1]], rows = v[3], h = v[4], two = v[5], icon = 18, fill = FILL[v[1]], tip = tip,
      items = function() return rows[v[1]] end })
    tables[v[1]]:SetPoint("TOPLEFT", 10, -186)
    tables[v[1]]:SetPoint("TOPRIGHT", -10, -186)
  end
  bestText = ui.line(p, "GameFontHighlightSmall", 420)
  bestText:SetPoint("BOTTOMLEFT", 14, 32)
  worstText = ui.line(p, "GameFontHighlightSmall", 420)
  worstText:SetPoint("BOTTOMLEFT", 14, 16)
  ui.button(p, "Export CSV", 100, export):SetPoint("BOTTOMRIGHT", -10, 16)
  p:SetScript("OnShow", refresh)
end

ui.onTick = function() if page and page:IsVisible() then mailLine() end end
QF.onLog(function() if page and page:IsVisible() then refresh() end end)
