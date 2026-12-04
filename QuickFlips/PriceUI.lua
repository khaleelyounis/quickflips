local _, ns = ...
local QF, Core = ns.QF, ns.Core
local ui = QF.ui

-- The Price check tab (docs/V2_PHASE4_SPEC.md): one item and suffix, an optional price, judged from saved data with the
-- one fair value (QF.fair); Check listings now is its only request. UI.lua builds the panel and calls ui.buildPrice once;
-- a refresh only sets text, colours, sizes, points and visibility.
local C, rgb, FONTS = ui.C, ui.rgb, ui.FONTS
local EVN = { Thin = 1, Some = 2, Solid = 3 } -- UI.lua's own is local
local NONE, DAY = {}, 86400
local COINS = { "coin-gold", "coin-silver", "coin-copper" }

local page
-- the page state (4.3), session memory only. item = { id, base, sfx ("0" none, "?" any, else a name), price, entry (the
-- Snipe entry it came from), key (a Ledger link key), pet }; fx, c, f, search, rule, others, isDefault, v, good: the model;
-- deal: the entry Check listings now sent; refused: that click's "busy" / "closed"; own: an entry's numbers still hold;
-- notFound: the typed text no name matched; sg, sm: the two popups' rows
local P = { sg = {}, sm = {} }
local L, H, F, MV, SP, LS, E = {}, nil, nil, nil, nil, nil, nil
local SG, SM

local function m(c) return QF.money(c, "table") end
local function ex(c) return QF.money(c, "exact") end
local function colored(token, s) return "|cff" .. (C[token] or token) .. s .. "|r" end
local function pct(x) return math.floor(x * 100 + 0.5) .. "%" end
local function trim(s) return (s:match("^%s*(.-)%s*$")) end
local function count(n, one, many) return n .. " " .. (n == 1 and one or many) end
local function cap(s) return (s:gsub("^%l", string.upper)) end

