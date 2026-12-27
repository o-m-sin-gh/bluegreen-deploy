# Zero-Downtime Blue-Green Deployment System

[![Architecture: Blue-Green](https://img.shields.io/badge/Architecture-Blue--Green-2563eb.svg)](#architecture)
[![Proxy: Nginx Alpine](https://img.shields.io/badge/Proxy-Nginx%20Alpine-009639.svg)](https://nginx.org)
[![Runtime: Docker Compose](https://img.shields.io/badge/Container-Docker%20Compose-2496ED.svg)](https://docker.com)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

An enterprise-grade, lightweight, zero-downtime deployment system built with **Flask**, **Gunicorn**, **Nginx**, and **Docker Compose**. Features automated pre-cutover health probing, atomic Nginx upstream switching via graceful reload, instant rollback capabilities, and an automated benchmarking suite providing empirical proof of zero packet loss.

---

## 1. Problem Statement

Traditional application deployments utilize an **in-place stop-and-restart** mechanism. When deploying a new software version:
1. The currently active application process is terminated.
2. The server pulls and builds the new release binaries or container images.
3. The new process initializes and establishes database/network connections.

During this initialization window—which often lasts anywhere from 5 to 60 seconds—incoming user requests encounter `HTTP 502 Bad Gateway`, connection timeouts, or dropped TCP connections. In production, this causes failed user transactions, shopping cart drops, and service-level agreement (SLA) breaches.

**The Solution**: This project implements a **Blue-Green Deployment Architecture** behind an Nginx reverse proxy. A new release is built and started on the idle container environment, verified against internal health checks and smoke tests, and traffic is atomically rerouted with zero dropped connections using Nginx's master-worker graceful reload.

---

## 2. Architecture & Traffic Flow

Only Nginx publishes a port on the host (`PUBLIC_PORT`, default `8080`). Both application containers (`app_blue` and `app_green`) exist solely on an isolated internal Docker bridge network without direct host port exposure.

```mermaid
flowchart TD
    Client["Client / Web Browser / Monitor"] -->|":8080"| HostPort["Host Port 8080"]
    
    subgraph Host ["Host Machine (Laptop / Linux VM)"]
        HostPort -->|TCP 80| Nginx["bg_nginx (nginx:alpine)"]
        
        subgraph InternalNetwork ["Internal Docker Bridge Network (app_network)"]
            Nginx -.->|"Reads upstream target"| UpstreamConf["active_upstream.conf\n(bind-mounted)"]
            Nginx -->|"Proxy: http://live"| UpstreamRouter{"Upstream Cluster"}
            
            UpstreamRouter -->|"Active Route (server app_blue:8000)"| Blue["bg_app_blue\n(Flask + Gunicorn)\nInternal Port 8000\n[NO HOST PORT]"]
            UpstreamRouter -.->|"Idle / Standby (app_green:8000)"| Green["bg_app_green\n(Flask + Gunicorn)\nInternal Port 8000\n[NO HOST PORT]"]
        end
    end
    
    subgraph Orchestration ["Deployment Pipeline (scripts/)"]
        Deploy["deploy.sh"] -->|"1. Rebuild & start"| Green
        Deploy -->|"2. Poll /health 200"| Green
        Deploy -->|"3. Smoke test"| Green
        Deploy -->|"4. Execute switch.sh"| Switch["switch.sh"]
        Switch -->|"5. Rewrite upstream & nginx -t"| UpstreamConf
        Switch -->|"6. nginx -s reload"| Nginx
    end
```

---

## 3. Technology Stack

- **Application Layer**: Python 3.11, Flask 3.0.3, Gunicorn 22.0.0 (production WSGI server with 2 worker processes).
- **Reverse Proxy & Load Balancer**: Nginx (`nginx:alpine`), master-worker process architecture supporting zero-downtime graceful configuration reloads.
- **Container Infrastructure**: Docker Engine & Docker Compose with custom bridge network isolation.
- **Automation & Orchestration**: Bash scripts with strict defensive flags (`set -euo pipefail`).
- **Measurement & Load Testing**: Python 3 (`requests`, `matplotlib`), k6 (50 concurrent virtual users).

---

## 4. Repository Structure

```text
bluegreen-deploy/
├── app/
│   ├── app.py                   # Stateless Flask application with custom headers & /health
│   ├── requirements.txt         # Flask & Gunicorn dependencies
│   ├── Dockerfile               # Multi-stage/lean Python 3.11-slim container
│   └── templates/
│       └── index.html           # High-contrast live dashboard visualizing active color
├── nginx/
│   └── conf.d/
│       ├── default.conf         # Main proxy logic, client headers, and timeouts
│       └── active_upstream.conf # Atomically rewritten upstream target (server app_blue:8000)
├── scripts/
│   ├── common.sh                # Shared helper: records deployed versions in .env
│   ├── deploy.sh                # 6-step zero-downtime blue-green deployment pipeline
│   ├── switch.sh                # Atomic upstream rewrite, nginx -t test, and graceful reload
│   ├── rollback.sh              # Instant rollback back to previous standby container
│   ├── status.sh                # Stack status inspector reporting health and versions
│   └── naive_deploy.sh          # Traditional stop-and-restart deployment (for comparison)
├── tools/
│   ├── monitor.py               # Real-time HTTP prober logging status & latency to CSV
│   ├── analyze.py               # Generates latency charts & markdown comparison tables
│   ├── k6_stress.js             # 50-VU concurrent load test script
│   ├── run_experiment.sh        # Automated benchmark test harness
│   └── README.md                # Experiment execution instructions
├── docs/
│   ├── architecture.md          # In-depth architectural & sequence diagrams
│   ├── deployment-targets.md    # Local, Cloudflare Tunnel, and Linux VM guides
│   ├── service-selection.md     # Strategy & proxy selection matrix, limitations
│   ├── results.md               # Empirical benchmark evaluation report
│   ├── cost-analysis.md         # Resource economics and cloud cost calculator
│   ├── demo-script.md           # 8-minute timed live viva demo plan
│   ├── presentation-outline.md  # 12-slide presentation structure with speaker notes
│   └── viva.md                  # 20 likely viva examination questions & answers
├── docker-compose.yml           # Multi-container service definitions & networking
├── .env.example                 # Environment variable template
├── .gitattributes               # Line-ending enforcement (LF on shell scripts)
├── .gitignore                   # Excludes logs, scratch data, and local environments
├── LICENSE                     # MIT license
└── README.md                    # Master documentation
```

---

## 5. Quick Start (Level 1: Local Docker)

### Prerequisites
- Docker Desktop or Docker Engine installed and running.
- Git Bash / WSL2 / Linux shell.

### 1. Launch the Stack
```bash
# Copy default environment configuration
cp .env.example .env

# Build and start services in the background
docker compose up -d --build

# Verify container status
bash scripts/status.sh
```
Open **`http://localhost:8080/`** in your browser to view the active application dashboard.

---

## 6. Deployment & Rollback Usage

### Deploying a New Version
```bash
bash scripts/deploy.sh 2.0.0
```
**Automated Execution Pipeline**:
1. Detects currently active color (e.g. `BLUE`) and selects idle target (`GREEN`).
2. Builds and launches the idle container with version `2.0.0`.
3. Polls the idle container's internal `/health` endpoint until HTTP 200 is confirmed.
4. Executes an automated smoke test verifying response version payload.
5. Invokes `switch.sh`: backs up config, updates upstream to `app_green:8000`, verifies syntax (`nginx -t`), and gracefully reloads Nginx (`nginx -s reload`).
6. Verifies public endpoint through port 8080. The previous container remains running on standby for instant rollback.

### Instant Rollback
```bash
bash scripts/rollback.sh
```
Instantly re-points Nginx traffic back to the standby container with zero downtime.

### Testing Deployment Failure Safety (Chaos Injection)
```bash
FORCE_UNHEALTHY=true bash scripts/deploy.sh 3.0.0
```
Simulates an application startup crash. The healthcheck timeout trips, the deployment aborts with code 1, and live traffic remains safely on the active container untouched.

---

## 7. How to Run the Downtime Experiment

To empirically prove zero downtime compared to traditional deployments:

1. **Install Python dependencies**:
   ```bash
   pip install requests matplotlib
   ```
2. **Run Naive Stop-and-Restart Benchmark**:
   ```bash
   bash tools/run_experiment.sh naive 2.1.0
   ```
3. **Run Blue-Green Zero-Downtime Benchmark**:
   ```bash
   bash tools/run_experiment.sh bluegreen 3.0.0
   ```
4. **Generate Comparison Graph & Statistics**:
   ```bash
   python tools/analyze.py --naive tools/data/naive.csv --bluegreen tools/data/bluegreen.csv --output-dir tools/data
   ```

---

## 8. Empirical Benchmark Results

*Measured on 27 December 2026 with `tools/run_experiment.sh` (one run each, 0.5s probes). Full report: [docs/results.md](docs/results.md).*

| Metric | Naive Stop-and-Restart | Blue-Green Deployment | Absolute Improvement |
| :--- | :---: | :---: | :---: |
| **Total Probes Sent** | 36 | 50 | — |
| **Failed Requests (502 / Drops)** | 2 | 0 | 2 fewer failed requests |
| **Failure Rate (%)** | 5.56% | 0.00% | 5.56 percentage points |
| **Longest Continuous Outage (s)**| 5.04s | 0.00s | 5.04s outage eliminated |
| **Average Latency (ms)** | 23.13 ms | 18.46 ms | — |
| **95th Percentile (p95) Latency**| 37.60 ms | 34.11 ms | — |

Visual comparison chart generated at: `tools/data/latency_comparison.png`.
