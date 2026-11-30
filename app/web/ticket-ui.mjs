import { fetchTicketComments, parseTickets } from "./ticket-api.mjs";

const SESSION_ID = document.body.dataset.sessionId ?? "";
/** @type {ReadonlyArray<Readonly<import("./ticket-api.mjs").Ticket>>} */
let currentRows = [];

/** @param {string} path @param {RequestInit} [options] */
async function api(path, options) {
  const response = await fetch(path, options);
  const body = await response.json();
  if (!response.ok) throw new Error(body.error?.message || `${response.status} ${response.statusText}`);
  return body;
}

/** @param {string} message @param {boolean} [error] */
function setNotice(message, error = false) {
  const el = document.getElementById("notice");
  if (!el) return;
  el.textContent = message;
  el.classList.toggle("error", error);
}

function currentSession() {
  return SESSION_ID || /** @type {HTMLInputElement} */ (document.getElementById("filterSession")).value.trim();
}

function hasFilter() {
  return !!/** @type {HTMLSelectElement} */ (document.getElementById("filterStatus")).value ||
    !!/** @type {HTMLSelectElement} */ (document.getElementById("filterType")).value;
}

function setup() {
  const scope = document.getElementById("scope");
  if (scope) {
    scope.textContent = SESSION_ID ? `session ${SESSION_ID.slice(0, 8)}` : "all sessions";
    scope.title = SESSION_ID;
  }
  const allLink = document.getElementById("allLink");
  if (allLink) allLink.hidden = !SESSION_ID;
  /** @type {HTMLInputElement} */ (document.getElementById("filterSession")).hidden = !!SESSION_ID;
  /** @type {HTMLInputElement} */ (document.getElementById("newSession")).hidden = !!SESSION_ID;
  const hint = document.getElementById("newSessionHint");
  if (hint) hint.textContent = SESSION_ID ? "New ticket will belong to this session." : "Choose a session ID to create a ticket.";
  document.getElementById("applyFilters")?.addEventListener("click", () => void loadTickets());
  document.getElementById("clearFilters")?.addEventListener("click", clearFilters);
  document.getElementById("createTicket")?.addEventListener("click", () => void createTicket());
  document.getElementById("filterStatus")?.addEventListener("change", () => void loadTickets());
  document.getElementById("filterType")?.addEventListener("change", () => void loadTickets());
  document.addEventListener("keydown", (event) => {
    if (event.key !== "Escape") return;
    const open = [...document.querySelectorAll("details.pop[open]")].at(-1);
    if (!open) return;
    /** @type {HTMLElement|null} */ (open.querySelector("summary"))?.focus();
    /** @type {HTMLDetailsElement} */ (open).open = false;
    event.preventDefault();
  });
  void loadTickets();
}

function clearFilters() {
  /** @type {HTMLSelectElement} */ (document.getElementById("filterStatus")).value = "";
  /** @type {HTMLSelectElement} */ (document.getElementById("filterType")).value = "";
  if (!SESSION_ID) /** @type {HTMLInputElement} */ (document.getElementById("filterSession")).value = "";
  void loadTickets();
}

async function loadTickets() {
  const sid = currentSession();
  const status = /** @type {HTMLSelectElement} */ (document.getElementById("filterStatus")).value;
  const type = /** @type {HTMLSelectElement} */ (document.getElementById("filterType")).value;
  const query = new URLSearchParams();
  if (sid) query.set("session_id", sid);
  query.set("all", "true");
  if (status === "open") query.set("statuses", "pending,in_progress");
  else if (status) query.set("status", status);
  if (type) query.set("type", type);
  if (sid) query.set("display_order", "true");
  if (sid && SESSION_ID) query.delete("all");
  try {
    currentRows = parseTickets(await api(`/api/tickets?${query.toString()}`));
    setNotice(SESSION_ID && hasFilter() ? "Moves reorder the tickets currently matching these filters." : "");
    render();
  } catch (error) {
    setNotice(`Could not load tickets: ${error instanceof Error ? error.message : String(error)}`, true);
  }
}

/**
 * @template {keyof HTMLElementTagNameMap} K
 * @param {K} tag
 * @param {string} [className]
 * @param {string} [text]
 * @returns {HTMLElementTagNameMap[K]}
 */
function element(tag, className = "", text = "") {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text) node.textContent = text;
  return node;
}

