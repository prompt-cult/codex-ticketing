-- codex-ticketing store: SQLite-backed ticket store on lunet.sqlite3.
--
-- Contract parity with opencode-ticketing v2.2.5 (reference: v2.2.1/ticket.ts):
--   * ticket body (md_content) is immutable, written once at creation
--   * comments are append-only, 1000 UTF-8 code points max
--   * status is owner-gated and ownership can be compare-and-swap adopted
--   * superseded soft-deletes: deleted=1, hidden from lists, revealed by
--     include_deleted / includeDeleted
--   * last_actor stamped on status change
--   * type enum: unknown|task|bug|feature|chore|milestone (default unknown)
--   * error envelope: {code, message, corrected_call?} with the hint suffix
--     " — recover with one call: ticket_help" and a COMPLETE args object in
--     corrected_call (received values kept, "<fill: …>" placeholders)
--   * ownership: session_id explicit param (MCP provides no harness session
--     context) on add/list/comment/status
--
-- Envelope codes (mirror the opencode plugin):
--   E_ADD_MISSING_TODO, E_ADD_BAD_TYPE, E_ADD_NO_SESSION_ID,
--   E_LIST_MISSING_SESSION_ID, E_STATUS_MISSING_SESSION_ID,
--   E_STATUS_BAD_STATUS, E_STATUS_REFUSED, E_NO_TICKET,
--   E_COMMENT_MISSING_CONTENT, E_COMMENT_TOO_LONG,
--   E_COMMENT_TICKET_NOT_FOUND, E_COMMENT_MISSING_SESSION_ID, E_SESSION_NO_ID

local sqlite3 = require("lunet.sqlite3")

local store = {}

local VALID_TYPES = {
  unknown = true, task = true, bug = true, feature = true,
  chore = true, milestone = true,
}

local VALID_STATUSES = {
  pending = true, in_progress = true, completed = true,
  cancelled = true, superseded = true,
}

local TYPES_STR = "unknown|task|bug|feature|chore|milestone"
local STATUSES_STR = "pending|in_progress|completed|cancelled|superseded"

local HELP_HINT = " — recover with one call: ticket_help"

local function now_ts()
  return os.date("!%Y-%m-%dT%H:%M:%SZ", os.time())
end

