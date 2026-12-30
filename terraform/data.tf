# Looks up the existing OKE-POC compartment. All project resources belong in it.
data "oci_identity_compartment" "poc" {
  id = var.compartment_ocid
}

# Looks up the existing OKE-VCN network. The cluster will use it, so we never recreate it.
data "oci_core_vcn" "main" {
  vcn_id = var.vcn_ocid
}

# Looks up the existing private subnet, where the cluster will run.
data "oci_core_subnet" "private" {
  subnet_id = var.private_subnet_ocid
}

# Looks up the existing public subnet, where load balancers will go later.
data "oci_core_subnet" "public" {
  subnet_id = var.public_subnet_ocid
}

# Lists the availability domains, so nodes can be spread across them.
data "oci_identity_availability_domains" "all" {
  compartment_id = var.compartment_ocid
}

# Lists the node images OKE offers, so we can find the OCID of the pinned image.
data "oci_containerengine_node_pool_option" "all" {
  node_pool_option_id = "all"
  compartment_id      = var.compartment_ocid
}
