local _, ns = ...
local QF, Core = ns.QF, ns.Core
local ui = QF.ui

-- The Explore tab (docs/V2_PHASE5_SPEC.md): the flips in the whole last scan. A time-sliced job reads the snapshot
-- into entries (one per item + suffix name: its cheapest other listing at or under QF.fair with Some evidence or
-- better); local filters turn them into ideas, groups, price gaps and the groups that sell fast. Everything here reads
-- saved data and sends nothing, but Snipe it (QF.openDeal: 1 item search), Search in Snipe (QF.runSearch: 1 browse)
-- and Scan now (QF.startScan). UI.lua builds the panel and calls ui.buildExplore once; a refresh only sets values.
local C, FONTS, NONE = ui.C, ui.FONTS, {}
local H3, DUR, WEAK = 3 * 3600, 2, { __mode = "k" }
local QWORD = { "Common", "Uncommon", "Rare", "Epic" }
local ASKS = { post = true, sold = true, expired = true, cancel = true }

-- X: the session's pass (never saved). state idle | running | done; entries (5.5), byId[id] = its entries, sales
-- (5.3), names[id] = its base name, groupOf[id], bySim[similar-items group] = { [id] = true }, byGroup[g] = { [id] =
-- true }, cheap[id][name] = its cheapest other listing, dirty = { [sim group or id] = true }, the counts for the tooltip.
local X = { state = "idle", entries = {}, byId = {}, sales = {}, names = {}, groupOf = {}, bySim = {}, byGroup = {}, cheap = {},
  dirty = {}, total = 0, done = 0 }
QF.explore = X

local function m(c, mode) return QF.money(c, mode or "table") end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
local function ideaName(e) return (X.names[e.id] or ("Item " .. e.id)) .. (e.sfx and (" " .. e.sfx) or "") end
local function factsOf(id) return QF.factsFor(id, nil, nil, true) end

-- The job (5) --------------------------------------------------------------------------------------------------
local job = CreateFrame("Frame")
local J -- the running pass: { full, phase, keys, k, cur, new, found, fi, sk, c }, nil when idle
local refresh, progress, refind -- the page and the found-only run (below)

local function newCtx()
  local c = QF.ctx()
  c.memo = { kv = setmetatable({}, WEAK), b = setmetatable({}, WEAK) } -- this pass's own fair memo (6.1)
  X.c = c
  return c
end

local function mark(set, k, id) set[k] = set[k] or {}; set[k][id] = true end

