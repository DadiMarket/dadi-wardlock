# Design

Initial proposal. None of this is implemented yet. Anything marked **to be verified** must be tested on a real server.

## Garment identity

`model + type (component or prop) + slot + collection + local index + texture`

Base game clothing uses the `""` collection. For props, `-1` means nothing is worn, and it is kept as is.

The [Cfx.re manual](https://docs.fivem.net/docs/scripting-manual/using-new-game-features/collection-based-natives/) describes the collection natives. They only exist on the client, so the server cannot read the catalog on its own.

## Parts

1. **Catalog snapshot.** A client goes through the collections of the male and female freemode peds, and sends the server the order of the collections and how many garments each one has per slot. Only an administrator can start it.
2. **Converter.** Pure logic, no natives: given a snapshot, it translates a global number to collection + local index, and back. It can be tested outside the game.
3. **Adapters.** They read and write the format of each clothing system.
4. **Migration.** With a backup, a dry run mode, a report and rollback.
5. **Correction when the catalog changes.** Compares the previous snapshot with the current one and recalculates the saved numbers.

## Main limitation

A global number can only be interpreted with the catalog that was in place when it was saved. **The snapshot must be taken before updating the game build or changing packs.** If the clothes have already shifted, start a server with the previous build and packs, and take the snapshot there.

If some records were saved before the change and others after it, a single snapshot does not work for all of them.

## What collections do not cover

They protect against new DLCs, added or removed packs, and load order changes. They do not help when the pack itself changes internally:

- The collection is renamed.
- Garments are removed or inserted in the middle, and the rest are renumbered.
- Several packs are merged into one.

The proposal for these cases is a **hash registry**: identify each garment by the contents of its files and detect where it moved. **To be verified:** whether the resource can read the `stream` files, and whether hashes work with escrowed packs.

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

From 6.0.0 on, illenium-appearance keeps newly saved clothes stable by itself. These gaps remain:

1. **Clothes saved before 6.0.0** have no collection. They only get one when the player saves again, and by then the number may already point to another garment.
2. **Servers that stay on 5.x** have no protection at all.
3. **Missing collections.** If the pack is not loaded, 6.x falls back to the saved global number, which may show a different garment.
4. **Numbers in configuration files**, such as uniforms, blacklists and whitelists, are written by hand as global numbers. Only clothing groups accept a collection.

### What wardlock does in each case

- **6.x:** use the snapshot to add the three collection fields to old records and leave `drawable` untouched. illenium-appearance then resolves the right garment by itself. `collectionDrawable` must be equal to `drawable`, or the collection is ignored.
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

- Whether the hash registry is part of the first version.
- Whether to sell it with escrow or release it as open source, and under which license.
