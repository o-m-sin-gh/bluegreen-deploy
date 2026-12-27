# Cost Analysis & Resource Economics

This document provides a comprehensive economic and capacity evaluation of the **Blue-Green Deployment Architecture**, contrasting its resource footprint against traditional single-instance deployments and analyzing real-world public cloud hosting costs.

---

## 1. Local Machine Footprint: Two Colors vs. Extra Server

A common critique in viva examinations is: *"Does running two colors double our server hardware costs?"*

### Economic Reality
In a containerized architecture, **running two colors requires extra memory (RAM), NOT an extra server or host machine.**

| Architecture | CPU Utilization | Memory Overhead | Network / Host Costs |
| :--- | :--- | :--- | :--- |
| **Single Container (Naive)** | Active only when handling requests | ~50 MB RAM for 1 Flask/Gunicorn instance | 1 Host Machine |
| **Blue-Green Containers** | Idle color consumes near-zero CPU | ~100 MB RAM total (50 MB per instance) | **Identical: Still runs on the same 1 Host** |

> **Key Takeaway for Viva**: The standby idle container uses approximately **40–60 MB of RAM** and negligible background CPU while awaiting requests. On modern servers or developer laptops with 8 GB to 32 GB of RAM, allocating an extra 60 MB represents **less than 1% of total system memory**, eliminating downtime without requiring duplicate host hardware.

---

## 2. Local Resource Consumption Matrix

*Measured on 27 December 2026 with `docker stats` and `docker images`. The single-container column is Nginx plus one app container:*

| Resource Category | Single In-Place Container | Blue-Green Deployment Stack | Incremental Cost |
| :--- | :---: | :---: | :---: |
| **Host Machines Required** | `1` | `1` | `0` (Zero additional servers) |
| **Total RAM Consumed** | 63.5 MB | 119.6 MB | +56.1 MB (idle color) |
| **Steady-State CPU Usage** | 0.02% | 0.05% | +0.03% (Negligible) |
| **Docker Image Disk Footprint** | 309 MB (app 215 + Nginx 94) | 309 MB | ~0 MB (Both colors share the same image layers) |
| **Public Ports Required** | `1` | `1` | `0` (Only port 8080 exposed) |

---

## 3. Hypothetical Public Cloud Cost Model

*Estimates checked on 27 December 2026, using 730 hours per month and on-demand prices. AWS figures are for US East (N. Virginia). VM prices exclude AWS disk storage and public IPv4 charges.*

*Sources: [AWS Fargate](https://aws.amazon.com/fargate/pricing/), [AWS ELB](https://aws.amazon.com/elasticloadbalancing/pricing/), [AWS ECR](https://aws.amazon.com/ecr/pricing/), [DigitalOcean](https://www.digitalocean.com/pricing/droplets), EC2 via [Holori](https://calculator.holori.com/aws?region=us-east-1) (third party), Hetzner via [Bitdoze](https://www.bitdoze.com/hetzner-cloud-cost-optimized-plans/) (third party). Confirm the two third-party prices with the provider before relying on them.*

### Scenario A: Single Virtual Machine (IaaS) Approach
*Deploying both containers on a single cloud VM behind local Nginx (identical to our project architecture):*

| Cloud Provider | VM Instance Type | vCPU / RAM | Monthly Host Cost (USD) | Additional Cost for Blue-Green |
| :--- | :--- | :---: | :---: | :---: |
| **AWS** | `t3.micro` / `t4g.small` | `2 vCPU / 1-2 GB` | $7.59 / $12.26 | **$0.00** (Fits inside same VM RAM) |
| **DigitalOcean** | Basic Droplet | `1 vCPU / 1 GB` | $6.00 | **$0.00** (Fits inside same VM RAM) |
| **Hetzner Cloud** | `CX23` (replaces `CX22`) | `2 vCPU / 4 GB` | €5.49 (excl. VAT and IPv4) | **€0.00** (Fits inside same VM RAM) |
| **Oracle Cloud** | Ampere A1 (Always Free) | `Up to 4 vCPU / 24GB`| **$0.00** (Free Tier) | **$0.00** |

---

### Scenario B: Cloud-Native Managed Services (Enterprise Target)
*Deploying via enterprise managed services (AWS ALB + ECS Fargate tasks):*

| Architecture Component | Service / Sizing | Quantity | Estimated Monthly Cost (USD) |
| :--- | :--- | :---: | :---: |
| **Managed Load Balancer** | AWS Application Load Balancer (ALB) | 1 | $16.43 (plus up to $5.84 per LCU of traffic) |
| **Active Container Task** | AWS Fargate (0.25 vCPU, 0.5 GB RAM) | 1 | $9.01 |
| **Standby Container Task** | AWS Fargate (0.25 vCPU, 0.5 GB RAM) | 1 | $9.01 |
| **Container Registry** | AWS ECR (Image storage) | 1 GB | $0.10 |
| **Public Data Transfer** | Outbound Bandwidth | ~10 GB | $0.00 (within the 100 GB/month free allowance) |
| **Total Monthly Cloud Cost** | — | — | **$34.55** (before LCU usage and public IPv4 charges) |

---

## 4. Return on Investment (ROI): The Cost of Downtime

In commercial environments, the financial value of zero-downtime deployments vastly outweighs infrastructure memory costs:

$$\text{Cost of Outage} = \text{Downtime Duration} \times \left( \frac{\text{Lost Revenue}}{\text{Hour}} + \text{SLA Penalty} + \text{Engineering Recovery Cost} \right)$$

- In a traditional deployment, a 5-second outage during peak hours causes dropped customer transactions, broken shopping carts, and SLA penalty breaches.
- Allocating an additional **60 MB of container RAM** ($<\$0.50/\text{month}$ on cloud providers) completely eliminates this downtime, yielding an immediate positive ROI.
