# Looks up the existing OKE-POC compartment. All project resources belong in it.
data "oci_identity_compartment" "poc" {
  id = var.compartment_ocid
}

# Looks up the existing OKE-VCN network. The cluster will use it, so we never recreate it.
data "oci_core_vcn" "main" {
  vcn_id = var.vcn_ocid
}
