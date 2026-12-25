# Migration

`server/correction.lua` moves the saved clothes of illenium-appearance from the list they were saved with to the current one, with a dry run and a report. Nothing calls it yet: the correction at each start (#11) and the commands (#15) will do it.

## Which list the clothes belong to

| Version | List of the saved numbers |
| --- | --- |
| 5.x | The one of the last finished migration, or list 1 if there was none |
| 6.x | The clothes with a collection already say which garment they are. The ones without it are from before 6.x, so their list is the same as on 5.x |

A garment that could not be converted keeps its number, which is still of the list it was in. The next migrations remember it, in `wardlock_kept_garments`: if its pack comes back, it is the same garment again, although another pack had that number in the meantime. This stops when the saved number changes. **Limit:** if a player chooses, in the same outfit and slot, a garment that has exactly that number, wardlock still takes it as the old one.

List 1 has to be registered **before** the clothing packs change for the first time. If it was registered after, the numbers of the older clothes mean other garments, and wardlock cannot know it.

On 6.x the migration also runs when the list did not change, to add the collection to the clothes that do not have it.

## API

```lua
local report, reason = Wardlock.Correction.run(deps, { version = 5, dryRun = true })
```

| Function | What it does |
| --- | --- |
| `Correction.setup(db)` | Creates its tables if they do not exist. `Backup.setup(db)` is also needed |
| `Correction.pending(db, version, current)` | What is left to migrate, or `nil`: `{ run, version, from, to, base, interrupted }`. `base` is the run that left the clothes in `from`, and `interrupted` has the later ones that did not finish |
| `Correction.run(deps, options)` | Migrates, or only makes the report with `dryRun`. It waits for the database, so it runs in a thread. Returns the report, or `nil` and the reason |

`deps` has `db` (`Wardlock.Database`), `registry`, `json` (the one of FiveM) and `configErrors` (the result of `Wardlock.checkConfig`). `options.version` is 5 or 6.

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
| `run` | `VARCHAR(64)` | Name of the run, also in `wardlock_backups`: `illenium-<version>-<from>-<to>` |
| `version` | `TINYINT UNSIGNED` | 5 or 6 |
| `from_list`, `to_list` | `INT UNSIGNED` | The two lists |
| `started_at`, `finished_at` | `TIMESTAMP` | `finished_at` is `NULL` until it ends |

## Table `wardlock_kept_garments`

One row for each garment that a run on 5.x could not convert: `run`, `table_name`, `record`, `ped`, `kind`, `slot`, `number`, and `list`, the one its number belongs to. The rows of older runs are not deleted, because undoing the last run needs the ones before it.

6.x does not write it, because its numbers do not change, but it reads the rows of the last run on 5.x.

## Undoing a migration

`Backup.restore` does not change these two tables. After undoing a migration, wardlock still takes the clothes as migrated. The command that does it (#15) also has to delete the rows of that run in `wardlock_corrections`, `wardlock_kept_garments` and `wardlock_backups`, or the same migration would skip those records.

## Verified

The tests use tables in memory. The same code was run on MariaDB 11 and MySQL 8.0 with made-up records in the tables of illenium-appearance: a dry run, an interruption, a change of the clothing in the middle, a pack that is removed and comes back, the change to 6.x, and undoing everything.

**To be verified** inside FiveM, before it writes real clothes (#11): that `json` reads and writes empty lists, `null` and decimals without changing them, and that oxmysql returns the values as text.
