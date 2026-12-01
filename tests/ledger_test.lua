local L = ns.Ledger

local function ev(t, e, name, f)
  f = f or {}
  return { t = t, e = e, name = name, amt = f.amt, dep = f.dep, cost = f.cost }
end

T("replay: buy, post, sold", function()
  local r = L.replay({
    ev(1000, "buy", "Linen", { amt = 500 }),
    ev(2000, "post", "Linen", { dep = 20, amt = 900 }),
    ev(5000, "sold", "Linen", { amt = 800 }),
  })
  eq(#r.flips, 1)
  eq(#r.open, 0)
  local f = r.flips[1]
  eq(f.name, "Linen")
  eq(f.buyT, 1000)
  eq(f.sellT, 5000)
  eq(f.cost, 500)
  eq(f.sunk, 20)
  eq(f.net, 800)
  eq(f.posts, 1)
  eq(f.farmed, false)
  eq(f.profit, 280)
  near(f.roi, 280 / 520, 1e-12)
  eq(f.held, 4000)
end)

T("replay: post with no buy is farmed", function()
  local r = L.replay({
    ev(100, "post", "Herb", { dep = 10, amt = 400 }),
    ev(200, "sold", "Herb", { amt = 300 }),
  })
  local f = r.flips[1]
  eq(f.farmed, true)
  eq(f.cost, 0)
  eq(f.sunk, 10)
  eq(f.profit, 290)
  eq(f.roi, 29)
  eq(f.buyT, 100)
  eq(f.held, 100)
end)

T("replay: sold with nothing at all makes a farmed flip", function()
  local r = L.replay({ ev(500, "sold", "Ghost", { amt = 70 }) })
  local f = r.flips[1]
  eq(f.farmed, true)
  eq(f.profit, 70)
  eq(f.roi, nil)
  eq(f.held, 0)
  eq(f.posts, 0)
end)

T("replay: post, expired, post, sold counts both deposits", function()
  local r = L.replay({
    ev(1, "buy", "Bolt", { amt = 100 }),
    ev(2, "post", "Bolt", { dep = 10 }),
    ev(3, "expired", "Bolt"),
    ev(4, "post", "Bolt", { dep = 10 }),
    ev(5, "sold", "Bolt", { amt = 300 }),
  })
  local f = r.flips[1]
  eq(f.sunk, 20)
  eq(f.posts, 2)
  eq(f.profit, 180)
end)

T("replay: cancel cost adds to sunk and lot returns to unposted", function()
  local r = L.replay({
    ev(1, "buy", "Ore", { amt = 100 }),
    ev(2, "post", "Ore", { dep = 5 }),
    ev(3, "cancel", "Ore", { cost = 7 }),
  })
  eq(#r.flips, 0)
  eq(#r.open, 1)
  local lot = r.open[1]
  eq(lot.sunk, 12)
  eq(lot.posts, 1)
  eq(lot.posted, false)
  -- an unposted lot can be posted again
  r = L.replay({
    ev(1, "buy", "Ore", { amt = 100 }),
    ev(2, "post", "Ore", { dep = 5 }),
    ev(3, "cancel", "Ore", { cost = 7 }),
    ev(4, "post", "Ore", { dep = 5 }),
  })
  eq(#r.open, 1)
  eq(r.open[1].posts, 2)
  eq(r.open[1].posted, true)
end)

T("replay: a post records its unit ask and key on the lot and its flip; expired and cancel clear the ask", function()
  local function post(t, amt, qty, key) return { t = t, e = "post", name = "Mail", amt = amt, qty = qty, key = key, dep = 1 } end
  local r = L.replay({ ev(1, "buy", "Mail", { amt = 100 }), post(2, 9001, 2, "7:b1") })
  eq(r.open[1].ask, 4500, "per unit, rounded down"); eq(r.open[1].key, "7:b1")
  r = L.replay({ ev(1, "buy", "Mail", { amt = 100 }), post(2, 900, nil, "7:b1"), ev(3, "expired", "Mail") })
  eq(r.open[1].ask, nil, "expired: no ask"); eq(r.open[1].key, "7:b1", "the key stays")
  r = L.replay({ ev(1, "buy", "Mail", { amt = 100 }), post(2, 900, 1, "7:b1"), ev(3, "cancel", "Mail", { cost = 0 }) })
  eq(r.open[1].ask, nil, "cancel: no ask")
  r = L.replay({ ev(1, "buy", "Mail", { amt = 100 }), post(2, 900, 1, "7:b1"), ev(3, "expired", "Mail"), post(4, 800, 1),
    ev(5, "sold", "Mail", { amt = 760 }) })
  eq(r.flips[1].ask, 800, "the flip asks what its last post asked"); eq(r.flips[1].key, "7:b1", "a post without a key keeps it")
  r = L.replay({ ev(1, "buy", "Mail", { amt = 100 }), post(2, nil, 1), ev(3, "sold", "Mail", { amt = 760 }) })
  eq(r.flips[1].ask, nil, "no amount: no ask")
end)

T("replay: expired/cancel with no posted lot is ignored", function()
  local r = L.replay({
    ev(1, "buy", "Ore", { amt = 100 }),
    ev(2, "expired", "Ore"),
    ev(3, "cancel", "Ore", { cost = 50 }),
  })
  eq(#r.open, 1)
  eq(r.open[1].sunk, 0)
end)

T("replay: two lots of the same name match FIFO", function()
  local r = L.replay({
    ev(1, "buy", "Silk", { amt = 100 }),
    ev(2, "buy", "Silk", { amt = 200 }),
    ev(3, "post", "Silk", { dep = 1 }),
    ev(4, "post", "Silk", { dep = 2 }),
    ev(5, "sold", "Silk", { amt = 500 }),
    ev(6, "sold", "Silk", { amt = 600 }),
  })
  eq(#r.flips, 2)
  eq(r.flips[1].cost, 100)
  eq(r.flips[1].sunk, 1)
  eq(r.flips[1].buyT, 1)
  eq(r.flips[2].cost, 200)
  eq(r.flips[2].sunk, 2)
  eq(r.flips[2].buyT, 2)
  eq(#r.open, 0)
end)

T("replay: sold takes the oldest posted lot before an older unposted one", function()
  local r = L.replay({
    ev(1, "buy", "Silk", { amt = 100 }),
    ev(2, "buy", "Silk", { amt = 200 }),
    ev(3, "post", "Silk", { dep = 1 }), -- lot 1
    ev(4, "post", "Silk", { dep = 1 }), -- lot 2
    ev(5, "cancel", "Silk", { cost = 0 }), -- lot 1 back to unposted
    ev(6, "sold", "Silk", { amt = 500 }),
  })
  -- lot 1 is older but unposted; lot 2 is still posted, so lot 2 sells
  eq(#r.flips, 1)
  eq(r.flips[1].cost, 200)
  eq(#r.open, 1)
  eq(r.open[1].cost, 100)
end)

T("replay: sold with only unposted lots takes the oldest", function()
  local r = L.replay({
    ev(1, "buy", "Silk", { amt = 100 }),
    ev(2, "buy", "Silk", { amt = 200 }),
    ev(3, "sold", "Silk", { amt = 500 }),
  })
  eq(r.flips[1].cost, 100)
  eq(#r.open, 1)
  eq(r.open[1].cost, 200)
end)

T("replay: names are independent and open is oldest first across names", function()
  local r = L.replay({
    ev(1, "buy", "Y", { amt = 10 }),
    ev(2, "buy", "X", { amt = 20 }),
    ev(3, "buy", "Y", { amt = 30 }),
    ev(4, "buy", "Z", { amt = 40 }),
    ev(5, "post", "Z", { dep = 1 }),
    ev(6, "sold", "Z", { amt = 99 }),
  })
  eq(#r.flips, 1)
  eq(r.flips[1].name, "Z")
  -- interleaved names stay in buy order, not grouped by name
  eq(#r.open, 3)
  eq(r.open[1].name, "Y")
  eq(r.open[1].buyT, 1)
  eq(r.open[2].name, "X")
  eq(r.open[2].buyT, 2)
  eq(r.open[3].name, "Y")
  eq(r.open[3].buyT, 3)
  eq(r.open[1].farmed, false)
  eq(r.open[1].posted, false)
end)

T("summary: filters farmed and window, medians are plain averages", function()
  local now = 10 * 86400
  local flips = {
    { sellT = now - 1 * 86400, profit = 100, roi = 0.5, held = 10, farmed = false },
    { sellT = now - 2 * 86400, profit = -40, roi = -0.2, held = 20, farmed = false },
    { sellT = now - 3 * 86400, profit = 60, roi = 0.1, held = 40, farmed = false },
    { sellT = now - 4 * 86400, profit = 500, roi = 9, held = 5, farmed = true },
    { sellT = now - 9 * 86400, profit = 1000, roi = 1, held = 1000, farmed = false },
  }
  local s = L.summary(flips, now, 5)
  eq(s.n, 3)
  eq(s.profit, 120)
  eq(s.wins, 2)
  near(s.winRate, 2 / 3, 1e-12)
  near(s.medianROI, 0.1, 1e-12)
  eq(s.medianHold, 20)

  s = L.summary(flips, now) -- all non-farmed: 4 flips
  eq(s.n, 4)
  eq(s.profit, 1120)
  near(s.medianROI, 0.3, 1e-12) -- (0.1 + 0.5) / 2, not floored
  eq(s.medianHold, 30) -- (20 + 40) / 2

  s = L.summary(flips, now, 1) -- boundary: sellT > now - 86400 is exclusive
  eq(s.n, 0)
  eq(s.winRate, nil)
  eq(s.medianROI, nil)
  eq(s.medianHold, nil)
  eq(s.profit, 0)
end)

T("summary: a zero-profit flip counts in n but is not a win", function()
  local s = L.summary({
    { sellT = 1, profit = 0, roi = 0, held = 0, farmed = false },
    { sellT = 2, profit = 5, roi = 0.4, held = 0, farmed = false },
  }, 10)
  eq(s.n, 2)
  eq(s.wins, 1)
  near(s.winRate, 0.5, 1e-12)
end)

T("summary: skips nil roi in the roi median", function()
  local s = L.summary({
    { sellT = 1, profit = 5, roi = nil, held = 0, farmed = false },
    { sellT = 2, profit = 5, roi = 0.4, held = 0, farmed = false },
  }, 10)
  eq(s.n, 2)
  near(s.medianROI, 0.4, 1e-12)
end)

T("openStats: tied up and stale", function()
  local now = 100 * 86400
  local s = L.openStats({
    { buyT = now - 8 * 86400, cost = 100, sunk = 5, posts = 0 }, -- old
    { buyT = now - 7 * 86400, cost = 200, sunk = 0, posts = 0 }, -- exactly 7 days: not stale
    { buyT = now - 1, cost = 50, sunk = 30, posts = 3 }, -- 3 posts
    { buyT = now - 1, cost = 10, sunk = 0, posts = 2 },
  }, now)
  eq(s.lots, 4)
  eq(s.tiedUp, 395)
  eq(s.stale, 2)
  local e = L.openStats({}, now)
  eq(e.lots, 0)
  eq(e.tiedUp, 0)
  eq(e.stale, 0)
end)

T("subjectPattern: anchors, escapes, captures", function()
  eq(L.subjectPattern("Auction successful: %s"), "^Auction successful: (.+)$")
  eq(L.subjectPattern("a.b (c) %s [x]-y"), "^a%.b %(c%) (.+) %[x%]%-y$")
  eq(("Auction successful: Linen Cloth"):match(L.subjectPattern("Auction successful: %s")), "Linen Cloth")
  -- every magic character is escaped, including % itself
  eq(L.subjectPattern("a^b$c*d+e?f%g %s"), "^a%^b%$c%*d%+e%?f%%g (.+)$")
  eq(("Auction successful: x %"):match(L.subjectPattern("Auction successful: %s %")), "x")
  eq(("Auction successful: x"):match(L.subjectPattern("Auction successful: %s %")), nil)
  eq(("XAuction successful: Linen"):match(L.subjectPattern("Auction successful: %s")), nil)
  eq(("a.b (c) Foo [x]-y"):match(L.subjectPattern("a.b (c) %s [x]-y")), "Foo")
  eq(("aXb (c) Foo [x]-y"):match(L.subjectPattern("a.b (c) %s [x]-y")), nil)
end)

T("parseSubject: kind and item name, first match, nil otherwise", function()
  local fmts = {
    sold = "Auction successful: %s",
    expired = "Auction expired: %s",
    won = "Auction won: %s",
    removed = "Auction cancelled: %s",
  }
  local k, n = L.parseSubject("Auction successful: Linen Cloth", fmts)
  eq(k, "sold")
  eq(n, "Linen Cloth")
  k, n = L.parseSubject("Auction expired: Bolt of Silk of the Eagle", fmts)
  eq(k, "expired")
  eq(n, "Bolt of Silk of the Eagle")
  k, n = L.parseSubject("Auction won: Ore", fmts)
  eq(k, "won")
  k, n = L.parseSubject("Auction cancelled: Ore", fmts)
  eq(k, "removed")
  eq(n, "Ore")
  local k3, n3, c3 = L.parseSubject("Auction successful: Iron Ore (35)", fmts)
  eq(k3, "sold"); eq(n3, "Iron Ore", "stack count stripped"); eq(c3, 35)
  eq(select(3, L.parseSubject("Auction successful: Linen Cloth", fmts)), 1, "single item count 1")
  eq(L.parseSubject("Hello friend", fmts), nil)
  eq(L.parseSubject("Auction won: Ore", { sold = "Auction successful: %s" }), nil)
end)

T("csv: header, numbers, rounding", function()
  local r = L.replay({
    ev(1000, "buy", "Linen", { amt = 500 }),
    ev(2000, "post", "Linen", { dep = 20 }),
    ev(5000, "sold", "Linen", { amt = 800 }),
  })
  eq(L.csv(r.flips),
    "name,bought,sold,cost,sunk,net,profit,roi,held_hours,posts\n" ..
    "Linen,1000,5000,500,20,800,280,0.54,1.1,1")
  eq(L.csv({}), "name,bought,sold,cost,sunk,net,profit,roi,held_hours,posts")
end)

T("csv: quoting and empty roi", function()
  local out = L.csv({
    { name = 'Foo, "Bar"', buyT = 0, sellT = 3600, cost = 0, sunk = 0, net = 5, profit = 5, roi = nil, held = 3600, posts = 0 },
    { name = 'Say "hi"', buyT = 0, sellT = 7200, cost = 1, sunk = 1, net = 5, profit = 3, roi = 1.5, held = 7200, posts = 2 },
    { name = "Plain", buyT = 0, sellT = 1, cost = 1, sunk = 0, net = 1, profit = 0, roi = 0, held = 0, posts = 0 },
  })
  local lines = {}
  for line in (out .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
  eq(#lines, 4)
  eq(lines[2], '"Foo, ""Bar""",0,3600,0,0,5,5,,1.0,0')
  eq(lines[3], '"Say ""hi""",0,7200,1,1,5,3,1.50,2.0,2')
  eq(lines[4], "Plain,0,1,1,0,1,0,0.00,0.0,0")
end)

T("sortEvents: stable by t, unnamed entries dropped, same tables", function()
  local a, b, c = { t = 5, name = "A" }, { t = 3, name = "B" }, { t = 5, name = "C" }
  local d, e = { t = 3, name = "D" }, { t = 1, name = "" }
  local log = { a, b, { t = 0 }, c, e, d, { t = 2, name = 7 } }
  local s = L.sortEvents(log)
  eq(#s, 4)
  eq(s[1], b); eq(s[2], d); eq(s[3], a); eq(s[4], c)
  eq(#log, 7, "log untouched")
  eq(#L.sortEvents({}), 0)
end)

T("newMail: records expiries, a re-read within 120 s matches, money and subject count", function()
  local seen = {}
  eq(L.newMail(seen, {}, "S", 100, 1199), true, "first read")
  eq(#seen["S|100"], 1); eq(seen["S|100"][1], 1199)
  eq(L.newMail(seen, {}, "S", 100, 1200), false, "+1 s, a later pass")
  eq(L.newMail(seen, {}, "S", 100, 1079), false, "-120 s")
  eq(L.newMail(seen, {}, "S", 100, 1320), true, "+121 s is another mail")
  eq(L.newMail(seen, {}, "S", 101, 1199), true, "different money")
  eq(L.newMail(seen, {}, "T", 100, 1199), true, "different subject")
  eq(#seen["S|100"], 2)
end)

T("newMail: identical mails count once each per pass, in any later pass", function()
  local seen, used = {}, {}
  -- two copies sold in the same second, one a second later, one two minutes later
  for _, e in ipairs({ 1000, 1000, 1001, 1120 }) do eq(L.newMail(seen, used, "S", 5, e), true, "new " .. e) end
  eq(#seen["S|5"], 4)
  for drift = -1, 1 do
    used = {}
    for _, e in ipairs({ 1000, 1000, 1001, 1120 }) do eq(L.newMail(seen, used, "S", 5, e + drift), false, "re-read " .. e) end
    eq(L.newMail(seen, used, "S", 5, 1002 + drift), true, "a fifth mail 2 s after the third")
    table.remove(seen["S|5"])
  end
  -- five sales just over two minutes apart, each read after the one before was taken
  seen = {}
  for k = 0, 4 do eq(L.newMail(seen, {}, "S", 5, 5000 + k * 121), true, "sale " .. k) end
end)

T("postDuration: by seconds left", function()
  eq(L.postDuration(7200 - 30, nil, nil, 30), 1)
  eq(L.postDuration(28800 - 3600, nil, nil, 3590), 2)
  eq(L.postDuration(86400 - 50000, 0, 0, 50010), 3, "seconds win over a band")
  eq(L.postDuration(7200 - 100, nil, nil, 700), 1, "600 s over: still in")
  eq(L.postDuration(7200 - 100, nil, nil, 701), nil, "601 s over: nil")
  eq(L.postDuration(7200 - 701, nil, nil, 0), nil, "601 s under: nil")
  eq(L.postDuration(50000, nil, nil, 0), nil, "between durations")
end)

local SHORT, MEDIUM, LONG, VLONG = { 0, 1800 }, { 1800, 7200 }, { 7200, 43200 }, { 43200, 172800 }
T("postDuration: by band", function()
  eq(L.postDuration(nil, MEDIUM[1], MEDIUM[2], 5), 1, "fresh 2 h in Medium")
  eq(L.postDuration(nil, LONG[1], LONG[2], 120), 2, "fresh 8 h in Long")
  eq(L.postDuration(nil, VLONG[1], VLONG[2], 5), 3, "fresh 24 h in VeryLong")
  eq(L.postDuration(nil, LONG[1], LONG[2], 13 * 3600), 3, "24 h auction 13 h later")
  eq(L.postDuration(nil, SHORT[1], SHORT[2], 6000), 1, "2 h auction near its end")
  eq(L.postDuration(nil, LONG[1], LONG[2], 0), 2, "8 h in Long at once: a 2 h is never above Medium")
  eq(L.postDuration(nil, 7200, 43200, 43140), 3, "24 h: 60 s over the band top is still in")
  eq(L.postDuration(nil, 7200, 43200, 43139), nil, "61 s over is not")
  eq(L.postDuration(nil, LONG[1], LONG[2], 59), 2, "8 h in Long 59 s later")
  eq(L.postDuration(nil, LONG[1], LONG[2], 43170), 3, "24 h auction 30 s past Long's top: the 60 s slack")
  eq(L.postDuration(nil, 0, 172800, 30), nil, "ambiguous: a band all three fit")
  eq(L.postDuration(nil, SHORT[1], SHORT[2], 0), nil, "no candidate")
  eq(L.postDuration(nil, nil, nil, 10), nil, "nothing known")
  eq(L.postDuration(nil, LONG[1], nil, 10), nil, "half a band")
end)

T("byItem: groups non-farmed flips, best first, ties by name", function()
  local rows = L.byItem({
    { name = "B", profit = 100 },
    { name = "A", profit = -30, farmed = false },
    { name = "B", profit = -20 },
    { name = "C", profit = 500, farmed = true },
    { name = "D", profit = 80 },
    { name = "A", profit = 110 },
    { name = "E", profit = 0 },
  })
  eq(#rows, 4)
  eq(rows[1].name, "A"); eq(rows[1].n, 2); eq(rows[1].profit, 80); eq(rows[1].wins, 1)
  eq(rows[2].name, "B"); eq(rows[2].n, 2); eq(rows[2].profit, 80); eq(rows[2].wins, 1)
  eq(rows[3].name, "D"); eq(rows[3].wins, 1)
  eq(rows[4].name, "E"); eq(rows[4].wins, 0, "zero profit is not a win")
  eq(#L.byItem({}), 0)
end)

T("byItem: median ROI and hold, last sale; farmed and nil ROIs left out", function()
  local rows = L.byItem({
    { name = "A", profit = 50, roi = 0.5, held = 3600, sellT = 300 },
    { name = "A", profit = -10, roi = -0.1, held = 7200, sellT = 900 },
    { name = "A", profit = 40, roi = 0.4, held = 100, sellT = 500 }, -- out of sell order: lastSell is still the max
    { name = "A", profit = 900, roi = 9, held = 1, sellT = 5000, farmed = true },
    { name = "B", profit = 20, held = 60, sellT = 50 },              -- no ROI (zero basis)
    { name = "B", profit = 30, roi = 0.25, held = 120, sellT = 70 },
  })
  eq(rows[1].name, "A"); eq(rows[1].medianROI, 0.4, "odd count: the middle"); eq(rows[1].medianHold, 3600)
  eq(rows[1].lastSell, 900, "newest sale, farmed excluded")
  eq(rows[2].name, "B"); eq(rows[2].medianROI, 0.25, "nil ROI skipped"); eq(rows[2].medianHold, 90, "even count: the mean of two")
  eq(rows[2].lastSell, 70)
  local one = L.byItem({ { name = "C", profit = 1, held = 5, sellT = 9 } })[1]
  eq(one.medianROI, nil, "no ROI at all"); eq(one.medianHold, 5)
end)

T("replay: a fee (our Cancel's cost) adds to the oldest posted lot's sunk; posted unchanged", function()
  local r = L.replay({
    ev(1, "buy", "Ore", { amt = 100 }),
    ev(2, "buy", "Ore", { amt = 200 }),
    ev(3, "post", "Ore", { dep = 5 }), -- the first lot
    ev(4, "post", "Ore", { dep = 6 }), -- the second
    ev(5, "fee", "Ore", { cost = 30 }),
  })
  eq(r.open[1].sunk, 35, "the oldest posted lot")
  eq(r.open[2].sunk, 6, "not the next")
  eq(r.open[1].posted, true, "a fee leaves posted alone")
  eq(r.open[1].posts, 1, "and is not a post")
  r = L.replay({
    ev(1, "buy", "Ore", { amt = 100 }),
    ev(2, "buy", "Ore", { amt = 200 }),
    ev(3, "post", "Ore", { dep = 5 }), -- the first lot
    ev(4, "post", "Ore", { dep = 6 }), -- the second
    ev(5, "cancel", "Ore", { cost = 0 }), -- the first is back in the bags; the second is still listed
    ev(6, "fee", "Ore", { cost = 30 }),
  })
  eq(r.open[1].sunk, 5, "not the older unposted lot")
  eq(r.open[2].sunk, 36, "the oldest posted one")
  eq(r.open[1].posted, false); eq(r.open[2].posted, true)
  r = L.replay({
    ev(1, "buy", "Ore", { amt = 100 }),
    ev(2, "buy", "Ore", { amt = 200 }),
    ev(3, "fee", "Ore", { cost = 30 }),
  })
  eq(r.open[1].sunk, 30, "no posted lot: the oldest lot")
  eq(r.open[2].sunk, 0)
  eq(r.open[1].posted, false, "still unposted")
  r = L.replay({
    ev(1, "buy", "Silk", { amt = 100 }),
    ev(2, "fee", "Ore", { cost = 30 }),
  })
  eq(#r.open, 1, "no lot of that name: ignored, no farmed lot made"); eq(r.open[1].sunk, 0)
  r = L.replay({
    ev(1, "buy", "Ore", { amt = 100 }),
    ev(2, "post", "Ore", { dep = 5 }),
    ev(3, "fee", "Ore", { cost = 30 }),
    ev(4, "cancel", "Ore", { cost = 0 }), -- the mail's cancel unposts it
    ev(5, "post", "Ore", { dep = 5 }),
    ev(6, "sold", "Ore", { amt = 400 }),
  })
  eq(r.flips[1].sunk, 40, "deposits and the fee")
  eq(r.flips[1].profit, 400 - 100 - 40)
end)

-- phase 2b ------------------------------------------------------------------------------------------------
T("summary: medianProfit over the counted flips (odd, even, none)", function()
  local function fl(p, farmed) return { profit = p, sellT = 100, held = 10, farmed = farmed } end
  eq(L.summary({ fl(5), fl(-1), fl(9), fl(100, true) }, 200).medianProfit, 5, "odd; farmed left out")
  eq(L.summary({ fl(5), fl(-1), fl(9), fl(1) }, 200).medianProfit, 3, "even: the mean of the middle two")
  eq(L.summary({}, 200).medianProfit, nil, "none")
  eq(L.summary({ fl(5) }, 200 + 8 * 86400, 7).medianProfit, nil, "outside the range")
end)

T("daysHeld: a part day counts whole, a same-day sale as 1", function()
  eq(L.daysHeld(0), 1); eq(L.daysHeld(86400), 1); eq(L.daysHeld(86401), 2); eq(L.daysHeld(3 * 86400), 3)
end)

T("byItem with baseOf: suffixes of one base merged, n / profit / days summed, sfx by profit; without baseOf unchanged", function()
  local function fl(name, p, held, farmed) return { name = name, profit = p, held = held, sellT = 1, farmed = farmed } end
  local flips = { fl("Lofty Legguards of the Defender", 300, 3600), fl("Lofty Legguards of the Wolf", 900, 86401),
    fl("Lofty Legguards of the Defender", -100, 90000), fl("Robe", 50, 10), fl("Lofty Legguards of the Wolf", 7, 1, true) }
  local function base(n) return (n:gsub(" of the %a+$", "")) end
  local rows = L.byItem(flips, base)
  eq(#rows, 2); eq(rows[1].name, "Lofty Legguards", "by profit, highest first")
  eq(rows[1].n, 3); eq(rows[1].profit, 1100); eq(rows[1].days, 1 + 2 + 2, "daysHeld summed")
  eq(#rows[1].sfx, 2); eq(rows[1].sfx[1].sfx, "of the Wolf", "most profit first, not by name"); eq(rows[1].sfx[1].profit, 900)
  eq(rows[1].sfx[2].n, 2); eq(rows[1].sfx[2].name, "Lofty Legguards of the Defender"); eq(rows[1].sfx[2].profit, 200)
  eq(rows[2].name, "Robe"); eq(rows[2].sfx[1].sfx, nil, "a name that is its base has no suffix")
  local plain = L.byItem(flips)
  eq(#plain, 3, "without baseOf: one row per name"); eq(plain[1].sfx, nil); eq(plain[1].days, nil)
end)

-- Phase 3 (docs/V2_PHASE3_SPEC.md 6.3, 14): the fair value of a post reaches its flip; cancels of posted lots
T("replay: a flip carries the fair of its lot's last post; a post without fair keeps the one before", function()
  local function post(t, fair) local e = ev(t, "post", "Legs", { dep = 10, amt = 900 }); e.fair = fair; return e end
  local r = L.replay({
    ev(100, "buy", "Legs", { amt = 500 }), post(200, 700), ev(300, "expired", "Legs"), post(400, 750),
    ev(500, "sold", "Legs", { amt = 850 }),
    ev(600, "buy", "Legs", { amt = 500 }), post(700, 800), ev(800, "expired", "Legs"), post(900, nil),
    ev(1000, "sold", "Legs", { amt = 850 }),
    ev(1100, "post", "Farmed", { amt = 50 }), ev(1200, "sold", "Farmed", { amt = 40 }),
  })
  eq(r.flips[1].fair, 750, "the last post's fair"); eq(r.flips[2].fair, 800, "kept when the last post had none")
  eq(r.flips[3].fair, nil, "no fair recorded: none")
  eq(#r.cancels, 0)
end)

T("replay: r.cancels gets { key, ask, t } from a cancel of a posted lot; none from a fee or a cancel with no posted lot", function()
  local function keyed(e, key) e.key = key; return e end
  local r = L.replay({
    ev(100, "buy", "Belt", { amt = 500 }), keyed(ev(200, "post", "Belt", { dep = 10, amt = 39900 }), "3842:b1"),
    ev(250, "fee", "Belt", { cost = 100 }), -- AUCTION_CANCELED's fee: the lot stays posted until the mail
    ev(300, "cancel", "Belt"),
    ev(400, "cancel", "Belt"), -- nothing posted any more
    ev(500, "cancel", "Nothing"),
  })
  eq(#r.cancels, 1, "one cancel of a posted lot")
  local c = r.cancels[1]
  eq(c.key, "3842:b1"); eq(c.ask, 39900); eq(c.t, 300)
  eq(r.open[1].posted, false, "unposted by the mail"); eq(r.open[1].ask, nil)
  eq(r.open[1].sunk, 110, "the deposit and the fee")
end)

T("replay: expires and cancels each carry the post's key and unit ask and the mail's time, oldest posted lot first", function()
  local function post(t, amt, key) return { t = t, e = "post", name = "Mail", amt = amt, key = key, dep = 1 } end
  local r = L.replay({ ev(1, "buy", "Mail", { amt = 100 }), ev(2, "buy", "Mail", { amt = 100 }), post(3, 900, "7:b1"),
    post(4, 800, "7:b2"), ev(5, "expired", "Mail"), ev(6, "cancel", "Mail", { cost = 0 }), post(7, 700, "7:b1"),
    ev(8, "expired", "Mail"), ev(9, "expired", "Mail") })
  local function list(t)
    local o = {}
    for i, x in ipairs(t) do o[i] = x.key .. " " .. x.ask .. " " .. x.t end
    return table.concat(o, ", ")
  end
  eq(list(r.expires), "7:b1 900 5, 7:b1 700 8", "the oldest posted lot first; an expiry with no posted lot is dropped")
  eq(list(r.cancels), "7:b2 800 6")
  r = L.replay({ ev(1, "buy", "Mail", { amt = 100 }), post(2, nil, "7:b1"), ev(3, "expired", "Mail") })
  eq(#r.expires, 0, "no ask: no expiry outcome")
end)

-- L.upAt: your posts up at a scan's time (docs/V2_SELL_FOCUS_SPEC.md 7.2, 15.2)
local function post(t, name, key, amt, dur, qty)
  return { t = t, e = "post", name = name, key = key, amt = amt, dur = dur, qty = qty }
end
local function names(list)
  local t = {}
  for i, p in ipairs(list) do t[i] = p.name .. "@" .. p.t .. (p.closed and ("/" .. p.closed) or "") end
  return table.concat(t, " ")
end

T("upAt: posted before T, its duration not run out, not closed before T", function()
  local T0 = 100000
  local up = L.upAt({
    post(T0 - 100, "A", "1:b1", 500, 1), -- 2 h, up
    post(T0, "B", "2:b1", 500, 1), -- posted at T: not up
    post(T0 + 60, "C", "3", 500, 3), -- after T
    post(T0 - 7200, "D", "4", 500, 1), -- 2 h ran out exactly at T: not up
    post(T0 - 7199, "E", "5", 500, 1), -- 1 s left at T: up
    post(T0 - 28800, "F", "6", 500, 2), post(T0 - 28799, "G", "7", 500, 2), -- 8 h: out at T / 1 s left
    post(T0 - 86399, "H", "8", 500, 3), post(T0 - 86399, "I", "9", 500), -- 24 h; no dur counts as 24 h
    post(T0 - 86400, "J", "10", 500),
  }, T0)
  eq(names(up), "A@99900 E@92801 G@71201 H@13601 I@13601")
  eq(up[1].key, "1:b1"); eq(up[1].ask, 500); eq(up[1].dur, 1); eq(up[4].dur, 3); eq(up[5].dur, nil)
end)

T("upAt: a sale, expiry or cancel logged before T closes the post; at or after T it stays up, with closed", function()
  local T0 = 100000
  local log = {}
  for i, e in ipairs({ "sold", "expired", "cancel" }) do
    log[#log + 1] = post(T0 - 1000, "Before " .. e, "1:b" .. i, 900, 2)
    log[#log + 1] = { t = T0 - 1, e = e, name = "Before " .. e }
    log[#log + 1] = post(T0 - 1000, "At " .. e, "2:b" .. i, 900, 2)
    log[#log + 1] = { t = T0, e = e, name = "At " .. e }
    log[#log + 1] = post(T0 - 1000, "After " .. e, "3:b" .. i, 900, 2)
    log[#log + 1] = { t = T0 + 5, e = e, name = "After " .. e }
  end
  log[#log + 1] = post(T0 - 1000, "Fee", "4", 900, 2)
  log[#log + 1] = { t = T0 - 500, e = "fee", name = "Fee", cost = 100 } -- a fee closes nothing (the cancel mail does)
  log[#log + 1] = { t = T0 - 400, e = "buy", name = "Fee", amt = 10 }
  eq(names(L.upAt(L.sortEvents(log), T0)), "At sold@99000/sold After sold@99000/sold At expired@99000/expired "
    .. "After expired@99000/expired At cancel@99000/cancel After cancel@99000/cancel Fee@99000")
end)

T("upAt: closes pair FIFO per name; a post without key or amt is paired but not returned; asks are per unit", function()
  local up = L.upAt({
    post(1000, "Ring", "5:b2", 3000, 3), post(2000, "Ring", "5:b2", 4000, 3), post(3000, "Ring", "5:b2", 5000, 3),
    { t = 4000, e = "sold", name = "Ring" }, -- closes the oldest open one: 3000
    post(5000, "Belt", nil, 900, 3), post(6000, "Belt", "6", 800, 3), { t = 7000, e = "expired", name = "Belt" },
    post(8000, "Cape", "7", nil, 3), post(8500, "Hat", nil, 700, 3), -- Hat: still open at T, but no key
    post(9000, "Ore", "8", 1000, 3, 4), post(9500, "Ore", "8", 999, 3, 0),
    { t = 10000, e = "sold", name = "Nobody" }, -- no open post: nothing to close
  }, 50000)
  eq(names(up), "Ring@2000 Ring@3000 Belt@6000 Ore@9000 Ore@9500")
  eq(up[1].ask, 4000, "the oldest (3000) was the one sold"); eq(up[2].ask, 5000)
  eq(up[4].ask, 250, "unit ask: amt / qty"); eq(up[5].ask, 999, "qty 0 counts as 1")
end)

T("upAt on the real sample: the posts up at the 23:49 scan", function()
  local F = dofile(root .. "/tests/fixtures/sell_nearby.lua")
  local up = L.upAt(L.sortEvents(F.log), F.scanAt)
  local t = {}
  for i, p in ipairs(up) do t[i] = p.key .. "=" .. p.ask .. (p.closed and ("/" .. p.closed) or "") end
  -- Jade's 8 h post at 19:46 (expiry logged 04:00) and the four 22:5x posts (expiries at 04:10) were up, closed later;
  -- the five 23:00 posts are still open. Hyperion's 2 h post at 19:16 ran out at 21:16; every past sale closed before
  -- the scan, but the Holy Wrath Jade posted after it.
  eq(table.concat(t, " "), "14920:b12753=69999/expired 10382:b12759=259999/expired 10380:b12753=39899/expired "
    .. "10128:b12754=69999/expired 10168:b12755=69999/expired 14967:b12754=53500 14904:b12753=89999 14919:b12759=79999 "
    .. "14935:b12755=89999 10379:b12755=119999")
end)
