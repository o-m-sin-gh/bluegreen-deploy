# Deployment Targets & Operational Guide

This document provides complete instructions for running, exposing, and deploying the **Zero-Downtime Blue-Green Deployment System** across three operational levels:
1. **Level 1**: Local Laptop / Desktop (Primary grading and viva environment)
2. **Level 2**: Free Cloudflare Quick Tunnel (Public internet demonstration without router port-forwarding)
3. **Level 3 (Optional)**: Cloud Linux VM or GitHub Codespaces (Production-like remote deployment)

It also includes cloud architecture mapping, viva demonstration preparation, and a comprehensive troubleshooting matrix.

---

## Level 1: Local Docker (Primary Target)

This target runs entirely on your local machine using Docker Desktop / Docker Engine and Git Bash or WSL2.

### Step-by-Step Clean Setup

1. **Clone & Enter Repository**:
   ```bash
   git clone <your-repo-url> bluegreen-deploy
   cd bluegreen-deploy
   ```

2. **Configure Environment Variables**:
   ```bash
   cp .env.example .env
   # Verify PUBLIC_PORT=8080 or change if port 8080 is in use
   ```

3. **Ensure Proper Line Endings (CRLF Prevention)**:
   ```bash
   git config core.autocrlf false
   git checkout -- .
   ```

4. **Build & Start Services**:
   ```bash
   docker compose up -d --build
   ```

5. **Verify Stack Status**:
   ```bash
   bash scripts/status.sh
   ```

### Local Verification Checklist
- [ ] `docker compose ps` shows `bg_nginx`, `bg_app_blue`, and `bg_app_green` running.
- [ ] `http://localhost:8080/` loads in your web browser showing the Blue deployment banner.
- [ ] Direct curl inspection returns both headers:
  ```bash
  curl -I http://localhost:8080/
  # Expected: X-App-Version: 1.0.0 and X-App-Color: blue
  ```
- [ ] Upstream config points to Blue:
  ```bash
  cat nginx/conf.d/active_upstream.conf
  # Expected: server app_blue:8000;
  ```

---

## Level 2: Expose Local Nginx via Cloudflare Quick Tunnel

