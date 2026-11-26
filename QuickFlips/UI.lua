local _, ns = ...
local QF = ns.QF or {}
ns.QF = QF
local Core = ns.Core

local TPL = "BasicFrameTemplateWithInset" -- present on Forever (Blizzard_UIPanelTemplates, Mainline family)
local ICON = "Interface\\AddOns\\QuickFlips\\Media\\Icon" -- the addon's logo, as the TOC's IconTexture
local STATUS = { closed = "AH closed", busy = "busy, press again", none = "no saved searches yet", query = "searching...",
  opening = "loading listing...", target = "listing ready", nolisting = "no buyable listing",
  gone = "price went up, no longer a deal" }
local GREEN, RED, GREY, GOLD, PURPLE = "|cff1eff00", "|cffff4a3a", "|cff808080", "|cffffd100", "|cffd9a8ff"
local MONEY = 82 -- a money column: "999g 99s 99c" in a small font, coin offsets included

local panel, toggle, editor, confirm, buy, scanBtn, editBtn, delBtn, nextBtn
local houseText, countdown, statusText, hint, searchList, dealList, dealTitle
local pages, tabs = {}, {}
local shown = "snipe"
local selected, editing, pending, ticker, docked, floating

-- Builders ------------------------------------------------------------------
local function money(c) return GetMoneyString(c, true) end
-- Table cells and totals: 100g or more shows whole gold, so "12,345g 67s 89c" fits its column. Buy shows it all.
local function cash(c) return money(c >= 1000000 and c - c % 10000 or c) end
-- GetMoneyString takes no negatives: the sign goes before the coins, green for 0 or more, red below 0.
local function signed(c, exact) return (c < 0 and RED .. "-" or GREEN .. "+") .. (exact and money or cash)(math.abs(c)) .. "|r" end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
local function badge(text, color) return " " .. color .. text .. "|r" end

local function label(parent, text, font)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
  fs:SetText(text)
  return fs
end

-- One line that ends in "..." when the text is longer than its width (set here, or by two anchors).
local function line(parent, font, w, justify)
  local fs = label(parent, "", font)
  if w then fs:SetWidth(w) end
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

