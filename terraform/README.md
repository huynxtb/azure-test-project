# Azure private stack

Terraform dựng hạ tầng nền cho hai service `user` và `product` trên Azure. Hai container app được tạo sẵn với image mẫu; đội dev cập nhật image thật và tự khai API trên APIM.

## Hạ tầng được tạo

| Thành phần | Mô tả | Truy cập |
| --- | --- | --- |
| API Management | Điểm vào duy nhất của hệ thống, có policy toàn cục bắt buộc token Entra ID | Công khai (Internet) |
| Container Apps environment | Phần nền chứa các container app | Chỉ trong VNet |
| Container app `user`, `product` | Tạo sẵn với image mẫu, đã gắn identity và biến môi trường | Chỉ trong VNet (APIM gọi vào) |
| Function App | Gói Flex Consumption, kèm storage riêng và Application Insights; code do đội dev deploy | Chỉ qua private endpoint (APIM gọi vào) |
| GitHub Actions runner | VM trong VNet (không IP public, ra Internet qua NAT Gateway) để deploy code lên Function App | Không nhận kết nối từ ngoài |
| Container Registry | Chứa image của các web API; đăng nhập bằng Entra ID, không có tài khoản admin | Endpoint công khai, bắt buộc xác thực |
| Azure Managed Redis | Tắt access key, đăng nhập bằng Entra ID (managed identity) | Chỉ qua private endpoint |
| Key Vault | Nơi cất bí mật của app; phân quyền bằng Entra ID | Chỉ qua private endpoint (có thể mở cho IP chỉ định) |
| Managed identity | Một cái cho mỗi service, đã có quyền vào Redis và quyền đọc secret trong Key Vault | — |
| Entra ID app registration | Đại diện cho API; client xin token cho app này | — |
| VNet, subnet, NSG, private DNS | Mạng riêng nối các thành phần trên | — |

## Yêu cầu

- Terraform >= 1.11, Azure CLI, `make`, `bash`.
- Sau khi cập nhật bộ code có thêm provider mới, chạy `make init` trước `make plan`.
- Quyền **Owner** trên subscription (hoặc Contributor kèm User Access Administrator), vì Terraform có cấp role trên Key Vault.
- Quyền tạo app registration trong Entra ID (ví dụ role Application Developer).
- `make setup` cũng cần quyền trên để tự cấp role trên storage lưu state. Nếu không có, nhờ admin cấp role `Storage Blob Data Contributor` trên storage account đó cho bạn rồi chạy lại `make setup`.

## Chạy lần đầu

```bash
make setup    # hỏi tên, tạo storage lưu state, sinh backend.tf + terraform.tfvars
make plan     # xem Terraform sẽ tạo những gì
make apply    # tạo hạ tầng
make output   # lấy thông tin chuyển cho đội dev
```

`make setup` sẽ hỏi lần lượt:

| Câu hỏi | Ghi chú |
| --- | --- |
| Subscription ID | Mặc định là subscription đang chọn trong Azure CLI |
| Prefix | Ghép vào tên mọi resource. Phải đủ riêng vì tên APIM và Redis là duy nhất toàn Azure, ví dụ `tencongty-prod` |
| Region | Mặc định `southeastasia` |
| Tên công ty, email | Thông tin publisher của APIM |
| APIM SKU | `Developer_1` (rẻ, không SLA) hoặc `Premium_1` (có SLA cho prod, đắt) |
| Redis SKU | Mặc định `Balanced_B0` (nhỏ nhất) |
| Resource group và storage account chứa state | Tên storage phải duy nhất toàn Azure; nếu trùng, script sẽ hỏi lại tên khác |

Chạy lại `make setup` nhiều lần vẫn an toàn: thứ gì đã có thì dùng lại.

Lưu ý khi apply:

- Luôn đọc kết quả `make plan` trước. Lần đầu chỉ nên có resource được tạo mới.
- APIM mất khoảng 30–60 phút để tạo, đừng ngắt giữa chừng.

## Các lệnh

