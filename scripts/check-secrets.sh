#!/usr/bin/env bash
# Looks for passwords, keys and tokens with gitleaks. It never prints them.
# Usage: scripts/check-secrets.sh             (every commit of the repository)
#        scripts/check-secrets.sh --staged    (what is about to be committed)
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

if ! gitleaks git --help >/dev/null 2>&1; then
  echo "check-secrets: gitleaks 8.19 or later is needed in PATH; run scripts/install-gitleaks.sh" >&2
  exit 1
fi
if gitleaks git --no-banner --redact --verbose "$@" .; then exit 0; fi
echo "check-secrets: there may be a secret in the lines above; see \"Secrets\" in CONTRIBUTING.md" >&2
exit 1
