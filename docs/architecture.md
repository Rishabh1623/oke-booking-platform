# Architecture

This document describes the design of the booking platform. It is a proof of concept. The network, cluster, worker nodes and database exist. The app is planned, not built. The [services table](#oci-services) shows what exists today.

## The problem

Small clinics and salons lose money when customers do not show up. Cheap booking tools often crash on busy mornings, when they are needed most.

The platform does two things:

- It takes bookings, even when many people book at once.
- It sends reminders, so fewer people forget.

## Requirements

### What it must do

- A business can set its open times.
- A customer can book, move or cancel a slot.
- A customer gets a reminder before the visit.
- A cancelled slot becomes free for someone else.

### How well it must do it

- **Correct:** a slot is never booked twice.
- **Available:** it stays up on busy mornings and when one node fails.
- **Separate:** one business can never see the data of another.
- **Private:** only the load balancer accepts traffic from the internet for the app.
- **Low cost:** it uses small sizes that suit a proof of concept.

### Out of scope

- Payments.
- A mobile app.
- Running in more than one region.
- Real customer or patient data. All test data is made up.

## Success criteria

These are targets for the finished platform. The app is not built, so only the database has been tested. See [Results so far](#results-so-far).

| Goal | Target | How we test it |
|---|---|---|
| Handles a busy morning | 50 bookings per second for 10 minutes, with under 1% errors | Load test |
| Stays fast | 95% of requests take under 500 ms | Same load test |
| No double bookings | 0 double bookings when 100 users try for one slot | Concurrency test |
| Survives a node failure | Service recovers within 2 minutes | Drain one node |
| Reminders go out | 99% are sent within 5 minutes of the due time | Compare due times with sent times |

The business goal is fewer no-shows. A proof of concept has no real customers, so we do not measure that here.

### Results so far

Measured on the database in December 2026.

| Test | Result |
|---|---|
| 100 sessions try to book one slot at once | 1 booked, 99 refused |
| Drain the node with the main database copy while bookings are written | 6.5 seconds without a confirmed booking. 0 of 130 confirmed bookings lost |
| Restore a backup into a new database | Rows, rules and permissions all match |

The drain was planned, so the main copy shut down cleanly. A sudden crash has not been tested and would probably take longer. Bookings tried during the switch fail, so the API must retry them.

## Layered design

```mermaid
flowchart TB
    user["Customers and businesses"]
    admin["Admin"]

    subgraph vcn["OKE-VCN 10.0.0.0/16"]
        subgraph public["Public subnet 10.0.0.0/24"]
            lb["Load balancer (planned)"]
            ops["ops-host VM"]
        end
        subgraph private["Private subnet 10.0.1.0/24"]
            k8s["Private Kubernetes API"]
            subgraph nodes["OKE worker nodes"]
                api["Booking API (planned)"]
                worker["Reminder worker (planned)"]
                db[("PostgreSQL main copy")]
                db2[("PostgreSQL second copy")]
            end
        end
        nat["NAT gateway"]
    end

    sender["Reminder service (planned)"]

    user -->|HTTPS| lb
    lb --> api
    api --> db
    worker --> db
    db -->|copies each change| db2
    worker --> nat
    nat --> sender
    admin -->|SSH| ops
    ops -->|kubectl| k8s
    k8s --> nodes
```

### 1. Edge

The load balancer sits in the public subnet. It is the only way in for app users. It handles HTTPS and passes requests to healthy pods.

### 2. Application

Two small services will run on OKE in the private subnet. The cluster exists, but the services are not built yet.

The cluster today:

- **Type:** basic, on Kubernetes 1.36.6.
- **Nodes:** two `VM.Standard.E5.Flex` nodes, each with 1 OCPU and 8 GB. The node pool uses availability domains 1 and 2, one node in each. Database volumes cannot leave their domain, so nodes must always return to the same two.
- **Pod network:** VCN-native. Each pod gets an address from the private subnet, with up to 31 pods per node.

The services:

- **Booking API:** handles requests from users. It keeps no state, so we can add more copies when it is busy.
- **Reminder worker:** finds visits that are coming up and sends reminders. It runs apart from the API, so slow reminders do not slow down bookings.

### 3. Data

One shared database holds the data for every business. Each tenant-owned row carries a `business_id`. A database rule stops two bookings for the same slot. The database has no public address.

- **Engine:** PostgreSQL 18, run in the cluster by the CloudNativePG operator.
- **Two copies:** one on each node. A booking is confirmed once both have saved it. If one copy is down, the other carries on alone.
- **Separation:** row-level security limits the API to one business at a time. If the API does not say which business, it sees nothing.
- **Users:** the API and the reminder worker each have their own user, with only the rights they need.
- **Backups:** a script saves a copy to ops-host when someone runs it.

Known gaps, accepted for a proof of concept:

- Backups are not automatic, and they sit on one VM.
- Any pod in the cluster can reach the database port. A password is still needed. Closing this needs a network policy engine such as Calico.

### 4. Operations

The ops-host VM runs Terraform and kubectl. It signs in to OCI as an instance principal, so there are no API keys to store. Logs and metrics will show how the app is doing.

### 5. Security

Security applies to every layer.

- **Identity:** access comes from IAM policies, not stored keys.
- **Network:** worker nodes and the database are private. SSH to ops-host is limited to a known address.
- **Kubernetes API:** it has no public address. Only ops-host, the nodes and the pods can reach it.
- **Network security groups:** one group protects the Kubernetes API and one protects the nodes and pods. They share a subnet, so the groups keep their rules apart.
- **Secrets:** secrets stay out of the repo. Database passwords are random and live in Kubernetes Secrets. The plan is to move them to OCI Vault.
- **Data:** every query from the API is limited to one business.

## How a booking works

1. A customer picks a slot and sends the request over HTTPS.
2. The load balancer passes it to a booking API pod.
3. The API saves the booking. If the slot is already taken, the database refuses it.
4. The customer sees a clear answer: booked, or pick another slot.
5. Later, the reminder worker finds the booking and sends a reminder.

## OCI services

| Service | What it does here | Why we chose it | Status |
|---|---|---|---|
| Compartment (OKE-POC) | Holds all project resources | Keeps the project apart from other work | Exists |
| VCN and subnets | Private network with one public and one private subnet | Separates what is public from what is not | Exists |
| Internet gateway | Connects the public subnet to the internet | The load balancer and ops-host need it | Exists |
| NAT gateway | Lets private nodes reach out to the internet | Nodes need no public address | Exists |
| Service gateway | Private path to Oracle services | Traffic to those services stays off the internet | Exists |
| Compute (ops-host) | Runs Terraform and kubectl | One controlled place to manage the platform | Exists |
| IAM (instance principal) | Lets ops-host call OCI | No API keys to store or leak | Exists |
| Kubernetes Engine (OKE) | Runs the API and the worker | Scales pods and replaces failed ones | Exists. The app is not built yet |
| Load Balancer | Takes in user traffic | Sends traffic only to healthy targets | Planned |
| Container Registry | Stores container images | Works with OCI access rules | Planned |
| Block Volume | Two 50 GB volumes, one for each database copy | Data stays when a pod or node is replaced | Exists |
| Vault | Stores secrets | Keeps passwords out of the repo | Planned |
| Logging and Monitoring | Collects logs and metrics | Shows problems and proves the targets | Planned |
| Reminder sending (service not chosen) | Delivers reminders to customers | Email is the likely first choice | Planned |

The reasons behind the main choices are in [decisions.md](decisions.md).
