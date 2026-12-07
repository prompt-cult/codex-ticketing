-- Typed release tooling: deterministic package creation, release verification,
-- and LOCAL Homebrew tap deployment. Shell entry points are thin glue.
local cjson = require("cjson.safe")

local record M
   main: function(args: {string})
   preflight: function(tag: string)
   package: function(platform: string)
   verify: function(args: {string})
   deploy: function(version: string, generate_path: string | nil, asset_dir: string | nil)
end

local REPO = "prompt-cult/codex-ticketing"
local TAP_REPO = "prompt-cult/tap"
local FORMULA_PATH = "Formula/codex-ticketing.rb"
local MACOS_ASSET = "codex-ticketing-macos.tar.gz"
local PLATFORM_ASSETS: {string: string} = {
   macos = "lunet-macos.tar.gz",
   ["linux-amd64"] = "lunet-linux-amd64.tar.gz",
   ["linux-arm64"] = "lunet-linux-arm64.tar.gz",
   ["windows-amd64"] = "lunet-windows-amd64.zip",
}
local RELEASE_ASSETS: {string} = {
   "codex-ticketing-macos.tar.gz",
   "codex-ticketing-linux-amd64.tar.gz",
   "codex-ticketing-linux-arm64.tar.gz",
   "codex-ticketing-windows-amd64.zip",
}

local function trim(value: string): string
   return (value:match("^%s*(.-)%s*$") or value)
end

local function shell_quote(value: string): string
   return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function run(command: string)
   local status: any = os.execute(command)
   local rendered = tostring(status)
   if status == nil or status == false or (rendered ~= "0" and rendered ~= "true") then
      error("command failed: " .. command)
   end
end

local function command_output(command: string): string, boolean
   local pipe = io.popen(command .. " 2>/dev/null", "r")
   if pipe == nil then return "", false end
   local body = pipe:read("*a") or ""
   local ok = pipe:close()
   return body, ok == true
end

local function read_file(path: string): string
   local handle = assert(io.open(path, "rb"), "cannot open " .. path)
   local body = handle:read("*a") or ""
   handle:close()
   return body
end

local function write_file(path: string, body: string)
   local handle = assert(io.open(path, "wb"), "cannot write " .. path)
   handle:write(body)
   handle:close()
end

local function file_exists(path: string): boolean
   local handle = io.open(path, "rb")
   if handle == nil then return false end
   handle:close()
   return true
end

local function directory_exists(path: string): boolean
   local _, ok = command_output("test -d " .. shell_quote(path))
   return ok
end

local function executable_exists(path: string): boolean
   local _, ok = command_output("test -x " .. shell_quote(path))
   return ok
end

local function ensure_dir(path: string)
   run("mkdir -p " .. shell_quote(path))
end

local function remove_tree(path: string)
   run("rm -rf " .. shell_quote(path))
end

local function current_version(): string
   local decoded = cjson.decode(read_file("plugin.json"))
   if decoded == nil then error("plugin.json is not valid JSON") end
   local value = (decoded as {string: any})["version"]
   if type(value) ~= "string" then error("plugin.json has no string version") end
   return value as string
end

