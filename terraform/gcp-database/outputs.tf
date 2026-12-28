output "instance" {
  value = google_sql_database_instance.orders.name
}

output "network_attachment" {
  value = google_compute_network_attachment.dms.id
}

output "endpoint_address" {
  value = google_compute_address.db.address
}