-- Widths (4.5): UI.lua's estimate, 6.6 px a character at 12 px, scaled by size; an icon counts 2. Names are cut here,
-- with "...", so a font string never truncates; money and numbers never are.
local function chars(s)
  s = s:gsub("|A.-|a", "~~"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local _, n = s:gsub("[^\128-\191]", "")
  return n
end
local function fits(s, w, px) return chars(s) * 0.55 * (px or 12) <= w end
local function cut(name, w, px, head, tail)
  head, tail = head or "", tail or ""
  if fits(head .. name .. tail, w, px) then return name, false end
  while #name > 1 and not fits(head .. name .. "..." .. tail, w, px) do name = name:gsub("[%z\1-\127\194-\244][\128-\191]*$", "") end
  return name .. "...", true
end

-- "of the Defender", "without a suffix", "of any suffix"; a key name as a row says it
local function of(sfx) return sfx == "?" and "of any suffix" or sfx == "0" and "without a suffix" or sfx end
local function keyLabel(name) return name == "0" and "without a suffix" or name:sub(1, 1) == "?" and "an unnamed suffix" or name end
local function named(sfx) return sfx ~= "0" and sfx ~= "?" end
local function fullName(it)
  it = it or P.item
  return (it.base or ("Item " .. tostring(it.id))) .. (named(it.sfx) and (" " .. it.sfx) or "")
end
local function lowest(list) local lo; for _, p in ipairs(list or NONE) do lo = math.min(lo or p, p) end; return lo end

-- Saved names (5.1): db.names and the Ledger's items, rebuilt on the first keystroke after a scan or a new log entry.
local names, namesDirty
local function nameList()
  if names and not namesDirty then return names end
  names, namesDirty = {}, false
  local seen = {}
  for id, base in pairs(QF.db.names) do
    names[#names + 1] = { id = id, name = base, low = base:lower() }
    seen[id] = true
  end
  for name, link in pairs(QF.ledger().links) do
    local id = link and tonumber(link:match("item:(%d+)"))
    if id and not seen[id] then
      local sfx = Core.suffixOf(name, nil, true)
      local base = sfx and name:sub(1, #name - #sfx - 1) or name
      names[#names + 1] = { id = id, name = base, low = base:lower() }
      seen[id] = true
    end
  end
  return names
end

-- The matches for text, 5 ms at most (the clock is the glue's); none and an " of ": again on the text before it.
local function matches(text, limit)
  local want = trim(text):lower()
  local t0 = debugprofilestop()
  local function more() return debugprofilestop() - t0 < 5 end
  local list = nameList()
  local out, total, done = Core.nameMatches(want, list, limit, more)
  local head = total == 0 and want:match("^(.+) of ")
  if head then out, total, done = Core.nameMatches(head, list, limit, more) end
  return out, total, done
end

local function readPrice()
  local v = 0
  for i, mult in ipairs({ 10000, 100, 1 }) do
    if L.boxes[i]:IsShown() then v = v + (tonumber(L.boxes[i]:GetText()) or 0) * mult end
  end
  return v > 0 and v or nil
end
local function setBoxes(c)
  if not c then
    for _, b in ipairs(L.boxes) do b:SetText("") end
    return
  end
  L.boxes[1]:SetText(tostring(math.floor(c / 10000)))
  L.boxes[2]:SetText(("%02d"):format(math.floor(c / 100) % 100))
  L.boxes[3]:SetText(("%02d"):format(c % 100))
end

local function gearOf(fx) return Core.simGroup(fx.class, fx.sub, fx.inv, fx.q) ~= nil end
-- "has suffixes" (5.4): any key of this item other than "0" (listings, answers, outcomes, scan sales)
local function hasSfx(id)
  for name in pairs(QF.itemKeys(id)) do if name ~= "0" then return true end end
  return false
end
local function ownPrice(x) local p = x.typed or x.row.min; return p and p > 0 and p or nil end

-- The model (6) ---------------------------------------------------------------------------------------------------
-- No matching saved search: the default rule, the one the tooltip and Explore use (ledger 233 as amended).
local function fallback()
  local d = QF.defaultRule()
  return { name = "Default", maxPct = d.maxPct, minProfit = d.minProfit, minEv = d.minEv, vendor = d.vendor, suffixes = {} }
end

-- The listing as a saved search would see it (6.3, phase 5's shape).
local function listingOf()
  local fx, sfx, base = P.fx, P.item.sfx, P.item.base
  return { class = fx.class, sub = fx.sub, inv = fx.inv, q = fx.q, req = fx.req, ilvl = fx.ilvl, sfx = named(sfx) and sfx or nil,
    name = sfx ~= "?" and base and (sfx == "0" and base or (base .. " " .. sfx)) or nil }
end

local function model()
  local it, x = P.item, P.item.entry
  P.reused = false
  if it.pet then
    P.c, P.fx, P.gear = QF.ctx(), {}, false
    P.f = QF.fair(it.key, nil, P.c, it.price, nil)
  else
    P.fx = x and QF.factsFor(it.id, x.row.itemKey, x.quality) or QF.factsFor(it.id)
    P.c = QF.ctx(x and x.search.sim or nil)
    P.fx.sfx = it.sfx
    P.gear = gearOf(P.fx)
    if not P.gear and it.sfx == "?" then it.sfx, P.fx.sfx = "0", "0" end -- goods have no suffix
    -- a Snipe entry's own numbers while nothing has moved since QF.showPrice: exactly the row's value
    P.reused = x and x.f and P.own and it.price == ownPrice(x) or false
    P.f = P.reused and x.f or QF.fair(tostring(it.id), it.id, P.c, it.price, P.fx)
  end
  local list = NONE
  if x then
    P.search, P.isDefault = x.search, false
  else
    list = (not it.pet and P.fx.class) and QF.searchesFor(listingOf()) or NONE
    P.search, P.isDefault = list[1] or fallback(), list[1] == nil
  end
  P.others = {}
  for i = 2, #list do P.others[#P.others + 1] = list[i].name end
  P.rule = QF.ruleOf(P.search)
  local vendor = P.fx.vendor
  -- the entry's verdict only at the price it was judged at (an Explore gap's row.min is its k-th listing, v its cheapest)
  P.v = it.price and ((P.reused and it.price == (x.vAt or x.row.min) and x.v) or QF.verdict(it.price, P.f, P.rule, P.c, vendor)) or nil
  local gf = it.price and P.f or (it.pet and QF.fairAtLow(it.key, nil, P.c) or QF.fairAtLow(tostring(it.id), it.id, P.c, P.fx))
  P.good, P.goodGate, P.goodX = QF.goodBuy(gf, P.rule, P.c, vendor)
end

-- The arming price (12.2): never above Good buy up to; with none, the typed price only while it passes.
local function armPrice()
  if P.good then return math.min(P.item.price or P.good, P.good) end
  return (P.item.price and P.v and P.v.star) and P.item.price or 0
end

-- Check listings now's ItemKey (ledger 282): a suffix picked (or none) whose id is learned: the exact key, that suffix's
-- listings only; Any suffix, or an id not learned yet: the cleared key, every suffix in one answer (sell: Sell's way).
local function askOf()
  local sfx = P.item.sfx
  return QF.searchKey(P.item.id, sfx ~= "?" and sfx or nil, P.fx.ilvl)
end
-- k's answer holds every listing of the item (Sell keeps it); no key (goods, item level not known yet): goods' words
local function every(k) return not k or QF.everyListing(k) end

-- The entry Check listings now sends, shaped as a Snipe row entry (Snipe's detail strip shows it).
local function dealOf()
  local it, fx, sfx = P.item, P.fx, P.item.sfx
  local only = sfx ~= "?" and sfx or nil
  local k, sell = askOf()
  local min = armPrice()
  return { id = it.id, key = tostring(it.id), name = fullName(), quality = fx.q, sfx = named(sfx) and sfx or nil,
    onlySfx = only, pc = true, typed = it.price, f = P.f, st = P.f.st, vendor = fx.vendor, req = fx.req, sell = sell,
    ilvl = fx.ilvl, search = P.search, row = { itemKey = k, key = Core.itemKeyString(k), min = min },
    v = min > 0 and QF.verdict(min, P.f, P.rule, P.c, fx.vendor) or nil }
end

-- The answer (12.4): Sell's record of the last item search of this item, newer than the snapshot.
local function snapNow()
  local snap = QF.db.snap[QF.house()]
  return Core.snapFresh(snap, QF.today()) and snap or nil
end
local function answer()
  local li = QF.sell and P.item.id and QF.sell.liveItem[P.item.id]
  local snap = snapNow()
  if li and (not snap or li.at > snap.t) then return li end
end
local function nameOfListing(e) return e.part == "0" and "0" or e.sfx or ("?" .. e.part) end
local function answerSfx(li) -- its suffix names, A-Z
  local set, out = {}, {}
  for _, e in ipairs(li and li.list or NONE) do set[nameOfListing(e)] = true end
  for name in pairs(set) do out[#out + 1] = name end
  table.sort(out)
  return out
end
local function cheapestIn(li, sfx) -- others' cheapest of sfx (nil: any)
  local lo
  for _, e in ipairs(li and li.list or NONE) do
    if not e.mine and (not sfx or nameOfListing(e) == sfx) then lo = math.min(lo or e.p, e.p) end
  end
  return lo
end
local function answerWords(li) return count(#li.list, "listing", "listings") .. ", " .. count(#answerSfx(li), "suffix", "suffixes") end

local function armed()
  local st, t = QF.snipe, QF.snipe.target
  return P.deal ~= nil and st.opened == P.deal and t ~= nil and GetTime() - t.t <= 120
end
-- The armed listing judged at its own price, as Snipe judges a row (QF.fair leaves that listing out of its key): its Good
-- buy up to, gate and the judge's facts (x.base). The page's own value counts the listing, so a lone cheap one would drag
-- it down to itself.
local function targetGood(t)
  local f = QF.fair(tostring(P.item.id), P.item.id, P.c, t.buyout, P.fx)
  return QF.goodBuy(f, P.rule, P.c, P.fx.vendor)
end

-- Empty states (14) -----------------------------------------------------------------------------------------------
local START_HINT = "Price check > in Snipe's detail strip or on a Ledger row opens an item here too."
local function emptyState()
  if P.notFound then
    return 'No item called "' .. cut(P.notFound, 440, 16) .. '" in your scans',
      "Names come from your full scans: an item seen in one can be checked here. Check the spelling, or Scan again.", ""
  end
  if P.item then return nil end
  local db = QF.db
  local house = QF.house()
  -- never a finished scan: no snapshot and no history (db.lastScan is set when a scan starts, and stays after one cut short)
  if not db.snap[house] and next(db.h[house] or NONE) == nil then
    return "No scan yet", "Price check works from your last full scan. Open the Auction House and press Scan (about a minute); "
      .. "then type any item it saw.", "Nothing is sent until you press Scan."
  end
  local hasNames, until_ = next(db.names) ~= nil,
    "Until then: Price check > in Snipe's detail strip or on a Ledger row opens an item here. Sends nothing."
  if not hasNames and not snapNow() then
    return "Your last scan is over 3 days old", "Press Scan (about a minute): item names are saved by each scan from now on, "
      .. "and every item it sees can be typed here.", until_
  end
  if not hasNames then
    return "Type an item from your scans", "Item names are saved by each scan from now on: Scan once more (about a minute) "
      .. "and every item it sees can be typed here.", until_
  end
  return "Is this price a good deal?", "Type an item from your scans and, if you like, the price you are looking at. Enter "
    .. "checks it from saved data and sends nothing.", START_HINT
end

-- Header and verdict (7) ------------------------------------------------------------------------------------------
local function typeName(fx)
  local s = fx.class and fx.sub and C_Item.GetItemSubClassInfo(fx.class, fx.sub)
  return s and s ~= "" and s or nil
end
-- "plate legs", "two-handed swords"
local function noun(fx)
  local ty, n = typeName(fx), ui.NOUNS[fx.inv or 0]
  if fx.class == Enum.ItemClass.Armor and n then return ((ty and (ty:lower() .. " ") or "") .. n) end
  return ty and ty:lower() or "items"
end
local function metaWords()
  local it, fx = P.item, P.fx
  if it.pet then return "Battle pet" end
  local p = {}
  p[#p + 1] = typeName(fx)
  if fx.class == Enum.ItemClass.Armor and fx.inv and fx.inv > 0 then
    local slot = C_Item.GetItemInventorySlotInfo(fx.inv)
    if slot and slot ~= "" then p[#p + 1] = slot end
  end
  if fx.req then p[#p + 1] = "Req. " .. fx.req end
  if fx.ilvl and P.gear then p[#p + 1] = "Item level " .. fx.ilvl end
  return #p > 0 and table.concat(p, " · ") or "Item level unknown"
end

local function ruleWords()
  local r = P.rule
  local tail = " rule: " .. ((r.maxPct or 0) > 0 and ("at most " .. pct(r.maxPct)) or "any %") .. ", "
    .. Core.goldText(r.minProfit or 0) .. " profit, " .. (r.minEv or "Some") .. " evidence"
  return cut(P.search.name or "Default", 386, 12, "", tail) .. tail
end

local function verdictLine()
  local v, f, it, r = P.v, P.f, P.item, P.rule
  if v and v.flip and r.vendor then
    return "Vendor flip: a vendor pays " .. ex(P.fx.vendor) .. " (" .. ui.signed(v.flipProfit) .. ")."
  end
  if not f.v then
    return it.sfx == "?" and P.gear and "No price: nothing of any suffix in 3 days" or QF.fairWhy(f)
  end
  if it.sfx == "?" and P.gear and (not it.price or v.why == "nosfx") then return "Fair value " .. m(f.v) .. " for any suffix: pick one." end
  if not it.price then
    local base = P.goodX and P.goodX.base
    if not base then return "No good buy: too little data." end
    return "Resale " .. m(base) .. (P.good and (": good buy up to " .. m(P.good) .. ".")
      or (": no good buy: " .. QF.gateWords(P.goodGate, P.goodX, r, "word") .. "."))
  end
  if v.star == "full" then return "Good buy: " .. ui.signed(v.profit) .. " at resale " .. m(v.x.base) .. "." end
  if v.why == "minev" then return "Some evidence: this rule asks for Solid." end
  if v.gate and v.why == v.gate then return "Not a deal: " .. QF.gateWords(v.gate, v.x, r, "word") .. "." end
  return QF.fairWhy(f)
end

local function header()
  local it, fx, f = P.item, P.fx, P.f
  H.meta:SetText(cut(metaWords(), 290))
  local full = fullName()
  local mine = QF.ledger().byName[full]
  local trap, why = Core.isTrap(mine and mine.item, f.st)
  H.risky:SetShown(trap)
  if trap then H.risky:set("Risky", "Risky: " .. why) end
  local good = it.price and f.v and (P.good or P.goodGate)
  H.good:SetShown(good and true or false)
  if good then
    H.good:SetText(P.good and ("Good buy up to " .. m(P.good))
      or colored("sec", "No good buy: " .. QF.gateWords(P.goodGate, P.goodX, P.rule, "word")))
  end
  H.chip:ClearAllPoints()
  if good then H.chip:SetPoint("RIGHT", H.good, "LEFT", -10, 0) else H.chip:SetPoint("TOPRIGHT", H, "TOPRIGHT", 0, 1) end
  local v = P.v
  if it.price and v and v.pct then
    H.chip:set(v.pct, v.band)
    H.chip.tipText = nil
  elseif f.v and P.good then
    H.chip:set(nil, nil, "Good buy up to " .. m(P.good))
    H.chip.tipText = "The most you can pay and still meet the rule below."
  elseif f.v then
    H.chip:set(nil, nil, "Nothing passes the rule")
    H.chip.tipText = P.goodGate and ("No price passes: " .. QF.gateWords(P.goodGate, P.goodX, P.rule, "long") .. ".")
      or "No price meets the rule below at this resale."
  else
    H.chip:set(nil)
    H.chip.tipText = QF.fairWhy(f)
  end
  -- the name: 2 lines of up to 290 px, narrower when the chip and Good buy up to reach into it
  local w = math.min(290, 736 - 48 - 12 - H.chip:GetWidth() - (good and (H.good:GetStringWidth() + 10) or 0))
  H.name:SetWidth(w)
  local shown, wasCut = cut(full, 2 * w - 70, 16)
  ui.setItem(H, shown, fx.q, it.id and C_Item.GetItemIconByID(it.id))
  H.nameTip = wasCut and full or nil
  local line = verdictLine()
  local fitLine = fits(line, 386, 14) and line or (cut(line, 386, 14))
  H.line:SetText(fitLine)
  local gate = v and v.gate and v.why == v.gate and ("\nNot a deal: " .. QF.gateWords(v.gate, v.x, P.rule, "long") .. ".") or ""
  H.lineTip = "The profit if it sells at its resale value, after the " .. pct(QF.db.opt.cut[P.c.house]) .. " cut and the 8 h deposit."
    .. gate .. (fitLine ~= line and ("\n" .. line) or "")
  H.rule:SetText(ruleWords())
end

local function ruleTip()
  if P.item.entry then return "This row's search, " .. (P.search.name or "") .. "." end
  local d = QF.defaultRule()
  local dflt = "No saved search matches: at most " .. pct(d.maxPct) .. " of resale, " .. Core.goldText(d.minProfit) .. " profit."
  if P.isDefault then return "The rule that judges it: none of your saved searches would return this item. " .. dflt end
  return "The rule that judges it: the first of your saved searches whose filters would return this item (" .. P.search.name
    .. "). Also matching: " .. (#P.others > 0 and table.concat(P.others, ", ") or "none") .. ". " .. dflt
end

-- Fair value (8) --------------------------------------------------------------------------------------------------
local function whyWords(f) return (QF.fairWhy(f):gsub("^No price: ", ""):gsub("^No price · ", "")) end
local function fairBlock()
  local f, it = P.f, P.item
  local has = f.v ~= nil
  F.pips:SetShown(has)
  F.ev:SetShown(has)
  F.none:SetShown(not has)
  local x
  if has then
    F.value:SetText(m(f.v))
    F.pips:set(EVN[f.ev])
    F.ev:SetText(f.ev .. " evidence")
    x = 10 + F.lbl:GetStringWidth() + 8 + F.value:GetStringWidth() + 8 + 28 + 6 + F.ev:GetStringWidth() + 12
    local long = QF.fairSources(f, true)
    F.src:SetText(chars(long) <= 116 and long or QF.fairSources(f))
    F.srcTip = long
    local price = it.price or f.v -- the ruler is drawn on fair value; Good buy up to has its own line (H.good)
    F.ruler:set(price, f)
    if not it.price then F.ruler.title:SetText("Fair value " .. m(price)) end
  else
    F.value:SetText("No fair value")
    x = 10 + F.lbl:GetStringWidth() + 8 + F.value:GetStringWidth() + 12
    F.src:SetText(it.sfx == "?" and P.gear and "Nothing of any suffix in 3 days" or cap(whyWords(f)))
    F.srcTip = nil
    F.ruler:Hide()
    F.none:SetText(not P.gear and "Needs a few listings at a scan: Scan again later."
      or QF.ahOpen and "Check listings now for live prices, or Scan." or "Open the Auction House and Check listings now, or Scan.")
  end
  x = math.floor(x)
  F.src:SetPoint("TOPLEFT", F, "TOPLEFT", x, -3)
  F.src:SetWidth(726 - x)
end

-- How much it moves (9) -------------------------------------------------------------------------------------------
local function dayLabel(d)
  local t = (QF.db.scanAt[P.c.house] or NONE)[d]
  if not t then return date("%b %d", d * DAY + DAY / 2) end
  if date("%Y-%m-%d", t) == date("%Y-%m-%d", QF.now()) then return date("%H:%M", t) .. " scan" end
  return date("%b %d %H:%M", t)
end

local function movesBlock()
  local f, fx, it = P.f, P.fx, P.item
  local text
  if P.gear then
    local sim = QF.similarListings(it.id, fx, P.c.simX, P.c)
    if sim.stale then
      text = "No scan in the last 3 days: Scan to see today's spread."
    elseif it.sfx == "?" then
      text = "Pick a suffix to see how its price moves."
    else
      local ps = {}
      for _, e in ipairs(sim.list) do
        if not e.mine and ((it.sfx == "0" and e.part == "0") or (it.sfx ~= "0" and e.sfx == it.sfx)) then ps[#ps + 1] = e.p end
      end
      if #ps < 2 then
        text = "Too few listings " .. of(it.sfx) .. " at your last scan to say."
      else
        local range, word = m(ps[1]) .. "-" .. m(ps[#ps]), Core.moveWord(f.p25, f.p75)
        text = word and (word .. ": similar " .. noun(fx) .. " " .. of(it.sfx) .. " list " .. range .. "; typical " .. m(f.p25) .. "-"
          .. m(f.p75) .. ".") or ("Similar " .. noun(fx) .. " " .. of(it.sfx) .. " list " .. range .. ".")
      end
    end
  else
    local ps = not it.pet and QF.snapListed(P.c.house, tostring(it.id), P.c.today)
      or (it.pet and QF.snapListed(P.c.house, it.key, P.c.today))
    if not ps then
      text = "No scan in the last 3 days: Scan to see today's spread."
    elseif #ps < 2 then
      text = "Too few listings at your last scan to say."
    else
      local range, word = m(ps[1]) .. "-" .. m(ps[#ps]), Core.moveWord(f.p25, f.p75)
      text = word and (word .. ": listed " .. range .. " at your last scan; typical " .. m(f.p25) .. "-" .. m(f.p75) .. ".")
        or ("Listed " .. range .. " at your last scan.")
    end
  end
  local bars = Core.dayBars(f.hist, P.c.today, QF.db.opt.keepDays, 2, 136)
  if #Core.decode(f.hist) == 0 then text = "No scan days of this item yet." end
  MV.text:SetText(text)
  for i, b in ipairs(MV.bars) do
    local x = bars[i]
    b:SetShown(x ~= nil)
    if x then
      b.label:SetText(dayLabel(x.d))
      local short = #(Core.moneyText(x.lo, "table") .. " - " .. Core.moneyText(x.hi, "table")) <= 17 -- 4.5's 17 characters
      b.range:SetText(short and (m(x.lo) .. " - " .. m(x.hi)) or ("from " .. m(x.lo)))
      b.bar:SetPoint("LEFT", b.track, "LEFT", x.x0, 0)
      b.bar:SetWidth(math.max(2, x.x1 - x.x0))
    end
  end
  MV.note:SetShown(#bars > 0)
  local at = QF.db.scanAt[P.c.house] or NONE
  local t1, t2 = bars[1] and at[bars[1].d], bars[2] and at[bars[2].d]
  if t1 and t2 and math.abs(t2 - t1) <= 12 * 3600 then
    MV.note:SetText("all suffixes · " .. math.max(1, math.floor(math.abs(t2 - t1) / 3600 + 0.5)) .. " h apart")
  else
    MV.note:SetText("all suffixes · " .. count(#bars, "scan day", "scan days"))
  end
  local st = f.st or NONE
  local show = (st.days or 0) >= 7 and st.trend ~= nil
  MV.trend:SetShown(show)
  if show then
    local w = Core.trendText(st.trend)
    MV.trend:SetText("Trend: " .. w .. " this week (cheapest, vs 14 days)")
    MV.trend:SetTextColor(rgb(w == "flat" and C.sec or st.trend > 0 and C.minus or C.plus))
  end
end

local function barsTip()
  local t = {}
  for _, p in ipairs(Core.decode(P.f.hist)) do
    if p.d > P.c.today - QF.db.opt.keepDays and p.min > 0 then
      local l = dayLabel(p.d)
      t[#t + 1] = l .. (l:find("scan$") and "" or (QF.db.scanAt[P.c.house] or NONE)[p.d] and " scan" or "") .. ": " .. m(p.min)
        .. " to " .. m(math.max(p.min, p.med)) .. ", " .. p.n .. " listed"
    end
  end
  return "Cheapest to middle listing at each scan day's last scan (all suffixes)", t
end

-- How fast it sells and crowding (10) -----------------------------------------------------------------------------
local function paceBlock()
  local f, it, c = P.f, P.item, P.c
  local yours, seen, capped = 0, 0, false
  if P.gear then
    for _, o in ipairs(c.outs[it.id] or NONE) do
      if o.out == "sold" and (it.sfx == "?" or (QF.sfxOfKey(o.key) or "0") == it.sfx) then yours = yours + 1 end
    end
    local list = Core.salesList(QF.db.sales[c.house][tostring(it.id)], c.today)
    capped = #list >= 10
    for _, e in ipairs(list) do
      if it.sfx == "?" or (e.g == "0" and "0" or QF.sfxName(e.g)) == it.sfx then seen = seen + 1 end
    end
  else
    yours = #(it.id and c.sales[it.id] or NONE)
    local list = Core.salesList(QF.db.sales[c.house][it.pet and it.key or tostring(it.id)], c.today)
    seen, capped = #list, #list >= 10
  end
  local oldest
  for _, p in ipairs(Core.decode(f.hist)) do if p.d > c.today - 14 then oldest = math.min(oldest or p.d, p.d) end end
  local W = math.max(1, oldest and (c.today - oldest + 1) or 1)
  local n = yours + seen
  local pace = Core.paceText(n, W)
  if pace then
    local parts = {}
    if yours > 0 then parts[#parts + 1] = yours .. " yours" end
    if seen > 0 then parts[#parts + 1] = seen .. (capped and "+" or "") .. " seen at your scans" end
    SP.pace:SetText(cap(pace) .. " (" .. count(n, "sale", "sales") .. " in " .. count(W, "day", "days") .. ": "
      .. table.concat(parts, ", ") .. ").")
  else
    SP.pace:SetText("Not seen yet: sales show after two scans a few hours apart, and your own from the mail.")
  end
  local snap = snapNow()
  local now = (P.gear and f.all or f.no) or 0
  local t = Core.crowding(f.hist, snap and Core.day(snap.t), now)
  local who = now == 0 and "none listed by others" or (now .. " listed by others")
  local words, warn
  if not t.now then
    words = "Crowding: no scan in the last 3 days."
  elseif not t.usual then
    local k = P.gear and named(it.sfx) and f.key and f.key.n or 0
    local own = (P.gear and it.sfx ~= "?") and (", " .. (k > 0 and k or "none") .. " " .. of(it.sfx)) or ""
    words = "Crowding: " .. who .. " (all suffixes" .. own .. "); usual needs 3 scan days."
  elseif t.flooded then
    words, warn = "Crowding: " .. who .. ", about " .. math.floor(t.ratio + 0.5) .. "x the usual "
      .. math.floor(t.usual + 0.5) .. ": prices may drop.", true
  elseif t.few then
    words = "Crowding: " .. who .. ", under half the usual " .. math.floor(t.usual + 0.5) .. ": little competition."
  else
    words = "Crowding: " .. who .. " (usually about " .. math.floor(t.usual + 0.5) .. ")."
  end
  SP.crowd:SetText(words)
  SP.crowd:SetTextColor(rgb(warn and C.warn or C.body))
end

-- Listed at your last scan (11) -----------------------------------------------------------------------------------
local function listedRows()
  local it, rows = P.item, {}
  if not P.gear then
    local li, ps = answer(), nil
    if li then
      ps = {}
      for _, e in ipairs(li.list) do if not e.mine then ps[#ps + 1] = e.p end end
    else
      ps = QF.snapListed(P.c.house, it.pet and it.key or tostring(it.id), P.c.today)
    end
    if ps and #ps > 0 then
      rows[1] = { name = "this item", label = "this item", n = #ps, lo = lowest(ps), t = li and li.at or snapNow().t, scan = not li }
    end
    return rows
  end
  local mineFound = false
  for name, k in pairs(QF.itemKeys(it.id, P.c)) do
    if k.prices and #k.prices > 0 then
      rows[#rows + 1] = { name = name, label = keyLabel(name), n = k.n, lo = lowest(k.prices), t = k.t, scan = k.scan }
      if name == it.sfx then mineFound = true end
    end
  end
  table.sort(rows, function(a, b)
    if (a.name == it.sfx) ~= (b.name == it.sfx) then return a.name == it.sfx end
    if a.lo ~= b.lo then return a.lo < b.lo end
    return a.name < b.name
  end)
  if not mineFound and it.sfx ~= "?" then table.insert(rows, 1, { name = it.sfx, label = keyLabel(it.sfx), none = true }) end
  return rows
end

local function rowWords(r)
  if r.none then return r.label .. ": none listed at your last scan" end
  local when = r.scan and (" at your last scan (" .. date("%H:%M", r.t) .. ")") or (", checked " .. ui.ago(QF.now() - r.t))
  return r.label .. ": " .. r.n .. " listed from " .. m(r.lo) .. when
end

local function similarRows()
  local it, fx = P.item, P.fx
  if not P.gear or it.sfx == "?" then return {} end
  local sim = QF.similarListings(it.id, fx, P.c.simX, P.c)
  local list = {}
  for _, e in ipairs(sim.list) do if not e.mine then list[#list + 1] = e end end
  local sfx = named(it.sfx) and it.sfx or nil
  local nb = Core.sellNearby({ id = it.id, part = sfx and "-" or "0", sfx = sfx, lvl = fx.req or fx.ilvl, ilvl = fx.req == nil,
    price = it.price or P.f.v or 0, simX = P.c.simX, range = P.c.simX, own = {}, sim = list, money = QF.money })
  local rows = {}
  for _, l in ipairs(nb.g3.lines) do if l.kind == "similar" then rows[#rows + 1] = l end end
  return rows
end

local function setRow(r, name, nameW, cells)
  r:Show()
  r.name:SetWidth(nameW)
  r.name:SetText(cut(name, nameW))
  for i, c in ipairs(r.cells) do c:SetText(cells[i] or "") end
end

local function listedBlock()
  local it, f = P.item, P.f
  local snap, li = snapNow(), answer()
  LS.title:SetText(li and "Listed now" or "Listed at your last scan")
  local note, warn
  if li then
    local A = answerSfx(li)
    local age = QF.now() - li.at
    local others = false
    if P.gear and #A == 1 then
      for name, k in pairs(QF.itemKeys(it.id, P.c)) do if name ~= A[1] and k.prices and #k.prices > 0 then others = true end end
    end
    if #li.list == 0 then
      note = "checked " .. (age < 60 and "just now" or ui.ago(age)) .. ": none listed"
    elseif others then
      note, warn = "the answer held only " .. keyLabel(A[1]) .. ": the other suffixes are from your last scan", true
    else
      note = "checked " .. (age < 60 and "just now" or ui.ago(age)) .. ": " .. answerWords(li)
    end
  elseif snap then
    note = date("%H:%M", snap.t) .. ", " .. ui.ago(math.max(0, QF.now() - snap.t))
  end
  LS.note:SetText(note or "")
  LS.note:SetTextColor(rgb(warn and C.warn or C.sec))
  local cols = snap or li
  for _, x in ipairs(LS.cols) do x:SetShown(cols and true or false) end
  LS.none:SetShown(not cols)
  LS.none:SetText("No scan in the last 3 days: press Scan, or Check listings now for live prices.")
  local rows = cols and listedRows() or {}
  P.lsRows = rows
  for i, r in ipairs(LS.sfxRows) do
    local x = rows[i]
    r.item, r.more = x, i == 4 and #rows > 4
    r.chip:Hide()
    if not cols or not x then
      r:SetShown(cols and i == 1 and #rows == 0 and true or false)
      if r:IsShown() then setRow(r, "None of it at your last scan.", 270, {}) end
    elseif r.more then
      setRow(r, "+" .. (#rows - 3) .. " more", 170, {})
    elseif x.none then
      setRow(r, x.label, 170, { "", "none listed" })
    else
      setRow(r, x.label, 170, { "×" .. x.n, m(x.lo) })
      r.chip:Show()
      if f.v then r.chip:set(Core.band(x.lo, f.v)) else r.chip:set(nil) end
    end
    r.name:SetTextColor(rgb(x and x.name == it.sfx and C.gold or C.white))
  end
  LS.rightHead:SetText(not P.gear and "Similar items" or it.sfx == "?" and "Similar items"
    or cut("Similar items " .. of(it.sfx) .. (f.range and (" · " .. f.range) or ""), 354))
  local sims = cols and similarRows() or {}
  P.simRows = sims
  local none = not P.gear and "Similar items: armor and weapons only." or it.sfx == "?" and "Pick a suffix to see similar items with it."
    or ('Nothing with "' .. it.sfx .. '" listed within ' .. P.c.simX .. " levels at your last scan.")
  if P.gear and it.sfx == "0" then none = "Nothing without a suffix listed within " .. P.c.simX .. " levels at your last scan." end
  LS.simNone:SetShown(cols and #sims == 0 and true or false)
  LS.simNone:SetText(none)
  for i, r in ipairs(LS.simRows) do
    local x = sims[i]
    r.item, r.more = x, i == 4 and #sims > 4
    if not (cols and x) then
      r:Hide()
    elseif r.more then
      setRow(r, "+" .. (#sims - 3) .. " more", 190, {})
    else
      local nm = QF.db.names[x.id]
      setRow(r, nm and (nm .. (named(it.sfx) and (" " .. it.sfx) or "")) or ("Item " .. x.id), 190,
        { "×" .. x.n, m(x.lo), x.med and m(x.med) or "" })
    end
  end
  -- your history (11.4)
  local led, base = QF.ledger(), it.base or ""
  local list = {}
  if it.sfx == "?" then
    for name, x in pairs(led.byName) do if name == base or name:sub(1, #base + 1) == base .. " " then list[#list + 1] = x end end
  else
    list[1] = led.byName[fullName()]
  end
  local n, sum, last, hold = 0, 0, nil, 0
  for _, x in ipairs(list) do
    for _, fl in ipairs(x.flips) do
      if not fl.farmed then
        n, sum = n + 1, sum + fl.profit
        if not last or fl.sellT > last.sellT then last = fl end
      end
    end
    hold = hold + #x.open
  end
  local h = n == 0 and "Your history: no finished flips of this item yet"
    or ("Your history: " .. count(n, "finished flip", "finished flips") .. " of it, " .. ui.signed(sum) .. " in total; last sold for "
      .. ex(last.ask or last.net) .. " (" .. date("%b %d", last.sellT) .. ")")
  h = h .. (hold > 0 and (" · you hold " .. hold) or "") .. "."
  LS.history:Show() -- from the Ledger: no scan needed (11.4)
  LS.history:SetText(fits(h, 716) and h or (cut(h, 716)))
  LS.historyTip = h
end

-- Footer (12) -----------------------------------------------------------------------------------------------------
local function statusWords()
  local st, d = QF.snipe, P.deal
  if not QF.ahOpen or P.refused == "closed" then return "Open the Auction House to check live listings." end
  if P.refused == "busy" then return "Busy: press again" end
  if P.refused == "commodity" then return "A commodity: buy it in Blizzard's Buy tab." end
  if P.refused == "loading" then return "Item info loading: press again" end
  local idle = (P.item.pet or every(askOf())) and "One search for every listing of this item (all suffixes); then Buy is ready in Snipe."
    or ("One search for its listings " .. of(P.item.sfx) .. "; then Buy is ready in Snipe.")
  if not (d and st.opened == d) then return idle end
  if st.status == "opening" then return "Checking..." end
  if st.status == "busy" then return "Busy: press again" end -- the search was dropped: nothing came back
  -- Sell keeps only an every-suffix answer (liveItem): an exact key's answer is onItem's alone
  local li, word = every(d.row.itemKey) and QF.sell and QF.sell.liveItem[d.id] or nil, of(d.onlySfx or "?")
  if armed() then
    local t, why = st.target, ""
    if t.buyout > (P.good or 0) then -- over the Good buy up to above: say what it was judged on
      local _, _, x = targetGood(t)
      why = x and x.base and (": resale " .. m(x.base) .. " without it") or ""
    end
    return "Checked: " .. (li and (answerWords(li) .. ". ") or "") .. "Buy is ready in Snipe at " .. ex(t.buyout) .. why .. "."
  end
  if st.status == "target" then -- armed, but past Snipe's 120 s freshness
    return "Checked " .. ui.ago(GetTime() - st.target.t) .. ": press again to get Buy ready."
  end
  if d.row.min == 0 then return "Checked. Nothing at a price that passes your rule." end
  if st.status == "gone" then
    local lo = cheapestIn(li, d.onlySfx)
    return "Checked: the cheapest " .. word .. " is " .. (lo and (m(lo) .. ", ") or "") .. "over " .. m(d.row.min)
      .. ", so Buy is not armed."
  end
  local A = answerSfx(li)
  if d.onlySfx and #A == 1 and A[1] ~= d.onlySfx then
    return "Checked: only " .. keyLabel(A[1]) .. " came back. Search " .. word .. " in Blizzard's Buy tab."
  end
  if st.status ~= "nolisting" and st.status ~= "othersfx" then return idle end -- the AH closed before the answer
  return "Checked: no listing " .. word .. " right now."
end

local function footer()
  if not (page and P.item) then return end
  local st, it = QF.snipe, P.item
  local waiting = P.deal ~= nil and st.itemKey ~= nil and st.opened == P.deal
  P.checkBtn:SetEnabled((QF.ahOpen and it.id and not it.pet and not waiting and P.refused ~= "commodity") and true or false)
  P.statusFs:SetText(statusWords())
  P.buyLink:SetShown((QF.ahOpen and armed()) and true or false)
end

local function checkTip()
  local it = P.item
  if not it then return nil end
  if it.pet then return "Pets can't be checked from here: search them in Blizzard's Buy tab." end
  if not QF.ahOpen then return ui.AH_ONLY end
  local head = every(askOf()) and ("One item search for every listing of " .. (it.base or "this item") .. " (all suffixes). ")
    or ("One item search for the listings of " .. fullName() .. (it.sfx == "0" and " without a suffix" or "") .. ". ")
  local min = armPrice()
  if min == 0 then return head .. "No price passes your rule, so Buy will not be ready. Sends 1 search." end
  return head .. "Buy is then ready in Snipe for the cheapest " .. of(it.sfx) .. " at or under " .. m(min) .. ". Sends 1 search."
end

-- Refresh -----------------------------------------------------------------------------------------------------------
local function refresh()
  if not page then return end
  local title, body, hint = emptyState()
  local blocks = { H, F, MV, SP, LS, P.checkBtn, P.statusFs, P.buyLink }
  E:SetShown(title ~= nil)
  for _, x in ipairs(blocks) do x:SetShown(title == nil) end
  local it = P.item
  if title then
    E.title:SetText(title)
    E.body:SetText(body)
    E.hint:SetText(hint)
    L.sfx:Hide()
    return
  end
  model()
  local q = ITEM_QUALITY_COLORS[P.fx.q]
  L.box:SetTextColor(q and q.r or 1, q and q.g or 1, q and q.b or 1)
  L.sfx:SetShown(P.gear)
  L.sfx:SetText(it.sfx == "?" and "Any suffix" or it.sfx == "0" and "No suffix" or it.sfx)
  header()
  fairBlock()
  movesBlock()
  paceBlock()
  listedBlock()
  footer()
end

local function live() if page and page:IsVisible() then refresh() end end

-- Picks and checks (5) ----------------------------------------------------------------------------------------------
local function openMenu()
  local it = P.item
  local rows = { { sfx = "?", label = "Any suffix", meta = "priced on its other suffixes" } }
  local keys, has, seen, listed = QF.itemKeys(it.id), hasSfx(it.id), {}, {}
  -- every key with listings or counted sales (the seen and sold the value counts), most sold first (docs/V043_SPEC.md 6)
  for name, k in pairs(keys) do
    if name:sub(1, 1) ~= "?" then
      local asks = {}
      for _, o in ipairs(k.outs or NONE) do if o.out == "seen" or o.out == "sold" then asks[#asks + 1] = o.ask end end
      local n = k.prices and #k.prices > 0 and k.n or 0
      if n > 0 or #asks > 0 then
        listed[#listed + 1] = { name = name, n = n, lo = lowest(k.prices), s = #asks, mid = Core.medianRaw(asks) }
      end
    end
  end
  table.sort(listed, function(a, b)
    if a.s ~= b.s then return a.s > b.s end
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  if not has then rows[#rows + 1] = { sfx = "0", label = "No suffix" } end
  for _, x in ipairs(listed) do
    seen[x.name] = true
    local meta = (x.n > 0 and (x.n .. " listed from " .. m(x.lo)) or "none listed")
      .. (x.s > 0 and (" · " .. x.s .. " sold, middle " .. m(math.floor(x.mid))) or "")
    if x.name == "0" and not has then rows[2].meta = meta
    else rows[#rows + 1] = { sfx = x.name, label = x.name == "0" and "No suffix" or x.name, meta = meta } end
  end
  local fx = P.fx or QF.factsFor(it.id)
  local t = fx.class and fx.sub and QF.db.sfx[QF.house()][fx.class .. "." .. fx.sub]
  local other = {}
  for name in pairs(t or NONE) do if not seen[name] then other[#other + 1] = name end end
  table.sort(other)
  if #other > 0 then
    local ty = typeName(fx)
    rows[#rows + 1] = { label = "Other suffixes of " .. (ty and ty:lower() or "this type") }
    for _, name in ipairs(other) do rows[#rows + 1] = { sfx = name, label = name } end
  end
  P.sm = rows
  SM.offset = 0
  SM:Show()
  SM.refresh()
end

local function pick(e, sfx)
  SG:Hide()
  SM:Hide()
  local fx = QF.factsFor(e.id)
  local auto = false
  if not sfx then
    if gearOf(fx) and hasSfx(e.id) then sfx, auto = "?", true else sfx = "0" end
  end
  P.item = { id = e.id, base = e.name, sfx = sfx, price = readPrice() }
  P.notFound, P.refused, P.own, P.deal = nil, nil, false, nil -- a new item: the last check was about another
  L.box:SetText(fullName())
  L.box:ClearFocus()
  refresh()
  if auto then openMenu() end
end

-- Enter in the Item box (5.3): a whole saved name, else a saved name plus a known suffix, else the first suggestion.
local function enter(text)
  text = trim(text or "")
  SG:Hide()
  if text == "" then
    if P.notFound then P.notFound = nil; refresh() end
    return
  end
  local list, low = nameList(), text:lower()
  local function exact(l)
    local hit
    for _, e in ipairs(list) do if e.low == l and (not hit or e.id < hit.id) then hit = e end end
    return hit
  end
  local hit = exact(low)
  if hit then return pick(hit) end
  local sfxs = {}
  for name in pairs(QF.db.sfxBonus) do sfxs[#sfxs + 1] = name end
  local base, sfx = Core.splitName(text, sfxs)
  hit = sfx and exact(base:lower())
  if hit then return pick(hit, sfx) end
  hit = (matches(text, 1))[1]
  if hit then return pick(hit) end
  P.item, P.notFound = nil, text
  refresh()
end

local function suggest(text)
  local want = trim(text)
  if #want < 2 then
    P.sg = {}
    return SG:Hide()
  end
  local out, total, done = matches(want, 8)
  local rows, keep = {}, (not done or total > 8) and 7 or 8
  for i = 1, math.min(keep, #out) do rows[i] = out[i] end
  if not done then rows[#rows + 1] = { msg = "Keep typing to narrow it" }
  elseif total > 8 then rows[#rows + 1] = { msg = "+" .. (total - 7) .. " more: keep typing" } end
  P.sg = rows
  SG.offset = 0
  SG:SetShown(#rows > 0)
  if #rows > 0 then SG.refresh() end
end

-- A suggestion's meta: "Plate legs · Req. 50 · ×3" (stored facts only; no count without a fresh snapshot).
local function sgMeta(id)
  local fx, p = QF.factsFor(id, nil, nil, true), {}
  local ty, n = typeName(fx), fx.class == Enum.ItemClass.Armor and ui.NOUNS[fx.inv or 0]
  local what = n and (ty and (ty .. " " .. n) or cap(n)) or ty
  if what then p[#p + 1] = what end
  if fx.req or fx.ilvl then p[#p + 1] = fx.req and ("Req. " .. fx.req) or ("ilvl " .. fx.ilvl) end
  local l = QF.snapListed(QF.house(), tostring(id), QF.today())
  if l then p[#p + 1] = #l > 0 and ("×" .. #l) or "not listed" end
  return table.concat(p, " · ")
end

-- QF.showPrice (13): a Snipe entry (x.row), a Ledger item ({ name, link, key, quality }) or nil; fills the box and the
-- price boxes and shows the tab. Sends nothing.
function QF.showPrice(x)
  P.notFound, P.refused = nil, nil
  if x ~= P.deal then P.deal = nil end -- Snipe's Price check > on the entry it sent keeps its check
  if x and x.row then
    local sfx = x.onlySfx or x.sfx or "?"
    local base = QF.db.names[x.id]
    if not base and x.name then base = named(sfx) and x.name:sub(-#sfx - 1) == " " .. sfx and x.name:sub(1, #x.name - #sfx - 1) or x.name end
    P.item = { id = x.id, base = base, sfx = sfx, price = ownPrice(x), entry = x }
  elseif x and x.key and x.key:match("^p:") then
    P.item = { pet = true, key = x.key, base = x.name, sfx = "0" }
  elseif x and x.key then
    local id, sfx = Core.itemIDFromKey(x.key), x.sfx or QF.sfxOfKey(x.key) or "0" -- a suffix given apart from the key
    local base = QF.db.names[id] or (named(sfx) and x.name and x.name:sub(-#sfx - 1) == " " .. sfx and x.name:sub(1, #x.name - #sfx - 1))
      or x.name
    P.item = { id = id, base = base, sfx = sfx, key = x.key }
  elseif x then
    P.item, P.notFound = nil, x.name or ""
  end
  P.own = true
  if page then
    if SG then SG:Hide(); SM:Hide() end
    L.box:SetText(P.item and fullName() or "")
    setBoxes(P.item and P.item.price)
    if page:IsVisible() then refresh() else ui.showTab("price") end -- its OnShow refreshes
  end
end

-- Builders --------------------------------------------------------------------------------------------------------
local function fs(parent, px, token, x, y, w, point)
  local f = ui.text(parent, px, token)
  if x then f:SetPoint(point or "TOPLEFT", x, y) end
  if w then f:SetWidth(w) end
  f:SetJustifyH(point and point:find("RIGHT") and "RIGHT" or "LEFT")
  return f
end
local function hover(parent, region, fn) -- a tooltip over a font string (font strings take no mouse)
  local h = CreateFrame("Frame", nil, parent)
  h:SetAllPoints(region)
  ui.tip(h, fn)
  return h
end
local function wrap(f, lines)
  f:SetWordWrap(true)
  f:SetMaxLines(lines)
  f:SetJustifyV("TOP")
  return f
end

-- The big chip (4.4): 32 tall, the band's fill, edge, glyph and a 16 px "48% · Very low"; :set(nil, nil, text) the
-- neutral look, :set(nil) No price.
local function bigChip(parent)
  local c = CreateFrame("Frame", nil, parent)
  c:SetHeight(32)
  c.bg = ui.fill(c, C.chip)
  c.edge = ui.edge(c, C.line2)
  c.glyph = c:CreateTexture(nil, "ARTWORK")
  c.label = ui.text(c, 16, "white")
  function c:set(p, band, words)
    local b = band and ui.BANDS[band]
    self.pct, self.band = p, b and band
    self.bg:SetShown(b ~= nil or words ~= nil)
    self.bg:set(b and b[1] or C.chip)
    self.edge:show(not b or b[4] ~= nil)
    self.edge:set(b and b[4] or words and C.line2 or C.dim)
    self.label:SetText(b and (p .. "% · " .. band) or words or "No price")
    self.label:SetTextColor(rgb(b and b[2] or words and C.white or C.sec))
    local gw = 0
    self.glyph:SetShown(b ~= nil)
    if b then
      if b[3] == "square" then
        self.glyph:SetColorTexture(1, 1, 1, 1)
        gw = 8
      else
        self.glyph:SetAtlas(ui.ARROW)
        self.glyph:SetDesaturated(true)
        self.glyph:SetTexCoord(unpack(b[3] == "up" and ui.ARROW_UP or ui.ARROW_DOWN))
        gw = 10
      end
      self.glyph:SetSize(gw, gw)
      self.glyph:SetVertexColor(rgb(b[2]))
      self.glyph:SetPoint("LEFT", 10, 0)
    end
    self.label:SetPoint("LEFT", gw > 0 and (16 + gw) or 10, 0)
    self:SetWidth(math.ceil(self.label:GetStringWidth()) + (gw > 0 and (gw + 26) or 20))
  end
  ui.tip(c, function(self) return self.band and (self.band .. ": " .. self.pct .. "% of resale") or self.tipText end)
  c:set(nil)
  return c
end

-- A Listed row: a Button with a 12 px name and right-aligned cells at the given right edges.
local function listRow(parent, w, nameW, rights, onClick)
  local r = CreateFrame("Button", nil, parent)
  r:SetSize(w, 20)
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.08)
  r.name = ui.line(r, FONTS[12][2], nameW)
  r.name:SetPoint("LEFT", 0, 0)
  r.cells = {}
  for i, x in ipairs(rights) do
    r.cells[i] = ui.line(r, FONTS[12][2], nil, "RIGHT")
    r.cells[i]:SetPoint("RIGHT", r, "LEFT", x, 0)
  end
  ui.itemClick(r, onClick, function(self) -- Shift: the row's item (a Similar row's own, a Listed row's is the item checked)
    local x = not self.more and P.item and self.item -- none on a "+N more" row
    local id = x and (x.id or P.item.id)
    -- and its suffix (289): a Similar row's is the one checked, a gear Listed row's its own; "?..." (unnamed): any
    local sfx = x and (x.id and P.item.sfx or P.gear and x.name or "0")
    return id and { id = id, sfx = sfx:sub(1, 1) == "?" and "?" or sfx }
  end, onClick) -- right-click: as a left one, both already fill Price check
  return r
end

local function pickSfx(sfx)
  if not P.item then return end
  P.item.sfx, P.item.entry, P.item.price = sfx, nil, readPrice()
  P.refused, P.own, P.deal = nil, false, nil
  SM:Hide()
  L.box:SetText(fullName())
  refresh()
end

function ui.buildPrice(p)
  page = p
  p.P = P
  p.lookup = L

  -- the lookup row (y 72-100)
  L.itemLbl = fs(p, 12, "gold")
  L.itemLbl:SetText("Item")
  L.itemLbl:SetPoint("LEFT", p, "TOPLEFT", 12, -86)
  L.box = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  L.box:SetAutoFocus(false)
  L.box:SetSize(300, 28)
  L.box:SetPoint("TOPLEFT", 48, -72)
  L.box:SetFontObject(FONTS[14][2])
  L.box:SetScript("OnTextChanged", function(self, user) if user then suggest(self:GetText()) end end)
  L.box:SetScript("OnEnterPressed", function(self) enter(self:GetText()) end)
  L.box:SetScript("OnEscapePressed", function(self) SG:Hide(); self:ClearFocus() end)
  L.box:SetScript("OnTabPressed", function() SG:Hide(); L.boxes[1]:SetFocus() end)
  L.box:SetScript("OnEditFocusLost", function() if not SG:IsMouseOver() then SG:Hide() end end)
  ui.tip(L.box, function() return "Type any item seen in your scans. Enter checks it from saved data. Sends nothing." end)

  L.sfx = ui.btn(p, "quiet", 168, 28, "Any suffix", function() if SM:IsShown() then SM:Hide() elseif P.item then openMenu() end end)
  L.sfx:SetPoint("TOPLEFT", 356, -72)
  L.arrow = L.sfx:CreateTexture(nil, "OVERLAY")
  L.arrow:SetAtlas(ui.ARROW)
  L.arrow:SetDesaturated(true)
  L.arrow:SetTexCoord(unpack(ui.ARROW_DOWN))
  L.arrow:SetSize(10, 8)
  L.arrow:SetPoint("RIGHT", -8, 0)
  ui.tip(L.sfx, function() return "Pick the suffix you want to judge: fair value is priced on that suffix first. Sends nothing." end)

  L.priceLbl = fs(p, 12, "gold")
  L.priceLbl:SetText("Price")
  L.priceLbl:SetPoint("LEFT", p, "TOPLEFT", 534, -86)
  local copper = C_AuctionHouse.SupportsCopperValues()
  L.boxes = {}
  for i, c in ipairs({ { 572, 44, 4 }, { 634, 30, 2 }, { 682, 30, 2 } }) do
    local b = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
    b:SetAutoFocus(false)
    b:SetNumeric(true)
    b:SetMaxLetters(c[3])
    b:SetSize(c[2], 28)
    b:SetFontObject(FONTS[14][2])
    b:SetJustifyH("RIGHT")
    b:SetPoint("TOPLEFT", c[1], -72)
    b:SetScript("OnEnterPressed", function()
      for _, x in ipairs(L.boxes) do x:ClearFocus() end
      if not P.item then return end
      P.item.price, P.refused = readPrice(), nil
      refresh()
    end)
    b:SetScript("OnTabPressed", function()
      local n = copper and 3 or 2
      if IsShiftKeyDown() then
        if i == 1 then L.box:SetFocus() else L.boxes[i - 1]:SetFocus() end
      else
        L.boxes[i % n + 1]:SetFocus()
      end
    end)
    b:SetScript("OnEscapePressed", b.ClearFocus)
    ui.tip(b, function() return "Optional: the price you are looking at. Enter checks it. Sends nothing." end)
    local coin = p:CreateTexture(nil, "ARTWORK")
    coin:SetAtlas(COINS[i])
    coin:SetSize(10, 10)
    coin:SetPoint("LEFT", b, "RIGHT", 2, 0)
    if i == 3 and not copper then b:Hide(); coin:Hide() end
    L.boxes[i] = b
  end

  -- the suggestions and the suffix menu: popups over the page
  SG = ui.makeTable(p, { cols = { {}, { nil, 190 } }, rows = 8, h = 24, nameFont = FONTS[14][2], cellFont = { FONTS[12][2], "sec" },
    items = function() return P.sg end, fill = function(r, e)
      if e.msg then
        r.name:SetText(colored(C.sec, e.msg))
        r.cells[2]:SetText("")
        return
      end
      local q = ITEM_QUALITY_COLORS[QF.factsFor(e.id, nil, nil, true).q]
      r.name:SetText((q and q.hex or "|cffffffff") .. cut(e.name, 250, 14) .. "|r")
      r.cells[2]:SetText(sgMeta(e.id))
    end, click = function(e) if not e.msg then pick(e) end end })
  SG:SetFrameStrata("DIALOG")
  SG:SetWidth(460)
  SG:SetPoint("TOPLEFT", L.box, "BOTTOMLEFT", -6, -2)
  SG:Hide()
  p.suggest = SG
  -- two-line rows: the suffix, then its listed and sold meta (docs/V043_SPEC.md 6)
  SM = ui.makeTable(p, { two = true, cols = { {} }, rows = 10, h = 32, metaFont = { FONTS[12][2], "sec" },
    items = function() return P.sm end, fill = function(r, e)
      r.name:SetText(e.sfx and e.label or colored(C.gold, e.label))
      r.meta:SetText(e.meta or "")
      r.tags:SetText("")
    end, click = function(e) if e.sfx then pickSfx(e.sfx) end end })
  SM:SetFrameStrata("DIALOG")
  SM:SetWidth(360)
  SM:SetPoint("TOPLEFT", L.sfx, "BOTTOMLEFT", 0, -2)
  SM:Hide()
  p.sfxMenu = SM

  -- item header and verdict (y 112-176)
  H = CreateFrame("Frame", nil, p)
  H:SetPoint("TOPLEFT", 12, -112)
  H:SetSize(736, 64)
  H.icon = H:CreateTexture(nil, "ARTWORK")
  H.icon:SetSize(40, 40)
  H.icon:SetPoint("TOPLEFT", 0, 0)
  H.border = H:CreateTexture(nil, "OVERLAY")
  H.border:SetTexture("Interface\\Common\\WhiteIconFrame")
  H.border:SetAllPoints(H.icon)
  H.name = wrap(fs(H, 16, "white", 48, 0, 290), 2)
  hover(H, H.name, function() return H.nameTip end)
  H.meta = fs(H, 12, "sec", nil, nil, 290)
  H.meta:SetPoint("TOPLEFT", H.name, "BOTTOMLEFT", 0, -4)
  H.risky = ui.badge(H, "risky", 18)
  H.risky:SetPoint("TOPLEFT", 0, -44)
  H.good = fs(H, 14, "white", 0, -8, nil, "TOPRIGHT")
  H.chip = bigChip(H)
  H.line = ui.line(H, FONTS[14][2], 386, "RIGHT")
  H.line:SetPoint("TOPRIGHT", 0, -34)
  hover(H, H.line, function() return H.lineTip end)
  H.rule = ui.line(H, FONTS[12][2], 386, "RIGHT")
  H.rule:SetTextColor(rgb(C.sec))
  H.rule:SetPoint("TOPRIGHT", 0, -50)
  hover(H, H.rule, function() return P.search and ruleTip() end)
  p.head = H

  -- fair value (y 180-290)
  F = ui.inset(p)
  F:SetPoint("TOPLEFT", 12, -180)
  F:SetSize(736, 110)
  F.lbl = fs(F, 14, "gold", 10, -10)
  F.lbl:SetText("Fair value")
  hover(F, F.lbl, function()
    return "Fair value: what this item usually sells for, from your scans, your own sales and what is listed now; your suffix first."
  end)
  F.value = fs(F, 20, "white")
  F.value:SetPoint("LEFT", F.lbl, "RIGHT", 8, 0)
  F.pips = ui.pips(F)
  F.pips:SetPoint("LEFT", F.value, "RIGHT", 8, 0)
  F.ev = fs(F, 12, "sec")
  F.ev:SetPoint("LEFT", F.pips, "RIGHT", 6, 0)
  F.src = wrap(fs(F, 12, "sec", 300, -3, 400), 2)
  hover(F, F.src, function() return F.srcTip end)
  F.ruler = ui.ruler(F, 700)
  F.ruler:SetPoint("TOPLEFT", 18, -34)
  F.none = fs(F, 12, "sec", 10, -40, 716)
  p.fair = F

  -- how much it moves (y 294-392)
  MV = ui.inset(p)
  MV:SetPoint("TOPLEFT", 12, -294)
  MV:SetSize(362, 98)
  MV.title = fs(MV, 14, "gold", 10, -6)
  MV.title:SetText("How much it moves")
  MV.note = fs(MV, 12, "sec", -10, -8, nil, "TOPRIGHT")
  hover(MV, MV.note, function()
    return "The bars and the trend are every suffix of this item: its price history is kept per item. The sentence above them is your suffix only."
  end)
  MV.text = wrap(fs(MV, 12, "body", 10, -24, 342), 2)
  hover(MV, MV.text, function() return "Typical: the middle half of your suffix's values: one usual price per similar item, and this item's own listings." end)
  MV.bars = {}
  for i = 1, 2 do
    local b = CreateFrame("Frame", nil, MV)
    b:SetPoint("TOPLEFT", 10, -54 - (i - 1) * 14)
    b:SetSize(342, 12)
    b.label = fs(b, 12, "sec", 0, 0, 84)
    b.track = b:CreateTexture(nil, "ARTWORK")
    b.track:SetSize(136, 6)
    b.track:SetPoint("LEFT", 88, 0)
    b.track:SetColorTexture(rgb(C.chip))
    b.bar = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.bar:SetHeight(6)
    b.bar:SetColorTexture(rgb(C.body))
    b.range = fs(b, 12, "white", 0, 0, 116, "TOPRIGHT")
    ui.tip(b, barsTip)
    MV.bars[i] = b
  end
  MV.trend = fs(MV, 12, "body", 10, -82, 342)
  hover(MV, MV.trend, function() return "The cheapest listing per scan day: this week's middle value against the last 14 days'. All suffixes." end)
  p.moves = MV

  -- how fast it sells (y 294-392)
  SP = ui.inset(p)
  SP:SetPoint("TOPLEFT", 386, -294)
  SP:SetSize(362, 98)
  SP.title = fs(SP, 14, "gold", 10, -6)
  SP.title:SetText("How fast it sells")
  SP.pace = wrap(fs(SP, 12, "body", 10, -24, 342), 2)
  hover(SP, SP.pace, function()
    return "QuickFlips sees a sale when a listing is gone between two of your scans a few hours apart, and books your own from "
      .. "the mail, so the real number is higher. 14 days, this suffix."
  end)
  SP.crowd = wrap(fs(SP, 12, "body", 10, -56, 342), 2)
  hover(SP, SP.crowd, function()
    return "Other sellers' listings at your last scan, all suffixes, against the average of your earlier scan days (it needs 3)."
  end)
  p.sells = SP

  -- listed at your last scan (y 396-556)
  LS = ui.inset(p)
  LS:SetPoint("TOPLEFT", 12, -396)
  LS:SetSize(736, 160)
  LS.title = fs(LS, 14, "gold", 10, -6)
  LS.note = fs(LS, 12, "sec")
  LS.note:SetPoint("LEFT", LS.title, "RIGHT", 10, 0)
  LS.note:SetPoint("RIGHT", LS, "TOPRIGHT", -10, -13)
  LS.cols = {}
  local function col(text, x, y, point, w)
    local f = fs(LS, 12, point and "sec" or "gold", x, y, w, point)
    f:SetText(text)
    LS.cols[#LS.cols + 1] = f
    return f
  end
  LS.leftHead = col("This item", 10, -26)
  LS.rightHead = col("", 372, -26, nil, 354)
  col("listed", 214 - 736, -40, "TOPRIGHT")
  col("cheapest", 286 - 736, -40, "TOPRIGHT")
  local pf = fs(LS, 12, "sec")
  pf:SetText("% of fair")
  pf:SetPoint("TOP", LS, "TOPLEFT", 322, -40)
  LS.cols[#LS.cols + 1] = pf
  col("listed", 594 - 736, -40, "TOPRIGHT")
  col("cheapest", 660 - 736, -40, "TOPRIGHT")
  col("typical", 726 - 736, -40, "TOPRIGHT")
  LS.sfxRows, LS.simRows = {}, {}
  for i = 1, 4 do
    local y = -54 - (i - 1) * 20
    local r = listRow(LS, 344, 170, { 204, 276 }, function(self)
      local x = self.item
      if not x or (self.index == 4 and #P.lsRows > 4) or not P.gear or x.name:sub(1, 1) == "?" then return end
      pickSfx(x.name)
    end)
    r.index = i
    r:SetPoint("TOPLEFT", 10, y)
    r.chip = ui.vchip(r)
    r.chip:SetPoint("LEFT", 280, 0)
    ui.tip(r, function(self)
      if self.index == 4 and #P.lsRows > 4 then
        local t = {}
        for k = 4, #P.lsRows do t[#t + 1] = rowWords(P.lsRows[k]) end
        return "Every row", t
      end
      return self.item and rowWords(self.item)
    end)
    LS.sfxRows[i] = r
    local s = listRow(LS, 354, 190, { 222, 288, 354 }, function(self)
      local x = self.item
      if not x or (self.index == 4 and #P.simRows > 4) then return end
      local nm = QF.db.names[x.id]
      pick({ id = x.id, name = nm }, P.item.sfx)
    end)
    s.index = i
    s:SetPoint("TOPLEFT", 372, y)
    ui.tip(s, function(self)
      local x = self.item
      if not x then return nil end
      if self.index == 4 and #P.simRows > 4 then return "+" .. (#P.simRows - 3) .. " more similar items" end
      local nm = QF.db.names[x.id]
      local name = (nm or ("Item " .. x.id)) .. (named(P.item.sfx) and (" " .. P.item.sfx) or "")
      return name .. ": " .. x.n .. " listed from " .. m(x.lo) .. (P.f.v and (" · of this item's fair value: "
        .. Core.band(x.lo, P.f.v) .. "%") or "")
    end)
    LS.simRows[i] = s
  end
  LS.history = ui.line(LS, FONTS[12][2], 716)
  LS.history:SetTextColor(rgb(C.sec))
  LS.history:SetPoint("TOPLEFT", 10, -140)
  hover(LS, LS.history, function() return LS.historyTip end)
  LS.none = fs(LS, 12, "sec", 10, -26, 716)
  LS.simNone = wrap(fs(LS, 12, "sec", 372, -56, 354), 3)
  p.listed = LS

  -- footer (y 562-606)
  P.checkBtn = ui.btn(p, "primary", 240, 44, "Check listings now", function()
    -- a commodity answers with COMMODITY_SEARCH_RESULTS_UPDATED, never ITEM_SEARCH: it would wait on "Checking..." for good
    local info = C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(P.item.id))
    if info and info.isCommodity then P.refused = "commodity"; return live() end
    if not askOf() then P.refused = "loading"; return live() end -- no key to ask yet: sends nothing
    local d = dealOf()
    P.deal, P.refused = d, nil
    QF.openDeal(d) -- Sniper.lua: refuses while the AH is closed or the throttle is not ready; else 1 SendSearchQuery
    if QF.snipe.status == "opening" then P.sentAt = GetTime() else P.refused = QF.snipe.status end
    live()
  end)
  P.checkBtn:SetPoint("TOPLEFT", 12, -562)
  ui.tip(P.checkBtn, checkTip)
  p.check = P.checkBtn
  P.statusFs = wrap(fs(p, 12, "sec", 264, -568, 330), 2)
  p.status = P.statusFs
  P.buyLink = ui.btn(p, "link", nil, 16, "Buy it in Snipe >", function() ui.showTab("snipe") end)
  P.buyLink:SetPoint("TOPRIGHT", -12, -576)
  ui.tip(P.buyLink, function() return "Opens Snipe with Buy ready for this listing. Sends nothing; Buy is 1 purchase." end)
  p.buyLink = P.buyLink

  -- the empty state (y 112-556)
  E = ui.inset(p)
  E:SetPoint("TOPLEFT", 12, -112)
  E:SetSize(736, 444)
  E.title = fs(E, 16, "gold", 20, -20, 696)
  E.body = wrap(fs(E, 14, "body", 20, -48, 696), 3)
  E.hint = wrap(fs(E, 12, "sec", 20, -104, 696), 2)
  p.empty = E

  p:SetScript("OnShow", refresh)
  QF.sell.onLive(function(itemKey)
    if P.item and itemKey and itemKey.itemID == P.item.id then
      P.own = false
      -- Snipe armed on the data before this answer: with the answer's, Buy stays only at or under the listing's Good buy up to
      local st = QF.snipe
      if armed() then
        model()
        local good = targetGood(st.target)
        if not (good and st.target.buyout <= good) then
          P.deal.row.min, st.target, st.status = good or 0, nil, "gone"
          QF.fire(QF.onTarget)
        end
      end
      live()
    end
  end)
end

QF.onTarget[#QF.onTarget + 1] = live -- a plain list (Sniper.lua): after onItem armed Buy or not
QF.onScanDone(function()
  namesDirty, P.own = true, false
  live()
end)
QF.onLog(function()
  namesDirty = true
  live()
end)
QF.onAH(live)
ui.onTick[#ui.onTick + 1] = function() if page and page:IsVisible() then footer() end end