local function error_text(err)
  if type(err) ~= "table" then return tostring(err) end
  local message = tostring(err.message or err.error or "database error")
  local context = {}
  if err.op and err.op ~= "" then context[#context + 1] = "op=" .. tostring(err.op) end
  if err.code then context[#context + 1] = "code=" .. tostring(err.code) end
  if err.extended_code then context[#context + 1] = "extended=" .. tostring(err.extended_code) end
  if #context == 0 then return message end
  return message .. " (" .. table.concat(context, ", ") .. ")"
end

local function utf8_len(value)
  local i, count = 1, 0
  while i <= #value do
    local lead = value:byte(i)
    local width = 1
    if lead >= 0xC2 and lead <= 0xDF then
      width = 2
    elseif lead >= 0xE0 and lead <= 0xEF then
      width = 3
    elseif lead >= 0xF0 and lead <= 0xF4 then
      width = 4
    end
    local valid = true
    for offset = 1, width - 1 do
      local continuation = value:byte(i + offset)
      if not continuation or continuation < 0x80 or continuation > 0xBF then
        valid = false
        break
      end
    end
    if valid then
      i = i + width
    else
      i = i + 1
    end
    count = count + 1
  end
  return count
end

local function error_envelope(code, message, corrected_call)
  local env = { code = code, message = message }
  if not message:find("recover with one call", 1, true) then
    env.message = message .. HELP_HINT
  end
  if corrected_call then env.corrected_call = corrected_call end
  return env
end

local function row_to_ticket(row)
  return {
    id = row.id,
    created_at = row.created_at,
    updated_at = row.updated_at,
    todo = row.todo,
    md_content = row.md_content,
    status = row.status,
    type = row.type,
    deleted = row.deleted,
    last_actor = row.last_actor,
    session_id = row.session_id,
  }
end

-- Open the DB. Preferred: `create = "WAL"` (v0.15.1+ open contract creates
-- the file and requests+verifies WAL). Fallback for older runtimes: touch
-- the file, then set WAL via PRAGMA after connecting.
local BUSY_TIMEOUT_MS = 5000

local function open_db(path)
  if path == ":memory:" then
    local db, _, err = sqlite3.connect(path, { busy_timeout = BUSY_TIMEOUT_MS })
    return db, err
  end
  local db, _, err = sqlite3.connect(path, { create = "WAL", busy_timeout = BUSY_TIMEOUT_MS })
  if not db then
    local f = io.open(path, "a")
    if f then f:close() end
    db, _, err = sqlite3.connect(path, { busy_timeout = BUSY_TIMEOUT_MS })
    if db then
      pcall(function() sqlite3.exec(db, "PRAGMA journal_mode=WAL") end)
    end
  end
  return db, err
end

-- Idempotent migration: type column (default 'unknown'), index, last_actor
-- column, soft-delete column — guarded by PRAGMA table_info (backwards
-- compatible with legacy schemas).
local function migrate(db)
  sqlite3.exec(db, [[
    CREATE TABLE IF NOT EXISTS ticket (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      todo TEXT NOT NULL,
      md_content TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'pending',
      session_id TEXT NOT NULL,
      deleted INTEGER NOT NULL DEFAULT 0,
      last_actor TEXT,
      type TEXT NOT NULL DEFAULT 'unknown'
    );
  ]])

  sqlite3.exec(db, [[
    CREATE TABLE IF NOT EXISTS ticket_comment (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      ticket_id INTEGER NOT NULL,
      created_at TEXT NOT NULL,
      content TEXT NOT NULL,
      author_session_id TEXT NOT NULL
    );
  ]])

  -- Display order is UI metadata, kept separate from immutable ticket rows.
  -- Existing tickets begin in creation order; gaps are allowed and make
  -- adjacent moves cheap without changing ticket contents or status.
  sqlite3.exec(db, [[
    CREATE TABLE IF NOT EXISTS ticket_display_order (
      ticket_id INTEGER PRIMARY KEY,
      session_id TEXT NOT NULL,
      display_order REAL NOT NULL
    );
  ]])
  sqlite3.exec(db, [[
    INSERT OR IGNORE INTO ticket_display_order (ticket_id, session_id, display_order)
    SELECT id, session_id, CAST(id AS REAL) FROM ticket;
  ]])
  -- Keep ticket creation and its UI metadata in one SQLite statement. A
  -- trigger also makes the pair atomic across independent server processes.
  sqlite3.exec(db, [[
    CREATE TRIGGER IF NOT EXISTS ticket_after_insert_display_order
    AFTER INSERT ON ticket
    BEGIN
      INSERT INTO ticket_display_order (ticket_id, session_id, display_order)
      SELECT NEW.id, NEW.session_id, COALESCE(MAX(display_order), 0) + 1
        FROM ticket_display_order WHERE session_id = NEW.session_id;
    END;
  ]])
  sqlite3.exec(db, "CREATE INDEX IF NOT EXISTS idx_ticket_display_order ON ticket_display_order(session_id, display_order, ticket_id)")

  local cols = sqlite3.query_ro(db, "PRAGMA table_info(ticket)")
  local has_type = false
  local has_last_actor = false
  for _, c in ipairs(cols) do
    if c.name == "type" then has_type = true end
    if c.name == "last_actor" then has_last_actor = true end
  end
  if not has_type then
    sqlite3.exec(db, "ALTER TABLE ticket ADD COLUMN type TEXT NOT NULL DEFAULT 'unknown'")
  end
  sqlite3.exec(db, "CREATE INDEX IF NOT EXISTS idx_ticket_type ON ticket(type)")
  if not has_last_actor then
    sqlite3.exec(db, "ALTER TABLE ticket ADD COLUMN last_actor TEXT")
  end
end

function store.open(path, opts)
  local db, db_err = open_db(path)
  if not db then
    local detail = db_err and (": " .. error_text(db_err)) or ""
    return nil, error_envelope("E_DB_OPEN", "Failed to open database: " .. tostring(path) .. detail)
  end
  migrate(db)
  return setmetatable({ db = db }, { __index = store })
end

function store.close(self)
  sqlite3.close(self.db)
end

-- Create a ticket. Returns (ticket, nil) or (nil, envelope).
function store.add(self, args)
  local todo = args.todo
  local md_content = args.md_content or ""
  local session_id = args.session_id
  local ttype = args.type or "unknown"

  local corrected = { todo = todo, session_id = session_id, type = ttype }
  if md_content ~= "" then corrected.md_content = md_content end

  if not session_id or session_id == "" then
    return nil, error_envelope("E_ADD_NO_SESSION_ID",
      "no session id found — ticket_add requires the caller's session_id", corrected)
  end
  if not todo or todo == "" then
    return nil, error_envelope("E_ADD_MISSING_TODO",
      "ticket_add requires 'todo' (the one-line summary)", corrected)
  end
  if not VALID_TYPES[ttype] then
    return nil, error_envelope("E_ADD_BAD_TYPE",
      "ticket_add: 'type' must be one of " .. TYPES_STR .. ", got \"" .. tostring(ttype) .. "\"", corrected)
  end

  local ts = now_ts()
  local result, err = sqlite3.exec_params(self.db,
    "INSERT INTO ticket (created_at, updated_at, todo, md_content, status, session_id, type) VALUES (?, ?, ?, ?, 'pending', ?, ?)",
    { ts, ts, todo, md_content, session_id, ttype })
  if not result then
    return nil, error_envelope("E_DB_ERROR", "Database error: " .. error_text(err))
  end

  local id = result.last_insert_id
  if not id then
    return nil, error_envelope("E_DB_ERROR", "Database error: insert did not return a ticket id")
  end
  local t = self.get(self, id)
  if not t then
    return nil, error_envelope("E_NO_TICKET", "Ticket not found after insert")
  end
  return t, nil
end

-- Get a ticket by id, or nil. get returns soft-deleted rows too (the
-- reference does: only list hides them).
function store.get(self, id)
  local rows = sqlite3.query_params(self.db,
    "SELECT * FROM ticket WHERE id = ?", { id })
  if #rows == 0 then return nil end
  return row_to_ticket(rows[1])
end

-- List tickets. Filters: session_id (required unless all), status, type
-- (single), types (multi), include_deleted (reveal soft-deleted), all.
function store.list(self, args)
  local session_id = args.session_id
  local status = args.status
  local statuses = args.statuses
  local ttype = args.type
  local types = args.types
  local all = args.all
  local include_deleted = args.include_deleted
  local display_order = args.display_order

  local where = {}
  local params = {}

  if not include_deleted then
    where[#where + 1] = display_order and "t.deleted = 0" or "deleted = 0"
  end

  if not all then
    if not session_id or session_id == "" then
      return nil, error_envelope("E_LIST_MISSING_SESSION_ID",
        "ticket_list requires 'session_id' (the session id to query) — or all=true for every session's tickets",
        { session_id = "<fill: the session id to query>" })
    end
    where[#where + 1] = display_order and "t.session_id = ?" or "session_id = ?"
    params[#params + 1] = session_id
  end

  if status then
    where[#where + 1] = display_order and "t.status = ?" or "status = ?"
    params[#params + 1] = status
  elseif statuses and #statuses > 0 then
    local marks = {}
    for i, value in ipairs(statuses) do
      marks[i] = "?"
      params[#params + 1] = value
    end
    where[#where + 1] = (display_order and "t.status IN (" or "status IN (") .. table.concat(marks, ",") .. ")"
  end

  if ttype then
    where[#where + 1] = display_order and "t.type = ?" or "type = ?"
    params[#params + 1] = ttype
  elseif types and #types > 0 then
    local count = #types
    local marks = {}
    for i = 1, count do
      marks[i] = "?"
      params[#params + 1] = types[i]
    end
    where[#where + 1] = (display_order and "t.type IN (" or "type IN (") .. table.concat(marks, ",") .. ")"
  end

  local sql = display_order
      and "SELECT t.* FROM ticket t LEFT JOIN ticket_display_order o ON o.ticket_id = t.id"
      or "SELECT * FROM ticket"
  if #where > 0 then
    sql = sql .. " WHERE " .. table.concat(where, " AND ")
  end
  sql = sql .. (display_order
      and " ORDER BY COALESCE(o.display_order, CAST(t.id AS REAL)), t.id"
      or " ORDER BY id")
  local rows = sqlite3.query_params(self.db, sql, params)

  local out = {}
  for _, r in ipairs(rows) do
    out[#out + 1] = row_to_ticket(r)
  end
  return out, nil
end

-- Reorder two neighboring visible tickets in one session. Expected-neighbor
-- and expected-order checks make stale browser requests fail without clobbering
-- an intervening move. Only the UI ordering table changes.
function store.move_ui(self, args)
  local session_id = args.session_id
  local id = tonumber(args.id)
  local neighbor_id = tonumber(args.neighbor_id)
  local direction = args.direction
  local status = args.status
  local statuses = args.statuses
  local ttype = args.type
  if not session_id or session_id == "" then
    return nil, { code = "E_ORDER_SESSION", message = "session_id is required" }
  end
  if not id or id < 1 or id % 1 ~= 0 or not neighbor_id or neighbor_id < 1 or neighbor_id % 1 ~= 0 then
    return nil, { code = "E_ORDER_ID", message = "id and neighbor_id must be positive integers" }
  end
  if direction ~= "up" and direction ~= "down" then
    return nil, { code = "E_ORDER_DIRECTION", message = "direction must be up or down" }
  end
  if id == neighbor_id then
    return nil, { code = "E_ORDER_NEIGHBOR", message = "a ticket cannot be its own neighbor" }
  end

  if status and not VALID_STATUSES[status] then
    return nil, { code = "E_ORDER_FILTER", message = "invalid status filter" }
  end
  if ttype and not VALID_TYPES[ttype] then
    return nil, { code = "E_ORDER_FILTER", message = "invalid type filter" }
  end
  local where = { "t.session_id = ?", "t.deleted = 0" }
  local params = { session_id }
  if status then
    where[#where + 1] = "t.status = ?"
    params[#params + 1] = status
  elseif statuses and #statuses > 0 then
    local marks = {}
    for i, value in ipairs(statuses) do
      if not VALID_STATUSES[value] then
        return nil, { code = "E_ORDER_FILTER", message = "invalid status filter" }
      end
      marks[i] = "?"
      params[#params + 1] = value
    end
    where[#where + 1] = "t.status IN (" .. table.concat(marks, ",") .. ")"
  end
  if ttype then
    where[#where + 1] = "t.type = ?"
    params[#params + 1] = ttype
  end
  local rows = sqlite3.query_params(self.db, [[
    SELECT t.id, COALESCE(o.display_order, CAST(t.id AS REAL)) AS display_order
      FROM ticket t LEFT JOIN ticket_display_order o ON o.ticket_id = t.id
     WHERE ]] .. table.concat(where, " AND ") .. [[
     ORDER BY COALESCE(o.display_order, CAST(t.id AS REAL)), t.id
  ]], params)
  local index, neighbor_index
  for i, row in ipairs(rows) do
    if tonumber(row.id) == id then index = i end
    if tonumber(row.id) == neighbor_id then neighbor_index = i end
  end
  local expected_index = direction == "up" and (index and index - 1) or (index and index + 1)
  if not index or not neighbor_index or neighbor_index ~= expected_index then
    return nil, { code = "E_ORDER_STALE", message = "the tickets are no longer adjacent in this session; reload the list" }
  end

  local target_order = tonumber(rows[index].display_order)
  local neighbor_order = tonumber(rows[neighbor_index].display_order)
  local result, err = sqlite3.exec_params(self.db, [[
    UPDATE ticket_display_order
       SET display_order = CASE
         WHEN ticket_id = ? THEN ?
         WHEN ticket_id = ? THEN ?
         ELSE display_order END
     WHERE session_id = ? AND ticket_id IN (?, ?)
       AND ((ticket_id = ? AND display_order = ?)
         OR (ticket_id = ? AND display_order = ?))
  ]], { id, neighbor_order, neighbor_id, target_order, session_id,
        id, neighbor_id, id, target_order, neighbor_id, neighbor_order })
  if not result then
    return nil, { code = "E_ORDER_DB", message = "could not save display order: " .. error_text(err) }
  end
  if result.affected_rows ~= 2 then
    return nil, { code = "E_ORDER_STALE", message = "the order changed while you were moving this ticket; reload the list" }
  end
  return true, nil
end

-- Append a comment. Returns (comment_row, nil) or (nil, envelope). Any
-- session may append; the author is the session_id param (stamped).
function store.comment(self, args)
  local id = args.id
  local content = args.content
  local session_id = args.session_id

  local corrected = { id = id, content = content, session_id = session_id }

  if not session_id or session_id == "" then
    return nil, error_envelope("E_COMMENT_MISSING_SESSION_ID",
      "ticket_comment requires 'session_id' (the author session id)", corrected)
  end
  if not id then
    return nil, error_envelope("E_COMMENT_TICKET_NOT_FOUND",
      "ticket_comment requires 'id' (the ticket number)", corrected)
  end
  local t = self.get(self, id)
  if not t then
    return nil, error_envelope("E_COMMENT_TICKET_NOT_FOUND",
      "no ticket with number " .. tostring(id), corrected)
  end
  if not content or content == "" then
    return nil, error_envelope("E_COMMENT_MISSING_CONTENT",
      "ticket_comment requires 'content' — a short go/no-go note", corrected)
  end
  if utf8_len(content) > 1000 then
    return nil, error_envelope("E_COMMENT_TOO_LONG",
      "a comment is a short go/no-go note — done / not done / blocked (1000 UTF-8 code points max). Long reports never go on the ticket: put the detail in your final response (or a gist)",
      { id = id, content = "<fill: short note>", session_id = session_id })
  end

  local ts = now_ts()
  local result, err = sqlite3.exec_params(self.db,
    "INSERT INTO ticket_comment (ticket_id, created_at, content, author_session_id) VALUES (?, ?, ?, ?)",
    { id, ts, content, session_id })
  if not result then
    return nil, error_envelope("E_DB_ERROR", "Database error: " .. error_text(err))
  end

  local id = result.last_insert_id
  if not id then
    return nil, error_envelope("E_DB_ERROR", "Database error: comment insert did not return an id")
  end
  local crows = sqlite3.query_params(self.db,
    "SELECT id, ticket_id, created_at, content, author_session_id FROM ticket_comment WHERE id = ?",
    { id })
  if not crows[1] then
    return nil, error_envelope("E_DB_ERROR", "Database error: inserted comment could not be read")
  end
  return crows[1], nil
end

-- Set status. The ONLY mutation. Owner-gated: session_id must be the
-- ticket's owner. superseded marks the ticket soft-deleted (deleted=1); any
-- other status clears deleted so a superseded ticket can be reactivated.
-- last_actor is stamped with the caller's session id.
function store.status(self, args)
  local id = args.id
  local session_id = args.session_id
  local status = args.status

  if not session_id or session_id == "" then
    return nil, error_envelope("E_STATUS_MISSING_SESSION_ID",
      "ticket_status requires 'session_id' — the ticket's owner session id",
      { id = id, session_id = "<fill: the ticket's owner session id>", status = status })
  end
  if not id then
    return nil, error_envelope("E_NO_TICKET", "ticket_status requires 'id' (the ticket number)")
  end
  local t = self.get(self, id)
  if not t then
    return nil, error_envelope("E_NO_TICKET", "no ticket with number " .. tostring(id),
      { id = id })
  end
  if not VALID_STATUSES[status] then
    return nil, error_envelope("E_STATUS_BAD_STATUS",
      "ticket_status: 'status' must be one of " .. STATUSES_STR .. ", got \"" .. tostring(status) .. "\"",
      { id = id, session_id = session_id, status = "pending" })
  end
  if t.session_id ~= session_id then
    return nil, error_envelope("E_STATUS_REFUSED",
      "ticket_status refused: ticket " .. id .. " belongs to session \"" .. t.session_id .. "\", not \"" .. session_id .. "\" — the owner session id is \"" .. t.session_id .. "\"",
      { id = id, session_id = t.session_id, status = status })
  end

  local deleted = status == "superseded" and 1 or 0

  local ok, err = sqlite3.exec_params(self.db,
    "UPDATE ticket SET status = ?, updated_at = ?, last_actor = ?, deleted = ? WHERE id = ?",
    { status, now_ts(), session_id, deleted, id })
  if not ok then
    return nil, error_envelope("E_DB_ERROR", "Database error: " .. error_text(err))
  end
  return self.get(self, id), nil
end

-- Transfer ownership only when the stored owner still matches from_session_id.
-- The conditional UPDATE is the compare-and-swap point; a stale owner cannot
-- overwrite a concurrent adoption.
function store.adopt(self, args)
  local id = args.id
  local from_session_id = args.from_session_id
  local to_session_id = args.to_session_id
  if not id then
    return nil, error_envelope("E_NO_TICKET", "ticket_adopt requires 'id' (the ticket number)")
  end
  if not from_session_id or from_session_id == "" then
    return nil, error_envelope("E_ADOPT_MISSING_FROM_SESSION_ID",
      "ticket_adopt requires a non-empty 'from_session_id'",
      { id = id, from_session_id = "<fill: current owner session id>", to_session_id = to_session_id })
  end
  if not to_session_id or to_session_id == "" then
    return nil, error_envelope("E_ADOPT_MISSING_TO_SESSION_ID",
      "ticket_adopt requires a non-empty 'to_session_id'",
      { id = id, from_session_id = from_session_id, to_session_id = "<fill: new owner session id>" })
  end
  local ok, err = sqlite3.exec_params(self.db,
    "UPDATE ticket SET session_id = ? WHERE id = ? AND session_id = ?",
    { to_session_id, id, from_session_id })
  if not ok then
    return nil, error_envelope("E_DB_ERROR", "Database error: " .. error_text(err))
  end
  if ok.affected_rows == 0 then
    local current = self.get(self, id)
    if not current then
      return nil, error_envelope("E_NO_TICKET", "no ticket with number " .. tostring(id), { id = id })
    end
    return nil, error_envelope("E_ADOPT_REFUSED",
      "ticket_adopt refused: ticket " .. tostring(id) .. " is no longer owned by from_session_id",
      { id = id, from_session_id = current.session_id, to_session_id = to_session_id })
  end
  return self.get(self, id), nil
end

-- Return the caller's session id (echo), for the ticket_session_id tool.
function store.session_id(self, args)
  local session_id = args.session_id
  if not session_id or session_id == "" then
    return nil, error_envelope("E_SESSION_NO_ID", "no session id found — the session id for this call")
  end
  return { session_id = session_id }, nil
end

function store.comments(self, id)
  local rows = sqlite3.query_params(self.db,
    "SELECT * FROM ticket_comment WHERE ticket_id = ? ORDER BY id", { id })
  local out = {}
  for _, r in ipairs(rows) do
    out[#out + 1] = {
      id = r.id,
      ticket_id = r.ticket_id,
      created_at = r.created_at,
      content = r.content,
      author_session_id = r.author_session_id,
    }
  end
  return out
end

-- Aggregate stats for the about/stats view.
function store.stats(self)
  local rows = sqlite3.query_ro(self.db, [[
    SELECT
      COUNT(*) AS total,
      COUNT(CASE WHEN deleted = 0 THEN 1 END) AS active,
      MAX(updated_at) AS latest_updated,
      MAX(created_at) AS latest_created
    FROM ticket
  ]])
  local s = rows[1] or {}
  local by_type = setmetatable({}, { __jsontype = "object" })
  local by_status = setmetatable({}, { __jsontype = "object" })
  for _, r in ipairs(sqlite3.query_ro(self.db,
    "SELECT type, COUNT(*) AS n FROM ticket WHERE deleted = 0 GROUP BY type")) do
    by_type[r.type] = r.n
  end
  for _, r in ipairs(sqlite3.query_ro(self.db,
    "SELECT status, COUNT(*) AS n FROM ticket WHERE deleted = 0 GROUP BY status")) do
    by_status[r.status] = r.n
  end
  return {
    total = s.total or 0,
    active = s.active or 0,
    latest_updated = s.latest_updated,
    latest_created = s.latest_created,
    by_type = by_type,
    by_status = by_status,
  }
end

function store.error_text(err)
  return error_text(err)
end

function store.valid_types()
  return TYPES_STR
end

function store.valid_statuses()
  return STATUSES_STR
end

return store
