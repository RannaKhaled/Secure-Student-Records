using Microsoft.Data.SqlClient;

namespace SRMS.Data;

public sealed class SrmsException(string model, string message, int number, int state = 0) : Exception(message)
{
    public string Model { get; } = model;
    public int Number { get; } = number;
    public bool SessionExpired => Number == 50001;

    public int? NeededLevel => Number == 50021 && state is >= 1 and <= 4 ? state : null;

    public static SrmsException From(SqlException ex)
    {
        string model = ex.Number switch
        {
            50001 or 50002                 => "Authentication",
            50010 or 50011 or 50012 or 229 => "Access Control (RBAC)",
            50020 or 50021 or 50022        => "Multilevel Security (Bell-LaPadula)",
            50030                          => "Inference Control",
            50040                          => "Flow Control",
            50050 or 2601 or 2627 or 547   => "Validation",
            _                              => "Database",
        };
        string message = ex.Number switch
        {
            229 => "Access denied by SQL Server: your role has no EXECUTE permission on this operation (GRANT/DENY).",
            2601 or 2627 => "This value is already used by another record. The e-mail address, name or number must be unique.",
            547 => "This change conflicts with related records, so it was not saved.",
            2 or 53 or -1 or -2 or 4060 or 18456 =>
                $"Cannot reach the SRMS database (SQL error {ex.Number}). Check that SQL Server is running and the server name in appsettings.json, then try again.",
            _ => ex.Message,
        };
        return new SrmsException(model, message, ex.Number, ex.State);
    }
}
