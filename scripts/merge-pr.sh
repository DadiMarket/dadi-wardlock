#!/usr/bin/env bash
# Merges a pull request with squash, only if nothing is pending.
# GitHub does not block the merge button on this plan, so always merge with this script.
# Usage: scripts/merge-pr.sh <pull request>
set -euo pipefail

pr="${1:?usage: merge-pr.sh <pull request>}"
export GH_REPO="${GH_REPO:-DadiMarket/dadi-wardlock}"
here="$(dirname "$0")"
stop() {
  echo "merge-pr: $*" >&2
  exit 1
}

info="$(gh pr view "$pr" --json state,isDraft,mergeable,headRefOid,reviewDecision,title,files,reviews)"
get() { jq -r "$1" <<<"$info"; }
[[ "$(get .state)" == OPEN ]] || stop "#$pr is not open"
[[ "$(get .isDraft)" == false ]] || stop "#$pr is a draft"
[[ "$(get .mergeable)" == MERGEABLE ]] || stop "#$pr has conflicts with main, or GitHub is still checking it"

# The pull requests that always need the other maintainer: "Who reviews" in CONTRIBUTING.md.
sensitive="$(get '.files[].path' | grep -E '^(docs/design\.md|CONTRIBUTING\.md|AGENTS\.md|\.github/|\.githooks/|scripts/|client/|server/|shared/)' || true)"
if [[ -n "$sensitive" || "$(get .title)" =~ ^feat ]]; then
  [[ "$(get .reviewDecision)" == APPROVED ]] ||
    stop "#$pr needs the approval of the other maintainer: it is a new feature, or changes design, rules or code"
  approved="$(get '.reviews | map(select(.state == "APPROVED")) | last | .commit.oid')"
  git -C "$here" fetch -q origin main "refs/pull/$pr/head" || stop "cannot download #$pr"
  (cd "$here" && conventions/check-approval.sh origin/main "$approved" "$(get .headRefOid)") ||
    stop "the approval of #$pr is not valid"
fi

"$here/pr-state.sh" "$pr" | "$here/conventions/check-discussion.sh" || stop "#$pr has something pending"
gh pr checks "$pr" || stop "not all the checks of #$pr pass"
gh pr merge "$pr" --squash --match-head-commit "$(get .headRefOid)"
echo "#$pr is merged"