local function normalize_version(value: string): string
   local version = value:gsub("^v", "")
   local major, minor, patch = version:match("^(%d+)%.(%d+)%.(%d+)$")
   if major == nil or minor == nil or patch == nil then
      error("expected a stable semver version, got " .. value)
   end
   if (#major > 1 and major:sub(1, 1) == "0")
      or (#minor > 1 and minor:sub(1, 1) == "0")
      or (#patch > 1 and patch:sub(1, 1) == "0") then
      error("semver components must not have leading zeroes: " .. value)
   end
   return version
end

local function tag_version(tag: string): string
   if tag:sub(1, 1) ~= "v" then error("release tag must start with v: " .. tag) end
   return normalize_version(tag)
end

local function sha256(path: string): string
   local output, ok = command_output("shasum -a 256 " .. shell_quote(path))
   local digest = output:match("^([0-9a-fA-F]+)")
   if not ok or digest == nil or #digest ~= 64 then
      error("could not compute SHA-256 for " .. path)
   end
   return digest:lower()
end

local function checksum_name(asset: string): string
   local name = asset:match("([^/]+)$") or asset
   local stem = name:gsub("%.tar%.gz$", ""):gsub("%.zip$", "")
   if stem ~= name then return stem .. ".sha256" end
   return name .. ".sha256"
end

local function checksum_path(asset: string): string
   local directory = asset:match("^(.*)/") or "."
   return directory .. "/" .. checksum_name(asset)
end

local function verify_checksum(asset: string)
   local checksum = checksum_path(asset)
   if not file_exists(checksum) then error("missing checksum: " .. checksum) end
   local lines = {}
   for line in (read_file(checksum) .. "\n"):gmatch("(.-)\n") do
      if trim(line) ~= "" then lines[#lines + 1] = line end
   end
   if #lines ~= 1 then
      error("published checksum must contain exactly one line: " .. checksum)
   end
   local digest, name = lines[1]:match("^([0-9a-fA-F]+)%s+[*]?(.+)$")
   if digest == nil or #digest ~= 64 or name == nil then
      error("malformed published checksum: " .. checksum)
   end
   local expected_name = asset:match("([^/]+)$")
   if name ~= expected_name then
      error("published checksum names " .. name .. ", expected " .. (expected_name or ""))
   end
   local actual = sha256(asset)
   if actual ~= digest:lower() then
      error("SHA-256 mismatch for " .. asset .. ": published " .. digest .. ", computed " .. actual)
   end
end

local function fetch(url: string, destination: string)
   local token_env = os.getenv("GH_TOKEN") and "GH_TOKEN"
      or os.getenv("GITHUB_TOKEN") and "GITHUB_TOKEN"
      or nil
   local auth = token_env and (" -H \"Authorization: Bearer ${" .. token_env .. "}\"") or ""
   run("curl -fsSL --retry 3 --connect-timeout 15 --max-time 600"
      .. auth .. " " .. shell_quote(url) .. " -o " .. shell_quote(destination))
end

local function decode_json(path: string): {string: any}
   local decoded = cjson.decode(read_file(path))
   if decoded == nil then error("could not parse JSON: " .. path) end
   return decoded as {string: any}
end

local function runtime_digest(asset: string): string
   local lunet_version = os.getenv("LUNET_VERSION") or "v0.21.6"
   local metadata = ".tmp/dist/" .. asset .. ".release.json"
   fetch("https://api.github.com/repos/lua-lunet/lunet/releases/tags/" .. lunet_version, metadata)
   local release = decode_json(metadata)
   local assets = release["assets"] as {any}
   for _, value in ipairs(assets) do
      local candidate = value as {string: any}
      if candidate["name"] == asset then
         local digest = candidate["digest"] as string
         local expected = digest:match("^sha256:([0-9a-fA-F]+)$")
         if expected == nil or #expected ~= 64 then
            error("no valid sha256 digest published for " .. asset)
         end
         os.remove(metadata)
         return expected:lower()
      end
   end
   error("asset " .. asset .. " not in Lunet release " .. lunet_version)
end

local unix_wrapper = [[#!/usr/bin/env sh
set -eu
ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
case "${1:-}" in
  --version | -V)
    printf 'codex-ticketing v@VERSION@\n'
    exit 0
    ;;
  --help | -h)
    cat <<'HELP'
Usage: codex-ticketing [--version|--help]
       codex-ticketing serve [status|start|stop|restart] [--repo-local]
       codex-ticketing launchagent [install|upgrade|status|uninstall|render]
       codex-ticketing [server arguments]
HELP
    exit 0
    ;;
  serve)
    shift
    exec "$ROOT/skills/codex-ticketing/serve.sh" "$@"
    ;;
  launchagent)
    shift
    exec "$ROOT/scripts/launchagent.sh" "$@"
    ;;
  *)
    exec "$ROOT/run.sh" "$@"
    ;;
esac
]]

