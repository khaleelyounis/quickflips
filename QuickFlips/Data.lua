local _, ns = ...
local Core, Ledger = ns.Core, ns.Ledger
local QF = ns.QF or {}
ns.QF = QF

local TAG = "|cffffd100QuickFlips|r "
local GOBLIN_MAPS = { [1446] = true, [1434] = true, [1452] = true } -- classic uiMapIDs: Tanaris, Stranglethorn Vale, Winterspring
local CACHE_MAX = 5000
local SIM_X, DEFAULT_DUR = 3, 2 -- similar items within 3 levels (decision D3); deposits at the 8 h default duration
local NONE = {} -- an empty list, never written
local OPTS = { defaultmaxpct = "defaultMaxPct", defaultminprofit = "defaultMinProfit", keepdays = "keepDays",
  dailycap = "dailyCap", itemcap = "itemCap", tiedcap = "tiedCap", alert = "alert", dealchat = "dealChat", loginsummary = "loginSummary" }

local function defaults()
  return {
    v = 1, lastScan = 0, house = "auto",
    opt = { cut = { F = 0.05, G = 0.15 }, k = { 0.05, 0.20, 0.60 }, goblinDepositMult = 5,
            keepDays = 14, defaultMaxPct = 0.6, defaultMinProfit = 10000, sound = true,
            dailyCap = 0, itemCap = 0, tiedCap = 0, -- bankroll caps in gold, 0 = off (UI.lua, IdeasUI.lua)
            alert = 1, dealChat = 1, loginSummary = 1 }, -- 1 = on: the sale alert, the new-deal line, the login summary
    h = { F = {}, G = {} },
    sold = { F = {}, G = {} },
    keymap = {},
    log = {},
    searches = {},
    mailSeen = {}, -- subject|money -> {expiresAt, ...} (Ledger.newMail)
    mailRaw = {},
    suffixSeen = {}, -- "of the Bear" -> QF.today() it was last seen (QF.learnSuffix)
    sfxBonus = {}, -- "of the Bear" -> { ["b12754"] = QF.today() } link key parts seen with it (QF.learnSuffix)
    sfxId = {}, -- browse itemSuffix id -> "of the Bear" (QF.learnSuffix): suffix matching before names load
    items = {}, -- itemID -> "class:sub:inv:q:req:ilvl:lvl:vendor", an empty field unknown (QF.setItem, from scans)
    hours = { F = {}, G = {} }, -- day -> Core hour rows from scan pairs (Scan.lua finish)
    dismissed = {}, -- Ideas card id -> "day|title" (Ideas.dismiss)
  } -- scanDeals, flooded and lvlCheck (Scan.lua finish) stay nil until the first scan
end

-- fill missing keys only, recursing into tables both sides have
local function fill(t, d)
  for k, v in pairs(d) do
    if t[k] == nil then
      t[k] = v
    elseif type(v) == "table" and type(t[k]) == "table" then
      fill(t[k], v)
    end
  end
end

