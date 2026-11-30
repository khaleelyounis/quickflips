# QuickFlips UI pass 1: look like the approved design

The user approved a classic-WoW design on 2026-11-24 (design canvas "QuickFlips UI"). The in-game UI built in phases 2-3 works but is plain text lists, and the user called it "horrid". This pass rebuilds the **look and layout** of the AH panel, the ledger and the search editor to match that design. Behaviour, data and rules stay as they are.

Read first: `docs/GLUE_SPEC.md` ("Non-negotiable rules" 1-7: they all still apply), `docs/LEDGER_SPEC.md`, and the current `QuickFlips/UI.lua`, `QuickFlips/LedgerUI.lua`, `QuickFlips/Sniper.lua`, `QuickFlips/Mail.lua`.

The design files are HTML mockups (CSS, sample data) exported from the design canvas into a temporary scratch folder, not kept in the repo:
- `Main.dc.html`: the Snipe view docked beside the AH;
- `Ledger.dc.html`: the Ledger view;
- `SearchEditor.dc.html`: the saved-search editor.

Translate the mockups into Blizzard widgets. The mockup fonts map to the game's fonts: Marcellus headings become `GameFontNormal`/`GameFontNormalSmall` (gold Friz Quadrata), and Arimo body text becomes `GameFontHighlight`/`GameFontHighlightSmall`/`GameFontDisableSmall`. Use the game's own frame, button and inset templates and coin strings (`GetMoneyString(c, true)`). Do not imitate the CSS gradients pixel by pixel. Aim for "native Blizzard frame laid out like the mockup".

Do NOT build features the mockups show that don't exist yet. The Market, Sell and Ideas tabs, the TRAP badge, the Category dropdown, "Usable only", "Min sell-through", the price-cap radio, "Recipe not known", "Pet or mount not collected" and "Hide TRAP" are all later phases. If a control isn't backed by existing data, leave it out.

