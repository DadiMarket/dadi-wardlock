# illenium-appearance

It is the first clothing system that wardlock supports, chosen because it is the most used clothing system according to 5metrics. The points below come from reading its code (releases 5.7.0 and 6.0.1, and `main` at `4634a61`), not from running it.

## What each version does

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

## What wardlock does in each case

- **6.x:** use the registry to add the three collection fields to old records and leave `drawable` untouched. When a garment moved within its pack, update `collection` and `localIndex`. illenium-appearance then resolves the right garment by itself. `collectionDrawable` must be equal to `drawable`, or the collection is ignored.
- **5.x:** recalculate `drawable` whenever the clothing list changes, because this version ignores the collection fields.
- **Job outfits and other presets:** see [Job presets and other resources](presets.md).
- **Blacklists and whitelists:** report the affected numbers and their new value, without editing the files.

## Data to cover

| Data | Where |
| --- | --- |
| Current clothes | `playerskins.skin` (QBCore, Qbox, ox_core), `users.skin` (ESX) |
| Player outfits | `player_outfits.components`, `player_outfits.props` |
| Job and gang outfits | `management_outfits.components`, `management_outfits.props` |
| Starter outfits (6.x) | `starter_outfits.components`, `starter_outfits.props` |

Hair is also a drawable (component 2). It is stored apart, in `hair.style`.

Clothing as items (6.x) also stores pieces in `player_worn_clothing` and in inventory metadata. It was added together with collections, so it is left out of the first version.

On 5.7.0 the outfit columns are `varchar(1500)` and `varchar(1000)`. They must be `text` before adding the collection fields, or the data may not fit.

## Blocking saves on 5.x

On 5.x, wardlock stops illenium-appearance from saving clothes until they are corrected. The reasons are in #23.

**How.** The server owner adds one more line to the `fxmanifest.lua` of illenium-appearance, at the end of `server_scripts`, like the one for `Config.Outfits`. It loads a wardlock script inside illenium-appearance, which wraps these functions without editing its code:

| What is saved | Function in 5.7.0 |
| --- | --- |
| Current clothes | `Framework.SaveAppearance` |
| Player outfits, also the ones imported with a code | `Database.PlayerOutfits.Add` and `Update` |
| Job and gang outfits | `Database.ManagementOutfits.Add` |
| Migrations of illenium-appearance | `Database.PlayerSkins.Add` and `DeleteByCitizenID`, `Database.Users.UpdateSkinForUser` |

`Framework` and `Database` are tables of illenium-appearance itself, which it fills for the framework of the server. wardlock wraps them inside illenium-appearance and never calls QBCore, Qbox, ESX or ox_core: see [Supported platform](design.md#supported-platform).

The shop charges in a different event from the save, so the script also stops `Framework.RemoveMoney`. If only the save were stopped, the player would pay and lose the clothes. This was tried on the server code of 5.7.0 outside FiveM, with a fake database, on QBCore, ESX and ox_core: nothing was written or charged while blocked, and everything was saved as before once it was open.

**When it opens.**

1. On start, saves are blocked.
2. wardlock asks the first client that connects for the clothing list, and the server validates it.
3. If nothing changed since the last list, saves open.
4. If something changed, a second client has to send the same list before the correction runs, so a single client is not trusted. If the first client is an administrator, one is enough, so a small server is not left blocked.
5. When the correction ends, saves open.

**What the player sees.** A message that the clothes are being updated, and no charge. Preferably the message appears before the shop opens.

**Paused packs.** A pause can last days, so it does not block everyone. While a pack is paused, saves stay blocked only for players who have garments of that pack in their records, and for any save that includes one.

**When it fails.** If the correction fails, or wardlock is not started, saves stay blocked, and the console explains why and gives the exact command to open them by hand. An administrator can run it, with a warning. This keeps the data safe, but it also closes every clothing shop until someone acts.

**Limits.**

- Resources that write to the database directly, without going through illenium-appearance, are not covered. The installation guide (#17) says so.
- A new character cannot save its clothes while saves are blocked.
- illenium-appearance keeps outfits in memory (`outfitCache`). The correction (#11) has to end before they are read, or that memory has to be emptied.

**To be verified** in FiveM: the load order of the line in `fxmanifest.lua`, the messages, how long saves stay blocked, and what happens if the wardlock folder is missing or renamed. If the line then fails to load and illenium-appearance keeps saving without the block, wardlock cannot report it, so the installation guide (#17) has to warn about it.
