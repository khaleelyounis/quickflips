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
local L, H, F, MV, SP, LS, E, FX = {}, nil, nil, nil, nil, nil, nil, nil
local SG, SM

local function m(c) return QF.money(c, "table") end
local function ex(c) return QF.money(c, "exact") end
local function colored(token, s) return "|cff" .. (C[token] or token) .. s .. "|r" end
local function pct(x) return math.floor(x * 100 + 0.5) .. "%" end
local function trim(s) return (s:match("^%s*(.-)%s*$")) end
local function count(n, one, many) return n .. " " .. (n == 1 and one or many) end
local function cap(s) return (s:gsub("^%l", string.upper)) end
local function whyWords(f) return (QF.fairWhy(f):gsub("^No price: ", ""):gsub("^No price · ", "")) end
-- docs/V043_SPEC.md 0: "of the Tiger" -> "Tiger"; a sale day as "Dec 03"
local function bare(sfx) return (sfx:gsub("^of ", ""):gsub("^the ", "")) end
local function dayOf(d) return date("%b %d", d * DAY + DAY / 2) end
-- a layer's share of the estimate (3, 7): "17% of the estimate", "under 1% of the estimate", "not in the estimate"
local function ofEstimate(s)
  if not s or s <= 0 then return "not in the estimate" end
  return (s < 0.005 and "under 1%" or pct(s)) .. " of the estimate"
end

