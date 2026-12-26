# Monitoring with Node Exporter, Prometheus and Grafana

## Flow

```
Node(s) → Node Exporter (:9100) → Prometheus (:9090) → Grafana (:3000, UI dashboard)
```

- Node Exporter runs on every node.
- Prometheus scrapes and stores the metrics.
- Grafana visualizes them.

## Components

| Component     | Role                                | Runs on    | Port |
|---------------|-------------------------------------|------------|------|
| Node Exporter | Exposes OS and hardware metrics     | Every node | 9100 |
| Prometheus    | Metrics collection and storage      | Monitor    | 9090 |
| Grafana       | Dashboards                          | Monitor    | 3000 |

**Monitor server:** `192.168.100.40`

---

## Step 1: Install Node Exporter (on each node)

### 1.1 Download and extract

```bash
cd /opt
sudo wget https://github.com/prometheus/node_exporter/releases/download/v1.13.1/node_exporter-1.13.1.linux-amd64.tar.gz
sudo tar -xvf node_exporter-1.13.1.linux-amd64.tar.gz
sudo mv node_exporter-1.13.1.linux-amd64 node_exporter
```

### 1.2 Create the service user

```bash
sudo useradd --no-create-home --shell /bin/false node_exporter
sudo chown -R node_exporter:node_exporter /opt/node_exporter
```

### 1.3 Create the service file

```bash
sudo vim /etc/systemd/system/node_exporter.service
```

```ini
[Unit]
Description=Prometheus Node Exporter
After=network.target

[Service]
User=node_exporter
ExecStart=/opt/node_exporter/node_exporter --web.listen-address=0.0.0.0:9100

[Install]
WantedBy=multi-user.target
```

### 1.4 Start and verify

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now node_exporter
sudo systemctl status node_exporter
curl http://<node-ip>:9100/metrics
```

Expected: the service shows `active (running)`, and `curl` prints lines beginning with `# HELP` and `# TYPE`.

---

## Step 2: Install Prometheus (on the monitor server)

### 2.1 Download and extract

```bash
cd /opt
sudo wget https://github.com/prometheus/prometheus/releases/download/v3.17.0/prometheus-3.17.0.linux-amd64.tar.gz
sudo tar -xvf prometheus-3.17.0.linux-amd64.tar.gz
sudo mv prometheus-3.17.0.linux-amd64 prometheus
```

### 2.2 Configure Prometheus

```bash
sudo vim /opt/prometheus/prometheus.yml
```

```yaml
global:
  scrape_interval: 15s

scrape_configs:
  - job_name: 'node_exporter'
    static_configs:
      - targets:
          - "<node1-ip>:9100"
          - "<node2-ip>:9100"
```

Replace the placeholders with your node IPs. YAML is indentation-sensitive, so use spaces, not tabs.

### 2.3 Check the configuration and run

```bash
cd /opt/prometheus
./promtool check config prometheus.yml
sudo ./prometheus --config.file=prometheus.yml
```

Expected: `promtool` reports `SUCCESS`, and Prometheus logs that it is ready to receive web requests.

Open `http://192.168.100.40:9090`, then go to **Status → Target health**. Each node should show **UP**.

The process runs in the foreground, so keep this terminal open, or use the service below.

### 2.4 Optional: run Prometheus as a service

Stop the foreground process with `Ctrl+C` first.

```bash
sudo vim /etc/systemd/system/prometheus.service
```

```ini
[Unit]
Description=Prometheus
After=network.target

[Service]
WorkingDirectory=/opt/prometheus
ExecStart=/opt/prometheus/prometheus --config.file=/opt/prometheus/prometheus.yml --storage.tsdb.path=/opt/prometheus/data

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now prometheus
sudo systemctl status prometheus
```

This runs as root, which is acceptable for a lab. In production, use a dedicated user.

---

## Step 3: Install Grafana (on the monitor server, Ubuntu/Debian)

### 3.1 Install prerequisites

```bash
sudo apt-get update
sudo apt-get install -y apt-transport-https wget gnupg
```

### 3.2 Import the GPG key

```bash
sudo mkdir -p /etc/apt/keyrings/
wget -q -O - https://apt.grafana.com/gpg.key | gpg --dearmor | sudo tee /etc/apt/keyrings/grafana.gpg > /dev/null
```

### 3.3 Add the stable repository

```bash
echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" | sudo tee /etc/apt/sources.list.d/grafana.list
```

### 3.4 Install and start

```bash
sudo apt-get update
sudo apt-get install -y grafana
sudo systemctl daemon-reload
sudo systemctl enable --now grafana-server
sudo lsof -i :3000
```

Expected: `lsof` shows a `grafana` process in the `LISTEN` state.

### 3.5 Log in

Open `http://192.168.100.40:3000`.

- Username: `admin`
- Password: `admin`

Set a new password when prompted.

---

## Step 4: Connect Grafana to Prometheus

1. Go to **Connections → Data sources → Add data source**.
2. Select **Prometheus**.
3. Set the URL to `http://192.168.100.40:9090`.
4. Click **Save & test**. It should report success.

---

## Troubleshooting

| Problem | Check |
|---|---|
| Target shows **DOWN** | `sudo systemctl status node_exporter` on the node, then `curl http://<node-ip>:9100/metrics` from the monitor |
| Web page does not open | Allow the port, for example `sudo ufw allow 9100/tcp` (likewise 9090 and 3000) |
| Service fails to start | `sudo journalctl -u <service-name> -n 50` |
