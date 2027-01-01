# Migration

`server/correction.lua` moves the saved clothes from the list they were saved with to the current one, with a dry run and a report. It covers illenium-appearance 5.x and 6.x, and [qb-clothing](qb-clothing.md). `server/automatic.lua` runs it by itself, see [Automatic correction](#automatic-correction). The [commands](commands.md) run it by hand.

## Which list the clothes belong to

| Clothing system | List of the saved numbers |
| --- | --- |
| illenium-appearance 5.x | The one of the last finished migration, or list 1 if there was none |
| illenium-appearance 6.x | The clothes with a collection already say which garment they are. The ones without it are from before 6.x, so their list is the same as on 5.x |
| qb-clothing | The one of its own last finished migration, or list 1 if there was none. Everything that this document says of 5.x is also true for it |

The runs of illenium-appearance and of qb-clothing do not share their state. **Limit:** wardlock does not know if a server changed from one to the other.

A garment that could not be converted keeps its number, which is still of the list it was in. The next migrations remember it, in `wardlock_kept_garments`: if its pack comes back, it is the same garment again, although another pack had that number in the meantime. This stops when the saved number changes, and on 5.x also when a player saves that record again, although the number is the same: `illenium/saves.lua` says it, and `Correction.saved` deletes the rows of the record. The current clothes are saved as a whole, so after any save, for example at the barber, they no longer remember a garment that is missing.

**Limit:** if another resource writes the clothes in the database by itself, wardlock does not know it. If it writes the same number, wardlock still takes it as the old garment.

List 1 has to be registered **before** the clothing packs change for the first time. If it was registered after, the numbers of the older clothes mean other garments, and wardlock cannot know it.

On 6.x the migration also runs when the list did not change, to add the collection to the clothes that do not have it.

## Automatic correction

Each time a [clothing list](clothing-list.md) is accepted, changed or not, `server/automatic.lua` corrects what is left and then lets players save again:

1. If the list changed, saves are closed before it is stored.
2. If `Correction.pending` has something, the migration runs. The console shows a summary, and at most 10 records with a problem.
3. If a record fails, or something else saved it in the meantime, it tries up to 3 times, with 2 seconds between them.
4. If saved clothes changed, it triggers `wardlock:clothesCorrected` on the server. On 5.x, the [players who are already in](illenium-appearance.md#players-who-are-already-in) load their clothes again.
5. Saves open. With paused packs, they stay closed for those garments and for the players who have them, which `Correction.pausedPlayers` finds in `wardlock_kept_garments`. A paused pack that is not on the server blocks nobody.

A restart without changes in the clothing goes straight to the last step. If the server stopped in the middle, step 2 continues the migration.

**When it does not end**, for example because the database fails, saves stay closed, and the console says why and how to try again: `wardlock list`. If another list is accepted in the middle, it starts again with the new one, and saves only open after the last one.

**Version.** 5.7.0 does not say its version in its manifest, so wardlock looks at the files of `Config.ClothingResource`: only 6.x has `server/database/starteroutfits.lua`, since 6.0.0. qb-clothing is the one whose `server.lua`, or `server/main.lua` in older ones, has its two events that save. If it finds none of them, or qb-clothing running without the [line that blocks its saves](qb-clothing.md#blocking-saves), it corrects nothing and says it.

If `config.lua` is not valid, wardlock does not start, so nothing is corrected or opened, and the console says what is wrong.

## API

```lua
local report, reason = Wardlock.Correction.run(deps, { version = 5, dryRun = true })
```

| Function | What it does |
| --- | --- |
| `Correction.setup(db)` | Creates its tables if they do not exist. `Backup.setup(db)` is also needed |
| `Correction.pending(db, version, current)` | What is left to migrate, or `nil`: `{ run, version, from, to, base, interrupted }`. `base` is the run that left the clothes in `from`, and `interrupted` has the later ones that did not finish |
| `Correction.system(version)` | What the migration needs to know of a clothing system: its tables, its conversion and its checks of columns. To add one, give it a version that no other has |
| `Correction.pausedPlayers(db, registry, version)` | The IDs that the clothing system uses for the players who have saved garments of the packs that are paused now |
| `Correction.saved(db, name, record)` | Forgets the garments of older lists of a record that a player saved again. Returns how many |
| `Correction.run(deps, options)` | Migrates, or only makes the report with `dryRun`. It waits for the database, so it runs in a thread. Returns the report, or `nil` and the reason |

`deps` has `db` (`Wardlock.Database`), `registry`, `json` (the one of FiveM) and `configErrors` (the result of `Wardlock.checkConfig`). `options.version` is 5 or 6 for illenium-appearance, and `QbClothing.VERSION`, which is 1, for qb-clothing.

It changes nothing, and gives the reason, when:

- `config.lua` is not valid, there is no list yet, or there is nothing to correct.
- On 6.x, a column is not `text` yet. The reason names the columns.
- Another migration is running, or the database fails.

## Report

| Field | Content |
| --- | --- |
| `run`, `from`, `to`, `dryRun` | Name of the run, the two lists, and whether it only looked |
| `finished` | `true` if everything was migrated. Always `false` in a dry run |
| `stopped` | Why it stopped in the middle, if it did |
| `records` | How many were `read`, `changed`, `unchanged`, `already` (done before an interruption), `skipped` (a player saved in the meantime) and `failed` |
| `garments` | How many are `converted`, `right` (nothing to do), `missing`, `paused` and `uncertain` |
| `list` | The garments that are not `right`. Equal ones are one line: `{ group, status, ped, kind, slot, number, list, to, count, example }`. `list` is the one its number belongs to |
| `problems` | Records that were not converted, and why: `{ record, reason }`. The clothes of other peds are here too |

A `missing` garment was in the old list and is not in the current one. A `paused` one is of a [paused pack](registry.md#paused-packs). An `uncertain` one could not be understood: its number is not in the list, or it is not written as expected. All of them keep their value.

## How a migration runs

1. It writes its name in `wardlock_corrections`.
2. It reads each table in pages of 100 records and converts them. On 5.x, it first writes which garments keep their number and their list. Then it writes only the records that change, through the [backup](backup.md), so the original value is always copied before.
3. When all the records are done, it writes the time in `finished_at`. After that, the same migration does not run again, so clothes that were saved later with the new numbers are not converted twice.

**If it is interrupted**, or a record fails, it stays unfinished. The next call continues it: the records that have a copy in the backup are not converted again.

**If the clothing changed before it could continue**, the records that it changed have the numbers of its list, and the others the ones of the list before. The backup says which ones it changed, so a new migration takes each record from its own list. It is also right for a record that a player saved after it was changed. Nothing is undone.

**If a player saves during the migration**, that record is not overwritten and it is in the report as `skipped`. On 5.x its numbers may be of the old list, so the migration stays unfinished and the next call tries it again. New records that are saved during the migration are taken as if they had the old numbers. For both reasons, [saves have to be blocked](illenium-appearance.md#blocking-saves-on-5x) on 5.x.

## Table `wardlock_corrections`

| Column | Type | Content |
| --- | --- | --- |
| `id` | `INT UNSIGNED` | Order |
| `run` | `VARCHAR(64)` | Name of the run, also in `wardlock_backups`: `illenium-<version>-<from>-<to>` or `qb-clothing-1-<from>-<to>` |
| `version` | `TINYINT UNSIGNED` | 5 or 6 for illenium-appearance, 1 for qb-clothing |
| `from_list`, `to_list` | `INT UNSIGNED` | The two lists |
| `started_at`, `finished_at` | `TIMESTAMP` | `finished_at` is `NULL` until it ends |

## Table `wardlock_kept_garments`

One row for each garment that a run on 5.x could not convert: `run`, `table_name`, `record`, `ped`, `kind`, `slot`, `number`, and `list`, the one its number belongs to. When a player saves the record again, its rows of the last finished run are deleted. The rows of older runs are not deleted, because undoing the last run needs the ones before it.

6.x does not write it, because its numbers do not change, but it reads the rows of the last run on 5.x.

## Undoing a correction

`server/undo.lua` puts back the clothes of before the last correction. The command is [`wardlock undo`](commands.md).

| Function | What it does |
| --- | --- |
| `Undo.list(db)` | The corrections that can be undone, the newest first: the last one that finished, and the later ones that did not |
| `Undo.run(db, run)` | Undoes one of them, and first the newer ones. Returns `{ runs, restored, kept }`, or `nil` and the reason |
| `automatic:undo(run)` | The same, with the saves closed. With a name that is not in the list, the saves stay as they were. The command uses this one |

1. Saves close.
2. The records that the correction did not change, or that were saved later, get a copy without values in `wardlock_backups`. This says that their numbers are of the new list, as in an [interrupted migration](#how-a-migration-runs).
3. `finished_at` goes back to `NULL`, so the correction counts as interrupted.
4. Each record that still has the text that wardlock left, in all its columns with clothes, gets its original value. In the same transaction, its copies and its rows of `wardlock_kept_garments` are deleted. A record that a player saved later keeps its copies, also if its text is the one of before the correction, so the next correction knows that its numbers are of the new list.
5. Saves stay closed, because the clothes have the numbers of the old list. This only matters on 5.x: 6.x saves the collection of each garment, and never asks if it can save.

If it fails after it started, saves stay closed, and the answer of the command says it.

**What a player saved later is not touched**, and it is not lost: the next correction reads it with the list it was saved with. For this reason the rows of the correction are not all deleted.

If it is interrupted, the records are right in any case, and it can be called again.

**The next start corrects the clothes again.** To avoid it, first put back the clothing packs of before, and restart the server. Without a restart, `wardlock migrate`, `wardlock list` and `wardlock confirm` also correct them right away.

**Limit.** After undoing a correction that finished, the one before cannot be undone, unless every record was put back. The records that kept the new numbers would be mixed with the old ones.

**Corrections made with 1.0.0.** That version only copied the columns that changed. If one of its corrections is undone, wardlock cannot see that a player later saved another column of the same outfit, and that outfit can end with another garment.

## Verified

The tests use tables in memory. The same code, also the automatic correction, was run on MariaDB 11 and MySQL 8.0 with made-up records in the tables of illenium-appearance: a dry run, an interruption, a paused pack that is confirmed, a change of the clothing in the middle, a pack that is removed and comes back, the change to 6.x, and undoing everything.

Undoing was tested on MariaDB 11 and MySQL 8.0 with random changes: packs that are added, removed and moved, clothes that are saved, changed and deleted, and corrections and undos that are interrupted. After each correction, every garment was still the same one. Undoing 5,000 changes among 10,000 records took 6 to 7 seconds, with the database on the same computer.

**Tested in FiveM**, on Qbox with a modified copy of 5.7.0 and MariaDB, by removing two packs that load before others: 9,854 of 10,589 records changed in 96 seconds, with oxmysql. The garments of the packs that stayed looked the same in game. In the 13,003 texts that changed, only the numbers of the garments are different: decimals and empty lists are the same.
