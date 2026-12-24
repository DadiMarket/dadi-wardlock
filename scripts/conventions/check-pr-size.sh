#!/usr/bin/env bash
# Counts changed lines, without tests, docs and issue forms.
# Usage: git diff --numstat origin/main...HEAD | check-pr-size.sh [max]
set -euo pipefail

max="${1:-400}"
total=0
while IFS=$'\t' read -r added deleted path; do
  [[ "$added" =~ ^[0-9]+$ && "$deleted" =~ ^[0-9]+$ ]] || continue # binary files
  case "$path" in
    *.md | docs/* | tests/* | *_test.* | .github/ISSUE_TEMPLATE/*) continue ;;
  esac
  total=$((total + added + deleted))
done

echo "size: ${total} changed lines (limit ${max}), without tests and docs"
if ((total > max)); then
  echo "size: too big; split the issue, or add the size-exception label and explain why" >&2
  exit 1
fi
