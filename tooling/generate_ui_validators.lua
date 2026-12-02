#!/usr/bin/env -S luajit
-- Entry point: verify or regenerate the committed browser validators.
dofile((arg[0]:match("^(.*)/[^/]*$") or ".") .. "/bootstrap.lua")

local generate = require("generate_ui_validators")
local root = arg[1] or "."
local mode = arg[2] or "--check"
local ok, err = generate.run(root, mode)
if not ok then
    io.stderr:write(err .. "\n")
    os.exit(1)
end
