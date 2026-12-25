module "default" {
  source = "./default"

  providers = {
    incus = incus
  }

  ansible_password   = var.ansible_password
  lxc_user_password  = var.lxc_user_password
  ssh_public_key     = var.ssh_public_key
  ssh_automation_key = var.ssh_automation_key

  virt_main_pool = module.storage_pools.virt_main

  trusted_net    = module.networks.trusted
  dmz_net        = module.networks.dmz
  management_net = module.networks.management
  monitoring_net = module.networks.monitoring
  data_net       = module.networks.data
}
