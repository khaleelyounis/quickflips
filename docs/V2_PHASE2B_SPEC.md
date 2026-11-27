# QuickFlips v2 phase 2b: the new look (build spec)

Status: approved 2026-11-27 ("go", after phase 2a). This spec is self-contained: build from it, `docs/V2_PHASE1_SPEC.md` and `docs/V2_PHASE2A_SPEC.md` (what those phases built, not rebuilt here) and the repo. "Design §x" names a section of the approved v2 product design; "the mockups" are its approved boards (Snipe, Snipe states, Search editor, Ledger, Style kit). Everything this phase needs from them is restated below: where this spec and a mockup differ, this spec wins and section 21 says why.

**Phase 2b = the shell, Snipe, the editor and the Ledger in the v2 look.** It is a delta on today's `UI.lua` and `LedgerUI.lua`, with small, listed touches to `Core.lua`, `Ledger.lua`, `Data.lua`, `Sniper.lua`, `SellUI.lua`, `MarketUI.lua`, `IdeasUI.lua` and `Ideas.lua`:
- a 760 x 620 panel (was 560 x 520) with a Size setting (100 / 115 / 130%, only sizes that fit the screen height), docked beside the Auction House or floating where you dragged it;
- a title bar with Options and Dock/Float, a header strip with the last scan and Scan, and five bottom tabs;
- Snipe v2: search chips, a read-back line, the funnel, the more-pages line, 38 px rows with verdict chips and badges, a detail strip with a price ruler, and a footer with Next and Buy;
- the saved-search editor v2, the Options panel and the Ledger v2;
- plain words in tooltips, chat lines and alerts; no letter codes; no hidden right-clicks.

The Ideas, Market and Sell tabs are re-hosted unchanged (section 11) until phases 3-5 rebuild them.

Target: World of Warcraft: Forever, client 1.60.1, retail 12.1.5 UI/API, TOC 16001, Lua 5.1. The game loads `QuickFlips/` live through a junction, so every save is live in the game. Keep the tree loadable at all times: build and test in a copy, then copy whole files over. Do not commit.

User facts that size this phase: UI scale 0.64 on a 1080p screen (UIParent about 2133 x 1200 units), so the 760 x 620 layout docks beside the 800 x 538 Auction House and Size 100, 115 and 130% all fit (decision D1 settled). Browse pages hold 500 rows. The user's Next key is F6; this spec writes it as **F6** wherever the key name is shown (the code reads it with `GetBindingKey("QUICKFLIPS_NEXT")`).

---

## 1. Hard rules (GLUE_SPEC "Non-negotiable rules"; unchanged)

1. **P13 restricted buttons.** The four restricted `OnClick` lines stay byte-identical, and each is set exactly once:
   - Buy (UI.lua): `buy:SetScript("OnClick", function() local t = QF.snipe.target; if t then C_AuctionHouse.PlaceBid(t.auctionID, t.buyout) end end)`
   - Post, Confirm post and Cancel (SellUI.lua lines 479, 506 and 546 today): not edited at all.
   - Moving a button in the layout is fine (section 14); its `OnClick` line is not. No `PreClick`, `HookScript` or `OnMouseDown` on any of them. Each stays a `UIPanelButtonTemplate` button with no global name and `RegisterForClicks("LeftButtonUp")`.
2. **One press, one request.** One click or key press sends at most one server request or one AH action (section 16). Nothing is sent from events, timers, `OnUpdate` or `OnShow`. `ReplicateItems` at most once per 900 s. Phase 2b adds one new sender only: a search chip click (1 `SendBrowseQuery`, the same call Next already makes).
3. **No hooks, no globals, frames once.** No hooks on `C_AuctionHouse` or `AuctionHouseFrame`; anchoring to `AuctionHouseFrame` is the only contact (no method call on it, not even a read: section 6.3 measures our own panel instead). No Blizzard frame is modified. No new globals (only `QuickFlipsDB`, `SLASH_QUICKFLIPS1`, `SlashCmdList.QUICKFLIPS`, `QuickFlips_Next`, `BINDING_HEADER_QUICKFLIPS`, `BINDING_NAME_QUICKFLIPS_NEXT`). Every frame, font string and texture is created once when its page is built; a refresh only sets text, colours, sizes, points and visibility.
4. **Forever names only.** Every template, font object, atlas, texture path and API used is on the forever branch of Gethe/wow-ui-source. The ones new in this phase were checked there (section 20). WoW's fonts may not draw ★ ☆ ● ○ ▼ ▲ ✓ ⚠: each is a verified atlas, texture or colour square (section 4.3), and on-screen text is limited to ASCII plus `·` and `×` (section 4.5).
5. **No outside code.** No Auctionator code, API or libraries; no libraries at all.
6. **Repo hygiene.** No authoring-tool attributions, no scratch or temp paths, no player names in any repo file. Do not commit.

---

## 2. Requirements (ledger "v2 phase 2b")

| # | Requirement | Where |
|---|---|---|
| 166 | This spec: a delta on phases 1 and 2a, self-contained, every item cited, each mockup px mapped to a verified font object / size and atlas or texture. | this file; 4, 20 |
| 167 | Shell: 760 x 620 from `BasicFrameTemplateWithInset`; Size 100/115/130% via `SetScale`, offered only when it fits the screen height (greyed with the reason otherwise); docked TOPLEFT to `AuctionHouseFrame` TOPRIGHT + 4 when it fits the width, else floating at the saved position with a one-time note; dock/float toggle; title bar 32 px; header strip 36 px with the amber stale line past 3 h and Scan as a quiet button with its cooldown; Options with Size, Dock, Default duration, Similar items, Sounds, Chat lines, Spending caps. | 6, 9 |
| 168 | Five bottom tabs in the order Snipe, Explore, Price check, Sell, Ledger; until phases 3-5, Market, Sell and Ideas content is re-hosted unchanged and no tab name promises what its content doesn't do. | 6.6, 11 |
| 169 | Snipe v2 layout: chips (rotation dot, deal pill, current gold border, + New search, Edit), read-back line, funnel, more-pages line with Load more (the Explore link hidden until Explore exists), table (Item / Price / Fair value / % of fair / Profit) with 38 px rows, star slot, verdict chips, badges (NEW, Uncollected, Risky, Vendor flip, You hold N), detail strip (ruler, fair value + evidence, verdict), footer (status over Next [key], name over Buy with exact money). Buy's OnClick byte-identical and set once. | 7, 14 |
| 170 | Editor v2: plain-language sections, chips that never offer impossible type x slot pairs, suffix picker readable at 100%, Similar items per search, nothing clipped. | 8 |
| 171 | Ledger v2: Sold flips / Unsold / Totals by item with counts and captions, date range only on the history views (Unsold says "right now"), cards, Unsold profit at today's fair value and Stale chips, accordion rows kept. | 10 |
| 172 | Tooltips, chat lines and alerts in plain words; no letter codes anywhere on screen. | 12 |
| 173 | Readability: text never below 12 px, names and money 14, key numbers 20, main button 16 on 44; one primary action per screen; every number and header has a tooltip; one verdict scale; glyphs drawn with verified art. | 4, 5, 7-10 |
| 174 | Tests and acceptance: layout preview of every new state with nothing clipped or overlapping at 100% (lint clean except the accepted lines), the editor's left column included; sizes that don't fit are not offered; dock/float/size persisted; the four restricted lines unchanged; one request per press; nothing sent from events, timers or OnShow; frames built once; all suites green; luac clean; key logic mutation-checked. | 17, 18 |
| 175 | In-game checklist `docs/V2_PHASE2B_TEST.md` with screenshots of each tab at Size 100%. | 19 |
| V26 | Fresh-eyes verification of phase 2b passes. | 18.5 |

"Readability" (173) applies to everything this phase builds (shell, Snipe, editor, Options, Ledger, tooltip block, chat lines). The re-hosted Ideas, Market and Sell pages keep their phase 2a look (168) until their own phases.

---

## 3. What changes, file by file

| File | Change |
|---|---|
| `Core.lua` | New pure functions: `C.money`, `C.moneyText` (4.4), `C.ruler` (7.9), `C.sizes` (6.3), `C.flow` (5.3), `C.searchSummary`, `C.readBack`, `C.editorSlots` (8). `C.fair` also returns `vm`, `vo`, `vs`, `lo`, `hi` (7.9). `C.verdict` also returns `lost` (7.9). `C.isTrap` reasons reworded (12.1). |
| `Ledger.lua` | `L.summary` adds `medianProfit`; `L.byItem(flips, baseOf)` groups by base item when `baseOf` is given; `L.daysHeld` (10.6). |
| `Data.lua` | New `opt` defaults (15); `QF.money` (4.4); `QF.ruleOf` reads `s.minEv`; `QF.ctx(simX)` and the similar-items layer read the per-search X (8.4); the tooltip block v2 (12.1); `SIM_X` deleted. |
| `Sniper.lua` | `QF.runSearch(s)` (chip click, Save and search); `st.lastDeals`, `st.filter`; `QF.ctx(s.sim)` per batch; new-deal chat line and "new deals" line wording (12.2). |
| `UI.lua` | Shell rebuilt (6), shared widgets (5), Snipe v2 (7), editor v2 (8), Options (9). `createBuy` moves Buy into the footer without touching its OnClick line (14). Deleted: the saved-search list, New/Edit, Show left-out and Load more buttons, the two-line funnel, the key hint line, the Delete confirm dialog (`createConfirm`, `dialog`), `small()`, makeTable's `t.right`. |
| `LedgerUI.lua` | Rebuilt as Ledger v2 (10). |
| `SellUI.lua` | Two non-restricted lines only (11.2): the bag note text, and the default duration read from `opt.sellDur`. |
| `MarketUI.lua` | Two strings (11.3): TRAP becomes Risky; the empty-state text names the new links. |
| `IdeasUI.lua`, `Ideas.lua` | The TRAP card's tag text and its sentence say Risky (11.4). |
| `tests/layout_preview.lua` | Viewport, Auction House size, font sizes, escape widths, inset lint, sample data, states (17). |
| tests | As section 18. |
| `docs/V2_PHASE2B_TEST.md` | New, the in-game checklist (19). |

`Mail.lua`, `Scan.lua`, `Bindings.xml` and the TOC are not edited.

---

## 4. Style

