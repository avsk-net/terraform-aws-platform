# Runbook: drift (someone edited infrastructure by hand)

## What this means
The real infrastructure no longer matches the code. The daily drift job (`drift.yml`) runs `terraform plan -detailed-exitcode`: **exit 2 means drift**, and it opens an issue listing the resources.

## Check
1. Which resources differ, and what changed (the issue or `make drift`)? Is the change dangerous (a security group opened to the world) or harmless (a tag)?
2. Who did it and why? CloudTrail. A hand edit during an incident may be the right fix that now needs to be in code.

## Fix
- The edit was wrong: `terraform apply` reverts it.
- The edit was right: change the code to match, review it, then apply (the plan should now be empty).
- Never `-refresh=false` your way around it.

## Verify
`make drill-drift` opens port 22 on the default security group and changes the owner tag by hand, shows that detection exits 2 and names both resources, reverts with an apply, and checks the rule is gone.
It also found that leaving `ingress`/`egress` unset on `aws_default_security_group` meant a hand-added rule was **never reported**: they are now set to empty lists explicitly.
