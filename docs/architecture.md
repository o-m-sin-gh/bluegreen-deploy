# System Architecture & Technical Specifications

This document outlines the detailed architecture, network topology, request lifecycle, and deployment sequence flows for the **Zero-Downtime Blue-Green Deployment System**.

---

## 1. Network Topology & Traffic Flow

The system employs strict container-level network isolation. Application instances are completely invisible to external networks and communicate solely through the internal Docker bridge network (`app_network`).

```mermaid
flowchart TD
    Client["Client / Web Browser / Load Test"] -->|"HTTP :8080"| Host["Host Machine (Laptop / Linux VM)"]
    
    subgraph HostEnv ["Host Environment"]
        Host -->|"Port Forwarding :8080 -> :80"| Nginx["bg_nginx (nginx:alpine)\nPort 80 (Published)"]
        
        subgraph DockerBridge ["Docker Bridge Network (app_network)"]
            Nginx -.->|"Bind mount: read configuration"| ConfigFile["/etc/nginx/conf.d/active_upstream.conf"]
            Nginx -->|"proxy_pass http://live"| UpstreamLogic{"Upstream Target"}
            
            UpstreamLogic -->|"Active (server app_blue:8000)"| BlueApp["bg_app_blue\n(Flask + Gunicorn)\nInternal Port 8000\n[NO HOST PORT]"]
            UpstreamLogic -.->|"Idle / Standby"| GreenApp["bg_app_green\n(Flask + Gunicorn)\nInternal Port 8000\n[NO HOST PORT]"]
        end
    end
```

### Security & Ingress Boundary Rules
1. **Single Public Ingress**: `bg_nginx` is the only service that publishes a host port (`${PUBLIC_PORT:-8080}:80`).
2. **Hidden Application Backends**: `bg_app_blue` and `bg_app_green` have no port mappings in `docker-compose.yml`. They can only be reached by other containers attached to `app_network`.
3. **Preserved Client IP**: Nginx forwards origin information using `X-Real-IP`, `X-Forwarded-For`, and `X-Forwarded-Proto`.
4. **Blocked Test Endpoint**: `/toggle-health` returns HTTP 403 through Nginx, so only commands run inside a container can use it.

---

## 2. Deploy-Flow Sequence Diagram

The following sequence diagram illustrates the complete step-by-step release lifecycle executed by `scripts/deploy.sh` when upgrading an active Blue environment to a new Green release.

```mermaid
sequenceDiagram
    autonumber
    actor Operator as DevOps Engineer / CI-CD
    participant Deploy as scripts/deploy.sh
    participant Compose as Docker Engine / Compose
    participant Green as bg_app_green (Idle)
    participant Switch as scripts/switch.sh
    participant Upstream as active_upstream.conf
    participant Nginx as bg_nginx (Reverse Proxy)
    participant Client as Public Client (:8080)

    Note over Nginx,Client: Nginx is routing 100% of live traffic to bg_app_blue
    Operator->>Deploy: bash deploy.sh 2.0.0
    Deploy->>Upstream: Check current active upstream (Reads: app_blue:8000)
    Deploy->>Deploy: Determine idle target = GREEN
    
    Deploy->>Compose: docker compose up -d --build app_green (GREEN_VERSION=2.0.0)
    Compose->>Green: Spin up new container & start Gunicorn
    
    loop Healthcheck Polling (Timeout: 30s)
        Deploy->>Green: GET http://localhost:8000/health
        Green-->>Deploy: HTTP 200 {"status": "healthy"}
    end
    
    Deploy->>Green: Smoke Test: Verify response contains "2.0.0"
    Green-->>Deploy: Verification Confirmed
    
    Deploy->>Switch: Call switch.sh green
    Switch->>Green: Pre-switch health check (HTTP 200)
    Switch->>Upstream: Backup active_upstream.conf -> active_upstream.conf.bak
    Switch->>Upstream: Write "upstream live { server app_green:8000; }"
    
    Switch->>Nginx: docker exec bg_nginx nginx -t
    alt Configuration Check Passes
        Nginx-->>Switch: Syntax OK
        Switch->>Nginx: docker exec bg_nginx nginx -s reload
        Note over Nginx: Master worker forks new workers with updated upstream table.<br/>Old workers finish active TCP connections gracefully.
        Switch->>Upstream: Delete active_upstream.conf.bak
        Switch-->>Deploy: Cutover Successful
    else Configuration Check Fails
        Nginx-->>Switch: Syntax Error!
        Switch->>Upstream: Restore active_upstream.conf.bak
        Switch-->>Deploy: Abort and Exit 1
    end
    
    Deploy->>Client: GET http://localhost:8080/ (Verify headers)
    Client-->>Deploy: X-App-Color: green, X-App-Version: 2.0.0
    Deploy-->>Operator: Deployment Completed in ~12s (Zero Downtime)
    Note over Deploy,Operator: Old container (bg_app_blue) remains running for instant rollback
```

---

## 3. Nginx Master-Worker Graceful Reload Mechanism

A central technical detail for viva evaluation is explaining *why* `nginx -s reload` produces zero dropped requests:

1. **Signal Dispatch**: When `switch.sh` executes `docker exec bg_nginx nginx -s reload`, the Nginx master process receives the `SIGHUP` signal.
2. **Config Verification**: The master process parses the updated `active_upstream.conf` and re-checks syntax.
3. **Worker Forking**: The master spawns a new pool of worker processes initialized with the new routing table pointing to `app_green:8000`.
4. **Graceful Worker Retirement**: The master sends `SIGQUIT` to the older worker pool. Older workers immediately stop accepting new incoming TCP connections, finish processing all ongoing requests in-flight, and terminate cleanly once existing requests complete.
5. **Continuous TCP Listening**: The listening socket on port 80 is never closed, ensuring zero TCP connection resets (`ECONNRESET`).
