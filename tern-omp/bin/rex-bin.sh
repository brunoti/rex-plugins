# Sourced by the bin/ scripts: sets REX_CLI to the Rex CLI ($REX_BIN, then rex on PATH, then the one
# inside Rex.app), or exits after saying it is missing.
# shellcheck shell=bash
REX_CLI=${REX_BIN:-}
if [ -z "$REX_CLI" ]; then
	REX_CLI=$(command -v rex 2>/dev/null || true)
fi
for app in "/Applications/Rex.app" "$HOME/Applications/Rex.app"; do
	if [ -z "$REX_CLI" ] && [ -x "$app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex" ]; then
		REX_CLI="$app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
	fi
done
if [ -z "$REX_CLI" ]; then
	echo "Rex CLI not found: set REX_BIN or put rex on PATH" >&2
	read -rsn1
	exit 1
fi
