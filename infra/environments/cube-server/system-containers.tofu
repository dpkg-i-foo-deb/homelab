module "system-containers" {
  source = "./system-containers"

  lxc_user_password  = var.lxc_user_password
  ssh_public_key     = var.ssh_public_key
  ssh_automation_key = var.ssh_automation_key
  ansible_password   = var.ansible_password

  dns_net           = module.networks.dns
  dmz_net           = module.networks.dmz
  trusted_net       = module.networks.trusted
  untrusted_net     = module.networks.untrusted
  management_net    = module.networks.management
  torrent_net       = module.networks.torrent
  monitoring_net    = module.networks.monitoring
  data_net          = module.networks.data

  virt_main_pool = module.storage-pools.virt_main

  music_vol     = module.storage-volumes.music
  downloads_vol = module.storage-volumes.downloads
  photos_vol    = module.storage-volumes.photos

  providers = {
    incus = incus
  }
}
