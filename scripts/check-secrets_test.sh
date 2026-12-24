#!/usr/bin/env bash
# Tests for check-secrets.sh and .gitleaks.toml, each one in a temporary repository.
# The made-up secrets are written in two parts, so this file does not look like one.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
# Inside a hook, git points these variables to the real repository, and the tests would write in it.
# shellcheck disable=SC2046 # one word per variable
unset $(git rev-parse --local-env-vars)
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=0
repo="$tmp/repo"

fresh() {
  rm -rf "$repo"
  git init -q "$repo"
  cp "$root/.gitleaks.toml" "$repo/"
}
commit() { git -C "$repo" -c user.name=t -c user.email=t@localhost -c core.hooksPath=/dev/null commit -qm test; }
expect() { # expect <rule|clean> <name> <secret> [<option>]
  local want="$1" name="$2" secret="$3" got=clean
  shift 3
  if ! (cd "$repo" && "$root/scripts/check-secrets.sh" "$@") >"$tmp/out" 2>&1; then
    got="$(sed -n 's/^RuleID: *//p' "$tmp/out" | sort -u | paste -sd, -)"
  fi
  [[ "$got" == "$want" ]] || { echo "FAIL: $name: want $want, got ${got:-an error}"; failures=$((failures + 1)); }
  if [[ -n "$secret" ]] && grep -qF -- "$secret" "$tmp/out"; then
    echo "FAIL: $name: the secret was printed"
    failures=$((failures + 1))
  fi
}
staged() { # staged <rule|clean> <name> <line> [<secret>]
  fresh
  printf '%s\n' "$3" >"$repo/server.cfg"
  git -C "$repo" add -A
  expect "$1" "$2" "${4:-}" --staged
}

random=q7Zt2Lw9Xc4Vb8Nm3Rk6
staged fivem-license-key "license key" "key: cfxk""_${random}_4fGh2" "$random"
staged fivem-server-setting "old license key" "sv_licenseKey"" \"$random\"" "$random"
staged fivem-server-setting "Steam key" "set steam_webApiKey"" \"$random\"" "$random"
staged fivem-server-setting "RCON password" "rcon_password"" hunter22" hunter22
staged fivem-server-setting "Tebex secret" "set sv_tebexSecret"" \"$random\"" "$random"
staged discord-webhook "Discord webhook" \
  "local url = 'https://discord.com/api/web""hooks/123456789012345678/${random}_$random'" "$random"
staged database-url "database URL" "set mysql_connection_string \"mysql""://root:hunter22@localhost/fivem\"" hunter22
staged database-settings "database settings" \
  "set mysql_connection_string"" \"server=localhost;uid=root;password=hunter22;database=fivem\"" hunter22
staged github-pat "rules of gitleaks" "token = gh""p_${random}a1B2c3D4e5F6g7H8" "$random"

staged clean "examples" 'set sv_licenseKey "changeme"
set steam_webApiKey "none"
set sv_tebexSecret "changeme"
rcon_password <password>
set mysql_connection_string "mysql://user:password@localhost/fivem?charset=utf8mb4"
set mysql_connection_string "server=localhost;uid=root;password=password;database=fivem"
local key = GetConvar("sv_licenseKey", "")'
staged clean "fingerprints of clothing files" 'xxh64-3x4k:102400:9f3b1c7de2a45f60'

# A secret that a later commit removes is still in the history.
fresh
echo "rcon_password"" hunter22" >"$repo/server.cfg"
git -C "$repo" add -A && commit
git -C "$repo" rm -q server.cfg && commit
expect clean "nothing staged" "" --staged
expect fivem-server-setting "removed in a later commit" hunter22

((failures == 0)) && echo "check-secrets: all tests passed"
exit $((failures > 0))
