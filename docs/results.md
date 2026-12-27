# Empirical Results & Technical Evaluation

This document serves as the formal technical evaluation report for the **Zero-Downtime Blue-Green Deployment System**. All measurements were taken on 27 December 2026 on a Windows 11 laptop running Docker Desktop, with one run per experiment.

---

## 1. Naive vs. Blue-Green Deployment Comparison

*Measurements obtained by running `tools/monitor.py` (polling at 0.5s intervals) against `scripts/naive_deploy.sh` and `scripts/deploy.sh`.*

| Benchmark Metric | Naive Stop-and-Restart Deployment | Blue-Green Zero-Downtime Deployment | Absolute Improvement |
| :--- | :---: | :---: | :---: |
| **Total Probes Sent** | 36 | 50 | — |
| **Successful Requests (200 OK)** | 34 | 50 | — |
| **Failed Requests (502 / Drop)** | 2 | 0 | 2 fewer failed requests |
| **Error / Failure Rate (%)** | 5.56% | 0.00% | 5.56 percentage points |
| **Longest Continuous Outage (s)**| 5.04s | 0.00s | 5.04s outage eliminated |
| **Average Latency (ms)** | 23.13 ms | 18.46 ms | — |
| **Median (p50) Latency (ms)** | 17.17 ms | 16.76 ms | — |
| **95th Percentile (p95) Latency**| 37.60 ms | 34.11 ms | — |
| **99th Percentile (p99) Latency**| 123.42 ms | 38.92 ms | — |

**Reading the numbers**
- The outage is wall-clock time from the first failed probe to the next successful one. Only 2 probes failed because each one waited up to 2s before giving up, so the failure rate understates the downtime.
- Outage length varies between runs. Two other naive runs on the same laptop were down for about 9s.

---

## 2. Blue-Green Deployment Pipeline Step Timings

*Measured durations recorded by `scripts/deploy.sh` for each phase of the zero-downtime release pipeline:*

| Pipeline Step | Description / Action | Measured Duration (seconds) |
| :--- | :--- | :---: |
| **Step 1: Detection** | Detects active color & calculates idle target | 1s |
| **Step 2: Build & Launch** | Rebuilds & starts idle container with new version (image layers cached) | 4s |
| **Step 3: Health Probe** | Polls idle container `/health` until HTTP 200 | 1s |
| **Step 4: Smoke Test** | Validates response headers and version payload | 1s |
| **Step 5: Upstream Switch**| Validates syntax (`nginx -t`) & reloads Nginx | ~5s (remainder of total) |
| **Step 6: Public Verify** | Verifies public endpoint through the public port | <1s |
| **Total Pipeline Duration** | **End-to-end deployment completion time** | **12s** |

---

## 3. Instant Rollback Performance

*Measured time to execute `scripts/rollback.sh` when reverting traffic back to the standby instance:*

| Action | Description | Measured Duration |
| :--- | :--- | :---: |
| **Target Pre-Check** | Validates standby container is alive & healthy | 1,400 ms |
| **Config Backup & Rewrite** | Rewrites `active_upstream.conf` | 135 ms |
| **Nginx Syntax & Reload** | `nginx -t` validation & `nginx -s reload` | 1,474 ms |
| **End-to-End Rollback Time** | **Time from running `rollback.sh` to verified recovery** | **3.8s** |

Traffic reached the restored version about 0.8s after the reload command was issued. In a separate check, probing every 0.03s throughout a rollback recorded 289 requests and 0 failures. Much of the time is probably `docker exec` start-up on Windows rather than Nginx itself. Another rollback on the same laptop took 6s.

---

## 4. Resource Utilization & System Footprint

*Measured via `docker stats --no-stream` under steady-state operation:*

| Container Name | Service Role | CPU Usage (%) | Memory Usage (MB) | Memory Limit / Max |
| :--- | :--- | :---: | :---: | :---: |
| `bg_nginx` | Reverse Proxy & Routing | 0.00% | 8.3 MB | No limit set |
| `bg_app_blue` | Flask Instance (Blue) | 0.02% | 55.2 MB | No limit set |
| `bg_app_green` | Flask Instance (Green) | 0.03% | 56.1 MB | No limit set |
| **Total Stack Footprint** | **All three services combined** | **0.05%** | **119.6 MB** | **< 200 MB Target (met)** |

---

## 5. Visual Artifacts
- Comparison Plot: `tools/data/latency_comparison.png`
- Probe Data Logs: `tools/data/naive.csv` and `tools/data/bluegreen.csv`
