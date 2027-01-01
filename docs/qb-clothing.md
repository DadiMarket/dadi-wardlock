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

## Blocking saves

As on [illenium-appearance 5.x](illenium-appearance.md#blocking-saves-on-5x), nothing can be saved until the clothes are corrected. The server owner adds one line to `server_scripts` in the `fxmanifest.lua` of qb-clothing, **before** `server.lua`. Until `3be6799` (May 19, 2026), that file is `server/main.lua`, and the version number is the same, 1.2.0:

```lua
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    '@dadi-wardlock/qb-clothing/saves.lua',
    'server.lua'
}
```

Without this line, or with it after the server file, wardlock corrects nothing on qb-clothing and the console says it: a player could save old numbers in the middle of the correction. wardlock asks the script that is running, and not the file, so **restart the server after adding the line**.

qb-clothing writes to the database directly from its events, so there is no function to wrap. `qb-clothing/saves.lua` replaces, only inside qb-clothing, the functions that register events. These are the ones that it changes:

| Event | What happens |
| --- | --- |
| `qb-clothing:saveSkin`, the current clothes | Only runs if wardlock allows it |
| `qb-clothes:saveOutfit`, an outfit | The same |
| `qb-clothes:loadPlayerSkin` | Runs as always. The script only writes down who loaded the clothes |

It asks through the export `canSave` each time. No answer means no. It asks qb-core who the player is, also in the versions without the export `GetPlayer` (before January 25, 2025). The player sees a message with `QBCore:Notify`, at most once every 5 seconds, and the console says the reason. If the line is in the wrong place, the console says that the saves are not protected. With a [paused pack](registry.md#paused-packs), only the saves that include it, and its players, are blocked.

**Players who are already in.** When the saved clothes change, who had loaded them gets a message: they have to type `/refreshskin`, a command of qb-clothing, or join again. Until then they cannot save. wardlock does not load them by itself, because with a menu open qb-clothing could go back to its copy of the old clothes (`previousSkinData`). After they ask for the clothes, saves wait 5 more seconds, because the client does not say when it put them on.

**Limits.**

- Until they load them again, those players see the garments of the old numbers.
- If another resource calls the export `reloadSkin` of qb-clothing while a menu is open, and the player cancels the menu, the old clothes come back to the memory of the client and can be saved.
- If a client takes more than 5 seconds to put on the clothes, it could save the old ones in the meantime.
- Resources that write in `playerskins` or `player_outfits` by themselves are not blocked.

**Not tested in FiveM.** The tests use fake events, and were also run with the real `server.lua` of `8cca400` and the `server/main.lua` from before `3be6799`:

```bash
LUA_PATH="./?.lua;;" lua5.4 tests/qb_clothing_saves_test.lua <folder of qb-clothing>
```

## What is not covered

- **A server that changes from one clothing system to another.** See [the migration](correction.md#which-list-the-clothes-belong-to).
- **Job outfits.** They are written by hand in `Config.Outfits` of its `config.lua`, as global numbers.
