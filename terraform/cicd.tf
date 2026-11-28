# Runner tự host cho GitHub Actions, đặt trong VNet để deploy code lên
# Function App (vốn không mở ra Internet).
#  - VM không có IP public; ra Internet (tới GitHub) qua NAT Gateway
#  - VM đăng nhập Azure bằng managed identity của chính nó, không cần secret
#  - Đăng ký runner với GitHub bằng 'make runner-register' sau khi apply

resource "azurerm_subnet" "runner" {
  name                 = "snet-runner"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [var.subnet_prefixes.runner]
}

# ---------- Đường ra Internet (chỉ chiều ra) ----------
resource "azurerm_public_ip" "runner_nat" {
  name                = "pip-${var.prefix}-runner-nat"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

resource "azurerm_nat_gateway" "runner" {
  name                = "ng-${var.prefix}-runner"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  sku_name            = "Standard"
  tags                = var.tags
}

resource "azurerm_nat_gateway_public_ip_association" "runner" {
  nat_gateway_id       = azurerm_nat_gateway.runner.id
  public_ip_address_id = azurerm_public_ip.runner_nat.id
}

resource "azurerm_subnet_nat_gateway_association" "runner" {
  subnet_id      = azurerm_subnet.runner.id
  nat_gateway_id = azurerm_nat_gateway.runner.id

  depends_on = [azurerm_nat_gateway_public_ip_association.runner]
}

# ---------- VM chạy runner ----------
resource "azurerm_network_interface" "runner" {
  name                = "nic-${var.prefix}-runner"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tags                = var.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.runner.id
    private_ip_address_allocation = "Dynamic"
  }
}

# Azure bắt buộc VM Linux có SSH key. Không ai cần SSH vào máy này
# (quản trị bằng 'az vm run-command'), nên key chỉ nằm trong Terraform state.
resource "tls_private_key" "runner" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "azurerm_linux_virtual_machine" "runner" {
  name                  = "vm-${var.prefix}-runner"
  resource_group_name   = azurerm_resource_group.this.name
  location              = azurerm_resource_group.this.location
  size                  = var.runner_vm_size
  admin_username        = "azureuser"
  network_interface_ids = [azurerm_network_interface.runner.id]
  tags                  = var.tags

  admin_ssh_key {
    username   = "azureuser"
    public_key = tls_private_key.runner.public_key_openssh
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  identity {
    type = "SystemAssigned"
  }

  custom_data = base64encode(file("${path.module}/scripts/runner-cloud-init.yaml"))

  depends_on = [azurerm_subnet_nat_gateway_association.runner]

  lifecycle {
    # Sửa cloud-init không làm tạo lại VM (sẽ mất đăng ký runner)
    ignore_changes = [custom_data]
  }
}

# Runner chỉ được quyền deploy lên đúng Function App này
resource "azurerm_role_assignment" "runner_function_deploy" {
  scope                = azurerm_function_app_flex_consumption.this.id
  role_definition_name = "Website Contributor"
  principal_id         = azurerm_linux_virtual_machine.runner.identity[0].principal_id
  principal_type       = "ServicePrincipal"
}
