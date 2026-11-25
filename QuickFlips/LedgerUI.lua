local _, ns = ...
local QF = ns.QF
local ui = QF.ui

local TPL = "BasicFrameTemplateWithInset"
local DAY = 86400
local MODES = { { "flips", "Flips" }, { "holding", "Holding" }, { "items", "Items" } }

local frame, list, copy
local lines, modeBtns = {}, {}
local mode, rows, now = "flips", {}, 0

-- GetMoneyString takes no negatives, so the sign is added here.
local function money(c) return GetMoneyString(c, true) end
local function signed(c) return (c < 0 and "-" or "+") .. money(math.abs(c)) end
local function colored(c) return (c < 0 and "|cffff4040" or "|cff40ff40") .. signed(c) .. "|r" end
local function pct(x) return x and ("%d%%"):format(math.floor(x * 100 + 0.5)) or "-" end
local function hold(s)
  if not s then return "-" end
  return s < 48 * 3600 and ("%.1f h"):format(s / 3600) or ("%.1f d"):format(s / DAY)
end
local function posts(n) return n .. (n == 1 and " post" or " posts") end

local FILL = {
  flips = function(r, f)
    r.text:SetText(f.name .. (f.farmed and "  |cff808080farmed|r" or ""))
    r.sub:SetText(colored(f.profit) .. " · ROI " .. pct(f.roi) .. " · held " .. hold(f.held) .. " · "
      .. posts(f.posts) .. " · " .. date("%b %d", f.sellT))
  end,
  holding = function(r, lot)
    local stale = now - lot.buyT > 7 * DAY or lot.posts >= 3
    r.text:SetText(lot.name .. (stale and "  |cffff8000STALE|r" or ""))
    r.sub:SetText("cost " .. money(lot.cost + lot.sunk) .. " · held " .. hold(now - lot.buyT) .. " · "
      .. posts(lot.posts) .. " · " .. (lot.posted and "listed" or "in bags"))
  end,
  items = function(r, it)
    r.text:SetText(it.name)
    r.sub:SetText(it.n .. " flips · " .. signed(it.profit) .. " · " .. it.wins .. " won")
  end,
}

local function period(name, s)
  return name .. ": " .. signed(s.profit) .. " · " .. s.n .. " flips · " .. pct(s.winRate) .. " won · ROI "
    .. pct(s.medianROI) .. " · held " .. hold(s.medianHold)
end

local function refresh()
  local led = QF.ledger()
  now = QF.now()
  lines[1]:SetText(period("Last 7 days", led.s7))
  lines[2]:SetText(period("Last 30 days", led.s30))
  lines[3]:SetText(period("All time", led.sAll))
  local h = led.hold
  lines[4]:SetText("Holding: " .. h.lots .. " items · " .. money(h.tiedUp) .. " tied up · " .. h.stale .. " stale")
  if mode == "flips" then -- r.flips is in sell order; show the newest sale first
    rows = {}
    for i = #led.flips, 1, -1 do rows[#rows + 1] = led.flips[i] end
  else
    rows = mode == "holding" and led.open or led.items
  end
  for k, b in pairs(modeBtns) do b:SetEnabled(k ~= mode) end
  list.refresh()
end

local function export()
  if not copy then
    copy = CreateFrame("Frame", nil, frame, TPL)
    copy:SetFrameStrata("DIALOG")
    copy:SetSize(500, 300)
    copy:SetPoint("CENTER")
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

local function create()
  frame = CreateFrame("Frame", nil, UIParent, TPL)
  frame:SetSize(560, 480)
  frame:SetPoint("CENTER")
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetClampedToScreen(true)
  ui.label(frame, "QuickFlips ledger", "GameFontHighlight"):SetPoint("TOP", 0, -5)
  for i = 1, 4 do
    lines[i] = ui.label(frame, "", "GameFontHighlight")
    lines[i]:SetPoint("TOPLEFT", 14, -34 - (i - 1) * 18)
  end
  for i, m in ipairs(MODES) do
    local b = ui.button(frame, m[2], 80, function()
      mode, list.offset = m[1], 0
      refresh()
    end)
    b:SetPoint("TOPLEFT", 10 + (i - 1) * 84, -110)
    modeBtns[m[1]] = b
  end
  ui.button(frame, "Export", 80, export):SetPoint("TOPRIGHT", -12, -110)
  list = ui.makeList(frame, 9, 32, function() return rows end, function(r, x) FILL[mode](r, x) end, function() end)
  list:SetPoint("TOPLEFT", 10, -140)
  list:SetWidth(540)
  frame:SetScript("OnShow", refresh)
  frame:Hide() -- so the first Show runs OnShow
end

-- Works anywhere (mailbox, open world), not only at the AH.
function QF.toggleLedger()
  if not frame then create() end
  frame:SetShown(not frame:IsShown())
end

QF.onLog(function() if frame and frame:IsShown() then refresh() end end)
