local C = ns.Core

local function pt(d, min, med, n, s, e, l, nw)
  return { d = d, min = min, med = med, n = n, s = s, early = e or 0, late = l or 0, new = nw or 0 }
end

T("floorSilver / day", function()
  eq(C.floorSilver(12399), 12300)
  eq(C.floorSilver(12300), 12300)
  eq(C.floorSilver(99), 0)
  eq(C.day(86399), 0)
  eq(C.day(86400), 1)
  eq(C.day(1700000000), math.floor(1700000000 / 86400))
end)

T("keyFromLink examples", function()
  eq(C.keyFromLink("item:10259::::::::14:1485::1:1:12753"), "10259:b12753")
  eq(C.keyFromLink("item:15420:0:0:0:0:0:1017:12345:30:0:0:0:0"), "15420:s1017")
  eq(C.keyFromLink("|cff0070dd|Hitem:10259::::::::14:1485::1:1:12753|h[Thing]|h|r"), "10259:b12753")
  eq(C.keyFromLink("item:19019"), "19019")
  eq(C.keyFromLink("item:19019:0:0:0:0:0:0:0:60:0:0:0:0"), "19019")
end)

T("keyFromLink invariance and bonus sorting", function()
  local a = C.keyFromLink("item:15420:0:0:0:0:0:1017:111:30:0:0:0:0")
  local b = C.keyFromLink("item:15420:5:6:7:8:9:1017:999:70:12:34:56:0")
  eq(a, b)
  eq(C.keyFromLink("item:100::::::::1:2::3:3:9000:12:500"), "100:b12.500.9000")
  eq(C.keyFromLink("item:100:::::::5:1:2:3:0:2:20:10:777:888"), "100:b10.20")
  eq(C.keyFromLink("item:100::::::-55:1:::::0"), "100:s-55")
  -- numeric, not string, order: "10" < "9" as strings
  eq(C.keyFromLink("item:100::::::::::::2:10:9"), "100:b9.10")
end)

T("keyFromLink pets and junk", function()
  eq(C.keyFromLink("|cff0070dd|Hbattlepet:1234:25:3:1200:300:300:0000000000000000|h[Pet]|h|r"), "p:1234")
  eq(C.keyFromLink("battlepet:42:1:1"), "p:42")
  eq(C.keyFromLink(nil), nil)
  eq(C.keyFromLink(""), nil)
  eq(C.keyFromLink("hello"), nil)
  eq(C.keyFromLink("item:"), nil)
  eq(C.keyFromLink("item:abc"), nil)
  eq(C.keyFromLink(42), nil)
end)

T("itemIDFromKey / itemKeyString", function()
  eq(C.itemIDFromKey("10259:b12753"), 10259)
  eq(C.itemIDFromKey("15420:s1017"), 15420)
  eq(C.itemIDFromKey("777"), 777)
  eq(C.itemIDFromKey("p:1234"), nil)
  eq(C.itemKeyString({ itemID = 5, itemLevel = 10, itemSuffix = 3, battlePetSpeciesID = 0 }), "5:10:3:0")
  eq(C.itemKeyString({ itemID = 5 }), "5:0:0:0")
  eq(C.itemKeyString({ battlePetSpeciesID = 9 }), "0:0:0:9")
end)

T("suffixOf: base subtraction, a variant's last 'of' tail, nil for plain names", function()
  eq(C.suffixOf("Emerald Gauntlets of the Defender", "Emerald Gauntlets"), "of the Defender")
  eq(C.suffixOf("Robe of Power of the Knight", "Robe of Power"), "of the Knight")
  eq(C.suffixOf("Robe of Power", "Robe of Power"), nil)
  eq(C.suffixOf("Robe of Power of the Knight", nil, true), "of the Knight")
  eq(C.suffixOf("Robe of Power", nil, false), nil)
  eq(C.suffixOf("Robe of Power", nil), nil, "no base, not a variant")
  eq(C.suffixOf("Bloodforged Chestpiece of the Defender", "Robe of Power", true), "of the Defender", "other base: the variant tail")
  eq(C.suffixOf("Blade-Edge Sword of the Bear", "Blade-Edge Sword"), "of the Bear", "base is plain text: '-' is no pattern item")
  eq(C.suffixOf("Pants (x) of the Owl", "Pants (x)"), "of the Owl", "nor are '(' and ')'")
  eq(C.suffixOf("Robe of Powerful", "Robe of Power"), nil, "the base must end at a space")
  eq(C.suffixOf("Old Robe of Power of the Knight", "Robe of Power"), nil, "the base must start the name")
  eq(C.suffixOf("X ", "X"), nil, "an empty tail is no suffix")
end)

