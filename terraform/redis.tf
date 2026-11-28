# Azure Managed Redis: tắt public access, tắt access key -> chỉ đăng nhập bằng Entra ID
resource "azurerm_managed_redis" "this" {
  name                  = "redis-${var.prefix}"
  resource_group_name   = azurerm_resource_group.this.name
  location              = azurerm_resource_group.this.location
  sku_name              = var.redis_sku_name
  public_network_access = "Disabled"
  tags                  = var.tags

  default_database {
    access_keys_authentication_enabled = false
    client_protocol                    = "Encrypted"
    # EnterpriseCluster: client kết nối qua một endpoint duy nhất, không cần thư viện hỗ trợ cluster
    clustering_policy = "EnterpriseCluster"
  }
}

resource "azurerm_private_dns_zone" "redis" {
  name                = "privatelink.redis.azure.net"
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "redis" {
  name                = "link-redis"
  private_dns_zone_id = azurerm_private_dns_zone.redis.id
  virtual_network_id  = azurerm_virtual_network.this.id
}

resource "azurerm_private_endpoint" "redis" {
  name                = "pe-${var.prefix}-redis"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "redis"
    private_connection_resource_id = azurerm_managed_redis.this.id
    subresource_names              = ["redisEnterprise"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "redis"
    private_dns_zone_ids = [azurerm_private_dns_zone.redis.id]
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.redis]
}

# Cấp quyền truy cập dữ liệu Redis cho managed identity của từng app
resource "azurerm_managed_redis_access_policy_assignment" "app" {
  for_each = var.services

  managed_redis_id = azurerm_managed_redis.this.id
  object_id        = azurerm_user_assigned_identity.app[each.key].principal_id
}
