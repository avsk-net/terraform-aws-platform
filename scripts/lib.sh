#!/usr/bin/env bash
# Shared settings. Everything talks to LocalStack on localhost:14566 with throw-away credentials: no real AWS is ever contacted.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/versions.env"
export AWS_ENDPOINT_URL="http://localhost:${LS_PORT}"
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=eu-west-1 AWS_REGION=eu-west-1
export TF_CLI_ARGS="-no-color"
export TF_PLUGIN_CACHE_DIR="${ROOT}/.lab/plugin-cache" TF_IN_AUTOMATION=1 TF_INPUT=0
mkdir -p "${TF_PLUGIN_CACHE_DIR}"
PY="${PYTHON:-${ROOT}/.venv/bin/python}"
export PY
log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mFAIL\033[0m %s\n' "$*" >&2; exit 1; }
# every drill step states what it expects and fails loudly if reality differs
expect() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then printf '  PASS  %s\n' "$d"; else printf '  FAIL  %s\n' "$d"; FAILS=$((${FAILS:-0} + 1)); fi; }
not() { ! "$@"; }
has() { grep -qF -- "$1" <<<"$2"; }
# backend_init <env>: init an environment against the LocalStack S3 backend
backend_init() {
  (cd "${ROOT}/envs/$1" && terraform init -reconfigure -backend-config="${ROOT}/backend/localstack.hcl" -backend-config="key=$1/terraform.tfstate" >/dev/null)
}
tf() { local env="$1"; shift; (cd "${ROOT}/envs/${env}" && terraform "$@"); }
