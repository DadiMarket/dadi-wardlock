#!/usr/bin/env bash
# Prints, as JSON, what check-discussion.sh needs to know about a pull request.
# Usage: pr-state.sh <pull request>
set -euo pipefail

pr="${1:?usage: pr-state.sh <pull request>}"
repo="${GH_REPO:-DadiMarket/dadi-wardlock}"
read -r branch head_repo < <(gh api "repos/$repo/pulls/$pr" --jq '"\(.head.ref) \(.head.repo.full_name)"')
release=false with_issue=true issue=0
if [[ "$branch" == release-please--branches--main && "$head_repo" == "$repo" ]]; then
  release=true with_issue=false # the pull request of release-please has no issue
elif [[ "$branch" =~ ^[a-z]+/([1-9][0-9]*)- ]]; then
  issue="${BASH_REMATCH[1]}"
else
  echo "the branch $branch has no issue number" >&2
  exit 1
fi

# shellcheck disable=SC2016 # the variables belong to GraphQL
gh api graphql -F pr="$pr" -F issue="$issue" -F withIssue="$with_issue" \
  -f owner="${repo%/*}" -f name="${repo#*/}" -f query='
query($owner: String!, $name: String!, $pr: Int!, $issue: Int!, $withIssue: Boolean!) { repository(owner: $owner, name: $name) {
  pullRequest(number: $pr) { reviewDecision
    reviewThreads(first: 100) { nodes { isResolved path } } }
  issue(number: $issue) @include(if: $withIssue) { number state
    labels(first: 20) { nodes { name } }
    blockedBy(first: 50) { nodes { number state } } } } }' --jq .data.repository | jq --argjson release "$release" '. + {release: $release}'
