local _, ns = ...
local Core, Ledger = ns.Core, ns.Ledger
local QF = ns.QF or {}
ns.QF = QF

local TAG = "|cffffd100QuickFlips|r "
local GOBLIN_MAPS = { [1446] = true, [1434] = true, [1452] = true } -- classic uiMapIDs: Tanaris, Stranglethorn Vale, Winterspring
local CACHE_MAX = 5000
local DEFAULT_DUR = 2 -- deposits at the 8 h default duration
local NONE = {} -- an empty list, never written
local OPTS = { defaultmaxpct = "defaultMaxPct", defaultminprofit = "defaultMinProfit", keepdays = "keepDays",
  dailycap = "dailyCap", itemcap = "itemCap", tiedcap = "tiedCap", alert = "alert", dealchat = "dealChat", loginsummary = "loginSummary" }

local function defaults()
  return {
    v = 2, lastScan = 0, house = "auto", -- v: 1 until the upkeep job's one-time migration (history per base item)
    opt = { cut = { F = 0.05, G = 0.15 }, k = { 0.05, 0.20, 0.60 }, goblinDepositMult = 5,
            keepDays = 14, defaultMaxPct = 0.7, defaultMinProfit = 10000, sound = true,
            dailyCap = 0, itemCap = 0, tiedCap = 0, -- bankroll caps in gold, 0 = off (UI.lua, LedgerUI.lua)
            alert = 1, dealChat = 1, loginSummary = 1, -- 1 = on: the sale alert, the new-deal line, the login summary
            size = 1, dock = true, sim = 3, sellDur = 2, sellRange = 10, sellFold3 = false },
            -- the panel's Size and docking (pos: where it floats, UIParent units, nil until dragged), similar items within
            -- sim levels (decision D3), the Sell tab's default duration, its Levels range (0-20) and its similar-items fold
    h = { F = {}, G = {} }, -- base item (itemID or "p:<species>") -> Core history string
    snap = {}, -- house -> the last scan: { t, n, u, i = { [base item] = Core.snapEncode string } } (Scan.lua apply)
    sales = { F = {}, G = {} }, -- base item -> scan-detected sales, Core.salesPush string (Scan.lua apply)
    sfx = { F = {}, G = {} }, -- "class.sub" -> { [suffix name] = "factor:samples" } from the last scan
    live = { F = {}, G = {} }, -- itemID -> { [suffix name, "0": none] = Core.liveEncode string }: Sell's answers since
    -- the last scan (QF.recordLive), each key's newest look at its listings; emptied by every scan, 3 days at most
    keymap = {},
    log = {},
    searches = {},
    mailSeen = {}, -- subject|money -> {expiresAt, ...} (Ledger.newMail)
    mailRaw = {},
    suffixSeen = {}, -- "of the Bear" -> QF.today() it was last seen (QF.learnSuffix)
    sfxBonus = {}, -- "of the Bear" -> { ["b12754"] = QF.today() } link key parts seen with it (QF.learnSuffix)
    sfxId = {}, -- browse itemSuffix id -> "of the Bear" (QF.learnSuffix): suffix matching before names load
    items = {}, -- itemID -> "class:sub:inv:q:req:ilvl:lvl:vendor", an empty field unknown (QF.setItem, from scans)
    names = {}, -- itemID -> its base name, from each scan's item read (Scan.lua readRow): Price check's lookup
    scanAt = { F = {}, G = {} }, -- day -> the server time of that day's last full scan (Scan.lua finish), 14 days
  } -- lvlCheck (Scan.lua finish) stays nil until the first scan
end

-- fill missing keys only, recursing into tables both sides have
local function fill(t, d)
  for k, v in pairs(d) do
    if t[k] == nil then
      t[k] = v
    elseif type(v) == "table" and type(t[k]) == "table" then
      fill(t[k], v)
    end
  end
end

