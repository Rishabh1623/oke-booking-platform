# OKE booking platform (portfolio POC)

## What this is
A booking and reminder platform for small clinics and salons, built on Oracle Cloud (OKE) to show how a solutions architect designs a container platform. Business problem: no-shows cost money and cheap booking tools crash on busy mornings.

## Environment
- Runs on the VM ops-host in OCI us-ashburn-1. Auth is instance principal (Terraform provider: auth = "InstancePrincipal"). Never create API keys.
- Work only in compartment OKE-POC. Existing and not to be recreated: VCN OKE-VCN, its public and private subnets, and this VM. Use data sources.
- Put OCIDs and environment values in terraform.tfvars (gitignored) and keep a terraform.tfvars.example with placeholders.

## Rules
- Plan first, then wait for my approval before changing files.
- Small steps. After each step, explain what you did in plain words.
- Never run terraform apply, terraform destroy, or git push. I run those myself.
- Always show terraform plan output and explain the changes.
- Never put secrets in the repo.
- Keep it simple. This is a proof of concept, not production.

## Style
Short plain sentences in docs. Add a short comment above each Terraform resource saying why it exists.
