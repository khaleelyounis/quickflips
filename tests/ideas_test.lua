local I, C = ns.Ideas, ns.Core
local DAY, TODAY = 86400, 20000
local NOW = TODAY * DAY + 3600

-- An input with nothing in it; t's fields replace the defaults.
local function input(t)
  local x = { now = NOW, today = TODAY, house = "F", cut = { F = 0.05, G = 0.15 }, k = { 0.05, 0.20, 0.60 }, copperOK = false,
    flips = {}, open = {}, items = {}, info = {}, owned = {}, flooded = {}, searches = {}, dismissed = {} }
  for k, v in pairs(t or {}) do x[k] = v end
  return x
end
local function info(t) t.market, t.src = t.market or {}, t.src or {}; return t end
local function of(kind, t)
  local out = {}
  for _, c in ipairs(I.build(input(t))) do if c.kind == kind then out[#out + 1] = c end end
  return out
end
local function lot(name, f)
  f = f or {}
  return { name = name, buyT = f.buyT or NOW - DAY, cost = f.cost or 10000, sunk = f.sunk or 0, posts = f.posts or 0,
    posted = f.posted or false, farmed = f.farmed or false }
end
local function flip(name, f)
  f = f or {}
  return { name = name, sellT = f.sellT or NOW - DAY, profit = f.profit or 1000, held = f.held or DAY, farmed = f.farmed or false }
end

-- REPEAT WINNER --------------------------------------------------------------------------------------------
local CINCH = "Bandit Cinch of the Monkey"
local function winner(n, wins, more)
  local t = { items = { { name = CINCH, n = n, wins = wins, profit = 30000 } },
    info = { [CINCH] = info({ market = { F = 100000 }, st = { str = 0.5, obs = 4 }, vendor = 1000, base = "Bandit Cinch" }) } }
  for k, v in pairs(more or {}) do t[k] = v end
  return of("REPEAT WINNER", t)
end

T("ideas: REPEAT WINNER at 3 profitable flips and a 2/3 win rate, not below", function()
  eq(#winner(3, 3), 1, "3 of 3")
  eq(#winner(4, 3), 1, "3 of 4")
  eq(#winner(6, 4), 1, "exactly 2/3")
  eq(#winner(2, 2), 0, "2 profitable flips")
  eq(#winner(5, 3), 0, "3 of 5 is under 2/3")
  eq(#winner(7, 4), 0, "4 of 7 is under 2/3")
end)

T("ideas: REPEAT WINNER title, maxBuy and maxPct maths, action", function()
  local c = winner(3, 3)[1]
  -- maxBuy(0.3): net = floor(100000 * 0.95) - round(600 deposit x 2 posts) = 93800; floor(93800 / 1.3) = 72153
  eq(C.maxBuy(0.3, { market = 100000, cut = 0.05, deposit = 600, str = 0.5 }), 72153)
  eq(c.id, "REPEAT WINNER:" .. CINCH)
  eq(c.title, "Snipe " .. CINCH .. " under 7g", "whole gold in the title")
  local cheap = of("REPEAT WINNER", { items = { { name = CINCH, n = 3, wins = 3, profit = 1 } },
    info = { [CINCH] = info({ market = { F = 10000 }, vendor = 1000 }) } })[1]
  eq(cheap.title, "Snipe " .. CINCH .. " under 63s 84c", "under 1g: exact (8300 net / 1.3)")
  eq(c.why, "3 of 3 flips profitable, 50% sell-through. 7g 21s 53c keeps a 30% return after the 5% cut and deposit.")
  eq(c.score, 30000)
  local s = c.action.search
  eq(c.action.text, "Create saved search")
  eq(s.name, CINCH)
  eq(s.text, "Bandit Cinch", "base name")
  eq(s.maxPct, 0.72, "72153 / 100000, whole percent rounded down")
  eq(#s.suffixes, 1)
  eq(s.suffixes[1], "of the Monkey")
  -- a maxPct of whole percent never lets a price above maxBuy through Sniper's p <= market * maxPct
  eq(100000 * s.maxPct <= 72153, true)
end)

T("ideas: REPEAT WINNER without a base name searches the full name; silent without a market value", function()
  local t = { items = { { name = "Nightblade", n = 3, wins = 3, profit = 9000 } },
    info = { Nightblade = info({ market = { F = 1500000 }, vendor = 20000 }) } }
  local s = of("REPEAT WINNER", t)[1].action.search
  eq(s.text, "Nightblade")
  eq(#s.suffixes, 0)
  eq(s.maxPct, 0.71, "no stats: str 0.5, 2 deposits of 12000")
  t.info.Nightblade.market.F = nil
  eq(#of("REPEAT WINNER", t), 0, "no market value here")
  t.info.Nightblade.market.F, t.info.Nightblade.vendor = 100000, 78334
  -- deposit 47000 x 2 posts: net 1000, max 769, under 1% of the market: a 0% search would mean no limit
  eq(#of("REPEAT WINNER", t), 0, "maxPct rounds down to 0")
  t.info = {}
  eq(#of("REPEAT WINNER", t), 0, "no info at all")
  t.items = {}
  eq(#of("REPEAT WINNER", t), 0, "no flips")
end)

T("ideas: REPEAT WINNER is silent when a saved search already finds it", function()
  eq(#winner(3, 3, { searches = { { name = "x", text = "bandit cinch", suffixes = {} } } }), 0, "text, any case")
  eq(#winner(3, 3, { searches = { { name = "x", text = "Cinch", suffixes = { "of the Monkey" } } } }), 0, "text and suffix")
  eq(#winner(3, 3, { searches = { { name = CINCH, text = "", suffixes = {} } } }), 0, "same name")
  eq(#winner(3, 3, { searches = { { name = "x", text = "Cinch", suffixes = { "of the Bear" } } } }), 1, "another suffix")
  eq(#winner(3, 3, { searches = { { name = "Plate", text = "", suffixes = { "of the Monkey" } } } }), 1, "no text: a broad search")
end)

-- UNDERCUT -------------------------------------------------------------------------------------------------
T("ideas: UNDERCUT for an owned auction with status undercut only", function()
  local t = { owned = { { name = "Insignia", status = "undercut", yours = 340000, low = 310000 } },
    info = { Insignia = info({ st = { salesPerDay = 0.5 }, vendor = 2000 }) } }
  local c = of("UNDERCUT", t)[1]
  eq(c.id, "UNDERCUT:Insignia")
  eq(c.title, "Insignia: lowest is now 31g")
  eq(c.why, "Yours is listed at 34g. It usually sells in 2 days at the lowest price. Reposting costs a 12s deposit.")
  eq(c.score, 30000)
  eq(c.action.text, "Open in Sell")
  eq(c.action.name, "Insignia")
  for _, st in ipairs({ "lowest", "unchecked", "sold" }) do
    t.owned[1].status = st
    eq(#of("UNDERCUT", t), 0, st)
  end
end)

T("ideas: UNDERCUT without stats or vendor price keeps to what it knows; one card per name", function()
  local t = { owned = { { name = "Insignia", status = "undercut", yours = 340000, low = 310000 },
    { name = "Insignia", status = "undercut", yours = 350000, low = 310000 } } }
  local cards = of("UNDERCUT", t)
  eq(#cards, 1)
  eq(cards[1].why, "Yours is listed at 34g.")
  t.info = { Insignia = info({ st = { salesPerDay = 3 } }) }
  eq(of("UNDERCUT", t)[1].why, "Yours is listed at 34g. It usually sells in under a day at the lowest price.")
  t.owned = { { name = "Insignia", status = "undercut", yours = 340000 } }
  eq(#of("UNDERCUT", t), 0, "no lowest known")
end)

-- STALE LOT ------------------------------------------------------------------------------------------------
T("ideas: STALE LOT over 7 days held or 3 posts, not at 7 days or 2 posts", function()
  local function stale(f) return of("STALE LOT", { open = { lot("Robe of Power", f) } }) end
  eq(#stale({ buyT = NOW - 7 * DAY }), 0, "exactly 7 days")
  eq(#stale({ buyT = NOW - 7 * DAY - 1 }), 1, "a second over")
  eq(#stale({ posts = 2 }), 0, "2 posts")
  eq(#stale({ posts = 3 }), 1, "3 posts")
  eq(stale({ buyT = NOW - 7 * DAY - 1 })[1].title, "Robe of Power: held over a week")
  eq(stale({ posts = 3 })[1].title, "Robe of Power: posted 3 times")
  eq(stale({ buyT = NOW - 9 * DAY, posts = 4 })[1].title, "Robe of Power: held over a week, posted 4 times")
  eq(#of("STALE LOT", {}), 0, "no lots")
end)

T("ideas: STALE LOT reason, score and a title that does not change as the lot ages", function()
  local t = { open = { lot("Robe of Power", { buyT = NOW - 9 * DAY, posts = 3, cost = 150000, sunk = 3600 }),
    lot("Robe of Power", { buyT = NOW - 8 * DAY, posts = 3 }) },
    info = { ["Robe of Power"] = info({ vendor = 41000, sold = { 180000, 160000, 170000 } }) } }
  local cards = of("STALE LOT", t)
  eq(#cards, 1, "one card per name: the oldest lot")
  local c = cards[1]
  eq(c.id, "STALE LOT:Robe of Power")
  eq(c.why, "Held 9 days, 3 posts. Vendoring gets 4g 10s. Its early sales went for about 17g.")
  eq(c.score, 153600, "cost + sunk")
  eq(c.action.text, "Open in Sell")
  eq(c.action.name, "Robe of Power")
  t.now = NOW + 3 * DAY
  eq(of("STALE LOT", t)[1].title, c.title, "3 days later")
  t.info = {}
  eq(of("STALE LOT", t)[1].why, "Held 12 days, 3 posts.", "no vendor price, no early prices")
end)

-- FLOODED --------------------------------------------------------------------------------------------------
local function hours(obs)
  local h = { early = {}, mins = {} }
  for i = 0, 23 do h.early[i], h.mins[i] = 0, 0 end
  for i, x in pairs(obs) do h.mins[i], h.early[i] = x[1], x[2] end
  return h
end

T("ideas: FLOODED for a flooded item you hold or have sold, with the best post hour", function()
  local t = { flooded = { { name = "Sentinel Breastplate", n = 22, ratio = 2.2 } }, open = { lot("Sentinel Breastplate") },
    hours = hours({ [17] = { 60, 1 }, [18] = { 60, 5 }, [19] = { 30, 2 } }) }
  local c = of("FLOODED", t)[1]
  eq(c.id, "FLOODED:Sentinel Breastplate")
  eq(c.title, "Hold Sentinel Breastplate until 18:00 server time")
  eq(c.why, "22 listed now, 2.2× the usual. Most early sales happen around 18:00 server time.")
  eq(c.action, nil)
  t.open, t.flips = {}, { flip("Sentinel Breastplate") }
  eq(#of("FLOODED", t), 1, "sold before")
  t.flips = {}
  eq(#of("FLOODED", t), 0, "neither held nor sold")
  t.open = { lot("Sentinel Breastplate") }
  t.hours = hours({ [17] = { 60, 1 }, [18] = { 60, 5 } })
  eq(of("FLOODED", t)[1].title, "Hold Sentinel Breastplate for now", "2 observed hours: no best hour")
  eq(of("FLOODED", t)[1].why, "22 listed now, 2.2× the usual.")
  t.hours = hours({ [17] = { 60, 0 }, [18] = { 60, 0 }, [19] = { 30, 0 } })
  eq(of("FLOODED", t)[1].title, "Hold Sentinel Breastplate for now", "3 observed hours, no early sales: no best hour")
  t.hours = hours({ [17] = { 60, 3 }, [18] = { 30, 1 }, [19] = { 60, 3 } })
  eq(of("FLOODED", t)[1].title, "Hold Sentinel Breastplate until 17:00 server time", "a tie: the earlier hour")
  t.flooded = {}
  eq(#of("FLOODED", t), 0, "no flood list")
end)

-- TREND ----------------------------------------------------------------------------------------------------
T("ideas: TREND at +10% with at most 3 listed, not below", function()
  local function trend(tr, listed, more)
    local t = { flips = { flip("Nightblade") },
      info = { Nightblade = info({ market = { F = 140000 }, st = { trend = tr, listings = listed } }) } }
    for k, v in pairs(more or {}) do t[k] = v end
    return of("TREND", t)
  end
  local c = trend(0.1, 3)[1]
  eq(c.id, "TREND:Nightblade")
  eq(c.title, "Nightblade is up 10% this week with thin supply")
  eq(c.why, "Only 3 listed. Pricing at 1.1× fair value (15g 40s) is worth a try.")
  eq(#trend(0.0999, 3), 0, "just under 10%")
  eq(#trend(0.1, 4), 0, "4 listed")
  eq(#trend(nil, 2), 0, "no trend")
  eq(#trend(0.2, nil), 0, "no listing count")
  eq(#trend(0.2, 2, { flips = {} }), 0, "neither held nor sold")
  eq(#trend(0.2, 2, { flips = {}, open = { lot("Nightblade") } }), 1, "held")
end)

T("ideas: TREND at exactly +10% from Core.stats", function()
  local pts = {}
  for d = TODAY - 13, TODAY - 7 do pts[#pts + 1] = { d = d, min = 1000, med = 1000, n = 3, s = 0, early = 0, late = 0, new = 0 } end
  for d = TODAY - 2, TODAY do pts[#pts + 1] = { d = d, min = 1100, med = 1100, n = 3, s = 0, early = 0, late = 0, new = 0 } end
  local st = C.stats(C.encode(pts), TODAY)
  local t = { flips = { flip("Nightblade") }, info = { Nightblade = info({ market = { F = 1100 }, st = st }) } }
  eq(#of("TREND", t), 1, "median 1100 over 1000")
  pts[#pts].min, pts[#pts - 1].min, pts[#pts - 2].min = 1099, 1099, 1099
  t.info.Nightblade.st = C.stats(C.encode(pts), TODAY)
  eq(#of("TREND", t), 0, "1099 over 1000")
end)

-- TRAP -----------------------------------------------------------------------------------------------------
T("ideas: TRAP for an item you hold or a saved search finds", function()
  local t = { open = { lot("Robe of Power") }, items = { { name = "Robe of Power", n = 2, wins = 0, profit = -5000, medianROI = -0.1 } } }
  local c = of("TRAP", t)[1]
  eq(c.id, "TRAP:Robe of Power")
  eq(c.title, "Avoid Robe of Power")
  eq(c.why, "You lost money on 2 of 2 flips. It shows a Risky badge in Snipe and tooltips.")
  t.items[1].n = 1
  eq(#of("TRAP", t), 0, "1 flip")
  t.items[1].n = 2
  t.open, t.info = {}, { ["Robe of Power"] = info({}) }
  eq(#of("TRAP", t), 0, "not held, no search")
  t.searches = { { name = "Robes", text = "robe", suffixes = {} } }
  eq(#of("TRAP", t), 1, "a saved search finds it")
end)

T("ideas: TRAP on sell-through below 20% over 5 observations, not 4", function()
  local t = { open = { lot("Robe of Power") }, info = { ["Robe of Power"] = info({ st = { obs = 5, str = 0.19 } }) } }
  eq(of("TRAP", t)[1].why, "Only 19% of its listings sold, over 5 scans. It shows a Risky badge in Snipe and tooltips.")
  t.info["Robe of Power"].st.obs = 4
  eq(#of("TRAP", t), 0)
  eq(#of("TRAP", { open = { lot("Robe of Power") } }), 0, "no data")
end)

-- FOCUS ----------------------------------------------------------------------------------------------------
local function slotted()
  return { ["Belt"] = info({ slot = "Waist" }), ["Charm"] = info({ slot = "Trinket" }), ["Axe"] = info({ slot = "Two-Hand" }),
    ["Cape"] = info({ slot = "Back" }), ["Recipe"] = info({}) }
end

T("ideas: FOCUS per-day maths and the top 3 slots", function()
  local flips = {}
  for i = 1, 4 do flips[#flips + 1] = flip("Belt", { profit = 20000, held = DAY / 2 }) end -- 80000 over 2 days: 4.0g
  for i = 1, 3 do flips[#flips + 1] = flip("Charm", { profit = 9000, held = DAY }) end -- 27000 over 3 days: 0.9g
  flips[#flips + 1] = flip("Axe", { profit = 30000, held = 10 * DAY }) -- 0.3g
  flips[#flips + 1] = flip("Cape", { profit = 1000, held = 10 * DAY }) -- 0.01g: 4th, left out
  flips[#flips + 1] = flip("Axe", { profit = 0, held = 0 })
  local c = of("FOCUS", { flips = flips, info = slotted() })[1]
  eq(c.id, "FOCUS:slots")
  eq(c.title, "Waist items earn the most per day held")
  eq(c.why, "Waist 4.0g, Trinket 0.9g, Two-Hand 0.3g per day held (last 30 days, 10 flips).")
  -- a slot held under an hour in all counts as an hour
  local quick = { flip("Charm", { profit = 1000, held = 60 }) }
  for i = 1, 9 do quick[#quick + 1] = flip("Belt", { profit = 100, held = DAY }) end
  eq(of("FOCUS", { flips = quick, info = slotted() })[1].why, "Trinket 2.4g, Waist 0.0g per day held (last 30 days, 10 flips).")
end)

T("ideas: FOCUS needs 10 slotted flips in 30 days across 2 slots", function()
  -- two Charms then Belts; f changes the first Charm, so 2 slots remain either way
  local function n(count, f)
    local flips = { flip("Charm"), flip("Charm") }
    for i = 3, count do flips[#flips + 1] = flip("Belt") end
    for k, v in pairs(f or {}) do flips[1][k] = v end
    return #of("FOCUS", { flips = flips, info = slotted() })
  end
  eq(n(10), 1, "10 flips, 2 slots")
  eq(n(9), 0, "9 flips")
  eq(n(10, { farmed = true }), 0, "a farmed flip does not count")
  eq(n(11, { farmed = true }), 1, "10 others do")
  eq(n(10, { sellT = NOW - 30 * DAY }), 0, "sold exactly 30 days ago")
  eq(n(10, { sellT = NOW - 30 * DAY + 1 }), 1, "a second inside 30 days")
  eq(n(10, { name = "Recipe" }), 0, "a flip with no slot does not count")
  eq(n(11, { name = "Recipe" }), 1, "10 with a slot")
  local flips = {}
  for i = 1, 12 do flips[i] = flip("Belt") end
  eq(#of("FOCUS", { flips = flips, info = slotted() }), 0, "one slot")
  for i = 1, 6 do flips[i] = flip("Charm", { profit = -100 }) end
  for i = 7, 12 do flips[i] = flip("Belt", { profit = -50 }) end
  eq(#of("FOCUS", { flips = flips, info = slotted() }), 0, "no slot earns")
  for i = 1, 12 do flips[i].profit = 0 end
  eq(#of("FOCUS", { flips = flips, info = slotted() }), 0, "the best earns 0")
end)

-- GOBLIN AH ------------------------------------------------------------------------------------------------
T("ideas: GOBLIN AH cut and deposit maths", function()
  local t = { open = { lot("Nightblade") },
    info = { Nightblade = info({ market = { F = 1000000, G = 1300000 }, src = { F = "E", G = "M" }, vendor = 10000 }) } }
  -- here: 1000000 - 50000 cut - 6000 deposit = 944000; goblin: 1300000 - 195000 cut - 30000 (5x) deposit = 1075000
  local c = of("GOBLIN AH", t)[1]
  eq(c.id, "GOBLIN AH:Nightblade")
  eq(c.title, "Nightblade sells higher in the goblin AH")
  eq(c.why, "After the 15% cut and a 3g deposit there you clear about 107g 50s, 13g 10s more than here.")
  eq(c.score, 131000)
  t.house = "G"
  eq(#of("GOBLIN AH", t), 0, "at the goblin AH the faction AH nets less")
  t.info.Nightblade.market.F = 1300000
  eq(of("GOBLIN AH", t)[1].title, "Nightblade sells higher in the faction AH")
end)

T("ideas: GOBLIN AH at 10% more, not just under; no thin fair value in either house", function()
  -- no vendor price: 100 deposit each. Here 105368 - 5268 - 100 = 100000; there 129529 - 19429 - 100 = 110000
  local x = info({ market = { F = 105368, G = 129529 }, src = { F = "Some", G = "Some" } })
  local t = { open = { lot("Blade") }, info = { Blade = x } }
  eq(#of("GOBLIN AH", t), 1, "exactly 10% more")
  x.market.G = 129528
  eq(#of("GOBLIN AH", t), 0, "1c under")
  x.market.G = 200000
  x.src.G = "Thin"
  eq(#of("GOBLIN AH", t), 0, "thin evidence there")
  x.src.G, x.src.F = "Solid", "Thin"
  eq(#of("GOBLIN AH", t), 0, "nor here")
  x.src.F, x.market.G = "Solid", nil
  eq(#of("GOBLIN AH", t), 0, "no value there")
  x.market.G = 200000
  t.open, t.flips = {}, { flip("Blade") }
  eq(#of("GOBLIN AH", t), 0, "sold, not held")
  t.open, x.market.F, x.market.G = { lot("Blade") }, 50, 50
  eq(#of("GOBLIN AH", t), 0, "-57 there is not more than -52 here")
  x.market.F, x.market.G = 100, 117
  eq(#of("GOBLIN AH", t), 0, "0c there is not above 0, though -5c here")
  x.market.G = 118
  eq(#of("GOBLIN AH", t), 1, "1c there is above 0, and beats -5c here")
end)

-- Build: ids, sort, dismissal ------------------------------------------------------------------------------
-- One card of each kind.
local function all()
  local flips = {}
  for i = 1, 5 do flips[#flips + 1] = flip("Belt", { profit = 20000 }) end
  for i = 1, 5 do flips[#flips + 1] = flip("Charm", { profit = 5000 }) end
  local inf = slotted()
  inf.Cinch = info({ market = { F = 100000 }, vendor = 1000 })
  inf.Nightblade = info({ market = { F = 1000000, G = 1300000 }, src = { F = "E", G = "M" }, vendor = 10000,
    st = { trend = 0.12, listings = 2 } })
  inf.Robe = info({ st = { obs = 6, str = 0.1 } })
  return input({ flips = flips, info = inf,
    items = { { name = "Cinch", n = 3, wins = 3, profit = 9000 } },
    open = { lot("Robe", { posts = 3 }), lot("Nightblade"), lot("Plate") },
    owned = { { name = "Insignia", status = "undercut", yours = 340000, low = 310000 } },
    flooded = { { name = "Plate", n = 22, ratio = 2.2 } } })
end

T("ideas: one card of each kind, in the mockup's order", function()
  local kinds = {}
  for _, c in ipairs(I.build(all())) do kinds[#kinds + 1] = c.kind end
  eq(table.concat(kinds, ","), "REPEAT WINNER,UNDERCUT,STALE LOT,FLOODED,TREND,TRAP,FOCUS,GOBLIN AH")
end)

T("ideas: within a kind, score then id; ids stay as the title changes", function()
  local t = input({ owned = { { name = "B", status = "undercut", yours = 200, low = 100 }, { name = "A", status = "undercut", yours = 300, low = 100 },
    { name = "C", status = "undercut", yours = 400, low = 100 }, { name = "D", status = "undercut", yours = 200, low = 100 } } })
  local ids = {}
  for _, c in ipairs(I.build(t)) do ids[#ids + 1] = c.id end
  eq(table.concat(ids, ","), "UNDERCUT:C,UNDERCUT:A,UNDERCUT:B,UNDERCUT:D", "300, 200, then 100 A-Z")
  local a = winner(3, 3)[1]
  local b = of("REPEAT WINNER", { items = { { name = CINCH, n = 4, wins = 3, profit = 1 } },
    info = { [CINCH] = info({ market = { F = 90000 } }) } })[1]
  eq(b.id, a.id)
  eq(b.title ~= a.title, true)
end)

T("ideas: a dismissed card stays hidden 6 days, comes back on day 7 or with a new title", function()
  local t = all()
  local c = I.build(t)[1]
  I.dismiss(t.dismissed, c, TODAY - 6)
  eq(t.dismissed[c.id], (TODAY - 6) .. "|" .. c.title)
  eq(I.build(t)[1].kind, "UNDERCUT", "hidden on day 6")
  eq(#I.build(t), 7)
  I.dismiss(t.dismissed, c, TODAY - 7)
  eq(I.build(t)[1].id, c.id, "back on day 7")
  eq(t.dismissed[c.id], nil, "the old dismissal is deleted")
  I.dismiss(t.dismissed, c, TODAY)
  t.info.Cinch.market.F = 100500
  eq(I.build(t)[1].kind, "UNDERCUT", "a small market move keeps the title: still hidden")
  t.info.Cinch.market.F = 90000
  local again = I.build(t)[1]
  eq(again.id, c.id, "a new title shows it again")
  eq(t.dismissed[c.id] ~= nil, true, "kept until it expires")
  t.dismissed.junk = 5
  I.build(t)
  eq(t.dismissed.junk, nil, "a malformed entry is dropped")
end)

T("ideas: an empty input gives no cards", function()
  eq(#I.build({ now = NOW, today = TODAY, house = "F", cut = { F = 0.05, G = 0.15 }, k = { 0.05, 0.2, 0.6 } }), 0)
end)
