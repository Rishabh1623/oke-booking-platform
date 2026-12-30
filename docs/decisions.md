# Design decisions

This document records six main choices and what we give up with each one. The full design is in [architecture.md](architecture.md).

| # | Decision | Choice |
|---|---|---|
| 1 | Shared database or one per business | Shared database |
| 2 | OKE or OCI Container Instances | OKE |
| 3 | Private or public worker nodes | Private worker nodes |
| 4 | Basic or enhanced cluster | Basic cluster |
| 5 | Database in the cluster or managed by OCI | In the cluster |
| 6 | Keys and codes or user accounts | Keys and codes |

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

- **Weaker separation.** One missed filter could show data to the wrong business. We reduce this risk in two ways: limit access by `business_id` in one place in the code, and test that one business cannot read the data of another. We also use PostgreSQL row-level security, so the database itself refuses the wrong rows.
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

## 5. Database in the cluster or managed by OCI

### Context

The platform needs PostgreSQL. It must keep working when one node fails. A block volume can only be used in one availability domain, so a single copy could not move to the other node.

### Options

| | In the cluster | OCI Database with PostgreSQL |
|---|---|---|
| Extra cost | About $2 a month for storage. It runs on nodes we already pay for | $0.098 per OCPU hour, about $73 a month for one OCPU. Storage is extra |
| Failover | Handled by the CloudNativePG operator. We test it | Handled by OCI |
| Backups | Our job | Handled by OCI |
| Updates | Our job | Mostly handled by OCI |
| Shares resources with the app | Yes | No |
| Moving to another cloud | Easy. It is standard PostgreSQL and Kubernetes | Data can move, but the setup is specific to OCI |

The price is from Oracle's public price list, December 2026.

### Choice

In the cluster, with two copies on different nodes.

### Why

It costs far less, and it meets the node failure target for the database. When the main database pod was deleted during bookings, the slowest booking took 3.1 seconds and none were lost.

### What we give up

- **Hands-off care.** We look after backups, updates and problems ourselves.
- **Separate resources.** A busy app and the database compete for the same two small nodes.
- **Simple shutdown.** The database must be stopped before the nodes are paused, and deleted before the cluster is removed.

### When to change our mind

- Real businesses depend on the platform. A managed database is then the better choice.
- Load tests show that the app and the database slow each other down.

## 6. Keys and codes or user accounts

### Context

The database keeps businesses apart, but only if the API knows which business is calling. Customers must also be able to change their own booking and nobody else's.

### Options

| | Keys and codes | User accounts |
|---|---|---|
| For the customer | No sign-up. They get a secret code when they book | Must sign up and remember a password |
| For the business | One secret key | One account for each person |
| Work to build | Low | High. Needs passwords, resets and sessions, or an outside sign-in service |
| Who did what | We know the business, not the person | We know the person |
| If a secret leaks | Whoever has it can use it | A person can change their password |

### Choice

A secret key for each business and a secret code for each booking. They are long and random, shown once, and stored only as hashes.

### Why

Customers can book in one step, with no account to make. It is also far less code to build and protect, which suits a proof of concept.

### What we give up

- **Replacing a key.** There is no way to do this yet. A leaked business key stays valid.
- **Knowing the person.** Everyone at a business shares one key.
- **Finding a lost code.** A customer who loses it must contact the business, and the API has no way yet for the business to cancel for them.

### When to change our mind

- A business has several staff who need different rights.
- Real customer data is stored.
