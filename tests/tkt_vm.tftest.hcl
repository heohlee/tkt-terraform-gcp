# tkt-vm module: rendered user-data and output guards, against a mocked
# google provider (plan-only, so the prevent_destroy data disk is never
# destroyed by test cleanup).
mock_provider "google" {}

variables {
  project_id        = "tkt-test-project"
  name              = "tkt-vm"
  region            = "us-central1"
  zone              = "us-central1-a"
  subnet_self_link  = "projects/tkt-test-project/regions/us-central1/subnetworks/tkt-subnet"
  machine_type      = "e2-micro"
  vm_tags           = ["tkt-vm"]
  tkt_image         = "ghcr.io/heohlee/tkt:v0.3.0"
  data_disk_name    = "tkt-data"
  data_disk_size_gb = 10
  enable_snapshots  = false
  hostname          = ""
}

run "user_data_pins_images_and_owns_restarts" {
  command = plan

  module {
    source = "./modules/tkt-vm"
  }

  assert {
    condition     = strcontains(google_compute_instance.vm.metadata["user-data"], "TKT_IMAGE='ghcr.io/heohlee/tkt:v0.3.0'")
    error_message = "user-data must run the pinned tkt image tag."
  }

  assert {
    condition     = can(regex("CADDY_IMAGE='caddy:2\\.[0-9]+\\.[0-9]+'", google_compute_instance.vm.metadata["user-data"]))
    error_message = "Caddy default image must be pinned to a patch-level 2.x tag."
  }

  assert {
    condition     = !strcontains(google_compute_instance.vm.metadata["user-data"], "unless-stopped")
    error_message = "Docker must not auto-start containers before the data disk is mounted (no unless-stopped)."
  }

  assert {
    condition     = strcontains(google_compute_instance.vm.metadata["user-data"], "Restart=on-failure")
    error_message = "tkt-boot.service must retry a failed bootstrap."
  }

  assert {
    condition     = strcontains(google_compute_instance.vm.metadata["user-data"], "--mount \"type=bind")
    error_message = "Containers must use --mount type=bind (fails on a missing source) instead of -v."
  }

  assert {
    condition     = !strcontains(google_compute_instance.vm.metadata["user-data"], "mkfs.ext4 -q -F") && !can(regex("mkfs[.]ext4[^\n]* -F", google_compute_instance.vm.metadata["user-data"]))
    error_message = "mkfs.ext4 must never be forced (-F) over an existing signature."
  }
}

run "rejects_invalid_image_tag" {
  command = plan

  module {
    source = "./modules/tkt-vm"
  }

  variables { tkt_image = "ghcr.io/heohlee/tkt:bad tag" }
  expect_failures = [var.tkt_image]
}

# A stopped VM has no NAT IP: that must not block plan/apply, and
# external_ip becomes null instead of "".
run "empty_external_ip_is_null" {
  command = plan

  module {
    source = "./modules/tkt-vm"
  }

  override_resource {
    target          = google_compute_instance.vm
    override_during = plan
    values = {
      network_interface = { access_config = { nat_ip = "" } }
    }
  }

  assert {
    condition     = output.external_ip == null
    error_message = "An empty NAT IP must surface as a null external_ip."
  }
}
