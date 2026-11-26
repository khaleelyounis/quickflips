local _, ns = ...
local Core = ns.Core
local QF = ns.QF

local COOLDOWN, BUDGET_MS, NO_DATA_S, RETRY_S, DIFF_S = 900, 5, 60, 3, 1800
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

-- A kept row we could not read: its listings must look neither sold nor new in the diff.
-- Pet keys carry no itemID, so all pets share one mark.
local function unread(s, itemID, cls)
  s.unread[cls == Enum.ItemClass.Battlepet and "pet" or itemID] = true
end

-- One replicate row into s.agg and s.cur. Rows without item data go to the retry list (main pass)
-- or are dropped and counted (retry pass).
local function readRow(s, i, isRetry)
  local name, _, count, quality, _, level, _, _, _, buyout, _, _, _, owner, _, _, itemID, hasAllInfo =
    C_AuctionHouse.GetReplicateItemInfo(i)
  if buyout == 0 or count == 0 then return end
  local _, _, _, _, _, cls, sub = C_Item.GetItemInfoInstant(itemID)
  if not KEEP[cls] then return end
  if hasAllInfo == false or quality == -1 then
    if isRetry then
      s.skipped = s.skipped + 1
      unread(s, itemID, cls)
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
    s.base[itemID], s.vendor[itemID] = base or false, vendor -- vendor price: deal deposits, from the same read
    if cls ~= Enum.ItemClass.Battlepet then -- every cage shares one itemID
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
  if not key then return unread(s, itemID, cls) end
  local unit = math.floor(buyout / count)
  local a = add(s, key, unit)
  if not a.link then a.link, a.name, a.q, s.cls[key] = link, name, quality, cls end -- for the lists and hour activity
  local idKey = QF.idKey(itemID)
  if key ~= idKey and Core.itemIDFromKey(key) then add(s, idKey, unit) end -- pet keys all share the cage itemID
  s.listings = s.listings + 1
  -- s.cur is split by key so the diff can run one key at a time
  local fps = s.cur[key]
  if not fps then
    fps = {}
    s.cur[key] = fps
    s.items = s.items + 1
  end
  local fp = Core.fingerprint(key, owner or "", buyout, count)
  local nth = (s.seen[fp] or 0) + 1
  s.seen[fp] = nth
  fps[fp .. "#" .. nth] = { key = key, seller = owner or "", buyout = unit, bucket = C_AuctionHouse.GetReplicateItemTimeLeft(i) }
end

local function beginCommit(s)
  local prev = QF.prevScan
  if prev and prev.house == s.house and s.t - prev.t <= DIFF_S then
    s.prev, s.prevUnread, s.prevCls = prev.fps, prev.unread or NONE, prev.cls
    s.pairMin = math.floor((s.t - prev.t) / 60 + 0.5) -- minutes this scan pair observed
  end
  s.phase, s.j = s.prev and "prevkeys" or "commit", 0
end

local function commitKey(s, k)
  local id = Core.itemIDFromKey(k) or "pet"
  -- no diff where either scan dropped a row of this item: a missing fingerprint proves nothing
  local d = s.prev and not s.unread[id] and not s.prevUnread[id] and Core.scanDiff(s.prev[k] or NONE, s.cur[k] or NONE)[k]
  local a = s.agg[k]
  if a then
    s.h[k] = Core.commitDay(s.h[k], { min = a.min, med = Core.median(a.list), n = a.n, s = 0,
      early = d and d.early or 0, late = d and d.late or 0, new = d and d.new or 0 }, s.today, s.keepDays)
  end
  for _, p in ipairs(d and d.earlyPrices or NONE) do s.sold[k] = Core.pushSold(s.sold[k], p, 10) end
  if d then -- this scan's new and early per class (a diff exists only for keys with listings in either scan)
    local cls = s.cls[k] or s.prevCls[k]
    local c = s.act[cls] or { new = 0, early = 0 }
    s.act[cls], c.new, c.early = c, c.new + d.new, c.early + d.early
  end
