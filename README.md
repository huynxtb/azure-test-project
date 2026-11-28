# Project

```
.github/workflows/
  deploy-functions.yml   Deploy Function App (bước deploy chạy trên runner trong VNet)
  deploy-webapis.yml     Build image + deploy 2 web API (chạy trên máy của GitHub)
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

5. **Push code lên nhánh `main`**. Hai workflow tự chạy; theo dõi ở tab Actions của repo.

## Tên resource trong workflow

Hai file workflow đang ghi sẵn tên theo prefix `pg-cvquill`. Nếu đổi prefix, sửa phần `env` ở đầu mỗi file.

## Chạy thử ở máy

```bash
# Web API
cd src/webapis/user && dotnet run

# Function App (cần Azure Functions Core Tools và Azurite)
cd src/functions && func start
```

## Gọi API từ bên ngoài

Các app chỉ truy cập được trong VNet. Để gọi từ Internet, khai API trên APIM với backend là URL trong `make output` (mục `container_apps` và `function_app`); mọi request qua APIM phải kèm token Entra ID.
