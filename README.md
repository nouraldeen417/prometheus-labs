# Lab: Monitoring with Prometheus, Node Exporter, and a Python App

This lab sets up Prometheus on a local Ubuntu machine (via Docker), installs Node Exporter on a separate Rocky Linux VM, and instruments a Flask app with custom metrics — then ties all three together as Prometheus scrape targets.

## Architecture

| Component | Host | Method |
|---|---|---|
| Prometheus | Ubuntu (local) | Docker container |
| Node Exporter | Rocky Linux VM | systemd service (binary) |
| Flask app + `/metrics` | Ubuntu (local) | Python venv |

---

## 01 — Install Prometheus (Docker on Ubuntu)

Create a config directory and a base `prometheus.yml`:

```bash
mkdir -p ~/prometheus
cd ~/prometheus
nano prometheus.yml
```

```yaml
global:
  scrape_interval: 15s

scrape_configs:
  - job_name: 'prometheus'
    static_configs:
      - targets: ['localhost:9090']
```

Run Prometheus, mounting the config into the container:

```bash
docker run -d \
  --name prometheus \
  -p 9090:9090 \
  -v ~/prometheus/prometheus.yml:/etc/prometheus/prometheus.yml \
  prom/prometheus
```

Verify the container is up:

```bash
docker ps
curl localhost:9090
```
![alt text](./screenshots/promethus-install.png) 

---

## 02 — Install Node Exporter (Rocky VM)

Download and install the binary:

```bash
cd /tmp
wget https://github.com/prometheus/node_exporter/releases/download/v1.8.2/node_exporter-1.8.2.linux-amd64.tar.gz
tar -xzf node_exporter-1.8.2.linux-amd64.tar.gz
sudo mv node_exporter-1.8.2.linux-amd64/node_exporter /usr/local/bin/
sudo chmod +x /usr/local/bin/node_exporter
sudo restorecon -v /usr/local/bin/node_exporter   # SELinux context fix, Rocky-specific
```

Create a dedicated user and systemd service:

```bash
sudo useradd -rs /bin/false node_exporter
```

```bash
sudo tee /etc/systemd/system/node_exporter.service > /dev/null <<EOF
[Unit]
Description=Node Exporter
After=network.target

[Service]
User=node_exporter
ExecStart=/usr/local/bin/node_exporter

[Install]
WantedBy=multi-user.target
EOF
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now node_exporter
sudo systemctl status node_exporter
```

Open the firewall port (Rocky uses firewalld):

```bash
sudo firewall-cmd --permanent --add-port=9100/tcp
sudo firewall-cmd --reload
```

Confirm metrics are exposed locally and remotely:

```bash
curl localhost:9100/metrics
```

```bash
# from the Ubuntu host
curl http://<rocky-vm-ip>:9100/metrics
```

![alt text](./screenshots/node-exporter.png) 

---

## 03 — Monitor the Rocky VM in Prometheus

Add a scrape job for Node Exporter in `~/prometheus/prometheus.yml`:

```yaml
scrape_configs:
  - job_name: 'prometheus'
    static_configs:
      - targets: ['localhost:9090']

  - job_name: 'rocky-node'
    static_configs:
      - targets: ['<rocky-vm-ip>:9100']
```

Reload Prometheus config without restarting the container:

```bash
docker kill --signal=HUP prometheus
```

Confirm the reload applied:

```bash
curl localhost:9090/api/v1/status/config
```



---

## 05 — Monitor the Python app

`python-app.py`:

```python
from flask import Flask, Response
from prometheus_client import Counter, generate_latest, CONTENT_TYPE_LATEST

app = Flask(__name__)

requests_total = Counter(
    'app_requests_total',
    'Total requests'
)

@app.route('/')
def home():
    requests_total.inc()
    return "Hello ITI to python app with prometheus monitoring"


@app.route('/metrics')
def metrics():
    return Response(
        generate_latest(),
        mimetype=CONTENT_TYPE_LATEST
    )


if __name__ == '__main__':
    app.run(host='0.0.0.0', port=5000)
```

### Set up the venv and dependencies

```bash
cd ~/python-with-client-liberary
python3 -m venv venv
source venv/bin/activate
pip install flask prometheus_client
```

### Run the app

```bash
python3 python-app.py
```


Test locally:

```bash
curl localhost:5000/
curl localhost:5000/metrics
```



### Add the Flask app as a Prometheus target

```yaml
  - job_name: 'flask-app'
    static_configs:
      - targets: ['<ubuntu-host-ip>:5000']
```



Reload Prometheus:

```bash
docker kill --signal=HUP prometheus
```

Verify Targets

![alt text](./screenshots/targets.png)
---

## Verification — PromQL queries

