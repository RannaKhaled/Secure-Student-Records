using System.Data;

namespace SRMS.Data;

public sealed class AppSession
{
    public required Guid Token { get; init; }
    public required string Username { get; init; }
    public required string Role { get; init; }
    public required string DisplayName { get; init; }
    public required int Clearance { get; init; }

    public int Level { get; set; }

    public static readonly TimeSpan ServerTimeout = TimeSpan.FromMinutes(30);

    public DateTime LastServerCall { get; private set; } = DateTime.Now;

    public bool Is(params string[] roles) => roles.Contains(Role);

    public static Func<int, Task<bool>>? SwitchLevel { get; set; }

    public DataTable Call(string procedure, params (string Name, object? Value)[] args)
    {
        var result = Db.Exec(Role, procedure, [("@Token", Token), .. args]);
        LastServerCall = DateTime.Now;
        return result;
    }

    public static AppSession Login(string username, string password)
    {
        var t = Db.Exec("Gateway", "api.usp_Login", ("@Username", username), ("@Password", password));
        var r = t.Rows[0];
        int clearance = Convert.ToInt32(r["ClearanceLevel"]);
        return new AppSession
        {
            Token = (Guid)r["SessionToken"],
            Username = username.Trim().ToLowerInvariant(),
            Role = (string)r["Role"],
            DisplayName = (string)r["DisplayName"],
            Clearance = clearance,
            Level = clearance,
        };
    }
}
