resource "incus_server" "ovn" {
  config = {
    "network.ovn.northbound_connection" = "unix:/run/ovn/ovnnb_db.sock"
  }
}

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
    "ipv6.address" = "none"
    "bridge.mtu"   = "1360"
  }

  depends_on = [incus_server.ovn]
}

resource "incus_network_peer" "ovn_smoke_remote" {
  name               = "ovn-ic-peer"
  network            = incus_network.ovn_smoke.name
  type               = "remote"
  target_integration = incus_network_integration.ovn_ic.name
  description        = "Remote OVN-IC peering across co-axm1 and de-fsn1"
}
