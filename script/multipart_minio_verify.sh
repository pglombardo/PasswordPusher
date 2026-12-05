#!/usr/bin/env bash
# Start MinIO, configure CORS + lifecycle, and run multipart E2E verification.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export PATH="$HOME/.local/share/mise/shims:$HOME/.local/bin:$PATH"

MINIO_ROOT_USER="${MINIO_ROOT_USER:-minioadmin}"
MINIO_ROOT_PASSWORD="${MINIO_ROOT_PASSWORD:-minioadmin}"
MINIO_DATA="${MINIO_DATA:-$ROOT/tmp/minio-data}"
MINIO_ADDRESS="${MINIO_ADDRESS:-127.0.0.1:9000}"
MINIO_CONSOLE="${MINIO_CONSOLE:-127.0.0.1:9001}"
BUCKET="${PWP__FILES__S3__BUCKET:-pwpush-files}"
ENDPOINT="http://${MINIO_ADDRESS}"

mkdir -p "$MINIO_DATA" "$ROOT/tmp" /opt/cursor/artifacts

if ! curl -sf "${ENDPOINT}/minio/health/live" >/dev/null 2>&1; then
  echo "Starting MinIO on ${ENDPOINT}"
  MINIO_ROOT_USER="$MINIO_ROOT_USER" MINIO_ROOT_PASSWORD="$MINIO_ROOT_PASSWORD" \
  MINIO_API_CORS_ALLOW_ORIGIN='*' \
    minio server "$MINIO_DATA" --address "$MINIO_ADDRESS" --console-address "$MINIO_CONSOLE" \
    >"$ROOT/tmp/minio.log" 2>&1 &
  echo $! >"$ROOT/tmp/minio.pid"
  for _ in $(seq 1 30); do
    curl -sf "${ENDPOINT}/minio/health/live" >/dev/null 2>&1 && break
    sleep 0.5
  done
fi

mc alias set pwpush "$ENDPOINT" "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD" >/dev/null
mc mb --ignore-existing "pwpush/${BUCKET}"
# CORS (ExposeHeaders ETag) and the abort-incomplete-multipart lifecycle rule
# are applied by script/multipart_minio_verify.rb via the S3 API.

export PWP__FILES__STORAGE=minio
export PWP__FILES__S3__ENDPOINT="$ENDPOINT"
export PWP__FILES__S3__ACCESS_KEY_ID="$MINIO_ROOT_USER"
export PWP__FILES__S3__SECRET_ACCESS_KEY="$MINIO_ROOT_PASSWORD"
export PWP__FILES__S3__REGION=us-east-1
export PWP__FILES__S3__BUCKET="$BUCKET"
export PWP__FILES__MULTIPART_PART_SIZE="${PWP__FILES__MULTIPART_PART_SIZE:-10MB}"
export PWP__FILES__MULTIPART_CONCURRENCY="${PWP__FILES__MULTIPART_CONCURRENCY:-4}"
export PWP__ENABLE_FILE_PUSHES=true

echo "Running rails runner against MinIO"
bin/rails runner script/multipart_minio_verify.rb
