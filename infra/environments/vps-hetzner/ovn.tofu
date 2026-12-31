resource "incus_network_integration" "ovn_ic" {
  name        = "ovn-ic"
  type        = "ovn"
  description = "Multi-region OVN-IC fabric over wg-ovn"

  config = {
    "ovn.northbound_connection" = "tcp:10.250.0.1:6645"
    "ovn.southbound_connection" = "tcp:10.250.0.1:6646"
  }
}

resource "incus_network" "ovn_smoke" {
  name        = "ovn-smoke"
  type        = "ovn"
  description = "Isolated parallel smoke-test OVN network for co-axm1 <-> de-fsn1 peering"

  config = {
    "network"      = module.networks.ovn_uplink.name
    "ipv4.address" = "10.242.2.1/24"
    "ipv4.nat"     = true
    "ipv6.address" = "none"
    "bridge.mtu"   = "1360"
  }
}

resource "incus_network_peer" "ovn_smoke_remote" {
  name               = "ovn-ic-peer"
  network            = incus_network.ovn_smoke.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic.name
  description        = "Remote OVN-IC peering across co-axm1 and de-fsn1"
}

resource "incus_network_peer" "management_remote" {
  name               = "ovn-ic-peer"
  network            = module.networks.management.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic.name
  description        = "Remote OVN-IC peering for management across co-axm1 and de-fsn1"
}

resource "incus_network_peer" "dmz_to_management" {
  name           = "management-peer"
  network        = module.networks.dmz.name
  type           = "local"
  target_network = module.networks.management.name
  target_project = "default"
  description    = "Local peering from dmz to management (Termix)"
}

resource "incus_network_peer" "management_to_dmz" {
  name           = "dmz-peer"
  network        = module.networks.management.name
  type           = "local"
  target_network = module.networks.dmz.name
  target_project = "default"
  description    = "Local peering from management to dmz"
}

resource "incus_network_forward" "dmz_reverse_proxy" {
  network        = module.networks.dmz.name
  listen_address = "10.241.0.240"
  description    = "HTTP/HTTPS ingress forward to reverse-proxy (paired with host nftables DNAT from 46.224.174.85)"

  ports = [
    {
      description    = "HTTP TCP"
      protocol       = "tcp"
      listen_port    = "80"
      target_address = "10.0.253.10"
      target_port    = "80"
    },
    {
      description    = "HTTP UDP"
      protocol       = "udp"
      listen_port    = "80"
      target_address = "10.0.253.10"
      target_port    = "80"
    },
    {
      description    = "HTTPS TCP"
      protocol       = "tcp"
      listen_port    = "443"
      target_address = "10.0.253.10"
      target_port    = "443"
    },
    {
      description    = "HTTPS UDP"
      protocol       = "udp"
      listen_port    = "443"
      target_address = "10.0.253.10"
      target_port    = "443"
    },
  ]
}

resource "incus_network_forward" "ovn_uplink_dmz_reverse_proxy" {
  network        = module.networks.ovn_uplink.name
  listen_address = "46.224.174.85"
  description    = "Public HTTP/HTTPS forward to OVN dmz reverse-proxy forward (10.241.0.240)"

  ports = [
    {
      description    = "HTTP TCP"
      protocol       = "tcp"
      listen_port    = "80"
      target_address = "10.241.0.240"
      target_port    = "80"
    },
    {
      description    = "HTTP UDP"
      protocol       = "udp"
      listen_port    = "80"
      target_address = "10.241.0.240"
      target_port    = "80"
    },
    {
      description    = "HTTPS TCP"
      protocol       = "tcp"
      listen_port    = "443"
      target_address = "10.241.0.240"
      target_port    = "443"
    },
    {
      description    = "HTTPS UDP"
      protocol       = "udp"
      listen_port    = "443"
      target_address = "10.241.0.240"
      target_port    = "443"
    },
  ]

  depends_on = [incus_network_forward.dmz_reverse_proxy]
}

resource "incus_network_peer" "trusted_remote" {
  name               = "ovn-ic-peer"
  network            = module.networks.trusted.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic.name
  description        = "Remote OVN-IC peering for trusted across co-axm1 and de-fsn1"
}

resource "incus_network_peer" "trusted_to_dmz" {
  name           = "dmz-peer"
  network        = module.networks.trusted.name
  type           = "local"
  target_network = module.networks.dmz.name
  target_project = "default"
  description    = "Local peering from trusted to dmz (Vaultwarden/Keycloak/Headscale/Trilium)"
}

resource "incus_network_peer" "dmz_to_trusted" {
  name           = "trusted-peer"
  network        = module.networks.dmz.name
  type           = "local"
  target_network = module.networks.trusted.name
  target_project = "default"
  description    = "Local peering from dmz to trusted"
}

resource "incus_network_peer" "trusted_to_management" {
  name           = "management-peer"
  network        = module.networks.trusted.name
  type           = "local"
  target_network = module.networks.management.name
  target_project = "default"
  description    = "Local peering from trusted to management"
}

resource "incus_network_peer" "management_to_trusted" {
  name           = "trusted-peer"
  network        = module.networks.management.name
  type           = "local"
  target_network = module.networks.trusted.name
  target_project = "default"
  description    = "Local peering from management to trusted"
}

resource "incus_network_integration" "ovn_ic_peer" {
  name        = "ovn-ic-peer"
  type        = "ovn"
  description = "OVN-IC integration keyed by peerName for cross-site networks with different names"

  config = {
    "ovn.northbound_connection" = "tcp:10.250.0.1:6645"
    "ovn.southbound_connection" = "tcp:10.250.0.1:6646"
    "ovn.transit.pattern"       = "ts-incus-{{ integrationName }}-{{ projectName }}-{{ peerName }}"
  }
}

