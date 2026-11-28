# Key Vault để cất các bí mật của app (mật khẩu DB, API key bên thứ ba...).
# Phân quyền bằng Entra ID (RBAC), app đọc secret bằng managed identity của mình.
resource "azurerm_key_vault" "this" {
  name                       = "kv-${var.prefix}"
  resource_group_name        = azurerm_resource_group.this.name
  location                   = azurerm_resource_group.this.location
  tenant_id                  = local.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  purge_protection_enabled   = var.key_vault_purge_protection
  soft_delete_retention_days = 90
  tags                       = var.tags

  # Mặc định đóng hoàn toàn với Internet. Chỉ mở cho các IP trong
  # key_vault_allowed_ips (vd: IP văn phòng) để quản trị viên nhập secret.
  public_network_access_enabled = length(var.key_vault_allowed_ips) > 0

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
    ip_rules       = var.key_vault_allowed_ips
  }
}

# ---------- Truy cập qua mạng riêng ----------
resource "azurerm_private_dns_zone" "key_vault" {
  name                = "privatelink.vaultcore.azure.net"
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "key_vault" {
  name                = "link-key-vault"
  private_dns_zone_id = azurerm_private_dns_zone.key_vault.id
  virtual_network_id  = azurerm_virtual_network.this.id
}

resource "azurerm_private_endpoint" "key_vault" {
  name                = "pe-${var.prefix}-kv"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "key-vault"
    private_connection_resource_id = azurerm_key_vault.this.id
    subresource_names              = ["vault"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "key-vault"
    private_dns_zone_ids = [azurerm_private_dns_zone.key_vault.id]
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.key_vault]
}

# ---------- Phân quyền ----------
# Mỗi app chỉ được ĐỌC secret
resource "azurerm_role_assignment" "app_key_vault_reader" {
  for_each = var.services

  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.app[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

# Người chạy Terraform được tạo / sửa / xoá secret
resource "azurerm_role_assignment" "deployer_key_vault_admin" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}
