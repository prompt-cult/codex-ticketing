import { validateTicket, validateTicketComments } from "./validators.mjs";
import { structuralFreeze } from "./structural-freeze.mjs";

/**
 * @typedef {object} Ticket
 * @property {number} id
 * @property {string} created_at
 * @property {string} updated_at
 * @property {string} todo
 * @property {string} md_content
 * @property {"pending"|"in_progress"|"completed"|"cancelled"|"superseded"} status
 * @property {"unknown"|"task"|"bug"|"feature"|"chore"|"milestone"} type
 * @property {number} deleted
 * @property {string} session_id
 * @property {string} [last_actor]
 */

/**
 * @typedef {object} TicketComment
 * @property {number} id
 * @property {number} ticket_id
 * @property {string} created_at
 * @property {string} content
 * @property {string} author_session_id
 */

/**
 * @param {unknown} value
 * @returns {ReadonlyArray<Readonly<Ticket>>}
 */
export function parseTickets(value) {
  if (!Array.isArray(value)) throw new Error("Ticket response must be an array");
  for (const ticket of value) {
    const errors = validateTicket(ticket);
    if (errors.length > 0) throw new Error(`Invalid ticket response: ${JSON.stringify(errors)}`);
  }
  return /** @type {ReadonlyArray<Readonly<Ticket>>} */ (structuralFreeze(value));
}

/**
 * @param {unknown} value
 * @returns {ReadonlyArray<Readonly<TicketComment>>}
 */
export function parseTicketComments(value) {
  const errors = validateTicketComments(value);
  if (errors.length > 0) throw new Error(`Invalid ticket comment response: ${JSON.stringify(errors)}`);
  return /** @type {ReadonlyArray<Readonly<TicketComment>>} */ (structuralFreeze(value));
}

/**
 * Fetch, validate, and freeze one session's ticket comments.
 * @param {number} ticketId
 * @param {typeof fetch} [request]
 * @returns {Promise<ReadonlyArray<Readonly<TicketComment>>>}
 */
export async function fetchTicketComments(ticketId, request = fetch) {
  const response = await request(`/api/tickets/${ticketId}/comments`);
  if (!response.ok) throw new Error(`Comments request failed: ${response.status} ${response.statusText}`);
  return parseTicketComments(await response.json());
}
