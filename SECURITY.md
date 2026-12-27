# Security policy

## Report a vulnerability

Do not open a public issue. Use the [private form](https://github.com/DadiMarket/dadi-wardlock/security/advisories/new): only the maintainers can read it.

Include:

- The version of wardlock, and of the clothing system.
- What an attacker can do, and what they need for it, such as being a player on the server.
- The steps to reproduce it on a test server, with made-up data.

Never send player data, database exports, `server.cfg`, license keys or passwords. If one of them was exposed, change it before reporting.

## Supported versions

Only the latest published version gets security fixes. Each fix is published as a new version, and the older ones are not changed: see [Version numbers](CONTRIBUTING.md#version-numbers). Before the first version, only the `main` branch.

## What counts as a vulnerability

wardlock changes the clothes that players have saved, so these are the most serious problems:

- A player who is not an administrator changes, deletes or reads data of other players.
- A player runs an action of an administrator, or sends a false clothing list that the server accepts.
- A value that comes from a player ends up in a database query without being checked.
- A player stops or freezes the server through wardlock.
- wardlock writes or shows a password, a key or player data.

These are not:

- Problems of FiveM, the clothing system or another resource. Report them to their authors.
- What someone can do with access to the server files, the console or the database.
- Clothes that show the wrong garment without an attacker. That is a bug, and it goes in an issue.

## What happens next

1. The maintainers confirm that they received it, and ask what they need.
2. If it is a vulnerability, they fix it in private and publish a new version.
3. The advisory is published after the fix, with credit to whoever reported it, unless they prefer not to appear.

Please do not publish the details before the fix is out.
