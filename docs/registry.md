# Garment registry

How wardlock identifies each garment, and how it finds it again when the clothing changes.

## What the registry stores

The registry is in four tables of the server database, never in the files of the resource. It survives when the resource is updated, and if someone restores an old copy of the database, the registry goes back with the clothes that it describes.

The collection is the internal name of the pack. FiveM provides it together with the position of the garment inside the pack, and neither changes when other packs or DLCs are added. That is how wardlock knows that number 432 today is the garment that was 412 yesterday.

The ID is generated once, when the garment is first seen, and must be unique. After that, the registry is the reference: the ID is not calculated again. It is a number that grows by one, and it is never used again for another garment.

For props, `-1` means nothing is worn. It has no ID and is kept as is.

### Table `wardlock_lists`

One row for each clothing list that was different from the previous one.

| Column | Type | Content |
| --- | --- | --- |
| `number` | `INT UNSIGNED` | 1, 2, 3 and so on. It is the number that [presets](presets.md#which-list-a-preset-belongs-to) use |
| `build` | `INT UNSIGNED` | Game build of the client that sent it |
| `content` | `LONGTEXT` | The list as text: collections in order, and the textures of each garment |
| `created_at` | `TIMESTAMP` | When it was stored |

### Table `wardlock_garments`

Where each garment is.

| Column | Type | Example |
| --- | --- | --- |
| `id` | `INT UNSIGNED` | 1842 |
| `first_list` | `INT UNSIGNED` | 1: it is in this position since list 1 |
| `ped` | `VARCHAR(32)` | `mp_m_freemode_01` |
| `kind`, `slot` | `VARCHAR(9)`, `TINYINT UNSIGNED` | `component`, 11 |
| `collection`, `local_index` | `VARCHAR(64)`, `INT UNSIGNED` | `my_pack`, 12 |

A garment has one row for each position it has had. If it moves inside its pack, it gets another row with the new `first_list`, and the old lists still find it in its old place.

The global number is not stored for each garment, because it can be calculated from the list: see [Global number](clothing-list.md#global-number). When a pack is added, only its garments are written, and not the thousands whose number moved.

### Table `wardlock_fingerprints`

The [files](fingerprints.md) of each garment, as they were the last time that wardlock saw them in its position. Nothing uses them yet: finding a garment with them is #4.

| Column | Type | Content |
| --- | --- | --- |
| `id` | `INT UNSIGNED` | The ID of the garment |
| `model` | `VARCHAR(64)` | The fingerprint of its model: `xxh64-3x4k:<size>:<hash>` |
| `textures` | `VARCHAR(64)` | One for all its textures: `xxh64-3x4k:<hash>`, the XXH64 of their fingerprints in the order of their letters, one on each line |

- Only the garments of the last list are written, and only when they are new or changed. A garment that was edited in its position keeps its ID and gets its new fingerprints.
- A garment of a paused pack has no ID, so the fingerprints from before the change stay until the pack is confirmed.
- A removed garment keeps its row. The garments of the base game and of the official DLCs have none.

### Table `wardlock_pauses`

The packs that changed inside, see [Paused packs](#paused-packs). A pack is one collection of one ped.

| Column | Type | Content |
| --- | --- | --- |
| `ped`, `collection` | `VARCHAR(32)`, `VARCHAR(64)` | The pack |
| `first_list` | `INT UNSIGNED` | The list where it was paused |
| `last_list` | `INT UNSIGNED` | The last list where its garments have no ID, or `NULL` if it is still paused. It is before `first_list` if all of them were confirmed |
| `known_list` | `INT UNSIGNED` | The last list where its garments had an ID. The pack is compared with it |

## How a list is registered

1. If the text of the list is the same as the last one, nothing changes. The game build is not compared.
2. Each pack is compared with the last list that had it. If it changed inside, it is [paused](#paused-packs).
3. Each garment of the other packs is looked up by ped, kind, slot, collection and local index. If it is known, it keeps its ID, also when its pack was removed and comes back. If not, it gets a new one.
4. The list, the pauses and the new garments are saved in one transaction. If it fails, nothing changes, and the console says how to try again.

Only one list is saved at a time. If another one arrives before the first one ends, it is not saved, and the console says `another list is being saved`. If something else writes a list in the same database, the number is repeated, so the database rejects the second one.

The work is spread over several server frames, 1,000 garments in each one, so the server does not stop:

- If the resource stops before the transaction, nothing was written. If it stops after it, the list is complete in the database and is read at the next start. `registry.current` changes last, when all the garments are in memory.
- The garments are written as text in the queries, 500 in each one, and not as parameters. With 15,000 garments, parameters would be about 100,000 values in one call to oxmysql. The name of the collection comes from a client, so it is written in hexadecimal and cannot change the query.
- At the start, the garments are read in pages of 500 rows. oxmysql warns when a query returns 1,000 rows or more (`mysql_resultset_warning`).

## API

| Function | What it does |
| --- | --- |
| `Wardlock.Registry.load(db, pause)` | Creates the tables if they do not exist, reads them, and returns the registry. `pause` waits for the next server frame, also in `register`; without it, nothing waits. It raises an error if the database fails |
| `registry.current` | Number of the last list, or 0 |
| `registry:text()` | Text of the last list, or `nil` |
| `registry:list(number)` | A stored list, or `nil`. It must not be changed |
| `registry:idAt(number, ped, kind, slot, collection, index)` | ID of the garment that had that position in that list, or `nil`, also if its pack was paused in that list |
| `registry:positionOf(id)` | Last known collection and local index, as two values, or `nil`, also if it was removed and another garment took its position. The pack may not be loaded now |
| `registry:isPaused(number, ped, collection)` | Says if a pack was paused in that list |
| `registry:paused()` | The packs that are paused now, with what changed in each one, for `Packs.text` |
| `registry:source()` | The registry as the [converter](converter.md) needs it: functions without `self`, and `current` always up to date |
| `registry:register(list)` | Stores a list. Returns its number, how many garments are new and what changed in the packs, or `nil` and the reason |
| `registry:confirm(ped, collection)` | Ends the pause of a pack, see below. Returns the number of the new list and how many garments are new, or `nil` and the reason |
| `Wardlock.Packs.text(changes, paused)` | The report for the administrator, or `nil` if there is nothing to say |

`Wardlock.registry` is the one that the resource uses. It is `nil` until the database has been read, and no client is asked for the list before that.

**Verified** outside FiveM on MariaDB 11 and MySQL 8.0, with 13,184 garments, and the pauses with a smaller list. With 25,000 garments, no frame takes more than 12 ms, without counting the database. Storing the lists was also tested inside FiveM, with oxmysql and 14,857 garments.

`server/garment_files.lua` stores the fingerprints. It does not call natives.

| Function | What it does |
| --- | --- |
| `Wardlock.GarmentFiles.match(list, scan, pause)` | Puts together the garments of a list and the result of `Scanner.scan`. Returns the garments with all their files, how many have only some or one that could not be read, and the packs with files that the game has not loaded |
| `Wardlock.GarmentFiles.setup(db)` | Creates the table if it does not exist |
| `Wardlock.GarmentFiles.load(db, pause)` | Returns the stored fingerprints by ID: `{ model, textures }` |
| `Wardlock.GarmentFiles.store(db, registry, number, garments, pause)` | Writes the ones that are new or changed, and stops if there is a newer list. Returns how many |

## Paused packs

The registry only knows positions. That is safe when other packs move, but not when a pack changes inside: if a garment is inserted in the middle, position 12 becomes a different jacket.

For that reason, a pack is **paused** when its number of garments, or the textures of any of them, is not the same as in the last list that had it. It does not matter if the change is at the end or in the middle, because the list looks the same in both cases.

| | Paused pack | Other packs |
| --- | --- | --- |
| IDs | Its garments have none in the new list, and the old ones are not given to others | As usual |
| Saved clothes | They keep their value, with the status `paused` | Corrected as usual |

The new list is stored in any case, because the numbers of the other packs depend on it. The report in the console says what changed in each slot, and it is repeated in each start while there are paused packs.

A pause ends in two ways:

- **The pack goes back to what it was.** It is resumed alone at the next list. What was saved with its garments in between is not known, so it is never corrected.
- **An administrator confirms it**, with `registry:confirm`. It means that every garment of `known_list` is still in its position: the new ones are at the end, the removed ones were the last ones, or a garment only has another number of textures. The garments get their IDs back, and the new ones get theirs, also in the previous lists where the pack was already like this. The same list is stored again with a new number, so the [migration](correction.md) has something to do. The command is [`wardlock confirm`](commands.md).

A position that `known_list` does not have gets a new ID, although an older list had another garment there. That one was removed, so its saved clothes are `missing`, and never become the new garment. If the garment that comes back there is the same one, wardlock cannot know it.

If the garments moved, the pack must not be confirmed. The way out in this version is to put back its previous version, or to add the new garments at the end. Finding them by their files is #4.

These changes do not pause a pack:

- **It is removed.** Its garments are `missing`, and their saved value is kept. If it comes back the same, nothing was lost, and if not, it is paused then.
- **Its collection has another name.** For the registry, it is a removed pack and a new one. The report puts them together, so the administrator can give it its old name back.
- **Two garments with the same number of textures swap their positions.** The list is the same, so it cannot be detected. The report says it.

Two peds are two packs, also if their collections have the same name. The clothing of the base game and of the official DLCs follows the same rules.

## How a garment is found again

**Not built yet** (#4): how a pack that changed inside will be resolved with the [fingerprints of its files](fingerprints.md). The rules are applied in this order:

1. Same position and same hashes: nothing changed.
2. Same hashes in another position: the garment moved.
3. Only the model or only the textures match: the garment was edited. It is accepted if there is a single candidate, and marked in the report.
4. No candidate, or several different ones: nothing is changed, and an administrator decides.

A position already matched by rule 1 is not a candidate for another garment.

Two garments with identical files, both model and textures, have different IDs. If one of them moves and several copies are possible, wardlock takes the one in its own collection, and keeps the order between copies of the same collection. It does not pause the pack, because the copies should look the same, and the report shows the choice.

If a garment has no fingerprints, only its position is used, so its pack is paused as today. An administrator will also be able to give the new name of a collection, or to say which garments moved.
