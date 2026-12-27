# Private path between AWS and Google Cloud: HA VPN on one side, two Site-to-Site VPN
# connections on the other. Four encrypted tunnels, and BGP exchanges the routes.
# Only the replication subnet can reach AWS, and only the database port is open to it.

# Built by the other two stacks
data "google_compute_network" "mig" {
  name = "mig-vpc"
}

data "google_compute_subnetwork" "dms" {
  name   = "mig-dms"
  region = var.gcp_region
}

data "aws_vpc" "src" {
  tags = { Name = "src-vpc" }
}

data "aws_route_table" "db" {
  vpc_id = data.aws_vpc.src.id
  tags   = { Name = "src-db" }
}

data "aws_security_group" "db" {
  vpc_id = data.aws_vpc.src.id
  name   = "src-db"
}

locals {
  # Tunnels 0 and 1 use AWS connection 0, tunnels 2 and 3 use connection 1.
  tunnels = {
    for i in range(4) : tostring(i) => {
      connection = floor(i / 2)
      first      = i % 2 == 0
    }
  }

  tunnel = {
    for k, t in local.tunnels : k => {
      aws_public = t.first ? aws_vpn_connection.this[t.connection].tunnel1_address : aws_vpn_connection.this[t.connection].tunnel2_address
      aws_inside = t.first ? aws_vpn_connection.this[t.connection].tunnel1_vgw_inside_address : aws_vpn_connection.this[t.connection].tunnel2_vgw_inside_address
      gcp_inside = t.first ? aws_vpn_connection.this[t.connection].tunnel1_cgw_inside_address : aws_vpn_connection.this[t.connection].tunnel2_cgw_inside_address
      key        = t.first ? aws_vpn_connection.this[t.connection].tunnel1_preshared_key : aws_vpn_connection.this[t.connection].tunnel2_preshared_key
    }
  }
}

# --- Google Cloud gateway -------------------------------------------------------------------

resource "google_compute_ha_vpn_gateway" "this" {
  name    = "mig-vpn-gateway"
  network = data.google_compute_network.mig.id
  region  = var.gcp_region
}

resource "google_compute_router" "this" {
  name    = "mig-vpn-router"
  network = data.google_compute_network.mig.id
  region  = var.gcp_region

  bgp {
    asn               = var.gcp_asn
    advertise_mode    = "CUSTOM"
    advertised_groups = []

    # AWS learns only this range, so the web and app subnets stay unknown to it.
    advertised_ip_ranges {
      range       = data.google_compute_subnetwork.dms.ip_cidr_range
      description = "Database replication"
    }
  }
}

# --- AWS gateway and connections ------------------------------------------------------------

resource "aws_vpn_gateway" "this" {
  vpc_id          = data.aws_vpc.src.id
  amazon_side_asn = var.aws_asn

  tags = { Name = "src-vpn-gateway" }
}

resource "aws_customer_gateway" "this" {
  count = 2

  type       = "ipsec.1"
  bgp_asn    = var.gcp_asn
  ip_address = google_compute_ha_vpn_gateway.this.vpn_interfaces[count.index].ip_address

  tags = { Name = "gcp-interface-${count.index}" }
}

# AWS creates the tunnel keys. They are kept only in the private Terraform state bucket.
resource "aws_vpn_connection" "this" {
  count = 2

  type                = "ipsec.1"
  vpn_gateway_id      = aws_vpn_gateway.this.id
  customer_gateway_id = aws_customer_gateway.this[count.index].id
  static_routes_only  = false

  tunnel1_inside_cidr = var.tunnel_cidrs[count.index * 2]
  tunnel2_inside_cidr = var.tunnel_cidrs[count.index * 2 + 1]

  # One strong choice for each setting. The AWS defaults also accept weak ones, and the long default
  # list makes packets that Cloud VPN cannot accept, so tunnels can fail when they renew their keys.
  tunnel1_ike_versions                 = ["ikev2"]
  tunnel1_phase1_encryption_algorithms = ["AES256"]
  tunnel1_phase1_integrity_algorithms  = ["SHA2-256"]
  tunnel1_phase1_dh_group_numbers      = [14]
  tunnel1_phase2_encryption_algorithms = ["AES256"]
  tunnel1_phase2_integrity_algorithms  = ["SHA2-256"]
  tunnel1_phase2_dh_group_numbers      = [14]

  tunnel2_ike_versions                 = ["ikev2"]
  tunnel2_phase1_encryption_algorithms = ["AES256"]
  tunnel2_phase1_integrity_algorithms  = ["SHA2-256"]
  tunnel2_phase1_dh_group_numbers      = [14]
  tunnel2_phase2_encryption_algorithms = ["AES256"]
  tunnel2_phase2_integrity_algorithms  = ["SHA2-256"]
  tunnel2_phase2_dh_group_numbers      = [14]

  tags = { Name = "to-gcp-${count.index}" }
}

# The database subnets learn the route to Google Cloud. The VM subnets do not need it.
resource "aws_vpn_gateway_route_propagation" "db" {
  vpn_gateway_id = aws_vpn_gateway.this.id
  route_table_id = data.aws_route_table.db.id
}

resource "aws_vpc_security_group_ingress_rule" "db_from_gcp" {
  security_group_id = data.aws_security_group.db.id
  description       = "PostgreSQL from the Google Cloud replication subnet"
  cidr_ipv4         = data.google_compute_subnetwork.dms.ip_cidr_range
  ip_protocol       = "tcp"
  from_port         = 5432
  to_port           = 5432
}

# --- Four tunnels with BGP ------------------------------------------------------------------

resource "google_compute_external_vpn_gateway" "aws" {
  name            = "mig-aws-gateway"
  redundancy_type = "FOUR_IPS_REDUNDANCY"
  description     = "The four AWS tunnel addresses"

  dynamic "interface" {
    for_each = local.tunnels
    content {
      id         = tonumber(interface.key)
      ip_address = local.tunnel[interface.key].aws_public
    }
  }
}

resource "google_compute_vpn_tunnel" "this" {
  for_each = local.tunnels

  name                            = "mig-aws-tunnel-${each.key}"
  region                          = var.gcp_region
  vpn_gateway                     = google_compute_ha_vpn_gateway.this.id
  vpn_gateway_interface           = each.value.connection
  peer_external_gateway           = google_compute_external_vpn_gateway.aws.id
  peer_external_gateway_interface = tonumber(each.key)
  router                          = google_compute_router.this.id
  ike_version                     = 2
  shared_secret                   = local.tunnel[each.key].key
}

resource "google_compute_router_interface" "this" {
  for_each = local.tunnels

  name       = "aws-${each.key}"
  router     = google_compute_router.this.name
  region     = var.gcp_region
  ip_range   = "${local.tunnel[each.key].gcp_inside}/30"
  vpn_tunnel = google_compute_vpn_tunnel.this[each.key].name
}

resource "google_compute_router_peer" "this" {
  for_each = local.tunnels

  name            = "aws-${each.key}"
  router          = google_compute_router.this.name
  region          = var.gcp_region
  interface       = google_compute_router_interface.this[each.key].name
  peer_ip_address = local.tunnel[each.key].aws_inside
  peer_asn        = var.aws_asn
}
