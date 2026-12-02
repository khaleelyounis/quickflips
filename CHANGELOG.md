# Changelog

## 0.4.0 - 2026-12-02

- Explore is rebuilt around two sections. Steals: listings to buy now, judged against what they resell for (recent sales, else the next copy or a better suffix of the same item), so a bad suffix at the item's cheapest price is no longer shown as a deal. Bad suffixes, average suffixes on Uncommon items (their steals need a good suffix), suffixes with too little data, vendor-price items and flooded items are left out, and "Show the ones left out" says why for each. When no sale stands behind a resale value, it says so.
- Buy right in Explore: Check now looks the listing up (1 search), then Buy buys it (1 purchase). Spending caps apply as in Snipe. A live price older than 2 minutes asks you to Check now again.
- Search ideas: up to 5 saved searches backed by your own flips and today's steals, each with a one-line reason and a Flooded warning when supply is high. Add to Snipe saves one; Edit first opens the editor. Neither sends anything.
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
