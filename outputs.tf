output "mgmt_public_ipv4" {
  value = hcloud_server.mgmt.ipv4_address
}

output "mgmt_private_ipv4" {
  value = local.mgmt.private_ip
}

output "server_public_ipv4" {
  value = { for name, srv in hcloud_server.servers : name => srv.ipv4_address }
}

output "server_private_ipv4" {
  value = local.server_map
}
