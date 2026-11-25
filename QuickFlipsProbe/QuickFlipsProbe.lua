-- QuickFlipsProbe: one-off checks of the WoW Forever client for QuickFlips. Never shipped.
-- Every check prints one line to chat and appends to QuickFlipsProbeDB.log; the results are read from
-- WTF\Account\*\SavedVariables\QuickFlipsProbe.lua after a /reload.
-- Rules: nothing here runs an AH action without a click. Searches are passive (we only
-- listen while the user uses Blizzard's UI); the only queries we send are /qfp rep and /qfp owned,
-- one per typed command.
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
  P.bareDone() -- never two armed buttons at once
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
  P.bareDone() -- never two armed buttons at once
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

---------------------------------------------------------------- P13: clean retest of direct AH calls
-- P8's button disabled itself, logged, and ran the call inside pcall before PlaceBid/PostItem; Forever is
-- reported to block that. Here the restricted call is the only thing OnClick does ("bare"); bookkeeping
-- runs in PostClick. The "disable", "pcall" and "log" variants each add back exactly one of P8's suspects.
local bare = CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate")
bare:SetSize(460, 32)
bare:SetFrameStrata("HIGH")
bare:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 260)
bare:SetMovable(true)
bare:RegisterForClicks("LeftButtonUp")
bare:RegisterForDrag("RightButton")
bare:SetScript("OnDragStart", bare.StartMoving)
bare:SetScript("OnDragStop", bare.StopMovingOrSizing)
bare:Hide()

function P.bareDone(msg)
  if not P.bare then return end
  P.bare = nil
  bare:SetScript("OnClick", nil)
  bare:SetScript("PostClick", nil)
  bare:Enable()
  bare:Hide()
  if msg then say(msg) end
end

-- Bookkeeping runs in PostClick (after OnClick), so OnClick holds nothing but the call under test.
local function bareAfter(extra)
  local t = P.bare
  log("P13:clicked", { kind = t and t.kind, variant = t and t.variant, extra = extra })
  if not t then return end -- already resolved (e.g. blocked) during the call
  t.clicked = true
  bare:Disable()
  C_Timer.After(10, function()
    if P.bare == t then log("P13:timeout", { kind = t.kind, variant = t.variant }); P.bareDone("P13 no result after 10s (logged)") end
  end)
end

local function bareArm(kind, variant, id, text, onClick, postClick)
  if P.armed then disarm() end -- never two armed buttons at once
  local t = { kind = kind, variant = variant, id = id }
  P.bare = t
  log("P13:armed", { kind = kind, variant = variant, id = id, text = text })
  bare:SetScript("OnClick", onClick)
  bare:SetScript("PostClick", postClick or function() bareAfter() end)
  bare:SetText(text)
  bare:Enable()
  bare:Show()
  say("P13 armed (" .. kind .. ", " .. variant .. "): left-click the new button once")
  C_Timer.After(120, function()
    if P.bare == t and not t.clicked then P.bareDone("P13 disarmed after 2 minutes unused") end
  end)
end

