#!/usr/bin/env bash
# Checks the pull request in PR_BASE, PR_HEAD, PR_HEAD_REPO, PR_TITLE and PR_BODY.
set -euo pipefail

here="$(dirname "$0")"
status=0
err() {
  echo "pull request: $*" >&2
  status=1
}
body="$(printf '%s' "${PR_BODY-}" | tr -d '\r' | perl -0pe 's/<!--.*?-->//gs')"

[[ "${PR_BASE-}" == main ]] || err "the target must be main, not ${PR_BASE-}"
"$here/check-title.sh" "${PR_TITLE-}" || status=1
# The pull request of release-please has no issue and no template.
if "$here/is-release.sh"; then exit "$status"; fi
if "$here/check-branch.sh" "${PR_HEAD-}"; then
  issue="${PR_HEAD#*/}"
  issue="${issue%%-*}"
  grep -qixE "closes #${issue}[[:space:]]*" <<<"$body" ||
    err "the body needs a line with 'Closes #${issue}', the issue in the branch name"
else
  status=1
fi
sections=("Summary" "Done when" "Not tested" "Human test" "Review notes")
# What the owner of a server, or of another resource, has to do.
if [[ "${PR_TITLE-}" =~ ^[a-z]+(\([^\)]*\))?!: ]]; then sections+=("Breaking change"); fi
for section in "${sections[@]}"; do
  text="$(awk -v s="## $section" '$0 == s {on = 1; next} /^## / {on = 0} on && NF' <<<"$body")"
  [[ -n "$text" ]] || err "the section '## ${section}' is missing or empty"
done
exit "$status"
