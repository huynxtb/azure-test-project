# App registration đại diện cho API (user + product).
# Client lấy token cho scope  api://<client_id>/access_as_user  (delegated)
# hoặc  api://<client_id>/.default  (client credentials, cần app role Api.Access).
resource "azuread_application" "api" {
  display_name     = "${var.prefix}-api"
  sign_in_audience = "AzureADMyOrg"

  api {
    requested_access_token_version = 2

    oauth2_permission_scope {
      id                         = local.api_scope_id
      value                      = "access_as_user"
      type                       = "User"
      admin_consent_display_name = "Access ${var.prefix} API"
      admin_consent_description  = "Cho phép ứng dụng gọi API thay mặt người dùng đã đăng nhập."
      user_consent_display_name  = "Access ${var.prefix} API"
      user_consent_description   = "Cho phép ứng dụng gọi API thay mặt bạn."
    }
  }

  app_role {
    id                   = uuidv5("url", "${var.prefix}/role/Api.Access")
    value                = "Api.Access"
    allowed_member_types = ["Application"]
    display_name         = "Api.Access"
    description          = "Cho phép ứng dụng daemon/service gọi API."
  }
}

resource "azuread_application_identifier_uri" "api" {
  application_id = azuread_application.api.id
  identifier_uri = "api://${azuread_application.api.client_id}"
}

resource "azuread_service_principal" "api" {
  client_id = azuread_application.api.client_id
}

# Cho phép Azure CLI xin token cho API này, để thử API từ máy quản trị
# bằng 'make api-test'. Chỉ người dùng trong tenant của bạn đăng nhập được.
resource "azuread_application_pre_authorized" "azure_cli" {
  count = var.allow_azure_cli_test_tokens ? 1 : 0

  application_id       = azuread_application.api.id
  authorized_client_id = "04b07795-8ddb-461a-bbee-02f9e1bf7b46" # Azure CLI
  permission_ids       = [local.api_scope_id]
}

locals {
  api_scope_id  = uuidv5("url", "${var.prefix}/scope/access_as_user")
  tenant_id     = data.azurerm_client_config.current.tenant_id
  api_client_id = azuread_application.api.client_id
}