function cmd.arm13(maxSilver, variant)
  if not P.ahOpen then return say("open the auction house first") end
  if maxSilver and not tonumber(maxSilver) then return say("usage: /qfp arm13 <maxSilver> [bare|disable|pcall|log]") end
  variant = variant or "bare"
  if not ({ bare = true, disable = true, pcall = true, log = true })[variant] then
    return say("variant must be bare, disable, pcall or log")
  end
  local cap = (tonumber(maxSilver) or 100) * 100
  local last = P.last
  if not last or #last.rows == 0 then return say("open an item in Blizzard's Buy tab first") end
  local best
  for _, r in ipairs(last.rows) do
    if r.buy and r.buy > 0 and not r.own and not r.acct and (not best or r.buy < best.buy) then best = r end
  end
  if not best then return say("no buyout rows in the last search") end
  if best.buy > cap then
    return say(("cheapest is %s, above the cap %s. Use /qfp arm13 <maxSilver>"):format(money(best.buy), money(cap)))
  end
  if GetMoney() < best.buy then return say("not enough gold") end
  local id, buy = best.id, best.buy
  local onClick, postClick
  if variant == "bare" then
    onClick = function() C_AuctionHouse.PlaceBid(id, buy) end
  elseif variant == "disable" then -- P8 suspect 1: button disabled before the call
    onClick = function(self) self:Disable(); C_AuctionHouse.PlaceBid(id, buy) end
  elseif variant == "log" then -- P8 suspect 3: addon work (logging) before the call
    onClick = function() log("P13:beforeCall", { id = id }); C_AuctionHouse.PlaceBid(id, buy) end
  else -- P8 suspect 2: the call wrapped in pcall, the way P8 did it
    local err
    onClick = function()
      local ok, e = pcall(function() C_AuctionHouse.PlaceBid(id, buy) end)
      err = not ok and tostring(e) or nil
    end
    postClick = function() bareAfter(err) end
  end
  bareArm("buy", variant, id, ("[P13 %s] Buy %s for %s"):format(variant, best.link or "?", money(buy)), onClick, postClick)
end

function cmd.post13(bag, slot, silver)
  if not P.ahOpen then return say("open the auction house first") end
  local loc, err = bagLoc(bag, slot)
  if not loc then return say(err) end
  local buyout = (tonumber(silver) or 0) * 100
  if buyout <= 0 then return say("usage: /qfp post13 <bag> <slot> <silver>") end
  if not C_AuctionHouse.IsSellItemValid(loc, false) then return say("item can't be auctioned") end
  if C_AuctionHouse.GetItemCommodityStatus(loc) == Enum.ItemCommodityStatus.Commodity then
    return say("that's a commodity; pick gear or another non-stacking item")
  end
  local link, guid = C_Item.GetItemLink(loc), C_Item.GetItemGUID(loc)
  -- OnClick: a pure read (is it still the same item?) then the call. Everything else waits for PostClick.
  -- The check result is recorded instead of re-read later, because a successful post removes the item from the bag.
  local stage, moved, needs = "post", false, nil
  local function onClick()
    if not (loc:IsValid() and C_Item.GetItemGUID(loc) == guid) then moved = true; return end
    if stage == "post" then
      needs = C_AuctionHouse.PostItem(loc, 1, 1, nil, buyout)
    else
      C_AuctionHouse.ConfirmPostItem(loc, 1, 1, nil, buyout)
    end
  end
  local function postClick()
    if moved then return P.bareDone("item moved; nothing posted") end
    if stage == "post" then
      log("P13:postReturned", { needs = needs })
      if needs and P.bare then
        stage = "confirm"
        bare:SetText("[P13] Confirm post of " .. (link or "?"))
        bare:Disable() -- a beat before the confirm click, so a double-click can't confirm unread
        local t = P.bare
        C_Timer.After(1, function() if P.bare == t then bare:Enable() end end)
        return
      end
    end
    bareAfter(stage)
  end
  bareArm("post", "bare", nil, ("[P13] Post %s for %s (%s)"):format(link or "?", money(buyout), durLabel(1)), onClick, postClick)
end

-- Lists your own auctions (one query per command) so /qfp cancel13 can pick one.
function cmd.owned()
  if not P.ahOpen then return say("open the auction house first") end
  P.wantOwned = true
  C_AuctionHouse.QueryOwnedAuctions({ { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } })
end

