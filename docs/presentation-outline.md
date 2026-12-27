# 12-Slide Presentation Outline (Viva & Case Study)

This document provides a complete slide-by-slide structure, bullet points, and word-for-word speaker notes for your college presentation.

---

### Slide 1: Title & Project Overview
- **Header**: Zero-Downtime Blue-Green Deployment System
- **Sub-header**: An Empirical Evaluation of Continuous Availability using Containerized Reverse Proxies
- **Key Details**: Course: Cloud Computing Case Study | Stack: Flask, Gunicorn, Nginx, Docker Compose
- **Speaker Notes**:
  > *"Good morning respected evaluators. Today I present my cloud computing case study: a Zero-Downtime Blue-Green Deployment System. We will explore how containerized environments behind a reverse proxy can achieve true 100% uptime during software releases, backed by empirical benchmark data."*

---

### Slide 2: The Problem: Traditional Deployment Downtime
- **Key Points**:
  - In-place stop-and-restart deployments cause unavoidable service blackouts (5 to 60 seconds).
  - Clients experience `HTTP 502 Bad Gateway`, connection resets, and dropped transactions.
  - Rollbacks are agonizingly slow because the broken release must be completely rebuilt or redeployed.
- **Speaker Notes**:
  > *"Traditional deployments stop the running application before starting the new version. During this rebuild and initialization window, all incoming user traffic fails. In business environments, even a 10-second outage translates to abandoned purchases, lost revenue, and damaged customer trust."*

---

### Slide 3: Functional & Non-Functional Requirements
- **Key Points**:
  - **Functional**: Automated idle environment build, pre-switch health check, atomic upstream switch, instant rollback.
  - **Non-Functional**: Zero dropped requests ($0.00\%$ failure rate), lightweight RAM footprint ($< 200\text{ MB}$), runs locally on any laptop.
  - **Security**: Ingress isolation—application containers must never expose ports directly to the host.
- **Speaker Notes**:
  > *"Our system was engineered under strict constraints: it must guarantee zero dropped requests, support instant rollbacks, run smoothly on an ordinary laptop with low memory, and expose only Nginx to the host while keeping backends isolated."*

---

### Slide 4: Architectural Design & Network Isolation
- **Key Points**:
  - Ingress: Host port 8080 forwards strictly to Nginx container port 80.
  - Backends: `app_blue` and `app_green` reside solely on an internal Docker bridge network (`app_network`).
  - Decoupled Configuration: `active_upstream.conf` is bind-mounted and isolated from `default.conf`.
- **Speaker Notes**:
  > *"Here is our architecture diagram. Notice the security boundary: neither Blue nor Green publishes host ports. Only Nginx is accessible from the outside. Furthermore, Nginx references an isolated configuration file, active_upstream.conf, which allows us to safely re-point traffic without risking corruption of the main server block."*

---

### Slide 5: Service Selection & Cloud Model Mapping
- **Key Points**:
  - **Cloud Model**: Implemented at the IaaS layer for full transparency of process signals and TCP handling.
  - **Containers vs. VMs**: Docker gives 2-second spin-ups and 50MB RAM usage vs. 2 minutes and 2GB for VMs.
  - **Nginx vs. Cloud ALB**: Cutover in about a second through a local reload vs. 30-second cloud API propagation delays.
- **Speaker Notes**:
  > *"We mapped our components to cloud primitives: Docker containers represent microservice tasks, while Nginx acts as our Application Load Balancer. We chose Docker over VMs because containers share the host kernel, enabling us to run both colors simultaneously in under 150MB of RAM."*

---

### Slide 6: Application Implementation & Dynamic Headers
- **Key Points**:
  - Stateless Flask application served by Gunicorn WSGI (2 workers).
  - Every HTTP response dynamically injects `X-App-Version` and `X-App-Color`.
  - Dedicated `/health` endpoint returning HTTP 200/503.
  - Multi-worker safe chaos testing hook via `/tmp/unhealthy`.
- **Speaker Notes**:
  > *"The application is stateless and includes an after_request hook that tags every outgoing HTTP packet with the exact version and color that served it. It exposes a fast /health probe used by our deployment pipeline to verify readiness before any traffic is switched."*

