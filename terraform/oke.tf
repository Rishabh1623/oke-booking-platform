locals {
  # Maps each node image name to its OCID. A wrong name in node_image_name fails the plan.
  node_image_ids = {
    for source in data.oci_containerengine_node_pool_option.all.sources :
    source.source_name => source.image_id
  }
}

# The Kubernetes control plane, run by Oracle. Basic type, so there is no cluster fee.
resource "oci_containerengine_cluster" "main" {
  compartment_id     = var.compartment_ocid
  vcn_id             = var.vcn_ocid
  name               = "oke-booking"
  kubernetes_version = var.kubernetes_version
  type               = "BASIC_CLUSTER"

  # Pods get addresses from the subnet. A basic cluster needs this to be upgraded later.
  cluster_pod_network_options {
    cni_type = "OCI_VCN_IP_NATIVE"
  }

  # Keeps the Kubernetes API private. Only the oke-api rules let traffic in.
  endpoint_config {
    is_public_ip_enabled = false
    subnet_id            = data.oci_core_subnet.private.id
    nsg_ids              = [oci_core_network_security_group.api.id]
  }

  # Load balancers will go in the public subnet later. None is created now.
  options {
    service_lb_subnet_ids = [data.oci_core_subnet.public.id]
  }
}

# The worker nodes that run our pods. Two nodes, so the app can survive losing one.
resource "oci_containerengine_node_pool" "main" {
  compartment_id     = var.compartment_ocid
  cluster_id         = oci_containerengine_cluster.main.id
  name               = "oke-booking-workers"
  kubernetes_version = var.kubernetes_version
  node_shape         = "VM.Standard.E5.Flex"

  node_shape_config {
    ocpus         = var.node_ocpus
    memory_in_gbs = var.node_memory_gb
  }

  node_source_details {
    source_type = "IMAGE"
    image_id    = local.node_image_ids[var.node_image_name]
  }

  node_config_details {
    size    = var.node_count
    nsg_ids = [oci_core_network_security_group.workers.id]

    # Spreads nodes over the chosen availability domains, so one outage does not take them all.
    # Database volumes cannot leave their domain, so new nodes must return to the same ones.
    dynamic "placement_configs" {
      for_each = [
        for ad in data.oci_identity_availability_domains.all.availability_domains :
        ad if contains(var.node_ad_numbers, tonumber(regex("[0-9]+$", ad.name)))
      ]

      content {
        availability_domain = placement_configs.value.name
        subnet_id           = data.oci_core_subnet.private.id
      }
    }

    # Pods share the private subnet with the nodes and follow the same rules.
    node_pool_pod_network_option_details {
      cni_type          = "OCI_VCN_IP_NATIVE"
      max_pods_per_node = 31
      pod_subnet_ids    = [data.oci_core_subnet.private.id]
      pod_nsg_ids       = [oci_core_network_security_group.workers.id]
    }
  }

  # Nodes need these rules to join the cluster, so the rules must exist first.
  depends_on = [
    oci_core_network_security_group_security_rule.api_from_workers,
    oci_core_network_security_group_security_rule.control_plane_from_workers,
    oci_core_network_security_group_security_rule.workers_from_api,
    oci_core_network_security_group_security_rule.workers_from_workers,
  ]
}
