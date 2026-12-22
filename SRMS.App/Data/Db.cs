using System.Data;
using Microsoft.Data.SqlClient;

namespace SRMS.Data;

public static class Db
{
    static readonly Dictionary<string, string> Principals = new(StringComparer.Ordinal)
    {
        ["Gateway"]    = "app_gateway",
        ["Admin"]      = "app_admin",
        ["Instructor"] = "app_instructor",
        ["TA"]         = "app_ta",
        ["Student"]    = "app_student",
        ["Guest"]      = "app_guest",
    };

    public static DataTable Exec(string role, string procedure, params (string Name, object? Value)[] args)
    {
        if (!Principals.TryGetValue(role, out var principal))
            throw new SrmsException("Access Control (RBAC)", $"Unknown role '{role}'.", 0);
        if (!procedure.StartsWith("api.", StringComparison.Ordinal))
            throw new ArgumentException("Only api.* procedures may be executed.", nameof(procedure));

        try
        {
            using var cn = new SqlConnection(AppConfig.ConnectionString);
            cn.Open();

            using (var ctx = new SqlCommand($"EXECUTE AS USER = N'{principal}' WITH NO REVERT;", cn))
                ctx.ExecuteNonQuery();

            using var cmd = new SqlCommand(procedure, cn) { CommandType = CommandType.StoredProcedure, CommandTimeout = 60 };
            foreach (var (name, value) in args)
                cmd.Parameters.AddWithValue(name, value ?? DBNull.Value);

            var table = new DataTable();
            using (var reader = cmd.ExecuteReader())
                table.Load(reader);
            return table;
        }
        catch (SqlException ex)
        {
            throw SrmsException.From(ex);
        }
    }
}
