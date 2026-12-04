local _, ns = ...
local QF = ns.QF or {}
ns.QF = QF
local Core = ns.Core

local TPL = "BasicFrameTemplateWithInset" -- present on Forever (Blizzard_UIPanelTemplates, Mainline family)
local ICON = "Interface\\AddOns\\QuickFlips\\Media\\Icon" -- the addon's logo, as the TOC's IconTexture
local RED, GREY = "|cffff4a3a", "|cff808080" -- the re-hosted pages' colours (ui.RED, ui.GREY)
-- Blizzard's own AH favourite atlas: a star for a deal
local STAR = "|A:auctionhouse-icon-favorite:12:12|a"
local MONEY = 82 -- a money column: "999g 99s 99c" in a small font, coin offsets included
local AH_ONLY = "Open the Auction House"

local panel, toggle, editor, buy, scanBtn, options, dockBtn, houseText, scanText
local pages, tabs = {}, {}
local shown = "snipe"
-- docked: anchored beside the AH now; size: the scale in use (opt.size, or the largest size that fits when it
-- doesn't); tooWide: floating because docking didn't fit; noted: the float note was printed this session
local selected, pending, ticker, docked, size, noted, tooWide, dockTop -- selected: the search last saved or chosen

-- Style (docs/V2_PHASE2B_SPEC.md 4) -------------------------------------------------------------------------
-- Colour tokens (hex); "|cff" .. C.x colours inline text, ui.rgb(C.x) gives r, g, b.
local C = { gold = "ffd100", white = "ffffff", body = "e6e0d6", sec = "c2bcb2", dim = "8a8580", warn = "e8b45a",
  plus = "5fe08f", minus = "ff8a7a", line = "3d3a36", line2 = "4d4842", frame = "6b665f", chip = "2c2925", head = "2c2925",
  ink = "0b0b0b", off = "0d0c0a" }
local function rgb(hex) return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 end
-- The four text sizes: gold, white and disabled font objects (Friz Quadrata with a shadow; heights checked on forever)
local FONTS = { [20] = { "GameFontNormalHuge", "GameFontHighlightHuge", "GameFontDisableHuge" },
  [16] = { "GameFontNormalLarge", "GameFontHighlightLarge", "GameFontDisableLarge" },
  [14] = { "GameFontNormalMed3", "GameFontHighlightMedium", "GameFontDisableMed3" },
  [12] = { "GameFontNormal", "GameFontHighlight", "GameFontDisable" } }
-- The verdict scale by Core.band name: fill, text, glyph, edge
local BANDS = { ["Very low"] = { "76eecb", C.ink, "down" }, Low = { "43c09f", C.ink, "down" }, Fair = { "7e7a73", C.white, "square" },
  High = { "a14400", C.white, "up" }, ["Very high"] = { "6f0e0f", C.white, "up", "b4473f" } }
local BADGES = { new = { "2a2200", "6b5600", "ffd100" }, uncollected = { "1e1030", "5a3a80", "d9a8ff" },
  risky = { "2a0806", "7a2018", "ff8a7a" }, vendor = { "0f2207", "2d5a1a", "8fe36f" }, stale = { "2a1a00", "6b4a00", "ffb84a" },
  crowd = { "2a1a00", "6b4a00", "ffb84a" }, notin = { "10202a", "2a5470", "8fd0ff" },
  yours = { "1e1b18", "4d4842", "e6e0d6" }, rare = { "0a1830", "1f4a80", "5aa8ff" }, epic = { "1e0a2e", "5e2a8a", "c88cff" },
  supply = { "2a1200", "7a3600", "ff9a40" } }
-- Glyphs WoW's fonts can't draw, as verified art (4.3). The sort arrow's two states are Blizzard's own tex coords;
-- if the art points the other way in game, swap these two (open check 11).
local ARROW, ARROW_UP, ARROW_DOWN = "auctionhouse-ui-sortarrow", { 0, 1, 0, 1 }, { 0, 1, 1, 0 }
local CHECK, ALERT = "auctionhouse-icon-checkmark", "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"

local function paint(t, hex, a) local r, g, b = rgb(C[hex] or hex); t:SetColorTexture(r, g, b, a or 1) end

-- Builders ------------------------------------------------------------------
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
local function num(n) return (tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) end -- 1,183

local function label(parent, text, font)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
  fs:SetText(text)
  return fs
end

-- A font string in one of the four sizes, coloured by a token (or a hex): gold uses the gold object.
local function text(parent, px, token)
  local fs = parent:CreateFontString(nil, "OVERLAY", FONTS[px][token == "gold" and 1 or 2])
  if token and token ~= "gold" and token ~= "white" then fs:SetTextColor(rgb(C[token] or token)) end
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

-- A fill (BACKGROUND) or a 1 px edge (BORDER, four textures: .t .b .l .r); :set(hex, a) recolours, :show(on).
local function fill(f, hex, a, layer)
  local t = f:CreateTexture(nil, layer or "BACKGROUND")
  t:SetAllPoints()
  paint(t, hex, a)
  t.set = function(self, h, x) paint(self, h, x) end
  t.show = function(self, on) self:SetShown(on) end
  return t
end
local function edge(f, hex, px, a)
  px = px or 1
  local e = {}
  for k, p in pairs({ t = { "TOPLEFT", "TOPRIGHT" }, b = { "BOTTOMLEFT", "BOTTOMRIGHT" }, l = { "TOPLEFT", "BOTTOMLEFT" },
    r = { "TOPRIGHT", "BOTTOMRIGHT" } }) do
    local t = f:CreateTexture(nil, "BORDER")
    t:SetPoint(p[1])
    t:SetPoint(p[2])
    if k == "t" or k == "b" then t:SetHeight(px) else t:SetWidth(px) end
    e[k] = t
  end
  function e:set(h, x) for _, k in ipairs({ "t", "b", "l", "r" }) do paint(self[k], h, x) end end
  function e:show(on) for _, k in ipairs({ "t", "b", "l", "r" }) do self[k]:SetShown(on) end end
  e:set(hex, a)
  return e
end

-- An item row's clicks (ledger 280, 281). of(self): the row's item as QF.showPrice takes it ({ id } or { key, sfx,
-- name }), or nil. Right-click: QF.showPrice(of(self)), or right(self) when given (Price check's own rows). Shift +
-- left-click: the item's name with its suffix ("Bandit Cinch of the Monkey": Forever's server lists that suffix only,
-- ledger 289; no suffix, "any" or one not learned: the base name) into Blizzard's search box, the one call on a
-- Blizzard frame (DECISION 281: the player presses Blizzard's Search; nothing runs Blizzard's search for them). Any
-- other click: left. Right and Shift send nothing and skip left. Never on a restricted button (P13: Buy, Post, Confirm post and Cancel keep their
-- one call and LeftButtonUp only).
local itemRow = {} -- click and hint (a local table: this file is at Lua's 200 locals)
do
  local HINT = "Right-click: open in Price check. Shift-click: put its name in Blizzard's search box (Buy tab)."
  local function findInBlizzard(self, x)
    local id = x.id or (x.key and Core.itemIDFromKey(x.key))
    local base, sfx = id and (QF.db.names[id] or C_Item.GetItemInfo(id)), x.onlySfx or x.sfx or QF.sfxOfKey(x.key)
    local name = base and sfx and sfx ~= "0" and sfx ~= "?" and (base .. " " .. sfx) or base or x.name
    local put = false
    if name and AuctionHouseFrame and AuctionHouseFrame:IsShown() then put = AuctionHouseFrame:SetSearchText(name) == true end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(put and "Press Search in Blizzard's Buy tab" or "Open Blizzard's Buy tab first", 1, 1, 1, 1, true)
    GameTooltip:Show()
  end
  function itemRow.click(b, left, of, right)
    b.itemOf = of
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, button, ...)
      if button == "RightButton" then
        if right then return right(self) end
        local x = of(self)
        if x then QF.showPrice(x) end
      elseif IsShiftKeyDown() and of(self) then
        findInBlizzard(self, of(self))
      elseif left then
        left(self, button, ...)
      end
    end)
  end
  function itemRow.hint(self) -- the item rows' last tooltip line: their clicks are never hidden
    if self.itemOf and self.itemOf(self) then GameTooltip:AddLine(HINT, 0.76, 0.74, 0.7, true) end
  end
end

