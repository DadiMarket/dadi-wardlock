#!/usr/bin/env bash
# Builds the package that server owners download, from the last commit, and prints its path.
# Usage: scripts/build-release.sh <folder> [<tag>]      With a tag, it has to be the one of the version.
set -euo pipefail

out="$(cd "${1:?usage: build-release.sh <folder> [<tag>]}" && pwd)"
tag="${2-}"
scripts="$(cd "$(dirname "$0")" && pwd)"
cd "$(git rev-parse --show-toplevel)"
resource="dadi-wardlock" # other resources use this name, such as the exports and illenium/saves.lua

# Only what a server needs. A new folder has to be added here.
content=(LICENSE README.md client config.lua docs fxmanifest.lua illenium reports server shared)

version="$("$scripts/version.sh")"
if [[ -n "$tag" && "$tag" != "v$version" ]]; then
  echo "build-release: the tag is $tag, but the version in fxmanifest.lua is $version" >&2
  exit 1
fi

# Every script of the manifest has to be in the package. The ones that start with @ belong to other resources.
packed="$(git ls-tree -r --name-only HEAD -- "${content[@]}")"
patterns="$(sed 's/--.*//' fxmanifest.lua | grep -oE "['\"][^'\"]+\.(lua|js|html|css)['\"]" | tr -d "'\"" | grep -v '^@' || true)"
while IFS= read -r pattern; do
  [[ -n "$pattern" ]] || continue
  files="$(git ls-files -- "$pattern")"
  [[ -n "$files" ]] || { echo "build-release: fxmanifest.lua names $pattern, which does not exist" >&2; exit 1; }
  while IFS= read -r file; do
    grep -qxF -- "$file" <<<"$packed" || { echo "build-release: $file is not in the package" >&2; exit 1; }
  done <<<"$files"
done <<<"$patterns"

package="$out/$resource-$version.zip"
TZ=UTC git archive --format=zip --prefix="$resource/" --output="$package" HEAD -- "${content[@]}"
echo "$package"
