local record M
   run: function(root: string, mode: string): boolean, string
end

local record LuaValidator
   tool: string
   schema: string
   module: string
end

local function quote(value: string): string
   return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function read_file(path: string): string
   local fh = assert(io.open(path, "rb"))
   local body = fh:read("*a")
   fh:close()
   return body
end

local function write_file(path: string, body: string)
   local fh = assert(io.open(path, "wb"))
   fh:write(body)
   fh:close()
end

local function status_code(status: any): integer
   if status is number then return status as integer end
   return status == true and 0 or 1
end

function M.run(root: string, mode: string): boolean, string
   if mode ~= "--check" and mode ~= "--write" then
      return false, "usage: generate_ui_validators.lua <root> [--check|--write]"
   end

   local codegen = os.getenv("JTD_CODEGEN") or (root .. "/.bin/jtd-codegen")
   if status_code((os.execute("test -x " .. quote(codegen)))) ~= 0 then
      return false, "jtd-codegen not found; run just ui-init"
   end

   local token = tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999))
   local tmp_dir = root .. "/.tmp/ui-codegen-" .. token
   local status: any = os.execute("mkdir -p " .. quote(tmp_dir))
   if status_code(status) ~= 0 then return false, "could not create temporary directory" end

   local names: {string} = { "ticket", "ticket-comment" }
   for _, name in ipairs(names) do
      local schema = root .. "/schemas/" .. name .. ".jtd.json"
      local output = root .. "/app/web/generated/" .. name .. ".mjs"
      local raw = tmp_dir .. "/" .. name .. ".raw"
      local generated = tmp_dir .. "/" .. name .. ".mjs"
      local command = quote(codegen) .. " --target js " .. quote(schema)
         .. " > " .. quote(raw) .. " 2>&1; printf '\\n__EXIT__%s' \"$?\""
      local pipe = assert(io.popen(command))
      local captured = pipe:read("*a") or ""
      pipe:close()
      local exit_code = captured:match("\n__EXIT__(%d+)$")
      captured = captured:gsub("\n__EXIT__%d+$", "")
      if exit_code ~= "0" then
         os.execute("rm -rf " .. quote(tmp_dir))
         return false, "jtd-codegen failed for " .. name .. ":\n" .. captured
      end
      write_file(generated, "// @ts-nocheck\n" .. read_file(raw))
      if mode == "--write" then
         write_file(output, read_file(generated))
      elseif read_file(output) ~= read_file(generated) then
         os.execute("diff -u " .. quote(output) .. " " .. quote(generated))
         os.execute("rm -rf " .. quote(tmp_dir))
         return false, "generated validator drift: " .. output .. " (run just ui-codegen)"
      end
   end

   local lua_validators: {LuaValidator} = {
      { tool = "ticket_add", schema = "tool-ticket-add", module = "tool_ticket_add" },
      { tool = "ticket_get", schema = "tool-ticket-get", module = "tool_ticket_get" },
      { tool = "ticket_list", schema = "tool-ticket-list", module = "tool_ticket_list" },
      { tool = "ticket_comment", schema = "tool-ticket-comment", module = "tool_ticket_comment" },
      { tool = "ticket_status", schema = "tool-ticket-status", module = "tool_ticket_status" },
      { tool = "ticket_adopt", schema = "tool-ticket-adopt", module = "tool_ticket_adopt" },
      { tool = "ticket_rules", schema = "tool-empty", module = "tool_empty" },
      { tool = "ticket_help", schema = "tool-empty", module = "tool_empty" },
      { tool = "ticket_session_id", schema = "tool-ticket-session-id", module = "tool_ticket_session_id" },
   }
   os.execute("mkdir -p " .. quote(root .. "/app/generated"))
   for _, validator in ipairs(lua_validators) do
      local schema = root .. "/schemas/" .. validator.schema .. ".jtd.json"
      local output = root .. "/app/generated/" .. validator.module .. ".lua"
      local raw = tmp_dir .. "/" .. validator.module .. ".raw"
      local generated = tmp_dir .. "/" .. validator.module .. ".lua"
      local command = quote(codegen) .. " --target lua " .. quote(schema)
         .. " > " .. quote(raw) .. " 2>&1; printf '\\n__EXIT__%s' \"$?\""
      local pipe = assert(io.popen(command))
      local captured = pipe:read("*a") or ""
      pipe:close()
      local exit_code = captured:match("\n__EXIT__(%d+)$")
      captured = captured:gsub("\n__EXIT__%d+$", "")
      if exit_code ~= "0" then
         os.execute("rm -rf " .. quote(tmp_dir))
         return false, "jtd-codegen failed for " .. validator.schema .. ":\n" .. captured
      end
      local adapted, replacements = read_file(raw):gsub(
         'local dkjson = require%("dkjson"%)',
         'local dkjson = require("lunet.jsonic")'
      )
      if replacements ~= 1 then
         os.execute("rm -rf " .. quote(tmp_dir))
         return false, "unexpected Lua emitter output for " .. validator.schema
      end
      write_file(generated, adapted)
      if mode == "--write" then
         write_file(output, adapted)
      elseif read_file(output) ~= adapted then
         os.execute("diff -u " .. quote(output) .. " " .. quote(generated))
         os.execute("rm -rf " .. quote(tmp_dir))
         return false, "generated validator drift: " .. output .. " (run just ui-codegen)"
      end
   end

   local registry = root .. "/app/generated/tool_validators.lua"
   local registry_lines: {string} = { "local M = {" }
   for _, validator in ipairs(lua_validators) do
      registry_lines[#registry_lines + 1] = "   " .. validator.tool
         .. ' = require("app.generated.' .. validator.module .. '"),'
   end
   registry_lines[#registry_lines + 1] = "}"
   registry_lines[#registry_lines + 1] = ""
   registry_lines[#registry_lines + 1] = "return M"
   registry_lines[#registry_lines + 1] = ""
   local expected_registry = table.concat(registry_lines, "\n")
   local generated_registry = tmp_dir .. "/tool_validators.lua"
   write_file(generated_registry, expected_registry)
   if mode == "--write" then
      write_file(registry, expected_registry)
   elseif read_file(registry) ~= expected_registry then
      os.execute("diff -u " .. quote(registry) .. " " .. quote(generated_registry))
      os.execute("rm -rf " .. quote(tmp_dir))
      return false, "generated validator registry drift: " .. registry .. " (run just ui-codegen)"
   end

   local barrel = root .. "/app/web/validators.mjs"
   local expected = 'export { validate as validateTicket } from "./generated/ticket.mjs";\n'
      .. 'export { validate as validateTicketComments } from "./generated/ticket-comment.mjs";\n'
   local generated_barrel = tmp_dir .. "/validators.mjs"
   write_file(generated_barrel, expected)
   if mode == "--write" then
      write_file(barrel, expected)
   elseif read_file(barrel) ~= expected then
      os.execute("diff -u " .. quote(barrel) .. " " .. quote(generated_barrel))
      os.execute("rm -rf " .. quote(tmp_dir))
      return false, "generated validator barrel drift: " .. barrel .. " (run just ui-codegen)"
   end

   os.execute("rm -rf " .. quote(tmp_dir))
   if mode == "--check" then print("generated validators match schemas") end
   return true, ""
end

return M
