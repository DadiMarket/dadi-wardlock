# Design

Initial proposal. None of this is implemented yet. Anything marked **to be verified** must be tested on a real server.

## Goal

Players and jobs keep the clothes they already saved. In order of importance:

1. What each player is wearing.
2. The outfits each player has saved.
3. The presets that jobs and other resources use, such as uniforms.

The numbers shown in the clothing store do not matter: they are only used when buying something new, and they may change.

## Core idea: wardlock assigns an ID to each garment

wardlock gives each garment its own permanent ID and keeps it in a registry. The game number is only where the garment is today. When numbers move, the ID stays the same and wardlock updates what players have saved.

```text
saved number -> garment ID -> current number
```

wardlock also reads the clothing files and stores their hashes next to the ID. The hash is not the ID: it is a clue to find a garment again when its pack changes internally. If a file cannot be read or is encrypted, the garment still has its ID and is located by its position in the pack.

### What the registry stores

| Field | Example |
| --- | --- |
| Garment ID | `a81f3c...` |
| Ped model | `mp_m_freemode_01` |
| Type and slot | component 11 |
| Collection and local index | `my_pack`, 12 |
| Number of textures | 4 |
| File hashes, if available | one for the model (`.ydd`) and one per texture (`.ytd`) |
| Current global number | 432 |

The collection is the internal name of the pack. FiveM provides it together with the position of the garment inside the pack, and neither changes when other packs or DLCs are added. That is how wardlock knows that number 432 today is the garment that was 412 yesterday.

The ID is generated once, when the garment is first seen, and must be unique. After that, the registry is the reference: the ID is not calculated again.

For props, `-1` means nothing is worn. It has no ID and is kept as is.

## Clothing list