T("decode / encode round trip", function()
  eq(#C.decode(""), 0)
  eq(#C.decode(nil), 0)
  eq(C.encode({}), "")
  local x = "10:100:120:5:3:2:1:4;11:90:110:6:4:0:0:1"
  local pts = C.decode(x)
  eq(#pts, 2)
  eq(pts[1].d, 10); eq(pts[1].min, 100); eq(pts[1].med, 120); eq(pts[1].n, 5)
  eq(pts[1].s, 3); eq(pts[1].early, 2); eq(pts[1].late, 1); eq(pts[1].new, 4)
  eq(pts[2].d, 11); eq(pts[2].new, 1)
  eq(C.encode(pts), x)
  eq(C.encode(C.decode("5:1:2:3:4:5:6:7")), "5:1:2:3:4:5:6:7")
  -- copper at or above 2^31 must survive (%d saturates there on Windows)
  local big = "20000:3000000000:3000000000:1:1"
  eq(C.encode(C.decode(big)), big)
  eq(C.commitDay("", { min = 2500000000, med = 2500000000, n = 1, s = 1 }, 20000, 30), "20000:2500000000:2500000000:1:1")
end)

T("commitDay same day merges", function()
  local s = C.commitDay("", { min = 100, med = 120, n = 5, s = 3, early = 2, late = 1, new = 4 }, 10, 30)
  eq(s, "10:100:120:5:3:2:1:4")
  s = C.commitDay(s, { min = 90, med = 110, n = 6, s = 4, early = 1, late = 0, new = 2 }, 10, 30)
  eq(s, "10:90:110:6:4:3:1:6")
  -- higher min does not raise it; 0 min is ignored
  s = C.commitDay(s, { min = 500, med = 111, n = 7, s = 4, early = 0, late = 0, new = 0 }, 10, 30)
  eq(s, "10:90:111:7:4:3:1:6")
  s = C.commitDay(s, { min = 0, med = 111, n = 7, s = 4 }, 10, 30)
  eq(s, "10:90:111:7:4:3:1:6")
  -- nil/0 old min takes the new one
  local z = C.commitDay("10:0:0:1:1:0:0:0", { min = 70, med = 70, n = 1, s = 1 }, 10, 30)
  eq(z, "10:70:70:1:1")
end)

T("commitDay appends a new day", function()
  local s = C.commitDay("10:100:120:5:3:2:1:4", { min = 80, med = 85, n = 2, s = 1, early = 1, late = 0, new = 0 }, 11, 30)
  eq(s, "10:100:120:5:3:2:1:4;11:80:85:2:1:1")
end)

T("commitDay trims old days", function()
  local s = ""
  for d = 1, 10 do s = C.commitDay(s, { min = d, med = d, n = 1, s = 1 }, d, 3) end
  local pts = C.decode(s)
  eq(#pts, 3)
  eq(pts[1].d, 8)
  eq(pts[3].d, 10)
  -- keepDays = 1 keeps only today
  eq(#C.decode(C.commitDay("1:1:1:1:1:0:0:0", { min = 2, med = 2, n = 1, s = 1 }, 5, 1)), 1)
end)

T("median", function()
  eq(C.median({}), nil)
  eq(C.median({ 5 }), 5)
  eq(C.median({ 9, 1, 5 }), 5)
  eq(C.median({ 4, 1, 3, 2 }), 2) -- floor(2.5)
  eq(C.median({ 1, 4 }), 2)
  local l = { 3, 1, 2 }
  C.median(l)
  eq(l[1], 3, "input not mutated")
end)

T("quantile", function()
  eq(C.quantile({}, 0.5), nil)
  eq(C.quantile({ 40, 10, 30, 20 }, 0.25), 10)
  eq(C.quantile({ 40, 10, 30, 20 }, 0.75), 30)
  eq(C.quantile({ 40, 10, 30, 20 }, 1), 40)
  eq(C.quantile({ 40, 10, 30, 20 }, 0), 10)
  eq(C.quantile({ 7 }, 0.9), 7)
  eq(C.quantile({ 1, 2, 3, 4, 5 }, 0.5), 3)
end)

T("str", function()
  near(C.str(0, 0), 0.5)
  near(C.str(9, 0), 10 / 11)
  near(C.str(1, 3), 2 / 6)
end)

T("stats", function()
  local e = C.stats("", 100)
  eq(e.days, 0)
  eq(e.salesPerDay, nil)
  eq(e.trend, nil)
  eq(e.volatility, nil)
  eq(e.listings, nil)
  near(e.str, 0.5)

  -- days 90..100 (11 points); window is d > 86, so all 11; d > 93 gives 94..100 = 7
  local pts = {}
  for d = 90, 100 do pts[#pts + 1] = pt(d, 100 + (d - 90), 100, d - 80, 2, 1, 0, 0) end
  pts[#pts].late = 3
  local s = C.stats(C.encode(pts), 100)
  eq(s.days, 11)
  near(s.salesPerDay, 1)
  near(s.str, 12 / (11 + 3 + 2))
  eq(s.listings, 20)
  -- 14-day mins 100..110 median 105; last 7 days (94..100) mins 104..110 median 107
  near(s.trend, 107 / 105 - 1)
  -- quantile(.75)=ceil(8.25)=9th -> 108, quantile(.25)=ceil(2.75)=3rd -> 102
  near(s.volatility, (108 - 102) / 105)

  -- old points excluded
  local old = C.stats(C.encode({ pt(80, 5, 5, 1, 1, 9, 9, 0), pt(100, 50, 50, 2, 1, 4, 0, 0) }), 100)
  eq(old.days, 1)
  near(old.salesPerDay, 4)
  eq(old.trend, nil, "needs 3 points")
  eq(old.volatility, nil, "needs 4 points")
  -- boundary: d == today-14 excluded, d == today-13 included
  eq(C.stats(C.encode({ pt(86, 1, 1, 1, 1, 0, 0, 0), pt(87, 1, 1, 1, 1, 0, 0, 0) }), 100).days, 1)

  -- trend needs 3 points in the 7-day window
  local few = {}
  for d = 90, 93 do few[#few + 1] = pt(d, 100, 100, 1, 1, 0, 0, 0) end
  few[#few + 1] = pt(99, 200, 200, 1, 1, 0, 0, 0)
  few[#few + 1] = pt(100, 200, 200, 1, 1, 0, 0, 0)
  local f = C.stats(C.encode(few), 100)
  eq(f.trend, nil)
  eq(f.days, 6)
end)

T("daysToSell", function()
  near(C.daysToSell(4, 2), 2.5)
  eq(C.daysToSell(4, nil), nil)
  eq(C.daysToSell(4, 0), nil)
end)

T("maxBuy", function()
  local o = { market = 100000, cut = 0.05, deposit = 200, str = 0.5, copperOK = true }
  eq(C.maxBuy(0.25, o), math.floor(94600 / 1.25))
  eq(C.maxBuy(0, o), 94600)
  eq(C.maxBuy(1, o), 47300)
  -- buying at maxBuy meets the roi target
  local p = C.maxBuy(0.25, o)
  eq((94600 - p) / p >= 0.25 - 1e-4, true)
  -- silver floor applies
  eq(C.maxBuy(0, { market = 10099, cut = 0, deposit = 0 }), 10000)
end)

T("depositEstimate", function()
  local k = { 0.15, 0.30, 0.60 }
  eq(C.depositEstimate(10000, 1, k, false, false), 1500)
  eq(C.depositEstimate(10000, 3, k, false, false), 6000)
  eq(C.depositEstimate(10000, 2, k, true, false), 15000)
  eq(C.depositEstimate(10, 1, k, false, false), 100, "min 100")
  eq(C.depositEstimate(10, 1, k, false, true), 1, "min 1 with copperOK")
  eq(C.depositEstimate(nil, 2, k, true, false), 100)
  eq(C.depositEstimate(nil, 2, k, false, true), 1)
  eq(C.depositEstimate(1999, 1, k, false, true), 299)
end)

T("browseDiff new / cheaper / more / unchanged", function()
  local rows = { { key = "a", min = 100, qty = 5 }, { key = "b", min = 200, qty = 1 } }
  local nextMap, flagged = C.browseDiff(nil, rows)
  eq(nextMap.a, "100:5")
  eq(nextMap.b, "200:1")
  eq(#flagged, 2)
  eq(flagged[1].key, "a"); eq(flagged[1].why, "new")
  eq(flagged[2].key, "b"); eq(flagged[2].why, "new")

  -- unchanged second pass flags nothing
  local n2, f2 = C.browseDiff(nextMap, rows)
  eq(#f2, 0)
  eq(n2.a, "100:5")

  local changed = {
    { key = "a", min = 90, qty = 9 },   -- cheaper wins over more
    { key = "b", min = 200, qty = 2 },  -- more
    { key = "c", min = 5, qty = 1 },    -- new
  }
  local n3, f3 = C.browseDiff(n2, changed)
  eq(#f3, 3)
  eq(f3[1].why, "cheaper")
  eq(f3[2].why, "more")
  eq(f3[3].why, "new"); eq(f3[3].key, "c")
  eq(n3.a, "90:9")

  -- higher price or fewer qty is not flagged
  local _, f4 = C.browseDiff(n3, { { key = "a", min = 150, qty = 1 }, { key = "b", min = 200, qty = 1 } })
  eq(#f4, 0)

  local _, f5 = C.browseDiff({}, {})
  eq(#f5, 0)

  -- 2^31+ copper: map string stays exact so a later drop reads as cheaper
  local bm = C.browseDiff(nil, { { key = "a", min = 3000000000, qty = 1 } })
  eq(bm.a, "3000000000:1")
  local _, f6 = C.browseDiff(bm, { { key = "a", min = 2900000000, qty = 1 } })
  eq(#f6, 1); eq(f6[1].why, "cheaper")
end)

T("boundaries from verification", function()
  local C = ns.Core
  local function pts(days)
    local p = {}
    for i, d in ipairs(days) do p[i] = { d = d, min = 100 + i * 10, med = 100, n = 1, s = 1, early = 0, late = 0, new = 0 } end
    return C.encode(p)
  end
  eq(C.stats(pts({ 95, 96, 97 }), 100).volatility, nil, "volatility needs 4 points")
  assert(C.stats(pts({ 95, 96, 97, 98 }), 100).volatility ~= nil, "volatility with 4 points")
  eq(C.maxBuy(0, { market = 10000, cut = 0, deposit = 101, str = 0.4, copperOK = true }), 9747, "deposit*posts rounds half up")
  eq(C.keyFromLink("item:1::::::::::::5000000"), "1", "bonus count capped at fields present")
end)

T("keyFromLink on real Forever links (probe 2026-11-24)", function()
  local C = ns.Core
  -- same item and suffix, different modifier / context fields: one key
  eq(C.keyFromLink("|cnIQ2:|Hitem:10129::::::::1:1491::1:1:12755:1:28:5252:::::|h[Revenant Gauntlets of the Knight]|h|r"), "10129:b12755")
  eq(C.keyFromLink("|cnIQ2:|Hitem:10129::::::::1:1491::11:1:12755::::::|h[Revenant Gauntlets of the Knight]|h|r"), "10129:b12755")
  eq(C.keyFromLink("|cnIQ2:|Hitem:10129::::::::1:1491:::1:12755::::::|h[Revenant Gauntlets of the Knight]|h|r"), "10129:b12755")
  -- a different suffix bonus is a different key
  eq(C.keyFromLink("|cnIQ2:|Hitem:10128::::::::1:1491:::1:12754::::::|h[Revenant Chestplate of the Defender]|h|r"), "10128:b12754")
end)

-- Phase 4: hour activity, flood rule, top lists, TRAP, labels -------------------------------------
T("hourAdd / hourDecode: 24 fields, adds into one hour, tolerant of nil and short rows", function()
  local C = ns.Core
  local a, b = C.hourDecode(nil)
  eq(a[0], 0); eq(b[23], 0); eq(a[24], nil, "hours 0-23 only")
  local s = C.hourAdd(nil, 13, 4, 2)
  local _, commas = s:gsub(",", "")
  eq(commas, 23, "24 fields")
  a, b = C.hourDecode(s)
  eq(a[13], 4); eq(b[13], 2); eq(a[12], 0); eq(b[14], 0)
  s = C.hourAdd(s, 13, 1, 3)
  s = C.hourAdd(s, 0, 30, 1)
  s = C.hourAdd(s, 23, 7, 0)
  a, b = C.hourDecode(s)
  eq(a[13], 5); eq(b[13], 5, "added, not replaced"); eq(a[0], 30); eq(b[0], 1); eq(a[23], 7)
  a = C.hourDecode("1:2,3:4")
  eq(a[1], 3); eq(a[2], 0, "a short row reads as zeros")
end)

T("pruneDays / hourTotals: keepDays window, class filter, observed minutes and days", function()
  local C = ns.Core
  local rows = {
    [100] = { m = C.hourAdd(nil, 10, 30, 1), [4] = C.hourAdd(nil, 10, 5, 2), [2] = C.hourAdd(nil, 10, 1, 1) },
    [95] = { m = C.hourAdd(C.hourAdd(nil, 10, 15, 1), 20, 25, 1), [4] = C.hourAdd(nil, 20, 3, 4) },
    [87] = { m = C.hourAdd(nil, 10, 30, 1), [4] = C.hourAdd(nil, 10, 99, 99) }, -- day 100-13 is still inside 14 days
    [86] = { m = C.hourAdd(nil, 10, 30, 1), [4] = C.hourAdd(nil, 10, 500, 500) }, -- 100-14: outside
    [101] = { m = C.hourAdd(nil, 10, 30, 1) }, -- a future day never counts
  }
  local t = C.hourTotals(rows, 100, 14, 4)
  eq(t.days, 3, "days 100, 95, 87"); eq(t.minutes, 30 + 40 + 30); eq(t.mins[10], 75); eq(t.mins[20], 25)
  eq(t.new[10], 5 + 99); eq(t.early[10], 2 + 99); eq(t.new[20], 3); eq(t.early[20], 4); eq(t.new[0], 0)
  local all = C.hourTotals(rows, 100, 14)
  eq(all.new[10], 105, "all classes"); eq(all.early[10], 102); eq(all.minutes, t.minutes, "minutes do not depend on class")
  eq(C.hourTotals(rows, 100, 1, 4).days, 1, "keepDays 1: today only")
  local none = C.hourTotals({}, 100, 14)
  eq(none.days, 0); eq(none.minutes, 0); eq(none.mins[5], 0)
  C.pruneDays(rows, 100, 14)
  eq(rows[86], nil, "pruned"); assert(rows[87] and rows[100] and rows[101], "kept")
end)

T("floodRatio boundaries: > 2x, 3 earlier days, 5 listed now, previous 14 days only", function()
  local C = ns.Core
  local function hist(earlier, now, today)
    local p = {}
    for i, n in ipairs(earlier) do p[#p + 1] = pt(today - #earlier - 1 + i, 1, 1, n, 0) end
    if now then p[#p + 1] = pt(today, 1, 1, now, 0) end
    return C.encode(p)
  end
  eq(C.floodRatio(hist({ 5, 5, 5 }, 10, 100), 100), nil, "exactly 2.0x is not a flood")
  near(C.floodRatio(hist({ 100, 100, 100 }, 201, 100), 100), 2.01, 1e-9, "2.01x is")
  near(C.floodRatio(hist({ 2, 2, 3 }, 5, 100), 100), 15 / 7, 1e-9, "a fractional average: 5 over 2 x 7/3 is a flood")
  eq(C.floodRatio(hist({ 2, 2, 4 }, 5, 100), 100), nil, "5 under 2 x 8/3 is not")
  eq(C.floodRatio(hist({ 2, 2 }, 20, 100), 100), nil, "2 earlier days are too few")
  near(C.floodRatio(hist({ 2, 2, 2 }, 20, 100), 100), 10, 1e-9, "3 earlier days")
  eq(C.floodRatio(hist({ 1, 1, 1 }, 4, 100), 100), nil, "4 listed now is too few")
  near(C.floodRatio(hist({ 1, 1, 1 }, 5, 100), 100), 5, 1e-9, "5 listed now")
  eq(C.floodRatio(hist({ 1, 1, 1 }, nil, 100), 100), nil, "nothing listed today")
  eq(C.floodRatio(nil, 100), nil)
  local old = C.encode({ pt(85, 1, 1, 1, 0), pt(98, 1, 1, 10, 0), pt(99, 1, 1, 10, 0), pt(100, 1, 1, 25, 0) })
  eq(C.floodRatio(old, 100), nil, "day today-15 is not an earlier day")
  local edge = C.encode({ pt(86, 1, 1, 1, 0), pt(98, 1, 1, 10, 0), pt(99, 1, 1, 10, 0), pt(100, 1, 1, 25, 0) })
  near(C.floodRatio(edge, 100), 25 * 3 / 21, 1e-9, "day today-14 is")
end)

T("pushTop keeps the n largest, largest first, ties in arrival order", function()
  local C = ns.Core
  local list = {}
  for i, v in ipairs({ 5, 9, 1, 9, 7, 3 }) do C.pushTop(list, { v = v, i = i }, 3, "v") end
  eq(#list, 3)
  eq(list[1].v, 9); eq(list[1].i, 2, "first 9 first"); eq(list[2].i, 4); eq(list[3].v, 7)
  C.pushTop(list, { v = 7, i = 99 }, 3, "v")
  eq(list[3].i, 5, "an equal of the last entry does not push it out")
  C.pushTop(list, { v = 8, i = 100 }, 3, "v")
  eq(list[3].i, 100); eq(#list, 3)
  local big = {}
  for i = 1, 200 do C.pushTop(big, { p = (i * 37) % 101 }, 50, "p") end
  eq(#big, 50)
  for i = 2, 50 do assert(big[i - 1].p >= big[i].p, "sorted at " .. i) end
  eq(big[1].p, 100); eq(big[50].p, 76, "the 50 largest of 0..100 twice: 100,100,...,76")
end)

T("isTrap boundaries: median ROI below 0 over 2+ flips; sell-through below 0.2 over 5+ observations; plain reasons", function()
  local C = ns.Core
  eq(C.isTrap(nil, nil), false)
  eq(C.isTrap({ n = 1, wins = 0, medianROI = -0.5 }, nil), false, "one flip")
  local yes, why = C.isTrap({ n = 2, wins = 0, medianROI = -0.124 }, nil)
  eq(yes, true, "two flips"); eq(why, "you lost money on 2 of 2 flips")
  yes, why = C.isTrap({ n = 5, wins = 2, medianROI = -0.01 }, nil)
  eq(why, "you lost money on 3 of 5 flips", "the losing count is n - wins")
  eq(C.isTrap({ n = 5, medianROI = 0 }, nil), false, "ROI exactly 0")
  eq(C.isTrap({ n = 5, medianROI = nil }, nil), false, "no ROI")
  eq(C.isTrap(nil, { str = C.str(0, 4), obs = 4 }), false, "4 observations")
  yes, why = C.isTrap(nil, { str = C.str(0, 5), obs = 5 })
  eq(yes, true, "5 observations"); eq(why, "only 14% of its listings sold, over 5 scans")
  eq(C.isTrap(nil, { str = C.str(1, 7), obs = 8 }), false, "sell-through exactly 0.2")
  eq(C.isTrap(nil, { str = C.str(1, 8), obs = 9 }), true, "2/11 is below 0.2")
  eq(C.isTrap({ n = 3, medianROI = 0.4 }, { str = 0.9, obs = 20 }), false, "a good item")
  eq(C.stats(C.encode({ pt(99, 1, 1, 1, 0, 2, 3) }), 100).obs, 5, "stats counts early + late")
end)

T("volatilityLabel and trendText", function()
  local C = ns.Core
  eq(C.volatilityLabel(nil), "-"); eq(C.volatilityLabel(0), "Low"); eq(C.volatilityLabel(0.0999), "Low")
  eq(C.volatilityLabel(0.1), "Medium"); eq(C.volatilityLabel(0.2499), "Medium"); eq(C.volatilityLabel(0.25), "High")
  eq(C.trendText(nil), nil)
  eq(C.trendText(-0.06), "|cffff4a3a-6%|r"); eq(C.trendText(0.125), "|cff1eff00+13%|r", "rounded")
  eq(C.trendText(0.004), "0%", "flat"); eq(C.trendText(-0.004), "0%")
  local function day(d, min) return pt(d, min, min, 1, 0) end
  local st = C.stats(C.encode({ day(88, 100), day(89, 100), day(90, 100), day(95, 94), day(96, 94), day(97, 94) }), 100)
  eq(C.trendText(st.trend), "|cffff4a3a-3%|r", "7-day median 94 over 14-day median 97")
end)

T("selling: breakEven, netSale (5% floor), receive and profit", function()
  local C = ns.Core
  eq(C.breakEven(15000, 0.05), 15790, "ceil(15000 / 0.95)")
  eq(C.breakEven(19000, 0.05), 20000, "exact")
  eq(C.breakEven(0, 0.05), 0)
  eq(C.netSale(35000, 0.05), 33250)
  eq(C.netSale(31999, 0.05), 30400, "the cut rounds down: floor(1599.95) = 1599")
  eq(C.netSale(19, 0.05), 19, "under 20c the cut is 0")
  eq(C.netSale(20, 0.05), 19)
  eq(C.netSale(10000, 0.15), 8500, "goblin cut")
  -- you receive = net + deposit (refunded on a sale); profit = net - cost - deposits so far
  eq(C.netSale(35000, 0.05) + 300, 33550)
  eq(C.netSale(C.breakEven(15000, 0.05), 0.05) - 15000 >= 0, true, "selling at break-even loses nothing")
  eq(C.netSale(C.breakEven(15000, 0.05) - 2, 0.05) - 15000 < 0, true, "two copper less does (the floored cut can make it 1c high)")
end)

T("selling: relistLoses when the undercut x (1 - cut) is below cancel cost + a new deposit", function()
  local C = ns.Core
  eq(C.relistLoses(1300, 1200, 0.05, 0, 180), true, "95 < 180")
  eq(C.relistLoses(150000, 141000, 0.05, 0, 1200), false, "8550 > 1200")
  eq(C.relistLoses(150000, 141000, 0.05, 7350, 1200), false, "8550 = 8550 is not less")
  eq(C.relistLoses(150000, 141000, 0.05, 7351, 1200), true, "8550 < 8551")
  eq(C.relistLoses(1200, 1200, 0.05, 0, 1), true, "no gain at all")
end)

-- v2 fair value --------------------------------------------------------------------------------------
local PLATE = { maxPct = 0.7, minProfit = 10000, minEv = "Some", vendor = true } -- the Plate search's rule
local LOFTY_H = "20782:24500:62100:3:0:0:0:0;20783:62100:64500:3:0:0:0:0"
local LOFTY_SIM = { 70000, 79900, 50000, 100000 } -- Templar, Revenant, Heavy Lamellar, High Chief's legs
local LOFTY_O = { cut = 0.05, deposit = 2534 } -- 12,670 vendor x 0.20 (8 h)
local function loftyFair() return C.fair({ own = C.ownLayer(LOFTY_H, 20783, {}, 26969), sim = LOFTY_SIM }) end
local function own(w, v, med) return { v = v or 1000, n = w, w = w, med = med or v or 1000, has = true } end
local function same(n, p)
  local t = {}
  for i = 1, n do t[i] = p or 1000 end
  return t
end

T("itemEncode / itemDecode: 8 fields, empty for unknown, round trip", function()
  local s = C.itemEncode({ class = 4, sub = 4, inv = 7, q = 2, req = 50, ilvl = 55, lvl = 50, vendor = 12670 })
  eq(s, "4:4:7:2:50:55:50:12670")
  local t = C.itemDecode(s)
  eq(t.class, 4); eq(t.sub, 4); eq(t.inv, 7); eq(t.q, 2); eq(t.req, 50); eq(t.ilvl, 55); eq(t.lvl, 50); eq(t.vendor, 12670)
  eq(C.itemEncode({ class = 4, sub = 4, inv = 7, q = 2, lvl = 50 }), "4:4:7:2:::50:")
  local u = C.itemDecode("4:4:7:2:::50:")
  eq(u.req, nil); eq(u.ilvl, nil); eq(u.lvl, 50); eq(u.vendor, nil); eq(u.q, 2)
  eq(C.itemEncode({}), ":::::::")
  eq(C.itemDecode("").class, nil); eq(C.itemDecode(nil).vendor, nil)
  eq(C.itemDecode("2:7").sub, 7, "a short value"); eq(C.itemDecode("2:7").inv, nil)
  eq(C.itemEncode(C.itemDecode("4:1:16:3::60::3000000000")), "4:1:16:3::60::3000000000", "2^31+ copper")
end)

T("simGroup: armor and weapons only, Robe folds into Chest, weapons write inv 0", function()
  eq(C.simGroup(4, 4, 7, 2), "4.4.7.2", "plate legs Uncommon")
  eq(C.simGroup(4, 1, 20, 2), "4.1.5.2", "Robe")
  eq(C.simGroup(4, 1, 5, 2), "4.1.5.2")
  eq(C.simGroup(2, 7, 13, 3), "2.7.0.3"); eq(C.simGroup(2, 7, nil, 3), "2.7.0.3")
  eq(C.simGroup(9, 0, 0, 2), nil, "recipes"); eq(C.simGroup(15, 2, 0, 3), nil)
  eq(C.simGroup(4, 4, nil, 2), nil, "armor without a slot"); eq(C.simGroup(4, 4, 7, nil), nil, "unknown quality")
end)

T("near: required level within x when both are known, else item level, else not similar", function()
  eq(C.near({ req = 50 }, { req = 53 }, 3), "req"); eq(C.near({ req = 50 }, { req = 47 }, 3), "req")
  eq(C.near({ req = 50 }, { req = 54 }, 3), nil, "4 apart")
  eq(C.near({ req = 50, ilvl = 55 }, { req = 60, ilvl = 55 }, 3), nil, "both reqs known: no item-level fallback")
  eq(C.near({ ilvl = 55 }, { ilvl = 58 }, 3), "ilvl"); eq(C.near({ ilvl = 55 }, { ilvl = 59 }, 3), nil)
  eq(C.near({ req = 50, ilvl = 55 }, { ilvl = 52 }, 3), "ilvl", "mixed: one req unknown")
  eq(C.near({ req = false, ilvl = 55 }, { req = 50, ilvl = 57 }, 3), "ilvl", "an unresolved level (false) is unknown")
  eq(C.near({ req = 50 }, { ilvl = 50 }, 3), nil, "nothing comparable"); eq(C.near({}, {}, 3), nil)
end)

T("usual: newest day within 3 days, a day whose median is one of its asks skipped", function()
  local hs = C.encode({ pt(97, 100, 1000, 5, 0), pt(98, 100, 2000, 5, 0) })
  eq(C.usual(hs, 99, {}), 2000)
  eq(C.usual(hs, 99, { 2000 }), 1000, "own-ask median day skipped")
  eq(C.usual(hs, 99, { 2000, 1000 }), nil)
  eq(C.usual(C.encode({ pt(97, 1, 1000, 5, 0) }), 99, {}), 1000, "today - 2 is inside")
  eq(C.usual(C.encode({ pt(97, 1, 1000, 5, 0) }), 100, {}), nil, "today - 3 is not")
  eq(C.usual(C.encode({ pt(96, 1, 900, 1, 0), pt(98, 1, 2000, 1, 0) }), 100, { 2000 }), nil, "no fallback past 3 days")
  eq(C.usual(nil, 100, nil), nil)
end)

T("ownLayer: Lofty, the judged listing, own asks, windows, n >= 3, cap 10", function()
  local o = C.ownLayer(LOFTY_H, 20783, {}, 26969)
  eq(o.v, 63300, "median of daily medians 62,100 and 64,500"); eq(o.n, 3); eq(o.w, 3); eq(o.med, 64500); eq(o.has, true)
  local m = C.ownLayer(LOFTY_H, 20783, {}, 62100)
  eq(m.n, 2, "the newest min is the judged price: it isn't its own evidence"); eq(m.w, 0); eq(m.v, 63300)
  eq(C.ownLayer(LOFTY_H, 20783, nil, nil).n, 3, "no judged price")
  local a = C.ownLayer(LOFTY_H, 20783, { 64500 }, 26969)
  eq(a.n, 2, "an open post is subtracted"); eq(a.w, 0); eq(a.v, 62100, "and its median day skipped")
  local function one(n) return C.encode({ pt(100, 10, 500, n, 0) }) end
  eq(C.ownLayer(one(3), 100, {}, 1).w, 3); eq(C.ownLayer(one(2), 100, {}, 1).w, 0, "2 too few")
  eq(C.ownLayer(one(10), 100, {}, 1).w, 10); eq(C.ownLayer(one(25), 100, {}, 1).w, 10, "cap 10")
  eq(C.ownLayer(one(25), 100, {}, 1).n, 25); eq(C.ownLayer(one(1), 100, { 7, 8 }, 10).n, 0, "floored at 0")
  eq(C.ownLayer(one(5), 102, {}, 1).w, 5, "newest at today - 2 still weighs")
  local old = C.ownLayer(one(5), 103, {}, 1)
  eq(old.w, 0, "today - 3: no weight"); eq(old.n, 0); eq(old.med, nil); eq(old.v, 500, "value from 7 days"); eq(old.has, true)
  local seven = C.ownLayer(C.encode({ pt(93, 1, 9000, 1, 0), pt(94, 1, 100, 1, 0), pt(100, 1, 300, 4, 0) }), 100, {}, nil)
  eq(seven.v, 200, "today - 7 left out, today - 6 kept"); eq(seven.w, 4)
  local gone = C.ownLayer(one(5), 107, {}, 1)
  eq(gone.v, nil); eq(gone.has, false); eq(gone.w, 0); eq(C.ownLayer(nil, 100, {}, 1).has, false)
  local allAsk = C.ownLayer(one(9), 100, { 500 }, 1)
  eq(allAsk.v, nil, "every day is your own price"); eq(allAsk.n, 8); eq(allAsk.w, 0, "no value, no weight")
end)

T("fair: the Lofty worked example (6g 99s, weight 7, Some)", function()
  local f = loftyFair()
  eq(f.v, 69900, "floor((4 x 74,950 + 3 x 63,300) / 7) = 69,957 in whole silver")
  eq(f.w, 7); eq(f.wm, 4); eq(f.wo, 3); eq(f.ws, 0); eq(f.ev, "Some"); eq(f.vary, nil, "p75 79,900 vs p25 64,500")
  eq(f.simOnly, false); eq(f.nm, 4); eq(f.no, 3); eq(f.ns, 0); eq(f.has, true); eq(f.why, nil)
end)

T("fair: evidence thresholds, the similar-only cap and no price", function()
  eq(C.fair({ own = own(3) }).ev, "Thin", "W 3"); eq(C.fair({ own = own(5) }).ev, "Thin", "W 5")
  eq(C.fair({ own = own(6) }).ev, "Some", "W 6"); eq(C.fair({ own = own(4), sim = same(10) }).ev, "Some", "W 14")
  local s = C.fair({ own = own(10), sim = same(5) })
  eq(s.ev, "Solid", "10 own + 5 similar"); eq(s.w, 15)
  local so = C.fair({ sim = same(15) })
  eq(so.ev, "Some", "15 similar alone: capped at Some"); eq(so.simOnly, true); eq(so.wm, 15); eq(so.v, 1000)
  local big = C.fair({ sim = same(20) })
  eq(big.wm, 15, "similar capped at 15"); eq(big.nm, 20)
  eq(C.fair({ sim = same(3) }).ev, "Thin", "3 similar items count")
  local two = C.fair({ sim = same(2) })
  eq(two.v, nil, "2 don't"); eq(two.wm, 0); eq(two.nm, 2); eq(two.why, "none"); eq(two.ev, nil)
  local none = C.fair({})
  eq(none.v, nil); eq(none.w, 0); eq(none.why, "none"); eq(none.no, 0); eq(none.has, nil)
  local copper = C.fair({ sales = { 99 } })
  eq(copper.v, nil, "under 1 silver floors to 0: no price"); eq(copper.ev, nil); eq(copper.why, "none")
  eq(C.fair({ sales = { 100 } }).v, 100, "1 silver is a price")
  eq(C.fair({ sales = { 5000 } }).ev, "Thin", "1 sale weighs 3"); eq(C.fair({ sales = { 5000, 5000 } }).ev, "Some")
  local five = C.fair({ sales = same(5, 5000) })
  eq(five.ev, "Solid", "5 sales: Solid"); eq(five.ws, 15); eq(five.simOnly, false)
end)

T("fair: High Chief's Legguards is Thin at weight 4 and gets the hollow star", function()
  local hc = C.fair({ own = C.ownLayer("20783:35000:100000:1:0:0:0:0", 20783, {}, 35000), sim = { 50000, 79900, 70000, 64500 } })
  eq(hc.ev, "Thin"); eq(hc.w, 4); eq(hc.wo, 0); eq(hc.no, 0, "its 1 listing is the judged one"); eq(hc.v, 67200)
  local v = C.verdict(35000, hc, PLATE, { cut = 0.05, deposit = 100 })
  eq(v.star, "hollow"); eq(v.rank, 2); eq(v.why, "thin"); eq(v.pct, 52); eq(v.sort, v.profit)
end)

T("fair: sales weigh 3 each up to 5, at most 10 samples, scan snipes under half dropped", function()
  local f6 = C.fair({ sales = { 1000, 2000, 3000, 4000, 5000, 6000 } })
  eq(f6.ws, 15, "6 sales weigh 15"); eq(f6.ns, 6); eq(f6.v, 3500)
  local many = {}
  for i = 1, 12 do many[i] = i * 1000 end
  local f12 = C.fair({ sales = many })
  eq(f12.ns, 10, "the 10 newest"); eq(f12.v, 7500, "median of 3,000..12,000")
  local o10 = own(10, 10000)
  local fs = C.fair({ own = o10, scan = { 4999, 5000, 9000 } })
  eq(fs.ns, 2, "4,999 is under half of 10,000: a snipe; 5,000 is kept"); eq(fs.ws, 6)
  eq(C.fair({ scan = { 10, 20000 } }).ns, 2, "no listing value: every scan sale kept")
  local lv = C.fair({ own = own(3, 10000), sim = same(3, 40000), scan = { 6000, 12500 } })
  eq(lv.ns, 1, "the listing value weighs own and similar: 25,000, so 6,000 is a snipe and 12,500 is kept")
  eq(C.fair({ own = o10, sales = { 100 } }).ns, 1, "own sold mails are never dropped as snipes")
  local mix = C.fair({ own = o10, scan = same(10, 10000), sales = same(6, 30000) })
  eq(mix.ns, 10); eq(mix.v, 22000, "own sales outlast the cap: (15 x 30,000 + 10 x 10,000) / 25"); eq(mix.ev, "Solid")
end)

T("fair: prices vary a lot drops one step (T = usual prices + own newest median)", function()
  local sv = C.fair({ own = own(10), sim = { 1000, 1000, 1000, 5000, 5000 } })
  eq(sv.vary, true); eq(sv.ev, "Some", "Solid -> Some"); eq(sv.v ~= nil, true)
  local at3 = C.fair({ own = own(10), sim = { 1000, 1000, 1000, 3000, 3000 } })
  eq(at3.vary, nil, "p75 exactly 3x p25 is no spread"); eq(at3.ev, "Solid")
  eq(C.fair({ own = own(10), sim = { 1000, 1000, 1000, 3500, 3500 } }).vary, true, "p75 3.5x p25 is a spread")
  local st = C.fair({ own = own(3), sim = { 1000, 1000, 1000, 9000 } })
  eq(C.fair({ own = own(3, 9000), sim = { 1000, 1000, 1000, 9000 } }).ev, "Thin", "own median 9,000 joins T: Some -> Thin")
  eq(st.vary, nil, "with own median 1,000 the spread is p75 1,000")
  local th = C.fair({ sim = { 1000, 1000, 9000 } })
  eq(th.vary, true); eq(th.ev, nil, "Thin -> none"); eq(th.v, nil); eq(th.why, "vary")
  eq(C.fair({ own = own(6), sales = { 90000 } }).vary, nil, "T under 3 values")
  eq(C.fair({ own = own(3), sim = { 1000, 9000 } }).vary, nil, "a similar layer that doesn't count stays out of T")
  eq(C.fair({ own = { v = 9000, n = 2, w = 0, med = 9000 }, sim = { 1000, 1000, 1000, 9000 } }).vary, nil,
    "own median only when the own layer counts")
end)

T("band boundaries at 50 / 80 / 110 / 150 percent (the rounded % shown)", function()
  local function b(price) return select(2, C.band(price, 10000)) end
  eq(C.band(5000, 10000), 50)
  eq(b(5000), "Very low"); eq(b(5040), "Very low", "50.4% shows 50%"); eq(b(5100), "Low")
  eq(b(8000), "Low"); eq(b(8100), "Fair"); eq(b(11000), "Fair"); eq(b(11100), "High")
  eq(b(15000), "High"); eq(b(15100), "Very high"); eq(b(0), "Very low")
  local pct, name = C.band(26969, 69900)
  eq(pct, 39); eq(name, "Very low")
end)

T("profit: AH cut, one lost deposit per expected relist (posts 1-3)", function()
  eq(C.profit(26969, 69900, LOFTY_O), 36902, "Lofty: 66,405 - 2,534 - 26,969 (str unknown: 2 posts)")
  eq(C.profit(26969, 69900, { cut = 0.05, deposit = 2534, str = 0.5 }), 36902)
  eq(C.profit(26969, 69900, { cut = 0.05, deposit = 2534, str = 0.2 }), 66405 - 5068 - 26969, "str 0.2: 2 lost deposits")
  eq(C.profit(26969, 69900, { cut = 0.05, deposit = 2534, str = 0.1 }), 66405 - 5068 - 26969, "posts capped at 3")
  eq(C.profit(26969, 69900, { cut = 0.05, deposit = 2534, str = 1 }), 66405 - 26969, "str 1: none lost")
  eq(C.profit(1000, 10000, { cut = 0.05, deposit = 101, str = 0.4 }), 9500 - 152 - 1000, "1.5 deposits round half up")
  eq(C.profit(0, 10000, { cut = 0.15, deposit = 0 }), 8500, "goblin cut")
end)

T("goodBuy: min(maxPct x fair, kept - lost deposit - minProfit) in whole silver", function()
  eq(C.goodBuy(69900, PLATE, LOFTY_O), 48900, "Lofty: min(48,930, 53,871)")
  eq(C.goodBuy(69900, { maxPct = 0, minProfit = 10000 }, LOFTY_O), 53800, "no % limit: the profit bound")
  eq(C.goodBuy(69900, { maxPct = 0.9, minProfit = 0 }, LOFTY_O), 62900, "the % bound 62,910")
  eq(C.goodBuy(10000, { maxPct = 0.7, minProfit = 20000 }, { cut = 0.05, deposit = 0 }), nil, "nothing passes")
  local f = loftyFair()
  eq(C.verdict(48900, f, PLATE, LOFTY_O).star, "full", "good buy up to passes the rule")
end)

T("verdict: star, limit, profit, above, evidence, no price, vendor flips, sort keys", function()
  local f = loftyFair()
  local v = C.verdict(26969, f, PLATE, LOFTY_O)
  eq(v.pct, 39); eq(v.band, "Very low"); eq(v.profit, 36902); eq(v.star, "full"); eq(v.rank, 1); eq(v.why, nil)
  eq(v.sort, 36902); eq(v.flip, false); eq(v.flipProfit, nil)
  eq(C.verdict(48930, f, PLATE, LOFTY_O).star, "full", "exactly 70%")
  local l = C.verdict(48931, f, PLATE, LOFTY_O)
  eq(l.why, "limit"); eq(l.rank, 3); eq(l.star, nil); eq(l.sort, l.pct)
  local open = { maxPct = 0, minProfit = 10000 }
  eq(C.verdict(53871, f, open, LOFTY_O).star, "full", "profit exactly the minimum")
  eq(C.verdict(53872, f, open, LOFTY_O).why, "profit")
  eq(C.verdict(69900, f, { maxPct = 0, minProfit = 0 }, LOFTY_O).why, "profit", "at fair value: not above")
  local ab = C.verdict(69901, f, { maxPct = 0, minProfit = 0 }, LOFTY_O)
  eq(ab.why, "above"); eq(ab.rank, 3)
  eq(C.verdict(26969, { v = 69900, ev = "Some" }, { minEv = "Solid" }, LOFTY_O).why, "evidence")
  eq(C.verdict(26969, { v = 69900, ev = "Thin" }, { minEv = "Thin" }, LOFTY_O).star, "full", "Thin passes a Thin minimum")
  local np = C.verdict(500, { why = "none" }, PLATE, LOFTY_O)
  eq(np.rank, 4); eq(np.why, "noprice"); eq(np.sort, 500); eq(np.pct, nil); eq(np.profit, nil)
  local fl = C.verdict(26969, { why = "none" }, PLATE, { cut = 0.05, deposit = 0, vendor = 30000 })
  eq(fl.flip, true); eq(fl.flipProfit, 3031); eq(fl.star, "full", "vendor flip without a fair value"); eq(fl.rank, 1)
  eq(fl.sort, 3031)
  local off = C.verdict(26969, { why = "none" }, { maxPct = 0.7, minProfit = 10000 }, { cut = 0.05, vendor = 30000 })
  eq(off.flip, true); eq(off.star, nil, "vendor off: no star for a flip"); eq(off.rank, 4)
  local both = C.verdict(26969, f, PLATE, { cut = 0.05, deposit = 2534, vendor = 30000 })
  eq(both.sort, 36902, "the larger of profit and vendor profit")
  local over = C.verdict(80000, f, PLATE, { cut = 0.05, deposit = 2534, vendor = 90000 })
  eq(over.star, "full", "a flip with vendor on, though above fair"); eq(over.sort, 10000)
  eq(C.verdict(30000, f, PLATE, { cut = 0.05, vendor = 30000 }).flip, false, "vendor price equal: no flip")
end)

T("rowOrder + insertSorted: stars by profit, hollow, % of fair, no price; then price, then ItemKey", function()
  local function E(rank, sort, min, key) return { v = { rank = rank, sort = sort }, row = { min = min, key = key } } end
  local want = {
    E(1, 900, 200, "b"), E(1, 500, 100, "a"), E(2, 5000, 50, "c"), E(3, 40, 200, "k3"), E(3, 40, 300, "k1"),
    E(3, 40, 300, "k2"), E(3, 90, 10, "m"), E(4, 10, 10, "y"), E(4, 10, 10, "z"), E(4, 20, 20, "x"),
  }
  local list = {}
  for _, i in ipairs({ 9, 3, 7, 1, 10, 5, 2, 8, 4, 6 }) do C.insertSorted(list, want[i], C.rowOrder) end
  for i = 1, #want do eq(list[i], want[i], "position " .. i) end
  local nums = { 1, 3, 3, 5 }
  local lt = function(a, b) return a < b end
  eq(C.insertSorted(nums, 3, lt), 4, "after its equals"); eq(C.insertSorted(nums, 0, lt), 1); eq(C.insertSorted(nums, 9, lt), 7)
  eq(C.insertSorted({}, 1, lt), 1)
end)

T("armorFilters: valid type x slot pairs only; all or none valid sends the type alone", function()
  local function show(t)
    local p = {}
    for i, f in ipairs(t) do p[i] = (f.sub or "-") .. "x" .. (f.inv or "-") end
    return table.concat(p, " ")
  end
  local ALL = { 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12, 23 }
  eq(show(C.armorFilters({ 4 }, ALL)), "4x-", "the Plate search: 1 filter")
  eq(show(C.armorFilters({ 4 }, { 7, 8 })), "4x7 4x8")
  eq(show(C.armorFilters({ 4 }, { 2, 7, 11, 12, 16, 23 })), "4x7", "Neck, Finger, Trinket, Back, Off-hand cannot be Plate")
  eq(show(C.armorFilters({ 0 }, { 1, 2, 7 })), "0x1 0x2", "Generic: Head and Neck, no Legs")
  eq(show(C.armorFilters({ 4 }, { 5 })), "4x5 4x20", "Chest brings Robe")
  eq(show(C.armorFilters({ 4 }, { 16 })), "4x-", "no valid slot ticked: the type alone")
  eq(show(C.armorFilters({ 1 }, { 16 })), "1x16", "Cloth + Back")
  eq(show(C.armorFilters({ 6 }, { 1, 5 })), "6x-", "Shield alone")
  eq(show(C.armorFilters({ 4, 1 }, { 16, 7 })), "4x7 1x16 1x7")
  eq(show(C.armorFilters({}, { 5, 7 })), "-x5 -x20 -x7", "no types: any armor per slot")
  eq(show(C.armorFilters({}, {})), "-x-", "plain Armor")
  eq(show(C.armorFilters({ 5 }, { 1 })), "5x-", "an unknown subclass: alone")
  local types = { 0, 1, 2, 3, 4, 6 }
  eq(#C.armorFilters(types, ALL), 6, "everything ticked")
  local most = C.armorFilters(types, { 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12, 23 }) -- all but Head: the worst case
  eq(#most <= 41, true, #most .. " filters")
  for _, f in ipairs(most) do
    if f.inv then
      local valid = false
      for _, i in ipairs(C.ARMOR_SLOTS[f.sub]) do valid = valid or i == f.inv or (i == 5 and f.inv == 20) end
      eq(valid, true, "valid pair " .. f.sub .. "x" .. f.inv)
    end
  end
end)

T("fits: class filters, qualities, known required level only", function()
  local q = { classes = { { classID = 4, subClassID = 4 } }, qualities = { [2] = true, [3] = true, [4] = true },
    minLevel = 45, maxLevel = 60 }
  eq(C.fits(q, { class = 4, sub = 4, inv = 7, q = 2, req = 50 }), true)
  eq(C.fits(q, { class = 4, sub = 1, inv = 6, q = 2 }), false, "cloth")
  eq(C.fits(q, { class = 2, sub = 4, q = 2 }), false, "a weapon")
  eq(C.fits(q, { class = 4, q = 2 }), true, "unknown sub and inv pass")
  eq(C.fits(q, { sub = 1 }), true, "unknown class passes")
  eq(C.fits(q, { class = 4, sub = 4, q = 1 }), false, "Common"); eq(C.fits(q, { class = 4, sub = 4 }), true, "unknown quality")
  eq(C.fits(q, { class = 4, sub = 4, req = 44 }), false); eq(C.fits(q, { class = 4, sub = 4, req = 45 }), true)
  eq(C.fits(q, { class = 4, sub = 4, req = 60 }), true); eq(C.fits(q, { class = 4, sub = 4, req = 61 }), false)
  eq(C.fits(q, { class = 4, sub = 4, ilvl = 70 }), true, "item level is never compared with the level range")
  eq(C.fits(q, { class = 4, sub = 4, req = 0 }), true, "req 0 is unknown")
  local open = { classes = {}, qualities = {}, minLevel = 0, maxLevel = 0 }
  eq(C.fits(open, { class = 15, sub = 2, q = 0, req = 80 }), true, "empty filters, empty quality set, no levels")
  local slot = { classes = { { classID = 4, subClassID = 3, inventoryType = 7 }, { classID = 4, subClassID = 4 } } }
  eq(C.fits(slot, { class = 4, sub = 3, inv = 7 }), true); eq(C.fits(slot, { class = 4, sub = 3, inv = 8 }), false)
  eq(C.fits(slot, { class = 4, sub = 4, inv = 8 }), true, "the second filter")
end)

T("nextAction: closed, none, busy, wait 5 s, more, again, then the next search", function()
  local st = { i = 0 }
  eq(C.nextAction(st, false, true, 2, 0), "closed"); eq(C.nextAction(st, true, true, 0, 0), "none")
  eq(C.nextAction(st, true, false, 2, 0), "busy"); eq(st.i, 0)
  local a, i = C.nextAction(st, true, true, 2, 0)
  eq(a, "query"); eq(i, 1); eq(st.i, 1)
  st.current, st.owned, st.full = {}, true, false
  eq(C.nextAction(st, true, true, 2, 10), "more"); eq(st.i, 1, "paging keeps the rotation")
  st.waiting, st.sentAt = "more", 10
  eq(C.nextAction(st, true, true, 2, 14.9), "wait"); eq(C.nextAction(st, true, true, 2, 15), "more", "5 s later")
  eq(C.nextAction(st, true, false, 2, 11), "busy", "busy before wait")
  st.waiting, st.full = nil, true
  a, i = C.nextAction(st, true, true, 2, 20)
  eq(a, "query"); eq(i, 2, "after the last page: the next search")
  st.owned, st.full, st.replaced = false, nil, true
  eq(C.nextAction(st, true, true, 2, 30), "again"); eq(st.i, 2)
  st.replaced = "closed"
  eq(C.nextAction(st, true, true, 2, 30), "again")
  st.replaced = nil
  a, i = C.nextAction(st, true, true, 2, 30)
  eq(i, 1, "wraps")
  eq(C.nextAction({ i = 0, current = {}, owned = false, full = false }, true, true, 1, 0), "query", "not owned: never more")
  eq(C.nextAction({ i = 0, waiting = "browse", sentAt = 0 }, true, true, 1, 1), "query", "only a page wait blocks")
  eq(C.nextAction({ i = 0, owned = true, full = false }, true, true, 1, 0), "query", "no current search")
end)

T("plate fixture: shape, and the pure rules reproduce the hand-computed Plate totals", function()
  local fx = dofile(root .. "/tests/fixtures/plate_items.lua")
  eq(fx.today, 20783); eq(#fx.items, 50); eq(#fx.seen, 44); eq(fx.inject.price, 26969); eq(fx.suffixIds[14333], "of the Defender")
  local plate = {}
  for _, name in pairs(fx.suffixIds) do plate[name] = true end
  for _, mode in ipairs({ "req", "ilvl" }) do -- ilvl: every required level unknown, the item-level fallback
    local function lv(it) return { req = mode == "req" and it.req or nil, ilvl = it.ilvl } end
    local stars, hollow, priced, rows, lofty = {}, 0, 0, 0, nil
    for _, it in ipairs(fx.items) do
      eq(it.class == 4 and it.sub == 4 and it.q == 2, true, it.name)
      local pts = C.decode(it.h)
      if it.req and it.req >= 45 and it.req <= 60 and pts[#pts] and pts[#pts].d == fx.today then
        local list = {}
        for _, x in ipairs(it.listed or { it.exact }) do list[#list + 1] = { x[1], x[2] } end
        if it.id == fx.inject.id then list[#list + 1] = { fx.suffixIds[fx.inject.suffix], fx.inject.price } end
        for _, r in ipairs(list) do
          if plate[r[1]] then
            local sim = {}
            for _, m in ipairs(fx.items) do
              if m.id ~= it.id and m.inv == it.inv and C.near(lv(it), lv(m), 3) then sim[#sim + 1] = C.usual(m.h, fx.today, {}) end
            end
            local f = C.fair({ own = C.ownLayer(it.h, fx.today, {}, r[2]), sim = sim })
            local v = C.verdict(r[2], f, PLATE, { cut = 0.05, deposit = it.vendor and math.floor(it.vendor * 0.2) or 1 })
            rows, priced = rows + 1, priced + (f.v and 1 or 0)
            if v.star == "full" then stars[#stars + 1] = r[2] elseif v.star == "hollow" then hollow = hollow + 1 end
            if r[2] == fx.inject.price then lofty = { f = f, v = v } end
          end
        end
      end
    end
    table.sort(stars)
    eq(rows, 24, mode .. " rows"); eq(priced, 23, mode .. " priced"); eq(hollow, 3, mode .. " hollow")
    eq(table.concat(stars, ","), "9212,9288,12200,12500,20000,21500,26969,28500,29900", mode .. " stars")
    eq(lofty.f.v, 69900); eq(lofty.f.wm, 4); eq(lofty.f.wo, 3); eq(lofty.v.profit, 36902); eq(lofty.v.pct, 39)
  end
end)

-- v2 phase 2a: data and model ----------------------------------------------------------------------
local function tk(p, b) return p * 4 + b end -- a snapshot token's number

local function dump(x) -- a table as a string with sorted keys, to compare whole tables
  if type(x) ~= "table" then return tostring(x) end
  local keys, out = {}, {}
  for k in pairs(x) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. dump(x[k]) end
  return "{" .. table.concat(out, ",") .. "}"
end

T("2a codec: 4-8 fields read (missing = 0), 3 or 9 rejected; trailing zeros dropped, never under 4 fields", function()
  local p = C.decode("5:1:2:3")[1]
  eq(p.d, 5); eq(p.min, 1); eq(p.med, 2); eq(p.n, 3); eq(p.s, 0); eq(p.early, 0); eq(p.late, 0); eq(p.new, 0)
  eq(C.decode("5:1:2:3:4")[1].s, 4); eq(C.decode("5:1:2:3:4")[1].early, 0)
  local p7 = C.decode("5:1:2:3:4:5:6")[1]
  eq(p7.early, 5); eq(p7.late, 6); eq(p7.new, 0)
  eq(C.decode("5:1:2:3:4:5:6:7")[1].new, 7)
  eq(#C.decode("5:1:2"), 0, "3 fields"); eq(#C.decode("5:1:2:3:4:5:6:7:8"), 0, "9 fields")
  eq(#C.decode("5:1::3"), 0, "an empty field"); eq(#C.decode("5:1:x:3"), 0, "a non-number")
  eq(#C.decode("5:1:2;6:1:2:3"), 1, "a bad point is skipped, the rest kept")
  eq(C.encode({ pt(5, 0, 0, 0, 0) }), "5:0:0:0", "never under 4 fields")
  eq(C.encode({ pt(5, 1, 2, 3, 0, 1) }), "5:1:2:3:0:1", "an inner 0 stays")
  eq(C.encode({ pt(5, 1, 2, 3, 0, 0, 0, 9) }), "5:1:2:3:0:0:0:9")
  eq(C.encode({ { d = 5, min = 1, med = 2, n = 3 } }), "5:1:2:3", "missing fields are 0")
  local old = "20782:24500:62100:3:0:0:0:0;20783:62100:93972:2:0:1:0:0"
  local trimmed = C.encode(C.decode(old))
  eq(trimmed, "20782:24500:62100:3;20783:62100:93972:2:0:1", "an old 8-field string re-encodes trimmed")
  eq(dump(C.decode(trimmed)), dump(C.decode(old)), "to the same points")
end)

T("2a codec: commitDay on trimmed strings (same-day merge, a new day, the keepDays cut)", function()
  local s = C.commitDay("10:100:120:5", { min = 90, med = 110, n = 6, s = 0 }, 10, 3)
  eq(s, "10:90:110:6", "same day merged, still trimmed")
  s = C.commitDay(s, { min = 80, med = 85, n = 2, s = 0, early = 1 }, 11, 3)
  eq(s, "10:90:110:6;11:80:85:2:0:1", "a new day")
  eq(C.commitDay(s, { min = 70, med = 70, n = 1, s = 0 }, 13, 3), "11:80:85:2:0:1;13:70:70:1", "day 10 is past 3 days on 13")
end)

T("2a trimHistory: variant keys gone, pet keys kept, trimmed, pruned to keepDays, idempotent", function()
  local v = "20782:24500:62100:3:0:0:0:0;20783:62100:93972:2:0:0:0:0"
  eq(C.trimHistory("14928:b12753", "20783:64500:107945:1:0:0:0:0", 20784, 14), nil, "a variant key")
  eq(C.trimHistory("15420:s1017", v, 20784, 14), nil)
  eq(C.trimHistory("14928", v, 20784, 14), "20782:24500:62100:3;20783:62100:93972:2", "the Lofty base key")
  eq(C.trimHistory("p:1234", "20783:500:600:2:0:0:0:0", 20784, 14), "20783:500:600:2", "a pet key is a base key")
  eq(C.trimHistory("14928", v, 20795, 14), "20782:24500:62100:3;20783:62100:93972:2", "today - 13 kept")
  eq(C.trimHistory("14928", v, 20796, 14), "20783:62100:93972:2", "today - 14 dropped")
  eq(C.trimHistory("14928", v, 20797, 14), nil, "no point left")
  eq(C.trimHistory("1", "", 20784, 14), nil)
  local once = C.trimHistory("14928", v, 20784, 14)
  eq(C.trimHistory("14928", once, 20784, 14), once, "idempotent")
  eq(C.isVariantKey("14928:b12753"), true); eq(C.isVariantKey("14928"), false); eq(C.isVariantKey("p:1234"), false)
end)

T("2a bandOf: replicate time-left 1-4 to bands 0-3, anything else 0; BAND_MIN", function()
  eq(C.bandOf(1), 0); eq(C.bandOf(2), 1); eq(C.bandOf(3), 2); eq(C.bandOf(4), 3)
  eq(C.bandOf(0), 0); eq(C.bandOf(5), 0); eq(C.bandOf(nil), 0)
  eq(C.BAND_MIN[0], 0); eq(C.BAND_MIN[1], 1800); eq(C.BAND_MIN[2], 7200); eq(C.BAND_MIN[3], 43200)
end)

T("2a snapshot codec: base 36 round trips, token lengths, group 0 first, tokens sorted", function()
  eq(C.b36(0), "0"); eq(C.b36(35), "z"); eq(C.b36(36), "10")
  for _, p in ipairs({ 1, 11663, 11664, 419903, 419904, 15116543, 15116544, 2 ^ 40 }) do
    for b = 0, 3 do
      local x = C.snapDecode("0=" .. C.b36(tk(p, b)))["0"][1]
      eq(x, tk(p, b), p .. " band " .. b); eq(math.floor(x / 4), p); eq(x % 4, b)
    end
  end
  eq(#C.b36(tk(11663, 3)), 3); eq(#C.b36(tk(11664, 0)), 4); eq(#C.b36(tk(419903, 3)), 4); eq(#C.b36(tk(419904, 0)), 5)
  eq(#C.b36(tk(15116543, 3)), 5)
  local s = C.snapEncode({ b12753 = { tk(107945, 3) }, ["0"] = { tk(4000, 1), tk(3798, 2), tk(4000, 1) },
    b12728 = { tk(80000, 3) }, s5 = {} })
  eq(s, "0=bq2,cch,cch;b12728=6uwz;b12753=995z", "group 0 first, then string order; tokens ascending; no empty group")
  local d = C.snapDecode(s)
  eq(#d["0"], 3); eq(d["0"][1], tk(3798, 2)); eq(d["0"][3], tk(4000, 1)); eq(d.s5, nil)
  eq(C.snapEncode(d), s, "decode then encode: the same string")
  local lofty = C.snapDecode("b12728=6uwz;b12753=995z")
  eq(lofty.b12728[1], tk(80000, 3)); eq(lofty.b12753[1], tk(107945, 3)); eq(lofty["0"], nil)
  eq(next(C.snapDecode(nil)), nil); eq(next(C.snapDecode("")), nil); eq(C.snapEncode({}), "")
  eq(table.concat(C.snapPrices(s), ","), "3798,4000,4000,80000,107945"); eq(#C.snapPrices(nil), 0)
  eq(C.snapDecode(C.snapEncode({ ["s1017:b12345"] = { 400 } }))["s1017:b12345"][1], 400, "a group with a colon")
end)

T("2a snapFresh: a snapshot weighs layer 2 while its day is within 3 days", function()
  local t = 20783 * 86400 + 100
  eq(C.snapFresh({ t = t }, 20785), true, "today - 2"); eq(C.snapFresh({ t = t }, 20786), false, "today - 3")
  eq(C.snapFresh(nil, 20783), false)
end)

T("2a snapDiff: identical scans, band windows with the 60 s margin, late", function()
  local s = { ["0"] = { tk(5000, 3), tk(6000, 1) }, b1 = { tk(7000, 2) } }
  local same = C.snapDiff(s, s, 600, {})
  eq(same.early + same.late + same.new + #same.sales, 0, "identical scans: nothing")
  local function sold(band, gap) return C.snapDiff({ ["0"] = { tk(10000, band) } }, {}, gap, {}).early end
  eq(sold(1, 1739), 1, "Medium"); eq(sold(1, 1740), 0)
  eq(sold(2, 7139), 1, "Long"); eq(sold(2, 7140), 0)
  eq(sold(3, 43139), 1, "Very long"); eq(sold(3, 43140), 0)
  eq(sold(0, 0), 0, "Short: never sold")
  local late = C.snapDiff({ ["0"] = { tk(10000, 0) } }, {}, 1800, {})
  eq(late.late, 1); eq(late.early, 0)
  eq(C.snapDiff({ ["0"] = { tk(10000, 0) } }, {}, 1801, {}).late, 0, "late within 30 min only")
  eq(C.snapDiff({ ["0"] = { tk(10000, 2) } }, {}, 7200, {}).late, 0, "late is band 0 only")
  eq(C.snapDiff({ ["0"] = { tk(10000, 1) } }, {}, 1740, {}).late, 0, "a band-1 vanish within 30 min (not sold) is not late")
  local one = C.snapDiff({ b9 = { tk(26969, 3) } }, {}, 3600, {})
  eq(#one.sales, 1); eq(one.sales[1].p, 26969); eq(one.sales[1].g, "b9")
end)

T("2a snapDiff: band-aware matching, a band that rose, the relist guard per group, new listings", function()
  local d = C.snapDiff({ ["0"] = { tk(10000, 3), tk(10000, 1) } }, { ["0"] = { tk(10000, 3) } }, 3600, {})
  eq(d.early, 0, "the band-1 listing vanished: no sale at a 1 h gap"); eq(d.new, 0)
  local up = C.snapDiff({ ["0"] = { tk(10000, 1) } }, { ["0"] = { tk(10000, 3) } }, 600, {})
  eq(up.new, 1, "a band never rises: a new listing"); eq(up.early, 0, "so the old one is a relist")
  local g = C.snapDiff({ A = { tk(5000, 3) }, B = { tk(6000, 3) } }, { B = { tk(5900, 3) } }, 3600, {})
  eq(g.early, 1, "A sold; B relisted at another price"); eq(g.sales[1].g, "A"); eq(g.sales[1].p, 5000); eq(g.new, 1)
  local n = C.snapDiff({ ["0"] = { tk(5000, 3) } }, { ["0"] = { tk(5000, 3), tk(5000, 3), tk(7000, 1) }, C = { tk(1, 0) } },
    600, {})
  eq(n.new, 3, "every unmatched new listing counts")
end)

T("2a snapDiff: your own listings matched by price, each ask consumed once", function()
  local mine = { 26969 }
  eq(C.snapDiff({ ["0"] = { tk(26969, 3) } }, {}, 3600, mine).early, 0); eq(#mine, 0, "consumed")
  eq(C.snapDiff({ ["0"] = { tk(26969, 3) } }, {}, 3600, { 26970 }).early, 1, "another price is a sale")
  eq(C.snapDiff({ ["0"] = { tk(26969, 3), tk(26969, 3) } }, {}, 3600, { 26969 }).early, 1, "two vanished, one yours")
  eq(C.snapDiff({ ["0"] = { tk(26969, 3) } }, {}, 3600, nil).early, 1, "mine nil")
end)

T("2a sales: the 10 newest, 14 days, group 0 without its part, oldest first", function()
  local s
  for i = 1, 12 do s = C.salesPush(s, 100 + math.floor((i - 1) / 4), { { p = i * 100, g = i % 2 == 0 and "b1" or "0" } }) end
  local l = C.salesList(s, 102)
  eq(#l, 10); eq(l[1].p, 300); eq(l[1].d, 100); eq(l[1].g, "0"); eq(l[10].p, 1200); eq(l[10].d, 102); eq(l[10].g, "b1")
  eq(s:find("100:300,100:400:b1,", 1, true), 1, "group 0 written without :group")
  eq(C.salesPush("86:5,87:6:b2", 100, {}), "87:6:b2", "14 days old dropped, 13 kept"); eq(#C.salesList("86:5,87:6:b2", 100), 1)
  eq(C.salesPush(nil, 100, {}), ""); eq(#C.salesList(nil, 100), 0)
  eq(C.salesPush("", 100, { { p = 26969, g = "b12754" }, { p = 4000 } }), "100:26969:b12754,100:4000", "adds in order")
  eq(C.salesList("100:5:s1017:b12345", 100)[1].g, "s1017:b12345", "a group with a colon")
  eq(C.salesPush("", 100, { { p = 3000000000, g = "0" } }), "100:3000000000", "2^31+ copper")
end)

T("2a sfxFactor: 10+ samples, their median, clamped 0.25-4, 2 decimals", function()
  eq(C.sfxFactor(same(9, 1.5)), nil, "9 samples"); eq(C.sfxFactor(same(10, 1.5)), 1.5, "10")
  eq(C.sfxFactor({ 1, 1, 1, 1, 1.2, 1.4, 2, 2, 2, 2 }), 1.3, "even count: the middle two's mean, not floored")
  eq(C.sfxFactor(same(10, 0.2)), 0.25); eq(C.sfxFactor(same(10, 5)), 4)
  eq(C.sfxFactor(same(11, 1.23456)), 1.23); eq(C.sfxFactor(same(11, 1.2351)), 1.24); eq(C.sfxFactor({}), nil)
end)

T("2a sfxSamples: per suffix name over the item's median; 2+ names; group 0 and unknown groups left out", function()
  local names = { b12753 = "of the Champion", b12755 = "of the Knight", b12748 = "of the Physician", b12911 = "of the Physician" }
  local function nameOf(g) return names[g] end
  local s = C.sfxSamples({ ["0"] = { tk(50000, 3) }, b12753 = { tk(60000, 3), tk(80000, 1) }, b12755 = { tk(150000, 3) },
    b99 = { tk(1, 3) } }, 100000, nameOf)
  near(s["of the Champion"], 0.7); near(s["of the Knight"], 1.5)
  local n = 0
  for _ in pairs(s) do n = n + 1 end
  eq(n, 2, "no sample for group 0 or an unnamed group")
  eq(next(C.sfxSamples({ ["0"] = { tk(50000, 3) }, b12755 = { tk(150000, 3) } }, 100000, nameOf)), nil, "one named group")
  eq(next(C.sfxSamples({ b12748 = { tk(90000, 3) }, b12911 = { tk(110000, 3) } }, 100000, nameOf)), nil, "two groups, one name")
  local p = C.sfxSamples({ b12748 = { tk(90000, 3) }, b12911 = { tk(110000, 3) }, b12755 = { tk(200000, 3) } }, 110000, nameOf)
  near(p["of the Physician"], 100000 / 110000, 1e-12, "one name's groups pooled"); near(p["of the Knight"], 200000 / 110000)
  eq(next(C.sfxSamples({ b12753 = { tk(1, 3) }, b12755 = { tk(2, 3) } }, nil, nameOf)), nil, "no median")
end)

T("2a ownLayer from the snapshot: own asks and the judged price removed by price, >= 3, cap 10", function()
  local L3 = { 62100, 64500, 70000 }
  local o = C.ownLayer(LOFTY_H, 20783, {}, 26969, L3)
  eq(o.n, 3); eq(o.w, 3); eq(o.v, 63300); eq(table.concat(o.list, ","), "62100,64500,70000"); eq(#L3, 3, "listed unchanged")
  local j = C.ownLayer(LOFTY_H, 20783, {}, 62100, L3)
  eq(j.n, 2, "the judged listing was in the last scan"); eq(j.w, 0); eq(table.concat(j.list, ","), "64500,70000")
  eq(C.ownLayer(LOFTY_H, 20783, { 64500 }, 26969, L3).n, 2, "an open post at a listed price")
  eq(C.ownLayer(LOFTY_H, 20783, { 12345 }, 26969, L3).n, 3, "an ask not listed removes nothing")
  eq(C.ownLayer(LOFTY_H, 20783, { 62100 }, 62100, L3).n, 2, "one listing is removed once")
  local twelve = {}
  for i = 1, 12 do twelve[i] = 60000 + i end
  eq(C.ownLayer(LOFTY_H, 20783, {}, nil, twelve).w, 10, "cap 10"); eq(C.ownLayer(LOFTY_H, 20783, {}, nil, twelve).n, 12)
  local e = C.ownLayer(LOFTY_H, 20783, {}, 26969, {})
  eq(e.n, 0); eq(e.w, 0); eq(#e.list, 0)
  local p1 = C.ownLayer(LOFTY_H, 20783, {}, 26969)
  eq(p1.n, 3, "listed nil: phase 1's rule"); eq(p1.list, nil)
  eq(C.ownLayer(C.encode({ pt(100, 10, 500, 25, 0) }), 100, {}, nil, { 500, 600 }).w, 0, "the snapshot, not the day count")
  eq(C.ownLayer(C.encode({ pt(100, 10, 500, 2, 0) }), 100, {}, nil, { 500, 600, 700 }).w, 3)
end)

T("2a fair: T per listing (p25 / p75), vary through own listings only, the suffix factor", function()
  local own3 = C.ownLayer(LOFTY_H, 20783, {}, 26969, { 62100, 64500, 70000 })
  local f = C.fair({ own = own3, sim = LOFTY_SIM })
  eq(f.v, 69900); eq(f.w, 7); eq(f.ev, "Some"); eq(f.vary, nil); eq(f.p25, 62100); eq(f.p75, 79900); eq(f.factor, nil)
  local p1 = loftyFair()
  eq(p1.p25, 64500, "without a snapshot: phase 1's T (similar + own newest median)"); eq(p1.p75, 79900); eq(p1.v, 69900)
  eq(C.fair({ own = own(6), sales = { 90000 } }).p25, nil, "T under 3 values")
  local wide = { v = 1000, n = 4, w = 4, med = 1000, has = true, list = { 1000, 5000, 5000, 5000 } }
  local sv = C.fair({ own = wide, sim = { 1000, 1000, 1000 } })
  eq(sv.vary, true, "own listings widen T"); eq(sv.p25, 1000); eq(sv.p75, 5000)
  wide.list = nil
  eq(C.fair({ own = wide, sim = { 1000, 1000, 1000 } }).vary, nil, "the own median alone doesn't")
  local fx = C.fair({ own = own3, sim = LOFTY_SIM, factor = 1.56 })
  eq(fx.v, 109100, "floor(69,957.1 x 1.56) in whole silver"); eq(fx.factor, 1.56); eq(fx.ev, "Some"); eq(fx.w, 7)
  eq(fx.p75, 79900, "T unscaled")
  eq(C.fair({ own = own(3, 10000), scan = { 5000, 5000 }, factor = 4 }).ns, 2, "the snipe test uses the unscaled layers")
  local tiny = C.fair({ sales = { 300 }, factor = 0.25 })
  eq(tiny.v, nil, "75 copper: no price"); eq(tiny.why, "none"); eq(C.fair({ sales = { 400 }, factor = 0.25 }).v, 100)
end)

T("2a upkeep: the migration of an old-format db, the daily prune, idempotent", function()
  local db = {
    v = 1,
    h = {
      F = {
        ["14928"] = "20782:24500:62100:3:0:0:0:0;20783:62100:93972:2:0:0:0:0",
        ["14928:b12753"] = "20783:64500:107945:1:0:0:0:0",
        ["10169:s1017:b12755"] = "20783:1:1:1:0:0:0:0",
        ["p:1234"] = "20783:500:600:2:0:1:0:0",
        ["9999"] = "20760:1:1:1:0:0:0:0",
      },
      G = { ["3842"] = "20783:4000:4000:1:0:0:0:0" },
    },
    sold = { F = { ["7414:b12718"] = "9000", ["3842"] = "4000,4100", ["p:7"] = "500" }, G = {} },
    hours = { F = { [20783] = { m = "x" } }, G = {} },
    snap = { F = { t = 20783 * 86400, n = 1, u = "", i = {} }, G = { t = 20780 * 86400, n = 1, u = "", i = {} } },
  }
  C.upkeep(db, 20784, 14)
  eq(db.v, 2); eq(db.pruned, 20784); eq(db.sold, nil, "db.sold removed")
  local keys = {}
  for k in pairs(db.h.F) do keys[#keys + 1] = k end
  table.sort(keys)
  eq(table.concat(keys, " "), "14928 p:1234", "base keys only; a history with no point left removed")
  eq(db.h.F["14928"], "20782:24500:62100:3;20783:62100:93972:2"); eq(db.h.F["p:1234"], "20783:500:600:2:0:1")
  eq(db.h.G["3842"], "20783:4000:4000:1")
  eq(db.sales.F["7414"], "20784:9000:b12718"); eq(db.sales.F["3842"], "20784:4000,20784:4100")
  eq(db.sales.F["p:7"], "20784:500"); eq(next(db.sales.G), nil)
  eq(db.hours.F[20783].m, "x", "hours unchanged")
  eq(db.snap.F.n, 1, "a fresh snapshot kept"); eq(db.snap.G, nil, "one older than 3 days removed")
  local before = dump(db)
  C.upkeep(db, 20784, 14)
  eq(dump(db), before, "a second run changes nothing")
  C.upkeep(db, 20796, 14)
  eq(db.h.F["14928"], "20783:62100:93972:2"); eq(db.sales.F["7414"], "20784:9000:b12718"); eq(db.snap.F, nil)
  C.upkeep(db, 20798, 14)
  eq(db.h.F["14928"], nil); eq(db.sales.F["7414"], nil, "a sale 14 days old")
  local cap = C.soldToSales({ ["5:b1"] = "1,2,3,4,5,6,7,8", ["5:b2"] = "9,10,11,12" }, { ["5"] = "20780:99" }, 20784)
  local l = C.salesList(cap["5"], 20784)
  eq(#l, 10, "10 per item"); eq(l[1].p, 3); eq(l[1].g, "b1"); eq(l[10].p, 12); eq(l[10].g, "b2")
end)

T("money: table, price, exact and signed text (phase 2b 4.4)", function()
  local cases = {
    table = { { 1190000, "119g" }, { 69900, "6g 99s" }, { 9288, "92s 88c" }, { 5, "5c" }, { 15025330, "1,502g" },
      { 1000000, "100g" }, { 999999, "99g 99s" }, { 9000, "90s 00c" } },
    price = { { 26969, "2g 69s 69c" }, { 129950, "12g 99s 50c" }, { 9000, "90s 00c" }, { 69900, "6g 99s" }, { 1190099, "119g" }, { 7, "7c" } },
    exact = { { 40000, "4g 00s 00c" }, { 60005, "6g 00s 05c" }, { 0, "0c" }, { 9288, "92s 88c" }, { 5, "5c" },
      { 15025330, "1,502g 53s 30c" } },
    signed = { { 36902, "+3g 69s" }, { 9400, "+94s" }, { 8690, "+86s 90c" }, { -12400, "-1g 24s" }, { 0, "+0s" },
      { 1199500, "+119g 95s" }, { 5, "+5c" }, { -9400, "-94s" } },
  }
  for mode, list in pairs(cases) do
    for _, c in ipairs(list) do eq(C.moneyText(c[1], mode), c[2], mode .. " " .. c[1]) end
  end
  local sign, parts = C.money(-26969, "exact")
  eq(sign, "-"); eq(#parts, 3); eq(parts[1][1] .. parts[1][2] .. parts[2][1] .. parts[3][2], "2g69c", "{ n, unit } parts")
  eq((C.money(5, "table")), "", "no sign outside signed")
end)

T("sizes: 654 x size against the room, <=", function()
  local function s(room) local t = C.sizes(room); return tostring(t[1]) .. tostring(t[2]) .. tostring(t[3]) end
  eq(s(1096), "truetruetrue", "UI scale 0.64 docked")
  eq(s(664), "truefalsefalse", "UI scale 1.0 docked")
  eq(s(654), "truefalsefalse", "exactly 654")
  eq(s(653), "falsefalsefalse")
  eq(s(850.2), "truetruetrue", "654 x 1.3")
  eq(s(752.1), "truetruefalse", "654 x 1.15")
  eq(#C.SIZES, 3); eq(C.SIZES[2], 1.15)
end)

T("flow: wraps exactly at maxW; the gap only between items", function()
  local f = C.flow({ 40, 50, 30, 100 }, 100, 10)
  eq(f[1].row .. ":" .. f[1].x, "1:0"); eq(f[2].row .. ":" .. f[2].x, "1:50")
  eq(f[3].row .. ":" .. f[3].x, "2:0", "40 + 10 + 50 + 10 + 30 = 140 > 100")
  eq(f[4].row .. ":" .. f[4].x, "3:0", "30 + 10 + 100 > 100")
  f = C.flow({ 45, 45 }, 100, 10)
  eq(f[2].row, 1, "45 + 10 + 45 = 100 fits")
  f = C.flow({ 45, 46 }, 100, 10)
  eq(f[2].row, 2, "101 wraps")
  f = C.flow({ 150, 20 }, 100, 10)
  eq(f[1].row .. ":" .. f[1].x, "1:0", "an item wider than maxW still starts a row"); eq(f[2].row, 2)
end)

T("ruler: the Lofty example; ends, zones, ticks", function()
  local r = C.ruler(26969, { v = 69900, lo = 50000, hi = 100000, p25 = 62100, p75 = 79900 }, 440)
  eq(r.lo, 23300); eq(r.hi, 103700)
  local z = {}
  for i, x in ipairs(r.zones) do z[i] = x[1] .. "," .. x[2] .. "," .. x[3] end
  eq(table.concat(z, " "), "0,64,1 64,179,2 179,293,3 293,440,4")
  eq(r.fair, 255); eq(r.price, 20); eq(r.t1, 212); eq(r.t2, 310)
  eq(C.ruler(26969, { ev = "Some" }, 440), nil, "no fair value")
  eq(C.ruler(26969, nil, 440), nil)
  r = C.ruler(200000, { v = 100000 }, 440) -- above v * 1.5: the right end widens to the price
  eq(r.lo, 42500, "v / 2 less 5% of the span"); eq(r.hi, 207500); eq(r.price, 420, "5% in from the right end")
  eq(r.zones[#r.zones][3], 5, "Very high shown"); eq(r.zones[#r.zones][2], 440, "zones end at W")
  eq(r.t1, nil, "no p25: no bracket"); eq(r.t2, nil)
  for _, x in ipairs(r.zones) do assert(x[1] >= 0 and x[2] <= 440 and x[2] > x[1], "zones inside the ends") end
  r = C.ruler(100, { v = 100000, lo = 90000 }, 440)
  eq(r.lo, 0, "never below 0"); eq(r.zones[1][1], 0)
  r = C.ruler(5000, { v = 5000, lo = 5000, hi = 5000 }, 440)
  assert(r.hi > r.lo, "a zero span still has width")
  r = C.ruler(20000, { v = 20000, lo = 11000, hi = 30000 }, 440) -- the left end lands on 50% of fair: Very low is 0 px wide
  eq(r.lo, 10000)
  eq(r.zones[1][3], 2, "no 0 px Very low zone"); eq(r.zones[1][1], 0)
  for _, x in ipairs(r.zones) do assert(x[2] > x[1], "every zone wider than 0: " .. x[1] .. "," .. x[2] .. "," .. x[3]) end
end)

-- phase 2b: searches in words, the editor's slots, the detail strip's layers ---------------------------------
local function plateSearch(t)
  local s = { name = "Plate", text = "", classes = { 4, { class = 4, sub = 4 } }, qualities = { 2, 3, 4 }, minLevel = 45, maxLevel = 60,
    maxPct = 0.7, minProfit = 10000, suffixes = { "of the Champion", "of the Defender", "of the Knight", "of the Physician" } }
  for _, inv in ipairs({ 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12, 23 }) do s.classes[#s.classes + 1] = { class = 4, inv = inv } end
  for k, v in pairs(t or {}) do s[k] = v end
  return s
end

T("editorSlots: the union of the types' slots, in the editor's order, no duplicates", function()
  local function names(types)
    local t = {}
    for i, x in ipairs(C.editorSlots(types)) do t[i] = C.SLOT_NAMES[x] end
    return table.concat(t, ",")
  end
  eq(names({ 4 }), "Head,Shoulder,Chest,Wrist,Hands,Waist,Legs,Feet", "Plate: the 8 body slots")
  eq(names({ 1 }), "Head,Shoulder,Back,Chest,Wrist,Hands,Waist,Legs,Feet", "Cloth adds Back")
  eq(names({ 0 }), "Head,Neck,Finger,Trinket,Off-hand", "Jewelry & other")
  eq(names({ 6 }), "", "Shields: none")
  eq(names({ 1, 4 }), "Head,Shoulder,Back,Chest,Wrist,Hands,Waist,Legs,Feet", "Cloth + Plate: 9, once each")
  eq(#C.editorSlots({ 1, 2, 3, 4, 6, 0 }), 13, "all armor: 13")
end)

T("searchParts: types beside the plain 4, valid slots, old impossible ones, kept entries", function()
  local p = C.searchParts(plateSearch())
  eq(p.armor, true); eq(table.concat(p.types, ","), "4"); eq(#p.valid, 8); eq(#p.slots, 8)
  eq(table.concat(p.dropped, ","), "2,16,11,12,23", "Neck, Back, Finger, Trinket, Off-hand never match Plate")
  p = C.searchParts({ classes = { 4 } })
  eq(#p.types, 6, "the plain 4 alone: all six armor types"); eq(#p.slots, 0)
  p = C.searchParts({ classes = { { class = 4, sub = 4 }, 2, { class = 2, sub = 7 }, 17 } })
  eq(p.armor, nil, "no plain 4"); eq(#p.types, 0); eq(table.concat(p.classes, ","), "2")
  eq(#p.extra, 3, "a type without the plain 4, a weapon subclass and a pet class are kept as they are")
end)

T("searchSummary: the Plate sample, one suffix, none, Thin and Solid, no levels, one quality", function()
  eq(C.searchSummary(plateSearch()), "Plate armor, all 8 slots · Req. 45-60 · Uncommon+ · 4 suffixes · Deal: at most 70% of fair, 1g+ profit")
  eq(C.searchSummary(plateSearch({ suffixes = { "of the Bear" } })),
    "Plate armor, all 8 slots · Req. 45-60 · Uncommon+ · of the Bear · Deal: at most 70% of fair, 1g+ profit")
  eq(C.searchSummary(plateSearch({ suffixes = {}, minLevel = 0, maxLevel = 0, qualities = { 3 }, minEv = "Thin" })),
    "Plate armor, all 8 slots · Rare · Deal: at most 70% of fair, 1g+ profit, Thin counts")
  eq(C.searchSummary(plateSearch({ suffixes = {}, minLevel = 45, maxLevel = 0, qualities = { 2, 3 }, minEv = "Solid", minProfit = 15000 })),
    "Plate armor, all 8 slots · Req. 45+ · Uncommon, Rare · Deal: at most 70% of fair, 1g 50s+ profit, Solid only")
  local legs = { classes = { 4, { class = 4, sub = 4 }, { class = 4, inv = 7 }, { class = 4, inv = 5 } }, qualities = {}, suffixes = {},
    minLevel = 0, maxLevel = 0, maxPct = 0, minProfit = 0 }
  eq(C.searchSummary(legs), "Plate armor: Chest, Legs · Deal: under fair value, any profit")
  legs.classes = { 4, { class = 4, sub = 3 }, { class = 4, sub = 4 }, { class = 4, inv = 7 }, { class = 4, inv = 5 }, { class = 4, inv = 8 } }
  eq(C.searchSummary(legs), "Mail and Plate armor, 3 slots · Deal: under fair value, any profit")
  legs.classes = { 2 }
  eq(C.searchSummary(legs), "Weapons · Deal: under fair value, any profit")
  legs.classes = { 9, { class = 2, sub = 7 } }
  eq(C.searchSummary(legs), "Recipes and 1 more filter · Deal: under fair value, any profit")
  legs.classes = {}
  eq(C.searchSummary(legs), "Any item · Deal: under fair value, any profit")
end)

T("readBack: the Plate sample sentence and its parts", function()
  eq(C.readBack(plateSearch()), "This search asks the Auction House for Plate armor (all 8 slots), required level 45-60, Uncommon or better. "
    .. "QuickFlips then keeps items ending in of the Champion, of the Defender, of the Knight or of the Physician, and stars those "
    .. "priced at most 70% of fair value with at least 1g profit and Some evidence or better.")
  local s = plateSearch({ suffixes = {}, minLevel = 0, maxLevel = 0, qualities = { 2, 3 }, text = "Leg", uncollected = true, minProfit = 0,
    minEv = "Solid", classes = { 4, { class = 4, sub = 4 }, { class = 4, inv = 7 }, { class = 4, inv = 5 } } })
  eq(C.readBack(s), 'This search asks the Auction House for Plate armor (Chest and Legs), required level 1-60, Uncommon or Rare, with "Leg" '
    .. "in the name, appearances you haven't collected only. QuickFlips then keeps every suffix, and stars those priced at most 70% of "
    .. "fair value with any profit and Solid evidence.")
  s.noSlot, s.minEv, s.qualities = true, "Thin", { 4 }
  local t = C.readBack(s)
  assert(t:find("Plate armor (no slot picked yet)", 1, true), t)
  assert(t:find(", Epic,", 1, true), "one quality: its name")
  assert(t:find("Thin evidence or better.", 1, true), t)
  t = C.readBack(plateSearch({ suffixes = { "of the Bear", "of the Champion", "of the Defender", "of the Knight", "of the Physician" } }))
  assert(t:find("keeps items ending in any of your 5 suffixes, and", 1, true), "past 4 suffixes: the count, so it fits its lines: " .. t)
end)

T("fair: the detail strip's vm, vo, vs, lo and hi; none without their layers", function()
  local f = loftyFair()
  eq(f.vm, C.median(LOFTY_SIM), "the similar layer's median")
  eq(f.vo, C.ownLayer(LOFTY_H, 20783, {}, 26969).v, "the own layer's value")
  eq(f.vs, nil, "no sales")
  eq(f.lo, 50000, "T's smallest"); eq(f.hi, 100000, "T's largest")
  local s = C.fair({ sales = { 1000, 3000, 2000 } })
  eq(s.vs, 2000, "the sales' median"); eq(s.lo, nil, "empty T"); eq(s.hi, nil); eq(s.vm, nil)
end)

T("verdict: lost is the deposit lost at the sell-through", function()
  local f = { v = 100000, ev = "Some" }
  eq(C.verdict(50000, f, PLATE, { cut = 0.05, deposit = 2534, str = 0.5 }).lost, 2534, "posts 2: one deposit lost")
  eq(C.verdict(50000, f, PLATE, { cut = 0.05, deposit = 2534, str = 1 }).lost, 0, "sells every time")
  eq(C.verdict(50000, f, PLATE, { cut = 0.05, deposit = 2534 }).lost, 2534, "no sell-through: 0.5")
end)

-- Sell pricing (docs/V2_PHASE3_SPEC.md 6) -------------------------------------------------------------
local function listings(spec) -- { { prices, same, base }, ... } -> L
  local L = {}
  for _, g in ipairs(spec) do
    for _, p in ipairs(g[1]) do L[#L + 1] = { p = p, same = g[2], base = g[3] } end
  end
  return L
end
local function sell(fair, basis, L, more)
  local o = { fair = fair, basis = basis, L = L, markup = 1.25, cut = 0.05, vendor = 1500, copperOK = true }
  for k, v in pairs(more or {}) do o[k] = v end
  return C.sellPrice(o)
end
local LOFTY_L = listings({ { { 62100, 64500, 70000 }, false, true }, { { 18700, 22000, 70000, 70000, 75000, 79000 } },
  { { 25500, 79900, 79900, 95000 } }, { { 50000 } }, { { 100000 } } })

T("sell: sellRank counts every listing, yours included and before equal prices", function()
  local k, n, from = C.sellRank(LOFTY_L, 79800)
  eq(k, 12, "Lofty: 11 cheaper, cheap ones included"); eq(n, 16, "15 listings + yours"); eq(from, 18700)
  k, n, from = C.sellRank(listings({ { { 300, 200, 100, 200 } } }), 200)
  eq(k, 2, "ties: yours first"); eq(n, 5); eq(from, 100)
  k, n, from = C.sellRank({}, 5000)
  eq(k, 1); eq(n, 1); eq(from, nil)
end)

T("sell: sellMarkup is the median ask / fair from 10 flips, else the 1.25 default", function()
  local flips = {}
  for i = 1, 9 do flips[i] = { ask = 10000 + 1000 * i, fair = 10000 } end
  local m, n, def = C.sellMarkup(flips)
  eq(m, 1.25); eq(n, 9); eq(def, true, "9 flips: the default")
  flips[10] = { ask = 10000, fair = 10000 } -- ratios 1.0 .. 1.9
  m, n, def = C.sellMarkup(flips)
  eq(m, 1.45, "10 flips: the mean of the middle two"); eq(n, 10); eq(def, false)
  flips[11] = { ask = 20000, fair = 10000 }
  eq((C.sellMarkup(flips)), 1.5, "odd: the middle one")
  flips[12] = { ask = 5000 }; flips[13] = { ask = 5000, fair = 0 }; flips[14] = { fair = 10000 }; flips[15] = { ask = 0, fair = 10000 }
  m, n = C.sellMarkup(flips)
  eq(m, 1.5, "no ask, no fair, fair 0 and ask 0 skipped"); eq(n, 11)
  local r = {}
  for i = 1, 11 do r[i] = { ask = i == 6 and 12345 or (i < 6 and 10000 or 20000), fair = 10000 } end
  eq((C.sellMarkup(r)), 1.23, "2 decimals: 1.2345")
  r[6].ask = 12360
  eq((C.sellMarkup(r)), 1.24, "rounded: 1.236")
  eq((C.sellMarkup(nil)), 1.25)
end)

T("sell: lastSale is this key's newest sale in 14 days; sellUsual prefers it, else markup x fair to the silver", function()
  local now = 2000000000
  local flips = {
    { key = "100:b1", ask = 120000, sellT = now - 3 * 86400 },
    { key = "100:b1", ask = 129900, sellT = now - 86400 },
    { key = "100:b2", ask = 150000, sellT = now }, -- another suffix, newer
    { key = "100:b1", ask = 99999, sellT = now - 14 * 86400 - 1 },
    { key = "100:b1", ask = 88888, sellT = now - 14 * 86400 },
    { key = "100:b1", sellT = now }, -- no ask
  }
  local ask, n = C.lastSale(flips, "100:b1", now)
  eq(ask, 129900, "the newest of this key"); eq(n, 3, "14 days exactly counts, a second more doesn't")
  ask, n = C.lastSale(flips, "100:b3", now)
  eq(ask, nil, "another suffix's sale is never used"); eq(n, 0)
  eq((C.lastSale({ { ask = 5 , sellT = now } }, nil, now)), nil, "no key matches nothing")
  local p, why = C.sellUsual(129900, 117900, 1.25)
  eq(p, 129900); eq(why, "last")
  p, why = C.sellUsual(nil, 69900, 1.25)
  eq(p, 87300, "87,375 floored to the silver"); eq(why, "markup")
  eq((C.sellUsual(nil, 10000, 1.13)), 11300, "float noise: 10000 x 1.13")
  eq((C.sellUsual(nil, nil, 1.25)), nil)
end)

T("sell: sellPrice on the Sell mockup's rows (6.4)", function()
  local r = sell(69900, 26969, LOFTY_L)
  eq(r.usual, 87300); eq(r.usualWhy, "markup")
  eq(r.cheap, 3); eq(r.cheapUnder, 34950); eq(r.counted, 12)
  eq(r.cap, 79900); eq(r.target, 79800); eq(r.price, 79800, "Lofty 7g 98s")
  eq(r.capped, true); eq(r.fairFloor, false); eq(r.rival, nil); eq(r.quick, 62000); eq(r.step, nil)
  eq(r.held, false); eq(r.floor, 28389)
  eq(C.sellRank(LOFTY_L, r.price), 12, "12th of 16")
  eq(C.sellRank(LOFTY_L, r.usual), 14, "Your usual would be 14th")

  local CL = listings({ { { 125000, 57500, 27500, 225600 }, false, true } })
  r = sell(117900, 56000, CL, { last = 129900 })
  eq(r.usual, 129900); eq(r.usualWhy, "last"); eq(r.cheap, 2); eq(r.counted, 2)
  eq(r.cap, nil, "S = 2 < 3: no cap"); eq(r.capped, nil); eq(r.price, 129900, "Commander's 12g 99s")
  local k, n, from = C.sellRank(CL, r.price)
  eq(k, 4); eq(n, 5); eq(from, 27500)

  local EL = listings({ { { 60000 }, true, true }, { { 60000, 129900 }, false, true },
    { { 26600, 30000, 64200, 64200, 70000, 75000 } }, { { 40000, 40000, 45000 } } })
  r = sell(63400, 32500, EL)
  eq(r.usual, 79200); eq(r.cheap, 2); eq(r.cap, 70000); eq(r.rival, 60000); eq(r.target, 59900); eq(r.price, 59900, "Emerald 5g 99s")
  k, n, from = C.sellRank(EL, r.price)
  eq(k, 6); eq(n, 13); eq(from, 26600)

  local GP = { 11500, 12000, 13000 }
  for i = 1, 20 do GP[#GP + 1] = 14000 + 1000 * i end
  for _, p in ipairs({ 35000, 36000, 37000, 38000, 39000, 45000, 50000, 68900 }) do GP[#GP + 1] = p end
  local GL = listings({ { GP } })
  eq(#GL, 31)
  r = sell(28600, 40000, GL)
  eq(r.usual, 35700); eq(r.cheap, 3); eq(r.cheapUnder, 14300); eq(r.cap, 35000); eq(r.target, 34900)
  eq(r.held, true); eq(r.floor, 42106); eq(r.price, 42106, "Glorious held at 4g 21s 06c")
  k, n, from = C.sellRank(GL, r.price)
  eq(k, 29); eq(n, 32); eq(from, 11500)

  local HL = listings({ { { 45000, 52500 }, false, true } })
  r = sell(nil, 31000, HL)
  eq(r.step, 2); eq(r.cheapest, 45000); eq(r.price, 44900, "Hyperion Gauntlets 4g 49s"); eq(r.quick, nil); eq(r.fair, nil)
  eq(C.sellRank(HL, r.price), 1, "the cheapest of 3")

  local VL = listings({ { { 49900, 79900 }, false, true }, { { 21000, 22000, 23000, 24000, 25000, 26000, 28000, 30000, 32000,
    34000, 35000, 36000, 37000, 38000, 39000, 40000, 45000 } } })
  r = sell(51400, 20000, VL)
  eq(r.usual, 64200); eq(r.cheap, 5); eq(r.counted, 14); eq(r.cap, 40000)
  eq(r.price, 51400, "a cheap market never pushes below fair"); eq(r.capped, true); eq(r.fairFloor, true)
  k, n, from = C.sellRank(VL, r.price)
  eq(k, 19); eq(n, 20); eq(from, 21000)
end)

T("sell: the 3-in-4 cap, the cheap skip at half of fair, Quick and the same-suffix rival", function()
  local function t(L, more) return sell(10000, nil, listings(L), more) end -- usual 12,500
  eq(t({ { { 10000, 11000 } } }).price, 12500, "#S 2: usual stands")
  local r = t({ { { 10000, 11000, 12000 } } })
  eq(r.cap, 12000, "#S 3: the nearest-rank p75"); eq(r.price, 11900, "the cap applies, 1s under")
  eq(t({ { { 13000, 14000, 15000 } } }).price, 12500, "a cap above usual: usual"); eq(t({ { { 13000, 14000, 15000 } } }).capped, false)
  r = t({ { { 5000, 5000, 5000 } } })
  eq(r.cheap, 0, "exactly fair / 2 counts"); eq(r.price, 10000, "capped at fair, never under"); eq(r.fairFloor, true)
  r = t({ { { 4999, 4999, 4999 } } })
  eq(r.cheap, 3, "under fair / 2: cheap"); eq(r.counted, 0); eq(r.price, 12500, "nothing counted: usual")
  eq(C.sellRank(listings({ { { 4999, 4999, 4999 } } }), r.price), 4, "cheap ones still rank")
  -- Quick
  eq(t({ { { 8000 } } }).quick, 7900, "exactly 80% of fair: 1s under")
  eq(t({ { { 7999 } } }).quick, 10000, "under 80%: none, so fair")
  eq(t({ { { 12000 } } }).quick, 10000, "never above fair")
  eq(t({ { { 9000, 8500, 7000 } } }).quick, 8400, "the cheapest at 80% or more")
  -- the rival: same suffix, 80% of fair .. the target
  eq(t({ { { 12500 }, true } }).price, 12400, "a rival exactly at the target counts")
  eq(t({ { { 12600 }, true } }).rival, nil, "above the target: no rival")
  eq(t({ { { 7900 }, true } }).price, 12500, "79% of fair: no rival")
  eq(t({ { { 8000 }, true } }).price, 7900, "80% of fair: the rival, even under fair")
  eq(t({ { { 9000 }, false } }).price, 12500, "another suffix is never the rival")
  eq(t({ { { 11000, 9000 }, true } }).rival, 9000, "the cheapest rival")
  r = t({ { { 10000, 11000, 12000, 13000 } }, { { 10500 }, true } }) -- S 5: cap 12000, target 11900; rival 10500
  eq(r.cap, 12000); eq(r.rival, 10500); eq(r.price, 10400, "1s under the rival, under the capped target")
  r = t({ { { 10000, 11000, 12000 } }, { { 11500 }, true } }) -- S 4: cap 11500, target 11400; 11500 is above it
  eq(r.cap, 11500); eq(r.rival, nil); eq(r.price, 11400)
end)

T("sell: the no-fair fallback chain and the break-even floor", function()
  local r = sell(nil, nil, listings({ { { 30000 }, false, true }, { { 40000, 50000 } } }))
  eq(r.step, 1, "3 similar listings"); eq(r.target, 49900, "p75 of every listing - 1s"); eq(r.counted, 3)
  r = sell(nil, nil, listings({ { { 20000 } }, { { 45000 }, false, true } }))
  eq(r.step, 2); eq(r.cheapest, 45000, "the base item's own cheapest"); eq(r.price, 44900)
  r = sell(nil, 31000, listings({ { { 20000 } } }))
  eq(r.step, 3, "nothing of this item"); eq(r.price, 32632, "break-even"); eq(r.held, false)
  eq(sell(nil, nil, {}, { vendor = 6100 }).price, 6101, "no basis: vendor + 1c")
  eq(sell(nil, nil, {}, { vendor = false }).price, 1, "no vendor price: 1c")
  r = sell(nil, 60000, listings({ { { 45000, 52500 }, false, true } }))
  eq(r.step, 2); eq(r.held, true, "a fallback under break-even is held"); eq(r.price, 63158)
  r = sell(28600, 40000, listings({ { { 30000 } } }), { copperOK = false })
  eq(r.price, 42200, "no copper at this AH: rounded up, never under break-even")
  eq(sell(nil, nil, listings({ { { 45050 }, false, true } }), { copperOK = false }).price, 45000, "44,950 up to 45,000")
end)

T("sell: sellChoices floors every point; Quick and Fair need fair value, Your usual a source", function()
  local function names(c) local t = {} for i, x in ipairs(c) do t[i] = x[1] .. "=" .. x[2] end return table.concat(t, " ") end
  eq(names(C.sellChoices(sell(69900, 26969, LOFTY_L))), "quick=62000 fair=69900 suggested=79800 usual=87300")
  eq(names(C.sellChoices(sell(28600, 40000, listings({ { { 23000, 30000 } } })))),
    "quick=42106 fair=42106 suggested=42106 usual=42106", "all held at break-even")
  local HL = listings({ { { 45000, 52500 }, false, true } })
  eq(names(C.sellChoices(sell(nil, 31000, HL))), "suggested=44900", "no fair, no sale: the fallback only")
  eq(names(C.sellChoices(sell(nil, 31000, HL, { last = 50050 }))), "suggested=44900 usual=50050")
  eq(names(C.sellChoices(sell(nil, 31000, HL, { last = 50050, copperOK = false }))), "suggested=44900 usual=50100")
end)

-- Sell focus: which listings are yours and the nearby groups (docs/V2_SELL_FOCUS_SPEC.md 7, 15.2) ----------------
T("ownLayer with mine: the posts up at the scan leave listed in place of asks; the median skip keeps asks", function()
  local listed = { 30000, 43000, 52000, 69999, 79999 }
  local h = C.encode({ pt(100, 30000, 69999, 5, 0), pt(101, 30000, 43000, 5, 0) })
  eq(C.ownLayer(h, 101, {}, nil, listed).n, 5)
  eq(C.ownLayer(h, 101, {}, nil, listed, { 69999 }).n, 4, "your expired post's listing at the scan leaves")
  eq(C.ownLayer(h, 101, { 43000 }, nil, listed, { 69999 }).n, 4, "an open ask made after the scan no longer removes one")
  eq(C.ownLayer(h, 101, { 43000 }, nil, listed).n, 4, "mine nil: today's removal of asks")
  eq(C.ownLayer(h, 101, { 43000 }, nil, listed, {}).n, 4, "mine empty: today's removal of asks")
  eq(C.ownLayer(h, 101, {}, nil, listed, { 69999, 69999 }).n, 4, "each listing removed once")
  eq(C.ownLayer(h, 101, {}, 30000, listed, { 69999 }).n, 3, "the judged price still leaves")
  eq(C.ownLayer(h, 101, { 69999 }, nil, listed, { 43000 }).v, 43000, "the ask-median day is still skipped by asks")
  eq(C.ownLayer(h, 101, {}, nil, listed, { 69999 }).v, C.median({ 69999, 43000 }), "mine does not skip a median day")
  eq(#listed, 5, "listed unchanged")
end)

T("yoursAt / markYours: item, suffix part and unit price; one post marks one listing", function()
  local m = C.yoursAt({ { key = "14920:b12753", ask = 69999 }, { key = "14920:b12753", ask = 69999 },
    { key = "14920:b12759", ask = 79999 }, { key = "777", ask = 500 }, { key = "p:42", ask = 9 } })
  eq(table.concat(m[14920].prices, ","), "69999,69999,79999"); eq(m[14920].at["b12753:69999"], 2)
  eq(m[14920].at["b12759:79999"], 1); eq(m[777].at["0:500"], 1, "no suffix: part 0"); eq(m[42], nil, "a pet key has no item")
  local function L(...)
    local out = {}
    for i, e in ipairs({ ... }) do out[i] = { id = e[1], part = e[2], p = e[3] } end
    return C.markYours(out, C.yoursAt({ { key = "14920:b12753", ask = 69999 } }))
  end
  local function marks(list)
    local t = {}
    for i, e in ipairs(list) do t[i] = e.mine and "Y" or "-" end
    return table.concat(t)
  end
  eq(marks(L({ 14920, "b12753", 69999 })), "Y")
  eq(marks(L({ 14920, "b12753", 69999 }, { 14920, "b12753", 69999 })), "Y-", "one post marks one listing, the first")
  eq(marks(L({ 14920, "b12755", 69999 }, { 14920, "0", 69999 })), "--", "same price, other suffix: not yours")
  eq(marks(L({ 14920, "b12753", 69998 }, { 14921, "b12753", 69999 })), "--", "other price, other item: not yours")
  eq(marks(C.markYours({ { id = 1, part = "0", p = 5 } }, {})), "-", "no posts up")
  -- two items with the same suffix part and price, one post of each: both yours (one count per item)
  local two = { { id = 14920, part = "b12753", p = 69999 }, { id = 14921, part = "b12753", p = 69999 } }
  C.markYours(two, C.yoursAt({ { key = "14920:b12753", ask = 69999 }, { key = "14921:b12753", ask = 69999 } }))
  eq(marks(two), "YY", "each item's post marks its own listing")
end)

-- The real sample as the glue builds it: the snapshot through Core.snapEncode / snapDecode, one entry per listing
-- { p, n = 1, id, part, sfx, band, lvl = req }, yours marked by the posts up at the scan (Ledger.upAt).
local LG, NB = ns.Ledger, dofile(root .. "/tests/fixtures/sell_nearby.lua")
local NB_SFX, NB_SNAP = {}, NB.snap(C)
for name, part in pairs(NB.SFX) do NB_SFX[part] = name end
local function nbEntries(id, mine)
  local out, lvl = {}, C.itemDecode(NB.items[id][2]).req
  for part, toks in pairs(C.snapDecode(NB_SNAP[tostring(id)])) do
    for _, tok in ipairs(toks) do
      out[#out + 1] = { p = math.floor(tok / 4), band = tok % 4, n = 1, id = id, part = part, sfx = NB_SFX[part], lvl = lvl }
    end
  end
  return C.markYours(out, mine)
end
-- A bag item: its entries (own, the others of its group within 10 levels), the pricing L (within opt.sim = 3, this
-- item included, yours left out, same per P3 5.2), the Suggested price and the nearby groups at that price.
local function nbItem(b, mine)
  local fx = C.itemDecode(NB.items[b.id][2])
  local g, part, own, sim, L = C.simGroup(fx.class, fx.sub, fx.inv, fx.q), NB.SFX[b.sfx], nbEntries(b.id, mine), {}, {}
  for id, it in pairs(NB.items) do
    local f = C.itemDecode(it[2])
    if id ~= b.id and C.simGroup(f.class, f.sub, f.inv, f.q) == g and C.near(fx, f, 10) then
      for _, e in ipairs(nbEntries(id, mine)) do sim[#sim + 1] = e end
    end
  end
  for _, list in ipairs({ own, sim }) do
    for _, e in ipairs(list) do
      if not e.mine and math.abs(e.lvl - fx.req) <= 3 then
        L[#L + 1] = { p = e.p, same = e.part == part or e.sfx == b.sfx, base = e.id == b.id, id = e.id }
      end
    end
  end
  local flips = LG.replay(LG.sortEvents(NB.log)).flips
  local key, basis = b.id .. ":" .. part, b.paid + b.dep
  local r = C.sellPrice({ fair = b.fair.v, L = L, last = C.lastSale(flips, key, NB.now), markup = C.sellMarkup(flips),
    basis = basis, vendor = fx.vendor, cut = NB.cut, copperOK = true })
  local nb = C.sellNearby({ id = b.id, part = part, sfx = b.sfx, lvl = fx.req, price = r.price, simX = 3, range = 10,
    own = own, sim = sim })
  return r, L, nb, math.floor(r.price * (1 - NB.cut)) - basis, sim
end
local NB_MINE = C.yoursAt(LG.upAt(LG.sortEvents(NB.log), NB.scanAt))
local function lineText(l)
  if l.kind == "listing" then
    return l.p .. (l.n > 1 and ("x" .. l.n) or "") .. ":" .. l.band .. (l.mine and " Yours" or "")
  end
  return l.text or l.kind
end
local function lineTexts(lines)
  local t = {}
  for i, l in ipairs(lines) do t[i] = lineText(l) end
  return table.concat(t, " | ")
end

-- group 3 as "id dl n lo med" per row and "|" for the divider
local function g3Text(nb)
  local t = {}
  for i, l in ipairs(nb.g3.lines) do
    t[i] = l.kind == "divider" and "|" or (l.id .. " " .. (l.dl and string.format("%+d", l.dl) or "?") .. " " .. l.n .. " "
      .. l.lo .. " " .. tostring(l.med))
  end
  return table.concat(t, ", ")
end

T("sellNearby on the real sample: Suggested, L, You make; group 1, your-suffix group 3, the marker and the +-3 divider (15.2)", function()
  eq(C.sellMarkup(LG.replay(LG.sortEvents(NB.log)).flips), NB.markup, "under 10 sales with a fair value: the default")
  local want = {
    { 66700, 41, 26, 69999, nil, nil, 67, 37417, "1 listed · only yours", "no other seller to undercut", true,
      "Your price · cheapest here | 69999:2 Yours", 5, 9, 4, 3, "5 items · 4 cheaper", 5,
      "10133 +1 2 69999 69999, 10208 -1 2 69999 69999, |, 9970 -6 3 7275 60606, 14900 -6 1 26199 26199, "
      .. "14945 -6 1 31999 31999" },
    { 39900, 42, 28, 60000, 40000, nil, 70, 19312, "4 listed", "cheapest not yours 4g 00s 00c", false,
      "39899:2 Yours | Your price · 1 cheaper above, yours | 40000x2:1 | 40000:2", 4, 5, 4, 2, "4 items · 4 cheaper", 4,
      "10386 +2 1 30000 30000, |, 10165 -5 1 32500 32500, 14926 -7 1 44999 44999, 14959 -8 2 30199 30199" },
    { 63600, 37, 10, 65000, 63700, nil, 47, 24457, "2 listed", "cheapest not yours 4g 57s 99c", false,
      "45799:2 | Your price · 1 cheaper above | 69999:2 Yours", 5, 5, 3, 2, "5 items · 3 cheaper", 5,
      "10203 -2 1 63700 63700, |, 10164 +4 1 120000 120000, 10086 -5 1 27599 27599, 14939 -8 1 50000 50000, "
      .. "9966 -9 1 44399 44399" },
    { 75799, 39, 55, 80399, 75899, nil, 94, 50103, "1 listed · only yours", "no other seller to undercut", true,
      "69999:2 Yours | Your price · 1 cheaper above, yours", 6, 9, 1, 3, "6 items · 1 cheaper", 6,
      "14925 +1 1 75899 75899, 10279 +2 2 90000 93650, |, 14935 +4 1 89999 89999, 10379 +5 3 104499 104499, "
      .. "10207 -7 1 89900 89900, 14907 -8 1 45995 45995" },
    { 294600, 22, 47, 174800, nil, nil, 69, 228109, "1 listed · only yours", "no other seller to undercut", true,
      "259999:2 Yours | Your price · 1 cheaper above, yours", 1, 1, 1, 2, "1 item · 1 cheaper", 1,
      "10280 -3 1 139999 139999, |" },
    { 99899, 23, 0, nil, nil, 1, 23, 32069, "none listed", "", true,
      'None listed with "of the Knight": yours would be the only one.', 4, 7, 4, 2, "4 items · 4 cheaper", 4,
      "10383 -2 3 99999 99999, |, 14971 -6 2 83499 87999, 14963 -10 1 42500 42500, 10245 -10 1 47199 47199" },
  }
  for i, b in ipairs(NB.bag) do
    local w, name = want[i], NB.items[b.id][1]
    local r, L, nb, make, sim = nbItem(b, NB_MINE)
    eq(r.price, w[1], name .. " Suggested"); eq(r.counted, w[2], name .. " counted"); eq(r.cheap, w[3], name .. " cheap")
    eq(r.cap, w[4], name .. " cap"); eq(r.rival, w[5], name .. " rival"); eq(r.step, w[6], name .. " step")
    eq(#L, w[7], name .. " L"); eq(make, w[8], name .. " You make")
    eq(nb.g1.count, w[9], name .. " g1 count"); eq(nb.g1.summary, w[10], name .. " g1 summary")
    eq(nb.g1.gold, w[11], name .. " g1 gold"); eq(lineTexts(nb.g1.lines), w[12], name .. " g1 lines")
    eq(nb.g2, nil, name .. ": no other-suffix group (ledger 207)")
    eq(nb.g3.items, w[13], name .. " items"); eq(nb.g3.listings, w[14], name .. " listings")
    eq(nb.g3.cheaper, w[15], name .. " cheaper"); eq(nb.g3.div, w[16], name .. " divider after the +-3 items")
    eq(nb.g3.title, w[17], name .. " g3 title"); eq(nb.total, nb.g1.n + nb.g3.listings, name .. " total: your suffix only")
    eq(g3Text(nb), w[19], name .. " group 3 rows")
    -- every row is an item with your suffix, over those listings only; every such item has its row
    local want3, part = {}, NB.SFX[b.sfx]
    for _, e in ipairs(sim) do
      if e.part == part then
        local t = want3[e.id] or { n = 0, cheaper = 0 }
        want3[e.id] = t
        t.n, t.lo = t.n + 1, math.min(t.lo or e.p, e.p)
        if not e.mine and e.p < r.price then t.cheaper = t.cheaper + 1 end
      end
    end
    local seen = 0
    for _, l in ipairs(nb.g3.lines) do
      if l.kind == "similar" then
        local t = want3[l.id]
        seen = seen + 1
        eq(t ~= nil, true, name .. ": " .. l.id .. " has a listing with your suffix")
        if t then
          eq(l.n, t.n, name .. " " .. l.id .. " n"); eq(l.lo, t.lo, name .. " " .. l.id .. " lo")
          eq(l.cheaper, t.cheaper, name .. " " .. l.id .. " cheaper")
          eq(#l.ps, t.n, name .. " " .. l.id .. " prices")
        end
      end
    end
    local items = 0
    for _ in pairs(want3) do items = items + 1 end
    eq(seen, items, name .. ": every item with your suffix has its row")
    for k = 1, nb.g3.div - 1 do eq(nb.g3.lines[k].counted, true, name .. " above the line") end
    for k = nb.g3.div + 1, #nb.g3.lines do eq(nb.g3.lines[k].counted, false, name .. " below the line") end
    eq(nb.g3.lines[nb.g3.div].text, "Above the line: req. " .. (C.itemDecode(NB.items[b.id][2]).req - 3) .. "-"
      .. (C.itemDecode(NB.items[b.id][2]).req + 3) .. ", counted in fair value and the suggestion (every suffix). Below: shown only.")
    eq(nb.g3.none, nil)
    -- the first view (284 px): g1 header and lines, the g3 header, then similar rows (7.5)
    local y, rows = 26 * (2 + #nb.g1.lines), 0
    for _, l in ipairs(nb.g3.lines) do
      local hh = l.kind == "divider" and 24 or 26
      if y + hh > 284 then break end
      y = y + hh
      if l.kind == "similar" then rows = rows + 1 end
    end
    eq(rows, w[18], name .. " similar rows in the first view")
  end
  local _, _, jade = nbItem(NB.bag[1], NB_MINE)
  eq(jade.total, 10, "Nearby listings 10: 1 + 9 with your suffix")
  local first = jade.g3.lines[1]
  eq(first.id, 10133); eq(first.lvl, 47); eq(first.dl, 1); eq(first.n, 2); eq(first.lo, 69999); eq(first.med, 69999)
  eq(table.concat(first.ps, ","), "69999,69999"); eq(first.counted, true); eq(first.mine, nil)
  local function nm(k) local l = jade.g3.lines[k]; return NB.items[l.id][1] .. " " .. l.dl .. " " .. l.lo end
  eq(nm(1) .. ", " .. nm(2), "Revenant Leggings 1 69999, Overlord's Legplates -1 69999", "distance 1 either side, then by id")
  eq(table.concat(jade.g3.lines[4].ps, ","), "7275,60606,68760", "Embossed Plate Leggings: its three prices")
  -- Commander's Leggings two levels either side: other suffixes are listed, nothing with yours
  local b5 = NB.bag[5]
  local fx = C.itemDecode(NB.items[b5.id][2])
  local r5, _, _, _, sim5 = nbItem(b5, NB_MINE)
  local near2 = {}
  for _, e in ipairs(sim5) do if math.abs(e.lvl - fx.req) <= 2 then near2[#near2 + 1] = e end end
  eq(#near2 > 0, true, "other suffixes within 2")
  local nb = C.sellNearby({ id = b5.id, part = NB.SFX[b5.sfx], sfx = b5.sfx, lvl = fx.req, price = r5.price, simX = 3,
    range = 2, own = {}, sim = near2 })
  eq(nb.g3.items, 0); eq(nb.g3.title, "none listed"); eq(#nb.g3.lines, 0)
  eq(nb.g3.none, 'Nothing with "of Holy Wrath" is listed within +-2 levels.')
end)

T("sellNearby on the real sample: what the Yours-at-scan-time rule changes", function()
  -- without the rule (nothing yours) Jade's own expired post's listing counts: L 68, counted 42, a rival-free group 1
  local r, L, nb = nbItem(NB.bag[1], {})
  eq(#L, 68); eq(r.counted, 42); eq(r.price, 66700, "its price is unchanged")
  eq(nb.g1.count, "1 listed"); eq(nb.g1.summary, "cheapest 6g 99s 99c")
  -- Commander's Gauntlets: its own 39899 would be the rival (39799) if it were not yours
  r = nbItem(NB.bag[2], {})
  eq(r.rival, 39899); eq(r.price, 39799)
  -- the other posts of yours with your suffix mark one listing each in the similar rows (Templar's group has three
  -- such posts; the "of Holy Wrath" one is another suffix, so not shown)
  local _, _, t = nbItem(NB.bag[4], NB_MINE)
  local ids = {}
  for _, l in ipairs(t.g3.lines) do if l.mine then ids[#ids + 1] = l.id end end
  table.sort(ids)
  eq(table.concat(ids, ","), "10379,14935")
  -- a scan a day later, every post closed or run out: nothing is yours
  eq(next(C.yoursAt(LG.upAt(LG.sortEvents(NB.log), NB.now + 86400))), nil)
end)

-- A synthetic group: own / sim entries from compact specs
local function E(p, part, band, mine, id, lvl, n)
  return { p = p, part = part, band = band, mine = mine, id = id or 1, lvl = lvl, n = n or 1 }
end
local function nearby(o)
  local base = { id = 1, part = "b1", sfx = "of X", lvl = 50, price = 50000, simX = 3, range = 10, own = {}, sim = {} }
  for k, v in pairs(o) do base[k] = v end
  if o.part == "0" then base.sfx = nil end -- no suffix, no suffix name (as the glue passes it)
  return C.sellNearby(base)
end

T("sellNearby: group 1 merges equal neighbours only, caps at 2 + marker + more, marker at or above the price; no other suffix", function()
  local nb = nearby({ own = { E(40000, "b1", 1), E(40000, "b1", 1), E(40000, "b1", 2), E(40000, "b2", 1),
    E(40000, "b1", 1, true), E(50000, "b1", 2) }, showAll = true })
  eq(lineTexts(nb.g1.lines), "40000x2:1 | 40000:1 Yours | 40000:2 | Your price · 4 cheaper above, 1 of them yours | 50000:2",
    "bands and owners kept apart; the other suffix left out; marker before the equal price")
  eq(nb.g1.n, 5); eq(nb.g1.others, 4); eq(nb.g1.cheapest, 40000)
  eq(nb.g2, nil, "no other-suffix group"); eq(nb.total, 5, "the other suffix is not counted")
  nb = nearby({ own = { E(30000, "b2", 2), E(40000, "b3", 2) } })
  eq(nb.g1.count, "none listed"); eq(nb.total, 0, "other suffixes only: nothing")
  eq(lineTexts(nb.g1.lines), 'None listed with "of X": yours would be the only one.')
  local six = { E(30000, "b1", 2), E(35000, "b1", 2), E(40000, "b1", 2), E(50000, "b1", 2), E(60000, "b1", 2), E(79999, "b1", 2) }
  nb = nearby({ own = six, price = 38000 })
  eq(lineTexts(nb.g1.lines), "30000:2 | 35000:2 | Your price · 2 cheaper above | +4 more, 4g 00s to 7g 99s · show all")
  eq(nb.g1.lines[4].m, 4); eq(nb.g1.lines[4].lo, 40000); eq(nb.g1.lines[4].hi, 79999); eq(nb.g1.n, 6)
  nb = nearby({ own = six, price = 31000 })
  eq(lineTexts(nb.g1.lines), "30000:2 | Your price · 1 cheaper above | 35000:2 | +4 more, 4g 00s to 7g 99s · show all")
  nb = nearby({ own = six, price = 99999 })
  eq(nb.g1.lines[3].text, "Your price · 6 cheaper above", "k counts the hidden lines too")
  nb = nearby({ own = six, price = 38000, showAll = true })
  eq(#nb.g1.lines, 7, "show all: every line and the marker")
  nb = nearby({ own = { E(30000, "b1", 2), E(35000, "b1", 2), E(40000, "b1", 2), E(40000, "b1", 2), E(50000, "b1", 2), E(60000, "b1", 2) },
    price = 38000 })
  eq(nb.g1.lines[4].text, "+4 more, 4g 00s to 6g 00s · show all", "more counts listings, not lines (40000 x2 is one line)")
  nb = nearby({ own = { E(30000, "b1", 2), E(35000, "b1", 2), E(40000, "b1", 2) }, price = 99999 })
  eq(lineTexts(nb.g1.lines), "30000:2 | 35000:2 | 40000:2 | Your price · 3 cheaper above", "3 lines: no cap; marker last")
  nb = nearby({ own = { E(40000, "b1", 2), E(40000, "b1", 3), E(40000, "b1", 2), E(40000, "b1", 3), E(45000, "b1", 1) } })
  eq(lineTexts(nb.g1.lines), "40000x2:2 | 40000x2:3 | 45000:1 | Your price · 5 cheaper above", "merged to 3: no cap")
  nb = nearby({ own = { E(30000, "b1", 2, true), E(31000, "b1", 2, true), E(32000, "b1", 2), E(60000, "b1", 2) } })
  eq(nb.g1.lines[3].text, "Your price · 3 cheaper above, 2 of them yours"); eq(nb.g1.summary, "cheapest not yours 3g 20s 00c")
  nb = nearby({ own = { E(40000, "b1", 2) }, posted = true })
  eq(nb.g1.lines[2].text, "Posted at · 1 cheaper above"); eq(nb.g1.lines[2].p, 50000)
  nb = nearby({ own = { E(40000, "0", 2) }, part = "0" })
  eq(nb.g1.count, "1 listed")
  nb = nearby({ own = { E(40000, "b2", 2) }, part = "0" })
  eq(lineTexts(nb.g1.lines), "None of this item is listed: yours would be the only one."); eq(nb.g1.gold, true)
  eq(nb.g1.count, "none listed"); eq(nb.g1.summary, ""); eq(nb.g1.onlyYours, false)
  -- live rows (a browse: n is its count, band words): n summed, the marker counts each row once
  nb = nearby({ own = { E(40000, "b1", "live", false, 1, nil, 3), E(60000, "b1", "live", false, 1, nil, 2) } })
  eq(nb.g1.n, 5); eq(lineTexts(nb.g1.lines), "40000x3:live | Your price · 1 cheaper above | 60000x2:live")
  eq(nb.total, 5)
end)

T("sellNearby: group 3 only items with your suffix, over those listings; by level distance then cheapest; the divider; live rows", function()
  local sim = {
    E(30000, "b9", 2, false, 20, 53), E(90000, "b1", 2, false, 20, 53), -- d 3: counted, the +-3 edge; only b1 counts
    E(20000, "b1", 2, false, 21, 54), -- d 4: below the line
    E(45000, "b1", 2, false, 22, 49), E(46000, "b1", 2, true, 22, 49), E(1000, "b9", 2, false, 22, 49), -- dl -1, one yours
    E(44000, "b1", 2, false, 23, 51), -- dl +1: a tie at 1, cheaper first
    E(44000, "b1", 2, false, 24, 49), -- the same distance and price: by id
    E(10000, "b1", 2, false, 25, nil), -- unknown level: last
    E(99000, "b1", 2, false, 1, 50), -- the item itself is never similar
    E(70000, "b8", 2, false, 26, 60, 1), -- your suffix by name on another part (P3 5.2)
    E(5000, "b9", 2, false, 28, 50), E(6000, "b7", 1, true, 28, 50), -- other suffixes only: no row
  }
  sim[11].sfx = "of X"
  local nb = nearby({ sim = sim })
  local t = {}
  for i, l in ipairs(nb.g3.lines) do t[i] = l.kind == "divider" and "|" or (l.id .. (l.dl and ("(" .. l.dl .. ")") or "(?)")) end
  eq(table.concat(t, " "), "23(1) 24(-1) 22(-1) 20(3) | 21(4) 26(10) 25(?)", "28 has no listing with your suffix")
  eq(nb.g3.div, 5); eq(nb.g3.items, 7); eq(nb.g3.listings, 8, "your suffix only"); eq(nb.total, 8)
  local r = nb.g3.lines[3]
  eq(r.n, 2); eq(r.lo, 45000); eq(r.med, 45500, "the median of your suffix's"); eq(r.mine, true); eq(r.cheaper, 1, "yours not cheaper")
  eq(r.nm, 1, "how many of them are yours")
  local two = nearby({ sim = { E(40000, "b1", 2, true, 30, 52), E(41000, "b1", 2, true, 30, 52), E(42000, "b1", 2, false, 30, 52) } })
  eq(two.g3.lines[1].nm, 2, "two of yours on one row"); eq(two.g3.lines[1].n, 3)
  eq(table.concat(r.ps, ","), "45000,46000")
  r = nb.g3.lines[4]
  eq(r.counted, true, "d = simX is counted"); eq(r.n, 1); eq(r.lo, 90000); eq(r.med, 90000); eq(r.cheaper, 0, "its 30000 is another suffix")
  eq(nb.g3.lines[6].counted, false); eq(nb.g3.lines[7].n, 1, "your suffix by name"); eq(nb.g3.lines[8].d, math.huge)
  eq(nb.g3.cheaper, 1 + 1 + 1 + 0 + 1 + 0 + 1, "every not-yours listing with your suffix under 50000"); eq(nb.g3.title, "7 items · 5 cheaper")
  eq(nearby({ sim = sim, range = 3 }).g3.div, nil, "no divider when range <= simX")
  eq(nearby({ sim = sim, range = 2 }).g3.div, nil)
  local within = nearby({ sim = { E(1000, "b1", 2, false, 30, 52), E(2000, "b1", 2, false, 31, 47) } })
  eq(within.g3.div, 3, "every item within 3: the divider at the end"); eq(within.g3.lines[3].kind, "divider")
  eq(within.g3.lines[3].text, "Above the line: req. 47-53, counted in fair value and the suggestion (every suffix). Below: shown only.")
  local il = nearby({ sim = { E(1000, "b1", 2, false, 30, 52) }, ilvl = true })
  eq(il.g3.lines[2].text:sub(1, 27), "Above the line: ilvl 47-53,")
  -- nothing with your suffix nearby: no rows, no divider, a plain note
  local none = nearby({})
  eq(none.g3.items, 0); eq(none.g3.div, nil); eq(#none.g3.lines, 0); eq(none.g3.title, "none listed")
  eq(none.g3.none, 'Nothing with "of X" is listed within +-10 levels.')
  local others = nearby({ sim = { E(1000, "b9", 2, false, 30, 52), E(2000, "b7", 2, false, 31, 50) } })
  eq(others.g3.items, 0, "other suffixes only: none"); eq(others.total, 0); eq(others.g3.none, none.g3.none)
  eq(nearby({ ilvl = true, range = 4 }).g3.none, 'Nothing with "of X" is listed within +-4 levels.')
  eq(nearby({ sfx = false }).g3.none, "Nothing with your suffix is listed within +-10 levels.")
  eq(nearby({ sim = { E(1000, "b1", 2, false, 30, 52) } }).g3.title, "1 item · 1 cheaper")
  -- no suffix: the similar items' listings without one
  local plain = nearby({ sim = { E(1000, "b1", 2, false, 30, 52), E(2000, "0", 2, false, 31, 52) }, part = "0" })
  eq(plain.g3.items, 1); eq(plain.g3.lines[1].id, 31)
  eq(nearby({ sim = { E(1000, "b77", 2, false, 30, 52) }, part = "0" }).g3.items, 0,
    "a listing whose suffix name is unknown is not one without a suffix")
  eq(nearby({ part = "0" }).g3.none, "No similar item without a suffix is listed within +-10 levels.")
  -- live: an item the browse returned is the browse's (n, lo, mine), med from the scan; a live-only item added;
  -- an item the browse returned without your suffix has no row
  local live = { E(25000, "b1", "live", true, 20, 53, 4), E(40000, "b9", "live", false, 20, 53, 3),
    E(15000, "b1", "live", false, 27, 47, 2), E(8000, "b9", "live", false, 22, 49, 5), E(9000, "b9", "live", false, 29, 50, 1) }
  local lv = nearby({ sim = sim, live = live })
  local by = {}
  for _, l in ipairs(lv.g3.lines) do if l.id then by[l.id] = l end end
  r = by[20]
  eq(r.n, 4); eq(r.lo, 25000); eq(r.mine, true); eq(r.med, 90000, "median from the scan, your suffix"); eq(r.live, true)
  eq(r.cheaper, 0, "the live rows: only yours under the price")
  eq(by[27].med, nil); eq(by[27].live, true); eq(by[27].n, 2); eq(by[21].live, nil, "no browse row: the scan's")
  eq(by[22], nil, "the browse has it, not with your suffix"); eq(by[29], nil, "live-only, another suffix")
  eq(lv.g3.items, 7)
end)
