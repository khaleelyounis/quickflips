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
            keepDays = 14, defaultMaxPct = 0.6, defaultMinProfit = 10000, sound = true,
            dailyCap = 0, itemCap = 0, tiedCap = 0, -- bankroll caps in gold, 0 = off (UI.lua, IdeasUI.lua)
            alert = 1, dealChat = 1, loginSummary = 1, -- 1 = on: the sale alert, the new-deal line, the login summary
            size = 1, dock = true, sim = 3, sellDur = 2, sellRange = 10, sellFold3 = false },
            -- the panel's Size and docking (pos: where it floats, UIParent units, nil until dragged), similar items within
            -- sim levels (decision D3), the Sell tab's default duration, its Levels range (0-20) and its similar-items fold
    h = { F = {}, G = {} }, -- base item (itemID or "p:<species>") -> Core history string
    snap = {}, -- house -> the last scan: { t, n, u, i = { [base item] = Core.snapEncode string } } (Scan.lua apply)
    sales = { F = {}, G = {} }, -- base item -> scan-detected sales, Core.salesPush string (Scan.lua apply)
    sfx = { F = {}, G = {} }, -- "class.sub" -> { [suffix name] = "factor:samples" } from the last scan
    keymap = {},
    log = {},
    searches = {},
    mailSeen = {}, -- subject|money -> {expiresAt, ...} (Ledger.newMail)
    mailRaw = {},
    suffixSeen = {}, -- "of the Bear" -> QF.today() it was last seen (QF.learnSuffix)
    sfxBonus = {}, -- "of the Bear" -> { ["b12754"] = QF.today() } link key parts seen with it (QF.learnSuffix)
    sfxId = {}, -- browse itemSuffix id -> "of the Bear" (QF.learnSuffix): suffix matching before names load
    items = {}, -- itemID -> "class:sub:inv:q:req:ilvl:lvl:vendor", an empty field unknown (QF.setItem, from scans)
    hours = { F = {}, G = {} }, -- day -> Core hour rows from scan pairs (Scan.lua finish)
    dismissed = {}, -- Ideas card id -> "day|title" (Ideas.dismiss)
  } -- scanDeals, flooded and lvlCheck (Scan.lua finish) stay nil until the first scan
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

-- The ItemKey string an item search taught for a link key (db.keymap).
function QF.itemKeyOf(key)
  for ks, v in pairs(QF.db.keymap) do if v == key then return ks end end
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
-- Memos, wiped by QF.fairChanged: usualMemo[house][itemID] = a similar item's usual price, or false;
-- simMemo["house:id:req:ilvl:x"] = { prices, range }; listedMemo[house][hk] = its snapshot prices. memoDay: the
-- c.today they were filled on; gen counts the wipes. listMemo: QF.similarListings' results, by the same key.
local facts, groups, usualMemo, simMemo, listedMemo, memoDay, gen = {}, {}, {}, {}, {}, nil, 0
local listMemo = {}

function QF.fairChanged()
  wipe(usualMemo)
  wipe(simMemo)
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
-- upkeep (the one-time migration, else the daily prune), usual (the similar-items memos pre-warmed, again after every
-- scan). 5 ms slices, never in a frame where a scan runs. J: the running job, nil when idle.
local job, J, upkeepOn = CreateFrame("Frame"), nil, false
local UNIT, HOUSES = {}, { "F", "G" }
local WALKS = { { "h", "F" }, { "h", "G" }, { "sales", "F" }, { "sales", "G" } } -- upkeep steps 1 and 2

local function endPhase()
  J.p, J.k, J.w, J.new, J.c, J.gen, J.items, J.started = J.p + 1
  if not J.phases[J.p] then
    J = nil
    job:SetScript("OnUpdate", nil)
  end
end

local function stepJob() -- one unit; a unit returning true ends its phase
  if UNIT[J.phases[J.p]](J) then endPhase() end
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

