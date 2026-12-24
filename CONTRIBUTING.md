# Workflow

Two maintainers run this project, each with their own AI agents. Work is tracked in the [Project board](https://github.com/orgs/DadiMarket/projects/7). There are no sprints and no estimates.

Run `scripts/setup.sh` once after cloning: it turns on the git hooks. The scripts need `git`, `gh`, `jq` and `perl`, and `gh` needs the `project` permission (`gh auth refresh -s project`).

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
| Agent + human test | An agent builds it, and a maintainer verifies it in game or on a server before merging |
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

The forms add the label. Two more labels exist: `needs-info` is added and removed automatically when an issue does not follow its template, and `size-exception` allows a big pull request.

- **Title:** says the result in plain words, without a prefix: `Clothing catalog snapshot`.
- **Dependencies:** use GitHub's *Blocked by* relationship, not text in the body.
- **Changes of scope:** edit the issue body, so it is always current. Use comments for discussion and findings.
- **Closing without a pull request:** decisions and research may close with a comment that links the result.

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
- For *Agent + human test*, the maintainer writes the result of the test in the pull request before merging.

### Who reviews

| Pull request | Review |
| --- | --- |
| Changes `docs/design.md` | The other maintainer, always |
| Code that reads or writes player data, or decides what is saved: garment registry, converter, adapters, migration and correction | The other maintainer, always |
| Any other new feature | The other maintainer, always |
| Changes the rules: `CONTRIBUTING.md`, `AGENTS.md`, `.github/`, `.githooks/`, `scripts/` | The other maintainer, always |
| Anything else, such as tests, other docs or small fixes | Not needed. The author's maintainer can merge it |

- If a pull request fits more than one row, or it is not clear, ask for the review.
- The author is the assignee, and the other maintainer is the reviewer.
- After the approval, the author's side merges. If the reviewer asks for changes, the author's side makes them and asks for the review again.
- An approval is still valid if the only new commits bring `main` without conflicts. Any other change needs another review.

## Checks

| Where | What it checks |
| --- | --- |
| `pre-commit` | Not on `main`, branch name, conflict markers, script syntax, files that may hold credentials or player data |
| `commit-msg` | Commit message |
| `pre-push` | No push to `main`, branch name, size (warning only), tests of the checks, and the Lua checks if the tools are installed |
| `conventions` on GitHub | Branch, title, body, commits, files and size of every pull request |
| `lua` on GitHub | Lint, tests outside the game, and the version in `fxmanifest.lua` |
| `pull request` on GitHub | Checks nothing: it assigns the author and copies the labels of the issue |
| `issues` on GitHub | Template, label and title of every issue |

### Lua

`scripts/check.sh` runs the same Lua checks as GitHub. It needs `lua5.4` and `luacheck`.

- Tests are files named `tests/<name>_test.lua`. Each one runs with plain Lua 5.4 and fails with `error` or `assert`.
- Code in `shared/` cannot use FiveM natives, so it can be tested outside the game.
- Write standard Lua 5.4. The extensions that FiveM adds, such as `+=` or hashes in backticks, do not pass the lint.

### Rules

The rules are in `scripts/conventions/`, shared by the hooks and GitHub. Do not skip them with `--no-verify`. GitHub does not block a merge when a check fails on this plan, so maintainers only merge when all of them pass.

## Maintainers

- Review before starting something new. The limit is two cards in *In progress* and two in *In review* per maintainer.
- The assignee is responsible for the work, including what their agents do.
- After merging, move the issues that are now unblocked to *Ready*.
- Order the *Ready* column by hand: that order is the priority.
