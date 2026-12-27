resource "aws_db_subnet_group" "orders" {
  name       = "src-orders"
  subnet_ids = [for s in aws_subnet.db : s.id]
}

# These settings prepare the database for continuous replication to Cloud SQL (pglogical),
# so no restart is needed later.
resource "aws_db_parameter_group" "orders" {
  name        = "src-orders-pg16"
  family      = "postgres16"
  description = "PostgreSQL 16 with logical replication"

  dynamic "parameter" {
    for_each = {
      "rds.logical_replication"  = "1"
      "shared_preload_libraries" = "pg_stat_statements,pglogical"
      "rds.force_ssl"            = "1"
    }
    content {
      name         = parameter.key
      value        = parameter.value
      apply_method = "pending-reboot"
    }
  }

  parameter {
    name         = "wal_sender_timeout"
    value        = "0"
    apply_method = "immediate"
  }
}

resource "aws_db_instance" "orders" {
  identifier     = "src-orders"
  engine         = "postgres"
  engine_version = "16"
  instance_class = var.db_instance_class
  db_name        = "orders"

  # RDS creates the administrator password and keeps it in Secrets Manager. Terraform never sees it.
  username                    = "dbadmin"
  manage_master_user_password = true

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  multi_az               = false
  publicly_accessible    = false
  db_subnet_group_name   = aws_db_subnet_group.orders.name
  vpc_security_group_ids = [aws_security_group.tier["db"].id]
  parameter_group_name   = aws_db_parameter_group.orders.name

  # Logical replication needs automatic backups to be on.
  backup_retention_period = 1
  apply_immediately       = true
  copy_tags_to_snapshot   = true

  # A lab that is destroyed after each session.
  skip_final_snapshot      = true
  delete_automated_backups = true
  deletion_protection      = false
}

# The app login. The Windows VM creates the password and stores it here.
resource "aws_secretsmanager_secret" "app" {
  name_prefix             = "src-orders-app-"
  description             = "Orders app database login"
  recovery_window_in_days = 0
}
