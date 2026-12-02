#!/usr/bin/env sh
set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "$ROOT/.tmp/mcp-suite.XXXXXX")
PORT=$("$ROOT/tooling/free_port.lua")
PID=

cleanup() {
    if [ -n "$PID" ]; then
        kill "$PID" 2>/dev/null || true
        wait "$PID" 2>/dev/null || true
    fi
    rm -rf "$TMP"
}
trap cleanup EXIT INT TERM

PORT="$PORT" HOST=127.0.0.1 TICKETS_DB="$TMP/tickets.db" \
    "$ROOT/run.sh" >"$TMP/server.log" 2>&1 &
PID=$!

i=0
while [ "$i" -lt 30 ]; do
    if curl -sf --max-time 2 "http://127.0.0.1:${PORT}/" >/dev/null 2>&1; then
        break
    fi
    if ! kill -0 "$PID" 2>/dev/null; then
        cat "$TMP/server.log" >&2
        exit 1
    fi
    i=$((i + 1))
    sleep 1
done

if ! curl -sf --max-time 2 "http://127.0.0.1:${PORT}/" >/dev/null 2>&1; then
    cat "$TMP/server.log" >&2
    echo "server did not become ready on port $PORT" >&2
    exit 1
fi

"$ROOT/test/test_mcp_flow.sh" "$PORT"
