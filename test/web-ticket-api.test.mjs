import assert from "node:assert/strict";
import { test } from "node:test";
import { fetchTicketComments, parseTicketComments, parseTickets } from "../app/web/ticket-api.mjs";

const ticket = {
  id: 85,
  created_at: "2026-11-30T19:00:00Z",
  updated_at: "2026-11-30T19:00:00Z",
  todo: "Show comments in ticket details",
  md_content: "Load comments on demand.",
  status: "pending",
  type: "bug",
  deleted: 0,
  session_id: "test-session",
};

const comment = {
  id: 1,
  ticket_id: 85,
  created_at: "2026-11-30T19:01:00Z",
  content: "The comment body is rendered after opening Details.",
  author_session_id: "agent-session",
};

test("valid ticket rows are accepted and frozen", () => {
  const rows = parseTickets([ticket]);
  assert.equal(rows[0].todo, ticket.todo);
  assert.ok(Object.isFrozen(rows));
  assert.ok(Object.isFrozen(rows[0]));
  assert.deepEqual(parseTickets([]), []);
});

test("wrong types, missing fields, and undeclared fields are rejected", () => {
  assert.throws(() => parseTickets([{ ...ticket, id: "85" }]), /Invalid ticket response/);
  const { todo: _todo, ...missingTodo } = ticket;
  assert.throws(() => parseTickets([missingTodo]), /Invalid ticket response/);
  assert.throws(() => parseTickets([{ ...ticket, surprise: true }]), /Invalid ticket response/);
});

test("comment collections validate, allow empty results, and freeze data", () => {
  const comments = parseTicketComments([comment]);
  assert.equal(comments[0].content, comment.content);
  assert.ok(Object.isFrozen(comments));
  assert.ok(Object.isFrozen(comments[0]));
  assert.deepEqual(parseTicketComments([]), []);
});

test("invalid comments are rejected before display", () => {
  assert.throws(() => parseTicketComments([{ ...comment, ticket_id: "85" }]), /Invalid ticket comment response/);
  assert.throws(() => parseTicketComments([{ ...comment, extra: "no" }]), /Invalid ticket comment response/);
});

test("comment fetcher requests the ticket drill-down and validates the result", async () => {
  let requested = "";
  const comments = await fetchTicketComments(85, async (path) => {
    requested = String(path);
    return new Response(JSON.stringify([comment]), { status: 200, headers: { "Content-Type": "application/json" } });
  });
  assert.equal(requested, "/api/tickets/85/comments");
  assert.equal(comments[0].ticket_id, 85);
  await assert.rejects(() => fetchTicketComments(85, async () => new Response(
    JSON.stringify([{ ...comment, content: 45 }]), { status: 200, headers: { "Content-Type": "application/json" } },
  )), /Invalid ticket comment response/);
  await assert.rejects(() => fetchTicketComments(85, async () => new Response("{}", { status: 500 })), /Comments request failed/);
});
