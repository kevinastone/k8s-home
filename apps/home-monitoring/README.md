# Home Monitoring

This app ingests Zigbee IoT telemetry into ClickHouse via Vector and provisions home environment and power monitoring dashboards into Grafana.

## Overview

- **Source Metrics**: Sensor and power readings published by `zigbee2mqtt` to `pgmqtt` (`zigbee2mqtt/+`), ingested by [`home-monitoring-vector`](helmrelease.yaml) ([`config/vector.yaml`](config/vector.yaml)), and stored in ClickHouse (`metrics.zigbee2mqtt`, schema managed via [`migrations/`](migrations/)).
- **Templating**: The dashboard is modeled in **[CUE](https://cuelang.org/)** under [`dashboards/home.cue`](dashboards/home.cue), providing strongly-typed, reusable components for room cards and power tiles without hand-writing monolithic JSON files.
- **GitOps & Deployment**: The compiled [`dashboards/home.json`](dashboards/home.json) is packaged into a Kubernetes `ConfigMap` labeled `grafana_dashboard: "true"` by [`kustomization.yaml`](kustomization.yaml). Grafana's sidecar automatically discovers this ConfigMap across namespaces and imports it.

## Dashboard Components

The dashboard provides:

1. **Room Environment Cards** (Bedroom, Office, Living Room):
   - Stat panels with sparklines for **Temperature** (`°F`), **Humidity** (`%`), and **Pressure** (`inHg`).
   - 24-hour temperature history graph (matching the Lovelace graph footer).
1. **Device Power Tiles**:
   - Power stat panels with sparklines in Watts (`W`) for **Rack Power**, **Media Power**, and **Desk Power**.
1. **Appliance Status**:
   - **Washing Machine**: Binary state indicator (`Idle` / `Running`) derived from `laundry_power_power > 10W`.

## Re-generating Dashboards

Whenever you update [`dashboards/home.cue`](dashboards/home.cue), re-generate the JSON dashboard using:

```bash
build-dashboards apps/home-monitoring/dashboards
```

See the [main repository README](../../README.md#grafana-dashboards-cue) for full instructions on building CUE dashboards and formatting.
