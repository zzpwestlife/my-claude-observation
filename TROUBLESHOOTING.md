# Claude Code 观测系统 - 问题排查记录

## 问题描述

Grafana 面板显示 **"No data"**，所有指标（Total Cost、Total Tokens、Lines of Code、Commits 等）均无数据。

---

## 排查过程

### 1. 检查容器运行状态

```bash
docker ps
```

结果：所有容器（otel-collector、victoriametrics、grafana）均正常运行。

### 2. 检查 OTel Collector 日志

```bash
docker compose logs --tail=100 otel-collector
```

发现关键错误：

```
failed to translate metrics, exporting remaining metrics
error: "invalid temporality and type combination for metric 'claude_code.cost.usage';
         invalid temporality and type combination for metric 'claude_code.token.usage';
         invalid temporality and type combination for metric 'claude_code.active_time.total'"
```

### 3. 检查 VictoriaMetrics 中的指标

```bash
curl -s "http://localhost:8428/api/v1/label/__name__/values" | grep -i claude
```

结果：仅存在 `claude_code_session_count_total`，核心指标（token、cost、active_time）全部缺失。

### 4. 确认问题根因

Claude Code 发送的指标使用了 **Delta temporality**（时间性为 Delta），而 VictoriaMetrics 通过 Prometheus Remote Write 接收数据时需要 **Cumulative temporality**。

OTel Collector 的 `prometheusremotewrite` exporter 无法转换 Delta temporality 的 Sum 指标，导致这些指标被丢弃。

---

## 根因分析

| 组件 | 状态 | 说明 |
|------|------|------|
| Claude Code | 正常发送数据 | 通过 OTLP HTTP/JSON 推送至 localhost:4319 |
| OTel Collector | 接收正常，转换失败 | 收到 Delta temporality 指标，但无法转换为 Prometheus 格式 |
| VictoriaMetrics | 仅收到部分指标 | `session.count` 能写入，其他核心指标被丢弃 |
| Grafana | 无数据展示 | 因为 VM 中缺少核心指标 |

**关键发现**：
- `~/.claude/ft-settings.json` 中已配置 `OTEL_METRICS_EXPORTER_TEMPORALITY_PREFERENCE: cumulative`，但 Claude Code CLI 仍发送 Delta temporality 指标
- 这是 Claude Code 客户端本身的行为，不受环境变量控制

---

## 修复方案

### 方案：在 OTel Collector 中添加 `deltatocumulative` 处理器

#### 步骤 1：升级 OTel Collector 镜像

原镜像版本 `0.147.0` 不支持 `deltatocumulative` 处理器，需升级到最新版：

```bash
docker pull otel/opentelemetry-collector-contrib:latest
docker compose up -d otel-collector
```

升级后版本：`0.151.0`

#### 步骤 2：修改 `otel-collector-config.yaml`

添加 `deltatocumulative` 处理器，将 Delta 指标转换为 Cumulative：

```yaml
processors:
  batch:
    timeout: 5s
    send_batch_size: 100
  deltatocumulative:
    max_stale: 5m

service:
  pipelines:
    metrics:
      receivers: [otlp]
      processors: [deltatocumulative, batch]
      exporters: [prometheusremotewrite, debug]
```

#### 步骤 3：重启 OTel Collector

```bash
docker compose restart otel-collector
```

---

## 验证结果

### 1. 检查 VictoriaMetrics 指标

```bash
curl -s "http://localhost:8428/api/v1/label/__name__/values" | grep -i claude
```

输出：
```json
{
  "status": "success",
  "data": [
    "claude_code_active_time_seconds_total",
    "claude_code_cost_usage_USD_total",
    "claude_code_session_count_total",
    "claude_code_token_usage_tokens_total",
    "target_info"
  ]
}
```

所有核心指标已成功写入。

### 2. 检查具体指标数据

```bash
curl -s "http://localhost:8428/api/v1/query?query=claude_code_token_usage_tokens_total"
```

输出示例：
- input tokens: 984
- output tokens: 2,481
- cacheRead tokens: 507,939
- cacheCreation tokens: 5,738

### 3. Grafana 面板

刷新 Grafana 页面（`http://localhost:3001`），所有面板应正常显示数据。

---

## 关键配置变更

### `otel-collector-config.yaml`

```yaml
processors:
  batch:
    timeout: 5s
    send_batch_size: 100
  deltatocumulative:
    max_stale: 5m

service:
  pipelines:
    metrics:
      receivers: [otlp]
      processors: [deltatocumulative, batch]
      exporters: [prometheusremotewrite, debug]
```

---

## 预防措施

1. **定期更新 OTel Collector 镜像**：`deltatocumulative` 处理器在较新版本中才可用，建议保持镜像最新
2. **监控 OTel Collector 日志**：关注 `failed to translate metrics` 类错误
3. **检查 VictoriaMetrics 指标存在性**：定期确认核心指标是否正常写入

---

## 相关命令速查

```bash
# 查看容器状态
docker ps

# 查看 OTel Collector 日志
docker compose logs --tail=100 otel-collector

# 查看 VictoriaMetrics 中的所有指标名
curl -s "http://localhost:8428/api/v1/label/__name__/values"

# 查询具体指标
curl -s "http://localhost:8428/api/v1/query?query=claude_code_token_usage_tokens_total"

# 重启 OTel Collector
docker compose restart otel-collector

# 升级 OTel Collector 镜像
docker pull otel/opentelemetry-collector-contrib:latest
docker compose up -d otel-collector
```

---

*记录时间：2026-04-29*
