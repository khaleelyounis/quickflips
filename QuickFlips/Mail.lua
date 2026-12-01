local _, ns = ...
local QF, L, Core = ns.QF, ns.Ledger, ns.Core
local SALE_DAYS = 14

-- Auction mail is read from the inbox headers only: never opened, taken, returned or deleted.
-- Amounts come from the header money; sold/won invoices have never been seen in game.
local FMTS, SOLD_PATTERN
-- The last pass's subject|money|daysLeft -> anchor time. If the client keeps daysLeft as a snapshot
-- between inbox fetches, a group of identical mails reads exactly as before, so it keeps its anchor and
-- its expiries; if daysLeft counts down live, some value in the group is new and the anchor is now.
-- (Per value alone would be wrong: a later identical mail can read a value an earlier one had.)
local prev = {}

local MAIL = " Gold arrives by mail in ~60 min."

local function money(c) return GetMoneyString(c, true) end
local function signed(c) return (c < 0 and "|cffff4a3a-" or "|cff1eff00+") .. money(math.abs(c)) .. "|r" end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

local function newestPost(name)
  local log = QF.db.log
  for i = #log, 1, -1 do
    if log[i].e == "post" and log[i].name == name then return log[i] end
  end
end

-- The last build, reused (tooltips, refreshes) until the log changes (onLog, a name fixed, a write that
-- bypassed logEvent) or it is a minute old, since the 7- and 30-day windows move with time.
local cache
QF.onLog(function() cache = nil end)

function QF.ledger()
  local log, now = QF.db.log, QF.now()
  if not QF.fixNames() and cache and cache.log == log and cache.n == #log and now - cache.at < 60 then return cache end
  local events = L.sortEvents(log)
  local r = L.replay(events) -- r.flips (sell order), r.open (oldest first)
  r.s7, r.s30, r.sAll = L.summary(r.flips, now, 7), L.summary(r.flips, now, 30), L.summary(r.flips, now)
  r.hold = L.openStats(r.open, now)
  r.items = L.byItem(r.flips)
  r.csv = function() return L.csv(r.flips) end
  r.links = {} -- name -> its newest link, for the ledger's icons, colours and tooltips
  for _, e in ipairs(events) do r.links[e.name] = e.link or r.links[e.name] end
  r.byName = {} -- name -> { item = its r.items row (nil when only farmed), flips = sell order, open = oldest first }
  local function slot(name)
    r.byName[name] = r.byName[name] or { flips = {}, open = {} }
    return r.byName[name]
  end
  for _, f in ipairs(r.flips) do table.insert(slot(f.name).flips, f) end
  for _, lot in ipairs(r.open) do table.insert(slot(lot.name).open, lot) end
  for _, it in ipairs(r.items) do slot(it.name).item = it end
  -- fair value inputs by itemID: the unit asks of your open posts, and what your sales of the last 14 days had asked
  r.asks, r.sales = {}, {}
  local function add(t, key, x)
    local id = key and Core.itemIDFromKey(key)
    if not id then return end
    t[id] = t[id] or {}
    table.insert(t[id], x)
  end
  for _, lot in ipairs(r.open) do if lot.posted and lot.ask then add(r.asks, lot.key, lot.ask) end end
  for _, f in ipairs(r.flips) do -- sell order: newest last
    if f.ask and f.sellT >= now - SALE_DAYS * 86400 then add(r.sales, f.key, f.ask) end
  end
  for id, list in pairs(r.sales) do
    while #list > 10 do table.remove(list, 1) end
  end
  -- your outcomes by itemID for gear's fair value (Core.fairSfx), 14 days: sold, expired and cancel at their unit ask
  r.outs = {}
  local since = now - SALE_DAYS * 86400
  for _, f in ipairs(r.flips) do
    if f.ask and f.sellT >= since then add(r.outs, f.key, { key = f.key, ask = f.ask, out = "sold", t = f.sellT }) end
  end
  for _, kind in ipairs({ "expires", "cancels" }) do
    for _, x in ipairs(r[kind]) do
      if x.t >= since then add(r.outs, x.key, { key = x.key, ask = x.ask, out = kind == "expires" and "expired" or "cancel", t = x.t }) end
    end
  end
  local cancels = r.cancels -- your cancelled asks by itemID, for the scan's sale pairing (Scan.lua mine)
  r.cancels = {}
  for _, x in ipairs(cancels) do add(r.cancels, x.key, { ask = x.ask, t = x.t }) end
  r.log, r.n, r.at, r.events = log, #log, now, events -- events: time order (Data.lua's yours at the scan)
  cache = r
  return r
