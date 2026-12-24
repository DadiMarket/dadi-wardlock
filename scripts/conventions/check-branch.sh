#!/usr/bin/env bash
# Usage: check-branch.sh <branch>
set -euo pipefail

branch="${1-}"
types="feat fix refactor perf test docs build ci chore"
pattern="^(${types// /|})/[1-9][0-9]*-[a-z0-9]+(-[a-z0-9]+)*$"

if [[ ! "$branch" =~ $pattern ]] || ((${#branch} > 60)); then
  {
    echo "invalid branch name: ${branch}"
    echo "  format:  <type>/<issue>-<short-description>, lowercase, max 60 characters"
    echo "  types:   ${types}"
    echo "  example: feat/7-catalog-snapshot"
    echo "  rename:  git branch -m <new-name>"
  } >&2
  exit 1
fi
