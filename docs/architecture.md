# Architecture

How the code is organized, and the rules that every part follows. What it does today is in the [README](../README.md#features).

## Overview

```mermaid
flowchart LR
  subgraph Client
    game[Game natives] --> reader[Clothing list]
  end
  subgraph Server
    files[Files of the packs] --> scanner[File scanner]
    reader -->|validated| registry[Garment registry]
    scanner -->|fingerprints| registry
    registry --> converter[Converter]
    converter --> correction[Migration and correction]
    correction <--> adapters[Adapters]
    adapters --> backup[Backup]
  end
  backup <--> db[(Clothes in the database)]
```

## Parts

1. **Clothing list (client).** Goes through the collections of the male and female freemode peds and sends the list to the server.
2. **File scanner (server).** Lists the `stream` files of the clothing packs and calculates their [fingerprints](fingerprints.md). Nothing runs it yet: storing and using the fingerprints is #4.
3. **Garment registry (server).** Assigns an ID to each new garment, stores its position, keeps the previous lists, and [pauses the packs](registry.md#paused-packs) that changed inside. Storing the fingerprints is #4.
4. **Converter.** Pure logic, no natives: translates a saved number to a garment ID, and the ID to the current number. It can be tested outside the game.
5. **Adapters.** They read and write the format of each clothing system.
6. **Migration and correction.** With a backup, a dry run mode, a report and rollback. See [Migration](correction.md).

## Files

| Path | Side | What it has |
| --- | --- | --- |
| `fxmanifest.lua` | | Loads `config.lua` and `shared/`, then `client/` or `server/`. The server files are listed one by one, with `main.lua` last |
| `config.lua` | Both | The options of the server owner |
| `shared/` | Both | Code that does not depend on the side, such as the check of the configuration |
| `client/` | Client | What only the game can answer. Players can read and change it |
| `server/` | Server | Everything that decides, reads files or uses the database |
| `illenium/` | Both | Scripts that illenium-appearance loads in its own environment: `outfits.lua` on both sides, and `saves.lua` on the server |
| `tests/` | None | Tests in plain Lua. They are not part of the resource |
| `tools/` | None | Separate resources that test the design on a real server |

## Modules

All the files of a side share one environment. Each file adds its module to the global table `Wardlock`, and nothing else is global:

```lua
Wardlock = Wardlock or {}

local Backup = {}
Wardlock.Backup = Backup
```

- **The logic does not call natives.** It receives what it needs from outside, such as the functions of the database, so it can be tested without the game. Only `client/`, `server/main.lua` and `server/database.lua` connect it to FiveM.
- **Expected errors are returned, not raised:** `nil` and the reason, as text that an administrator can understand.
- **Standard Lua 5.4 only.** The additions of CfxLua, such as hashes in backticks or `+=`, are not used, because the tests run in plain Lua.

## Trust

The client is never trusted, because a player can change it. What it sends is validated on the server, and only used if the server asked for it. The rules for the clothing list are in [Clothing list](clothing-list.md).

## Configuration

`Wardlock.checkConfig(config)` returns a list of errors, which is empty if everything is correct. An option that is not known is an error too, so a misspelled name is noticed. The errors are printed in the server console when the resource starts.

| Option | Type | Default | What it does |
| --- | --- | --- | --- |
| `Config.Debug` | boolean | `false` | Prints extra messages in the console |
| `Config.ClothingResource` | text | `"illenium-appearance"` | The clothing resource: illenium-appearance or qb-clothing, if the server uses it or renamed its folder. Its [configuration numbers](config-report.md) are checked |

`config.lua` is sent to the clients: it must never have secrets.

## Tests

`scripts/check.sh` runs luacheck, qbx-lint and every `tests/*_test.lua`. A test is a plain Lua file that fails with an error. The functions of FiveM are replaced by fake ones in the test itself. `tests/server_test.lua` runs the whole path of the server with the real modules, in the order of `fxmanifest.lua`, with a database in memory. `scripts/test-illenium.sh` runs the scripts of `illenium/` inside the real code of illenium-appearance.

The tests do not prove that something works in the game. What needs it is tested on a real server with the resources in `tools/`, or with the "Human test" of the pull request, and the result is written in these documents.
