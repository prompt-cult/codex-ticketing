-- Compact local todo-list view for codex-ticketing.
-- Served at /ui (all sessions) and /ui/<session_id>/ (one session).

local M = {}

local template = [[<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Ticket list</title>
<style>
  :root { color-scheme:dark; --bg:#101216; --panel:#171a20; --line:#292e37; --tx:#e8eaf0; --mut:#8f98a9; --blue:#85b4ff; --green:#82d99a; --amber:#f0bf70; --red:#f28f91; }
  * { box-sizing:border-box; }
  body { margin:0; background:var(--bg); color:var(--tx); font:13px/1.35 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif; }
  .wrap { max-width:980px; margin:0 auto; padding:10px 14px 24px; }
  header { min-height:34px; display:flex; justify-content:space-between; align-items:center; gap:12px; margin-bottom:6px; }
  h1 { margin:0; font-size:15px; font-weight:650; }
  .scope { color:var(--mut); font-size:11px; margin-left:7px; }
  .actions { display:flex; align-items:center; gap:7px; }
  details.pop { position:relative; }
  details.pop > summary { list-style:none; cursor:pointer; color:var(--mut); border:1px solid var(--line); border-radius:5px; padding:4px 8px; min-height:28px; display:flex; align-items:center; white-space:nowrap; }
  details.pop > summary::-webkit-details-marker, .rowdetails summary::-webkit-details-marker { display:none; }
  details.pop[open] > summary { color:var(--tx); }
  .popover { position:absolute; z-index:2; right:0; top:29px; width:min(360px, calc(100vw - 28px)); padding:9px; background:var(--panel); border:1px solid var(--line); border-radius:7px; box-shadow:0 8px 24px #0008; }
  .fields { display:flex; gap:6px; flex-wrap:wrap; align-items:center; }
  input, select, textarea, button { color:var(--tx); background:#101216; border:1px solid var(--line); border-radius:4px; font:inherit; padding:5px 7px; min-height:26px; }
  input, select { min-width:0; }
  textarea { width:100%; min-height:64px; resize:vertical; margin:6px 0; }
  button { cursor:pointer; }
  button:hover:not(:disabled), a:hover { color:white; border-color:#59667a; }
  button:disabled { opacity:.3; cursor:default; }
  :focus-visible { outline:2px solid #a9caff; outline-offset:2px; }
  .skip { position:absolute; left:-10000px; top:0; background:var(--panel); padding:8px; z-index:4; }
  .skip:focus { left:8px; }
  .primary { border-color:#42608a; color:#b9d3ff; min-height:44px; }
  a { color:var(--mut); text-decoration:none; font-size:11px; }
  .hint { color:var(--mut); font-size:11px; margin-top:7px; }
  .notice { min-height:17px; color:var(--mut); font-size:11px; padding:1px 2px 4px; }
  .notice.error { color:var(--red); }
  .list { border-top:1px solid var(--line); }
  .row { min-height:32px; display:grid; grid-template-columns:26px 30px 82px minmax(0,1fr) auto; align-items:center; gap:6px; border-bottom:1px solid var(--line); }
  .move { display:flex; flex-direction:column; align-items:center; gap:0; }
  .move button { border:0; background:transparent; padding:2px 4px; color:var(--mut); line-height:12px; font-size:12px; min-width:26px; min-height:24px; }
  .seq, .id { color:var(--mut); font-size:11px; font-variant-numeric:tabular-nums; }
  .status { font-size:10px; white-space:nowrap; }
  .status.pending { color:var(--amber); } .status.in_progress { color:var(--blue); }
  .status.completed { color:var(--green); } .status.cancelled, .status.superseded { color:var(--mut); }
  .todo { min-width:0; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .rowdetails { color:var(--mut); font-size:11px; }
  .rowdetails summary { cursor:pointer; padding:6px 5px; list-style:none; min-height:26px; }
  .body { grid-column:1 / -1; padding:0 12px 9px 68px; color:#b4bbc8; white-space:pre-wrap; overflow-wrap:anywhere; }
  .meta { margin-top:5px; color:var(--mut); font-size:10px; }
  .comments { margin-top:7px; border-top:1px solid var(--line); }
  .comment { padding:6px 0 2px; }
  .comment-text { margin-top:2px; color:#cbd1dc; white-space:pre-wrap; overflow-wrap:anywhere; }
  .empty { color:var(--mut); padding:16px 4px; }
  @media (max-width:600px) {
    .wrap { padding:8px 9px 20px; } .row { grid-template-columns:26px 24px 74px minmax(0,1fr) auto; gap:4px; }
    header { align-items:center; } header > div { min-width:0; flex:1; }
    .scope { display:block; margin:2px 0 0; max-width:110px; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
    .actions { flex-shrink:0; gap:4px; } .body { padding-left:52px; }
  }
  @media (prefers-reduced-motion: reduce) { *, *::before, *::after { scroll-behavior:auto !important; } }
  @media (forced-colors: active) { :focus-visible { outline:2px solid CanvasText; } }
</style>
</head>
<body data-session-id="__SESSION_ID_ATTR__">
<a class="skip" href="#list">Skip to tickets</a>
<header class="wrap">
    <div><h1>Tickets</h1><span class="scope" id="scope"></span></div>
    <nav class="actions" aria-label="Ticket list controls">
      <a id="allLink" href="/ui/">All tickets</a>
      <details class="pop">
        <summary>Filter</summary>
        <div class="popover fields">
          <select id="filterStatus" aria-label="Status">
            <option value="open" selected>Open</option><option value="">All statuses</option><option value="pending">Pending</option><option value="in_progress">In progress</option>
            <option value="completed">Completed</option><option value="cancelled">Cancelled</option><option value="superseded">Superseded</option>
          </select>
          <select id="filterType" aria-label="Type">
            <option value="">All types</option><option>task</option><option>bug</option><option>feature</option><option>chore</option><option>milestone</option><option>unknown</option>
          </select>
          <input id="filterSession" placeholder="Session ID" aria-label="Session ID">
          <button id="applyFilters" type="button">Apply</button><button id="clearFilters" type="button">Clear</button>
        </div>
      </details>
      <details class="pop">
        <summary>+ Add</summary>
        <div class="popover">
          <div class="fields"><input id="newTodo" placeholder="One-line todo" aria-label="One-line todo" style="flex:1"><select id="newType" aria-label="Ticket type"><option>task</option><option>bug</option><option>feature</option><option>chore</option><option>milestone</option><option>unknown</option></select></div>
          <textarea id="newBody" placeholder="Details (optional)" aria-label="Details"></textarea>
          <div class="fields"><input id="newSession" placeholder="Session ID" aria-label="Session ID" style="flex:1"><button class="primary" id="createTicket" type="button">Create</button></div>
          <div class="hint" id="newSessionHint"></div>
        </div>
      </details>
    </nav>
</header>
<main class="wrap">
  <div id="notice" class="notice" role="status" aria-live="polite"></div>
  <section class="list" id="list" aria-label="Tickets"></section>
  <div id="empty" class="empty" hidden>No tickets in this view.</div>
</main>
<script type="module" src="/ui/assets/ticket-ui.mjs"></script>
</body>
</html>]]

function M.render(session_id)
  local escaped = tostring(session_id or "")
  escaped = escaped:gsub("&", "&amp;"):gsub('"', "&quot;"):gsub("<", "&lt;"):gsub(">", "&gt;")
  return template:gsub("__SESSION_ID_ATTR__", function() return escaped end)
end

return M
