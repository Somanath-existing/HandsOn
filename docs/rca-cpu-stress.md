# RCA / Postmortem: High CPU Exhaustion (handson-app)

| Field | Value |
|---|---|
| Incident date | 2026-12-20 |
| Type | Simulated failure (scenario 4: High CPU / memory exhaustion) |
| Severity | SEV-3 (simulated) |
| Owner | Somanath K S |
| Script | tests/simulate-cpu-stress.sh |
| Raw log | tests/logs/cpu-stress-*.log (two runs recorded) |

## 1. Summary
Four busy-loop processes were started inside the handson-app pod to simulate runaway CPU
use. The pod hit its 300m CPU limit and the HighCPUUsage alert fired. The pod was deleted
so the Deployment recreated it, which cleared the load.

## 2. Impact
The container was CPU-throttled at its 300m limit, so request latency could rise. With a
single replica, deleting the pod left no ready replica for about 16 seconds.

## 3. Steps to reproduce
    cd ~/handson
    ./tests/simulate-cpu-stress.sh

The script writes a marker line (CPU-STRESS started) to the container stdout so Loki has a
log for this incident, starts 4 busy loops with kubectl exec, waits for the alert, then
deletes the pod and waits for the rollout.

## 4. Timeline (run 2, the run with Loki evidence; UTC, IST = UTC+5:30)
| Time (UTC) | Event | Elapsed |
|---|---|---|
| 09:11:12 | T0: 4 busy loops started in handson-app-5c7ddb9944-7ltq4 | 0 |
| 09:11:13 | Marker "CPU-STRESS started" written to stdout (visible in Loki) | +1s |
| 09:14:07 | Alert HighCPUUsage FIRING (time-to-detection) | 2m 55s |
| 09:14:07 | Mitigation: pod deleted so the Deployment recreates it | 2m 55s |
| 09:14:23 | Replacement pod Ready (recovery) | 3m 11s |
| after 09:14:23 | Alert cleared automatically once the new pod metrics replaced the stressed pod series | - |

Run 1 (08:15:41 to 08:18:49 UTC) gave nearly identical results: detection 2m 53s, recovery
15s, so the behaviour is repeatable. Timestamps are accurate to about 10 seconds.

## 5. Detection
- HighCPUUsage (warning): pod CPU usage above 80% of its CPU limit for 1 minute.
- Time-to-detection: 2m 55s (2m rate window plus 1m "for" plus scrape and evaluation delay).
- The alert is relative to the pod limit, so it stays valid if limits change.

Evidence:
- docs/evidence/cpu-alert-firing.png (Prometheus graph of ALERTS{alertname="HighCPUUsage"})
- docs/evidence/cpu-dashboard.png (Service Health: App CPU panel reaching 0.3 cores)

## 6. Logs from Loki
The application logs nothing during CPU saturation, so the script writes a marker.

Query: {namespace="default", app="handson-app"} |= "CPU-STRESS"
Result: CPU-STRESS started 2026-12-20T09:11:13Z
Evidence: docs/evidence/cpu-loki-logs.png

The primary evidence for this incident is metrics (CPU panel and alert); Loki provides the
start marker for correlation.

## 7. Root cause analysis (5 Whys)
1. Why did the alert fire? Pod CPU stayed above 80% of its 300m limit.
2. Why was CPU so high? Unbounded busy-loop processes were running inside the container.
3. Why could they run? Nothing restricts what can be executed in the container, and kubectl exec access is unrestricted.
4. Why did it matter to the service? There is a single replica and no autoscaling to absorb the load.
5. Why is there no redundancy? The deployment was sized for a minimal PoC with no capacity plan.

Root cause: a runaway process exhausted the pod CPU limit, and the service had no
horizontal scaling or redundancy to absorb it.

## 8. What went well
- The alert fired in under 3 minutes and was repeatable across two runs.
- The CPU limit contained the damage; the node and other pods were not starved.
- Recovery took about 16 seconds.

## 9. What went wrong
- Single replica: the restart caused a short window with no ready pod.
- No autoscaling.
- No notification receiver configured for the alert.

## 10. Corrective actions
| # | Action | Owner | ETA |
|---|---|---|---|
| 1 | Run 2 replicas so a restart causes no downtime | Somanath K S | 1 week |
| 2 | Add a HorizontalPodAutoscaler based on CPU | Somanath K S | 2 weeks |
| 3 | Restrict kubectl exec with RBAC | Somanath K S | 2 weeks |
| 4 | Add request-rate and latency metrics to the app | Somanath K S | 3 weeks |
| 5 | Configure an Alertmanager receiver (email or Slack) | Somanath K S | 2 weeks |