### 4.1 Colour tokens (design §9.2)
A token table `ui.C` in UI.lua holds the hex values below; `ui.rgb(hex)` turns one into `r, g, b` for `SetTextColor` / `SetColorTexture` (IdeasUI's local `rgb` moves there), and `"|cff" .. hex` colours inline text. Gradients in the mockups are drawn as the flat colour listed.

| Token | Hex (alpha) | Use |
|---|---|---|
| `gold` | `ffd100` | labels, headings, active tab, links, pips, deal edge, ★ |
| `white` | `ffffff` | prices, key values, selected text |
| `body` | `e6e0d6` | body text, fair value, quiet button text |
| `sec` | `c2bcb2` | meta lines, captions, reasons |
| `dim` | `8a8580` | disabled controls only; add-chip edge |
| `warn` | `e8b45a` | amber notes and their text; warn box fill `e8b45a` at 0.10, edge `8a6a2a` |
| `plus` / `minus` | `5fe08f` / `ff8a7a` | signed profit text, always with its sign |
| `line` / `line2` / `frame` | `3d3a36` / `4d4842` / `6b665f` | dividers, chip edges, funnel separators, off pips |
| `chip` | `2c2925` | chip, quiet and segmented-off fill |
| `head` | `2c2925` | table header strip |
| `stripe` / `hover` | `ffffff` at 0.035 / 0.08 | even rows / row hover |
| `sel` / `selEdge` | `5a8cff` at 0.22 / `96beff` at 0.55 | selected row fill / 1 px edge |
| `dealTint` / `dealEdge` | `ffd100` at 0.06 / `ffd100` | ★ row tint / 4 px left bar |
| quality | `ITEM_QUALITY_COLORS` | item names and icon borders, as today |

Verdict scale (design §9.3; buy side only: Snipe and Ledger use it; Sell never paints its own price with it):

| Band (`Core.band`) | Fill | Text | Glyph |
|---|---|---|---|
| Very low (<= 50%) | `76eecb` | `0b0b0b` | arrow down |
| Low (<= 80%) | `43c09f` | `0b0b0b` | arrow down |
| Fair (<= 110%) | `7e7a73` | `ffffff` | 8 px square |
| High (<= 150%) | `a14400` | `ffffff` | arrow up |
| Very high (> 150%) | `6f0e0f`, 1 px edge `b4473f` | `ffffff` | arrow up |
| No price | none, 1 px edge `8a8580` | `c2bcb2` | none |

Badges (20 tall, 18 when inside a meta line; padding 6; text 12 px): fill / edge / text = NEW `2a2200`/`6b5600`/`ffd100`; Uncollected `1e1030`/`5a3a80`/`d9a8ff`; Risky `2a0806`/`7a2018`/`ff8a7a`; Vendor flip `0f2207`/`2d5a1a`/`8fe36f`; Stale `2a1a00`/`6b4a00`/`ffb84a`; Yours (You hold N) `1e1b18`/`4d4842`/`e6e0d6`. NEW is the only all-caps text.

### 4.2 Type (design §9.4; heights checked on forever)
Every mockup px maps to one of four sizes. All are Friz Quadrata with a drop shadow, from `Blizzard_Fonts_Shared` (Mainline family). Text colours other than the object's own come from `SetTextColor` with the tokens above.

| px | Gold object | White object | Disabled object | Use |
|---|---|---|---|---|
| 20 | `GameFontNormalHuge` | `GameFontHighlightHuge` | `GameFontDisableHuge` | card values |
| 16 | `GameFontNormalLarge` | `GameFontHighlightLarge` | `GameFontDisableLarge` | panel title, primary buttons (Buy, Save, Scan now), section headings, funnel numbers |
| 14 | `GameFontNormalMed3` | `GameFontHighlightMedium` | `GameFontDisableMed3` | item names, money in tables, secondary and quiet buttons, tabs, inputs, chip names |
| 12 | `GameFontNormal` | `GameFontHighlight` | `GameFontDisable` | meta lines, captions, reasons, chips' small text, badges, headers, tooltip body, links |

- Mockup 13 px text (message cards, editor labels and chips, the read-back) maps to 12 px: the scale has no 13, and Friz Quadrata at 12 is about as wide as the mockups' Arimo at 13.
- Mockup bold has no Friz equivalent; emphasis is the colour the mockup gives.
- No `CreateFont`; `FontString:SetFont` only if open check 3 finds a height that differs (section 19).
- The panel title reuses the template's `TitleText`, set to `GameFontNormalLarge`.

### 4.3 Glyphs and art (design §9.1 table; every name verified, section 20)

| Mockup | In game |
|---|---|
| ★ deal / ☆ thin deal | atlas `auctionhouse-icon-favorite` / `auctionhouse-icon-favorite-off`: a 14 x 14 texture in a row's star slot; inline `\|A:auctionhouse-icon-favorite:12:12\|a` (as today) inside text |
| ▼ ▲ (verdict chips, the ruler's price marker) | atlas `auctionhouse-ui-sortarrow`, 10 x 10, tinted with `SetVertexColor`. Up = `SetTexCoord(0, 1, 0, 1)`, down = `SetTexCoord(0, 1, 1, 0)` (Blizzard's own two sort states). If the art points the other way in game, swap the two (one constant pair, `ARROW_UP` / `ARROW_DOWN`, open check 11) |
| ● (Fair chip, evidence pips, rotation dot) | an 8 x 8 `SetColorTexture` square |
| ○ (off pip, off rotation dot) | an 8 x 8 square drawn as a 1 px `frame` edge around a `0d0c0a` fill (two textures) |
| ✓ (chips that are on) | atlas `auctionhouse-icon-checkmark`, 10 x 10, before the chip text |
| ⚠ (amber notes) | `Interface\DialogFrame\UI-Dialog-Icon-AlertNew`, 12 x 12 |
| coins | atlases `coin-gold`, `coin-silver`, `coin-copper` as `CreateAtlasMarkup(atlas, 10, 10)`; the letters g s c in colour-blind mode (4.4) |
| logo | the addon's own `Interface\AddOns\QuickFlips\Media\Icon` (already shipped), 20 x 20 |
| close | the template's own `CloseButton` (`UIPanelCloseButtonDefaultAnchors`: atlas `RedButton-Exit`, 24 x 24 at TOPRIGHT 1, 0) |
| dock / float | a plain 24 x 24 Button with `SetNormalAtlas` / `SetPushedAtlas` / `SetDisabledAtlas` / `SetHighlightAtlas`: docked shows `RedButton-Expand`, `RedButton-Expand-Pressed`, `RedButton-Expand-Disabled` (click floats it); floating shows `RedButton-Condense`, `RedButton-Condense-Pressed`, `RedButton-Condense-disabled` (click docks it); highlight `RedButton-Highlight` (ADD) |
| gear (Options) | `UIPanelButtonTemplate` 24 x 24 with a centred 14 x 14 texture, atlas `questlog-icon-setting` |
| red buttons | `UIPanelButtonTemplate` (its own `UI-Panel-Button-Up` art) |
| quiet buttons | `UIPanelButtonTemplate` with its `Left`, `Middle` and `Right` textures `SetDesaturated(true)` and `SetVertexColor(0.55, 0.55, 0.55)` |
| chips, badges, insets' borders, the "dashed" add chips | `SetColorTexture` fills and 1 px edges (5.1); no dashed texture |
| icons and their quality border | the item texture plus `Interface\Common\WhiteIconFrame` tinted, as today |

### 4.4 Money (design §9.6)
`Core.money(c, mode)` (pure) returns `sign, parts`, where `parts` is a list of `{ n, unit }` and `unit` is `"g"`, `"s"` or `"c"`. `Core.moneyText(c, mode)` joins them as text (`"2g 69s 69c"`). Gold uses thousands commas (`1,502g`); silver and copper after a higher unit are two digits (`6g 05s`, `92s 08c`).

| mode | 100g and over | 1g to 100g | under 1g |
|---|---|---|---|
| `table` (Fair value, Paid, Sold for, cards, ruler ends) | `119g` | `6g 99s` | `92s 88c` (`5c` when there is no silver) |
| `price` (Price column, listed prices) | `119g` | `6g 99s`, plus `69c` when copper isn't 0 | `90s 00c` (`5c` when there is no silver) |
| `exact` (Buy, tooltip bought/sold, accordion details) | every unit from the first non-zero one: `2g 69s 69c`, `4g 00s 00c`, `92s 88c`, `5c`; 0 is `0c` |
| `signed` (Profit, Profit at fair, card profits) | `+119g 95s` | `+3g 69s` | `+94s`, `+86s 90c` (copper only when not 0) |

The sign is `+` for 0 or more and `-` (ASCII) below 0; signed text is coloured `plus` / `minus`.

`QF.money(c, mode)` (Data.lua) builds the on-screen string: each number followed by its coin, `CreateAtlasMarkup("coin-gold", 10, 10)` (silver, copper alike), units separated by one space. When `C_CVar.GetCVarBool("colorblindMode")` is true it writes the letters instead of the coins (as `GetMoneyString` does). `ui.money` / `ui.exact` / `ui.signed` become thin wrappers over `QF.money` (`table`, `exact`, `signed`), so the re-hosted pages keep working.

### 4.5 Copy (design §9.7)
- Sentence case; numbers with units ("4 similar plate legs", "35 min ago"); listing counts name their moment ("3 listings at your last scan").
- Every button's tooltip says what it sends ("Sends 1 search", "Sends nothing", "AH action: 1 purchase").
- Never on screen: E/M/S, STR, ROI, TRAP, Holding, Items (as a view), "market" as a noun for a value.
- **Characters.** On-screen text is ASCII plus `·` and `×` (both already shown in game). The mockups' typographic marks become: `›` and `→` to `>` ("Market >"), `←` to `<` ("< Snipe"), `–` and `−` to `-`, `…` to `...`, curly quotes to straight quotes, `±` to words ("within 3 levels"). ★ ☆ in text are the atlas escapes of 4.3.

---

## 5. Shared widgets (UI.lua, exported on `QF.ui`)

### 5.1 Builders
All are built once. The setter functions only change values.

| Builder | Makes |
|---|---|
| `ui.text(parent, px, token)` | a FontString with the 4.2 object for `px` and colour `token` |
| `ui.fill(f, hex, a)` / `ui.edge(f, hex, px)` | one fill texture (`BACKGROUND`) / four edge textures (`BORDER`) on `f`; each returns an object with `:set(hex, a)` and `:show(on)` |
| `ui.btn(parent, kind, w, h, label, onClick)` | `kind`: `primary` (red, 16 px), `secondary` (red, 14 px), `quiet` (desaturated, 14 px `body`), `link` (plain Button, 12 px gold, white on hover), `icon` (24 x 24). Buttons that change rank at refresh use `ui.setKind(b, kind)` (desaturate on/off, swap font objects) |
| `ui.seg(parent, labels, h, onPick)` | a segmented control: `secondary` for the chosen part, `quiet` for the others, 1 px apart; `:set(i)`, `:enable(i, on, why)` (a disabled part's tooltip says `why`) |
| `ui.chip(parent, h, px)` | a Button with `chip` fill, `line2` edge, an optional 10 px check (4.3) and text; `:set(text, on, color)`: on = gold edge plus check |
| `ui.badge(parent, kind)` | fill, edge and 12 px text per 4.1; `:set(text, tip)` sizes it to its text + 12 |
| `ui.pips(parent)` | three 8 x 8 squares, 2 apart; `:set(n)` (n = 0-3 on) |
| `ui.vchip(parent)` | the verdict chip: 64 x 22, band fill, glyph texture and 12 px text "39%"; `:set(pct, band)` or `:set(nil)` for the No price look; its tooltip "Very low: 39% of fair value" |
| `ui.keycap(parent)` | 1 px gold edge, 12 px gold key name, padding 5; hidden without a key |
| `ui.inset(parent)` | as today (`InsetFrameTemplate` plus a 0.35 black well) |
| `ui.tip(frame, fn)` | `OnEnter` / `OnLeave` showing `GameTooltip` with `fn()`'s title and lines; `SetMotionScriptsWhileDisabled(true)` on buttons, so a disabled control still explains itself |

### 5.2 makeTable knobs
The re-hosted pages call `makeTable` without the new keys and get exactly today's table; the new keys are:

| Key | Default (today) | v2 tables |
|---|---|---|
| `t.head` | 20 (3 without labels) | 26 |
| `t.headFont` | `GameFontNormalSmall` | `GameFontNormal` (12 gold) |
| `t.nameFont`, `t.metaFont`, `t.cellFont` | `GameFontHighlight`, `GameFontDisableSmall`, `GameFontHighlightSmall` | `GameFontHighlightMedium` (14), `GameFontHighlight` + `sec` (12), `GameFontHighlightMedium` (14) |
| `t.cols[k][3]` | none | the header cell's tooltip (each header label sits in a mouse-enabled frame) |
| `t.gap` | 4 | 0 (columns given at their full width; cells pad themselves) |
| `t.make(r)` | none | called once per pooled row after it is built, to add the row's own widgets |
| `t.lineH`, `t.lineFont` | 12, `GameFontDisableSmall` | 16, `GameFontHighlight` + `body` |
| `t.count(item)` | none (always `t.lines`) | the accordion lines this item uses (at most `t.lines`) |
| `t.hl` | `Interface\QuestFrame\UI-QuestTitleHighlight` | a `hover` colour texture |

`t.right` (row right-click) is deleted: no caller is left (13).

### 5.3 Flow layout
`C.flow(widths, maxW, gap)` (pure) returns, per item, `{ row, x }`, wrapping when the next item would pass `maxW`. Snipe's chips, the editor's Type, Slot and suffix-token chips use it; the widths come from `GetStringWidth()` at refresh.

---

## 6. The shell

### 6.1 Frame tree (UI units at Size 100%; y down from the panel top)

```
UIParent
├─ panel        Frame, BasicFrameTemplateWithInset, 760 x 620, movable, clamped (insets 0,0,0,-34: the 36 px tab bar sits 2 over the edge), SetScale(size)
│  ├─ TitleText (template)   "QuickFlips", GameFontNormalLarge, centred in the 0-24 strip
│  ├─ logo                   texture 20 x 20, TOPLEFT 8,-2
│  ├─ CloseButton (template) 24 x 24, TOPRIGHT 1,0
│  ├─ dockBtn                24 x 24, RIGHT at CloseButton LEFT -2
│  ├─ gearBtn                24 x 24, RIGHT at dockBtn LEFT -2
│  ├─ header                 TOPLEFT 12,-32, 736 x 36: houseText (LEFT), scanText (CENTER), scanBtn (RIGHT)
│  ├─ pages.snipe            SetAllPoints: body (7) and editor (8), one shown at a time; morePop (7.2)
│  ├─ pages.ideas / .market / .sell   TOPLEFT 0,-16, BOTTOMRIGHT 0,0 (re-hosted, 11)
│  ├─ pages.ledger           SetAllPoints (10)
│  ├─ options                TOPLEFT 0,-68, BOTTOMRIGHT 0,10, hidden (9)
│  └─ tabBar                 760 x 36, TOPLEFT at panel BOTTOMLEFT 0,2 (6.6)
└─ toggle       the "QuickFlips" button above the AH's top-right corner, unchanged
```

- Content runs y 68-610 on every tab; the panel's bottom edge is 620; the tab bar hangs 34 px under it (36 for the active tab, minus the 2 px overlap).
- The title bar is the 32 px band y 0-32: the template's own title strip (y 0-24) holds the logo, the title and the three 24 px buttons; y 24-32 is the template's inset edge. The header strip is y 32-68.

### 6.2 Size (design §3.2)
- `opt.size` is 1, 1.15 or 1.3 (default 1). `panel:SetScale(size)` scales everything alike (fonts, rows, tabs), so a layout that fits at 100% fits at every size. Our panel is not a protected frame, so `SetScale` is allowed at any time; it is called on create, on an Options click and after a dock change.
- **Offered sizes**: `C.sizes(room)` returns, for 1, 1.15 and 1.3, whether `654 * s <= room` (620 panel + 34 tab bar). `room` (in UIParent units):
  - docked: the panel's own top, `panel:GetTop() * panel:GetScale()` (equal to the AH's top);
  - floating: `UIParent:GetHeight()`.
- A size that doesn't fit is a disabled segment with the tooltip "Too tall for your screen at this UI scale." If the saved size no longer fits (the UI scale changed), the panel uses the largest size that fits and leaves `opt.size` as it is, so it comes back when it fits again.
- Worked numbers (tested): room 1096 offers all three (`654 x 1.3 = 850.2`); room 664 (UI scale 1.0 on 1080p, docked) offers 100% only (`654 x 1.15 = 752.1`).

### 6.3 Dock and float (design §3.2)
`place()` runs on AH show (after `panel:Show()`), after a Size change, on the dock toggle and on the Options checkbox. Never from a timer: today's `dock()` call in the 1 s `tick` is deleted.
1. **Dock** when `opt.dock` and the AH is open and `AuctionHouseFrame` exists:
   - `panel:ClearAllPoints(); panel:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4 / s, 0)`. The offset is divided by the scale, so the gap stays 4 UIParent units (open check 4).
   - Then **measure our own frame**: it fits when `panel:GetRight() * s <= UIParent:GetWidth()` (a nil right edge counts as fitting). No method is called on `AuctionHouseFrame`.
   - The clamp is off while it is anchored and measured (`SetClampedToScreen(false)`, then `true` again): a clamped frame is pulled back on screen, so a panel too wide to dock would measure as fitting and sit over the AH.
   - The integration audit's ban on the text `AuctionHouseFrame:` in addon files stays as it is.
2. **Float** otherwise:
   - with `opt.pos = { x, y }` (the top-left corner in UIParent units): `SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s, y / s)`;
   - without one: `SetPoint("CENTER")`.
   - When it floats only because docking didn't fit, one chat line per session: "QuickFlips Too wide to dock beside the Auction House at this size and UI scale: drag the panel anywhere."
3. **Drag**: `OnDragStart` moves only while floating. `OnDragStop` stops moving and saves `opt.pos = { x = panel:GetLeft() * s, y = panel:GetTop() * s }`.
4. **Toggle**: `dockBtn` flips `opt.dock` and calls `place()`. Tooltip docked: "Docked beside the Auction House. Click to float it where you drag it. Sends nothing." Floating: "Floating. Click to dock it beside the Auction House. Sends nothing."
5. **Away from the AH** (`/qf ledger`), as today: the panel floats (at `opt.pos` when saved), the Snipe tab is disabled with the tooltip "Open the Auction House", and the AH-only controls are disabled with that tooltip. It stays until its close button is clicked. When the AH closes, a docked panel hides (as today).

### 6.4 Title bar
- Logo 20 x 20 at x 8; "QuickFlips" (`GameFontNormalLarge`, gold) centred.
- Gear (Options), Dock/Float, Close at the right.
- Gear tooltip: "Options: size, docking, sounds, chat lines and spending caps. Sends nothing." A click opens Options (9), and clicking it again closes Options.

### 6.5 Header strip (y 32-68)
| Part | Content |
|---|---|
| left, x 12, 12 px `sec` | "Faction AH · 5% cut" ("Goblin AH · 15% cut"), from `QF.house()` / `QF.cut()` |
| centre, 12 px `sec` | from `db.snap[QF.house()]`: "Last scan 21:59 · 35 min ago · 87,605 listings", where the time is `date("%H:%M", snap.t)`, the age is "N min ago" under 1 h, "N h ago" under 48 h, else "N days ago", and the listings are `snap.n` with commas. Over 3 hours old, in `warn`: "Prices are from 5 h ago: Scan". With no snapshot: "No scan yet: Scan prices every item (about a minute)" |
| right, quiet `scanBtn` 164 x 28 | "Scan"; "Next scan in 11:42" (disabled) while cooling down; "Scanning..." (disabled) while one runs; disabled with "Open the Auction House" away from it. Tooltip: "Full scan of the Auction House. Sends 1 scan (once every 15 min)." The click is `QF.startScan()` (1 `ReplicateItems`; its 900 s guard unchanged) |

Tooltip of the centre text: "Fair values come from your last full scan. Scan again for fresher prices." The 1 s ticker (only while shown) refreshes the header, the Buy state and the status line, as today; it sends nothing.

### 6.6 Tab bar (design §3.1, §9.6; ledger 168)
**Decision: until a tab's own phase rebuilds it, it keeps the name of what it shows.** The bar is, left to right:

| Slot (design order) | 2b name | 2b content | Renamed by |
|---|---|---|---|
| 1 Snipe | **Snipe** | Snipe v2 (7) | - |
| 2 Explore | **Ideas** | today's Ideas cards, re-hosted | phase 5 ("Explore") |
| 3 Price check | **Market** | today's Market tab, re-hosted | phase 4 ("Price check") |
| 4 Sell | **Sell** | today's Sell tab, re-hosted | phase 3 rebuilds it, same name |
| 5 Ledger | **Ledger** | Ledger v2 (10) | - |

So the order is the design's from day one, and no tab promises a feature it doesn't have. The tab keys stay `snipe`, `ideas`, `market`, `sell`, `ledger`, so `QF.showMarket`, `QF.showSell` and `ui.showTab` keep working.

- **Tabs**: plain Buttons (not PanelTemplates), children of `panel.tabBar`, starting x 18, 2 apart. Each is `max(110, text + 36)` wide and 34 tall (the active one 36).
  - Edges: 2 px `frame` on the left, right and bottom (no top).
  - Inactive: fill `15120f`, text `GameFontHighlightMedium` in `body`. Active: fill `24201c`, text `GameFontNormalMed3` (gold).
- **Snipe's pill**: when the current search has deals, a gold pill (`ffd100` fill, 12 px `0b0b0b` text, padding 6) after "Snipe" shows the count. The tab's tooltip then explains it: "Plate: 4 deals in its results."
- **Disabled Snipe** (away from the AH): `dim` text, tooltip "Open the Auction House".
- A tab click shows its page and closes Options; it sends nothing.

---

## 7. Snipe v2 (design §4.1; ledger 169)

### 7.1 Layout (panel coordinates; x 12-748 unless stated)

| y | Region | Content |
|---|---|---|
| 72-108 | Chips | 7.2 |
| 112-130 | Summary | 7.3 |
| 134-162 | Funnel | 7.4 |
| 166-184 | More pages | 7.5 |
| 188-445 | Results table | header 26 + 6 rows of 38 (+3 border); scroll track at the right (7.6, 7.7) |
| 449-546 | Detail strip | inset, 97 tall (7.9) |
| 550-610 | Footer | 7.10 |

### 7.2 Search chips (y 72-108)
- **Pool**: 8 chips built once, 30 tall, at y 75, from x 12, gap 8.
  - A chip is: padding 10, rotation dot (8 x 8 square: gold when in the Next rotation, the off-dot look otherwise), 6, the name (14 px white), then, when the search had deals at its last run this session (`st.lastDeals[name] > 0`), 6 and a gold pill with that count. Padding 10.
  - The current search's chip (`st.current`, or before any search the first rotating search) has a gold edge and a gold fill at 0.08. The others have the `chip` fill and a `line2` edge.
- **Fixed right part**:
  - quiet `Edit "<name>"` (28 tall, TOPRIGHT -12, -76; it reads "Edit search" when the quoted label would pass 160 px), and before it, gap 8, an add chip "+ New search" (no fill, 1 px `dim` edge, 14 px `body`).
  - Chips fill the space left of "+ New search". When they don't all fit, the last slot that fits becomes the quiet chip "More (N)".
- **"More (N)"** opens `morePop`: an inset 260 wide under the chip, DIALOG strata, holding a `makeTable` of 8 rows of 26 (dot, name, deal pill), scrolled by the wheel. A row click runs that search and closes the popover; "More (N)" again closes it.
- **Tooltips**:
  - chip: "Plate · in Next rotation · 4 deals at its last run. Click to search it now. Sends 1 search." (or "not in Next rotation");
  - "+ New search": "Opens the editor for a new search. Sends nothing.";
  - Edit: "Opens the editor for Plate. Sends nothing."
- **Clicks**:
  - chip: `QF.runSearch(s)` (7.11);
  - "+ New search": the editor with a blank search;
  - Edit: the editor for the current search (before any search, the first rotating one; with no searches, a blank one).

### 7.3 Summary line (y 112-130)
12 px `sec`, one line, no wrap, from `C.searchSummary(s)`. The parts, joined by " · ":
1. **What**: "Plate armor, all 8 slots" / "Plate armor: Legs, Chest" / "Plate and Mail armor, 3 slots" / "Weapons" / "Recipes" / "Any item";
2. **Level**: "Req. 45-60" / "Req. 45+" (left out when both are 0);
3. **Quality**: "Uncommon+" for a run that reaches Epic, else "Uncommon, Rare";
4. **Suffixes**: "4 suffixes" / "of the Bear" (left out with none);
5. **Rule**: "Deal: at most 70% of fair, 1g+ profit", plus ", Thin counts" with `minEv` Thin, ", Solid only" with Solid.

The Plate sample reads "Plate armor, all 8 slots · Req. 45-60 · Uncommon+ · 4 suffixes · Deal: at most 70% of fair, 1g+ profit" (102 characters, about 673 px). Its tooltip is the editor's read-back sentence (8.6). Before any search it summarises the search the next press will run.

### 7.4 Funnel (y 134-162)
- **One row, left to right**: `found` > `match your filters` > `have a fair value` > `deals`, then "+N" and a 12 px ☆ escape and "thin" when thin deals exist.
  - Each stage: a number (16 px, `GameFontHighlightLarge`: white; the deals and thin numbers gold; a 0 in `warn`), 5 px, a label (12 px `sec`).
  - Separators: ">" in 16 px `frame`, 8 px each side.
- **Found** says its coverage, as phase 1 built it: "500+ found (cheapest first, page 1)" / "1,000+ found (cheapest first, page 2)" while pages remain; "1,183 found (all 3 pages)" / "N found (all pages)" when complete.
- **Filters**: the `match` and `deals` stages are Buttons (send nothing) that set `st.filter` to `"match"` (all listed rows, the default) or `"deals"` (the ★ and ☆ rows). The active one has a 2 px gold underline; with left-out rows shown, neither has.
- **Tooltips** (counts from `st.n`):
  - found: "The 500 cheapest rows so far, one per item, item level and suffix. The server has more: F6 gets page 2." / "Every row the server has for this search.";
  - match: "437 left out: 398 other suffixes, 33 with no suffix, 6 your own listings. Click to list all 63.";
  - priced: "4 have no price: too little data so far.";
  - deals: "55 priced listings are not deals: over your 70% limit, under 1g profit, or thin evidence. Click to list only the 4 deals.";
  - thin: "1 more passes your rule on thin evidence: hollow star, no sound or chat line."
- **It stops where results ran out** (design §10.2): at 0 found the stage reads "0 found" and the later three show their labels after a `dim` "-", with no tooltip, underline or click; any later 0 is the last stage shown (B ends at "0 match your filters", C at "0 have a fair value"). The "+N thin" part only follows a deals stage that is shown. State D's 0 is the deals stage itself, so its row is whole.
- Empty before a search's first page, as today.

### 7.5 More-pages line (y 166-184, 12 px)
- **Left** (today's `moreLine` logic, reworded):
  - while Snipe owns an incomplete browse: the ⚠ icon, then `warn` "More Plate listings on the server: press F6 for page 2", " · " and the link "Load more" (tooltip "Gets the next page of this search, the same as F6. Sends 1 search."; disabled while a page is on its way);
  - "Results were replaced by another search: F6 runs Plate again" / "The Auction House was closed: F6 runs Plate again" in `warn` with the icon;
  - complete: "All 3 pages loaded" / "All listings loaded" in `sec`.
- **Right**: the link "Show left-out (494)", or "Show matches (63)" while they are shown (sends nothing; tooltip "Lists the rows your filters left out, with the reason. Sends nothing."). Shown when there are left-out rows.
  - **Decision**: the design's right-hand link "Last scan: N more Plate deals in Explore >" is not built in 2b. Explore doesn't exist yet, and the place holds Show left-out, which the mockups had nowhere else to put. Phase 5 adds the Explore link and moves Show left-out.
- With no key bound, "press F6" reads "press Next".

### 7.6 Results table: columns (inset at y 188, 736 wide; rows 730 wide inside)

| Column | x in the row | Width | Header (12 px gold) | Header tooltip |
|---|---|---|---|---|
| icon | 0 | 40 | - | - |
| Item | 40 | 312 | Item | "Every listing your search found that passes its filters: deals first, then the rest from cheapest against fair value." |
| Price | 352 | 106 | Price | "The cheapest buyout of this item, item level and suffix." |
| Fair value | 458 | 104 | Fair value | "What this item usually sells for, from similar items listed at your last scan, this item's own recent prices, and sales QuickFlips has seen. One cheap listing can't set it." |
| % of fair | 562 | 70 | % of fair | "The price as a share of fair value. Under 50% is very low; 80-110% is about fair; over 150% is very high." |
| Profit | 632 | 88 | Profit | "What you'd keep if it sells at fair value, after the 5% AH cut and about one lost deposit." |
| scroll track | 720 | 10 | - | - |

- Header labels: Item left-aligned at x 40; Price, Fair value and Profit right-aligned 6 px inside their column; % of fair centred. Header strip fill `head`, 1 px `line2` under it.
- **Scroll track**: 10 px, fill `000000` at 0.35, 1 px `line` on its left. A `frame`-coloured thumb, `max(16, track x shown / total)` tall, placed by offset. The thumb is the scroll cue; the mouse wheel scrolls one row, as today.

### 7.7 Row anatomy (38 px; `makeTable` with `t.make`)
- **Background**: even rows `stripe`; ★ rows add `dealTint` and a 4 x 38 `dealEdge` bar at x 0. The selected row (`st.opened`) adds `sel` plus a 1 px `selEdge` edge. Hover is `t.hl`. Left-out rows are drawn at alpha 0.6.
- **Icon**: 30 x 30 at x 5, centred vertically, with the quality border (as today).
- **Star slot**: a 14 x 14 texture at x 40, line 1. It holds the ★ atlas (rank 1), the ☆ atlas (rank 2), or nothing.
  - Tooltip ★: "Passes this search's rule: at most 70% of fair value, at least 1g profit, Some evidence or better." (the search's own evidence words, as 8.6: "Thin evidence or better", "Solid evidence")
  - Tooltip ☆: "Passes your rule on thin evidence: listed with the deals, no sound or chat line."
- **Line 1** (top at +4, 14 px, the quality colour): the name at x 54, at most 296 px (21.17), then the badges 6 apart.
  - Badge order: NEW (tip "First seen this session"), Uncollected ("An appearance you haven't collected"), Risky ("Risky: " plus `Core.isTrap`'s reason), Vendor flip ("Priced under what a vendor pays").
  - When the name plus the badges would pass x 344, all of that row's badges move to the start of line 2 (18 tall) and the meta text follows them. A name longer than 296 px ends in "..."; the tooltip has the full name.
- **Line 2** (top at +21, 12 px `sec`, x 40-344): the meta text, then "You hold N" (Yours badge, 18 tall) when the ledger has open lots of this exact name (`QF.ledger().byName[d.name].open`).
  - You-hold tooltip, from the oldest open lot: "You bought one at 92s 88c and have it listed at 3g 99s." / "...and it is in your bags.", plus " (2 in all)" when N > 1, plus " Buy another only if you can sell both."
  - Meta = slot · "Req. N" (when known) · the reason below, plus " · ×3" when the row has 3 or more, plus " · page 2" on the newest page's rows (as phase 1). The reasons are short so the line fits; the full sentence is the detail strip's verdict (7.9).

| Row | Meta reason |
|---|---|
| ★ | "ilvl 55" |
| ★ vendor flip without a fair value | "Vendor pays 61s" |
| ☆ | "Thin evidence: ☆ only" (☆ = the 12 px escape) |
| over the limit | "Over your 70% limit" |
| under the profit minimum | "Profit under your 1g" |
| above fair | "Above fair value" |
| evidence below the search's minimum | "Some evidence: you ask Solid" |
| no price, no scan | "No price: no scan yet" |
| no price, prices vary | "No price: prices vary a lot" |
| no price, too little data | "No price: too few prices" |
| name loading | "Loading name..." (then "Legs · ilvl 54 · ..." from the facts) |
| left out | "Left out: other suffix" / "no suffix" / "your own listing" / "item level 62" / "stackable" / "no buyout" |

- **Price** (right edge x 452, 14 px white, `price` mode).
- **Fair value**: money (right edge x 522, 14 px `body`, `table` mode), then pips at x 528-556 (`f.ev`: Solid 3, Some 2, Thin 1). Pip tooltip: "Solid: lots of prices agree. Some: enough to act on. Thin: very few prices: a deal on Thin evidence gets a hollow star and no sound." No fair value: "-" in `sec`.
- **% of fair**: the verdict chip, centred at x 565-629. Rank 4 shows the No price chip (tooltip: the row's `QF.fairWhy`). Left-out rows show "-".
- **Profit** (right edge x 714, 14 px, `signed`): ranks 1-2 show `v.sort`, rank 3 `v.profit`; no price and left-out rows show "-".
- **Click** (left button only): `QF.openDeal(d)` (1 item search), as today. **Hover**: Blizzard's item tooltip plus the QuickFlips block for this row (`QF.snipe.tip`, as today).
- **Order**: Core.rowOrder (phase 1), unchanged.

### 7.8 State messages (design §4.1 States; mockup "Snipe states")
- **Placement**: the message is a card inside the table inset, under the header row, from today's `t.note`. The rows lay out under it and the ones that don't fit stay hidden.
  - The card has a 3 px `warn` bar on its left when a funnel stage is 0 (states A-D), 12 px `body` text that wraps, and its buttons at its right, centred vertically. A lone link (state D's thin link) sits 4 px under the text instead, which then takes the card's full width.
  - Height: the larger of the text height and the tallest button, plus 16.
  - The text's right edge is the left of its buttons minus 12, set at refresh.
- **Texts**: today's `stateNote` texts with the copy rules applied (`...`, straight quotes, "F6"). The buttons per state:

| State | Message (sample) | Buttons (what they send) |
|---|---|---|
| before any search | "Press F6 or click Plate to search." / "Click Next or Plate to search. Tip: set a key in Key Bindings > QuickFlips." / "Make a saved search with + New search, then press F6." | none; Next takes the primary look (16 px) |
| A, 0 found | "The Auction House has no listings for this search right now. It asked for: Plate armor, required level 58-60, Epic. Try a wider level range or Rare quality." | quiet "Edit search" (nothing) |
| B, none match | "None of the first 500 cheapest ends in "of the Bear": 431 have other suffixes, 63 none, 6 are yours. More are on the server: press F6 for page 2." | secondary "Load more" while more pages exist (1 search); quiet "Show left-out" / "Hide left-out" (nothing); quiet "Edit search" (nothing) |
| C, no scan | "QuickFlips prices items from a full scan of the Auction House, and you haven't scanned yet. Scan now: about a minute, and it can run once every 15 minutes." | primary "Scan now" 200 x 44 (1 `ReplicateItems`; disabled during the cooldown with its countdown); the only enabled primary on screen |
| D, no deals | "No ★ deals right now. Closest: Templar Crown of the Defender at 86% of fair value (your limit is 70%). High Chief's Legguards of the Defender is a ☆ thin deal at 50%: only 4 similar items back its fair value." + " This is page 1 of the cheapest: press F6 for page 2." while pages remain | link "Give thin deals a full ★ in this search >", only when a ☆ row exists: it opens the editor with Evidence at least set to Thin, not saved until Save (nothing sent) |

In state C every listed row shows the No price chip and "No price: no scan yet".

### 7.9 Detail strip (y 449-546, inset)
It shows the row last clicked (`st.opened`). Before any click: one 12 px `sec` line, "Click a row to see where its price sits and get Buy ready." Offsets below are from the strip's top-left.

**Left block, x 6-446 (W = 440): the price ruler.** `C.ruler(price, f, 440)` returns `nil` without a fair value, else `{ lo, hi, zones, fair, price, t1, t2 }`:
- Ends: `lo0 = min(price, f.lo or f.v / 2)` and `hi0 = max(price, f.v, f.hi or f.v * 1.5)`, padded by 5% of the span each side; `lo` is floored and `hi` ceiled to the silver, and `lo` is never below 0.
- `X(v) = floor((v - lo) / (hi - lo) * W + 0.5)`.
- Zones: the five bands split at 0.5, 0.8, 1.1 and 1.5 x fair, clipped to the ends; a zone is emitted only when its clipped span is wider than 0. Each is `{ x0, x1, band }`.
- `fair = X(f.v)`, `price = X(price)`, `t1 = X(f.p25)`, `t2 = X(f.p75)` when both exist.
- **Worked example (tested)**: Lofty, price 26,969, `f = { v = 69900, lo = 50000, hi = 100000, p25 = 62100, p75 = 79900 }` gives `lo = 23300`, `hi = 103700`, zones `{0,64,1} {64,179,2} {179,293,3} {293,440,4}`, fair 255, price 20, bracket 212-310.

Drawing (all textures and font strings built once):

| Element | y | Detail |
|---|---|---|
| title | +4 | "Where 2g 69s 69c sits" (12 px gold, `exact`) |
| fair label | +4 | "Fair 6g 99s" (12 px gold), centred on `fair`, kept between the title's right edge + 8 and W |
| fair tick | +22 to +40 | 2 px gold |
| price marker | +23 to +31 | the down arrow, 10 x 8, white |
| bracket | +25 to +30 | 2 px `body` line from `t1` to `t2`, with 2 x 5 end ticks |
| zone track | +32 to +38 | 6 px, the band fills at full strength (Very high adds its 1 px edge) |
| marker label | +42 | "2g 69s 69c · 39%" (12 px white), centred on `price`; within 60 px of an end it starts 46 px from that end |
| end labels | +60 | `table` money, 12 px `sec`, at x 0 (left) and right-aligned at W |
| typical label | +60 | "typical 6g 21s-7g 99s" (12 px `sec`), centred on the bracket, kept within 56..W-56; hidden without `p25` |

Tooltips: zone "Very low: under 50% of fair value" (and so on), bracket "Typical: the middle half of similar items' usual prices and this item's listings at your last scan."

**Right block, x 454-726 (272 wide).**
- +4: "Fair value 6g 99s" (14 px `body`, `table`), pips, "Some evidence" (12 px `sec`).
- +22: the sources sentence (12 px `sec`, word wrap, at most 4 lines). Parts joined by " · ":
  - "4 similar plate legs (req. 47-53), typical 7g 49s" (`f.nm`, the type's lowercase name from `C_Item.GetItemSubClassInfo`, the slot noun, `f.range`, `f.vm`);
  - "3 listings at your last scan, typical 6g 33s" (`f.no`, `f.vo`; with "(too few to count)" when `f.wo == 0` and `f.no > 0`);
  - "2 sales seen, typical 12g 99s" (`f.ns`, `f.vs`) or "no sales seen yet".
  - Slot nouns: Head helms, Neck necks, Shoulder shoulders, Back cloaks, Chest chests, Wrist bracers, Hands hands, Waist belts, Legs legs, Feet boots, Finger rings, Trinket trinkets, Off-hand off-hands; else "items".
- No fair value: "No fair value yet: " plus the `QF.fairWhy` words.

`C.fair` also returns `vm` (the similar layer's median), `vo` (the own layer's value), `vs` (the sales' median, or nil), and `lo` / `hi` (the smallest and largest value of the set T it already builds, or nil when T is empty). `C.verdict` also returns `lost` (`lostDeposit(o)`). Nothing else in either function changes.

**Bottom line, +81 to +96**: the verdict sentence (12 px white, one line, x 6-640), and at its right the link "Market >" (tooltip "Opens this item in the Market tab. Sends nothing."), which calls `QF.showMarket(d)` and replaces the row right-click (13). The sentences:

| Row | Verdict sentence |
|---|---|
| ★ | "★ Deal: 39% of fair value, about +3g 69s profit after the 5% cut and a 25s 34c deposit." (the deposit part only when `v.lost > 0`) |
| ★ vendor flip | "★ Vendor flip: a vendor pays 61s for it, 16s more than this price." |
| ☆ | "☆ Thin deal at 50% of fair value: only 4 similar items back it, so no sound or chat line." (21.18) |
| under the profit minimum | "Not starred: profit about +94s, under your 1g minimum; the price is 42% of fair value." (21.18) |
| over the limit | "Not a deal: 86% of fair value is over your 70% limit; about +14s profit." |
| above fair | "Not a deal: the price is above fair value (117%)." |
| evidence | "Not starred: Some evidence; this search asks for Solid." |
| no price | "No fair value yet: 2 similar items, no history." |
| loading | "Name still loading: checked again when it arrives." |
| left out | "Left out: other suffix (of the Wolf). Show matches to go back." |

### 7.10 Footer (y 550-610)
- **Status line**: TOPLEFT 12, -550, 248 wide, 12 px `sec`, centred.
  - Today's status words, reworded: "Open the Auction House", "Busy: press again", "No saved searches yet", "Checking...", "Ready to buy", "Sold out: someone bought it" (no buyable listing), "Sold out: next one isn't a deal" (gone), "Replaced by another search" (21.18), "Searching Plate...", "Loading page 2...", "Plate · page 1 loaded · 12 s ago", "Plate · all 3 pages loaded · 12 s ago".
  - When the ledger's unsold stock is over `opt.tiedCap`: "Unsold stock over your cap" in `warn` instead, with the tooltip "Your unsold stock is 1,502g, over your 1,000g cap (Options). A warning only: Buy still works."
- **Next**: secondary, 248 x 44, TOPLEFT 12, -566, 14 px gold. The label is today's `nextLabel()` without the "(key)" part:
  - "Next page · Plate page 2", "Next search · Mail legs", "Search again · Plate";
  - the key cap (F6) follows it 6 px to the right, and the pair is centred;
  - the label's width is `248 - 16 - capW - 6`; longer labels end in "...".
  - Tooltip: "Gets page 2 of Plate. Sends 1 search." / "Runs Mail legs, the next search in rotation. Sends 1 search.", plus "Set a key in Key Bindings > QuickFlips." when none is bound.
  - Before any search it takes the primary look (16 px). The click is `QuickFlips_Next`, unchanged.
- **Name line**: TOPRIGHT -12, -550, 440 wide, 12 px `body`, centred, no wrap ("..." when long): the armed listing's name; empty otherwise.
- **Buy**: primary, 440 x 44, TOPRIGHT -12, -566, 16 px.
  - The labels are today's `tick()` states, reworded: "Buy · 2g 69s 69c" (`exact`, never shortened) when armed, with `LockHighlight()` as the armed cue; "Click a deal to check it, then Buy" (disabled, no target); "Checking..."; "Buying..."; "Over your daily cap (300g)" / "Over your item cap (25g)"; "Not enough gold"; "Open the Auction House".
  - Tooltip: "Buys this one auction. AH action: 1 purchase."
  - Buy is always at the bottom right, away from the rows.

### 7.11 Behaviour (new or changed)
- **`QF.runSearch(s)`** (Sniper.lua), for a chip click and Save and search:
  - AH closed: status "closed", nothing sent;
  - `IsThrottledMessageSystemReady()` false: "busy", nothing sent;
  - else `send(s)`, and when `s` is in the rotation, `st.i` is set to its rotation index, so the next F6 continues after it.
  - One `SendBrowseQuery`; `st.status = "query"`; `fire(QF.onDeals)`.
- **`st.lastDeals[s.name] = st.n.deals`** in `finish()` (session memory), read by the chip pills.
- **`st.filter`**: `"match"` by default, reset by `send()`; `"deals"` lists the rows with `v.rank <= 2`. `st.showLeft` (today) lists `st.left`.
- **`QF.ui.select(s)`** (called by `send`) makes `s` the current chip.
- The deals pill on the Snipe tab and the chip pills refresh from `QF.onDeals`.

---

## 8. Saved-search editor v2 (design §4.2; ledger 170)

### 8.1 Placement and layout
It opens in place of the Snipe body (`pages.snipe.body` hidden, `editor` shown); the Snipe tab stays active. Panel coordinates:

| y | Region |
|---|---|
| 72-104 | heading row: link "< Snipe" (14 px gold) at x 12 (closes without saving, like Cancel); "Edit search" / "New search" (16 px gold); "Name" (14 px gold) and its input (150 x 28). At the right, the toggle chips "In Next rotation (F6)" and "Sound on new deals" (26 tall; a check plus a gold edge when on) |
| 112-484 | two insets, 360 x 372 each: left at x 12, right at x 388; 10 px padding (inner 340 x 352) |
| 488-554 | read-back inset, 736 x 66 (8.6) |
| 556-600 | footer (8.7) |

Inputs are `InputBoxTemplate` boxes, 28 tall, 14 px. The details popover is parented to the editor frame (not to a column inset), DIALOG strata.

### 8.2 Left column: "1 · What to ask the Auction House for"
Rows from the top of the inner area, with 6 px between rows (4 between Quality and the checkbox):

| Row | Height | Content |
|---|---|---|
| title | 34 | "1 · What to ask the Auction House for" (14 px gold) over "Sent with the search" (12 px `sec`) |
| Req. level | 28 | label (12 px `body`, label column 84) then [45] "to" [60], inputs 44 wide at x 92 and x 162 |
| Quality | 26 | chips Uncommon, Rare, Epic (12 px, the quality colour, a 2 px bottom bar in that colour; a check when on) |
| uncollected | 24 | `UICheckButtonTemplate` 20 x 20 plus "Only appearances I haven't collected" (12 px `body`), directly under Quality |
| Type | 2 rows of 24 | `C.flow` over the full 340: the label "Type" (12 px `body`), then chips (24 tall, 12 px): Cloth, Leather, Mail, Plate, Shields, Jewelry & other, Weapons, Recipes, Other |
| Slots | 1-3 rows of 24 | shown only when an armor type is on. `C.flow` over 340: first the chip "All slots" (gold text), then one chip per slot in `C.editorSlots(types)` |
| old slots note | 26 | only for a saved search with slots its types can't have (8.3) |
| Name has | 28 | label, input (248 wide) |

- **Budget**: the Plate search is 310 of 352. A chip that is on is 14 px wider (its check), so Type can take 3 rows. The tallest cases, 3 Type rows with 3 slot rows and the note (366) or with 4 slot rows (12 of 13 slots picked, 362), would pass 352: when Name has would end past 352, Type and Slots are laid out again with 20 px chips 2 apart (334 and 324). A label column is used only by single-control rows; the chip rows flow across the full width, so no chip is ever cut (this is the old "Shoulder into Back" overlap, gone).
- **Type chips and what they save** (`s.classes`):

| Chip | Entries |
|---|---|
| Cloth / Leather / Mail / Plate / Shields / Jewelry & other | `{ class = 4, sub = 1 / 2 / 3 / 4 / 6 / 0 }`, plus the plain `4` once when any of them is on |
| Weapons / Recipes / Other | the plain class `2` / `9` / `15` |

  - All six armor chips on are saved as the plain `4` alone (all armor), and a search with the plain `4` and no type opens with all six on. So today's searches round-trip unchanged.
  - Entries the editor has no chip for (a weapon subclass, a battle-pet class) are kept as they are and counted in the read-back as "and 1 more filter".
- **Slots**: `C.editorSlots(types)` is the union of `Core.ARMOR_SLOTS[t]` over the chosen types, in the order Head, Neck, Shoulder, Back, Chest, Wrist, Hands, Waist, Legs, Feet, Finger, Trinket, Off-hand.
  - Plate gives the 8 body slots; Cloth adds Back; Jewelry & other gives Head, Neck, Finger, Trinket, Off-hand; Shields gives none.
  - Each picked slot saves `{ class = 4, inv = i }`. All shown slots picked, or "All slots", saves no slot entry (the type alone, as `Core.armorFilters` already sends it). Picking a few sends one filter per valid pair, capped as today.
  - Slots that can't exist for the chosen types are never shown, so they are never sent.
- **Tooltips**:
  - All slots: "All 8 plate slots: sends one filter. Pick a few to send one per slot.";
  - a type chip: "Sent with the search as an item type. Sends nothing until you search.";
  - the uncollected box: "Asks the Auction House for appearances you haven't collected."

### 8.3 Old impossible slots
- A saved search whose slot entries include slots none of its types can have opens with a one-line note: a warn box (fill `e8b45a` at 0.10, 1 px `8a6a2a`), the ⚠ icon, `warn` text "Save removes 5 slots that never match" ("Save removes 1 slot that never matches"), then the link "details". Save drops those entries; the note then reads, in `plus`, "Removed Neck, Back, Finger, Trinket and Off-hand."
- **details** opens the popover (420 wide, panel position 22, 404, fill `060614` at 0.94, 2 px `9a9aa6` edge):
  - 12 px `body`: "Your old Plate search also ticked Neck, Back, Finger, Trinket and Off-hand. No Plate item uses those slots, so they never matched anything. Save removes them." (for one slot: "uses that slot, so it never matched anything. Save removes it.")
  - 12 px `sec`: "If you meant cloaks and jewelry with the same suffixes, make that its own search:"
  - secondary "Make a second search for cloaks & jewelry" (28 tall) and the link "Close";
  - 12 px `sec`: "Cloth cloaks + Jewelry & other, with the same 4 suffixes, levels and deal rule. Sends nothing."
- **The button** creates and saves a new search named "Cloaks & jewelry" (or "Cloaks & jewelry 2" when taken) with `classes = { 4, { class = 4, sub = 1 }, { class = 4, sub = 0 }, { class = 4, inv = 16 }, { class = 4, inv = 2 }, { class = 4, inv = 11 }, { class = 4, inv = 12 }, { class = 4, inv = 23 } }` and the edited search's qualities, levels, suffixes, rule, `minEv`, `sim` and flags.
  - It closes the popover and sets the footer status to 'Saved a second search, "Cloaks & jewelry". Sent nothing.'
  - The edited search itself is not saved by this button.

### 8.4 Right column: "2 · What counts as a deal" and "3 · Only these suffixes"
**Section 2** (open by default). Its title (14 px gold, with a "+" / "-" prefix) is a Button that opens or folds it. Rows, 6 apart:

| Row | Height | Content |
|---|---|---|
| title | 34 | title over "Checked on each result" (12 px `sec`) |
| Price at most | 28 | "Price at most" [70] "% of fair value" |
| Profit at least | 28 + 16 | "Profit at least" [1] gold coin [00] silver coin; under it "after the 5% cut and deposit" (12 px `sec`) |
| Evidence at least | 28 | segmented Thin, Some, Solid (28 tall), saved as `s.minEv` (default "Some") |
| Similar items | 28 | "Similar items: required level within" [3], saved as `s.sim` (default `opt.sim`) |
| vendor flips | 24 | check box "Also flag vendor flips (a vendor pays more)" |
| Item level | 28 | "Item level" [0] "to" [400] "0 = any" |

Then a 1 px `line` divider with 6 px each side.

**Section 3**:
- "3 · Only these suffixes" (14 px gold), with the 12 px link "+ Add suffix" (opens the picker) at the line's right end (x 340).
- **Tokens**: `C.flow` over 340, at most 2 rows. One token per picked suffix (26 tall, gold edge, 12 px white name, then an 18 x 18 "×" button in `sec` that removes it); two fit a row, so the Plate search's 4 all show. When the tokens need more than 2 rows, the second row ends with the chip "+N more", which opens the picker. With no suffix picked, "Empty = any suffix" (12 px `sec`) stands where the tokens go.
- **Picker** (an inset; opening it folds section 2):
  - a filter input (placeholder "Filter 44 known suffixes" as a `dim` FontString shown while the box is empty) and the link "Done";
  - 2 columns x 5 rows of `UICheckButtonTemplate` (20 x 20) with 12 px labels in 160 px columns (labels 136 wide);
  - the link "34 more" / "Back to the top", which pages by 10, as does the mouse wheel;
  - today's rules: checked suffixes first, then A-Z, fixed while open; a saved search's own suffixes always shown checked.
- **The accordion rule**: section 2 and the picker are never both open. Opening the picker folds section 2 to its title plus a 2-line summary (12 px `sec`), "At most 70% of fair, 1g+ profit, Some evidence or better, similar within 3 levels, vendor flips on."; opening section 2 closes the picker.
- **Budget**: section 2 open with the picker closed is 343 of 352 (rows 250, divider 13, section 3 title 24, tokens 56); the picker open with section 2 folded is 339 (folded 54, divider 13, title 24, tokens 56, gap 8, picker 184).

### 8.5 What the new fields do
- `s.minEv` ("Thin" / "Some" / "Solid", nil reads "Some"): `QF.ruleOf(s)` returns `minEv = s.minEv or "Some"`. With Thin a Thin pass gets a full ★, a sound and a chat line, as `Core.verdict` already allows.
- `s.sim` (nil reads `opt.sim`):
  - `QF.ctx(simX)` stores `c.simX = simX or QF.db.opt.sim`, and the similar-items layer uses `c.simX` for its level window and its range text. Its memo key gains `:x`.
  - Sniper's batch builds `QF.ctx(st.current.sim)`, and `onItem`'s re-check uses `QF.ctx(o.search.sim)`.
  - Every other caller (tooltip, Market, Sell, Ledger) uses `opt.sim`.
  - The constant `SIM_X` is deleted; `opt.sim` defaults to 3 (decision D3).
- No migration: old searches lack both fields and read the defaults; Save writes both.

### 8.6 Read-back (y 488-554)
`C.readBack(s)` builds the sentence (12 px `body`, up to 4 lines, updated on every change). The Plate sample: "This search asks the Auction House for Plate armor (all 8 slots), required level 45-60, Uncommon or better. QuickFlips then keeps items ending in of the Champion, of the Defender, of the Knight or of the Physician, and stars those priced at most 70% of fair value with at least 1g profit and Some evidence or better."

It follows the mockup's sentence builder:
- every type, joined with "and";
- the slot phrase: "(all N slots)", "(Legs and Chest)" or "(no slot picked yet)";
- levels shown as "1-60" when empty;
- qualities: "X or better" for a run that ends at Epic, else joined with "or";
- ', with "x" in the name' and ", appearances you haven't collected only" when set;
- "keeps every suffix" when there are none; past 4 suffixes, "items ending in any of your 5 suffixes" (the tokens above list them), so a two-type search with 4 or more suffixes still fits;
- "any profit" for 0;
- the evidence words: "Thin evidence or better" / "Some evidence or better" / "Solid evidence".

### 8.7 Footer (y 556-600)
- **Delete** (secondary 30 tall, at the left; hidden for a new search). It is two steps:
  - the first click relabels it "Yes, delete" and sets the status to 'Delete "Plate" for good? Click Yes, delete. Sends nothing.';
  - any other click resets it;
  - the second click deletes the search and closes the editor.
  - This replaces today's confirm dialog (`createConfirm` and `dialog` are deleted).
- **Status** (12 px `sec`, between, wraps to 2 lines): validation errors in `minus` ("Name is required.", "Another search already has that name.", "Not a valid number: Price at most") and the Delete prompt.
- At the right, 10 apart: secondary "Cancel" (30), secondary "Save and search" (30; tooltip "Saves, then sends 1 search."), and primary "Save" (36 tall, 200 wide; tooltip "Saves. Sends nothing."), the editor's one primary.
- Save validates and stores as today (gold to copper, percent to fraction) plus `minEv` and `sim`, selects the search and returns to Snipe. Save and search does the same, then `QF.runSearch(s)`.
- Tab / Shift-Tab cycle: Name, Req. from, Req. to, Name has, Price at most, Profit gold, Profit silver, Similar, Item level from, Item level to, and the suffix filter when the picker is open.

---

## 9. Options (design §3.3; ledger 167)
Options opens in place of the current page (`options` shown, the page hidden). The gear closes it again, as do "< Back" and any tab click. Everything here writes `QuickFlipsDB.opt` and sends nothing.

| y | Row (label 14 px gold at x 24; controls from x 236; captions 12 px `sec`) |
|---|---|
| 72-104 | link "< Back", then "Options" (16 px gold) |
| 116 | **Size**: segmented 100% / 115% / 130% (64 x 30 each); greyed parts say "Too tall for your screen at this UI scale."; caption "Fonts and rows grow with the panel." A click sets `opt.size`, then `SetScale` and `place()` |
| 156 | **Dock**: check box "Dock beside the Auction House" (`opt.dock`); caption "Docked" / "Floating: too wide to dock at this size" / "Floating" |
| 196 | **New posts last**: segmented 2 h / 8 h / 24 h (`opt.sellDur`, default 2 = 8 h); caption "Used by the Sell tab. Blizzard's own duration setting is never changed." |
| 236 | **Similar items**: "required level within" [3] (`opt.sim`, 1-10); caption "For new searches and outside Snipe; each search keeps its own." A change calls `QF.fairChanged()` |
| 276 | **Sounds**: check box "Play a sound for new deals" (`opt.sound`) |
| 316, 340, 364 | **Chat and alerts**: "New-deal line in chat" (`opt.dealChat`), "Sale alert on screen" (`opt.alert`), "Login summary in chat" (`opt.loginSummary`) |
| 404 | **Spending caps**: "Daily" [ ]g, "Per item" [ ]g, "Unsold stock" [ ]g (`opt.dailyCap`, `itemCap`, `tiedCap`; inputs 60 wide); caption at 436: "0 = off. Buy is greyed when a buy would go over a cap; unsold stock over its cap is a warning only." |
| 572 | "Everything else: type /qf opt in chat." (12 px `sec`) |

Numbers are checked when the box loses focus (Enter clears focus, so a press checks once); a value that isn't a number of 0 or more puts the last good one back, and the row's caption reads, in `minus`, "Not a number: kept 300g" until the next change.

---

## 10. Ledger v2 (design §1.3, §4.6; ledger 171)

### 10.1 Layout (panel coordinates; x 12-748)

| y | Region |
|---|---|
| 72-104 | range row (10.2); at the right, "Last mail read 3 min ago" (12 px `sec`, today's `mailLine`) |
| 108-172 | four cards, 178 x 64 each, 8 apart (10.3) |
| 182-212 | views: segmented "Sold flips 25" / "Unsold 34" / "Totals by item 23" (30 tall, label 14 px, count 12 px) |
| 218-250 | caption (12 px `sec`, wraps to 2 lines) |
| 252-537 | table inset: header 26 + 8 rows of 32 (`makeTable`, 24 px icons, accordion) |
| 560-600 | footer: the best / worst line (12 px `sec`) at the left, secondary "Export CSV" (30 tall) at the right |

### 10.2 Range
- On Sold flips and Totals by item: segmented 7 days / 30 days / All time, then 12 px `sec` "applies to Sold flips and Totals by item" (the card tooltips say which cards follow the range).
- On Unsold the three parts are hidden; in their place, 14 px `body` "Right now" and 12 px `sec` "Unsold is what you hold now; the range applies to the other two views." The range keeps its value.
- A range or view change closes the open row (as today).

### 10.3 Cards (title 12 px gold; value 20 px; sub 12 px `sec`)
| Card | Value | Sub | Tooltip |
|---|---|---|---|
| Profit | `signed` profit of the range's sold flips (`plus` / `minus`) | "25 flips sold in 7 days" / "in 30 days" / ", all time" | "Profit from flips sold in the date range, after the AH cut and every deposit you paid." |
| Typical flip | `signed` `medianProfit` | "half made more" | "The middle flip: half your sold flips made more than this, half made less." |
| Sold at a profit | "24 of 25" (white) | "96%" | "Sold flips that made money after the cut and deposits." |
| In unsold stock | `table` `led.hold.tiedUp` (white; `warn` when over `opt.tiedCap`) | "34 items · 6 stale", plus " · of 500g cap" when a cap is set | "What you paid for everything you still hold or have listed, deposits lost included. Always right now: the date range doesn't apply." |

`L.summary` also returns `medianProfit` (the median of the counted flips' profit; nil with none, shown as "-").

### 10.4 Views, captions, columns
| View | Caption | Columns (widths; header tooltips) |
|---|---|---|
| Sold flips | "Things you bought and sold. Profit is after the AH cut and every deposit you paid." | Item 330 · Paid 96 ("What you paid for it") · Sold for 104 ("What reached your mailbox, after the 5% cut") · Profit 104 ("Sold for minus what you paid and every deposit") · Days held, the rest ("From the buy to the sale") |
| Unsold | "Things you bought that haven't sold yet, in your bags or listed. Profit at fair is what each would make if it sold at today's fair value. The date range doesn't apply here." | Item 330 · Paid 68 · Fair now 96 ("What this item usually sells for today, with how much evidence it rests on") · Profit at fair 104 ("Your profit if it sold at today's fair value, after the 5% cut and the deposits you lost so far") · Where, the rest ("In your bags, or listed at that price") |
| Totals by item | "Your profit per item across all its flips (all suffixes together; open a row for each suffix)." | Item (all suffixes) 330 · Flips 80 ("Sold flips of this item in the range") · Profit 140 · Profit per day held, the rest ("Profit divided by the days you held it; a flip sold the same day counts as 1 day") |

- **Item cell**: the "+" / "-" marker (14 px; gold when open) at x 6, the icon 24 x 24 at x 18, the name (14 px, quality colour) at x 46, 300 wide (21.17).
- **Sold flips** (the range's flips, newest first, farmed included):
  - Paid `table` (farmed: "farmed" in `sec`), Sold for `table` (`f.net`), Profit `signed`;
  - Days held "under 1" below 86,400 s, else whole days.
- **Unsold** (`led.open`, oldest first):
  - Paid `table` (`lot.cost`; farmed "farmed").
  - Fair now: `table` money plus pips from `QF.market(QF.keyFromLink(led.links[name]))`; without one, the No price chip.
  - Profit at fair `signed` = `floor(v * (1 - QF.cut())) - (lot.cost + lot.sunk)` (today's detail formula); "-" without a fair value.
  - Where, left-aligned 12 px into its column (header too), line 1 (12 px `body`): "Listed 12g 99s" (`lot.ask`, `price`) or "In bags". Line 2 (when it applies): "posted 4×" (12 px `sec`) when `lot.posts >= 2`, then the Stale badge (18 tall) when the lot is stale. A listed lot whose ask is under 90% of fair reads "below fair value" in `warn` instead of "posted N×".
  - Stale is today's rule (`Ledger.openStats`: over 7 days old, or posted 3 or more times); its tooltip says "Stale: held over 7 days or posted 3 or more times without selling."
- **Totals by item** (`L.byItem(rangeFlips, baseOf)`):
  - one row per base item: Flips `n`, Profit `signed`, Profit per day held `signed` = `floor(profit / days)`, where `days = Σ L.daysHeld(f.held)` and `L.daysHeld(s) = max(1, ceil(s / 86400))`;
  - `baseOf(name)` is the item's own base name (`C_Item.GetItemInfo` of the newest log link's itemID, when cached), else `Core.suffixOf(name, nil, true)` taken off the end, else the name;
  - each row carries `sfx`, its per-suffix parts `{ name, sfx, n, profit }` (most profit first);
  - sorted by profit, highest first.
  - `L.byItem(flips)` without `baseOf` is unchanged (it still feeds `QF.ledger().items` and `byName`).
- **Empty texts**: "No sold flips in this range yet." / "Nothing unsold: everything you bought has sold." / "No sold flips in this range yet."

### 10.5 Accordion rows (kept from UI2: one open at a time, remembered by record)
Detail lines: 12 px `body`, 16 px apart, indented 40, on a `sel` fill at 0.09. The "Market >" / "Sell >" links are 12 px gold Buttons placed right after their line's text (two per row, built once). They replace the right-clicks: Market calls `QF.showMarket(ui.ledgerItem(name))`, Sell calls `QF.showSell(name)`, and both send nothing.

| View | Lines (`t.count`) |
|---|---|
| Sold flips (2) | 1. "Bought Nov 25 14:02 for 5g 00s · sold Nov 26 09:13 · the mail paid 15g 57s (after the cut)" (21.18; farmed: "Farmed: no buy recorded · sold ...")<br>2. "Deposits 37s 09c · posted once · held 18.5 h" + "Market >" |
| Unsold (4) | 1. "Bought Nov 25 for 1g 15s · posted 7 times, now listed at 4g 99s" / "· in your bags, not listed now"<br>2. "Deposits lost so far 70s · break-even now 1g 95s" (`Core.breakEven(cost + sunk, cut)`)<br>3. "Fair value 2g 62s, Some evidence: " + `QF.fairSources(f)` (the short form, 21.18), or "No price: " + the why words; then "Market >"<br>4. one of: "Stale: try about 2g 62s, or relist where it sells." / "Below cost: fair value 2g 86s is under what you paid; selling at fair loses about 1g 28s." / "Below fair value: listed at 83% of fair value." / "Listed at 110% of fair value." / "In your bags: post it from the Sell tab." + "Sell >" (in-bags lots only) |
| Totals by item (1-4) | one line per suffix: "of the Defender · 2 flips · +9g 74s"; with more than 4 suffixes the 4th line reads "3 more suffixes · +4g 12s". Line 1 ends with "Market >" (the most profitable suffix's item) |

Dates use `date("%b %d %H:%M", t)` (local time), as today. Money in details is `exact`.

### 10.6 Footer
"Best: Heroic Armor of the Defender +10g 20s · Worst: Commander's Vambraces of the Defender -31s 73c" is the best and worst non-farmed flip by profit in the range (`signed`, coloured; "Worst" only with 2 or more flips). Export CSV is today's dialog (the CSV columns, `roi` included, are unchanged: it is a file, not the screen).

### 10.7 Retired here
The Realized profit, Win rate, Median ROI and Median hold cards; ROI and median hold in the details; the views' old names; the tied-up and stale text lines (now in the fourth card); the right-clicks.

---

## 11. Re-hosted tabs (ledger 168)

### 11.1 Placement
`pages.ideas`, `pages.market` and `pages.sell` are anchored TOPLEFT 0, -16 and BOTTOMRIGHT 0, 0. Their existing coordinates (laid out under a 52 px top) land under the 68 px header with no code change. Their tables stretch with the panel's width; their fonts, rows and controls stay as phase 2a left them. Their `OnShow` refreshes are unchanged.

### 11.2 SellUI.lua (no restricted line touched)
- `bagNote`'s default text "right-click a Holding row in Ledger to add one" becomes "use Sell > on an Unsold row in Ledger to add one".
- In `suggest()`, `S.dur = S.dur or S.durHint` becomes `S.dur = S.dur or QF.db.opt.sellDur`. New posts then default to the Options duration (8 h), so the Options row does what it says. The "(suggested: 24 h)" hint label stays.
- Post, Confirm post and Cancel are not edited (lines 470-513 and 542-556 today).

### 11.3 MarketUI.lua
- The note's TRAP becomes "Risky" (`RED .. "Risky|r"`), and the tooltip "TRAP: why" becomes "Risky: why".
- The empty text "Right-click an item in Snipe or Ledger, or type a name" becomes "Use Market > in Snipe or Ledger, or type a name".
- The Ctrl-click on a scan deal stays, with its tooltip line, until phase 4 retires the tab.

### 11.4 Ideas
- IdeasUI shows the TRAP card's tag as "RISKY": a display label; the card kind key stays "TRAP", so `ideas_test` is untouched apart from 11.4's sentence.
- Ideas.lua's sentence "It shows a TRAP badge in Snipe and tooltips." becomes "It shows a Risky badge in Snipe and tooltips."
- The TREND card's "Pricing at 1.1× market value" reads "Pricing at 1.1× fair value" (the design's one name for it, 4.5).

---

## 12. Tooltips, chat lines, alerts (design §4.7; ledger 172)

### 12.1 Item tooltip block (Data.lua; Blizzard's lines untouched)
After a blank line, "QuickFlips" (gold), then label / value lines (label white, value white):

| Label | Value | Shown |
|---|---|---|
| Fair value | "6g 99s · Some evidence" (`table`) | with a fair value |
| Typical | "6g 21s - 7g 99s" (`f.p25` - `f.p75`) | when both exist |
| At last scan | "3 listed (all suffixes)" (`f.no`) / "none listed" | with a fresh snapshot |
| Sells | "2 sales seen (14 days)" (scan sales plus your own, `f.ns`) / "not seen yet" | always |
| Good buy up to | `table` | when `Core.goodBuy` gives one |
| You | "bought 2g 69s 69c · sold 9g 99s 99c" (`exact`: your last buy; the last flip's ask, else its net), plus " · holding 1" with open lots; "no trades yet" | always |
| Suffix | today's 2a line, unchanged | when a factor applies |
| Risky: you lost money on 2 of 2 flips | (one line, `minus`) | when `Core.isTrap` says so |

- Over a Snipe row the values are that row's (today's `QF.snipe.tip` logic).
- Retired from the tooltip: "Based on" (the detail strip and Market show the sources), "Listed · sell-through", "Your flips", "Last buy / sell", "Open lots", and the trend after the fair value.
- `Core.isTrap` keeps its rule and returns new reasons: `("you lost money on %d of %d flips"):format(item.n - item.wins, item.n)` and `("only %d%% of its listings sold, over %d scans"):format(floor(str * 100 + 0.5), obs)`.
- **Term tooltips**: Fair value, Evidence, % of fair, Profit and ★ use the texts in 7.6 and 7.7 wherever those terms are headers or chips.

### 12.2 Chat lines
- **New deal** (Sniper `tell`, ★ deals only, `opt.dealChat`): "QuickFlips New deal: [Lofty Legguards of the Defender] 2g 69s 69c (39% of fair value, about +3g 69s). Press F6 at the auction house."
  - The name is quality-coloured in brackets; the price is `exact` with coins; the profit is `signed`.
  - A vendor flip without a fair value reads "(vendor flip, about +16s)". Without a key: "Press Next at the auction house."
- **Sound line**: "QuickFlips 2 new deals in Plate" (`plural`), with the same sound as today.
- **The one-time float note** of 6.3.
- Sale alert, sale chat line and login summary are unchanged (they already use plain words).

---

## 13. What moves where, and what is retired

| Today | Phase 2b |
|---|---|
| Snipe row right-click opens Market | the detail strip's "Market >" link |
| Ledger Holding row right-click puts it on top of Sell | Unsold accordion "Sell >" (in-bags lots) |
| Ledger Flips / Items row right-click opens Market | accordion "Market >" |
| saved-search list with New / Edit | search chips, "+ New search", Edit "<name>" |
| Show left-out button (top right) | "Show left-out (N)" link on the more-pages line; state B's card button |
| Load more button | "Load more" link on the more-pages line; state B's card button |
| key hint line under the status | Next's tooltip and the before-search message |
| Scan button and its countdown label | header strip quiet Scan with the countdown as its label |
| Delete confirm dialog | two-step Delete in the editor footer |
| "gold tied up over cap" in the status line | "Unsold stock over your cap" (amber, with its tooltip) and the Ledger card |
| Snipe row tags TRAP / VENDOR / UNCOLLECTED / page n | badges Risky / Vendor flip / Uncollected; "page n" in the meta line |

- **No right-click handler** remains in UI.lua or LedgerUI.lua: rows register `LeftButtonUp` only and `t.right` is gone.
- **Retired in 2b** (design §4.8, for what 2b touches): ROI, Median ROI and Median hold on screen; TRAP; the two-line funnel; the Snipe search list; makeTable's `t.right`; `small()`, `createConfirm`, `dialog`; the tooltip lines of 12.1. Deletion, not hiding.

---

## 14. The restricted buttons in the new layout
None of the four gets `SetParent`. None is created twice. None has its `OnClick` line edited.
- **Buy** stays created in `createBuy(p)` with `p` = `pages.snipe.body`, the Snipe content frame that replaces today's page as the parent of the Snipe widgets. The lines around the OnClick change:
  - `SetHeight(28)` plus the two BOTTOM anchors become `buy:SetSize(440, 44); buy:SetPoint("TOPRIGHT", -12, -566)`;
  - the font objects become the 16 px ones of 4.2 (they already are);
  - `GetFontString():SetWidth(510)` becomes 412.
  - Its `RegisterForClicks("LeftButtonUp")`, its `OnClick` line and its `PostClick` stay as they are; the labels are set by `tick()` (7.10).
- **Post, Confirm post, Cancel** stay where SellUI builds them; they move only because `pages.sell` is anchored 16 px lower (11.1). SellUI.lua's diff is the two lines of 11.2.
- **Tests**:
  - the exact-line tests stay (glue_sniper_ui_test for Buy, glue_sell_test for the three);
  - new: each line occurs exactly once in its file;
  - UI.lua and SellUI.lua contain no `PreClick`, `HookScript` or `OnMouseDown`;
  - the four buttons have no global name and register `LeftButtonUp` only.

---

## 15. Saved data
New `opt` keys, added to `defaults()` (Data.lua). `fill` adds them to old saved files, so no migration is needed:

| Key | Default | Read by |
|---|---|---|
| `opt.size` | 1 | the shell (6.2) |
| `opt.dock` | true | the shell (6.3) |
| `opt.pos` | none (left nil) | the shell when floating |
| `opt.sim` | 3 | fair value outside Snipe; new searches (8.5) |
| `opt.sellDur` | 2 (8 h) | SellUI's default duration (11.2) |

New per-search keys `minEv` and `sim` (8.5). Nothing else in the saved file changes; no table grows.

---

## 16. Every click and what it sends (phase 2b)

| Where | Control | Sends |
|---|---|---|
| Header | Scan (click) | 1 `ReplicateItems` (refused within 900 s, while one runs, or with the AH closed) |
| Snipe | Search chip; a "More (N)" row (click) | 1 `SendBrowseQuery` (that search) |
| Snipe | Next (F6 or click) | unchanged: 1 `RequestMoreBrowseResults` while Snipe owns an incomplete browse, else 1 `SendBrowseQuery` |
| Snipe | Load more (line or state B) | 1 `RequestMoreBrowseResults` (unchanged rules) |
| Snipe | Result row (click) | 1 `SendSearchQuery` (unchanged) |
| Snipe | **Buy** | 1 `PlaceBid` (P13, unchanged) |
| Snipe | Scan now (state C) | 1 `ReplicateItems` |
| Snipe | + New search, Edit, More (N), funnel filters, Show left-out, Edit search, the thin-deal link, Market > | nothing |
| Editor | chips, inputs, details, Make a second search, Delete, Cancel, Save, < Snipe | nothing |
| Editor | Save and search | 1 `SendBrowseQuery` |
| Options, tabs, Size, Dock / Float, gear, close, tooltips | anything | nothing |
| Ledger | everything (range, views, rows, links, Export CSV) | nothing |
| Ideas, Market, Sell | unchanged from today | unchanged |

Events, timers, `OnUpdate` and `OnShow` still send nothing. The 1 s ticker and `place()` only read and set values.

---

## 17. Layout preview (`tests/layout_preview.lua`)

### 17.1 Tool changes
1. Viewport `W, H = 1600, 800`; `AH_RECT = { l = 20, t = 104, r = 820, b = 642 }` (800 x 538, the forever size). The docked panel then sits at 824-1584, y 104-724, and its tab bar ends at y 760.
2. `fontOf`: names containing `Med3`, `Medium` or `Med2` are 14 px (the forever heights); `Huge` 20, `Large` 16, `Small` 10, else 12, as today.
3. `units`: an `|A...|a` or `|T...|t` escape is as wide as its width field (the third field of `|A:name:h:w|a`, the second of `|Tpath:h:w|t`); 0 or missing means the font size.
4. **Lint kind 5 "outside inset"**: a visible region or frame with a rect, under a frame made from `InsetFrameTemplate`, whose rect passes that inset's edges by more than 2 px. It checks the editor columns, the tables, the detail strip, the cards and the message card.
5. `SetScale` / `GetScale` store and return the value (`GetEffectiveScale` stays 1); the preview renders Size 100% only.

### 17.2 Sample data
The board's rows, ITEMS 9201-9213, all Uncommon. Values come from the real `Core.verdict` (profits within a few silver of the board's illustrative ones are fine):

| Row | Slot · Req · ilvl | Price | Fair (evidence, layers) | Notes |
|---|---|---|---|---|
| Commander's Leggings of the Champion | Legs · 57 · 62 | 56000 | 117900 (Some; 4 similar, 4 listings, 2 sales) | ★ |
| Lofty Legguards of the Defender | Legs · 50 · 55 | 26969 | 69900 (Some; 4 similar, 3 listings); `lo` 50000, `hi` 100000, `p25` 62100, `p75` 79900 | ★ NEW, selected, Buy armed |
| Revenant Gauntlets of the Champion | Hands · 45 · 50 | 9000 | 50000 (Some) | ★ |
| Overlord's Spaulders of the Defender | Shoulder · 45 · 50 | 9500 | 48100 (Some) | ★; an open lot of this name in the log (You hold 1) |
| Revenant Girdle of the Champion | Waist · 45 | 9212 | 21700 (Some) | under the 1g minimum |
| High Chief's Legguards of the Defender | Legs · 49 | 33300 | 67200 (Thin; 4 similar) | ☆ |
| Templar Crown of the Defender | Head · 51 | 34500 | 39900 (Some) | over the 70% limit |
| Commander's Pauldrons of the Champion | Shoulder · 56 | 55200 | 47100 | above fair |
| Emerald Pauldrons of the Champion | Shoulder · 56 | 78900 | 26700 | above fair (Very high) |
| Exalted Epaulets of the Defender | Shoulder · 50 | 45000 | none | No price |

- Funnel `found 500, match 63, priced 59, deals 4, thin 1, left = { suffix 398, nosuffix 33, own 6 }`, page 1, not full, owned.
- Searches: today's 8 sample searches (so the chips overflow into "More (N)").
- Ledger states: the log gains the board's 8 Unsold lots (names, paid, listed price, posts: Commander's Leggings 5g 60s listed 12g 99s posted 4×; Revenant Shoulders 1g 15s listed 4g 99s posted 7×, stale; Glorious Shoulder Pads 4g 00s listed 7g 99s; Overlord's Spaulders 92s 88c listed 3g 99s; Hyperion Gauntlets 3g 00s listed 8g 99s posted 2×, no price; and so on). `QF.market` is stubbed with the board's fair values for these names.

### 17.3 States (each rendered to `<state>.svg`)
- **Shell and Snipe**: `snipe` (the board), `snipe_deals` (deals filter), `snipe_left` (left-out shown), `snipe_before`, `snipe_stateA`, `snipe_stateB`, `snipe_stateC`, `snipe_stateD`, `snipe_replaced`, `snipe_allpages` ("All 3 pages loaded", Next search), `snipe_caps` (over the item cap; unsold stock over its cap), `snipe_more` (the "More (N)" popover open), `header_stale` (snapshot 5 h old).
- **Editor**: `editor` (Plate: the old-slots note, section 2 open), `editor_picker` (picker open, section 2 folded), `editor_details` (popover open), `editor_all` (all six armor types: 13 slots in 3 rows), `editor_new` (blank), `editor_tall` (Cloth, Leather, Mail and Plate on with 6 slots picked and an old Neck slot: Type and Slots on 3 rows each and the note, 5 suffixes), `editor_slots4` (five armor types, 12 of 13 slots picked: Slots on 4 rows), `editor_untick` (Mail legs: tick Jewelry & other, pick Neck, untick Jewelry & other: the 1-slot note, a 4-line read-back).
- **Options**: `options`, and `options_small` (UIParent height set to 768: 115% and 130% greyed).
- **Ledger**: `ledger_sold`, `ledger_unsold` (the stale row open), `ledger_totals` (a row open), `floating_ledger` (away from the AH).
- **Re-hosted** (inside the new shell): `market_full`, `market_empty`, `sell_item`, `sell_confirm`, `sell_below`, `ideas`, `ideas_caps`, and `sale_alert`.

### 17.4 Lint acceptance
- Every state: **0 issues**, except kind-3 "outside" lines whose path starts with `panel>tabBar` (the tab bar hangs below the panel by design; the old accepted tab-button lines are gone with the old tabs), and the kind-2 line of the Sell tab's Cancel button ("Cancel 6g 20s 00c", about 122 px with coin art in its 110 px button: the phase 3 Sell rebuild resizes it; 2b keeps SellUI's Cancel block as it is). The tab bar must be the field `panel.tabBar` so its lines carry that path.
- No mock note "addon wrote global" or "addon used AuctionHouseFrame:". Kind 5 must be clean in every state, re-hosted ones included.
- The SVGs are looked at against the mockups: the same regions at the same y, nothing cut.

---

## 18. Tests and acceptance

### 18.1 core_test / ledger_test (pure; `tests/run.lua`)
- **`C.money` / `C.moneyText`**, every mode with the cases of 4.4:

| mode | inputs and expected text |
|---|---|
| `table` | 1190000 "119g", 69900 "6g 99s", 9288 "92s 88c", 5 "5c", 15025330 "1,502g" |
| `price` | 26969 "2g 69s 69c", 129950 "12g 99s 50c", 9000 "90s 00c", 69900 "6g 99s" |
| `exact` | 40000 "4g 00s 00c", 60005 "6g 00s 05c", 0 "0c" |
| `signed` | 36902 "+3g 69s", 9400 "+94s", 8690 "+86s 90c", -12400 "-1g 24s", 0 "+0s", 1199500 "+119g 95s" |

- **`C.ruler`**: the Lofty example of 7.9 exactly; no fair value gives nil; a price above `hi0` widens the right end; zones never extend past the ends; no `p25` gives no `t1` / `t2`.
- **`C.sizes`**: room 1096 gives three offered; 664 gives 100% only; 654 offers 100% (`<=`); 653 offers none.
- **`C.flow`**: wraps exactly at `maxW`; the gap counts between items, not after the last.
- **`C.editorSlots`**: Plate gives the 8; Cloth adds Back; Jewelry & other gives its 5; Shields none; Cloth + Plate gives 9 with no duplicates, in order.
- **`C.searchSummary`, `C.readBack`**: the Plate sample strings of 7.3 and 8.6 exactly; one suffix; no suffix; Thin and Solid; no levels; one quality.
- **`C.fair`**: `vm`, `vo`, `vs`, `lo`, `hi` for a Lofty-like input; `lo` / `hi` nil with an empty T.
- **`C.verdict`**: `lost` equals the deposit at sell-through 0.5, and 0 at 1.0.
- **`C.isTrap`**: the new reason texts; the rule's boundaries unchanged.
- **Ledger**: `L.summary.medianProfit` (odd, even, empty); `L.daysHeld` (0 gives 1, 86400 gives 1, 86401 gives 2); `L.byItem(flips, baseOf)` merges two suffixes of one base, sums `n`, `profit` and days, lists `sfx` by profit; without `baseOf` it is unchanged.

### 18.2 glue_sniper_ui_test (shell, Snipe, editor, Options)
- **Shell**:
  - panel 760 x 620 from the template; tabs in order Snipe, Ideas, Market, Sell, Ledger, and no tab reads Explore or Price check;
  - a tab click shows only its page and sends nothing; Snipe is disabled away from the AH with its tooltip;
  - the tab bar is `panel.tabBar`.
- **Size**:
  - with a mocked `UIParent:GetHeight()` and panel top, only fitting sizes are enabled, and a greyed one has the reason tooltip;
  - a click calls `SetScale(1.15)` and saves `opt.size`;
  - a saved 1.3 that no longer fits shows 1.15 and leaves `opt.size` 1.3; after a `/reload` (a fresh load with the same db) the size comes back.
- **Dock and float**:
  - on AH show the panel is anchored TOPLEFT to `AuctionHouseFrame` TOPRIGHT with x 4 / size;
  - a mocked panel right edge past `UIParent:GetWidth()` floats it at `opt.pos` and prints the note once per session;
  - `OnDragStop` saves `opt.pos` in UIParent units (x scale);
  - the toggle flips `opt.dock` and is persisted;
  - no `AuctionHouseFrame:` method is ever called (the mock records any).
- **Header**: house and cut; the last-scan line from a mocked snapshot (time, age, commas); amber past 3 h; "No scan yet"; Scan's labels (cooldown, running, closed); one `ReplicateItems` per click and none within 900 s.
- **Chips**:
  - one per search up to the space, with "More (N)" for the rest; the popover row click runs it;
  - a chip click sends exactly one `SendBrowseQuery` for that search, none when closed or busy, and sets `st.i` so the next F6 runs the search after it;
  - the rotation dot, the deal pill from `st.lastDeals`, the current chip's gold edge;
  - "+ New search" and Edit open the editor and send nothing.
- **Summary and funnel**:
  - the summary text;
  - the funnel texts and colours (0 amber, deals gold, thin with the ☆ escape), and the row stopping at the stage that emptied (A to D);
  - the match and deals filters change the listed rows, send nothing, and move the underline;
  - the stage tooltips' counts.
- **More-pages line**: the four texts with F6 and with no key; Load more's single request and its disabled state; Show left-out toggles `st.showLeft` and sends nothing; no Explore link.
- **Rows**:
  - every column's text per row kind (★, ☆, each reason of 7.7, no price, loading, left out at alpha 0.6 with "-");
  - the star texture and the deal edge and tint only on ★;
  - chip band and glyph per band boundary (50, 51, 80, 81, 110, 111, 150, 151%);
  - each badge with its tooltip; badges moving to line 2 when the name is long;
  - "You hold 1" for an open lot of the exact name and not for another suffix;
  - the "page 2" note;
  - rows register `LeftButtonUp` only, a click sends one `SendSearchQuery`, and there is no right-click script.
- **Detail strip**:
  - the Lofty ruler's texture x positions (from 7.9) and the label nudge for a marker within 60 px of each end;
  - the fair value, pips and sources sentence; each verdict sentence;
  - "Market >" calls `QF.showMarket` and sends nothing;
  - the placeholder before a click.
- **Footer**: the status words; Next's labels, key cap and primary look before any search; Buy's labels (armed exact money with the name line, no target, checking, buying, each cap, no gold, closed); the tied-up warning.
- **State messages**: A-D and before-search texts; their buttons and what each sends; the thin link opens the editor with Thin selected and saves nothing until Save.
- **Editor**:
  - type chips to classes and back: Plate; Cloth + Leather; all six (saved as the plain `4`); Weapons; an unknown entry kept;
  - an old search with plain classes saves its classes byte for byte;
  - only valid slots shown; All slots saves no slot entry; a few slots save one entry each;
  - the old-slots note, its removal on Save, the popover, and "Make a second search" (the classes of 8.3, saved, nothing sent);
  - `minEv` saved and used (a Thin row gets ★ with Thin, ☆ with Some);
  - `sim` saved and used (a similar item 4 levels away counts with `sim = 5`, not with 3, and the range text says 45-55);
  - section 2 and the picker never both open; tokens at most 2 rows with "+N more" (4 tokens all shown, "+ Add suffix" on the title line, "Empty = any suffix" only with none picked);
  - picker paging, checked first and a fixed order;
  - the read-back; two-step Delete; Save sends nothing; Save and search sends one `SendBrowseQuery`; Cancel and "< Snipe" discard;
  - the Tab order; the validation messages.
- **Options**: every control writes its key and sends nothing; a bad number is put back; Size and Dock act at once; `opt.sim` calls `QF.fairChanged`.
- **Restricted buttons** (14), and **frames once**: no frame, font string or texture is created by any refresh, tab switch, size change, dock toggle, chip relayout, row fill, detail fill, editor open, close or refresh, picker paging, Options open, or More popover.

### 18.3 glue_ledger_ui_test
- views, counts and captions;
- the range filters Sold flips, Totals and the first three cards, but not Unsold, which shows "Right now" instead of the range;
- card values for a sample log, the cap suffix and its amber;
- columns per view;
- Unsold profit at fair including `sunk`, the No price chip, Stale per the rule, "below fair value" under 90%;
- Totals grouped by base with per-suffix lines, days and profit per day;
- one row open at a time, remembered by record; the line counts per view;
- the Market and Sell links call their functions and send nothing; no right-click handler;
- best and worst inside the range only; Export CSV unchanged;
- no "ROI", "Holding" or "Items" text on screen;
- frames once.

### 18.4 glue_data_scan_test, glue_integration_test, glue_sell_test, ideas_test
- **Tooltip**: the block of 12.1 line by line (a Snipe row, a bag item with no trades, a risky item with 2 losing flips), and no "Based on", "sell-through", "TRAP", "Your flips" or "Open lots".
- **Chat**: the new-deal line exactly (with F6, without a key, a vendor flip); "2 new deals in Plate".
- **Integration audit unchanged**, and it still passes: no `AuctionHouseFrame:` in addon files, no hooks, only allowed globals, one `PlaceBid`, no API wrapped. Extended: every control of section 16 is clicked once in the mock world, and the request count per click matches the table.
- **glue_sell_test**: the three restricted lines exact and set once; new posts default to `opt.sellDur`; the bag note text.
- **ideas_test**: the reworded sentence.

### 18.5 Acceptance and verification (174, V26)
- **Suites**: all of them green: `lua5.1 tests/run.lua` and every `lua5.1 tests/glue_*_test.lua` (333 tests today, retired ones deleted, not skipped); `luac5.1 -p` on every `.lua` under `QuickFlips/` and `tests/`.
- **Layout preview**: as 17.4.
- **`git diff`**: the four restricted lines unchanged; SellUI.lua changed only on the two lines of 11.2.
- **Hygiene**: no tool attribution, scratch path or player name in any changed file.
- **Mutations**, each of which must make a test fail:
  1. `C.money`: `table` keeps copper at 1g or more; `price` drops "00c" under 1g; `exact` drops a middle zero unit; `signed` loses the "-".
  2. `C.sizes`: `<` instead of `<=`; 620 instead of 654.
  3. Dock offset 4 instead of 4 / size; docking when the measured right edge doesn't fit; `opt.pos` saved without the scale.
  4. A chip click sends while busy, or sends twice.
  5. The deals filter lists rank 3 rows.
  6. `C.ruler`: a zone split at 1.0 instead of 1.1; the 5% pad dropped; the label nudge dropped.
  7. Verdict chip: 80% shown as Fair; up and down glyphs swapped.
  8. "You hold N" matches another suffix of the item.
  9. Editor: Jewelry & other saved as Cloth; the slot union missing Back for Cloth; All slots saving slot entries; `minEv` not saved; `sim` not reaching `QF.ctx`; section 2 and the picker both open; Delete in one click.
  10. Ledger: the range applied to Unsold; Totals not filtered by the range; profit at fair without `sunk`; `daysHeld(0) = 0`; best and worst taken from outside the range.
  11. Tooltip: the Risky count from `wins`; the Good buy up to line dropped.
  12. A row right-click handler restored.
- **V26**: a fresh-eyes verifier who has read only this spec, the mockups and the code checks each ledger item 166-175 against the code, the tests and the preview SVGs. They re-run every suite and the preview, read the diff of the four restricted lines, re-check three verified names of section 20 on the forever branch, and look at every SVG for clipping. The verdict and any findings are recorded in the ledger.

---

## 19. In-game checklist: `docs/V2_PHASE2B_TEST.md`
Write it in the style of `docs/V2_PHASE2A_TEST.md`:
- an opening line saying what changed;
- "Before you start": `/console scriptErrors 1`; the key is written as **F6**;
- a numbered table (Where / Do this / Looks right if);
- notes;
- "When you're done" with what to report.

Every step sends nothing except the click or key press it names. Content:

1. **Open the AH** (nothing sent). The panel docks to the right of the Auction House with a small gap, 760 wide, title "QuickFlips" with the logo, gear, dock and close at the right, and the header line "Faction AH · 5% cut · Last scan ... · Scan". **Screenshot 1** (Snipe before a search: the message "Press F6 or click Plate to search.").
2. **Press F6** (1 search), then click a ★ row (1 item search). Check: chips, summary, funnel ("500+ found (cheapest first, page 1)"), the amber more-pages line, rows with ★, verdict chips and badges, the detail strip's ruler, "Buy · <exact price>" with the name above. **Screenshot 2** (Snipe at Size 100%, compare it with the Snipe mockup). Do not buy unless you want the item; if you do, one click buys one auction.
3. **Press F6 again** (1 page); click "deals" in the funnel (nothing sent) and then "match your filters"; click "Show left-out" and back (nothing sent).
4. **Hover** a row, a verdict chip, the pips, a column header and a funnel stage: each has a plain-words tooltip. **Screenshot 3** (a row tooltip, showing the QuickFlips block of 12.1).
5. **Click Edit "Plate"** (nothing sent). The left column shows everything with nothing cut off (all 8 plate slots, the old-slots note if your search had them). Open "+ Add suffix", then reopen section 2. **Screenshot 4** (the editor) and **Screenshot 5** (the picker open). Click Cancel.
6. **Click the Ledger tab**: Sold flips, Unsold (open a row), Totals by item (open a row). **Screenshots 6, 7, 8** (one per view).
7. **Ideas, Market and Sell tabs**: the old content, below the header, nothing overlapping. **Screenshots 9, 10, 11**.
8. **Gear** (nothing sent): Options. **Screenshot 12**. Pick Size 115%, then 130% (both must be offered at your UI scale). **Screenshots 13 and 14** (Snipe at each size). Set 100% back.
9. **Dock toggle**: the panel floats. Drag it somewhere, type `/reload`, open the AH again: it is where you left it. Toggle back: it docks. **Screenshot 15** (floating).
10. **Glyphs and fonts** (open checks 3 and 11; nothing sent):
    - ★ ☆, the up and down chip arrows (a Very low chip's arrow must point down), the check mark, the warning icon and the coins are readable at 100%;
    - type `/dump GameFontNormalMed3:GetFont()` and `/dump GameFontHighlightMedium:GetFont()`: they show 14;
    - `/dump C_Texture.GetAtlasInfo("auctionhouse-ui-sortarrow")` is not nil.
    - Write down anything that differs.
11. **Restricted buttons still work** (only if you mean to trade): Buy buys one auction with one click; in the Sell tab, Post, Confirm post (when Blizzard asks) and Cancel each act once per click.
12. **The chat line**: when a new ★ deal appears on a later press, the line reads "New deal: [name] price (N% of fair value, about +X). Press F6 at the auction house."

Report back: the 15 screenshots; step 10's values; whether 115% and 130% were offered; the float position after the reload; any Lua error.

---

## 20. Forever names used (checked on the forever branch of Gethe/wow-ui-source)

**New in this phase:**
- **Templates and their parts**:
  - `BasicFrameTemplateWithInset` and its `CloseButton` (`UIPanelCloseButtonDefaultAnchors`: 24 x 24, TOPRIGHT 1, 0) and `TitleText`: Blizzard_UIPanelTemplates/Mainline/UIPanelTemplates.xml, Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.lua;
  - `UIPanelButtonTemplate`, whose base `UIPanelButtonNoTooltipTemplate` has the `Left`, `Middle`, `Right` textures (`Interface\Buttons\UI-Panel-Button-Up`), `Text` and the GameFontNormal / Highlight / Disable fonts: Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml and Blizzard_SharedXML/SecureUIPanelTemplates.xml;
  - `InsetFrameTemplate`: SharedUIPanelTemplates.xml; `UICheckButtonTemplate`: Shared/Button/CheckButtonTemplates.xml; `InputBoxTemplate`: Shared/InputBox/InputBoxTemplates.xml.
- **Font objects** (4.2): Blizzard_Fonts_Shared/Shared/FontStyles.xml (all but one) and Mainline/FontStyles.xml (`GameFontDisableMed3`). Heights from Shared/Fonts.xml: `SystemFont_Shadow_Med1` 12, `SystemFont_Shadow_Med3` 14, `SystemFont_Shadow_Large` 16, `SystemFont_Shadow_Huge1` 20, all `Fonts\FRIZQT__.TTF`. The TOC loads Shared then [Family] files.
- **Atlases**:
  - `auctionhouse-ui-sortarrow` (with `SetTexCoord(0,1,0,1)` / `(0,1,1,0)`) and `auctionhouse-icon-checkmark`: Blizzard_AuctionHouseUI/Shared/Blizzard_AuctionHouseTableBuilder.xml / .lua;
  - `coin-gold`, `coin-silver`, `coin-copper`: Blizzard_MoneyFrame/Mainline/MoneyFrame.xml;
  - `RedButton-Expand`, `RedButton-Expand-Pressed`, `RedButton-Expand-Disabled`, `RedButton-Condense`, `RedButton-Condense-Pressed`, `RedButton-Condense-disabled`, `RedButton-Highlight`, `RedButton-Exit`: Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml (MaximizeMinimizeButtonFrameTemplate, UIPanelCloseButtonNoScripts);
  - `questlog-icon-setting`: the same file (UIPanelIconDropdownButtonTemplate).
- **Texture**: `Interface\DialogFrame\UI-Dialog-Icon-AlertNew` (Blizzard_StaticPopup_Game/GameDialog.lua, `GameDialogAlertTextureName`).
- **Functions**:
  - `CreateAtlasMarkup(atlas, width, height, ...)`: Blizzard_SharedXMLBase/TextureUtil.lua;
  - `C_CVar.GetCVarBool`: CVarDocumentation; `C_Texture.GetAtlasInfo` (checklist only): TextureUtilsDocumentation;
  - Frame `SetScale`, `GetScale`, `SetClampedToScreen`, `SetClampRectInsets`, `StartMoving`, `StopMovingOrSizing`, `SetHitRectInsets`: SimpleFrameAPIDocumentation;
  - Region `GetLeft`, `GetTop`, `GetRight`: SimpleScriptRegionAPIDocumentation;
  - Button `SetNormalAtlas`, `SetPushedAtlas`, `SetDisabledAtlas`, `SetHighlightAtlas`, `SetMotionScriptsWhileDisabled`, `LockHighlight`: SimpleButtonAPIDocumentation, SimpleFrameAPIDocumentation;
  - Texture `SetTexCoord`, `SetAtlas`, `SetColorTexture`, `SetDesaturated`, `SetVertexColor`: SimpleTextureBaseAPIDocumentation, SimpleRegionAPIDocumentation;
  - FontString `SetFont`, `GetStringWidth`, `SetMaxLines`: SimpleFontStringAPIDocumentation.
- **Enums**: `Enum.ItemArmorSubclass` Generic 0, Cloth 1, Leather 2, Mail 3, Plate 4, Shield 6; `Enum.ItemClass` Weapon, Recipe, Miscellaneous 15: ItemConstantsDocumentation.
- **AuctionHouseFrame size** 800 x 538: Blizzard_AuctionHouseUI/Shared/Blizzard_AuctionHouseFrame.xml (the preview's rectangle).

**Already used and unchanged**: `auctionhouse-icon-favorite`, `auctionhouse-icon-favorite-off`, `Interface\Common\WhiteIconFrame`, `UIPanelScrollFrameTemplate`, `UIPanelCloseButtonNoScripts`, `GetBindingKey`, `C_Item.GetItemSubClassInfo`, `C_Item.GetItemInventorySlotInfo`, `C_Item.GetItemInfo`, `ITEM_QUALITY_COLORS`, `GameTooltip`, `C_Timer.NewTicker`, `date`.

---

## 21. Decisions and deviations
1. **Tab names (168).** The Explore and Price check slots are named Ideas and Market until phases 5 and 4 rebuild them (6.6). The order is the design's now; no name promises what isn't there.
2. **No half row.** The table shows 6 whole rows plus a scroll track with a thumb as the scroll cue, instead of 6½ rows. `makeTable` lays out whole rows only, the lint can't see clipping, and the 14 px this frees goes to the detail strip (97 instead of 84), whose sources sentence needs 4 lines at Friz Quadrata widths.
3. **Columns.** Price 106 and Profit 88 (were 98 and 96): "12g 99s 50c" needs 92 px at 14 px with 10 px coins; profits never need more than about 74. Item 312 (was 310; the 2 px of rounding).
4. **Short meta reasons.** The mockups' full reasons don't fit 304 px at Friz widths. The meta line carries a short form and the detail strip the full sentence (7.7, 7.9).
5. **The editor's Type and Slot chips flow across the full column** (label first, in the flow), not beside a 72 px label column. Friz Quadrata is wider than Arimo, and with the label column all-armor searches needed 4 slot rows and overflowed the inset. Now every case fits (8.2).
6. **Deferred from the editor**: the weapon-type chips (14 subclass names don't fit the left column at 12 px without scrolling, and today's searches don't need them) and the "Pets & mounts" chip (Snipe's ownership check is untested for battle-pet rows). Searches keep any such entries untouched.
7. **The Explore link** on the more-pages line waits for Explore (7.5); its place holds Show left-out. The detail strip's "Price check >" reads "Market >" and opens the Market tab until phase 4.
8. **The state message card sits under the table header**, inside the table inset (today's `t.note`), rather than above the header as the cropped mockup draws it. The design's words, "the message replaces the table top", are kept, with less code.
9. **Characters.** `›`, `←`, `–`, `−`, `…`, curly quotes and `±` are written in ASCII or words (4.5). Only `·` and `×` beyond ASCII are known to draw in game; ★ ☆ in text stay atlas escapes.
10. **Coins are 10 px atlases** built with `CreateAtlasMarkup`, not `GetMoneyString`'s font-height coins, so the design's money formats (4.4) hold exactly. Colour-blind mode keeps the letters, as Blizzard does.
11. **Docking is measured on our own panel**, never on `AuctionHouseFrame`, so the audit's ban on `AuctionHouseFrame:` stays (6.3). Room for the Size check is the docked panel's own top, or UIParent's height when floating.
12. **Unsold "Profit at fair" subtracts deposits already lost** (`sunk`), as today's Holding detail did, so it agrees with Sold flips' profit. The mockup's illustrative numbers left them out.
13. **The Ledger range row is replaced by "Right now" on Unsold** (171's wording), while the mockup kept the buttons. Card 1 names its range, so the cards stay readable from any view.
14. **The four cards' money**: profit cards use `signed` (gold and silver at any size), "In unsold stock" uses `table`.
15. **The float note is a chat line, once per session**, not a saved one-time flag: it never shows at the user's scale, and a session line is enough elsewhere.
16. **"Sounds" in Options is the global `opt.sound`**; each search keeps its own sound flag in the editor.
17. **Name widths: Snipe 296, Ledger 300** (the design's 290 and 280 are Arimo widths). The board's longest name, "High Chief's Legguards of the Defender" (38 characters), needs about 293 px at Friz Quadrata 14 px. Snipe still moves the badges to line 2 when the name plus the badges pass x 344; the Price and Paid money is right-aligned, so the few px past the Item column stay clear of it.
18. **Shorter sentences where the design's don't fit their line at Friz Quadrata widths** (0.55 x size per character, the preview's estimate):
    - Snipe verdict line (x 6-640, with "Market >" after it): "☆ Thin deal at 50% of fair value: only 4 similar items back it, so no sound or chat line." and "Not starred: profit about +94s, under your 1g minimum; the price is 42% of fair value." (the design's need about 745 and 627 px).
    - Status line (248 px): "Sold out: next one isn't a deal" and "Replaced by another search" (the design's need about 310 and 257 px).
    - Ledger details: Sold flips line 1 ends "(after the cut)" (with ", deposit back" it needs about 753 px of 682), and Unsold line 3 uses `QF.fairSources(f)`'s short form (the long one pushes "Market >" past the panel); the Snipe detail strip keeps the long one.

## 22. Out of phase 2b
- The narrow 536 px layout (D1 settled on 760).
- The Explore link and Explore itself (phase 5); Price check (phase 4); the Sell rebuild, the "Posted" row state and Your auctions (phase 3).
- The "N left-out listings would be deals with another suffix" line (phase 5, with Explore's suffix views).
- Weapon-type and Pets & mounts chips (21.6).
- The transmog reads of open check 9: the Uncollected badge keeps today's source.
- The half row (21.2).
