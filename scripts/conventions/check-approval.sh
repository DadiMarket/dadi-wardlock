#!/usr/bin/env bash
# Fails when a pull request changed after it was approved. Bringing main without conflicts is not a change.
# Usage: check-approval.sh <main> <approved commit> <current commit>
set -euo pipefail

main="${1:?usage: check-approval.sh <main> <approved commit> <current commit>}"
approved="${2:?missing the approved commit}"
current="${3:?missing the current commit}"

# The identifier of what a commit changes compared with main. It ignores line numbers.
change() {
  local base
  base="$(git merge-base "$main" "$1")"
  git diff "$base" "$1" | git patch-id --stable | cut -d' ' -f1
}

before="$(change "$approved")"
after="$(change "$current")"
if [[ "$before" != "$after" ]]; then
  echo "approval: the pull request changed after the approval of ${approved:0:7}; ask for another review" >&2
  exit 1
fi
