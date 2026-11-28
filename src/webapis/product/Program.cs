var builder = WebApplication.CreateBuilder(args);
var app = builder.Build();

// Dữ liệu mẫu viết cứng
Product[] products =
[
    new(1, "Ban phim co", 1_200_000),
    new(2, "Chuot khong day", 450_000),
    new(3, "Man hinh 27 inch", 5_900_000),
];

app.MapGet("/", () => new { service = "product", status = "ok" });

app.MapGet("/products", () => products);

app.MapGet("/products/{id:int}", (int id) =>
    products.FirstOrDefault(p => p.Id == id) is { } product
        ? Results.Ok(product)
        : Results.NotFound());

app.Run();

record Product(int Id, string Name, decimal Price);
