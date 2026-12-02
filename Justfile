# codex-ticketing task and release interface.
# bump -> tag -> push -> wait for the verified release -> tap update -> local verify.
# Tooling logic is typed Teal under tooling/ (see tooling/bootstrap.lua).

lunet_version := env("LUNET_VERSION", "v0.19.0")
fetcher := "./scripts/lunet_fetch_release_" + lunet_version + ".lua"
lunet_bin := if os() == "windows" { ".lunet/" + lunet_version + "/lunet-run.exe" } else { ".lunet/" + lunet_version + "/lunet-run" }
lua_cmd := `sh -c 'command -v lua 2>/dev/null || command -v luajit 2>/dev/null || true'`
current := `./tooling/version.lua`

default:
    @just --list

# Install the pinned toolchain so a fresh clone works.
init:
    @command -v luarocks >/dev/null 2>&1 || { echo "ERROR: install luarocks (brew install luarocks)" >&2; exit 1; }
    @luarocks --lua-version=5.1 list tl 2>/dev/null | grep -q "^tl$$" \
        || luarocks --lua-version=5.1 install tl 0.24.8
    @luarocks --lua-version=5.1 list lua-cjson 2>/dev/null | grep -q "^lua-cjson$$" \
        || luarocks --lua-version=5.1 install lua-cjson
    @luarocks --lua-version=5.1 list luasocket 2>/dev/null | grep -q "^luasocket$$" \
        || luarocks --lua-version=5.1 install luasocket
    @echo "typed tooling (Teal + lua-cjson + LuaSocket, LuaJIT 5.1 ABI): OK"

