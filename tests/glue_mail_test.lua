-- Mail, toast, deposit and name glue tests (Lua 5.1): lua5.1 tests/glue_mail_test.lua
-- Loads Core, Ledger, Data and Mail in TOC order into a strict mock WoW with an inbox. Exit code 1 on any failure.
local root = (arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\][^/\\]+%.lua$") or "."
local ADDON = root .. "/QuickFlips/"
local MINE = { ["Core.lua"] = true, ["Ledger.lua"] = true, ["Data.lua"] = true, ["Mail.lua"] = true }
local ALLOWED = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true }
local MAYBE_NIL = { QuickFlipsDB = true }
local FORBIDDEN = { "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem", "DeleteInboxItem", "ReturnInboxItem",
  "GetInboxText", "CheckInbox", "SetOpeningAll" }
local AH_BANNED = { "ReplicateItems", "SendBrowseQuery", "SendSearchQuery", "SendSellSearchQuery", "QueryOwnedAuctions",
  "PlaceBid", "PostItem", "PostCommodity", "ConfirmPostItem", "ConfirmPostCommodity", "CancelAuction", "StartCommoditiesPurchase" }
local START = 1795549090
local SECRET = setmetatable({}, { __index = function() error("indexed a secret value") end })

local passed, failed = 0, 0
local function T(name, fn)
  local fine, err = pcall(fn)
  if fine then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function ok(v, msg) if not v then error(msg or "assertion failed", 2) end end

-- every world shares the audit lists
local violations, writes = {}, {}

