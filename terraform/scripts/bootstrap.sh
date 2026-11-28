#!/usr/bin/env bash
# Chuẩn bị lần đầu: hỏi tên, tạo nơi lưu Terraform state trên Azure,
# rồi sinh ra backend.tf và terraform.tfvars. Chạy lại nhiều lần vẫn an toàn.
set -euo pipefail
cd "$(dirname "$0")/.."

info() { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die() {
  printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2
  exit 1
}

# ask TÊN_BIẾN "Câu hỏi" "mặc định" "regex kiểm tra (tuỳ chọn)"
ask() {
  local var=$1 prompt=$2 default=${3:-} pattern=${4:-} value
  while true; do
    if [ -n "$default" ]; then
      read -r -p "$prompt [$default]: " value
    else
      read -r -p "$prompt: " value
    fi
    value=${value:-$default}
    if [ -z "$value" ]; then
      warn "Không được để trống."
    elif [ -n "$pattern" ] && ! [[ $value =~ $pattern ]]; then
      warn "Giá trị không hợp lệ, thử lại."
    else
      break
    fi
  done
  printf -v "$var" '%s' "$value"
}

# ---------- 1. Kiểm tra công cụ ----------
command -v az >/dev/null 2>&1 || die "Chưa cài Azure CLI (az)."
command -v terraform >/dev/null 2>&1 || die "Chưa cài Terraform (cần >= 1.11)."

if ! az account show >/dev/null 2>&1; then
  info "Bạn chưa đăng nhập Azure, đang mở đăng nhập..."
  az login >/dev/null
fi

current_sub=$(az account show --query id -o tsv)
current_sub_name=$(az account show --query name -o tsv)

# ---------- 2. Hỏi thông tin ----------
info "Nhập thông tin (Enter để dùng giá trị trong ngoặc vuông)"
echo "Subscription đang chọn: $current_sub_name"

uuid_re='^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$'
prefix_re='^[a-z][a-z0-9-]{1,18}[a-z0-9]$'
sa_re='^[a-z0-9]{3,24}$'
apim_re='^(Developer|Premium)_[0-9]+$'
email_re='^[^@ ]+@[^@ ]+\.[^@ ]+$'

ask SUBSCRIPTION_ID "Subscription ID" "$current_sub" "$uuid_re"
echo "Prefix dùng để đặt tên mọi resource (chữ thường, số, gạch ngang; 3-20 ký tự)."
echo "Tên APIM và Redis ghép từ prefix và phải duy nhất toàn Azure, vd: tencongty-prod"
ask PREFIX "Prefix" "" "$prefix_re"
ask LOCATION "Region" "southeastasia"
ask APIM_PUBLISHER_NAME "Tên công ty (publisher của APIM)" ""
ask APIM_PUBLISHER_EMAIL "Email nhận thông báo từ APIM" "" "$email_re"
echo "SKU của APIM: Developer_1 (rẻ, không SLA) hoặc Premium_1 (prod, có SLA, đắt)."
ask APIM_SKU "APIM SKU" "Developer_1" "$apim_re"
ask REDIS_SKU "Redis SKU" "Balanced_B0"

default_sa="$(printf '%s' "$PREFIX" | tr -d '-' | cut -c1-17)tfstate"
ask STATE_RG "Resource group chứa Terraform state" "rg-tfstate"
ask STATE_SA "Tên storage account chứa state (chữ thường + số, 3-24 ký tự)" "$default_sa" "$sa_re"

# ---------- 3. Tạo nơi lưu state ----------
info "Chọn subscription $SUBSCRIPTION_ID"
az account set --subscription "$SUBSCRIPTION_ID"

if [ "$(az provider show -n Microsoft.Storage --query registrationState -o tsv 2>/dev/null)" != "Registered" ]; then
  info "Đăng ký dịch vụ Microsoft.Storage cho subscription (1-2 phút)"
  az provider register --namespace Microsoft.Storage --wait
fi

info "Tạo resource group $STATE_RG"
az group create -n "$STATE_RG" -l "$LOCATION" -o none

if az storage account show -n "$STATE_SA" -g "$STATE_RG" -o none 2>/dev/null; then
  info "Storage account $STATE_SA đã có sẵn trong $STATE_RG, dùng lại"
else
  while [ "$(az storage account check-name --name "$STATE_SA" --query nameAvailable -o tsv)" != "true" ]; do
    warn "Tên '$STATE_SA' đã có người khác trên Azure dùng."
    ask STATE_SA "Nhập tên storage account khác" "" "$sa_re"
  done
  info "Tạo storage account $STATE_SA"
  az storage account create -n "$STATE_SA" -g "$STATE_RG" -l "$LOCATION" \
    --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false -o none
fi

# Giữ lại các phiên bản cũ của file state, phòng khi cần khôi phục
az storage account blob-service-properties update -n "$STATE_SA" -g "$STATE_RG" \
  --enable-versioning true -o none || warn "Không bật được versioning, bỏ qua."

info "Cấp quyền Storage Blob Data Contributor cho tài khoản của bạn"
sa_id=$(az storage account show -n "$STATE_SA" -g "$STATE_RG" --query id -o tsv)
if me=$(az ad signed-in-user show --query id -o tsv 2>/dev/null) && [ -n "$me" ]; then
  az role assignment create --assignee-object-id "$me" --assignee-principal-type User \
    --role "Storage Blob Data Contributor" --scope "$sa_id" -o none 2>/dev/null ||
    warn "Không tự cấp được quyền (cần Owner/User Access Administrator). Nhờ admin cấp role này trên storage $STATE_SA."
else
  warn "Không xác định được tài khoản đang đăng nhập; hãy tự cấp role Storage Blob Data Contributor trên storage $STATE_SA."
fi

info "Tạo container tfstate (có thể phải chờ quyền có hiệu lực)"
created=false
for attempt in 1 2 3 4 5 6 7 8 9 10; do
  if az storage container create -n tfstate --account-name "$STATE_SA" --auth-mode login -o none 2>/dev/null; then
    created=true
    break
  fi
  echo "  chưa được, thử lại sau 15 giây ($attempt/10)..."
  sleep 15
done
[ "$created" = true ] || die "Không tạo được container. Kiểm tra role Storage Blob Data Contributor rồi chạy lại 'make setup'."

# ---------- 4. Sinh file Terraform ----------
info "Ghi backend.tf"
cat >backend.tf <<TF
# File này do 'make setup' sinh ra: Terraform state được lưu trên Azure Storage.
terraform {
  backend "azurerm" {
    resource_group_name  = "$STATE_RG"
    storage_account_name = "$STATE_SA"
    container_name       = "tfstate"
    key                  = "$PREFIX.tfstate"
    use_azuread_auth     = true
  }
}
TF

write_tfvars=true
if [ -f terraform.tfvars ]; then
  ask overwrite "terraform.tfvars đã tồn tại. Ghi đè? (y/n)" "n" '^[yYnN]$'
  case "$overwrite" in y | Y) ;; *) write_tfvars=false ;; esac
