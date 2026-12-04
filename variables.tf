variable "project_id" {
  description = "GCP project ID where tkt is deployed."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a valid GCP project ID: 6-30 lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "name_prefix" {
  description = "Prefix for every resource name (<prefix>-vm, <prefix>-vpc, <prefix>-subnet, <prefix>-data, <prefix>-vm-sa, ...). Changing it on an existing deployment means replacing those resources; the data disk's prevent_destroy makes that plan fail."
  type        = string
  default     = "tkt"

  # 1-24 chars so the longest derived ID, the service account "<prefix>-vm-sa",
  # stays within its 30-char limit; every derived name stays a valid GCE name.
  validation {
    condition     = can(regex("^[a-z]([a-z0-9-]{0,22}[a-z0-9])?$", var.name_prefix))
    error_message = "name_prefix must be 1-24 lowercase letters, digits or hyphens, start with a letter and not end with a hyphen."
  }
}

variable "region" {
  description = "GCP region for the network. One of the supported regions: us-central1, us-east1 or us-west1."
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east1", "us-west1"], var.region)
    error_message = "region must be one of the supported regions: us-central1, us-east1 or us-west1."
  }
}

variable "zone" {
  description = "Zone for the tkt VM and its data disk. Must be inside var.region."
  type        = string
  default     = "us-central1-a"

  validation {
    condition     = startswith(var.zone, "${var.region}-")
    error_message = "zone must belong to var.region (e.g. us-central1-a for us-central1)."
  }
}

variable "tkt_image_tag" {
  description = "Tag of the tkt image to run (ghcr.io/heohlee/tkt:<tag>). Pin this instead of using a moving tag so upgrades are explicit."
  type        = string
  default     = "v0.3.0"

  validation {
    condition     = can(regex("^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$", var.tkt_image_tag))
    error_message = "tkt_image_tag must be a valid OCI tag: up to 128 letters, digits, '_', '.' or '-', not starting with '.' or '-'."
  }
}

variable "hostname" {
  description = "Public hostname Caddy should serve (e.g. tkt.example.com) and obtain a Let's Encrypt certificate for. Leave the default empty to use https://tkt.<dashed-ip>.sslip.io, derived from the VM's ephemeral external IP; note that hostname changes if the ephemeral IP changes."
  type        = string
  default     = ""

  # Regex, label by label: [a-z0-9] first char, then optionally
  # [a-z0-9-]{0,61}[a-z0-9] (middle + last char, so a label is 1-63 chars and
  # never starts or ends with a hyphen). The first label must be followed by
  # one or more "." + label groups, so a bare single label is rejected.
  validation {
    condition     = var.hostname == "" || can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)(\\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$", var.hostname))
    error_message = "hostname must be a DNS name made of letters, digits, hyphens and dots (e.g. tkt.example.com), or empty for the sslip.io default."
  }
}

variable "data_disk_size_gb" {
  description = "Size (GB) of the separate pd-standard disk holding tkt data (SQLite database + SMTP key). Limited to 20 GB to keep boot (10 GB) + data disks small."
  type        = number
  default     = 10

  validation {
    condition     = var.data_disk_size_gb >= 1 && var.data_disk_size_gb <= 20
    error_message = "data_disk_size_gb must be between 1 and 20 GB to keep boot (10 GB) + data disks small."
  }
}

variable "enable_snapshots" {
  description = "Create a daily snapshot schedule for the tkt data disk. Snapshots add snapshot storage cost: stored snapshot data is billed as persistent disk snapshot storage, kept for 7 days. Enable only if the data is worth that cost."
  type        = bool
  default     = false
}
