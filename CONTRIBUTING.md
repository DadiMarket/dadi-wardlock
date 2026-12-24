# Workflow

Two maintainers run this project, each with their own AI agents. Work is tracked in the [Project board](https://github.com/orgs/DadiMarket/projects/7). There are no sprints and no estimates.

Run `scripts/setup.sh` once after cloning: it turns on the git hooks and installs `qbx-lint` and `gitleaks` in `~/.local/bin`. The scripts need `git`, `gh`, `jq`, `perl` and `curl`, and `gh` needs the `project` permission (`gh auth refresh -s project`).

**One issue = one branch = one worktree = one pull request.** Nothing is built without an issue. Everything is written in English.

## Life of an issue

| Status | Meaning | Who moves it here |
| --- | --- | --- |
| Backlog | Blocked, or not specified well enough | Whoever creates the issue |
| Ready | Meets the checklist below. The top card goes first | A maintainer |
| In progress | Has an assignee and a branch | Whoever claims it |
| In review | The pull request is ready for review | Whoever opens the pull request |
| Done | The issue is closed | A maintainer, by merging |

If a review asks for changes, the card stays in *In review* until they are done. If the work turns out to be blocked, it goes back to *Backlog* with a comment that says why.

### Ready checklist

- It follows its template, and every *Done when* point can be checked.
- Every issue in *Blocked by* is closed.
- It has a Type, a label, an Executor and a Phase.
- It fits in one pull request. If not, split it into sub-issues.

### Executor

| Value | Meaning |
| --- | --- |
| Agent | An agent can build and verify it without the game |
| Agent + human test | An agent builds it, and the maintainer who opened the pull request tests it in game or on a server |
| Human | A decision or a manual test. Agents do not take it |

## Working at the same time

- `scripts/start-issue.sh <issue> <type>` claims an issue. It checks that the issue is *Ready*, unblocked and free, creates the branch and a separate worktree, assigns you and moves the card.
- A pushed branch or an assignee means the issue is taken. Do not work on it.
- Each agent works only in the worktree of its issue, never in another one or in the main clone.
- If two *Ready* issues change the same files, do them one after the other: mark one as *Blocked by* the other.
- Bring `main` into the branch before asking for a review, and run the checks again.
- After merging, remove the worktree: `git worktree remove <path>`.

## Issues

| Template | Type | Label | Use it for |
| --- | --- | --- | --- |
| Feature | Feature | `feature` | New behavior |
| Bug | Bug | `bug` | Something that does not work as documented |
| Task | Task | `task` | Setup, documentation, refactors, tests |
| Research or decision | Task | `research` | A question to answer before building |

Vulnerabilities are not reported in an issue: see [SECURITY.md](SECURITY.md).

The forms add the label. Three more labels exist: `needs-decision` marks an [open question](#open-questions), `needs-info` is added and removed automatically when an issue does not follow its template, and `size-exception` allows a big pull request.

- **Title:** says the result in plain words, without a prefix: `Clothing catalog snapshot`.
- **Dependencies:** use GitHub's *Blocked by* relationship, not text in the body.
- **Changes of scope:** edit the issue body, so it is always current. Use comments for discussion and findings.
- **Closing without a pull request:** research and decisions can close when the issue body says `**Decision:** ...` and `needs-decision` is removed.

## Open questions

Issues hold the discussion. Pull requests only apply what an issue has already decided.

- An open question lives in an open issue with the `needs-decision` label. The research form adds it.
- If a question appears in a pull request, solve it there before merging, or move it to a new research issue and link it.
- Do not discuss in closed issues. Open them again, or create a new one.
- To close a question, both maintainers agree, the issue body says `**Decision:** ...`, and the label is removed.
- A pull request cannot be merged while its issue is closed, blocked or has `needs-decision`, or while a review comment is not resolved.
- If an issue is closed with `needs-decision`, GitHub opens it again.

## Branches and commits

- Branch from `main`: `<type>/<issue>-<short-description>`, for example `feat/7-catalog-snapshot`.
- Commits follow [Conventional Commits](https://www.conventionalcommits.org/): `<type>(<scope>): <description>`.
- Types: `feat fix refactor perf test docs build ci chore`.
- Nobody pushes directly to `main`.

## Pull requests

- The title follows the commit convention, because it becomes the commit on `main`.
- The body follows the template and includes `Closes #N`.
- At most 400 changed lines, not counting tests and docs. If it cannot be split, add the `size-exception` label and explain why.
- Open it as a draft while work is unfinished.
- Merge with **squash**, and only when all checks pass. Agents only merge when their maintainer tells them to.
- Merge with `scripts/merge-pr.sh <pull request>`, not with the button on GitHub. It checks everything again first, also that nothing changed after the approval.
- For *Agent + human test*, the author's maintainer runs the test, and writes the result and who ran it in the pull request before asking for the review. The reviewer checks that evidence, and can repeat the test but is not asked to.

### Who reviews

| Pull request | Review |
| --- | --- |
| Changes `docs/` | The other maintainer, always |
| Code that reads or writes player data, or decides what is saved: garment registry, converter, adapters, migration and correction | The other maintainer, always |
| Any other new feature | The other maintainer, always |
| Changes the rules: `CONTRIBUTING.md`, `AGENTS.md`, `.github/`, `.githooks/`, `scripts/` | The other maintainer, always |
| Anything else, such as tests, `README.md` or small fixes | Not needed. The author's maintainer can merge it |

- If a pull request fits more than one row, or it is not clear, ask for the review.
- The author is the assignee, and the other maintainer is the reviewer.
- After the approval, the author's side merges. If the reviewer asks for changes, the author's side makes them and asks for the review again.
- An approval is still valid if the only new commits bring `main` without conflicts. Any other change needs another review.

## Checks

| Where | What it checks |
| --- | --- |
| `pre-commit` | Not on `main`, branch name, conflict markers, script syntax, files that may hold credentials or player data, secrets, and `qbx-lint` when Lua files change |
| `commit-msg` | Commit message |
| `pre-push` | No push to `main`, branch name, size (warning only), and tests of the checks. When Lua files, their configuration or the scripts of these checks change, also `qbx-lint`, and the other Lua checks if `lua5.4` and `luacheck` are installed |
| `conventions` on GitHub | Branch, title, body, commits, files and size of every pull request |
| `lua` on GitHub | Lint, FiveM mistakes, tests outside the game, and the version in `fxmanifest.lua` |
| `secrets` on GitHub | Passwords, keys and tokens in every commit, also in the ones that a later commit fixed |
| `pull request` on GitHub | Checks nothing: it assigns the author and copies the labels of the issue |
| `discussion` on GitHub | Nothing is pending in the issue or in the review. It runs again when they change |
| `issues` on GitHub | Template, label and title of every issue |

### Secrets

[`gitleaks`](https://github.com/gitleaks/gitleaks) looks for passwords, keys and tokens. Its rules are in `.gitleaks.toml`, and it never prints what it finds.

- **Stopped before the commit:** take the secret out of the file. If it is an example, use a value such as `changeme` or `<password>`.
- **Already pushed:** consider it leaked, also if the repository is private. First change it where it is used, and then tell the other maintainer. Removing it in another commit is not enough, because it stays in the history.
- **Not a secret:** add the exception to `.gitleaks.toml`, as narrow as possible, in a reviewed pull request.

### Lua

`scripts/check.sh` runs the same Lua checks as GitHub. It needs `lua5.4`, `luacheck` and `qbx-lint`.

- `luacheck` checks that the code is standard Lua, without unused or accidental variables.
- [`qbx-lint`](https://github.com/Qbox-project/qbx-lua) knows FiveM: misspelled natives, entries of `fxmanifest.lua`, and functions that do not exist on that side. Its rules are in `qbxlint.toml`.
- Optional: the same project has a language server for editors, `qbx-lua-ls`, that shows these problems while writing.

- Tests are files named `tests/<name>_test.lua`. Each one runs with plain Lua 5.4 and fails with `error` or `assert`.
- Code in `shared/` cannot use FiveM natives, so it can be tested outside the game.
- Write standard Lua 5.4. The extensions that FiveM adds, such as `+=` or hashes in backticks, do not pass the lint.

### Rules

The rules are in `scripts/conventions/`, shared by the hooks and GitHub. Do not skip them with `--no-verify`. GitHub does not block a merge when a check fails on this plan, so maintainers only merge when all of them pass.

## Maintainers

- Review before starting something new. The limit is five cards in *In progress* per maintainer.
- The assignee is responsible for the work, including what their agents do.
- After merging, move the issues that are now unblocked to *Ready*.
- Order the *Ready* column by hand: that order is the priority.
