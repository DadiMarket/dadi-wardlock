#!/usr/bin/env bash
# Prints the version of fxmanifest.lua, in the current folder. It fails if it is not like 1.2.3.
set -euo pipefail

version="$(sed -nE "s/^[[:space:]]*version[[:space:]]*\(?[[:space:]]*['\"]([^'\"]*)['\"].*/\1/p" fxmanifest.lua | head -n1)"
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "version: the version in fxmanifest.lua is '$version'; it must be like '1.2.3'" >&2
  exit 1
fi
echo "$version"
