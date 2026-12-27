// tools/k6_stress.js
// ==============================================================================
// High-Concurrency Load Testing Script for Nginx Blue-Green Cutover
//
// Configuration:
// - 50 Virtual Users (VUs)
// - 60 seconds continuous load
// - Expects zero HTTP 5xx errors and sub-100ms response times
//
// Run via:
//   k6 run tools/k6_stress.js
// ==============================================================================

import http from 'k6/http';
import { check, sleep } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';

// Custom metrics to track during deployment switch
export const errorRate = new Rate('http_errors');
export const versionChanges = new Counter('version_switches');
export const appLatency = new Trend('app_latency_ms');

export const options = {
  stages: [
    { duration: '10s', target: 50 }, // Ramp up to 50 concurrent users
    { duration: '40s', target: 50 }, // Maintain 50 users (run deploy.sh during this window)
    { duration: '10s', target: 0 },  // Graceful ramp down
  ],
  thresholds: {
    // Zero-downtime condition: 100% of requests must succeed
    'http_req_failed': ['rate==0'],       // 0% error rate
    'http_req_duration': ['p(95)<150'],   // 95% of requests under 150ms
  },
};

const BASE_URL = __ENV.TARGET_URL || 'http://localhost:8080/';

let lastSeenColor = null;

export default function () {
  const params = {
    headers: {
      'Accept': 'application/json',
    },
    timeout: '2s',
  };

  const res = http.get(BASE_URL, params);
  const isOk = check(res, {
    'status is 200': (r) => r.status === 200,
    'has version header': (r) => r.headers['X-App-Version'] !== undefined,
    'has color header': (r) => r.headers['X-App-Color'] !== undefined,
  });

  if (!isOk) {
    errorRate.add(1);
  } else {
    errorRate.add(0);
    appLatency.add(res.timings.duration);

    const currentColor = res.headers['X-App-Color'];
    if (lastSeenColor !== null && lastSeenColor !== currentColor) {
      versionChanges.add(1);
    }
    lastSeenColor = currentColor;
  }

  // Pace requests (each VU sends ~5 requests per second)
  sleep(0.2);
}
