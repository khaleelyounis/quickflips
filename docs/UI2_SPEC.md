# QuickFlips UI pass 2: suffix checkboxes and expandable ledger rows

The user ran UI pass 1 in game on 2026-11-25. It works and looks right, and they asked for two changes:
1. The Suffixes input in the search editor runs past its edge, so they can't see what they typed. They want checkboxes, or another quick way to pick suffixes.
2. Each ledger row should be an accordion: the main level shows only the key figures (bought, sold, profit), and clicking a row opens more detail.

Read first:
- `docs/UI_SPEC.md` (pass 1, still binding except where this file changes it);
- `docs/GLUE_SPEC.md` "Non-negotiable rules" 1-7, which include: never `hooksecurefunc(C_AuctionHouse, ...)`, and no new server requests;
- `docs/LEDGER_SPEC.md`;
- the current `QuickFlips/UI.lua`, `LedgerUI.lua`, `Sniper.lua`, `Scan.lua`, `Data.lua`, `Ledger.lua` and `Core.lua`.

## A. Suffix checkboxes in the search editor
### Known suffixes
- `QF.suffixes()` returns the A-Z sorted union of two sources:
  - `db.suffixSeen`, a new default `{}` that maps suffix text to the `QF.today()` it was last seen;
  - every suffix in any saved search.
- Suffixes are learned only from data that already arrives. No new requests, no hooks.
  - **Sniper browse rows.** When `row.itemKey.itemSuffix` is greater than 0 and the item name is known, learn its suffix. A non-zero `itemSuffix` proves the row is a suffix variant.
  - **Full scan rows.** When the row's name is known and its base name is cached, learn its suffix. The base name is the name `C_Item.GetItemInfo(itemID)` returns. Cache base names per itemID for the duration of one scan, and stay inside the scan's existing per-frame time budget.
  - **Login.** Read the log entries that have a link, the same way as scan rows, so the list is useful before any scan. This is a cheap single pass.
- A pure `Core.suffixOf(name, base, isVariant)` returns the suffix text, or nil:
  - when `base` is known and `name` starts with `base .. " "`, the suffix is the rest of the name;
  - otherwise, only when `isVariant` is true (browse rows with `itemSuffix > 0`), it is the last `" of ..."` tail of the name;
  - otherwise nil. This keeps names such as "Robe of Power" from adding "of Power".
  - Cases for tests:

    | name | base | isVariant | result |
    |---|---|---|---|
    | "Emerald Gauntlets of the Defender" | "Emerald Gauntlets" | | "of the Defender" |
    | "Robe of Power of the Knight" | "Robe of Power" | | "of the Knight" |
    | "Robe of Power" | "Robe of Power" | | nil |
    | "Robe of Power of the Knight" | nil | true | "of the Knight" |
    | "Robe of Power" | nil | false | nil |
- Write to `db.suffixSeen` only when a suffix is new or its day changed.

### The control
The Suffixes input and its hint, in "QuickFlips filters", are replaced by two things.
- **A label row:**
  - gold "Suffixes", followed by grey "none checked = any suffix";
  - on the right, "N checked" and a small **Clear** button that unchecks every box.
- **A grid of `UICheckButtonTemplate` checkboxes:**
  - 3 columns, with 4 rows (12 boxes) visible. When there are more, the mouse wheel scrolls one row at a time.
  - Labels use `GameFontHighlightSmall` and end in "..." when too long.
  - Order: the suffixes that were checked when the editor opened come first, then the rest A-Z. The order stays fixed while the editor is open, so boxes don't jump while you click.
  - A saved search's own suffixes always appear, checked, even if they were never seen in data.
  - With nothing known, a grey line reads: "No suffixes seen yet. Run a Scan, or a search that finds suffix items."
  - The box pool is created once. A refresh only sets text, checked state and visibility.

### Saving and layout
- Saving writes `s.suffixes` as the checked suffixes in A-Z order. Sniper's `hasSuffix` filter is unchanged.
- The editor's EditBoxes keep their Tab order. The Suffixes EditBox no longer exists, so it leaves the Tab cycle.
- The editor may grow taller, but it must stay at most 600 px tall and pass the layout lint.

