#!/usr/bin/env sh
# serve.sh — lifecycle wrapper for the codex-ticketing MCP server.
#
# Manages the shared ticketing server through a pid file written next to
# wherever the ticket DB resolves to. Agents use this to find, start, and
# restart the server instead of spawning duplicates.
#
# Usage:
#   serve.sh [status]        show running state, pid, port, DB path (default)
#   serve.sh start           start the server (no-op if already running)
#   serve.sh stop            stop the server and remove the pid file
#   serve.sh restart         stop, then start
#   --repo-local             resolve the DB/pid under <git repo root>/.ticketing/
#
# DB / pid-file resolution (same order as app/main.lua):
#   1. TICKETS_DB env        pid file goes beside the given DB path
#   2. --repo-local          <git repo root>/.ticketing/server.pid
#   3. default               ~/.codex/ticketing/server.pid
set -eu

# Resolve symlinks without readlink -f so the installed ~/.local/bin command
# finds run.sh in the versioned release rather than beside the symlink.
resolve_script_dir() {
	script_path=$0
	links=0
	while [ -L "$script_path" ]; do
		links=$((links + 1))
		if [ "$links" -gt 40 ]; then
			printf 'serve.sh: symlink loop while resolving %s\n' "$0" >&2
			return 1
		fi
		link_dir=$(CDPATH='' cd -P -- "$(dirname -- "$script_path")" && pwd)
		link_target=$(readlink -- "$script_path")
		case $link_target in
			/*) script_path=$link_target ;;
			*) script_path=$link_dir/$link_target ;;
		esac
	done
	CDPATH='' cd -P -- "$(dirname -- "$script_path")" && pwd
}

script_dir=$(resolve_script_dir)
run_sh=$script_dir/../../run.sh
if [ ! -f "$run_sh" ]; then
	printf 'serve.sh: runtime not found at %s\n' "$run_sh" >&2
	exit 1
fi

usage() {
	sed -n '2,19p' "$0"
}

cmd=status
repo_local=0
for a in "$@"; do
	case $a in
		start | stop | restart | status) cmd=$a ;;
		--repo-local) repo_local=1 ;;
		-h | --help) usage; exit 0 ;;
		*) printf 'serve.sh: unknown argument %s\n' "$a" >&2; exit 64 ;;
	esac
done

if [ -n "${TICKETS_DB:-}" ]; then
	db_path=$TICKETS_DB
	repo_local=0
elif [ "$repo_local" -eq 1 ]; then
	if repo_root=$(git rev-parse --show-toplevel 2>/dev/null); then
		:
	else
		repo_root=$PWD
	fi
	db_path=$repo_root/.ticketing/tickets.db
else
	db_path="${HOME:?HOME not set; set TICKETS_DB or use --repo-local}/.codex/ticketing/tickets.db"
fi

case $db_path in
	:memory:) ;;
	/*) ;;
	*) db_path=$PWD/$db_path ;;
esac
if [ "$db_path" = ":memory:" ]; then
	db_dir=$PWD
else
	db_dir=$(dirname -- "$db_path")
	if abs_dir=$(CDPATH='' cd -- "$db_dir" 2>/dev/null && pwd -P); then
		db_dir=$abs_dir
		db_path=$db_dir/$(basename -- "$db_path")
	fi
fi
pid_file=$db_dir/server.pid
log_file=$db_dir/server.log
port=${PORT:-8099}
bind_host=${HOST:-127.0.0.1}
health_host=$bind_host
case $health_host in
	0.0.0.0 | '::') health_host=127.0.0.1 ;;
esac
case $health_host in
	*:*) health_url="http://[$health_host]:$port/" ;;
	*) health_url="http://$health_host:$port/" ;;
esac

alive() {
	pid=$1
	case $pid in '' | *[!0-9]*) return 1 ;; esac
	[ "$pid" -gt 1 ] 2>/dev/null || return 1
	kill -0 "$pid" 2>/dev/null || return 1
	if state=$(ps -o stat= -p "$pid" 2>/dev/null); then
		case $state in *Z*) return 1 ;; esac
	fi
	return 0
}

running() {
	[ -f "$pid_file" ] || return 1
	pid=$(cat -- "$pid_file" 2>/dev/null || printf '')
	alive "$pid"
}

wait_for_exit() {
	wait_pid=$1
	wait_limit=$2
	wait_i=0
	while alive "$wait_pid"; do
		[ "$wait_i" -lt "$wait_limit" ] || return 1
		wait_i=$((wait_i + 1))
		sleep 1
	done
	return 0
}

terminate_pid() {
	term_pid=$1
	alive "$term_pid" || return 0
	kill "$term_pid" 2>/dev/null || true
	if wait_for_exit "$term_pid" 10; then
		return 0
	fi
	kill -KILL "$term_pid" 2>/dev/null || true
	if wait_for_exit "$term_pid" 5; then
		return 0
	fi
	return 1
}

wait_ready() {
	ready_pid=$1
	ready_i=0
	while [ "$ready_i" -lt 100 ]; do
		alive "$ready_pid" || return 1
		if curl -sf --max-time 1 "$health_url" >/dev/null 2>&1; then
			return 0
		fi
		ready_i=$((ready_i + 1))
		sleep 0.1
	done
	return 1
}

do_status() {
	if running; then
		printf 'running pid=%s port=%s db=%s pid_file=%s\n' \
			"$pid" "$port" "$db_path" "$pid_file"
	elif [ -f "$pid_file" ]; then
		printf 'stale pid_file=%s (pid %s not alive) db=%s\n' \
			"$pid_file" "$(cat -- "$pid_file")" "$db_path"
		return 1
	else
		printf 'not running port=%s db=%s pid_file=%s\n' \
			"$port" "$db_path" "$pid_file"
		return 1
	fi
}

do_start() {
	if running; then
		printf 'already running pid=%s port=%s db=%s\n' \
			"$pid" "$port" "$db_path"
		return 0
	fi
	mkdir -p "$db_dir"
	rm -f -- "$pid_file"
	# Refuse to spawn a second server when something we do not own is already
	# answering on the port (e.g. a launchd-managed instance or a manual
	# start): the pid file would misreport ownership and two servers would
	# fight over the database and the port.
	if curl -sf --max-time 2 "$health_url" >/dev/null 2>&1; then
		printf 'port %s is already answered by another instance (no live pid file: %s); not starting a duplicate\n' \
			"$port" "$pid_file" >&2
		printf 'check: lsof -nP -iTCP:%s -sTCP:LISTEN ; or use the launchd agent: codex-ticketing-launchagent status\n' "$port" >&2
		return 1
	fi

	# The detached shell writes its own PID after setsid has done any forking,
	# then execs run.sh (which execs the server). Thus the pid file always names
	# the server, not a short-lived setsid/nohup launcher.
	launch_server() {
		if command -v setsid >/dev/null 2>&1; then
			# shellcheck disable=SC2016
			nohup setsid sh -c '
				pid_file=$1
				run_sh=$2
				pid_tmp=$pid_file.$$
				printf "%s\n" "$$" >"$pid_tmp" || exit 1
				mv -f -- "$pid_tmp" "$pid_file" || exit 1
				exec sh "$run_sh"
			' serve-server "$pid_file" "$run_sh" </dev/null >"$log_file" 2>&1 &
		else
			# shellcheck disable=SC2016
			nohup sh -c '
				pid_file=$1
				run_sh=$2
				pid_tmp=$pid_file.$$
				printf "%s\n" "$$" >"$pid_tmp" || exit 1
				mv -f -- "$pid_tmp" "$pid_file" || exit 1
				exec sh "$run_sh"
			' serve-server "$pid_file" "$run_sh" </dev/null >"$log_file" 2>&1 &
		fi
	}

	TICKETS_DB="$db_path" PORT="$port" HOST="$bind_host" launch_server
	pid_i=0
	while [ ! -s "$pid_file" ] && [ "$pid_i" -lt 50 ]; do
		pid_i=$((pid_i + 1))
		sleep 0.1
	done
	if [ ! -s "$pid_file" ]; then
		printf 'server did not publish a pid; log follows:\n' >&2
		cat -- "$log_file" >&2 || true
		return 1
	fi
	pid=$(cat -- "$pid_file")
	if ! alive "$pid"; then
		printf 'server exited before becoming ready; log follows:\n' >&2
		cat -- "$log_file" >&2 || true
		rm -f -- "$pid_file"
		return 1
	fi
	if wait_ready "$pid"; then
		[ "$cmd" = restart ] && printf 'restarted' || printf 'started'
		printf ' pid=%s port=%s db=%s\n' "$pid" "$port" "$db_path"
		return 0
	fi
	printf 'server failed to answer on port %s; log follows:\n' "$port" >&2
	cat -- "$log_file" >&2 || true
	if terminate_pid "$pid"; then
		rm -f -- "$pid_file"
	else
		printf 'server pid %s survived cleanup; pid file kept at %s\n' "$pid" "$pid_file" >&2
	fi
	return 1
}

do_stop() {
	if ! running; then
		rm -f -- "$pid_file"
		printf 'not running (pid file removed: %s)\n' "$pid_file"
		return 0
	fi
	stop_pid=$pid
	if ! terminate_pid "$stop_pid"; then
		printf 'server pid %s survived SIGTERM and SIGKILL; pid file kept at %s\n' \
			"$stop_pid" "$pid_file" >&2
		return 1
	fi
	rm -f -- "$pid_file"
	printf 'stopped pid=%s db=%s\n' "$stop_pid" "$db_path"
	return 0
}

case $cmd in
	start) do_start ;;
	stop) do_stop ;;
	restart) do_stop && do_start ;;
	status) do_status ;;
esac