-- Mock world -----------------------------------------------------------------------------------
local function newWorld(db)
  local w = { time = START, map = 1456, frames = {}, made = {}, printed = {}, calls = {}, inbox = {}, owned = {}, search = {},
    items = {}, jitter = 0 }
  local function rec(name, fn)
    return function(...)
      w.calls[#w.calls + 1] = { name = name, args = { ... } }
      if fn then return fn(...) end
    end
  end
  function w.count(name)
    local n = 0
    for _, c in ipairs(w.calls) do if c.name == name then n = n + 1 end end
    return n
  end
  local function banned(name) return function() violations[#violations + 1] = name end end
  -- Blizzard frames: any field read is a violation
  local function untouchable(name)
    return setmetatable({}, { __index = function(_, k) violations[#violations + 1] = name .. "." .. tostring(k) end,
      __newindex = function(_, k) violations[#violations + 1] = name .. "." .. tostring(k) .. "=" end })
  end
  local function itemID(x) return type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)")) end

  local G = {
    string = string, table = table, math = math, pairs = pairs, ipairs = ipairs, tonumber = tonumber, tostring = tostring,
    type = type, select = select, next = next, unpack = unpack, error = error, assert = assert, pcall = pcall,
    setmetatable = setmetatable, getmetatable = getmetatable, rawget = rawget, rawset = rawset,
  }
  G.print = function(s) w.printed[#w.printed + 1] = tostring(s) end
  G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
  G.GetServerTime = function() return w.time end
  G.GetMoneyString = function(c) assert(c >= 0, "GetMoneyString takes no negatives"); return c .. "c" end
  G.PlaySound = rec("PlaySound")
  G.issecretvalue = function(v) return v == SECRET end
  G.SOUNDKIT = { LOOT_WINDOW_COIN_SOUND = 120 }
  G.SlashCmdList = {}
  G.Enum = { TooltipDataType = { Item = 0 } }
  G.TooltipDataProcessor = { AddTooltipPostCall = function() end }
  G.C_Map = { GetBestMapForUnit = function() return w.map end }
  G.C_Item = {
    GetItemInfoInstant = rec("GetItemInfoInstant", function(x) return itemID(x) end),
    RequestLoadItemDataByID = rec("RequestLoadItemDataByID"),
    GetItemInventoryTypeByID = function() end, GetItemQualityByID = function() return 2 end, -- fair values on log entries
    GetItemInfo = function(x)
      local it = w.items[itemID(x)]
      if it then return it.name, x, 2, 30, 25, "", "", 1, "", 0, it.vendor end
    end,
  }
  local BANDS = { [0] = { 0, 1800 }, [1] = { 1800, 7200 }, [2] = { 7200, 43200 }, [3] = { 43200, 172800 } }
  G.C_AuctionHouse = {
    GetOwnedAuctions = function() return w.owned end,
    GetTimeLeftBandInfo = rec("GetTimeLeftBandInfo", function(b) return BANDS[b][1], BANDS[b][2] end),
    SupportsCopperValues = function() return true end,
    GetNumItemSearchResults = function() return #w.search end,
    GetItemSearchResultInfo = function(_, i) return w.search[i] end,
  }
  for _, k in ipairs(AH_BANNED) do G.C_AuctionHouse[k] = banned("C_AuctionHouse." .. k) end
  for _, k in ipairs(FORBIDDEN) do G[k] = banned(k) end
  G.MailFrame, G.InboxFrame, G.OpenMailFrame, G.AuctionHouseFrame =
    untouchable("MailFrame"), untouchable("InboxFrame"), untouchable("OpenMailFrame"), untouchable("AuctionHouseFrame")
  G.AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
  G.AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
  G.AUCTION_WON_MAIL_SUBJECT = "Auction won: %s"
  G.AUCTION_REMOVED_MAIL_SUBJECT = "Auction canceled: %s"
  G.ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."
  -- inbox: m = {sender, subject, money, expires (epoch), itemCount, inv}; daysLeft is derived, plus w.jitter seconds
  G.GetInboxNumItems = rec("GetInboxNumItems", function() return #w.inbox, #w.inbox + 3 end)
  G.GetInboxHeaderInfo = rec("GetInboxHeaderInfo", function(i)
    local m = w.inbox[i]
    local days = m.expires and (m.expires + w.jitter - (w.frozen or w.time)) / 86400 -- w.frozen: a snapshot
    return "icon", nil, m.sender, m.subject, m.money, 0, days, m.itemCount or 0, false, false, false, true, false
  end)
  G.GetInboxInvoiceInfo = rec("GetInboxInvoiceInfo", function(i) return unpack(w.inbox[i].inv or {}) end)
  -- frames: every method is recorded as Kind:Method; Create* makes a child object (the alert's text and fade)
  local FM = {}
  function FM.SetScript(f, k, fn) f.scripts[k] = fn end
  function FM.RegisterEvent(f, e) f.events[e] = true end
  function FM.UnregisterEvent(f, e) f.events[e] = nil end
  function FM.Show(f) f.shown = true end
  function FM.Hide(f) f.shown = false end
  function FM.SetText(f, t) f.text = t end
  function FM.Play(f) f.playing = true end
  function FM.Stop(f) f.playing = false end
  local obj
  function obj(kind, args)
    return setmetatable({ kind = kind, args = args, scripts = {}, events = {}, shown = true }, { __index = function(_, k)
      if type(k) ~= "string" or not k:match("^%u") then return nil end
      return function(self, ...)
        w.calls[#w.calls + 1] = { name = kind .. ":" .. k, args = { ... } }
        if FM[k] then return FM[k](self, ...) end
        if k:match("^Create") then
          local o = obj(k:sub(7), { ... })
          w.made[#w.made + 1] = o
          return o
        end
      end
    end })
  end
  G.CreateFrame = function(...)
    local f = obj(... or "Frame", { ... })
    w.frames[#w.frames + 1] = f
    return f
  end
  G.UIParent = {}
  G.QuickFlipsDB = db

  function w.fire(event, ...)
    for _, f in ipairs(w.frames) do
      if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
  end
  function w.said(text)
    for _, p in ipairs(w.printed) do if p:find(text, 1, true) then return p end end
  end

  w.env = setmetatable({}, {
    __index = function(_, k)
      local v = G[k]
      if v == nil and not MAYBE_NIL[k] then error("read unknown global " .. tostring(k), 2) end
      return v
    end,
    __newindex = function(_, k, v)
      writes[#writes + 1] = k
      if not ALLOWED[k] then error("global write '" .. tostring(k) .. "'", 2) end
      G[k] = v
    end,
  })
  w.G = G

  local ns, files = {}, {}
  for line in io.lines(ADDON .. "QuickFlips.toc") do
    local f = line:match("^%s*([%w_]+%.lua)%s*$")
    if f and MINE[f] then
      local chunk = assert(loadfile(ADDON .. f))
      setfenv(chunk, w.env)
      chunk("QuickFlips", ns)
      files[#files + 1] = f
    end
  end
  w.files, w.QF, w.ns = table.concat(files, ","), ns.QF, ns
  return w
end

local function link(id, name)
  return "|cnIQ2:|Hitem:" .. id .. "::::::::1:1491:::::::::|h[" .. name .. "]|h|r"
end
local function mail(subject, money, expires, sender, inv)
  return { sender = sender or "Auction House", subject = subject, money = money, expires = expires, inv = inv }
end
local function last(w) return w.QF.db.log[#w.QF.db.log] end
local function count(log, e)
  local n = 0
  for _, r in ipairs(log) do if r.e == e then n = n + 1 end end
  return n
end

-- Loading ------------------------------------------------------------------------------------------
local A = newWorld(nil)

T("loads Core, Ledger, Data, Mail in TOC order; events before ADDON_LOADED do nothing", function()
  eq(A.files, "Core.lua,Ledger.lua,Data.lua,Mail.lua", "files")
  A.inbox = { mail("Auction expired: Ore", 0, START + 86400) }
  A.fire("MAIL_INBOX_UPDATE")
  A.fire("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Ore.")
  eq(#A.printed, 0, "no output")
  A.inbox = {}
end)

T("defaults add mailSeen and mailRaw; expired mailSeen entries are dropped at load", function()
  A.fire("ADDON_LOADED", "QuickFlips")
  local db = A.QF.db
  eq(type(db.mailSeen), "table"); eq(type(db.mailRaw), "table")
  local old = { log = {}, mailSeen = { gone = { START - 1 }, mixed = { START - 5, START, START - 1 }, kept = { START + 100 },
    scalar = START + 100 } }
  local B = newWorld(old)
  B.fire("ADDON_LOADED", "QuickFlips")
  eq(old.mailSeen.gone, nil, "all past expiry: dropped")
  eq(#old.mailSeen.mixed, 1, "past expiries dropped"); eq(old.mailSeen.mixed[1], START, "expiring now kept")
  eq(old.mailSeen.kept[1], START + 100, "future kept")
  eq(old.mailSeen.scalar, nil, "not a list: dropped")
end)

T("onLog fires with the new entry", function()
  local got
  A.QF.onLog(function(r) got = r end)
  local r = A.QF.logEvent({ e = "buy", name = "Probe", amt = 1 })
  eq(got, r, "callback got the entry")
  table.remove(A.QF.db.log)
end)

-- Reading mail -----------------------------------------------------------------------------------
local LINEN1, LINEN2, BOLT = link(2589, "Linen Cloth"), link(2589, "Linen Cloth") .. "x", link(2996, "Bolt of Linen")
local EDGE = math.floor((START + 20 * 86400) / 600) * 600 -- a bucket edge 20 days out

T("a sold mail logs one sold event from the header money and the newest same-name post", function()
  local QF = A.QF
  QF.logEvent({ e = "post", name = "Linen Cloth", key = "2589:old", link = LINEN1, amt = 100 })
  A.time = A.time + 10
  QF.logEvent({ e = "post", name = "Linen Cloth", key = "2589", link = LINEN2, amt = 120 })
  QF.logEvent({ e = "post", name = "Bolt of Linen", key = "2996", link = BOLT, amt = 500 })
  A.time = A.time + 100
  A.inbox = { mail("Auction successful: Linen Cloth", 9500, EDGE - 1, nil,
    { "seller", "Linen Cloth", "Buyer", 0, 10000, 50, 500, 0, 0, 0, 1, false }) }
  local n = #QF.db.log
  QF.db.h.F["2589"] = A.ns.Core.encode({ { d = QF.today(), min = 110, med = 230, n = 8 } }) -- 8 listed less your 2 open posts: Some
  local v, ev = QF.market("2589")
  A.fire("MAIL_INBOX_UPDATE")
  eq(#QF.db.log, n + 1, "one event")
  local e = last(A)
  eq(e.e, "sold"); eq(e.name, "Linen Cloth"); eq(e.amt, 9500); eq(e.key, "2589"); eq(e.link, LINEN2); eq(e.t, A.time)
  eq(e.fair, v, "the fair value of its key at that moment"); eq(v, 200); eq(e.fairEv, ev); eq(ev, "Some")
  QF.db.h.F["2589"] = nil
  local led = QF.ledger()
  eq(led.flips[#led.flips].key, "2589:old", "the flip carries its lot's post key (the oldest posted lot sells first)")
  eq(led.flips[#led.flips].ask, 100, "and what that post asked")
  eq(led.sales[2589][#led.sales[2589]], 100, "a fair value sale sample by itemID at its asked price, not the mail's net")
  local raw = QF.db.mailRaw[#QF.db.mailRaw]
  eq(raw.kind, "sold"); eq(raw.money, 9500); eq(raw.sender, "Auction House"); eq(raw.subject, "Auction successful: Linen Cloth")
  eq(raw.inv[1], "seller"); eq(raw.inv[5], 10000); eq(#raw.inv, 12, "all invoice returns packed"); eq(raw.t, A.time)
  ok(math.abs(raw.daysLeft * 86400 - (EDGE - 1 - A.time)) < 1e-3, "daysLeft kept raw")
end)

T("every inbox pass stamps db.mailReadAt; QF.ledger().links maps each name to its newest link", function()
  local QF = A.QF
  QF.db.mailReadAt = 0
  A.fire("MAIL_INBOX_UPDATE") -- nothing new in it
  eq(QF.db.mailReadAt, A.time, "stamped with QF.now()")
  local links = QF.ledger().links
  eq(links["Linen Cloth"], LINEN2, "the newest Linen Cloth link")
  eq(links["Bolt of Linen"], BOLT, "Bolt of Linen")
end)

T("the same mail is logged once: repeated updates, a /reload, and 1 s jitter across a bucket edge", function()
  local db = A.QF.db
  local function sold() return count(db.log, "sold") end
  A.fire("MAIL_INBOX_UPDATE"); A.fire("MAIL_INBOX_UPDATE")
  eq(sold(), 1, "repeated updates")
  A.jitter = 1 -- EDGE - 1 now reads as EDGE: the next 600 s bucket
  A.fire("MAIL_INBOX_UPDATE")
  eq(sold(), 1, "jitter +1 over the edge")
  local R = newWorld(db)
  R.time = A.time + 3600
  R.fire("ADDON_LOADED", "QuickFlips")
  R.inbox = A.inbox
  R.fire("MAIL_INBOX_UPDATE")
  eq(sold(), 1, "after /reload")
  eq(#db.mailRaw, 1, "raw captured once")
  -- a mail stored just after an edge, re-read 1 s earlier
  A.jitter = 0
  A.inbox = { mail("Auction successful: Linen Cloth", 777, EDGE) }
  A.fire("MAIL_INBOX_UPDATE")
  eq(sold(), 2, "a different mail is logged")
  A.jitter = -1
  A.fire("MAIL_INBOX_UPDATE")
  eq(sold(), 2, "jitter -1 under the edge")
  A.jitter = 0
end)

T("a daysLeft snapshot that does not count down is logged once: 10 min later, a refetch, a stale read after /reload", function()
  local W = newWorld(nil)
  W.fire("ADDON_LOADED", "QuickFlips")
  local db = W.QF.db
  W.inbox = { mail("Auction successful: Snap", 500, START + 30 * 86400) }
  W.fire("MAIL_INBOX_UPDATE")
  W.time = W.time + 5
  W.fire("MAIL_INBOX_UPDATE")
  eq(db.mailSnap, nil, "a live countdown is not a snapshot")
  W.frozen = W.time
  W.time = W.time + 600
  W.fire("MAIL_INBOX_UPDATE")
  eq(count(db.log, "sold"), 1, "the same value 10 min later")
  ok((db.mailSnap or 0) > 0, "snapshot noticed")
  W.frozen = W.time -- the client fetches the inbox again
  W.fire("MAIL_INBOX_UPDATE")
  eq(count(db.log, "sold"), 1, "after a refetch")
  local R = newWorld(db)
  R.time, R.frozen = W.time + 90, W.time -- /reload, then the old snapshot read 90 s later
  R.fire("ADDON_LOADED", "QuickFlips")
  R.inbox = W.inbox
  R.fire("MAIL_INBOX_UPDATE")
  eq(count(db.log, "sold"), 1, "stale snapshot after /reload")
end)

T("identical mails minutes apart stay two, read live or by snapshot, even when one reads the other's old value", function()
  for _, case in ipairs({ { false, false }, { true, false }, { false, true }, { true, true } }) do
    local snapshot, oldestFirst = case[1], case[2]
    local W = newWorld(nil)
    W.fire("ADDON_LOADED", "QuickFlips")
    local db = W.QF.db
    local exp = START + 30 * 86400
    W.inbox = { mail("Auction expired: Ore", 0, exp + 600), mail("Auction expired: Ore", 0, exp),
      mail("Auction successful: Ore", 950, exp + 240), mail("Auction successful: Ore", 950, exp) }
    if oldestFirst then W.inbox = { W.inbox[4], W.inbox[3], W.inbox[2], W.inbox[1] } end
    for k = 0, 3 do -- reads exactly 240 s and 600 s apart: the later mails now read the earlier ones' old values
      W.time = START + k * 600
      if snapshot then W.frozen = W.time end -- each read is a fresh fetch
      W.fire("MAIL_INBOX_UPDATE")
      W.time = W.time + 240
      if snapshot then W.frozen = W.time end
      W.fire("MAIL_INBOX_UPDATE")
    end
    eq(count(db.log, "expired"), 2, "expired, snapshot=" .. tostring(snapshot) .. " oldestFirst=" .. tostring(oldestFirst))
    eq(count(db.log, "sold"), 2, "sold, snapshot=" .. tostring(snapshot) .. " oldestFirst=" .. tostring(oldestFirst))
  end
end)

T("an empty pass (list refreshing) keeps the snapshot anchors", function()
  local W = newWorld(nil)
  W.fire("ADDON_LOADED", "QuickFlips")
  local db = W.QF.db
  local inbox = { mail("Auction successful: Snap", 500, START + 30 * 86400) }
  W.frozen, W.inbox = W.time, inbox
  W.fire("MAIL_INBOX_UPDATE")
  W.inbox = {}
  W.fire("MAIL_INBOX_UPDATE")
  W.time, W.inbox = W.time + 300, inbox -- the same snapshot back, 5 min after its fetch
  W.fire("MAIL_INBOX_UPDATE")
  eq(count(db.log, "sold"), 1)
end)

T("Retrieving data is skipped, then logged once its subject loads; nil subject or daysLeft skipped", function()
  local db = A.QF.db
  local m = mail("Retrieving data", 0, START + 5 * 86400)
  A.inbox = { m, mail(nil, 0, START + 86400), mail("Auction expired: Ore", 0, nil) }
  local n, seen, raw = #db.log, 0, #db.mailRaw
  for _ in pairs(db.mailSeen) do seen = seen + 1 end
  A.fire("MAIL_INBOX_UPDATE")
  eq(#db.log, n, "nothing logged"); eq(#db.mailRaw, raw, "nothing captured")
  local after = 0
  for _ in pairs(db.mailSeen) do after = after + 1 end
  eq(after, seen, "nothing marked seen")
  m.subject = "Auction expired: Bolt of Linen"
  A.fire("MAIL_INBOX_UPDATE"); A.fire("MAIL_INBOX_UPDATE")
  eq(#db.log, n + 1, "logged once")
  eq(last(A).e, "expired"); eq(last(A).name, "Bolt of Linen"); eq(last(A).amt, nil)
end)

T("canceled gives cancel with cost 0; won logs nothing but is seen and captured; other mail ignored", function()
  local db = A.QF.db
  A.inbox = { mail("Auction canceled: Bolt of Linen", 0, START + 7 * 86400) }
  A.fire("MAIL_INBOX_UPDATE")
  local e = last(A)
  eq(e.e, "cancel"); eq(e.name, "Bolt of Linen"); eq(e.cost, 0)
  local n, raw = #db.log, #db.mailRaw
  local won = mail("Auction won: Linen Cloth", 0, START + 9 * 86400, nil, {})
  A.inbox = { won, mail("Hello there", 500, START + 9 * 86400, "Friend"), mail("Auction won", 0, START + 86400) }
  A.fire("MAIL_INBOX_UPDATE")
  eq(#db.log, n, "won logs nothing")
  eq(#db.mailRaw, raw + 1, "only won captured")
  local r = db.mailRaw[#db.mailRaw]
  eq(r.kind, "won"); eq(#r.inv, 0, "empty invoice")
  local seen = db.mailSeen
  eq(seen["Auction won: Linen Cloth|0"][1], START + 9 * 86400, "won marked seen")
  eq(seen["Hello there|500"], nil, "other mail not marked")
end)

T("mailRaw keeps the newest 20", function()
  local db = A.QF.db
  A.inbox = {}
  for i = 1, 25 do A.inbox[i] = mail("Auction expired: Item " .. i, 0, START + 10 * 86400) end
  A.fire("MAIL_INBOX_UPDATE")
  eq(#db.mailRaw, 20)
  eq(db.mailRaw[1].subject, "Auction expired: Item 6"); eq(db.mailRaw[20].subject, "Auction expired: Item 25")
end)

T("identical mails each count once: in one pass, minutes apart, and on every re-read", function()
  local W = newWorld(nil)
  W.fire("ADDON_LOADED", "QuickFlips")
  local db = W.QF.db
  local exp = START + 30 * 86400
  -- newest first, as the inbox lists them: copies posted together expire together, and copies
  -- sold at one price two minutes or two seconds apart
  W.inbox = { mail("Auction successful: Ore", 950, exp + 424), mail("Auction successful: Ore", 950, exp + 422),
    mail("Auction successful: Ore", 950, exp + 420), mail("Auction successful: Ore", 950, exp + 300),
    mail("Auction expired: Ore", 0, exp + 5), mail("Auction expired: Ore", 0, exp + 5), mail("Auction expired: Ore", 0, exp) }
  W.fire("MAIL_INBOX_UPDATE")
  eq(count(db.log, "expired"), 3, "expired"); eq(count(db.log, "sold"), 4, "sold")
  for _, j in ipairs({ 0, 1, -1 }) do
    W.jitter = j
    W.fire("MAIL_INBOX_UPDATE")
  end
  local R = newWorld(db)
  R.time = W.time + 600
  R.fire("ADDON_LOADED", "QuickFlips")
  R.inbox = W.inbox
  R.fire("MAIL_INBOX_UPDATE")
  eq(count(db.log, "expired"), 3, "re-read expired"); eq(count(db.log, "sold"), 4, "re-read sold")
  -- one more sale two seconds after the last arrives later
  table.insert(R.inbox, 1, mail("Auction successful: Ore", 950, exp + 426))
  R.jitter = -1
  R.fire("MAIL_INBOX_UPDATE")
  eq(count(db.log, "sold"), 5, "the new sale")
  for _, j in ipairs({ 0, -1, 1 }) do
    R.jitter = j
    R.fire("MAIL_INBOX_UPDATE")
  end
  eq(count(db.log, "sold"), 5, "re-read in inbox order (newest first) still pairs by expiry")
end)

T("a sold mail whose money was taken is not logged again; nil money reads as 0", function()
  local W = newWorld(nil)
  W.fire("ADDON_LOADED", "QuickFlips")
  local db = W.QF.db
  local m = mail("Auction successful: Ore", 950, START + 30 * 86400)
  W.inbox = { m, mail("Auction expired: Ore", nil, START + 29 * 86400) }
  W.fire("MAIL_INBOX_UPDATE")
  eq(count(db.log, "sold"), 1); eq(count(db.log, "expired"), 1)
  m.money = 0 -- TakeInboxMoney: the mail stays until it is closed
  W.fire("MAIL_INBOX_UPDATE")
  eq(count(db.log, "sold"), 1, "money taken: not a new sale")
  eq(count(db.log, "expired"), 1, "nil money: still once")
  eq(db.mailSeen["Auction successful: Ore|0"], nil, "not marked seen")
end)

-- Owned-auction fill: qty and deposit --------------------------------------------------------------
T("owned-auction fill sets qty and dep by seconds, by band, and nil when unknown", function()
  local QF = A.QF
  A.items[3842] = { name = "Green Iron Leggings", vendor = 500 }
  A.items[2589] = { name = "Linen Cloth", vendor = 10 }
  for id = 401, 405 do A.fire("AUCTION_HOUSE_AUCTION_CREATED", id) end
  local log = QF.db.log
  local p = {}
  for i = #log - 4, #log do p[log[i].id] = log[i] end
  A.time = A.time + 120
  local GIL = link(3842, "Green Iron Leggings")
  A.owned = {
    { auctionID = 401, itemLink = GIL, buyoutAmount = 8000, quantity = 1, timeLeftSeconds = 86400 - 120 },
    { auctionID = 402, itemLink = link(2589, "Linen Cloth"), buyoutAmount = 300, quantity = 20, timeLeft = 2 },
    { auctionID = 403, itemLink = GIL, buyoutAmount = 8000, quantity = 1 },
    { auctionID = 404, itemLink = link(9999, "Unknown Thing"), buyoutAmount = 5, quantity = 1, timeLeftSeconds = 7000 },
    { auctionID = 405, itemLink = GIL, buyoutAmount = 8000, quantity = 1, timeLeftSeconds = 50000 },
  }
  A.fire("OWNED_AUCTIONS_UPDATED")
  eq(p[401].dur, 3); eq(p[401].dep, QF.deposit(500, 3)); eq(p[401].dep, 300); eq(p[401].qty, 1)
  eq(p[401].name, "Green Iron Leggings"); eq(p[401].amt, 8000); eq(p[401].key, "3842")
  eq(p[402].dur, 2, "8 h by band"); eq(p[402].dep, QF.deposit(10, 2) * 20, "per-unit deposit x quantity"); eq(p[402].qty, 20)
  eq(A.count("GetTimeLeftBandInfo"), 1, "band read only when given")
  eq(p[403].dep, nil, "no time left known"); eq(p[403].dur, nil); eq(p[403].qty, 1)
  eq(p[404].dep, nil, "no vendor price"); eq(p[404].dur, nil)
  eq(p[405].dep, nil, "duration not recognised")
end)

T("owned-auction fill 13 h after the post counts the elapsed time", function()
  local QF = A.QF
  A.fire("AUCTION_HOUSE_AUCTION_CREATED", 406)
  local p = QF.db.log[#QF.db.log]
  A.time = A.time + 13 * 3600
  A.owned = { { auctionID = 406, itemLink = link(3842, "Green Iron Leggings"), buyoutAmount = 8000, quantity = 1,
    timeLeftSeconds = 86400 - 46800 } }
  A.fire("OWNED_AUCTIONS_UPDATED")
  eq(p.dur, 3, "24 h, not 8 h"); eq(p.dep, QF.deposit(500, 3))
end)

-- Names ----------------------------------------------------------------------------------------------
T("an empty-name link is named from GetItemInfo, or requested and fixed later", function()
  local QF = A.QF
  A.items[7001] = { name = "Cached Gem", vendor = 1 }
  A.search = {
    { auctionID = 501, itemLink = link(7001, ""), buyoutAmount = 100, quantity = 1, itemKey = { itemID = 7001 } },
    { auctionID = 502, itemLink = link(7002, ""), buyoutAmount = 200, quantity = 1, itemKey = { itemID = 7002 } },
  }
  A.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7001 })
  A.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 501)
  eq(last(A).name, "Cached Gem", "from GetItemInfo")
  local before = A.count("RequestLoadItemDataByID")
  A.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 502)
  local e = last(A)
  eq(e.name, nil, "not cached yet")
  eq(A.count("RequestLoadItemDataByID"), before + 1, "load requested")
  local c = A.calls[#A.calls]
  eq(c.name, "RequestLoadItemDataByID"); eq(c.args[1], 7002)
  A.items[7002] = { name = "Late Gem", vendor = 1 }
  QF.fixNames()
  eq(e.name, "Late Gem", "fixed later")
  eq(QF.itemName(link(7001, "Shown")), "Shown", "bracket name first")
  eq(QF.itemName(nil), nil)
  local old = { t = 1, e = "post", link = link(7001, ""), name = "" } -- phase 1/2 stored "" for a blank link
  table.insert(QF.db.log, old)
  QF.fixNames()
  eq(old.name, "Cached Gem", "an old empty-string name is fixed too")
end)

-- Sale toast -------------------------------------------------------------------------------------
local function toast(w, name)
  local p, n = #w.printed, #w.QF.db.log
  w.fire("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of " .. name .. ".")
  eq(#w.QF.db.log, n, "toast logs nothing")
  return #w.printed - p, w.printed[#w.printed]
end

T("toast: profit for a bought-and-posted item, loss signed, farmed and unknown forms, sound", function()
  local Q = newWorld(nil)
  Q.fire("ADDON_LOADED", "QuickFlips")
  local QF = Q.QF
  local GIL = link(3842, "Green Iron Leggings")
  QF.logEvent({ e = "buy", name = "Green Iron Leggings", amt = 3000, link = GIL })
  QF.logEvent({ e = "post", name = "Green Iron Leggings", amt = 8000, dep = 100, link = GIL })
  local n, line = toast(Q, "Green Iron Leggings")
  eq(n, 1, "one line")
  eq(line, "|cffffd100QuickFlips|r Sold " .. GIL .. ", about |cff1eff00+4600c|r profit. Gold arrives by mail in ~60 min.", "7600 - 3000, the deposit comes back")
  eq(Q.count("PlaySound"), 1, "sound")
  QF.logEvent({ e = "buy", name = "Pricey", amt = 9000 })
  QF.logEvent({ e = "post", name = "Pricey", amt = 8000, dep = 100 })
  n, line = toast(Q, "Pricey")
  eq(line, "|cffffd100QuickFlips|r Sold Pricey, about |cffff4a3a-1400c|r profit. Gold arrives by mail in ~60 min.", "a loss")
  QF.logEvent({ e = "post", name = "Peacebloom", amt = 1001, dep = 5, link = "[Peacebloom]" })
  n, line = toast(Q, "Peacebloom")
  eq(line, "|cffffd100QuickFlips|r Sold [Peacebloom] for about 950c. Gold arrives by mail in ~60 min.", "farmed, 950.95 floored")
  -- an older copy back in the bags and a newer one listed: the listed lot sold
  QF.logEvent({ e = "buy", name = "Twin", amt = 100 })
  QF.logEvent({ e = "buy", name = "Twin", amt = 300 })
  QF.logEvent({ e = "post", name = "Twin", amt = 1000, dep = 10 })
  QF.logEvent({ e = "post", name = "Twin", amt = 1000, dep = 10 })
  QF.logEvent({ e = "expired", name = "Twin" })
  n, line = toast(Q, "Twin")
  eq(line, "|cffffd100QuickFlips|r Sold Twin, about |cff1eff00+650c|r profit. Gold arrives by mail in ~60 min.", "950 - 300, not the bagged 100")
  n, line = toast(Q, "Never Posted")
  eq(line, "|cffffd100QuickFlips|r Sold Never Posted. Gold arrives by mail in ~60 min.", "no post")
  Q.map = 1446 -- goblin AH: the post remembers its house
  QF.logEvent({ e = "buy", name = "Goblin Ware", amt = 100 })
  QF.logEvent({ e = "post", name = "Goblin Ware", amt = 1000, dep = 0 })
  Q.map = 1456
  n, line = toast(Q, "Goblin Ware")
  eq(line, "|cffffd100QuickFlips|r Sold Goblin Ware, about |cff1eff00+750c|r profit. Gold arrives by mail in ~60 min.", "15% cut")
  local sounds = Q.count("PlaySound")
  QF.db.opt.sound = false
  toast(Q, "Pricey")
  eq(Q.count("PlaySound"), sounds, "sound off")
  local p = #Q.printed
  Q.fire("CHAT_MSG_SYSTEM", "You have been awarded 5 honor.")
  Q.fire("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of .")
  Q.fire("CHAT_MSG_SYSTEM", SECRET)
  eq(#Q.printed, p, "non-matching or secret system messages print nothing")
end)

T("sale alert: our own frame at the centre, built once; Sold <name> in gold, the profit under it; a 4 s fade; opt.alert", function()
  local Q = newWorld(nil)
  Q.fire("ADDON_LOADED", "QuickFlips")
  local QF = Q.QF
  local GIL = link(3842, "Green Iron Leggings")
  QF.logEvent({ e = "buy", name = "Green Iron Leggings", amt = 3000, link = GIL })
  QF.logEvent({ e = "post", name = "Green Iron Leggings", amt = 8000, dep = 100, link = GIL })
  local frames = #Q.frames
  toast(Q, "Green Iron Leggings")
  eq(#Q.frames, frames + 1, "one frame, built at the first sale")
  local f = Q.frames[#Q.frames]
  eq(f.args[3], Q.G.UIParent, "our own frame on UIParent")
  eq(f.shown, true, "shown")
  eq(f.title.args[3], "GameFontNormalHuge", "gold"); eq(f.title.text, "Sold Green Iron Leggings")
  eq(f.sub.text, "about |cff1eff00+4600c|r profit", "the signed profit")
  local function arg(name) for i = #Q.calls, 1, -1 do if Q.calls[i].name == name then return Q.calls[i].args[1] end end end
  eq(f.fade.kind, "AnimationGroup"); eq(arg("AnimationGroup:CreateAnimation"), "Alpha", "an Alpha animation")
  eq(arg("Animation:SetFromAlpha"), 1); eq(arg("Animation:SetToAlpha"), 0)
  eq(arg("Animation:SetStartDelay"), 4, "fades after 4 s"); eq(arg("Animation:SetDuration"), 1)
  eq(f.fade.playing, true, "the fade runs")
  f.fade.scripts.OnFinished()
  eq(f.shown, false, "hidden once faded")
  QF.logEvent({ e = "post", name = "Peacebloom", amt = 1001, dep = 5, link = "[Peacebloom]" })
  local from = #Q.calls
  toast(Q, "Peacebloom")
  eq(#Q.frames, frames + 1, "the same frame again")
  eq(f.shown, true); eq(f.title.text, "Sold Peacebloom"); eq(f.sub.text, "for about 950c", "farmed: what it brings")
  local order = {}
  for i = from + 1, #Q.calls do
    local n = Q.calls[i].name
    if n == "AnimationGroup:Stop" or n == "Frame:Show" or n == "AnimationGroup:Play" then order[#order + 1] = n end
  end
  eq(table.concat(order, ","), "AnimationGroup:Stop,Frame:Show,AnimationGroup:Play", "restarted")
  toast(Q, "Never Posted")
  eq(f.sub.text, "", "no post: the title alone")
  f.fade.scripts.OnFinished()
  QF.db.opt.alert = 0
  local n, line = toast(Q, "Green Iron Leggings")
  eq(f.shown, false, "opt.alert 0: no alert"); eq(n, 1, "the chat line still prints")
  ok(line:find("Gold arrives by mail in ~60 min.$"), line)
  QF.db.opt.alert = 1
  Q.fire("CHAT_MSG_SYSTEM", SECRET)
  eq(f.shown, false, "a secret message shows nothing")
end)

-- Login summary, mailbox money, today's spend ----------------------------------------------------------
local H = 3600
local function at(w, t, e) w.time = t; return w.QF.logEvent(e) end

T("inbox pass: db.mailMoney is the auction money not taken yet", function()
  local M = newWorld(nil)
  M.fire("ADDON_LOADED", "QuickFlips")
  M.inbox = { mail("Auction successful: Ore", 4000, START + 86400), mail("Auction expired: Junk", 0, START + 86400),
    mail("Auction successful: Taken", 0, START + 86400), mail("Hello there", 999, START + 86400, "Friend"),
    mail("Auction successful: Herb", 250, START + 86400) }
  M.fire("MAIL_INBOX_UPDATE")
  eq(M.QF.db.mailMoney, 4250, "sold mails' money; not a friend's mail")
  M.inbox = { mail("Auction expired: Junk", 0, START + 86400) }
  M.fire("MAIL_INBOX_UPDATE")
  eq(M.QF.db.mailMoney, 0, "taken: none left")
end)

T("login summary: the first PLAYER_ENTERING_WORLD only; 24 h profit, sold, expired, mailbox money, stale lots (login_summary_stale)", function()
  local Q = newWorld(nil)
  Q.fire("ADDON_LOADED", "QuickFlips")
  local QF, D = Q.QF, 86400
  at(Q, START - 5 * D, { e = "buy", name = "Loser", amt = 1000 }) -- two losing flips and a lot held: a TRAP card
  at(Q, START - 5 * D + H, { e = "post", name = "Loser", amt = 900, dep = 0 })
  at(Q, START - 4 * D, { e = "sold", name = "Loser", amt = 800 })
  at(Q, START - 4 * D + H, { e = "buy", name = "Loser", amt = 1000 })
  at(Q, START - 4 * D + 2 * H, { e = "post", name = "Loser", amt = 900, dep = 0 })
  at(Q, START - 3.5 * D, { e = "sold", name = "Loser", amt = 700 })
  at(Q, START - 3.4 * D, { e = "buy", name = "Loser", amt = 1000 })
  Q.time = START - 3 * D -- the last mailbox visit, three days ago
  Q.inbox = { mail("Auction successful: Mystery", 4000, Q.time + 29 * D), mail("Auction expired: Junk", 0, Q.time + 29 * D) }
  Q.fire("MAIL_INBOX_UPDATE")
  Q.inbox = {}
  at(Q, START - 3 * D, { e = "buy", name = "Staler", amt = 500 })
  at(Q, START - 70 * H, { e = "post", name = "Staler", amt = 900, dep = 10 })
  at(Q, START - 40 * H, { e = "expired", name = "Staler" }) -- outside the 24 h
  at(Q, START - 39 * H, { e = "post", name = "Staler", amt = 900, dep = 10 })
  at(Q, START - 30 * H, { e = "buy", name = "Oldie", amt = 1000 })
  at(Q, START - 29 * H, { e = "post", name = "Oldie", amt = 2000, dep = 0 })
  at(Q, START - 26 * H, { e = "sold", name = "Oldie", amt = 1600 }) -- +600, outside
  at(Q, START - 24 * H, { e = "expired", name = "Ghost" }) -- exactly 24 h ago: outside
  at(Q, START - 20 * H, { e = "buy", name = "Newbie", amt = 1000 })
  at(Q, START - 19 * H, { e = "post", name = "Newbie", amt = 3000, dep = 100 })
  at(Q, START - 5 * H, { e = "expired", name = "Staler" })
  at(Q, START - 4 * H, { e = "post", name = "Staler", amt = 800, dep = 10 }) -- a third post: a stale lot
  at(Q, START - 3 * H, { e = "post", name = "Herb", amt = 500, dep = 5 })
  at(Q, START - 2 * H, { e = "sold", name = "Newbie", amt = 3100 }) -- +2000
  at(Q, START - 1 * H, { e = "sold", name = "Herb", amt = 495 }) -- farmed: sold, no profit counted
  Q.time = START
  local p = #Q.printed
  Q.fire("PLAYER_ENTERING_WORLD", false, true) -- /reload
  Q.fire("PLAYER_ENTERING_WORLD", false, false) -- a zone change
  Q.fire("PLAYER_ENTERING_WORLD", true, true)
  eq(#Q.printed, p, "nothing on a reload or a zone change")
  Q.fire("PLAYER_ENTERING_WORLD", true, false)
  eq(#Q.printed, p + 2, "two lines at login")
  eq(Q.printed[p + 1], "|cffffd100QuickFlips|r Since yesterday: |cff1eff00+2000c|r profit, 2 sold, 1 expired. "
    .. "4000c waiting in your mailbox (at your last visit).")
  eq(Q.printed[p + 2], "|cffffd100QuickFlips|r 1 stale lot in Ledger > Unsold: held over a week or posted 3 times.", "one stale lot")
  QF.db.opt.loginSummary = 0
  Q.fire("PLAYER_ENTERING_WORLD", true, false)
  eq(#Q.printed, p + 2, "loginSummary 0: nothing")
  QF.db.opt.loginSummary, QF.db.mailMoney = 1, 0
  at(Q, START - 8 * D, { e = "buy", name = "Aged", amt = 100 }) -- held over a week: a second stale lot
  Q.time = START
  Q.fire("PLAYER_ENTERING_WORLD", true, false)
  eq(#Q.printed, p + 4, "two lines")
  eq(Q.printed[p + 3], "|cffffd100QuickFlips|r Since yesterday: |cff1eff00+2000c|r profit, 2 sold, 1 expired.", "no mailbox money")
  eq(Q.printed[p + 4], "|cffffd100QuickFlips|r 2 stale lots in Ledger > Unsold: held over a week or posted 3 times.", "plural")
  for _, s in ipairs(Q.printed) do ok(not s:find("Ideas") and not s:find("suggestion"), "no Ideas line: " .. s) end
  for _, c in ipairs(Q.calls) do ok(not c.name:find("^C_AuctionHouse%.Send"), "sent " .. c.name) end
  -- no stale lot: no line
  local R = newWorld(nil)
  R.fire("ADDON_LOADED", "QuickFlips")
  R.time = START
  at(R, START - 2 * H, { e = "buy", name = "Fresh", amt = 100 })
  local q = #R.printed
  R.fire("PLAYER_ENTERING_WORLD", true, false)
  eq(#R.printed, q + 1, "the Since yesterday line only")
  ok(R.printed[q + 1]:find("Since yesterday", 1, true), "Since yesterday")
end)

T("spentToday: today's buys (server day) only", function()
  local Q = newWorld(nil)
  Q.fire("ADDON_LOADED", "QuickFlips")
  local dayStart = math.floor(START / 86400) * 86400
  at(Q, dayStart - 10, { e = "buy", name = "Old", amt = 111 })
  at(Q, dayStart, { e = "buy", name = "New", amt = 222 })
  at(Q, START - 100, { e = "post", name = "New", amt = 5000 })
  at(Q, START - 50, { e = "buy", name = "Newer", amt = 333 })
  at(Q, START - 10, { e = "sold", name = "X", amt = 7000 })
  Q.time = START
  eq(Q.QF.spentToday(), 555, "222 + 333")
end)

-- End to end ---------------------------------------------------------------------------------------
T("end to end: buy, post with deposit, sold mail -> one flip with profit = money - cost - dep", function()
  local E = newWorld(nil)
  E.fire("ADDON_LOADED", "QuickFlips")
  local QF = E.QF
  local GIL = link(3842, "Green Iron Leggings")
  E.items[3842] = { name = "Green Iron Leggings", vendor = 500 }
  E.search = { { auctionID = 11, itemLink = GIL, buyoutAmount = 3000, quantity = 1, itemKey = { itemID = 3842 } } }
  E.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3842 })
  E.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
  E.time = E.time + 600
  E.fire("AUCTION_HOUSE_AUCTION_CREATED", 12)
  E.time = E.time + 30
  E.owned = { { auctionID = 12, itemLink = GIL, buyoutAmount = 8000, quantity = 1, timeLeftSeconds = 28800 - 30 } }
  E.fire("OWNED_AUCTIONS_UPDATED")
  local dep = QF.deposit(500, 2)
  eq(last(E).dep, dep, "deposit by seconds")
  E.time = E.time + 5 * 3600
  E.inbox = { mail("Auction successful: Green Iron Leggings", 7600 + dep, E.time + 30 * 86400) }
  E.fire("MAIL_INBOX_UPDATE")
  local led = QF.ledger()
  eq(#led.flips, 1); eq(#led.open, 0)
  local f = led.flips[1]
  eq(f.profit, 7600 - 3000, "profit: the mail refunds the deposit"); eq(f.cost, 3000); eq(f.sunk, dep); eq(f.farmed, false)
  eq(f.held, 600 + 30 + 5 * 3600)
  eq(led.sAll.n, 1); eq(led.s7.profit, f.profit); eq(led.s30.wins, 1)
  eq(led.hold.lots, 0); eq(led.items[1].name, "Green Iron Leggings")
  eq(led.csv(), "name,bought,sold,cost,sunk,net,profit,roi,held_hours,posts\n" ..
    "Green Iron Leggings," .. f.buyT .. "," .. f.sellT .. ",3000," .. dep .. "," .. 7600 + dep .. "," .. f.profit .. ","
    .. string.format("%.2f", f.roi) .. ",5.2,1")
  eq(f.key, "3842", "the flip carries its post's key")
end)

T("QF.ledger: 7/30/all summaries; nameless entries are named first or left out", function()
  local W = newWorld(nil)
  W.fire("ADDON_LOADED", "QuickFlips")
  local QF, log, D = W.QF, W.QF.db.log, 86400
  for _, ago in ipairs({ 40, 20, 3 }) do
    local t = W.time - ago * D
    log[#log + 1] = { t = t - 100, e = "buy", name = "Ore " .. ago, amt = 100 }
    log[#log + 1] = { t = t, e = "sold", name = "Ore " .. ago, amt = 100 + ago }
  end
  log[#log + 1] = { t = W.time, e = "post", link = link(7100, ""), amt = 50 } -- not cached
  local led = QF.ledger()
  eq(led.s7.n, 1); eq(led.s30.n, 2); eq(led.sAll.n, 3)
  eq(led.s7.profit, 3); eq(led.s30.profit, 23); eq(led.sAll.profit, 63)
  eq(#led.open, 0, "the nameless post is left out")
  W.items[7100] = { name = "Glorious Shoulder Pads of the Defender", vendor = 1 }
  led = QF.ledger()
  eq(#led.open, 1); eq(led.open[1].name, "Glorious Shoulder Pads of the Defender", "named on the next build")
end)

T("QF.ledger: r.cancels by itemID from each cancel mail that unposted a lot with an ask (phase 3, the scan's pairing)", function()
  local W = newWorld(nil)
  W.fire("ADDON_LOADED", "QuickFlips")
  local QF, log = W.QF, W.QF.db.log
  log[#log + 1] = { t = W.time - 300, e = "buy", name = "Belt", amt = 100 }
  log[#log + 1] = { t = W.time - 200, e = "post", name = "Belt", amt = 39900, key = "3842:b7", dep = 5 }
  log[#log + 1] = { t = W.time - 100, e = "cancel", name = "Belt" }
  local led = QF.ledger()
  eq(#led.cancels[3842], 1); eq(led.cancels[3842][1].ask, 39900); eq(led.cancels[3842][1].t, W.time - 100)
  eq(QF.ctx().cancels, led.cancels, "QF.ctx carries them")
end)

T("a nameless post is named before its sold mail is matched", function()
  local W = newWorld(nil)
  W.fire("ADDON_LOADED", "QuickFlips")
  local QF, P = W.QF, link(7200, "")
  QF.db.log[1] = { t = W.time, e = "post", link = P, key = "7200", amt = 900 }
  W.items[7200] = { name = "Pads of the Defender", vendor = 1 }
  W.inbox = { mail("Auction successful: Pads of the Defender", 855, START + 30 * 86400) }
  W.fire("MAIL_INBOX_UPDATE")
  local e = last(W)
  eq(e.e, "sold"); eq(e.key, "7200"); eq(e.link, P)
end)

T("ledger cache: one replay until onLog, a filled-in post, a fixed name, a bypassing write or a minute", function()
  local W = newWorld(nil)
  W.fire("ADDON_LOADED", "QuickFlips")
  local QF, Lg, replays = W.QF, W.ns.Ledger, 0
  local replay = Lg.replay
  Lg.replay = function(...) replays = replays + 1; return replay(...) end
  local GIL = link(3842, "Green Iron Leggings")
  QF.logEvent({ e = "buy", name = "Green Iron Leggings", amt = 3000, link = GIL })
  QF.logEvent({ e = "sold", name = "Green Iron Leggings", amt = 5000, link = GIL })
  QF.logEvent({ e = "buy", name = "Green Iron Leggings", amt = 2500, link = GIL })
  local led = QF.ledger()
  for _ = 1, 100 do eq(QF.ledger(), led, "the same build") end
  eq(replays, 1, "one replay for 101 calls")
  local b = led.byName["Green Iron Leggings"]
  eq(#b.flips, 1); eq(b.flips[1].profit, 2000); eq(#b.open, 1); eq(b.open[1].cost, 2500); eq(b.item.n, 1); eq(b.item.profit, 2000)
  W.fire("AUCTION_HOUSE_AUCTION_CREATED", 77) -- a post from Blizzard's UI: no name yet, left out of the replay
  ok(QF.ledger() ~= led, "onLog drops the cache"); eq(replays, 2)
  led = QF.ledger()
  eq(led.open[1].posted, false, "the unfilled post is not in the replay yet"); eq(replays, 2)
  W.owned = { { auctionID = 77, itemLink = GIL, buyoutAmount = 9000, quantity = 1 } }
  W.fire("OWNED_AUCTIONS_UPDATED")
  led = QF.ledger()
  eq(replays, 3, "the fill rebuilds"); eq(led.open[1].posted, true, "the post joined its lot")
  QF.db.log[#QF.db.log + 1] = { t = W.time, e = "buy", link = link(7300, ""), amt = 1 } -- written past logEvent, nameless
  led = QF.ledger()
  eq(replays, 4, "a write that bypassed logEvent rebuilds"); eq(led.byName[""], nil, "nameless: left out")
  eq(QF.ledger(), led); eq(replays, 4)
  W.items[7300] = { name = "Late Ring", vendor = 1 }
  led = QF.ledger()
  eq(replays, 5, "a fixed name rebuilds"); ok(led.byName["Late Ring"], "named")
  local buy = QF.db.log[1]
  buy.amt = 1000 -- changed in place (same length) and announced through onLog
  QF.fire(QF.onLog, buy)
  led = QF.ledger()
  eq(replays, 6, "onLog alone rebuilds"); eq(led.byName["Green Iron Leggings"].flips[1].profit, 4000)
  W.time = W.time + 59
  eq(QF.ledger(), led, "59 s: still cached")
  W.time = W.time + 1
  ok(QF.ledger() ~= led, "a minute: rebuilt (the 7/30-day windows move)"); eq(replays, 7)
  Lg.replay = replay
end)

T("the post fill values its posts after the fill loop: each sees every post that update filled as an ask", function()
  local today = math.floor(START / 86400)
  local W = newWorld({ h = { F = { ["3842"] = today .. ":40000:41000:7" }, G = {} } })
  W.fire("ADDON_LOADED", "QuickFlips")
  local QF, GIL = W.QF, link(3842, "Green Iron Leggings")
  W.items[3842] = { name = "Green Iron Leggings", vendor = 500 }
  W.fire("AUCTION_HOUSE_AUCTION_CREATED", 81); W.fire("AUCTION_HOUSE_AUCTION_CREATED", 82) -- Blizzard's UI: no key yet
  local a, b = QF.db.log[#QF.db.log - 1], QF.db.log[#QF.db.log]
  W.owned = { { auctionID = 81, itemLink = GIL, buyoutAmount = 45000, quantity = 1 },
    { auctionID = 82, itemLink = GIL, buyoutAmount = 46000, quantity = 1 } }
  W.fire("OWNED_AUCTIONS_UPDATED")
  eq(#QF.ledger().asks[3842], 2, "both posts are open asks")
  eq(a.fair, 41000); eq(a.fairEv, "Thin", "7 listings less your 2 posts: weight 5"); eq(b.fair, 41000); eq(b.fairEv, "Thin")
end)

T("an inbox pass of 30 sales: every fair value from one ledger build and warm memos, worked out before any is logged", function()
  local today, items, h = math.floor(START / 86400), {}, {}
  for i = 1, 30 do -- 30 plate legs at the same level: one similar-items group
    items[70000 + i] = "4:4:7:2:50:55::100"
    h[tostring(70000 + i)] = today .. ":" .. (20000 + i * 100) .. ":" .. (20000 + i * 100) .. ":6"
  end
  local W = newWorld({ items = items, h = { F = h, G = {} } })
  W.fire("ADDON_LOADED", "QuickFlips")
  local QF, Lg, Core = W.QF, W.ns.Ledger, W.ns.Core
  local snap = {} -- the scan: each leg's 6 listings without a suffix (the gear model's view of its key)
  for i = 1, 30 do snap[tostring(70000 + i)] = Core.snapEncode({ ["0"] = { (20000 + i * 100) * 4, (20500 + i * 100) * 4 } }) end
  QF.db.snap.F = { t = START, n = 60, u = "", i = snap }
  for i = 1, 30 do QF.logEvent({ e = "post", name = "Plate " .. i, key = tostring(70000 + i), amt = 25000 + i }) end
  QF.logEvent({ e = "post", name = "Odd Thing", key = "79999", amt = 100 }) -- no facts, no history: no fair value
  local want = {}
  for i = 1, 30 do want[i] = { QF.market(tostring(70000 + i)) } end
  W.time = W.time + 60 -- the ledger cache a minute old and the memos wiped: the pass starts cold
  QF.fairChanged()
  local replay, decode, replays, decodes = Lg.replay, Core.snapDecode, 0, 0
  Lg.replay = function(...) replays = replays + 1; return replay(...) end
  Core.snapDecode = function(...) decodes = decodes + 1; return decode(...) end
  for i = 1, 30 do W.inbox[i] = mail("Auction successful: Plate " .. i, 24000 + i, START + 30 * 86400) end
  W.inbox[31] = mail("Auction successful: Odd Thing", 95, START + 30 * 86400)
  W.fire("MAIL_INBOX_UPDATE")
  Lg.replay, Core.snapDecode = replay, decode
  local log = QF.db.log
  eq(count(log, "sold"), 31)
  eq(replays, 1, "one ledger build for the pass, also for a sale with no fair value")
  eq(decodes, 30, "each item's keys built once (the judged item and its 29 similar items)")
  for i = 1, 30 do
    local e = log[31 + i]
    eq(e.name, "Plate " .. i); ok(e.fair, "priced"); eq(e.fair, want[i][1], e.name); eq(e.fairEv, want[i][2], e.name)
  end
  eq(log[62].name, "Odd Thing"); eq(log[62].key, "79999"); eq(log[62].fair, nil, "none known"); eq(log[62].fairEv, nil)
  -- a sale with no post to take a key from carries no fair value; a fair value that errors never costs the entry
  local market = QF.market
  QF.market = function() error("a fair-value error") end
  W.inbox = { mail("Auction successful: Stranger", 500, START + 30 * 86400), mail("Auction successful: Plate 1", 777, START + 30 * 86400) }
  W.fire("MAIL_INBOX_UPDATE")
  QF.market = market
  eq(#log, 64, "both logged"); eq(log[63].name, "Stranger"); eq(log[63].fair, nil); eq(log[64].amt, 777); eq(log[64].fair, nil)
end)

-- Fair value inputs from the real ledger --------------------------------------------------------------
T("your outcomes reach gear's fair value: QF.ledger outs by itemID (sold, expired, cancel; 14 days), QF.ctx, the keys", function()
  local today = math.floor(START / 86400)
  local items = {}
  for id, req in pairs({ [50000] = 50, [50001] = 47, [50002] = 52 }) do
    items[id] = "4:4:7:2:" .. req .. ":" .. (req + 5) .. "::100" -- plate legs, every fact stored: no item read
  end
  local W = newWorld({ items = items, h = { F = { ["2589"] = today .. ":100:100:1" }, G = {} } }) -- a scan ran once
  W.fire("ADDON_LOADED", "QuickFlips")
  local QF = W.QF
  QF.learnSuffix("Plate Legs of the Bear", "Plate Legs", nil, "50000:b12718") -- its key part's name
  QF.learnSuffix("Plate Greaves of the Bear", "Plate Greaves", nil, "50002:b12718")
  QF.logEvent({ e = "buy", name = "Plate Legs of the Bear", key = "50000:b12718", amt = 40000 })
  QF.logEvent({ e = "post", name = "Plate Legs of the Bear", key = "50000:b12718", amt = 300000, qty = 2 })
  QF.logEvent({ e = "expired", name = "Plate Legs of the Bear" })
  W.time = W.time + 3600
  QF.logEvent({ e = "post", name = "Plate Legs of the Bear", key = "50000:b12718", amt = 120000 })
  QF.logEvent({ e = "sold", name = "Plate Legs of the Bear", amt = 114000 })
  QF.logEvent({ e = "post", name = "Plate Greaves of the Bear", key = "50002:b12718", amt = 80000 }) -- a similar item's
  QF.logEvent({ e = "cancel", name = "Plate Greaves of the Bear" })
  local led = QF.ledger()
  local function outs(id)
    local t = {}
    for _, o in ipairs(led.outs[id] or {}) do t[#t + 1] = o.out .. " " .. o.ask .. " " .. o.key .. " " .. (W.time - o.t) end
    table.sort(t)
    return table.concat(t, ", ")
  end
  eq(outs(50000), "expired 150000 50000:b12718 3600, sold 120000 50000:b12718 0", "the unit asks, by the key's itemID")
  eq(outs(50002), "cancel 80000 50002:b12718 0")
  eq(#led.expires, 1); eq(led.expires[1].ask, 150000); eq(led.expires[1].key, "50000:b12718")
  eq(QF.ctx().outs, led.outs, "QF.ctx reads the ledger's outs")
  -- no scan: this key's evidence is your sale (the expiry, 0.9 x 150000, is not under it: unused); Plate Greaves' cancel
  -- at 0.9 x 80000 is the similar items' level: half each, sqrt(120000 x 72000) = 92,952
  local v, ev, w, _, f = QF.market("50000:b12718")
  eq(f.gear, true); eq(f.name, "of the Bear"); eq(f.layer, "item"); eq(f.own.ns, 1); eq(f.own.ne, 0); eq(f.nsim, 1)
  eq(v, 92900); eq(ev, "Some"); eq(w, 2, "1 of this key + 1 similar")
  eq(QF.fairSources(f), "this item of the Bear: you sold 1")
  -- 15 days later the outcomes are out of the window: no price
  W.time = W.time + 15 * 86400
  QF.fairChanged()
  eq(next(QF.ledger().outs), nil, "14 days only")
  v, ev, w, _, f = QF.market("50000:b12718")
  eq(v, nil); eq(f.why, "none"); eq(QF.fairWhy(f), "No price: nothing of the Bear in 3 days")
end)

T("sales reach fair value: QF.ledger sales by itemID, the last 14 days only, the 10 newest, newest last", function()
  local W = newWorld(nil)
  W.fire("ADDON_LOADED", "QuickFlips")
  local QF, log, D = W.QF, W.QF.db.log, 86400
  local function flip(t, ask)
    log[#log + 1] = { t = t - 60, e = "post", name = "Plate Legs", key = "60000:b12718", amt = ask }
    log[#log + 1] = { t = t, e = "sold", name = "Plate Legs", amt = ask - 50 }
  end
  flip(W.time - 14 * D - 1, 999) -- a second too old
  flip(W.time - 14 * D, 1000)
  local s = QF.ledger().sales[60000]
  eq(#s, 1, "the sale over 14 days ago is left out"); eq(s[1], 1000, "the one 14 days ago is kept, at its ask")
  for i = 1, 10 do flip(W.time - (11 - i) * 3600, 1000 + i) end
  s = QF.ledger().sales[60000]
  eq(#s, 10, "11 in the window: the 10 newest"); eq(s[1], 1001, "the oldest dropped"); eq(s[10], 1010, "newest last")
end)

-- Slash ---------------------------------------------------------------------------------------------
T("/qf ledger toggles the ledger, or says it is not loaded; help lists it", function()
  local slash = A.G.SlashCmdList.QUICKFLIPS
  A.printed = {}
  slash("ledger"); ok(A.said("ledger is not loaded"), "not loaded")
  local n = 0
  A.QF.toggleLedger = function() n = n + 1 end
  slash("LEDGER"); eq(n, 1, "toggled")
  slash("help"); ok(A.said("/qf ledger - your flips, profit and what you hold"), "help line")
end)

T("/qf opt takes the caps (gold) and the alert switches; help lists them; 0 is the default off for caps", function()
  local slash, o = A.G.SlashCmdList.QUICKFLIPS, A.QF.db.opt
  eq(o.dailyCap, 0); eq(o.itemCap, 0); eq(o.tiedCap, 0); eq(o.alert, 1); eq(o.dealChat, 1); eq(o.loginSummary, 1)
  slash("opt dailyCap 300"); eq(o.dailyCap, 300)
  slash("opt ITEMCAP 25.5"); eq(o.itemCap, 25.5)
  slash("opt tiedcap 500"); eq(o.tiedCap, 500)
  slash("opt alert 0"); eq(o.alert, 0)
  slash("opt dealChat 0"); eq(o.dealChat, 0)
  slash("opt loginSummary 0"); eq(o.loginSummary, 0)
  A.printed = {}
  slash("opt dailyCap -1"); eq(o.dailyCap, 300, "negative refused"); ok(A.said("usage: /qf opt"), "usage")
  slash("help")
  ok(A.said("/qf opt dailyCap|itemCap|tiedCap <gold> - spending caps, 0 = off"), "help: caps")
  ok(A.said("/qf opt alert|dealChat|loginSummary 1|0 - sale alert, new-deal line, login summary"), "help: switches")
  o.dailyCap, o.itemCap, o.tiedCap, o.alert, o.dealChat, o.loginSummary = 0, 0, 0, 1, 1, 1
end)

-- Rules -----------------------------------------------------------------------------------------------
T("no forbidden mail call, no AH query or restricted call, no Blizzard frame touched", function()
  eq(#violations, 0, "violations: " .. table.concat(violations, ", "))
end)

T("no global writes beyond the allowed list", function()
  for _, k in ipairs(writes) do ok(ALLOWED[k], "wrote " .. tostring(k)) end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