-- Only our own /qfp owned query rebuilds the numbered list; Blizzard's Auctions tab re-queries in a
-- different order, and rebuilding then would make /qfp cancel13 <n> point at a different auction.
function P.OWNED_AUCTIONS_UPDATED()
  if not P.wantOwned then return end
  P.wantOwned = nil
  P.owned = {}
  for i, a in ipairs(C_AuctionHouse.GetOwnedAuctions()) do
    P.owned[i] = { id = a.auctionID, link = a.itemLink, buyout = a.buyoutAmount, status = a.status, left = a.timeLeft }
  end
  log("P13:owned", { n = #P.owned, rows = P.owned })
  for i, a in ipairs(P.owned) do
    say(("%d: %s buyout %s%s"):format(i, a.link or "?", money(a.buyout), a.status == 1 and " (sold)" or ""))
  end
  if #P.owned == 0 then say("you have no auctions up") end
end

function cmd.cancel13(n)
  if not P.ahOpen then return say("open the auction house first") end
  local a = P.owned and P.owned[tonumber(n) or 0]
  if not a then return say("run /qfp owned first, then /qfp cancel13 <number>") end
  if a.status == 1 then return say("that one already sold") end
  local id = a.id
  local cost = C_AuctionHouse.GetCancelCost(id)
  bareArm("cancel", "bare", id, ("[P13] Cancel %s (costs %s)"):format(a.link or "?", money(cost)), function()
    C_AuctionHouse.CancelAuction(id)
  end)
end

-- Forever reportedly passes the AH's id here, not the auction's, so success = our cancel was clicked.
function P.AUCTION_CANCELED(id)
  log("P13:canceled", { id = id, expected = P.bare and P.bare.id })
  if P.bare and P.bare.kind == "cancel" and P.bare.clicked then P.bareDone("P13 cancel completed") end
end

function cmd.help()
  say("/qfp sv | env | api | rep | arm [maxSilver] | post <bag> <slot> <silver> | bags | tmog | mail | links | dep <bag> <slot> | status | clear")
  say("P13: /qfp arm13 [maxSilver] [bare|disable|pcall|log] | post13 <bag> <slot> <silver> | owned | cancel13 <number>")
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
  P.bareDone("AH closed, P13 disarmed")
end

function P.AUCTION_HOUSE_POST_WARNING(...) log("P8:postWarning", pack(...)) end
function P.AUCTION_HOUSE_POST_ERROR(...)
  log("P8:postError", pack(...))
  if P.armed and P.armed.kind == "post" then disarm("P8 post error (logged)") end
  if P.bare and P.bare.kind == "post" then P.bareDone("P13 post error (logged)") end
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
  if P.bare and P.bare.kind == "post" and P.bare.clicked then P.bareDone("P13 post completed") end
end

function P.AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID)
  log("P8:purchaseCompleted", { id = auctionID })
  if P.armed then disarm("P8 purchase completed") end
  -- only our own click on the auction we armed counts; a buy made in Blizzard's UI meanwhile does not
  if P.bare and P.bare.kind == "buy" and P.bare.clicked and auctionID == P.bare.id then P.bareDone("P13 purchase completed") end
end

function P.AUCTION_HOUSE_SHOW_ERROR(err)
  log("P8:showError", { err = err })
  if P.armed then disarm("P8 AH error " .. tostring(err) .. " (logged)") end
  if P.bare and P.bare.clicked then P.bareDone("P13 AH error " .. tostring(err) .. " (logged)") end
end

function P.UI_ERROR_MESSAGE(errType, msg)
  if P.armed or P.bare then log("P8:uiError", { type = errType, msg = msg }) end
end

function P.ADDON_ACTION_FORBIDDEN(addon, func)
  log("P8:forbidden", { addon = addon, func = func, p13 = P.bare and (P.bare.kind .. "/" .. P.bare.variant) })
  if addon == ADDON then P.bareDone("P13 FORBIDDEN by the game (logged)") end
end
function P.ADDON_ACTION_BLOCKED(addon, func)
  log("P8:blocked", { addon = addon, func = func, p13 = P.bare and (P.bare.kind .. "/" .. P.bare.variant) })
  if addon == ADDON then P.bareDone("P13 BLOCKED by the game (logged)") end
end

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
    "AUCTION_HOUSE_POST_WARNING", "AUCTION_HOUSE_POST_ERROR", "AUCTION_CANCELED", "OWNED_AUCTIONS_UPDATED",
    "CHAT_MSG_SYSTEM", unpack(THROTTLE) }) do
    if not pcall(f.RegisterEvent, f, e) then log("P3:unknownEvent", { event = e }) end
  end
end

f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, event, ...)
  if P[event] then safe(event, P[event], ...) end
end)
