# Root module: input validation and app_url rendering, against a mocked
# google provider (no GCP credentials; plan-only so nothing is destroyed).
mock_provider "google" {
  # A running VM's NAT IP, known at plan time so check "external_ip" can
  # evaluate (runs may still override it).
  override_during = plan
  mock_resource "google_compute_instance" {
    defaults = {
      network_interface = { access_config = { nat_ip = "203.0.113.10" } }
    }
  }
}

variables {
  project_id = "tkt-test-project"
}

run "app_url_uses_dashed_sslip_io" {
  command = plan

  override_resource {
    target          = module.tkt_vm.google_compute_instance.vm
    override_during = plan
    values = {
      network_interface = { access_config = { nat_ip = "203.0.113.10" } }
    }
  }

  assert {
    condition     = output.app_url == "https://tkt.203-0-113-10.sslip.io"
    error_message = "app_url must be https://tkt.<dashed-ip>.sslip.io when hostname is empty."
  }
}

run "app_url_is_null_without_external_ip" {
  command = plan

  override_resource {
    target          = module.tkt_vm.google_compute_instance.vm
    override_during = plan
    values = {
      network_interface = { access_config = { nat_ip = "" } }
    }
  }

  # The check only warns in a real plan; terraform test reports it as failed.
  expect_failures = [check.external_ip]

  assert {
    condition     = output.app_url == null
    error_message = "app_url must be null, never https://tkt..sslip.io, when the VM has no external IP."
  }
}

run "rejects_invalid_project_id" {
  command = plan
  variables { project_id = "Bad_Project" }
  expect_failures = [var.project_id]
}

run "rejects_unsupported_region" {
  command = plan
  variables { region = "europe-west1" }
  expect_failures = [var.region]
}

run "rejects_zone_outside_region" {
  command = plan
  variables { zone = "us-east1-b" }
  expect_failures = [var.zone]
}

run "rejects_invalid_hostname" {
  command = plan
  variables { hostname = "Bad_Host!" }
  expect_failures = [var.hostname]
}

run "rejects_disk_over_max_size" {
  command = plan
  variables { data_disk_size_gb = 21 }
  expect_failures = [var.data_disk_size_gb]
}

run "rejects_tag_with_space" {
  command = plan
  variables { tkt_image_tag = "v0.3.0 bad" }
  expect_failures = [var.tkt_image_tag]
}

run "rejects_tag_with_leading_dash" {
  command = plan
  variables { tkt_image_tag = "-v0.3.0" }
  expect_failures = [var.tkt_image_tag]
}

run "rejects_tag_longer_than_128" {
  command = plan
  variables { tkt_image_tag = join("", [for i in range(129) : "a"]) }
  expect_failures = [var.tkt_image_tag]
}

# Names are read back from module outputs that expose the resources' own name
# attributes, so the test proves the prefix reaches the resources themselves.
run "default_name_prefix_keeps_existing_names" {
  command = plan

  assert {
    condition = alltrue([
      module.tkt_vm.instance_name == "tkt-vm",
      module.network.network_name == "tkt-vpc",
      module.network.subnet_name == "tkt-subnet",
      module.tkt_vm.data_disk_name == "tkt-data",
      module.network.firewall_names == ["tkt-vpc-allow-web", "tkt-vpc-allow-ssh-iap"],
      module.tkt_vm.service_account_id == "tkt-vm-sa",
      local.vm_tags == ["tkt-vm"],
    ])
    error_message = "The default name_prefix must keep every existing resource name (no replacement)."
  }
}

run "custom_name_prefix_derives_all_names" {
  command = plan
  variables { name_prefix = "demo" }

  assert {
    condition = alltrue([
      module.tkt_vm.instance_name == "demo-vm",
      module.network.network_name == "demo-vpc",
      module.network.subnet_name == "demo-subnet",
      module.tkt_vm.data_disk_name == "demo-data",
      module.network.firewall_names == ["demo-vpc-allow-web", "demo-vpc-allow-ssh-iap"],
      module.tkt_vm.service_account_id == "demo-vm-sa",
      local.vm_tags == ["demo-vm"],
    ])
    error_message = "name_prefix must derive every resource name."
  }
}

run "accepts_24_char_name_prefix" {
  command = plan
  # Longest allowed prefix: the service account ID "<prefix>-vm-sa" is 30 chars.
  variables { name_prefix = "abcdefghijklmnopqrstuvwx" }

  assert {
    condition = alltrue([
      module.tkt_vm.instance_name == "abcdefghijklmnopqrstuvwx-vm",
      module.tkt_vm.service_account_id == "abcdefghijklmnopqrstuvwx-vm-sa",
      length(module.tkt_vm.service_account_id) == 30,
    ])
    error_message = "A 24-char name_prefix must be accepted and yield a 30-char service account ID."
  }
}

run "accepts_1_char_name_prefix" {
  command = plan
  variables { name_prefix = "a" }

  assert {
    condition = alltrue([
      module.tkt_vm.instance_name == "a-vm",
      module.network.network_name == "a-vpc",
      module.tkt_vm.data_disk_name == "a-data",
      module.tkt_vm.service_account_id == "a-vm-sa",
    ])
    error_message = "A 1-char name_prefix must be accepted."
  }
}

run "rejects_name_prefix_too_long_for_service_account" {
  command = plan
  # 25 chars: the service account ID "<prefix>-vm-sa" would exceed 30.
  variables { name_prefix = "abcdefghijklmnopqrstuvwxy" }
  expect_failures = [var.name_prefix]
}

run "rejects_invalid_name_prefix" {
  command = plan
  variables { name_prefix = "Tkt_" }
  expect_failures = [var.name_prefix]
}

run "rejects_name_prefix_with_trailing_hyphen" {
  command = plan
  variables { name_prefix = "tkt-" }
  expect_failures = [var.name_prefix]
}

run "rejects_name_prefix_with_leading_digit" {
  command = plan
  variables { name_prefix = "1tkt" }
  expect_failures = [var.name_prefix]
}
