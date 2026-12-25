resource "incus_storage_volume" "co_axm1_db_01_home" {
  name    = "co-axm1-db-01-home"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    size = "4GiB"
  }
}

resource "incus_storage_volume" "co_axm1_db_01_pg" {
  name    = "co-axm1-db-01-pg"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    size = "20GiB"
  }
}

resource "incus_storage_volume" "co_axm1_db_01_garage" {
  name    = "co-axm1-db-01-garage"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    size = "60GiB"
  }
}

resource "incus_instance" "co_axm1_db_01" {
  name  = "co-axm1-db-01"
  image = "images:debian/trixie/cloud"

  config = {
    "boot.autostart"       = true
    "limits.cpu"           = 2
    "limits.cpu.allowance" = "60%"
    "limits.memory"        = "4GiB"
    "cloud-init.user-data" = templatefile(
      "${path.root}/cloud-init/generic.yml.tftpl",
      {
        ssh_public_key           = var.ssh_public_key
        ssh_automation_key       = var.ssh_automation_key
        lxc_username             = "bmc"
        lxc_username_description = "co-axm1-db-01 Datastore Linux System Container"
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
      network                   = var.data_net.name
      "ipv4.address"            = "10.0.3.10"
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
      size = "4GiB"
    }
  }

  device {
    name = "home"
    type = "disk"
    properties = {
      path   = "/home"
      source = incus_storage_volume.co_axm1_db_01_home.name
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "pg"
    type = "disk"
    properties = {
      path   = "/var/postgres"
      source = incus_storage_volume.co_axm1_db_01_pg.name
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "garage"
    type = "disk"
    properties = {
      path   = "/var/garage"
      source = incus_storage_volume.co_axm1_db_01_garage.name
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "tmp"
    type = "disk"
    properties = {
      path   = "/tmp"
      source = "tmpfs:"
      size   = "256MiB"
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
