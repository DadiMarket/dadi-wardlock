#!/usr/bin/env bash
# Installs the version of gitleaks that this project uses, after verifying its checksum.
# To update it, change the version and the checksums (gitleaks_<version>_checksums.txt in the release).
# Usage: scripts/install-gitleaks.sh [folder]      (default: ~/.local/bin)
#        scripts/install-gitleaks.sh --version     (only prints the version)
set -euo pipefail

version=8.30.1
if [[ "${1:-}" == --version ]]; then
  echo "$version"
  exit 0
fi
folder="${1:-$HOME/.local/bin}"

case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) target=linux_x64 sum=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb ;;
  Linux-aarch64) target=linux_arm64 sum=e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080 ;;
  Darwin-x86_64) target=darwin_x64 sum=dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709 ;;
  Darwin-arm64) target=darwin_arm64 sum=b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5 ;;
  *)
    echo "install-gitleaks: install version $version by hand and add it to PATH:" >&2
    echo "  https://github.com/gitleaks/gitleaks/releases/tag/v$version" >&2
    exit 1
    ;;
esac

if [[ -x "$folder/gitleaks" && "$("$folder/gitleaks" version)" == "$version" ]]; then
  echo "gitleaks $version is already installed"
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --retry 3 --max-time 120 -o "$tmp/gitleaks.tar.gz" \
  "https://github.com/gitleaks/gitleaks/releases/download/v$version/gitleaks_${version}_$target.tar.gz"
if command -v sha256sum >/dev/null; then
  got="$(sha256sum "$tmp/gitleaks.tar.gz")"
else
  got="$(shasum -a 256 "$tmp/gitleaks.tar.gz")"
fi
if [[ "${got%% *}" != "$sum" ]]; then
  echo "install-gitleaks: the checksum is wrong, so nothing was installed" >&2
  exit 1
fi
tar -xzf "$tmp/gitleaks.tar.gz" -C "$tmp" gitleaks
mkdir -p "$folder"
install -m 755 "$tmp/gitleaks" "$folder/gitleaks"
echo "gitleaks $version is installed in $folder"
