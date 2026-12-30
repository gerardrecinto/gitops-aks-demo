# ItemsApiMetricsAbsent (page)

Prometheus has had no `http_requests_total{job="items-api"}` for 10 minutes. The other four alerts cannot fire while this is true.

1. Is the app up? `kubectl -n <ns> get pods` and `curl .../health`.
2. Is it scraped? Prometheus UI, Status, Targets, job `items-api`.
3. App down: treat as an outage and follow the availability runbook. App up: fix the scrape config or network policy.

Done when the series is back and the alert resolves.
