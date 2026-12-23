# Signs in as the ops-host VM itself, so there are no API keys to store.
provider "oci" {
  auth   = "InstancePrincipal"
  region = var.region
}
