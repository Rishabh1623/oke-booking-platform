# The existing subnet rules already allow all outbound traffic and the ICMP that OKE needs.
# These groups only add the inbound rules.

# Controls who can reach the Kubernetes API.
resource "oci_core_network_security_group" "api" {
  compartment_id = var.compartment_ocid
  vcn_id         = var.vcn_ocid
  display_name   = "oke-api"
}

# Controls who can reach the worker nodes and pods.
resource "oci_core_network_security_group" "workers" {
  compartment_id = var.compartment_ocid
  vcn_id         = var.vcn_ocid
  display_name   = "oke-workers"
}

# Lets nodes and pods call the Kubernetes API.
resource "oci_core_network_security_group_security_rule" "api_from_workers" {
  network_security_group_id = oci_core_network_security_group.api.id
  description               = "Nodes and pods to Kubernetes API"
  direction                 = "INGRESS"
  protocol                  = "6" # TCP
  source_type               = "NETWORK_SECURITY_GROUP"
  source                    = oci_core_network_security_group.workers.id

  tcp_options {
    destination_port_range {
      min = 6443
      max = 6443
    }
  }
}

# Lets nodes and pods talk to the OKE control plane, which uses its own port.
resource "oci_core_network_security_group_security_rule" "control_plane_from_workers" {
  network_security_group_id = oci_core_network_security_group.api.id
  description               = "Nodes and pods to OKE control plane"
  direction                 = "INGRESS"
  protocol                  = "6" # TCP
  source_type               = "NETWORK_SECURITY_GROUP"
  source                    = oci_core_network_security_group.workers.id

  tcp_options {
    destination_port_range {
      min = 12250
      max = 12250
    }
  }
}

# Lets ops-host run kubectl. No other machine outside the cluster can.
resource "oci_core_network_security_group_security_rule" "api_from_ops_host" {
  network_security_group_id = oci_core_network_security_group.api.id
  description               = "kubectl from ops-host"
  direction                 = "INGRESS"
  protocol                  = "6" # TCP
  source_type               = "CIDR_BLOCK"
  source                    = "${var.ops_host_ip}/32"

  tcp_options {
    destination_port_range {
      min = 6443
      max = 6443
    }
  }
}

# Lets pods and nodes talk to each other, even when they are on different nodes.
resource "oci_core_network_security_group_security_rule" "workers_from_workers" {
  network_security_group_id = oci_core_network_security_group.workers.id
  description               = "Traffic between nodes and pods"
  direction                 = "INGRESS"
  protocol                  = "all"
  source_type               = "NETWORK_SECURITY_GROUP"
  source                    = oci_core_network_security_group.workers.id
}

# Lets the control plane manage nodes and reach pods.
resource "oci_core_network_security_group_security_rule" "workers_from_api" {
  network_security_group_id = oci_core_network_security_group.workers.id
  description               = "Control plane to nodes and pods"
  direction                 = "INGRESS"
  protocol                  = "all"
  source_type               = "NETWORK_SECURITY_GROUP"
  source                    = oci_core_network_security_group.api.id
}

# The addresses that Streamlit Community Cloud apps connect from. They can change without notice.
# Source: https://docs.streamlit.io/deploy/streamlit-community-cloud/status
locals {
  streamlit_cloud_cidrs = [
    "35.230.127.150/32",
    "35.203.151.101/32",
    "34.19.100.134/32",
    "34.83.176.217/32",
    "35.230.58.211/32",
    "35.203.187.165/32",
    "35.185.209.55/32",
    "34.127.88.74/32",
    "34.127.0.121/32",
    "35.230.78.192/32",
    "35.247.110.67/32",
    "35.197.92.111/32",
    "34.168.247.159/32",
    "35.230.56.30/32",
    "34.127.33.101/32",
    "35.227.190.87/32",
    "35.199.156.97/32",
    "34.82.135.155/32",
  ]
}

# Controls who can reach the load balancer.
resource "oci_core_network_security_group" "load_balancer" {
  compartment_id = var.compartment_ocid
  vcn_id         = var.vcn_ocid
  display_name   = "oke-load-balancer"
}

# Lets only the listed addresses open the booking API over HTTPS.
resource "oci_core_network_security_group_security_rule" "load_balancer_from_allowed" {
  for_each = setunion(var.api_allowed_cidrs, var.allow_streamlit_cloud ? local.streamlit_cloud_cidrs : [])

  network_security_group_id = oci_core_network_security_group.load_balancer.id
  description               = "HTTPS from an allowed address"
  direction                 = "INGRESS"
  protocol                  = "6" # TCP
  source_type               = "CIDR_BLOCK"
  source                    = each.value

  tcp_options {
    destination_port_range {
      min = 443
      max = 443
    }
  }
}

# Lets the load balancer pass requests to the nodes. Kubernetes picks a port in this range.
resource "oci_core_network_security_group_security_rule" "workers_from_load_balancer" {
  network_security_group_id = oci_core_network_security_group.workers.id
  description               = "Load balancer to services on the nodes"
  direction                 = "INGRESS"
  protocol                  = "6" # TCP
  source_type               = "NETWORK_SECURITY_GROUP"
  source                    = oci_core_network_security_group.load_balancer.id

  tcp_options {
    destination_port_range {
      min = 30000
      max = 32767
    }
  }
}

# Lets the load balancer check which nodes are healthy.
resource "oci_core_network_security_group_security_rule" "health_from_load_balancer" {
  network_security_group_id = oci_core_network_security_group.workers.id
  description               = "Load balancer health checks"
  direction                 = "INGRESS"
  protocol                  = "6" # TCP
  source_type               = "NETWORK_SECURITY_GROUP"
  source                    = oci_core_network_security_group.load_balancer.id

  tcp_options {
    destination_port_range {
      min = 10256
      max = 10256
    }
  }
}
