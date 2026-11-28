SHELL := /bin/bash
.DEFAULT_GOAL := help

TF   ?= terraform
PLAN := tfplan

.PHONY: help login sub setup init fmt validate plan apply output destroy clean check-setup runner-register runner-status providers github-vars api-test

help: ## Liệt kê các lệnh
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  make %-16s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

login: ## Đăng nhập Azure
	az login

sub: ## Xem subscription đang chọn (tên + ID) và danh sách subscription
	@echo "Đang chọn:"
	@echo "  Tên: $$(az account show --query name -o tsv)"
	@echo "  ID:  $$(az account show --query id -o tsv)"
	@echo ""
	@echo "Tất cả subscription của tài khoản:"
	@az account list --query "[].[id, name]" -o tsv | awk -F'\t' '{printf "  %s  %s\n", $$1, $$2}'

providers: ## Bật các dịch vụ Azure khai báo trong providers.tf (sửa lỗi MissingSubscriptionRegistration)
	@list=$$(grep -oE '"Microsoft\.[A-Za-z]+"' providers.tf | tr -d '"' | sort -u); \
	test -n "$$list" || { echo "Không tìm thấy dịch vụ nào trong providers.tf"; exit 1; }; \
	for ns in $$list; do \
	  echo "Đăng ký $$ns..."; \
	  az provider register --namespace $$ns --wait || exit 1; \
	done
	@echo "Xong."

setup: ## Lần đầu: hỏi tên, tạo storage lưu state, sinh backend.tf + terraform.tfvars
	@bash scripts/bootstrap.sh

check-setup:
	@test -f backend.tf -a -f terraform.tfvars || { echo "Chưa có backend.tf / terraform.tfvars. Chạy 'make setup' trước."; exit 1; }

init: check-setup ## Khởi tạo Terraform (tải provider, kết nối state)
	$(TF) init

.terraform: | check-setup
	$(TF) init

fmt: ## Định dạng lại các file .tf
	$(TF) fmt

validate: .terraform ## Kiểm tra cú pháp và cấu hình
	$(TF) validate

plan: .terraform ## Xem trước thay đổi, lưu vào file tfplan
	$(TF) validate
	$(TF) plan -out=$(PLAN)

apply: ## Áp dụng đúng bản plan vừa xem
	@test -f $(PLAN) || { echo "Chưa có bản plan. Chạy 'make plan' và đọc kết quả trước."; exit 1; }
	$(TF) apply $(PLAN)
	@rm -f $(PLAN)

output: ## In thông tin sau khi tạo (URL APIM, Redis, Entra ID...)
	$(TF) output

runner-register: ## Đăng ký runner với GitHub: make runner-register REPO=owner/repo TOKEN=xxx
	@test -n "$(REPO)" -a -n "$(TOKEN)" || { echo "Dùng: make runner-register REPO=owner/repo TOKEN=<registration token>"; echo "Lấy token tại GitHub: repo > Settings > Actions > Runners > New self-hosted runner"; exit 1; }
	@az vm run-command invoke \
	  --resource-group "$$($(TF) output -raw resource_group_name)" \
	  --name "$$($(TF) output -raw runner_vm_name)" \
	  --command-id RunShellScript \
	  --scripts 'test -f /var/lib/cloud/runner-ready || { echo "VM chua cai xong, doi vai phut roi thu lai."; exit 1; }; /usr/local/bin/register-runner.sh "$$1" "$$2"' \
	  --parameters "https://github.com/$(REPO)" "$(TOKEN)" \
	  --query "value[0].message" -o tsv

runner-status: ## Xem runner trên VM có đang chạy không
	@az vm run-command invoke \
	  --resource-group "$$($(TF) output -raw resource_group_name)" \
	  --name "$$($(TF) output -raw runner_vm_name)" \
	  --command-id RunShellScript \
	  --scripts 'cd /opt/actions-runner && ./svc.sh status 2>&1 | head -15' \
	  --query "value[0].message" -o tsv

github-vars: ## Đặt biến đăng nhập Azure cho repo GitHub (cần gh CLI): make github-vars REPO=owner/repo
	@test -n "$(REPO)" || { echo "Dùng: make github-vars REPO=owner/repo"; exit 1; }
	@command -v gh >/dev/null 2>&1 || { echo "Chưa cài GitHub CLI (brew install gh; gh auth login). Hoặc đặt tay 3 biến theo README."; exit 1; }
	gh variable set AZURE_CLIENT_ID --repo "$(REPO)" --body "$$($(TF) output -raw github_client_id)"
	gh variable set AZURE_TENANT_ID --repo "$(REPO)" --body "$$($(TF) output -raw entra_tenant_id)"
	gh variable set AZURE_SUBSCRIPTION_ID --repo "$(REPO)" --body "$$($(TF) output -raw subscription_id)"
	gh variable set ENTRA_API_CLIENT_ID --repo "$(REPO)" --body "$$($(TF) output -raw entra_api_client_id)"

# Tên header chứa subscription key; phải khớp SUBSCRIPTION_HEADER_NAME trong deploy-apim.yml
API_KEY_HEADER ?= X-Api-Key

api-test: ## Gọi thử /users, /products, /orders qua APIM bằng subscription key có sẵn của APIM
	@URL="$$($(TF) output -raw apim_gateway_url)"; NAME="$${URL#https://}"; NAME="$${NAME%%.*}"; \
	ID="/subscriptions/$$($(TF) output -raw subscription_id)/resourceGroups/$$($(TF) output -raw resource_group_name)/providers/Microsoft.ApiManagement/service/$$NAME"; \
	KEY="$$(az rest --method post --url "https://management.azure.com$$ID/subscriptions/master/listSecrets?api-version=2022-08-01" --query primaryKey -o tsv)" || exit 1; \
	TOKEN="$$(az account get-access-token --scope "$$($(TF) output -raw entra_api_scope)" --query accessToken -o tsv 2>/dev/null)" || TOKEN=""; \
	for p in users products orders; do \
	  echo "== GET $$URL/$$p"; \
	  curl -sS -m 60 -w '\nHTTP %{http_code}\n\n' -H "$(API_KEY_HEADER): $$KEY" $${TOKEN:+-H "Authorization: Bearer $$TOKEN"} "$$URL/$$p"; \
	done

destroy: check-setup ## XOÁ toàn bộ hạ tầng do Terraform tạo (có hỏi xác nhận)
	$(TF) destroy

clean: ## Xoá file tạm ở máy (không đụng tới Azure)
	rm -rf .terraform $(PLAN)
