using System.Data;
using SRMS.Security;

namespace SRMS.UI;

public static class GridFormatter
{
    static readonly Dictionary<string, string> Headers = new(StringComparer.OrdinalIgnoreCase)
    {
        ["CourseName"] = "Course", ["StudentName"] = "Student", ["FullName"] = "Full name", ["StudentNo"] = "Student no.",
        ["DOB"] = "Date of birth", ["SessionDate"] = "Lecture date", ["DateRecorded"] = "Recorded at (Secret)",
        ["DateEntered"] = "Entered at", ["PublicInfo"] = "Public information", ["IsActive"] = "Account",
        ["IsLocked"] = "Lock", ["FailedAttempts"] = "Failed logins", ["CreatedAt"] = "Created", ["EventTime"] = "Time",
        ["DbUser"] = "DB principal", ["ObjectName"] = "Object", ["AttendanceRatePct"] = "Attendance rate",
        ["AverageGrade"] = "Average grade", ["IncidentDate"] = "Incident date", ["ProfileType"] = "Profile",
        ["InferenceControl"] = "Inference control", ["Sessions"] = "Lectures", ["AuditID"] = "#",
        ["Model"] = "Security model", ["Phone"] = "Phone", ["Email"] = "E-mail", ["Lowest"] = "Lowest", ["Highest"] = "Highest",
        ["RequestID"] = "#", ["CurrentRole"] = "Current role", ["RequestedRole"] = "Requested role",
        ["SubmittedAt"] = "Date submitted", ["DecidedAt"] = "Decided at", ["DecisionNote"] = "Admin note",
    };

    static readonly HashSet<string> Hidden = new(StringComparer.OrdinalIgnoreCase)
    {
        "StudentID", "CourseID", "GradeID", "AttendanceID", "UserID", "RecordID", "ClearanceLevel",
    };

    static readonly HashSet<string> DateOnly = new(StringComparer.OrdinalIgnoreCase) { "DOB", "SessionDate", "IncidentDate" };

    public static void Bind(DataGridView grid, DataTable table, params string[] alsoHide)
    {
        Prettify(table);
        grid.Tag = alsoHide;
        grid.DataSource = new DataView(table);
    }

    public static void Attach(DataGridView grid)
    {
        Theme.StyleGrid(grid);
        grid.DataBindingComplete += (_, _) => Decorate(grid);
        grid.CellFormatting += (_, e) => Format(grid, e);
        grid.CellPainting += (_, e) => PaintCell(grid, e);
        grid.CellMouseEnter += (_, e) => { if (e.RowIndex >= 0) grid.Rows[e.RowIndex].DefaultCellStyle.BackColor = Theme.Hover; };
        grid.CellMouseLeave += (_, e) => { if (e.RowIndex >= 0 && e.RowIndex < grid.Rows.Count) grid.Rows[e.RowIndex].DefaultCellStyle.BackColor = Color.Empty; };
        grid.Cursor = Cursors.Hand;
    }

    static readonly HashSet<string> BadgeColumns = new(StringComparer.OrdinalIgnoreCase)
    {
        "Status", "Outcome", "Classification", "Clearance", "IsActive", "IsLocked", "InferenceControl", "Model", "Role", "ProfileType",
        "CurrentRole", "RequestedRole",
    };
    static readonly HashSet<string> PersonColumns = new(StringComparer.OrdinalIgnoreCase)
    {
        "FullName", "StudentName", "Instructor", "DisplayName",
    };

    static readonly Color[] AvatarColors =
    [
        Color.FromArgb(37, 99, 235), Color.FromArgb(13, 148, 136), Color.FromArgb(147, 51, 234), Color.FromArgb(234, 88, 12),
        Color.FromArgb(22, 163, 74), Color.FromArgb(219, 39, 119), Color.FromArgb(71, 85, 105),
    ];

