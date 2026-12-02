#!/usr/bin/env -S luajit
-- Entry point: print an ephemeral loopback port for isolated tests.
dofile((arg[0]:match("^(.*)/[^/]*$") or ".") .. "/bootstrap.lua")

local free_port = require("free_port")

print(free_port.acquire())
