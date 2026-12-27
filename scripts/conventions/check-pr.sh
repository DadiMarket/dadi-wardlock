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
# The pull request of release-please has no issue and no template. A fork can use the same branch name, not the repository.
if [[ "${PR_HEAD-}" == release-please--branches--main && -n "${PR_HEAD_REPO-}" && "${PR_HEAD_REPO-}" == "${GITHUB_REPOSITORY-}" ]]; then
  exit "$status"
fi
if "$here/check-branch.sh" "${PR_HEAD-}"; then
  issue="${PR_HEAD#*/}"
  issue="${issue%%-*}"
  grep -qixE "closes #${issue}[[:space:]]*" <<<"$body" ||
    err "the body needs a line with 'Closes #${issue}', the issue in the branch name"
else
  status=1
fi
for section in "Summary" "Done when" "Not tested" "Human test" "Review notes"; do
  text="$(awk -v s="## $section" '$0 == s {on = 1; next} /^## / {on = 0} on && NF' <<<"$body")"
  [[ -n "$text" ]] || err "the section '## ${section}' is missing or empty"
done
exit "$status"
