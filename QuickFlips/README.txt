QuickFlips 0.3.0
================

An auction house helper for flipping. It scans the whole Auction House to learn
what items usually sell for, then:
- adds a "Fair value" line to item tooltips,
- Snipe: runs your saved searches one key press at a time and stars the
  listings priced well under fair value,
- Explore: the flips in your whole last scan, including ones your saved
  searches miss,
- Price check: type any item from your scans, pick its suffix and a price,
  and see whether it is a good buy; one click checks the live listings,
- Sell: suggests a price for each item in your bags and posts it,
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
2. Unzip so the folder ends up as
   World of Warcraft\_forever_\Interface\AddOns\QuickFlips
   (inside it you should see QuickFlips.toc, not another QuickFlips folder).
3. Start the game fully (not just /reload) the first time.
4. On the character screen, under AddOns, check that QuickFlips is enabled.

First steps
-----------
1. Open the Auction House. The QuickFlips panel opens beside it.
2. Press Scan and wait for "Scan done" (about a minute). This prices every
   item. The server allows one scan every 15 minutes. Gear prices need a scan
   in the last 3 days, so scan again now and then.
3. Bind a key: Esc > Options > Key Bindings > QuickFlips > "Next saved search".
4. Snipe: make a saved search with "+ New search", then press your key (or
   Next). Click a starred row to check it, then click Buy.
5. Explore: open it after a scan to see underpriced listings across the whole
   Auction House; Snipe it checks one live.
6. Price check: type an item name, pick its suffix, type a price, press Enter.
7. Sell: pick an item from your bags, check the suggested price, click Post.
8. Ledger: open a mailbox now and then. Sales and expired auctions are booked
   from your mail.
Type /qf help in chat for the commands.

What it never does
------------------
- Every search, purchase, post or cancel is one click or key press of yours.
  Nothing is bought, posted or searched on its own (the one exception: when an
  item comes up in Sell it checks nearby prices once, a search, never a post).
- Nothing is sent anywhere. Your data stays on your computer in
  WTF\Account\<your account>\SavedVariables\QuickFlips.lua
- Data is per account and kept per auction house (faction or goblin), not per
  realm. If you play on two realms or both factions, their prices and your
  Ledger are mixed together.

Update
------
Close the game, delete the old QuickFlips folder, unzip the new one in its
place. Keep QuickFlips.lua in SavedVariables: your prices and Ledger carry over.

Uninstall
---------
Delete the QuickFlips folder from Interface\AddOns. To remove its data too,
delete QuickFlips.lua (and QuickFlips.lua.bak) from
WTF\Account\<your account>\SavedVariables.

License: MIT, see LICENSE.txt.
