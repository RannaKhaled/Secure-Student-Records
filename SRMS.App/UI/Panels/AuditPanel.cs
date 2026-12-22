using System.Data;
using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class AuditPanel : ClassifiedPanel
{
    readonly DataGridView grid = new();
    readonly ComboBox model = Ui.Combo(150), outcome = Ui.Combo(120);
    readonly DateTimePicker from = Ui.Date(), to = Ui.Date();
    readonly BarChart chart = new() { Caption = "Denied operations by security model" };

    static readonly Dictionary<string, Color> ModelColors = new()
    {
        ["AUTH"] = Color.FromArgb(100, 116, 139), ["RBAC"] = Color.FromArgb(37, 99, 235), ["MLS"] = Color.FromArgb(200, 16, 46),
        ["INFERENCE"] = Color.FromArgb(147, 51, 234), ["FLOW"] = Color.FromArgb(234, 88, 12), ["ADMIN"] = Color.FromArgb(13, 148, 136),
        ["DATA"] = Color.FromArgb(22, 163, 74),
    };

    public AuditPanel(AppSession s)
        : base(s, "Security Audit Log", "Security events recorded by the system.",
               Theme.GAudit, Levels.TopSecret, searchable: false)
    {
        PrimaryGrid = grid;
        model.Items.AddRange(["All models", "AUTH", "RBAC", "MLS", "INFERENCE", "FLOW", "ADMIN", "DATA"]);
        model.SelectedIndex = 0;
        outcome.Items.AddRange(["All results", "DENIED", "ALLOWED"]);
        outcome.SelectedIndex = 0;
        from.Value = DateTime.Today.AddDays(-7);
        to.Value = DateTime.Today;
        Filters.Controls.AddRange([Ui.Lbl("Model", Theme.Bold, Theme.Muted), model, Ui.Lbl("  Result", Theme.Bold, Theme.Muted), outcome,
                                   Ui.Lbl("  From", Theme.Bold, Theme.Muted), from, Ui.Lbl("  To", Theme.Bold, Theme.Muted), to,
                                   Theme.Secondary("Apply", () => _ = ReloadAsync())]);

        var chartCard = new Card { Height = 230 };
        chart.Dock = DockStyle.Fill;
        chartCard.Controls.Add(chart);
        SetContent(Ui.Rows((chartCard, 0), (new Panel { Height = 14 }, 0), (Ui.GridCard(grid), 100)));
    }

    protected override async Task LoadDataAsync()
    {
        DateTime f = from.Value.Date, t = to.Value.Date.AddDays(1);
        string? m = model.SelectedIndex <= 0 ? null : (string)model.SelectedItem!;
        string? o = outcome.SelectedIndex <= 0 ? null : (string)outcome.SelectedItem!;
        var rows = await CallAsync("api.usp_Audit_List", ("@Model", m), ("@Outcome", o), ("@From", f), ("@To", t), ("@Top", 1000));
        var summary = await CallAsync("api.usp_Audit_Summary", ("@From", f), ("@To", t));
        GridFormatter.Bind(grid, rows, "UserID");
        chart.Caption = $"Denied operations by security model  ({f:dd MMM} - {t.AddDays(-1):dd MMM yyyy})";
        chart.SetData(summary.Rows.Cast<DataRow>().Select(r =>
            ((string)r["Model"], Convert.ToInt32(r["Denied"]), ModelColors.GetValueOrDefault((string)r["Model"], Theme.Accent))));
    }

    public override void ClearData()
    {
        chart.SetData([]);
        base.ClearData();
    }
}
