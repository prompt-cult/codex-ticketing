# Browser UI

The local browser UI is served by the same process as the MCP server. With the
plugin's configured port, open `http://127.0.0.1:8099/ui/<session_id>/` to see
one session, or `http://127.0.0.1:8099/ui/` to browse all sessions.

The session page is a compact todo list with saved up/down display ordering.
Reordering is available within the currently visible status/type-filtered
session list. New session views default to pending and in-progress tickets;
choose `All statuses` for completed/cancelled tickets. The page can create a
ticket from the collapsed `+ Add` control; in a session view, the current
session id is applied automatically. Expanding a ticket's `Details` loads its
append-only comments with their author session ids and timestamps.

Ticket rows and drill-down comments are validated against RFC 8927 JTD
schemas before display, with generated validators in `app/web/generated/`.
