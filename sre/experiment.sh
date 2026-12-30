#!/usr/bin/env bash
# Failure injection: release a canary that misbehaves and assert it gets aborted.
#
#   sre/experiment.sh errors    30% of canary requests return 500
#   sre/experiment.sh latency   canary adds 400ms to every request
#   sre/experiment.sh good      control: a harmless change must be promoted
#
# Hypothesis: a bad canary is aborted before it takes more than 10% of traffic,
# and the VirtualService goes back to 100/0 with no human action.
set -euo pipefail

mode=${1:-errors}
ctx=${KUBE_CONTEXT:-kind-sre-lab}
k() { kubectl --context "$ctx" -n sre-demo "$@"; }
case "$mode" in
  errors)  rate=0.3 delay=0s    want=Degraded sli=success-ratio ;;
  latency) rate=0   delay=400ms want=Degraded sli=fast-ratio ;;
  good)    rate=0   delay=0s    want=Healthy  sli="" ;;
  *) echo "usage: $0 errors|latency|good" >&2; exit 2 ;;
esac

phase() { k get rollout items-api -o jsonpath='{.status.phase}'; }
weights() { k get virtualservice items-api -o jsonpath='{.spec.http[0].route[0].weight}/{.spec.http[0].route[1].weight}'; }
# Put the last good spec back, so the next run starts from a healthy stable.
apply_env() {
  k patch rollout items-api --type=json -p "[
    {\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/env\",\"value\":[
      {\"name\":\"APP_ENV\",\"value\":\"lab\"},
      {\"name\":\"FAULT_ERROR_RATE\",\"value\":\"$1\"},
      {\"name\":\"FAULT_DELAY\",\"value\":\"$2\"},
      {\"name\":\"RELEASE\",\"value\":\"$3\"}]}]" >/dev/null
}
wait_for() { # phase, timeout seconds
  local end=$((SECONDS + $2))
  until [[ "$(k get rollout items-api -o jsonpath='{.status.observedGeneration}')" == "$(k get rollout items-api -o jsonpath='{.metadata.generation}')" && "$(phase)" == "$1" ]]; do
    if [[ "$1" == Healthy && "$(phase)" == Degraded && $SECONDS -gt $((end - $2 + 20)) ]]; then
      echo "aborted while waiting for Healthy" >&2; return 1
    fi
    (( SECONDS < end )) || { echo "timed out waiting for $1, rollout is $(phase)" >&2; return 1; }
    echo "  t+$((SECONDS - start))s phase=$(phase) weights(stable/canary)=$(weights)"
    sleep 10
  done
}

[[ "$(phase)" == Healthy ]] || { echo "rollout is $(phase), want Healthy before injecting" >&2; exit 1; }
good=$(k get rollout items-api -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="RELEASE")].value}')
echo "release: $mode"
start=$SECONDS
apply_env "$rate" "$delay" "$mode-$(date +%s)"
sleep 5
wait_for "$want" 420
echo "result: $(phase) after $((SECONDS - start))s, weights(stable/canary)=$(weights)"
latest() { k get analysisrun --sort-by=.metadata.creationTimestamp -o jsonpath="{.items[-1:].status.$1}"; }
echo "last analysis: $(latest phase) $(latest message)"

if [[ "$want" == Degraded ]]; then
  [[ "$(weights)" == 100/0 ]] || { echo "FAIL: canary still takes traffic" >&2; exit 1; }
  # An abort for the wrong reason (no data, the other SLI) is not a pass.
  values=$(latest "metricResults[?(@.name==\"$sli\")].measurements[*].value")
  [[ "$(latest "metricResults[?(@.name==\"$sli\")].phase")" == Failed && "$values" == *[0-9]* ]] ||
    { echo "FAIL: expected $sli to fail on real samples, got: $values" >&2; exit 1; }
  echo "$sli failed, samples: $values"
  echo "restoring the last good release"
  apply_env 0 0s "${good}"
  wait_for Healthy 180
fi
echo PASS
