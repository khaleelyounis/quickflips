local _, ns = ...
local QF, Core = ns.QF, ns.Core
local ui = QF.ui

-- The Market tab of the panel: supply and demand for one item (cards, daily lows, best hours) and the last
-- scan's deal and flood lists. UI.lua builds the panel and calls ui.buildMarket once; a refresh only sets values.
local DAY, NONE = 86400, {}
local M, GREY, RED = ui.MONEY, ui.GREY, ui.RED
local CARDS = { "Sell-through", "Sales / day", "Days to sell", "Trend 7d / 14d", "Listed now", "Evidence", "Volatility", "Your flips" }
local SHADES = { { 0.118, 0.106, 0.094 }, { 0.239, 0.196, 0.086 }, { 0.42, 0.337, 0.078 }, { 0.659, 0.518, 0.071 }, { 1, 0.82, 0 } }
local UNSEEN, EDGE = { 0.06, 0.06, 0.06 }, { 0.35, 0.35, 0.35 } -- an hour no scan pair observed: dark, grey border
local LISTS = { -- db field, button label and width, columns
  { "scanDeals", "Scan deals", 130, { { "Item" }, { "Price", M }, { "Profit", M + 6 } } },
  { "flooded", "Flooded markets", 160, { { "Item" }, { "Listed", 40 }, { "× usual", 56 } } },
}
local BAR_MAX, BAR_MIN = 38, 12 -- the window's lowest day stays visible: it is often today's

local page, box, note, noteTip, valueLabel, valueText, observed, body, empty, hoursTitle, ageText
local cards, bars, cells, listBtns, tables = {}, {}, { post = {}, snipe = {} }, {}, {}
-- item: { name, key, quality, link } (a Snipe deal, a scan list entry or ui.ledgerItem); matches: the typed search's count
local item, matches, list = nil, nil, "scanDeals"

-- A scan list (db.scanDeals, db.flooded) only in the house it was scanned in: goblin prices say nothing at the faction AH.
local function scanOf(field) local s = QF.db[field]; if s and s.house == QF.house() then return s end end
local function rows(field) local s = scanOf(field); return s and s.list or NONE end
local function idOf(key) return key and Core.itemIDFromKey(key) end
local function pct(x) return ("%d%%"):format(math.floor(x * 100 + 0.5)) end
local function one(x) return ("%.1f"):format(x) end

-- Post = early disappearances, Snipe = new listings, per observed hour; 5 shades scaled to the busiest hour.
local function paint(row, counts, mins)
  local top = 0
  for h = 0, 23 do if mins[h] > 0 then top = math.max(top, counts[h] / mins[h]) end end
  for h = 0, 23 do
    local c, m = row[h], mins[h]
    local rate = m > 0 and counts[h] / m or 0
    local s = m == 0 and UNSEEN or SHADES[rate > 0 and math.ceil(rate / top * 4) + 1 or 1]
    local e = m == 0 and EDGE or s
    c.fill:SetColorTexture(s[1], s[2], s[3])
    c.edge:SetColorTexture(e[1], e[2], e[3])
    c.tip = m == 0 and ("%02d:00 · not observed yet"):format(h) or ("%02d:00 · %.1f per hour · %d min observed"):format(h, rate * 60, m)
  end
end

