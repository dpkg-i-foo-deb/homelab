resource "incus_network" "ovn_uplink" {
  name = "ovn-uplink"
  type = "bridge"

  config = {
    "ipv4.address"    = "10.240.0.1/24"
    "ipv4.nat"        = true
    "ipv4.dhcp"       = false
    "ipv4.ovn.ranges" = "10.240.0.10-10.240.0.250"
    "ipv4.routes"     = "10.242.1.0/24,10.0.1.0/24,10.0.8.0/24,10.0.5.0/24,10.0.7.0/24,10.0.2.0/24,10.0.3.0/24,10.0.0.0/24,10.0.4.0/24"
    "ipv6.address"    = "none"
  }
}
