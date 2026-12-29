# Job presets and other resources

Uniforms are handled in one of three ways, depending on where they are stored:

| Where the preset is | Example | What wardlock does |
| --- | --- | --- |
| Database | `management_outfits`, `job_grades` | Corrects the saved record, like a player outfit |
| illenium-appearance job outfits | `Config.Outfits` | Injects the current numbers in memory |
| Lua configuration of another resource | The `config.lua` of a police job | Offers exports that the resource calls |

wardlock never rewrites the files of other resources.

## Injection in illenium-appearance

illenium-appearance keeps `Config.Outfits` in a table and reads it each time a player opens the job outfits. `illenium/outfits.lua` runs inside illenium-appearance and replaces that table with a copy that has the current numbers. The file on disk does not change.

The server owner adds one line to the `fxmanifest.lua` of illenium-appearance, after `shared/config.lua`:

```lua
shared_scripts {
  "shared/config.lua",
  "@dadi-wardlock/illenium/outfits.lua",
  -- the other files of illenium-appearance, without changes
}
```

Then run `refresh` and restart illenium-appearance. The folder of wardlock can have another name, and the line stays the same. The script reads the real name from the convar `wardlock_resource`. wardlock has to start before illenium-appearance, so the clients already have its files.

It works the same on 5.x and 6.x, on the client and on the server. 5.7.0 only reads the outfits on the client, and 6.x also on the server, for the outfits of a group.

