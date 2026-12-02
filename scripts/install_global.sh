#!/usr/bin/env sh
# install_global.sh — install a user-global, versioned codex-ticketing release.
#
# Codex Ticketing is a personal tool shared by all projects and agents on one
# host. This script installs the current checkout as a versioned release under
# ~/.local/share/codex-ticketing/<version>/ (independent of any development
# checkout) and symlinks lifecycle commands into ~/.local/bin:
#
#   codex-ticketing-serve        -> installed skills/codex-ticketing/serve.sh
#   codex-ticketing-launchagent  -> installed scripts/launchagent.sh
#
# The installed release keeps the app defaults: database ~/.codex/ticketing/
# tickets.db with PID and log beside it, MCP endpoint http://127.0.0.1:8099/mcp.
# Use TICKETS_DB only when a separate database is explicitly wanted;
# --repo-local stays reserved for development and isolated testing.
#
# Usage:
#   install_global.sh [--port P]     build (if needed) and install the macOS bundle
#   install_global.sh --help
set -eu

port=${PORT:-8099}
while [ $# -gt 0 ]; do
	case $1 in
	--port)
		port=${2:?--port needs a value}
		shift 2
		;;
	-h | --help)
		sed -n '2,16p' "$0"
		exit 0
		;;
	*)
		printf 'install_global.sh: unknown argument %s\n' "$1" >&2
		exit 64
		;;
	esac
done

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"

version=$(sed -n 's/.*"version": "\([^"]*\)".*/\1/p' plugin.json)
[ -n "$version" ] || {
	echo "install_global.sh: could not read version from plugin.json" >&2
	exit 1
}

bundle=".tmp/dist/codex-ticketing-macos.tar.gz"
if [ ! -f "$bundle" ]; then
	echo "[install] no bundle found; building (scripts/build_release.sh macos)"
	./scripts/build_release.sh macos
fi

dest="$HOME/.local/share/codex-ticketing/$version"
echo "[install] installing $version -> $dest"
rm -rf -- "$dest"
mkdir -p -- "$dest"
tar -xzf "$bundle" -C "$dest"

bin_dir="$HOME/.local/bin"
mkdir -p -- "$bin_dir"
ln -sfn -- "$dest/skills/codex-ticketing/serve.sh" "$bin_dir/codex-ticketing-serve"
ln -sfn -- "$dest/scripts/launchagent.sh" "$bin_dir/codex-ticketing-launchagent"

echo "[install] installed codex-ticketing $version"
echo "  release:   $dest"
echo "  database:  $HOME/.codex/ticketing/tickets.db (shared default)"
echo "  MCP:       http://127.0.0.1:$port/mcp"
echo "  UI:        http://127.0.0.1:$port/ui/"
echo "  lifecycle: codex-ticketing-serve {status|start|restart|stop}"
echo "             codex-ticketing-launchagent {install|upgrade|status|uninstall}"
case ":$PATH:" in
*":$bin_dir:"*) ;;
*)
	echo "  NOTE: $bin_dir is not on PATH; add it to your shell profile."
	;;
esac
