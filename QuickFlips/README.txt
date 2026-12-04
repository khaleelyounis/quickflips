QuickFlips 0.4.2
================

Newest version: https://github.com/khaleelyounis/quickflips/releases/latest/download/QuickFlips.zip
Full guide: https://github.com/khaleelyounis/quickflips

An auction house helper for flipping. A full scan of the Auction House learns
what items usually sell for (buyout listings of weapons, armor, recipes,
battle pets and miscellaneous items, Uncommon quality or better), then:
- adds Fair value, Resale and Good buy up to lines to item tooltips,
- Snipe: runs your saved searches one key press at a time, stars the
  listings priced well under what they resell for, and says why the others
  are not deals,
- Explore: steals in your whole last scan, backed by a real sale and checked
  for saturation, to buy right there, and search ideas to add to Snipe,
- Price check: type any item from your scans, pick its suffix and a price,
  and see whether it is a good buy; with one suffix picked it shows that
  suffix's resale, listings, sales and what blocks a buy; one click checks
  the live listings,
- Sell: shows the items in your bags one at a time with a suggested price
  and posts them,
- Ledger: books your buys and sales and shows your profit.

Made for World of Warcraft: Forever only (game version 1.60, Interface 16001).
It will not load on other WoW versions.

Made and tested on an English game client. On other languages most of it
works, but suffix items ("... of the Bear") are handled less well: Snipe rows
can wait for item names before they are judged, the Ledger's "Totals by item"
can split one item into several rows, and languages that put the suffix before
the item name get no suffix prices at all. The addon's own text is English.

Install
-------
1. Close the game.
2. Right-click the zip > Extract All, and when asked where, pick your AddOns
   folder. Check that AddOns\QuickFlips\QuickFlips.toc exists (not another
   QuickFlips folder inside QuickFlips).
   Where is it? In the Battle.net app pick World of Warcraft, click the gear
   next to Play, then Show in Explorer; open _forever_, Interface, AddOns.
   Usually: C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns
3. Start the game fully (not just /reload) the first time.
4. On the character screen, under AddOns, check that QuickFlips is enabled.

First steps
-----------
1. Open the Auction House. The QuickFlips panel opens beside it.
2. Press Scan and wait for "Scan done" in chat. QuickFlips allows one scan
   every 15 minutes. Listings only count from a scan of today or the 2 days
   before (server days); without one, gear is priced from recent sales only
   and often has no price, so scan again now and then.
3. Bind a key: Esc > Options > Keybindings > AddOns > QuickFlips >
   "Next saved search" (or type Next saved search in the Options search box).
4. Snipe: make a saved search with "+ New search", then press your key (or
   Next). Click a starred row to check it, then click Buy.
5. Explore: open it after a scan. Pick a steal and press Check now (1 search).
   When it says Ready to buy, press Buy: it buys that one listing. A steal
   costs at most 70% of its resale value (the At most box); the resale rests
   on that item's own copies and sales. Search ideas: Add to Snipe saves one.
6. Price check: type an item name, pick its suffix, type a price, press Enter.
   With a suffix picked and no price, it says what the item resells for and
   why a buy is or is not blocked, for that suffix.
7. Sell: check the suggested price for the item in view, click Post.
8. Ledger: open a mailbox now and then. Sales, expired and cancelled auctions
   are booked from your mail; buys and posts are booked when they happen.
9. Any item row: right-click opens it in Price check. Shift + left-click puts
   its name with its suffix in Blizzard's search box (Buy tab open); then
   press Blizzard's Search, which lists that suffix only. Neither sends
   anything.
Type /qf help in chat for the commands.

What it never does
------------------
- Every search, purchase, post or cancel is one click or key press of yours.
  Nothing is bought, posted or searched on its own (the one exception: when an
  item comes into view in Sell it sends one search for its prices, never a
  post).
- Nothing is sent anywhere. Your data stays on your computer in
  WTF\Account\<your account>\SavedVariables\QuickFlips.lua
- Data is per account and kept per auction house (faction or goblin), not per
  realm. If you play on two realms or both factions, their prices and your
  Ledger are mixed together.

Update
------
Get the newest zip from the link at the top. Close the game, delete the old
QuickFlips folder, unzip the new one in its place. Keep QuickFlips.lua in
SavedVariables: your prices and Ledger carry over. Step by step:
https://github.com/khaleelyounis/quickflips/blob/main/UPDATING.md

Uninstall
---------
Delete the QuickFlips folder from Interface\AddOns. To remove its data too,
delete QuickFlips.lua (and QuickFlips.lua.bak) from
WTF\Account\<your account>\SavedVariables.

License: MIT, see LICENSE.txt.