/** @param {Readonly<import("./ticket-api.mjs").Ticket>} ticket @param {number} index */
function renderTicket(ticket, index) {
  const row = element("article", "row");
  const move = element("div", "move");
  const previous = currentRows[index - 1];
  const next = currentRows[index + 1];
  const controls = [
    { direction: "up", neighbor: previous, glyph: "▲" },
    { direction: "down", neighbor: next, glyph: "▼" },
  ];
  for (const control of controls) {
    const button = element("button", "", control.glyph);
    button.type = "button";
    button.disabled = !SESSION_ID || !control.neighbor;
    button.setAttribute("aria-label", `Move ${control.direction}: ${ticket.todo}`);
    button.title = `Move ${control.direction}`;
    button.dataset.ticketId = String(ticket.id);
    button.dataset.direction = control.direction;
    button.addEventListener("click", () => {
      if (control.neighbor) void moveTicket(ticket.id, control.neighbor.id, control.direction);
    });
    move.append(button);
  }
  row.append(move, element("span", "seq", String(index + 1).padStart(2, "0")));
  const status = element("span", `status ${ticket.status}`, ticket.status.replace("_", " "));
  row.append(status);
  const todo = element("div", "todo");
  todo.title = ticket.todo;
  todo.append(element("span", "id", `#${ticket.id}`), document.createTextNode(`  ${ticket.todo}`));
  row.append(todo);

  const details = element("details", "rowdetails");
  const summary = element("summary", "", "Details");
  const body = element("div", "body");
  body.append(element("strong", "", ticket.todo));
  if (ticket.md_content) body.append(document.createTextNode(`\n\n${ticket.md_content}`));
  if (!SESSION_ID) body.append(element("div", "meta", `Session: ${ticket.session_id}`));
  body.append(element("div", "meta", `${ticket.type} · created ${ticket.created_at.slice(0, 16)} · updated ${ticket.updated_at.slice(0, 16)}`));
  const comments = element("div", "comments", "Open Details to load comments.");
  comments.setAttribute("role", "status");
  comments.setAttribute("aria-live", "polite");
  details.addEventListener("toggle", () => {
    if (details.open) void loadComments(details, ticket.id, comments);
  });
  details.append(summary, body);
  body.append(comments);
  row.append(details);
  return row;
}

function render() {
  const list = document.getElementById("list");
  const empty = document.getElementById("empty");
  if (!list || !empty) return;
  const active = document.activeElement instanceof HTMLButtonElement ? document.activeElement : null;
  const restore = active?.dataset.ticketId && active.dataset.direction
    ? { id: active.dataset.ticketId, direction: active.dataset.direction } : null;
  list.replaceChildren(...currentRows.map(renderTicket));
  empty.hidden = currentRows.length > 0;
  if (restore) {
    let target = /** @type {HTMLButtonElement|null} */ (list.querySelector(
      `[data-ticket-id="${restore.id}"][data-direction="${restore.direction}"]`,
    ));
    if (target?.disabled) {
      const opposite = restore.direction === "up" ? "down" : "up";
      target = /** @type {HTMLButtonElement|null} */ (list.querySelector(
        `[data-ticket-id="${restore.id}"][data-direction="${opposite}"]`,
      ));
    }
    target?.focus();
  }
}

/** @param {number} id @param {number} neighborId @param {string} direction */
async function moveTicket(id, neighborId, direction) {
  if (!SESSION_ID || !neighborId) return;
  const status = /** @type {HTMLSelectElement} */ (document.getElementById("filterStatus")).value;
  const type = /** @type {HTMLSelectElement} */ (document.getElementById("filterType")).value;
  /** @type {Record<string, unknown>} */
  const order = { session_id: SESSION_ID, id, neighbor_id: neighborId, direction };
  if (status === "open") order.statuses = ["pending", "in_progress"];
  else if (status) order.status = status;
  if (type) order.type = type;
  try {
    await api("/api/tickets/order", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(order) });
    await loadTickets();
    const newPosition = currentRows.findIndex((ticket) => ticket.id === id) + 1;
    const movedTicket = currentRows.find((ticket) => ticket.id === id);
    if (newPosition > 0 && movedTicket) setNotice(`Moved ${movedTicket.todo} to position ${newPosition} of ${currentRows.length}.`);
  } catch (error) {
    await loadTickets();
    setNotice(error instanceof Error ? error.message : String(error), true);
  }
}

/** @param {HTMLDetailsElement} details @param {number} id @param {HTMLElement} box */
async function loadComments(details, id, box) {
  if (details.dataset.commentsLoaded === "true" || details.dataset.commentsLoading === "true") return;
  details.dataset.commentsLoading = "true";
  box.textContent = "Loading comments…";
  try {
    const comments = await fetchTicketComments(id);
    box.replaceChildren();
    if (comments.length === 0) box.append(element("div", "meta", "No comments."));
    for (const comment of comments) {
      const item = element("div", "comment");
      item.append(element("div", "meta", `${comment.created_at} · ${comment.author_session_id}`));
      item.append(element("div", "comment-text", comment.content));
      box.append(item);
    }
    details.dataset.commentsLoaded = "true";
  } catch (error) {
    box.textContent = `Could not load comments: ${error instanceof Error ? error.message : String(error)}`;
  } finally {
    delete details.dataset.commentsLoading;
  }
}

async function createTicket() {
  const session_id = SESSION_ID || /** @type {HTMLInputElement} */ (document.getElementById("newSession")).value.trim();
  const todoInput = /** @type {HTMLInputElement} */ (document.getElementById("newTodo"));
  const todo = todoInput.value.trim();
  if (!session_id) { setNotice("Enter a session ID first.", true); return; }
  if (!todo) { setNotice("Enter a todo.", true); return; }
  try {
    await api("/api/tickets", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ todo, md_content: /** @type {HTMLTextAreaElement} */ (document.getElementById("newBody")).value,
        session_id, type: /** @type {HTMLSelectElement} */ (document.getElementById("newType")).value }),
    });
    todoInput.value = "";
    /** @type {HTMLTextAreaElement} */ (document.getElementById("newBody")).value = "";
    document.querySelectorAll("details.pop[open]").forEach((item) => { /** @type {HTMLDetailsElement} */ (item).open = false; });
    setNotice("Ticket created.");
    await loadTickets();
  } catch (error) {
    setNotice(`Could not create ticket: ${error instanceof Error ? error.message : String(error)}`, true);
  }
}

setup();
