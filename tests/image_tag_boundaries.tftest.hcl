# OCI tag boundaries for var.tkt_image_tag (rendered into a single-quoted
# shell assignment in run.sh), against a mocked google provider (plan-only).
# expect_failures cannot name module.tkt_vm.var.tkt_image; that's fine because
# a root value that fails validation never reaches the module's validation
# (only the root diagnostic is reported), so each rejection is deterministic.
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

run "accepts_128_char_tag" {
  command = plan
  variables { tkt_image_tag = join("", [for i in range(128) : "a"]) }
}

run "rejects_129_char_tag" {
  command = plan
  variables { tkt_image_tag = join("", [for i in range(129) : "a"]) }
  expect_failures = [var.tkt_image_tag]
}

run "accepts_underscore_dot_dash_tag" {
  command = plan
  variables { tkt_image_tag = "_v1.2.3-rc_1" }
}

run "rejects_empty_tag" {
  command = plan
  variables { tkt_image_tag = "" }
  expect_failures = [var.tkt_image_tag]
}

run "rejects_leading_dot" {
  command = plan
  variables { tkt_image_tag = ".v1" }
  expect_failures = [var.tkt_image_tag]
}

run "rejects_newline" {
  command = plan
  variables { tkt_image_tag = "v1\nreboot" }
  expect_failures = [var.tkt_image_tag]
}

run "rejects_digest" {
  command = plan
  variables { tkt_image_tag = "@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef" }
  expect_failures = [var.tkt_image_tag]
}

run "rejects_shell_quote_injection" {
  command = plan
  variables { tkt_image_tag = "v1';reboot;'" }
  expect_failures = [var.tkt_image_tag]
}
