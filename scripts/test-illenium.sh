#!/usr/bin/env bash
# Tests illenium/saves.lua and illenium/outfits.lua with the real code of the supported versions of
# illenium-appearance. It needs lua5.4, and curl and git to download. The download is deleted at the end.
# Use: scripts/test-illenium.sh [<version>=<folder>]...
#   With no argument, every version is downloaded. With arguments, only those versions run, from those folders.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
url="https://codeload.github.com/iLLeniumStudios/illenium-appearance/tar.gz/refs/tags"
versions=(5.5.0 5.7.0 6.0.1)
declare -A commits=(
  [5.5.0]=22062a1bdb5e4b96c2ea5b9843f6996fda2cd492
  [5.7.0]=1b003ec169b15f145d519438ba7c6454bf746f27
  [6.0.1]=098e00a6368cd2d1463fbb239e37b2d87f2d2342
)

declare -A folders=()
selected=()
for arg in "$@"; do
  version="${arg%%=*}"
  folder="${arg#*=}"
  if [[ "$arg" != *=* || -z "$folder" || " ${versions[*]} " != *" $version "* ]]; then
    echo "test-illenium: unknown argument: $arg (use <version>=<folder>, version one of ${versions[*]})" >&2
    exit 2
  fi
  [[ -d "$folder" ]] || { echo "test-illenium: there is no folder $folder" >&2; exit 2; }
  [[ -n "${folders[$version]:-}" ]] || selected+=("$version")
  folders[$version]="$(cd "$folder" && pwd)"
done
((${#selected[@]})) || selected=("${versions[@]}")

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Puts the folder of a version in $tmp/<version>, or says why it cannot.
download() {
  local version="$1" archive="$tmp/$1.tar.gz" commit
  if ! curl --fail --silent --show-error --location --retry 2 --max-time 120 -o "$archive" "$url/v$version"; then
    echo "test-illenium: $version could not be downloaded" >&2
    return 1
  fi
  # GitHub writes the commit in the archive of a tag. git stops reading early, so gzip writes to a file first.
  gzip -dc "$archive" >"$tmp/$version.tar" || return 1
  commit="$(git get-tar-commit-id <"$tmp/$version.tar")" || commit="unknown"
  if [[ "$commit" != "${commits[$version]}" ]]; then
    echo "test-illenium: the tag v$version moved: commit $commit, expected ${commits[$version]}." \
      "Review the change before you accept it." >&2
    return 1
  fi
  mkdir "$tmp/$version" && tar -xf "$tmp/$version.tar" --strip-components=1 -C "$tmp/$version"
}

run() {
  local version="$1" folder="${folders[$1]:-}"
  if [[ -z "$folder" ]]; then
    download "$version" || return 1
    folder="$tmp/$version"
  fi
  cd "$root" && LUA_PATH="./?.lua;;" lua5.4 tests/illenium/real.lua "$folder" "$version"
}

# All the versions at once, and the output in order.
pids=()
for version in "${selected[@]}"; do
  run "$version" >"$tmp/$version.log" 2>&1 &
  pids+=("$!")
done
status=0
for i in "${!selected[@]}"; do
  version="${selected[$i]}"
  result=ok
  wait "${pids[$i]}" || { result=failed; status=1; }
  cat "$tmp/$version.log"
  echo "illenium-appearance $version: $result"
done
exit "$status"