wardlock needs to know which garments exist and which number each one has. It asks the game, through the [collection natives](https://docs.fivem.net/docs/scripting-manual/using-new-game-features/collection-based-natives/), and gets a plain list of names and numbers. No images are involved.

These natives only exist on the client, so a connected client has to read the list and send it to the server. The server validates it before using it. The server asks the first client that connects, and an administrator can also start it. If the list changed, a second client confirms it, unless the first one is an administrator (see [Blocking saves on 5.x](#blocking-saves-on-5x)).

**Tested on a real server** (#4), on game build 3407, with addon clothing on both freemode peds, for components and props. 14,857 garments were checked without a failure:

- Going from the global number to the collection and local index, and back, gives the same number.
- The order of the collections is the same in every slot. The addon collections come after the ones of the game.
- The global number is the sum of the garments of the previous collections plus the local index.

Another game build, another load order, and a pack that is stopped and started while the server runs were not tried.

## Parts

1. **Clothing list (client).** Goes through the collections of the male and female freemode peds and sends the list to the server.
2. **File scanner (server).** Lists the `stream` files of the clothing packs and calculates their [fingerprints](#file-fingerprints). They are stored, so only new files or files with another size are read again.
3. **Garment registry (server).** Assigns an ID to each new garment, stores its position and hashes, and keeps the previous lists.
4. **Converter.** Pure logic, no natives: translates a saved number to a garment ID, and the ID to the current number. It can be tested outside the game.
5. **Adapters.** They read and write the format of each clothing system.
6. **Migration and correction.** With a backup, a dry run mode, a report and rollback.

### Backup

wardlock copies each value to its own table, `wardlock_backups`, before changing it. The copy and the change are one transaction, and the change is taken from the copy, so a record cannot change without one.

- A record is only changed if it still has the value that wardlock read. If a player saved in the meantime, it is skipped.
- A record is only restored if it still has the value that wardlock wrote. If a player changed it later, it is kept and reported.
- Each migration or correction is a run with its own name, and it changes each record only once. To undo several, restore the newest first.

## What happens with each change

| Change | With file hashes | Without file hashes |
| --- | --- | --- |
| New official DLC or game build | Found by collection and position | Same |
| Another pack added, or load order changed | Found by collection and position | Same |
| Pack removed | The saved value is kept, so the clothes come back if the pack does | Same, until an administrator says whether it was renamed |
| Collection renamed | Found by hash | An administrator gives the new name, and the IDs are kept |
| Garments added at the end of a pack | They get new IDs; the rest are not affected | The pack is paused until an administrator confirms they are at the end |
| Garments inserted, removed or reordered inside a pack | Found by hash | The pack is paused until an administrator says which ones moved |

### How a garment is found again

The rules are applied in this order:

1. Same position and same hashes: nothing changed.
2. Same hashes in another position: the garment moved.
3. Only the model or only the textures match: the garment was edited. It is accepted if there is a single candidate, and marked in the report.
4. No candidate, or several different ones: nothing is changed, and an administrator decides.

A position already matched by rule 1 is not a candidate for another garment.

Two garments with identical files, both model and textures, have different IDs. If one of them moves and several copies are possible, wardlock takes the one in its own collection, and keeps the order between copies of the same collection. It does not pause the pack, because the copies should look the same, and the report shows the choice.

### Packs without hashes

If a garment has no hashes, only its position is used. That is safe when other packs move, but not when its own pack changes: if a garment is inserted in the middle, position 12 becomes a different jacket.

For that reason, wardlock **pauses a pack** when its collection disappears, or its number of garments or textures changes, and the hashes cannot resolve it. While a pack is paused:

- Its saved clothes are not corrected, and its IDs are not reassigned.
- The other packs are corrected as usual.
- The report shows what changed and what has to be decided.

An administrator resolves it by giving the new name of the collection, by saying which garments moved, or by confirming that the new ones are at the end. Garments added at the end also need this confirmation, because without hashes they look the same as garments inserted in the middle.

One case cannot be detected without hashes: if two garments with the same number of textures swap places, nothing looks different and the pack is not paused.

## Reading the files

The [FiveM sandbox documentation](https://docs.fivem.net/docs/developers/sandbox/) allows a server script to list (`io.readdir`) and open (`io.open`) files from another resource, in read mode. **Tested on a real server** (#5), with an open clothing pack of 7,854 models and textures, and an escrowed pack of peds:

- Binary files can be read, and `file:seek` works with files of another resource. There were no errors in 4 GB.
- The fingerprints of the open pack (3 GB) took 3.6 seconds of work on an SSD, spread over 34 seconds so the server keeps running. The files were probably already in memory.
- XXH64 runs at about 110 MB/s. Reading large files in full caused freezes of about 200 ms, so wardlock never does it.
- Reading everything twice gave the same fingerprints.

The file names give the ped, the collection, the slot and an index:

```text
stream/<ped>_<collection>/<ped>_<collection>^<slot>_<index>_<u|r>.ydd
stream/<ped>_<collection>/<ped>_<collection>^<slot>_diff_<index>_<texture>_<suffix>.ytd
```

**To be verified** (#48): that this index is the local index of the natives, and how long the fingerprints take when the files are not in memory, on an SSD and on a hard disk.

[Escrow](https://docs.fivem.net/docs/server-manual/asset-escrow/) encrypts `.ydd` files. An encrypted file can still be hashed, but a new version of the pack may give a different hash for the same garment. `.ytd` files are not on the list of supported types, so textures should remain comparable, and rule 3 would recognize the garment. In the escrowed pack of the test, all the `.ydd` files were encrypted and none of the `.ytd` were. **To be verified** (#48) with a clothing pack, and with two versions of the same one.

### File fingerprints

The clothing packs of a real server with more than 100 daily players have about 5,200 addon garments, in 29,312 files and 19 GB. Other servers have packs of up to 40 GB. Reading everything could freeze the server, so wardlock does not hash whole files. The file hashes mentioned in this document are fingerprints made from samples:

- The file size, and three blocks of 4 KB: start, middle and end. In files of up to 12 KB the blocks already cover everything, and a file smaller than one block is read once.
- The blocks are hashed with XXH64, written in plain Lua 5.4. It only has to recognize a file, so it does not need to be secure.
- The fingerprint is stored with its method and size, such as `xxh64-3x4k:<size>:<hash>`, so the method can change later without mixing both kinds.

**Test with real files.** The packs of that server were checked outside FiveM:

- 6,690 files share their fingerprint with another one. They were read in full, and all of them are exact copies: no two different files had the same fingerprint. Reading them in full would not tell them apart, so wardlock does not do it.
- 766 garments have an identical copy, with the same model and textures. 63 of them have it inside their own collection.
- Two older packs were compared with the current ones. In one, the collection had been renamed and two hats had another number, and the fingerprints found both. In the other, nothing had changed.
- Hashing the samples of all the files took about 1 second in Lua 5.4 on a desktop computer. For the time inside FiveM, see [Reading the files](#reading-the-files).

The scan runs in small steps, so it does not freeze the server.

**When they are calculated.** On each start, wardlock compares file names and sizes. It calculates fingerprints the first time, for new files or files with another size, and when an administrator asks. FiveM does not give the modification date of a file to Lua, so a file replaced by another one of the same size is not noticed on start. If the test on a real server shows that fingerprints are fast enough, they will be calculated on every start, which reduces this gap.

**Known limit.** A file edited without changing its size or any of the three blocks looks the same as before. The test did not find any, but it only had two older packs to compare. A garment edited like this in its own place keeps its ID, which is the expected result.

### Files that are not available

Base game and official DLC clothing has no files on the server. It is always located by collection and position.

## Main limitation

A saved number can only be interpreted with the clothing list that was in place when it was saved. **wardlock must register the clothing before the game build is updated or packs are changed.** If the clothes have already shifted, start a server with the previous build and packs, and register the clothing there.

If some records were saved before the change and others after it, a single list does not work for all of them. This can also happen on 5.x between a change and the correction, because the new numbers are not known until a client connects. Clothes must not be saved during that time.

### Blocking saves on 5.x

On 5.x, wardlock stops illenium-appearance from saving clothes until they are corrected. The reasons are in #23.

**How.** The server owner adds one more line to the `fxmanifest.lua` of illenium-appearance, at the end of `server_scripts`, like the one for `Config.Outfits`. It loads a wardlock script inside illenium-appearance, which wraps these functions without editing its code:

| What is saved | Function in 5.7.0 |
| --- | --- |
| Current clothes | `Framework.SaveAppearance` |
| Player outfits, also the ones imported with a code | `Database.PlayerOutfits.Add` and `Update` |
| Job and gang outfits | `Database.ManagementOutfits.Add` |
| Migrations of illenium-appearance | `Database.PlayerSkins.Add` and `DeleteByCitizenID`, `Database.Users.UpdateSkinForUser` |

The shop charges in a different event from the save, so the script also stops `Framework.RemoveMoney`. If only the save were stopped, the player would pay and lose the clothes. This was tried on the server code of 5.7.0 outside FiveM, with a fake database, on QBCore, ESX and ox_core: nothing was written or charged while blocked, and everything was saved as before once it was open.

**When it opens.**

1. On start, saves are blocked.
2. wardlock asks the first client that connects for the clothing list, and the server validates it.
3. If nothing changed since the last list, saves open.
4. If something changed, a second client has to send the same list before the correction runs, so a single client is not trusted. If the first client is an administrator, one is enough, so a small server is not left blocked.
5. When the correction ends, saves open.

**What the player sees.** A message that the clothes are being updated, and no charge. Preferably the message appears before the shop opens.

**Paused packs.** A pause can last days, so it does not block everyone. While a pack is paused, saves stay blocked only for players who have garments of that pack in their records, and for any save that includes one.

**When it fails.** If the correction fails, or wardlock is not started, saves stay blocked, and the console explains why and gives the exact command to open them by hand. An administrator can run it, with a warning. This keeps the data safe, but it also closes every clothing shop until someone acts.

**Limits.**

- Resources that write to the database directly, without going through illenium-appearance, are not covered. The installation guide (#17) says so.
- A new character cannot save its clothes while saves are blocked.
- illenium-appearance keeps outfits in memory (`outfitCache`). The correction (#11) has to end before they are read, or that memory has to be emptied.

**To be verified** in FiveM: the load order of the line in `fxmanifest.lua`, the messages, how long saves stay blocked, and what happens if the wardlock folder is missing or renamed. If the line then fails to load and illenium-appearance keeps saving without the block, wardlock cannot report it, so the installation guide (#17) has to warn about it.

## Job presets and other resources

Uniforms are handled in one of three ways, depending on where they are stored:

| Where the preset is | Example | What wardlock does |
| --- | --- | --- |
| Database | `management_outfits`, `job_grades` | Corrects the saved record, like a player outfit |
| illenium-appearance job outfits | `Config.Outfits` | Injects the current numbers in memory |
| Lua configuration of another resource | The `config.lua` of a police job | Offers exports that the resource calls |

wardlock never rewrites the files of other resources.

### Injection in illenium-appearance

illenium-appearance keeps `Config.Outfits` in a table and reads it each time a player opens the job outfits. The server owner adds one line to its `fxmanifest.lua`, after `shared/config.lua`, to load a wardlock script inside illenium-appearance. That script replaces the numbers in the table with the current ones. The file on disk does not change.

**To be verified** on 5.7.0 and 6.0.1: that the numbers are replaced before the first player can open the job outfits, on the client and on the server.

### Exports for other resources

Job resources that write presets in their own `config.lua` call an export before applying them. It receives the preset as it is written and returns it with the current numbers.

- It works on the client and on the server.
- It accepts the usual formats: `components` and `props` lists, and named garments such as `torso2` with `item` and `texture`.
- A garment that is not found is returned unchanged and marked, so the resource can decide what to do.

The resource must be editable. If its code is encrypted, only its author can add the call.

### Which list a preset belongs to

A number in a configuration file only makes sense with the clothing list that was in place when it was written. By default, wardlock uses the first list it registered. A preset written later must say which list it uses, or its numbers would be converted twice.

Each clothing list has a short number: 1, 2, 3 and so on. The list of a preset is chosen in this order:

1. **The mark in the preset,** `wardlock = 3`. It is for presets added to a configuration that already existed.
2. **The option in the export call,** `{ list = 3 }`. It is for a resource installed later, with all its presets from the same list.
3. **List 1,** if there is no mark. It covers everything written before wardlock was installed.

```lua
{
  name = "New uniform",
  wardlock = 3,
  outfitData = { ["torso2"] = { item = 317, texture = 0 } },
  grades = { 0, 1 },
}
```

The server owner asks wardlock for the number of the current list and writes it in the new preset. It does not have to be changed later, because wardlock always converts from that list to the current one.

- If a garment is not in the list of the preset, it is left unchanged and reported, because the mark is probably missing.
- If the list does not exist, nothing is changed and it is reported.
- After editing an old preset by hand, all its numbers must be from the current list, and the mark too. One mark cannot describe numbers from two lists.

**Known limit.** If the mark is missing and the number also exists in list 1, wardlock cannot notice it and shows another garment.

The mark is not in the configuration of wardlock, because it would have to identify each preset by its name or position, and would be lost when the preset is renamed or moved.

In the code of illenium-appearance 5.7.0, an extra field in a preset has no effect. **To be verified** on 6.0.1, and in game on both versions.

## Clothing systems

| System | Where it saves | Note |
| --- | --- | --- |
| **illenium-appearance (first)** | See below | Handles collections since 6.0.0, but not for data saved before that |
| qb-clothing | `playerskins`, `player_outfits` | Same tables, different format |
| esx_skin / skinchanger | `users.skin`, uniforms in `job_grades` | One field per garment (`torso_1`, `torso_2`) |

qb-clothing and esx_skin / skinchanger come after illenium-appearance.

## First target: illenium-appearance

Chosen because it is the most used clothing system according to 5metrics. The points below come from reading its code (releases 5.7.0 and 6.0.1, and `main` at `4634a61`), not from running it.

### What each version does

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

### What wardlock does in each case

- **6.x:** use the registry to add the three collection fields to old records and leave `drawable` untouched. When a garment moved within its pack, update `collection` and `localIndex`. illenium-appearance then resolves the right garment by itself. `collectionDrawable` must be equal to `drawable`, or the collection is ignored.
- **5.x:** recalculate `drawable` whenever the clothing list changes, because this version ignores the collection fields.
- **Job outfits and other presets:** see [Job presets and other resources](#job-presets-and-other-resources).
- **Blacklists and whitelists:** report the affected numbers and their new value, without editing the files.

### Data to cover

| Data | Where |
| --- | --- |
| Current clothes | `playerskins.skin` (QBCore, Qbox, ox_core), `users.skin` (ESX) |
| Player outfits | `player_outfits.components`, `player_outfits.props` |
| Job and gang outfits | `management_outfits.components`, `management_outfits.props` |
| Starter outfits (6.x) | `starter_outfits.components`, `starter_outfits.props` |

Hair is also a drawable (component 2). It is stored apart, in `hair.style`.

Clothing as items (6.x) also stores pieces in `player_worn_clothing` and in inventory metadata. It was added together with collections, so it is left out of the first version.

On 5.7.0 the outfit columns are `varchar(1500)` and `varchar(1000)`. They must be `text` before adding the collection fields, or the data may not fit.

## Open decisions

- Whether to sell it with escrow or release it as open source, and under which license.
