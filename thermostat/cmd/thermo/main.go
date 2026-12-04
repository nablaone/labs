// thermo: control a Tuya thermostat through the Tuya Cloud API and
// push its readings to Grafana Cloud.
//
//	thermo status             show current state
//	thermo set 21.5           set target temperature (°C)
//	thermo collect [-every 5m] [-once] [-dry-run]
//	                          read state, push to Grafana Cloud
package main

import (
	"bufio"
	"context"
	"flag"
	"fmt"
	"log"
	"math"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"time"

	"thermostat/grafana"
	"thermostat/tuya"
)

func main() {
	log.SetFlags(log.LstdFlags)
	if len(os.Args) < 2 {
		usage()
	}
	loadEnv(".env")

	client, err := tuya.New(envOr("TUYA_REGION", "eu"), mustEnv("CLIENT_ID"), mustEnv("CLIENT_SECRET"))
	if err != nil {
		log.Fatal(err)
	}
	dev := mustEnv("DEVICE_ID")

	switch os.Args[1] {
	case "status":
		cmdStatus(client, dev)
	case "set":
		cmdSet(client, dev, os.Args[2:])
	case "collect":
		cmdCollect(client, dev, os.Args[2:])
	default:
		usage()
	}
}

func usage() {
	fmt.Fprintln(os.Stderr, `usage:
  thermo status
  thermo set <°C>
  thermo collect [-every 5m] [-once] [-dry-run]`)
	os.Exit(2)
}

// reading is the subset of the thermostat state we care about.
type reading struct {
	On      bool
	Mode    string
	Current float64
	Target  float64
	Min     float64
	Max     float64
	Raw     map[string]any
}

func read(c *tuya.Client, dev string) (reading, error) {
	s, err := c.Status(dev)
	if err != nil {
		return reading{}, err
	}
	r := reading{Raw: s, Min: 5, Max: 35}
	r.On, _ = s["switch"].(bool)
	r.Mode, _ = s["mode"].(string)
	r.Current = tenths(s["temp_current"])
	r.Target = tenths(s["temp_set"])
	if v := tenths(s["lower_temp"]); v > 0 {
		r.Min = v
	}
	if v := tenths(s["upper_temp"]); v > 0 {
		r.Max = v
	}
	return r, nil
}

// tenths converts Tuya's ×10 integer temperatures to °C.
func tenths(v any) float64 {
	f, ok := v.(float64) // JSON numbers decode to float64
	if !ok {
		return math.NaN()
	}
	return f / 10
}

func cmdStatus(c *tuya.Client, dev string) {
	r, err := read(c, dev)
	if err != nil {
		log.Fatal(err)
	}
	onoff := "off"
	if r.On {
		onoff = "on"
	}
	fmt.Printf("room    %.1f °C\ntarget  %.1f °C  (range %.0f–%.0f)\npower   %s\nmode    %s\n",
		r.Current, r.Target, r.Min, r.Max, onoff, r.Mode)
	if os.Getenv("VERBOSE") != "" {
		fmt.Printf("raw     %v\n", r.Raw)
	}
}

func cmdSet(c *tuya.Client, dev string, args []string) {
	if len(args) != 1 {
		usage()
	}
	t, err := strconv.ParseFloat(strings.Replace(args[0], ",", ".", 1), 64)
	if err != nil {
		log.Fatalf("bad temperature %q", args[0])
	}
	r, err := read(c, dev)
	if err != nil {
		log.Fatal(err)
	}
	if t < r.Min || t > r.Max {
		log.Fatalf("%.1f °C is outside the allowed range %.0f–%.0f", t, r.Min, r.Max)
	}
	raw := int(math.Round(t*2)) * 5 // 0.5 °C steps, stored ×10
	if err := c.Send(dev, tuya.Command{Code: "temp_set", Value: raw}); err != nil {
		log.Fatal(err)
	}
	fmt.Printf("target %.1f → %.1f °C\n", r.Target, float64(raw)/10)
	if !r.On {
		fmt.Println("note: thermostat is switched off")
	}
	if r.Mode == "auto" {
		fmt.Println("note: thermostat is in schedule mode; the schedule may override this")
	}
}

func cmdCollect(c *tuya.Client, dev string, args []string) {
	fs := flag.NewFlagSet("collect", flag.ExitOnError)
	every := fs.Duration("every", 5*time.Minute, "poll interval")
	once := fs.Bool("once", false, "collect one sample and exit")
	dry := fs.Bool("dry-run", false, "print lines instead of pushing")
	fs.Parse(args)

	var p *grafana.Pusher
	if !*dry {
		p = &grafana.Pusher{
			URL:   mustEnv("GRAFANA_INFLUX_URL"),
			User:  mustEnv("GRAFANA_USER"),
			Token: mustEnv("GRAFANA_TOKEN"),
		}
	}
	name := envOr("DEVICE_NAME", "home")

	sample := func() {
		r, err := read(c, dev)
		if err != nil {
			log.Printf("read: %v", err)
			return
		}
		fields := map[string]float64{
			"temp_set": r.Target,
			"on":       b2f(r.On),
			"manual":   b2f(r.Mode == "manual"),
		}
		if !math.IsNaN(r.Current) {
			fields["temp_current"] = r.Current
		}
		line := grafana.Line("thermostat", map[string]string{"device": name}, fields, time.Now())
		if *dry {
			fmt.Println(line)
			return
		}
		if err := p.Push(line); err != nil {
			log.Printf("push: %v", err)
			return
		}
		log.Printf("pushed room=%.1f target=%.1f", r.Current, r.Target)
	}

	sample()
	if *once {
		return
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	tick := time.NewTicker(*every)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
			sample()
		}
	}
}

func b2f(b bool) float64 {
	if b {
		return 1
	}
	return 0
}

// loadEnv reads KEY=VALUE lines; real environment variables win.
func loadEnv(path string) {
	f, err := os.Open(path)
	if err != nil {
		return
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		k, v, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		k, v = strings.TrimSpace(k), strings.Trim(strings.TrimSpace(v), `"'`)
		if _, set := os.LookupEnv(k); !set {
			os.Setenv(k, v)
		}
	}
}

func mustEnv(k string) string {
	v := os.Getenv(k)
	if v == "" {
		log.Fatalf("missing %s (set it in .env or the environment)", k)
	}
	return v
}

func envOr(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}
