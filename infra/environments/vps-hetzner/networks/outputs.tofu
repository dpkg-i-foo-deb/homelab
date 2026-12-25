output "trusted" {
  value       = incus_network.trusted
  description = "Network where trusted services live"
}

output "dmz" {
  value = incus_network.dmz
  description = "Network where public facing services are hosted"
}

output "management" {
  value = incus_network.management
  description = "Network to manage all services"
}

output "monitoring" {
  value       = incus_network.monitoring
  description = "Network for observability and monitoring workloads"
}

output "data" {
  value       = incus_network.data
  description = "Restricted network for distributed datastore workloads"
}

output "ovn_uplink" {
  value       = incus_network.ovn_uplink
  description = "Dedicated parallel uplink bridge for OVN logical routers"
}