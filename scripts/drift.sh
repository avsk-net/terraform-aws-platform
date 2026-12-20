#!/usr/bin/env bash
# Drift detection: does the real infrastructure still match the code? Exit 0 = yes, 2 = drift (what the scheduled CI job reports).
# Usage: drift.sh <env> [extra terraform plan args]
set -uo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
set +e  # lib.sh turns -e on; drills and drift capture non-zero exit codes on purpose
env="${1:?usage: drift.sh <env> [args]}"; shift
planfile="$(mktemp)"
tf "${env}" plan -input=false -lock-timeout=30s -detailed-exitcode -out="${planfile}" "$@" >/dev/null
rc=$?
if [[ ${rc} -eq 1 ]]; then die "plan failed"; fi
if [[ ${rc} -eq 0 ]]; then log "no drift: ${env} matches the code"; rm -f "${planfile}"; exit 0; fi
log "DRIFT in ${env}: these resources differ from the code"
tf "${env}" show -json "${planfile}" | "${PY}" -c '
import sys, json
for rc in json.load(sys.stdin).get("resource_changes", []):
    a = rc["change"]["actions"]
    if a != ["no-op"] and a != ["read"]:
        print("  ", "+".join(a).ljust(14), rc["address"])'
rm -f "${planfile}"
exit 2