local windows_launcher = [[@echo off
set INVOKED=%CD%
cd /d "%~dp0"
if not defined PORT set PORT=8099
if not defined HOST set HOST=127.0.0.1
rem Database location is resolved by app\main.lua:
rem   TICKETS_DB env   - exact path (wins over everything)
rem   --repo-local     - <git repo root>\.ticketing\tickets.db
rem   default          - %USERPROFILE%\.codex\ticketing\tickets.db (shared)
if defined TICKETS_DB goto :run
for %%a in (%*) do if /i "%%~a"=="--repo-local" goto :repolocal
goto :run
:repolocal
for /f "delims=" %%i in ('git -C "%INVOKED%" rev-parse --show-toplevel 2^>nul') do set TICKETS_DB=%%i\.ticketing\tickets.db
if not defined TICKETS_DB set TICKETS_DB=%INVOKED%\.ticketing\tickets.db
:run
lunet-run.exe app\main.lua %*
]]

local windows_wrapper = [[@echo off
setlocal
if /i "%~1"=="--version" (
  echo codex-ticketing v@VERSION@
  exit /b 0
)
if /i "%~1"=="-V" (
  echo codex-ticketing v@VERSION@
  exit /b 0
)
if /i "%~1"=="--help" (
  echo Usage: codex-ticketing [--version^|--help]
  echo        codex-ticketing [server arguments]
  exit /b 0
)
if /i "%~1"=="-h" (
  echo Usage: codex-ticketing [--version^|--help]
  echo        codex-ticketing [server arguments]
  exit /b 0
)
pushd "%~dp0"
call run.cmd %*
set "RC=%ERRORLEVEL%"
popd
exit /b %RC%
]]

local function write_wrapper(path: string, body: string, version: string)
   write_file(path, (body:gsub("@VERSION@", version)))
end

local function deterministic_archive(work: string, output: string, platform: string)
   local root = trim((command_output("pwd")))
   local absolute_work = root .. "/" .. work
   local absolute_output = root .. "/" .. output
   local list = ".tmp/release-files-" .. platform .. ".txt"
   local absolute_list = root .. "/" .. list
   run("find " .. shell_quote(absolute_work) .. " -exec env TZ=UTC touch -h -t 197001010000 {} +")
   run("(cd " .. shell_quote(absolute_work) .. " && find . -mindepth 1 -print "
      .. "| sed 's|^\\./||' | LC_ALL=C sort) > " .. shell_quote(absolute_list))
   if platform == "windows-amd64" then
      run("(cd " .. shell_quote(absolute_work) .. " && TZ=UTC zip -X -9 -q -y "
         .. shell_quote(absolute_output) .. " -@ < " .. shell_quote(absolute_list) .. ")")
   else
      local tar_path = output .. ".tar"
      local absolute_tar = root .. "/" .. tar_path
      local version_output = command_output("tar --version")
      local gnu_tar = version_output:find("GNU tar", 1, true) ~= nil
      if gnu_tar then
         run("tar --sort=name --owner=0 --group=0 --numeric-owner --format=ustar "
            .. "--mtime='UTC 1970-01-01' --no-recursion -cf " .. shell_quote(absolute_tar)
            .. " -C " .. shell_quote(absolute_work) .. " -T " .. shell_quote(absolute_list))
      else
         run("tar --format ustar --uid 0 --gid 0 --uname '' --gname '' --no-recursion -cf "
            .. shell_quote(absolute_tar) .. " -C " .. shell_quote(absolute_work)
            .. " -T " .. shell_quote(absolute_list))
      end
      run("gzip -n -9 -c " .. shell_quote(absolute_tar) .. " > " .. shell_quote(absolute_output))
      os.remove(absolute_tar)
   end
   os.remove(absolute_list)
end

function M.preflight(tag: string)
   local version = tag_version(tag)
   if current_version() ~= version then
      error("plugin.json version does not match " .. tag)
   end
   local main = read_file("app/main.lua")
   local embedded = main:match('local%s+SERVER_VERSION%s*=%s*"([^"]+)"')
   if embedded ~= version then
      error("app/main.lua SERVER_VERSION does not match " .. tag)
   end
   local head = trim((command_output("git rev-parse HEAD")))
   local tagged = trim((command_output("git rev-parse " .. shell_quote(tag) .. "^{commit}")))
   if head == "" or head ~= tagged then
      error("checked-out commit does not match " .. tag)
   end
   local status = trim((command_output("git status --porcelain")))
   if status ~= "" then error("release requires a clean tree") end
   run("git merge-base --is-ancestor HEAD origin/main")
   print("[release] preflight passed for " .. tag)
end