- **Conversion.** Each preset goes through the [export](#exports-for-other-resources) `convertPreset`, with the model of its gender: `Male` or `Female`. The [mark](#which-list-a-preset-belongs-to) of a preset says its list.
- **When.** At the start, and each time wardlock accepts a clothing list. wardlock says it with the event `wardlock:presetsReady`, on each side. It is a local event, so a client cannot send it to the server. The conversion always starts from the numbers of the file.
- **Before it is ready.** An old number could show another garment, so it is never shown. Whoever reads the outfits waits up to 10 seconds. After that there are no job outfits, and the player sees a message.
- **Report.** The console of the server lists the presets with garments that keep their number, and why. At most 20 are printed.
- **`Config.BossManagedOutfits`.** With this option the outfits are in the database and `Config.Outfits` is not used, so the script does nothing.

**Limits.**

- With `Config.PersistUniforms`, illenium-appearance puts the uniform back on when a player loads. If the numbers take more than 10 seconds, it gives an error in the console of the client and the player keeps their normal clothes.
- If wardlock is not started, there are no job outfits.
- Code that goes through all of `Config.Outfits` with `pairs` before it is ready finds nothing. 5.7.0 and 6.0.1 do not do it.

Tried outside FiveM with the configuration and the outfit code of 5.7.0 and 6.0.1. **Tested in game** on a modified copy of 5.7.0: after two packs were removed, the jacket of a job outfit was still the same one, and the garments of the removed packs were reported in the console.

## Exports for other resources

Job resources that write presets in their own `config.lua` call an export before applying them. It receives the preset as it is written and returns it with the current numbers.

- It works on the client and on the server.
- It accepts the usual formats: `components` and `props` lists, and named garments such as `torso2` with `item` and `texture`.
- A garment that is not found is returned unchanged and marked, so the resource can decide what to do.

The resource must be editable. If its code is encrypted, only its author can add the call. The decision and its reasons are in `archive #33`.

### API

The exports also answer to `dadi-wardlock` if the folder was renamed. After restarting a renamed wardlock, restart the resources that call them by that name: they keep the old reference.

```lua
local converted, problems = exports["dadi-wardlock"]:convertPreset(preset, { model = "mp_m_freemode_01", list = 2 })
```

- `converted` is a copy of the preset with the current numbers. The preset that was received is never modified.
- `problems` is a list, empty when everything was converted. Each one is `{ key = "torso2", number = 317, status = "missing" }`: the garment keeps its number in `converted`. The preset itself is not marked, so the resource can still give it to its clothing system.
- `model` is required on the server. On the client, without it, the model of the player's ped is used.
- `list` is the [list of the preset](#which-list-a-preset-belongs-to) when the preset has no mark.

When nothing can be converted, `converted` is an unchanged copy and `problems` has one entry, without `key`:

| Status | Why |
| --- | --- |
| `not ready` | The list of this start is not accepted yet. Before that, an old number could look right |
| `unknown list` | The list of the preset does not exist |
| `unknown model` | The model is not one of the freemode peds |
| `invalid preset` | The preset is not a plain table: it is not a table, or it has a metatable |

A garment can have the statuses of the [converter](converter.md) (`missing`, `not in list`, `unknown list`), `paused` when its [pack is paused](registry.md#paused-packs), or `invalid` when its number is not written as expected.

### Formats

| Format | Example | Number that changes |
| --- | --- | --- |
| Lists | `components = { { component_id = 11, drawable = 55, texture = 0 } }`, `props = { { prop_id = 0, drawable = 10, texture = 0 } }` | `drawable` |
| Named garments, at the top of the preset or in `outfitData` | `torso2 = { item = 317, texture = 0 }` | `item` |

The names and their slots are the ones of illenium-appearance:

| Name | Slot | Name | Slot |
| --- | --- | --- | --- |
| `mask` | component 1 | `vest` | component 9 |
| `arms` | component 3 | `decals` | component 10 |
| `pants` | component 4 | `torso2` | component 11 |
| `bag` | component 5 | `hat` | prop 0 |
| `shoes` | component 6 | `glass` | prop 1 |
| `accessory` | component 7 | `ear` | prop 2 |
| `t-shirt` | component 8 | `watch`, `bracelet` | prop 6, prop 7 (6.x) |

The texture is not changed, because it belongs to the garment. Any other field, and any name that is not in the table, is copied as it is.

The lists are read by their integer keys in order, so a list with holes, or with the slots as keys (`props = { [0] = ... }`), is converted whole. The key of a problem is that integer key.

A table with a metatable is not copied: `converted` has the same table. A function that crosses an export is such a table, and a copy would delete its reference twice.

### On the client

The converter only runs on the server. When a list is accepted, the server sends a table of ranges once to each client that is ready, and to the others when they are, for each list, model and slot: the first number, how many, and how much they moved, or their status. Most packs move as a whole, so they are one range, and a garment that moved inside its pack is a range of one. The export of the client answers from it at once. Until it arrives, it gives `not ready`.

## Which list a preset belongs to

A number in a configuration file only makes sense with the clothing list that was in place when it was written. By default, wardlock uses the first list it registered. A preset written later must say which list it uses, or its numbers would be converted twice.

Each clothing list has a short number: 1, 2, 3 and so on. The list of a preset is chosen in this order:

1. **The mark in the preset,** `wardlock = 3`. It is for presets added to a configuration that already existed.
2. **The option in the export call,** `{ list = 3 }`. It is for a resource installed later, with all its presets from the same list.
3. **List 1,** if there is no mark. It covers everything written before wardlock was installed.

```lua
{
  name = "New uniform",
  wardlock = 3,
  outfitData = { ["torso2"] = { item = 317, texture = 0 } },
  grades = { 0, 1 },
}
```

The server owner asks wardlock for the number of the current list and writes it in the new preset. It does not have to be changed later, because wardlock always converts from that list to the current one.

- If a garment is not in the list of the preset, it is left unchanged and reported, because the mark is probably missing.
- If the list does not exist, nothing is changed and it is reported.
- After editing an old preset by hand, all its numbers must be from the current list, and the mark too. One mark cannot describe numbers from two lists.

**Known limit.** If the mark is missing and the number also exists in list 1, wardlock cannot notice it and shows another garment.

The mark is not in the configuration of wardlock, because it would have to identify each preset by its name or position, and would be lost when the preset is renamed or moved.

In the code of illenium-appearance 5.7.0 and 6.0.1, an extra field in a preset has no effect. **Tested in game** on 5.7.0. **To be verified** on 6.0.1.
