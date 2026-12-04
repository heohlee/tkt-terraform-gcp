# tkt-terraform-gcp

Terraform that deploys [tkt](https://github.com/heohlee/tkt), a small help desk
(`ghcr.io/heohlee/tkt`), to Google Cloud on a small Compute Engine `e2-micro`
VM, served over HTTPS by Caddy with a Let's Encrypt certificate.

- Single VM, Container-Optimized OS, two containers (tkt + Caddy).
- tkt data (SQLite database + SMTP key) on a separate persistent disk that
  survives VM replacement.
- Applied locally from your machine. CI only lints, scans and tests; it has no
  cloud credentials.

## Architecture

```mermaid
flowchart LR
    user([Internet]) -->|TCP 80 / 443| fwweb[Firewall<br/>tkt-vpc-allow-web]
    admin([You, gcloud]) -->|IAP TCP forwarding| iap[IAP<br/>35.235.240.0/20]
    iap -->|TCP 22| fwssh[Firewall<br/>tkt-vpc-allow-ssh-iap]

    subgraph gcp[GCP project]
        subgraph vpc[VPC tkt-vpc / subnet tkt-subnet]
            fwweb --> caddy
            fwssh --> vm
            subgraph vm[tkt-vm: e2-micro, Container-Optimized OS, Shielded VM, OS Login]
                caddy[Caddy :80 / :443<br/>Let's Encrypt<br/>tkt.&lt;dashed-ip&gt;.sslip.io] -->|docker network tkt-net| tkt[tkt :8080]
            end
        end
        disk[(Persistent disk tkt-data<br/>pd-standard)]
        sa[Service account tkt-vm-sa<br/>logWriter + metricWriter]
    end

    tkt -->|bind mount /data| disk
    caddy -->|certificates| disk
    vm -.runs as.-> sa
```

Names shown are the defaults (`name_prefix = "tkt"`).

How it works:

1. Terraform creates the VPC, two firewall rules, a dedicated service account,
   the data disk and the VM. It also enables the required APIs.
2. The VM boots Container-Optimized OS with a cloud-init `user-data` that
   installs a systemd unit, `tkt-boot.service`, which runs on every boot.
3. The unit formats the data disk only if it is proven blank, mounts it at
   `/mnt/disks/tkt`, reads the external IP from the metadata server, writes the
   Caddyfile, pulls both images and (re)creates the containers.
4. tkt listens on `:8080` on a private Docker network only. Caddy is the only
   container that publishes host ports (80/443) and reverse-proxies to tkt.
5. tkt's `/data` is bind-mounted from the data disk; Caddy's certificates are
   stored there too, so both survive VM replacement.

## Prerequisites

| Requirement | Notes |
| --- | --- |
| Terraform `>= 1.15` | From `versions.tf`. CI uses 1.15.9. Provider `hashicorp/google ~> 7.0`. |
| Google Cloud CLI (`gcloud`) | For Application Default Credentials and IAP SSH. |
| A GCP project with billing enabled | |
| Permissions on the project | Enough to enable APIs, create service accounts and grant project IAM roles (for example Owner). |

APIs: Terraform enables `compute`, `iam`, `iap`, `cloudresourcemanager`,
`logging` and `monitoring` itself (`main.tf`, `google_project_service.apis`).
Enabling them goes through the Service Usage API, which is normally on by
default in new projects. Destroying the stack does not disable the APIs
(`disable_on_destroy = false`).

## Deploy

1. Authenticate Terraform with your Google account:

   ```sh
   gcloud auth application-default login
   ```

2. Create your variables file and set at least `project_id`:

   ```sh
   cp terraform.tfvars.example terraform.tfvars
   ```

   `terraform.tfvars` is gitignored.

3. Initialize, review and apply:

   ```sh
   terraform init
   terraform plan
   terraform apply
   ```

   On the first plan, Terraform may warn that the `external_ip` check result is
   "known after apply". That is expected.

4. Wait for the bootstrap and the certificate. After `apply` returns, the VM
   still has to pull both images and Caddy has to obtain the Let's Encrypt
   certificate. On an `e2-micro` this takes several minutes.

5. Open the app:

   ```sh
   terraform output -raw app_url
   curl -fsS "$(terraform output -raw app_url)/healthz"   # prints: ok
   ```

Using your own domain: set `hostname` (for example `tkt.example.com`) and point
an `A` record at the `external_ip` output. Caddy can only get the certificate
once that record resolves to the VM.

## Inputs

Root variables (`variables.tf`). Only `project_id` is required.

| Name | Default | Description |
| --- | --- | --- |
| `project_id` | (required) | GCP project ID. |
| `name_prefix` | `tkt` | Prefix of every resource name (`<prefix>-vm`, `<prefix>-vpc`, `<prefix>-data`, ...). 1-24 chars. Changing it on a live deployment would replace the resources; the data disk's `prevent_destroy` makes that plan fail. |
| `region` | `us-central1` | One of `us-central1`, `us-east1`, `us-west1`. |
| `zone` | `us-central1-a` | Zone for the VM and data disk; must be inside `region`. |
| `tkt_image_tag` | `v0.3.0` | Tag of `ghcr.io/heohlee/tkt`. Must be a valid OCI tag. |
| `hostname` | `""` | Custom hostname for Caddy. Empty means `tkt.<dashed-ip>.sslip.io`. |
| `data_disk_size_gb` | `10` | Data disk size, 1 to 20 GB (boot disk is a fixed 10 GB). |
| `enable_snapshots` | `false` | Daily snapshot schedule for the data disk, 7-day retention. Adds billed snapshot storage. |

Fixed on purpose (`locals.tf`, module defaults): machine type `e2-micro`,
Caddy image `caddy:2.11.9`, boot image family `cos-stable`. Every resource
that supports labels gets `app = "tkt"` and `managed-by = "terraform"`
(`default_labels` in `providers.tf`).

## Outputs

From `outputs.tf`.

| Name | Description |
| --- | --- |
| `external_ip` | Public (ephemeral) IP of the VM. `null` while the VM has no external IP, for example when stopped. |
| `app_url` | HTTPS URL served by Caddy: `https://tkt.<dashed-ip>.sslip.io`, or `https://<hostname>` if `hostname` is set. Changes if the ephemeral IP changes. `null` while the VM has no external IP. |
| `iap_ssh_command` | `gcloud compute ssh tkt-vm --zone=<zone> --tunnel-through-iap` |

## Operate

SSH goes through Identity-Aware Proxy; port 22 only accepts the IAP range
`35.235.240.0/20`, and OS Login uses your Google identity. Users other than
project owners typically need `roles/iap.tunnelResourceAccessor` and
`roles/compute.osAdminLogin` (admin, because Docker on COS needs `sudo`).

```sh
$(terraform output -raw iap_ssh_command)
```

On the VM:

```sh
sudo systemctl status tkt-boot.service    # bootstrap result
sudo journalctl -u tkt-boot.service       # bootstrap log (lines start with tkt-bootstrap:)
sudo docker ps                            # tkt and caddy containers
sudo docker logs caddy                    # certificate issuance
sudo docker logs tkt
```

Container logs are also shipped to Cloud Logging (`google-logging-enabled`).

## Upgrade tkt

1. Change `tkt_image_tag` in `terraform.tfvars`.
2. Run `terraform apply`.

Changing the tag changes the rendered `user-data`, which replaces the VM
(`terraform_data.user_data` + `replace_triggered_by`), because COS does not
re-run the bootstrap when metadata changes in place. The data disk is not
replaced: the new VM attaches it and tkt starts with the existing data.

The replacement VM usually gets a new ephemeral IP, so the sslip.io hostname
(and `app_url`) changes and Caddy requests a new certificate. Use `hostname`
with your own domain if you need a stable URL (and update its DNS record).

## Destroy

The data disk has `lifecycle { prevent_destroy = true }`
(`modules/tkt-vm/main.tf`). Any plan that would delete it fails, which
includes plain `terraform destroy` and shrinking `data_disk_size_gb` (disks
cannot shrink in place, so the provider plans a replacement).

To destroy deliberately, pick one of the two options documented in
`modules/tkt-vm/main.tf`.

Option A, delete everything including the data:

1. In `modules/tkt-vm/main.tf`, set `prevent_destroy = false` on
   `google_compute_disk.data`.
2. Run `terraform destroy`.

Option B, remove the disk from Terraform state, destroy, then delete the disk
yourself:

```sh
terraform state rm module.tkt_vm.google_compute_disk.data
terraform destroy
gcloud compute disks delete tkt-data --zone=us-central1-a   # use your zone
```

Skip the last command to keep the disk (and its data) outside Terraform.

If `enable_snapshots` was on, snapshots already taken by the schedule are not
Terraform resources. Check for and delete them separately
(`gcloud compute snapshots list`).

## Costs

The deployment bills for the `e2-micro` VM, its two `pd-standard` disks (10 GB
boot, data disk up to 20 GB), the external IPv4 while the VM is running (the
ephemeral IP is released while it is stopped), outbound traffic, and snapshot
storage if `enable_snapshots = true`. See
[Compute Engine pricing](https://cloud.google.com/compute/all-pricing) and
[network pricing](https://cloud.google.com/vpc/network-pricing).

## Optional: remote state in GCS

State is local by default (`*.tfstate` is gitignored). To keep it in a GCS
bucket instead:

1. Create a bucket with versioning (bucket names are global):

   ```sh
   gcloud storage buckets create gs://YOUR_BUCKET --location=us-central1 --uniform-bucket-level-access
   gcloud storage buckets update gs://YOUR_BUCKET --versioning
   ```

2. Add a `backend.tf`:

   ```hcl
   terraform {
     backend "gcs" {
       bucket = "YOUR_BUCKET"
       prefix = "tkt-terraform-gcp"
     }
   }
   ```

3. Migrate the existing state:

   ```sh
   terraform init -migrate-state
   ```

CI runs `terraform init -backend=false`, so it is unaffected.

## CI

`.github/workflows/ci.yml` runs on pushes to `main` and on pull requests. It
has no cloud credentials and never runs `plan` or `apply`.

| Step | What it checks |
| --- | --- |
| SHA pin guard | Every `uses:` in the workflows is pinned to a full 40-character commit SHA. |
| `terraform fmt -check -recursive` | Formatting. |
| `terraform init -backend=false -lockfile=readonly` + `terraform validate` | Configuration validity against the committed `.terraform.lock.hcl`. |
| `terraform test` | `tests/*.tftest.hcl` with `mock_provider "google"`. |
| `shellcheck` + `bash tests/bootstrap_guard.sh` | Stub-based test of the bootstrap's disk format guard and image pull fallback. |
| `tflint --recursive` | Linting with the `terraform` (recommended preset) and `google` rulesets (`.tflint.hcl`). |
| Trivy config scan | IaC misconfigurations, fails on HIGH/CRITICAL. |

The workflow runs with `permissions: contents: read` and checks out with
`persist-credentials: false`.

## Testing locally

No GCP credentials needed:

```sh
terraform init -backend=false
terraform test
bash tests/bootstrap_guard.sh
```

| Test | Covers |
| --- | --- |
| `tests/root.tftest.hcl` | Root input validation, `app_url` rendering and `name_prefix`-derived resource names. |
| `tests/tkt_vm.tftest.hcl` | Rendered `user-data`, image reference validation, `null` external IP on a stopped VM. |
| `tests/image_tag_boundaries.tftest.hcl` | `tkt_image_tag` OCI tag boundaries. |
| `tests/bootstrap_guard.sh` | Format guard (never formats a non-blank disk) and pull fallback to cached images. |

## Repository layout

```text
.
├── main.tf, locals.tf, variables.tf, outputs.tf, providers.tf, versions.tf
├── terraform.tfvars.example
├── modules/
│   ├── network/          VPC, subnet, firewall (80/443 public, 22 from IAP only); README.md
│   └── tkt-vm/           service account, data disk, snapshots, VM; README.md
│       └── templates/    cloud-config.yaml.tftpl, run.sh.tftpl (bootstrap)
├── tests/                terraform test files + bootstrap_guard.sh
└── .github/workflows/ci.yml
```

## License

[MIT](LICENSE)
