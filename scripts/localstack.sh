#!/usr/bin/env bash
# Usage: localstack.sh up|down|status
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
healthy() { curl -fs "http://localhost:${LS_PORT}/_localstack/health" >/dev/null; }
case "${1:-}" in
  up)
    healthy && { log "LocalStack already up"; exit 0; }
    docker rm -f "${LS_NAME}" >/dev/null 2>&1 || true
    docker run -d --name "${LS_NAME}" -p "127.0.0.1:${LS_PORT}:4566" -e SERVICES=s3,ec2,iam,sts,logs,kms,secretsmanager,ssm,cloudwatch "${LS_IMAGE}" >/dev/null
    for _ in $(seq 1 60); do healthy && { log "LocalStack up on ${AWS_ENDPOINT_URL}"; exit 0; }; sleep 2; done
    die "LocalStack did not become healthy" ;;
  down) docker rm -f "${LS_NAME}" >/dev/null 2>&1 || true; log "LocalStack removed" ;;
  status) if healthy; then echo up; else echo down; exit 1; fi ;;
  *) echo "usage: $0 up|down|status" >&2; exit 2 ;;
esac
