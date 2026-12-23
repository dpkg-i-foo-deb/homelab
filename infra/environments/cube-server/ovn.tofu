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
    "ipv4.address" = "10.242.1.1/24"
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

resource "incus_network_peer" "reverse_proxy_to_management" {
  name           = "management-peer"
  network        = module.networks.reverse_proxy.name
  type           = "local"
  target_network = module.networks.management.name
  target_project = "default"
  description    = "Local peering from reverse_proxy to management (Woodpecker)"
}

resource "incus_network_peer" "management_to_reverse_proxy" {
  name           = "reverse-proxy-peer"
  network        = module.networks.management.name
  type           = "local"
  target_network = module.networks.reverse_proxy.name
  target_project = "default"
  description    = "Local peering from management to reverse_proxy"
}

resource "incus_network_peer" "monitoring_to_reverse_proxy" {
  name           = "reverse-proxy-peer"
  network        = module.networks.monitoring.name
  type           = "local"
  target_network = module.networks.reverse_proxy.name
  target_project = "default"
  description    = "Local peering from monitoring to reverse_proxy (Grafana/Loki)"
}

resource "incus_network_peer" "reverse_proxy_to_monitoring" {
  name           = "monitoring-peer"
  network        = module.networks.reverse_proxy.name
  type           = "local"
  target_network = module.networks.monitoring.name
  target_project = "default"
  description    = "Local peering from reverse_proxy to monitoring (Grafana/Loki)"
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

resource "incus_network_peer" "dns_to_management" {
  name           = "management-peer"
  network        = module.networks.dns.name
  type           = "local"
  target_network = module.networks.management.name
  target_project = "default"
  description    = "Local peering from dns to management"
}

resource "incus_network_peer" "management_to_dns" {
  name           = "dns-peer"
  network        = module.networks.management.name
  type           = "local"
  target_network = module.networks.dns.name
  target_project = "default"
  description    = "Local peering from management to dns (10.0.2.5)"
}

resource "incus_network_peer" "dns_to_reverse_proxy" {
  name           = "reverse-proxy-peer"
  network        = module.networks.dns.name
  type           = "local"
  target_network = module.networks.reverse_proxy.name
  target_project = "default"
  description    = "Local peering from dns to reverse_proxy"
}

resource "incus_network_peer" "reverse_proxy_to_dns" {
  name           = "dns-peer"
  network        = module.networks.reverse_proxy.name
  type           = "local"
  target_network = module.networks.dns.name
  target_project = "default"
  description    = "Local peering from reverse_proxy to dns (10.0.2.5)"
}

resource "incus_network_peer" "dns_to_monitoring" {
  name           = "monitoring-peer"
  network        = module.networks.dns.name
  type           = "local"
  target_network = module.networks.monitoring.name
  target_project = "default"
  description    = "Local peering from dns to monitoring"
}

resource "incus_network_peer" "monitoring_to_dns" {
  name           = "dns-peer"
  network        = module.networks.monitoring.name
  type           = "local"
  target_network = module.networks.dns.name
  target_project = "default"
  description    = "Local peering from monitoring to dns (10.0.2.5)"
}

resource "incus_network_peer" "dns_to_untrusted" {
  name           = "untrusted-peer"
  network        = module.networks.dns.name
  type           = "local"
  target_network = module.networks.untrusted.name
  target_project = "default"
  description    = "Local peering from dns to untrusted"
}

resource "incus_network_peer" "untrusted_to_dns" {
  name           = "dns-peer"
  network        = module.networks.untrusted.name
  type           = "local"
  target_network = module.networks.dns.name
  target_project = "default"
  description    = "Local peering from untrusted to dns (10.0.2.5)"
}

resource "incus_network_forward" "dns_home" {
  network        = module.networks.dns.name
  listen_address = "10.240.0.240"
  description    = "Home LAN DNS forward to dns-home (10.0.2.2:53)"

  ports = [
    {
      description    = "DNS TCP"
      protocol       = "tcp"
      listen_port    = "53"
      target_address = "10.0.2.2"
      target_port    = "53"
    },
    {
      description    = "DNS UDP"
      protocol       = "udp"
      listen_port    = "53"
      target_address = "10.0.2.2"
      target_port    = "53"
    },
  ]
}

resource "incus_network_forward" "reverse_proxy_lan" {
  network        = module.networks.reverse_proxy.name
  listen_address = "10.240.0.242"
  description    = "Home LAN HTTP/HTTPS forward to reverse-proxy (10.0.5.10:80/443)"

  ports = [
    {
      description    = "HTTP TCP"
      protocol       = "tcp"
      listen_port    = "80"
      target_address = "10.0.5.10"
      target_port    = "80"
    },
    {
      description    = "HTTP UDP"
      protocol       = "udp"
      listen_port    = "80"
      target_address = "10.0.5.10"
      target_port    = "80"
    },
    {
      description    = "HTTPS TCP"
      protocol       = "tcp"
      listen_port    = "443"
      target_address = "10.0.5.10"
      target_port    = "443"
    },
    {
      description    = "HTTPS UDP"
      protocol       = "udp"
      listen_port    = "443"
      target_address = "10.0.5.10"
      target_port    = "443"
    },
  ]
}

resource "incus_network_forward" "ovn_uplink_dns_home" {
  network        = module.networks.ovn_uplink.name
  listen_address = "192.168.8.10"
  description    = "Host LAN forwards for DNS (10.240.0.240:53) and Caddy HTTP/HTTPS (10.240.0.242:80/443)"

  ports = [
    {
      description    = "DNS TCP"
      protocol       = "tcp"
      listen_port    = "53"
      target_address = "10.240.0.240"
      target_port    = "53"
    },
    {
      description    = "DNS UDP"
      protocol       = "udp"
      listen_port    = "53"
      target_address = "10.240.0.240"
      target_port    = "53"
    },
    {
      description    = "HTTP TCP"
      protocol       = "tcp"
      listen_port    = "80"
      target_address = "10.240.0.242"
      target_port    = "80"
    },
    {
      description    = "HTTP UDP"
      protocol       = "udp"
      listen_port    = "80"
      target_address = "10.240.0.242"
      target_port    = "80"
    },
    {
      description    = "HTTPS TCP"
      protocol       = "tcp"
      listen_port    = "443"
      target_address = "10.240.0.242"
      target_port    = "443"
    },
    {
      description    = "HTTPS UDP"
      protocol       = "udp"
      listen_port    = "443"
      target_address = "10.240.0.242"
      target_port    = "443"
    },
  ]

  depends_on = [
    incus_network_forward.dns_home,
    incus_network_forward.reverse_proxy_lan,
  ]
}

resource "incus_network_peer" "trusted_remote" {
  name               = "ovn-ic-peer"
  network            = module.networks.trusted.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic.name
  description        = "Remote OVN-IC peering for trusted across co-axm1 and de-fsn1"
}

resource "incus_network_peer" "trusted_to_reverse_proxy" {
  name           = "reverse-proxy-peer"
  network        = module.networks.trusted.name
  type           = "local"
  target_network = module.networks.reverse_proxy.name
  target_project = "default"
  description    = "Local peering from trusted to reverse_proxy"
}

resource "incus_network_peer" "reverse_proxy_to_trusted" {
  name           = "trusted-peer"
  network        = module.networks.reverse_proxy.name
  type           = "local"
  target_network = module.networks.trusted.name
  target_project = "default"
  description    = "Local peering from reverse_proxy to trusted (Code/Media/Registry)"
}

resource "incus_network_peer" "trusted_to_dns" {
  name           = "dns-peer"
  network        = module.networks.trusted.name
  type           = "local"
  target_network = module.networks.dns.name
  target_project = "default"
  description    = "Local peering from trusted to dns (10.0.2.5)"
}

resource "incus_network_peer" "dns_to_trusted" {
  name           = "trusted-peer"
  network        = module.networks.dns.name
  type           = "local"
  target_network = module.networks.trusted.name
  target_project = "default"
  description    = "Local peering from dns to trusted"
}

resource "incus_network_peer" "trusted_to_monitoring" {
  name           = "monitoring-peer"
  network        = module.networks.trusted.name
  type           = "local"
  target_network = module.networks.monitoring.name
  target_project = "default"
  description    = "Local peering from trusted to monitoring"
}

resource "incus_network_peer" "monitoring_to_trusted" {
  name           = "trusted-peer"
  network        = module.networks.monitoring.name
  type           = "local"
  target_network = module.networks.trusted.name
  target_project = "default"
  description    = "Local peering from monitoring to trusted"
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

resource "incus_network_peer" "torrent_to_dns" {
  name           = "dns-peer"
  network        = module.networks.torrent.name
  type           = "local"
  target_network = module.networks.dns.name
  target_project = "default"
  description    = "Local peering from torrent to dns (10.0.2.5)"
}

resource "incus_network_peer" "dns_to_torrent" {
  name           = "torrent-peer"
  network        = module.networks.dns.name
  type           = "local"
  target_network = module.networks.torrent.name
  target_project = "default"
  description    = "Local peering from dns to torrent"
}

resource "incus_network_peer" "torrent_to_management" {
  name           = "management-peer"
  network        = module.networks.torrent.name
  type           = "local"
  target_network = module.networks.management.name
  target_project = "default"
  description    = "Local peering from torrent to management"
}

resource "incus_network_peer" "management_to_torrent" {
  name           = "torrent-peer"
  network        = module.networks.management.name
  type           = "local"
  target_network = module.networks.torrent.name
  target_project = "default"
  description    = "Local peering from management to torrent"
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

resource "incus_network_peer" "reverse_proxy_edge_remote" {
  name               = "edge-proxy"
  network            = module.networks.reverse_proxy.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic_peer.name
  description        = "Remote OVN-IC peering between co-axm1 reverse_proxy and de-fsn1 dmz (also provides return routes to remote management/trusted)"
}

resource "incus_network_peer" "untrusted_to_management" {
  name           = "management-peer"
  network        = module.networks.untrusted.name
  type           = "local"
  target_network = module.networks.management.name
  target_project = "default"
  description    = "Local peering from untrusted to management"
}

resource "incus_network_peer" "management_to_untrusted" {
  name           = "untrusted-peer"
  network        = module.networks.management.name
  type           = "local"
  target_network = module.networks.untrusted.name
  target_project = "default"
  description    = "Local peering from management to untrusted"
}

resource "incus_network_peer" "dns_to_de_management_remote" {
  name               = "dns-mgmt"
  network            = module.networks.dns.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic_peer.name
  description        = "Remote OVN-IC peering between co-axm1 dns and de-fsn1 management (Termix)"
}

resource "incus_network_peer" "monitoring_to_de_management_remote" {
  name               = "monitoring-mgmt"
  network            = module.networks.monitoring.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic_peer.name
  description        = "Remote OVN-IC peering between co-axm1 monitoring and de-fsn1 management (Termix)"
}

resource "incus_network_peer" "torrent_to_de_management_remote" {
  name               = "torrent-mgmt"
  network            = module.networks.torrent.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic_peer.name
  description        = "Remote OVN-IC peering between co-axm1 torrent and de-fsn1 management (Termix)"
}

resource "incus_network_peer" "untrusted_to_de_management_remote" {
  name               = "untrusted-mgmt"
  network            = module.networks.untrusted.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic_peer.name
  description        = "Remote OVN-IC peering between co-axm1 untrusted and de-fsn1 management (Termix)"
}

