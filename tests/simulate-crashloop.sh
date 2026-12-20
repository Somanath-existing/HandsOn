#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")"; source ./lib.sh
LOG=logs/crashloop-$(date +%Y%m%d-%H%M%S).log
exec > >(tee -a "$LOG") 2>&1
echo "$(ts) T0 TRIGGER: injecting invalid startup command into handson-app"
kubectl patch deployment handson-app --type=json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/command","value":["sh","-c","echo FATAL invalid configuration; exit 1"]}]'
wait_alert PodCrashLoopBackOff
wait_alert PodCrashLooping
kubectl get pods -l app=handson-app
echo "$(ts) MITIGATION: rolling back"
kubectl rollout undo deployment/handson-app
kubectl rollout status deployment/handson-app --timeout=120s
echo "$(ts) RECOVERED"
kubectl get pods -l app=handson-app
