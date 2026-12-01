local _, ns = ...
local QF = ns.QF
local ui = QF.ui

-- The Ideas tab of the panel (docs/PHASE6_SPEC.md B): the bankroll cap bars and the suggestion cards of QF.ideas().
-- UI.lua builds the panel and calls ui.buildIdeas once; the cards are a fixed pool, so a refresh only sets text,
-- colours, sizes and visibility. The actions send nothing: "Create saved search" adds the search and opens the
-- editor, "Open in Sell" selects the item on the Sell tab without a search.
local TAGS = { -- kind -> tag background, border and text colour, as the mockup
  ["REPEAT WINNER"] = { "0f2207", "2d5a1a", "1eff00" }, ["UNDERCUT"] = { "2a1a00", "6b4a00", "ffb84a" },
  ["STALE LOT"] = { "24201b", "5a4a32", "e8c48a" }, ["FLOODED"] = { "0a1a33", "24497a", "7ab4ff" },
  ["TREND"] = { "1e1030", "5a3a80", "d9a8ff" }, ["TRAP"] = { "2a0806", "7a2018", "ff6050" },
  ["FOCUS"] = { "1e1b18", "4d4842", "ffffff" }, ["GOBLIN AH"] = { "0f2207", "2d5a1a", "9cff7a" },
}
local SHOWN = { TRAP = "RISKY" } -- a tag's text where it differs from the card kind
local POOL, GAP, WHY_MAX, BAR_W = 6, 6, 40, 258 -- 6 of the shortest cards fill the list; the reason shows 3 lines
local BARS = { { "dailyCap", "Spent today", { 1, 0.82, 0 } }, { "tiedCap", "Gold tied up", { 0.24, 0.5, 0.9 } } }
local AH_ONLY = "Open the auction house"

local page, count, list, empty
local bars, cards, all, offset, shownTo, room = {}, {}, {}, 0, 0, 0

local rgb = ui.rgb

-- One card's text, colours and action; returns its height.
local function fill(c, item)
  local t = TAGS[item.kind]
  c.item = item
  c.tag:SetText("|cff" .. t[3] .. (SHOWN[item.kind] or item.kind) .. "|r")
  c.edge:SetColorTexture(rgb(t[2]))
  c.bg:SetColorTexture(rgb(t[1]))
  c.title:SetText(item.title)
  c.why:SetText(item.why)
  local a = item.action
  c.act:SetShown(a ~= nil)
  if a then
    local away = a.search ~= nil and not QF.ahOpen -- the editor lives on the Snipe tab, greyed out away from the AH
    c.act:SetText(a.text)
    c.act:SetEnabled(not away)
    c.act.tooltipText = away and AH_ONLY or nil
  end
  return 44 + math.min(c.why:GetStringHeight(), WHY_MAX) + 8 + (a and 28 or 0)
end

