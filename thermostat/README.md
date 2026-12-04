# thermostat

Local web UI for a Tuya Wi-Fi thermostat (category `wk`, "M6", model `82_B`),
talking to it directly on the LAN (Tuya protocol 3.4); no Smart Life app.

## Setup

1. Pair the thermostat once with Smart Life, link the account to a cloud
   project on iot.tuya.com, and get the device's `local_key`
   (`python -m tinytuya wizard`).
2. Create `.env` (gitignored):

   ```
   DEVICE_ID=<device id>
   DEVICE_IP=<thermostat LAN IP>
   LOCAL_KEY=<local key>
   DEVICE_VERSION=3.4
   ```

3. Run:

   ```
   python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
   .venv/bin/python server.py --port 8080
   ```

   Open `http://<this-machine>:8080` on a phone on the same Wi-Fi.

Re-pairing the thermostat changes `LOCAL_KEY`.

## Go CLI via the Tuya Cloud API (works from anywhere)

```
go build -o thermo ./cmd/thermo
./thermo status
./thermo set 21.5
./thermo collect -every 5m          # push to Grafana Cloud
./thermo collect -once -dry-run     # print the Influx line instead
```

`.env` keys: `CLIENT_ID`, `CLIENT_SECRET` (iot.tuya.com cloud project),
`DEVICE_ID`, optional `TUYA_REGION` (default `eu`), `DEVICE_NAME` (tag,
default `home`), and for `collect`: `GRAFANA_INFLUX_URL`, `GRAFANA_USER`,
`GRAFANA_TOKEN`.

Grafana Cloud stores the series as `thermostat_temp_current`,
`thermostat_temp_set`, `thermostat_on`, `thermostat_manual`
(label `device`).

Dashboard: Grafana → Dashboards → New → Import → upload
`dashboards/thermostat.json`, pick the Prometheus data source.

## Data points

| DP | code | notes |
|---|---|---|
| 1 | switch | on/off |
| 2 | mode | `auto` (schedule) / `manual` |
| 16 | temp_set | target, °C ×10, 0.5 °C steps |
| 19 | upper_temp | max allowed target, ×10 |
| 24 | temp_current | measured, ×10 |
| 26 | lower_temp | min allowed target, ×10 |
| 27 | temp_correction | calibration offset |
| 36 | valve_state | open/close (not reported by this unit so far) |
| 40 | child_lock | |
| 43 | sensor_choose | `in` / `out` |
| 45 | fault | bitmap e1/e2 |
| 52 | backlight | |
| 103, 104, 106 | ? | undocumented: `False`, `weekend`, `5` |
