# ItemsApiLatencySlowBurn (ticket)

Share of requests over 250ms is over 3x budget (1d and 2h) or 1x (3d and 6h).

1. p99 by route: `histogram_quantile(0.99, sum by (le, route) (rate(http_request_duration_seconds_bucket{job="items-api"}[6h])))`.
2. Compare with request rate. Latency that tracks traffic means capacity. Latency that stepped up at one time means a change.
3. Open a ticket with both graphs.

Done when the 6h slow ratio is under 1%.
