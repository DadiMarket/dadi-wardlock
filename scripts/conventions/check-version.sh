#!/usr/bin/env bash
# Only the pull request of release-please changes the version, and it is the same everywhere: fxmanifest.lua,
# .release-please-manifest.json and the title, which gives the tag and the GitHub release.
# Usage: check-version.sh <base commit> <commit>, with PR_TITLE, PR_HEAD and PR_HEAD_REPO
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
stop() {
  echo "version: $*" >&2
  exit 1
}
version() {
  git show "$1:fxmanifest.lua" >"$tmp/fxmanifest.lua"
  (cd "$tmp" && "$here/../version.sh")
}

base="$(version "${1:?missing base}")"
head="$(version "${2:?missing commit}")"
json="$(git show "$2:.release-please-manifest.json" | jq -r '.["."]')"
[[ "$json" == "$head" ]] || stop "fxmanifest.lua has $head, but .release-please-manifest.json has $json"

if ! "$here/is-release.sh"; then
  [[ "$head" == "$base" ]] || stop "only the pull request of release-please changes the version, from $base to $head"
  exit 0
fi
[[ "${PR_TITLE-}" == "chore(main): release $head" ]] || stop "fxmanifest.lua has $head, but the title is '${PR_TITLE-}'"
[[ "$head" != "$base" && "$(printf '%s\n' "$base" "$head" | sort -V | tail -n1)" == "$head" ]] ||
  stop "$head has to be greater than $base"
