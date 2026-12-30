output "cluster_id" {
  description = "OCID of the OKE cluster. Used to create the kubeconfig."
  value       = oci_containerengine_cluster.main.id
}

output "kubernetes_api_private_endpoint" {
  description = "Private address of the Kubernetes API. Reachable only from ops-host and the cluster."
  value       = oci_containerengine_cluster.main.endpoints[0].private_endpoint
}
