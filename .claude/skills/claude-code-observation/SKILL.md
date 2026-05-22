---
name: claude-code-observation
description: |
  Deploy and operate the Claude Code observability stack (OTel + VictoriaMetrics + Grafana) via Docker Compose on your local machine.

  Invoke when: user wants Claude Code token/cost monitoring; says 部署监控 / token monitoring / setup observability / 接入OTel / grafana / 观测系统.

  Do not use when: user asks a generic Docker or Grafana question unrelated to Claude Code; user already has the stack running and only asks a Prometheus/PromQL question; user is debugging a non-Claude-Code OTel pipeline.

  Examples:
    invoke: "帮我部署 Claude Code 监控" → run Phase 1-6
    invoke: "我想看 Claude Code 的 token 用量" → run Phase 1-6
    skip: "Grafana 怎么创建自定义 panel？" → 直接回答，不调用本 skill
---

# Claude Code Observation — Setup & Operations Skill

Deploys a local monitoring stack that collects **Claude Code token usage and cost data** and visualizes it in Grafana. Everything runs in Docker on your own machine.

**Data flow**: Claude Code → OTel Collector (`OTEL_PORT`) → VictoriaMetrics → Grafana (`GRAFANA_PORT`)

> **Runtime Path Resolution (MANDATORY)**: When Claude Code loads this skill, it injects a header:
> `Base directory for this skill: /absolute/path/to/.claude/skills/claude-code-observation`
> Capture this as `SKILL_DIR`. All asset reads use `$SKILL_DIR/assets/` as the base.
> If the header is absent, auto-detect with:
> ```bash
> find ~/.claude /Users -name "SKILL.md" -path "*/claude-code-observation/*" 2>/dev/null | head -1 | xargs dirname
> ```
> If auto-detect also fails, ask the user: "What is the full path to the claude-code-observation skill directory?"

---

## Mode Dispatch