## B. Expandable rows in the Ledger tables
### The main level: one line per row (22 px)
- **Flips:** Item | Bought | Sold | Profit.
  - For a farmed flip, Bought reads grey "farmed", and the "farmed" suffix after the name goes away.
- **Holding:** Item | Cost | Held | Status. Status is "listed" or "in bags", with the STALE tag as today.
- **Items:** Item | Flips | Profit.
- Names end in "..." when too long. The full name is in the details and in the tooltip.
- Each row has a small expand marker, "+" when closed and "-" when open. Blizzard's `Interface\Buttons\UI-PlusButton-Up` and `UI-MinusButton-Up` textures may be used instead, but only if verified on forever.

### Opening and closing
- Clicking a row opens it, and clicking it again closes it.
- Only one row is open at a time: opening another row closes the first.
- Changing the range or the view closes the open row.
- The open row is remembered by its record, not its row index, so a refresh (new mail, for example) keeps it open.
- Rows below the open one shift down. Rows that no longer fit are hidden, and the mouse wheel still reaches them.
- Hover tooltips stay as they are. The row pool is created once, and opening or closing a row only sets heights, points and text.

### What the details show
Details are 2-3 lines of grey small text. Money in the details is exact (`GetMoneyString`), not the whole-gold table form.
- **Flips:**
  - "Bought <date time> for <cost>", or "Farmed: no buy recorded" for a farmed flip;
  - "Sold <date time>, mail paid <net>";
  - "Deposits <sunk> · ROI <pct, or -> · held <hold> · posted <n>×".
- **Holding:**
  - "Bought <date time> for <cost> · deposits so far <sunk> · posted <n>×";
  - "Break-even sale price <price>", where price = `ceil((cost + sunk) / (1 - QF.cut()))`;
  - when `QF.market(key)` has a value for the row's link key: "Market <value> (<source>) · profit at market <signed>", with profit = value × (1 − cut) − cost − sunk. Without a value: "No market value yet".
- **Items:**
  - "<wins> won, <n − wins> lost · <signed average> per flip";
  - "Median ROI <pct> · median hold <hold> · last sold <date>". These come from pure `Ledger.lua`: extend `L.byItem` with `medianROI`, `medianHold` and `lastSell`, with tests.
- Dates use WoW's global `date("%b %d %H:%M", t)` in local time. Verify `date` exists on forever.
- The range filter, stat cards, Best/Worst and Export are unchanged.

## Rules
Everything in UI_SPEC "Rules for this pass" still applies:
- the Buy OnClick line stays exact;
- no Blizzard frame is touched beyond anchoring;
- no new globals;
- frames are built once;
- every template and texture name is verified on forever.

On top of that: no new server requests, and no hooks on `C_AuctionHouse`.

## Tests
- **`Core.suffixOf`:** every case in the table above (`tests/run.lua`, pure).
- **Suffix learning:**
  - a browse row with `itemSuffix > 0` learns its suffix, and one with 0 doesn't;
  - a scan row learns through base subtraction;
  - a login pass over log links learns;
  - writes happen only when the suffix is new or its day changed.
- **Picker:**
  - the list is the union of seen and saved suffixes;
  - checked suffixes come first, and the order stays fixed while open;
  - Clear works, and the "N checked" count is right;
  - saving writes the A-Z list;
  - an old search's unseen suffix is kept;
  - the wheel scrolls with more than 12;
  - the empty state shows.
- **Accordion:**
  - each view has its main columns, including farmed "farmed" under Bought;
  - a row opens and closes, and only one is open at a time;
  - changing range or view closes it, and a refresh keeps it open;
  - rows below shift down and the rows that no longer fit are hidden;
  - the detail strings are right for Flips (including farmed), Holding (break-even, market, no market) and Items (the stats).
- **Frame counts:** no frames, font strings or textures are created by a refresh, by opening or closing a row, or by a picker refresh.
- **Layout preview sample data:**
  - an editor with about 20 known suffixes, 4 of them checked;
  - each ledger view with one row open.

  The lint must be clean apart from the accepted tab "outside" lines.
- **Suites:** all six green, and `luac -p` clean. Mutation-check `suffixOf`, the checked-first order, one-open-at-a-time, the break-even maths and the exact money in the details.

