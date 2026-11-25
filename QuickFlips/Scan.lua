local _, ns = ...
local Core = ns.Core
local QF = ns.QF

local COOLDOWN, BUDGET_MS, NO_DATA_S, RETRY_S, DIFF_S = 900, 5, 60, 3, 1800
local KEEP = {
  [Enum.ItemClass.Weapon] = true, [Enum.ItemClass.Armor] = true, [Enum.ItemClass.Recipe] = true,
  [Enum.ItemClass.Battlepet] = true, [Enum.ItemClass.Miscellaneous] = true,
}
local NONE = {}

QF.onScanDone = QF.hooks()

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
end

-- A kept row we could not read: its listings must look neither sold nor new in the diff.
-- Pet keys carry no itemID, so all pets share one mark.
local function unread(s, itemID, cls)
  s.unread[cls == Enum.ItemClass.Battlepet and "pet" or itemID] = true
end

-- One replicate row into s.agg and s.cur. Rows without item data go to the retry list (main pass)
-- or are dropped and counted (retry pass).
local function readRow(s, i, isRetry)
  local name, _, count, quality, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID, hasAllInfo =
    C_AuctionHouse.GetReplicateItemInfo(i)
  if buyout == 0 or count == 0 then return end
  local cls = select(6, C_Item.GetItemInfoInstant(itemID))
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
    base = C_Item.GetItemInfo(itemID) or false
    s.base[itemID] = base
  end
  if base and name ~= base then QF.learnSuffix(name, base) end
  local key = QF.keyFromLink(C_AuctionHouse.GetReplicateItemLink(i))
  if not key then return unread(s, itemID, cls) end
  local unit = math.floor(buyout / count)
  add(s, key, unit)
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
    s.prev, s.prevUnread = prev.fps, prev.unread or NONE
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
end

local function finish(s)
  local p = { t = s.t, house = s.house, fps = s.cur, unread = s.unread } -- session memory only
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
  if not open and scan and scan.phase ~= "prevkeys" and scan.phase ~= "commit" then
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
  local s = { t = db.lastScan, house = QF.house(), today = QF.today(), keepDays = db.opt.keepDays, phase = "wait",
    agg = {}, keys = {}, cur = {}, seen = {}, retry = {}, asked = {}, unread = {}, base = {}, listings = 0, items = 0, skipped = 0 }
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