Run these in the Prometheus UI under **Graph** (`http://<ubuntu-ip>:9090/graph`) to confirm each piece is actually working end to end.

### General target health

```promql
up
```
Should return `1` for all three jobs: `prometheus`, `rocky-node`, `flask-app`. A `0` means that target is down — check the Targets page error column.

```promql
up{job="rocky-node"}
```
Confirms specifically that Node Exporter is being scraped successfully.

```promql
up{job="flask-app"}
```
Confirms the Flask app target is up.

![alt text](./screenshots/query1.png)

### Rocky VM (Node Exporter) checks

```promql
node_load1
```
Current 1-minute load average on the Rocky VM — proves real host metrics are flowing in.

```promql
node_memory_MemAvailable_bytes
```
Available memory in bytes.
![alt text](./screenshots/query3.png)
```promql
100 - (avg(rate(node_cpu_seconds_total{mode="idle"}[5m])) * 100)
```
Approximate CPU usage percentage over the last 5 minutes.

```promql
node_filesystem_avail_bytes{mountpoint="/"}
```
Available disk space on the root filesystem.

![alt text](./screenshots/query2.png)

### Flask app checks

```promql
app_requests_total
```
![alt text](./screenshots/query4.png)
Raw cumulative counter value — should increase each time you `curl localhost:5000/` or refresh the page in a browser.

```promql
rate(app_requests_total[1m])
```
![alt text](./screenshots/query5.png)
Requests per second over the last minute — the standard way to read a Counter rather than the raw cumulative number.

```promql
increase(app_requests_total[5m])
```
![alt text](./screenshots/query6.png)
Total number of requests in the last 5 minutes.

To generate traffic for these to show something meaningful before taking a screenshot:

```bash
for i in {1..20}; do curl -s localhost:5000/ > /dev/null; sleep 1; done
```
---

## lab-2 — Run java + node js  + cAdvisor (Docker Compose)

```bash
docker compose up -d
```

---

## 03 — Verify Targets

```bash
curl localhost:9090/api/v1/targets
```

Or open `http://localhost:9090/targets` in browser.

---

## 04 — PromQL

```promql
up
```

![alt text](./screenshots/all%20targets.png)

---

# Final Lab: Pushgateway, Alertmanager, Grafana, cAdvisor, and App Monitoring

## Architecture

```
lab/
├──
│  ├── docker-compose.yml       # prometheus + pushgateway + alertmanager + grafana + cadvisor
│  ├── prometheus.yml
│  ├── alert-rules.yml
│  └── alertmanager.yml
└── apps/
    ├── python-app.py
    ├── docker-compose.yml       # nodejs + java
    ├── spring-prometheus-demo/
    └── nodejs-app-for-prometheus/
    
```

---

## 01 — Start Monitoring Stack

```bash
docker compose up -d
```


---

## 02 — Start Apps

```bash
cd ./apps
docker compose up -d
```

![alt text](./screenshots/docker.png)

---

## 03 — Pushgateway

Run the script to push metrics:

```bash
bash script-pushgw.sh
```

Verify metrics were pushed at `http://localhost:9091`

Or via curl:
```bash
curl http://localhost:9091/metrics | grep system_load
```

Query in Prometheus `http://localhost:9090/graph`:
```promql
system_load
memory_used_kb
disk_used_percent
```



---

## 04 — Verify All Targets

Go to `http://localhost:9090/targets` — all targets should be **UP**.

```promql
up
```
![alt text](./screenshots/targets2.png)

---

## 05 — Alertmanager

Alert rules are in `alert-rules.yml` and fire based on pushed metrics:

| Alert | Condition |
|---|---|
| HighCPULoad | `system_load > 2` |
| HighMemoryUsage | `memory_used_kb > 1500000` |
| HighDiskUsage | `disk_used_percent > 80` |

To trigger manually, lower threshold in `alert-rules.yml` temporarily:
```yaml
expr: system_load > 0.1
```

Reload Prometheus:
```bash
docker kill --signal=HUP prometheus
```

Check alerts firing at `http://localhost:9090/alerts`

![alt text](./screenshots/alarms.png)

---

## 06 — Notifications

Alerts are sent to **Slack**, **Telegram**, and **Gmail** via `alertmanager.yml`.

Verify Alertmanager received alerts at `http://localhost:9093`

```bash
docker logs alertmanager
```

![alt text](./screenshots/mail.png)
![alt text](./screenshots/slack.png)
![alt text](./screenshots/telegram.jpeg)

---

## 07 — Grafana

Open `http://localhost:3000` — default login: `admin / admin`

1. Add Prometheus as data source: `http://prometheus:9090`
2. Create dashboard with panels:
   - `system_load`
   - `memory_used_kb`
   - `disk_used_percent`
   - `up` — all targets health

![alt text](./screenshots/grafana.png)