fi
if [ "$write_tfvars" = true ]; then
  info "Ghi terraform.tfvars"
  cat >terraform.tfvars <<TF
# File này do 'make setup' sinh ra, có thể sửa tay.
subscription_id      = "$SUBSCRIPTION_ID"
prefix               = "$PREFIX"
location             = "$LOCATION"
apim_publisher_name  = "$APIM_PUBLISHER_NAME"
apim_publisher_email = "$APIM_PUBLISHER_EMAIL"
apim_sku_name        = "$APIM_SKU"
redis_sku_name       = "$REDIS_SKU"

services = ["user", "product"]

# Image và cổng của từng app (bỏ trống = image mẫu của Microsoft, cổng 80)
# service_config = {
#   user    = { image = "myacr.azurecr.io/user:1.0.0", target_port = 8080 }
#   product = { image = "myacr.azurecr.io/product:1.0.0", target_port = 8080 }
# }

# Repo GitHub chứa code (bắt buộc để deploy web API bằng GitHub Actions)
# github_repository = "owner/repo"

# Ngôn ngữ của Function App (mặc định .NET isolated 10.0)
# function_runtime_name    = "dotnet-isolated"
# function_runtime_version = "8.0"

# IP được phép truy cập Key Vault từ Internet để nhập secret (để trống = chỉ trong VNet)
# key_vault_allowed_ips = ["203.0.113.10"]
TF
fi

info "Xong phần chuẩn bị. Các bước tiếp theo:"
echo "  make plan     # xem Terraform sẽ tạo những gì"
echo "  make apply    # tạo hạ tầng (APIM mất 30-60 phút)"
