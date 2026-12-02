#!/usr/bin/env sh
# launchagent.sh — manage the per-user macOS LaunchAgent for the personal
# codex-ticketing service (org.prompt-cult.codex-ticketing).
#
# The agent keeps the shared server (default database ~/.codex/ticketing/
# tickets.db, PID/log beside it) available across agent sessions and logins.
# It launches the globally installed release (see scripts/install_global.sh)
# and must NOT be mixed with a live serve.sh-managed instance on the same
# database: this script refuses to install while the PID wrapper still owns
# the server, and refuses to take a port owned by an unrelated process.
#
# Usage:
#   launchagent.sh install      write the plist and bootstrap it (bootout first if loaded)
#   launchagent.sh upgrade      re-point the agent at the newest installed release
#   launchagent.sh status       launchd state + HTTP health + address-in-use check
#   launchagent.sh uninstall    bootout and remove the plist (database and log are kept)
#   launchagent.sh render       print the plist XML to stdout (no system changes)
# Options:
#   --port P       port to configure (default 8099)
#   --release DIR  release directory (default: newest under ~/.local/share/codex-ticketing)
#   --force        install even when the port answers for something that is not ours
set -eu

label=org.prompt-cult.codex-ticketing
cmd=install
port=${PORT:-8099}
release_override=
force=0

usage() { sed -n '2,21p' "$0"; }

while [ $# -gt 0 ]; do
	case $1 in
	install | upgrade | status | uninstall | render) cmd=$1 ;;
	--port)
		port=${2:?--port needs a value}
		shift
		;;
	--release)
		release_override=${2:?--release needs a value}
		shift
		;;
	--force) force=1 ;;
	-h | --help) usage; exit 0 ;;
	*)
		printf 'launchagent.sh: unknown argument %s\n' "$1" >&2
		usage >&2
		exit 64
		;;
	esac
	shift
done

require_macos() {
	[ "$(uname -s)" = "Darwin" ] || {
		echo "launchagent.sh: macOS only (this host is $(uname -s))" >&2
		exit 1
	}
}

require_release() {
	if [ -n "$release_override" ]; then
		release_dir=$release_override
	else
		base=$HOME/.local/share/codex-ticketing
		[ -d "$base" ] || {
			echo "launchagent.sh: no global install under $base — run scripts/install_global.sh first" >&2
			exit 1
		}
		release_dir=$(find "$base" -maxdepth 1 -mindepth 1 -type d -exec basename {} \; | sort -V | tail -n 1)
		release_dir=$base/$release_dir
	fi
	[ -x "$release_dir/run.sh" ] || {
		echo "launchagent.sh: $release_dir/run.sh missing — not a valid release directory" >&2
		exit 1
	}
}

db_dir=$HOME/.codex/ticketing
pid_file=$db_dir/server.pid
plist=$HOME/Library/LaunchAgents/$label.plist
log=$db_dir/launchd.log

uid=$(id -u)
service="gui/$uid/$label"

pid_alive() {
	case ${1:-} in '' | *[!0-9]*) return 1 ;; esac
	kill -0 -- "$1" 2>/dev/null
}

loaded() {
	launchctl print "$service" >/dev/null 2>&1
}

port_ours() {
	# The port answers and the responder is an instance this repo's tooling
	# owns: either the PID wrapper's server or our own launchd job.
	if [ -f "$pid_file" ] && pid_alive "$(cat -- "$pid_file")"; then
		return 0
	fi
	loaded && curl -sf --max-time 2 "http://127.0.0.1:$port/" >/dev/null 2>&1
}

