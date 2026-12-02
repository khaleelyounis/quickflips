local _, ns = ...
local L = {}

-- Replay events into closed flips and open lots. One global lot list in creation order
-- (events are time-sorted), so "oldest first" and per-name FIFO both fall out of a scan.
-- r.cancels: { key, ask, t } for each cancel mail that unposted a lot with an ask (a cancel is not a sale, Scan.lua);
-- r.expires: the same for each expired mail (the fair value's outcomes, docs/CORE_SPEC.md).
function L.replay(events)
  local lots, flips, cancels, expires = {}, {}, {}, {}

  -- posted: true = only posted lots, false = only unposted, nil = any
  local function oldest(name, posted)
    for i, lot in ipairs(lots) do
      if lot.name == name and (posted == nil or lot.posted == posted) then return lot, i end
    end
  end

  local function farmed(name, t)
    local lot = { name = name, buyT = t, cost = 0, sunk = 0, posts = 0, posted = false, farmed = true }
    lots[#lots + 1] = lot
    return lot
  end

  for _, ev in ipairs(events) do
    local name, t = ev.name, ev.t
    if ev.e == "buy" then
      lots[#lots + 1] = { name = name, buyT = t, cost = ev.amt or 0, sunk = 0, posts = 0, posted = false, farmed = false }
    elseif ev.e == "post" then
      local lot = oldest(name, false) or farmed(name, t)
      lot.sunk = lot.sunk + (ev.dep or 0)
      lot.posts = lot.posts + 1
      lot.posted = true
      if ev.amt then lot.ask = math.floor(ev.amt / math.max(ev.qty or 1, 1)) end -- the unit buyout asked (fair value)
      lot.key = ev.key or lot.key
      lot.fair = ev.fair or lot.fair -- the fair value when posted (Sell's markup)
    elseif ev.e == "expired" or ev.e == "cancel" then
      local lot = oldest(name, true)
      if lot then
        if lot.ask then table.insert(ev.e == "cancel" and cancels or expires, { key = lot.key, ask = lot.ask, t = t }) end
        lot.sunk = lot.sunk + (ev.cost or 0)
        lot.posted, lot.ask = false, nil
      end
    elseif ev.e == "fee" then -- a cancel's cost; the mail's own "cancel" event unposts the lot
      local lot = oldest(name, true) or oldest(name)
      if lot then lot.sunk = lot.sunk + (ev.cost or 0) end
    elseif ev.e == "sold" then
      local lot, i = oldest(name, true)
      if not lot then lot, i = oldest(name) end
      if not lot then
        lot = farmed(name, t)
        i = #lots
      end
      table.remove(lots, i)
      local net = ev.amt or 0
      local basis = lot.cost + lot.sunk
      local profit = net - basis
      flips[#flips + 1] = {
        name = name, buyT = lot.buyT, sellT = t, cost = lot.cost, sunk = lot.sunk, net = net,
        posts = lot.posts, farmed = lot.farmed, profit = profit,
        roi = basis ~= 0 and profit / basis or nil, held = t - lot.buyT, ask = lot.ask, key = lot.key, fair = lot.fair,
        house = ev.house, -- the sell record's house; nil on old records
      }
    end
  end
  return { flips = flips, open = lots, cancels = cancels, expires = expires }
end

local function median(list)
  local n = #list
  if n == 0 then return nil end
  local s = {}
  for i = 1, n do s[i] = list[i] end
  table.sort(s)
  if n % 2 == 1 then return s[(n + 1) / 2] end
  return (s[n / 2] + s[n / 2 + 1]) / 2
end

function L.summary(flips, now, days)
  local r = { n = 0, profit = 0, wins = 0 }
  local rois, holds, profits = {}, {}, {}
  for _, f in ipairs(flips) do
    if not f.farmed and (not days or f.sellT > now - days * 86400) then
      r.n = r.n + 1
      r.profit = r.profit + f.profit
      if f.profit > 0 then r.wins = r.wins + 1 end
      if f.roi then rois[#rois + 1] = f.roi end
      holds[#holds + 1] = f.held
      profits[#profits + 1] = f.profit
    end
  end
  r.winRate = r.n > 0 and r.wins / r.n or nil
  r.medianROI = median(rois)
  r.medianHold = median(holds)
  r.medianProfit = median(profits) -- the Ledger's "Typical flip"
  return r
end

function L.openStats(open, now)
  local r = { lots = #open, tiedUp = 0, stale = 0 }
  for _, lot in ipairs(open) do
    r.tiedUp = r.tiedUp + lot.cost + lot.sunk
    if now - lot.buyT > 7 * 86400 or lot.posts >= 3 then r.stale = r.stale + 1 end
  end
  return r
end

local function escape(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end

function L.subjectPattern(fmt)
  local out, pos = {}, 1
  while true do
    local a, b = fmt:find("%s", pos, true)
    if not a then break end
    out[#out + 1] = escape(fmt:sub(pos, a - 1))
    out[#out + 1] = "(.+)"
    pos = b + 1
  end
  out[#out + 1] = escape(fmt:sub(pos))
  return "^" .. table.concat(out) .. "$"
end

function L.parseSubject(subject, fmts)
  for _, kind in ipairs({ "sold", "expired", "won", "removed" }) do
    if fmts[kind] then
      local name = subject:match(L.subjectPattern(fmts[kind]))
      if name then
        local base, n = name:match("^(.-) %((%d+)%)$") -- stacks read "Iron Ore (35)" (AUCTION_MAIL_ITEM_STACK)
        if base then return kind, base, tonumber(n) end
        return kind, name, 1
      end
    end
  end
end

local function csvField(s)
  if s:find('[,"]') then return '"' .. s:gsub('"', '""') .. '"' end
  return s
end

function L.csv(flips)
  local lines = { "name,bought,sold,cost,sunk,net,profit,roi,held_hours,posts" }
  for _, f in ipairs(flips) do
    lines[#lines + 1] = table.concat({
      csvField(f.name), f.buyT, f.sellT, f.cost, f.sunk, f.net, f.profit,
      f.roi and string.format("%.2f", f.roi) or "",
      string.format("%.1f", f.held / 3600), f.posts,
    }, ",")
  end
  return table.concat(lines, "\n")
end

-- Named events only, by time; equal times keep log order (table.sort is not stable).
function L.sortEvents(log)
  local idx = {}
  for i, ev in ipairs(log) do
    if type(ev.name) == "string" and ev.name ~= "" then idx[#idx + 1] = i end
  end
  table.sort(idx, function(a, b)
    if log[a].t ~= log[b].t then return log[a].t < log[b].t end
    return a < b
  end)
  local out = {}
  for i, k in ipairs(idx) do out[i] = log[k] end
  return out
end

-- seen[subject|money] lists each mail's expiry. A re-read can be off by up to a minute or so (a
-- stale inbox snapshot after a /reload), while identical mails (copies of one item sold or expired
-- together) can be seconds apart or equal, so each stored expiry matches at most one mail per inbox
-- pass (`used`). Limit: an identical mail first read within 2 min of one already taken counts as
-- that one (a miss); a per-mail id would fix it, and the API has none. Lists grow in arrival order, so feeding a
-- pass's mails in expiry order pairs them up in order. Returns true for a new mail, and records it.
function L.newMail(seen, used, subject, money, expiresAt)
  local id = subject .. "|" .. money
  local list, taken = seen[id] or {}, used[id] or {}
  seen[id], used[id] = list, taken
  for i, t in ipairs(list) do
    if not taken[i] and math.abs(t - expiresAt) <= 120 then
      taken[i] = true
      return false
    end
  end
  list[#list + 1] = expiresAt
  taken[#list] = true
  return true
end

local DURATIONS = { 7200, 28800, 86400 }

function L.postDuration(left, minS, maxS, elapsed)
  if left then
    -- durations are 6 h+ apart, so at most one is within 600 s
    for i, d in ipairs(DURATIONS) do
      if math.abs(left + elapsed - d) <= 600 then return i end
    end
  elseif minS and maxS then
    local hit
    for i, d in ipairs(DURATIONS) do
      -- time left is never above D - elapsed, so a 2 h auction is never in Long
      if d - elapsed > minS and d - elapsed <= maxS + 60 then
        if hit then return nil end
        hit = i
      end
    end
    return hit
  end
end

-- Your posts that were up at time T (a scan's; docs/V2_SELL_FOCUS_SPEC.md 7.2), in post order: posted before T, its
-- duration not run out by T, and not closed (sold, expired, cancelled) by an event logged before T. events:
-- L.sortEvents(log). One FIFO of open posts per name; a close takes the oldest, as L.replay pairs them (a fee closes
-- nothing). Every post is paired; only one with a key and an ask is returned.
-- Limit: a post with no dur counts as 24 h; a cancel or sale done before T whose mail is read after it still counts
-- as up (its listing is not in the scan, so only a stranger's listing at exactly your price could be marked).
function L.upAt(events, T)
  local all, open = {}, {}
  for _, ev in ipairs(events) do
    if ev.e == "post" then
      local p = { name = ev.name, key = ev.key, t = ev.t, dur = ev.dur,
        ask = ev.amt and math.floor(ev.amt / math.max(ev.qty or 1, 1)) }
      all[#all + 1] = p
      open[ev.name] = open[ev.name] or {}
      table.insert(open[ev.name], p)
    elseif ev.e == "sold" or ev.e == "expired" or ev.e == "cancel" then
      local p = open[ev.name] and table.remove(open[ev.name], 1)
      if p then p.close = { e = ev.e, t = ev.t } end
    end
  end
  local out = {}
  for _, p in ipairs(all) do
    if p.key and p.ask and p.t < T and p.t + DURATIONS[p.dur or 3] > T and (not p.close or p.close.t >= T) then
      out[#out + 1] = { name = p.name, key = p.key, ask = p.ask, t = p.t, dur = p.dur, closed = p.close and p.close.e }
    end
  end
  return out
end

-- Days a flip was held for profit per day: a part day counts whole, a same-day sale as 1.
function L.daysHeld(s) return math.max(1, math.ceil(s / 86400)) end

-- Totals per item. baseOf(name) (the Ledger's Totals by item): one row per base item, all suffixes together, with
-- days (the flips' L.daysHeld summed) and sfx = its per-suffix { name, sfx, n, profit }, most profit first.
function L.byItem(flips, baseOf)
  local rows, byName, rois, holds = {}, {}, {}, {}
  for _, f in ipairs(flips) do
    if not f.farmed then
      local key = baseOf and baseOf(f.name) or f.name
      local r = byName[key]
      if not r then
        r = { name = key, n = 0, profit = 0, wins = 0 }
        if baseOf then r.days, r.sfx, r.parts = 0, {}, {} end
        byName[key], rois[key], holds[key] = r, {}, {}
        rows[#rows + 1] = r
      end
      if baseOf then
        r.days = r.days + L.daysHeld(f.held)
        local part = r.parts[f.name]
        if not part then
          local sfx = f.name ~= key and f.name:sub(1, #key + 1) == key .. " " and f.name:sub(#key + 2) or nil
          part = { name = f.name, sfx = sfx, n = 0, profit = 0 }
          r.parts[f.name], r.sfx[#r.sfx + 1] = part, part
        end
        part.n, part.profit = part.n + 1, part.profit + f.profit
      end
      r.n = r.n + 1
      r.profit = r.profit + f.profit
      if f.profit > 0 then r.wins = r.wins + 1 end
      local ro, h = rois[key], holds[key]
      ro[#ro + 1], h[#h + 1] = f.roi, f.held -- nil appends nothing
      if not r.lastSell or f.sellT > r.lastSell then r.lastSell = f.sellT end
    end
  end
  for _, r in ipairs(rows) do
    r.medianROI, r.medianHold = median(rois[r.name]), median(holds[r.name])
    if r.sfx then
      r.parts = nil
      table.sort(r.sfx, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.name < b.name
      end)
    end
  end
  table.sort(rows, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return a.name < b.name
  end)
  return rows
end

ns.Ledger = L
