-- Minimal declaration for lua-cjson 2.1 (safe API subset used by tooling).
-- Installed via: luarocks --lua-version=5.1 install lua-cjson
local record cjson
   decode: function(json: string): {string: any} | nil
   encode: function(value: any): string
end

return cjson
