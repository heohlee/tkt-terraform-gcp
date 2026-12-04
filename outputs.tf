output "external_ip" {
  description = "Public IP of the tkt VM. Ephemeral, not reserved; an in-use external IPv4 is billed while the VM runs (see Costs in the README)."
  value       = module.tkt_vm.external_ip
}

output "app_url" {
  description = "Public HTTPS URL served by Caddy (Let's Encrypt). Derived from the VM IP as sslip.io unless var.hostname is set; note it changes if the ephemeral IP changes. Null while the VM has no external IP (e.g. stopped)."
  value       = var.hostname != "" ? "https://${var.hostname}" : module.tkt_vm.external_ip == null ? null : "https://tkt.${join("-", split(".", module.tkt_vm.external_ip))}.sslip.io"
}

# A stopped VM has no external IP. That is a normal state, so it only warns
# (a precondition would block every plan/apply) and app_url renders as null.
check "external_ip" {
  assert {
    condition     = module.tkt_vm.external_ip != null
    error_message = "The VM has no external IP (stopped?); external_ip and app_url are null until it runs again."
  }
}

output "iap_ssh_command" {
  description = "Command to SSH into the VM (port 22 accepts connections only from the IAP range; OS Login uses your Google account identity)."
  value       = "gcloud compute ssh ${module.tkt_vm.instance_name} --zone=${var.zone} --tunnel-through-iap"
}
