# Documentation

| Document | What it has |
| --- | --- |
| [Installation guide](installation.md) | For server owners: requirements, installation, the first registration, and what to do when the clothing changes |
| [Design](design.md) | Goals, main idea, what happens with each change, limitation and open decisions |
| [Architecture](architecture.md) | Parts, files, rules of the code, configuration and tests |
| [Clothing list](clothing-list.md) | How the garments are read from the game, the natives, and the global number |
| [Garment registry](registry.md) | Permanent IDs, how a garment is found again, and paused packs |
| [Number converter](converter.md) | How a saved number becomes the current one, and the result of each case |
| [File fingerprints](fingerprints.md) | How the clothing files are read and recognized |
| [Backup](backup.md) | API, table, and how a record is changed and restored |
| [Migration](correction.md) | How the saved clothes move to the current list by themselves, the dry run, the report, interruptions, and undoing it |
| [Commands](commands.md) | What each administrator command does, its permission, and the chats |
| [illenium-appearance](illenium-appearance.md) | What each version saves, what wardlock does, and how saves are blocked on 5.x |
| [qb-clothing](qb-clothing.md) | What it saves, and what wardlock changes |
| [esx_skin / skinchanger](skinchanger.md) | What they save, and what wardlock changes |
| [Presets](presets.md) | Job outfits, exports for other resources, and the list of each preset |
| [Configuration numbers report](config-report.md) | The numbers of the blacklist and the whitelist that must be fixed |

These documents describe the current version. Some parts are not built yet and come in later versions: finding garments by the fingerprints of their files (#4), correcting the clothes of qb-clothing on a server (#2), and correcting the clothes of esx_skin / skinchanger (#51). The [features](../README.md#features) say what it does today. **To be verified** marks what nobody has tested on a real server. When it is tested, the result replaces the mark.

Each decision has the number of its issue, where the reasons are. `archive #N` is an issue or a pull request of the private repository where the project started, which only the team can read.
