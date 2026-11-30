terraform {
  required_version = ">= 1.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 3.0, < 5.0"
    }
    azapi = {
      source  = "Azure/azapi"
      version = ">= 2.14.0, < 3.0.0"
    }
  }
}
