output "trusted" {
  value       = incus_network.trusted
  description = "Network where trusted services live"
}

output "dmz" {
  value = incus_network.dmz
  description = "Network where public facing services are hosted"
}

output "transit" {
  value = incus_network.transit
  description = "Network for transit services"
}

output "management" {
  value = incus_network.management
  description = "Network to manage all services"
}

output "ovn_uplink" {
  value       = incus_network.ovn_uplink
  description = "Dedicated parallel uplink bridge for OVN logical routers"
}