function M.package(platform: string)
   local asset = PLATFORM_ASSETS[platform]
   if asset == nil then error("unknown platform: " .. platform) end
   local version = normalize_version(current_version())
   local lunet_version = os.getenv("LUNET_VERSION") or "v0.21.6"
   local dist = ".tmp/dist"
   local work = dist .. "/stage-" .. platform
   local archive = dist .. "/" .. asset
   ensure_dir(dist)

   local expected = os.getenv("LUNET_EXPECTED_SHA256") or ""
   if expected == "" then
      if (os.getenv("RELEASE_OFFLINE") or "0") == "1" then
         error("RELEASE_OFFLINE=1 requires LUNET_EXPECTED_SHA256 for " .. asset)
      end
      if not file_exists(archive) then
         fetch("https://github.com/lua-lunet/lunet/releases/download/" .. lunet_version .. "/" .. asset, archive)
      end
      expected = runtime_digest(asset)
   end
   if not expected:match("^[0-9a-fA-F]+$") or #expected ~= 64 then
      error("invalid expected SHA-256 for " .. asset)
   end
   if not file_exists(archive) then error("missing cached runtime archive: " .. archive) end
   local actual = sha256(archive)
   if actual ~= expected:lower() then
      error("SHA-256 mismatch for " .. asset .. ": expected " .. expected .. ", computed " .. actual)
   end
   print("[release] runtime digest verified for " .. asset)

   remove_tree(work)
   ensure_dir(work)
   if platform == "windows-amd64" then
      run("unzip -q " .. shell_quote(archive) .. " -d " .. shell_quote(work))
   else
      run("tar -xzf " .. shell_quote(archive) .. " -C " .. shell_quote(work))
   end
   run("find " .. shell_quote(work) .. " -maxdepth 1 \\( -name '*.md' -o -name 'types' \\) "
      .. "! -name 'README.md' ! -name 'README-CN.md' -exec rm -rf {} +")
   run("cp -R app " .. shell_quote(work .. "/app"))
   run("cp plugin.json mcp.json run.sh README.md README-CN.md LICENSE-MIT LICENSE-APACHE "
      .. "THIRD_PARTY.md " .. shell_quote(work) .. "/")
   run("cp -R skills " .. shell_quote(work .. "/skills"))
   if directory_exists("windows") then
      run("cp -R windows " .. shell_quote(work .. "/windows"))
   end
   ensure_dir(work .. "/scripts")
   ensure_dir(work .. "/.agents/plugins")
   run("cp scripts/launchagent.sh " .. shell_quote(work .. "/scripts/launchagent.sh"))
   run("cp .agents/plugins/marketplace.json " .. shell_quote(work .. "/.agents/plugins/marketplace.json"))
   run("cp test/test_mcp_flow.sh " .. shell_quote(work .. "/test_mcp_flow.sh"))
   write_wrapper(work .. "/codex-ticketing", unix_wrapper, version)
   if platform == "windows-amd64" then
      write_file(work .. "/run.cmd", windows_launcher)
      write_wrapper(work .. "/codex-ticketing.cmd", windows_wrapper, version)
   end
   run("find " .. shell_quote(work) .. " -name '*.lua' -exec chmod 644 {} +")
   run("chmod 755 " .. shell_quote(work .. "/run.sh") .. " "
      .. shell_quote(work .. "/codex-ticketing") .. " "
      .. shell_quote(work .. "/test_mcp_flow.sh") .. " "
      .. shell_quote(work .. "/skills/codex-ticketing/serve.sh") .. " "
      .. shell_quote(work .. "/scripts/launchagent.sh"))

   local stem = dist .. "/codex-ticketing-" .. platform
   local output = stem .. (platform == "windows-amd64" and ".zip" or ".tar.gz")
   os.remove(output)
   os.remove(stem .. ".sha256")
   deterministic_archive(work, output, platform)
   local digest = sha256(output)
   write_file(stem .. ".sha256", digest .. "  " .. output:match("([^/]+)$"))
   print("[release] built " .. output)
end

