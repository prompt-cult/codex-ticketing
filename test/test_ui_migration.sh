#!/usr/bin/env sh
set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
PORT=${PORT:-8198}
TEST_ID=$$
DB="$ROOT/.tmp/legacy_order_$TEST_ID.db"
SID="legacy_session_$TEST_ID"
mkdir -p "$ROOT/.tmp"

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

stop_server() {
  PORT="$PORT" TICKETS_DB="$DB" "$ROOT/skills/codex-ticketing/serve.sh" stop >/dev/null 2>&1 || true
}
trap stop_server EXIT INT TERM

PORT="$PORT" TICKETS_DB="$DB" "$ROOT/skills/codex-ticketing/serve.sh" start
curl -sf --max-time 5 "http://127.0.0.1:$PORT/api/tickets?session_id=$SID&display_order=true" |
  python3 -c 'import json,sys; rows=json.load(sys.stdin); assert [r["todo"] for r in rows]==["legacy first","legacy second"]; print("legacy order migration ok")'
curl -sf --max-time 5 -X POST "http://127.0.0.1:$PORT/api/tickets/order" \
  -H 'Content-Type: application/json' \
  -d "{\"session_id\":\"$SID\",\"id\":2,\"neighbor_id\":1,\"direction\":\"up\"}" |
  python3 -c 'import json,sys; assert json.load(sys.stdin)["ok"]'
curl -sf --max-time 5 "http://127.0.0.1:$PORT/api/tickets?session_id=$SID&display_order=true" |
  python3 -c 'import json,sys; rows=json.load(sys.stdin); assert [r["todo"] for r in rows]==["legacy second","legacy first"]; print("legacy ticket reorder persisted")'
stop_server
PORT="$PORT" TICKETS_DB="$DB" "$ROOT/skills/codex-ticketing/serve.sh" start
curl -sf --max-time 5 "http://127.0.0.1:$PORT/api/tickets?session_id=$SID&display_order=true" |
  python3 -c 'import json,sys; rows=json.load(sys.stdin); assert [r["todo"] for r in rows]==["legacy second","legacy first"]; print("display order survives restart")'
stop_server
trap - EXIT INT TERM
