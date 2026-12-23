# OKE booking platform

A booking and reminder platform for small clinics and salons, designed for Oracle Cloud. It is a portfolio proof of concept that shows how to design a container platform on Oracle Kubernetes Engine (OKE).

## The problem

No-shows cost small businesses money. Cheap booking tools often crash on busy mornings, when they are needed most.

The platform will:

- take bookings without booking a slot twice
- send reminders before each visit
- stay up when many people book at once

## Status

This project is at step 1. The app and the cluster are not built yet.

| Part | Status |
|---|---|
| Architecture and decisions | Written |
| Terraform sign-in and lookup of the existing network | Working |
| OKE cluster and worker nodes | Planned |
| Database | Planned |
| Booking API and reminder worker | Planned |
| Load tests against the targets | Planned |

## Read more

- [Architecture](docs/architecture.md): requirements, success criteria, layers and OCI services.
- [Decisions](docs/decisions.md): three main choices and their trade-offs.

## Folders

```
docs/        Design documents
terraform/   Provider setup, variables and lookups of existing OCI resources
CLAUDE.md    Working rules for the AI coding assistant used on this project
```

## Run the Terraform check

This check only reads from OCI. It creates nothing.

You need:

- Terraform 1.17 or later
- a VM in OCI that is allowed to read the compartment and network as an instance principal
- an existing compartment and VCN

Run these commands on that VM:

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars and add your own OCIDs.
terraform init
terraform plan
```

The plan should end with `No changes`.

## Secrets

There are no API keys in this project. Real values go in `terraform.tfvars`, which git ignores.
