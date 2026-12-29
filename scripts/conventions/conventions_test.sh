#!/usr/bin/env bash
# Tests for the checks in this folder.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# Inside a hook, git points these variables to the real repository, and the tests would write in it.
# shellcheck disable=SC2046 # one word per variable
unset $(git rev-parse --local-env-vars)
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=0

expect() { # expect <pass|fail> <name> <command...>
  local want="$1" name="$2" got=fail
  shift 2
  if "$@" >/dev/null 2>&1; then got=pass; fi
  [[ "$got" == "$want" ]] || { echo "FAIL: $name: want $want, got $got"; failures=$((failures + 1)); }
}
title() { "$here/check-title.sh" "$1"; }
branch() { "$here/check-branch.sh" "$1"; }
msg() { printf '%b' "$1" >"$tmp/msg"; "$here/check-commit-msg.sh" "$tmp/msg"; }
size() { printf '%b' "$1" >"$tmp/size"; "$here/check-pr-size.sh" <"$tmp/size"; }
pr() { PR_BASE="$1" PR_HEAD="$2" PR_TITLE="$3" PR_BODY="$4" PR_HEAD_REPO="${5-}" GITHUB_REPOSITORY=DadiMarket/dadi-wardlock "$here/check-pr.sh"; }
issue() { ISSUE_TITLE="$1" ISSUE_LABELS="$2" ISSUE_BODY="$3" "$here/check-issue.sh"; }

expect pass "title" title "feat: add the snapshot"
expect pass "title scope" title "fix(converter): keep empty props"
expect pass "title breaking" title "feat(api)!: rename the export"
expect pass "title 72" title "feat: $(printf 'a%.0s' {1..66})"
expect fail "title 73" title "feat: $(printf 'a%.0s' {1..67})"
expect fail "title empty" title ""
expect fail "title no type" title "add the snapshot"
expect fail "title unknown type" title "feature: add the snapshot"
expect fail "title uppercase" title "feat: Add the snapshot"
expect fail "title period" title "feat: add the snapshot."
expect fail "title bad scope" title "feat(My_Scope): add"

expect pass "branch" branch feat/7-catalog-snapshot
expect fail "branch no issue" branch feat/catalog-snapshot
expect fail "branch issue 0" branch feat/0-catalog
expect fail "branch no description" branch feat/7
expect fail "branch unknown type" branch feature/7-catalog
expect fail "branch uppercase" branch feat/7-Catalog
expect fail "branch too long" branch "feat/7-$(printf 'a%.0s' {1..54})"
expect fail "branch main" branch main

expect pass "message" msg "feat: add it\n"
expect pass "message body" msg "feat: add it\n\nWhy it is needed.\n"
expect pass "message comments" msg "feat: add it\n# comment\n"
expect pass "message merge" msg "Merge branch 'main' into feat/7-x\n"
expect fail "message no blank line" msg "feat: add it\nbody\n"
expect fail "message free text" msg "Added stuff\n"

expect pass "size 400" size "300\t100\tserver/a.lua\n"
expect fail "size 401" size "300\t101\tserver/a.lua\n"
expect pass "size tests and docs" size "900\t0\ttests/a.lua\n900\t0\tREADME.md\n900\t0\tdocs/x\n"
expect pass "size binary" size "-\t-\ta.png\n"

files() { printf '%b' "$1" >"$tmp/files"; "$here/check-files.sh" <"$tmp/files"; }
expect pass "files" files "server/main.lua\n.env.example\n"
expect fail "files env" files "server/main.lua\nserver/.env\n"
expect fail "files backup" files "backups/players.sql\n"
expect fail "files dump" files "old/players.sql.gz\n"

