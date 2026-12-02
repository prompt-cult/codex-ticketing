# codex-ticketing

为 Codex 代理提供工单（ticket）系统：一个插件，包裹一个基于
[Lunet](https://github.com/lua-lunet/lunet) 运行时的 MCP 服务器
（Streamable HTTP + 兼容 SSE），暴露工单工具。工单是**不可变记录，
附加只读评论流；status 是唯一可变字段。**

语义镜像 [opencode-ticketing](https://github.com/prompt-cult/opencode-ticketing)
v2.2.5-46f95db，适配 Codex 基于 MCP 的插件模型。

## 工具

| 工具 | 用途 |
|---|---|
| `ticket_add` | 创建工单（正文只写一次）；显式 `session_id` 所有者，可选 `type` |
| `ticket_get` | 读取工单及评论 |
| `ticket_list` | 按 `session_id`/`status`/`type`/`types` 或 `all=true` 过滤 |
| `ticket_comment` | 追加简短 go/no-go 备注（≤1000 字符） |
| `ticket_status` | 唯一变更；所有者授权（`pending\|in_progress\|completed\|cancelled\|superseded`） |
| `ticket_rules` | 被委托者（delegatee）须知 |
| `ticket_help` | 完整契约 |
| `ticket_session_id` | 返回你的会话 ID |

类型：`unknown|task|bug|feature|chore|milestone`（默认 `unknown`）。
错误为 `{code, message, corrected_call?}` —— 重发 `corrected_call` 即可一次恢复。

## 架构

- `app/main.lua` — MCP 服务器（传输改编自 `lua-lunet/lunet-mcp`
  tag v0.20.0-issue024；MCP 2025-03-26 Streamable HTTP + 2024-11-05 SSE）。
- `app/store.lua` — SQLite 工单存储（`lunet.sqlite3`，WAL，独立库）。
- `app/ui.lua` — 紧凑的会话待办 UI：`GET /ui/<session_id>/`（单会话）或
  `/ui/`（全部会话），并提供持久化的会话内显示顺序。
- `.lunet/$(LUNET_VERSION)/` — 固定的 Lunet 运行时（下载所得，不入库）。
- `plugin.json` / `mcp.json` / `skills/` / `.agents/plugins/marketplace.json`
  — Codex 插件打包。

## 依赖

- macOS arm64（或匹配平台的 Lunet 运行时归档）。
- 需要 `lua` 或 `luajit`（用于 fetcher）。
- 插件流程需要 Codex CLI 0.169.0+。

## 构建与运行

```sh
make build          # 下载固定 Lunet 运行时与 types
./run.sh            # :8099 启动 MCP 服务器（PORT/HOST/TICKETS_DB 环境变量）
```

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
./run.sh            # 启动服务器
./test/test_mcp_flow.sh   # 完整 MCP 流程（initialize、工具、add/get/list/comment/status、错误信封）
curl http://127.0.0.1:8099/ui      # 本地网页 UI
curl http://127.0.0.1:8099/api/stats
```

插件使用端口 `8099`。在浏览器打开
`http://127.0.0.1:8099/ui/SESSION_ID/` 查看某个会话，打开 `/ui/` 查看全部会话。
单会话页面默认显示待处理和进行中的工单；可通过紧凑筛选菜单查看其他状态，
并用上下箭头调整当前可见工单的顺序。显示顺序保存在独立表中，不修改工单正文。

## 发布（CI）

每次 push/PR，CI 会运行完整 MCP 流程测试（`.github/workflows/ci.yml`）。
推送 `v*` tag 时，`release.yml` 构建全部四个平台打包
（`scripts/build_release.sh <macos|linux-amd64|linux-arm64|windows-amd64>` —
每个都拉取固定的上游 lunet 运行时，并按 GitHub release 资产公布的
SHA-256 digest 校验，失败即中止），随后将压缩包、逐资产 `.sha256`
校验文件与发布说明（`RELEASE.md`）发布到 GitHub release。打包是纯
装配（上游提供预编译 `lunet-run` 二进制），单个 Linux runner 即可
构建全部平台。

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

Lunet 运行时固定（当前 `v0.19.0`），通过官方 release fetcher 获取
（`scripts/lunet_fetch_release_v<version>.lua`，解压前校验 SHA-256）。
`lua-lunet/lunet-mcp` 仅是传输层**参考**（其 Streamable HTTP 骨架
启发了 `app/main.lua`）；我们运行的是上游 Lunet 运行时本身，
包含 sqlite3 驱动（`lunet.sqlite3`）。
