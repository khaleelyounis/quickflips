-- db.sales sizes on a copy of a saved file, today and over 14 days at its busiest day's rate (docs/V31_SPEC.md 13.5;
-- never run in game; the copy is read, never written). From the repo root:
--   lua5.1 tests/tools/sales_size.lua <copy of QuickFlips.lua>
-- Prints sizes and counts per house only: no keys, names or prices. Today is the newest sale day in the file; the
-- busiest day's sales are the ones repeated (the newest day may be a part day).
local root = (arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\]tools[/\\][^/\\]+$") or "."
local path = assert(arg[1], "usage: sales_size.lua <copy of QuickFlips.lua>")

local ns = {}
assert(loadfile(root .. "/QuickFlips/Core.lua"))("QuickFlips", ns)
local Core, svSize = ns.Core, dofile(root .. "/tests/tools/sv_size.lua")

local env = {}
local chunk = assert(loadfile(path))
setfenv(chunk, env)
chunk()
local db = assert(env.QuickFlipsDB, "no QuickFlipsDB in " .. path)
local file = svSize(db)

-- the saved text of one house's sales: "[key] = \"str\",\r\n" per item, in "{\r\n" .. "}"
local function bytes(strs)
  local b = 4
  for k, s in pairs(strs) do b = b + 2 + #("%q"):format(k) + 3 + #("%q"):format(s) + 3 end
  return b
end
local function parse(s)
  local t = {}
  for e in s:gmatch("[^,]+") do
    local d, rest = e:match("^(%d+)(:.*)$")
    if d then t[#t + 1] = { d = tonumber(d), rest = rest } end
  end
  return t
end
local function join(t, keep) -- the newest keep entries (all when nil), oldest first
  local out, from = {}, keep and math.max(1, #t - keep + 1) or 1
  for i = from, #t do out[#out + 1] = t[i].d .. t[i].rest end
  return table.concat(out, ",")
end
local function count(strs)
  local n, items = 0, 0
  for _, s in pairs(strs) do n, items = n + #parse(s), items + 1 end
  return n, items
end
local function row(label, strs, base)
  local b = bytes(strs)
  local n, items = count(strs)
  print(("  %-58s %9d B  %6d entries  %5d items  file %9d B"):format(label, b, n, items, file - base + b))
end

for house, strs in pairs(db.sales or {}) do
  local today, cap, per, busy = 0, 0, {}, nil
  for _, s in pairs(strs) do
    local t = parse(s)
    for _, e in ipairs(t) do today, per[e.d] = math.max(today, e.d), (per[e.d] or 0) + 1 end
    if #t >= 10 then cap = cap + 1 end
  end
  for d, k in pairs(per) do if not busy or k > per[busy] then busy = d end end
  local base = bytes(strs)
  local n, items = count(strs)
  print(("%s: today %d, %d entries on %d items, %d at the old cap of 10; busiest day %s, %d sales"):format(house, today, n,
    items, cap, tostring(busy), busy and per[busy] or 0))
  row("today, old rule (= new rule: strings unchanged)", strs, base)
  -- 14 days of the busiest day's sales, x times a day: key -> day -> its entries that day
  local function days14(x)
    local out = {}
    for k, s in pairs(strs) do
      local now = {}
      for _, e in ipairs(parse(s)) do if e.d == busy then now[#now + 1] = e end end
      if #now > 0 then
        out[k] = {}
        for d = today - 13, today do
          local one = {}
          for _ = 1, x do for _, e in ipairs(now) do one[#one + 1] = { d = d, rest = e.rest } end end
          out[k][d] = one
        end
      end
    end
    return out
  end
  local function flat(byD) -- one key's days as one list, oldest first
    local t = {}
    for d = today - 13, today do for _, e in ipairs(byD[d]) do t[#t + 1] = e end end
    return t
  end
  local old, new, fresh = {}, {}, {}
  for k, byD in pairs(days14(1)) do
    old[k], new[k] = join(flat(byD), 10), join(flat(byD))
    for d, one in pairs(byD) do fresh[k .. "#" .. d] = join(one) end -- each day's sales on keys of their own
  end
  row("14 days at that rate, same keys selling again, old rule", old, base)
  row("the same, new rule", new, base)
  row("14 days, every day's sales on new keys, new rule", fresh, base)
  local twice, byDay = {}, {}
  for k, byD in pairs(days14(2)) do twice[k] = join(flat(byD)); Core.salesBytes(twice[k], byDay) end
  row("14 days at twice that rate, new rule, before the bound", twice, base)
  local from = Core.salesCut(byDay, Core.SALES_BYTES, today)
  if from then
    for k, s in pairs(twice) do
      local t, keep = parse(s), {}
      for _, e in ipairs(t) do if e.d >= from then keep[#keep + 1] = e end end
      twice[k] = #keep > 0 and join(keep) or nil
    end
  end
  row(("the same after the bound (%d days kept)"):format(from and today - from + 1 or 14), twice, base)
end
