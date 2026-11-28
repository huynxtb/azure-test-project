# Azure Functions (gói Flex Consumption) chạy trong mạng riêng:
#  - chiều vào: chỉ qua private endpoint (APIM trong VNet gọi tới được)
#  - chiều ra : đi qua VNet nên tới được Redis, Key Vault, storage
# Terraform chỉ tạo Function App; code do đội dev deploy.

locals {
  function_storage_name     = "st${replace(var.prefix, "-", "")}fn"
  function_storage_services = toset(["blob", "queue", "table"])
}

resource "azurerm_subnet" "functions" {
  name                 = "snet-functions"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [var.subnet_prefixes.functions]

  delegation {
    name = "functions-flex"
    service_delegation {
      name    = "Microsoft.App/environments"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

# ---------- Identity ----------
resource "azurerm_user_assigned_identity" "functions" {
  name                = "id-${var.prefix}-func"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tags                = var.tags
}

# ---------- Storage riêng của Function App (không có access key, không public) ----------
resource "azurerm_storage_account" "functions" {
  name                            = local.function_storage_name
  resource_group_name             = azurerm_resource_group.this.name
  location                        = azurerm_resource_group.this.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  public_network_access           = "Disabled"
  shared_access_key_enabled       = false
  default_to_oauth_authentication = true
  allow_nested_items_to_be_public = false
  tags                            = var.tags
}

resource "azurerm_storage_container" "function_deployments" {
  name               = "deployments"
  storage_account_id = azurerm_storage_account.functions.id
}

resource "azurerm_private_dns_zone" "function_storage" {
  for_each = local.function_storage_services

  name                = "privatelink.${each.key}.core.windows.net"
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "function_storage" {
  for_each = local.function_storage_services

  name                = "link-storage-${each.key}"
  private_dns_zone_id = azurerm_private_dns_zone.function_storage[each.key].id
  virtual_network_id  = azurerm_virtual_network.this.id
}

resource "azurerm_private_endpoint" "function_storage" {
  for_each = local.function_storage_services

  name                = "pe-${var.prefix}-stfn-${each.key}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "storage-${each.key}"
    private_connection_resource_id = azurerm_storage_account.functions.id
    subresource_names              = [each.key]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "storage-${each.key}"
    private_dns_zone_ids = [azurerm_private_dns_zone.function_storage[each.key].id]
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.function_storage]
}

# ---------- Phân quyền cho identity của Function App ----------
resource "azurerm_role_assignment" "function_storage" {
  for_each = toset([
    "Storage Blob Data Owner",
    "Storage Queue Data Contributor",
    "Storage Table Data Contributor",
  ])

  scope                = azurerm_storage_account.functions.id
  role_definition_name = each.key
  principal_id         = azurerm_user_assigned_identity.functions.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "function_key_vault_reader" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.functions.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_managed_redis_access_policy_assignment" "functions" {
  managed_redis_id = azurerm_managed_redis.this.id
  object_id        = azurerm_user_assigned_identity.functions.principal_id
}

# ---------- Log ----------
resource "azurerm_application_insights" "functions" {
  name                = "appi-${var.prefix}-func"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  workspace_id        = azurerm_log_analytics_workspace.this.id
  application_type    = "web"
  tags                = var.tags
}

# ---------- Function App ----------
resource "azurerm_service_plan" "functions" {
  name                = "asp-${var.prefix}-func"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  os_type             = "Linux"
  sku_name            = "FC1" # Flex Consumption
  tags                = var.tags
}

resource "azurerm_function_app_flex_consumption" "this" {
  name                = "func-${var.prefix}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  service_plan_id     = azurerm_service_plan.functions.id
  tags                = var.tags

  runtime_name           = var.function_runtime_name
  runtime_version        = var.function_runtime_version
  maximum_instance_count = var.function_maximum_instance_count
  instance_memory_in_mb  = 2048

  # Nơi chứa gói code deploy, truy cập bằng managed identity
  storage_container_type            = "blobContainer"
  storage_container_endpoint        = "${azurerm_storage_account.functions.primary_blob_endpoint}${azurerm_storage_container.function_deployments.name}"
  storage_authentication_type       = "UserAssignedIdentity"
  storage_user_assigned_identity_id = azurerm_user_assigned_identity.functions.id

  https_only                    = true
  public_network_access_enabled = false
  virtual_network_subnet_id     = azurerm_subnet.functions.id

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.functions.id]
  }

  site_config {
    application_insights_connection_string = azurerm_application_insights.functions.connection_string
  }

  app_settings = {
    # Storage của Functions host, đăng nhập bằng managed identity (không dùng key).
    # Provider azurerm tự chèn AzureWebJobsStorage dạng connection string với key rỗng,
    # khiến host đăng nhập storage bằng key và bị từ chối (403). Ghi đè bằng chuỗi rỗng
    # để host dùng các setting AzureWebJobsStorage__* bên dưới.
    AzureWebJobsStorage              = ""
    AzureWebJobsStorage__accountName = azurerm_storage_account.functions.name
    AzureWebJobsStorage__credential  = "managedidentity"
    AzureWebJobsStorage__clientId    = azurerm_user_assigned_identity.functions.client_id

    # Dùng với DefaultAzureCredential / ManagedIdentityCredential trong code
    AZURE_CLIENT_ID = azurerm_user_assigned_identity.functions.client_id
    AZURE_TENANT_ID = local.tenant_id
    REDIS_HOST      = azurerm_managed_redis.this.hostname
    REDIS_PORT      = tostring(azurerm_managed_redis.this.default_database[0].port)
    KEY_VAULT_URI   = azurerm_key_vault.this.vault_uri
  }

  depends_on = [
    azurerm_role_assignment.function_storage,
    azurerm_private_endpoint.function_storage,
  ]
}

# ---------- Chiều vào: private endpoint ----------
resource "azurerm_private_dns_zone" "functions" {
  name                = "privatelink.azurewebsites.net"
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "functions" {
  name                = "link-functions"
  private_dns_zone_id = azurerm_private_dns_zone.functions.id
  virtual_network_id  = azurerm_virtual_network.this.id
}

resource "azurerm_private_endpoint" "functions" {
  name                = "pe-${var.prefix}-func"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "functions"
    private_connection_resource_id = azurerm_function_app_flex_consumption.this.id
    subresource_names              = ["sites"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "functions"
    private_dns_zone_ids = [azurerm_private_dns_zone.functions.id]
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.functions]
}