If you wish to demonstrate the live deployment over the public internet (e.g. from your phone or an external evaluator's browser) without paying for cloud hosting or modifying home router port-forwarding:

### Setup Instructions

1. **Download Cloudflared CLI**:
   - **Windows**: Download `cloudflared-windows-amd64.exe` from [Cloudflare Releases](https://github.com/cloudflare/cloudflared/releases) and rename it to `cloudflared.exe`. Place it in your PATH (or project root).
   - **macOS / Linux**: `brew install cloudflare/cloudflare/cloudflared` or download binary directly.

2. **Launch a Free Quick Tunnel**:
   ```bash
   cloudflared tunnel --url http://localhost:8080
   ```
   *No account, API token, login, or credit card required.*

3. **Access Public URL**:
   Cloudflare outputs a dynamic public URL:
   ```text
   +--------------------------------------------------------------------------------------------+
   |  Your quick Tunnel has been created! Visit it at (it may take some time to be reachable):  |
   |  https://random-words-subdomain.trycloudflare.com                                          |
   +--------------------------------------------------------------------------------------------+
   ```

4. **Run Live Deployment Over Internet**:
   Open that HTTPS URL on your smartphone browser or laptop. In your terminal, trigger a release:
   ```bash
   bash scripts/deploy.sh 2.0.0
   ```
   Refresh the phone browser: the page updates to **GREEN v2.0.0** instantly without 502/504 errors.

### Security Notes & Limitations
- **Ephemeral URL**: The `*.trycloudflare.com` subdomain is destroyed when the terminal process exits.
- **Traffic Tunneling**: All public traffic passes over an encrypted outbound HTTPS tunnel (port 7844 UDP/TCP) to Cloudflare's edge; no inbound ports are opened on your router.
- **Rate Limits**: Quick tunnels are intended for testing and demos; do not subject quick tunnels to sustained load tests like `k6` with 500+ VUs.

---

## Level 3 (Optional): Linux VM or GitHub Codespaces

To demonstrate the system on an external remote Linux host (e.g., AWS EC2 t3.micro, Oracle Cloud Free Tier, DigitalOcean Droplet, Hetzner, or GitHub Codespaces):

### Setup Instructions

1. **Provision VM**:
   - Choose Ubuntu 22.04 LTS or 24.04 LTS.
   - For free-tier instances: minimum 1 vCPU and 1 GB RAM (add a 1GB swapfile if building containers on low-RAM instances).

2. **Firewall / Security Group Rules (Strict Minimal Surface)**:
   - `Inbound 22/TCP`: Restricted **only** to your current home public IP (`<YOUR_IP>/32`).
   - `Inbound 8080/TCP`: Allowed from `0.0.0.0/0` (for public web access).
   - **Do NOT** expose ports `8000`, `5000`, or Docker daemon sockets.

3. **Install Docker Engine & Compose on VM**:
   ```bash
   sudo apt-get update
   sudo apt-get install -y ca-certificates curl gnupg
   sudo install -m 0755 -d /etc/apt/keyrings
   curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
   sudo chmod a+r /etc/apt/keyrings/docker.gpg

   echo \
     "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
     $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
     sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

   sudo apt-get update
   sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
   sudo usermod -aG docker $USER
   newgrp docker
   ```

4. **Clone and Deploy**:
   ```bash
   git clone <your-repo-url> bluegreen-deploy
   cd bluegreen-deploy
   cp .env.example .env
   docker compose up -d --build
   bash scripts/status.sh
   ```

5. **Cost Control & Clean-Up (Crucial)**:
   - When presentation/grading ends, stop and terminate resources:
     ```bash
     # Stop local containers
     docker compose down -v
     ```
   - In cloud provider dashboard: **Stop/Terminate instance** and release any associated Elastic IPs to prevent charges.

---

## How This Maps to a Real Cloud Architecture

In enterprise public cloud platforms (AWS, Azure, GCP), the exact mechanisms demonstrated in this project map directly to managed cloud building blocks:

```
+------------------------------------+-------------------------------------------+
| Local Project Component            | Cloud Native Counterpart (AWS / GCP / K8s)|
+------------------------------------+-------------------------------------------+
| Local Docker Host (laptop / VM)    | IaaS Instance (EC2 / Compute Engine)      |
|                                    | or Managed Node Group                     |
|                                    |                                           |
| Nginx Reverse Proxy Container      | Application Load Balancer (AWS ALB)       |
| (Rewrites active_upstream.conf     | / Cloud Load Balancing / K8s Ingress      |
|  & runs 'nginx -s reload')         | (Weighted Target Groups / Route53 DNS)    |
|                                    |                                           |
| app_blue & app_green containers    | Container Tasks (AWS ECS / Fargate)       |
| on internal bridge network         | or Kubernetes Deployments (Pods)          |
|                                    |                                           |
| Health check /health (HTTP 200)    | ALB Target Group Health Check Probe       |
| & timeout polling in deploy.sh     | or K8s ReadinessProbe / StartupProbe      |
|                                    |                                           |
| scripts/deploy.sh pipeline         | CI/CD Pipeline (GitHub Actions, GitLab    |
| (build -> healthcheck -> switch)   | CI, AWS CodeDeploy Blue/Green)            |
|                                    |                                           |
| scripts/rollback.sh                | Automated Rollback Trigger (CloudWatch    |
| (instant upstream reversal)        | Alarms / Failed Ingress Promotion)        |
|                                    |                                           |
| Cloudflare Tunnel                  | Public IP, Internet Gateway & Route53 DNS |
+------------------------------------+-------------------------------------------+
```

---

## Laptop Demo Checklist (Viva Day Preparation)

Before demonstrating your project to evaluators:

1. **Hardware & Power**:
   - [ ] Laptop plugged into AC power (prevents battery throttling and CPU clock slowdowns).
   - [ ] Windows power profile set to **Best Performance**.
   - [ ] Disable automatic sleep/screen lockout in Windows Settings (`Power & battery -> Screen and sleep -> Never while plugged in`).

2. **Network & Docker Health**:
   - [ ] Start Docker Desktop at least 5 minutes before demo.
   - [ ] Run `bash scripts/status.sh` to confirm all 3 containers are healthy.
   - [ ] Verify `http://localhost:8080/` renders cleanly in Chrome or Edge.

3. **Backup Fallback Strategy**:
   - [ ] Pre-record a 2-minute screen video showing:
     1. Running `monitor.py` alongside `scripts/deploy.sh`.
     2. Seamless transition from Blue to Green.
     3. Running `scripts/rollback.sh`.
     4. Failed deployment block with `FORCE_UNHEALTHY=true`.
   - Store the backup MP4 in `docs/demo-backup.mp4` on your desktop in case of Wi-Fi or laptop issues during the viva.

---

## Troubleshooting Guide

| Issue / Symptom | Root Cause | Solution |
| :--- | :--- | :--- |
| **`failed to connect to docker API: ... pipe not found`** | Docker Desktop engine is stopped or starting up. | Launch Docker Desktop from the Start menu. Wait until the status in the bottom left indicates "Engine running". |
| **`bind: address already in use: 0.0.0.0:8080`** | Another application (e.g. Jenkins, Tomcat, another Docker stack) is using host port 8080. | Change `PUBLIC_PORT=8081` in your `.env` file, then run `docker compose up -d`. |
| **`\r: command not found` or syntax errors in `.sh` scripts** | Windows CRLF line endings were checked out by Git. | Run `git config core.autocrlf false`, then convert scripts with `sed -i 's/\r$//' scripts/*.sh` or re-clone with `.gitattributes`. |
| **Cloudflare tunnel fails: `connection refused`** | Nginx is not running or listening on port 8080. | Verify local connectivity first: `curl http://localhost:8080/`. Make sure tunnel command uses exact local port: `cloudflared tunnel --url http://localhost:8080`. |
| **`nginx -t` fails during switch.sh** | Malformed syntax generated in `active_upstream.conf`. | `switch.sh` automatically restores `active_upstream.conf.bak`. Check syntax manually: `cat nginx/conf.d/active_upstream.conf`. Ensure upstream block contains valid server address. |
| **Idle container never becomes healthy (`TIMED OUT`)** | Container startup crashed or application port mismatch. | Inspect container logs: `docker logs bg_app_<color>`. Verify internal port 8000 is open and Gunicorn started. |
