output "network_self_link" {
  description = "Self link of the VPC network."
  value       = google_compute_network.vpc.id
}

output "subnet_self_link" {
  description = "Self link of the subnet."
  value       = google_compute_subnetwork.subnet.id
}

output "network_name" {
  description = "Name of the VPC network."
  value       = google_compute_network.vpc.name
}

output "subnet_name" {
  description = "Name of the subnet."
  value       = google_compute_subnetwork.subnet.name
}

output "firewall_names" {
  description = "Names of the firewall rules: [web, ssh-iap]."
  value       = [google_compute_firewall.web.name, google_compute_firewall.ssh_iap.name]
}
