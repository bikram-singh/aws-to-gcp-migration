# The target database. It has no public address. Private Service Connect is used in both directions:
#   in:  the app reaches the database at a private address in the mig-db subnet
#   out: the database reaches AWS through the mig-dms subnet and the VPN

data "google_compute_network" "mig" {
  name = "mig-vpc"
}

data "google_compute_subnetwork" "this" {
  for_each = toset(["db", "dms"])

  name   = "mig-${each.key}"
  region = var.region
}

resource "google_sql_database_instance" "orders" {
  name             = "mig-orders"
  region           = var.region
  database_version = "POSTGRES_16"

  # A lab that is destroyed after the demo.
  deletion_protection = false

  settings {
    edition               = "ENTERPRISE"
    tier                  = var.tier
    availability_type     = "ZONAL"
    disk_type             = "PD_SSD"
    disk_size             = 20
    disk_autoresize       = true
    disk_autoresize_limit = 50

    ip_configuration {
      ipv4_enabled = false
      ssl_mode     = "ENCRYPTED_ONLY"

      psc_config {
        psc_enabled               = true
        allowed_consumer_projects = [var.project_id]
      }
    }

    location_preference {
      zone = "${var.region}-a"
    }
  }

  # Database Migration Service turns the instance into a replica during the copy and changes these
  # settings itself. Terraform must not undo that, or rebuild the instance.
  lifecycle {
    ignore_changes = [
      instance_type,
      master_instance_name,
      replica_configuration,
      settings[0].backup_configuration,
      settings[0].database_flags,
      settings[0].ip_configuration[0].psc_config,
    ]
  }

  timeouts {
    create = "40m"
    delete = "30m"
  }
}

# In: the private address of the database
resource "google_compute_address" "db" {
  name         = "mig-orders-endpoint"
  region       = var.region
  subnetwork   = data.google_compute_subnetwork.this["db"].id
  address_type = "INTERNAL"
  address      = var.endpoint_address
}

resource "google_compute_forwarding_rule" "db" {
  name                    = "mig-orders-endpoint"
  region                  = var.region
  network                 = data.google_compute_network.mig.id
  ip_address              = google_compute_address.db.id
  target                  = google_sql_database_instance.orders.psc_service_attachment_link
  load_balancing_scheme   = ""
  allow_psc_global_access = false
}

# Out: only the Google project that runs this one instance may use the replication subnet.
# bootstrap/database.sh then links it to the instance, because that is possible only after creation.
resource "google_compute_network_attachment" "dms" {
  name                  = "mig-dms-attachment"
  region                = var.region
  description           = "Lets Cloud SQL reach AWS through the VPN"
  subnetworks           = [data.google_compute_subnetwork.this["dms"].id]
  connection_preference = "ACCEPT_MANUAL"
  producer_accept_lists = [regex("projects/([^/]+)/", google_sql_database_instance.orders.psc_service_attachment_link)[0]]
}
