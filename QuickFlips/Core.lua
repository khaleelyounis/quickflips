local _, ns = ...
local C = {}
ns.Core = C

-- Money and time
function C.floorSilver(c) return c - c % 100 end
function C.day(t) return math.floor(t / 86400) end

-- Item keys
local function split(s)
  local t, i = {}, 1
  while true do
    local j = s:find(":", i, true)
    if not j then t[#t + 1] = s:sub(i); return t end
    t[#t + 1] = s:sub(i, j - 1)
    i = j + 1
  end
end

function C.keyFromLink(link)
  if type(link) ~= "string" then return nil end
  local pet = link:match("battlepet:(%d+)")
  if pet then return "p:" .. tonumber(pet) end
  local body = link:match("item:([^|]*)")
  if not body then return nil end
  local f = split(body)
  if not f[1]:match("^%d+$") then return nil end
  local key = tostring(tonumber(f[1]))
  local sfx = tonumber(f[7])
  if sfx and sfx ~= 0 then key = key .. ":s" .. sfx end
  local n = tonumber(f[13]) or 0
  local b = {}
  for i = 1, math.min(n, #f - 13) do -- never trust the count past the fields present
    local v = tonumber(f[13 + i])
    if v then b[#b + 1] = v end
  end
  if #b > 0 then
    table.sort(b)
    key = key .. ":b" .. table.concat(b, ".")
  end
  return key
end

function C.itemIDFromKey(key)
  return tonumber(key:match("^(%d+)"))
end

function C.itemKeyString(k)
  return (k.itemID or 0) .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0) .. ":" .. (k.battlePetSpeciesID or 0)
end

-- The suffix of an item name ("of the Bear"): what follows the base name, or, for a known suffix variant
-- without a base name, the last " of ..." tail. Plain names such as "Robe of Power" give nil.
function C.suffixOf(name, base, isVariant)
  if base and name:find(base .. " ", 1, true) == 1 then return name:match("^.+", #base + 2) end -- nil for an empty tail
  if isVariant then return name:match("^.+ (of .+)$") end
end

-- Daily history codec
local FMT = "%.0f:%.0f:%.0f:%.0f:%.0f:%.0f:%.0f:%.0f" -- %d saturates at 2^31 on Windows Lua

function C.decode(str)
  local out = {}
  if not str or str == "" then return out end
  for pt in str:gmatch("[^;]+") do
    local v = { pt:match("^(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+)$") }
    if #v == 8 then
      out[#out + 1] = { d = tonumber(v[1]), min = tonumber(v[2]), med = tonumber(v[3]), n = tonumber(v[4]),
        s = tonumber(v[5]), early = tonumber(v[6]), late = tonumber(v[7]), new = tonumber(v[8]) }
    end
  end
  return out
end

function C.encode(points)
  local parts = {}
  for i, p in ipairs(points) do
    parts[i] = FMT:format(p.d, p.min, p.med, p.n, p.s, p.early, p.late, p.new)
  end
  return table.concat(parts, ";")
end

-- lower of two values, ignoring nil/0; 0 if neither counts
local function lowest(a, b)
  local ga, gb = a and a > 0, b and b > 0
  if ga and gb then return math.min(a, b) end
  if ga then return a end
  if gb then return b end
  return 0
end

function C.commitDay(str, pt, today, keepDays)
  local pts = C.decode(str)
  local last = pts[#pts]
  if last and last.d == today then
    last.min = lowest(last.min, pt.min)
    last.med = pt.med or 0
    last.n = pt.n or 0
    last.s = pt.s or 0
    last.early = last.early + (pt.early or 0)
    last.late = last.late + (pt.late or 0)
    last.new = last.new + (pt.new or 0)
  else
    pts[#pts + 1] = { d = today, min = lowest(nil, pt.min), med = pt.med or 0, n = pt.n or 0, s = pt.s or 0,
      early = pt.early or 0, late = pt.late or 0, new = pt.new or 0 }
  end
  local cutoff = today - keepDays + 1
  local kept = {}
  for _, p in ipairs(pts) do
    if p.d >= cutoff then kept[#kept + 1] = p end
  end
  return C.encode(kept)
end

function C.prune(h, today, keepDays)
  local cutoff, deleted = today - keepDays + 1, 0
  for k, v in pairs(h) do
    local kept = {}
    for _, p in ipairs(C.decode(v)) do
      if p.d >= cutoff then kept[#kept + 1] = p end
    end
    if #kept == 0 then
      h[k] = nil
      deleted = deleted + 1
    else
      h[k] = C.encode(kept)
    end
  end
  return deleted
end

-- Statistics
local function sortedCopy(list)
  local t = {}
  for i = 1, #list do t[i] = list[i] end
  table.sort(t)
  return t
end

function C.median(list)
  local n = #list
  if n == 0 then return nil end
  local t = sortedCopy(list)
  if n % 2 == 1 then return t[(n + 1) / 2] end
  return math.floor((t[n / 2] + t[n / 2 + 1]) / 2)
end

function C.quantile(list, q)
  local n = #list
  if n == 0 then return nil end
  return sortedCopy(list)[math.max(1, math.ceil(q * n))]
end

function C.str(early, late)
  return (early + 1) / (early + late + 2)
end

function C.stats(str, today)
  local pts, mins14, mins7 = {}, {}, {}
  local early, late = 0, 0
  for _, p in ipairs(C.decode(str)) do
    if p.d > today - 14 then
      pts[#pts + 1] = p
      mins14[#mins14 + 1] = p.min
      early, late = early + p.early, late + p.late
      if p.d > today - 7 then mins7[#mins7 + 1] = p.min end
    end
  end
  local r = { days = #pts, str = C.str(early, late), obs = early + late }
  if r.days > 0 then
    r.salesPerDay = early / r.days
    r.listings = pts[r.days].n
  end
  local m14 = C.median(mins14)
  if #mins7 >= 3 and #mins14 >= 3 and m14 ~= 0 then
    r.trend = C.median(mins7) / m14 - 1
  end
  if #mins14 >= 4 and m14 ~= 0 then
    r.volatility = (C.quantile(mins14, 0.75) - C.quantile(mins14, 0.25)) / m14
  end
  return r
end

function C.daysToSell(cheaper, salesPerDay)
  if not salesPerDay or salesPerDay == 0 then return nil end
  return (cheaper + 1) / salesPerDay
end

-- Market value
function C.soldList(str)
  local out = {}
  if not str then return out end
  for v in str:gmatch("[^,]+") do
    local n = tonumber(v)
    if n then out[#out + 1] = n end
  end
  return out
end

function C.pushSold(str, price, keep)
  local list = C.soldList(str)
  list[#list + 1] = price
  local first = math.max(1, #list - (keep or 10) + 1)
  local parts = {}
  for i = first, #list do parts[#parts + 1] = ("%.0f"):format(list[i]) end
  return table.concat(parts, ",")
end

function C.marketValue(a)
  if a.sold and #a.sold >= 3 then return C.median(a.sold), "E", #a.sold end
  local mins = {}
  for _, p in ipairs(C.decode(a.hist)) do
    if p.d > a.today - 7 then mins[#mins + 1] = p.min end
  end
  if #mins > 0 and #mins >= (a.minDays or 3) then return C.median(mins), "M", #mins end
  if a.lastSale then return a.lastSale, "S", 1 end
  return nil
end

-- Deal maths
local function netOf(o)
  local S = o.copperOK and o.market or C.floorSilver(o.market)
  local posts = math.min(1 / (o.str or 0.5), 3)
  local net = math.floor(S * (1 - (o.cut or 0.05))) - math.floor((o.deposit or 0) * posts + 0.5)
  return net, posts
end

function C.deal(p, o)
  local net, posts = netOf(o)
  local profit = net - p
  local confidence = math.min(1, (o.samples or 0) / 5)
  local vendor = o.vendor
  local flip = vendor ~= nil and vendor > p
  return {
    profit = profit,
    roi = p ~= 0 and profit / p or nil,
    net = net,
    posts = posts,
    confidence = confidence,
    score = profit * confidence,
    vendorFlip = flip,
    vendorProfit = flip and vendor - p or nil,
  }
end

function C.maxBuy(R, o)
  return math.floor((netOf(o)) / (1 + R))
end

function C.isHit(p, d, rule)
  if d.vendorFlip then return true end
  if d.profit < (rule.minProfit or 0) then return false end
  if rule.maxPct and p > rule.market * rule.maxPct then return false end
  return d.confidence >= (rule.minConfidence or 0.4)
end

function C.depositEstimate(vendor, dur, k, goblin, copperOK)
  local est = math.floor((vendor or 0) * k[dur] * (goblin and 5 or 1))
  return math.max(copperOK and 1 or 100, est)
end

-- Selling. A suggested buyout matches the lowest other listing (equal prices sell newest first), else the market
-- value, else nil; never below vendor + 1 copper, and in whole silver where the AH takes no copper.
function C.suggestBuyout(lowest, market, vendor, copperOK)
  local p = lowest or market
  if not p then return nil end
  p = math.max(p, (vendor or 0) + 1)
  return copperOK and p or math.ceil(p / 100) * 100
end

-- The sale price that pays back cost + deposits so far.
function C.breakEven(basis, cut) return math.ceil(basis / (1 - cut)) end

-- What a sale pays before the deposit refund: the buyout less the AH cut, rounded down as the mail does.
function C.netSale(buyout, cut) return buyout - math.floor(buyout * cut) end

-- Duration index 1|2|3 (2 h / 8 h / 24 h) for an item that sells in about `days` days; 24 h without sales data.
function C.suggestDuration(days)
  if days and days <= 2 / 24 then return 1 end
  if days and days <= 8 / 24 then return 2 end
  return 3
end

-- Undercut by (yours - lowest): relisting at the lowest gains less than the cancel cost plus a new deposit.
function C.relistLoses(yours, lowest, cut, cancelCost, deposit)
  return (yours - lowest) * (1 - cut) < cancelCost + deposit
end

-- Sniper
function C.browseDiff(prev, rows)
  local nextMap, flagged = {}, {}
  for _, r in ipairs(rows) do
    nextMap[r.key] = ("%.0f:%.0f"):format(r.min, r.qty)
    local old = prev and prev[r.key]
    local oMin, oQty
    if old then oMin, oQty = old:match("^(%-?%d+):(%-?%d+)$") end
    local why
    if not oMin then
      why = "new"
    elseif r.min < tonumber(oMin) then
      why = "cheaper"
    elseif r.qty > tonumber(oQty) then
      why = "more"
    end
    if why then flagged[#flagged + 1] = { key = r.key, why = why } end
  end
  return nextMap, flagged
end

function C.pressNext(st, ahOpen, ready, n)
  if not ahOpen then return "closed" end
  if n == 0 then return "none" end
  if not ready then return "busy" end
  st.i = st.i % n + 1
  return "query", st.i
end

-- Full-scan diff
function C.fingerprint(key, seller, buyout, count)
  return key .. "|" .. seller .. "|" .. buyout .. "|" .. count
end

function C.scanDiff(prev, cur)
  local byKey, relisted = {}, {}
  local function slot(key)
    local s = byKey[key]
    if not s then
      s = { new = 0, early = 0, late = 0, earlyPrices = {} }
      byKey[key] = s
    end
    return s
  end
  for fp, e in pairs(cur) do
    if not prev[fp] then
      slot(e.key).new = slot(e.key).new + 1
      -- Forever hides sellers in full scans (owner is nil): an unknown seller can't prove a relist
      if e.seller and e.seller ~= "" then relisted[e.key .. "|" .. e.seller] = true end
    end
  end
  for fp, e in pairs(prev) do
    if not cur[fp] and not (e.seller and relisted[e.key .. "|" .. e.seller]) then
      local s = slot(e.key)
      if e.bucket == 1 then
        s.late = s.late + 1
      else
        s.early = s.early + 1
        s.earlyPrices[#s.earlyPrices + 1] = e.buyout
      end
    end
  end
  return byKey
end

-- Hour rows: one day's two counters per server hour, 24 fields "a:b" (hours 0-23) joined by ",".
function C.hourDecode(str)
  local a, b, h = {}, {}, 0
  for x, y in (str or ""):gmatch("(%d+):(%d+)") do
    if h > 23 then break end
    a[h], b[h], h = tonumber(x), tonumber(y), h + 1
  end
  for i = h, 23 do a[i], b[i] = 0, 0 end
  return a, b
end

function C.hourAdd(str, hour, x, y)
  local a, b = C.hourDecode(str)
  a[hour], b[hour] = a[hour] + x, b[hour] + y
  local parts = {}
  for h = 0, 23 do parts[h + 1] = ("%.0f:%.0f"):format(a[h], b[h]) end
  return table.concat(parts, ",")
end

-- rows: day -> { m = <minutes:pairs row>, [class] = <new:early row> }
function C.pruneDays(rows, today, keepDays)
  for d in pairs(rows) do
    if d < today - keepDays + 1 then rows[d] = nil end
  end
end

-- Sums over the last keepDays days, for one class or (cls nil) all: per hour new, early and observed
-- minutes, plus the total minutes and the days that had a scan pair.
function C.hourTotals(rows, today, keepDays, cls)
  local t = { new = {}, early = {}, mins = {}, minutes = 0, days = 0 }
  for h = 0, 23 do t.new[h], t.early[h], t.mins[h] = 0, 0, 0 end
  for d, day in pairs(rows) do
    if d > today - keepDays and d <= today and day.m then
      t.days = t.days + 1
      local m = C.hourDecode(day.m)
      for h = 0, 23 do
        t.mins[h] = t.mins[h] + m[h]
        t.minutes = t.minutes + m[h]
      end
      for c, row in pairs(day) do
        if c ~= "m" and (cls == nil or c == cls) then
          local n, e = C.hourDecode(row)
          for h = 0, 23 do t.new[h], t.early[h] = t.new[h] + n[h], t.early[h] + e[h] end
        end
      end
    end
  end
  return t
end

-- Top lists: list is sorted by x[field], largest first; x goes in after its equals and the list keeps n.
function C.pushTop(list, x, n, field)
  local i = #list + 1
  while i > 1 and list[i - 1][field] < x[field] do i = i - 1 end
  if i > n then return end
  table.insert(list, i, x)
  list[n + 1] = nil
end

-- Today's listing count over the previous 14 days' average, when that is a flood: more than 2x, over
-- at least 3 earlier days, with at least 5 listed now. Otherwise nil.
function C.floodRatio(str, today)
  local now, sum, days = nil, 0, 0
  for _, p in ipairs(C.decode(str)) do
    if p.d == today then
      now = p.n
    elseif p.d >= today - 14 and p.d < today then
      sum, days = sum + p.n, days + 1
    end
  end
  if now and now >= 5 and days >= 3 and now * days > 2 * sum then return now * days / sum end
end

-- item: the L.byItem row for the name (or nil); st: C.stats. Returns true and the reason, or false.
function C.isTrap(item, st)
  if item and item.n >= 2 and item.medianROI and item.medianROI < 0 then
    return true, ("median ROI %d%% over %d flips"):format(math.floor(item.medianROI * 100 + 0.5), item.n)
  end
  if st and st.obs and st.obs >= 5 and st.str < 0.2 then
    return true, ("sell-through %d%% over %d observations"):format(math.floor(st.str * 100 + 0.5), st.obs)
  end
  return false
end

function C.volatilityLabel(v)
  if not v then return "-" end
  return v < 0.1 and "Low" or v < 0.25 and "Medium" or "High"
end

-- C.stats trend as a signed, coloured percentage (green up, red down), or nil without one.
function C.trendText(t)
  if not t then return nil end
  local p = math.floor(math.abs(t) * 100 + 0.5)
  if p == 0 then return "0%" end
  return (t > 0 and "|cff1eff00+" or "|cffff4a3a-") .. p .. "%|r"
end
