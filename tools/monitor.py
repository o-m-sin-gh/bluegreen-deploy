#!/usr/bin/env python3
"""
tools/monitor.py
================
High-frequency HTTP probe client designed to measure uptime and latency
during web application deployments.

Features:
- Polls target URL every 0.5 seconds with short timeout (default 2s).
- Logs: timestamp, status_code, latency_ms, version, color, error to CSV.
- Displays live status updates in the terminal.
- On Ctrl+C or completion, outputs detailed statistics:
  total requests, success/failure counts, failure rate, average & p95 latency,
  and chronological timeline of version transitions.
"""

import argparse
import csv
import datetime
import os
import signal
import sys
import time
from typing import List, Dict, Any

try:
    import requests
except ImportError:
    print("[ERROR] 'requests' package is required. Install via: pip install requests")
    sys.exit(1)


class DeploymentMonitor:
    def __init__(self, url: str, interval: float, timeout: float, output_file: str, duration: float = 0):
        self.url = url
        self.interval = interval
        self.timeout = timeout
        self.output_file = output_file
        self.duration = duration
        self.running = True
        self.records: List[Dict[str, Any]] = []
        self.start_time = None

        # Setup graceful signal handling
        signal.signal(signal.SIGINT, self._handle_interrupt)
        signal.signal(signal.SIGTERM, self._handle_interrupt)

    def _handle_interrupt(self, signum, frame):
        print("\n[MONITOR] Stopping monitor and computing summary statistics...")
        self.running = False

    def run(self):
        # Ensure output directory exists
        out_dir = os.path.dirname(self.output_file)
        if out_dir and not os.path.exists(out_dir):
            os.makedirs(out_dir, exist_ok=True)

        print("=" * 70)
        print(f"Starting Deployment Monitor")
        print(f"Target URL : {self.url}")
        print(f"Interval   : {self.interval}s | Timeout: {self.timeout}s")
        print(f"Logging to : {self.output_file}")
        print("Press Ctrl+C at any time to finish and print results.")
        print("=" * 70)

        fieldnames = ["timestamp", "status_code", "latency_ms", "version", "color", "error"]
        
        with open(self.output_file, mode="w", newline="", encoding="utf-8") as f:
            writer = csv.DictWriter(f, fieldnames=fieldnames)
            writer.writeheader()
            f.flush()

            self.start_time = time.time()
            total_reqs = 0
            failures = 0

            while self.running:
                now_str = datetime.datetime.now(datetime.timezone.utc).isoformat()
                req_start = time.perf_counter()
                status_code = 0
                version = "unknown"
                color = "unknown"
                error_msg = ""

                try:
                    resp = requests.get(
                        self.url,
                        timeout=self.timeout,
                        headers={"Accept": "application/json"}
                    )
                    latency_ms = round((time.perf_counter() - req_start) * 1000.0, 2)
                    status_code = resp.status_code
                    version = resp.headers.get("X-App-Version", "N/A")
                    color = resp.headers.get("X-App-Color", "N/A")

                    # If server returned 5xx or 4xx, treat as failure
                    if status_code >= 400:
                        error_msg = f"HTTP {status_code}"
                        failures += 1
                except requests.exceptions.Timeout:
                    latency_ms = round((time.perf_counter() - req_start) * 1000.0, 2)
                    status_code = 0
                    error_msg = "Connection Timeout"
                    failures += 1
                except requests.exceptions.ConnectionError:
                    latency_ms = round((time.perf_counter() - req_start) * 1000.0, 2)
                    status_code = 0
                    error_msg = "Connection Refused / Failed"
                    failures += 1
                except Exception as e:
                    latency_ms = round((time.perf_counter() - req_start) * 1000.0, 2)
                    status_code = 0
                    error_msg = str(e)
                    failures += 1

                total_reqs += 1
                fail_rate = (failures / total_reqs) * 100.0

                record = {
                    "timestamp": now_str,
                    "status_code": status_code,
                    "latency_ms": latency_ms,
                    "version": version,
                    "color": color,
                    "error": error_msg,
                }
                self.records.append(record)
                writer.writerow(record)
                f.flush()

                # Print single-line updating progress
                status_display = f"{status_code} OK" if (200 <= status_code < 300) else f"ERR: {error_msg or status_code}"
                sys.stdout.write(
                    f"\r[#{total_reqs:04d}] {status_display:<22} | Color: {color:<6} | Ver: {version:<6} | "
                    f"Latency: {latency_ms:6.1f}ms | Failures: {failures:3d} ({fail_rate:4.1f}%)"
                )
                sys.stdout.flush()

                if self.duration > 0 and (time.time() - self.start_time) >= self.duration:
                    print("\n[MONITOR] Specified duration reached.")
                    break

                time.sleep(self.interval)

        self._print_summary()

    def _print_summary(self):
        print("\n" + "=" * 70)
        print("                   DEPLOYMENT BENCHMARK SUMMARY")
        print("=" * 70)

        if not self.records:
            print("No probe records collected.")
            return

        total_reqs = len(self.records)
        successful_reqs = [r for r in self.records if 200 <= r["status_code"] < 400]
        failed_reqs = [r for r in self.records if r["status_code"] >= 400 or r["status_code"] == 0]

        latencies = [r["latency_ms"] for r in successful_reqs]
        avg_latency = sum(latencies) / len(latencies) if latencies else 0.0
        latencies_sorted = sorted(latencies)
        p50 = latencies_sorted[int(len(latencies_sorted) * 0.50)] if latencies_sorted else 0.0
        p95 = latencies_sorted[int(len(latencies_sorted) * 0.95)] if latencies_sorted else 0.0
        p99 = latencies_sorted[int(len(latencies_sorted) * 0.99)] if latencies_sorted else 0.0

        print(f"Total Probes Sent    : {total_reqs}")
        print(f"Successful (2xx/3xx) : {len(successful_reqs)}")
        print(f"Failed Requests      : {len(failed_reqs)}")
        fail_percent = (len(failed_reqs) / total_reqs) * 100.0
        print(f"Failure Rate         : {fail_percent:.2f}%")
        print(f"Average Latency      : {avg_latency:.2f} ms")
        print(f"p50 Latency (Median) : {p50:.2f} ms")
        print(f"p95 Latency          : {p95:.2f} ms")
        print(f"p99 Latency          : {p99:.2f} ms")
        print("-" * 70)

        # Version & Color Transition Timeline
        print("Version & Upstream Color Transition Timeline:")
        current_state = None
        transitions = []
        for r in self.records:
            state = (r["color"], r["version"])
            if state != current_state and r["status_code"] == 200:
                current_state = state
                transitions.append((r["timestamp"], state[0], state[1]))

        if transitions:
            for ts, col, ver in transitions:
                print(f"  • {ts} -> Switched to Color: {col.upper()} | Version: {ver}")
        else:
            print("  No successful version changes recorded.")
        print("=" * 70)


def main():
    parser = argparse.ArgumentParser(description="Zero-Downtime Deployment HTTP Monitor")
    parser.add_argument("--url", default="http://localhost:8080/", help="URL to monitor (default: http://localhost:8080/)")
    parser.add_argument("--interval", type=float, default=0.5, help="Polling interval in seconds (default: 0.5)")
    parser.add_argument("--timeout", type=float, default=2.0, help="HTTP timeout in seconds (default: 2.0)")
    parser.add_argument("--output", default="tools/data/monitor.csv", help="Path to output CSV log file")
    parser.add_argument("--duration", type=float, default=0, help="Run duration in seconds (0 = run until Ctrl+C)")
    args = parser.parse_args()

    monitor = DeploymentMonitor(
        url=args.url,
        interval=args.interval,
        timeout=args.timeout,
        output_file=args.output,
        duration=args.duration
    )
    monitor.run()


if __name__ == "__main__":
    main()