| User says… | Mode | Entry point |
|---|---|---|
| "部署监控 / deploy / setup" | **Setup** | Phase 1 → 2 → 3 → 4 → 5 → 6 |
| "没有数据 / 报错 / 不工作" | **Troubleshoot** | → Jump to [Troubleshoot Mode](#troubleshoot-mode) |

**Read this table first. Identify the mode before doing anything.**

## TL;DR — Fast Path (for re-installs or experienced users)

| Step | Action | Detail |
|---|---|---|
| 1 | Scaffold | Copy 7 asset files from `$SKILL_DIR/assets/` → `~/claude-observation/` |
| 2 | Configure | Write `.env` with `OTEL_PORT=4319 VM_PORT=8428 GRAFANA_PORT=3001` |
| 3 | Start | `docker compose up -d` — expect 3 containers |
| 4 | Patch | Run Phase 5 Python script → `~/.claude/ft-settings.json` |
| 5 | Verify | `curl localhost:8428/health` + `curl localhost:3001/api/health` → both 200 |
| 6 | Restart | Restart Claude Code → open http://localhost:3001 (admin/admin) |

If anything fails, drop into Phase-by-Phase mode below for guided diagnostics.

## Runtime Variables

Resolved during execution; substitute wherever `<var>` appears:

| Variable | Resolved in | Default |
|---|---|---|
| `SKILL_DIR` | Injected header at skill load | *(from "Base directory" line)* |
| `TARGET` | Phase 2 (user picks directory) | `~/claude-observation` |
| `OTEL_PORT` | Phase 3 | `4319` |
| `VM_PORT` | Phase 3 | `8428` |
| `GRAFANA_PORT` | Phase 3 | `3001` |

---

## Phase 1 — Pre-flight Check

### 1a. Confirm setup intent (use AskUserQuestion)

```
Question: "What would you like to do?"
Options:
  - "Fresh install" — set up the monitoring stack from scratch
  - "Troubleshoot existing install" — something isn't working
```

### 1b. Check prerequisites

```bash
docker --version          # must be ≥ 20.x
docker compose version    # must be v2.x (not "docker-compose" v1)
python3 --version         # needed for settings patching
```

If Docker binary is missing:
- macOS: Install OrbStack (recommended) or Docker Desktop
- Linux: `sudo dnf install -y docker-ce docker-compose-plugin` (Rocky/CentOS) or `sudo apt install docker.io docker-compose-plugin` (Ubuntu/Debian)

If `docker compose version` succeeds but shows `v1.x` (or only `docker-compose` works, not `docker compose`):
- Stop: "This stack requires Docker Compose v2. Run: `sudo apt install docker-compose-plugin` (Ubuntu) or update Docker Desktop to ≥ 4.x."

If Docker binary exists but daemon is not running (`cannot connect to the Docker daemon`):
- macOS: `open -a OrbStack` (or `open -a Docker`), wait ~5s, retry `docker info`
- Linux: `sudo systemctl start docker`, then retry

---

## Phase 2 — Scaffold Project Files

First, verify skill assets are present:
```bash
ls "$SKILL_DIR/assets/docker-compose.yml" && \
ls "$SKILL_DIR/assets/otel-collector-config.yaml" && \
ls "$SKILL_DIR/assets/grafana/dashboards/claudecode.json" && \
echo "✔ Skill assets present"
```
If any asset is missing, stop: "The skill assets at `$SKILL_DIR/assets/` appear incomplete. Please re-install the claude-code-observation skill from the source repository."

Ask the user where to create the project:

```
Question: "Where should I create the project? (full path, or Enter for ~/claude-observation)"
```

Default: `~/claude-observation`

Create directories, then read each asset from `$SKILL_DIR/assets/` and write to `<TARGET>/`:

| Asset source (`$SKILL_DIR/` prefix) | Target path (`<TARGET>/` prefix) |
|---|---|
| `assets/docker-compose.yml` | `docker-compose.yml` |
| `assets/otel-collector-config.yaml` | `otel-collector-config.yaml` |
| `assets/Makefile` | `Makefile` |
| `assets/start.sh` | `start.sh` |
| `assets/grafana/provisioning/dashboards/dashboards.yaml` | `grafana/provisioning/dashboards/dashboards.yaml` |
| `assets/grafana/provisioning/datasources/victoriametrics.yaml` | `grafana/provisioning/datasources/victoriametrics.yaml` |
| `assets/grafana/dashboards/claudecode.json` | `grafana/dashboards/claudecode.json` |

After writing:
```bash
chmod +x <TARGET>/start.sh
```

Verify scaffold before proceeding:
```bash
ls <TARGET>/grafana/dashboards/claudecode.json && \
ls <TARGET>/docker-compose.yml && \
echo "✔ Scaffold complete"
```
If any file is missing, re-read and re-write it from `$SKILL_DIR/assets/` before continuing.

---

## Phase 3 — Port Configuration & .env

```
Question: "Port configuration?"
Options:
  - "Use defaults: OTel=4319, VM=8428, Grafana=3001"
  - "Customize ports"
```

**Defaults:**
- `OTEL_PORT=4319` (not 4318 — avoids conflict with other local OTel daemons on macOS)
- `VM_PORT=8428`
- `GRAFANA_PORT=3001`

Write `<TARGET>/.env`:
```
OTEL_PORT=<chosen>
VM_PORT=<chosen>
GRAFANA_PORT=<chosen>
```

---

## Phase 4 — Start the Stack

```bash
cd <TARGET>
docker compose up -d
```

Wait ~5 seconds, then verify:
```bash
docker compose ps
```

All three containers should show `running`:
- `otel-collector`
- `victoriametrics`
- `grafana`

If a container is not running, check port conflicts first (fastest diagnosis):
```bash
lsof -i :<OTEL_PORT>    # otel-collector
lsof -i :<VM_PORT>      # victoriametrics
lsof -i :<GRAFANA_PORT> # grafana
```
If a port is occupied: update it in `.env`, then `docker compose up -d`. If no port conflict, check logs:

| Container failing | Log command | Likely non-port cause |
|---|---|---|
| `otel-collector` | `docker compose logs otel-collector --tail=20` | YAML syntax error in `otel-collector-config.yaml` |
| `victoriametrics` | `docker compose logs victoriametrics --tail=20` | Storage volume permission issue |
| `grafana` | `docker compose logs grafana --tail=20` | Volume permission error |

---

## Phase 5 — Patch Claude Code Settings

Use AskUserQuestion before writing:
```
Question: "Ready to inject telemetry settings into ~/.claude/ft-settings.json?"
Options:
  - "Yes, patch it" — proceed with backup + Python script
  - "Show me what will change first" — print the 8 key/value pairs, then ask again
  - "Skip (I'll configure manually)" — skip Phase 5
```
If user selects "Skip", print the 8 env vars and tell them to add them manually, then proceed to Phase 6.

Backup first:
```bash
cp ~/.claude/ft-settings.json ~/.claude/ft-settings.json.bak-$(date +%Y%m%d-%H%M%S) 2>/dev/null || true
```

Inject telemetry env vars (safe JSON merge — does NOT overwrite existing fields):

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

otel_port = "<OTEL_PORT>"   # value from Phase 3 (default: "4319")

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

# Fix any hooks pointing to a stale port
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

**After patching**: user must restart their Claude Code session for settings to take effect.

---

## Phase 6 — Verify

```bash
curl -s -o /dev/null -w "%{http_code}" http://localhost:<VM_PORT>/health      # expect 200
curl -s -o /dev/null -w "%{http_code}" http://localhost:<GRAFANA_PORT>/api/health  # expect 200
```

Print:
```
✔ Stack is running
✔ Claude Code settings patched → ~/.claude/ft-settings.json

Grafana: http://localhost:<GRAFANA_PORT>  (admin / admin)
  → Dashboards → Applications → Claude Code Metrics

Next: Restart Claude Code, send a few messages, wait ~15s, then refresh Grafana.
```

Then use AskUserQuestion:
```
Question: "Setup complete. What's next?"
Options:
  - "Open Grafana now"
  - "Check data is flowing" — run health check + otel-collector logs
  - "Done"
```

---

## Troubleshoot Mode

### No data in Grafana

1. Was Claude Code restarted after patching `ft-settings.json`? (Claude Code reads settings at startup only)
2. Check settings are correct:
   ```bash
   python3 -c "import json,os; d=json.load(open(os.path.expanduser('~/.claude/ft-settings.json'))); print(d.get('env',{}).get('CLAUDE_CODE_ENABLE_TELEMETRY'), d.get('env',{}).get('OTEL_METRICS_EXPORTER_TEMPORALITY_PREFERENCE'))"
   ```
   Must show: `1` and `cumulative`. If missing, re-run Phase 5.
3. Check OTel is receiving:
   ```bash
   docker compose logs otel-collector --tail=20
   ```
   Look for `NumberDataPoints` — if absent, Claude Code isn't sending (restart it).
4. Check VictoriaMetrics has data:
   ```bash
   curl "http://localhost:<VM_PORT>/api/v1/query?query=up"
   ```

### Hook errors: `Stop hook error: Failed with non-blocking status code`

Cause: a hook in `ft-settings.json` points to a stale port (e.g., 4318 instead of 4319).
Fix: re-run Phase 5 — the Python script's regex substitution corrects hook ports automatically.

### Port already in use

```bash
lsof -i :<OTEL_PORT>              # macOS / most Linux distros
ss -tlnp | grep :<OTEL_PORT>      # Linux fallback if lsof not installed
```
Either stop the conflicting process, or change the conflicting port in `<TARGET>/.env` and run `docker compose up -d`. If the port in `.env` changes, re-run Phase 5 so `ft-settings.json` matches the new port.

### VictoriaMetrics running but health check fails

If `docker compose ps` shows `victoriametrics` as `running` yet `curl http://localhost:<VM_PORT>/health` returns non-200:
```bash
docker compose logs victoriametrics --tail=30
```
Common cause: storage path permission issue — `docker compose down -v` then `docker compose up -d` to rebuild the volume.

---

## Operations Reference

Run from `<TARGET>/`:

| Command | Action |
|---|---|
| `make start` | Start stack |
| `make stop` | Stop stack (data preserved) |
| `make status` | Show container status |
| `make logs` | Tail container logs |
| `make clean` | **Destructive**: stop + delete all data |

Data backup:
```bash
docker run --rm -v claude-observation_vm_data:/data -v $(pwd):/backup alpine \
  tar czf /backup/vm_data_backup.tar.gz -C /data .
```
