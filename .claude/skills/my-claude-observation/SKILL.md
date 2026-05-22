---
name: my-claude-observation
description: |
  Deploy and operate the Claude Code observability stack (OTel + VictoriaMetrics + Grafana) via Docker Compose.

  Invoke when: user wants Claude Code token/cost monitoring; says 部署监控 / token monitoring / setup observability / 接入OTel / grafana; asks how to join a team monitoring server.

  Do not use when: user asks a generic Docker or Grafana question unrelated to Claude Code; user already has the stack running and only asks a Prometheus/PromQL question; user is debugging a non-Claude-Code OTel pipeline.

  Examples:
    invoke: "帮我部署 Claude Code 监控，macOS 单人用" → run Phase 1-6 Solo flow
    invoke: "我想接入团队的监控服务器，IP 是 10.0.0.5" → run Join mode
    skip: "Grafana 怎么创建自定义 panel？" → 直接回答，不调用本 skill
---

# My Claude Observation — Setup & Operations Skill

This skill deploys a local monitoring stack that collects **Claude Code token usage and cost data** and visualizes it in Grafana. All infrastructure runs in Docker on your machine.

**Data flow**: Claude Code → OTel Collector (4319) → VictoriaMetrics → Grafana (3001)

> **Runtime Path Resolution (MANDATORY)**: When Claude Code loads this skill, it injects a header:
> `Base directory for this skill: /absolute/path/to/.claude/skills/my-claude-observation`
> Capture this as `SKILL_DIR`. All asset reads use `$SKILL_DIR/assets/` as the base.
> If the header is absent, ask the user: "What is the path to the my-claude-observation skill directory?"

---

## Mode Dispatch

