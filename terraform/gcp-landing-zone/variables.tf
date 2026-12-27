variable "project_id" {
  type = string
}

variable "region" {
  type    = string
  default = "asia-south1"
}

variable "internal_zone" {
  description = "Private DNS zone. It has the same name as the zone in AWS, so the migrated VMs need no change."
  type        = string
  default     = "shopdemo.internal"
}

variable "subnets" {
  description = "Subnet name and range. All inside 10.50.0.0/20, and none overlap with AWS (10.20.0.0/16)."
  type        = map(string)
  default = {
    web = "10.50.0.0/24" # migrated Linux VM
    app = "10.50.1.0/24" # migrated Windows VM
    db  = "10.50.2.0/24" # private endpoint for Cloud SQL
    dms = "10.50.3.0/24" # Database Migration Service traffic to AWS
  }
}

variable "enable_nat" {
  description = "Outbound internet for the migrated VMs. Off until there are VMs, because it is billed by the hour."
  type        = bool
  default     = false
}
