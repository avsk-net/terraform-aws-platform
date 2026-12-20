# Runbook: Terraform state lock is stuck

## What this means
A plan or apply fails with `Error acquiring the state lock` and a Lock ID. Either another run is genuinely in progress, or a job crashed or was cancelled and left the lock object behind
(`<key>.tflock` in the state bucket).

## Check
1. Read the error: it names **who** holds the lock, **when** it was taken and the operation. Is that job still running? (`gh run list`, the CI UI.)
2. If it is running, wait. Never remove the lock of a live apply: two writers corrupt the state.
3. If the holder is gone (runner died, run cancelled), confirm nothing else is applying to the same environment.

## Fix
`terraform force-unlock <LOCK_ID>` from the environment directory (the ID is in the error). Then run `terraform plan`: it must show what you expect, and an apply that was cut off may have left real changes not yet in the state;
the plan will show them as drift to reconcile.

## Verify
`make drill-state-lock` reproduces this exact situation on LocalStack: it plants a lock, proves the plan is blocked with the ID and holder named, force-unlocks, and checks no lock object remains.
