# Viva Examination Guide: 20 Likely Questions & Answers

This guide contains 20 highly probable questions examiners ask during viva evaluations of this project, along with concise, technically rigorous answers.

---

### Q1: What is the core problem with a traditional in-place deployment?
**Answer**: In an in-place deployment, the active container must be stopped before pulling, rebuilding, and initializing the new version. During this rebuild and startup window (5 to 60 seconds), all incoming client requests fail with `HTTP 502 Bad Gateway` or connection refused.

---

### Q2: How does Blue-Green deployment achieve zero downtime?
**Answer**: It spins up and fully initializes the new release on an isolated standby (idle) container first. Traffic is only redirected after the new container passes internal health checks and smoke tests, switching seamlessly via a graceful Nginx reload without dropping in-flight TCP connections.

---

### Q3: Why is `upstream live` defined in `active_upstream.conf` instead of inside `default.conf`?
**Answer**: To ensure **atomicity and risk isolation**. Separating the upstream definition into a dedicated 3-line file means scripts only rewrite the backend pointer without risking corruption of complex server routing rules, SSL settings, proxy headers, or timeouts in `default.conf`.

---

### Q4: What happens under the hood when you run `nginx -s reload`?
**Answer**: The Nginx master process receives the `SIGHUP` signal, validates the configuration, and spawns a new pool of worker processes with the updated upstream table. Simultaneously, it sends `SIGQUIT` to the older workers, which stop accepting new connections, finish serving in-flight requests, and terminate cleanly. The listening socket is never closed.

---

### Q5: Why do we run `nginx -t` before `nginx -s reload` in `switch.sh`?
**Answer**: `nginx -t` tests the syntax and integrity of the configuration files without applying them. If a script error corrupted `active_upstream.conf`, `nginx -t` detects the error, allowing `switch.sh` to restore `active_upstream.conf.bak` and abort before Nginx attempts to load invalid configuration.

---

### Q6: Why do we use `set -euo pipefail` at the start of all bash scripts?
**Answer**: It enforces strict defensive shell scripting:
- `-e`: Exits immediately if any command returns a non-zero exit status.
- `-u`: Exits immediately if an uninitialized variable is referenced.
- `-o pipefail`: Prevents pipeline errors from being masked (e.g. `cmd1 | cmd2` fails if `cmd1` fails, rather than only reporting `cmd2`'s exit code).

---

### Q7: Why do only Nginx publish a host port (`8080:80`) while `app_blue` and `app_green` have no port mappings?
**Answer**: **Network isolation and security**. Application containers exist solely on an internal Docker bridge network (`app_network`). Clients must pass through Nginx, preventing unauthorized direct bypass of proxy headers, rate limits, and routing policies.

---

### Q8: How does the monitoring tool (`tools/monitor.py`) verify which version is serving traffic?
**Answer**: Our Flask application implements an `@app.after_request` hook that attaches `X-App-Version` and `X-App-Color` headers to every HTTP response. The monitor reads these response headers to track exactly when and how the cutover occurs.

---

### Q9: Does running two application copies double server infrastructure costs?
**Answer**: No. In a containerized architecture, running two copies requires **extra memory (RAM), not an extra server**. The idle container consumes near-zero CPU and only ~56MB of RAM. That represents less than 1% of an 8GB laptop or cloud VM, allowing zero downtime on a single host.

---

### Q10: How does `rollback.sh` work and why is it so fast?
**Answer**: Because the previous container remains running and warm in the background. Rollback simply requires running `switch.sh <previous_color>`, which rewrites `active_upstream.conf` and executes `nginx -s reload`. Nothing is rebuilt, so the whole script took 4 to 6 seconds in our tests, with zero failed requests. Traffic moved about 0.8 seconds after the reload command.

---

### Q11: How does the system prevent switching to a faulty or broken build?
**Answer**: `deploy.sh` polls the target container's internal `/health` endpoint with a timeout (e.g. 30s) and runs a smoke test before touching Nginx. If the container returns HTTP 503 or fails to start, the script aborts immediately. Nginx configuration is never modified, keeping active traffic on the healthy color.

---

### Q12: How do you handle database migrations in a Blue-Green deployment?
**Answer**: By enforcing the **Expand and Contract pattern**:
1. *Expand*: Add new columns or tables in the database with nullability or defaults, ensuring the old version still functions.
2. *Deploy*: Release the new application version that reads/writes the new schema.
3. *Contract*: Remove old deprecated columns only after the previous version has been decommissioned.

---

### Q13: What happens if an in-flight request is being processed when Nginx reloads?
**Answer**: Old Nginx worker processes continue executing until all currently established HTTP connections complete their response. New incoming TCP connections are immediately picked up by the new workers. No connections are severed or reset.

---

### Q14: What is the purpose of `proxy_next_upstream error timeout http_502 http_503;` in `default.conf`?
**Answer**: It instructs Nginx to immediately retry a request on another upstream server if the primary server returns an error, timeout, or 502/503. This provides an additional layer of fault tolerance during network glitches.

---

### Q15: Why did you choose Gunicorn with 2 workers instead of running the Flask development server?
**Answer**: The Flask built-in server is single-threaded, not designed for concurrency, and unsuitable for production. Gunicorn provides a production-grade WSGI pre-fork worker model that can handle multiple concurrent connections reliably while keeping memory under ~60MB.

---

### Q16: How does this local Docker architecture map to a cloud provider like AWS?
**Answer**:
- Nginx maps to an **AWS Application Load Balancer (ALB)** or Kubernetes Ingress.
- Flask containers map to **AWS ECS Fargate Tasks** or Kubernetes Pods.
- `scripts/deploy.sh` maps to a **CI/CD pipeline** (GitHub Actions / AWS CodeDeploy).
- Container healthchecks map to **ALB Target Group Health Checks**.

---

### Q17: What is the difference between Blue-Green deployment and Canary deployment?
**Answer**:
- **Blue-Green**: All-or-nothing traffic cutover (100% Blue switches directly to 100% Green).
- **Canary**: Incremental routing (e.g. 5% of traffic sent to Green, 95% remaining on Blue). Canary allows testing on real user traffic, but requires more complex routing infrastructure.

---

### Q18: What is a major limitation of this system in its current form?
**Answer**: **Single host failure**. If the underlying laptop or VM hardware fails, both Blue and Green go down simultaneously. In production, Blue and Green containers should be distributed across multiple physical nodes and Availability Zones.

---

### Q19: Why was `*.sh text eol=lf` added to `.gitattributes`?
**Answer**: On Windows machines, Git often checks out files with Windows Carriage Return / Line Feed (`\r\n` CRLF). When executed inside Linux containers or Git Bash, the `\r` character causes syntax errors like `\r: command not found`. Enforcing `eol=lf` guarantees Unix line endings.

---

### Q20: What is the purpose of the `/nginx-health` endpoint in `default.conf`?
**Answer**: It provides a lightweight endpoint that returns `200 "nginx ok"` directly from Nginx without forwarding traffic to backend application containers. External load balancers or uptime monitors use this to verify whether the reverse proxy itself is online.