end

-- Subjects can read "Retrieving data" until loaded: those don't parse and are read again next update.
local function readInbox()
  local db = QF.db
  db.mailReadAt = QF.now() -- the ledger's "Last mail read"
  QF.fixNames()
  FMTS = FMTS or { sold = AUCTION_SOLD_MAIL_SUBJECT, expired = AUCTION_EXPIRED_MAIL_SUBJECT,
    won = AUCTION_WON_MAIL_SUBJECT, removed = AUCTION_REMOVED_MAIL_SUBJECT }
  local mails, cash = {}, 0
  for i = 1, GetInboxNumItems() do
    local _, _, sender, subject, got, _, daysLeft, itemCount = GetInboxHeaderInfo(i)
    local kind, name
    if subject and daysLeft then kind, name = L.parseSubject(subject, FMTS) end
    got = got or 0
    -- a sold mail whose money was taken stays in the inbox (money 0) until it is closed
    if kind and not (kind == "sold" and got == 0) then
      mails[#mails + 1] = { i = i, kind = kind, name = name, sender = sender, subject = subject, money = got,
        daysLeft = daysLeft, itemCount = itemCount, group = subject .. "|" .. got }
      cash = cash + got
    end
  end
  db.mailMoney = cash -- auction money not taken yet, for the login summary
  local same, cur, now = {}, {}, QF.now()
  for _, m in ipairs(mails) do
    m.key = m.group .. "|" .. m.daysLeft
    same[m.group] = same[m.group] ~= false and prev[m.key] ~= nil
  end
  for _, m in ipairs(mails) do
    local anchor = same[m.group] and prev[m.key] or now
    if anchor < now then db.mailSnap = (db.mailSnap or 0) + 1 end -- telemetry: does the client snapshot?
    cur[m.key] = anchor
    m.expiresAt = anchor + math.floor(m.daysLeft * 86400 + 0.5)
  end
  if #mails > 0 then prev = cur end -- an empty pass (list refreshing) keeps the last anchors
  -- oldest first: identical mails pair up with their stored expiries, and events log in mail order
  table.sort(mails, function(a, b)
    if a.expiresAt ~= b.expiresAt then return a.expiresAt < b.expiresAt end
    return a.i < b.i
  end)
  -- every sale's fair value before anything is logged: each logged entry drops the ledger cache and the fair-value
  -- memos, so this way the pass builds the ledger once and reads warm memos
  local used, logs = {}, {}
  for _, m in ipairs(mails) do
    if L.newMail(db.mailSeen, used, m.subject, m.money, m.expiresAt) then
      local raw = db.mailRaw
      raw[#raw + 1] = { t = QF.now(), kind = m.kind, sender = m.sender, subject = m.subject, money = m.money,
        daysLeft = m.daysLeft, itemCount = m.itemCount, inv = { GetInboxInvoiceInfo(m.i) } }
      if #raw > 20 then table.remove(raw, 1) end
      local name = m.name
      if m.kind == "sold" then
        local post = newestPost(name)
        local e = { e = "sold", name = name, amt = m.money, key = post and post.key, link = post and post.link, fair = false }
        if e.key then
          local v, ev = QF.fairNow(e.key)
          e.fair, e.fairEv = v or false, ev
        end
        logs[#logs + 1] = e
      elseif m.kind == "expired" then
        logs[#logs + 1] = { e = "expired", name = name }
      elseif m.kind == "removed" then
        logs[#logs + 1] = { e = "cancel", name = name, cost = 0 }
      end -- won: the buy was logged at AUCTION_HOUSE_PURCHASE_COMPLETED
    end
  end
  for _, e in ipairs(logs) do QF.logEvent(e) end
end

-- The centre-screen sale alert: our own frame, built on the first sale, faded out after 4 s by its own animation.
local alertFrame
local function alert(title, sub)
  local f = alertFrame
  if not f then
    f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(600, 60)
    f:SetPoint("CENTER", 0, 150)
    f:SetFrameStrata("HIGH")
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.title:SetPoint("TOP")
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    f.sub:SetPoint("TOP", f.title, "BOTTOM", 0, -6)
    f.fade = f:CreateAnimationGroup()
    local a = f.fade:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0)
    a:SetStartDelay(4)
    a:SetDuration(1)
    f.fade:SetScript("OnFinished", function() f:Hide() end)
    alertFrame = f
  end
  f.title:SetText(title)
  f.sub:SetText(sub or "")
  f.fade:Stop()
  f:Show()
  f.fade:Play()
end

-- "A buyer has been found": an estimate only, the mail is the record.
local function saleToast(msg)
  if issecretvalue and issecretvalue(msg) then return end -- system text can be secret in chat lockdown
  SOLD_PATTERN = SOLD_PATTERN or L.subjectPattern(ERR_AUCTION_SOLD_S)
  local name = msg:match(SOLD_PATTERN)
  if not name or not QF.db then return end
  local led = QF.ledger() -- fixes names before the post lookup (and rebuilds if one changed)
  local post, lot = newestPost(name)
  for _, l in ipairs(led.open) do
    if l.name == name and l.posted then lot = l; break end
  end
  local sub
  if post and post.amt then
    local net = math.floor(post.amt * (1 - QF.db.opt.cut[post.house or QF.house()]))
    if lot and not lot.farmed then
      -- a sale refunds this post's deposit (the mail pays bid + deposit - cut)
      sub = "about " .. signed(net - lot.cost - (lot.sunk - (post.dep or 0))) .. " profit"
      QF.say("Sold " .. (post.link or name) .. ", " .. sub .. "." .. MAIL)
    else
      sub = "for about " .. money(net)
      QF.say("Sold " .. (post.link or name) .. " " .. sub .. "." .. MAIL)
    end
  else
    QF.say("Sold " .. name .. "." .. MAIL)
  end
  if QF.db.opt.alert ~= 0 then alert("Sold " .. name, sub) end
  if QF.db.opt.sound and SOUNDKIT.LOOT_WINDOW_COIN_SOUND then PlaySound(SOUNDKIT.LOOT_WINDOW_COIN_SOUND) end
end

-- The login summary: the last 24 h of the log, the auction money the last inbox pass saw, and the Ideas count.
local function summary()
  local db, now, led, sold, expired = QF.db, QF.now(), QF.ledger(), 0, 0
  if #db.log == 0 and not db.snap[QF.house()] then -- first run: say what to do instead of a row of zeros
    QF.say("open the Auction House and press Scan (about a minute) to price every item. /qf help lists the commands.")
    return
  end
  for _, r in ipairs(db.log) do
    if r.t > now - 86400 then
      if r.e == "sold" then sold = sold + 1 elseif r.e == "expired" then expired = expired + 1 end
    end
  end
  QF.say("Since yesterday: " .. signed(L.summary(led.flips, now, 1).profit) .. " profit, " .. sold .. " sold, " .. expired
    .. " expired." .. ((db.mailMoney or 0) > 0 and (" " .. money(db.mailMoney) .. " waiting in your mailbox (at your last visit).") or ""))
  local cards, stale = QF.ideas(), 0
  for _, c in ipairs(cards) do if c.kind == "STALE LOT" then stale = stale + 1 end end
  if #cards > 0 then
    QF.say(plural(#cards, "suggestion") .. " in Ideas" .. (stale > 0 and (", including " .. plural(stale, "stale lot")) or "") .. ".")
  end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("MAIL_INBOX_UPDATE")
frame:RegisterEvent("CHAT_MSG_SYSTEM")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:SetScript("OnEvent", function(_, event, msg, isReloadingUi)
  if event == "CHAT_MSG_SYSTEM" then
    saleToast(msg)
  elseif event == "PLAYER_ENTERING_WORLD" then -- msg is isInitialLogin: false on a zone change, and on a /reload
    if msg and not isReloadingUi and QF.db and QF.db.opt.loginSummary ~= 0 then summary() end
  elseif QF.db then
    readInbox()
  end
end)
