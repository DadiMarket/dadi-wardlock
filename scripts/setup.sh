#!/usr/bin/env bash
# Turns on the git hooks and installs qbx-lint. Run it once after cloning.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
git config core.hooksPath .githooks
echo "git hooks are on"
scripts/install-qbx-lint.sh
