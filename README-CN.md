# codex-ticketing

为 Codex 代理提供工单（ticket）系统：一个插件，包裹一个基于
[Lunet](https://github.com/lua-lunet/lunet) 运行时的 MCP 服务器
（Streamable HTTP + 兼容 SSE），暴露工单工具。工单是**不可变记录，
附加只读评论流；status 和所有者字段仅可通过受限操作变更。**

语义镜像 [opencode-ticketing](https://github.com/prompt-cult/opencode-ticketing)
v2.2.5-46f95db，适配 Codex 基于 MCP 的插件模型。

## 工具

| 工具 | 用途 |
|---|---|
| `ticket_add` | 创建工单（正文只写一次）；显式 `session_id` 所有者，可选 `type` |
| `ticket_get` | 读取工单及评论 |
| `ticket_list` | 按 `session_id`/`status`/`type`/`types` 或 `all=true` 过滤 |
| `ticket_comment` | 追加简短 go/no-go 备注（≤1000 字符） |
| `ticket_status` | 设置状态；所有者授权（`pending\|in_progress\|completed\|cancelled\|superseded`） |
| `ticket_adopt` | 仅当 `from_session_id` 与当前所有者匹配时，原子转移票据所有权 |
| `ticket_rules` | 被委托者（delegatee）须知 |
| `ticket_help` | 完整契约 |
| `ticket_session_id` | 返回你的会话 ID |

类型：`unknown|task|bug|feature|chore|milestone`（默认 `unknown`）。
错误为 `{code, message, corrected_call?}` —— 重发 `corrected_call` 即可一次恢复。

## 架构

- `app/main.lua` — MCP 服务器（传输改编自 `lua-lunet/lunet-mcp`
  tag v0.21.0-issue026；MCP 2025-03-26 Streamable HTTP + 2024-11-05 SSE）。
- `app/store.lua` — SQLite 工单存储（`lunet.sqlite3`，WAL，独立库）。
- `app/ui.lua` — 紧凑的会话待办 UI：`GET /ui/<session_id>/`（单会话）或
  `/ui/`（全部会话），并提供持久化的会话内显示顺序；浏览器侧按 RFC 8927
  JTD schema 校验工单与评论，生成器位于 `app/web/generated/`。
- `.lunet/$(LUNET_VERSION)/` — 固定的 Lunet 运行时（下载所得，不入库）。
- `plugin.json` / `mcp.json` / `skills/` / `.agents/plugins/marketplace.json`
  — Codex 插件打包。

## 依赖

- macOS arm64、Linux amd64/arm64 或 Windows amd64（自动获取匹配平台的 Lunet
  运行时归档）。
- 需要 `lua` 或 `luajit`（用于 fetcher）。
- 浏览器边界工具需要 Node.js 22 与 npm。
- 现有 SQLite fixture 与 JSON 测试助手需要 Python 3。
- 插件流程需要 Codex CLI 0.169.0+。
- 本地 Homebrew tap 部署需要 `git-veil`。

## 构建与运行

```sh
just build          # 下载固定 Lunet 运行时与 types
./run.sh            # :8099 启动 MCP 服务器（PORT/HOST/TICKETS_DB 环境变量）
```

### 开发工具

非平凡的构建、发布、测试与部署工具使用 `tooling/` 下的 Teal；规则见
[`AGENTS.md`](AGENTS.md)。初始化与校验：

```sh
just init
just check
just gen-docs
```

### macOS 用户级全局安装

```sh
./scripts/install_global.sh
codex-ticketing-serve status
codex-ticketing-launchagent install
codex-ticketing-launchagent status
```

安装目录为 `~/.local/share/codex-ticketing/<version>/`，命令位于
`~/.local/bin/`。LaunchAgent 与 PID 包装器不能同时管理同一个服务；安装
LaunchAgent 前先停止 `serve.sh` 管理的实例。运维手册见
[`docs/src/index.md`](docs/src/index.md)。

也可通过 Homebrew 安装打包版本：

```sh
brew install prompt-cult/tap/codex-ticketing
codex-ticketing-serve status
```

在 Windows 上，请参阅 [`windows/README.md`](windows/README.md) 中的原生
生命周期脚本。它们无需 Unix shell 即可管理内置 Lunet 运行时、回环服务、
PID 文件、日志和新的 SQLite 数据库。

### 票据数据库位置

优先级从高到低：

| 模式 | 位置 |
|---|---|
| `TICKETS_DB` 环境变量 | 指定的确切路径（启动时自动创建父目录） |
| `--repo-local` 标志 | `<git 仓库根>/.ticketing/tickets.db`（启动时自动创建） |
| 默认 | `~/.codex/ticketing/tickets.db` — 所有会话与仓库共享一个票据数据库；目录在启动时自动创建 |

默认是共享数据库：同机上的所有 Codex 代理看到同一份 SQLite 票据库。传
`--repo-local` 可让某次运行按仓库隔离（取最近的 git 仓库根下的
`.ticketing/`，仓库外则退回当前目录）。不迁移旧数据：`.lunet/tickets.db`
留在原地 — 用 `TICKETS_DB` 指向旧文件即可读取。

服务 `codex-ticketing` 时设 `PORT=8099`（与 `mcp.json` 一致）。

## 测试

```sh
just init           # 安装 LuaJIT 5.1 ABI 的 Teal、lua-cjson 与 LuaSocket
just ui-init        # 安装固定的 validator 生成器与 JS 检查依赖
just test           # 完整隔离测试：UI、迁移与 MCP 流程
just ui-check       # 生成文件漂移、浏览器边界测试与 JSDoc 类型检查
just test-mcp       # 仅在随机端口的隔离服务器上运行 MCP 流程
```

插件使用端口 `8099`。在浏览器打开
`http://127.0.0.1:8099/ui/SESSION_ID/` 查看某个会话，打开 `/ui/` 查看全部会话。
单会话页面默认显示待处理和进行中的工单；可通过紧凑筛选菜单查看其他状态，
并用上下箭头调整当前可见工单的顺序。显示顺序保存在独立表中，不修改工单正文。

## 发布（CI）

代码变更会触发 CI；仅文档变更会跳过。推送 `v*` tag 时，`release.yml`
校验 tag 对应提交、检查生成文件漂移、构建四个平台归档、校验 SHA-256
与内嵌版本、在主机构建产物上运行冒烟测试，全部通过后才发布。

Homebrew token 保存在仓库的 `git-veil` 保险库中。GitHub release 发布后，
在本地部署 formula：

```sh
just deploy-tap <version>
brew install prompt-cult/tap/codex-ticketing
```

`deploy-tap` 通过 `git-veil cat .env` 读取密钥；GitHub Actions 不保存 tap
token。完整流程见 [`docs/src/release.md`](docs/src/release.md)。

## 安装为 Codex 插件（本地 marketplace）

```sh
codex plugin marketplace add /path/to/codex-ticketing
codex plugin add codex-ticketing@codex-ticketing
```

插件 `mcp.json` 指向 `http://127.0.0.1:8099/mcp`（Streamable HTTP）。
先启动服务器；在交互式 Codex 会话中按提示批准 MCP 工具调用。

## 所有权模型

MCP 不提供 harness 会话上下文。需要所有者的工具必须显式传 `session_id`
参数。用 `ticket_session_id` 获取自己的会话 ID 并显式传入；切勿臆造。
只有所有者可改状态；任何会话可追加评论。

## 上游

Lunet 运行时固定（当前 `v0.21.6`），通过官方 release fetcher 获取
（`scripts/lunet_fetch_release_v<version>.lua`，解压前校验 SHA-256）。
`lua-lunet/lunet-mcp` 仅是传输层**参考**（其 Streamable HTTP 骨架
启发了 `app/main.lua`）；我们运行的是上游 Lunet 运行时本身，
包含 sqlite3 驱动（`lunet.sqlite3`）。
