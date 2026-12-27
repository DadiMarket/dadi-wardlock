# check-collections

This script checks the clothing collections of a character. It creates an
invisible local character and asks the game to report its collections, then
compares those reports with each other. It only reads the game state, so it
changes nothing: the character is deleted at the end.

It checks three things:

1. Turning a global number into a collection and a position, and back again,
   always gives the same number.
2. The collections come in the same order in every slot.
3. A global number is the sum of the collections before it plus the position.

## How to run it

1. Copy this folder to `resources`.
2. Add `ensure check-collections` to your `server.cfg`.
3. Restart the server and join it.
4. Run `wardlock_check_collections` in the F8 console.

Addon clothing packs must be loaded before you run it, because without them it
only checks the clothing that comes with the game.

## What to share

Open an issue and paste the whole output, the game build it printed, and the list of clothing
packs that were loaded.
