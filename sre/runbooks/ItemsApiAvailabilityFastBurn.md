# ItemsApiAvailabilityFastBurn (page)

5xx ratio is over 14.4x budget (1h and 5m) or 6x (6h and 30m). At 14.4x a 30 day budget is gone in about 2 days.

1. Which version is failing? `kubectl -n <ns> get pods -o wide` and `curl .../version`.
2. Did a release just go out? Check `git log -5 -- k8s/overlays/`.
3. If yes, revert the tag commit and let Argo CD sync. In the lab: `kubectl argo rollouts abort items-api -n sre-demo`.
4. If no, read `kubectl -n <ns> logs deploy/items-api --since=15m`, check restarts and node pressure.

Done when the 5m ratio is under 1.44% and the alert resolves. Note the budget spent.
