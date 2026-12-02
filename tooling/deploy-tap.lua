#!/usr/bin/env -S luajit
-- Entry point: verify a published release and update the local Homebrew tap.
dofile((arg[0]:match("^(.*)/[^/]*$") or ".") .. "/bootstrap.lua")

local deploy = require("deploy-tap")
local ok, err = pcall(deploy.main, arg)
if not ok then
	io.stderr:write("ERROR: " .. tostring(err) .. "\n")
	os.exit(1)
end