-- The cards from all[offset + 1] down, as many as fit; the wheel scrolls one card at a time, and the count says
-- which cards show while some do not.
local function layout()
  offset = math.max(0, math.min(offset, #all - 1))
  local y = 0
  shownTo = offset
  for i, c in ipairs(cards) do
    local item = all[offset + i]
    local h = item and fill(c, item)
    if h and y + h <= room then
      c:SetPoint("TOPLEFT", 0, -y)
      c:SetPoint("TOPRIGHT", 0, -y)
      c:SetHeight(h)
      c:Show()
      y, shownTo = y + h + GAP, offset + i
    else
      c:Hide()
      y = math.huge -- the cards after a hidden one stay hidden
    end
  end
  local part = shownTo < #all and ", scroll for more" or ""
  if offset > 0 or part ~= "" then part = " · " .. offset + 1 .. "-" .. shownTo .. " shown" .. part end
  count:SetText(ui.plural(#all, "suggestion") .. part)
end

-- A cap bar: shown only when its cap is set; the fill turns red at or over 100%.
local function setBar(b, cap, v)
  local c = math.floor(cap * 10000 + 0.5)
  b:SetShown(c > 0)
  if c <= 0 then return end
  b.label:SetText(b.name .. " · " .. ui.money(v) .. " of " .. ui.money(c) .. " cap")
  b.amount:SetShown(v > 0)
  b.amount:SetWidth(math.max(1, (BAR_W - 2) * math.min(v / c, 1)))
  local col = v >= c and { 0.9, 0.17, 0.1 } or b.color
  b.amount:SetColorTexture(col[1], col[2], col[3])
end

local function refresh()
  local o = QF.db.opt
  setBar(bars[1], o.dailyCap, QF.spentToday())
  setBar(bars[2], o.tiedCap, QF.ledger().hold.tiedUp)
  local top = (o.dailyCap > 0 or o.tiedCap > 0) and -90 or -56 -- the list moves up when no bar shows
  count:SetPoint("TOPLEFT", 14, top)
  list:SetPoint("TOPLEFT", 10, top - 18)
  room = 510 + top - 18 -- down to 10 px above the panel's bottom edge
  all = QF.ideas()
  empty:SetShown(#all == 0)
  layout()
end

local function live() if page and page:IsVisible() then refresh() end end

local function makeCard(i)
  local c = ui.inset(list)
  c:SetPoint("TOPLEFT", 0, -(i - 1) * 70) -- moved by layout; set here so the reason has a width from the start
  c:SetPoint("TOPRIGHT", 0, -(i - 1) * 70)
  c.tag = ui.label(c, "", "GameFontNormalSmall")
  c.tag:SetPoint("TOPLEFT", 14, -9)
  c.edge = c:CreateTexture(nil, "ARTWORK")
  c.edge:SetPoint("TOPLEFT", c.tag, "TOPLEFT", -5, 3)
  c.edge:SetPoint("BOTTOMRIGHT", c.tag, "BOTTOMRIGHT", 5, -3)
  c.bg = c:CreateTexture(nil, "ARTWORK", nil, 1)
  c.bg:SetPoint("TOPLEFT", c.edge, "TOPLEFT", 1, -1)
  c.bg:SetPoint("BOTTOMRIGHT", c.edge, "BOTTOMRIGHT", -1, 1)
  local x = CreateFrame("Button", nil, c, "UIPanelCloseButtonNoScripts") -- the red X, with our own click
  x:SetSize(22, 22)
  x:SetPoint("TOPRIGHT", -4, -4)
  x:SetScript("OnClick", function()
    ns.Ideas.dismiss(QF.db.dismissed, c.item, QF.today())
    refresh()
  end)
  c.title = ui.line(c, "GameFontHighlight")
  c.title:SetPoint("TOPLEFT", 10, -26)
  c.title:SetPoint("TOPRIGHT", -10, -26)
  c.why = ui.label(c, "", "GameFontHighlightSmall")
  c.why:SetPoint("TOPLEFT", 10, -44)
  c.why:SetPoint("TOPRIGHT", -10, -44)
  c.why:SetJustifyH("LEFT")
  c.why:SetWordWrap(true)
  c.why:SetMaxLines(3)
  c.why:SetTextColor(0.85, 0.83, 0.79)
  c.act = ui.button(c, "", 150, function()
    local a = c.item.action
    if a.search then ui.addSearch(a.search) else QF.showSell(a.name, true) end
  end)
  c.act:SetPoint("BOTTOMLEFT", 8, 8)
  c.act:SetMotionScriptsWhileDisabled(true) -- its tooltipText while disabled
  return c
end

function ui.buildIdeas(pg)
  page = pg
  for i, b in ipairs(BARS) do
    local f = CreateFrame("Frame", nil, pg)
    f:SetSize(BAR_W, 28)
    f:SetPoint("TOPLEFT", 14 + (i - 1) * (BAR_W + 16), -54)
    f.name, f.color = b[2], b[3]
    f.label = ui.line(f, "GameFontNormalSmall", BAR_W)
    f.label:SetPoint("TOPLEFT")
    local edge = f:CreateTexture(nil, "BACKGROUND")
    edge:SetPoint("TOPLEFT", 0, -15)
    edge:SetSize(BAR_W, 12)
    edge:SetColorTexture(0.3, 0.28, 0.26)
    local back = f:CreateTexture(nil, "BORDER")
    back:SetPoint("TOPLEFT", edge, 1, -1)
    back:SetPoint("BOTTOMRIGHT", edge, -1, 1)
    back:SetColorTexture(0.12, 0.11, 0.09)
    f.amount = f:CreateTexture(nil, "ARTWORK")
    f.amount:SetPoint("TOPLEFT", back)
    f.amount:SetHeight(10)
    bars[i] = f
  end
  count = ui.label(pg, "")
  count:SetPoint("TOPLEFT", 14, -56) -- refresh moves it and the list down under the bars
  list = CreateFrame("Frame", nil, pg)
  list:SetPoint("TOPLEFT", 10, -74)
  list:SetPoint("BOTTOMRIGHT", -10, 10)
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(_, delta)
    if delta < 0 and shownTo >= #all then return end -- the last card already shows
    offset = offset - delta
    layout()
  end)
  empty = ui.label(list, "No suggestions yet: press Scan, then flip a few items. They come from your scans, flips and auctions.", "GameFontDisableSmall")
  empty:SetPoint("TOP", 0, -20)
  for i = 1, POOL do cards[i] = makeCard(i) end
  pg:SetScript("OnShow", refresh)
end

QF.onLog(live)
QF.onScanDone(live)
QF.onAH(live) -- the actions that need the AH
QF.sell.onOwned(live) -- after SellUI.lua read the owned auctions (UNDERCUT)
