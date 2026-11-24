-- QuickFlipsProbe: one-off checks of the WoW Forever client for QuickFlips. Never shipped.
-- Every check prints one line to chat and appends to QuickFlipsProbeDB.log; the developer reads
-- WTF\Account\*\SavedVariables\QuickFlipsProbe.lua after a /reload.
-- Rules: nothing here runs an AH action without a click. Searches are passive (we only
-- listen while the user uses Blizzard's UI); /qfp rep is the only query we send.
local ADDON = ...
local P = { ahOpen = false, last = nil, repEvents = 0, repSeq = 0 }
local MAXLOG = 4000    -- rolling log for passive listeners (searches, throttle events)
local KEEP = 20        -- one-off command results are kept per tag in db.results, never rolled out
local PASSIVE = { ["P6:search"] = true, ["P11:browse"] = true, ["P10:systemMsg"] = true }
local REP_COOLDOWN = 900
local db

local f = CreateFrame("Frame")

local function say(msg) print("|cff33ff99QuickFlipsProbe|r " .. tostring(msg)) end

local function log(tag, data)
  local e = { t = GetServerTime(), p = GetTimePreciseSec(), tag = tag, d = data }
  if PASSIVE[tag] or tag:find("^P4:") then
    local L = db.log
    if #L >= MAXLOG then table.remove(L, 1) end
    L[#L + 1] = e
  else
    local R = db.results[tag] or {}
    if #R >= KEEP then table.remove(R, 1) end
    R[#R + 1] = e
    db.results[tag] = R
  end
end

local function durLabel(i)
  return _G["AUCTION_DURATION_" .. ({ "ONE", "TWO", "THREE" })[i]] or ("duration " .. i)
end

local function pack(...) return { n = select("#", ...), ... } end

local function safe(tag, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    if db then log(tag .. ":error", tostring(err)) end
    say(tag .. " error: " .. tostring(err))
  end
end

local function money(c)
  if not c then return "nil" end
  return GetMoneyString and GetMoneyString(c, true) or tostring(c)
end

local function keyCopy(k)
  if type(k) ~= "table" then return k end
  return { itemID = k.itemID, itemLevel = k.itemLevel, itemSuffix = k.itemSuffix, battlePetSpeciesID = k.battlePetSpeciesID }
end

local function resolve(path)
  local t = _G
  for part in path:gmatch("[^%.]+") do
    if type(t) ~= "table" then return nil end
    t = t[part]
  end
  return t
end

local function bagRange()
  return 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4)
end

local function bagLoc(bag, slot)
  bag, slot = tonumber(bag), tonumber(slot)
  if not bag or not slot then return nil, "usage: <bag> <slot> (see /qfp bags)" end
  local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
  if not loc:IsValid() then return nil, "no item in bag " .. bag .. " slot " .. slot end
  return loc
end

---------------------------------------------------------------- one button for P8
-- No global name: a macro must not be able to /click it (one hardware click = one action).
local btn = CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate")
btn:SetSize(420, 32)
btn:SetFrameStrata("HIGH")
btn:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 220)
btn:SetMovable(true)
btn:RegisterForClicks("LeftButtonUp")
btn:RegisterForDrag("RightButton") -- moving it can never count as a left click
btn:SetScript("OnDragStart", btn.StartMoving)
btn:SetScript("OnDragStop", btn.StopMovingOrSizing)
btn:Hide()

local function disarm(reason)
  P.armed, P.busy = nil, nil
  btn:Enable()
  btn:Hide()
  if reason then say(reason) end
end

-- One click = one protected call. The button disables itself until the result arrives.
btn:SetScript("OnClick", function()
  local a = P.armed
  if not a or P.busy then return end
  local token = {}
  P.busy = token
  btn:Disable()
  safe("P8:click", a.click)
  C_Timer.After(10, function()
    if P.busy == token then log("P8:timeout", { kind = a.kind }); disarm("no result after 10s (logged)") end
  end)
end)

---------------------------------------------------------------- commands
local cmd = {}

function cmd.sv()
  say(("P1 boots=%d filler=%d rows (log %d entries)"):format(db.boots, #(db.filler or {}), #db.log))
end

function cmd.env()
  local version, build, date, toc = GetBuildInfo()
  local mapID = C_Map.GetBestMapForUnit("player")
  local mi = mapID and C_Map.GetMapInfo(mapID)
  local name, realm = UnitFullName("player")
  local d = {
    version = version, build = build, date = date, toc = toc,
    project = WOW_PROJECT_ID, camelot = WOW_PROJECT_CAMELOT, mainline = WOW_PROJECT_MAINLINE,
    realm = GetRealmName(), normRealm = GetNormalizedRealmName(), name = name, fullRealm = realm,
    faction = UnitFactionGroup("player"), server = GetServerTime(), localTime = time(),
    map = mapID, mapName = mi and mi.name, parentMap = mi and mi.parentMapID,
    zone = GetZoneText(), subzone = GetSubZoneText(), money = GetMoney(),
  }
  log("P2:env", d)
  say(("P2 build %s toc %s project %s realm '%s' map %s (%s)"):format(
    tostring(build), tostring(toc), tostring(WOW_PROJECT_ID), tostring(d.realm), tostring(mapID), tostring(d.mapName)))
end

local API = {
  "C_AuctionHouse.SupportsCopperValues", "C_AuctionHouse.ReplicateItems", "C_AuctionHouse.GetNumReplicateItems",
  "C_AuctionHouse.GetReplicateItemInfo", "C_AuctionHouse.GetReplicateItemLink", "C_AuctionHouse.GetReplicateItemTimeLeft",
  "C_AuctionHouse.SendBrowseQuery", "C_AuctionHouse.GetBrowseResults", "C_AuctionHouse.RequestMoreBrowseResults",
  "C_AuctionHouse.SendSearchQuery", "C_AuctionHouse.SearchForItemKeys", "C_AuctionHouse.GetItemSearchResultInfo",
  "C_AuctionHouse.HasFullItemSearchResults", "C_AuctionHouse.PlaceBid", "C_AuctionHouse.PostItem",
  "C_AuctionHouse.ConfirmPostItem", "C_AuctionHouse.CancelAuction", "C_AuctionHouse.GetCancelCost",
  "C_AuctionHouse.QueryOwnedAuctions", "C_AuctionHouse.GetOwnedAuctions", "C_AuctionHouse.CalculateItemDeposit",
  "C_AuctionHouse.IsThrottledMessageSystemReady", "C_AuctionHouse.IsSellItemValid", "C_AuctionHouse.GetItemCommodityStatus",
  "C_AuctionHouse.MakeItemKey", "C_AuctionHouse.GetItemKeyInfo", "C_AuctionHouse.GetItemKeyFromItem",
  "C_Item.GetItemInfo", "C_Item.GetItemInfoInstant", "C_Item.RequestLoadItemDataByID", "C_Item.GetItemLink",
  "C_Container.GetContainerItemLink", "C_TooltipInfo.GetItemByID", "TooltipDataProcessor.AddTooltipPostCall",
  "C_TransmogCollection.GetItemInfo", "C_TransmogCollection.PlayerHasTransmogByItemInfo", "C_TransmogCollection.GetSourceInfo",
  "C_MountJournal.GetMountFromItem", "C_PetJournal.GetPetInfoByItemID",
  "GetInboxNumItems", "GetInboxHeaderInfo", "GetInboxInvoiceInfo", "CheckInbox",
  "Settings.RegisterCanvasLayoutCategory", "Settings.RegisterAddOnCategory", "Settings.OpenToCategory",
  "CreateScrollBoxListLinearView", "CreateDataProvider", "ScrollUtil.InitScrollBoxListWithScrollBar",
  "C_EventUtils.IsEventValid", "C_Cursor.GetCursorItem", "GetItemInfo", "GetMouseFocus", "GetMouseFoci",
}
local EVENTS = {
  "GLOBAL_MOUSE_DOWN", "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED",
  "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
  "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_AUCTION_CREATED", "REPLICATE_ITEM_LIST_UPDATE",
  "AUCTION_CANCELED", "OWNED_AUCTIONS_UPDATED", "AUCTION_HOUSE_SHOW_ERROR", "MAIL_INBOX_UPDATE",
}
local STRINGS = {
  "ERR_AUCTION_SOLD_S", "ERR_AUCTION_EXPIRED_S", "ERR_AUCTION_WON_S", "ERR_AUCTION_REMOVED_S",
  "AUCTION_SOLD_MAIL_SUBJECT", "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_WON_MAIL_SUBJECT",
  "AUCTION_REMOVED_MAIL_SUBJECT", "AUCTION_OUTBID_MAIL_SUBJECT", "AUCTION_DURATION_ONE",
  "AUCTION_DURATION_TWO", "AUCTION_DURATION_THREE", "AUCTION_HOUSE_UNDERCUT_TUTORIAL",
}

function cmd.api()
  local fns, evs, strs, missing = {}, {}, {}, {}
  for _, name in ipairs(API) do
    local ok = type(resolve(name)) == "function"
    fns[name] = ok
    if not ok then missing[#missing + 1] = name end
  end
  for _, e in ipairs(EVENTS) do
    if C_EventUtils and C_EventUtils.IsEventValid then
      evs[e] = C_EventUtils.IsEventValid(e)
      if not evs[e] then missing[#missing + 1] = e end
    else
      evs[e] = "unknown"
    end
  end
  for _, s in ipairs(STRINGS) do strs[s] = _G[s] end
  local copper = C_AuctionHouse.SupportsCopperValues and C_AuctionHouse.SupportsCopperValues()
  log("P3:api", { fns = fns, events = evs, strings = strs, copper = copper, ahOpen = P.ahOpen,
    ahUILoaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_AuctionHouseUI") })
  say(("P3 copperValues=%s missing: %s"):format(tostring(copper), #missing > 0 and table.concat(missing, ", ") or "none"))
end

-- P5: full scan. One call per command, refused within 15 minutes of the last one (saved, so /reload can't bypass it).
function cmd.rep()
  if not P.ahOpen then return say("open the auction house first") end
  local since = db.lastRep and (GetServerTime() - db.lastRep)
  if since and since < REP_COOLDOWN then
    log("P5:refused", { since = since })
    return say(("P5 wait %d more seconds (15-minute limit)"):format(REP_COOLDOWN - since))
  end
  P.repSeq = P.repSeq + 1
  local seq = P.repSeq
  P.repT0, P.repEvents, P.repSampled = GetTimePreciseSec(), 0, false
  f:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
  C_AuctionHouse.ReplicateItems()
  db.lastRep = GetServerTime()
  log("P5:call", { sinceLast = since })
  say("P5 ReplicateItems sent")
  C_Timer.After(60, function()
    if P.repSeq == seq and P.repEvents == 0 then
      f:UnregisterEvent("REPLICATE_ITEM_LIST_UPDATE")
      log("P5:noEvent60s", { sinceLast = since })
      say("P5 no data after 60s (logged)")
    end
  end)
end

local function repRecount(label)
  local n, missing = C_AuctionHouse.GetNumReplicateItems(), 0
  for i = 0, n - 1 do
    if not select(18, C_AuctionHouse.GetReplicateItemInfo(i)) then missing = missing + 1 end
  end
  log("P5:" .. label, { n = n, missing = missing, events = P.repEvents })
  say(("P5 %s: %d rows, %d without full info, %d events"):format(label, n, missing, P.repEvents))
end

function P.REPLICATE_ITEM_LIST_UPDATE()
  P.repEvents = P.repEvents + 1
  if P.repSampled then return end
  P.repSampled = true
  local latency = GetTimePreciseSec() - P.repT0
  local n = C_AuctionHouse.GetNumReplicateItems()
  local t0, missing, sample, suffixLinks = debugprofilestop(), 0, {}, {}
  for i = 0, n - 1 do
    local name, _, count, quality, _, level, _, minBid, _, buyout, _, _, _, owner, _, status, itemID, all =
      C_AuctionHouse.GetReplicateItemInfo(i)
    if not all then missing = missing + 1 end
    if i < 5 then
      sample[#sample + 1] = { name = name, count = count, quality = quality, level = level, minBid = minBid,
        buyout = buyout, hasOwner = owner ~= nil, status = status, itemID = itemID, all = all,
        link = C_AuctionHouse.GetReplicateItemLink(i), left = C_AuctionHouse.GetReplicateItemTimeLeft(i) }
    end
    if #suffixLinks < 10 and name and name:find(" of the ") then
      suffixLinks[#suffixLinks + 1] = C_AuctionHouse.GetReplicateItemLink(i)
    end
  end
  local readMs = debugprofilestop() - t0
  -- scope estimate for QuickFlips: quality >= uncommon, counted by item class
  local byClass, kept = {}, 0
  for i = 0, n - 1 do
    local _, _, _, quality, _, _, _, _, _, _, _, _, _, _, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(i)
    if itemID and quality and quality >= 2 then
      local classID = select(6, C_Item.GetItemInfoInstant(itemID))
      if classID then byClass[classID] = (byClass[classID] or 0) + 1; kept = kept + 1 end
    end
  end
  log("P5:data", { n = n, latency = latency, readMs = readMs, missing = missing, sample = sample,
    suffixLinks = suffixLinks, uncommonPlusByClass = byClass, uncommonPlus = kept })
  say(("P5 %d rows after %.1fs; read all in %.0f ms; %d without full info"):format(n, latency, readMs, missing))
  local seq = P.repSeq
  C_Timer.After(10, function() if P.repSeq == seq then safe("P5:recount", repRecount, "after10s") end end)
  C_Timer.After(15, function() if P.repSeq == seq then f:UnregisterEvent("REPLICATE_ITEM_LIST_UPDATE") end end)
end

-- P8 buy: arms the cheapest buyout row of the last item search the user opened in Blizzard's UI.
function cmd.arm(maxSilver)
  if not P.ahOpen then return say("open the auction house first") end
  local cap = (tonumber(maxSilver) or 100) * 100
  local last = P.last
  if not last or #last.rows == 0 then return say("open an item in Blizzard's Buy tab first") end
  local best
  for _, r in ipairs(last.rows) do
    if r.buy and r.buy > 0 and not r.own and not r.acct and (not best or r.buy < best.buy) then best = r end
  end
  if not best then return say("no buyout rows in the last search") end
  if best.buy > cap then
    return say(("cheapest is %s, above the cap %s. Use /qfp arm <maxSilver>"):format(money(best.buy), money(cap)))
  end
  if GetMoney() < best.buy then return say("not enough gold") end
  P.armed = { kind = "buy", click = function()
    log("P8:placeBid", { id = best.id, buy = best.buy, link = best.link })
    C_AuctionHouse.PlaceBid(best.id, best.buy)
  end }
  btn:SetText(("Buy %s for %s"):format(best.link or "?", money(best.buy)))
  btn:Show()
  say("P8 armed: click the button once")
end

-- P8 post: one click = PostItem; if the client wants confirmation, a second click = ConfirmPostItem.
function cmd.post(bag, slot, silver)
  if not P.ahOpen then return say("open the auction house first") end
  local loc, err = bagLoc(bag, slot)
  if not loc then return say(err) end
  local buyout = (tonumber(silver) or 0) * 100
  if buyout <= 0 then return say("usage: /qfp post <bag> <slot> <silver>") end
  if not C_AuctionHouse.IsSellItemValid(loc, false) then return say("item can't be auctioned") end
  if C_AuctionHouse.GetItemCommodityStatus(loc) == Enum.ItemCommodityStatus.Commodity then
    return say("that's a commodity; pick gear or another non-stacking item")
  end
  local link = C_Item.GetItemLink(loc)
  local guid = C_Item.GetItemGUID(loc)
  local dep = C_AuctionHouse.CalculateItemDeposit(loc, 1, 1)
  -- The slot is re-checked at click time: if the bag was sorted or the item moved, nothing is posted.
  local function sameItem()
    if loc:IsValid() and C_Item.GetItemGUID(loc) == guid then return true end
    disarm("item moved since arming; nothing posted")
  end
  P.armed = { kind = "post", click = function()
    if not sameItem() then return end
    local a = P.armed
    local needs = C_AuctionHouse.PostItem(loc, 1, 1, nil, buyout)
    log("P8:postItem", { link = link, buyout = buyout, deposit = dep, needsConfirmation = needs })
    if needs and P.armed == a then -- a post error may already have disarmed us
      P.busy = nil
      btn:SetText("Confirm post of " .. (link or "?"))
      -- re-enable after a beat so a double-click can't confirm before the warning is read
      C_Timer.After(1, function() if P.armed == a then btn:Enable() end end)
      P.armed.click = function()
        if not sameItem() then return end
        C_AuctionHouse.ConfirmPostItem(loc, 1, 1, nil, buyout)
        log("P8:confirmPostItem", { link = link })
      end
    end
  end }
  btn:SetText(("Post %s for %s (%s, deposit %s)"):format(link or "?", money(buyout), durLabel(1), money(dep)))
  btn:Show()
  say("P8 armed: click the button once")
end

-- Blizzard only answers "can this be auctioned?" while the AH window is open, so say so instead of printing nothing.
function cmd.bags()
  if not P.ahOpen then return say("open the auction house first, then /qfp bags") end
  local first, last = bagRange()
  local found = 0
  for bag = first, last do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
      if loc:IsValid() and C_AuctionHouse.IsSellItemValid(loc, false) then
        found = found + 1
        say(("bag %d slot %d: %s"):format(bag, slot, C_Item.GetItemLink(loc) or "?"))
      end
    end
  end
  say(found > 0 and (found .. " postable items listed above") or "no postable items in your bags (soulbound items can't be auctioned)")
end

local function tmog(link)
  local d = { link = link }
  local ok, app, src = pcall(C_TransmogCollection.GetItemInfo, link)
  d.ok, d.appearanceID, d.sourceID = ok, app, src
  d.hasOk, d.hasTransmog = pcall(C_TransmogCollection.PlayerHasTransmogByItemInfo, link)
  if src then
    local ok2, si = pcall(C_TransmogCollection.GetSourceInfo, src)
    d.sourceInfoOk, d.isCollected = ok2, ok2 and si and si.isCollected
  end
  return d
end

function cmd.tmog()
  local out = {}
  for _, slot in ipairs({ 1, 5, 16 }) do
    local link = GetInventoryItemLink("player", slot)
    if link then out[#out + 1] = tmog(link) end
  end
  if P.tmogLink then out[#out + 1] = tmog(P.tmogLink) end -- last item opened in the Buy tab; survives AH close
  log("P9:tmog", out)
  for _, d in ipairs(out) do
    say(("P9 %s appearance=%s hasTransmog=%s collected=%s"):format(
      tostring(d.link), tostring(d.appearanceID), tostring(d.hasTransmog), tostring(d.isCollected)))
  end
end

function cmd.mail()
  if not (MailFrame and MailFrame:IsShown()) then return say("open a mailbox first") end
  local shown, total = GetInboxNumItems()
  local rows = {}
  for i = 1, shown do
    local before = pack(GetInboxHeaderInfo(i))
    local inv = pack(GetInboxInvoiceInfo(i))
    local after = select(9, GetInboxHeaderInfo(i))
    rows[#rows + 1] = { header = before, invoice = inv, wasReadBefore = before[9], wasReadAfter = after }
  end
  log("P10:mail", { shown = shown, total = total, rows = rows })
  say(("P10 %d mails shown of %d"):format(shown or 0, total or 0))
end

function cmd.links()
  local first, last = bagRange()
  local out = {}
  for bag = first, last do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local link = C_Container.GetContainerItemLink(bag, slot)
      if link then out[#out + 1] = { bag = bag, slot = slot, link = link } end
    end
  end
  log("P11:bagLinks", out)
  say(("P11 logged %d bag links"):format(#out))
end

function cmd.dep(bag, slot)
  local loc, err = bagLoc(bag, slot)
  if not loc then return say(err) end
  local link = C_Item.GetItemLink(loc)
  local vendor = select(11, C_Item.GetItemInfo(link))
  local d = { link = link, vendor = vendor, commodity = C_AuctionHouse.GetItemCommodityStatus(loc) }
  for dur = 1, 3 do d["dur" .. dur], d["label" .. dur] = C_AuctionHouse.CalculateItemDeposit(loc, dur, 1), durLabel(dur) end
  d.map, d.ahOpen = C_Map.GetBestMapForUnit("player"), P.ahOpen
  log("P12:deposit", d)
  say(("P12 %s vendor %s deposit %s %s / %s %s / %s %s"):format(tostring(link), money(vendor),
    d.label1, money(d.dur1), d.label2, money(d.dur2), d.label3, money(d.dur3)))
end

function cmd.status()
  local counts = {}
  for _, e in ipairs(db.log) do counts[e.tag] = (counts[e.tag] or 0) + 1 end
  for tag, R in pairs(db.results) do counts[tag] = (counts[tag] or 0) + #R end
  local parts = {}
  for tag, n in pairs(counts) do parts[#parts + 1] = tag .. "=" .. n end
  table.sort(parts)
  say(#parts > 0 and table.concat(parts, " ") or "log empty")
end

function cmd.clear() db.log, db.results = {}, {}; say("log cleared (boot count kept)") end

function cmd.help()
  say("/qfp sv | env | api | rep | arm [maxSilver] | post <bag> <slot> <silver> | bags | tmog | mail | links | dep <bag> <slot> | status | clear")
end

SLASH_QUICKFLIPSPROBE1 = "/qfp"
SlashCmdList.QUICKFLIPSPROBE = function(msg)
  local name, a, b, c = strsplit(" ", strtrim(msg or ""))
  local fn = cmd[(name or ""):lower()] or cmd.help
  safe("cmd:" .. tostring(name), fn, a, b, c)
end

---------------------------------------------------------------- passive listeners
local THROTTLE = {
  "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED",
  "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
}
for _, e in ipairs(THROTTLE) do
  P[e] = function() log("P4:" .. e, { ready = C_AuctionHouse.IsThrottledMessageSystemReady() }) end
end

function P.AUCTION_HOUSE_SHOW() P.ahOpen = true; log("ah:show", {}) end
function P.AUCTION_HOUSE_CLOSED()
  P.ahOpen, P.last = false, nil
  log("ah:closed", {})
  if P.armed then disarm("AH closed, disarmed") end
end

function P.AUCTION_HOUSE_POST_WARNING(...) log("P8:postWarning", pack(...)) end
function P.AUCTION_HOUSE_POST_ERROR(...)
  log("P8:postError", pack(...))
  if P.armed and P.armed.kind == "post" then disarm("P8 post error (logged)") end
end

function P.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
  local res = C_AuctionHouse.GetBrowseResults()
  local first = {}
  for i = 1, math.min(8, #res) do
    local r = res[i]
    first[i] = { key = keyCopy(r.itemKey), min = r.minPrice, qty = r.totalQuantity, own = r.containsOwnerItem,
      appearance = r.appearanceLink }
  end
  log("P11:browse", { n = #res, full = C_AuctionHouse.HasFullBrowseResults(), first = first })
end

function P.ITEM_SEARCH_RESULTS_UPDATED(itemKey, newAuctionID)
  local n = C_AuctionHouse.GetNumItemSearchResults(itemKey)
  local rows = {}
  for i = 1, math.min(n, 20) do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if r then
      rows[#rows + 1] = { id = r.auctionID, buy = r.buyoutAmount, bid = r.bidAmount, minBid = r.minBid,
        qty = r.quantity, left = r.timeLeftSeconds, own = r.containsOwnerItem, acct = r.containsAccountItem,
        link = r.itemLink }
    end
  end
  P.last = { key = keyCopy(itemKey), rows = rows }
  if rows[1] and rows[1].link then P.tmogLink = rows[1].link end
  log("P6:search", { key = P.last.key, n = n, newAuctionID = newAuctionID,
    full = C_AuctionHouse.HasFullItemSearchResults(itemKey), rows = rows })
end

function P.AUCTION_HOUSE_AUCTION_CREATED(auctionID)
  log("P6:created", { id = auctionID })
  say("P6 your auction id " .. tostring(auctionID) .. " created")
  if P.armed and P.armed.kind == "post" then disarm("P8 post completed") end
end

function P.AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID)
  log("P8:purchaseCompleted", { id = auctionID })
  if P.armed then disarm("P8 purchase completed") end
end

function P.AUCTION_HOUSE_SHOW_ERROR(err)
  log("P8:showError", { err = err })
  if P.armed then disarm("P8 AH error " .. tostring(err) .. " (logged)") end
end

function P.UI_ERROR_MESSAGE(errType, msg)
  if P.armed then log("P8:uiError", { type = errType, msg = msg }) end
end

function P.ADDON_ACTION_FORBIDDEN(addon, func) log("P8:forbidden", { addon = addon, func = func }) end
function P.ADDON_ACTION_BLOCKED(addon, func) log("P8:blocked", { addon = addon, func = func }) end

function P.CHAT_MSG_SYSTEM(msg)
  if type(msg) == "string" and msg:lower():find("auction") then log("P10:systemMsg", { msg = msg }) end
end

function P.ADDON_LOADED(name)
  if name ~= ADDON then return end
  QuickFlipsProbeDB = QuickFlipsProbeDB or {}
  db = QuickFlipsProbeDB
  db.log = db.log or {}
  db.results = db.results or {}
  db.boots = (db.boots or 0) + 1
  if not db.filler then
    db.filler = {}
    for i = 1, 1024 do db.filler[i] = string.rep("x", 1024) end -- ~1 MB, checks large files reload
  end
  log("P1:boot", { boots = db.boots, filler = #db.filler, build = select(2, GetBuildInfo()) })
  say(("P1 boot #%d, filler %d rows. /qfp help"):format(db.boots, #db.filler))
  for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
    "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_PURCHASE_COMPLETED",
    "AUCTION_HOUSE_SHOW_ERROR", "UI_ERROR_MESSAGE", "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED",
    "AUCTION_HOUSE_POST_WARNING", "AUCTION_HOUSE_POST_ERROR",
    "CHAT_MSG_SYSTEM", unpack(THROTTLE) }) do
    if not pcall(f.RegisterEvent, f, e) then log("P3:unknownEvent", { event = e }) end
  end
end

f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, event, ...)
  if P[event] then safe(event, P[event], ...) end
end)
