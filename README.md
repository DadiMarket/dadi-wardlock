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

wardlock assigns each garment its own **permanent ID**. The number only says where the garment is today. If it moves, wardlock knows which garment it was from its ID and updates what players have saved, so they keep the same clothes and outfits.

It does not read the clothing files, so it works with open and escrowed packs.

## What it will do

- Register every garment on the server and give it an ID.
- Correct saved clothes and outfits when a game update or another pack moves the numbers.
- Warn when a pack seems to have changed internally, so an administrator can say what moved.
- Keep the original value of garments that no longer exist.

The first version will support [illenium-appearance](https://github.com/iLLeniumStudios/illenium-appearance) 5.x and 6.x.

See [docs/design.md](docs/design.md) for the details.
