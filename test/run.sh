#!/usr/bin/env bash
# Runs every <plugin>/test/*_test.lua under Lua 5.1 (Rex's Lua) and shellcheck on bin/ scripts.
# Exits non-zero if anything fails.
#
#   bash test/run.sh
set -uo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root" || exit 1

lua=$(command -v luajit || command -v lua5.1 || true)
if [[ -z $lua ]]; then
	echo "!! no Lua 5.1 interpreter found (luajit or lua5.1)"
	exit 1
fi

# Modules resolve as Rex resolves them from ~/.config/rex: rex-plugins.<plugin>.<module>.
export LUA_PATH="$root/test/?.lua;$root/test/link/?.lua;$root/test/link/?/init.lua;;"
mkdir -p test/link
ln -sfn "$root" test/link/rex-plugins

failed=0
for t in */test/*_test.lua; do
	echo "== $t"
	"$lua" "$t" || failed=1
	echo
done

if shellcheck --version >/dev/null 2>&1; then
	echo "== shellcheck"
	shellcheck ./*/bin/* || failed=1
else
	echo "skip: shellcheck is not installed"
fi

rm -rf test/link
exit $failed
