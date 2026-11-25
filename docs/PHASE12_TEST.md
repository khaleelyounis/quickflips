# QuickFlips checklist (phases 1 and 2)

This is the first in-game test of QuickFlips itself: market data from full scans, tooltips, saved searches, the Next key and the Buy button. QuickFlips never buys, posts or searches on its own:
- every search runs only when **you** press the Next key, click a deal or click Scan;
- every purchase runs only when **you** click its Buy button.

## Before you start
1. **Fully restart WoW Forever** (exit to the desktop, then start it again). New addon files and key bindings only load on a full restart, not on `/reload`.
2. On the character screen, open **AddOns**:
   - tick **QuickFlips**;
   - untick **QuickFlipsProbe**, because its job is done;
   - **Auctionator** no longer has to be off, but untick it for this first test. Its own full scan shares the server's 15-minute scan cooldown, and its searches would mix into what you see.
3. Log in, then type `/console scriptErrors 1` once, so any Lua error pops up instead of failing silently.

Market values need history. One scan gives one day of data, and a "deal" needs at least two days (or recent sales seen by two scans 15–30 minutes apart). On day one, expect few or no deals except vendor flips. That is normal, and step 10 explains what to do.

## Checks (about 30 minutes)
| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | anywhere | `/qf help` | five lines, each starting with a gold **QuickFlips** |
| 2 | **open the AH** | Look to the right of the Auction House window | a **QuickFlips** panel sits against the AH's right edge, with "Faction AH · 5% cut" and "Scan ready" at the top. A small **QuickFlips** button sits just above the AH's top-right corner; clicking it hides and shows the panel. Closing the AH hides both |
| 3 | at the AH | Click **Scan** once (or type `/qf scan`). **Keep the AH open** until it finishes | chat says "Scanning… (data arrives in about 15 s)", then within about a minute "Scan done: N listings, K items, M skipped". The game must not freeze; a few small hitches are OK. The Scan button then greys out and the header counts down "Next scan in 14:xx"; `/qf scan` refuses with the time left |
| 4 | anywhere | `/qf stats` | "faction AH N items, goblin AH 0 items, X log events" and "last scan: 0 min ago, …" |
| 5 | anywhere | `/qf opt minDays 1` (for today only), then hover a green or blue weapon or armour piece in your bags or in Blizzard's Browse list | the tooltip ends with a gold **QuickFlips** block: "Market value (M)", "Listed · sell-through" and "Max buy (30% return)", for items the scan saw. Items not on the AH show nothing |
| 6 | at the AH | In the panel, click **New**. Name: `Test greens`. Max % market: `60`. Min profit (g): `1`. Tick **Armor** and **Weapon** and leave the other boxes as they are (Uncommon, Rare, Epic, Flag vendor flips, Sound and Include in rotation start ticked). Click **Save**. Then select it, click **Edit**, change Min profit to `2`, and Save again. Click **Delete**, then **Cancel** in the small box | the search appears in the left list, the edit sticks, and Delete asks in QuickFlips' own small box (not a Blizzard popup) |
| 7 | anywhere | **Esc → Options → Keybindings**. Type `Next saved search` in the Options search box (or scroll to the **AddOns** section near the bottom). Bind a free key, for example **F5** | at the AH, the panel's footer says "Next search key: F5" |
| 8 | at the AH | Press **F5** once, wait a second, press it again. Then press it 5 times as fast as you can | the footer shows "Test greens · searching...", then "Test greens · N deals". Blizzard's Browse list may show the same results; that is normal. Fast presses sometimes show "busy, press again", and nothing is queued. New deals get a green **NEW** badge, the raid-warning sound and one chat line. The game does not stutter when results arrive |
| 9 | at the AH | Click **Next search** (the button) once | same as F5 |
| 10 | at the AH, **only if a deal is listed** | Click a deal row | the footer says "loading listing..." then "listing ready", and the Buy button reads "Buy <item> for <price>". "no buyable listing" means only you or your other characters were selling it; "price went up, no longer a deal" means someone bought the cheap one first. With no deals today, skip steps 10 and 11 and repeat steps 3 and 8–11 tomorrow after a new scan, with `/qf opt minDays 2` |
| 11 | at the AH | If the price is small (ideally under 1g), click **Buy** **once** | you get exactly one item: the button greys out ("Buying..."), chat says "Bought [item] for …", the deal leaves the list, and the item arrives by mail. The item's tooltip then shows "Your last buy". There is **no** "AddOn action blocked" or "Interface action failed" message |
| 12 | at the AH | Buy one cheap non-stacking item (a piece of gear) the normal way, in **Blizzard's Buy tab**. Then `/qf stats` | the log events number goes up by one: QuickFlips silently records buys made in Blizzard's UI too |

## When you're done
1. `/qf opt minDays 3` puts the market rule back to its normal three days.
2. **`/reload`**, which writes the saved data to disk.
3. Report back that it's done, and include:
   - any Lua error popup (the first few lines are enough);
   - whether the panel and its button sat in the right place the very first time you opened the AH;
   - the "Scan done" line, and whether the game froze during the scan;
   - whether you found the key binding, and under which heading;
   - whether Buy worked, or the exact message if it was blocked.

The check afterwards reads `_forever_\WTF\Account\<account>\SavedVariables\QuickFlips.lua` read-only.

Notes:
- Closing the AH during a scan cancels it ("scan aborted"), and the 15-minute wait still applies.
- If a scan says "scan failed: no data from the server within 60 s", another addon probably scanned in the last 15 minutes. Wait 15 minutes and try again.
- Buy greys out 2 minutes after you open a deal, so it never buys from a stale listing. Click the deal row again to refresh it.