    static (Color Back, Color Fore)? BadgeColors(string text) => text switch
    {
        "Present" or "Published" or "ALLOWED" or "Active" or "Released" or "Unclassified" or "DATA" or "Approved"
            => (Color.FromArgb(220, 252, 231), Color.FromArgb(21, 128, 61)),
        "Absent" or "DENIED" or "Disabled" or "Locked" or "Secret" or "MLS" or "Denied"
            => (Color.FromArgb(254, 226, 226), Color.FromArgb(185, 28, 28)),
        "Draft" or "Pending" => (Color.FromArgb(254, 243, 199), Color.FromArgb(180, 83, 9)),
        "Confidential" or "RBAC" => (Color.FromArgb(219, 234, 254), Color.FromArgb(29, 78, 216)),
        "Top Secret" or "FLOW" => (Color.FromArgb(255, 237, 213), Color.FromArgb(194, 65, 12)),
        "INFERENCE" => (Color.FromArgb(243, 232, 255), Color.FromArgb(126, 34, 206)),
        "ADMIN" => (Color.FromArgb(204, 251, 241), Color.FromArgb(15, 118, 110)),
        _ when text.StartsWith("Suppressed") => (Color.FromArgb(254, 243, 199), Color.FromArgb(180, 83, 9)),
        "-" or "" => null,
        _ => (Color.FromArgb(241, 245, 249), Color.FromArgb(51, 65, 85)),
    };

