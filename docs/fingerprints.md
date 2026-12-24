# File fingerprints

How the server reads the clothing files and recognizes each one without reading it in full.

## Reading the files

The [FiveM sandbox documentation](https://docs.fivem.net/docs/developers/sandbox/) allows a server script to list (`io.readdir`) and open (`io.open`) files from another resource, in read mode. **Tested on a real server** (#5), with an open clothing pack of 7,854 models and textures, and an escrowed pack of peds:

- Binary files can be read, and `file:seek` works with files of another resource. There were no errors in 4 GB.
- The fingerprints of the open pack (3 GB) took 3.6 seconds of work on an SSD, spread over 34 seconds so the server keeps running. The files were probably already in memory.
- XXH64 runs at about 110 MB/s. Reading large files in full caused freezes of about 200 ms, so wardlock never does it.
- Reading everything twice gave the same fingerprints.

The file names give the ped, the collection, the slot and an index:

```text
stream/<ped>_<collection>/<ped>_<collection>^<slot>_<index>_<u|r>.ydd
stream/<ped>_<collection>/<ped>_<collection>^<slot>_diff_<index>_<texture>_<suffix>.ytd
```

**To be verified** (#48): that this index is the local index of the natives, and how long the fingerprints take when the files are not in memory, on an SSD and on a hard disk.

[Escrow](https://docs.fivem.net/docs/server-manual/asset-escrow/) encrypts `.ydd` files. An encrypted file can still be hashed, but a new version of the pack may give a different hash for the same garment. `.ytd` files are not on the list of supported types, so textures should remain comparable, and rule 3 would recognize the garment. In the escrowed pack of the test, all the `.ydd` files were encrypted and none of the `.ytd` were. **To be verified** (#48) with a clothing pack, and with two versions of the same one.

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

**When they are calculated.** On each start, wardlock compares file names and sizes. It calculates fingerprints the first time, for new files or files with another size, and when an administrator asks. FiveM does not give the modification date of a file to Lua, so a file replaced by another one of the same size is not noticed on start. If the test on a real server shows that fingerprints are fast enough, they will be calculated on every start, which reduces this gap.

**Known limit.** A file edited without changing its size or any of the three blocks looks the same as before. The test did not find any, but it only had two older packs to compare. A garment edited like this in its own place keeps its ID, which is the expected result.

## Files that are not available

Base game and official DLC clothing has no files on the server. It is always located by collection and position.
