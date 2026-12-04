locals {
  # cloud-init user-data: a runtime bootstrap script plus a systemd unit that
  # runs it on every boot, all rendering through templatefile.
  bootstrap_script = templatefile("${path.module}/templates/run.sh.tftpl", {
    data_disk_name = var.data_disk_name
    hostname       = var.hostname
    tkt_image      = var.tkt_image
    caddy_image    = var.caddy_image
  })

  user_data = templatefile("${path.module}/templates/cloud-config.yaml.tftpl", {
    run_script = local.bootstrap_script
  })
}
