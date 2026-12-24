# Garment registry

How wardlock identifies each garment, and how it finds it again when the clothing changes. Where the registry is stored is still open (#19).

## What the registry stores

| Field | Example |
| --- | --- |
| Garment ID | `a81f3c...` |
| Ped model | `mp_m_freemode_01` |
| Type and slot | component 11 |
| Collection and local index | `my_pack`, 12 |
| Number of textures | 4 |
| File hashes, if available | one for the model (`.ydd`) and one per texture (`.ytd`) |
| Current global number | 432 |

The collection is the internal name of the pack. FiveM provides it together with the position of the garment inside the pack, and neither changes when other packs or DLCs are added. That is how wardlock knows that number 432 today is the garment that was 412 yesterday.

The ID is generated once, when the garment is first seen, and must be unique. After that, the registry is the reference: the ID is not calculated again.

For props, `-1` means nothing is worn. It has no ID and is kept as is.

## How a garment is found again

The rules are applied in this order:

1. Same position and same hashes: nothing changed.
2. Same hashes in another position: the garment moved.
3. Only the model or only the textures match: the garment was edited. It is accepted if there is a single candidate, and marked in the report.
4. No candidate, or several different ones: nothing is changed, and an administrator decides.

A position already matched by rule 1 is not a candidate for another garment.

Two garments with identical files, both model and textures, have different IDs. If one of them moves and several copies are possible, wardlock takes the one in its own collection, and keeps the order between copies of the same collection. It does not pause the pack, because the copies should look the same, and the report shows the choice.

## Packs without hashes

If a garment has no hashes, only its position is used. That is safe when other packs move, but not when its own pack changes: if a garment is inserted in the middle, position 12 becomes a different jacket.

For that reason, wardlock **pauses a pack** when its collection disappears, or its number of garments or textures changes, and the hashes cannot resolve it. While a pack is paused:

- Its saved clothes are not corrected, and its IDs are not reassigned.
- The other packs are corrected as usual.
- The report shows what changed and what has to be decided.

An administrator resolves it by giving the new name of the collection, by saying which garments moved, or by confirming that the new ones are at the end. Garments added at the end also need this confirmation, because without hashes they look the same as garments inserted in the middle.

One case cannot be detected without hashes: if two garments with the same number of textures swap places, nothing looks different and the pack is not paused.
