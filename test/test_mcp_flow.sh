#!/usr/bin/env sh
# MCP flow test for codex-ticketing (Streamable HTTP) — parity with
# opencode-ticketing v2.2.5: JSON output shapes, reference envelope codes,
# corrected_call self-healing, supersede soft-delete + include_deleted.
# Usage: ./test/test_mcp_flow.sh [PORT]
set -eu
PORT=${1:-8099}
BASE="http://127.0.0.1:${PORT}/mcp"
SID_A="ses_test_0001_$$"
SID_B="ses_test_0002_$$"
export SID_A SID_B
HEADER_FILE=$(mktemp "${TMPDIR:-/tmp}/codex-ticketing-headers.XXXXXX")
trap 'rm -f -- "$HEADER_FILE"' 0
trap 'exit 130' INT
trap 'exit 143' TERM

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	exit 1
}

assert_eq() {
	[ "$1" = "$2" ] || fail "$3 (expected '$2', got '$1')"
}

assert_contains() {
	printf '%s\n' "$1" | grep -q -- "$2" || fail "$3"
}

jq_error_code() {
	printf '%s\n' "$1" | jq -r '.error.code'
}

jq_ecode() {
	printf '%s\n' "$1" | jq -r '.result.content[0].text | split(":")[0]'
}

corrected_json() {
	printf '%s\n' "$1" | jq -r '.result.content[0].text' |
		sed '1,/^Corrected call:$/d' | jq -c .
}

jget() { # $1 = json, $2 = python expr
  printf '%s\n' "$1" | python3 -c "import json,sys; d=json.load(sys.stdin); print($2)"
}

call() { # $1 = id, $2 = json rpc body (raw json)
  curl -s --max-time 10 -X POST "$BASE" \
    -H 'Content-Type: application/json' \
    -H 'Accept: application/json' \
    -H "Mcp-Session-Id: $MPID" \
    -d "$2"
}

toolcall() { # $1 = id, $2 = name, $3 = args json
  call "$1" "{\"jsonrpc\":\"2.0\",\"id\":$1,\"method\":\"tools/call\",\"params\":{\"name\":\"$2\",\"arguments\":$3}}"
}

# result text of a tool call
# shellcheck disable=SC2086
rtext() { # $1 = json rpc response
  jget "$1" "d['result']['content'][0]['text']"
}

# result parsed as JSON (for JSON-shaped results)
rjson() { # $1 = json rpc response
  jget "$1" "json.dumps(json.loads(d['result']['content'][0]['text']))"
}

# error envelope code from an isError result
ecode() { # $1 = json rpc response
  jget "$1" "d['result']['content'][0]['text'].split(':')[0]"
}

echo "== server info =="
curl -s --max-time 5 "http://127.0.0.1:${PORT}/" | python3 -m json.tool
echo "== session UI module assets =="
curl -sf --max-time 5 "http://127.0.0.1:${PORT}/ui/${SID_A}/" | grep -q "data-session-id=\"${SID_A}\"" || fail "session UI missing session id"
curl -sf --max-time 5 "http://127.0.0.1:${PORT}/ui/assets/ticket-ui.mjs" | grep -q "fetchTicketComments" || fail "ticket UI module missing comment fetcher"
curl -sf --max-time 5 "http://127.0.0.1:${PORT}/ui/assets/generated/ticket.mjs" | grep -q "function validate" || fail "generated ticket validator missing"
echo "session UI and module assets ok"

echo "== initialize =="
INIT=$(curl -sS -D "$HEADER_FILE" -X POST "$BASE" \
  -H 'Content-Type: application/json' \
  -H 'Accept: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"flowtest","version":"1.0.0"}}}')
printf '%s\n' "$INIT" | python3 -m json.tool
MPID=$(awk 'tolower($1)=="mcp-session-id:"{gsub("\r","");print $2}' "$HEADER_FILE")
[ -n "$MPID" ] || fail "initialize did not return Mcp-Session-Id"
assert_eq "$(printf '%s\n' "$INIT" | jq -c '.result.capabilities.tools')" "{}" "empty capabilities.tools must encode as an object"
echo "session=$MPID"

