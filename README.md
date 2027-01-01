# dadi-wardlock

[![License: GPL v3](https://img.shields.io/badge/license-GPL--3.0-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/DadiMarket/dadi-wardlock)](https://github.com/DadiMarket/dadi-wardlock/releases)

A FiveM resource that keeps players from losing their clothes when clothing numbers change.

When you add or remove a clothing pack, change the load order or update the game build, the saved clothes of your players point to other garments. wardlock gives each garment a permanent ID and corrects what players have saved, so they keep the same clothes and outfits.

> **Supports** [illenium-appearance](https://github.com/iLLeniumStudios/illenium-appearance) 5.x and 6.x, and [qb-clothing](https://github.com/qbcore-framework/qb-clothing), which [is installed in another way](docs/installation.md#with-qb-clothing) and has not been tested in the game yet. esx_skin / skinchanger (#51) comes in a later version.

## Why

FiveM identifies each garment by its position in one global list: base game clothing, official DLCs and addon packs, one after another. Clothing systems save that number. When the list shifts, the saved number stays the same but points to another garment:

| | Before | After adding a DLC with 20 garments |
| --- | --- | --- |
| Jacket 12 of the `my_pack` pack | global 412 | global 432 |
| What the player has saved | 412 | 412, now a different garment |

## Features

- Corrects the clothes players are wearing and their saved outfits at each start, after the clothing changed.
- Corrects the job outfits of illenium-appearance, in the database and in its configuration, without editing its files.
- Blocks saves on illenium-appearance 5.x while the clothes are being corrected, so no save mixes two lists.
- Backs up every record before changing it, and `wardlock undo <name>` undoes the last correction.
- Pauses a pack whose number of garments or textures changed, until you confirm it or put its previous version back.
- Keeps the value of garments that are no longer on the server, so they come back with their pack.
- Reports the clothing numbers of the configuration that point to another garment now.
- Exports for other job resources, to get the current numbers of their presets.

## Requirements

- FiveM Legacy. FiveM for GTAV Enhanced is not supported.
- [oxmysql](https://github.com/overextended/oxmysql), with MariaDB or MySQL.
- [illenium-appearance](https://github.com/iLLeniumStudios/illenium-appearance) 5.x or 6.x, or qb-clothing.

No framework is needed: it works on QBCore, Qbox, ESX and ox_core through the tables of illenium-appearance.

## Quick start

**Install wardlock before you change packs or update the game build.** It has to register the clothing with which your players saved their clothes.

1. Download `dadi-wardlock-<version>.zip` from the [releases](https://github.com/DadiMarket/dadi-wardlock/releases) and extract it in your `resources` folder.
2. If you renamed the folder of illenium-appearance, write its name in `ClothingResource` in `config.lua`.
3. In `server.cfg`:

   ```cfg
   ensure oxmysql
   ensure dadi-wardlock
   ensure illenium-appearance

   add_ace group.admin command.wardlock allow
   ```

4. In the `fxmanifest.lua` of illenium-appearance, add `"@dadi-wardlock/illenium/outfits.lua"` right after `"shared/config.lua"` in `shared_scripts`, and `"@dadi-wardlock/illenium/saves.lua"` as the last of `server_scripts`.
5. Restart the server. On illenium-appearance 5.x, the console must say `[wardlock] saves of illenium-appearance are blocked until wardlock allows them`: if it does not, the line of `saves.lua` did not load, and saves are not protected.
6. Join as an administrator. The console says `[wardlock] clothing list 1 ready`.

From then on, each time the clothing changes, restart the server and join as an administrator: wardlock then corrects the saved clothes. The [installation guide](docs/installation.md) explains each step, what to do if the clothes already changed, and how to handle paused packs.

## Commands

Run them in the server console, or in game with the `command.wardlock` permission.

| Command | What it does |
| --- | --- |
| `wardlock status` | Shows the current clothing list, the saves, the paused packs and the last correction |
| `wardlock dryrun` | Shows what a correction would change, without changing it |
| `wardlock undo` | Lists the corrections that can be undone; `wardlock undo <name>` undoes one |
| `wardlock packs` | Shows the paused packs and what changed in them |
| `wardlock config` | Checks the clothing numbers of the configuration again |

All the commands are in [docs/commands.md](docs/commands.md).

## Documentation

- [Installation guide](docs/installation.md): install, register the clothing, and change it later.
- [Commands](docs/commands.md): every administrator command and its permission.
- [docs/](docs/README.md): design, architecture and each part of wardlock.

## Contributing

Report a problem or propose a change by opening an [issue](https://github.com/DadiMarket/dadi-wardlock/issues/new/choose) with one of its forms. A maintainer accepts it with the `accepted` label, or rejects it with a comment that gives the reason. A pull request is merged only once its issue is accepted, so ask in the issue before you start something big.

Read [CONTRIBUTING.md](CONTRIBUTING.md) for the workflow, and [AGENTS.md](AGENTS.md) if you work with an AI agent. To work on the code, run `scripts/setup.sh` once after cloning, and `scripts/check.sh` for the checks.

## Security

Report vulnerabilities in private, as [SECURITY.md](SECURITY.md) explains.

## License

[GNU General Public License v3.0](LICENSE). Published in numbered versions, with official support from Dadi Market.

Copyright (C) 2026 Dadi Market
