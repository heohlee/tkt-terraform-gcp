variable "project_id" {
  description = "GCP project the VM and IAM bindings live in."
  type        = string
}

variable "name" {
  description = "Base name for the VM and its service account. Max 27 chars: the service account ID <name>-sa must be 6-30 chars."
  type        = string
}

variable "region" {
  description = "Region of the snapshot resource policy (the region that contains var.zone)."
  type        = string
}

variable "zone" {
  description = "Zone for the VM, its data disk and the snapshot attachment."
  type        = string
}

variable "subnet_self_link" {
  description = "Subnet the VM's primary interface uses."
  type        = string
}

variable "machine_type" {
  description = "Machine type; the root module fixes it to e2-micro."
  type        = string
}

variable "vm_tags" {
  description = "Instance tags the network module's firewall rules target."
  type        = list(string)
}

variable "tkt_image" {
  description = "Full reference of the tkt container image, e.g. ghcr.io/heohlee/tkt:v0.3.0."
  type        = string

  # The tag must be explicit and follow the OCI tag grammar; it is also
  # rendered into a single-quoted shell assignment in run.sh.
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9._/:-]*:[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$", var.tkt_image))
    error_message = "tkt_image must be <repository>:<tag> with a valid OCI tag (letters, digits, '_', '.', '-'; max 128; not starting with '.' or '-')."
  }
}

variable "caddy_image" {
  description = "Caddy container image that terminates HTTPS and reverse-proxies to tkt:8080."
  type        = string
  default     = "caddy:2.11.9"
}

variable "data_disk_name" {
  description = "Name of the separate data disk (device shows up on the VM as /dev/disk/by-id/google-<name>)."
  type        = string
}

variable "data_disk_size_gb" {
  description = "Size (GB) of the data disk."
  type        = number
}

variable "enable_snapshots" {
  description = "Attach a daily snapshot schedule to the data disk (billed snapshot storage)."
  type        = bool
}

variable "hostname" {
  description = "Optional Caddy hostname; empty lets the bootstrap derive https://tkt.<dashed-ip>.sslip.io from the VM's external IP on every boot."
  type        = string
}
