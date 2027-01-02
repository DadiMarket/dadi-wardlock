# Backup

wardlock copies each value to its own table, `wardlock_backups`, before changing it. The copy and the change are one transaction, and the change is taken from the copy, so a record cannot change without one.

- A record is only changed if it still has the value that wardlock read. If a player saved in the meantime, it is skipped.
- A record is only restored if it still has the value that wardlock wrote. If a player changed it later, it is kept and reported.
- Each migration or correction is a run with its own name, and it changes each record only once. To undo several, restore the newest first.

## API

`server/backup.lua` does not know the database library. The caller gives it a `db` table:

| Function | Returns |
| --- | --- |
| `db.transaction(queries)` | `true` if everything was saved. Each query is `{ query = sql, values = list }` |
| `db.query(sql, values)` | The rows |
| `db.update(sql, values)` | How many rows changed |

### `Wardlock.Backup.setup(db)`

Creates the table if it does not exist.

### `Wardlock.Backup.apply(db, run, change)`

Copies the original values of one record and changes it.

```lua
local result, reason = Wardlock.Backup.apply(db, "migration-1", {
  table = "player_outfits",
  key = "id",
  record = 7,
  columns = {
    { name = "components", from = oldComponents, to = newComponents },
    { name = "props", from = oldProps, to = newProps },
  },
})
```

| Result | Meaning |
| --- | --- |
| `"changed"` | The copy and the change were saved |
| `"skipped"` | The record no longer has the values in `from`. Nothing was written |
| `nil, reason` | The change is not valid, this run already changed the record, or the transaction failed |

- `run` has 1 to 64 characters.
- `table`, `key` and the names of the columns only accept letters, numbers and `_`, up to 64 characters, because a name cannot be a parameter of a query. Every value is a parameter.
- `record` is an integer, or a text of up to 191 characters.
- `from` can be `nil`, for a column that is `NULL`. `to` is text.
- All the columns with clothes of a record go in the same call, also the ones that do not change, with the same `from` and `to`. At least one has to change.

### `Wardlock.Backup.restore(db, run)`

Puts back the original values of a run. Returns `{ restored = 3, skipped = { { table = "player_outfits", record = "7" } } }`, or `nil` and the reason if the name of the run is not valid.

### `Wardlock.Backup.undoQueries(run, tableName, key, record, names)`

Returns the queries that put back the original values of one record and then delete its copies. They go in one transaction. If the record changed later, they do nothing, also if it now has the same text as before the change: only the copies of a record that was put back in the same transaction are deleted. [Undoing a correction](correction.md#undoing-a-correction) uses it.

## Table `wardlock_backups`

One row for each column with clothes of a record that changed, also for the columns that did not change. Without them, undoing would not see that a player saved those later.

| Column | Type | Content |
| --- | --- | --- |
| `id` | `BIGINT UNSIGNED` | Order in which the copies were made |
| `run` | `VARCHAR(64)` | Name of the migration or correction |
| `table_name`, `key_column`, `record` | `VARCHAR(64)`, `VARCHAR(64)`, `VARCHAR(191)` | Which record it was |
| `column_name` | `VARCHAR(64)` | Which column |
| `original` | `LONGTEXT` | The value before the change |
| `changed` | `LONGTEXT` | The value after the change. It is the same as `original` in a column that did not change |
| `created_at` | `TIMESTAMP` | When it was copied |

`run`, `table_name`, `record` and `column_name` are unique together. The table uses `utf8mb4_bin`, and the values are compared byte by byte, so a difference in capital letters or accents counts as a change. Before that, both sides are converted to `utf8mb4`, because illenium-appearance creates `playerskins` with `latin1`, where the same accent has other bytes.

## How a change is written

1. It counts the copies of the record in this run. If there are some, it stops.
2. In one transaction, it copies each column with `INSERT ... SELECT`, only if **all** the columns still have the value in `from`, and then updates the record by joining it with its copies.
3. It counts the copies again. If there are none, the record had changed, and the result is `"skipped"`.

`restore` uses the same update in the other direction: it only writes `original` where the record still has `changed`.

## How long the copies are kept

wardlock deletes no copies by itself, so `wardlock_backups` grows with each correction. Only undoing a correction deletes some: the ones of the records that it puts back, because their original value is in the clothes again. A lost copy cannot be recovered, and a big table can be made smaller later.

`wardlock backups` shows the runs that have copies, and an administrator can delete the ones of a run with `wardlock backups <run> yes`. Nothing recovers them. These cannot be deleted, because undoing the last run needs them:

- The copies of the last run that finished.
- The copies of the runs that did not finish and started after the finished run before that one. The last run may have started from what they changed, and after undoing it, their copies say which list each record belongs to.

Older ones can be deleted, finished or not. A run that did not finish has two more rules, because its copies say which list its records belong to:

- If a later run of the same version finished, the copies of that one go first. While that run can put back its records, it can put them back to the numbers of the one that did not finish.
- If none finished later, they cannot be deleted, because the next run reads them. This can happen after a change from 5.x to 6.x.

All the copies of a run are deleted in one query. If it fails, they all stay. The command does not delete the rows of `wardlock_kept_garments`, which undoing the last run also needs.

The copies have the clothes of players. If a player is deleted from the server, their copies stay until the run is deleted, and the server owner answers for that data.

## Verified

The tests check the queries with a fake database, and the same code was run on MariaDB 11.8 and MySQL 8.0. Making the copies was also tested inside FiveM, with oxmysql.
