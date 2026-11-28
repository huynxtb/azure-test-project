# File này do 'make setup' sinh ra: Terraform state được lưu trên Azure Storage.
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-tfstate"
    storage_account_name = "pgcvquilltfstate"
    container_name       = "tfstate"
    key                  = "pg-cvquill.tfstate"
    use_azuread_auth     = true
  }
}
