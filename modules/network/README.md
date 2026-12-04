# network module

Custom-mode VPC with a single subnet and two ingress firewall rules for the
tagged VM: TCP 80/443 from the internet, and TCP 22 only from the IAP range
`35.235.240.0/20`. Firewall rules are named `<network_name>-allow-web` and
`<network_name>-allow-ssh-iap`.

Resources set no labels of their own; they inherit the caller's provider
`default_labels` (the root module sets `app` and `managed-by`).

## Usage

```hcl
module "network" {
  source = "./modules/network"

  network_name = "tkt-vpc"
  subnet_name  = "tkt-subnet"
  region       = "us-central1"
  vm_tags      = ["tkt-vm"]
}
```

## Inputs

| Name | Type | Default | Description |
| --- | --- | --- | --- |
| `network_name` | `string` | (required) | Name of the VPC network; also the prefix of both firewall rule names. |
| `subnet_name` | `string` | (required) | Name of the single private subnet. |
| `region` | `string` | (required) | Region where the subnet is created. |
| `subnet_cidr` | `string` | `10.10.0.0/24` | Private CIDR of the subnet. |
| `vm_tags` | `list(string)` | (required) | Instance tags both firewall rules target. |

## Outputs

| Name | Description |
| --- | --- |
| `network_self_link` | Self link of the VPC network. |
| `subnet_self_link` | Self link of the subnet. |
| `network_name` | Name of the VPC network. |
| `subnet_name` | Name of the subnet. |
| `firewall_names` | Names of the firewall rules: `[web, ssh-iap]`. |
