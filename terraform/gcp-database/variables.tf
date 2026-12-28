variable "project_id" {
  type = string
}

variable "region" {
  type    = string
  default = "asia-south1"
}

variable "tier" {
  description = "Cloud SQL size: 1 CPU and 3.75 GB"
  type        = string
  default     = "db-custom-1-3840"
}

variable "endpoint_address" {
  description = "Private address of the database, inside the mig-db subnet"
  type        = string
  default     = "10.50.2.10"
}
