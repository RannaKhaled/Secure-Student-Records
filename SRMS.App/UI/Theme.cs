namespace SRMS.UI;

public static class Theme
{
    public static readonly Color Header      = Color.FromArgb(15, 23, 42);
    public static readonly Color Sidebar     = Color.FromArgb(30, 41, 59);
    public static readonly Color SidebarHover = Color.FromArgb(51, 65, 85);
    public static readonly Color SidebarText = Color.FromArgb(203, 213, 225);
    public static readonly Color SidebarMuted = Color.FromArgb(100, 116, 139);
    public static readonly Color Accent      = Color.FromArgb(37, 99, 235);
    public static readonly Color AccentDark  = Color.FromArgb(29, 78, 216);
    public static readonly Color AccentSoft  = Color.FromArgb(219, 234, 254);
    public static readonly Color Background  = Color.FromArgb(241, 245, 249);
    public static readonly Color Card        = Color.White;
    public static readonly Color Border      = Color.FromArgb(226, 232, 240);
    public static readonly Color Text        = Color.FromArgb(15, 23, 42);
    public static readonly Color Muted       = Color.FromArgb(100, 116, 139);
    public static readonly Color Success     = Color.FromArgb(22, 163, 74);
    public static readonly Color Danger      = Color.FromArgb(220, 38, 38);
    public static readonly Color DangerSoft  = Color.FromArgb(254, 242, 242);
    public static readonly Color Warning     = Color.FromArgb(217, 119, 6);
    public static readonly Color WarningSoft = Color.FromArgb(255, 251, 235);
    public static readonly Color RowAlt      = Color.FromArgb(248, 250, 252);
    public static readonly Color Hover       = Color.FromArgb(239, 246, 255);

    public static readonly Font Base     = new("Segoe UI", 9.75f);
    public static readonly Font Small    = new("Segoe UI", 8.5f);
    public static readonly Font Bold     = new("Segoe UI Semibold", 9.75f);
    public static readonly Font Title    = new("Segoe UI Semibold", 17f);
    public static readonly Font Subtitle = new("Segoe UI", 9.75f);
    public static readonly Font H2       = new("Segoe UI Semibold", 12f);
    public static readonly Font Kpi      = new("Segoe UI Semibold", 22f);
    public static readonly Font Chip     = new("Segoe UI Semibold", 7.75f);

    public static readonly string IconFamily =
        new System.Drawing.Text.InstalledFontCollection().Families.Any(f => f.Name == "Segoe Fluent Icons")
            ? "Segoe Fluent Icons" : "Segoe MDL2 Assets";
    public static Font Icon(float size) => new(IconFamily, size);

    static string G(int code) => ((char)code).ToString();
    public static readonly string GHome = G(0xE80F), GCourses = G(0xE8F1), GProfile = G(0xE77B), GStudents = G(0xE716),
        GGrades = G(0xE7BE), GAttendance = G(0xE787), GStats = G(0xE9D2), GShield = G(0xEA18), GUsers = G(0xE8D7),
        GAudit = G(0xE81C), GLock = G(0xE72E), GSignOut = G(0xF3B1), GInfo = G(0xE946), GSearch = G(0xE721),
        GRefresh = G(0xE72C), GExport = G(0xEDE1), GAdd = G(0xE710), GEdit = G(0xE70F), GKey = G(0xE8D7),
        GEye = G(0xE7B3), GWarning = G(0xE7BA), GCheck = G(0xE73E), GBlocked = G(0xE8F8), GPublish = G(0xE898),
        GRequest = G(0xE748), GPending = G(0xE823);

    public static Button Primary(string text, Action onClick) => MakeButton(text, onClick, Accent, Color.White, Accent);
    public static Button Secondary(string text, Action onClick) => MakeButton(text, onClick, Color.White, Text, Border);
    public static Button IconAction(string glyph, string tooltip, Action onClick)
    {
        var b = MakeButton(glyph, onClick, Color.White, Text, Border);
        b.Font = Icon(11f);
        b.AutoSize = false;
        b.Size = new Size(40, 34);
        b.Padding = new Padding(0);
        new ToolTip().SetToolTip(b, tooltip);
        return b;
    }

    public static Button DangerButton(string text, Action onClick) => MakeButton(text, onClick, Color.White, Danger, Color.FromArgb(254, 202, 202));

    static Button MakeButton(string text, Action onClick, Color back, Color fore, Color border)
    {
        var b = new RoundButton
        {
            Text = text, AutoSize = true, BackColor = back, ForeColor = fore, Line = border,
            HoverColor = back == Accent ? AccentDark : Background,
            Font = Bold, Padding = new Padding(12, 3, 12, 3), Margin = new Padding(6, 2, 0, 2), Cursor = Cursors.Hand,
            MinimumSize = new Size(0, 34),
        };
        b.Click += (_, _) => onClick();
        return b;
    }

    public static void StyleGrid(DataGridView g)
    {
        g.BorderStyle = BorderStyle.None;
        g.BackgroundColor = Card;
        g.GridColor = Border;
        g.CellBorderStyle = DataGridViewCellBorderStyle.SingleHorizontal;
        g.ColumnHeadersBorderStyle = DataGridViewHeaderBorderStyle.None;
        g.EnableHeadersVisualStyles = false;
        g.ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.DisableResizing;
        g.ColumnHeadersHeight = 40;
        g.ColumnHeadersDefaultCellStyle = new DataGridViewCellStyle
        {
            BackColor = Background, ForeColor = Muted, Font = Chip, Padding = new Padding(8, 0, 4, 0),
            SelectionBackColor = Background, SelectionForeColor = Muted, Alignment = DataGridViewContentAlignment.MiddleLeft,
        };
        g.DefaultCellStyle = new DataGridViewCellStyle
        {
            BackColor = Card, ForeColor = Text, Font = Base, Padding = new Padding(8, 0, 4, 0),
            SelectionBackColor = AccentSoft, SelectionForeColor = Text,
        };
        g.AlternatingRowsDefaultCellStyle = new DataGridViewCellStyle { BackColor = RowAlt };
        g.RowTemplate.Height = 38;
        g.RowHeadersVisible = false;
        g.AllowUserToAddRows = false;
        g.AllowUserToDeleteRows = false;
        g.AllowUserToResizeRows = false;
        g.ReadOnly = true;
        g.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
        g.MultiSelect = false;
        g.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;
    }

    public static Color LevelColor(int level) => Security.Levels.Back(level);
}
