resource "incus_storage_volume" "de_fsn1_db_01_home" {
  name    = "de-fsn1-db-01-home"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    size = "4GiB"
  }
}

resource "incus_storage_volume" "de_fsn1_db_01_pg" {
  name    = "de-fsn1-db-01-pg"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    size = "10GiB"
  }
}

resource "incus_storage_volume" "de_fsn1_db_01_garage" {
  name    = "de-fsn1-db-01-garage"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    size = "30GiB"
  }
}

resource "incus_instance" "de_fsn1_db_01" {
  name  = "de-fsn1-db-01"
  image = "images:debian/trixie/cloud"

  config = {
    "boot.autostart"       = true
    "limits.cpu"           = 1
    "limits.cpu.allowance" = "50%"
    "limits.memory"        = "1GiB"
    "cloud-init.user-data" = templatefile(
      "${path.root}/cloud-init/generic.yml.tftpl",
      {
        ssh_public_key           = var.ssh_public_key
        ssh_automation_key       = var.ssh_automation_key
        lxc_username             = "bmc"
        lxc_username_description = "de-fsn1-db-01 Datastore Linux System Container"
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
      "ipv4.address"            = "10.0.250.10"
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
      size = "3GiB"
    }
  }

  device {
    name = "home"
    type = "disk"
    properties = {
      path   = "/home"
      source = incus_storage_volume.de_fsn1_db_01_home.name
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "pg"
    type = "disk"
    properties = {
      path   = "/var/postgres"
      source = incus_storage_volume.de_fsn1_db_01_pg.name
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "garage"
    type = "disk"
    properties = {
      path   = "/var/garage"
      source = incus_storage_volume.de_fsn1_db_01_garage.name
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "tmp"
    type = "disk"
    properties = {
      path   = "/tmp"
      source = "tmpfs:"
      size   = "128MiB"
    }
  }

  device {
    name = "vartmp"
    type = "disk"
    properties = {
      path   = "/var/tmp"
      source = "tmpfs:"
      size   = "512MiB"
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
