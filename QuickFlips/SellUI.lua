local _, ns = ...
local QF, Core = ns.QF, ns.Core
local ui = QF.ui

-- The Sell tab of the panel: unposted lots found in the bags, a suggested price and duration, the Post button,
-- and your auctions with an undercut watch and Cancel. UI.lua builds the panel and calls ui.buildSell once; a
-- refresh only sets values. Rule 1: the OnClick of Post, Confirm post and Cancel is that one restricted call plus
-- pure reads, and all bookkeeping runs in PostClick. A search or query is one per click, only with the AH open.
local FRESH, WAIT = 900, 10 -- a listing seen in an item search counts for 15 min; a post or cancel waits 10 s
local DURS = { "2 h", "8 h", "24 h" } -- PostItem's duration index on Forever
local SORT = { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } }
local OWN_SORT = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
local GREY, RED, ORANGE = ui.GREY, ui.RED, "|cffff8000"
local TAG = { sold = "|cff7ab4ffSOLD|r", lowest = "|cff1eff00LOWEST|r", undercut = "|cffffb84aUNDERCUT|r",
  unchecked = GREY .. "unchecked|r" }
local STATUS = { closed = "Open the auction house to check prices and post", busy = "busy, press again",
  checking = "checking prices...", posting = "posting...", cancelling = "cancelling...",
  confirm = "Confirm the post here: Blizzard's own Accept does not post it" }
local AH_ONLY = "Open the auction house"

-- ready: the armed post, which Post's OnClick reads; warn: the post Blizzard asked to confirm (Confirm's OnClick);
-- pending / cancel: the post or cancel in flight; lows: ItemKey string -> { low, n, t } from every item search;
-- owned: the last GetOwnedAuctions(); sel: the chosen bag row; extra: a name a Holding row's right-click added.
local S = { lows = {}, onOwned = QF.hooks() } -- onOwned: after each owned-auctions read (the Ideas tab)
QF.sell = S

local page, bagList, ownedList, bagNote, info, buyLabel, durLabel, below, post, confirm, statusText, ownedTitle
local checkBtn, refreshBtn
local head, boxes, durBtns, cards, bags = {}, {}, {}, {}, {}

local function vendorOf(link) return link and select(11, C_Item.GetItemInfo(link)) end
local function unitPrice(amount, qty) return math.floor(amount / math.max(qty or 1, 1)) end
local function fresh(ks) local k = ks and S.lows[ks]; if k and QF.now() - k.t <= FRESH then return k end end

-- fn after sec (WAIT) seconds, unless S[field] was cleared or replaced meanwhile (the event came, a newer wait)
local function timeout(field, fn, sec)
  local tok = {}
  S[field] = tok
  C_Timer.After(sec or WAIT, function() if S[field] == tok then S[field] = nil; fn() end end)
end

local refresh
local function live() if page and page:IsVisible() then refresh() end end

-- One item search from a click (select, Check next): only with the AH open and the system ready, as Next.
local function search(itemKey)
  if not QF.ahOpen then
    S.status = "closed"
  elseif not C_AuctionHouse.IsThrottledMessageSystemReady() then
    S.status = "busy"
  elseif itemKey then
    C_AuctionHouse.SendSearchQuery(itemKey, SORT, true)
    S.waiting, S.status = Core.itemKeyString(itemKey), "checking"
  end
end

