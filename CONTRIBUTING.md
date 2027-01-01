# Contributing to wardlock

Thank you for your interest in wardlock. It is an open source project developed and maintained by **Dadi Market**, under the [GPL-3.0](LICENSE). Contributions from the community are welcome.

- **Report a bug or propose an idea:** open an issue with one of the [forms](https://github.com/DadiMarket/dadi-wardlock/issues/new/choose).
- **Report a vulnerability:** do it in private, as [SECURITY.md](SECURITY.md) explains. Do not open an issue.
- **Send code or documentation:** follow [Send a change](#send-a-change).

Everything is written in English. Never include player data, database exports, `server.cfg`, keys or passwords.

## Send a change

**One issue = one branch = one pull request.** Every change starts from an issue.

1. Find the issue, or open one. Say in a comment that you want to work on it, and wait for a maintainer to confirm it. An issue with an assignee is already taken.
2. Fork the repository and run `scripts/setup.sh` once. It turns on the git hooks and installs `qbx-lint` and `gitleaks` in `~/.local/bin`, so the same [checks](#checks) that run on GitHub also run on your computer. It needs `git`, `curl`, `jq` and `perl`.
3. Create a [branch](#branches-and-commits) with the number of the issue, and make the change with its tests.
4. Open a [pull request](#pull-requests) to `main` and complete the template. Say what you tested, and what you did not.
5. A maintainer reviews it. When it is approved and the checks pass, the maintainers merge it.

If you use an AI agent, point it to [AGENTS.md](AGENTS.md). You are responsible for what you send.

By sending a pull request, you agree to publish your change under the GPL-3.0.

## How the project is managed

The Dadi Market team maintains wardlock: it decides what is built, reviews every contribution and publishes the versions.

The team plans the work in a private [project board](https://github.com/orgs/DadiMarket/projects/7), which is only open to its members. You do not need it to contribute: the goal, the scope, the decisions and the progress of each change are in its issue.

| Status | Meaning |
| --- | --- |
| Backlog | Blocked, or not specified well enough |
| Ready | It can be started. The order is the priority |
| In progress | Someone is working on it |
| In review | Its pull request is waiting for a review |
| Done | The issue is closed |

An issue is *Ready* when:

- It has the `accepted` label.
- It follows its template, and every *Done when* point can be checked.
- Every issue in *Blocked by* is closed.
- It fits in one pull request. If not, it is split into sub-issues.

## Issues

| Template | Type | Label | Use it for |
| --- | --- | --- | --- |
| Feature | Feature | `feature` | New behavior |
| Bug | Bug | `bug` | Something that does not work as documented |
| Task | Task | `task` | Setup, documentation, refactors, tests |
| Research or decision | Task | `research` | A question to answer before building |

The forms add the label. Three more labels exist: `needs-decision` marks an [open question](#open-questions), `needs-info` is added and removed automatically when an issue does not follow its template, and `size-exception` allows a big pull request.

### Accepted or rejected

A maintainer reads each new issue and accepts or rejects it. The labels say what was decided:

| Label | Meaning |
| --- | --- |
| `needs-triage` | No maintainer has read it yet. It is added by itself to the issues of the community |
| `accepted` | It will be done, and a pull request for it can be merged. The issues of the maintainers get it by themselves |
| `duplicate` | It already exists. The comment links the other issue |
| `wontfix` | It is valid, but it will not be done: it is out of the scope or the plan of wardlock |
| `invalid` | It is not a problem of wardlock: it works as documented, it comes from another resource, or it is spam |
| `cannot-reproduce` | A bug that nobody could reproduce with the information given |

A rejection always comes with a comment that gives the reason. You have 7 days to answer it, for example with the information that was missing, before the issue is closed as *not planned*. Spam and duplicates are closed right away.

You can open a pull request before the issue is accepted, but it cannot be merged until then. Ask in the issue before you start something big. `help wanted` and `good first issue` mark accepted issues that anyone can take: ask for it in the issue, and a maintainer assigns it to you.

- **Title:** says the result in plain words, without a prefix: `Clothing catalog snapshot`.
- **Dependencies:** use GitHub's *Blocked by* relationship, not text in the body.
- **Changes of scope:** edit the issue body, so it is always current. Use comments for discussion and findings.
- **Closing without a pull request:** research and decisions can close when the issue body says `**Decision:** ...` and `needs-decision` is removed.

## Open questions

Issues hold the discussion. Pull requests only apply what an issue has already decided.

- An open question lives in an open issue with the `needs-decision` label. The research form adds it.
- If a question appears in a pull request, solve it there before merging, or move it to a new research issue and link it.
- Do not discuss in closed issues: create a new issue and link the closed one. Only open an issue again if it was closed by mistake and its pull request is still open.
- To close a question, the maintainers agree, the issue body says `**Decision:** ...`, and the label is removed.
- A pull request cannot be merged while its issue is closed, blocked, not `accepted`, rejected or has `needs-decision`, or while a review comment is not resolved.
- If an issue is closed with `needs-decision`, GitHub opens it again.

## Branches and commits

- Branch from `main`: `<type>/<issue>-<short-description>`, for example `feat/7-catalog-snapshot`.
- Commits follow [Conventional Commits](https://www.conventionalcommits.org/): `<type>(<scope>): <description>`.
- Types: `feat fix refactor perf test docs build ci chore`.
- Nobody pushes directly to `main`.

## Pull requests

- The title follows the commit convention, because it becomes the commit on `main`.
- The body follows the template and includes `Closes #N`.
- At most 400 changed lines, not counting tests and docs. If it cannot be split, explain why in the pull request, and a maintainer adds the `size-exception` label.
- Open it as a draft while work is unfinished.
- Bring `main` into the branch before asking for a review, and run the checks again.
- If the change needs a test in the game, write the steps, the result and the versions in *Human test* before asking for the review.

### Reviews

Every contribution from the community is reviewed by a maintainer. The changes of the maintainers follow these rules:

| Change | Review |
| --- | --- |
| Documentation in `docs/` | Another maintainer |
| Code that reads or writes player data, or decides what is saved: garment registry, converter, adapters, migration and correction | Another maintainer |
| Any other new feature | Another maintainer |
| The rules and the automation of the project: this guide, `.github/`, `.githooks/`, `scripts/` | Another maintainer |
| Anything else, such as tests, `README.md` or small fixes | Optional |

- If a change fits more than one row, or it is not clear, it is reviewed.
- If the review asks for changes, the author makes them, answers every comment and asks for the review again.
- An approval is still valid if the only new commits bring `main` without conflicts. Any other change needs another review.

## Checks

| Where | What it checks |
| --- | --- |
| `pre-commit` | Not on `main`, branch name, conflict markers, script syntax, files that may hold credentials or player data, secrets, and `qbx-lint` when Lua files change |
| `commit-msg` | Commit message |
| `pre-push` | No push to `main`, branch name, size (warning only), and tests of the checks. When Lua files, their configuration or the scripts of these checks change, also `qbx-lint`, and the other Lua checks if `lua5.4` and `luacheck` are installed |
| `conventions` on GitHub | Branch, title, body, commits, files and size of every pull request |
| `lua` on GitHub | Lint, FiveM mistakes, tests outside the game, the version in `fxmanifest.lua`, and that the package of a release can be built |
| `illenium` on GitHub | Our scripts inside the real code of each supported version of illenium-appearance |
| `database` on GitHub | Wardlock's queries on real MariaDB and MySQL |
| `secrets` on GitHub | Passwords, keys and tokens in every commit, also in the ones that a later commit fixed |
| `pull request` on GitHub | Checks nothing: it assigns the author and copies the labels of the issue, except `size-exception` and the ones of the triage |
| `discussion` on GitHub | Nothing is pending in the issue or in the review. It runs again when they change |
| `review` on GitHub | Checks nothing: after a review, it makes `discussion` run again |
| `issues` on GitHub | Template, label and title of every issue. It adds `needs-triage` or `accepted` to a new issue, removes `needs-triage` when the issue is accepted or rejected, and fails if it is both |

### Secrets

[`gitleaks`](https://github.com/gitleaks/gitleaks) looks for passwords, keys and tokens. Its rules are in `.gitleaks.toml`, and it never prints what it finds.

- **Stopped before the commit:** take the secret out of the file. If it is an example, use a value such as `changeme` or `<password>`.
- **Already pushed:** consider it leaked. First change it where it is used, and then tell the maintainers in private, as [SECURITY.md](SECURITY.md) explains. Removing it in another commit is not enough, because it stays in the history.
- **Not a secret:** add the exception to `.gitleaks.toml`, as narrow as possible, in a reviewed pull request.

### Lua

`scripts/check.sh` runs the same Lua checks as GitHub. It needs `lua5.4`, `luacheck` and `qbx-lint`.

- `luacheck` checks that the code is standard Lua, without unused or accidental variables.
- [`qbx-lint`](https://github.com/Qbox-project/qbx-lua) knows FiveM: misspelled natives, entries of `fxmanifest.lua`, and functions that do not exist on that side. Its rules are in `qbxlint.toml`.
- Optional: the same project has a language server for editors, `qbx-lua-ls`, that shows these problems while writing.

- Code in `shared/` cannot use FiveM natives, so it can be tested outside the game.
- Write standard Lua 5.4. The extensions that FiveM adds, such as `+=` or hashes in backticks, do not pass the lint.

### Tests

| Test | What it checks | How to run it | On GitHub |
| --- | --- | --- | --- |
| `tests/*_test.lua` | The Lua code, outside the game | `scripts/check.sh` runs all of them, with the lint | Every pull request, `main` and each release |
| `scripts/*_test.sh`, `scripts/conventions/conventions_test.sh` | The checks and the package of a release | Run the file, for example `scripts/check_test.sh` | Every pull request |
| `tests/illenium/` | `illenium/saves.lua` and `illenium/outfits.lua` inside the real code of illenium-appearance 5.5.0, 5.7.0 and 6.0.1 | `scripts/test-illenium.sh`. It downloads the three versions, so it needs the network | Every pull request and `main` |
| `tests/database/` | The wardlock queries on real MariaDB or MySQL | With Node 22 and `lua5.4`, run `npm ci --ignore-scripts` in `tests/database`, then `WARDLOCK_TEST_DB=mysql://root@127.0.0.1:3306/wardlock_test node tests/database/run.mjs` | Every pull request and `main` |
| In the game | What only FiveM can show: that a garment looks the same, oxmysql, and the time that something takes | On a test server, never one with real players | No |

Only `tests/database/` needs a database, and none of them needs Docker. To run one Lua test, from the root of the repository:

```bash
LUA_PATH="./?.lua;;" lua5.4 tests/ranges_test.lua
```

- A Lua test is a file named `tests/<name>_test.lua`. It runs with plain Lua 5.4 and fails with `error` or `assert`. `scripts/check.sh` only runs the ones that git knows, so use `git add` with a new one first.
- To run `tests/database/`, use Node 22 and `lua5.4`, and run `npm ci --ignore-scripts` in `tests/database`. Then run `WARDLOCK_TEST_DB=mysql://root@127.0.0.1:3306/wardlock_test node tests/database/run.mjs` from the repository root.
- The database can be installed on the computer or in a container. Make it empty and for this test. The program stops if it is not empty, and never use the database of a server.
- Random changes print their seed. Repeat a seed with `WARDLOCK_TEST_SEED=<number>`.
- The functions of FiveM and the database are replaced by fake ones, and also illenium-appearance, except in `tests/illenium/`. A test that passes does not prove that a query works on a real database, or that something works in the game. `tests/database/` proves that the queries work on real MariaDB or MySQL, but it does not use oxmysql or FiveM.
- `scripts/test-illenium.sh` says which version failed. To test a copy on your computer, for example one with a change, give its folder: `scripts/test-illenium.sh 5.7.0=<folder>`.
- To support another version of illenium-appearance, add its number and the commit of its tag to `scripts/test-illenium.sh`. If a tag moves to another commit, the test fails until someone reviews the change.
- A bug fix adds a test that fails without it, if the bug can be repeated outside the game.
- The author of the pull request runs the test in the game, or the maintainer an agent works for, and writes the steps, the result and the versions in *Human test*. The reviewer does not have to repeat it.

### Rules

The rules are in `scripts/conventions/`, shared by the hooks and GitHub. Do not skip them with `--no-verify`. A pull request is only merged when all of them pass.

## Releases

Each version is a [GitHub Release](https://github.com/DadiMarket/dadi-wardlock/releases) with a package, `dadi-wardlock-<version>.zip`. It has only what a server needs, in a folder that is copied to `resources`. [release-please](https://github.com/googleapis/release-please) prepares it from the titles of the commits in `main`:

1. After each merge, the `release-please` workflow opens or updates a pull request named `chore(main): release <version>`. It raises the version in `fxmanifest.lua` and `.release-please-manifest.json`, and writes the changes in `CHANGELOG.md`.
2. A maintainer reviews it and merges it with `scripts/merge-pr.sh`, like any other pull request. It has no issue and no template, so the checks do not ask for them, only for that branch of this repository.
3. The workflow creates the tag and a draft of the release, runs the checks again, builds the package and adds it to the draft.
4. Download the package from the draft, test it and publish it.

If the workflow fails after the tag exists, open its run in the *Actions* tab and use **Re-run failed jobs**. Do not use **Re-run all jobs**: release-please finds that the release already exists, the checks and the package are skipped, and the run is green with no package in the draft. If the package is wrong, fix it in a new pull request: release-please opens the next version.

The workflow uses a GitHub App of the organization, installed only in this repository, so that its pull request runs the checks. Its client ID is the variable `RELEASE_APP_CLIENT_ID`, and its private key the secret `RELEASE_APP_PRIVATE_KEY`. The app needs read and write access to *Contents*, *Pull requests* and *Issues*.

`scripts/build-release.sh <folder>` builds the same package on your computer. If the resource needs a new folder, add it there.

### Version numbers

Versions follow [Semantic Versioning](https://semver.org/): `major.minor.patch`. The number tells a server owner what to expect when they update:

| Raises | When | Examples |
| --- | --- | --- |
| Major | The owner has to change or update something, or what they or another resource rely on stops being the same | See the list below |
| Minor | There is something new, and what already worked stays the same | A new export or command. A new option, if wardlock works when it is missing from `config.lua`: an owner who updates keeps the old file. Support for another clothing system. A new table or column that wardlock creates by itself. Marking something as deprecated |
| Patch | Something that did not work as documented is fixed | Clothes that were corrected wrong, an error in the console, a vulnerability |

These changes are major:

- Remove or rename an export, a command or an option of `config.lua`, or change what an export receives or returns.
- Change the default value of an option, or a documented behavior, such as which clothes are corrected.
- Change the lines that go in `fxmanifest.lua` of the clothing system.
- Need a newer version of illenium-appearance, oxmysql, the game build or FXServer, or stop supporting one.
- A change in the database that must be done by hand, or an update that deletes or changes existing data by itself. Correcting the saved clothes after the clothing changes is the normal work of wardlock, and does not count.
- A fix that breaks one of these things, also if it fixes a vulnerability.

**Deprecate before removing.** An export, a command or an option is first marked as deprecated in a minor version: it still works, and the console says what to use instead. It is removed in a later major version. Only a vulnerability that cannot be fixed in another way can skip this step.

If a version has several changes, the biggest one decides. The numbers to the right go back to 0: after `1.4.2`, a new feature is `1.5.0`.

These rules start with `1.0.0`. They do not cover what only wardlock uses, and it can change in any version: its events (`wardlock:...`), the functions of `Wardlock`, the content of its tables, and the text of messages and reports.

The commits since the last version say which number is next, and release-please follows them:

| Commit | Raises |
| --- | --- |
| Any type with `!`, such as `feat!: rename the export` | Major |
| `feat` | Minor |
| `fix` | Patch |
| The other types | Nothing by themselves. They go out with the next version |

If a change breaks something, write the `!` in the title of the pull request, and what the owner has to do in a section `## Breaking change`. The title is the only thing that reaches `main`, so a `BREAKING CHANGE:` in the body of a commit does not count.

The version is written in `fxmanifest.lua`. The tag and the release have the same number, with a `v` before it. Only release-please changes it: the other pull requests do not.

`conventions` checks these rules in every pull request:

- It compares with `main` what others use: exports, commands, the options of `config.lua` and their default values, `dependency` and `provide` in `fxmanifest.lua`, and the tables and columns of the database. If something is removed or changed, or there is a new dependency, the title needs the `!`. If something is added and the type is not `feat`, it only warns.
- It warns if a commit has `BREAKING CHANGE:` and the title has no `!`.
- The version only changes in the pull request of release-please, where it is greater than the last one and the same in `fxmanifest.lua`, `.release-please-manifest.json` and the title. When the release is created, the workflow checks that `fxmanifest.lua`, the tag and the name of the release have the same version.

It cannot see that an export changed what it receives or returns, or that a behavior changed. That stays with the review. `scripts/conventions/public-api.sh HEAD` shows what it compares.

## For maintainers

- `scripts/start-issue.sh <issue> <type>` claims a *Ready* issue: it assigns it, creates its branch and a separate worktree, and moves the card. An issue with a branch or an assignee is taken.
- `scripts/merge-pr.sh <pull request>` merges with squash, after checking everything again. Use it instead of the button on GitHub. The author of the change merges it after the approval, and a maintainer merges the ones of the community.
- Both need `gh` with the `project` permission: `gh auth refresh -s project`.
- Review before starting something new. The limit is five issues in *In progress* per maintainer.
- Read the issues with `needs-triage`. Accept one with `accepted`, and set its Type, Executor and Phase on the board. Reject one with its label, remove `accepted` if it has it (the issues of the maintainers get it by themselves), add a comment that gives the reason, and close it as *not planned* after 7 days without an answer: nothing closes it by itself. Close spam and duplicates right away. A research issue is accepted, and closes with its decision.
- A pull request for a rejected issue cannot be merged: close it with a comment that links the reason in the issue.
- If two *Ready* issues change the same files, mark one as *Blocked by* the other.
- If the work turns out to be blocked, move it back to *Backlog* with a comment that says why.
- After merging, remove the worktree and move the issues that are now unblocked to *Ready*.
