# tkt-vm module

Runs tkt behind Caddy on one Container-Optimized OS VM:

- dedicated service account `<name>-sa` with only `roles/logging.logWriter`
  and `roles/monitoring.metricWriter`;
- separate `pd-standard` data disk with `prevent_destroy`, and an optional
  daily snapshot schedule `<data_disk_name>-daily` (7-day retention);
- Shielded VM with OS Login and an ephemeral external IP;
- cloud-init `user-data` that installs `tkt-boot.service`, which on every boot
  mounts the data disk (formatting it only if proven blank), writes the
  Caddyfile and (re)creates both containers.

A change to the rendered `user-data` (for example a new image tag) replaces
the VM; the data disk is kept.

Resources set no labels of their own; they inherit the caller's provider
`default_labels` (the root module sets `app` and `managed-by`).

## Usage

```hcl
module "tkt_vm" {
  source = "./modules/tkt-vm"

  project_id        = "my-project"
  name              = "tkt-vm"
  region            = "us-central1"
  zone              = "us-central1-a"
  subnet_self_link  = module.network.subnet_self_link
  machine_type      = "e2-micro"
  vm_tags           = ["tkt-vm"]
  tkt_image         = "ghcr.io/heohlee/tkt:v0.3.0"
  data_disk_name    = "tkt-data"
  data_disk_size_gb = 10
  enable_snapshots  = false
  hostname          = ""
}
```

## Inputs

| Name | Type | Default | Description |
| --- | --- | --- | --- |
| `project_id` | `string` | (required) | GCP project the VM and IAM bindings live in. |
| `name` | `string` | (required) | Name of the VM, max 27 chars: the service account ID `<name>-sa` must be 6-30 chars. |
| `region` | `string` | (required) | Region of the snapshot resource policy (the region that contains `zone`). |
| `zone` | `string` | (required) | Zone for the VM, its data disk and the snapshot attachment. |
| `subnet_self_link` | `string` | (required) | Subnet the VM's primary interface uses. |
| `machine_type` | `string` | (required) | Machine type, for example `e2-micro`. |
| `vm_tags` | `list(string)` | (required) | Instance tags the firewall rules target. |
| `tkt_image` | `string` | (required) | Full tkt image reference `<repository>:<tag>`; the tag must be a valid OCI tag. |
| `caddy_image` | `string` | `caddy:2.11.9` | Caddy image that terminates HTTPS and reverse-proxies to tkt:8080. |
| `data_disk_name` | `string` | (required) | Name of the data disk; seen on the VM as `/dev/disk/by-id/google-<name>`. |
| `data_disk_size_gb` | `number` | (required) | Size (GB) of the data disk. |
| `enable_snapshots` | `bool` | (required) | Attach a daily snapshot schedule to the data disk (billed snapshot storage). |
| `hostname` | `string` | (required) | Caddy hostname; empty derives `tkt.<dashed-ip>.sslip.io` from the external IP on every boot. |

## Outputs

| Name | Description |
| --- | --- |
| `external_ip` | Ephemeral external IP of the VM; `null` while it has none (for example when stopped). |
| `instance_name` | Name of the compute instance. |
| `data_disk_name` | Name of the data disk. |
| `service_account_id` | Account ID of the VM's service account (`<name>-sa`), the part of its email before `@`. |
