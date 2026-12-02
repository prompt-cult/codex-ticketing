#!/usr/bin/env sh
# Thin glue for the typed release packager in tooling/deploy-tap.tl.
set -eu
ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
exec ./tooling/deploy-tap.lua package "$@"