body=$'Closes #7\n\n## Summary\nText\n## Done when\n- [x] a: b\n## Not tested\nNothing\n## Human test\nNot needed\n## Review notes\nNone\n'
expect pass "pr" pr main feat/7-x "feat: add x" "$body"
expect pass "pr crlf" pr main feat/7-x "feat: add x" "${body//$'\n'/$'\r\n'}"
expect fail "pr base" pr dev feat/7-x "feat: add x" "$body"
expect fail "pr other issue" pr main feat/77-x "feat: add x" "$body"
expect fail "pr bad title" pr main feat/7-x "Add x" "$body"
expect fail "pr empty" pr main feat/7-x "feat: add x" ""
release="release-please--branches--main"
expect pass "pr release" pr main "$release" "chore(main): release 1.0.0" "release notes" DadiMarket/dadi-wardlock
expect fail "pr release from a fork" pr main "$release" "chore(main): release 1.0.0" "release notes" someone/dadi-wardlock
expect fail "pr release bad title" pr main "$release" "Release 1.0.0" "release notes" DadiMarket/dadi-wardlock
expect fail "pr release other base" pr dev "$release" "chore(main): release 1.0.0" "release notes" DadiMarket/dadi-wardlock
expect fail "pr breaking without its section" pr main feat/7-x "feat!: rename x" "$body"
expect pass "pr breaking" pr main feat/7-x "feat(api)!: rename x" "$body"$'## Breaking change\nCall y\n'
expect fail "pr untouched template" pr main docs/7-x "docs: x" "$(sed 's/^Closes #$/Closes #7/' "$here/../../.github/pull_request_template.md")"

task=$'### Goal\n\nA\n\n### Scope\n\nB\n\n### Done when\n\n- [ ] C\n\n### How to verify\n\nD\n'
expect pass "issue task" issue "Catalog snapshot" $'task\nneeds-info' "$task"
expect fail "issue no label" issue "Catalog snapshot" "" "$task"
expect fail "issue two labels" issue "Catalog snapshot" $'task\nbug' "$task"
expect fail "issue other template" issue "Catalog snapshot" research "$task"
expect fail "issue no checkbox" issue "Catalog snapshot" task "${task/- \[ \] /}"
expect fail "issue empty section" issue "Catalog snapshot" task "${task/$'\nB\n'/}"
expect fail "issue prefix" issue "feat: catalog snapshot" task "$task"

triage() { ISSUE_LABELS="$(printf '%b' "$1")" ACTION="$2" MAINTAINER="$3" "$here/triage.sh"; }
same() { [[ "$(triage "$1" "$2" "$3")" == "$4" ]]; }
expect pass "triage maintainer opens" same "task" opened true "+accepted"
expect pass "triage community opens" same "bug" opened false "+needs-triage"
expect pass "triage accepted later" same "bug\nneeds-triage\naccepted" labeled false "-needs-triage"
expect pass "triage rejected" same "bug\nneeds-triage\ncannot-reproduce" labeled false "-needs-triage"
expect pass "triage opened already accepted" same "task\naccepted" opened false ""
expect pass "triage edited" same "bug\nneeds-triage" edited false ""
expect pass "triage label removed" same "bug" unlabeled false ""
expect fail "triage accepted and rejected" triage "bug\naccepted\nduplicate" labeled true
research=$'### Question\n\nA\n\n### Points to answer\n\nB\n\n### Done when\n\n- [ ] C\n\n### How to verify\n\nD\n'
expect pass "research open" issue "Choose x" $'research\nneeds-decision' "$research"
expect fail "research without decision" issue "Choose x" research "$research"
expect pass "research decided" issue "Choose x" research "${research/$'\nB\n'/$'\n**Decision:** B\n'}"

state='{"pullRequest":{"reviewDecision":null,"reviewThreads":{"nodes":[{"isResolved":true,"path":"a"}]}},
  "issue":{"number":7,"state":"OPEN","labels":{"nodes":[{"name":"task"},{"name":"accepted"}]},"blockedBy":{"nodes":[{"number":3,"state":"CLOSED"}]}}}'
