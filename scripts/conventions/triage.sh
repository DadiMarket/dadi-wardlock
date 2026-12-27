#!/usr/bin/env bash
# Says which triage labels an issue needs: one line per change, such as "+accepted" or "-needs-triage".
# Reads ISSUE_LABELS (one label per line), ACTION (the event: opened, labeled...) and MAINTAINER (true or false:
# the author can write in the repository). Fails if the issue is accepted and rejected at the same time.
set -euo pipefail

labels="${ISSUE_LABELS-}"
has() { grep -qx -- "$1" <<<"$labels"; }
rejected="$(grep -xE 'duplicate|wontfix|invalid|cannot-reproduce' <<<"$labels" | paste -sd ' ' || true)"

if has accepted && [[ -n "$rejected" ]]; then
  echo "triage: the issue has accepted and $rejected; remove one of them" >&2
  exit 1
fi
if has accepted || [[ -n "$rejected" ]]; then
  if has needs-triage; then echo "-needs-triage"; fi
elif [[ "${ACTION-}" == opened ]]; then
  if [[ "${MAINTAINER-}" == true ]]; then echo "+accepted"; else echo "+needs-triage"; fi
fi
