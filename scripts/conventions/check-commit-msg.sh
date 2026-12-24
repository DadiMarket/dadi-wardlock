#!/usr/bin/env bash
# Usage: check-commit-msg.sh <message-file>
set -euo pipefail

# Leave out the diff of `git commit -v` and the comments git adds.
msg="$(sed '/^# -\{24\} >8 -\{24\}$/,$d' "${1:?missing message file}" | grep -v '^#' || true)"
subject="$(head -n1 <<<"$msg")"

# Messages git writes itself.
case "$subject" in "Merge "* | "Revert \""* | "fixup! "* | "squash! "* | "amend! "*) exit 0 ;; esac

"$(dirname "$0")/check-title.sh" "$subject"
if [[ -n "$(sed -n 2p <<<"$msg")" ]]; then
  echo "invalid commit message: leave a blank line after the subject" >&2
  exit 1
fi
