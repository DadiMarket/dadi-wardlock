# Design

Initial proposal. None of this is implemented yet. Anything marked **to be verified** must be tested on a real server.

## Core idea: wardlock assigns an ID to each garment

wardlock gives each garment its own permanent ID and keeps it in a registry. The game number is only where the garment is today. When numbers move, the ID stays the same and wardlock updates what players have saved.

```text
saved number -> garment ID -> current number
```

wardlock does not read or hash the clothing files, so it works the same with open and escrowed packs.

### What the registry stores

| Field | Example |
| --- | --- |
| Garment ID | `a81f3c...` |
| Ped model | `mp_m_freemode_01` |
| Type and slot | component 11 |
| Collection and local index | `my_pack`, 12 |
| Number of textures | 4 |
| Current global number | 432 |

The collection is the internal name of the pack. FiveM provides it together with the position of the garment inside the pack, and neither changes when other packs or DLCs are added. That is how wardlock knows that number 432 today is the garment that was 412 yesterday.

The ID is generated once, when the garment is first seen, and must be unique. After that, the registry is the reference: the ID is not calculated again.

For props, `-1` means nothing is worn. It has no ID and is kept as is.

## Clothing list

wardlock needs to know which garments exist and which number each one has. It asks the game, through the [collection natives](https://docs.fivem.net/docs/scripting-manual/using-new-game-features/collection-based-natives/), and gets a plain list of names and numbers. No images are involved.

These natives only exist on the client, so a connected client has to read the list and send it to the server. The server validates it before using it.

## Parts

1. **Clothing list (client).** Goes through the collections of the male and female freemode peds and sends the list to the server.
2. **Garment registry (server).** Assigns an ID to each new garment, updates the current numbers, and keeps the previous lists.
3. **Converter.** Pure logic, no natives: translates a saved number to a garment ID, and the ID to the current number. It can be tested outside the game.
4. **Adapters.** They read and write the format of each clothing system.
5. **Migration and correction.** With a backup, a dry run mode, a report and rollback.

## What happens with each change

| Change | Result |
| --- | --- |
| New official DLC or game build | Corrected automatically |
| Pack added, or load order changed | Corrected automatically |
| Pack removed | The saved value is kept, so the clothes come back if the pack does |
| Garments added at the end of a pack | They get new IDs; the rest are not affected |
| Collection renamed | An administrator tells wardlock the new name, and the IDs are kept |
| Garments inserted, removed or reordered inside a pack | An administrator has to say which ones moved |

In the last two cases the game gives no information that identifies the garment. wardlock warns when a collection disappears, or when the number of garments or textures changes, but it cannot detect every case: if two garments with the same number of textures swap places, nothing looks different.

Comparing the files could automate part of this. It is left out of the first version because escrow encrypts the models.

## Main limitation

A saved number can only be interpreted with the clothing list that was in place when it was saved. **wardlock must register the clothing before the game build is updated or packs are changed.** If the clothes have already shifted, start a server with the previous build and packs, and register the clothing there.

If some records were saved before the change and others after it, a single list does not work for all of them. This can also happen on 5.x between a change and the correction, because the new numbers are not known until a client connects. Clothes must not be saved during that time. **How to block it is still to be designed.**

## Clothing systems

| System | Where it saves | Note |
| --- | --- | --- |
| **illenium-appearance (first)** | See below | Handles collections since 6.0.0, but not for data saved before that |
| qb-clothing | `playerskins`, `player_outfits` | Same tables, different format |
| esx_skin / skinchanger | `users.skin`, uniforms in `job_grades` | One field per garment (`torso_1`, `torso_2`) |

qb-clothing and esx_skin / skinchanger come after illenium-appearance.

## First target: illenium-appearance

Chosen because it is the most used clothing system according to 5metrics. The points below come from reading its code (releases 5.7.0 and 6.0.1, and `main` at `4634a61`), not from running it.

### What each version does

| Version | Released | How it saves a garment |
| --- | --- | --- |
| 5.7.0 | December 2024 | Global number only (`drawable`, `texture`) |
| 6.0.0 and later | December 2026 | Also saves `collection`, `localIndex` and `collectionDrawable` |

**The first version covers both 5.x and 6.x.**

From 6.0.0 on, illenium-appearance keeps newly saved clothes stable by itself. These gaps remain:

1. **Clothes saved before 6.0.0** have no collection. They only get one when the player saves again, and by then the number may already point to another garment.
2. **Servers that stay on 5.x** have no protection at all.
3. **Missing collections.** If the pack is not loaded, 6.x falls back to the saved global number, which may show a different garment.
4. **Packs that change internally.** If a collection is renamed or its garments are renumbered, the saved collection and local index point to the wrong place.
5. **Numbers in configuration files**, such as uniforms, blacklists and whitelists, are written by hand as global numbers. Only clothing groups accept a collection.

### What wardlock does in each case

- **6.x:** use the registry to add the three collection fields to old records and leave `drawable` untouched. When an administrator reports that a garment moved within its pack, update `collection` and `localIndex`. illenium-appearance then resolves the right garment by itself. `collectionDrawable` must be equal to `drawable`, or the collection is ignored.
- **5.x:** recalculate `drawable` whenever the clothing list changes, because this version ignores the collection fields.
- **Configuration files:** report the affected numbers and their new value, without editing the files.

### Data to cover

| Data | Where |
| --- | --- |
| Current clothes | `playerskins.skin` (QBCore, Qbox, ox_core), `users.skin` (ESX) |
| Player outfits | `player_outfits.components`, `player_outfits.props` |
| Job and gang outfits | `management_outfits.components`, `management_outfits.props` |
| Starter outfits (6.x) | `starter_outfits.components`, `starter_outfits.props` |

Hair is also a drawable (component 2). It is stored apart, in `hair.style`.

Clothing as items (6.x) also stores pieces in `player_worn_clothing` and in inventory metadata. It was added together with collections, so it is left out of the first version.

On 5.7.0 the outfit columns are `varchar(1500)` and `varchar(1000)`. They must be `text` before adding the collection fields, or the data may not fit.

## Open decisions

- Whether to sell it with escrow or release it as open source, and under which license.
