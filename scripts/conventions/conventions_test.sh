#!/usr/bin/env bash
# Tests for the checks in this folder.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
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
pr() { PR_BASE="$1" PR_HEAD="$2" PR_TITLE="$3" PR_BODY="$4" "$here/check-pr.sh"; }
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
expect fail "pr untouched template" pr main docs/7-x "docs: x" "$(sed 's/^Closes #$/Closes #7/' "$here/../../.github/pull_request_template.md")"

task=$'### Goal\n\nA\n\n### Scope\n\nB\n\n### Done when\n\n- [ ] C\n\n### How to verify\n\nD\n'
expect pass "issue task" issue "Catalog snapshot" $'task\nneeds-info' "$task"
expect fail "issue no label" issue "Catalog snapshot" "" "$task"
expect fail "issue two labels" issue "Catalog snapshot" $'task\nbug' "$task"
expect fail "issue other template" issue "Catalog snapshot" research "$task"
expect fail "issue no checkbox" issue "Catalog snapshot" task "${task/- \[ \] /}"
expect fail "issue empty section" issue "Catalog snapshot" task "${task/$'\nB\n'/}"
expect fail "issue prefix" issue "feat: catalog snapshot" task "$task"

((failures == 0)) || { echo "$failures test(s) failed"; exit 1; }
echo "conventions: all tests passed"
