variable "region" {
  description = "AWS region"
  type        = string
  default     = "ap-south-1"
}

variable "allowed_cidr" {
  description = "The only public address that can open the web page, as a /32. Example: 203.0.113.10/32"
  type        = string

  validation {
    condition     = can(regex("^[0-9]{1,3}(\\.[0-9]{1,3}){3}/32$", var.allowed_cidr))
    error_message = "Use one IPv4 address ending in /32."
  }
}

variable "vpc_cidr" {
  description = "Source VPC range"
  type        = string
  default     = "10.20.0.0/16"
}

variable "internal_zone" {
  description = "Private DNS zone. The same zone exists in Google Cloud, so the VMs need no change after migration."
  type        = string
  default     = "shopdemo.internal"
}

variable "web_instance_type" {
  type    = string
  default = "t3.micro"
}

variable "app_instance_type" {
  description = "Windows needs 2 GB or more. Use c7i-flex.large if t3.small is too slow."
  type        = string
  default     = "t3.small"
}

variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "odbc_url" {
  type    = string
  default = "https://github.com/postgresql-interfaces/psqlodbc/releases/download/REL-17_00_0007/psqlodbc_x64.msi"
}

variable "odbc_sha256" {
  type    = string
  default = "13AD522BE4213221DC81E99FD44A9A06883BC42D5605F714D05609B47B966410"
}

variable "allow_db_setup" {
  description = "Lets the Windows VM read the database administrator login for first-time setup. True only for the first build; false removes that access."
  type        = bool
  default     = false
}
