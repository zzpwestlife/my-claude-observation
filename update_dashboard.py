import json

with open('grafana/dashboards/claudecode.json', 'r') as f:
    dashboard = json.load(f)

# Add a template variable for 'job' (which maps to OTEL_SERVICE_NAME)
templating = dashboard.get('templating', {'list': []})
if not any(v.get('name') == 'job' for v in templating['list']):
    templating['list'].append({
        "allValue": ".*",
        "current": {
            "selected": False,
            "text": "All",
            "value": "$__all"
        },
        "datasource": {
            "type": "prometheus",
            "uid": "${datasource}"
        },
        "definition": "label_values(claude_code_cost_usage_USD_total, job)",
        "hide": 0,
        "includeAll": True,
        "label": "User / Job (OTEL_SERVICE_NAME)",
        "multi": True,
        "name": "job",
        "options": [],
        "query": {
            "query": "label_values(claude_code_cost_usage_USD_total, job)",
            "refId": "StandardVariableQuery"
        },
        "refresh": 1,
        "regex": "",
        "skipUrlSync": False,
        "sort": 0,
        "type": "query"
    })
dashboard['templating'] = templating

# Update all queries to include {job=~"$job"}
def update_expr(expr):
    # This is a naive replacement but works for these specific queries
    # Replace metric_name[ with metric_name{job=~"$job"}[
    # Replace metric_name{...}[ with metric_name{..., job=~"$job"}[
    # Replace metric_name) with metric_name{job=~"$job"}) for rate/increase over 5m if no brackets
    import re
    # Match metric name followed by { or [ or )
    # e.g. claude_code_cost_usage_USD_total[$__range]
    # e.g. claude_code_active_time_seconds_total{type="user"}[$__range]
    
    # We will specifically target "claude_code_" metrics
    
    def replacer(match):
        metric = match.group(1)
        labels = match.group(2)
        rest = match.group(3)
        
        if labels:
            # remove trailing brace, add job, add brace back
            new_labels = labels[:-1] + ', job=~"$job"}'
        else:
            new_labels = '{job=~"$job"}'
            
        return f"{metric}{new_labels}{rest}"

    return re.sub(r'(claude_code_[a-zA-Z0-9_]+)(\{[^}]+\})?([\[\)])', replacer, expr)

# traverse panels and update targets
for panel in dashboard.get('panels', []):
    for target in panel.get('targets', []):
        if 'expr' in target:
            target['expr'] = update_expr(target['expr'])

with open('grafana/dashboards/claudecode.json', 'w') as f:
    json.dump(dashboard, f, indent=2)

print("Dashboard updated!")
