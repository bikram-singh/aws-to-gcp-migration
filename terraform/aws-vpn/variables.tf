variable "project_id" {
  type = string
}

variable "gcp_region" {
  type    = string
  default = "asia-south1"
}

variable "aws_region" {
  type    = string
  default = "ap-south-1"
}

variable "gcp_asn" {
  description = "Private BGP number for the Google Cloud side"
  type        = number
  default     = 65010
}

variable "aws_asn" {
  description = "Private BGP number for the AWS side"
  type        = number
  default     = 64512
}

variable "tunnel_cidrs" {
  description = "Inside addresses for the four tunnels, used only for BGP. The first two belong to AWS connection 0, the last two to connection 1."
  type        = list(string)
  default     = ["169.254.20.0/30", "169.254.21.0/30", "169.254.22.0/30", "169.254.23.0/30"]

  validation {
    condition     = length(distinct(var.tunnel_cidrs)) == 4
    error_message = "Give four different /30 ranges."
  }
}