-- GameTooltip on hover from fn(frame): a text (white, wrapped), or a gold title and a list of lines; nil: none.
-- A disabled button still explains itself. Price check's (docs/V043_SPEC.md 17.2): a title { l, r, rc } is a label and
-- its value; a line { l, r, lc, rc } a label and its value (white unless a token), { h } a gold header, { note } a grey
-- wrapped note, { gap = true } a blank line; any other line a white wrapped text.
local function tip(f, fn)
  if f.SetMotionScriptsWhileDisabled then f:SetMotionScriptsWhileDisabled(true) end
  f:EnableMouse(true)
  f:SetScript("OnEnter", function(self)
    local title, lines = fn(self)
    if not title then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local function pair(l, r, lc, rc, gold)
      local a, b, c = rgb(C[lc] or lc or C.white)
      if gold then a, b, c = 1, 0.82, 0 end -- SetText's gold
      local d, e, g = rgb(C[rc] or rc or C.white)
      GameTooltip:AddDoubleLine(l, r, a, b, c, d, e, g)
    end
    if type(title) == "table" then pair(title.l, title.r, nil, title.rc, true)
    elseif lines then GameTooltip:SetText(title, 1, 0.82, 0, 1, true) else GameTooltip:SetText(title, 1, 1, 1, 1, true) end
    for _, l in ipairs(lines or {}) do
      if type(l) ~= "table" then GameTooltip:AddLine(l, 1, 1, 1, true)
      elseif l.h then GameTooltip:AddLine(l.h, 1, 0.82, 0)
      elseif l.note then local r, g, b = rgb(C.sec); GameTooltip:AddLine(l.note, r, g, b, true)
      elseif l.gap then GameTooltip:AddLine(" ")
      else pair(l.l, l.r, l.lc, l.rc) end
    end
    itemRow.hint(self)
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function button(parent, text, w, onClick, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, h or 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

-- A button's rank: primary (red, 16 px), secondary (red, 14 px), quiet (grey art, 14 px), link (12 px gold, white on
-- hover). Buttons that change rank at refresh call it again.
local KIND_PX = { primary = 16, secondary = 14, quiet = 14, link = 12 }
local function setKind(b, kind)
  local f = FONTS[KIND_PX[kind]]
  b.kind = kind
  b:SetNormalFontObject(kind == "quiet" and f[2] or f[1])
  b:SetHighlightFontObject(f[2])
  b:SetDisabledFontObject(f[3])
  for _, k in ipairs({ "Left", "Middle", "Right" }) do -- UIPanelButtonTemplate's art
    local t = b[k]
    if type(t) == "table" then
      t:SetDesaturated(kind == "quiet")
      local v = kind == "quiet" and 0.55 or 1
      t:SetVertexColor(v, v, v)
    end
  end
end

-- kind: primary, secondary, quiet, link (a plain button sized to its text when w is nil) or icon (a plain button).
local function btn(parent, kind, w, h, text, onClick)
  local b
  if kind == "link" or kind == "icon" then
    b = CreateFrame("Button", nil, parent)
    if kind == "link" then
      local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
      fs:SetPoint("CENTER")
      b:SetFontString(fs)
      setKind(b, "link")
    end
  else
    b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    setKind(b, kind)
  end
  b:SetSize(w or 10, h)
  if text then b:SetText(text) end
  if kind == "link" and not w then b.fit = true; b:SetWidth(b:GetFontString():GetStringWidth() + 4) end
  if onClick then b:SetScript("OnClick", onClick) end
  return b
end
-- A label change; a link sized to its text keeps fitting it.
local function relabel(b, t)
  b:SetText(t)
  if b.fit then b:SetWidth(b:GetFontString():GetStringWidth() + 4) end
end

-- A segmented control: the chosen part secondary, the others quiet, 1 px apart; w: one width or a list.
-- :set(i) chooses, :enable(i, on, why) greys a part (its tooltip says why); s.tips[i]: an enabled part's tooltip.
local function seg(parent, labels, h, onPick, w)
  local s = CreateFrame("Frame", nil, parent)
  s.parts, s.reasons, s.tips = {}, {}, {}
  local x = 0
  for i, l in ipairs(labels) do
    local pw = type(w) == "table" and w[i] or w or 80
    local b = btn(s, "quiet", pw, h, l, function() onPick(i) end)
    b:SetPoint("TOPLEFT", x, 0)
    tip(b, function() return s.reasons[i] or s.tips[i] end)
    s.parts[i], x = b, x + pw + 1
  end
  s:SetSize(x - 1, h)
  function s:set(i)
    self.i = i
    for k, b in ipairs(self.parts) do setKind(b, k == i and "secondary" or "quiet") end
  end
  function s:enable(i, on, why)
    self.parts[i]:SetEnabled(on)
    self.reasons[i] = not on and why or nil
  end
  return s
end

-- An 8 x 8 square (the Fair glyph, evidence pips, the rotation dot): :set(on, hex) fills it, off is a 1 px frame edge
-- around a dark fill.
local function square(parent)
  local q = CreateFrame("Frame", nil, parent)
  q:SetSize(8, 8)
  local e = q:CreateTexture(nil, "ARTWORK")
  e:SetAllPoints()
  local f = q:CreateTexture(nil, "ARTWORK", nil, 1)
  f:SetPoint("TOPLEFT", 1, -1)
  f:SetPoint("BOTTOMRIGHT", -1, 1)
  function q:set(on, hex)
    paint(e, on and (hex or C.gold) or C.frame)
    paint(f, on and (hex or C.gold) or C.off)
  end
  q:set(false)
  return q
end

-- Evidence pips: three squares 2 apart; :set(n) fills the first n (Solid 3, Some 2, Thin 1).
local function pips(parent)
  local p = CreateFrame("Frame", nil, parent)
  p:SetSize(28, 8)
  p.sq = {}
  for i = 1, 3 do
    p.sq[i] = square(p)
    p.sq[i]:SetPoint("LEFT", (i - 1) * 10, 0)
  end
  function p:set(n) for i, q in ipairs(self.sq) do q:set(i <= (n or 0)) end end
  return p
end

-- A chip: the chip fill, a line2 edge, a 10 px check and px text (default 14), pad px each side (default 10);
-- :set(text, on, color) sizes it to its text: on = gold edge plus the check.
local function chip(parent, h, px, pad)
  pad = pad or 10
  local c = CreateFrame("Button", nil, parent)
  c:SetHeight(h)
  c.bg = fill(c, C.chip)
  c.edge = edge(c, C.line2)
  c.check = c:CreateTexture(nil, "ARTWORK")
  c.check:SetAtlas(CHECK)
  c.check:SetSize(10, 10)
  c.check:SetPoint("LEFT", pad, 0)
  c.label = text(c, px or 14, "white")
  function c:set(t, on, color)
    self.on = on and true or false
    self.label:SetText(t)
    if color then self.label:SetTextColor(rgb(C[color] or color)) end
    self.check:SetShown(self.on)
    self.edge:set(self.on and C.gold or C.line2)
    self.label:SetPoint("LEFT", self.on and pad + 14 or pad, 0)
    self:SetWidth((self.on and 14 or 0) + self.label:GetStringWidth() + 2 * pad)
  end
  return c
end

-- A badge (NEW, Uncollected, Risky, Vendor flip, Stale, You hold N): 20 tall (18 in a meta line), 12 px text;
-- :set(text, tip) sizes it to its text + 12.
local function badgeOf(parent, kind, h)
  local k = BADGES[kind]
  local b = CreateFrame("Frame", nil, parent)
  b:SetHeight(h or 20)
  fill(b, k[1])
  edge(b, k[2])
  b.label = text(b, 12, k[3])
  b.label:SetPoint("CENTER")
  function b:set(t, why)
    self.label:SetText(t)
    self.tipText = why
    self:SetWidth(self.label:GetStringWidth() + 12)
  end
  tip(b, function(self) return self.tipText end)
  return b
end

-- The verdict chip, 64 x 22: the band's fill, glyph and "39%"; :set(pct, band), or :set(nil) for the No price look
-- (no fill, a dim edge; v.tipText is its tooltip then, set by the caller). noun: what the % is of ("resale", or
-- "fair value" by default).
local function vchip(parent, noun)
  local v = CreateFrame("Frame", nil, parent)
  v:SetSize(64, 22)
  v.bg = fill(v, C.chip)
  v.edge = edge(v, C.dim)
  v.glyph = v:CreateTexture(nil, "ARTWORK")
  v.label = text(v, 12, "white")
  function v:set(pct, band)
    local b = band and BANDS[band]
    self.pct, self.band = pct, b and band
    self.bg:SetShown(b ~= nil)
    if b then self.bg:set(b[1]) end
    self.edge:show(not b or b[4] ~= nil)
    self.edge:set(b and b[4] or C.dim)
    self.label:SetText(b and (pct .. "%") or "No price")
    self.label:SetTextColor(rgb(b and b[2] or C.sec))
    self.glyph:SetShown(b ~= nil)
    local gw = 0
    if b then
      if b[3] == "square" then
        self.glyph:SetColorTexture(1, 1, 1, 1)
        gw = 8
      else
        self.glyph:SetAtlas(ARROW)
        self.glyph:SetDesaturated(true) -- tinted below from grey, not from the art's own colour
        self.glyph:SetTexCoord(unpack(b[3] == "up" and ARROW_UP or ARROW_DOWN))
        gw = 10
      end
      self.glyph:SetSize(gw, gw)
      self.glyph:SetVertexColor(rgb(b[2]))
    end
    local w = (gw > 0 and gw + 4 or 0) + self.label:GetStringWidth()
    local x = math.floor((64 - w) / 2)
    self.glyph:SetPoint("LEFT", x, 0)
    self.label:SetPoint("LEFT", x + (gw > 0 and gw + 4 or 0), 0)
  end
  tip(v, function(self)
    return self.band and (self.band .. ": " .. self.pct .. "% of " .. (noun or "fair value")) or self.tipText
  end)
  v:set(nil)
  return v
end

-- A key cap: a 1 px gold edge round the 12 px gold key name, padding 5; :set(key) hides it without a key.
local function keycap(parent)
  local k = CreateFrame("Frame", nil, parent)
  k:SetHeight(20)
  edge(k, C.gold)
  k.label = text(k, 12, "gold")
  k.label:SetPoint("CENTER")
  function k:set(name)
    self:SetShown(name ~= nil)
    self.label:SetText(name or "")
    self:SetWidth(self.label:GetStringWidth() + 10)
  end
  return k
end

-- Text x so that a w px label centred on c stays within lo..hi.
local function clampX(c, w, lo, hi) return math.max(lo, math.min(hi - w, math.floor(c - w / 2 + 0.5))) end

-- The price ruler over W px (7.9): built once; :set(price, f) draws Core.ruler's zones, the fair tick, the price
-- marker, the typical bracket and their labels (offsets from its top-left), and hides itself without a fair value.
local ZONE_TIPS = { "Very low: under 50% of fair value", "Low: 50-80% of fair value", "Fair: 80-110% of fair value",
  "High: 110-150% of fair value", "Very high: over 150% of fair value" }
local BAND_NAMES = { "Very low", "Low", "Fair", "High", "Very high" }
local function ruler(parent, W)
  local r = CreateFrame("Frame", nil, parent)
  r:SetSize(W, 76)
  local function bar(layer, hex, w, h)
    local t = r:CreateTexture(nil, layer)
    paint(t, hex)
    t:SetSize(w, h)
    return t
  end
  r.title = text(r, 12, "gold")
  r.title:SetPoint("TOPLEFT", 0, -4)
  r.fair = text(r, 12, "gold")
  r.zones = {}
  for i = 1, 5 do
    local z = CreateFrame("Frame", nil, r)
    z:SetHeight(6)
    z.bg = fill(z, C.chip, 1, "ARTWORK")
    z.edge = edge(z, BANDS["Very high"][4])
    tip(z, function(self) return self.tipText end)
    r.zones[i] = z
  end
  r.tick = bar("OVERLAY", C.gold, 2, 18) -- +22..+40
  r.marker = r:CreateTexture(nil, "OVERLAY", nil, 1) -- +23..+31
  r.marker:SetAtlas(ARROW)
  r.marker:SetDesaturated(true) -- white, whatever the art's own colour
  r.marker:SetTexCoord(unpack(ARROW_DOWN))
  r.marker:SetSize(10, 8)
  r.line = bar("OVERLAY", C.body, 10, 2) -- the bracket, +28..+30 with 2 x 5 ticks from +25
  r.lend, r.rend = bar("OVERLAY", C.body, 2, 5), bar("OVERLAY", C.body, 2, 5)
  r.bracket = CreateFrame("Frame", nil, r)
  r.bracket:SetHeight(6)
  tip(r.bracket, function()
    return "Typical: the middle half of your suffix's values: similar items' and this item's own listings."
  end)
  r.mark = text(r, 12, "white") -- +42
  r.lo, r.hi, r.typical = text(r, 12, "sec"), text(r, 12, "sec"), text(r, 12, "sec") -- +60
  r.lo:SetPoint("TOPLEFT", 0, -60)
  r.hi:SetPoint("TOPRIGHT", 0, -60)
  function r:set(price, f)
    local u = Core.ruler(price, f, W)
    self:SetShown(u ~= nil)
    if not u then return end
    self.title:SetText("Where " .. QF.money(price, "exact") .. " sits")
    self.fair:SetText("Fair " .. QF.money(f.v, "table"))
    local fw = self.fair:GetStringWidth()
    self.fair:SetPoint("TOPLEFT", clampX(u.fair, fw, self.title:GetStringWidth() + 8, W), -4)
    for i, z in ipairs(self.zones) do
      local zone = u.zones[i]
      z:SetShown(zone ~= nil)
      if zone then
        local name = BAND_NAMES[zone[3]]
        z:SetPoint("TOPLEFT", zone[1], -32)
        z:SetWidth(zone[2] - zone[1])
        z.bg:set(BANDS[name][1])
        z.edge:show(BANDS[name][4] ~= nil)
        z.tipText = ZONE_TIPS[zone[3]]
      end
    end
    self.tick:SetPoint("TOPLEFT", u.fair - 1, -22)
    self.marker:SetPoint("TOPLEFT", u.price - 5, -23)
    local pct = Core.band(price, f.v)
    self.mark:SetText(QF.money(price, "exact") .. " · " .. pct .. "%")
    local mw = self.mark:GetStringWidth()
    self.mark:SetPoint("TOPLEFT", clampX(u.price, mw, u.price < 60 and 46 or 0, u.price > W - 60 and W - 46 or W), -42)
    self.lo:SetText(QF.money(u.lo, "table"))
    self.hi:SetText(QF.money(u.hi, "table"))
    local typ = u.t1 ~= nil
    for _, x in ipairs({ self.line, self.lend, self.rend, self.bracket, self.typical }) do x:SetShown(typ) end
    if typ then
      self.line:SetPoint("TOPLEFT", u.t1, -28)
      self.line:SetWidth(math.max(2, u.t2 - u.t1))
      self.lend:SetPoint("TOPLEFT", u.t1, -25)
      self.rend:SetPoint("TOPLEFT", math.max(u.t1, u.t2 - 2), -25)
      self.bracket:SetPoint("TOPLEFT", u.t1, -25)
      self.bracket:SetWidth(math.max(2, u.t2 - u.t1))
      self.typical:SetText("typical " .. QF.money(f.p25, "table") .. "-" .. QF.money(f.p75, "table"))
      self.typical:SetPoint("TOPLEFT", clampX((u.t1 + u.t2) / 2, self.typical:GetStringWidth(), 56, W - 56), -60)
    end
    self.u = u
  end
  return r
end

-- The funnel (7.4): up to max stages in one row, each a 16 px number, 5 px and a 12 px label, with a 16 px ">" in
-- frame colour 8 px each side between them. :set(list) with { n, label, color (token), tip, on (a 2 px gold
-- underline), click (makes it a filter that sends nothing), joined (8 px after the one before instead of ">") }.
local function funnel(parent, max)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(28)
  f.stages, f.seps = {}, {}
  for i = 1, max do
    local s = CreateFrame("Button", nil, f)
    s:SetHeight(28)
    s.num = text(s, 16, "white")
    s.num:SetPoint("LEFT")
    s.label = text(s, 12, "sec")
    s.label:SetPoint("LEFT", s.num, "RIGHT", 5, 0)
    s.line = s:CreateTexture(nil, "ARTWORK")
    paint(s.line, C.gold)
    s.line:SetHeight(2)
    s.line:SetPoint("BOTTOMLEFT")
    s.line:SetPoint("BOTTOMRIGHT")
    s:SetScript("OnClick", function(self) if self.click then self.click() end end)
    tip(s, function(self) return self.tipText end)
    f.stages[i] = s
    if i > 1 then
      f.seps[i] = text(f, 16, "frame")
      f.seps[i]:SetText(">")
    end
  end
  function f:set(list)
    local x = 0
    for i, s in ipairs(self.stages) do
      local st, sep = list[i], self.seps[i]
      s:SetShown(st ~= nil)
      if sep then sep:SetShown(st ~= nil and not st.joined) end
      if st then
        if sep and not st.joined then
          sep:SetPoint("LEFT", x + 8, 0)
          x = x + 16 + sep:GetStringWidth()
        elseif i > 1 then
          x = x + 8
        end
        s.num:SetText(st.n)
        s.num:SetTextColor(rgb(C[st.color or "white"] or st.color))
        s.label:SetText(st.label)
        s.line:SetShown(st.on == true)
        s.click, s.tipText = st.click, st.tip
        local w = s.num:GetStringWidth() + 5 + s.label:GetStringWidth()
        s:SetPoint("LEFT", x, 0)
        s:SetWidth(w)
        x = x + w
      end
    end
    self:SetWidth(math.max(1, x))
  end
  return f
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

-- Item cell: the icon with a border in the quality colour, then the name in that colour (white without one),
-- after an optional prefix (Snipe's star).
local function setItem(r, name, q, icon, prefix)
  local c = q and ITEM_QUALITY_COLORS[q]
  r.name:SetText((prefix or "") .. (c and c.hex or "|cffffffff") .. name .. "|r")
  r.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark") -- no link or not cached yet
  r.border:SetVertexColor(c and c.r or 1, c and c.g or 1, c and c.b or 1)
end

-- A font spec: a font object name, or { name, colour token }.
local function styled(fs, spec)
  if type(spec) == "table" then
    fs:SetFontObject(spec[1])
    fs:SetTextColor(rgb(C[spec[2]] or spec[2]))
  else
    fs:SetFontObject(spec)
  end
  return fs
end

-- An inset table over t.items(): a header strip of gold column labels (when the columns have labels; box.heads[k]),
-- then a fixed pool of t.rows row buttons, t.h high, scrolled with the mouse wheel. Column 1 is the item cell (an
-- icon of t.icon px, the name); the others are right-aligned cells { label, width, tooltip }, packed from t.pad
-- (default 4) inside the right edge, t.gap apart (default 4).
-- t.two: two-line rows, the name and r.tags on top, the grey r.meta line and the cells below.
-- t.note(box): fills the caller's own card above the rows and returns its height (nil: none); the rows lay out below.
-- t.lines: accordion rows with a +/- marker. A click opens a row and closes the open one (box.open is the row's
-- t.id(item) plus "#n" for the nth equal id, so a refresh keeps it open and equal records stay apart); it grows
-- by t.count(item) (default t.lines) lines r.lines[k], t.lineH apart, filled by t.detail(r.lines, item, r); the
-- rows below shift down and those that no longer fit are hidden. r.open: the row is open.
-- t.tip(item, rowFrame): the row's tooltip. Rows answer the left button only; with t.price also the right one and
-- Shift (itemRow.click).
-- Look (defaults: today's): t.head (header height), t.headFont, t.nameFont, t.metaFont, t.cellFont, t.lineFont
-- (font specs, see styled), t.hl ("hover": a colour highlight), t.make(r) (called once per row after it is built).
local function makeTable(parent, t)
  local box = inset(parent)
  local head, room = t.head or (t.cols[1][1] and 20 or 3), t.rows * t.h
  local two, gap, lineH = t.two, t.gap or 4, t.lineH or 12
  box.noteH = 0
  box:SetHeight(head + room + 3)
  box.rows, box.offset, box.heads, box.headTips = {}, 0, {}, {}
  local x, right = {}, t.pad or 4 -- each cell's right edge, from the row's right edge
  for k = #t.cols, 2, -1 do
    x[k], right = right, right + t.cols[k][2] + gap
  end
  if head > 3 then
    local strip = box:CreateTexture(nil, "ARTWORK")
    strip:SetPoint("TOPLEFT", 3, -3)
    strip:SetPoint("TOPRIGHT", -3, -3)
    strip:SetHeight(head - 3)
    if t.head then
      paint(strip, C.head)
      local under = box:CreateTexture(nil, "ARTWORK")
      under:SetPoint("TOPLEFT", strip, "BOTTOMLEFT")
      under:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT")
      under:SetHeight(1)
      paint(under, C.line2)
    else
      strip:SetColorTexture(0, 0, 0, 0.5)
    end
    for k, c in ipairs(t.cols) do
      local fs = label(box, c[1], t.headFont or "GameFontNormalSmall")
      if k == 1 then fs:SetPoint("LEFT", strip, "LEFT", 5, 0) else fs:SetPoint("RIGHT", strip, "RIGHT", -x[k], 0) end
      box.heads[k] = fs
      if c[3] then -- the header's tooltip, on a frame over its label
        local h = CreateFrame("Frame", nil, box)
        h:SetAllPoints(fs)
        tip(h, function() return c[3] end)
        box.headTips[k] = h
      end
    end
  end
  local ids = {} -- item -> its open-row id, rebuilt by each refresh
  local function lineCount(item) return t.count and math.min(t.count(item), t.lines) or t.lines end
  local function height(item)
    return t.lines and box.open ~= nil and ids[item] == box.open and t.h + lineCount(item) * lineH + 4 or t.h
  end
  local function fits(all, from, to) -- do rows from..to fit in the box, under the note?
    local used = 0
    for k = from, to do used = used + height(all[k]) end
    return used <= room - box.noteH
  end
  local mark = t.lines and 12 or 0
  -- the name line dy above the row's centre; the meta line and the cells at low
  local left, dy = (t.icon and t.icon + 8 or 4) + mark, t.two and math.floor(t.h / 4) or 0
  local low = -dy
  for i = 1, t.rows do
    local r = CreateFrame("Button", nil, box)
    r:SetPoint("TOPLEFT", 3, -head - (i - 1) * t.h)
    r:SetPoint("TOPRIGHT", -3, -head - (i - 1) * t.h)
    r:SetHeight(t.h)
    if t.hl == "hover" then
      local hl = r:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(1, 1, 1, 0.08)
      r:SetHighlightTexture(hl)
    else
      r:SetHighlightTexture(t.hl or "Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    end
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
    r.name = styled(line(r, "GameFontHighlight"), t.nameFont or "GameFontHighlight")
    at(r.name, "LEFT", left, dy)
    if two then
      r.tags = label(r, "", "GameFontHighlightSmall")
      at(r.tags, "RIGHT", -4, dy)
      r.name:SetPoint("RIGHT", r.tags, "LEFT", -6, 0)
      r.meta = styled(line(r, "GameFontDisableSmall"), t.metaFont or "GameFontDisableSmall")
      at(r.meta, "LEFT", left, low)
      at(r.meta, "RIGHT", -right, low)
    end
    r.cells = {}
    for k = 2, #t.cols do
      -- one-line rows: the first cell is as wide as its text, and the name runs up to it
      r.cells[k] = styled(line(r, "GameFontHighlightSmall", (two or k > 2) and t.cols[k][2] or nil, "RIGHT"),
        t.cellFont or "GameFontHighlightSmall")
      at(r.cells[k], "RIGHT", -x[k], low)
    end
    if not two and r.cells[2] then r.name:SetPoint("RIGHT", r.cells[2], "LEFT", -6, 0) end
    local onLeft = t.click and function(self) t.click(self.item, self.index) end
    if t.lines then
      r.mark = label(r, "", "GameFontNormal")
      at(r.mark, "LEFT", 6, 0)
      r.lines = {}
      for k = 1, t.lines do
        r.lines[k] = styled(line(r, "GameFontDisableSmall"), t.lineFont or "GameFontDisableSmall")
        r.lines[k]:SetPoint("TOPLEFT", left, -t.h - (k - 1) * lineH)
        r.lines[k]:SetPoint("TOPRIGHT", -8, -t.h - (k - 1) * lineH)
      end
      onLeft = function(self)
        local id = ids[self.item]
        box.open = box.open ~= id and id or nil
        local all = t.items()
        while not fits(all, box.offset + 1, self.index) do box.offset = box.offset + 1 end -- an opened bottom row scrolls into view
        box.refresh()
      end
    end
    if t.price then -- t.price(item, row): its item for the right and Shift clicks (itemRow.click)
      itemRow.click(r, onLeft, function(self) return self.item and t.price(self.item, self) end)
    else
      r:RegisterForClicks("LeftButtonUp")
      if onLeft then r:SetScript("OnClick", onLeft) end
    end
    if t.tip then
      r:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if t.tip(self.item, self) then itemRow.hint(self); GameTooltip:Show() else GameTooltip:Hide() end
      end)
      r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    if t.make then t.make(r) end
    box.rows[i] = r
  end
  if t.empty then
    box.empty = label(box, t.empty, "GameFontDisableSmall")
    box.empty:SetPoint("CENTER", 0, -head / 2)
  end
  function box.refresh()
    local all = t.items()
    if t.note then box.noteH = t.note(box) or 0 end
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
    local y = head + box.noteH
    for i, r in ipairs(box.rows) do
      local k = box.offset + i
      local item = all[k]
      local h = item and height(item)
      local shown = item and y + h <= head + room
      r.item, r.index = item, k
      if shown then
        if t.note then
          r:SetPoint("TOPLEFT", 3, -y)
          r:SetPoint("TOPRIGHT", -3, -y)
        end
        if t.lines then
          r:SetPoint("TOPLEFT", 3, -y)
          r:SetPoint("TOPRIGHT", -3, -y)
          r:SetHeight(h)
          r.open = h > t.h
          r.mark:SetText(r.open and "-" or "+")
          local n = r.open and lineCount(item) or 0
          for j, l in ipairs(r.lines) do l:SetShown(j <= n) end
          if r.open then t.detail(r.lines, item, r) end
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

-- Snipe v2 (docs/V2_PHASE2B_SPEC.md 7) ------------------------------------------------------------------------
local ARMOR = Enum.ItemClass.Armor
local QNAME = { "Common", "Uncommon", "Rare", "Epic" }
local CLASSNAME = { [Enum.ItemClass.Weapon] = "weapons", [Enum.ItemClass.Recipe] = "recipes", [Enum.ItemClass.Miscellaneous] = "miscellaneous" }
local FAV = "auctionhouse-icon-favorite"
local STATUS = { closed = "Open the Auction House", busy = "Busy: press again", none = "No saved searches yet",
  opening = "Checking...", target = "Ready to buy", nolisting = "Sold out: someone bought it",
  gone = "Sold out: next one isn't a deal", replaced = "Replaced by another search",
  othersfx = "Only other suffixes listed now", notdeal = "Not a steal at the live price" } -- each fits the 248 px line
local EVN = { Thin = 1, Some = 2, Solid = 3 }
-- the detail strip's "4 similar plate legs": a noun per InventoryType
local NOUNS = { [1] = "helms", [2] = "necks", [3] = "shoulders", [16] = "cloaks", [5] = "chests", [20] = "chests", [9] = "bracers",
  [10] = "hands", [6] = "belts", [7] = "legs", [8] = "boots", [11] = "rings", [12] = "trinkets", [23] = "off-hands" }

local body, chips, moreChip, newChip, editBtn, summary, fun, moreIcon, moreText, loadLink, leftLink, dealList, card
local detail, statusText, statusTip, nextBtn, nextCap, nameLine, morePop
local moreList = {} -- the searches behind "More (N)"
local openEditor -- the editor (below)

local function key() return GetBindingKey("QUICKFLIPS_NEXT") end
local function keyName() return key() or "Next" end
local function m(c, mode) return QF.money(c, mode or "table") end
local function sgn(c) return "|cff" .. (c < 0 and C.minus or C.plus) .. QF.money(c, "signed") .. "|r" end
local function pct(x) return math.floor(x * 100 + 0.5) .. "%" end
local function inList(s) for _, x in ipairs(QF.db.searches) do if x == s then return true end end end

-- The search the chips mark, Edit opens and the summary describes: the current one, else the one last chosen
-- (saved, or a temporary one), else the one the next press runs.
local function shownSearch()
  local st = QF.snipe
  if st.current and inList(st.current) then return st.current end
  if selected and inList(selected) then return selected end
  local list = QF.rotating()
  return #list > 0 and list[st.i % #list + 1] or QF.db.searches[1]
end

-- A gold pill with a count (the chips, the More rows and the Snipe tab): :set(n) hides it at 0.
local function pill(parent)
  local p = CreateFrame("Frame", nil, parent)
  p:SetHeight(16)
  fill(p, C.gold)
  p.label = text(p, 12, C.ink)
  p.label:SetPoint("CENTER")
  function p:set(n)
    self:SetShown((n or 0) > 0)
    self.label:SetText(tostring(n or ""))
    self:SetWidth(self.label:GetStringWidth() + 12)
  end
  p:set(0)
  return p
end

-- An add chip ("+ New search", "+N more"): no fill, a 1 px dim edge, body text; :set(t) resizes it.
local function addChip(parent, h, px, t, onClick)
  local c = CreateFrame("Button", nil, parent)
  c:SetHeight(h)
  edge(c, C.dim)
  c.label = text(c, px, "body")
  c.label:SetPoint("CENTER")
  function c:set(x)
    self.label:SetText(x)
    self:SetWidth(self.label:GetStringWidth() + 20)
  end
  c:set(t)
  c:SetScript("OnClick", onClick)
  return c
end

-- Search chips (7.2) ------------------------------------------------------------------------------------------
local function chipTip(self)
  local s, n = self.s, QF.snipe.lastDeals[self.s.name]
  return s.name .. " · " .. (s.rotate and "in Next rotation" or "not in Next rotation")
    .. (n and (" · " .. plural(n, "deal") .. " at its last run") or "") .. ". Click to search it now. Sends 1 search."
end
local function searchChip(parent)
  local c = CreateFrame("Button", nil, parent)
  c:SetHeight(30)
  c.bg = fill(c, C.chip)
  c.edge = edge(c, C.line2)
  c.dot = square(c)
  c.dot:SetPoint("LEFT", 10, 0)
  c.label = line(c, FONTS[14][2])
  c.label:SetPoint("LEFT", 24, 0)
  c.pill = pill(c)
  c.pill:SetPoint("LEFT", c.label, "RIGHT", 6, 0)
  c:RegisterForClicks("LeftButtonUp")
  c:SetScript("OnClick", function(self) morePop:Hide(); QF.runSearch(self.s) end)
  tip(c, chipTip)
  return c
end
-- One search on a chip: the rotation dot, the name (at most 150 px), the deal pill; the current one gold.
local function setChip(c, s, cur)
  local n = QF.snipe.lastDeals[s.name] or 0
  c.s = s
  c.label:SetText(s.name)
  c.label:SetWidth(math.min(150, c.label:GetStringWidth()))
  c.dot:set(s.rotate == true)
  c.pill:set(n)
  c.bg:set(cur and C.gold or C.chip, cur and 0.08 or 1)
  c.edge:set(cur and C.gold or C.line2)
  c:SetWidth(24 + c.label:GetWidth() + (n > 0 and 6 + c.pill:GetWidth() or 0) + 10)
end

-- Chips fill the room left of "+ New search"; when they don't all fit the last slot that fits is "More (N)".
local function layoutChips()
  local list, cur = QF.db.searches, shownSearch()
  local quoted = cur and ('Edit "' .. cur.name .. '"')
  relabel(editBtn, quoted or "Edit search")
  if editBtn:GetFontString():GetStringWidth() > 160 then relabel(editBtn, "Edit search") end
  editBtn:SetWidth(editBtn:GetFontString():GetStringWidth() + 24)
  local room = 748 - editBtn:GetWidth() - 8 - newChip:GetWidth() - 8 - 12 -- x 12 up to 8 left of + New search
  local w, n = {}, math.min(#list, #chips)
  for i = 1, n do
    setChip(chips[i], list[i], list[i] == cur)
    w[i] = chips[i]:GetWidth()
  end
  local function used(k)
    local x = 0
    for i = 1, k do x = x + w[i] + (i > 1 and 8 or 0) end
    return x
  end
  local k = n
  while k > 0 do
    local rest = #list - k
    if rest == 0 and used(k) <= room then break end
    if rest > 0 then
      moreChip.label:SetText("More (" .. rest .. ")")
      moreChip:SetWidth(moreChip.label:GetStringWidth() + 20)
      if used(k) + (k > 0 and 8 or 0) + moreChip:GetWidth() <= room then break end
    end
    k = k - 1
  end
  local x = 12
  for i, c in ipairs(chips) do
    c:SetShown(i <= k)
    if i <= k then
      c:SetPoint("TOPLEFT", body, "TOPLEFT", x, -75)
      x = x + w[i] + 8
    end
  end
  for i = #moreList, 1, -1 do moreList[i] = nil end
  for i = k + 1, #list do moreList[#moreList + 1] = list[i] end
  if #moreList > 0 then
    moreChip.label:SetText("More (" .. #moreList .. ")")
    moreChip:SetWidth(moreChip.label:GetStringWidth() + 20)
    moreChip:SetPoint("TOPLEFT", body, "TOPLEFT", x, -75)
    morePop:SetPoint("TOPLEFT", body, "TOPLEFT", math.min(x, 748 - 260), -109)
  end
  moreChip:SetShown(#moreList > 0)
  if #moreList == 0 then morePop:Hide() end
  if morePop:IsShown() then morePop.refresh() end
end

-- Funnel (7.4) -------------------------------------------------------------------------------------------------
local LEFTTIP = { { "suffix", "other suffixes", "other suffix" }, { "nosuffix", "with no suffix", "with no suffix" },
  { "own", "your own listings", "your own listing" }, { "ilvl", "outside your item levels", "outside your item levels" },
  { "commodity", "stackable", "stackable" }, { "nobuy", "with no buyout", "with no buyout" } }

local function setFilter(f)
  local st = QF.snipe
  st.filter, st.showLeft = f, false
  dealList.offset = 0
  for _, fn in ipairs(QF.onDeals) do fn() end
end

local function funnelList()
  local st, s = QF.snipe, QF.snipe.current
  if not s or st.page == 0 then return {} end
  local n = st.n
  local function zero(x, c) return x == 0 and "warn" or c end
  local found = st.full and { n = num(n.found), label = st.page > 1 and ("found (all " .. st.page .. " pages)") or "found (all pages)",
      tip = "Every row the server has for this search." }
    or { n = num(n.found) .. "+", label = "found (cheapest first, page " .. st.page .. ")",
      tip = "The " .. num(n.found) .. " cheapest rows so far, one per item, item level and suffix. The server has more: "
        .. keyName() .. " gets page " .. (st.page + 1) .. "." }
  found.color = zero(n.found, "white")
  local why = {}
  for _, c in ipairs(LEFTTIP) do
    local x = n.left[c[1]] or 0
    if x > 0 then why[#why + 1] = num(x) .. " " .. (x == 1 and c[3] or c[2]) end
  end
  local left, noPrice, notDeal = n.found - n.match, n.match - n.priced, n.priced - n.deals
  local list = { found,
    { n = num(n.match), label = "match your filters", color = zero(n.match, "white"),
      on = not st.showLeft and st.filter ~= "deals", click = function() setFilter("match") end,
      tip = (left > 0 and (num(left) .. " left out: " .. table.concat(why, ", ") .. ". ") or "") .. "Click to list all " .. num(n.match) .. "." },
    { n = num(n.priced), label = "have a resale", color = zero(n.priced, "white"),
      tip = noPrice > 0 and (num(noPrice) .. (noPrice == 1 and " has" or " have") .. " no resale value: too little data so far.")
        or "Every match has a resale value." } }
  local s1 = s.maxPct and s.maxPct > 0 and ("over your " .. pct(s.maxPct) .. " limit") or "above resale"
  list[4] = { n = num(n.deals), label = n.deals == 1 and "deal" or "deals", color = zero(n.deals, "gold"),
    on = not st.showLeft and st.filter == "deals", click = function() setFilter("deals") end,
    tip = num(notDeal) .. (notDeal == 1 and " priced listing is not a deal: " or " priced listings are not deals: ") .. s1 .. ", under "
      .. Core.goldText(s.minProfit or 0) .. " profit, or another check (each row says which). Click to list only the "
      .. plural(n.deals, "deal") .. "." }
  -- the funnel stops at the stage that emptied: at 0 found the later stages read a dim "-", a later 0 ends the row
  if n.found == 0 then
    found.n, found.label = "0", "found"
    for i = 2, 4 do list[i] = { n = "-", label = list[i].label, color = "dim" } end
  elseif n.match == 0 then
    list[3], list[4] = nil, nil
  elseif n.priced == 0 then
    list[4] = nil
  end
  return list
end

-- More-pages line (7.5): text, warn (amber with the icon), Load more shown.
local function moreState()
  local st, s = QF.snipe, QF.snipe.current
  if not s then return "" end
  if st.owned and not st.full then
    return "More " .. s.name .. " listings on the server: press " .. keyName() .. " for page " .. (st.page + 1), true, true
  end
  if st.replaced == true then return "Results were replaced by another search: " .. keyName() .. " runs " .. s.name .. " again", true end
  if st.replaced == "closed" then return "The Auction House was closed: " .. keyName() .. " runs " .. s.name .. " again", true end
  if st.full then return st.page >= 2 and ("All " .. st.page .. " pages loaded") or "All listings loaded" end
  return ""
end

-- Rows (7.7) ----------------------------------------------------------------------------------------------------
local LEFTWHY = { -- a left-out row's short reason, and the detail strip's longer one
  suffix = function(d, long) return "other suffix" .. (long and d.sfx and (" (" .. d.sfx .. ")") or "") end,
  nosuffix = function() return "no suffix" end,
  own = function() return "your own listing" end,
  ilvl = function(d) return "item level " .. (d.row.itemKey.itemLevel or 0) end,
  commodity = function(_, long) return long and "stackable: buy it in Blizzard's Auction House" or "stackable" end,
  nobuy = function() return "no buyout" end,
}

-- "No price: 2 similar items, no history" without its "No price" (the detail strip's words).
local function whyWords(f) return (QF.fairWhy(f):gsub("^No price: ", ""):gsub("^No price · ", "")) end

-- A row's reason (docs/V31_SPEC.md 8, 14.2): a failing gate in its word form, capitalised.
local function reason(d)
  local v, f, s = d.v, d.f, d.search
  if d.left then return "Left out: " .. LEFTWHY[d.left](d) end
  if d.loading then return "Loading name..." end
  if v.star == "full" then
    if not f.v and v.flip then return "Vendor pays " .. m(d.vendor) end
    return d.ilvl and ("ilvl " .. d.ilvl) or ((v.x.rEv or f.ev) .. " evidence")
  end
  if v.why == "minev" then return "Some evidence: you ask Solid" end
  if v.why == "nosfx" then return "Suffix not known yet" end
  if v.gate and v.why == v.gate then return (QF.gateWords(v.gate, v.x, s, "word"):gsub("^%l", string.upper)) end
  return QF.fairWhy(f)
end

local function ago(s)
  return s < 3600 and (math.floor(s / 60) .. " min ago") or s < 48 * 3600 and (math.floor(s / 3600) .. " h ago")
    or (math.floor(s / 86400) .. " days ago")
end

-- The meta line: slot · Req. N · the reason (· ×3, · page 2); short 1 drops the slot, 2 the Req. too (room for You
-- hold N); the count is the row's item search answer when there is one.
local function metaText(d, short)
  local st, p, s = QF.snipe, {}, short or 0
  if d.slot and s < 1 then p[#p + 1] = d.slot end
  if d.req and s < 2 then p[#p + 1] = "Req. " .. d.req end
  local n = d.seen and d.seen.n or d.row.qty or 1
  p[#p + 1] = reason(d)
  if n >= 3 and s < 3 then p[#p + 1] = "×" .. n end -- last to go: the N listed badge says it too
  if st.page > 1 and d.page == st.page then p[#p + 1] = "page " .. d.page end
  return table.concat(p, " · ")
end

local function holdTip(lots)
  local lot = lots[1]
  return (lot.farmed and "You farmed one" or ("You bought one at " .. m(lot.cost, "exact")))
    .. (lot.posted and lot.ask and (" and have it listed at " .. m(lot.ask, "price")) or " and it is in your bags")
    .. (#lots > 1 and (" (" .. #lots .. " in all)") or "") .. ". Buy another only if you can sell both."
end

local BADGE_ORDER = { "new", "uncollected", "risky", "vendor", "crowd" }
local function makeRow(r)
  r.icon:SetPoint("LEFT", r, "TOPLEFT", 5, -19)
  r.name:ClearAllPoints()
  r.name:SetPoint("TOPLEFT", 54, -4)
  r.tint = r:CreateTexture(nil, "BACKGROUND", nil, 1)
  r.tint:SetAllPoints()
  paint(r.tint, C.gold, 0.06)
  r.sel = fill(r, "5a8cff", 0.22, "BACKGROUND")
  r.selEdge = edge(r, "96beff", 1, 0.55)
  r.bar = r:CreateTexture(nil, "ARTWORK")
  r.bar:SetSize(4, 38)
  r.bar:SetPoint("TOPLEFT")
  paint(r.bar, C.gold)
  r.star = r:CreateTexture(nil, "OVERLAY")
  r.star:SetSize(14, 14)
  r.star:SetPoint("TOPLEFT", 40, -4)
  r.starTip = CreateFrame("Frame", nil, r)
  r.starTip:SetAllPoints(r.star)
  tip(r.starTip, function(self) return self.tipText end)
  r.badges = {}
  for _, k in ipairs(BADGE_ORDER) do r.badges[k] = badgeOf(r, k) end
  -- the saturation badge's tooltip (docs/V2_SELL_FOCUS_SPEC.md 24), read on hover: what is known of this item +
  -- suffix's other listings, and nothing more
  tip(r.badges.crowd, function(self)
    local d = self.d
    local n = d and Core.crowd(d)
    if not n then return end
    local f, seen, l = d.f or {}, d.seen, {}
    if seen then
      l[1] = "Its item search: " .. plural(seen.n, "listing") .. " by other sellers"
        .. (seen.under and (", " .. seen.under .. " under fair value (" .. m(f.v) .. ")") or "") .. "."
    else
      l[1] = n .. " listed by other sellers, from " .. m(d.row.min, "price") .. ": a browse row shows only the cheapest price and how many."
    end
    local k = f.key
    if k and k.n then
      l[#l + 1] = (k.scan and "At your last scan, " or "At your last Sell check, ") .. ago(QF.now() - k.t) .. ": " .. k.n .. " listed."
    elseif f.gear and Core.snapFresh(QF.db.snap and QF.db.snap[QF.house()], QF.today()) then
      l[#l + 1] = "At your last scan: none listed."
    end
    if not seen then l[#l + 1] = "Click the row to search it: the answer says how many are listed now." end
    l[#l + 1] = "Many copies at once can mean more supply than buyers, so it may be slow to resell. A warning: the row keeps its place."
    return n .. " listed: may be saturated", l
  end)
  r.meta = line(r, FONTS[12][2])
  r.meta:SetTextColor(rgb(C.sec))
  r.yours = badgeOf(r, "yours", 18)
  r.cells[3]:SetPoint("RIGHT", r, "TOPLEFT", 522, -19)
  r.cells[3]:SetWidth(64)
  r.cells[3]:SetTextColor(rgb(C.body))
  r.pips = pips(r)
  r.pips:SetPoint("LEFT", r, "TOPLEFT", 528, -19)
  tip(r.pips, function()
    return "The resale's evidence. Solid: lots of prices agree. Some: enough to act on. Thin: very few prices: too little data for a deal."
  end)
  r.vchip = vchip(r, "resale")
  r.vchip:SetPoint("CENTER", r, "TOPLEFT", 597, -19)
end

local function fillRow(r, d)
  local st, v, f, k = QF.snipe, d.v, d.f, d.row.itemKey
  setItem(r, d.name, d.quality, C_Item.GetItemIconByID(k.itemID))
  local star = not d.left and v and v.star or nil
  r.star:SetShown(star ~= nil)
  if star then r.star:SetAtlas(FAV) end
  local s = d.search
  r.starTip.tipText = star and ("Passes this search's rule: " .. ((s.maxPct or 0) > 0 and ("at most " .. pct(s.maxPct) .. " of resale")
      or "under resale") .. ", at least " .. Core.goldText(s.minProfit or 0) .. " profit, " .. (s.minEv == "Solid" and "Solid evidence"
      or "Some evidence or better") .. ", and every saturation check.") or nil
  r.tint:SetShown(star == "full")
  r.bar:SetShown(star == "full")
  local sel = st.opened == d
  r.sel:SetShown(sel)
  r.selEdge:show(sel)
  r:SetAlpha(d.left and 0.6 or 1)
  -- line 1: the name (at most 296 px), then the badges 6 apart; past x 344 they move to the start of line 2
  r.name:SetWidth(math.min(296, r.name:GetStringWidth()))
  local mine = QF.ledger().byName[d.name] -- cached: no replay per row
  local risky, why = Core.isTrap(mine and mine.item, d.st)
  local n = Core.crowd(d)
  r.badges.crowd.d = d
  local on = { new = d.isNew, uncollected = d.uncollected, risky = risky, vendor = v and v.flip, crowd = n ~= nil }
  local tips = { new = "First seen this session", uncollected = "An appearance you haven't collected", risky = "Risky: " .. tostring(why),
    vendor = "Priced under what a vendor pays" }
  local words = { new = "NEW", uncollected = "Uncollected", risky = "Risky", vendor = "Vendor flip", crowd = n and (n .. " listed") }
  local list, bw = {}, 0
  for _, b in ipairs(BADGE_ORDER) do
    local x = r.badges[b]
    x:SetShown(on[b] == true)
    if on[b] then
      x:set(words[b], tips[b])
      list[#list + 1], bw = x, bw + 6 + x:GetWidth()
    end
  end
  local low = #list > 0 and 54 + r.name:GetWidth() + bw > 344
  local x = low and 40 or 54 + r.name:GetWidth() + 6
  for _, b in ipairs(list) do
    b:SetHeight(low and 18 or 20)
    b:SetPoint("TOPLEFT", x, low and -20 or -2)
    x = x + b:GetWidth() + 6
  end
  -- line 2: the badges moved here, the meta text, then You hold N
  local mx = low and x or 40
  local lots = mine and mine.open or {}
  r.yours:SetShown(#lots > 0)
  if #lots > 0 then r.yours:set("You hold " .. #lots, holdTip(lots)) end
  local room = 344 - mx - (#lots > 0 and r.yours:GetWidth() + 6 or 0)
  r.meta:SetText(metaText(d))
  if r.meta:GetStringWidth() > room then r.meta:SetText(metaText(d, 1)) end
  if r.meta:GetStringWidth() > room then r.meta:SetText(metaText(d, 2)) end
  if r.meta:GetStringWidth() > room then r.meta:SetText(metaText(d, 3)) end
  r.meta:SetPoint("TOPLEFT", mx, -21)
  r.meta:SetWidth(math.max(0, math.min(r.meta:GetStringWidth(), room)))
  r.yours:SetPoint("LEFT", r.meta, "RIGHT", 6, 0)
  -- the cells
  r.cells[2]:SetText(m(d.row.min, "price"))
  local base = v and (v.V or v.r) -- the sale value, else the resale (docs/V31_SPEC.md 8)
  r.cells[3]:SetText(base and m(base) or ("|cff" .. C.sec .. "-|r"))
  r.pips:SetShown(base ~= nil)
  if base then r.pips:set(EVN[v.x.rEv]) end
  r.vchip:SetShown(not d.left and v ~= nil)
  r.cells[4]:SetText(d.left and ("|cff" .. C.sec .. "-|r") or "")
  if not d.left and v then
    if v.rank == 4 then
      r.vchip:set(nil)
      r.vchip.tipText = f.v and reason(d) or QF.fairWhy(f)
    else
      r.vchip:set(v.pct, v.band)
    end
  end
  local profit = not d.left and v and (v.rank == 1 and v.sort or v.rank == 3 and v.profit)
  r.cells[5]:SetText(profit and sgn(profit) or ("|cff" .. C.sec .. "-|r"))
end

-- The row tooltip: Blizzard's item tooltip, and Data.lua's QuickFlips block reads this row's price and rule.
local function dealTip(d, r)
  QF.snipe.tip = { r = r, d = d }
  local k = d.row.itemKey
  GameTooltip:SetItemKey(k.itemID, k.itemLevel or 0, k.itemSuffix or 0)
  return true
end

-- What the table lists: left-out rows while shown, else the deals filter's starred rows (the one filter that hides
-- judged rows), else every listed row.
local function rowsShown()
  local st = QF.snipe
  if st.showLeft then return st.left end
  if st.filter ~= "deals" then return st.rows end
  local out = {}
  for _, d in ipairs(st.rows) do if d.v.rank == 1 then out[#out + 1] = d end end
  return out
end

-- State messages (7.8) -------------------------------------------------------------------------------------------
local function quoted(list) -- message B: '"of the Bear"', '"a", "b" or "c"', 'any of your 4 suffixes'
  if #list > 3 then return "any of your " .. #list .. " suffixes" end
  local q = {}
  for i, x in ipairs(list) do q[i] = '"' .. x .. '"' end
  return Core.andList(q, "or")
end

local LEFTCOUNT = { -- message B's counts in order: reason, plural, singular
  { "suffix", "have other suffixes", "has another suffix" }, { "nosuffix", "none", "none" }, { "own", "are yours", "is yours" },
  { "ilvl", "are outside your item levels", "is outside your item levels" }, { "commodity", "are stackable", "is stackable" },
  { "nobuy", "have no buyout", "has no buyout" } }

local function asked(s) -- message A: what the search asked the Auction House for
  local p, types = {}, {}
  for _, c in ipairs(s.classes) do
    if type(c) == "table" and c.class == ARMOR and c.sub then types[#types + 1] = c.sub end
  end
  for _, c in ipairs(s.classes) do
    if c == ARMOR then
      if #types == 0 then p[#p + 1] = "armor" end
      for _, t in ipairs(types) do
        local name = C_Item.GetItemSubClassInfo(ARMOR, t)
        p[#p + 1] = (name and name ~= "" and name or Core.TYPE_NAMES[t] or "") .. " armor"
      end
    elseif type(c) == "number" then
      p[#p + 1] = CLASSNAME[c] or "items"
    end
  end
  if s.minLevel > 0 or s.maxLevel > 0 then
    p[#p + 1] = "required level " .. (s.maxLevel > 0 and ((s.minLevel > 0 and s.minLevel or 1) .. "-" .. s.maxLevel) or (s.minLevel .. "+"))
  end
  local q = {}
  for _, x in ipairs(s.qualities) do q[#q + 1] = QNAME[x] end
  if #q > 0 then p[#p + 1] = table.concat(q, ", ") end
  if s.text ~= "" then p[#p + 1] = 'name has "' .. s.text .. '"' end
  return table.concat(p, ", ")
end

local function suggestion(s)
  local low, t = math.huge, {}
  for _, x in ipairs(s.qualities) do low = math.min(low, x) end
  if s.minLevel > 0 or s.maxLevel > 0 then t[1] = "a wider level range" end
  if low < math.huge and low > 2 then t[#t + 1] = QNAME[low - 1] .. " quality" end
  return #t == 0 and "Try a wider search." or ("Try " .. table.concat(t, " or ") .. ".")
end

local function closest(d) -- message D: why the closest row is no deal
  local v = d.v
  if v.why == "loading" then return "name still loading" end
  if v.why == "minev" then return "Some evidence: you ask Solid" end
  return QF.gateWords(v.gate, v.x, d.search, "long")
end

-- The rows' first failing gates, counted in Explore's words (docs/V31_SPEC.md 14.3): "12 with too little data, 3 with
-- too many copies listed" (docs/V043_SPEC.md G).
local gateCounts
do
local COUNTW = { { { "vendor" }, "at the vendor price" }, { { "suffix" }, "with a bad, average or no suffix" },
  { { "unknown" }, "with too little suffix data" }, { { "evidence", "known" }, "with too little data" },
  { { "price", "profit" }, "not cheap against resale" }, { { "listed" }, "with too many copies listed" },
  { { "flooded" }, "flooded" }, { { "growing" }, "with supply growing" }, { { "sliding" }, "with prices sliding" },
  { { "yours" }, "where yours did not sell" }, { { "reading" }, "still reading your last scan" } }
function gateCounts(rows)
  local by, p = {}, {}
  for _, d in ipairs(rows) do if d.v.gate and d.v.why == d.v.gate then by[d.v.gate] = (by[d.v.gate] or 0) + 1 end end
  for _, c in ipairs(COUNTW) do
    local n = 0
    for _, g in ipairs(c[1]) do n = n + (by[g] or 0) end
    if n > 0 then p[#p + 1] = num(n) .. " " .. c[2] end
  end
  return table.concat(p, ", ")
end
end

-- The card's text, whether a stage is 0 (the amber bar) and its buttons: { load, left, edit, scan, explore } on/off.
local function stateNote()
  local st = QF.snipe
  local s, n = st.current, st.n
  local d = st.opened -- an idea from Explore's Snipe it, until Snipe sends a search of its own (9.4)
  if d and d.from == "explore" and (st.sentAt or 0) < d.at then
    return "From Explore: " .. d.name .. ", " .. m(d.vAt or d.row.min, "price") .. " at your last scan. Its item search checks the live "
      .. "price: Buy is ready only for a listing of " .. d.name .. " that is still a steal.",
      false, { explore = true }
  end
  if not s then
    local first = QF.rotating()[1] -- what the press runs
    if not first then
      return (QF.db.snap and QF.db.snap[QF.house()] and "" or "Press Scan first (about a minute): it prices every item. ")
        .. "Make a saved search with + New search, then " .. (key() and ("press " .. key()) or "click Next") .. "."
    end
    return key() and ("Press " .. key() .. " or click " .. first.name .. " to search.")
      or ("Click Next or " .. first.name .. " to search. Tip: set a key in Key Bindings > QuickFlips.")
  end
  if st.page == 0 then return nil end -- waiting for page 1: the status line says searching
  local more = not st.full
  -- "press for the next page" only while the server has more pages of Snipe's own search (as the more-pages line)
  local press = st.owned and more
  if n.found == 0 then
    return "The Auction House has no listings for this search right now. It asked for: " .. asked(s) .. ". " .. suggestion(s), true, { edit = true }
  end
  if n.match == 0 then
    local list = {}
    for _, c in ipairs(LEFTCOUNT) do
      local x = n.left[c[1]]
      if x > 0 then list[#list + 1] = num(x) .. " " .. (x == 1 and c[3] or c[2]) end
    end
    local why = table.concat(list, ", ")
    local nextPage = press and (" More are on the server: press " .. keyName() .. " for page " .. (st.page + 1) .. ".") or ""
    local t, all = nil, "None of the " .. num(n.found) .. (n.found == 1 and " listing" or " listings") .. " (all pages) "
    if #s.suffixes > 0 then
      t = more and ("None of the first " .. num(n.found) .. " cheapest ends in " .. quoted(s.suffixes) .. ": " .. why .. "." .. nextPage)
        or (all .. "ends in " .. quoted(s.suffixes) .. ": " .. why .. ".")
    else
      t = more and ("None of the first " .. num(n.found) .. " cheapest match your filters: " .. why .. ".")
        or (all .. "match your filters: " .. why .. ".")
    end
    return t, true, { load = press, left = #st.left > 0, edit = true }
  end
  if st.showLeft then return nil end
  if st.noScan then
    return "QuickFlips prices items from a full scan of the Auction House, and you haven't scanned yet. Scan now: about a minute, "
      .. "and it can run once every 15 minutes.", true, { scan = true }
  end
  if n.deals > 0 then return nil end
  local t, close = "No " .. STAR .. " deals right now.", nil
  for _, d in ipairs(st.rows) do
    if not close and d.v.rank == 3 and d.v.pct then close = d end
  end
  if close then
    t = t .. " Closest: " .. close.name .. " at " .. close.v.pct .. "% of resale (" .. closest(close) .. ")."
  else -- no row has a base: why, by count
    local why = gateCounts(st.rows)
    if why == "" then
      return t:sub(1, -2) .. ": " .. (n.match == 1 and "this listing has no resale value yet."
        or ("none of these " .. num(n.match) .. " listings has a resale value yet.")), true
    end
    t = t .. " " .. why:gsub("^%l", string.upper) .. "."
  end
  if press then t = t .. " This is page " .. st.page .. " of the cheapest: press " .. keyName() .. " for page " .. (st.page + 1) .. "." end
  return t, true
end

local CARD_ORDER = { "load", "left", "edit", "scan", "explore" } -- left to right
-- The card under the table header: its text, the amber bar, its buttons at the right; returns its height (nil: none).
local function fillCard()
  local t, bar, on = stateNote()
  card:SetShown(t ~= nil)
  if not t then return nil end
  on = on or {}
  card.bar:SetShown(bar == true)
  local x, h = -8, 0
  for i = #CARD_ORDER, 1, -1 do
    local b = card.buttons[CARD_ORDER[i]]
    b:SetShown(on[CARD_ORDER[i]] == true)
    if b:IsShown() then
      b:ClearAllPoints()
      b:SetPoint("RIGHT", card, "RIGHT", x, 0)
      x = x - b:GetWidth() - 8
      h = math.max(h, b:GetHeight())
    end
  end
  relabel(card.buttons.left, QF.snipe.showLeft and "Hide left-out" or "Show left-out")
  card.text:SetWidth(704 + x) -- from x 12 to 12 left of the leftmost button (x: its left edge - 8, from the card's right)
  card.text:SetText(t)
  local th = math.ceil(card.text:GetStringHeight())
  card.text:ClearAllPoints()
  card.text:SetPoint("LEFT", 12, 0)
  local ch = math.max(th, h) + 16
  card:SetHeight(ch)
  return ch
end

-- Detail strip (7.9) ------------------------------------------------------------------------------------------
-- Does s fit w px at 12 px (about 6.6 px a character; an icon counts 2)? The strip's estimate, as Sell's lines12.
local function fits(s, w)
  s = s:gsub("|A.-|a", "~~"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local _, n = s:gsub("[^\128-\191]", "") -- characters: every byte but a UTF-8 continuation
  return n * 6.6 <= w
end

-- What drove its fair value (Sell spec 23.4): the long words while they fit the strip's 4 lines, else the short ones.
local function sources(d, pre)
  pre = pre or ""
  local long = pre .. QF.fairSources(d.f, true)
  return fits(long, 272 * 3.5) and long or pre .. QF.fairSources(d.f)
end

local function verdictText(d)
  local v, f, s = d.v, d.f, d.search
  if d.left then return "Left out: " .. LEFTWHY[d.left](d, true) .. ". Show matches to go back." end
  if d.loading then return "Name still loading: checked again when it arrives." end
  local cut = math.floor(QF.cut() * 100 + 0.5)
  if v.star == "full" and v.flip and (not f.v or (v.profit or 0) < v.flipProfit) then
    return STAR .. " Vendor flip: a vendor pays " .. m(d.vendor) .. " for it, " .. m(v.flipProfit) .. " more than this price."
  end
  if v.star == "full" then
    return STAR .. " Deal: " .. v.pct .. "% of resale, about " .. sgn(v.profit) .. " profit after the " .. cut .. "% cut"
      .. ((v.lost or 0) > 0 and (" and a " .. m(v.lost, "exact") .. " deposit") or "") .. "."
  end
  if v.why == "minev" then return "Not starred: Some evidence; this search asks for Solid." end
  if v.why == "nosfx" then return "Not starred: its suffix is not known yet, so it has no resale value." end
  if v.gate and v.why == v.gate then return "Not a deal: " .. QF.gateWords(v.gate, v.x, s, "long") .. "." end
  return "No fair value yet: " .. whyWords(f) .. "."
end

local function fillDetail()
  local d = QF.snipe.opened
  local has = d ~= nil and d.v ~= nil and d.f ~= nil
  detail.hint:SetShown(not has)
  for _, x in ipairs({ detail.fair, detail.pips, detail.ev, detail.src, detail.verdict, detail.market }) do x:SetShown(has) end
  if not has then
    detail.ruler:Hide()
    return
  end
  local f, x = d.f, d.v.x
  detail.ruler:set(d.row.min, f) -- the ruler stays on fair value; the base is in the words
  detail.pips:SetShown(f.v ~= nil)
  detail.ev:SetShown(f.v ~= nil)
  if f.v and x and x.base then
    -- the line is full: which resale it is and its evidence word lead the line under it
    detail.fair:SetText("Resale " .. m(x.base) .. " (fair " .. m(f.v) .. ")")
    detail.pips:set(EVN[x.rEv])
    detail.ev:Hide()
    detail.src:SetText(sources(d, (QF.resaleWords(x, f.rTerm, f.rIn):gsub("^%l", string.upper)) .. " ("
      .. x.rEv:lower() .. " evidence). "))
  elseif f.v then
    detail.fair:SetText("Fair value " .. m(f.v))
    detail.pips:set(EVN[f.ev])
    detail.ev:SetText(f.ev .. " evidence")
    detail.src:SetText(sources(d))
  else
    detail.fair:SetText("No fair value yet")
    detail.src:SetText((whyWords(f):gsub("^%l", string.upper))) -- "Nothing of the Knight in 3 days"
  end
  detail.verdict:SetText(verdictText(d))
end

-- Footer (7.10) ---------------------------------------------------------------------------------------------------
local function statusLine()
  local st = QF.snipe
  local s, x = st.current, st.status
  if STATUS[x] then return STATUS[x] end
  if x == "query" or x == "again" then return "Searching " .. (s and s.name or "") .. "..." end
  if x == "more" or x == "wait" then return "Loading page " .. (st.page + 1) .. "..." end
  if s and st.page > 0 then
    local age = math.max(0, math.floor(GetTime() - (st.at or GetTime())))
    return s.name .. " · " .. (not st.full and ("page " .. st.page .. " loaded") or st.page > 1 and ("all " .. st.page .. " pages loaded")
      or "all pages loaded") .. " · " .. (age < 60 and (age .. " s") or (math.floor(age / 60) .. " min")) .. " ago"
  end
  return s and (s.name .. " · no results yet") or "No search yet" -- sent, but its page 1 never came (the AH closed)
end

-- Next's label and tooltip: the next page, the search again, or the next search in rotation.
local function nextLabel()
  local st = QF.snipe
  local s = st.current
  if st.owned and s and not st.full then
    return "Next page · " .. s.name .. " page " .. (st.page + 1), "Gets page " .. (st.page + 1) .. " of " .. s.name .. ". Sends 1 search."
  elseif st.replaced and s then
    return "Search again · " .. s.name, "Runs " .. s.name .. " again. Sends 1 search."
  end
  local list = QF.rotating()
  if #list == 0 then return "Next search", "Make a saved search first. Sends nothing." end
  local x = list[st.i % #list + 1]
  return "Next search · " .. x.name, "Runs " .. x.name .. ", the next search in rotation. Sends 1 search."
end

-- The bankroll caps (gold, 0 = off): the Buy label when this buyout breaks one, else nil. Buy's OnClick is untouched.
local function overCap(price)
  local o = QF.db.opt
  local daily, item = math.floor(o.dailyCap * 10000 + 0.5), math.floor(o.itemCap * 10000 + 0.5)
  local function cap(c) return c % 10000 == 0 and Core.goldText(c) or m(c) end -- "25g", as the cap was typed
  if daily > 0 and QF.spentToday() + price > daily then return "Over your daily cap (" .. cap(daily) .. ")" end
  if item > 0 and price > item then return "Over your item cap (" .. cap(item) .. ")" end
end

-- Every Buy button, Snipe's and Explore's (docs/V3_EXPLORE_SPEC.md 9.4); tick paints each.
local buys = {}

-- One Buy button's state and label: armed only for its own target (b.mine), fresh (120 s), under the caps, with gold
-- and the AH open. Returns whether the target is fresh and its own.
local function paintBuy(b)
  local st = QF.snipe
  local t = st.target
  local mine = not b.mine or b.mine()
  local fresh = t and mine and GetTime() - t.t <= 120
  local capped = fresh and not pending and overCap(t.buyout)
  local poor = fresh and GetMoney() < t.buyout
  local armed = (fresh and not capped and not pending and QF.ahOpen and not poor) and true or false
  b:SetEnabled(armed)
  if armed then b:LockHighlight() else b:UnlockHighlight() end
  b:SetText(not QF.ahOpen and AH_ONLY or pending and "Buying..." or capped or (fresh and poor and "Not enough gold")
    or fresh and ("Buy · " .. m(t.buyout, "exact")) or (mine and st.status == "opening" and "Checking...") or b.idle)
  return fresh
end

local function layoutNext()
  local label = nextLabel()
  local cap = key()
  nextCap:set(cap)
  setKind(nextBtn, QF.snipe.current and "secondary" or "primary")
  nextBtn:SetText(label)
  local fs = nextBtn:GetFontString()
  local cw = cap and nextCap:GetWidth() + 6 or 0
  local w = math.min(math.ceil(fs:GetStringWidth()), 248 - 16 - cw)
  fs:SetWidth(w)
  fs:ClearAllPoints()
  fs:SetPoint("LEFT", math.floor((248 - w - cw) / 2), 0)
end

-- Header strip (6.5): the house and its cut, the last scan, and Scan with its cooldown as its label.
local function scanLabel()
  local sc = QF.scanState()
  local left = sc.nextIn or 0
  return sc.running and "Scanning..." or (QF.ahOpen and left > 0) and ("Next scan in %d:%02d"):format(math.floor(left / 60), left % 60)
    or "Scan", QF.ahOpen and not sc.running and left <= 0
end
-- On the Sell tab its view switch takes the strip's left (docs/V2_SELL_FOCUS_SPEC.md 4.2): the house and the short
-- scan line stack at the right, 8 px left of Scan, which fits its label; elsewhere today's points, text and width.
local function header()
  local sell = shown == "sell"
  houseText:SetText((QF.house() == "G" and "Goblin AH" or "Faction AH") .. " · " .. math.floor(QF.cut() * 100 + 0.5) .. "% cut")
  local snap = QF.db.snap and QF.db.snap[QF.house()]
  local age = snap and math.max(0, QF.now() - snap.t)
  local long = not snap and "No scan yet: Scan prices every item (about a minute)"
    or age > 3 * 3600 and ("|cff" .. C.warn .. "Prices are from " .. ago(age) .. ": Scan|r")
    or ("Last scan " .. date("%H:%M", snap.t) .. " · " .. ago(age) .. " · " .. num(snap.n or 0) .. " listings")
  scanText.long = long
  scanText:SetText(not sell and long or not snap and "No scan yet"
    or ((age > 3 * 3600 and ("|cff" .. C.warn) or "") .. "Last scan " .. date("%H:%M", snap.t) .. " · " .. ago(age)
      .. (age > 3 * 3600 and "|r" or "")))
  local label, on = scanLabel()
  relabel(scanBtn, label)
  scanBtn:SetEnabled(on)
  local w = sell and math.max(72, math.ceil(scanBtn:GetFontString():GetStringWidth()) + 24) or 164
  scanBtn:SetWidth(w)
  houseText:ClearAllPoints()
  scanText:ClearAllPoints()
  if sell then
    houseText:SetPoint("TOPRIGHT", -(w + 8), -3)
    scanText:SetPoint("TOPRIGHT", -(w + 8), -18)
  else
    houseText:SetPoint("LEFT")
    scanText:SetPoint("CENTER")
  end
  if card then
    relabel(card.buttons.scan, label == "Scan" and "Scan now" or label)
    card.buttons.scan:SetEnabled(on)
  end
end

-- Tab bar (6.6): the design's order; a tab keeps the name of what it shows until its own phase rebuilds it.
local TABS = { { "snipe", "Snipe" }, { "explore", "Explore" }, { "price", "Price check" }, { "sell", "Sell" }, { "ledger", "Ledger" } }
local function paintTabs()
  local st = QF.snipe
  local deals = st and st.current and st.page > 0 and st.n.deals or 0
  for _, t in ipairs(TABS) do
    local b, on = tabs[t[1]], t[1] == shown
    b:SetEnabled(t[1] ~= "snipe" or QF.ahOpen == true)
    styled(b.label, on and { FONTS[14][1], "gold" } or { FONTS[14][2], b:IsEnabled() and "body" or "dim" })
    b.bg:set(on and "24201c" or "15120f")
    b:SetHeight(on and 36 or 34)
    local w = b.label:GetStringWidth()
    if b.pill then
      b.pill:set(deals)
      if deals > 0 then w = w + 6 + b.pill:GetWidth() end
    end
    local tw = math.max(110, w + 36)
    b:SetWidth(tw)
    b.label:SetPoint("LEFT", math.floor((tw - w) / 2), 0)
  end
end

-- Header, status, Next and Buy; runs every second while the panel is shown.
local function tick()
  local function statusWhy() -- an Explore idea's item search that held only other suffixes (9.3)
    local st, o = QF.snipe, QF.snipe.opened
    if st.status ~= "othersfx" or not (o and o.seen) then return nil end
    return "Its item search came back with " .. plural(o.seen.other or 0, "listing") .. ", none of them "
      .. (o.onlySfx == "0" and "without a suffix" or o.onlySfx) .. ": it sold, or the Auction House answered for other suffixes only. Sends nothing."
  end
  header()
  layoutNext()
  local cap = QF.db.opt.tiedCap
  local tied = cap > 0 and QF.ledger().hold.tiedUp -- the ledger only when a cap is set
  local over = cap > 0 and tied > math.floor(cap * 10000 + 0.5)
  statusText:SetText(over and ("|cff" .. C.warn .. "Unsold stock over your cap|r") or statusLine())
  statusTip.tipText = over and ("Your unsold stock is " .. m(tied) .. ", over your " .. m(math.floor(cap * 10000 + 0.5))
    .. " cap (Options). A warning only: Buy still works.") or statusWhy()
  local fresh
  for _, b in ipairs(buys) do
    local f = paintBuy(b)
    if b == buy then fresh = f end
  end
  nameLine:SetText(fresh and QF.snipe.target.name or "")
  for _, fn in ipairs(QF.ui.onTick) do fn() end
end

-- The thumb on the table's scroll track: as tall as the share of rows shown, placed by the offset.
local function thumb()
  local all, n = #rowsShown(), 0
  for _, r in ipairs(dealList.rows) do if r:IsShown() then n = n + 1 end end
  local track = dealList.track
  track.thumb:SetShown(all > n)
  if all > n then
    local h = track.room
    track.thumb:SetHeight(math.max(16, math.floor(h * n / all)))
    track.thumb:SetPoint("TOP", 0, -math.floor(h * dealList.offset / all))
  end
end

local function refresh()
  if not panel then return end
  local st = QF.snipe
  layoutChips()
  local s = st.current or shownSearch()
  summary:SetText(s and Core.searchSummary(s) or "")
  summary.tipText = s and Core.readBack(s)
  fun:set(funnelList())
  local t, warn, load = moreState()
  moreIcon:SetShown(warn == true)
  moreText:SetPoint("TOPLEFT", body, "TOPLEFT", warn and 28 or 12, -169)
  moreText:SetTextColor(rgb(warn and C.warn or C.sec))
  moreText:SetText(t .. (load and " · " or ""))
  leftLink:SetShown(#st.left > 0 or st.showLeft == true)
  relabel(leftLink, st.showLeft and ("Show matches (" .. num(st.n.match) .. ")") or ("Show left-out (" .. num(#st.left) .. ")"))
  loadLink:SetShown(load == true)
  loadLink:SetEnabled(st.waiting ~= "more")
  local room = 736 - 16 - (warn and 16 or 0) - (load and loadLink:GetWidth() or 0) - (leftLink:IsShown() and leftLink:GetWidth() + 16 or 0)
  moreText:SetWidth(math.min(moreText:GetStringWidth(), room))
  dealList.refresh()
  fillDetail()
  paintTabs()
  tick()
end
QF.onDeals[#QF.onDeals + 1] = refresh
QF.onTarget[#QF.onTarget + 1] = refresh
QF.onScanDone(refresh) -- the first scan ends "Press Scan first" even when no deal list changes

-- Buy (rule 1): OnClick holds only the restricted call and pure reads; all bookkeeping lives in PostClick, which makes
-- the same test first (nothing was sent when it fails). One pending purchase at a time across every Buy button.
-- A Buy button w x h on p. o: { mine = a pure read, true while the shared target is this button's (nil: always),
-- idle = its label with nothing to buy, after = called in PostClick with the target bought }.
local function buyButton(p, w, h, o)
  local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  b:RegisterForClicks("LeftButtonUp")
  b:SetSize(w, h)
  b:SetNormalFontObject("GameFontNormalLarge")
  b:SetHighlightFontObject("GameFontHighlightLarge")
  b:SetDisabledFontObject("GameFontDisableLarge")
  b:SetText("Buy")
  b:GetFontString():SetWidth(w - 28) -- long labels end in "..." instead of spilling out
  b:GetFontString():SetWordWrap(false)
  b:SetScript("OnClick", function(self) local t = QF.snipe.target; if t and (not self.mine or self.mine()) then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)
  b:SetScript("PostClick", function(self)
    local t = QF.snipe.target
    if not t or (self.mine and not self.mine()) then return end
    self:Disable()
    pending = t
    QF.snipe.target = nil
    C_Timer.After(10, function()
      if pending == t then
        pending = nil
        refresh()
      end
    end)
    if self.after then self.after(t) end
    refresh()
  end)
  b.mine, b.idle, b.after = o.mine, o.idle, o.after
  buys[#buys + 1] = b
  tip(b, function() return "Buys this one auction. AH action: 1 purchase." end)
  return b
end

local function createSnipe(p)
  body = p
  -- chips (y 72-108), Edit and + New search at the right
  editBtn = btn(p, "quiet", 120, 28, "Edit search", function()
    morePop:Hide()
    openEditor(shownSearch())
  end)
  editBtn:SetPoint("TOPRIGHT", -12, -76)
  tip(editBtn, function()
    local s = shownSearch()
    return s and ("Opens the editor for " .. s.name .. ". Sends nothing.") or "Opens the editor for a new search. Sends nothing."
  end)
  newChip = addChip(p, 30, 14, "+ New search", function() morePop:Hide(); openEditor(nil) end)
  newChip:SetPoint("RIGHT", editBtn, "LEFT", -8, 0)
  tip(newChip, function() return "Opens the editor for a new search. Sends nothing." end)
  chips = {}
  for i = 1, 8 do chips[i] = searchChip(p) end
  moreChip = CreateFrame("Button", nil, p)
  moreChip:SetHeight(30)
  fill(moreChip, C.chip)
  edge(moreChip, C.line2)
  moreChip.label = text(moreChip, 14, "body")
  moreChip.label:SetPoint("CENTER")
  moreChip:SetScript("OnClick", function()
    morePop:SetShown(not morePop:IsShown())
    if morePop:IsShown() then morePop.refresh() end
  end)
  tip(moreChip, function() return "The searches that don't fit here. Sends nothing." end)
  morePop = makeTable(p, { cols = { {} }, rows = 8, h = 26, hl = "hover", nameFont = FONTS[14][2],
    items = function() return moreList end,
    make = function(r)
      r.dot = square(r)
      r.dot:SetPoint("LEFT", r, "TOPLEFT", 8, -13)
      r.name:SetPoint("LEFT", r, "TOPLEFT", 22, -13)
      r.name:SetWidth(180)
      r.pill = pill(r)
      r.pill:SetPoint("RIGHT", -8, 0)
    end,
    fill = function(r, s)
      r.name:SetText(s.name)
      r.dot:set(s.rotate == true)
      r.pill:set(QF.snipe.lastDeals[s.name] or 0)
    end,
    click = function(s) morePop:Hide(); QF.runSearch(s) end,
    tip = function(s) GameTooltip:SetText(s.name .. ": click to search it now. Sends 1 search.", 1, 1, 1, 1, true); return true end })
  morePop:SetFrameStrata("DIALOG")
  morePop:SetWidth(260)
  morePop:Hide()

  -- summary (y 112-130)
  summary = line(p, FONTS[12][2], 736)
  summary:SetTextColor(rgb(C.sec))
  summary:SetPoint("TOPLEFT", 12, -114)
  local sumTip = CreateFrame("Frame", nil, p)
  sumTip:SetAllPoints(summary)
  tip(sumTip, function() return summary.tipText end)

  -- funnel (y 134-162)
  fun = funnel(p, 5)
  fun:SetPoint("TOPLEFT", 12, -134)

  -- more-pages line (y 166-184)
  moreIcon = p:CreateTexture(nil, "ARTWORK")
  moreIcon:SetTexture(ALERT)
  moreIcon:SetSize(12, 12)
  moreIcon:SetPoint("TOPLEFT", 12, -169)
  moreText = line(p, FONTS[12][2])
  loadLink = btn(p, "link", nil, 16, "Load more", function() QF.loadMore() end)
  loadLink:SetPoint("LEFT", moreText, "RIGHT", 0, 0)
  tip(loadLink, function() return "Gets the next page of this search, the same as " .. keyName() .. ". Sends 1 search." end)
  leftLink = btn(p, "link", nil, 16, "Show left-out", function() -- sends nothing
    QF.snipe.showLeft = not QF.snipe.showLeft
    dealList.offset = 0
    refresh()
  end)
  leftLink:SetPoint("TOPRIGHT", -12, -167)
  tip(leftLink, function() return "Lists the rows your filters left out, with the reason. Sends nothing." end)

  -- results table (y 188-445): header 26 + 6 rows of 38, a scroll track at the right
  local HT = {
    "Every listing your search found that passes its filters: deals first, then the rest from cheapest against resale.",
    "The cheapest buyout of this item, item level and suffix.",
    "The sale value: what a copy bought now relists and sells for (its resale, never over fair value), and no more than its newest real sale in 14 days. Without a sale: the resale alone.",
    "The price as a share of the sale value (else the resale). Under 50% is very low; 80-110% is about its value; over 150% is very high.",
    "What you'd keep if it sells at its sale value, after the AH cut and about one lost deposit." }
  dealList = makeTable(p, { cols = { { "Item", nil, HT[1] }, { "Price", 106, HT[2] }, { "Resale", 104, HT[3] }, { "% resale", 70, HT[4] },
      { "Profit", 88, HT[5] } }, gap = 0, pad = 16, rows = 6, h = 38, icon = 30, head = 26, headFont = FONTS[12][1],
    nameFont = FONTS[14][2], cellFont = FONTS[14][2], hl = "hover", make = makeRow, note = function() return fillCard() end,
    fill = fillRow, tip = dealTip, items = rowsShown,
    click = function(d) QF.openDeal(d) end, -- listed or left out: one item search
    price = function(d) return d end })
  dealList:SetPoint("TOPLEFT", 12, -188)
  dealList:SetWidth(736)
  dealList.heads[1]:SetPoint("LEFT", dealList, "TOPLEFT", 43, -14) -- Item over the names, % resale centred
  dealList.heads[4]:ClearAllPoints()
  dealList.heads[4]:SetPoint("CENTER", dealList, "TOPLEFT", 3 + 597, -14)
  local track = CreateFrame("Frame", nil, dealList)
  dealList.track = track
  track.room = 6 * 38
  track:SetPoint("TOPRIGHT", -3, -26)
  track:SetSize(10, track.room)
  fill(track, "000000", 0.35)
  local tl = track:CreateTexture(nil, "BORDER")
  tl:SetPoint("TOPLEFT")
  tl:SetPoint("BOTTOMLEFT")
  tl:SetWidth(1)
  paint(tl, C.line)
  track.thumb = track:CreateTexture(nil, "ARTWORK")
  track.thumb:SetWidth(8)
  paint(track.thumb, C.frame)
  local inner = dealList.refresh
  dealList.refresh = function() inner(); thumb() end -- the wheel scrolls through it too
  -- the state card, under the header
  card = CreateFrame("Frame", nil, dealList)
  card:SetPoint("TOPLEFT", 3, -26)
  card:SetPoint("TOPRIGHT", -13, -26)
  card.bar = card:CreateTexture(nil, "ARTWORK")
  card.bar:SetPoint("TOPLEFT")
  card.bar:SetPoint("BOTTOMLEFT")
  card.bar:SetWidth(3)
  paint(card.bar, C.warn)
  card.text = text(card, 12, "body")
  card.text:SetJustifyH("LEFT")
  card.text:SetWordWrap(true)
  card.buttons = {
    load = btn(card, "secondary", 110, 28, "Load more", function() QF.loadMore() end),
    left = btn(card, "quiet", 130, 28, "Show left-out", function()
      QF.snipe.showLeft = not QF.snipe.showLeft
      dealList.offset = 0
      refresh()
    end),
    edit = btn(card, "quiet", 110, 28, "Edit search", function() openEditor(shownSearch()) end),
    scan = btn(card, "primary", 200, 44, "Scan now", function() QF.startScan(); refresh() end),
    explore = btn(card, "quiet", 110, 28, "< Explore", function() QF.ui.showTab("explore") end),
  }
  tip(card.buttons.load, function() return "Gets the next page of this search, the same as " .. keyName() .. ". Sends 1 search." end)
  tip(card.buttons.left, function() return "Lists the rows your filters left out, with the reason. Sends nothing." end)
  tip(card.buttons.edit, function() return "Opens the editor for this search. Sends nothing." end)
  tip(card.buttons.scan, function() return "Full scan of the Auction House. Sends 1 scan (once every 15 min)." end)
  tip(card.buttons.explore, function() return "Back to Explore. Sends nothing." end)
  card:Hide()

  -- detail strip (y 449-546)
  detail = inset(p)
  detail:SetPoint("TOPLEFT", 12, -449)
  detail:SetSize(736, 97)
  detail.hint = text(detail, 12, "sec")
  detail.hint:SetText("Click a row to see where its price sits and get Buy ready.")
  detail.hint:SetPoint("TOPLEFT", 10, -10)
  detail.ruler = ruler(detail, 440)
  detail.ruler:SetPoint("TOPLEFT", 6, 0)
  detail.fair = text(detail, 14, "body")
  detail.fair:SetPoint("TOPLEFT", 454, -4)
  detail.pips = pips(detail)
  detail.pips:SetPoint("LEFT", detail.fair, "RIGHT", 6, 0)
  detail.ev = text(detail, 12, "sec")
  detail.ev:SetPoint("LEFT", detail.pips, "RIGHT", 6, 0)
  detail.src = text(detail, 12, "sec")
  detail.src:SetPoint("TOPLEFT", 454, -22)
  detail.src:SetWidth(272)
  detail.src:SetJustifyH("LEFT")
  detail.src:SetWordWrap(true)
  detail.src:SetMaxLines(4)
  detail.verdict = line(detail, FONTS[12][2], 634)
  detail.verdict:SetPoint("TOPLEFT", 6, -81)
  detail.market = btn(detail, "link", nil, 16, "Price check >", function() QF.showPrice(QF.snipe.opened) end)
  detail.market:SetPoint("TOPRIGHT", -10, -80)
  tip(detail.market, function() return "Opens this item in Price check, at this row's price. Sends nothing." end)

  -- footer (y 550-610): the status over Next, the armed listing's name over Buy
  statusText = line(p, FONTS[12][2], 248, "CENTER")
  statusText:SetTextColor(rgb(C.sec))
  statusText:SetPoint("TOPLEFT", 12, -550)
  statusTip = CreateFrame("Frame", nil, p)
  statusTip:SetAllPoints(statusText)
  tip(statusTip, function(self) return self.tipText end)
  nextBtn = btn(p, "secondary", 248, 44, "Next search", QuickFlips_Next)
  nextBtn:SetPoint("TOPLEFT", 12, -566)
  nextBtn:GetFontString():SetWordWrap(false)
  nextCap = keycap(nextBtn)
  nextCap:SetPoint("LEFT", nextBtn:GetFontString(), "RIGHT", 6, 0)
  tip(nextBtn, function()
    local _, t = nextLabel()
    return t .. (key() and "" or " Set a key in Key Bindings > QuickFlips.")
  end)
  nameLine = line(p, FONTS[12][2], 440, "CENTER")
  nameLine:SetTextColor(rgb(C.body))
  nameLine:SetPoint("TOPRIGHT", -12, -550)
  buy = buyButton(p, 440, 44, { idle = "Click a deal to check it, then Buy" })
  buy:SetPoint("TOPRIGHT", -12, -566)
  -- the page's parts by name (the layout preview's paths and the tests read them)
  p.chips, p.moreChip, p.newChip, p.editBtn, p.morePop, p.summary, p.fun = chips, moreChip, newChip, editBtn, morePop, summary, fun
  p.more, p.loadLink, p.leftLink, p.deals, p.card, p.detail = moreText, loadLink, leftLink, dealList, card, detail
  p.status, p.next, p.nameLine, p.buy = statusText, nextBtn, nameLine, buy
end

-- Saved-search editor v2 (docs/V2_PHASE2B_SPEC.md 8) ---------------------------------------------------------------
-- E: the open editor's state. s: the search being edited (nil: a new one); types / cls / q: the chips on (armor
-- subclasses, plain classes 2 / 9 / 15, qualities); inv: the slots picked (an old search's impossible ones too);
-- all: All slots; extra: entries without a chip, kept as they are; sfx: the suffix picker; sec2 / picker: the
-- right column's accordion; armed: Delete's first click.
local E = { types = {}, cls = {}, q = {}, inv = {} }
local QCHIPS = { 2, 3, 4 }
local TCHIPS = { { 1 }, { 2 }, { 3 }, { 4 }, { 6 }, { 0 }, { cls = 2 }, { cls = 9 }, { cls = 15 } } -- Type chips, in order
local CLASS_ORDER = { ARMOR, Enum.ItemClass.Weapon, Enum.ItemClass.Recipe, Enum.ItemClass.Miscellaneous }
local SECOND = { 4, { class = 4, sub = 1 }, { class = 4, sub = 0 }, { class = 4, inv = 16 }, { class = 4, inv = 2 }, { class = 4, inv = 11 },
  { class = 4, inv = 12 }, { class = 4, inv = 23 } } -- "Make a second search for cloaks & jewelry"
local PAGE = 10 -- suffix picker: 2 columns x 5 rows

local function trim(s) return (s:match("^%s*(.-)%s*$")) end

-- A new search with the defaults.
local function blank()
  local o = QF.db.opt
  return { name = "", text = "", classes = {}, qualities = { 2, 3, 4 }, minLevel = 0, maxLevel = 0, ilvlMin = 0, ilvlMax = 0,
    maxPct = o.defaultMaxPct, minProfit = o.defaultMinProfit, suffixes = {}, uncollected = false, vendor = true, sound = true,
    rotate = true, minEv = "Some", sim = o.sim }
end

local function typeList()
  local t = {}
  for _, x in ipairs(Core.TYPE_ORDER) do if E.types[x] then t[#t + 1] = x end end
  return t
end
-- The slots shown, the ones picked among them, and the picked ones no chosen type can have.
local function slotState()
  local valid, picked, dropped, ok = Core.editorSlots(typeList()), {}, {}, {}
  for _, i in ipairs(valid) do
    ok[i] = true
    if E.inv[i] and not E.all then picked[#picked + 1] = i end
  end
  for _, i in ipairs(Core.SLOT_ORDER) do if E.inv[i] and not ok[i] then dropped[#dropped + 1] = i end end
  return valid, picked, dropped
end

-- The classes the chips save (8.2): the plain classes, the armor types (all six: the plain 4 alone), the picked
-- slots unless all or none of the shown ones are, then the kept entries.
local function classesOf()
  local out, types = {}, typeList()
  local valid, picked = slotState()
  for _, c in ipairs(CLASS_ORDER) do
    if (c == ARMOR and #types > 0) or E.cls[c] then out[#out + 1] = c end
  end
  if #types < 6 then for _, t in ipairs(types) do out[#out + 1] = { class = ARMOR, sub = t } end end
  if #types > 0 and #picked > 0 and #picked < #valid then
    for _, i in ipairs(picked) do out[#out + 1] = { class = ARMOR, inv = i } end
  end
  for _, c in ipairs(E.extra) do out[#out + 1] = c end
  return out
end

local function num0(box) local t = trim(box:GetText()); return t == "" and 0 or tonumber(t) end

-- The editor's search as typed so far (bad numbers read as 0): for the read-back and the second search.
local function draft()
  local inp = editor.inputs
  local s = { name = trim(inp.name:GetText()), text = trim(inp.text:GetText()), classes = classesOf(), qualities = {}, suffixes = {},
    minLevel = num0(inp.minLevel) or 0, maxLevel = num0(inp.maxLevel) or 0, ilvlMin = num0(inp.ilvlMin) or 0, ilvlMax = num0(inp.ilvlMax) or 0,
    maxPct = (num0(inp.maxPct) or 0) / 100, minProfit = math.floor(((num0(inp.gold) or 0) * 10000 + (num0(inp.silver) or 0) * 100) + 0.5),
    minEv = E.minEv, sim = math.floor(num0(inp.sim) or QF.db.opt.sim), uncollected = editor.uncollected:GetChecked() and true or false,
    vendor = editor.vendor:GetChecked() and true or false, sound = E.sound, rotate = E.rotate }
  for _, q in ipairs(QCHIPS) do if E.q[q] then s.qualities[#s.qualities + 1] = q end end
  for x in pairs(E.sfx.on) do s.suffixes[#s.suffixes + 1] = x end
  table.sort(s.suffixes)
  local valid, picked = slotState()
  s.noSlot = #valid > 0 and not E.all and #picked == 0
  return s
end

local function setStatus(t, bad)
  editor.status:SetText(t and bad and ("|cff" .. C.minus .. t .. "|r") or t or "")
end

-- Delete's first click arms it; any other click puts it back.
local function disarm()
  if not E.armed then return end
  E.armed = false
  relabel(editor.del, "Delete")
  setStatus(nil)
end
local function act(fn) return function(...) disarm(); fn(...) end end

-- The suffix picker's list: checked first, then A-Z (fixed while open), filtered by the box's text.
local function pickerList()
  local f, out = trim(editor.filter:GetText()):lower(), {}
  for _, x in ipairs(E.sfx.list) do
    if f == "" or x:lower():find(f, 1, true) then out[#out + 1] = x end
  end
  return out
end

local refreshEditor
local function fillPicker()
  local list = pickerList()
  E.sfx.offset = math.max(0, math.min(E.sfx.offset, math.max(0, math.ceil(#list / PAGE) - 1) * PAGE))
  for i, cb in ipairs(editor.boxes) do
    local x = list[E.sfx.offset + i]
    cb.sfx = x
    cb.label:SetText(x or "")
    cb:SetChecked(x ~= nil and E.sfx.on[x] == true)
    cb:SetShown(x ~= nil)
  end
  local rest = #list - E.sfx.offset - PAGE
  editor.page:SetShown(#list > PAGE)
  relabel(editor.page, rest > 0 and (rest .. " more") or "Back to the top")
  editor.holder:SetText("Filter " .. #E.sfx.list .. " known suffixes")
  editor.holder:SetShown(editor.filter:GetText() == "")
end

-- Places widgets with Core.flow over 340 px in inset box from row top y (h px rows, gap apart, 4 by default), each
-- h tall and centred on its row; returns the y under the last row.
local function flowAt(box, items, y, h, gap)
  gap = gap or 4
  local w = {}
  for i, x in ipairs(items) do w[i] = x:GetWidth() end
  local pos, rows = Core.flow(w, 340, 6), 0
  for i, x in ipairs(items) do
    x:SetHeight(h)
    x:SetPoint("LEFT", box, "TOPLEFT", 10 + pos[i].x, -(10 + y + (pos[i].row - 1) * (h + gap) + h / 2))
    rows = math.max(rows, pos[i].row)
  end
  return y + rows * (h + gap) - gap
end

local function at(region, inset, x, y) region:SetPoint("TOPLEFT", inset, "TOPLEFT", 10 + x, -(10 + y)) end

-- The left column (8.2): rows from the top of its inner area. When Type and Slots wrap so far that Name has would
-- pass the 352 px inner area (3 Type rows, then 3 slot rows and the note, or 4 slot rows), their chips are laid out
-- again 20 tall and 2 apart.
-- Limit: one tighter step (the mock's widest case ends at 334); scroll the column if real widths ever need more.
local function layoutLeft(tight)
  local L, h, gap = editor.left, tight and 20 or 24, tight and 2 or 4
  for _, c in ipairs(editor.qchips) do
    c:set(QNAME[c.q], E.q[c.q], ITEM_QUALITY_COLORS[c.q] and ITEM_QUALITY_COLORS[c.q].hex:sub(5))
  end
  local x = 92
  for _, c in ipairs(editor.qchips) do
    at(c, L, x, 74)
    x = x + c:GetWidth() + 6
  end
  editor.typeLabel:SetWidth(editor.typeLabel:GetStringWidth())
  local items = { editor.typeLabel }
  for _, c in ipairs(editor.tchips) do
    c:set(c.name, c.t.cls and E.cls[c.t.cls] or (not c.t.cls and E.types[c.t[1]]))
    items[#items + 1] = c
  end
  local y = flowAt(L, items, 134, h, gap) + 6
  local valid, picked, dropped = slotState()
  local armor = #typeList() > 0 and #valid > 0
  editor.allSlots:SetShown(armor)
  for _, c in ipairs(editor.schips) do c:Hide() end
  if armor then
    editor.allSlots:set("All slots", E.all, "gold")
    local list = { editor.allSlots }
    for k, i in ipairs(valid) do
      local c = editor.schips[k]
      c.inv = i
      c:set(Core.SLOT_NAMES[i], E.inv[i] == true and not E.all)
      c:Show()
      list[#list + 1] = c
    end
    y = flowAt(L, list, y, h, gap) + 6
  end
  editor.note:SetShown(#dropped > 0 or E.removed ~= nil)
  if editor.note:IsShown() then
    at(editor.note, L, 0, y)
    local n = E.removed or dropped
    local names = {}
    for k, i in ipairs(n) do names[k] = Core.SLOT_NAMES[i] end
    editor.note.icon:SetShown(E.removed == nil)
    editor.note.details:SetShown(E.removed == nil)
    editor.note.label:SetPoint("LEFT", E.removed and 8 or 26, 0)
    editor.note.label:SetText(E.removed and ("|cff" .. C.plus .. "Removed " .. Core.andList(names) .. ".|r")
      or ("Save removes " .. plural(#n, "slot") .. (#n == 1 and " that never matches" or " that never match")))
    editor.dropped = names
    y = y + 26 + 6
  end
  at(editor.textLabel, L, 0, y + 7)
  at(editor.inputs.text, L, 92, y)
  if y + 28 > 352 and not tight then return layoutLeft(true) end
end

-- The right column (8.4): section 2 open, or folded to its title and a summary while the picker is open.
local function layoutRight()
  local R, open = editor.right, not E.picker
  editor.sec2:SetText((open and "- " or "+ ") .. "2 · What counts as a deal")
  for _, x in ipairs(editor.sec2rows) do x:SetShown(open) end
  editor.sec2sum:SetShown(not open)
  if not open then
    local s = draft()
    editor.sec2sum:SetText(((s.maxPct or 0) > 0 and ("At most " .. pct(s.maxPct) .. " of resale") or "Under resale") .. ", "
      .. ((s.minProfit or 0) > 0 and (Core.goldText(s.minProfit) .. "+ profit") or "any profit") .. ", "
      .. (s.minEv == "Solid" and "Solid evidence" or "Some evidence or better") .. ", similar within " .. plural(s.sim, "level") .. ", vendor flips "
      .. (s.vendor and "on" or "off") .. ".")
  end
  local y = open and 250 or 54
  at(editor.divider, R, 0, y + 6)
  at(editor.sec3, R, 0, y + 13 + 4)
  y = y + 13 + 24
  -- tokens: one per picked suffix; at most 2 rows, else the second ends with "+N more" (+ Add suffix is on the title line)
  local picked = {}
  for x in pairs(E.sfx.on) do picked[#picked + 1] = x end
  table.sort(picked)
  editor.anySfx:SetShown(#picked == 0)
  at(editor.anySfx, R, 0, y + 7)
  local function try(k) -- tokens 1..k, then "+N more" when some are left: the widgets, and whether they fit in 2 rows
    local list, w = {}, {}
    for i = 1, k do
      local t = editor.tokens[i]
      t.sfx = picked[i]
      t.label:SetText(picked[i])
      t:SetWidth(8 + t.label:GetStringWidth() + 4 + 18 + 4)
      list[#list + 1] = t
    end
    if k < #picked then
      editor.moreSfx:set("+" .. (#picked - k) .. " more")
      list[#list + 1] = editor.moreSfx
    end
    if #list == 0 then return list, true end
    for i, x in ipairs(list) do w[i] = x:GetWidth() end
    local pos = Core.flow(w, 340, 6)
    return list, pos[#pos].row <= 2
  end
  local k = math.min(#picked, #editor.tokens)
  local list, fits = try(k)
  while not fits and k > 0 do
    k = k - 1
    list, fits = try(k)
  end
  for i, t in ipairs(editor.tokens) do t:SetShown(i <= k) end
  editor.moreSfx:SetShown(k < #picked)
  flowAt(R, list, y, 26)
  y = y + 56 + 8
  editor.picker:SetShown(E.picker == true)
  if E.picker then
    at(editor.picker, R, 0, y)
    fillPicker()
  end
end

local function readBack()
  editor.read:SetText(Core.readBack(draft()))
end

function refreshEditor()
  layoutLeft()
  layoutRight()
  editor.rotate:set("In Next rotation (" .. keyName() .. ")", E.rotate)
  editor.sound:set("Sound on new deals", E.sound)
  editor.rotate:SetPoint("RIGHT", editor.sound, "LEFT", -8, 0)
  editor.ev:set(E.minEv == "Solid" and 2 or 1)
  readBack()
end

local function closeEditor()
  editor.pop:Hide()
  editor:Hide()
  body:Show()
  refresh()
end

-- Opens the editor on search s (nil: a new one); with = for a new search, every field of with over blank() (Explore's
-- Save as search); note: the status line's words. A saved Thin opens as Some.
function openEditor(s, with, note)
  E.s = s
  local x = s or blank()
  if not s and with then for k, v in pairs(with) do x[k] = v end end
  E.types, E.cls, E.q, E.inv, E.all, E.removed, E.armed, E.picker = {}, {}, {}, {}, false, nil, false, false
  E.minEv, E.sound, E.rotate = x.minEv == "Solid" and "Solid" or "Some", x.sound ~= false, x.rotate ~= false
  local p = Core.searchParts(x)
  if p.armor then for _, t in ipairs(p.types) do E.types[t] = true end end
  for _, c in ipairs(p.classes) do E.cls[c] = true end
  E.extra = p.extra
  for _, i in ipairs(p.slots) do E.inv[i] = true end
  for _, i in ipairs(p.dropped) do E.inv[i] = true end
  E.all = #p.slots == 0 or #p.slots == #p.valid
  if E.all then for _, i in ipairs(p.valid) do E.inv[i] = nil end end
  for _, q in ipairs(x.qualities) do E.q[q] = true end
  local inp = editor.inputs
  inp.name:SetText(x.name)
  inp.text:SetText(x.text or "")
  inp.minLevel:SetText(tostring(x.minLevel or 0))
  inp.maxLevel:SetText(tostring(x.maxLevel or 0))
  inp.ilvlMin:SetText(tostring(x.ilvlMin or 0))
  inp.ilvlMax:SetText(tostring(x.ilvlMax or 0))
  inp.maxPct:SetText(("%g"):format((x.maxPct or 0) * 100))
  inp.gold:SetText(tostring(math.floor((x.minProfit or 0) / 10000)))
  inp.silver:SetText(("%02d"):format(math.floor((x.minProfit or 0) / 100) % 100))
  inp.sim:SetText(tostring(x.sim or QF.db.opt.sim))
  editor.uncollected:SetChecked(x.uncollected)
  editor.vendor:SetChecked(x.vendor)
  -- suffixes: the search's own (checked) first, then the rest A-Z; the order holds while the editor is open
  local on, list = {}, {}
  for _, sx in ipairs(x.suffixes) do
    if not on[sx] then on[sx], list[#list + 1] = true, sx end
  end
  table.sort(list)
  for _, sx in ipairs(QF.suffixes()) do
    if not on[sx] then list[#list + 1] = sx end
  end
  E.sfx = { list = list, on = on, offset = 0 }
  editor.filter:SetText("")
  editor.title:SetText(s and "Edit search" or "New search")
  editor.del:SetShown(s ~= nil)
  relabel(editor.del, "Delete")
  setStatus(note)
  editor.pop:Hide()
  morePop:Hide()
  body:Hide()
  editor:Show()
  refreshEditor()
end

-- Save (8.7): validate, store gold as copper and percent as a fraction, select the search; true when saved.
local function saveEditor()
  local inp = editor.inputs
  local name = trim(inp.name:GetText())
  if name == "" then return setStatus("Name is required.", true) end
  local searches, at = QF.db.searches, nil
  for i, s in ipairs(searches) do
    if s == E.s then
      at = i
    elseif s.name == name then
      return setStatus("Another search already has that name.", true)
    end
  end
  local n = {}
  for _, f in ipairs({ { "minLevel", "Req. level" }, { "maxLevel", "Req. level" }, { "maxPct", "Price at most" }, { "gold", "Profit at least" },
    { "silver", "Profit at least" }, { "sim", "Similar items" }, { "ilvlMin", "Item level" }, { "ilvlMax", "Item level" } }) do
    n[f[1]] = num0(inp[f[1]])
    if not n[f[1]] or n[f[1]] < 0 then return setStatus("Not a valid number: " .. f[2], true) end
  end
  local s = draft()
  s.name, s.noSlot, s.idea = name, nil, E.s and E.s.idea -- an idea's search stays its card's (ledger 284a)
  s.minLevel, s.maxLevel = math.floor(n.minLevel), math.floor(n.maxLevel)
  s.ilvlMin, s.ilvlMax = math.floor(n.ilvlMin), math.floor(n.ilvlMax)
  s.maxPct, s.minProfit = n.maxPct / 100, math.floor(n.gold * 10000 + n.silver * 100 + 0.5)
  s.sim = math.max(1, math.floor(n.sim))
  local _, _, dropped = slotState()
  if #dropped > 0 then -- the note says what Save removed
    E.removed = dropped
    layoutLeft()
  end
  at = at or #searches + 1 -- a new search goes last
  searches[at] = s
  selected = s
  closeEditor()
  return s
end

-- "Make a second search for cloaks & jewelry" (8.3): the edited search's settings with the cloak and jewelry classes,
-- saved as its own search; the edited one is not saved.
local function secondSearch()
  local s, taken = draft(), {}
  for _, x in ipairs(QF.db.searches) do taken[x.name] = true end
  local name, i = "Cloaks & jewelry", 1
  while taken[name] do
    i = i + 1
    name = "Cloaks & jewelry " .. i
  end
  s.name, s.noSlot, s.classes = name, nil, {}
  for k, c in ipairs(SECOND) do s.classes[k] = type(c) == "table" and { class = c.class, sub = c.sub, inv = c.inv } or c end
  table.insert(QF.db.searches, s)
  editor.pop:Hide()
  setStatus('Saved a second search, "' .. name .. '". Sent nothing.')
end

-- The editor's inputs: InputBoxTemplate boxes, 28 tall, 14 px; Tab / Shift-Tab cycle through the shown ones.
local TAB = { "name", "minLevel", "maxLevel", "text", "maxPct", "gold", "silver", "sim", "ilvlMin", "ilvlMax", "filter" }
local function tabList()
  local t = {}
  for _, k in ipairs(TAB) do
    local box = editor.inputs[k]
    if (k ~= "filter" or E.picker) and (box.sec2 == nil or not E.picker) then t[#t + 1] = box end
  end
  return t
end
local function input(parent, key, w)
  local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  eb:SetAutoFocus(false)
  eb:SetSize(w, 28)
  eb:SetFontObject(FONTS[14][2])
  eb:SetScript("OnTabPressed", function(self)
    local list = tabList()
    for i, b in ipairs(list) do
      if b == self then
        list[(i - 1 + (IsShiftKeyDown() and -1 or 1)) % #list + 1]:SetFocus()
        return
      end
    end
  end)
  eb:SetScript("OnEditFocusGained", disarm)
  eb:SetScript("OnTextChanged", function() if editor:IsShown() then readBack() end end)
  eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  editor.inputs[key] = eb
  return eb
end

local function words(parent, px, token, t)
  local fs = text(parent, px, token)
  fs:SetText(t)
  return fs
end

local function check(parent, t)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(20, 20)
  cb.label = words(cb, 12, "body", t)
  cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  cb:SetScript("OnClick", act(function() refreshEditor() end))
  return cb
end

local function createEditor(p)
  editor = CreateFrame("Frame", nil, p)
  editor:SetAllPoints()
  editor.inputs = {}
  editor:Hide()
  -- heading row (y 72-104)
  local back = btn(editor, "link", nil, 20, "< Snipe", act(closeEditor))
  back:SetNormalFontObject(FONTS[14][1])
  back:SetHighlightFontObject(FONTS[14][2])
  relabel(back, "< Snipe")
  back:SetPoint("LEFT", editor, "TOPLEFT", 12, -88)
  tip(back, function() return "Back to Snipe without saving. Sends nothing." end)
  editor.title = words(editor, 16, "gold", "Edit search")
  editor.title:SetPoint("LEFT", editor, "TOPLEFT", 80, -88)
  local nl = words(editor, 14, "gold", "Name")
  nl:SetPoint("LEFT", editor, "TOPLEFT", 190, -88)
  input(editor, "name", 150):SetPoint("LEFT", editor, "TOPLEFT", 232, -88)
  editor.sound = chip(editor, 26, 12)
  editor.sound:SetPoint("RIGHT", editor, "TOPRIGHT", -12, -88)
  editor.sound:SetScript("OnClick", act(function() E.sound = not E.sound; refreshEditor() end))
  tip(editor.sound, function() return "Plays a sound when this search finds a new deal (and the Options sound is on). Sends nothing." end)
  editor.rotate = chip(editor, 26, 12)
  editor.rotate:SetScript("OnClick", act(function() E.rotate = not E.rotate; refreshEditor() end))
  tip(editor.rotate, function() return "Next (" .. keyName() .. ") runs the searches in rotation one after another. Sends nothing." end)

  -- left column: "1 · What to ask the Auction House for"
  local L = inset(editor)
  editor.left = L
  L:SetPoint("TOPLEFT", 12, -112)
  L:SetSize(360, 372)
  at(words(L, 14, "gold", "1 · What to ask the Auction House for"), L, 0, 0)
  at(words(L, 12, "sec", "Sent with the search"), L, 0, 18)
  at(words(L, 12, "body", "Req. level"), L, 0, 47)
  at(input(L, "minLevel", 44), L, 92, 40)
  at(words(L, 12, "body", "to"), L, 142, 47)
  at(input(L, "maxLevel", 44), L, 162, 40)
  at(words(L, 12, "body", "Quality"), L, 0, 80)
  editor.qchips = {}
  for i, q in ipairs(QCHIPS) do
    local c = chip(L, 26, 12, 8)
    c.q = q
    local qc = ITEM_QUALITY_COLORS[q]
    c.bar = c:CreateTexture(nil, "ARTWORK")
    c.bar:SetPoint("BOTTOMLEFT")
    c.bar:SetPoint("BOTTOMRIGHT")
    c.bar:SetHeight(2)
    c.bar:SetColorTexture(qc and qc.r or 1, qc and qc.g or 1, qc and qc.b or 1, 1)
    c:SetScript("OnClick", act(function() E.q[q] = not E.q[q] or nil; refreshEditor() end))
    tip(c, function() return "Sent with the search as a quality. Sends nothing until you search." end)
    editor.qchips[i] = c
  end
  editor.uncollected = check(L, "Only appearances I haven't collected")
  at(editor.uncollected, L, 0, 106)
  tip(editor.uncollected, function() return "Asks the Auction House for appearances you haven't collected." end)
  editor.typeLabel = words(L, 12, "body", "Type")
  editor.typeLabel:SetHeight(24)
  editor.tchips = {}
  for i, t in ipairs(TCHIPS) do
    local c = chip(L, 24, 12, 8)
    c.t = t
    c.name = t.cls and Core.CLASS_NAMES[t.cls]:gsub(" items$", "") or Core.TYPE_NAMES[t[1]]
    c:SetScript("OnClick", act(function()
      if t.cls then E.cls[t.cls] = not E.cls[t.cls] or nil else E.types[t[1]] = not E.types[t[1]] or nil end
      refreshEditor()
    end))
    tip(c, function() return "Sent with the search as an item type. Sends nothing until you search." end)
    editor.tchips[i] = c
  end
  editor.allSlots = chip(L, 24, 12, 8)
  editor.allSlots:SetScript("OnClick", act(function()
    E.all = true
    for _, i in ipairs(Core.editorSlots(typeList())) do E.inv[i] = nil end
    refreshEditor()
  end))
  tip(editor.allSlots, function()
    local types = typeList()
    return "All " .. #Core.editorSlots(types) .. " " .. (#types == 1 and Core.TYPE_NAMES[types[1]]:lower() or "armor")
      .. " slots: sends one filter. Pick a few to send one per slot."
  end)
  editor.schips = {}
  for k = 1, #Core.SLOT_ORDER do
    local c = chip(L, 24, 12, 8)
    c:SetScript("OnClick", act(function(self)
      E.all = false
      E.inv[self.inv] = not E.inv[self.inv] or nil
      refreshEditor()
    end))
    tip(c, function() return "Sent with the search as a slot of the types you picked. Sends nothing until you search." end)
    editor.schips[k] = c
  end
  -- the old impossible slots: a warn box with the details link (8.3)
  local note = CreateFrame("Frame", nil, L)
  editor.note = note
  note:SetSize(340, 26)
  fill(note, C.warn, 0.10)
  edge(note, "8a6a2a")
  note.icon = note:CreateTexture(nil, "ARTWORK")
  note.icon:SetTexture(ALERT)
  note.icon:SetSize(12, 12)
  note.icon:SetPoint("LEFT", 8, 0)
  note.label = words(note, 12, "warn", "")
  note.details = btn(note, "link", nil, 16, "details", act(function() editor.pop:SetShown(not editor.pop:IsShown()) end))
  note.details:SetPoint("LEFT", note.label, "RIGHT", 8, 0)
  tip(note.details, function() return "What these slots were and what to do instead. Sends nothing." end)
  editor.textLabel = words(L, 12, "body", "Name has")
  input(L, "text", 248)

  -- right column: "2 · What counts as a deal" and "3 · Only these suffixes"
  local R = inset(editor)
  editor.right = R
  R:SetPoint("TOPLEFT", 388, -112)
  R:SetSize(360, 372)
  editor.sec2 = btn(R, "link", nil, 18, "- 2 · What counts as a deal", act(function()
    E.picker = false -- opening section 2 closes the picker
    refreshEditor()
  end))
  editor.sec2:SetNormalFontObject(FONTS[14][1])
  editor.sec2:SetHighlightFontObject(FONTS[14][2])
  editor.sec2:GetFontString():SetJustifyH("LEFT")
  editor.sec2:GetFontString():ClearAllPoints()
  editor.sec2:GetFontString():SetPoint("LEFT")
  editor.sec2:SetWidth(300)
  at(editor.sec2, R, 0, 0)
  tip(editor.sec2, function() return E.picker and "Opens the deal rule (and closes the suffix list). Sends nothing." or "The deal rule. Sends nothing." end)
  editor.sec2sum = words(R, 12, "sec", "")
  editor.sec2sum:SetWidth(340)
  editor.sec2sum:SetJustifyH("LEFT")
  editor.sec2sum:SetWordWrap(true)
  at(editor.sec2sum, R, 0, 22)
  local rows = {}
  local function row(x) rows[#rows + 1] = x; return x end
  at(row(words(R, 12, "sec", "Checked on each result")), R, 0, 18)
  at(row(words(R, 12, "body", "Price at most")), R, 0, 47)
  at(row(input(R, "maxPct", 44)), R, 112, 40)
  at(row(words(R, 12, "body", "% of resale")), R, 162, 47)
  at(row(words(R, 12, "body", "Profit at least")), R, 0, 81)
  at(row(input(R, "gold", 44)), R, 112, 74)
  local function coin(atlas, x)
    local t = R:CreateTexture(nil, "ARTWORK")
    t:SetAtlas(atlas)
    t:SetSize(10, 10)
    at(row(t), R, x, 83)
  end
  coin("coin-gold", 160)
  at(row(input(R, "silver", 36)), R, 180, 74)
  coin("coin-silver", 220)
  at(row(words(R, 12, "sec", "after the AH cut and deposit")), R, 112, 104)
  at(row(words(R, 12, "body", "Evidence at least")), R, 0, 131)
  editor.ev = seg(R, { "Some", "Solid" }, 28, act(function(i)
    E.minEv = ({ "Some", "Solid" })[i]
    refreshEditor()
  end), 64)
  at(row(editor.ev), R, 112, 124)
  editor.ev.tips = { "Enough prices to act on (the default). Sends nothing.", "Only lots of prices that agree. Sends nothing." }
  at(row(words(R, 12, "body", "Similar items: required level within")), R, 0, 165)
  at(row(input(R, "sim", 36)), R, 252, 158)
  editor.vendor = check(R, "Also flag vendor flips (a vendor pays more)")
  at(row(editor.vendor), R, 0, 194)
  tip(editor.vendor, function() return "Stars a listing a vendor pays more for, even without a resale. Sends nothing." end)
  at(row(words(R, 12, "body", "Item level")), R, 0, 229)
  at(row(input(R, "ilvlMin", 44)), R, 112, 222)
  at(row(words(R, 12, "body", "to")), R, 162, 229)
  at(row(input(R, "ilvlMax", 44)), R, 182, 222)
  at(row(words(R, 12, "sec", "0 = any")), R, 234, 229)
  for _, k in ipairs({ "maxPct", "gold", "silver", "sim", "ilvlMin", "ilvlMax" }) do editor.inputs[k].sec2 = true end
  editor.sec2rows = rows
  editor.divider = R:CreateTexture(nil, "ARTWORK")
  editor.divider:SetSize(340, 1)
  paint(editor.divider, C.line)
  editor.sec3 = words(R, 14, "gold", "3 · Only these suffixes")
  editor.anySfx = words(R, 12, "sec", "Empty = any suffix") -- where the tokens go, while there are none
  editor.tokens = {}
  for i = 1, 8 do
    local t = CreateFrame("Frame", nil, R)
    t:SetHeight(26)
    fill(t, C.chip)
    edge(t, C.gold)
    t.label = text(t, 12, "white")
    t.label:SetPoint("LEFT", 8, 0)
    local x = btn(t, "link", 18, 18, "×", act(function()
      E.sfx.on[t.sfx] = nil
      refreshEditor()
    end))
    x:SetNormalFontObject(FONTS[12][2])
    x:GetFontString():SetTextColor(rgb(C.sec))
    x:SetPoint("RIGHT", -4, 0)
    tip(x, function() return "Removes " .. tostring(t.sfx) .. " from this search. Sends nothing." end)
    editor.tokens[i] = t
  end
  local function openPicker() E.picker = true; refreshEditor() end -- the picker folds section 2
  editor.addSfx = btn(R, "link", nil, 18, "+ Add suffix", act(openPicker))
  editor.addSfx:SetPoint("RIGHT", editor.sec3, "LEFT", 340, 0) -- the title line's right end
  tip(editor.addSfx, function() return "Opens the list of known suffixes. Sends nothing." end)
  editor.moreSfx = addChip(R, 26, 12, "+1 more", act(openPicker))
  tip(editor.moreSfx, function() return "Opens the list of known suffixes, with every one this search keeps. Sends nothing." end)
  -- the suffix picker: a filter box, 2 x 5 check boxes, paging by 10
  local pk = inset(R)
  editor.picker = pk
  pk:SetSize(340, 184)
  local fb = input(pk, "filter", 260)
  fb:SetPoint("TOPLEFT", 10, -4)
  fb:SetScript("OnTextChanged", function() if editor:IsShown() and E.picker then E.sfx.offset = 0; fillPicker() end end)
  editor.filter = fb
  editor.holder = text(fb, 12, "dim")
  editor.holder:SetPoint("LEFT", 6, 0)
  local done = btn(pk, "link", nil, 20, "Done", act(function() E.picker = false; refreshEditor() end))
  done:SetPoint("TOPRIGHT", -10, -8)
  tip(done, function() return "Closes the suffix list. Sends nothing." end)
  editor.boxes = {}
  for i = 1, PAGE do
    local cb = CreateFrame("CheckButton", nil, pk, "UICheckButtonTemplate")
    cb:SetSize(20, 20)
    cb:SetPoint("TOPLEFT", 8 + math.floor((i - 1) / 5) * 160, -38 - (i - 1) % 5 * 24)
    cb.label = line(cb, FONTS[12][2], 136)
    cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    cb:SetHitRectInsets(0, -136, 0, 0) -- the label toggles the box too
    cb:SetScript("OnClick", act(function(self)
      E.sfx.on[self.sfx] = self:GetChecked() and true or nil
      refreshEditor()
    end))
    editor.boxes[i] = cb
  end
  editor.page = btn(pk, "link", nil, 16, "more", act(function()
    local n = #pickerList()
    E.sfx.offset = E.sfx.offset + PAGE >= n and 0 or E.sfx.offset + PAGE
    fillPicker()
  end))
  editor.page:SetPoint("BOTTOMLEFT", 10, 6)
  pk:EnableMouseWheel(true)
  pk:SetScript("OnMouseWheel", function(_, delta)
    E.sfx.offset = math.max(0, E.sfx.offset - delta * PAGE)
    fillPicker()
  end)

  -- read-back (y 488-554)
  local rb = inset(editor)
  rb:SetPoint("TOPLEFT", 12, -488)
  rb:SetSize(736, 66)
  editor.read = text(rb, 12, "body")
  editor.read:SetPoint("TOPLEFT", 10, -7)
  editor.read:SetWidth(716)
  editor.read:SetJustifyH("LEFT")
  editor.read:SetWordWrap(true)
  editor.read:SetMaxLines(4)

  -- footer (y 556-600): Delete, the status, Cancel, Save and search, Save
  editor.del = btn(editor, "secondary", 110, 30, "Delete", function()
    if not E.armed then
      E.armed = true
      relabel(editor.del, "Yes, delete")
      return setStatus('Delete "' .. E.s.name .. '" for good? Click Yes, delete. Sends nothing.')
    end
    local list = QF.db.searches
    for i = #list, 1, -1 do
      if list[i] == E.s then table.remove(list, i) end
    end
    if selected == E.s then selected = nil end
    closeEditor()
  end)
  editor.del:SetPoint("LEFT", editor, "TOPLEFT", 12, -578)
  tip(editor.del, function() return "Deletes this search, in two clicks. Sends nothing." end)
  local save = btn(editor, "primary", 200, 36, "Save", act(saveEditor))
  save:SetPoint("RIGHT", editor, "TOPRIGHT", -12, -578)
  tip(save, function() return "Saves. Sends nothing." end)
  local both = btn(editor, "secondary", 130, 30, "Save and search", act(function()
    local s = saveEditor()
    if s then QF.runSearch(s) end
  end))
  both:SetPoint("RIGHT", save, "LEFT", -10, 0)
  tip(both, function() return "Saves, then sends 1 search." end)
  local cancel = btn(editor, "secondary", 80, 30, "Cancel", act(closeEditor))
  cancel:SetPoint("RIGHT", both, "LEFT", -10, 0)
  tip(cancel, function() return "Closes the editor without saving. Sends nothing." end)
  editor.status = text(editor, 12, "sec")
  editor.status:SetPoint("LEFT", editor, "TOPLEFT", 132, -578)
  editor.status:SetWidth(176)
  editor.status:SetJustifyH("LEFT")
  editor.status:SetWordWrap(true)
  editor.status:SetMaxLines(3)

  -- the old slots' details (8.3): a popover over the left column
  local pop = CreateFrame("Frame", nil, editor)
  editor.pop = pop
  pop:SetFrameStrata("DIALOG")
  pop:SetPoint("TOPLEFT", 22, -404)
  pop:SetSize(420, 166)
  pop:EnableMouse(true)
  fill(pop, "060614", 0.94)
  edge(pop, "9a9aa6", 2)
  pop.body = words(pop, 12, "body", "")
  pop.mean = words(pop, 12, "sec", "If you meant cloaks and jewelry with the same suffixes, make that its own search:")
  pop.after = words(pop, 12, "sec", "")
  for _, fs in ipairs({ pop.body, pop.mean, pop.after }) do
    fs:SetWidth(396)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(true)
  end
  pop.body:SetPoint("TOPLEFT", 12, -12)
  pop.mean:SetPoint("TOPLEFT", 12, -62)
  local make = btn(pop, "secondary", 340, 28, "Make a second search for cloaks & jewelry", act(secondSearch))
  make:SetPoint("TOPLEFT", 12, -96)
  tip(make, function() return "Saves a new search with these settings for cloaks and jewelry. Sends nothing." end)
  local close = btn(pop, "link", nil, 20, "Close", act(function() pop:Hide() end))
  close:SetPoint("LEFT", make, "RIGHT", 16, 0)
  pop.after:SetPoint("TOPLEFT", 12, -130)
  pop:SetScript("OnShow", function()
    local types = {}
    for k, t in ipairs(typeList()) do types[k] = Core.TYPE_NAMES[t] end
    local name = trim(editor.inputs.name:GetText())
    local one = #(editor.dropped or {}) == 1
    pop.body:SetText("Your old " .. (name ~= "" and name or "saved") .. " search also ticked " .. Core.andList(editor.dropped or {})
      .. ". No " .. (#types > 0 and Core.andList(types, "or") or "armor") .. " item uses " .. (one and "that slot, so it" or "those slots, so they")
      .. " never matched anything. Save removes " .. (one and "it." or "them."))
    local n = 0
    for _ in pairs(E.sfx.on) do n = n + 1 end
    pop.after:SetText("Cloth cloaks + Jewelry & other, with the same " .. (n > 0 and (n .. (n == 1 and " suffix, " or " suffixes, ")) or "")
      .. "levels and deal rule. Sends nothing.")
  end)
  pop:Hide()
end

-- The shell (docs/V2_PHASE2B_SPEC.md 6) ---------------------------------------------------------------------
local refreshOptions

local function showTab(name)
  shown = name
  options:Hide()
  for k, page in pairs(pages) do page:SetShown(k == name) end
  paintTabs()
  header() -- the strip's own layout on the Sell tab
end

-- Options opens in place of the current page; the gear, "< Back" and any tab close it.
local function showOptions(on)
  for k, page in pairs(pages) do page:SetShown(not on and k == shown) end
  options:SetShown(on)
  if on then refreshOptions() end
end

-- The panel at scale s: beside the AH when docking is on and it fits the screen's width there (measured on our own
-- panel, never on AuctionHouseFrame), else where it was dragged (UIParent units), else centred. True: docked.
local function anchor(s)
  local o = QF.db.opt
  panel:SetScale(s)
  panel:ClearAllPoints()
  tooWide, dockTop = false, nil
  if o.dock and QF.ahOpen and AuctionHouseFrame then
    -- measured unclamped: the clamp would pull a panel too wide or too tall to dock back on screen (over the AH, or
    -- lifted above its top), so it would always seem to fit; the top is kept in UIParent units for fitting()
    panel:SetClampedToScreen(false)
    panel:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4 / s, 0) -- a 4 unit gap at any size
    local r, t = panel:GetRight(), panel:GetTop()
    panel:SetClampedToScreen(true)
    if not r or r * s <= UIParent:GetWidth() then dockTop = t and t * s; return true end
    panel:ClearAllPoints()
    tooWide = true
  end
  if o.pos then panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", o.pos.x / s, o.pos.y / s) else panel:SetPoint("CENTER") end
  return false
end

-- Core.sizes where the panel is: docked, under our own top (the AH's); floating, the screen's height.
local function fitting()
  return Core.sizes(docked and dockTop or UIParent:GetHeight())
end

-- On AH show, a Size or Dock change and the dock button; never from a timer. A saved size that no longer fits
-- gives way to the largest that does (opt.size is kept, so it comes back when it fits again).
local function place()
  local function largest(want)
    local ok, s = fitting(), 1
    for i, x in ipairs(Core.SIZES) do if ok[i] and x <= want then s = x end end
    return s
  end
  local want = QF.db.opt.size
  docked = anchor(want)
  local s = largest(want)
  if s ~= want then
    local was = docked
    docked = anchor(s)
    -- too wide to dock at the saved size but docked at the smaller one: the room is now the AH's top, not the
    -- screen's height, so pick again; once more is enough, a smaller size is never wider
    if docked ~= was then
      local s2 = largest(s)
      if s2 ~= s then s, docked = s2, anchor(s2) end
    end
  end
  size = s
  if tooWide and not noted then
    noted = true
    print("|cffffd100QuickFlips|r Too wide to dock beside the Auction House at this size and UI scale: drag the panel anywhere.")
  end
  local a = docked and "RedButton-Expand" or "RedButton-Condense"
  dockBtn:SetNormalAtlas(a)
  dockBtn:SetPushedAtlas(a .. "-Pressed")
  dockBtn:SetDisabledAtlas(docked and "RedButton-Expand-Disabled" or "RedButton-Condense-disabled")
  dockBtn:SetHighlightAtlas("RedButton-Highlight", "ADD")
  dockBtn:SetEnabled(QF.ahOpen == true)
  if options:IsShown() then refreshOptions() end
end

-- Options (9): every control writes QuickFlipsDB.opt and sends nothing.
local ctl = {} -- the Options page's controls
local function createOptions()
  options = CreateFrame("Frame", nil, panel)
  options:SetPoint("TOPLEFT", 0, -68)
  options:SetPoint("BOTTOMRIGHT", 0, 10)
  options:Hide()
  -- y: a row's top in panel coordinates, h its height; the region's left edge at x, centred on the row
  local function at(region, x, y, h) region:SetPoint("LEFT", options, "TOPLEFT", x, -(y - 68 + h / 2)) end
  local function words(px, token, t)
    local fs = text(options, px, token)
    fs:SetText(t)
    return fs
  end
  local function heading(t, y, h) at(words(14, "gold", t), 24, y, h or 30) end
  local function caption(t, y, h, x, w)
    local fs = words(12, "sec", t)
    at(fs, x or 442, y, h or 30)
    fs:SetWidth(w or 294)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(true)
    fs.normal = t
    return fs
  end
  local function check(t, onClick)
    local cb = CreateFrame("CheckButton", nil, options, "UICheckButtonTemplate")
    cb:SetSize(20, 20)
    cb.label = text(cb, 12, "body")
    cb.label:SetText(t)
    cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false); refreshOptions() end)
    return cb
  end
  -- A number box: checked on Enter or when it loses focus; anything but a number in lo..hi puts the last good one
  -- back and its caption says so until the next good change.
  ctl.boxes = {}
  local function numBox(w, key, lo, hi, cap, unit, after)
    local eb = CreateFrame("EditBox", nil, options, "InputBoxTemplate")
    eb:SetAutoFocus(false)
    eb:SetSize(w, 28)
    eb:SetFontObject(FONTS[14][2])
    local function commit(self)
      local o, v = QF.db.opt, tonumber(trim(self:GetText()))
      if v and key == "sim" then v = math.floor(v) end
      if v and v >= lo and (not hi or v <= hi) then
        local was = o[key]
        o[key], cap.bad = v, nil
        if after and was ~= v then after() end
      else
        cap.bad = "Not a number: kept " .. o[key] .. unit
      end
      self:SetText(tostring(o[key]))
      refreshOptions()
    end
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end) -- ClearFocus fires OnEditFocusLost: one commit
    eb:SetScript("OnEditFocusLost", commit)
    eb.key = key
    ctl.boxes[#ctl.boxes + 1] = eb
    return eb
  end

  local back = btn(options, "link", nil, 20, "< Back", function() showOptions(false) end)
  at(back, 12, 72, 32)
  words(16, "gold", "Options"):SetPoint("LEFT", back, "RIGHT", 12, 0)

  heading("Size", 116)
  ctl.size = seg(options, { "100%", "115%", "130%" }, 30, function(i)
    QF.db.opt.size = Core.SIZES[i]
    place()
    refreshOptions()
  end, 64)
  at(ctl.size, 236, 116, 30)
  caption("Fonts and rows grow with the panel.", 116)

  heading("Dock", 156)
  ctl.dock = check("Dock beside the Auction House", function(on) QF.db.opt.dock = on; place() end)
  at(ctl.dock, 236, 156, 30)
  ctl.dockCap = words(12, "sec", "")
  ctl.dockCap:SetPoint("LEFT", ctl.dock.label, "RIGHT", 12, 0)

  heading("New posts last", 196)
  ctl.dur = seg(options, { "2 h", "8 h", "24 h" }, 30, function(i) QF.db.opt.sellDur = i; refreshOptions() end, 64)
  at(ctl.dur, 236, 196, 30)
  caption("Used by the Sell tab. Blizzard's own duration setting is never changed.", 196)

  heading("Similar items", 236, 28)
  local within = words(12, "body", "required level within")
  at(within, 236, 236, 28)
  ctl.simCap = caption("For new searches and outside Snipe; each search keeps its own.", 236, 28)
  numBox(44, "sim", 1, 10, ctl.simCap, "", function() QF.fairChanged() end):SetPoint("LEFT", within, "RIGHT", 8, 0)

  heading("Sounds", 276, 24)
  ctl.sound = check("Play a sound for new deals", function(on) QF.db.opt.sound = on end)
  at(ctl.sound, 236, 276, 24)

  heading("Chat and alerts", 316, 24)
  ctl.chat = {}
  for i, c in ipairs({ { "dealChat", "New-deal line in chat" }, { "alert", "Sale alert on screen" },
    { "loginSummary", "Login summary in chat" } }) do
    local cb = check(c[2], function(on) QF.db.opt[c[1]] = on and 1 or 0 end)
    at(cb, 236, 316 + (i - 1) * 24, 24)
    cb.key, ctl.chat[i] = c[1], cb
  end

  heading("Spending caps", 404, 28)
  ctl.capCap = caption("0 = off. Buy is greyed when a buy would go over a cap; unsold stock over its cap is a warning only.",
    436, 28, 236, 500)
  local prev
  for _, c in ipairs({ { "dailyCap", "Daily" }, { "itemCap", "Per item" }, { "tiedCap", "Unsold stock" } }) do
    local l = words(12, "body", c[2])
    if prev then l:SetPoint("LEFT", prev, "RIGHT", 16, 0) else at(l, 236, 404, 28) end
    local eb = numBox(60, c[1], 0, nil, ctl.capCap, "g")
    eb:SetPoint("LEFT", l, "RIGHT", 10, 0)
    prev = words(12, "body", "g")
    prev:SetPoint("LEFT", eb, "RIGHT", 4, 0)
  end

  at(words(12, "sec", "Everything else: type /qf opt in chat."), 24, 572, 16)
end

function refreshOptions()
  local o = QF.db.opt
  local ok = fitting()
  for i, s in ipairs(Core.SIZES) do
    ctl.size:enable(i, ok[i], "Too tall for your screen at this UI scale.")
    if s == size then ctl.size:set(i) end
  end
  ctl.dock:SetChecked(o.dock)
  ctl.dockCap:SetText(docked and "Docked" or tooWide and "Floating: too wide to dock at this size" or "Floating")
  ctl.dur:set(o.sellDur)
  ctl.sound:SetChecked(o.sound)
  for _, cb in ipairs(ctl.chat) do cb:SetChecked(o[cb.key] == 1) end
  for _, eb in ipairs(ctl.boxes) do
    if not eb:HasFocus() then eb:SetText(tostring(o[eb.key])) end
  end
  for _, cap in ipairs({ ctl.simCap, ctl.capCap }) do
    cap:SetText(cap.bad and ("|cff" .. C.minus .. cap.bad .. "|r") or cap.normal)
  end
end

local function create()
  panel = CreateFrame("Frame", nil, UIParent, TPL)
  QF.panel = panel
  panel:SetSize(760, 620)
  panel:SetClampedToScreen(true)
  panel:SetClampRectInsets(0, 0, 0, -34) -- the tab bar (36 tall, 2 over the edge) stays on screen too: 654 in all
  panel:EnableMouse(true)
  panel:SetMovable(true)
  panel:RegisterForDrag("LeftButton")
  panel:SetScript("OnDragStart", function(self) if not docked then self:StartMoving() end end)
  panel:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if docked then return end
    local s = self:GetScale()
    QF.db.opt.pos = { x = self:GetLeft() * s, y = self:GetTop() * s } -- UIParent units, so any size lands there
  end)

  -- title bar (6.4): the logo, the template's title, then Options, Dock / Float and the template's close button
  panel.TitleText:SetFontObject("GameFontNormalLarge")
  panel.TitleText:SetText("QuickFlips")
  local logo = panel:CreateTexture(nil, "OVERLAY")
  logo:SetSize(20, 20)
  logo:SetTexture(ICON)
  logo:SetPoint("TOPLEFT", 8, -2)
  dockBtn = btn(panel, "icon", 24, 24, nil, function()
    QF.db.opt.dock = not QF.db.opt.dock
    place()
  end)
  dockBtn:SetPoint("RIGHT", panel.CloseButton, "LEFT", -2, 0)
  tip(dockBtn, function()
    if not QF.ahOpen then return AH_ONLY end
    return docked and "Docked beside the Auction House. Click to float it where you drag it. Sends nothing."
      or "Floating. Click to dock it beside the Auction House. Sends nothing."
  end)
  local gear = btn(panel, "secondary", 24, 24, nil, function() showOptions(not options:IsShown()) end)
  gear:SetPoint("RIGHT", dockBtn, "LEFT", -2, 0)
  local cog = gear:CreateTexture(nil, "ARTWORK")
  cog:SetSize(14, 14)
  cog:SetPoint("CENTER")
  cog:SetAtlas("questlog-icon-setting")
  tip(gear, function() return "Options: size, docking, sounds, chat lines and spending caps. Sends nothing." end)

  -- header strip (6.5)
  local hd = CreateFrame("Frame", nil, panel)
  panel.header = hd
  hd:SetPoint("TOPLEFT", 12, -32)
  hd:SetSize(736, 36)
  houseText = text(hd, 12, "sec")
  houseText:SetPoint("LEFT")
  scanText = text(hd, 12, "sec")
  scanText:SetPoint("CENTER")
  local scanTip = CreateFrame("Frame", nil, hd)
  scanTip:SetAllPoints(scanText)
  tip(scanTip, function()
    local why = "Fair values come from your last full scan. Scan again for fresher prices."
    return shown == "sell" and ((scanText.long or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. ". " .. why) or why
  end)
  scanBtn = btn(hd, "quiet", 164, 28, "Scan", function()
    QF.startScan()
    header()
  end)
  scanBtn:SetPoint("RIGHT")
  tip(scanBtn, function() return QF.ahOpen and "Full scan of the Auction House. Sends 1 scan (once every 15 min)." or AH_ONLY end)

  -- pages: content runs y 68-610; every page is v2 (Sell since phase 3, Explore and Price check since 0.3.0)
  for _, t in ipairs(TABS) do
    local pg = CreateFrame("Frame", nil, panel)
    pg:SetAllPoints()
    pages[t[1]] = pg
  end
  local sb = CreateFrame("Frame", nil, pages.snipe) -- the Snipe content; the editor opens in its place
  sb:SetAllPoints()
  pages.snipe.body = sb
  createSnipe(sb)
  createEditor(pages.snipe)
  if QF.ui.buildLedger then QF.ui.buildLedger(pages.ledger) end -- LedgerUI.lua
  if QF.ui.buildPrice then QF.ui.buildPrice(pages.price) end -- PriceUI.lua
  if QF.ui.buildSell then QF.ui.buildSell(pages.sell) end -- SellUI.lua
  if QF.ui.buildExplore then QF.ui.buildExplore(pages.explore) end -- ExploreUI.lua
  createOptions()

  -- tab bar (6.6): our own buttons under the bottom edge (no PanelTemplates, nothing on AuctionHouseFrame)
  local bar = CreateFrame("Frame", nil, panel)
  panel.tabBar = bar
  bar:SetSize(760, 36)
  bar:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 0, 2)
  bar.tabs = tabs
  local prev
  for _, t in ipairs(TABS) do
    local b = CreateFrame("Button", nil, bar)
    b.bg = fill(b, "15120f")
    edge(b, C.frame, 2).t:Hide() -- left, right and bottom
    b.label = text(b, 14, "body")
    b.label:SetText(t[2])
    if prev then b:SetPoint("TOPLEFT", prev, "TOPRIGHT", 2, 0) else b:SetPoint("TOPLEFT", 18, 0) end
    b:SetScript("OnClick", function() showTab(t[1]) end)
    if t[1] == "snipe" then -- the current search's deals
      b.pill = pill(b)
      b.pill:SetPoint("LEFT", b.label, "RIGHT", 6, 0)
      tip(b, function(self)
        if not self:IsEnabled() then return AH_ONLY end
        local st = QF.snipe
        if self.pill:IsShown() and st.current then return st.current.name .. ": " .. plural(st.n.deals, "deal") .. " in its results." end
      end)
    end
    tabs[t[1]], prev = b, b
  end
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
      print("|cffffd100QuickFlips|r Bought " .. (pending.link or pending.name) .. " for " .. QF.money(pending.buyout, "exact"))
      QF.snipeDrop(pending.key)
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

-- /qf ledger: the Ledger tab. Away from the AH the panel floats, and stays until its close button is clicked.
function QF.toggleLedger()
  if not panel then create() end
  if panel:IsShown() and shown == "ledger" then
    panel:Hide()
    return
  end
  showTab("ledger")
  panel:Show()
  place()
end

-- AuctionHouseFrame loads on demand: without it the panel floats. When the AH closes a docked panel hides; a
-- floating one (/qf ledger away from the AH, or floated) stays until its close button.
QF.onAH(function(open)
  if open then
    if not panel then create() end
    if not panel:IsShown() then showTab("snipe") end
    panel:Show()
    place()
    if AuctionHouseFrame then toggle:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "TOPRIGHT", 0, 2) end
    toggle:Show()
  elseif panel then
    toggle:Hide()
    if docked then panel:Hide() else place() end
  end
  if panel then
    paintTabs()
    header()
  end
end)

-- shared with LedgerUI.lua, PriceUI.lua, SellUI.lua and ExploreUI.lua, which fill the other tabs; onTick: run each
-- second while shown. money / exact / signed: QF.money's table, exact and signed text (signed coloured).
QF.ui = { label = label, line = line, button = button, pick = pick, inset = inset, setItem = setItem, showTab = showTab, pages = pages,
  makeTable = makeTable, MONEY = MONEY, GREY = GREY, RED = RED, onTick = {}, plural = plural, AH_ONLY = AH_ONLY,
  money = function(c) return QF.money(c, "table") end,
  exact = function(c) return QF.money(c, "exact") end,
  signed = function(c) return "|cff" .. (c < 0 and C.minus or C.plus) .. QF.money(c, "signed") .. "|r" end,
  C = C, rgb = rgb, FONTS = FONTS, BANDS = BANDS, ALERT = ALERT, CHECK = CHECK, text = text, fill = fill, edge = edge,
  tip = tip, itemClick = itemRow.click, btn = btn, setKind = setKind, relabel = relabel, seg = seg, square = square, pips = pips, chip = chip,
  badge = badgeOf, vchip = vchip, keycap = keycap, styled = styled, ruler = ruler, funnel = funnel, ARROW = ARROW,
  ARROW_UP = ARROW_UP, ARROW_DOWN = ARROW_DOWN, NOUNS = NOUNS, ago = ago,
  num = num, blank = blank,
  -- Explore's Edit first: the editor on the Snipe tab with the defaults plus t, saved only by its Save. Sends nothing.
  newSearch = function(t, note)
    showTab("snipe")
    refresh()
    openEditor(nil, t, note)
  end, select = function(s) selected = s end,
  buyButton = buyButton, paintBuy = paintBuy, STATUS = STATUS, pending = function() return pending end }
