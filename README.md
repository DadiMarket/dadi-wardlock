# dadi-wardlock

A FiveM resource that keeps players from losing their clothes when clothing numbers change.

> **Status: in design.** There is no code to install yet.

## The problem

FiveM identifies each garment by a global number, which is its position in a single list: base game clothing, official DLCs and addon packs, one after another. Clothing systems save that number.

When a pack is added or removed, the load order changes, or the game build is updated, the list shifts. The saved number stays the same, but it now points to a different garment.

| | Before | After adding a DLC with 20 garments |
| --- | --- | --- |
| Jacket 12 from the `my_pack` pack | global 412 | global 432 |
| What the player has saved | 412 | 412, which is now a different garment |

## The idea

Give each garment a permanent ID based on a **hash of its files**. The number only says where the garment is today. If it moves, wardlock finds the same hash in its new place and updates what players have saved, so they keep the same clothes and outfits.

## What it will do

- Register every garment on the server with its hash.
- Detect garments that moved, even if a pack was renamed or renumbered internally.
- Correct clothes and outfits that are already saved.
- Report garments that no longer exist, without deleting what the player had.

The first version will support [illenium-appearance](https://github.com/iLLeniumStudios/illenium-appearance) 5.x and 6.x.

See [docs/design.md](docs/design.md) for the details.
