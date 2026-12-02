#!/usr/bin/env sh
set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$ROOT/.tmp"
TEST_DIR=$(mktemp -d "$ROOT/.tmp/ui-migration.XXXXXX")
DB="$TEST_DIR/legacy_order.db"
LOG="$TEST_DIR/server.log"
SID="legacy_session_$$"
PORT=$(luajit "$ROOT/tooling/free_port.lua")
[ "$PORT" -ne 8198 ] || { echo "FAIL ephemeral port selector returned 8198" >&2; exit 1; }
server_pid=

python3 - "$DB" "$SID" <<'PY'
import sqlite3
import sys

db, sid = sys.argv[1:]
conn = sqlite3.connect(db)
conn.executescript("""
CREATE TABLE ticket (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  todo TEXT NOT NULL,
  md_content TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending',
  session_id TEXT NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  last_actor TEXT,
  type TEXT NOT NULL DEFAULT 'unknown'
);
CREATE TABLE ticket_comment (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  content TEXT NOT NULL,
  author_session_id TEXT NOT NULL
);
""")
conn.execute("INSERT INTO ticket(created_at,updated_at,todo,md_content,status,session_id,type) VALUES (?,?,?,?,?,?,?)",
             ('2026-01-01T00:00:00Z','2026-01-01T00:00:00Z','legacy first','', 'pending', sid, 'task'))
conn.execute("INSERT INTO ticket(created_at,updated_at,todo,md_content,status,session_id,type) VALUES (?,?,?,?,?,?,?)",
             ('2026-01-02T00:00:00Z','2026-01-02T00:00:00Z','legacy second','', 'pending', sid, 'bug'))
conn.commit()
conn.close()
PY

server_alive() {
	[ -n "$server_pid" ] || return 1
	kill -0 "$server_pid" 2>/dev/null || return 1
	if state=$(ps -o stat= -p "$server_pid" 2>/dev/null); then
		case $state in *Z*) return 1 ;; esac
	fi
	return 0
}

start_server() {
	PORT="$PORT" HOST=127.0.0.1 TICKETS_DB="$DB" "$ROOT/run.sh" >"$LOG" 2>&1 &
	server_pid=$!
	i=0
	while [ "$i" -lt 100 ]; do
		server_alive || { cat -- "$LOG" >&2; return 1; }
		if curl -sf --max-time 1 "http://127.0.0.1:$PORT/api/tickets?session_id=$SID&display_order=true" >/dev/null 2>&1; then
			return 0
		fi
		i=$((i + 1))
		sleep 0.1
	done
	cat -- "$LOG" >&2
	return 1
}

stop_server() {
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
			printf 'FAIL server pid %s survived cleanup\n' "$server_pid" >&2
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
	if ! stop_server; then
		rc=1
	fi
	rm -rf -- "$TEST_DIR"
	exit "$rc"
}
trap cleanup 0
trap 'exit 130' INT
trap 'exit 143' TERM

start_server
curl -sf --max-time 5 "http://127.0.0.1:$PORT/api/tickets?session_id=$SID&display_order=true" |
	python3 -c 'import json,sys; rows=json.load(sys.stdin); assert [r["todo"] for r in rows]==["legacy first","legacy second"]; print("legacy order migration ok")'
curl -sf --max-time 5 -X POST "http://127.0.0.1:$PORT/api/tickets/order" \
	-H 'Content-Type: application/json' \
	-d "{\"session_id\":\"$SID\",\"id\":2,\"neighbor_id\":1,\"direction\":\"up\"}" |
	python3 -c 'import json,sys; assert json.load(sys.stdin)["ok"]'
curl -sf --max-time 5 "http://127.0.0.1:$PORT/api/tickets?session_id=$SID&display_order=true" |
	python3 -c 'import json,sys; rows=json.load(sys.stdin); assert [r["todo"] for r in rows]==["legacy second","legacy first"]; print("legacy ticket reorder persisted")'
stop_server
start_server
curl -sf --max-time 5 "http://127.0.0.1:$PORT/api/tickets?session_id=$SID&display_order=true" |
	python3 -c 'import json,sys; rows=json.load(sys.stdin); assert [r["todo"] for r in rows]==["legacy second","legacy first"]; print("display order survives restart")'
stop_server
