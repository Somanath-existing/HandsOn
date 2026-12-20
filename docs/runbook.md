# Runbook: Common Remedial Actions (handson-app)

This runbook covers the standard remediation steps for the HandsOn k3s cluster.
Each entry lists symptoms, commands, and how to verify the fix.

---

## 1. Restart a pod

**Symptoms:** App returns errors, pod shows high restarts, or logs show a stuck state.

**Commands:**

kubectl rollout restart deployment/handson-app
kubectl rollout status deployment/handson-app --timeout=120s


**Verify:**

kubectl get pods
curl -s localhost:8080/health

Expect `1/1 Running` and `{"status":"ok","db":"connected"}`.

---

## 2. Scale the app

**Symptoms:** High load, CPU near limit, want redundancy during an incident.

**Commands:**

kubectl scale deployment/handson-app --replicas=2
kubectl get pods -l app=handson-app


**Verify:** Two pods `1/1 Running`. Scale back down with `--replicas=1` once resolved
(the chart defaults to 1 replica).

---

## 3. Rollback a bad release

**Symptoms:** New deploy breaks the app (CrashLoopBackOff, failed health checks).

**Commands:**

helm history handson
helm rollback handson <REVISION>
kubectl rollout status deployment/handson-app --timeout=120s


**Verify:** `kubectl get pods` shows the previous image tag running and healthy.
`kubectl rollout undo deployment/handson-app` is a quicker Kubernetes-native
alternative to a full Helm rollback if only the Deployment needs reverting.

---

## 4. Database failover / restart

**Symptoms:** App logs show `password authentication failed`, `ECONNREFUSED`, or
`terminating connection due to administrator command`.

**Commands:**

kubectl rollout restart deployment/handson-app-postgres
kubectl rollout status deployment/handson-app-postgres --timeout=120s
kubectl rollout restart deployment/handson-app


**Verify:**

kubectl logs deploy/handson-app | tail -5
curl -s localhost:8080/health

Expect `DB initialized` in the logs and `db: connected` in the health response.

**Note:** Postgres has no persistent volume in this PoC, so a restart
re-initializes its data. In production, use a PersistentVolumeClaim so data
survives restarts.

---

## 5. Node / VM failure

**Symptoms:** `kubectl` commands hang or time out; VM is unresponsive.

**Commands (from Windows host):**

VBoxManage list runningvms
VBoxManage controlvm "handsonvm" poweroff
VBoxManage startvm "handsonvm" --type headless


**Verify (from SSH):**

kubectl get nodes
kubectl get pods -A

Expect the node `Ready` and all pods returning to `Running` within a few minutes
(k3s and the kubelet restart automatically on VM boot).

---

## 6. Where to look during any incident

1. **Alert fires** -> Prometheus: `http://localhost:9090/alerts`
2. **Dashboard** -> Grafana -> HandsOn Service Health (restarts, readiness, CPU)
3. **Logs** -> Grafana -> Explore -> Loki -> `{namespace="default", app="handson-app"}`
4. **Pod detail** -> `kubectl describe pod <name>` and `kubectl logs <name>`

Always check the dashboard and Loki together: metrics tell you something is
wrong, logs tell you why.