> **Superseded in part by v2 phase 2b** (docs/V2_PHASE2B_SPEC.md): the panel is 760 x 620 with a Size setting and docks or floats; Snipe uses search chips, a one-row funnel, 38 px rows with % of fair chips and a detail strip; the search editor and the Ledger are rebuilt; Options sits behind the gear; there are no right-clicks. The sections below describe the phase 2-3 layout that phase 2b replaced, kept for the history of the rules they set.
>
> **And by v2 phase 3** (docs/V2_PHASE3_SPEC.md): the Sell tab is rebuilt on the 2b shell. *In your bags* lists every sellable item in bag order, each row priced (Suggested, Quick, Fair, Your usual), ranked among similar listings and posted with its own Post button; the selected row's detail has the Sell ruler, the reasoning and Similar listed now; Hide details shows about 11 rows. *Your auctions* is a second view of the same tab with status chips and Cancel buttons that show their cost. The layout preview (`tests/layout_preview.lua`) renders both views from `tests/fixtures/sell_sample.lua`.
>
> **And by the Sell focus build** (docs/V2_SELL_FOCUS_SPEC.md): *In your bags* shows one item at a time: a queue of tiles with their prices, the item in view with the listings near it that have your suffix (this item, and similar items within 10 levels with the +-3 line; other suffixes are not shown) or its History, and a price strip with four choices, one sentence and one Post that moves on to the next item after each post and waits 1 s. The ruler, the per-row Post buttons and Hide details are gone; *Your auctions* gains a row. The layout preview renders its states from `tests/fixtures/sell_nearby.lua` (the user's real scan), Your auctions still from `tests/fixtures/sell_sample.lua`.

## One panel with tabs
- **Keep the panel.** It stays a single frame (`BasicFrameTemplateWithInset`, no global name, about 560 x 520, clamped) docked `TOPLEFT` to `AuctionHouseFrame`'s `TOPRIGHT`, exactly as today. The toggle button above the AH stays.
- **Tabs.** Two tabs sit under the panel's bottom edge: **Snipe** and **Ledger**.
  - They are our own buttons, or `PanelTabButtonTemplate` on OUR frame. Verify in the forever-branch SharedXML that its scripts only touch the tab and its parent. If unsure, use plain buttons.
  - The selected tab is raised (or LockHighlight'd) and the other is dimmed.
  - Never add tabs to Blizzard's `AuctionHouseFrame`.
- **The separate ledger window goes away.** The Ledger is a tab of this panel.
- **`/qf ledger`** (`QF.toggleLedger`) opens the panel on the Ledger tab. If the AH is closed, the panel floats instead of docking:
  - it is centered, movable (drag by the title) and clamped;
  - the Snipe tab is disabled with the tooltip "Open the auction house";
  - opening the AH re-docks it and enables Snipe.
  - Closing the AH still hides the panel only if it is docked. The floating ledger stays open until its X is clicked.
  - `/qf` (no argument) keeps toggling the panel at the AH.
- **Header row (both tabs):** `Faction AH · 5% cut` on the left; the scan countdown and the Scan button on the right (unchanged behaviour). The title text is "QuickFlips".

## Shared pieces
- **Inset boxes.** Lists and stat cards sit in `InsetFrameTemplate` (or the template's inset look). Verify the name exists on forever.
- **Tables.** A header row of column labels (`GameFontNormalSmall`, gold) on a darker strip, then rows.
  - Rows alternate a faint stripe (`SetColorTexture(1,1,1,0.035)` on odd rows).
  - A hovered row gets the highlight texture; the selected row stays highlighted.
  - Money columns are right-aligned `GetMoneyString(c, true)`. Signed money puts the sign before the coins, coloured green `|cff1eff00` for 0 or more and red `|cffff4a3a` below 0.
  - Mouse wheel scrolls the rows.
  - Keep using a fixed row pool (the existing `makeList` idea), extended with columns.
- **Item cell.** An 18-22 px item icon with a quality-coloured border, then the name in its quality colour, then a small grey meta line under the name where the column says so.
  - The icon is `C_Item.GetItemIconByID(itemID)`; the border is `Interface\Common\WhiteIconFrame` tinted by `ITEM_QUALITY_COLORS[q]`. Verify both on forever. If the border texture doesn't exist, tint a plain square edge instead.
  - The quality comes from the deal's `quality`, or for ledger rows from the link (`C_Item.GetItemQualityByID(link)` or the link's colour). With no link, use white.
- **Badges** in the meta line: **NEW** in gold, **VENDOR** in green and **UNCOLLECTED** in purple, as short coloured tags, matching the mockup colours.
- **Tooltips.** Hovering a deal row shows the item, via `GameTooltip:SetItemKey(itemID, itemLevel, itemSuffix)` if it exists on forever, else `SetItemByID`. Hovering a ledger row with a known link uses `GameTooltip:SetHyperlink(link)`. `OnLeave` hides the tooltip. QuickFlips' own tooltip block then adds itself as it does today.

## Snipe tab (mockup `Main.dc.html`)
- **Left column, about 150 px: "Saved searches".**
  - An inset list. Each row shows the search name, plus a grey meta line:
    - "off" when the search is not in rotation;
    - otherwise the deal count when it is the current search, else nothing.
  - Clicking a row selects it.
  - Under the list are two buttons, **New** and **Edit** (Edit is disabled with nothing selected).
- **Right column: "Deals in "<current search>"".** A table with the columns **Item | Price | Market | Profit | ROI**.
  - Item cell: icon, name in quality colour, and a meta line `ilvl N` (from `row.itemKey.itemLevel`) followed by the badges.
  - Market: the money plus a small grey source letter (E/M/S).
  - Profit: the larger of `deal.profit` and `deal.vendorProfit`, signed and coloured.
  - ROI: as today, with none shown for vendor flips.
  - Clicking a row calls `QF.openDeal(d)` (unchanged).
  - When there are no deals, a grey centred line reads "No deals yet: press your Next key or click Next search".
- **Footer.**
  - A left status line, e.g. `Search 2 of 5: Test greens · 3 deals` or the existing status words (`searching...`, `busy, press again`, ...).
  - On the right, **Next search**. Its label names the bound key when there is one: `Next search (F5)`. With no key, the hint "Set a key in Key Bindings > QuickFlips" stays as small grey text.
  - Below, a **full-width Buy button**: "Buy <item> for <price>", "Buying...", or "Buy". The Buy rules (OnClick holds only `PlaceBid`, bookkeeping in PostClick, enabled only for a fresh target with enough gold) are untouchable. Only its size and position change.

## Ledger tab (mockup `Ledger.dc.html`)
- **Range buttons:** **7 days | 30 days | All time** (the selected one locked or highlighted). On the right, grey "Last mail read N min ago", from `db.mailReadAt`, which `readInbox` in Mail.lua sets to `QF.now()` on every pass. If there is none, show "Mail not read yet".
- **Four stat cards**, each a small inset with a gold label and a white value, for the selected range:
  - **Realized profit** (signed, coloured);
  - **Win rate**;
  - **Median ROI**;
  - **Median hold** (`-` when nil).
- **A line under the cards:** `Gold tied up: <money> in N open lots`, and on the right `S stale` in red when S > 0 (grey "0 stale" otherwise).
- **View toggle** above the table: **Flips | Holding | Items** (small buttons, the selected one locked).
  - **Flips**, newest first, filtered to the selected range (non-farmed and farmed; farmed rows have a grey name suffix "farmed"). Columns are **Item | Bought | Sold | Profit | ROI | Held | Posts**:
    - Bought is the cost, or `-` for farmed;
    - Sold is the net from the mail;
    - Profit is signed and coloured.
  - **Holding**, oldest first. Columns are **Item | Cost | Held | Posts | Status**:
    - Cost is cost + sunk;
    - Status is "listed" or "in bags", with an orange **STALE** tag when stale.
  - **Items**, best first. Columns are **Item | Flips | Profit | Won**.
- **Footer.** On the left, "Best: <name> +X over N flips" and "Worst: ..." from the ranked items list. The Worst line is hidden when there are fewer than 2 items. On the right, the **Export CSV** button opens the existing copy box (unchanged behaviour).
- **Names to links.** `QF.ledger()` also returns `links`: name to the newest log link for that name. The ledger rows use it for icon, colour and tooltip. Add it in Mail.lua next to `QF.ledger`.

## Search editor (mockup `SearchEditor.dc.html`)
- **A dialog over the panel** (`HIGH`/`DIALOG` strata, `BasicFrameTemplateWithInset`), titled "Edit saved search", or "New saved search" for a new one.
- **Sections:**
  - **Name** (full width).
  - An inset **"Auction House filters"** with the grey note "sent with the search":
    - Search text;
    - Required level min-max;
    - quality checkboxes Uncommon/Rare/Epic, with labels in their quality colours;
    - class checkboxes Armor/Weapon/Recipe/Misc;
    - Uncollected only.
  - An inset **"QuickFlips filters"** with the grey note "checked on each result":
    - Max % market;
    - Min profit (g);
    - Item level min-max;
    - Suffixes (comma list, with the existing hint);
    - Flag vendor flips.
  - A last row of checkboxes: **Play sound on a NEW deal** (`sound`) and **Include in the Next rotation** (`rotate`).
- **Footer:** **Delete** on the left (only when editing; it opens the existing small confirm box), and **Cancel** and **Save** on the right. The panel's own Delete button goes away.
- **Unchanged:** Tab / Shift-Tab order through the inputs (top to bottom, left to right), validation, error text and save logic.

## Rules for this pass
- GLUE_SPEC rules 1-7 apply. Most of all:
  - the Buy button's OnClick stays exactly `function() local t = QF.snipe.target; if t then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end`, with bookkeeping in PostClick;
  - no Blizzard frame is touched beyond anchoring to `AuctionHouseFrame`;
  - no new globals.
- Frames are created once and reused. A refresh only sets text, textures and visibility; it never creates frames per refresh.
- Every texture or template name you use must exist on forever. Verify each one against the forever branch of https://github.com/Gethe/wow-ui-source (Interface/AddOns/Blizzard_SharedXML, Blizzard_UIPanelTemplates, art paths used by Blizzard's own Lua). Report what you verified and what you couldn't.
- Keep it readable: small local builder functions (`cell`, `table`, `badge`, `card`), no frameworks.

## Tests
- Update `tests/glue_sniper_ui_test.lua`, `tests/glue_ledger_ui_test.lua` and `tests/glue_integration_test.lua` to the new layout. Keep every rule assertion:
  - the Buy OnClick makes exactly one call, `PlaceBid`;
  - no global writes;
  - no Blizzard frame touched;
  - editor gold to copper;
  - Tab order;
  - delete confirmation.
- Add assertions for:
  - tab switching;
  - `/qf ledger` floating when the AH is closed and docking when it opens;
  - the Snipe tab disabled while floating;
  - the deals table cells (name colour, badges, signed profit);
  - the ledger range filter (7 days hides an older flip);
  - the stat cards;
  - the Holding STALE tag;
  - the Items ranking and Best/Worst;
  - `links` used for colour;
  - "Last mail read";
  - the editor's Delete moved into the dialog;
  - no frames created during a refresh (count CreateFrame calls across two refreshes).
- All six suites must be green, and `luac -p` must pass on every file. Mutation-check the range filter, signed colour, tab gating and the Buy rule.
