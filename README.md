# OKE booking platform

A booking and reminder platform for small clinics and salons, running on Oracle Cloud. It is a portfolio proof of concept that shows how to design a container platform on Oracle Kubernetes Engine (OKE).

## The problem

No-shows cost small businesses money. Cheap booking tools often crash on busy mornings, when they are needed most.

The platform will:

- take bookings without booking a slot twice
- send reminders before each visit
- stay up when many people book at once

## Status

Step 4 is done: the platform is running and can take bookings. Load tests are next. Reminders are written to a log for now, not emailed.

| Part | Status |
|---|---|
| Architecture and decisions | Written |
| Terraform sign-in and lookup of the existing network | Working |
| OKE cluster and worker nodes | Working |
| PostgreSQL with two copies and automatic failover | Working |
| Booking API over HTTPS, and reminder worker | Working |
| Load tests against the targets | Planned |

## Read more

- [Architecture](docs/architecture.md): requirements, success criteria, layers and OCI services.
- [Decisions](docs/decisions.md): six main choices and their trade-offs.

## Folders

```
docs/        Design documents
terraform/   Network rules, OKE cluster, worker nodes and lookups of existing OCI resources
app/         Booking API, reminder worker and their tests
demo/        Streamlit demo page that calls the API
k8s/         The database operator, the database and the app
db/          Tables, rules and their tests
scripts/     Setup, tests, deploy, backup and restore
CLAUDE.md    Working rules for the AI coding assistant used on this project
```

## Create the cluster

This creates resources that cost money. See [Cost](#cost) first.

You need:

- Terraform 1.17 or later
- the OCI command line tool, for the connection step
- an existing compartment, and a VCN with a public and a private subnet. The private subnet needs a NAT gateway and a service gateway.
- a VM in that VCN, allowed as an instance principal to manage clusters, nodes, network rules and image repositories in the compartment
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

On the first run, the plan should say `15 to add, 0 to change, 0 to destroy`. After the apply, a new plan should say `No changes`.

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

## Create the database

This creates two 50 GB block volumes, which cost money. Run these commands from the top folder of the repo:

```bash
# 1. The operator that runs PostgreSQL
kubectl apply --server-side -k k8s/operator
kubectl rollout status -n cnpg-system deploy/cnpg-controller-manager

# 2. The passwords and the database
kubectl apply -f k8s/database/namespace.yaml
scripts/create-db-secrets.sh
kubectl apply -f k8s/database/cluster.yaml
kubectl wait -n booking cluster/booking-db --for=condition=Ready --timeout=10m

# 3. The tests, then the tables
scripts/test-db.sh
scripts/apply-schema.sh
```

`scripts/test-db.sh` uses a temporary database, so it is safe to run at any time. Every line should say `PASS`.

## Start the app

You also need `podman` on ops-host. Run these commands from the top folder of the repo:

```bash
scripts/test-app.sh           # tests on a throwaway database on this machine
scripts/build-image.sh        # builds the image and pushes it to Oracle's registry
scripts/create-tls-cert.sh    # makes the HTTPS certificate, only needed once
scripts/deploy-app.sh         # starts the app and shows its public address
```

After a change in `app/`, commit it, then run the build and deploy scripts again.

Create a business. The secret key is shown only once:

```bash
scripts/create-business.sh "My salon" --timezone America/New_York
```

Then open `https://<EXTERNAL-IP>/docs` to try every API call. Your browser warns about the certificate, because it is self-made. Only the addresses in `api_allowed_cidrs` can open the page.

| Who | Can do | Needs |
|---|---|---|
| Customer | See free slots and book | Nothing |
| Customer | See, move or cancel a booking | The code from the booking, as `X-Booking-Code` |
| Business | Add staff, set open times, list bookings | The business key, as `X-Business-Key` |

To see the reminders:

```bash
kubectl logs -n booking deploy/reminder-worker
```

## Try the demo page

A small Streamlit page to book, move and cancel visits, and to manage a business. Please use made-up names and emails only.

**On ops-host:** run this, then open `http://localhost:8501`. VS Code can forward the port to your computer.

```bash
scripts/run-demo.sh <business id>
```

**On Streamlit Community Cloud:**

1. Set `allow_streamlit_cloud = true` in `terraform.tfvars` and apply. This lets Streamlit's published addresses reach the API. Other people's Streamlit apps share those addresses, and the API has no request limits, so turn it off after the demo.
2. Run `scripts/show-demo-settings.sh <business id>` and copy the output.
3. At `share.streamlit.io`, create an app from this repo with the main file `demo/app.py`. Under **Advanced settings**, choose Python 3.14 and paste the output into **Secrets**.

Never put the business key in the settings.

## Back up and restore

```bash
scripts/backup-db.sh
scripts/restore-db.sh ~/booking-backups/<file> booking_restored
```

Backups go to `~/booking-backups`. Restore always makes a new database and refuses to touch one that exists. Backups stay on ops-host, so copy important ones somewhere else.

## Cost

Estimates from Oracle's list prices in December 2026, for a 31-day month in US dollars:

| Item | Per day | Per month |
|---|---|---|
| 2 worker nodes | $2.21 | $68 |
| ops-host VM (1 OCPU, 12 GB) | $1.30 | $40 |
| Boot volumes (141 GB) | $0 | $0, within the 200 GB free allowance |
| Database volumes (100 GB) | $0.06 | $2, for the 41 GB over the free allowance |
| Load balancer (10 Mbps) | $0 | $0, the first one is free |
| Basic cluster | $0 | $0 |
| **Total** | **about $3.60** | **about $110** |

### Pause the nodes

This stops the cost of the nodes. The app is offline until you resume. The volumes stay and still count towards storage.

1. Stop the database, and wait until `kubectl get pods -n booking` shows no `booking-db` pods:

   ```bash
   kubectl annotate cluster booking-db -n booking --overwrite cnpg.io/hibernation=on
   ```

2. Set `node_count = 0` in `terraform.tfvars` and run `terraform apply`.

To resume, set `node_count = 2` and apply. When both nodes are `Ready`, start the database:

```bash
kubectl annotate cluster booking-db -n booking --overwrite cnpg.io/hibernation=off
```

### Remove everything

**This deletes all bookings.** Take a backup first if you want to keep them.

Delete the load balancer and the database before the cluster. Kubernetes made them, so Terraform does not know about them and would leave them behind.

1. Delete the load balancer, then the database and its volumes:

   ```bash
   kubectl delete service booking-api -n booking
   kubectl delete cluster booking-db -n booking
   ```

2. Wait until `kubectl get pv` says `No resources found`.
3. Run `terraform destroy` in the `terraform` folder.

The VCN, subnets and ops-host stay, because Terraform only looks them up.

## Secrets

There are no API keys in this project. Real values go in `terraform.tfvars`, which git ignores. The kubeconfig stays in your home folder, outside the repo. Database passwords are random and live only in Kubernetes Secrets, like the private key of the HTTPS certificate. Business keys and booking codes are stored only as hashes.
