# check-files

## What it checks

Whether a server script can read the clothing files of another resource, and how long it takes. It lists the clothing files of a pack, fingerprints them twice, and does a full read of the first files to measure reading speed and hashing speed.

## How to run it

1. Copy this folder to `resources`.
2. Add `ensure check-files` to `server.cfg`.
3. Restart the server.
4. Run `wardlock_check_files <pack> [<pack>...]` in the server console.

Restart the machine before measuring, because the system keeps recently read files in memory, which would make the speed look faster.

The clothing pack must be inside `resources` as a real folder: FiveM does not follow symbolic links. On FiveM for GTAV Enhanced, files in `stream_enhanced` are not checked.

## What to try

- An open pack and an escrowed pack.
- An SSD and a hard disk, if possible.
- Two versions of the same escrowed pack: rename the first `results-<pack>.txt`, change the pack, run it again, and compare the two files.

## What to write in issue #5

- The whole console output.
- The server artifact version.
- The type of disk.

Check the file paths before sharing the results.

## Safety

It only reads the packs. Its only write is `results-<pack>.txt`, in its own folder.
