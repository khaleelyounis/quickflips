# Updating QuickFlips

These are Windows steps. On a Mac, unzip with a double-click and put the `QuickFlips` folder in `World of Warcraft/_forever_/Interface/AddOns`.

## Where the newest version is

- Download: **[QuickFlips.zip](https://github.com/khaleelyounis/quickflips/releases/latest/download/QuickFlips.zip)**. This link always gives the newest version.
- What changed, and older versions: the [Releases page](https://github.com/khaleelyounis/quickflips/releases).
- Optional: to be told when a new version comes out, sign in to GitHub (a free account is fine), open the [QuickFlips page](https://github.com/khaleelyounis/quickflips) and click **Watch > Custom > Releases > Apply**.

## Which version you have

Open `World of Warcraft\_forever_\Interface\AddOns\QuickFlips\README.txt` in Notepad: the first line says it, for example `QuickFlips 0.3.0`. If it has no version line, open `QuickFlips.toc` in the same folder and read the `## Version:` line. The add-on does not show its version in game.

## Where the game folder is

In the Battle.net app pick World of Warcraft, click the gear next to Play, then **Show in Explorer**. Inside that folder open `_forever_`, then `Interface`, then `AddOns`. Usually it is `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns`. If Windows says "Destination Folder Access Denied" when you change something there, click Continue.

## Update steps

1. Close World of Warcraft completely (do not use `/reload` to update).
2. Back up your data: copy `QuickFlips.lua` from your SavedVariables folder (see below) to your Desktop.
3. Download [QuickFlips.zip](https://github.com/khaleelyounis/quickflips/releases/latest/download/QuickFlips.zip).
4. In `World of Warcraft\_forever_\Interface\AddOns`, delete the old `QuickFlips` folder (and any extra copy such as `QuickFlips (1)`).
5. Right-click the zip > **Extract All** > **Browse**, pick that AddOns folder, then **Extract**.
   Or extract anywhere: you get a folder named after the zip (for example `QuickFlips`) with a `QuickFlips` folder inside; drag the **inner** one into `AddOns`.
6. Check: `AddOns\QuickFlips\QuickFlips.toc` exists (not `AddOns\QuickFlips\QuickFlips\...`).
7. Start the game. On the character screen, **AddOns** should still show QuickFlips ticked. If it says "Out of date", tick **Load out of date AddOns** (top right of that window).

## Your data carries over

Your prices, saved searches, options and Ledger are not in the add-on folder. They are in

`World of Warcraft\_forever_\WTF\Account\<your account>\SavedVariables\QuickFlips.lua`

`<your account>` is the folder (a number or your login name) inside `WTF\Account` that has a `SavedVariables` folder; if there are several, use the one you play on. Updating never touches that file. Do not delete it unless you want to start from zero. To restore your backup, close the game and copy it back.

## Going back to an older version

If a new version gives you trouble:

1. Open the [Releases page](https://github.com/khaleelyounis/quickflips/releases) and find the version you had. Only versions listed there can be downloaded; if yours is not there, ask whoever gave you the add-on for that zip.
2. Under **Assets**, download its `QuickFlips.zip`.
3. Install it with the update steps above.

A newer version may have changed your saved data in a way an older one does not expect. If the older version shows errors, close the game and put your backup of `QuickFlips.lua` back. No backup? The game keeps `QuickFlips.lua.bak` next to it (the copy from before your last session): with the game closed, rename it to `QuickFlips.lua`.

## Something broke

1. In the game chat box (press Enter, type it, press Enter) type `/console scriptErrors 1`, so Lua errors pop up on screen.
2. Do again what went wrong.
3. Send these to whoever gave you the add-on, or open an Issue at https://github.com/khaleelyounis/quickflips/issues (New issue, paste the four items):
   - the error text (copy it from the error window, or take a screenshot),
   - your version (first line of `Interface\AddOns\QuickFlips\README.txt`),
   - what you were doing (which tab, which button),
   - the lines `/qf stats` prints in chat (counts only, no character names, so they are safe to paste).
4. When you are done, type `/console scriptErrors 0` to turn the popups off.

Do not post your `QuickFlips.lua` file publicly: it keeps your recent auction mails, which name other players.