-- Bags ---------------------------------------------------------------------------------------------------
-- Items in the bags that match an open lot not posted now, by name and (when the log has its link) link key,
-- one row per lot; rows named S.extra come first, lot or not. Pure bag reads, no request.
local function scanBags()
  local led, want, taken, top, rest = QF.ledger(), {}, {}, {}, {}
  for _, lot in ipairs(led.open) do
    if not lot.posted then
      want[lot.name] = want[lot.name] or {}
      table.insert(want[lot.name], lot)
    end
  end
  for bag = 0, 4 do -- the backpack and four bags
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local it = C_Container.GetContainerItemInfo(bag, slot)
      local link = it and not it.isBound and it.hyperlink
      local name = link and QF.itemName(link)
      local key = name and QF.keyFromLink(link)
      local logged = name and led.links[name]
      if key and (not logged or QF.keyFromLink(logged) == key) then
        taken[name] = (taken[name] or 0) + 1
        local extra, lot = name == S.extra, want[name] and want[name][taken[name]]
        if extra and not lot then lot = led.byName[name] and led.byName[name].open[1] end
        local loc = (lot or extra) and ItemLocation:CreateFromBagAndSlot(bag, slot)
        -- the AH's item reads only at the AH: floating, a commodity lot may show (Post needs the AH anyway)
        if loc and not (QF.ahOpen and C_AuctionHouse.GetItemCommodityStatus(loc) == Enum.ItemCommodityStatus.Commodity) then
          table.insert(extra and top or rest, { loc = loc, guid = C_Item.GetItemGUID(loc), link = link, name = name,
            key = key, lot = lot, icon = it.iconFileID, quality = it.quality })
        end
      end
    end
  end
  for _, r in ipairs(rest) do top[#top + 1] = r end
  return top
end

-- Price ----------------------------------------------------------------------------------------------------
local function price()
  local g, s, c = tonumber(boxes[1]:GetText()), tonumber(boxes[2]:GetText()), boxes[3]:IsShown() and tonumber(boxes[3]:GetText())
  local p = (g or 0) * 10000 + (s or 0) * 100 + (c or 0)
  if p > 0 then return p end
end

local function setPrice(p)
  boxes[1]:SetText(p and tostring(math.floor(p / 10000)) or "")
  boxes[2]:SetText(p and ("%02d"):format(math.floor(p / 100) % 100) or "")
  boxes[3]:SetText(p and boxes[3]:IsShown() and ("%02d"):format(p % 100) or "")
end

-- The suggestion for the selected item into the boxes; the suggested duration too, the first time.
local function suggest()
  local r = S.sel
  local k = fresh(r.ks)
  local v, _, _, hist = QF.market(r.key, Core.itemIDFromKey(r.key))
  S.from = k and k.low and "match lowest" or v and "fair value" or nil
  S.durHint = Core.suggestDuration(Core.daysToSell(0, Core.stats(hist, QF.today()).salesPerDay))
  S.dur = S.dur or QF.db.opt.sellDur
  setPrice(Core.suggestBuyout(k and k.low, v, vendorOf(r.link), C_AuctionHouse.SupportsCopperValues()))
end

-- A bag row's click: show it, and one item search for its prices (none with the AH closed or busy, none when quiet).
local function choose(r, quiet)
  if not (S.sel and S.sel.guid == r.guid) then S.dur = nil end -- another item: its own suggested duration
  S.sel, S.edited = r, false
  if not r.itemKey and QF.ahOpen then r.itemKey = C_AuctionHouse.GetItemKeyFromItem(r.loc) end
  r.ks = r.itemKey and Core.itemKeyString(r.itemKey)
  if not quiet then search(r.itemKey) end
  suggest()
  refresh()
end

-- Post -----------------------------------------------------------------------------------------------------
-- The post Post's OnClick makes: the item, price and duration shown, with the AH open, the item still sellable as
-- an item (a commodity would need PostCommodity) and no post in flight.
local function arm(r, buyout, dep)
  if not (r and buyout and QF.ahOpen) or S.pending or S.warn then return nil end
  if not C_AuctionHouse.IsSellItemValid(r.loc, false)
    or C_AuctionHouse.GetItemCommodityStatus(r.loc) ~= Enum.ItemCommodityStatus.Item then return nil end
  return { loc = r.loc, guid = r.guid, dur = S.dur, qty = 1, buyout = buyout, dep = dep, link = r.link, key = r.key, name = r.name }
end

-- The post did not happen (an error, no answer, the AH closed): Data.lua must not log the next post with its data.
local function endPost(msg)
  if S.pending and QF.pendingPost == S.pending.entry then QF.pendingPost = nil end
  S.pending, S.warn, S.postTok, S.status = nil, nil, nil, msg
  live()
end

local function warned(p)
  S.warn, S.status = p, "confirm"
  timeout("postTok", function() endPost("not confirmed: post again to list it") end, 60)
end

local function postState()
  local p, open, sel = S.ready, QF.ahOpen, S.sel
  local gold = not p or GetMoney() >= p.dep
  post:SetEnabled((p and open and gold and C_AuctionHouse.IsThrottledMessageSystemReady()) and true or false)
  post:SetText(S.warn and "Waiting for your confirm" or S.pending and "Posting..."
    or sel and ("Post " .. sel.name .. " (" .. DURS[S.dur] .. ")") or "Post")
  post.tooltipText = not open and AH_ONLY or not gold and "Not enough gold for the deposit" or nil
  confirm:SetShown(S.warn ~= nil)
  statusText:SetText(STATUS[S.status] or S.status or "")
  refreshBtn:SetEnabled(open)
  checkBtn:SetEnabled(open and checkBtn.n > 0)
  refreshBtn.tooltipText, checkBtn.tooltipText = not open and AH_ONLY or nil, not open and AH_ONLY or nil
end

-- Header, labels, cards and the armed post, from the selection, the boxes and the duration.
local function form()
  local r, cut = S.sel, QF.cut()
  local buyout, lot = r and price(), r and r.lot
  local basis = lot and lot.cost + lot.sunk
  for _, b in ipairs(boxes) do b:SetEnabled(r ~= nil) end
  local dep
  if r then
    ui.setItem(head, r.name, r.quality, r.icon)
    local k = fresh(r.ks)
    local v, src = QF.market(r.key, Core.itemIDFromKey(r.key))
    info:SetText((lot and (lot.farmed and "Farmed" or "Bought " .. ui.money(lot.cost)) or "No open lot")
      .. " · " .. (not k and "lowest not checked" or k.low and ("lowest listed " .. ui.money(k.low) .. " (" .. k.n .. " listed)")
      or "no other listing") .. " · " .. (v and ("fair value " .. ui.money(v) .. " (" .. src .. ")") or "no fair value"))
    dep = QF.ahOpen and C_AuctionHouse.CalculateItemDeposit(r.loc, S.dur, 1) or QF.deposit(vendorOf(r.link), S.dur)
  else
    head.name:SetText(GREY .. "Click an item in your bags to price it|r")
    head.icon:SetTexture(nil)
    head.border:SetVertexColor(0.3, 0.3, 0.3)
    info:SetText("")
  end
  buyLabel:SetText("Buyout" .. (r and S.from and (" (suggested: " .. S.from .. ")") or ""))
  durLabel:SetText("Duration" .. (r and (" (suggested: " .. DURS[S.durHint] .. ")") or ""))
  ui.pick(durBtns, r and S.dur)
  local net = buyout and Core.netSale(buyout, cut)
  cards[1]:SetText(dep and ui.exact(dep) or "-")
  cards[2]:SetText(net and ui.exact(net + dep) or "-") -- a sale refunds the deposit
  cards[3]:SetText(net and basis and ui.signed(net - basis, true) or "-")
  local even = buyout and basis and Core.breakEven(basis, cut)
  below:SetText(even and buyout < even and (RED .. "Below break-even (" .. ui.exact(even) .. ")|r") or "")
  S.ready = arm(r, buyout, dep)
  postState()
end

-- Your auctions -------------------------------------------------------------------------------------------
-- sold / lowest / undercut against the lowest other listing an item search showed in the last 15 min, else unchecked
local function statusOf(a)
  if a.status == Enum.AuctionStatus.Sold then return "sold" end
  local yours, k = a.buyoutAmount and unitPrice(a.buyoutAmount, a.quantity), fresh(Core.itemKeyString(a.itemKey))
  if not (yours and k) then return "unchecked", yours end
  return (not k.low or yours <= k.low) and "lowest" or "undercut", yours, k
end
S.statusOf = statusOf -- for the Ideas cards (QF.ideas)

local function nameOf(a) return a.itemLink and QF.itemName(a.itemLink) or ("item " .. a.itemKey.itemID) end

local function fillOwned(r, a)
  local link, id = a.itemLink, a.itemKey.itemID
  ui.setItem(r, nameOf(a), C_Item.GetItemQualityByID(link or id), C_Item.GetItemIconByID(id))
  local st, yours, k = statusOf(a)
  r.tags:SetText(TAG[st])
  local cost = QF.ahOpen and st == "undercut" and C_AuctionHouse.GetCancelCost(a.auctionID)
  if st == "sold" then
    r.meta:SetText("Sold for " .. ui.money(a.buyoutAmount or a.bidAmount or 0) .. " · gold arrives by mail in ~60 min")
  else
    local left = a.timeLeftSeconds or a.timeLeft and select(2, C_AuctionHouse.GetTimeLeftBandInfo(a.timeLeft)) -- the band's top, as Blizzard's list
    left = left and left - (QF.now() - S.ownedAt)
    local relist = st == "undercut" and Core.relistLoses(yours, k.low, QF.cut(), cost or 0, QF.deposit(vendorOf(link), 3))
    r.meta:SetText((yours and ("Yours " .. ui.money(yours)) or "Bid only") .. (k and k.low and (" · lowest " .. ui.money(k.low)) or "")
      .. (relist and (" · " .. ORANGE .. "relisting costs more than it gains|r")
      or left and left > 0 and (" · " .. math.ceil(left / 3600) .. " h left") or ""))
  end
  -- Cancel's OnClick reads its auctionID: none while it can't cancel, so a click then does nothing
  local b, can = r.cancel, cost and not S.cancel and C_AuctionHouse.CanCancelAuction(a.auctionID) and GetMoney() >= cost
  b:SetShown(st == "undercut")
  b:SetText("Cancel" .. (cost and (" " .. ui.exact(cost)) or ""))
  b:SetEnabled(can and true or false)
  b.auctionID, b.cost, b.name, b.link = can and a.auctionID or nil, cost, nameOf(a), link
  b.tooltipText = not QF.ahOpen and AH_ONLY or nil
end

-- What Check next walks: active owned items with a buyout, one per ItemKey, not commodities (an item search can't
-- price them); and which is next: never checked first, then the oldest check.
local function checkList()
  local list, seen, next, oldest = {}, {}, nil, nil
  for _, a in ipairs(S.owned or {}) do
    local ks, it = Core.itemKeyString(a.itemKey), QF.ahOpen and C_AuctionHouse.GetItemKeyInfo(a.itemKey)
    if a.status ~= Enum.AuctionStatus.Sold and a.buyoutAmount and not seen[ks] and not (it and it.isCommodity) then
      seen[ks] = true
      list[#list + 1] = a
      local t = S.lows[ks] and S.lows[ks].t or -1
      if not oldest or t < oldest then next, oldest = #list, t end
    end
  end
  return list, next
end

local function endCancel(msg)
  S.cancel, S.cancelTok, S.status = nil, nil, msg
  live()
end

function refresh()
  local sel = S.sel
  bags, S.sel = scanBags(), nil
  local extraFound = false
  for _, r in ipairs(bags) do
    if sel and r.guid == sel.guid then r.itemKey, r.ks, S.sel = sel.itemKey, sel.ks, r end -- the same item, moved or not
    if r.name == S.extra then extraFound = true end
  end
  bagList.refresh()
  bagNote:SetText(S.extra and not extraFound and (S.extra .. " is not in your bags") or "use Sell > on an Unsold row in Ledger to add one")
  form()
  local owned = S.owned or {}
  ownedTitle:SetText("Your auctions" .. GREY .. " (" .. #owned .. ")|r")
  ownedList.empty:SetText(S.owned and "No auctions up" or not QF.ahOpen and "Open the auction house and press Refresh to list them"
    or "Press Refresh, or open Blizzard's Auctions tab, to list them")
  ownedList.refresh()
  local list, k = checkList()
  checkBtn.n, checkBtn.next = #list, list[k]
  checkBtn:SetText("Check next" .. (k and (" (" .. k .. " of " .. #list .. ")") or ""))
  postState()
end

-- Events ---------------------------------------------------------------------------------------------------
local ev = {}

-- Every item search, ours or Blizzard's: the lowest other listing (our own and our alts' left out) and the count.
function ev.ITEM_SEARCH_RESULTS_UPDATED(itemKey)
  local low, n = nil, 0
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if r and (r.buyoutAmount or 0) > 0 and not r.containsOwnerItem and not r.containsAccountItem then
      local u = unitPrice(r.buyoutAmount, r.quantity)
      low, n = math.min(low or u, u), n + 1
    end
  end
  local ks = Core.itemKeyString(itemKey)
  S.lows[ks] = { low = low, n = n, t = QF.now() }
  if S.waiting == ks then S.waiting, S.status = nil, nil end
  if S.sel and S.sel.ks == ks and not S.edited then suggest() end
  live()
end
ev.ITEM_SEARCH_RESULTS_ADDED = ev.ITEM_SEARCH_RESULTS_UPDATED -- rows Blizzard's list loads as it scrolls

-- Ours from Refresh, or Blizzard's Auctions tab querying them itself.
function ev.OWNED_AUCTIONS_UPDATED()
  S.owned, S.ownedAt = C_AuctionHouse.GetOwnedAuctions(), QF.now()
  live()
  QF.fire(S.onOwned)
end

-- Data.lua logs the post from QF.pendingPost (left alone here: the order of the two handlers is not fixed).
function ev.AUCTION_HOUSE_AUCTION_CREATED()
  local p = S.pending
  if not p then return end
  S.pending, S.warn, S.postTok, S.sel = nil, nil, nil, nil
  if S.extra == p.name then S.extra = nil end -- it left the bags
  S.status = "Posted " .. (p.link or p.name) .. ": Refresh lists it below"
  live()
end

-- Blizzard asks to confirm: our Confirm post button, never an automatic confirm. A warning or an error while nothing
-- of ours is pending may come during our Post's own call, before its PostClick: that PostClick (same frame) takes it.
function ev.AUCTION_HOUSE_POST_WARNING()
  if S.pending then warned(S.pending); live() else S.warnAt = GetTime() end
end

function ev.AUCTION_HOUSE_POST_ERROR()
  if S.pending then endPost("Blizzard refused the post") else S.errAt = GetTime() end
end

-- Most failures (not enough gold, item not found, busy) come here, not as POST_ERROR.
function ev.AUCTION_HOUSE_SHOW_ERROR()
  if S.pending then
    endPost("the post failed: see Blizzard's message")
  elseif S.cancel and not S.cancel.done then
    endCancel("the cancel failed: see Blizzard's message")
  else
    S.errAt = GetTime()
  end
end

-- Also fires for an auction someone bought, so only our pending cancel's ID counts. Mail logs the cancel itself.
-- The next auction moves up under the pointer, so every Cancel stays off 1 s more: a double-click's second click
-- must not cancel it.
function ev.AUCTION_CANCELED(auctionID)
  local c = S.cancel
  if not c or c.done or c.auctionID ~= auctionID then return end
  c.done = true
  QF.logEvent({ e = "fee", id = auctionID, name = c.name, link = c.link, cost = c.cost })
  for i = #(S.owned or {}), 1, -1 do
    if S.owned[i].auctionID == auctionID then table.remove(S.owned, i) end
  end
  S.status = "Cancelled " .. (c.link or c.name) .. ": it comes back by mail"
  timeout("cancelTok", function() endCancel(S.status) end, 1)
  live()
end

-- our search was dropped: say so, or "checking prices..." would stay up
function ev.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
  if S.waiting then S.waiting, S.status = nil, "busy"; live() end
end

ev.BAG_UPDATE_DELAYED = live

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...) ev[event](...) end)
for name in pairs(ev) do frame:RegisterEvent(name) end

QF.onLog(live) -- a post, sale or cancel changes which lots wait in the bags
QF.onAH(function(open)
  if not open then
    if S.pending then endPost(nil) end
    if S.cancel then endCancel(nil) end
    S.waiting, S.status = nil, nil
  end
  live()
end)
ui.onTick[#ui.onTick + 1] = function() if page and page:IsVisible() then postState() end end -- gold, AH throttle

-- A Holding row's right-click, or an Ideas card's "Open in Sell" (pick): that item goes on top of "In your bags";
-- pick also selects it, with no search (one click is one request: clicking its row checks the prices).
function QF.showSell(name, pick)
  S.extra = name
  if not page then return end
  if page:IsVisible() then refresh() else ui.showTab("sell") end -- its OnShow refreshes
  if pick and bags[1] and bags[1].name == name then choose(bags[1], true) end
end

-- Build ----------------------------------------------------------------------------------------------------
-- A restricted-call button (rule 1): no global name, left clicks only; the caller sets OnClick and PostClick once.
local function actionButton(parent)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:RegisterForClicks("LeftButtonUp")
  b:SetMotionScriptsWhileDisabled(true) -- tooltipText ("Open the auction house") on a disabled button
  return b
end

local function card(i, title)
  local c = ui.inset(page)
  c:SetPoint("TOPLEFT", 10 + (i - 1) * 182, -244)
  c:SetSize(176, 40)
  ui.label(c, title, "GameFontNormalSmall"):SetPoint("TOPLEFT", 8, -6)
  cards[i] = ui.line(c, "GameFontHighlight", 160)
  cards[i]:SetPoint("TOPLEFT", 8, -21)
end

function ui.buildSell(pg)
  page = pg
  ui.label(pg, "In your bags"):SetPoint("TOPLEFT", 14, -56)
  bagNote = ui.label(pg, "", "GameFontDisableSmall")
  bagNote:SetPoint("TOPRIGHT", -14, -58)
  bagList = ui.makeTable(pg, { cols = { {}, { "", ui.MONEY + 40 } }, rows = 3, h = 22, icon = 18, items = function() return bags end,
    fill = function(r, b)
      ui.setItem(r, b.name, b.quality, b.icon)
      r.cells[2]:SetText(not b.lot and "" or b.lot.farmed and (GREY .. "farmed|r") or (GREY .. "bought|r " .. ui.money(b.lot.cost)))
      if b == S.sel then r:LockHighlight() else r:UnlockHighlight() end
    end,
    click = function(b) choose(b) end, tip = function(b) GameTooltip:SetHyperlink(b.link); return true end,
    empty = "No unposted lots in your bags" })
  bagList:SetPoint("TOPLEFT", 10, -72)
  bagList:SetPoint("TOPRIGHT", -10, -72)

  head.icon = pg:CreateTexture(nil, "ARTWORK")
  head.icon:SetSize(32, 32)
  head.icon:SetPoint("TOPLEFT", 14, -150)
  head.border = pg:CreateTexture(nil, "OVERLAY")
  head.border:SetTexture("Interface\\Common\\WhiteIconFrame")
  head.border:SetAllPoints(head.icon)
  head.name = ui.line(pg, "GameFontHighlight", 490)
  head.name:SetPoint("TOPLEFT", 54, -152)
  info = ui.line(pg, "GameFontHighlightSmall", 490)
  info:SetPoint("TOPLEFT", 54, -170)

  buyLabel = ui.label(pg, "", "GameFontNormalSmall")
  buyLabel:SetPoint("TOPLEFT", 14, -190)
  local copperOK = C_AuctionHouse.SupportsCopperValues()
  local x = 20
  for i, c in ipairs({ { 64, "|cffffd100g|r", 7 }, { 30, "|cffc7c7cfs|r", 2 }, { 30, "|cffeda55fc|r", 2 } }) do
    local b = CreateFrame("EditBox", nil, pg, "InputBoxTemplate")
    b:SetAutoFocus(false)
    b:SetNumeric(true)
    b:SetMaxLetters(c[3])
    b:SetSize(c[1], 20)
    b:SetPoint("TOPLEFT", x, -204)
    b:SetJustifyH("RIGHT")
    b:SetScript("OnTextChanged", function(_, user)
      if user then S.edited = true end
      if page:IsVisible() then form() end
    end)
    b:SetScript("OnTabPressed", function() -- Tab / Shift-Tab between the shown boxes
      local n = copperOK and 3 or 2
      boxes[(i + (IsShiftKeyDown() and n - 2 or 0)) % n + 1]:SetFocus()
    end)
    b:SetScript("OnEnterPressed", b.ClearFocus)
    b:SetScript("OnEscapePressed", b.ClearFocus)
    local coin = ui.label(pg, c[2], "GameFontHighlightSmall")
    coin:SetPoint("LEFT", b, "RIGHT", 3, 0)
    if i == 3 and not copperOK then b:Hide(); coin:Hide() end -- copper only where the AH takes it
    boxes[i], x = b, x + c[1] + 18
  end
  durLabel = ui.label(pg, "", "GameFontNormalSmall")
  durLabel:SetPoint("TOPLEFT", 290, -190)
  for i, d in ipairs(DURS) do
    durBtns[i] = ui.button(pg, d, 84, function()
      S.dur = i
      form()
    end)
    durBtns[i]:SetPoint("TOPLEFT", 290 + (i - 1) * 88, -202)
  end
  below = ui.label(pg, "", "GameFontHighlightSmall")
  below:SetPoint("TOPLEFT", 14, -230)
  card(1, "Deposit (lost if unsold)")
  card(2, "You receive if sold")
  card(3, "Profit on this lot")

  post = actionButton(pg)
  post:SetHeight(28)
  post:SetPoint("TOPLEFT", 10, -290)
  post:SetPoint("TOPRIGHT", -10, -290)
  post:SetNormalFontObject("GameFontNormalLarge")
  post:SetHighlightFontObject("GameFontHighlightLarge")
  post:SetDisabledFontObject("GameFontDisableLarge")
  post:GetFontString():SetWidth(510) -- long item names end in "..."
  post:GetFontString():SetWordWrap(false)
  post:SetScript("OnClick", function() local p = QF.sell.ready; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.PostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end)
  post:SetScript("PostClick", function(self)
    local x, warn, err = S.ready, S.warnAt == GetTime(), S.errAt == GetTime()
    S.warnAt, S.errAt = nil, nil
    -- OnClick's own reads: false means it made no call (the item moved), so nothing to book
    if not (x and x.loc:IsValid() and C_Item.GetItemGUID(x.loc) == x.guid) then return end
    if err then -- refused during the call itself
      S.status = "the post failed: see Blizzard's message"
      return refresh()
    end
    QF.pendingPost = { link = x.link, key = x.key, name = x.name, amt = x.buyout, dep = x.dep, dur = x.dur, qty = x.qty }
    x.entry, S.pending, S.ready = QF.pendingPost, x, nil
    self:Disable()
    if warn then
      warned(x) -- Blizzard asked during the call itself
    else
      S.status = "posting"
      timeout("postTok", function() endPost("no answer from the server: check Your auctions") end)
    end
    refresh()
  end)
  statusText = ui.line(pg, "GameFontHighlightSmall", 400)
  statusText:SetPoint("TOPLEFT", 14, -328)
  confirm = actionButton(pg)
  confirm:SetSize(120, 20)
  confirm:SetPoint("TOPRIGHT", -10, -323)
  confirm:SetText("Confirm post")
  confirm:SetScript("OnClick", function() local p = QF.sell.warn; if p and p.loc:IsValid() and C_Item.GetItemGUID(p.loc) == p.guid then C_AuctionHouse.ConfirmPostItem(p.loc, p.dur, p.qty, nil, p.buyout) end end)
  confirm:SetScript("PostClick", function()
    if not S.warn then return end
    S.warn, S.status = nil, "posting"
    timeout("postTok", function() endPost("no answer from the server: check Your auctions") end)
    refresh()
  end)
  confirm:Hide()

  ownedTitle = ui.label(pg, "")
  ownedTitle:SetPoint("TOPLEFT", 14, -355)
  refreshBtn = ui.button(pg, "Refresh", 70, function()
    if not QF.ahOpen then
      S.status = "closed"
    elseif not C_AuctionHouse.IsThrottledMessageSystemReady() then
      S.status = "busy"
    else
      C_AuctionHouse.QueryOwnedAuctions(OWN_SORT)
      S.status = nil
    end
    refresh()
  end, 20)
  refreshBtn:SetPoint("TOPRIGHT", -10, -350)
  checkBtn = ui.button(pg, "Check next", 130, function()
    if checkBtn.next then search(checkBtn.next.itemKey) end
    refresh()
  end, 20)
  checkBtn:SetPoint("RIGHT", refreshBtn, "LEFT", -4, 0)
  checkBtn.n = 0
  refreshBtn:SetMotionScriptsWhileDisabled(true) -- their tooltipText ("Open the auction house") while disabled
  checkBtn:SetMotionScriptsWhileDisabled(true)
  ownedList = ui.makeTable(pg, { cols = { {}, { "", 110 } }, rows = 4, h = 30, icon = 18, two = true, fill = fillOwned,
    items = function() return S.owned or {} end, empty = "",
    tip = function(a) if a.itemLink then GameTooltip:SetHyperlink(a.itemLink) else GameTooltip:SetText(nameOf(a)) end return true end })
  ownedList:SetPoint("TOPLEFT", 10, -374)
  ownedList:SetPoint("TOPRIGHT", -10, -374)
  for _, r in ipairs(ownedList.rows) do
    local b = actionButton(r)
    b:SetSize(110, 18)
    b:SetPoint("RIGHT", r, "TOPRIGHT", -4, -22)
    b:SetScript("OnClick", function(self) local id = self.auctionID; if id then C_AuctionHouse.CancelAuction(id) end end)
    b:SetScript("PostClick", function(self)
      if not self.auctionID then return end
      S.cancel = { auctionID = self.auctionID, cost = self.cost, name = self.name, link = self.link }
      self:Disable()
      S.status = "cancelling"
      timeout("cancelTok", function() endCancel("no answer to the cancel: Refresh to check") end)
      refresh()
    end)
    r.cancel = b
  end
  pg:SetScript("OnShow", refresh)
end