echo "== tools/list =="
TOOLS=$(call 2 '{"jsonrpc":"2.0","id":2,"method":"tools/list"}')
printf '%s\n' "$TOOLS" | python3 -c 'import json,sys; d=json.load(sys.stdin); print([t["name"] for t in d["result"]["tools"]])'
assert_eq "$(printf '%s\n' "$TOOLS" | jq -c '.result.tools[] | select(.name == "ticket_rules") | .inputSchema.properties')" "{}" "empty tool properties must encode as an object"

echo "== JSON-RPC validation and notifications =="
BAD_CALL=$(call 20 '{"jsonrpc":"2.0","id":20,"method":"tools/call","params":{"arguments":{}}}')
assert_eq "$(jq_error_code "$BAD_CALL")" "-32602" "tools/call without name"
BAD_ARGS=$(call 21 '{"jsonrpc":"2.0","id":21,"method":"tools/call","params":{"name":"ticket_help","arguments":[1]}}')
assert_eq "$(jq_error_code "$BAD_ARGS")" "-32602" "tools/call with non-object arguments"
BAD_ENVELOPE=$(call 22 '{"id":22,"method":"ping"}')
assert_eq "$(jq_error_code "$BAD_ENVELOPE")" "-32600" "invalid JSON-RPC envelope"
NOTICE=$(curl -sS --max-time 10 -w '\n%{http_code}' -X POST "$BASE" \
  -H 'Content-Type: application/json' \
  -H 'Accept: application/json' \
  -H "Mcp-Session-Id: $MPID" \
  -d '{"jsonrpc":"2.0","method":"tools/call","params":{"name":"ticket_help","arguments":{}}}')
