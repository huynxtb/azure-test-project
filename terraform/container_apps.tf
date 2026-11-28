resource "azurerm_log_analytics_workspace" "this" {
  name                = "log-${var.prefix}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = var.tags
}

# Environment nội bộ: chỉ có internal load balancer, không có public IP
resource "azurerm_container_app_environment" "this" {
  name                           = "cae-${var.prefix}"
  resource_group_name            = azurerm_resource_group.this.name
  location                       = azurerm_resource_group.this.location
  infrastructure_subnet_id       = azurerm_subnet.container_apps.id
  internal_load_balancer_enabled = true
  logs_destination               = "log-analytics"
  log_analytics_workspace_id     = azurerm_log_analytics_workspace.this.id
  tags                           = var.tags

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
}

# DNS riêng để APIM (và mọi thứ trong VNet) phân giải được FQDN của các app
resource "azurerm_private_dns_zone" "container_apps" {
  name                = azurerm_container_app_environment.this.default_domain
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags
}

resource "azurerm_private_dns_a_record" "container_apps_wildcard" {
  name                = "*"
  private_dns_zone_id = azurerm_private_dns_zone.container_apps.id
  ttl                 = 300
  records             = [azurerm_container_app_environment.this.static_ip_address]
}

resource "azurerm_private_dns_zone_virtual_network_link" "container_apps" {
  name                = "link-container-apps"
  private_dns_zone_id = azurerm_private_dns_zone.container_apps.id
  virtual_network_id  = azurerm_virtual_network.this.id
}

# Mỗi app một managed identity riêng -> dùng để đăng nhập Redis bằng Entra ID
resource "azurerm_user_assigned_identity" "app" {
  for_each = var.services

  name                = "id-${var.prefix}-${each.key}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tags                = var.tags
}

locals {
  app_names = { for s in var.services : s => "ca-${var.prefix}-${s}" }

  # Cấu hình từng app = mặc định + phần ghi đè trong var.service_config
  app_config = {
    for s in var.services : s => {
      image        = coalesce(try(var.service_config[s].image, null), "mcr.microsoft.com/k8se/quickstart:latest")
      target_port  = coalesce(try(var.service_config[s].target_port, null), 80)
      cpu          = coalesce(try(var.service_config[s].cpu, null), 0.5)
      memory       = coalesce(try(var.service_config[s].memory, null), "1Gi")
      min_replicas = coalesce(try(var.service_config[s].min_replicas, null), 1)
      max_replicas = coalesce(try(var.service_config[s].max_replicas, null), 3)
    }
  }
}

# Container app cho từng service. Chỉ truy cập được từ trong VNet (APIM gọi vào).
resource "azurerm_container_app" "app" {
  for_each = var.services

  name                         = local.app_names[each.key]
  resource_group_name          = azurerm_resource_group.this.name
  container_app_environment_id = azurerm_container_app_environment.this.id
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app[each.key].id]
  }

  # Kéo image từ ACR bằng identity của app
  registry {
    server   = azurerm_container_registry.this.login_server
    identity = azurerm_user_assigned_identity.app[each.key].id
  }

  ingress {
    # "external" trong environment nội bộ = truy cập được từ VNet, không ra Internet
    external_enabled           = true
    target_port                = local.app_config[each.key].target_port
    allow_insecure_connections = false

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = local.app_config[each.key].min_replicas
    max_replicas = local.app_config[each.key].max_replicas

    container {
      name   = each.key
      image  = local.app_config[each.key].image
      cpu    = local.app_config[each.key].cpu
      memory = local.app_config[each.key].memory

      # Dùng với DefaultAzureCredential / ManagedIdentityCredential trong code
      env {
        name  = "AZURE_CLIENT_ID"
        value = azurerm_user_assigned_identity.app[each.key].client_id
      }
      env {
        name  = "AZURE_TENANT_ID"
        value = local.tenant_id
      }
      env {
        name  = "REDIS_HOST"
        value = azurerm_managed_redis.this.hostname
      }
      env {
        name  = "REDIS_PORT"
        value = tostring(azurerm_managed_redis.this.default_database[0].port)
      }
      env {
        name  = "KEY_VAULT_URI"
        value = azurerm_key_vault.this.vault_uri
      }
    }
  }

  depends_on = [azurerm_role_assignment.app_acr_pull]

  lifecycle {
    # Image được cập nhật qua CI/CD; Terraform không ghi đè lại image cũ
    ignore_changes = [template[0].container[0].image]
  }
}