do_render() {
	require_release
	mkdir -p -- "$db_dir"
	HOME="$HOME" PORT="$port" RELEASE_DIR="$release_dir" LOG="$log" python3 - "$release_dir/run.sh" <<'PY'
import os, plistlib, sys

run_sh = sys.argv[1]
home = os.environ["HOME"]
plist = {
    "Label": "org.prompt-cult.codex-ticketing",
    "ProgramArguments": [run_sh],
    "WorkingDirectory": os.environ["RELEASE_DIR"],
    "EnvironmentVariables": {"PORT": os.environ["PORT"], "HOME": home},
    "RunAtLoad": True,
    "KeepAlive": True,
    "StandardOutPath": os.environ["LOG"],
    "StandardErrorPath": os.environ["LOG"],
}
sys.stdout.buffer.write(plistlib.dumps(plist))
PY
}

preflight() {
	# 1. Never run side by side with the PID wrapper on the same database.
	if [ -f "$pid_file" ] && pid_alive "$(cat -- "$pid_file")"; then
		echo "launchagent.sh: a serve.sh-managed server is running (pid $(cat -- "$pid_file"), $pid_file)." >&2
		echo "  Stop it first: codex-ticketing-serve stop   (the wrapper and launchd must not compete)" >&2
		exit 1
	fi
	# 2. Do not take a port owned by an unrelated process.
	if curl -sf --max-time 2 "http://127.0.0.1:$port/" >/dev/null 2>&1 && ! port_ours; then
		echo "launchagent.sh: port $port is answered by another process." >&2
		echo "  Identify it: lsof -nP -iTCP:$port -sTCP:LISTEN   (or pass --force to override)" >&2
		[ "$force" -eq 1 ] || exit 1
	fi
}

do_install() {
	require_macos
	require_release
	preflight
	# If an older agent instance is loaded (e.g. pointing at a previous
	# release), boot it out so the new plist is what launchd runs.
	if loaded; then
		echo "[launchagent] booting out existing $label"
		launchctl bootout "$service" >/dev/null 2>&1 || true
		sleep 1
	fi
	mkdir -p -- "$HOME/Library/LaunchAgents" "$db_dir"
	do_render >"$plist"
	plutil -lint -- "$plist" >/dev/null
	launchctl bootstrap "gui/$uid" "$plist"
	echo "[launchagent] installed $label -> $plist"
	do_status
}

do_status() {
	require_macos
	echo "label:     $label"
	echo "plist:     $plist (exists: $(test -f "$plist" && echo yes || echo no))"
	echo "release:   $(loaded && launchctl print "$service" 2>/dev/null | sed -n 's/.*program *= *\(.*\)/\1/p' | head -n 1 || echo 'not loaded')"
	echo "port:      $port"
	if loaded; then
		state=$(launchctl print "$service" 2>/dev/null | sed -n 's/^[[:space:]]*state = \(.*\)/\1/p' | head -n 1)
		echo "launchd:   loaded (state: ${state:-unknown})"
	else
		echo "launchd:   not loaded"
	fi
	if curl -sf --max-time 2 "http://127.0.0.1:$port/" >/dev/null 2>&1; then
		echo "health:    answering on port $port"
	else
		echo "health:    NOT answering on port $port"
		rc=1
	fi
	if [ -f "$log" ] && grep -qi 'address.*in use\|EADDRINUSE' "$log" 2>/dev/null; then
		echo "warning:   launchd.log records an address-in-use failure; check port ownership:"
		echo "           lsof -nP -iTCP:$port -sTCP:LISTEN ; tail -n 50 $log"
		rc=1
	fi
	[ "${rc:-0}" -eq 0 ] || exit 1
}

do_uninstall() {
	require_macos
	if loaded; then
		launchctl bootout "$service"
		echo "[launchagent] booted out $label"
	else
		echo "[launchagent] $label was not loaded"
	fi
	rm -f -- "$plist"
	echo "[launchagent] removed $plist (database $db_dir/tickets.db and log kept)"
}

case $cmd in
render) do_render ;;
install) do_install ;;
upgrade)
	# upgrade == install against the newest release directory; the bootout in
	# do_install restarts the service on the new code with KeepAlive semantics.
	do_install
	;;
status) do_status ;;
uninstall) require_macos; do_uninstall ;;
esac
