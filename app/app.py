"""
Zero-Downtime Blue-Green Deployment Demo Application
====================================================
A stateless Flask application designed to demonstrate zero-downtime blue-green
deployments behind Nginx.

Key Characteristics:
1. Dynamic headers: Every HTTP response injects 'X-App-Version' and 'X-App-Color'.
2. Stateless design: Retains no local in-memory session or persistence state,
   ensuring smooth failover and backward compatibility across versions.
3. Health probe: Exposes '/health' for container-level validation prior to traffic cutover.
"""

import os
import socket
import datetime
from flask import Flask, jsonify, render_template, request, Response

app = Flask(__name__)

# Read deployment metadata from environment variables with safe defaults.
# These variables will be injected per-service in docker-compose.yml.
APP_VERSION = os.getenv("APP_VERSION", "1.0.0")
APP_COLOR = os.getenv("APP_COLOR", "blue").lower()

# Dynamic health toggle flag for manual chaos/viva testing (simulate unhealthy instance)
IS_HEALTHY = True


@app.after_request
def add_custom_headers(response: Response) -> Response:
    """
    Hook executed after every request to attach the current deployment metadata.
    This allows monitoring tools and clients to track exactly which version
    and color served their request without inspecting the body.
    """
    response.headers["X-App-Version"] = APP_VERSION
    response.headers["X-App-Color"] = APP_COLOR
    return response


@app.route("/")
def index():
    """
    Root endpoint serving an interactive UI or JSON depending on client request.
    Displays active color badge, version number, container hostname, and timestamp.
    """
    client_accept = request.headers.get("Accept", "")
    data = {
        "status": "online",
        "app_color": APP_COLOR,
        "app_version": APP_VERSION,
        "hostname": socket.gethostname(),
        "timestamp": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "client_ip": request.headers.get("X-Forwarded-For", request.remote_addr),
    }

    # If client prefers JSON (e.g., automated test or curl without html rendering)
    if "application/json" in client_accept:
        return jsonify(data)

    return render_template(
        "index.html",
        color=APP_COLOR,
        version=APP_VERSION,
        hostname=data["hostname"],
        timestamp=data["timestamp"],
        client_ip=data["client_ip"],
    )


UNHEALTHY_FLAG_FILE = "/tmp/unhealthy"

@app.route("/health")
def health():
    """
    Health check endpoint used by deployment scripts and Docker health checks.
    Returns HTTP 200 when ready to receive traffic, HTTP 503 if unhealthy.
    Reads /tmp/unhealthy or in-memory flag so all Gunicorn workers share the state.
    """
    if os.path.exists(UNHEALTHY_FLAG_FILE) or not IS_HEALTHY:
        return jsonify({
            "status": "unhealthy",
            "app_color": APP_COLOR,
            "app_version": APP_VERSION,
            "hostname": socket.gethostname(),
            "reason": "Health status toggled to unhealthy for testing"
        }), 503

    return jsonify({
        "status": "healthy",
        "app_color": APP_COLOR,
        "app_version": APP_VERSION,
        "hostname": socket.gethostname()
    }), 200


@app.route("/toggle-health", methods=["POST"])
def toggle_health():
    """
    Viva / Chaos Testing helper:
    Toggles the internal health status across all workers using /tmp/unhealthy.
    """
    global IS_HEALTHY
    if os.path.exists(UNHEALTHY_FLAG_FILE):
        os.remove(UNHEALTHY_FLAG_FILE)
        IS_HEALTHY = True
    else:
        with open(UNHEALTHY_FLAG_FILE, "w") as f:
            f.write("unhealthy")
        IS_HEALTHY = False

    return jsonify({
        "message": f"Health status toggled. Currently healthy: {IS_HEALTHY}",
        "is_healthy": IS_HEALTHY
    }), 200


if __name__ == "__main__":
    # When executed directly, run in debug mode on port 8000.
    # In production containers, Gunicorn will invoke `app:app`.
    port = int(os.getenv("PORT", 8000))
    app.run(host="0.0.0.0", port=port, debug=False)