---

### Slide 7: Automated Deployment Pipeline (6-Step Flow)
- **Key Points**:
  1. Detect live color $\rightarrow$ select idle target.
  2. Rebuild and launch idle container with new version.
  3. Poll internal `/health` probe until HTTP 200 is confirmed.
  4. Perform smoke test verifying reported version string.
  5. Atomic switch: rewrite upstream file, test syntax (`nginx -t`), reload Nginx (`nginx -s reload`).
  6. Verify public endpoint.
- **Speaker Notes**:
  > *"Our release pipeline executes in six disciplined steps. If any step fails—such as a healthcheck timeout or syntax error—the script immediately aborts, leaving live traffic running on the active color untouched."*

---

### Slide 8: Security & Defensiveness in Automation
- **Key Points**:
  - Strict Bash flags: `set -euo pipefail` prevents silent script failures.
  - Safe Nginx Reload: Automatic configuration rollback (`active_upstream.conf.bak`) if `nginx -t` fails.
  - No secrets in code: Strict `.gitignore` and `.env.example` templates.
  - CRLF cross-platform safety: `.gitattributes` enforces Unix LF endings.
- **Speaker Notes**:
  > *"Our scripts utilize set -euo pipefail, ensuring that any unhandled error immediately stops execution. Before Nginx reloads, switch.sh makes a backup copy of the upstream file and runs nginx -t. If invalid syntax is detected, it restores the backup and exits non-zero."*

---

### Slide 9: Live Demonstration Blueprint
- **Key Points**:
  - Live probe monitor polling `http://localhost:8080/` twice per second.
  - Seamless release from Blue v1.0.0 to Green v2.0.0.
  - Instant rollback back to Blue v1.0.0.
  - Chaos injection test (`FORCE_UNHEALTHY=true`) demonstrating automated cutover blocking.
- **Speaker Notes**:
  > *"During our live demo, we run our Python monitor alongside the deployment. As we deploy version 2, the monitor displays an uninterrupted stream of HTTP 200 OK responses, shifting from Blue to Green with zero dropped requests. We then demonstrate fast rollback and automated failure blocking."*

---

### Slide 10: Empirical Results & Downtime Comparison
- **Key Points**:
  - Naive Stop-and-Restart: 5-second outage, 2 failed probes, 5.56% failure rate.
  - Blue-Green Deployment: 0.0s outage, 0 dropped probes, 0.00% failure rate (100% uptime).
  - Consistent latency: Mean latency maintained at ~18ms throughout the release.
- **Speaker Notes**:
  > *"Here are our benchmark results comparing both approaches. The naive deployment caused a 5-second outage during container restart. In contrast, our Blue-Green system achieved a 0.00% error rate and complete elimination of downtime, as verified by our automated analysis charts."*

---

### Slide 11: Resource Economics & Cloud Cost Analysis
- **Key Points**:
  - Running two colors requires **extra memory (RAM), NOT an extra server**.
  - Standby container consumes only ~56MB of RAM and near-0% CPU.
  - Cost comparison: Fits comfortably inside free-tier or roughly $6/mo VMs.
  - Downtime elimination ROI vastly exceeds memory overhead costs.
- **Speaker Notes**:
  > *"A key takeaway is resource economics: running two colors does not mean paying for a second physical server. Because containers share the host kernel, the idle color consumes about 56MB of RAM while idle. That represents less than 1% of a standard laptop or VM, making zero downtime virtually free to achieve."*

---

### Slide 12: Architectural Limitations & Future Work
- **Key Points**:
  - **Database Migration**: Requires the Expand-and-Contract schema pattern to preserve backward compatibility.
  - **Single Point of Failure**: Host hardware failure takes down both instances (mitigated by multi-AZ cloud deployments).
  - **Future Work**: Automated error-threshold rollbacks, weighted canary traffic splitting (10% $\rightarrow$ 90%), and Kubernetes migration.
- **Speaker Notes**:
  > *"In conclusion, while our prototype delivers zero downtime for stateless services, enterprise systems must address database backward compatibility using the Expand-and-Contract pattern. Future extensions include automated rollbacks triggered by error rates and weighted canary traffic routing. Thank you; I welcome your questions."*
