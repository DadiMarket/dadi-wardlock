#!/usr/bin/env bash
# Tests for build-release.sh: some in a temporary repository, and one with the real one.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
# Inside a hook, git points these variables to the real repository, and the tests would write in it.
# shellcheck disable=SC2046 # one word per variable
unset $(git rev-parse --local-env-vars)
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/out"
failures=0
fail() {
  echo "FAIL: $*"
  failures=$((failures + 1))
}

run() { # run <pass|message> <name> <manifest> [<tag>]
  local want="$1" name="$2" dir="$tmp/repo" got
  rm -rf "$dir"
  git init -q "$dir"
  mkdir -p "$dir"/{client,docs,extra,illenium,reports,server,shared,tests}
  for file in LICENSE README.md client/main.lua config.lua docs/a.md extra/new.lua illenium/saves.lua \
    reports/README.md server/main.lua shared/a.lua tests/a_test.lua; do
    echo "-- $file" >"$dir/$file"
  done
  printf '%s\n' "$3" >"$dir/fxmanifest.lua"
  git -C "$dir" add -A
  git -C "$dir" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit -qm "test"
  echo "not committed" >"$dir/server/other.lua"
  if got="$(cd "$dir" && "$root/scripts/build-release.sh" "$tmp/out" "${4-}" 2>&1)"; then
    [[ "$want" == pass ]] || fail "$name: it did not stop"
  else
    [[ "$want" != pass && "$got" == *"$want"* ]] || fail "$name: $got"
  fi
}
manifest="version '1.2.3'
shared_scripts { 'config.lua', 'shared/*.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server/main.lua' }"

run pass "without a tag" "$manifest"
run pass "tag of the version" "$manifest" v1.2.3
want="dadi-wardlock/LICENSE dadi-wardlock/README.md dadi-wardlock/client/main.lua dadi-wardlock/config.lua dadi-wardlock/docs/a.md dadi-wardlock/fxmanifest.lua dadi-wardlock/illenium/saves.lua dadi-wardlock/reports/README.md dadi-wardlock/server/main.lua dadi-wardlock/shared/a.lua"
got="$(unzip -Z1 "$tmp/out/dadi-wardlock-1.2.3.zip" | grep -v '/$' | LC_ALL=C sort | tr '\n' ' ')"
[[ "$got" == "$want " ]] || fail "content of the package: $got"
run "the tag is v1.2.4" "another tag" "$manifest" v1.2.4
run "the tag is 1.2.3" "tag without v" "$manifest" 1.2.3
run "must be like '1.2.3'" "no version" "game 'gta5'"
run "extra/new.lua is not in the package" "a folder that is not packed" "$manifest
client_script 'extra/*.lua'"
run "client/none.lua, which does not exist" "a script that does not exist" "$manifest
client_script 'client/none.lua'"
run pass "a comment is not a script" "$manifest
-- client_script 'client/none.lua'"

# The real package.
if package="$(cd "$root" && scripts/build-release.sh "$tmp/out")"; then
  names="$(unzip -Z1 "$package")"
  for file in fxmanifest.lua config.lua LICENSE illenium/saves.lua server/main.lua docs/README.md; do
    grep -qxF "dadi-wardlock/$file" <<<"$names" || fail "the real package does not have $file"
  done
  if grep -E '^dadi-wardlock/(tests|tools|scripts|\.)' <<<"$names"; then fail "the real package has development files"; fi
else
  fail "the real package was not built"
fi

((failures == 0)) || { echo "build-release: $failures failed" >&2; exit 1; }
echo "build-release: all tests passed"
