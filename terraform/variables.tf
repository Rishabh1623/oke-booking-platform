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

variable "private_subnet_ocid" {
  description = "OCID of the existing private subnet. Holds the Kubernetes API, nodes and pods."
  type        = string

  validation {
    condition     = startswith(var.private_subnet_ocid, "ocid1.subnet.")
    error_message = "The private_subnet_ocid value must start with \"ocid1.subnet.\"."
  }
}

variable "public_subnet_ocid" {
  description = "OCID of the existing public subnet. Load balancers will go here later."
  type        = string

  validation {
    condition     = startswith(var.public_subnet_ocid, "ocid1.subnet.")
    error_message = "The public_subnet_ocid value must start with \"ocid1.subnet.\"."
  }
}

variable "ops_host_ip" {
  description = "Private IP address of ops-host. The only machine outside the cluster that may reach the Kubernetes API."
  type        = string

  validation {
    condition     = can(cidrhost("${var.ops_host_ip}/32", 0))
    error_message = "The ops_host_ip value must be a single IP address, such as 10.0.0.10."
  }
}

variable "kubernetes_version" {
  description = "Kubernetes version for the cluster and nodes. Must match the version in node_image_name."
  type        = string
  default     = "v1.36.6"
}

variable "node_image_name" {
  description = "Exact name of the node image. Pinned so a new Oracle image does not change the plan."
  type        = string
  default     = "Oracle-Linux-9.8-2026.11.20-0-OKE-1.36.6-2322"
}

variable "node_count" {
  description = "Number of worker nodes. Set to 0 to pause compute cost."
  type        = number
  default     = 2
}

variable "node_ad_numbers" {
  description = "Availability domains for worker nodes. Do not change this while the database has volumes there."
  type        = list(number)
  default     = [1, 2]

  validation {
    condition     = length(var.node_ad_numbers) > 0 && alltrue([for n in var.node_ad_numbers : contains([1, 2, 3], n)])
    error_message = "The node_ad_numbers value must list one or more of 1, 2 and 3."
  }
}

variable "node_ocpus" {
  description = "OCPUs per worker node."
  type        = number
  default     = 1
}

variable "node_memory_gb" {
  description = "Memory per worker node, in GB."
  type        = number
  default     = 8
}

variable "allow_streamlit_cloud" {
  description = "Lets apps on Streamlit Community Cloud reach the booking API. Other people's apps share these addresses."
  type        = bool
  default     = false
}

variable "api_allowed_cidrs" {
  description = "Public addresses that may open the booking API, each written like 203.0.113.10/32."
  type        = set(string)

  validation {
    condition     = length(var.api_allowed_cidrs) > 0 && alltrue([for c in var.api_allowed_cidrs : can(cidrhost(c, 0))])
    error_message = "The api_allowed_cidrs value must list at least one address range, such as 203.0.113.10/32."
  }

  validation {
    condition     = !contains(var.api_allowed_cidrs, "0.0.0.0/0")
    error_message = "The booking API must not be open to the whole internet. It has no request limits."
  }
}
