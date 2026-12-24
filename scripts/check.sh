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
  "$scripts/version.sh" >/dev/null || status=1
fi

luacheck --codes "${lua_files[@]}" || status=1
"$scripts/check-fivem.sh" || status=1

mapfile -t tests < <(git ls-files 'tests/*_test.lua')
for file in "${tests[@]}"; do
  echo "test: $file"
  LUA_PATH="./?.lua;;" lua5.4 "$file" || { echo "check: $file failed" >&2; status=1; }
done
exit "$status"
