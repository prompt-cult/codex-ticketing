local record M
   run: function(root: string, mode: string): boolean, string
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
