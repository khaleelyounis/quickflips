# QuickFlips checklist (Explore)

In QuickFlips 0.3.0 the Ideas tab is now **Explore** (the Market tab became Price check, which has its own checklist, `docs/V2_PHASE4_TEST.md`): a flip finder over your whole last scan. It lists every item + suffix whose cheapest listing sits well under what it usually sells for, groups them by type, slot, quality and level (most profit first), marks the ones your saved searches would never find ("Not in your searches"), and shows price gaps and the groups that sell fastest. Everything in Explore reads your saved scan and sends nothing, except three buttons: **Snipe it** (1 search), **Search in Snipe** (1 search) and **Scan now** (1 scan). The fair value is the same one Sell, Snipe and the tooltip show.

## Before you start
1. Type `/console scriptErrors 1` once, so any Lua error shows on screen.
2. Your Next key is written below as **F6**. If you bound another key, use that one.
3. Keep the screenshot key handy (Print Screen). Screenshots land in your `Screenshots` folder.
4. Do a full **Scan** first (or have one from the last 3 hours). For step 18 you need a second scan a few hours after the first.
5. Keep your saved searches as they are (Plate and the others). Step 14 makes one more; you can delete it after.

Every step sends nothing to the server except the click it names.

## Checks (about 30 minutes)
| # | Where | Do this | Looks right if (write down what the step asks for) |
|---|---|---|---|
| 1 | login | Log in (not a /reload) with the login summary on | the "Since yesterday" line as before; no line about Ideas or suggestions; if you hold stale lots: "N stale lots in Ledger > Unsold: held over a week or posted 3 times." |
| 2 | at the AH | Open the AH, look at the bottom tabs (nothing sent) | the tabs read Snipe, **Explore**, Price check, Sell, Ledger; no tab reads Ideas or Market |
| 3 | Explore | Click **Explore** (nothing sent) | the top line reads "Reading your last scan: N% (X of Y items). Sends nothing." and climbs; the game stays smooth (no stutter, no freeze); within about 10 seconds the views fill. **Write down** about how many seconds it took. **Screenshot 1** when it is done |
| 4 | Explore | Look at **Where the flips are** (nothing sent) | the top line reads "Ideas found in your last scan of N listings: ..." with your scan's count; groups like "Plate legs · Uncommon · req. 50-54" with "Best: <item> at N% of fair, +Xg", a count and "about, in total"; sorted by total profit, largest first; groups your searches miss carry a blue **Not in your searches** (or "N not in your searches") |
| 5 | Explore | Hover a **Not in your searches** badge (nothing sent) | it names your closest search and what it wants (for an off-suffix plate item: "your Plate search, which wants of the Champion, ..."); a group your Plate search does find has no badge |
| 6 | Explore | Click another group, then each preview row below (nothing sent) | the preview shows that group's best 3, the first selected; each row: name in its quality colour, price, the % chip, profit; the line under them starts "Underpriced = at most 60% of fair, 1g+ profit ..." |
| 7 | Explore | Click **Open all N >** (nothing sent), then **< All groups** | the list shows every idea of that group in Snipe's columns, the filter row shows the group chip; back, the groups as before |
| 8 | Explore | Click **Underpriced**, click a few rows (nothing sent) | every idea, best profit first; the detail strip shows the price ruler, "Fair value ..." with pips and its sources, and a sentence "N% of fair value, about +X profit after the 5% cut ..." ending with "None of your saved searches would find it." or "Your <search> search finds it too." **Screenshot 2** |
| 9 | Explore | Hover the item in an Underpriced row (nothing sent) | QuickFlips' own tooltip: the price at your last scan, Fair value and evidence, what it is mostly priced from; rows with 2 or more listed say "N listed by other sellers" and carry an amber **N listed** badge |
| 10 | Explore | In **Underpriced**, select an idea on an item that has several suffixes listed. Click **Snipe it** in the detail strip below the table (1 search) | the Snipe tab opens; a card on top reads "From Explore: <item>, <price> at your last scan. ..."; the status reads "Checking..." then the Buy button arms with **the idea's own suffix** in the name line (never another suffix of that item), or the status says "Sold out: someone bought it", or "Only other suffixes listed now". **Write down** which, and the suffix on the Buy line. **Screenshot 3**. Do not buy unless you want it (Buy is 1 purchase) |
| 11 | Snipe | Compare the detail strip's "Fair value" with the one Explore showed for that idea (nothing sent) | the same amount |
| 12 | Snipe | Click **< Explore** on the card (nothing sent) | back on Explore with the same view and selection |
| 13 | Explore | Change the filters one by one: Type Plate, Slot Legs, the quality button (it reads "Uncommon+") to Rare+, Req. 50 to 54 (Enter), Suffix (pick one), Min profit 3 (Enter), At most 70 (Enter) (nothing sent) | each change updates the lists at once, with no stutter; counts on the view buttons change; with nothing left: "No underpriced listings match these filters" and a suggestion. Put them back (Any, Uncommon+, empty, Any, 1, 60) |
| 14 | Explore | Set **Like** to your Plate search (nothing sent) | only ideas your Plate search would find stay (none of them has the Not in your searches badge); At most reads 70 (or your search's own limit) and Min profit its minimum. Then pick **Items you've flipped**: only items + suffixes you have sold before. Set Like back to **None** |
| 15 | Explore | On an Underpriced idea click **Save as search** (nothing sent) | the Snipe tab's search editor opens with that idea's type, slot, quality, required levels, suffix, At most and Min profit filled in, the status line "From Explore: check it, then Save. Nothing is kept until you do."; click **Cancel**: no new search chip. Do it again and click **Save**: one new chip. (Delete it after if you like) |
| 16 | Explore | Click **Price gaps** (nothing sent), click a row; if you like, click its **Snipe it** (1 search) and do not buy | rows "Buy all for / Relist at / Listings / Profit", each one item and one suffix; the detail reads like "2 of this item of the Monkey sit at ...; the next one is ..." with Buy 1, Buy 2, Next listing, Relist at, and "Buy 2 for X, relist each at Y: about +Z after the 5% cut and one lost deposit each." (If there are none: "No price gaps with these filters"). After Snipe it: Buy is ready for the cheapest listing of that suffix, or a status says why |
| 17 | Explore | Click **Sells fast** (nothing sent) | right after your first scan of the day: the card "Sells fast needs sales data ..."; once sales were seen: groups with "about N a day (M sales seen in D days)", a typical sale price and the cheapest at your last scan |
| 18 | Explore | After a second scan a few hours later (step 4 of Before you start), open Sells fast, pick a group and click **Search in Snipe** (1 search) | Snipe runs a search named "Sells fast: <group>" (it is not added to your chips); **F6** gets its next page if there is one, then your saved searches as usual |
| 19 | Explore | Press **Scan** in the header (1 scan) while Explore is open | when "Scan done" prints, Explore reads your scan again ("Reading your last scan ...") and refills; the listing count on its top line matches the header |
| 20 | Explore | Right after step 10's Snipe it answered (its answer also updates that item's live prices), come back to Explore (nothing sent) | no stutter and no "Reading your last scan" card: the old rows show at once and refresh within a moment (only that item's group is read again); that idea may move or go if its fair value changed |
| 21 | floating | Close the AH with the panel floating (`/qf ledger` opens it), click **Explore** (nothing sent) | Explore still lists and filters; Snipe it, Save as search, Search in Snipe and Scan now are greyed, their tooltip "Open the Auction House" |
| 22 | Options | Only if you spent under 299g today: write down your caps, then set Daily 300 and Per item 1 in Options (nothing sent). Then in Ledger hover the **In unsold stock** card (nothing sent) | the card's tooltip ends "Spent today: X of your 300g daily cap."; Options shows no new line. Back in Explore, Snipe it an idea priced over 1g (1 search): Buy reads "Over your item cap (1g)" and is greyed. Put your caps back |
| 23 | Ledger | Open Ledger (nothing sent) | the Unsold stock card still reads "N items · N stale" (and "of Xg cap" with an Unsold stock cap set); Unsold rows still carry **Stale** where they did |
| 24 | Options | Size 115% and 130% (if offered), open Explore at each (nothing sent) | nothing cut off or overlapping: the top line, the view buttons and "At most", the six filters (a long suffix such as "of the Physician" shows whole on the Suffix button), the group rows, the preview, the detail strip. **Screenshot 4** at the largest size. Set Size back |
| 25 | Explore | `/reload` while "Reading your last scan" is still climbing (right after a scan), then open Explore (nothing sent) | no error; it reads the scan again from the start; filters are back at their defaults |
| 26 | chat | Type `/qf stats` and `/qf help` (nothing sent) | no error; no mention of Ideas |
| 27 | any | Hover an item in your bags | the QuickFlips tooltip block is as before |

## Send back
- Screenshots 1-4.
- The seconds from step 3.
- Step 10: which of the three outcomes you saw, and the suffix on the Buy line (this is open check 6 for Explore: a search for an item answers every suffix).
- Anything that looked wrong, with its step number.

## Change log
- Revision 4: the merged 0.3.0 build with Price check: step 2 names all five tabs.
- Revision 3: the build (no step changed).
- Revision 2: step 3 progress words; step 10 names the detail strip's Snipe it; step 13 the quality button has no label; step 16 the gap's Snipe it; step 20 uses step 10's answer instead of a rare bag item; step 22 Spent today is on the Ledger card's tooltip and needs under 299g spent today; step 24 a long suffix.