local function refresh()
  local led = QF.ledger()
  for _, l in ipairs(LISTS) do listBtns[l[1]]:SetText(l[2] .. " (" .. #rows(l[1]) .. ")") end
  ui.pick(listBtns, list)
  for k, t in pairs(tables) do t:SetShown(k == list) end
  tables[list].refresh()
  local s = scanOf(list)
  ageText:SetText(s and ("From the scan at " .. date("%H:%M", s.t)) or "")
  local o = QF.observed()
  observed:SetText(o.minutes == 0 and "No observed hours yet: they come from your scans" or "Based on " .. ui.plural(math.floor(o.minutes / 60 + 0.5), "observed hour") .. " over " .. ui.plural(o.days, "day"))

  local q = item and ITEM_QUALITY_COLORS[item.quality]
  if item and not box:HasFocus() then box:SetText(item.name) end
  box:SetTextColor(q and q.r or 1, q and q.g or 1, q and q.b or 1)
  local v, src, n, hist
  -- a Snipe row opened here: the row's own fair value (its suffix, levels and price), the one Snipe shows
  local f = item and item.f
  if f then v, src, n, hist = f.v, f.ev, f.w, f.hist
  elseif item and item.key then v, src, n, hist = QF.market(item.key, idOf(item.key)) end
  local st, mine = Core.stats(hist, QF.today()), item and led.byName[item.name]
  local it = mine and mine.item
  local trap, why = false
  if item then trap, why = Core.isTrap(it, st) end
  noteTip.tip = trap and ("Risky: " .. why) or nil
  note:SetText((trap and (RED .. "Risky|r  ") or "") .. (matches == 0 and (GREY .. "No item matches that name" .. (QF.db.snap[QF.house()] and "" or ": press Scan first") .. "|r")
    or (matches or 0) > 1 and (GREY .. "1 of " .. matches .. " matches|r") or ""))
  valueLabel:SetText("Fair value" .. (src and (" " .. GREY .. "(" .. src .. ")|r") or ""))
  valueText:SetText(v and ui.exact(v) or "-")
  local pts = Core.decode(hist)
  body:SetShown(#pts > 0)
  empty:SetShown(#pts == 0)
  empty:SetText(item and "No scan data for this item yet" or "Use Market > in Snipe or Ledger, or type a name")
  if #pts == 0 then return end

  local spd = st.salesPerDay
  local days = Core.daysToSell(0, spd) -- as the cheapest listing
  local vals = { st.obs >= 3 and pct(st.str) or "-", spd and one(spd) or "-", days and one(days) or "-",
    Core.trendText(st.trend) or "-", st.listings or "-", src and (n .. " (" .. src .. ")") or "-",
    Core.volatilityLabel(st.volatility), it and (it.n .. " · " .. ui.signed(it.profit)) or "-" }
  for i, fs in ipairs(cards) do fs:SetText(vals[i]) end

  -- one bar per day, today last, scaled between the window's lowest and highest minimum; no data = a gap
  local today, low, lo, hi = QF.today(), {}, nil, nil
  for _, p in ipairs(pts) do
    local i = p.d - today + 14
    if i >= 1 and p.min > 0 then
      low[i], lo, hi = p.min, math.min(lo or p.min, p.min), math.max(hi or p.min, p.min)
    end
  end
  for i, b in ipairs(bars) do
    local x = low[i]
    b.bar:SetShown(x ~= nil)
    if x then b.bar:SetHeight(BAR_MIN + (hi > lo and (x - lo) / (hi - lo) or 1) * (BAR_MAX - BAR_MIN)) end
    b.tip = date("%b %d", (today - 14 + i) * DAY + DAY / 2) .. " · " .. (x and ui.exact(x) or "no data") -- noon: the day's date anywhere
  end

  -- the item's class, or every class when it showed activity in fewer than 3 hours
  local id, cls = idOf(item.key), Enum.ItemClass.Battlepet -- pet keys have no itemID
  if id then cls = select(6, C_Item.GetItemInfoInstant(id)) end
  local t, active = QF.hours(cls), 0
  for h = 0, 23 do if t.new[h] + t.early[h] > 0 then active = active + 1 end end
  if active < 3 then t = QF.hours() end
  hoursTitle:SetText("Best hours (server time) · brighter = more activity" .. (active < 3 and (GREY .. " · all items|r") or ""))
  paint(cells.post, t.early, t.mins)
  paint(cells.snipe, t.new, t.mins)
end

function QF.showMarket(x)
  item, matches = x, nil
  if page:IsVisible() then refresh() else ui.showTab("market") end -- its OnShow refreshes
end

-- Enter in the Item box: a known name (Snipe rows, the scan lists, the ledger) containing the text, A-Z, an exact match first.
local function typed(text)
  local want, names, hits = text:lower(), {}, {}
  local function add(name, x) if name and names[name] == nil then names[name] = x end end
  for _, d in ipairs(QF.snipe.rows) do add(d.name, d) end
  for _, l in ipairs(LISTS) do for _, e in ipairs(rows(l[1])) do add(e.name, e) end end
  for name in pairs(QF.ledger().byName) do add(name, false) end
  for name in pairs(names) do
    local low = name:lower()
    if low == want then hits = { name }; break end
    if want ~= "" and low:find(want, 1, true) then hits[#hits + 1] = name end
  end
  table.sort(hits)
  local name = hits[1]
  item, matches = name and (names[name] or ui.ledgerItem(name)), #hits
  refresh()
end

-- The AH ItemKey of a scan deal: the one an item search taught (QF.itemKeyOf), else its
-- itemID with no suffix. A suffix variant's itemSuffix is not in its link (probe P11), so one never seen finds the
-- plain item's listings. It walks db.keymap (~20k keys, a few ms) per Ctrl-click or hover; a reverse map would avoid that.
local function itemKey(e)
  local id, lvl, sfx, pet = (QF.itemKeyOf(e.key) or ""):match("^(%d+):(%d+):(%d+):(%d+)$")
  if id then return { itemID = tonumber(id), itemLevel = tonumber(lvl), itemSuffix = tonumber(sfx), battlePetSpeciesID = tonumber(pet) } end
  id = idOf(e.key)
  return id and { itemID = id, itemLevel = e.link and C_Item.GetDetailedItemLevelInfo(e.link) or 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end

-- A list row: click shows it here. Ctrl-click a scan deal with the AH open: one item search (QF.openDeal) against
-- the default deal rule, and the Snipe tab, where Buy arms when the listing arrives.
local function choose(e)
  item, matches = e, nil
  local k = list == "scanDeals" and IsControlKeyDown() and QF.ahOpen and itemKey(e)
  if k then
    local opt = QF.db.opt
    QF.openDeal({ row = { itemKey = k, key = Core.itemKeyString(k), min = e.price }, key = e.key, name = e.name, quality = e.quality,
      search = { name = "Scan deals", vendor = false, minProfit = opt.defaultMinProfit, maxPct = opt.defaultMaxPct } })
    return ui.showTab("snipe")
  end
  refresh()
end

local function tip(e)
  if e.link then GameTooltip:SetHyperlink(e.link) else GameTooltip:SetText(e.name) end
  if list == "scanDeals" and itemKey(e) then -- a pet never searched has no ItemKey: Ctrl-click sends nothing
    GameTooltip:AddLine(QF.ahOpen and "Ctrl-click: search it, ready to Buy" or "Ctrl-click search: Open the auction house", 0.6, 0.6, 0.6)
  end
  return true
end

local function icon(e) local id = idOf(e.key); return id and C_Item.GetItemIconByID(id) end
local FILL = {
  scanDeals = function(r, e)
    ui.setItem(r, e.name, e.quality, icon(e))
    r.cells[2]:SetText(ui.money(e.price))
    r.cells[3]:SetText(ui.signed(e.profit))
  end,
  flooded = function(r, e)
    ui.setItem(r, e.name, e.quality, icon(e))
    r.cells[2]:SetText(e.n)
    r.cells[3]:SetText(("%.1f×"):format(e.ratio))
  end,
}

-- A frame whose tooltip is f.tip (none while nil), set by refresh.
local function hover(f)
  f:EnableMouse(true)
  f:SetScript("OnEnter", function(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(self.tip)
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function ui.buildMarket(p)
  page = p
  ui.label(p, "Item", "GameFontNormalSmall"):SetPoint("TOPLEFT", 14, -56)
  box = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  box:SetAutoFocus(false)
  box:SetSize(300, 20)
  box:SetPoint("TOPLEFT", 20, -68)
  box:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
    typed(self:GetText():match("^%s*(.-)%s*$"))
  end)
  note = ui.label(p, "", "GameFontHighlightSmall") -- TRAP, and how many names matched
  note:SetPoint("LEFT", box, "RIGHT", 10, 0)
  noteTip = CreateFrame("Frame", nil, p) -- the TRAP reason on hover
  noteTip:SetAllPoints(note)
  hover(noteTip)
  valueLabel = ui.label(p, "", "GameFontNormalSmall")
  valueLabel:SetPoint("TOPRIGHT", -14, -56)
  local srcTip = CreateFrame("Frame", nil, p) -- what the evidence word means
  srcTip:SetAllPoints(valueLabel)
  srcTip.tip = "Solid: lots of prices agree. Some: enough to act on. Thin: very few prices."
  hover(srcTip)
  valueText = ui.label(p, "", "GameFontHighlight")
  valueText:SetPoint("TOPRIGHT", -14, -72)
  observed = ui.label(p, "", "GameFontDisableSmall")
  observed:SetPoint("TOPLEFT", 14, -94)
  empty = ui.label(p, "", "GameFontDisableSmall")
  empty:SetPoint("TOP", 0, -200)

  body = CreateFrame("Frame", nil, p) -- what needs the item's history; hidden without it
  body:SetPoint("TOPLEFT", 0, -108)
  body:SetPoint("TOPRIGHT", 0, -108)
  body:SetHeight(206)
  for i, title in ipairs(CARDS) do
    local c = ui.inset(body)
    c:SetPoint("TOPLEFT", 10 + (i - 1) % 4 * 136, -math.floor((i - 1) / 4) * 40)
    c:SetSize(132, 36)
    ui.label(c, title, "GameFontNormalSmall"):SetPoint("TOPLEFT", 8, -5)
    cards[i] = ui.line(c, "GameFontHighlight", 116)
    cards[i]:SetPoint("TOPLEFT", 8, -19)
  end
  ui.label(body, "Daily lowest price, last 14 days", "GameFontNormalSmall"):SetPoint("TOPLEFT", 14, -84)
  local chart = ui.inset(body)
  chart:SetPoint("TOPLEFT", 10, -98)
  chart:SetPoint("TOPRIGHT", -10, -98)
  chart:SetHeight(46)
  for i = 1, 14 do
    local b = CreateFrame("Frame", nil, chart)
    b:SetPoint("BOTTOMLEFT", 6 + (i - 1) * 38, 4)
    b:SetSize(34, BAR_MAX)
    b.bar = b:CreateTexture(nil, "ARTWORK")
    b.bar:SetPoint("BOTTOMLEFT")
    b.bar:SetPoint("BOTTOMRIGHT")
    if i == 14 then b.bar:SetColorTexture(1, 0.82, 0) else b.bar:SetColorTexture(0.42, 0.4, 0.37) end -- today gold
    hover(b)
    bars[i] = b
  end
  hoursTitle = ui.label(body, "", "GameFontNormalSmall")
  hoursTitle:SetPoint("TOPLEFT", 14, -152)
  for k, r in ipairs({ { "post", "Post" }, { "snipe", "Snipe" } }) do
    local y = -166 - (k - 1) * 14
    ui.label(body, r[2], "GameFontHighlightSmall"):SetPoint("LEFT", body, "TOPLEFT", 14, y - 6)
    for h = 0, 23 do
      local c = CreateFrame("Frame", nil, body)
      c:SetPoint("TOPLEFT", 66 + h * 20, y)
      c:SetSize(18, 12)
      c.edge = c:CreateTexture(nil, "BACKGROUND")
      c.edge:SetAllPoints()
      c.fill = c:CreateTexture(nil, "ARTWORK")
      c.fill:SetPoint("TOPLEFT", 1, -1)
      c.fill:SetPoint("BOTTOMRIGHT", -1, 1)
      hover(c)
      cells[r[1]][h] = c
    end
  end
  for _, h in ipairs({ 0, 6, 12, 18, 23 }) do
    ui.label(body, ("%02d"):format(h), "GameFontDisableSmall"):SetPoint("TOP", cells.snipe[h], "BOTTOM", 0, -2)
  end

  for i, l in ipairs(LISTS) do
    local b = ui.button(p, "", l[3], function() list = l[1]; refresh() end, 20)
    b:SetPoint("TOPLEFT", 10 + (i - 1) * 134, -320)
    listBtns[l[1]] = b
    local function fill(r, e) -- the shown item's row stays highlighted
      FILL[l[1]](r, e)
      if item and item.key == e.key then r:LockHighlight() else r:UnlockHighlight() end
    end
    tables[l[1]] = ui.makeTable(p, { cols = l[4], rows = 6, h = 22, icon = 18, fill = fill, tip = tip, click = choose,
      items = function() return rows(l[1]) end, empty = "Run a Scan here to fill this" })
    tables[l[1]]:SetPoint("TOPLEFT", 10, -344)
    tables[l[1]]:SetPoint("TOPRIGHT", -10, -344)
  end
  ageText = ui.label(p, "", "GameFontDisableSmall")
  ageText:SetPoint("TOPRIGHT", -14, -326)
  p:SetScript("OnShow", refresh)
end

local function live() if page and page:IsVisible() then refresh() end end
QF.onScanDone(live)
QF.onLog(live) -- Your flips; Mail.lua's own onLog drops the ledger cache first
QF.onAH(live) -- another AH: its house's lists
