# Network UPS Tools (NUT)

Monitors the homelab UPS via `upsd` and exports Prometheus metrics via `prometheus-nut-exporter`.

## Architecture

- **NUT Server (`upsd`):** Exposed on port `3493` via LoadBalancer `ups.k8s.kevinastone.com` (`192.168.122.93`) for read-only LAN monitoring and in-cluster via `network-ups-tools.network-ups-tools.svc:3493` (PeaNUT).
- **Metrics Exporter (`prometheus-nut-exporter`):** Exposed on port `9199` via an internal `ClusterIP` service (`network-ups-tools-metrics`) and scraped by VictoriaMetrics via `ServiceMonitor`.
- **Admin Credentials (`external-secret.yaml`):** `Secret/network-ups-tools-users` is generated once in-cluster (`ClusterGenerator/password-alphanumeric`, `refreshPolicy: CreatedOnce`) and mounted at `/etc/nut/upsd.users` with `actions = SET` and `instcmds = ALL`. Read-only monitoring (`upsc`, PeaNUT, exporter) requires no credentials.

## Manual Parameter Changes & Instant Commands

`upsrw` and `upscmd` do not read credentials from environment variables. Retrieve the password locally or extract it from `/etc/nut/upsd.users` inside the pod:

```bash
# View generated upsd.users locally
kubectl view-secret -n network-ups-tools network-ups-tools-users upsd.users

# Run upscmd or upsrw inside the network-ups-tools container
kubectl exec -it -n network-ups-tools deploy/network-ups-tools -c app -- sh
upscmd -u root -p "$(awk -F'= ' '/password/{print $2}' /etc/nut/upsd.users)" ups@localhost <command>
upsrw -u root -p "$(awk -F'= ' '/password/{print $2}' /etc/nut/upsd.users)" -s <var>=<val> ups@localhost
```
