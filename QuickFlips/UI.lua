local _, ns = ...
local QF = ns.QF or {}
ns.QF = QF

local TPL = "BasicFrameTemplateWithInset" -- present on Forever (Blizzard_UIPanelTemplates, Mainline family)
local STATUS = { closed = "AH closed", busy = "busy, press again", none = "no saved searches yet", query = "searching...",
  opening = "loading listing...", target = "listing ready", nolisting = "no buyable listing",
  gone = "price went up, no longer a deal" }

local panel, toggle, editor, confirm, buy, scanBtn, editBtn, delBtn
local houseText, countdown, statusText, hint, searchList, dealList
local selected, editing, pending, ticker

local function money(c) return GetMoneyString(c, true) end

local function label(parent, text, font)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
  fs:SetText(text)
  return fs
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

-- A fixed pool of row buttons over items(), scrolled with the mouse wheel.
local function makeList(parent, n, h, items, fill, onClick)
  local list = CreateFrame("Frame", nil, parent)
  list:SetHeight(n * h)
  list.rows, list.offset = {}, 0
  for i = 1, n do
    local r = CreateFrame("Button", nil, list)
    r:SetHeight(h)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * h)
    r:SetPoint("TOPRIGHT", 0, -(i - 1) * h)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r.text = label(r, "")
    r.text:SetPoint("TOPLEFT", 4, -3)
    r.text:SetPoint("TOPRIGHT", -4, -3)
    r.sub = label(r, "", "GameFontHighlightSmall")
    r.sub:SetPoint("BOTTOMLEFT", 4, 3)
    r.sub:SetPoint("BOTTOMRIGHT", -4, 3)
    for _, fs in ipairs({ r.text, r.sub }) do
      fs:SetJustifyH("LEFT")
      fs:SetWordWrap(false)
    end
    r:SetScript("OnClick", function(self) onClick(self.item, self.index) end)
    list.rows[i] = r
  end
  function list.refresh()
    local all = items()
    list.offset = math.max(0, math.min(list.offset, #all - n))
    for i, r in ipairs(list.rows) do
      local k = list.offset + i
      r.item, r.index = all[k], k
      if all[k] then
        fill(r, all[k], k)
        r:Show()
      else
        r:Hide()
      end
    end
  end
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(_, delta)
    list.offset = list.offset - delta
    list.refresh()
  end)
  return list
end

local function fillSearch(r, s, i)
  r.text:SetText(s.name .. (s.rotate and "" or " |cff808080(off)|r"))
  if i == selected then r:LockHighlight() else r:UnlockHighlight() end
end

local function fillDeal(r, d)
  local c = d.quality and ITEM_QUALITY_COLORS[d.quality]
  r.text:SetText((c and c.hex or "|cffffffff") .. d.name .. "|r"
    .. (d.isNew and "  |cff40ff40NEW|r" or "")
    .. (d.deal.vendorFlip and "  |cffffff00VENDOR|r" or "")
    .. (d.uncollected and "  |cffff80ffUNCOLLECTED|r" or ""))
  local profit = math.max(d.deal.profit or 0, d.deal.vendorProfit or 0)
  local marketROI = d.market and d.deal.roi and d.deal.profit >= (d.deal.vendorProfit or 0) -- ROI of the profit shown
  r.sub:SetText(money(d.row.min)
    .. (d.market and ("   mkt " .. money(d.market) .. " (" .. (d.source or "?") .. ")") or "")
    .. "   +" .. money(profit)
    .. (marketROI and ("   %d%%"):format(d.deal.roi * 100) or "")) -- vendor flips show no ROI
end

-- AuctionHouseFrame loads on demand, so it may not exist yet during the first AUCTION_HOUSE_SHOW.
local docked
local function dock()
  if docked or not AuctionHouseFrame then return end
  docked = true
  panel:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
  toggle:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "TOPRIGHT", 0, 2)
end

