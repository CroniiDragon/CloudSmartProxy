using BookAPI.Repositories;
using Common.Models;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;

namespace Tests.Integration;

// Repository în memorie: testăm pipeline-ul HTTP real (routing, controller, JSON/XML) fără MongoDB.
public class InMemoryBookRepository : IMongoRepository<Book>
{
    private readonly Dictionary<Guid, Book> _items = new();

    public List<Book> GetAllRecords() => _items.Values.ToList();
    public Book GetRecordById(Guid id) => _items.GetValueOrDefault(id)!;
    public Book InsertRecord(Book record) { _items[record.Id] = record; return record; }
    public void UpsertRecord(Book record) => _items[record.Id] = record;
    public bool DeleteRecord(Guid id) => _items.Remove(id);
}

public class BookApiFactory : WebApplicationFactory<BookAPI.Controllers.BookController>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.ConfigureServices(services =>
        {
            services.RemoveAll<IMongoRepository<Book>>();
            services.AddSingleton<IMongoRepository<Book>, InMemoryBookRepository>();
        });
    }
}
