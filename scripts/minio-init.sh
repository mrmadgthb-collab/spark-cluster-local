#!/bin/sh
set -euo pipefail

until mc alias set local http://minio:9000 "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD"; do
  echo "Waiting for MinIO..."
  sleep 3
done

mc mb -p local/lakehouse || true
mc anonymous set public local/lakehouse || true
