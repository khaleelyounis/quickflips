local _, ns = ...
local QF, Core, L = ns.QF, ns.Core, ns.Ledger
local ui = QF.ui
local C, FONTS = ui.C, ui.FONTS

-- The Ledger tab (docs/V2_PHASE2B_SPEC.md 10): UI.lua builds the panel and calls ui.buildLedger once.
local TPL = "BasicFrameTemplateWithInset"
local DAY = 86400
local RANGES = { { 7, "7 days" }, { 30, "30 days" }, { false, "All time" } }
-- key, label, the most detail lines an open row has
local VIEWS = { { "sold", "Sold flips", 2 }, { "unsold", "Unsold", 4 }, { "totals", "Totals by item", 4 } }
local CAPTION = { -- the views' captions (12 px, at most 2 lines)
  sold = "Things you bought and sold. Profit is after the AH cut and every deposit you paid.",
  unsold = "Things you bought that haven't sold yet, in your bags or listed. Profit at fair is what each would make if it sold at "
    .. "today's fair value. The date range doesn't apply here.",
  totals = "Your profit per item across all its flips (all suffixes together; open a row for each suffix).",
}
local NOSALE = "No sold flips in this range yet: buy in Snipe, post it in Sell, then open a mailbox to book the sale."
local EMPTY = { sold = NOSALE, unsold = "Nothing unsold. What you buy at the Auction House shows here until it sells.",
  totals = NOSALE }
local COLS = { -- { header, width, header tooltip }; Item is 330, the last column the rest
  sold = { { "Item", nil, "What you bought and sold. Open a row for its dates and deposits." },
    { "Paid", 96, "What you paid for it" }, { "Sold for", 104, "What reached your mailbox, after the AH cut" },
    { "Profit", 104, "Sold for minus what you paid and every deposit" }, { "Days held", 84, "From the buy to the sale" } },
  unsold = { { "Item", nil, "What you bought and still hold or have listed. Open a row for what to do with it." },
    { "Paid", 68, "What you paid for it" },
    { "Fair now", 96, "What this item usually sells for today, with how much evidence it rests on" },
    { "Profit at fair", 104, "Your profit if it sold at today's fair value, after the AH cut and the deposits you lost so far" },
    { "Where", 120, "In your bags, or listed at that price" } },
  totals = { { "Item (all suffixes)", nil, "Every flip of this item, all suffixes together. Open a row for each suffix." },
    { "Flips", 80, "Sold flips of this item in the range" }, { "Profit", 140, "The profit of those flips, after the cut and every deposit" },
    { "Profit per day held", 168, "Profit divided by the days you held it; a flip sold the same day counts as 1 day" } },
}
local EVN = { Thin = 1, Some = 2, Solid = 3 }

local page, copy, mailText, rangeSeg, rangeNote, nowText, nowNote, viewSeg, caption, footText
local cards, tables, rows = {}, {}, {}
local range, view, now, led = 1, "sold", 0, nil -- range: an index into RANGES

local function m(c, mode) return QF.money(c, mode or "table") end
local signed, exact = ui.signed, ui.exact
local function hold(s) return s < 48 * 3600 and ("%.1f h"):format(s / 3600) or ("%.1f days"):format(s / DAY) end
local function when(t, short) return date(short and "%b %d" or "%b %d %H:%M", t) end -- local time
local function stale(lot) return now - lot.buyT > 7 * DAY or lot.posts >= 3 end -- as Ledger.openStats counts them

-- Ledger rows know only a name; the newest log link for it gives the icon, colour and tooltip.
local function quality(link)
  return link and (C_Item.GetItemQualityByID(link) or tonumber(link:match("|cnIQ(%d)")))
end
local function colored(name)
  local c = ITEM_QUALITY_COLORS[quality(led.links[name])]
  return (c and c.hex or "|cffffffff") .. name .. "|r"
end

-- A name as Price check's item (PriceUI.lua), by its newest link.
function ui.ledgerItem(name)
  local link = QF.ledger().links[name]
  return { name = name, link = link, key = QF.keyFromLink(link), quality = quality(link) }
