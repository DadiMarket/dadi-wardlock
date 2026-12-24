#!/usr/bin/env bash
# Checks the Lua code with qbx-lint, which knows FiveM. Warnings also fail.
# Usage: check-fivem.sh [folder]      (default: the repository)
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
cd "${1:-$(git rev-parse --show-toplevel)}"

want="qbx-lint $("$scripts/install-qbx-lint.sh" --version)"
got="$(qbx-lint --version 2>/dev/null || true)"
if [[ "$got" != "$want" ]]; then
  # The default folder of install-qbx-lint.sh.
  if [[ "$("$HOME/.local/bin/qbx-lint" --version 2>/dev/null || true)" == "$want" ]]; then
    echo "check: $want is in $HOME/.local/bin, but the shell does not use it; put that folder first in PATH" >&2
    exit 1
  fi
  echo "check: $want is needed, found '${got:-nothing}'; run scripts/install-qbx-lint.sh" >&2
  exit 1
fi

format=compact
[[ "${GITHUB_ACTIONS:-}" != true ]] || format=github # shows each problem on its line of the pull request
qbx-lint --max-warnings 0 --format "$format" .
