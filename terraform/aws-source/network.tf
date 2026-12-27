# Source network. There is no NAT gateway, to save cost: the VMs have public addresses for
# outbound downloads, and the security groups decide what can come in.

data "aws_availability_zones" "available" {
  state = "available"
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "src-vpc" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = { Name = "src-igw" }
}

resource "aws_subnet" "vm" {
  for_each = { web = 1, app = 2 }

  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, each.value)
  availability_zone = data.aws_availability_zones.available.names[0]

  tags = { Name = "src-${each.key}" }
}

# RDS needs subnets in two zones. They have no internet route.
resource "aws_subnet" "db" {
  for_each = { a = 0, b = 1 }

  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 11 + each.value)
  availability_zone = data.aws_availability_zones.available.names[each.value]

  tags = { Name = "src-db-${each.key}" }
}

resource "aws_route_table" "vm" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = { Name = "src-vm" }
}

resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id

  tags = { Name = "src-db" }
}

resource "aws_route_table_association" "vm" {
  for_each = aws_subnet.vm

  subnet_id      = each.value.id
  route_table_id = aws_route_table.vm.id
}

resource "aws_route_table_association" "db" {
  for_each = aws_subnet.db

  subnet_id      = each.value.id
  route_table_id = aws_route_table.db.id
}

# The default security group allows traffic between its members. Empty it, so nothing uses it by accident.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id
}

resource "aws_security_group" "tier" {
  for_each = {
    web = "Web tier: HTTP from one address only"
    app = "App tier: HTTP from the web tier only"
    db  = "Database: PostgreSQL from the app tier only"
  }

  name        = "src-${each.key}"
  description = each.value
  vpc_id      = aws_vpc.this.id

  tags = { Name = "src-${each.key}" }
}

resource "aws_vpc_security_group_ingress_rule" "web_from_me" {
  security_group_id = aws_security_group.tier["web"].id
  description       = "HTTP from my address"
  cidr_ipv4         = var.allowed_cidr
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_ingress_rule" "app_from_web" {
  security_group_id            = aws_security_group.tier["app"].id
  description                  = "HTTP from the web tier"
  referenced_security_group_id = aws_security_group.tier["web"].id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.tier["db"].id
  description                  = "PostgreSQL from the app tier"
  referenced_security_group_id = aws_security_group.tier["app"].id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

# The VMs can reach out (updates, Session Manager). The database has no outbound rule at all.
resource "aws_vpc_security_group_egress_rule" "vm_out" {
  for_each = toset(["web", "app"])

  security_group_id = aws_security_group.tier[each.key].id
  description       = "Outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# Private names: app.<zone> and db.<zone>
resource "aws_route53_zone" "internal" {
  name          = var.internal_zone
  force_destroy = true

  vpc {
    vpc_id = aws_vpc.this.id
  }
}

resource "aws_route53_record" "app" {
  zone_id = aws_route53_zone.internal.zone_id
  name    = "app"
  type    = "A"
  ttl     = 30
  records = [aws_instance.app.private_ip]
}

resource "aws_route53_record" "db" {
  zone_id = aws_route53_zone.internal.zone_id
  name    = "db"
  type    = "CNAME"
  ttl     = 30
  records = [aws_db_instance.orders.address]
}
