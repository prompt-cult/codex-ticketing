# codex-ticketing release cycle automation.
# The GitHub Releases build (release.yml on tag push) is unchanged.
# This automates the rest: bump -> tag -> push -> wait for release -> tap update -> local verify.
# Tooling logic is typed Teal under tooling/ (see tooling/bootstrap.lua).

# macOS/brew tap deployment notes:
#   brew tap prompt-cult/tap https://github.com/prompt-cult/tap
#   brew install prompt-cult/tap/codex-ticketing

current := `./tooling/version.lua`

# Install the toolchain so a fresh clone works: mise tools + Teal for the LuaJIT 5.1 ABI.
init:
    @command -v luarocks >/dev/null 2>&1 || { echo "ERROR: install luarocks (brew install luarocks)"; exit 1; }
    @luarocks --lua-version=5.1 list tl 2>/dev/null | grep -q "^tl$$" \
        || luarocks --lua-version=5.1 install tl
    @echo "tl (Teal, LuaJIT 5.1 ABI): OK"

# Type-check every tooling module.
check:
    #!/bin/sh
    eval "$(luarocks --lua-version=5.1 path)" || exit 1
    LUA_PATH="tooling/?.tl;$LUA_PATH" tl check -I tooling/types tooling/*.tl

# Regenerate the committed man page + shell completions (carry the version).
gen-docs:
    @./tooling/gen-docs.lua

build:
    @make build

test: build
    @make test

# Full MCP flow test against a running server (default :8099).
test-mcp:
    @./test/test_mcp_flow.sh 8099

ui-init:
    @make ui-init

ui-check:
    @make ui-check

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

# Push the tap formula for version $1 (computes sha256 from the published release assets).
deploy-tap version:
    #!/bin/sh
    V="{{version}}"
    sha() { curl -sL "https://github.com/prompt-cult/codex-ticketing/releases/download/v${V}/$1" | shasum -a 256 | cut -d' ' -f1; }
    MACOS=$(sha codex-ticketing-macos.tar.gz); LINUX=$(sha codex-ticketing-linux-amd64.tar.gz)
    ARM64=$(sha codex-ticketing-linux-arm64.tar.gz)
    SHA=$(gh api repos/prompt-cult/tap/contents/Formula/codex-ticketing.rb -q .sha 2>/dev/null || echo "")
    [ -n "$SHA" ] && SHA_JSON=",\"sha\":\"$SHA\"" || SHA_JSON=""
    mkdir -p .tmp
    cat > .tmp/codex-ticketing-formula.rb <<EOF
    # typed: false
    # frozen_string_literal: true

    class CodexTicketing < Formula
      desc "Tickets for your agents: immutable bodies, append-only comments, one shared SQLite DB"
      homepage "https://prompt-cult.github.io/codex-ticketing/"
      license any_of: ["MIT", "Apache-2.0"]

      on_macos do
        url "https://github.com/prompt-cult/codex-ticketing/releases/download/v${V}/codex-ticketing-macos.tar.gz"
        sha256 "${MACOS}"
      end
      on_linux do
        on_arm do
          url "https://github.com/prompt-cult/codex-ticketing/releases/download/v${V}/codex-ticketing-linux-arm64.tar.gz"
          sha256 "${ARM64}"
        end
        on_intel do
          url "https://github.com/prompt-cult/codex-ticketing/releases/download/v${V}/codex-ticketing-linux-amd64.tar.gz"
          sha256 "${LINUX}"
        end
      end

      def install
        libexec.install Dir["*"]
        bin.write_jar_script libexec/"run.sh", "codex-ticketing-serve"
      end

      test do
        assert_match version.to_s, shell_output("\#{bin}/codex-ticketing-serve status || true")
      end
    end
    EOF
    jq -n --arg m "feat: codex-ticketing ${V} (automated)" \
       --arg c "$(base64 < .tmp/codex-ticketing-formula.rb)" \
       --arg s "$SHA" \
       '{message:$m, content:$c, sha:$s}' > .tmp/tap-payload.json
    gh api -X PUT repos/prompt-cult/tap/contents/Formula/codex-ticketing.rb --input .tmp/tap-payload.json -q .commit.sha

# Full pure-automation cycle: make a x.y.z+1 point release, deploy to the tap, verify locally.
release-patch:
    #!/bin/sh
    set -eu
    old=$(./tooling/version.lua)
    new=$(./tooling/bump.lua)
    echo "bumping $old -> $new"
    sed -i '' "s/SERVER_VERSION = \"$old\"/SERVER_VERSION = \"$new\"/" app/main.lua
    ./tooling/gen-docs.lua >/dev/null
    git add plugin.json app/main.lua docs/man docs/completions
    git commit -m "chore: bump version to $new"
    git tag "v$new"
    git push origin HEAD:main
    git push origin "v$new"
    echo "waiting for release workflow on v$new"
    i=0
    while [ $i -lt 60 ]; do
      state=$(gh run list --repo prompt-cult/codex-ticketing --workflow release.yml -L 1 --json status,conclusion -q '.[0] | .status + ":" + (.conclusion // "null")')
      echo "$state"
      case "$state" in *completed:success*) break;; esac
      sleep 20
      i=$((i+1))
    done
    just deploy-tap "$new"
    brew tap prompt-cult/tap https://github.com/prompt-cult/tap >/dev/null 2>&1 || true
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
