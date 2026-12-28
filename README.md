# dadi-wardlock

A FiveM resource that keeps players from losing their clothes when clothing numbers change.

> **Status: in development.** It already protects the clothes of [illenium-appearance](https://github.com/iLLeniumStudios/illenium-appearance) 5.x and 6.x, and it can be used on a server. To install it, follow the [installation guide](docs/installation.md).

## The problem

FiveM identifies each garment by a global number, which is its position in a single list: base game clothing, official DLCs and addon packs, one after another. Clothing systems save that number.

When a pack is added or removed, the load order changes, or the game build is updated, the list shifts. The saved number stays the same, but it now points to a different garment.

| | Before | After adding a DLC with 20 garments |
| --- | --- | --- |
| Jacket 12 from the `my_pack` pack | global 412 | global 432 |
| What the player has saved | 412 | 412, which is now a different garment |

## The idea

wardlock assigns each garment its own **permanent ID**. The number only says where the garment is today. If it moves, wardlock knows which garment it was from its ID and updates what players have saved, so they keep the same clothes and outfits.

Later versions will also store a fingerprint of the clothing files, to recognize a garment when its pack changes internally (#4).

## What it does

- Registers every garment on the server and gives it an ID.
- Corrects what players are wearing and the outfits they have saved.
- Corrects the job outfits of illenium-appearance, both in the database and in its configuration.
- Offers exports so other job resources can get the current numbers of their presets.
- Keeps the original value of garments that no longer exist.
- Pauses a pack that changed inside, until the owner confirms it or puts back its previous version.

Later versions will use the fingerprints to find garments that moved because a pack was renamed or renumbered internally (#4), and will support more clothing systems.

It runs on FiveM Legacy, not on GTAV Enhanced, and does not depend on any framework: see [Supported platform](docs/design.md#supported-platform).

## What exists today

| Part | Status |
| --- | --- |
| Backup of the records before changing them, and rollback | Built and tested on MariaDB and MySQL. The correction uses it, and `wardlock undo` puts it back |
| Clothing list from the game | Built, and stored in the registry |
| Fingerprints of the clothing files | Built. Nothing uses or stores them yet |
| Permanent IDs, and the pause of the packs that changed inside | Built and tested on MariaDB and MySQL |
| Number converter | Built |
| Reading and writing the clothes of illenium-appearance | Built |
| Reading and writing the clothes of qb-clothing | Built. Nothing uses it yet |
| Blocking saves on illenium-appearance 5.x | Built, and tested in game on 5.7.0: nothing is saved or charged while blocked. The correction opens them when it ends |
| Job outfits in the configuration of illenium-appearance | Built, and tested in game on 5.7.0 |
| Export for the presets of other resources | Built, on the client and on the server, and tested in game on 5.7.0 |
| Configuration numbers report | Built |
| Migration of saved clothes, with dry run and report | Built and tested on MariaDB and MySQL |
| Correction at each start | Built, and tested in game on 5.7.0 |
| [Administrator commands](docs/commands.md) | Built, and tested in game on 5.7.0 |
| [Installation guide](docs/installation.md) | Written |

## Documents

- [Installation guide](docs/installation.md): how to install wardlock, register the clothing and change it later.
- [docs/](docs/README.md): the technical documentation: design, architecture, each part, and what is still to be verified.
- [CONTRIBUTING.md](CONTRIBUTING.md): how to report a problem or send a change, and how the project is managed.
- [AGENTS.md](AGENTS.md): the rules for contributing with an AI agent.
- [tools/check-collections](tools/check-collections/README.md) and [tools/check-files](tools/check-files/README.md): resources that test on a real server what the design takes for granted.

## Contributing

Report a problem or propose a change by opening an issue with one of its forms. Search the open and closed issues first.

A maintainer reads each new issue and accepts it with the `accepted` label, or rejects it with a comment that gives the reason. You can open a pull request at any time, but it is only merged once its issue is accepted, so ask in the issue before you start something big. [CONTRIBUTING.md](CONTRIBUTING.md#accepted-or-rejected) explains each label and the whole workflow.

## Development

Run `scripts/setup.sh` once after cloning, and `scripts/check.sh` to run the checks, which need `lua5.4`, `luacheck` and `qbx-lint`. The tests do not need the game.

## Security

Report vulnerabilities in private, as [SECURITY.md](SECURITY.md) explains.

## License

wardlock is open source, under the [GNU General Public License v3.0](LICENSE). It is published in numbered versions, with official support from Dadi Market.

Copyright (C) 2026 Dadi Market
