#!/usr/bin/env bash
# Prints, as JSON, what check-discussion.sh needs to know about a pull request.
# Usage: pr-state.sh <pull request>
set -euo pipefail

pr="${1:?usage: pr-state.sh <pull request>}"
repo="${GH_REPO:-DadiMarket/dadi-wardlock}"
branch="$(gh api "repos/$repo/pulls/$pr" --jq .head.ref)"
[[ "$branch" =~ ^[a-z]+/([1-9][0-9]*)- ]] || { echo "the branch $branch has no issue number" >&2; exit 1; }

# shellcheck disable=SC2016 # the variables belong to GraphQL
gh api graphql -F pr="$pr" -F issue="${BASH_REMATCH[1]}" -f owner="${repo%/*}" -f name="${repo#*/}" -f query='
query($owner: String!, $name: String!, $pr: Int!, $issue: Int!) { repository(owner: $owner, name: $name) {
  pullRequest(number: $pr) { reviewDecision
    reviewThreads(first: 100) { nodes { isResolved path } } }
  issue(number: $issue) { number state
    labels(first: 20) { nodes { name } }
    blockedBy(first: 50) { nodes { number state } } } } }' --jq .data.repository