discussion() { jq "$1" <<<"$state" >"$tmp/state"; "$here/check-discussion.sh" <"$tmp/state"; }
expect pass "discussion nothing pending" discussion .
expect pass "discussion approved" discussion '.pullRequest.reviewDecision = "APPROVED"'
expect fail "discussion changes requested" discussion '.pullRequest.reviewDecision = "CHANGES_REQUESTED"'
expect fail "discussion open thread" discussion '.pullRequest.reviewThreads.nodes[0].isResolved = false'
expect fail "discussion not accepted" discussion '.issue.labels.nodes |= map(select(.name != "accepted"))'
expect fail "discussion rejected" discussion '.issue.labels.nodes = [{"name": "task"}, {"name": "wontfix"}]'
expect fail "discussion accepted and rejected" discussion '.issue.labels.nodes += [{"name": "wontfix"}]'
expect fail "discussion needs-decision" discussion '.issue.labels.nodes += [{"name": "needs-decision"}]'
expect fail "discussion closed issue" discussion '.issue.state = "CLOSED"'
expect fail "discussion blocked issue" discussion '.issue.blockedBy.nodes[0].state = "OPEN"'
expect fail "discussion no issue" discussion '.issue = null'
expect pass "discussion release" discussion '.issue = null | .release = true'
expect fail "discussion release changes requested" discussion '.issue = null | .release = true | .pullRequest.reviewDecision = "CHANGES_REQUESTED"'
expect fail "discussion release open thread" discussion '.issue = null | .release = true | .pullRequest.reviewThreads.nodes[0].isResolved = false'

expect fail "discussion no data" "$here/check-discussion.sh" </dev/null
expect fail "discussion no pull request" discussion '.pullRequest = null'

# An approval, in a temporary repository.
repo="$tmp/approval"
git init -q -b main "$repo"
save() {
  printf '%s\n' "$2" >"$repo/$1"
  git -C "$repo" add "$1"
  git -C "$repo" -c user.name=test -c user.email=test@localhost -c core.hooksPath=/dev/null commit -qm "$1"
}
approval() { (cd "$repo" && "$here/check-approval.sh" main "$approved" HEAD); }
save base 1
git -C "$repo" switch -qc work
save work 1
approved="$(git -C "$repo" rev-parse HEAD)"
expect pass "approval same commit" approval
git -C "$repo" switch -q main
save other 1
git -C "$repo" switch -q work
git -C "$repo" -c user.name=test -c user.email=test@localhost -c core.hooksPath=/dev/null merge -q --no-edit main
expect pass "approval only brings main" approval
save work 2
expect fail "approval changed later" approval
approved=0000000000000000000000000000000000000000
expect fail "approval unknown commit" approval

# What others use and the version, in a small resource written like this one.
real="$(git -C "$here" rev-parse --show-toplevel)"
in_real() { (cd "$real" && "$here/public-api.sh" HEAD); }
expect pass "public api of this repository" in_real
repo="$tmp/api"
mkdir -p "$repo"/{client,server}
echo 'exports("convertPreset", convertPreset)' >"$repo/client/presets.lua"
printf '%s\n' 'export("canSave", canSave)' 'local COMMAND = "wardlock"' >"$repo/server/main.lua"
printf '%s\n' 'local LINES = 10' '  add("status", "Help", {}, run)' '  add("dryrun", "Help", {}, run)' >"$repo/server/commands.lua"
printf '%s\n' 'local LISTS = [[' "CREATE TABLE IF NOT EXISTS \`wardlock_lists\` (" "  \`number\` INT UNSIGNED NOT NULL," \
  "  \`build\` INT UNSIGNED NOT NULL" ') ENGINE=InnoDB]]' >"$repo/server/registry.lua"
printf '%s\n' '-- Debug: text' 'Config = {' '  Debug = false,' '  Name = "a",' '}' >"$repo/config.lua"
printf '%s\n' "version '0.1.0' -- x-release-please-version" "provide 'dadi-wardlock' -- text" "dependency 'oxmysql'" >"$repo/fxmanifest.lua"
echo '{".": "0.1.0"}' >"$repo/.release-please-manifest.json"
git init -q -b main "$repo"
commit() {
  git -C "$repo" add -A
  git -C "$repo" -c user.name=test -c user.email=test@localhost -c core.hooksPath=/dev/null commit -qm x
}
commit
start="$(git -C "$repo" rev-parse HEAD)"
change() { # change <file> <sed expression>: from the first commit
  git -C "$repo" reset -q --hard "$start"
  sed -i -E "$2" "$repo/$1"
  if git -C "$repo" diff --quiet; then echo "FAIL: the change '$2' did nothing in $1"; failures=$((failures + 1)); fi
  commit
}
breaking() { (cd "$repo" && printf '%b' "${2-}" | PR_TITLE="$1" "$here/check-breaking.sh" "$start" HEAD); }
warns() { breaking "$@" 2>&1 | grep -q '^::warning::'; }
while IFS='|' read -r name file expression; do
  change "$file" "$expression"
  expect fail "breaking $name" breaking "fix: x"
  expect pass "breaking $name with !" breaking "fix!: x"
