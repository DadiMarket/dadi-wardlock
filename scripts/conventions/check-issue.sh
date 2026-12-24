#!/usr/bin/env bash
# Checks the issue in ISSUE_TITLE, ISSUE_BODY and ISSUE_LABELS (one label per line).
set -euo pipefail

status=0
err() {
  echo "issue: $*" >&2
  status=1
}
body="$(printf '%s' "${ISSUE_BODY-}" | tr -d '\r')"
kinds="$(grep -xE 'feature|bug|task|research' <<<"${ISSUE_LABELS-}" || true)"

case "$kinds" in
  feature | task) sections=("Goal" "Scope" "Done when" "How to verify") ;;
  bug) sections=("What happens" "What should happen" "Steps to reproduce" "Environment" "Done when") ;;
  research) sections=("Question" "Points to answer" "Done when" "How to verify") ;;
  *)
    sections=("Done when")
    err "it needs exactly one of these labels: feature, bug, task, research"
    ;;
esac
for section in "${sections[@]}"; do
  text="$(awk -v s="### $section" '$0 == s {on = 1; next} /^### / {on = 0} on && NF' <<<"$body")"
  [[ -n "$text" && "$text" != "_No response_" ]] || err "the section '### ${section}' is missing or empty"
done
grep -qE '^- \[[ xX]\] ' <<<"$body" || err "'Done when' needs at least one '- [ ]' point"
if [[ "$kinds" == research ]] && ! grep -qx needs-decision <<<"${ISSUE_LABELS-}" && ! grep -qF '**Decision:' <<<"$body"; then
  err "a research issue without needs-decision has to say '**Decision:** ...'"
fi
if [[ "${ISSUE_TITLE-}" =~ ^[a-z]+(\([^\)]*\))?!?:\  ]]; then
  err "the title must not have a prefix such as 'feat:'"
fi
exit "$status"
