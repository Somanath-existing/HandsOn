#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")"; source ./lib.sh
LOG=logs/cpu-stress-$(date +%Y%m%d-%H%M%S).log
exec > >(tee -a "$LOG") 2>&1
POD=$(kubectl get pod -l app=handson-app -o jsonpath='{.items[0].metadata.name}')
echo "$(ts) T0 TRIGGER: busy-loop inside $POD (limit is 300m CPU)"
kubectl exec "$POD" -- sh -c 'echo "CPU-STRESS started $(date -u +%FT%TZ)" > /proc/1/fd/1'
kubectl exec "$POD" -- sh -c 'for i in 1 2 3 4; do (while :; do :; done) & done; sleep 420' &
EXECPID=$!
wait_alert HighCPUUsage
echo "$(ts) MITIGATION: restarting pod to kill stress processes"
kill $EXECPID 2>/dev/null
kubectl delete pod "$POD" --wait=false
kubectl rollout status deployment/handson-app --timeout=120s
echo "$(ts) RECOVERED"