resource "incus_network_peer" "dmz_remote" {
  name               = "ovn-ic-peer"
  network            = module.networks.dmz.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic.name
  description        = "Remote OVN-IC peering for dmz across de-fsn1 and co-axm1"
}

resource "incus_network_peer" "management_to_co_dns_remote" {
  name               = "dns-mgmt"
  network            = module.networks.management.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic_peer.name
  description        = "Remote OVN-IC peering between de-fsn1 management (Termix) and co-axm1 dns"
}

resource "incus_network_peer" "management_to_co_monitoring_remote" {
  name               = "monitoring-mgmt"
  network            = module.networks.management.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic_peer.name
  description        = "Remote OVN-IC peering between de-fsn1 management (Termix) and co-axm1 monitoring"
}

resource "incus_network_peer" "management_to_co_torrent_remote" {
  name               = "torrent-mgmt"
  network            = module.networks.management.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic_peer.name
  description        = "Remote OVN-IC peering between de-fsn1 management (Termix) and co-axm1 torrent"
}

resource "incus_network_peer" "management_to_co_untrusted_remote" {
  name               = "untrusted-mgmt"
  network            = module.networks.management.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic_peer.name
  description        = "Remote OVN-IC peering between de-fsn1 management (Termix) and co-axm1 untrusted"
}

resource "incus_network_peer" "monitoring_to_dmz" {
  name           = "dmz-peer"
  network        = module.networks.monitoring.name
  type           = "local"
  target_network = module.networks.dmz.name
  target_project = "default"
  description    = "Local peering from monitoring to dmz"
}

resource "incus_network_peer" "dmz_to_monitoring" {
  name           = "monitoring-peer"
  network        = module.networks.dmz.name
  type           = "local"
  target_network = module.networks.monitoring.name
  target_project = "default"
  description    = "Local peering from dmz to monitoring"
}

resource "incus_network_peer" "monitoring_to_management" {
  name           = "management-peer"
  network        = module.networks.monitoring.name
  type           = "local"
  target_network = module.networks.management.name
  target_project = "default"
  description    = "Local peering from monitoring to management"
}

resource "incus_network_peer" "management_to_monitoring" {
  name           = "monitoring-peer"
  network        = module.networks.management.name
  type           = "local"
  target_network = module.networks.monitoring.name
  target_project = "default"
  description    = "Local peering from management to monitoring"
}

resource "incus_network_peer" "monitoring_to_trusted" {
  name           = "trusted-peer"
  network        = module.networks.monitoring.name
  type           = "local"
  target_network = module.networks.trusted.name
  target_project = "default"
  description    = "Local peering from monitoring to trusted"
}

resource "incus_network_peer" "trusted_to_monitoring" {
  name           = "monitoring-peer"
  network        = module.networks.trusted.name
  type           = "local"
  target_network = module.networks.monitoring.name
  target_project = "default"
  description    = "Local peering from trusted to monitoring"
}

resource "incus_network_peer" "monitoring_remote" {
  name               = "ovn-ic-peer"
  network            = module.networks.monitoring.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic.name
  description        = "Remote OVN-IC peering for monitoring across de-fsn1 and co-axm1"
}

resource "incus_network_peer" "data_to_trusted" {
  name           = "trusted-peer"
  network        = module.networks.data.name
  type           = "local"
  target_network = module.networks.trusted.name
  target_project = "default"
  description    = "Local peering from data to trusted"
}

resource "incus_network_peer" "trusted_to_data" {
  name           = "data-peer"
  network        = module.networks.trusted.name
  type           = "local"
  target_network = module.networks.data.name
  target_project = "default"
  description    = "Local peering from trusted to data"
}

resource "incus_network_peer" "data_to_management" {
  name           = "management-peer"
  network        = module.networks.data.name
  type           = "local"
  target_network = module.networks.management.name
  target_project = "default"
  description    = "Local peering from data to management"
}

resource "incus_network_peer" "management_to_data" {
  name           = "data-peer"
  network        = module.networks.management.name
  type           = "local"
  target_network = module.networks.data.name
  target_project = "default"
  description    = "Local peering from management to data"
}

resource "incus_network_peer" "data_to_monitoring" {
  name           = "monitoring-peer"
  network        = module.networks.data.name
  type           = "local"
  target_network = module.networks.monitoring.name
  target_project = "default"
  description    = "Local peering from data to monitoring"
}

resource "incus_network_peer" "monitoring_to_data" {
  name           = "data-peer"
  network        = module.networks.monitoring.name
  type           = "local"
  target_network = module.networks.data.name
  target_project = "default"
  description    = "Local peering from monitoring to data"
}

resource "incus_network_peer" "data_remote" {
  name               = "ovn-ic-peer"
  network            = module.networks.data.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic.name
  description        = "Remote OVN-IC peering for data across de-fsn1 and co-axm1"
}

resource "incus_network_peer" "data_to_dmz" {
  name           = "dmz-peer"
  network        = module.networks.data.name
  type           = "local"
  target_network = module.networks.dmz.name
  target_project = "default"
  description    = "Local peering from data to dmz (registry.baremetalcloud.org via Caddy 10.0.253.10)"
}

resource "incus_network_peer" "dmz_to_data" {
  name           = "data-peer"
  network        = module.networks.dmz.name
  type           = "local"
  target_network = module.networks.data.name
  target_project = "default"
  description    = "Local peering from dmz to data"
}
