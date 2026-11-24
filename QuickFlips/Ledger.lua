local _, ns = ...
local L = {}

-- Replay events into closed flips and open lots. One global lot list in creation order
-- (events are time-sorted), so "oldest first" and per-name FIFO both fall out of a scan.
function L.replay(events)
  local lots, flips = {}, {}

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
    elseif ev.e == "expired" or ev.e == "cancel" then
      local lot = oldest(name, true)
      if lot then
        lot.sunk = lot.sunk + (ev.cost or 0)
        lot.posted = false
      end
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
        roi = basis ~= 0 and profit / basis or nil, held = t - lot.buyT,
      }
    end
  end
  return { flips = flips, open = lots }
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
  local rois, holds = {}, {}
  for _, f in ipairs(flips) do
    if not f.farmed and (not days or f.sellT > now - days * 86400) then
      r.n = r.n + 1
      r.profit = r.profit + f.profit
      if f.profit > 0 then r.wins = r.wins + 1 end
      if f.roi then rois[#rois + 1] = f.roi end
      holds[#holds + 1] = f.held
    end
  end
  r.winRate = r.n > 0 and r.wins / r.n or nil
  r.medianROI = median(rois)
  r.medianHold = median(holds)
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
      if name then return kind, name end
    end
  end
end

function L.mailId(subject, money, expiresAt)
  return subject .. "|" .. money .. "|" .. (math.floor(expiresAt / 600) * 600)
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

ns.Ledger = L
