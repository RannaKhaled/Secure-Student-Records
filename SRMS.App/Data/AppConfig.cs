using System.Text.Json;
using Microsoft.Data.SqlClient;

namespace SRMS.Data;

public static class AppConfig
{
    const string DefaultConnection =
        @"Server=.\SQLEXPRESS;Database=SRMS;Integrated Security=True;Encrypt=True;TrustServerCertificate=True";

    public static string ConnectionString { get; private set; } = DefaultConnection;

    public static bool BlockScreenCapture { get; private set; }

    public static int IdleLockMinutes { get; private set; } = 5;

    public static void SaveConnection(string server, string database)
    {
        var path = Path.Combine(AppContext.BaseDirectory, "appsettings.json");
        var b = new SqlConnectionStringBuilder(ConnectionString) { DataSource = server, InitialCatalog = database };
        b.Remove("Pooling"); b.Remove("Application Name"); b.Remove("Connect Timeout");
        var settings = new Dictionary<string, object>
        {
            ["ConnectionString"] = b.ConnectionString,
            ["BlockScreenCapture"] = BlockScreenCapture,
            ["IdleLockMinutes"] = IdleLockMinutes,
        };
        try { File.WriteAllText(path, JsonSerializer.Serialize(settings, new JsonSerializerOptions { WriteIndented = true })); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            throw new SrmsException("Validation", $"The settings file could not be saved: {ex.Message}", 50050);
        }
        Load();
    }

    public static void TestConnection(string server, string database)
    {
        var b = new SqlConnectionStringBuilder(ConnectionString) { DataSource = server, InitialCatalog = database, ConnectTimeout = 15 };
        try
        {
            using var cn = new SqlConnection(b.ConnectionString);
            cn.Open();
            using var cmd = new SqlCommand("SELECT OBJECT_ID(N'api.usp_Login')", cn);
            if (cmd.ExecuteScalar() is DBNull or null)
                throw new SrmsException("Validation", $"Connected to {server}, but database {database} does not contain SRMS. Run setup.ps1 first.", 50050);
        }
        catch (SqlException ex)
        {
            throw new SrmsException("Validation", $"Cannot connect to {server} / {database}: {ex.Message}", 50050);
        }
    }

    public static string ServerLabel
    {
        get
        {
            var b = new SqlConnectionStringBuilder(ConnectionString);
            return $"{b.DataSource} / {b.InitialCatalog}";
        }
    }

    static JsonDocument Parse(string json)
    {
        try { return JsonDocument.Parse(json); }
        catch (JsonException) { return JsonDocument.Parse("{}"); }
    }

    public static void Load()
    {
        string cs = DefaultConnection;
        var path = Path.Combine(AppContext.BaseDirectory, "appsettings.json");
        if (File.Exists(path))
        {
            using var doc = Parse(File.ReadAllText(path));
            var root = doc.RootElement;
            if (root.TryGetProperty("ConnectionString", out var c) && c.GetString() is { Length: > 0 } s) cs = s;
            if (root.TryGetProperty("BlockScreenCapture", out var b)) BlockScreenCapture = b.GetBoolean();
            if (root.TryGetProperty("IdleLockMinutes", out var i) && i.TryGetInt32(out int m) && m > 0) IdleLockMinutes = m;
        }

        var builder = new SqlConnectionStringBuilder(cs) { Pooling = false, ApplicationName = "SRMS" };
        builder.ConnectTimeout = Math.Max(builder.ConnectTimeout, 30);
        if (builder.Encrypt == SqlConnectionEncryptOption.Optional) builder.Encrypt = SqlConnectionEncryptOption.Mandatory;
        ConnectionString = builder.ConnectionString;
    }
}
