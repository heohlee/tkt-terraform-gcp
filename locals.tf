# Resource names, all derived from var.name_prefix. The default "tkt" yields
# the original names (tkt-vm, tkt-vpc, tkt-subnet, tkt-data), so existing
# deployments plan no replacement.
locals {
  instance_name  = "${var.name_prefix}-vm"
  network_name   = "${var.name_prefix}-vpc"
  subnet_name    = "${var.name_prefix}-subnet"
  data_disk_name = "${var.name_prefix}-data"

  # e2-micro is the smallest shared-core machine type and is enough for tkt,
  # so it is fixed here rather than exposed as a variable.
  machine_type = "e2-micro"

  # Tag shared by the VM and both firewall rules (web access + IAP SSH).
  vm_tags = [local.instance_name]

  tkt_image = "ghcr.io/heohlee/tkt:${var.tkt_image_tag}"
}
