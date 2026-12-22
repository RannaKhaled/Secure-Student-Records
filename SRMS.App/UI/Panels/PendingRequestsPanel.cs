using System.Data;
using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class PendingRequestsPanel : ClassifiedPanel
{
    readonly DataGridView grid = new();
    readonly ComboBox status = Ui.Combo(170);

    public PendingRequestsPanel(AppSession s)
        : base(s, "Pending Role Requests",
               "Select a request, then Approve (the user's role is updated) or Deny (only the request status changes).",
               Theme.GPending, Levels.TopSecret)
    {
        PrimaryGrid = grid;
        status.Items.AddRange(["Pending", "Approved", "Denied", "All requests"]);
        status.SelectedIndex = 0;
        status.SelectedIndexChanged += (_, _) => _ = ReloadAsync();
        Filters.Controls.Add(Ui.Lbl("Status", Theme.Bold, Theme.Muted));
        Filters.Controls.Add(status);

        Actions.Controls.Add(Theme.DangerButton("Deny", () => _ = RunAsync(() => Decide(false))));
        Actions.Controls.Add(Theme.Primary("Approve", () => _ = RunAsync(() => Decide(true))));
        SetContent(Ui.GridCard(grid));

        grid.DataBindingComplete += (_, _) => AddActionColumn();
        grid.CellPainting += PaintActions;
        grid.CellMouseClick += ClickActions;
    }

    protected override async Task LoadDataAsync()
    {
        string? filter = status.SelectedIndex is >= 0 and <= 2 ? status.SelectedItem as string : null;
        var table = await CallAsync("api.usp_RoleRequest_List", ("@Status", filter));
        if (filter == "Pending") GridFormatter.Bind(grid, table, "Comments", "DecidedAt", "DecisionNote");
        else GridFormatter.Bind(grid, table, "Comments", "DecidedAt");
    }

    const string ActionCol = "RowActions";

    void AddActionColumn()
    {
        if (!grid.Columns.Contains(ActionCol))
            grid.Columns.Add(new DataGridViewTextBoxColumn
            {
                Name = ActionCol, HeaderText = "ACTIONS", ReadOnly = true, SortMode = DataGridViewColumnSortMode.NotSortable,
            });
        var col = grid.Columns[ActionCol]!;
        col.DisplayIndex = grid.Columns.Count - 1;
        col.MinimumWidth = 160;
        col.FillWeight = 160;
    }

    bool IsPending(int row) =>
        row >= 0 && row < grid.Rows.Count && grid.Rows[row].DataBoundItem is DataRowView r && Convert.ToString(r["Status"]) == "Pending";

    static (Rectangle Approve, Rectangle Deny) ButtonRects(Rectangle cell)
    {
        int h = 24, y = cell.Y + (cell.Height - h) / 2;
        return (new Rectangle(cell.X + 6, y, 72, h), new Rectangle(cell.X + 84, y, 58, h));
    }

    void PaintActions(object? sender, DataGridViewCellPaintingEventArgs e)
    {
        if (e.RowIndex < 0 || e.ColumnIndex < 0 || e.Graphics is null || grid.Columns[e.ColumnIndex].Name != ActionCol) return;
        e.PaintBackground(e.CellBounds, true);
        var g = e.Graphics;
        g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        if (!IsPending(e.RowIndex))
        {
            TextRenderer.DrawText(g, "-", Theme.Base, new Rectangle(e.CellBounds.X + 10, e.CellBounds.Y, 40, e.CellBounds.Height),
                Theme.Muted, TextFormatFlags.VerticalCenter);
        }
        else
        {
            var (approve, deny) = ButtonRects(e.CellBounds);
            using (var path = Pill.Rounded(approve, 6))
            using (var b = new SolidBrush(Theme.Success)) g.FillPath(b, path);
            TextRenderer.DrawText(g, "✓ Approve", Theme.Chip, approve, Color.White, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
            using (var path = Pill.Rounded(deny, 6))
            using (var b = new SolidBrush(Theme.DangerSoft))
            using (var p = new Pen(Theme.Danger))
            {
                g.FillPath(b, path);
                g.DrawPath(p, path);
            }
            TextRenderer.DrawText(g, "✕ Deny", Theme.Chip, deny, Theme.Danger, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
        }
        e.Handled = true;
    }

    void ClickActions(object? sender, DataGridViewCellMouseEventArgs e)
    {
        if (e.Button != MouseButtons.Left || e.ColumnIndex < 0 || grid.Columns[e.ColumnIndex].Name != ActionCol || !IsPending(e.RowIndex)) return;
        var cell = grid.GetCellDisplayRectangle(e.ColumnIndex, e.RowIndex, false);
        var click = new Point(cell.X + e.X, cell.Y + e.Y);
        var (approve, deny) = ButtonRects(cell);
        bool? choice = approve.Contains(click) ? true : deny.Contains(click) ? false : null;
        if (choice is not { } yes) return;
        grid.CurrentCell = grid[e.ColumnIndex, e.RowIndex];
        _ = RunAsync(() => Decide(yes));
    }

    async Task Decide(bool approve)
    {
        if (Ui.SelectedRow(grid) is not { } r)
        {
            Notify.Toast(this, "Select a request first.", ToastKind.Warning);
            return;
        }
        string state = Convert.ToString(r["Status"]) ?? "";
        if (state != "Pending")
        {
            Notify.Toast(this, $"This request is already {state.ToLowerInvariant()}.", ToastKind.Warning);
            return;
        }

        int id = Convert.ToInt32(r["RequestID"]);
        string user = $"{Convert.ToString(r["FullName"])} ({Convert.ToString(r["Username"])})";
        string from = Convert.ToString(r["CurrentRole"]) ?? "";
        string to = Convert.ToString(r["RequestedRole"]) ?? "";
        string reasonText = Convert.ToString(r["Reason"]) ?? "";
        string commentsText = Convert.ToString(r["Comments"]) ?? "";

        var summary = new Label { Text = $"#{id}   {user}:  {from} → {to}", AutoSize = true, Font = Theme.Bold, ForeColor = Theme.Text,
                                  MaximumSize = new Size(420, 0), Margin = new Padding(0, 9, 0, 0) };
        var reason = new Label { Text = reasonText, AutoSize = true, Font = Theme.Base, ForeColor = Theme.Text,
                                 MaximumSize = new Size(420, 0), Margin = new Padding(0, 9, 0, 0) };
        var comments = new Label { Text = commentsText, AutoSize = true, Font = Theme.Base, ForeColor = Theme.Text,
                                   MaximumSize = new Size(420, 0), Margin = new Padding(0, 9, 0, 0) };
        var note = Ui.Txt(420, multiline: true);
        note.MaxLength = 300;

        using var dlg = new DialogBase(approve ? "Approve role request" : "Deny role request",
            approve
                ? $"Users.Role becomes {to} (default clearance of the role), the account is linked to a {to} profile and the user's open sessions are ended."
                : $"Only the request status changes to Denied. The user stays {from}.",
            Levels.TopSecret, approve ? "Approve" : "Deny");
        dlg.Add("Request", summary);
        dlg.Add("Reason", reason);
        if (commentsText.Length > 0) dlg.Add("Comments", comments);
        dlg.Add("Note", note, hint: "Optional - the user sees it with the decision.");
        dlg.Submit = () => Later(approve ? "api.usp_RoleRequest_Approve" : "api.usp_RoleRequest_Deny",
            ("@RequestID", id),
            ("@Note", string.IsNullOrWhiteSpace(note.Text) ? null : note.Text.Trim()));
        if (!OpenDialog(dlg)) return;

        Toast(approve ? $"Approved: {user} is now {to}." : $"Denied: {user} stays {from}.");
        await ReloadAsync();
    }
}
