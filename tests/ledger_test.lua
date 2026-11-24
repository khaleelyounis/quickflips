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
  eq(L.parseSubject("Hello friend", fmts), nil)
  eq(L.parseSubject("Auction won: Ore", { sold = "Auction successful: %s" }), nil)
end)

T("mailId: buckets expiry to 10 minutes", function()
  eq(L.mailId("S", 100, 1234), "S|100|1200")
  eq(L.mailId("S", 100, 1199), "S|100|600")
  eq(L.mailId("S", 100, 1200), "S|100|1200")
  eq(L.mailId("S", 100, 1234), L.mailId("S", 100, 1799))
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
