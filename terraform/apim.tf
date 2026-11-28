# APIM là điểm vào công khai DUY NHẤT của hệ thống.
# Chế độ External: gateway có IP public (gọi được từ Internet, không cần VPN),
# đồng thời nằm trong VNet nên gọi được các backend private (Container Apps).
# Lưu ý: tạo mới mất khoảng 30-60 phút.
resource "azurerm_public_ip" "apim" {
  name                = "pip-${var.prefix}-apim"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "apim-${var.prefix}"
  tags                = var.tags
}

resource "azurerm_api_management" "this" {
  name                 = "apim-${var.prefix}"
  resource_group_name  = azurerm_resource_group.this.name
  location             = azurerm_resource_group.this.location
  publisher_name       = var.apim_publisher_name
  publisher_email      = var.apim_publisher_email
  sku_name             = var.apim_sku_name
  virtual_network_type = "External"
  public_ip_address_id = azurerm_public_ip.apim.id
  tags                 = var.tags

  virtual_network_configuration {
    subnet_id = azurerm_subnet.apim.id
  }

  identity {
    type = "SystemAssigned"
  }

  depends_on = [
    azurerm_subnet_network_security_group_association.apim,
    azurerm_private_dns_zone_virtual_network_link.container_apps,
  ]
}

# Policy mức toàn cục (All APIs): mọi request vào gateway phải có bearer token
# Entra ID hợp lệ. API do đội dev deploy sẽ tự thừa hưởng qua thẻ <base />.
# Không tạo API / operation / backend nào ở đây.
resource "azurerm_api_management_policy" "entra_auth" {
  api_management_id = azurerm_api_management.this.id

  xml_content = <<-XML
    <policies>
      <inbound>
        <validate-azure-ad-token tenant-id="${local.tenant_id}" header-name="Authorization" failed-validation-httpcode="401" failed-validation-error-message="Unauthorized">
    %{if length(var.allowed_client_app_ids) > 0~}
          <client-application-ids>
    %{for id in var.allowed_client_app_ids~}
            <application-id>${id}</application-id>
    %{endfor~}
          </client-application-ids>
    %{endif~}
          <audiences>
    %{for aud in local.api_audiences~}
            <audience>${aud}</audience>
    %{endfor~}
          </audiences>
        </validate-azure-ad-token>
      </inbound>
      <backend>
        <forward-request />
      </backend>
      <outbound />
      <on-error />
    </policies>
  XML
}
