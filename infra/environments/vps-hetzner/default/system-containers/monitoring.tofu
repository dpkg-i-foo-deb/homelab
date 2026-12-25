resource "incus_storage_volume" "de_fsn1_mon_data" {
  name    = "de-fsn1-mon-data"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    size = "2GiB"
  }
}

resource "incus_instance" "de_fsn1_mon" {
  name  = "de-fsn1-mon"
  image = "images:debian/trixie/cloud"
  config = {
    "boot.autostart"       = true
    "limits.cpu"           = 1
    "limits.cpu.allowance" = "50%"
    "limits.memory"        = "768MiB"
    "cloud-init.user-data" = templatefile(
      "${path.root}/cloud-init/generic.yml.tftpl",
      {
        ssh_public_key           = var.ssh_public_key
        ssh_automation_key       = var.ssh_automation_key
        lxc_username             = "bmc"
        lxc_username_description = "de-fsn1-mon Monitoring Linux System Container"
        lxc_user_password        = var.lxc_user_password
        ansible_password         = var.ansible_password
      }
    )
    "security.nesting" = true
  }

  device {
    name = "eth0"
    type = "nic"
    properties = {
      network                   = var.management_net.name
      "ipv4.address"            = "10.0.251.11"
      "security.ipv4_filtering" = true
      "security.ipv6_filtering" = true
      "security.mac_filtering"  = true
    }
  }

  device {
    name = "root"
    type = "disk"
    properties = {
      path = "/"
      pool = var.virt_main_pool
      size = "2GiB"
    }
  }

  device {
    name = "data"
    type = "disk"
    properties = {
      path   = "/home"
      source = incus_storage_volume.de_fsn1_mon_data.name
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "tmp"
    type = "disk"
    properties = {
      path   = "/tmp"
      source = "tmpfs:"
      size   = "64MiB"
    }
  }

  device {
    name = "vartmp"
    type = "disk"
    properties = {
      path   = "/var/tmp"
      source = "tmpfs:"
      size   = "32MiB"
    }
  }

  device {
    name = "journal"
    type = "disk"
    properties = {
      path   = "/var/log/journal"
      source = "tmpfs:"
      size   = "128MiB"
    }
  }
}
