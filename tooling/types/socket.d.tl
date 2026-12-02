local record TcpSocket
   settimeout: function(TcpSocket, number)
   bind: function(TcpSocket, string, integer): boolean, string
   getsockname: function(TcpSocket): string, integer
   connect: function(TcpSocket, string, integer): boolean, string
   send: function(TcpSocket, string): integer, string
   close: function(TcpSocket)
end

local record socket
   tcp: function(): TcpSocket
   sleep: function(number)
end

return socket