## C. Armor type in the search editor (user request, 2026-11-25)
The user asked: "I also want in saved search to be able to choose armor type (plate, cloth, mail etc)". This is built as a follow-up, after A and B pass verification. It touches the same editor code.
- **Already supported.** `QF.searchQuery` (Sniper.lua) already sends a table class entry `{ class = c, sub = s }` as `{ classID = c, subClassID = s }`. Today's editor only reads and writes plain class numbers. Loading a table entry with `"c" .. c` would error, so loading must handle both forms.
- **The control.** Under the class checkboxes in "Auction House filters", add a row "Armor type" with `UICheckButtonTemplate` boxes for **Cloth, Leather, Mail, Plate, Shield** and **Other**.
  - These map to `Enum.ItemArmorSubclass` Cloth, Leather, Mail, Plate, Shield and Generic. Generic is rings, necks, trinkets and held off-hands. Verify the enum names and values on forever.
  - The labels come from `C_Item.GetItemSubClassInfo(Enum.ItemClass.Armor, sub)` where it returns a name, falling back to the English words above.
- **Meaning.** The armor types apply only when **Armor** is checked. While Armor is unchecked, the type boxes are disabled (greyed) and ignored.
  - Armor checked with no type checked sends the plain Armor class, as today.
  - Armor checked with types checked sends one `{ class = Armor, sub = t }` entry per checked type, instead of the plain Armor entry. Other classes (Weapon, Recipe, Misc) still send as before.
  - The server does the filtering, so there are no new requests and no client-side filter.
- **Saving and loading.**
  - `s.classes` keeps plain numbers for the plain classes and adds `{ class = 4, sub = t }` tables for armor types.
  - Opening the editor ticks Armor plus each saved type.
  - Old searches (plain numbers only) open and save unchanged.
- **Tests:**
  - query building: plain Armor; Armor with two types gives two subclass entries and no plain Armor; types ignored while Armor is unchecked; a mix with Weapon;
  - an editor round-trip of a search with types;
  - old searches unchanged;
  - type boxes disabled and enabled with Armor;
  - the Tab order of the EditBoxes is unchanged;
  - no frames created on refresh.
  
  Mutation-check the Armor gating and the replace-plain-Armor rule.

## D. Slot filter in the search editor (user request, 2026-11-25)
The user asked for a slot filter (head, chest, legs and so on) to go with armor type. It is built together with C.
- **The control.** Add a "Slot" grid of `UICheckButtonTemplate` boxes under the Armor type row:
  - **Head, Neck, Shoulder, Back, Chest, Wrist, Hands, Waist, Legs, Feet, Finger, Trinket, Off-hand**;
  - the names map to `Enum.InventoryType` values. Chest sends both Chest and Robe. Off-hand is Holdable.
  - Verify every enum name on forever. Also read how Blizzard's own AH categories build `itemClassFilters` (Blizzard_AuctionHouseUI, the categories file on the forever branch), and copy their shape.
- **Meaning.** Slots, like armor types, apply only while **Armor** is checked. Otherwise they are disabled and ignored.
  - With no type and no slot, the search sends the plain Armor class.
  - Types only send `{ classID = Armor, subClassID = t }` per type.
  - Slots only send `{ classID = Armor, inventoryType = i }` per slot.
  - Types and slots together send one entry per type × slot pair. If the product would exceed what Blizzard's own categories ever send, or a cap you verify, fall back to types only and filter the slot on the client from the result's equip location. Say which you chose and why.
- **Data.**
  - Saved entries become `{ class = 4, sub = t, inv = i }`, with `sub` and `inv` each optional.
  - `QF.searchQuery` maps `inv` to `inventoryType`.
  - The editor loads plain numbers and every table form, and old searches stay unchanged.
- **Layout.** The editor must stay at most 600 px tall with A's suffix grid. If it doesn't fit, put Armor type and Slot in a compact two-row grid, or collapse the suffix grid to 3 visible rows. It must pass the layout lint.
- **Tests:**
  - query building for slots only, types only, and types × slots;
  - Chest sends Robe too;
  - gating by Armor;
  - an editor round-trip;
  - old searches unchanged.
  
  Mutation-check the gating and the product.
