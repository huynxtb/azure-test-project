variable "subscription_id" {
  type        = string
  description = "Azure subscription ID."
}

variable "prefix" {
  type        = string
  description = "Tiền tố đặt tên resource. Tên APIM và Redis phải duy nhất toàn cầu, nên chọn prefix đủ riêng (vd: \"acme-dev\")."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,18}[a-z0-9]$", var.prefix))
    error_message = "prefix chỉ gồm chữ thường, số, dấu gạch ngang, dài 3-20 ký tự."
  }
}

variable "location" {
  type    = string
  default = "southeastasia"
}

variable "tags" {
  type    = map(string)
  default = {}
}

# ---------- Network ----------
variable "vnet_address_space" {
  type    = string
  default = "10.10.0.0/16"
}

variable "subnet_prefixes" {
  type = object({
    container_apps    = string # tối thiểu /27 (workload profiles)
    apim              = string
    private_endpoints = string
    functions         = optional(string, "10.10.4.0/26")
    runner            = optional(string, "10.10.5.0/28")
  })
  default = {
    container_apps    = "10.10.0.0/23"
    apim              = "10.10.2.0/27"
    private_endpoints = "10.10.3.0/27"
    functions         = "10.10.4.0/26"
    runner            = "10.10.5.0/28"
  }
}

# ---------- Container Apps ----------
variable "services" {
  type        = set(string)
  default     = ["user", "product"]
  description = "Tên các service sẽ chạy trên Container Apps. Mỗi service được tạo một container app, một managed identity và quyền vào Redis / Key Vault."
}

variable "service_config" {
  description = "Ghi đè cấu hình cho từng service (key là tên service). Bỏ trống thì dùng image mẫu của Microsoft, cổng 80."
  type = map(object({
    image        = optional(string)
    target_port  = optional(number)
    cpu          = optional(number)
    memory       = optional(string)
    min_replicas = optional(number)
    max_replicas = optional(number)
  }))
  default = {}
}

# ---------- Functions ----------
variable "function_runtime_name" {
  type        = string
  default     = "dotnet-isolated"
  description = "Ngôn ngữ của Function App: node, python, dotnet-isolated, java, powershell hoặc custom. Đổi giá trị này sẽ tạo lại Function App."
}

variable "function_runtime_version" {
  type        = string
  default     = "10.0"
  description = "Phiên bản runtime, phải khớp với TargetFramework của project (vd net10.0 -> 10.0). Xem danh sách hiện hành bằng 'az functionapp list-runtimes'."
}

variable "function_maximum_instance_count" {
  type    = number
  default = 40
}

# ---------- CI/CD ----------
variable "github_repository" {
  type        = string
  default     = ""
  description = "Repo GitHub chứa code, dạng owner/repo. Bắt buộc phải đặt thì GitHub Actions mới đăng nhập được Azure để deploy web API."
}

variable "github_branch" {
  type        = string
  default     = "main"
  description = "Nhánh được phép deploy."
}

variable "runner_vm_size" {
  type        = string
  default     = "Standard_B2s"
  description = "Cỡ VM chạy GitHub Actions runner (chỉ làm bước deploy nên không cần lớn)."
}

# ---------- APIM ----------
variable "apim_sku_name" {
  type        = string
  default     = "Developer_1"
  description = "APIM inject vào VNet (External) chỉ hỗ trợ Developer hoặc Premium. Dùng Premium_1 cho production (có SLA)."

  validation {
    condition     = can(regex("^(Developer|Premium)_[0-9]+$", var.apim_sku_name))
    error_message = "apim_sku_name phải là Developer_N hoặc Premium_N."
  }
}

variable "apim_publisher_name" {
  type = string
}

variable "apim_publisher_email" {
  type = string
}

# ---------- Redis ----------
variable "redis_sku_name" {
  type    = string
  default = "Balanced_B0"
}

# ---------- Key Vault ----------
variable "key_vault_allowed_ips" {
  type        = list(string)
  default     = []
  description = "IP public (hoặc CIDR) được phép truy cập Key Vault từ Internet, vd IP văn phòng để quản trị viên nhập secret. Để trống = chỉ truy cập được từ trong VNet."
}

variable "key_vault_purge_protection" {
  type        = bool
  default     = true
  description = "Chống xoá vĩnh viễn Key Vault và secret. Đã bật thì KHÔNG tắt lại được; vault bị xoá sẽ giữ tên trong 90 ngày."
}

# ---------- Entra ID ----------
variable "allowed_client_app_ids" {
  type        = list(string)
  default     = []
  description = "Client ID của các ứng dụng được phép gọi API. Để trống = mọi ứng dụng trong tenant có token hợp lệ cho API này."
}
