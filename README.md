# Project

```
.github/workflows/
  deploy-functions.yml   Deploy Function App (bước deploy chạy trên runner trong VNet)
  deploy-webapis.yml     Build image + deploy 2 web API (chạy trên máy của GitHub)
  deploy-apim.yml        Khai API trên APIM trỏ tới 2 web API và Function App
apim/
  <api>.openapi.yaml     Các đường dẫn của từng API (users, products, orders)
  policies/global.xml    Policy cho mọi API (kiểm tra token đặt ở đây)
  policies/<api>.xml     Policy riêng của từng API
src/
  functions/             Function App mẫu (.NET 10 isolated): GET /api/orders
  webapis/
    user/                Web API mẫu: GET /users, /users/{id}
    product/             Web API mẫu: GET /products, /products/{id}
terraform/               Hạ tầng Azure (xem terraform/README.md)
```

Dữ liệu trong các app mẫu đều viết cứng trong code.

## Thiết lập lần đầu

Các lệnh `make` chạy trong thư mục `terraform/`.

1. **Khai repo GitHub** trong `terraform/terraform.tfvars`:

   ```hcl
   github_repository = "<owner>/<repo>"
   ```

2. **Dựng hạ tầng**:

   ```bash
   make providers
   make init
   make plan
   make apply
   ```

3. **Cho GitHub đăng nhập Azure** (dùng cho web API):

   ```bash
   make github-vars REPO=<owner>/<repo>
   ```

4. **Đăng ký runner trong VNet** (dùng cho Function App). Lấy token tại GitHub: repo > Settings > Actions > Runners > New self-hosted runner.

   ```bash
   make runner-register REPO=<owner>/<repo> TOKEN=<token>
   ```

5. **Push code lên nhánh `main`**. Ba workflow tự chạy; theo dõi ở tab Actions của repo.

6. **Gọi thử qua APIM** từ máy bạn:

   ```bash
   make api-test
   ```

## Tên resource trong workflow

Ba file workflow đang ghi sẵn tên theo prefix `pg-cvquill`. Nếu đổi prefix, sửa phần `env` ở đầu mỗi file.

## Chạy thử ở máy

```bash
# Web API
cd src/webapis/user && dotnet run

# Function App (cần Azure Functions Core Tools và Azurite)
cd src/functions && func start
```

## Gọi API từ bên ngoài

Các app chỉ truy cập được trong VNet; bên ngoài gọi qua APIM. Toàn bộ cấu hình bên trong APIM nằm ở thư mục `apim/` và được workflow `deploy-apim.yml` đẩy lên. Bật kiểm tra token Entra ID bằng cách bỏ chú thích khối `validate-azure-ad-token` trong `apim/policies/global.xml`.

| Đường dẫn công khai | Đi tới |
| --- | --- |
| `https://<apim>/users`, `/users/{id}` | Container app `user` |
| `https://<apim>/products`, `/products/{id}` | Container app `product` |
| `https://<apim>/orders`, `/orders/{id}` | Function App |

Thêm hoặc sửa endpoint: sửa file trong `apim/` rồi push; workflow `deploy-apim.yml` sẽ cập nhật APIM. Thêm một API mới: thêm `apim/<tên>.openapi.yaml`, tuỳ chọn `apim/policies/<tên>.xml`, và một dòng `import_api` trong workflow.

Gọi tay:

```bash
curl -H "X-Api-Key: <subscription-key>" https://<apim>/users
curl "https://<apim>/users?api-key=<subscription-key>"
```

Mọi API yêu cầu subscription key của APIM. Tên header và query parameter đặt ở phần `env` của `deploy-apim.yml`. Tạo key cho từng bên gọi tại Portal: APIM > Subscriptions > Add subscription.

Khi đã bật kiểm tra token, thêm header `Authorization: Bearer <token>`; lấy token bằng `az account get-access-token --scope "$(terraform output -raw entra_api_scope)"` trong thư mục `terraform/`.