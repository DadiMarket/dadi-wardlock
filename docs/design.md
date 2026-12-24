# Design

Initial proposal. None of this is implemented yet. Anything marked **to be verified** must be tested on a real server.

## Core idea: a hash for each garment

Each garment gets a permanent ID based on a hash of its files. Its number is only where the garment is today. When numbers move, wardlock finds the same hash in its new place and updates what players have saved.

```text
saved number -> garment ID -> current number
```

### What gets hashed

| Clothing | Fingerprint |
| --- | --- |
| Addon packs | Hash of the model file (`.ydd`) and one hash per texture file (`.ytd`) |
| Base game and official DLCs | Collection + local index, because their files are not on the server |

The ID also includes the ped model, the type (component or prop) and the slot. It is assigned once and kept in the registry, so a later change to the files does not change it. Hashing textures one by one also makes it possible to follow a texture that changes position within its garment.

For props, `-1` means nothing is worn. It has no ID and is kept as is.

### How a garment is found again

The rules are applied in this order:

1. Same position and same hashes: nothing changed.
2. Same hashes in another position: the garment moved.
3. Only the model or only the textures match: the garment was edited. It is accepted if there is a single candidate, and marked in the report.
4. No candidate, or several: nothing is changed, and an administrator decides.

Two garments with identical files have the same hashes. They are told apart by collection and order, and marked in the report if that is not enough.

### Why collections are still needed

The files tell which garment it is, but not its global number. That number depends on the order in which the game loads the collections, and only a client can read it, through the [collection natives](https://docs.fivem.net/docs/scripting-manual/using-new-game-features/collection-based-natives/). Hashes identify the garment; collections locate it.

## Parts

1. **File scanner (server).** Lists the `stream` files of the clothing packs and calculates their hashes. Results are cached, so only new or changed files are read again.
2. **Catalog snapshot (client).** Goes through the collections of the male and female freemode peds, and sends the server their order and how many garments each one has per slot. The server checks it against the files it scanned.
3. **Garment registry.** Stores each ID with its hashes and its current position, and keeps the previous snapshots.
4. **Converter.** Pure logic, no natives: translates a saved number to a garment ID, and the ID to the current number. It can be tested outside the game.
5. **Adapters.** They read and write the format of each clothing system.
6. **Migration and correction.** With a backup, a dry run mode, a report and rollback.

## Reading the files

The [FiveM sandbox documentation](https://docs.fivem.net/docs/developers/sandbox/) allows a server script to list (`io.readdir`) and open (`io.open`) files from another resource, in read mode. **To be verified** on a real server:

- Reading binary files of several megabytes, and how long a full scan takes.
- How the collection and local index are obtained from the file names and the `.ymt` and `.meta` files.

[Escrow](https://docs.fivem.net/docs/server-manual/asset-escrow/) encrypts `.ydd` files. `.ytd` files are not on its list of supported types, so textures should remain comparable. A new version of an escrowed pack may have a different `.ydd` hash even if the garment is the same; in that case it would be recognized by its textures (rule 3). **To be verified** with a real pack.

## Main limitation

A global number can only be interpreted with the catalog that was in place when it was saved. **The snapshot must be taken before updating the game build or changing packs.** If the clothes have already shifted, start a server with the previous build and packs, and take the snapshot there.

If some records were saved before the change and others after it, a single snapshot does not work for all of them. This can also happen on 5.x between a catalog change and the correction, because the new order is not known until a client connects. Clothes must not be saved during that time. **How to block it is still to be designed.**

## What the hash does not cover

- A garment whose model and textures both changed at the same time. It is reported as not found.
- A pack that was removed. The original value is kept, so the clothes come back if the pack does.
- Records saved with a catalog that was never captured.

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

- **6.x:** use the snapshot to add the three collection fields to old records and leave `drawable` untouched. When the hash shows that a garment moved within its pack, update `collection` and `localIndex`. illenium-appearance then resolves the right garment by itself. `collectionDrawable` must be equal to `drawable`, or the collection is ignored.
- **5.x:** recalculate `drawable` whenever the catalog changes, because this version ignores the collection fields.
- **Configuration files:** report the affected numbers and their new value, without editing the files.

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
