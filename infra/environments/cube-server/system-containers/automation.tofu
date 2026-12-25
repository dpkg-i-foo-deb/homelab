resource "incus_instance" "automation" {
  name  = "automation"
  image = "images:debian/trixie/cloud"

  config = {
    "boot.autostart"       = true
    "limits.cpu"           = 4
    "limits.cpu.allowance" = "80%"
    "limits.memory"        = "8GiB"
    "security.nesting"     = true
    "cloud-init.user-data" = templatefile(
      "${path.root}/cloud-init/generic.yml.tftpl",
      {
        ssh_public_key           = var.ssh_public_key
        ssh_automation_key       = var.ssh_automation_key
        lxc_username             = "bmc"
        lxc_username_description = "Host to run automation tools"
        lxc_user_password        = var.lxc_user_password
        ansible_password         = var.ansible_password
      }
    )
  }

  device {
    name = "eth0"
    type = "nic"
    properties = {
      network                   = var.management_net.name
      "ipv4.address"            = "10.0.1.11"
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
      size = "50GiB"
    }
  }

  device {
    name = "tmp"
    type = "disk"
    properties = {
      path   = "/tmp"
      source = "tmpfs:"
      size   = "512MiB"
    }
  }

  device {
    name = "vartmp"
    type = "disk"
    properties = {
      path   = "/var/tmp"
      source = "tmpfs:"
      size   = "128MiB"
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



