local socket = require("socket")

local record M
   acquire: function(): integer
end

function M.acquire(): integer
   local listener = assert(socket.tcp())
   local ok, err = listener:bind("127.0.0.1", 0)
   if not ok then error(err) end
   local _, port = listener:getsockname()
   listener:close()
   return port as integer
end

return M
