resource "incus_network" "reverse_proxy" {
  name = "reverse_proxy"
  type = "ovn"

  config = {
    "network"         = incus_network.ovn_uplink.name
    "ipv4.address"    = "10.0.5.1/24"
    "ipv4.nat"        = true
    "ipv6.address"    = "none"
    "bridge.mtu"      = "1360"
    "dns.nameservers" = "10.0.2.5"
  }
}
