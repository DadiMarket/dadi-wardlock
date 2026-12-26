# Number converter

Translates a number saved with one clothing list to the number that the same garment has in the current one. It is in `server/converter.lua`, has no natives, and does not read or write the database.

## API

```lua
local converter = Wardlock.Converter.new(source)
local result = converter:convert(list, ped, kind, slot, number)
```

| Parameter | Content |
| --- | --- |
| `list` | Number of the list that the saved number belongs to: 1, 2, 3… |
| `ped` | `mp_m_freemode_01` or `mp_f_freemode_01` |
| `kind` | `"component"` or `"prop"` |
| `slot` | Slot of the game, starting with 0 |
| `number` | The saved number |

`convert` never raises an error because of the saved data, and does not change what it receives. It returns a table:

| Field | Content |
| --- | --- |
| `number` | The current number, or the original one if it cannot be converted. It can always be saved |
| `status` | What happened, see below |
| `id` | ID of the garment, with `"ok"`, `"missing"`, and `"paused"` if it is known |
| `collection`, `index` | Its position. Only `collection` if its pack was paused in the list of the number. Otherwise its current one, with `"ok"`, and with `"missing"` and `"paused"` if the registry has one |

| Status | Meaning |
| --- | --- |
| `"ok"` | Converted. The number can be the same as before |
| `"none"` | The number is `-1`: nothing is worn |
| `"unknown list"` | The list of the number, or the current one, does not exist |
| `"not in list"` | The list does not have that number, ped or slot, or the garment has no ID |
| `"missing"` | The garment is known, but it is not in the current list, for example because its pack was removed |
| `"paused"` | Its pack is [paused](registry.md#paused-packs), or it was in the list of the number, so nobody knows which garment it is |

A decoder of JSON can give `12.0` instead of `12`. It is accepted, and the result is an integer. A number with decimals, or something that is not a number, is `"not in list"`.

## Source

The converter receives what it needs from the registry:

| Field | Content |
| --- | --- |
| `source.current` | Number of the current list. It is read in each conversion, so it can change |
| `source.list(number)` | The list, in the [format of the clothing list](clothing-list.md#format), or `nil` |
| `source.idAt(number, ped, kind, slot, collection, index)` | ID of the garment that had that position in that list, or `nil` |
| `source.positionOf(id)` | Its current collection and index, or `nil` |
| `source.isPaused(number, ped, collection)` | If a pack was paused in that list |

`Wardlock.registry:source()` gives the one of the [garment registry](registry.md).

A stored list must not change, because the converter remembers what it calculates from it. A list that does not exist is asked for again the next time.

## How it converts

1. In the list of the number, it adds the garments of each collection of the slot to know where each one starts, and finds the collection and the local index.
2. The registry gives the ID that had that position in that list.
3. The registry gives the current position of that ID. It can be another index or another collection, if the pack changed.
4. In the current list, the number is where that collection starts plus the index.

Step 1 is calculated once for each list, ped and slot. After that, a conversion is a binary search.

For example, in a slot:

| Collection | Garments in list 1 | Starts at | Garments in list 2 | Starts at |
| --- | --- | --- | --- | --- |
| `""` | 400 | 0 | 400 | 0 |
| `new_dlc` | | | 20 | 400 |
| `my_pack` | 30 | 400 | 30 | 420 |

Number 412 of list 1 is garment 12 of `my_pack`. In list 2 it is 420 + 12 = 432.
