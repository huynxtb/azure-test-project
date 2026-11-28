# App registration đại diện cho API (user + product).
# Client lấy token cho scope  api://<client_id>/access_as_user  (delegated)
# hoặc  api://<client_id>/.default  (client credentials, cần app role Api.Access).
resource "azuread_application" "api" {
  display_name     = "${var.prefix}-api"
  sign_in_audience = "AzureADMyOrg"

  api {
    requested_access_token_version = 2

    oauth2_permission_scope {
      id                         = uuidv5("url", "${var.prefix}/scope/access_as_user")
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

locals {
  tenant_id     = data.azurerm_client_config.current.tenant_id
  api_client_id = azuread_application.api.client_id
  api_audiences = [local.api_client_id, "api://${local.api_client_id}"]
}
