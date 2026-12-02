#!/usr/bin/env sh
set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
CODEGEN=${JTD_CODEGEN:-"$ROOT/.bin/jtd-codegen"}
if [ ! -x "$CODEGEN" ] && [ -x "$CODEGEN.exe" ]; then CODEGEN="$CODEGEN.exe"; fi
mkdir -p "$ROOT/app/web/generated"
if [ ! -x "$CODEGEN" ]; then
  for name in ticket ticket-comment; do
    output="$ROOT/app/web/generated/$name.mjs"
    if [ ! -s "$output" ] || ! grep -q '^export function validate(instance)' "$output"; then
      echo "Missing or malformed committed validator: $output" >&2
      exit 1
    fi
  done
  echo "jtd-codegen unavailable; verified committed validators"
else
  for name in ticket ticket-comment; do
    output="$ROOT/app/web/generated/$name.mjs"
    temporary="$output.tmp"
    "$CODEGEN" --target js "$ROOT/schemas/$name.jtd.json" > "$temporary"
    {
      printf '%s\n' '// @ts-nocheck'
      cat "$temporary"
    } > "$output"
    rm "$temporary"
  done
fi

barrel="$ROOT/app/web/validators.mjs"
temporary="$barrel.tmp"
cat > "$temporary" <<'EOF'
export { validate as validateTicket } from "./generated/ticket.mjs";
export { validate as validateTicketComments } from "./generated/ticket-comment.mjs";
EOF
mv "$temporary" "$barrel"