-- Upkeep: every history string trimmed and pruned (variant keys dropped), every sales string pruned, one key per
-- unit; each table is swapped only when its walk ends (readers see a whole table, and nothing else writes it: scans
-- wait for QF.upkeepRunning). Then db.sold converted and removed, stale snapshots removed and v = 2 last, in one unit.
function UNIT.upkeep(j)
  local db = QF.db
  local w = WALKS[j.w or 1]
  if w then
    local k, v = next(db[w[1]][w[2]], j.k)
    if k == nil then
      db[w[1]][w[2]], j.w, j.k, j.new = j.new or {}, (j.w or 1) + 1, nil, nil
      return
    end
    j.new = j.new or {}
    if w[1] == "h" then
      j.new[k] = Core.trimHistory(k, v, j.today, j.keep)
    else
      local s = Core.salesPush(v, j.today, {})
      j.new[k] = s ~= "" and s or nil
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
  db.v, db.pruned, upkeepOn = 2, j.today, false
  QF.fairChanged()
  return true
end

-- Each item with a similar-items group: its usual price and its snapshot prices, as similar() and QF.fair would
-- compute them on the spot. db.items only gains keys meanwhile, so the next() walk may at most skip one: a memo
-- that isn't filled is computed when read.
function UNIT.usual(j)
  if j.gen ~= gen then -- the memos were wiped: read the asks again
    j.c = QF.ctx()
    memoFor(j.c.today)
    j.gen = gen
  end
  local items = QF.db.items
  if j.items ~= items then j.items, j.k = items, nil end -- replaced (QF.loadItems): start over
  local id = next(items, j.k)
  if id == nil then return true end
  j.k = id
  local f, c = facts[id], j.c
  if f and Core.simGroup(f.class, f.sub, f.inv, f.q) then
    local um = usualMemo[c.house] or {}
    usualMemo[c.house] = um
    if um[id] == nil then um[id] = Core.usual(QF.db.h[c.house][tostring(id)], c.today, (c.asks or NONE)[id]) or false end
    QF.snapListed(c.house, tostring(id), c.today)
  end
end

function QF.upkeepRunning() return upkeepOn end

-- Every reader of facts and groups first: a login job still decoding db.items finishes now (about 12 ms, once).
function QF.needFacts()
  while J and J.phases[J.p] == "facts" do stepJob() end
end

