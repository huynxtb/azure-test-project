# Danh tính để GitHub Actions (máy của GitHub) đăng nhập Azure bằng OIDC,
# không cần lưu mật khẩu hay secret nào trên GitHub.
# Dùng cho việc build + deploy các web API lên Container Apps.
resource "azurerm_user_assigned_identity" "github" {
  name                = "id-${var.prefix}-github"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tags                = var.tags
}

# Chỉ workflow chạy trên đúng repo + nhánh này mới đăng nhập được
resource "azurerm_federated_identity_credential" "github" {
  count = var.github_repository == "" ? 0 : 1

  name                      = "github-${var.github_branch}"
  user_assigned_identity_id = azurerm_user_assigned_identity.github.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = "https://token.actions.githubusercontent.com"
  subject                   = "repo:${var.github_repository}:ref:refs/heads/${var.github_branch}"
}

# Đẩy image lên registry
resource "azurerm_role_assignment" "github_acr_push" {
  scope                = azurerm_container_registry.this.id
  role_definition_name = "AcrPush"
  principal_id         = azurerm_user_assigned_identity.github.principal_id
  principal_type       = "ServicePrincipal"
}

# Cập nhật image cho từng container app (và chỉ các app này)
resource "azurerm_role_assignment" "github_app_deploy" {
  for_each = var.services

  scope                = azurerm_container_app.app[each.key].id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.github.principal_id
  principal_type       = "ServicePrincipal"
}

# Cần để cập nhật app đang gắn managed identity
resource "azurerm_role_assignment" "github_app_identity" {
  for_each = var.services

  scope                = azurerm_user_assigned_identity.app[each.key].id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_user_assigned_identity.github.principal_id
  principal_type       = "ServicePrincipal"
}

# Khai báo / cập nhật API trên APIM (workflow deploy-apim.yml)
resource "azurerm_role_assignment" "github_apim" {
  scope                = azurerm_api_management.this.id
  role_definition_name = "API Management Service Contributor"
  principal_id         = azurerm_user_assigned_identity.github.principal_id
  principal_type       = "ServicePrincipal"
}

# Đọc địa chỉ của Function App để đặt làm backend trên APIM
resource "azurerm_role_assignment" "github_function_reader" {
  scope                = azurerm_function_app_flex_consumption.this.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.github.principal_id
  principal_type       = "ServicePrincipal"
}
