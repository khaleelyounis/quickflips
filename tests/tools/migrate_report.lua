-- The phase 2a migration on a copy of a saved file, before and after (never run in game; the copy is read, never
-- written). From the repo root: lua5.1 tests/tools/migrate_report.lua <copy of QuickFlips.lua> [day] [itemIDs...]
-- Defaults: day 20784 (a login the day after the copy's last scan), items 14928 10169 10133. Prints history keys and
-- strings only: nothing from the log or the mail.
local root = (arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\]tools[/\\][^/\\]+$") or "."
local path = assert(arg[1], "usage: migrate_report.lua <copy of QuickFlips.lua> [day] [itemIDs...]")
local day = tonumber(arg[2]) or 20784
local ids = {}
for i = 3, #arg do ids[#ids + 1] = arg[i] end
if #ids == 0 then ids = { "14928", "10169", "10133" } end

local ns = {}
assert(loadfile(root .. "/QuickFlips/Core.lua"))("QuickFlips", ns)
local Core, svSize = ns.Core, dofile(root .. "/tests/tools/sv_size.lua")

local function load()
  local env = {}
  local chunk = assert(loadfile(path))
  setfenv(chunk, env)
  chunk()
  return assert(env.QuickFlipsDB, "no QuickFlipsDB in " .. path)
end

local function measure(db)
  local m = { keys = 0, base = 0, points = 0, chars = 0 }
  for _, house in ipairs({ "F", "G" }) do
    for k, v in pairs(db.h and db.h[house] or {}) do
      m.keys = m.keys + 1
      if not Core.isVariantKey(k) then m.base = m.base + 1 end
      local pts = #Core.decode(v)
      m.points, m.chars = m.points + pts, m.chars + #v - math.max(0, pts - 1) -- a point's own text, not the ";" between
    end
  end
  m.h, m.file = svSize({ h = db.h }) - svSize({}), svSize(db)
  return m
end

local function sorted(t)
  local out = {}
  for k in pairs(t) do out[#out + 1] = k end
  table.sort(out)
  return out
end

local function dump(v)
  if type(v) ~= "table" then return type(v) == "string" and ("%q"):format(v) or tostring(v) end
  local out = {}
  for _, k in ipairs(sorted(v)) do out[#out + 1] = tostring(k) .. "=" .. dump(v[k]) end
  return "{" .. table.concat(out, ",") .. "}"
end

local db = load()
local before, keepDays = measure(db), db.opt and db.opt.keepDays or 14
local listed = {}
for _, id in ipairs(ids) do
  local keys = {}
  for k, v in pairs(db.h.F or {}) do if k == id or k:find("^" .. id .. ":") then keys[k] = v end end
  listed[id] = keys
end
local sold, hours, v = dump(db.sold), dump(db.hours), db.v

Core.upkeep(db, day, keepDays)
local after = measure(db)
local once = dump({ db.h, db.sales, db.snap, db.v, db.sold })
Core.upkeep(db, day, keepDays)
local twice = dump({ db.h, db.sales, db.snap, db.v, db.sold })

local function n(x) return tostring(math.floor(x)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "") end
print(("migration for a login on day %d, keepDays %d"):format(day, keepDays))
print(("%-16s %-44s %s"):format("", "before", "after"))
print(("%-16s %-44s %s"):format("h keys", ("%s: %s base items + %s item + suffix keys"):format(n(before.keys), n(before.base),
  n(before.keys - before.base)), n(after.keys) .. " base items"))
print(("%-16s %-44s %s"):format("history points", ("%s, %.1f chars each"):format(n(before.points), before.chars / before.points),
  ("%s, %.1f chars each"):format(n(after.points), after.chars / math.max(1, after.points))))
print(("%-16s %-44s %s"):format("h in the file", n(before.h) .. " B", n(after.h) .. " B"))
print(("%-16s %-44s %s"):format("whole file", n(before.file) .. " B (estimate)", n(after.file) .. " B"))
print(("%-16s %-44s %s"):format("db.sold", sold, "removed: " .. tostring(db.sold == nil) .. "; db.sales = " .. dump(db.sales)))
print(("%-16s %-44s %s"):format("db.hours", hours, dump(db.hours) == hours and "unchanged" or "CHANGED"))
print(("%-16s %-44s %s"):format("db.v", tostring(v), tostring(db.v)))
print(("%-16s %-44s %s"):format("a second run", "", once == twice and "identical tables" or "DIFFERENT"))
for _, id in ipairs(ids) do
  print(("item %s before:"):format(id))
  for _, k in ipairs(sorted(listed[id])) do print(("  [%q] = %q"):format(k, listed[id][k])) end
  local rest = 0
  for k in pairs(db.h.F) do if k:find("^" .. id .. ":") then rest = rest + 1 end end
  print(("item %s after:  [%q] = %q; %d %s: keys"):format(id, id, tostring(db.h.F[id]), rest, id))
end
