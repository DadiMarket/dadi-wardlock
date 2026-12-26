# Configuration numbers report

The blacklist and the whitelist of illenium-appearance have clothing numbers written by hand. After the clothes of the server change, a number can point to another garment. wardlock tells the administrator which numbers must be fixed. It never edits those files. The decision and its reasons are in #18.

## What is read

| File | Table | Version |
| --- | --- | --- |
| `shared/blacklist.lua` | `Config.Blacklist` | 5.x and 6.x |
| `shared/whitelist.lua` | `Config.Whitelist` | 6.x. On 5.x it does not exist, and that is not an error |

The files are read from the clothing resource, `Config.ClothingResource`, which is `illenium-appearance` by default. wardlock reads each one with `LoadResourceFile` and runs it with only an empty `Config` in its environment, so it cannot change anything in wardlock. A file that does not compile, fails when it runs, or does not have its table is reported, and the others are still checked. An empty table is right.

Only `drawables` are checked. Textures belong to the garment, and `jobs`, `gangs`, `aces` and `citizenids` are not numbers of clothes.

| Section | Slot |
| --- | --- |
| `hair` | component 2 |
| `components`: `masks`, `upperBody`, `lowerBody`, `bags`, `shoes`, `scarfAndChains`, `shirts`, `bodyArmor`, `decals`, `jackets` | components 1, 3, 4, 5, 6, 7, 8, 9, 10, 11 |
| `props`: `hats`, `glasses`, `ear`, `watches`, `bracelets` | props 0, 1, 2, 6, 7 |

`male` is `mp_m_freemode_01` and `female` is `mp_f_freemode_01`.

## Which list the numbers belong to

The numbers of a file belong to list 1, the one wardlock registered first. After the server owner fixes a file, they write the number of the current list in it, in a field apart:

```lua
Config.WardlockList = 3
```

It cannot go inside `Config.Blacklist`, because illenium-appearance 6.x goes through all the keys of that table. Each file has its own mark. See [which list a preset belongs to](presets.md#which-list-a-preset-belongs-to) for the same idea in presets.

## When and where

When a list is accepted and it changed, wardlock checks the files with the [converter](converter.md):

- If something must be fixed, the report is printed in the console.
- It is always saved in `reports/config.txt`, in the folder of wardlock, and replaced each time.

The command [`wardlock config`](commands.md) shows it again.

**To be verified** on a real server: that `SaveResourceFile` writes in the folder `reports/`, which is part of the code with a `README.md` for that reason.

## The report

```text
wardlock: numbers in the clothing configuration, compared with clothing list 3
shared/whitelist.lua: could not be read: shared/whitelist.lua:4: attempt to call a nil value (global 'vector3')
shared/blacklist.lua (numbers of list 1)
  Blacklist mp_m_freemode_01 components.jackets: 55 -> 61
  Blacklist mp_f_freemode_01 props.hats: 12 missing
40 numbers did not move
```

If a file does not have its table, because the name is written in another way or a fork uses another one, its numbers were not checked: `shared/blacklist.lua: Config.Blacklist was not found`.

| Status | What to do |
| --- | --- |
| `55 -> 61` | The garment is now number 61: write 61 |
| `missing` | The garment is no longer on the server: remove the number |
| `paused` | The pack of the garment is [paused](registry.md#paused-packs): resolve it first |
| `not in list` | The number did not exist in that list: check it, or the `Config.WardlockList` of the file |
| `unknown list` | `Config.WardlockList` names a list that does not exist |
| `invalid` | The number is not an integer |

Numbers that did not move are only counted.

## Limits

- The numbers in `shared/config.lua` are not checked: `Config.TrackerClothingOptions`, and on 6.x the `blacklist` and `whitelist` of each store, `Config.ClothingGroups` and `Config.AutoArmsOverrides`. That file uses `vector3` and `GetConvar`, so it does not run with only an empty `Config`.
- A file that never ends cannot be stopped. It is the file of the server owner, and illenium-appearance runs it too.
