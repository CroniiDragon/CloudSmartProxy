using System.Net;
using System.Net.Http.Json;
using Common.Models;

namespace Tests.Integration;

public class BookApiTests : IClassFixture<BookApiFactory>
{
    private readonly HttpClient _client;

    public BookApiTests(BookApiFactory factory) => _client = factory.CreateClient();

    private static object NewBook(Guid? id = null, string title = "Ion") => new
    {
        id = id ?? Guid.NewGuid(),
        title,
        author = "Liviu Rebreanu",
        publishedYear = 1920,
        pages = 400,
        genre = "roman"
    };

    [Fact]
    public async Task Hi_ReturnsGreetingWithInstanceName()
    {
        var response = await _client.GetAsync("/hi");
        var text = await response.Content.ReadAsStringAsync();

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Contains("Salut din BookAPI", text);
        Assert.Contains("Instanta:", text);
    }

    [Fact]
    public async Task Post_CreatesBook_ThenGetById_ReturnsIt()
    {
        var id = Guid.NewGuid();

        var post = await _client.PostAsJsonAsync("/api/book", NewBook(id, "Padurea spanzuratilor"));
        var get = await _client.GetAsync($"/api/book/{id}");
        var book = await get.Content.ReadFromJsonAsync<Book>();

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        Assert.Equal(HttpStatusCode.OK, get.StatusCode);
        Assert.Equal("Padurea spanzuratilor", book!.Title);
    }

    [Fact]
    public async Task GetAll_ContainsCreatedBook()
    {
        var id = Guid.NewGuid();
        await _client.PostAsJsonAsync("/api/book", NewBook(id, "Baltagul"));

        var books = await _client.GetFromJsonAsync<List<Book>>("/api/book");

        Assert.Contains(books!, b => b.Id == id);
    }

    [Fact]
    public async Task Put_WithEmptyId_GeneratesNewId()
    {
        var response = await _client.PutAsJsonAsync("/api/book", NewBook(Guid.Empty, "Maitreyi"));
        var book = await response.Content.ReadFromJsonAsync<Book>();

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.NotEqual(Guid.Empty, book!.Id);
    }

    [Fact]
    public async Task Put_WithExistingId_UpdatesBook()
    {
        var id = Guid.NewGuid();
        await _client.PostAsJsonAsync("/api/book", NewBook(id, "Titlu vechi"));

        await _client.PutAsJsonAsync("/api/book", NewBook(id, "Titlu nou"));
        var book = await _client.GetFromJsonAsync<Book>($"/api/book/{id}");

        Assert.Equal("Titlu nou", book!.Title);
    }

    [Fact]
    public async Task Delete_RemovesBook_AndSecondDeleteReturnsNotFound()
    {
        var id = Guid.NewGuid();
        await _client.PostAsJsonAsync("/api/book", NewBook(id));

        var first = await _client.DeleteAsync($"/api/book/{id}");
        var second = await _client.DeleteAsync($"/api/book/{id}");

        Assert.Equal(HttpStatusCode.NoContent, first.StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, second.StatusCode);
    }
}
