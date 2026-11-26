# QuickFlips checklist (phase 6: Ideas, spending caps, alerts, login summary)

## Before you start
1. **Fully restart WoW** (exit to the desktop). Phase 6 adds new addon files (Ideas.lua, IdeasUI.lua), which only load on a full restart.
2. If `/console scriptErrors 1` is not still on, type it once.

## Checks (about 10 minutes, plus waiting for a sale)
| # | Where | Do this | Looks right if |
|---|---|---|---|
| 1 | logging in | Log in (the full restart counts) | one chat line: "Since yesterday: +X profit, N sold, M expired", plus the gold waiting in your mailbox at your last visit, and "N suggestions in Ideas" if there are any. A `/reload` does NOT print it again |
| 2 | at the AH | Click the **Ideas** tab | it is the fifth tab. "N suggestions", then cards with a coloured tag, a title, a grey reason and sometimes a button. With your data so far, expect a **STALE LOT** card (Commander's Leggings, posted 3 times) and a **FOCUS** card (which slot earns most per day held) |
| 3 | Ideas tab | Click the **X** on a card, then `/reload` and open Ideas again | the card stays gone (it comes back after 7 days, or sooner if its title changes) |
| 4 | Ideas tab | On a STALE LOT card, click **Open in Sell** | it switches to the Sell tab with that item picked (if it's in your bags) and sends no price check until you click |
| 5 | Ideas tab | If a REPEAT WINNER card shows, click **Create saved search** | the search editor opens with a new search for that item filled in. Nothing is sent; Save or Cancel as you like |
| 6 | anywhere | `/qf opt itemCap 1` | in Snipe, a deal over 1g shows a grey Buy reading "Over item cap (1g)". `/qf opt itemCap 0` turns it off |
| 7 | anywhere | `/qf opt dailyCap 5`, then `/qf opt tiedCap 50` | the Ideas tab shows the "Spent today" and "Gold tied up" bars (red at or over the cap). Snipe's status line says "gold tied up over cap" in red when you are over. Set both back to 0 to turn them off |
| 8 | Snipe tab | Press **Next** until a NEW deal shows | one chat line: "New deal: [item] for X (about +Y). Press <key> at the auction house." It is not repeated for the same listing |
| 9 | online, waiting | When one of your auctions sells | a large gold "Sold [item]" with "about +X profit" in the middle of the screen, fading after a few seconds, plus the chat line ending "Gold arrives by mail in ~60 min." |
| 10 | anywhere | `/qf opt alert 0`, `/qf opt dealChat 0`, `/qf opt loginSummary 0` | each turns off its alert, line or summary. Set them back to 1 to turn them on |

Notes:
- Most Ideas cards need more history: REPEAT WINNER needs 3 or more profitable flips of one item, FLOODED and TREND need several days of scans, GOBLIN AH needs scans at a goblin AH too, UNDERCUT needs your auctions checked in the Sell tab.
- The caps never change what a click does: they only grey out Buy before you click.

## When you're done
1. **`/reload`**.
2. Report back with any Lua error, a screenshot of the Ideas tab, and anything that looks off.
