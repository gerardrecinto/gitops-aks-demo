# SRE lab

Two SLOs on items-api, burn rate alerts on their error budgets, and an Istio canary that aborts itself. Runs on kind. Never run on Azure: Argo CD does not sync this directory.

## SLOs

| SLI | Target over 30 days | Budget |
|---|---|---|
| requests to `/api/items` and `/version` that are not 5xx | 99.9% | 43 minutes of full outage |
| the same requests served in under 250ms | 99% | 1% may be slow |

| Alert | Fires when burn is over | Severity |
|---|---|---|
| [ItemsApiAvailabilityFastBurn](runbooks/ItemsApiAvailabilityFastBurn.md) | 14.4x on 1h and 5m, or 6x on 6h and 30m | page |
| [ItemsApiAvailabilitySlowBurn](runbooks/ItemsApiAvailabilitySlowBurn.md) | 3x on 1d and 2h, or 1x on 3d and 6h | ticket |
| [ItemsApiLatencyFastBurn](runbooks/ItemsApiLatencyFastBurn.md) | same as fast burn, slow requests | page |
| [ItemsApiLatencySlowBurn](runbooks/ItemsApiLatencySlowBurn.md) | same as slow burn, slow requests | ticket |
| [ItemsApiMetricsAbsent](runbooks/ItemsApiMetricsAbsent.md) | no metrics for 10 minutes | page |

The long window says the burn is real. The short window lets the alert clear soon after the fix.

## Canary

Argo Rollouts moves Istio weights: 10%, analysis, 50%, analysis, 100%. Each analysis samples the canary's success ratio (needs 99%) and share under 250ms (needs 95%) four times. Two bad samples abort, and the weights go back to 100/0. No traffic or NaN counts as bad.

## Failure injection

`FAULT_ERROR_RATE` and `FAULT_DELAY` make a release misbehave. Hypothesis: a bad canary is aborted before it gets more than 10% of traffic, with no human action. [experiment.sh](experiment.sh) asserts it.

```sh
make sre-test                        # docker
make sre-up                          # docker, kind, kubectl, istioctl
make sre-experiment MODE=errors      # or latency, or good
make sre-down
```

CI runs all of it on every change to `sre/` ([workflow](../.github/workflows/sre.yml)). One [run](https://github.com/gerardrecinto/gitops-aks-demo/actions/runs/52840376452) on a GitHub runner:

| Release | Outcome | Time |
|---|---|---|
| good | promoted | 223s |
| errors | aborted on success-ratio, samples 0.84 and 0.63 | 68s |
| latency | aborted on fast-ratio, samples 0.41 and 0 | 77s |

## Trade-offs

| Chose | Over | Why | Cost | Flip when |
|---|---|---|---|---|
| Request based SLOs | time based uptime | one bad minute at peak weighs more than one at 3am | quiet services swing hard on a few errors | traffic is too low for a ratio to mean much |
| 99.9% | 99.95% | one node, no multi zone, a higher target would be fiction | users get 43 minutes of budget, not 21 | the service runs on more than one zone |
| Multiwindow burn rate | a static 5xx threshold | pages track budget spend and clear fast | more rules, and long windows misfire on a new Prometheus with little history | never for paging |
| App metrics for alerts | mesh metrics | works on the AKS setup, which has no Istio | misses requests that never reach a pod | Istio is on the real cluster |
| Envoy caller metrics for canary | the canary's own metrics | a broken pod still gets counted | only covers callers inside the mesh | traffic enters through a gateway: use its metrics |
| Argo Rollouts | Flagger | Argo CD is already here, same CRD habits | Deployment becomes a Rollout | the Deployment must stay untouched |
| Fail closed on no data | pass on no data | an unmeasured canary is unknown | a quiet service needs synthetic load to ship | never for prod |
| Fault knob in the app | Istio fault injection | hits only the canary pods | test code ships in the binary | the fault is between services, not inside one |

## Limits

- The lab Prometheus keeps 2 hours, so the 30 day budget rules only mean something in the promtool tests.
- No Alertmanager: alerts fire in Prometheus and go nowhere.
- Nothing here has run on AKS.
