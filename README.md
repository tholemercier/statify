# Statify

A World of Warcraft addon. Tell it how much haste, crit, versatility and mastery you want, and it finds the gear to get there.

It compares the gear of the season and shows up to 8 combinations, the best one first.

## Install

1. Click **Code**, then **Download ZIP**, and unpack the file.
2. Rename the folder that contains `Statify.toc` to `Statify`.
3. Move that folder to `World of Warcraft\_retail_\Interface\AddOns`.
4. Restart the game.

## How to use it

1. Type `/statify`, or click Statify in the addon menu at the minimap.
2. Give each stat a rule, as rating or percent: at least, at least then stop, between, around, no more than, as much as possible, or as little as possible. Then put the stats in order of importance.
3. Choose the gear level (for example Hero 6/6 or Myth 6/6) and where the gear comes from: Mythic+, raid or both.
4. Choose what else counts: flask, food, ring enchants, gems, added sockets and weapon oil.
5. Press **Find the best gear**.

## What it can do

- **Choose items yourself:** click a slot and type part of a name. You can keep an item you wear, pick crafted gear from R1 to R5, or fix your trinkets. Statify plans the rest around them.
- **Gems and enchants:** they are listed under each item, including one unique Eversong Diamond.
- **Saved setups:** save your settings under a name, or share them as a text that others can paste.
- **Your other characters:** a character joins the list when you log in with it for the first time. After that you can plan its gear from any of your characters.
- **Loot and bonus rolls:** one window lists all dungeons, or all raid bosses, with the items on your list that drop there. It shows which ones you have, which are missing, and whether a bonus roll can still give them. It also opens by itself after a Mythic+ run or a raid boss. You can turn that off.
- **Quiet during fights:** searching, drawing and reading all wait until the fight is over.

## Good to know

- Statify only compares stats. It does not simulate damage or healing, and trinket effects are not counted.
- Season 2 data comes from game version 12.1.7. Season 3 data comes from the public test realm, so it can still change.
- All classes and specializations are included. So far it has only been tested in the game with a Holy Paladin on a French client.
- The windows are in English. Items, dungeons, raids and bosses are named in your game language. What is new in Season 3 stays in English until the game has it.

## Commands

- `/statify` opens the main window
- `/statify loot` opens loot and bonus rolls
- `/statify check` compares Statify's numbers with the game
- `/statify reset` starts over

## Found a problem?

Please open an issue and include the text from `/statify check`. It lists your gear and stats, but not your name.

## License

Statify is free to use, change and share under the [MIT License](LICENSE.txt).

*I designed Statify and test it in the game. The code was written by the AI assistant Claude.*
