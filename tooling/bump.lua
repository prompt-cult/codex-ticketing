#!/usr/bin/env -S luajit
-- Entry point: bump the patch version in plugin.json and print the new version.
dofile((arg[0]:match("^(.*)/[^/]*$") or ".") .. "/bootstrap.lua")

local version = require("version")

print(version.bump_patch())
