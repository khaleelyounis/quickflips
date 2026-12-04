# QuickFlips

QuickFlips is an auction house add-on for flipping gear in **World of Warcraft: Forever** (client 1.60, TOC Interface 16001; it does not load on any other WoW version). One full scan teaches it what items usually sell for. From that it adds a fair value to every item tooltip, runs your saved searches one key press at a time and stars the bargains, lists the flips hiding in the whole last scan, judges any price you type, suggests a sell price for what is in your bags, and books your buys as you make them and your sales from your auction mail into a profit ledger. It was made and tested on an English client; other languages work, but items with a suffix ("... of the Bear") are handled less well (see [Limits](#limits-and-known-issues)).

**Download:** [QuickFlips.zip](https://github.com/khaleelyounis/quickflips/releases/latest/download/QuickFlips.zip) (always the newest) - all versions: [Releases](https://github.com/khaleelyounis/quickflips/releases)

Contents: [Install](#download-and-install) - [Updating](#updating) - [First ten minutes](#first-ten-minutes) - [The tabs](#the-tabs) - [How it works](#how-it-works) - [What it never does](#what-it-never-does) - [Commands and options](#commands-key-binding-and-options) - [Saved data](#saved-data) - [Limits](#limits-and-known-issues) - [Troubleshooting](#troubleshooting) - [For developers](#for-developers) - [License](#license)

## Download and install

These are Windows steps. On a Mac, double-click the zip and put the `QuickFlips` folder in `World of Warcraft/_forever_/Interface/AddOns`.

1. Close World of Warcraft completely.
2. Download [QuickFlips.zip](https://github.com/khaleelyounis/quickflips/releases/latest/download/QuickFlips.zip).
3. Find your AddOns folder. In the Battle.net app pick World of Warcraft, click the gear next to Play, then **Show in Explorer**; open `_forever_`, then `Interface`, then `AddOns` (create `AddOns` if it is missing). Usually it is `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns`.
4. Right-click the zip > **Extract All** > **Browse**, pick that AddOns folder, then **Extract**. If Windows says "Destination Folder Access Denied", click Continue.
   Or extract anywhere: you get a folder named after the zip (for example `QuickFlips`) with a `QuickFlips` folder inside; move the **inner** one into AddOns.
5. Check: `AddOns\QuickFlips\QuickFlips.toc` must exist. If you see `AddOns\QuickFlips\QuickFlips\QuickFlips.toc`, the folder is doubled and the game will not find it: move the inner folder up one level. Delete any extra copy such as `AddOns\QuickFlips (1)`.
6. Start the game fully (a `/reload` does not pick up a new add-on folder). On the character screen click **AddOns** and make sure **QuickFlips** is ticked.

## Updating

Close the game, delete `Interface\AddOns\QuickFlips`, and install the new zip the same way. Your prices and Ledger live in `WTF`, not in the add-on folder, so they carry over. Step by step, with backup and roll-back: [UPDATING.md](UPDATING.md).

## First ten minutes

1. **Scan.** Open the Auction House: the QuickFlips panel opens beside it (a small **QuickFlips** button above the AH's top-right corner shows or hides it). Press **Scan** in the header and wait for `Scan done: N listings, N items, ...` in chat. Data starts arriving after about 15 s; the UI calls it "about a minute".
2. **Bind the Next key.** Esc > Options > Keybindings > **AddOns** > QuickFlips > **Next saved search** (or type `Next saved search` in the Options search box). There is no default key. The **Next search** button at the bottom of Snipe does the same.
3. **First saved search.** Snipe tab > **+ New search**. Give it a name, pick a Type (for example Plate), a Req. level range and qualities, keep the deal rule (70% of resale, 1g profit, Some evidence) and press **Save and search**.
4. **First buy.** Starred rows are deals. Click one: QuickFlips checks it live (1 search). When the Buy button shows the price, click it to buy that one auction.
5. **First sale.** Sell tab > **In your bags**: the item in view gets a suggested price. Pick a card or type a price, choose 2/8/24 h and click **Post**.
6. **Mailbox.** When something sells, open any mailbox. QuickFlips reads the auction mail headers and books the sale in the **Ledger** tab with its profit.

`/qf help` in chat lists the commands.

## The tabs

The panel has five tabs: **Snipe, Explore, Price check, Sell, Ledger**. The header shows which auction house is in use and its cut ("Faction AH · 5% cut" or "Goblin AH · 15% cut"), the last scan's time and size (amber "Prices are from ..." once it is over 3 h old) and the **Scan** button (`Scanning...` or `Next scan in M:SS` while unavailable). The title bar has Options (gear), Dock/Float and Close.

### Snipe: your saved searches, one key press at a time

- **Search chips** (up to 8 that fit, the rest under `More (N)`): a filled dot = in the Next rotation; the gold pill = deals at its last run. Clicking a chip runs that search now (1 search). **+ New search** and **Edit "name"** open the editor.
- **Next** (key or button) sends exactly one request per press, in this order: the next page of the current results if the server has more, the current search again if its results were replaced, else the next saved search in the rotation. A page asked less than 5 s ago means wait; a busy server says `Busy: press again`. Nothing is queued.
- **Results** come back cheapest first and are judged locally: a **full star** passes your rule and every check below; a row that fails says why in place of the star (too little data, too many copies, flooded, ...) and stays listed. Columns: Item, Price, Resale, % resale, Profit. Badges: `NEW` (first seen this session, cheaper, or more of them), `N listed` (other sellers list 2 or more of it: a warning), `Risky`. The deals filter shows starred rows only. **Show left-out (N)** lists rows that cannot be deals, with the reason (other suffix, no suffix, your own listing, outside your item levels, stackable, no buyout).
- **Clicking a row** sends 1 item search for it and arms Buy on the cheapest listing by another seller if it is still a deal. Statuses: `Ready to buy`, `Sold out: someone bought it`, `Sold out: next one isn't a deal`, `Only other suffixes listed now`.
- **Buy** = one purchase of that one auction. It is enabled only for 120 s after the check, with the AH open, enough gold and no spending cap broken. **Load more** = the next page (1 search). The detail strip shows the verdict (or the full reason a row is not a deal), `Resale X (fair Y)`, where the price sits on a ruler of fair value, the evidence and sources, and **Price check >**.
- A new full-star deal prints one chat line (`New deal: ... Press <key> at the auction house.`) once per item and price per session (not on a search's first run this session, when every row is new; Options can turn the line off), and the search's sound plays if both its own "Sound on new deals" and Options sound are on.
- **Search editor**: (1) what the AH is asked for: Req. level, Quality (Uncommon, Rare, Epic), "Only appearances I haven't collected", Type (Cloth, Leather, Mail, Plate, Shields, Jewelry & other, Weapons, Recipes, Other), armor slots, Name has. (2) what counts as a deal: Price at most N% of resale (0 = anything under resale), Profit at least, Evidence at least (Some or Solid), Similar items within N required levels, also flag vendor flips, Item level range (checked after results arrive). (3) Only these suffixes (empty = any). Plus "In Next rotation" and "Sound on new deals". Buttons: Delete (click twice), Cancel, Save, Save and search (1 search).

### Explore: steals to buy now and searches worth adding

Reads the saved last scan and sends nothing except its buttons. It needs a scan from the last 3 server days. Two sections:

- **Steals**: one row per item + suffix, its cheapest listing by another seller (pets and your own listings are left out), judged against its **sale value**: the lower of its resale value and its newest real sale (yours or seen) of this item + suffix, or of this suffix on similar items (items with no suffix: this item only), in 14 days. No sale: left out, too little data. The **resale value** is what a copy bought now relists and sells for, from this item + suffix's own copies and sales: the lower of its sales (once it has 3 or more in 14 days) and its next copy minus 1s, and never above fair value counted without the copy being judged (which already draws on similar items when the item has little of its own). Other suffixes and similar items listed cheaper no longer pull it down (0.4.1: later sales came in at 1.65x the resale wherever they had set it). Columns: Item, Price, Resale (with its evidence), % of resale, Profit; best profit first. The second line of a row says where the value comes from (`Resale: next copy lists at 4g 90s`, `Resale: fair value 7g 17s (1 sale, similar items)`; the tooltip with no price reads `fair value 2g 92s without the cheapest copy` when that differs from its Fair value line, which counts that copy, or `Resale: newest sale 4g 89s (similar items)` when that sale is lower). Badges: `Good suffix`, `Rare` / `Epic`, `N listed`. When no sale stands behind the resale, the row's tooltip and the strip say "No sales seen".
- **Left out**: a listing is not a steal when a vendor pays about as much, its suffix sells badly for its armor or weapon type (on Uncommon items: anything but a good suffix, and no suffix at all), too little is known about its suffix (Uncommon items), there is too little data (no sale, as above), it breaks your rule (**At most N% of resale** and **Min profit**, session only, they start at your default rule), or the market is saturated: too many copies listed (20 or more of this item + suffix, or more than 2; an item with no suffix may have as many as its sales in 7 days, up to 19), flooded (1.25x usual supply), supply growing (1.5x in 2 days), prices sliding (10% under usual), yours did not sell this week; flooded, supply growing and prices sliding are measured over all suffixes of the item and each checked on the last scan's day and the scanned day before. **Show the ones left out (N)** lists them, each with its reason (short on the row, in full on hover). With no steal, the card counts them by reason and shows up to 3 closest, each with every reason it fails.
- **To buy a steal right there**: select it, press **Check now** (1 item search: that item at its own item level and suffix; a suffix not learned yet asks every listing, as below), wait for `Ready to buy`, then press **Buy** (1 purchase of that one listing). Check now judges it again at its live price and next copy; Buy stays ready for 120 s, with the AH open and no spending cap broken. Buy is the same button as Snipe's.
- **Search ideas**: up to 5 cards, never padded. Each is a group (good suffixes of one armor type or weapon kind, or Rare armor or weapons, in a 10-level band; or Epic gear) with sales seen on 8+ items (10+ sales, on at least 4 of every 7 days that had any scan; 2 at first), selling at least as fast as the market, bargains on 2+ days and no sign of saturation; your flips only rank them. None is shown when none qualifies, with the closest groups and why. Cards your saved searches already cover read `In your searches` and come last, so past the 5th card they drop off. **Add to Snipe** saves the card as a search; **Edit first** opens the editor prefilled. Neither sends anything. A card you saved (or a saved search with the card's own name) stays `In your searches`, after a `/reload` too and after you edit or rename that search, and its Add to Snipe reads `Saved` and stays off, so it is never saved twice.

The pass runs in 5 ms slices per frame and runs again after a new scan, a new day, a changed house or Similar-items setting, or after 3 h. **Scan now** sends 1 scan.

### Price check: is this price a good deal?

Type any item seen in your scans (2+ characters; up to 8 suggestions), pick its suffix (Any suffix, No suffix, each listed suffix, other suffixes), optionally type a price in the gold/silver/copper boxes and press Enter. Everything is judged from saved data and sends nothing. It shows a `NN%` chip (of resale) and a verdict line by resale (`Good buy: +1g 73s at resale 4g 89s.`, `Not a deal: over your 70% limit.`, `Not a deal: too many copies.`; with no price typed `Resale 4g 89s: good buy up to 2g 93s.` or `... no good buy: <reason>`; hover it for the full reason), **Good buy up to** (with no price typed, judged at the cheapest listed copy, so it matches the tooltip) or why there is none, the fair value with evidence and sources, **How much it moves** (last two scan days, spread, trend once 7+ scan days exist), **How fast it sells** and crowding, **Listed at your last scan** (this item's suffixes and similar items), and **Your history** with it. With one suffix picked on gear, the page is rebuilt around that suffix (below). The rule used is the first saved search that would find the item, else the default rule. **Check listings now** sends 1 item search (the suffix you picked at the item's own level; Any suffix, or a suffix QuickFlips has not met yet in a Snipe search, Check nearby now or an item check, asks every listing the way Blizzard's Sell tab does; a scan teaches no suffix ids) and arms Buy in Snipe on the cheapest listing of the suffix you picked (any suffix with Any suffix) while it still passes the rule; **Buy it in Snipe >** just switches tab. The suffix menu shows each suffix's listed count and its cheapest price, and how many of it sold in 14 days with their middle price; the one with most sales comes first.

**One suffix** (gear with a named suffix picked; Any suffix, No suffix, goods and pets keep the page above). **Resale** is the headline, with its evidence and where it comes from: the last sale of that suffix when that is lower, its own sales, its next copy listed, or an estimate (grey when it is borrowed because nothing of that suffix is left to price it by); hover it for the lowest-of list and the Fair value, which shows only there. Below it, **The suffix on this item** lists, from saved data: who else lists it and at what prices (and when that was seen, or checked), the sales seen and yours with their pace, the sales left out for being under half the middle listing, how many of that suffix others list and how crowded the item is, and your own history with it. **Other suffixes** is one line (how many are listed and from what price, and their share of the estimate) with **Pick another suffix** (opens the menu, sends nothing). The verdict line names what stands in the way: `Blocked: too many copies listed: 5 (at most 2).`, or `Blocked: flooded (all suffixes).`, and its hover lists any other failing check; when everything passes it reads `Passes every check at resale ...`. When a market check is what blocks it (too many copies, flooded, supply growing, prices sliding, too little supply history or no recent scan, or your own copy did not sell), a grey line under Resale still gives the rule's price math alone: `Price math alone: up to about 2g 12s for 1g 00s profit (blocked: flooded (all suffixes)).` It is for information only: Check listings now gets Buy ready only at a Good buy up to. A lone listing with nothing of its suffix to price it by says it judges as if you buy it and that the estimate is borrowed. **Check listings now** on one suffix keeps its answer in Listed ("checked N min ago") until the next scan; one that found none, until your next pick of any item or suffix (Enter on the same one too), and one that asked every listing (Any suffix, or a suffix QuickFlips has not met yet) and found none of it, until the next scan or a reload. **Risky**'s hover says `Measured over | all suffixes` when it is the sell-through reason, which counts every suffix.

**Hovers** (every one on the Price check page) read as short lists: first what the hover is about with its value on the right (`Resale | 3g 35s`), then one fact per line, label on the left and value on the right, short gold headers over lists, and any explanation last in grey. Resale's hover lists what Resale could be, lowest first, under `Lowest of these`: the item's sales (`Sales here, middle (3)`), the estimate, its next copy less 1s and, when lower, its last sale (`Last sale, similar item, Dec 03`); the one that sets it is green and marked `used`, and sales that cannot set it are grey after them (`Sale here (1, needs 3)`; similar items' sales: `Similar sales, middle (4, not here)`). Then Fair value and its evidence, and `Estimate built from` with its parts, largest share first (`Similar items (9, req. 45-57) | 81%`, `Other suffixes | 10%`, `This item | 9%`, `You sold 1 here | 4g 49s`). Lists say their order: Listed's prices cheapest first, Sold's sales newest first, the bars' scan days oldest first. Money reads as on the page: no copper from 1g, silver and copper under 1g, whole gold from 100g. A hover line stays within about 46 characters, cutting only names. Hovers elsewhere (Snipe, Explore, Sell, the Ledger and the item tooltip) are as before.

### Item rows: right-click and Shift-click

Every item row in QuickFlips (Snipe results, Explore steals, left-out rows and near misses, the Ledger tables, Sell's tiles, nearby listings and Your auctions, Price check's Listed and Similar rows) takes two extra clicks; each row's tooltip ends with them. Neither sends anything.

- **Right-click**: opens that item in Price check, with its suffix. On Price check's own rows it picks that row, as a left click does.
- **Shift + left-click**: puts the item's name with its suffix (for example `Bandit Cinch of the Monkey`) in Blizzard's own search box, while Blizzard's Buy tab is open. Then press Blizzard's **Search** yourself: it lists that suffix only. With no suffix, Any suffix or a suffix QuickFlips has not learned yet, the name goes in without one and Search lists every suffix. The row's tooltip says `Press Search in Blizzard's Buy tab`, or `Open Blizzard's Buy tab first` when the Auction House shows another tab or is closed. A `+N more` row has no item, so neither click does anything there.
- Buy, Post, Confirm post and Cancel answer the left button only, as before.

### Sell: one item at a time

- **In your bags** shows one sellable item at a time (`<` / `>` and a queue of tiles; order **Bag order** or **Most profit**). Bound items and items the AH refuses are hidden; stacks are greyed (`Stack: use Blizzard's tab`) because QuickFlips posts one item per click.
- **Nearby listings** shows your suffix only: this exact item, then similar items within the Levels range (0-20, display only); your own listings are marked and never counted. **History** shows 7 days of listing prices, your sales and sales seen at scans.
- **Price cards**: **Suggested**, **Quick** (1s under the cheapest similar same-suffix listing at 80%+ of fair, never above fair or Suggested), **Fair**, **Your usual** (your last sale of it in 14 days, else 1.25 x fair until 10 sales give your own markup). Typing in **List at** overrides them. **You make** = price after the cut minus your cost and deposits; **Deposit X, back if sold**; **Post for** 2/8/24 h (Options "New posts last", default 8 h; Blizzard's own setting is untouched).
- **Post** = one post of the item in view. If you hold more copies with the same suffix, a `1 | all` switch posts all N in one click at the same price. Post waits 1 s after each click so a double-click cannot post the next item. When Blizzard asks to confirm, a **Confirm post** button appears; it is never pressed for you. An item sitting in Blizzard's own Sell slot cannot be posted here.
- **Check this item now** (1 item search: every listing of gear, the Sell tab's way; goods at their own item level) and **Check nearby now** (1 browse of similar gear within Levels) refresh the prices; answers count for 15 min.
- **Your auctions**: **Refresh** (1 request), **Check next** (1 item search, one auction at a time), statuses `Lowest`, `Undercut` (with "Relisting pays" or not), `Sold`, `Not checked`, `Cancelled`, and **Cancel <cost>** (one cancel; disabled for 1 s after each).

### Ledger: your flips and profit

Range 7 days / 30 days / All time. Cards: **Profit**, **Typical flip** (median), **Sold at a profit**, **In unsold stock** (cost + deposits of everything unsold, amber over your cap). Views: **Sold flips** (Paid, Sold for, Profit, Days held), **Unsold** (Fair now, Profit at fair, In bags or Listed, `Stale` and `below fair value` badges, advice, **Price check >**, **Sell >**), **Totals by item** (flips, profit, profit per day held). **Export CSV** opens a box to copy every sold flip (`name,bought,sold,cost,sunk,net,profit,roi,held_hours,posts`); no file is written. `/qf ledger` opens it even away from the AH.

## How it works

### Scans and saved data

- **Scan** sends one `ReplicateItems` request: the whole AH in one answer. QuickFlips allows one scan per 15 minutes per account (its own cooldown, counted from the start, so a failed scan uses it too). With no data in 60 s the scan fails; closing the AH while it reads aborts it.
- It keeps only listings with a buyout of **weapons, armor, recipes, battle pets and miscellaneous items of Uncommon quality or better**. Consumables, trade goods, gems, containers and Common/Poor items are never priced.
- The work runs in 5 ms slices per frame. Item names and facts are saved as rows are read; prices, the snapshot, sales and suffix factors are written in one last step.
- Saved per auction house: a daily price history per base item (all suffixes pooled; kept `keepDays`, default 14), the **last scan's listings** (one per house, deleted once its server day is older than the day before yesterday), suffix price factors, and sales seen.
- **Sales seen**: each scan is compared with the last one. A listing that vanished before it could have expired (its time-left band says so), that is not yours and was not relisted, counts as a sale. Long gaps between scans see fewer sales (after 12 h no Very long listing can count).

### Fair value

One model is used everywhere (tooltip, Snipe, Explore, Price check, Sell, Ledger). Snipe, Price check, Explore and the tooltip judge deals against the sale value (below); Sell and the Ledger show fair value, and the price ruler stays on fair value. Money is rounded down to whole silver.

**Gear** (armor and weapons) is priced per item **and suffix**, from three layers:

1. **This item + suffix**: the median of other sellers' listings at your last scan (or a newer live check), weight up to 5; your own sales and sales seen at scans, weight 1 each (14 days); your expired or cancelled posts at 0.9 x their ask, only to pull it down. Each weight halves every 2 days. A listing never prices itself: when a listing is judged, it is left out of its own fair value.
2. **Similar items with your suffix**: same armor type or weapon type, same slot, same quality, required level within N (Options "Similar items", default 3; a saved search uses its own setting).
3. **Other suffixes**: the item's and similar items' other suffixes, scaled by learned suffix factors (median price ratios per armor/weapon type, 10+ samples, clamped 0.25-4x).

Each layer is shrunk toward the next by how much evidence it has, so one listing moves it a little and many move it a lot. The tooltip and detail strips say which layer it mostly came from.

**Evidence**: **Solid** (3+ weight on this item + suffix), **Some** (1+, or 3+ similar items with your suffix), **Thin** otherwise; it drops one step when prices vary a lot (75th percentile over 3x the 25th). No price when there is nothing to go on, when Thin drops away, or under 1 silver. Listings count only from a scan of today or the 2 server (UTC) days before (or a live check of the last 3 days); without one, gear is priced only from recent sales and your own posts, usually Thin, and often has no price. Thin evidence is never enough for a star.

**Everything else** (recipes, pets, miscellaneous) uses its own listings (median of the last 7 days' medians), your own sales and sales seen at scans (14 days; the value uses the 10 newest); Solid at weight 15+, Some 6+, Thin 3+.

### Deal maths

| Number | How it is worked out |
|---|---|
| % of resale | price / sale value (the resale value when there is no sale), rounded. Up to 50 Very low, 80 Low, 110 Fair, 150 High, above that Very high |
| Deposit | vendor price x 5% / 20% / 60% for 2 / 8 / 24 h, x5 on the goblin AH (QuickFlips' estimate; Sell uses the game's own number while the AH is open) |
| Lost deposit | a sold auction refunds its deposit, so only relists lose one: deposit x (expected posts - 1), expected posts = 1 / sell-through, 1 to 3 (one lost deposit when unknown) |
| Sale value | the lower of the resale value and the newest real sale (14 days, as in Explore), rounded down to silver; none without a sale |
| Profit | sale value (or resale value) after the AH cut (5% faction, 15% goblin) - lost deposit (8 h) - price |
| Good buy up to | the lower of (your % limit x sale value) and (sale value after the cut - lost deposit - your minimum profit), rounded down to silver; none, with the reason, when any check fails |

A **full star** needs every check, in this order: the last scan is read, not a vendor price, a good suffix (Uncommon) or not a bad one, enough suffix data, enough data (a sale value with Some evidence or better), at or under the % limit of the sale value, profit at or over the minimum, then not saturated (below), and evidence at or over the search's minimum. A vendor flip stars when the search allows them. Stars sort by profit, then the rest by % of resale. The tooltip uses the **default rule**: 70% of resale, 1g profit, Some evidence (change with `/qf opt`; a saved 60% from 0.4.0 moves to 70% once); Price check uses it only when no saved search would find the item.

**Saturation**: no star when there are too many copies listed (20 or more of this item + suffix, or more than 2; an item with no suffix may have as many as its sales in 7 days, up to 19; other suffixes of the item no longer count), it is flooded (1.25x its usual share of listings), supply is growing (1.5x in 2 days), prices are sliding (its low 10% under the usual low, this copy left out), too few days of supply history, or your own copy did not sell this week. Flooded, supply growing and prices sliding are measured over all suffixes of the item, each checked on the last scan's day and the scanned day before. With no scan in the last 3 days nothing gets a star and rows say "No recent scan". Gear and other items take the same checks. **Risky**: 2 or more flips of it and the typical (median) flip lost money, or under 20% of its listings sold (5 or more seen ending).

### The tooltip

Every item tooltip gets a **QuickFlips** block, each line only when it applies (You, and Your posts for gear, always show):

| Line | Shows |
|---|---|
| Fair value | the value and its evidence, or why there is none ("none yet: press Scan at the Auction House") |
| Resale | the sale value and where it comes from |
| Typical | the middle half of your suffix's values: one per similar item plus this item's listings (3+) |
| Listed / Your posts / Others sold / Mostly | gear: listings at your last scan or newer check, your sold, expired and cancelled posts (14 days), sales seen at your scans, and which layer the value mostly came from |
| At last scan / Sells | other items: listings at the last scan and sales seen (14 days) |
| Good buy up to | under the default rule, judged at the cheapest listed copy; over a Snipe row, under that search's rule and price; or `none: <reason>` (`none: no recent scan` with no scan in 3 days) |
| You | what you bought and sold it for, and how many you hold |
| Suffix | how this suffix usually lists against the item's other suffixes |
| Risky | in red, when its typical flip lost money or its listings rarely sell |
### Sell's suggested price

All prices count only listings with **your suffix** (for an item without a suffix, only this exact item's listings), and none goes below the floor: your break-even (cost + deposits already lost, divided by 1 - cut, rounded up) or vendor price + 1c, whichever is higher.

1. Start at **Your usual**.
2. With 3+ similar listings at 50%+ of fair: cap it at 1s under their 75th percentile; this cap never goes below fair value.
3. A same-suffix listing at 80%+ of fair at or under that: go 1s under the cheapest one.
4. If this exact item + suffix is listed: 1s under its cheapest instead of steps 2-3. A single identical listing above 1.25 x fair is ignored; two or more are always followed.

Without a fair value: 1s under the 75th percentile of 3+ similar listings, else 1s under the cheapest listing of the same item, else the floor ("set the price yourself").

When an item comes into view in In your bags with the AH open, Sell sends **one** search for it by itself (a nearby browse for gear with a known required level, else an item search), never for a stack, never twice within 60 s, never a queue. Post unlocks with the answer or after 5 s.

### The Ledger

Everything is an event in the saved log, replayed oldest first:

- **Buy**: when a purchase completes for an auction QuickFlips saw in an item search (its own or Blizzard's UI). Commodity buys are not captured.
- **Post**: when the server confirms the auction (from Sell, or from Blizzard's Sell tab, filled in from your auction list).
- **Sold, expired, cancelled**: when you open a mailbox, QuickFlips reads the **inbox headers only** (never opens, takes, returns or deletes mail). Each mail is booked once. A sold mail with no money left on it is skipped.
- Lots are first in, first out per full item name (suffix included): a post takes the oldest unposted lot, a sale closes the oldest posted one, an expiry puts it back.
- **Profit = money from the mail - what you paid - every deposit and cancel fee of that lot.** Items with no recorded buy are **farmed**: listed, but left out of profit totals. A lot held over 7 days or posted 3+ times is **stale**.
- On the "A buyer has been found" message it prints `Sold <item>, about +X profit` and shows an on-screen alert with a coin sound (an estimate; the mail is the record).

### Spending caps and login summary

Caps (Options > Spending caps, gold, 0 = off): **Daily** (today's logged buys, server day, plus this one) and **Per item** grey out Buy with `Over your daily cap (25g)` / `Over your item cap (25g)`; **Unsold stock** is a warning only. Caps only block QuickFlips' own Buy. At a fresh login (not a `/reload`) chat shows `Since yesterday: +X profit, N sold, M expired.`, money waiting in your mailbox, and stale lots.

## What it never does

- **One click or key press = at most one search or one AH action.** Scan, Next, a chip, a row click, Load more, Check now (Explore), Check listings now, Check this item now, Check nearby now, Check next and Refresh each send one request. Buy (Snipe's and Explore's), Post, Confirm post and Cancel each do one AH action, only from your click. Nothing is queued, repeated on a timer or sent on an event.
- **The one exception**: Sell's single automatic check when an item comes into view (above). It is a search, never a post.
- **Blizzard's frames are left alone**, but for one call: Shift-click fills Blizzard's search box (`SetSearchText`, only while its Auction House window is shown). QuickFlips never presses Blizzard's Search or Buy for you.
- It never opens, takes or deletes mail, never changes Blizzard's settings, and never buys or posts on its own.
- **No data leaves your PC.** It sends no chat or add-on messages; everything stays in your SavedVariables file.

Why: buying, posting and cancelling are protected actions the game only allows from your own input, and Blizzard's add-on rules do not allow add-ons that use the auction house for you. QuickFlips keeps every request tied to you.

## Commands, key binding and options

| Command | Does |
|---|---|
| `/qf` | Show or hide the panel (AH open) |
| `/qf scan` | Same as the Scan button |
| `/qf stats` | Data and scan summary lines, for bug reports (includes the saved-data size) |
| `/qf ledger` | Open or close the Ledger tab, also away from the AH |
| `/qf house F`, `G` or `auto` | Force the faction or goblin auction house model, or back to automatic |
| `/qf opt <name> <number>` | Set `defaultMaxPct` (0.7 = 70%), `defaultMinProfit` (copper, 10000 = 1g), `keepDays` (1+), `dailyCap`, `itemCap`, `tiedCap` (gold, 0 = off), `alert`, `dealChat`, `loginSummary` (1 on, 0 off) |
| `/qf help` | The list (any unknown word prints it too) |

**Key binding**: Esc > Options > Keybindings > **AddOns** > QuickFlips > **Next saved search** (or type `Next saved search` in the Options search box).

| Options page (gear) | Values | Default |
|---|---|---|
| Size | 100% / 115% / 130% (sizes that do not fit your screen are greyed) | 100% |
| Dock beside the Auction House | on / off (a panel too wide to dock floats; drag it anywhere) | on |
| New posts last (Sell) | 2 h / 8 h / 24 h | 8 h |
| Similar items: required level within | 1-10 (each saved search keeps its own) | 3 |
| Play a sound for new deals | on / off (also the sale coin sound) | on |
| New-deal line in chat, Sale alert on screen, Login summary in chat | on / off each | on |
| Spending caps: Daily, Per item, Unsold stock | gold, 0 = off | off |

## Saved data

- File: `World of Warcraft\_forever_\WTF\Account\<your account>\SavedVariables\QuickFlips.lua` (variable `QuickFlipsDB`), written by the game when you log out or `/reload`.
- **Per account**: every character, realm and faction on the account shares one file. Prices are kept separately for the **faction AH (F)** and the **goblin AH (G)**; the house is chosen automatically by your map (Tanaris, Stranglethorn Vale or Winterspring = goblin: Gadgetzan, Booty Bay, Everlook), or forced with `/qf house`. Both houses share the scan cooldown. The Ledger is one list for the whole account.
- Not per realm: two realms or both factions mix their prices and Ledger.
- It also keeps the last 20 auction mail headers (with their invoice details, which name the other player) for troubleshooting: don't post the file publicly.
- Sales seen are kept 14 days per item + suffix, trimmed to about 0.65 MB per auction house at each daily upkeep (a day's new sales add to it until the next); the oldest days go first.
- Size: a few MB; the Ledger log is never trimmed and grows with use. `/qf stats` prints the current size.

## Limits and known issues

- Forever only. Best on an English client: elsewhere Snipe rows may wait for item names, Totals by item can split one item into several rows, and languages that put the suffix before the name get no suffix prices.
- Only the item kinds listed under [Scans](#scans-and-saved-data) are priced. Stackable goods (commodities) are left to Blizzard's own Buy and Sell tabs, and their buys are not in the Ledger.
- Sales seen at scans are an estimate: a sale and a relist in the same group between two scans counts as none, and long gaps between scans see fewer sales.
- The AH cut (5% / 15%), deposit rates (5/20/60%, x5 goblin) and goblin zones are QuickFlips' assumptions, not read from the game.
- Listings only count from a scan of today or the 2 server days before (or a live check of the last 3 days); without one, gear is priced from recent sales and your own posts only, usually Thin or not at all. Explore and Price check say so when the scan is too old.
- Flooded, supply growing, prices sliding and the supply history are measured over all suffixes of an item: no history is kept per suffix. Price check's "usually about" crowding and the flooded check are two measures and can disagree.
- A check that found no listing of a suffix is not saved. If it asked for that suffix only, "none by others (checked ...)" lasts until your next pick of any item or suffix, Enter on the same item and suffix included (a typed price keeps it); then, and after a reload, the earlier prices (an older check's or the scan's) show until the next scan. If it asked every listing (Any suffix, or a suffix QuickFlips has not met yet), the none stays through every pick until the next scan or a reload. A check that found listings is kept with its prices until the next scan.
- Sales seen are paced over the days your scans saw sales, not the item's own days on sale.
- Sales are booked from the money on the mail as the client reports it. Mail emptied before QuickFlips read it (for example on a PC without it) is not booked.

## Troubleshooting

| Problem | Try |
|---|---|
| Panel or AddOns entry missing | Check `AddOns\QuickFlips\QuickFlips.toc` exists (not a doubled folder), restart the game fully, tick QuickFlips under AddOns. The panel only opens with the Auction House; use the **QuickFlips** button above the AH or `/qf`. |
| "Out of date" in the AddOns list | The add-on was built for an older game version. On the character screen click **AddOns** (bottom left), tick **Load out of date AddOns** (top right of that window) and make sure QuickFlips is ticked; it usually still works. Check [Releases](https://github.com/khaleelyounis/quickflips/releases) for a newer zip, and report it if it breaks. |
| No fair value / "No price" | Press Scan. Without a scan from the last 3 server days gear is priced from sales only, often not at all. Items outside the scanned kinds never get one. The reason is shown, for example "nothing of the Knight in 3 days". |
| Scan button greyed | It needs the AH open, no scan running and the 15 min cooldown over (`Next scan in M:SS`). |
| Buy greyed | Check the row again (Buy lasts 120 s), check your gold and your spending caps. |
| "Interface action failed because of an AddOn" | Blizzard refused a call. QuickFlips does AH actions only from your click, so note what you clicked, `/reload`, and report it. |
| Lua errors | In the chat box (Enter, type, Enter) type `/console scriptErrors 1` so errors pop up; `/console scriptErrors 0` turns that off again. Send the error text, your QuickFlips version (first line of `Interface\AddOns\QuickFlips\README.txt`), what you were doing, and the output of `/qf stats` (counts only, no character names) to whoever gave you the add-on, or open an [Issue](https://github.com/khaleelyounis/quickflips/issues). |

## For developers

| Path | What |
|---|---|
| `QuickFlips/` | The add-on: what the zip ships. `Core.lua` and `Ledger.lua` are pure Lua (models, maths); `Data.lua` (saved data, tooltip, `/qf`), `Scan.lua`, `Sniper.lua`, `Mail.lua`, `UI.lua` (panel, Snipe, Options), `ExploreUI.lua`, `PriceUI.lua`, `SellUI.lua`, `LedgerUI.lua`; `README.txt`, `LICENSE.txt`, `Bindings.xml`, `Media/` |
| `QuickFlipsProbe/` | A dev-only probe add-on for checking client APIs (`/qfp`); never shipped. Checklist in `docs/PROBE.md` |
| `docs/` | Internal build specs (`*_SPEC.md`) and in-game test checklists (`*_TEST.md`) per phase |
| `tests/` | `run.lua` (pure Core/Ledger tests), `glue_*_test.lua` (the real add-on files in a mock WoW), `fixtures/`, `tools/`, `layout_preview.lua` |
| `package.ps1` | Builds `dist/QuickFlips-<version>.zip` from the committed `QuickFlips/` folder |
| `release.ps1` | Tests, zips, tags, pushes and publishes a GitHub Release |
| `CHANGELOG.md` | One section per version; the release notes come from it |

**Tests** need Lua 5.1. From the repo root:

```
lua5.1 tests/run.lua
lua5.1 tests/glue_data_scan_test.lua     # and every other tests/glue_*_test.lua
```

Each prints its counts and exits 1 on any failure. In PowerShell: `Get-ChildItem tests\glue_*_test.lua | ForEach-Object { lua5.1 "tests\$($_.Name)" }`.

**Layout lint**: `lua5.1 tests/layout_preview.lua <outDir>` renders the panel's states to SVG files plus `lint.txt` (overlaps, truncated text, anything outside its frame) in `<outDir>`. It is a tool, not a test.

**Releasing** (Windows PowerShell 5.1, git, Lua 5.1 found via `$env:QF_LUA`, `lua5.1` on PATH or `$HOME\tools\lua51\lua5.1.exe`, and the GitHub CLI logged in with `gh auth login`):

1. Add a `## X.Y.Z - YYYY-MM-DD` section to `CHANGELOG.md` and commit everything on `main`.
2. `.\release.ps1 -DryRun` runs every check, all tests and builds the zip; nothing is committed, tagged, pushed or published.
3. `.\release.ps1 -Version X.Y.Z` sets the version in `QuickFlips.toc` and line 1 of `README.txt`, re-runs the tests, commits `Release X.Y.Z`, tags `vX.Y.Z`, pushes, and publishes the release with the zip as `QuickFlips.zip` (so the permanent download link always gets the newest) and the CHANGELOG section as notes. It then prints a message to paste to friends. It is safe to run again after a failure. If scripts are blocked: `powershell -ExecutionPolicy Bypass -File .\release.ps1 ...`.

**Line endings**: `.gitattributes` stores text as LF and the zip is built with `git archive`, so it is LF only; `package.ps1` refuses a zip with CR bytes. Commit before packaging: the zip is built from `HEAD`.

## License

MIT. See [LICENSE](LICENSE) (the zip ships the same text as `QuickFlips/LICENSE.txt`).
