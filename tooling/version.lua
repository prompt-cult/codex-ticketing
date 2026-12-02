#!/usr/bin/env -S luajit
-- Entry point: print the tool version from plugin.json (typed module).
dofile((arg[0]:match("^(.*)/[^/]*$") or ".") .. "/bootstrap.lua")

local version = require("version")

print(version.current())
