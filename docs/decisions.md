# Design decisions

This document records four main choices and what we give up with each one. The full design is in [architecture.md](architecture.md).

| # | Decision | Choice |
|---|---|---|
| 1 | Shared database or one per business | Shared database |
| 2 | OKE or OCI Container Instances | OKE |
| 3 | Private or public worker nodes | Private worker nodes |
| 4 | Basic or enhanced cluster | Basic cluster |

## 1. Shared database or one per business

### Context

Many small businesses will use the platform. Each one has little data. No business may ever see the data of another.

### Options

| | Shared database | One database per business |
|---|---|---|
| Cost | Low. One database to pay for | Grows with every new business |
| Adding a business | Add a row | Create and set up a database |
| Schema changes | Run once | Run once per business |
| Data separation | Depends on correct rules in the app and database | Strong. The data is physically apart |
| Busy neighbours | One busy business can slow the others | Less likely to affect others |
| Restore one business | Hard. Its data is mixed with the rest | Easy |

### Choice

One shared database. Every tenant-owned row carries a `business_id`.

### Why

The businesses are small, so a database for each would cost too much and take too much work to run.

### What we give up

- **Weaker separation.** One missed filter could show data to the wrong business. We plan to reduce this risk in two ways: limit access by `business_id` in one place in the code, and test that one business cannot read the data of another. If the engine supports row-level rules, we will use those too.
- **Shared load.** A very busy business can slow the others.
- **Harder restores.** We cannot simply restore one business from a backup.

### When to change our mind

- A customer or a law requires separate storage. This is more likely for clinics.
- One business grows far larger than the rest. It could then move to its own database.

## 2. OKE or OCI Container Instances

### Context

The app has two containers: a booking API and a reminder worker. Traffic is low most of the day and jumps on busy mornings.

### Options

| | OKE | Container Instances |
|---|---|---|
| Scaling | Built-in tools can add pods and nodes. We set the rules | No built-in autoscaling. We would build it |
| Load balancing | Kubernetes can create and update the load balancer | We set up and update the load balancer |
| New versions | Rolling updates are built in | We replace instances ourselves |
| Failed containers | Pods are restarted, or moved if a node fails | Containers can restart, but we handle a lost instance |
| Effort to learn and run | High. Clusters need upgrades and care | Low. There is no cluster |
| Cost when quiet | Worker nodes cost money even when idle | Pay only for the instances that run |

Sources: [Oracle's comparison of container options](https://docs.oracle.com/en-us/iaas/Content/generative-ai/application-comparison.htm) and [Oracle's design for autoscaling Container Instances](https://docs.oracle.com/en/solutions/autoscale-oracle-container-instances).

### Choice

OKE.

### Why

Busy mornings are the heart of the problem. OKE gives us scaling, recovery and safe updates without building them ourselves.

There is a second reason. This is a portfolio project, and it exists to show container platform design.

### What we give up

- **Simplicity.** For two small containers, OKE is more than we strictly need. Container Instances could be enough for a very small version.
- **Low idle cost.** We pay for worker nodes at quiet times.
- **Time.** Someone must upgrade the cluster and its nodes.

### When to change our mind

- Load tests show that a few fixed containers handle the busiest morning.
- Nobody has the time or skill to look after a cluster.

The app runs in standard containers, so a later move would mostly change the platform and not the app.

## 3. Private or public worker nodes

### Context

Worker nodes run the app. Users only need to reach the load balancer. They never need to reach a node.

### Options

| | Private nodes | Public nodes |
|---|---|---|
| Reachable from the internet | No. Nodes have no public address | Possible. Only firewall rules protect them |
| Outbound traffic | Goes through the NAT and service gateways | Goes straight to the internet |
| Debugging | Connect through ops-host first | Connect directly |
| Effect of a wrong firewall rule | Limited. There is still no public address | Could expose a node |

### Choice

Private nodes, in the existing private subnet.

### Why

It removes a whole path of attack for little effort. The private subnet already has a NAT gateway and a service gateway, so nodes can pull images and reach Oracle services.

### What we give up

- **Direct access.** We must go through ops-host to debug a node.
- **A simpler path out.** Traffic to the internet depends on the NAT gateway and its route. If either is wrong, nodes cannot reach outside services.

Private nodes do not make the app safe on their own. We still need tight network rules, updates and careful access control.

### When to change our mind

We do not expect to. If an app needs a public entry point, we would add it to the load balancer and keep the nodes private.

## 4. Basic or enhanced cluster

### Context

OKE has two cluster types. Both run the same Kubernetes and use the same worker nodes. They differ in price and extra features.

### Options

| | Basic | Enhanced |
|---|---|---|
| Cluster fee | None | $0.10 per hour, about $74 a month |
| Uptime guarantee for the control plane | No | Yes |
| Pods sign in to OCI as themselves (workload identity) | No | Yes |
| Managed add-ons | No | Yes |
| Virtual nodes | No | Yes |
| Changing later | Can be upgraded to enhanced if it uses VCN-native networking | Cannot go back to basic |

Sources: [Oracle's guide to enhanced and basic clusters](https://docs.oracle.com/iaas/Content/ContEng/Tasks/contengworkingwithenhancedclusters.htm) and Oracle's public price list, December 2026.

### Choice

A basic cluster with VCN-native networking.

### Why

The fee would cost more than both worker nodes together, which are about $68 a month. The app does not need the extra features yet. VCN-native networking keeps the upgrade open.

### What we give up

- **Workload identity.** If a pod needs to call an OCI service, such as Vault, it must sign in another way.
- **An uptime guarantee.** Oracle does not promise a level of uptime for the control plane.
- **Managed add-ons.** We install and update extra cluster tools ourselves.

### When to change our mind

- Pods need their own access to OCI services.
- Real businesses depend on the platform.
