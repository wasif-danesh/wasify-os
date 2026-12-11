output "ip" {
  description = "The edge VM's LAN address."
  value       = local.ip
}

output "name" {
  description = "The edge VM's name, also its name on the tailnet."
  value       = local.name
}
