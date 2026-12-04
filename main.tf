# enable APIs the project needs (disabling them on destroy would take
# other tools with them, so never run with disable_on_destroy = true).
resource "google_project_service" "apis" {
  for_each = toset([
    "cloudresourcemanager.googleapis.com", # project IAM bindings
    "compute.googleapis.com",
    "iam.googleapis.com", # VM service account
    "iap.googleapis.com", # SSH through IAP TCP forwarding
    "logging.googleapis.com",
    "monitoring.googleapis.com",
  ])

  service            = each.value
  disable_on_destroy = false
}

module "network" {
  source = "./modules/network"

  network_name = local.network_name
  subnet_name  = local.subnet_name
  region       = var.region
  vm_tags      = local.vm_tags

  depends_on = [google_project_service.apis]
}

module "tkt_vm" {
  source = "./modules/tkt-vm"

  project_id        = var.project_id
  name              = local.instance_name
  region            = var.region
  zone              = var.zone
  subnet_self_link  = module.network.subnet_self_link
  machine_type      = local.machine_type
  vm_tags           = local.vm_tags
  tkt_image         = local.tkt_image
  data_disk_name    = local.data_disk_name
  data_disk_size_gb = var.data_disk_size_gb
  enable_snapshots  = var.enable_snapshots
  hostname          = var.hostname

  depends_on = [google_project_service.apis]
}
