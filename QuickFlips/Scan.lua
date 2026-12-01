local _, ns = ...
local Core = ns.Core
local QF = ns.QF

local COOLDOWN, BUDGET_MS, NO_DATA_S, RETRY_S, PAIR_S = 900, 5, 60, 3, 1800
local KEEP = {
  [Enum.ItemClass.Weapon] = true, [Enum.ItemClass.Armor] = true, [Enum.ItemClass.Recipe] = true,
  [Enum.ItemClass.Battlepet] = true, [Enum.ItemClass.Miscellaneous] = true,
}
local NONE = {}
local READING = { wait = true, main = true, retrywait = true, retry = true } -- phases that need the replicate data

local scan -- the running scan, nil when idle
local step
local frame = CreateFrame("Frame")

local function stop()
  frame:UnregisterEvent("REPLICATE_ITEM_LIST_UPDATE")
  frame:SetScript("OnUpdate", nil)
  scan = nil
end

local function add(s, key, unit)
  local a = s.agg[key]
  if not a then
    a = { min = unit, list = {}, n = 0 }
    s.agg[key] = a
    s.keys[#s.keys + 1] = key -- the commit walks s.keys, so no pass over all of agg is needed
  end
  if unit < a.min then a.min = unit end
  a.n = a.n + 1
  a.list[a.n] = unit
  return a
end

-- A kept row we could not read: its unit price (false: unknown) joins its item's list. The pair takes a listing at
-- one of those prices as that row, so it never looks sold now nor new at the next scan; an item with an unknown one is
-- not paired, in this scan or the next. Pet keys carry no itemID, so all pets share one list.
local function unread(s, itemID, cls, unit)
  local k = cls == Enum.ItemClass.Battlepet and "pet" or itemID
  local t = s.unread[k] or {}
  s.unread[k], t[#t + 1] = t, unit or false
end

-- One replicate row into s.agg and the snapshot tokens s.tok[base key][suffix group]. Rows without item data go to
-- the retry list (main pass) or are dropped and counted (retry pass).
local function readRow(s, i, isRetry)
  local name, _, count, quality, _, level, _, _, _, buyout, _, _, _, _, _, _, itemID, hasAllInfo =
    C_AuctionHouse.GetReplicateItemInfo(i)
  if buyout == 0 or count == 0 then return end
  local _, _, _, _, _, cls, sub = C_Item.GetItemInfoInstant(itemID)
  if not KEEP[cls] then return end
  if hasAllInfo == false or quality == -1 then
    if isRetry then
      s.skipped = s.skipped + 1
      unread(s, itemID, cls, buyout and count and count > 0 and math.floor(buyout / count))
      return
    end
    if not s.asked[itemID] then
      s.asked[itemID] = true
      C_Item.RequestLoadItemDataByID(itemID)
    end
    s.retry[#s.retry + 1] = i
    return
  end
  if quality < 2 then return end
  local base = s.base[itemID] -- the item's own name, once per item per scan: the rest of the row's name is its suffix
  if base == nil then
    local ilvl, req, vendor
    base, _, _, ilvl, req, _, _, _, _, _, vendor = C_Item.GetItemInfo(itemID)
    s.base[itemID] = base or false
    if cls ~= Enum.ItemClass.Battlepet then -- every cage shares one itemID
      if base and base ~= "" and QF.db.names[itemID] ~= base then QF.db.names[itemID] = base end -- Price check's lookup, from this read
      req = req and req > 0 and req or nil
      QF.setItem(itemID, { class = cls, sub = sub, inv = C_Item.GetItemInventoryTypeByID(itemID), q = quality, req = req,
        ilvl = ilvl, lvl = level and level > 0 and level or nil, vendor = vendor })
      if req then -- open check 2: is the replicate level the required level or the item level?
        local lc = s.lc
        lc.n, lc.req, lc.ilvl = lc.n + 1, lc.req + (level == req and 1 or 0), lc.ilvl + (level == ilvl and 1 or 0)
      end
    end
  end
  local link = C_AuctionHouse.GetReplicateItemLink(i)
  local key = QF.keyFromLink(link)
  if base and name ~= base then QF.learnSuffix(name, base, nil, key) end -- its suffix, and the bonus it carries here
  local unit = math.floor(buyout / count)
  if not key then return unread(s, itemID, cls, unit) end
  local idKey, isItem = QF.idKey(itemID), Core.itemIDFromKey(key) ~= nil
  -- history and the snapshot are per base item (pet keys all share the cage itemID, so a pet keeps its own key); the
  -- snapshot holds each listing once, in its suffix group of its base item
  local hk = isItem and idKey or key
  add(s, hk, unit)
  s.listings = s.listings + 1
  if not s.seen[key] then s.items, s.seen[key] = s.items + 1, true end
  local tok = s.tok[hk]
  if not tok then
    tok = {}
    s.tok[hk] = tok -- and the type for suffix samples
    s.ty[hk] = (cls == Enum.ItemClass.Weapon or cls == Enum.ItemClass.Armor) and sub and (cls .. "." .. sub) or false
  end
  local g = key == hk and "0" or key:match("^%d+:(.+)$")
  local left = C_AuctionHouse.GetReplicateItemTimeLeft(i) -- replicate 1-4, never the item search's 0-3
  tok[g] = tok[g] or {}
  table.insert(tok[g], unit * 4 + Core.bandOf(left))
  local tl = (left == 1 or left == 2 or left == 3 or left == 4) and left or "other"
  s.tl[tl] = s.tl[tl] + 1
end

-- Pair with this house's last snapshot whatever the gap, unless this scan read under half its listings (a short
-- read would book every missing listing as sold). No snapshot: a first scan here, no pairing.
local function beginCommit(s)
  local old = QF.db.snap[s.house]
  if old and s.listings >= (old.n or 0) / 2 then
    s.old, s.gap, s.oldUnread = old, s.t - old.t, {}
    for x in (old.u or ""):gmatch("[^,]+") do -- "id:p.p" or "id:?"; an entry without ":" (before prices were kept): unknown
      local id, ps = x:match("^([^:]+):?(.*)$")
      local t = {}
      for p in ps:gmatch("[^.]+") do t[#t + 1] = tonumber(p) or false end
      s.oldUnread[tonumber(id) or id] = #t > 0 and t or { false }
    end
    if s.gap <= PAIR_S then s.count = true end -- the counters' window
  end
  s.phase, s.j = s.old and "prevkeys" or "commit", 0
end

-- Your asks of an item, consumed as snapDiff matches them: open posts, sales of the last 14 days, and the asks you
-- cancelled since the old snapshot's scan (since), so your own cancel never counts as a sale.
local function mine(c, id, since)
  local t = {}
  for _, x in ipairs(c.asks[id] or NONE) do t[#t + 1] = x end
  for _, x in ipairs(c.sales[id] or NONE) do t[#t + 1] = x end
  for _, x in ipairs(c.cancels and c.cancels[id] or NONE) do if x.t >= since then t[#t + 1] = x.ask end end
  return t
end

local function known(list) -- a copy of an item's unread prices; nil when one of them is unknown
  local t = {}
  for i, p in ipairs(list or NONE) do
    if not p then return nil end
    t[i] = p
  end
  return t
end

-- One base item: its pair with the last snapshot, today's history point, its sales, its new snapshot string and its
-- suffix samples, all staged; the saved file changes only in apply.
local function commitKey(s, k)
  if Core.isVariantKey(k) then return end -- history, sales and the snapshot are per base item
  local id, tok, a = Core.itemIDFromKey(k) or "pet", s.tok[k], s.agg[k]
  local d -- a row either scan could not read proves nothing: a listing at its price is that row (mine, was)
  local now, was = known(s.unread[id]), s.old and known(s.oldUnread[id])
  if s.old and now and was then
    local m = mine(s.ctx, id, s.old.t)
    for _, p in ipairs(now) do m[#m + 1] = p end -- still up, unread: a vanished listing at its price is no sale
    d = Core.snapDiff(Core.snapDecode(s.old.i[k]), tok or NONE, s.gap, m, was)
  end
  local c = s.count and d -- early, late and new only from a pair at most 30 min apart
  local med = a and Core.median(a.list)
  if a then
    s.newH[k] = Core.commitDay(s.h[k], { min = a.min, med = med, n = a.n, s = 0, early = c and d.early or 0,
      late = c and d.late or 0, new = c and d.new or 0 }, s.today, s.keepDays)
  end
  if d and #d.sales > 0 then
    s.newSales[k] = Core.salesPush(s.sales[k], s.today, d.sales)
    s.nSales = s.nSales + #d.sales
  end
  if tok then
    s.newSnap[k] = Core.snapEncode(tok)
    local ty = s.ty[k]
    if ty then
      for name, r in pairs(Core.sfxSamples(tok, med, QF.sfxName)) do
        local t = s.sfxS[ty] or {}
        s.sfxS[ty] = t
        if not t[name] then t[name], s.sfxList[#s.sfxList + 1] = {}, { ty, name } end
        table.insert(t[name], r)
      end
    end
  end
end

local function finish(s)
  local db = QF.db
  if s.lc.n > 0 then db.lvlCheck = { n = s.lc.n, req = s.lc.req, ilvl = s.lc.ilvl, t = s.t } end
  local at = db.scanAt[s.house] -- this day's last full scan, for Price check's day bars, keepDays of them
  at[s.today] = s.t
  for d in pairs(at) do if d <= s.today - s.keepDays then at[d] = nil end end
  QF.scanSkipped, QF.scanTL = s.skipped, s.tl -- session memory for /qf stats
  QF.scanPair = s.old and { sales = s.nSales, gap = s.gap } or nil
  stop()
  QF.say(("Scan done: %d listings, %d items, %d skipped (no item data yet)"):format(s.listings, s.items, s.skipped))
  QF.fire(QF.onScanDone)
end

-- One unit of work per call, per phase.
local WORK = {}

function WORK.main(s)
  if s.i < s.n then
    readRow(s, s.i, false)
    s.i = s.i + 1
  elseif #s.retry == 0 then
    beginCommit(s)
  else
    s.phase = "retrywait"
    frame:SetScript("OnUpdate", nil)
    C_Timer.After(RETRY_S, function()
      if scan ~= s then return end
      s.phase, s.j = "retry", 0
      frame:SetScript("OnUpdate", step)
    end)
  end
end

function WORK.retry(s)
  if s.j < #s.retry then
    s.j = s.j + 1
    readRow(s, s.retry[s.j], true)
  else
    beginCommit(s)
  end
end

-- Items only the last snapshot had (every listing gone since), one per unit. The old snapshot is not modified
-- during the commit, so next() is safe across frames.
function WORK.prevkeys(s)
  local k = next(s.old.i, s.pk)
  s.pk = k
  if k == nil then
    s.phase = "commit"
  elseif not s.agg[k] then
    s.keys[#s.keys + 1] = k
  end
end

function WORK.commit(s)
  if s.j < #s.keys then
    s.j = s.j + 1
    commitKey(s, s.keys[s.j])
  else
    s.phase, s.j = "factors", 0
  end
end

-- One (type, suffix name) per unit: its factor from this scan's samples, 10 or more.
function WORK.factors(s)
  if s.j < #s.sfxList then
    s.j = s.j + 1
    local ty, name = s.sfxList[s.j][1], s.sfxList[s.j][2]
    local samples = s.sfxS[ty][name]
    local f = Core.sfxFactor(samples)
    if f then
      s.newSfx[ty] = s.newSfx[ty] or {}
      s.newSfx[ty][name] = ("%.2f:%d"):format(f, #samples)
    end
  else
    s.phase = "apply"
  end
end

-- The staged history, sales, snapshot and suffix factors into the saved file, and Sell's answers from before the scan
-- out of db.live (the scan is newer), in one unit; then the scan is done.
function WORK.apply(s)
  local db, u = QF.db, {}
  for k, v in pairs(s.newH) do s.h[k] = v end
  for k, v in pairs(s.newSales) do s.sales[k] = v end
  for x, t in pairs(s.unread) do -- "id:p.p" (the unread rows' unit prices), "id:?" when one is unknown
    local ps = known(t)
    if ps then table.sort(ps) end
    u[#u + 1] = x .. ":" .. (ps and table.concat(ps, ".") or "?")
  end
  table.sort(u)
  db.snap[s.house] = { t = s.t, n = s.listings, u = table.concat(u, ","), i = s.newSnap }
  db.sfx[s.house] = s.newSfx
  QF.pruneLive(function(t) return t >= s.t end, s.house) -- Sell's answers from before the scan: the scan is newer
  -- the old memos describe the old data: finish fires QF.onScanDone, which wipes them first (Data.lua)
  finish(s)
end

step = function()
  local s, t0 = scan, debugprofilestop()
  while scan == s and WORK[s.phase] and debugprofilestop() - t0 < BUDGET_MS do
    WORK[s.phase](s)
  end
end

-- Only REPLICATE_ITEM_LIST_UPDATE is ever registered, and only while a scan waits for data.
frame:SetScript("OnEvent", function()
  local n = C_AuctionHouse.GetNumReplicateItems()
  if n == 0 then return end -- an empty list would book every listing of the last scan as sold; the 60 s timer fails it
  frame:UnregisterEvent("REPLICATE_ITEM_LIST_UPDATE")
  scan.phase, scan.i, scan.n = "main", 0, n
  frame:SetScript("OnUpdate", step)
end)

-- Closing the AH discards the replicate data; the commit no longer reads it, so it may finish.
QF.onAH(function(open)
  if not open and scan and READING[scan.phase] then
    stop()
    QF.say("scan aborted: the Auction House closed.")
  end
end)

function QF.startScan()
  local db = QF.db
  if not QF.ahOpen then
    QF.say("open the Auction House to scan.")
    return
  end
  if scan then
    QF.say("a scan is already running.")
    return
  end
  if QF.upkeepRunning() then -- the saved history is being rewritten (Data.lua's login job)
    QF.say("saved data is being updated: try again in a few seconds.")
    return
  end
  local wait = COOLDOWN - (QF.now() - db.lastScan)
  if wait > 0 then
    QF.say(("next full scan in %d:%02d."):format(math.floor(wait / 60), wait % 60))
    return
  end
  db.lastScan = QF.now()
  local c = QF.ctx()
  local s = { t = db.lastScan, house = c.house, today = c.today, ctx = c, keepDays = db.opt.keepDays,
    phase = "wait", agg = {}, keys = {}, seen = {}, tok = {}, ty = {}, retry = {}, asked = {}, unread = {}, base = {},
    listings = 0, items = 0, skipped = 0, lc = { n = 0, req = 0, ilvl = 0 }, tl = { 0, 0, 0, 0, other = 0 }, newH = {}, newSales = {}, newSnap = {},
    newSfx = {}, sfxS = {}, sfxList = {}, nSales = 0 }
  s.h, s.sales = db.h[s.house], db.sales[s.house]
  scan = s
  frame:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
  C_AuctionHouse.ReplicateItems()
  QF.say("Scanning… (data arrives in about 15 s)")
  C_Timer.After(NO_DATA_S, function()
    if scan == s and s.phase == "wait" then
      stop()
      QF.say("scan failed: no data from the server within 60 s. The 15 min cooldown still applies.")
    end
  end)
end

function QF.scanState()
  local last = QF.db and QF.db.lastScan or 0
  return { running = scan ~= nil, nextIn = math.max(0, COOLDOWN - (QF.now() - last)) }
end