| Lệnh | Tác dụng |
| --- | --- |
| `make help` | Liệt kê các lệnh |
| `make login` | Đăng nhập Azure |
| `make sub` | Xem subscription đang chọn (tên + ID) và danh sách subscription |
| `make providers` | Bật các dịch vụ Azure khai báo trong `providers.tf` |
| `make setup` | Chuẩn bị lần đầu (xem trên) |
| `make init` | Khởi tạo Terraform, kết nối state |
| `make validate` | Kiểm tra cấu hình |
| `make plan` | Xem trước thay đổi, lưu vào file `tfplan` |
| `make apply` | Áp dụng đúng bản plan vừa xem |
| `make output` | In URL APIM, endpoint Redis, thông tin Entra ID |
| `make fmt` | Định dạng file `.tf` |
| `make runner-register` | Đăng ký VM runner với một repo GitHub |
| `make runner-status` | Xem runner có đang chạy không |
| `make github-vars` | Đặt 3 biến đăng nhập Azure cho repo GitHub (cần `gh` CLI) |
| `make destroy` | Xoá toàn bộ hạ tầng do Terraform tạo (có hỏi xác nhận) |
| `make clean` | Xoá file tạm ở máy, không đụng tới Azure |

## Các file

| File | Nội dung |
| --- | --- |
| `providers.tf`, `variables.tf`, `outputs.tf` | Khai báo provider, biến đầu vào, kết quả đầu ra |
| `network.tf` | Resource group, VNet, subnet, NSG |
| `container_apps.tf` | Container Apps environment, DNS riêng, managed identity, container app |
| `redis.tf` | Azure Managed Redis, private endpoint, quyền truy cập |
| `functions.tf` | Function App, storage, identity, private endpoint |
| `cicd.tf` | VM runner cho GitHub Actions, NAT Gateway, quyền deploy Function App |
| `acr.tf` | Container Registry và quyền kéo image cho container app |
| `github.tf` | Danh tính để GitHub Actions đăng nhập Azure bằng OIDC, quyền deploy web API |
| `keyvault.tf` | Key Vault, private endpoint, phân quyền đọc secret |
| `apim.tf` | API Management và policy Entra ID toàn cục |
| `entra.tf` | App registration cho API |
| `scripts/bootstrap.sh` | Script mà `make setup` gọi |
| `scripts/runner-cloud-init.yaml` | Cài đặt ban đầu cho VM runner |
| `backend.tf`, `terraform.tfvars` | Do `make setup` sinh ra; có thể sửa tay |

## Thông tin cho đội dev

Sau khi apply, `make output` trả về mọi thứ đội dev cần.

**Cập nhật container app**

- Hai app `ca-<prefix>-user` và `ca-<prefix>-product` được tạo với image mẫu. Image thật do workflow `deploy-webapis.yml` build, đẩy lên Container Registry và cập nhật vào app; Terraform không ghi đè lại image.
- App nhận request ở cổng 80. Muốn đổi cổng, CPU, RAM hay số replica thì khai trong `service_config` ở `terraform.tfvars` rồi apply.
- App có sẵn các biến môi trường `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `REDIS_HOST`, `REDIS_PORT`, `KEY_VAULT_URI`.
- Kết nối Redis bằng token Entra ID của identity gắn trên app, không dùng access key.

**Deploy code lên Function App**

- Dùng GitHub Actions, xem mục "CI/CD cho Function App" bên dưới.
- Tên app và backend URL ở output `function_app`. Phiên bản .NET đặt bằng `function_runtime_version` trong `terraform.tfvars`, phải khớp với `TargetFramework` của project.
- App có sẵn các biến `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `REDIS_HOST`, `REDIS_PORT`, `KEY_VAULT_URI`; identity của nó đã có quyền vào Redis và đọc secret trong Key Vault.
- Để gọi từ bên ngoài, khai một API trên APIM với backend là URL của Function App.

**Đọc secret từ Key Vault**

- Địa chỉ vault ở output `key_vault_uri`. App đọc secret bằng managed identity của mình (chỉ có quyền đọc).
- Container Apps có thể tham chiếu thẳng secret trong Key Vault khi khai báo secret của app, không cần sửa code.

**Khai API trên APIM**

- Backend URL của từng service có trong output `container_apps`.
- Giữ thẻ `<base />` trong policy của API để thừa hưởng phần kiểm tra token.

**Gọi API từ client**

- Xin token Entra ID với scope ở output `entra_api_scope` (hoặc `api://<client_id>/.default` cho client credentials).
- Gửi kèm header `Authorization: Bearer <token>` tới URL ở output `apim_gateway_url`.

## CI/CD cho Function App

Function App không mở ra Internet, nên bước deploy chạy trên một runner tự host đặt trong VNet. Runner đăng nhập Azure bằng managed identity của VM, không cần lưu secret nào trên GitHub.

Thiết lập một lần:

1. Sau khi `make apply` xong, chờ khoảng 5 phút để VM cài xong công cụ.
2. Trên GitHub, mở repo chứa code function: **Settings > Actions > Runners > New self-hosted runner**. Chép giá trị sau `--token` trong lệnh `./config.sh` hiển thị ở đó (token chỉ dùng được trong 1 giờ).
3. Đăng ký runner:

   ```bash
   make runner-register REPO=<owner>/<repo> TOKEN=<token>
   ```

