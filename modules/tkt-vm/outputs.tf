output "external_ip" {
  description = "Public (ephemeral) IP of the VM; null while it has none (e.g. the VM is stopped)."
  # null instead of "" (stopped VM) so callers cannot render an empty IP; the
  # root module warns about it in check "external_ip" without blocking plans.
  value = google_compute_instance.vm.network_interface[0].access_config[0].nat_ip != "" ? google_compute_instance.vm.network_interface[0].access_config[0].nat_ip : null
}

output "instance_name" {
  description = "Name of the compute instance."
  value       = google_compute_instance.vm.name
}

output "data_disk_name" {
  description = "Name of the data disk."
  value       = google_compute_disk.data.name
}

output "service_account_id" {
  description = "Account ID of the VM's service account (<name>-sa), the part of its email before '@'."
  value       = google_service_account.vm.account_id
}