nl='
'
NOTICE_CODE=${NOTICE##*"$nl"}
NOTICE_BODY=${NOTICE%"$nl"*}
assert_eq "$NOTICE_CODE" "202" "notification HTTP status"
assert_eq "$NOTICE_BODY" "" "notification must not receive a JSON-RPC response"
ROOT_HEADERS=$(curl -sS --max-time 5 -D - -o /dev/null "http://127.0.0.1:${PORT}/")
if printf '%s\n' "$ROOT_HEADERS" | grep -qi '^Access-Control-Allow-Origin: \*'; then
  fail "wildcard CORS origin is not allowed"
fi
EVIL_HEADERS=$(curl -sS --max-time 5 -D - -o /dev/null -H 'Origin: https://not-allowed.invalid' "http://127.0.0.1:${PORT}/")
if printf '%s\n' "$EVIL_HEADERS" | grep -qi '^Access-Control-Allow-Origin:'; then
  fail "unconfigured CORS origin was allowed"
fi
echo "JSON-RPC validation, notifications, and CORS defaults ok"

echo "== ticket_add (type=bug) =="
ADD=$(toolcall 3 ticket_add "{\"todo\":\"L1 flow test ticket\",\"md_content\":\"Verifying the MCP server end-to-end.\",\"session_id\":\"$SID_A\",\"type\":\"bug\"}")
printf '%s\n' "$ADD" | python3 -m json.tool
TNUM=$(rjson "$ADD" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["id"])')
echo "ticket=$TNUM"
jget "$ADD" "d['result']['content'][0]['text']" | python3 -c 'import json,sys,os; d=json.load(sys.stdin); assert d["session_id"]==os.environ["SID_A"]; assert d["ticket"]["type"]=="bug"; assert d["ticket"]["status"]=="pending"; print("add-shape ok")'

echo "== ticket_get =="
GET=$(toolcall 4 ticket_get "{\"id\":$TNUM}")
jget "$GET" "d['result']['content'][0]['text']" | TNUM="$TNUM" python3 -c 'import json,sys,os; r=json.load(sys.stdin); assert r["id"]==int(os.environ["TNUM"]); assert "comments" not in r; print("get-row-shape ok")'

echo "== ticket_list (session, type=bug) =="
LIST=$(toolcall 5 ticket_list "{\"session_id\":\"$SID_A\",\"type\":\"bug\"}")
jget "$LIST" "d['result']['content'][0]['text']" | python3 -c 'import json,sys; a=json.load(sys.stdin); assert isinstance(a,list) and len(a)>=1 and a[0]["type"]=="bug"; print("list-shape ok")'

echo "== ticket_comment =="
CMT=$(toolcall 6 ticket_comment "{\"id\":$TNUM,\"content\":\"go: MCP flow green\",\"session_id\":\"$SID_A\"}")
jget "$CMT" "d['result']['content'][0]['text']" | TNUM="$TNUM" python3 -c 'import json,sys,os; c=json.load(sys.stdin); assert c["ticket_id"]==int(os.environ["TNUM"]); assert c["author_session_id"]==os.environ["SID_A"]; print("comment-shape ok")'
echo "== lazy comments API =="
curl -sf --max-time 5 "http://127.0.0.1:${PORT}/api/tickets/${TNUM}/comments" | python3 -c 'import json,sys,os; a=json.load(sys.stdin); assert len(a)==1 and a[0]["content"]=="go: MCP flow green" and a[0]["author_session_id"]==os.environ["SID_A"]; print("comments API shape ok")'
echo "== ticket_get (comments block) =="
GET2=$(toolcall 18 ticket_get "{\"id\":$TNUM}")
jget "$GET2" "d['result']['content'][0]['text']" | python3 -c 'import json,sys; t=sys.stdin.read(); assert "--- comments (chronological) ---" in t; assert "go: MCP flow green" in t; print("get-comments-block ok")'

echo "== filtered display ordering =="
ADD2=$(toolcall 19 ticket_add "{\"todo\":\"L1 order neighbor\",\"session_id\":\"$SID_A\",\"type\":\"task\"}")
TNUM2=$(rjson "$ADD2" | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')
UTF8_1000=$(luajit -e 'io.write(string.rep("é", 1000))' | jq -Rs .)
UTF8_1001=$(luajit -e 'io.write(string.rep("é", 1001))' | jq -Rs .)
UTF8_OK=$(toolcall 25 ticket_comment "{\"id\":$TNUM2,\"content\":$UTF8_1000,\"session_id\":\"$SID_A\"}")
assert_eq "$(printf '%s\n' "$UTF8_OK" | jq -r '.result.content[0].text | fromjson | .content | length')" "1000" "1000 UTF-8 code points must be accepted"
UTF8_LONG=$(toolcall 26 ticket_comment "{\"id\":$TNUM2,\"content\":$UTF8_1001,\"session_id\":\"$SID_A\"}")
assert_eq "$(jq_ecode "$UTF8_LONG")" "E_COMMENT_TOO_LONG" "1001 UTF-8 code points must be rejected"
echo "UTF-8 comment limit ok"
curl -sf --max-time 5 "http://127.0.0.1:${PORT}/api/tickets?session_id=${SID_A}&statuses=pending,in_progress&display_order=true" | python3 -c 'import json,sys,os; a=json.load(sys.stdin); assert [x["id"] for x in a]==['"$TNUM"','"$TNUM2"']; assert all(x["status"] in ("pending","in_progress") for x in a); print("open-status filter order ok")'
curl -sf --max-time 5 "http://127.0.0.1:${PORT}/api/tickets?all=true" | python3 -c 'import json,sys,os; a=json.load(sys.stdin); assert any(x["session_id"]==os.environ["SID_A"] for x in a); print("all-session browse ok")'
curl -sf --max-time 5 "http://127.0.0.1:${PORT}/api/tickets?session_id=${SID_A}&type=bug&display_order=true" | python3 -c 'import json,sys; a=json.load(sys.stdin); assert len(a)==1 and a[0]["type"]=="bug"; print("type filter ok")'
curl -sf --max-time 5 -X POST "http://127.0.0.1:${PORT}/api/tickets/order" -H 'Content-Type: application/json' -d "{\"session_id\":\"$SID_A\",\"id\":$TNUM2,\"neighbor_id\":$TNUM,\"direction\":\"up\",\"status\":\"pending\"}" | python3 -c 'import json,sys; assert json.load(sys.stdin)["ok"]; print("move accepted")'
curl -sf --max-time 5 "http://127.0.0.1:${PORT}/api/tickets?session_id=${SID_A}&status=pending&display_order=true" | python3 -c 'import json,sys; a=json.load(sys.stdin); assert [x["id"] for x in a]==['"$TNUM2"','"$TNUM"']; print("saved order ok")'
STALE=$(curl -s --max-time 5 -w '\n%{http_code}' -X POST "http://127.0.0.1:${PORT}/api/tickets/order" -H 'Content-Type: application/json' -d "{\"session_id\":\"$SID_A\",\"id\":$TNUM2,\"neighbor_id\":$TNUM,\"direction\":\"up\",\"status\":\"pending\"}")
nl='
'
STALE_BODY="${STALE%"$nl"*}"
STALE_CODE="${STALE##*"$nl"}"
assert_eq "$STALE_CODE" "409" "stale move HTTP status"
printf '%s\n' "$STALE_BODY" | python3 -c 'import json,sys; assert json.load(sys.stdin)["error"]["code"]=="E_ORDER_STALE"; print("stale neighbor rejected")'
curl -sf --max-time 5 -X POST "http://127.0.0.1:${PORT}/api/tickets/order" -H 'Content-Type: application/json' -d "{\"session_id\":\"$SID_A\",\"id\":$TNUM2,\"neighbor_id\":$TNUM,\"direction\":\"down\",\"status\":\"pending\"}" | python3 -c 'import json,sys; assert json.load(sys.stdin)["ok"]; print("move down accepted")'
curl -sf --max-time 5 "http://127.0.0.1:${PORT}/api/tickets?session_id=${SID_A}&status=pending&display_order=true" | python3 -c 'import json,sys; a=json.load(sys.stdin); assert [x["id"] for x in a]==['"$TNUM"','"$TNUM2"']; print("down move order ok")'

echo "== ticket_status (owner) =="
ST=$(toolcall 7 ticket_status "{\"id\":$TNUM,\"session_id\":\"$SID_A\",\"status\":\"in_progress\"}")
jget "$ST" "d['result']['content'][0]['text']" | python3 -c 'import json,sys,os; r=json.load(sys.stdin); assert r["status"]=="in_progress"; assert r["last_actor"]==os.environ["SID_A"]; print("status-shape ok")'

echo "== error envelope: bad type =="
E1=$(toolcall 8 ticket_add "{\"todo\":\"bad type\",\"session_id\":\"$SID_A\",\"type\":\"banana\"}")
assert_eq "$(ecode "$E1")" "E_ADD_BAD_TYPE" "bad type code"
assert_contains "$(jget "$E1" "d['result']['content'][0]['text']")" "Corrected call" "bad-type envelope missing corrected call"
assert_eq "$(corrected_json "$E1" | jq -r '.type')" "unknown" "bad type corrected_call default"
echo "bad-type envelope ok"

echo "== error envelope: missing todo =="
E2=$(toolcall 9 ticket_add "{\"session_id\":\"$SID_A\"}")
assert_eq "$(ecode "$E2")" "E_ADD_MISSING_TODO" "missing todo code"
echo "missing-todo envelope ok"

echo "== error envelope: extra property =="
E3=$(toolcall 10 ticket_add "{\"todo\":\"x\",\"session_id\":\"$SID_A\",\"bogus\":1}")
assert_eq "$(ecode "$E3")" "E_ADD_EXTRA_PROPERTY" "extra property code"
echo "extra-prop envelope ok"

echo "== error envelope: bad id type =="
E4=$(toolcall 11 ticket_get "{\"id\":\"abc\"}")
assert_eq "$(ecode "$E4")" "E_GET_BAD_ID" "bad id code"
echo "bad-id envelope ok"

echo "== error envelope: missing session on list =="
E5=$(toolcall 12 ticket_list "{}")
assert_eq "$(ecode "$E5")" "E_LIST_MISSING_SESSION_ID" "missing list session code"
assert_eq "$(corrected_json "$E5" | jq -r 'has("all")')" "false" "list corrected_call must not broaden scope"
echo "list-session envelope ok"

echo "== error envelope: invalid type array =="
ET=$(toolcall 23 ticket_list "{\"session_id\":\"$SID_A\",\"types\":[\"bug\",\"banana\"]}")
assert_eq "$(jq_ecode "$ET")" "E_LIST_BAD_TYPES" "invalid types enum code"
assert_eq "$(corrected_json "$ET" | jq -c '.types')" "[\"bug\"]" "invalid types corrected_call"
echo "invalid-type-array envelope ok"

echo "== error envelope: invalid status default =="
ES=$(toolcall 24 ticket_status "{\"id\":$TNUM,\"session_id\":\"$SID_A\",\"status\":\"banana\"}")
assert_eq "$(jq_ecode "$ES")" "E_STATUS_BAD_STATUS" "invalid status code"
assert_eq "$(corrected_json "$ES" | jq -r '.status')" "pending" "invalid status corrected_call default"
echo "invalid-status envelope ok"

echo "== error envelope: status forbidden (wrong owner) =="
E6=$(toolcall 13 ticket_status "{\"id\":$TNUM,\"session_id\":\"$SID_B\",\"status\":\"completed\"}")
assert_eq "$(ecode "$E6")" "E_STATUS_REFUSED" "wrong owner code"
jget "$E6" "d['result']['content'][0]['text']" | python3 -c 'import json,sys,os; t=sys.stdin.read(); cc=json.loads(t.split("Corrected call:\n")[1]); assert cc["session_id"]==os.environ["SID_A"]; print("refused-selfheal ok")'

echo "== error envelope: comment too long =="
LONG=$(python3 -c 'print("x"*1001)')
E7=$(toolcall 14 ticket_comment "{\"id\":$TNUM,\"content\":\"$LONG\",\"session_id\":\"$SID_A\"}")
assert_eq "$(ecode "$E7")" "E_COMMENT_TOO_LONG" "comment length code"
echo "comment-long envelope ok"

echo "== supersede -> soft-delete hidden, include_deleted reveals =="
SS=$(toolcall 15 ticket_status "{\"id\":$TNUM,\"session_id\":\"$SID_A\",\"status\":\"superseded\"}")
jget "$SS" "d['result']['content'][0]['text']" | python3 -c 'import json,sys; r=json.load(sys.stdin); assert r["status"]=="superseded" and r["deleted"]==1; print("superseded deleted=1")'
HIDDEN=$(toolcall 16 ticket_list "{\"session_id\":\"$SID_A\"}")
jget "$HIDDEN" "d['result']['content'][0]['text']" | python3 -c 'import json,sys; a=json.load(sys.stdin); assert all(t["deleted"]==0 for t in a); print("hidden from default list ok")'
REVEAL=$(toolcall 17 ticket_list "{\"session_id\":\"$SID_A\",\"include_deleted\":true}")
jget "$REVEAL" "d['result']['content'][0]['text']" | python3 -c 'import json,sys; a=json.load(sys.stdin); assert any(t["deleted"]==1 and t["status"]=="superseded" for t in a); print("include_deleted reveals ok")'

echo "== superseded -> pending clears deleted =="
RESTORED=$(toolcall 27 ticket_status "{\"id\":$TNUM,\"session_id\":\"$SID_A\",\"status\":\"pending\"}")
assert_eq "$(printf '%s\n' "$RESTORED" | jq -r '.result.content[0].text | fromjson | .status')" "pending" "superseded ticket status was not restored"
assert_eq "$(printf '%s\n' "$RESTORED" | jq -r '.result.content[0].text | fromjson | .deleted')" "0" "superseded ticket deleted flag was not cleared"
VISIBLE=$(toolcall 28 ticket_list "{\"session_id\":\"$SID_A\"}")
assert_eq "$(printf '%s\n' "$VISIBLE" | jq -r --argjson id "$TNUM" '.result.content[0].text | fromjson | any(.[]; .id == $id and .deleted == 0)')" "true" "reactivated ticket is not visible"
echo "superseded ticket reactivated and visible"

echo "== ticket_adopt compare-and-swap ownership =="
ADOPT_SRC=$(toolcall 29 ticket_add "{\"todo\":\"adoption source\",\"session_id\":\"$SID_A\",\"type\":\"task\"}")
ADOPT_ID=$(printf '%s\n' "$ADOPT_SRC" | jq -r '.result.content[0].text | fromjson | .id')
ADOPT=$(toolcall 30 ticket_adopt "{\"id\":$ADOPT_ID,\"from_session_id\":\"$SID_A\",\"to_session_id\":\"$SID_B\"}")
assert_eq "$(printf '%s\n' "$ADOPT" | jq -r '.result.content[0].text | fromjson | .session_id')" "$SID_B" "ticket adoption owner"
STALE_ADOPT=$(toolcall 31 ticket_adopt "{\"id\":$ADOPT_ID,\"from_session_id\":\"$SID_A\",\"to_session_id\":\"$SID_A\"}")
assert_eq "$(jq_ecode "$STALE_ADOPT")" "E_ADOPT_REFUSED" "stale owner adoption code"
ADOPT_READ=$(toolcall 32 ticket_get "{\"id\":$ADOPT_ID}")
assert_eq "$(printf '%s\n' "$ADOPT_READ" | jq -r '.result.content[0].text | fromjson | .session_id')" "$SID_B" "failed adoption preserved current owner"
echo "atomic compare-and-swap ownership ok"

echo "ALL FLOW CHECKS DONE"
