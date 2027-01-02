# File fingerprints

How the server reads the clothing files and recognizes each one without reading it in full.

## Reading the files

The [FiveM sandbox documentation](https://docs.fivem.net/docs/developers/sandbox/) allows a server script to list (`io.readdir`) and open (`io.open`) files from another resource, in read mode. **Tested on a real server** (`archive #5`), with an open clothing pack of 7,854 models and textures, and an escrowed pack of peds:

- Binary files can be read, and `file:seek` works with files of another resource. There were no errors in 4 GB.
- The fingerprints of the open pack (3 GB) took 3.6 seconds of work on an SSD, spread over 34 seconds so the server keeps running. The files were probably already in memory.
- XXH64 runs at about 110 MB/s. Reading large files in full caused freezes of about 200 ms, so wardlock never does it.
- Reading everything twice gave the same fingerprints.

The file names give the ped, the collection, the slot and an index. Components and props use different names:

```text
<ped>_<collection>^<slot>_<index>_<u|r>.ydd
<ped>_<collection>^<slot>_diff_<index>_<texture>_<suffix>.ytd
<ped>_p_<collection>^p_<slot>_<index>.ydd
<ped>_p_<collection>^p_<slot>_diff_<index>_<texture>.ytd
```

They are usually in `stream/<ped>_<collection>/`, but wardlock looks in all the folders of `stream`. A few files have no collection in the name (`<ped>^<slot>_…`), and some slots skip indexes; the scanner keeps both as they are. All the 45,603 models and textures for the freemode peds on the test server follow these names.

**The index in the name is the local index of the natives** for addon packs (`archive #48`). The files of the test server were compared with the clothing list that wardlock registered there, with game build 3407:

- **Skipped indexes count.** `mp_f_zwap`, slot `teef`, has 6 models, the last index is 8, and the game gives 9 garments. The game gives 1 texture for each skipped index.
- For each index with a model, the number of `.ytd` files is the number of textures that the game gives for that local index in 9,246 of 9,248 cases. In the slots with skipped indexes, 475 of 477 match. If skipped indexes did not count, only 321 would match.
- The 2 that do not match are files without a collection in the name, placed over base game clothing. They do not match a garment.
- **A garment can have no files.** In `female_xmas`, slot `teef`, the last model is 124 and the game gives 126 garments.

The files were read directly on the machine, not from inside FiveM.

**Time with the files not in memory** (`archive #48`). Opening each file and reading its three blocks, one after another and without hashing, on an NVMe SSD and outside FiveM:

| Files | Not in memory | In memory |
| --- | --- | --- |
| One pack, 7,854 files | 2.4 s | 0.08 s |
| All, 45,603 files, 23.2 GB | 14.9 s | 0.5 s |

With the files not in memory, the median was 0.35 ms per file, and none took more than 5 ms. They were removed from the memory of the virtual machine instead of restarting it, so the host could still have some of them in its own memory.

**To be verified:** the time inside FiveM with the files not in memory, and on a hard disk. There was no hard disk to test it.

[Escrow](https://docs.fivem.net/docs/server-manual/asset-escrow/) encrypts `.ydd` files. An encrypted file can still be hashed, but a new version of the pack may give a different hash for the same garment. `.ytd` files are not on the list of supported types, so textures should remain comparable, and rule 3 would recognize the garment. In the escrowed pack of the test, all the `.ydd` files were encrypted and none of the `.ytd` were. The same was found in the two escrowed resources with clothing of the test server (`archive #48`): an escrowed clothing pack, with 24 of 24 `.ydd` encrypted and 0 of 168 `.ytd`, and an escrowed script with some clothing, with 2 of 2 and 0 of 2. The first 4 bytes of each file were read: `FXAP` is encrypted, `RSC7` is not.

**To be verified:** whether the fingerprint of a `.ydd` changes between two versions of the same escrowed pack. There were no two versions of one.

## How a fingerprint is calculated

The clothing packs of a real server with more than 100 daily players have about 5,200 addon garments, in 29,312 files and 19 GB. Other servers have packs of up to 40 GB. Reading everything could freeze the server, so wardlock does not hash whole files. The file hashes mentioned in this document are fingerprints made from samples:

- The file size, and three blocks of 4 KB: start, middle and end. In files of up to 12 KB the blocks already cover everything, and a file smaller than one block is read once.
- The blocks are hashed with XXH64, written in plain Lua 5.4. It only has to recognize a file, so it does not need to be secure.
- The fingerprint is stored with its method and size, such as `xxh64-3x4k:<size>:<hash>`, so the method can change later without mixing both kinds.

**Test with real files.** The packs of that server were checked outside FiveM:

- 6,690 files share their fingerprint with another one. They were read in full, and all of them are exact copies: no two different files had the same fingerprint. Reading them in full would not tell them apart, so wardlock does not do it.
- 766 garments have an identical copy, with the same model and textures. 63 of them have it inside their own collection.
- Two older packs were compared with the current ones. In one, the collection had been renamed and two hats had another number, and the fingerprints found both. In the other, nothing had changed.
- Hashing the samples of all the files took about 1 second in Lua 5.4 on a desktop computer. For the time inside FiveM, see [Reading the files](#reading-the-files).

The scan runs in small steps, so it does not freeze the server.

**When they are calculated.** When the clothing list of a start is accepted, and its saved clothes are corrected, wardlock scans the `stream` folder of all the started resources. It does it again when an administrator uses [`wardlock list` or `wardlock confirm`](commands.md). The clothes and the saves do not wait for it. If it fails, the console says why, and the next start tries again.

The name and the size of each file are compared with the last scan, which is kept in `fingerprints.json`, in the folder of wardlock. Only new files, and files with another size, are read. This file is only a cache: if it is missing or broken, everything is read again. What must not be lost is in the [garment registry](registry.md#table-wardlock_fingerprints).

FiveM does not give the modification date of a file to Lua, so a file replaced by another one of the same size is not noticed. To read all the files again, delete `fingerprints.json` and restart wardlock. Reading the blocks of 45,603 files that were not in memory took 14.9 seconds on an SSD (`archive #48`), so reading them on every start is possible on a server with an SSD. That decision is part of #4.

**Which garments get one.** A garment of a pack needs one model, and as many textures as the game gives for it. If a file is missing, or the same file is in two resources, nobody knows what the game shows, so nothing is stored for that garment. With the files of a real server, 8,058 of its 8,063 addon garments were recognized. The other 5 have no model file with their name.

If a pack has files for more garments than the game has, its files were changed while the server runs. Nothing is stored for that pack, and the console asks to restart the server.

**Update wardlock before the packs.** The fingerprints have to be stored before a pack changes. Start the server once with this version, join, and wait until the console says `files of the packs: ...`.

**Change the packs with the server stopped.** wardlock reads what is on the disk, and the game has what it loaded at the start. If the files are replaced while the server runs, and wardlock reads them before the restart, a garment can get the fingerprints of another one. wardlock only notices it when there are more garments than before.

**Known limit.** A file edited without changing its size or any of the three blocks looks the same as before. The test did not find any, but it only had two older packs to compare. A garment edited like this in its own place keeps its ID, which is the expected result.

## Files that are not available

Base game and official DLC clothing has no files on the server. It is always located by collection and position.

## API

`server/fingerprint.lua` and `server/scanner.lua` do not call natives. The files, the clock and the waiting come from the caller.

| Function | What it does |
| --- | --- |
| `Wardlock.Fingerprint.xxh64(data)` | Returns the XXH64 of a text, with seed 0, as 16 hexadecimal characters |
| `Wardlock.Fingerprint.ofFile(handle)` | Returns the fingerprint and the size of an open file, or `nil` and the reason |
| `Wardlock.Scanner.parseName(filename)` | Returns what the name says, or `nil` if it is not the name of a garment |
| `Wardlock.Scanner.scan(deps, resources)` | Scans the `stream` folder of each resource. It waits, so it must run in a thread |
| `Wardlock.Scanner.load(read, decode)` | Returns the stored fingerprints by path, or an empty table |
| `Wardlock.Scanner.save(write, encode, files)` | Stores the fingerprints. Returns `true`, or `nil` and the reason |

`scan` returns:

| Field | Content |
| --- | --- |
| `files` | The models and textures, sorted by path |
| `errors` | `{ path, reason, file }` of each file or folder that could not be read. `file` has the fields below without `path`, `resource`, `size` and `fingerprint`, and folders do not have it. They do not stop the scan |
| `unknown` | `{ count, examples }` of the models and textures that are not clothing of the freemode peds. They are not read |
| `reused` | How many files kept the fingerprint of the last scan |

Each file has these fields:

```lua
{
  path = "@my_pack/stream/mp_f_freemode_01_x/mp_f_freemode_01_x^jbib_002_u.ydd",
  resource = "my_pack",
  ped = "mp_f_freemode_01",
  collection = "x",
  kind = "component", -- or "prop"
  slot = 11,
  index = 2, -- the one in the name, which is the local index of the natives
  part = "model", -- or "texture", which also has `texture`, its letter
  size = 20000,
  fingerprint = "xxh64-3x4k:20000:<hash>",
}
```

The scan lets the server work when 5 ms have passed. The clock is checked between steps, so a slow step can take longer.
