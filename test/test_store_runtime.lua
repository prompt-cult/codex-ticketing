local version = os.getenv("LUNET_VERSION") or "v0.19.0"
package.path = ".lunet/" .. version .. "/?.lua;.lunet/" .. version .. "/?/init.lua;" .. package.path
package.cpath = ".lunet/" .. version .. "/?.so;" .. package.cpath

local lunet = require("lunet")
local sqlite3 = require("lunet.sqlite3")
local store = require("app.store")

local function check(condition, message)
  if not condition then error(message, 0) end
end

lunet.spawn(function()
  local path = assert(arg[1], "test_store_runtime.lua requires a database path")
  local handle, open_err = store.open(path)
  check(handle ~= nil, store.error_text(open_err))

  local timeout_rows = sqlite3.query_params(handle.db, "PRAGMA busy_timeout", {})
  local timeout = tonumber(timeout_rows[1].timeout or timeout_rows[1].busy_timeout)
  check(timeout and timeout >= 5000, "busy_timeout was not configured")

  local ticket = assert(handle.add(handle, {
    todo = "runtime regression ticket",
    session_id = "runtime-session",
    type = "task",
  }))

  local comments = {}
  local expected = {}
  local done, failures = 0, 0
  for i = 1, 32 do
    local content = "concurrent-comment-" .. i
    expected[content] = true
    lunet.spawn(function()
      local comment, err = handle.comment(handle, {
        id = ticket.id,
        content = content,
        session_id = "runtime-session",
      })
      if comment then
        comments[#comments + 1] = comment
      else
        failures = failures + 1
        io.stderr:write(store.error_text(err), "\n")
      end
      done = done + 1
    end)
  end
  while done < 32 do lunet.sleep(1) end
  check(failures == 0, "concurrent comment insert failed")
  check(#comments == 32, "concurrent comment insert returned the wrong number of rows")
  local returned = {}
  local ids = {}
  for _, comment in ipairs(comments) do
    check(expected[comment.content], "concurrent comment returned another insert's row")
    check(not ids[comment.id], "concurrent comment returned a duplicate row id")
    returned[comment.content] = true
    ids[comment.id] = true
  end
  for content in pairs(expected) do
    check(returned[content], "concurrent comment result was lost: " .. content)
  end

  local before = sqlite3.query_params(handle.db, "SELECT COUNT(*) AS n FROM ticket", {})[1].n
  check(sqlite3.exec(handle.db, [[
    CREATE TRIGGER fail_display_order_for_test
    BEFORE INSERT ON ticket_display_order
    BEGIN
      SELECT RAISE(ABORT, 'forced display order failure');
    END;
  ]]), "could not install display-order failure trigger")
  local created, add_err = handle.add(handle, {
    todo = "must roll back",
    session_id = "runtime-session",
  })
  check(created == nil and add_err ~= nil, "ticket/display-order creation was not atomic")
  check(store.error_text(add_err):find("forced display order failure", 1, true) ~= nil,
    "SQLite error was not formatted with its message")
  local after = sqlite3.query_params(handle.db, "SELECT COUNT(*) AS n FROM ticket", {})[1].n
  check(before == after, "failed display-order insert left a ticket behind")
  check(sqlite3.exec(handle.db, "DROP TRIGGER fail_display_order_for_test"), "could not drop test trigger")

  local second = assert(handle.add(handle, {
    todo = "display order ticket",
    session_id = "runtime-session",
  }))
  local order = sqlite3.query_params(handle.db,
    "SELECT display_order FROM ticket_display_order WHERE ticket_id = ?", { second.id })
  check(#order == 1 and tonumber(order[1].display_order) > 0, "ticket display order was not created")

  local utf8_1000 = string.rep("é", 1000)
  local utf8_comment = assert(handle.comment(handle, {
    id = second.id,
    content = utf8_1000,
    session_id = "runtime-session",
  }))
  check(utf8_comment.content == utf8_1000, "1000 UTF-8 code points were rejected")
  local long_comment, long_err = handle.comment(handle, {
    id = second.id,
    content = string.rep("é", 1001),
    session_id = "runtime-session",
  })
  check(long_comment == nil and long_err.code == "E_COMMENT_TOO_LONG", "1001 UTF-8 code points were accepted")

  local superseded = assert(handle.status(handle, {
    id = second.id,
    session_id = "runtime-session",
    status = "superseded",
  }))
  check(superseded.deleted == 1, "superseded did not soft-delete the ticket")
  local restored = assert(handle.status(handle, {
    id = second.id,
    session_id = "runtime-session",
    status = "pending",
  }))
  check(restored.deleted == 0, "pending did not clear the deleted flag")

  local stats = handle.stats(handle)
  check(getmetatable(stats.by_type).__jsontype == "object", "empty type map is not marked as a JSON object")
  check(getmetatable(stats.by_status).__jsontype == "object", "empty status map is not marked as a JSON object")
  local formatted = store.error_text({ message = "disk I/O error", code = 10, op = "exec" })
  check(formatted:find("disk I/O error", 1, true) ~= nil, "SQLite error message was lost")
  check(formatted:find("table:", 1, true) == nil, "SQLite error formatted as a Lua table address")

  handle.close(handle)
  print("store runtime regressions ok")
  lunet.stop()
end)
