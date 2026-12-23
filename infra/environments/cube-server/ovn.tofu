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
