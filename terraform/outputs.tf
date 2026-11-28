output "apim_gateway_url" {
  description = "Endpoint công khai của APIM."
  value       = azurerm_api_management.this.gateway_url
}

output "apim_public_ip_addresses" {
  value = azurerm_api_management.this.public_ip_addresses
}

output "container_app_environment_id" {
  value = azurerm_container_app_environment.this.id
}

output "container_apps" {
  description = "Thông tin từng container app."
  value = {
    for s in var.services : s => {
      name               = azurerm_container_app.app[s].name
      backend_url        = "https://${azurerm_container_app.app[s].ingress[0].fqdn}"
      identity_id        = azurerm_user_assigned_identity.app[s].id
      identity_client_id = azurerm_user_assigned_identity.app[s].client_id
    }
  }
}

output "function_app" {
  description = "Function App (chỉ truy cập được từ trong VNet)."
  value = {
    name               = azurerm_function_app_flex_consumption.this.name
    backend_url        = "https://${azurerm_function_app_flex_consumption.this.default_hostname}"
    identity_client_id = azurerm_user_assigned_identity.functions.client_id
  }
}

output "resource_group_name" {
  value = azurerm_resource_group.this.name
}

output "subscription_id" {
  value = var.subscription_id
}

output "github_client_id" {
  description = "Client ID để GitHub Actions đăng nhập Azure (đặt vào biến AZURE_CLIENT_ID của repo)."
  value       = azurerm_user_assigned_identity.github.client_id
}

output "container_registry" {
  value = {
    name         = azurerm_container_registry.this.name
    login_server = azurerm_container_registry.this.login_server
  }
}

output "runner_vm_name" {
  description = "VM chạy GitHub Actions runner trong VNet."
  value       = azurerm_linux_virtual_machine.runner.name
}

output "redis_endpoint" {
  value = "${azurerm_managed_redis.this.hostname}:${azurerm_managed_redis.this.default_database[0].port}"
}

output "key_vault_name" {
  value = azurerm_key_vault.this.name
}

output "key_vault_uri" {
  value = azurerm_key_vault.this.vault_uri
}

output "entra_tenant_id" {
  value = local.tenant_id
}

output "entra_api_client_id" {
  value = local.api_client_id
}

output "entra_api_scope" {
  description = "Scope để client xin token (delegated). Với client credentials dùng api://<client_id>/.default"
  value       = "api://${local.api_client_id}/access_as_user"
}