-- After a scan the usual phase runs again (apply has wiped the memos).
QF.onScanDone(function()
  if not J then
    startJob({ "usual" })
  elseif J.phases[J.p] == "usual" then
    J.k, J.gen = nil, nil
  end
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

-- Layer 3: the usual price of every other item in the judged item's group within c.simX levels, each item once.
local function similar(id, fx, c)
  local g = Core.simGroup(fx.class, fx.sub, fx.inv, fx.q)
  if not g then return nil end
  QF.needFacts()
  memoFor(c.today)
  local x, key = c.simX, c.house .. ":" .. id .. ":" .. tostring(fx.req) .. ":" .. tostring(fx.ilvl) .. ":" .. c.simX
  local m = simMemo[key]
  if m then return m end
  local mode, h, asks = QF.lvlMode(), QF.db.h[c.house], c.asks or NONE
  local um = usualMemo[c.house] or {}
  usualMemo[c.house] = um
  local prices, a = {}, {}
  for _, mid in ipairs(groups[g] or NONE) do
    if mid ~= id then -- the judged item's own base item is never one of its similar items
      a.req, a.ilvl = levels(facts[mid], mode)
      if Core.near(fx, a, x) then
        local u = um[mid]
        if u == nil then
          u = Core.usual(h[tostring(mid)], c.today, asks[mid]) or false
          um[mid] = u
        end
        if u then prices[#prices + 1] = u end
      end
    end
  end
  local at = fx.req or fx.ilvl
  m = { prices = prices, range = at and ((fx.req and "req. " or "ilvl ") .. (at - x) .. "-" .. (at + x)) }
  simMemo[key] = m
  return m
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
function QF.ctx(simX)
  local db, house, today = QF.db, QF.house(), QF.today()
  local led = QF.ledger and QF.ledger()
  return { house = house, today = today, copperOK = C_AuctionHouse.SupportsCopperValues(), simX = simX or db.opt.sim,
    asks = led and led.asks or NONE, sales = led and led.sales or NONE, cancels = led and led.cancels or NONE,
    mine = yoursAt(led, house, today), noScan = next(db.h[house]) == nil or next(db.items) == nil }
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

-- Fair value for one item, for a listing at price (nil: none judged). hk: its h key, tostring(itemID) or
-- "p:<species>" (pets have no similar items); fx: its facts, QF.factsFor(id) by default, with fx.sfx its suffix name.
function QF.fair(hk, id, c, price, fx)
  c = c or QF.ctx()
  local db = QF.db
  local hist = db.h[c.house][hk]
  local sim
  if id then
    fx = fx or QF.factsFor(id)
    sim = similar(id, fx, c)
  end
  local mine = id and c.mine and c.mine[id]
  local f = Core.fair({ own = Core.ownLayer(hist, c.today, id and c.asks[id] or nil, price, QF.snapListed(c.house, hk, c.today),
      mine and mine.prices),
    sim = sim and sim.prices, sales = id and c.sales[id] or nil, scan = QF.scanSalePrices(c.house, hk, c.today),
    factor = QF.sfxFactor(c.house, fx) })
  f.hist, f.st, f.range, f.gear, f.sfx = hist, Core.stats(hist, c.today), sim and sim.range, sim ~= nil, fx and fx.sfx
  if not f.v and c.noScan then f.why = "noscan" end
  return f
end

-- Core.verdict with this house's cut, the 8 h deposit and the sell-through behind f.
function QF.verdict(price, f, rule, c, vendor)
  c = c or QF.ctx()
  return Core.verdict(price, f, rule, { cut = QF.db.opt.cut[c.house], deposit = QF.deposit(vendor, DEFAULT_DUR, c),
    str = f.st and f.st.str, vendor = vendor })
end

-- The same as goodBuy's o, for the tooltip.
local function terms(c, vendor, f)
  return { cut = QF.db.opt.cut[c.house], deposit = QF.deposit(vendor, DEFAULT_DUR, c), str = f.st and f.st.str }
end

-- Fair value, evidence, weight, the itemID's history string and the whole QF.fair table, for every caller outside
-- Snipe: the link key's suffix factor applies, as on the tooltip. c optional.
function QF.market(key, itemID, c, price)
  itemID = itemID or (key and Core.itemIDFromKey(key))
  local fx = itemID and QF.factsFor(itemID)
  if fx then fx.sfx = QF.sfxOfKey(key) end
  local f = QF.fair(itemID and tostring(itemID) or key, itemID, c or QF.ctx(), price, fx)
  return f.v, f.ev, f.w, f.hist, f
end

-- A saved search's deal rule (its Evidence at least: s.minEv, Some without one); the default rule (tooltip, scan deals).
function QF.ruleOf(s) return { maxPct = s.maxPct or 0, minProfit = s.minProfit or 0, minEv = s.minEv or "Some", vendor = s.vendor } end
function QF.defaultRule()
  local o = QF.db.opt
  return { maxPct = o.defaultMaxPct, minProfit = o.defaultMinProfit, minEv = "Some", vendor = false }
end

local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

-- The layers behind a fair value: "4 similar items, 3 listings" (long: with the level range and "at your last scan").
function QF.fairSources(f, long)
  local p = {}
  if f.wm > 0 then p[#p + 1] = plural(f.nm, "similar item") .. (long and f.range and (" (" .. f.range .. ")") or "") end
  if f.wo > 0 then p[#p + 1] = plural(f.no, "listing") .. (long and " at your last scan" or "") end
  if f.ws > 0 then p[#p + 1] = plural(f.ns, "sale") end
  return table.concat(p, ", ") .. (f.vary and ", prices vary a lot" or "")
end

-- Why there is no fair value, in fairSources' short words (a row's line 3): "No price: 2 similar items, no history".
function QF.fairWhy(f)
  if f.why == "noscan" then return "No price · no scan yet" end
  if f.why == "vary" then return "No price: prices vary a lot" end
  local p = {}
  if f.gear then p[1] = f.nm == 0 and "no similar items" or plural(f.nm, "similar item") end
  p[#p + 1] = not f.has and "no history" or f.no == 0 and "no listings" or plural(f.no, "listing")
  return "No price: " .. table.concat(p, ", ")
end

-- Scan-pair activity in this house over keepDays (Core.hourTotals); cls nil = every class.
function QF.hours(cls) return Core.hourTotals(QF.db.hours[QF.house()], QF.today(), QF.db.opt.keepDays, cls) end

function QF.observed()
  local t = QF.hours()
  return { minutes = t.minutes, days = t.days }
end

-- The Ideas cards (Ideas.build) from what is already kept: the ledger, both houses' fair values, this house's
-- stats, early prices, flood list and hours, the Sell tab's owned auctions. Pure reads, nothing sent.
local slots = {} -- name -> its equip slot's label (GetItemInfoInstant's equipLoc), or false for none
function QF.ideas()
  local db, c, led = QF.db, QF.ctx(), QF.ledger()
  local info = {}
  local function add(name, link, key)
    key = key or QF.keyFromLink(link)
    if not name or not key or info[name] then return end
    local id = Core.itemIDFromKey(key)
    local x = { market = {}, src = {}, sold = QF.scanSalePrices(c.house, id and tostring(id) or key, c.today) }
    for _, h in ipairs({ "F", "G" }) do -- the other house: its own history and similar items; your asks and sales are this one's
      local hc = h == c.house and c or { house = h, today = c.today, copperOK = c.copperOK, simX = c.simX, asks = {}, sales = {} }
      local v, ev, _, hist = QF.market(key, id, hc)
      x.market[h], x.src[h] = v, ev
      if h == c.house then x.st = Core.stats(hist, c.today) end
    end
    if id then
      local base, _, _, _, _, _, _, _, _, _, vendor = C_Item.GetItemInfo(id)
      x.base, x.vendor = base, vendor
    end
    if slots[name] == nil and id then
      local loc = select(4, C_Item.GetItemInfoInstant(id))
      slots[name] = loc and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP_IGNORE" and (_G[loc] or loc) or false
    end
    x.slot = slots[name] or nil
    info[name] = x
  end
  for name, link in pairs(led.links) do add(name, link) end
  local owned, S = {}, QF.sell
  for _, a in ipairs(S and S.owned or {}) do
    local st, yours, k = S.statusOf(a)
    local name = a.itemLink and QF.itemName(a.itemLink)
    if name then
      owned[#owned + 1] = { name = name, status = st, yours = yours, low = k and k.low }
      add(name, a.itemLink)
    end
  end
  local fl = db.flooded and db.flooded.house == c.house and db.flooded.list or {}
  for _, e in ipairs(fl) do add(e.name, nil, e.key) end
  return ns.Ideas.build({ now = QF.now(), today = c.today, house = c.house, cut = db.opt.cut, k = db.opt.k,
    copperOK = c.copperOK, flips = led.flips, open = led.open, items = led.items, info = info, owned = owned,
    flooded = fl, hours = QF.hours(), searches = db.searches, dismissed = db.dismissed })
end

-- Tooltip
local function ago(s)
  return s >= 2 * 86400 and math.floor(s / 86400) .. " days" or s >= 3600 and math.floor(s / 3600) .. " h" or math.floor(s / 60) .. " min"
end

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
    fx, sfx = id and QF.factsFor(id, tip.d.row.itemKey, tip.d.quality), tip.d.sfx
    c = QF.ctx(tip.d.search.sim)
  end
  local ffx = fx or (id and QF.factsFor(id))
  if ffx then ffx.sfx = sfx end
  local f = QF.fair(id and tostring(id) or key, id, c, price, ffx)
  local lines, m = {}, QF.money
  if f.v then
    lines[#lines + 1] = { "Fair value", m(f.v, "table") .. " · " .. f.ev .. " evidence" }
    if f.p25 and f.p75 then lines[#lines + 1] = { "Typical", m(f.p25, "table") .. " - " .. m(f.p75, "table") } end
  end
  if Core.snapFresh(QF.db.snap[c.house], c.today) then
    lines[#lines + 1] = { "At last scan", f.no > 0 and (f.no .. " listed (all suffixes)") or "none listed" }
  end
  lines[#lines + 1] = { "Sells", f.ns > 0 and (plural(f.ns, "sale") .. " seen (14 days)") or "not seen yet" }
  local good = f.v and Core.goodBuy(f.v, rule or QF.defaultRule(),
    terms(c, fx and fx.vendor or select(11, C_Item.GetItemInfo(link or data.id)), f))
  if good then lines[#lines + 1] = { "Good buy up to", m(good, "table") } end
  -- this name in the ledger: QF.ledger() (Mail.lua) is cached, so a tooltip never replays the log
  local led = QF.ledger and QF.ledger()
  local mine = led and led.byName[nameOf(link) or name]
  local it, sold = mine and mine.item, mine and mine.flips[#mine.flips]
  local you = {}
  if lastBuy[key] then you[#you + 1] = "bought " .. m(lastBuy[key], "exact") end
  if sold then you[#you + 1] = "sold " .. m(sold.ask or sold.net, "exact") end
  if mine and #mine.open > 0 then you[#you + 1] = "holding " .. #mine.open end
  lines[#lines + 1] = { "You", #you > 0 and table.concat(you, " · ") or "no trades yet" }
  local pct = f.v and f.factor and math.floor(f.factor * 100 + 0.5)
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
  for id, list in pairs(db.mailSeen) do
    if type(list) == "table" then
      for k = #list, 1, -1 do
        if list[k] < QF.now() then table.remove(list, k) end
      end
    end
    if type(list) ~= "table" or #list == 0 then db.mailSeen[id] = nil end
  end
  -- the decode, the one-time migration (v 1) or the daily prune, and the memos: sliced after login, not here
  upkeepOn = (db.v or 1) < 2 or db.pruned ~= QF.today()
  startJob(upkeepOn and { "facts", "upkeep", "usual" } or { "facts", "usual" }, QF.today())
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
  QF.say("last scan: " .. age .. (QF.scanSkipped and (", " .. QF.scanSkipped .. " rows skipped (no item data)") or ""))
  local n, bytes = 0, 0
  for _, v in pairs(db.items) do n, bytes = n + 1, bytes + #v + 16 end
  QF.say(("items: %d known (about %.1f KB)"):format(n, bytes / 1024))
  local lc = db.lvlCheck
  local function pct(x) return math.floor(x * 100 / lc.n + 0.5) end
  QF.say(lc and ("level check (last scan): %d cached items; replicate level = required level for %d (%d%%), = item level for %d (%d%%)")
    :format(lc.n, lc.req, pct(lc.req), lc.ilvl, pct(lc.ilvl)) or "level check: no scan yet")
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
  local hB, sB, iB, saB, lB = 0, 0, size(db.items), 0, 0
  for _, h in ipairs({ "F", "G" }) do
    hB, saB = hB + size(db.h[h]), saB + size(db.sales[h])
    sB = sB + size(db.snap[h] and db.snap[h].i)
  end
  for _, r in ipairs(db.log) do
    lB = lB + 4
    for f, v in pairs(r) do lB = lB + #f + #tostring(v) + 8 end
  end
  local mb = function(b) return ("%.2f"):format(b / 1e6) end
  QF.say(("saved data: about %s MB (history %s, snapshot %s, items %s, sales %s, log %s)")
    :format(mb(hB + sB + iB + saB + lB), mb(hB), mb(sB), mb(iB), mb(saB), mb(lB)))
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
  QF.say("/qf stats - data and scan summary")
  QF.say("/qf ledger - your flips, profit and what you hold")
  QF.say("/qf house F|G|auto - faction or goblin AH prices")
  QF.say("/qf opt <name> <number> - defaultMaxPct, defaultMinProfit, keepDays")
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
