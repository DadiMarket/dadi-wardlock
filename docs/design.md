# Design

Initial proposal. None of this is implemented yet. Anything marked **to be verified** must be tested on a real server.

## Garment identity

`model + type (component or prop) + slot + collection + local index + texture`

Base game clothing uses the `""` collection. For props, `-1` means nothing is worn, and it is kept as is.

The [Cfx.re manual](https://docs.fivem.net/docs/scripting-manual/using-new-game-features/collection-based-natives/) describes the collection natives. They only exist on the client, so the server cannot read the catalog on its own.

## Parts

1. **Catalog snapshot.** A client goes through the collections of the male and female freemode peds, and sends the server the order of the collections and how many garments each one has per slot. Only an administrator can start it.
2. **Converter.** Pure logic, no natives: given a snapshot, it translates a global number to collection + local index, and back. It can be tested outside the game.
3. **Adapters.** They read and write the format of each clothing system.
4. **Migration.** With a backup, a dry run mode, a report and rollback.
5. **Correction when the catalog changes.** Compares the previous snapshot with the current one and recalculates the saved numbers.

## Main limitation

A global number can only be interpreted with the catalog that was in place when it was saved. **The snapshot must be taken before updating the game build or changing packs.** If the clothes have already shifted, start a server with the previous build and packs, and take the snapshot there.

If some records were saved before the change and others after it, a single snapshot does not work for all of them.

## What collections do not cover

They protect against new DLCs, added or removed packs, and load order changes. They do not help when the pack itself changes internally:

- The collection is renamed.
- Garments are removed or inserted in the middle, and the rest are renumbered.
- Several packs are merged into one.

The proposal for these cases is a **hash registry**: identify each garment by the contents of its files and detect where it moved. **To be verified:** whether the resource can read the `stream` files, and whether hashes work with escrowed packs.

## Clothing systems

| System | Where it saves | Note |
| --- | --- | --- |
| illenium-appearance | `playerskins`, `player_outfits` | Its `main` branch already handles collections; old data and older versions would still need covering |
| qb-clothing | `playerskins`, `player_outfits` | Same tables, different format |
| esx_skin / skinchanger | `users.skin`, uniforms in `job_grades` | One field per garment (`torso_1`, `torso_2`) |

## Open decisions

- Which clothing system to support first.
- Whether the hash registry is part of the first version.
- Whether to sell it with escrow or release it as open source, and under which license.