# Type-check every tooling module.
check:
    #!/bin/sh
    eval "$(luarocks --lua-version=5.1 path)"
    tl check -I tooling -I tooling/types tooling/*.tl

# ShellCheck every tracked shell entry point.
shellcheck:
    @shellcheck $(git ls-files -- '*.sh')

# Enforce executable POSIX-sh scripts with valid syntax.
check-shell:
    #!/bin/sh
    set -eu
    for file in $(git ls-files -- '*.sh'); do
        [ -x "$file" ] || { echo "not executable: $file" >&2; exit 1; }
        [ "$(sed -n '1p' "$file")" = '#!/usr/bin/env sh' ] \
            || { echo "wrong shebang: $file" >&2; exit 1; }
        sh -n "$file"
    done

# Fetch the pinned Lunet runtime release and sync types.
build:
    @if [ -z "{{lua_cmd}}" ]; then \
        echo "ERROR: lua or luajit interpreter not found on PATH" >&2; \
        exit 1; \
    fi
    @"{{lua_cmd}}" "{{fetcher}}" >/dev/null
    @rm -rf types && cp -r .lunet/{{lunet_version}}/types types
    @echo "Build complete. Lunet runner: {{lunet_bin}}"

run: build
    @./run.sh

run-trace: build
    @MCP_TRACE=trace ./run.sh

# Full local suite: generated-file drift, browser boundary, migration, MCP flow.
test: build ui-check test-ui-migration
    @./test/run_mcp_suite.sh

# MCP flow against an isolated server on an ephemeral port.
test-mcp: build
    @./test/run_mcp_suite.sh

# Install the pinned validator generator and JS checker dependencies.
ui-init:
    #!/bin/sh
    set -eu
    mkdir -p .bin
    if [ ! -x .bin/jtd-codegen ]; then
        case "$(uname -s)-$(uname -m)" in
            Darwin-arm64) asset='*aarch64-apple-darwin*' ;;
            Linux-aarch64|Linux-arm64) asset='*aarch64-unknown-linux-gnu*' ;;
            Linux-x86_64) asset='*x86_64-unknown-linux-gnu*' ;;
            MINGW*|MSYS*|CYGWIN*) asset='*x86_64-pc-windows-msvc*' ;;
            *) echo "Unsupported jtd-codegen platform: $(uname -s)-$(uname -m)" >&2; exit 1 ;;
        esac
        gh release download release/0.5.0 --repo prompt-cult/json-type-definition-RFC-8927 --pattern "$asset" --dir .bin --clobber
        if echo "$asset" | grep -q 'windows-msvc'; then
            unzip -oq .bin/jtd-codegen*.zip -d .bin
        else
            tar -xzf .bin/jtd-codegen*.tar.gz -C .bin
            chmod +x .bin/jtd-codegen
        fi
    fi
    if [ ! -x node_modules/.bin/tsc ]; then npm ci; fi

# Regenerate committed validators.
ui-codegen:
    @./tooling/generate_ui_validators.lua "$PWD" --write

# Verify validators, browser-boundary tests, and JSDoc types.
ui-check: ui-init
    @./tooling/generate_ui_validators.lua "$PWD" --check
    @for file in app/web/*.mjs app/web/generated/*.mjs test/web-ticket-api.test.mjs; do node --check "$file"; done
    @node --test test/web-ticket-api.test.mjs
    @npx tsc --noEmit

test-ui-migration:
    @./test/test_ui_migration.sh

# Build the single-file embedded executable (macOS arm64).
embed: build
    @./scripts/build_embed_macos.sh

clean:
    @rm -rf .tmp/*.log

clean-all: clean
    @rm -rf .lunet types _book .tmp/dist .bin

# Regenerate the committed man page + shell completions (carry the version).
gen-docs:
    @./tooling/gen-docs.lua

# Build the docs book into _book/ for local inspection.
docs-build:
    @mdbook build

# Serve the docs book at http://localhost:3000
docs-serve:
    @mdbook serve

# Verify the tap-installed tool matches the current version.
verify:
    #!/bin/sh
    want=$(./tooling/version.lua)
    got="$(brew list --versions prompt-cult/tap/codex-ticketing 2>/dev/null | awk '{print $2}')"
    echo "plugin.json: $want  tap-installed: ${got:-not installed}"
    [ "$got" = "$want" ]

# Verify the published macOS asset and push the generated tap formula. The Teal
# tool reads TAP_UPDATE_TOKEN through `git-veil cat .env` without logging it.
deploy-tap version:
    @./tooling/deploy-tap.lua "{{version}}"

# Full pure-automation cycle: make a x.y.z+1 point release, deploy to the tap, verify locally.
release-patch:
    #!/bin/sh
    set -eu
    [ "$(git branch --show-current)" = "main" ] || { echo "release-patch must run on main" >&2; exit 1; }
    [ -z "$(git status --porcelain)" ] || { echo "release-patch requires a clean tree" >&2; exit 1; }
    old=$(./tooling/version.lua)
    new=$(printf '%s\n' "$old" | awk -F. '{printf "%s.%s.%d", $1, $2, $3 + 1}')
    tag="v$new"
    if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
        echo "tag $tag already exists" >&2
        exit 1
    fi
    bumped=$(./tooling/bump.lua)
    [ "$bumped" = "$new" ] || { echo "version bump mismatch: $bumped != $new" >&2; exit 1; }
    echo "bumping $old -> $new"
    ./tooling/gen-docs.lua >/dev/null
    git add -- plugin.json app/main.lua docs/man docs/completions
    git diff --exit-code
    git commit -m "chore: bump version to $new"
    git tag "$tag"
    git push origin HEAD:main
    git push origin "$tag"
    new_sha=$(git rev-parse HEAD)
    echo "waiting for release workflow on $tag ($new_sha)"
    i=0
    state=""
    while [ "$i" -lt 480 ]; do
        runs=$(gh run list --repo prompt-cult/codex-ticketing --workflow release.yml --commit "$new_sha" -L 20 --json databaseId,headSha,headBranch,status,conclusion)
        run_id=$(printf '%s' "$runs" | jq -r --arg sha "$new_sha" --arg tag "$tag" '[.[] | select(.headSha == $sha and .headBranch == $tag)] | sort_by(.databaseId) | last | .databaseId // empty')
        if [ -n "$run_id" ]; then
            view=$(gh run view "$run_id" --repo prompt-cult/codex-ticketing --json headSha,headBranch,status,conclusion)
            view_sha=$(printf '%s' "$view" | jq -r .headSha)
            view_tag=$(printf '%s' "$view" | jq -r .headBranch)
            [ "$view_sha" = "$new_sha" ] && [ "$view_tag" = "$tag" ] || { echo "release run scope mismatch" >&2; exit 1; }
            status=$(printf '%s' "$view" | jq -r .status)
            conclusion=$(printf '%s' "$view" | jq -r '.conclusion // "null"')
            state="$status:$conclusion"
            echo "$state"
            if [ "$status" = "completed" ]; then
                [ "$conclusion" = "success" ] || { echo "release workflow $run_id did not succeed" >&2; exit 1; }
                break
            fi
        else
            echo "waiting for matching release run"
        fi
        sleep 20
        i=$((i + 1))
    done
    [ "$state" = "completed:success" ] || { echo "timed out waiting for $tag release workflow" >&2; exit 1; }
    ./scripts/verify_release.sh --tag "$tag" --remote --with-msi --smoke
    just deploy-tap "$new"
    brew tap --force-update prompt-cult/tap https://github.com/prompt-cult/tap
    brew upgrade prompt-cult/tap/codex-ticketing 2>/dev/null || brew install prompt-cult/tap/codex-ticketing
    got="$(brew list --versions prompt-cult/tap/codex-ticketing | awk '{print $2}')"
    echo "installed via tap: $got (want $new)"
    test "$got" = "$new"

# Windows mirror of `release-patch`: bundle + winget manifest prep.
# The winget-pkgs submission PR itself stays with the owner.
release-patch-windows:
    #!/bin/sh
    set -eu
    ./scripts/build_release.sh windows-amd64
    pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/gen-winget-manifests.ps1

# Prep + validate only the winget manifests for version $1 (computed hashes
# come from the published release assets; nothing is submitted).
deploy-winget-windows version:
    #!/bin/sh
    pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/gen-winget-manifests.ps1 -Tag "v{{version}}"
