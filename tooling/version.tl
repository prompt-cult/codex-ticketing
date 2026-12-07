-- Tooling record: version.tl — read and bump the tool version in plugin.json.
local cjson = require("cjson.safe")

local record M
   current: function(): string
   bump_patch: function(): string
end

local function read_version(): string
	local fh = io.open("plugin.json", "r")
	if fh == nil then error("plugin.json not found; run from the repo root") end
	local body = fh:read("*a")
	fh:close()
	local decoded: {string: any} = assert(cjson.decode(body), "plugin.json is not valid JSON")
	local v: any = decoded.version
	if v is nil then error("plugin.json has no version field") end
	return (v as string)
end

function M.current(): string
	return read_version()
end

-- Bump the patch component: 0.4.2 -> 0.4.3. Minor bumps remain a manual,
-- deliberate act. Both shipped version sources move together.
function M.bump_patch(): string
	local old = read_version()
	local major, minor, patch = old:match("^(%d+)%.(%d+)%.(%d+)$")
	if major == nil then error("cannot parse version: " .. old) end
	local new = major .. "." .. minor .. "." .. ((tonumber(patch) as integer) + 1)

	local function replace(path: string, needle: string, replacement: string)
		local fh = assert(io.open(path, "r"))
		local body = fh:read("*a")
		fh:close()
		local at = body:find(needle, 1, true)
		if at == nil then error(path .. " has no version field") end
		fh = assert(io.open(path, "w"))
		fh:write(body:sub(1, at - 1) .. replacement .. body:sub(at + #needle))
		fh:close()
	end

	replace("plugin.json", '"version": "' .. old .. '"', '"version": "' .. new .. '"')
	replace("app/main.lua", 'SERVER_VERSION = "' .. old .. '"', 'SERVER_VERSION = "' .. new .. '"')
	return new
end

return M
