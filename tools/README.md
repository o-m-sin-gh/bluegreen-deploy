# Performance & Zero-Downtime Verification Tools

This folder provides automated measurement and load-testing scripts to **empirically prove** zero downtime in the Blue-Green deployment architecture compared to traditional in-place restarts.

---

## Tool Overview

| Tool | Purpose | Tech Stack |
| :--- | :--- | :--- |
| `tools/monitor.py` | High-frequency HTTP prober (polls every 0.5s, logs status, latency, headers to CSV) | Python 3, `requests` |
| `scripts/naive_deploy.sh` | Simulates conventional stop-and-restart deployment to produce a comparison baseline | Bash, Docker Compose |
| `scripts/deploy.sh` | Zero-downtime blue-green release with pre-switch healthchecks and graceful reload | Bash, Nginx, Docker |
| `tools/analyze.py` | Generates comparison charts (`latency_comparison.png`) and Markdown tables | Python 3, `matplotlib` |
| `tools/k6_stress.js` | High-concurrency stress test (50 Virtual Users over 60s) validating cutover resilience | k6 |

---

## Step-by-Step Experiment Procedure

### Prerequisites
Install local Python analysis dependencies:
```bash
pip install requests matplotlib
```

---

### Experiment A: Measure Traditional (Naive) Deployment Downtime

1. Ensure the stack is running:
   ```bash
   bash scripts/status.sh
   ```
2. Start the probe monitor in Terminal 1 (recording to `tools/data/naive.csv`):
   ```bash
   python tools/monitor.py --url http://localhost:8080/ --output tools/data/naive.csv
   ```
3. In Terminal 2, trigger the naive stop-and-restart deployment:
   ```bash
   bash scripts/naive_deploy.sh 2.5.0
   ```
4. Observe the red `HTTP 502` / Connection Refused errors appearing in the monitor terminal during the container rebuild window.
5. Once the deployment script finishes restoring service, press `Ctrl+C` in Terminal 1.

---

### Experiment B: Measure Zero-Downtime Blue-Green Deployment

1. Start the probe monitor in Terminal 1 (recording to `tools/data/bluegreen.csv`):
   ```bash
   python tools/monitor.py --url http://localhost:8080/ --output tools/data/bluegreen.csv
   ```
2. In Terminal 2, trigger the blue-green deployment:
   ```bash
   bash scripts/deploy.sh 3.0.0
   ```
3. Observe that all probes maintain `HTTP 200 OK` continuously. When traffic switches, the monitored `Color` and `Ver` change seamlessly from one request to the next without a single dropped packet.
4. Once the deployment concludes, press `Ctrl+C` in Terminal 1.

---

### Experiment C: Analyze & Generate Comparison Artifacts

Generate the comparative chart and Markdown statistics:
```bash
python tools/analyze.py --naive tools/data/naive.csv --bluegreen tools/data/bluegreen.csv --output-dir tools/data
```

This generates:
- `tools/data/latency_comparison.png`: Dual-panel timeline showing outage gaps vs seamless cutover.
- Markdown summary table ready for viva presentation and report submission.

---

### Optional Experiment D: High Concurrency Test with k6

To prove zero packet loss under heavy concurrent traffic (50 concurrent users):
```bash
k6 run tools/k6_stress.js
```
While k6 is running (e.g., at second 20), run `bash scripts/deploy.sh 3.1.0` in another terminal.
Confirm that k6 reports `http_req_failed: 0.00%`.
