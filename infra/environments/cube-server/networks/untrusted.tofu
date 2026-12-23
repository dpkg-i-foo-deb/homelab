resource "incus_network" "untrusted" {
  name = "untrusted"
  type = "ovn"

  config = {
    "network"         = incus_network.ovn_uplink.name
    "ipv4.address"    = "10.0.8.1/24"
    "ipv4.nat"        = true
    "ipv6.address"    = "none"
    "bridge.mtu"      = "1360"
    "dns.nameservers" = "10.0.2.5"
  }
}
