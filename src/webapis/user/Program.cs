var builder = WebApplication.CreateBuilder(args);
var app = builder.Build();

// Dữ liệu mẫu viết cứng
User[] users =
[
    new(1, "Nguyen Van An", "an@example.com"),
    new(2, "Tran Thi Binh", "binh@example.com"),
    new(3, "Le Minh Chau", "chau@example.com"),
];

app.MapGet("/", () => new { service = "user", status = "ok" });

app.MapGet("/users", () => users);

app.MapGet("/users/{id:int}", (int id) =>
    users.FirstOrDefault(u => u.Id == id) is { } user
        ? Results.Ok(user)
        : Results.NotFound());

app.Run();

record User(int Id, string Name, string Email);
