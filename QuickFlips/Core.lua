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

-- Daily history codec: a point is "d:min:med:n:s:early:late:new"; trailing 0 fields are dropped, never under 4 fields.
local FIELDS = { "d", "min", "med", "n", "s", "early", "late", "new" }

local function point(str)
  local p, i = {}, 0
  for x in (str .. ":"):gmatch("([^:]*):") do
    i = i + 1
    local v = FIELDS[i] and x:match("^%-?%d+$") and tonumber(x)
    if not v then return nil end -- a 9th field or a non-number
    p[FIELDS[i]] = v
  end
  if i < 4 then return nil end
  for j = i + 1, 8 do p[FIELDS[j]] = 0 end
  return p
end

function C.decode(str)
  local out = {}
  for pt in (str or ""):gmatch("[^;]+") do out[#out + 1] = point(pt) end
  return out
end

function C.encode(points)
  local parts = {}
  for i, p in ipairs(points) do
    local f, n = {}, 8
    while n > 4 and (p[FIELDS[n]] or 0) == 0 do n = n - 1 end
    for j = 1, n do f[j] = ("%.0f"):format(p[FIELDS[j]] or 0) end -- %d saturates at 2^31 on Windows Lua
    parts[i] = table.concat(f, ":")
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

-- An item + suffix key ("14928:b12753"); history is kept per base item only (an itemID or "p:<species>").
function C.isVariantKey(k) return k:find("^%d+:") ~= nil end

-- One h entry trimmed and pruned to keepDays, or nil: a variant key, or no point left.
function C.trimHistory(k, v, today, keepDays)
  if C.isVariantKey(k) then return nil end
  local kept = {}
  for _, p in ipairs(C.decode(v)) do
    if p.d >= today - keepDays + 1 then kept[#kept + 1] = p end
  end
  if #kept > 0 then return C.encode(kept) end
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

local function indexOf(list, v)
  for i, x in ipairs(list or {}) do
    if x == v then return i end
  end
end

-- Snapshot (db.snap): the last scan, every listing once as a token unit * 4 + band, in base 36, per suffix group:
-- "group=tok,tok;group=tok" with group "0" first (the other groups start with a letter), tokens ascending.
-- Band 0-3 from the replicate time-left 1-4 only (Short, Medium, Long, Very long); its least time left in seconds:
C.BAND_MIN = { [0] = 0, [1] = 1800, [2] = 7200, [3] = 43200 }

function C.bandOf(left)
  if left == 2 or left == 3 or left == 4 then return left - 1 end
  return 0
end

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

function C.b36(n)
  local s = ""
  repeat
    local d = n % 36
    s = DIGITS:sub(d + 1, d + 1) .. s
    n = (n - d) / 36
  until n == 0
  return s
end

local function un36(s) -- tonumber(s, 36) saturates at 2^32 - 1 on Windows Lua: 6 digits (under 2^32) at a time
  local n = 0
  for i = 1, #s, 6 do
    local part = s:sub(i, i + 5)
    n = n * 36 ^ #part + tonumber(part, 36)
  end
  return n
end

function C.snapEncode(groups)
  local names, parts = {}, {}
  for g, list in pairs(groups) do
    if #list > 0 then names[#names + 1] = g end
  end
  table.sort(names)
  for i, g in ipairs(names) do
    local t = sortedCopy(groups[g])
    for j = 1, #t do t[j] = C.b36(t[j]) end
    parts[i] = g .. "=" .. table.concat(t, ",")
  end
  return table.concat(parts, ";")
end

function C.snapDecode(str)
  local out = {}
  for g, toks in (str or ""):gmatch("([^;=]+)=([^;]*)") do
    local t = {}
    for tok in toks:gmatch("[0-9a-z]+") do t[#t + 1] = un36(tok) end
    out[g] = t
  end
  return out
end

-- Every listing's unit price, sorted.
function C.snapPrices(str)
  local t = {}
  for tok in (str or ""):gmatch("[=,]([0-9a-z]+)") do t[#t + 1] = math.floor(un36(tok) / 4) end
  table.sort(t)
  return t
end

-- Can the snapshot still weigh layer 2? Its scan's day within 3 days (older ones are removed by the upkeep).
function C.snapFresh(snap, today) return snap ~= nil and C.day(snap.t or 0) >= today - 2 end

local function desc(a, b) return a > b end

local function byPrice(list) -- price -> its bands, high to low
  local m = {}
  for _, x in ipairs(list or {}) do
    local p = math.floor(x / 4)
    m[p] = m[p] or {}
    table.insert(m[p], x % 4)
  end
  for _, b in pairs(m) do
    if #b > 1 then table.sort(b, desc) end
  end
  return m
end

-- Pair two snapshots of one base item: old and new map a group to its tokens; gap = seconds between the two scans'
-- starts; mine = your own asks of the item, consumed as they match. A vanished listing is yours, a relist (its group
-- has a new listing), sold (gap + 60 s under its band's least time left), late (band 0 within 30 min) or not counted.
-- was = the unit prices of the old scan's rows of the item it could not read: at a price where the item has no more
-- new listings than was has rows, they are those rows read now (not new, no relist); where it has more, r.new loses
-- one per row but which is new is unknown, so every one of them is a relist for its group (an undercount, never a sale).
-- Limit: a group where one listing sold and another was relisted in the same gap records no sale (an undercount);
-- pair each new listing with one vanished listing if busy groups matter
function C.snapDiff(old, new, gap, mine, was)
  local r, groups, seen = { early = 0, late = 0, new = 0, sales = {} }, {}, {}
  mine = mine or {}
  for _, t in ipairs({ old, new }) do
    for g in pairs(t) do
      if not seen[g] then seen[g], groups[#groups + 1] = true, g end
    end
  end
  table.sort(groups)
  local fresh, gone, cnt, wc = {}, {}, {}, {} -- per group its new prices and vanished listings; per price the counts
  for _, g in ipairs(groups) do
    local o, n, f, v, prices = byPrice(old[g]), byPrice(new[g]), {}, {}, {}
    local function add(p) f[#f + 1], cnt[p] = p, (cnt[p] or 0) + 1 end
    for p, nb in pairs(n) do
      if not o[p] then
        for _ = 1, #nb do add(p) end
      end
    end
    for p in pairs(o) do prices[#prices + 1] = p end
    table.sort(prices)
    for _, p in ipairs(prices) do -- bands high to low; a listing's band only falls
      local ob, nb, i, j = o[p], n[p] or {}, 1, 1
      while i <= #ob and j <= #nb do
        if ob[i] >= nb[j] then i = i + 1 else add(p) end
        j = j + 1
      end
      for _ = j, #nb do add(p) end
      for k = i, #ob do v[#v + 1] = { p = p, b = ob[k] } end -- the least time left vanished
    end
    fresh[g], gone[g] = f, v
  end
  for _, p in ipairs(was or {}) do wc[p] = (wc[p] or 0) + 1 end
  for p, c in pairs(cnt) do r.new = r.new + c - math.min(c, wc[p] or 0) end
  for _, g in ipairs(groups) do
    local relist = false
    for _, p in ipairs(fresh[g]) do if cnt[p] > (wc[p] or 0) then relist = true end end
    for _, x in ipairs(gone[g]) do
      local own = indexOf(mine, x.p)
      if own then
        table.remove(mine, own)
      elseif not relist then
        if gap + 60 < C.BAND_MIN[x.b] then
          r.early, r.sales[#r.sales + 1] = r.early + 1, { p = x.p, g = g }
        elseif x.b == 0 and gap <= 1800 then
          r.late = r.late + 1
        end
      end
    end
  end
  return r
end

-- Scan-detected sales (db.sales): "day:price[:group]" joined by ",", oldest first; every sale of the last 14 days.
function C.salesList(str, today)
  local out = {}
  for e in (str or ""):gmatch("[^,]+") do
    local d, p, g = e:match("^(%d+):(%d+):?(.*)$")
    d = tonumber(d)
    if d and d > today - 14 then out[#out + 1] = { d = d, p = tonumber(p), g = g ~= "" and g or "0" } end
  end
  return out
end

-- adds = { { p = price, g = group } }, dated today; from (optional): days before it go too (the byte bound).
function C.salesPush(str, today, adds, from)
  local parts = {}
  for _, e in ipairs(C.salesList(str, today)) do
    if e.d >= (from or 0) then parts[#parts + 1] = e end
  end
  for _, a in ipairs(adds or {}) do parts[#parts + 1] = { d = today, p = a.p, g = a.g } end
  for i, e in ipairs(parts) do
    parts[i] = ("%.0f:%.0f"):format(e.d, e.p) .. ((e.g and e.g ~= "0") and (":" .. e.g) or "")
  end
  return table.concat(parts, ",")
end

-- One house's sales are held to SALES_BYTES (docs/V31_SPEC.md 13.2): each entry's text and its comma, per day.
C.SALES_BYTES = 560000
function C.salesBytes(str, byDay)
  for e in (str or ""):gmatch("[^,]+") do
    local d = tonumber(e:match("^(%d+)"))
    if d then byDay[d] = (byDay[d] or 0) + #e + 1 end
  end
  return byDay
end

-- The oldest day from which the bytes up to today fit cap, or nil when they all fit. Limit: today's sales alone can
-- pass the bound (from = today keeps them).
function C.salesCut(byDay, cap, today)
  local days, total = {}, 0
  for d, b in pairs(byDay) do days[#days + 1], total = d, total + b end
  if total <= cap then return nil end
  table.sort(days, function(a, b) return a > b end)
  local sum, from = 0, today
  for _, d in ipairs(days) do
    sum = sum + byDay[d]
    if sum > cap then return from end
    from = d
  end
  return from
end

-- One house's old db.sold (prices per link key) into its sales map, every price dated today.
function C.soldToSales(sold, sales, today)
  local keys = {}
  for k in pairs(sold or {}) do keys[#keys + 1] = k end
  table.sort(keys) -- the same order on every run
  for _, k in ipairs(keys) do
    local hk, adds = tostring(C.itemIDFromKey(k) or k), {}
    for p in sold[k]:gmatch("%d+") do adds[#adds + 1] = { p = tonumber(p), g = k:match("^%d+:(.+)$") or "0" } end
    local s = C.salesPush(sales[hk], today, adds)
    sales[hk] = s ~= "" and s or nil
  end
  return sales
end

-- The one-time migration and the daily prune in one synchronous pass (Data.lua runs the same steps in 5 ms slices):
-- history per base item, trimmed and pruned; sales pruned to 14 days, then to SALES_BYTES by whole days (oldest
-- first); db.sold converted and removed; stale snapshots removed; v = 2 last. A second run changes nothing.
function C.upkeep(db, today, keepDays)
  db.h, db.sales = db.h or {}, db.sales or {}
  for _, house in ipairs({ "F", "G" }) do
    local h, sales, byDay = {}, {}, {}
    for k, v in pairs(db.h[house] or {}) do h[k] = C.trimHistory(k, v, today, keepDays) end
    for k, v in pairs(db.sales[house] or {}) do
      local s = C.salesPush(v, today, {})
      if s ~= "" then sales[k] = s; C.salesBytes(s, byDay) end
    end
    local from = C.salesCut(byDay, C.SALES_BYTES, today)
    if from then
      for k, v in pairs(sales) do
        local s = C.salesPush(v, today, {}, from)
        sales[k] = s ~= "" and s or nil
      end
    end
    db.h[house], db.sales[house] = h, sales
  end
  if db.sold then
    for _, house in ipairs({ "F", "G" }) do C.soldToSales(db.sold[house], db.sales[house], today) end
    db.sold = nil
  end
  for house, snap in pairs(db.snap or {}) do
    if not C.snapFresh(snap, today) then db.snap[house] = nil end
  end
  db.v, db.pruned = 2, today
  return db
end

-- Suffix factors (db.sfx). One item's samples from one scan: tok = { [group] = tokens }, med = the median of all its
-- listings, nameOf(group) = a suffix name or nil. Groups of one name are pooled; under 2 names give none (one
-- name's ratio is 1 by construction). Returns { [name] = its median / med }.
function C.sfxSamples(tok, med, nameOf)
  local by, names, out = {}, 0, {}
  for g, list in pairs(tok) do
    local name = g ~= "0" and nameOf(g)
    if name then
      if not by[name] then by[name], names = {}, names + 1 end
      for _, x in ipairs(list) do table.insert(by[name], math.floor(x / 4)) end
    end
  end
  if names < 2 or not med or med <= 0 then return out end
  for name, prices in pairs(by) do out[name] = C.median(prices) / med end
  return out
end

-- The median of one (type, suffix name)'s samples, clamped 0.25-4, 2 decimals; nil under 10 samples.
function C.sfxFactor(samples)
  local n = #samples
  if n < 10 then return nil end
  local t = sortedCopy(samples)
  local m = n % 2 == 1 and t[(n + 1) / 2] or (t[n / 2] + t[n / 2 + 1]) / 2 -- unfloored: C.median floors
  return math.floor(math.min(4, math.max(0.25, m)) * 100 + 0.5) / 100
end

-- Deposits
function C.depositEstimate(vendor, dur, k, goblin, copperOK)
  local est = math.floor((vendor or 0) * k[dur] * (goblin and 5 or 1))
  return math.max(copperOK and 1 or 100, est)
end

-- Fair value: what an item usually sells for, from three layers (sales, this item's own prices, similar
-- items). Every input is passed in, `today` included.
local function contains(list, v) return indexOf(list, v) ~= nil end

-- db.items value: "class:sub:inv:q:req:ilvl:lvl:vendor", an empty field for unknown.
local ITEM_FIELDS = { "class", "sub", "inv", "q", "req", "ilvl", "lvl", "vendor" }

function C.itemEncode(t)
  local parts = {}
  for i, k in ipairs(ITEM_FIELDS) do parts[i] = t[k] and ("%.0f"):format(t[k]) or "" end
  return table.concat(parts, ":")
end

function C.itemDecode(s)
  local t, f = {}, split(s or "")
  for i, k in ipairs(ITEM_FIELDS) do t[k] = f[i] and tonumber(f[i]) end
  return t
end

-- Similar-items group: armor (4) and weapons (2) only; Robe (20) counts as Chest (5); a weapon's subclass is its slot.
function C.simGroup(class, sub, inv, q)
  if class == 2 then inv = 0 elseif class ~= 4 then return nil end
  if not (sub and inv and q) then return nil end
  if inv == 20 then inv = 5 end
  return class .. "." .. sub .. "." .. inv .. "." .. q
end

-- Are a and b within x levels? Required level when both know it (no fallback then), else item level.
function C.near(a, b, x)
  if a.req and b.req then return math.abs(a.req - b.req) <= x and "req" or nil end
  if a.ilvl and b.ilvl and math.abs(a.ilvl - b.ilvl) <= x then return "ilvl" end
end

-- This item's own prices (all suffixes). Value: median of the daily medians over 7 days, ask-median days skipped.
-- Weight: its listings in the last scan (listed: the snapshot's sorted prices) less one per open post's price and
-- one at the judged price; >= 3, max 10. Without a fresh snapshot (listed nil): the newest day's count (within 3
-- days) less your open posts and one at a matching minimum. mine (a non-empty list): your asks of the posts up at
-- the snapshot's time (docs/V2_SELL_FOCUS_SPEC.md 7.3), taken from listed in place of asks; the median skip keeps asks.
function C.ownLayer(hist, today, asks, price, listed, mine)
  local pts, meds, has = C.decode(hist), {}, false
  for _, p in ipairs(pts) do
    if p.d > today - 7 then
      has = true
      if not contains(asks, p.med) then meds[#meds + 1] = p.med end
    end
  end
  local v, newest, n = C.median(meds), pts[#pts], 0
  if newest and newest.d < today - 2 then newest = nil end
  local rest
  if listed then
    rest = {}
    for i = 1, #listed do rest[i] = listed[i] end
    for _, x in ipairs(mine and #mine > 0 and mine or asks or {}) do
      local i = indexOf(rest, x)
      if i then table.remove(rest, i) end
    end
    local i = price and indexOf(rest, price)
    if i then table.remove(rest, i) end
    n = #rest
  elseif newest then
    n = math.max(0, newest.n - #(asks or {}) - ((price and newest.min == price) and 1 or 0))
  end
  return { v = v, n = n, w = (v and n >= 3) and math.min(n, 10) or 0, med = newest and newest.med, has = has,
    list = rest }
end

local EV = { "Thin", "Some", "Solid" }
local EV_RANK = { Thin = 1, Some = 2, Solid = 3 }

-- L = { own = C.ownLayer(...), sim = { usual prices }, sales = { own sale prices }, scan = { scan sale prices },
-- factor = the suffix factor or nil }. Evidence, T and the snipe test use the unscaled (any-suffix) layers. Goods
-- without a similar-items group only: gear takes C.fairSfx.
function C.fair(L)
  local own, sim = L.own or { n = 0, w = 0 }, L.sim or {}
  local wo, vo, nm = own.w or 0, own.v or 0, #sim
  local wm = nm >= 3 and math.min(nm, 15) or 0
  local vm = wm > 0 and C.median(sim) or 0
  local lv = wo + wm > 0 and (wo * vo + wm * vm) / (wo + wm) -- listing value; a scan sale under half is a snipe
  local all = {}
  for _, p in ipairs(L.scan or {}) do
    if not lv or p >= lv / 2 then all[#all + 1] = p end
  end
  for _, p in ipairs(L.sales or {}) do all[#all + 1] = p end -- own sales last: exact prices outlast the cap
  local sales = {}
  for i = math.max(1, #all - 9), #all do sales[#sales + 1] = all[i] end
  local ns = #sales
  local ws = 3 * math.min(ns, 5)
  local W = ws + wo + wm
  local f = { w = W, ws = ws, wo = wo, wm = wm, ns = ns, no = own.n or 0, nm = nm, simOnly = ws == 0 and wo == 0,
    has = own.has }
  local r = (W >= 15 and not f.simOnly) and 3 or W >= 6 and 2 or W >= 3 and 1 or 0
  local T = {} -- usual prices and other listings only: the judged listing never widens its own spread
  if wm > 0 then for i = 1, nm do T[i] = sim[i] end end
  if wo > 0 then
    if own.list then for _, p in ipairs(own.list) do T[#T + 1] = p end else T[#T + 1] = own.med end
  end
  -- the layers' own values, for the detail strip: the similar median, the own value, the sales' median, T's ends
  f.vm, f.vo, f.vs = wm > 0 and vm or nil, own.v, ns > 0 and C.median(sales) or nil
  if #T > 0 then
    f.lo, f.hi = math.min(unpack(T)), math.max(unpack(T))
  end
  if #T >= 3 then
    f.p25, f.p75 = C.quantile(T, 0.25), C.quantile(T, 0.75)
    if f.p75 > 3 * f.p25 then f.vary, r = true, r - 1 end
  end
  f.factor = L.factor
  if r <= 0 then
    f.why = (W > 0 and f.vary) and "vary" or "none"
    return f
  end
  local v = C.floorSilver(math.floor((ws * (C.median(sales) or 0) + wo * vo + wm * vm) / W * (L.factor or 1)))
  if v <= 0 then -- under 1 silver: no price (a 0 fair value would divide C.band by zero)
    f.why = "none"
    return f
  end
  f.ev, f.v = EV[r], v
  return f
end

-- Suffix-first fair value for gear (docs/CORE_SPEC.md, docs/V2_SELL_FOCUS_SPEC.md 23). Every price is a logarithm. A
-- key is an item + suffix name ("0": none). Its evidence KV: the recency-weighted mean of its newest market view
-- (weight min(#prices, NCAP)) and your sales (weight 1), each weight x 0.5 ^ (age / H); your expiries and cancels at
-- RHO x ask join only where under the rest. P0 = median over the item and its similar items of B (each suffix's KV over
-- its own factor, weighted) x your factor; P1 = shrink(median of the similar items' KV for your suffix, n1 = sum of
-- min(weight, 1), toward P0); v = shrink(this key's KV, its weight, toward P1); shrink(m, n, p) = (n m + K p) / (n + K).
C.SFX = { H = 2 * 86400, K = 1, RHO = 0.9, NCAP = 5 }

local function lmedian(list) -- unfloored (the values are logarithms)
  local n = #list
  if n == 0 then return nil end
  local s = sortedCopy(list)
  return n % 2 == 1 and s[(n + 1) / 2] or (s[n / 2] + s[n / 2 + 1]) / 2
end
C.medianRaw = lmedian -- unfloored, the mean of the middle two; nil for an empty list

local function shrink(m, n, prior, K)
  if not m then return prior end
  if not prior then return m end
  return (n * m + K * prior) / (n + K)
end

-- A market view of one key from one answer: prices = the others' unit prices it showed (a scan or an item search: every
-- listing; a browse row: its cheapest only). Value: their median; weight: min(#prices, NCAP). judged: one listing at
-- that price leaves first (a listing never prices itself); none left: nil.
function C.liveView(prices, t, judged, P)
  P = P or C.SFX
  local ps = {}
  for i, p in ipairs(prices) do ps[i] = p end
  if judged then
    for i, p in ipairs(ps) do if p == judged then table.remove(ps, i) break end end
  end
  if #ps == 0 then return nil end
  return { m = lmedian(ps), w = math.min(#ps, P.NCAP), t = t }
end

-- One key's evidence: m, w (with the expiries under its own rest), mr, wr (without them), ex, counts.
local function kv(key, t, P)
  local function d(at) return 0.5 ^ (math.max(t - at, 0) / P.H) end
  local sw, sx, ex, nl, ns = 0, 0, {}, 0, 0
  if key.view and key.view.m and key.view.m > 0 then
    local w = key.view.w * d(key.view.t)
    sw, sx, nl = sw + w, sx + w * math.log(key.view.m), 1
  end
  for _, o in ipairs(key.outs or {}) do
    if o.out == "sold" or o.out == "seen" then -- seen: another seller's sale your scans detected
      local w = d(o.t)
      sw, sx, ns = sw + w, sx + w * math.log(o.ask), ns + 1
    else
      ex[#ex + 1] = { math.log(P.RHO * o.ask), d(o.t) }
    end
  end
  local e = { mr = sw > 0 and sx / sw or nil, wr = sw, ex = ex, nl = nl, ns = ns, ne = 0 }
  for _, x in ipairs(ex) do
    if not e.mr or x[1] < e.mr then sw, sx, e.ne = sw + x[2], sx + x[2] * x[1], e.ne + 1 end
  end
  if sw <= 0 then return nil end
  e.m, e.w = sx / sw, sw
  return e
end

-- o = { t, sfx (a name, "0": none), items = { [1] = the judged item, [2..] = its similar items }, factor = { [name] =
-- the type's factor } }; item = { [name] = { view = { m, w, t } or nil, outs = { { ask, out, t } } } }. Returns f: v
-- (whole silver) and ev, or why ("none", "vary"); layer ("item", "similar", "other") and the shares s2, s1, s0; n2, n1,
-- nsim, own, p0, p1, factor; mid (the similar items' middle) and simAt (their indices); lo, hi, p25, p75.
-- M (optional, one per pass and o.t): { kv = {}, b = {} }, each similar item's (i >= 2) evidence and base value by its
-- table, computed once; the judged item never. Valid while no item table it has seen changes; the same results.
function C.fairSfx(o, P, M)
  P = P or C.SFX
  local K, s, log, exp, min, floor = P.K, o.sfx, math.log, math.exp, math.min, math.floor
  local function F(name)
    if name == "0" or name == "?" then return 0 end -- "?": your suffix is not known; the base value (factor 1)
    local f = o.factor and o.factor[name]
    return f and log(f) or nil
  end
  local kvs = {}
  for i, it in ipairs(o.items) do
    local e = M and i > 1 and M.kv[it]
    if not e then
      e = {}
      for name, key in pairs(it) do e[name] = kv(key, o.t, P) end
      if M and i > 1 then M.kv[it] = e end
    end
    kvs[i] = e
  end
  local function B(i, skip)
    local sw, sx = 0, 0
    for name, e in pairs(kvs[i]) do
      local f = name ~= skip and F(name)
      if f then sw, sx = sw + e.w, sx + e.w * (e.m - f) end
    end
    if sw > 0 then return sx / sw end
  end
  local bs, sufVals, n1, simAt = {}, {}, 0, {}
  bs[1] = B(1, s)
  for i = 2, #o.items do
    local b
    if M then
      b = M.b[o.items[i]]
      if b == nil then b = B(i) or false; M.b[o.items[i]] = b end
      b = b or nil
    else
      b = B(i)
    end
    bs[#bs + 1] = b
    local e = kvs[i][s]
    if e then sufVals[#sufVals + 1], n1, simAt[#simAt + 1] = e.m, n1 + min(e.w, 1), i end
  end
  local fS, b0 = F(s), lmedian(bs)
  local p0 = b0 and fS and b0 + fS or nil
  local p1 = shrink(lmedian(sufVals), n1, p0, K)
  local own = kvs[1][s]
  if own and #own.ex > 0 then -- your expiries on this key against the rest with its prior: they only ever lower it
    local v0 = shrink(own.mr, own.wr, p1, K)
    local sw, sx, ne = own.wr, (own.mr or 0) * own.wr, 0
    for _, x in ipairs(own.ex) do
      if not v0 or x[1] < v0 then sw, sx, ne = sw + x[2], sx + x[2] * x[1], ne + 1 end
    end
    own = sw > 0 and { m = sx / sw, w = sw, nl = own.nl, ns = own.ns, ne = ne } or nil
  end
  local n2 = own and own.w or 0
  local v = shrink(own and own.m, n2, p1, K)
  local f = { n2 = n2, n1 = n1, nsim = #sufVals, own = own, p0 = p0 and exp(p0), p1 = p1 and exp(p1),
    factor = fS and exp(fS), mid = #sufVals > 0 and exp(lmedian(sufVals)) or nil, simAt = simAt }
  if not v then f.why = "none"; return f end
  f.s2 = own and (p1 and n2 / (n2 + K) or 1) or 0
  f.s1 = (1 - f.s2) * (#sufVals > 0 and (p0 and n1 / (n1 + K) or 1) or 0)
  f.s0 = 1 - f.s2 - f.s1
  f.layer = f.s2 >= f.s1 and f.s2 >= f.s0 and "item" or f.s1 >= f.s0 and "similar" or "other"
  -- evidence in listings' worth, rounded (a fresh 3-listing view is 2.99): Solid = 3 of this key; Some = 1 of this
  -- key, or 3 similar items with your suffix; else Thin; one step lower when the same-suffix values spread (p75 > 3 x
  -- p25), as C.fair's
  local a, b = floor(n2 + 0.5), floor(n1 + 0.5)
  local r = a >= 3 and 3 or (a >= 1 or b >= 3) and 2 or 1
  local T = {}
  for _, m in ipairs(sufVals) do T[#T + 1] = exp(m) end
  if kvs[1][s] and kvs[1][s].nl > 0 then T[#T + 1] = o.items[1][s].view.m end
  table.sort(T)
  f.lo, f.hi = T[1], T[#T]
  if #T >= 3 then
    local function q(x) local h = (#T - 1) * x + 1; local lo = floor(h); return T[lo] + (h - lo) * (T[min(lo + 1, #T)] - T[lo]) end
    f.p25, f.p75 = q(0.25), q(0.75)
    if f.p75 > 3 * f.p25 then r, f.vary = r - 1, true end
  end
  f.ev = r >= 1 and EV[r] or nil
  local c = floor(exp(v))
  f.v = c - c % 100
  f.raw = f.v
  if not f.ev or f.v <= 0 then f.v, f.why = nil, f.vary and "vary" or "none" end
  return f
end

-- db.live's string for one key: "<server time>:<count>:<p1>,<p2>,..." with its 10 cheapest unit prices.
function C.liveEncode(t, n, prices)
  local s = {}
  for i, p in ipairs(prices) do s[i] = p end
  table.sort(s)
  for i = #s, 11, -1 do s[i] = nil end
  return ("%d:%d:%s"):format(t, n, table.concat(s, ","))
end

function C.liveDecode(str)
  local t, n, list = (str or ""):match("^(%d+):(%d+):([%d,]+)$")
  if not t then return nil end
  local prices = {}
  for p in list:gmatch("%d+") do prices[#prices + 1] = tonumber(p) end
  return { t = tonumber(t), n = tonumber(n), prices = prices }
end

local BANDS = { { 50, "Very low" }, { 80, "Low" }, { 110, "Fair" }, { 150, "High" } }

-- Price as a rounded % of fair, and its band (the band follows the % shown).
function C.band(price, fair)
  local pct = math.floor(price / fair * 100 + 0.5)
  for _, b in ipairs(BANDS) do
    if pct <= b[1] then return pct, b[2] end
  end
  return pct, "Very high"
end

-- A sold auction refunds its deposit, so only relists lose one: posts = 1 / sell-through, clamped 1-3.
local function lostDeposit(o)
  local posts = math.min(3, math.max(1, 1 / (o.str or 0.5)))
  return math.floor((o.deposit or 0) * (posts - 1) + 0.5)
end

local function keep(fair, o) return math.floor(fair * (1 - (o.cut or 0.05))) end

-- o = { cut, deposit, str }
function C.profit(price, fair, o) return keep(fair, o) - lostDeposit(o) - price end

-- The highest whole-silver price that still passes the rule, or nil.
function C.goodBuy(fair, rule, o)
  local cap = (rule.maxPct or 0) > 0 and math.floor(rule.maxPct * fair) or fair
  local g = C.floorSilver(math.min(cap, keep(fair, o) - lostDeposit(o) - (rule.minProfit or 0)))
  if g > 0 then return g end
end

-- The one judge (docs/V31_SPEC.md 4-7) ---------------------------------------------------------------------------
-- The calibrated bars: steals (and Snipe, Price check, the tooltip) and search ideas.
C.BAR = { evDays = 14, ev7 = 7, vendor = 1.25, depth = 20, copies = 2, flood = 1.25, growth = 1.5, slide = 0.90,
  ownDays = 7, knownDays = 4, knownN = 10, lows = 3 }
C.IDEA = { S = 10, keys = 8, dayFrac = 4 / 7, minDays = 2, st = 1.0, deals = 2, dealDays = 2, dealProfit = 10000,
  snipePct = 0.60, snipeCopies = 2, flood = 0.25, supply = 1.25, growth = 0.25, floor = 0.90, crowd = 0.50,
  crowdN = 5, crowdX = 2, max = 5 }
C.GATES = { "reading", "vendor", "suffix", "unknown", "evidence", "price", "profit", "known", "listed", "flooded",
  "growing", "sliding", "yours" }
C.GATE_AT = {}
for i, g in ipairs(C.GATES) do C.GATE_AT[g] = i end

-- Real sales in lists (arrays of outs { out, t, ask }) on days >= from: seen or sold, one per (day, price) within each
-- list. n over all lists; newest = the lowest price on the newest day (at: the list it came from); n7 = lists[1]'s
-- (the own key's) on days >= from7.
function C.saleEvidence(lists, from, from7)
  local n, n7, nd, newest, at = 0, 0, nil, nil, nil
  for i, outs in ipairs(lists) do
    local seen = {}
    for _, o in ipairs(outs) do
      local d = math.floor(o.t / 86400)
      local k = d .. ":" .. o.ask
      if (o.out == "seen" or o.out == "sold") and d >= from and not seen[k] then
        seen[k], n = true, n + 1
        if i == 1 and d >= from7 then n7 = n7 + 1 end
        if not nd or d > nd or (d == nd and o.ask < newest) then nd, newest, at = d, o.ask, i end
      end
    end
  end
  return n, newest, n7, at
end

-- S-copies' cap (5.2): a suffix-less key (all of the item) may hold its 7-day sales' worth, at least 2; others 2.
function C.copyCap(name, n7) return name == "0" and math.max(C.BAR.copies, n7 or 0) or C.BAR.copies end

-- Supply growth over 2 days: share now over the share then; nil without both.
function C.growth(n, tot, n2, tot2)
  if not (n and tot and n2 and tot2) or tot == 0 or n2 == 0 or tot2 == 0 then return nil end
  return (n / tot) / (n2 / tot2)
end

-- A low against the median of the prior days' lows (3 at least).
function C.floorRatio(low, lows)
  if not low or low <= 0 or #lows < C.BAR.lows then return nil end
  return low / C.medianRaw(lows)
end

-- One item's supply on scanned day d (5.4): series = { [day] = { n, med, min } }, tot = { [day] = all listings }.
function C.supplyDay(series, tot, d)
  if not tot[d] then return {} end
  local p = series and series[d]
  if not p then return { n = 0, known = true } end
  local prior, lows = {}, {}
  for k = d - 7, d - 1 do
    local q = series[k]
    if q and (tot[k] or 0) > 0 then
      prior[#prior + 1] = { n = q.n, tot = tot[k] }
      if (q.min or 0) > 0 then lows[#lows + 1] = q.min end
    end
  end
  local s = { n = p.n, min = p.min, lows = lows }
  s.ratio, s.flooded, s.usual = C.supply(p.n, tot[d], prior)
  s.known = s.ratio ~= nil or #prior >= C.BAR.knownDays or p.n < C.BAR.knownN
  local q = series[d - 2]
  s.growth = C.growth(p.n, tot[d], q and q.n, tot[d - 2])
  s.floorR = C.floorRatio(p.min, lows)
  return s
end

-- The judge's facts x (7.1) from j (an item's f.j), the price p (nil: none), rule { maxPct, minProfit } and o = { cut,
-- deposit, str, vendor, r (a live resale), m = { ready, fresh, s0, s1 } }. V = the sale value, base = V or r.
function C.judgeX(j, p, rule, o)
  j = j or {}
  local m, x = o.m or {}, {}
  for k, v in pairs(j) do x[k] = v end
  local r = o.r or j.r
  local V = r and j.newest and C.floorSilver(math.min(r, j.newest))
  x.p, x.r, x.V, x.base = p, r, V or nil, V or r
  x.profit = p and V and C.profit(p, V, o) or nil
  x.vendor, x.maxPct, x.minProfit = o.vendor, rule.maxPct, rule.minProfit
  x.ready, x.fresh, x.s0, x.s1 = m.ready, m.fresh, m.s0 or {}, m.s1 or {}
  -- the item's low now without this copy (a lone copy: none, so it passes); on d1 its own low, unless this copy may be it
  local low = j.lo1
  if p and p == j.lo1 then low = j.lo2 end
  x.slide0 = C.floorRatio(low, x.s0.lows or {})
  if not (p and x.s1.min and p <= x.s1.min) then x.slide1 = x.s1.floorR end
  return x
end

local function over(v, bar) return v ~= nil and v >= bar end

-- The 13 gates (6.1) in C.GATES order: the first that fails (nil: passes), or with all every one that fails. p nil
-- skips vendor, price and profit; maxPct nil skips price, minProfit nil profit; V nil both. A nil measure passes.
function C.stealGate(x, all)
  local B, s0, s1, q, p, V, out = C.BAR, x.s0 or {}, x.s1 or {}, x.q or 0, x.p, x.V, {}
  local function fail(g, yes)
    if yes then out[#out + 1] = g end
    return yes and not all
  end
  if fail("reading", x.ready == false)
    or fail("vendor", p ~= nil and (x.vendor or 0) > 0 and p <= B.vendor * x.vendor)
    or fail("suffix", x.cls == "horrible" or (q < 3 and (x.cls == "mid" or x.cls == "none"))) -- Uncommon: a good one
    or fail("unknown", q < 3 and x.cls == "unknown")
    or fail("evidence", not x.r or (EV_RANK[x.rEv] or 0) < 2 or not V)
    or fail("price", p ~= nil and V ~= nil and x.maxPct ~= nil and p > (x.maxPct > 0 and x.maxPct or 1) * V)
    or fail("profit", p ~= nil and V ~= nil and x.profit ~= nil and x.minProfit ~= nil and x.profit < x.minProfit)
    or fail("known", not x.fresh or not s0.known)
    or fail("listed", (x.depth or 0) >= B.depth or (x.copies or 0) > (x.copyCap or B.copies))
    or fail("flooded", over(s0.ratio, B.flood) or over(s1.ratio, B.flood))
    or fail("growing", over(s0.growth, B.growth) or over(s1.growth, B.growth))
    or fail("sliding", (x.slide0 or 1) < B.slide or (x.slide1 or 1) < B.slide)
    or fail("yours", x.yoursBad == true) then
    return out[1]
  end
  if all then return out end
end

-- rule = { maxPct, minProfit, minEv, vendor }; o = { cut, deposit, str, vendor, r, m, nosfx } (7.1); f.j the item's
-- facts. Price and profit against base (V, else the resale); rank 1 star, 3 judged against a base, 4 none (2 unused).
function C.verdict(price, f, rule, o)
  local v = { flip = o.vendor ~= nil and o.vendor > price, lost = lostDeposit(o) }
  if v.flip then v.flipProfit = o.vendor - price end
  local x = C.judgeX(f.j, price, { maxPct = rule.maxPct or 0, minProfit = rule.minProfit or 0 }, o)
  v.x, v.r, v.V = x, x.r, x.V
  if x.base then
    v.pct, v.band = C.band(price, x.base)
    v.profit = C.profit(price, x.base, o)
  end
  v.gate = C.stealGate(x)
  if v.flip and rule.vendor then
    v.star, v.rank = "full", 1
  elseif not f.v then
    v.rank, v.why = 4, "noprice"
  elseif o.nosfx then
    v.rank, v.why = 4, "nosfx"
  elseif v.gate then
    v.rank, v.why = x.base and 3 or 4, v.gate
  elseif rule.minEv == "Solid" and x.rEv ~= "Solid" then
    v.rank, v.why = 3, "minev"
  else
    v.star, v.rank = "full", 1
  end
  if v.rank == 1 then
    v.sort = math.max(v.profit or v.flipProfit, v.flipProfit or v.profit)
  else
    v.sort = v.rank == 3 and v.pct or price
  end
  return v
end

-- Good buy up to (7.3) from x = C.judgeX(j, nil, {}, o): the price-free gates first, then C.goodBuy on V, then the vendor
-- bar on the result. Returns g, or nil and the gate.
function C.goodBuyAt(x, rule, o)
  local gate = C.stealGate(x)
  if gate then return nil, gate end
  local g = C.goodBuy(x.V, rule, o)
  if not g then return nil, "profit" end
  if o.vendor and g <= C.BAR.vendor * o.vendor then return nil, "vendor" end
  return g
end

-- Row entries d = { v = verdict, row = { key, min } }: stars by profit, % of the base, then no base.
function C.rowOrder(a, b)
  local x, y = a.v, b.v
  if x.rank ~= y.rank then return x.rank < y.rank end
  if x.sort ~= y.sort then
    if x.rank <= 2 then return x.sort > y.sort end
    return x.sort < y.sort
  end
  if a.row.min ~= b.row.min then return a.row.min < b.row.min end
  return a.row.key < b.row.key
end

-- Saturation (docs/V2_SELL_FOCUS_SPEC.md 24): a judged row entry (not left out) whose item + suffix other sellers
-- list 2 or more of: that count (d.seen.n, the row's item search answer, else row.qty, the browse row's total),
-- else nil; a grouped row (itemSuffix 0 on an item with suffixes, d.f.name "?") counts several suffixes: nil. A
-- warning only: C.rowOrder never reads it.
function C.crowd(d)
  local n, k = d.seen and d.seen.n or d.row.qty or 1, d.row.itemKey
  local grouped = d.f and d.f.name == "?" and k and (k.itemSuffix or 0) == 0
  return not d.left and d.v and not grouped and n >= 2 and n or nil
end

-- Binary search then insert after any equals; returns the position.
function C.insertSorted(list, x, less)
  local lo, hi = 1, #list + 1
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    if less(x, list[mid]) then hi = mid else lo = mid + 1 end
  end
  table.insert(list, lo, x)
  return lo
end

-- Selling: the sale price that pays back cost + deposits so far.
function C.breakEven(basis, cut) return math.ceil(basis / (1 - cut)) end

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

-- One Next press: the first that applies. "more" pages the browse Snipe owns; "again" re-runs a replaced search.
function C.nextAction(st, ahOpen, ready, n, now)
  if not ahOpen then return "closed" end
  if n == 0 then return "none" end
  if not ready then return "busy" end
  if st.waiting == "more" and now - (st.sentAt or 0) < 5 then return "wait" end
  if st.owned and st.current and not st.full then return "more" end
  if st.replaced and st.current then return "again" end
  st.i = st.i % n + 1
  return "query", st.i
end

-- Valid slots (numeric InventoryType) per armor subclass, as Blizzard's Mainline armor categories send them.
C.ARMOR_SLOTS = {
  [0] = { 1, 2, 11, 12, 23 },             -- Generic: Head, Neck, Finger, Trinket, Off-hand
  [1] = { 1, 3, 5, 6, 7, 8, 9, 10, 16 },  -- Cloth, with Back
  [2] = { 1, 3, 5, 6, 7, 8, 9, 10 },      -- Leather
  [3] = { 1, 3, 5, 6, 7, 8, 9, 10 },      -- Mail
  [4] = { 1, 3, 5, 6, 7, 8, 9, 10 },      -- Plate
  [6] = {},                               -- Shield: the subclass alone
}

local function addSlot(out, f)
  out[#out + 1] = f
  if f.inv == 5 then out[#out + 1] = { sub = f.sub, inv = 20 } end -- Chest brings Robe
end

-- Armor types x ticked slots as { sub, inv } entries, valid pairs only. A type whose ticked slots are none or all of
-- its valid ones is sent alone. No types: one entry per slot (any type); neither: one empty entry (plain Armor).
function C.armorFilters(types, slots)
  local out = {}
  if #types == 0 then
    for _, i in ipairs(slots) do addSlot(out, { inv = i }) end
    if #out == 0 then out[1] = {} end
    return out
  end
  for _, t in ipairs(types) do
    local valid, picked = C.ARMOR_SLOTS[t] or {}, {}
    for _, i in ipairs(slots) do
      if contains(valid, i) then picked[#picked + 1] = i end
    end
    if #picked == 0 or #picked == #valid then
      out[#out + 1] = { sub = t }
    else
      for _, i in ipairs(picked) do addSlot(out, { sub = t, inv = i }) end
    end
  end
  return out
end

-- Could row facts r have come from recorded query q? Unknown facts pass; only a known required level is compared.
function C.fits(q, r)
  local cl = q.classes or {}
  if #cl > 0 and r.class then
    local ok = false
    for _, f in ipairs(cl) do
      if f.classID == r.class and (not f.subClassID or not r.sub or f.subClassID == r.sub)
        and (not f.inventoryType or not r.inv or f.inventoryType == r.inv) then
        ok = true
        break
      end
    end
    if not ok then return false end
  end
  if r.q and q.qualities and next(q.qualities) and not q.qualities[r.q] then return false end
  if r.req and r.req > 0 then
    if (q.minLevel or 0) > 0 and r.req < q.minLevel then return false end
    if (q.maxLevel or 0) > 0 and r.req > q.maxLevel then return false end
  end
  return true
end

-- item: the L.byItem row for the name (or nil); st: C.stats. Returns true and the reason, or false.
function C.isTrap(item, st)
  if item and item.n >= 2 and item.medianROI and item.medianROI < 0 then
    return true, ("you lost money on %d of %d flips"):format(item.n - (item.wins or 0), item.n)
  end
  if st and st.obs and st.obs >= 5 and st.str < 0.2 then
    return true, ("only %d%% of its listings sold, over %d scans"):format(math.floor(st.str * 100 + 0.5), st.obs)
  end
  return false
end

-- C.stats trend in plain words for Price check's trend line: "up 13%", "down 6%", "flat", or nil without one.
function C.trendText(t)
  if not t then return nil end
  local p = math.floor(math.abs(t) * 100 + 0.5)
  if p == 0 then return "flat" end
  return (t > 0 and "up " or "down ") .. p .. "%"
end

-- Price check (docs/V2_PHASE4_SPEC.md 17.1) ---------------------------------------------------------------------
local function trim(s) return (s:match("^%s*(.-)%s*$")) end

-- Saved names matching want: tier 1 the whole name, 2 its start, 3 a word's start, 4 anywhere; each entry in its first
-- tier only, each tier A-Z then by id. list = { { id, name, low } }. more (optional, the glue's clock): asked after
-- every 500 entries; false stops the pass there (done false). Returns the first limit, the total found and done.
function C.nameMatches(want, list, limit, more)
  want = trim(want or ""):lower()
  if #want < 2 then return {}, 0, true end
  local tiers, total, done = { {}, {}, {}, {} }, 0, true
  for i, e in ipairs(list) do
    local low = e.low
    local t = low == want and 1 or low:find(want, 1, true) == 1 and 2 or (" " .. low):find(" " .. want, 1, true) and 3
      or low:find(want, 1, true) and 4
    if t then
      total = total + 1
      table.insert(tiers[t], e)
    end
    if i % 500 == 0 and i < #list and more and not more() then
      done = false
      break
    end
  end
  local out = {}
  for _, tier in ipairs(tiers) do
    table.sort(tier, function(a, b)
      if a.low ~= b.low then return a.low < b.low end
      return a.id < b.id
    end)
    for _, e in ipairs(tier) do if #out < limit then out[#out + 1] = e end end
  end
  return out, total, done
end

-- The longest suffix name that ends text after a space (any case): base (trimmed), the name as listed; else text, nil.
function C.splitName(text, suffixes)
  local low, best = text:lower(), nil
  for _, s in ipairs(suffixes) do
    local tail = " " .. s:lower()
    if #low > #tail and low:sub(-#tail) == tail and (not best or #s > #best) then best = s end
  end
  local base = best and trim(text:sub(1, #text - #best - 1))
  if not base or base == "" then return text, nil end
  return base, best
end

-- Crowding: now (the other sellers' listings at the snapshot of scanDay) against the mean of the earlier scan days in
-- the 14 before it; usual, ratio, flooded (5+ and over twice the usual) and few (under half a usual of 4+) need 3 days.
function C.crowding(hist, scanDay, now)
  local t = {}
  if not scanDay then return t end
  local sum, days = 0, 0
  for _, p in ipairs(C.decode(hist)) do
    if p.d >= scanDay - 14 and p.d < scanDay then sum, days = sum + p.n, days + 1 end
  end
  t.now, t.days, t.sum = now, days, sum
  if days >= 3 then
    t.usual = sum / days
    t.ratio = now / t.usual
    t.flooded = now >= 5 and now * days > 2 * sum
    t.few = t.usual >= 4 and t.ratio <= 0.5
  end
  return t
end

-- How fast it sells, lower case: "about 2 a day", "about 2 a week", "about 1 every 14 days"; nil without a sale.
function C.paceText(n, days)
  if not n or n <= 0 then return nil end
  local per = n / days
  if per >= 1 then return "about " .. math.floor(per + 0.5) .. " a day" end
  if per * 7 >= 1 then return "about " .. math.floor(per * 7 + 0.5) .. " a week" end
  return "about 1 every " .. math.floor(days / n + 0.5) .. " days"
end

-- How much the middle half spreads: p75 / p25 under 1.3 "A little", under 2 "Some", else "A lot"; nil without both.
function C.moveWord(p25, p75)
  if not (p25 and p75) or p25 <= 0 then return nil end
  local r = p75 / p25
  return r < 1.3 and "A little" or r < 2 and "Some" or "A lot"
end

-- The newest n scan days of hist within keepDays (min > 0), oldest first, each { d, lo = min, hi = max(min, med), n,
-- x0, x1 } on one scale over the drawn bars, W px wide; a bar is at least 2 px. Also the scale's lo and hi.
function C.dayBars(hist, today, keepDays, n, W)
  local pts = {}
  for _, p in ipairs(C.decode(hist)) do
    if p.d > today - keepDays and p.min > 0 then pts[#pts + 1] = p end
  end
  table.sort(pts, function(a, b) return a.d < b.d end)
  local bars, lo, hi = {}, nil, nil
  for i = math.max(1, #pts - n + 1), #pts do
    local p = pts[i]
    local b = { d = p.d, lo = p.min, hi = math.max(p.min, p.med), n = p.n }
    bars[#bars + 1] = b
    lo, hi = math.min(lo or b.lo, b.lo), math.max(hi or b.hi, b.hi)
  end
  local half = math.floor(W / 2)
  for _, b in ipairs(bars) do
    if hi > lo then
      local function x(p) return math.floor((p - lo) / (hi - lo) * W + 0.5) end
      b.x0, b.x1 = x(b.lo), math.max(x(b.hi), x(b.lo) + 2)
      if b.x1 > W then b.x0, b.x1 = W - 2, W end
    else
      b.x0, b.x1 = half - 1, half + 1
    end
  end
  return bars, lo, hi
end

-- The v2 look (docs/V2_PHASE2B_SPEC.md 4.4, 5.3, 6.2, 7.9) -----------------------------------------------

local function commas(n) return (tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) end

-- Money as a sign and { n, unit } parts (n is text: "1,502", "05"); mode "table", "price", "exact" or "signed".
-- The first part is plain, gold with thousands commas; silver and copper after a higher unit are two digits.
function C.money(c, mode)
  local sign = c < 0 and "-" or mode == "signed" and "+" or ""
  c = math.floor(math.abs(c))
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local units -- which of g, s, c to show
  if mode == "exact" then
    units = g > 0 and "gsc" or s > 0 and "sc" or "c"
  elseif mode == "signed" then
    units = g > 0 and "gs" or s > 0 and (k > 0 and "sc" or "s") or k > 0 and "c" or "s"
  else -- table and price
    units = g >= 100 and "g" or g > 0 and ((mode == "price" and k > 0) and "gsc" or "gs") or s > 0 and "sc" or "c"
  end
  local parts, val = {}, { g = g, s = s, c = k }
  for u in units:gmatch(".") do
    local n = val[u]
    parts[#parts + 1] = { #parts > 0 and ("%02d"):format(n) or u == "g" and commas(n) or tostring(n), u }
  end
  return sign, parts
end

function C.moneyText(c, mode)
  local sign, parts = C.money(c, mode)
  local t = {}
  for i, p in ipairs(parts) do t[i] = p[1] .. p[2] end
  return sign .. table.concat(t, " ")
end

-- Size: for each of C.SIZES, whether the panel and its tab bar (620 + 34) fit in room (UIParent units).
C.SIZES = { 1, 1.15, 1.3 }
function C.sizes(room)
  local t = {}
  for i, s in ipairs(C.SIZES) do t[i] = 654 * s <= room end
  return t
end

-- Flow layout: per width its { row, x }, wrapping when the next item would pass maxW; gap only between items.
function C.flow(widths, maxW, gap)
  local out, row, x = {}, 1, 0
  for i, w in ipairs(widths) do
    if x > 0 and x + w > maxW then row, x = row + 1, 0 end
    out[i] = { row = row, x = x }
    x = x + w + gap
  end
  return out
end

-- The price ruler over W px: nil without a fair value, else its money ends, the five verdict zones (1 Very low ..
-- 5 Very high, clipped to the ends, empty ones left out) and the x of fair, the price and the typical bracket.
local SPLITS = { 0.5, 0.8, 1.1, 1.5 }
function C.ruler(price, f, W)
  local v = f and f.v
  if not v then return nil end
  local lo0, hi0 = math.min(price, f.lo or v / 2), math.max(price, v, f.hi or v * 1.5)
  local pad = (hi0 - lo0) * 0.05
  local lo, hi = math.max(0, math.floor((lo0 - pad) / 100) * 100), math.ceil((hi0 + pad) / 100) * 100
  if hi <= lo then hi = lo + 100 end
  local function X(x) return math.floor((x - lo) / (hi - lo) * W + 0.5) end
  local zones = {}
  for b = 1, 5 do
    local x0 = X(b == 1 and lo or math.max(lo, SPLITS[b - 1] * v))
    local x1 = X(b == 5 and hi or math.min(hi, SPLITS[b] * v))
    if x1 > x0 then zones[#zones + 1] = { x0, x1, b } end
  end
  local r = { lo = lo, hi = hi, zones = zones, fair = X(v), price = X(price) }
  if f.p25 and f.p75 then r.t1, r.t2 = X(f.p25), X(f.p75) end
  return r
end

-- Saved searches in words (docs/V2_PHASE2B_SPEC.md 7.3, 8.2, 8.6) -------------------------------------
C.SLOT_ORDER = { 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12, 23 } -- InventoryType, in the editor's order
C.SLOT_NAMES = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [16] = "Back", [5] = "Chest", [9] = "Wrist", [10] = "Hands",
  [6] = "Waist", [7] = "Legs", [8] = "Feet", [11] = "Finger", [12] = "Trinket", [23] = "Off-hand" }
C.TYPE_ORDER = { 1, 2, 3, 4, 6, 0 } -- armor subclasses: Cloth, Leather, Mail, Plate, Shields, Jewelry & other (Generic)
C.TYPE_NAMES = { [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate", [6] = "Shields", [0] = "Jewelry & other" }
C.CLASS_NAMES = { [2] = "Weapons", [9] = "Recipes", [15] = "Other items" } -- the plain classes with an editor chip
local QNAMES = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic" }

-- The slots the chosen armor types can have: the union of ARMOR_SLOTS, in SLOT_ORDER.
function C.editorSlots(types)
  local out = {}
  for _, i in ipairs(C.SLOT_ORDER) do
    for _, t in ipairs(types) do
      if contains(C.ARMOR_SLOTS[t] or {}, i) then out[#out + 1] = i break end
    end
  end
  return out
end

-- A search's classes as the editor's chips read them: armor (the plain 4 is there), its types (none: all six),
-- the slots it picked, the other plain classes, and every other entry (kept as it is: s.extra).
-- Type and slot entries count only beside the plain 4, as QF.searchQuery sends them.
function C.searchParts(s)
  local p, sub, inv, armor = { types = {}, slots = {}, classes = {}, extra = {} }, {}, {}, false
  for _, c in ipairs(s.classes or {}) do if c == 4 then armor = true end end
  for _, c in ipairs(s.classes or {}) do
    if c == 4 then
      p.armor = true
    elseif type(c) == "number" and C.CLASS_NAMES[c] then
      p.classes[#p.classes + 1] = c
    elseif armor and type(c) == "table" and c.class == 4 and c.sub and not c.inv and C.TYPE_NAMES[c.sub] then
      sub[c.sub] = true
    elseif armor and type(c) == "table" and c.class == 4 and c.inv and not c.sub and C.SLOT_NAMES[c.inv] then
      inv[c.inv] = true
    else
      p.extra[#p.extra + 1] = c
    end
  end
  for _, t in ipairs(C.TYPE_ORDER) do if sub[t] then p.types[#p.types + 1] = t end end
  if p.armor and #p.types == 0 then p.types = { unpack(C.TYPE_ORDER) } end -- the plain 4 alone: all armor
  p.valid = C.editorSlots(p.types)
  for _, i in ipairs(p.valid) do if inv[i] then p.slots[#p.slots + 1] = i end end
  p.dropped = {} -- slots none of the types can have (an old search's; Save removes them)
  for _, i in ipairs(C.SLOT_ORDER) do if inv[i] and not contains(p.valid, i) then p.dropped[#p.dropped + 1] = i end end
  return p
end

local function andList(list, word)
  if #list <= 1 then return list[1] or "" end
  return table.concat(list, ", ", 1, #list - 1) .. " " .. (word or "and") .. " " .. list[#list]
end
C.andList = andList

local function names(list, map)
  local t = {}
  for i, x in ipairs(list) do t[i] = map[x] end
  return t
end

-- What a search asks for: "Plate armor" plus its slots (", all 8 slots" / ": Legs, Chest" / ", 3 slots"; long:
-- " (all 8 slots)" / " (Legs and Chest)"), then the other classes; "Any item" without classes. s.noSlot (the
-- editor's working copy only): All slots is off and none is picked yet.
local function whatOf(s, long)
  local p, parts = C.searchParts(s), {}
  if p.armor then
    local t = #p.types == 6 and (long and "all armor" or "All armor") or (andList(names(p.types, C.TYPE_NAMES)) .. " armor")
    local n = #p.valid
    if n > 0 then
      local picked = (#p.slots == 0 or #p.slots == n) and not s.noSlot
      if s.noSlot then
        t = t .. (long and " (no slot picked yet)" or ", no slot picked yet")
      elseif picked then
        t = t .. (long and (" (all " .. n .. " slots)") or (", all " .. n .. " slots"))
      elseif long then
        t = t .. " (" .. (#p.slots <= 3 and andList(names(p.slots, C.SLOT_NAMES)) or (#p.slots .. " slots")) .. ")"
      else
        t = t .. (#p.slots <= 2 and (": " .. table.concat(names(p.slots, C.SLOT_NAMES), ", ")) or (", " .. #p.slots .. " slots"))
      end
    end
    parts[1] = t
  end
  for _, c in ipairs(p.classes) do parts[#parts + 1] = long and C.CLASS_NAMES[c]:lower() or C.CLASS_NAMES[c] end
  local t = #parts == 0 and #p.extra == 0 and (long and "any item" or "Any item") or andList(parts)
  if #p.extra > 0 then t = (t ~= "" and (t .. " and ") or "") .. #p.extra .. " more filter" .. (#p.extra == 1 and "" or "s") end
  return t
end

local function qualityRun(s) -- sorted qualities, and whether they are a run of 2+ that ends at Epic
  local q = {}
  for i, x in ipairs(s.qualities or {}) do q[i] = x end
  table.sort(q)
  local run = #q >= 2 and q[#q] == 4
  for i = 2, #q do run = run and q[i] == q[i - 1] + 1 end
  return q, run
end

-- A rule's money in short words: whole gold as "1g", else the table text ("1g 50s").
local function goldText(c) return c % 10000 == 0 and (commas(c / 10000) .. "g") or C.moneyText(c, "table") end
C.goldText = goldText
local function pctText(x) return math.floor(x * 100 + 0.5) .. "%" end

-- Snipe's one-line summary (7.3).
function C.searchSummary(s)
  local p = { whatOf(s) }
  local lo, hi = s.minLevel or 0, s.maxLevel or 0
  if lo > 0 or hi > 0 then p[#p + 1] = "Req. " .. (hi > 0 and ((lo > 0 and lo or 1) .. "-" .. hi) or (lo .. "+")) end
  local q, run = qualityRun(s)
  if #q > 0 then p[#p + 1] = run and (QNAMES[q[1]] .. "+") or table.concat(names(q, QNAMES), ", ") end
  local n = #(s.suffixes or {})
  if n > 0 then p[#p + 1] = n == 1 and s.suffixes[1] or (n .. " suffixes") end
  p[#p + 1] = "Deal: " .. ((s.maxPct or 0) > 0 and ("at most " .. pctText(s.maxPct) .. " of resale") or "under resale") .. ", "
    .. ((s.minProfit or 0) > 0 and (goldText(s.minProfit) .. "+ profit") or "any profit") .. (s.minEv == "Solid" and ", Solid only" or "")
  return table.concat(p, " · ")
end

local EV_WORDS = { Some = "Some evidence or better", Solid = "Solid evidence" } -- a saved Thin reads as Some

-- The editor's read-back sentence (8.6).
function C.readBack(s)
  local lo, hi = s.minLevel or 0, s.maxLevel or 0
  local q, run = qualityRun(s)
  local qt = #q == 0 and "any quality" or run and (QNAMES[q[1]] .. " or better") or andList(names(q, QNAMES), "or")
  local sfx = s.suffixes or {}
  return "This search asks the Auction House for " .. whatOf(s, true) .. ", required level " .. (lo > 0 and lo or 1) .. "-"
    .. (hi > 0 and hi or 60) .. ", " .. qt .. ((s.text or "") ~= "" and (', with "' .. s.text .. '" in the name') or "")
    .. (s.uncollected and ", appearances you haven't collected only" or "") .. ". QuickFlips then keeps "
    .. (#sfx == 0 and "every suffix" or #sfx > 4 and ("items ending in any of your " .. #sfx .. " suffixes")
      or ("items ending in " .. andList(sfx, "or"))) .. ", and stars those priced "
    .. ((s.maxPct or 0) > 0 and ("at most " .. pctText(s.maxPct) .. " of resale") or "under resale") .. " with "
    .. ((s.minProfit or 0) > 0 and ("at least " .. goldText(s.minProfit) .. " profit") or "any profit") .. " and "
    .. (EV_WORDS[s.minEv] or EV_WORDS.Some) .. "."
end

-- Sell pricing (docs/V2_PHASE3_SPEC.md 6) ---------------------------------------------------------------
-- Money in copper. L = the similar listings { p, same, base, n } (5): same suffix, the row's own base item, how many.

-- The markup over sold flips with an ask and a fair value: their median ask / fair (2 decimals) from 10 such flips;
-- 1.25 and default = true below that.
function C.sellMarkup(flips)
  local r = {}
  for _, f in ipairs(flips or {}) do
    if (f.ask or 0) > 0 and (f.fair or 0) > 0 then r[#r + 1] = f.ask / f.fair end
  end
  local n = #r
  if n < 10 then return 1.25, n, true end
  table.sort(r)
  local m = n % 2 == 1 and r[(n + 1) / 2] or (r[n / 2] + r[n / 2 + 1]) / 2
  return math.floor(m * 100 + 0.5) / 100, n, false
end

-- Your last sale of this item + suffix (key) sold in the last 14 days: the newest one's unit ask, and how many.
function C.lastSale(flips, key, now)
  local ask, at, n = nil, nil, 0
  for _, f in ipairs(flips or {}) do
    if key and f.key == key and f.ask and f.sellT and f.sellT >= now - 14 * 86400 then
      n = n + 1
      if not at or f.sellT > at then ask, at = f.ask, f.sellT end
    end
  end
  return ask, n
end

-- Your usual: the last sale, else markup x fair floored to the silver (+1e-6: 10000 * 1.13 is 11299.999...), else nil.
function C.sellUsual(last, fair, m)
  if last then return last, "last" end
  if fair then return C.floorSilver(math.floor(fair * m + 1e-6)), "markup" end
end

-- A price raised to the floor, and up to whole silver where the AH takes no copper.
local function floored(r, p)
  p = math.max(p, r.floor)
  return r.copperOK and p or math.ceil(p / 100) * 100
end

-- o = { fair, L, last, markup, basis, vendor, cut, copperOK }; 80%, 50% and 125% of fair compared in whole numbers. The
-- 80% guard is for similar items only: r.exact / r.exactN (this exact item's cheapest and count) win over every branch;
-- a lone one (count 1) only up to 1.25 x fair (decision D1: above that r.over is it and the price is as without it).
-- Quick is never above Suggested.
function C.sellPrice(o)
  local fair, L = o.fair, o.L or {}
  local r = { fair = fair, copperOK = o.copperOK, cheap = 0, counted = #L }
  r.usual, r.usualWhy = C.sellUsual(o.last, fair, o.markup)
  r.floor = math.max(o.basis and C.breakEven(o.basis, o.cut or 0.05) or 0, (o.vendor or 0) + 1)
  local t
  if fair then
    local S, near = {}, nil
    r.cheapUnder = math.floor(fair / 2)
    for _, e in ipairs(L) do
      if e.p * 5 >= fair * 4 and (not near or e.p < near) then near = e.p end
      if e.p * 2 >= fair then S[#S + 1] = e.p else r.cheap = r.cheap + 1 end
    end
    r.quick, r.counted, t = near and math.min(near - 100, fair) or fair, #S, r.usual
    if #S >= 3 then
      r.cap = C.quantile(S, 0.75)
      t = math.min(r.usual, math.max(fair, r.cap - 100))
      r.capped = t < r.usual
      r.fairFloor = r.capped and r.cap - 100 < fair
    end
    for _, e in ipairs(L) do
      if e.same and e.p * 5 >= fair * 4 and e.p <= t and (not r.rival or e.p < r.rival) then r.rival = e.p end
    end
    if r.rival then t = r.rival - 100 end
  elseif #L >= 3 then
    local Lp = {}
    for i, e in ipairs(L) do Lp[i] = e.p end
    t, r.step = C.quantile(Lp, 0.75) - 100, 1
  else
    for _, e in ipairs(L) do
      if e.base and (not r.cheapest or e.p < r.cheapest) then r.cheapest = e.p end
    end
    if r.cheapest then t, r.step = r.cheapest - 100, 2 else t, r.step = r.floor, 3 end
  end
  -- ledger 214: this exact item + suffix listed (base and same, n each) sets Suggested 1s under its cheapest, whatever
  -- its ratio to fair; a lone listing only up to 1.25 x fair (D1)
  local x, xn
  for _, e in ipairs(L) do
    if e.base and e.same then
      xn = (xn or 0) + (e.n or 1)
      if not x or e.p < x then x = e.p end
    end
  end
  if x and fair and xn == 1 and x * 4 > fair * 5 then
    r.over = x
  elseif x then
    r.exact, r.exactN, t, r.step, r.rival = x, xn, x - 100, nil, nil
  end
  if r.quick and t < r.quick then r.quick, r.quickCap = t, true end
  r.target, r.held = t, t < r.floor
  r.price = floored(r, t)
  return r
end

-- The ruler points { name, price }, each floored like the price; Quick and Fair need a fair value, Your usual a source.
local POINTS = { "quick", "fair", "suggested", "usual" }
function C.sellChoices(r)
  local out = {}
  for _, name in ipairs(POINTS) do
    local p = name == "suggested" and r.target or r[name]
    if p then out[#out + 1] = { name, floored(r, p) } end
  end
  return out
end

-- Rank among every similar listing, yours included and before equal prices: k of n, and the cheapest (nil if none).
function C.sellRank(L, price)
  local k, from = 1, nil
  for _, e in ipairs(L) do
    if e.p < price then k = k + 1 end
    from = math.min(from or e.p, e.p)
  end
  return k, #L + 1, from
end

-- Sell focus: which listings are yours, and the nearby listings (docs/V2_SELL_FOCUS_SPEC.md 7) -----------------

-- Your posts up at a scan (Ledger's L.upAt) by itemID: prices = their asks (C.ownLayer's mine), at["<part>:<price>"]
-- = how many; part = the key's suffix part ("0": none), as the snapshot names its groups.
function C.yoursAt(posts)
  local out = {}
  for _, p in ipairs(posts) do
    local id = C.itemIDFromKey(p.key)
    if id then
      local m, k = out[id] or { prices = {}, at = {} }, (p.key:match("^%d+:(.+)$") or "0") .. ":" .. p.ask
      out[id] = m
      m.prices[#m.prices + 1] = p.ask
      m.at[k] = (m.at[k] or 0) + 1
    end
  end
  return out
end

-- Sets e.mine on the listings { p, id, part } that are yours (C.yoursAt): same item, suffix part and unit price; one
-- post marks one listing at most, the first in list order.
function C.markYours(list, mine)
  local used = {}
  for _, e in ipairs(list) do
    local m, k = mine[e.id], e.part .. ":" .. e.p
    local u = e.id .. ":" .. k
    if m and (used[u] or 0) < (m.at[k] or 0) then
      used[u] = (used[u] or 0) + 1
      e.mine = true
    end
  end
  return list
end

-- One group's listing lines: by price, suffix part, band, yours last; neighbours equal in all four merge (n summed).
local function listingLines(list)
  table.sort(list, function(a, b)
    if a.p ~= b.p then return a.p < b.p end
    if a.part ~= b.part then return (a.part or "") < (b.part or "") end
    local x, y = tostring(a.band), tostring(b.band)
    if x ~= y then return x < y end
    return not a.mine and b.mine == true
  end)
  local lines, last = {}, nil
  for _, e in ipairs(list) do
    local mine = e.mine == true
    if last and last.p == e.p and last.part == e.part and last.band == e.band and last.mine == mine then
      last.n = last.n + (e.n or 1)
    else
      last = { kind = "listing", p = e.p, n = e.n or 1, id = e.id, part = e.part, sfx = e.sfx, band = e.band,
        mine = mine, from = e.from }
      lines[#lines + 1] = last
    end
  end
  return lines
end

-- A group's counts: n listings (n summed), others = not yours, cheapest of those, lo / hi of all, k cheaper than price
-- (a listing counts its n; a browse row, from = true, only its cheapest: 1, and kx = its n - 1 maybe cheaper) and km
-- of them yours, cheaper = not yours under price.
local function tally(list, price)
  local t, notMine = { n = 0, others = 0, k = 0, km = 0, kx = 0 }, {}
  for _, e in ipairs(list) do
    local c = e.n or 1
    t.n, t.lo, t.hi = t.n + c, math.min(t.lo or e.p, e.p), math.max(t.hi or e.p, e.p)
    if e.p < price then
      local w = e.from and 1 or c
      t.k, t.kx = t.k + w, t.kx + c - w
      if e.mine then t.km = t.km + w end
    end
    if not e.mine then
      t.others, t.cheapest = t.others + c, math.min(t.cheapest or e.p, e.p)
      notMine[#notMine + 1] = e
    end
  end
  t.cheaper = C.sellRank(notMine, price) - 1
  return t
end

-- The lines with the marker before the first one at or above price, else after them all.
local function withMarker(lines, marker, price)
  local out, put = {}, false
  for _, l in ipairs(lines) do
    if not put and l.p >= price then out[#out + 1], put = marker, true end
    out[#out + 1] = l
  end
  if not put then out[#out + 1] = marker end
  return out
end

-- o = { id, part ("0": none), sfx, lvl, ilvl (lvl is an item level), price, posted, simX, range, own, sim, live,
-- showAll, money }: own = this base item's entries (every suffix), sim = the other items' snapshot entries within
-- range, live = browse entries of other items or nil; an entry is { p, n, id, part, sfx, band (0-3, or words), lvl,
-- mine, from (a browse row: p is its cheapest of n) }. money(c, mode) formats the summaries (default C.moneyText).
-- Only your suffix is shown (ledger 207): group 1 is this item's listings with it, group 3 the similar items that have
-- one, each counted over those listings alone.
-- Out: g1, g3 (their counts, words and lines) and total. Pure reads: it sends nothing and sets no price (decision 1 A).
function C.sellNearby(o)
  local price, part, money = o.price, o.part or "0", o.money or C.moneyText
  local own1 = {}
  for _, e in ipairs(o.own or {}) do
    if e.part == part then own1[#own1 + 1] = e end
  end
  local function marker(t)
    local s = t.k == 0 and "cheapest here" or (t.k .. (t.kx > 0 and ("-" .. (t.k + t.kx)) or "") .. " cheaper above"
      .. (t.km == 0 and "" or (t.k == 1 and ", yours" or (", " .. t.km .. " of them yours"))))
    return { kind = "marker", k = t.k, km = t.km, kx = t.kx, p = price,
      text = (o.posted and "Posted at · " or "Your price · ") .. s }
  end

  -- group 1: this item with your suffix, at most 4 lines
  local t1 = tally(own1, price)
  local g1 = { n = t1.n, others = t1.others, cheapest = t1.cheapest, onlyYours = t1.n > 0 and t1.others == 0 }
  g1.gold = t1.others == 0
  g1.count = t1.n == 0 and "none listed" or (t1.n .. " listed" .. (g1.onlyYours and " · only yours" or ""))
  g1.summary = t1.others > 0
    and ((t1.n > t1.others and "cheapest not yours " or "cheapest ") .. money(t1.cheapest, "exact"))
    or g1.onlyYours and "no other seller to undercut" or ""
  if t1.n == 0 then
    g1.lines = { { kind = "none", text = part == "0" and "None of this item is listed: yours would be the only one."
      or ("None listed with " .. (o.sfx and ('"' .. o.sfx .. '"') or "your suffix")
        .. ": yours would be the only one.") } }
  else
    local lines, more = listingLines(own1), nil
    if #lines > 3 and not o.showAll then
      local m, lo, hi = 0, lines[3].p, lines[#lines].p
      for i = 3, #lines do m = m + lines[i].n end
      more = { kind = "more", m = m, lo = lo, hi = hi, text = "+" .. m .. " more, " .. money(lo, "exact")
        .. (hi > lo and (" to " .. money(hi, "exact")) or "") .. " · show all" }
      lines = { lines[1], lines[2] }
    end
    g1.lines = withMarker(lines, marker(t1), price)
    if more then g1.lines[#g1.lines + 1] = more end
  end

  -- group 3: one row per similar item with a listing of your suffix (by part, or by name as P3 5.2; no suffix:
  -- the listings without one), its numbers over those listings only; closest level first, then cheapest. An item
  -- the browse returned is the browse's: with no row of your suffix there, it is not listed now.
  local function same(e) return e.part == part or (o.sfx ~= nil and e.sfx == o.sfx) end
  local function collect(list)
    local by, seen = {}, {}
    for _, e in ipairs(list or {}) do
      if e.id ~= o.id then
        seen[e.id] = true
        if same(e) then
          local b = by[e.id] or {}
          by[e.id] = b
          b[#b + 1] = e
        end
      end
    end
    return by, seen
  end
  local snap, rows = collect(o.sim), {}
  local live, inLive = collect(o.live)
  local function add(id, list, med)
    local r, notMine = { kind = "similar", id = id, n = 0, kx = 0, med = med, ps = {}, live = list == live[id] or nil }, {}
    for _, e in ipairs(list) do
      local c = e.n or 1
      r.n, r.lo, r.lvl = r.n + c, math.min(r.lo or e.p, e.p), r.lvl or e.lvl
      r.ps[#r.ps + 1] = e.p
      if e.mine then r.mine, r.nm = true, (r.nm or 0) + 1 else notMine[#notMine + 1] = e end -- nm: how many yours
      if not e.mine and e.from and e.p < price then r.kx = r.kx + c - 1 end -- a browse row's others: maybe cheaper
    end
    table.sort(r.ps)
    r.cheaper = C.sellRank(notMine, price) - 1
    r.dl = r.lvl and o.lvl and r.lvl - o.lvl
    r.d = r.dl and math.abs(r.dl) or math.huge
    r.counted = r.d <= o.simX
    rows[#rows + 1] = r
  end
  for id, list in pairs(snap) do
    local ps = {}
    for i, e in ipairs(list) do ps[i] = e.p end
    if not inLive[id] then add(id, list, C.median(ps)) elseif live[id] then add(id, live[id], C.median(ps)) end
  end
  for id, list in pairs(live) do
    if not snap[id] then add(id, list, nil) end
  end
  table.sort(rows, function(a, b)
    if a.d ~= b.d then return a.d < b.d end
    if a.lo ~= b.lo then return a.lo < b.lo end
    return a.id < b.id
  end)
  local g3 = { items = #rows, listings = 0, cheaper = 0, kx = 0, lines = {} }
  for _, r in ipairs(rows) do g3.listings, g3.cheaper, g3.kx = g3.listings + r.n, g3.cheaper + r.cheaper, g3.kx + r.kx end
  g3.nc = g3.cheaper .. (g3.kx > 0 and ("-" .. (g3.cheaper + g3.kx)) or "") -- "1-3": browse rows show their cheapest only
  g3.title = #rows == 0 and "none listed" or ((#rows == 1 and "1 item" or (#rows .. " items")) .. " · " .. g3.nc .. " cheaper")
  local lv, x = o.ilvl and "ilvl " or "req. ", o.range or 0
  if #rows == 0 then
    g3.none = (part == "0" and "No similar item without a suffix" or ("Nothing with "
      .. (o.sfx and ('"' .. o.sfx .. '"') or "your suffix"))) .. " is listed within +-" .. x .. " levels."
  end
  -- the +-3 divider: before the first row not counted, else after the last; only when the range is wider
  local div = o.lvl and x > o.simX and #rows > 0 and { kind = "divider", text = "Above the line: "
    .. lv .. (o.lvl - o.simX) .. "-" .. (o.lvl + o.simX)
    .. ", counted in fair value and the suggestion. Below: shown only." }
  local function put(l) g3.lines[#g3.lines + 1] = l end
  for _, r in ipairs(rows) do
    if div and not g3.div and not r.counted then put(div); g3.div = #g3.lines end
    put(r)
  end
  if div and not g3.div then put(div); g3.div = #g3.lines end
  return { g1 = g1, g3 = g3, total = g1.n + g3.listings }
end

-- Explore (docs/V3_EXPLORE_SPEC.md) ----------------------------------------------------------------------
-- Would saved search s return listing it = { class, sub, inv, q, req, ilvl, sfx, name }? q: the search as Snipe sends
-- it ({ classes = itemClassFilters, qualities = set, minLevel, maxLevel }). true, or false and the failing step: type,
-- quality, level (as sent), name (Name has, plain and case-blind; an unknown name passes), ilvl, suffix (Snipe's own).
-- Uncollected only and the deal rule are not part of finding.
function C.searchFinds(s, q, it)
  if not C.fits({ classes = q.classes }, it) then return false, "type" end
  if not C.fits({ qualities = q.qualities }, it) then return false, "quality" end
  if not C.fits({ minLevel = q.minLevel, maxLevel = q.maxLevel }, it) then return false, "level" end
  local t = s.text or ""
  if t ~= "" and it.name and not it.name:lower():find(t:lower(), 1, true) then return false, "name" end
  local lv, lo, hi = it.ilvl, s.ilvlMin or 0, s.ilvlMax or 0
  if lv and ((lo > 0 and lv < lo) or (hi > 0 and lv > hi)) then return false, "ilvl" end
  local list = s.suffixes or {}
  if #list > 0 and not (it.sfx and contains(list, it.sfx)) then return false, "suffix" end
  return true
end


-- Resale value (rule R, 4.4): what a copy bought now relists and sells for. t = { fair, sale, ns, salesFrom, next,
-- better, sim } in copper (fair: whole silver). min(fair, median sale, next copy - 1s); with no solid sales (3 or more
-- of this item + suffix) the cheapest same-or-better suffix and the same suffix on similar items, each - 1s, cap it
-- too. Whole silver and the term that set it (a tie keeps the earlier term), or nil (none, or under 1s).
function C.resale(t)
  if not (t and t.fair) then return nil end
  local r, term = t.fair, "fair"
  local function cap(v, name) if v and v < r then r, term = v, name end end
  cap(t.sale, "sales"); cap(t.next and t.next - 100, "next")
  if not (t.sale and t.salesFrom == "item" and t.ns >= 3) then
    cap(t.better and t.better - 100, "better"); cap(t.sim and t.sim - 100, "sim")
  end
  r = C.floorSilver(math.floor(r))
  if r <= 0 then return nil end
  return r, term
end

-- A suffix's class in its pool (5.3): by its sale ratio with 5 or more sales, else by its ask factor with 20 or more
-- samples, else unknown.
function C.sfxClass(ns, sr, factor, nf)
  if ns >= 5 and sr then return sr >= 0.8 and "good" or sr < 0.4 and "horrible" or "mid" end
  if factor and nf >= 20 then return factor >= 1.1 and "good" or factor < 0.75 and "horrible" or "mid" end
  return "unknown"
end

-- Same or better (5.5): by class in the type's pool, good >= mid >= horrible (unknown and none rank nothing). Never by
-- the ask factor alone: it is compressed, so a suffix with its type's top factor would never meet a better one, while
-- the class follows the sale ratio wherever 5 sales exist.
C.SFX_RANK = { good = 2, mid = 1, horrible = 0 }
function C.sameOrBetter(myCls, theirCls)
  local a, b = C.SFX_RANK[myCls], C.SFX_RANK[theirCls]
  return a ~= nil and b ~= nil and b >= a
end

-- Suffix pools (5.1): armor by its subclass, weapons by role; other weapons (fishing poles, misc) have none.
C.WEAPON_ROLE = { [0] = "1H", [4] = "1H", [7] = "1H", [13] = "1H", [15] = "1H", [1] = "2H", [5] = "2H", [6] = "2H", [8] = "2H",
  [10] = "staff", [2] = "ranged", [3] = "ranged", [16] = "ranged", [18] = "ranged", [19] = "wand" }
function C.sfxPool(class, sub)
  if class == 4 and sub then return "4." .. sub end
  if class == 2 and C.WEAPON_ROLE[sub] then return "W." .. C.WEAPON_ROLE[sub] end
end

-- Flooding (6.2): n listings now of tot; prior = { { n, tot } } for the 7 days before that have a point. ratio = the
-- share now over the median share then (4 days at least); flooded at 1.5x and 10+ listings; thin then and thin now
-- (usual under 5 and under 10 now): no judgement. Returns ratio, flooded, usual.
function C.supply(n, tot, prior)
  if not n or not tot or tot <= 0 or #prior < 4 then return nil, false end
  local shares, raw = {}, {}
  for i, p in ipairs(prior) do shares[i], raw[i] = p.n / p.tot, p.n end
  local usual = C.medianRaw(raw)
  if usual < 5 and n < 10 then return nil, false, usual end
  local base = C.medianRaw(shares)
  if base <= 0 then return nil, false, usual end
  local ratio = (n / tot) / base
  return ratio, ratio >= 1.5 and n >= 10, usual
end

-- A search idea's 10-level band (10.1): 1-9, 10-19 .. 40-49, 50-60; nil without a required level.
function C.reqBand10(req)
  if not req or req <= 0 then return nil end
  if req < 10 then return 1, 9 end
  if req >= 50 then return 50, 60 end
  local lo = req - req % 10
  return lo, lo + 9
end

-- A search idea's score (10.3): deals per day x typical profit (gold) x min(2, sell-through / market) x (1 - flooded
-- share). b = { U (steals now), flips, profits, L (listings), S (seen sales), flL (listings on flooded items) }.
-- Returns score and its parts; it only ranks the ideas that pass C.ideaBars.
function C.ideaScore(b, mST, days)
  local profit = C.medianRaw(b.profits) or 0
  local st = b.L > 0 and b.S / b.L or 0
  local flood = b.L > 0 and b.flL / b.L or 0
  local w = mST > 0 and math.min(2, st / mST) or 0
  local score = (b.U + b.flips / days) * profit / 10000 * w * (1 - flood)
  return score, { profit = profit, st = st, flood = flood }
end

-- A group's supply trend (12.2) from its shares sh[day]: ratio = sh[d] over the median of 4+ prior days (d-7..d-1);
-- growth = the mean of d-2..d minus the mean of d-7..d-4, each over that median.
function C.groupTrend(sh, d)
  local prior = {}
  for k = d - 7, d - 1 do if sh[k] then prior[#prior + 1] = sh[k] end end
  if #prior < 4 or not sh[d] then return nil end
  local u = C.medianRaw(prior)
  if u <= 0 then return nil end
  local function mean(a, b)
    local s, n = 0, 0
    for k = a, b do if sh[k] then s, n = s + sh[k] / u, n + 1 end end
    return n > 0 and s / n or nil
  end
  local late, early = mean(d - 2, d), mean(d - 7, d - 4)
  return sh[d] / u, late and early and late - early or nil
end

-- A crowded key: 5+ copies (yours too), and for a Rare or Epic also more than twice its sales of 7 days.
function C.crowdedKey(q, copies, s7)
  return copies >= C.IDEA.crowdN and ((q or 0) < 3 or copies > C.IDEA.crowdX * s7)
end

-- The days of seen sales an idea needs, from the days the market held any (12.3).
function C.needDays(held) return math.max(C.IDEA.minDays, math.floor(C.IDEA.dayFrac * held + 0.5)) end

-- A group's bars (12.3): ok, and the failing bars in order. b = { S, skeys, sdays = { [day] = true }, L, deals =
-- { { d, profit } }, flL, crowdL, ratio0, ratio1, growth0, growth1, floorMed }; mST = the market's sales per listing.
function C.ideaBars(b, mST, needDays)
  local I, fails, nd, days, dd, ps = C.IDEA, {}, 0, {}, 0, {}
  local function f(name, yes) if yes then fails[#fails + 1] = name end end
  for _ in pairs(b.sdays) do nd = nd + 1 end
  for i, d in ipairs(b.deals) do
    ps[i] = d.profit
    if not days[d.d] then days[d.d], dd = true, dd + 1 end
  end
  f("sales", b.S < I.S or b.skeys < I.keys or nd < needDays)
  f("sellthrough", b.L == 0 or mST <= 0 or (b.S / b.L) / mST < I.st)
  f("deals", #ps < I.deals or dd < I.dealDays or C.medianRaw(ps) < I.dealProfit)
  f("flooded", b.L > 0 and b.flL / b.L >= I.flood)
  f("supply", over(b.ratio0, I.supply) or over(b.ratio1, I.supply))
  f("growing", over(b.growth0, I.growth) or over(b.growth1, I.growth))
  f("sliding", (b.floorMed or 1) < I.floor)
  f("listed", b.L > 0 and b.crowdL / b.L >= I.crowd)
  return #fails == 0, fails
end
