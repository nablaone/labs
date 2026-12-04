// Package grafana pushes metrics to Grafana Cloud through its
// Influx line-protocol endpoint (ends up as Prometheus metrics).
package grafana

import (
	"fmt"
	"io"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"time"
)

type Pusher struct {
	URL   string // e.g. https://influx-prod-XX-prod-eu-west-0.grafana.net/api/v1/push/influx/write
	User  string // metrics instance ID (numeric)
	Token string // access policy token with metrics:write
	HTTP  *http.Client
}

// Line formats one Influx line: measurement,tags fields timestamp.
// Grafana stores each numeric field as <measurement>_<field>.
func Line(measurement string, tags map[string]string, fields map[string]float64, ts time.Time) string {
	var b strings.Builder
	b.WriteString(measurement)
	for _, k := range sortedKeys(tags) {
		fmt.Fprintf(&b, ",%s=%s", k, escape(tags[k]))
	}
	b.WriteByte(' ')
	for i, k := range sortedKeys(fields) {
		if i > 0 {
			b.WriteByte(',')
		}
		fmt.Fprintf(&b, "%s=%g", k, fields[k])
	}
	fmt.Fprintf(&b, " %d", ts.UnixNano())
	return b.String()
}

// WriteURL accepts either the Influx write URL or the stack's Prometheus URL
// as shown on grafana.com (https://prometheus-prod-NN-....grafana.net[/api/prom])
// and returns the Influx write endpoint.
func WriteURL(raw string) (string, error) {
	u, err := url.Parse(strings.TrimSpace(raw))
	if err != nil || u.Host == "" {
		return "", fmt.Errorf("grafana: bad URL %q", raw)
	}
	if h, ok := strings.CutPrefix(u.Host, "prometheus-"); ok {
		u.Host = "influx-" + h
	}
	if !strings.HasSuffix(u.Path, "/influx/write") {
		u.Path = "/api/v1/push/influx/write"
	}
	return u.String(), nil
}

func (p *Pusher) Push(lines ...string) error {
	hc := p.HTTP
	if hc == nil {
		hc = &http.Client{Timeout: 15 * time.Second}
	}
	target, err := WriteURL(p.URL)
	if err != nil {
		return err
	}
	req, err := http.NewRequest("POST", target, strings.NewReader(strings.Join(lines, "\n")))
	if err != nil {
		return err
	}
	req.SetBasicAuth(p.User, p.Token)
	req.Header.Set("Content-Type", "text/plain")
	resp, err := hc.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode/100 != 2 {
		body, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		return fmt.Errorf("grafana: HTTP %d: %s", resp.StatusCode, body)
	}
	return nil
}

func escape(s string) string {
	return strings.NewReplacer(" ", `\ `, ",", `\,`, "=", `\=`).Replace(s)
}

func sortedKeys[V any](m map[string]V) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return keys
}
