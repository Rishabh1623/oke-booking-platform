output "cluster_id" {
  description = "OCID of the OKE cluster. Used to create the kubeconfig."
  value       = oci_containerengine_cluster.main.id
}

output "kubernetes_api_private_endpoint" {
  description = "Private address of the Kubernetes API. Reachable only from ops-host and the cluster."
  value       = oci_containerengine_cluster.main.endpoints[0].private_endpoint
}

output "load_balancer_nsg_id" {
  description = "OCID of the load balancer's security group. Used by scripts/deploy-app.sh."
  value       = oci_core_network_security_group.load_balancer.id
}

output "image_repository" {
  description = "Where the app's image is stored. Used by the build and deploy scripts."
  value       = "${var.region}.ocir.io/${oci_artifacts_container_repository.app.namespace}/${oci_artifacts_container_repository.app.display_name}"
}
