#!/usr/bin/env bash
# Installs the version of qbx-lint that this project uses, after verifying its checksum.
# To update it, change the version and the checksums (SHA256SUMS in the release).
# Usage: scripts/install-qbx-lint.sh [folder]      (default: ~/.local/bin)
#        scripts/install-qbx-lint.sh --version     (only prints the version)
set -euo pipefail

version=2.1.0
if [[ "${1:-}" == --version ]]; then
  echo "$version"
  exit 0
fi
folder="${1:-$HOME/.local/bin}"

case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) target=x86_64-unknown-linux-musl sum=a007e2e33ff00250e368e317b557a78354875cdc4648b604ec5b15abf6c0b7a4 ;;
  Linux-aarch64) target=aarch64-unknown-linux-musl sum=f9100889518dd21da68e505030b77545f1613e908c9c26baee5ee9b02ae124a6 ;;
  Darwin-x86_64) target=x86_64-apple-darwin sum=dee55a9b563927bb21ff858b49a113e746eefe141504419a93d8ff8921b891e5 ;;
  Darwin-arm64) target=aarch64-apple-darwin sum=c33282b6873ad1cedef24c9aac18baa46734a6ec75ea9990a8288d8b29b55d15 ;;
  *)
    echo "install-qbx-lint: install version $version by hand and add it to PATH:" >&2
    echo "  https://github.com/Qbox-project/qbx-lua/releases/tag/v$version" >&2
    exit 1
    ;;
esac

if [[ -x "$folder/qbx-lint" && "$("$folder/qbx-lint" --version)" == "qbx-lint $version" ]]; then
  echo "qbx-lint $version is already installed"
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --retry 3 --max-time 120 -o "$tmp/qbx-lint.tar.gz" \
  "https://github.com/Qbox-project/qbx-lua/releases/download/v$version/qbx-lint-$target.tar.gz"
if command -v sha256sum >/dev/null; then
  got="$(sha256sum "$tmp/qbx-lint.tar.gz")"
else
  got="$(shasum -a 256 "$tmp/qbx-lint.tar.gz")"
fi
if [[ "${got%% *}" != "$sum" ]]; then
  echo "install-qbx-lint: the checksum is wrong, so nothing was installed" >&2
  exit 1
fi
tar -xzf "$tmp/qbx-lint.tar.gz" -C "$tmp" qbx-lint
mkdir -p "$folder"
install -m 755 "$tmp/qbx-lint" "$folder/qbx-lint"
echo "qbx-lint $version is installed in $folder"
