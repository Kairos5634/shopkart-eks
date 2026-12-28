terraform {
  required_version = ">= 1.11"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
  backend "s3" {
    key          = "cicd/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true # state locking in S3, no lock table needed
  }
}

provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = { Project = "shopkart", ManagedBy = "terraform" }
  }
}

variable "enable_nat" {
  description = "Turn on when private subnets need internet access (EKS step)"
  type        = bool
  default     = false
}

module "vpc" {
  source     = "../modules/vpc"
  name       = "shopkart"
  cidr       = "10.0.0.0/16"
  enable_nat = var.enable_nat
}

output "vpc_id" { value = module.vpc.vpc_id }
output "public_subnet_ids" { value = module.vpc.public_subnet_ids }
output "private_subnet_ids" { value = module.vpc.private_subnet_ids }
