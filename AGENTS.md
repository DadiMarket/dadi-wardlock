# Instructions for AI agents

For anyone who contributes to wardlock with an AI agent. The person who sends the change is responsible for it: they read it, understand it and answer the review.

Read [CONTRIBUTING.md](CONTRIBUTING.md) for the workflow and [docs/](docs/README.md) for the design and the technical documentation.

## Starting

1. Work on the issue you were given. In the Dadi Market team, if you were not given one, take the top unassigned card in the *Agent queue* view. Do not take one that has open blockers, that is assigned to someone else, or that is a decision or a manual test.
2. Read the whole issue, its comments and its blockers. If it does not have the `accepted` label, its pull request cannot be merged: ask in the issue, and do not start something big until a maintainer accepts it.
3. If something is ambiguous or contradicts the documents in `docs/`, ask in a comment on the issue and stop. Do not guess. In the Dadi Market team, also move the card to *Backlog*.
4. Create the branch as `CONTRIBUTING.md` says. In the Dadi Market team, run `scripts/start-issue.sh <issue> <type>` and work only in the worktree it creates. If it stops, do not work around it.
5. Write your plan in one comment on the issue that starts with `## Progress`. Keep editing that same comment, so anyone can continue the work.

## Working

- For a bug, reproduce it before changing anything.
- The issue holds the discussion, not the pull request. Write questions, options and answers there.
- When you find an open question, add `needs-decision` to the issue, or create a research issue and link it. Only remove the label when the maintainers agree and the issue says `**Decision:** ...`.
- Stay within the issue's scope. If you find something else, open a new issue.
- Points marked **to be verified** in the design are not facts. Do not build on them until their issue is closed.
- Never skip the hooks with `--no-verify`, and never touch another issue's branch or worktree.
- Never put real player data, credentials or server keys in code, tests, logs or issues.
- Never run migrations against a real server's database.

## Finishing

1. Bring `origin/main` into the branch and run the checks again.
2. Check every *Done when* point and write the evidence in the pull request: command, output or file.
3. Say clearly what you did not test. Never mark an in-game test as done if a person did not do it. If the change needs a test in the game, ask the person you work for to run it.
4. Update the documents in `docs/` if the behavior, an API or a decision changed.
5. Move to an issue any question that is still open. Open the pull request with the template, wait for its checks to pass, and for the result of the test in the game if it needs one. Then ask for the review and stop.
6. In the Dadi Market team, also move the card to *In review*. Merge only with `scripts/merge-pr.sh`, when the review is approved or not needed, and the person you work for told you to. Never merge someone else's pull request.

When a review asks for changes, solve or answer every comment before asking for another review.

## Creating issues from the command line

The forms only work in the browser. With `gh issue create --body-file`, use the labels of the matching form in `.github/ISSUE_TEMPLATE/` as `###` headings, in the same order. Then set its label. In the Dadi Market team, also set its Type, and its Executor and Phase in the project board.
