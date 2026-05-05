#!/bin/bash
set -e

echo "[worker] Waiting for Prefect server..."
until python -c "
import urllib.request, sys
try:
    urllib.request.urlopen('http://prefect-server:4200/api/health', timeout=5)
    sys.exit(0)
except:
    sys.exit(1)
" 2>/dev/null; do
    sleep 5
done

echo "[worker] Prefect server is ready."

# Create Docker work pool (idempotent — ignore error if already exists)
prefect work-pool create --type docker docker-pool 2>/dev/null || true

echo "[worker] Building flow image and registering deployment..."
cd /app && python deploy.py

echo "[worker] Starting worker on pool: docker-pool"
exec prefect worker start --pool docker-pool
