# Builds on the AKS cluster from Chapter 8. Runs unchanged under OpenTofu.
terraform {
  required_version = ">= 1.9"
  required_providers {
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"   # same major as Chapter 9
    }
  }
}

provider "azurerm" {
  subscription_id = var.subscription_id
  features {}
}
