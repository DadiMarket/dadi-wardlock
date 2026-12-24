# Clothing list

wardlock needs to know which garments exist and which number each one has. It asks the game, through the [collection natives](https://docs.fivem.net/docs/scripting-manual/using-new-game-features/collection-based-natives/), and gets a plain list of names and numbers. No images are involved.

These natives only exist on the client, so a connected client has to read the list and send it to the server. The server validates it before using it. The server asks the first client that connects, and an administrator can also start it. If the list changed, a second client confirms it, unless the first one is an administrator (see [Blocking saves on 5.x](illenium-appearance.md#blocking-saves-on-5x)).

**Tested on a real server** (#4), on game build 3407, with addon clothing on both freemode peds, for components and props. 14,857 garments were checked without a failure:

- Going from the global number to the collection and local index, and back, gives the same number.
- The order of the collections is the same in every slot. The addon collections come after the ones of the game.
- The global number is the sum of the garments of the previous collections plus the local index.

Another game build, another load order, and a pack that is stopped and started while the server runs were not tried.

## Natives

All of them are client natives.

| What is read | Components | Props |
| --- | --- | --- |
| Collections of a ped | `GetPedCollectionsCount`, `GetPedCollectionName` | The same |
| Garments of a slot | `GetNumberOfPedDrawableVariations` | `GetNumberOfPedPropDrawableVariations` |
| Garments of a collection in a slot | `GetNumberOfPedCollectionDrawableVariations` | `GetNumberOfPedCollectionPropDrawableVariations` |
| Textures of a garment | `GetNumberOfPedCollectionTextureVariations` | `GetNumberOfPedCollectionPropTextureVariations` |

The clothing of the base game is in a collection with an empty name, `""`. Collections and garments are counted from 0.

## Global number

The natives give each garment as a collection and a local index. The global number is calculated from the order of the collections:

```text
global = garments of the previous collections in that slot + local index
```

For example, in a slot where the base game has 400 garments and `my_pack` comes next, garment 12 of `my_pack` is number 412. If a DLC with 20 garments is added before it, the same garment is 432. The collection and the local index do not change.
