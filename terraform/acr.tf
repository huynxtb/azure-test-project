# Container Registry chứa image của các web API.
# Không dùng tài khoản admin: GitHub Actions đẩy image và container app kéo image
# đều đăng nhập bằng Entra ID.
resource "azurerm_container_registry" "this" {
  name                = "acr${replace(var.prefix, "-", "")}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = var.tags
}

# Mỗi container app được kéo image bằng identity của nó
resource "azurerm_role_assignment" "app_acr_pull" {
  for_each = var.services

  scope                = azurerm_container_registry.this.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.app[each.key].principal_id
  principal_type       = "ServicePrincipal"
}
