#!/usr/bin/env bash
# Checks a commit subject or pull request title.
# Usage: check-title.sh "<title>"
set -euo pipefail

title="${1-}"
types="feat fix refactor perf test docs build ci chore"
pattern="^(${types// /|})(\([a-z0-9]+(-[a-z0-9]+)*\))?!?: [^A-Z ].*[^. ]$"

if [[ ! "$title" =~ $pattern ]] || ((${#title} > 72)); then
  {
    echo "invalid title: ${title}"
    echo "  format:  <type>(<scope>): <description>, max 72 characters"
    echo "           the scope is optional; lowercase start, no final period"
    echo "  types:   ${types}"
    echo "  example: feat(snapshot): save the game build"
  } >&2
  exit 1
fi
