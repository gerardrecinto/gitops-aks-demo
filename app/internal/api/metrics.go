package api

import (
	"math/rand/v2"
	"net/http"
	"strconv"
	"time"

	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promhttp"
)

// Fault makes a release misbehave on purpose, for the canary abort experiment.
// The zero value does nothing.
type Fault struct {
	ErrorRate float64       // fraction of requests answered with a 500, 0 to 1
	Delay     time.Duration // added to every request
}

// instrument counts and times the routes that the SLOs cover. /health and
// /metrics stay out, so probes and scrapes cannot pad the success ratio.
func instrument(reg prometheus.Registerer, fault Fault) func(route string, next http.HandlerFunc) http.Handler {
	requests := prometheus.NewCounterVec(prometheus.CounterOpts{
		Name: "http_requests_total",
		Help: "Requests by route and status code.",
	}, []string{"route", "code"})
	duration := prometheus.NewHistogramVec(prometheus.HistogramOpts{
		Name:    "http_request_duration_seconds",
		Help:    "Request duration by route.",
		Buckets: []float64{0.01, 0.05, 0.1, 0.25, 0.5, 1, 2.5},
	}, []string{"route"})
	reg.MustRegister(requests, duration)

	return func(route string, next http.HandlerFunc) http.Handler {
		// Create the series at zero so the first error shows up in rate().
		for _, code := range []int{http.StatusOK, http.StatusInternalServerError} {
			requests.WithLabelValues(route, strconv.Itoa(code))
		}
		h := func(w http.ResponseWriter, r *http.Request) {
			time.Sleep(fault.Delay)
			if fault.ErrorRate > 0 && rand.Float64() < fault.ErrorRate {
				http.Error(w, "injected fault", http.StatusInternalServerError)
				return
			}
			next(w, r)
		}
		labels := prometheus.Labels{"route": route}
		return promhttp.InstrumentHandlerDuration(duration.MustCurryWith(labels),
			promhttp.InstrumentHandlerCounter(requests.MustCurryWith(labels), http.HandlerFunc(h)))
	}
}
