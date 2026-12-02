# Updating QuickFlips

## Where the newest version is

- Download: **[QuickFlips.zip](https://github.com/khaleelyounis/quickflips/releases/latest/download/QuickFlips.zip)**. This link always gives the newest version.
- What changed, and every older version: the [Releases page](https://github.com/khaleelyounis/quickflips/releases).
- Optional: to be told when a new version comes out, sign in to GitHub, open the [QuickFlips page](https://github.com/khaleelyounis/quickflips) and click **Watch > Custom > Releases > Apply**.

## Which version you have

Open `World of Warcraft\_forever_\Interface\AddOns\QuickFlips\README.txt`: the first line says it, for example `QuickFlips 0.3.0`. (The `## Version:` line in `QuickFlips.toc` says the same.) The add-on does not show its version in game.

## Update steps

1. Close World of Warcraft completely.
2. Download [QuickFlips.zip](https://github.com/khaleelyounis/quickflips/releases/latest/download/QuickFlips.zip).
3. Go to `World of Warcraft\_forever_\Interface\AddOns` and delete the old `QuickFlips` folder.
4. Right-click the zip > **Extract All** > Extract. You get a `QuickFlips` folder with another `QuickFlips` folder inside.
5. Drag the **inner** `QuickFlips` folder into `AddOns`. Check: `AddOns\QuickFlips\QuickFlips.toc` exists (not `AddOns\QuickFlips\QuickFlips\...`).
6. Start the game. On the character screen, **AddOns** should still show QuickFlips ticked.

## Your data carries over

Your prices, saved searches, options and Ledger are not in the add-on folder. They are in

`World of Warcraft\_forever_\WTF\Account\<your account>\SavedVariables\QuickFlips.lua`

Updating never touches that file. Do not delete it unless you want to start from zero.

Optional backup before updating: with the game closed, copy `QuickFlips.lua` from that folder to somewhere safe (your Desktop, for example). To restore it, close the game and copy it back.

## Going back to an older version

If a new version gives you trouble:

1. Open the [Releases page](https://github.com/khaleelyounis/quickflips/releases) and find the version you had.
2. Under **Assets**, download its `QuickFlips.zip`.
3. Install it with the update steps above.

A newer version may have changed your saved data in a way an older one does not expect. If the older version shows errors, close the game, put your backup of `QuickFlips.lua` back, and tell whoever gave you the add-on.

## Something broke

1. Type `/console scriptErrors 1` in chat once, so Lua errors pop up on screen.
2. Do again what went wrong.
3. Send these to whoever gave you the add-on:
   - the error text (copy it from the error window, or take a screenshot),
   - your version (first line of `Interface\AddOns\QuickFlips\README.txt`),
   - what you were doing (which tab, which button),
   - the lines `/qf stats` prints in chat.
