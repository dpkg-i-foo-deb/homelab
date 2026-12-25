resource "incus_network" "ovn_uplink" {
  name = "ovn-uplink"
  type = "bridge"

  config = {
    "ipv4.address"    = "10.241.0.1/24"
    "ipv4.nat"        = true
    "ipv4.dhcp"       = false
    "ipv4.ovn.ranges" = "10.241.0.10-10.241.0.250"
    "ipv4.routes"     = "10.242.2.0/24,10.0.250.0/24,10.0.251.0/24,10.0.253.0/24,10.0.254.0/24,10.0.255.0/24"
    "ipv6.address"    = "none"
  }
}
