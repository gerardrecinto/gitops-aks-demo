# ItemsApiLatencyFastBurn (page)

Share of requests over 250ms is over 14.4x budget (1h and 5m) or 6x (6h and 30m).

1. Check CPU throttling and memory against requests and limits: `kubectl -n <ns> top pods`.
2. Check restarts and recent releases: `git log -5 -- k8s/overlays/`.
3. Release related: revert the tag commit. Load related: raise replicas in the overlay, not with `kubectl scale` (self-heal puts it back).

Done when the 5m slow ratio is under 14.4% and falling, and the alert resolves.
