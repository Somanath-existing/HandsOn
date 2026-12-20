ts(){ date -u +%FT%TZ; }
firing(){
  kubectl get --raw "/api/v1/namespaces/monitoring/services/kube-prometheus-stack-prometheus:9090/proxy/api/v1/alerts" \
  | python3 -c "import sys,json;a=json.load(sys.stdin)['data']['alerts'];print(any(x['labels']['alertname']=='$1' and x['state']=='firing' for x in a))"
}
wait_alert(){
  for i in $(seq 1 60); do
    if [ "$(firing $1)" = "True" ]; then echo "$(ts) ALERT FIRING: $1"; return 0; fi
    sleep 10
  done
  echo "$(ts) ALERT NOT FIRED: $1"; return 1
}
