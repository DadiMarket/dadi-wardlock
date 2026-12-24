#!/usr/bin/env bash
# Tests for check.sh, each one in a temporary repository.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
# Inside a hook, git points these variables to the real repository, and the tests would write in it.
# shellcheck disable=SC2046 # one word per variable
unset $(git rev-parse --local-env-vars)
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=0

run() { # run <pass|fail> <name> [<file> <content>]...
  local want="$1" name="$2" dir="$tmp/repo" got=fail
  shift 2
  rm -rf "$dir"
  git init -q "$dir"
  cp "$root/.luacheckrc" "$root/qbxlint.toml" "$dir/"
  while (($# > 0)); do
    mkdir -p "$(dirname "$dir/$1")"
    printf '%s\n' "$2" >"$dir/$1"
    shift 2
  done
  git -C "$dir" add -A
  if (cd "$dir" && "$root/scripts/check.sh") >"$tmp/out" 2>&1; then got=pass; fi
  [[ "$got" == "$want" ]] || { echo "FAIL: $name: want $want, got $got"; cat "$tmp/out"; failures=$((failures + 1)); }
}
manifest="fx_version 'cerulean'
game 'gta5'
version '0.1.0'"
client="$manifest
client_scripts { 'client/*.lua' }"
module="local M = {}
function M.add(a, b) return a + b end
return M"

run pass "no Lua files"
run pass "good project" fxmanifest.lua "$client"$'\n'"shared_scripts { 'shared/*.lua' }" shared/sum.lua "$module" client/main.lua "print(PlayerPedId())" \
  tests/sum_test.lua "assert(require('shared.sum').add(1, 2) == 3)"
run fail "bad version" fxmanifest.lua "${manifest/0.1.0/v1}"
run fail "no version" fxmanifest.lua "game 'gta5'"
run fail "syntax error" client/main.lua "local x = = 1"
run fail "unused variable" server/main.lua "local x = 1"
run fail "global by mistake" server/main.lua "total = 1"
run fail "native in shared" shared/a.lua "print(PlayerPedId())"
run fail "misspelled native" fxmanifest.lua "$client" client/main.lua "print(PlayerPedIdd())"
run fail "server function in the client" fxmanifest.lua "$client" client/main.lua "print(os.time())"
run fail "misspelled manifest entry" fxmanifest.lua "${manifest/fx_version/fxversion}"
run pass "hash with GetHashKey" fxmanifest.lua "$client" client/main.lua "print(GetHashKey('mp_m_freemode_01'))"
run fail "failing test" tests/a_test.lua "assert(1 == 2)"

((failures == 0)) || { echo "$failures test(s) failed"; exit 1; }
echo "check: all tests passed"