done <<'CASES'
export renamed|server/main.lua|s/^export\("canSave"/export("maySave"/
export of the client removed|client/presets.lua|/^exports\("convertPreset"/d
command removed|server/commands.lua|s/add\("dryrun"/add("preview"/
main command renamed|server/main.lua|s/^local COMMAND = .*/local COMMAND = "wl"/
option removed|config.lua|/^  Debug = /d
default value changed|config.lua|s/Debug = false/Debug = true/
new dependency|fxmanifest.lua|s/^dependency .*/dependencies { 'oxmysql', 'ox_lib' }/
other dependency|fxmanifest.lua|s/^dependency .*/dependency 'ox_lib'/
provide removed|fxmanifest.lua|s/^provide .*/provide 'other'/
table renamed|server/registry.lua|s/EXISTS `wardlock_lists`/EXISTS `wardlock_list`/
column removed|server/registry.lua|/^  `build` INT/d
CASES
change server/commands.lua 's/^local LINES = 10/local LINES = 20/'
expect pass "breaking nothing changed" breaking "fix: x"
expect fail "breaking nothing to warn" warns "fix: x"
expect pass "breaking commit text warns" warns "fix: x" "fix: x\n\nBREAKING CHANGE: y\n"
expect fail "breaking commit text with !" warns "fix!: x" "fix: x\n\nBREAKING CHANGE: y\n"
git -C "$repo" reset -q --hard "$start"
two="$(sed "s/^dependency .*/dependencies { 'oxmysql', 'ox_lib' }/" "$repo/fxmanifest.lua")"
echo "$two" >"$repo/fxmanifest.lua"
commit
one="$start" start="$(git -C "$repo" rev-parse HEAD)"
change fxmanifest.lua "s/^dependencies .*/dependency 'oxmysql'/"
expect pass "breaking dependency removed" breaking "fix: x"
start="$one"
change config.lua 's/^  Debug = .*/&\n  Speed = 1,/'
expect pass "breaking new option" breaking "fix: x"
expect pass "breaking new option warns" warns "fix: x"
expect fail "breaking new option in a feat" warns "feat: x"
change server/commands.lua 's/ add\("/ register("/'
expect fail "breaking commands not found" breaking "feat!: x"

version() { # version <title> <branch> <repository>
  (cd "$repo" && PR_TITLE="$1" PR_HEAD="$2" PR_HEAD_REPO="$3" GITHUB_REPOSITORY=DadiMarket/dadi-wardlock "$here/check-version.sh" "$start" HEAD)
}
raise() { # raise <fxmanifest.lua> <.release-please-manifest.json>
  change fxmanifest.lua "s/^version '[^']*'/version '$1'/"
  echo "{\".\": \"$2\"}" >"$repo/.release-please-manifest.json"
  commit
}
ours=DadiMarket/dadi-wardlock
change config.lua 's/^  Debug = .*/&\n  Speed = 1,/'
expect pass "version not changed" version "fix: x" fix/7-x "$ours"
raise 99.0.0 99.0.0
expect pass "version release" version "chore(main): release 99.0.0" "$release" "$ours"
expect fail "version in another pull request" version "fix: x" fix/7-x "$ours"
expect fail "version release from a fork" version "chore(main): release 99.0.0" "$release" someone/dadi-wardlock
expect fail "version other title" version "chore(main): release 99.0.1" "$release" "$ours"
raise 99.0.0 98.0.0
expect fail "version other manifest" version "chore(main): release 99.0.0" "$release" "$ours"
raise 0.0.1 0.0.1
expect fail "version lower" version "chore(main): release 0.0.1" "$release" "$ours"

((failures == 0)) || { echo "$failures test(s) failed"; exit 1; }
echo "conventions: all tests passed"
