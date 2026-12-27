#!/usr/bin/env bash
# Checks that a change that breaks something has `!` in PR_TITLE. Reads the messages of the commits.
# Usage: check-breaking.sh <base commit> <commit> <messages
set -euo pipefail

here="$(dirname "$0")"
base="$("$here/public-api.sh" "${1:?missing base}")"
head="$("$here/public-api.sh" "${2:?missing commit}")"
title="${PR_TITLE-}"
breaking='^[a-z]+(\([^)]*\))?!:'
if grep -qE '^BREAKING[ -]CHANGE:' && [[ ! "$title" =~ $breaking ]]; then
  echo "::warning::a commit says BREAKING CHANGE, but only the title reaches main; if it breaks something, write ! in the title"
fi

# If a dependency is not needed any more, the owner does not have to do anything.
removed="$(LC_ALL=C comm -23 <(echo "$base") <(echo "$head") | grep -v '^dependency ' || true)"
added="$(LC_ALL=C comm -13 <(echo "$base") <(echo "$head"))"
needed="$(grep '^dependency ' <<<"$added" || true)" # the owner has to install it
if [[ -n "$removed$needed" && ! "$title" =~ $breaking ]]; then
  {
    echo "breaking change: the title needs a !, such as 'feat!: ...', because this changes what others use:"
    if [[ -n "$removed" ]]; then awk '{ print "  removed or changed: " $0 }' <<<"$removed"; fi
    if [[ -n "$needed" ]]; then awk '{ print "  now needed: " $0 }' <<<"$needed"; fi
  } >&2
  exit 1
fi
if [[ -n "$added" && ! "$title" =~ $breaking && ! "$title" =~ ^feat ]]; then
  echo "::warning::this adds something that others can use, so its type may be feat: $(paste -sd ';' <<<"$added")"
fi
