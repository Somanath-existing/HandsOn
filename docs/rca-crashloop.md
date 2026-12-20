# RCA / Postmortem: Pod Crash Loop (handson-app)

| Field | Value |
|---|---|
| Incident date | 2026-12-20 |
| Type | Simulated failure (scenario 1: Pod Crash Loop) |
| Severity | SEV-3 (simulated, no user impact) |
| Owner | Somanath K S |
| Script | tests/simulate-crashloop.sh |
| Raw log | tests/logs/crashloop-*.log |

## 1. Summary
A deliberately invalid startup command (sh -c "echo FATAL invalid configuration; exit 1")
was patched into the handson-app Deployment. The new pod exited with code 1 immediately
and entered CrashLoopBackOff. Both crash-loop alerts fired in Prometheus, and the change
was rolled back with kubectl rollout undo.

## 2. Impact
No user impact. The Deployment uses a rolling update and the new pod never passed its
readiness probe, so the previous pod (handson-app-5c7ddb9944-pvgfp) stayed 1/1 Ready and
kept serving traffic throughout.

## 3. Steps to reproduce
    cd ~/handson
    ./tests/simulate-crashloop.sh

The script patches the container command, polls Prometheus for the alerts, prints the pod
list, rolls back, and waits for the rollout to finish.

## 4. Timeline (UTC; IST = UTC+5:30)
| Time (UTC) | Event | Elapsed |
|---|---|---|
| 07:57:46 | T0: invalid startup command patched into the Deployment | 0 |
| 07:59:38 | Alert PodCrashLoopBackOff FIRING (time-to-detection) | 1m 52s |
| 07:59:59 | Alert PodCrashLooping FIRING (more than 3 restarts in 10m) | 2m 13s |
| 07:59:59 | Mitigation: kubectl rollout undo deployment/handson-app | 2m 13s |
| 07:59:59 | Rollout complete; old pod was never down, so recovery is immediate | 2m 13s |
| after 07:59:59 | Alerts cleared automatically once the 10-minute restart lookback window expired and the broken pod series went stale | - |

The script polls Prometheus every 10 seconds, so timestamps are accurate to about 10
seconds. Dashboard and Loki screenshots show IST (07:57 UTC = 13:27 IST).

## 5. Detection
- PodCrashLoopBackOff (critical): waiting reason is CrashLoopBackOff for 1 minute.
- PodCrashLooping (critical): more than 3 container restarts in 10 minutes.
- Time-to-detection: 1m 52s (first alert): the 1m "for" period plus scrape and
  rule-evaluation intervals.
- PodCrashLooping stays firing for a few minutes after the fix because its query looks
  back 10 minutes.

Evidence:
- docs/evidence/crashloop-alert-firing.png (Prometheus alerts page)
- docs/evidence/crashloop-dashboard.png (Service Health: restarts and ready panels)

## 6. Logs from Loki
Query: {namespace="default", app="handson-app"} |= "FATAL"

Result: repeated "FATAL invalid configuration" lines, one per restart attempt.
Evidence: docs/evidence/crashloop-loki-logs.png

## 7. Root cause analysis (5 Whys)
1. Why did the pod restart repeatedly? The container exited with code 1 right after start.
2. Why did it exit? Its startup command had been replaced with one that prints an error and exits.
3. Why was an invalid command deployed? The change was applied directly to the Deployment with no validation step.
4. Why was there no validation? The pipeline only builds, pushes and deploys; it has no lint, dry-run or smoke test stage.
5. Why is there no gate? The pipeline was built for a minimal PoC with no staging or canary environment.

Root cause: invalid startup configuration reached the cluster because no pre-deploy
validation gate exists.

## 8. What went well
- Readiness probe plus rolling update kept the old pod serving (zero user impact).
- Both alerts fired within about 2 minutes.
- Rollback restored service in seconds.
- Loki captured the failing container output for diagnosis.

## 9. What went wrong
- Nothing prevented the bad change from being applied.
- No Alertmanager receiver is configured, so nobody is notified.
- PodCrashLooping stays firing for several minutes after remediation.

## 10. Corrective actions
| # | Action | Owner | ETA |
|---|---|---|---|
| 1 | Add helm lint and helm template dry-run to CI before deploy | Somanath K S | 1 week |
| 2 | Deploy with helm upgrade --atomic for automatic rollback | Somanath K S | 1 week |
| 3 | Add a container smoke test in CI (start image, curl /health) | Somanath K S | 2 weeks |
| 4 | Configure an Alertmanager receiver (email or Slack) | Somanath K S | 2 weeks |
| 5 | Shorten the PodCrashLooping lookback window so it clears sooner | Somanath K S | 1 week |
