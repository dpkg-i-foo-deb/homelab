resource "incus_network" "dns" {
  name = "dns"
  type = "ovn"

  config = {
    "network"         = incus_network.ovn_uplink.name
    "ipv4.address"    = "10.0.2.1/24"
    "ipv4.nat"        = true
    "ipv6.address"    = "none"
    "bridge.mtu"      = "1360"
    "dns.nameservers" = "1.1.1.1, 1.0.0.1, 8.8.8.8, 8.8.4.4"
  }
}
