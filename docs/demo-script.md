# 8-Minute Live Demonstration Script (Viva / Presentation)

This script provides an exact minute-by-minute blueprint for demonstrating the **Zero-Downtime Blue-Green Deployment System** to evaluators. 

---

## Demo Schedule & Speaking Points

```
[00:00 - 01:00]  Architecture & Network Isolation
[01:00 - 02:00]  Baseline State Inspection (v1.0.0 Blue)
[02:00 - 03:30]  Live Probing & Zero-Downtime Release (v2.0.0 Green)
[03:30 - 04:30]  Instant Rollback Demonstration
[04:30 - 06:00]  Automated Failure Safety Block (Chaos Injection)
[06:00 - 07:00]  Empirical Downtime Proof (Naive vs. Blue-Green Chart)
[07:00 - 08:00]  Examiner Q&A / Wrap-up
```

---

### Phase 1: Architecture & Isolation (Minute 00:00 - 01:00)
- **Action**: Open terminal and display the running containers:
  ```bash
  docker compose ps
  ```
- **Speaking Point**:
  > *"Good morning. In this cloud computing case study, we demonstrate an enterprise-grade Zero-Downtime Blue-Green Deployment System. As shown in Docker Compose, the system consists of three containers on an isolated internal bridge network. Notice that only Nginx exposes a host port (8080). Neither `app_blue` nor `app_green` exposes any public ports directly to the host. Nginx serves as our reverse proxy, reading its upstream routing from an isolated configuration file `active_upstream.conf`."*

---

### Phase 2: Baseline State Inspection (Minute 01:00 - 02:00)
- **Action**: Run `bash scripts/status.sh` and open `http://localhost:8080/` in your browser.
- **Speaking Point**:
  > *"Running `status.sh` shows that our active upstream is currently routed to BLUE, running version 1.0.0. When we view the browser dashboard at localhost:8080, we see the blue banner, container ID, and server timestamp. Every response returns custom HTTP headers: `X-App-Version: 1.0.0` and `X-App-Color: blue`."*

---

### Phase 3: Live Probing & Zero-Downtime Cutover (Minute 02:00 - 03:30)
- **Action**: 
  1. Open a split terminal window.
  2. In **Terminal 1**, start the probe client:
     ```bash
     python tools/monitor.py --url http://localhost:8080/ --output tools/data/demo_live.csv
     ```
  3. In **Terminal 2**, execute the deployment:
     ```bash
     bash scripts/deploy.sh 2.0.0
     ```
- **Speaking Point**:
  > *"In Terminal 1, our monitor probes the public endpoint twice every second. In Terminal 2, `deploy.sh` executes our release pipeline: it detects that BLUE is live, rebuilds and spins up the idle container GREEN with version 2.0.0, polls its internal `/health` probe until healthy, runs a smoke test, and then calls `switch.sh`. Notice Terminal 1: the colour and version toggle from BLUE to GREEN seamlessly. Zero dropped packets, zero 502 errors, and unbroken 200 OK responses throughout the deployment."*

---

### Phase 4: Instant Rollback (Minute 03:30 - 04:30)
- **Action**: In Terminal 2, run:
  ```bash
  bash scripts/rollback.sh
  ```
- **Speaking Point**:
  > *"Because Blue-Green maintains the standby instance alive, we can perform a fast zero-cost rollback if a production defect is discovered post-release. Executing `rollback.sh` triggers `nginx -s reload` pointing back to `app_blue:8000`. As you can see on the live monitor, traffic switches back to BLUE within a few seconds with zero downtime."*

---

### Phase 5: Automated Failure Blocking (Minute 04:30 - 06:00)
- **Action**: In Terminal 2, trigger a simulated failing deployment:
  ```bash
  FORCE_UNHEALTHY=true bash scripts/deploy.sh 3.0.0
  ```
- **Speaking Point**:
  > *"Next, we test failure safety. What happens if a developer pushes code that crashes or fails startup healthchecks? By setting `FORCE_UNHEALTHY=true`, the idle container returns HTTP 503. The deployment script polls the healthcheck, reaches the timeout, and immediately aborts with an exit code 1. Crucially, Nginx upstream configuration is never modified. Live user traffic on BLUE continues operating completely undisturbed."*

---

### Phase 6: Empirical Proof & Evaluation (Minute 06:00 - 07:00)
- **Action**: Open the generated chart `tools/data/latency_comparison.png` on screen.
- **Speaking Point**:
  > *"To empirically prove zero downtime, we benchmarked our Blue-Green deployment against a traditional naive stop-and-restart deployment (`naive_deploy.sh`). The top panel illustrates the traditional deployment: stopping the container introduces a multi-second outage gap where all clients experience connection refused or HTTP 502 errors. The bottom panel illustrates our Blue-Green deployment: response latency averages about 18ms, with 100% availability across the entire cutover boundary."*

---

### Phase 7: Examiner Q&A (Minute 07:00 - 08:00)
- **Speaking Point**:
  > *"Thank you. I am ready to answer any questions regarding the Nginx configuration, bash scripting safeguards, container networking, or cloud migration paths."*
