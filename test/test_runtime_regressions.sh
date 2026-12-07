#!/usr/bin/env sh
set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$ROOT/.tmp"
TEST_DIR=$(mktemp -d "$ROOT/.tmp/runtime-regressions.XXXXXX")
serve_active=0
server_pid=

free_port() {
	luajit "$ROOT/tooling/free_port.lua"
}

pid_alive() {
	check_pid=$1
	case $check_pid in '' | *[!0-9]*) return 1 ;; esac
	kill -0 "$check_pid" 2>/dev/null || return 1
	if state=$(ps -o stat= -p "$check_pid" 2>/dev/null); then
		case $state in *Z*) return 1 ;; esac
	fi
	return 0
}

server_alive() {
	[ -n "$server_pid" ] || return 1
	pid_alive "$server_pid"
}

wait_http() {
	url=$1
	i=0
	while [ "$i" -lt 100 ]; do
		server_alive || return 1
		if curl -sf --max-time 1 "$url" >/dev/null 2>&1; then
			return 0
		fi
		i=$((i + 1))
		sleep 0.1
	done
	return 1
}

stop_direct() {
	[ -n "$server_pid" ] || return 0
	if server_alive; then
		kill "$server_pid" 2>/dev/null || true
		i=0
		while server_alive && [ "$i" -lt 50 ]; do
			i=$((i + 1))
			sleep 0.1
		done
		if server_alive; then
			kill -KILL "$server_pid" 2>/dev/null || true
			i=0
			while server_alive && [ "$i" -lt 50 ]; do
				i=$((i + 1))
				sleep 0.1
			done
		fi
		if server_alive; then
			printf 'FAIL direct server pid %s survived cleanup\n' "$server_pid" >&2
			return 1
		fi
	fi
	wait "$server_pid" 2>/dev/null || true
	server_pid=
	return 0
}

cleanup() {
	rc=$?
	trap - 0 INT TERM
	if [ "$serve_active" -eq 1 ]; then
		TICKETS_DB="$SERVE_DB" PORT="$SERVE_PORT" "$SERVE_LINK" stop >/dev/null 2>&1 || rc=1
	fi
	stop_direct || rc=1
	rm -rf -- "$TEST_DIR"
	exit "$rc"
}
trap cleanup 0
trap 'exit 130' INT
trap 'exit 143' TERM

LUNET_VERSION=${LUNET_VERSION:-v0.21.6}
LUNET_BIN="$ROOT/.lunet/$LUNET_VERSION/lunet-run"
[ -x "$LUNET_BIN" ] || { printf 'FAIL Lunet runtime not found at %s\n' "$LUNET_BIN" >&2; exit 1; }
"$LUNET_BIN" "$ROOT/test/test_store_runtime.lua" "$TEST_DIR/store.db"

mkdir -p "$TEST_DIR/bin" "$TEST_DIR/serve"
SERVE_LINK="$TEST_DIR/bin/codex-ticketing-serve"
ln -s "$ROOT/skills/codex-ticketing/serve.sh" "$SERVE_LINK"
SERVE_DB="$TEST_DIR/serve/tickets.db"
SERVE_PORT=$(free_port)
[ "$SERVE_PORT" -ne 8198 ] || { echo "FAIL ephemeral port selector returned 8198" >&2; exit 1; }
if TICKETS_DB="$SERVE_DB" PORT="$SERVE_PORT" "$SERVE_LINK" status >"$TEST_DIR/serve-status.out" 2>&1; then
	echo "FAIL fresh serve status reported a running server" >&2
	exit 1
fi
grep -F "pid_file=$TEST_DIR/serve/server.pid" "$TEST_DIR/serve-status.out" >/dev/null || {
	echo "FAIL installed symlink did not resolve the release runtime" >&2
	exit 1
}
serve_active=1
CORS_ORIGINS=http://allowed.example TICKETS_DB="$SERVE_DB" PORT="$SERVE_PORT" "$SERVE_LINK" start
SERVE_PID=$(cat "$TEST_DIR/serve/server.pid")
pid_alive "$SERVE_PID" || { echo "FAIL serve pid file does not name a live server" >&2; exit 1; }
TICKETS_DB="$SERVE_DB" PORT="$SERVE_PORT" "$SERVE_LINK" status | grep -F "running pid=$SERVE_PID" >/dev/null || {
	echo "FAIL serve status lost the actual server pid" >&2
	exit 1
}
ALLOWED_HEADERS=$(curl -sS --max-time 5 -D - -o /dev/null -H 'Origin: http://allowed.example' "http://127.0.0.1:$SERVE_PORT/")
printf '%s\n' "$ALLOWED_HEADERS" | grep -qi '^Access-Control-Allow-Origin: http://allowed.example' || {
	echo "FAIL configured CORS origin was not allowed" >&2
	exit 1
}
PREFLIGHT_CODE=$(curl -sS --max-time 5 -o /dev/null -w '%{http_code}' -X OPTIONS \
	-H 'Origin: http://allowed.example' \
	-H 'Access-Control-Request-Method: POST' \
	"http://127.0.0.1:$SERVE_PORT/mcp")
[ "$PREFLIGHT_CODE" = "200" ] || { echo "FAIL allowed CORS preflight returned $PREFLIGHT_CODE" >&2; exit 1; }
"$ROOT/test/test_mcp_flow.sh" "$SERVE_PORT"
TICKETS_DB="$SERVE_DB" PORT="$SERVE_PORT" "$SERVE_LINK" stop
serve_active=0
[ ! -e "$TEST_DIR/serve/server.pid" ] || { echo "FAIL serve stop left the pid file" >&2; exit 1; }
if pid_alive "$SERVE_PID"; then
	echo "FAIL serve stop left the server process alive" >&2
	exit 1
fi

mkdir -p "$TEST_DIR/caller" "$TEST_DIR/home"
NOARGS_PORT=$(free_port)
(
	cd "$TEST_DIR/caller"
	exec env -u TICKETS_DB HOME="$TEST_DIR/home" PORT="$NOARGS_PORT" "$ROOT/run.sh"
) >"$TEST_DIR/noargs.log" 2>&1 &
server_pid=$!
wait_http "http://127.0.0.1:$NOARGS_PORT/" || { cat "$TEST_DIR/noargs.log" >&2; exit 1; }
[ -f "$TEST_DIR/home/.codex/ticketing/tickets.db" ] || {
	echo "FAIL no-argument run.sh did not use the default database" >&2
	exit 1
}
stop_direct

RELATIVE_PORT=$(free_port)
(
	cd "$TEST_DIR/caller"
	exec env TICKETS_DB=relative/tickets.db PORT="$RELATIVE_PORT" "$ROOT/run.sh"
) >"$TEST_DIR/relative.log" 2>&1 &
server_pid=$!
wait_http "http://127.0.0.1:$RELATIVE_PORT/" || { cat "$TEST_DIR/relative.log" >&2; exit 1; }
[ -f "$TEST_DIR/caller/relative/tickets.db" ] || {
	echo "FAIL relative TICKETS_DB was resolved from the release directory" >&2
	exit 1
}
[ ! -e "$ROOT/relative/tickets.db" ] || {
	echo "FAIL relative TICKETS_DB leaked into the release directory" >&2
	exit 1
}
stop_direct

echo "runtime script and protocol regressions ok"
