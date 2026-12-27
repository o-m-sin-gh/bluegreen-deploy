# Cloud Service Models, Service Selection & Architectural Analysis

This document provides in-depth technical analysis covering:
1. **Cloud Service Model Mapping (IaaS vs. PaaS vs. SaaS)**
2. **Reverse Proxy vs. Managed Cloud Load Balancer (Nginx vs. AWS ALB)**
3. **Containerization vs. Virtual Machines (Docker vs. VMs)**
4. **Deployment Strategy Selection Matrix**
5. **Reverse Proxy / Load Balancer Selection Matrix**
6. **Current Architectural Limitations & Future Work**

---

## 1. Cloud Service Model Mapping (IaaS vs. PaaS vs. SaaS)

Where does this project sit within the classical cloud computing hierarchy?

```
+-----------------------------------------------------------------------------+
| SaaS (Software as a Service)                                                |
| End-user application consumers. Not applicable to this DevOps pipeline.      |
+-----------------------------------------------------------------------------+
| PaaS (Platform as a Service)                                                |
| Managed container platforms (AWS App Runner, Heroku, Google Cloud Run)      |
| Abstracts load balancer configuration and container runtime entirely.       |
+-----------------------------------------------------------------------------+
| IaaS (Infrastructure as a Service) <--- PROJECT LIVES HERE                  |
| Raw virtualized compute (EC2 / Compute Engine) where the engineer configures|
| the reverse proxy (Nginx), networking bridges, and container orchestration. |
+-----------------------------------------------------------------------------+
```

| Evaluation Dimension | IaaS Implementation (This Project) | PaaS Counterpart (e.g. AWS App Runner / Heroku) |
| :--- | :--- | :--- |
| **Control & Transparency**| Complete visibility into Nginx reloads, upstream files, and TCP handling. Ideal for learning & viva. | "Black box"; routing and switching logic hidden behind proprietary platform algorithms. |
| **Operational Overhead** | Higher (engineer maintains Docker daemon, Linux OS security, and bash deployment scripts). | Zero infrastructure maintenance (managed by cloud provider). |
| **Cost Predictability** | Fixed, low monthly virtual machine cost regardless of traffic volume. | Scales dynamically with request volume; risk of unexpected cloud billing spikes. |
| **Portability** | 100% portable: runs identically on local laptop, bare metal, AWS, Azure, or Hetzner. | Vendor locked to the platform's proprietary deployment manifest and ecosystem. |

---

## 2. Nginx vs. Managed Cloud Load Balancers (AWS ALB / GCP Cloud LB)

In an enterprise cloud migration, why might an organization choose self-hosted Nginx versus a Managed Cloud Load Balancer?

| Architectural Criterion | Self-Hosted Nginx (Our Architecture) | Managed Cloud Load Balancer (e.g. AWS ALB) |
| :--- | :--- | :--- |
| **Hosting Model** | Container running on the same host or VM | Fully managed multi-AZ cloud appliance |
| **Failover / Cutover Mechanism**| Rewrites `active_upstream.conf` + executes `nginx -s reload` | Modifies Target Group Routing Rules or Weighted Listener Rules via Cloud API |
| **Cutover Latency** | **About 1 second (measured)** via local process signal | **Slow (10 to 60 seconds)** due to API propagation and DNS convergence |
| **Infrastructure Cost** | **$0.00** extra (runs in 15 MB RAM on existing host) | **~$16 / month** base charge + LCU usage fees |
| **High Availability (HA)**| Bound to the single host VM (SPOF unless clustered) | High availability across multiple Availability Zones built-in |
| **Verdict** | **Best for cost-constrained, low-latency, and local demonstrator environments.** | **Best for hyperscale production with distributed multi-AZ worker nodes.** |

---

## 3. Containerization vs. Virtual Machines (Docker vs. VMs)

Why deploy Blue and Green as **Docker containers** rather than separate Virtual Machines?

| Comparison Factor | Docker Containers (Chosen) | Virtual Machines (VMs) |
| :--- | :--- | :--- |
| **Startup / Spin-up Time** | **1 to 3 seconds** (processes fork on host kernel) | **45 to 120 seconds** (full OS boot, kernel initialization, systemd) |
| **Memory Footprint (Idle)**| **~50 MB RAM per instance** | **1024 MB to 2048 MB RAM per VM** (guest OS kernel overhead) |
| **Resource Efficiency** | Enables Blue-Green on a standard 8GB RAM laptop | Requires running 3 full operating systems; throttles laptop resources |
| **Image Portability** | Single lightweight `Dockerfile` based on `python:3.11-slim` | Multi-gigabyte VM disk images (.vmdk / .qcow2 / AMI) |
| **Rollback Agility** | Instantaneous container swap via reverse proxy | Requires DNS switching or heavy virtual router reconfiguration |

---

## 1. System Architecture & Isolation Model

```mermaid
flowchart TD
    Client["Client / Web Browser / Monitor"] -->|":PUBLIC_PORT (8080)"| HostPort["Host Port 8080"]
    
    subgraph Host ["Host Machine (Laptop / VM)"]
        HostPort -->|TCP 80| Nginx["bg_nginx Container\n(nginx:alpine)"]
        
        subgraph DockerBridge ["Internal Docker Bridge Network (app_network)"]
            Nginx -.->|"Reads upstream target"| Conf["active_upstream.conf\n(bind-mounted)"]
            Nginx -->|"Proxy: http://live"| LiveRoute{"Live Upstream"}
            
            LiveRoute -->|"Active (server app_blue:8000)"| Blue["bg_app_blue\n(Flask + Gunicorn)\nInternal Port 8000\n[NO HOST PORT]"]
            LiveRoute -.->|"Standby / Target"| Green["bg_app_green\n(Flask + Gunicorn)\nInternal Port 8000\n[NO HOST PORT]"]
        end
    end
    
    subgraph ScriptSuite ["Deployment Script Orchestration (scripts/)"]
        DeploySh["deploy.sh"] -->|"1. Rebuild & start"| Green
        DeploySh -->|"2. Poll /health 200"| Green
        DeploySh -->|"3. Smoke test"| Green
        DeploySh -->|"4. Execute switch.sh"| SwitchSh["switch.sh"]
        SwitchSh -->|"5. Rewrite upstream"| Conf
        SwitchSh -->|"6. nginx -t & reload"| Nginx
    end
```

