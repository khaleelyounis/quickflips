Superseded by docs/V31_TEST.md (0.4.0 ships Explore v3.1 and the one judge).

# QuickFlips checklist (Explore v3)

In QuickFlips 0.4.0 Explore has two sections. **Steals**: the listings in your whole last scan worth buying now to relist, each judged against what it resells for (its recent sales, else the next copy, a same-or-better suffix of the item or the same suffix on similar items, each minus 1s, never above fair value). Bad or unknown suffixes, average suffixes on Uncommon items, vendor-price items and flooded items are left out, and "Show the ones left out" says why for each. **Search ideas**: up to 5 searches worth adding to Snipe, from your own flips and the steals now. Everything in Explore reads your saved scan and sends nothing, except **Check now** (1 search), **Buy** (1 purchase) and **Scan now** (1 scan). Snipe, Price check, Sell and the tooltip still show fair value.

## Before you start
1. Type `/console scriptErrors 1` once, so any Lua error shows on screen.
2. Keep the screenshot key handy (Print Screen). Screenshots land in your `Screenshots` folder.
3. Do a full **Scan** first (or have one from the last 3 hours).
4. Keep your saved searches as they are (Plate and the others). Step 9 makes one more; you can delete it after.
5. Write down your spending caps (Options) before step 7: you put them back after.

Every step sends nothing to the server except the click it names.

## Checks (about 20 minutes)
| # | Where | Do this | Looks right if (write down what the step asks for) |
|---|---|---|---|
| 1 | Explore | After updating, open the AH and click **Explore** (nothing sent) | "Reading your last scan: N%. Sends nothing." climbs, then Steals shows (or the card "No steals in your last scan right now"); nothing in chat; the header's scan line is as before; the game stays smooth. **Write down** about how many seconds it took. **Screenshot 1** |
| 2 | Steals | Look down the rows; hover a few (nothing sent) | every Uncommon row has a good suffix (a Rare or Epic row: any suffix but a bad one); each row has a second line "Resale: ..." in plain words; no row at the vendor price; **Supply up** and **N listed** badges where shown, with plain tooltips |
| 3 | Steals | Click **Show the ones left out (N)**, scroll, hover the link (nothing sent) | a known trap is there with its reason, such as a bad suffix at the item's cheapest price ("Left out: a bad suffix for plate") or a flooded item ("Left out: flooded, 2.1x usual supply (N listed)"); the link's tooltip counts each reason. Click **Back to the steals** |
| 4 | Steals | Select a steal, click **Check now** once (1 search). Then wait 2 minutes without clicking | the status reads "Checking..." then "Ready to buy" and Buy reads "Buy · <price>" (or a status says why not: step 6); the AH's own list may flash. After 2 minutes Buy greys again and the status reads "Check now again: the live price is over 2 minutes old." **Screenshot 2** |
| 5 | Steals | Only if you want the item: **Check now** again, then **Buy** (1 search, then 1 purchase) | bought: chat "Bought ..."; the status reads "Bought for X. It is in your Ledger."; the row leaves Steals; Ledger > Bought shows it with that price |
| 6 | Steals | Check now a steal that sold since your scan (an older scan makes this likelier) (1 search) | "Sold out: someone bought it", "Sold out: next one isn't a deal" or "Not a steal at the live price" with its reason on a second line (for example "Its next copy now lists at 4g 90s."); Buy stays grey. **Write down** what you saw |
| 7 | Options | Set **Per item** below a steal's price (nothing sent), then Check now that steal (1 search) | Buy reads "Over your item cap (Xg)" and is greyed. Set Per item back, set **Daily** to a little over what you spent today, Check now again (1 search): "Over your daily cap (Xg)", greyed. Put your caps back |
| 8 | Search ideas | Click **Search ideas** (nothing sent) | at most 5 cards; cards your saved searches already cover (a Plate card with your Plate search) carry **In your searches** and come after the others; **Flooded** where shown; each card's lines read plainly ("164 flips in 7 days · 3g 78s typical profit · sells 7.3 per 100 listed (market 2.2)"). **Screenshot 3** |
| 9 | Search ideas | Click **Add to Snipe** on a card (nothing sent), then open Snipe; come back and click **Edit first** on another card, then **Cancel** (nothing sent) | the button reads "Saved" and the card says 'Saved "<name>" to Snipe. Sent nothing.'; Snipe has a new chip with the card's levels, quality and suffixes, and nothing was searched until you press. Edit first opens the editor prefilled; Cancel keeps no new chip |
| 10 | floating | Close the AH, `/qf ledger`, click **Explore** (nothing sent) | Steals, the left-out list and Search ideas all read; **Check now**, **Buy** and **Edit first** are greyed with "Open the Auction House" |
| 11 | Options | Size 100%, 115% and 130% (if offered), open Explore at each, both sections (nothing sent) | nothing overlaps or spills: the top line, Min profit and At most, the rows and their badges, the detail strip, the cards. **Screenshot 4** at the largest size. Set Size back |
| 12 | other tabs | Open Snipe, Price check and Sell; hover an item in your bags (nothing sent) | the fair values are the same as before this update (Explore's resale value shows only in Explore) |

## Send back
- Screenshots 1-4.
- The seconds from step 1.
- Step 6: which status you saw and its second line.
- Anything that looked wrong, with its step number.