end

-- After the commit, one link key's cheapest listing against the default deal rule (vendor flips off: the fair
-- value rule only), and its listing count against the flood rule. Only scan state, saved history and db.items
-- are read: no API calls.
local function judge(s, k)
  local a, id = s.agg[k], Core.itemIDFromKey(k)
  local min -- the key's own cheapest: an itemID key's agg also holds its variants' listings
  for _, x in pairs(s.cur[k]) do if not min or x.buyout < min then min = x.buyout end end
  local f = QF.fair(id and tostring(id) or k, id, s.ctx, min, id and QF.factsFor(id, nil, nil, true))
  local v = QF.verdict(min, f, s.rule, s.ctx, s.vendor[id])
  if v.star == "full" then
    Core.pushTop(s.deals, { key = k, link = a.link, name = a.name, quality = a.q, price = min, profit = v.profit,
      market = f.v, source = f.ev }, 50, "profit")
  end
  local ratio = Core.floodRatio(s.h[k], s.today)
  if ratio then Core.pushTop(s.floods, { key = k, name = a.name, quality = a.q, n = a.n, ratio = ratio }, 30, "ratio") end
end

local function finish(s)
  local db = QF.db
  db.scanDeals = { t = s.t, house = s.house, list = s.deals }
  db.flooded = { t = s.t, house = s.house, list = s.floods }
  if s.lc.n > 0 then db.lvlCheck = { n = s.lc.n, req = s.lc.req, ilvl = s.lc.ilvl, t = s.t } end
  if s.pairMin then -- a scan pair: its minutes and its activity per class, under the scan's server hour
    local rows = db.hours[s.house]
    local day = rows[s.today] or {}
    rows[s.today] = day
    day.m = Core.hourAdd(day.m, s.hour, s.pairMin, 1)
    for cls, c in pairs(s.act) do day[cls] = Core.hourAdd(day[cls], s.hour, c.new, c.early) end
    Core.pruneDays(rows, s.today, s.keepDays)
  end
  local p = { t = s.t, house = s.house, fps = s.cur, unread = s.unread, cls = s.cls } -- session memory only
  QF.prevScan = p
  C_Timer.After(DIFF_S, function() if QF.prevScan == p then QF.prevScan = nil end end) -- too old to diff: free it
  QF.scanSkipped = s.skipped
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

-- Keys only the previous scan had (every listing gone since), one key per unit. s.prev is not
-- modified during the commit, so next() is safe across frames.
function WORK.prevkeys(s)
  local k = next(s.prev, s.pk)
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
    s.phase, s.j = "judge", 0
    QF.fairChanged() -- today's history is in: similar items' usual prices change
  end
end

-- Link keys with listings this scan only: an itemID key repeats its variants' listings.
function WORK.judge(s)
  if s.j < #s.keys then
    s.j = s.j + 1
    if s.cur[s.keys[s.j]] then judge(s, s.keys[s.j]) end
  else
    finish(s)
  end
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
  local wait = COOLDOWN - (QF.now() - db.lastScan)
  if wait > 0 then
    QF.say(("next full scan in %d:%02d."):format(math.floor(wait / 60), wait % 60))
    return
  end
  db.lastScan = QF.now()
  local c = QF.ctx()
  local s = { t = db.lastScan, house = c.house, today = c.today, ctx = c, hour = (GetGameTime()), keepDays = db.opt.keepDays,
    phase = "wait", agg = {}, keys = {}, cur = {}, seen = {}, retry = {}, asked = {}, unread = {}, base = {}, vendor = {},
    cls = {}, act = {}, deals = {}, floods = {}, listings = 0, items = 0, skipped = 0, rule = QF.defaultRule(),
    lc = { n = 0, req = 0, ilvl = 0 } }
  s.h, s.sold = db.h[s.house], db.sold[s.house]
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
