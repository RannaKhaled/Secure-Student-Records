using System.Data;

namespace SRMS.Security;

public static class Levels
{
    public const int Unclassified = 1, Confidential = 2, Secret = 3, TopSecret = 4;

    public static string Name(int level) => level switch
    {
        1 => "UNCLASSIFIED",
        2 => "CONFIDENTIAL",
        3 => "SECRET",
        4 => "TOP SECRET",
        _ => "UNKNOWN",
    };

    public static string Title(int level) => level switch
    {
        1 => "Unclassified", 2 => "Confidential", 3 => "Secret", 4 => "Top Secret", _ => "?",
    };

    public static Color Back(int level) => level switch
    {
        1 => Color.FromArgb(0, 122, 51),
        2 => Color.FromArgb(0, 51, 160),
        3 => Color.FromArgb(200, 16, 46),
        4 => Color.FromArgb(255, 140, 0),
        _ => Color.Gray,
    };

    public static Color Fore(int level) => level == TopSecret ? Color.Black : Color.White;

    public static DataTable Table(int max = TopSecret)
    {
        var t = new DataTable();
        t.Columns.Add("Value", typeof(int));
        t.Columns.Add("Text", typeof(string));
        for (int i = 1; i <= max; i++) t.Rows.Add(i, Title(i));
        return t;
    }
}