local function button(parent, text, w, onClick, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, h or 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

-- The selected button keeps its highlight; the others are dimmed.
local function pick(buttons, key)
  for k, b in pairs(buttons) do
    if k == key then b:LockHighlight() else b:UnlockHighlight() end
    b:SetAlpha(k == key and 1 or 0.7)
  end
end

-- An inset box with a darker well, like the lists and cards in the mockups.
local function inset(parent)
  local box = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
  local well = box:CreateTexture(nil, "ARTWORK", nil, -8)
  well:SetPoint("TOPLEFT", 2, -2)
  well:SetPoint("BOTTOMRIGHT", -2, 2)
  well:SetColorTexture(0, 0, 0, 0.35)
  return box
end

-- Item cell: the icon with a border in the quality colour, then the name in that colour (white without one).
local function setItem(r, name, q, icon)
  local c = q and ITEM_QUALITY_COLORS[q]
  r.name:SetText((c and c.hex or "|cffffffff") .. name .. "|r")
  r.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark") -- no link or not cached yet
  r.border:SetVertexColor(c and c.r or 1, c and c.g or 1, c and c.b or 1)
end

-- An inset table over t.items(): a header strip of gold column labels (when the columns have labels), then a
-- fixed pool of t.rows row buttons, t.h high, scrolled with the mouse wheel. Column 1 is the item cell (an icon
-- of t.icon px, the name); the others are right-aligned cells { label, width }, packed from the right edge.
-- t.two: two-line rows, the name and r.tags on top, the grey r.meta line and the cells below.
-- t.lines: accordion rows with a +/- marker. A click opens a row and closes the open one (box.open is the row's
-- t.id(item) plus "#n" for the nth equal id, so a refresh keeps it open and equal records stay apart); it grows
-- by t.lines grey lines r.lines[k], filled by t.detail(r.lines, item), the
-- rows below shift down and those that no longer fit are hidden.
-- t.right(item): a right-click on a row (the Market tab's item).
local function makeTable(parent, t)
  local box = inset(parent)
  local head, room = t.cols[1][1] and 20 or 3, t.rows * t.h
  box:SetHeight(head + room + 3)
  box.rows, box.offset = {}, 0
  local x, right = {}, 4 -- each cell's right edge, from the row's right edge
  for k = #t.cols, 2, -1 do
    x[k], right = right, right + t.cols[k][2] + 4
  end
  if head > 3 then
    local strip = box:CreateTexture(nil, "ARTWORK")
    strip:SetPoint("TOPLEFT", 3, -3)
    strip:SetPoint("TOPRIGHT", -3, -3)
    strip:SetHeight(head - 3)
    strip:SetColorTexture(0, 0, 0, 0.5)
    for k, c in ipairs(t.cols) do
      local fs = label(box, c[1], "GameFontNormalSmall")
      if k == 1 then fs:SetPoint("TOPLEFT", 8, -7) else fs:SetPoint("TOPRIGHT", -3 - x[k], -7) end
    end
  end
  local ids = {} -- item -> its open-row id, rebuilt by each refresh
  local function height(item) return t.lines and box.open ~= nil and ids[item] == box.open and t.h + t.lines * 12 + 4 or t.h end
  local function fits(all, from, to) -- do rows from..to fit in the box?
    local used = 0
    for k = from, to do used = used + height(all[k]) end
    return used <= room
  end
  local mark = t.lines and 12 or 0
  local left, dy = (t.icon and t.icon + 8 or 4) + mark, t.two and math.floor(t.h / 4) or 0
  for i = 1, t.rows do
    local r = CreateFrame("Button", nil, box)
    r:SetPoint("TOPLEFT", 3, -head - (i - 1) * t.h)
    r:SetPoint("TOPRIGHT", -3, -head - (i - 1) * t.h)
    r:SetHeight(t.h)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    if i % 2 == 0 then
      local stripe = r:CreateTexture(nil, "BACKGROUND")
      stripe:SetAllPoints()
      stripe:SetColorTexture(1, 1, 1, 0.035)
    end
    -- the row's own line, anchored to its top edge so it stays put when an accordion row opens
    local function at(region, point, ax, ay) region:SetPoint(point, r, "TOP" .. point, ax, ay - t.h / 2) end
    if t.icon then
      r.icon = r:CreateTexture(nil, "ARTWORK")
      r.icon:SetSize(t.icon, t.icon)
      at(r.icon, "LEFT", 4 + mark, 0)
      r.border = r:CreateTexture(nil, "OVERLAY")
      r.border:SetTexture("Interface\\Common\\WhiteIconFrame")
      r.border:SetAllPoints(r.icon)
    end
    r.name = line(r, "GameFontHighlight")
    at(r.name, "LEFT", left, dy)
    if t.two then
      r.tags = label(r, "", "GameFontHighlightSmall")
      at(r.tags, "RIGHT", -4, dy)
      r.name:SetPoint("RIGHT", r.tags, "LEFT", -6, 0)
      r.meta = line(r, "GameFontDisableSmall")
      at(r.meta, "LEFT", left, -dy)
      at(r.meta, "RIGHT", -right, -dy)
    end
    r.cells = {}
    for k = 2, #t.cols do
      -- one-line rows: the first cell is as wide as its text, and the name runs up to it
      r.cells[k] = line(r, "GameFontHighlightSmall", (t.two or k > 2) and t.cols[k][2] or nil, "RIGHT")
      at(r.cells[k], "RIGHT", -x[k], -dy)
    end
    if not t.two then r.name:SetPoint("RIGHT", r.cells[2], "LEFT", -6, 0) end
    local onLeft = t.click and function(self) t.click(self.item, self.index) end
    if t.lines then
      r.mark = label(r, "", "GameFontNormal")
      at(r.mark, "LEFT", 6, 0)
      r.lines = {}
      for k = 1, t.lines do
        r.lines[k] = line(r, "GameFontDisableSmall")
        r.lines[k]:SetPoint("TOPLEFT", left, -t.h - (k - 1) * 12)
        r.lines[k]:SetPoint("TOPRIGHT", -8, -t.h - (k - 1) * 12)
      end
      onLeft = function(self)
        local id = ids[self.item]
        box.open = box.open ~= id and id or nil
        local all = t.items()
        while not fits(all, box.offset + 1, self.index) do box.offset = box.offset + 1 end -- an opened bottom row scrolls into view
        box.refresh()
      end
    end
    if t.right then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    if onLeft or t.right then
      r:SetScript("OnClick", function(self, button)
        if button == "RightButton" then t.right(self.item) elseif onLeft then onLeft(self) end
      end)
    end
    if t.tip then
      r:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if t.tip(self.item) then GameTooltip:Show() else GameTooltip:Hide() end
      end)
      r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    box.rows[i] = r
  end
  if t.empty then
    box.empty = label(box, t.empty, "GameFontDisableSmall")
    box.empty:SetPoint("CENTER", 0, -head / 2)
  end
  function box.refresh()
    local all = t.items()
    if t.lines then
      local n = {}
      ids = {}
      for _, item in ipairs(all) do
        local id = t.id(item)
        n[id] = (n[id] or 0) + 1
        ids[item] = id .. "#" .. n[id]
      end
    end
    local last = #all -- the largest offset that still shows the last row whole
    while last > 0 and fits(all, last, #all) do last = last - 1 end
    box.offset = math.max(0, math.min(box.offset, last))
    local y = head
    for i, r in ipairs(box.rows) do
      local k = box.offset + i
      local item = all[k]
      local h = item and height(item)
      local shown = item and y + h <= head + room
      r.item, r.index = item, k
      if shown then
        if t.lines then
          r:SetPoint("TOPLEFT", 3, -y)
          r:SetPoint("TOPRIGHT", -3, -y)
          r:SetHeight(h)
          r.mark:SetText(h > t.h and "-" or "+")
          for _, l in ipairs(r.lines) do l:SetShown(h > t.h) end
          if h > t.h then t.detail(r.lines, item) end
        end
        t.fill(r, item, k)
        r:Show()
        y = y + h
      else
        r:Hide()
        y = math.huge -- the rows after a hidden one stay hidden
      end
      if t.tip and GameTooltip:IsOwned(r) then r:GetScript(shown and "OnEnter" or "OnLeave")(r) end -- the row's new item
    end
    if box.empty then box.empty:SetShown(#all == 0) end
  end
  box:EnableMouseWheel(true)
  box:SetScript("OnMouseWheel", function(_, delta)
    box.offset = box.offset - delta
    box.refresh()
  end)
  return box
end

-- Snipe tab --------------------------------------------------------------------
local function fillSearch(r, s, i)
  local st = QF.snipe
  r.name:SetText(s.name)
  r.meta:SetText(not s.rotate and "off" or s == st.current and plural(#st.deals, "deal") or "")
  if i == selected then r:LockHighlight() else r:UnlockHighlight() end
end

local function fillDeal(r, d)
  local k, deal = d.row.itemKey, d.deal
  setItem(r, d.name, d.quality, C_Item.GetItemIconByID(k.itemID))
  local mine = QF.ledger().byName[d.name] -- cached: no replay per row
  local trap = Core.isTrap(mine and mine.item, d.st)
  r.tags:SetText((trap and badge("TRAP", RED) or "") .. (d.isNew and badge("NEW", GOLD) or "") .. (deal.vendorFlip and badge("VENDOR", GREEN) or "")
    .. (d.uncollected and badge("UNCOLLECTED", PURPLE) or ""))
  r.meta:SetText((k.itemLevel or 0) > 0 and ("ilvl " .. k.itemLevel) or "")
  local profit = math.max(deal.profit, deal.vendorProfit or deal.profit)
  local roi = d.market and deal.profit == profit and deal.roi -- the ROI of the profit shown; vendor flips show none
  r.cells[2]:SetText(cash(d.row.min))
  r.cells[3]:SetText(d.market and (cash(d.market) .. " " .. GREY .. (d.source or "?") .. "|r") or GREY .. "-|r")
  r.cells[4]:SetText(signed(profit))
  r.cells[5]:SetText(roi and ((roi < 0 and RED or GREEN) .. ("%d%%"):format(roi * 100) .. "|r") or "")
  if QF.snipe.opened == d then r:LockHighlight() else r:UnlockHighlight() end
end

local function dealTip(d)
  local k = d.row.itemKey
  GameTooltip:SetItemKey(k.itemID, k.itemLevel or 0, k.itemSuffix or 0)
  return true
end

-- AuctionHouseFrame loads on demand, so it may not exist yet during the first AUCTION_HOUSE_SHOW.
local function dock()
  if docked or not QF.ahOpen or not AuctionHouseFrame then return end
  docked, floating = true, false
  panel:ClearAllPoints()
  panel:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
  toggle:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "TOPRIGHT", 0, 2)
  tabs.snipe:Enable()
  tabs.snipe.tooltipText = nil
end

-- Away from the AH the panel is a centered window, dragged by its title, with Snipe greyed out.
local function float()
  docked, floating = false, true
  panel:ClearAllPoints()
  panel:SetPoint("CENTER")
  tabs.snipe:Disable()
  tabs.snipe.tooltipText = "Open the auction house" -- UIPanelButtonMixin:OnEnter shows it
end

-- The bankroll caps (gold, 0 = off): the Buy label when this buyout breaks one, else nil. Buy's OnClick is untouched.
local function overCap(price)
  local o = QF.db.opt
  local daily, item = math.floor(o.dailyCap * 10000 + 0.5), math.floor(o.itemCap * 10000 + 0.5)
  if daily > 0 and QF.spentToday() + price > daily then return "Over daily cap (" .. money(daily) .. ")" end
  if item > 0 and price > item then return "Over item cap (" .. money(item) .. ")" end
end

-- Header, Buy state and key hint; runs every second while the panel is shown.
local function tick()
  dock()
  houseText:SetText((QF.house() == "G" and "Goblin AH" or "Faction AH") .. " · " .. math.floor(QF.cut() * 100 + 0.5) .. "% cut")
  local sc = QF.scanState()
  local left = sc.nextIn or 0
  countdown:SetText(sc.running and "Scanning..." or left > 0 and ("Next scan in %d:%02d"):format(math.floor(left / 60), left % 60) or "Scan ready")
  scanBtn:SetEnabled(QF.ahOpen and not sc.running and left <= 0)
  local key = GetBindingKey("QUICKFLIPS_NEXT")
  nextBtn:SetText(key and ("Next search (" .. key .. ")") or "Next search")
  nextBtn:FitToText()
  hint:SetText(key and "" or "Set a key in Key Bindings > QuickFlips")
  local t = QF.snipe.target
  local fresh = t and GetTime() - t.t <= 120
  local over = fresh and not pending and overCap(t.buyout)
  buy:SetEnabled((fresh and not over and not pending and QF.ahOpen and GetMoney() >= t.buyout) and true or false)
  buy:SetText(pending and "Buying..." or over or fresh and ("Buy " .. t.name .. " for " .. money(t.buyout)) or "Buy")
  for _, fn in ipairs(QF.ui.onTick) do fn() end
end

local function refresh()
  if not panel then return end
  searchList.refresh()
  dealList.refresh()
  local st, n = QF.snipe, 0
  for _, s in ipairs(QF.db.searches) do
    if s.rotate then n = n + 1 end
  end
  dealTitle:SetText(st.current and ('Deals in "' .. st.current.name .. '"') or "Deals")
  -- the tied-up warning (a warning only) goes first, in place of "Search i of n:", so the line still fits
  local cap = QF.db.opt.tiedCap
  local tied = cap > 0 and QF.ledger().hold.tiedUp > math.floor(cap * 10000 + 0.5)
  statusText:SetText((tied and (RED .. "gold tied up over cap|r" .. (st.current and (GREY .. " ·|r " .. st.current.name) or ""))
    or st.current and (GREY .. "Search " .. st.i .. " of " .. n .. ":|r " .. st.current.name) or "No search yet")
    .. GREY .. " · " .. (STATUS[st.status] or plural(#st.deals, "deal")) .. "|r")
  editBtn:SetEnabled(selected ~= nil)
  tick()
end
QF.onDeals[#QF.onDeals + 1] = refresh
QF.onTarget[#QF.onTarget + 1] = refresh

-- Search editor ------------------------------------------------------------
local FIELDS = { -- key, name (for errors), x, y, width; Tab order is this order: top to bottom, left to right
  { "name", "Name", 21, -48, 496 },
  { "text", "Search text", 121, -102, 396 },
  { "minLevel", "Min level", 121, -128, 40 }, { "maxLevel", "Max level", 191, -128, 40 },
  { "maxPct", "Max % market", 121, -304, 40 }, { "minProfit", "Min profit (g)", 311, -304, 60 },
  { "ilvlMin", "Min item lvl", 121, -330, 40 }, { "ilvlMax", "Max item lvl", 191, -330, 40 },
}
local LABELS = { -- text, x, y, font: each sits left of its input; armor rows grey out with their boxes
  { "Name", 16, -34, "GameFontNormalSmall" },
  { "Search text", 20, -106 }, { "Required level", 20, -132 }, { "to", 168, -132 },
  { "Armor type", 20, -202, armor = true }, { "Slot", 20, -224, armor = true },
  { "Max % market", 20, -308 }, { "Min profit (g)", 210, -308 },
  { "Item level", 20, -334 }, { "to", 168, -334 },
  { "Suffixes", 20, -360, "GameFontNormalSmall" }, { "none checked = any suffix", 72, -360, "GameFontDisableSmall" },
}
local Q = ITEM_QUALITY_COLORS
local ARMOR = Enum.ItemClass.Armor
local CHECKS = { -- key, label, x, y; armor types and slots also carry sub or inv
  { "q2", Q[2].hex .. "Uncommon|r", 16, -148 }, { "q3", Q[3].hex .. "Rare|r", 116, -148 }, { "q4", Q[4].hex .. "Epic|r", 196, -148 },
  { "uncollected", "Uncollected only", 286, -148 },
  { "c" .. ARMOR, "Armor", 16, -172 }, { "c" .. Enum.ItemClass.Weapon, "Weapon", 106, -172 },
  { "c" .. Enum.ItemClass.Recipe, "Recipe", 196, -172 }, { "c" .. Enum.ItemClass.Miscellaneous, "Misc", 286, -172 },
  { "vendor", "Flag vendor flips", 286, -328 },
  { "sound", "Play sound on a NEW deal", 16, -452 }, { "rotate", "Include in the Next rotation", 216, -452 },
}
local A, I = Enum.ItemArmorSubclass, Enum.InventoryType
local TYPES = { { A.Cloth, "Cloth" }, { A.Leather, "Leather" }, { A.Mail, "Mail" }, { A.Plate, "Plate" }, { A.Shield, "Shield" },
  { A.Generic, "Other" } } -- Generic: rings, necks, trinkets and held off-hands
local SLOTS = { { I.IndexHeadType, "Head" }, { I.IndexNeckType, "Neck" }, { I.IndexShoulderType, "Shoulder" },
  { I.IndexCloakType, "Back" }, { I.IndexChestType, "Chest" }, { I.IndexWristType, "Wrist" }, { I.IndexHandType, "Hands" },
  { I.IndexWaistType, "Waist" }, { I.IndexLegsType, "Legs" }, { I.IndexFeetType, "Feet" }, { I.IndexFingerType, "Finger" },
  { I.IndexTrinketType, "Trinket" }, { I.IndexHoldableType, "Off-hand" } } -- QF.searchQuery adds Robe to Chest
for k, t in ipairs(TYPES) do CHECKS[#CHECKS + 1] = { "s" .. t[1], t[2], 78 + (k - 1) * 66, -196, sub = t[1] } end
for k, t in ipairs(SLOTS) do -- two rows of 7
  CHECKS[#CHECKS + 1] = { "i" .. t[1], t[2], 78 + (k - 1) % 7 * 66, -218 - math.floor((k - 1) / 7) * 22, inv = t[1] }
end
local QUALITIES = { 2, 3, 4 }
local CLASSES = { ARMOR, Enum.ItemClass.Weapon, Enum.ItemClass.Recipe, Enum.ItemClass.Miscellaneous }
local FLAGS = { "uncollected", "vendor", "sound", "rotate" }
local SFX_COLS, SFX_ROWS, SFX_W, SFX_H = 3, 3, 168, 22 -- the suffix checkbox grid

local function trim(s) return (s:match("^%s*(.-)%s*$")) end

-- The suffix boxes show editor.sfx.list from row sfx.offset; sfx.on is the set of checked suffixes.
local function fillSuffixes()
  local sf, n = editor.sfx, 0
  sf.offset = math.max(0, math.min(sf.offset, math.ceil(#sf.list / SFX_COLS) - SFX_ROWS))
  for _ in pairs(sf.on) do n = n + 1 end
  for i, cb in ipairs(editor.boxes) do
    local x = sf.list[sf.offset * SFX_COLS + i]
    cb.sfx = x
    cb.label:SetText(x or "")
    cb:SetChecked(x ~= nil and sf.on[x] == true)
    cb:SetShown(x ~= nil)
  end
  editor.sfxCount:SetText(n .. " checked" .. (#sf.list > #editor.boxes and (GREY .. " · " .. #sf.list .. " known|r") or ""))
  editor.sfxNone:SetShown(#sf.list == 0)
end

-- Armor types and slots count only with Armor checked: otherwise they are greyed out (and searchQuery ignores them).
local function gateArmor()
  local on = editor.checks["c" .. ARMOR]:GetChecked() and true or false
  for _, l in ipairs(editor.armorLabels) do l:SetFontObject(on and "GameFontHighlightSmall" or "GameFontDisableSmall") end
  for _, c in ipairs(CHECKS) do
    if c.sub or c.inv then
      local cb = editor.checks[c[1]]
      cb:SetEnabled(on)
      cb.label:SetFontObject(on and "GameFontHighlightSmall" or "GameFontDisableSmall")
    end
  end
end

-- A new search with the defaults.
local function blank()
  local o = QF.db.opt
  return { name = "", text = "", classes = {}, qualities = { 2, 3, 4 }, minLevel = 0, maxLevel = 0, ilvlMin = 0, ilvlMax = 0,
    maxPct = o.defaultMaxPct, minProfit = o.defaultMinProfit, suffixes = {}, uncollected = false, vendor = true, sound = true,
    rotate = true }
end

local function openEditor(i)
  local s = i and QF.db.searches[i] or blank()
  editing = i and s -- the table, not the index: the list may change while the editor is open
  editor.title:SetText(i and "Edit saved search" or "New saved search")
  delBtn:SetShown(i ~= nil)
  local inp, chk = editor.inputs, editor.checks
  for _, f in ipairs(FIELDS) do inp[f[1]]:SetText(tostring(s[f[1]])) end -- the next three overwrite
  inp.maxPct:SetText(("%g"):format(s.maxPct * 100))
  inp.minProfit:SetText(("%g"):format(s.minProfit / 10000))
  -- suffixes: the search's own (checked) first, then the rest A-Z; the order holds while the editor is open
  local on, list = {}, {}
  for _, x in ipairs(s.suffixes) do
    if not on[x] then on[x], list[#list + 1] = true, x end
  end
  table.sort(list)
  for _, x in ipairs(QF.suffixes()) do
    if not on[x] then list[#list + 1] = x end
  end
  editor.sfx = { list = list, on = on, offset = 0 }
  fillSuffixes()
  local function tick(key) if chk[key] then chk[key]:SetChecked(true) end end
  for _, c in ipairs(CHECKS) do chk[c[1]]:SetChecked(false) end
  for _, q in ipairs(s.qualities) do tick("q" .. q) end
  for _, c in ipairs(s.classes) do
    if type(c) == "number" then
      tick("c" .. c)
    elseif c.class == ARMOR then -- an armor type and/or slot: { class = 4, sub = t, inv = i }
      if c.sub then tick("s" .. c.sub) end
      if c.inv then tick("i" .. c.inv) end
    end -- other subclass entries have no checkbox
  end
  gateArmor()
  for _, k in ipairs(FLAGS) do chk[k]:SetChecked(s[k]) end
  editor.err:SetText("")
  editor:Show()
end

local function saveEditor()
  local inp, chk = editor.inputs, editor.checks
  local function fail(msg) editor.err:SetText(msg) end
  local name = trim(inp.name:GetText())
  if name == "" then return fail("Name is required.") end
  local searches, at = QF.db.searches, nil
  for i, s in ipairs(searches) do
    if s == editing then
      at = i
    elseif s.name == name then
      return fail("Another search already has that name.")
    end
  end
  local n = {}
  for _, f in ipairs(FIELDS) do
    local key = f[1]
    if key ~= "name" and key ~= "text" then
      local txt = trim(inp[key]:GetText())
      n[key] = txt == "" and 0 or tonumber(txt)
      if not n[key] or n[key] < 0 then return fail("Not a valid number: " .. f[2]) end
    end
  end
  local s = { name = name, text = trim(inp.text:GetText()), classes = {}, qualities = {}, suffixes = {},
    minLevel = math.floor(n.minLevel), maxLevel = math.floor(n.maxLevel),
    ilvlMin = math.floor(n.ilvlMin), ilvlMax = math.floor(n.ilvlMax),
    maxPct = n.maxPct / 100, minProfit = math.floor(n.minProfit * 10000 + 0.5) }
  for x in pairs(editor.sfx.on) do s.suffixes[#s.suffixes + 1] = x end
  table.sort(s.suffixes)
  for _, q in ipairs(QUALITIES) do
    if chk["q" .. q]:GetChecked() then s.qualities[#s.qualities + 1] = q end
  end
  for _, c in ipairs(CLASSES) do
    if chk["c" .. c]:GetChecked() then s.classes[#s.classes + 1] = c end
  end
  for _, c in ipairs(CHECKS) do -- kept while Armor is unchecked, and ignored then
    if (c.sub or c.inv) and chk[c[1]]:GetChecked() then s.classes[#s.classes + 1] = { class = ARMOR, sub = c.sub, inv = c.inv } end
  end
  for _, k in ipairs(FLAGS) do s[k] = chk[k]:GetChecked() and true or false end
  at = at or #searches + 1 -- a new search goes last
  searches[at] = s
  selected = at
  editor:Hide()
  refresh()
end

-- A dialog over the Snipe page: clicks and the mouse wheel stop here instead of reaching the lists below.
local function dialog(w, h, strata)
  local f = CreateFrame("Frame", nil, pages.snipe, TPL)
  f:SetFrameStrata(strata)
  f:SetSize(w, h)
  f:SetPoint("CENTER")
  f:EnableMouse(true)
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function() end)
  return f
end

-- A titled inset section of the editor, with a grey note beside the title.
local function section(title, note, y, h)
  local box = inset(editor)
  box:SetPoint("TOPLEFT", 10, y)
  box:SetPoint("TOPRIGHT", -10, y)
  box:SetHeight(h)
  local t = label(box, title)
  t:SetPoint("TOPLEFT", 8, -7)
  label(box, note, "GameFontDisableSmall"):SetPoint("LEFT", t, "RIGHT", 8, 0)
end

local function createEditor()
  editor = dialog(540, 520, "HIGH")
  editor.title = label(editor, "")
  editor.title:SetPoint("TOP", 0, -5)
  section("Auction House filters", "sent with the search", -74, 194)
  section("QuickFlips filters", "checked on each result", -276, 170)
  editor.inputs, editor.checks = {}, {}
  for i, f in ipairs(FIELDS) do
    local eb = CreateFrame("EditBox", nil, editor, "InputBoxTemplate")
    eb:SetAutoFocus(false)
    eb:SetScript("OnTabPressed", function() -- Tab / Shift-Tab: next / previous input, wrapping
      editor.inputs[FIELDS[(i + (IsShiftKeyDown() and -2 or 0)) % #FIELDS + 1][1]]:SetFocus()
    end)
    eb:SetSize(f[5], 20)
    eb:SetPoint("TOPLEFT", f[3], f[4])
    editor.inputs[f[1]] = eb
  end
  local body = CreateFrame("Frame", nil, editor) -- one level up, so the labels draw over the section insets
  body:SetAllPoints()
  editor.armorLabels = {}
  for _, l in ipairs(LABELS) do
    local fs = label(body, l[1], l[4] or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", l[2], l[3])
    if l.armor then editor.armorLabels[#editor.armorLabels + 1] = fs end
  end
  for _, c in ipairs(CHECKS) do
    local cb = CreateFrame("CheckButton", nil, editor, "UICheckButtonTemplate")
    local size = (c.sub or c.inv) and SFX_H or 24 -- the armor type and slot grid packs tighter
    cb:SetSize(size, size)
    cb:SetPoint("TOPLEFT", c[3], c[4])
    local name = c.sub and C_Item.GetItemSubClassInfo(ARMOR, c.sub)
    cb.label = label(cb, name and name ~= "" and name or c[2], "GameFontHighlightSmall") -- the client's name, else English
    cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    editor.checks[c[1]] = cb
  end
  editor.checks["c" .. ARMOR]:SetScript("OnClick", gateArmor)
  -- Suffixes: "N checked" and Clear, then a grid of checkboxes the mouse wheel scrolls a row at a time
  local clear = button(editor, "Clear", 50, function()
    editor.sfx.on = {}
    fillSuffixes()
  end, 18)
  clear:SetPoint("TOPRIGHT", -18, -355)
  editor.sfxCount = label(body, "", "GameFontHighlightSmall")
  editor.sfxCount:SetPoint("RIGHT", clear, "LEFT", -6, 0)
  local grid = CreateFrame("Frame", nil, editor)
  grid:SetPoint("TOPLEFT", 16, -374)
  grid:SetSize(SFX_COLS * SFX_W, SFX_ROWS * SFX_H)
  grid:EnableMouseWheel(true)
  grid:SetScript("OnMouseWheel", function(_, delta)
    editor.sfx.offset = editor.sfx.offset - delta
    fillSuffixes()
  end)
  editor.boxes = {}
  for i = 1, SFX_COLS * SFX_ROWS do
    local cb = CreateFrame("CheckButton", nil, grid, "UICheckButtonTemplate")
    cb:SetSize(SFX_H, SFX_H)
    cb:SetPoint("TOPLEFT", (i - 1) % SFX_COLS * SFX_W, -math.floor((i - 1) / SFX_COLS) * SFX_H)
    cb.label = line(cb, "GameFontHighlightSmall", SFX_W - SFX_H - 6) -- long suffixes end in "..."
    cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    cb:SetHitRectInsets(0, -(SFX_W - SFX_H - 6), 0, 0) -- the label toggles the box too
    cb:SetScript("OnClick", function(self)
      editor.sfx.on[self.sfx] = self:GetChecked() or nil
      fillSuffixes()
    end)
    editor.boxes[i] = cb
  end
  editor.sfxNone = label(grid, "No suffixes seen yet. Run a Scan, or a search that finds suffix items.", "GameFontDisableSmall")
  editor.sfxNone:SetPoint("TOPLEFT", 6, -5)
  editor.err = label(editor, "", "GameFontRedSmall")
  editor.err:SetPoint("BOTTOMLEFT", 110, 18) -- in the footer, between Delete and Cancel
  delBtn = button(editor, "Delete", 90, function()
    confirm.target = editing
    confirm.text:SetText("Delete \"" .. editing.name .. "\"?")
    confirm:Show()
  end)
  delBtn:SetPoint("BOTTOMLEFT", 12, 12)
  local save = button(editor, "Save", 90, saveEditor)
  save:SetPoint("BOTTOMRIGHT", -12, 12)
  button(editor, "Cancel", 90, function() editor:Hide() end):SetPoint("RIGHT", save, "LEFT", -6, 0)
  editor:Hide()
end

local function createConfirm()
  confirm = dialog(300, 110, "DIALOG")
  label(confirm, "Delete search"):SetPoint("TOP", 0, -5)
  confirm.text = line(confirm, "GameFontHighlight", 270, "CENTER")
  confirm.text:SetPoint("TOP", 0, -40)
  button(confirm, "Delete", 100, function()
    local list = QF.db.searches
    for i = #list, 1, -1 do
      if list[i] == confirm.target then table.remove(list, i) end
    end
    selected = nil
    confirm:Hide()
    editor:Hide()
    refresh()
  end):SetPoint("BOTTOMLEFT", 30, 14)
  button(confirm, "Cancel", 100, function() confirm:Hide() end):SetPoint("BOTTOMRIGHT", -30, 14)
  confirm:Hide()
end

-- Buy (rule 1): OnClick holds only the restricted call; all bookkeeping lives in PostClick.
local function createBuy(p)
  buy = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  buy:RegisterForClicks("LeftButtonUp")
  buy:SetHeight(28)
  buy:SetPoint("BOTTOMLEFT", 10, 10)
  buy:SetPoint("BOTTOMRIGHT", -10, 10)
  buy:SetNormalFontObject("GameFontNormalLarge")
  buy:SetHighlightFontObject("GameFontHighlightLarge")
  buy:SetDisabledFontObject("GameFontDisableLarge")
  buy:SetText("Buy")
  buy:GetFontString():SetWidth(510) -- long item names end in "..." instead of spilling out
  buy:GetFontString():SetWordWrap(false)
  buy:SetScript("OnClick", function() local t = QF.snipe.target; if t then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)
  buy:SetScript("PostClick", function(self)
    local t = QF.snipe.target
    if not t then return end
    self:Disable()
    pending = t
    QF.snipe.target = nil
    C_Timer.After(10, function()
      if pending == t then
        pending = nil
        refresh()
      end
    end)
    refresh()
  end)
end

local function createSnipe(p)
  label(p, "Saved searches"):SetPoint("TOPLEFT", 14, -60)
  searchList = makeTable(p, { cols = { {} }, rows = 13, h = 26, two = true, fill = fillSearch,
    items = function() return QF.db.searches end, click = function(_, i) selected = i; refresh() end,
    tip = function(s) GameTooltip:SetText(s.name); return true end }) -- long names end in "..."
  searchList:SetPoint("TOPLEFT", 10, -76)
  searchList:SetWidth(140)
  local newBtn = button(p, "New", 68, function() openEditor(nil) end)
  newBtn:SetPoint("TOPLEFT", searchList, "BOTTOMLEFT", 0, -4)
  editBtn = button(p, "Edit", 68, function() if selected then openEditor(selected) end end)
  editBtn:SetPoint("TOPRIGHT", searchList, "BOTTOMRIGHT", 0, -4)

  dealTitle = line(p, "GameFontNormal", 390)
  dealTitle:SetPoint("TOPLEFT", 160, -60)
  dealList = makeTable(p, { cols = { { "Item" }, { "Price", MONEY }, { "Market", MONEY + 8 }, { "Profit", MONEY + 6 },
    { "ROI", 40 } }, rows = 11, h = 30, icon = 20, two = true, fill = fillDeal, tip = dealTip,
    items = function() return QF.snipe.deals end, click = function(d) QF.openDeal(d) end,
    right = function(d) QF.showMarket(d) end, -- the Market tab, under the key Sniper judged it by (d.name, d.key)
    empty = "No deals yet: press your Next key or click Next search" })
  dealList:SetPoint("TOPLEFT", 156, -76)
  dealList:SetPoint("TOPRIGHT", -10, -76)

  statusText = line(p, "GameFontHighlight", 360)
  statusText:SetPoint("BOTTOMLEFT", 14, 58)
  hint = label(p, "", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 14, 45)
  nextBtn = button(p, "Next search", 150, QuickFlips_Next)
  nextBtn:SetPoint("BOTTOMRIGHT", -10, 46)
  createBuy(p)
end

local function showTab(name)
  shown = name
  for k, page in pairs(pages) do page:SetShown(k == name) end
  pick(tabs, name)
end

-- An Ideas card's "Create saved search": the defaults plus t, added last and opened in the editor on the Snipe
-- tab, so the user checks it before keeping it. It sends nothing.
local function addSearch(t)
  local s, list = blank(), QF.db.searches
  for k, v in pairs(t) do s[k] = v end
  list[#list + 1] = s
  selected = #list
  showTab("snipe")
  refresh()
  openEditor(selected)
end

local function create()
  panel = CreateFrame("Frame", nil, UIParent, TPL)
  QF.panel = panel
  panel:SetSize(560, 520)
  panel:SetClampedToScreen(true) -- at UI scale 1 the AH plus this panel is wider than a 16:9 screen
  panel:SetClampRectInsets(0, 0, 0, -24) -- the tabs under the bottom edge stay on screen too
  panel:EnableMouse(true)
  panel:SetMovable(true)
  panel:RegisterForDrag("LeftButton")
  panel:SetScript("OnDragStart", function(self) if floating then self:StartMoving() end end)
  panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
  local title = label(panel, "QuickFlips")
  title:SetPoint("TOP", 0, -5)
  local logo = panel:CreateTexture(nil, "OVERLAY")
  logo:SetSize(16, 16)
  logo:SetTexture(ICON)
  logo:SetPoint("RIGHT", title, "LEFT", -4, 0)

  houseText = label(panel, "", "GameFontHighlightSmall")
  houseText:SetPoint("TOPLEFT", 14, -36)
  scanBtn = button(panel, "Scan", 80, function() QF.startScan() end)
  scanBtn:SetPoint("TOPRIGHT", -10, -29)
  countdown = label(panel, "", "GameFontHighlightSmall")
  countdown:SetPoint("RIGHT", scanBtn, "LEFT", -8, 0)

  -- our own tab buttons under the panel's bottom edge (no PanelTemplates, nothing on AuctionHouseFrame)
  for i, t in ipairs({ { "snipe", "Snipe" }, { "ledger", "Ledger" }, { "market", "Market" }, { "sell", "Sell" }, { "ideas", "Ideas" } }) do
    pages[t[1]] = CreateFrame("Frame", nil, panel)
    pages[t[1]]:SetAllPoints()
    tabs[t[1]] = button(panel, t[2], 90, function() showTab(t[1]) end, 26)
    tabs[t[1]]:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 12 + (i - 1) * 94, 2)
    tabs[t[1]]:SetMotionScriptsWhileDisabled(true) -- a disabled button fires no OnEnter otherwise (Snipe's tooltip)
  end
  createSnipe(pages.snipe)
  if QF.ui.buildLedger then QF.ui.buildLedger(pages.ledger) end -- LedgerUI.lua
  if QF.ui.buildMarket then QF.ui.buildMarket(pages.market) end -- MarketUI.lua
  if QF.ui.buildSell then QF.ui.buildSell(pages.sell) end -- SellUI.lua
  if QF.ui.buildIdeas then QF.ui.buildIdeas(pages.ideas) end -- IdeasUI.lua
  createEditor()
  createConfirm()
  showTab("snipe")

  panel:SetScript("OnShow", function()
    refresh()
    ticker = C_Timer.NewTicker(1, tick)
  end)
  panel:SetScript("OnHide", function()
    if ticker then ticker:Cancel() end
    ticker = nil
  end)
  panel:Hide() -- so the first Show runs OnShow

  toggle = button(UIParent, "QuickFlips", 116, function() QF.togglePanel() end)
  local icon = toggle:CreateTexture(nil, "ARTWORK") -- the logo, left of the centred text
  icon:SetSize(16, 16)
  icon:SetTexture(ICON)
  icon:SetPoint("LEFT", 6, 0)
  toggle:Hide() -- shown while the AH is open

  local ev = CreateFrame("Frame")
  ev:RegisterEvent("AUCTION_HOUSE_PURCHASE_COMPLETED")
  ev:RegisterEvent("AUCTION_HOUSE_SHOW_ERROR")
  ev:SetScript("OnEvent", function(_, event, id)
    if not pending then return end
    if event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
      if id ~= pending.auctionID then return end
      print("|cffffd100QuickFlips|r Bought " .. (pending.link or pending.name) .. " for " .. money(pending.buyout))
      local deals = QF.snipe.deals
      for i = #deals, 1, -1 do
        if deals[i].row.key == pending.key then table.remove(deals, i) end
      end
    end
    pending = nil
    refresh()
  end)
end

function QF.togglePanel()
  if not panel or not QF.ahOpen then
    print("|cffffd100QuickFlips|r Open the auction house first.")
    return
  end
  panel:SetShown(not panel:IsShown())
end

-- /qf ledger: the Ledger tab. Away from the AH the panel floats, and stays until its X is clicked.
function QF.toggleLedger()
  if not panel then create() end
  if panel:IsShown() and shown == "ledger" then
    panel:Hide()
    return
  end
  if not QF.ahOpen then float() end
  showTab("ledger")
  panel:Show()
end

QF.onAH(function(open)
  if open then
    if not panel then create() end
    if not panel:IsShown() then showTab("snipe") end
    dock()
    panel:Show()
    toggle:Show()
  elseif panel then
    toggle:Hide()
    if not floating then panel:Hide() end
  end
end)

-- shared with LedgerUI.lua, MarketUI.lua, SellUI.lua and IdeasUI.lua, which fill the other tabs; onTick: run each second while shown
QF.ui = { label = label, line = line, button = button, pick = pick, inset = inset, setItem = setItem, showTab = showTab,
  makeTable = makeTable, money = cash, exact = money, signed = signed, plural = plural, MONEY = MONEY, GREY = GREY, RED = RED, onTick = {},
  addSearch = addSearch }
