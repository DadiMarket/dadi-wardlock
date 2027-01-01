# Installation guide

This guide is for the owner of a FiveM server. It explains how to install wardlock, how to register the clothing for the first time, and what to do each time the clothing of the server changes.

**The most important rule:** wardlock has to register the clothing **before** the game build is updated or a clothing pack is added, removed or changed. A saved number only makes sense with the list of clothes that was in place when it was saved. See [If the clothes already changed](#if-the-clothes-already-changed).

## Requirements

| What | Notes |
| --- | --- |
| FiveM Legacy | FiveM for GTAV Enhanced is not supported. See [Supported platform](design.md#supported-platform) |
| [oxmysql](https://github.com/overextended/oxmysql) | wardlock uses it to read and write the database |
| MariaDB or MySQL | The database of the server. wardlock creates its own tables, which start with `wardlock_` |
| [illenium-appearance](https://github.com/iLLeniumStudios/illenium-appearance) 5.x or 6.x | The clothing system. Its folder can have another name. For qb-clothing, see [With qb-clothing](#with-qb-clothing) |

wardlock does not depend on any framework. It works on QBCore, Qbox, ESX and ox_core, through the tables of illenium-appearance.

The clothing of the server has to be the same one with which players saved their clothes. If you are going to change packs or update the game build, install wardlock first, finish the first registration, and change them after that.

## Install

1. **Download** `dadi-wardlock-<version>.zip` from the [releases](https://github.com/DadiMarket/dadi-wardlock/releases), and extract it in your `resources` folder. It has a folder named `dadi-wardlock`. You can rename it.
2. **Configure** `config.lua`:

   ```lua
   Config = {
     Debug = false,
     ClothingResource = "illenium-appearance", -- the name of the folder of illenium-appearance on your server
   }
   ```

3. **Start it** in `server.cfg`, after oxmysql and before illenium-appearance:

   ```cfg
   ensure oxmysql
   ensure dadi-wardlock
   ensure illenium-appearance
   ```

4. **Give the permission** of the [commands](commands.md) to your administrators:

   ```cfg
   add_ace group.admin command.wardlock allow
   ```

   Many servers already have `add_ace group.admin command allow`, which also covers it.

5. **Add two lines to the `fxmanifest.lua` of illenium-appearance.** wardlock never edits the files of illenium-appearance: these lines load two files of wardlock inside it.

   ```lua
   shared_scripts {
     "shared/config.lua",
     "@dadi-wardlock/illenium/outfits.lua", -- right after shared/config.lua
     -- the other files of illenium-appearance, without changes
   }

   server_scripts {
     -- the files of illenium-appearance, without changes
     "@dadi-wardlock/illenium/saves.lua", -- the last one
   }
   ```

   | Line | What it does |
   | --- | --- |
   | `illenium/outfits.lua` | Gives the [job outfits](presets.md#injection-in-illenium-appearance) of `Config.Outfits` the current numbers, without changing the file |
   | `illenium/saves.lua` | On 5.x, stops players from saving clothes while they are being corrected. See [Saves on 5.x](#saves-on-5x). On 6.x it does nothing |

   Write `dadi-wardlock` in both lines, also if you renamed the folder of wardlock.

6. **Restart the server.** In the console you should see:

   ```text
   [wardlock] started
   [wardlock] saves of illenium-appearance are blocked until wardlock allows them
   ```

   The second line comes from illenium-appearance 5.x, and means that `illenium/saves.lua` loaded. If it does not appear on 5.x, check the line in its `fxmanifest.lua`. A line that FiveM cannot load is only reported as `Failed to load script`, and then illenium-appearance saves without protection.

## Register the clothing for the first time

wardlock reads the clothing of the server from the game of a player, because the server cannot see it.

1. Start the server with the same packs and game build with which the clothes were saved.
2. An administrator joins the server. Without one, two players have to join, and send the same list. This is only needed for a list that changed, and the first one counts as changed: later, if the clothing did not change, any player who joins is enough.
3. The console says `[wardlock] clothing list 1 ready`, with the number of garments and the game build.
4. On 5.x, players can save clothes from that moment. Until then, they see a message that the clothes are being updated.

Run `wardlock status` in the console to see the list and the state of the saves. If the list does not arrive, `wardlock list` asks the players again.

This first list is the reference for everything that was saved before wardlock. Each later list gets the next number: 2, 3 and so on.

### If the clothes already changed

If packs were changed or the game build was updated before wardlock was installed, the saved numbers already point to other garments, and wardlock cannot know which ones.

Start the server with the previous game build and packs, **with the same database**, and register the clothing there. A separate test server with its own database does not help, because the list is stored in the database. Then go back to the current ones and restart: wardlock corrects the saved clothes.

It has to be done before wardlock registers the current clothing. Otherwise list 1 is the current clothing, and wardlock reads the old saved numbers as current ones.

If some players saved after the change and others before it, one list cannot be right for all of them. Those clothes have to be fixed by hand.

## Check the numbers of the configuration

The blacklist and the whitelist of illenium-appearance have clothing numbers written by hand. wardlock does not edit them. When the clothing changes, it says which ones point to another garment now:

- In the console, if something has to be fixed.
- In `reports/config.txt`, in the folder of wardlock, always.
- With the command `wardlock config`.

After you fix a file, write the number of the current list in it, outside `Config.Blacklist` or `Config.Whitelist`:

```lua
Config.WardlockList = 3
```

Without that line, wardlock reads the numbers of the file as the ones of list 1. What each line of the report means is in [The report](config-report.md#the-report).

The numbers in `shared/config.lua` of illenium-appearance are not checked. See the [limits](config-report.md#limits).

## When the clothing changes

Adding, removing or reordering packs, and updating the game build, change the numbers of the clothes. wardlock corrects the saved clothes by itself:

1. Stop the server, and make the change.
2. Start it. On 5.x, nobody can save clothes.
3. An administrator joins. The console says `clothing list N ready`.
4. wardlock corrects the saved clothes, the outfits of the players and the job outfits. The console shows a summary.
5. Saves open.

**Always restart the server after changing packs.** If packs are added while it runs, what is saved before the next list has the new numbers, and wardlock reads them as the old ones.

`wardlock dryrun` shows what a correction would change, without changing it. The list of each garment is saved in `reports/dry-run.txt`.

A garment that is no longer on the server keeps its saved value, so it comes back if its pack comes back.

### A pack that changed inside

If a pack has another number of garments, or one of them has another number of textures, wardlock **pauses** it: the saved clothes of that pack are not touched, and the other packs are corrected as usual. The console says what changed.

A change inside a pack that keeps the same number of garments and of textures is not detected, so the pack is not paused. A collection with a new name counts as a removed pack and a new one. On 5.x, the players who have clothes of that pack cannot save them until the pause ends.

`wardlock packs` shows the paused packs. A pause ends in two ways:

- **Put back the previous version of the pack**, and restart. It is resumed by itself.
- **Confirm it**, if every garment that was there is still in its place: the new ones were added at the end, the removed ones were the last ones, or a garment only has another number of textures.

  ```text
  wardlock confirm male my_pack yes
  ```

  The base game is `base_game`. Without `yes`, it only shows what changed. A confirmation cannot be undone.

If garments moved inside the pack, **do not confirm it**: players would get other garments. Put back its previous version, or add the new garments at the end. Details in [Paused packs](registry.md#paused-packs).

### Undo a correction

`wardlock undo` shows the corrections that can be undone, and `wardlock undo <name>` undoes that one and the ones newer than it. What a player saved after the correction is not touched.

To undo a correction in the right order:

1. Run `wardlock undo <name>`.
2. Stop the server.
3. Put back the packs and the game build of before.
4. Start it.

In another order, a restart after putting back the packs makes wardlock correct the clothes again before the undo. If you undo without putting them back, `wardlock migrate`, `wardlock list`, `wardlock confirm` and the next start correct the clothes again.

On 5.x, nobody can save clothes between the undo and the next correction.

Only the last finished correction can be undone. See [Undoing a correction](correction.md#undoing-a-correction).

## Job outfits and presets of other resources

**Job outfits of illenium-appearance** (`Config.Outfits`) are converted by the line of step 5. The file is not changed.

**A preset added later** has to say the list of its numbers, or wardlock reads them as the ones of list 1 and moves them again. Run `wardlock status` to see the current list, and write it in the preset:

```lua
{
  name = "New uniform",
  wardlock = 3,
  outfitData = { ["torso2"] = { item = 317, texture = 0 } },
  grades = { 0, 1 },
}
```

After editing an old preset by hand, all its numbers must be from the current list, and the mark too.

**Other job resources** that write uniforms in their own `config.lua` can call the export `convertPreset` before applying one. See [Exports for other resources](presets.md#exports-for-other-resources).

## Saves on 5.x

illenium-appearance 5.x only saves the number of each garment. Between a change of the clothing and the end of the correction, the new numbers are not known yet, and a save would mix numbers of two lists. For that reason, wardlock blocks the saves until the clothes are corrected. 6.x saves the pack of each garment, and is not blocked.

While they are blocked:

- Players cannot save clothes or outfits, buy in the clothing shops of illenium-appearance, or pay for them. They see a message that the clothes are being updated.
- A new character cannot save its clothes.
- The migration commands of illenium-appearance say that they worked, but nothing is saved. The console says it.

They usually stay blocked only until a player joins after a start. If the clothing changed, an administrator or two players are needed. If the correction fails, they stay blocked, and the console says why and how to try again.

**Opening them by hand.** `wardlock open yes` opens them until the next clothing list or restart. Clothes saved while the clothes are not corrected can become other garments later, and wardlock cannot fix them. Use it only if you know the clothing did not change.

### Other resources

**A clothing shop of another resource that charges by itself** is not stopped on 5.x: the player pays, and illenium-appearance does not save the clothes. The shop can ask wardlock first, on the server:

```lua
-- Only with illenium-appearance 5.x.
-- player: the ID that illenium-appearance uses for the player: citizenid on QBCore and Qbox,
-- identifier on ESX, charId on ox_core.
-- model, components and props: the clothes that will be saved, with the full lists, as illenium-appearance has them.
-- hair: only the number of the style, not the table of illenium-appearance.
local save = { player = player, model = model, components = components, props = props, hair = hair.style }
local ok, allowed = pcall(function() return exports["dadi-wardlock"]:canSave(save) end)
if not ok or not allowed then
  return -- do not charge: the clothes cannot be saved now
end
```

`canSave` answers `false` while saves are blocked, for a player with clothes of a paused pack, and for clothes that include a garment of a paused pack. With only `player`, the last case is not checked: a player with no clothes of a paused pack who buys a garment of one would pay, and the save would be refused.

Use it only on 5.x. On 6.x saves are not blocked, but `canSave` answers `false` until the clothing list is ready, so the shop would stop selling for no reason.

**Resources that write the clothes in the database by themselves**, without illenium-appearance, are not covered. What they save while the saves are blocked can get the wrong numbers.

### If the folder of wardlock is missing or renamed

- **Renamed:** it keeps working, without changing the lines of illenium-appearance. The manifest of wardlock has `provide 'dadi-wardlock'`. A resource that calls the exports by `dadi-wardlock` has to be restarted after wardlock restarts.
- **Stopped, or started after illenium-appearance:** illenium-appearance cannot ask wardlock, so it does not save or charge anything until wardlock starts.
- **Missing when illenium-appearance starts:** the console only says `Failed to load script @dadi-wardlock/illenium/saves.lua.`, illenium-appearance starts anyway, and **it saves and charges without protection**, with no job outfits converted. Check that line after each update, and put the folder back before restarting illenium-appearance.

**Tested in FiveM** (`archive #17`), on illenium-appearance 5.7.0: with wardlock stopped, buying and saving an outfit in a shop of illenium-appearance did not charge or save anything. With the folder missing, the console said `Failed to load script` for both lines, and an outfit was saved and charged.

## The backup copies

Before changing a record, wardlock copies its original value in `wardlock_backups`. The table grows with each correction: wardlock deletes no copies by itself. `wardlock backups` shows them, and [deletes the ones of an old correction](backup.md#how-long-the-copies-are-kept).

The copies have the clothes of players. If a player is deleted from the server, their copies stay, and the server owner answers for that data.

## Commands

All of them start with `wardlock`, and work in the server console, in F8 and in the chat. The list is in [Administrator commands](commands.md).

| Command | When |
| --- | --- |
| `wardlock status` | To see the clothing list, the saves, the paused packs and the last correction |
| `wardlock list` | The list did not arrive, or a correction failed |
| `wardlock packs`, `wardlock confirm` | A pack is paused |
| `wardlock dryrun` | To see what a correction would change |
| `wardlock migrate` | To correct now what is left |
| `wardlock undo` | To undo the last correction |
| `wardlock config` | To check the numbers of the configuration again |
| `wardlock backups` | To see the backup copies, and delete old ones |
| `wardlock open yes` | To open the saves by hand, with the risk above |

## With qb-clothing

The steps are the same, with these changes:

- In `config.lua`, `ClothingResource = "qb-clothing"`, or the name of its folder.
- In `server.cfg`, `ensure dadi-wardlock` goes before `ensure qb-clothing`.
- Instead of the two lines of illenium-appearance, add one to `server_scripts` in the `fxmanifest.lua` of qb-clothing, **before** `server.lua`. In versions from before May 19, 2026, that file is `server/main.lua`:

  ```lua
  server_scripts {
      '@oxmysql/lib/MySQL.lua',
      '@dadi-wardlock/qb-clothing/saves.lua',
      'server.lua'
  }
  ```

- After a restart, the console must say `[wardlock] saves of qb-clothing are blocked until wardlock allows them`.
- If the clothes are corrected with players inside, they have to type `/refreshskin` or join again before they can save. A message tells them.

wardlock does not change the numbers that are written by hand in the `config.lua` of qb-clothing, such as the job outfits. [qb-clothing](qb-clothing.md) has the details and the limits. **To be verified** in the game.

## Messages in the console

| Message | What to do |
| --- | --- |
| `saves of illenium-appearance are blocked until wardlock allows them` | Nothing. A player joins, and they open. If the clothing changed, an administrator or two players are needed |
| `illenium-appearance or qb-clothing was not found in ...` | Write the name of its folder in `Config.ClothingResource` |
| `the saved clothes are not corrected: ...` | Read the reason. Then run `wardlock list` |
| `... is running without qb-clothing/saves.lua` | Add its line before the server file, and restart the server. See [With qb-clothing](#with-qb-clothing) |
| `clothing packs:` with a paused pack | See [A pack that changed inside](#a-pack-that-changed-inside) |
| `job outfit ... keeps its numbers` | A garment of that outfit is not on the server, or its pack is paused. Fix the outfit, or put back the pack |
| `stopped: the database could not be read` | Check oxmysql and the database, and restart wardlock |
| A line that starts with `Config`, such as `Config.Debug must be true or false` | Fix `config.lua` |
