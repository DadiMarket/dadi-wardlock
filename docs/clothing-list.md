# Clothing list

wardlock needs to know which garments exist and which number each one has. It asks the game, through the [collection natives](https://docs.fivem.net/docs/scripting-manual/using-new-game-features/collection-based-natives/), and gets a plain list of names and numbers. No images are involved.

These natives only exist on the client, so a connected client has to read the list and send it to the server. The server validates it before using it. The server asks the first client that connects, and an administrator can also start it. If the list changed, a second client confirms it, unless the first one is an administrator (see [Blocking saves on 5.x](illenium-appearance.md#blocking-saves-on-5x)).

**Tested on a real server** (`archive #4`), on game build 3407, with addon clothing on both freemode peds, for components and props. 14,857 garments were checked without a failure:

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

## How the list is read and accepted

- The client sends, for each ped and slot, the total of the game and the number of textures of each garment, grouped by collection. Global numbers are not sent, because they are the position of each garment in that order.
- The server rejects a list if a ped or a slot is missing, if the garments do not add up to the total, or if it has more than 200,000 garments. It ignores a list that it did not ask for.
- One client is asked at a time, and has 180 seconds to answer. If it fails, leaves or sends a wrong list, the next one is asked. A client that fails or does not answer is tried up to three times. Only clients whose script is already running are asked.
- The first list of a server counts as a changed list, so it also needs an administrator or a second client.
- If a player gets the permission after sending the list, for example because the framework gives it later, the list is accepted then, while they are connected.
- A person counts once, by the license, even if they connect again.
- The game build is stored, but it is not a change by itself: a new build with the same clothing gives the same list.
- The command [`wardlock list`](commands.md) starts it again. A player needs the permission `command.wardlock`, and the administrators who are connected are asked first.

**Limit.** Two false clients that send the same list are accepted. The confirmation makes a false list harder, not impossible.

## Format

The client and the server use the same table. It is defined in `shared/clothing_list.lua`.

```lua
{
  build = 3407,
  peds = {
    mp_m_freemode_01 = {
      collections = { "", "my_pack" }, -- in the order of the game
      component = { -- 12 slots; the first one is slot 0
        { total = 3, textures = { { 4, 1 }, { 2 } } },
        -- ...
      },
      prop = { --[[ 13 slots ]] },
    },
    mp_f_freemode_01 = { --[[ the same ]] },
  },
}
```

`textures` has one list for each collection, in the same order, with the number of textures of each garment. In the example, slot 0 has two garments of the base game, with 4 and 1 textures, and one garment of `my_pack`, with 2.

## Events

| Event | Direction | Parameters | When |
| --- | --- | --- | --- |
| `wardlock:server:ready` | Client to server | None | The client has joined, or the resource has started |
| `wardlock:client:readList` | Server to client | `token` | The server asks this client for the list |
| `wardlock:server:list` | Client to server | `token`, `list` | The answer. It is a latent event, at 100,000 bytes per second, so it does not block the others |
| `wardlock:server:listFailed` | Client to server | `token` | The client could not read the list |

The `token` is a number that identifies each request. An answer from another player, or with another token, is ignored.

## API

| Function | What it does |
| --- | --- |
| `Wardlock.ClothingList.check(list)` | Returns a clean copy of the list, or `nil` and the reason why it is not valid |
| `Wardlock.ClothingList.decode(text, build)` | Returns the list of a text made by `encode` |
| `Wardlock.ClothingList.encode(list)` | Returns the list as text. Two lists are the same only if their texts are the same. The game build is left out |
| `Wardlock.ListRequests.new(deps)` | Creates the queue of clients. `deps` has the functions that it needs, described in `server/list_requests.lua` |

An accepted list is stored in the [garment registry](registry.md), which compares it with the last one, also after a restart.
