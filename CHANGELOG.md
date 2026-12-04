# Changelog

## 0.4.3 - 2026-12-04

- Price check for one suffix: pick a suffix of a gear item and the page is about that suffix. Resale is the headline, with its evidence and where it comes from (the suffix's last sale, its own sales, its next copy listed, or an estimate that says when it is borrowed); the Fair value shows in its hover. A new section, The suffix on this item, gives who else lists it and at what prices (and when that was seen or checked), the sales seen and yours with their pace, the sales left out for being under half the middle listing, how many of that suffix others list and how crowded the item is, and your own history with it. Other suffixes shrink to one line (how many are listed, from what price, their share of the estimate) with Pick another suffix. Any suffix, No suffix, goods and pets look as before.
- With no price typed, the verdict names what stands in the way, with its scope: "Blocked: too many copies listed: 5 (at most 2).", "Blocked: flooded (all suffixes).", or "Passes every check at resale ..."; its hover lists any other failing check. A lone listing with nothing else of its suffix to price it by says the estimate is borrowed.
- When a market check blocks one suffix (too many copies, flooded, supply growing, prices sliding, too little supply history or no recent scan, or your own copy did not sell), Price check still says what the rule's price math alone would pay, in grey under Resale: "Price math alone: up to about 2g 12s for 1g 00s profit (blocked: flooded (all suffixes))." It is for information only: Check listings now still gets Buy ready only at a Good buy up to.
- The suffix menu shows each suffix's listed count and cheapest price, and how many of it sold in 14 days with their middle price; the suffix with most sales comes first, and one that sold but is not listed now is in it.
- A one-suffix check stays: Check listings now on one suffix (and Explore's Check now, and a Snipe row's check) is kept in Price check's Listed row, "checked N min ago", until the next scan. Sell's one-suffix answers keep their prices the same way. A check that finds none is not saved.
- Too many copies counts this item + suffix only (20 or more, or more than 2; an item with no suffix may have as many as its sales in 7 days). Other suffixes of the item no longer block it, in Snipe stars, Explore steals, Price check and the tooltip's Good buy up to. Flooded, supply growing and prices sliding still measure the whole item and now say "(all suffixes)". On the Dec 03 scan, Explore's steals of named suffixes (Snipe stars) went from 5 to 8, with none lost; counting each suffix at its newest look (saved checks included), gear keys with a Good buy up to went from 67 to 216.
- Price check's one-suffix page: Risky's hover says it is measured over all suffixes when it is the sell-through reason (that figure counts every suffix). Snipe's Risky badge and the tooltip are unchanged.
- Price check's hovers are easier to read: each starts with what it is about and its value on the right ("Resale | 3g 35s"), then one fact per line with the label on the left and the value on the right, short gold headers over lists, and any explanation last in grey. Resale's hover lists what it could be, lowest first, with the one that set it in green and marked "used" ("Sales here, middle (3) | 3g 35s  used"), sales that cannot set it in grey after them (too few, or similar items' sales: "not here"), then Fair value, its evidence and what the estimate is built from, largest share first. Lists say their order (listings cheapest first, sales newest first), and money reads as on the page (no copper from 1g, whole gold from 100g). Check listings now's hover names the suffix Buy is made ready for when it asks every listing. Hovers in Snipe, Explore, Sell, the Ledger and the item tooltip are unchanged.
- The words changed: "too many listed" is now "too many copies" (long form "too many copies listed: 3 (at most 2)"); Explore and Snipe count "with too many copies listed".

## 0.4.2 - 2026-12-03

- Fixed: Check now in Explore said "Sold out: someone bought it" for gear that was still listed, and Check listings now in Price check and Check this item now in Sell found none of its listings. The auction house keys every item by its item level and suffix and the search asked for neither. Explore's Check now and Price check with a suffix picked now ask for that exact item level and suffix; Sell's Check this item now and Price check's Any suffix ask every listing of gear the way Blizzard's Sell tab does, and goods at their own item level. A suffix QuickFlips has not met yet in a Snipe search, Check nearby now or an item check (a scan teaches none) is asked the Sell tab's way too. An item with no suffix whose item level the game has not loaded yet says "Item info loading: press again" and sends nothing.
- Explore says how to buy a steal right there: Check now (1 search), then at Ready to buy press Buy (1 purchase).
- Search ideas: a card you saved with Add to Snipe (or a saved search with the card's own name) stays "In your searches", after a /reload too and after you edit or rename that search, sorts after the others (with 5 cards shown it can drop off past the 5th), and its Add to Snipe stays off, so it is never saved twice.
- Right-click any item row (Snipe, Explore, Ledger, Sell, Price check) to open it in Price check with its suffix. Sends nothing.
- Shift + left-click an item row to put its name with its suffix in Blizzard's search box while Blizzard's Buy tab is open, then press Blizzard's Search: it lists that suffix only. Sends nothing; Blizzard's own Buy works as before.

## 0.4.1 - 2026-12-03

- Resale now rests on the item's own copies and sales: the lower of its sales (once it has 3 or more in 14 days) and its next copy minus 1s, never above fair value counted without the copy being judged (with no price, the tooltip says "fair value ... without the cheapest copy" when that sets it and differs from the Fair value line, which counts that copy). A cheaper copy with another suffix, or the same suffix on a similar item, no longer pulls it down. Explore, Snipe stars, Price check and the tooltip all follow; Sell and the Ledger still use fair value.
- At most now defaults to 70% of resale (Explore's box, the default rule for the tooltip and Price check, and new saved searches). If yours was still at 0.4.0's 60%, it moves to 70% once; any other value and your saved searches keep their own %.
- Why: in the 19 hours after one scan, items sold for about 1.65x the old resale wherever another suffix or a similar item had set it (1.05x where the item's own copies or sales did), and buys at 70% of the new resale broke even or better on 83% of resold items.

## 0.4.0 - 2026-12-02

- Explore is rebuilt around two sections. Steals: listings to buy now in your whole last scan, every armor type and weapon, judged against what they resell for and the newest real sale of that item + suffix (or that suffix on similar items), in 14 days; with no sale, a steal is left out as too little data. Bad suffixes, Uncommon items without a good suffix (no suffix included), suffixes with too little data and vendor-price items are left out, and so is a saturated market: too many listed, flooded, supply growing, prices sliding, or your own copy did not sell this week; flooded, supply growing and prices sliding are each checked on the last scan's day and the scanned day before. "Show the ones left out" says why for each; with no steal, the closest three show with every reason.
- Buy right in Explore: Check now looks the listing up (1 search), then Buy buys it (1 purchase). Spending caps apply as in Snipe. A live price older than 2 minutes asks you to Check now again.
- Search ideas: up to 5 groups that sell across many items, at least as fast as the market, with bargains on 2+ days and no saturation; your flips only rank them. When none qualifies, the closest groups show with why. Add to Snipe saves one; Edit first opens the editor. Neither sends anything.
- One judge: Snipe stars, Price check and the tooltip's Good buy up to now use the same checks as Explore. A listing that fails says why instead of getting a star; Sell still prices by fair value. Snipe's columns are Resale and % resale, and the tooltip gains a Resale line.
- No more hollow stars: a deal on thin evidence is not a deal (Evidence at least offers Some and Solid; a search set to Thin reads as Some).
- With no full scan in the last 3 days, nothing gets a star or a Good buy up to: scan to judge the market again.
- Sales seen are kept for 14 days per item + suffix (was the 10 newest per item), trimmed to about 0.65 MB per auction house at each daily upkeep (a day's new sales add to it until the next). Sell's model is unchanged, but it now sees those extra sales, so its suggestion on busy items can move a little.
- The four old Explore views and their filters are gone, and so is Like; At most and Min profit stay. The old "Snipe it" button is now Check now + Buy, right in Explore; Save as search and Search in Snipe are now Add to Snipe / Edit first on a search idea.

## 0.3.1 - 2026-12-02

- Fixed: hovering a row in Explore > Underpriced could freeze the tab with a "stack overflow" Lua error.
- README.txt inside the zip names the download link for new versions.

## 0.3.0 - 2026-12-01

- New Price check tab (replaces Market): type any item from your scans, pick its suffix and a price, press Enter, and see the verdict, Good buy up to, the fair value and where it comes from, how much the price moves, how fast it sells, how crowded it is, what is listed and your own history with it.
- Check listings now in Price check sends one item search and readies Buy in Snipe on the cheapest listing of the suffix you picked (any suffix with Any suffix) while it still passes the rule.
- New Explore tab (replaces Ideas): the flips in your whole last scan, including ones your saved searches miss, in four views (Where the flips are, Underpriced, Price gaps, Sells fast) with filters and a Like shortcut.
- From Explore, Snipe it checks an idea live and gets Buy ready on its own suffix, Save as search opens the search editor already filled in, and Search in Snipe runs one search for it.
- Tabs are now Snipe, Explore, Price check, Sell and Ledger. Snipe's detail strip and Ledger rows open the item in Price check.
- The login summary counts stale lots and points to Ledger > Unsold; the Ledger card's tooltip shows what you spent today against your daily cap.
- Explore stays smooth when many item names load at once: it refreshes once per frame and keeps its saved-search matches up to date.
- After updating, run one Scan so Price check knows item names.

## 0.2.0 - 2026-12-01

- New look: one tabbed panel docked beside the Auction House or floating, in three sizes, with Options in the title bar and the scan's age in the header.
- Fair value for every item, even from the first scan: from similar items, the item's own listings and sales, with Solid, Some or Thin evidence. Suffix items ("... of the Bear") are priced for their own suffix, and every tab uses the same fair value.
- Snipe lists every result with the reason it is or is not a deal, a price ruler, a Risky badge, and an "N listed" warning when several identical items are already for sale. The search editor gains suffix checkboxes, armor type and slot filters, and Tab between fields.
- New Sell tab: one item at a time with a suggested price (1s under the cheapest identical listing, never below break-even), fresh prices checked as each item comes up, Post all copies in one click, and your auctions with Cancel.
- New Ledger tab: buys booked as you make them, and sales, expired auctions and cancel fees booked from your auction mail, with sold flips, unsold items, totals by item and CSV export. A chat line and an on-screen alert when something sells.
- Market and Ideas tabs (later replaced in 0.3.0), daily and per-item spending caps that grey out Buy, an unsold-stock cap that warns, and a short summary at first login.
- Scans remember the last scan, so sales are spotted even after a /reload; price history is stored more compactly.
- First-run hints: empty views tell you to Scan first (empty Ledger views say what to do next, and Snipe's start card updates as soon as a scan finishes), /qf help explains the options, and a README and MIT license ship in the addon folder.

## 0.1.0 - 2026-11-24

- First version, for World of Warcraft: Forever.
- Full Auction House scan (one every 15 minutes) that learns what items usually sell for and keeps a daily price history.
- Market value line on item tooltips.
- Snipe: saved searches run one key press at a time (with a bindable Next key), listings priced well under market value are marked, and Buy is one click.
- The QuickFlips panel docks beside the Auction House.
- Your purchases are recorded quietly in the background.
- /qf chat commands.