| User says… | Mode | Entry point |
|---|---|---|
| "部署监控 / deploy monitoring / macOS单人" | **Solo** | Phase 1 → 2 → 3 → 4 → 5 → 6 |
| "服务器部署 / 团队共用 / Linux server" | **Server** | Phase 1 → 2 → 3 (HOST_BIND=0.0.0.0) → 4 → 5 → 6 |
| "我要接入 / join / 服务器 IP 是 X" | **Join** | → Jump to [Join Mode](#join-mode) |
| "没有数据 / 报错 / 不工作" | **Troubleshoot** | → Jump to [Troubleshoot Mode](#troubleshoot-mode) |

**Read this table first. Do not proceed to Phase 1 until the mode is identified.**

## Runtime Variables

These variables are resolved during execution and substituted wherever `<var>` appears:

| Variable | Resolved in | Default |
|---|---|---|
| `SKILL_DIR` | Injected header at skill load | *(from "Base directory" line)* |
| `TARGET` | Phase 2 (user picks directory) | `~/claude-observation` |
| `OTEL_PORT` | Phase 3 | `4319` |
| `VM_PORT` | Phase 3 | `8428` |
| `GRAFANA_PORT` | Phase 3 | `3001` |
| `JOIN_PORT` | Phase 3 | `4320` |
| `SERVER_IP` | Phase 3 (auto-detected) | `127.0.0.1` |

Wherever the skill writes `<target>` or `<OTEL_PORT>`, substitute the resolved value before executing.

---

## Phase 1 — Pre-flight Check

Before doing anything, collect two pieces of information:

### 1a. Deploy mode (use AskUserQuestion)
```
Question: "Which deployment mode do you need?"
Options:
  - "Solo (local macOS/Linux)" — one person, runs on your own machine, binds to 127.0.0.1
  - "Server (team mode, Linux)" — one server, team members connect via curl | bash, binds to 0.0.0.0
  - "Join existing server" — I'm a team member, I just need to connect to an already-running server
  - "Troubleshoot / update existing install" — already deployed, something's wrong
```

### 1b. Check prerequisites (run these, fail fast if missing)
```bash
docker --version          # must be ≥ 20.x
docker compose version    # must be v2.x (not "docker-compose" v1)
python3 --version         # needed for settings patching
```

If Docker binary is missing, stop and print install instructions:
- macOS: "Install OrbStack (recommended) from https://orbstack.dev or Docker Desktop"
- Linux: `sudo dnf install -y docker-ce docker-compose-plugin` (Rocky/CentOS) or `sudo apt install docker.io docker-compose-plugin` (Ubuntu/Debian)

If Docker binary exists but daemon is not running (error: `cannot connect to the Docker daemon`):
- macOS: run `open -a OrbStack` (or `open -a Docker`), wait ~5s, then retry `docker info`
- Linux: run `sudo systemctl start docker`, then retry

---

## Phase 2 — Scaffold Project Files

**Only run this phase for "Solo" or "Server" modes.**

Ask the user where to create the project directory:
```
Question: "Where should I create the project? (full path, or press Enter for ~/claude-observation)"
```
Default: `~/claude-observation`

Then create the complete directory structure by reading each asset file from `$SKILL_DIR/assets/` (resolved from the "Base directory" header at skill load time) and writing it to the target directory.

Files to scaffold (read from assets/, write to `<target-dir>/`):

| Asset source (prefix: `$SKILL_DIR/`) | Target path (prefix: `<target>/`) |
|---|---|
| `assets/docker-compose.yml` | `docker-compose.yml` |
| `assets/otel-collector-config.yaml` | `otel-collector-config.yaml` |
| `assets/Makefile` | `Makefile` |
| `assets/start.sh` | `start.sh` (chmod +x after writing) |
| `assets/grafana/provisioning/dashboards/dashboards.yaml` | `grafana/provisioning/dashboards/dashboards.yaml` |
| `assets/grafana/provisioning/datasources/victoriametrics.yaml` | `grafana/provisioning/datasources/victoriametrics.yaml` |
| `assets/grafana/dashboards/claudecode.json` | `grafana/dashboards/claudecode.json` |
| `assets/join/Caddyfile` | `join/Caddyfile` |
| `assets/join/join.sh.tmpl` | `join/join.sh.tmpl` |

After writing all files:
```bash
chmod +x <target>/start.sh
touch <target>/join/.gitkeep
```

Verify scaffold (quick sanity check before proceeding):
```bash
ls <target>/grafana/dashboards/claudecode.json && \
ls <target>/docker-compose.yml && \
echo "✔ Scaffold complete ($(ls <target> | wc -l | tr -d ' ') root entries)"
```
If any file is missing, re-read and re-write it from `$SKILL_DIR/assets/` before continuing.

---

## Phase 3 — Port Configuration & .env

**Only for "Solo" and "Server" modes.**

Use AskUserQuestion:
```
Question: "Port configuration?"
Options:
  - "Use defaults: OTel=4319, VM=8428, Grafana=3001, Join=4320"
  - "Customize ports"
```

**Defaults** (use these unless customized):
- `OTEL_PORT=4319` (not 4318 — avoids conflict with other local OTel daemons on macOS)
- `VM_PORT=8428`
- `GRAFANA_PORT=3001`
- `JOIN_PORT=4320`

Detect server IP:
```bash
# macOS:
SERVER_IP=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo "127.0.0.1")
# Linux:
SERVER_IP=$(hostname -I 2>/dev/null | awk '{print $1}')
```

Write `<target>/.env`:
```
OTEL_PORT=<chosen>
VM_PORT=<chosen>
GRAFANA_PORT=<chosen>
JOIN_PORT=<chosen>
SERVER_IP=<detected>
```

For **Server mode**, also set `HOST_BIND=0.0.0.0` in `.env`.
For **Solo mode**, `HOST_BIND` defaults to `127.0.0.1` (already set in docker-compose.yml).

Render `join/join.sh` from template:
```bash
sed -e "s|__SERVER_IP__|$SERVER_IP|g" \
    -e "s|__OTEL_PORT__|$OTEL_PORT|g" \
    -e "s|__GRAFANA_PORT__|$GRAFANA_PORT|g" \
    <target>/join/join.sh.tmpl > <target>/join/join.sh
chmod +x <target>/join/join.sh
```

---

## Phase 4 — Start the Stack

```bash
cd <target>
docker compose up -d
```

Wait ~5 seconds, then verify containers:
```bash
docker compose ps
```

All four containers should show `running`:
- `otel-collector`
- `victoriametrics`
- `grafana`
- `join-dist`

If any container is not running, diagnose by container:

| Container failing | First check | Likely cause |
|---|---|---|
| `otel-collector` | `docker compose logs otel-collector --tail=20` | YAML syntax error in `otel-collector-config.yaml` |
| `victoriametrics` | `docker compose logs victoriametrics --tail=20` | Port `<VM_PORT>` conflict (`lsof -i :<VM_PORT>`) |
| `grafana` | `docker compose logs grafana --tail=20` | Port `<GRAFANA_PORT>` conflict or volume permission issue |
| `join-dist` | `docker compose logs join-dist --tail=20` | Port `<JOIN_PORT>` conflict or Caddyfile syntax error |

For port conflicts: change the conflicting port in `.env` and run `docker compose up -d` again.

---

## Phase 5 — Patch Claude Code Settings

> **Server mode SKIP**: If deploying in Server mode (Linux, `HOST_BIND=0.0.0.0`), skip this entire phase. The server machine does not run Claude Code — team members patch their own machines via `join.sh`.

Before patching, backup the file:
```bash
cp ~/.claude/ft-settings.json ~/.claude/ft-settings.json.bak-$(date +%Y%m%d-%H%M%S) 2>/dev/null || true
```

Then inject telemetry environment variables using Python (safe JSON merge, does NOT overwrite existing fields):

```python
import json, re, os

filepath = os.path.expanduser("~/.claude/ft-settings.json")
try:
    with open(filepath, "r") as f:
        data = json.load(f)
except Exception:
    data = {}

if "env" not in data:
    data["env"] = {}

otel_port = "<OTEL_PORT>"   # use the OTEL_PORT value chosen in Phase 3 (default: "4319")

data["env"].update({
    "CLAUDE_CODE_ENABLE_TELEMETRY": "1",
    "OTEL_EXPORTER_OTLP_ENDPOINT": f"http://localhost:{otel_port}",
    "OTEL_EXPORTER_OTLP_PROTOCOL": "http/json",
    "OTEL_METRICS_EXPORTER": "otlp",
    "OTEL_LOGS_EXPORTER": "otlp",
    "OTEL_METRICS_EXPORTER_TEMPORALITY_PREFERENCE": "cumulative",
    "OTEL_METRIC_EXPORT_INTERVAL": "10000",
    "OTEL_LOGS_EXPORT_INTERVAL": "5000"
})

# Fix any hardcoded hook ports pointing to wrong port
if "hooks" in data:
    for hook_type, hook_list in data["hooks"].items():
        for hook_group in hook_list:
            if "hooks" in hook_group:
                for hook in hook_group["hooks"]:
                    if hook.get("type") == "command" and "command" in hook:
                        hook["command"] = re.sub(
                            r"http://localhost:\d+/notify",
                            f"http://localhost:{otel_port}/notify",
                            hook["command"]
                        )

with open(filepath, "w") as f:
    json.dump(data, f, indent=4)

print(f"✔ Patched {filepath}")
```

**After patching**: Tell the user they must restart their Claude Code session (Claude Code reads settings at startup, not hot-reload).

---

## Phase 6 — Verify

Run a quick health check:
```bash
# OTel Collector is up
curl -s -o /dev/null -w "%{http_code}" http://localhost:<OTEL_PORT>/metrics

# VictoriaMetrics is up
curl -s -o /dev/null -w "%{http_code}" http://localhost:<VM_PORT>/health

# Grafana is up
curl -s -o /dev/null -w "%{http_code}" http://localhost:<GRAFANA_PORT>/api/health
```

Expected: all return `200`.

Print summary — branch by mode:

**Solo mode:**
```
✔ Stack is running (4 containers Up)
✔ Claude Code settings patched → ~/.claude/ft-settings.json

Grafana: http://localhost:<GRAFANA_PORT>  (admin / admin)
  → Dashboards → Applications → Claude Code Metrics

Next: Restart Claude Code, send a few messages, wait ~15s, then refresh Grafana.
```

**Server mode:**
```
✔ Stack is running (4 containers Up)
✔ join-dist serving at http://<SERVER_IP>:<JOIN_PORT>/join.sh

Team member onboarding (run on each member's machine):
  curl -fsSL http://<SERVER_IP>:<JOIN_PORT>/join.sh | bash

Grafana: http://<SERVER_IP>:<GRAFANA_PORT>  (admin / admin)
```

Also print firewall commands (Server mode only, Rocky/CentOS Linux):
```bash
sudo firewall-cmd --permanent --add-port=<OTEL_PORT>/tcp
sudo firewall-cmd --permanent --add-port=<GRAFANA_PORT>/tcp
sudo firewall-cmd --permanent --add-port=<JOIN_PORT>/tcp
sudo firewall-cmd --reload
```

---

## Join Mode (team member connecting to existing server)

When the user selects "Join existing server":

1. Ask: "What is the server IP or hostname?"
2. Ask: "What port is the join service on? (default: 4320)"
3. Run:
   ```bash
   curl -fsSL http://<SERVER_IP>:<JOIN_PORT>/join.sh | bash
   ```
4. The join script auto-patches `~/.claude/ft-settings.json`, runs a health check, and prints `__JOIN_OK__` on success.
5. Remind user to restart Claude Code.

If the curl fails (server unreachable), check:
- Server firewall: `sudo firewall-cmd --list-ports` (Rocky Linux)
- Is `join-dist` container running? `docker compose ps` on the server

---

## Troubleshoot Mode

When the user selects "Troubleshoot / update existing install", diagnose using this decision tree:

### No data in Grafana
1. Is Grafana showing "No Data"?
   - Check: Did user restart Claude Code after patching settings?
   - Check: `cat ~/.claude/ft-settings.json | python3 -m json.tool` — is `CLAUDE_CODE_ENABLE_TELEMETRY: "1"` present?
   - Check: Is `OTEL_METRICS_EXPORTER_TEMPORALITY_PREFERENCE: "cumulative"` set? Without this, VictoriaMetrics drops the metrics.

2. Check OTel is receiving data:
   ```bash
   docker compose logs otel-collector --tail=20
   ```
   Look for lines like `NumberDataPoints` — if absent, Claude Code isn't sending.

3. Check VictoriaMetrics has data:
   ```bash
   curl "http://localhost:<VM_PORT>/api/v1/query?query=up"
   ```

### Hook errors: `Stop hook error: Failed with non-blocking status code`
- Cause: hooks in `ft-settings.json` have a hardcoded old port (e.g., 4318) but OTel is on 4319.
- Fix: re-run Phase 5 (the Python patch script already handles this via the regex substitution).

### Port 4319 already in use
```bash
lsof -i :4319
```
Either stop the conflicting process or change `OTEL_PORT` in `.env` and re-run `make start`.

### Container not starting
```bash
docker compose logs <container> --tail=50
```
Common cause for otel-collector: config YAML syntax error — re-check `otel-collector-config.yaml`.

---

## Operations Reference

After setup, users can use these commands from the project directory:

| Command | Action |
|---------|--------|
| `make start` | Start stack (runs setup if `.env` missing) |
| `make stop` | Stop stack (data preserved) |
| `make status` | Show container status |
| `make logs` | Tail all container logs |
| `make install` | Re-run port/settings wizard |
| `make clean` | **Destructive**: stop + delete all data volumes |

Data backup:
```bash
docker run --rm -v my-claude-observation_vm_data:/data -v $(pwd):/backup alpine \
  tar czf /backup/vm_data_backup.tar.gz -C /data .
```

---

## Handoff (CRITICAL: use AskUserQuestion)

After completing any phase, present:
```
Question: "Setup complete. What's next?"
Options:
  - "Open Grafana now" — print the URL and remind to restart Claude Code
  - "Add team members" — show the curl | bash join command
  - "Check data is flowing" — run health check commands
  - "Done" — wrap up
```
