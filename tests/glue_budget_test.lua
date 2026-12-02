-- The saved-file budget (Lua 5.1), from the repo root: lua5.1 tests/glue_budget_test.lua
-- Drives the real Data.lua and Scan.lua through 14 days of a login (its upkeep) and two full scans a day (12:00 and
-- 13:00 server time) at today's size, every listed group selling every day: the worst case for db.sales (14 days per
-- item + suffix, no count cap). After every scan the snapshot stays at or under 0.8 MB and the whole saved file at or
-- under 3 MB; after every upkeep db.sales stays at or under 0.65 MB, its oldest days dropped first. Takes a minute or
-- so. Exit code 1 on any failure.
local root = (arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\][^/\\]+%.lua$") or "."
local ADDON = root .. "/QuickFlips/"
local svSize = dofile(root .. "/tests/tools/sv_size.lua")
local ALLOWED = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true, QuickFlips_Next = true,
  BINDING_HEADER_QUICKFLIPS = true, BINDING_NAME_QUICKFLIPS_NEXT = true }
local MB, PAD = 1e6, 160000 -- PAD: the parts this simulation doesn't hold (the backup's log, mail, keymap, searches,
-- options and scan lists: 143,209 B; its suffix factors: 13,093 B; these class 15 items make none)

local passed, failed = 0, 0
local function T(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function ok(v, msg) if not v then error(msg or "assertion failed", 2) end end

-- the market: 3,930 class 15 items; 1,600 with 13 suffix groups of 1 or 2 listings, 2,330 plain with 24 listings
local seed = 20261126
local function rand() -- a fixed linear congruential generator in [0, 1)
  seed = (seed * 1103515245 + 12345) % 2147483648
  return seed / 2147483648
end
local function price()
  local r = rand()
  if r < 0.66 then return math.floor(2000 + rand() * 9000) end
  if r < 0.99 then return math.floor(12000 + rand() * 388000) end
  return math.floor(500000 + rand() * 4500000)
end
local function left()
  local r = rand()
  return r < 0.60 and 4 or r < 0.85 and 3 or r < 0.95 and 2 or 1
end

local items = {} -- { id, groups = { { link, list = { { p, left } } } } }
local function link(id, bonus)
  return "|cnIQ2:|Hitem:" .. id .. "::::::::1:1491:::" .. (bonus and ("1:" .. bonus) or "") .. "::::::|h[Item " .. id .. "]|h|r"
end
for k = 1, 3930 do
  local id, it = 50000 + k, { groups = {} }
  it.id = id
  if k <= 1600 then
    for g = 0, 12 do
      local grp = { link = link(id, 12718 + g), list = {} }
      for _ = 1, 1 + (k + g) % 2 do grp.list[#grp.list + 1] = { p = price() } end
      it.groups[#it.groups + 1] = grp
    end
  else
    local grp = { link = link(id), list = {} }
    for _ = 1, 24 do grp.list[#grp.list + 1] = { p = price() } end
    it.groups[1], it.plain = grp, true
  end
  items[k] = it
end
local function newDay() -- every price moves within 10%, every listing is posted again
  for _, it in ipairs(items) do
    for _, grp in ipairs(it.groups) do
      for _, x in ipairs(grp.list) do
        x.p, x.left, x.gone = math.max(1, math.floor(x.p * (0.9 + rand() * 0.2))), left(), false
      end
      table.sort(grp.list, function(a, b) return a.p < b.p end)
    end
  end
end
local function sell() -- between A and B: every suffix group loses its first listing, every plain item its 3 cheapest
  for _, it in ipairs(items) do
    if it.plain then
      for i = 1, 3 do it.groups[1].list[i].gone = true end
    else
      for _, grp in ipairs(it.groups) do grp.list[1].gone = true end
    end
  end
end
local function rows()
  local out = {}
  for _, it in ipairs(items) do
    for _, grp in ipairs(it.groups) do
      for _, x in ipairs(grp.list) do
        if not x.gone then out[#out + 1] = { id = it.id, link = grp.link, buyout = x.p, left = x.left } end
      end
    end
  end
  return out
end

-- the mock world: what Data.lua and Scan.lua call, nothing else
local w = { time = 0, hour = 12, frames = {}, rows = {} }
local env = setmetatable({
  print = function() end, wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
  GetServerTime = function() return w.time end, GetGameTime = function() return w.hour, 0 end,
  debugprofilestop = function() return 0 end, -- free units: each phase ends in one frame
  GetMoneyString = function(c) return c .. "c" end, SlashCmdList = {},
  Enum = { ItemClass = { Consumable = 0, Weapon = 2, Armor = 4, Recipe = 9, Miscellaneous = 15, Battlepet = 17 },
    TooltipDataType = { Item = 0 } },
  TooltipDataProcessor = { AddTooltipPostCall = function() end },
  C_Timer = { After = function() end }, C_Map = { GetBestMapForUnit = function() return 1456 end },
  C_Item = { GetItemInfoInstant = function(id) return id, "", "", "", 0, 15, 0 end, GetItemInventoryTypeByID = function() end,
    GetItemQualityByID = function() return 2 end, RequestLoadItemDataByID = function() end, GetItemInfo = function() end },
  C_AuctionHouse = {
    ReplicateItems = function() end, GetNumReplicateItems = function() return #w.rows end,
    GetReplicateItemInfo = function(i)
      local r = w.rows[i + 1]
      return "Item " .. r.id, nil, 1, 2, nil, 50, nil, 0, 0, r.buyout, 0, nil, nil, nil, nil, 0, r.id, true
    end,
    GetReplicateItemLink = function(i) return w.rows[i + 1].link end,
    GetReplicateItemTimeLeft = function(i) return w.rows[i + 1].left end,
    SupportsCopperValues = function() return true end, GetOwnedAuctions = function() return {} end,
  },
  CreateFrame = function()
    local f = { scripts = {}, events = {} }
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:UnregisterEvent(e) self.events[e] = nil end
    w.frames[#w.frames + 1] = f
    return f
  end,
}, { __index = _G, __newindex = function(t, k, v)
  if not ALLOWED[k] then error("global write '" .. tostring(k) .. "'", 2) end
  rawset(t, k, v)
end })
local db = { items = {} }
for _, it in ipairs(items) do db.items[it.id] = "15:0:0:2:50:55:50:12673" end -- today's entry length
rawset(env, "QuickFlipsDB", db)
local ns = {}
for _, f in ipairs({ "Core.lua", "Ledger.lua", "Data.lua", "Scan.lua" }) do
  local chunk = assert(loadfile(ADDON .. f))
  setfenv(chunk, env)
  chunk("QuickFlips", ns)
end
local QF = ns.QF
local function fire(event, ...)
  for _, f in ipairs(w.frames) do if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end end
end
local function frames()
  for _ = 1, 1000 do
    local n = 0
    for _, f in ipairs(w.frames) do if f.scripts.OnUpdate then n = n + 1; f.scripts.OnUpdate(f, 0.016) end end
    if n == 0 then return end
  end
  error("an OnUpdate never ended")
end
local worst = { snap = 0, total = 0 }
local function scan(label) -- one full scan, then the caps
  w.rows = rows()
  QF.startScan()
  fire("REPLICATE_ITEM_LIST_UPDATE")
  frames()
  ok(not QF.scanState().running, label .. ": the scan finished")
  local snap, total = svSize({ snap = db.snap }) - svSize({}), svSize(db) + PAD
  worst.snap, worst.total = math.max(worst.snap, snap), math.max(worst.total, total)
  ok(snap <= 0.8 * MB, label .. ": snapshot " .. snap .. " B")
  ok(total <= 3 * MB, label .. ": saved file " .. total .. " B")
end
local function part(name) return svSize({ [name] = db[name] }) - svSize({}) end -- one field's "[name] = ..." text

local DAY0 = 20790
w.time = DAY0 * 86400
for _, f in ipairs(w.frames) do f.loadedOnce = f.events.ADDON_LOADED end -- the frame a login fires ADDON_LOADED at again
fire("ADDON_LOADED", "QuickFlips")
fire("AUCTION_HOUSE_SHOW")
frames()

local function days() -- db.sales.F's oldest and newest sale days
  local lo, hi
  for _, v in pairs(db.sales.F or {}) do
    for e in v:gmatch("[^,]+") do local d = tonumber(e:match("^(%d+)")); lo, hi = math.min(lo or d, d), math.max(hi or d, d) end
  end
  return lo, hi
end

T("14 days of a login and two scans a day: snapshot <= 0.8 MB, saved file <= 3 MB, sales <= 0.65 MB after every upkeep", function()
  print("day      h     snap    items    sales    sfx    total (MB, with 0.16 MB for the parts not simulated)")
  local clock = os.clock()
  for d = 1, 14 do
    newDay()
    w.time, w.hour = (DAY0 + d) * 86400 + 11 * 3600, 11
    local lo0, hi0 = days()
    for _, f in ipairs(w.frames) do if f.scripts.OnEvent and f.loadedOnce then f.events.ADDON_LOADED = true end end
    fire("ADDON_LOADED", "QuickFlips") -- a login: the daily upkeep
    frames()
    local lo, hi = days()
    ok(part("sales") <= 0.65 * MB, "day " .. d .. ": sales " .. part("sales") .. " B after the upkeep")
    ok(hi == hi0, "day " .. d .. ": the newest day kept"); ok(not lo0 or lo >= lo0, "day " .. d .. ": only the oldest days dropped")
    w.time, w.hour = (DAY0 + d) * 86400 + 12 * 3600, 12
    scan("day " .. d .. " 12:00")
    sell()
    w.time, w.hour = w.time + 3600, 13
    scan("day " .. d .. " 13:00")
    local h, snap, it, sales, sfx = part("h"), part("snap"), part("items"), part("sales"), part("sfx")
    print(("%3d  %6.3f  %6.3f  %6.3f  %6.3f  %6.3f  %6.3f"):format(d, h / MB, snap / MB, it / MB, sales / MB, sfx / MB,
      (svSize(db) + PAD) / MB))
  end
  print(("largest after any scan: snapshot %.3f MB, saved file %.3f MB"):format(worst.snap / MB, worst.total / MB))
  local n, lo, hi = 0, days()
  for _ in pairs(db.sales.F) do n = n + 1 end
  print(("%d items with sales, days %d-%d kept; snapshot %d listings; %.1f s for 28 scans"):format(n, lo - DAY0, hi - DAY0,
    db.snap.F.n, os.clock() - clock))
  ok(n >= 3900, "the worst case for sales: every item sells")
end)

print(("glue_budget_test: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