local function archive_entries(asset: string): {string}
   local command = "tar -tzf " .. shell_quote(asset)
   if asset:sub(-4) == ".zip" then
      command = "unzip -Z1 " .. shell_quote(asset)
   end
   local output, ok = command_output(command)
   if not ok then error("could not list archive: " .. asset) end
   local entries: {string} = {}
   for line in output:gmatch("[^\r\n]+") do
      local name = line:gsub("^%./", "")
      local checked = name:gsub("\\", "/")
      if checked:sub(1, 1) == "/" or checked:match("^%a:/") or checked == ".."
         or checked:find("/../", 1, true) or checked:sub(-3) == "/.." then
         error("unsafe path in " .. asset .. ": " .. line)
      end
      entries[#entries + 1] = name
   end
   return entries
end

local function extract_archive(asset: string, destination: string)
   ensure_dir(destination)
   if asset:sub(-4) == ".zip" then
      run("unzip -q " .. shell_quote(asset) .. " -d " .. shell_quote(destination))
   else
      run("tar -xzf " .. shell_quote(asset) .. " -C " .. shell_quote(destination))
   end
end

local function inspect_archive(asset: string, destination: string, version: string, windows: boolean)
   archive_entries(asset)
   extract_archive(asset, destination)
   local required: {string} = {
      "app/main.lua", "plugin.json", "mcp.json", "README.md", "README-CN.md",
      "LICENSE-MIT", "LICENSE-APACHE", "THIRD_PARTY.md",
      "skills/codex-ticketing/serve.sh", "scripts/launchagent.sh",
      ".agents/plugins/marketplace.json", "test_mcp_flow.sh",
   }
   if windows then
      required[#required + 1] = "run.cmd"
      required[#required + 1] = "codex-ticketing.cmd"
      required[#required + 1] = "lunet-run.exe"
   else
      required[#required + 1] = "run.sh"
      required[#required + 1] = "codex-ticketing"
      required[#required + 1] = "lunet-run"
   end
   for _, name in ipairs(required) do
      if not file_exists(destination .. "/" .. name) then
         error(asset .. ": missing required file " .. name)
      end
   end
   if not directory_exists(destination .. "/lunet") then
      error(asset .. ": missing lunet/ runtime tree")
   end
   if not windows then
      for _, name in ipairs({"run.sh", "codex-ticketing", "skills/codex-ticketing/serve.sh", "scripts/launchagent.sh"}) do
         if not executable_exists(destination .. "/" .. name) then
            error(asset .. ": required launcher is not executable: " .. name)
         end
      end
   end
   local plugin = decode_json(destination .. "/plugin.json")
   if plugin["version"] ~= version then
      error(asset .. ": plugin.json version does not match " .. version)
   end
   local main = read_file(destination .. "/app/main.lua")
   local embedded = main:match('local%s+SERVER_VERSION%s*=%s*"([^"]+)"')
   if embedded ~= version then
      error(asset .. ": embedded SERVER_VERSION does not match " .. version)
   end
   local wrapper_name = windows and "codex-ticketing.cmd" or "codex-ticketing"
   local wrapper = read_file(destination .. "/" .. wrapper_name)
   if not wrapper:find("codex-ticketing v" .. version, 1, true) then
      error(asset .. ": portable wrapper has the wrong embedded version")
   end
   print("[verify] " .. asset:match("([^/]+)$") .. ": checksum, payload, and version OK")
end

local function verify_asset_directory(asset_dir: string, version: string, with_msi: boolean, with_nsis: boolean)
   for _, name in ipairs(RELEASE_ASSETS) do
      local asset = asset_dir .. "/" .. name
      if not file_exists(asset) then error("missing release asset: " .. asset) end
      verify_checksum(asset)
      inspect_archive(asset, ".tmp/release-inspect/" .. name, version, name:sub(-4) == ".zip")
   end
   if with_msi then
      local msi = asset_dir .. "/codex-ticketing-" .. version .. "-windows-x86_64.msi"
      if not file_exists(msi) then error("missing MSI asset: " .. msi) end
      verify_checksum(msi)
      print("[verify] " .. msi:match("([^/]+)$") .. ": checksum OK")
   end
   if with_nsis then
      local nsis = asset_dir .. "/codex-ticketing-" .. version .. "-windows-x86_64-setup.exe"
      if not file_exists(nsis) then error("missing NSIS asset: " .. nsis) end
      verify_checksum(nsis)
      print("[verify] " .. nsis:match("([^/]+)$") .. ": checksum OK")
   end
end

local function smoke_host_archive(asset_dir: string, version: string, work: string): string
   local system = command_output("uname -s")
   local machine = command_output("uname -m")
   local archive = "codex-ticketing-macos.tar.gz"
   if trim(system) == "Linux" then
      if trim(machine) == "x86_64" or trim(machine) == "amd64" then
         archive = "codex-ticketing-linux-amd64.tar.gz"
      elseif trim(machine) == "aarch64" or trim(machine) == "arm64" then
         archive = "codex-ticketing-linux-arm64.tar.gz"
      else
         error("no host release archive for " .. trim(system) .. "-" .. trim(machine))
      end
   elseif trim(system) ~= "Darwin" then
      error("no host release archive for " .. trim(system) .. "-" .. trim(machine))
   end
   local destination = work .. "/smoke"
   extract_archive(asset_dir .. "/" .. archive, destination)
   local port = tostring(20000 + os.time() % 10000)
   local log = destination .. "/server.log"
   local launch = "TICKETS_DB=" .. shell_quote(destination .. "/tickets.db")
      .. " PORT=" .. port .. " HOST=127.0.0.1 " .. shell_quote(destination .. "/run.sh")
      .. " > " .. shell_quote(log) .. " 2>&1 & echo $!"
   local output, ok = command_output(launch)
   local pid = trim(output)
   if not ok or not pid:match("^%d+$") then error("could not start host archive") end
   local health = ""
   for _ = 1, 30 do
      health = command_output("curl -fsSL --max-time 2 " .. shell_quote("http://127.0.0.1:" .. port .. "/"))
      if trim(health) ~= "" then break end
      local _, alive = command_output("kill -0 " .. pid)
      if not alive then break end
      os.execute("sleep 1")
   end
   local decoded = cjson.decode(health)
   if decoded == nil then
      os.execute("kill " .. pid .. " 2>/dev/null || true")
      error("host archive did not become healthy; see " .. log)
   end
   local info = decoded as {string: any}
   os.execute("kill " .. pid .. " 2>/dev/null || true")
   if info["version"] ~= version then
      error("host archive health endpoint reported the wrong version")
   end
   print("[verify] host archive health endpoint reports " .. version)
   return pid
end

local function verify_impl(args: {string}, work: string)
   local tag = ""
   local asset_dir = ".tmp/dist"
   local remote = false
   local smoke = false
   local with_msi = false
   local with_nsis = false
   local index = 1
   while index <= #args do
      local argument = args[index]
      if argument == "--tag" then
         tag = args[index + 1] or ""
         index = index + 2
      elseif argument == "--asset-dir" then
         asset_dir = args[index + 1] or ""
         index = index + 2
      elseif argument == "--remote" then
         remote = true
         index = index + 1
      elseif argument == "--smoke" then
         smoke = true
         index = index + 1
      elseif argument == "--with-msi" then
         with_msi = true
         index = index + 1
      elseif argument == "--with-nsis" then
         with_nsis = true
         index = index + 1
      elseif argument == "--help" or argument == "-h" then
         print("usage: verify_release.sh --tag vX.Y.Z [--asset-dir DIR] [--remote] [--with-msi] [--with-nsis] [--smoke]")
         return
      else
         error("unknown verifier argument: " .. argument)
      end
   end
   if tag == "" then error("--tag is required") end
   local version = tag_version(tag)
   if remote then
      asset_dir = work .. "/assets"
      ensure_dir(asset_dir)
      local api = "https://api.github.com/repos/" .. REPO .. "/releases/tags/" .. tag
      local metadata = work .. "/release.json"
      fetch(api, metadata)
      local release = decode_json(metadata)
      if release["draft"] ~= false then error("release is still a draft") end
      if release["tag_name"] ~= tag then error("release tag does not match " .. tag) end
      local base = "https://github.com/" .. REPO .. "/releases/download/" .. tag .. "/"
      for _, name in ipairs(RELEASE_ASSETS) do
         fetch(base .. name, asset_dir .. "/" .. name)
         fetch(base .. checksum_name(name), checksum_path(asset_dir .. "/" .. name))
      end
      if with_msi then
         local msi = "codex-ticketing-" .. version .. "-windows-x86_64.msi"
         fetch(base .. msi, asset_dir .. "/" .. msi)
         fetch(base .. checksum_name(msi), checksum_path(asset_dir .. "/" .. msi))
      end
      if with_nsis then
         local nsis = "codex-ticketing-" .. version .. "-windows-x86_64-setup.exe"
         fetch(base .. nsis, asset_dir .. "/" .. nsis)
         fetch(base .. checksum_name(nsis), checksum_path(asset_dir .. "/" .. nsis))
      end
   end
   if not directory_exists(asset_dir) then error("asset directory not found: " .. asset_dir) end
   remove_tree(".tmp/release-inspect")
   verify_asset_directory(asset_dir, version, with_msi, with_nsis)
   if smoke then smoke_host_archive(asset_dir, version, work) end
   print("[verify] release verification passed for " .. tag)
end

function M.verify(args: {string})
   ensure_dir(".tmp")
   local work = ".tmp/release-verify-" .. tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999))
   ensure_dir(work)
   local results: {any} = {pcall(verify_impl, args, work)}
   local ok = results[1] as boolean
   remove_tree(work)
   remove_tree(".tmp/release-inspect")
   if not ok then error(results[2]) end
end

local function fetch_published_release(version: string, work: string)
   local tag = "v" .. version
   local metadata = work .. "/release.json"
   fetch("https://api.github.com/repos/" .. REPO .. "/releases/tags/" .. tag, metadata)
   local release = decode_json(metadata)
   if release["draft"] ~= false then error("release " .. tag .. " is still a draft") end
   if release["tag_name"] ~= tag then error("release tag does not match " .. tag) end
   local published_assets = release["assets"] as {any}
   local found_asset = false
   local found_checksum = false
   for _, value in ipairs(published_assets) do
      local asset = value as {string: any}
      if asset["name"] == MACOS_ASSET then found_asset = true end
      if asset["name"] == checksum_name(MACOS_ASSET) then found_checksum = true end
   end
   if not found_asset or not found_checksum then
      error("release " .. tag .. " is missing the macOS archive or its checksum")
   end
end

local function formula(version: string, digest: string): string
   local body = ([[# frozen_string_literal: true

class CodexTicketing < Formula
  desc "Tickets for your agents: immutable bodies, append-only comments, one shared SQLite DB"
  homepage "https://prompt-cult.github.io/codex-ticketing/"
  license any_of: ["MIT", "Apache-2.0"]

  depends_on :macos
  depends_on arch: :arm64

  url "https://github.com/prompt-cult/codex-ticketing/releases/download/v@VERSION@/codex-ticketing-macos.tar.gz"
  sha256 "@SHA256@"

  def install
    libexec.install Dir["*"], ".agents"
    (bin/"codex-ticketing-serve").write_env_script libexec/"skills/codex-ticketing/serve.sh"
    (bin/"codex-ticketing-launchagent").write_env_script libexec/"scripts/launchagent.sh"
    (bin/"codex-ticketing").write_env_script libexec/"codex-ticketing"
  end

  test do
    require "json"
    assert_equal version.to_s, JSON.parse((libexec/"plugin.json").read)["version"]
    assert_predicate libexec/".agents/plugins/marketplace.json", :exist?
    assert_match "serve.sh", shell_output("#{bin}/codex-ticketing-serve --help")
    assert_match "launchagent.sh", shell_output("#{bin}/codex-ticketing-launchagent --help")
    assert_match "codex-ticketing v#{version}", shell_output("#{bin}/codex-ticketing --version")
  end
end
]]):gsub("@VERSION@", version):gsub("@SHA256@", digest)
   return body
end

local function token_helper(work: string): string
   local path = work .. "/tap-token.sh"
   local decrypted = work .. "/decrypted.env"
   write_file(path, "#!/bin/sh\n"
      .. "set -eu\n"
      .. "umask 077\n"
      .. "decrypted=" .. shell_quote(decrypted) .. "\n"
      .. "trap 'rm -f \"$decrypted\"' EXIT HUP INT TERM\n"
      .. "git-veil cat .env > \"$decrypted\"\n"
      .. "set -a\n"
      .. ". \"$decrypted\"\n"
      .. "set +a\n"
      .. ": \"${TAP_UPDATE_TOKEN:?TAP_UPDATE_TOKEN is missing from .env}\"\n"
      .. "GH_TOKEN=$TAP_UPDATE_TOKEN\n"
      .. "export GH_TOKEN\n")
   run("chmod 700 " .. shell_quote(path))
   return path
end

local function current_formula_sha(helper: string, sha_path: string)
   local command = "if sha=$(. " .. shell_quote(helper)
      .. "; gh api repos/" .. TAP_REPO .. "/contents/" .. FORMULA_PATH
      .. " --jq .sha 2>/dev/null); then printf '%s' \"$sha\" > "
      .. shell_quote(sha_path) .. "; else : > " .. shell_quote(sha_path) .. "; fi"
   run(command)
end

function M.deploy(version: string, generate_path: string | nil, asset_dir: string | nil)
   version = normalize_version(version)
   local work = ".tmp/tap/v" .. version
   ensure_dir(work)
   local assets = asset_dir or work
   ensure_dir(assets)
   local asset = assets .. "/" .. MACOS_ASSET
   if asset_dir == nil then
      fetch_published_release(version, work)
      local base = "https://github.com/" .. REPO .. "/releases/download/v" .. version .. "/"
      fetch(base .. MACOS_ASSET, asset)
      fetch(base .. checksum_name(MACOS_ASSET), checksum_path(asset))
   end
   verify_checksum(asset)
   local generated = work .. "/codex-ticketing.rb"
   write_file(generated, formula(version, sha256(asset)))
   if generate_path ~= nil then
      write_file(generate_path, read_file(generated))
      print("formula: " .. generate_path)
      return
   end
   if asset_dir ~= nil then
      error("--asset-dir is only valid with --generate; deploy always downloads the published asset")
   end
   local helper = token_helper(work)
   local sha_path = work .. "/formula.sha"
   current_formula_sha(helper, sha_path)
   local sha = trim(read_file(sha_path))
   local encoded, ok = command_output("base64 < " .. shell_quote(generated) .. " | tr -d '\\n'")
   if not ok then error("could not base64-encode the formula") end
   local payload: {string: any} = {
      message = "feat: codex-ticketing " .. version .. " (automated)",
      content = encoded,
   }
   if sha ~= "" then payload["sha"] = sha end
   local payload_path = work .. "/tap-payload.json"
   write_file(payload_path, cjson.encode(payload))
   run(". " .. shell_quote(helper) .. "; gh api -X PUT repos/" .. TAP_REPO
      .. "/contents/" .. FORMULA_PATH .. " --input " .. shell_quote(payload_path)
      .. " --jq .commit.sha")
   os.remove(helper)
   os.remove(work .. "/decrypted.env")
   os.remove(payload_path)
end

local function slice(args: {string}, first: integer): {string}
   local result: {string} = {}
   for index = first, #args do result[#result + 1] = args[index] end
   return result
end

function M.main(args: {string})
   local command = args[1] or ""
   if command == "preflight" then
      if args[2] == nil then error("usage: deploy-tap.lua preflight <tag>") end
      M.preflight(args[2])
   elseif command == "package" then
      if args[2] == nil then error("usage: deploy-tap.lua package <platform>") end
      M.package(args[2])
   elseif command == "verify" then
      M.verify(slice(args, 2))
   elseif command == "--help" or command == "-h" then
      print("usage: deploy-tap.lua preflight <tag>")
      print("       deploy-tap.lua package <platform>")
      print("       deploy-tap.lua verify --tag vX.Y.Z [--asset-dir DIR] [--remote] [--with-msi] [--with-nsis] [--smoke]")
      print("       deploy-tap.lua <version> [--generate FORMULA_PATH] [--asset-dir DIR]")
   elseif command ~= "" then
      local version = command
      local generate_path: string | nil = nil
      local asset_dir: string | nil = nil
      local index = 2
      while index <= #args do
         if args[index] == "--generate" then
            generate_path = args[index + 1]
            if generate_path == nil then error("--generate needs a path") end
            index = index + 2
         elseif args[index] == "--asset-dir" then
            asset_dir = args[index + 1]
            if asset_dir == nil then error("--asset-dir needs a path") end
            index = index + 2
         else
            error("unknown argument: " .. args[index])
         end
      end
      M.deploy(version, generate_path, asset_dir)
   else
      error("a command or version is required")
   end
end

return M
