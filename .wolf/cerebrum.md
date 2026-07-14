# Cerebrum

> OpenWolf's learning memory. Updated automatically as the AI learns from interactions.
> Do not edit manually unless correcting an error.
> Last updated: 2026-05-20

## User Preferences

<!-- How the user likes things done. Code style, tools, patterns, communication. -->

## Key Learnings

- **Grafana Input Tokens 口径差异：** Panel 10 用的是狭义口径 `type="input"`，而 statusline.sh 用宽口径 `input + cacheRead + cacheCreation`。cacheRead 通常是 input 的 1-4 倍，导致宽口径总量约为狭义的 2-5 倍。修复：panel 10 重命名为 "Input Tokens (non-cache)"，新增 panel 50 "Total Input Tokens" 使用 `type=~"input|cacheRead|cacheCreation"` 对齐 statusline。
- **Project:** my-claude-observation
- **Description:** 本项目提供了一套基于 Docker 的本地化监控技术栈，用于收集、存储和可视化展示 Claude Code CLI 的 Token 使用量和预估成本数据。
- **OTel 端口映射：** Docker host 端口是 `4319`（非 4318），协议 `http/json`（非 gRPC）。OTel collector 容器内监听 4318，外部映射为 4319。
- **OTEL env var 加载机制：** `~/.claude/settings.json` 的 `env` 块只注入到 Claude Code 的子进程（Bash/hooks），不影响 Claude Code 自身进程。OTEL_ 变量必须写入 `~/.zprofile`（login shell）并从新 terminal 启动才能生效。
- **macOS terminal 继承：** `launchctl setenv` 对从 terminal 启动的进程无效（只对 LaunchAgent/Daemon 有效）。新开 terminal 会 source `~/.zprofile`，旧 terminal 不会重新加载。

## Do-Not-Repeat

<!-- Mistakes made and corrected. Each entry prevents the same mistake recurring. -->
<!-- Format: [YYYY-MM-DD] Description of what went wrong and what to do instead. -->
- **[2026-07-10]** Edit 工具要求在本 session 内先完整读取文件（不带 offset/limit）才能编辑。带 offset/limit 的部分读取不满足 read-state 要求，会报 "File has not been read yet"。大 JSON 文件改用 `mcp__filesystem__edit_file` 做批量改写，无 read-state 限制，可一次原子提交多处修改。

- **[2026-07-03]** 不要把 OTEL_ 变量只写进 `~/.zshrc`（交互式 shell）而忽略 `~/.zprofile`（login shell）。macOS GUI 和新 terminal 走的是 login shell，只读 `~/.zprofile`。两个文件都要写。
- **[2026-07-03]** Grafana 暴力保护锁定后，重启容器（`docker compose restart grafana`）即可解锁，默认凭据 admin/admin。

## Decision Log

<!-- Significant technical decisions with rationale. Why X was chosen over Y. -->
