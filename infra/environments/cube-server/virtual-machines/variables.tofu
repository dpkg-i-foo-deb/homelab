# Secrets required for my own virtual machines

variable "ssh_public_key" {
  type        = string
  description = "The SSH public key to inject into containers."
}

variable "lxc_user_password" {
  type        = string
  description = "The default password for the lxc user."
  sensitive   = true
}

variable "ansible_password" {
  type        = string
  description = "The default password for the ansible user."
  sensitive   = true
}

variable "management_net" {
  type = object({
    name   = string
    type   = string
    config = map(string)
  })
  description = "The name of the management network"
}

variable "trusted_net" {
  type = object({
    name   = string
    type   = string
    config = map(string)
  })
  description = "The name of the trusted network"
}

variable "untrusted_net" {
  type = object({
    name   = string
    type   = string
    config = map(string)
  })
  description = "Untrusted network object"
}

variable "reverse_proxy_net" {
  type = object({
    name   = string
    type   = string
    config = map(string)
  })
  description = "Reverse Proxy network object"
}

# Storage pools available for system containers

variable "virt_main_pool" {
  type        = string
  description = "The name of the main storage pool"
}
