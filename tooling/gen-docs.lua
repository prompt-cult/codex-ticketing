#!/usr/bin/env -S luajit
-- Entry point: regenerate the committed man page + shell completions.
dofile((arg[0]:match("^(.*)/[^/]*$") or ".") .. "/bootstrap.lua")

local gen = require("gen-docs")

for _, path in ipairs(gen.generate()) do
	print("wrote " .. path)
end
