terraform {
  required_version = ">= 1.6"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.14"
    }
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
  }

  # The bucket and prefix are passed at init time.
  backend "gcs" {}
}

provider "google" {
  project = var.project_id
  region  = var.gcp_region

  default_labels = {
    project    = "aws-to-gcp-migration"
    managed_by = "terraform"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      project    = "aws-to-gcp-migration"
      managed_by = "terraform"
    }
  }
}
