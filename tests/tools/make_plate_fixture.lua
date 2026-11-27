-- Builds tests/fixtures/plate_scan.lua from a copy of a saved QuickFlips.lua (Lua 5.1), from the repo root:
--   lua5.1 tests/tools/make_plate_fixture.lua <path to a copy of QuickFlips.lua> [output path]
-- Keeps only what the Plate replay judges with: db.items for plate armor (class 4, subclass 4), their faction-house
-- history (base and suffix keys), sfxBonus, sfxId, the Plate saved search, opt.cut and opt.k, and the level check's
-- numbers. Nothing from log, mailRaw, mailSeen, keymap or any other field that can hold a player name; asserted below.
local root = (arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\]tools[/\\][^/\\]+$") or "."
local src = assert(arg[1], "usage: lua5.1 tests/tools/make_plate_fixture.lua <saved QuickFlips.lua> [output]")
local out = arg[2] or (root .. "/tests/fixtures/plate_scan.lua")

local ns = {}
assert(loadfile(root .. "/QuickFlips/Core.lua"))("QuickFlips", ns)
local Core = ns.Core

local env = {}
local chunk = assert(loadfile(src))
setfenv(chunk, env) -- the saved file only assigns QuickFlipsDB
chunk()
local db = assert(env.QuickFlipsDB, "no QuickFlipsDB in " .. src)

-- plate armor, and the similar-items groups their rows use: Core.simGroup is class.sub.inv.q, so every group of a
-- 4/4 item holds 4/4 items only, and no other item is needed
local items, ids = {}, {}
for id, s in pairs(db.items) do
  local f = Core.itemDecode(s)
  if f.class == 4 and f.sub == 4 then items[id], ids[#ids + 1] = s, id end
end
for id in pairs(db.items) do
  local f = Core.itemDecode(db.items[id])
  local g = Core.simGroup(f.class, f.sub, f.inv, f.q)
  if g and g:match("^4%.4%.") then assert(items[id], "a plate group holds a non-plate item " .. id) end
end

local h = {}
for k, v in pairs(db.h.F) do
  local id = tonumber(k:match("^(%d+)"))
  if items[id] then h[k] = v end
end

local search
for _, s in ipairs(db.searches) do if s.name == "Plate" then search = s end end
assert(search, "no saved search named Plate")

local lc = assert(db.lvlCheck, "no level check: scan first")
local fx = {
  today = Core.day(lc.t), t = lc.t,
  lvlCheck = { n = lc.n, req = lc.req, ilvl = lc.ilvl },
  opt = { cut = { F = db.opt.cut.F }, k = db.opt.k },
  items = items, h = h, sfxBonus = db.sfxBonus, sfxId = db.sfxId, search = search,
}

-- Every string in the fixture, key or value, has one of these shapes: numbers and codecs ("4:4:7:2:50:55:50:12670",
-- "20783:...;...", "14928:b12743", "b12743"), a suffix ("of the Bear"), a lower-case field name, or the search's name.
-- A player name (one capitalised word) fits none of them.
local function shaped(s)
  return s:match("^[%d:;.b]*$") or s:match("^of [%a' ]+$") or s:match("^%l%a*$") or s == "Plate" or s == "F"
end
local function walk(t, fn) for k, v in pairs(t) do fn(k); if type(v) == "table" then walk(v, fn) else fn(v) end end end
walk(fx, function(x) if type(x) == "string" then assert(shaped(x), "unexpected string shape in the fixture") end end)

-- Serialise with sorted keys, one history or item per line.
local function key(k) return type(k) == "number" and ("[%d]"):format(k) or ("[%q]"):format(k) end
local function val(v)
  if type(v) == "string" then return ("%q"):format(v) end
  if type(v) == "number" then return v % 1 == 0 and ("%.0f"):format(v) or tostring(v) end
  return tostring(v)
end
local function sorted(t)
  local ks = {}
  for k in pairs(t) do ks[#ks + 1] = k end
  table.sort(ks, function(a, b)
    if type(a) ~= type(b) then return type(a) == "number" end
    return a < b
  end)
  return ks
end
local function ser(t, ind)
  local parts = {}
  for _, k in ipairs(sorted(t)) do
    local v = t[k]
    parts[#parts + 1] = ind .. "  " .. key(k) .. " = " .. (type(v) == "table" and ser(v, ind .. "  ") or val(v)) .. ","
  end
  return "{\n" .. table.concat(parts, "\n") .. "\n" .. ind .. "}"
end
local text = "-- Plate fixture from one real scan (server day " .. fx.today .. "), written by tests/tools/make_plate_fixture.lua.\n"
  .. "-- Plate armor only (db.items class 4, subclass 4: " .. #ids .. " items), their faction-house history (base and suffix\n"
  .. "-- keys), sfxBonus, sfxId, the Plate saved search, opt.cut / opt.k and the level check. No player names.\n"
  .. "return " .. ser(fx, "") .. "\n"

-- No name a mail or the log carried appears anywhere in the output (mail senders, buyers: any one-word string).
local names, n = {}, 0
local function collect(t)
  for _, v in pairs(t) do
    if type(v) == "table" then collect(v) elseif type(v) == "string" and v:match("^%a+$") and #v > 1 then names[v] = true end
  end
end
collect(db.mailRaw or {}); collect(db.log or {}); collect(db.mailSeen or {})
for k in pairs(db.keymap or {}) do assert(not text:find(k, 1, true), "a keymap key in the fixture") end
for name in pairs(names) do
  n = n + 1
  assert(not text:find("%f[%a]" .. name .. "%f[%A]") or name == "Plate", "a name from the mail or the log in the fixture")
end
for _, word in ipairs({ "mailRaw", "sender", "owner", "seller", "buyer", "keymap", "log" }) do
  assert(not text:find("%f[%a]" .. word .. "%f[%A]"), "a name-bearing field in the fixture: " .. word)
end

local f = assert(io.open(out, "wb"))
f:write(text)
f:close()
local nh = 0
for _ in pairs(h) do nh = nh + 1 end
print(("wrote %s: %d items, %d history keys, %d bytes (%d mail/log words checked absent)"):format(out, #ids, nh, #text, n))