-- Widths (4.5): UI.lua's estimate, 6.6 px a character at 12 px, scaled by size; an icon counts 2. Names are cut here,
-- with "...", so a font string never truncates; money and numbers never are.
local function chars(s)
  s = s:gsub("|A.-|a", "~~"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local _, n = s:gsub("[^\128-\191]", "")
  return n
end
local function fits(s, w, px) return chars(s) * 0.55 * (px or 12) <= w end
-- each whole price in s ("2g 32s 99c", or with coin icons): its first and last byte
local function priceSpans(s)
  s = s:gsub("|A[^|]*|a", function(c) return ("g"):rep(#c) end)
  local t = {}
  for a, b in s:gmatch("()%d+[gsc]+()") do
    local l = t[#t]
    if l and a == l[2] + 2 and s:sub(a - 1, a - 1) == " " then l[2] = b - 1 else t[#t + 1] = { a, b - 1 } end
  end
  return t
end
local function cut(name, w, px, head, tail)
  head, tail = head or "", tail or ""
  if fits(head .. name .. tail, w, px) then return name, false end
  local ps = priceSpans(name)
  while #name > 1 and not fits(head .. name .. "..." .. tail, w, px) do
    name = name:gsub("[%z\1-\127\194-\244][\128-\191]*$", "")
    for _, p in ipairs(ps) do if #name >= p[1] and #name < p[2] then name = name:sub(1, p[1] - 1) end end -- a price is never cut
  end
  return name .. "...", true
end

-- Hovers (docs/V043_SPEC.md 17): a { title, lines } pair as ui.tip takes it (a table title or line is a label and its
-- value); a double line keeps to 46 characters, a title pair to 40, a name in it cut with cutTo.
local function pairOf(t) if t then return t[1], t[2] end end
local function cutTo(name, n, rest) return (cut(name, n * 6.6 + 0.1, 12, "", rest or "")) end
local function used(l, v) return { l = l, r = m(v) .. "  used", lc = "plus", rc = "plus" } end
-- the explanation last: grey, after a blank line when the hover has a gold header
local function noted(lines, text)
  for _, l in ipairs(lines) do if type(l) == "table" and l.h then lines[#lines + 1] = { gap = true }; break end end
  lines[#lines + 1] = { note = text }
  return lines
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
  P.good, P.goodGate, P.goodX, P.alone = QF.goodBuy(gf, P.rule, P.c, vendor)
  -- docs/V043_SPEC.md 0: one named gear suffix gets the one-suffix page; gf is the judge's f (no price: QF.fairAtLow)
  P.one, P.gf = P.gear and named(it.sfx), gf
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

local ALL = { flooded = true, growing = true, sliding = true, known = true } -- measured over all suffixes (V043 G)
-- the Blocked line's reason with its scope (docs/V043_SPEC.md 4); the price math alone says it too (16)
local function blockedWords(g, x, r)
  if g == "listed" then return QF.gateWords(g, x, r, "long") end
  local all = (ALL[g] and not (g == "known" and x.fresh == false)) and " (all suffixes)" or ""
  return QF.gateWords(g, x, r, "word") .. all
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
  if not it.price and P.one then -- the reason only, with its scope (docs/V043_SPEC.md 4); the chip gives the answer
    local x, g = P.goodX, P.goodGate
    if not (x and x.base) then return "No good buy: too little data." end
    if P.good then return "Passes every check at resale " .. m(x.base) .. "." end
    return "Blocked: " .. blockedWords(g, x, r) .. "."
  end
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
  local trap, _, all = Core.isTrap(mine and mine.item, f.st)
  H.risky:SetShown(trap)
  H.riskyTip = nil
  if trap then -- its hover: isTrap's numbers; the sell-through reason is db.h's, every suffix (docs/V043_SPEC.md 9, 17.5)
    H.risky:set("Risky")
    local item, st = mine and mine.item, f.st
    H.riskyTip = { "Risky", all and { { l = "Listings sold", r = pct(st.str) }, { l = "Scans", r = tostring(st.obs) } }
      or { { l = "Flips that lost money", r = (item.n - (item.wins or 0)) .. " of " .. item.n } } }
    if P.one and all then table.insert(H.riskyTip[2], { l = "Measured over", r = "all suffixes" }) end
  end
  local good = it.price and f.v and (P.good or P.goodGate)
  H.good:SetShown(good and true or false)
  if good then
    H.good:SetText(P.good and ("Good buy up to " .. m(P.good))
      or colored("sec", "No good buy: " .. QF.gateWords(P.goodGate, P.goodX, P.rule, "word")))
  end
  H.chip:ClearAllPoints()
  if good then H.chip:SetPoint("RIGHT", H.good, "LEFT", -10, 0) else H.chip:SetPoint("TOPRIGHT", H, "TOPRIGHT", 0, 1) end
  local v = P.v
  local goodTip = P.good and { { l = "Good buy up to", r = m(P.good) }, { { note = "The most you can pay and still meet the rule below." } } }
  H.chipTip = nil -- a band's tip is the chip's own (bigChip)
  if it.price and v and v.pct then
    H.chip:set(v.pct, v.band)
  elseif f.v and P.good then
    H.chip:set(nil, nil, "Good buy up to " .. m(P.good))
    H.chipTip = goodTip
  elseif f.v then
    local words = (P.one and not it.price) and "No good buy" or "Nothing passes the rule"
    H.chip:set(nil, nil, words)
    H.chipTip = { words, P.goodGate and { cap(QF.gateWords(P.goodGate, P.goodX, P.rule, "long", "table")) }
      or { { note = "No price meets the rule below at this resale." } } }
  else
    H.chip:set(nil)
    H.chipTip = { "No price", { cap(whyWords(f)) } }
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
  local whole = fitLine ~= line and line or nil -- a cut line's whole text: after the other lines, before the note
  -- its hover (docs/V043_SPEC.md 17.5): the profit, the cut and the deposit, a gate's reason
  local profit, lines = v and v.profit, { { l = "Cut", r = pct(QF.db.opt.cut[P.c.house]) }, { l = "Deposit", r = "8 h listing" } }
  if v and v.gate and v.why == v.gate then
    lines[#lines + 1] = { h = "Not a deal" }
    lines[#lines + 1] = cap(QF.gateWords(v.gate, v.x, P.rule, "long", "table"))
  end
  lines[#lines + 1] = whole
  -- a price typed but no profit (Any suffix, no resale): not "needs a price"
  H.lineTip = { { l = "Profit", r = profit and ui.signed(profit) or (it.price and "no resale value" or "needs a price"),
    rc = not profit and "sec" or nil },
    noted(lines, "If it sells at its resale value, after the cut and the deposit.") }
  if P.one and not it.price then -- no profit sentence with no price (docs/V043_SPEC.md 4)
    local g, x, tip = P.goodGate, P.goodX, nil
    if P.good then
      tip = { goodTip[1], { whole or goodTip[2][1], whole and goodTip[2][1] } }
    elseif g then
      local longs = {}
      if g ~= "profit" and g ~= "vendor" then -- the price-free gates: every other one that fails too, in stealGate's order
        for _, o in ipairs(Core.stealGate(x, true)) do if o ~= g then longs[#longs + 1] = cap(QF.gateWords(o, x, P.rule, "long", "table")) end end
      end
      tip = { { l = "Blocked", r = count(1 + #longs, "check", "checks") }, { cap(QF.gateWords(g, x, P.rule, "long", "table")) } }
      if #longs > 0 then
        table.insert(tip[2], { h = "Also failing" })
        for _, l in ipairs(longs) do table.insert(tip[2], l) end
      end
      if whole then table.insert(tip[2], whole) end
    elseif whole then
      tip = { whole }
    end
    H.lineTip = tip
  end
  H.rule:SetText(ruleWords())
end

-- The rule's hover (docs/V043_SPEC.md 17.5): its name, the default rule's numbers, the other saved searches that match.
local function ruleTip()
  local title = { l = "Rule", r = cutTo(P.search.name or "Default", 40, "Rule") }
  if P.item.entry then return title, { { note = "This row's search." } } end
  local d = QF.defaultRule()
  local at, min = pct(d.maxPct) .. " of resale", Core.goldText(d.minProfit)
  if P.isDefault then
    return title, { { l = "At most", r = at }, { l = "Min profit", r = min }, { note = "None of your saved searches would return this item." } }
  end
  local lines = #P.others > 0 and { { h = "Also matching" }, table.concat(P.others, ", ") } or { { l = "Also matching", r = "none" } }
  lines[#lines + 1] = { l = "Default at most", r = at }
  lines[#lines + 1] = { l = "Default min profit", r = min }
  return title, noted(lines, "The first of your saved searches whose filters would return this item judges it.")
end

-- Fair value (8) --------------------------------------------------------------------------------------------------
local FAIR_NOTE = "What this item usually sells for, from your scans, your own sales and what is listed now; your suffix first."
local function noneWords()
  return not P.gear and "Needs a few listings at a scan: Scan again later."
    or QF.ahOpen and "Check listings now for live prices, or Scan." or "Open the Auction House and Check listings now, or Scan."
end

-- Resale headline (docs/V043_SPEC.md 1): what set it, the first that holds; true: borrowed (case 5, the value grey)
local function fromWords()
  local x, gf, it = P.goodX, P.gf, P.item
  local S, t = bare(it.sfx), gf.rIn
  if x.V and x.r and x.V < x.r then
    return "last " .. S .. " sale" .. (x.newestSim and " on a similar item" or "") .. " (" .. dayOf(x.newestDay) .. ")"
  end
  if gf.rTerm == "sales" then return "from " .. t.ns .. " " .. S .. " sales" end
  if gf.rTerm == "next" then return "next " .. S .. " listed at " .. m(t.next) .. (t.mine == t.next and " (yours)" or "") end
  local s2 = gf.s2 or 0
  if s2 >= 0.995 then return "estimate from this item " .. it.sfx end
  if s2 >= 0.005 then return "estimate: " .. pct(s2) .. " this item " .. it.sfx .. ", the rest borrowed" end
  local k = gf.key -- listed, but only the cheapest copy's price is known (a browse row's answer)
  if k and k.prices and (k.n or 0) > #k.prices then return "estimate: borrowed, the other copies' prices are not known", true end
  return "estimate: borrowed, no " .. S .. " data on this item", true
end

-- The layers behind a value as hover rows (docs/V043_SPEC.md 17.5), appended to t. Gear: the layers, largest share first
-- (a tie: f.layer, then item, similar, other), what the main one adds, then the key's outcomes (QF.keyFacts); other
-- goods: their counts.
local LAYER = { item = 1, similar = 2, other = 3 }
local function fairRows(f, t)
  if not f.gear then
    if f.wm > 0 then t[#t + 1] = { l = "Similar items" .. (f.range and (" (" .. f.range .. ")") or ""), r = tostring(f.nm) } end
    if f.wo > 0 then t[#t + 1] = { l = "Listed at your last scan", r = tostring(f.no) } end
    if f.ws > 0 then t[#t + 1] = { l = "Sales seen", r = tostring(f.ns) } end
    if f.vary then t[#t + 1] = { l = "Prices", r = "vary a lot" } end
    return t
  end
  if not f.layer then t[#t + 1] = cap(whyWords(f)); return t end
  local share, order = { item = f.s2 or 0, similar = f.s1 or 0, other = f.s0 or 0 }, { "item", "similar", "other" }
  table.sort(order, function(a, b)
    if share[a] ~= share[b] then return share[a] > share[b] end
    if (a == f.layer) ~= (b == f.layer) then return a == f.layer end
    return LAYER[a] < LAYER[b]
  end)
  for _, layer in ipairs(order) do
    if layer == f.layer or math.floor(share[layer] * 100 + 0.5) >= 1 then
      t[#t + 1] = { l = layer == "item" and "This item" or layer == "other" and "Other suffixes"
        or ("Similar items (" .. f.nsim .. (f.simRange and (", " .. f.simRange) or "") .. ")"), r = pct(share[layer]) }
    end
  end
  if f.layer == "similar" and f.mid then t[#t + 1] = { l = "Similar items' middle", r = m(f.mid) } end
  if f.layer == "other" then
    t[#t + 1] = { l = "Scaled to", r = f.name == "?" and "unknown suffix" or f.name == "0" and "no suffix" or bare(f.name) }
    if f.factor and pct(f.factor) ~= "100%" then
      t[#t + 1] = { l = (f.name == "0" and "No suffix" or cap(bare(f.name))) .. " lists at", r = pct(f.factor) .. " of others" }
    end
  end
  local k = QF.keyFacts(f)
  if k.ns > 0 then t[#t + 1] = { l = k.ns == 1 and "You sold 1 here" or ("You sold " .. k.ns .. " here, lowest"), r = m(k.lo) } end
  if k.nv > 0 then t[#t + 1] = { l = k.nv == 1 and "Others sold 1 here" or ("Others sold " .. k.nv .. " here, lowest"), r = m(k.lv) } end
  if k.ne > 0 then
    t[#t + 1] = { l = k.ne == 1 and "Kept under your unsold post" or ("Kept under your " .. k.ne .. " unsold posts"), r = m(k.ex[1].ask) }
  end
  return t
end

-- Its hover (docs/V043_SPEC.md 17.5): the candidates low to high, the one that set it green ("used") and first, the
-- sales that may not set it grey after them; Fair value; the estimate's layers (gf's).
local TERM = { newest = 1, fair = 2, sales = 3, next = 4 } -- a tie's order after the used one
local function resaleTip(base, borrowed)
  local x, gf, f = P.goodX, P.gf, P.f
  local t, cands, lines, rest = gf.rIn, {}, { { h = "Lowest of these" } }, nil
  local use = (x.V and x.r and x.V < x.r) and "newest" or gf.rTerm
  local function add(term, l, v) cands[#cands + 1] = { term = term, l = l, v = v } end
  add("fair", "Estimate", t.fair)
  if t.ns then
    local sim, n = t.salesFrom == "similar", t.ns
    if t.salesFrom == "item" and n >= 3 then
      add("sales", "Sales here, middle (" .. n .. ")", math.floor(t.sale))
    elseif not (n == 1 and not sim and use == "newest" and not x.newestSim and math.floor(t.sale) == x.newest) then -- not the used sale again
      rest = { l = sim and (n == 1 and "Similar sale (1, not here)" or ("Similar sales, middle (" .. n .. ", not here)"))
        or (n == 1 and "Sale here (1, needs 3)" or ("Sales here, middle (" .. n .. ", needs 3)")), r = m(math.floor(t.sale)), lc = "sec", rc = "sec" }
    end
  end
  if t.next then add("next", "Next listing" .. (t.mine == t.next and " (yours)" or "") .. ", less 1s", t.next - 100) end
  if use == "newest" then add("newest", (x.newestSim and "Last sale, similar item, " or "Last sale here, ") .. dayOf(x.newestDay), x.newest) end
  table.sort(cands, function(a, b)
    if a.v ~= b.v then return a.v < b.v end
    if (a.term == use) ~= (b.term == use) then return a.term == use end
    return TERM[a.term] < TERM[b.term]
  end)
  -- the used one at the value Resale took (rounded down to the silver), as the title
  for _, c in ipairs(cands) do lines[#lines + 1] = c.term == use and used(c.l, Core.floorSilver(c.v)) or { l = c.l, r = m(c.v) } end
  lines[#lines + 1] = rest
  if f.v then
    lines[#lines + 1] = { l = "Fair value", r = m(f.v) }
    lines[#lines + 1] = { l = "Evidence", r = f.ev }
  end
  lines[#lines + 1] = { h = "Estimate built from" }
  fairRows(gf, lines)
  -- the cheapest copy is left out with no price typed, when one is listed (QF.fairAtLow)
  return { l = "Resale", r = m(base), rc = borrowed and "sec" or nil }, noted(lines, "Resale is the lowest of these, rounded down to "
    .. "the silver." .. ((not P.item.price and f.rIn and f.rIn.next) and " Fair value counts every copy; the estimate leaves out the "
    .. "cheapest, the one you'd buy." or ""))
end

local function resaleBlock()
  local x, gf, f, it = P.goodX, P.gf, P.f, P.item
  local base = x and x.base
  F.lbl:SetText("Resale")
  F.ruler:Hide()
  F.pips:SetShown(base ~= nil)
  F.ev:SetShown(base ~= nil)
  F.none:SetShown(base == nil)
  local w, borrowed
  if base then
    F.value:SetText(m(base))
    F.pips:set(EVN[x.rEv])
    F.ev:SetText(x.rEv .. " evidence")
    w = 10 + F.lbl:GetStringWidth() + 8 + F.value:GetStringWidth() + 8 + 28 + 6 + F.ev:GetStringWidth() + 12
    local words
    words, borrowed = fromWords()
    F.src:SetText(words)
    P.resaleTip = { resaleTip(base, borrowed) }
  else
    F.value:SetText("No resale value")
    w = 10 + F.lbl:GetStringWidth() + 8 + F.value:GetStringWidth() + 12
    F.src:SetText(cap(whyWords(gf)))
    F.none:SetText(noneWords())
    P.resaleTip = nil
  end
  F.value:SetTextColor(rgb(borrowed and C.sec or C.white))
  w = math.floor(w)
  F.src:SetPoint("TOPLEFT", F, "TOPLEFT", w, -3)
  F.src:SetWidth(726 - w)
  -- the price math alone (docs/V043_SPEC.md 16): a market gate blocks Good buy up to; grey, under the headline or the
  -- borrowed line, 1 or 2 lines. Buy is never made ready at it: armPrice reads P.good only.
  local g = P.goodGate
  local alone = g and Core.GATE_AT[g] > Core.GATE_AT.profit and P.alone
  -- the borrowed line (5): no price, and the copy you'd buy was the only data of this key, its only copy by others;
  -- 2 lines with the price math alone under it (16), so FX keeps its You row
  local show = not it.price and gf.v and gf.own == nil and f.own ~= nil and f.key.n == 1
  F.borrow:SetShown(show and true or false)
  F.borrowHover:SetShown(show and true or false)
  F.borrowTip = nil
  if show then
    local px = alone and 1400 or 2100 -- 2 or 3 x 700 px
    local by = gf.j.copies > 1 and " by others" or ""
    local head = "Judged as if you buy the only one listed" .. by .. " (" .. m(f.rIn.next)
      .. "). Nothing " .. it.sfx .. " is left to price it by, so the estimate is borrowed: "
    local text = head .. (QF.fairSources(gf, true):gsub("^%u", string.lower)) .. "."
    if not fits(text, px) then text = head .. QF.fairSources(gf) .. "." end
    if not fits(text, px) then -- cut: its hover says it in rows (docs/V043_SPEC.md 17.5)
      F.borrowTip = { { l = "The only one listed" .. by, r = m(f.rIn.next) }, noted(fairRows(gf, { { h = "Estimate built from" } }),
        "Nothing " .. it.sfx .. " is left to price it by, so the estimate is borrowed.") }
      text = (cut(text, px))
    end
    F.borrow:SetMaxLines(alone and 2 or 3)
    F.borrow:SetText(text)
  end
  local hF = not base and 58 or show and (alone and 72 or 86) or 44
  F.math:SetShown(alone and true or false)
  F.mathHover:SetShown(alone and true or false)
  if alone then
    local text = "Price math alone: up to about " .. m(alone) .. " for " .. m(P.rule.minProfit or 0) .. " profit (blocked: "
      .. blockedWords(g, x, P.rule) .. ")."
    F.math:SetText(text)
    F.math:SetPoint("TOPLEFT", F, "TOPLEFT", 10, 6 - hF)
    F.mathTip = { { l = "Price math alone", r = m(alone) }, { { l = "At resale", r = m(x.base) }, { note = "Good buy up to with the "
      .. "market checks left out, still meeting the rule above. Check listings now does not get Buy ready at it." } } }
    hF = hF + (fits(text, 716) and 16 or 26)
  end
  F:SetHeight(hF)
  FX:ClearAllPoints()
  FX.h = 208 - hF
  FX:SetPoint("TOPLEFT", 12, -(184 + hF))
  FX:SetSize(736, FX.h)
end

local function fairBlock()
  F.borrow:Hide()
  F.borrowHover:Hide()
  F.math:Hide()
  F.mathHover:Hide()
  if P.one then return resaleBlock() end
  local f, it = P.f, P.item
  local has = f.v ~= nil
  F.lbl:SetText("Fair value")
  F.value:SetTextColor(rgb(C.white))
  F:SetHeight(110)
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
    F.srcTip = { { l = "Fair value", r = m(f.v) }, noted(fairRows(f, { { l = "Evidence", r = f.ev }, { h = "Built from" } }), FAIR_NOTE) }
    local price = it.price or f.v -- the ruler is drawn on fair value; Good buy up to has its own line (H.good)
    F.ruler:set(price, f)
    if not it.price then F.ruler.title:SetText("Fair value " .. m(price)) end
  else
    F.value:SetText("No fair value")
    x = 10 + F.lbl:GetStringWidth() + 8 + F.value:GetStringWidth() + 12
    F.src:SetText(it.sfx == "?" and P.gear and "Nothing of any suffix in 3 days" or cap(whyWords(f)))
    F.srcTip = nil
    F.ruler:Hide()
    F.none:SetText(noneWords())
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

local function barsTip() -- oldest first; a line over 46 characters (a 4-digit count) drops its time
  local t = { { h = "Each scan day's last scan, oldest first" } }
  for _, p in ipairs(Core.decode(P.f.hist)) do
    if p.d > P.c.today - QF.db.opt.keepDays and p.min > 0 then
      local r, n = m(p.min) .. " to " .. m(math.max(p.min, p.med)), ", " .. p.n .. " listed"
      local l = dayLabel(p.d) .. n
      t[#t + 1] = { l = chars(l .. r) > 46 and (dayOf(p.d) .. n) or l, r = r }
    end
  end
  return { l = "Cheapest to middle listing", r = "all suffixes" }, t
end

-- How fast it sells and crowding (10) -----------------------------------------------------------------------------
local function paceBlock()
  local f, it, c = P.f, P.item, P.c
  local yours, seen = 0, 0 -- every sale of 14 days is kept since 0.4.0: no "+" (docs/V043_SPEC.md 2)
  if P.gear then
    for _, o in ipairs(c.outs[it.id] or NONE) do
      if o.out == "sold" and (it.sfx == "?" or (QF.sfxOfKey(o.key) or "0") == it.sfx) then yours = yours + 1 end
    end
    for _, e in ipairs(Core.salesList(QF.db.sales[c.house][tostring(it.id)], c.today)) do
      if it.sfx == "?" or (e.g == "0" and "0" or QF.sfxName(e.g)) == it.sfx then seen = seen + 1 end
    end
  else
    yours = #(it.id and c.sales[it.id] or NONE)
    seen = #Core.salesList(QF.db.sales[c.house][it.pet and it.key or tostring(it.id)], c.today)
  end
  local oldest
  for _, p in ipairs(Core.decode(f.hist)) do if p.d > c.today - 14 then oldest = math.min(oldest or p.d, p.d) end end
  local W = math.max(1, oldest and (c.today - oldest + 1) or 1)
  local n = yours + seen
  local pace = Core.paceText(n, W)
  if pace then
    local parts = {}
    if yours > 0 then parts[#parts + 1] = yours .. " yours" end
    if seen > 0 then parts[#parts + 1] = seen .. " seen at your scans" end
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

-- Your history (11.4), from the Ledger: "no finished flips of this item yet." or "3 finished flips of it, ...".
local function history()
  local it, led = P.item, QF.ledger()
  local base, list = it.base or "", {}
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
  local h = n == 0 and "no finished flips of this item yet"
    or (count(n, "finished flip", "finished flips") .. " of it, " .. ui.signed(sum) .. " in total; last sold for "
      .. ex(last.ask or last.net) .. " (" .. date("%b %d", last.sellT) .. ")")
  -- and its hover (docs/V043_SPEC.md 17.5), the You row's and the Your history line's
  local tip = {}
  if n > 0 then
    tip[1] = { l = "Profit in total", r = ui.signed(sum) }
    tip[2] = { l = "Last sold, " .. date("%b %d", last.sellT), r = m(last.ask or last.net) }
  end
  if hold > 0 then tip[#tip + 1] = { l = "You hold", r = tostring(hold) } end
  return h .. (hold > 0 and (" · you hold " .. hold) or "") .. ".",
    { { l = "Your history", r = n == 0 and "no finished flips yet" or count(n, "finished flip", "finished flips") }, tip }
end

-- The suffix on this item (docs/V043_SPEC.md 2) ---------------------------------------------------------------------
-- Sales as "3g 36s 00c, 3g 35s 99c ×2 (Dec 03) · ...": by day newest first, prices high to low, yours tagged.
local function saleGroups(outs)
  local by, days, out = {}, {}, {}
  for _, o in ipairs(outs) do
    local d = Core.day(o.t)
    if not by[d] then by[d], days[#days + 1] = {}, d end
    table.insert(by[d], o)
  end
  table.sort(days, function(a, b) return a > b end)
  for i, d in ipairs(days) do
    local l, parts, j = by[d], {}, 1
    table.sort(l, function(a, b) if a.ask ~= b.ask then return a.ask > b.ask end return a.out == "sold" and b.out ~= "sold" end)
    while l[j] do
      local o, n = l[j], 1
      while l[j + n] and l[j + n].ask == o.ask and (l[j + n].out == "sold") == (o.out == "sold") do n = n + 1 end
      parts[#parts + 1] = ex(o.ask) .. (n > 1 and (" ×" .. n) or "") .. (o.out == "sold" and " (yours)" or "")
      j = j + n
    end
    out[i] = table.concat(parts, ", ") .. " (" .. dayOf(d) .. ")"
  end
  return table.concat(out, " · ")
end

local LISTED_TIP = "Others' listings of this item + suffix only. Your own count toward too many copies."
local SOLD_TIP = "A sale is a listing gone between two of your scans a few hours apart; yours come from the mail, so the real number is higher."
local CROWD_TIP = "Other sellers' listings at your last scan, against the average of your earlier scan days. Flooded and supply "
  .. "growing in the header count a share of all listings, so they can disagree."

local function factsBlock()
  local it, c, gf, f = P.item, P.c, P.gf, P.f
  local k, snap, now = QF.itemKeys(it.id, c)[it.sfx], snapNow(), QF.now()
  local rows = {} -- { label (a row's first slot), text, tip (its hover: a { title, lines } pair), warn }
  local function add(label, text, tip, warn) rows[#rows + 1] = { label = label, text = text, tip = tip, warn = warn } end
  local function ago(t) local age = now - t; return age < 60 and "just now" or ui.ago(age) end
  local function clock(t) return date(date("%Y-%m-%d", t) == date("%Y-%m-%d", now) and "%H:%M" or "%b %d %H:%M", t) end -- 00:42, Dec 02 21:00
  local function checked(t) return " (checked " .. ago(t) .. ")" end
  local function scanAt(t) return " (" .. clock(t) .. " scan)" end
  FX.title:SetText(cap((it.sfx:gsub("^of ", ""))) .. " on this item")
  -- Listed: a check newer than the key's look that found none of it (8) reads none
  local lows, after = P.deal and not P.deal.sell and QF.sell.lows[P.deal.row.key], math.max(snap and snap.t or 0, k and k.t or 0)
  local noneAt = lows and lows.n == 0 and lows.t > after and lows.t or nil
  local li = answer()
  if li and li.at > (k and k.t or 0) and not cheapestIn(li, it.sfx) then noneAt = math.max(noneAt or 0, li.at) end
  local others = not noneAt and k and k.prices and #k.prices > 0 and k.n > 0
  local n = gf.j and (gf.j.copies - (k and k.n or 0)) or 0 -- your own snapshot listings of this key
  local yours = (n > 0 and gf.rIn and gf.rIn.mine) and (" · " .. n .. " of yours from " .. m(gf.rIn.mine)) or ""
  -- its hover (docs/V043_SPEC.md 17.5): others' prices cheapest first, when they were seen, yours
  local L = {}
  local function yoursRows()
    if yours ~= "" then L[#L + 1] = { l = "Yours listed", r = tostring(n) }; L[#L + 1] = { l = "Your cheapest", r = m(gf.rIn.mine) } end
    return { { l = "Listed", r = others and (k.n .. " by others") or "none by others" }, noted(L, LISTED_TIP) }
  end
  if others then
    local ps, shown = {}, 1
    for i, p in ipairs(k.prices) do ps[i] = p end
    table.sort(ps)
    local when = k.scan and scanAt(k.t) or checked(k.t)
    local function line(i)
      local t = {}
      for j = 1, i do t[j] = m(ps[j]) end
      return k.n .. " by others: " .. table.concat(t, ", ") .. (k.n > i and (" +" .. (k.n - i) .. " more") or "") .. when .. yours
    end
    while shown < #ps and fits(line(shown + 1), 630) do shown = shown + 1 end
    local all = {}
    for i, p in ipairs(ps) do all[i] = m(p) end
    L[1], L[2] = { h = "Prices, cheapest first" }, table.concat(all, ", ") .. (k.n > #ps and (", +" .. (k.n - #ps) .. " more") or "")
    L[3] = k.scan and { l = "At your scan", r = clock(k.t) } or { l = "Checked", r = ago(k.t) }
    add("Listed", line(shown), yoursRows())
  else
    L[1] = noneAt and { l = "Checked", r = ago(noneAt) } or snap and { l = "At your scan", r = clock(snap.t) } or { l = "Scan", r = "none in 3 days" }
    add("Listed", "none by others" .. (noneAt and checked(noneAt) or snap and scanAt(snap.t) or ": no scan in the last 3 days") .. yours,
      yoursRows())
  end
  -- Sold: seen sales of this suffix over the house's sales days, yours over 14 days; the counted ones; the left-out ones
  local seen, mine, D = 0, 0, QF.salesDays(c.house, c.today)
  for _, e in ipairs(Core.salesList(QF.db.sales[c.house][tostring(it.id)], c.today)) do
    if (e.g == "0" and "0" or QF.sfxName(e.g)) == it.sfx then seen = seen + 1 end
  end
  for _, o in ipairs(c.outs[it.id] or NONE) do
    if o.out == "sold" and (QF.sfxOfKey(o.key) or "0") == it.sfx then mine = mine + 1 end
  end
  local counted, all = {}, {}
  for _, o in ipairs(k and k.outs or NONE) do
    if (o.out == "seen" or o.out == "sold") and Core.day(o.t) > c.today - 14 then counted[#counted + 1] = o end
  end
  for _, o in ipairs(counted) do all[#all + 1] = { o, "" } end
  for _, o in ipairs(k and k.left or NONE) do all[#all + 1] = { o, ", left out" } end
  -- by day newest first, each day dearest first, yours first at one price: as saleGroups (the row)
  table.sort(all, function(a, b)
    local da, db = Core.day(a[1].t), Core.day(b[1].t)
    if da ~= db then return da > db end
    if a[1].ask ~= b[1].ask then return a[1].ask > b[1].ask end
    return a[1].out == "sold" and b[1].out ~= "sold"
  end)
  -- the hover of Sold's rows (docs/V043_SPEC.md 17.5): the counts and paces, each sale newest first, the left-out grey
  local S = {}
  if D > 0 then S[#S + 1] = { l = "Days your scans saw sales", r = tostring(D) } end
  if seen > 0 and D > 0 then S[#S + 1] = { l = "Pace", r = Core.paceText(seen, D) } end
  if mine > 0 then S[#S + 1] = { l = "Yours in 14 days", r = tostring(mine) }; S[#S + 1] = { l = "Your pace", r = Core.paceText(mine, 14) } end
  if #all > 0 then S[#S + 1] = { h = "Each sale, newest first" } end
  for _, x in ipairs(all) do
    local left = x[2] ~= "" and "sec" or nil
    S[#S + 1] = { l = dayOf(Core.day(x[1].t)) .. (x[1].out == "sold" and ", yours" or "") .. x[2], r = m(x[1].ask), lc = left, rc = left }
  end
  if k and k.left then S[#S + 1] = { l = "Middle listing", r = m(math.floor(k.view.m)) } end
  local tip = { { l = "Sold", r = (D == 0 and "none seen yet" or seen == 0 and "none seen" or (seen .. " seen"))
    .. (mine > 0 and (", " .. mine .. " yours") or "") }, noted(S, (D == 0
    and "Sales show after two of your scans a few hours apart." or SOLD_TIP) .. (k and k.left and " Sales under half the middle listing are left out." or "")) }
  local days = count(D, "scan day", "scan days")
  add("Sold", (D == 0 and "none seen yet: sales show after two scans a few hours apart"
    or seen == 0 and ("none seen in " .. days) or (seen .. " seen in " .. days .. ", " .. Core.paceText(seen, D)))
    .. (mine > 0 and (" · " .. mine .. " yours in 14 days, " .. Core.paceText(mine, 14)) or ""), tip)
  if #counted > 0 then add(nil, saleGroups(counted), tip) end
  if k and k.left then
    add(nil, "Left out: " .. saleGroups(k.left) .. ", under half the middle listing (" .. ex(math.floor(k.view.m)) .. ")", tip)
  end
  -- Competing: this key's other copies, then every suffix's against the usual (as SP.crowd)
  local kn, lo = others and k.n or 0, others and lowest(k.prices)
  add("Competing", kn > 0 and (kn .. " " .. it.sfx .. " by others" .. (lo and (", cheapest " .. m(lo)) or ""))
    or ("none " .. it.sfx .. " by others"), { { l = "Competing, this suffix", r = kn > 0 and (kn .. " by others") or "none by others" },
    (kn > 0 and lo) and { { l = "Cheapest", r = m(lo) } } or nil })
  local tot = f.all or 0
  local t = Core.crowding(f.hist, snap and Core.day(snap.t), tot)
  local A, w, warn = (tot == 0 and "none" or tot) .. " by others across all suffixes", nil, nil
  if not t.now then w = "No scan in the last 3 days."
  elseif not t.usual then w = A .. "; usual needs 3 scan days"
  elseif t.flooded then
    w, warn = A .. ", about " .. math.floor(t.ratio + 0.5) .. "x the usual " .. math.floor(t.usual + 0.5) .. ": prices may drop", true
  elseif t.few then w = A .. ", under half the usual " .. math.floor(t.usual + 0.5)
  else w = A .. " (usually about " .. math.floor(t.usual + 0.5) .. ")" end
  local cr = {}
  if t.now then
    cr[1] = { l = "Usually about", r = t.usual and tostring(math.floor(t.usual + 0.5)) or "needs 3 scan days" }
    if t.flooded then cr[2] = { l = "Now", r = "about " .. math.floor(t.ratio + 0.5) .. "x, prices may drop", rc = "warn" }
    elseif t.few then cr[2] = { l = "Now", r = "under half" } end
  end
  add(nil, w, { { l = "Competing, all suffixes", r = not t.now and "no scan in 3 days" or tot == 0 and "none by others"
    or (tot .. " by others") }, noted(cr, CROWD_TIP) }, warn)
  add("You", history())
  -- the slots: rows in order; a slot past the inset's bottom is hidden (docs/V043_SPEC.md 15: a 6th row under the
  -- borrowed line and the price math alone)
  local room = FX.h - 6
  for i, s in ipairs(FX.slots) do
    local r = rows[i]
    local on = r ~= nil and 26 + i * 15 <= room
    s.lbl:SetShown(on)
    s.val:SetShown(on)
    s.hov:SetShown(on)
    s.title, s.lines = nil, nil
    if on then
      s.lbl:SetText(r.label or "")
      s.val:SetText((cut(r.text, 630)))
      s.val:SetTextColor(rgb(r.warn and C.warn or C.body))
      s.title, s.lines = pairOf(r.tip)
    end
  end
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

-- A Listed row's hover (docs/V043_SPEC.md 17.5): its suffix and cheapest, its count and when it was seen.
local function rowTip(r)
  if not r then return nil end
  if r.none then return { l = r.label, r = "none listed" } end
  return { l = r.label, r = "from " .. m(r.lo) }, { { l = "Listed", r = tostring(r.n) },
    r.scan and { l = "At your scan", r = date("%H:%M", r.t) } or { l = "Checked", r = ui.ago(QF.now() - r.t) } }
end
-- Row 4's when there are more: rows 4 on, cheapest first, each label cut to fit; the scan's time and the newest check's age.
local function moreTip()
  local t, scan, newest = { { h = "Each suffix's cheapest, low to high" } }, nil, nil
  for k = 4, #P.lsRows do
    local x = P.lsRows[k]
    local tail, r = x.none and "" or (", " .. x.n .. " listed" .. (x.scan and "" or ", checked")), x.none and "none listed" or m(x.lo)
    t[#t + 1] = { l = cutTo(x.label, 46, tail .. r) .. tail, r = r }
    if not x.none then if x.scan then scan = x.t else newest = math.max(newest or 0, x.t) end end
  end
  if scan then t[#t + 1] = { l = "At your scan", r = date("%H:%M", scan) } end
  if newest then t[#t + 1] = { l = "Checked", r = ui.ago(QF.now() - newest) } end
  return { l = "More rows", r = tostring(#P.lsRows - 3) }, t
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
  -- one suffix: the other suffixes in one line and a link to the menu (docs/V043_SPEC.md 3), the similar column's share (7)
  LS.leftHead:SetText(P.one and "Other suffixes" or "This item")
  for _, x in ipairs(LS.leftCols) do x:SetShown((cols and not P.one) and true or false) end
  LS.typical:SetText(P.one and "middle" or "typical")
  LS.others:SetShown((cols and P.one) and true or false)
  LS.share:SetShown((cols and P.one) and true or false)
  LS.pick:SetShown(P.one)
  if P.one then
    local N, M, lo = 0, 0, nil
    for name, k in pairs(QF.itemKeys(it.id, P.c)) do
      if name ~= it.sfx and k.prices and #k.prices > 0 then N, M, lo = N + k.n, M + 1, math.min(lo or math.huge, lowest(k.prices)) end
    end
    local share = "They are " .. ofEstimate(P.gf.s0) .. "."
    LS.others:SetText(M > 0 and (N .. " listed across " .. count(M, "other suffix", "other suffixes") .. ", from " .. m(lo) .. ". " .. share)
      or ("No other suffix listed at your last scan. " .. share))
    LS.share:SetText(ofEstimate(P.gf.s1))
  end
  local rows = (cols and not P.one) and listedRows() or {}
  P.lsRows = rows
  for i, r in ipairs(LS.sfxRows) do
    local x = rows[i]
    r.item, r.more = x, i == 4 and #rows > 4
    r.chip:Hide()
    if P.one then
      r:Hide()
    elseif not cols or not x then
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
  -- your history (11.4); one suffix: FX's You row (docs/V043_SPEC.md 2)
  local words, tip = history()
  local h = "Your history: " .. words
  LS.history:SetShown(not P.one) -- from the Ledger: no scan needed (11.4)
  LS.historyHover:SetShown(not P.one) -- hidden with it: it would catch the mouse over nothing
  LS.history:SetText(fits(h, 716) and h or (cut(h, 716)))
  LS.historyTip = tip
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

-- Check listings now's hover (docs/V043_SPEC.md 17.5): what it sends, what it asks, the price Buy gets ready at.
local function checkTip()
  local it, T = P.item, "Check listings now"
  if not it then return nil end
  if it.pet then return T, { { note = "Pets can't be checked from here: search them in Blizzard's Buy tab." } } end
  if not QF.ahOpen then return T, { { note = ui.AH_ONLY } } end
  local min, all = armPrice(), every(askOf())
  local t = { { l = "Sends", r = "1 search" },
    { l = "Searches", r = all and "all suffixes" or it.sfx == "0" and "without a suffix" or (it.sfx .. " only") },
    min > 0 and { l = "Buy ready in Snipe up to", r = m(min) } or { l = "Buy", r = "not ready: no price passes your rule", lc = "sec", rc = "sec" } }
  -- every listing asked, Buy made ready on this suffix's only (dealOf's onlySfx)
  if min > 0 and all and P.gear and it.sfx ~= "?" then t[4] = { l = "Buy ready for copies", r = of(it.sfx) } end
  return T, noted(t, min > 0 and "One item search; Buy is made ready for the cheapest copy at or under the price." or "One item search.")
end

-- Refresh -----------------------------------------------------------------------------------------------------------
local function refresh()
  if not page then return end
  local title, body, hint = emptyState()
  local blocks = { H, F, MV, SP, FX, LS, P.checkBtn, P.statusFs, P.buyLink }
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
  -- centred clear of its arrow: 132 of its 168 px ("of Shadow Protection" is cut, whole in its hover)
  L.sfx:SetText((cut(it.sfx == "?" and "Any suffix" or it.sfx == "0" and "No suffix" or it.sfx, 132, 14)))
  header()
  fairBlock()
  -- one suffix: its facts in place of the moves and pace boxes (docs/V043_SPEC.md 2)
  MV:SetShown(not P.one)
  SP:SetShown(not P.one)
  FX:SetShown(P.one)
  if P.one then factsBlock() else movesBlock(); paceBlock() end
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
  ui.tip(c, function(self)
    if self.band then return { l = self.band, r = self.pct .. "% of resale" } end
    return pairOf(H.chipTip)
  end)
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
  ui.tip(L.box, function()
    return "Item", { { l = "Sends", r = "nothing" }, { note = "Type any item seen in your scans. Enter checks it from saved data." } }
  end)

  L.sfx = ui.btn(p, "quiet", 168, 28, "Any suffix", function() if SM:IsShown() then SM:Hide() elseif P.item then openMenu() end end)
  L.sfx:SetPoint("TOPLEFT", 356, -72)
  L.arrow = L.sfx:CreateTexture(nil, "OVERLAY")
  L.arrow:SetAtlas(ui.ARROW)
  L.arrow:SetDesaturated(true)
  L.arrow:SetTexCoord(unpack(ui.ARROW_DOWN))
  L.arrow:SetSize(10, 8)
  L.arrow:SetPoint("RIGHT", -8, 0)
  ui.tip(L.sfx, function() -- the whole suffix, cut or not
    local s = P.item and P.item.sfx
    return s and { l = "Suffix", r = s == "?" and "Any suffix" or s == "0" and "No suffix" or s } or "Suffix",
      { { l = "Sends", r = "nothing" }, { note = "Pick the suffix to judge: fair value is priced on that suffix first." } }
  end)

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
    ui.tip(b, function()
      return "Price", { { l = "Sends", r = "nothing" }, { note = "Optional: the price you are looking at. Enter checks it." } }
    end)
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
  ui.tip(H.risky, function() return pairOf(H.riskyTip) end) -- Price check's own (the badge is Explore's and the Ledger's too)
  H.risky:SetPoint("TOPLEFT", 0, -44)
  H.good = fs(H, 14, "white", 0, -8, nil, "TOPRIGHT")
  H.chip = bigChip(H)
  H.line = ui.line(H, FONTS[14][2], 386, "RIGHT")
  H.line:SetPoint("TOPRIGHT", 0, -34)
  hover(H, H.line, function() return pairOf(H.lineTip) end)
  H.rule = ui.line(H, FONTS[12][2], 386, "RIGHT")
  H.rule:SetTextColor(rgb(C.sec))
  H.rule:SetPoint("TOPRIGHT", 0, -50)
  hover(H, H.rule, function() if P.search then return ruleTip() end end)
  p.head = H

  -- fair value (y 180-290)
  F = ui.inset(p)
  F:SetPoint("TOPLEFT", 12, -180)
  F:SetSize(736, 110)
  F.lbl = fs(F, 14, "gold", 10, -10)
  F.lbl:SetText("Fair value")
  local function resaleHover() return pairOf(P.resaleTip) end
  hover(F, F.lbl, function()
    if P.one then return resaleHover() end
    if F.srcTip then return pairOf(F.srcTip) end
    return { l = "Fair value", r = "none", rc = "sec" }, { { note = FAIR_NOTE } }
  end)
  F.value = fs(F, 20, "white")
  F.value:SetPoint("LEFT", F.lbl, "RIGHT", 8, 0)
  F.pips = ui.pips(F)
  F.pips:SetPoint("LEFT", F.value, "RIGHT", 8, 0)
  F.ev = fs(F, 12, "sec")
  F.ev:SetPoint("LEFT", F.pips, "RIGHT", 6, 0)
  F.src = wrap(fs(F, 12, "sec", 300, -3, 400), 2)
  hover(F, F.src, function() if P.one then return resaleHover() end return pairOf(F.srcTip) end)
  F.ruler = ui.ruler(F, 700)
  F.ruler:SetPoint("TOPLEFT", 18, -34)
  -- the ruler is Snipe's detail strip's too: Price check's own hovers on its zones and bracket (docs/V043_SPEC.md 17.5)
  for _, z in ipairs(F.ruler.zones) do
    ui.tip(z, function(self) local l, r = (self.tipText or ""):match("^(.-): (.+)$"); if l then return { l = l, r = r } end end)
  end
  ui.tip(F.ruler.bracket, function()
    if not (P.f and P.f.p25) then return nil end
    return { l = "Typical", r = m(P.f.p25) .. "-" .. m(P.f.p75) }, { { note = "The middle half of your suffix's values: similar "
      .. "items' and this item's own listings." } }
  end)
  F.none = fs(F, 12, "sec", 10, -40, 716)
  F.borrow = wrap(fs(F, 12, "body", 10, -38, 716), 3) -- docs/V043_SPEC.md 5
  F.borrowHover = hover(F, F.borrow, function() return pairOf(F.borrowTip) end) -- shown with it: it would catch the mouse over FX
  F.math = wrap(fs(F, 12, "sec", 10, -38, 716), 2) -- docs/V043_SPEC.md 16; placed by resaleBlock
  F.mathHover = hover(F, F.math, function() return pairOf(F.mathTip) end) -- shown with it, as F.borrowHover
  p.fair = F

  -- the suffix on this item (docs/V043_SPEC.md 2): 7 slots, a label on a row's first; placed under F by resaleBlock
  FX = ui.inset(p)
  FX.title = fs(FX, 14, "gold", 10, -6)
  FX.slots = {}
  for i = 1, 7 do
    local s = { lbl = fs(FX, 12, "gold", 10, -26 - (i - 1) * 15, 80) }
    s.val = ui.line(FX, FONTS[12][2], 630)
    s.val:SetPoint("TOPLEFT", 96, -26 - (i - 1) * 15)
    s.hov = hover(FX, s.val, function() return s.title, s.lines end)
    FX.slots[i] = s
  end
  FX:SetPoint("TOPLEFT", 12, -228)
  FX:SetSize(736, 164)
  p.facts = FX

  -- how much it moves (y 294-392)
  MV = ui.inset(p)
  MV:SetPoint("TOPLEFT", 12, -294)
  MV:SetSize(362, 98)
  MV.title = fs(MV, 14, "gold", 10, -6)
  MV.title:SetText("How much it moves")
  MV.note = fs(MV, 12, "sec", -10, -8, nil, "TOPRIGHT")
  hover(MV, MV.note, function()
    return { l = "Bars and trend", r = "all suffixes" }, { { l = "Sentence above them", r = "your suffix only" },
      { note = "Price history is kept per item, not per suffix." } }
  end)
  MV.text = wrap(fs(MV, 12, "body", 10, -24, 342), 2)
  hover(MV, MV.text, function()
    local f = P.f
    return f.p25 and f.p75 and { l = "Typical", r = m(f.p25) .. "-" .. m(f.p75) } or "Typical", { { note = "The middle half of your "
      .. "suffix's values: one usual price per similar item, and this item's own listings." } }
  end)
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
  hover(MV, MV.trend, function()
    return { l = "Trend", r = Core.trendText((P.f.st or NONE).trend) or "" }, { { l = "Measured over", r = "all suffixes" },
      { note = "The cheapest listing per scan day: this week's middle against the last 14 days'." } }
  end)
  p.moves = MV

  -- how fast it sells (y 294-392)
  SP = ui.inset(p)
  SP:SetPoint("TOPLEFT", 386, -294)
  SP:SetSize(362, 98)
  SP.title = fs(SP, 14, "gold", 10, -6)
  SP.title:SetText("How fast it sells")
  SP.pace = wrap(fs(SP, 12, "body", 10, -24, 342), 2)
  hover(SP, SP.pace, function() return { l = "Sales counted", r = "this suffix, 14 days" }, { { note = SOLD_TIP } } end)
  SP.crowd = wrap(fs(SP, 12, "body", 10, -56, 342), 2)
  hover(SP, SP.crowd, function()
    return { l = "Crowding", r = "all suffixes" }, { { note = "Other sellers' listings at your last scan, against the average of "
      .. "your earlier scan days (it needs 3)." } }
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
  hover(LS, LS.rightHead, function()
    if not P.one then return nil end
    return { l = "Similar items", r = ofEstimate(P.gf.s1) }, { { l = "Same type, within", r = P.c.simX .. " levels" },
      { l = "Rows shown", r = "up to 4" }, { note = "Same suffix, at your last scan. The newest sale of this suffix on one of them "
      .. "sets Resale when it is lower." } }
  end)
  LS.leftCols = { col("listed", 214 - 736, -40, "TOPRIGHT"), col("cheapest", 286 - 736, -40, "TOPRIGHT") }
  local pf = fs(LS, 12, "sec")
  pf:SetText("% of fair")
  pf:SetPoint("TOP", LS, "TOPLEFT", 322, -40)
  LS.cols[#LS.cols + 1] = pf
  LS.leftCols[3] = pf
  col("listed", 594 - 736, -40, "TOPRIGHT")
  col("cheapest", 660 - 736, -40, "TOPRIGHT")
  LS.typical = col("typical", 726 - 736, -40, "TOPRIGHT")
  -- one suffix (docs/V043_SPEC.md 3, 7)
  LS.others = wrap(fs(LS, 12, "body", 10, -40, 334), 3)
  LS.pick = ui.btn(LS, "link", nil, 16, "Pick another suffix", function() if SM:IsShown() then SM:Hide() else openMenu() end end)
  LS.pick:SetPoint("TOPLEFT", 10, -92)
  ui.tip(LS.pick, function() return "Pick another suffix", { { l = "Sends", r = "nothing" }, { note = "Opens the suffix menu." } } end)
  LS.share = fs(LS, 12, "sec", 372, -40)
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
    ui.tip(r.chip, function(self) if self.band then return { l = self.band, r = self.pct .. "% of fair value" } end end) -- Price check's own
    ui.tip(r, function(self)
      if self.index == 4 and #P.lsRows > 4 then return moreTip() end
      return rowTip(self.item)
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
      if self.index == 4 and #P.simRows > 4 then return { l = "More similar items", r = tostring(#P.simRows - 3) } end
      local nm = QF.db.names[x.id]
      local name = (nm or ("Item " .. x.id)) .. (named(P.item.sfx) and (" " .. P.item.sfx) or "")
      local t = { { l = "Listed", r = tostring(x.n) }, { l = "Cheapest", r = m(x.lo) } }
      if P.one then -- against the one value on the page (docs/V043_SPEC.md 7)
        local base = P.goodX and P.goodX.base
        if base then t[3] = { l = "Cheapest against Resale", r = Core.band(x.lo, base) .. "%" } end
      elseif P.f.v then
        t[3] = { l = "Cheapest against fair value", r = Core.band(x.lo, P.f.v) .. "%" }
      end
      return name, t
    end)
    LS.simRows[i] = s
  end
  LS.history = ui.line(LS, FONTS[12][2], 716)
  LS.history:SetTextColor(rgb(C.sec))
  LS.history:SetPoint("TOPLEFT", 10, -140)
  LS.historyHover = hover(LS, LS.history, function() return pairOf(LS.historyTip) end)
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
  ui.tip(P.buyLink, function()
    return "Buy it in Snipe", { { l = "Sends", r = "nothing" }, { l = "Buy", r = "1 purchase" },
      { note = "Opens Snipe with Buy ready for this listing." } }
  end)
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
