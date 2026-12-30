# OKE booking platform

A booking and reminder platform for small clinics and salons, designed for Oracle Cloud. It is a portfolio proof of concept that shows how to design a container platform on Oracle Kubernetes Engine (OKE).

## The problem

No-shows cost small businesses money. Cheap booking tools often crash on busy mornings, when they are needed most.

The platform will:

- take bookings without booking a slot twice
- send reminders before each visit
- stay up when many people book at once

## Status

Step 2 is done: the cluster is running. The app is not built yet.

| Part | Status |
|---|---|
| Architecture and decisions | Written |
| Terraform sign-in and lookup of the existing network | Working |
| OKE cluster and worker nodes | Working |
| Database | Planned |
| Booking API and reminder worker | Planned |
| Load tests against the targets | Planned |

## Read more

- [Architecture](docs/architecture.md): requirements, success criteria, layers and OCI services.
- [Decisions](docs/decisions.md): four main choices and their trade-offs.

## Folders

```
docs/        Design documents
terraform/   Network rules, OKE cluster, worker nodes and lookups of existing OCI resources
CLAUDE.md    Working rules for the AI coding assistant used on this project
```

## Create the cluster

This creates resources that cost money. See [Cost](#cost) first.

You need:

- Terraform 1.17 or later
- the OCI command line tool, for the connection step
- an existing compartment, and a VCN with a public and a private subnet. The private subnet needs a NAT gateway and a service gateway.
- a VM in that VCN, allowed as an instance principal to manage clusters, nodes and network rules in the compartment
- room in your OCI limits for 2 E5 OCPUs and 16 GB of memory

Run these commands on that VM:

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars and add your own values.
terraform init
terraform plan
terraform apply
```

On the first run, the plan should say `9 to add, 0 to change, 0 to destroy`. After the apply, a new plan should say `No changes`.

Keep `terraform.tfstate`. It is how Terraform knows what it created. Git ignores it.

## Connect to the cluster

The Kubernetes API is private, so this works only from the VM set in `ops_host_ip`. Install `kubectl` 1.36 first. Then, in the `terraform` folder:

```bash
oci ce cluster create-kubeconfig \
  --auth instance_principal \
  --cluster-id "$(terraform output -raw cluster_id)" \
  --file "$HOME/.kube/config" \
  --region us-ashburn-1 \
  --token-version 2.0.0 \
  --kube-endpoint PRIVATE_ENDPOINT

export OCI_CLI_AUTH=instance_principal
kubectl get nodes
```

You should see two nodes with the status `Ready`.

The `export` line matters. Without it, `kubectl` looks for an API key and fails with `executable oci failed with exit code 1`. To make it permanent, add this under `exec:` in `~/.kube/config`, in place of `env: []`:

```yaml
env:
- name: OCI_CLI_AUTH
  value: instance_principal
```

## Cost

Estimates from Oracle's list prices in December 2026, for a 31-day month in US dollars:

| Item | Per day | Per month |
|---|---|---|
| 2 worker nodes | $2.21 | $68 |
| ops-host VM (1 OCPU, 12 GB) | $1.30 | $40 |
| Boot volumes (141 GB) | $0 | $0, within the 200 GB free allowance |
| Basic cluster | $0 | $0 |
| **Total** | **about $3.50** | **about $109** |

**Pause the nodes.** Set `node_count = 0` in `terraform.tfvars` and run `terraform apply`. This deletes the nodes and stops their cost. The cluster stays. Set it back to 2 and apply again to resume.

**Remove everything.** Run `terraform destroy`. This removes the cluster, nodes and network rules. The VCN, subnets and ops-host stay, because Terraform only looks them up.

## Secrets

There are no API keys in this project. Real values go in `terraform.tfvars`, which git ignores. The kubeconfig stays in your home folder, outside the repo.
