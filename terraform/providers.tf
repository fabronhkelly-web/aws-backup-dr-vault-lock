terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = "aws-backup-dr-vault-lock", ManagedBy = "terraform" }
  }
}

# Disaster-recovery region for cross-region backup copies
provider "aws" {
  alias  = "dr"
  region = var.dr_region
  default_tags {
    tags = { Project = "aws-backup-dr-vault-lock", ManagedBy = "terraform" }
  }
}
