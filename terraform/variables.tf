variable "region" {
  description = "OCI region where the platform runs."
  type        = string
  default     = "us-ashburn-1"
}

variable "compartment_ocid" {
  description = "OCID of the existing OKE-POC compartment."
  type        = string

  validation {
    condition     = startswith(var.compartment_ocid, "ocid1.compartment.")
    error_message = "The compartment_ocid value must start with \"ocid1.compartment.\"."
  }
}

variable "vcn_ocid" {
  description = "OCID of the existing OKE-VCN network."
  type        = string

  validation {
    condition     = startswith(var.vcn_ocid, "ocid1.vcn.")
    error_message = "The vcn_ocid value must start with \"ocid1.vcn.\"."
  }
}
