# Instructions for agents

Read [CONTRIBUTING.md](CONTRIBUTING.md) for the workflow and [docs/](docs/README.md) for the design and the technical documentation.

## Starting

1. Work on the issue you were given. If you were not given one, take the top unassigned card in the *Agent queue* view.
2. Do not take issues with Executor *Human*, with open blockers, or that are assigned to someone else.
3. Read the whole issue, its comments and its blockers.
4. If something is ambiguous or contradicts the documents in `docs/`, ask in a comment on the issue, move it to *Backlog* and stop. Do not guess.
5. Run `scripts/start-issue.sh <issue> <type>` and work only in the worktree it creates. If it stops, do not work around it.
6. Write your plan in one comment on the issue that starts with `## Progress`. Keep editing that same comment, so anyone can continue the work.

## Working

- For a bug, reproduce it before changing anything.
- The issue holds the discussion, not the pull request. Write questions, options and answers there.
- When you find an open question, add `needs-decision` to the issue, or create a research issue and link it. Only remove the label when both maintainers agree and the issue says `**Decision:** ...`.
- Stay within the issue's scope. If you find something else, open a new issue in *Backlog*.
- Points marked **to be verified** in the design are not facts. Do not build on them until their issue is closed.
- Never skip the hooks with `--no-verify`, and never touch another issue's branch or worktree.
- Never put real player data, credentials or server keys in code, tests, logs or issues.
- Never run migrations against a real server's database.

## Finishing

1. Bring `origin/main` into the branch and run the checks again.
2. Check every *Done when* point and write the evidence in the pull request: command, output or file.
3. Say clearly what you did not test. Never mark an in-game test as done if a person did not do it. If the issue is *Agent + human test*, ask your own maintainer to run it, never the other one.
4. Update the documents in `docs/` if the behavior, an API or a decision changed.
5. Move to an issue any question that is still open. Open the pull request with the template and wait for its checks to pass. If the issue is *Agent + human test*, also wait for the result of the test. Then move the card to *In review*, ask the other maintainer for a review if "Who reviews" in `CONTRIBUTING.md` says so, and stop. Merge with `scripts/merge-pr.sh`, only if the review is approved or not needed, and your maintainer told you to. Never merge someone else's pull request.

When a review asks for changes, solve or answer every comment before asking for another review.

## Creating issues from the command line

The forms only work in the browser. With `gh issue create --body-file`, use the labels of the matching form in `.github/ISSUE_TEMPLATE/` as `###` headings, in the same order. Then set its Type and label, and its Executor and Phase in the Project.
