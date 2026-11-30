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
  details.pop > summary { list-style:none; cursor:pointer; color:var(--mut); border:1px solid var(--line); border-radius:5px; padding:4px 8px; white-space:nowrap; }
  details.pop > summary::-webkit-details-marker { display:none; }
  details.pop[open] > summary { color:var(--tx); }
  .popover { position:absolute; z-index:2; right:0; top:29px; width:min(360px, calc(100vw - 28px)); padding:9px; background:var(--panel); border:1px solid var(--line); border-radius:7px; box-shadow:0 8px 24px #0008; }
  .fields { display:flex; gap:6px; flex-wrap:wrap; align-items:center; }
  input, select, textarea, button { color:var(--tx); background:#101216; border:1px solid var(--line); border-radius:4px; font:inherit; padding:5px 7px; }
  input, select { min-width:0; }
  textarea { width:100%; min-height:64px; resize:vertical; margin:6px 0; }
  button { cursor:pointer; }
  button:hover:not(:disabled), a:hover { color:white; border-color:#59667a; }
  button:disabled { opacity:.3; cursor:default; }
  .primary { border-color:#42608a; color:#b9d3ff; }
  a { color:var(--mut); text-decoration:none; font-size:11px; }
  .hint { color:var(--mut); font-size:11px; margin-top:7px; }
  .notice { min-height:17px; color:var(--mut); font-size:11px; padding:1px 2px 4px; }
  .notice.error { color:var(--red); }
  .list { border-top:1px solid var(--line); }
  .row { min-height:32px; display:grid; grid-template-columns:26px 30px 82px minmax(0,1fr) auto; align-items:center; gap:6px; border-bottom:1px solid var(--line); }
  .move { display:flex; flex-direction:column; align-items:center; gap:0; }
  .move button { border:0; background:transparent; padding:0 4px; color:var(--mut); line-height:12px; font-size:12px; }
  .seq, .id { color:var(--mut); font-size:11px; font-variant-numeric:tabular-nums; }
  .status { font-size:10px; white-space:nowrap; }
  .status.pending { color:var(--amber); } .status.in_progress { color:var(--blue); }
  .status.completed { color:var(--green); } .status.cancelled, .status.superseded { color:var(--mut); }
  .todo { min-width:0; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .rowdetails { color:var(--mut); font-size:11px; }
  .rowdetails summary { cursor:pointer; padding:4px 5px; list-style:none; }
  .rowdetails summary::-webkit-details-marker { display:none; }
  .body { grid-column:1 / -1; padding:0 12px 9px 68px; color:#b4bbc8; white-space:pre-wrap; overflow-wrap:anywhere; }
  .meta { margin-top:5px; color:var(--mut); font-size:10px; }
  .comments { margin-top:7px; border-top:1px solid var(--line); }
  .comment { padding:6px 0 2px; }
  .comment-text { margin-top:2px; color:#cbd1dc; white-space:pre-wrap; overflow-wrap:anywhere; }
  .empty { color:var(--mut); padding:16px 4px; }
  @media (max-width:600px) {
    .wrap { padding:8px 9px 20px; } .row { grid-template-columns:22px 24px 74px minmax(0,1fr) auto; gap:4px; }
    header { align-items:center; } header > div { min-width:0; flex:1; }
    .scope { display:block; margin:2px 0 0; max-width:110px; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
    .actions { flex-shrink:0; gap:4px; }
    .body { padding-left:52px; }
  }
</style>
</head>
<body>
<main class="wrap">
  <header>
    <div><h1>Tickets</h1><span class="scope" id="scope"></span></div>
    <nav class="actions">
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
          <button onclick="loadTickets()">Apply</button><button onclick="clearFilters()">Clear</button>
        </div>
      </details>
      <details class="pop">
        <summary>+ Add</summary>
        <div class="popover">
          <div class="fields"><input id="newTodo" placeholder="One-line todo" style="flex:1"><select id="newType"><option>task</option><option>bug</option><option>feature</option><option>chore</option><option>milestone</option><option>unknown</option></select></div>
          <textarea id="newBody" placeholder="Details (optional)"></textarea>
          <div class="fields"><input id="newSession" placeholder="Session ID" style="flex:1"><button class="primary" onclick="createTicket()">Create</button></div>
          <div class="hint" id="newSessionHint"></div>
        </div>
      </details>
    </nav>
  </header>
  <div id="notice" class="notice" aria-live="polite"></div>
  <section class="list" id="list" aria-label="Tickets"></section>
  <div id="empty" class="empty" hidden>No tickets in this view.</div>
</main>
<script>
const SESSION_ID = __SESSION_ID_JSON__;
let currentRows = [];
const api = (path, options) => fetch(path, options).then(async r => {
  const body = await r.json();
  if (!r.ok) throw new Error(body.error?.message || `${r.status} ${r.statusText}`);
  return body;
});
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function setNotice(message, error=false){ const el=document.getElementById('notice'); el.textContent=message||''; el.classList.toggle('error',error); }
function currentSession(){ return SESSION_ID || document.getElementById('filterSession').value.trim(); }
function hasFilter(){ return !!document.getElementById('filterStatus').value || !!document.getElementById('filterType').value; }
function setup(){
  document.getElementById('scope').textContent = SESSION_ID ? `session ${SESSION_ID.slice(0,8)}` : 'all sessions';
  document.getElementById('scope').title = SESSION_ID || '';
  document.getElementById('allLink').hidden = !SESSION_ID;
  document.getElementById('filterSession').hidden = !!SESSION_ID;
  document.getElementById('newSession').hidden = !!SESSION_ID;
  document.getElementById('newSessionHint').textContent = SESSION_ID ? `New ticket will belong to this session.` : 'Choose a session ID to create a ticket.';
  loadTickets();
}
function clearFilters(){ document.getElementById('filterStatus').value=''; document.getElementById('filterType').value=''; if(!SESSION_ID) document.getElementById('filterSession').value=''; loadTickets(); }
async function loadTickets(){
  const sid=currentSession(), status=document.getElementById('filterStatus').value, type=document.getElementById('filterType').value;
  const q=new URLSearchParams(); if(sid) q.set('session_id',sid); q.set('all','true');
  if(status==='open') q.set('statuses','pending,in_progress'); else if(status) q.set('status',status);
  if(type) q.set('type',type); if(sid) q.set('display_order','true');
  if(sid && SESSION_ID) q.delete('all');
  try {
    currentRows=await api('/api/tickets?'+q.toString());
    setNotice(SESSION_ID && hasFilter() ? 'Moves reorder the tickets currently matching these filters.' : '');
    render();
  } catch(e){ setNotice('Could not load tickets: '+e.message,true); }
}
function render(){
  const list=document.getElementById('list'); list.replaceChildren();
  document.getElementById('empty').hidden=currentRows.length>0;
  const canMove=!!SESSION_ID;
  currentRows.forEach((t,i)=>{
    const row=document.createElement('article'); row.className='row';
    const prev=currentRows[i-1], next=currentRows[i+1];
    const up=canMove && !!prev, down=canMove && !!next;
    row.innerHTML=`<div class="move"><button aria-label="Move up" title="Move up" ${up?'':'disabled'} onclick="moveTicket(${t.id},${prev?.id||0},'up')">▲</button><button aria-label="Move down" title="Move down" ${down?'':'disabled'} onclick="moveTicket(${t.id},${next?.id||0},'down')">▼</button></div>
      <span class="seq">${String(i+1).padStart(2,'0')}</span><span class="status ${esc(t.status)}">${esc(t.status.replace('_',' '))}</span>
      <div class="todo" title="${esc(t.todo)}"><span class="id">#${t.id}</span> &nbsp;${esc(t.todo)}</div>
      <details class="rowdetails" ontoggle="if(this.open)loadComments(this,${t.id})"><summary>Details</summary><div class="body"><strong>${esc(t.todo)}</strong>${t.md_content?`\n\n${esc(t.md_content)}`:''}${!SESSION_ID?`<div class="meta">Session: ${esc(t.session_id)}</div>`:''}<div class="meta">${esc(t.type)} · created ${esc((t.created_at||'').slice(0,16))} · updated ${esc((t.updated_at||'').slice(0,16))}</div><div class="comments" aria-live="polite">Open Details to load comments.</div></div></details>`;
    list.appendChild(row);
  });
}
async function moveTicket(id,neighbor_id,direction){
  if(!SESSION_ID || !neighbor_id) return;
  const status=document.getElementById('filterStatus').value, type=document.getElementById('filterType').value;
  const order={session_id:SESSION_ID,id,neighbor_id,direction};
  if(status==='open') order.statuses=['pending','in_progress']; else if(status) order.status=status;
  if(type) order.type=type;
  try { await api('/api/tickets/order',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(order)}); await loadTickets(); }
  catch(e){ setNotice(e.message,true); await loadTickets(); }
}
async function loadComments(details,id){
  if(details.dataset.commentsLoaded==='true' || details.dataset.commentsLoading==='true') return;
  details.dataset.commentsLoading='true';
  const box=details.querySelector('.comments'); box.textContent='Loading comments…';
  try {
    const comments=await api(`/api/tickets/${id}/comments`);
    box.innerHTML=comments.length ? comments.map(c=>`<div class="comment"><div class="meta">${esc(c.created_at)} · ${esc(c.author_session_id)}</div><div class="comment-text">${esc(c.content)}</div></div>`).join('') : '<div class="meta">No comments.</div>';
    details.dataset.commentsLoaded='true';
  } catch(e) { box.textContent='Could not load comments: '+e.message; }
  delete details.dataset.commentsLoading;
}
async function createTicket(){
  const session_id=SESSION_ID || document.getElementById('newSession').value.trim();
  const todo=document.getElementById('newTodo').value.trim();
  if(!session_id){ setNotice('Enter a session ID first.',true); return; }
  if(!todo){ setNotice('Enter a todo.',true); return; }
  try { await api('/api/tickets',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({todo,md_content:document.getElementById('newBody').value,session_id,type:document.getElementById('newType').value})});
    document.getElementById('newTodo').value=''; document.getElementById('newBody').value=''; document.querySelectorAll('details.pop[open]').forEach(d=>d.open=false); setNotice('Ticket created.'); await loadTickets();
  } catch(e){ setNotice('Could not create ticket: '+e.message,true); }
}
setup();
</script>
</body>
</html>]]

function M.render(session_id)
  local encoded = '""'
  if session_id then encoded = require("lunet.jsonic").encode(session_id) end
  return template:gsub("__SESSION_ID_JSON__", function() return encoded end)
end

return M
