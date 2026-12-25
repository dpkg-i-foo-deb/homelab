resource "incus_storage_volume" "streaming_data" {
  name    = "streaming_data"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    "size" = "40GiB"
  }
}

resource "incus_storage_volume" "streaming_cache" {
  name    = "streaming-cache"
  pool    = var.virt_main_pool
  project = "default"
  config = {
    "size" = "5GiB"
  }
}

resource "incus_instance" "streaming" {
  name  = "streaming"
  image = "images:debian/trixie/cloud"
  config = {
    "boot.autostart"              = true
    "limits.cpu"                  = 4
    "limits.cpu.allowance"        = "75%"
    "limits.memory"               = "12GiB"
    "cloud-init.user-data" = templatefile(
      "${path.root}/cloud-init/generic.yml.tftpl",
      {
        ssh_public_key           = var.ssh_public_key,
        ssh_automation_key       = var.ssh_automation_key
        lxc_username             = "bmc"
        lxc_username_description = "Streaming Linux System Container"
        lxc_user_password        = var.lxc_user_password,
        ansible_password         = var.ansible_password
      }
    )
    "security.nesting" = true
  }

  device {
    name = "eth0"
    type = "nic"
    properties = {
      network                   = var.trusted_net.name
      "ipv4.address"            = "10.0.0.13"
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
      source = incus_storage_volume.streaming_data.name
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "music"
    type = "disk"
    properties = {
      path   = "/music"
      source = var.music_vol
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "photos"
    type = "disk"
    properties = {
      path   = "/photos"
      source = var.photos_vol
      pool   = var.virt_main_pool
    }
  }

  device {
    name = "cache"
    type = "disk"
    properties = {
      path   = "/cache"
      source = incus_storage_volume.streaming_cache.name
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
