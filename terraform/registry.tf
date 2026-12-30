# Stores the app's container image. Public, so nodes can pull it without a stored password.
# The code is already public on GitHub, and the image holds no secrets.
resource "oci_artifacts_container_repository" "app" {
  compartment_id = var.compartment_ocid
  display_name   = "oke-booking/app"
  is_public      = true
}
