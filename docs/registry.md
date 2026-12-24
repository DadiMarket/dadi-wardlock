# Garment registry

How wardlock identifies each garment, and how it finds it again when the clothing changes.

## What the registry stores

The registry is in two tables of the server database, never in the files of the resource. It survives when the resource is updated, and if someone restores an old copy of the database, the registry goes back with the clothes that it describes.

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

The file hashes are not stored yet (#20).

## How a list is registered

1. If the text of the list is the same as the last one, nothing changes. The game build is not compared.
2. Each garment is looked up by ped, kind, slot, collection and local index. If it is known, it keeps its ID, also when its pack was removed and comes back.
3. The others get new IDs.
4. The list and the new garments are saved in one transaction. If it fails, nothing changes, and the console says how to try again.

Only one list is saved at a time. If another one arrives before the first one ends, it is not saved, and the console says `another list is being saved`. If something else writes a list in the same database, the number is repeated, so the database rejects the second one.

The work is spread over several server frames, 1,000 garments in each one, so the server does not stop:

- If the resource stops before the transaction, nothing was written. If it stops after it, the list is complete in the database and is read at the next start. `registry.current` changes last, when all the garments are in memory.
- The garments are written as text in the queries, 500 in each one, and not as parameters. With 15,000 garments, parameters would be about 100,000 values in one call to oxmysql. The name of the collection comes from a client, so it is written in hexadecimal and cannot change the query.
- At the start, the garments are read in pages of 500 rows. oxmysql warns when a query returns 1,000 rows or more (`mysql_resultset_warning`).

**Limit.** The registry only knows positions. If a garment is inserted in the middle of a pack, the ones after it get the ID of another garment. #20 finds those changes, and pauses the pack when in doubt, before the list is registered. Until then, wardlock must not correct clothes.

## API

| Function | What it does |
| --- | --- |
| `Wardlock.Registry.load(db, pause)` | Creates the tables if they do not exist, reads them, and returns the registry. `pause` waits for the next server frame, also in `register`; without it, nothing waits. It raises an error if the database fails |
| `registry.current` | Number of the last list, or 0 |
| `registry:text()` | Text of the last list, or `nil` |
| `registry:list(number)` | A stored list, or `nil`. It must not be changed |
| `registry:idAt(number, ped, kind, slot, collection, index)` | ID of the garment that had that position in that list, or `nil` |
| `registry:positionOf(id)` | Last known collection and local index, as two values, or `nil`. The pack may not be loaded now |
| `registry:source()` | The registry as the [converter](converter.md) needs it: functions without `self`, and `current` always up to date |
| `registry:register(list)` | Stores a list. Returns its number and how many garments are new, or `nil` and the reason |

`Wardlock.registry` is the one that the resource uses. It is `nil` until the database has been read, and no client is asked for the list before that.

**Verified** outside FiveM on MariaDB 11 and MySQL 8.0, with 13,184 garments. **To be verified** inside FiveM, with oxmysql.

## How a garment is found again

The rules are applied in this order:

1. Same position and same hashes: nothing changed.
2. Same hashes in another position: the garment moved.
3. Only the model or only the textures match: the garment was edited. It is accepted if there is a single candidate, and marked in the report.
4. No candidate, or several different ones: nothing is changed, and an administrator decides.

A position already matched by rule 1 is not a candidate for another garment.

Two garments with identical files, both model and textures, have different IDs. If one of them moves and several copies are possible, wardlock takes the one in its own collection, and keeps the order between copies of the same collection. It does not pause the pack, because the copies should look the same, and the report shows the choice.

## Packs without hashes

If a garment has no hashes, only its position is used. That is safe when other packs move, but not when its own pack changes: if a garment is inserted in the middle, position 12 becomes a different jacket.

For that reason, wardlock **pauses a pack** when its collection disappears, or its number of garments or textures changes, and the hashes cannot resolve it. While a pack is paused:

- Its saved clothes are not corrected, and its IDs are not reassigned.
- The other packs are corrected as usual.
- The report shows what changed and what has to be decided.

An administrator resolves it by giving the new name of the collection, by saying which garments moved, or by confirming that the new ones are at the end. Garments added at the end also need this confirmation, because without hashes they look the same as garments inserted in the middle.

One case cannot be detected without hashes: if two garments with the same number of textures swap places, nothing looks different and the pack is not paused.
