local _, ns = ...
local QF, Core = ns.QF, ns.Core
local ui = QF.ui

-- The Explore tab (docs/V3_EXPLORE_SPEC.md, docs/V31_SPEC.md 11-12): Steals and Search ideas from the whole last scan. A
-- time-sliced job, after Data.lua's market phases (QF.sfc, QF.sup), reads the snapshot into entries (one per item +
-- suffix name: its cheapest other listing at or under QF.fair with Some evidence or better) and the idea groups' counts;
-- the rule boxes turn the entries into steals (the one judge, QF.verdict) and the left-out, and the groups that pass
-- Core.ideaBars into search-idea cards. Everything here reads saved data and sends
-- nothing, but Check now (QF.openDeal: 1 item search), Buy (UI.lua's one Buy button) and Scan now (QF.startScan).
-- UI.lua builds the panel and calls ui.buildExplore once; a refresh only sets values.
local C, FONTS, NONE = ui.C, ui.FONTS, {}
local H3, DUR, WEAK = 3 * 3600, 2, { __mode = "k" }
local ASKS = { post = true, sold = true, expired = true, cancel = true }
local EVN = { Thin = 1, Some = 2, Solid = 3 }

-- X: the session's pass (never saved), docs/V3_EXPLORE_SPEC.md 14. state idle | running | done; entries (7.3), byId[id]
-- = its entries, names[id] = its base name, bySim[similar-items group] = { [id] = true }, dirty = { [sim group or id] =
-- true }, b (idea groups' counts, docs/V31_SPEC.md 12.2), mL / mS (the groups' listings and seen sales), held (the days
-- with a seen sale), bought.
local X = { state = "idle", entries = {}, byId = {}, names = {}, bySim = {}, dirty = {}, total = 0, done = 0, b = {}, mL = 0,
  mS = 0, held = {}, bought = {} }
QF.explore = X

local function m(c, mode) return QF.money(c, mode or "table") end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
local function cap1(s) return (s:gsub("^%l", string.upper)) end
local function ideaName(e) return (X.names[e.id] or ("Item " .. e.id)) .. (e.sfx and (" " .. e.sfx) or "") end
local function itemOf(e) return { key = tostring(e.id), sfx = e.sfx or "0", name = ideaName(e) } end -- for Price check (280)
local function factsOf(id) return QF.factsFor(id, nil, nil, true) end
local function short(name) return ((name or ""):gsub("^of the ", ""):gsub("^of ", "")) end

-- Pool words (12.3) and a search idea's group (docs/V31_SPEC.md 12.1) --------------------------------------------------
local SEARCHW = { ["W.1H"] = "1H weapons", ["W.2H"] = "2H weapons", ["W.staff"] = "Staves", ["W.ranged"] = "Ranged weapons", ["W.wand"] = "Wands" }
local poolWord = QF.poolWord

-- Uncommon: "U.<pool>.<lo>", good suffixes only; Rare: "R.<pool>.<lo>" (armor types outside TYPE_NAMES in "4.0"), any
-- suffix; Epic: "E.armor" / "E.weapons".
local function bucketOf(fx, name)
  if not (fx.class == 2 or fx.class == 4) then return nil end
  if fx.q == 4 then return fx.class == 4 and "E.armor" or "E.weapons" end
  local lo, pool = Core.reqBand10(fx.req), Core.sfxPool(fx.class, fx.sub)
  if not (lo and pool) then return nil end
  local typed = fx.class == 2 or Core.TYPE_NAMES[fx.sub] ~= nil
  if fx.q == 3 then return "R." .. (typed and pool or "4.0") .. "." .. lo end
  if fx.q ~= 2 or not typed then return nil end
  if QF.sfxClassOf(X.house, fx.class, fx.sub, name) ~= "good" then return nil end
  return "U." .. pool .. "." .. lo
end
-- A group key back to its parts: kind (U, R, E), pool (E: "armor" or "weapons"), lo, hi.
local function parseBucket(k)
  local kind, a, lo = k:match("^(%u)%.(.+)%.(%d+)$")
  if not kind then return "E", k:match("^E%.(%a+)$") end
  lo = tonumber(lo)
  return kind, a, lo, select(2, Core.reqBand10(lo))
end

-- The job (7) --------------------------------------------------------------------------------------------------
local job = CreateFrame("Frame")
local J -- the running pass: { full, phase, ... }, nil when idle
local refresh, progress -- the page (below)
local searchOf -- Add to Snipe's search for a card (below)

local function newCtx()
  local c = QF.ctx()
  c.memo = { kv = setmetatable({}, WEAK), b = setmetatable({}, WEAK) } -- this pass's own fair memo
  X.c = c
  return c
end

local function mark(set, k, id) set[k] = set[k] or {}; set[k][id] = true end

-- A group's counts on a whole pass (docs/V31_SPEC.md 12.2) from one item's names: order = decode's { name, others, mine }.
local function countGroups(fx, hk, order, c)
  local house, today, I = X.house, X.today, Core.IDEA
  local keys, s0 = QF.itemKeys(tonumber(hk), c), QF.supplyOf(house, hk) or NONE
  local net = 1 - (QF.db.opt.cut[house] or 0.05)
  local names, raw = {}, {}
  for _, r in ipairs(order) do names[r.name] = r end
  for name in pairs(keys) do names[name] = names[name] or false end -- a sold-out name too: its sales count
  for _, s in ipairs(Core.salesList(QF.db.sales[house][hk], today)) do -- raw: the cheap sales are the bargains
    local name = s.g == "0" and "0" or QF.sfxName(s.g)
    if name then raw[name] = raw[name] or {}; table.insert(raw[name], s) end
  end
  for name, r in pairs(names) do
    local k = bucketOf(fx, name)
    if k then
      local b = X.b[k]
      if not b then
        b = { key = k, L = 0, S = 0, skeys = 0, sdays = {}, flL = 0, crowdL = 0, deals = {}, items = {}, floors = {} }
        X.b[k] = b
      end
      local n, seen, S, s7 = r and (#r.others + r.mine) or 0, {}, 0, 0
      for _, o in ipairs((keys[name] or NONE).outs or NONE) do
        local d = Core.day(o.t)
        if o.out == "seen" and d > today - 14 and not seen[d .. ":" .. o.ask] then
          seen[d .. ":" .. o.ask], S = d, S + 1
          if d > today - 7 then s7 = s7 + 1 end
          b.sdays[d], X.held[d] = true, true
        end
      end
      b.L, b.S, b.skeys = b.L + n, b.S + S, b.skeys + (S > 0 and 1 or 0)
      X.mL, X.mS = X.mL + n, X.mS + S
      if s0.flooded then b.flL = b.flL + n end
      if Core.crowdedKey(fx.q, n, s7) then b.crowdL = b.crowdL + n end
      b.items[hk], b.floors[hk] = true, s0.floorR
      if r and #r.others >= I.snipeCopies then -- bargains: a seen sale well under the cheapest other copy now
        local floor = math.huge
        for _, p in ipairs(r.others) do floor = math.min(floor, p) end
        local got, keep = {}, math.floor(floor * net)
        for _, s in ipairs(raw[name] or NONE) do
          if not got[s.d .. ":" .. s.p] and s.p <= I.snipePct * floor and keep - s.p >= I.dealProfit then
            got[s.d .. ":" .. s.p] = true
            b.deals[#b.deals + 1] = { d = s.d, profit = keep - s.p }
          end
        end
      end
    end
  end
end

-- The first unit of an item: its listings by suffix name, yours marked as keysOf does; on a whole pass the groups'
-- counts.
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
  local sim = Core.simGroup(fx.class, fx.sub, fx.inv, fx.q)
  if sim then mark(X.bySim, sim, id) end
  if j.full and (fx.class == 2 or fx.class == 4) then countGroups(fx, hk, order, j.c) end
  j.cur = { hk = hk, id = id, fx = fx, names = order, i = 0 }
end

local F = {} -- maxPct, minProfit (copper): the At most and Min profit boxes
-- The boxes as the judge's rule (7.5): QF.gateWords names them At most and Min profit.
local function boxRule() return { maxPct = F.maxPct, minProfit = F.minProfit, minEv = "Some", src = "explore" } end

-- One item + suffix name (7.3): its fair value and resale at its cheapest other listing; an entry when that is a
-- candidate, judged by the one judge (QF.verdict) under the boxes: e.vd, its facts e.x, e.base and e.profit against
-- the base; e.gate0 = the first gate the boxes can't change.
local function judgeName(j, it, nm)
  local others = nm.others
  if #others == 0 then return end -- only yours
  table.sort(others) -- every part of the name merged: tokens are ascending only within one part
  if j.full then X.keys = X.keys + 1 end
  local fx, c = it.fx, j.c
  local sfx = nm.name ~= "0" and nm.name or nil
  fx.sfx = sfx
  local f = QF.fair(it.hk, it.id, c, others[1], fx)
  if not (f.v and f.ev ~= "Thin" and others[1] <= f.v) then return end
  local dep, str = QF.deposit(fx.vendor, DUR, c), f.st and f.st.str
  local o = { cut = QF.db.opt.cut[c.house], deposit = dep, str = str }
  local e = { key = it.id .. "|" .. nm.name, id = it.id, sfx = sfx, name = nm.name, parts = nm.parts, p = others[1], p2 = others[2],
    n = #others, mine = nm.mine, v = f.v, ev = f.ev, dep = dep, str = str, st = f.st, class = fx.class, sub = fx.sub, inv = fx.inv,
    q = fx.q, req = fx.req, ilvl = fx.ilvl, vendor = fx.vendor, r = f.r, rTerm = f.rTerm, rIn = f.rIn, rEv = f.rEv }
  e.gain = Core.profit(0, f.v, o)
  e.cls = QF.sfxClassOf(X.house, fx.class, fx.sub, nm.name)
  e.vd = QF.verdict(e.p, f, boxRule(), c, fx.vendor)
  local x = e.vd.x
  e.x, e.V, e.base, e.profit = x, x.V, x.base, e.vd.profit
  local mp, mn = x.maxPct, x.minProfit
  x.maxPct, x.minProfit = nil, nil
  e.gate0 = Core.stealGate(x) -- without the boxes
  x.maxPct, x.minProfit = mp, mn
  e.bucket = bucketOf(fx, nm.name)
  if j.full then X.entries[#X.entries + 1] = e end -- a dirty run's go in at its end (UNIT.show)
  j.byId[it.id] = j.byId[it.id] or {}
  table.insert(j.byId[it.id], e)
  j.new[#j.new + 1] = e
end

local UNIT = {}

function UNIT.start(j) -- a whole pass: items, show (Data.lua's market phases ran first: QF.marketReady)
  local db, house = QF.db, QF.house()
  local snap = db.snap[house]
  if X.snapT ~= snap.t or X.house ~= house then -- another snapshot: what was bought from the old one, and Buy, end here
    local V = X.V
    X.bought, V.bought, V.d, V.de, V.failed, V.buying, V.bid = {}, nil, nil, nil, nil, nil, nil
  end
  X.house, X.snapT, X.n, X.simX, X.today, X.at, X.d0 = house, snap.t, snap.n, db.opt.sim, QF.today(), QF.now(), Core.day(snap.t)
  X.entries, X.byId, X.names, X.bySim, X.dirty = {}, {}, {}, {}, {}
  X.b, X.mL, X.mS, X.held = {}, 0, 0, {}
  X.noName, X.noFacts, X.keys, X.stale = 0, 0, 0, nil
  j.snap, j.keys, j.k, j.new, j.byId = snap, {}, 0, {}, X.byId
  for hk in pairs(snap.i) do j.keys[#j.keys + 1] = hk end
  X.total, X.done = #j.keys, 0
  j.phase = "items"
end

function UNIT.dirty(j) -- the items of every dirty group again, with a fresh ctx and memo; the old rows stay till its end
  local ids = {}
  for k in pairs(X.dirty) do
    if type(k) == "number" then ids[k] = true else for id in pairs(X.bySim[k] or NONE) do ids[id] = true end end
  end
  X.dirty = {}
  j.snap, j.keys, j.k, j.new, j.byId, j.ids = QF.db.snap[X.house], {}, 0, {}, {}, ids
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
  if not hk then j.phase = "show"; return end
  decode(j, hk)
  if not j.cur and j.full then X.done = X.done + 1 end
end

function UNIT.show(j) -- the end: the refilter and repaint, alone in a frame of their own (run)
  J = nil
  job:SetScript("OnUpdate", nil)
  X.state, X.V.pin = "done", nil
  if j.ids then -- the dirty run's entries in place of its items' old ones
    local keep = {}
    for _, e in ipairs(X.entries) do if not j.ids[e.id] then keep[#keep + 1] = e end end
    for _, e in ipairs(j.new) do keep[#keep + 1] = e end
    X.entries = keep
    for id in pairs(j.ids) do X.byId[id] = j.byId[id] end
  end
  if refresh then refresh(true) end
  if next(X.dirty) then UNIT.restart("dirty") end -- events during the pass: their groups now, the rows staying
end

local function run()
  if (QF.scanState and QF.scanState().running) or (QF.jobRunning and QF.jobRunning()) then return end -- never their frame
  local led = QF.ledger and QF.ledger() -- once a frame, outside the 5 ms: its 60 s rebuild is not a unit's
  local t0, ran = debugprofilestop(), false
  while J and debugprofilestop() - t0 < 5 do
    local j = J
    if ran and j.phase == "show" then break end -- the repaint opens the next frame, not after 5 ms of units
    ran = true
    if not j.c or (led and led ~= j.c.led) then j.c = newCtx() end -- the ledger moved: a fresh c
    UNIT[j.phase](j)
  end
  if progress then progress() end
end

function UNIT.restart(kind) -- "start" (a whole pass) or "dirty"
  J = { full = kind == "start", phase = kind }
  if kind == "start" then X.state = "running" end
  job:SetScript("OnUpdate", run)
end

local function snapNow() return QF.db.snap[QF.house()] end
local function valid()
  local snap = snapNow()
  return X.state ~= "idle" and not X.stale and snap and X.snapT == snap.t and X.house == QF.house() and X.simX == QF.db.opt.sim
    and X.today == QF.today() and QF.now() - (X.at or 0) < H3
end

-- At a show: a new pass when this one no longer holds, else the dirty groups; none before the market phases end
-- (QF.onMarket starts it then).
local function ensure()
  local snap = snapNow()
  if not (snap and Core.snapFresh(snap, QF.today())) or not QF.marketReady(QF.house()) then return end
  if not valid() then return UNIT.restart("start") end
  if J then return end
  if next(X.dirty) then return UNIT.restart("dirty") end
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
QF.onMarket(function() if shown() then ensure(); refresh() end end)

-- The rule and the lists (8, 10) ----------------------------------------------------------------------------------
-- V: section, showLeft, sel[list] = the selected key, saved[card key] = the search name; d / de: Check now's request and
-- its entry; buying / failed: Buy's request; bought = { e, amt }; note: the footnote's Busy words.
local V = { section = "steals", sel = {}, saved = {} }
local L = { steals = {}, left = {}, leftSorted = {}, gates = {}, cards = {}, under = 0, rare = 0, rareSteals = 0, flips = 0 }
X.F, X.V, X.L = F, V, L -- for the tests

local function resetRule()
  local r = QF.defaultRule()
  F.maxPct, F.minProfit = r.maxPct, math.floor(r.minProfit / 10000) * 10000 -- the box shows whole gold
end

-- An entry's first gate under the boxes now: a gate before price stands; else the boxes judge it again.
local function gateOf(e)
  if e.gate0 and Core.GATE_AT[e.gate0] < Core.GATE_AT.price then return e.gate0 end
  e.x.maxPct, e.x.minProfit = F.maxPct, F.minProfit
  return Core.stealGate(e.x)
end
local function underFair(e) return e.p <= F.maxPct * e.v and e.gain - e.p >= F.minProfit end

local function sortLeft()
  local t = {}
  for i, e in ipairs(L.left) do t[i] = e end
  table.sort(t, function(a, b)
    local x, y = a.gain - a.p, b.gain - b.p
    if x ~= y then return x > y end
    return a.key < b.key
  end)
  L.leftSorted = t
end

-- The saved searches as Snipe sends them (10.5).
local function searchQs()
  local qs = {}
  for i, s in ipairs(QF.db.searches) do
    local quals = {}
    for _, q in ipairs(s.qualities or NONE) do quals[q] = true end
    qs[i] = { s = s, q = { classes = QF.searchQuery(s).itemClassFilters, qualities = quals, minLevel = s.minLevel, maxLevel = s.maxLevel } }
  end
  return qs
end

-- A group's shares of the market by day (12.2) from QF.sup, d1 - 7 .. d0; and d0, d1.
local function sharesOf(items)
  local m0, sh = QF.sup[X.house] or NONE, {}
  local d0 = m0.d0 or X.d0
  for d = (m0.d1 or d0) - 7, d0 do
    local tot = m0.tot and m0.tot[d]
    if tot and tot > 0 then
      local n = 0
      for hk in pairs(items) do local p = m0.s[hk] and m0.s[hk][d]; if p then n = n + p.n end end
      sh[d] = n / tot
    end
  end
  return sh, d0, m0.d1
end

-- Every group's bars (docs/V31_SPEC.md 12.3; its deals are its bargains and its steals now); the passing ones ranked
-- (12.4), at most 5; the closest failing ones with 20+ listings for the empty card (12.6).
local function makeCards()
  local now, B = QF.now(), {}
  local function at(k)
    local b = B[k]
    if not b then b = { key = k, U = 0, flips = 0, profits = {}, steals = {}, ev = {}, evList = {} }; B[k] = b end
    return b
  end
  local function evAdd(b, id, sfx, x) -- the card's evidence: distinct item + suffix, as Core.searchFinds reads a listing
    local k = id .. "|" .. (sfx or "0")
    if b.ev[k] then return end
    local base = X.names[id]
    b.ev[k] = true
    b.evList[#b.evList + 1] = { class = x.class, sub = x.sub, inv = x.inv, q = x.q, req = x.req, ilvl = x.ilvl, sfx = sfx,
      name = base and (base .. (sfx and (" " .. sfx) or "")) }
  end
  for _, e in ipairs(L.steals) do
    if e.bucket then
      local b = at(e.bucket)
      b.U, b.profits[#b.profits + 1] = b.U + 1, e.profit
      b.steals[#b.steals + 1] = { d = X.d0, profit = e.profit }
      evAdd(b, e.id, e.sfx, e)
    end
  end
  local oldest, n = nil, 0
  for _, f in ipairs((QF.ledger() or NONE).flips or NONE) do
    if not f.farmed and f.sellT and f.sellT >= now - 14 * 86400 and (f.house == nil or f.house == X.house) then
      oldest, n = math.min(oldest or f.sellT, f.sellT), n + 1
      local id = f.key and Core.itemIDFromKey(f.key)
      local fx = id and factsOf(id)
      local name = f.key and QF.sfxOfKey(f.key) or "0"
      local k = fx and fx.class and bucketOf(fx, name)
      if k then
        local b = at(k)
        b.flips, b.profits[#b.profits + 1] = b.flips + 1, f.profit
        evAdd(b, id, name ~= "0" and name or nil, fx)
      end
    end
  end
  L.flips = n
  local days = math.max(1, math.min(14, oldest and (now - oldest) / 86400 or 1)) -- one value for the house
  local mST = X.mL > 0 and X.mS / X.mL or 0
  local held = 0
  for _ in pairs(X.held) do held = held + 1 end
  local need = Core.needDays(held)
  local list, near, qs = {}, {}, nil
  for k, xb in pairs(X.b) do
    local b = at(k)
    local sh, d0, d1 = sharesOf(xb.items)
    local cd = { key = k, S = xb.S, skeys = xb.skeys, sdays = xb.sdays, L = xb.L, flL = xb.flL, crowdL = xb.crowdL, deals = {},
      items = xb.items, sh = sh, d0 = d0, U = b.U, flips = b.flips, days = days, mST = mST, need = need }
    for _, d in ipairs(xb.deals) do cd.deals[#cd.deals + 1] = d end
    for _, d in ipairs(b.steals) do cd.deals[#cd.deals + 1] = d end
    cd.ratio0, cd.growth0 = Core.groupTrend(sh, d0)
    if d1 then cd.ratio1, cd.growth1 = Core.groupTrend(sh, d1) end
    local fl = {}
    for _, r in pairs(xb.floors) do fl[#fl + 1] = r end
    cd.floorMed = Core.medianRaw(fl)
    local ok, fails = Core.ideaBars(cd, mST, need)
    cd.fails = fails
    if ok then
      cd.score, cd.parts = Core.ideaScore({ U = b.U, flips = b.flips, profits = b.profits, L = xb.L, S = xb.S, flL = xb.flL }, mST, days)
      qs = qs or searchQs()
      local best, by = 0, nil
      for _, q in ipairs(qs) do
        local found = 0
        for _, it in ipairs(b.evList) do if Core.searchFinds(q.s, q.q, it) then found = found + 1 end end
        local share = #b.evList > 0 and found / #b.evList or 0
        if share > best then best, by = share, q.s end
      end
      cd.cover = best >= 0.75 and { s = by, share = best } or nil
      local _, base = searchOf(cd) -- a search Add to Snipe saved from this idea, by key or by its name (ledger 284a)
      for _, s in ipairs(QF.db.searches) do
        if s.idea == k or s.name == base then cd.cover = { s = s, share = 1, idea = true }; break end
      end
      list[#list + 1] = cd
    elseif xb.L >= 20 then
      near[#near + 1] = cd
    end
  end
  table.sort(list, function(a, b)
    if (a.cover ~= nil) ~= (b.cover ~= nil) then return b.cover ~= nil end -- uncovered first
    if a.score ~= b.score then return a.score > b.score end
    if a.S ~= b.S then return a.S > b.S end
    return a.key < b.key
  end)
  table.sort(near, function(a, b)
    if #a.fails ~= #b.fails then return #a.fails < #b.fails end
    if a.S ~= b.S then return a.S > b.S end
    return a.key < b.key
  end)
  L.nearCards = { near[1], near[2], near[3] }
  local cards, keys = {}, {}
  if V.pin then -- after Add to Snipe: the same cards in the same places, so a double click saves once (10.6)
    local byKey = {}
    for _, c in ipairs(list) do byKey[c.key] = c end
    for i, c in ipairs(L.cards) do
      if not byKey[c.key] then cards = {}; break end
      cards[i] = byKey[c.key]
    end
  end
  if #cards == 0 then for i = 1, math.min(Core.IDEA.max, #list) do cards[i] = list[i] end end
  for i, c in ipairs(cards) do keys[i] = c.key end
  table.sort(keys)
  local sig = table.concat(keys, ",")
  if sig ~= L.sig then V.saved = {} end -- Add to Snipe's Saved lasts until the cards change
  L.cards, L.sig = cards, sig
end

-- Steals, the left-out and their counts, the cards (8.3, 8.5, 10).
local function refilter()
  local steals, left, gates, rareGates = {}, {}, {}, {}
  local rare, rareSteals, ruleOnly = 0, 0, 0
  for _, e in ipairs(X.entries) do
    if not X.bought[e.key] then
      local g = gateOf(e)
      e.gate = g
      local under = not g or underFair(e)
      if not g then steals[#steals + 1] = e
      elseif under then left[#left + 1] = e; gates[g] = (gates[g] or 0) + 1
      elseif e.p <= e.v and e.gain >= e.p then ruleOnly = ruleOnly + 1 end -- under fair, kept out by the boxes alone
      if under and (e.q or 0) >= 3 then
        rare, rareSteals = rare + 1, rareSteals + (g and 0 or 1)
        if g then rareGates[g] = (rareGates[g] or 0) + 1 end
      end
    end
  end
  table.sort(steals, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return a.key < b.key
  end)
  L.steals, L.left, L.gates, L.under, L.rare, L.rareSteals = steals, left, gates, #steals + #left, rare, rareSteals
  L.rareGates, L.ruleOnly = rareGates, ruleOnly
  -- near misses (docs/V31_SPEC.md 11.4): past reading .. unknown, a sale value or a deal on the resale, some profit
  local near, mp = {}, F.maxPct > 0 and F.maxPct or 1
  for _, e in ipairs(left) do
    e.x.maxPct, e.x.minProfit = F.maxPct, F.minProfit
    local all = Core.stealGate(e.x, true)
    if Core.GATE_AT[all[1]] > Core.GATE_AT.unknown and e.r and (e.profit or 0) > 0
      and (e.V or (e.p <= mp * e.r and e.profit >= F.minProfit)) then
      e.fails, near[#near + 1] = all, e
    end
  end
  table.sort(near, function(a, b)
    if #a.fails ~= #b.fails then return #a.fails < #b.fails end
    if a.profit ~= b.profit then return a.profit > b.profit end
    return a.key < b.key
  end)
  L.near = { near[1], near[2], near[3] }
  if V.showLeft then sortLeft() else L.leftSorted = left end
  makeCards()
end

-- Words ------------------------------------------------------------------------------------------------------------
local function reasonOf(e) return QF.resaleWords(e.x, e.rTerm, e.rIn) end
local function poolOf(e) return Core.sfxPool(e.class, e.sub) end
-- An entry's gate in words (docs/V31_SPEC.md 14.1): the row's word form, or long (the strip, the tooltips).
local function gateWords(e, gate, long) return QF.gateWords(gate, e.x, boxRule(), long and "long" or "word") end
-- Gate counts in words (14.3), in C.GATES order: evidence and known add up, so do price and profit.
local COUNTW = { { { "reading" }, "still reading your last scan" }, { { "vendor" }, "at the vendor price" },
  { { "suffix" }, "with a bad, average or no suffix" }, { { "unknown" }, "with too little suffix data" },
  { { "evidence", "known" }, "with too little data" }, { { "price", "profit" }, "not cheap against resale" },
  { { "listed" }, "with too many copies listed" }, { { "flooded" }, "flooded" }, { { "growing" }, "with supply growing" },
  { { "sliding" }, "with prices sliding" }, { { "yours" }, "where yours did not sell" } }
local function countsOf(g)
  local p = {}
  for _, c in ipairs(COUNTW) do
    local n = 0
    for _, k in ipairs(c[1]) do n = n + (g[k] or 0) end
    if n > 0 then p[#p + 1] = n .. " " .. c[2] end
  end
  return table.concat(p, ", ")
end
-- Every failing gate's word form once, joined (the near misses).
local function failWords(e)
  local p, seen = {}, {}
  for _, g in ipairs(e.fails) do
    local w = gateWords(e, g)
    if not seen[w] then seen[w], p[#p + 1] = true, w end
  end
  return table.concat(p, ", ")
end
local function gateCounts() return countsOf(L.gates) end
local function rareLine()
  if L.rare == 0 then return nil end
  local left = countsOf(L.rareGates or NONE)
  return "Rare and Epic: " .. L.rare .. " underpriced in this scan, " .. plural(L.rareSteals, "steal")
    .. (left ~= "" and (" (left out: " .. left .. ")") or "") .. "."
end
local function supplyWords(ratio) return ratio and ("supply %.1fx usual"):format(ratio) or "supply: too few days of data" end
local function priceWords(r)
  if not r then return nil end
  local pct = math.floor(math.abs(1 - r) * 100 + 0.5)
  return pct == 0 and "prices as usual" or ("prices " .. pct .. "% " .. (r < 1 and "under" or "over") .. " usual")
end
-- The saturation line of a steal (12.1): its supply on d0 and its low now against the usual lows.
local function satOf(e)
  local p = { e.n .. " listed", supplyWords(e.x.s0.ratio) }
  p[#p + 1] = priceWords(e.x.slide0)
  return table.concat(p, " · ")
end

-- The type words of an item: "Leather chests", "Two-Handed Swords".
local function kindWords(class, sub, inv)
  local NOUNS, TN = ui.NOUNS, Core.TYPE_NAMES
  if class == 4 then
    if sub == 6 then return "Shields" end
    if TN[sub] and sub ~= 0 then return NOUNS[inv] and (TN[sub] .. " " .. NOUNS[inv]) or (TN[sub] .. " armor") end
    if sub == 0 then return NOUNS[inv] and cap1(NOUNS[inv]) or "Other armor" end
    local n = C_Item.GetItemSubClassInfo(4, sub)
    return n and n ~= "" and n or "Other armor"
  elseif class == 2 then
    local n = C_Item.GetItemSubClassInfo(2, sub)
    return n and n ~= "" and n or "Weapons"
  end
  return class == 9 and "Recipes" or "Other items"
end
-- The strip's meta line: slot · Req. N (ilvl N) · the type words in lower case (only the armor type after a slot) · the
-- suffix's class.
local CLASSW = { good = "good suffix", mid = "average suffix", horrible = "bad suffix" }
local function metaOf(e)
  local p = {}
  local slot = e.inv and e.inv > 0 and C_Item.GetItemInventorySlotInfo(e.inv)
  slot = slot ~= "" and slot or nil
  if slot then p[#p + 1] = slot end
  if e.req then p[#p + 1] = "Req. " .. e.req elseif e.ilvl then p[#p + 1] = "ilvl " .. e.ilvl end
  local tn = e.class == 4 and e.sub ~= 0 and e.sub ~= 6 and Core.TYPE_NAMES[e.sub]
  p[#p + 1] = (slot and tn or kindWords(e.class, e.sub, e.inv)):lower() -- "Chest · Req. 31 · mail", never "mail chests" after it
  p[#p + 1] = CLASSW[e.cls]
  return table.concat(p, " · ")
end

-- A pool's good suffix names, best first (sale ratio, then factor, then name).
local function goodNames(pool)
  local m0 = QF.sfc[X.house]
  local cls, why, t = m0 and m0.cls[pool] or NONE, m0 and m0.why[pool] or NONE, {}
  for name, c in pairs(cls) do if c == "good" then t[#t + 1] = name end end
  table.sort(t, function(a, b)
    local x, y = why[a] or NONE, why[b] or NONE
    local sa, sb = (x.ns or 0) >= 5 and x.sr or 0, (y.ns or 0) >= 5 and y.sr or 0 -- a sale ratio counts from 5 sales, as the class
    if sa ~= sb then return sa > sb end
    if (x.factor or 0) ~= (y.factor or 0) then return (x.factor or 0) > (y.factor or 0) end
    return a < b
  end)
  return t
end
local function cardName(k)
  local kind, a, lo, hi = parseBucket(k)
  if kind == "E" then return "Epic " .. a end
  if kind == "R" then return "Rare " .. poolWord(a) .. " " .. lo .. "-" .. hi end
  return cap1(poolWord(a)) .. " " .. lo .. "-" .. hi .. " · good suffixes"
end
local function cardSat(cd)
  local p, fl = {}, cd.L > 0 and cd.flL / cd.L or 0
  if fl >= 0.1 then p[#p + 1] = math.floor(fl * 100 + 0.5) .. "% on flooded items" end
  p[#p + 1] = supplyWords(cd.ratio0)
  p[#p + 1] = priceWords(cd.floorMed)
  return table.concat(p, " · ")
end
local function dealDays(cd)
  local t, n = {}, 0
  for _, d in ipairs(cd.deals) do if not t[d.d] then t[d.d], n = true, n + 1 end end
  return n
end
local function sellsAs(cd) return ("sells %.1fx as fast as the market"):format(cd.L > 0 and cd.mST > 0 and cd.S / cd.L / cd.mST or 0) end
local function cardReason(cd)
  local ps = {}
  for i, d in ipairs(cd.deals) do ps[i] = d.profit end
  local p = { plural(cd.S, "sale") .. " seen on " .. plural(cd.skeys, "item"), "bargains on " .. plural(dealDays(cd), "day")
    .. ", typical " .. m(math.floor((Core.medianRaw(ps) or 0) / 100) * 100, "price"), sellsAs(cd) }
  if cd.flips > 0 then p[#p + 1] = plural(cd.flips, "flip") .. " in " .. plural(math.floor(cd.days + 0.5), "day") end
  if cd.U > 0 then p[#p + 1] = plural(cd.U, "steal") .. " now" end
  return table.concat(p, " · ")
end
-- A failing bar in words (14.4).
local function barWords(cd, bar)
  local I = Core.IDEA
  if bar == "sales" then
    if cd.S < I.S or cd.skeys < I.keys then
      return plural(cd.S, "sale") .. " seen on " .. plural(cd.skeys, "item") .. " (" .. I.S .. " on " .. I.keys .. " needed)"
    end
    local n = 0
    for _ in pairs(cd.sdays) do n = n + 1 end
    return "sales on " .. plural(n, "day") .. " (" .. cd.need .. " needed)"
  end
  if bar == "sellthrough" then return sellsAs(cd) end
  if bar == "deals" then
    local dd = dealDays(cd)
    if #cd.deals < I.deals or dd < I.dealDays then
      return plural(#cd.deals, "bargain") .. ", on " .. plural(dd, "day") .. " (" .. I.deals .. " on " .. I.dealDays .. " days needed)"
    end
    return "bargains worth under " .. Core.goldText(I.dealProfit)
  end
  if bar == "flooded" then return math.floor(cd.flL / cd.L * 100 + 0.5) .. "% of its listings flooded" end
  if bar == "supply" then return supplyWords(math.max(cd.ratio0 or 0, cd.ratio1 or 0)) end
  if bar == "growing" then return "supply growing" end
  if bar == "sliding" then return "prices sliding" end
  return math.floor(cd.crowdL / cd.L * 100 + 0.5) .. "% of listings on crowded items"
end
local function cardSuffixes(cd)
  local kind, pool = parseBucket(cd.key)
  if kind ~= "U" then return "Any suffix" end
  local names, t = goodNames(pool), {}
  for i = 1, math.min(4, #names) do t[i] = short(names[i]) end
  return "Suffixes: " .. table.concat(t, ", ") .. (#names > 4 and (" +" .. (#names - 4)) or "")
end

-- Actions ---------------------------------------------------------------------------------------------------------
local function busy(why) V.note = why; refresh() end

-- The live re-judge (9.3): the entry at the live unit price, its live next copy units[2]; reads only.
local function judgeLive(e, unit, units, at)
  local fx = factsOf(e.id)
  fx.sfx = e.sfx
  local c = QF.ctx()
  local f = QF.fair(tostring(e.id), e.id, c, unit, fx)
  local jd = { unit = unit, units = units, at = at or GetTime() } -- at: when the answer came
  e.judged = jd
  if not f.rIn then jd.gate = "evidence"; return false end
  local t = {}
  for k, v in pairs(f.rIn) do t[k] = v end
  t.next = units[2]
  if t.mine then t.next = math.min(t.next or math.huge, t.mine) end
  local r, term = Core.resale(t)
  jd.vd = QF.verdict(unit, f, boxRule(), c, fx.vendor, r) -- only price, profit and the next copy are live
  jd.r, jd.base, jd.term, jd.t, jd.profit, jd.gate = r, jd.vd.x.base, term, t, jd.vd.profit, jd.vd.gate
  return jd.gate == nil
end
local function judgedOf(e) return V.de and V.de.key == e.key and V.de.judged or nil end

-- Check now (9.2): one item search on the steal's own key (QF.searchKey: id:ilvl:suffixId:0, the key Snipe's row
-- would carry; a suffix not learned yet: every variant), Buy armed for this suffix only.
local function checkNow(e)
  V.note = nil
  if not e or V.showLeft or not QF.ahOpen then return end
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then return busy("Busy: press again") end
  local k, sell = QF.searchKey(e.id, e.sfx or "0", e.ilvl)
  if not k then return busy("Item info loading: press again") end
  local info = C_AuctionHouse.GetItemKeyInfo(k)
  if info and info.isCommodity then return busy("A commodity: buy it in Blizzard's Buy tab.") end
  local c = QF.ctx()
  local fx = factsOf(e.id)
  fx.sfx = e.sfx
  local f = QF.fair(tostring(e.id), e.id, c, e.p, fx)
  local s = { name = "Explore", maxPct = F.maxPct, minProfit = F.minProfit, minEv = "Some", vendor = false, sim = c.simX, suffixes = {},
    qualities = {}, classes = {}, text = "", ilvlMin = 0, ilvlMax = 0 }
  local slot = e.inv and e.inv > 0 and C_Item.GetItemInventorySlotInfo(e.inv)
  local d = { row = { itemKey = k, key = Core.itemKeyString(k), min = e.p, qty = e.n }, sell = sell, id = e.id, key = tostring(e.id),
    onlySfx = e.sfx or "0", sfx = e.sfx, from = "explore", at = GetTime(), name = ideaName(e), quality = e.q, search = s, f = f,
    v = QF.verdict(e.p, f, QF.ruleOf(s), c, fx.vendor), st = f.st, slot = slot ~= "" and slot or nil, req = e.req, ilvl = e.ilvl,
    vendor = fx.vendor, vAt = e.p, ekey = e.key, judge = function(unit, units) return judgeLive(e, unit, units) end }
  V.d, V.de, V.failed, e.judged = d, e, nil, nil
  QF.openDeal(d)
end

-- Is Buy armed (or about to be) for the steal on screen? A pure read: Buy's OnClick and PostClick test it.
local function mine() return V.d ~= nil and QF.snipe.opened == V.d and V.sel.steals == V.d.ekey end

-- The rule boxes changed: Check now's live answer is judged again at its live price (reads only). An armed Buy that
-- fails is disarmed; a verdict that now passes says so (statusOf), and only a new Check now arms Buy.
local function rejudge()
  local st, e = QF.snipe, V.de
  local jd = e and e.judged
  if not (V.d and st.opened == V.d and jd) then return end
  if not judgeLive(e, jd.unit, jd.units, jd.at) and st.target then
    st.target, st.status = nil, "notdeal"
    QF.fire(QF.onTarget)
  end
end

-- Add to Snipe and Edit first (10.6, 10.7): the card's search table.
local function freeName(base)
  local taken = {}
  for _, s in ipairs(QF.db.searches) do taken[s.name] = true end
  if not taken[base] then return base end
  local i = 2
  while taken[base .. " " .. i] do i = i + 1 end
  return base .. " " .. i
end
searchOf = function(cd)
  local s = ui.blank()
  local kind, a, lo, hi = parseBucket(cd.key)
  local name
  if kind == "E" then
    s.classes, s.qualities, name = { a == "armor" and 4 or 2 }, { 4 }, "Epic " .. a
  else -- one armor type (Rare "4.0": jewelry & other) or one weapon role
    local sub = a:match("^4%.(%d+)$")
    if sub then
      s.classes = { 4, { class = 4, sub = tonumber(sub) } }
      name = Core.TYPE_NAMES[tonumber(sub)]
    else
      local role, subs = a:match("^W%.(.+)$"), {}
      for x, r in pairs(Core.WEAPON_ROLE) do if r == role then subs[#subs + 1] = x end end
      table.sort(subs)
      s.classes = {}
      for i, x in ipairs(subs) do s.classes[i] = { class = 2, sub = x } end
      name = SEARCHW[a] or a -- a key no pass makes still names (the cover reads it for every card)
    end
    if kind == "R" then
      s.qualities, name = { 3 }, "Rare " .. name:lower() .. " " .. lo .. "-" .. hi
    else
      name = name .. " " .. lo .. "-" .. hi .. " good suffixes"
      s.qualities, s.suffixes = { 2 }, goodNames(a)
      table.sort(s.suffixes)
    end
  end
  s.minLevel, s.maxLevel = lo or 0, hi or 0
  s.maxPct, s.minProfit, s.minEv, s.sim = F.maxPct, F.minProfit, "Some", QF.db.opt.sim
  s.name = freeName(name)
  return s, name
end
local function addToSnipe(cd)
  V.note = nil
  if not cd or V.saved[cd.key] or (cd.cover and cd.cover.idea) then return end
  local s = searchOf(cd)
  s.idea = cd.key -- so the card stays covered after a reload (ledger 284a)
  table.insert(QF.db.searches, s)
  V.saved[cd.key] = s.name
  V.pin = true -- until the next pass or a rule box change
  refilter()
  refresh()
end
local function editFirst(cd)
  V.note = nil
  if not cd or not QF.ahOpen then return end
  ui.newSearch(searchOf(cd), "From Explore: check it, then Save. Nothing is kept until you do.")
end

-- The page (13) -----------------------------------------------------------------------------------------------------
local P = {} -- the page's parts

-- The selected row of the list shown (the first when none), or the steal just bought, or the one Check now looked up
-- (its live answer judges its group again, which can take it off the list: the strip stays on it).
local function current()
  local list, k = V.showLeft and L.leftSorted or L.steals, V.showLeft and "left" or "steals"
  for _, e in ipairs(list) do if e.key == V.sel[k] then return e end end
  if not V.showLeft and V.bought and V.bought.e.key == V.sel.steals then return V.bought.e end
  if not V.showLeft and V.de and V.de.key == V.sel.steals and QF.snipe.opened == V.d then return V.de end
  local first = list[1]
  V.sel[k] = first and first.key
  return first
end

local function sendsNothing(t) return t .. " Sends nothing." end
local function ahTip(t) return function() return QF.ahOpen and t or ui.AH_ONLY end end
local function qcolor(q) local c = ITEM_QUALITY_COLORS[q]; return c and c.r or 1, c and c.g or 1, c and c.b or 1 end
local function scanAgo() return ui.ago(math.max(0, QF.now() - (X.snapT or QF.now()))) end

-- Text that fits w px, cut with "..." by whole characters (the font string itself never truncates). A tail (a suffix
-- name) stays whole after the "..." while it fits on its own.
local function fitText(fs, t, w, tail)
  tail = tail or ""
  fs:SetText(t .. tail)
  if fs:GetStringWidth() <= w then return end
  local s = t
  while #s > 0 do
    repeat s = s:sub(1, -2) until not s:find("[\128-\191]$")
    s = s:gsub("[\192-\255]$", "")
    fs:SetText(s .. "..." .. tail)
    if fs:GetStringWidth() <= w then return end
  end
  if tail ~= "" then return fitText(fs, t .. tail, w) end
end
-- One line of a name and its badges: the name cut so the badges after it stay whole, keeping at least keep px; badges
-- that still don't fit drop in drop order. Returns the name's width.
local function fitLine(fs, t, badges, room, drop, keep, tail)
  local function sum()
    local w = 0
    for _, b in ipairs(badges) do if b.on then w = w + 6 + b:GetWidth() end end
    return w
  end
  for _, k in ipairs(drop) do
    if (keep or 160) + sum() <= room then break end
    for _, b in ipairs(badges) do if b.kind == k and b.on then b.on = false end end
  end
  fitText(fs, t, room - sum(), tail)
  local w = math.min(fs:GetStringWidth(), room - sum())
  fs:SetWidth(math.max(1, w))
  return w
end
local function placeBadges(r, badges, x, y)
  for _, b in ipairs(badges) do
    b:SetShown(b.on)
    if b.on then
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", r, "TOPLEFT", x, y)
      x = x + b:GetWidth() + 6
    end
  end
end
local function cut(fs, t, w) fitText(fs, t, w); fs:SetWidth(math.max(1, math.min(fs:GetStringWidth(), w))) end

local function numBox(parent, w, lo, hi, get, set)
  local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  eb:SetAutoFocus(false)
  eb:SetSize(w, 24)
  eb:SetFontObject(FONTS[14][2])
  eb:SetJustifyH("CENTER")
  local function commit(self)
    local v = tonumber(self:GetText():match("^%s*(.-)%s*$"))
    if v and v == math.floor(v) and v >= lo and v <= hi then set(v) end
    self:SetText(tostring(get()))
    V.note = nil -- "Busy: press again" lasts until the next click
    V.pin = nil
    refilter()
    rejudge()
    refresh()
  end
  eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end) -- ClearFocus fires OnEditFocusLost: one commit
  eb:SetScript("OnEditFocusLost", commit)
  eb.sync = function(self) if not self:HasFocus() then self:SetText(tostring(get())) end end
  return eb
end

-- Badges on a steal row (12.1), in display order. The whole name comes first: badges drop for it in the order quality,
-- N listed (the strip says it too), Good suffix (the strip's meta line too).
local BADGE = { { "good", "vendor" }, { "rare", "rare" }, { "epic", "epic" }, { "crowd", "crowd" } }
local DROP = { "rare", "epic", "crowd", "good" }
local function goodTip(e)
  local pool = poolOf(e)
  local m0 = QF.sfc[X.house]
  local w = pool and m0 and m0.why[pool] and m0.why[pool][e.sfx]
  local head = cap1(e.sfx) .. " sells well on " .. poolWord(pool) .. ": "
  if w and w.ns >= 5 and w.sr then return head .. ("%.1fx the item's usual price (%s)."):format(w.sr, plural(w.ns, "sale")) end
  if w and w.factor then return head .. ("asks run %.1fx the item's usual price (%s)."):format(w.factor, plural(w.nf, "listing")) end
  return head .. "a good suffix."
end
local function badgeTips(e)
  local on, words, tips = {}, {}, {}
  on.good, words.good = e.cls == "good", "Good suffix"
  tips.good = on.good and goodTip(e)
  on.rare, words.rare, tips.rare = e.q == 3, "Rare", "A Rare item: judged on its price; any suffix but a bad one."
  on.epic, words.epic, tips.epic = e.q == 4, "Epic", "An Epic item: judged on its price; any suffix but a bad one."
  on.crowd, words.crowd = e.n >= 2, e.n .. " listed"
  tips.crowd = e.n .. " listed by other sellers at your last scan, from " .. m(e.p, "price") .. ". More copies at once can be slow to resell."
  return on, words, tips
end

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

-- A state card in place of the section area (13.2), y top to bottom; near = up to 3 near misses { line 1, line 2, line
-- 1's tail } after "Closest:" (docs/V31_SPEC.md 11.4, 12.6), each line cut, never wrapped, line 2 whole in its tooltip;
-- extra (the Rare and Epic line) goes after the body while it leaves room for them.
local function showCard(title, body, scan, top, bottom, near, extra)
  local c = P.card
  c:ClearAllPoints()
  c:SetPoint("TOPLEFT", 12, -top)
  c:SetSize(736, bottom - top)
  c.title:SetText(title)
  near = near or NONE
  local tail = #near > 0 and "\nClosest:" or ""
  c.body:SetText((body or "") .. (extra and ("\n" .. extra) or "") .. tail)
  if extra and 48 + c.body:GetStringHeight() + 34 * #near > bottom - top - 8 then c.body:SetText((body or "") .. tail) end
  for i, r in ipairs(c.near) do
    local x = near[i]
    r:SetShown(x ~= nil)
    if x then
      r:SetPoint("TOPLEFT", c.body, "BOTTOMLEFT", 0, -4 - 34 * (i - 1))
      fitText(r.l1, x[1], 688, x[3])
      fitText(r.l2, x[2], 676)
      r.tipText, r.item = x[2], x[4] -- a steal's near miss: its item (280, 281); an idea's: none
    end
  end
  c.scan:SetShown(scan == true)
  c:Show()
end

local function scanState() -- Scan now's label and whether it may send
  local sc = QF.scanState()
  local left = sc.nextIn or 0
  return sc.running and "Scanning..." or (QF.ahOpen and left > 0) and ("Next scan in %d:%02d"):format(math.floor(left / 60), left % 60)
    or "Scan now", QF.ahOpen and not sc.running and left <= 0
end

-- The explainer and the card while a whole pass runs: set from the job each frame while shown.
progress = function()
  if not shown() or not P.explainer or X.state ~= "running" then return end
  local pct = X.total > 0 and math.floor(X.done / X.total * 100) or 0
  fitText(P.explainer, "Reading your last scan: " .. pct .. "%. Sends nothing.", 590)
  showCard("Reading your last scan", pct .. "%. It sends nothing; steals and ideas show when it ends.", false, 128, 566)
end

-- The detail strip's status (9.5); before a Check now it says how to buy (ledger 283).
local LOOKUP = "Check now looks it up: 1 search.\nAt Ready to buy, press Buy (1 purchase)."
local function statusOf(e)
  local st = QF.snipe
  if V.bought and V.bought.e == e then
    return "Bought for " .. m(V.bought.amt, "price") .. "." .. (V.bought.logged and " It is in your Ledger." or "")
  end
  if not (V.d and V.d.ekey == e.key) then return LOOKUP end
  if V.buying == V.d and ui.pending() then return "Buying..." end
  if V.failed == V.d then return "The purchase did not go through. Check now again." end
  if st.opened ~= V.d then return LOOKUP end
  if st.status == "target" then -- as fresh as paintBuy's Buy
    if not st.target then return LOOKUP end
    return GetTime() - st.target.t <= 120 and "Ready to buy" or "Check now again: the live price is over 2 minutes old."
  end
  local words = ui.STATUS[st.status] or ""
  local jd = judgedOf(e)
  local judged = (st.status == "notdeal" or st.status == "gone") and jd
  if judged and not jd.gate then return "Passes your new rule: Check now again." end -- the boxes changed since the answer
  if judged then
    local g, why = jd.gate, nil
    if g == "price" or g == "profit" then
      if jd.term == "next" and jd.t.next ~= (e.rIn and e.rIn.next) then why = "Its next copy now lists at " .. m(jd.t.next, "price") .. "."
      elseif jd.term ~= e.rTerm then why = cap1(QF.termWords(jd.term, jd.t)) .. "."
      elseif g == "price" then why = "It is now " .. (Core.band(jd.unit, jd.base)) .. "% of resale."
      else why = "Only " .. QF.money(jd.profit, "signed") .. " profit at the live price." end
    else why = cap1(QF.gateWords(g, jd.vd and jd.vd.x or e.x, boxRule(), "long")) .. "." end
    words = words .. "\n" .. why
  end
  return words
end

-- The detail strip (9.1): a selected steal, a left-out row, or the steal just bought.
local function paintStrip(e)
  local s = P.strip
  s:SetShown(e ~= nil)
  if not e then return end
  local left = V.showLeft
  local bought = V.bought and V.bought.e == e
  s.name:SetTextColor(qcolor(e.q))
  cut(s.name, ideaName(e), 428)
  cut(s.meta, metaOf(e), 428)
  local jd = judgedOf(e)
  local live = not left and not bought and V.d and V.d.ekey == e.key and QF.snipe.opened == V.d and jd and jd.base
    and GetTime() - jd.at <= 120 -- Check now's answer, armed or not, while a Buy could still use it
  local r, p, profit = e.base, e.p, e.profit -- against the base: the sale value, else the resale
  if live then r, p, profit = jd.base, jd.unit, jd.profit end
  local cutPct = math.floor((QF.db.opt.cut[X.house] or 0.05) * 100 + 0.5)
  if live then
    s.resale:SetText("Live price " .. m(p, "price") .. (p ~= e.p and (" (was " .. m(e.p, "price") .. ")") or "") .. " · resale " .. m(r, "price"))
    s.pips:Hide(); s.ev:SetText("")
  elseif r then
    s.resale:SetText("Resale " .. m(r, "price"))
    s.pips:Show(); s.pips:set(EVN[e.rEv]); s.ev:SetText((e.rEv or "") .. " evidence")
  else
    s.resale:SetText("Resale -"); s.pips:Hide(); s.ev:SetText("")
  end
  local why = cap1((live and QF.resaleWords(jd.vd.x, jd.term, jd.t)) or reasonOf(e)) .. "."
  if (live and jd.term or e.rTerm) ~= "fair" then why = why .. " Fair value " .. m(e.v, "price") .. "." end
  if r and not ((live and jd.t) or e.rIn or NONE).sale then why = why .. " No sales seen: from listings only." end
  s.why:SetText(why)
  s.profit:SetText(r and ("About " .. QF.money(profit, "signed") .. " profit after the " .. cutPct .. "% cut, at "
    .. (Core.band(p, r)) .. "% of resale.") or "")
  cut(s.sat, satOf(e), 428)
  local act = not left and not bought
  s.check:SetShown(act)
  P.buy:SetShown(act)
  s.note:SetShown(act)
  s.check:SetEnabled(QF.ahOpen == true)
  s.status:SetText(left and ("Left out: " .. gateWords(e, e.gate, true) .. ".") or statusOf(e))
  ui.paintBuy(P.buy)
end

local function paintSection(running)
  P.sections:set(V.section == "steals" and 1 or 2)
  local counts = { running and "-" or tostring(#L.steals), running and "-" or tostring(#L.cards) }
  for i, b in ipairs(P.sections.parts) do b.count:SetText(counts[i]) end
  P.atMost:sync(); P.minProfit:sync()
end

local function footnote()
  local f = P.footnote
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", 12, -574)
  if V.note then
    f:SetText("|cff" .. C.warn .. V.note .. "|r")
  elseif V.section == "steals" and V.showLeft then
    f:SetText("Left out of Steals, with the reason for each, from your last scan, " .. scanAgo() .. ". Sends nothing.")
  elseif V.section == "steals" then
    f:SetText("From your last scan, " .. scanAgo() .. ": some may have sold."
      .. (#L.steals > 0 and " To buy: Check now (1 search), then Buy (1 purchase) at Ready to buy." or ""))
  else
    f:SetText("Built from the sales and listings in your last scans; your flips only rank them. Add to Snipe saves a search; "
      .. "it sends nothing.")
  end
  f:Show()
end

local function paintCards()
  for i, c in ipairs(P.cards) do
    local cd = L.cards[i]
    c:SetShown(cd ~= nil)
    c.cd = cd
    if cd then
      local covered = cd.cover ~= nil or V.saved[cd.key] ~= nil
      c.badges[1].on = covered
      if covered then c.badges[1]:set("In your searches", nil) end
      local w = fitLine(c.name, cardName(cd.key), c.badges, 468, { "cover" }, 200)
      placeBadges(c, c.badges, 12 + w + 6, -6)
      cut(c.sat, cardSat(cd), 468)
      local saved = V.saved[cd.key]
      local idea = not saved and cd.cover and cd.cover.idea and cd.cover.s.name -- saved before: Add to Snipe stays off
      local wide = (saved or idea) and 468 or 712 -- under the buttons the whole width, but beside the Saved note
      cut(c.reason, cardReason(cd), wide)
      cut(c.sfx, cardSuffixes(cd), wide)
      ui.relabel(c.add, (saved or idea) and "Saved" or "Add to Snipe")
      c.add:SetEnabled(not (saved or idea))
      c.edit:SetEnabled(QF.ahOpen == true)
      c.note:SetText(saved and ('Saved "' .. saved .. '" to Snipe. Sent nothing.') or idea and ('In Snipe as "' .. idea .. '".') or "")
    end
  end
end

local function hideSections()
  for _, k in ipairs({ "steals", "leftLink", "strip", "card", "footnote" }) do P[k]:Hide() end
  for _, c in ipairs(P.cards) do c:Hide() end
end

refresh = function(fresh)
  if not shown() then return end
  if fresh then refilter() end
  local snap = snapNow()
  hideSections()
  local label, on = scanState()
  ui.relabel(P.card.scan, label)
  P.card.scan:SetEnabled(on)
  local noRows = not snap or not Core.snapFresh(snap, QF.today())
  for _, k in ipairs({ "sections", "atMost", "atMostL", "atMostR", "minProfit", "minProfitL", "coin" }) do P[k]:SetShown(not noRows) end
  if not snap then
    P.explainer:SetText("No scan yet: Explore finds steals and search ideas in your last full scan.")
    return showCard("Explore needs a scan", "QuickFlips finds flips in a full scan of the Auction House, and you haven't scanned "
      .. "yet. Scan now: about a minute, and it can run once every 15 minutes.", true, 94, 566)
  end
  if noRows then
    local n = QF.today() - Core.day(snap.t)
    P.explainer:SetText("Your last scan is from " .. n .. " days ago: Explore needs one from today or the 2 days before.")
    return showCard("Your last scan is too old", "Your last scan is from " .. n .. " days ago. Gear prices need a scan from today "
      .. "or the 2 days before, so Explore waits for a new one. Scan now: about a minute.", true, 94, 566)
  end
  local running = X.state ~= "done"
  paintSection(running)
  if running then
    if X.state == "running" then return progress() end
    P.explainer:SetText("Reading your last scan. Sends nothing.")
    return showCard("Reading your last scan", "It sends nothing; steals and ideas show when it ends.", false, 128, 566)
  end
  fitText(P.explainer, "Steals and search ideas from your last scan of " .. ui.num(X.n or 0) .. " listings, " .. scanAgo() .. ".", 590)
  footnote()
  if V.section == "ideas" then
    if #L.cards == 0 then
      local near = {}
      for i, cd in ipairs(L.nearCards or NONE) do
        local w = {}
        for k, bar in ipairs(cd.fails) do w[k] = barWords(cd, bar) end
        near[i] = { cardName(cd.key), table.concat(w, ", ") }
      end
      return showCard("No search ideas yet", "An idea needs sales on many items of one group, bargains on 2 different days and a "
        .. "calm market. None qualifies in your last scans. Your flips only rank ideas that qualify.", false, 128, 560, near)
    end
    return paintCards()
  end
  P.leftLink:SetShown(#L.left > 0 or V.showLeft == true)
  ui.relabel(P.leftLink, V.showLeft and ("Back to the steals (" .. #L.steals .. ")") or ("Show the ones left out (" .. #L.left .. ")"))
  if not V.showLeft and #L.steals == 0 then
    local rl = rareLine()
    if L.under > 0 then
      local near = {}
      for i, x in ipairs(L.near or NONE) do
        near[i] = { ideaName(x), failWords(x), " · " .. m(x.p, "price") .. " · " .. QF.money(x.profit, "signed") .. " at resale",
          itemOf(x) }
      end
      showCard("No steals in your last scan right now", "All " .. L.under .. " underpriced listings were left out: " .. gateCounts()
        .. ". Show the ones left out to see why.", false, 128, 382, near, rl)
    elseif (L.ruleOnly or 0) > 0 then -- the boxes keep them out: loosening them helps, scanning doesn't
      showCard("No steals in your last scan right now", plural(L.ruleOnly, "listing") .. " under fair value, none at At most "
        .. math.floor(F.maxPct * 100 + 0.5) .. "% and Min profit " .. math.floor(F.minProfit / 10000) .. "g: raise At most or lower Min profit to see more.",
        false, 128, 382)
    else
      showCard("No steals in your last scan right now", "Nothing in it is under its fair value with enough data. Scan again later.",
        false, 128, 382)
    end
    return paintStrip(V.bought and V.bought.e.key == V.sel.steals and V.bought.e or nil)
  end
  P.steals:Show()
  local e = current()
  P.steals.refresh()
  paintStrip(e)
end

-- Building (13) -------------------------------------------------------------------------------------------------------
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
  c.near = {}
  for i = 1, 3 do -- the near misses (showCard)
    local r = CreateFrame("Button", nil, c)
    r:SetSize(688, 32)
    ui.itemClick(r, nil, function(self) return self.item end)
    r.l1 = ui.line(r, FONTS[12][2])
    r.l1:SetPoint("TOPLEFT", 0, 0)
    r.l1:SetTextColor(ui.rgb(C.body))
    r.l2 = ui.line(r, FONTS[12][2])
    r.l2:SetPoint("TOPLEFT", 12, -16)
    r.l2:SetTextColor(ui.rgb(C.sec))
    ui.tip(r, function() return r.tipText end)
    c.near[i] = r
  end
  c.scan = ui.btn(c, "primary", 200, 44, "Scan now", function() QF.startScan(); refresh() end)
  c.scan:SetPoint("TOPLEFT", c.body, "BOTTOMLEFT", 0, -20)
  ui.tip(c.scan, ahTip("Full scan of the Auction House. Sends 1 scan (once every 15 min)."))
  return c
end

local function rowTip(e)
  GameTooltip:SetText(ideaName(e), qcolor(e.q))
  GameTooltip:AddLine(m(e.p, "price") .. " at your last scan, " .. scanAgo(), 1, 1, 1, true)
  if e.base then GameTooltip:AddLine("Resale " .. m(e.base, "price") .. " · " .. tostring(e.rEv) .. " evidence", 1, 1, 1, true) end
  if V.showLeft then GameTooltip:AddLine("Left out: " .. gateWords(e, e.gate, true), 1, 1, 1, true)
  else GameTooltip:AddLine("Resale: " .. reasonOf(e), 1, 1, 1, true) end
  GameTooltip:AddLine("Fair value " .. m(e.v, "price"), 0.76, 0.74, 0.7, true)
  if e.r and not (e.rIn or NONE).sale then GameTooltip:AddLine("No sales seen: the resale is from listings only.", 0.76, 0.74, 0.7, true) end
  if e.cls == "mid" and not V.showLeft then -- a Rare or Epic: Uncommon steals take good suffixes only
    GameTooltip:AddLine("An average suffix for " .. poolWord(poolOf(e)) .. ": it passes on a Rare or Epic, but sells for less than the good ones.", 1, 1, 1, true)
  end
  local on, _, tips = badgeTips(e)
  for _, k in ipairs({ "good", "crowd" }) do if on[k] and tips[k] then GameTooltip:AddLine(tips[k], 1, 1, 1, true) end end
  GameTooltip:AddLine("Click to see it below. Sends nothing.", 0.76, 0.74, 0.7, true)
  return true
end

local function buildStrip(p)
  local s = ui.inset(p)
  P.strip = s
  s:SetPoint("TOPLEFT", 12, -410)
  s:SetSize(736, 156)
  s.name = ui.line(s, FONTS[14][2], 428)
  s.name:SetPoint("TOPLEFT", 12, -8)
  s.meta = ui.line(s, FONTS[12][2], 428)
  s.meta:SetTextColor(ui.rgb(C.sec))
  s.meta:SetPoint("TOPLEFT", 12, -28)
  s.resale = ui.text(s, 14, "body")
  s.resale:SetPoint("TOPLEFT", 12, -46)
  s.pips = ui.pips(s)
  s.pips:SetPoint("LEFT", s.resale, "RIGHT", 8, 0)
  s.ev = ui.text(s, 12, "sec")
  s.ev:SetPoint("LEFT", s.pips, "RIGHT", 6, 0)
  s.why = ui.text(s, 12, "body")
  s.why:SetPoint("TOPLEFT", 12, -66)
  s.why:SetWidth(428)
  s.why:SetJustifyH("LEFT")
  s.why:SetWordWrap(true)
  s.why:SetMaxLines(2)
  s.profit = ui.line(s, FONTS[12][2], 428)
  s.profit:SetPoint("TOPLEFT", 12, -100)
  s.sat = ui.line(s, FONTS[12][2], 428)
  s.sat:SetTextColor(ui.rgb(C.sec))
  s.sat:SetPoint("TOPLEFT", 12, -118)
  s.status = ui.text(s, 12, "white")
  s.status:SetPoint("TOPLEFT", 458, -6)
  s.status:SetWidth(270)
  s.status:SetJustifyH("LEFT")
  s.status:SetWordWrap(true)
  s.status:SetMaxLines(2)
  s.check = ui.btn(s, "secondary", 270, 28, "Check now", function() checkNow(current()); refresh() end)
  s.check:SetPoint("TOPLEFT", 458, -36)
  ui.tip(s.check, ahTip("Looks up this listing's live price with its item search; Buy is ready if it is still a steal. Sends 1 search."))
  P.buy = ui.buyButton(s, 270, 44, { mine = mine, idle = "Check now first",
    after = function(t) V.buying, V.bid = V.d, { id = t.auctionID, e = V.de, amt = t.buyout } end })
  P.buy:SetPoint("TOPLEFT", 458, -68)
  s.note = ui.text(s, 12, "sec")
  s.note:SetPoint("TOPLEFT", 458, -118)
  s.note:SetWidth(270)
  s.note:SetJustifyH("LEFT")
  s.note:SetWordWrap(true)
  s.note:SetMaxLines(2)
  s.note:SetText("Buy buys this one listing from another seller.")
end

local function buildCards(p)
  P.cards = {}
  for i = 1, 5 do
    local c = ui.inset(p)
    c:SetPoint("TOPLEFT", 12, -(128 + 88 * (i - 1)))
    c:SetSize(736, 80)
    c.name = ui.line(c, FONTS[14][1])
    c.name:SetPoint("TOPLEFT", 12, -6)
    c.badges = {}
    for k, x in ipairs({ { "cover", "notin" } }) do
      local b = ui.badge(c, x[2], 20)
      b.kind = x[1]
      c.badges[k] = b
    end
    local y = { -26, -42, -58 }
    for k, f in ipairs({ "sat", "reason", "sfx" }) do
      c[f] = ui.line(c, FONTS[12][2])
      c[f]:SetPoint("TOPLEFT", 12, y[k])
      c[f]:SetTextColor(ui.rgb(f == "sfx" and C.sec or C.body))
    end
    c.add = ui.btn(c, "secondary", 120, 28, "Add to Snipe", function() addToSnipe(c.cd) end)
    c.add:SetPoint("TOPLEFT", 492, -8)
    ui.tip(c.add, function()
      return c.cd and ("Saves this idea as a Snipe search: " .. searchOf(c.cd).name .. ". Sends nothing.")
    end)
    c.edit = ui.btn(c, "quiet", 104, 28, "Edit first", function() editFirst(c.cd) end)
    c.edit:SetPoint("TOPLEFT", 620, -8)
    ui.tip(c.edit, function()
      return QF.ahOpen and "Opens the search editor with this idea filled in. Nothing is saved until you press Save. Sends nothing."
        or "Open the Auction House: the editor lives on the Snipe tab."
    end)
    c.note = ui.text(c, 12, "sec")
    c.note:SetPoint("TOPLEFT", 492, -42)
    c.note:SetWidth(232)
    c.note:SetJustifyH("LEFT")
    c.note:SetWordWrap(true)
    c.note:SetMaxLines(2)
    ui.tip(c, function()
      local cd = c.cd
      if not cd then return nil end
      local lines = { cardSat(cd), cardReason(cd), cardSuffixes(cd) }
      local prior, t = {}, {}
      for d = cd.d0 - 7, cd.d0 - 1 do prior[#prior + 1] = cd.sh[d] end
      local u = #prior >= 4 and Core.medianRaw(prior)
      if u and u > 0 then
        for d = cd.d0 - 7, cd.d0 do if cd.sh[d] then t[#t + 1] = ("%.1f"):format(cd.sh[d] / u) end end
        lines[#lines + 1] = "Supply by day (1.0 = usual): " .. table.concat(t, " ")
      end
      if cd.cover and cd.cover.idea then
        lines[#lines + 1] = 'Your "' .. cd.cover.s.name .. '" search is this idea, saved to Snipe, so Add to Snipe is off.'
      elseif cd.cover then
        lines[#lines + 1] = "Your " .. cd.cover.s.name .. " search already finds " .. math.floor(cd.cover.share * 100 + 0.5)
          .. "% of what this idea is built on. Add to Snipe saves this one as its own search."
      end
      lines[#lines + 1] = "Sends nothing."
      return cardName(cd.key), lines
    end)
    P.cards[i] = c
  end
end

function ui.buildExplore(p)
  pg, P.page = p, p
  resetRule()
  -- row 70-90: the explainer and Min profit
  P.explainer = ui.line(p, FONTS[12][2], 590)
  P.explainer:SetTextColor(ui.rgb(C.body))
  P.explainer:SetPoint("TOPLEFT", 12, -73)
  local exTip = CreateFrame("Frame", nil, p)
  exTip:SetAllPoints(P.explainer)
  ui.tip(exTip, function()
    if X.state ~= "done" then return nil end
    local rl = rareLine()
    return "From your last scan at " .. date("%H:%M", X.snapT) .. ": " .. ui.num(X.n or 0) .. " listings in " .. ui.num(X.keys or 0)
      .. " item + suffix groups; " .. ui.num(#X.entries) .. " are at or under fair value with Some evidence or better. Left out: your "
      .. "own listings, pets, " .. plural(X.noName or 0, "listing") .. " whose suffix isn't known yet and " .. plural(X.noFacts or 0, "item")
      .. " with no item data." .. (rl and (" " .. rl) or "") .. " Sends nothing."
  end)
  local coin = p:CreateTexture(nil, "ARTWORK")
  P.coin = coin
  coin:SetAtlas("coin-gold")
  coin:SetSize(10, 10)
  coin:SetPoint("TOPRIGHT", -12, -75)
  P.minProfit = numBox(p, 40, 0, 9999, function() return math.floor(F.minProfit / 10000) end, function(v) F.minProfit = v * 10000 end)
  P.minProfit:SetPoint("TOPRIGHT", -26, -68)
  local mpl = ui.text(p, 12, "body")
  P.minProfitL = mpl
  mpl:SetText("Min profit")
  mpl:SetPoint("RIGHT", P.minProfit, "LEFT", -8, 0)
  ui.tip(P.minProfit, function() return "The least profit a steal must make against its resale value, after the AH cut and about one "
    .. "lost deposit. Sends nothing." end)

  -- row 94-124: the section switch and At most
  P.sections = ui.seg(p, { "Steals", "Search ideas" }, 30, function(i)
    V.note, V.section = nil, i == 1 and "steals" or "ideas"
    refresh()
  end, { 150, 170 })
  P.sections:SetPoint("TOPLEFT", 12, -94)
  local ST = { "Listings in your last scan worth buying now to relist, best profit first.",
    "Searches worth adding to Snipe, from the sales and listings in your last scans; your flips only rank them." }
  for i, b in ipairs(P.sections.parts) do
    b.count = ui.text(b, 12, "sec")
    b.count:SetPoint("LEFT", b:GetFontString(), "RIGHT", 6, 0)
    P.sections.tips[i] = sendsNothing(ST[i])
  end
  P.atMostR = ui.text(p, 12, "body")
  P.atMostR:SetText("% of resale")
  P.atMostR:SetPoint("TOPRIGHT", -12, -103)
  P.atMost = numBox(p, 36, 1, 100, function() return math.floor(F.maxPct * 100 + 0.5) end, function(v) F.maxPct = v / 100 end)
  P.atMost:SetPoint("RIGHT", P.atMostR, "LEFT", -6, 0)
  P.atMostL = ui.text(p, 12, "body")
  P.atMostL:SetText("At most")
  P.atMostL:SetPoint("RIGHT", P.atMost, "LEFT", -8, 0)
  ui.tip(P.atMost, function() return "A steal costs at most this share of its resale value. Sends nothing." end)

  -- rows 128-382: Steals (Snipe's table look)
  local HT = { "Steals in your last scan, best profit first: cheap against their resale, a real sale in 14 days and a calm market.",
    "The cheapest listing of this item and suffix at your last scan.",
    "What a copy bought now relists and sells for (never over fair value), and no more than its newest real sale in 14 days.",
    "The price as a share of its resale value.", "What you'd keep if it sells at its resale value, after the AH cut and about one lost deposit." }
  P.steals = ui.makeTable(p, { cols = { { "Item", nil, HT[1] }, { "Price", 106, HT[2] }, { "Resale", 104, HT[3] },
      { "% of resale", 80, HT[4] }, { "Profit", 88, HT[5] } }, gap = 0, pad = 16, rows = 6, h = 38, icon = 30, head = 26,
    headFont = FONTS[12][1], nameFont = FONTS[14][2], cellFont = FONTS[14][2], hl = "hover",
    items = function() return V.showLeft and L.leftSorted or L.steals end,
    make = function(r)
      selFill(r)
      r.icon:SetPoint("LEFT", r, "TOPLEFT", 5, -19)
      r.name:ClearAllPoints()
      r.name:SetPoint("TOPLEFT", 42, -4)
      r.badges = {}
      for _, x in ipairs(BADGE) do
        local b = ui.badge(r, x[2], 20)
        b.kind = x[1]
        r.badges[#r.badges + 1] = b
      end
      r.line2 = ui.line(r, FONTS[12][2])
      r.line2:SetTextColor(ui.rgb(C.sec))
      r.line2:SetPoint("TOPLEFT", 42, -21)
      r.cells[3]:SetPoint("RIGHT", r, "TOPLEFT", 512, -19)
      r.cells[3]:SetWidth(64)
      r.cells[3]:SetTextColor(ui.rgb(C.body))
      r.pips = ui.pips(r)
      r.pips:SetPoint("LEFT", r, "TOPLEFT", 518, -19)
      r.vchip = ui.vchip(r, "resale")
      r.vchip:SetPoint("CENTER", r, "TOPLEFT", 586, -19)
    end,
    fill = function(r, e)
      r.icon:SetTexture(C_Item.GetItemIconByID(e.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
      r.border:SetVertexColor(qcolor(e.q))
      r.name:SetTextColor(qcolor(e.q))
      local on, words, tips = badgeTips(e)
      for _, b in ipairs(r.badges) do
        b.on = on[b.kind] == true
        if b.on then b:set(words[b.kind], tips[b.kind]) end
      end
      r.name:SetText(ideaName(e))
      local w = fitLine(r.name, X.names[e.id] or ("Item " .. e.id), r.badges, 292, DROP, r.name:GetStringWidth(),
        e.sfx and (" " .. e.sfx)) -- a cut name keeps its suffix: "Wolfstalker Glo... of the Bear"
      placeBadges(r, r.badges, 42 + w + 6, -2)
      cut(r.line2, V.showLeft and ("Left out: " .. gateWords(e, e.gate)) or ("Resale: " .. reasonOf(e)), 292)
      r.cells[2]:SetText(m(e.p, "price"))
      r.pips:SetShown(e.base ~= nil)
      r.vchip:SetShown(e.base ~= nil)
      if e.base then
        r.cells[3]:SetText(m(e.base))
        r.pips:set(EVN[e.rEv])
        r.vchip:set(Core.band(e.p, e.base))
        r.cells[4]:SetText("")
        r.cells[5]:SetText(ui.signed(e.profit))
      else -- only a left-out row: no resale, so no share and no profit
        r.cells[3]:SetText("-"); r.cells[4]:SetText("-"); r.cells[5]:SetText("-")
      end
      setSel(r, V.sel[V.showLeft and "left" or "steals"] == e.key)
    end,
    click = function(e) V.note = nil; V.sel[V.showLeft and "left" or "steals"] = e.key; refresh() end,
    tip = function(e) return rowTip(e) end, price = itemOf })
  P.steals:SetPoint("TOPLEFT", 12, -128)
  P.steals:SetWidth(736)
  P.steals.heads[1]:SetPoint("LEFT", P.steals, "TOPLEFT", 43, -14)
  P.steals.heads[4]:ClearAllPoints()
  P.steals.heads[4]:SetPoint("CENTER", P.steals, "TOPLEFT", 3 + 586, -14)
  scrollTrack(P.steals, 26, 6, 38, function() return V.showLeft and L.leftSorted or L.steals end)

  -- row 388-404: the left-out link
  P.leftLink = ui.btn(p, "link", nil, 16, "Show the ones left out (0)", function()
    V.note, V.showLeft = nil, not V.showLeft
    if V.showLeft then sortLeft() end
    P.steals.offset = 0
    refresh()
  end)
  P.leftLink:SetPoint("TOPLEFT", 12, -388)
  ui.tip(P.leftLink, function()
    return "Left out: " .. #L.left .. " of " .. L.under .. " underpriced listings: " .. gateCounts() .. ". Sends nothing."
  end)

  buildStrip(p) -- rows 410-566
  buildCards(p) -- rows 128-560 on Search ideas
  P.card = cardOf(p)
  P.footnote = ui.text(p, 12, "sec")
  P.footnote:SetWidth(716)
  P.footnote:SetJustifyH("LEFT")
  P.footnote:SetWordWrap(true)

  p:SetScript("OnShow", function() ensure(); refresh(true) end)
  -- the page's parts by name (the layout preview's paths and the tests read them)
  p.explainer, p.minProfit, p.sections, p.atMost, p.steals, p.leftLink = P.explainer, P.minProfit, P.sections, P.atMost, P.steals, P.leftLink
  p.strip, p.buy, p.cards, p.card, p.footnote = P.strip, P.buy, P.cards, P.card, P.footnote
end

-- A buy (9.6): the steal it was leaves Steals; the strip says so. Asks: their items again.
local function boughtNow(e, amt, logged)
  e.bought, X.bought[e.key] = true, true
  V.bought, V.buying, V.bid, V.failed = { e = e, amt = amt, logged = logged }, nil, nil, nil
end
QF.onLog(function(r)
  if ASKS[r.e] then return markDirty(r.key and Core.itemIDFromKey(r.key)) end
  if r.e ~= "buy" then return end
  if V.buying and V.bid and r.id and r.id == V.bid.id then boughtNow(V.bid.e, r.amt, true) -- Explore's own Buy: its auction
  elseif r.key then -- a buy elsewhere (Snipe, Blizzard's UI) of the same item and suffix name
    local id, name = Core.itemIDFromKey(r.key), QF.sfxOfKey(r.key) or "0"
    for _, e in ipairs(X.byId[id] or NONE) do if e.name == name then boughtNow(e, r.amt, true) end end
  end
  if shown() then refresh(true) end
end)
-- Explore's Buy went through even when no buy was logged (Data.lua logs only an auction its cache still holds).
local buyEv = CreateFrame("Frame")
buyEv:RegisterEvent("AUCTION_HOUSE_PURCHASE_COMPLETED")
buyEv:SetScript("OnEvent", function(_, _, id)
  if not (V.buying and V.bid and id == V.bid.id) then return end
  boughtNow(V.bid.e, V.bid.amt, false)
  if shown() then refresh(true) end
end)

-- Base names arrive (for an item the scan saved no name of, GetItemInfo asked the client): the rows that showed
-- "Item 12345" fill in. A burst of names repaints once, in the next frame.
local ev = CreateFrame("Frame")
local function repaint() ev:SetScript("OnUpdate", nil); if shown() then refresh(true) end end
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:SetScript("OnEvent", function(_, _, id, ok)
  if ok == false or not id or not X.byId[id] or X.names[id] then return end
  X.names[id] = C_Item.GetItemInfo(id)
  if X.names[id] and shown() then ev:SetScript("OnUpdate", repaint) end
end)
QF.onAH(function() if shown() then refresh() end end)
QF.onTarget[#QF.onTarget + 1] = function() if shown() then refresh() end end
-- Each second: a purchase that did not go through (an error or the 10 s timeout cleared it), Scan now's label.
ui.onTick[#ui.onTick + 1] = function()
  if V.buying and not ui.pending() then V.failed, V.buying, V.bid = V.buying, nil, nil end
  if not shown() then return end
  if P.card and P.card:IsShown() and P.card.scan:IsShown() then
    local label, on = scanState()
    ui.relabel(P.card.scan, label)
    P.card.scan:SetEnabled(on)
  end
  if P.strip and P.strip:IsShown() then paintStrip(current()) end
end
