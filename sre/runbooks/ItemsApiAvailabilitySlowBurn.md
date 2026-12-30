# ItemsApiAvailabilitySlowBurn (ticket)

5xx ratio is over 3x budget (1d and 2h) or 1x (3d and 6h). Nobody gets paged. It still ends the month over budget.

1. Split by route: `sum by (route, code) (rate(http_requests_total{job="items-api"}[6h]))`.
2. Line up the start time with deploys, node upgrades and dependency changes.
3. Open a ticket with the query, the start time and `items_api:availability_budget_remaining:30d`.

Done when the fix is merged and the 6h ratio is under 0.1%.