-- Callback lists: add with QF.onX(fn) or table.insert(QF.onX, fn); QF.fire(QF.onX, ...) calls each.
function QF.hooks() return setmetatable({}, { __call = function(t, fn) t[#t + 1] = fn end }) end
function QF.fire(list, ...) for _, fn in ipairs(list) do fn(...) end end
QF.onReady, QF.onAH, QF.onLog, QF.onScanDone = QF.hooks(), QF.hooks(), QF.hooks(), QF.hooks()
QF.ahOpen, QF.auctionCache = false, {}

function QF.say(msg) print(TAG .. msg) end
function QF.now() return GetServerTime() end
function QF.today() return Core.day(GetServerTime()) end

function QF.house()
  local h = QF.db and QF.db.house or "auto"
  if h ~= "auto" then return h end
  return GOBLIN_MAPS[C_Map.GetBestMapForUnit("player")] and "G" or "F"
end

function QF.cut() return QF.db.opt.cut[QF.house()] end
function QF.keyFromLink(link) return Core.keyFromLink(link) end
function QF.idKey(itemID) return tostring(itemID) end

local function nameOf(link)
  local name = link and link:match("%[(.-)%]")
  if name ~= "" then return name end
end

-- Some links carry an empty bracket name until the item is cached.
function QF.itemName(link)
  if not link then return nil end
  local name = nameOf(link) or C_Item.GetItemInfo(link)
  if name and name ~= "" then return name end
  local id = C_Item.GetItemInfoInstant(link)
  if id then C_Item.RequestLoadItemDataByID(id) end
end

-- Log entries whose name is missing (each entry is checked once, as it is appended) or was just filled in
-- by the post fill: neither this nor a cached QF.ledger() walks the whole log. True when a name changed.
local pending, checked = {}, 0

function QF.fixNames()
  local log, changed = QF.db.log, false
  for i = checked + 1, #log do
    local r = log[i]
    if r.link and (r.name == nil or r.name == "") then pending[r] = true end
  end
  checked = #log
  for r in pairs(pending) do
    r.name = QF.itemName(r.link) or r.name
    if r.name and r.name ~= "" then pending[r], changed = nil, true end
  end
  return changed
end

-- Suffixes seen in data that already arrives (browse rows, scan rows, item search results, log links), for the
-- editor's checkboxes; given the row's link key, also the key part that suffix carried there ("b12754", db.sfxBonus);
-- given a browse itemSuffix id, that id's name (db.sfxId), so Snipe matches suffixes before item names load.
-- Each is written only when new or changed (suffixSeen and sfxBonus: or first seen today).
function QF.learnSuffix(name, base, isVariant, key, sfxId)
  local sfx = name and Core.suffixOf(name, base, isVariant)
  if not sfx then return end
  local db, today = QF.db, QF.today()
  if db.suffixSeen[sfx] ~= today then db.suffixSeen[sfx] = today end
  if sfxId and sfxId > 0 and db.sfxId[sfxId] ~= sfx then db.sfxId[sfxId] = sfx end
  local part = key and key:match("^%d+:(.+)") -- the link key past its itemID, in Core.keyFromLink's format
  if not part then return end
  if not db.sfxBonus[sfx] then db.sfxBonus[sfx] = {} end
  local parts = db.sfxBonus[sfx]
  if parts[part] ~= today then parts[part] = today end
end

-- The ItemKey string an item search taught for a link key (db.keymap).
function QF.itemKeyOf(key)
  for ks, v in pairs(QF.db.keymap) do if v == key then return ks end end
end

-- Every suffix seen, plus every saved search's own, A-Z.
function QF.suffixes()
  local set, out = {}, {}
  for sfx in pairs(QF.db.suffixSeen) do set[sfx] = true end
  for _, s in ipairs(QF.db.searches) do
    for _, sfx in ipairs(s.suffixes) do set[sfx] = true end
  end
  for sfx in pairs(set) do out[#out + 1] = sfx end
  table.sort(out)
  return out
end

-- Per-key caches so the tooltip never walks the log; posts from Blizzard's UI waiting for their link.
local lastBuy, unfilled = {}, {}

local function remember(r)
  if r.key and r.e == "buy" then lastBuy[r.key] = r.amt end
  if r.e == "post" and r.id and not r.link then unfilled[r.id] = r end
end

-- Today's buys (server day), for the daily cap. The log is in time order, so the walk stops at the first older entry.
function QF.spentToday()
  local log, today, sum = QF.db.log, QF.today(), 0
  for i = #log, 1, -1 do
    local r = log[i]
    if Core.day(r.t) < today then break end
    if r.e == "buy" then sum = sum + (r.amt or 0) end
  end
  return sum
end

function QF.logEvent(e)
  local r = {}
  for k, v in pairs(e) do r[k] = v end
  r.t, r.house = QF.now(), QF.house()
  local log = QF.db.log
  log[#log + 1] = r
  remember(r)
  QF.fire(QF.onLog, r)
  return r
end

-- No QF.ctx() here: it builds the ledger, and the post fill (OWNED_AUCTIONS_UPDATED) asks for a deposit mid-fill.
function QF.deposit(vendor, dur, c)
  local copperOK = c and c.copperOK
  if copperOK == nil then copperOK = C_AuctionHouse.SupportsCopperValues() end
  return Core.depositEstimate(vendor, dur, QF.db.opt.k, (c and c.house or QF.house()) == "G", copperOK)
end

-- Fair value ------------------------------------------------------------------------------------------
-- facts[itemID]: db.items decoded; groups[Core.simGroup key]: the itemIDs of that similar-items group.
-- Memos, wiped by QF.fairChanged: usualMemo[house][itemID] = a similar item's usual price, or false;
-- simMemo["house:id:req:ilvl"] = { prices, range }. memoDay: the c.today they were filled on.
local facts, groups, usualMemo, simMemo, memoDay = {}, {}, {}, {}, nil

function QF.fairChanged()
  wipe(usualMemo)
  wipe(simMemo)
end
-- New history (a scan) and new asks (a post, a sale, an expiry, a cancel) change the inputs. Registered here,
-- before Sniper.lua's own listeners, so the memos are wiped before Snipe judges again.
QF.onScanDone(QF.fairChanged)
local ASKS = { post = true, sold = true, expired = true, cancel = true }
QF.onLog(function(r) if ASKS[r.e] then QF.fairChanged() end end)

local function index(id, f)
  local old = facts[id]
  facts[id] = f
  local g = Core.simGroup(f.class, f.sub, f.inv, f.q)
  if g and not (old and Core.simGroup(old.class, old.sub, old.inv, old.q) == g) then
    groups[g] = groups[g] or {}
    table.insert(groups[g], id)
  end
end

-- facts and groups from db.items: at ADDON_LOADED, and whenever db.items is replaced (the replay tests).
function QF.loadItems()
  wipe(facts)
  wipe(groups)
  -- ceiling: decoded in ADDON_LOADED (loading screen); time-slice with the phase 2a similar-items index if it grows
  for id, s in pairs(QF.db.items) do index(id, Core.itemDecode(s)) end
  QF.fairChanged()
end

-- What a scan read about an item, into db.items: known fields overwrite, unknown (nil) ones keep what was saved,
-- and the string is written only when it changed.
function QF.setItem(id, t)
  local f = {}
  for k, v in pairs(facts[id] or NONE) do f[k] = v end
  for k, v in pairs(t) do f[k] = v end
  local s = Core.itemEncode(f)
  if s ~= QF.db.items[id] then
    QF.db.items[id] = s
    index(id, f)
  end
end

-- Open check 2: the scan measures whether the replicate row's level is the required level or the item level;
-- lvl stands in for one only when it matched for 95% of 50 or more cached items.
function QF.lvlMode()
  local c = QF.db.lvlCheck
  if not c or (c.n or 0) < 50 then return nil end
  if c.req / c.n >= 0.95 then return "req" end
  if c.ilvl / c.n >= 0.95 then return "ilvl" end
end

local function levels(f, mode)
  return f.req or (mode == "req" and f.lvl) or nil, f.ilvl or (mode == "ilvl" and f.lvl) or nil
end

-- An item's facts: what db.items holds, then pure client reads for what it lacks (none when stored), the
-- ItemKey's item level, and the levels resolved. f.cold: GetItemInfo had nothing cached.
function QF.factsFor(id, itemKey, q, stored)
  local f = {}
  for k, v in pairs(facts[id] or NONE) do f[k] = v end
  if stored then
    f.q = q or f.q
  else
    if not (f.class and f.sub) then
      local _, _, _, _, _, cls, sub = C_Item.GetItemInfoInstant(id)
      f.class, f.sub = f.class or cls, f.sub or sub
    end
    f.inv = f.inv or C_Item.GetItemInventoryTypeByID(id)
    f.q = q or f.q or C_Item.GetItemQualityByID(id)
    if not (f.req and f.ilvl and f.vendor) then
      local name, _, _, ilvl, req, _, _, _, _, _, vendor = C_Item.GetItemInfo(id)
      f.req, f.ilvl = f.req or (req and req > 0 and req) or nil, f.ilvl or (ilvl and ilvl > 0 and ilvl) or nil
      f.vendor, f.cold = f.vendor or vendor, name == nil
    end
  end
  if itemKey and (itemKey.itemLevel or 0) > 0 then f.ilvl = itemKey.itemLevel end
  f.req, f.ilvl = levels(f, QF.lvlMode())
  return f
end

-- Layer 3: the usual price of every other item in the judged item's group within SIM_X levels, each item once.
local function similar(id, fx, c)
  local g = Core.simGroup(fx.class, fx.sub, fx.inv, fx.q)
  if not g then return nil end
  if c.today ~= memoDay then QF.fairChanged(); memoDay = c.today end -- UTC midnight moved the 3-day window
  local key = c.house .. ":" .. id .. ":" .. tostring(fx.req) .. ":" .. tostring(fx.ilvl)
  local m = simMemo[key]
  if m then return m end
  local mode, h, asks = QF.lvlMode(), QF.db.h[c.house], c.asks or NONE
  local um = usualMemo[c.house] or {}
  usualMemo[c.house] = um
  local prices, a = {}, {}
  for _, mid in ipairs(groups[g] or NONE) do
    if mid ~= id then -- the judged item's own base item is never one of its similar items
      a.req, a.ilvl = levels(facts[mid], mode)
      if Core.near(fx, a, SIM_X) then
        local u = um[mid]
        if u == nil then
          u = Core.usual(h[tostring(mid)], c.today, asks[mid]) or false
          um[mid] = u
        end
        if u then prices[#prices + 1] = u end
      end
    end
  end
  local x = fx.req or fx.ilvl
  m = { prices = prices, range = x and ((fx.req and "req. " or "ilvl ") .. (x - SIM_X) .. "-" .. (x + SIM_X)) }
  simMemo[key] = m
  return m
end

-- What fair value reads from the game and the ledger: a scan reads it once at its start, Snipe once per batch.
function QF.ctx()
  local db, house = QF.db, QF.house()
  local led = QF.ledger and QF.ledger()
  return { house = house, today = QF.today(), copperOK = C_AuctionHouse.SupportsCopperValues(),
    asks = led and led.asks or NONE, sales = led and led.sales or NONE,
    noScan = next(db.h[house]) == nil or next(db.items) == nil }
end

-- Fair value for one item, for a listing at price (nil: none judged). hk: its h key, tostring(itemID) or
-- "p:<species>" (pets have no similar items); fx: its facts, QF.factsFor(id) by default.
function QF.fair(hk, id, c, price, fx)
  c = c or QF.ctx()
  local db = QF.db
  local hist = db.h[c.house][hk]
  local sim
  if id then
    fx = fx or QF.factsFor(id)
    sim = similar(id, fx, c)
  end
  local f = Core.fair({ own = Core.ownLayer(hist, c.today, id and c.asks[id] or nil, price), sim = sim and sim.prices,
    sales = id and c.sales[id] or nil, scan = Core.soldList(db.sold[c.house][hk]) })
  f.hist, f.st, f.range, f.gear = hist, Core.stats(hist, c.today), sim and sim.range, sim ~= nil
  if not f.v and c.noScan then f.why = "noscan" end
  return f
end

-- Core.verdict with this house's cut, the 8 h deposit and the sell-through behind f.
function QF.verdict(price, f, rule, c, vendor)
  c = c or QF.ctx()
  return Core.verdict(price, f, rule, { cut = QF.db.opt.cut[c.house], deposit = QF.deposit(vendor, DEFAULT_DUR, c),
    str = f.st and f.st.str, vendor = vendor })
end

-- The same as goodBuy's o, for the tooltip.
local function terms(c, vendor, f)
  return { cut = QF.db.opt.cut[c.house], deposit = QF.deposit(vendor, DEFAULT_DUR, c), str = f.st and f.st.str }
end

-- Fair value, evidence, weight and the itemID's history string, for every caller outside Snipe. c optional.
function QF.market(key, itemID, c, price)
  itemID = itemID or (key and Core.itemIDFromKey(key))
  local f = QF.fair(itemID and tostring(itemID) or key, itemID, c or QF.ctx(), price)
  return f.v, f.ev, f.w, f.hist
end

-- A saved search's deal rule; the default rule (tooltip, scan deals). Evidence Some is fixed in phase 1 (D4).
function QF.ruleOf(s) return { maxPct = s.maxPct or 0, minProfit = s.minProfit or 0, minEv = "Some", vendor = s.vendor } end
function QF.defaultRule()
  local o = QF.db.opt
  return { maxPct = o.defaultMaxPct, minProfit = o.defaultMinProfit, minEv = "Some", vendor = false }
end

local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

-- The layers behind a fair value: "4 similar items, 3 listings" (long: with the level range and "at your last scan").
function QF.fairSources(f, long)
  local p = {}
  if f.wm > 0 then p[#p + 1] = plural(f.nm, "similar item") .. (long and f.range and (" (" .. f.range .. ")") or "") end
  if f.wo > 0 then p[#p + 1] = plural(f.no, "listing") .. (long and " at your last scan" or "") end
  if f.ws > 0 then p[#p + 1] = plural(f.ns, "sale") end
  return table.concat(p, ", ") .. (f.vary and ", prices vary a lot" or "")
end

-- Why there is no fair value, in fairSources' short words (a row's line 3): "No price: 2 similar items, no history".
function QF.fairWhy(f)
  if f.why == "noscan" then return "No price · no scan yet" end
  if f.why == "vary" then return "No price: prices vary a lot" end
  local p = {}
  if f.gear then p[1] = f.nm == 0 and "no similar items" or plural(f.nm, "similar item") end
  p[#p + 1] = not f.has and "no history" or f.no == 0 and "no listings" or plural(f.no, "listing")
  return "No price: " .. table.concat(p, ", ")
end

-- Scan-pair activity in this house over keepDays (Core.hourTotals); cls nil = every class.
function QF.hours(cls) return Core.hourTotals(QF.db.hours[QF.house()], QF.today(), QF.db.opt.keepDays, cls) end

function QF.observed()
  local t = QF.hours()
  return { minutes = t.minutes, days = t.days }
end

-- The Ideas cards (Ideas.build) from what is already kept: the ledger, both houses' fair values, this house's
-- stats, early prices, flood list and hours, the Sell tab's owned auctions. Pure reads, nothing sent.
local slots = {} -- name -> its equip slot's label (GetItemInfoInstant's equipLoc), or false for none
function QF.ideas()
  local db, c, led = QF.db, QF.ctx(), QF.ledger()
  local info = {}
  local function add(name, link, key)
    key = key or QF.keyFromLink(link)
    if not name or not key or info[name] then return end
    local id = Core.itemIDFromKey(key)
    local x = { market = {}, src = {}, sold = Core.soldList(db.sold[c.house][key]) }
    for _, h in ipairs({ "F", "G" }) do -- the other house: its own history and similar items; your asks and sales are this one's
      local hc = h == c.house and c or { house = h, today = c.today, copperOK = c.copperOK, asks = {}, sales = {} }
      local v, ev, _, hist = QF.market(key, id, hc)
      x.market[h], x.src[h] = v, ev
      if h == c.house then x.st = Core.stats(hist, c.today) end
    end
    if id then
      local base, _, _, _, _, _, _, _, _, _, vendor = C_Item.GetItemInfo(id)
      x.base, x.vendor = base, vendor
    end
    if slots[name] == nil and id then
      local loc = select(4, C_Item.GetItemInfoInstant(id))
      slots[name] = loc and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP_IGNORE" and (_G[loc] or loc) or false
    end
    x.slot = slots[name] or nil
    info[name] = x
  end
  for name, link in pairs(led.links) do add(name, link) end
  local owned, S = {}, QF.sell
  for _, a in ipairs(S and S.owned or {}) do
    local st, yours, k = S.statusOf(a)
    local name = a.itemLink and QF.itemName(a.itemLink)
    if name then
      owned[#owned + 1] = { name = name, status = st, yours = yours, low = k and k.low }
      add(name, a.itemLink)
    end
  end
  local fl = db.flooded and db.flooded.house == c.house and db.flooded.list or {}
  for _, e in ipairs(fl) do add(e.name, nil, e.key) end
  return ns.Ideas.build({ now = QF.now(), today = c.today, house = c.house, cut = db.opt.cut, k = db.opt.k,
    copperOK = c.copperOK, flips = led.flips, open = led.open, items = led.items, info = info, owned = owned,
    flooded = fl, hours = QF.hours(), searches = db.searches, dismissed = db.dismissed })
end

-- Tooltip
local function money(c) return GetMoneyString(c, true) end
local function ago(s)
  return s >= 2 * 86400 and math.floor(s / 86400) .. " days" or s >= 3600 and math.floor(s / 3600) .. " h" or math.floor(s / 60) .. " min"
end

TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
  if not QF.db or tt:IsForbidden() or not tt.GetItem then return end
  local name, link = tt:GetItem()
  -- tooltip data from SetItemKey (Blizzard's Browse rows) may carry no link, only the itemID
  local key = QF.keyFromLink(link) or (data and data.id and QF.idKey(data.id))
  if not key then return end
  local id, c = Core.itemIDFromKey(key), QF.ctx()
  -- over a Snipe row (UI.lua's row tooltip sets QF.snipe.tip): that row's price, facts and search rule, so the
  -- tooltip shows exactly the row's fair value; anywhere else no price and the default rule
  local tip, price, fx, rule = QF.snipe and QF.snipe.tip
  if tt == GameTooltip and tip and GameTooltip:IsOwned(tip.r) and tip.r.item == tip.d then
    price, rule = tip.d.row.min, QF.ruleOf(tip.d.search)
    fx = id and QF.factsFor(id, tip.d.row.itemKey, tip.d.quality)
  end
  local f = QF.fair(id and tostring(id) or key, id, c, price, fx)
  local st, lines = f.st, {}
  if f.v then
    local trend = Core.trendText(st.trend)
    lines[#lines + 1] = { "Fair value", money(f.v) .. " · " .. f.ev .. (trend and (" " .. trend) or "") }
    lines[#lines + 1] = { "Based on", QF.fairSources(f, true) }
  end
  if st.listings then
    lines[#lines + 1] = { "Listed · sell-through", st.listings .. " · " .. math.floor(st.str * 100 + 0.5) .. "%" }
  end
  local good = f.v and Core.goodBuy(f.v, rule or QF.defaultRule(),
    terms(c, fx and fx.vendor or select(11, C_Item.GetItemInfo(link or data.id)), f))
  if good then lines[#lines + 1] = { "Good buy up to", money(good) } end
  -- this name in the ledger: QF.ledger() (Mail.lua) is cached, so a tooltip never replays the log
  local led = QF.ledger and QF.ledger()
  local mine = led and led.byName[nameOf(link) or name]
  local it, sold, lot = mine and mine.item, mine and mine.flips[#mine.flips], mine and mine.open[1]
  if it then
    lines[#lines + 1] = { "Your flips", (it.profit < 0 and "|cffff4a3a" or "|cff1eff00") .. it.n .. " · "
      .. (it.profit < 0 and "-" or "+") .. money(math.abs(it.profit)) .. "|r" }
  end
  if lastBuy[key] or sold then
    lines[#lines + 1] = { "Last buy / sell", (lastBuy[key] and money(lastBuy[key]) or "-") .. " / " .. (sold and money(sold.net) or "-") }
  end
  if lot then
    lines[#lines + 1] = { "Open lots", #mine.open .. ", bought " .. ago(QF.now() - lot.buyT) .. " ago" }
  end
  local trap, why = Core.isTrap(it, st)
  if trap then lines[#lines + 1] = { "TRAP: " .. why } end
  if #lines == 0 then return end
  tt:AddLine(" ")
  tt:AddLine("QuickFlips", 1, 0.82, 0)
  for _, l in ipairs(lines) do
    if l[2] then tt:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1) else tt:AddLine(l[1], 1, 0.29, 0.23) end
  end
end)

-- Events
local ev, cacheN = {}, 0
local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...) ev[event](...) end)

function ev.ADDON_LOADED(name)
  if name ~= "QuickFlips" then return end
  frame:UnregisterEvent("ADDON_LOADED")
  QuickFlipsDB = QuickFlipsDB or {}
  local db = QuickFlipsDB
  fill(db, defaults())
  QF.db = db
  if db.pruned ~= QF.today() then -- Core.prune decodes every history string (seconds on a full db): once a day
    Core.prune(db.h.F, QF.today(), db.opt.keepDays)
    Core.prune(db.h.G, QF.today(), db.opt.keepDays)
    db.pruned = QF.today()
  end
  local bases, names = {}, {} -- one GetItemInfo per item; link key -> its name in a log link
  for _, r in ipairs(db.log) do
    remember(r)
    local id = r.link and tonumber(r.link:match("item:(%d+)")) -- suffixes and their bonuses from the log, as scan rows learn them
    if id then
      local key = QF.keyFromLink(r.link)
      names[key] = nameOf(r.link) or names[key] or r.name -- a later "[]" link keeps the name already found
      if bases[id] == nil then bases[id] = C_Item.GetItemInfo(id) or false end
      if bases[id] then QF.learnSuffix(names[key], bases[id], nil, key) end
    end
  end
  for ks, key in pairs(db.keymap) do
    local sfx = tonumber(ks:match("^%d+:%d+:(%d+)")) or 0
    if ks:match("^%d+:0:0:0$") then
      db.keymap[ks] = nil -- taught by a generic item search: its first row was any suffix (R9)
    elseif names[key] and sfx > 0 then -- a suffix variant, so its log name needs no base name; seeds db.sfxId
      QF.learnSuffix(names[key], nil, true, key, sfx)
    end
  end
  QF.loadItems()
  db.opt.minDays = nil -- retired with the median-of-minimums value
  for id, list in pairs(db.mailSeen) do
    if type(list) == "table" then
      for k = #list, 1, -1 do
        if list[k] < QF.now() then table.remove(list, k) end
      end
    end
    if type(list) ~= "table" or #list == 0 then db.mailSeen[id] = nil end
  end
  QF.fire(QF.onReady)
end

function ev.AUCTION_HOUSE_SHOW()
  QF.ahOpen = true
  QF.fire(QF.onAH, true)
end

function ev.AUCTION_HOUSE_CLOSED()
  QF.ahOpen = false
  wipe(QF.auctionCache)
  cacheN = 0
  QF.fire(QF.onAH, false)
end

-- Every item search, ours or Blizzard's: remember the rows (for buy capture) and the link key.
function ev.ITEM_SEARCH_RESULTS_UPDATED(itemKey)
  local n = C_AuctionHouse.GetNumItemSearchResults(itemKey)
  if cacheN + n > CACHE_MAX then
    wipe(QF.auctionCache)
    cacheN = 0
  end
  -- only a specific ItemKey teaches the keymap: a generic id:0:0:0 search returns every suffix (R9)
  local learned = not ((itemKey.itemLevel or 0) > 0 or (itemKey.itemSuffix or 0) > 0 or (itemKey.battlePetSpeciesID or 0) > 0)
  for i = 1, n do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if r then
      local key = QF.keyFromLink(r.itemLink)
      local sfx = (r.itemKey or itemKey).itemSuffix or 0
      if sfx > 0 then QF.learnSuffix(nameOf(r.itemLink), nil, true, key, sfx) end -- a suffix variant's name, bonus and id
      if not QF.auctionCache[r.auctionID] then cacheN = cacheN + 1 end
      QF.auctionCache[r.auctionID] = { link = r.itemLink, buyout = r.buyoutAmount, qty = r.quantity, key = key, itemKey = r.itemKey }
      if key and not learned then
        learned = true
        QF.db.keymap[Core.itemKeyString(itemKey)] = key
      end
    end
  end
end
-- Blizzard's item list loads more rows as you scroll; buys from those must be captured too
ev.ITEM_SEARCH_RESULTS_ADDED = ev.ITEM_SEARCH_RESULTS_UPDATED

-- Fires for buys in Blizzard's UI too. AUCTION_CANCELED also fires for a bought auction, so it is not used.
function ev.AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID)
  local c = QF.auctionCache[auctionID]
  if not c then return end
  QF.auctionCache[auctionID] = nil
  cacheN = cacheN - 1
  QF.logEvent({ e = "buy", id = auctionID, link = c.link, key = c.key, name = QF.itemName(c.link), amt = c.buyout })
end

function ev.AUCTION_HOUSE_AUCTION_CREATED(auctionID)
  local e = QF.pendingPost or {}
  QF.pendingPost = nil
  e.e, e.id = "post", auctionID
  QF.logEvent(e)
end

-- Blizzard's Auctions tab queries owned auctions itself; we only read the result.
function ev.OWNED_AUCTIONS_UPDATED()
  if next(unfilled) == nil then return end
  for _, a in ipairs(C_AuctionHouse.GetOwnedAuctions()) do
    local r = unfilled[a.auctionID]
    if r and a.itemLink then
      r.link, r.key, r.name, r.amt = a.itemLink, QF.keyFromLink(a.itemLink), QF.itemName(a.itemLink), a.buyoutAmount
      r.qty = a.quantity
      pending[r] = true -- the post now joins the ledger replay: fixNames reports it (or names it later)
      -- deposit from the posted duration, worked back from the time left
      local minS, maxS
      if a.timeLeft then minS, maxS = C_AuctionHouse.GetTimeLeftBandInfo(a.timeLeft) end
      local dur = Ledger.postDuration(a.timeLeftSeconds, minS, maxS, QF.now() - r.t)
      local vendor = select(11, C_Item.GetItemInfo(a.itemLink))
      if dur and vendor then r.dep, r.dur = QF.deposit(vendor, dur) * (a.quantity or 1), dur end
      unfilled[a.auctionID] = nil
    end
  end
end

for name in pairs(ev) do frame:RegisterEvent(name) end

-- Slash command
local function count(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

local function stats()
  local db = QF.db
  local age = db.lastScan > 0 and (math.floor((QF.now() - db.lastScan) / 60) .. " min ago") or "never"
  QF.say(("faction AH %d items, goblin AH %d items, %d log events"):format(count(db.h.F), count(db.h.G), #db.log))
  QF.say("last scan: " .. age .. (QF.scanSkipped and (", " .. QF.scanSkipped .. " rows skipped (no item data)") or ""))
  local n, bytes = 0, 0
  for _, v in pairs(db.items) do n, bytes = n + 1, bytes + #v + 16 end
  QF.say(("items: %d known (about %.1f KB)"):format(n, bytes / 1024))
  local lc = db.lvlCheck
  local function pct(x) return math.floor(x * 100 / lc.n + 0.5) end
  QF.say(lc and ("level check (last scan): %d cached items; replicate level = required level for %d (%d%%), = item level for %d (%d%%)")
    :format(lc.n, lc.req, pct(lc.req), lc.ilvl, pct(lc.ilvl)) or "level check: no scan yet")
end

local function help()
  QF.say("/qf - show or hide the panel")
  QF.say("/qf scan - full scan (once per 15 min)")
  QF.say("/qf stats - data and scan summary")
  QF.say("/qf ledger - your flips, profit and what you hold")
  QF.say("/qf house F|G|auto - faction or goblin AH prices")
  QF.say("/qf opt <name> <number> - defaultMaxPct, defaultMinProfit, keepDays")
  QF.say("/qf opt dailyCap|itemCap|tiedCap <gold> - spending caps, 0 = off")
  QF.say("/qf opt alert|dealChat|loginSummary 1|0 - sale alert, new-deal line, login summary")
end

SLASH_QUICKFLIPS1 = "/qf"
SlashCmdList.QUICKFLIPS = function(msg)
  local cmd, a, b = (msg or ""):match("^%s*(%S*)%s*(%S*)%s*(%S*)")
  cmd = cmd:lower()
  if cmd == "" then
    if QF.togglePanel then QF.togglePanel() else QF.say("the panel is not loaded yet.") end
  elseif cmd == "scan" then
    QF.startScan()
  elseif cmd == "stats" then
    stats()
  elseif cmd == "ledger" then
    if QF.toggleLedger then QF.toggleLedger() else QF.say("the ledger is not loaded.") end
  elseif cmd == "house" then
    local h = ({ f = "F", g = "G", auto = "auto" })[a:lower()]
    if h then
      QF.db.house = h
      QF.say("house: " .. h .. " (using " .. QF.house() .. ")")
    else
      QF.say("usage: /qf house F|G|auto")
    end
  elseif cmd == "opt" then
    local name, v = OPTS[a:lower()], tonumber(b)
    if name and v and v >= 0 and (name ~= "keepDays" or v >= 1) then
      QF.db.opt[name] = v
      QF.say(name .. " = " .. v)
    else
      QF.say("usage: /qf opt <name> <number>; /qf help lists the names")
    end
  else
    help()
  end
end
