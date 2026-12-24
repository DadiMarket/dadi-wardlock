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

Save each garment by its **collection** (the pack's internal name) and its **index within that collection**, and work out the global number on every load. `my_pack` + `12` is still the same jacket even if everything around it moves.

## What it will do

- Take a snapshot of the server's clothing catalog.
- Convert clothes that are already saved, using that snapshot.
- Correct the numbers when the catalog changes.
- Report garments that no longer exist, without deleting what the player had.

See [docs/design.md](docs/design.md) for the details.
