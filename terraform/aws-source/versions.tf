terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
  }

  # The bucket and prefix are passed at init time.
  backend "gcs" {}
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      project    = "aws-to-gcp-migration"
      managed_by = "terraform"
    }
  }
}
