local _, ns = ...
local Core = ns.Core
local I = {}

-- Suggestion cards from data the addon already keeps (docs/PHASE6_SPEC.md A). Pure: the time and every value
-- come in `input` (docs/CORE_SPEC.md, Ideas.lua). Each rule is one local function, silent when its data is thin.
local DAY = 86400
local ORDER = { "REPEAT WINNER", "UNDERCUT", "STALE LOT", "FLOODED", "TREND", "TRAP", "FOCUS", "GOBLIN AH" } -- the mockup's
local RANK = {}
for i, k in ipairs(ORDER) do RANK[k] = i end
local HOUSE = { F = "the faction AH", G = "the goblin AH" }

-- "7g 10s", as the mockup writes money
local function money(c)
  local t, g, s, k = {}, math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then t[#t + 1] = g .. "g" end
  if s > 0 then t[#t + 1] = s .. "s" end
  if k > 0 or #t == 0 then t[#t + 1] = k .. "c" end
  return table.concat(t, " ")
end
local function pct(x) return math.floor(x * 100 + 0.5) .. "%" end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
local function days(d) return d < 1 and "under a day" or plural(math.floor(d + 0.5), "day") end

local function card(kind, id, title, why, score, action)
  return { id = kind .. ":" .. id, kind = kind, title = title, why = why, score = score, action = action }
end

-- One 24 h post's deposit in house h.
local function deposit(input, vendor, h) return Core.depositEstimate(vendor, 3, input.k, h == "G", input.copperOK) end

-- A saved search already finds this name: it has the name, or its text is in the name and its suffix list
-- (when it has one) holds the name's suffix. Limit: class, quality and level filters are not checked.
local function targeted(searches, name)
  local low = name:lower()
  for _, s in ipairs(searches) do
    if s.name == name then return true end
    local text, sfx = (s.text or ""):lower(), s.suffixes or {}
    if text ~= "" and low:find(text, 1, true) then
      if #sfx == 0 then return true end
      for _, x in ipairs(sfx) do if name:find(x, 1, true) then return true end end
    end
  end
  return false
end

-- Names you hold (open lots) or have sold (flips).
local function mine(input)
  local set = {}
  for _, l in ipairs(input.open) do set[l.name] = true end
  for _, f in ipairs(input.flips) do set[f.name] = true end
  return set
end

-- The hour with the most early disappearances per observed minute; nil under 3 observed hours or no sales.
local function bestHour(hours)
  if not hours then return nil end
  local best, rate, seen = nil, 0, 0
  for h = 0, 23 do
    local m = hours.mins[h] or 0
    if m > 0 then
      seen = seen + 1
      if (hours.early[h] or 0) / m > rate then best, rate = h, hours.early[h] / m end
    end
  end
  if seen >= 3 then return best end
end

-- Rules ------------------------------------------------------------------------------------------------------
-- At least 3 profitable flips and a 2/3 win rate, a market value here, and no saved search finding it yet.
local function repeatWinner(input, out)
  local h = input.house
  for _, it in ipairs(input.items) do
    local x = input.info[it.name]
    local m = x and x.market[h]
    if it.wins >= 3 and it.wins * 3 >= it.n * 2 and m and not targeted(input.searches, it.name) then
      local st = x.st or {}
      local max = Core.maxBuy(0.3, { market = m, cut = input.cut[h], deposit = deposit(input, x.vendor, h),
        str = st.str, copperOK = input.copperOK })
      local maxPct = math.floor(max * 100 / m) / 100 -- whole percent, rounded down: never above max
      if maxPct > 0 then
        -- the title in whole gold (over 1g), so a dismissal holds while the market value moves a little
        out[#out + 1] = card("REPEAT WINNER", it.name, "Snipe " .. it.name .. " under " .. money(max < 10000 and max or max - max % 10000),
          it.wins .. " of " .. plural(it.n, "flip") .. " profitable" .. ((st.obs or 0) >= 3 and (", " .. pct(st.str) .. " sell-through") or "")
          .. ". " .. money(max) .. " keeps a 30% return after the " .. pct(input.cut[h]) .. " cut and deposit.", it.profit,
          { text = "Create saved search", search = { name = it.name, text = x.base or it.name, maxPct = maxPct,
            suffixes = { x.base and Core.suffixOf(it.name, x.base) } } })
      end
    end
  end
end

-- An owned auction someone listed below.
local function undercut(input, out)
  local seen = {}
  for _, a in ipairs(input.owned) do
    if a.status == "undercut" and a.low and not seen[a.name] then
      seen[a.name] = true
      local x = input.info[a.name] or {}
      local d = x.st and Core.daysToSell(0, x.st.salesPerDay)
      out[#out + 1] = card("UNDERCUT", a.name, a.name .. ": lowest is now " .. money(a.low),
        "Yours is listed at " .. money(a.yours) .. "." .. (d and (" It usually sells in " .. days(d) .. " at the lowest price.") or "")
        .. (x.vendor and (" Reposting costs a " .. money(deposit(input, x.vendor, input.house)) .. " deposit.") or ""),
        a.yours - a.low, { text = "Open in Sell", name = a.name })
    end
  end
end

-- An open lot held over 7 days or posted 3+ times (L.openStats' stale). The title leaves out the day count, so
-- a dismissal holds while the lot only ages.
local function staleLot(input, out)
  local seen = {}
  for _, lot in ipairs(input.open) do
    local held = input.now - lot.buyT
    if not seen[lot.name] and (held > 7 * DAY or lot.posts >= 3) then
      seen[lot.name] = true
      local x, parts = input.info[lot.name] or {}, {}
      if held > 7 * DAY then parts[#parts + 1] = "held over a week" end
      if lot.posts >= 3 then parts[#parts + 1] = "posted " .. lot.posts .. " times" end
      local fast = x.sold and Core.median(x.sold)
      out[#out + 1] = card("STALE LOT", lot.name, lot.name .. ": " .. table.concat(parts, ", "),
        "Held " .. days(held / DAY) .. ", " .. plural(lot.posts, "post") .. "."
        .. ((x.vendor or 0) > 0 and (" Vendoring gets " .. money(x.vendor) .. ".") or "")
        .. (fast and (" Its early sales went for about " .. money(fast) .. ".") or ""), -- Limit: last 10 early prices, no week window
        lot.cost + lot.sunk, { text = "Open in Sell", name = lot.name })
    end
  end
end

-- An item you hold or have sold is in this house's flooded list.
local function flooded(input, out)
  local own, h = mine(input), bestHour(input.hours)
  local at = h and ("%02d:00"):format(h)
  for _, e in ipairs(input.flooded) do
    if own[e.name] then
      out[#out + 1] = card("FLOODED", e.name, "Hold " .. e.name .. (at and (" until " .. at .. " server time") or " for now"),
        e.n .. " listed now, " .. ("%.1f"):format(e.ratio) .. "× the usual."
        .. (at and (" Most early sales happen around " .. at .. " server time.") or ""), e.ratio)
    end
  end
end

-- Up 10%+ this week with at most 3 listed, for an item you hold or have sold.
local function trend(input, out)
  for name in pairs(mine(input)) do
    local x = input.info[name]
    local st, m = x and x.st, x and x.market[input.house]
    if st and st.trend and st.trend >= 0.1 and st.listings and st.listings <= 3 and m then
      out[#out + 1] = card("TREND", name, name .. " is up " .. pct(st.trend) .. " this week with thin supply",
        "Only " .. st.listings .. " listed. Pricing at 1.1× market value (" .. money(math.floor(m * 1.1)) .. ") is worth a try.", st.trend)
    end
  end
end

-- Core.isTrap for an item you hold or a saved search finds.
local function trap(input, out)
  local items, seen = {}, {}
  for _, it in ipairs(input.items) do items[it.name] = it end
  local function check(name)
    if seen[name] then return end
    seen[name] = true
    local x = input.info[name]
    local yes, why = Core.isTrap(items[name], x and x.st)
    if yes then
      out[#out + 1] = card("TRAP", name, "Avoid " .. name,
        why:sub(1, 1):upper() .. why:sub(2) .. ". It shows a TRAP badge in Snipe and tooltips.", 0)
    end
  end
  for _, l in ipairs(input.open) do check(l.name) end
  for name in pairs(input.info) do
    if targeted(input.searches, name) then check(name) end
  end
end

-- At least 10 non-farmed flips with a known slot in 30 days, across at least 2 slots: the top 3 slots by profit
-- per day held (summed profit over summed days held, at least an hour per slot).
local function focus(input, out)
  local by, list, n = {}, {}, 0
  for _, f in ipairs(input.flips) do
    local x = input.info[f.name]
    local slot = x and x.slot
    if slot and not f.farmed and f.sellT > input.now - 30 * DAY then
      if not by[slot] then
        by[slot] = { slot = slot, profit = 0, held = 0 }
        list[#list + 1] = by[slot]
      end
      by[slot].profit, by[slot].held, n = by[slot].profit + f.profit, by[slot].held + f.held, n + 1
    end
  end
  if n < 10 or #list < 2 then return end
  for _, s in ipairs(list) do s.perDay = s.profit / math.max(s.held / DAY, 1 / 24) end
  table.sort(list, function(a, b)
    if a.perDay ~= b.perDay then return a.perDay > b.perDay end
    return a.slot < b.slot
  end)
  if list[1].perDay <= 0 then return end
  local parts = {}
  for i = 1, math.min(3, #list) do parts[i] = list[i].slot .. " " .. ("%.1fg"):format(list[i].perDay / 10000) end
  out[#out + 1] = card("FOCUS", "slots", list[1].slot .. " items earn the most per day held",
    table.concat(parts, ", ") .. " per day held (last 30 days, " .. n .. " flips).", 0)
end

-- What one sale nets in house h: the buyout less that house's cut, less one 24 h deposit.
local function net(input, x, h) return Core.netSale(x.market[h], input.cut[h]) - deposit(input, x.vendor, h) end

-- An item you hold whose market value in the other house (both from scans, not your last sale) nets 10%+ more.
local function goblin(input, out)
  local here = input.house
  local other, seen = here == "F" and "G" or "F", {}
  for _, l in ipairs(input.open) do
    local x = input.info[l.name]
    if x and not seen[l.name] and x.market[here] and x.market[other] and x.src[here] ~= "S" and x.src[other] ~= "S" then
      seen[l.name] = true
      local a, b = net(input, x, here), net(input, x, other)
      if b > 0 and b * 10 >= a * 11 then
        out[#out + 1] = card("GOBLIN AH", l.name, l.name .. " sells higher in " .. HOUSE[other],
          "After the " .. pct(input.cut[other]) .. " cut and a " .. money(deposit(input, x.vendor, other)) .. " deposit there you clear about "
          .. money(b) .. ", " .. money(b - a) .. " more than here.", b - a)
      end
    end
  end
end

local RULES = { repeatWinner, undercut, staleLot, flooded, trend, trap, focus, goblin }

-- Build --------------------------------------------------------------------------------------------------------
-- The cards, minus dismissed ones, by kind (the mockup's order), then score (largest first), then id. Dismissals
-- 7+ days old are deleted from input.dismissed.
function I.build(input)
  local x = {}
  for k, v in pairs(input) do x[k] = v end
  for _, k in ipairs({ "flips", "open", "items", "owned", "flooded", "searches", "info", "dismissed" }) do x[k] = x[k] or {} end
  local out = {}
  for _, rule in ipairs(RULES) do rule(x, out) end
  local gone = x.dismissed
  for id, v in pairs(gone) do
    local d = type(v) == "string" and tonumber(v:match("^(%d+)|"))
    if not d or x.today - d >= 7 then gone[id] = nil end
  end
  local cards = {}
  for _, c in ipairs(out) do
    local v = gone[c.id]
    if not (v and v:match("^%d+|(.*)$") == c.title) then cards[#cards + 1] = c end
  end
  table.sort(cards, function(a, b)
    if a.kind ~= b.kind then return RANK[a.kind] < RANK[b.kind] end
    if a.score ~= b.score then return a.score > b.score end
    return a.id < b.id
  end)
  return cards
end

-- The X: hidden for 7 days, or until the card's title changes.
function I.dismiss(dismissed, c, today) dismissed[c.id] = today .. "|" .. c.title end

ns.Ideas = I
