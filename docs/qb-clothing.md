# qb-clothing

What [qb-clothing](https://github.com/qbcore-fivem/qb-clothing) saves, and how wardlock reads and writes it. The points below come from reading its code (version 1.2.0, `main` at `8cca400`, August 2026), not from running it.

## What it saves

| Data | Table | Key | Ped model | Column |
| --- | --- | --- | --- | --- |
| Current clothes | `playerskins` | `id` | column `model` | `skin` |
| Player outfits | `player_outfits` | `id` | column `model` | `skin` |

illenium-appearance uses tables with the same names. In `playerskins` it uses the same column with another format, and in `player_outfits` it has `components` and `props` instead of `skin`.

- **The ped is a hash.** `model` has the number that `GetEntityModel` gives, not the name: `1885233650` is `mp_m_freemode_01`, and `-1667301416` is `mp_f_freemode_01`.
- **Only global numbers.** It does not know collections, so nothing it saves is stable by itself.
- **Saving the current clothes** deletes the row of the player and inserts another one, so its `id` changes each time.

### Format of `skin`

An object with one entry for each part, the same in both tables:

```json
{ "torso2": { "item": 412, "texture": 2, "defaultItem": 0, "defaultTexture": 0 } }
```

`item` is the global number. These parts are garments:

| Component | Name | Component | Name | Prop | Name |
| --- | --- | --- | --- | --- | --- |
| 1 | `mask` | 7 | `accessory` | 0 | `hat` |
| 2 | `hair` | 8 | `t-shirt` | 1 | `glass` |
| 3 | `arms` | 9 | `vest` | 2 | `ear` |
| 4 | `pants` | 10 | `decals` | 6 | `watch` |
| 5 | `bag` | 11 | `torso2` | 7 | `bracelet` |
| 6 | `shoes` | | | | |

- In `hair`, `texture` is the color.
- The other parts, such as `face`, `beard`, `eye_color` or `nose_0`, also have `item`, but it is not a clothing number. Component 0 is always 0 and is not saved.
- **A prop with number 0 is nothing**, the same as `-1`: when the clothes are loaded, qb-clothing takes it off. In a component, 0 is a garment.
- An outfit has all the parts, also the hair and the face.

## Adapter

`server/qb_clothing.lua` turns the saved text of a column into its new text. It does not read or write the database, and it receives the converter and the JSON functions.

- `QbClothing.tables()`: the tables and columns, in the same form as `Illenium.tables`.
- `QbClothing.system()`: what the [migration](correction.md) needs to use this adapter.
- `QbClothing.convert(text, model, convert, json)`: the new text of a column, or nothing if there is nothing to write, and what happened with each garment. The result is the same as the one of `Illenium.convert`.

What changes:

- Only `item`, in the parts that are garments. The texture and everything else stay the same.
- A garment that cannot be converted keeps its value and is reported, and the rest of the record is converted.
- A record that is empty, cannot be read, has the format of another clothing system or belongs to another ped is not written, and the reason is returned.
- The ped can be the hash, with or without sign, or the name.

## What is not covered

- **Running the migration on a server.** The [migration](correction.md) and the undo work with the tables of qb-clothing, but the server does not run them yet: without the block of saves (#2), old numbers could be saved during them.
- **Saves during the correction.** Each client keeps its clothes in memory (`skinData`) and saves all of them. A player who was connected before the correction, or who saves between a change of the clothing and the correction, writes the old numbers again. The [block of saves](illenium-appearance.md#blocking-saves-on-5x) only exists for illenium-appearance 5.x. The one for qb-clothing is #2.
- **Job outfits.** They are written by hand in `Config.Outfits` of its `config.lua`, as global numbers.
