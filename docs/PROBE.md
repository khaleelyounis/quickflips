# QuickFlipsProbe checklist (phase 0)

QuickFlipsProbe is a throwaway addon. For each check it prints a short line to chat and saves the details for the developer to read. It never buys, posts or searches on its own. The only purchase or post happens when **you** click its button, and buying is capped at 1 gold by default.

## Before you start
1. **Fully restart WoW Forever**, because new addon folders only appear after a restart.
2. On the character screen, open **AddOns**:
   - tick **QuickFlipsProbe**;
   - **untick Auctionator** and any other auction-house addon for this session, because their own searches would mix into the results;
   - ignore QuickFlips if it is listed (it does nothing yet).
3. Log in. Chat should say `QuickFlipsProbe P1 boot #1`.
4. Type `/console scriptErrors 1` once, so Lua errors pop up.

QuickFlipsProbe's button appears near the bottom-middle of the screen. Move it with a **right-click drag**. A left click is what buys or posts.

## Checks (about 30–45 minutes)
| # | Where | Do this | Looks right if |
|---|---|---|---|
| P1 | anywhere | `/reload`, then log out to the character screen and back in, then fully exit and restart the game | the boot number goes up by one each time (#2, #3, #4) and "filler 1024 rows" stays |
| P2 | anywhere | `/qfp env` | prints build, realm, map |
| P3 | **at the AH, with it open** | `/qfp api` | prints `copperValues=…` and a list of missing functions (may say none) |
| P4 | at the AH | Click Blizzard's **Search** button about 15 times quickly | nothing to see; it's logged |
| P5 | at the AH | `/qfp rep` **once**, then wait about 20 s (it refuses a second run for 15 minutes) | "N rows after Xs …" |
| P6/P7 | at the AH | Post a cheap **non-stacking gear item** (not cloth/herbs) with Blizzard's Sell tab, priced **at or below** the current lowest. Then in the Buy tab, search for that item and open it again every ~5 seconds for a minute | chat says "your auction id … created" |
| P8 buy | at the AH | In the Buy tab, open a **cheap gear item** (under 1g). Type `/qfp arm`, then click QuickFlipsProbe's button **once**. Allow more with `/qfp arm 500` (500 silver) | you buy exactly one item; the button disappears |
| P8 post | at the AH | `/qfp bags` lists postable items with bag/slot. Pick a cheap non-stacking gear item: `/qfp post <bag> <slot> <silver>`, then click QuickFlipsProbe's button. If it changes to "Confirm post", click it again. **If Blizzard's own confirm box pops up, press Cancel on it** and use QuickFlipsProbe's button | the item is posted at the shortest duration |
| P9 | anywhere, after opening in the Buy tab a gear item whose look you **don't** own yet (no `/reload` in between) | `/qfp tmog` | prints appearance and collected values |
| P10 | **at a mailbox**, ideally with sold / won / expired / cancelled auction mail waiting. **Don't open those mails first** | `/qfp mail` | "N mails shown of M" |
| P11 | anywhere, ideally carrying an "of the Bear"-style item | `/qfp links` | "logged N bag links" |
| P12 | **at the AH** | `/qfp dep <bag> <slot>` for one gear item | prints the deposit for each of the three durations |

## When you're done
1. `/qfp status` shows the counts for each check.
2. **`/reload`**, which writes the file to disk.
3. Tell the developer it's done. The developer reads `_forever_\WTF\Account\<account>\SavedVariables\QuickFlipsProbe.lua` read-only.

You can do this over several sittings:
- The last 20 results of each check are kept until `/qfp clear`.
- The passive search and throttle log keeps only the last 4000 entries.
- Auction-house mail (P10) only becomes useful once something you posted has sold, expired, or been cancelled. Doing P10 a day later is fine.

## P13: clean retest of buy, post and cancel (added after P8 was blocked)
P8's button greyed itself out and wrapped the purchase in an error catcher before buying, and Forever is reported to block both. P13 uses a second button (a little above the first) whose click makes the purchase call first, before anything else.

| # | Where | Do this | What it tells us |
|---|---|---|---|
| P13 buy | at the AH, Buy tab | Open a cheap gear item (under 1g, not yours). `/qfp arm13`, then left-click the **[P13 bare]** button once | "purchase completed" = QuickFlips can have its own Buy button. "BLOCKED" = it can't |
| P13b | same | Open another cheap item, `/qfp arm13 100 disable`, then click once | blocked here but not in P13 = greying the button first was the culprit |
| P13c | same | Open another cheap item, `/qfp arm13 100 pcall`, then click once | blocked here but not in P13 = the error catcher was the culprit |
| P13d | same | Open another cheap item, `/qfp arm13 100 log`, then click once | blocked here but not in P13 = writing a log entry before the purchase was the culprit |
| P13 post | at the AH | `/qfp bags`, then `/qfp post13 <bag> <slot> <silver>` for a cheap gear item. Click once, and again if it says "Confirm" (it unlocks after 1 second). **If Blizzard's own confirm box pops up, press Cancel on it** | "post completed" = QuickFlips can have its own Post button |
| P13 cancel | at the AH | `/qfp owned` lists your auctions with numbers. `/qfp cancel13 <number>` on a cheap one, click once | "cancel completed" = QuickFlips can have its own Cancel button |