    static void PaintCell(DataGridView grid, DataGridViewCellPaintingEventArgs e)
    {
        if (e.RowIndex < 0 || e.ColumnIndex < 0 || e.Graphics is null) return;
        string col = grid.Columns[e.ColumnIndex].DataPropertyName;
        bool badge = BadgeColumns.Contains(col), person = PersonColumns.Contains(col);
        if (!badge && !person) return;
        string text = Convert.ToString(e.FormattedValue) ?? "";
        var g = e.Graphics;
        e.PaintBackground(e.CellBounds, true);
        g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        var cell = e.CellBounds;

        if (badge)
        {
            if (BadgeColors(text) is not { } c)
            {
                TextRenderer.DrawText(g, text, Theme.Base, new Rectangle(cell.X + 10, cell.Y, cell.Width - 12, cell.Height), Theme.Muted,
                    TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
            }
            else
            {
                var size = TextRenderer.MeasureText(text, Theme.Chip);
                int w = Math.Min(size.Width + 16, cell.Width - 14), h = 20;
                var r = new Rectangle(cell.X + 10, cell.Y + (cell.Height - h) / 2, w, h);
                using var path = Pill.Rounded(r, 6);
                using var b = new SolidBrush(c.Back);
                g.FillPath(b, path);
                TextRenderer.DrawText(g, text, Theme.Chip, r, c.Fore,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
            }
        }
        else if (text.Length > 0)
        {
            string initials = string.Concat(text.Replace("Dr.", "").Split(' ', StringSplitOptions.RemoveEmptyEntries).Take(2).Select(p => char.ToUpperInvariant(p[0])));
            var color = AvatarColors[text.Sum(ch => ch) % AvatarColors.Length];
            int d = 24;
            var circle = new Rectangle(cell.X + 10, cell.Y + (cell.Height - d) / 2, d, d);
            using (var b = new SolidBrush(color)) g.FillEllipse(b, circle);
            TextRenderer.DrawText(g, initials, Theme.Chip, circle, Color.White, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
            TextRenderer.DrawText(g, text, Theme.Base, new Rectangle(circle.Right + 8, cell.Y, cell.Right - circle.Right - 10, cell.Height),
                Theme.Text, TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
        }
        e.Handled = true;
    }

    public static string CountText(DataGridView grid) =>
        grid.DataSource is DataView v ? (v.Count == v.Table!.Rows.Count ? $"{v.Count} record{(v.Count == 1 ? "" : "s")}" : $"Showing {v.Count} of {v.Table.Rows.Count} records") : "";

    public static void Search(DataGridView grid, string text)
    {
        if (grid.DataSource is not DataView view) return;
        text = text.Trim();
        if (text.Length == 0) { view.RowFilter = ""; return; }
        string safe = string.Concat(text.Select(ch => ch switch { '\'' => "''", '[' or ']' or '%' or '*' => $"[{ch}]", _ => ch.ToString() }));
        var parts = view.Table!.Columns.Cast<DataColumn>()
            .Where(c => !Hidden.Contains(c.ColumnName))
            .Select(c => $"Convert([{c.ColumnName}], 'System.String') LIKE '%{safe}%'");
        view.RowFilter = string.Join(" OR ", parts);
    }

    static void Prettify(DataTable t)
    {
        foreach (var col in t.Columns.Cast<DataColumn>().Where(c => c.DataType == typeof(bool)).ToList())
        {
            string name = col.ColumnName;
            int ordinal = col.Ordinal;
            var text = new DataColumn(name + "_txt", typeof(string));
            t.Columns.Add(text);
            foreach (DataRow r in t.Rows)
                r[text] = r[col] is bool b
                    ? name switch { "IsActive" => b ? "Active" : "Disabled", "IsLocked" => b ? "Locked" : "-", _ => b ? "Yes" : "No" }
                    : "";
            t.Columns.Remove(col);
            text.ColumnName = name;
            text.SetOrdinal(ordinal);
        }
        foreach (var name in new[] { "IsLocked" })
            if (t.Columns.Contains(name) && t.Columns[name]!.DataType == typeof(int))
            {
                var c = t.Columns[name]!;
                var text = new DataColumn(name + "_txt", typeof(string));
                t.Columns.Add(text);
                foreach (DataRow r in t.Rows) r[text] = Convert.ToInt32(r[c]) == 1 ? "Locked" : "-";
                int ord = c.Ordinal;
                t.Columns.Remove(c);
                text.ColumnName = name;
                text.SetOrdinal(ord);
            }
    }

    static void Decorate(DataGridView grid)
    {
        var extra = grid.Tag as string[] ?? [];
        foreach (DataGridViewColumn c in grid.Columns)
        {
            c.SortMode = DataGridViewColumnSortMode.Automatic;
            if (Hidden.Contains(c.DataPropertyName) || extra.Contains(c.DataPropertyName)) { c.Visible = false; continue; }
            if (Headers.TryGetValue(c.DataPropertyName, out var h)) c.HeaderText = h;
            c.HeaderText = c.HeaderText.ToUpperInvariant();
            c.MinimumWidth = Math.Max(60, TextRenderer.MeasureText(c.HeaderText, Theme.Bold).Width + 30);
            if (c.ValueType == typeof(DateTime))
            {
                c.DefaultCellStyle.Format = DateOnly.Contains(c.DataPropertyName) ? "dd MMM yyyy" : "dd MMM yyyy  HH:mm";
                c.MinimumWidth = DateOnly.Contains(c.DataPropertyName) ? 120 : 160;
            }
            if (c.ValueType == typeof(decimal)) c.DefaultCellStyle.Format = "0.00";
            if (c.DataPropertyName == "AttendanceRatePct") c.DefaultCellStyle.Format = "0.0'%'";
            int preferred = c.GetPreferredWidth(DataGridViewAutoSizeColumnMode.AllCells, true);
            c.FillWeight = Math.Max(20, Math.Min(preferred, 400)) + (PersonColumns.Contains(c.DataPropertyName) ? 40 : 0);
            if (c.DataPropertyName is "Detail" or "Description" or "PublicInfo" or "Reason" or "Comments" or "DecisionNote")
                c.FillWeight = Math.Max(c.FillWeight, 300);
        }
    }

    static void Format(DataGridView grid, DataGridViewCellFormattingEventArgs e)
    {
        if (e.RowIndex < 0 || e.ColumnIndex < 0 || e.Value is null or DBNull) return;
        string col = grid.Columns[e.ColumnIndex].DataPropertyName;
        string text = Convert.ToString(e.Value) ?? "";
        var style = e.CellStyle!;

        switch (col)
        {
            case "Grade" or "AverageGrade" or "Lowest" or "Highest" when e.Value is decimal d:
                style.ForeColor = d >= 85 ? Theme.Success : d < 60 ? Theme.Danger : Theme.Text;
                style.Font = Theme.Bold;
                break;
            case "Status":
                style.ForeColor = text switch
                {
                    "Present" or "Published" or "Approved" => Theme.Success,
                    "Absent" or "Denied" => Theme.Danger,
                    "Draft" or "Pending" => Theme.Warning,
                    _ => Theme.Text,
                };
                style.Font = Theme.Bold;
                break;
            case "Outcome":
                style.ForeColor = text == "DENIED" ? Theme.Danger : Theme.Success;
                style.Font = Theme.Bold;
                break;
            case "Classification" or "Clearance":
                int level = text switch { "Unclassified" => 1, "Confidential" => 2, "Secret" => 3, "Top Secret" => 4, _ => 0 };
                if (level > 0) { style.ForeColor = level == 4 ? Theme.Warning : Levels.Back(level); style.Font = Theme.Bold; }
                break;
            case "IsActive" when text == "Disabled":
            case "IsLocked" when text == "Locked":
                style.ForeColor = Theme.Danger;
                style.Font = Theme.Bold;
                break;
            case "InferenceControl":
                style.ForeColor = text.StartsWith("Suppressed") ? Theme.Warning : Theme.Success;
                style.Font = Theme.Bold;
                break;
            case "Students" when text.Contains('<'):
                style.ForeColor = Theme.Warning;
                break;
        }
    }
}
