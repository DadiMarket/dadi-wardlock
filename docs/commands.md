# Administrator commands

There is one command, `wardlock`, with subcommands. `wardlock` alone shows all of them.

`server/commands.lua` has what each one does, `server/main.lua` registers the command, and `client/commands.lua` shows the answers and the suggestions of the chat.

| Command | What it does |
| --- | --- |
| `wardlock list` | Reads the [clothing of the server](clothing-list.md) again, and corrects the saved clothes if something is left, also after `wardlock undo` |
| `wardlock status` | Shows the current clothing list, the saves, the paused packs and the last correction that can be undone. New [presets](presets.md) use the number of this list |
| `wardlock packs` | Shows the [paused packs](registry.md#paused-packs) and what changed in them |
| `wardlock confirm male\|female pack yes` | Confirms that the garments of a paused pack did not move, and corrects the saved clothes. The base game is `base_game` |
| `wardlock dryrun` | Shows what a [correction](correction.md) would change, without changing it. Each garment is in `reports/dry-run.txt`. A correction that is needed in the meantime runs when it ends |
| `wardlock migrate` | Corrects the saved clothes now, if something is left |
| `wardlock undo correction` | [Undoes](correction.md#undoing-a-correction) the last correction. Without its name, it shows the ones that can be undone |
| `wardlock config` | Checks the [numbers of the configuration](config-report.md) again |
| `wardlock backups correction yes` | Deletes the [backup copies](backup.md#how-long-the-copies-are-kept) of an old correction. Without its name, it shows the ones that have copies, and which can be deleted |
| `wardlock open yes` | [Opens the saves](illenium-appearance.md#blocking-saves-on-5x) of illenium-appearance 5.x and qb-clothing by hand |

The four that can do damage say what will happen first, and only do it when `yes`, or the name of the correction, is written too.

Most of them need the clothing list of this start, which needs a player who has loaded. Until then they only say it. `wardlock list`, `wardlock status`, `wardlock backups` and `wardlock open` do not need it.

## Where they can be used

In the server console, the one of txAdmin, the client console (F8) and the chat, with `/` before the name. The answer is always in the server console. If a player wrote the command, it is also in their chat and their F8 console. The chat shows at most 10 lines.

Reading the list, and each correction, write their details only in the server console.

## Permissions

The command is restricted: a player needs the ACE permission `command.wardlock`, which is for all the subcommands. FiveM checks it before wardlock runs. The console always can.

```cfg
# All the commands of the server, also the ones of other resources. Many servers already have this line
add_ace group.admin command allow

# Only wardlock
add_ace group.admin command.wardlock allow
```

The same permission says who is an administrator for the [clothing list](clothing-list.md): a changed list of one of them does not need a second player.

## Chats

wardlock does not depend on any chat, and does not call its exports. It only uses the events of the chat of FiveM, on the client, which other chats also have to receive so that resources work with them:

| Event | When |
| --- | --- |
| `chat:addSuggestion` | A player can use the command: when they load, when they get the permission, 5 seconds after a resource starts, and when the chat triggers `chat:init` |
| `chat:removeSuggestion` | They lose the permission, or wardlock stops |
| `chat:addMessage` | The answer of a command |

- Only the players with the permission get the suggestions. It is looked at again every 30 seconds.
- A chat without one of these events only loses that part: the command still works, and the answer is in F8.
- Without a chat, F8 and the server console are enough.
- The names only have letters, and the arguments have no spaces or quotes, because each chat reads them in its own way.
- `<` and `>` are removed from the text of the chat, because some chats write it as HTML.

- Each subcommand is a suggestion of its own, such as `/wardlock status`, with its options. The chat of FiveM and `dadi-chat` show 5 at a time, so the first one, `/wardlock`, names all the subcommands.

The chat of FiveM also adds `/wardlock` by itself, without help. It keeps the help of wardlock, whichever comes first.

## Verified

The tests run the commands and the client with fake functions. The code of the chat of FiveM, and of one chat that replaces it, was read to choose the events. **Tested in FiveM**, on Qbox with a modified copy of 5.7.0: the suggestions with and without permission, and the subcommands.