### Key Architectural Safeguards:
- **Zero Host Exposure for App Instances**: App containers have no published ports (`ports:` block omitted in `docker-compose.yml`). Only Nginx accepts inbound traffic from outside Docker.
- **Atomic Upstream Swapping**: Nginx's main configuration (`default.conf`) is never modified during deployment. Only `active_upstream.conf` is rewritten and tested before reload.

---

## 2. Deployment Strategy Selection Matrix

Why did we choose **Blue-Green Deployment** over alternatives for this case study?

| Deployment Strategy | Downtime | Rollback Speed | Resource Overhead | Complexity | Best Suited For |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **In-Place (Naive)** | **High (5-30s)** | Very Slow (rebuild) | Low (1x capacity) | Lowest | Development / non-critical internal tools |
| **Rolling Update** | Zero | Moderate (re-roll) | Low (+1 instance) | Medium | Large stateless microservices with multiple replicas |
| **Canary Release** | Zero | Fast | Medium | High (traffic routing) | Risk-sensitive enterprise apps needing phased rollout |
| **Blue-Green Deployment** *(Chosen)* | **Zero** | **Fast (seconds)** | **Low (extra RAM on same host)** | **Low / Elegant** | **Stateless apps needing zero downtime + instant rollback** |

### Rationale:
1. **Instant Rollback**: Unlike rolling updates which take time to reverse pod-by-pod, Blue-Green preserves the previous fully-warmed version ready for immediate fallback.
2. **Predictable Cutover**: All client requests are directed to one verified color at a time, eliminating edge-case incompatibilities where clients alternate between old and new versions during a rollout.

---

## 3. Reverse Proxy Selection Matrix

Why **Nginx** over other proxy options?

| Proxy / Balancer | Memory Footprint | Graceful Reload | Configuration Model | Selection Decision |
| :--- | :---: | :---: | :---: | :--- |
| **Nginx (Alpine)** | **~15 MB** | **Flawless (`nginx -s reload`)** | Flat configuration files | **Chosen**: Lightweight, ubiquitous, robust master-worker reload architecture. |
| **HAProxy** | ~20 MB | Supported | Complex syntax | Excellent for pure TCP, but higher configuration learning curve for viva. |
| **Traefik** | ~50 MB | Dynamic via API | Docker labels / YAML | Highly automated, but abstracts routing logic that examiners want to see implemented explicitly. |
| **Envoy** | ~80 MB | Dynamic via xDS | JSON / Protobuf / YAML | Overly heavy for laptop grading; ideal for large Kubernetes service meshes. |

---

## 4. Architectural Limitations

In an academic examination or technical review, articulating your project's constraints demonstrates architectural maturity:

1. **Database Schema Backward Compatibility**:
   - In a blue-green cutover, both versions may touch the database during the transition window.
   - Any database migration must follow the **Expand and Contract pattern**:
     - *Phase 1 (Expand)*: Add new columns/tables without removing or altering old columns.
     - *Phase 2 (Release)*: Deploy new code that reads/writes new structures while remaining backward compatible.
     - *Phase 3 (Contract)*: Remove deprecated columns only after previous version is fully retired.
2. **Single Host as Single Point of Failure (SPOF)**:
   - On a laptop or single VM, if the Docker host hardware crashes or power fails, both Blue and Green go down simultaneously.
3. **No Automatic Traffic Splitting (Canary)**:
   - Traffic cutover is all-or-nothing (100% Blue $\rightarrow$ 100% Green). It does not route 5% of traffic to Green to observe user error rates before full cutover.
4. **Manual Rollback Trigger**:
   - While `rollback.sh` is fast, it currently requires manual or scripted invocation rather than triggering automatically based on an elevated 5xx error threshold.

---

## 5. Future Work & Enterprise Extensions

To evolve this prototype into a hyperscale enterprise deployment system:

1. **Automated Error-Rate Rollback Watchdog**:
   - Integrate an automated supervisor that monitors HTTP 5xx responses for 60 seconds immediately following a switch. If the error rate exceeds 1%, it automatically calls `rollback.sh` without human intervention.
2. **Weighted Canary Routing with Nginx**:
   - Modify Nginx upstreams to support traffic weights (`server app_green:8000 weight=10; server app_blue:8000 weight=90;`) allowing progressive traffic migration (10% $\rightarrow$ 50% $\rightarrow$ 100%).
3. **Migration to Kubernetes (K8s) Orchestration**:
   - Map Docker Compose services to Kubernetes `Deployments` (`app-blue` and `app-green`) and implement traffic switching via a Kubernetes `Service` selector label (`selector: { app: blue }` $\rightarrow$ `selector: { app: green }`) or via Argo Rollouts.
4. **Distributed Multi-AZ / Multi-Region Redundancy**:
   - Deploy redundant compute instances across multiple Availability Zones behind a Managed Cloud Load Balancer (AWS ALB / Cloudflare Global Traffic Management) to eliminate single-host SPOF.
