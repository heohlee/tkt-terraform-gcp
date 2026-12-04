variable "network_name" {
  description = "Name of the VPC network."
  type        = string
}

variable "subnet_name" {
  description = "Name of the single private subnet."
  type        = string
}

variable "region" {
  description = "Region where the subnet is created."
  type        = string
}

variable "subnet_cidr" {
  description = "Private CIDR of the subnet; never routed to the internet (the VM reaches the internet through its own external IP)."
  type        = string
  default     = "10.10.0.0/24"
}

variable "vm_tags" {
  description = "Instance tags both firewall rules attach to."
  type        = list(string)
}
