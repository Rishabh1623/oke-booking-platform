# Pins Terraform and the OCI provider so every run uses versions we have tested.
terraform {
  required_version = ">= 1.17"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 10.1"
    }
  }
}
