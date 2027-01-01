# illenium-appearance

It is the first clothing system that wardlock supports, chosen because it is the most used clothing system according to 5metrics. The points below come from reading its code (releases 5.7.0 and 6.0.1, and `main` at `4634a61`), not from running it.

## What each version does

| Version | Released | How it saves a garment |
| --- | --- | --- |
| 5.7.0 | December 2024 | Global number only (`drawable`, `texture`) |
| 6.0.0 and later | December 2026 | Also saves `collection`, `localIndex` and `collectionDrawable` |

**The first version covers both 5.x and 6.x.**

From 6.0.0 on, illenium-appearance keeps newly saved clothes stable by itself. These gaps remain:

1. **Clothes saved before 6.0.0** have no collection. They only get one when the player saves again, and by then the number may already point to another garment.
2. **Servers that stay on 5.x** have no protection at all.
3. **Missing collections.** If the pack is not loaded, 6.x falls back to the saved global number, which may show a different garment.
4. **Packs that change internally.** If a collection is renamed or its garments are renumbered, the saved collection and local index point to the wrong place.
5. **Numbers in configuration files**, such as uniforms, blacklists and whitelists, are written by hand as global numbers. Only clothing groups accept a collection.

## What wardlock does in each case

- **6.x:** use the registry to add the three collection fields to old records and leave `drawable` untouched. When a garment moved within its pack, update `collection` and `localIndex`. illenium-appearance then resolves the right garment by itself. `collectionDrawable` must be equal to `drawable`, or the collection is ignored.
- **5.x:** recalculate `drawable` whenever the clothing list changes, because this version ignores the collection fields.
- **Job outfits and other presets:** see [Injection in illenium-appearance](presets.md#injection-in-illenium-appearance).
- **Blacklists and whitelists:** report the affected numbers and their new value, without editing the files. See [Configuration numbers report](config-report.md).

## Data to cover

| Data | Where |
| --- | --- |
| Current clothes | `playerskins.skin` (QBCore, Qbox, ox_core), `users.skin` (ESX) |
| Player outfits | `player_outfits.components`, `player_outfits.props` |
| Job and gang outfits | `management_outfits.components`, `management_outfits.props` |
| Starter outfits (6.x) | `starter_outfits.components`, `starter_outfits.props` |

Hair is also a drawable (component 2). It is stored apart, in `hair.style`.

Clothing as items (6.x) also stores pieces in `player_worn_clothing` and in inventory metadata. It was added together with collections, so it is left out of the first version.

On 5.7.0 the outfit columns are `varchar(1500)` and `varchar(1000)`. They must be `text` before adding the collection fields, or the data may not fit.

## Adapter

`server/illenium.lua` turns the saved text of a column into its new text. It does not read or write the database, and it receives the converter and the JSON functions.

- `Illenium.tables(version)`: the tables and columns of a version (`5` or `6`), with their key and the column that has the ped model.
- `Illenium.convert(version, part, text, model, convert, json)`: the new text of a column, or nothing if there is nothing to write, and what happened with each garment.
- `Illenium.narrowColumns(version, types)`: the `components` and `props` columns that are not `text`, `mediumtext` or `longtext`. It must be empty before writing on 6.x.

### Format of each record

| Table | Key | Ped model | Columns |
| --- | --- | --- | --- |
| `playerskins` | `id` | `model` inside `skin`, and the column `model` | `skin` |
| `users` (ESX) | `identifier` | `model` inside `skin` | `skin` |
| `player_outfits` | `id` | column `model` | `components`, `props`, and `hair` on 6.x |
| `management_outfits` | `id` | column `model` | `components`, `props` |
| `starter_outfits` (6.x) | `id` | column `model` | `components`, `props` |

All the columns are JSON:

| Part | Format on 5.x |
| --- | --- |
| `components` | A list of `{ component_id, drawable, texture }` |
| `props` | A list of `{ prop_id, drawable, texture }`. `drawable` is `-1` if there is none |
| `hair` | `{ style, color, highlight, texture }`. `style` is the drawable of component 2 |
| `skin` | `{ model, components, props, hair, headBlend, faceFeatures, headOverlays, tattoos, eyeColor }` |

On 6.x each component, each prop and the hair can also have `collection` (`""` is the base game), `localIndex` and `collectionDrawable`. `player_outfits.hair` is only filled with `Config.OutfitsIncludeHairAndMakeup`.

### What changes

- **5.x:** only `drawable`, or `style` in the hair.
- **6.x:** only the three collection fields. `collectionDrawable` is the saved `drawable`. If the garment already has a collection that illenium-appearance would use, it is not touched: that collection is the truth, and its number may come from another list.
- A garment that cannot be converted keeps its value and is reported, and the rest of the record is converted.
- A record that is empty, cannot be read, has the format of another clothing system or belongs to another ped is not written, and the reason is returned.

Garments of 6.x that moved inside their pack are not updated yet: that needs the current position of a collection and local index, not of a number.

## Blocking saves on 5.x

On 5.x, wardlock stops illenium-appearance from saving clothes until they are corrected. The reasons are in `archive #23`.

The [automatic correction](correction.md#automatic-correction) opens them. The command [`wardlock open`](commands.md) opens them by hand, until the next clothing list or restart. Clothes that are saved then can have numbers of another list, and wardlock cannot fix them later.

**How.** The server owner adds one more line to the `fxmanifest.lua` of illenium-appearance, at the end of `server_scripts`:

```lua
server_scripts {
  -- the files of illenium-appearance, without changes
  "server/permissions.lua",
  "@dadi-wardlock/illenium/saves.lua"
}
```

Then run `refresh` and restart illenium-appearance. The console says `[wardlock] saves of illenium-appearance are blocked until wardlock allows them`. The folder of wardlock can have another name, and the line stays the same: the manifest of wardlock has `provide 'dadi-wardlock'`. wardlock publishes its real name in the convar `wardlock_resource`, which the script reads. The file is not in the manifest of wardlock: FiveM reads a server file of another resource from its folder, and `files` is only for files that clients download.

It loads `illenium/saves.lua` inside illenium-appearance, which wraps these functions without editing its code:

| What is saved | Function in 5.7.0 |
| --- | --- |
| Current clothes | `Framework.SaveAppearance` |
| Player outfits, also the ones imported with a code | `Database.PlayerOutfits.Add` and `Update` |
| Job and gang outfits | `Database.ManagementOutfits.Add` |
| Migrations of illenium-appearance, while anything is blocked or paused | `Database.PlayerSkins.Add` and `DeleteByCitizenID`, `Database.Users.UpdateSkinForUser` |

Before each of them, the script asks wardlock through the server export `canSave`. It keeps no copy of the answer, so the order in which the resources start, or a restart of either one, does not matter. No answer means no. There is no event, and clients cannot call server exports, so a client cannot open the saves.

After `PlayerOutfits.Update` and `Users.UpdateSkinForUser`, the script also triggers `wardlock:recordSaved` on the server, with the table and the ID of the record. These records keep their ID, so wardlock has to know that their numbers are of the current list: see [Which list the clothes belong to](correction.md#which-list-the-clothes-belong-to). It is not a net event, so a client cannot send it.

On 6.x the script does nothing. It knows the version by `Database.StarterOutfits`, which 5.x does not have: the manifest of 5.7.0 has `main` as its version. If a function of the table is missing, the console says which one is not protected.

`server/saves.lua` has the state, and starts blocked:

| Function | What it does |
| --- | --- |
| `Wardlock.Saves.open()` | Opens the saves for everyone |
| `Wardlock.Saves.open({ collections = {...}, players = {...} })` | Opens them, except for these collections of paused packs and these players. A player is the ID that illenium-appearance uses: `citizenid`, `identifier` or `charId` |
| `Wardlock.Saves.close(reason)` | Blocks them. The console shows the reason |
| `Wardlock.Saves.canSave(save)` | Returns if a save is allowed, and why not. It is the export |

Each call to `open` replaces the previous one. A paused pack needs the last list of the [garment registry](registry.md), to know the collection of each garment. Without it, no clothes are saved.

`Framework` and `Database` are tables of illenium-appearance itself, which it fills for the framework of the server. wardlock wraps them inside illenium-appearance and never calls QBCore, Qbox, ESX or ox_core: see [Supported platform](design.md#supported-platform).

The shop charges in a different event from the save, so the script also stops `Framework.RemoveMoney`. If only the save were stopped, the player would pay and lose the clothes. This was tried on the server code of 5.7.0 outside FiveM, with a fake database, on QBCore, ESX and ox_core: nothing was written or charged while blocked, and everything was saved as before once it was open.

### Players who are already in

The clothing list comes from a client, so the first players load their clothes before they are corrected. They wear the garments of the old numbers, and a save would keep the wrong ones. When wardlock says that the saved clothes changed, `illenium/saves.lua`:

- Asks the players who had already loaded their clothes to load them again, with the event `illenium-appearance:client:reloadSkin`.
- Does not let them save or pay until they do. illenium-appearance does not load them if the player is in a vehicle, falling or dead, so it is tried again each time the player tries to save. Joining again also works.
- If the player opened a shop or the ped menu before the correction and did not save, it can still be open, with a copy of the old clothes. Loading the clothes again is not enough then, so the first purchase or save after the correction is refused, without a charge, and the clothes are loaded again after it. The script knows it because illenium-appearance calls `Framework.HasMoney` when it opens them. The shops of other resources do not call it: one that is open when the correction ends can save the old numbers.
- Empties the outfits that illenium-appearance had in memory (`outfitCache`), so they are read again. That memory is local to its `server.lua`, so it is done with its own event `resetOutfitCache`.

On 6.x nobody is asked. It only matters once, when the collection is added to the clothes from before 6.x: the players who were in have to join again to see it.

### When it opens

1. On start, saves are blocked.
2. wardlock asks the first client that connects for the clothing list, and the server validates it.
3. If nothing changed since the last list, and the correction of that list ended, saves open. The same list is not enough: the server may have stopped in the middle of the correction. The correction knows it, so it is the one that opens them.
4. If something changed, a second client has to send the same list before the correction runs, so a single client is not trusted. If the first client is an administrator, one is enough, so a small server is not left blocked.
5. When the correction ends, saves open.

**What the player sees.** A message that the clothes are being updated, and no charge. It also appears when a shop is opened, and at most once every 5 seconds. It uses `lib.notify` of ox_lib, which illenium-appearance already needs and uses for its own messages, on every framework. illenium-appearance also shows its own message that the purchase failed.

**Paused packs.** A pause can last days, so it does not block everyone. While a pack is paused, saves stay blocked only for players who have garments of that pack in their records, and for any save that includes one. If the paused pack is removed from the server, it blocks nobody, like any other pack that is removed.

**When it fails.** If the correction fails, or wardlock is not started, saves stay blocked, and the console explains why and gives the exact command to open them by hand. An administrator can run it, with a warning. This keeps the data safe, but it also closes every clothing shop until someone acts.

**Limits.**

- Resources that write to the database directly, without going through illenium-appearance, are not covered. The [installation guide](installation.md#other-resources) says so.
- A clothing shop of another resource can charge by itself and only use illenium-appearance to save. While saves are blocked, its charge is not stopped, so the player pays and the clothes are not saved.
- If saves close between the charge of a purchase and its save, the player pays and the clothes are not saved. It is a very short moment, because the shop sends one after the other.
- A new character cannot save its clothes while saves are blocked.
- With a paused pack, a charge waits up to 2 seconds for the clothes that come after it. If they arrive later, the charge is made, and clothes of the pack are still not saved. Paying for a tattoo has no clothes after it, so it always waits those 2 seconds.
- With a paused pack, a player who pays for one garment while wearing another of the pack cannot save, because a save has all the clothes.
- The migration commands of illenium-appearance say that they worked although they were blocked. The console of the server says that they were not saved.
- A clothing store of another resource that takes the money by itself still charges while saves are blocked, and the clothes are not saved. The script only stops `Framework.RemoveMoney` of illenium-appearance. In the same way, a resource that writes in the tables of the clothes by itself is not blocked.
- If packs are added while the server is running, what is saved between that moment and the next clothing list has the new numbers, and wardlock takes them as the old ones. Restart the server after changing the packs.

**Tested in FiveM** (`archive #72`), on Qbox with a modified copy of 5.7.0: the line in `fxmanifest.lua` loads, the message appears, clothes and outfits are not saved while blocked and are saved after opening, and a restart or a stop of wardlock blocks them again.

**Tested in FiveM** (`archive #17`), on the same server: with wardlock stopped, buying and saving an outfit in a shop of illenium-appearance did not charge or save anything, and the console said `illenium-appearance did not save or charge: dadi-wardlock does not answer`. With the wardlock folder missing when illenium-appearance started, the console only said `Failed to load script` for both lines, illenium-appearance started, and an outfit was saved and charged. wardlock cannot report it, so the [installation guide](installation.md#if-the-folder-of-wardlock-is-missing-or-renamed) warns about it. A renamed folder is covered in `archive #103`.
