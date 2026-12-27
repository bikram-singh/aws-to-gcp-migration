output "web_url" {
  description = "Opens only from allowed_cidr"
  value       = "http://${aws_instance.web.public_ip}"
}

output "web_instance_id" {
  value = aws_instance.web.id
}

output "app_instance_id" {
  value = aws_instance.app.id
}

output "db_endpoint" {
  value = aws_db_instance.orders.address
}

output "vpc_id" {
  value = aws_vpc.this.id
}
