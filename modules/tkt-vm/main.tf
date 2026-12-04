# Dedicated least-privilege service account. Only logging and monitoring
# writers: a compromised container cannot touch the infrastructure around it.
resource "google_service_account" "vm" {
  account_id   = "${var.name}-sa"
  display_name = "tkt VM least-privilege service account"
}

resource "google_project_iam_member" "log_writer" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.vm.email}"
}

resource "google_project_iam_member" "metric_writer" {
  project = var.project_id
  role    = "roles/monitoring.metricWriter"
  member  = "serviceAccount:${google_service_account.vm.email}"
}

# Separate persistent disk; tkt's SQLite database and SMTP key live here,
# so replacing the VM never touches the data. Optional snapshots are attached
# below when var.enable_snapshots is on.
resource "google_compute_disk" "data" {
  name = var.data_disk_name
  zone = var.zone
  size = var.data_disk_size_gb
  type = "pd-standard"

  lifecycle {
    # Any plan that would delete this disk fails, including a shrink of
    # var.data_disk_size_gb (disks cannot shrink in place, so the provider
    # plans a replacement). To destroy it deliberately, first set this to
    # false (or `terraform state rm module.tkt_vm.google_compute_disk.data`
    # and delete the disk with gcloud), then apply/destroy.
    prevent_destroy = true
  }
}

# Daily snapshots are an explicit opt-in: they add snapshot storage cost
# (see variable description), so the cost caveat is documented where the
# user flips it.
resource "google_compute_resource_policy" "data_snapshots" {
  count  = var.enable_snapshots ? 1 : 0
  name   = "${var.data_disk_name}-daily"
  region = var.region

  snapshot_schedule_policy {
    schedule {
      daily_schedule {
        days_in_cycle = 1
        start_time    = "04:00"
      }
    }

    retention_policy {
      max_retention_days = 7
    }
  }
}

resource "google_compute_disk_resource_policy_attachment" "data_snapshots" {
  count = var.enable_snapshots ? 1 : 0
  name  = google_compute_resource_policy.data_snapshots[0].name
  disk  = google_compute_disk.data.name
  zone  = var.zone
}

# Tracks the rendered bootstrap so the VM below is replaced when it changes.
resource "terraform_data" "user_data" {
  input = sha256(local.user_data)
}

resource "google_compute_instance" "vm" {
  name         = var.name
  machine_type = var.machine_type
  zone         = var.zone
  tags         = var.vm_tags

  # Shielded VM (secure boot + vTPM + integrity monitoring) and OS Login.
  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
    # COS ships container logs to Cloud Logging (the SA's only write role).
    google-logging-enabled = "true"
    user-data              = local.user_data
  }

  boot_disk {
    initialize_params {
      # Container-Optimized OS: keeps the host to Docker + systemd.
      image = "projects/cos-cloud/global/images/family/cos-stable"
      size  = 10
      type  = "pd-standard"
    }
  }

  attached_disk {
    source = google_compute_disk.data.self_link
    # Fixed device name so the bootstrap finds the disk at
    # /dev/disk/by-id/google-<data_disk_name>.
    device_name = var.data_disk_name
  }

  network_interface {
    subnetwork = var.subnet_self_link
    # A public IP is this deployment's entry point: Caddy terminates HTTPS
    # directly on the VM, without a paid load balancer in front.
    # trivy:ignore:AVD-GCP-0031
    access_config {}

    # Ephemeral external IP, not a reserved static one: nothing to release on
    # destroy and no charge while the VM is stopped (an in-use external IPv4
    # is billed while the VM runs; see Costs in the README). Trade-off: the IP
    # can change on VM replacement and on a stop/start, and with it the
    # https://tkt.<dashed-ip>.sslip.io hostname and its Let's Encrypt
    # certificate; the bootstrap re-derives the hostname from the metadata
    # server at every boot and var.hostname can pin a fixed domain instead.
  }

  service_account {
    email = google_service_account.vm.email
    scopes = [
      "https://www.googleapis.com/auth/logging.write",
      "https://www.googleapis.com/auth/monitoring.write",
    ]
  }

  lifecycle {
    # Metadata updates in place without re-running the bootstrap, so a changed
    # user-data (e.g. a new image tag) replaces the VM; the data disk survives.
    replace_triggered_by = [terraform_data.user_data]
  }
}
