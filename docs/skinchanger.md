# esx_skin / skinchanger

What [esx_skin and skinchanger](https://github.com/esx-framework/esx_core) save, and how wardlock reads and writes it. The points below come from reading their code (version 1.16.3, at `03c3fc7`, October 2026), not from running it.

## What they save

| Data | Table | Key | Ped model | Column |
| --- | --- | --- | --- | --- |
| Current clothes | `users` | `identifier` | `sex` inside `skin` | `skin` |
| Uniforms | `job_grades` | `id` | the column | `skin_male`, `skin_female` |

On ESX, illenium-appearance uses the same column of `users` with another format.

- **The ped is a number.** `sex` is 0 for `mp_m_freemode_01` and 1 for `mp_f_freemode_01`. skinchanger loads no other ped.
- **Only global numbers.** They do not know collections, so nothing they save is stable by itself.

### Format

An object with one field for each value, and not one for each garment:

```json
{ "sex": 0, "torso_1": 412, "torso_2": 2, "arms": 15, "arms_2": 0 }
```

The field that ends in `_1` is the global number, and the one in `_2` is the texture. `arms` has no `_1`. These fields are garments:

| Component | Field | Component | Field | Prop | Field |
| --- | --- | --- | --- | --- | --- |
| 1 | `mask_1` | 7 | `chain_1` | 0 | `helmet_1` |
| 2 | `hair_1` | 8 | `tshirt_1` | 1 | `glasses_1` |
| 3 | `arms` | 9 | `bproof_1` | 2 | `ears_1` |
| 4 | `pants_1` | 10 | `decals_1` | 6 | `watches_1` |
| 5 | `bags_1` | 11 | `torso_1` | 7 | `bracelets_1` |
| 6 | `shoes_1` | | | | |

- The other fields that end in `_1`, such as `beard_1`, `makeup_1` or `nose_1`, are not clothing numbers.
- **A prop with `-1` is nothing.** 0 is a garment, and not nothing as in [qb-clothing](qb-clothing.md).
- **Uniforms** only have the garments of the uniform. A job without one has `{}`. skinchanger ignores their `sex`, their hair and their face.

## Adapter

`server/skinchanger.lua` turns the saved text of a column into its new text. It does not read or write the database, and it receives the converter and the JSON functions.

- `Skinchanger.tables()`: the tables and columns, in the same form as `Illenium.tables`. `part` is `skin` for a player, and `male` or `female` for a uniform.
- `Skinchanger.convert(part, text, convert, json)`: the new text of a column, or nothing if there is nothing to write, and what happened with each garment. The result is the same as the one of `Illenium.convert`.

What changes:

- Only the fields of the table above. In a uniform, `hair_1` stays the same, because nothing uses it.
- A garment that cannot be converted keeps its value and is reported, and the rest of the record is converted.
- A record that is empty, cannot be read, has the format of another clothing system or belongs to another ped is not written, and the reason is returned.

## What is not covered

- **Running it on a server.** Nothing uses this adapter yet. That is #51.
- **Outfits that other resources save**, for example in a wardrobe. They are not in the code that was read.
- **Numbers in `config.lua` files**, such as `Config.BackpackWeight` of esx_skin, which are written by hand.
