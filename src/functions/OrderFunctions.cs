using System.Net;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Azure.Functions.Worker.Http;

namespace Functions;

public record Order(int Id, int UserId, int ProductId, int Quantity, string Status);

public class OrderFunctions
{
    // Dữ liệu mẫu viết cứng
    private static readonly Order[] Orders =
    [
        new(1, 1, 2, 1, "paid"),
        new(2, 2, 1, 3, "shipped"),
        new(3, 1, 3, 2, "pending"),
    ];

    // AuthorizationLevel.Anonymous: Function App không mở ra Internet;
    // request từ bên ngoài phải đi qua APIM, nơi kiểm tra token Entra ID.

    // GET /api/orders
    [Function("GetOrders")]
    public async Task<HttpResponseData> GetOrders(
        [HttpTrigger(AuthorizationLevel.Anonymous, "get", Route = "orders")] HttpRequestData req)
    {
        var res = req.CreateResponse(HttpStatusCode.OK);
        await res.WriteAsJsonAsync(Orders);
        return res;
    }

    // GET /api/orders/{id}
    [Function("GetOrderById")]
    public async Task<HttpResponseData> GetOrderById(
        [HttpTrigger(AuthorizationLevel.Anonymous, "get", Route = "orders/{id:int}")] HttpRequestData req,
        int id)
    {
        var order = Orders.FirstOrDefault(o => o.Id == id);
        if (order is null)
        {
            return req.CreateResponse(HttpStatusCode.NotFound);
        }

        var res = req.CreateResponse(HttpStatusCode.OK);
        await res.WriteAsJsonAsync(order);
        return res;
    }
}