-- Callback lists: add with QF.onX(fn) or table.insert(QF.onX, fn); QF.fire(QF.onX, ...) calls each.
function QF.hooks() return setmetatable({}, { __call = function(t, fn) t[#t + 1] = fn end }) end
function QF.fire(list, ...) for _, fn in ipairs(list) do fn(...) end end
QF.onReady, QF.onAH, QF.onLog, QF.onScanDone = QF.hooks(), QF.hooks(), QF.hooks(), QF.hooks()
QF.onLive = QF.hooks() -- QF.recordLive wrote an item's answer: fn(itemID)
QF.onMarket = QF.hooks() -- the login job's market phases ended (QF.sup, QF.sfc are whole for the last scan)
QF.ahOpen, QF.auctionCache = false, {}

function QF.say(msg) print(TAG .. msg) end

-- Money on screen (docs/V2_PHASE2B_SPEC.md 4.4): Core.money's parts, each number followed by its 10 px coin, or by
-- the letter g, s or c in colour-blind mode (as GetMoneyString does).
local COIN = { g = "coin-gold", s = "coin-silver", c = "coin-copper" }
function QF.money(c, mode)
  local sign, parts = Core.money(c, mode)
  local letters, t = C_CVar.GetCVarBool("colorblindMode"), {}
  for i, p in ipairs(parts) do t[i] = p[1] .. (letters and p[2] or CreateAtlasMarkup(COIN[p[2]], 10, 10)) end
  return sign .. table.concat(t, " ")
end
function QF.now() return GetServerTime() end
function QF.today() return Core.day(GetServerTime()) end

function QF.house()
  local h = QF.db and QF.db.house or "auto"
  if h ~= "auto" then return h end
  return GOBLIN_MAPS[C_Map.GetBestMapForUnit("player")] and "G" or "F"
end

function QF.cut() return QF.db.opt.cut[QF.house()] end
function QF.keyFromLink(link) return Core.keyFromLink(link) end
function QF.idKey(itemID) return tostring(itemID) end

local function nameOf(link)
  local name = link and link:match("%[(.-)%]")
  if name ~= "" then return name end
end

-- Some links carry an empty bracket name until the item is cached.
function QF.itemName(link)
  if not link then return nil end
  local name = nameOf(link) or C_Item.GetItemInfo(link)
  if name and name ~= "" then return name end
  local id = C_Item.GetItemInfoInstant(link)
  if id then C_Item.RequestLoadItemDataByID(id) end
end

-- Log entries whose name is missing (each entry is checked once, as it is appended) or was just filled in
-- by the post fill: neither this nor a cached QF.ledger() walks the whole log. True when a name changed.
local pending, checked = {}, 0

function QF.fixNames()
  local log, changed = QF.db.log, false
  for i = checked + 1, #log do
    local r = log[i]
    if r.link and (r.name == nil or r.name == "") then pending[r] = true end
  end
  checked = #log
  for r in pairs(pending) do
    r.name = QF.itemName(r.link) or r.name
    if r.name and r.name ~= "" then pending[r], changed = nil, true end
  end
  return changed
end

-- partName[link key part] = its suffix name: db.sfxBonus inverted (ADDON_LOADED, QF.learnSuffix).
local partName = {}

-- A snapshot group or link key part ("b12754") as its suffix name, or nil; a link key's suffix name.
function QF.sfxName(part) return part and partName[part] end
function QF.sfxOfKey(key) return QF.sfxName(key and key:match("^%d+:(.+)$")) end

-- Suffixes seen in data that already arrives (browse rows, scan rows, item search results, log links), for the
-- editor's checkboxes; given the row's link key, also the key part that suffix carried there ("b12754", db.sfxBonus);
-- given a browse itemSuffix id, that id's name (db.sfxId), so Snipe matches suffixes before item names load.
-- Each is written only when new or changed (suffixSeen and sfxBonus: or first seen today).
function QF.learnSuffix(name, base, isVariant, key, sfxId)
  local sfx = name and Core.suffixOf(name, base, isVariant)
  if not sfx then return end
  local db, today = QF.db, QF.today()
  if db.suffixSeen[sfx] ~= today then db.suffixSeen[sfx] = today end
  if sfxId and sfxId > 0 and db.sfxId[sfxId] ~= sfx then db.sfxId[sfxId] = sfx end
  local part = key and key:match("^%d+:(.+)") -- the link key past its itemID, in Core.keyFromLink's format
  if not part then return end
  if not db.sfxBonus[sfx] then db.sfxBonus[sfx] = {} end
  local parts = db.sfxBonus[sfx]
  if parts[part] ~= today then parts[part], partName[part] = today, sfx end
end

-- Every suffix seen, plus every saved search's own, A-Z.
function QF.suffixes()
  local set, out = {}, {}
  for sfx in pairs(QF.db.suffixSeen) do set[sfx] = true end
  for _, s in ipairs(QF.db.searches) do
    for _, sfx in ipairs(s.suffixes) do set[sfx] = true end
  end
  for sfx in pairs(set) do out[#out + 1] = sfx end
  table.sort(out)
  return out
end

-- Per-key caches so the tooltip never walks the log; posts from Blizzard's UI waiting for their link.
local lastBuy, unfilled = {}, {}

local function remember(r)
  if r.key and r.e == "buy" then lastBuy[r.key] = r.amt end
  if r.e == "post" and r.id and not r.link then unfilled[r.id] = r end
end

-- Today's buys (server day), for the daily cap. The log is in time order, so the walk stops at the first older entry.
function QF.spentToday()
  local log, today, sum = QF.db.log, QF.today(), 0
  for i = #log, 1, -1 do
    local r = log[i]
    if Core.day(r.t) < today then break end
    if r.e == "buy" then sum = sum + (r.amt or 0) end
  end
  return sum
end

-- The fair value and evidence of a post or a sale as it is logged (Sell's "Your usual" later), or nil; no price: a new
-- post is in no snapshot. An error here never costs the log entry.
function QF.fairNow(key)
  local fine, v, ev = pcall(QF.market, key)
  if fine then return v, ev end
end

-- e.fair: worked out by the caller already (false: none), as an inbox pass does for all its sales before logging any.
function QF.logEvent(e)
  local r = {}
  for k, v in pairs(e) do r[k] = v end
  r.t, r.house = QF.now(), QF.house()
  if r.fair == nil and (r.e == "post" or r.e == "sold") and r.key then r.fair, r.fairEv = QF.fairNow(r.key) end
  r.fair = r.fair or nil
  local log = QF.db.log
  log[#log + 1] = r
  remember(r)
  QF.fire(QF.onLog, r)
  return r
end

-- No QF.ctx() here: it builds the ledger, and the post fill (OWNED_AUCTIONS_UPDATED) asks for a deposit mid-fill.
function QF.deposit(vendor, dur, c)
  local copperOK = c and c.copperOK
  if copperOK == nil then copperOK = C_AuctionHouse.SupportsCopperValues() end
  return Core.depositEstimate(vendor, dur, QF.db.opt.k, (c and c.house or QF.house()) == "G", copperOK)
end

-- Fair value ------------------------------------------------------------------------------------------
-- facts[itemID]: db.items decoded; groups[Core.simGroup key]: the itemIDs of that similar-items group.
-- Memos, wiped by QF.fairChanged: keysMemo[house] = { outs, mine, [itemID] = keysOf's } (gear's keys);
-- factorMemo["house:class.sub"] = its suffix factors; listedMemo[house][hk] = its snapshot prices. memoDay: the
-- c.today they were filled on; gen counts the wipes. listMemo: QF.similarListings' results, by "house:id:req:ilvl:x".
local facts, groups, keysMemo, factorMemo, listedMemo, memoDay, gen = {}, {}, {}, {}, {}, nil, 0
local listMemo = {}
local daysMemo = {} -- QF.salesDays', by "house:today"; a scan wipes it
-- Suffix classes per house (docs/V3_EXPLORE_SPEC.md 5.4), session only: { t = snap.t, cls = { [pool] = { [name] = class } },
-- why = { [pool] = { [name] = { ns, sr, factor, nf } } } }, written by the login job's market phases, cleared by a scan.
-- Supply per house (docs/V31_SPEC.md 5.3), session only: { t = snap.t, d0, d1 (the newest scanned day before d0), tot =
-- { [day] = listings }, s = { [hk] = { [day] = { n, med, min } } }, memo }, or { none = true } without a fresh snapshot.
QF.sfc, QF.sup = {}, {}

function QF.fairChanged()
  wipe(keysMemo)
  wipe(factorMemo)
  wipe(listedMemo)
  wipe(listMemo)
  gen = gen + 1
end

local function memoFor(today) -- UTC midnight moved the 3-day window
  if today ~= memoDay then QF.fairChanged(); memoDay = today end
end
-- New history (a scan) and new asks (a post, a sale, an expiry, a cancel) change the inputs. Registered here,
-- before Sniper.lua's own listeners, so the memos are wiped before Snipe judges again.
QF.onScanDone(QF.fairChanged)
-- every house: a stale table reads "unknown" anyway; a scan may add a sales day
QF.onScanDone(function() wipe(QF.sfc); wipe(QF.sup); wipe(daysMemo) end)
local ASKS = { post = true, sold = true, expired = true, cancel = true }
QF.onLog(function(r) if ASKS[r.e] then QF.fairChanged() end end)

local function index(id, f)
  local old = facts[id]
  facts[id] = f
  local g = Core.simGroup(f.class, f.sub, f.inv, f.q)
  if g and not (old and Core.simGroup(old.class, old.sub, old.inv, old.q) == g) then
    groups[g] = groups[g] or {}
    table.insert(groups[g], id)
  end
end

-- The login job, one frame created at file load: facts (db.items decoded into facts and groups, one item per unit),
-- upkeep (the one-time migration, else the daily prune), keys (gear's keys memo pre-warmed), then the market phases
-- classes, classify and supply (docs/V31_SPEC.md 5.3); keys and the market again after every scan. 5 ms slices, never
-- in a frame where a scan runs. J: the running job, nil when idle.
local job, J, upkeepOn = CreateFrame("Frame"), nil, false
local UNIT, HOUSES = {}, { "F", "G" }
local MARKET = { "classes", "classify", "supply" }

local function endPhase()
  J.p, J.k, J.w, J.new, J.c, J.gen, J.items, J.started, J.walks, J.bytes = J.p + 1
  if not J.phases[J.p] then
    J = nil
    job:SetScript("OnUpdate", nil)
  end
end

local function stepJob() -- one unit; a unit returning true ends its phase
  local name = J.phases[J.p]
  if UNIT[name](J) then
    endPhase()
    if name == "supply" then QF.fire(QF.onMarket) end -- no memo holds a suffix class: judging again reads the new ones
  end
end

local function runJob()
  if QF.scanState and QF.scanState().running then return end -- a scan's frame is the scan's alone
  local t0 = debugprofilestop()
  while J and debugprofilestop() - t0 < 5 do stepJob() end
end

local function startJob(phases, today) -- today: the upkeep's day
  J = { phases = phases, p = 1, today = today, keep = QF.db.opt.keepDays }
  job:SetScript("OnUpdate", runJob)
end

function UNIT.facts(j)
  if not j.started then
    wipe(facts)
    wipe(groups)
    j.started = true
  end
  local id, s = next(QF.db.items, j.k)
  if id == nil then
    QF.fairChanged()
    return true
  end
  j.k = id
  index(id, Core.itemDecode(s))
end

-- Upkeep: every history string trimmed and pruned (variant keys dropped), every sales string pruned to 14 days and
-- tallied, one key per unit; a house over Core.SALES_BYTES gets one more sales walk that drops its oldest days (13.3).
-- Each table is swapped only when its walk ends (readers see a whole table, and nothing else writes it: scans wait for
-- QF.upkeepRunning). Then db.sold converted and removed, stale snapshots and db.live answers removed and v = 2 last,
-- in one unit.
function UNIT.upkeep(j)
  local db = QF.db
  j.walks = j.walks or { { "h", "F" }, { "h", "G" }, { "sales", "F" }, { "sales", "G" } }
  local w = j.walks[j.w or 1]
  if w then
    local k, v = next(db[w[1]][w[2]], j.k)
    if k == nil then
      db[w[1]][w[2]] = j.new or {}
      local from = w[1] == "sales" and not w[3] and Core.salesCut(j.bytes or {}, Core.SALES_BYTES, j.today)
      if from then table.insert(j.walks, (j.w or 1) + 1, { "sales", w[2], from }) end
      j.w, j.k, j.new, j.bytes = (j.w or 1) + 1, nil, nil, nil
      return
    end
    j.new = j.new or {}
    if w[1] == "h" then
      j.new[k] = Core.trimHistory(k, v, j.today, j.keep)
    else
      local s = Core.salesPush(v, j.today, {}, w[3])
      j.new[k] = s ~= "" and s or nil
      j.bytes = Core.salesBytes(s, j.bytes or {})
    end
    j.k = k -- only once its value is written: a unit that errors runs again, and never drops the key
    return
  end
  -- Limit: db.sold only ever held prices of 15-30 min pairs, empty in every file seen; one unit converts it
  if db.sold then
    for _, h in ipairs(HOUSES) do Core.soldToSales(db.sold[h], db.sales[h], j.today) end
    db.sold = nil
  end
  for h, snap in pairs(db.snap) do
    if not Core.snapFresh(snap, j.today) then db.snap[h] = nil end -- too old to pair (12 h) or weigh layer 2 (3 days)
  end
  QF.pruneLive(function(t) return Core.day(t) >= j.today - 2 end) -- Sell's answers: the snapshot's 3 days
  db.v, db.pruned, upkeepOn = 2, j.today, false
  QF.fairChanged()
  return true
end

function QF.upkeepRunning() return upkeepOn end
-- The login job in any phase (facts, upkeep or keys): Explore's job yields to it.
function QF.jobRunning() return J ~= nil end

-- Every reader of facts and groups first: a login job still decoding db.items finishes now (about 12 ms, once).
function QF.needFacts()
  while J and J.phases[J.p] == "facts" do stepJob() end
end

-- After a scan the keys phase and the market phases run again (apply has wiped the memos).
QF.onScanDone(function()
  for i, name in ipairs(J and J.phases or NONE) do
    if name == "keys" then
      if J.p >= i then J.p, J.k, J.gen, J.items, J.mk = i, nil, nil, nil, nil end
      return
    end
  end
  startJob({ "keys", "classes", "classify", "supply" }) -- a market-only job is replaced
end)

-- facts and groups from db.items in one go, whenever db.items is replaced (the replay tests); at login the job's
-- facts phase does the same in slices, finished on demand by QF.needFacts.
function QF.loadItems()
  if J and J.phases[J.p] == "facts" then endPhase() end
  wipe(facts)
  wipe(groups)
  for id, s in pairs(QF.db.items) do index(id, Core.itemDecode(s)) end
  QF.fairChanged()
end

-- What a scan read about an item, into db.items: known fields overwrite, unknown (nil) ones keep what was saved,
-- and the string is written only when it changed.
function QF.setItem(id, t)
  QF.needFacts()
  local f = {}
  for k, v in pairs(facts[id] or NONE) do f[k] = v end
  for k, v in pairs(t) do f[k] = v end
  local s = Core.itemEncode(f)
  if s ~= QF.db.items[id] then
    QF.db.items[id] = s
    index(id, f)
  end
end

-- Open check 2: the scan measures whether the replicate row's level is the required level or the item level;
-- lvl stands in for one only when it matched for 95% of 50 or more cached items.
function QF.lvlMode()
  local c = QF.db.lvlCheck
  if not c or (c.n or 0) < 50 then return nil end
  if c.req / c.n >= 0.95 then return "req" end
  if c.ilvl / c.n >= 0.95 then return "ilvl" end
end

local function levels(f, mode)
  return f.req or (mode == "req" and f.lvl) or nil, f.ilvl or (mode == "ilvl" and f.lvl) or nil
end

-- An item's facts: what db.items holds, then pure client reads for what it lacks (none when stored), the
-- ItemKey's item level, and the levels resolved. f.cold: GetItemInfo had nothing cached.
function QF.factsFor(id, itemKey, q, stored)
  QF.needFacts()
  local f = {}
  for k, v in pairs(facts[id] or NONE) do f[k] = v end
  if stored then
    f.q = q or f.q
  else
    if not (f.class and f.sub) then
      local _, _, _, _, _, cls, sub = C_Item.GetItemInfoInstant(id)
      f.class, f.sub = f.class or cls, f.sub or sub
    end
    f.inv = f.inv or C_Item.GetItemInventoryTypeByID(id)
    f.q = q or f.q or C_Item.GetItemQualityByID(id)
    if not (f.req and f.ilvl and f.vendor) then
      local name, _, _, ilvl, req, _, _, _, _, _, vendor = C_Item.GetItemInfo(id)
      f.req, f.ilvl = f.req or (req and req > 0 and req) or nil, f.ilvl or (ilvl and ilvl > 0 and ilvl) or nil
      f.vendor, f.cold = f.vendor or vendor, name == nil
    end
  end
  if itemKey and (itemKey.itemLevel or 0) > 0 then f.ilvl = itemKey.itemLevel end
  f.req, f.ilvl = levels(f, QF.lvlMode())
  return f
end

-- A key's name: a snapshot group or link key part as its suffix name, "0" for none, "?<part>" while unnamed.
local function keyName(part) return part == "0" and "0" or QF.sfxName(part) or ("?" .. part) end

-- Gear's keys of one item for Core.fairSfx (docs/V2_SELL_FOCUS_SPEC.md 23.2), by suffix name: prices / t / n = its
-- newest look at the others' listings (db.live's answer, else the fresh snapshot's listings that are not yours),
-- view = Core.liveView of them, outs = your outcomes on that key (c.outs). Also all = the snapshot's others' listings
-- of every suffix; mineLo[name] = the lowest of your own snapshot listings on that key, mineN[name] how many. lo1 / lo2:
-- the two lowest unit prices of every snapshot listing of the item (yours too). k.sp = the snapshot's prices of a key a
-- db.live answer replaced; k.left = the seen sales rule 157 left out of k.outs (docs/V043_SPEC.md 2, Sold slot 3).
-- Memo per house and item, for one ledger (c.outs, c.mine).
local function keysOf(c, id)
  local m = keysMemo[c.house]
  if not (m and m.outs == c.outs and m.mine == c.mine) then
    m = { outs = c.outs, mine = c.mine, items = {} }
    keysMemo[c.house] = m
  end
  if m.items[id] then return m.items[id] end
  local keys, all, mineLo, mineN, lo1, lo2, snap = {}, 0, {}, {}, nil, nil, QF.db.snap[c.house]
  if Core.snapFresh(snap, c.today) then
    local list = {}
    for part, toks in pairs(Core.snapDecode(snap.i[tostring(id)])) do
      for _, tok in ipairs(toks) do list[#list + 1] = { p = math.floor(tok / 4), id = id, part = part } end
    end
    Core.markYours(list, c.mine or NONE) -- in token order per part, as QF.similarListings
    for _, e in ipairs(list) do
      if not lo1 or e.p < lo1 then lo1, lo2 = e.p, lo1 elseif not lo2 or e.p < lo2 then lo2 = e.p end
      if e.mine then
        local name = keyName(e.part)
        mineN[name] = (mineN[name] or 0) + 1
        if not mineLo[name] or e.p < mineLo[name] then mineLo[name] = e.p end
      else
        local k = keys[keyName(e.part)] or { prices = {}, t = snap.t, scan = true }
        keys[keyName(e.part)] = k
        k.prices[#k.prices + 1] = e.p
        all = all + 1
      end
    end
  end
  for name, str in pairs(QF.db.live[c.house][tostring(id)] or NONE) do -- newer than the scan: it replaces its view
    local x = Core.liveDecode(str)
    if x then keys[name] = { prices = x.prices, t = x.t, n = x.n, sp = keys[name] and keys[name].prices } end
  end
  for _, o in ipairs((c.outs or NONE)[id] or NONE) do
    local name = keyName(o.key and o.key:match("^%d+:(.+)$") or "0")
    keys[name] = keys[name] or {}
    keys[name].outs = keys[name].outs or {}
    table.insert(keys[name].outs, o)
  end
  for _, k in pairs(keys) do
    if k.prices then
      k.n, k.view = k.n or #k.prices, Core.liveView(k.prices, k.t)
    end
  end
  -- other sellers' sales your scans saw (db.sales, 14 days), dated at their day's noon, as "seen" outcomes of their key;
  -- one under half the key's view is a snipe and stays out (rule 157), kept apart in k.left
  for _, e in ipairs(Core.salesList(QF.db.sales[c.house][tostring(id)], c.today)) do
    local name = keyName(e.g)
    local k, o = keys[name], { ask = e.p, out = "seen", t = e.d * 86400 + 43200 }
    if k and k.view and e.p < k.view.m / 2 then
      k.left = k.left or {}
      table.insert(k.left, o)
    else
      k = k or {}
      keys[name], k.outs = k, k.outs or {}
      table.insert(k.outs, o)
    end
  end
  m.items[id] = { keys = keys, all = all, mineLo = mineLo, mineN = mineN, lo1 = lo1, lo2 = lo2 }
  return m.items[id]
end

-- The suffix factors of one armor or weapon type ("class.sub") at this house's last scan: name -> number.
local function factorsOf(house, ty)
  local k = house .. ":" .. ty
  if factorMemo[k] then return factorMemo[k] end
  local out = {}
  for name, v in pairs(QF.db.sfx[house][ty] or NONE) do out[name] = tonumber(v:match("^[^:]+")) end
  factorMemo[k] = out
  return out
end

-- A suffix name's class in its pool at this house's last scan (docs/V3_EXPLORE_SPEC.md 5.4): "none" without a suffix;
-- "unknown" for a stale or missing table, an item with no pool or a name with no samples; never nil.
function QF.sfxClassOf(house, class, sub, name)
  if name == nil or name == "0" then return "none" end
  local m, pool, snap = QF.sfc[house], Core.sfxPool(class, sub), QF.db.snap[house]
  return m and snap and m.t == snap.t and pool and m.cls[pool] and m.cls[pool][name] or "unknown"
end

-- The cheapest of prices after leaving out one price equal to price; nil when none is left.
local function nextOf(prices, price)
  local cut, lo = false, nil
  for _, p in ipairs(prices) do
    if not cut and p == price then cut = true elseif not lo or p < lo then lo = p end
  end
  return lo
end

-- The seen and sold outcomes of one key, at their unit prices.
local function salesOf(k, out)
  for _, o in ipairs(k and k.outs or NONE) do
    if o.out == "seen" or o.out == "sold" then out[#out + 1] = o.ask end
  end
  return out
end

-- S-own: one of your posts of these outcomes expired or was cancelled in the last 7 days.
local function yoursBad(outs, c)
  local since = (c.now or QF.now()) - Core.BAR.ownDays * 86400
  for _, o in ipairs(outs or NONE) do
    if (o.out == "expired" or o.out == "cancel") and o.t >= since then return true end
  end
  return false
end

-- f.rEv: the resale's evidence; Solid only with a sale behind it.
local function resaleEv(f)
  if f.rIn.sale or f.ev ~= "Solid" then return f.ev end
  return "Some"
end

-- The login job's keys phase: every gear item's keys memo, as QF.fair would fill it on the spot. db.items only gains
-- keys meanwhile, so the next() walk may at most skip one: a memo that isn't filled is computed when read.
function UNIT.keys(j)
  if j.gen ~= gen then -- the memos were wiped: read the ledger again
    j.c = QF.ctx()
    memoFor(j.c.today)
    j.gen = gen
  end
  local items = QF.db.items
  if j.items ~= items then j.items, j.k = items, nil end -- replaced (QF.loadItems): start over
  local id = next(items, j.k)
  if id == nil then return true end
  j.k = id
  local f = facts[id]
  if f and Core.simGroup(f.class, f.sub, f.inv, f.q) then keysOf(j.c, id) end
end

-- The market phases (docs/V31_SPEC.md 5.3): classes (each snapshot item's ask samples and sale ratios into its suffix
-- pool), classify (each pool's suffix classes, into QF.sfc), supply (each history key's points, into QF.sup), for
-- the house's last scan; j.mk is their shared state. QF.onMarket fires when supply ends.
function UNIT.classes(j)
  if not j.mk then
    local house = QF.house()
    local mk = { house = house, today = QF.today(), snap = QF.db.snap[house], keys = {}, i = 0, pools = {} }
    j.mk = mk
    if not Core.snapFresh(mk.snap, mk.today) then
      mk.none, QF.sup[house], QF.sfc[house] = true, { none = true }, nil
      return true
    end
    for hk in pairs(mk.snap.i) do mk.keys[#mk.keys + 1] = hk end
  end
  local mk = j.mk
  mk.i = mk.i + 1
  local hk = mk.keys[mk.i]
  if not hk then
    mk.plist, mk.pi, mk.sfc = {}, 0, { t = mk.snap.t, cls = {}, why = {} }
    for pool in pairs(mk.pools) do mk.plist[#mk.plist + 1] = pool end
    return true
  end
  local id = tonumber(hk)
  local fx = id and QF.factsFor(id, nil, nil, true)
  local pool = fx and fx.class and Core.sfxPool(fx.class, fx.sub)
  if not pool then return end
  local str = mk.snap.i[hk]
  local med = Core.median(Core.snapPrices(str))
  if not med or med <= 0 then return end
  local P = mk.pools[pool] or {}
  mk.pools[pool] = P
  local function at(name) local x = P[name] or { f = {}, r = {} }; P[name] = x; return x end
  for name, ratio in pairs(Core.sfxSamples(Core.snapDecode(str), med, QF.sfxName)) do table.insert(at(name).f, ratio) end
  for _, e in ipairs(Core.salesList(QF.db.sales[mk.house][hk], mk.today)) do
    local name = e.g ~= "0" and QF.sfxName(e.g)
    if name then table.insert(at(name).r, e.p / med) end
  end
end

function UNIT.classify(j)
  local mk = j.mk
  if mk.none then return true end
  mk.pi = mk.pi + 1
  local pool = mk.plist[mk.pi]
  if not pool then
    QF.sfc[mk.house] = mk.sfc
    mk.hkeys, mk.hi, mk.sup = {}, 0, { t = mk.snap.t, d0 = Core.day(mk.snap.t), tot = {}, s = {}, memo = {} }
    for hk in pairs(QF.db.h[mk.house]) do mk.hkeys[#mk.hkeys + 1] = hk end
    return true
  end
  local cls, why = {}, {}
  for name, x in pairs(mk.pools[pool]) do
    local ns, sr, factor, nf = #x.r, Core.medianRaw(x.r), Core.sfxFactor(x.f), #x.f
    cls[name], why[name] = Core.sfxClass(ns, sr, factor, nf), { ns = ns, sr = sr, factor = factor, nf = nf }
  end
  mk.sfc.cls[pool], mk.sfc.why[pool] = cls, why
end

function UNIT.supply(j)
  local mk = j.mk
  if mk.none then return true end
  local sup = mk.sup
  mk.hi = mk.hi + 1
  local hk = mk.hkeys[mk.hi]
  if not hk then -- d1: the newest scanned day before d0 (a skipped calendar day is no scan)
    for d, n in pairs(sup.tot) do
      if d < sup.d0 and n > 0 and (not sup.d1 or d > sup.d1) then sup.d1 = d end
    end
    QF.sup[mk.house] = sup
    return true
  end
  for _, p in ipairs(Core.decode(QF.db.h[mk.house][hk])) do
    if p.d <= sup.d0 then
      sup.tot[p.d] = (sup.tot[p.d] or 0) + p.n
      sup.s[hk] = sup.s[hk] or {}
      sup.s[hk][p.d] = { n = p.n, med = p.med, min = p.min }
    end
  end
end

-- Are the market phases done for this house's last scan? Without a fresh snapshot there is nothing to read (S-known
-- refuses it). Not done and no job running (another house, say): the phases start.
function QF.marketReady(house)
  local snap = QF.db.snap[house]
  if not Core.snapFresh(snap, QF.today()) then return true end
  local s, c = QF.sup[house], QF.sfc[house]
  if s and s.t == snap.t and c and c.t == snap.t then return true end
  if not J then startJob(MARKET) end
  return false
end
function QF.needMarket() return not QF.marketReady(QF.house()) end

-- An item's supply on d0 and d1 (Core.supplyDay), memoized; nil, nil without a memo.
function QF.supplyOf(house, hk)
  local m = QF.sup[house]
  if not (m and m.s and hk) then return nil, nil end
  local x = m.memo[hk]
  if not x then
    x = { Core.supplyDay(m.s[hk], m.tot, m.d0), m.d1 and Core.supplyDay(m.s[hk], m.tot, m.d1) or {} }
    m.memo[hk] = x
  end
  return x[1], x[2]
end

-- Sell's answers into db.live (docs/V2_SELL_FOCUS_SPEC.md 23.3): one key's newest look, prices = the others' unit
-- prices it showed (a browse row: its cheapest), n = how many listings. Gear only. A house holds at most LIVE_KEYS keys
-- and LIVE_BYTES of saved text (as the game writes it): a new key past either is skipped, and so is a write that grows
-- the text past LIVE_BYTES (a key there is still replaced while it fits). Nothing is sent: only answers that arrived.
local LIVE_KEYS, LIVE_BYTES, liveN, liveB = 3000, 145000, { F = 0, G = 0 }, { F = 0, G = 0 }
local function keyBytes(name, str) return #name + #str + 12 end -- ["name"] = "str", and a line end
local function itemBytes(id) return #id + 14 end -- ["12345"] = { and }, each with a line end
function QF.recordLive(id, name, prices, n)
  local f, house = QF.factsFor(id), QF.house()
  if not (name and #prices > 0 and Core.simGroup(f.class, f.sub, f.inv, f.q)) then return end
  local live, hk, str = QF.db.live[house], tostring(id), Core.liveEncode(QF.now(), n, prices)
  local item = live[hk]
  local old = item and item[name]
  local b = liveB[house] + keyBytes(name, str) - (old and keyBytes(name, old) or 0) + (item and 0 or itemBytes(hk))
  if (not old and liveN[house] >= LIVE_KEYS) or (b > LIVE_BYTES and b > liveB[house]) then return end
  if not item then item = {}; live[hk] = item end
  liveN[house], liveB[house], item[name] = liveN[house] + (old and 0 or 1), b, str
  QF.fairChanged()
  QF.fire(QF.onLive, id)
end

-- db.live keeps the answers keep(t) says yes to (a scan: newer than it; the upkeep: within 3 days), and is recounted.
function QF.pruneLive(keep, house)
  for h, items in pairs(QF.db.live) do
    local n, b = 0, 0
    for id, keys in pairs(items) do
      for name, str in pairs(keys) do
        local t = tonumber(str:match("^(%d+):%d+:[%d,]+$")) -- Core.liveDecode's format; one match per key
        if (house and h ~= house) or (t and keep(t)) then n, b = n + 1, b + keyBytes(name, str) else keys[name] = nil end
      end
      if next(keys) == nil then items[id] = nil else b = b + itemBytes(id) end
    end
    liveN[h], liveB[h] = n, b
  end
end
-- Your posts that were up at the house's last snapshot (docs/V2_SELL_FOCUS_SPEC.md 7.2), by itemID (Core.yoursAt):
-- the listings of that scan that are yours. NONE without a fresh snapshot. Memoized on the ledger table and the
-- snapshot's time, so a new log or a new scan builds it again.
local mineMemo = {}
local function yoursAt(led, house, today)
  local snap = QF.db.snap[house]
  if not (led and led.events and Core.snapFresh(snap, today)) then return NONE end
  local m = mineMemo
  if m.led ~= led or m.t ~= snap.t or m.house ~= house then
    m.led, m.t, m.house, m.mine = led, snap.t, house, Core.yoursAt(Ledger.upAt(led.events, snap.t))
  end
  return m.mine
end

-- What fair value reads from the game and the ledger: a scan reads it once at its start, Snipe once per batch.
-- simX: the similar-items level window (a search's own; nil: opt.sim). mine: your listings at the last scan (7.2).
-- outs: your sales, expiries and cancels by itemID (gear's outcomes); now: the server time the model weighs ages from.
function QF.ctx(simX)
  local db, house, today = QF.db, QF.house(), QF.today()
  local led = QF.ledger and QF.ledger()
  return { house = house, today = today, now = QF.now(), copperOK = C_AuctionHouse.SupportsCopperValues(),
    simX = simX or db.opt.sim, asks = led and led.asks or NONE, sales = led and led.sales or NONE,
    cancels = led and led.cancels or NONE, outs = led and led.outs or NONE, mine = yoursAt(led, house, today),
    led = led, noScan = next(db.h[house]) == nil or next(db.items) == nil }
end


-- The Sell tab's similar listings (docs/V2_PHASE3_SPEC.md 5.1): every listing at the last scan of every item of id's
-- similar-items group within x levels, id itself included (a buyer sees its other suffixes too), or of id alone for
-- goods without a group; one { p, band, id, part, sfx, lvl, mine } per listing (band: its time-left band 0-3; part: the
-- snapshot group, "0" for none; lvl: its required level, else item level; mine: one of your posts up at the scan,
-- docs/V2_SELL_FOCUS_SPEC.md 7.2), cheapest first. { list = {}, stale = true } without a snapshot of the last 3 days.
function QF.similarListings(id, fx, x, c)
  c = c or QF.ctx()
  local snap = QF.db.snap[c.house]
  if not Core.snapFresh(snap, c.today) then return { list = {}, stale = true } end
  QF.needFacts()
  memoFor(c.today)
  local key = c.house .. ":" .. id .. ":" .. tostring(fx.req) .. ":" .. tostring(fx.ilvl) .. ":" .. x
  if listMemo[key] then return listMemo[key] end
  local g, mids = Core.simGroup(fx.class, fx.sub, fx.inv, fx.q), { id }
  if g then
    local mode, a = QF.lvlMode(), {}
    for _, mid in ipairs(groups[g] or NONE) do
      a.req, a.ilvl = levels(facts[mid], mode)
      if mid ~= id and Core.near(fx, a, x) then mids[#mids + 1] = mid end
    end
  end
  local list, mode = {}, QF.lvlMode()
  for _, mid in ipairs(mids) do
    local req, ilvl = levels(facts[mid] or NONE, mode)
    for part, toks in pairs(Core.snapDecode(snap.i[tostring(mid)])) do
      for _, tok in ipairs(toks) do
        list[#list + 1] = { p = math.floor(tok / 4), band = tok % 4, id = mid, part = part,
          sfx = part ~= "0" and QF.sfxName(part) or nil, lvl = req or ilvl }
      end
    end
  end
  Core.markYours(list, c.mine or NONE) -- in token order per item and part: one post marks one listing
  table.sort(list, function(a, b) return a.p < b.p end)
  local at = fx.req or fx.ilvl
  local m = { list = list, gear = g ~= nil, at = snap.t,
    range = at and ((fx.req and "req. " or "ilvl ") .. (at - x) .. "-" .. (at + x)) }
  listMemo[key] = m
  return m
end

-- Layer 2's listings: every listing of the item in this house's last snapshot, sorted unit prices ({} when it had
-- none); nil without a snapshot of the last 3 days (phase 1's rule then).
function QF.snapListed(house, hk, today)
  local snap = QF.db.snap[house]
  if not Core.snapFresh(snap, today) then return nil end
  local m = listedMemo[house] or {}
  listedMemo[house] = m
  if not m[hk] then m[hk] = Core.snapPrices(snap.i[hk]) end
  return m[hk]
end

-- Layer 1's scan sales: the unit prices of the item's sales in db.sales within 14 days, oldest first.
function QF.scanSalePrices(house, hk, today)
  local out = {}
  for i, e in ipairs(Core.salesList(QF.db.sales[house][hk], today)) do out[i] = e.p end
  return out
end

-- The suffix factor of fx.sfx (a name) for fx's armor or weapon type at this house's last scan, or nil.
function QF.sfxFactor(house, fx)
  local t = fx and fx.sfx and fx.class and fx.sub and QF.db.sfx[house][fx.class .. "." .. fx.sub]
  local v = t and t[fx.sfx]
  return v and tonumber(v:match("^[^:]+"))
end

-- Gear's fair value (docs/V2_SELL_FOCUS_SPEC.md 23): Core.fairSfx over the item's keys (its own key's view without
-- one listing at price) and those of every other item of its group g within c.simX levels. Adds key (the judged key),
-- all (the snapshot's others' listings of every suffix), name (the suffix name, "0": none, "?": unknown), simRange (the
-- similar items with your suffix: "req. 52-58"), w (listings' worth of your suffix) and range (the level window).
-- fx.sfx "?" (a Snipe row whose suffix is not known: a grouped browse row, or one not named yet): an item the data shows
-- with a suffix is priced on its other suffixes at factor 1 (the base value), one without as no suffix.
local function gearFair(id, c, price, fx, g)
  QF.needFacts()
  memoFor(c.today)
  local s, own = fx.sfx or "0", keysOf(c, id)
  if s == "?" then
    s = "0"
    for name in pairs(own.keys) do if name ~= "0" then s = "?" end end
  end
  local keys, k = own.keys, own.keys[s]
  if price and k and k.prices then -- a listing never prices itself
    keys = {}
    for n, v in pairs(own.keys) do keys[n] = v end
    keys[s] = { prices = k.prices, t = k.t, n = k.n, scan = k.scan, outs = k.outs, view = Core.liveView(k.prices, k.t, price) }
  end
  local items, mids, mode, a, x = { keys }, {}, QF.lvlMode(), {}, c.simX
  for _, mid in ipairs(groups[g] or NONE) do
    a.req, a.ilvl = levels(facts[mid], mode)
    if mid ~= id and Core.near(fx, a, x) then
      items[#items + 1] = keysOf(c, mid).keys
      mids[#items] = mid
    end
  end
  local f = Core.fairSfx({ t = c.now or QF.now(), sfx = s, items = items, factor = factorsOf(c.house, fx.class .. "." .. fx.sub) }, nil,
    c.memo) -- c.memo: a pass's own (Explore's job), else none
  local lo, hi
  for _, i in ipairs(f.simAt) do
    a.req, a.ilvl = levels(facts[mids[i]], mode)
    local l -- the level kind the range names
    if fx.req then l = a.req else l = a.ilvl end
    if l then lo, hi = math.min(lo or l, l), math.max(hi or l, l) end
  end
  local at = fx.req or fx.ilvl
  f.key, f.all, f.name, f.gear, f.w = keys[s], own.all, s, true, math.floor(f.n2 + f.n1 + 0.5)
  f.simRange = lo and ((fx.req and "req. " or "ilvl ") .. lo .. (hi > lo and ("-" .. hi) or ""))
  local ty = f.layer == "other" and C_Item.GetItemSubClassInfo(fx.class, fx.sub) -- "of the Knight plate lists at ..."
  f.ty = ty and ty ~= "" and ty:lower() or nil
  f.range = at and ((fx.req and "req. " or "ilvl ") .. (at - x) .. "-" .. (at + x))
  -- resale (docs/V31_SPEC.md 4.5): the item's sales (they cap R at 3 or more), else its similar items' (words only);
  -- the next copy with the listing itself left out
  if f.v and s ~= "?" then
    local ok, ps, from = own.keys[s], salesOf(own.keys[s], {}), "item"
    if #ps == 0 then
      from = "similar"
      for i = 2, #items do salesOf(items[i][s], ps) end
    end
    local nx = ok and ok.prices and nextOf(ok.prices, price)
    if ok and ok.prices and not nx and (ok.n or 0) > #ok.prices then -- a partial answer: the scan's, else a cluster
      nx = ok.sp and nextOf(ok.sp, price) or price
    end
    local mine = own.mineLo[s]
    if mine then nx = math.min(nx or math.huge, mine) end
    f.rIn = { fair = f.v, sale = Core.medianRaw(ps), ns = #ps > 0 and #ps or nil, salesFrom = #ps > 0 and from or nil,
      next = nx, mine = mine }
    f.r, f.rTerm = Core.resale(f.rIn)
    f.rEv = resaleEv(f)
    -- the one judge's facts (docs/V31_SPEC.md 5.2): sales of this key, and of this suffix on the similar items
    local lists = { ok and ok.outs or NONE }
    for i = 2, #items do
      local kk = s ~= "0" and items[i][s]
      if kk and kk.outs then lists[#lists + 1] = kk.outs end
    end
    local n14, newest, n7, at, nd = Core.saleEvidence(lists, c.today - 13, c.today - 6)
    f.j = { r = f.r, rEv = f.rEv, cls = QF.sfxClassOf(c.house, fx.class, fx.sub, s), q = fx.q, pool = Core.sfxPool(fx.class, fx.sub),
      newest = newest, newestSim = at ~= nil and at > 1, newestDay = nd, n14 = n14, n7 = n7,
      copies = (ok and ok.n or 0) + (own.mineN[s] or 0), copyCap = Core.copyCap(s, n7), lo1 = own.lo1, lo2 = own.lo2,
      yoursBad = yoursBad(ok and ok.outs, c), hk = tostring(id) }
  end
  return f
end

-- Fair value for one item, for a listing at price (nil: none judged). hk: its h key, tostring(itemID) or
-- "p:<species>" (pets have no similar items); fx: its facts, QF.factsFor(id) by default, with fx.sfx its suffix name.
-- One model for every caller (Sell, the tooltip, Snipe, Explore, Ledger, Price check, the logged fair): gear by its
-- suffix (gearFair), everything else Core.fair over its own listings and sales, with no similar items.
function QF.fair(hk, id, c, price, fx)
  c = c or QF.ctx()
  local db = QF.db
  local hist = db.h[c.house][hk]
  if id then fx = fx or QF.factsFor(id) end
  local g = fx and Core.simGroup(fx.class, fx.sub, fx.inv, fx.q)
  local f
  if g then
    f = gearFair(id, c, price, fx, g)
  else
    local mine = id and c.mine and c.mine[id]
    local own = Core.ownLayer(hist, c.today, id and c.asks[id] or nil, price, QF.snapListed(c.house, hk, c.today),
      mine and mine.prices)
    f = Core.fair({ own = own, sales = id and c.sales[id] or nil, scan = QF.scanSalePrices(c.house, hk, c.today),
      factor = QF.sfxFactor(c.house, fx) })
    f.gear = false
    if f.v then -- resale (4.3): its sales and the next listed copy; Limit: no own-copy cap for non-gear
      f.rIn = { fair = f.v, sale = f.vs, ns = f.ns > 0 and f.ns or nil, salesFrom = "item", next = own.list and own.list[1] }
      f.r, f.rTerm = Core.resale(f.rIn)
      f.rEv = resaleEv(f)
      -- the one judge's facts (5.2): its own sales only (seen and yours), its listings all one key
      local list, outs = {}, id and c.outs[id] or NONE
      for _, e in ipairs(Core.salesList(db.sales[c.house][hk], c.today)) do list[#list + 1] = { out = "seen", t = e.d * 86400, ask = e.p } end
      for _, o in ipairs(outs) do if o.out == "sold" then list[#list + 1] = o end end
      local n14, newest, n7 = Core.saleEvidence({ list }, c.today - 13, c.today - 6)
      local listed = QF.snapListed(c.house, hk, c.today) or NONE
      f.j = { r = f.r, rEv = f.rEv, q = fx and fx.q, newest = newest, n14 = n14, n7 = n7, copies = #listed,
        copyCap = Core.copyCap("0", n7), lo1 = listed[1], lo2 = listed[2], yoursBad = yoursBad(outs, c), hk = hk }
    end
  end
  f.hist, f.st, f.sfx = hist, Core.stats(hist, c.today), fx and fx.sfx
  if not f.v and c.noScan then f.why = "noscan" end
  return f
end

-- The judge's terms (docs/V31_SPEC.md 7.2): this house's cut, the 8 h deposit, the sell-through behind f, the vendor
-- price, an optional live resale r, a grouped row (nosfx) and the market facts m.
local function terms(c, vendor, f, r)
  local s0, s1 = QF.supplyOf(c.house, f.j and f.j.hk)
  return { cut = QF.db.opt.cut[c.house], deposit = QF.deposit(vendor, DEFAULT_DUR, c), str = f.st and f.st.str, vendor = vendor,
    r = r, nosfx = f.name == "?", m = { ready = QF.marketReady(c.house), fresh = Core.snapFresh(QF.db.snap[c.house], c.today),
      s0 = s0, s1 = s1 } }
end

-- The one judge for a listing at price (Core.verdict); r: a live resale (Explore's Check now).
function QF.verdict(price, f, rule, c, vendor, r)
  c = c or QF.ctx()
  return Core.verdict(price, f, rule, terms(c, vendor, f, r))
end

-- Gear's keys of one item (keysOf's: suffix name -> { prices, n, t, scan, view, outs, left }, others' listings only, each
-- suffix's newest look), for Price check's suffix menu and its Listed block. Memoized with keysOf.
function QF.itemKeys(id, c)
  c = c or QF.ctx()
  QF.needFacts()
  memoFor(c.today)
  return keysOf(c, id).keys
end

-- The house's sales days (docs/V043_SPEC.md 2, Sold): how many days in the last 14 db.sales holds a sale of any item
-- on, the window seen sales are paced over (a sale is seen only between two scans a few hours apart, so not db.h's).
function QF.salesDays(house, today)
  local k = house .. ":" .. today
  if not daysMemo[k] then
    local byDay, n = {}, 0
    for _, str in pairs(QF.db.sales[house] or NONE) do Core.salesBytes(str, byDay) end
    for d in pairs(byDay) do if d > today - 14 then n = n + 1 end end
    daysMemo[k] = n
  end
  return daysMemo[k]
end

-- Good buy up to (7.3): g, or nil and the gate; the judge's facts x (x.base, x.V, x.r); and the price math alone,
-- Core.goodBuy on V with no gate (docs/V043_SPEC.md 16). Nothing without a fair value.
function QF.goodBuy(f, rule, c, vendor)
  if not f.v then return nil end
  local o = terms(c or QF.ctx(), vendor, f)
  local x = Core.judgeX(f.j, nil, {}, o)
  local g, gate = Core.goodBuyAt(x, rule, o)
  return g, gate, x, x.V and Core.goodBuy(x.V, rule, o)
end

-- The price-free judge's f (the tooltip, Price check with no price): QF.fair at the cheapest listed copy, so that copy is
-- left out of its own next copy, as Explore and Snipe judge it; a Good buy up to and a steal then agree (7.3). Its fair
-- value leaves that copy out too; when that differs from the Fair value line (QF.fair with no price), rIn.lowOut says so.
function QF.fairAtLow(hk, id, c, fx)
  local f = QF.fair(hk, id, c, nil, fx)
  local lo = f.rIn and f.rIn.next
  if not lo then return f end
  local g = QF.fair(hk, id, c, lo, fx)
  if g.rIn and g.v ~= f.v then g.rIn.lowOut = true end
  return g
end

-- Fair value, evidence, weight, the itemID's history string and the whole QF.fair table, for every caller outside
-- Snipe: the link key's suffix applies, as on the tooltip. c optional.
function QF.market(key, itemID, c, price)
  itemID = itemID or (key and Core.itemIDFromKey(key))
  local fx = itemID and QF.factsFor(itemID)
  if fx then fx.sfx = QF.sfxOfKey(key) end
  local f = QF.fair(itemID and tostring(itemID) or key, itemID, c or QF.ctx(), price, fx)
  return f.v, f.ev, f.w, f.hist, f
end

-- A saved search's deal rule (its Evidence at least: s.minEv; Some without one, and for an old Thin); the default rule.
function QF.ruleOf(s)
  return { maxPct = s.maxPct or 0, minProfit = s.minProfit or 0, minEv = s.minEv == "Solid" and "Solid" or "Some", vendor = s.vendor }
end
function QF.defaultRule()
  local o = QF.db.opt
  return { maxPct = o.defaultMaxPct, minProfit = o.defaultMinProfit, minEv = "Some", vendor = false }
end

local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
local function ago(s)
  return s >= 2 * 86400 and math.floor(s / 86400) .. " days" or s >= 3600 and math.floor(s / 3600) .. " h" or math.floor(s / 60) .. " min"
end
local function pctText(x) return math.floor(x * 100 + 0.5) .. "%" end

-- Pool words (docs/V3_EXPLORE_SPEC.md 12.3).
local POOLW = { ["4.1"] = "cloth", ["4.2"] = "leather", ["4.3"] = "mail", ["4.4"] = "plate", ["4.6"] = "shields",
  ["4.0"] = "jewelry & other", ["W.1H"] = "one-handed weapons", ["W.2H"] = "two-handed weapons", ["W.staff"] = "staves",
  ["W.ranged"] = "ranged weapons", ["W.wand"] = "wands" }
function QF.poolWord(pool) return POOLW[pool] or "armor" end

local function salesNote(t) return " (" .. plural(t.ns or 0, "sale") .. (t.salesFrom == "similar" and ", similar items" or "") .. ")" end
-- A resale term in words (docs/V31_SPEC.md 4.5): t is f.rIn (or a live copy).
function QF.termWords(term, t)
  local mm = function(c) return QF.money(c, "price") end
  if not t then return "no resale value with enough data" end
  if term == "sales" then return "sells for " .. mm(math.floor(t.sale)) .. salesNote(t) end
  if term == "next" then return "next copy lists at " .. mm(t.next) end
  return "fair value " .. mm(t.fair) .. (t.lowOut and " without the cheapest copy" or "") .. (t.sale and salesNote(t) or "")
end
-- Where the judge's base comes from: the newest sale when it is under the resale (V < R), else the resale's term.
function QF.resaleWords(x, term, t)
  if x.V and x.r and x.V < x.r then return "newest sale " .. QF.money(x.V, "price") .. (x.newestSim and " (similar items)" or "") end
  return QF.termWords(term, t)
end

-- One gate in words (docs/V31_SPEC.md 14.1): form "word" (meta lines, Price check's verdict line, Explore's row line 2,
-- the near misses, the tooltip) or "long" (Snipe's verdict line, tooltips, detail strips). x: the judge's facts; rule:
-- the rule in use (rule.src "explore": Explore's boxes, named At most and Min profit). listed counts this item + suffix;
-- a named suffix's long known, flooded, growing and sliding say " (all suffixes)" (docs/V043_SPEC.md G). mm: the vendor
-- price's money mode, "price" by default (Price check's hovers pass "table", docs/V043_SPEC.md 17.1).
local function worse(a, b, hi)
  if a and b then return hi and math.max(a, b) or math.min(a, b) end
  return a or b
end
function QF.gateWords(gate, x, rule, form, mm)
  x, rule = x or NONE, rule or NONE
  local long, ex, s0, s1 = form == "long", rule.src == "explore", x.s0 or NONE, x.s1 or NONE
  local pool, all = QF.poolWord(x.pool), (x.cls and x.cls ~= "none") and " (all suffixes)" or ""
  if gate == "reading" then return long and "reading your last scan: judged when it ends" or "reading your last scan" end
  if gate == "vendor" then return long and ("a vendor pays " .. QF.money(x.vendor or 0, mm or "price") .. ", about this price") or "vendor price" end
  if gate == "suffix" then
    if x.cls == "none" then return long and "no suffix: Uncommon items need a good one" or "no good suffix" end
    if x.cls == "mid" then return long and ("an average suffix for " .. pool .. " (Uncommon items need a good one)") or "average suffix" end
    return long and ("a bad suffix for " .. pool) or "bad suffix"
  end
  -- no scan in 3 days: suffix classes and sales are gone, so these gates have one cause
  if x.fresh == false and (gate == "unknown" or gate == "evidence" or gate == "known") then
    return long and "no scan in the last 3 days" or "no recent scan"
  end
  if gate == "unknown" then return long and ("too little data on this suffix" .. (x.pool and (" for " .. pool) or "")) or "too little suffix data" end
  if gate == "evidence" then
    if not long then return "too little data" end
    if not x.r then return "no resale value" end
    if x.rEv ~= "Some" and x.rEv ~= "Solid" then return "the resale rests on thin data" end
    return (x.cls == nil or x.cls == "none") and "no sale of this item in 14 days"
      or "no sale of this item + suffix, or of this suffix on similar items, in 14 days"
  end
  if gate == "price" then
    local mp = rule.maxPct or 0
    local at = x.p and x.base and (Core.band(x.p, x.base) .. "% of resale") or "the price"
    if mp <= 0 then return long and (at .. ": above resale") or "above resale" end
    if not long then return ex and "over your At most" or ("over your " .. pctText(mp) .. " limit") end
    return at .. ", over your " .. (ex and ("At most " .. pctText(mp)) or (pctText(mp) .. " limit"))
  end
  if gate == "profit" then
    local mine = ex and "your Min profit" or ("your " .. Core.goldText(rule.minProfit or 0) .. " minimum")
    if not long then return "under " .. mine end
    return (x.profit and ("only " .. QF.money(x.profit, "signed") .. " profit") or "no price leaves enough profit") .. ", under "
      .. (ex and ("your Min profit " .. Core.goldText(rule.minProfit or 0)) or mine)
  end
  if gate == "known" then
    if not long then return "too little data" end
    return "too few days of supply history" .. all
  end
  if gate == "listed" then
    if not long then return "too many copies" end
    local B = Core.BAR
    return "too many copies listed: " .. (x.copies or 0) .. " (at most " .. math.min(B.depth - 1, x.copyCap or B.copies) .. ")"
  end
  if gate == "flooded" then
    return long and ("flooded, %.1fx usual supply"):format(worse(s0.ratio, s1.ratio, true) or 0) .. all or "flooded"
  end
  if gate == "growing" then
    return long and ("supply growing, %.1fx in 2 days"):format(worse(s0.growth, s1.growth, true) or 0) .. all or "supply growing"
  end
  if gate == "sliding" then
    return long and ("prices sliding, " .. math.floor((1 - (worse(x.slide0, x.slide1) or 1)) * 100 + 0.5) .. "% under usual" .. all)
      or "prices sliding"
  end
  if gate == "yours" then return long and "yours did not sell this week" or "yours did not sell" end
  return gate
end

-- Gear's words (docs/V2_SELL_FOCUS_SPEC.md 23.4): your suffix as written after a noun ("of the Knight", "without a
-- suffix") and after "scaled to" ("the Knight", "no suffix").
local function ofSfx(f) return f.name == "0" and "without a suffix" or f.name == "?" and "of an unknown suffix" or f.name end
local function scaled(f) -- "?": scaled to nothing, said plainly
  return f.name == "?" and " (its own suffix is unknown)" or (", scaled to " .. (f.name == "0" and "no suffix" or (f.name:gsub("^of ", ""))))
end

-- The judged key's outcomes: your sales (ns, their low lo), others' seen sales (nv, lv) and the expiries the value used
-- (ex: the cheapest ne of them, cheapest first; an expiry only joins under the rest). Price check's hover rows read it.
function QF.keyFacts(f)
  local k, x, ex = f.key or NONE, { ns = 0, nv = 0, ne = f.own and f.own.ne or 0 }, {}
  for _, o in ipairs(k.outs or NONE) do
    if o.out == "sold" then x.ns, x.lo = x.ns + 1, math.min(x.lo or o.ask, o.ask)
    elseif o.out == "seen" then x.nv, x.lv = x.nv + 1, math.min(x.lv or o.ask, o.ask)
    else ex[#ex + 1] = o end
  end
  table.sort(ex, function(a, b) return a.ask < b.ask end)
  x.ex = {}
  for i = 1, x.ne do x.ex[i] = ex[i] end
  return x
end

-- The judged key: its listings ("3 listed from 6g 83s", long: with when), your sales and the expiries the value used
-- (QF.keyFacts). Each nil when there is none.
local function keyParts(f, long)
  local k, now, x = f.key or NONE, QF.now(), QF.keyFacts(f)
  local listed, sold, expired, seen
  if k.prices and #k.prices > 0 then
    local lo = k.prices[1]
    for _, p in ipairs(k.prices) do lo = math.min(lo, p) end
    listed = k.n .. " listed from " .. QF.money(lo, "price") .. (not long and "" or k.scan
      and (" at your last scan, " .. ago(now - k.t) .. " ago") or (", checked " .. ago(now - k.t) .. " ago"))
  end
  if x.ns > 0 then sold = long and ("You sold " .. x.ns .. " here (from " .. QF.money(x.lo, "price") .. ")") or ("you sold " .. x.ns) end
  if x.nv > 0 then
    seen = long and (x.nv .. " sold by others at your scans (from " .. QF.money(x.lv, "price") .. ")") or (x.nv .. " seen sold")
  end
  local ne, ex = x.ne, x.ex
  if ne > 0 then
    local kind = {}
    for i = 1, ne do kind[ex[i].out] = true end
    local verb = not kind.cancel and "expired" or kind.expired and "expired or were cancelled" or ne == 1 and "was cancelled"
      or "were cancelled"
    expired = (ne == 1 and "1 of your posts" or (ne .. " of your posts")) .. " " .. verb .. " " .. (ex[ne].ask > ex[1].ask and "from " or "at ")
      .. QF.money(ex[1].ask, "price") .. (long and ", so it stays under that" or "")
  end
  return listed, sold, expired, seen
end

-- The layers behind a fair value. Gear: the layer that drove it, short "this item of the Knight: 3 listed from 6g 83s;
-- you sold 3" or long "Mostly this item of the Knight (50%): 3 listed from 6g 83s, checked 2 min ago · similar items of
-- the Knight 37% (3, req. 52-58) · other suffixes 13%. You sold 3 here (from 4g 66s)" (no closing period). Other goods:
-- "4 similar items, 3 listings" (long: with the level range and "at your last scan").
function QF.fairSources(f, long)
  if f.gear then
    if not f.layer then return QF.fairWhy(f) end
    local listed, sold, expired, seen = keyParts(f, long)
    local of, main = ofSfx(f), nil
    local sim = f.nsim .. (long and "" or (" similar " .. (f.nsim == 1 and "item " or "items ") .. of))
      .. (f.simRange and (long and ", " or " (") .. f.simRange .. (long and "" or ")") or "")
    if not long then
      if f.layer == "similar" then return sim end
      if f.layer == "other" then return "other suffixes" .. scaled(f) end
      local p = {}
      for _, x in ipairs({ listed or false, sold or false, seen or false, expired or false }) do if x then p[#p + 1] = x end end
      return "this item " .. of .. ": " .. table.concat(p, "; ")
    end
    local share = { item = f.s2, similar = f.s1, other = f.s0 }
    local p = {}
    for _, layer in ipairs({ "item", "similar", "other" }) do
      local x = share[layer]
      if layer == f.layer then
        local head = "Mostly " .. (layer == "item" and ("this item " .. of) or layer == "similar" and ("similar items " .. of)
          or "other suffixes of this and similar items" .. scaled(f))
        if layer == "item" then
          main = head .. " (" .. pctText(x) .. "): " .. (listed or (sold or expired or not seen) and "your posts" or "sales seen")
        elseif layer == "similar" then
          main = head .. " (" .. pctText(x) .. "): " .. plural(f.nsim, "item") .. (f.simRange and (", " .. f.simRange) or "")
            .. (f.mid and (", middle " .. QF.money(f.mid, "price")) or "")
        else
          main = head .. ((f.factor and pctText(f.factor) ~= "100%") and (' ("' .. f.name .. '"' .. (f.ty and (" " .. f.ty) or "")
            .. " lists at " .. pctText(f.factor) .. " of other suffixes)") or "")
        end
      elseif math.floor(x * 100 + 0.5) >= 1 then
        p[#p + 1] = layer == "item" and ("this item " .. pctText(x) .. (listed and (" (" .. listed .. ")") or ""))
          or layer == "similar" and ("similar items " .. of .. " " .. pctText(x) .. " (" .. sim .. ")")
          or ("other suffixes " .. pctText(x))
      end
    end
    table.insert(p, 1, main)
    local s = table.concat(p, " · ")
    if sold then s = s .. ". " .. sold end
    if seen then s = s .. ". " .. seen end
    if expired then s = s .. ". " .. (expired:gsub("^%l", string.upper)) end
    return s
  end
  local p = {}
  if f.wm > 0 then p[#p + 1] = plural(f.nm, "similar item") .. (long and f.range and (" (" .. f.range .. ")") or "") end
  if f.wo > 0 then p[#p + 1] = plural(f.no, "listing") .. (long and " at your last scan" or "") end
  if f.ws > 0 then p[#p + 1] = plural(f.ns, "sale") end
  return table.concat(p, ", ") .. (f.vary and ", prices vary a lot" or "")
end

-- Why there is no fair value, in fairSources' short words (a row's line 3): "No price: no history";
-- gear: "No price: nothing of the Knight in 3 days" or "No price: prices of the Knight vary a lot".
function QF.fairWhy(f)
  if f.why == "noscan" then return "No price · no scan yet" end
  if f.gear then
    local of = ofSfx(f)
    if f.name == "?" then return "No price: its suffix is unknown, and no other suffix to go by" end
    if f.why == "vary" then return "No price: prices " .. of .. " vary a lot" end
    return "No price: nothing " .. of .. " in 3 days"
  end
  if f.why == "vary" then return "No price: prices vary a lot" end
  local p = {}
  p[#p + 1] = not f.has and "no history" or f.no == 0 and "no listings" or plural(f.no, "listing")
  return "No price: " .. table.concat(p, ", ")
end

-- Tooltip

-- The QuickFlips block under Blizzard's lines (docs/V2_PHASE2B_SPEC.md 12.1): label / value lines in plain words.
TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
  if not QF.db or tt:IsForbidden() or not tt.GetItem then return end
  local name, link = tt:GetItem()
  -- tooltip data from SetItemKey (Blizzard's Browse rows) may carry no link, only the itemID
  local key = QF.keyFromLink(link) or (data and data.id and QF.idKey(data.id))
  if not key then return end
  local id, c = Core.itemIDFromKey(key), QF.ctx()
  -- over a Snipe row (UI.lua's row tooltip sets QF.snipe.tip): that row's price, facts and search rule, so the
  -- tooltip shows exactly the row's fair value; anywhere else no price and the default rule
  local tip, price, fx, rule = QF.snipe and QF.snipe.tip
  local sfx = QF.sfxOfKey(key) -- the link's suffix; a Snipe row's own (by name or itemSuffix id) over it
  if tt == GameTooltip and tip and GameTooltip:IsOwned(tip.r) and tip.r.item == tip.d then
    price, rule = tip.d.row.min, QF.ruleOf(tip.d.search)
    fx, sfx = id and QF.factsFor(id, tip.d.row.itemKey, tip.d.quality), tip.d.sfx or "?" -- as Sniper.lua's judge
    c = QF.ctx(tip.d.search.sim)
  end
  local ffx = fx or (id and QF.factsFor(id))
  if ffx then ffx.sfx = sfx end
  local f = QF.fair(id and tostring(id) or key, id, c, price, ffx)
  local lines, m = {}, QF.money
  rule = rule or QF.defaultRule()
  local gf = price and f or QF.fairAtLow(id and tostring(id) or key, id, c, ffx)
  local good, gate, x = QF.goodBuy(gf, rule, c, fx and fx.vendor or select(11, C_Item.GetItemInfo(link or data.id)))
  if f.v then
    lines[#lines + 1] = { "Fair value", m(f.v, "table") .. " · " .. f.ev .. " evidence" }
    if x and x.r then lines[#lines + 1] = { "Resale", m(x.base, "table") .. " · " .. QF.resaleWords(x, gf.rTerm, gf.rIn) } end
    if f.p25 and f.p75 then lines[#lines + 1] = { "Typical", m(f.p25, "table") .. " - " .. m(f.p75, "table") } end
  elseif f.why == "noscan" or f.gear then -- say why there is no price: gear needs a scan in the last 3 days
    lines[#lines + 1] = { "Fair value", f.why == "noscan" and "none yet: press Scan at the Auction House"
      or (QF.fairWhy(f):gsub("^No price: ", "none: ")) }
  end
  if f.gear then -- this item + suffix's own listings and your outcomes, and the layer that drove it (Sell spec 23.4)
    local k, of = f.key or NONE, ofSfx(f)
    if k.prices and #k.prices > 0 then
      local lo = k.prices[1]
      for _, p in ipairs(k.prices) do lo = math.min(lo, p) end
      lines[#lines + 1] = { "Listed", k.scan and (k.n .. " " .. of .. " at your last scan (" .. f.all .. " all suffixes)")
        or (k.n .. " " .. of .. " from " .. m(lo, "price") .. " (checked " .. ago(QF.now() - k.t) .. " ago)") }
    elseif f.name ~= "?" and Core.snapFresh(QF.db.snap[c.house], c.today) then
      lines[#lines + 1] = { "Listed", "none " .. of .. " at your last scan (" .. f.all .. " all suffixes)" }
    end
    local n = { sold = 0, expired = 0, cancel = 0 }
    for _, o in ipairs(k.outs or NONE) do n[o.out] = (n[o.out] or 0) + 1 end
    local y = {}
    if n.sold > 0 then y[#y + 1] = n.sold .. " sold" end
    if n.expired > 0 then y[#y + 1] = n.expired .. " expired" end
    if n.cancel > 0 then y[#y + 1] = n.cancel .. " cancelled" end
    lines[#lines + 1] = { "Your posts", #y > 0 and (table.concat(y, ", ") .. " (14 days, this suffix)") or "none yet" }
    if n.seen then lines[#lines + 1] = { "Others sold", n.seen .. " seen at your scans (14 days, this suffix)" } end
    if f.v then lines[#lines + 1] = { "Mostly", QF.fairSources(f) } end
  else
    if Core.snapFresh(QF.db.snap[c.house], c.today) then
      lines[#lines + 1] = { "At last scan", f.no > 0 and (f.no .. " listed (all suffixes)") or "none listed" }
    end
    lines[#lines + 1] = { "Sells", f.ns > 0 and (plural(f.ns, "sale") .. " seen (14 days)") or "not seen yet" }
  end
  if good then
    lines[#lines + 1] = { "Good buy up to", m(good, "table") }
  elseif gate then -- the one judge's reason (docs/V31_SPEC.md 10)
    lines[#lines + 1] = { "Good buy up to", gate == "reading" and "none yet: reading your last scan" or ("none: " .. QF.gateWords(gate, x, rule, "word")) }
  end
  -- this name in the ledger: QF.ledger() (Mail.lua) is cached, so a tooltip never replays the log
  local led = QF.ledger and QF.ledger()
  local mine = led and led.byName[nameOf(link) or name]
  local it, sold = mine and mine.item, mine and mine.flips[#mine.flips]
  local you = {}
  if lastBuy[key] then you[#you + 1] = "bought " .. m(lastBuy[key], "exact") end
  if sold then you[#you + 1] = "sold " .. m(sold.ask or sold.net, "exact") end
  if mine and #mine.open > 0 then you[#you + 1] = "holding " .. #mine.open end
  lines[#lines + 1] = { "You", #you > 0 and table.concat(you, " · ") or "no trades yet" }
  local pct = f.v and f.factor and (not f.gear or f.layer == "other") and math.floor(f.factor * 100 + 0.5)
  if pct and pct ~= 100 then
    local ty = C_Item.GetItemSubClassInfo(ffx.class, ffx.sub)
    lines[#lines + 1] = { "Suffix", f.sfx .. (ty and (" " .. ty:lower()) or "") .. " usually lists at " .. pct
      .. "% of the price of other suffixes" }
  end
  local trap, why = Core.isTrap(it, f.st)
  if trap then lines[#lines + 1] = { "Risky: " .. why } end
  tt:AddLine(" ")
  tt:AddLine("QuickFlips", 1, 0.82, 0)
  for _, l in ipairs(lines) do
    if l[2] then tt:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1) else tt:AddLine(l[1], 1, 0.54, 0.48) end -- Risky: minus ff8a7a
  end
end)

-- Events
local ev, cacheN = {}, 0
local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...) ev[event](...) end)

function ev.ADDON_LOADED(name)
  if name ~= "QuickFlips" then return end
  frame:UnregisterEvent("ADDON_LOADED")
  QuickFlipsDB = QuickFlipsDB or {}
  local db = QuickFlipsDB
  if not db.max70 then -- 0.4.1: At most's default went from 60% to 70%; a stored 60% moves once, any other % stays
    if db.opt and db.opt.defaultMaxPct == 0.6 then db.opt.defaultMaxPct = 0.7 end
    db.max70 = true
  end
  fill(db, defaults())
  QF.db = db
  for sfx, parts in pairs(db.sfxBonus) do
    for part in pairs(parts) do partName[part] = sfx end
  end
  local bases, names = {}, {} -- one GetItemInfo per item; link key -> its name in a log link
  for _, r in ipairs(db.log) do
    remember(r)
    local id = r.link and tonumber(r.link:match("item:(%d+)")) -- suffixes and their bonuses from the log, as scan rows learn them
    if id then
      local key = QF.keyFromLink(r.link)
      names[key] = nameOf(r.link) or names[key] or r.name -- a later "[]" link keeps the name already found
      if bases[id] == nil then bases[id] = C_Item.GetItemInfo(id) or false end
      if bases[id] then QF.learnSuffix(names[key], bases[id], nil, key) end
    end
  end
  for ks, key in pairs(db.keymap) do
    local sfx = tonumber(ks:match("^%d+:%d+:(%d+)")) or 0
    if ks:match("^%d+:0:0:0$") then
      db.keymap[ks] = nil -- taught by a generic item search: its first row was any suffix (R9)
    elseif names[key] and sfx > 0 then -- a suffix variant, so its log name needs no base name; seeds db.sfxId
      QF.learnSuffix(names[key], nil, true, key, sfx)
    end
  end
  db.opt.minDays = nil -- retired with the median-of-minimums value
  -- retired in v2 phase 5: the old suggestion cards' dismissals and the scan's deal, flood and hour lists (docs/V2_PHASE5_SPEC.md 13.4, 19)
  db.dismissed, db.scanDeals, db.flooded, db.hours = nil, nil, nil, nil
  for id, list in pairs(db.mailSeen) do
    if type(list) == "table" then
      for k = #list, 1, -1 do
        if list[k] < QF.now() then table.remove(list, k) end
      end
    end
    if type(list) ~= "table" or #list == 0 then db.mailSeen[id] = nil end
  end
  QF.pruneLive(function() return true end) -- counts db.live's keys (a string that does not decode goes)
  -- the decode, the one-time migration (v 1) or the daily prune, and the memos: sliced after login, not here
  upkeepOn = (db.v or 1) < 2 or db.pruned ~= QF.today()
  startJob(upkeepOn and { "facts", "upkeep", "keys", "classes", "classify", "supply" } or { "facts", "keys", "classes", "classify", "supply" },
    QF.today())
  QF.fire(QF.onReady)
end

function ev.AUCTION_HOUSE_SHOW()
  QF.ahOpen = true
  QF.fire(QF.onAH, true)
end

function ev.AUCTION_HOUSE_CLOSED()
  QF.ahOpen = false
  wipe(QF.auctionCache)
  cacheN = 0
  QF.fire(QF.onAH, false)
end

-- Every item search, ours or Blizzard's: remember the rows (for buy capture) and the link key.
function ev.ITEM_SEARCH_RESULTS_UPDATED(itemKey)
  local n = C_AuctionHouse.GetNumItemSearchResults(itemKey)
  if cacheN + n > CACHE_MAX then
    wipe(QF.auctionCache)
    cacheN = 0
  end
  -- only a specific ItemKey teaches the keymap: a generic id:0:0:0 search returns every suffix (R9)
  local learned = not ((itemKey.itemLevel or 0) > 0 or (itemKey.itemSuffix or 0) > 0 or (itemKey.battlePetSpeciesID or 0) > 0)
  for i = 1, n do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if r then
      local key = QF.keyFromLink(r.itemLink)
      local sfx = (r.itemKey or itemKey).itemSuffix or 0
      if sfx > 0 then QF.learnSuffix(nameOf(r.itemLink), nil, true, key, sfx) end -- a suffix variant's name, bonus and id
      if not QF.auctionCache[r.auctionID] then cacheN = cacheN + 1 end
      QF.auctionCache[r.auctionID] = { link = r.itemLink, buyout = r.buyoutAmount, qty = r.quantity, key = key, itemKey = r.itemKey }
      if key and not learned then
        learned = true
        QF.db.keymap[Core.itemKeyString(itemKey)] = key
      end
    end
  end
end
-- Blizzard's item list loads more rows as you scroll; buys from those must be captured too
ev.ITEM_SEARCH_RESULTS_ADDED = ev.ITEM_SEARCH_RESULTS_UPDATED

-- Fires for buys in Blizzard's UI too. AUCTION_CANCELED also fires for a bought auction, so it is not used.
function ev.AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID)
  local c = QF.auctionCache[auctionID]
  if not c then return end
  QF.auctionCache[auctionID] = nil
  cacheN = cacheN - 1
  QF.logEvent({ e = "buy", id = auctionID, link = c.link, key = c.key, name = QF.itemName(c.link), amt = c.buyout })
end

-- The one CREATED listener that books: SellUI.lua's QF.claimPost says which of its posts this is (nil: not ours, a
-- Blizzard Sell tab post, logged unfilled and filled from the owned auctions below; false: ours, logged by SellUI.lua
-- once the copy it made has left the bags).
function ev.AUCTION_HOUSE_AUCTION_CREATED(auctionID)
  local e = QF.claimPost and QF.claimPost(auctionID)
  if e == false then return end
  e = e or {}
  e.e, e.id = "post", auctionID
  QF.logEvent(e)
end

-- Blizzard's Auctions tab queries owned auctions itself; we only read the result.
function ev.OWNED_AUCTIONS_UPDATED()
  if next(unfilled) == nil then return end
  local filled = {}
  for _, a in ipairs(C_AuctionHouse.GetOwnedAuctions()) do
    local r = unfilled[a.auctionID]
    if r and a.itemLink then
      r.link, r.key, r.name, r.amt = a.itemLink, QF.keyFromLink(a.itemLink), QF.itemName(a.itemLink), a.buyoutAmount
      r.qty = a.quantity
      pending[r] = true -- the post now joins the ledger replay: fixNames reports it (or names it later)
      -- deposit from the posted duration, worked back from the time left
      local minS, maxS
      if a.timeLeft then minS, maxS = C_AuctionHouse.GetTimeLeftBandInfo(a.timeLeft) end
      local dur = Ledger.postDuration(a.timeLeftSeconds, minS, maxS, QF.now() - r.t)
      local vendor = select(11, C_Item.GetItemInfo(a.itemLink))
      if dur and vendor then r.dep, r.dur = QF.deposit(vendor, dur) * (a.quantity or 1), dur end
      unfilled[a.auctionID] = nil
      filled[#filled + 1] = r
    end
  end
  -- after the fill, so the ledger the fair value's context builds sees the filled posts
  for _, r in ipairs(filled) do
    if r.key and not r.fair then r.fair, r.fairEv = QF.market(r.key) end
  end
end

for name in pairs(ev) do frame:RegisterEvent(name) end

-- Slash command
local function count(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

local function stats()
  local db = QF.db
  local age = db.lastScan > 0 and (math.floor((QF.now() - db.lastScan) / 60) .. " min ago") or "never"
  QF.say(("faction AH %d items, goblin AH %d items, %d log events"):format(count(db.h.F), count(db.h.G), #db.log))
  QF.say("last scan sent: " .. age .. (QF.scanSkipped and (", " .. QF.scanSkipped .. " rows skipped (no item data)") or ""))
  local n, bytes = 0, 0
  for _, v in pairs(db.items) do n, bytes = n + 1, bytes + #v + 16 end
  QF.say(("items: %d known (about %.1f KB)"):format(n, bytes / 1024))
  -- phase 2a: the snapshot, sales, suffix factors, time-left values and the saved data's size (estimates)
  local house, today = QF.house(), QF.today()
  local function size(t) -- strings: #value + 16 each
    local b = 0
    for _, v in pairs(t or NONE) do b = b + #v + 16 end
    return b
  end
  local snap = db.snap[house]
  if snap then
    local g, l = 0, 0
    for _, v in pairs(snap.i) do
      for _ in v:gmatch("[^;]+") do g = g + 1 end
      for _ in v:gmatch("[=,][0-9a-z]+") do l = l + 1 end
    end
    QF.say(("snapshot: %d listings in %d groups over %d items, about %.2f MB, %s ago")
      :format(l, g, count(snap.i), size(snap.i) / 1e6, ago(QF.now() - snap.t)))
  else
    QF.say("snapshot: none yet (a scan makes one)")
  end
  local p = QF.scanPair
  if p then QF.say(("last pair: %d sales seen, gap %d min"):format(p.sales, math.floor(p.gap / 60 + 0.5)))
  elseif QF.scanTL then QF.say("last scan: first scan here, no pair") end
  local ns, ni = 0, 0
  for _, v in pairs(db.sales[house]) do
    local n = #Core.salesList(v, today)
    if n > 0 then ns, ni = ns + n, ni + 1 end
  end
  QF.say(("sales seen: %d over %d items in the last 14 days"):format(ns, ni))
  local k = 0
  for _, t in pairs(db.sfx[house] or NONE) do k = k + count(t) end
  QF.say(("suffix factors: %d suffix and type pairs with 10+ samples"):format(k))
  local tl = QF.scanTL
  if tl then QF.say(("time left (last scan): 1: %d, 2: %d, 3: %d, 4: %d, other: %d"):format(tl[1], tl[2], tl[3], tl[4], tl.other)) end
  local hB, sB, iB, saB, lB, lv, lvB, nB = 0, 0, size(db.items), 0, 0, 0, 0, size(db.names) -- db.scanAt: a few numbers
  for _, h in ipairs({ "F", "G" }) do
    hB, saB = hB + size(db.h[h]), saB + size(db.sales[h])
    sB = sB + size(db.snap[h] and db.snap[h].i)
    for _, keys in pairs(db.live[h]) do lv, lvB = lv + count(keys), lvB + size(keys) + 16 end
  end
  for _, r in ipairs(db.log) do
    lB = lB + 4
    for f, v in pairs(r) do lB = lB + #f + #tostring(v) + 8 end
  end
  local mb = function(b) return ("%.2f"):format(b / 1e6) end
  QF.say(("saved data: about %s MB (history %s, snapshot %s, items %s, names %s, sales %s, log %s, live %d keys %s)")
    :format(mb(hB + sB + iB + nB + saB + lB + lvB), mb(hB), mb(sB), mb(iB), mb(nB), mb(saB), mb(lB), lv, mb(lvB)))
  -- phase 3: open check 12, from the last Sell post this session (session memory, no request); a Post all: how many
  -- CREATEDs it had (one per auction or one per post, Sell spec 21.5)
  local tr = QF.sell and QF.sell.trace
  local function yn(v) return v == nil and "-" or v and "yes" or "no" end
  QF.say(tr and ("last Sell post: in its slot after the click: %s · gone from the bags at CREATED: %s · CREATED after %s%s")
    :format(yn(tr.here), yn(tr.gone), tr.after and ("%.2f s"):format(tr.after) or "-",
      (tr.qty or 1) > 1 and (" · %d CREATED for %d auctions"):format(tr.created or 0, tr.qty) or "") or "last Sell post: none this session")
end

local function help()
  QF.say("/qf - show or hide the panel")
  QF.say("/qf scan - full scan (once per 15 min)")
  QF.say("/qf stats - data and scan summary (for bug reports)")
  QF.say("/qf ledger - your flips, profit and what you hold")
  QF.say("/qf house F|G|auto - faction or goblin AH prices")
  QF.say("/qf opt defaultMaxPct 0.7 (= 70% of resale) · defaultMinProfit <copper, 10000 = 1g> · keepDays <days>")
  QF.say("/qf opt dailyCap|itemCap|tiedCap <gold> - spending caps, 0 = off")
  QF.say("/qf opt alert|dealChat|loginSummary 1|0 - sale alert, new-deal line, login summary")
end

SLASH_QUICKFLIPS1 = "/qf"
SlashCmdList.QUICKFLIPS = function(msg)
  local cmd, a, b = (msg or ""):match("^%s*(%S*)%s*(%S*)%s*(%S*)")
  cmd = cmd:lower()
  if cmd == "" then
    if QF.togglePanel then QF.togglePanel() else QF.say("the panel is not loaded yet.") end
  elseif cmd == "scan" then
    QF.startScan()
  elseif cmd == "stats" then
    stats()
  elseif cmd == "ledger" then
    if QF.toggleLedger then QF.toggleLedger() else QF.say("the ledger is not loaded.") end
  elseif cmd == "house" then
    local h = ({ f = "F", g = "G", auto = "auto" })[a:lower()]
    if h then
      QF.db.house = h
      QF.say("house: " .. h .. " (using " .. QF.house() .. ")")
    else
      QF.say("usage: /qf house F|G|auto")
    end
  elseif cmd == "opt" then
    local name, v = OPTS[a:lower()], tonumber(b)
    if name and v and v >= 0 and (name ~= "keepDays" or v >= 1) then
      QF.db.opt[name] = v
      QF.say(name .. " = " .. v)
    else
      QF.say("usage: /qf opt <name> <number>; /qf help lists the names")
    end
  else
    help()
  end
end