end

-- An item's base name for Totals by item: the client's name for the newest link's itemID (when cached), else the
-- name without its " of ..." suffix, else the name.
local function baseOf(name)
  local link = led.links[name]
  local id = link and tonumber(link:match("item:(%d+)"))
  local base = id and C_Item.GetItemInfo(id)
  if base and base ~= "" and name:sub(1, #base) == base then return base end
  local sfx = Core.suffixOf(name, nil, true)
  return sfx and name:sub(1, #name - #sfx - 1) or name
end

-- Today's fair value of a held name (QF.market's f), or nil.
local function fairOf(name)
  local key = QF.keyFromLink(led.links[name])
  if not key then return nil end
  local _, _, _, _, f = QF.market(key)
  return f
end

local function link(b, line, show)
  b:SetShown(show)
  if show then b:SetPoint("LEFT", line, "LEFT", math.ceil(line:GetStringWidth()) + 8, 0) end
end

-- The main line of each row.
local function item(r, name)
  local link = led.links[name]
  ui.setItem(r, name, quality(link), link and C_Item.GetItemIconByID(link))
  ui.styled(r.mark, r.open and { FONTS[14][1], "gold" } or { FONTS[14][2], "sec" })
  r.dbg:SetShown(r.open == true)
  if not r.open then -- an open row's links are placed by its detail
    r.market:Hide()
    r.sell:Hide()
  end
end
local FILL = {
  sold = function(r, f)
    item(r, f.name)
    r.cells[2]:SetText(f.farmed and ("|cff" .. C.sec .. "farmed|r") or m(f.cost))
    r.cells[3]:SetText(m(f.net))
    r.cells[4]:SetText(signed(f.profit))
    r.cells[5]:SetText(f.held < DAY and "under 1" or tostring(math.floor(f.held / DAY)))
  end,
  unsold = function(r, lot)
    item(r, lot.name)
    local f = fairOf(lot.name)
    r.cells[2]:SetText(lot.farmed and ("|cff" .. C.sec .. "farmed|r") or m(lot.cost))
    r.cells[3]:SetShown(f ~= nil and f.v ~= nil)
    r.pips:SetShown(f ~= nil and f.v ~= nil)
    r.vchip:SetShown(not (f and f.v))
    if f and f.v then
      r.cells[3]:SetText(m(f.v))
      r.pips:set(EVN[f.ev])
      r.cells[4]:SetText(signed(math.floor(f.v * (1 - QF.cut())) - (lot.cost + lot.sunk)))
    else
      r.vchip:set(nil)
      r.vchip.tipText = f and QF.fairWhy(f) or "No price: no link for this item yet"
      r.cells[4]:SetText("|cff" .. C.sec .. "-|r")
    end
    r.cells[5]:SetText(lot.posted and (lot.ask and ("Listed " .. m(lot.ask, "price")) or "Listed") or "In bags")
    local low = lot.posted and lot.ask and f and f.v and lot.ask < 0.9 * f.v
    local st = stale(lot)
    r.badge:SetShown(st)
    local w = low and ("|cff" .. C.warn .. "below fair value|r") or lot.posts >= 2 and ("posted " .. lot.posts .. "×") or ""
    r.where:SetText(w)
    r.badge:SetPoint("LEFT", r, "TOPRIGHT", -120 + (w ~= "" and r.where:GetStringWidth() + 6 or 0), -24)
  end,
  totals = function(r, it)
    item(r, it.name)
    local top = it.sfx[1] and it.sfx[1].name or it.name
    local link = led.links[top]
    ui.setItem(r, it.name, quality(link), link and C_Item.GetItemIconByID(link))
    r.cells[2]:SetText(tostring(it.n))
    r.cells[3]:SetText(signed(it.profit))
    r.cells[4]:SetText(signed(math.floor(it.profit / it.days)))
  end,
}

-- An open row's lines (12 px, exact money), with the Price check > / Sell > links after their line.
local function bought(x, short)
  return x.farmed and "Farmed: no buy recorded" or ("Bought " .. when(x.buyT, short) .. " for " .. exact(x.cost))
end
local function posts(n) return n == 1 and "posted once" or ("posted " .. n .. " times") end
local DETAIL = {
  sold = function(d, f, r)
    d[1]:SetText(bought(f) .. " · sold " .. when(f.sellT) .. " · the mail paid " .. exact(f.net) .. " (after the cut)")
    d[2]:SetText("Deposits " .. exact(f.sunk) .. " · " .. posts(f.posts) .. " · held " .. hold(f.held))
    link(r.market, d[2], true)
  end,
  unsold = function(d, lot, r)
    local cut, basis = QF.cut(), lot.cost + lot.sunk
    local f = fairOf(lot.name)
    local v = f and f.v
    d[1]:SetText(bought(lot, true) .. " · " .. (lot.posts > 0 and (posts(lot.posts) .. ", ") or "")
      .. (lot.posted and (lot.ask and ("now listed at " .. exact(lot.ask)) or "now listed") or "in your bags, not listed now"))
    d[2]:SetText("Deposits lost so far " .. exact(lot.sunk) .. " · break-even now " .. exact(Core.breakEven(basis, cut)))
    d[3]:SetText(v and ("Fair value " .. exact(v) .. ", " .. f.ev .. " evidence: " .. QF.fairSources(f))
      or (f and QF.fairWhy(f) or "No price: no link for this item yet"))
    link(r.market, d[3], true)
    local keep = v and math.floor(v * (1 - cut))
    local t
    if stale(lot) then
      t = v and ("Stale: try about " .. exact(Core.floorSilver(v)) .. ", or relist where it sells.") or "Stale: relist where it sells."
    elseif v and keep < basis then
      t = "Below cost: fair value " .. exact(v) .. " is under what you paid; selling at fair loses about " .. exact(basis - keep) .. "."
    elseif v and lot.posted and lot.ask then
      local p = math.floor(lot.ask / v * 100 + 0.5)
      t = p < 90 and ("Below fair value: listed at " .. p .. "% of fair value.") or ("Listed at " .. p .. "% of fair value.")
    else
      t = lot.posted and "Listed: no fair value to compare yet." or "In your bags: post it from the Sell tab."
    end
    d[4]:SetText(t)
    link(r.sell, d[4], not lot.posted)
  end,
  totals = function(d, it, r)
    for k = 1, math.min(#it.sfx, 4) do
      local p = it.sfx[k]
      if k == 4 and #it.sfx > 4 then
        local profit = 0
        for j = 4, #it.sfx do profit = profit + it.sfx[j].profit end
        d[k]:SetText((#it.sfx - 3) .. " more suffixes · " .. signed(profit))
      else
        d[k]:SetText((p.sfx or "no suffix") .. " · " .. ui.plural(p.n, "flip") .. " · " .. signed(p.profit))
      end
    end
    link(r.market, d[1], true)
  end,
}
-- What an open row is remembered by across refreshes, which rebuild every record.
local ID = {
  sold = function(f) return f.name .. "|" .. f.buyT .. "|" .. f.sellT .. "|" .. f.net end,
  unsold = function(lot) return lot.name .. "|" .. lot.buyT end,
  totals = function(it) return it.name end,
}
local COUNT = { totals = function(it) return math.max(1, math.min(#it.sfx, 4)) end }
-- The item a row's Price check > opens: the most profitable suffix's for Totals by item.
local function nameOf(x) return x.sfx and x.sfx[1] and x.sfx[1].name or x.name end

local function tip(x)
  local link = led.links[nameOf(x)]
  if link then GameTooltip:SetHyperlink(link) else GameTooltip:SetText(x.name) end -- no link: the full name
  return true
end

local function mailLine()
  local at = QF.db.mailReadAt
  mailText:SetText(at and ("Last mail read " .. math.floor((QF.now() - at) / 60) .. " min ago") or "Open a mailbox to book sales")
end

local function refresh()
  led, now = QF.ledger(), QF.now()
  local days = RANGES[range][1]
  local s = days == 7 and led.s7 or days == 30 and led.s30 or led.sAll
  rows.sold = {} -- newest sale first, sold within the range (the cut Ledger.summary uses)
  for i = #led.flips, 1, -1 do
    local f = led.flips[i]
    if not days or f.sellT > now - days * DAY then rows.sold[#rows.sold + 1] = f end
  end
  rows.unsold, rows.totals = led.open, L.byItem(rows.sold, baseOf)
  -- cards: the first three follow the range, the fourth is always right now
  cards[1].value:SetText(signed(s.profit))
  cards[1].sub:SetText(ui.plural(s.n, "flip") .. " sold" .. (days and (" in " .. days .. " days") or ", all time"))
  cards[2].value:SetText(s.medianProfit and signed(math.floor(s.medianProfit + 0.5)) or "-")
  cards[3].value:SetText(s.wins .. " of " .. s.n)
  cards[3].sub:SetText(s.n > 0 and (math.floor(s.wins / s.n * 100 + 0.5) .. "%") or "-")
  local h, cap = led.hold, QF.db.opt.tiedCap
  local capC = math.floor(cap * 10000 + 0.5)
  cards[4].value:SetText(m(h.tiedUp))
  cards[4].value:SetTextColor(ui.rgb(cap > 0 and h.tiedUp > capC and C.warn or C.white))
  cards[4].sub:SetText(ui.plural(h.lots, "item") .. " · " .. h.stale .. " stale" .. (cap > 0 and (" · of " .. m(capC) .. " cap") or ""))
  mailLine()
  -- the range row, or "Right now" on Unsold
  local unsold = view == "unsold"
  rangeSeg:SetShown(not unsold)
  rangeNote:SetShown(not unsold)
  nowText:SetShown(unsold)
  nowNote:SetShown(unsold)
  rangeSeg:set(range)
  for i, v in ipairs(VIEWS) do
    local b = viewSeg.parts[i]
    b:SetText(v[2])
    b.count:SetText(tostring(#rows[v[1]]))
    local fs = b:GetFontString()
    local w = fs:GetStringWidth() + 6 + b.count:GetStringWidth()
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", math.floor((b:GetWidth() - w) / 2), 0)
    if v[1] == view then viewSeg:set(i) end
  end
  caption:SetText(CAPTION[view])
  -- best and worst: the range's sold flips, farmed ones left out
  local best, worst, n = nil, nil, 0
  for _, f in ipairs(rows.sold) do
    if not f.farmed then
      n = n + 1
      if not best or f.profit > best.profit then best = f end
      if not worst or f.profit < worst.profit then worst = f end
    end
  end
  footText:SetText(best and ("Best: " .. colored(best.name) .. " " .. signed(best.profit)
    .. (n >= 2 and (" · Worst: " .. colored(worst.name) .. " " .. signed(worst.profit)) or "")) or "")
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

-- A card (10.3): an inset 178 x 64 with a 12 px gold title, a 20 px value and a 12 px caption.
local function card(i, title, sub, tipText)
  local box = ui.inset(page)
  box:SetPoint("TOPLEFT", 12 + (i - 1) * 186, -108)
  box:SetSize(178, 64)
  local t = ui.text(box, 12, "gold")
  t:SetText(title)
  t:SetPoint("TOPLEFT", 10, -8)
  box.value = ui.line(box, FONTS[20][2], 158)
  box.value:SetPoint("TOPLEFT", 10, -23)
  box.sub = ui.line(box, FONTS[12][2], 158)
  box.sub:SetTextColor(ui.rgb(C.sec))
  box.sub:SetText(sub or "")
  box.sub:SetPoint("TOPLEFT", 10, -46)
  ui.tip(box, function() return type(tipText) == "function" and tipText() or tipText end)
  return box
end

-- A new range or view closes the open row.
local function closeRows() for _, t in pairs(tables) do t.open = nil end end

-- The row's own widgets (10.4, 10.5): the marker, icon and name places, the detail fill, the links, Fair now's
-- pips and No price chip, Unsold's second Where line and its Stale badge.
local function makeRow(key)
  return function(r)
    r.icon:SetPoint("LEFT", r, "TOPLEFT", 18, -16)
    r.name:ClearAllPoints()
    r.name:SetPoint("LEFT", r, "TOPLEFT", 46, -16)
    r.name:SetWidth(300) -- the longest sample name, 38 characters, fits
    r.dbg = r:CreateTexture(nil, "BACKGROUND", nil, 1)
    r.dbg:SetPoint("TOPLEFT", 0, -32)
    r.dbg:SetPoint("BOTTOMRIGHT")
    local cr, cg, cb = ui.rgb("5a8cff")
    r.dbg:SetColorTexture(cr, cg, cb, 0.09) -- the open row's details on sel at 0.09
    for k, l in ipairs(r.lines) do l:SetPoint("TOPLEFT", 40, -34 - (k - 1) * 16) end
    r.market = ui.btn(r, "link", nil, 16, "Price check >", function() QF.showPrice(ui.ledgerItem(nameOf(r.item))) end)
    ui.tip(r.market, function() return "Opens this item in Price check. Sends nothing." end)
    r.sell = ui.btn(r, "link", nil, 16, "Sell >", function() QF.showSell(r.item.name) end)
    ui.tip(r.sell, function() return "Puts this item on top of the Sell tab's bag list. Sends nothing." end)
    if key == "unsold" then
      r.cells[3]:SetPoint("RIGHT", r, "TOPRIGHT", -270, -16)
      r.pips = ui.pips(r)
      r.pips:SetPoint("LEFT", r, "TOPRIGHT", -264, -16)
      ui.tip(r.pips, function() return "Solid: lots of prices agree. Some: enough to act on. Thin: very few prices." end)
      r.vchip = ui.vchip(r)
      r.vchip:SetPoint("CENTER", r, "TOPRIGHT", -284, -16)
      ui.styled(r.cells[5], { FONTS[12][2], "body" })
      r.cells[5]:ClearAllPoints() -- Where reads left to right, 12 px into its 120 px column
      r.cells[5]:SetPoint("LEFT", r, "TOPRIGHT", -120, -9)
      r.cells[5]:SetWidth(108)
      r.cells[5]:SetJustifyH("LEFT")
      r.where = ui.text(r, 12, "sec")
      r.where:SetPoint("LEFT", r, "TOPRIGHT", -120, -24)
      r.badge = ui.badge(r, "stale", 18)
      r.badge:set("Stale", "Stale: held over 7 days or posted 3 or more times without selling.")
    end
  end
end

function ui.buildLedger(p)
  page = p
  -- the range row (y 72-104); on Unsold "Right now" in its place
  rangeSeg = ui.seg(p, { "7 days", "30 days", "All time" }, 30, function(i)
    range = i
    closeRows()
    refresh()
  end, 72)
  rangeSeg:SetPoint("TOPLEFT", 12, -73)
  for i, rg in ipairs(RANGES) do
    rangeSeg.tips[i] = "Sold flips, Totals by item and the first three cards: " .. (rg[1] and ("the last " .. rg[1] .. " days") or "every flip")
      .. ". Sends nothing."
  end
  rangeNote = ui.text(p, 12, "sec")
  rangeNote:SetText("applies to Sold flips and Totals by item")
  rangeNote:SetPoint("LEFT", rangeSeg, "RIGHT", 12, 0)
  nowText = ui.text(p, 14, "body")
  nowText:SetText("Right now")
  nowText:SetPoint("LEFT", p, "TOPLEFT", 12, -88)
  nowNote = ui.text(p, 12, "sec")
  nowNote:SetText("Unsold is what you hold now; the range applies to the other two views.")
  nowNote:SetPoint("LEFT", nowText, "RIGHT", 12, 0)
  mailText = ui.text(p, 12, "sec")
  mailText:SetPoint("RIGHT", p, "TOPRIGHT", -12, -88)
  -- cards (y 108-172)
  cards[1] = card(1, "Profit", nil, "Profit from flips sold in the date range, after the AH cut and every deposit you paid.")
  cards[2] = card(2, "Typical flip", "half made more", "The middle flip: half your sold flips made more than this, half made less.")
  cards[3] = card(3, "Sold at a profit", nil, "Sold flips that made money after the cut and deposits.")
  cards[4] = card(4, "In unsold stock", nil, function() -- the daily cap's Spent today line (phase 5, 13.3)
    local t = "What you paid for everything you still hold or have listed, deposits lost included. Always right now: the date range doesn't apply."
    local cap = math.floor(QF.db.opt.dailyCap * 10000 + 0.5)
    if cap <= 0 then return t end
    return t .. "\n\nSpent today: " .. Core.goldText(QF.spentToday()) .. " of your " .. Core.goldText(cap) .. " daily cap."
  end)
  -- views (y 182-212): label 14 px and count 12 px
  viewSeg = ui.seg(p, { "Sold flips", "Unsold", "Totals by item" }, 30, function(i)
    view = VIEWS[i][1]
    tables[view].offset = 0
    closeRows()
    refresh()
  end, { 130, 110, 160 })
  viewSeg:SetPoint("TOPLEFT", 12, -182)
  for i, v in ipairs(VIEWS) do
    local b = viewSeg.parts[i]
    b.count = ui.text(b, 12, "sec")
    b.count:SetPoint("LEFT", b:GetFontString(), "RIGHT", 6, 0)
    viewSeg.tips[i] = CAPTION[v[1]] .. " Sends nothing."
  end
  caption = ui.text(p, 12, "sec")
  caption:SetPoint("TOPLEFT", 12, -220)
  caption:SetWidth(736)
  caption:SetJustifyH("LEFT")
  caption:SetWordWrap(true)
  caption:SetMaxLines(2)
  -- the table (y 252-537): header 26 + 8 rows of 32, accordion rows
  for _, v in ipairs(VIEWS) do
    local k = v[1]
    local t = ui.makeTable(p, { cols = COLS[k], rows = 8, h = 32, icon = 24, lines = v[3], count = COUNT[k], head = 26, gap = 0, pad = 12,
      headFont = FONTS[12][1], nameFont = FONTS[14][2], cellFont = FONTS[14][2], lineFont = { FONTS[12][2], "body" }, lineH = 16,
      hl = "hover", make = makeRow(k), fill = FILL[k], detail = DETAIL[k], id = ID[k], tip = tip, empty = EMPTY[k],
      items = function() return rows[k] end, price = function(x) return ui.ledgerItem(nameOf(x)) end })
    t:SetPoint("TOPLEFT", 12, -252)
    t:SetWidth(736)
    if k == "unsold" then -- its Where header left-aligned over the cells: rows end 3 px in, the strip's middle 14.5 down
      t.heads[5]:ClearAllPoints()
      t.heads[5]:SetPoint("LEFT", t, "TOPRIGHT", -123, -14.5)
    end
    ui.styled(t.empty, { FONTS[12][2], "sec" })
    tables[k] = t
  end
  -- footer (y 560-600)
  footText = ui.line(p, FONTS[12][2], 600)
  footText:SetTextColor(ui.rgb(C.sec))
  footText:SetPoint("LEFT", p, "TOPLEFT", 12, -580)
  local ex = ui.btn(p, "secondary", 120, 30, "Export CSV", export)
  ex:SetPoint("RIGHT", p, "TOPRIGHT", -12, -580)
  ui.tip(ex, function() return "Every sold flip as CSV text to copy into a spreadsheet. Sends nothing." end)
  p:SetScript("OnShow", refresh)
end

ui.onTick[#ui.onTick + 1] = function() if page and page:IsVisible() then mailLine() end end
QF.onLog(function() if page and page:IsVisible() then refresh() end end)
