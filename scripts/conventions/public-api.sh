#!/usr/bin/env bash
# Prints what server owners and other resources use, one per line: "Version numbers" in CONTRIBUTING.md.
# Usage: public-api.sh <commit>
set -euo pipefail

commit="${1:?usage: public-api.sh <commit>}"
show() { git show "$commit:$1" | sed 's/--.*//'; }
# The names in quotes of an entry of fxmanifest.lua, such as `dependency 'a'` or `dependencies { 'a', 'b' }`.
manifest() {
  show fxmanifest.lua | tr '\n' ' ' | grep -oE "\b($1)[[:space:](]*(\{[^}]*\}|['\"][^'\"]*['\"])" |
    grep -oE "['\"][^'\"]+['\"]" | tr -d "'\"" | sed "s|^|$2 |"
}

list="$({
  while IFS= read -r file; do
    show "$file" | { grep -oE "\bexports?\(['\"][A-Za-z0-9_]+" || true; } | sed -E "s|.*['\"]|export ${file%%/*} |"
    show "$file" | awk -F '`' '
      /CREATE TABLE/ { table = $2; print "table " table; next }
      table && /^[[:space:]]*`/ { print "column " table "." $2; next }
      /ENGINE/ { table = "" }'
  done < <(git ls-tree -r --name-only "$commit" -- client server shared | grep '\.lua$')
  name="$(show server/main.lua | sed -nE 's/^local COMMAND = "([^"]+)".*/\1/p')"
  show server/commands.lua | sed -nE "s/^[[:space:]]*add\(\"([^\"]+)\".*/command $name \1/p"
  show config.lua | sed -nE 's/^  ([A-Za-z0-9_]+) = (.*[^, ]),? *$/option \1 = \2/p'
  manifest 'dependency|dependencies' dependency
  manifest provide provide
} | LC_ALL=C sort -u)"

# If the code is written in another way, this script must not say that nothing changed.
for kind in export table column command option dependency provide; do
  grep -q "^$kind " <<<"$list" || { echo "public-api: no $kind was found in $commit; update public-api.sh" >&2; exit 1; }
done
echo "$list"