-- Header, Buy state and key hint; runs every second while the panel is shown.
local function tick()
  dock()
  houseText:SetText((QF.house() == "G" and "Goblin AH" or "Faction AH") .. " · " .. math.floor(QF.cut() * 100 + 0.5) .. "% cut")
  local sc = QF.scanState()
  local left = sc.nextIn or 0
  countdown:SetText(sc.running and "Scanning..." or left > 0 and ("Next scan in %d:%02d"):format(math.floor(left / 60), left % 60) or "Scan ready")
  scanBtn:SetEnabled(not sc.running and left <= 0)
  local key = GetBindingKey("QUICKFLIPS_NEXT")
  hint:SetText(key and ("Next search key: " .. key) or "Set a key in Key Bindings > QuickFlips")
  local t = QF.snipe.target
  local fresh = t and GetTime() - t.t <= 120
  buy:SetEnabled((fresh and not pending and QF.ahOpen and GetMoney() >= t.buyout) and true or false)
  buy:SetText(pending and "Buying..." or fresh and ("Buy " .. t.name .. " for " .. money(t.buyout)) or "Buy")
end

local function refresh()
  if not panel then return end
  searchList.refresh()
  dealList.refresh()
  local st = QF.snipe
  statusText:SetText((st.current and st.current.name or "No search yet") .. " · " .. (STATUS[st.status] or (#st.deals .. " deals")))
  editBtn:SetEnabled(selected ~= nil)
  delBtn:SetEnabled(selected ~= nil)
  tick()
end
QF.onDeals[#QF.onDeals + 1] = refresh
QF.onTarget[#QF.onTarget + 1] = refresh

-- Search editor ------------------------------------------------------------
local FIELDS = { -- key, label, x, y, width
  { "name", "Name", 110, -34, 240 },
  { "text", "Search text", 110, -60, 240 },
  { "minLevel", "Min level", 110, -86, 40 },
  { "maxLevel", "Max level", 290, -86, 40 },
  { "ilvlMin", "Min item lvl", 110, -112, 40 },
  { "ilvlMax", "Max item lvl", 290, -112, 40 },
  { "maxPct", "Max % market", 110, -138, 40 },
  { "minProfit", "Min profit (g)", 290, -138, 60 },
  { "suffixes", "Suffixes", 110, -164, 240 },
}
local CHECKS = { -- key, label, x, y
  { "q2", "Uncommon", 14, -218 }, { "q3", "Rare", 124, -218 }, { "q4", "Epic", 234, -218 },
  { "c" .. Enum.ItemClass.Armor, "Armor", 14, -260 }, { "c" .. Enum.ItemClass.Weapon, "Weapon", 104, -260 },
  { "c" .. Enum.ItemClass.Recipe, "Recipe", 194, -260 }, { "c" .. Enum.ItemClass.Miscellaneous, "Misc", 284, -260 },
  { "uncollected", "Uncollected only", 14, -302 }, { "vendor", "Flag vendor flips", 184, -302 },
  { "sound", "Sound", 14, -326 }, { "rotate", "Include in rotation", 184, -326 },
}
local QUALITIES = { 2, 3, 4 }
local CLASSES = { Enum.ItemClass.Armor, Enum.ItemClass.Weapon, Enum.ItemClass.Recipe, Enum.ItemClass.Miscellaneous }
local FLAGS = { "uncollected", "vendor", "sound", "rotate" }

local function trim(s) return (s:match("^%s*(.-)%s*$")) end

local function openEditor(i)
  local o = QF.db.opt
  local s = i and QF.db.searches[i] or { name = "", text = "", classes = {}, qualities = { 2, 3, 4 }, minLevel = 0,
    maxLevel = 0, ilvlMin = 0, ilvlMax = 0, maxPct = o.defaultMaxPct, minProfit = o.defaultMinProfit, suffixes = {},
    uncollected = false, vendor = true, sound = true, rotate = true }
  editing = i and s -- the table, not the index: Delete stays clickable while the editor is open
  local inp, chk = editor.inputs, editor.checks
  for _, f in ipairs(FIELDS) do inp[f[1]]:SetText(tostring(s[f[1]])) end -- the next three overwrite
  inp.maxPct:SetText(("%g"):format(s.maxPct * 100))
  inp.minProfit:SetText(("%g"):format(s.minProfit / 10000))
  inp.suffixes:SetText(table.concat(s.suffixes, ", "))
  for _, c in ipairs(CHECKS) do chk[c[1]]:SetChecked(false) end
  for _, q in ipairs(s.qualities) do if chk["q" .. q] then chk["q" .. q]:SetChecked(true) end end
  for _, c in ipairs(s.classes) do
    local cb = type(c) == "number" and chk["c" .. c] -- subclass entries ({class=, sub=}) have no checkbox
    if cb then cb:SetChecked(true) end
  end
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
    if key ~= "name" and key ~= "text" and key ~= "suffixes" then
      local txt = trim(inp[key]:GetText())
      n[key] = txt == "" and 0 or tonumber(txt)
      if not n[key] or n[key] < 0 then return fail("Not a valid number: " .. f[2]) end
    end
  end
  local s = { name = name, text = trim(inp.text:GetText()), classes = {}, qualities = {}, suffixes = {},
    minLevel = math.floor(n.minLevel), maxLevel = math.floor(n.maxLevel),
    ilvlMin = math.floor(n.ilvlMin), ilvlMax = math.floor(n.ilvlMax),
    maxPct = n.maxPct / 100, minProfit = math.floor(n.minProfit * 10000 + 0.5) }
  for sfx in inp.suffixes:GetText():gmatch("[^,]+") do
    sfx = trim(sfx)
    if sfx ~= "" then s.suffixes[#s.suffixes + 1] = sfx end
  end
  for _, q in ipairs(QUALITIES) do
    if chk["q" .. q]:GetChecked() then s.qualities[#s.qualities + 1] = q end
  end
  for _, c in ipairs(CLASSES) do
    if chk["c" .. c]:GetChecked() then s.classes[#s.classes + 1] = c end
  end
  for _, k in ipairs(FLAGS) do s[k] = chk[k]:GetChecked() and true or false end
  at = at or #searches + 1 -- new, or the search being edited was deleted meanwhile
  searches[at] = s
  selected = at
  editor:Hide()
  refresh()
end

local function createEditor()
  editor = CreateFrame("Frame", nil, panel, TPL)
  editor:SetFrameStrata("HIGH")
  editor:SetPoint("TOPLEFT", 176, -26)
  editor:SetPoint("BOTTOMRIGHT", -4, 40)
  label(editor, "Saved search", "GameFontHighlight"):SetPoint("TOP", 0, -5)
  editor.inputs, editor.checks = {}, {}
  for i, f in ipairs(FIELDS) do
    local eb = CreateFrame("EditBox", nil, editor, "InputBoxTemplate")
    eb:SetAutoFocus(false)
    eb:SetScript("OnTabPressed", function() -- Tab / Shift-Tab: next / previous input, wrapping
      editor.inputs[FIELDS[(i + (IsShiftKeyDown() and -2 or 0)) % #FIELDS + 1][1]]:SetFocus()
    end)
    eb:SetSize(f[5], 20)
    eb:SetPoint("TOPLEFT", f[3], f[4])
    label(editor, f[2], "GameFontNormalSmall"):SetPoint("RIGHT", eb, "LEFT", -10, 0)
    editor.inputs[f[1]] = eb
  end
  label(editor, "Separate suffixes with commas, e.g. of the Monkey, of the Bear", "GameFontDisableSmall"):SetPoint("TOPLEFT", 14, -188)
  label(editor, "Quality", "GameFontNormalSmall"):SetPoint("TOPLEFT", 14, -206)
  label(editor, "Class (none = all)", "GameFontNormalSmall"):SetPoint("TOPLEFT", 14, -248)
  label(editor, "Options", "GameFontNormalSmall"):SetPoint("TOPLEFT", 14, -290)
  for _, c in ipairs(CHECKS) do
    local cb = CreateFrame("CheckButton", nil, editor, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", c[3], c[4])
    label(cb, c[2], "GameFontHighlightSmall"):SetPoint("LEFT", cb, "RIGHT", 2, 0)
    editor.checks[c[1]] = cb
  end
  editor.err = label(editor, "", "GameFontRedSmall")
  editor.err:SetPoint("BOTTOMLEFT", 14, 44)
  button(editor, "Cancel", 90, function() editor:Hide() end):SetPoint("BOTTOMRIGHT", -12, 12)
  button(editor, "Save", 90, saveEditor):SetPoint("BOTTOMRIGHT", -108, 12)
  editor:Hide()
end

local function createConfirm()
  confirm = CreateFrame("Frame", nil, panel, TPL)
  confirm:SetFrameStrata("DIALOG")
  confirm:SetSize(300, 110)
  confirm:SetPoint("CENTER")
  label(confirm, "Delete search", "GameFontHighlight"):SetPoint("TOP", 0, -5)
  confirm.text = label(confirm, "", "GameFontHighlight")
  confirm.text:SetPoint("TOP", 0, -40)
  button(confirm, "Delete", 100, function()
    table.remove(QF.db.searches, confirm.index)
    selected = nil
    confirm:Hide()
    refresh()
  end):SetPoint("BOTTOMLEFT", 30, 14)
  button(confirm, "Cancel", 100, function() confirm:Hide() end):SetPoint("BOTTOMRIGHT", -30, 14)
  confirm:Hide()
end

-- Buy (rule 1): OnClick holds only the restricted call; all bookkeeping lives in PostClick.
local function createBuy()
  buy = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  buy:RegisterForClicks("LeftButtonUp")
  buy:SetSize(300, 22)
  buy:SetPoint("BOTTOMRIGHT", -10, 12)
  buy:SetText("Buy")
  buy:GetFontString():SetWidth(284) -- long item names end in "..." instead of spilling out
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

local function create()
  panel = CreateFrame("Frame", nil, UIParent, TPL)
  QF.panel = panel
  panel:SetSize(560, 520)
  panel:SetClampedToScreen(true) -- at UI scale 1 the AH plus this panel is wider than a 16:9 screen
  label(panel, "QuickFlips", "GameFontHighlight"):SetPoint("TOP", 0, -5)

  houseText = label(panel, "")
  houseText:SetPoint("TOPLEFT", 14, -34)
  scanBtn = button(panel, "Scan", 80, function() QF.startScan() end)
  scanBtn:SetPoint("TOPRIGHT", -12, -29)
  countdown = label(panel, "", "GameFontHighlightSmall")
  countdown:SetPoint("RIGHT", scanBtn, "LEFT", -8, 0)

  label(panel, "Saved searches"):SetPoint("TOPLEFT", 14, -62)
  searchList = makeList(panel, 18, 18, function() return QF.db.searches end, fillSearch, function(_, i)
    selected = i
    refresh()
  end)
  searchList:SetPoint("TOPLEFT", 10, -78)
  searchList:SetWidth(164)
  local newBtn = button(panel, "New", 52, function() openEditor(nil) end)
  newBtn:SetPoint("TOPLEFT", 10, -408)
  editBtn = button(panel, "Edit", 52, function() if selected then openEditor(selected) end end)
  editBtn:SetPoint("LEFT", newBtn, "RIGHT", 4, 0)
  delBtn = button(panel, "Delete", 52, function()
    if not selected then return end
    confirm.index = selected
    confirm.text:SetText("Delete \"" .. QF.db.searches[selected].name .. "\"?")
    confirm:Show()
  end)
  delBtn:SetPoint("LEFT", editBtn, "RIGHT", 4, 0)

  label(panel, "Deals"):SetPoint("TOPLEFT", 186, -62)
  dealList = makeList(panel, 11, 32, function() return QF.snipe.deals end, fillDeal, function(d) QF.openDeal(d) end)
  dealList:SetPoint("TOPLEFT", 182, -78)
  dealList:SetWidth(366)

  statusText = label(panel, "", "GameFontHighlight")
  statusText:SetPoint("BOTTOMLEFT", 14, 44)
  statusText:SetWidth(300) -- stays clear of the key hint on the right
  statusText:SetJustifyH("LEFT")
  statusText:SetWordWrap(false)
  hint = label(panel, "", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMRIGHT", -14, 44)
  button(panel, "Next search", 120, QuickFlips_Next):SetPoint("BOTTOMLEFT", 10, 12)
  button(panel, "Ledger", 90, function() QF.toggleLedger() end):SetPoint("BOTTOMLEFT", 136, 12)
  createBuy()
  createEditor()
  createConfirm()

  panel:SetScript("OnShow", function()
    refresh()
    ticker = C_Timer.NewTicker(1, tick)
  end)
  panel:SetScript("OnHide", function()
    if ticker then ticker:Cancel() end
    ticker = nil
  end)
  panel:Hide() -- so the first Show runs OnShow

  toggle = button(UIParent, "QuickFlips", 96, function() QF.togglePanel() end)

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

QF.onAH(function(open)
  if open then
    if not panel then create() end
    panel:Show()
    toggle:Show()
  elseif panel then
    panel:Hide()
    toggle:Hide()
  end
end)

QF.ui = { label = label, button = button, makeList = makeList } -- for LedgerUI.lua
