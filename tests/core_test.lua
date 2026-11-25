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
  local big = "20000:3000000000:3000000000:1:1:0:0:0"
  eq(C.encode(C.decode(big)), big)
  eq(C.commitDay("", { min = 2500000000, med = 2500000000, n = 1, s = 1 }, 20000, 30), "20000:2500000000:2500000000:1:1:0:0:0")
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
  eq(z, "10:70:70:1:1:0:0:0")
end)

T("commitDay appends a new day", function()
  local s = C.commitDay("10:100:120:5:3:2:1:4", { min = 80, med = 85, n = 2, s = 1, early = 1, late = 0, new = 0 }, 11, 30)
  eq(s, "10:100:120:5:3:2:1:4;11:80:85:2:1:1:0:0")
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

T("prune deletes empty keys", function()
  local h = {
    old = "1:1:1:1:1:0:0:0;2:1:1:1:1:0:0:0",
    mixed = "1:1:1:1:1:0:0:0;9:5:5:1:1:0:0:0",
    fresh = "10:7:7:1:1:0:0:0",
    empty = "",
  }
  local n = C.prune(h, 10, 3)
  eq(n, 2)
  eq(h.old, nil)
  eq(h.empty, nil)
  eq(h.mixed, "9:5:5:1:1:0:0:0")
  eq(h.fresh, "10:7:7:1:1:0:0:0")
  eq(C.prune({}, 10, 3), 0)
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

T("pushSold / soldList", function()
  eq(C.pushSold(nil, 100), "100")
  eq(C.pushSold("", 100), "100")
  eq(C.pushSold("100,200", 300), "100,200,300")
  eq(C.pushSold("1,2,3", 4, 3), "2,3,4")
  local s
  for i = 1, 15 do s = C.pushSold(s, i * 100) end
  local l = C.soldList(s)
  eq(#l, 10)
  eq(l[1], 600)
  eq(l[10], 1500)
  eq(#C.soldList(nil), 0)
  eq(#C.soldList(""), 0)
  eq(C.soldList("5,10")[2], 10)
  eq(C.pushSold("", 3000000000), "3000000000", "2^31+ copper")
end)

T("marketValue sources", function()
  local hist = C.encode({ pt(95, 300, 0, 1, 1), pt(97, 100, 0, 1, 1), pt(98, 200, 0, 1, 1), pt(99, 400, 0, 1, 1) })
  -- E: three or more sold prices
  local v, src, n = C.marketValue({ sold = { 300, 100, 200 }, hist = hist, lastSale = 50, today = 100 })
  eq(v, 200); eq(src, "E"); eq(n, 3)
  -- fewer than 3 sold falls through to M (days 97,98,99 within d > 93; 95 also qualifies)
  v, src, n = C.marketValue({ sold = { 1, 2 }, hist = hist, lastSale = 50, today = 100, minDays = 3 })
  eq(src, "M"); eq(n, 4); eq(v, 250) -- median of 300,100,200,400 = floor(250)
  -- M respects the 7 day window and minDays
  v, src, n = C.marketValue({ hist = hist, lastSale = 50, today = 105, minDays = 3 })
  eq(src, "S"); eq(v, 50); eq(n, 1) -- only day 99 is within d > 98
  -- S
  v, src, n = C.marketValue({ hist = "", lastSale = 77, today = 100, minDays = 3 })
  eq(v, 77); eq(src, "S"); eq(n, 1)
  -- nil
  eq(C.marketValue({ today = 100, minDays = 3 }), nil)
  eq(C.marketValue({ sold = { 1 }, hist = "", today = 100, minDays = 3 }), nil)
end)

T("marketValue M with exactly minDays points", function()
  local hist = C.encode({ pt(97, 100, 0, 1, 1), pt(98, 200, 0, 1, 1), pt(99, 300, 0, 1, 1) })
  local v, src, n = C.marketValue({ hist = hist, today = 100, minDays = 3 })
  eq(v, 200); eq(src, "M"); eq(n, 3)
  local _, s2 = C.marketValue({ hist = hist, today = 100, minDays = 4 })
  eq(s2, nil)
end)

T("deal basics", function()
  -- market 100000, 5% cut, deposit 200, str 0.5 -> posts 2, copperOK
  local d = C.deal(50000, { market = 100000, cut = 0.05, deposit = 200, str = 0.5, samples = 5, copperOK = true })
  eq(d.posts, 2)
  eq(d.net, 95000 - 400)
  eq(d.profit, 94600 - 50000)
  near(d.roi, 44600 / 50000)
  eq(d.confidence, 1)
  eq(d.score, d.profit)
  eq(d.vendorFlip, false)
  eq(d.vendorProfit, nil)
end)

T("deal str nil, posts cap, floorSilver, confidence", function()
  local d = C.deal(1000, { market = 20099, cut = 0.05, deposit = 100, samples = 2 })
  eq(d.posts, 2, "str nil means 0.5")
  eq(d.net, math.floor(20000 * 0.95) - 200, "market floored to silver")
  near(d.confidence, 0.4)
  near(d.score, d.profit * 0.4)
  local c = C.deal(1000, { market = 20099, cut = 0.05, deposit = 100, samples = 2, copperOK = true })
  eq(c.net, math.floor(20099 * 0.95) - 200)
  local cap = C.deal(1000, { market = 20000, cut = 0.05, deposit = 1000, str = 0.1, samples = 9 })
  eq(cap.posts, 3, "posts capped at 3")
  eq(cap.net, 19000 - 3000)
  eq(cap.confidence, 1)
  local lo = C.deal(1000, { market = 20000, cut = 0.05, deposit = 1000, str = 1, samples = 9 })
  eq(lo.posts, 1)
  eq(C.deal(1000, { market = 20000, cut = 0.05, deposit = 100 }).confidence, 0, "samples nil")
  local z = C.deal(0, { market = 10000, cut = 0.15, deposit = 0, samples = 5 })
  eq(z.roi, nil)
  eq(z.net, 8500)
  -- goblin cut
  eq(C.deal(0, { market = 10000, cut = 0.15, deposit = 0, samples = 5, copperOK = true }).net, 8500)
end)

T("deal vendor flip", function()
  local d = C.deal(500, { market = 100, cut = 0.05, deposit = 0, vendor = 800, samples = 0 })
  eq(d.vendorFlip, true)
  eq(d.vendorProfit, 300)
  local e = C.deal(800, { market = 100, cut = 0.05, deposit = 0, vendor = 800 })
  eq(e.vendorFlip, false, "equal is not a flip")
  eq(e.vendorProfit, nil)
  eq(C.deal(800, { market = 100, cut = 0.05, deposit = 0 }).vendorFlip, false)
end)

T("maxBuy", function()
  local o = { market = 100000, cut = 0.05, deposit = 200, str = 0.5, copperOK = true }
  eq(C.maxBuy(0.25, o), math.floor(94600 / 1.25))
  eq(C.maxBuy(0, o), 94600)
  eq(C.maxBuy(1, o), 47300)
  -- buying at maxBuy meets the roi target
  local p = C.maxBuy(0.25, o)
  local d = C.deal(p, { market = 100000, cut = 0.05, deposit = 200, str = 0.5, samples = 5, copperOK = true })
  eq(d.roi >= 0.25 - 1e-4, true)
  -- silver floor applies
  eq(C.maxBuy(0, { market = 10099, cut = 0, deposit = 0 }), 10000)
end)

T("isHit", function()
  local rule = { minProfit = 1000, maxPct = 0.6, minConfidence = 0.4, market = 10000 }
  local good = { profit = 2000, confidence = 1, vendorFlip = false }
  eq(C.isHit(5000, good, rule), true)
  eq(C.isHit(6000, good, rule), true, "p == market*maxPct passes")
  eq(C.isHit(6001, good, rule), false, "too pricey vs market")
  eq(C.isHit(5000, { profit = 999, confidence = 1, vendorFlip = false }, rule), false)
  eq(C.isHit(5000, { profit = 1000, confidence = 1, vendorFlip = false }, rule), true)
  eq(C.isHit(5000, { profit = 2000, confidence = 0.39, vendorFlip = false }, rule), false)
  eq(C.isHit(5000, { profit = 2000, confidence = 0.4, vendorFlip = false }, rule), true)
  -- no maxPct means no price cap
  eq(C.isHit(9999, good, { minProfit = 1000, market = 10000 }), true)
  -- confidence default 0.4
  eq(C.isHit(5000, { profit = 2000, confidence = 0.3 }, { minProfit = 1000, market = 10000 }), false)
  -- vendor flip always hits
  eq(C.isHit(9999999, { profit = -5, confidence = 0, vendorFlip = true }, rule), true)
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

T("pressNext", function()
  local st = { i = 0 }
  eq(C.pressNext(st, false, true, 3), "closed")
  eq(st.i, 0)
  eq(C.pressNext(st, true, true, 0), "none")
  eq(C.pressNext(st, true, false, 3), "busy")
  eq(st.i, 0, "busy leaves state unchanged")
  local r, i = C.pressNext(st, true, true, 3)
  eq(r, "query"); eq(i, 1); eq(st.i, 1)
  r, i = C.pressNext(st, true, true, 3)
  eq(i, 2)
  r, i = C.pressNext(st, true, true, 3)
  eq(i, 3)
  r, i = C.pressNext(st, true, true, 3)
  eq(r, "query"); eq(i, 1, "wraps around"); eq(st.i, 1)
  eq(C.pressNext(st, true, false, 3), "busy")
  eq(st.i, 1)
  -- closed wins over none and busy
  eq(C.pressNext(st, false, false, 0), "closed")
  eq(C.pressNext(st, true, false, 0), "none")
end)

T("fingerprint", function()
  eq(C.fingerprint("10259:b1", "Bob-Realm", 5000, 2), "10259:b1|Bob-Realm|5000|2")
end)

local function entry(key, seller, buyout, bucket)
  return { key = key, seller = seller, buyout = buyout, bucket = bucket }
end

local function scan(list)
  local m = {}
  for _, x in ipairs(list) do m[C.fingerprint(x[1].key, x[1].seller, x[1].buyout, x[2])] = x[1] end
  return m
end

T("scanDiff new", function()
  local cur = scan({ { entry("A", "s1", 100, 3), 1 }, { entry("A", "s2", 110, 2), 1 }, { entry("B", "s1", 50, 4), 1 } })
  local r = C.scanDiff({}, cur)
  eq(r.A.new, 2); eq(r.A.early, 0); eq(r.A.late, 0); eq(#r.A.earlyPrices, 0)
  eq(r.B.new, 1)
  eq(next(C.scanDiff(cur, cur)), nil, "identical scans give nothing")
end)

T("scanDiff early / late", function()
  local prev = scan({
    { entry("A", "s1", 100, 3), 1 }, -- vanishes with time left: early
    { entry("A", "s2", 120, 1), 1 }, -- vanishes near expiry: late
    { entry("A", "s3", 130, 4), 1 }, -- stays
    { entry("B", "s1", 500, 2), 1 }, -- early
  })
  local cur = scan({ { entry("A", "s3", 130, 4), 1 } })
  local r = C.scanDiff(prev, cur)
  eq(r.A.early, 1); eq(r.A.late, 1); eq(r.A.new, 0)
  eq(r.A.earlyPrices[1], 100)
  eq(#r.A.earlyPrices, 1)
  eq(r.B.early, 1); eq(r.B.earlyPrices[1], 500)
  eq(r.B.late, 0)
end)

T("scanDiff relist not counted as early/late", function()
  local prev = scan({ { entry("A", "s1", 100, 3), 1 }, { entry("A", "s2", 100, 1), 1 } })
  -- s1 relists at a lower price (same key + seller), s2 relist too even though it was bucket 1
  local cur = scan({ { entry("A", "s1", 90, 4), 1 }, { entry("A", "s2", 95, 4), 1 } })
  local r = C.scanDiff(prev, cur)
  eq(r.A.early, 0)
  eq(r.A.late, 0)
  eq(#r.A.earlyPrices, 0)
  eq(r.A.new, 2, "relisted fingerprints still count as new")
  -- a different seller's new listing does not excuse the vanished one
  local prev2 = scan({ { entry("A", "s1", 100, 3), 1 } })
  local cur2 = scan({ { entry("A", "s9", 90, 4), 1 } })
  local r2 = C.scanDiff(prev2, cur2)
  eq(r2.A.early, 1); eq(r2.A.new, 1)
  -- a different key from the same seller does not excuse it either
  local cur3 = scan({ { entry("B", "s1", 90, 4), 1 } })
  local r3 = C.scanDiff(prev2, cur3)
  eq(r3.A.early, 1); eq(r3.B.new, 1)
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
  eq(C.marketValue({ hist = pts({ 93, 95, 96 }), today = 100, minDays = 3 }), nil, "day today-7 is outside the window")
  local _, src = C.marketValue({ hist = pts({ 94, 95, 96 }), today = 100, minDays = 3 })
  eq(src, "M", "day today-6 is inside the window")
  eq(C.deal(100, { market = 10000, cut = 0, deposit = 101, str = 0.4, copperOK = true }).net, 9747, "deposit*posts rounds half up")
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

T("scanDiff with unknown sellers (Forever hides owners)", function()
  local C = ns.Core
  local function e(key, buyout, bucket) return { key = key, seller = "", buyout = buyout, bucket = bucket } end
  local prev = { a1 = e("A", 100, 3), a2 = e("A", 120, 1) }
  local cur = { a3 = e("A", 90, 4) }
  local r = C.scanDiff(prev, cur)
  eq(r.A.new, 1); eq(r.A.early, 1, "unknown seller never counts as relist"); eq(r.A.late, 1)
  eq(r.A.earlyPrices[1], 100)
  local r2 = C.scanDiff({ x = { key = "B", buyout = 5, bucket = 2 } }, {}) -- seller nil must not error
  eq(r2.B.early, 1)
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

T("isTrap boundaries: median ROI below 0 over 2+ flips; sell-through below 0.2 over 5+ observations", function()
  local C = ns.Core
  eq(C.isTrap(nil, nil), false)
  eq(C.isTrap({ n = 1, medianROI = -0.5 }, nil), false, "one flip")
  local yes, why = C.isTrap({ n = 2, medianROI = -0.124 }, nil)
  eq(yes, true, "two flips"); eq(why, "median ROI -12% over 2 flips")
  eq(C.isTrap({ n = 5, medianROI = 0 }, nil), false, "ROI exactly 0")
  eq(C.isTrap({ n = 5, medianROI = nil }, nil), false, "no ROI")
  eq(C.isTrap(nil, { str = C.str(0, 4), obs = 4 }), false, "4 observations")
  yes, why = C.isTrap(nil, { str = C.str(0, 5), obs = 5 })
  eq(yes, true, "5 observations"); eq(why, "sell-through 14% over 5 observations")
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

T("selling: suggestBuyout matches the lowest, floors at vendor + 1c, falls back to the market, else nil", function()
  local C = ns.Core
  eq(C.suggestBuyout(35000, 40000, 500, true), 35000, "match the lowest other listing")
  eq(C.suggestBuyout(nil, 40000, 500, true), 40000, "no listing: the market value")
  eq(C.suggestBuyout(nil, nil, 500, true), nil, "neither: empty")
  eq(C.suggestBuyout(1500, 40000, 2000, true), 2001, "below vendor: vendor + 1c")
  eq(C.suggestBuyout(nil, 1500, 2000, true), 2001, "a market value below vendor: floored too")
  eq(C.suggestBuyout(2000, nil, 2000, true), 2001, "at vendor: vendor + 1c")
  eq(C.suggestBuyout(2001, nil, 2000, true), 2001, "vendor + 1c itself")
  eq(C.suggestBuyout(300, nil, nil, true), 300, "no vendor price")
  eq(C.suggestBuyout(35050, nil, 500, false), 35100, "no copper at this AH: up to whole silver")
  eq(C.suggestBuyout(35000, nil, 500, false), 35000)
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

T("selling: suggestDuration boundaries (2 h at <= 2/24 day, 8 h at <= 8/24, else 24 h)", function()
  local C = ns.Core
  eq(C.suggestDuration(nil), 3, "no sales data: 24 h")
  eq(C.suggestDuration(2 / 24), 1, "2 h")
  eq(C.suggestDuration(C.daysToSell(0, 12)), 1, "12 sales a day: 2 h")
  eq(C.suggestDuration(2 / 24 + 1e-9), 2, "just over 2 h: 8 h")
  eq(C.suggestDuration(C.daysToSell(0, 11)), 2)
  eq(C.suggestDuration(8 / 24), 2, "8 h")
  eq(C.suggestDuration(C.daysToSell(0, 3)), 2, "3 sales a day: 8 h")
  eq(C.suggestDuration(8 / 24 + 1e-9), 3, "just over 8 h: 24 h")
  eq(C.suggestDuration(5), 3)
  eq(C.suggestDuration(0), 1)
end)

T("selling: relistLoses when the undercut x (1 - cut) is below cancel cost + a new deposit", function()
  local C = ns.Core
  eq(C.relistLoses(1300, 1200, 0.05, 0, 180), true, "95 < 180")
  eq(C.relistLoses(150000, 141000, 0.05, 0, 1200), false, "8550 > 1200")
  eq(C.relistLoses(150000, 141000, 0.05, 7350, 1200), false, "8550 = 8550 is not less")
  eq(C.relistLoses(150000, 141000, 0.05, 7351, 1200), true, "8550 < 8551")
  eq(C.relistLoses(1200, 1200, 0.05, 0, 1), true, "no gain at all")
end)