4. Kiểm tra: runner xuất hiện ở trang Runners của repo với trạng thái Idle và nhãn `azure-vnet` (hoặc chạy `make runner-status`).
5. Workflow `.github/workflows/deploy-functions.yml` ở gốc repo sẽ dùng runner này cho bước deploy.

Từ đó mỗi lần push thay đổi trong `src/functions` lên nhánh `main`, workflow sẽ build trên máy của GitHub rồi deploy qua runner trong VNet.

Lưu ý:

- Chỉ dùng runner tự host với repo **private**. Với repo public, người lạ có thể mở pull request để chạy code trên máy trong mạng riêng của bạn.
- Runner chỉ có quyền deploy lên đúng Function App này.
- Muốn dùng runner cho cả tổ chức thay vì một repo: `REPO=<tên-org>` và lấy token ở phần Runners của organization.

## CI/CD cho web API

Hai web API deploy bằng máy của GitHub, không cần runner tự host. GitHub đăng nhập Azure bằng OIDC nên không có secret nào phải lưu.

Thiết lập một lần:

1. Khai repo trong `terraform.tfvars` rồi `make plan`, `make apply`:

   ```hcl
   github_repository = "<owner>/<repo>"
   ```

2. Đặt 3 biến cho repo (cần GitHub CLI: `brew install gh`, `gh auth login`):

   ```bash
   make github-vars REPO=<owner>/<repo>
   ```

   Hoặc đặt tay tại **Settings > Secrets and variables > Actions > Variables**: `AZURE_CLIENT_ID` (output `github_client_id`), `AZURE_TENANT_ID` (output `entra_tenant_id`), `AZURE_SUBSCRIPTION_ID` (output `subscription_id`).

Từ đó mỗi lần push thay đổi trong `src/webapis` lên nhánh `main`, workflow `deploy-webapis.yml` sẽ build image, đẩy lên Container Registry và cập nhật container app.

GitHub chỉ đăng nhập được từ đúng repo và nhánh đã khai (`github_branch`, mặc định `main`), và chỉ có quyền đẩy image cùng cập nhật hai container app.

## Nhập secret vào Key Vault

Key Vault mặc định chỉ truy cập được từ trong VNet. Để nhập secret từ máy của bạn:

1. Thêm IP public của bạn vào `terraform.tfvars`:

   ```hcl
   key_vault_allowed_ips = ["<ip-public-của-bạn>"]
   ```

2. Chạy `make plan` rồi `make apply`.
3. Tạo secret (người chạy Terraform đã được cấp role Key Vault Secrets Officer):

   ```bash
   az keyvault secret set --vault-name <key_vault_name> --name <tên-secret> --value "<giá-trị>"
   ```

Xong việc có thể xoá IP khỏi danh sách và apply lại để đóng vault với Internet.

## Lỗi thường gặp

| Lỗi | Nguyên nhân và cách xử lý |
| --- | --- |
| `MissingSubscriptionRegistration` khi apply | Subscription chưa bật dịch vụ tương ứng. Chạy `make providers` rồi `make plan`, `make apply` lại |
| `SubscriptionNotFound` khi tạo storage | Subscription chưa đăng ký dịch vụ `Microsoft.Storage`. `make setup` tự đăng ký; nếu vẫn lỗi, kiểm tra `az account show` xem đúng subscription và đang `Enabled` |
| `StorageAccountAlreadyTaken` | Tên storage đã có người khác trên Azure dùng. Chọn tên khác |
| `AuthorizationFailed` khi cấp role | Tài khoản không được phép cấp quyền. Nhờ admin cấp `Storage Blob Data Contributor` trên storage account lưu state |
| Không tạo được container `tfstate` | Quyền chưa có hiệu lực hoặc chưa được cấp. Chờ vài phút rồi chạy lại `make setup` |
| `AuthorizationFailed` ở `azurerm_role_assignment` khi apply | Tài khoản chạy Terraform thiếu quyền Owner / User Access Administrator |
| Tên APIM, Redis, Key Vault, Function App hoặc storage đã tồn tại | Prefix chưa đủ riêng. Sửa `prefix` trong `terraform.tfvars` rồi `make plan` lại |

## Xoá hạ tầng

```bash
make destroy
```

Lệnh này không xoá storage lưu state. Nếu muốn xoá cả phần đó, xoá resource group chứa state (mặc định `rg-tfstate`) bằng tay.
