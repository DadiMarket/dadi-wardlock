#!/usr/bin/env bash
# Claims a Ready issue: assigns it, creates its branch and its own worktree, and moves the card.
# Usage: scripts/start-issue.sh <issue> <type>      Example: scripts/start-issue.sh 7 feat
# shellcheck disable=SC2016 # $n and $me belong to GraphQL and jq
set -euo pipefail

issue="${1:?usage: start-issue.sh <issue> <type>}"
type="${2:?usage: start-issue.sh <issue> <type>}"
repo="DadiMarket/dadi-wardlock"
max_in_progress=5
[[ "$issue" =~ ^[1-9][0-9]*$ ]] || { echo "start-issue: the issue must be a number" >&2; exit 1; }
stop() {
  echo "start-issue: $*" >&2
  exit 1
}

me="$(gh api user --jq .login)"
data="$(gh api graphql -F n="$issue" -f query='query($n: Int!) {
  organization(login: "DadiMarket") { projectV2(number: 7) { id
    field(name: "Status") { ... on ProjectV2SingleSelectField { id options { id name } } }
    items(first: 100, query: "is:open status:\"In progress\"") { nodes { content { ... on Issue {
      assignees(first: 10) { nodes { login } } } } } } } }
  repository(owner: "DadiMarket", name: "dadi-wardlock") { issue(number: $n) { title state
    assignees(first: 10) { nodes { login } }
    labels(first: 20) { nodes { name } }
    blockedBy(first: 50) { nodes { number state } }
    projectItems(first: 10) { nodes { id project { number }
      status: fieldValueByName(name: "Status") { ... on ProjectV2ItemFieldSingleSelectValue { name } }
      executor: fieldValueByName(name: "Executor") { ... on ProjectV2ItemFieldSingleSelectValue { name } } } } } }
}')"
get() { jq -r --arg me "$me" "$1" <<<"$data"; }
card='.data.repository.issue.projectItems.nodes[] | select(.project.number == 7)'

[[ "$(get .data.repository.issue.state)" == OPEN ]] || stop "#$issue is not open"
status="$(get "$card | .status.name")"
[[ "$status" == Ready ]] || stop "#$issue is in '${status:-no status}', not in Ready"
[[ "$(get "$card | .executor.name")" != Human ]] || stop "#$issue is a decision or a manual test: it has no branch"
blockers="$(get '[.data.repository.issue.blockedBy.nodes[] | select(.state == "OPEN") | "#\(.number)"] | join(" ")')"
[[ -z "$blockers" ]] || stop "#$issue is blocked by $blockers"
labels=" $(get '[.data.repository.issue.labels.nodes[].name] | join(" ")') "
if [[ "$labels" == *" needs-decision "* && "$labels" != *" research "* ]]; then
  stop "#$issue has an open question; decide it and remove needs-decision first"
fi
others="$(get '[.data.repository.issue.assignees.nodes[].login | select(. != $me)] | join(" ")')"
[[ -z "$others" ]] || stop "#$issue is assigned to $others"
mine="$(get '[.data.organization.projectV2.items.nodes[] | select(any(.content.assignees.nodes[]?; .login == $me))] | length')"
((mine < max_in_progress)) || stop "you already have $mine cards in progress; finish one first"

slug="$(get .data.repository.issue.title | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g' | cut -c1-40 | sed -E 's/^-+|-+$//g')"
branch="$type/$issue-$slug"
root="$(git rev-parse --show-toplevel)"
"$root/scripts/conventions/check-branch.sh" "$branch"
taken="$(git ls-remote --heads origin "refs/heads/*/$issue-*")"
[[ -z "$taken" ]] || stop "#$issue already has a branch: ${taken##*refs/heads/}"

git fetch --quiet origin main
common="$(cd "$(git rev-parse --git-common-dir)/.." && pwd)"
worktree="$common/../dadi-wardlock-worktrees/$issue-$slug"
git worktree add --quiet --no-track -b "$branch" "$worktree" origin/main
# The pushed branch tells everyone else that the issue is taken.
git -C "$worktree" push --quiet -u origin "$branch"
gh issue edit "$issue" --repo "$repo" --add-assignee "$me" >/dev/null
gh project item-edit --id "$(get "$card | .id")" --project-id "$(get .data.organization.projectV2.id)" \
  --field-id "$(get .data.organization.projectV2.field.id)" \
  --single-select-option-id "$(get '.data.organization.projectV2.field.options[] | select(.name == "In progress") | .id')" >/dev/null
echo "#$issue is yours. Work in: $(cd "$worktree" && pwd)"
