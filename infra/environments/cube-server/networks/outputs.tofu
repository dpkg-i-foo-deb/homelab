output "dns" {
  value       = incus_network.dns
  description = "Internal DNS services network"
}

output "management" {
  value       = incus_network.management
  description = "Bastion and other services network"
}

output "dmz" {
  value       = incus_network.dmz
  description = "DMZ network for edge reverse proxy services"
}

output "trusted" {
  value       = incus_network.trusted
  description = "Network where trusted services live"
}

output "untrusted" {
  value       = incus_network.untrusted
  description = "Network for services I don't entirely trust"
}

output "torrent" {
  value       = incus_network.torrent
  description = "Network for torrent services"

}

output "monitoring" {
  value       = incus_network.monitoring
  description = "Network for monitoring services"
}

output "data" {
  value       = incus_network.data
  description = "Restricted network for distributed datastore workloads"
}

output "ovn_uplink" {
  value       = incus_network.ovn_uplink
  description = "Dedicated parallel uplink bridge for OVN logical routers"
}