-- The first unit of an item: its listings by suffix name, yours marked as keysOf does (5.2 step 2).
local function decode(j, hk)
  local id = tonumber(hk)
  if not id then return end -- pets: their search needs a species ItemKey the snapshot lacks
  local fx = factsOf(id)
  if not fx.class then
    if j.full then X.noFacts = X.noFacts + 1 end
    return
  end
  local list = {}
  for part, toks in pairs(Core.snapDecode(j.snap.i[hk])) do
    for _, tok in ipairs(toks) do list[#list + 1] = { p = math.floor(tok / 4), id = id, part = part } end
  end
  Core.markYours(list, j.c.mine or NONE)
  local by, order = {}, {}
  for _, e in ipairs(list) do
    local name = e.part == "0" and "0" or QF.sfxName(e.part)
    if not name then
      if j.full then X.noName = X.noName + 1 end
    else
      local r = by[name]
      if not r then
        r = { name = name, others = {}, parts = {}, mine = 0 }
        by[name], order[#order + 1] = r, r
      end
      r.parts[e.part] = true
      if e.mine then r.mine = r.mine + 1 else r.others[#r.others + 1] = e.p end
    end
  end
  X.names[id] = QF.db.names[id] or C_Item.GetItemInfo(id) -- the scan's saved name first: no cache needed
  local g, lo, hi, kind = Core.exploreGroupKey(fx)
  X.groupOf[id], j.cheap[id] = g, {}
  mark(X.byGroup, g, id)
  local sim = Core.simGroup(fx.class, fx.sub, fx.inv, fx.q)
  if sim then mark(X.bySim, sim, id) end
  j.cur = { hk = hk, id = id, fx = fx, names = order, i = 0, g = g, lo = lo, hi = hi, kind = kind }
end

-- One item + suffix name (5.2 step 3): its fair value at its cheapest other listing; an entry when that is a candidate.
local function judgeName(j, it, nm)
  local others = nm.others
  if #others == 0 then return end -- only yours
  table.sort(others) -- every part of the name merged: tokens are ascending only within one part
  if j.full then X.keys = X.keys + 1 end
  j.cheap[it.id][nm.name] = others[1]
  local fx, c = it.fx, j.c
  local sfx = nm.name ~= "0" and nm.name or nil
  fx.sfx = sfx
  local f = QF.fair(it.hk, it.id, c, others[1], fx)
  if not (f.v and f.ev ~= "Thin" and others[1] <= f.v) then return end
  local dep, str = QF.deposit(fx.vendor, DUR, c), f.st and f.st.str
  local e = { key = it.id .. "|" .. nm.name, id = it.id, sfx = sfx, parts = nm.parts, p = others[1], p2 = others[2], p3 = others[3],
    p4 = others[4], n = #others, mine = nm.mine, v = f.v, ev = f.ev, dep = dep, str = str, st = f.st, g = it.g, class = fx.class,
    sub = fx.sub, inv = fx.inv, q = fx.q, req = fx.req, ilvl = fx.ilvl, lo = it.lo, hi = it.hi, kind = it.kind, vendor = fx.vendor, fs = "," }
  e.gain = Core.profit(0, f.v, { cut = QF.db.opt.cut[c.house], deposit = dep, str = str })
  if j.full then X.entries[#X.entries + 1] = e end -- a dirty run's go in at its end (UNIT.found)
  j.byId[it.id] = j.byId[it.id] or {}
  table.insert(j.byId[it.id], e)
  j.new[#j.new + 1] = e
end

-- The saved searches as Snipe sends them (6.4), and their signature (5.4).
local function searchQs()
  local qs = {}
  for i, s in ipairs(QF.db.searches) do
    local quals = {}
    for _, q in ipairs(s.qualities or NONE) do quals[q] = true end
    qs[i] = { s = s, q = { classes = QF.searchQuery(s).itemClassFilters, qualities = quals, minLevel = s.minLevel, maxLevel = s.maxLevel } }
  end
  return qs
end
local function sigOf()
  local t = {}
  local function v(x)
    if type(x) ~= "table" then return tostring(x) end
    local p = {}
    for _, y in ipairs(x) do p[#p + 1] = type(y) == "table" and ((y.class or "") .. "." .. (y.sub or "") .. "." .. (y.inv or "")) or tostring(y) end
    return table.concat(p, ",")
  end
  for _, s in ipairs(QF.db.searches) do
    t[#t + 1] = table.concat({ s.name, s.text or "", v(s.minLevel), v(s.maxLevel), v(s.ilvlMin), v(s.ilvlMax), v(s.qualities),
      v(s.classes), v(s.suffixes) }, ";")
  end
  return table.concat(t, "|")
end
local function itemOf(x) -- a listing as C.searchFinds reads it
  local base = X.names[x.id]
  return { class = x.class, sub = x.sub, inv = x.inv, q = x.q, req = x.req, ilvl = x.ilvl, sfx = x.sfx,
    name = base and (base .. (x.sfx and (" " .. x.sfx) or "")) }
end
local function findsOf(x, qs)
  local t = { "," }
  for i, q in ipairs(qs) do if Core.searchFinds(q.s, q.q, itemOf(x)) then t[#t + 1] = i .. "," end end
  return table.concat(t)
end

local UNIT = {}

function UNIT.start(j) -- a whole pass: every item of the snapshot
  local db, house = QF.db, QF.house()
  local snap = db.snap[house]
  X.house, X.snapT, X.n, X.simX, X.today, X.at = house, snap.t, snap.n, db.opt.sim, QF.today(), QF.now()
  X.entries, X.byId, X.sales, X.names, X.groupOf, X.bySim, X.byGroup, X.cheap, X.dirty = {}, {}, {}, {}, {}, {}, {}, {}, {}
  X.noName, X.noFacts, X.keys, X.stale = 0, 0, 0, nil
  j.snap, j.keys, j.k, j.new, j.byId, j.cheap = snap, {}, 0, {}, X.byId, X.cheap
  for hk in pairs(snap.i) do j.keys[#j.keys + 1] = hk end
  X.total, X.done = #j.keys, 0
  j.phase = "items"
end

function UNIT.dirty(j) -- the items of every dirty group again, with a fresh ctx and memo (5.4); the old rows stay till its end
  local ids = {}
  for k in pairs(X.dirty) do
    if type(k) == "number" then ids[k] = true else for id in pairs(X.bySim[k] or NONE) do ids[id] = true end end
  end
  X.dirty = {}
  j.snap, j.keys, j.k, j.new, j.byId, j.cheap, j.ids = QF.db.snap[X.house], {}, 0, {}, {}, {}, ids
  for id in pairs(ids) do j.keys[#j.keys + 1] = tostring(id) end
  j.phase = "items"
end

function UNIT.items(j)
  local it = j.cur
  if it then
    it.i = it.i + 1
    local nm = it.names[it.i]
    if nm then return judgeName(j, it, nm) end
    j.cur = nil
    if j.full then X.done = X.done + 1 end
    return
  end
  j.k = j.k + 1
  local hk = j.keys[j.k]
  if not hk then
    j.phase = j.full and "sales" or "found"
    j.found, j.fi, j.qs = j.new, 0, nil
    return
  end
  decode(j, hk)
  if not j.cur and j.full then X.done = X.done + 1 end
end

function UNIT.sales(j) -- one item of db.sales per unit (5.3)
  local hk, str = next(QF.db.sales[X.house], j.sk)
  if hk == nil then
    for _, s in ipairs(X.sales) do j.found[#j.found + 1] = s end
    j.phase = "found"
    return
  end
  j.sk = hk
  local id = tonumber(hk)
  local fx = id and factsOf(id)
  if not (fx and fx.class) then return end
  local g = X.groupOf[id] or Core.exploreGroupKey(fx)
  for _, s in ipairs(Core.salesList(str, X.today)) do
    local name = s.g == "0" and "0" or QF.sfxName(s.g)
    if name then
      local sfx = name ~= "0" and name or nil
      X.sales[#X.sales + 1] = { d = s.d, price = s.p, id = id, g = g, sfx = sfx, key = id .. "|" .. name, class = fx.class,
        sub = fx.sub, inv = fx.inv, q = fx.q, req = fx.req, ilvl = fx.ilvl, p = 0, v = 1, gain = 0, fs = "," } -- p, v, gain: any filter passes
    end
  end
end

function UNIT.found(j) -- which saved searches find each new entry and sale (6.4)
  if not j.qs then -- a dirty run finds only its own entries: the others keep the signature they were found with
    j.qs = searchQs()
    if not j.ids then X.sig = sigOf() end
  end
  j.fi = j.fi + 1
  local x = j.found[j.fi]
  if x then x.fs = findsOf(x, j.qs); return end
  j.phase = "show"
end

function UNIT.show(j) -- the end: the refilter and repaint, alone in a frame of their own (run)
  J = nil
  job:SetScript("OnUpdate", nil)
  X.state = "done"
  if j.ids then -- the dirty run's entries in place of its items' old ones
    local keep = {}
    for _, e in ipairs(X.entries) do if not j.ids[e.id] then keep[#keep + 1] = e end end
    for _, e in ipairs(j.new) do keep[#keep + 1] = e end
    X.entries = keep
    for id in pairs(j.ids) do X.byId[id], X.cheap[id] = j.byId[id], j.cheap[id] end
  end
  if refresh then refresh(true) end
  if next(X.dirty) then UNIT.restart("dirty") -- events during the pass: their groups now, the rows staying
  elseif X.sig ~= sigOf() then refind() end -- the saved searches changed during it: every entry's found units again
end

local function run()
  if (QF.scanState and QF.scanState().running) or (QF.jobRunning and QF.jobRunning()) then return end -- never their frame
  local led = QF.ledger and QF.ledger() -- once a frame, outside the 5 ms: its 60 s rebuild is not a unit's
  local t0, ran = debugprofilestop(), false
  while J and debugprofilestop() - t0 < 5 do
    local j = J
    if ran and j.phase == "show" then break end -- the repaint opens the next frame, not after 5 ms of units
    ran = true
    if not j.c or (led and led ~= j.c.led) then j.c = newCtx() end -- the ledger moved: a fresh c (5.4)
    UNIT[j.phase](j)
  end
  if progress then progress() end
end

function UNIT.restart(kind) -- "start" (a whole pass) or "dirty"
  J = { full = kind == "start", phase = kind }
  if kind == "start" then X.state = "running" end
  job:SetScript("OnUpdate", run)
end

-- Only the found units again: the saved searches changed (5.4).
function refind()
  J = { full = false, phase = "found", fi = 0, found = {} }
  for _, e in ipairs(X.entries) do J.found[#J.found + 1] = e end
  for _, s in ipairs(X.sales) do J.found[#J.found + 1] = s end
  job:SetScript("OnUpdate", run)
end

local function snapNow() return QF.db.snap[QF.house()] end
local function valid()
  local snap = snapNow()
  return X.state ~= "idle" and not X.stale and snap and X.snapT == snap.t and X.house == QF.house() and X.simX == QF.db.opt.sim
    and X.today == QF.today() and QF.now() - (X.at or 0) < H3
end

-- At a show: a new pass when this one no longer holds (5.4, 5.7), the dirty groups, or the found units again.
local function ensure()
  local snap = snapNow()
  if not (snap and Core.snapFresh(snap, QF.today())) then return end
  if not valid() then return UNIT.restart("start") end
  if J then return end
  if next(X.dirty) then return UNIT.restart("dirty") end
  if X.state == "done" and X.sig ~= sigOf() then refind() end
end

local pg -- the page
local function shown() return pg and pg:IsVisible() end

local function markDirty(id)
  if not id or X.state == "idle" then return end
  local fx = factsOf(id)
  X.dirty[Core.simGroup(fx.class, fx.sub, fx.inv, fx.q) or id] = true
  if X.state == "done" and not J and shown() then UNIT.restart("dirty") end
end

QF.onScanDone(function()
  X.stale, J = true, nil
  job:SetScript("OnUpdate", nil)
  X.state = "idle"
  if shown() then ensure(); refresh() end
end)
QF.onLive(markDirty)
QF.onLog(function(r) if ASKS[r.e] then markDirty(r.key and Core.itemIDFromKey(r.key)) end end)

-- Filters (7.6) and the derived lists ---------------------------------------------------------------------------
local F = {} -- maxPct, minProfit (copper), qmin, cls, sub, inv, reqLo, reqHi, sfx, like; prev / likeSet: Like's restore
local V = { view = "groups", sel = {} } -- sel[view] = the selected key; open: an opened group; note: the footnote override
local L = { ideas = {}, groups = {}, gaps = {}, sells = {}, under = {}, sales = 0 } -- what the views list

local TYPES = { { "Any" }, { "Cloth", 4, 1 }, { "Leather", 4, 2 }, { "Mail", 4, 3 }, { "Plate", 4, 4 }, { "Shields", 4, 6 },
  { "Jewelry & other", 4, 0, "Jewelry" }, { "Weapons", 2 }, { "Recipes", 9 }, { "Other items", 15, nil, "Other" } }
local QUALS = { { "Uncommon+", 2 }, { "Rare+", 3 }, { "Epic", 4 } }

local function resetFilters()
  local o = QF.db.opt
  F = { maxPct = o.defaultMaxPct, minProfit = math.floor(o.defaultMinProfit / 10000) * 10000, qmin = 2, type = 1 }
end

local function flippedSet()
  local set, led = {}, QF.ledger()
  for _, f in ipairs(led.flips or NONE) do
    local id = f.key and Core.itemIDFromKey(f.key)
    local part = f.key and f.key:match("^%d+:(.+)$")
    local name = not part and "0" or QF.sfxName(part)
    if id and name then set[id .. "|" .. name] = true end
  end
  return set
end

-- Like back to None: At most and Min profit go back unless changed while it was on (7.6).
local function unlike()
  if F.like and F.like ~= "flipped" and F.prev then
    if F.maxPct == F.likeSet.maxPct then F.maxPct = F.prev.maxPct end
    if F.minProfit == F.likeSet.minProfit then F.minProfit = F.prev.minProfit end
  end
  F.like, F.prev, F.likeSet = nil, nil, nil
end

local function filterOf(skipPct, skipProfit)
  local t = TYPES[F.type]
  return { maxPct = skipPct and 1 or F.maxPct, minProfit = skipProfit and -math.huge or F.minProfit, qmin = F.qmin, cls = t[2],
    sub = t[3], inv = F.inv, reqLo = F.reqLo, reqHi = F.reqHi, sfx = F.sfx, like = F.like, flipped = F.flipSet }
end

local function ownSales() -- your sold flips of the last 14 days as Sells fast's sales (5.3)
  local out, now, qs = {}, QF.now(), nil
  for _, f in ipairs(QF.ledger().flips or NONE) do
    local id = f.key and Core.itemIDFromKey(f.key)
    local part = f.key and f.key:match("^%d+:(.+)$")
    local name = not part and "0" or QF.sfxName(part)
    if id and name and f.ask and f.sellT and f.sellT >= now - 14 * 86400 then
      local fx = factsOf(id)
      if fx.class then
        local s = { d = Core.day(f.sellT), price = f.ask, id = id, g = X.groupOf[id] or Core.exploreGroupKey(fx), own = true,
          sfx = name ~= "0" and name or nil, key = id .. "|" .. name, class = fx.class, sub = fx.sub, inv = fx.inv, q = fx.q,
          req = fx.req, ilvl = fx.ilvl, p = 0, v = 1, gain = 0 }
        qs = qs or searchQs()
        s.fs = findsOf(s, qs)
        out[#out + 1] = s
      end
    end
  end
  return out
end

-- Every list the views show, from the entries and the filters (under 0.5 ms over the largest scan's candidates).
local function refilter()
  if X.state ~= "done" then return end
  if X.sig and X.sig ~= sigOf() and F.like and F.like ~= "flipped" then unlike() end -- ",i," would point at another search
  F.flipSet = flippedSet()
  L.ideas = Core.exploreFilter(X.entries, filterOf())
  L.groups = Core.exploreGroups(L.ideas)
  L.gaps = {}
  local cut, has, gapOf = QF.db.opt.cut[X.house], {}, {}
  for _, e in ipairs(X.entries) do -- the gaps first (a few), then the filters on them; Min profit is the gap's own
    local g = e.p2 and Core.priceGap(e, cut, F.minProfit)
    if g then has[#has + 1], gapOf[e] = e, g end
  end
  for _, e in ipairs(Core.exploreFilter(has, filterOf(true, true), true)) do L.gaps[#L.gaps + 1] = { e = e, gap = gapOf[e], key = e.key } end
  table.sort(L.gaps, function(a, b)
    if a.gap.profit ~= b.gap.profit then return a.gap.profit > b.gap.profit end
    return a.key < b.key
  end)
  local all = {}
  for _, s in ipairs(X.sales) do all[#all + 1] = s end
  for _, s in ipairs(ownSales()) do all[#all + 1] = s end
  L.sales = #all
  local kept, list = Core.exploreFilter(all, filterOf(true, true), true), {}
  for i, s in ipairs(kept) do list[i] = { d = s.d, p = s.price, g = s.g, own = s.own } end
  L.sells = Core.sellsFast(list, QF.today())
  if V.open then
    local found
    for _, g in ipairs(L.groups) do if g.g == V.open then found = g end end
    if not found then V.open, V.view = nil, "groups" end -- a change emptied the opened group
  end
  L.under = L.ideas
  if V.open then
    L.under = {}
    for _, e in ipairs(L.ideas) do if e.g == V.open then L.under[#L.under + 1] = e end end
  end
end

-- Words ------------------------------------------------------------------------------------------------------------
local function cap1(s) return (s:gsub("^%l", string.upper)) end
local function bandWords(lo, hi, kind)
  return not lo and "any level" or kind == "req" and ("req. " .. lo .. "-" .. hi) or ("ilvl " .. lo .. "-" .. hi)
end
local function parseGroup(g) -- "class.sub.slot.q.band" back to its parts
  local cl, sub, inv, q, band = g:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)%.(.+)$")
  local t = { class = tonumber(cl), sub = tonumber(sub), inv = tonumber(inv), q = tonumber(q) }
  local i = band:match("^i(%d+)$")
  if i then t.lo, t.kind = tonumber(i), "ilvl" elseif band ~= "-" then t.lo, t.kind = tonumber(band), "req" end
  if t.lo then t.hi = t.lo - t.lo % 5 + 4 end
  return t
end
-- The type and slot words of a group (7.2): every branch ends in a fixed word.
local function kindWords(class, sub, inv)
  local NOUNS, TN = ui.NOUNS, Core.TYPE_NAMES
  if class == 4 then
    if sub == 6 then return "Shields" end
    if TN[sub] and sub ~= 0 then return NOUNS[inv] and (TN[sub] .. " " .. NOUNS[inv]) or (TN[sub] .. " armor") end
    if sub == 0 then return NOUNS[inv] and cap1(NOUNS[inv]) or inv == 4 and "Shirts" or inv == 19 and "Tabards" or "Other armor" end
    local n = C_Item.GetItemSubClassInfo(4, sub)
    return n and n ~= "" and n or "Other armor"
  elseif class == 2 then
    local n = C_Item.GetItemSubClassInfo(2, sub)
    return n and n ~= "" and n or "Weapons"
  end
  return class == 9 and "Recipes" or "Other items"
end
local function titleOf(g)
  local t = parseGroup(g)
  return kindWords(t.class, t.sub, t.inv) .. " · " .. (QWORD[t.q] or "Any quality") .. " · " .. bandWords(t.lo, t.hi, t.kind), t
end
X.titleOf = titleOf -- for the tests
local function pctOf(p, v) return (Core.band(p, v)) end

-- "Not in your searches" (8.4): the closest search, the one whose failing step comes latest.
local STEP = { type = 1, quality = 2, level = 3, name = 4, ilvl = 5, suffix = 6 }
local function notInWhy(e)
  local best, bs, bstep
  for _, q in ipairs(searchQs()) do
    local ok, step = Core.searchFinds(q.s, q.q, itemOf(e))
    if not ok and (not best or STEP[step] > bs) then best, bs, bstep = q.s, STEP[step], step end
  end
  if not best then return "None of your saved searches would find it." end
  return "None of your saved searches would find it. Closest: your " .. best.name .. " search, which wants "
    .. Core.searchWants(best, bstep) .. "."
end
local function hasSearches() return #QF.db.searches > 0 end

-- The row's live fair value (8.6): one fresh c and QF.fair at its price; the entry takes a changed v, ev and gain.
local function liveFair(e)
  local c, fx = QF.ctx(), factsOf(e.id)
  fx.sfx = e.sfx
  local f = QF.fair(tostring(e.id), e.id, c, e.p, fx)
  if f.v and (f.v ~= e.v or f.ev ~= e.ev) then
    e.v, e.ev, e.st, e.str = f.v, f.ev, f.st, f.st and f.st.str
    e.gain = Core.profit(0, f.v, { cut = QF.db.opt.cut[c.house], deposit = e.dep, str = e.str })
  end
  e.live = { f = f, c = c, fx = fx }
  return e.live
end
local function ruleNow() return { maxPct = F.maxPct, minProfit = F.minProfit, minEv = "Some", vendor = false } end

-- Text that fits w px, cut with "..." by whole characters (the font string itself never truncates).
local function fitText(fs, t, w)
  fs:SetText(t)
  if fs:GetStringWidth() <= w then return end
  local s = t
  while #s > 0 do
    repeat s = s:sub(1, -2) until not s:find("[\128-\191]$")
    s = s:gsub("[\192-\255]$", "")
    fs:SetText(s .. "...")
    if fs:GetStringWidth() <= w then return end
  end
end

-- The 8.4 overflow rule on one line: the name cut so the badges after it stay whole, keeping at least 160 px; badges
-- that still don't fit drop in drop order. badges: the shown ones in display order; returns the name's width.
local function fitLine(fs, t, badges, room, drop)
  local function sum()
    local w = 0
    for _, b in ipairs(badges) do if b.on then w = w + 6 + b:GetWidth() end end
    return w
  end
  for _, k in ipairs(drop) do
    if 160 + sum() <= room then break end
    for _, b in ipairs(badges) do if b.kind == k and b.on then b.on = false end end
  end
  fitText(fs, t, room - sum())
  local w = math.min(fs:GetStringWidth(), room - sum())
  fs:SetWidth(math.max(1, w))
  return w
end

-- Save as search's prefill (10) from an idea or a Sells fast group.
local function prefill(x, sfx)
  local inv = x.inv == 20 and 5 or x.inv
  local t = { qualities = { x.q }, suffixes = sfx and { sfx } or {}, maxPct = F.maxPct, minProfit = F.minProfit, minEv = "Some",
    sim = QF.db.opt.sim, minLevel = 0, maxLevel = 0, ilvlMin = 0, ilvlMax = 0 }
  if x.class == 4 then
    if x.sub == 6 then
      t.classes = { 4, { class = 4, sub = 6 } }
    else
      t.classes = { 4 }
      if Core.TYPE_NAMES[x.sub] then t.classes[#t.classes + 1] = { class = 4, sub = x.sub } end
      if Core.SLOT_NAMES[inv] then t.classes[#t.classes + 1] = { class = 4, inv = inv } end
    end
  elseif x.class == 2 then
    t.classes = { { class = 2, sub = x.sub } }
  else
    t.classes = { x.class }
  end
  if x.kind == "req" then t.minLevel, t.maxLevel = x.lo, x.hi elseif x.kind == "ilvl" then t.ilvlMin, t.ilvlMax = x.lo, x.hi end
  local kw = kindWords(x.class, x.sub, inv)
  t.name = kw .. (x.lo and (" " .. (x.kind == "ilvl" and "ilvl " or "") .. x.lo .. "-" .. x.hi) or "") .. (sfx and (" " .. sfx) or "")
  local note = x.class == 2 and ("From Explore: limited to " .. kw:lower() .. " (1 more filter). Check it, then Save. Nothing is kept until you do.")
    or "From Explore: check it, then Save. Nothing is kept until you do."
  return t, note
end

-- Actions ---------------------------------------------------------------------------------------------------------
local function busy(why) V.note = why; refresh() end
local function ready()
  if not QF.ahOpen then return false end
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then busy("Busy: press again"); return false end
  return true
end

-- Snipe it (9): the request Snipe sends for a row, QF.openDeal, on the generic ItemKey, Buy armed on this suffix only.
local function snipeIt(e, gap)
  V.note = nil
  if not ready() then return end
  local k = C_AuctionHouse.MakeItemKey(e.id)
  local info = C_AuctionHouse.GetItemKeyInfo(k)
  if info and info.isCommodity then return busy("A commodity: buy it in Blizzard's Buy tab.") end
  local lf = e.live or liveFair(e)
  local f, c, fx = lf.f, lf.c, lf.fx
  local ps = { e.p, e.p2, e.p3, e.p4 }
  local min = gap and ps[gap.k] or e.p
  local s = { name = "Explore", maxPct = gap and (min / e.v) or F.maxPct, minProfit = F.minProfit, minEv = "Some", vendor = false,
    sim = c.simX, suffixes = {}, qualities = {}, classes = {}, text = "", ilvlMin = 0, ilvlMax = 0 }
  local slot = e.inv and e.inv > 0 and C_Item.GetItemInventorySlotInfo(e.inv)
  local d = { row = { itemKey = k, key = Core.itemKeyString(k), min = min, qty = e.n }, id = e.id, key = tostring(e.id),
    onlySfx = e.sfx or "0", sfx = e.sfx, from = "explore", at = GetTime(), name = ideaName(e), quality = e.q, search = s, f = f,
    v = QF.verdict(e.p, f, QF.ruleOf(s), c, fx.vendor), st = f.st, slot = slot ~= "" and slot or nil, req = e.req, ilvl = e.ilvl,
    vendor = fx.vendor, vAt = e.p } -- vAt: the idea's price at your last scan, where v is judged (a gap's row.min is its k-th)
  QF.openDeal(d)
  ui.showTab("snipe")
end

local function saveAs(x, sfx)
  V.note = nil
  if not QF.ahOpen then return end
  local t, note = prefill(x, sfx)
  ui.newSearch(t, note)
end

-- Search in Snipe (11): the group as a temporary search on blank(), with the default deal rule.
local function searchIn(gr)
  V.note = nil
  if not ready() then return end
  local x = parseGroup(gr.g)
  local t = prefill(x, F.sfx ~= "0" and F.sfx or nil)
  local s, o = ui.blank(), QF.db.opt
  for k, v in pairs(t) do s[k] = v end
  s.name, s.rotate, s.sound, s.maxPct, s.minProfit = "Sells fast: " .. (titleOf(gr.g)), false, false, o.defaultMaxPct, o.defaultMinProfit
  QF.runSearch(s)
  ui.showTab("snipe")
end

-- The page (8) -----------------------------------------------------------------------------------------------------
local P = {} -- the page's parts
local pick -- the shared pick list
local pickItems, pickFor = {}, nil

local function selected(view, list)
  local k = V.sel[view]
  for _, x in ipairs(list) do if x.key == k or x.g == k then return x end end
  local first = list[1]
  V.sel[view] = first and (first.key or first.g)
  local e = first and (first.id and first or first.e) -- an idea or a gap's: an automatic selection takes its fresh value (8.6)
  if e then liveFair(e) end
  return first
end

local function closePick() pick:Hide(); pickFor = nil end

local function sendsNothing(t) return t .. " Sends nothing." end
local function ahTip(t) return function() return QF.ahOpen and t or ui.AH_ONLY end end

-- A filter button: 26 tall, chip look, 12 px text and the down arrow, its text cut to the room (8.3).
local function filterBtn(parent, w, what, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, 26)
  ui.fill(b, C.chip)
  ui.edge(b, C.line2)
  b.label = ui.text(b, 12, "white")
  b.label:SetPoint("LEFT", 7, 0)
  local a = b:CreateTexture(nil, "ARTWORK")
  a:SetAtlas(ui.ARROW)
  a:SetDesaturated(true)
  a:SetTexCoord(unpack(ui.ARROW_DOWN))
  a:SetSize(8, 8)
  a:SetPoint("RIGHT", -6, 0)
  function b:set(t, color)
    fitText(self.label, t, w - 20)
    self.label:SetTextColor(ui.rgb(color or C.white))
    self.full = t
  end
  b:SetScript("OnClick", onClick)
  ui.tip(b, function(self)
    if not self:IsEnabled() then return self.why end
    return sendsNothing(what .. (self.full and self.label:GetText() ~= self.full and (": " .. self.full) or "") .. ".")
  end)
  return b
end

local function openPick(b, items, apply)
  if pickFor == b then return closePick() end
  pickItems, pickFor = items, b
  pick.apply = apply
  local w = math.max(200, b:GetWidth())
  pick:ClearAllPoints()
  if (b:GetLeft() or 0) + w > (P.page:GetRight() or math.huge) - 12 then -- it would pass the panel: under the button's right edge
    pick:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", 0, -2)
  else
    pick:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
  end
  pick:SetWidth(w)
  pick.offset = 0
  pick:Show()
  pick.refresh()
end

local function numBox(parent, w, lo, hi, get, set, allowEmpty, px)
  local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  eb:SetAutoFocus(false)
  eb:SetSize(w, 24)
  eb:SetFontObject(FONTS[px or 14][2])
  eb:SetJustifyH("CENTER")
  local function commit(self)
    local t = self:GetText():match("^%s*(.-)%s*$")
    local v = tonumber(t)
    if allowEmpty and t == "" then set(nil)
    elseif v and v == math.floor(v) and v >= lo and v <= hi then set(v) end
    local x = get()
    self:SetText(x and tostring(x) or "")
    V.note = nil -- "Busy: press again" lasts until the next click
    refilter()
    refresh()
  end
  eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end) -- ClearFocus fires OnEditFocusLost: one commit
  eb:SetScript("OnEditFocusLost", commit)
  eb.sync = function(self) if not self:HasFocus() then local x = get(); self:SetText(x and tostring(x) or "") end end
  return eb
end

-- Badges on a row: notin, risky, crowd (display order); drop order crowd, risky, notin.
local DISPLAY, DROP = { "notin", "risky", "crowd" }, { "crowd", "risky", "notin" }
local function makeBadges(r, h)
  r.badges = {}
  for _, k in ipairs(DISPLAY) do
    local b = ui.badge(r, k, h)
    b.kind = k
    r.badges[#r.badges + 1] = b
  end
end
local function setBadges(r, e, f)
  local led = QF.ledger()
  local mine = led.byName[ideaName(e)]
  local risky, why = Core.isTrap(mine and mine.item, f and f.st or e.st)
  local on = { notin = hasSearches() and e.fs == ",", risky = risky, crowd = e.n >= 2 }
  local words = { notin = "Not in your searches", risky = "Risky", crowd = e.n .. " listed" }
  local tips = { notin = notInWhy(e), risky = "Risky: " .. tostring(why),
    crowd = e.n .. " listed by other sellers at your last scan, from " .. m(e.p, "price") .. ". Many copies at once can mean more "
      .. "supply than buyers, so it may be slow to resell. A warning only: the idea keeps its place." }
  for _, b in ipairs(r.badges) do
    b.on = on[b.kind] == true
    if b.on then b:set(words[b.kind], tips[b.kind]) end
  end
end
local function placeBadges(r, after, y, h)
  local x = after
  for _, b in ipairs(r.badges) do
    b:SetShown(b.on)
    if b.on then
      b:ClearAllPoints()
      b:SetHeight(h or 20)
      b:SetPoint("TOPLEFT", r, "TOPLEFT", x, y)
      x = x + b:GetWidth() + 6
    end
  end
  return x
end

local function qcolor(q) local c = ITEM_QUALITY_COLORS[q]; return c and c.r or 1, c and c.g or 1, c and c.b or 1 end
local function selFill(r)
  r.sel = ui.fill(r, "5a8cff", 0.22, "BACKGROUND")
  r.selEdge = ui.edge(r, "96beff", 1, 0.55)
end
local function setSel(r, on) r.sel:SetShown(on); r.selEdge:show(on) end
local function scrollTrack(tbl, head, n, h, items)
  local track = CreateFrame("Frame", nil, tbl)
  track.room = n * h
  track:SetPoint("TOPRIGHT", -3, -head)
  track:SetSize(10, track.room)
  ui.fill(track, "000000", 0.35)
  track.thumb = track:CreateTexture(nil, "ARTWORK")
  track.thumb:SetWidth(8)
  track.thumb:SetColorTexture(ui.rgb(C.frame))
  local inner = tbl.refresh
  tbl.refresh = function()
    inner()
    local shownN = 0
    for _, r in ipairs(tbl.rows) do if r:IsShown() then shownN = shownN + 1 end end
    local all = #items()
    track.thumb:SetShown(all > shownN)
    if all > shownN then
      track.thumb:SetHeight(math.max(16, math.floor(track.room * shownN / all)))
      track.thumb:SetPoint("TOP", 0, -math.floor(track.room * tbl.offset / all))
    end
  end
end

local function count(n) return n > 999 and "999+" or tostring(n) end

-- The idea's meta line: slot · Req. N (ilvl N) · the group's words in lower case.
local function metaOf(e)
  local p = {}
  local slot = e.inv and e.inv > 0 and C_Item.GetItemInventorySlotInfo(e.inv)
  if slot and slot ~= "" then p[#p + 1] = slot end
  if e.req then p[#p + 1] = "Req. " .. e.req elseif e.ilvl then p[#p + 1] = "ilvl " .. e.ilvl end
  local x = parseGroup(e.g)
  p[#p + 1] = kindWords(x.class, x.sub, x.inv):lower()
  return table.concat(p, " · ")
end

local function scanAgo() return ui.ago(math.max(0, QF.now() - (X.snapT or QF.now()))) end

-- Card (8.9): a state in place of the view area.
local function showCard(title, body, body2, scan, top)
  local c = P.card
  c:ClearAllPoints()
  c:SetPoint("TOPLEFT", 12, -160)
  c:SetSize(736, (top or 606) - 160)
  c.title:SetText(title)
  c.body:SetText(body or "")
  c.body2:SetText(body2 or "")
  c.scan:SetShown(scan == true)
  c:Show()
end

local function scanState() -- Scan now's label and whether it may send
  local sc = QF.scanState()
  local left = sc.nextIn or 0
  return sc.running and "Scanning..." or (QF.ahOpen and left > 0) and ("Next scan in %d:%02d"):format(math.floor(left / 60), left % 60)
    or "Scan now", QF.ahOpen and not sc.running and left <= 0
end

local function staleDays(snap) return QF.today() - Core.day(snap.t) end

-- The explainer, the counts and the card while a whole pass runs: set from the job each frame while shown.
progress = function()
  if not shown() or not P.explainer then return end
  if X.state == "running" then
    local pct = X.total > 0 and math.floor(X.done / X.total * 100) or 0
    local words = pct .. "% (" .. ui.num(X.done) .. " of " .. ui.num(X.total) .. " items)"
    fitText(P.explainer, "Reading your last scan: " .. words .. ". Sends nothing.", 590)
    showCard("Reading your last scan", words .. ". It sends nothing; ideas show when it ends.")
  end
end

local VIEWS = { "groups", "under", "gaps", "sells" }
local VIEW_LABELS = { "Where the flips are", "Underpriced", "Price gaps", "Sells fast" }

local function paintSeg(running)
  local n = { #L.groups, #L.ideas, #L.gaps, #L.sells }
  for i, b in ipairs(P.views.parts) do
    b:SetText(VIEW_LABELS[i])
    b.count:SetText(running and "-" or (i == 4 and L.sales == 0) and "-" or count(n[i]))
    local fs = b:GetFontString()
    local w = fs:GetStringWidth() + 6 + b.count:GetStringWidth()
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", math.floor((b:GetWidth() - w) / 2), 0)
  end
  P.views:set(V.view == "under" and 2 or V.view == "gaps" and 3 or V.view == "sells" and 4 or 1)
end

local function filterWords()
  local t = TYPES[F.type]
  local p = { F.sfx == nil and "any suffix" or F.sfx == "0" and "no suffix" or F.sfx }
  if t[2] then p[#p + 1] = t[1] end
  if F.inv then p[#p + 1] = Core.SLOT_NAMES[F.inv] or ("slot " .. F.inv) end
  for _, q in ipairs(QUALS) do if q[2] == F.qmin then p[#p + 1] = q[1] end end
  if F.reqLo or F.reqHi then p[#p + 1] = "req. " .. (F.reqLo or 1) .. "-" .. (F.reqHi or 60) end
  p[#p + 1] = F.minProfit > 0 and ("min profit " .. Core.goldText(F.minProfit)) or "any profit"
  return "Other filters: " .. table.concat(p, " · ")
end

local function paintFilters()
  local fb = P.filters
  local likeText = "None"
  if F.like == "flipped" then likeText = "Flipped" elseif F.like then
    local i = tonumber(F.like:match("%d+"))
    likeText = QF.db.searches[i] and QF.db.searches[i].name or "None"
  end
  fb.like:set(likeText)
  local t = TYPES[F.type]
  fb.type:set(t[4] or t[1])
  local armor = t[2] == nil or t[2] == 4
  fb.slot:SetEnabled(armor)
  fb.slot.why = "Only armor has slots."
  fb.slot:set(F.inv and Core.SLOT_NAMES[F.inv] or "Any")
  for _, q in ipairs(QUALS) do if q[2] == F.qmin then fb.quality:set(q[1], ITEM_QUALITY_COLORS[q[2]] and ITEM_QUALITY_COLORS[q[2]].hex:sub(5)) end end
  fb.sfx:set(F.sfx == nil and "Any" or F.sfx == "0" and "No suffix" or F.sfx)
  fb.reqLo:sync(); fb.reqHi:sync(); P.minProfit:sync(); P.atMost:sync()
  local pctOn = V.view ~= "gaps" and V.view ~= "sells"
  P.atMost:SetEnabled(pctOn)
  P.atMost:SetAlpha(pctOn and 1 or 0.5)
end

-- Groups view (8.5) and its preview
local function paintPreview(gr)
  local pv = P.preview
  pv:SetShown(gr ~= nil)
  if not gr then return end
  local title = titleOf(gr.g) .. " · top " .. math.min(3, gr.n) .. " of " .. gr.n
  ui.relabel(pv.open, "Open all " .. gr.n .. " >")
  fitText(pv.title, title, 736 - 20 - pv.open:GetWidth() - 8 - 96 - 16)
  local e = selected("preview", pv.items)
  pv.rows.refresh()
  pv.snipe:SetEnabled(QF.ahOpen == true and e ~= nil)
end

local function paintGroups()
  local gr = selected("groups", L.groups)
  P.groups.refresh()
  P.preview.items = {}
  if gr then for i = 1, math.min(3, #gr.ideas) do P.preview.items[i] = gr.ideas[i] end end
  if gr and P.preview.group ~= gr.g then V.sel.preview, P.preview.group = nil, gr.g end
  paintPreview(gr)
end

-- Underpriced (8.6) and its detail strip
local function paintDetail(e)
  local d = P.detail
  d:SetShown(e ~= nil)
  if not e then return end
  local lf = e.live or liveFair(e)
  local f, c, fx = lf.f, lf.c, lf.fx
  d.ruler:set(e.p, f)
  local v = QF.verdict(e.p, f, ruleNow(), c, fx.vendor)
  local cut = math.floor(QF.cut() * 100 + 0.5)
  local tail = ""
  if hasSearches() then
    local i = tonumber(findsOf(e, searchQs()):match("^,(%d+),")) -- the current searches: e.fs can be a search behind (5.4)
    tail = i and (" Your " .. QF.db.searches[i].name .. " search finds it too.") or " None of your saved searches would find it."
  end
  d.verdict:SetText(f.v and (v.pct .. "% of fair value, about " .. ui.signed(v.profit) .. " profit after the " .. cut .. "% cut"
    .. ((v.lost or 0) > 0 and (" and a " .. QF.money(v.lost, "signed"):gsub("^%+", "") .. " deposit") or "") .. "." .. tail)
    or ("No fair value now: " .. QF.fairWhy(f) .. "."))
  d.fair:SetText(f.v and ("Fair value " .. m(f.v)) or "No fair value yet")
  d.pips:SetShown(f.v ~= nil)
  d.ev:SetShown(f.v ~= nil)
  if f.v then d.pips:set(({ Thin = 1, Some = 2, Solid = 3 })[f.ev]); d.ev:SetText(f.ev .. " evidence") end
  local long = f.v and QF.fairSources(f, true) or QF.fairWhy(f)
  d.src:SetText(#long * 6.6 <= 270 * 3 and long or QF.fairSources(f))
  d.snipe:SetEnabled(QF.ahOpen == true)
  d.save:SetEnabled(QF.ahOpen == true)
end

-- Price gaps (8.7)
local function gapStory(e, g)
  local ps = { e.p, e.p2, e.p3 }
  local list = {}
  for i = 1, g.k do list[i] = m(ps[i], "price") end
  local of = e.sfx or "without a suffix"
  return g.k .. " of this item " .. of .. (g.k == 1 and " sits at " or " sit at ") .. Core.andList(list) .. "; the next one is "
    .. m(g.next, "price") .. ", " .. (g.next > e.v and "just over" or "under") .. " fair value " .. m(e.v, "price") .. "."
end
local function paintGapDetail(x)
  local d = P.gapDetail
  d:SetShown(x ~= nil)
  if not x then return end
  local e, g = x.e, x.gap
  fitText(d.name, ideaName(e), 712)
  d.story:SetText(gapStory(e, g))
  local ps, lines = { e.p, e.p2, e.p3 }, {}
  if g.k <= 2 then
    for i = 1, g.k do lines[#lines + 1] = { "Buy " .. i, m(ps[i], "price"), pctOf(ps[i], e.v) .. "% of fair value" } end
  else
    local t = {}
    for i = 1, g.k do t[i] = m(ps[i], "price") end
    lines[1] = { "Buy " .. g.k, table.concat(t, ", "), "" }
  end
  lines[#lines + 1] = { "Next listing", m(g.next, "price"), pctOf(g.next, e.v) .. "% of fair value: the price the gap closes at" }
  lines[#lines + 1] = { "Relist at", m(g.relist, "price"), "1s under the next listing" }
  for i, l in ipairs(d.ladder) do
    local x2 = lines[i]
    l.tag:SetShown(x2 ~= nil); l.money:SetShown(x2 ~= nil); l.note:SetShown(x2 ~= nil)
    if x2 then
      l.tag:set(x2[1])
      l.money:SetText(x2[2])
      l.note:SetText(x2[3])
    end
  end
  local cut = math.floor(QF.cut() * 100 + 0.5)
  d.sum:SetText("Buy " .. g.k .. " for " .. m(g.buy, "price") .. ", relist " .. (g.k == 1 and "it" or "each") .. " at "
    .. m(g.relist, "price") .. ": about " .. ui.signed(g.profit) .. " after the " .. cut .. "% cut and one lost deposit"
    .. (g.k == 1 and "." or " each."))
  d.snipe:SetEnabled(QF.ahOpen == true)
end

-- Sells fast (8.8)
local function cheapestOf(g)
  local lo
  for id in pairs(X.byGroup[g] or NONE) do
    for name, p in pairs(X.cheap[id] or NONE) do
      if not F.sfx or F.sfx == name then lo = math.min(lo or p, p) end
    end
  end
  return lo
end

-- The footnote line of the view (8.5-8.8), or the Busy / commodity words in its place.
local function footnote(view, gr)
  local fn = P.footnote
  fn:ClearAllPoints()
  local y = view == "groups" and 582 or view == "under" and 572 or view == "gaps" and 554 or 532
  fn:SetPoint("TOPLEFT", P.page, "TOPLEFT", view == "groups" and 22 or view == "sells" and 22 or 12, -y)
  local t
  if view == "groups" then
    t = "Underpriced = at most " .. math.floor(F.maxPct * 100 + 0.5) .. "% of fair, "
      .. (F.minProfit > 0 and (Core.goldText(F.minProfit) .. "+ profit") or "any profit") .. ", Some+ evidence"
      .. (hasSearches() and " · may have sold: Snipe it checks live." or " · no saved searches yet: Save as search makes one.")
  elseif view == "under" then
    t = "Ideas come from your last scan, " .. scanAgo() .. ", so some may have sold. Snipe it checks the live price with 1 search and gets Buy ready."
  elseif view == "gaps" then
    t = "A gap: the cheapest 1-3 listings of one item and suffix at most 60% of the next one, which is within 110% of fair value."
  else
    t = "Sales are listings that disappeared between two of your scans, plus your own sales, over the last 14 days."
  end
  fn:SetText(V.note and ("|cff" .. C.warn .. V.note .. "|r") or t)
  fn:SetShown(gr ~= false)
end

local function hideViews()
  for _, k in ipairs({ "groups", "preview", "under", "detail", "gaps", "gapDetail", "sells", "sellsBar", "card", "footnote" }) do
    P[k]:Hide()
  end
end

local function suggestions()
  local s = {}
  if F.maxPct < 0.9 then s[#s + 1] = "At most " .. math.floor(F.maxPct * 100 + 0.5) + 10 .. "% of fair" end
  if F.minProfit > 0 then s[#s + 1] = "Min profit 0g" end
  if F.like then s[#s + 1] = "Like: None" end
  return #s > 0 and ("Try " .. Core.andList(s, "or") .. ".") or "Try other filters."
end

refresh = function(fresh)
  if not shown() then return end
  if fresh then refilter() end
  local snap = snapNow()
  local today = QF.today()
  hideViews()
  local label, on = scanState()
  ui.relabel(P.card.scan, label)
  P.card.scan:SetEnabled(on)
  local noRows = not snap or not Core.snapFresh(snap, today)
  for _, k in ipairs({ "views", "atMost", "atMostL", "atMostR", "filterRow", "groupBar" }) do P[k]:SetShown(not noRows) end
  if not snap then
    P.explainer:SetText("No scan yet: Explore lists the flips in your last full scan.")
    return showCard("Explore needs a scan", "QuickFlips finds flips in a full scan of the Auction House, and you haven't scanned "
      .. "yet. Scan now: about a minute, and it can run once every 15 minutes.", nil, true)
  end
  if noRows then
    local n = staleDays(snap)
    P.explainer:SetText("Your last scan is from " .. n .. " days ago: Explore needs one from the last 3 days.")
    return showCard("Your last scan is too old", "Your last scan is from " .. n .. " days ago. Gear prices need a scan from today "
      .. "or the 2 days before, so Explore waits for a new one. Scan now: about a minute.", nil, true)
  end
  local running = X.state ~= "done"
  paintSeg(running)
  P.filterRow:SetShown(V.open == nil)
  P.groupBar:SetShown(V.open ~= nil)
  paintFilters()
  if running then
    P.explainer:SetText("")
    if X.state == "running" then progress() else P.explainer:SetText("Reading your last scan. Sends nothing.") end
    if X.state ~= "running" then showCard("Reading your last scan", "It sends nothing; ideas show when it ends.") end
    return
  end
  fitText(P.explainer, "Ideas found in your last scan of " .. ui.num(X.n or 0) .. " listings: items listed well under fair value.", 590)
  if V.open then
    local title = titleOf(V.open)
    P.groupBar.chip:set(title .. "  ×", false)
    fitText(P.groupBar.words, filterWords(), 736 - P.groupBar.chip:GetWidth() - 120)
  end
  local view = V.view
  if view == "groups" then
    if #L.groups == 0 then return showCard("No underpriced listings match these filters", suggestions()) end
    P.groups:Show(); paintGroups(); footnote("groups")
  elseif view == "under" then
    if #L.under == 0 then return showCard("No underpriced listings match these filters", suggestions()) end
    P.under:Show()
    local e = selected("under", L.under)
    if e and not e.live then liveFair(e) end -- the row repaints to the fresh value at once
    P.under.refresh()
    paintDetail(e); footnote("under")
  elseif view == "gaps" then
    if #L.gaps == 0 then
      return showCard("No price gaps with these filters",
        "A gap needs 2 or more listings of one item and suffix, the cheapest at most 60% of the next.")
    end
    local x = selected("gaps", L.gaps)
    P.gaps:Show(); P.gaps.refresh()
    paintGapDetail(x); footnote("gaps")
  else
    if #L.sells == 0 then
      if L.sales > 0 then return showCard("No sales seen with these filters", nil, nil, false, 548) end
      return showCard("Sells fast needs sales data", "QuickFlips sees a sale when a listing disappears between two scans a few "
        .. "hours apart. Scan again later this session.", "Once sales are seen, this lists the groups that sell most each day "
        .. "(type · slot · quality · 5-level band), with their typical sale price and their cheapest listing now, plus Search "
        .. "in Snipe and Save as search.", false, 548)
    end
    local gr = selected("sells", L.sells)
    P.sells:Show(); P.sells.refresh()
    local bar = P.sellsBar
    bar:SetShown(gr ~= nil)
    if gr then fitText(bar.title, (titleOf(gr.g)), 712) end
    bar.search:SetEnabled(QF.ahOpen == true)
    bar.save:SetEnabled(QF.ahOpen == true)
    footnote("sells")
  end
end

-- Pick lists (7.6) ---------------------------------------------------------------------------------------------------
local function pickAnd(apply) return function(v) V.note = nil; apply(v); closePick(); refilter(); refresh() end end

local function likeItems()
  local items = { { text = "None", value = false } }
  for i, s in ipairs(QF.db.searches) do items[#items + 1] = { text = s.name, value = i } end
  local any = next(flippedSet()) ~= nil
  items[#items + 1] = { text = any and "Items you've flipped" or "Items you've flipped (none yet)", value = "flipped", off = not any }
  return items
end
local function setLike(v)
  if v == false then unlike(); return end
  if v == "flipped" then unlike(); F.like = "flipped"; return end
  local s = QF.db.searches[v]
  if not (F.like and F.like ~= "flipped") then F.prev = { maxPct = F.maxPct, minProfit = F.minProfit } end
  local pct = (s.maxPct or 0) > 0 and math.max(1, math.min(100, math.floor(s.maxPct * 100 + 0.5))) or 100
  F.like, F.maxPct, F.minProfit = "," .. v .. ",", pct / 100, math.floor((s.minProfit or 0) / 10000) * 10000
  F.likeSet = { maxPct = F.maxPct, minProfit = F.minProfit }
  F.prev = F.prev or { maxPct = F.maxPct, minProfit = F.minProfit }
end

-- Building (8) -------------------------------------------------------------------------------------------------------
local function views(i)
  closePick()
  V.note, V.view = nil, VIEWS[i]
  if V.view ~= "under" then V.open = nil end
  refilter()
  refresh()
end

local function cardOf(p)
  local c = ui.inset(p)
  c.bar = c:CreateTexture(nil, "ARTWORK")
  c.bar:SetPoint("TOPLEFT", 3, -3)
  c.bar:SetPoint("BOTTOMLEFT", 3, 3)
  c.bar:SetWidth(3)
  c.bar:SetColorTexture(ui.rgb(C.warn))
  c.title = ui.text(c, 16, "gold")
  c.title:SetPoint("TOPLEFT", 24, -20)
  c.body = ui.text(c, 12, "body")
  c.body:SetPoint("TOPLEFT", 24, -48)
  c.body:SetWidth(688)
  c.body:SetJustifyH("LEFT")
  c.body:SetWordWrap(true)
  c.body2 = ui.text(c, 12, "sec")
  c.body2:SetPoint("TOPLEFT", c.body, "BOTTOMLEFT", 0, -10)
  c.body2:SetWidth(688)
  c.body2:SetJustifyH("LEFT")
  c.body2:SetWordWrap(true)
  c.scan = ui.btn(c, "primary", 200, 44, "Scan now", function() QF.startScan(); refresh() end)
  c.scan:SetPoint("TOPLEFT", c.body, "BOTTOMLEFT", 0, -20)
  ui.tip(c.scan, ahTip("Full scan of the Auction House. Sends 1 scan (once every 15 min)."))
  return c
end

local tipBusy -- the repaint below re-opens this same tooltip (UI.lua box.refresh), which must not repaint again
local function idleTip(e, r) -- the Underpriced row's own tooltip (8.6)
  local lf = (V.sel.under == e.key and e.live) or liveFair(e)
  local f = lf.f
  GameTooltip:SetText(ideaName(e), qcolor(e.q))
  GameTooltip:AddLine(m(e.p, "price") .. " at your last scan, " .. scanAgo(), 1, 1, 1, true)
  if f.v then GameTooltip:AddLine("Fair value " .. m(f.v) .. " · " .. f.ev .. " evidence", 1, 1, 1, true) end
  GameTooltip:AddLine(f.v and QF.fairSources(f) or QF.fairWhy(f), 0.76, 0.74, 0.7, true)
  if e.n >= 2 then GameTooltip:AddLine(e.n .. " listed by other sellers", 1, 1, 1, true) end
  if hasSearches() and e.fs == "," then GameTooltip:AddLine(notInWhy(e), 1, 1, 1, true) end
  GameTooltip:AddLine("Click to see it below. Sends nothing.", 0.76, 0.74, 0.7, true)
  if r and not tipBusy and V.sel.under ~= e.key then -- its cells at the fresh value
    tipBusy = true; P.under.refresh(); tipBusy = false
  end
  return true
end

function ui.buildExplore(p)
  pg, P.page = p, p
  resetFilters()
  -- row 70-90: the explainer and Min profit
  P.explainer = ui.line(p, FONTS[12][2], 590)
  P.explainer:SetTextColor(ui.rgb(C.body))
  P.explainer:SetPoint("TOPLEFT", 12, -73)
  local exTip = CreateFrame("Frame", nil, p)
  exTip:SetAllPoints(P.explainer)
  ui.tip(exTip, function()
    if X.state ~= "done" then return nil end
    return "From your last scan at " .. date("%H:%M", X.snapT) .. ": " .. ui.num(X.n or 0) .. " listings in " .. ui.num(X.keys or 0)
      .. " item + suffix groups; " .. ui.num(#X.entries) .. " are at or under fair value with Some evidence or better. Left out: your "
      .. "own listings, pets, " .. plural(X.noName or 0, "listing") .. " whose suffix isn't known yet and " .. plural(X.noFacts or 0, "item")
      .. " with no item data. Sends nothing."
  end)
  local coin = p:CreateTexture(nil, "ARTWORK")
  coin:SetAtlas("coin-gold")
  coin:SetSize(10, 10)
  coin:SetPoint("TOPRIGHT", -12, -75)
  P.minProfit = numBox(p, 40, 0, 9999, function() return math.floor(F.minProfit / 10000) end, function(v) F.minProfit = v * 10000 end)
  P.minProfit:SetPoint("TOPRIGHT", -26, -68)
  local mpl = ui.text(p, 12, "body")
  mpl:SetText("Min profit")
  mpl:SetPoint("RIGHT", P.minProfit, "LEFT", -8, 0)
  ui.tip(P.minProfit, function() return "The least profit an idea must make, after the AH cut and about one lost deposit. Sends nothing." end)

  -- row 94-124: the view switch and At most
  P.views = ui.seg(p, VIEW_LABELS, 30, views, { 196, 128, 122, 116 })
  P.views:SetPoint("TOPLEFT", 12, -94)
  local VT = { "Groups of underpriced listings across your whole last scan.", "Every underpriced listing, best profit first.",
    "Cheap listings of one item and suffix with the next one well above them.",
    "Groups that sell most each day, from sales seen between your scans and your own." }
  for i, b in ipairs(P.views.parts) do
    b.count = ui.text(b, 12, "sec")
    b.count:SetPoint("LEFT", b:GetFontString(), "RIGHT", 6, 0)
    P.views.tips[i] = sendsNothing(VT[i])
  end
  P.atMostR = ui.text(p, 12, "body")
  P.atMostR:SetText("% of fair")
  P.atMostR:SetPoint("TOPRIGHT", -12, -103)
  P.atMost = numBox(p, 36, 1, 100, function() return math.floor(F.maxPct * 100 + 0.5) end, function(v) F.maxPct = v / 100 end)
  P.atMost:SetPoint("RIGHT", P.atMostR, "LEFT", -6, 0)
  P.atMostL = ui.text(p, 12, "body")
  P.atMostL:SetText("At most")
  P.atMostL:SetPoint("RIGHT", P.atMost, "LEFT", -8, 0)
  ui.tip(P.atMost, function()
    if not P.atMost:IsEnabled() then return "Price gaps and Sells fast don't use this limit." end
    return "Underpriced means at most this share of fair value. Like: a saved search sets its own limit. Sends nothing."
  end)

  -- row 128-156: the filter bar, or an opened group's bar
  local fr = CreateFrame("Frame", nil, p)
  fr:SetPoint("TOPLEFT", 0, -128)
  fr:SetSize(760, 28)
  P.filterRow = fr
  local function lab(t, x) local fs = ui.text(fr, 12, "body"); fs:SetText(t); fs:SetPoint("LEFT", fr, "LEFT", x, 0); return fs end
  local fb = {}
  P.filters = fb
  lab("Like", 12)
  fb.like = filterBtn(fr, 80, "Ideas a saved search would find, or items you've flipped", function(self)
    openPick(self, likeItems(), pickAnd(setLike))
  end)
  fb.like:SetPoint("LEFT", fr, "LEFT", 42, 0)
  lab("Type", 130)
  fb.type = filterBtn(fr, 70, "The item type", function(self)
    local items = {}
    for i, t in ipairs(TYPES) do items[i] = { text = t[1], value = i } end
    openPick(self, items, pickAnd(function(v)
      F.type = v
      local t = TYPES[v]
      if t[2] and t[2] ~= 4 then F.inv = nil end
      if F.inv and t[3] then -- a slot this type can't have goes
        local okSlot = false
        for _, i in ipairs(Core.editorSlots({ t[3] })) do if i == F.inv then okSlot = true end end
        if not okSlot then F.inv = nil end
      end
    end))
  end)
  fb.type:SetPoint("LEFT", fr, "LEFT", 160, 0)
  lab("Slot", 238)
  fb.slot = filterBtn(fr, 76, "The armor slot", function(self)
    local t = TYPES[F.type]
    local items = { { text = "Any", value = false } }
    for _, i in ipairs(Core.editorSlots(t[3] and { t[3] } or Core.TYPE_ORDER)) do items[#items + 1] = { text = Core.SLOT_NAMES[i], value = i } end
    openPick(self, items, pickAnd(function(v) F.inv = v or nil end))
  end)
  fb.slot:SetPoint("LEFT", fr, "LEFT", 268, 0)
  fb.quality = filterBtn(fr, 84, "Quality", function(self)
    local items = {}
    for i, q in ipairs(QUALS) do items[i] = { text = q[1], value = q[2], q = q[2] } end
    openPick(self, items, pickAnd(function(v) F.qmin = v end))
  end)
  fb.quality:SetPoint("LEFT", fr, "LEFT", 352, 0)
  lab("Req.", 444)
  fb.reqLo = numBox(fr, 26, 1, 60, function() return F.reqLo end, function(v) F.reqLo = v end, true, 12)
  fb.reqLo:SetPoint("LEFT", fr, "LEFT", 474, 0)
  local dash = ui.text(fr, 12, "body")
  dash:SetText("-")
  dash:SetPoint("LEFT", fr, "LEFT", 504, 0)
  fb.reqHi = numBox(fr, 26, 1, 60, function() return F.reqHi end, function(v) F.reqHi = v end, true, 12)
  fb.reqHi:SetPoint("LEFT", fr, "LEFT", 514, 0)
  ui.tip(fb.reqLo, function() return "Required level from. Empty: any. Sends nothing." end)
  ui.tip(fb.reqHi, function() return "Required level up to. Empty: any. Sends nothing." end)
  lab("Suffix", 548)
  fb.sfx = filterBtn(fr, 140, "The suffix", function(self)
    local items = { { text = "Any", value = false }, { text = "No suffix", value = "0" } }
    for _, s in ipairs(QF.suffixes()) do items[#items + 1] = { text = s, value = s } end
    openPick(self, items, pickAnd(function(v) F.sfx = v or nil end))
  end)
  fb.sfx:SetPoint("LEFT", fr, "LEFT", 592, 0)

  local gb = CreateFrame("Frame", nil, p)
  gb:SetPoint("TOPLEFT", 0, -128)
  gb:SetSize(760, 28)
  P.groupBar = gb
  gb.back = ui.btn(gb, "link", nil, 16, "< All groups", function() V.open, V.view, V.note = nil, "groups", nil; refilter(); refresh() end)
  gb.back:SetPoint("LEFT", gb, "LEFT", 12, 0)
  ui.tip(gb.back, function() return "Back to the groups. Sends nothing." end)
  gb.chip = ui.chip(gb, 26, 12, 8)
  gb.chip:SetPoint("LEFT", gb.back, "RIGHT", 10, 0)
  gb.chip:SetScript("OnClick", function() V.open, V.view, V.note = nil, "groups", nil; refilter(); refresh() end)
  ui.tip(gb.chip, function() return "Clears this group: back to every group. Sends nothing." end)
  gb.words = ui.text(gb, 12, "sec")
  gb.words:SetPoint("LEFT", gb.chip, "RIGHT", 10, 0)

  -- Where the flips are: the groups table and the preview
  P.groups = ui.makeTable(p, { cols = { { "Where the flips are: type · slot · quality · required level" }, { "Underpriced", 96 },
      { "Total profit", 112 }, { "", 28 } }, rows = 6, h = 44, icon = 30, head = 24, headFont = FONTS[12][1], hl = "hover",
    items = function() return L.groups end,
    make = function(r)
      selFill(r)
      r.name:ClearAllPoints()
      r.name:SetPoint("TOPLEFT", 48, -6)
      r.name:SetFontObject(FONTS[14][2])
      r.name:SetTextColor(ui.rgb(C.body))
      r.best = ui.line(r, FONTS[12][2])
      r.best:SetTextColor(ui.rgb(C.sec))
      r.best:SetPoint("TOPLEFT", 48, -25)
      r.n = ui.text(r, 16, "white")
      r.n:SetPoint("TOP", r, "TOPRIGHT", -200, -4)
      r.nSub = ui.text(r, 12, "sec")
      r.nSub:SetText("underpriced")
      r.nSub:SetPoint("TOP", r, "TOPRIGHT", -200, -24)
      r.total = ui.text(r, 14, "white")
      r.total:SetPoint("TOPRIGHT", r, "TOPRIGHT", -36, -6)
      r.totalSub = ui.text(r, 12, "sec")
      r.totalSub:SetText("about, in total")
      r.totalSub:SetPoint("TOPRIGHT", r, "TOPRIGHT", -36, -25)
      r.arrow = ui.text(r, 14, "gold")
      r.arrow:SetText(">")
      r.arrow:SetPoint("RIGHT", r, "RIGHT", -12, 0)
      r.badge = ui.badge(r, "notin", 20)
      r.badge.kind = "notin"
      r.badges = { r.badge }
    end,
    fill = function(r, gr)
      local e = gr.best
      r.icon:SetTexture(C_Item.GetItemIconByID(e.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
      r.border:SetVertexColor(qcolor(e.q))
      local title = titleOf(gr.g)
      r.badge.on = hasSearches() and gr.notIn > 0
      if r.badge.on then
        local x
        for _, i in ipairs(gr.ideas) do if i.fs == "," then x = x or i end end
        r.badge:set(gr.notIn == gr.n and "Not in your searches" or (gr.notIn .. " not in your searches"), notInWhy(x))
      end
      local w = fitLine(r.name, title, r.badges, 426, { "notin" })
      placeBadges(r, 48 + w + 6, -3)
      fitText(r.best, "Best: " .. ideaName(e) .. " at " .. pctOf(e.p, e.v) .. "% of fair, " .. QF.money(e.gain - e.p, "signed"), 426)
      r.n:SetText(count(gr.n))
      r.total:SetText(ui.signed(gr.total))
      setSel(r, V.sel.groups == gr.g)
    end,
    click = function(gr) V.note = nil; V.sel.groups = gr.g; refresh() end,
    tip = function(gr)
      GameTooltip:SetText(titleOf(gr.g) .. ": " .. gr.n .. " underpriced, about " .. QF.money(gr.total, "signed")
        .. " in total. Click to preview; Open all lists them. Sends nothing.", 1, 1, 1, 1, true)
      return true
    end })
  P.groups:SetPoint("TOPLEFT", 12, -160)
  P.groups:SetWidth(736)
  scrollTrack(P.groups, 24, 6, 44, function() return L.groups end)

  local pv = ui.inset(p)
  P.preview = pv
  pv:SetPoint("TOPLEFT", 12, -454)
  pv:SetSize(736, 152)
  pv.items = {}
  pv.title = ui.text(pv, 14, "gold")
  pv.title:SetPoint("TOPLEFT", 10, -12)
  pv.snipe = ui.btn(pv, "secondary", 96, 28, "Snipe it", function() local e = selected("preview", pv.items); if e then snipeIt(e) end end)
  pv.snipe:SetPoint("TOPRIGHT", -8, -5)
  ui.tip(pv.snipe, ahTip("Checks the selected idea's live price with its item search and gets Buy ready in Snipe. Sends 1 search."))
  pv.open = ui.btn(pv, "link", nil, 16, "Open all >", function()
    V.note, V.open, V.view, V.sel.under = nil, V.sel.groups, "under", nil
    refilter(); refresh()
  end)
  pv.open:SetPoint("RIGHT", pv.snipe, "LEFT", -10, 0)
  ui.tip(pv.open, function() return "Lists every idea of this group. Sends nothing." end)
  pv.rows = ui.makeTable(pv, { cols = { {}, { nil, 96 }, { nil, 76 }, { nil, 92 } }, rows = 3, h = 28, icon = 20, hl = "hover",
    items = function() return pv.items end,
    make = function(r)
      selFill(r)
      r.name:ClearAllPoints()
      r.name:SetPoint("LEFT", r, "LEFT", 32, 0)
      r.name:SetFontObject(FONTS[14][2])
      r.cells[2]:SetWidth(96)
      r.cells[2]:SetFontObject(FONTS[14][2])
      r.cells[4]:SetFontObject(FONTS[14][2])
      r.vchip = ui.vchip(r)
      r.vchip:SetPoint("CENTER", r, "RIGHT", -(4 + 92 + 4 + 38), 0)
      makeBadges(r, 20)
    end,
    fill = function(r, e)
      r.icon:SetTexture(C_Item.GetItemIconByID(e.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
      r.border:SetVertexColor(qcolor(e.q))
      r.name:SetTextColor(qcolor(e.q))
      setBadges(r, e)
      local w = fitLine(r.name, ideaName(e), r.badges, 440, DROP)
      placeBadges(r, 32 + w + 6, -4)
      r.cells[2]:SetText(m(e.p, "price"))
      r.vchip:set(Core.band(e.p, e.v))
      r.cells[4]:SetText(ui.signed(e.gain - e.p))
      setSel(r, V.sel.preview == e.key)
    end,
    click = function(e) V.note = nil; V.sel.preview = e.key; liveFair(e); refresh() end,
    tip = function(e)
      GameTooltip:SetText(ideaName(e) .. " · " .. m(e.p, "price") .. " at your last scan · " .. pctOf(e.p, e.v) .. "% of fair value. "
        .. "Select it, then Snipe it checks it live (1 search).", 1, 1, 1, 1, true)
      return true
    end })
  pv.rows:SetPoint("TOPLEFT", 0, -37)
  pv.rows:SetWidth(736)

  -- Underpriced: Snipe's table and the detail strip
  local HT = { "Every underpriced idea in your last scan, best profit first.", "The cheapest listing of this item and suffix at your last scan.",
    "What this item usually sells for: the same fair value Sell, Snipe and the tooltip show.",
    "The price as a share of fair value.", "What you'd keep if it sells at fair value, after the AH cut and about one lost deposit." }
  P.under = ui.makeTable(p, { cols = { { "Item", nil, HT[1] }, { "Price", 106, HT[2] }, { "Fair value", 104, HT[3] },
      { "% of fair", 70, HT[4] }, { "Profit", 88, HT[5] } }, gap = 0, pad = 16, rows = 6, h = 38, icon = 30, head = 26,
    headFont = FONTS[12][1], nameFont = FONTS[14][2], cellFont = FONTS[14][2], hl = "hover", items = function() return L.under end,
    make = function(r)
      selFill(r)
      r.icon:SetPoint("LEFT", r, "TOPLEFT", 5, -19)
      r.name:ClearAllPoints()
      r.name:SetPoint("TOPLEFT", 42, -4)
      makeBadges(r, 20)
      r.meta = ui.line(r, FONTS[12][2])
      r.meta:SetTextColor(ui.rgb(C.sec))
      r.cells[3]:SetPoint("RIGHT", r, "TOPLEFT", 522, -19)
      r.cells[3]:SetWidth(64)
      r.cells[3]:SetTextColor(ui.rgb(C.body))
      r.pips = ui.pips(r)
      r.pips:SetPoint("LEFT", r, "TOPLEFT", 528, -19)
      r.vchip = ui.vchip(r)
      r.vchip:SetPoint("CENTER", r, "TOPLEFT", 597, -19)
    end,
    fill = function(r, e)
      r.icon:SetTexture(C_Item.GetItemIconByID(e.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
      r.border:SetVertexColor(qcolor(e.q))
      r.name:SetTextColor(qcolor(e.q))
      fitText(r.name, ideaName(e), 296)
      r.name:SetWidth(math.min(296, r.name:GetStringWidth()))
      setBadges(r, e)
      local bw = 0
      for _, b in ipairs(r.badges) do if b.on then bw = bw + 6 + b:GetWidth() end end
      local low = bw > 0 and 42 + r.name:GetWidth() + bw > 344 -- past x 344 the badges move to line 2 (Snipe's rule)
      local x = placeBadges(r, low and 42 or 42 + r.name:GetWidth() + 6, low and -20 or -2, low and 18 or 20)
      local mx = low and x or 42
      fitText(r.meta, metaOf(e), 344 - mx)
      r.meta:ClearAllPoints()
      r.meta:SetPoint("TOPLEFT", mx, -21)
      r.meta:SetWidth(math.max(1, math.min(r.meta:GetStringWidth(), 344 - mx)))
      r.cells[2]:SetText(m(e.p, "price"))
      r.cells[3]:SetText(m(e.v))
      r.pips:set(({ Thin = 1, Some = 2, Solid = 3 })[e.ev])
      r.vchip:set(Core.band(e.p, e.v))
      r.cells[4]:SetText("")
      r.cells[5]:SetText(ui.signed(e.gain - e.p))
      setSel(r, V.sel.under == e.key)
    end,
    click = function(e) V.note = nil; V.sel.under = e.key; liveFair(e); refresh() end,
    tip = function(e, r) return idleTip(e, r) end })
  P.under:SetPoint("TOPLEFT", 12, -160)
  P.under:SetWidth(736)
  P.under.heads[1]:SetPoint("LEFT", P.under, "TOPLEFT", 43, -14)
  P.under.heads[4]:ClearAllPoints()
  P.under.heads[4]:SetPoint("CENTER", P.under, "TOPLEFT", 3 + 597, -14)
  scrollTrack(P.under, 26, 6, 38, function() return L.under end)

  local d = ui.inset(p)
  P.detail = d
  d:SetPoint("TOPLEFT", 12, -422)
  d:SetSize(736, 144)
  d.ruler = ui.ruler(d, 440)
  d.ruler:SetPoint("TOPLEFT", 6, 0)
  d.verdict = ui.text(d, 12, "white")
  d.verdict:SetPoint("TOPLEFT", 6, -80)
  d.verdict:SetWidth(440)
  d.verdict:SetJustifyH("LEFT")
  d.verdict:SetWordWrap(true)
  d.verdict:SetMaxLines(2)
  d.fair = ui.text(d, 14, "body")
  d.fair:SetPoint("TOPLEFT", 458, -4)
  d.pips = ui.pips(d)
  d.pips:SetPoint("LEFT", d.fair, "RIGHT", 6, 0)
  d.ev = ui.text(d, 12, "sec")
  d.ev:SetPoint("LEFT", d.pips, "RIGHT", 6, 0)
  d.src = ui.text(d, 12, "sec")
  d.src:SetPoint("TOPLEFT", 458, -24)
  d.src:SetWidth(270)
  d.src:SetJustifyH("LEFT")
  d.src:SetWordWrap(true)
  d.src:SetMaxLines(3)
  d.snipe = ui.btn(d, "primary", 130, 44, "Snipe it", function() local e = selected("under", L.under); if e then snipeIt(e) end end)
  d.snipe:SetPoint("TOPLEFT", 458, -86)
  ui.tip(d.snipe, ahTip("Checks this idea's live price with its item search and gets Buy ready in Snipe. Sends 1 search."))
  d.save = ui.btn(d, "secondary", 132, 30, "Save as search", function() local e = selected("under", L.under); if e then saveAs(e, e.sfx) end end)
  d.save:SetPoint("TOPLEFT", 598, -93)
  ui.tip(d.save, function()
    return QF.ahOpen and "Opens the search editor with this idea's type, slot, quality, levels and suffix filled in. Nothing is saved until you press Save. Sends nothing."
      or "Open the Auction House: the editor lives on the Snipe tab."
  end)

  -- Price gaps: the table and the detail
  P.gaps = ui.makeTable(p, { cols = { { "Item" }, { "Buy all for", 98 }, { "Relist at", 104 }, { "Listings", 70 }, { "Profit", 96 } },
    gap = 0, pad = 16, rows = 3, h = 38, icon = 30, head = 26, headFont = FONTS[12][1], nameFont = FONTS[14][2],
    cellFont = FONTS[14][2], hl = "hover", items = function() return L.gaps end,
    make = function(r)
      selFill(r)
      r.icon:SetPoint("LEFT", r, "TOPLEFT", 5, -19)
      r.name:ClearAllPoints()
      r.name:SetPoint("TOPLEFT", 42, -4)
      r.meta = ui.line(r, FONTS[12][2])
      r.meta:SetTextColor(ui.rgb(C.sec))
      r.meta:SetPoint("TOPLEFT", 42, -21)
      r.cells[3]:SetTextColor(ui.rgb(C.body))
    end,
    fill = function(r, x)
      local e, g = x.e, x.gap
      r.icon:SetTexture(C_Item.GetItemIconByID(e.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
      r.border:SetVertexColor(qcolor(e.q))
      r.name:SetTextColor(qcolor(e.q))
      fitText(r.name, ideaName(e), 296)
      r.name:SetWidth(math.min(296, r.name:GetStringWidth()))
      local ps = { e.p, e.p2, e.p3 }
      local slot = e.inv and e.inv > 0 and C_Item.GetItemInventorySlotInfo(e.inv)
      local p2 = {}
      if slot and slot ~= "" then p2[#p2 + 1] = slot end
      if e.req then p2[#p2 + 1] = "Req. " .. e.req elseif e.ilvl then p2[#p2 + 1] = "ilvl " .. e.ilvl end
      p2[#p2 + 1] = g.k .. " at " .. m(ps[1], "price") .. (g.k > 1 and ("-" .. m(ps[g.k], "price")) or "") .. ", next " .. m(g.next, "price")
      fitText(r.meta, table.concat(p2, " · "), 330)
      r.meta:SetWidth(math.max(1, math.min(r.meta:GetStringWidth(), 330)))
      r.cells[2]:SetText(m(g.buy, "price"))
      r.cells[3]:SetText(m(g.relist, "price"))
      r.cells[4]:SetText("×" .. g.k)
      r.cells[5]:SetText(ui.signed(g.profit))
      setSel(r, V.sel.gaps == x.key)
    end,
    click = function(x) V.note = nil; V.sel.gaps = x.key; refresh() end,
    tip = function(x)
      GameTooltip:SetText(ideaName(x.e) .. ": " .. gapStory(x.e, x.gap) .. " Click to see it below. Sends nothing.", 1, 1, 1, 1, true)
      return true
    end })
  P.gaps:SetPoint("TOPLEFT", 12, -160)
  P.gaps:SetWidth(736)

  local gd = ui.inset(p)
  P.gapDetail = gd
  gd:SetPoint("TOPLEFT", 12, -308)
  gd:SetSize(736, 240)
  gd.name = ui.text(gd, 14, "gold")
  gd.name:SetPoint("TOPLEFT", 12, -10)
  gd.story = ui.text(gd, 12, "body")
  gd.story:SetPoint("TOPLEFT", 12, -34)
  gd.story:SetWidth(712)
  gd.story:SetJustifyH("LEFT")
  gd.story:SetWordWrap(true)
  gd.story:SetMaxLines(2)
  gd.ladder = {}
  for i = 1, 4 do
    local l = {}
    l.tag = ui.badge(gd, "yours", 18)
    l.tag:SetPoint("TOPLEFT", 12, -(72 + (i - 1) * 20 + 1))
    l.money = ui.text(gd, 14, "white")
    l.money:SetPoint("TOPLEFT", 110, -(72 + (i - 1) * 20 + 2))
    l.note = ui.text(gd, 12, "sec")
    l.note:SetPoint("LEFT", l.money, "RIGHT", 10, 0)
    gd.ladder[i] = l
  end
  gd.sum = ui.text(gd, 12, "sec")
  gd.sum:SetPoint("TOPLEFT", 12, -158)
  gd.sum:SetWidth(712)
  gd.sum:SetJustifyH("LEFT")
  gd.snipe = ui.btn(gd, "primary", 130, 44, "Snipe it", function() local x = selected("gaps", L.gaps); if x then snipeIt(x.e, x.gap) end end)
  gd.snipe:SetPoint("TOPLEFT", 12, -184)
  ui.tip(gd.snipe, ahTip("Checks this item's live listings with its item search and gets Buy ready for the cheapest. Sends 1 search."))
  gd.note = ui.text(gd, 12, "sec")
  gd.note:SetText("Snipe it gets Buy ready for the cheapest; press it again after each buy.")
  gd.note:SetPoint("LEFT", gd.snipe, "RIGHT", 12, 0)

  -- Sells fast: the table and its bar
  P.sells = ui.makeTable(p, { cols = { { "Sells fast: type · slot · quality · required level" }, { "Typical sale", 104 },
      { "Cheapest at last scan", 140 } }, rows = 6, h = 44, icon = 30, head = 24, headFont = FONTS[12][1], cellFont = FONTS[14][2],
    hl = "hover", items = function() return L.sells end,
    make = function(r)
      selFill(r)
      r.icon:Hide(); r.border:Hide()
      r.name:ClearAllPoints()
      r.name:SetPoint("TOPLEFT", 12, -6)
      r.name:SetFontObject(FONTS[14][2])
      r.name:SetTextColor(ui.rgb(C.body))
      r.words = ui.line(r, FONTS[12][2])
      r.words:SetTextColor(ui.rgb(C.sec))
      r.words:SetPoint("TOPLEFT", 12, -25)
      r.cells[2]:SetWidth(104)
    end,
    fill = function(r, gr)
      fitText(r.name, (titleOf(gr.g)), 480)
      r.name:SetWidth(math.max(1, math.min(480, r.name:GetStringWidth())))
      fitText(r.words, gr.words, 480)
      r.cells[2]:SetText(m(gr.typical, "price"))
      local lo = cheapestOf(gr.g)
      r.cells[3]:SetText(lo and m(lo, "price") or "-")
      setSel(r, V.sel.sells == gr.g)
    end,
    click = function(gr) V.note = nil; V.sel.sells = gr.g; refresh() end,
    tip = function(gr)
      GameTooltip:SetText(titleOf(gr.g) .. ": " .. gr.words .. ". Click to see it below. Sends nothing.", 1, 1, 1, 1, true)
      return true
    end })
  P.sells:SetPoint("TOPLEFT", 12, -160)
  P.sells:SetWidth(736)
  local sb = ui.inset(p)
  P.sellsBar = sb
  sb:SetPoint("TOPLEFT", 12, -454)
  sb:SetSize(736, 94)
  sb.title = ui.text(sb, 14, "gold")
  sb.title:SetPoint("TOPLEFT", 10, -8)
  sb.search = ui.btn(sb, "secondary", 150, 30, "Search in Snipe", function() local gr = selected("sells", L.sells); if gr then searchIn(gr) end end)
  sb.search:SetPoint("TOPLEFT", 10, -40)
  ui.tip(sb.search, function()
    local gr = selected("sells", L.sells)
    if not QF.ahOpen then return ui.AH_ONLY end
    return "Runs a Snipe search for " .. (gr and (titleOf(gr.g)) or "this group") .. " (not saved). Sends 1 search."
  end)
  sb.save = ui.btn(sb, "quiet", 130, 28, "Save as search", function()
    local gr = selected("sells", L.sells)
    if gr then saveAs(parseGroup(gr.g), F.sfx ~= "0" and F.sfx or nil) end
  end)
  sb.save:SetPoint("LEFT", sb.search, "RIGHT", 10, 0)
  ui.tip(sb.save, function()
    return QF.ahOpen and "Opens the search editor with this group's type, slot, quality and levels filled in. Nothing is saved until you press Save. Sends nothing."
      or "Open the Auction House: the editor lives on the Snipe tab."
  end)

  P.card = cardOf(p)
  P.footnote = ui.text(p, 12, "sec")
  P.footnote:SetWidth(716)
  P.footnote:SetJustifyH("LEFT")
  P.footnote:SetWordWrap(true)

  -- the shared pick list (8.3)
  pick = ui.makeTable(p, { cols = { {} }, rows = 8, h = 26, hl = "hover", nameFont = FONTS[12][2],
    items = function() return pickItems end,
    make = function(r) r.name:SetPoint("LEFT", r, "TOPLEFT", 10, -13); r.name:SetWidth(180) end,
    fill = function(r, it)
      r.name:SetText(it.text)
      if it.q then r.name:SetTextColor(qcolor(it.q)) else r.name:SetTextColor(ui.rgb(it.off and C.dim or C.body)) end
    end,
    click = function(it) if not it.off then pick.apply(it.value) end end })
  pick:SetFrameStrata("DIALOG")
  pick:Hide()
  P.pick = pick

  p:SetScript("OnShow", function() closePick(); ensure(); refresh(true) end)
  p:SetScript("OnHide", function() closePick() end)
  -- the page's parts by name (the layout preview's paths and the tests read them)
  p.explainer, p.minProfit, p.views, p.atMost, p.filters, p.groupBar, p.pick = P.explainer, P.minProfit, P.views, P.atMost, fb, gb, pick
  p.groups, p.preview, p.under, p.detail, p.gaps, p.gapDetail = P.groups, P.preview, P.under, P.detail, P.gaps, P.gapDetail
  p.sells, p.sellsBar, p.card, p.footnote, p.filterRow = P.sells, P.sellsBar, P.card, P.footnote, P.filterRow
end

-- Base names arrive (for an item the scan saved no name of, GetItemInfo asked the client): the rows that showed
-- "Item 12345" fill in, and a saved search's Name text is tested on them again. A burst of names repaints once, in
-- the next frame.
local ev = CreateFrame("Frame")
local function repaint() ev:SetScript("OnUpdate", nil); if shown() then refresh(true) end end
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:SetScript("OnEvent", function(_, _, id, ok)
  if ok == false or not id or not X.groupOf[id] or X.names[id] then return end
  X.names[id] = C_Item.GetItemInfo(id)
  if not X.names[id] then return end
  local qs = searchQs()
  for _, e in ipairs(X.byId[id] or NONE) do e.fs = findsOf(e, qs) end
  for _, e in ipairs(J and J.ids and J.byId[id] or NONE) do e.fs = findsOf(e, qs) end -- a dirty run's new entries (UNIT.show)
  if shown() then ev:SetScript("OnUpdate", repaint) end
end)
QF.onAH(function() if shown() then refresh() end end)
ui.onTick[#ui.onTick + 1] = function()
  if shown() and P.card and P.card:IsShown() and P.card.scan:IsShown() then
    local label, on = scanState()
    ui.relabel(P.card.scan, label)
    P.card.scan:SetEnabled(on)
  end
end
