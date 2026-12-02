-- Resolve the LuaJIT (5.1) rocks tree without a pre-sourced LUA_PATH,
-- activate the Teal loader, and make sibling modules requirable from any cwd.
-- Plain Lua (no Teal syntax): this runs before the loader exists.

local function lr(which)
	local pipe = io.popen("luarocks --lua-version=5.1 path --lr-" .. which .. " 2>/dev/null")
	if not pipe then return "" end
	local out = pipe:read("*l") or ""
	pipe:close()
	return out
end

if not pcall(require, "tl") then
	local p, c = lr("path"), lr("cpath")
	if #p > 0 then package.path = p .. ";" .. package.path end
	if #c > 0 then package.cpath = c .. ";" .. package.cpath end
end

local ok, tl = pcall(require, "tl")
if not ok then
	io.stderr:write("ERROR: Teal (tl) not installed for the LuaJIT 5.1 ABI. Run: make init\n")
	os.exit(1)
end
tl.loader()

local here = (arg[0]:match("^(.*)/[^/]*$") or ".")
package.path = here .. "/?.tl;" .. here .. "/?.lua;" .. package.path

return here
