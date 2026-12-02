#!/usr/bin/env sh
set -eu

CALLER_DIR=$PWD
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

# Resolve caller-relative database paths before changing to the release root.
# main.lua creates the parent directory, but doing it here lets pwd -P remove
# relative components and symlinks without changing what path the caller meant.
if [ -n "${TICKETS_DB:-}" ] && [ "$TICKETS_DB" != ":memory:" ]; then
	canonicalize_db=0
	case $TICKETS_DB in
		/*) ;;
		*)
			TICKETS_DB=$CALLER_DIR/$TICKETS_DB
			canonicalize_db=1
			;;
	esac
	if [ "$canonicalize_db" -eq 1 ]; then
		db_parent=$(dirname -- "$TICKETS_DB")
		db_name=$(basename -- "$TICKETS_DB")
		mkdir -p -- "$db_parent"
		db_parent=$(CDPATH='' cd -- "$db_parent" && pwd -P)
		TICKETS_DB=$db_parent/$db_name
	fi
	export TICKETS_DB
fi

PORT=${PORT:-8099}
HOST=${HOST:-127.0.0.1}
MCP_TRACE=${MCP_TRACE:-off}
LUNET_VERSION=${LUNET_VERSION:-v0.19.0}
export LUNET_VERSION

cd "$SCRIPT_DIR"

# DB location is resolved by app/main.lua:
#   TICKETS_DB env   -> exact path as given (wins over everything)
#   --repo-local     -> <git repo root>/.ticketing/tickets.db
#   default          -> ~/.codex/ticketing/tickets.db (shared, created at startup)
# For --repo-local the invoking caller's repo root is discovered here, before
# the cd above; with TICKETS_DB already set the env path wins and the flag is
# a no-op. main.lua also ensures the parent directory exists.
repo_local=0
for arg in "$@"; do
	if [ "$arg" = "--repo-local" ]; then
		repo_local=1
	fi
done
if [ -z "${TICKETS_DB:-}" ] && [ "$repo_local" -eq 1 ]; then
	REPO_ROOT=$(cd "$CALLER_DIR" && git rev-parse --show-toplevel 2>/dev/null || echo "$CALLER_DIR")
	export TICKETS_DB="$REPO_ROOT/.ticketing/tickets.db"
fi

export PORT HOST MCP_TRACE

echo "Starting codex-ticketing MCP server..."
echo "Port: $PORT  DB: caller-set TICKETS_DB or main.lua default  Trace: $MCP_TRACE"

LUNET_BIN=".lunet/${LUNET_VERSION}/lunet-run"
if [ ! -f "$LUNET_BIN" ] && [ -f "./lunet-run" ]; then
	# Release bundle layout: the runtime sits at the bundle root.
	LUNET_BIN="./lunet-run"
fi
if [ ! -f "$LUNET_BIN" ] && [ -f "./bin/lunet" ]; then
	LUNET_BIN="./bin/lunet"
fi

if [ ! -f "$LUNET_BIN" ]; then
	echo "Lunet binary not found at $LUNET_BIN. Running just build..."
	just build
fi

if [ -f "$LUNET_BIN" ]; then
	exec "$LUNET_BIN" app/main.lua "$@"
else
	echo "ERROR: lunet binary not found at $LUNET_BIN"
	exit 1
fi
