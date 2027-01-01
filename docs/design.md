# Design

How wardlock works and why. It describes the first version: the [README](../README.md#features) says what it does today. Anything marked **to be verified** must be tested on a real server.

This document has the goals, the main idea and the decisions. The details of each part are in [its own document](README.md).

## Goal

Players and jobs keep the clothes they already saved. In order of importance:

1. What each player is wearing.
2. The outfits each player has saved.
3. The presets that jobs and other resources use, such as uniforms.

The numbers shown in the clothing store do not matter: they are only used when buying something new, and they may change.

## Core idea: wardlock assigns an ID to each garment

wardlock gives each garment its own permanent ID and keeps it in a registry. The game number is only where the garment is today. When numbers move, the ID stays the same and wardlock updates what players have saved.

```text
saved number -> garment ID -> current number
```

After the first version (#4), wardlock will also store the hashes of the clothing files, called [fingerprints](fingerprints.md), next to the ID. The hash is not the ID: it is a clue to find a garment again when its pack changes internally. If a file cannot be read or is encrypted, the garment still has its ID and is located by its position in the pack.

What is stored and how a garment is found again is in [Garment registry](registry.md).

## What happens with each change

| Change | What wardlock does |
| --- | --- |
| New official DLC or game build | The garments are found by collection and position |
| Another pack added, or load order changed | The same |
| Pack removed | The saved value is kept, so the clothes come back if the pack does |
| Collection renamed | It is a removed pack and a new one. The report puts them together, so its old name can be given back |
| Garments added or removed at the end of a pack | The pack is paused until an administrator confirms that the others did not move |
| Garments inserted, removed or reordered inside a pack | The pack is paused until it goes back to its previous version |

While a pack is paused, its saved clothes are not touched, and the other packs are corrected. After the first version, renamed collections and moved garments will be found by the [fingerprints of their files](fingerprints.md) (#4).

The rules are in [Paused packs](registry.md#paused-packs) and [How a garment is found again](registry.md#how-a-garment-is-found-again).

## Main limitation

A saved number can only be interpreted with the clothing list that was in place when it was saved. **wardlock must register the clothing before the game build is updated or packs are changed.** If the clothes have already shifted, start a server with the previous build and packs, and register the clothing there.

If some records were saved before the change and others after it, a single list does not work for all of them. This can also happen on 5.x between a change and the correction, because the new numbers are not known until a client connects. Clothes must not be saved during that time. See [Blocking saves on 5.x](illenium-appearance.md#blocking-saves-on-5x).

## Clothing systems

| System | Where it saves | Note |
| --- | --- | --- |
| **illenium-appearance (first)** | See [illenium-appearance](illenium-appearance.md) | Handles collections since 6.0.0, but not for data saved before that |
| qb-clothing | See [qb-clothing](qb-clothing.md) | Same tables as illenium-appearance, different format. It only saves global numbers |
| esx_skin / skinchanger | See [esx_skin / skinchanger](skinchanger.md) | One field per garment (`torso_1`, `torso_2`). It only saves global numbers |

qb-clothing and esx_skin / skinchanger come after illenium-appearance.

## Supported platform

**Only FiveM Legacy.** FiveM for GTAV Enhanced is not supported, because:

- It only supports the latest game build, so the owner cannot start a server with the previous build to register the clothing before an update, as [Main limitation](#main-limitation) requires.
- When a pack has a `stream_enhanced` folder, it loads it instead of `stream`, and the file scanner (`archive #31`) reads `stream`.

Not checked: whether the collection natives, and the order of the collections, are the same on Enhanced. The decision and its reasons are in `archive #43`.

wardlock clears what it stores by player ID when the player leaves.

**No framework.** wardlock does not depend on QBCore, Qbox, ESX or ox_core, and does not call their functions. Each adapter belongs to a clothing system, not to a framework, and works with the tables that exist, such as `playerskins` or `users`. Admin permissions use the [ACE permissions of FiveM](commands.md#permissions).

## License and support

**wardlock is open source, under the [GPL-3.0](../LICENSE).** Anyone can use, change and sell it. Whoever distributes a copy, changed or not, has to give its code under the same license. The decision is in `archive #3`.

- **No escrow.** All the files are open, so there is no list of files that the server owner can edit.
- **Numbered versions.** The number is in `fxmanifest.lua`. The [security policy](../SECURITY.md#supported-versions) says which ones get fixes.
- **Official support** comes from Dadi Market.

This is only about wardlock. The clothing packs of a server can have escrow: see [File fingerprints](fingerprints.md#reading-the-files).

## Open decisions

- What to do with the outfits that have a garment that no longer exists (#6).
