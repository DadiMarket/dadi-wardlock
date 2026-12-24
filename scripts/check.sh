#!/usr/bin/env bash
# Checks the Lua code: manifest version, lint, and the tests that run outside the game.
# Needs lua5.4 and luacheck (Ubuntu: sudo apt install lua5.4 lua-check), and qbx-lint (scripts/install-qbx-lint.sh).
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
cd "$(git rev-parse --show-toplevel)"

mapfile -t lua_files < <(git ls-files '*.lua')
if ((${#lua_files[@]} == 0)); then
  echo "check: there are no Lua files yet"
  exit 0
fi
for tool in lua5.4 luacheck; do
  command -v "$tool" >/dev/null || { echo "check: $tool is missing (sudo apt install lua5.4 lua-check)" >&2; exit 1; }
done
status=0

if [[ -f fxmanifest.lua ]]; then
  # The release workflow of dadi-gitops reads the version the same way.
  version="$(sed -nE "s/^[[:space:]]*version[[:space:]]*\(?[[:space:]]*['\"]([^'\"]*)['\"].*/\1/p" fxmanifest.lua | head -n1)"
  if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "check: the version in fxmanifest.lua is '$version'; it must be like '1.2.3'" >&2
    status=1
  fi
fi

luacheck --codes "${lua_files[@]}" || status=1
"$scripts/check-fivem.sh" || status=1

mapfile -t tests < <(git ls-files 'tests/*_test.lua')
for file in "${tests[@]}"; do
  echo "test: $file"
  LUA_PATH="./?.lua;;" lua5.4 "$file" || { echo "check: $file failed" >&2; status=1; }
done
exit "$status"
