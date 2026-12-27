output "gcp_gateway_addresses" {
  value = [for i in google_compute_ha_vpn_gateway.this.vpn_interfaces : i.ip_address]
}

output "aws_connection_ids" {
  value = aws_vpn_connection.this[*].id
}
