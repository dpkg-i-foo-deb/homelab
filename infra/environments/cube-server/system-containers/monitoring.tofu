resource "incus_storage_volume" "co_axm1_mon_data" {
  name    = "co-axm1-mon-data"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    "size" = "20GiB"
  }
}

resource "incus_storage_volume" "co_axm1_mon_metrics" {
  name    = "co-axm1-mon-metrics"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    "size" = "40GiB"
  }
}

resource "incus_storage_volume" "co_axm1_mon_logs" {
  name    = "co-axm1-mon-logs"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    "size" = "100GiB"
  }
}


resource "incus_instance" "co_axm1_mon" {
  name  = "co-axm1-mon"
  image = "images:debian/trixie/cloud"

  config = {
    "boot.autostart"              = true
    "limits.cpu"                  = 4
    "limits.cpu.allowance"        = "75%"
    "limits.memory"               = "8GiB"
    "cloud-init.user-data" = templatefile(
      "${path.root}/cloud-init/generic.yml.tftpl",
      {
        ssh_public_key           = var.ssh_public_key
        ssh_automation_key       = var.ssh_automation_key
        lxc_username             = "bmc"
        lxc_username_description = "co-axm1-mon Monitoring Linux System Container"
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
      network                   = var.monitoring_net.name
      "ipv4.address"            = "10.0.7.10"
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
    }
  }

  device {
    name = "data"
    type = "disk"
    properties = {
      path   = "/home"
      source = incus_storage_volume.co_axm1_mon_data.name
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "metrics"
    type = "disk"
    properties = {
      path   = "/metrics"
      source = incus_storage_volume.co_axm1_mon_metrics.name
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "logs"
    type = "disk"
    properties = {
      path   = "/logs"
      source = incus_storage_volume.co_axm1_mon_logs.name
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



